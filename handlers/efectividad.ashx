<%@ WebHandler Language="C#" Class="EfectividadHandler" %>

// Pestaña "Efectividad de iniciativas" (sitio/efectividad/). La lectura vive
// en App_Code/EfectividadQueries.cs; el calculo, en la base
// (60_efectividad_iniciativas.sql, una vez al dia).
//
// Solo lectura.
//
// PETICION
//   GET efectividad.ashx
//       -> { "hay_calculo": bool,
//            "corrida": { fecha_calculo, hoy, compromiso, logro, efectividad,
//                         iniciativas_medidas, iniciativas_en_medicion, ... },
//            "filas": [ { folio, titulo, prefijo, estado, categoria, orden,
//                         motivo, pct, comp, logro, base_mes, esperado_mes,
//                         despues_mes, hoy_mes, se_mide_desde, c1, c1c2, ... } ],
//            "categorias": [ { categoria, nivel, c1, director, po, so, manager } ],
//            "directores", "managers", "jerarquia", "jerarquia_mgr",
//            "meta", "hoy" }
//
// ERRORES ({error, tipo}, como experiencia.ashx)
//   405  no es GET.
//   500  la consulta fallo; mensaje saneado (DashboardHandler.MensajeSeguro).

using System;
using System.Collections.Generic;
using System.Web;
using System.Web.Script.Serialization;

// Ni la traza ni el mensaje crudo de SQL Server salen del servidor: el mismo
// criterio que experiencia.ashx (ManejadorConsulta).
public class EfectividadHandler : ManejadorConsulta
{
    protected override string Origen { get { return "efectividad.ashx"; } }

    protected override bool SoloGet { get { return true; } }

    protected override void Atender(HttpContext context, JavaScriptSerializer json)
    {
        CompresionRespuesta.EscribirJson(context, json.Serialize(EfectividadQueries.Construir()));
    }
}
