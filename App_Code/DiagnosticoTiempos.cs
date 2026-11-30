// Tiempos de diagnostico de una peticion, en el encabezado estandar
// Server-Timing (DevTools > Network > Timing, y PerformanceResourceTiming
// .serverTiming en el navegador). Instrumentacion TEMPORAL de
// experiencia/docs/DIAGNOSTICO_RENDIMIENTO.md (fase 1).
//
// APAGADO POR OMISION. Solo se enciende con las DOS cosas a la vez:
//   1. Web.config: <add key="Diagnostico.Experiencia" value="1" /> en
//      appSettings (sin la llave, apagado);
//   2. la peticion trae ?diag=1.
// Apagado, Desde() devuelve la instancia compartida Apagado: no crea ningun
// Stopwatch, Medir() devuelve un tramo que no hace nada y Poner() no escribe
// encabezado. El cuerpo de la respuesta es el mismo encendido o apagado.
//
// QUE SALE Y QUE NO
// -----------------
// Solo nombres de tramo fijos del codigo, milisegundos, numero de filas y
// bytes. Nunca folios, nombres, categorias, texto SQL ni la cadena de
// conexion. Los nombres se limpian a [A-Za-z0-9_-] por si alguien pasa otro.
//
// UN DIAGNOSTICO NO PUEDE TUMBAR LA PETICION
// ------------------------------------------
// Todo lo que hace esta clase va en try/catch y se traga su propia falla.
// Lo unico que no se traga es la excepcion del trabajo medido (Serializar
// relanza la de Serialize), que es la misma que habria sin diagnostico.
//
// No lanza consultas propias: mide las que ya hace quien la usa. No es
// segura entre hilos; cada peticion crea la suya.

using System;
using System.Collections.Generic;
using System.Configuration;
using System.Diagnostics;
using System.Globalization;
using System.Text;
using System.Web;
using System.Web.Script.Serialization;

public sealed class DiagnosticoTiempos
{
    public const string ParametroQuery = "diag";
    public const string NombreEncabezado = "Server-Timing";

    public static readonly DiagnosticoTiempos Apagado = new DiagnosticoTiempos(false);

    private readonly bool _activo;
    private readonly List<string> _entradas;
    private readonly Stopwatch _total;

    private DiagnosticoTiempos(bool activo)
    {
        _activo = activo;
        if (activo)
        {
            _entradas = new List<string>();
            _total = Stopwatch.StartNew();
        }
    }

    public bool Activo { get { return _activo; } }

    // La llave de Web.config y ?diag=1 de la peticion. Cualquier falla al
    // leerlas (sin contexto, config ilegible) es "apagado".
    public static DiagnosticoTiempos Desde(HttpRequest request, string llaveConfig)
    {
        try
        {
            if (request == null) return Apagado;
            return DesdeValores(ConfigurationManager.AppSettings[llaveConfig], request.QueryString[ParametroQuery]);
        }
        catch (Exception)
        {
            return Apagado;
        }
    }

    public static DiagnosticoTiempos DesdeValores(string valorConfig, string valorParametro)
    {
        return EsSi(valorConfig) && EsSi(valorParametro) ? new DiagnosticoTiempos(true) : Apagado;
    }

    private static bool EsSi(string valor)
    {
        var v = (valor ?? "").Trim();
        return v == "1" || string.Equals(v, "true", StringComparison.OrdinalIgnoreCase);
    }

    // using (var t = diag.Medir("vol_slot_read")) { ...; t.Filas(n); }
    public Tramo Medir(string nombre)
    {
        if (!_activo) return Tramo.Nada;
        try { return new Tramo(this, nombre); }
        catch (Exception) { return Tramo.Nada; }
    }

    // filas / bytes < 0 = no se reportan.
    public void Agregar(string nombre, double ms, long filas, long bytes)
    {
        if (!_activo) return;
        try { _entradas.Add(Formatear(nombre, ms, filas, bytes)); }
        catch (Exception) { }
    }

    public void Agregar(string nombre, double ms)
    {
        Agregar(nombre, ms, -1, -1);
    }

    // Serializa igual que siempre; encendido, ademas mide el tiempo y los
    // bytes UTF-8 del cuerpo. La excepcion de Serialize sale tal cual.
    public string Serializar(JavaScriptSerializer serializador, object salida)
    {
        if (!_activo) return serializador.Serialize(salida);

        var sw = Stopwatch.StartNew();
        var cuerpo = serializador.Serialize(salida);
        sw.Stop();

        long bytes = -1;
        try { bytes = Encoding.UTF8.GetByteCount(cuerpo); }
        catch (Exception) { }
        Agregar("serializar", sw.Elapsed.TotalMilliseconds, -1, bytes);
        return cuerpo;
    }

    // El valor del encabezado, con "total" (desde que se creo) al final.
    // null si esta apagado.
    public string ValorEncabezado()
    {
        if (!_activo) return null;
        try
        {
            var partes = new List<string>(_entradas);
            partes.Add(Formatear("total", _total.Elapsed.TotalMilliseconds, -1, -1));
            return string.Join(", ", partes.ToArray());
        }
        catch (Exception)
        {
            return null;
        }
    }

    // Va con la respuesta en buffer (la de estos handlers): el encabezado
    // entra aunque el cuerpo ya se haya escrito, mientras no se haya
    // enviado. Si ya no se puede (HttpException), se pierde el diagnostico,
    // no la respuesta.
    public void Poner(HttpResponse response)
    {
        if (!_activo || response == null) return;
        Poner(delegate(string nombre, string valor) { response.AppendHeader(nombre, valor); });
    }

    public void Poner(Action<string, string> ponerEncabezado)
    {
        if (!_activo || ponerEncabezado == null) return;
        try
        {
            var valor = ValorEncabezado();
            if (!string.IsNullOrEmpty(valor)) ponerEncabezado(NombreEncabezado, valor);
        }
        catch (Exception) { }
    }

    // nombre;dur=12.3;desc="filas=10 bytes=200". Server-Timing pide un token
    // como nombre; desc entre comillas solo lleva numeros y "=".
    internal static string Formatear(string nombre, double ms, long filas, long bytes)
    {
        var sb = new StringBuilder();
        sb.Append(Token(nombre));
        sb.Append(";dur=").Append(Math.Max(0, ms).ToString("0.0", CultureInfo.InvariantCulture));
        if (filas >= 0 || bytes >= 0)
        {
            sb.Append(";desc=\"");
            var primero = true;
            if (filas >= 0)
            {
                sb.Append("filas=").Append(filas.ToString(CultureInfo.InvariantCulture));
                primero = false;
            }
            if (bytes >= 0)
            {
                if (!primero) sb.Append(' ');
                sb.Append("bytes=").Append(bytes.ToString(CultureInfo.InvariantCulture));
            }
            sb.Append('"');
        }
        return sb.ToString();
    }

    private static string Token(string nombre)
    {
        if (string.IsNullOrEmpty(nombre)) return "tramo";
        var sb = new StringBuilder(nombre.Length);
        foreach (var c in nombre)
        {
            var ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
            sb.Append(ok ? c : '_');
        }
        return sb.ToString();
    }

    // Un tramo medido. Dispose lo cierra una sola vez; Filas() se puede
    // llamar antes de cerrarlo. Tramo.Nada es el de "apagado": no hace nada.
    public sealed class Tramo : IDisposable
    {
        internal static readonly Tramo Nada = new Tramo(null, null);

        private readonly DiagnosticoTiempos _dueno;
        private readonly string _nombre;
        private readonly Stopwatch _sw;
        private long _filas = -1;
        private bool _cerrado;

        internal Tramo(DiagnosticoTiempos dueno, string nombre)
        {
            _dueno = dueno;
            _nombre = nombre;
            if (dueno != null) _sw = Stopwatch.StartNew();
        }

        public void Filas(long filas)
        {
            if (_dueno != null) _filas = filas;
        }

        public void Dispose()
        {
            if (_dueno == null || _cerrado) return;
            _cerrado = true;
            try
            {
                _sw.Stop();
                _dueno.Agregar(_nombre, _sw.Elapsed.TotalMilliseconds, _filas, -1);
            }
            catch (Exception) { }
        }
    }
}
