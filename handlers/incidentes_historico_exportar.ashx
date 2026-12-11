<%@ WebHandler Language="C#" Class="IncidentesHistoricoExportar" %>

// incidentes_historico_exportar.ashx - todo el historico filtrado, para el
// Excel que arma el navegador (incidentes.js, descargarHistorico).
//
//   GET con los mismos parametros que incidentes_historico.ashx, sin pagina
//   -> { registros: [ columnas de la hoja "Masivo", cronologico ],
//        bitacora: bool, total }
//   bitacora: BitacoraIM / Observaciones solo si el rol de ESTE request es
//   del equipo. 501 si la base no tiene sql/61. Texto libre ya tapado.

using System.Web;

public class IncidentesHistoricoExportar : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoIncidentes.Exigir(context, AccionIncidentes.Ver)) return;
        IncidentesHttp.Responder(context, "incidentes_historico_exportar.ashx", delegate
        {
            var q = context.Request.QueryString;
            if (context.Request.HttpMethod != "GET") throw new IncidentesError(405, "MetodoNoPermitido", "Esta consulta solo acepta GET.");
            var periodo = IncidentesHistorico.Periodo(q["desde"], q["hasta"], q["texto"]);
            foreach (var c in IncidentesHistorico.CamposFiltro)
                periodo.Valores[c[0]] = IncidentesHistorico.Valores(q.GetValues(c[0]), c[0]);
            periodo.TipoRegistro = IncidentesContrato.TipoRegistro(q["registro"]);
            var verBitacora = PermisosIncidentes.Puede(AccesoIncidentes.Rol(context).Rol, AccionIncidentes.VerBitacoraHistorica);
            var d = IncidentesHistorico.Exportar(AccesoIncidentes.Identidad(context).Original, periodo, verBitacora);
            if (d == null) throw new IncidentesError(501, "SinMigracion", "La descarga en Excel aun no esta instalada en la base (sql/61).");
            return d;
        });
    }

    public bool IsReusable { get { return false; } }
}
