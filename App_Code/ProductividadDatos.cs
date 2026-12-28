// Acceso a datos y contrato HTTP de los handlers productividad_*.
// Toda lectura y escritura va por procedimientos prod.usp_* (sql/67 y 68):
// la cuenta del sitio tiene DENY sobre las tablas de prod. @Actor es siempre
// la identidad de IIS (AccesoProductividad.Identidad), nunca un dato del
// request: con ella la base decide quien ve y registra que.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Globalization;
using System.IO;
using System.Web;
using System.Web.Script.Serialization;

public sealed class ProductividadError : Exception
{
    public int Estado { get; private set; }
    public string Tipo { get; private set; }

    public ProductividadError(int estado, string tipo, string mensaje) : base(mensaje)
    {
        Estado = estado;
        Tipo = tipo;
    }

    public static ProductividadError Invalida(string mensaje) { return new ProductividadError(400, "SolicitudInvalida", mensaje); }

    // Los THROW 518xx de prod.* llevan un mensaje para la persona; el numero dice el estado.
    public static ProductividadError DesdeSql(SqlException ex)
    {
        if (ex == null || ex.Number < 51800 || ex.Number > 51899) return null;
        int estado; string tipo;
        switch (ex.Number)
        {
            case 51800: case 51810: case 51822: case 51835: case 51843: case 51846: case 51850: case 51851:
                estado = 403; tipo = "SinPermiso"; break;
            case 51813: case 51824: case 51845: case 51848: case 51863:
                estado = 404; tipo = "NoEncontrado"; break;
            case 51812: case 51815: case 51816: case 51847:
                estado = 409; tipo = "Conflicto"; break;
            case 51830: case 51834:
                estado = 409; tipo = "SinPadron"; break;
            case 51860:
                return null;   // interno: no debe llegar desde un handler
            default:
                estado = 400; tipo = "SolicitudInvalida"; break;
        }
        return new ProductividadError(estado, tipo, ex.Message);
    }
}

public sealed class ResultadoProductividad
{
    public readonly List<List<Dictionary<string, object>>> Conjuntos = new List<List<Dictionary<string, object>>>();
    public readonly Dictionary<string, object> Salidas = new Dictionary<string, object>(StringComparer.Ordinal);

    public List<Dictionary<string, object>> Conjunto(int i)
    {
        return i < Conjuntos.Count ? Conjuntos[i] : new List<Dictionary<string, object>>();
    }
}

public static class ProductividadDb
{
    // El calculo de un trimestre puede tardar; el resto, el default.
    public const int TimeoutKpis = 120;

    public static ResultadoProductividad Llamar(string proc, string actor, Action<SqlCommand> parametros, int? timeout = null)
    {
        var res = new ResultadoProductividad();
        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        using (var cmd = new SqlCommand(proc, cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            if (timeout.HasValue) cmd.CommandTimeout = timeout.Value;
            cmd.Parameters.Add("@Actor", SqlDbType.NVarChar, 256).Value = actor;
            if (parametros != null) parametros(cmd);
            cn.Open();
            using (var r = cmd.ExecuteReader())
            {
                do
                {
                    var filas = new List<Dictionary<string, object>>();
                    while (r.Read()) filas.Add(Fila(r));
                    res.Conjuntos.Add(filas);
                } while (r.NextResult());
            }
            foreach (SqlParameter p in cmd.Parameters)
                if (p.Direction == ParameterDirection.Output || p.Direction == ParameterDirection.InputOutput)
                    res.Salidas[p.ParameterName.TrimStart('@')] = p.Value is DBNull ? null : p.Value;
        }
        return res;
    }

    // Fechas y horas como texto ISO: JavaScriptSerializer las mandaria como
    // "\/Date(...)\/" en UTC y un dia sin hora se correria en el navegador.
    private static Dictionary<string, object> Fila(SqlDataReader r)
    {
        var d = new Dictionary<string, object>(r.FieldCount, StringComparer.Ordinal);
        for (var i = 0; i < r.FieldCount; i++)
        {
            var v = r.GetValue(i);
            if (v is DBNull) v = null;
            else if (v is DateTime)
            {
                var f = (DateTime)v;
                v = f.TimeOfDay == TimeSpan.Zero && r.GetDataTypeName(i) == "date"
                    ? f.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)
                    : f.ToString("yyyy-MM-dd'T'HH:mm:ss", CultureInfo.InvariantCulture);
            }
            else if (v is TimeSpan) v = ((TimeSpan)v).ToString(@"hh\:mm", CultureInfo.InvariantCulture);
            else if (v is decimal) v = (double)(decimal)v;
            d[r.GetName(i)] = v;
        }
        return d;
    }

    public static void Texto(SqlCommand c, string nombre, string valor, int largo)
    {
        c.Parameters.Add(nombre, SqlDbType.NVarChar, largo).Value = (object)valor ?? DBNull.Value;
    }
    public static void Codigo(SqlCommand c, string nombre, string valor, int largo)
    {
        c.Parameters.Add(nombre, SqlDbType.VarChar, largo).Value = (object)valor ?? DBNull.Value;
    }
    public static void Fecha(SqlCommand c, string nombre, DateTime? valor)
    {
        c.Parameters.Add(nombre, SqlDbType.Date).Value = valor.HasValue ? (object)valor.Value : DBNull.Value;
    }
    public static void FechaHora(SqlCommand c, string nombre, DateTime? valor)
    {
        c.Parameters.Add(nombre, SqlDbType.DateTime2).Value = valor.HasValue ? (object)valor.Value : DBNull.Value;
    }
    public static void Hora(SqlCommand c, string nombre, TimeSpan? valor)
    {
        var p = c.Parameters.Add(nombre, SqlDbType.Time);
        p.Scale = 0;
        p.Value = valor.HasValue ? (object)valor.Value : DBNull.Value;
    }
    public static void Entero(SqlCommand c, string nombre, int? valor)
    {
        c.Parameters.Add(nombre, SqlDbType.Int).Value = valor.HasValue ? (object)valor.Value : DBNull.Value;
    }
    public static void Decimal(SqlCommand c, string nombre, decimal? valor, byte precision, byte escala)
    {
        var p = c.Parameters.Add(nombre, SqlDbType.Decimal);
        p.Precision = precision; p.Scale = escala;
        p.Value = valor.HasValue ? (object)valor.Value : DBNull.Value;
    }
    public static void Bit(SqlCommand c, string nombre, bool? valor)
    {
        c.Parameters.Add(nombre, SqlDbType.Bit).Value = valor.HasValue ? (object)valor.Value : DBNull.Value;
    }
    public static void Salida(SqlCommand c, string nombre, SqlDbType tipo)
    {
        c.Parameters.Add(nombre, tipo).Direction = ParameterDirection.Output;
    }
}

// Lo que llega del navegador: query string (GET) o un objeto JSON (POST).
// Solo valida forma; las reglas de negocio las aplica la base.
public sealed class EntradaProductividad
{
    private const int MaxCuerpo = 64 * 1024;
    private readonly Dictionary<string, object> datos;

    private EntradaProductividad(Dictionary<string, object> d) { datos = d; }

    public static EntradaProductividad DeQuery(HttpRequest req)
    {
        var d = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase);
        foreach (string k in req.QueryString.AllKeys) if (k != null) d[k] = req.QueryString[k];
        return new EntradaProductividad(d);
    }

    public static EntradaProductividad DeJson(HttpRequest req)
    {
        if (req.ContentLength > MaxCuerpo) throw ProductividadError.Invalida("La peticion es demasiado grande.");
        string cuerpo;
        using (var sr = new StreamReader(req.InputStream, System.Text.Encoding.UTF8)) cuerpo = sr.ReadToEnd();
        return DeTexto(cuerpo);
    }

    public static EntradaProductividad DeTexto(string cuerpo)
    {
        if (string.IsNullOrWhiteSpace(cuerpo)) throw ProductividadError.Invalida("Falta el cuerpo JSON.");
        if (cuerpo.Length > MaxCuerpo) throw ProductividadError.Invalida("La peticion es demasiado grande.");
        object raiz;
        try { raiz = new JavaScriptSerializer { MaxJsonLength = MaxCuerpo }.DeserializeObject(cuerpo); }
        catch (ArgumentException) { throw ProductividadError.Invalida("JSON no valido."); }
        catch (InvalidOperationException) { throw ProductividadError.Invalida("JSON no valido."); }
        var d = raiz as Dictionary<string, object>;
        if (d == null) throw ProductividadError.Invalida("Se esperaba un objeto JSON.");
        return new EntradaProductividad(new Dictionary<string, object>(d, StringComparer.OrdinalIgnoreCase));
    }

    private string Crudo(string clave)
    {
        object v;
        if (!datos.TryGetValue(clave, out v) || v == null) return null;
        var s = Convert.ToString(v, CultureInfo.InvariantCulture).Trim();
        return s.Length == 0 ? null : s;
    }

    public string Texto(string clave, int largo, bool requerido)
    {
        var s = Crudo(clave);
        if (s == null) { if (requerido) throw ProductividadError.Invalida("Falta " + clave + "."); return null; }
        if (s.Length > largo) throw ProductividadError.Invalida(clave + ": maximo " + largo + " caracteres.");
        return s;
    }

    // Solo letras, numeros, punto, guion y guion bajo: codigos de catalogo.
    public string Codigo(string clave, int largo, bool requerido)
    {
        var s = Texto(clave, largo, requerido);
        if (s == null) return null;
        foreach (var ch in s)
            if (!(char.IsLetterOrDigit(ch) || ch == '.' || ch == '-' || ch == '_'))
                throw ProductividadError.Invalida(clave + ": codigo no valido.");
        return s.ToUpperInvariant();
    }

    public DateTime? Fecha(string clave, bool requerido)
    {
        var s = Crudo(clave);
        if (s == null) { if (requerido) throw ProductividadError.Invalida("Falta " + clave + "."); return null; }
        DateTime f;
        if (!DateTime.TryParseExact(s, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out f))
            throw ProductividadError.Invalida(clave + ": fecha AAAA-MM-DD.");
        return f;
    }

    // Fecha y hora local de Mexico, sin zona: "AAAA-MM-DDTHH:mm".
    public DateTime? FechaHora(string clave, bool requerido)
    {
        var s = Crudo(clave);
        if (s == null) { if (requerido) throw ProductividadError.Invalida("Falta " + clave + "."); return null; }
        DateTime f;
        if (!DateTime.TryParseExact(s, new[] { "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss" }, CultureInfo.InvariantCulture, DateTimeStyles.None, out f))
            throw ProductividadError.Invalida(clave + ": fecha y hora AAAA-MM-DDTHH:mm.");
        return f;
    }

    public TimeSpan? Hora(string clave, bool requerido)
    {
        var s = Crudo(clave);
        if (s == null) { if (requerido) throw ProductividadError.Invalida("Falta " + clave + "."); return null; }
        DateTime f;
        if (!DateTime.TryParseExact(s, "HH:mm", CultureInfo.InvariantCulture, DateTimeStyles.None, out f))
            throw ProductividadError.Invalida(clave + ": hora HH:mm.");
        return f.TimeOfDay;
    }

    public int? Entero(string clave, bool requerido)
    {
        var s = Crudo(clave);
        if (s == null) { if (requerido) throw ProductividadError.Invalida("Falta " + clave + "."); return null; }
        int n;
        if (!int.TryParse(s, NumberStyles.Integer, CultureInfo.InvariantCulture, out n)) throw ProductividadError.Invalida(clave + ": entero.");
        return n;
    }

    public decimal? Decimal(string clave, bool requerido)
    {
        var s = Crudo(clave);
        if (s == null) { if (requerido) throw ProductividadError.Invalida("Falta " + clave + "."); return null; }
        decimal n;
        if (!decimal.TryParse(s, NumberStyles.Number, CultureInfo.InvariantCulture, out n)) throw ProductividadError.Invalida(clave + ": numero.");
        return n;
    }

    public bool? Bool(string clave)
    {
        var s = Crudo(clave);
        if (s == null) return null;
        if (s == "1" || string.Equals(s, "true", StringComparison.OrdinalIgnoreCase)) return true;
        if (s == "0" || string.Equals(s, "false", StringComparison.OrdinalIgnoreCase)) return false;
        throw ProductividadError.Invalida(clave + ": verdadero o falso.");
    }

    public Guid Guid(string clave)
    {
        Guid g;
        if (!System.Guid.TryParse(Crudo(clave) ?? "", out g) || g == System.Guid.Empty) throw ProductividadError.Invalida("Falta " + clave + " (GUID).");
        return g;
    }
}

public static class ProductividadHttp
{
    public static void Responder(HttpContext context, string categoria, Func<object> trabajo)
    {
        var r = context.Response;
        r.ContentType = "application/json; charset=utf-8";
        r.Cache.SetCacheability(HttpCacheability.NoCache);
        r.TrySkipIisCustomErrors = true;
        var json = new JavaScriptSerializer { MaxJsonLength = 16 * 1024 * 1024 };
        try
        {
            CompresionRespuesta.EscribirJson(context, json.Serialize(trabajo()));
        }
        catch (ProductividadError ex)
        {
            Escribir(r, json, ex.Estado, ex.Tipo, ex.Message);
        }
        catch (HttpRequestValidationException)
        {
            Escribir(r, json, 400, "TextoNoPermitido", "ASP.NET rechazo el texto (marcado HTML como \"<x\").");
        }
        catch (SqlException ex)
        {
            var propio = ProductividadError.DesdeSql(ex);
            if (propio != null) { Escribir(r, json, propio.Estado, propio.Tipo, propio.Message); return; }
            DashboardHandler.Registrar(categoria, ex);
            Escribir(r, json, 500, ex.GetType().Name, DashboardHandler.MensajeSeguro(ex));
        }
        catch (Exception ex)
        {
            DashboardHandler.Registrar(categoria, ex);
            Escribir(r, json, 500, ex.GetType().Name, DashboardHandler.MensajeSeguro(ex));
        }
    }

    public static void Escribir(HttpResponse r, JavaScriptSerializer json, int estado, string tipo, string mensaje)
    {
        r.Clear();
        r.StatusCode = estado;
        r.TrySkipIisCustomErrors = true;
        r.ContentType = "application/json; charset=utf-8";
        r.Cache.SetCacheability(HttpCacheability.NoCache);
        r.Write(json.Serialize(new Dictionary<string, object> { { "error", mensaje }, { "tipo", tipo } }));
    }

    public static string Actor(HttpContext ctx)
    {
        return AccesoProductividad.Identidad(ctx).Original;
    }

    public static void ExigirMetodo(HttpContext ctx, params string[] metodos)
    {
        if (Array.IndexOf(metodos, ctx.Request.HttpMethod) < 0)
            throw new ProductividadError(405, "MetodoNoPermitido", "Metodo no permitido.");
    }
}
