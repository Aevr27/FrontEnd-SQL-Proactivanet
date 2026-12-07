// Tapa contraseñas y secretos escritos en claro en texto libre ANTES de que
// el texto salga del servidor. Es la regla de Motor.ocultarClaves
// (analisis/motor.js) llevada a .NET: aquella corre en el navegador y el JSON
// ya llevaria el valor original (visible en Network / DevTools).
//
// LA AUTORIDAD ES motor.js. Esta copia debe dar EXACTAMENTE lo mismo:
// tools/tests/OcultarClavesParidadSmoke.cs compara las dos sobre los casos de
// MotorOcultarClavesSmoke.js y miles de textos generados. Si cambia la regla
// de motor.js, se cambia aqui y se vuelve a correr esa prueba.
//
// Diferencias de motor de expresiones que la copia corrige a mano:
//   - \s y \S de JavaScript no son los de .NET (.NET incluye U+0085 y no
//     U+FEFF): se escribe el conjunto de JavaScript explicito (EspacioJs).
//   - Precaucion, no diferencia demostrada: con IgnoreCase .NET compara las
//     clases con sus propias tablas de mayusculas, que no son las de
//     JavaScript sin /u. Las clases ya traen las dos formas, asi que van sin
//     IgnoreCase ((?-i:...)); solo las palabras de la etiqueta lo usan.
//
// Falla cerrado: un texto que no se puede revisar (tiempo agotado) NO se
// devuelve; Proteger lo deja en null y avisa.

using System;
using System.Collections.Generic;
using System.Text.RegularExpressions;

public static class OcultarClaves
{
    // Escapes \u y no los caracteres: el archivo podria leerse con otra
    // codificacion y la clase cambiaria sin error. Son A-Za-z y
    // Á É Í Ó Ú Ü Ñ á é í ó ú ü ñ, como en motor.js.
    private const string Letra = "A-Za-z\u00C1\u00C9\u00CD\u00D3\u00DA\u00DC\u00D1\u00E1\u00E9\u00ED\u00F3\u00FA\u00FC\u00F1";
    // WhiteSpace + LineTerminator de ECMAScript (sin U+180E desde ES2016).
    private const string EspacioJs = "\\t\\n\\v\\f\\r \\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000\\uFEFF";

    // Un texto de varios MB con espacios largos tarda; mas que esto se trata
    // como "no se pudo revisar".
    private static readonly TimeSpan Tope = TimeSpan.FromSeconds(2);

    private static readonly Regex Etiqueta = new Regex(
        "(^|(?-i:[^" + Letra + "]))" +
        "(contrase(?:\u00F1|n)as?(?: temporal| nueva)?|claves?(?: temporal)?|passwords?|passwd|pwd|secretos?|secrets?)" +
        "(?!(?-i:[" + Letra + "]))" +
        "((?-i:[" + EspacioJs + "])*[:=]?(?-i:[" + EspacioJs + "])*)" +
        "(?!contrase|clave|password|secret)" +
        "((?-i:[^" + EspacioJs + "])+)",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, Tope);

    private static readonly Regex Separador = new Regex("[:=]", RegexOptions.CultureInvariant, Tope);
    private static readonly Regex Digito = new Regex("[0-9]", RegexOptions.CultureInvariant, Tope);
    private static readonly Regex NoPalabra = new Regex("[^" + Letra + ".,;]", RegexOptions.CultureInvariant, Tope);

    // Lanza RegexMatchTimeoutException si no termina a tiempo.
    public static string Texto(string texto)
    {
        if (string.IsNullOrEmpty(texto)) return texto;
        return Etiqueta.Replace(texto, delegate (Match m)
        {
            string antes = m.Groups[1].Value, etiqueta = m.Groups[2].Value, separador = m.Groups[3].Value, valor = m.Groups[4].Value;
            var pareceClave = Separador.IsMatch(separador) || Digito.IsMatch(valor) || NoPalabra.IsMatch(valor);
            return pareceClave ? antes + etiqueta + separador + "****" : m.Value;
        });
    }

    // Tapa todo valor de texto de la fila. Lo que no se pudo revisar queda en
    // null y su nombre sale en la lista (vacia = todo se reviso).
    public static List<string> Proteger(IDictionary<string, object> fila)
    {
        var sinRevisar = new List<string>();
        foreach (var clave in new List<string>(fila.Keys))
        {
            var texto = fila[clave] as string;
            if (texto == null) continue;
            try { fila[clave] = Texto(texto); }
            catch (RegexMatchTimeoutException)
            {
                fila[clave] = null;
                sinRevisar.Add(clave);
            }
        }
        return sinRevisar;
    }
}
