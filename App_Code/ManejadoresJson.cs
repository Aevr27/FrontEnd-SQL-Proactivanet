// Bases de los handlers que repetian el mismo esqueleto. Son dos, y no una,
// porque el error sale de formas distintas: en ManejadorAdmin es el valor que
// devuelve el trabajo de DashboardHandler.Responder; en ManejadorConsulta se
// escribe directo en la respuesta.
//
// Fuera a proposito: qa.ashx ({error:true, message}), admin_rca_correo.ashx
// ({ok, codigo, mensaje}), admin_prueba_aviso_teams.ashx ({clase, enviado}),
// glpi_catalogos.ashx (no pone TrySkipIisCustomErrors), auth.ashx (texto) e
// incidentes_* / productividad_*, que tienen su propio Responder.

using System;
using System.Collections.Generic;
using System.Web;
using System.Web.Script.Serialization;

// Handlers de Administracion que corren dentro de DashboardHandler.Responder.
// La autorizacion NO vive aqui: cada handler llama a su Exigir* antes de todo.
public abstract class ManejadorAdmin : IHttpHandler
{
    public abstract void ProcessRequest(HttpContext context);

    protected static object Error(HttpContext context, int estado, string mensaje, string tipo)
    {
        context.Response.StatusCode = estado;
        context.Response.TrySkipIisCustomErrors = true;
        return DashboardHandler.CuerpoError(mensaje, tipo);
    }

    public bool IsReusable { get { return false; } }
}

// Consultas que escriben su propio JSON (tope de tamano, gzip o Server-Timing
// propios) en vez de devolver un objeto a DashboardHandler.Responder.
public abstract class ManejadorConsulta : IHttpHandler
{
    // Categoria de la bitacora de errores: el nombre del .ashx.
    protected abstract string Origen { get; }

    protected abstract void Atender(HttpContext context, JavaScriptSerializer json);

    protected virtual bool SoloGet { get { return false; } }

    // Sin tope: un mes de detalle pasa con facilidad de los 2 MB por omision.
    protected virtual JavaScriptSerializer Serializador()
    {
        return new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
    }

    // El "tipo" con que sale un 400, o null si la excepcion no es culpa de
    // quien pidio. Su mensaje cruza al navegador: solo excepciones propias.
    protected virtual string TipoSolicitudInvalida(Exception ex) { return null; }

    protected virtual string MensajeError(Exception ex) { return DashboardHandler.MensajeSeguro(ex); }

    // Virtual para que un handler con autorizacion la exija ANTES de esto.
    public virtual void ProcessRequest(HttpContext context)
    {
        context.Response.ContentType = "application/json; charset=utf-8";
        context.Response.Cache.SetCacheability(HttpCacheability.NoCache);
        var json = Serializador();

        try
        {
            if (SoloGet && context.Request.HttpMethod != "GET")
            {
                context.Response.AppendHeader("Allow", "GET");
                EscribirError(context, json, 405, "Solo se acepta GET.", "MetodoNoPermitido");
                return;
            }
            Atender(context, json);
        }
        catch (Exception ex)
        {
            var invalida = TipoSolicitudInvalida(ex);
            if (invalida != null)
            {
                EscribirError(context, json, 400, ex.Message, invalida);
                return;
            }
            DashboardHandler.Registrar(Origen, ex);
            EscribirError(context, json, 500, MensajeError(ex), ex.GetType().Name);
        }
    }

    protected static void EscribirError(HttpContext context, JavaScriptSerializer json, int estado, string mensaje, string tipo)
    {
        context.Response.StatusCode = estado;
        context.Response.TrySkipIisCustomErrors = true;
        context.Response.Write(json.Serialize(DashboardHandler.CuerpoError(mensaje, tipo)));
    }

    public bool IsReusable { get { return false; } }
}
