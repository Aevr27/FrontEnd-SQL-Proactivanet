// Prueba offline (sin IIS, sin SQL Server, sin GLPI) de la puerta del modulo
// GLPI de prueba: App_Code/AccesoGlpi.cs y su enganche en AdminAccesoModulo.
// La autorizacion sale de fuentes falsas: el modelo central
// (AccesoModulo.Fuente, sql/53) para GLPI y AccesoAdmin.FuenteRoles para las
// rutas de Admin que se comprueban sin cambios; la configuracion de
// AccesoGlpi.LeerAjuste.
//
//   K  sin GlpiApiUrl: 404 en pagina y handler, tambien para ADM.
//   M  modulo: pasan el ADM global y GLPI.OPERADOR; MOD de Iniciativas,
//      VER-sin-rol, VIEWER y anonimo 403; variantes de mayusculas y de
//      puntos finales caen en la misma puerta; rutas parecidas que no son del
//      modulo y Admin siguen como antes.
//   H  Exigir de handler: 404 apagado, 403 por rol, 403 POST de otra pagina.
//   C  central: modulo GLPI inactivo = 403 tambien para ADM global; consulta
//      que falla = 403.
//
// Compilar y correr desde la raiz del repo (Git Bash: MSYS_NO_PATHCONV=1):
//   csc /nologo /target:library /out:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll App_Code\*.cs
//   csc /nologo /out:AccesoGlpiSmoke.exe /r:adm.dll /r:System.dll /r:System.Web.dll ^
//       /r:System.Web.Extensions.dll tools\tests\AccesoGlpiSmoke.cs
//   AccesoGlpiSmoke.exe
using System;
using System.Collections;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Web;

sealed class RolesGlpiPrueba : IFuenteRolesAdmin
{
    public readonly Dictionary<string, string[]> Filas = new Dictionary<string, string[]>(StringComparer.OrdinalIgnoreCase);
    public IList<string> AccesosDe(string cuenta)
    {
        string[] f;
        return Filas.TryGetValue(cuenta.Trim(), out f) ? f : new string[0];
    }
}

sealed class AutorizacionGlpiPrueba : IFuenteAutorizacion
{
    public readonly HashSet<string> Globales = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    public readonly Dictionary<string, string[]> RolesGlpi = new Dictionary<string, string[]>(StringComparer.OrdinalIgnoreCase);
    public readonly HashSet<string> Activos = new HashSet<string> { "INICIATIVAS", "INCIDENTES", "GLPI" };
    public bool Falla;
    public AutorizacionCuenta De(string cuenta)
    {
        if (Falla) throw new InvalidOperationException("sin base");
        var a = AutorizacionCuenta.Nadie(true);
        a.EsAdmGlobal = Globales.Contains(cuenta);
        foreach (var m in Activos) a.ModulosActivos.Add(m);
        string[] roles;
        if (RolesGlpi.TryGetValue(cuenta, out roles))
            foreach (var r in roles)
                a.Roles.Add(new RolModuloVigente { Modulo = "GLPI", Rol = r, Nivel = r == "OPERADOR" ? 1 : (int?)null });
        return a;
    }
}

public static class AccesoGlpiSmoke
{
    const string Operador = @"SORIANA\operador1";
    const string SoloPermiso = @"SORIANA\permiso1";
    const string Adm = "SORIANA\\adm1";
    const string Mod = "SORIANA\\mod1";
    const string Mixto = "SORIANA\\mixto1";
    const string Viewer = "SORIANA\\viewer1";

    static int fallos;
    static string url;

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado);
        var o = Convert.ToString(obtenido);
        var ok = e == o;
        if (!ok) fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    public static int Main()
    {
        var roles = new RolesGlpiPrueba();
        roles.Filas[Adm] = new[] { "ADM" };
        roles.Filas[Mod] = new[] { "MOD" };
        roles.Filas[Mixto] = new[] { "ADM", "MOD" };
        roles.Filas[Viewer] = new[] { "VIEWER" };
        AccesoAdmin.FuenteRoles = roles;
        // Lo que sql/53 siembra de esas filas: ADM global solo de quien es todo ADM.
        var central = new AutorizacionGlpiPrueba();
        central.Globales.Add(Adm);
        central.RolesGlpi[Operador] = new[] { "OPERADOR" };
        central.RolesGlpi[SoloPermiso] = new[] { "OTRO_PERMISO" };
        AccesoModulo.Fuente = central;
        AccesoGlpi.LeerAjuste = delegate (string clave) { return clave == AccesoGlpi.ClaveUrl ? url : null; };

        int estado; string cuerpo;

        // ---- K apagado
        url = null;
        Check("K sin url: Configurado false", false, AccesoGlpi.Configurado());
        Check("K pagina ADM = 404", true, !Modulo("~/glpi/index.html", Adm, out estado, out cuerpo) && estado == 404);
        Check("K handler ADM = 404 JSON", true, !Modulo("~/handlers/glpi_proxy.ashx", Adm, out estado, out cuerpo) && estado == 404 && cuerpo.Contains("NoEncontrado"));
        Check("K pagina anonimo = 404", true, !Modulo("~/glpi/index.html", "", out estado, out cuerpo) && estado == 404);
        url = "   ";
        Check("K url en blanco = apagado", false, AccesoGlpi.Configurado());
        cuerpo = Handler(Adm, "GET", true, out estado);
        Check("K Exigir ADM apagado = 404", true, estado == 404 && cuerpo.Contains("NoEncontrado"));

        // ---- M modulo encendido
        url = "http://localhost:8090/apirest.php";
        foreach (var ruta in new[] { "~/glpi", "~/glpi/", "~/glpi/index.html", "~/glpi/app.js", "~/glpi/css/app.css", "~/handlers/glpi_proxy.ashx" })
        {
            Check("M " + ruta + " ADM pasa", true, Modulo(ruta, Adm, out estado, out cuerpo));
            Check("M " + ruta + " OPERADOR pasa", true, Modulo(ruta, Operador, out estado, out cuerpo));
            foreach (var quien in new[] { Mod, Mixto, Viewer, SoloPermiso, "" })
                Check("M " + ruta + " " + (quien.Length == 0 ? "anonimo" : quien) + " = 403", true,
                      !Modulo(ruta, quien, out estado, out cuerpo) && estado == 403);
        }
        Check("M sin usuario = 403", true, !Modulo("~/glpi/index.html", null, out estado, out cuerpo) && estado == 403);
        Check("M handler MOD = 403 JSON con mensaje GLPI", true,
              !Modulo("~/handlers/glpi_proxy.ashx", Mod, out estado, out cuerpo) && cuerpo.Contains("AccesoDenegado") && cuerpo.Contains("GLPI"));
        Check("M pagina MOD = 403 HTML", true,
              !Modulo("~/glpi/index.html", Mod, out estado, out cuerpo) && cuerpo.Contains("<!doctype html>"));
        foreach (var ruta in new[] { "~/GLPI/Index.html", "~/glpi./index.html", "~/glpi. ./x.js", "~/Handlers/GLPI_Proxy.ashx", "~/handlers./glpi_proxy.ashx" })
            Check("M variante " + ruta + " MOD = 403", true, !Modulo(ruta, Mod, out estado, out cuerpo) && estado == 403);
        foreach (var ruta in new[] { "~/glpix/index.html", "~/glpi.html", "~/handlers/glpi.ashx", "~/dashboard.html" })
            Check("M " + ruta + " no es del modulo (VIEWER pasa)", true, Modulo(ruta, Viewer, out estado, out cuerpo));
        Check("M Admin sigue igual: admin_iniciativas_gestion VIEWER = 403", true,
              !Modulo("~/handlers/admin_iniciativas_gestion.ashx", Viewer, out estado, out cuerpo) && estado == 403);
        Check("M Admin sigue igual: admin_iniciativas_gestion MOD pasa el modulo", true,
              Modulo("~/handlers/admin_iniciativas_gestion.ashx", Mod, out estado, out cuerpo));
        Check("M Admin sigue igual: prueba Teams MOD = 403", true,
              !Modulo("~/admin/prueba-aviso-teams.html", Mod, out estado, out cuerpo) && estado == 403);
        url = null;
        Check("M apagado no afecta Admin: admin.html VIEWER pasa", true, Modulo("~/admin/admin.html", Viewer, out estado, out cuerpo));
        url = "http://localhost:8090/apirest.php";

        // ---- H Exigir de handler
        cuerpo = Handler(Adm, "GET", true, out estado);
        Check("H ADM GET sigue", true, estado == 200 && cuerpo.Length == 0);
        cuerpo = Handler(Adm, "POST", true, out estado);
        Check("H ADM POST mismo origen sigue", true, estado == 200 && cuerpo.Length == 0);
        cuerpo = Handler(Adm, "POST", false, out estado);
        Check("H ADM POST de otra pagina = 403 OrigenNoPermitido", true, estado == 403 && cuerpo.Contains("OrigenNoPermitido"));
        cuerpo = Handler(Mod, "GET", true, out estado);
        Check("H MOD = 403 AccesoDenegado", true, estado == 403 && cuerpo.Contains("AccesoDenegado") && cuerpo.Contains("GLPI"));
        cuerpo = Handler(Operador, "POST", true, out estado);
        Check("H OPERADOR POST mismo origen sigue", true, estado == 200 && cuerpo.Length == 0);
        cuerpo = Handler(Operador, "POST", false, out estado);
        Check("H OPERADOR POST de otra pagina = 403 OrigenNoPermitido", true, estado == 403 && cuerpo.Contains("OrigenNoPermitido"));
        cuerpo = Handler(Viewer, "GET", true, out estado);
        Check("H VIEWER = 403 AccesoDenegado", true, estado == 403 && cuerpo.Contains("AccesoDenegado"));
        cuerpo = Handler("", "GET", true, out estado);
        Check("H anonimo = 403", 403, estado);

        // ---- C central
        central.Activos.Remove("GLPI");
        Check("C modulo GLPI inactivo: ADM global = 403", true, !Modulo("~/glpi/index.html", Adm, out estado, out cuerpo) && estado == 403);
        Check("C modulo GLPI inactivo: OPERADOR = 403", true, !Modulo("~/glpi/index.html", Operador, out estado, out cuerpo) && estado == 403);
        central.Activos.Add("GLPI");
        central.Falla = true;
        Check("C consulta central falla: ADM = 403", true, !Modulo("~/glpi/index.html", Adm, out estado, out cuerpo) && estado == 403);
        central.Falla = false;
        // Acceso de dbo.UsuariosAdmin ya no decide GLPI: sin el, el ADM global sigue entrando.
        AccesoAdmin.FuenteRoles = new FallaRoles();
        Check("C GLPI no depende de dbo.UsuariosAdmin: ADM global pasa", true, Modulo("~/glpi/index.html", Adm, out estado, out cuerpo));

        Console.WriteLine(fallos == 0 ? "OK" : fallos + " FALLOS");
        return fallos == 0 ? 0 : 1;
    }

    sealed class FallaRoles : IFuenteRolesAdmin
    {
        public IList<string> AccesosDe(string cuenta) { throw new InvalidOperationException("sin base"); }
    }

    // null = sin usuario; "" = anonimo.
    static HttpContext Contexto(string cuenta, StringWriter salida)
    {
        var ctx = new HttpContext(new HttpRequest("x", "http://localhost/glpi/x", ""), new HttpResponse(salida));
        if (cuenta != null)
            ctx.User = new GenericPrincipal(new GenericIdentity(cuenta, cuenta.Length == 0 ? "" : "Negotiate"), new string[0]);
        HttpContext.Current = ctx;
        return ctx;
    }

    static bool Modulo(string ruta, string cuenta, out int estado, out string cuerpo)
    {
        var sw = new StringWriter();
        var ctx = Contexto(cuenta, sw);
        var r = AdminAccesoModulo.Revisar(ctx, ruta);
        estado = ctx.Response.StatusCode;
        cuerpo = sw.ToString();
        HttpContext.Current = null;
        return r;
    }

    static string Handler(string cuenta, string metodo, bool mismoOrigen, out int estado)
    {
        var sw = new StringWriter();
        var ctx = Contexto(cuenta, sw);
        var req = ctx.Request;
        typeof(HttpRequest).GetField("_httpMethod", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(req, metodo);
        Cabecera(req, "Sec-Fetch-Site", mismoOrigen ? "same-origin" : "cross-site");
        AccesoGlpi.Exigir(ctx);
        estado = ctx.Response.StatusCode;
        HttpContext.Current = null;
        return sw.ToString();
    }

    static void Cabecera(HttpRequest req, string nombre, string valor)
    {
        var h = req.Headers;
        var t = typeof(NameObjectCollectionBase);
        var f = BindingFlags.NonPublic | BindingFlags.Instance;
        var ro = t.GetProperty("IsReadOnly", f);
        ro.SetValue(h, false, null);
        t.GetMethod("BaseSet", f, null, new[] { typeof(string), typeof(object) }, null)
         .Invoke(h, new object[] { nombre, new ArrayList { valor } });
        ro.SetValue(h, true, null);
    }
}
