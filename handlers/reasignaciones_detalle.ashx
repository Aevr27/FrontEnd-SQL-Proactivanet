<%@ WebHandler Language="C#" Class="ReasignacionesDetalle" %>

// reasignaciones_detalle.ashx - Trazabilidad de UN ticket, para el modal de la
// pestaña Reasignaciones. Solo lectura.
//
//   GET reasignaciones_detalle.ashx?ticket=INC 2026-000001
//
//   200 { ticket: { ... }, resumen: { ... }|null,
//         movimientos: [ { ...columnas del SP...,
//                          Clase: inicial|grupo|tecnico|escalamiento|otro,
//                          EsRegreso: bool } ],
//         regresosCoinciden: bool }   // false = sin marcas; vale el total del resumen
//   400 codigo invalido · 404 no existe · 405 no es GET · 500 fallo la consulta.

using System;
using System.Collections.Generic;
using System.Web;
using System.Web.Script.Serialization;

public class ReasignacionesDetalle : ManejadorConsulta
{
    protected override string Origen { get { return "reasignaciones_detalle.ashx"; } }

    protected override bool SoloGet { get { return true; } }

    protected override string TipoSolicitudInvalida(Exception ex)
    {
        return ex is ReasignacionesSolicitudInvalida ? "SolicitudInvalida" : null;
    }

    protected override string MensajeError(Exception ex)
    {
        return ReasignacionesQueries.MensajeError(ReasignacionesContrato.SpDetalle, ex);
    }

    protected override void Atender(HttpContext context, JavaScriptSerializer json)
    {
        var t = ReasignacionesQueries.Detalle(ReasignacionesContrato.Codigo(context.Request.QueryString["ticket"]));
        if (t == null)
        {
            EscribirError(context, json, 404, "El ticket no existe en la base.", "NoEncontrado");
            return;
        }
        CompresionRespuesta.EscribirJson(context, json.Serialize(new Dictionary<string, object>
        {
            { "ticket", t.Ticket },
            { "resumen", t.Resumen },
            { "movimientos", t.Movimientos },
            { "regresosCoinciden", t.RegresosCoinciden },
        }));
    }
}
