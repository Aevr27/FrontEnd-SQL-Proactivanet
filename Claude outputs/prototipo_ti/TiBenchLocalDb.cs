// TiBenchLocalDb.cs - banco DESECHABLE (LocalDB) para la lectura TI a TI de una
// pasada (ExperienciaQueries.ConsultaTIaTI) y la lectura combinada SLOT+MES de
// la pestana principal (propuesta, no cableada). Nunca toca QA.
//
// Base: prototipo_slot/fixture_esquema.sql + fixture_datos.sql (replica de QA,
// 1,072,297 tickets) + replicas de vw_TicketsMesBase / vw_TBMesCAT (texto de QA
// NO verificado) + datos de TI a TI inyectados (S-Servicios TI, permisos, OAT,
// tiendas con y sin "\").
//
// 1. equivalencia exacta: TI ORIGINAL (las dos consultas de antes, texto
//    copiado aqui) = TI NUEVA; COMBINADA = COMPLETA + vw_TBMesCAT.
// 2. benchmark alternado (elapsed, CPU y lecturas de sys.dm_exec_sessions).
// 3. motivo de plan serial (NonParallelPlanReason) y DOP de cada consulta.
// 4. ClaveTicket sin UDF: se rehace la columna calculada con una expresion
//    inline y se repiten 2 y 3, para medir cuanto vale el paralelismo.
//
// Compilar (desde la raiz del repo):
//   csc /nologo /codepage:65001 /out:<scratch>\TiBench.exe /r:System.dll /r:System.Core.dll /r:System.Data.dll
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll
//       App_Code\*.cs "Claude outputs\prototipo_ti\TiBenchLocalDb.cs"
//   TiBench.exe "Claude outputs\prototipo_slot" [reps] [anio]
//   TiBench.exe --preparar "Claude outputs\prototipo_slot" <base> <tickets>   (deja la base: para probar los .sql de QA; borrarla a mano)
//   TiBench.exe --qa "Claude outputs\prototipo_ti\qa_ti_plantilla.sql" sql\diag\qa_equivalencia_ti_a_ti.sql
using System;
using System.Collections.Generic;
using System.Data.SqlClient;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;

public static class TiBenchLocalDb
{
    const string Instancia = @"(localdb)\MSSQLLocalDB";
    static int fallos;
    static int anio;

    static SqlConnection Abrir(string db)
    {
        var cn = new SqlConnection("Server=" + Instancia + ";Integrated Security=true;Database=" + db + ";Pooling=false;");
        cn.Open();
        return cn;
    }

    static void Exec(SqlConnection cn, string sql)
    {
        foreach (var lote in Regex.Split(sql.Replace("\r\n", "\n"), @"^[ \t]*GO[ \t]*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
        {
            if (lote.Trim().Length == 0) continue;
            using (var c = new SqlCommand(lote, cn)) { c.CommandTimeout = 1200; c.ExecuteNonQuery(); }
        }
    }

    static object Escalar(SqlConnection cn, string sql)
    {
        using (var c = new SqlCommand(sql, cn)) { c.CommandTimeout = 600; return c.ExecuteScalar(); }
    }

    static void Chk(string caso, string esperado, string obtenido)
    {
        bool ok = esperado == obtenido;
        if (!ok) fallos++;
        Console.WriteLine((ok ? "PASS  " : "FALLA ") + caso + (ok ? "" : "\n      esperado=" + Corta(esperado) + "\n      obtenido=" + Corta(obtenido)));
    }

    static string Corta(string s) { return s.Length > 600 ? s.Substring(0, 600) + "..." : s; }
    static void Info(string s) { Console.WriteLine("INFO  " + s); }

    // ---- las replicas que faltan en fixture_esquema.sql ----
    const string MES = @"
CREATE VIEW dbo.vw_TicketsMesBase AS
SELECT t.CodigoTicket, t.FechaRegistro, Anio = YEAR(t.FechaRegistro), Mes = MONTH(t.FechaRegistro),
    CategoriaV2 = dbo.fn_NormalizaCategoria(t.Categoria), C1 = dbo.fn_CategoriaC1(t.Categoria), C1C2 = dbo.fn_CategoriaC1C2(t.Categoria),
    Aplica = CONVERT(NVARCHAR(2), N'Si'),
    TipoRelacion = ISNULL(NULLIF(LTRIM(RTRIM(t.TipoRelacion)), N''), N'Sin tipo relacion'),
    TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo'),
    t.Estado, t.Grupo
FROM dbo.vw_Tickets AS t
WHERE t.FechaRegistro IS NOT NULL;
GO
CREATE VIEW dbo.vw_TBMesCAT AS
SELECT b.Anio, b.Mes, [Categoria V2] = b.CategoriaV2, b.Aplica, [Tipo relación] = b.TipoRelacion,
    [Incidencia] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END), 0),
    [Petición de Servicio] = NULLIF(SUM(CASE WHEN b.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END), 0),
    [SorIA Peticiones] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END), 0),
    [SorIA Incidentes] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END), 0),
    [Total general] = COUNT_BIG(*)
FROM dbo.vw_TicketsMesBase AS b
GROUP BY b.Anio, b.Mes, b.CategoriaV2, b.Aplica, b.TipoRelacion;";

    // TI a TI en ~1/3 de los tickets: categorias de S-Servicios TI y de permisos
    // (con grafias que solo la CI_AI junta), clientes OAT con y sin mayusculas o
    // NULL, y tiendas de cada regla.
    const string TI = @"
UPDATE t SET
  Categoria = CASE (x.k / 3) % 9
      WHEN 0 THEN N'/S-Servicios TI/Sub ' + CAST(x.k % 7 AS NVARCHAR(10)) + N'/Hoja'
      WHEN 1 THEN N'/S-Acceso Aplicaciones - Permisos/App ' + CAST(x.k % 5 AS NVARCHAR(10))
      WHEN 2 THEN N'  /s-servicios ti /Mayus'
      WHEN 3 THEN N'/S-Servicíos TI/Acento'
      ELSE t.Categoria END,
  Cliente = CASE x.k % 5 WHEN 0 THEN N'OAT' WHEN 1 THEN N'Cliente oat Norte' WHEN 2 THEN NULL WHEN 3 THEN N'OÁT acento' ELSE t.Cliente END,
  Tienda = CASE x.k % 7 WHEN 0 THEN N'123 Centro' WHEN 1 THEN N'City Club Norte' WHEN 2 THEN N'DOMINIO\usuario12'
                        WHEN 3 THEN N'Cad 5' WHEN 4 THEN N'Oficina' WHEN 5 THEN NULL ELSE N'Cedis Sur' END
FROM dbo.Tickets AS t
CROSS APPLY (SELECT k = TRY_CAST(SUBSTRING(t.CodigoTicket, 2, 20) AS INT)) AS x
WHERE t.CodigoTicket LIKE N'T%' AND x.k % 3 = 0;";

    // ---- TI a TI de antes (ExperienciaTIaTI.ConsultaTIaTI hasta bf527b7), texto copiado ----
    static string TiOriginal(SqlCommand cmd, bool porMes)
    {
        string clase = TicketTIaTI.Clase(cmd, "b.TipoTicket", "b.C1", "t.Cliente", "t.Tienda");
        string periodo = porMes ? "b.Mes" : "b.Slot";
        return
            "SELECT Periodo = " + periodo + ", Llave = b.CategoriaV2, Ti = COUNT_BIG(*), " +
            "       TiPermisos = SUM(CASE WHEN x.Clase = " + TicketTIaTI.EsDePermisos + " THEN 1 ELSE 0 END) " +
            "FROM " + (porMes ? "dbo.vw_TicketsMesBase" : "dbo.vw_TicketsSlotsBase") + " AS b " +
            "INNER JOIN dbo.Tickets AS t ON t.CodigoTicket = b.CodigoTicket " +
            "CROSS APPLY (SELECT Clase = " + clase + ") AS x " +
            "WHERE x.Clase <> " + TicketTIaTI.NoEs + (porMes ? " AND b.Anio = @anio" : "") + " " +
            "GROUP BY " + periodo + ", b.CategoriaV2";
    }

    // ---- lectura principal: la de hoy (COMPLETA + vista de mes) y la combinada ----
    static string LecturaSlotCat()
    {
        return (string)typeof(ExperienciaQueries).GetField("LECTURA_SLOT_CAT", BindingFlags.NonPublic | BindingFlags.Static).GetRawConstantValue();
    }

    const string MES_VISTA =
        "SELECT Periodo = Mes, Llave = [Categoria V2], Inc = SUM(ISNULL([Incidencia], 0)), SorInc = SUM(ISNULL([SorIA Incidentes], 0)), " +
        "Pet = SUM(ISNULL([Petición de Servicio], 0)), SorPet = SUM(ISNULL([SorIA Peticiones], 0)), Total = SUM([Total general]) " +
        "FROM dbo.vw_TBMesCAT WHERE Anio = @anio GROUP BY Mes, [Categoria V2]";

    // PROPUESTA (no cableada): SLOT y mes del año en una sola pasada por
    // vw_Tickets. El SLOT cuenta solo filas que pasan el WHERE de
    // vw_TicketsSlotsBase (EnSlot = 1); el mes, todas las del año (replica de
    // vw_TicketsMesBase: solo FechaRegistro IS NOT NULL -sin verificar en QA-).
    public const string COMBINADA =
        "SELECT EsMes = GROUPING(g.Slot), Periodo = CASE WHEN GROUPING(g.Slot) = 0 THEN g.Slot ELSE g.Mes END, Llave = g.Llave, " +
        "       Inc = SUM(g.Inc), SorInc = SUM(g.SorInc), Pet = SUM(g.Pet), SorPet = SUM(g.SorPet), Total = SUM(g.Total) " +
        "FROM (SELECT c.Slot, c.Mes, c.EnSlot, Llave = dbo.fn_NormalizaCategoria(c.Categoria COLLATE DATABASE_DEFAULT), " +
        "             c.Inc, c.SorInc, c.Pet, c.SorPet, c.Total " +
        "      FROM (SELECT t.Slot, Mes = CASE WHEN YEAR(t.FechaRegistro) = @anio THEN MONTH(t.FechaRegistro) END, " +
        "                   EnSlot = CASE WHEN t.Slot IS NOT NULL AND NOT (t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes') " +
        "                                 AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart' AND t.Estado <> 'Rechazada') THEN 1 ELSE 0 END, " +
        "                   Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2, " +
        "                   Inc = SUM(CASE WHEN x.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END), " +
        "                   SorInc = SUM(CASE WHEN x.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END), " +
        "                   Pet = SUM(CASE WHEN x.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END), " +
        "                   SorPet = SUM(CASE WHEN x.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END), " +
        "                   Total = COUNT_BIG(*) " +
        "            FROM dbo.vw_Tickets AS t " +
        "            CROSS APPLY (SELECT TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo')) AS x " +
        "            WHERE t.FechaRegistro IS NOT NULL " +
        "            GROUP BY t.Slot, CASE WHEN YEAR(t.FechaRegistro) = @anio THEN MONTH(t.FechaRegistro) END, " +
        "                     CASE WHEN t.Slot IS NOT NULL AND NOT (t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes') " +
        "                          AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart' AND t.Estado <> 'Rechazada') THEN 1 ELSE 0 END, " +
        "                     CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS c) AS g " +
        "GROUP BY GROUPING SETS ((g.EnSlot, g.Slot, g.Llave), (g.Mes, g.Llave)) " +
        "HAVING (GROUPING(g.Slot) = 0 AND g.EnSlot = 1) OR (GROUPING(g.Slot) = 1 AND g.Mes IS NOT NULL) " +
        "ORDER BY EsMes, Llave DESC, Periodo DESC";

    // ---- lectura generica a filas "firma" ----
    static List<string> Filas(SqlConnection cn, string sql, Action<SqlCommand> prep, Func<SqlDataReader, string> firma)
    {
        var l = new List<string>();
        using (var c = new SqlCommand(sql, cn))
        {
            c.CommandTimeout = 600;
            if (prep != null) prep(c);
            using (var rd = c.ExecuteReader())
                while (rd.Read()) l.Add(firma(rd));
        }
        return l;
    }

    static string V(SqlDataReader rd, int i) { return rd.IsDBNull(i) ? "NULL" : Convert.ToString(rd.GetValue(i), CultureInfo.InvariantCulture); }
    static string Bin(SqlDataReader rd, int i) { return rd.IsDBNull(i) ? "NULL" : "[" + rd.GetString(i) + "]"; }

    static List<string> TiOrig(SqlConnection cn)
    {
        var l = new List<string>();
        foreach (var porMes in new[] { false, true })
        {
            var m = porMes ? "1" : "0";
            l.AddRange(Filas(cn, null, c => { c.CommandText = TiOriginal(c, porMes); c.Parameters.AddWithValue("@anio", anio); },
                rd => m + "|" + V(rd, 0) + "|" + Bin(rd, 1) + "|" + V(rd, 2) + "|" + V(rd, 3)));
        }
        return l;
    }

    // Variante (solo banco): fn_CategoriaC1 escrita inline sobre
    // fn_NormalizaCategoria (inlineable), para ver si la lectura TI puede ir en
    // paralelo una vez que ClaveTicket no lo impida. Misma logica que la funcion.
    static string TiC1Inline(SqlCommand c)
    {
        const string X = "dbo.fn_NormalizaCategoria(c.Categoria COLLATE DATABASE_DEFAULT)";
        const string ST = "(CASE WHEN LEFT(" + X + ", 1) = N'/' THEN 2 ELSE 1 END)";
        const string C1 = "(CASE WHEN " + X + " = N'' THEN N'' ELSE LTRIM(RTRIM(SUBSTRING(" + X + ", " + ST + ", " +
            "CASE WHEN CHARINDEX(N'/', " + X + ", " + ST + ") = 0 THEN 500 ELSE CHARINDEX(N'/', " + X + ", " + ST + ") - " + ST + " END))) END)";
        var t = ExperienciaQueries.ConsultaTIaTI(c);
        var viejo = "dbo.fn_CategoriaC1(c.Categoria COLLATE DATABASE_DEFAULT)";
        if (!t.Contains(viejo)) throw new InvalidOperationException("ConsultaTIaTI cambio");
        return t.Replace(viejo, C1);
    }

    static List<string> TiNuevaC1Inline(SqlConnection cn)
    {
        return Filas(cn, null, c => { c.CommandText = TiC1Inline(c); c.Parameters.AddWithValue("@anio", anio); },
            rd => V(rd, 0) + "|" + V(rd, 1) + "|" + Bin(rd, 2) + "|" + V(rd, 3) + "|" + V(rd, 4));
    }

    static List<string> TiNueva(SqlConnection cn)
    {
        return Filas(cn, null, c => { c.CommandText = ExperienciaQueries.ConsultaTIaTI(c); c.Parameters.AddWithValue("@anio", anio); },
            rd => V(rd, 0) + "|" + V(rd, 1) + "|" + Bin(rd, 2) + "|" + V(rd, 3) + "|" + V(rd, 4));
    }

    static string Vol(SqlDataReader rd, int d) { return V(rd, d) + "|" + Bin(rd, d + 1) + "|" + V(rd, d + 2) + "|" + V(rd, d + 3) + "|" + V(rd, d + 4) + "|" + V(rd, d + 5) + "|" + V(rd, d + 6); }

    static List<string> MainHoy(SqlConnection cn)
    {
        var l = Filas(cn, LecturaSlotCat(), null, rd => "0|" + Vol(rd, 0));
        l.AddRange(Filas(cn, MES_VISTA, c => c.Parameters.AddWithValue("@anio", anio), rd => "1|" + Vol(rd, 0)));
        return l;
    }

    static List<string> MainCombinada(SqlConnection cn)
    {
        return Filas(cn, COMBINADA, c => c.Parameters.AddWithValue("@anio", anio), rd => V(rd, 0) + "|" + Vol(rd, 1));
    }

    static void Igual(string caso, List<string> a, List<string> b)
    {
        var sa = a.OrderBy(x => x, StringComparer.Ordinal).ToList();
        var sb = b.OrderBy(x => x, StringComparer.Ordinal).ToList();
        var faltan = sa.Except(sb, StringComparer.Ordinal).Take(5).ToList();
        var sobran = sb.Except(sa, StringComparer.Ordinal).Take(5).ToList();
        Chk(caso + " (" + sa.Count + " filas)", sa.Count + " filas, 0 faltan, 0 sobran",
            sb.Count + " filas, " + faltan.Count + " faltan, " + sobran.Count + " sobran" +
            (faltan.Count + sobran.Count > 0 ? "  faltan: " + string.Join(" ; ", faltan) + "  sobran: " + string.Join(" ; ", sobran) : ""));
        if (sa.Count == sb.Count && !sa.SequenceEqual(sb, StringComparer.Ordinal)) Chk(caso + " multiconjunto", "igual", "distinto");
    }

    // ---- medicion ----
    sealed class Medida { public double Ms; public long Cpu, Lecturas; }

    static long[] Sesion(SqlConnection cn)
    {
        using (var c = new SqlCommand("SELECT cpu_time, logical_reads FROM sys.dm_exec_sessions WHERE session_id = @@SPID", cn))
        using (var rd = c.ExecuteReader()) { rd.Read(); return new[] { Convert.ToInt64(rd.GetValue(0)), Convert.ToInt64(rd.GetValue(1)) }; }
    }

    static Medida Medir(SqlConnection cn, Func<SqlConnection, List<string>> f)
    {
        var a = Sesion(cn);
        var sw = Stopwatch.StartNew();
        f(cn);
        sw.Stop();
        var b = Sesion(cn);
        return new Medida { Ms = sw.Elapsed.TotalMilliseconds, Cpu = b[0] - a[0], Lecturas = b[1] - a[1] };
    }

    static void Bench(SqlConnection cn, string etiqueta, int reps, params KeyValuePair<string, Func<SqlConnection, List<string>>>[] variantes)
    {
        var res = variantes.ToDictionary(v => v.Key, v => new List<Medida>());
        foreach (var v in variantes) v.Value(cn); // calentar
        for (int r = 0; r < reps; r++)
        {
            // orden rotado por rep, para no favorecer a nadie con la cache
            for (int i = 0; i < variantes.Length; i++)
            {
                var v = variantes[(i + r) % variantes.Length];
                var m = Medir(cn, v.Value);
                res[v.Key].Add(m);
                Console.WriteLine("RUN   " + etiqueta + " rep=" + r + " " + v.Key.PadRight(14) + " elapsed=" + m.Ms.ToString("0", CultureInfo.InvariantCulture).PadLeft(6) +
                                  " ms cpu=" + m.Cpu.ToString().PadLeft(6) + " ms lecturas=" + m.Lecturas);
            }
        }
        foreach (var v in variantes)
        {
            var l = res[v.Key];
            Console.WriteLine("MEDIANA " + etiqueta + " " + v.Key.PadRight(14) + " elapsed=" + Mediana(l.Select(x => x.Ms)).ToString("0", CultureInfo.InvariantCulture).PadLeft(6) +
                              " ms cpu=" + Mediana(l.Select(x => (double)x.Cpu)).ToString("0", CultureInfo.InvariantCulture).PadLeft(6) +
                              " ms lecturas=" + Mediana(l.Select(x => (double)x.Lecturas)).ToString("0", CultureInfo.InvariantCulture));
        }
    }

    static double Mediana(IEnumerable<double> xs)
    {
        var s = xs.OrderBy(x => x).ToList();
        return s.Count % 2 == 1 ? s[s.Count / 2] : (s[s.Count / 2 - 1] + s[s.Count / 2]) / 2;
    }

    static void Main(string[] args)
    {
        if (args.Length > 2 && args[0] == "--qa") { GenerarQa(args[1], args[2]); return; }
        if (args.Length > 3 && args[0] == "--preparar") { Preparar(args[1], args[2], int.Parse(args[3])); return; }
        var carpeta = args.Length > 0 ? args[0] : @"Claude outputs\prototipo_slot";
        int reps = args.Length > 1 ? int.Parse(args[1]) : 5;
        anio = args.Length > 2 ? int.Parse(args[2]) : DateTime.UtcNow.AddHours(-6).Year;
        var esquema = File.ReadAllText(Path.Combine(carpeta, "fixture_esquema.sql"), Encoding.UTF8);
        var datos = File.ReadAllText(Path.Combine(carpeta, "fixture_datos.sql"), Encoding.UTF8);
        var db = "TiBench_" + Guid.NewGuid().ToString("N").Substring(0, 8);
        try
        {
            using (var m = Abrir("master"))
            {
                Info(Convert.ToString(Escalar(m, "SELECT CONVERT(NVARCHAR(200), SERVERPROPERTY('ProductVersion')) + N' ' + CONVERT(NVARCHAR(200), SERVERPROPERTY('Edition')) + N' cpus=' + CONVERT(NVARCHAR(10), cpu_count) FROM sys.dm_os_sys_info")));
                Exec(m, "CREATE DATABASE [" + db + "] COLLATE SQL_Latin1_General_CP1_CI_AS");
                Exec(m, "ALTER DATABASE [" + db + "] SET COMPATIBILITY_LEVEL = 150");
            }
            var sw = Stopwatch.StartNew();
            using (var cn = Abrir(db))
            {
                Exec(cn, esquema);
                Exec(cn, MES);
                Exec(cn, datos.Replace("__N__", "1072297").Replace("__MIXTAS__", "0"));
                Exec(cn, TI);
                Exec(cn, "UPDATE STATISTICS dbo.Tickets WITH FULLSCAN");
            }
            Info("base cargada en " + sw.Elapsed.TotalSeconds.ToString("0", CultureInfo.InvariantCulture) + " s, anio=" + anio);
            Fase(db, "UDF", reps);

            // ---- ClaveTicket con expresion inline (misma salida que el sustituto) ----
            using (var cn = Abrir(db))
            {
                var antes = Convert.ToString(Escalar(cn, "SELECT CHECKSUM_AGG(CHECKSUM(ClaveTicket)) FROM dbo.Tickets"));
                // Como en QA: el indice unico depende de la columna; se quita y se rehace igual.
                Exec(cn, "DROP INDEX UQ_Tickets_ClaveTicket ON dbo.Tickets");
                Exec(cn, "ALTER TABLE dbo.Tickets DROP COLUMN ClaveTicket");
                Exec(cn, "ALTER TABLE dbo.Tickets ADD ClaveTicket AS (CONVERT(NVARCHAR(100), SUBSTRING(UPPER(LTRIM(RTRIM(CodigoTicket))), " +
                         "PATINDEX(N'%[^0]%', UPPER(LTRIM(RTRIM(CodigoTicket))) + N'.'), 100))) PERSISTED");
                Exec(cn, "CREATE UNIQUE NONCLUSTERED INDEX UQ_Tickets_ClaveTicket ON dbo.Tickets (ClaveTicket)");
                Exec(cn, "UPDATE STATISTICS dbo.Tickets WITH FULLSCAN");
                Chk("ClaveTicket inline = ClaveTicket con UDF (checksum de la columna)", antes,
                    Convert.ToString(Escalar(cn, "SELECT CHECKSUM_AGG(CHECKSUM(ClaveTicket)) FROM dbo.Tickets")));
            }
            Fase(db, "INLINE", reps);
        }
        catch (Exception ex) { fallos++; Console.WriteLine("FALLA excepcion " + ex); }
        finally
        {
            using (var m = Abrir("master"))
            {
                Exec(m, "IF DB_ID(N'" + db + "') IS NOT NULL BEGIN ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "]; END");
                Chk("base desechable borrada", "0", Convert.ToString(Escalar(m, "SELECT COUNT(*) FROM sys.databases WHERE name = N'" + db + "'")));
            }
        }
        Console.WriteLine(fallos == 0 ? "\nTODO OK" : "\n" + fallos + " FALLO(S)");
        Environment.Exit(fallos == 0 ? 0 : 1);
    }

    static void Fase(string db, string fase, int reps)
    {
        using (var cn = Abrir(db))
        {
            Console.WriteLine("\n==================== fase " + fase);
            Info(fase + " Tickets=" + Escalar(cn, "SELECT COUNT_BIG(*) FROM dbo.Tickets") + " vw_Tickets=" + Escalar(cn, "SELECT COUNT_BIG(*) FROM dbo.vw_Tickets") +
                 " peticiones TI (clase<>0, SLOT)=" + Escalar(cn, "SELECT COUNT_BIG(*) FROM dbo.vw_TicketsSlotsBase b JOIN dbo.Tickets t ON t.CodigoTicket = b.CodigoTicket " +
                 "WHERE LTRIM(RTRIM(b.TipoTicket)) COLLATE Latin1_General_CI_AI = N'Peticion de Servicio' AND (LTRIM(RTRIM(b.C1)) COLLATE Latin1_General_CI_AI IN (N'S-Servicios TI', N'S-Acceso Aplicaciones - Permisos') OR t.Cliente LIKE N'%OAT%')"));

            var tiO = TiOrig(cn);
            var tiN = TiNueva(cn);
            Igual(fase + " 1. TI NUEVA = TI ORIGINAL (SLOT y mes, Ti y TiPermisos)", tiO, tiN);
            Chk(fase + " 1b. la semilla ejercita SLOT, mes y permisos", "True|True|True",
                tiO.Any(x => x.StartsWith("0|")) + "|" + tiO.Any(x => x.StartsWith("1|")) + "|" + tiO.Any(x => !x.EndsWith("|0")));
            Igual(fase + " 1c. TI con C1 inline = TI ORIGINAL", tiO, TiNuevaC1Inline(cn));
            Igual(fase + " 2. COMBINADA = COMPLETA + vw_TBMesCAT", MainHoy(cn), MainCombinada(cn));

            Bench(cn, fase + " TI", reps,
                new KeyValuePair<string, Func<SqlConnection, List<string>>>("TI_ORIGINAL", TiOrig),
                new KeyValuePair<string, Func<SqlConnection, List<string>>>("TI_NUEVA", TiNueva),
                new KeyValuePair<string, Func<SqlConnection, List<string>>>("TI_C1_INLINE", TiNuevaC1Inline));
            Bench(cn, fase + " MAIN", reps,
                new KeyValuePair<string, Func<SqlConnection, List<string>>>("SLOT_COMPLETA", c => Filas(c, LecturaSlotCat(), null, rd => "")),
                new KeyValuePair<string, Func<SqlConnection, List<string>>>("MES_VISTA", c => Filas(c, MES_VISTA, x => x.Parameters.AddWithValue("@anio", anio), rd => "")),
                new KeyValuePair<string, Func<SqlConnection, List<string>>>("COMBINADA", MainCombinada));

            foreach (var q in new[] {
                new KeyValuePair<string, string>("TI_ORIG_SLOT", "SLOT"), new KeyValuePair<string, string>("TI_ORIG_MES", "MES"),
                new KeyValuePair<string, string>("TI_NUEVA", "N"), new KeyValuePair<string, string>("TI_C1_INLINE", "I"),
                new KeyValuePair<string, string>("SLOT_COMPLETA", "C"),
                new KeyValuePair<string, string>("MES_VISTA", "V"), new KeyValuePair<string, string>("COMBINADA", "B") })
                Info(fase + " plan " + q.Key + ": " + PlanDe(cn, q.Value));
        }
    }

    static string PlanDe(SqlConnection cn, string cual)
    {
        using (var c = new SqlCommand())
        {
            c.Connection = cn;
            c.CommandTimeout = 600;
            switch (cual)
            {
                case "SLOT": c.CommandText = TiOriginal(c, false); break;
                case "MES": c.CommandText = TiOriginal(c, true); break;
                case "N": c.CommandText = ExperienciaQueries.ConsultaTIaTI(c); break;
                case "I": c.CommandText = TiC1Inline(c); break;
                case "C": c.CommandText = LecturaSlotCat(); break;
                case "V": c.CommandText = MES_VISTA; break;
                default: c.CommandText = COMBINADA; break;
            }
            if (c.CommandText.Contains("@anio")) c.Parameters.AddWithValue("@anio", anio);
            c.CommandText = "SET STATISTICS XML ON; " + c.CommandText + "; SET STATISTICS XML OFF;";
            string xml = null;
            using (var rd = c.ExecuteReader())
            {
                do
                {
                    while (rd.Read())
                        if (rd.FieldCount == 1 && rd.GetName(0).StartsWith("Microsoft SQL Server") ) xml = rd.GetString(0);
                } while (rd.NextResult());
            }
            if (xml == null) return "(sin plan)";
            var dop = Regex.Match(xml, "DegreeOfParallelism=\"(\\d+)\"");
            var npr = Regex.Match(xml, "NonParallelPlanReason=\"([^\"]+)\"");
            var costo = Regex.Match(xml, "StatementSubTreeCost=\"([^\"]+)\"");
            return "DOP=" + (dop.Success ? dop.Groups[1].Value : "1") + (npr.Success ? " NonParallelPlanReason=" + npr.Groups[1].Value : "") +
                   " costo=" + (costo.Success ? costo.Groups[1].Value : "?");
        }
    }

    // ---- script de QA: los textos EXACTOS que manda C#, como literales ----
    static string Lit(string s)
    {
        var sb = new StringBuilder("N'");
        foreach (var ch in s)
        {
            if (ch == '\'') sb.Append("''");
            else if (ch > 126) sb.Append("' + NCHAR(" + (int)ch + ") + N'");
            else sb.Append(ch);
        }
        return sb.Append("'").ToString();
    }

    static void GenerarQa(string plantillaRuta, string salida)
    {
        string slot, mes, nueva;
        using (var c = new SqlCommand()) slot = TiOriginal(c, false);
        using (var c = new SqlCommand()) mes = TiOriginal(c, true);
        using (var c = new SqlCommand()) nueva = ExperienciaQueries.ConsultaTIaTI(c);
        var plantilla = File.ReadAllText(plantillaRuta, Encoding.UTF8);
        File.WriteAllText(salida, plantilla
            .Replace("__SQL_TI_SLOT__", Lit(slot)).Replace("__SQL_TI_MES__", Lit(mes)).Replace("__SQL_TI_NUEVA__", Lit(nueva))
            .Replace("__SQL_COMBINADA__", Lit(COMBINADA)).Replace("__SQL_COMPLETA__", Lit(LecturaSlotCat())).Replace("__SQL_MES_VISTA__", Lit(MES_VISTA)),
            new UTF8Encoding(false));
        Console.WriteLine("escrito " + salida);
    }

    static void Preparar(string carpeta, string db, int n)
    {
        anio = DateTime.UtcNow.AddHours(-6).Year;
        using (var m = Abrir("master"))
        {
            Exec(m, "CREATE DATABASE [" + db + "] COLLATE SQL_Latin1_General_CP1_CI_AS");
            Exec(m, "ALTER DATABASE [" + db + "] SET COMPATIBILITY_LEVEL = 150");
        }
        using (var cn = Abrir(db))
        {
            Exec(cn, File.ReadAllText(Path.Combine(carpeta, "fixture_esquema.sql"), Encoding.UTF8));
            Exec(cn, MES);
            Exec(cn, File.ReadAllText(Path.Combine(carpeta, "fixture_datos.sql"), Encoding.UTF8).Replace("__N__", n.ToString(CultureInfo.InvariantCulture)).Replace("__MIXTAS__", "0"));
            Exec(cn, TI);
        }
        Console.WriteLine("base " + db + " lista");
    }
}
