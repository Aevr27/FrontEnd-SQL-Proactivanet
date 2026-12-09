// Puerta del modulo GLPI de PRUEBA (glpi/ y handlers/glpi_*): modelo central
// (AccesoModulo): el ADM global o quien tenga GLPI.OPERADOR vigente. Antes
// bastaba Acceso = ADM; ahora un ADMIN de Iniciativas no entra hasta que se
// le promueva o se le asigne OPERADOR (el cargador no esta desplegado en la
// VM). Requiere sql/53: sin ella nadie entra. El atajo de desarrollo local
// con rol ADM sigue entrando como antes.
//
// Todo permiso del modulo pasa por aqui (pagina, estaticos y handlers).
// adm.GlpiUsuario (sql/49, no aplicada) queda reemplazada por GLPI.OPERADOR.
//
// Apagado mientras GlpiApiUrl no este en Web.config: el sitio se despliega
// como ZIP del repositorio completo, asi que glpi/ llega a todo servidor; sin
// configuracion el modulo responde 404 y no consulta roles.

using System;
using System.Collections.Generic;
using System.Configuration;
using System.Web;
using System.Web.Script.Serialization;

public static class AccesoGlpi
{
    public const string ClaveUrl = "GlpiApiUrl";
    public const string MensajeSoloAdm = "Solo un administrador (ADM) o un operador de GLPI puede usar el cargador de GLPI.";

    // Las pruebas la cambian para no depender de Web.config.
    public static Func<string, string> LeerAjuste = delegate (string clave) { return ConfigurationManager.AppSettings[clave]; };

    public static bool Configurado()
    {
        return !string.IsNullOrWhiteSpace(LeerAjuste(ClaveUrl));
    }

    // Ruta relativa a la aplicacion (AppRelativeCurrentExecutionFilePath).
    public static bool EsRuta(string rutaRelativa)
    {
        var r = Normalizar(rutaRelativa);
        if (r == null) return false;
        return string.Equals(r, "~/glpi", StringComparison.OrdinalIgnoreCase)
            || r.StartsWith("~/glpi/", StringComparison.OrdinalIgnoreCase)
            || r.StartsWith("~/handlers/glpi_", StringComparison.OrdinalIgnoreCase);
    }

    // Windows ignora puntos y espacios al final de un nombre: "/glpi./x.html"
    // abre glpi\x.html. Sin esto ese URL esquivaria la comparacion por prefijo.
    private static string Normalizar(string ruta)
    {
        if (string.IsNullOrEmpty(ruta)) return null;
        var partes = ruta.Replace('\\', '/').Split('/');
        for (var i = 0; i < partes.Length; i++) partes[i] = partes[i].TrimEnd('.', ' ');
        return string.Join("/", partes);
    }

    private static bool Permite(HttpContext ctx)
    {
        if (AccesoDesarrolloLocal.Rol(ctx) == RolAdmin.Adm) return true;   // SOLO DESARROLLO LOCAL
        return AccesoModulo.De(ctx).Entra(AccesoModulo.Glpi);
    }

    // Para AdminAccesoModulo. true = sigue; false = ya respondio (404 / 403).
    public static bool Revisar(HttpContext ctx, string ruta)
    {
        var esHandler = ruta.EndsWith(".ashx", StringComparison.OrdinalIgnoreCase);
        if (!Configurado()) { NoEncontrado(ctx, esHandler); return false; }
        if (Permite(ctx)) return true;
        AccesoAdmin.Rechazar(ctx, esHandler, MensajeSoloAdm);
        return false;
    }

    // Para cada handler glpi_*, antes de leer nada. No depende de que el
    // modulo este registrado en Web.config. Incluye la revision de mismo
    // origen de AccesoAdmin.Exigir (CSRF con Autenticacion de Windows).
    public static bool Exigir(HttpContext ctx)
    {
        if (!Configurado()) { NoEncontrado(ctx, true); return false; }
        if (!Permite(ctx)) { AccesoAdmin.Rechazar(ctx, true, MensajeSoloAdm); return false; }
        return AccesoAdmin.ExigirMismoOrigen(ctx);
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
