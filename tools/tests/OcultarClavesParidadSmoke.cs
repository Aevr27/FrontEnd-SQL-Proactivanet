// Paridad de App_Code/OcultarClaves.cs con Motor.ocultarClaves (analisis/motor.js,
// la autoridad): cada caso que genera OcultarClavesParidad.js debe salir
// IDENTICO. Ademas, falla cerrado: un texto que no se alcanza a revisar sale
// en null, nunca tal cual.
//
// Correr con cwd = raiz del repo (C# 5):
//   node tools\tests\OcultarClavesParidad.js %TEMP%\paridad.json
//   csc /nologo /out:OcultarClavesParidadSmoke.exe /r:System.Web.Extensions.dll tools\tests\OcultarClavesParidadSmoke.cs App_Code\OcultarClaves.cs
//   OcultarClavesParidadSmoke.exe %TEMP%\paridad.json
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;

public static class OcultarClavesParidadSmoke
{
    static int fallos = 0, pasados = 0;

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado); var o = Convert.ToString(obtenido);
        var ok = e == o; if (ok) pasados++; else fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    static string Visible(string s)
    {
        var b = new StringBuilder();
        foreach (var ch in s) b.Append(ch < 32 || ch > 126 ? "\\u" + ((int)ch).ToString("X4") : ch.ToString());
        return b.ToString();
    }

    public static int Main(string[] args)
    {
        if (args.Length != 1) { Console.WriteLine("uso: OcultarClavesParidadSmoke.exe <paridad.json>"); return 2; }
        var json = File.ReadAllText(args[0], Encoding.UTF8);
        var pares = (object[])new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(json);

        var distintos = 0;
        foreach (object[] par in pares)
        {
            var entrada = (string)par[0]; var esperado = (string)par[1];
            var obtenido = OcultarClaves.Texto(entrada);
            if (obtenido == esperado) continue;
            if (++distintos <= 10)
                Console.WriteLine("DIFF  entrada=" + Visible(entrada) + "\n      motor.js=" + Visible(esperado) + "\n      .NET    =" + Visible(obtenido));
        }
        Check("paridad con motor.js en " + pares.Length + " casos", 0, distintos);

        Check("null queda null", "True", OcultarClaves.Texto(null) == null);
        Check("vacio queda vacio", "", OcultarClaves.Texto(""));

        var fila = new Dictionary<string, object>
        {
            { "Descripcion", "Acceso: contraseña: Abc123!" },
            { "TiendaNumero", 123 },
            { "Observaciones", null },
            // "clave" y 100 000 espacios: la expresion retrocede de forma
            // cuadratica y no termina en el tope de 2 s.
            { "Solucion", "clave" + new string(' ', 100000) },
        };
        var sinRevisar = OcultarClaves.Proteger(fila);
        Check("Proteger tapa el texto", "Acceso: contraseña: ****", fila["Descripcion"]);
        Check("Proteger no toca lo que no es texto", "123", fila["TiendaNumero"]);
        Check("Proteger deja null el null", "True", fila["Observaciones"] == null);
        Check("tiempo agotado: el campo sale en null (falla cerrado)", "True", fila["Solucion"] == null);
        Check("tiempo agotado: lo reporta", "Solucion", string.Join(",", sinRevisar));

        Console.WriteLine(fallos == 0 ? "OK " + pasados : fallos + " FALLOS (" + pasados + " PASS)");
        return fallos == 0 ? 0 : 1;
    }
}
