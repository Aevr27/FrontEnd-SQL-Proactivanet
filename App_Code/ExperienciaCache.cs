// Obtener tambien lo usa Reasignaciones, con su propia llave
// (App_Code/ReasignacionesQueries.cs). El resto es de Experiencia:
//
// Cache en memoria del App Pool para lo caro de Experiencia que sale SOLO de
// dbo.Tickets: el volumen por SLOT y por mes de experiencia.ashx y el
// resultado de experiencia_ti.ashx. Lo que admin escribe (iniciativas,
// dueños, efectividad) NO pasa por aqui: se sigue leyendo en cada peticion,
// asi que ninguna escritura de admin tiene que invalidar nada.
//
// LA LLAVE (Sello) cambia cuando cambia lo que esas lecturas ven:
//   - el dia de SQL Server en UTC-06, la misma expresion con la que
//     vw_Tickets calcula Slot (no el reloj del servidor web: cerca de la
//     medianoche los dos relojes pueden no coincidir);
//   - MAX(FechaUltimaCargaDW) y COUNT_BIG(*) de dbo.Tickets: una carga del
//     ETL mueve el primero; un alta o una baja, el segundo;
//   - con el resumen activo (ExperienciaResumen), ademas SUM(VersionFila) y la
//     generacion del resumen: publicar una nueva, o dejar de poder usarla,
//     cambia la llave. En vivo, la llave lleva tambien por que no se usa y la
//     generacion apuntada: al invalidar una (la firma SHA2 vio un UPDATE que el
//     sello ligero no), lo calculado en vivo ANTES con el mismo sello ligero ya
//     no se sirve.
// LIMITES ACEPTADOS (los acota la vida de la entrada, Experiencia.CacheMinutos):
// un UPDATE a dbo.Tickets que no toque FechaUltimaCargaDW (ni VersionFila), o
// un cambio de vw_Tickets / las vistas base / fn_NormalizaCategoria, no cambia
// la llave: se ve al vencer la entrada (con el resumen activo, antes si la
// verificacion SHA2 o un calculo invalidan la generacion).
//
// UNA SOLA EJECUCION POR LLAVE (por proceso): si llegan varias peticiones con
// la misma llave mientras se calcula, esperan a la primera. Una falla no se
// guarda: la reciben las que esperaban y la siguiente peticion vuelve a
// calcular. En un web garden cada proceso tiene su propia cache.
//
// Lo guardado es la MISMA instancia para todos los que aciertan: quien lo use
// no debe modificarlo (hoy solo se lee y se serializa).
//
// Server-Timing "exp_cache" dice hit / miss / wait / bypass (?diag=1, que
// mide SQL de verdad) / off (Experiencia.CacheMinutos = 0).

using System;
using System.Collections.Concurrent;
using System.Configuration;
using System.Data.SqlClient;
using System.Globalization;
using System.Threading;
using System.Web;
using System.Web.Caching;

public static class ExperienciaCache
{
    public const string LlaveMinutos = "Experiencia.CacheMinutos";
    public const int MinutosPorOmision = 10;

    private const string Prefijo = "exp:";

    private static readonly ConcurrentDictionary<string, Lazy<object>> EnCurso =
        new ConcurrentDictionary<string, Lazy<object>>(StringComparer.Ordinal);

    // Prueba: reemplaza la lectura de Web.config (null = leer Web.config).
    internal static int? MinutosForzados = null;

    public static int Minutos()
    {
        if (MinutosForzados.HasValue) return MinutosForzados.Value;
        try
        {
            int m;
            var v = ConfigurationManager.AppSettings[LlaveMinutos];
            if (v != null && int.TryParse(v.Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out m))
                return Math.Max(0, m);
        }
        catch (ConfigurationErrorsException) { }
        return MinutosPorOmision;
    }

    public sealed class Sello
    {
        public DateTime HoySql;
        public DateTime? Corte;   // MAX(FechaUltimaCargaDW): tambien es el sello que muestra la pestana
        public long Tickets;
        public long? Versiones;   // SUM(VersionFila); solo con el resumen activo
        public int? Generacion;   // generacion del resumen utilizable; null = en vivo
        public string Razon;      // por que si o no el resumen (ExperienciaResumen)
        public int? Puntero;      // generacion apuntada aunque no se use; null sin resumen

        public string Llave()
        {
            return HoySql.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) + "|" +
                   (Corte.HasValue ? Corte.Value.ToString("yyyy-MM-ddTHH:mm:ss.fffffff", CultureInfo.InvariantCulture) : "-") + "|" +
                   Tickets.ToString(CultureInfo.InvariantCulture) + "|" +
                   (Versiones.HasValue ? Versiones.Value.ToString(CultureInfo.InvariantCulture) : "-") + "|" +
                   (Generacion.HasValue ? "g" + Generacion.Value.ToString(CultureInfo.InvariantCulture)
                    : Puntero.HasValue ? "vivo-" + Razon + "-p" + Puntero.Value.ToString(CultureInfo.InvariantCulture)
                    : "vivo");
        }
    }

    // Un barrido de dbo.Tickets: el MAX ya se pedia para el corte de la
    // pestana; el COUNT va en la misma pasada.
    public static Sello LeerSello(SqlConnection cn)
    {
        using (var cmd = new SqlCommand(
            "SELECT CAST(DATEADD(HOUR, -6, SYSUTCDATETIME()) AS DATE), MAX(FechaUltimaCargaDW), COUNT_BIG(*) FROM dbo.Tickets", cn))
        using (var rd = cmd.ExecuteReader())
        {
            rd.Read();
            return new Sello
            {
                HoySql = rd.GetDateTime(0),
                Corte = rd.IsDBNull(1) ? (DateTime?)null : Convert.ToDateTime(rd.GetValue(1), CultureInfo.InvariantCulture),
                Tickets = Convert.ToInt64(rd.GetValue(2), CultureInfo.InvariantCulture),
            };
        }
    }

    public static T Obtener<T>(string llave, bool bypass, Func<T> calcular) where T : class
    {
        string estado;
        var valor = Obtener(llave, bypass, calcular, out estado);
        Anunciar("exp_cache", estado);
        return valor;
    }

    // estado: hit, miss, wait, bypass u off.
    public static T Obtener<T>(string llave, bool bypass, Func<T> calcular, out string estado) where T : class
    {
        if (bypass) { estado = "bypass"; return calcular(); }
        int minutos = Minutos();
        if (minutos <= 0) { estado = "off"; return calcular(); }

        var clave = Prefijo + llave;
        var guardado = HttpRuntime.Cache[clave] as T;
        if (guardado != null) { estado = "hit"; return guardado; }

        var mio = new Lazy<object>(() => calcular(), LazyThreadSafetyMode.ExecutionAndPublication);
        var lazy = EnCurso.GetOrAdd(clave, mio);
        bool calculoYo = ReferenceEquals(lazy, mio);
        try
        {
            var valor = (T)lazy.Value;
            if (calculoYo)
                HttpRuntime.Cache.Insert(clave, valor, null, DateTime.UtcNow.AddMinutes(minutos), Cache.NoSlidingExpiration);
            estado = calculoYo ? "miss" : "wait";
            return valor;
        }
        finally
        {
            // Tambien en falla: Lazy guarda la excepcion, y sin esto la llave
            // fallaria para siempre en vez de volver a calcular.
            if (calculoYo)
            {
                Lazy<object> quitado;
                EnCurso.TryRemove(clave, out quitado);
            }
        }
    }

    // La siguiente peticion de esa llave vuelve a calcular.
    public static void Quitar(string llave)
    {
        HttpRuntime.Cache.Remove(Prefijo + llave);
    }

    // Solo para pruebas y para quien necesite vaciarla a mano.
    public static void Limpiar()
    {
        var claves = new System.Collections.Generic.List<string>();
        var e = HttpRuntime.Cache.GetEnumerator();
        while (e.MoveNext())
        {
            var k = e.Key as string;
            if (k != null && k.StartsWith(Prefijo, StringComparison.Ordinal)) claves.Add(k);
        }
        foreach (var k in claves) HttpRuntime.Cache.Remove(k);
    }

    // Server-Timing sin duracion: solo el dato (exp_cache, exp_fuente, exp_resumen).
    public static void Anunciar(string nombre, string desc)
    {
        try
        {
            var ctx = HttpContext.Current;
            if (ctx != null) ctx.Response.AppendHeader(DiagnosticoTiempos.NombreEncabezado, nombre + ";desc=" + desc);
        }
        catch (HttpException) { } // encabezados ya enviados: el dato no vale tumbar la respuesta
    }
}
