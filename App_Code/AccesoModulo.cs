// Autorizacion central por modulo (sql/53): que puede hacer una cuenta en
// cada modulo del tablero. Diseno, orden de migraciones y lo que falta por
// migrar: docs/AUTORIZACION_CENTRAL.md.
//
// REGLA (falla cerrado)
//   - Identidad: AccesoAdmin.IdentidadEscritura (la de IIS; con el atajo de
//     desarrollo local, la cuenta que ese atajo ya valido). Nunca algo que
//     mande el navegador.
//   - Una llamada a adm.usp_Autorizacion_Cuenta por request (HttpContext.Items),
//     nunca entre requests: un permiso quitado deja de valer en el siguiente.
//   - Consulta que falla, sin identidad o cuenta mal formada: nada
//     (Verificada = false distingue "fallo" de "no tiene").
//   - Entra a un modulo ACTIVO el ADM global, o quien tiene ahi un rol de
//     nivel vigente. Un permiso suelto (Nivel NULL, p. ej. VER_RESTRINGIDOS)
//     no abre el modulo.
//
// Iniciativas todavia NO se decide aqui: sigue en RolAdmin/AccesoAdmin
// (dbo.UsuariosAdmin.Acceso), que sql/53 mantiene sincronizado.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Web;

public sealed class RolModuloVigente
{
    public string Modulo;
    public string Rol;
    public int? Nivel;
    public bool AdministraModulo;
}

public sealed class AutorizacionCuenta
{
    public bool Verificada;
    public bool EsAdmGlobal;
    public readonly List<RolModuloVigente> Roles = new List<RolModuloVigente>();
    public readonly HashSet<string> ModulosActivos = new HashSet<string>(StringComparer.Ordinal);

    public static AutorizacionCuenta Nadie(bool verificada)
    {
        return new AutorizacionCuenta { Verificada = verificada };
    }

    public bool Entra(string modulo)
    {
        if (modulo == null || !ModulosActivos.Contains(modulo)) return false;
        if (EsAdmGlobal) return true;
        foreach (var r in Roles)
            if (r.Modulo == modulo && r.Nivel.HasValue) return true;
        return false;
    }

    public bool Tiene(string modulo, string rol)
    {
        if (modulo == null || !ModulosActivos.Contains(modulo)) return false;
        foreach (var r in Roles)
            if (r.Modulo == modulo && r.Rol == rol) return true;
        return false;
    }

    public bool Administra(string modulo)
    {
        if (modulo == null || !ModulosActivos.Contains(modulo)) return false;
        if (EsAdmGlobal) return true;
        foreach (var r in Roles)
            if (r.Modulo == modulo && r.AdministraModulo) return true;
        return false;
    }

    // El rol de nivel propio (sin contar el ADM global). Con mas de uno, que
    // la base no deberia permitir, el de MENOR nivel: ante la duda, menos.
    public string RolDeNivel(string modulo)
    {
        if (modulo == null || !ModulosActivos.Contains(modulo)) return null;
        RolModuloVigente elegido = null;
        foreach (var r in Roles)
            if (r.Modulo == modulo && r.Nivel.HasValue && (elegido == null || r.Nivel.Value < elegido.Nivel.Value)) elegido = r;
        return elegido == null ? null : elegido.Rol;
    }
}

// Lanza si no puede leer: eso cuenta como sin permisos.
public interface IFuenteAutorizacion
{
    AutorizacionCuenta De(string cuenta);
}

public sealed class FuenteAutorizacionSql : IFuenteAutorizacion
{
    public AutorizacionCuenta De(string cuenta)
    {
        var a = AutorizacionCuenta.Nadie(true);
        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        using (var cmd = new SqlCommand("adm.usp_Autorizacion_Cuenta", cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            cmd.Parameters.Add("@Usuario", SqlDbType.NVarChar, 4000).Value = cuenta ?? string.Empty;
            cn.Open();
            using (var r = cmd.ExecuteReader())
            {
                while (r.Read())
                {
                    if ((string)r["Ambito"] == "GLOBAL") { a.EsAdmGlobal = true; continue; }
                    a.Roles.Add(new RolModuloVigente
                    {
                        Modulo = (string)r["Modulo"],
                        Rol = (string)r["Rol"],
                        Nivel = r["Nivel"] is DBNull ? (int?)null : Convert.ToInt32(r["Nivel"]),
                        AdministraModulo = (bool)r["AdministraModulo"],
                    });
                }
                if (!r.NextResult()) throw new InvalidOperationException("adm.usp_Autorizacion_Cuenta no devolvio los modulos activos.");
                while (r.Read()) a.ModulosActivos.Add((string)r["Codigo"]);
            }
        }
        return a;
    }
}

public static class AccesoModulo
{
    public const string Incidentes = "INCIDENTES";
    public const string Glpi = "GLPI";
    public const string Iniciativas = "INICIATIVAS";

    // Las pruebas la cambian para no depender de SQL.
    public static IFuenteAutorizacion Fuente = new FuenteAutorizacionSql();

    private const string ClaveRequest = "AccesoModulo.Autorizacion";

    public static AutorizacionCuenta De(HttpContext ctx)
    {
        var guardada = ctx == null ? null : ctx.Items[ClaveRequest] as AutorizacionCuenta;
        if (guardada != null) return guardada;
        var id = AccesoAdmin.IdentidadEscritura(ctx);
        var a = Para(id == null ? null : id.Original, Fuente);
        if (ctx != null) ctx.Items[ClaveRequest] = a;
        return a;
    }

    public static AutorizacionCuenta Para(string cuenta, IFuenteAutorizacion fuente)
    {
        if (string.IsNullOrWhiteSpace(cuenta) || fuente == null) return AutorizacionCuenta.Nadie(true);
        try
        {
            return fuente.De(cuenta.Trim()) ?? AutorizacionCuenta.Nadie(false);
        }
        catch (Exception ex)
        {
            DashboardHandler.Registrar("AccesoModulo", ex);
            return AutorizacionCuenta.Nadie(false);
        }
    }

    // La regla de inc.tvf_Acceso (sql/54), para no consultar dos veces. La
    // base la vuelve a aplicar con @Actor en cada procedimiento, asi que si
    // divergieran el sitio solo podria mostrar de mas, nunca dejar hacer:
    // tools/tests/AutorizacionCentralSqlLocalDbSmoke.cs compara ambas.
    public static RolIncidentesCuenta RolEnIncidentes(AutorizacionCuenta a)
    {
        var r = new RolIncidentesCuenta();
        if (a == null || !a.ModulosActivos.Contains(Incidentes)) return r;
        r.Rol = a.EsAdmGlobal ? "ADMIN" : a.RolDeNivel(Incidentes);
        if (!RolIncidentes.Valido(r.Rol)) { r.Rol = null; return r; }
        // El ADM global ve todo; el ADMIN del modulo y los demas, solo con el
        // permiso explicito (incidentes de seguridad). Igual que inc.tvf_Acceso.
        r.VeRestringidos = a.EsAdmGlobal || a.Tiene(Incidentes, "VER_RESTRINGIDOS");
        return r;
    }
}
