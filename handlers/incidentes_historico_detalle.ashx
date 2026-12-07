<%@ WebHandler Language="C#" Class="IncidentesHistoricoDetalle" %>

// incidentes_historico_detalle.ashx - un registro del historico (crit) y los
// tickets de crit.TicketMA ligados por IncidenteId.
//
//   GET ?id=<IncidenteId>
//   -> { registro: { ..., SinRevisar?, Recortados? }, tickets: [ ... ] }
//   404 si no existe o esta anulado. Texto libre ya tapado
//   (App_Code/IncidentesHistorico.cs).

using System.Web;

public class IncidentesHistoricoDetalle : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoIncidentes.Exigir(context, AccionIncidentes.Ver)) return;
        IncidentesHttp.Responder(context, "incidentes_historico_detalle.ashx", delegate
        {
            if (context.Request.HttpMethod != "GET") throw new IncidentesError(405, "MetodoNoPermitido", "Solo GET.");
            var id = IncidentesContrato.Id(context.Request.QueryString["id"]);
            return IncidentesHistorico.Detalle(AccesoIncidentes.Identidad(context).Original, id);
        });
    }

    public bool IsReusable { get { return false; } }
}
