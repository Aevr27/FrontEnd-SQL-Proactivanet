<%@ WebHandler Language="C#" Class="OrquestacionHandler" %>

// Pestaña "Orquestación" (sitio/orquestacion/). La lectura vive en
// App_Code/OrquestacionQueries.cs; las reglas de cada indicador, en las vistas
// del 77 (77_tablero_orquestacion.sql) sobre el esquema orq.
//
// Solo lectura.
//
// PETICION
//   GET orquestacion.ashx
//       -> { "hay_datos": bool,
//            "carga": { numero, archivo, fecha, jobs_en_excel, advertencias,
//                       advertencias_por_tipo: [ { hoja, tipo, cuantas } ] },
//            "parametros": { EjecucionesConsumidasDia },   (sin costos: ver
//                            OrquestacionQueries.LeerParametros)
//            "jobs":      { cols: [...], filas: [[...]] }   (orq.vw_TableroJob)
//            "decomisos": { cols, filas }                    (orq.vw_TableroDecomiso)
//            "historico": { cols, filas }                    (orq.AvanceDiario)
//            "campos": [ { letra, nombre } ], "meta", "hoy" }
//   GET orquestacion.ashx?detalle=1
//       -> { "hay_datos": bool, "detalle": { cols, filas } } (orq.vw_TableroDetalle)
//
// ERRORES ({error, tipo}, como efectividad.ashx)
//   405  no es GET.
//   500  la consulta fallo; mensaje saneado (DashboardHandler.MensajeSeguro).

using System;
using System.Collections.Generic;
using System.Web;
using System.Web.Script.Serialization;

// Ni la traza ni el mensaje crudo de SQL Server salen del servidor: el mismo
// criterio que efectividad.ashx (ManejadorConsulta).
public class OrquestacionHandler : ManejadorConsulta
{
    protected override string Origen { get { return "orquestacion.ashx"; } }

    protected override bool SoloGet { get { return true; } }

    protected override void Atender(HttpContext context, JavaScriptSerializer json)
    {
        var detalle = context.Request.QueryString["detalle"] == "1";
        CompresionRespuesta.EscribirJson(context, json.Serialize(detalle
            ? OrquestacionQueries.Detalle()
            : OrquestacionQueries.Construir()));
    }
}
