// tools/tests/DiagnosticoTiemposSmoke.cs - instrumentacion temporal de
// Experiencia (App_Code/DiagnosticoTiempos.cs; DIAGNOSTICO_RENDIMIENTO.md,
// fase 1). Sin base de datos: no ejecuta Construir ni TIaTI, prueba la clase
// y revisa el cableado de los handlers como texto.
//
// Casos:
//   G  encendido solo con la llave de Web.config Y ?diag=1;
//   A  apagado: ningun encabezado, ningun tramo, mismo cuerpo;
//   E  encendido: mismo cuerpo byte a byte, Server-Timing con los tramos,
//      bytes del cuerpo, total al final, formato invariante;
//   F  una falla del diagnostico no rompe nada;
//   W  cableado: los handlers serializan y ponen el encabezado por la clase,
//      Construir(int) / TIaTI(int) siguen apagados, la clase no consulta SQL
//      y las firmas que las pruebas buscan por reflexion no cambian.
//
// Compilar y correr desde la raiz del repo (PowerShell):
//   $csc = "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
//   & $csc /nologo /out:<scratch>\DiagSmoke.exe /r:System.dll /r:System.Core.dll `
//       /r:System.Data.dll /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll `
//       App_Code\*.cs tools\tests\DiagnosticoTiemposSmoke.cs
//   <scratch>\DiagSmoke.exe       # desde la raiz; PASS/FAIL por caso, sale 0 si todo paso
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Text;
using System.Threading;
using System.Web;
using System.Web.Script.Serialization;

public static class DiagnosticoTiemposSmoke
{
    static int fallos;

    static void Check(string caso, object esperado, object obtenido)
    {
        var ok = Equals(esperado, obtenido);
        if (!ok) fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + esperado + "  obtenido=" + obtenido));
    }

    static object Payload()
    {
        var c = new Dictionary<string, object>();
        c["categoria"] = "/Red/LAN/Ñandú \"x\"";
        c["vol_slot"] = new Dictionary<string, object> { { "0", 10 }, { "1", 8 } };
        c["pct"] = 0.125;
        c["nulo"] = null;
        var p = new Dictionary<string, object>();
        p["categorias"] = new List<object> { c, c };
        p["fecha_gen"] = "30/11/2026";
        return p;
    }

    static JavaScriptSerializer Serializador()
    {
        var s = new JavaScriptSerializer();
        s.MaxJsonLength = int.MaxValue;
        return s;
    }

    public static int Main()
    {
        // Coma decimal a proposito: dur= tiene que salir con punto.
        Thread.CurrentThread.CurrentCulture = new CultureInfo("es-MX");

        // ---- G) compuerta ----
        Check("G1 sin llave ni parametro: apagado", false, DiagnosticoTiempos.DesdeValores(null, null).Activo);
        Check("G2 solo ?diag=1: apagado", false, DiagnosticoTiempos.DesdeValores(null, "1").Activo);
        Check("G3 solo la llave: apagado", false, DiagnosticoTiempos.DesdeValores("1", null).Activo);
        Check("G4 llave 0 y ?diag=1: apagado", false, DiagnosticoTiempos.DesdeValores("0", "1").Activo);
        Check("G5 llave 1 y ?diag=1: encendido", true, DiagnosticoTiempos.DesdeValores("1", "1").Activo);
        Check("G6 llave true y ?diag=true: encendido", true, DiagnosticoTiempos.DesdeValores(" true ", "TRUE").Activo);
        Check("G7 apagado es la instancia compartida", true,
            ReferenceEquals(DiagnosticoTiempos.Apagado, DiagnosticoTiempos.DesdeValores("1", "0")));
        // Este exe no tiene .config: sin la llave, ?diag=1 no enciende nada.
        var req = new HttpRequest("", "http://localhost/handlers/experiencia.ashx", "diag=1&anio=2026");
        Check("G8 peticion con ?diag=1 sin la llave en config: apagado", false,
            DiagnosticoTiempos.Desde(req, ExperienciaQueries.LLAVE_DIAGNOSTICO).Activo);
        Check("G9 sin peticion: apagado", false, DiagnosticoTiempos.Desde((HttpRequest)null, "x").Activo);

        // ---- A) apagado ----
        var off = DiagnosticoTiempos.Apagado;
        using (var t = off.Medir("vol_slot_exec")) t.Filas(5);
        off.Agregar("x", 3);
        Check("A1 apagado: sin valor de encabezado", null, off.ValorEncabezado());
        var llamadas = 0;
        off.Poner(delegate(string n, string v) { llamadas++; });
        Check("A2 apagado: Poner no escribe ningun encabezado", 0, llamadas);
        var cuerpoBase = Serializador().Serialize(Payload());
        Check("A3 apagado: Serializar = Serialize", cuerpoBase, off.Serializar(Serializador(), Payload()));

        // ---- E) encendido ----
        var on = DiagnosticoTiempos.DesdeValores("1", "1");
        using (var t = on.Medir("vol_slot_exec")) { }
        using (var t = on.Medir("vol_slot_read")) t.Filas(4210);
        var tramo = on.Medir("ini");
        tramo.Filas(12);
        tramo.Dispose();
        tramo.Dispose();
        on.Agregar("nombre raro;x=\"y\"", 1.25);
        var cuerpo = on.Serializar(Serializador(), Payload());
        Check("E1 encendido: el cuerpo es el mismo byte a byte", cuerpoBase, cuerpo);
        string nombre = null, valor = null;
        on.Poner(delegate(string n, string v) { nombre = n; valor = v; });
        Check("E2 encabezado Server-Timing", "Server-Timing", nombre);
        var partes = (valor ?? "").Split(new[] { ", " }, StringSplitOptions.None);
        var nombres = new List<string>();
        foreach (var p in partes) nombres.Add(p.Split(';')[0]);
        Check("E3 tramos en orden, total al final, nombre limpio",
            "vol_slot_exec|vol_slot_read|ini|nombre_raro_x__y_|serializar|total", string.Join("|", nombres.ToArray()));
        Check("E4 filas en desc", true, partes.Length > 1 && partes[1].EndsWith(";desc=\"filas=4210\""));
        Check("E5 Dispose dos veces cuenta una", 1, nombres.FindAll(delegate(string n) { return n == "ini"; }).Count);
        Check("E6 bytes UTF-8 del cuerpo en serializar", true,
            (valor ?? "").Contains("serializar;dur=") && (valor ?? "").Contains("bytes=" + Encoding.UTF8.GetByteCount(cuerpo) + "\""));
        Check("E7 dur con punto decimal aunque la cultura use coma", "nombre_raro_x__y_;dur=1.3", partes.Length > 3 ? partes[3] : null);
        Check("E8 sin datos del payload en el encabezado", false, (valor ?? "").Contains("Red") || (valor ?? "").Contains("LAN"));

        // ---- F) fallas ----
        var f = DiagnosticoTiempos.DesdeValores("1", "1");
        var lanzo = false;
        try { f.Poner(delegate(string n, string v) { throw new HttpException("headers already sent"); }); }
        catch (Exception) { lanzo = true; }
        Check("F1 si el encabezado ya no se puede poner, no truena", false, lanzo);
        lanzo = false;
        try { f.Poner((HttpResponse)null); f.Poner((Action<string, string>)null); }
        catch (Exception) { lanzo = true; }
        Check("F2 sin respuesta: no truena", false, lanzo);
        var relanzo = false;
        try { f.Serializar(Serializador(), new Ciclo()); }
        catch (InvalidOperationException) { relanzo = true; }
        catch (Exception) { relanzo = true; }
        var relanzoSin = false;
        try { Serializador().Serialize(new Ciclo()); }
        catch (Exception) { relanzoSin = true; }
        Check("F3 la falla de Serialize sale igual que sin diagnostico", relanzoSin, relanzo);

        // ---- W) cableado ----
        var raiz = Directory.GetCurrentDirectory();
        Func<string, string> leer = delegate(string r) { return File.ReadAllText(Path.Combine(raiz, r)); };
        var exp = leer("handlers/experiencia.ashx");
        var iSer = exp.IndexOf("diag.Serializar(serializador, salida)", StringComparison.Ordinal);
        var iPon = exp.IndexOf("diag.Poner(context.Response)", StringComparison.Ordinal);
        var iWri = exp.IndexOf("CompresionRespuesta.EscribirJson(context, cuerpo)", StringComparison.Ordinal);
        Check("W1 experiencia.ashx: serializa por la clase y pone el encabezado antes de escribir", true,
            iSer > 0 && iPon > iSer && iWri > iPon);
        Check("W2 experiencia.ashx: la compuerta es la llave + ?diag", true,
            exp.Contains("DiagnosticoTiempos.Desde(context.Request, ExperienciaQueries.LLAVE_DIAGNOSTICO)"));
        var ti = leer("handlers/experiencia_ti.ashx");
        Check("W3 experiencia_ti.ashx: mide TIaTI y pone el encabezado tras Responder", true,
            ti.Contains("ExperienciaQueries.TIaTI(anio, diag)") &&
            ti.IndexOf("diag.Poner(context.Response)", StringComparison.Ordinal) > ti.IndexOf("DashboardHandler.Responder", StringComparison.Ordinal));
        var q = leer("App_Code/ExperienciaQueries.cs");
        Check("W4 Construir(int) sigue apagado (Efectividad, pruebas)", true,
            q.Contains("return Construir(anio, DiagnosticoTiempos.Apagado);"));
        Check("W5 TIaTI(int) sigue apagado", true,
            leer("App_Code/ExperienciaTIaTI.cs").Contains("return TIaTI(anio, DiagnosticoTiempos.Apagado);"));
        var clase = leer("App_Code/DiagnosticoTiempos.cs");
        Check("W6 la clase no consulta SQL", false, clase.Contains("SqlCommand") || clase.Contains("SqlConnection"));
        Check("W7 el diagnostico es opt-in en la llave de Web.config", "Diagnostico.Experiencia", ExperienciaQueries.LLAVE_DIAGNOSTICO);

        var T = typeof(ExperienciaQueries);
        Func<string, int> parametros = delegate(string n)
        {
            var m = T.GetMethod(n, BindingFlags.NonPublic | BindingFlags.Static);
            return m == null ? -1 : m.GetParameters().Length;
        };
        // GetMethod por nombre truena con AmbiguousMatchException si hay sobrecarga.
        var firmas = "";
        try { firmas = parametros("LeerVolumen") + "|" + parametros("LeerIniciativas") + "|" + parametros("LeerTIaTI"); }
        catch (AmbiguousMatchException) { firmas = "ambigua"; }
        Check("W8 firmas que las pruebas buscan por reflexion: sin sobrecargas", "5|2|3", firmas);

        Console.WriteLine(fallos == 0 ? "\nTODO OK" : "\n" + fallos + " FALLO(S)");
        return fallos == 0 ? 0 : 1;
    }

    // Un objeto que JavaScriptSerializer no puede serializar (referencia circular).
    sealed class Ciclo
    {
        public Ciclo Yo { get { return this; } }
    }
}
