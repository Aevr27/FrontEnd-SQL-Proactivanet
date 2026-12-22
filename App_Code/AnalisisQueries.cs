// App_Code/AnalisisQueries.cs
//
// Pestaña "Analisis de servicios" (sitio/analisis/). Lee los dos
// procedimientos de 47_analisis_servicios.sql y los entrega como los quiere
// analisis.js: cada bloque como {columnas, filas}, con los valores en texto.
// El analisis -motivo, SLA, sitios, quincena...- lo hace el navegador con el
// mismo motor de la pagina de claude.ai (analisis/motor.js).
//
// Solo lectura: dos EXEC de procedimientos de lectura.
//
// Los textos (descripcion, solucion) SI viajan al navegador: la pestaña los
// muestra y el Excel los lleva (decision del dueno, 2026-10-06; el tablero
// solo se ve dentro de los EV).

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Diagnostics;
using System.Globalization;
using System.Text.RegularExpressions;

// Un error de la peticion (servicio o fechas mal puestos): el handler lo
// devuelve como 400 con su mensaje tal cual.
public class AnalisisSolicitudInvalida : Exception
{
    public AnalisisSolicitudInvalida(string mensaje) : base(mensaje) { }
}

// Los tiempos de una peticion de analisis.ashx, paso por paso, para la
// cabecera Server-Timing (DevTools > Network > Timing, y la pestaña los
// lee en TableroAnalisisModulo.medicion()). Solo mide: no cambia la respuesta.
public class AnalisisMedicion
{
    private readonly List<string> partes = new List<string>();
    private long antes;

    // El tiempo del paso es desde el paso anterior (o desde que arranco el reloj).
    public void Anotar(string paso, Stopwatch reloj, int filas, long caracteres)
    {
        long ahora = reloj.ElapsedTicks;
        double ms = (ahora - antes) * 1000.0 / Stopwatch.Frequency;
        antes = ahora;
        string p = paso + ";dur=" + ms.ToString("0.0", CultureInfo.InvariantCulture);
        if (filas >= 0)
            p += ";desc=\"" + filas + " filas, " +
                 (caracteres / 1048576.0).ToString("0.00", CultureInfo.InvariantCulture) + " M caracteres\"";
        partes.Add(p);
    }

    // Un paso medido aparte, con su propio reloj.
    public void Anotar(string paso, TimeSpan duracion)
    {
        partes.Add(paso + ";dur=" + duracion.TotalMilliseconds.ToString("0.0", CultureInfo.InvariantCulture));
    }

    public string ServerTiming() { return string.Join(", ", partes); }
}

public static class AnalisisQueries
{
    // Un servicio grande en un año con sus textos tarda; mas que los 30 s por
    // omision de SqlCommand.
    public const int TIMEOUT_SEGUNDOS = 180;

    // El mismo tope que usp_Analisis_Datos.
    public const int MAX_DIAS = 400;

    // Sin "desde": los ultimos seis meses, contando el mes en curso.
    public const int MESES_POR_OMISION = 6;

    // El orden en que usp_Analisis_Datos devuelve sus bloques.
    public static readonly string[] BLOQUES =
        { "parametros", "reglas", "rutas", "grupos", "fuera", "tickets", "textos", "historial" };

    private static readonly Regex CLAVE = new Regex("^[a-z0-9_-]{1,40}$");

    public static List<Dictionary<string, object>> Servicios()
    {
        return Servicios(DashboardDb.CadenaConexion());
    }

    public static List<Dictionary<string, object>> Servicios(string cadena)
    {
        var filas = new List<Dictionary<string, object>>();
        using (var cn = new SqlConnection(cadena))
        using (var cmd = new SqlCommand("dbo.usp_Analisis_Servicios", cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            cmd.CommandTimeout = 30;
            cn.Open();
            using (var r = cmd.ExecuteReader())
                while (r.Read()) filas.Add(SqlRowMapper.Fila(r));
        }
        return filas;
    }

    public static string Servicio(string valor)
    {
        var s = (valor ?? "").Trim();
        if (!CLAVE.IsMatch(s))
            throw new AnalisisSolicitudInvalida("El servicio va como su clave: minusculas, numeros, - o _.");
        return s;
    }

    // desde y hasta llegan como aaaa-mm-dd; hasta es el ULTIMO dia incluido. Sale
    // hastaExcluido, el dia siguiente, que es lo que espera el procedimiento.
    public static void Periodo(string desdeTxt, string hastaTxt, DateTime hoy,
                               out DateTime desde, out DateTime hastaExcluido)
    {
        DateTime hasta = string.IsNullOrWhiteSpace(hastaTxt) ? hoy.Date : Dia(hastaTxt, "hasta");
        desde = string.IsNullOrWhiteSpace(desdeTxt)
            ? new DateTime(hoy.Year, hoy.Month, 1).AddMonths(-(MESES_POR_OMISION - 1))
            : Dia(desdeTxt, "desde");
        hastaExcluido = hasta.AddDays(1);
        if (desde >= hastaExcluido)
            throw new AnalisisSolicitudInvalida("La fecha desde tiene que ser antes que la fecha hasta.");
        if ((hastaExcluido - desde).TotalDays > MAX_DIAS)
            throw new AnalisisSolicitudInvalida("El periodo pasa de " + MAX_DIAS + " dias: escoge uno mas corto.");
    }

    private static DateTime Dia(string texto, string nombre)
    {
        DateTime d;
        if (!DateTime.TryParseExact(texto.Trim(), "yyyy-MM-dd", CultureInfo.InvariantCulture,
                                    DateTimeStyles.None, out d))
            throw new AnalisisSolicitudInvalida("La fecha " + nombre + " va como aaaa-mm-dd.");
        return d;
    }

    public static Dictionary<string, object> Datos(string servicio, DateTime desde, DateTime hastaExcluido)
    {
        return Datos(DashboardDb.CadenaConexion(), servicio, desde, hastaExcluido);
    }

    public static Dictionary<string, object> Datos(string servicio, DateTime desde, DateTime hastaExcluido,
                                                   AnalisisMedicion medicion)
    {
        return Datos(DashboardDb.CadenaConexion(), servicio, desde, hastaExcluido, medicion);
    }

    public static Dictionary<string, object> Datos(string cadena, string servicio, DateTime desde,
                                                   DateTime hastaExcluido)
    {
        return Datos(cadena, servicio, desde, hastaExcluido, null);
    }

    // medicion (opcional): lo que tardo abrir la conexion y cada bloque, con
    // sus filas. Los bloques salen del procedimiento conforme los calcula, asi
    // que el tiempo de un bloque es el del SQL que lo arma mas leerlo.
    public static Dictionary<string, object> Datos(string cadena, string servicio, DateTime desde,
                                                   DateTime hastaExcluido, AnalisisMedicion medicion)
    {
        var bloques = new Dictionary<string, object>();
        var reloj = Stopwatch.StartNew();
        int k = 0;
        using (var cn = new SqlConnection(cadena))
        using (var cmd = new SqlCommand("dbo.usp_Analisis_Datos", cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            cmd.CommandTimeout = TIMEOUT_SEGUNDOS;
            cmd.Parameters.Add("@Servicio", SqlDbType.VarChar, 40).Value = servicio;
            cmd.Parameters.Add("@Desde", SqlDbType.Date).Value = desde.Date;
            cmd.Parameters.Add("@Hasta", SqlDbType.Date).Value = hastaExcluido.Date;
            cn.Open();
            if (medicion != null) medicion.Anotar("sql-abrir", reloj, -1, -1);
            try
            {
                using (var r = cmd.ExecuteReader())
                {
                    do
                    {
                        long caracteres;
                        var bloque = Leer(r, out caracteres);
                        string nombre = k < BLOQUES.Length ? BLOQUES[k] : "extra" + k;
                        if (k < BLOQUES.Length) bloques[BLOQUES[k]] = bloque;
                        if (medicion != null)
                            medicion.Anotar("sql-" + nombre, reloj, ((List<object[]>)bloque["filas"]).Count, caracteres);
                        k++;
                    } while (r.NextResult());
                }
            }
            catch (SqlException ex)
            {
                // Los RAISERROR del procedimiento (servicio que no existe, periodo
                // invalido) son mensajes nuestros: se devuelven como 400.
                if (ex.Number == 50000) throw new AnalisisSolicitudInvalida(ex.Message);
                throw;
            }
        }
        if (k != BLOQUES.Length)
            throw new InvalidOperationException(
                "usp_Analisis_Datos devolvio " + k + " bloques y se esperaban " + BLOQUES.Length +
                ": la version de la base no es la del repositorio (47_analisis_servicios.sql).");
        return bloques;
    }

    // Modo Autonomo tiene su propia vista: sus datos no son tickets por ruta sino
    // los eventos de los incident managers y los incidentes que no les llegan,
    // ya clasificados en la base (crit). Ver 97_analisis_modo_autonomo.sql.
    public const string SERVICIO_MODO_AUTONOMO = "modo_autonomo";

    // El orden en que usp_Analisis_ModoAutonomo devuelve sus bloques.
    public static readonly string[] BLOQUES_MODO_AUTONOMO = { "parametros", "eventos", "incidentes" };

    public static Dictionary<string, object> ModoAutonomo(DateTime desde, DateTime hastaExcluido)
    {
        return ModoAutonomo(DashboardDb.CadenaConexion(), desde, hastaExcluido);
    }

    // El procedimiento no se sabe si revisa dbo.AnalisisServicio.Activo (97 no
    // esta en este repositorio). Se exige aqui, con la misma lista que ve la
    // pestaña (usp_Analisis_Servicios, solo Activo = 1): apagar la fila
    // apaga tambien la peticion directa, como pasa con usp_Analisis_Datos.
    public static bool ModoAutonomoActivo(string cadena)
    {
        return ModoAutonomoEnLista(Servicios(cadena));
    }

    public static bool ModoAutonomoEnLista(List<Dictionary<string, object>> servicios)
    {
        return EnLista(servicios, SERVICIO_MODO_AUTONOMO);
    }

    public static bool EnLista(List<Dictionary<string, object>> servicios, string servicio)
    {
        foreach (var s in servicios ?? new List<Dictionary<string, object>>())
        {
            object clave;
            if (s.TryGetValue("Servicio", out clave) && servicio.Equals(clave as string))
                return true;
        }
        return false;
    }

    public static Dictionary<string, object> ModoAutonomo(string cadena, DateTime desde, DateTime hastaExcluido)
    {
        if (!ModoAutonomoActivo(cadena))
            throw new AnalisisSolicitudInvalida("El servicio \"" + SERVICIO_MODO_AUTONOMO + "\" no existe o no esta activo.");
        var bloques = new Dictionary<string, object>();
        int k = 0;
        using (var cn = new SqlConnection(cadena))
        using (var cmd = new SqlCommand("dbo.usp_Analisis_ModoAutonomo", cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            cmd.CommandTimeout = 60;
            cmd.Parameters.Add("@Desde", SqlDbType.Date).Value = desde.Date;
            cmd.Parameters.Add("@Hasta", SqlDbType.Date).Value = hastaExcluido.Date;
            cn.Open();
            try
            {
                using (var r = cmd.ExecuteReader())
                {
                    do
                    {
                        long caracteres;
                        var bloque = Leer(r, out caracteres);
                        if (k < BLOQUES_MODO_AUTONOMO.Length) bloques[BLOQUES_MODO_AUTONOMO[k]] = bloque;
                        k++;
                    } while (r.NextResult());
                }
            }
            catch (SqlException ex)
            {
                if (ex.Number == 50000) throw new AnalisisSolicitudInvalida(ex.Message);
                throw;
            }
        }
        if (k != BLOQUES_MODO_AUTONOMO.Length)
            throw new InvalidOperationException(
                "usp_Analisis_ModoAutonomo devolvio " + k + " bloques y se esperaban " + BLOQUES_MODO_AUTONOMO.Length +
                ": falta correr 97_analisis_modo_autonomo.sql.");
        return bloques;
    }

    // El servidor de la tienda (98_caidas_servidor.sql, 2026-11-23): las fallas del
    // servidor (Portal de Indicadores) cruzadas con Modo Autonomo en los dos sentidos.
    // Nunca tumba la vista de Modo Autonomo: sin el 98, sin permiso o sin ninguna carga
    // del portal devuelve { disponible: false, motivo } y la hoja lo dice.
    public static readonly string[] BLOQUES_MA_SERVIDOR = { "parametros", "fallas", "modoautonomo", "servidores", "causas" };

    public static Dictionary<string, object> ModoAutonomoServidor(DateTime desde, DateTime hastaExcluido)
    {
        return ModoAutonomoServidor(DashboardDb.CadenaConexion(), desde, hastaExcluido);
    }

    public static Dictionary<string, object> ModoAutonomoServidor(string cadena, DateTime desde, DateTime hastaExcluido)
    {
        var bloques = new Dictionary<string, object>();
        int k = 0;
        using (var cn = new SqlConnection(cadena))
        {
            cn.Open();
            using (var q = new SqlCommand("SELECT OBJECT_ID(N'dbo.usp_Analisis_ModoAutonomoServidor', N'P')", cn))
            {
                object o = q.ExecuteScalar();
                if (o == null || o is DBNull)
                    return NoDisponible("falta correr 98_caidas_servidor.sql en la base (o el permiso para usarlo)");
            }
            using (var cmd = new SqlCommand("dbo.usp_Analisis_ModoAutonomoServidor", cn))
            {
                cmd.CommandType = CommandType.StoredProcedure;
                cmd.CommandTimeout = 60;
                cmd.Parameters.Add("@Desde", SqlDbType.Date).Value = desde.Date;
                cmd.Parameters.Add("@Hasta", SqlDbType.Date).Value = hastaExcluido.Date;
                try
                {
                    using (var r = cmd.ExecuteReader())
                    {
                        do
                        {
                            long caracteres;
                            var bloque = Leer(r, out caracteres);
                            if (k < BLOQUES_MA_SERVIDOR.Length) bloques[BLOQUES_MA_SERVIDOR[k]] = bloque;
                            k++;
                        } while (r.NextResult());
                    }
                }
                catch (SqlException ex)
                {
                    if (ex.Number == 50000) throw new AnalisisSolicitudInvalida(ex.Message);
                    DashboardHandler.Registrar("analisis.ashx (servidor)", ex);
                    return NoDisponible("no se pudo leer de la base");
                }
            }
        }
        if (k != BLOQUES_MA_SERVIDOR.Length)
            return NoDisponible("el procedimiento devolvio " + k + " bloques: correr de nuevo 98_caidas_servidor.sql");
        // Sin ninguna carga del portal no hay nada que mostrar.
        var par = (Dictionary<string, object>)bloques["parametros"];
        bool hayLectura = false;
        foreach (object[] f in (List<object[]>)par["filas"])
            if ((string)f[0] == "UltimaLecturaPortal" && f[1] != null) hayLectura = true;
        if (!hayLectura)
            return NoDisponible("el Portal de Indicadores todavia no se ha cargado a la base");
        return new Dictionary<string, object> { { "disponible", true }, { "bloques", bloques } };
    }

    private static Dictionary<string, object> NoDisponible(string motivo)
    {
        return new Dictionary<string, object> { { "disponible", false }, { "motivo", motivo } };
    }

    // El eHUB (pasarela de pagos) tambien tiene su propia vista: los eventos que clasifica
    // y guarda ehub.usp_Recalcular (pago_servicios_ehub/106_ehub.sql, una vez al dia).
    public const string SERVICIO_EHUB = "ehub";

    public static readonly string[] BLOQUES_EHUB = { "parametros", "eventos", "problems" };

    // El lado (Soriana, banco o proveedor...) que no han capturado los Incident managers es
    // una lectura del texto, y la pestaña la ven todos: no sale del servidor (decision del
    // dueno, 2026-12-22). Con true se ven las causas tecnicas sin nombrar el lado y las que
    // apuntan a un banco o proveedor salen "Por confirmar"; con false, ninguna causa se ve
    // hasta que se captura la atribucion.
    public const bool EHUB_CAUSAS_TECNICAS = true;
    public const string EHUB_POR_CONFIRMAR = "Por confirmar";
    public const string EHUB_LADO_SIN_CONFIRMAR = "Sin confirmar";

    private static readonly string[] EHUB_PARAMETROS =
        { "UltimoCalculo", "UltimoCalculoDesde", "UltimoIntento", "UltimoIntentoEstado" };

    // Lo unico que viaja de cada evento. Lo que el 106 traiga de mas (indicio, tema, de donde
    // sale el nivel, la categoria del IM...) delata el lado: no se agrega sin revisarlo.
    private static readonly string[] EHUB_EVENTO =
        { "Clave", "Fuente", "Inicio", "Minutos", "MinutosDe", "Mes", "Clase", "Parte", "Causa", "Detalle", "Lado", "LadoDe",
          "QuePaso", "Severidad", "Aplicacion", "Emisor", "Tickets", "Tiendas", "TicketPadre", "Problem", "Capturado",
          "Transacciones", "Sla", "Rca", "Doble" };

    public static Dictionary<string, object> Ehub(DateTime desde, DateTime hastaExcluido)
    {
        return Ehub(DashboardDb.CadenaConexion(), desde, hastaExcluido);
    }

    public static Dictionary<string, object> Ehub(string cadena, DateTime desde, DateTime hastaExcluido)
    {
        if (!EnLista(Servicios(cadena), SERVICIO_EHUB))
            throw new AnalisisSolicitudInvalida("El servicio \"" + SERVICIO_EHUB + "\" no existe o no esta activo.");
        var bloques = new Dictionary<string, object>();
        int k = 0;
        using (var cn = new SqlConnection(cadena))
        using (var cmd = new SqlCommand("dbo.usp_Analisis_Ehub", cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            cmd.CommandTimeout = 60;
            cmd.Parameters.Add("@Desde", SqlDbType.Date).Value = desde.Date;
            cmd.Parameters.Add("@Hasta", SqlDbType.Date).Value = hastaExcluido.Date;
            // Sin los textos de los IMs: son para el correo.
            cmd.Parameters.Add("@Textos", SqlDbType.Bit).Value = false;
            cn.Open();
            using (var r = cmd.ExecuteReader())
            {
                do
                {
                    long caracteres;
                    var bloque = Leer(r, out caracteres);
                    if (k < BLOQUES_EHUB.Length) bloques[BLOQUES_EHUB[k]] = bloque;
                    k++;
                } while (r.NextResult());
            }
        }
        if (k != BLOQUES_EHUB.Length)
            throw new InvalidOperationException(
                "usp_Analisis_Ehub devolvio " + k + " bloques y se esperaban " + BLOQUES_EHUB.Length +
                ": la version de la base no es la del repositorio (106_ehub.sql).");
        return EhubPublico(bloques);
    }

    // De lo que devuelve la base a lo que puede ver cualquiera del tablero.
    public static Dictionary<string, object> EhubPublico(Dictionary<string, object> bloques)
    {
        var parametros = new List<object[]>();
        foreach (var p in Filas(bloques["parametros"]))
            if (Array.IndexOf(EHUB_PARAMETROS, p["Clave"]) >= 0) parametros.Add(new object[] { p["Clave"], p["Valor"] });

        var eventos = new List<object[]>();
        foreach (var e in Filas(bloques["eventos"]))
        {
            EventoEhubPublico(e);
            var f = new object[EHUB_EVENTO.Length];
            for (int i = 0; i < f.Length; i++) { string v; f[i] = e.TryGetValue(EHUB_EVENTO[i], out v) ? v : null; }
            eventos.Add(f);
        }
        return new Dictionary<string, object>
        {
            { "parametros", Bloque(new[] { "Clave", "Valor" }, parametros) },
            { "eventos", Bloque(EHUB_EVENTO, eventos) },
            { "problems", bloques["problems"] },
        };
    }

    private static void EventoEhubPublico(Dictionary<string, string> e)
    {
        string tema = De(e, "Tema"), lado = De(e, "Lado");
        // Las dos que salen de inc.IncidenteCausa (106, LadoDe); lo demas es lectura del texto.
        bool capturado = De(e, "LadoDe") == "Confirmada" || De(e, "LadoDe") == "Capturada";
        bool causa;
        switch (tema)
        {
            case "F5": case "MIG": case "CAM": case "INF": case "OTRA":
                causa = capturado || EHUB_CAUSAS_TECNICAS; break;
            case "PROV":
                // Si lo capturado dice que fue Soriana, "banco o proveedor" era la lectura equivocada.
                causa = capturado && lado != "Soriana"; break;
            case "PICO": case "AVISO":
                causa = true; break;
            default:
                causa = false; break;
        }
        // "Sin detalle" y banco o proveedor salen con el mismo nombre a proposito: con otro,
        // lo que queda "por confirmar" diria que fue el proveedor.
        e["Causa"] = causa ? SinLado(tema == "CAM" ? "Cambio o mantenimiento" : De(e, "Nivel2")) : EHUB_POR_CONFIRMAR;
        e["Detalle"] = causa ? SinLado(De(e, "Nivel3")) : null;
        if (!capturado)
        {
            e["Lado"] = EHUB_LADO_SIN_CONFIRMAR;
            e["LadoDe"] = null;
            e["QuePaso"] = null;
            // El SLA y el RCA son del proveedor: traerlos ya dice de quien fue.
            e["Sla"] = null;
            e["Rca"] = null;
        }
        e["Capturado"] = De(e, "Capturado") == "True" ? "1" : "0";
        e["Doble"] = string.IsNullOrEmpty(De(e, "PosibleDobleDe")) ? "0" : "1";
    }

    // El catalogo del 106 nombra a Soriana en "Otro cambio de Soriana".
    private static string SinLado(string texto)
    {
        return texto == null ? null : texto.Replace(" de Soriana", "");
    }

    private static string De(Dictionary<string, string> f, string columna)
    {
        string v;
        return f.TryGetValue(columna, out v) ? v : null;
    }

    private static List<Dictionary<string, string>> Filas(object bloque)
    {
        var b = (Dictionary<string, object>)bloque;
        var columnas = (List<string>)b["columnas"];
        var salida = new List<Dictionary<string, string>>();
        foreach (object[] f in (List<object[]>)b["filas"])
        {
            var d = new Dictionary<string, string>();
            for (int i = 0; i < columnas.Count; i++) d[columnas[i]] = (string)f[i];
            salida.Add(d);
        }
        return salida;
    }

    private static Dictionary<string, object> Bloque(string[] columnas, List<object[]> filas)
    {
        return new Dictionary<string, object> { { "columnas", new List<string>(columnas) }, { "filas", filas } };
    }

    // caracteres: lo que suman los valores del bloque, para saber cual pesa en
    // el JSON (sin contar comillas ni comas).
    private static Dictionary<string, object> Leer(SqlDataReader r, out long caracteres)
    {
        var columnas = new List<string>();
        for (int i = 0; i < r.FieldCount; i++) columnas.Add(r.GetName(i));
        var filas = new List<object[]>();
        caracteres = 0;
        while (r.Read())
        {
            var f = new object[r.FieldCount];
            for (int i = 0; i < r.FieldCount; i++)
            {
                string v = r.IsDBNull(i) ? null : Texto(r.GetValue(i));
                if (v != null) caracteres += v.Length;
                f[i] = v;
            }
            filas.Add(f);
        }
        return new Dictionary<string, object> { { "columnas", columnas }, { "filas", filas } };
    }

    // Todo como texto, igual que en la salida del 45: el motor lo lee igual.
    private static string Texto(object v)
    {
        if (v is DateTime) return ((DateTime)v).ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture);
        var f = v as IFormattable;
        return f != null ? f.ToString(null, CultureInfo.InvariantCulture) : v.ToString();
    }
}
