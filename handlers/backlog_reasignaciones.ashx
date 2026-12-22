<%@ WebHandler Language="C#" Class="BacklogReasignaciones" %>

// backlog_reasignaciones.ashx - KPI y tabla de reasignaciones del Backlog
// abierto. Solo lectura. Reglas y origen: App_Code/BacklogEscalamiento.cs.
//
//   GET backlog_reasignaciones.ashx[?c1=...][&grupos=...][&lideres=...]
//   Listas separadas por comas (vacia = todos). Sin fecha: son datos en vivo.
//
//   200 { kpi: { AbiertosMultiplesCambios, AbiertosConPingPong },
//         tickets: [ { CodigoTicket, IdProactivanet|null, Prioridad, EstadoSLA, GrupoActual,
//                      Lider, DiasBacklog, CambiosGrupo, Regresos } ],   // en el orden del SP
//         avisos: [ "..." ] }
//   405 no es GET · 500 fallo la consulta.

using System;
using System.Web;
using System.Web.Script.Serialization;

public class BacklogReasignaciones : ManejadorConsulta
{
    protected override string Origen { get { return "backlog_reasignaciones.ashx"; } }

    protected override bool SoloGet { get { return true; } }

    protected override string MensajeError(Exception ex)
    {
        return ReasignacionesQueries.MensajeError(BacklogEscalamiento.Sp, ex);
    }

    protected override void Atender(HttpContext context, JavaScriptSerializer json)
    {
        CompresionRespuesta.EscribirJson(context,
            json.Serialize(BacklogEscalamiento.Consultar(QaFiltroOrg.Leer(context.Request))));
    }
}
