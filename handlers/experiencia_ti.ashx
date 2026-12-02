<%@ WebHandler Language="C#" Class="ExperienciaTIaTI" %>

// Requerimientos de TI a TI por categoria y periodo, para el boton "Sin TI a
// TI" de la pestana Experiencia (experiencia/experiencia.js). La regla vive
// en App_Code/TicketTIaTI.cs y la lectura en App_Code/ExperienciaTIaTI.cs.
//
// Parametros (opcional):
//     anio=2026   año de la serie por mes, el mismo con el que se pidio
//                 experiencia.ashx. Por omision, el actual.

using System;
using System.Web;

public class ExperienciaTIaTI : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        // Tiempos en Server-Timing solo con la llave de Web.config Y ?diag=1
        // (DiagnosticoTiempos). "total" incluye la serializacion, que hace
        // DashboardHandler.Responder; el encabezado entra despues porque la
        // respuesta va en buffer.
        var diag = DiagnosticoTiempos.Desde(context.Request, ExperienciaQueries.LLAVE_DIAGNOSTICO);
        DashboardHandler.Responder(context, delegate
        {
            var anio = DashboardParams.Entero(context.Request, "anio", DashboardDataInfo.HoyEnPresentacion().Year);
            return ExperienciaQueries.TIaTI(anio, diag);
        });
        diag.Poner(context.Response);
    }

    public bool IsReusable { get { return false; } }
}
