<%@ WebHandler Language="C#" Class="AdminIniciativasGestion" %>

// Gestion directa de ADM: "Crear iniciativa" (Administracion) y "Modificar"
// (detalle del registro). Valida en el servidor y, con la persistencia
// activa (PersistenciaGestionAdmin, App_Code/GestionIniciativaAdmin.cs),
// guarda por adm.usp_GestionAdmin_* (ver el final de este encabezado).
//
//   POST handlers/admin_iniciativas_gestion.ashx   (multipart/form-data)
//     accion=crear      tipo (prefijo), tipo_iniciativa, tipo_agrupado,
//                       estado (declarados: no se derivan del prefijo),
//                       subestado (opcional; solo se guarda con sql/27),
//                       f_entrega_analisis (aaaa-mm-dd; vacio = hoy), po,
//                       so, titulo, descripcion, observaciones, pares
//                       cat_ruta / cat_pct (cero o mas categorias, cada una
//                       con su % en %) y el archivo "rca" (se mira que
//                       llego; no se guarda). La volumetria no se captura:
//                       es calculada (admin_iniciativas_volumetria.ashx).
//                       rca_cuenta (Si | No) + rca_explicacion (opcional,
//                       con No): obligatorio en Problem con sql/66; se
//                       guarda con el alta en UNA transaccion
//                       (App_Code/RcaProblem.cs). 422 / 501 antes de la base.
//     accion=modificar  folio (identifica; nunca cambia), titulo,
//                       descripcion, observaciones, f_analisis, f_solucion,
//                       f_cierre, estado, subestado (cada uno solo si se
//                       envia), pares pct_categoria / pct_valor (las YA
//                       ligadas; pct_tipo_agrupado paralelo y opcional:
//                       declara la agrupacion de una ligada que no la
//                       tiene), agregar_categoria / agregar_pct /
//                       agregar_tipo_iniciativa / agregar_tipo_agrupado
//                       (paralelos; tipos obligatorios) y
//                       quitar_categoria (repetible). fcat_categoria /
//                       fcat_analisis se rechazan: la fecha de analisis
//                       es una por iniciativa (f_analisis)
//
//   Con la persistencia APAGADA:
//   501  valida: { "valida": true, "guardada": false, "plan" (lo que se
//                  guardaria: fechas del alta, de cada categoria ligada y
//                  "pendientes"; PlanGestionAdmin.cs),
//                  "persistencia": "no_habilitada", "persistencia_motivo",
//                  "bloqueos": [...], "cambios", "faltantes", "advertencias",
//                  "codigo": null, ... , "error", "tipo": "PersistenciaNoHabilitada" }
//        501 y no 200 a proposito: nada se guardo, ningun cliente debe
//        poder leerlo como exito.
//   422  invalida: la misma forma con "valida": false y errores [{campo, mensaje}]
//        (con "catalogo_revisado": false si fallo el formato y no se llego a
//        la base).
//   503  no se pudo leer el catalogo o el registro: { error, tipo:
//        "ValidacionNoDisponible" }. No dice que sea valida.
//   400  accion desconocida;  405 si no es POST;  413 cuerpo demasiado grande.
//   403  AccesoAdmin.ExigirAdm: VIEWER, anonimo, consulta de rol fallida
//        (AccesoDenegado) y MOD (RolInsuficiente),
//        antes de leer nada. SinUsuario: con la persistencia activa y nadie
//        que firme (AccesoAdmin.IdentidadEscritura), tambien antes de leer.
//
// PersistenciaGestionAdmin.Habilitada = const true (2026-10-14): la rama 4
// (EscritorGestionAdminSql -> adm.usp_GestionAdmin_*, de sql/18) escribe:
//   200 { guardada: true, codigo, ... } (el Codigo solo existe si la base
//       confirmo el alta);
//   409 { error, numero, tipo: TopeExcedido | CategoriaRepetida |
//       DatoInvalido | CodigoNoEmitido | EscrituraRechazada, guardada: false }
//       si el procedimiento rechaza (THROW antes del COMMIT: nada se guarda);
//   409 { tipo: PendienteSinRegla, pendientes, guardada: false } si el plan
//       tiene algo sin regla (quitar categoria);
//   500 { tipo: EscrituraNoConfirmada, guardada: null } si falla otra cosa
//       (no se sabe si se guardo).

using System;
using System.Collections.Generic;
using System.Web;

public class AdminIniciativasGestion : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoAdmin.ExigirAdm(context, "Solo un administrador (ADM) puede crear o modificar iniciativas directamente.")) return;

        DashboardHandler.Responder(context, delegate
        {
            var req = context.Request;
            if (!string.Equals(req.HttpMethod, "POST", StringComparison.OrdinalIgnoreCase))
                return Error(context, 405, "Usa POST.", "MetodoNoPermitido");

            // Quien firma la escritura, antes de leer nada: la identidad
            // Windows o, solo en desarrollo local, la cuenta del atajo
            // (AccesoAdmin.IdentidadEscritura). Sin firma no se guarda.
            IdentidadWindows firma = null;
            if (PersistenciaGestionAdmin.Activa())
            {
                firma = AccesoAdmin.IdentidadEscritura(context);
                if (firma == null)
                    return Error(context, 403, "Sin usuario autenticado no se guarda nada.", "SinUsuario");
            }

            string accion;
            PeticionCrearAdmin crear = null;
            PeticionModificarAdmin modificar = null;
            try
            {
                accion = req.Form["accion"];
                if (accion == "crear")
                {
                    var archivoRca = req.Files[SolicitudIniciativa.CRca];
                    crear = PeticionCrearAdmin.DesdeFormulario(req.Form, archivoRca != null && archivoRca.ContentLength > 0);
                }
                else if (accion == "modificar")
                {
                    modificar = PeticionModificarAdmin.DesdeFormulario(req.Form);
                }
                else return Error(context, 400, "Acci\u00f3n desconocida: usa crear o modificar.", "AccionDesconocida");
            }
            catch (HttpException ex)
            {
                DashboardHandler.Registrar("admin_iniciativas_gestion.ashx", ex);
                return Error(context, 413, "La petici\u00f3n o el archivo adjunto son demasiado grandes.", "SolicitudDemasiadoGrande");
            }

            // 1) Formato, sin base.
            var validador = new ValidadorGestionAdmin();
            var formato = crear != null ? validador.FormatoCrear(crear) : validador.FormatoModificar(modificar);
            if (!formato.Valida) return Invalida(context, formato);

            // 1b) "¿Cuenta con RCA?" del alta (sql/66, App_Code/RcaProblem.cs):
            //     obligatorio en un Problem si la base ya lo guarda; en otro
            //     tipo, o sin sql/66, una captura se rechaza (nunca se tira).
            //     Modificar no lo lleva: el RCA de un Problem existente va por
            //     admin_iniciativas_rca.ashx.
            CapturaRca rca = null;
            if (crear != null)
            {
                var falla = RcaProblem.Leer(req.Form, out rca);
                if (falla == null)
                {
                    var disponible = (rca != null || TiposSolicitud.EsProblem(crear.Tipo))
                        && RcaProblem.DisponibleSeguro("admin_iniciativas_gestion.ashx");
                    falla = RcaProblem.ParaAlta(crear.Tipo, rca, disponible);
                }
                if (falla != null)
                {
                    context.Response.StatusCode = falla.EstadoHttp;
                    context.Response.TrySkipIisCustomErrors = true;
                    var salidaRca = falla.ComoJson();
                    salidaRca["valida"] = false;
                    salidaRca["guardada"] = false;
                    return salidaRca;
                }
            }
            else if (!string.IsNullOrWhiteSpace(req.Form[RcaProblem.CCuenta]))
            {
                return Error(context, 422, "El RCA de un Problem existente se cambia con \u00abRCA\u00bb en su detalle, no con Modificar.", "RcaEnModificar");
            }

            // 2) Catalogo / registro: la autoridad. Si no se puede leer, no se
            //    dice nada de la validez.
            ResultadoGestionAdmin r;
            var servicio = new GestionIniciativaAdminService();
            try
            {
                r = crear != null ? servicio.Crear(crear) : servicio.Modificar(modificar);
            }
            catch (Exception ex)
            {
                DashboardHandler.Registrar("admin_iniciativas_gestion.ashx", ex);
                return Error(context, 503,
                    "No se pudo validar contra el cat\u00e1logo: " + DashboardHandler.MensajeSeguro(ex), "ValidacionNoDisponible");
            }
            if (!r.Valida) return Invalida(context, r);

            // 3) El plan: lo que se guardaria (fechas incluidas).
            var hoy = DashboardDataInfo.HoyEnPresentacion();
            var planCrear = crear != null ? PlanificadorGestionAdmin.Crear(crear, r, hoy) : null;
            var planMod = crear == null ? PlanificadorGestionAdmin.Modificar(modificar, servicio.Actual, r, hoy) : null;
            var pendientes = planCrear != null ? planCrear.Pendientes : planMod.Pendientes;
            var salida = r.ComoJson();
            salida["plan"] = planCrear != null ? planCrear.ComoJson() : planMod.ComoJson();

            // 4) Escritura: SOLO con la persistencia activa
            //    (PersistenciaGestionAdmin) y sin pendientes. Depende de
            //    sql/18 y ADM_04 en la VM (aplicados 2026-10-14). Con la persistencia activa, un plan con pendientes (p. ej.
            //    quitar categoria, sin regla) se RECHAZA (409): no es "no
            //    habilitada" ni se guarda a medias.
            if (PersistenciaGestionAdmin.Activa() && pendientes.Count > 0)
            {
                context.Response.StatusCode = 409;
                context.Response.TrySkipIisCustomErrors = true;
                return new Dictionary<string, object>
                {
                    { "error", "No se guard\u00f3 nada: " + string.Join(" ", pendientes.ToArray()) },
                    { "tipo", "PendienteSinRegla" }, { "pendientes", pendientes }, { "guardada", false },
                };
            }
            if (PersistenciaGestionAdmin.Activa())
            {
                string codigo;
                try
                {
                    codigo = servicio.Guardar(planCrear, planMod, firma.Original, rca);
                }
                catch (ErrorRca ex)
                {
                    // GuardarRca rechazo: ROLLBACK de todo, tampoco hay alta.
                    DashboardHandler.Registrar("admin_iniciativas_gestion.ashx", ex);
                    context.Response.StatusCode = ex.EstadoHttp;
                    context.Response.TrySkipIisCustomErrors = true;
                    return new Dictionary<string, object>
                    {
                        { "error", "No se guard\u00f3 nada: " + ex.Message }, { "numero", ex.Numero },
                        { "tipo", ex.Tipo }, { "guardada", false },
                    };
                }
                catch (ErrorEscrituraGestionAdmin ex)
                {
                    DashboardHandler.Registrar("admin_iniciativas_gestion.ashx", ex);
                    context.Response.StatusCode = 409;
                    context.Response.TrySkipIisCustomErrors = true;
                    return new Dictionary<string, object>
                    {
                        { "error", ex.Message }, { "numero", ex.Numero },
                        { "tipo", ex.Tipo },
                        { "guardada", false },
                    };
                }
                catch (Exception ex)
                {
                    // Conexion, permisos, tiempo agotado...: no se puede afirmar
                    // que NO se guardo (un tiempo agotado puede llegar despues
                    // del COMMIT). guardada = null: el navegador pide revisar
                    // el registro antes de reintentar; nunca "no se guardo".
                    DashboardHandler.Registrar("admin_iniciativas_gestion.ashx", ex);
                    context.Response.StatusCode = 500;
                    context.Response.TrySkipIisCustomErrors = true;
                    return new Dictionary<string, object>
                    {
                        { "error", "No se pudo confirmar el guardado: " + DashboardHandler.MensajeSeguro(ex) +
                                   " Revisa el registro antes de reintentar." },
                        { "tipo", "EscrituraNoConfirmada" }, { "guardada", null },
                    };
                }
                // Un alta sin Codigo devuelto no se da por guardada.
                if (string.IsNullOrEmpty(codigo))
                    return Error(context, 500, "La base no devolvi\u00f3 el c\u00f3digo del alta: revisa el registro antes de reintentar.", "EscrituraNoConfirmada");
                salida["codigo"] = codigo;
                salida["guardada"] = true;
                salida["rca_guardado"] = rca != null;
                salida["persistencia"] = "habilitada";
                salida["persistencia_motivo"] = null;
                return salida;
            }

            // 5) Valida, pero sin persistencia: nada se guarda.
            context.Response.StatusCode = 501;
            context.Response.TrySkipIisCustomErrors = true;
            salida["error"] = PersistenciaGestionAdmin.Motivo;
            salida["tipo"] = "PersistenciaNoHabilitada";
            return salida;
        });
    }

    private static object Invalida(HttpContext context, ResultadoGestionAdmin r)
    {
        context.Response.StatusCode = 422;
        context.Response.TrySkipIisCustomErrors = true;
        var salida = r.ComoJson();
        salida["tipo"] = "ValidacionFallida";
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
