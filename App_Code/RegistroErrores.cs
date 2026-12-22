// Bitacora de errores del servidor: una linea JSON por error en
// <App_Data>/errores-aaaa-mm-dd.jsonl (IIS no sirve App_Data). Comportamiento,
// claves de Web.config y limites: DASHBOARD.md, "Bitacora de errores del
// servidor".
//
// Existe porque la traza de ASP.NET esta apagada en la VM: lo que solo iba a
// Trace.Warn se perdia. Se llama desde DashboardHandler.Registrar.
//
// Restricciones:
//   - Nunca lanza: un disco lleno o sin permiso no puede tirar la peticion que
//     ya venia fallando. Solo archivo: el visor de eventos se quito porque
//     escribir ahi exige un origen registrado por un administrador y, sin el,
//     fallaba en silencio. Lo que no se pudo escribir se cuenta y se avisa en
//     la siguiente linea que si se escriba.
//   - Nunca escribe formularios, cookies ni cabeceras. De la URL solo salen los
//     valores de ParametrosVisibles; de los demas, el nombre.
//   - Los mensajes pasan por Limpiar: una excepcion puede arrastrar la cadena
//     de conexion, un token, la firma del webhook de Teams o datos de una fila.

using System;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Configuration;
using System.Data.SqlClient;
using System.Globalization;
using System.IO;
using System.Security.AccessControl;
using System.Text;
using System.Text.RegularExpressions;
using System.Web;
using System.Web.Hosting;
using System.Web.Script.Serialization;

public static class RegistroErrores
{
    public const string ClaveDirectorio = "ErroresDirDatos";
    public const string DirectorioPorOmision = "~/App_Data";
    public const string ClaveRetencion = "ErroresDiasRetencion";
    public const int RetencionPorOmision = 30;
    public const int RetencionMaxima = 3650;

    private const int MaxMensaje = 4000;
    private const int MaxPila = 12000;
    private const int MaxValor = 100;
    private const int MaxExcepciones = 8;

    // Una falla repetida en cada peticion no debe llenar el disco del servidor.
    // Variable solo para las pruebas.
    public static long MaxBytesPorDia = 10L * 1024 * 1024;

    // Solo para las pruebas: null = el del sitio.
    public static string DirectorioForzado;

    private static readonly object Candado = new object();
    private static string avisoDeTope;
    private static DateTime diaDePurga = DateTime.MinValue;
    private static int perdidos;
    private static string ultimaFalla;

    // Solo los archivos que escribe Escribir. Sensible a mayusculas a proposito:
    // la purga no toca nada que no haya salido de aqui.
    private static readonly Regex NombreArchivo = new Regex(
        "^errores-(\\d{4}-\\d{2}-\\d{2})\\.jsonl$", RegexOptions.CultureInvariant);

    // Filtros sin nombres de personas ni texto libre.
    private static readonly HashSet<string> ParametrosVisibles = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
    {
        "accion", "action", "alcance", "anio", "debug", "desde", "detalle", "diag", "duenos", "estado", "export",
        "fecha_corte", "fecha_fin", "fecha_inicio", "fechaFin", "fechaInicio", "folio", "granularidad", "hasta",
        "id", "mes", "modo", "numero", "pagina", "rutas", "slot", "ti", "tipo",
    };

    private const RegexOptions Opciones = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;

    private static readonly Regex ClaveLarga = new Regex(
        "\\b(password|passwd|pwd|contrase(?:n|\\u00f1)a|authorization|user id|uid)(\"?\\s*[=:]\\s*)[^;\\r\\n]*", Opciones);

    private static readonly Regex ClaveCorta = new Regex(
        "\\b(access_token|refresh_token|id_token|device_code|client_secret|(?:app|user|session)[-_]token|token|api[-_]?key|secret|sig)" +
        "(\"?\\s*[=:]\\s*)(\"[^\"]*\"|'[^']*'|[^\\s;&,\"'}]+)", Opciones);

    private static readonly Regex Portador = new Regex(
        "\\b(bearer|basic|user_token)\\s+[A-Za-z0-9._~+/=-]{8,}", Opciones);

    // Datos de filas y de usuarios que SQL Server y ASP.NET copian en sus
    // mensajes (ingles y espanol). Tabla, columna, restriccion y numero de
    // error se conservan: son lo que sirve para diagnosticar.
    private static readonly Regex[] DatosEnMensajes =
    {
        // 2627 / 2601: "The duplicate key value is (...)."
        new Regex("(duplicate key value is |clave duplicada es )\\(.*?\\)(?=\\.?(?:\\r|\\n|$))", Opciones),
        // 2628: "Truncated value: '...'."
        new Regex("(Truncated value: |Valor truncado: )'.*?'(?=\\.?(?:\\r|\\n|$))", Opciones),
        // 245: "converting the nvarchar value '...' to data type int"
        new Regex("(\\b(?:n?var)?char value |\\bvalor (?:n?var)?char )'[^']*'", Opciones),
        // 18456: "Login failed for user '...'."
        new Regex("(Login failed for user |inicio de sesi(?:o|\\u00f3)n del usuario )'[^']*'", Opciones),
        // Validacion de ASP.NET: "... was detected from the client (q=\"...\")."
        new Regex("(from the client |del cliente )\\(.*?\\)(?=\\.?(?:\\r|\\n|$))", Opciones),
    };

    private static readonly Regex Correo = new Regex(
        "\\b[A-Za-z0-9._%+-]+@([A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)+)\\b", RegexOptions.CultureInvariant);

    public static void Registrar(string categoria, Exception ex, HttpContext ctx)
    {
        if (ex == null) return;
        string linea;
        try { linea = Linea(categoria, ex, ctx, DateTime.Now); }
        catch (Exception) { return; }

        try
        {
            var dir = Directorio();
            if (dir == null) return;
            Escribir(dir, linea, DateTime.Now);
        }
        catch (Exception falla)
        {
            lock (Candado)
            {
                perdidos++;
                ultimaFalla = falla.GetType().Name;
            }
        }
    }

    // null fuera de IIS (pruebas de consola): ahi no hay sitio donde escribir.
    private static string Directorio()
    {
        if (DirectorioForzado != null) return DirectorioForzado;
        if (!HostingEnvironment.IsHosted) return null;
        var dir = ConfigurationManager.AppSettings[ClaveDirectorio];
        if (string.IsNullOrWhiteSpace(dir)) dir = DirectorioPorOmision;
        dir = dir.Trim();
        return dir.StartsWith("~", StringComparison.Ordinal) ? HostingEnvironment.MapPath(dir) : dir;
    }

    private static void Escribir(string dir, string linea, DateTime ahora)
    {
        var dia = ahora.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        var ruta = Path.Combine(dir, "errores-" + dia + ".jsonl");
        lock (Candado)
        {
            Directory.CreateDirectory(dir);

            // Una vez al dia por proceso, con el primer error: listar la carpeta
            // en cada error seria caro si algo falla en cada peticion. El dia se
            // marca antes de purgar para que una purga que falla no se repita.
            if (diaDePurga != ahora.Date)
            {
                diaDePurga = ahora.Date;
                try { Purgar(dir, ahora, DiasRetencion(ConfigurationManager.AppSettings[ClaveRetencion])); }
                catch (Exception) { }
            }

            var archivo = new FileInfo(ruta);
            if (archivo.Exists && archivo.Length >= MaxBytesPorDia)
            {
                if (avisoDeTope == ruta) return;
                avisoDeTope = ruta;
                linea = Aviso(ahora, "Tope diario alcanzado: los errores siguientes de hoy no se escriben.");
            }
            else if (perdidos > 0)
            {
                linea = Aviso(ahora, perdidos.ToString(CultureInfo.InvariantCulture) +
                    " error(es) anterior(es) no se pudieron escribir (ultima falla: " + ultimaFalla + ").") + "\n" + linea;
            }

            var bytes = new UTF8Encoding(false).GetBytes(linea + "\n");
            // AppendData y no FileMode.Append a secas: durante un reciclaje del
            // App Pool hay dos procesos vivos, y asi ninguno pisa la linea del otro.
            using (var f = new FileStream(ruta, FileMode.Append, FileSystemRights.AppendData, FileShare.ReadWrite, 1, FileOptions.None))
                f.Write(bytes, 0, bytes.Length);
            perdidos = 0;
        }
    }

    private static string Aviso(DateTime ahora, string texto)
    {
        return new JavaScriptSerializer().Serialize(new Dictionary<string, object>
        {
            { "fecha", ahora.ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture) },
            { "categoria", "RegistroErrores" },
            { "aviso", texto },
        });
    }

    // Vacia, no entera o negativa = el valor por omision: una clave mal escrita
    // no debe apagar la purga ni borrar de mas. 0 = no borrar nunca.
    public static int DiasRetencion(string valor)
    {
        int dias;
        if (string.IsNullOrWhiteSpace(valor) ||
            !int.TryParse(valor.Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out dias))
            return RetencionPorOmision;
        return Math.Min(dias, RetencionMaxima);
    }

    // Conserva los ultimos `dias` dias, hoy incluido. La fecha sale del nombre,
    // no de la del archivo, y solo de la carpeta de la bitacora, sin
    // subcarpetas. Hoy y fechas futuras nunca se borran. Devuelve cuantos borro.
    public static int Purgar(string dir, DateTime hoy, int dias)
    {
        if (dias <= 0 || !Directory.Exists(dir)) return 0;
        var corte = hoy.Date.AddDays(-(dias - 1));
        var borrados = 0;
        foreach (var ruta in Directory.GetFiles(dir, "errores-*.jsonl", SearchOption.TopDirectoryOnly))
        {
            var m = NombreArchivo.Match(Path.GetFileName(ruta));
            DateTime fecha;
            if (!m.Success || !DateTime.TryParseExact(m.Groups[1].Value, "yyyy-MM-dd",
                    CultureInfo.InvariantCulture, DateTimeStyles.None, out fecha))
                continue;
            if (fecha >= corte || fecha >= hoy.Date) continue;
            try { File.Delete(ruta); borrados++; }
            catch (Exception) { }
        }
        return borrados;
    }

    // Publica para las pruebas.
    public static string Linea(string categoria, Exception ex, HttpContext ctx, DateTime ahora)
    {
        var secretos = Secretos();
        var d = new Dictionary<string, object>();
        d["fecha"] = ahora.ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture);
        d["categoria"] = categoria;
        AgregarPeticion(d, ctx, secretos);

        var cadena = new List<object>();
        for (var e = ex; e != null && cadena.Count < MaxExcepciones; e = e.InnerException)
            cadena.Add(Excepcion(e, secretos));
        d["excepciones"] = cadena;
        return new JavaScriptSerializer().Serialize(d);
    }

    private static Dictionary<string, object> Excepcion(Exception e, List<string> secretos)
    {
        var d = new Dictionary<string, object>
        {
            { "tipo", e.GetType().FullName },
            { "mensaje", Cortar(Limpiar(e.Message, secretos), MaxMensaje) },
        };
        var sql = e as SqlException;
        if (sql != null)
        {
            d["sql_numero"] = sql.Number;
            d["sql_procedimiento"] = sql.Procedure;
            d["sql_linea"] = sql.LineNumber;
        }
        d["pila"] = Cortar(Limpiar(e.StackTrace, secretos), MaxPila);
        return d;
    }

    // El contexto es un extra: si no se puede leer (Application_Start, o un
    // request que ASP.NET rechazo por su contenido), el error se guarda igual.
    private static void AgregarPeticion(Dictionary<string, object> d, HttpContext ctx, List<string> secretos)
    {
        if (ctx == null) return;
        try
        {
            var r = ctx.Request;
            d["metodo"] = r.HttpMethod;
            // FilePath y no Path: lo que va despues de ".ashx/" es texto del
            // cliente, no el handler.
            d["ruta"] = Cortar(Limpiar(r.FilePath, secretos), MaxValor * 3);
            d["parametros"] = Parametros(r.QueryString, secretos);
        }
        catch (Exception) { }
        try { d["usuario"] = IdentidadWindows.DesdeContexto(ctx).Original; }
        catch (Exception) { }
    }

    private static Dictionary<string, object> Parametros(NameValueCollection q, List<string> secretos)
    {
        var d = new Dictionary<string, object>();
        foreach (var clave in q.AllKeys)
        {
            // "?algo" sin "=" llega como clave null con el texto en el valor.
            if (clave == null) continue;
            string valor;
            try { valor = ParametrosVisibles.Contains(clave) ? Cortar(Limpiar(q[clave], secretos), MaxValor) : "(omitido)"; }
            catch (HttpRequestValidationException) { valor = "(rechazado)"; }
            d[Cortar(Limpiar(clave, secretos), MaxValor)] = valor;
        }
        return d;
    }

    // Publica para las pruebas.
    public static string Limpiar(string texto, List<string> secretos)
    {
        if (string.IsNullOrEmpty(texto)) return texto;
        if (secretos != null)
            foreach (var s in secretos) texto = texto.Replace(s, "***");
        texto = Portador.Replace(texto, "$1 ***");
        texto = ClaveLarga.Replace(texto, "$1$2***");
        texto = ClaveCorta.Replace(texto, "$1$2***");
        foreach (var r in DatosEnMensajes) texto = r.Replace(texto, "$1(***)");
        // El dominio se queda: dice de que sistema venia la cuenta.
        return Correo.Replace(texto, "***@$1");
    }

    // Los valores reales del Web.config, ademas de los patrones: un mensaje los
    // puede traer sueltos, sin "password=" delante.
    public static List<string> Secretos()
    {
        var lista = new List<string>();
        try
        {
            foreach (ConnectionStringSettings c in ConfigurationManager.ConnectionStrings)
            {
                if (string.IsNullOrWhiteSpace(c.ConnectionString)) continue;
                Agregar(lista, c.ConnectionString);
                try
                {
                    var b = new SqlConnectionStringBuilder(c.ConnectionString);
                    Agregar(lista, b.Password);
                    Agregar(lista, b.UserID);
                }
                catch (Exception) { }
            }
            var ajustes = ConfigurationManager.AppSettings;
            foreach (var clave in ajustes.AllKeys)
                if (clave != null && Regex.IsMatch(clave, "token|password|secret|clave|webhookurl", RegexOptions.IgnoreCase))
                    Agregar(lista, ajustes[clave]);
        }
        catch (Exception) { }
        // El mas largo primero: uno corto contenido en otro lo dejaria a medias.
        lista.Sort(delegate (string a, string b) { return b.Length.CompareTo(a.Length); });
        return lista;
    }

    private static void Agregar(List<string> lista, string valor)
    {
        if (valor == null) return;
        valor = valor.Trim();
        // Uno de tres letras o menos borraria texto normal del mensaje.
        if (valor.Length > 3 && !lista.Contains(valor)) lista.Add(valor);
    }

    private static string Cortar(string s, int max)
    {
        return s == null || s.Length <= max ? s : s.Substring(0, max) + "...";
    }
}
