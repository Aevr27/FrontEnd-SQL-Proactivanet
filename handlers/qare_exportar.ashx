<%@ WebHandler Language="C#" Class="QareExportarHandler" %>

// Tickets del boton "⬇ Descargar QARE" (descargar en qare/qare.js).
//
// Devuelve los tickets QARE del rango y los filtros que esta viendo el
// tablero; el XLSX lo arma el navegador. La consulta vive en
// App_Code/QareExportar.cs: el detalle sale de dbo.usp_CorreoQARE_Detalle y
// los filtros (con C1 y Lider) de la MISMA fuente filtrada que los seis
// dbo.usp_CorreoQARE_* (dbo.tvf_CorreoQARE_Base).
//
// Solo lectura: un EXEC de un SP de lectura y un SELECT, ningun
// INSERT/UPDATE/DELETE.
//
// PETICION (los mismos parametros que qare.ashx)
//   GET qare_exportar.ashx[?fecha_inicio=aaaa-mm-dd][&fecha_fin=aaaa-mm-dd]
//                         [&c1=...][&grupos=...][&lideres=...]
//   Fechas: QareContrato.Rango, el mismo default (15 dias que terminan hoy
//   en Mexico) y el mismo dia fin incluido. Filtros: BacklogUtil.Filtros,
//   listas separadas por comas; vacio = sin filtro.
//
// RESPUESTA 200
//   { "fechaInicio": "aaaa-mm-dd", "fechaFin": "aaaa-mm-dd", "total": 1234,
//     "tickets": [ { "CodigoTicket": "...", ... } ] }   // llaves: QareExportar.Columnas
//   Todo texto salvo los enteros del SP (banderas Es*/UsuarioConfirmo 0/1,
//   IntentosSolucion, ReasignacionesGrupo) y Caducada (0/1), que van numero.
//
// ERRORES ({error, tipo}, como qare.ashx)
//   400  fecha mal formada o rango invalido.
//   405  no es GET.
//   500  la consulta fallo; mensaje saneado (DashboardHandler.MensajeSeguro).

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Web;
using System.Web.Script.Serialization;

// Un rango largo pasa con facilidad de los 2 MB por omision: va sin tope
// (el de ManejadorConsulta).
public class QareExportarHandler : ManejadorConsulta
{
    protected override string Origen { get { return "qare_exportar.ashx"; } }

    protected override bool SoloGet { get { return true; } }

    protected override string TipoSolicitudInvalida(Exception ex)
    {
        return ex is QareSolicitudInvalida ? "SolicitudInvalida" : null;
    }

    protected override void Atender(HttpContext context, JavaScriptSerializer json)
    {
        DateTime inicio, fin;
        QareContrato.Rango(
            context.Request.QueryString["fecha_inicio"],
            context.Request.QueryString["fecha_fin"],
            DashboardDataInfo.HoyEnPresentacion(),
            out inicio, out fin);

        var tickets = QareExportar.Tickets(inicio, fin, BacklogUtil.Filtros(context.Request));

        context.Response.Write(json.Serialize(new Dictionary<string, object>
        {
            { "fechaInicio", Dia(inicio) },
            { "fechaFin", Dia(fin) },
            { "total", tickets.Count },
            { "tickets", tickets },
        }));
    }

    private static string Dia(DateTime d)
    {
        return d.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    }
}
