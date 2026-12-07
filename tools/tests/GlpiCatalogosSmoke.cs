// Prueba offline del cargador de catalogos GLPI (App_Code/GlpiApi.cs y
// GlpiCarga.cs) contra un GLPI FALSO en HttpListener (127.0.0.1): HTTP real,
// sin GLPI, sin IIS, sin SQL. El falso imita lo que usa el cargador de la
// API REST v1 (initSession, changeActiveEntities, getFullSession, listas con
// range/Content-Range, POST de alta, killSession y los errores
// ["ERROR_...", "mensaje"]). Lo que diga el falso NO prueba como responde un
// GLPI real: eso queda para la prueba con token contra la instancia.
//
//   C  configuracion: tokens obligatorios, https salvo loopback, /apirest.php
//   P  peticion: lista permitida de catalogos y campos, tipos, duplicados
//   S  simular: solo lectura, padres nuevos resuelven a sus hijos
//   L  cargar: orden padre-hijo, entidad del servidor, referencias, errores
//      por fila, segunda carga sin cambios, nombres guardados con entidades HTML
//   A  autenticacion y encabezados: tokens solo donde van, nunca en mensajes
//   G  paginacion de listas grandes
//   N  red: corte a media carga, GLPI apagado, redireccion no seguida
//   U  actualizar (opcional): solo columnas con valor y distintas; sin
//      actualizar nunca hay PUT
//   D  datos reales: las 21 filas de glpi/datos-soria.js, y el arreglo de
//      los 7 padres que se cargaron seleccionables
//
// Compilar y correr desde la raiz del repo (Git Bash: MSYS_NO_PATHCONV=1):
//   csc /nologo /target:library /out:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll App_Code\*.cs
//   csc /nologo /out:GlpiCatalogosSmoke.exe /r:adm.dll /r:System.dll /r:System.Core.dll ^
//       /r:System.Web.Extensions.dll tools\tests\GlpiCatalogosSmoke.cs
//   GlpiCatalogosSmoke.exe
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;

sealed class GlpiFalso : IDisposable
{
    public const string TokenBueno = "TOKEN-USUARIO-SECRETO";
    public const string AppBueno = "APP-TOKEN-SECRETO";
    const string Sesion = "SESION-1";

    readonly HttpListener http = new HttpListener();
    readonly Thread hilo;
    readonly JavaScriptSerializer js = new JavaScriptSerializer();
    public readonly string Url;
    public readonly Dictionary<string, List<Dictionary<string, object>>> Datos = new Dictionary<string, List<Dictionary<string, object>>>();
    public readonly List<string> Llamadas = new List<string>();          // "METODO ruta"
    public readonly List<Dictionary<string, string>> Encabezados = new List<Dictionary<string, string>>();
    public readonly List<Dictionary<string, object>> Altas = new List<Dictionary<string, object>>();
    public readonly List<Dictionary<string, object>> Cambios = new List<Dictionary<string, object>>();   // cuerpo de cada PUT + "_id"
    public object Entidades;                                              // cuerpo de changeActiveEntities
    public bool ExigirApp;
    public bool Redirigir;
    int siguiente = 100;

    public GlpiFalso()
    {
        var puerto = PuertoLibre();
        Url = "http://127.0.0.1:" + puerto + "/glpi/apirest.php";
        http.Prefixes.Add("http://127.0.0.1:" + puerto + "/glpi/apirest.php/");
        http.Start();
        hilo = new Thread(Atender) { IsBackground = true };
        hilo.Start();
    }

    static int PuertoLibre()
    {
        var l = new TcpListener(IPAddress.Loopback, 0);
        l.Start();
        var p = ((IPEndPoint)l.LocalEndpoint).Port;
        l.Stop();
        return p;
    }

    public List<Dictionary<string, object>> Tabla(string itemtype)
    {
        List<Dictionary<string, object>> t;
        if (!Datos.TryGetValue(itemtype, out t)) Datos[itemtype] = t = new List<Dictionary<string, object>>();
        return t;
    }

    public int Sembrar(string itemtype, string nombre, string completo = null, string campoPadre = null, int padre = 0)
    {
        var id = siguiente++;
        var r = new Dictionary<string, object> { { "id", id }, { "name", nombre }, { "completename", completo ?? nombre } };
        if (campoPadre != null) r[campoPadre] = padre;
        Tabla(itemtype).Add(r);
        return id;
    }

    void Atender()
    {
        while (http.IsListening)
        {
            HttpListenerContext c;
            try { c = http.GetContext(); } catch { return; }
            try { Responder(c); }
            catch { try { c.Response.Abort(); } catch { } }
        }
    }

    void Responder(HttpListenerContext c)
    {
        var req = c.Request;
        var ruta = req.Url.AbsolutePath.Substring("/glpi/apirest.php".Length);
        string cuerpo;
        using (var r = new StreamReader(req.InputStream, Encoding.UTF8)) cuerpo = r.ReadToEnd();
        lock (Llamadas)
        {
            Llamadas.Add(req.HttpMethod + " " + ruta);
            Encabezados.Add(new Dictionary<string, string>
            {
                { "ruta", ruta },
                { "App-Token", req.Headers["App-Token"] },
                { "Session-Token", req.Headers["Session-Token"] },
                { "Authorization", req.Headers["Authorization"] },
            });
        }
        if (ExigirApp && req.Headers["App-Token"] != AppBueno) { Enviar(c, 400, new object[] { "ERROR_APP_TOKEN_PARAMETERS_MISSING", "missing parameter app_token" }); return; }

        if (ruta == "/initSession")
        {
            if (Redirigir) { c.Response.StatusCode = 302; c.Response.RedirectLocation = "http://127.0.0.1:1/robado"; c.Response.Close(); return; }
            if (req.Headers["Authorization"] != "user_token " + TokenBueno) { Enviar(c, 401, new object[] { "ERROR_GLPI_LOGIN_USER_TOKEN", "parameter user_token seems invalid" }); return; }
            Enviar(c, 200, new Dictionary<string, object> { { "session_token", Sesion } });
            return;
        }
        if (req.Headers["Session-Token"] != Sesion) { Enviar(c, 401, new object[] { "ERROR_SESSION_TOKEN_INVALID", "session_token seems invalid" }); return; }

        if (ruta == "/changeActiveEntities") { Entidades = js.DeserializeObject(cuerpo); Enviar(c, 200, true); return; }
        if (ruta == "/killSession") { Enviar(c, 200, true); return; }
        if (ruta == "/getFullSession")
        {
            Enviar(c, 200, new Dictionary<string, object> { { "session", new Dictionary<string, object> {
                { "glpiname", "svc_cargador" }, { "glpiactive_entity", 0 }, { "glpiactive_entity_name", "Entidad raíz" },
                { "glpiactiveprofile", new Dictionary<string, object> { { "id", 4 }, { "name", "Super-Admin" } } } } } });
            return;
        }

        var itemtype = ruta.Trim('/');
        if (req.HttpMethod == "GET")
        {
            var rango = (req.QueryString["range"] ?? "0-49").Split('-');
            int a = int.Parse(rango[0]), b = int.Parse(rango[1]);
            var t = Tabla(itemtype);
            if (a >= t.Count && t.Count > 0) { Enviar(c, 400, new object[] { "ERROR_RANGE_EXCEED_TOTAL", "Provided range exceed total of results" }); return; }
            var pagina = t.Skip(a).Take(b - a + 1).ToArray();
            c.Response.Headers["Content-Range"] = a + "-" + (a + pagina.Length - 1) + "/" + t.Count;
            Enviar(c, pagina.Length < t.Count ? 206 : 200, pagina);
            return;
        }
        if (req.HttpMethod == "POST")
        {
            var input = (Dictionary<string, object>)((Dictionary<string, object>)js.DeserializeObject(cuerpo))["input"];
            var nombre = (string)input["name"];
            if (nombre == "CORTE") { c.Response.Abort(); return; }
            if (nombre == "FALLA") { Enviar(c, 400, new object[] { "ERROR_GLPI_ADD", "No tienes permiso para crear" }); return; }
            lock (Llamadas) Altas.Add(input);
            var campoPadre = input.Keys.FirstOrDefault(k => k.EndsWith("s_id") && k != "entities_id" && k != "groups_id" && k != "appliancetypes_id");
            var completo = nombre;
            if (campoPadre != null && Convert.ToInt32(input[campoPadre]) > 0)
            {
                var padre = Tabla(itemtype).First(x => Convert.ToInt32(x["id"]) == Convert.ToInt32(input[campoPadre]));
                completo = padre["completename"] + " > " + nombre;
            }
            var id = Sembrar(itemtype, nombre, completo, campoPadre, campoPadre == null ? 0 : Convert.ToInt32(input[campoPadre]));
            var nuevo = Tabla(itemtype).Last();
            // Lo que eddisaka (GLPI 11.0.14) dejo en categorias ITIL creadas sin esos campos.
            if (itemtype == "ITILCategory")
                foreach (var k in new[] { "is_incident", "is_request", "is_problem", "is_change", "is_helpdeskvisible" }) nuevo[k] = 1;
            foreach (var kv in input) if (kv.Key != "name") nuevo[kv.Key] = kv.Value;
            Enviar(c, 201, new Dictionary<string, object> { { "id", id }, { "message", "" } });
            return;
        }
        if (req.HttpMethod == "PUT")
        {
            var partes = itemtype.Split('/');
            var id = int.Parse(partes[1]);
            var input = (Dictionary<string, object>)((Dictionary<string, object>)js.DeserializeObject(cuerpo))["input"];
            var reg = Tabla(partes[0]).First(x => Convert.ToInt32(x["id"]) == id);
            if ((string)reg["name"] == "NOGUARDA") { Enviar(c, 200, new object[] { new Dictionary<string, object> { { id.ToString(), false }, { "message", "no se pudo" } } }); return; }
            var copia = new Dictionary<string, object>(input); copia["_id"] = id;
            lock (Llamadas) Cambios.Add(copia);
            foreach (var kv in input) reg[kv.Key] = kv.Value;
            Enviar(c, 200, new object[] { new Dictionary<string, object> { { id.ToString(), true }, { "message", "" } } });
            return;
        }
        Enviar(c, 400, new object[] { "ERROR_BAD_ARRAY", "?" });
    }

    void Enviar(HttpListenerContext c, int codigo, object cuerpo)
    {
        var bytes = Encoding.UTF8.GetBytes(js.Serialize(cuerpo));
        c.Response.StatusCode = codigo;
        c.Response.ContentType = "application/json";
        c.Response.ContentLength64 = bytes.Length;
        c.Response.OutputStream.Write(bytes, 0, bytes.Length);
        c.Response.Close();
    }

    public void Dispose() { try { http.Stop(); http.Close(); } catch { } }
}

public static class GlpiCatalogosSmoke
{
    static int fallos;
    static readonly JavaScriptSerializer js = new JavaScriptSerializer();

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado);
        var o = Convert.ToString(obtenido);
        var ok = e == o;
        if (!ok) fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    static Func<string, string> Ajustes(Dictionary<string, string> d)
    {
        return delegate (string k) { string v; return d.TryGetValue(k, out v) ? v : null; };
    }

    static GlpiConfig Cfg(string url, string app = null)
    {
        var d = new Dictionary<string, string> { { AccesoGlpi.ClaveUrl, url }, { GlpiConfig.ClaveUserToken, GlpiFalso.TokenBueno }, { GlpiConfig.ClaveEntidad, "7" }, { GlpiConfig.ClavePausa, "0" } };
        if (app != null) d[GlpiConfig.ClaveAppToken] = app;
        var c = GlpiConfig.Leer(Ajustes(d));
        c.TimeoutMs = 5000;
        return c;
    }

    static string ClaseDe(Action a)
    {
        try { a(); return "sin error"; }
        catch (GlpiError e) { return e.Clase; }
    }

    static PeticionCargaGlpi Pet(string catalogo, params object[] filas)
    {
        return PeticionCargaGlpi.Leer(js.DeserializeObject(js.Serialize(new Dictionary<string, object> { { "catalogo", catalogo }, { "filas", filas } })));
    }

    static PeticionCargaGlpi PetAct(string catalogo, params object[] filas)
    {
        return PeticionCargaGlpi.Leer(js.DeserializeObject(js.Serialize(new Dictionary<string, object> { { "catalogo", catalogo }, { "actualizar", true }, { "filas", filas } })));
    }

    static Dictionary<string, object> Flags(int v)
    {
        return new Dictionary<string, object> { { "is_incident", v }, { "is_request", v }, { "is_problem", v }, { "is_change", v }, { "is_helpdeskvisible", v } };
    }

    static Dictionary<string, object> Ruta(int fila, string ruta, Dictionary<string, object> campos = null)
    {
        return new Dictionary<string, object> { { "fila", fila }, { "ruta", ruta }, { "campos", campos ?? new Dictionary<string, object>() } };
    }

    static Dictionary<string, object> Nombre(int fila, string nombre, Dictionary<string, object> campos = null)
    {
        return new Dictionary<string, object> { { "fila", fila }, { "nombre", nombre }, { "campos", campos ?? new Dictionary<string, object>() } };
    }

    static List<Dictionary<string, object>> Correr(GlpiConfig cfg, PeticionCargaGlpi p, bool simular)
    {
        using (var api = new GlpiCliente(cfg)) return GlpiCarga.Ejecutar(api, cfg, p, simular);
    }

    static string Acciones(List<Dictionary<string, object>> log)
    {
        return string.Join(" | ", log.Select(l => l["registro"] + "=" + l["accion"]));
    }

    public static int Main()
    {
        // ---- C configuracion
        Func<Dictionary<string, string>, string> leer = d => ClaseDe(() => GlpiConfig.Leer(Ajustes(d)));
        var tok = GlpiConfig.ClaveUserToken;
        Check("C sin token de usuario", "SinConfiguracion", leer(new Dictionary<string, string> { { AccesoGlpi.ClaveUrl, "https://g.example/apirest.php" } }));
        Check("C https ok", "sin error", leer(new Dictionary<string, string> { { AccesoGlpi.ClaveUrl, "https://g.example/apirest.php/" }, { tok, "x" } }));
        Check("C http remoto rechazado", "SinConfiguracion", leer(new Dictionary<string, string> { { AccesoGlpi.ClaveUrl, "http://g.example/apirest.php" }, { tok, "x" } }));
        Check("C http localhost ok", "sin error", leer(new Dictionary<string, string> { { AccesoGlpi.ClaveUrl, "http://localhost:8090/apirest.php" }, { tok, "x" } }));
        Check("C sin /apirest.php", "SinConfiguracion", leer(new Dictionary<string, string> { { AccesoGlpi.ClaveUrl, "https://g.example/api.php" }, { tok, "x" } }));
        Check("C con parametros", "SinConfiguracion", leer(new Dictionary<string, string> { { AccesoGlpi.ClaveUrl, "https://g.example/apirest.php?x=1" }, { tok, "x" } }));
        Check("C con usuario en URL", "SinConfiguracion", leer(new Dictionary<string, string> { { AccesoGlpi.ClaveUrl, "https://a:b@g.example/apirest.php" }, { tok, "x" } }));
        Check("C entidad no numerica", "SinConfiguracion", leer(new Dictionary<string, string> { { AccesoGlpi.ClaveUrl, "https://g.example/apirest.php" }, { tok, "x" }, { GlpiConfig.ClaveEntidad, "-1" } }));
        try { GlpiConfig.Leer(Ajustes(new Dictionary<string, string> { { AccesoGlpi.ClaveUrl, "ftp://SECRETO/apirest.php" }, { tok, "TOKENX" } }));
        } catch (GlpiError e) { Check("C el mensaje no repite el valor", false, e.Message.Contains("SECRETO") || e.Message.Contains("TOKENX")); }

        // ---- P peticion
        Check("P catalogo fuera de la lista (Entity)", "PeticionInvalida", ClaseDe(() => Pet("Entity", Ruta(2, "A"))));
        Check("P sin filas", "PeticionInvalida", ClaseDe(() => Pet("Group")));
        Check("P mas de 300 filas", "PeticionInvalida", ClaseDe(() => Pet("SolutionType", Enumerable.Range(0, 301).Select(i => (object)Nombre(i + 2, "n" + i)).ToArray())));
        Check("P no es objeto", "PeticionInvalida", ClaseDe(() => PeticionCargaGlpi.Leer(new object[0])));
        var p = Pet("ITILCategory",
            Ruta(2, "Soria > SAP > Alta"),
            Ruta(3, "Soria"),
            Ruta(4, "Soria > SAP", new Dictionary<string, object> { { "entities_id", "0" } }),
            Ruta(5, "soria  >  sap > alta"),
            Ruta(6, "Soria > X", new Dictionary<string, object> { { "is_incident", "Sí" } }),
            Ruta(7, "Soria > Y", new Dictionary<string, object> { { "comment", "uno\ndos" }, { "code", "a\u0007b" } }),
            Ruta(8, " > "),
            Ruta(9, "Soria > Z", new Dictionary<string, object> { { "is_incident", 1 }, { "comment", "línea 1\r\nlínea 2" } }));
        var porFila = p.Filas.ToDictionary(f => f.Numero);
        Check("P padres antes que hijos", "8,3,4,6,7,9,2,5", string.Join(",", p.Filas.Select(f => f.Numero)));
        Check("P entities_id no lo manda el navegador", "Campo no permitido: entities_id", string.Join("; ", porFila[4].Errores));
        Check("P duplicado sin mayusculas ni espacios", "Duplicado de la fila 2", string.Join("; ", porFila[5].Errores));
        Check("P bool debe ser 0/1", "is_incident debe ser 0 o 1", string.Join("; ", porFila[6].Errores));
        Check("P control en texto corto", "code tiene caracteres de control", string.Join("; ", porFila[7].Errores));
        Check("P ruta vacia", "Falta la ruta", string.Join("; ", porFila[8].Errores));
        Check("P fila valida con salto de linea en comentario", 0, porFila[9].Errores.Count);
        Check("P padre de la fila 2", "soria > sap", porFila[2].ClavePadre);

        using (var g = new GlpiFalso())
        {
            var cfg = Cfg(g.Url);
            var grupo = g.Sembrar("Group", "N2", "N2", "groups_id");
            g.Sembrar("Group", "Redes", "N2 > Redes", "groups_id", grupo);
            var soria = g.Sembrar("ITILCategory", "Soria", "Soria", "itilcategories_id");
            g.Sembrar("ITILCategory", "SAP", "Soria > SAP", "itilcategories_id", soria);
            var sap = Convert.ToInt32(g.Tabla("ITILCategory")[1]["id"]);
            // GLPI 10 guarda el "&" y el separador con entidades HTML.
            g.Sembrar("ITILCategory", "Desbloqueo&#38;Reseteo", "Soria &#62; SAP &#62; Desbloqueo&#38;Reseteo", "itilcategories_id", sap);

            Func<PeticionCargaGlpi> plan = () => Pet("ITILCategory",
                Ruta(2, "Soria"),
                Ruta(3, "Soria > SAP > Desbloqueo&Reseteo"),
                Ruta(4, "Soria > Básculas"),
                Ruta(5, "Soria > Básculas > Carga de precios", new Dictionary<string, object> { { "groups_id", "N2 > Redes" }, { "is_helpdeskvisible", 0 }, { "comment", "x" } }),
                Ruta(6, "Soria > Nada > Hoja"),
                Ruta(7, "Soria > Caja", new Dictionary<string, object> { { "groups_id", "N9 > No existe" } }),
                Ruta(8, "Soria > FALLA"),
                Ruta(9, "Soria > Mal", new Dictionary<string, object> { { "otro", "x" } }));

            // ---- S simular
            var log = Correr(cfg, plan(), true);
            Check("S acciones", "Soria=Sin cambio | Soria > Básculas=Se crearía | Soria > Caja=Error | Soria > FALLA=Se crearía | Soria > Mal=Omitida | Soria > SAP > Desbloqueo&Reseteo=Sin cambio | Soria > Básculas > Carga de precios=Se crearía | Soria > Nada > Hoja=Error",
                  Acciones(log));
            Check("S simular no escribe", 0, g.Llamadas.Count(x => x.StartsWith("POST /ITILCategory")));
            Check("S cierra la sesion", 1, g.Llamadas.Count(x => x == "GET /killSession"));
            Check("S entidad del servidor", "7/True", ((Dictionary<string, object>)g.Entidades)["entities_id"] + "/" + ((Dictionary<string, object>)g.Entidades)["is_recursive"]);
            Check("S detalle de referencia faltante", "No existe «N9 > No existe» en Group", log.First(l => (int)l["fila"] == 7)["detalle"]);
            Check("S detalle de padre faltante", "No existe el padre «Soria > Nada»", log.First(l => (int)l["fila"] == 6)["detalle"]);

            // ---- L cargar
            g.Llamadas.Clear();
            log = Correr(cfg, plan(), false);
            Check("L acciones", "Soria=Sin cambio | Soria > Básculas=Creada | Soria > Caja=Error | Soria > FALLA=Error | Soria > Mal=Omitida | Soria > SAP > Desbloqueo&Reseteo=Sin cambio | Soria > Básculas > Carga de precios=Creada | Soria > Nada > Hoja=Error",
                  Acciones(log));
            var basculas = g.Altas.First(a => (string)a["name"] == "Básculas");
            var carga = g.Altas.First(a => (string)a["name"] == "Carga de precios");
            var idBasculas = log.First(l => (int)l["fila"] == 4)["id"];
            Check("L hijo apunta al padre recien creado", idBasculas, carga["itilcategories_id"]);
            Check("L padre de primer nivel apunta a Soria existente", soria, basculas["itilcategories_id"]);
            Check("L referencia por ruta resuelta", Convert.ToInt32(g.Tabla("Group")[1]["id"]), carga["groups_id"]);
            Check("L entidad y recursivo del servidor", "7/1", carga["entities_id"] + "/" + carga["is_recursive"]);
            Check("L bool como 0/1 y texto", "0/x", carga["is_helpdeskvisible"] + "/" + carga["comment"]);
            Check("L campos enviados = lista permitida + fijos", "comment,entities_id,groups_id,is_helpdeskvisible,is_recursive,itilcategories_id,name",
                  string.Join(",", carga.Keys.OrderBy(k => k, StringComparer.Ordinal)));
            Check("L error de GLPI por fila con codigo", true, ((string)log.First(l => (int)l["fila"] == 8)["detalle"]).Contains("ERROR_GLPI_ADD"));
            Check("L resumen", "Creada:2,Error:3,Omitida:1,Sin cambio:2",
                  string.Join(",", GlpiCarga.Resumen(log).OrderBy(k => k.Key, StringComparer.Ordinal).Select(k => k.Key + ":" + k.Value)));
            var altas = g.Altas.Count;
            log = Correr(cfg, plan(), false);
            Check("L segunda carga no crea nada", altas, g.Altas.Count);
            Check("L segunda carga: creados ahora Sin cambio", 4, log.Count(l => (string)l["accion"] == GlpiCarga.SinCambio));

            // Referencia por nombre (Appliance -> ApplianceType)
            g.Sembrar("ApplianceType", "SaaS");
            log = Correr(cfg, Pet("Appliance", Nombre(2, "Teams", new Dictionary<string, object> { { "appliancetypes_id", "saas" } }), Nombre(3, "Otra", new Dictionary<string, object> { { "appliancetypes_id", "SaaS > X" } })), false);
            Check("L referencia por nombre", "Teams=Creada | Otra=Error", Acciones(log));

            // ---- A autenticacion y encabezados
            var init = g.Encabezados.Where(h => h["ruta"] == "/initSession").ToList();
            Check("A token de usuario solo en initSession", true, g.Encabezados.All(h => (h["ruta"] == "/initSession") == (h["Authorization"] != null)));
            Check("A sin App-Token configurado no se manda", true, g.Encabezados.All(h => h["App-Token"] == null));
            Check("A Session-Token en lo demas", true, g.Encabezados.Where(h => h["ruta"] != "/initSession").All(h => h["Session-Token"] == "SESION-1"));
            Check("A hubo initSession", true, init.Count > 0);

            g.ExigirApp = true;
            Check("A GLPI exige App-Token y falta", "GlpiRechazo", ClaseDe(() => Correr(cfg, plan(), true)));
            g.Encabezados.Clear();
            Check("A con App-Token", "sin error", ClaseDe(() => Correr(Cfg(g.Url, GlpiFalso.AppBueno), plan(), true)));
            Check("A App-Token en todas las llamadas", true, g.Encabezados.All(h => h["App-Token"] == GlpiFalso.AppBueno));
            g.ExigirApp = false;

            var malo = GlpiConfig.Leer(Ajustes(new Dictionary<string, string> { { AccesoGlpi.ClaveUrl, g.Url }, { GlpiConfig.ClaveUserToken, "TOKEN-MALO-123" } }));
            try { Correr(malo, plan(), true); Check("A token malo falla", "GlpiRechazo", "sin error"); }
            catch (GlpiError e)
            {
                Check("A token malo: codigo de GLPI", "ERROR_GLPI_LOGIN_USER_TOKEN", e.GlpiCodigo);
                Check("A token malo: mensaje sin token ni URL", false, e.Message.Contains("TOKEN-MALO") || e.Message.Contains("127.0.0.1"));
            }

            using (var api = new GlpiCliente(cfg))
            {
                api.Abrir();
                var s = api.Sesion();
                Check("A probar: usuario y perfil", "svc_cargador/Super-Admin/Entidad raíz", s["usuario"] + "/" + s["perfil"] + "/" + s["entidad"]);
            }

            // ---- G paginacion
            for (var i = 0; i < 2500; i++) g.Sembrar("Location", "L" + i, "L" + i, "locations_id");
            g.Llamadas.Clear();
            log = Correr(cfg, Pet("Location", Ruta(2, "L2499"), Ruta(3, "L0"), Ruta(4, "Nueva")), true);
            Check("G lista completa en 3 paginas", "L0=Sin cambio | L2499=Sin cambio | Nueva=Se crearía", string.Join(" | ", log.OrderBy(l => (string)l["registro"], StringComparer.Ordinal).Select(l => l["registro"] + "=" + l["accion"])));
            Check("G paginas leidas", 3, g.Llamadas.Count(x => x.StartsWith("GET /Location")));
            for (var i = 0; i < 1000; i++) g.Sembrar("Calendar", "C" + i);
            g.Llamadas.Clear();
            log = Correr(cfg, Pet("Calendar", Nombre(2, "C999")), true);
            Check("G exactamente 1000: una sola pagina", "1/Sin cambio", g.Llamadas.Count(x => x.StartsWith("GET /Calendar")) + "/" + log[0]["accion"]);

            // ---- N red
            log = Correr(cfg, Pet("TaskCategory", Ruta(2, "Antes"), Ruta(3, "CORTE"), Ruta(4, "Despues")), false);
            Check("N corte: lo que sigue no se procesa", "Antes=Creada | CORTE=Error | Despues=No procesada", Acciones(log));
            g.Redirigir = true;
            g.Llamadas.Clear();
            Check("N redireccion no se sigue", "GlpiRechazo", ClaseDe(() => Correr(cfg, plan(), true)));
            Check("N solo una llamada (initSession)", 1, g.Llamadas.Count);
            g.Redirigir = false;

            // ---- U actualizar
            Check("U sin actualizar nunca hubo PUT", 0, g.Cambios.Count);
            Check("U name no se puede mandar como campo", "Campo no permitido: name",
                  string.Join("; ", PetAct("ITILCategory", Ruta(2, "Soria", new Dictionary<string, object> { { "name", "Otro" } })).Filas[0].Errores));
            var u = g.Sembrar("TaskCategory", "Grupo", "Grupo", "taskcategories_id");
            g.Tabla("TaskCategory").Last()["is_active"] = 1;
            g.Tabla("TaskCategory").Last()["comment"] = "viejo &amp; igual";
            g.Sembrar("TaskCategory", "Hoja", "Grupo > Hoja", "taskcategories_id", u);
            g.Tabla("TaskCategory").Last()["is_active"] = 1;
            g.Sembrar("TaskCategory", "NOGUARDA", "NOGUARDA", "taskcategories_id");
            Func<PeticionCargaGlpi> planU = () => PetAct("TaskCategory",
                Ruta(2, "Grupo", new Dictionary<string, object> { { "is_active", 0 }, { "comment", "viejo & igual" } }),
                Ruta(3, "Grupo > Hoja", new Dictionary<string, object> { { "is_active", 1 } }),
                Ruta(4, "Grupo > Nueva", new Dictionary<string, object> { { "is_active", 1 } }),
                Ruta(5, "NOGUARDA", new Dictionary<string, object> { { "is_active", 0 } }),
                Ruta(6, "Hoja2"));
            log = Correr(cfg, planU(), true);
            Check("U simular", "Grupo=Se actualizaría | NOGUARDA=Se actualizaría | Hoja2=Se crearía | Grupo > Hoja=Sin cambio | Grupo > Nueva=Se crearía", Acciones(log));
            Check("U simular: detalle solo lo que cambia (comentario con entidad HTML es igual)", "is_active: 1 \u2192 0", log[0]["detalle"]);
            Check("U simular no escribe", 0, g.Cambios.Count);
            log = Correr(cfg, planU(), false);
            Check("U cargar", "Grupo=Actualizada | NOGUARDA=Error | Hoja2=Creada | Grupo > Hoja=Sin cambio | Grupo > Nueva=Creada", Acciones(log));
            Check("U PUT solo con el campo que cambio", "_id,is_active", string.Join(",", g.Cambios[0].Keys.OrderBy(k => k, StringComparer.Ordinal)));
            Check("U GLPI dice false = Error", true, ((string)log.First(l => (int)l["fila"] == 5)["detalle"]).Contains("no guardo"));
            Check("U registro cambiado en GLPI", 0, g.Tabla("TaskCategory").First(x => (string)x["name"] == "Grupo")["is_active"]);
            var puts = g.Cambios.Count;
            log = Correr(cfg, planU(), false);
            Check("U segunda corrida: ningun PUT guardado nuevo", puts, g.Cambios.Count);
            Check("U segunda corrida: Grupo sin diferencias", "Ya existe, sin diferencias", log.First(l => (int)l["fila"] == 2)["detalle"]);
            log = Correr(cfg, PetAct("ITILCategory", Ruta(2, "Soria > Básculas > Carga de precios", new Dictionary<string, object> { { "groups_id", "N2" } })), true);
            Check("U referencia convertida a ID antes de comparar", "groups_id: " + Convert.ToInt32(g.Tabla("Group")[1]["id"]) + " \u2192 " + grupo, log[0]["detalle"]);

            // ---- D datos reales (glpi/datos-soria.js)
            var texto = File.ReadAllText(Path.Combine("glpi", "datos-soria.js"), Encoding.UTF8);
            var arr = (object[])js.DeserializeObject(texto.Substring(texto.IndexOf('[')).TrimEnd().TrimEnd(';'));
            var filas = arr.Select((x, i) => (object)Ruta(i + 2, (string)((Dictionary<string, object>)x)["ruta"])).ToArray();
            var mapa = new Dictionary<string, string> { { "incidente", "is_incident" }, { "solicitud", "is_request" }, { "problema", "is_problem" }, { "cambio", "is_change" }, { "visible_autoservicio", "is_helpdeskvisible" } };
            var filasCompletas = arr.Select((x, i) =>
            {
                var d = (Dictionary<string, object>)x;
                var campos = mapa.Where(m => d.ContainsKey(m.Key)).ToDictionary(m => m.Value, m => (object)((string)d[m.Key] == "Sí" ? 1 : 0));
                return (object)Ruta(i + 2, (string)d["ruta"], campos);
            }).ToArray();
            // Lo que paso en eddisaka: primera carga sin columnas Visible en ...
            g.Datos.Remove("ITILCategory");
            Correr(cfg, Pet("ITILCategory", filas), false);
            Check("D primera carga: padres seleccionables (el problema)", 21, g.Tabla("ITILCategory").Count(x => Convert.ToInt32(x["is_incident"]) == 1));
            g.Cambios.Clear();
            log = Correr(cfg, PetAct("ITILCategory", filasCompletas), true);
            Check("D simular arreglo: 7 padres se actualizarian, 14 sin cambio", "Se actualizaría:7,Sin cambio:14",
                  string.Join(",", GlpiCarga.Resumen(log).OrderBy(k => k.Key, StringComparer.Ordinal).Select(k => k.Key + ":" + k.Value)));
            log = Correr(cfg, PetAct("ITILCategory", filasCompletas), false);
            Check("D arreglo: 7 PUT con los 5 campos en 0", "7/7", g.Cambios.Count + "/" + g.Cambios.Count(c => c.Count == 6 && mapa.Values.All(k => Convert.ToInt32(c[k]) == 0)));
            Check("D arreglo: solo las 14 hojas quedan seleccionables", 14, g.Tabla("ITILCategory").Count(x => Convert.ToInt32(x["is_incident"]) == 1));
            Check("D arreglo: Soria ya no se elige", 0, g.Tabla("ITILCategory").First(x => (string)x["completename"] == "Soria")["is_helpdeskvisible"]);
            // Carga desde cero con los datos nuevos
            g.Datos.Remove("ITILCategory");
            log = Correr(cfg, Pet("ITILCategory", filasCompletas), false);
            Check("D desde cero: padres no seleccionables", 7, g.Tabla("ITILCategory").Count(x => Convert.ToInt32(x["is_incident"]) == 0));
            g.Datos.Remove("ITILCategory");
            log = Correr(cfg, Pet("ITILCategory", filas), false);
            Check("D 21 categorias Phiqus creadas", 21, log.Count(l => (string)l["accion"] == GlpiCarga.Creada));
            Check("D rutas completas en GLPI", true, g.Tabla("ITILCategory").Any(x => (string)x["completename"] == "Soria > Usuarios RED > Reseteo de contraseña de red"));
            log = Correr(cfg, Pet("ITILCategory", filas), false);
            Check("D segunda carga: 21 Sin cambio", 21, log.Count(l => (string)l["accion"] == GlpiCarga.SinCambio));
        }

        // GLPI apagado (puerto cerrado)
        var cerrado = Cfg("http://127.0.0.1:1/glpi/apirest.php");
        Check("N GLPI apagado = SinConexion", "SinConexion", ClaseDe(() => Correr(cerrado, Pet("Group", Ruta(2, "A")), true)));

        Console.WriteLine(fallos == 0 ? "OK" : fallos + " FALLOS");
        return fallos == 0 ? 0 : 1;
    }
}
