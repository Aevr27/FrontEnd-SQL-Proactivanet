<%@ WebHandler Language="C#" Class="Reasignaciones" %>

// reasignaciones.ashx - Tablero de la pestaña Reasignaciones. Solo lectura.
//
//   GET reasignaciones.ashx[?fecha_inicio=aaaa-mm-dd][&fecha_fin=aaaa-mm-dd]
//                          [&c1=...][&grupos=...][&lideres=...][&actualizar=1]
//   Sin fechas, los 15 dias que terminan hoy. c1 / grupos / lideres son listas
//   separadas por comas (vacia = todos). actualizar=1 no usa lo guardado en
//   memoria (ReasignacionesQueries.Consultar). Server-Timing "rea_cache":
//   hit / miss / wait / off.
//
//   200 { fechaInicio, fechaFin,
//         kpi:          { ResueltosConHistorialCompleto, TicketsReasignados, PorcentajeTicketsReasignados|null,
//                         TicketsConRetornoGrupo, ReasignadosEvaluablesSLA, ReasignadosFueraSLA,
//                         PorcentajeReasignadosFueraSLA|null },
//         categorias:   [ { Categoria, TicketsResueltos, TicketsReasignados, PorcentajeTicketsReasignados } ],
//                       // hasta diez, por TicketsReasignados
//         distribucion: [ { Rango: "0".."5+", Tickets } ],   // siempre seis
//         tickets:      [ ...filas del result set 4... ],
//         avisos: [ "..." ], dataInfo }
//   400 fecha o rango invalido · 405 no es GET · 500 fallo la consulta.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Web;
using System.Web.Script.Serialization;

public class Reasignaciones : ManejadorConsulta
{
    protected override string Origen { get { return "reasignaciones.ashx"; } }

    protected override bool SoloGet { get { return true; } }

    protected override string TipoSolicitudInvalida(Exception ex)
    {
        return ex is ReasignacionesSolicitudInvalida ? "SolicitudInvalida" : null;
    }

    protected override string MensajeError(Exception ex)
    {
        return ReasignacionesQueries.MensajeError(ReasignacionesContrato.SpTablero, ex);
    }

    protected override void Atender(HttpContext context, JavaScriptSerializer json)
    {
        var q = context.Request.QueryString;
        DateTime inicio, fin;
        ReasignacionesContrato.Rango(q["fecha_inicio"], q["fecha_fin"],
            DashboardDataInfo.HoyEnPresentacion(), out inicio, out fin);

        // Antes que las filas: si una carga termina en medio, lo leido queda bajo
        // el sello viejo y la siguiente peticion ya no lo usa.
        var ultimaCarga = DashboardDataInfo.LeerUltimoEtlTickets();
        var r = ReasignacionesQueries.Consultar(inicio, fin,
            new ReasignacionesFiltro(q["c1"], q["grupos"], q["lideres"]), ultimaCarga, q["actualizar"] == "1");

        // Una fila por ticket resuelto, ~11 000 al mes: comprimida.
        CompresionRespuesta.EscribirJson(context, json.Serialize(new Dictionary<string, object>
        {
            { "fechaInicio", Dia(inicio) },
            { "fechaFin", Dia(fin) },
            { "kpi", r.Kpi },
            { "categorias", r.Categorias },
            { "distribucion", r.Distribucion },
            { "tickets", r.Tickets },
            { "avisos", r.Avisos },
            { "dataInfo", DashboardDataInfo.Periodo("Reasignaciones", ultimaCarga,
                ZonaSello.YaLocal, Dia(inicio), Dia(fin),
                "dbo.EtlLog (Proactivanet tickets) sobre " + ReasignacionesContrato.SpTablero).AJson() },
        }));
    }

    private static string Dia(DateTime d)
    {
        return d.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    }
}
