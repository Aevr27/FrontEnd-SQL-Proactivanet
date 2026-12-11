<%@ WebHandler Language="C#" Class="IncidentesHistoricoDetalle" %>

// incidentes_historico_detalle.ashx - un registro del historico (crit) y los
// tickets de crit.TicketMA ligados por IncidenteId.
//
//   GET ?id=<IncidenteId>
//   -> { registro: { ..., SinRevisar?, Recortados? }, tickets: [ ... ], bitacora }
//   404 si no existe o esta anulado. Texto libre ya tapado
//   (App_Code/IncidentesHistorico.cs). BitacoraIM y Observaciones solo van
//   (bitacora: true) si el rol que la puerta leyo para ESTE request es del
//   equipo; no hay parametro que lo pida.

using System.Web;

public class IncidentesHistoricoDetalle : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoIncidentes.Exigir(context, AccionIncidentes.Ver)) return;
        IncidentesHttp.Responder(context, "incidentes_historico_detalle.ashx", delegate
        {
            if (context.Request.HttpMethod != "GET") throw new IncidentesError(405, "MetodoNoPermitido", "Esta consulta solo acepta GET.");
            var id = IncidentesContrato.Id(context.Request.QueryString["id"]);
            var verBitacora = PermisosIncidentes.Puede(AccesoIncidentes.Rol(context).Rol, AccionIncidentes.VerBitacoraHistorica);
            return IncidentesHistorico.Detalle(AccesoIncidentes.Identidad(context).Original, id, verBitacora);
        });
    }

    public bool IsReusable { get { return false; } }
}
