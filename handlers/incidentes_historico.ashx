<%@ WebHandler Language="C#" Class="IncidentesHistoricoLista" %>

// incidentes_historico.ashx - historico de solo lectura (crit.Incidente, el
// Excel de incidentes criticos). No cuenta en los KPIs en vivo.
//
//   GET ?desde=aaaa-mm-dd&hasta=aaaa-mm-dd&texto=...&pagina=n
//   -> { registros: [ ... hasta 100, mas reciente primero ],
//        resumen: { Total, Pagina, Paginas, PorPagina, SinFecha } }
//   Los dos dias son obligatorios e incluidos (max. 400 dias) y se comparan
//   contra la fecha guardada, sin zona. texto (max. 100) busca solo en
//   columnas de identificacion (sql/52). pagina: 1 si falta; la pagina la
//   corta la base (sql/57), despues de filtrar.
//
// Rol: cualquiera del modulo. Errores {error, tipo}: 400, 403, 404 (modulo
// apagado), 405, 500.

using System.Web;

public class IncidentesHistoricoLista : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoIncidentes.Exigir(context, AccionIncidentes.Ver)) return;
        IncidentesHttp.Responder(context, "incidentes_historico.ashx", delegate
        {
            var q = context.Request.QueryString;
            if (context.Request.HttpMethod != "GET") throw new IncidentesError(405, "MetodoNoPermitido", "Solo GET.");
            var periodo = IncidentesHistorico.Periodo(q["desde"], q["hasta"], q["texto"]);
            var pagina = IncidentesHistorico.Pagina(q["pagina"]);
            return IncidentesHistorico.Listar(AccesoIncidentes.Identidad(context).Original, periodo, pagina);
        });
    }

    public bool IsReusable { get { return false; } }
}
