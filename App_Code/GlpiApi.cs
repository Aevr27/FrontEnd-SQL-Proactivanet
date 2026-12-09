// Cliente de la API REST v1 de GLPI (apirest.php) para el cargador de
// catalogos de PRUEBA (glpi/, handlers/glpi_catalogos.ashx).
//
// RESTRICCIONES
//   - URL y tokens salen SOLO de Web.config (GlpiConfig.Leer). El navegador
//     nunca manda una URL ni una ruta de la API: asi no se puede usar el
//     servidor para llegar a otro host (SSRF) ni a otra operacion.
//   - El token de usuario y el App-Token nunca se escriben en un mensaje, en
//     la traza ni en la respuesta. Los errores de red se reportan con
//     WebExceptionStatus, no con ex.Message (lleva el host).
//   - Sin redirecciones: una 3xx mandaria los encabezados con los tokens a
//     otro destino.
//   - HttpWebRequest y no HttpClient, por la misma razon que AvisoTeams.cs:
//     App_Code se compila sin System.Net.Http.
//
// Pruebas: tools/tests/GlpiCatalogosSmoke.cs (GLPI falso en HttpListener).

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;
using System.Web.Script.Serialization;

// Error que SI puede llegar al navegador: Clase dice que paso y Message no
// lleva URL ni tokens. GlpiCodigo es el codigo de error de GLPI
// (ERROR_GLPI_ADD...), cuando GLPI lo mando.
public sealed class GlpiError : Exception
{
    public string Clase { get; private set; }
    public int? Http { get; private set; }
    public string GlpiCodigo { get; private set; }

    public GlpiError(string clase, string mensaje, int? http = null, string glpiCodigo = null) : base(mensaje)
    {
        Clase = clase;
        Http = http;
        GlpiCodigo = glpiCodigo;
    }
}

public sealed class GlpiConfig
{
    public const string ClaveAppToken = "GlpiAppToken";
    public const string ClaveUserToken = "GlpiUserToken";
    public const string ClaveEntidad = "GlpiEntidadId";
    public const string ClaveRecursivo = "GlpiRecursivo";
    public const string ClavePausa = "GlpiPausaMs";

    public Uri Url { get; private set; }
    public string AppToken { get; private set; }
    public string UserToken { get; private set; }
    public int Entidad { get; private set; }
    public bool Recursivo { get; private set; }
    public int PausaMs { get; private set; }
    public int TimeoutMs { get; set; }

    // Lanza GlpiError SinConfiguracion con un texto que dice que clave falta,
    // nunca su valor.
    public static GlpiConfig Leer(Func<string, string> ajuste)
    {
        var c = new GlpiConfig { TimeoutMs = 30000 };
        c.Url = ValidarUrl(ajuste(AccesoGlpi.ClaveUrl));
        c.UserToken = Limpio(ajuste(ClaveUserToken));
        if (c.UserToken == null)
            throw new GlpiError("SinConfiguracion", "Falta " + ClaveUserToken + " en Web.config del servidor.");
        c.AppToken = Limpio(ajuste(ClaveAppToken));
        c.Entidad = Entero(ajuste(ClaveEntidad), 0, ClaveEntidad);
        c.Recursivo = Entero(ajuste(ClaveRecursivo), 1, ClaveRecursivo) != 0;
        c.PausaMs = Math.Min(Entero(ajuste(ClavePausa), 100, ClavePausa), 5000);
        return c;
    }

    // https siempre, salvo http a la propia maquina (GLPI de pruebas local y
    // el GLPI falso de las pruebas). Debe ser la raiz de la API v1.
    public static Uri ValidarUrl(string crudo)
    {
        Uri u;
        crudo = Limpio(crudo);
        if (crudo == null || !Uri.TryCreate(crudo.TrimEnd('/'), UriKind.Absolute, out u))
            throw new GlpiError("SinConfiguracion", AccesoGlpi.ClaveUrl + " no es una URL valida.");
        var https = u.Scheme == Uri.UriSchemeHttps;
        var httpLocal = u.Scheme == Uri.UriSchemeHttp && u.IsLoopback;
        if (!https && !httpLocal)
            throw new GlpiError("SinConfiguracion", AccesoGlpi.ClaveUrl + " debe usar https.");
        if (u.UserInfo.Length > 0 || u.Query.Length > 0 || u.Fragment.Length > 0)
            throw new GlpiError("SinConfiguracion", AccesoGlpi.ClaveUrl + " no debe llevar usuario, parametros ni fragmento.");
        if (!u.AbsolutePath.EndsWith("/apirest.php", StringComparison.OrdinalIgnoreCase))
            throw new GlpiError("SinConfiguracion", AccesoGlpi.ClaveUrl + " debe terminar en /apirest.php (API REST v1).");
        return u;
    }

    private static string Limpio(string s)
    {
        return string.IsNullOrWhiteSpace(s) ? null : s.Trim();
    }

    private static int Entero(string s, int omision, string clave)
    {
        s = Limpio(s);
        if (s == null) return omision;
        int n;
        if (!int.TryParse(s, NumberStyles.None, CultureInfo.InvariantCulture, out n))
            throw new GlpiError("SinConfiguracion", clave + " debe ser un entero no negativo.");
        return n;
    }
}

// Una sesion de GLPI: Abrir (initSession + changeActiveEntities), llamadas y
// Dispose (killSession). Una instancia por peticion del navegador.
public sealed class GlpiCliente : IDisposable
{
    private const int TamanoPagina = 1000;
    private const int MaxRegistrosLista = 100000;
    private const int MaxBytesRespuesta = 32 * 1024 * 1024;

    private readonly GlpiConfig cfg;
    private string sesion;

    public GlpiCliente(GlpiConfig cfg) { this.cfg = cfg; }

    public void Abrir()
    {
        string rango;
        var r = Llamar("GET", "/initSession", null, "user_token " + cfg.UserToken, out rango) as Dictionary<string, object>;
        object t;
        if (r == null || !r.TryGetValue("session_token", out t) || string.IsNullOrEmpty(t as string))
            throw new GlpiError("RespuestaInvalida", "GLPI no devolvio un token de sesion.");
        sesion = (string)t;
        Llamar("POST", "/changeActiveEntities", new Dictionary<string, object>
        {
            { "entities_id", cfg.Entidad },
            { "is_recursive", cfg.Recursivo },
        }, null, out rango);
    }

    // Lo que se puede mostrar de la sesion: usuario, perfil y entidad activos.
    public Dictionary<string, object> Sesion()
    {
        string rango;
        var r = Llamar("GET", "/getFullSession", null, null, out rango) as Dictionary<string, object>;
        var s = (r != null && r.ContainsKey("session") ? r["session"] : null) as Dictionary<string, object> ?? new Dictionary<string, object>();
        var perfil = (s.ContainsKey("glpiactiveprofile") ? s["glpiactiveprofile"] : null) as Dictionary<string, object>;
        return new Dictionary<string, object>
        {
            { "usuario", Texto(s, "glpiname") },
            { "perfil", perfil == null ? null : Texto(perfil, "name") },
            { "entidad", Texto(s, "glpiactive_entity_name") },
            { "entidad_id", s.ContainsKey("glpiactive_entity") ? s["glpiactive_entity"] : null },
        };
    }

    // Todos los registros visibles del itemtype en la entidad activa.
    public List<Dictionary<string, object>> Listar(string itemtype)
    {
        var todos = new List<Dictionary<string, object>>();
        for (var inicio = 0; ; inicio += TamanoPagina)
        {
            string rango;
            object r;
            try
            {
                r = Llamar("GET", "/" + itemtype + "/?range=" + inicio + "-" + (inicio + TamanoPagina - 1) +
                           "&expand_dropdowns=false&is_deleted=0", null, null, out rango);
            }
            catch (GlpiError e)
            {
                // GLPI responde 400 ERROR_RANGE_EXCEED_TOTAL cuando la pagina
                // empieza justo despues del ultimo registro.
                if (inicio > 0 && e.GlpiCodigo == "ERROR_RANGE_EXCEED_TOTAL") break;
                throw;
            }
            var arr = r as object[] ?? new object[0];
            foreach (var x in arr)
            {
                var d = x as Dictionary<string, object>;
                if (d != null) todos.Add(d);
            }
            if (todos.Count > MaxRegistrosLista)
                throw new GlpiError("RespuestaInvalida", "GLPI devolvio mas de " + MaxRegistrosLista + " registros de " + itemtype + ".");
            // Content-Range: "0-999/1234".
            int total;
            if (rango == null || !int.TryParse(rango.Substring(rango.LastIndexOf('/') + 1), out total)) total = -1;
            if (arr.Length < TamanoPagina || (total >= 0 && todos.Count >= total)) break;
        }
        return todos;
    }

    public int Crear(string itemtype, Dictionary<string, object> input)
    {
        string rango;
        var r = Llamar("POST", "/" + itemtype + "/", new Dictionary<string, object> { { "input", input } }, null, out rango);
        var d = r as Dictionary<string, object>;
        if (d == null)
        {
            var arr = r as object[];
            if (arr != null && arr.Length == 1) d = arr[0] as Dictionary<string, object>;
        }
        int id;
        if (d == null || !d.ContainsKey("id") || !int.TryParse(Convert.ToString(d["id"], CultureInfo.InvariantCulture), out id) || id <= 0)
            throw new GlpiError("RespuestaInvalida", "GLPI no devolvio el ID del registro creado.");
        return id;
    }

    // GLPI responde 200 [{"<id>": true, "message": ""}]; false = no se guardo.
    public void Actualizar(string itemtype, int id, Dictionary<string, object> input)
    {
        string rango;
        var r = Llamar("PUT", "/" + itemtype + "/" + id.ToString(CultureInfo.InvariantCulture),
                       new Dictionary<string, object> { { "input", input } }, null, out rango);
        var arr = r as object[];
        var d = arr != null && arr.Length > 0 ? arr[0] as Dictionary<string, object> : r as Dictionary<string, object>;
        object ok;
        if (d != null && d.TryGetValue(id.ToString(CultureInfo.InvariantCulture), out ok) && ok is bool && !(bool)ok)
            throw new GlpiError("GlpiRechazo", "GLPI no guardo el cambio" + (d.ContainsKey("message") ? ": " + d["message"] : "."));
    }

    public void Dispose()
    {
        if (sesion == null) return;
        try { string rango; Llamar("GET", "/killSession", null, null, out rango); }
        catch (GlpiError) { }
        sesion = null;
    }

    private object Llamar(string metodo, string ruta, object cuerpo, string autorizacion, out string rango)
    {
        rango = null;
        var req = (HttpWebRequest)WebRequest.Create(cfg.Url.AbsoluteUri + ruta);
        req.Method = metodo;
        req.Accept = "application/json";
        req.Timeout = cfg.TimeoutMs;
        req.ReadWriteTimeout = cfg.TimeoutMs;
        req.AllowAutoRedirect = false;
        if (cfg.AppToken != null) req.Headers["App-Token"] = cfg.AppToken;
        if (sesion != null) req.Headers["Session-Token"] = sesion;
        if (autorizacion != null) req.Headers[HttpRequestHeader.Authorization] = autorizacion;
        try
        {
            if (cuerpo != null)
            {
                var bytes = Encoding.UTF8.GetBytes(new JavaScriptSerializer().Serialize(cuerpo));
                req.ContentType = "application/json; charset=utf-8";
                req.ContentLength = bytes.Length;
                using (var s = req.GetRequestStream()) s.Write(bytes, 0, bytes.Length);
            }
            using (var resp = (HttpWebResponse)req.GetResponse())
            {
                var codigo = (int)resp.StatusCode;
                var texto = Leer(resp);
                if (codigo >= 300)
                    throw new GlpiError("GlpiRechazo", "GLPI respondio HTTP " + codigo + ".", codigo);
                rango = resp.Headers["Content-Range"];
                return Json(texto);
            }
        }
        catch (WebException ex)
        {
            var r = ex.Response as HttpWebResponse;
            if (ex.Status == WebExceptionStatus.ProtocolError && r != null)
            {
                using (r) throw Rechazo((int)r.StatusCode, Leer(r));
            }
            throw new GlpiError("SinConexion", "No se pudo contactar GLPI (" + ex.Status + ").");
        }
    }

    // GLPI manda los errores como ["ERROR_CODIGO", "mensaje"].
    private static GlpiError Rechazo(int http, string texto)
    {
        object j;
        try { j = Json(texto); } catch (GlpiError) { j = null; }
        var arr = j as object[];
        var codigo = arr != null && arr.Length > 0 ? arr[0] as string : null;
        var mensaje = arr != null && arr.Length > 1 ? Convert.ToString(arr[1], CultureInfo.InvariantCulture) : null;
        if (mensaje != null && mensaje.Length > 300) mensaje = mensaje.Substring(0, 300) + "\u2026";
        var texto2 = "GLPI respondio HTTP " + http + (codigo != null ? " " + codigo : "") + (string.IsNullOrEmpty(mensaje) ? "" : ": " + mensaje);
        return new GlpiError("GlpiRechazo", texto2, http, codigo);
    }

    private static string Leer(HttpWebResponse resp)
    {
        using (var s = resp.GetResponseStream())
        using (var ms = new MemoryStream())
        {
            var buf = new byte[81920];
            int n;
            while (s != null && (n = s.Read(buf, 0, buf.Length)) > 0)
            {
                ms.Write(buf, 0, n);
                if (ms.Length > MaxBytesRespuesta)
                    throw new GlpiError("RespuestaInvalida", "La respuesta de GLPI excede el tama\u00f1o permitido.");
            }
            return Encoding.UTF8.GetString(ms.ToArray());
        }
    }

    private static object Json(string texto)
    {
        if (string.IsNullOrWhiteSpace(texto)) return null;
        try { return new JavaScriptSerializer { MaxJsonLength = MaxBytesRespuesta }.DeserializeObject(texto); }
        catch (ArgumentException) { throw new GlpiError("RespuestaInvalida", "GLPI no respondio JSON."); }
        catch (InvalidOperationException) { throw new GlpiError("RespuestaInvalida", "GLPI no respondio JSON."); }
    }

    private static string Texto(Dictionary<string, object> d, string clave)
    {
        object v;
        return d.TryGetValue(clave, out v) && v != null ? Convert.ToString(v, CultureInfo.InvariantCulture) : null;
    }
}
