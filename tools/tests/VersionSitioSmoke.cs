// Prueba de humo SIN IIS de App_Code/VersionSitio.cs y del handler
// handlers/admin_version.ashx (fuente).
//
//   V  version.json valido: las tres llaves, nada mas (una llave extra del
//      archivo no sale al navegador).
//   N  "no identificada" ENTERA si falta el archivo, esta vacio, no es JSON,
//      pesa de mas o algun campo no tiene la forma (semver, 12 hex en
//      minusculas, fecha UTC aaaa-mm-ddThh:mm:ssZ): nunca un dato suelto.
//   H  el handler exige ADM / MOD antes de leer y no escribe nada.
//
// Compilar y correr desde la raiz del repo (como AvisoTeamsSmoke):
//   csc /out:VersionSitioSmoke.exe /r:adm.dll /r:System.dll /r:System.Core.dll ^
//       /r:System.Web.Extensions.dll tools\tests\VersionSitioSmoke.cs
//   VersionSitioSmoke.exe
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

static class VersionSitioSmoke
{
    static int fallos, pasados;

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado);
        var o = Convert.ToString(obtenido);
        var ok = e == o;
        if (ok) pasados++; else fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    static string Plano(Dictionary<string, object> d)
    {
        var l = new List<string>();
        foreach (var k in new[] { "identificada", "version", "commit", "fecha_compilacion" })
        {
            object v;
            if (d.TryGetValue(k, out v)) l.Add(k + "=" + v);
        }
        return string.Join(";", l.ToArray()) + "|" + d.Count;
    }

    const string Bueno = "{\"version\":\"1.0.0\",\"commit\":\"4c29a29abcde\",\"commit_completo\":\"4c29a29abcde0000000000000000000000000000\",\"fecha_compilacion\":\"2026-11-30T16:20:05Z\"}";
    const string No = "identificada=False|1";

    static string Con(string llave, string valor)
    {
        var d = new System.Web.Script.Serialization.JavaScriptSerializer().Deserialize<Dictionary<string, object>>(Bueno);
        if (valor == null) d.Remove(llave); else d[llave] = valor;
        return new System.Web.Script.Serialization.JavaScriptSerializer().Serialize(d);
    }

    static int Main()
    {
        Check("V valido: tres llaves y identificada", "identificada=True;version=1.0.0;commit=4c29a29abcde;fecha_compilacion=2026-11-30T16:20:05Z|4",
              Plano(VersionSitio.Interpretar(Bueno)));
        Check("V llave extra del archivo no sale", false, VersionSitio.Interpretar(Con("servidor", "VM-01")).ContainsKey("servidor"));
        Check("V commit_completo no sale (basta el corto)", false, VersionSitio.Interpretar(Bueno).ContainsKey("commit_completo"));

        var malos = new Dictionary<string, string>
        {
            { "null", null }, { "vacio", "" }, { "no JSON", "1.0.0 4c29a29" }, { "arreglo", "[1,2]" },
            { "sin version", Con("version", null) }, { "version no semver", Con("version", "1.0") },
            { "version con texto", Con("version", "1.0.0-dirty") }, { "version inventada vacia", Con("version", "") },
            { "sin commit", Con("commit", null) }, { "commit corto", Con("commit", "4c29a29") },
            { "commit con mayusculas", Con("commit", "4C29A29ABCDE") }, { "commit -dirty", Con("commit", "4c29a29abcde-dirty") },
            { "sin fecha", Con("fecha_compilacion", null) }, { "fecha local sin Z", Con("fecha_compilacion", "2026-11-30T16:20:05") },
            { "fecha imposible", Con("fecha_compilacion", "2026-13-40T99:20:05Z") },
        };
        foreach (var m in malos) Check("N " + m.Key + ": no identificada", No, Plano(VersionSitio.Interpretar(m.Value)));

        var dir = Path.Combine(Path.GetTempPath(), "VersionSitioSmoke-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(dir);
        try
        {
            Check("N sin version.json: no identificada", No, Plano(VersionSitio.Leer(dir)));
            Check("N raiz null: no identificada", No, Plano(VersionSitio.Leer(null)));
            Check("N raiz que no existe: no identificada", No, Plano(VersionSitio.Leer(Path.Combine(dir, "no-existe"))));
            File.WriteAllText(Path.Combine(dir, "version.json"), Bueno, new UTF8Encoding(false));
            Check("V Leer del disco", "identificada=True;version=1.0.0;commit=4c29a29abcde;fecha_compilacion=2026-11-30T16:20:05Z|4",
                  Plano(VersionSitio.Leer(dir)));
            File.WriteAllText(Path.Combine(dir, "version.json"), Bueno + new string(' ', VersionSitio.MaxBytes), new UTF8Encoding(false));
            Check("N archivo de mas de MaxBytes: no identificada", No, Plano(VersionSitio.Leer(dir)));
        }
        finally { Directory.Delete(dir, true); }

        var h = File.ReadAllText(Path.Combine("handlers", "admin_version.ashx"));
        Check("H exige ADM / MOD antes de leer", true,
              h.IndexOf("AccesoAdmin.Exigir(context)") >= 0 && h.IndexOf("AccesoAdmin.Exigir(context)") < h.IndexOf("VersionSitio.Leer("));
        Check("H solo lee (sin escritura de archivos)", false, h.Contains("File.Write") || h.Contains("StreamWriter"));
        Check("H responde solo GET", true, h.Contains("\"GET\""));

        Console.WriteLine();
        Console.WriteLine(pasados + " pasaron, " + fallos + " fallaron");
        return fallos == 0 ? 0 : 1;
    }
}
