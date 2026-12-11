// Lista unica de la pestaña Incidentes: los registros de crit.Incidente
// (Excel de incidentes criticos) y, desde sql/62, los capturados en el sitio
// (Captura = 1), por inc.usp_Historico_Listar / _Exportar; el detalle del
// Excel por _Detalle (sql/52). Nada aqui escribe (editar el Excel:
// IncidentesAlmacen.EditarHistorico, sql/69). Los indicadores del Excel
// (sql/58) se suman a los de los capturados (ConExcel).
//
// Dos diferencias con IncidentesQueries que no deben perderse:
//   - Fechas SIN zona: crit guarda datetime2 de un reloj no verificado. Salen
//     "aaaa-mm-ddThh:mm:ss" sin "Z" (con ella el navegador las tomaria como
//     UTC y las moveria 6 horas) y el periodo se compara contra ese valor,
//     sin MexicoAUtc. Los capturados (UTC) los pasa la base a hora de Mexico
//     con @OffsetMin para que las dos fuentes se ordenen y filtren igual.
//   - Tapado de contraseñas ANTES de serializar (OcultarClaves): el texto del
//     Excel puede traerlas en claro y el JSON es visible en DevTools. Falla
//     cerrado: lo que no se pudo revisar sale null y nombrado en SinRevisar;
//     nunca se devuelve el original como respaldo.
//
// Bitacora (BitacoraIM, Observaciones y, desde sql/69, Notificado): solo
// para el equipo (AccionIncidentes.
// VerBitacoraHistorica). La base no las manda a los demas (sql/57) y aqui se
// quitan de todos modos si quien pide no es equipo: con la base aun en
// sql/52 o con un rol que cambio entre la puerta y la consulta, gana el "no".
//
// La base revalida acceso, periodo y texto (THROW 516xx); los limites de aqui
// son los de sql/52 para responder 400 antes de abrir conexion.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Globalization;

public sealed class PeriodoHistorico
{
    public DateTime Desde;
    public DateTime HastaExclusivo;
    public string Texto;
    // Filtros de sql/60 (vacios = sin filtro). Llaves: CamposFiltro.
    public Dictionary<string, List<string>> Valores = new Dictionary<string, List<string>>();
    // sql/63: null = todo; INCIDENTES = Excel y lo del equipo; SUPERVISOR.
    public string TipoRegistro;
}

public static class IncidentesHistorico
{
    public const int MaxDias = 400;
    public const int MaxTexto = 100;
    // Paginas de 100 calculadas en la base (sql/57); el tamaño no lo elige
    // el navegador. MaxPagina solo descarta basura: la base lleva una pagina
    // mas alla de la ultima a la ultima.
    public const int PorPagina = 100;
    public const int MaxPagina = 100000;
    public static readonly string[] CamposBitacora = { "BitacoraIM", "Observaciones", "Notificado", "NotificadoPor", "NotificadoUtc", "ReporteDireccion" };
    // Parametro de la URL -> parametro de inc.usp_Historico_Listar y campo
    // de su tercer resultado (sql/60).
    public static readonly string[][] CamposFiltro = {
        new[] { "severidad", "@Severidades", "SEVERIDAD" }, new[] { "estado", "@Estados", "ESTADO" },
        new[] { "tipo", "@Tipos", "TIPO" }, new[] { "aplicacion", "@Aplicaciones", "APLICACION" } };
    public const int MaxValoresFiltro = 200;
    public const int MaxValorFiltro = 200;
    // Descripcion, Solucion y Observaciones pueden ser nvarchar(max) (largos
    // reales no verificados). JavaScriptSerializer corta en ~2M caracteres y
    // escapa < > & ' como \uXXXX (6 por 1): 3 campos de este tope caben con
    // holgura aun en el peor caso. Se recorta DESPUES de tapar y se avisa.
    public const int MaxTextoCampo = 50000;

    // Costura para las pruebas (simular un texto que no se pudo revisar o un
    // error del tapado) sin tocar OcultarClaves.
    public static Func<IDictionary<string, object>, List<string>> Tapar = OcultarClaves.Proteger;

    // desde/hasta: dias aaaa-mm-dd, los dos obligatorios y los dos incluidos
    // para la persona; a la base va hasta + 1 dia (excluido), y el limite de
    // 400 dias es sobre ese intervalo, como DATEDIFF en sql/52.
    public static PeriodoHistorico Periodo(string desde, string hasta, string texto)
    {
        var d = Dia(desde, "desde");
        var h = Dia(hasta, "hasta");
        if (h < d) throw IncidentesError.Invalida("La fecha final es anterior a la inicial.");
        if (h >= DateTime.MaxValue.Date) throw IncidentesError.Invalida("Fecha 'hasta' fuera de rango.");
        var fin = h.AddDays(1);
        if ((fin - d).TotalDays > MaxDias) throw IncidentesError.Invalida("El periodo no puede pasar de " + MaxDias + " dias.");
        var t = texto == null ? null : texto.Trim();
        if (t != null && t.Length > MaxTexto) throw IncidentesError.Invalida("La busqueda no puede pasar de " + MaxTexto + " caracteres.");
        return new PeriodoHistorico { Desde = d, HastaExclusivo = fin, Texto = string.IsNullOrEmpty(t) ? null : t };
    }

    // Valores repetidos de la URL (?estado=a&estado=b): sin espacios a los
    // lados, sin vacios ni repetidos (sin mayusculas). Los limites son los de
    // inc.ValorTipo y de la base (51644).
    public static List<string> Valores(string[] crudos, string nombre)
    {
        var salida = new List<string>();
        var vistos = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var c in crudos ?? new string[0])
        {
            var v = (c ?? "").Trim();
            if (v.Length == 0 || !vistos.Add(v)) continue;
            if (v.Length > MaxValorFiltro) throw IncidentesError.Invalida("Un valor del filtro " + nombre + " pasa de " + MaxValorFiltro + " caracteres.");
            salida.Add(v);
        }
        if (salida.Count > MaxValoresFiltro) throw IncidentesError.Invalida("Demasiados valores en el filtro " + nombre + ".");
        return salida;
    }

    // Sin valor = la primera. Entero de 1 a MaxPagina; lo demas, 400.
    public static int Pagina(string crudo)
    {
        if (string.IsNullOrWhiteSpace(crudo)) return 1;
        int n;
        if (!int.TryParse(crudo.Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out n) || n < 1 || n > MaxPagina)
            throw IncidentesError.Invalida("Pagina no valida.");
        return n;
    }

    private static DateTime Dia(string crudo, string nombre)
    {
        DateTime dia;
        if (string.IsNullOrWhiteSpace(crudo)) throw IncidentesError.Invalida("Falta la fecha '" + nombre + "' (aaaa-mm-dd).");
        if (!DateTime.TryParseExact(crudo.Trim(), "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out dia))
            throw IncidentesError.Invalida("Fecha '" + nombre + "' no valida (aaaa-mm-dd).");
        return dia;
    }

    // { registros: [... hasta 100], resumen: { Total, Pagina, Paginas, PorPagina, SinFecha },
    //   opciones, capturados: bool }.
    // Siempre con @Pagina: sin ella la base usa el contrato de sql/52 (500).
    public static Dictionary<string, object> Listar(string actor, PeriodoHistorico p, int pagina)
    {
        bool capturados;
        var sets = ConCapturados("inc.usp_Historico_Listar", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@Desde", SqlDbType.Date).Value = p.Desde;
            cmd.Parameters.Add("@Hasta", SqlDbType.Date).Value = p.HastaExclusivo;
            cmd.Parameters.Add("@Texto", SqlDbType.NVarChar, 4000).Value = (object)p.Texto ?? DBNull.Value;
            cmd.Parameters.Add("@Pagina", SqlDbType.Int).Value = pagina;
            Filtros(cmd, p);
        }, p.TipoRegistro != null, out capturados);
        var salida = ArmarLista(sets);
        salida["capturados"] = capturados;
        return salida;
    }

    // Con @OffsetMin la base suma los capturados (sql/62). Una base sin
    // sql/62 lo rechaza (8145: @OffsetMin no es parametro suyo): se repite sin el y la
    // lista sale solo con el Excel, avisando (capturados = false) en vez de
    // fallar entera.
    // conTipo: va @TipoRegistro (sql/63); sin esa migracion no hay a que
    // volver (los capturados sin filtrar serian otra respuesta): 501.
    private static List<List<Dictionary<string, object>>> ConCapturados(string proc, Action<SqlCommand> armar, bool conTipo, out bool capturados)
    {
        try
        {
            capturados = true;
            return IncidentesQueries.Ejecutar(proc, delegate (SqlCommand cmd)
            {
                armar(cmd);
                cmd.Parameters.Add("@OffsetMin", SqlDbType.Int).Value = (int)IncidentesContrato.DesfaseMexico().TotalMinutes;
            }, Fila);
        }
        catch (SqlException ex)
        {
            if (ex.Number != 8145) throw;
            if (conTipo) throw IncidentesContrato.SinSql63();
        }
        capturados = false;
        return IncidentesQueries.Ejecutar(proc, delegate (SqlCommand cmd) { armar(cmd); }, Fila);
    }

    // Solo los filtros con valores: asi una base sin sql/60 sigue
    // respondiendo (sin filtros elegidos, que es lo unico que el sitio
    // permite cuando la base no manda las opciones).
    private static void Filtros(SqlCommand cmd, PeriodoHistorico p)
    {
        if (p.TipoRegistro != null) cmd.Parameters.Add("@TipoRegistro", SqlDbType.VarChar, 12).Value = p.TipoRegistro;
        foreach (var c in CamposFiltro)
        {
            List<string> valores;
            if (!p.Valores.TryGetValue(c[0], out valores) || valores.Count == 0) continue;
            var tabla = new DataTable();
            tabla.Columns.Add("Valor", typeof(string));
            foreach (var v in valores) tabla.Rows.Add(v);
            var par = cmd.Parameters.Add(c[1], SqlDbType.Structured);
            par.TypeName = "inc.ValorTipo";
            par.Value = tabla;
        }
    }

    // Todo lo filtrado, para el Excel (sql/61): { registros, bitacora, total,
    // capturados }. null = base sin sql/61 (2812). verBitacora lo decide el
    // handler con el rol del servidor; la base tampoco la manda a los demas.
    public static Dictionary<string, object> Exportar(string actor, PeriodoHistorico p, bool verBitacora)
    {
        List<List<Dictionary<string, object>>> sets;
        bool capturados;
        try
        {
            sets = ConCapturados("inc.usp_Historico_Exportar", delegate (SqlCommand cmd)
            {
                IncidentesQueries.Actor(cmd, actor);
                cmd.Parameters.Add("@Desde", SqlDbType.Date).Value = p.Desde;
                cmd.Parameters.Add("@Hasta", SqlDbType.Date).Value = p.HastaExclusivo;
                cmd.Parameters.Add("@Texto", SqlDbType.NVarChar, 4000).Value = (object)p.Texto ?? DBNull.Value;
                Filtros(cmd, p);
            }, p.TipoRegistro != null, out capturados);
        }
        catch (SqlException ex)
        {
            if (ex.Number == 2812) return null;
            throw;
        }
        var salida = ArmarExportacion(sets, verBitacora);
        salida["capturados"] = capturados;
        return salida;
    }

    // Excel y capturados pueden repetir IncidenteId: la llave lleva Captura
    // (sin sql/62 no viene y todo es del Excel).
    private static string Llave(Dictionary<string, object> fila)
    {
        object c;
        var captura = fila.TryGetValue("Captura", out c) && c is bool && (bool)c;
        return (captura ? "C" : "X") + Convert.ToInt32(fila["IncidenteId"], CultureInfo.InvariantCulture).ToString(CultureInfo.InvariantCulture);
    }

    public static Dictionary<string, object> ArmarExportacion(List<List<Dictionary<string, object>>> sets, bool verBitacora)
    {
        var filas = sets.Count > 0 ? sets[0] : new List<Dictionary<string, object>>();
        var bitacora = new Dictionary<string, Dictionary<string, object>>();
        var entregada = verBitacora && sets.Count > 1;
        // Las columnas que trae la base: BitacoraIM hasta sql/68, Notificado desde sql/69, ReporteDireccion desde sql/70.
        var columnas = new List<string>();
        if (entregada)
        {
            foreach (var b in sets[1]) bitacora[Llave(b)] = b;
            if (sets[1].Count > 0)
                foreach (var campo in CamposBitacora) if (sets[1][0].ContainsKey(campo)) columnas.Add(campo);
        }
        foreach (var f in filas)
        {
            Dictionary<string, object> b;
            if (entregada)
            {
                bitacora.TryGetValue(Llave(f), out b);
                foreach (var campo in CamposBitacora) f.Remove(campo);
                foreach (var campo in columnas) f[campo] = b == null ? null : b[campo];
            }
            else foreach (var campo in CamposBitacora) f.Remove(campo);
            Proteger(f);
        }
        return new Dictionary<string, object> { { "registros", filas }, { "bitacora", entregada }, { "total", filas.Count } };
    }

    // { registro: {...}, tickets: [...], bitacora: bool }. Inexistente o
    // anulado: la base lanza 51620 (404). verBitacora: lo decide el handler
    // con el rol del servidor, nunca con algo del navegador.
    public static Dictionary<string, object> Detalle(string actor, int incidenteId, bool verBitacora)
    {
        var sets = IncidentesQueries.Ejecutar("inc.usp_Historico_Detalle", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@IncidenteId", SqlDbType.Int).Value = incidenteId;
        }, Fila);
        return ArmarDetalle(sets, verBitacora);
    }

    // Una fila: Activos, Criticos, Altos, Resueltos7, Resueltos30,
    // ResolucionMin. null = la base aun no tiene sql/58 (2812): la vista en
    // vivo sigue con los capturados y lo avisa, en vez de fallar entera.
    // ahoraMexico: el reloj del Excel (se asume hora de Mexico, ver arriba).
    public static Dictionary<string, object> Indicadores(string actor, DateTime ahoraMexico)
    {
        try
        {
            var sets = IncidentesQueries.Ejecutar("inc.usp_Historico_Indicadores", delegate (SqlCommand cmd)
            {
                IncidentesQueries.Actor(cmd, actor);
                cmd.Parameters.Add("@Ahora", SqlDbType.DateTime2).Value = new DateTime(ahoraMexico.Ticks - ahoraMexico.Ticks % TimeSpan.TicksPerSecond);
            }, Fila);
            return sets.Count > 0 && sets[0].Count > 0 ? sets[0][0] : null;
        }
        catch (SqlException ex)
        {
            if (ex.Number == 2812) return null;
            throw;
        }
    }

    public static readonly string[] IndicadoresSumados = { "Activos", "Criticos", "Altos", "Resueltos7" };

    // KPIs de la pestaña = capturados + Excel en los cuatro conteos.
    // Capturados y Excel quedan aparte para decir de donde sale cada numero;
    // ResolucionMin es solo del Excel (los capturados aun no guardan cuando se
    // resolvieron). excel null = sin sql/58: los conteos quedan como estaban.
    public static Dictionary<string, object> ConExcel(Dictionary<string, object> vivo, Dictionary<string, object> excel)
    {
        vivo = vivo ?? new Dictionary<string, object>();
        var salida = new Dictionary<string, object>(vivo);
        salida["Capturados"] = vivo;
        salida["Excel"] = excel;
        if (excel == null) return salida;
        foreach (var k in IndicadoresSumados) salida[k] = Entero(vivo, k) + Entero(excel, k);
        salida["ResolucionMin"] = excel.ContainsKey("ResolucionMin") ? excel["ResolucionMin"] : null;
        salida["Resueltos30"] = Entero(excel, "Resueltos30");
        return salida;
    }

    private static int Entero(Dictionary<string, object> d, string clave)
    {
        object v;
        return d != null && d.TryGetValue(clave, out v) && v != null ? Convert.ToInt32(v, CultureInfo.InvariantCulture) : 0;
    }

    public static Dictionary<string, object> ArmarLista(List<List<Dictionary<string, object>>> sets)
    {
        var filas = sets.Count > 0 ? sets[0] : new List<Dictionary<string, object>>();
        foreach (var f in filas) Proteger(f);
        return new Dictionary<string, object>
        {
            { "registros", filas },
            { "resumen", sets.Count > 1 && sets[1].Count > 0 ? sets[1][0] : new Dictionary<string, object>() },
            { "opciones", sets.Count > 2 ? Opciones(sets[2]) : null },
        };
    }

    // Tercer resultado (sql/60) -> { severidad: [{Valor, N}], estado: ..., tipo: ..., aplicacion: ... }.
    // null = base sin sql/60: el sitio no muestra los filtros.
    public static Dictionary<string, object> Opciones(List<Dictionary<string, object>> filas)
    {
        var salida = new Dictionary<string, object>();
        foreach (var c in CamposFiltro) salida[c[0]] = new List<Dictionary<string, object>>();
        foreach (var f in filas)
        {
            var c = Array.Find(CamposFiltro, x => x[2] == Convert.ToString(f["Campo"], CultureInfo.InvariantCulture));
            if (c == null) continue;
            ((List<Dictionary<string, object>>)salida[c[0]]).Add(new Dictionary<string, object> { { "Valor", f["Valor"] }, { "N", f["N"] } });
        }
        return salida;
    }

    // sets: registro, tickets, la bitacora (sql/57; solo para el equipo) y,
    // desde sql/69, los cambios hechos desde el sitio. bitacora = true solo si
    // de verdad llegaron las observaciones: la interfaz no muestra "vacio"
    // donde en realidad no hubo permiso.
    public static Dictionary<string, object> ArmarDetalle(List<List<Dictionary<string, object>>> sets, bool verBitacora)
    {
        if (sets.Count == 0 || sets[0].Count == 0) throw new IncidentesError(404, "NoEncontrado", "El registro no existe.");
        var registro = sets[0][0];
        var tickets = sets.Count > 1 ? sets[1] : new List<Dictionary<string, object>>();
        if (verBitacora && sets.Count > 2 && sets[2].Count > 0)
            foreach (var campo in CamposBitacora)
                if (sets[2][0].ContainsKey(campo)) registro[campo] = sets[2][0][campo];
        var entregada = verBitacora && registro.ContainsKey("Observaciones");
        if (!verBitacora) foreach (var campo in CamposBitacora) registro.Remove(campo);
        var cambios = sets.Count > 3 ? sets[3] : new List<Dictionary<string, object>>();
        // La base ya no manda los cambios de bitacora a quien no es equipo; se
        // repite aqui por la misma razon que arriba.
        if (!verBitacora) cambios.RemoveAll(c => { var k = Convert.ToString(c["Campo"], CultureInfo.InvariantCulture); return k == "OBSERVACIONES" || k == "NOTIFICADO"; });
        if (!verBitacora) { registro.Remove("PuedeEditar"); registro.Remove("VersionEdicion"); }
        Proteger(registro);
        foreach (var t in tickets) Proteger(t);
        foreach (var c in cambios) Proteger(c);
        return new Dictionary<string, object>
        {
            { "registro", registro }, { "tickets", tickets }, { "bitacora", entregada },
            { "cambios", cambios }, { "editable", verBitacora && registro.ContainsKey("VersionEdicion") },
        };
    }

    // Tapa toda la fila (tambien la lista: Tienda, Categoria... vienen del
    // Excel) y recorta lo que no cabria en el JSON. Una excepcion que no sea
    // de tiempo se propaga: el handler responde 500 sin datos.
    private static void Proteger(Dictionary<string, object> fila)
    {
        var sinRevisar = Tapar(fila);
        var recortados = new List<string>();
        foreach (var clave in new List<string>(fila.Keys))
        {
            var s = fila[clave] as string;
            if (s == null || s.Length <= MaxTextoCampo) continue;
            fila[clave] = s.Substring(0, MaxTextoCampo);
            recortados.Add(clave);
        }
        if (sinRevisar != null && sinRevisar.Count > 0) fila["SinRevisar"] = sinRevisar;
        if (recortados.Count > 0) fila["Recortados"] = recortados;
    }

    public static Dictionary<string, object> Fila(IDataRecord reader)
    {
        var fila = new Dictionary<string, object>();
        for (int i = 0; i < reader.FieldCount; i++) fila[reader.GetName(i)] = Valor(reader.GetValue(i));
        return fila;
    }

    public static object Valor(object valor)
    {
        if (valor == null || valor is DBNull) return null;
        if (valor is DateTime) return ((DateTime)valor).ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture);
        if (valor is TimeSpan) return ((TimeSpan)valor).ToString("hh\\:mm\\:ss", CultureInfo.InvariantCulture);
        // VersionEdicion (sql/69): la huella va y vuelve como texto.
        if (valor is byte[]) return IncidentesContrato.VersionTexto(valor);
        return valor;
    }
}
