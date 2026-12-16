// Seccion "Causa raiz y atribucion" de Gestion de incidentes (inc.usp_Causa_*), para
// el reporte de afectaciones al eHUB. Una fila por registro, capturado
// (SITIO, inc.Incidente) o del Excel (EXCEL, crit.Incidente).
//
// La base decide todo: quien ve (las mismas reglas que el detalle), quien
// captura (solo COORDINADOR y ADMIN), los valores validos y la concurrencia
// (rowversion). Aqui solo se arma la llamada. @Actor sale de
// AccesoIncidentes.Identidad en el handler, nunca del formulario.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;

public static class IncidentesCausa
{
    // Los campos de inc.usp_Causa_Guardar; uno fuera de esta lista se rechaza
    // antes de abrir conexion (la base tambien lo rechaza: 51661).
    public static readonly string[] Campos = {
        "COMPONENTE", "ATRIBUCION", "CONFIRMADA", "PROVEEDOR", "CAUSA_RAIZ", "MINUTOS", "TRANSACCIONES",
        "FUENTE_TRANSACCIONES", "SLA", "SLA_NOTA", "RCA", "RCA_FECHA", "RCA_LIGA",
    };

    // -> { causa: {...} (siempre una fila; Version null = aun no se captura), cambios: [...] }
    public static Dictionary<string, object> Detalle(string actor, string origen, int id)
    {
        var r = IncidentesQueries.Ejecutar("inc.usp_Causa_Detalle", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@Origen", SqlDbType.VarChar, 10).Value = origen;
            cmd.Parameters.Add("@Id", SqlDbType.Int).Value = id;
        }, IncidentesQueries.Fila);
        return new Dictionary<string, object>
        {
            { "causa", r.Count > 0 && r[0].Count > 0 ? r[0][0] : null },
            { "cambios", r.Count > 1 ? r[1] : new List<Dictionary<string, object>>() },
        };
    }

    // version null = la seccion aun no tiene fila. Devuelve la version nueva (16 hex).
    public static string Guardar(string actor, string origen, int id, byte[] version, Dictionary<string, string> cambios)
    {
        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        using (var cmd = new SqlCommand("inc.usp_Causa_Guardar", cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@Origen", SqlDbType.VarChar, 10).Value = origen;
            cmd.Parameters.Add("@Id", SqlDbType.Int).Value = id;
            cmd.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = (object)version ?? DBNull.Value;
            var t = new DataTable();
            t.Columns.Add("Campo", typeof(string));
            t.Columns.Add("Valor", typeof(string));
            foreach (var kv in cambios) t.Rows.Add(kv.Key, (object)kv.Value ?? DBNull.Value);
            var p = cmd.Parameters.Add("@Cambios", SqlDbType.Structured);
            p.TypeName = "inc.CampoValorTipo";
            p.Value = t;
            var nueva = cmd.Parameters.Add("@VersionNueva", SqlDbType.Binary, 8);
            nueva.Direction = ParameterDirection.Output;
            cn.Open();
            cmd.ExecuteNonQuery();
            return IncidentesContrato.VersionTexto(nueva.Value);
        }
    }

    // Vacia = la primera captura; si no, los 16 hex que mando el detalle.
    public static byte[] VersionOpcional(string crudo)
    {
        return string.IsNullOrWhiteSpace(crudo) ? null : IncidentesContrato.VersionDe(crudo);
    }

    public static Dictionary<string, string> Cambios(string json)
    {
        return IncidentesContrato.Cambios(json, Campos);
    }
}
