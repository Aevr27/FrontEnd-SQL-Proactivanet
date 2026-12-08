<%@ WebHandler Language="C#" Class="GlpiCatalogosHandler" %>

// Cargador de catalogos GLPI de PRUEBA (glpi/glpi.js). ADM global o
// GLPI.OPERADOR (modelo central) y apagado (404) sin GlpiApiUrl:
// AccesoGlpi.Exigir antes de leer nada, que tambien rechaza un POST de otra
// pagina.
//
//   GET                  -> { configurado, token_usuario, app_token, entidad, recursivo }
//                           (sin llamar a GLPI; nunca devuelve tokens ni URL)
//   POST accion=probar   -> { usuario, perfil, entidad, entidad_id }
//   POST accion=simular  cuerpo { catalogo, actualizar?, filas: [{ fila, ruta | nombre, campos }] }
//   POST accion=cargar   mismo cuerpo
//        -> { accion, catalogo, resultado: [{ fila, registro, accion, id, detalle }], resumen }
//   Errores { error, tipo }: 400 PeticionInvalida | AccionDesconocida,
//   403 SinUsuario, 405, 409 CargaEnCurso, 503 SinConfiguracion,
//   502 GlpiRechazo | SinConexion | RespuestaInvalida.
// Contrato de campos y reglas: App_Code/GlpiCarga.cs.

using System;
using System.Collections.Generic;
using System.Configuration;
using System.IO;
using System.Text;
using System.Threading;
using System.Web;
using System.Web.Script.Serialization;

public class GlpiCatalogosHandler : IHttpHandler
{
    private const int MaxBytesCuerpo = 4 * 1024 * 1024;

    // Una sesion de GLPI a la vez en el proceso: dos clics no cargan dos veces.
    private static int enCurso;

    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoGlpi.Exigir(context)) return;

        DashboardHandler.Responder(context, delegate
        {
            var req = context.Request;
            context.Response.TrySkipIisCustomErrors = true;
            Func<string, string> ajuste = delegate (string k) { return ConfigurationManager.AppSettings[k]; };

            if (string.Equals(req.HttpMethod, "GET", StringComparison.OrdinalIgnoreCase))
                return Estado(ajuste);
            if (!string.Equals(req.HttpMethod, "POST", StringComparison.OrdinalIgnoreCase))
                return Error(context, 405, "MetodoNoPermitido", "Solo GET y POST.");

            var accion = req.QueryString["accion"];
            if (accion != "probar" && accion != "simular" && accion != "cargar")
                return Error(context, 400, "AccionDesconocida", "Accion no valida.");

            var usuario = AccesoAdmin.IdentidadEscritura(context);
            if (usuario == null) return Error(context, 403, "SinUsuario", "Sin usuario autenticado no se usa GLPI.");

            if (Interlocked.CompareExchange(ref enCurso, 1, 0) != 0)
                return Error(context, 409, "CargaEnCurso", "Ya hay una operaci\u00f3n con GLPI en curso; espera a que termine.");
            try
            {
                var cfg = GlpiConfig.Leer(ajuste);
                if (accion == "probar")
                {
                    using (var api = new GlpiCliente(cfg))
                    {
                        api.Abrir();
                        return api.Sesion();
                    }
                }

                var peticion = PeticionCargaGlpi.Leer(LeerJson(req));
                var simular = accion == "simular";
                var dir = context.Server.MapPath("~/App_Data/glpi");   // IIS no sirve App_Data
                if (!simular)
                    GlpiAuditoria.Escribir(dir, new Dictionary<string, object>
                    {
                        { "evento", "inicio" }, { "cuenta", usuario.Original },
                        { "catalogo", peticion.Catalogo.Itemtype }, { "filas", peticion.Filas.Count },
                        { "actualizar", peticion.Actualizar },
                    });

                List<Dictionary<string, object>> log;
                using (var api = new GlpiCliente(cfg)) log = GlpiCarga.Ejecutar(api, cfg, peticion, simular);
                var resumen = GlpiCarga.Resumen(log);

                if (!simular)
                {
                    var creados = new List<object>();
                    var actualizados = new List<object>();
                    foreach (var l in log)
                    {
                        if ((string)l["accion"] == GlpiCarga.Creada) creados.Add(l["id"]);
                        if ((string)l["accion"] == GlpiCarga.Actualizada) actualizados.Add(l["id"]);
                    }
                    GlpiAuditoria.Escribir(dir, new Dictionary<string, object>
                    {
                        { "evento", "fin" }, { "cuenta", usuario.Original },
                        { "catalogo", peticion.Catalogo.Itemtype }, { "resumen", resumen }, { "ids_creados", creados }, { "ids_actualizados", actualizados },
                    });
                }
                return new Dictionary<string, object>
                {
                    { "accion", accion }, { "catalogo", peticion.Catalogo.Itemtype },
                    { "resultado", log }, { "resumen", resumen },
                };
            }
            catch (GlpiError e)
            {
                var http = e.Clase == "PeticionInvalida" ? 400 : e.Clase == "SinConfiguracion" ? 503 : 502;
                return Error(context, http, e.Clase, e.Message);
            }
            finally
            {
                Interlocked.Exchange(ref enCurso, 0);
            }
        });
    }

    private static Dictionary<string, object> Estado(Func<string, string> ajuste)
    {
        int entidad;
        return new Dictionary<string, object>
        {
            { "configurado", AccesoGlpi.Configurado() },
            { "token_usuario", !string.IsNullOrWhiteSpace(ajuste(GlpiConfig.ClaveUserToken)) },
            { "app_token", !string.IsNullOrWhiteSpace(ajuste(GlpiConfig.ClaveAppToken)) },
            { "entidad", int.TryParse(ajuste(GlpiConfig.ClaveEntidad), out entidad) ? entidad : 0 },
            { "recursivo", ajuste(GlpiConfig.ClaveRecursivo) != "0" },
        };
    }

    private static object LeerJson(HttpRequest req)
    {
        if (req.ContentLength > MaxBytesCuerpo) throw new GlpiError("PeticionInvalida", "El cuerpo excede el tama\u00f1o permitido.");
        string texto;
        using (var r = new StreamReader(req.InputStream, Encoding.UTF8)) texto = r.ReadToEnd();
        try { return new JavaScriptSerializer { MaxJsonLength = MaxBytesCuerpo }.DeserializeObject(texto); }
        catch (ArgumentException) { throw new GlpiError("PeticionInvalida", "El cuerpo no es JSON valido."); }
        catch (InvalidOperationException) { throw new GlpiError("PeticionInvalida", "El cuerpo no es JSON valido."); }
    }

    private static Dictionary<string, object> Error(HttpContext context, int http, string tipo, string mensaje)
    {
        context.Response.StatusCode = http;
        return new Dictionary<string, object> { { "error", mensaje }, { "tipo", tipo } };
    }

    public bool IsReusable { get { return false; } }
}
