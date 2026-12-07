// Administracion de asignaciones del modelo central (sql/53): listar y fijar
// los roles de una cuenta en uno o mas modulos. Quien puede hacer que lo
// decide la base con @Actor (ADM global, o administrador de ESE modulo; nadie
// su propia cuenta); el handler que llame solo pone la puerta de su modulo.
// @Actor sale SIEMPRE de la identidad del request, nunca del formulario.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;

public sealed class AsignacionesModulo
{
    public List<Dictionary<string, object>> Cuentas;
    public List<Dictionary<string, object>> Roles;
}

public static class AutorizacionAdmin
{
    public static AsignacionesModulo Listar(string actor, string modulo)
    {
        var a = new AsignacionesModulo { Cuentas = new List<Dictionary<string, object>>(), Roles = new List<Dictionary<string, object>>() };
        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        using (var cmd = new SqlCommand("adm.usp_Autorizacion_Listar", cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            cmd.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor ?? string.Empty;
            cmd.Parameters.Add("@Modulo", SqlDbType.VarChar, 30).Value = (object)modulo ?? DBNull.Value;
            cn.Open();
            using (var r = cmd.ExecuteReader())
            {
                while (r.Read()) a.Cuentas.Add(IncidentesQueries.Fila(r));
                if (r.NextResult())
                    while (r.Read()) a.Roles.Add(IncidentesQueries.Fila(r));
            }
        }
        return a;
    }

    // Deja vigentes en `modulos` exactamente `roles` (pares modulo, rol) y
    // desactiva el resto. version = la VersionModulo que vio quien edita
    // (null = la cuenta no tenia filas en esos modulos). Devuelve la nueva.
    public static string Asignar(string actor, string usuario, string nombre, string correo, string motivo,
                                 IEnumerable<string> modulos, IEnumerable<KeyValuePair<string, string>> roles, byte[] version)
    {
        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        using (var cmd = new SqlCommand("adm.usp_Autorizacion_Asignar", cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            // nvarchar(4000): con el tamano exacto ADO.NET truncaria en silencio
            // y se guardaria otra cuenta; asi llega entera y la base la mide.
            cmd.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor ?? string.Empty;
            cmd.Parameters.Add("@Usuario", SqlDbType.NVarChar, 4000).Value = (object)usuario ?? DBNull.Value;
            cmd.Parameters.Add("@Nombre", SqlDbType.NVarChar, 4000).Value = (object)nombre ?? DBNull.Value;
            cmd.Parameters.Add("@Correo", SqlDbType.NVarChar, 4000).Value = (object)correo ?? DBNull.Value;
            cmd.Parameters.Add("@Motivo", SqlDbType.NVarChar, 4000).Value = (object)motivo ?? DBNull.Value;
            var tm = new DataTable();
            tm.Columns.Add("Codigo", typeof(string));
            foreach (var m in modulos) tm.Rows.Add(m);
            var pm = cmd.Parameters.Add("@Modulos", SqlDbType.Structured);
            pm.TypeName = "adm.CodigoAutorizacionTipo";
            pm.Value = tm;
            var tr = new DataTable();
            tr.Columns.Add("Modulo", typeof(string));
            tr.Columns.Add("Rol", typeof(string));
            foreach (var x in roles) tr.Rows.Add(x.Key, x.Value);
            var pr = cmd.Parameters.Add("@Roles", SqlDbType.Structured);
            pr.TypeName = "adm.AsignacionAutorizacionTipo";
            pr.Value = tr;
            cmd.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = (object)version ?? DBNull.Value;
            var nueva = cmd.Parameters.Add("@VersionNueva", SqlDbType.Binary, 8);
            nueva.Direction = ParameterDirection.Output;
            cn.Open();
            cmd.ExecuteNonQuery();
            return IncidentesContrato.VersionTexto(nueva.Value);
        }
    }

    // Solo los THROW 517xx de sql/53: su texto no lleva nada del servidor.
    // false = otro error, que sigue el camino generico.
    public static bool Estado(SqlException ex, out int estado, out string tipo)
    {
        estado = 0; tipo = null;
        if (ex == null || ex.Number < 51700 || ex.Number > 51799) return false;
        switch (ex.Number)
        {
            case 51701: case 51710: case 51712: estado = 403; tipo = "SinPermiso"; break;
            case 51704: case 51706: estado = 404; tipo = "NoEncontrado"; break;
            case 51707: estado = 409; tipo = "Desactualizado"; break;
            case 51708: estado = 409; tipo = "SinCambios"; break;
            case 51711: estado = 409; tipo = "Duplicado"; break;
            default: estado = 400; tipo = "SolicitudInvalida"; break;
        }
        return true;
    }
}
