<%@ WebHandler Language="C#" Class="ExperienciaSoria" %>

// Tarjeta "Tickets atendidos por Soria" de Experiencia (pedirSoria en
// experiencia/experiencia.js). La regla vive en dbo.usp_Soria_KPIs; ver
// App_Code/ExperienciaSoria.cs.
//
// Parametros (GET):
//
//     modo=slot|mes   obligatorio.
//     slot=n          modo slot: 0 = SLOT actual (por omision 0).
//     mes=aaaa-mm     modo mes: obligatorio.
//
// Respuesta:
//
//     { "modo": "slot", "periodo": 0, "atendidos": 2301, "promedioSegundos": 65.09 }
//
// atendidos / promedioSegundos pueden ser null (sin fila, o AVG sin tickets).
// Errores: 500 con {error, tipo} (DashboardHandler.Responder).

using System.Web;

public class ExperienciaSoria : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        DashboardHandler.Responder(context, delegate
        {
            var q = context.Request.QueryString;
            var modo = (q["modo"] ?? "").Trim().ToLowerInvariant();
            return ExperienciaQueries.Soria(modo, DashboardParams.Entero(context.Request, "slot", 0), q["mes"]);
        });
    }

    public bool IsReusable { get { return false; } }
}
