<%@ WebHandler Language="C#" Class="ProductividadKpis" %>

// productividad_kpis.ashx - KPIs en vivo y periodos cerrados.
//
//   GET  ?desde=AAAA-MM-DD&hasta=AAAA-MM-DD[&fuente=CRIT|INC|AMBAS][&persona=N]
//        -> { contexto, kpis, detalle, sinAlias, estandares }   (en vivo)
//   GET  ?accion=periodos                       -> { periodos }
//   GET  ?accion=cerrado&corrida=N[&fuente=..]  -> { corrida, kpis, estandares }
//   POST { accion: "cerrar", desde, hasta, motivo }  (ADMIN)
//
// Que personas aparecen lo decide prod.tvf_Visible con @Actor.

using System.Collections.Generic;
using System.Data;
using System.Web;

public class ProductividadKpis : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoProductividad.Exigir(context, true)) return;
        ProductividadHttp.Responder(context, "productividad_kpis.ashx", delegate
        {
            ProductividadHttp.ExigirMetodo(context, "GET", "POST");
            var actor = ProductividadHttp.Actor(context);
            if (context.Request.HttpMethod == "POST") return Cerrar(actor, EntradaProductividad.DeJson(context.Request));

            var e = EntradaProductividad.DeQuery(context.Request);
            var accion = e.Codigo("accion", 20, false) ?? "VIVO";
            var fuente = e.Codigo("fuente", 5, false) ?? "AMBAS";
            if (accion == "PERIODOS")
                return new Dictionary<string, object> { { "periodos", ProductividadDb.Llamar("prod.usp_Periodo_Listar", actor, null).Conjunto(0) } };
            if (accion == "CERRADO")
            {
                var corrida = e.Entero("corrida", true);
                var c = ProductividadDb.Llamar("prod.usp_Periodo_Consultar", actor, delegate (System.Data.SqlClient.SqlCommand cmd)
                {
                    ProductividadDb.Entero(cmd, "@CorridaId", corrida);
                    ProductividadDb.Codigo(cmd, "@Fuente", fuente, 5);
                });
                return new Dictionary<string, object>
                {
                    { "corrida", c.Conjunto(0).Count > 0 ? c.Conjunto(0)[0] : null }, { "kpis", c.Conjunto(1) }, { "estandares", c.Conjunto(2) },
                };
            }
            if (accion != "VIVO") throw ProductividadError.Invalida("accion desconocida.");

            var desde = e.Fecha("desde", true);
            var hasta = e.Fecha("hasta", true);
            var persona = e.Entero("persona", false);
            var r = ProductividadDb.Llamar("prod.usp_Kpi_Consultar", actor, delegate (System.Data.SqlClient.SqlCommand cmd)
            {
                ProductividadDb.Fecha(cmd, "@Desde", desde);
                ProductividadDb.Fecha(cmd, "@Hasta", hasta);
                ProductividadDb.Codigo(cmd, "@Fuente", fuente, 5);
                ProductividadDb.Entero(cmd, "@PersonaId", persona);
            }, ProductividadDb.TimeoutKpis);
            return new Dictionary<string, object>
            {
                { "contexto", r.Conjunto(0).Count > 0 ? r.Conjunto(0)[0] : null },
                { "kpis", r.Conjunto(1) },
                { "detalle", r.Conjunto(2) },
                { "sinAlias", r.Conjunto(3) },
                { "estandares", r.Conjunto(4) },
            };
        });
    }

    private static object Cerrar(string actor, EntradaProductividad e)
    {
        if (e.Codigo("accion", 20, true) != "CERRAR") throw ProductividadError.Invalida("accion desconocida.");
        var desde = e.Fecha("desde", true);
        var hasta = e.Fecha("hasta", true);
        var motivo = e.Texto("motivo", 500, true);
        var r = ProductividadDb.Llamar("prod.usp_Periodo_Cerrar", actor, delegate (System.Data.SqlClient.SqlCommand cmd)
        {
            ProductividadDb.Fecha(cmd, "@Desde", desde);
            ProductividadDb.Fecha(cmd, "@Hasta", hasta);
            ProductividadDb.Texto(cmd, "@Motivo", motivo, 500);
            ProductividadDb.Salida(cmd, "@CorridaId", SqlDbType.Int);
        }, ProductividadDb.TimeoutKpis);
        return r.Conjunto(0).Count > 0 ? r.Conjunto(0)[0] : null;
    }

    public bool IsReusable { get { return false; } }
}
