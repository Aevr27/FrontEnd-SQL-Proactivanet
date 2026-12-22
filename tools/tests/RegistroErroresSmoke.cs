// Prueba offline de la bitacora de errores (App_Code/RegistroErrores.cs) y de
// las bases de handlers (App_Code/ManejadoresJson.cs). Sin IIS ni SQL Server:
// escribe solo en una carpeta temporal que borra al terminar.
//
//   L  la linea: JSON valido, contexto de la peticion, cadena de excepciones
//   S  nada secreto llega al archivo (patrones y valores reales del .config)
//   M  datos de filas, usuarios y correos que SQL Server y ASP.NET copian en
//      sus mensajes; tabla, columna y restriccion se conservan
//   A  el archivo: se escribe, respeta el tope diario y nunca lanza
//   F  lo que no se pudo escribir se avisa en la siguiente linea
//   R  retencion: que se borra, que nunca, y una vez al dia
//   D  DashboardHandler.Registrar escribe aunque no haya HttpContext
//   H  ManejadorConsulta / ManejadorAdmin: 405, 400 sin bitacora, 500 con ella,
//      y la respuesta no cambia aunque la bitacora no se pueda escribir
//
// Compilar y correr desde la raiz del repo (Git Bash: MSYS_NO_PATHCONV=1):
//   csc /nologo /target:library /out:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll App_Code\*.cs
//   csc /nologo /out:RegistroErroresSmoke.exe /r:adm.dll /r:System.dll /r:System.Core.dll /r:System.Web.dll ^
//       /r:System.Web.Extensions.dll /r:System.Configuration.dll tools\tests\RegistroErroresSmoke.cs
//   RegistroErroresSmoke.exe      # escribe su .exe.config con secretos falsos y se relanza

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Principal;
using System.Web;
using System.Web.Script.Serialization;

sealed class ConsultaDePrueba : ManejadorConsulta
{
    public Exception Lanza;
    protected override string Origen { get { return "prueba.ashx"; } }
    protected override bool SoloGet { get { return true; } }
    protected override string TipoSolicitudInvalida(Exception ex) { return ex is ArgumentException ? "SolicitudInvalida" : null; }
    protected override void Atender(HttpContext context, JavaScriptSerializer json)
    {
        if (Lanza != null) throw Lanza;
        context.Response.Write(json.Serialize(new Dictionary<string, object> { { "ok", true } }));
    }
}

sealed class AdminDePrueba : ManejadorAdmin
{
    public override void ProcessRequest(HttpContext context)
    {
        DashboardHandler.Responder(context, delegate { return Error(context, 409, "Ya existe.", "Duplicado"); });
    }
}

public static class RegistroErroresSmoke
{
    const string Clave = "Clave-De-Prueba-9x7";
    const string Token = "TokGlpiFalso1234567";
    const string Firma = "FirmaTeamsFalsa42";
    static int fallos = 0, pasados = 0;

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado); var o = Convert.ToString(obtenido);
        var ok = e == o; if (ok) pasados++; else fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    static HttpContext Contexto(string query, string cuenta, StringWriter sw)
    {
        var ctx = new HttpContext(new HttpRequest("prueba.ashx", "http://localhost/handlers/prueba.ashx", query), new HttpResponse(sw));
        if (cuenta != null) ctx.User = new GenericPrincipal(new GenericIdentity(cuenta, "Negotiate"), new string[0]);
        return ctx;
    }

    static Exception Lanzada(Exception ex) { try { throw ex; } catch (Exception e) { return e; } }

    static string[] Lineas(string dir)
    {
        return Directory.Exists(dir)
            ? Directory.GetFiles(dir, "errores-*.jsonl").SelectMany(f => File.ReadAllLines(f)).ToArray()
            : new string[0];
    }

    public static int Main()
    {
        // Los secretos falsos van en el .config, como en el servidor: hay que
        // relanzar para que ConfigurationManager los lea.
        var exe = Process.GetCurrentProcess().MainModule.FileName;
        if (!File.Exists(exe + ".config"))
        {
            File.WriteAllText(exe + ".config",
                "<?xml version=\"1.0\"?><configuration><connectionStrings>" +
                "<add name=\"TicketsProactivanet\" connectionString=\"Server=(local)\\nadie;Database=x;User ID=UsuarioSqlFalso;Password=" + Clave + "\"/>" +
                "</connectionStrings><appSettings><add key=\"GlpiUserToken\" value=\"" + Token + "\"/>" +
                "<add key=\"TeamsWebhookUrl\" value=\"https://x.invalid/flujo?sig=" + Firma + "\"/></appSettings></configuration>");
            var p = Process.Start(new ProcessStartInfo(exe) { UseShellExecute = false });
            p.WaitForExit();
            File.Delete(exe + ".config");
            return p.ExitCode;
        }

        var json = new JavaScriptSerializer();
        var ahora = new DateTime(2026, 12, 17, 9, 30, 0);

        // ---- L) la linea ----
        var interna = new InvalidOperationException("falla interna");
        var ex = Lanzada(new ApplicationException("falla externa", interna));
        var ctx = Contexto("accion=listar&persona=Juan%20Perez&folio=PRB%202026-1", @"SORIANA\t_prueba", new StringWriter());
        var d = json.Deserialize<Dictionary<string, object>>(RegistroErrores.Linea("prueba.ashx", ex, ctx, ahora));
        var exs = (System.Collections.ArrayList)d["excepciones"];
        Check("L1 fecha, categoria, metodo, ruta y usuario", "2026-12-17T09:30:00|prueba.ashx|GET|/handlers/prueba.ashx|SORIANA\\t_prueba",
              d["fecha"] + "|" + d["categoria"] + "|" + d["metodo"] + "|" + d["ruta"] + "|" + d["usuario"]);
        Check("L2 cadena de excepciones con tipo y mensaje", "2|System.ApplicationException|falla externa|System.InvalidOperationException|falla interna",
              exs.Count + "|" + ((Dictionary<string, object>)exs[0])["tipo"] + "|" + ((Dictionary<string, object>)exs[0])["mensaje"] + "|" +
              ((Dictionary<string, object>)exs[1])["tipo"] + "|" + ((Dictionary<string, object>)exs[1])["mensaje"]);
        Check("L3 la pila de la lanzada", true, Convert.ToString(((Dictionary<string, object>)exs[0])["pila"]).Contains("Lanzada"));
        var par = (Dictionary<string, object>)d["parametros"];
        Check("L4 parametros: valor solo de los conocidos; persona, solo el nombre", "listar|PRB 2026-1|(omitido)",
              par["accion"] + "|" + par["folio"] + "|" + par["persona"]);
        var sinCtx = json.Deserialize<Dictionary<string, object>>(RegistroErrores.Linea("x", ex, null, ahora));
        Check("L5 sin HttpContext: sin ruta ni usuario, con la excepcion", "False|False|2",
              sinCtx.ContainsKey("ruta") + "|" + sinCtx.ContainsKey("usuario") + "|" + ((System.Collections.ArrayList)sinCtx["excepciones"]).Count);

        // ---- S) secretos ----
        var malos = new[]
        {
            "Login failed; Server=a;User ID=otro;Password=pw-suelta-123;Encrypt=True",
            "falla con " + Clave + " suelta",
            "api: user_token " + Token,
            "POST https://x.invalid/flujo?api-version=1&sig=" + Firma + "&sp=x",
            "Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.abc.def",
            "{\"access_token\":\"tok-de-graph-abcdef\",\"refresh_token\":\"r-ghijkl\"}",
            "contrase\u00f1a=mi-clave-larga",
        };
        var linea = RegistroErrores.Linea("s", Lanzada(new Exception(string.Join(" | ", malos))), Contexto("sig=abc123456&token=zzz", null, new StringWriter()), ahora);
        var fugas = new[] { "pw-suelta-123", Clave, Token, Firma, "eyJhbGciOiJIUzI1NiJ9", "tok-de-graph-abcdef", "r-ghijkl", "mi-clave-larga", "UsuarioSqlFalso", "abc123456", "zzz" }
                    .Where(s => linea.Contains(s)).ToArray();
        Check("S1 ningun secreto en la linea", "", string.Join(",", fugas));
        Check("S2 el resto del mensaje se conserva", "True|True", linea.Contains("Login failed") + "|" + linea.Contains("suelta"));

        // ---- M) datos en los mensajes ----
        Func<string, string> L = s => RegistroErrores.Limpiar(s, null);
        var dup = L("Violation of PRIMARY KEY constraint 'PK_Ini'. Cannot insert duplicate key in object 'dbo.Iniciativa'. " +
                    "The duplicate key value is (REQ 2026-000004, Juan Perez).\r\nThe statement has been terminated.");
        Check("M1 2627: sin el valor duplicado; restriccion, tabla y el resto se quedan", "False|True|True|True|True",
              dup.Contains("Juan Perez") + "|" + dup.Contains("PK_Ini") + "|" + dup.Contains("dbo.Iniciativa") + "|" +
              dup.Contains("value is (***)") + "|" + dup.Contains("The statement has been terminated."));
        var tru = L("String or binary data would be truncated in table 'Db.dbo.T', column 'Nombre'. Truncated value: 'Maria Lopez'.");
        Check("M2 2628: sin el valor truncado; tabla y columna se quedan", "False|True", tru.Contains("Maria") + "|" + tru.Contains("column 'Nombre'"));
        var conv = L("Conversion failed when converting the nvarchar value 'Pedro Paramo' to data type int.");
        Check("M3 245: sin el valor; el tipo se queda", "False|True", conv.Contains("Pedro") + "|" + conv.Contains("data type int"));
        Check("M4 18456: sin la cuenta", false, L("Login failed for user 'svc_tablero'.").Contains("svc_tablero"));
        var val = L("A potentially dangerous Request.QueryString value was detected from the client (q=\"<script>alert(1)</script>\").");
        Check("M5 validacion de ASP.NET: sin el texto del cliente", "False|True", val.Contains("script") + "|" + val.Contains("Request.QueryString"));
        Check("M6 correo: sin la cuenta, con el dominio", "Sin solicitante valido: ***@soriana.com.",
              L("Sin solicitante valido: juan.perez@soriana.com."));
        var es = L("El valor de la clave duplicada es (Ana Diaz).") + "|" + L("Valor truncado: 'Ana Diaz'.") +
                 "|" + L("Error al convertir el valor nvarchar 'Ana Diaz' al tipo de datos int.");
        Check("M7 los mismos mensajes en espanol", false, es.Contains("Ana"));
        Check("M8 un mensaje sin datos queda igual", "Could not find stored procedure 'dbo.usp_X'.",
              L("Could not find stored procedure 'dbo.usp_X'."));
        var conRuta = json.Deserialize<Dictionary<string, object>>(RegistroErrores.Linea("p", ex,
            new HttpContext(new HttpRequest("prueba.ashx", "http://localhost/handlers/prueba.ashx", ""), new HttpResponse(new StringWriter())), ahora));
        Check("M9 ruta = el handler", "/handlers/prueba.ashx", conRuta["ruta"]);

        // ---- R) retencion, sin IIS ----
        Check("R1 ErroresDiasRetencion: vacia, no entera o negativa = 30; 0 = no borrar; tope 3650",
              "30|30|30|30|30|0|7|3650",
              string.Join("|", new[] { null, "", " ", "abc", "-5", "0", " 7 ", "99999" }.Select(v => RegistroErrores.DiasRetencion(v))));
        var dirR = Path.Combine(Path.GetTempPath(), "RegistroErroresRet_" + Guid.NewGuid().ToString("N"));
        try
        {
            var hoy = new DateTime(2026, 12, 17, 23, 59, 0);
            Check("R2 carpeta inexistente: 0, sin lanzar", 0, RegistroErrores.Purgar(dirR, hoy, 30));
            Directory.CreateDirectory(Path.Combine(dirR, "sub"));
            Directory.CreateDirectory(Path.Combine(dirR, "errores-2019-01-01.jsonl"));
            var nuestros = new[] { "errores-2026-10-01.jsonl", "errores-2026-11-07.jsonl", "errores-2026-11-17.jsonl",
                                   "errores-2026-11-18.jsonl", "errores-2026-12-16.jsonl", "errores-2026-12-17.jsonl", "errores-2027-01-05.jsonl" };
            var ajenos = new[] { "errores-2020-01-01.jsonl.bak", "otro-2020-01-01.jsonl", "errores-2020-01-01.txt", "errores-viejo.jsonl",
                                 "errores-2020-13-01.jsonl", "Errores-2020-01-01.jsonl", "errores-2020-01-01 copia.jsonl",
                                 "errores-2020-01-01.jsonl.jsonl", "web.config", Path.Combine("sub", "errores-2020-01-01.jsonl") };
            foreach (var n in nuestros.Concat(ajenos)) File.WriteAllText(Path.Combine(dirR, n), "{}\n");
            Func<string> quedan = () => string.Join(",", nuestros.Where(n => File.Exists(Path.Combine(dirR, n))).Select(n => n.Substring(8, 10)));

            int borrados;
            // Abierto por otro proceso: no se puede borrar y la purga sigue.
            using (new FileStream(Path.Combine(dirR, "errores-2026-10-01.jsonl"), FileMode.Open, FileAccess.Read, FileShare.None))
                borrados = RegistroErrores.Purgar(dirR, hoy, 30);
            Check("R3 30 dias: borra lo anterior al 2026-11-18; uno bloqueado no detiene la purga", "2|2026-10-01,2026-11-18,2026-12-16,2026-12-17,2027-01-05",
                  borrados + "|" + quedan());
            Check("R4 0 dias: no borra nada", "0|2026-10-01,2026-11-18,2026-12-16,2026-12-17,2027-01-05", RegistroErrores.Purgar(dirR, hoy, 0) + "|" + quedan());
            Check("R5 1 dia: solo hoy y lo futuro se quedan", "3|2026-12-17,2027-01-05", RegistroErrores.Purgar(dirR, hoy, 1) + "|" + quedan());
            Check("R6 ningun archivo ajeno ni subcarpeta se toca", "", string.Join(",", ajenos.Where(n => !File.Exists(Path.Combine(dirR, n)))) +
                  (Directory.Exists(Path.Combine(dirR, "errores-2019-01-01.jsonl")) ? "" : "carpeta"));
        }
        finally { try { Directory.Delete(dirR, true); } catch (Exception) { } }

        // ---- A) el archivo ----
        var dir = Path.Combine(Path.GetTempPath(), "RegistroErroresSmoke_" + Guid.NewGuid().ToString("N"));
        RegistroErrores.DirectorioForzado = dir;
        Func<int, string> viejo = n => Path.Combine(dir, "errores-" + DateTime.Now.AddDays(-n).ToString("yyyy-MM-dd") + ".jsonl");
        try
        {
            Directory.CreateDirectory(dir);
            File.WriteAllText(viejo(40), "{}\n");
            RegistroErrores.Registrar("a.ashx", ex, ctx);
            var purgoAlEscribir = !File.Exists(viejo(40));
            File.WriteAllText(viejo(41), "{}\n");
            RegistroErrores.Registrar("b.ashx", ex, null);
            Check("R7 el primer error del dia purga (30 dias por omision); los siguientes, no", "True|True", purgoAlEscribir + "|" + File.Exists(viejo(41)));
            File.Delete(viejo(41));
            var ls = Lineas(dir);
            Check("A1 una linea JSON por error, en errores-aaaa-mm-dd.jsonl", "2|a.ashx|b.ashx|True",
                  ls.Length + "|" + json.Deserialize<Dictionary<string, object>>(ls[0])["categoria"] + "|" +
                  json.Deserialize<Dictionary<string, object>>(ls[1])["categoria"] + "|" +
                  File.Exists(Path.Combine(dir, "errores-" + DateTime.Now.ToString("yyyy-MM-dd") + ".jsonl")));

            RegistroErrores.MaxBytesPorDia = 1;
            RegistroErrores.Registrar("c.ashx", ex, null);
            RegistroErrores.Registrar("d.ashx", ex, null);
            ls = Lineas(dir);
            Check("A2 tope del dia: un aviso y nada mas", "3|RegistroErrores|True",
                  ls.Length + "|" + json.Deserialize<Dictionary<string, object>>(ls[2])["categoria"] + "|" + ls[2].Contains("Tope diario"));
            RegistroErrores.MaxBytesPorDia = 10L * 1024 * 1024;

            // Una carpeta que no se puede crear (su ruta pasa por un archivo).
            RegistroErrores.DirectorioForzado = Path.Combine(Path.Combine(dir, "errores-" + DateTime.Now.ToString("yyyy-MM-dd") + ".jsonl"), "sub");
            var lanzo = false;
            try { RegistroErrores.Registrar("e.ashx", ex, ctx); RegistroErrores.Registrar(null, null, null); }
            catch (Exception) { lanzo = true; }
            Check("A3 sin donde escribir (o sin excepcion): no lanza", false, lanzo);

            // ---- D) DashboardHandler.Registrar ----
            RegistroErrores.DirectorioForzado = dir;
            HttpContext.Current = null;
            var antes = Lineas(dir).Length;
            DashboardHandler.Registrar("hilo.sin.contexto", ex);
            var tras = Lineas(dir);
            Check("F1 tras una falla: un aviso con cuantos se perdieron, y luego la linea", "2|RegistroErrores|True|hilo.sin.contexto",
                  tras.Length - antes != 2 ? (tras.Length - antes) + " lineas nuevas" :
                  "2|" + json.Deserialize<Dictionary<string, object>>(tras[antes])["categoria"] + "|" +
                  tras[antes].Contains("1 error(es) anterior(es) no se pudieron escribir") + "|" +
                  json.Deserialize<Dictionary<string, object>>(tras[antes + 1])["categoria"]);
            DashboardHandler.Registrar("hilo.sin.contexto", ex);
            Check("D1 sin HttpContext (hilos de fondo) tambien se escribe; el aviso no se repite", antes + 3, Lineas(dir).Length);

            // ---- H) bases de handlers ----
            var h = new ConsultaDePrueba();
            var sw = new StringWriter();
            var c = Contexto("", null, sw);
            HttpContext.Current = c;
            h.ProcessRequest(c);
            Check("H1 GET: el cuerpo del handler, JSON sin cache", "200|application/json; charset=utf-8|{\"ok\":true}",
                  c.Response.StatusCode + "|" + c.Response.ContentType + "|" + sw);

            sw = new StringWriter(); c = Contexto("", null, sw);
            typeof(HttpRequest).GetField("_httpMethod", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Instance).SetValue(c.Request, "POST");
            h.ProcessRequest(c);
            Check("H2 SoloGet: POST = 405 MetodoNoPermitido", "405|{\"error\":\"Solo se acepta GET.\",\"tipo\":\"MetodoNoPermitido\"}", c.Response.StatusCode + "|" + sw);

            antes = Lineas(dir).Length;
            sw = new StringWriter(); c = Contexto("", null, sw); HttpContext.Current = c;
            h.Lanza = new ArgumentException("Fecha invalida.");
            h.ProcessRequest(c);
            Check("H3 solicitud invalida: 400 con su mensaje, sin bitacora", "400|{\"error\":\"Fecha invalida.\",\"tipo\":\"SolicitudInvalida\"}|" + antes,
                  c.Response.StatusCode + "|" + sw + "|" + Lineas(dir).Length);

            sw = new StringWriter(); c = Contexto("accion=x", null, sw); HttpContext.Current = c;
            h.Lanza = new InvalidOperationException("detalle interno " + Clave);
            h.ProcessRequest(c);
            var ultima = Lineas(dir).Last();
            Check("H4 falla: 500 con el mensaje saneado; el detalle a la bitacora, sin el secreto",
                  "500|False|True|prueba.ashx|True|False",
                  c.Response.StatusCode + "|" + sw.ToString().Contains("detalle interno") + "|" + sw.ToString().Contains("\"tipo\":\"InvalidOperationException\"") + "|" +
                  json.Deserialize<Dictionary<string, object>>(ultima)["categoria"] + "|" + ultima.Contains("detalle interno") + "|" + ultima.Contains(Clave));

            sw = new StringWriter(); c = Contexto("", null, sw); HttpContext.Current = c;
            new AdminDePrueba().ProcessRequest(c);
            Check("H5 ManejadorAdmin.Error: estado y {error, tipo}", "409|{\"error\":\"Ya existe.\",\"tipo\":\"Duplicado\"}", c.Response.StatusCode + "|" + sw);
            // La misma falla con la bitacora sin donde escribir: misma respuesta.
            sw = new StringWriter(); c = Contexto("accion=x", null, sw); HttpContext.Current = c;
            h.ProcessRequest(c);
            var buena = c.Response.StatusCode + "|" + c.Response.ContentType + "|" + sw;
            RegistroErrores.DirectorioForzado = Path.Combine(Path.Combine(dir, "errores-" + DateTime.Now.ToString("yyyy-MM-dd") + ".jsonl"), "sub");
            sw = new StringWriter(); c = Contexto("accion=x", null, sw); HttpContext.Current = c;
            var lanzoH = false;
            try { h.ProcessRequest(c); } catch (Exception) { lanzoH = true; }
            Check("H7 bitacora sin donde escribir: misma respuesta 500, sin lanzar", "False|" + buena,
                  lanzoH + "|" + c.Response.StatusCode + "|" + c.Response.ContentType + "|" + sw);
            RegistroErrores.DirectorioForzado = dir;
            Check("H8 el mensaje al usuario apunta a la bitacora, sin ruta", "True|False|False",
                  buena.Contains(DashboardHandler.DetalleEnBitacora) + "|" + buena.Contains("App_Data") + "|" + buena.Contains("traza"));

            Check("H6 ninguno es reutilizable", "False|False", ((IHttpHandler)h).IsReusable + "|" + ((IHttpHandler)new AdminDePrueba()).IsReusable);
        }
        finally
        {
            HttpContext.Current = null;
            RegistroErrores.DirectorioForzado = null;
            try { Directory.Delete(dir, true); } catch (Exception) { }
        }

        Console.WriteLine(fallos == 0 ? "OK: todo paso (" + pasados + ")" : "FALLOS: " + fallos);
        return fallos == 0 ? 0 : 1;
    }
}
