<%@ WebHandler Language="C#" Class="AdminIniciativasRca" %>

// RCA de un Problem YA creado (detalle del registro de Iniciativas, solo
// ADM): ver y registrar / corregir "¿Cuenta con RCA?" y su motivo (sql/66,
// App_Code/RcaProblem.cs).
//
//   GET  ?folio=          -> 200 { disponible, codigo, estado, es_problem,
//                                  cerrado, rca (tal cual), rca_valor (Si |
//                                  No | null), rca_explicacion, editable,
//                                  motivo_no_editable }
//                           404 ProblemNoExiste;  disponible = false sin sql/66
//   POST folio, rca_cuenta (Si | No), rca_explicacion (opcional, solo con No)
//     -> 200 { guardada: true, cambio, ... lo releido }
//        422 RcaInvalido / FaltaRca / ExplicacionLarga / NoEsProblem
//        409 ProblemCerrado (la base lo decide con la fila bloqueada)
//        404 ProblemNoExiste;  501 RcaNoDisponible (sin sql/66)
//        500 EscrituraNoConfirmada (no se sabe si se guardo)
//   403 antes de leer nada: ExigirAdm (anonimo, VIEWER, MOD). SinUsuario:
//   sin identidad que firme no se guarda. 405 otro metodo.
//
// Abierto / cerrado y "es Problem" NO se confian a la pagina: los vuelve a
// decidir adm.usp_Problem_GuardarRca con la fila bloqueada.

using System;
using System.Collections.Generic;
using System.Web;

public class AdminIniciativasRca : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoAdmin.ExigirAdm(context, RcaProblem.MensajeSoloAdm)) return;

        DashboardHandler.Responder(context, delegate
        {
            var req = context.Request;
            var esGet = string.Equals(req.HttpMethod, "GET", StringComparison.OrdinalIgnoreCase);
            var esPost = string.Equals(req.HttpMethod, "POST", StringComparison.OrdinalIgnoreCase);
            if (!esGet && !esPost) return Error(context, 405, "Usa GET o POST.", "MetodoNoPermitido");

            IdentidadWindows firma = null;
            if (esPost)
            {
                firma = AccesoAdmin.IdentidadEscritura(context);
                if (firma == null) return Error(context, 403, "Sin usuario autenticado no se guarda nada.", "SinUsuario");
            }

            var folio = ((esGet ? req.QueryString["folio"] : req.Form["folio"]) ?? "").Trim();
            if (folio.Length == 0) return Error(context, 400, "Falta el folio del Problem.", "SinFolio");

            CapturaRca captura = null;
            if (esPost)
            {
                var falla = RcaProblem.Leer(req.Form, out captura);
                if (falla == null && captura == null) falla = new FallaRca(422, "FaltaRca", RcaProblem.MensajeFalta);
                if (falla != null) return Falla(context, falla);
            }

            var almacen = RcaProblem.Almacen;
            if (!almacen.Disponible())
            {
                if (esPost) return Falla(context, new FallaRca(501, "RcaNoDisponible", RcaProblem.MensajeNoDisponible));
                return new Dictionary<string, object> { { "disponible", false }, { "codigo", folio } };
            }

            if (esGet)
            {
                var d = almacen.Leer(folio);
                if (d == null) return Error(context, 404, "La iniciativa no existe.", "ProblemNoExiste");
                d["disponible"] = true;
                return d;
            }

            bool cambio;
            try
            {
                cambio = almacen.Guardar(folio, captura, firma.Original);
            }
            catch (ErrorRca ex)
            {
                context.Response.StatusCode = ex.EstadoHttp;
                context.Response.TrySkipIisCustomErrors = true;
                return new Dictionary<string, object>
                {
                    { "error", ex.Message }, { "numero", ex.Numero }, { "tipo", ex.Tipo }, { "guardada", false },
                };
            }
            catch (Exception ex)
            {
                // Un tiempo agotado puede llegar despues del COMMIT: no se
                // afirma que NO se guardo.
                DashboardHandler.Registrar("admin_iniciativas_rca.ashx", ex);
                context.Response.StatusCode = 500;
                context.Response.TrySkipIisCustomErrors = true;
                return new Dictionary<string, object>
                {
                    { "error", "No se pudo confirmar el guardado del RCA: " + DashboardHandler.MensajeSeguro(ex) + " Vuelve a abrir el Problem antes de reintentar." },
                    { "tipo", "EscrituraNoConfirmada" }, { "guardada", null },
                };
            }

            Dictionary<string, object> salida = null;
            try { salida = almacen.Leer(folio); }
            catch (Exception ex) { DashboardHandler.Registrar("admin_iniciativas_rca.ashx", ex); }
            salida = salida ?? new Dictionary<string, object> { { "codigo", folio } };
            salida["disponible"] = true;
            salida["guardada"] = true;
            salida["cambio"] = cambio;
            return salida;
        });
    }

    private static object Falla(HttpContext context, FallaRca f)
    {
        context.Response.StatusCode = f.EstadoHttp;
        context.Response.TrySkipIisCustomErrors = true;
        var salida = f.ComoJson();
        salida["guardada"] = false;
        return salida;
    }

    private static object Error(HttpContext context, int estado, string mensaje, string tipo)
    {
        context.Response.StatusCode = estado;
        context.Response.TrySkipIisCustomErrors = true;
        return new Dictionary<string, object> { { "error", mensaje }, { "tipo", tipo } };
    }

    public bool IsReusable { get { return false; } }
}
