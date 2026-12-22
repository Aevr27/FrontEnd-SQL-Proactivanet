<%@ WebHandler Language="C#" Class="AnalisisHandler" %>

// Pestaña "Analisis de servicios" (sitio/analisis/). La consulta vive en
// App_Code/AnalisisQueries.cs; los procedimientos, en
// 47_analisis_servicios.sql.
//
// Solo lectura: un EXEC de un procedimiento de lectura.
//
// PETICIONES
//   GET analisis.ashx?accion=servicios
//       -> { "servicios": [ { "Servicio", "Nombre", "Descripcion",
//                             "DesdeSugerido", "ReglasVersion", "Reglas",
//                             "Criterios", "Actualizado" } ] }
//
//   GET analisis.ashx?accion=modo_autonomo[&desde=aaaa-mm-dd][&hasta=aaaa-mm-dd]
//       La vista propia de Modo Autonomo (97_analisis_modo_autonomo.sql):
//       mismo periodo que abajo.
//       -> { "servicio": "modo_autonomo", "desde", "hasta",
//            "bloques": { "parametros", "eventos", "incidentes" },
//            "servidor": { "disponible": true, "bloques": { "parametros", "fallas",
//                          "modoautonomo", "servidores", "causas" } }
//                        o { "disponible": false, "motivo": "..." } }
//       "servidor" es el cruce con las fallas del servidor de tienda
//       (98_caidas_servidor.sql); sin el 98 la vista sale igual, sin esa hoja.
//       400 si modo_autonomo no esta activo en usp_Analisis_Servicios, igual
//       que usp_Analisis_Datos con un servicio inactivo. CausaIM y
//       OrigenDetalle son texto libre: el navegador les tapa las contrasenas.
//
//   GET analisis.ashx?accion=ehub[&desde=aaaa-mm-dd][&hasta=aaaa-mm-dd]
//       La vista propia del eHUB (dbo.usp_Analisis_Ehub, 106_ehub.sql). Mismo periodo
//       y mismo 400 si el servicio ehub no esta activo.
//       -> { "servicio": "ehub", "desde", "hasta",
//            "bloques": { "parametros", "eventos", "problems" } }
//       El lado que no han capturado los Incident managers no viaja, ni lo que lo
//       delata (AnalisisQueries.EhubPublico).
//
//   GET analisis.ashx?servicio=<clave>[&desde=aaaa-mm-dd][&hasta=aaaa-mm-dd]
//       hasta es el ULTIMO dia incluido (vacio = hoy, en Mexico); desde vacio
//       = los ultimos seis meses. Como mucho 400 dias.
//       -> { "servicio": "...", "desde": "...", "hasta": "...",
//            "bloques": { "parametros": {"columnas": [...], "filas": [[...]]},
//                         "reglas", "rutas", "grupos", "fuera", "tickets",
//                         "textos", "historial" } }
//       Todos los valores van como texto (o null), igual que en la salida
//       del 45: la pestaña los lee con el mismo motor.
//       Va en gzip si el navegador lo acepta (la respuesta de un servicio
//       grande pasa de 10 MB) y con Server-Timing: lo que tardo cada bloque
//       del procedimiento, con sus filas, y armar el JSON.
//
// ERRORES ({error, tipo}, como qare.ashx)
//   400  servicio o fechas mal puestos, o el servicio no existe.
//   405  no es GET.
//   500  la consulta fallo; mensaje saneado (DashboardHandler.MensajeSeguro).

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Web;
using System.Web.Script.Serialization;

public class AnalisisHandler : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        context.Response.ContentType = "application/json; charset=utf-8";
        context.Response.Cache.SetCacheability(HttpCacheability.NoCache);

        // Un servicio grande con sus textos pasa con mucho de los 2 MB por omision,
        // y puede tardar mas que los 110 s que ASP.NET le da a una peticion.
        var json = new JavaScriptSerializer();
        json.MaxJsonLength = int.MaxValue;
        context.Server.ScriptTimeout = AnalisisQueries.TIMEOUT_SEGUNDOS + 30;

        try
        {
            if (context.Request.HttpMethod != "GET")
            {
                context.Response.AppendHeader("Allow", "GET");
                Error(context, json, 405, "Solo se acepta GET.", "MetodoNoPermitido");
                return;
            }

            if (context.Request.QueryString["accion"] == "servicios")
            {
                context.Response.Write(json.Serialize(new Dictionary<string, object>
                {
                    { "servicios", AnalisisQueries.Servicios() },
                }));
                return;
            }

            if (context.Request.QueryString["accion"] == "modo_autonomo")
            {
                DateTime desdeMa, hastaMa;
                AnalisisQueries.Periodo(
                    context.Request.QueryString["desde"],
                    context.Request.QueryString["hasta"],
                    DashboardDataInfo.HoyEnPresentacion(),
                    out desdeMa, out hastaMa);
                context.Response.Write(json.Serialize(new Dictionary<string, object>
                {
                    { "servicio", AnalisisQueries.SERVICIO_MODO_AUTONOMO },
                    { "desde", Dia(desdeMa) },
                    { "hasta", Dia(hastaMa.AddDays(-1)) },
                    { "bloques", AnalisisQueries.ModoAutonomo(desdeMa, hastaMa) },
                    { "servidor", AnalisisQueries.ModoAutonomoServidor(desdeMa, hastaMa) },
                }));
                return;
            }

            if (context.Request.QueryString["accion"] == "ehub")
            {
                DateTime desdeEh, hastaEh;
                AnalisisQueries.Periodo(
                    context.Request.QueryString["desde"],
                    context.Request.QueryString["hasta"],
                    DashboardDataInfo.HoyEnPresentacion(),
                    out desdeEh, out hastaEh);
                context.Response.Write(json.Serialize(new Dictionary<string, object>
                {
                    { "servicio", AnalisisQueries.SERVICIO_EHUB },
                    { "desde", Dia(desdeEh) },
                    { "hasta", Dia(hastaEh.AddDays(-1)) },
                    { "bloques", AnalisisQueries.Ehub(desdeEh, hastaEh) },
                }));
                return;
            }

            string servicio = AnalisisQueries.Servicio(context.Request.QueryString["servicio"]);
            DateTime desde, hastaExcluido;
            AnalisisQueries.Periodo(
                context.Request.QueryString["desde"],
                context.Request.QueryString["hasta"],
                DashboardDataInfo.HoyEnPresentacion(),
                out desde, out hastaExcluido);

            var medicion = new AnalisisMedicion();
            var bloques = AnalisisQueries.Datos(servicio, desde, hastaExcluido, medicion);

            var reloj = Stopwatch.StartNew();
            string cuerpo = json.Serialize(new Dictionary<string, object>
            {
                { "servicio", servicio },
                { "desde", Dia(desde) },
                { "hasta", Dia(hastaExcluido.AddDays(-1)) },
                { "bloques", bloques },
            });
            medicion.Anotar("json", reloj.Elapsed);
            context.Response.AppendHeader("Server-Timing", medicion.ServerTiming());
            CompresionRespuesta.EscribirJson(context, cuerpo);
        }
        catch (AnalisisSolicitudInvalida ex)
        {
            Error(context, json, 400, ex.Message, "SolicitudInvalida");
        }
        catch (Exception ex)
        {
            DashboardHandler.Registrar("analisis.ashx", ex);
            Error(context, json, 500, DashboardHandler.MensajeSeguro(ex), ex.GetType().Name);
        }
    }

    private static string Dia(DateTime d)
    {
        return d.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    }

    private static void Error(HttpContext context, JavaScriptSerializer json, int codigo,
                              string mensaje, string tipo)
    {
        context.Response.StatusCode = codigo;
        context.Response.TrySkipIisCustomErrors = true;
        context.Response.Write(json.Serialize(new Dictionary<string, object>
        {
            { "error", mensaje },
            { "tipo", tipo },
        }));
    }

    public bool IsReusable { get { return false; } }
}
