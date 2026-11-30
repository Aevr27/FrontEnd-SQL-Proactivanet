// Version del sitio desplegado, para la cabecera de admin/admin.html
// (handlers/admin_version.ashx).
//
// UNICA FUENTE: version.json en la raiz del sitio. Lo GENERA
// tools/Empaquetar-Sitio.ps1 dentro del ZIP a partir del commit empaquetado
// (VERSION de ese commit, su hash y la hora del empaquetado); no se versiona
// ni se escribe a mano. Un sitio copiado del arbol de trabajo no lo tiene y
// sale "no identificada": nunca se presenta como un commit limpio algo que
// no salio de uno.
//
// Si falta el archivo o un campo no tiene la forma esperada, la respuesta es
// "no identificada" entera: no se muestra un dato suelto ni se inventa.
// requestFiltering bloquea .json por HTTP (Web.config), por eso se lee en el
// servidor y no desde el navegador.
//
// Pruebas: tools/tests/VersionSitioSmoke.cs.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

public static class VersionSitio
{
    public const string Archivo = "version.json";
    // Un version.json real pesa ~200 bytes; mas que esto no es nuestro.
    public const int MaxBytes = 4096;

    private static readonly Regex Semver = new Regex(@"^\d{1,4}\.\d{1,4}\.\d{1,4}$", RegexOptions.CultureInvariant);
    private static readonly Regex Commit = new Regex(@"^[0-9a-f]{12}$", RegexOptions.CultureInvariant);
    private const string FormatoFecha = "yyyy-MM-dd'T'HH:mm:ss'Z'";

    // Lee version.json de la raiz fisica del sitio. Nunca lanza.
    public static Dictionary<string, object> Leer(string raizSitio)
    {
        try
        {
            var ruta = Path.Combine(raizSitio ?? string.Empty, Archivo);
            var info = new FileInfo(ruta);
            if (!info.Exists || info.Length > MaxBytes) return NoIdentificada();
            return Interpretar(File.ReadAllText(ruta, Encoding.UTF8));
        }
        catch (Exception) { return NoIdentificada(); }
    }

    // Solo las tres llaves validadas salen al navegador; cualquier otra que
    // traiga el archivo se ignora.
    public static Dictionary<string, object> Interpretar(string json)
    {
        try
        {
            if (string.IsNullOrWhiteSpace(json)) return NoIdentificada();
            var d = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(json);
            if (d == null) return NoIdentificada();
            var version = Texto(d, "version");
            var commit = Texto(d, "commit");
            var fecha = Texto(d, "fecha_compilacion");
            DateTime f;
            if (version == null || !Semver.IsMatch(version) || commit == null || !Commit.IsMatch(commit) || fecha == null ||
                !DateTime.TryParseExact(fecha, FormatoFecha, CultureInfo.InvariantCulture, DateTimeStyles.None, out f))
                return NoIdentificada();
            return new Dictionary<string, object>
            {
                { "identificada", true }, { "version", version }, { "commit", commit }, { "fecha_compilacion", fecha },
            };
        }
        catch (Exception) { return NoIdentificada(); }
    }

    public static Dictionary<string, object> NoIdentificada()
    {
        return new Dictionary<string, object> { { "identificada", false } };
    }

    private static string Texto(Dictionary<string, object> d, string llave)
    {
        object v;
        return d.TryGetValue(llave, out v) ? v as string : null;
    }
}
