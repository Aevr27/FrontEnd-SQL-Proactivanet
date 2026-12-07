// Simulacion y carga de catalogos a GLPI para el cargador de PRUEBA
// (glpi/glpi.js -> handlers/glpi_catalogos.ashx). Porta al servidor el
// execute() del cargador original de Campa.
//
// RESTRICCIONES
//   - Lista permitida: solo los itemtypes y campos de GlpiCatalogos. Cualquier
//     otro campo que mande el navegador rechaza la fila; entities_id,
//     is_recursive y el campo padre los pone el servidor.
//   - Por omision solo crea: un registro que ya existe queda "Sin cambio".
//     Con "actualizar" (opcional, lo marca quien carga) un registro existente
//     recibe solo las columnas que traen valor en el archivo, y solo si
//     difieren; nombre, padre y entidad nunca se cambian. Nada se borra.
//   - Simular solo lee (abre sesion, lista, cierra).
//   - Un registro existe si coincide su ruta completa (jerarquicos) o su
//     nombre, sin distinguir mayusculas ni espacios repetidos. Se compara
//     tambien con entidades HTML decodificadas: GLPI 10 guarda "&" como
//     "&#38;", y sin esto "SAP > Desbloqueo&Reseteo" se volveria a crear en
//     cada carga.
//
// Pruebas: tools/tests/GlpiCatalogosSmoke.cs.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net;
using System.Threading;

public enum TipoCampoGlpi { Texto, TextoLargo, Bool, Ref }

public sealed class CampoGlpi
{
    public TipoCampoGlpi Tipo;
    public string RefItemtype;
    public bool RefPorRuta;
}

public sealed class CatalogoGlpi
{
    public string Itemtype;
    public string CampoPadre;   // null = catalogo plano (se identifica por nombre)
    public Dictionary<string, CampoGlpi> Campos;
}

public static class GlpiCatalogos
{
    public const int MaxFilas = 300;   // ~2 llamadas por fila con pausa: cabe holgado en executionTimeout
    public const int MaxTexto = 255;
    public const int MaxTextoLargo = 65535;
    public const string Separador = " > ";

    public static readonly Dictionary<string, CatalogoGlpi> Permitidos = Construir();

    private static Dictionary<string, CatalogoGlpi> Construir()
    {
        var d = new Dictionary<string, CatalogoGlpi>(StringComparer.Ordinal);
        Agregar(d, "ITILCategory", "itilcategories_id", "code:t comment:l is_incident:b is_request:b is_problem:b is_change:b is_helpdeskvisible:b groups_id:Group/ruta");
        Agregar(d, "Group", "groups_id", "comment:l is_requester:b is_assign:b is_notify:b is_manager:b");
        Agregar(d, "Location", "locations_id", "comment:l address:l postcode:t town:t state:t country:t");
        Agregar(d, "TaskCategory", "taskcategories_id", "comment:l is_active:b");
        Agregar(d, "RequestType", null, "comment:l is_active:b is_ticketheader:b is_itilfollowup:b");
        Agregar(d, "SolutionType", null, "comment:l");
        Agregar(d, "PendingReason", null, "comment:l");
        Agregar(d, "Calendar", null, "comment:l");
        Agregar(d, "ApplianceType", null, "comment:l");
        Agregar(d, "Appliance", null, "comment:l appliancetypes_id:ApplianceType/nombre");
        Agregar(d, "Supplier", null, "comment:l email:t phonenumber:t website:t");
        return d;
    }

    // "campo:t" texto, ":l" texto largo, ":b" Si/No, ":Itemtype/ruta|nombre" referencia.
    private static void Agregar(Dictionary<string, CatalogoGlpi> d, string itemtype, string padre, string campos)
    {
        var c = new CatalogoGlpi { Itemtype = itemtype, CampoPadre = padre, Campos = new Dictionary<string, CampoGlpi>(StringComparer.Ordinal) };
        foreach (var par in campos.Split(' '))
        {
            var p = par.Split(':');
            CampoGlpi campo;
            if (p[1] == "t") campo = new CampoGlpi { Tipo = TipoCampoGlpi.Texto };
            else if (p[1] == "l") campo = new CampoGlpi { Tipo = TipoCampoGlpi.TextoLargo };
            else if (p[1] == "b") campo = new CampoGlpi { Tipo = TipoCampoGlpi.Bool };
            else
            {
                var r = p[1].Split('/');
                campo = new CampoGlpi { Tipo = TipoCampoGlpi.Ref, RefItemtype = r[0], RefPorRuta = r[1] == "ruta" };
            }
            c.Campos.Add(p[0], campo);
        }
        d.Add(itemtype, c);
    }

    public static string Normalizar(string s)
    {
        if (s == null) return "";
        s = WebUtility.HtmlDecode(s);
        return string.Join(" ", s.Split(new[] { ' ', '\t', '\u00a0' }, StringSplitOptions.RemoveEmptyEntries)).ToLowerInvariant();
    }

    public static string[] Partir(string ruta)
    {
        return (ruta ?? "").Split(new[] { Separador.Trim() }, StringSplitOptions.None)
            .Select(x => x.Trim()).Where(x => x.Length > 0).ToArray();
    }

    public static string ClaveRuta(IEnumerable<string> partes)
    {
        return Normalizar(string.Join(Separador, partes));
    }
}

public sealed class FilaGlpi
{
    public int Numero;
    public string Nombre;
    public string[] Ruta;         // solo jerarquicos
    public string Clave;
    public string ClavePadre;     // null = raiz
    public Dictionary<string, object> Campos = new Dictionary<string, object>(StringComparer.Ordinal);
    public List<string> Errores = new List<string>();

    public string Registro { get { return Ruta != null ? string.Join(GlpiCatalogos.Separador, Ruta) : Nombre; } }
}

public sealed class PeticionCargaGlpi
{
    public CatalogoGlpi Catalogo;
    public bool Actualizar;
    public List<FilaGlpi> Filas = new List<FilaGlpi>();

    // Errores de forma (JSON, catalogo, numero de filas) lanzan GlpiError
    // PeticionInvalida; los de una fila quedan en FilaGlpi.Errores y esa
    // fila se omite.
    public static PeticionCargaGlpi Leer(object json)
    {
        var raiz = json as Dictionary<string, object>;
        if (raiz == null) throw Invalida("El cuerpo debe ser un objeto JSON.");
        CatalogoGlpi cat;
        var itemtype = Valor(raiz, "catalogo") as string;
        if (itemtype == null || !GlpiCatalogos.Permitidos.TryGetValue(itemtype, out cat))
            throw Invalida("Catalogo no permitido.");
        var filas = Valor(raiz, "filas") as object[];
        if (filas == null || filas.Length == 0) throw Invalida("No hay filas.");
        if (filas.Length > GlpiCatalogos.MaxFilas) throw Invalida("Maximo " + GlpiCatalogos.MaxFilas + " filas por carga; divide el archivo.");

        var p = new PeticionCargaGlpi { Catalogo = cat, Actualizar = Valor(raiz, "actualizar") as bool? == true };
        var vistas = new Dictionary<string, int>(StringComparer.Ordinal);
        for (var i = 0; i < filas.Length; i++)
        {
            var f = LeerFila(cat, filas[i] as Dictionary<string, object>, i);
            if (f.Clave.Length > 0)
            {
                int previa;
                if (vistas.TryGetValue(f.Clave, out previa)) f.Errores.Add("Duplicado de la fila " + previa);
                else vistas[f.Clave] = f.Numero;
            }
            p.Filas.Add(f);
        }
        // Padres antes que hijos. OrderBy es estable: dentro de un nivel se
        // respeta el orden del archivo.
        if (cat.CampoPadre != null) p.Filas = p.Filas.OrderBy(x => x.Ruta == null ? 0 : x.Ruta.Length).ToList();
        return p;
    }

    private static FilaGlpi LeerFila(CatalogoGlpi cat, Dictionary<string, object> d, int indice)
    {
        var f = new FilaGlpi { Numero = indice + 2, Clave = "" };
        if (d == null) { f.Errores.Add("Fila mal formada"); return f; }
        int n;
        if (int.TryParse(Convert.ToString(Valor(d, "fila"), CultureInfo.InvariantCulture), out n) && n > 0) f.Numero = n;

        if (cat.CampoPadre != null)
        {
            var ruta = Valor(d, "ruta") as string;
            f.Ruta = GlpiCatalogos.Partir(ruta);
            if (f.Ruta.Length == 0) f.Errores.Add("Falta la ruta");
            foreach (var parte in f.Ruta) RevisarTexto(f, "Ruta", parte, GlpiCatalogos.MaxTexto, false);
            if (f.Ruta.Length > 0)
            {
                f.Nombre = f.Ruta[f.Ruta.Length - 1];
                f.Clave = GlpiCatalogos.ClaveRuta(f.Ruta);
                if (f.Ruta.Length > 1) f.ClavePadre = GlpiCatalogos.ClaveRuta(f.Ruta.Take(f.Ruta.Length - 1));
            }
        }
        else
        {
            f.Nombre = ((Valor(d, "nombre") as string) ?? "").Trim();
            if (f.Nombre.Length == 0) f.Errores.Add("Falta el nombre");
            RevisarTexto(f, "Nombre", f.Nombre, GlpiCatalogos.MaxTexto, false);
            f.Clave = GlpiCatalogos.Normalizar(f.Nombre);
        }

        var campos = Valor(d, "campos") as Dictionary<string, object> ?? new Dictionary<string, object>();
        foreach (var kv in campos)
        {
            CampoGlpi campo;
            if (!cat.Campos.TryGetValue(kv.Key, out campo)) { f.Errores.Add("Campo no permitido: " + kv.Key); continue; }
            if (kv.Value == null) continue;
            if (campo.Tipo == TipoCampoGlpi.Bool)
            {
                var b = Bool(kv.Value);
                if (b == null) f.Errores.Add(kv.Key + " debe ser 0 o 1");
                else f.Campos[kv.Key] = b.Value;
                continue;
            }
            var s = kv.Value as string;
            if (s == null) { f.Errores.Add(kv.Key + " debe ser texto"); continue; }
            s = s.Trim();
            if (s.Length == 0) continue;
            var largo = campo.Tipo == TipoCampoGlpi.TextoLargo;
            RevisarTexto(f, kv.Key, s, largo ? GlpiCatalogos.MaxTextoLargo : GlpiCatalogos.MaxTexto, largo);
            f.Campos[kv.Key] = s;
        }
        return f;
    }

    private static void RevisarTexto(FilaGlpi f, string campo, string s, int max, bool multilinea)
    {
        if (s.Length > max) f.Errores.Add(campo + " excede " + max + " caracteres");
        foreach (var ch in s)
        {
            if (multilinea && (ch == '\n' || ch == '\r' || ch == '\t')) continue;
            if (char.IsControl(ch)) { f.Errores.Add(campo + " tiene caracteres de control"); return; }
        }
    }

    private static int? Bool(object v)
    {
        if (v is bool) return (bool)v ? 1 : 0;
        if (v is int && ((int)v == 0 || (int)v == 1)) return (int)v;
        return null;
    }

    private static object Valor(Dictionary<string, object> d, string k)
    {
        object v;
        return d.TryGetValue(k, out v) ? v : null;
    }

    private static GlpiError Invalida(string m) { return new GlpiError("PeticionInvalida", m); }
}

public static class GlpiCarga
{
    public const string Creada = "Creada";
    public const string SeCrearia = "Se crear\u00eda";
    public const string SinCambio = "Sin cambio";
    public const string Omitida = "Omitida";
    public const string Error = "Error";
    public const string NoProcesada = "No procesada";
    public const string Actualizada = "Actualizada";
    public const string SeActualizaria = "Se actualizar\u00eda";

    // Devuelve el registro fila por fila. Un error de una fila no detiene la
    // carga; perder la conexion si: lo que falta queda "No procesada".
    public static List<Dictionary<string, object>> Ejecutar(GlpiCliente api, GlpiConfig cfg, PeticionCargaGlpi p, bool simular)
    {
        var cat = p.Catalogo;
        var log = new List<Dictionary<string, object>>();
        api.Abrir();

        var registros = Indice(api.Listar(cat.Itemtype), cat.CampoPadre != null);
        var existentes = registros.ToDictionary(kv => kv.Key, kv => kv.Value["id"], StringComparer.Ordinal);
        var refs = new Dictionary<string, Dictionary<string, object>>(StringComparer.Ordinal);
        foreach (var campo in cat.Campos.Values.Where(c => c.Tipo == TipoCampoGlpi.Ref))
            if (!refs.ContainsKey(campo.RefItemtype))
                refs[campo.RefItemtype] = Indice(api.Listar(campo.RefItemtype), campo.RefPorRuta)
                    .ToDictionary(kv => kv.Key, kv => kv.Value["id"], StringComparer.Ordinal);

        var sinConexion = false;
        foreach (var f in p.Filas)
        {
            if (sinConexion) { log.Add(Linea(f, NoProcesada, null, "Se perdi\u00f3 la conexi\u00f3n con GLPI")); continue; }
            if (f.Errores.Count > 0) { log.Add(Linea(f, Omitida, null, string.Join("; ", f.Errores))); continue; }

            object ya;
            if (existentes.TryGetValue(f.Clave, out ya))
            {
                if (!p.Actualizar) { log.Add(Linea(f, SinCambio, ya, "Ya existe")); continue; }
                Dictionary<string, object> actual;
                registros.TryGetValue(f.Clave, out actual);   // null = creado en esta misma corrida
                ActualizarExistente(api, cat, f, ya, actual, refs, simular, log, ref sinConexion);
                if (!simular && cfg.PausaMs > 0) Thread.Sleep(cfg.PausaMs);
                continue;
            }

            var problemas = new List<string>();
            var input = new Dictionary<string, object>
            {
                { "name", f.Nombre },
                { "entities_id", cfg.Entidad },
                { "is_recursive", cfg.Recursivo ? 1 : 0 },
            };
            if (cat.CampoPadre != null)
            {
                if (f.ClavePadre == null) input[cat.CampoPadre] = 0;
                else
                {
                    object idPadre;
                    if (!existentes.TryGetValue(f.ClavePadre, out idPadre))
                        problemas.Add("No existe el padre \u00ab" + string.Join(GlpiCatalogos.Separador, f.Ruta.Take(f.Ruta.Length - 1)) + "\u00bb");
                    else input[cat.CampoPadre] = idPadre;
                }
            }
            foreach (var kv in Campos(cat, f, refs, problemas)) input[kv.Key] = kv.Value;
            if (problemas.Count > 0) { log.Add(Linea(f, Error, null, string.Join("; ", problemas))); continue; }

            if (simular)
            {
                // Los hijos de un registro que se crearia encuentran a su
                // padre en la simulacion; el ID real no existe todavia.
                existentes[f.Clave] = "(nuevo)";
                log.Add(Linea(f, SeCrearia, null, ""));
                continue;
            }
            try
            {
                var id = api.Crear(cat.Itemtype, input);
                existentes[f.Clave] = id;
                log.Add(Linea(f, Creada, id, ""));
            }
            catch (GlpiError e)
            {
                if (e.Clase == "SinConexion") sinConexion = true;
                log.Add(Linea(f, Error, null, e.Message));
            }
            if (cfg.PausaMs > 0) Thread.Sleep(cfg.PausaMs);
        }
        return log;
    }

    // Solo los campos con valor en el archivo y distintos de lo que ya tiene
    // GLPI. Sin diferencias no se llama a GLPI.
    private static void ActualizarExistente(GlpiCliente api, CatalogoGlpi cat, FilaGlpi f, object id,
        Dictionary<string, object> actual, Dictionary<string, Dictionary<string, object>> refs,
        bool simular, List<Dictionary<string, object>> log, ref bool sinConexion)
    {
        var problemas = new List<string>();
        var nuevos = Campos(cat, f, refs, problemas);
        if (problemas.Count > 0) { log.Add(Linea(f, Error, id, string.Join("; ", problemas))); return; }
        var cambios = new Dictionary<string, object>(StringComparer.Ordinal);
        var detalle = new List<string>();
        foreach (var kv in nuevos)
        {
            object antes = null;
            if (actual != null) actual.TryGetValue(kv.Key, out antes);
            if (actual != null && Comparable(antes) == Comparable(kv.Value)) continue;
            cambios[kv.Key] = kv.Value;
            detalle.Add(kv.Key + ": " + (actual == null ? "?" : Comparable(antes)) + " \u2192 " + Comparable(kv.Value));
        }
        if (cambios.Count == 0) { log.Add(Linea(f, SinCambio, id, "Ya existe, sin diferencias")); return; }
        var texto = string.Join("; ", detalle);
        int idNum;
        if (simular || !int.TryParse(Convert.ToString(id, CultureInfo.InvariantCulture), out idNum))
        {
            log.Add(Linea(f, SeActualizaria, id, texto));
            return;
        }
        try
        {
            api.Actualizar(cat.Itemtype, idNum, cambios);
            log.Add(Linea(f, Actualizada, id, texto));
        }
        catch (GlpiError e)
        {
            if (e.Clase == "SinConexion") sinConexion = true;
            log.Add(Linea(f, Error, id, e.Message));
        }
    }

    // Campos de la fila listos para GLPI: referencias convertidas a ID.
    private static Dictionary<string, object> Campos(CatalogoGlpi cat, FilaGlpi f,
        Dictionary<string, Dictionary<string, object>> refs, List<string> problemas)
    {
        var r = new Dictionary<string, object>(StringComparer.Ordinal);
        foreach (var kv in f.Campos)
        {
            var campo = cat.Campos[kv.Key];
            if (campo.Tipo != TipoCampoGlpi.Ref) { r[kv.Key] = kv.Value; continue; }
            var texto = (string)kv.Value;
            var clave = campo.RefPorRuta ? GlpiCatalogos.ClaveRuta(GlpiCatalogos.Partir(texto)) : GlpiCatalogos.Normalizar(texto);
            object idRef;
            if (refs[campo.RefItemtype].TryGetValue(clave, out idRef)) r[kv.Key] = idRef;
            else problemas.Add("No existe \u00ab" + texto + "\u00bb en " + campo.RefItemtype);
        }
        return r;
    }

    // GLPI devuelve 0/1 (a veces true/false) y, en GLPI 10, texto con
    // entidades HTML: se comparan ya normalizados.
    private static string Comparable(object v)
    {
        if (v == null) return "";
        if (v is bool) return (bool)v ? "1" : "0";
        return WebUtility.HtmlDecode(Convert.ToString(v, CultureInfo.InvariantCulture)).Trim();
    }

    public static Dictionary<string, int> Resumen(List<Dictionary<string, object>> log)
    {
        var r = new Dictionary<string, int>(StringComparer.Ordinal);
        foreach (var l in log)
        {
            var a = (string)l["accion"];
            int n;
            r[a] = r.TryGetValue(a, out n) ? n + 1 : 1;
        }
        return r;
    }

    // clave normalizada -> registro de GLPI. Ante dos registros con la misma
    // clave (p. ej. en entidades distintas) gana el primero que devuelve GLPI.
    private static Dictionary<string, Dictionary<string, object>> Indice(List<Dictionary<string, object>> lista, bool porRuta)
    {
        var m = new Dictionary<string, Dictionary<string, object>>(StringComparer.Ordinal);
        foreach (var r in lista)
        {
            object nombre, completo, id;
            r.TryGetValue("name", out nombre);
            r.TryGetValue("completename", out completo);
            if (!r.TryGetValue("id", out id)) continue;
            var texto = Convert.ToString(porRuta && completo != null ? completo : nombre, CultureInfo.InvariantCulture);
            var clave = porRuta ? GlpiCatalogos.ClaveRuta(GlpiCatalogos.Partir(WebUtility.HtmlDecode(texto ?? ""))) : GlpiCatalogos.Normalizar(texto);
            if (clave.Length > 0 && !m.ContainsKey(clave)) m[clave] = r;
        }
        return m;
    }

    private static Dictionary<string, object> Linea(FilaGlpi f, string accion, object id, string detalle)
    {
        return new Dictionary<string, object>
        {
            { "fila", f.Numero },
            { "registro", f.Registro ?? "" },
            { "accion", accion },
            { "id", id },
            { "detalle", detalle },
        };
    }
}

// Bitacora de las cargas (las que escriben en GLPI): una linea JSON por
// evento en <dir>/cargas-aaaa-mm.jsonl. "inicio" se escribe ANTES de la
// primera escritura: si no se puede escribir, la carga no se hace.
// Lleva la cuenta Windows real (IdentidadWindows.Original), nunca tokens.
public static class GlpiAuditoria
{
    private static readonly object Candado = new object();

    public static void Escribir(string dir, Dictionary<string, object> evento)
    {
        evento["fecha"] = DateTime.Now.ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture);
        var linea = new System.Web.Script.Serialization.JavaScriptSerializer().Serialize(evento) + "\n";
        lock (Candado)
        {
            System.IO.Directory.CreateDirectory(dir);
            System.IO.File.AppendAllText(System.IO.Path.Combine(dir, "cargas-" + DateTime.Now.ToString("yyyy-MM", CultureInfo.InvariantCulture) + ".jsonl"),
                linea, new System.Text.UTF8Encoding(false));
        }
    }
}
