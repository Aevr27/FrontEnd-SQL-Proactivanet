<%@ WebHandler Language="C#" Class="ProductividadRegistro" %>

// productividad_registro.ashx - actividades, disponibilidad y auditoria.
//
//   GET  ?accion=actividades&desde&hasta[&persona]      -> { actividades }
//   GET  ?accion=disponibilidad&desde&hasta[&persona]   -> { turnos, ausencias }
//   GET  ?accion=auditoria&mes=AAAA-MM-01               -> { muestra }
//   POST { accion: "crear", token, fecha, inicio, fin, codigo, cantidad,
//          evidenciaFolio, evidenciaDetalle, incidenteFuente, incidenteId,
//          agente, resultado, comentario }        -> { id, nuevo, traslape }
//   POST { accion: "anular", id, motivo }
//   POST { accion: "turno", persona, desde, hasta, dias, inicio, fin, motivo }
//   POST { accion: "ausencia", persona, tipo, inicio, fin, nota }
//   POST { accion: "anularAusencia", id, motivo }
//   POST { accion: "revisarAuditoria", id, resultado, nota }
//
// La actividad se registra a nombre de @Actor: el navegador no elige persona.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Web;

public class ProductividadRegistro : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoProductividad.Exigir(context, true)) return;
        ProductividadHttp.Responder(context, "productividad_registro.ashx", delegate
        {
            ProductividadHttp.ExigirMetodo(context, "GET", "POST");
            var actor = ProductividadHttp.Actor(context);
            return context.Request.HttpMethod == "POST"
                ? Escribir(actor, EntradaProductividad.DeJson(context.Request))
                : Leer(actor, EntradaProductividad.DeQuery(context.Request));
        });
    }

    private static object Leer(string actor, EntradaProductividad e)
    {
        var accion = e.Codigo("accion", 20, true);
        if (accion == "AUDITORIA")
        {
            var mes = e.Fecha("mes", true);
            return new Dictionary<string, object>
            {
                { "muestra", ProductividadDb.Llamar("prod.usp_Auditoria_Listar", actor, delegate (SqlCommand c) { ProductividadDb.Fecha(c, "@Mes", mes); }).Conjunto(0) },
            };
        }
        var desde = e.Fecha("desde", true);
        var hasta = e.Fecha("hasta", true);
        var persona = e.Entero("persona", false);
        Action<SqlCommand> p = delegate (SqlCommand c)
        {
            ProductividadDb.Fecha(c, "@Desde", desde);
            ProductividadDb.Fecha(c, "@Hasta", hasta);
            ProductividadDb.Entero(c, "@PersonaId", persona);
        };
        if (accion == "ACTIVIDADES")
            return new Dictionary<string, object> { { "actividades", ProductividadDb.Llamar("prod.usp_Actividad_Listar", actor, p).Conjunto(0) } };
        if (accion == "DISPONIBILIDAD")
        {
            var r = ProductividadDb.Llamar("prod.usp_Disponibilidad_Listar", actor, p);
            return new Dictionary<string, object> { { "turnos", r.Conjunto(0) }, { "ausencias", r.Conjunto(1) } };
        }
        throw ProductividadError.Invalida("accion desconocida.");
    }

    private static object Escribir(string actor, EntradaProductividad e)
    {
        switch (e.Codigo("accion", 20, true))
        {
            case "CREAR":
            {
                var token = e.Guid("token");
                var fecha = e.Fecha("fecha", true);
                var inicio = e.Hora("inicio", false);
                var fin = e.Hora("fin", false);
                var codigo = e.Codigo("codigo", 6, true);
                var cantidad = e.Decimal("cantidad", false) ?? 1m;
                var folio = e.Texto("evidenciaFolio", 400, false);
                var detalle = e.Texto("evidenciaDetalle", 200, false);
                var fuente = e.Codigo("incidenteFuente", 4, false);
                var incidente = e.Entero("incidenteId", false);
                var agente = e.Entero("agente", false);
                var resultado = e.Texto("resultado", 60, false);
                var comentario = e.Texto("comentario", 280, false);
                var r = ProductividadDb.Llamar("prod.usp_Actividad_Crear", actor, delegate (SqlCommand c)
                {
                    c.Parameters.Add("@Token", SqlDbType.UniqueIdentifier).Value = token;
                    ProductividadDb.Fecha(c, "@Fecha", fecha);
                    ProductividadDb.Hora(c, "@Inicio", inicio);
                    ProductividadDb.Hora(c, "@Fin", fin);
                    ProductividadDb.Codigo(c, "@Codigo", codigo, 6);
                    ProductividadDb.Decimal(c, "@Cantidad", cantidad, 9, 2);
                    ProductividadDb.Texto(c, "@EvidenciaFolio", folio, 400);
                    ProductividadDb.Texto(c, "@EvidenciaDetalle", detalle, 200);
                    ProductividadDb.Codigo(c, "@IncidenteFuente", fuente, 4);
                    ProductividadDb.Entero(c, "@IncidenteId", incidente);
                    ProductividadDb.Entero(c, "@AgentePersonaId", agente);
                    ProductividadDb.Texto(c, "@Resultado", resultado, 60);
                    ProductividadDb.Texto(c, "@Comentario", comentario, 280);
                    ProductividadDb.Salida(c, "@ActividadId", SqlDbType.Int);
                    ProductividadDb.Salida(c, "@Traslape", SqlDbType.Int);
                    ProductividadDb.Salida(c, "@Nuevo", SqlDbType.Bit);
                });
                return new Dictionary<string, object>
                {
                    { "id", r.Salidas["ActividadId"] }, { "nuevo", r.Salidas["Nuevo"] }, { "traslape", r.Salidas["Traslape"] },
                };
            }
            case "ANULAR":
            {
                var id = e.Entero("id", true);
                var motivo = e.Texto("motivo", 500, true);
                ProductividadDb.Llamar("prod.usp_Actividad_Anular", actor, delegate (SqlCommand c)
                {
                    ProductividadDb.Entero(c, "@ActividadId", id);
                    ProductividadDb.Texto(c, "@Motivo", motivo, 500);
                });
                return new Dictionary<string, object> { { "ok", true } };
            }
            case "TURNO":
            {
                var persona = e.Entero("persona", true);
                var desde = e.Fecha("desde", true);
                var hasta = e.Fecha("hasta", true);
                var dias = e.Texto("dias", 7, false) ?? "1111111";
                var inicio = e.Hora("inicio", false);
                var fin = e.Hora("fin", false);
                var motivo = e.Texto("motivo", 500, false);
                var r = ProductividadDb.Llamar("prod.usp_Turno_Guardar", actor, delegate (SqlCommand c)
                {
                    ProductividadDb.Entero(c, "@PersonaId", persona);
                    ProductividadDb.Fecha(c, "@Desde", desde);
                    ProductividadDb.Fecha(c, "@Hasta", hasta);
                    c.Parameters.Add("@Dias", SqlDbType.Char, 7).Value = dias;
                    ProductividadDb.Hora(c, "@Inicio", inicio);
                    ProductividadDb.Hora(c, "@Fin", fin);
                    ProductividadDb.Texto(c, "@Motivo", motivo, 500);
                });
                return r.Conjunto(0).Count > 0 ? r.Conjunto(0)[0] : null;
            }
            case "AUSENCIA":
            {
                var persona = e.Entero("persona", true);
                var tipo = e.Codigo("tipo", 22, true);
                var inicio = e.FechaHora("inicio", true);
                var fin = e.FechaHora("fin", true);
                var nota = e.Texto("nota", 200, false);
                var r = ProductividadDb.Llamar("prod.usp_Ausencia_Agregar", actor, delegate (SqlCommand c)
                {
                    ProductividadDb.Entero(c, "@PersonaId", persona);
                    ProductividadDb.Codigo(c, "@Tipo", tipo, 22);
                    ProductividadDb.FechaHora(c, "@Inicio", inicio);
                    ProductividadDb.FechaHora(c, "@Fin", fin);
                    ProductividadDb.Texto(c, "@Nota", nota, 200);
                    ProductividadDb.Salida(c, "@AusenciaId", SqlDbType.Int);
                });
                return new Dictionary<string, object> { { "id", r.Salidas["AusenciaId"] } };
            }
            case "ANULARAUSENCIA":
            {
                var id = e.Entero("id", true);
                var motivo = e.Texto("motivo", 500, true);
                ProductividadDb.Llamar("prod.usp_Ausencia_Anular", actor, delegate (SqlCommand c)
                {
                    ProductividadDb.Entero(c, "@AusenciaId", id);
                    ProductividadDb.Texto(c, "@Motivo", motivo, 500);
                });
                return new Dictionary<string, object> { { "ok", true } };
            }
            case "REVISARAUDITORIA":
            {
                var id = e.Entero("id", true);
                var resultado = e.Codigo("resultado", 14, true);
                var nota = e.Texto("nota", 280, false);
                ProductividadDb.Llamar("prod.usp_Auditoria_Registrar", actor, delegate (SqlCommand c)
                {
                    ProductividadDb.Entero(c, "@AuditoriaId", id);
                    ProductividadDb.Codigo(c, "@Resultado", resultado, 14);
                    ProductividadDb.Texto(c, "@Nota", nota, 280);
                });
                return new Dictionary<string, object> { { "ok", true } };
            }
            default:
                throw ProductividadError.Invalida("accion desconocida.");
        }
    }

    public bool IsReusable { get { return false; } }
}
