// Puerta del modulo Gestion de incidentes (incidentes/ y handlers/incidentes_*).
//
// REGLA (falla cerrado)
//   1. Interruptor: IncidentesHabilitado = "true" en Web.config (appSettings).
//      Cualquier otro valor o ausente: el modulo responde 404 y no consulta
//      nada. El sitio se despliega como ZIP completo, asi que incidentes/
//      llega a todo servidor; esto es lo que lo mantiene apagado.
//   2. Identidad: AccesoAdmin.IdentidadEscritura (la de IIS; solo con el atajo
//      de desarrollo local, la cuenta que ese atajo ya valido). Nunca algo que
//      mande el navegador.
//   3. Rol: inc.UsuarioRol (inc.usp_Acceso_Rol), PROPIO del modulo. Los roles
//      de Admin (ADM/MOD de dbo.UsuariosAdmin) no dan nada aqui. Sin fila,
//      inactiva, consulta que falla o sin identidad: sin rol, sin acceso.
//   4. Permiso por accion: PermisosIncidentes (IncidentesContrato.cs). Lo que
//      depende de la fila (restringidos, RESPONDEDOR solo en lo suyo) lo
//      decide la base con @Actor.
//   5. Todo lo que no es GET/HEAD: mismo origen (AccesoAdmin.ExigirMismoOrigen,
//      CSRF con Autenticacion de Windows).
//
// DOS CAPAS, como AccesoGlpi: AdminAccesoModulo llama a Revisar (pagina,
// estaticos y handlers) y cada handler llama a Exigir antes de leer nada. Si
// el modulo HTTP no esta registrado en Web.config, la pagina (sin datos)
// queda a la vista, pero ningun handler responde sin rol.
//
// incidentes_sesion.ashx es la unica ruta que pasa sin rol (con el
// interruptor encendido e identidad): responde {rol: null} para que el
// tablero sepa si mostrar la entrada, sin un 403 por cada visitante.

using System;
using System.Collections.Generic;
using System.Configuration;
using System.Data;
using System.Data.SqlClient;
using System.Web;
using System.Web.Script.Serialization;

public sealed class RolIncidentesCuenta
{
    public string Rol;            // null = sin rol vigente
    public bool VeRestringidos;
}

// Lanza si no puede leer: eso cuenta como sin rol.
public interface IFuenteRolIncidentes
{
    RolIncidentesCuenta RolDe(string cuenta);
}

public sealed class FuenteRolIncidentesSql : IFuenteRolIncidentes
{
    public RolIncidentesCuenta RolDe(string cuenta)
    {
        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        using (var cmd = new SqlCommand("inc.usp_Acceso_Rol", cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            cmd.Parameters.Add("@Usuario", SqlDbType.NVarChar, 4000).Value = cuenta ?? string.Empty;
            var rol = cmd.Parameters.Add("@Rol", SqlDbType.VarChar, 12);
            rol.Direction = ParameterDirection.Output;
            var ve = cmd.Parameters.Add("@VeRestringidos", SqlDbType.Bit);
            ve.Direction = ParameterDirection.Output;
            cn.Open();
            cmd.ExecuteNonQuery();
            return new RolIncidentesCuenta
            {
                Rol = rol.Value is DBNull ? null : (string)rol.Value,
                VeRestringidos = !(ve.Value is DBNull) && (bool)ve.Value,
            };
        }
    }
}

public static class AccesoIncidentes
{
    public const string ClaveHabilitado = "IncidentesHabilitado";
    public const string RutaSesion = "~/handlers/incidentes_sesion.ashx";

    // Las pruebas cambian estas dos para no depender de Web.config ni de SQL.
    public static Func<string, string> LeerAjuste = delegate (string clave) { return ConfigurationManager.AppSettings[clave]; };
    public static IFuenteRolIncidentes Fuente = new FuenteRolIncidentesSql();

    private const string ClaveRequest = "AccesoIncidentes.Rol";
    private const string ClaveIncompleta = "AccesoIncidentes.Incompleta";

    // Solo "true" exacto (sin distinguir mayusculas) enciende: un error de
    // captura deja el modulo apagado, no encendido.
    public static bool Habilitado()
    {
        string v;
        try { v = LeerAjuste(ClaveHabilitado); }
        catch (Exception) { return false; }
        return v != null && string.Equals(v.Trim(), "true", StringComparison.OrdinalIgnoreCase);
    }

    public static bool EsRuta(string rutaRelativa)
    {
        var r = Normalizar(rutaRelativa);
        if (r == null) return false;
        return string.Equals(r, "~/incidentes", StringComparison.OrdinalIgnoreCase)
            || r.StartsWith("~/incidentes/", StringComparison.OrdinalIgnoreCase)
            || r.StartsWith("~/handlers/incidentes_", StringComparison.OrdinalIgnoreCase);
    }

    // Windows ignora puntos y espacios al final de un nombre: "/incidentes./x"
    // abre incidentes\x. Sin esto ese URL esquivaria la comparacion (AccesoGlpi).
    private static string Normalizar(string ruta)
    {
        if (string.IsNullOrEmpty(ruta)) return null;
        var partes = ruta.Replace('\\', '/').Split('/');
        for (var i = 0; i < partes.Length; i++) partes[i] = partes[i].TrimEnd('.', ' ');
        return string.Join("/", partes);
    }

    public static IdentidadWindows Identidad(HttpContext ctx)
    {
        return AccesoAdmin.IdentidadEscritura(ctx);
    }

    // Una consulta por request (HttpContext.Items), nunca entre requests: un
    // rol quitado deja de valer en el siguiente request.
    public static RolIncidentesCuenta Rol(HttpContext ctx)
    {
        var guardado = ctx == null ? null : ctx.Items[ClaveRequest] as RolIncidentesCuenta;
        if (guardado != null) return guardado;
        var r = new RolIncidentesCuenta();
        var id = Identidad(ctx);
        if (id != null && Fuente != null)
        {
            try
            {
                var leido = Fuente.RolDe(id.Original);
                if (leido != null && RolIncidentes.Valido(leido.Rol)) r = leido;
            }
            catch (Exception ex)
            {
                if (ctx != null) ctx.Items[ClaveIncompleta] = true;
                DashboardHandler.Registrar("AccesoIncidentes.Rol", ex);
            }
        }
        if (ctx != null) ctx.Items[ClaveRequest] = r;
        return r;
    }

    // La consulta del rol fallo en este request: no es un "no" confirmado.
    // Solo lo lee incidentes_sesion para que la interfaz lo distinga.
    public static bool VerificacionIncompleta(HttpContext ctx)
    {
        return ctx != null && ctx.Items[ClaveIncompleta] is bool;
    }

    // Para AdminAccesoModulo. true = sigue; false = ya respondio (404 / 403).
    public static bool Revisar(HttpContext ctx, string ruta)
    {
        var esHandler = ruta.EndsWith(".ashx", StringComparison.OrdinalIgnoreCase);
        if (!Habilitado()) { NoEncontrado(ctx, esHandler); return false; }
        if (Identidad(ctx) == null) { Rechazar(ctx, esHandler, "Inicia sesion con tu cuenta de Windows."); return false; }
        if (string.Equals(Normalizar(ruta), RutaSesion, StringComparison.OrdinalIgnoreCase)) return true;
        if (PermisosIncidentes.Puede(Rol(ctx).Rol, AccionIncidentes.Ver)) return true;
        Rechazar(ctx, esHandler, null);
        return false;
    }

    // Para cada handler, antes de leer nada. accion null = solo interruptor e
    // identidad (incidentes_sesion). true = sigue; false = ya respondio.
    public static bool Exigir(HttpContext ctx, AccionIncidentes? accion)
    {
        if (!Habilitado()) { NoEncontrado(ctx, true); return false; }
        if (Identidad(ctx) == null) { Rechazar(ctx, true, "Inicia sesion con tu cuenta de Windows."); return false; }
        if (accion.HasValue && !PermisosIncidentes.Puede(Rol(ctx).Rol, accion.Value))
        {
            Rechazar(ctx, true, null);
            return false;
        }
        return AccesoAdmin.ExigirMismoOrigen(ctx);
    }

    private static void Rechazar(HttpContext ctx, bool json, string mensaje)
    {
        var r = ctx.Response;
        r.Clear();
        r.StatusCode = 403;
        r.TrySkipIisCustomErrors = true;
        r.Cache.SetCacheability(HttpCacheability.NoCache);
        var texto = mensaje ?? "No tienes acceso a esta parte de Gestion de incidentes.";
        if (json)
        {
            r.ContentType = "application/json; charset=utf-8";
            r.Write(new JavaScriptSerializer().Serialize(new Dictionary<string, object>
            {
                { "error", texto },
                { "tipo", "AccesoDenegado" },
            }));
        }
        else
        {
            r.ContentType = "text/html; charset=utf-8";
            r.Write("<!doctype html><meta charset=\"utf-8\"><title>Acceso restringido</title>" +
                    "<p>" + HttpUtility.HtmlEncode(texto) + "</p><p><a href=\"../dashboard.html\">Volver al tablero</a></p>");
        }
    }

    private static void NoEncontrado(HttpContext ctx, bool json)
    {
        var r = ctx.Response;
        r.Clear();
        r.StatusCode = 404;
        r.TrySkipIisCustomErrors = true;
        r.Cache.SetCacheability(HttpCacheability.NoCache);
        if (json)
        {
            r.ContentType = "application/json; charset=utf-8";
            r.Write(new JavaScriptSerializer().Serialize(new Dictionary<string, object>
            {
                { "error", "No encontrado." },
                { "tipo", "NoEncontrado" },
            }));
        }
        else
        {
            r.ContentType = "text/plain; charset=utf-8";
            r.Write("No encontrado.");
        }
    }
}
