// ResumenLocalDbHarness.cs - pruebas DESECHABLES (LocalDB) del resumen precalculado.
// Nunca toca QA. Base: prototipo_slot/fixture_esquema.sql + fixture_datos.sql
// (replica de QA) + replicas de las vistas de mes + TI a TI + bordes de este arnes.
//
// vw_Tickets.Slot usa SYSUTCDATETIME(); para probar otras horas (medianoche de
// Mexico, cambio de año) la base de prueba la reemplaza por el reloj de
// dbo.PruebaReloj. Las consultas EN VIVO se mandan con su texto exacto del sitio.
//
// Compilar (raiz del repo):
//   csc /nologo /codepage:65001 /out:<scratch>\Resumen.exe /r:System.dll /r:System.Core.dll /r:System.Data.dll
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll
//       App_Code\*.cs "Claude outputs\prototipo_resumen\*.cs"
//   Resumen.exe --pruebas "Claude outputs\prototipo_slot" <tickets>     equivalencia, frescura, atomicidad, fallas, rollback, sitio
//   Resumen.exe --soria   "Claude outputs\prototipo_slot"                solo la seccion 12 (base aparte de 20,000 tickets)
//   Resumen.exe --bench   "Claude outputs\prototipo_slot" <tickets> <reps>
//   Resumen.exe --generar "Claude outputs\prototipo_resumen"            sql\50_experiencia_resumen_volumen(_rollback).sql, sql\diag\qa_sello_sha2.sql
//                                                                       y @sqlCalculoDia de sql\diag\qa_resumen_volumen.sql
// La seccion 0 comprueba que el SQL del sitio es el de los scripts de QA; un cambio
// en CalculoDia obliga a volver a correr qa_resumen_volumen.sql (R2) en QA.
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

public static class ResumenLocalDbHarness
{
    const string Instancia = @"(localdb)\MSSQLLocalDB";
    static int fallos, grafia;

    // ================================================================ utilidades
    static SqlConnection Abrir(string db)
    {
        var cn = new SqlConnection("Server=" + Instancia + ";Integrated Security=true;Database=" + db + ";Pooling=false;");
        cn.Open();
        return cn;
    }

    static List<string> Lotes(string sql)
    {
        return Regex.Split(sql.Replace("\r\n", "\n"), @"^[ \t]*GO[ \t]*$", RegexOptions.Multiline | RegexOptions.IgnoreCase)
                    .Where(l => l.Trim().Length > 0).ToList();
    }

    static void Exec(SqlConnection cn, string sql)
    {
        foreach (var lote in Lotes(sql))
            using (var c = new SqlCommand(lote, cn)) { c.CommandTimeout = 1800; c.ExecuteNonQuery(); }
    }

    static object Escalar(SqlConnection cn, string sql)
    {
        using (var c = new SqlCommand(sql, cn)) { c.CommandTimeout = 900; return c.ExecuteScalar(); }
    }

    static string Fila(SqlConnection cn, string sql)
    {
        using (var c = new SqlCommand(sql, cn))
        {
            c.CommandTimeout = 900;
            using (var rd = c.ExecuteReader())
            {
                if (!rd.Read()) return "(sin filas)";
                var p = new List<string>();
                for (int i = 0; i < rd.FieldCount; i++) p.Add(rd.IsDBNull(i) ? "NULL" : Convert.ToString(rd.GetValue(i), CultureInfo.InvariantCulture));
                return string.Join("|", p);
            }
        }
    }

    static void Chk(string caso, string esperado, string obtenido)
    {
        bool ok = esperado == obtenido;
        if (!ok) fallos++;
        Console.WriteLine((ok ? "PASS  " : "FALLA ") + caso + (ok ? "  [" + Corta(obtenido, 120) + "]" : "\n      esperado=" + Corta(esperado, 600) + "\n      obtenido=" + Corta(obtenido, 600)));
    }

    static string Corta(string s, int n) { return s == null ? "null" : s.Length > n ? s.Substring(0, n) + "..." : s; }
    static void Info(string s) { Console.WriteLine("INFO  " + s); }

    // Numeros normalizados: el Slot de vw_Tickets es NUMERIC (FLOOR de /30.0) y el
    // del resumen INT; el sitio los lee igual (Convert.ToInt32).
    static string V(SqlDataReader rd, int i)
    {
        if (rd.IsDBNull(i)) return "NULL";
        var o = rd.GetValue(i);
        if (o is decimal) { var d = (decimal)o; if (d == decimal.Truncate(d)) return ((long)d).ToString(CultureInfo.InvariantCulture); }
        if (o is string) return "[" + (string)o + "]";
        if (o is DateTime) return ((DateTime)o).ToString("yyyy-MM-dd HH:mm:ss.fff", CultureInfo.InvariantCulture);
        if (o is byte[]) return BitConverter.ToString((byte[])o).Replace("-", "");
        return Convert.ToString(o, CultureInfo.InvariantCulture);
    }

    static List<string> Filas(SqlConnection cn, SqlCommand c, string prefijo)
    {
        var l = new List<string>();
        c.Connection = cn;
        c.CommandTimeout = 900;
        using (var rd = c.ExecuteReader())
            while (rd.Read())
            {
                var p = new List<string>();
                for (int i = 0; i < rd.FieldCount; i++) p.Add(V(rd, i));
                l.Add(prefijo + string.Join("|", p));
            }
        return l;
    }

    static SqlCommand Cmd(string sql, int anio)
    {
        var c = new SqlCommand(sql);
        if (sql.Contains("@anio")) c.Parameters.Add("@anio", SqlDbType.Int).Value = anio;
        return c;
    }

    static void Igual(string caso, List<string> esperado, List<string> obtenido)
    {
        var a = esperado.OrderBy(x => x, StringComparer.Ordinal).ToList();
        var b = obtenido.OrderBy(x => x, StringComparer.Ordinal).ToList();
        var faltan = a.Except(b, StringComparer.Ordinal).Take(4).ToList();
        var sobran = b.Except(a, StringComparer.Ordinal).Take(4).ToList();
        bool igual = a.Count == b.Count && a.SequenceEqual(b, StringComparer.Ordinal);
        // La base es _CI: llaves que solo difieren en mayusculas se agrupan juntas y
        // el plan elige con que grafia sale el grupo (en vivo tambien: las dos
        // lecturas TI en vivo no coinciden entre si). Igual sin mayusculas = mismos
        // grupos y mismos numeros; se cuenta aparte.
        if (!igual && a.Count == b.Count)
        {
            var ua = a.Select(x => x.ToUpperInvariant()).OrderBy(x => x, StringComparer.Ordinal);
            var ub = b.Select(x => x.ToUpperInvariant()).OrderBy(x => x, StringComparer.Ordinal);
            if (ua.SequenceEqual(ub, StringComparer.Ordinal))
            {
                grafia++;
                Chk(caso, a.Count + " filas iguales", a.Count + " filas iguales");
                Info("   (" + a.Except(b, StringComparer.Ordinal).Count() + " filas con otra grafia de mayusculas en la llave)");
                return;
            }
        }
        Chk(caso, a.Count + " filas iguales",
            igual ? a.Count + " filas iguales"
                  : b.Count + " filas; faltan: " + string.Join(" ; ", faltan) + "  sobran: " + string.Join(" ; ", sobran));
    }

    // ================================================================ en vivo (texto del sitio)
    static string LecturaSlotCat()
    {
        return (string)typeof(ExperienciaQueries).GetField("LECTURA_SLOT_CAT", BindingFlags.NonPublic | BindingFlags.Static).GetRawConstantValue();
    }

    // Lo que hace ExperienciaQueries.LeerVolumenMedido con vw_TBMesCAT, Mes, [Categoria V2].
    public const string MES_VISTA =
        "SELECT Periodo = Mes, Llave = [Categoria V2], Inc = SUM(ISNULL([Incidencia], 0)), SorInc = SUM(ISNULL([SorIA Incidentes], 0)), " +
        "Pet = SUM(ISNULL([Petición de Servicio], 0)), SorPet = SUM(ISNULL([SorIA Peticiones], 0)), Total = SUM([Total general]) " +
        "FROM dbo.vw_TBMesCAT WHERE Anio = @anio GROUP BY Mes, [Categoria V2]";

    // TI a TI de antes de la lectura de una pasada: hoy es el respaldo del sitio.
    public static string TiOriginal(SqlCommand cmd, bool porMes) { return ExperienciaQueries.ConsultaTIaTIOriginal(cmd, porMes); }

    static string LecturaCombinada()
    {
        return (string)typeof(ExperienciaQueries).GetField("LECTURA_COMBINADA", BindingFlags.NonPublic | BindingFlags.Static).GetRawConstantValue();
    }

    static List<string> VivoSlot(SqlConnection cn) { return Filas(cn, Cmd(LecturaSlotCat(), 0), ""); }
    static List<string> VivoMes(SqlConnection cn, int anio) { return Filas(cn, Cmd(MES_VISTA, anio), ""); }

    static List<string> VivoTiOriginal(SqlConnection cn, int anio)
    {
        var l = new List<string>();
        foreach (var porMes in new[] { false, true })
        {
            var c = new SqlCommand();
            c.CommandText = TiOriginal(c, porMes);
            c.Parameters.Add("@anio", SqlDbType.Int).Value = anio;
            l.AddRange(Filas(cn, c, porMes ? "1|" : "0|"));
        }
        return l;
    }

    static List<string> VivoTiNueva(SqlConnection cn, int anio)
    {
        var c = new SqlCommand();
        c.CommandText = ExperienciaQueries.ConsultaTIaTI(c);
        c.Parameters.Add("@anio", SqlDbType.Int).Value = anio;
        return Filas(cn, c, "");
    }

    // ================================================================ resumen
    static SqlCommand ResCmd(string sql, int g, int anio, DateTime? ahora)
    {
        var c = ExperienciaResumen.Comando(null, sql, g, anio);
        if (ahora.HasValue) c.Parameters["@ahoraUtc"].Value = ahora.Value;
        return c;
    }

    static List<string> ResSlot(SqlConnection cn, int g, DateTime? ahora) { return Filas(cn, ResCmd(ExperienciaResumen.Slot(), g, 0, ahora), ""); }
    static List<string> ResMes(SqlConnection cn, int g, int anio) { return Filas(cn, ResCmd(ExperienciaResumen.Mes(), g, anio, null), ""); }
    static List<string> ResTi(SqlConnection cn, int g, int anio, DateTime? ahora) { return Filas(cn, ResCmd(ExperienciaResumen.Ti(), g, anio, ahora), ""); }

    static string Calcular(SqlConnection cn, string extra = "")
    {
        return Fila(cn, "EXEC dbo.usp_Exp_CalcularResumenVolumen " + extra);
    }

    // Lo que decide el sitio (ExperienciaResumen.LeerSello con el resumen activo).
    static string Vigente(SqlConnection cn)
    {
        var e = ExperienciaResumen.LeerSello(cn);
        return e.Generacion.HasValue ? "resumen|" + e.Generacion.Value : "vivo-" + e.Razon;
    }

    static string Verificar(SqlConnection cn) { return Fila(cn, "EXEC dbo.usp_Exp_VerificarResumen"); }

    static int Publicada(SqlConnection cn) { return Convert.ToInt32(Escalar(cn, "SELECT GeneracionId FROM dbo.ExpResumenPublicado")); }

    static void Reloj(SqlConnection cn, DateTime? utc)
    {
        using (var c = new SqlCommand("UPDATE dbo.PruebaReloj SET AhoraUtc = @a", cn))
        {
            c.Parameters.Add("@a", SqlDbType.DateTime2).Value = utc.HasValue ? (object)utc.Value : DBNull.Value;
            c.ExecuteNonQuery();
        }
    }

    // ================================================================ base de prueba
    // vw_TicketsMesBase y vw_TBMesCAT: columnas que leen el sitio y el calculo, y el
    // WHERE / GROUP BY tal cual el texto de QA (2026-12-04, hashes 0x6CBDB93A... y
    // 0x36B6A8F6...). fn_TicketAplica de QA devuelve 'Si' siempre; esta replica es mas
    // dura a proposito: Caducada mueve filas de un Aplica a otro.
    const string MES_VISTAS = @"
CREATE FUNCTION dbo.fn_TicketAplica (@Categoria NVARCHAR(500), @TipoRelacion NVARCHAR(255), @Caducada NVARCHAR(100))
RETURNS NVARCHAR(2)
AS
BEGIN
    RETURN CASE WHEN @Caducada IN (N'1', N'True') THEN N'No' ELSE N'Si' END;
END;
GO
CREATE VIEW dbo.vw_TicketsMesBase AS
SELECT t.CodigoTicket, t.FechaRegistro, t.FirmaSolucion,
    Anio = CONVERT(INT, t.Calendar_Year), Mes = CONVERT(INT, t.Calendar_Month), t.Calendar_YearMonth,
    CategoriaV2 = dbo.fn_NormalizaCategoria(t.Categoria), C1 = dbo.fn_CategoriaC1(t.Categoria), C1C2 = dbo.fn_CategoriaC1C2(t.Categoria),
    Aplica = dbo.fn_TicketAplica(t.Categoria, t.TipoRelacion, t.Caducada),
    TipoRelacion = ISNULL(NULLIF(LTRIM(RTRIM(t.TipoRelacion)), N''), N'Sin tipo relacion'),
    TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo'),
    t.Estado, t.Grupo
FROM dbo.vw_Tickets AS t
WHERE t.FechaRegistro IS NOT NULL

AND NOT (
    t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes')
    AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart'
AND Estado not in ('Rechazada')
);
GO
CREATE VIEW dbo.vw_TBMesCAT AS
SELECT b.Anio, b.Mes, b.Calendar_YearMonth, [Categoria V2] = b.CategoriaV2, b.Aplica, [Tipo relación] = b.TipoRelacion,
    [Incidencia] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END), 0),
    [Petición de Servicio] = NULLIF(SUM(CASE WHEN b.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END), 0),
    [SorIA Peticiones] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END), 0),
    [SorIA Incidentes] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END), 0),
    [Total general] = COUNT_BIG(*)
FROM dbo.vw_TicketsMesBase AS b
GROUP BY b.Anio, b.Mes, b.Calendar_YearMonth, b.CategoriaV2, b.Aplica, b.TipoRelacion;";

    // TI a TI en ~1/3 de los tickets (igual que prototipo_ti).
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

    // Bordes de este arnes: varios años (2022-2027), 31-dic 23:59:59 / 1-ene 00:00:00,
    // 29-feb, y categorias que solo difieren en espacios finales, mayusculas o
    // acentos (BIN2 las separa o no; las normalizadas pueden coincidir), larga y Unicode.
    const string BORDES = @"
DECLARE @tipos TABLE (i INT, t NVARCHAR(100));
INSERT @tipos VALUES (0, N'Incidencia'), (1, N'Petición de Servicio'), (2, N'SorIA Peticiones'), (3, N'SorIA Incidentes'), (4, NULL);
DECLARE @cats TABLE (i INT, c NVARCHAR(500));
INSERT @cats VALUES (0, N'/S-Servicios TI/Borde/Año'), (1, N'/Borde Cat/Fin'), (2, N'/Borde Cat/Fin '), (3, N'/BORDE CAT/FIN'),
                    (4, N'/Bórde Cat/Fín'), (5, N'/Unicode/ñandú ü ☃'), (6, N'/Larga/' + REPLICATE(N'x', 480)),
                    (7, N'/S-Acceso Aplicaciones - Permisos/Borde'), (8, N'SinBarra'), (9, N'/Borde Cat/Fin' + NCHAR(160));
DECLARE @fechas TABLE (f DATETIME2(0));
INSERT @fechas
SELECT DATEFROMPARTS(y.a, 12, 31) FROM (VALUES (2021), (2022), (2023), (2024), (2025), (2026), (2027)) AS y(a)
UNION ALL SELECT DATEADD(SECOND, 86399, CONVERT(DATETIME2(0), DATEFROMPARTS(y.a, 12, 31))) FROM (VALUES (2021), (2022), (2023), (2024), (2025), (2026)) AS y(a)
UNION ALL SELECT CONVERT(DATETIME2(0), DATEFROMPARTS(y.a, 1, 1)) FROM (VALUES (2022), (2023), (2024), (2025), (2026), (2027)) AS y(a)
UNION ALL SELECT '2024-02-29T23:59:59' UNION ALL SELECT '2024-03-01T00:00:00' UNION ALL SELECT '2023-06-15T12:00:00';
INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Grupo, Categoria, Tipo, TipoRelacion, Estado, Subestado, FirmaSolucion,
                    TecnicoSegundaLinea, Tienda, Cliente, Sucursal, Titulo, FechaUltimaModificacion, FechaUltimaCargaDW)
SELECT N'Y' + CONVERT(NVARCHAR(30), ROW_NUMBER() OVER (ORDER BY f.f, c.i, t.i)), f.f, N'Grupo borde', c.c, t.t, N'Directa', N'Cerrado', N'S',
       CASE WHEN t.i = 2 AND c.i % 2 = 0 THEN N'Desk, Smart' ELSE N'Usuario' END, N'T',
       CASE c.i % 3 WHEN 0 THEN N'Oficina' WHEN 1 THEN N'12 Centro' ELSE NULL END,
       CASE c.i % 2 WHEN 0 THEN N'OAT' ELSE N'Otro' END, N'Su', N'Borde', SYSDATETIME(), '2026-01-01'
FROM @fechas AS f CROSS JOIN @cats AS c CROSS JOIN @tipos AS t;";

    // El nombre lo pone quien llama: si algo falla a media carga, su finally la borra.
    static string CrearBase(string db, string carpeta, int n)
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
            Exec(cn, File.ReadAllText(Path.Combine(carpeta, "fixture_esquema.sql"), Encoding.UTF8));
            // Caducada: bit de dbo.Tickets en QA (la replica no la trae); vw_Tickets es t.*.
            Exec(cn, "ALTER TABLE dbo.Tickets ADD Caducada BIT NULL");
            Exec(cn, "EXEC sp_refreshview N'dbo.vw_Tickets'");
            Exec(cn, MES_VISTAS);
            // __MIXTAS__ = 1: grafias que solo difieren en mayusculas (grupos mixtos en _CI).
            Exec(cn, File.ReadAllText(Path.Combine(carpeta, "fixture_datos.sql"), Encoding.UTF8)
                        .Replace("__N__", n.ToString(CultureInfo.InvariantCulture)).Replace("__MIXTAS__", "1"));
            Exec(cn, TI);
            Exec(cn, BORDES);
            Exec(cn, "UPDATE dbo.Tickets SET Caducada = CASE WHEN ABS(CHECKSUM(CodigoTicket)) % 17 = 0 THEN NULL " +
                     "WHEN ABS(CHECKSUM(CodigoTicket)) % 5 = 0 THEN 1 ELSE 0 END");
            // Como en QA: VersionFila la sube el upsert del ETL (la replica no la trae).
            Exec(cn, "ALTER TABLE dbo.Tickets ADD VersionFila INT NOT NULL CONSTRAINT DF_Tickets_VersionFila DEFAULT (1)");
            // Reloj de prueba para el Slot (NULL = el real).
            Exec(cn, "CREATE TABLE dbo.PruebaReloj (Id TINYINT PRIMARY KEY CHECK (Id = 1), AhoraUtc DATETIME2(7) NULL); INSERT dbo.PruebaReloj VALUES (1, NULL);");
            var def = Convert.ToString(Escalar(cn, "SELECT OBJECT_DEFINITION(OBJECT_ID(N'dbo.vw_Tickets'))"));
            const string HORA = "DATEADD(HOUR, -6, SYSUTCDATETIME())) / 30.0";
            if (def.Split(new[] { HORA }, StringSplitOptions.None).Length != 2) throw new InvalidOperationException("vw_Tickets: se esperaba un solo calculo de Slot");
            def = Regex.Replace(def, @"CREATE\s+VIEW", "ALTER VIEW", RegexOptions.IgnoreCase)
                       .Replace(HORA, "DATEADD(HOUR, -6, ISNULL((SELECT r.AhoraUtc FROM dbo.PruebaReloj AS r WHERE r.Id = 1), SYSUTCDATETIME()))) / 30.0");
            Exec(cn, def);
            Exec(cn, "EXEC sp_refreshview N'dbo.vw_TicketsSlotsBase'; EXEC sp_refreshview N'dbo.vw_TBSlotCAT'; EXEC sp_refreshview N'dbo.vw_TicketsMesBase'; EXEC sp_refreshview N'dbo.vw_TBMesCAT';");
            Exec(cn, "UPDATE STATISTICS dbo.Tickets WITH FULLSCAN");
            Exec(cn, ResumenSql.Objetos());
            Info("base " + db + ": Tickets=" + Escalar(cn, "SELECT COUNT_BIG(*) FROM dbo.Tickets") + " vw_Tickets=" + Escalar(cn, "SELECT COUNT_BIG(*) FROM dbo.vw_Tickets") +
                 " años=" + Fila(cn, "SELECT MIN(YEAR(FechaRegistro)), MAX(YEAR(FechaRegistro)) FROM dbo.vw_Tickets") +
                 " en " + sw.Elapsed.TotalSeconds.ToString("0", CultureInfo.InvariantCulture) + " s");
        }
        return db;
    }

    static void BorrarBase(string db)
    {
        using (var m = Abrir("master"))
        {
            Exec(m, "IF DB_ID(N'" + db + "') IS NOT NULL BEGIN ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "]; END");
            Chk("base desechable " + db + " borrada", "0", Convert.ToString(Escalar(m, "SELECT COUNT(*) FROM sys.databases WHERE name = N'" + db + "'")));
        }
    }

    // ================================================================ main
    static void Main(string[] args)
    {
        var modo = args.Length > 0 ? args[0] : "--pruebas";
        if (modo == "--generar") { Generar(args[1]); return; }
        if (modo == "--preparar") { PrepararParaQa(args[1], int.Parse(args[2])); return; }
        var carpeta = args[1];
        int n = int.Parse(args[2]);
        if (modo == "--pruebas") TextosValidadosEnQa(carpeta);
        // Las pruebas preguntan lo que decidiria el sitio con Experiencia.Resumen = 1.
        ExperienciaResumen.ActivoForzado = true;
        if (modo == "--soria")
        {
            ExclusionSoria(carpeta);
            Console.WriteLine(fallos == 0 ? "\nTODO OK" : "\n" + fallos + " FALLO(S)");
            Environment.Exit(fallos == 0 ? 0 : 1);
        }
        string db = null;
        try
        {
            db = "ResumenProto_" + Guid.NewGuid().ToString("N").Substring(0, 8);
            CrearBase(db, carpeta, n);
            if (modo == "--bench") Bench(db, args.Length > 3 ? int.Parse(args[3]) : 5);
            else if (modo == "--solo7") LectoresConcurrentes(db);
            else Pruebas(db);
        }
        catch (Exception ex) { fallos++; Console.WriteLine("FALLA excepcion " + ex); }
        finally { if (db != null) BorrarBase(db); }
        if (modo == "--pruebas") ExclusionSoria(carpeta);
        if (modo == "--pruebas") Compuerta();
        Info("comparaciones iguales solo sin mayusculas en la llave: " + grafia);
        Console.WriteLine(fallos == 0 ? "\nTODO OK" : "\n" + fallos + " FALLO(S)");
        Environment.Exit(fallos == 0 ? 0 : 1);
    }

    // ================================================================ pruebas
    static void Pruebas(string db)
    {
        using (var cn = Abrir(db))
        {
            Console.WriteLine("\n==== 1. publicacion inicial");
            Chk("1a. antes de calcular: vivo", "vivo-sin_publicar", Vigente(cn));
            Chk("1b. calculo", "PUBLICADA|1", Calcular(cn));
            Chk("1c. vigente", "resumen|1", Vigente(cn));
            Info("generacion 1: " + Fila(cn, "SELECT FilasDia, FilasCategoria, DATEDIFF(MILLISECOND, Inicio, Fin) FROM dbo.ExpResumenGeneracion WHERE GeneracionId = 1") + " (filas dia, categorias, ms)");

            Equivalencia(cn, 1);
            Frescura(cn);
            Definiciones(cn);
            SinViewDefinition(cn);
        }
        Atomicidad(db);
        LectoresConcurrentes(db);
        Interrumpida(db);
        Rollback(db);
        Sitio(db);
    }

    // ---- 2. equivalencia exacta contra las cuatro lecturas en vivo
    static void Equivalencia(SqlConnection cn, int g)
    {
        Console.WriteLine("\n==== 2. equivalencia exacta (resumen = en vivo)");
        var hoyLocal = DateTime.UtcNow.AddHours(-6).Date;
        // Mexico (centro) es UTC-6 fijo desde 2022 (sin horario de verano); el sitio usa -6.
        var relojes = new List<KeyValuePair<string, DateTime?>> {
            new KeyValuePair<string, DateTime?>("ahora real", null),
            new KeyValuePair<string, DateTime?>("23:59:59 local de hoy", hoyLocal.AddDays(1).AddHours(6).AddSeconds(-1)),
            new KeyValuePair<string, DateTime?>("00:00:00 local de mañana", hoyLocal.AddDays(1).AddHours(6)),
            new KeyValuePair<string, DateTime?>("31-dic-2026 23:59:59 local", new DateTime(2027, 1, 1, 5, 59, 59)),
            new KeyValuePair<string, DateTime?>("1-ene-2027 00:00:00 local", new DateTime(2027, 1, 1, 6, 0, 0)),
            new KeyValuePair<string, DateTime?>("hoy + 45 dias", hoyLocal.AddDays(45).AddHours(12)) };
        var anios = new[] { 2021, 2022, 2023, 2024, 2025, 2026, 2027 };

        foreach (var anio in anios)
        {
            var vivo = VivoMes(cn, anio);
            Igual("2M. MES " + anio + " = vw_TBMesCAT (" + vivo.Count + " filas)", vivo, ResMes(cn, g, anio));
        }
        foreach (var r in relojes)
        {
            Reloj(cn, r.Value);
            var ahora = r.Value ?? DateTime.UtcNow;
            // "ahora real": el resumen recibe la misma hora que vw_Tickets usara (ambas SYSUTCDATETIME).
            DateTime? parametro = r.Value.HasValue ? r.Value : (DateTime?)null;
            var vivoSlot = VivoSlot(cn);
            Igual("2S. SLOT COMPLETA, reloj " + r.Key + " (" + vivoSlot.Count + " filas)", vivoSlot, ResSlot(cn, g, parametro));
            foreach (var anio in anios.Where(a => r.Value == null || a >= 2025))
            {
                var orig = VivoTiOriginal(cn, anio);
                var nueva = VivoTiNueva(cn, anio);
                var res = ResTi(cn, g, anio, parametro);
                Igual("2T. TI " + anio + " original, reloj " + r.Key + " (" + orig.Count + " filas)", orig, res);
                Igual("2U. TI " + anio + " una pasada, reloj " + r.Key, nueva, res);
            }
        }
        Reloj(cn, null);
        // Control: las dos lecturas EN VIVO entre si (la grafia de una llave CI ya varia hoy).
        Igual("2V. (control) en vivo: TI original = TI una pasada, 2026", VivoTiOriginal(cn, 2026), VivoTiNueva(cn, 2026));
        Chk("2X. la semilla ejercita SLOT -1, mes de 7 años, permisos, categorias que difieren en espacios/mayusculas", "True|True|True|True",
            (VivoSlot(cn).Any(x => x.StartsWith("-1|"))) + "|" +
            (Convert.ToInt32(Escalar(cn, "SELECT COUNT(DISTINCT YEAR(FechaRegistro)) FROM dbo.vw_Tickets")) >= 7) + "|" +
            VivoTiNueva(cn, 2026).Any(x => !x.EndsWith("|0")) + "|" +
            (Convert.ToInt32(Escalar(cn, "SELECT COUNT(*) FROM dbo.ExpResumenCategoria WHERE GeneracionId = 1 AND CategoriaCruda LIKE N'/Borde Cat/Fin%' COLLATE Latin1_General_CI_AI")) >= 2));
    }

    // ---- 3. frescura: el sello ligero (cada peticion) y la firma SHA2 (verificacion)
    static void Frescura(SqlConnection cn)
    {
        Console.WriteLine("\n==== 3. frescura: que ve el sitio al momento y que ve la verificacion SHA2");
        // {caso, SQL, lo que dice el sitio despues, lo que dice la verificacion}
        var casos = new[] {
            new[] { "3a. UPDATE de Categoria sin tocar FechaUltimaCargaDW ni VersionFila (proceso ajeno al ETL)",
                    "UPDATE dbo.Tickets SET Categoria = N'/Movida/Por otro' WHERE CodigoTicket = N'T00000100'", "resumen", "INVALIDADA" },
            new[] { "3b. UPDATE de Tipo", "UPDATE dbo.Tickets SET Tipo = N'Incidencia' WHERE CodigoTicket = N'T00000102' AND ISNULL(Tipo, N'') <> N'Incidencia'", "resumen", "INVALIDADA" },
            new[] { "3c. UPDATE de Tienda (TI a TI)", "UPDATE dbo.Tickets SET Tienda = N'999 Nueva' WHERE CodigoTicket = N'T00000003'", "resumen", "INVALIDADA" },
            new[] { "3c2. UPDATE de Cliente (TI a TI)", "UPDATE dbo.Tickets SET Cliente = N'Otro cliente' WHERE CodigoTicket = N'T00000006'", "resumen", "INVALIDADA" },
            new[] { "3c3. UPDATE de Estado", "UPDATE dbo.Tickets SET Estado = N'Rechazada' WHERE CodigoTicket = N'T00000007' AND ISNULL(Estado, N'') <> N'Rechazada'", "resumen", "INVALIDADA" },
            new[] { "3c4. UPDATE de FirmaSolucion", "UPDATE dbo.Tickets SET FirmaSolucion = N'Desk, Smart' WHERE CodigoTicket = N'T00000008' AND ISNULL(FirmaSolucion, N'') <> N'Desk, Smart'", "resumen", "INVALIDADA" },
            new[] { "3c5. UPDATE de FechaRegistro (un segundo)", "UPDATE dbo.Tickets SET FechaRegistro = DATEADD(SECOND, 1, FechaRegistro) WHERE CodigoTicket = N'T00000009'", "resumen", "INVALIDADA" },
            new[] { "3c6. UPDATE de Grupo", "UPDATE dbo.Tickets SET Grupo = N'Otro grupo' WHERE CodigoTicket = N'T00000010'", "resumen", "INVALIDADA" },
            new[] { "3c7. UPDATE de TipoRelacion", "UPDATE dbo.Tickets SET TipoRelacion = N'Otra' WHERE CodigoTicket = N'T00000011'", "resumen", "INVALIDADA" },
            new[] { "3c8. Cliente NULL -> '' (NULL distinto de vacio)", "UPDATE dbo.Tickets SET Cliente = N'' WHERE CodigoTicket = (SELECT MIN(CodigoTicket) FROM dbo.Tickets WHERE Cliente IS NULL)", "resumen", "INVALIDADA" },
            new[] { "3c9. espacio al final de Tienda", "UPDATE dbo.Tickets SET Tienda = Tienda + N' ' WHERE CodigoTicket = (SELECT MIN(CodigoTicket) FROM dbo.Tickets WHERE Tienda IS NOT NULL)", "resumen", "INVALIDADA" },
            new[] { "3c10. UPDATE de Caducada (solo Aplica de vw_TicketsMesBase)",
                    "UPDATE dbo.Tickets SET Caducada = CASE WHEN Caducada = 1 THEN 0 ELSE 1 END WHERE CodigoTicket = N'T00000012'", "resumen", "INVALIDADA" },
            new[] { "3c11. Caducada NULL -> 0", "UPDATE dbo.Tickets SET Caducada = 0 WHERE CodigoTicket = (SELECT MIN(CodigoTicket) FROM dbo.Tickets WHERE Caducada IS NULL)", "resumen", "INVALIDADA" },
            new[] { "3d. intercambio de Categoria entre dos tickets",
                    "UPDATE t SET Categoria = CASE t.CodigoTicket WHEN N'T00000200' THEN o.b ELSE o.a END FROM dbo.Tickets AS t " +
                    "CROSS JOIN (SELECT a = MAX(CASE WHEN CodigoTicket = N'T00000200' THEN Categoria END), b = MAX(CASE WHEN CodigoTicket = N'T00000201' THEN Categoria END) " +
                    "FROM dbo.Tickets WHERE CodigoTicket IN (N'T00000200', N'T00000201')) AS o WHERE t.CodigoTicket IN (N'T00000200', N'T00000201')", "resumen", "INVALIDADA" },
            new[] { "3d2. intercambio de Tipo y Cliente entre dos tickets a la vez",
                    "UPDATE t SET Tipo = CASE t.CodigoTicket WHEN N'T00000210' THEN o.tb ELSE o.ta END, Cliente = CASE t.CodigoTicket WHEN N'T00000210' THEN o.cb ELSE o.ca END FROM dbo.Tickets AS t " +
                    "CROSS JOIN (SELECT ta = MAX(CASE WHEN CodigoTicket = N'T00000210' THEN Tipo END), tb = MAX(CASE WHEN CodigoTicket = N'T00000213' THEN Tipo END), " +
                    "ca = MAX(CASE WHEN CodigoTicket = N'T00000210' THEN Cliente END), cb = MAX(CASE WHEN CodigoTicket = N'T00000213' THEN Cliente END) " +
                    "FROM dbo.Tickets WHERE CodigoTicket IN (N'T00000210', N'T00000213')) AS o WHERE t.CodigoTicket IN (N'T00000210', N'T00000213')", "resumen", "INVALIDADA" },
            new[] { "3p. solo mayusculas en Categoria", "UPDATE dbo.Tickets SET Categoria = UPPER(Categoria) WHERE CodigoTicket = N'T00000110' AND Categoria <> UPPER(Categoria) COLLATE Latin1_General_BIN2", "resumen", "INVALIDADA" },
            new[] { "3e. DELETE de un ticket (cambia el conteo: el sitio lo ve al momento)", "DELETE dbo.Tickets WHERE CodigoTicket = N'T00000300'", "vivo-sello", "INVALIDADA" },
            new[] { "3f. INSERT con FechaUltimaCargaDW vieja (cambia el conteo)",
                    "INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Grupo, Categoria, Tipo, TipoRelacion, Estado, FechaUltimaCargaDW) VALUES (N'Z1', SYSDATETIME(), N'G', N'/Nueva', N'Incidencia', N'Directa', N'Cerrado', '2000-01-01')", "vivo-sello", "INVALIDADA" },
            new[] { "3g. DELETE + INSERT (mismo conteo, corte viejo, misma suma de VersionFila)",
                    "DELETE dbo.Tickets WHERE CodigoTicket = N'T00000301'; INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Grupo, Categoria, Tipo, TipoRelacion, Estado, FechaUltimaCargaDW) VALUES (N'Z2', SYSDATETIME(), N'G', N'/Nueva', N'Incidencia', N'Directa', N'Cerrado', '2000-01-01')", "resumen", "INVALIDADA" },
            new[] { "3h. upsert como el ETL (FechaUltimaCargaDW + VersionFila): el sitio lo ve al momento",
                    "UPDATE dbo.Tickets SET Estado = N'Cerrado', FechaUltimaCargaDW = DATEADD(DAY, 1, SYSDATETIME()), VersionFila = VersionFila + 1 WHERE CodigoTicket = N'T00000400'", "vivo-sello", "INVALIDADA" },
            new[] { "3h2. el ETL reescribe una fila con los MISMOS valores (corte nuevo): el sitio va en vivo hasta recalcular",
                    "UPDATE dbo.Tickets SET FechaUltimaCargaDW = DATEADD(DAY, 2, SYSDATETIME()), VersionFila = VersionFila + 1 WHERE CodigoTicket = N'T00000401'", "vivo-sello", "INVALIDADA" },
            new[] { "3i. UPDATE de Titulo (no llega a ninguna salida)", "UPDATE dbo.Tickets SET Titulo = N'otro titulo' WHERE CodigoTicket = N'T00000500'", "resumen", "VIGENTE" },
            new[] { "3j. UPDATE de Subestado (no llega a ninguna salida)", "UPDATE dbo.Tickets SET Subestado = N'otro' WHERE CodigoTicket = N'T00000501'", "resumen", "VIGENTE" } };
        foreach (var c in casos)
        {
            Calcular(cn);
            var antes = Vigente(cn);
            Exec(cn, c[1]);
            var despues = Vigente(cn);
            var verif = Verificar(cn).Split('|')[0];
            var trasVerif = Vigente(cn).Split('|')[0];
            Chk(c[0], "resumen|" + c[2] + "|" + c[3] + "|" + (c[3] == "VIGENTE" ? c[2] : "vivo-invalidada"),
                antes.Split('|')[0] + "|" + despues.Split('|')[0] + "|" + verif + "|" + trasVerif);
        }

        CaducadaMes(cn);

        // Escritor distinto: otra cuenta con solo db_datawriter (como PROACTIVANETAD en QA).
        Calcular(cn);
        Exec(cn, "CREATE USER escritor_prueba WITHOUT LOGIN; ALTER ROLE db_datawriter ADD MEMBER escritor_prueba; ALTER ROLE db_datareader ADD MEMBER escritor_prueba;");
        Exec(cn, "EXECUTE AS USER = N'escritor_prueba'; UPDATE dbo.Tickets SET Categoria = N'/Por otra cuenta' WHERE CodigoTicket = N'T00000120'; REVERT;");
        Chk("3q. otra cuenta (db_datawriter) cambia Categoria: la verificacion lo ve", "INVALIDADA", Verificar(cn).Split('|')[0]);
        Exec(cn, "DROP USER escritor_prueba");

        Chk("3k. tras recalcular vuelve a resumen, con generacion nueva", "PUBLICADA|resumen", Calcular(cn).Split('|')[0] + "|" + Vigente(cn).Split('|')[0]);
        Chk("3r. verificar sin cambios: VIGENTE y anota la hora", "VIGENTE|True", Verificar(cn).Split('|')[0] + "|" +
            (Escalar(cn, "SELECT VerificadaEn FROM dbo.ExpResumenGeneracion g JOIN dbo.ExpResumenPublicado p ON p.GeneracionId = g.GeneracionId") is DateTime));
        var g = Publicada(cn);
        Igual("3l. tras las escrituras, SLOT del resumen = COMPLETA en vivo", VivoSlot(cn), ResSlot(cn, g, null));
        Igual("3m. TI 2026 del resumen = TI original en vivo", VivoTiOriginal(cn, 2026), ResTi(cn, g, 2026, null));
        Chk("3n. se conservan solo la publicada y la anterior", "2",
            Convert.ToString(Escalar(cn, "SELECT COUNT(DISTINCT GeneracionId) FROM dbo.ExpResumenDia")));
        Chk("3o. una sola generacion PUBLICADA (la anterior, RETIRADA o INVALIDADA, con sus filas)", "1|True",
            Escalar(cn, "SELECT COUNT(*) FROM dbo.ExpResumenGeneracion WHERE Estado = 'PUBLICADA'") + "|" +
            (new[] { "RETIRADA", "INVALIDADA" }.Contains(Convert.ToString(Escalar(cn, "SELECT g.Estado FROM dbo.ExpResumenGeneracion g JOIN dbo.ExpResumenPublicado p ON p.Anterior = g.GeneracionId")))));
        Chk("3s. la firma SHA2 es determinista (dos lecturas seguidas iguales)", "True",
            (Fila(cn, "SELECT * FROM dbo.fn_Exp_FirmaTickets()") == Fila(cn, "SELECT * FROM dbo.fn_Exp_FirmaTickets()")).ToString());
    }

    // Caducada solo cambia el Aplica de vw_TicketsMesBase. El sitio suma vw_TBMesCAT
    // sobre todos los Aplica, asi que MES y SLOT no cambian de valor; lo que importa
    // es que el resumen no se siga sirviendo sin haberlo comprobado.
    static void CaducadaMes(SqlConnection cn)
    {
        const int anio = 2026;
        Calcular(cn);
        var cod = Convert.ToString(Escalar(cn, "SELECT MIN(CodigoTicket) FROM dbo.vw_Tickets WHERE YEAR(FechaRegistro) = " + anio + " AND Caducada = 0"));
        const string APLICA = "SELECT COUNT_BIG(*) FROM dbo.vw_TicketsMesBase WHERE Anio = 2026 AND Aplica = N'No'";
        var slot0 = VivoSlot(cn); var mes0 = VivoMes(cn, anio); var no0 = Convert.ToInt64(Escalar(cn, APLICA));
        Exec(cn, "UPDATE dbo.Tickets SET Caducada = 1 WHERE CodigoTicket = N'" + cod + "'");
        Chk("3t. Caducada 0 -> 1 en un ticket de " + anio + ": el ticket cambia de Aplica en vw_TicketsMesBase", "1",
            (Convert.ToInt64(Escalar(cn, APLICA)) - no0).ToString(CultureInfo.InvariantCulture));
        Chk("3u. ...el sello ligero no lo ve; la verificacion SHA2 si, y el sitio va en vivo", "resumen|INVALIDADA|vivo-invalidada",
            Vigente(cn).Split('|')[0] + "|" + Verificar(cn).Split('|')[0] + "|" + Vigente(cn));
        Igual("3v. MES " + anio + " en vivo no cambia de valor (el sitio suma todos los Aplica)", mes0, VivoMes(cn, anio));
        Igual("3w. SLOT en vivo no cambia (vw_TicketsSlotsBase no lee Caducada)", slot0, VivoSlot(cn));
        Chk("3x. recalcular publica y vuelve a resumen", "PUBLICADA|resumen", Calcular(cn).Split('|')[0] + "|" + Vigente(cn).Split('|')[0]);
        var g = Publicada(cn);
        Igual("3y. MES " + anio + " del resumen recalculado = vw_TBMesCAT", VivoMes(cn, anio), ResMes(cn, g, anio));
        Igual("3z. SLOT del resumen recalculado = COMPLETA", VivoSlot(cn), ResSlot(cn, g, null));
    }

    // ---- 12. exclusion SorIA 'Desk, Smart' de vw_TicketsMesBase, en una base aparte
    // La vw_Tickets de la replica (QA, 2026-11-28) ya saca toda FirmaSolucion 'Desk, Smart'
    // y todo Estado 'Rechazada'; con ella la exclusion de las vistas base nunca quita nada
    // y las secciones 2 y 11 no la ejercitan. Aqui vw_Tickets deja pasar esos tickets (como
    // lo haria una vw_Tickets que cambie) para probar la logica de tres valores del WHERE:
    // NOT (SorIA AND 'Desk, Smart' AND Estado NOT IN ('Rechazada')) deja Rechazada y saca
    // NULL (el NOT da UNKNOWN) y cualquier otro Estado.
    const string CAT_SORIA = "/Prueba SorIA/Estado/Hoja";

    static List<string> DeCatSoria(List<string> filas, int saltar)
    {
        return filas.Select(f => string.Join("|", f.Split('|').Skip(saltar)))
                    .Where(f => f.Split('|')[1].IndexOf("Prueba SorIA", StringComparison.OrdinalIgnoreCase) >= 0).ToList();
    }

    static string Conteos(List<string> filas)
    {
        return string.Join(";", filas.Select(f => { var p = f.Split('|'); return p[0] + ":" + string.Join("|", p.Skip(2)); }));
    }

    static void ExclusionSoria(string carpeta)
    {
        Console.WriteLine("\n==== 12. exclusion SorIA 'Desk, Smart' del mes (Estado Rechazada / NULL / otro)");
        string db = "ResumenProto_soria_" + Guid.NewGuid().ToString("N").Substring(0, 8);
        try
        {
            CrearBase(db, carpeta, 20000);
            using (var cn = Abrir(db))
            {
                var def = Convert.ToString(Escalar(cn, "SELECT OBJECT_DEFINITION(OBJECT_ID(N'dbo.vw_Tickets'))"));
                foreach (var linea in new[] { "AND ISNULL(t.Estado, N'') <> N'Rechazada'", "AND ISNULL(t.FirmaSolucion, N'') <> N'Desk, Smart'" })
                {
                    if (def.Split(new[] { linea }, StringSplitOptions.None).Length != 2) throw new InvalidOperationException("vw_Tickets: se esperaba una sola vez " + linea);
                    def = def.Replace(linea, "");
                }
                Exec(cn, Regex.Replace(def, @"CREATE\s+VIEW", "ALTER VIEW", RegexOptions.IgnoreCase));
                Exec(cn, "EXEC sp_refreshview N'dbo.vw_TicketsSlotsBase'; EXEC sp_refreshview N'dbo.vw_TBSlotCAT'; EXEC sp_refreshview N'dbo.vw_TicketsMesBase'; EXEC sp_refreshview N'dbo.vw_TBMesCAT';");
                Exec(cn, REGISTRAR);
                // 3 tipos x 3 firmas x 3 estados, hace 3 dias (Slot 0, mes del año en curso).
                Exec(cn, @"
DECLARE @f DATETIME2(0) = DATEADD(HOUR, 12, CONVERT(DATETIME2(0), DATEADD(DAY, -3, CONVERT(DATE, DATEADD(HOUR, -6, SYSUTCDATETIME())))));
INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Grupo, Categoria, Tipo, TipoRelacion, Estado, Subestado, FirmaSolucion,
                    TecnicoSegundaLinea, Tienda, Cliente, Sucursal, Titulo, FechaUltimaModificacion, FechaUltimaCargaDW)
SELECT N'Z' + CONVERT(NVARCHAR(30), ROW_NUMBER() OVER (ORDER BY t.i, f.i, e.i)), @f, N'Grupo prueba SorIA', N'" + CAT_SORIA + @"',
       t.t, N'Directa', e.e, N'S', f.f, N'T', N'Oficina', N'Otro', N'Su', N'SorIA', SYSDATETIME(), '2026-01-01'
FROM (VALUES (1, N'SorIA Peticiones'), (2, N'SorIA Incidentes'), (3, N'Incidencia')) AS t(i, t)
CROSS JOIN (VALUES (1, N'Desk, Smart'), (2, N'Usuario'), (3, NULL)) AS f(i, f)
CROSS JOIN (VALUES (1, N'Rechazada'), (2, NULL), (3, N'Cerrado')) AS e(i, e);");
                var fecha = Convert.ToDateTime(Escalar(cn, "SELECT MIN(FechaRegistro) FROM dbo.Tickets WHERE Categoria = N'" + CAT_SORIA + "'"));
                int anio = fecha.Year, mes = fecha.Month;

                Chk("12a. los 27 tickets de prueba llegan a vw_Tickets (la exclusion no ocurre antes)", "27",
                    Convert.ToString(Escalar(cn, "SELECT COUNT(*) FROM dbo.vw_Tickets WHERE Categoria = N'" + CAT_SORIA + "'")));
                Chk("12b. vw_TicketsMesBase (WHERE de QA): SorIA 'Desk, Smart' por Estado; los demas, todos", "Cerrado:0|NULL:0|Rechazada:2 / 21 de 21",
                    Convert.ToString(Escalar(cn,
                        "SELECT STRING_AGG(x, '|') WITHIN GROUP (ORDER BY x) FROM (SELECT x = ISNULL(t.Estado, N'NULL') + N':' + CONVERT(NVARCHAR(10), COUNT(b.CodigoTicket)) " +
                        "FROM dbo.vw_Tickets AS t LEFT JOIN dbo.vw_TicketsMesBase AS b ON b.CodigoTicket = t.CodigoTicket " +
                        "WHERE t.Categoria = N'" + CAT_SORIA + "' AND t.FirmaSolucion = N'Desk, Smart' AND t.Tipo LIKE N'SorIA%' GROUP BY t.Estado) AS q")) + " / " +
                    Convert.ToString(Escalar(cn,
                        "SELECT CONVERT(NVARCHAR(10), COUNT(b.CodigoTicket)) + N' de ' + CONVERT(NVARCHAR(10), COUNT(*)) FROM dbo.vw_Tickets AS t " +
                        "LEFT JOIN dbo.vw_TicketsMesBase AS b ON b.CodigoTicket = t.CodigoTicket " +
                        "WHERE t.Categoria = N'" + CAT_SORIA + "' AND NOT (ISNULL(t.FirmaSolucion, N'') = N'Desk, Smart' AND t.Tipo LIKE N'SorIA%')")));

                // Inc|SorInc|Pet|SorPet|Total: 9 incidencias; 7 de cada SorIA (3 'Usuario' + 3 NULL + 1 'Desk, Smart' Rechazada).
                string esperado = mes + ":9|7|0|7|23";
                Chk("12c. MES en vivo (vw_TBMesCAT) de la categoria", esperado, Conteos(DeCatSoria(VivoMes(cn, anio), 0)));
                var comb = Filas(cn, Cmd(LecturaCombinada(), anio), "");
                Chk("12d. MES de LECTURA_COMBINADA", esperado, Conteos(DeCatSoria(comb.Where(f => f.StartsWith("1|")).ToList(), 1)));
                Chk("12e. SLOT: LECTURA_SLOT_CAT y LECTURA_COMBINADA (la vista de SLOT excluye lo mismo)", "0:9|7|0|7|23 / 0:9|7|0|7|23",
                    Conteos(DeCatSoria(VivoSlot(cn), 0)) + " / " + Conteos(DeCatSoria(comb.Where(f => f.StartsWith("0|")).ToList(), 1)));

                // Sin el filtro nuevo, COMBINADA contaria los 4 excluidos: la prueba lo distingue.
                const string FILTRO = "              AND NOT (t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes') " +
                                      "                       AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart' AND t.Estado <> 'Rechazada') ";
                var sinFiltro = LecturaCombinada();
                if (sinFiltro.Split(new[] { FILTRO }, StringSplitOptions.None).Length != 2) throw new InvalidOperationException("LECTURA_COMBINADA: filtro SorIA no encontrado una sola vez");
                sinFiltro = sinFiltro.Replace(FILTRO, "");
                Chk("12f. (control) COMBINADA sin el filtro daria 27 en el mes: el caso detecta la falta", mes + ":9|9|0|9|27",
                    Conteos(DeCatSoria(Filas(cn, Cmd(sinFiltro, anio), "").Where(f => f.StartsWith("1|")).ToList(), 1)));

                ExperienciaQueries.CombinadaForzada = false;
                var vo = SitioVol(cn, anio, null);
                ExperienciaQueries.CombinadaForzada = null;
                var vc = SitioVol(cn, anio, null);
                Chk("12g. fuentes del sitio", "original|combinada", vo.Key + "|" + vc.Key);
                Igual("12h. " + anio + " volumen combinada = original (lo que recibe Replegar)", vo.Value, vc.Value);

                Chk("12i. calcular el resumen con estos tickets", "PUBLICADA|resumen", Calcular(cn).Split('|')[0] + "|" + Vigente(cn).Split('|')[0]);
                var g = Publicada(cn);
                Chk("12j. MES del resumen de la categoria", esperado, Conteos(DeCatSoria(ResMes(cn, g, anio), 0)));
                Igual("12k. MES " + anio + " del resumen = vw_TBMesCAT", VivoMes(cn, anio), ResMes(cn, g, anio));
                Igual("12l. SLOT del resumen = COMPLETA", VivoSlot(cn), ResSlot(cn, g, null));
                Igual("12m. " + anio + " volumen del sitio con resumen = original", vo.Value, SitioVol(cn, anio, g).Value);
            }
        }
        catch (Exception ex) { fallos++; Console.WriteLine("FALLA excepcion " + ex); }
        finally { ExperienciaQueries.CombinadaForzada = null; BorrarBase(db); }
    }

    // ---- 4. definiciones, version y regla
    static void Definiciones(SqlConnection cn)
    {
        Console.WriteLine("\n==== 4. definiciones, version y regla invalidan el resumen");
        Calcular(cn);
        // fn_NormalizaCategoria no se puede alterar: fn_CategoriaC1 la tiene con SCHEMABINDING.
        var def = Convert.ToString(Escalar(cn, "SELECT OBJECT_DEFINITION(OBJECT_ID(N'dbo.fn_CategoriaC1'))"));
        var alt = Regex.Replace(def, @"CREATE\s+FUNCTION", "ALTER FUNCTION", RegexOptions.IgnoreCase);
        Exec(cn, alt.Replace("RETURNS", "/* cambio */ RETURNS"));
        Chk("4a. fn_CategoriaC1 cambiada (solo un comentario): vivo", "vivo-definicion", Vigente(cn));
        Chk("4b. ...y el calculo no publica", "DEFINICION", Calcular(cn).Split('|')[0]);
        // Revertir con ALTER no deja el texto guardado igual que el original (OBJECT_DEFINITION
        // guarda lo que se mando): toda vuelta atras pasa por validar y registrar de nuevo.
        Exec(cn, alt);
        Chk("4c. revertida con ALTER: el texto guardado ya no es el registrado, sigue en vivo", "vivo-definicion", Vigente(cn));
        Exec(cn, REGISTRAR);
        Chk("4d. registrada de nuevo: la generacion publicada se calculo con otro registro, sigue en vivo", "vivo-definicion", Vigente(cn));
        Chk("4e. recalcular publica y vuelve a resumen", "PUBLICADA|resumen", Calcular(cn).Split('|')[0] + "|" + Vigente(cn).Split('|')[0]);
        var vt = Convert.ToString(Escalar(cn, "SELECT OBJECT_DEFINITION(OBJECT_ID(N'dbo.vw_TBMesCAT'))"));
        Exec(cn, Regex.Replace(vt, @"CREATE\s+VIEW", "ALTER VIEW", RegexOptions.IgnoreCase).Replace("COUNT_BIG(*)", "COUNT_BIG(*) /* v2 */"));
        Chk("4f. vw_TBMesCAT cambiada (la del mes en vivo): vivo", "vivo-definicion", Vigente(cn));
        Exec(cn, REGISTRAR);
        Calcular(cn);
        using (var c = new SqlCommand("dbo.usp_Exp_ResumenVigente", cn) { CommandType = CommandType.StoredProcedure })
        {
            c.Parameters.AddWithValue("@VersionCalculo", ResumenSql.VersionCalculo + 1);
            c.Parameters.AddWithValue("@ReglaTi", ResumenSql.ReglaTi());
            Chk("4g. el sitio espera otra VersionCalculo: vivo", "NULL|[version]", string.Join("|", Filas(cn, c, "")[0].Split('|').Take(2)));
        }
        using (var c = new SqlCommand("dbo.usp_Exp_ResumenVigente", cn) { CommandType = CommandType.StoredProcedure })
        {
            c.Parameters.AddWithValue("@VersionCalculo", ResumenSql.VersionCalculo);
            c.Parameters.AddWithValue("@ReglaTi", ResumenSql.ReglaTi().Replace("OAT", "OAX"));
            Chk("4h. el sitio trae otra regla TI a TI: vivo", "NULL|[regla]", string.Join("|", Filas(cn, c, "")[0].Split('|').Take(2)));
        }
        Exec(cn, "UPDATE dbo.ExpResumenDefinicion SET HashEsperado = 0x00 WHERE Objeto = N'dbo.fn_CategoriaC1'");
        Chk("4i. registro alterado (no coincide con la definicion actual): vivo", "vivo-definicion", Vigente(cn));
        Exec(cn, "UPDATE dbo.ExpResumenDefinicion SET HashEsperado = HASHBYTES('SHA2_256', OBJECT_DEFINITION(OBJECT_ID(Objeto))) WHERE Objeto = N'dbo.fn_CategoriaC1'");
        Chk("4j. registro corregido al mismo valor: resumen", "resumen", Vigente(cn).Split('|')[0]);
        Exec(cn, "DELETE dbo.ExpResumenDefinicion WHERE Objeto = N'dbo.vw_TBSlotCAT'");
        Chk("4k. un objeto menos en el registro: la firma no es la de la generacion: vivo", "vivo-definicion", Vigente(cn));
        Exec(cn, "INSERT dbo.ExpResumenDefinicion (Objeto, HashEsperado) SELECT N'dbo.vw_TBSlotCAT', HASHBYTES('SHA2_256', OBJECT_DEFINITION(OBJECT_ID(N'dbo.vw_TBSlotCAT')))");
        Chk("4l. restaurado: resumen", "resumen", Vigente(cn).Split('|')[0]);
    }

    const string REGISTRAR =
        "UPDATE dbo.ExpResumenDefinicion SET HashEsperado = HASHBYTES('SHA2_256', OBJECT_DEFINITION(OBJECT_ID(Objeto))), RegistradoEn = SYSDATETIME()";

    // ---- 5. la cuenta del sitio no necesita VIEW DEFINITION
    static void SinViewDefinition(SqlConnection cn)
    {
        Console.WriteLine("\n==== 5. cuenta del sitio sin VIEW DEFINITION ni SELECT en dbo.Tickets");
        Exec(cn, "CREATE USER sitio_prueba WITHOUT LOGIN; GRANT EXECUTE ON dbo.usp_Exp_ResumenVigente TO sitio_prueba; " +
                 "GRANT SELECT ON dbo.ExpResumenDia TO sitio_prueba; GRANT SELECT ON dbo.ExpResumenCategoria TO sitio_prueba;");
        Exec(cn, "EXECUTE AS USER = N'sitio_prueba'");
        try
        {
            Chk("5a. sin VIEW DEFINITION: OBJECT_DEFINITION da NULL", "NULL", V2(Escalar(cn, "SELECT OBJECT_DEFINITION(OBJECT_ID(N'dbo.fn_NormalizaCategoria'))")));
            Chk("5b. ...y aun asi usp_Exp_ResumenVigente decide (EXECUTE AS OWNER)", "resumen", Vigente(cn).Split('|')[0]);
            var g = ExperienciaResumen.LeerSello(cn).Generacion ?? -1;
            Chk("5c. ...y puede leer el resumen", "True", (ResSlot(cn, g, null).Count > 0).ToString());
            string err = "sin error";
            try { Escalar(cn, "SELECT COUNT(*) FROM dbo.Tickets"); } catch (SqlException ex) { err = "error " + ex.Number; }
            Chk("5d. (control) sin SELECT directo en dbo.Tickets", "error 229", err);
        }
        finally { Exec(cn, "REVERT"); }
        Exec(cn, "DROP USER sitio_prueba");
    }

    static string V2(object o) { return o == null || o is DBNull ? "NULL" : Convert.ToString(o); }

    // ---- 6. atomicidad, fallas, cambios durante el calculo, concurrencia del calculo
    static Task<string> EnOtraSesion(string db, string sql, ConcurrentDictionary<string, int> spid, string clave)
    {
        return Task.Run(() =>
        {
            using (var c = Abrir(db))
            {
                if (spid != null) spid[clave] = Convert.ToInt32(Escalar(c, "SELECT @@SPID"));
                try { return Fila(c, sql); }
                catch (SqlException ex) { return "error " + ex.Number + " " + Corta(ex.Message, 80); }
            }
        });
    }

    static void EsperarWaitfor(SqlConnection cn, int spid)
    {
        var sw = Stopwatch.StartNew();
        while (sw.Elapsed.TotalSeconds < 300)
        {
            if (Convert.ToInt32(Escalar(cn, "SELECT COUNT(*) FROM sys.dm_exec_requests WHERE session_id = " + spid + " AND wait_type = N'WAITFOR'")) > 0) return;
            Thread.Sleep(100);
        }
        throw new TimeoutException("la otra sesion no llego a la pausa");
    }

    static void Atomicidad(string db)
    {
        Console.WriteLine("\n==== 6. atomicidad y fallas");
        using (var cn = Abrir(db))
        {
            Calcular(cn);
            var g0 = Publicada(cn);
            var slot0 = ResSlot(cn, g0, null);
            var spid = new ConcurrentDictionary<string, int>();

            // 6a-6d: pausa con los datos ya copiados y sin publicar.
            var t = EnOtraSesion(db, "EXEC dbo.usp_Exp_CalcularResumenVolumen @PruebaPausa = '00:00:08', @PruebaPausaEn = 2", spid, "a");
            while (!spid.ContainsKey("a")) Thread.Sleep(20);
            EsperarWaitfor(cn, spid["a"]);
            var gn = Convert.ToInt32(Escalar(cn, "SELECT MAX(GeneracionId) FROM dbo.ExpResumenGeneracion"));
            Chk("6a. a media copia: la nueva generacion tiene filas pero esta CALCULANDO", "CALCULANDO|True",
                Escalar(cn, "SELECT Estado FROM dbo.ExpResumenGeneracion WHERE GeneracionId = " + gn) + "|" +
                (Convert.ToInt32(Escalar(cn, "SELECT COUNT(*) FROM dbo.ExpResumenDia WHERE GeneracionId = " + gn)) > 0));
            Chk("6b. ...el puntero y el sitio siguen en la anterior", g0 + "|resumen|" + g0, Publicada(cn) + "|" + Vigente(cn));
            Chk("6c. ...un segundo calculo no espera ni pisa: OCUPADO", "OCUPADO|NULL", Calcular(cn));
            Chk("6d. al terminar publica la nueva", "PUBLICADA|" + gn, t.Result);
            Igual("6e. la nueva da lo mismo (sin cambios de datos)", slot0, ResSlot(cn, gn, null));

            // 6f-6h: fallas inyectadas.
            var g1 = Publicada(cn);
            foreach (var punto in new[] { 1, 2 })
            {
                string err = "sin error";
                try { Calcular(cn, "@PruebaFallaEn = " + punto); } catch (SqlException ex) { err = "error " + ex.Number; }
                var gf = Convert.ToInt32(Escalar(cn, "SELECT MAX(GeneracionId) FROM dbo.ExpResumenGeneracion"));
                Chk("6f. falla en el punto " + punto + ": error, FALLIDA con mensaje, puntero intacto, sitio en la anterior",
                    "error 5000" + punto + "|FALLIDA|True|" + g1 + "|resumen|" + g1,
                    err + "|" + Escalar(cn, "SELECT Estado FROM dbo.ExpResumenGeneracion WHERE GeneracionId = " + gf) + "|" +
                    (Convert.ToString(Escalar(cn, "SELECT Mensaje FROM dbo.ExpResumenGeneracion WHERE GeneracionId = " + gf)).Contains("falla de prueba")) + "|" +
                    Publicada(cn) + "|" + Vigente(cn));
            }
            Chk("6g. tras las fallas el candado quedo libre (otro calculo corre)", "PUBLICADA", Calcular(cn).Split('|')[0]);
            Chk("6h. las filas de las fallidas se borraron en el retiro", "0",
                Convert.ToString(Escalar(cn, "SELECT COUNT(*) FROM dbo.ExpResumenDia d JOIN dbo.ExpResumenGeneracion g ON g.GeneracionId = d.GeneracionId WHERE g.Estado = 'FALLIDA'")));

            // 6i: los tickets cambian durante el calculo.
            var g2 = Publicada(cn);
            spid.Clear();
            t = EnOtraSesion(db, "EXEC dbo.usp_Exp_CalcularResumenVolumen @PruebaPausa = '00:00:05', @PruebaPausaEn = 1", spid, "b");
            while (!spid.ContainsKey("b")) Thread.Sleep(20);
            EsperarWaitfor(cn, spid["b"]);
            Exec(cn, "UPDATE dbo.Tickets SET Categoria = N'/Durante/Calculo' WHERE CodigoTicket = N'T00000600'");
            Chk("6i. cambio durante el calculo: DESCARTADA, puntero intacto, la anterior INVALIDADA, el sitio en vivo",
                "DESCARTADA|" + g2 + "|vivo-invalidada", t.Result.Split('|')[0] + "|" + Publicada(cn) + "|" + Vigente(cn));
            Chk("6j. el siguiente calculo publica y vuelve a resumen", "PUBLICADA|resumen", Calcular(cn).Split('|')[0] + "|" + Vigente(cn).Split('|')[0]);

            // 6k: cambio durante el calculo que el sello ligero NO ve (proceso ajeno al
            // ETL): lo ve la firma SHA2 del segundo sello y no publica.
            var g3 = Publicada(cn);
            spid.Clear();
            t = EnOtraSesion(db, "EXEC dbo.usp_Exp_CalcularResumenVolumen @PruebaPausa = '00:00:05', @PruebaPausaEn = 1", spid, "c");
            while (!spid.ContainsKey("c")) Thread.Sleep(20);
            EsperarWaitfor(cn, spid["c"]);
            Exec(cn, "UPDATE dbo.Tickets SET Tipo = N'SorIA Peticiones' WHERE CodigoTicket = N'T00000601' AND ISNULL(Tipo, N'') <> N'SorIA Peticiones'");
            Chk("6k. cambio sin sello ligero durante el calculo: DESCARTADA por la firma SHA2, puntero intacto",
                "DESCARTADA|" + g3, t.Result.Split('|')[0] + "|" + Publicada(cn));
            Chk("6l. ...y la misma firma invalida la anterior: el sitio va en vivo sin esperar a verificar",
                "vivo-invalidada|INVALIDADA|SIN_PUBLICAR",
                Vigente(cn) + "|" + Escalar(cn, "SELECT Estado FROM dbo.ExpResumenGeneracion WHERE GeneracionId = " + g3) + "|" + Verificar(cn).Split('|')[0]);
            Chk("6m. recalcular publica y vuelve a resumen", "PUBLICADA|resumen", Calcular(cn).Split('|')[0] + "|" + Vigente(cn).Split('|')[0]);
            Chk("6n. verificar mientras calcula: OCUPADO (comparten candado)", "True", VerificarOcupado(db, cn).ToString());
        }
    }

    static bool VerificarOcupado(string db, SqlConnection cn)
    {
        var spid = new ConcurrentDictionary<string, int>();
        var t = EnOtraSesion(db, "EXEC dbo.usp_Exp_CalcularResumenVolumen @PruebaPausa = '00:00:04', @PruebaPausaEn = 2", spid, "v");
        while (!spid.ContainsKey("v")) Thread.Sleep(20);
        EsperarWaitfor(cn, spid["v"]);
        var r = Verificar(cn).Split('|')[0];
        return r == "OCUPADO" && t.Result.StartsWith("PUBLICADA");
    }

    // ---- 7. lectores concurrentes mientras se republica
    static void LectoresConcurrentes(string db)
    {
        Console.WriteLine("\n==== 7. lectores concurrentes durante 6 republicaciones con datos distintos");
        var esperado = new ConcurrentDictionary<int, string>();
        var leidas = new ConcurrentBag<KeyValuePair<int, string>>();
        int vivos = 0, errores = 0; double maxMs = 0; var candado = new object();
        using (var cn = Abrir(db))
        {
            Calcular(cn);
            var g = Publicada(cn);
            esperado[g] = Huella(ResSlot(cn, g, null));
            var fin = new CancellationTokenSource();
            var lectores = Enumerable.Range(0, 3).Select(i => Task.Run(() =>
            {
                using (var c = Abrir(db))
                    while (!fin.IsCancellationRequested)
                    {
                        try
                        {
                            var sw = Stopwatch.StartNew();
                            var e = ExperienciaResumen.LeerSello(c);
                            if (e.Generacion.HasValue) leidas.Add(new KeyValuePair<int, string>(e.Generacion.Value, Huella(ResSlot(c, e.Generacion.Value, null))));
                            else Interlocked.Increment(ref vivos);
                            lock (candado) maxMs = Math.Max(maxMs, sw.Elapsed.TotalMilliseconds);
                        }
                        catch (Exception) { Interlocked.Increment(ref errores); }
                    }
            })).ToArray();
            for (int k = 0; k < 6; k++)
            {
                Exec(cn, "INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Grupo, Categoria, Tipo, TipoRelacion, Estado) VALUES (N'C" + k + "', SYSDATETIME(), N'G', N'/Concurrente/" + k + "', N'Incidencia', N'Directa', N'Cerrado')");
                var r = Calcular(cn);
                var gn = Publicada(cn);
                esperado[gn] = Huella(ResSlot(cn, gn, null));
                Thread.Sleep(300);
            }
            fin.Cancel();
            Task.WaitAll(lectores);
            int malas = leidas.Count(l => !esperado.ContainsKey(l.Key) || esperado[l.Key] != l.Value);
            foreach (var l in leidas.Where(l => !esperado.ContainsKey(l.Key) || esperado[l.Key] != l.Value).Take(2))
            {
                var e1 = esperado.ContainsKey(l.Key) ? esperado[l.Key].Split('\n') : new string[0];
                var l1 = l.Value.Split('\n');
                Info("   mala: g" + l.Key + " solo esperadas: " + string.Join(" ; ", e1.Except(l1).Take(4)) + " || solo leidas: " + string.Join(" ; ", l1.Except(e1).Take(4)));
            }
            Chk("7a. cada lectura del resumen coincide exacto con UNA generacion completa", "0 malas, 0 errores",
                malas + " malas, " + errores + " errores");
            Chk("7b. hubo lecturas del resumen de varias generaciones", "True", (leidas.Select(l => l.Key).Distinct().Count() >= 3).ToString());
            Info("7. lecturas resumen=" + leidas.Count + " de " + leidas.Select(l => l.Key).Distinct().Count() + " generaciones, " +
                 "en vivo (sello distinto mientras recalculaba)=" + vivos + ", lectura mas lenta=" + maxMs.ToString("0", CultureInfo.InvariantCulture) + " ms");
        }
    }

    static string Huella(List<string> filas)
    {
        // Sin mayusculas: con categorias que solo difieren en mayusculas, el GROUP BY
        // (CI) elige cualquiera de las grafias en cada ejecucion, igual que en vivo
        // (ver "grafia" en Igual). Los conteos si deben coincidir exacto.
        return string.Join("\n", filas.Select(x => x.ToUpperInvariant()).OrderBy(x => x, StringComparer.Ordinal));
    }

    // ---- 8. calculo interrumpido (la sesion muere a media copia)
    static void Interrumpida(string db)
    {
        Console.WriteLine("\n==== 8. calculo interrumpido");
        using (var cn = Abrir(db))
        {
            Calcular(cn);
            var g0 = Publicada(cn);
            var spid = new ConcurrentDictionary<string, int>();
            var t = EnOtraSesion(db, "EXEC dbo.usp_Exp_CalcularResumenVolumen @PruebaPausa = '00:01:00', @PruebaPausaEn = 2", spid, "k");
            while (!spid.ContainsKey("k")) Thread.Sleep(20);
            EsperarWaitfor(cn, spid["k"]);
            var gk = Convert.ToInt32(Escalar(cn, "SELECT MAX(GeneracionId) FROM dbo.ExpResumenGeneracion"));
            using (var m = Abrir("master")) Exec(m, "KILL " + spid["k"]);
            var r = t.Result;
            Chk("8a. sesion muerta: la generacion queda CALCULANDO, puntero intacto, el sitio en la anterior",
                "CALCULANDO|" + g0 + "|resumen|" + g0,
                Escalar(cn, "SELECT Estado FROM dbo.ExpResumenGeneracion WHERE GeneracionId = " + gk) + "|" + Publicada(cn) + "|" + Vigente(cn));
            Chk("8b. el candado se libero con la sesion: el siguiente calculo publica", "PUBLICADA", Calcular(cn).Split('|')[0]);
            Chk("8c. ...y marco la interrumpida como FALLIDA y borro sus filas", "FALLIDA|interrumpida|0",
                Escalar(cn, "SELECT Estado FROM dbo.ExpResumenGeneracion WHERE GeneracionId = " + gk) + "|" +
                Escalar(cn, "SELECT Mensaje FROM dbo.ExpResumenGeneracion WHERE GeneracionId = " + gk) + "|" +
                Escalar(cn, "SELECT COUNT(*) FROM dbo.ExpResumenDia WHERE GeneracionId = " + gk));
        }
    }

    // ---- 9. rollback
    static void Rollback(string db)
    {
        Console.WriteLine("\n==== 9. rollback");
        using (var cn = Abrir(db))
        {
            const string HUELLA_FUENTE = "SELECT CONVERT(NVARCHAR(40), COUNT_BIG(*)) + N'|' + CONVERT(NVARCHAR(20), CHECKSUM_AGG(BINARY_CHECKSUM(*))) FROM dbo.Tickets";
            var antes = Convert.ToString(Escalar(cn, HUELLA_FUENTE));
            var vivo = VivoSlot(cn);
            Exec(cn, Plantilla.Rollback);
            Chk("9a. no queda ningun objeto del resumen (tablas, funciones, procedimientos)", "0",
                Convert.ToString(Escalar(cn, "SELECT COUNT(*) FROM sys.objects WHERE name LIKE N'%ExpResumen%' OR name LIKE N'%Exp[_]%Resumen%' OR name LIKE N'fn[_]Exp[_]%'")));
            Chk("9b. dbo.Tickets intacta", antes, Convert.ToString(Escalar(cn, HUELLA_FUENTE)));
            Chk("9c. el sitio cae a vivo (procedimiento inexistente = 2812)", "vivo-error2812", Vigente(cn));
            Chk("9c2. ...y su sello sigue siendo el ligero de siempre (corte y conteo)", "True",
                (ExperienciaResumen.LeerSello(cn).Llave() == ExperienciaCache.LeerSello(cn).Llave()).ToString());
            Igual("9d. y la lectura en vivo da lo mismo que antes", vivo, VivoSlot(cn));
            Exec(cn, Plantilla.Rollback);
            Chk("9e. rollback dos veces no falla", "ok", "ok");
            Exec(cn, ResumenSql.Objetos());
            Chk("9f. reinstalar despues del rollback y calcular", "PUBLICADA|resumen", Calcular(cn).Split('|')[0] + "|" + Vigente(cn).Split('|')[0]);
        }
    }

    // ---- 0. el SQL del sitio es el que se valido en QA (sin base)
    static void TextosValidadosEnQa(string carpetaSlot)
    {
        Console.WriteLine("\n==== 0. el SQL del sitio = el de los scripts de QA");
        var diag = Path.GetFullPath(Path.Combine(carpetaSlot, @"..\..\sql\diag"));
        var equiv = File.ReadAllText(Path.Combine(diag, "qa_equivalencia_ti_a_ti.sql"), Encoding.UTF8);
        var resumen = File.ReadAllText(Path.Combine(diag, "qa_resumen_volumen.sql"), Encoding.UTF8);
        string tiSlot, tiMes, tiNueva;
        using (var c = new SqlCommand()) tiSlot = TiOriginal(c, false);
        using (var c = new SqlCommand()) tiMes = TiOriginal(c, true);
        using (var c = new SqlCommand()) tiNueva = ExperienciaQueries.ConsultaTIaTI(c);
        Chk("0a. LECTURA_COMBINADA = @sqlCombinada de qa_equivalencia_ti_a_ti.sql (P2 PASS)", "True", equiv.Contains("@sqlCombinada NVARCHAR(MAX) = " + Lit(LecturaCombinada()) + ";").ToString());
        Chk("0b. ConsultaTIaTI = @sqlTiNueva (P1 PASS)", "True", equiv.Contains("@sqlTiNueva NVARCHAR(MAX) = " + Lit(tiNueva) + ";").ToString());
        Chk("0c. ConsultaTIaTIOriginal SLOT/mes = @sqlTiSlot/@sqlTiMes", "True|True",
            equiv.Contains("@sqlTiSlot NVARCHAR(MAX) = " + Lit(tiSlot) + ";") + "|" + equiv.Contains("@sqlTiMes NVARCHAR(MAX) = " + Lit(tiMes) + ";"));
        Chk("0d. LECTURA_SLOT_CAT y la lectura de mes = @sqlCompleta / @sqlMesVista", "True|True",
            equiv.Contains("@sqlCompleta NVARCHAR(MAX) = " + Lit(LecturaSlotCat()) + ";") + "|" + equiv.Contains("@sqlMesVista NVARCHAR(MAX) = " + Lit(MES_VISTA) + ";"));
        Chk("0e. calculo y lecturas del resumen = los de qa_resumen_volumen.sql (R2 PASS)", "True|True|True|True|True",
            resumen.Contains(Lit(ResumenSql.CalculoDia())) + "|" + resumen.Contains(Lit(ResumenSql.CalculoCategorias("#dia"))) + "|" +
            resumen.Contains(Lit(ExperienciaResumen.LecturaSlot("#dia_id", "#cat", false))) + "|" +
            resumen.Contains(Lit(ExperienciaResumen.LecturaMes("#dia_id", "#cat", false))) + "|" +
            resumen.Contains(Lit(ExperienciaResumen.LecturaTi("#dia_id", "#cat", false))));
    }

    // ---- 11. el sitio: de donde lee, respaldos, cache y sello con SQL real
    static string Fld(object o, string campo)
    {
        return Convert.ToString(o.GetType().GetField(campo, BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance).GetValue(o), CultureInfo.InvariantCulture);
    }

    static List<string> Vols(object lista, string pre)
    {
        var l = new List<string>();
        foreach (var v in (System.Collections.IEnumerable)lista)
            l.Add(pre + Fld(v, "Periodo") + "|" + Fld(v, "Llave") + "|" + Fld(v, "Inc") + "|" + Fld(v, "Pet") + "|" + Fld(v, "Total") + "|" + Fld(v, "Ti") + "|" + Fld(v, "TiPermisos"));
        return l;
    }

    static readonly MethodInfo M_VOL = typeof(ExperienciaQueries).GetMethod("LeerVolumenPrincipal", BindingFlags.NonPublic | BindingFlags.Static);
    static readonly MethodInfo M_TI = typeof(ExperienciaQueries).GetMethod("LeerTIaTIPrincipal", BindingFlags.NonPublic | BindingFlags.Static);

    // Volumen como lo arma Construir: filas finas de SLOT y de mes + fuente.
    static KeyValuePair<string, List<string>> SitioVol(SqlConnection cn, int anio, int? g)
    {
        object r;
        try { r = M_VOL.Invoke(null, new object[] { cn, anio, g, DiagnosticoTiempos.Apagado }); }
        catch (TargetInvocationException ex) { throw ex.InnerException; }
        var l = Vols(r.GetType().GetField("Slot").GetValue(r), "S|");
        l.AddRange(Vols(r.GetType().GetField("Mes").GetValue(r), "M|"));
        return new KeyValuePair<string, List<string>>(Fld(r, "Fuente"), l);
    }

    static KeyValuePair<string, List<string>> SitioTi(SqlConnection cn, int anio, int? g)
    {
        var a = new object[] { cn, anio, g, DiagnosticoTiempos.Apagado, null, null };
        string f;
        try { f = (string)M_TI.Invoke(null, a); }
        catch (TargetInvocationException ex) { throw ex.InnerException; }
        var l = Vols(a[4], "S|");
        l.AddRange(Vols(a[5], "M|"));
        return new KeyValuePair<string, List<string>>(f, l);
    }

    static void Sitio(string db)
    {
        Console.WriteLine("\n==== 11. el sitio (App_Code): fuentes, respaldos, cache");
        int anio = DateTime.UtcNow.AddHours(-6).Year;
        using (var cn = Abrir(db))
        {
            Calcular(cn);
            var g = Publicada(cn);
            ExperienciaQueries.CombinadaForzada = false; ExperienciaQueries.TiUnaPasadaForzada = false;
            var vol0 = SitioVol(cn, anio, null); var ti0 = SitioTi(cn, anio, null);
            ExperienciaQueries.CombinadaForzada = null; ExperienciaQueries.TiUnaPasadaForzada = null;
            Chk("11a. interruptores en 0: las lecturas de antes", "original|original", vol0.Key + "|" + ti0.Key);
            foreach (var a in new[] { anio - 1, anio })
            {
                ExperienciaQueries.CombinadaForzada = false; ExperienciaQueries.TiUnaPasadaForzada = false;
                var vo = SitioVol(cn, a, null); var to = SitioTi(cn, a, null);
                ExperienciaQueries.CombinadaForzada = null; ExperienciaQueries.TiUnaPasadaForzada = null;
                var vc = SitioVol(cn, a, null); var tc = SitioTi(cn, a, null);
                var vr = SitioVol(cn, a, g); var tr = SitioTi(cn, a, g);
                Chk("11b. " + a + " fuentes por omision y con resumen", "combinada|una-pasada|resumen|resumen", vc.Key + "|" + tc.Key + "|" + vr.Key + "|" + tr.Key);
                Igual("11c. " + a + " volumen combinada = original (lo que recibe Replegar)", vo.Value, vc.Value);
                Igual("11d. " + a + " volumen resumen = original", vo.Value, vr.Value);
                Igual("11e. " + a + " TI una pasada = original", to.Value, tc.Value);
                Igual("11f. " + a + " TI resumen = original", to.Value, tr.Value);
            }

            // Respaldos: la lectura nueva no puede correr (objeto inexistente = 208).
            ExperienciaQueries.SqlCombinadaForzado = "SELECT * FROM dbo.NoExiste_Prueba";
            ExperienciaQueries.SqlTiUnaPasadaForzado = "SELECT * FROM dbo.NoExiste_Prueba";
            try
            {
                var v = SitioVol(cn, anio, null); var t = SitioTi(cn, anio, null);
                Chk("11g. COMBINADA y una pasada fallan: caen a las de antes", "original-tras-error208|original-tras-error208", v.Key + "|" + t.Key);
                Igual("11h. ...con las mismas filas (volumen)", vol0.Value, v.Value);
                Igual("11i. ...con las mismas filas (TI)", ti0.Value, t.Value);
            }
            finally { ExperienciaQueries.SqlCombinadaForzado = null; ExperienciaQueries.SqlTiUnaPasadaForzado = null; }

            Exec(cn, "EXEC sp_rename N'dbo.ExpResumenDia', N'ExpResumenDia_fuera'");
            try
            {
                var v = SitioVol(cn, anio, g); var t = SitioTi(cn, anio, g);
                Chk("11j. el resumen no se puede leer: cae a combinada / una pasada", "combinada-tras-error208|una-pasada-tras-error208", v.Key + "|" + t.Key);
                Igual("11k. ...con las mismas filas", vol0.Value.Concat(ti0.Value).ToList(), v.Value.Concat(t.Value).ToList());
            }
            finally { Exec(cn, "EXEC sp_rename N'dbo.ExpResumenDia_fuera', N'ExpResumenDia'"); }

            // Un tiempo agotado no cae a la siguiente lectura (seria mas lenta): sale tal cual.
            ExperienciaQueries.SqlCombinadaForzado = "WAITFOR DELAY '00:00:45'; SELECT 1";
            string err = "sin error";
            var sw = Stopwatch.StartNew();
            try { SitioVol(cn, anio, null); }
            catch (SqlException ex) { err = "error " + ex.Number; }
            finally { ExperienciaQueries.SqlCombinadaForzado = null; }
            Chk("11l. tiempo agotado (30 s) en COMBINADA: el error sale, sin repetir con las de antes", "error -2|True", err + "|" + (sw.Elapsed.TotalSeconds < 40));

            // Sello y cache de punta a punta, con el resumen activo.
            ExperienciaResumen.ActivoForzado = true;
            ExperienciaCache.MinutosForzados = 10;
            ExperienciaCache.Limpiar();
            try
            {
                Func<SqlConnection, string> pedir = c =>
                {
                    var se = ExperienciaResumen.LeerSello(c);
                    string est;
                    var r = ExperienciaCache.Obtener("vol|" + anio + "|" + se.Llave(), false,
                        () => M_VOL.Invoke(null, new object[] { c, anio, se.Generacion, DiagnosticoTiempos.Apagado }), out est);
                    return est + "|" + Fld(r, "Fuente");
                };
                Chk("11m. frio y luego tibio: miss del resumen, hit", "miss|resumen|hit|resumen", pedir(cn) + "|" + pedir(cn));
                Calcular(cn);
                Chk("11n. generacion nueva publicada: llave nueva", "miss|resumen", pedir(cn));
                Exec(cn, "UPDATE dbo.Tickets SET FechaUltimaCargaDW = DATEADD(DAY, 3, SYSDATETIME()), VersionFila = VersionFila + 1 WHERE CodigoTicket = N'T00000700'");
                Chk("11o. carga del ETL sin recalcular: llave nueva, en vivo (combinada)", "miss|combinada|hit|combinada", pedir(cn) + "|" + pedir(cn));
                Calcular(cn);
                Exec(cn, "UPDATE dbo.Tickets SET Categoria = N'/Sin sello' WHERE CodigoTicket = N'T00000701'");
                Chk("11p. UPDATE sin sello ligero: la entrada del resumen sigue (limite aceptado) hasta verificar", "miss|resumen|hit|resumen", pedir(cn) + "|" + pedir(cn));
                Verificar(cn);
                Chk("11q. tras la verificacion SHA2: llave nueva, en vivo", "miss|combinada", pedir(cn));
                ExperienciaCache.MinutosForzados = 0;
                Chk("11r. Experiencia.CacheMinutos = 0: off, siempre calcula", "off|combinada|off|combinada", pedir(cn) + "|" + pedir(cn));
                ExperienciaCache.MinutosForzados = 10;
                ExperienciaResumen.ActivoForzado = false;
                Chk("11s. Experiencia.Resumen apagado: razon apagado, en vivo", "apagado|vivo", ExperienciaResumen.LeerSello(cn).Razon + "|" + ExperienciaResumen.LeerSello(cn).Llave().Split('|').Last());
                ExperienciaResumen.ActivoForzado = true;

                // Simultaneas con SQL real: una sola lectura por llave.
                Calcular(cn);
                ExperienciaCache.Limpiar();
                int lecturas = 0;
                var barrera = new ManualResetEventSlim(false);
                var tareas = Enumerable.Range(0, 8).Select(i => Task.Run(() =>
                {
                    using (var c = Abrir(db))
                    {
                        var se = ExperienciaResumen.LeerSello(c);
                        barrera.Wait();
                        string est;
                        var r = ExperienciaCache.Obtener("vol|" + anio + "|" + se.Llave(), false, () =>
                        {
                            Interlocked.Increment(ref lecturas);
                            return M_VOL.Invoke(null, new object[] { c, anio, (int?)null, DiagnosticoTiempos.Apagado });
                        }, out est);
                        return est;
                    }
                })).ToArray();
                barrera.Set();
                Task.WaitAll(tareas);
                Chk("11t. 8 peticiones simultaneas, misma llave: 1 lectura, 1 miss, 7 wait/hit", "1|1|7",
                    lecturas + "|" + tareas.Count(t => t.Result == "miss") + "|" + tareas.Count(t => t.Result == "wait" || t.Result == "hit"));
            }
            finally { ExperienciaResumen.ActivoForzado = true; ExperienciaCache.MinutosForzados = null; ExperienciaCache.Limpiar(); }
        }
    }

    // ---- 10. la compuerta: fuera de una base ResumenProto_ no crea nada sin aprobar_resumen
    static void Compuerta()
    {
        Console.WriteLine("\n==== 10. compuerta de aprobacion");
        var db = "ResumenCompuerta_" + Guid.NewGuid().ToString("N").Substring(0, 8);
        using (var m = Abrir("master")) Exec(m, "CREATE DATABASE [" + db + "]");
        try
        {
            using (var cn = Abrir(db))
            {
                int errores = 0;
                // Como sqlcmd sin -b: sigue con los demas lotes; NOEXEC los deja sin ejecutar.
                foreach (var lote in Lotes(ResumenSql.Objetos()))
                    try { using (var c = new SqlCommand(lote, cn)) c.ExecuteNonQuery(); } catch (SqlException) { errores++; }
                Exec(cn, "SET NOEXEC OFF");
                Chk("10a. sin aprobar: falla y no crea ningun objeto", "True|0",
                    (errores >= 1) + "|" + Escalar(cn, "SELECT COUNT(*) FROM sys.objects WHERE is_ms_shipped = 0"));
            }
        }
        finally
        {
            using (var m = Abrir("master")) Exec(m, "ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "];");
        }
    }

    // ================================================================ benchmark
    sealed class Medida { public double Ms; public long Cpu, Lecturas; }

    static long[] Sesion(SqlConnection cn)
    {
        using (var c = new SqlCommand("SELECT cpu_time, logical_reads + writes FROM sys.dm_exec_sessions WHERE session_id = @@SPID", cn))
        using (var rd = c.ExecuteReader()) { rd.Read(); return new[] { Convert.ToInt64(rd.GetValue(0)), Convert.ToInt64(rd.GetValue(1)) }; }
    }

    static double Mediana(IEnumerable<double> xs)
    {
        var s = xs.OrderBy(x => x).ToList();
        return s.Count % 2 == 1 ? s[s.Count / 2] : (s[s.Count / 2 - 1] + s[s.Count / 2]) / 2;
    }

    static void Medir(SqlConnection cn, string etiqueta, int reps, Action<SqlConnection> f)
    {
        f(cn); // calentar
        var l = new List<Medida>();
        for (int r = 0; r < reps; r++)
        {
            var a = Sesion(cn); var sw = Stopwatch.StartNew(); f(cn); sw.Stop(); var b = Sesion(cn);
            l.Add(new Medida { Ms = sw.Elapsed.TotalMilliseconds, Cpu = b[0] - a[0], Lecturas = b[1] - a[1] });
        }
        Console.WriteLine("MEDIANA " + etiqueta.PadRight(34) + " elapsed=" + Mediana(l.Select(x => x.Ms)).ToString("0", CultureInfo.InvariantCulture).PadLeft(6) +
                          " ms cpu=" + Mediana(l.Select(x => (double)x.Cpu)).ToString("0", CultureInfo.InvariantCulture).PadLeft(6) +
                          " ms lecturas=" + Mediana(l.Select(x => (double)x.Lecturas)).ToString("0", CultureInfo.InvariantCulture) +
                          "  (min " + l.Min(x => x.Ms).ToString("0", CultureInfo.InvariantCulture) + ", max " + l.Max(x => x.Ms).ToString("0", CultureInfo.InvariantCulture) + ")");
    }

    static void Bench(string db, int reps)
    {
        int anio = DateTime.UtcNow.AddHours(-6).Year;
        using (var cn = Abrir(db))
        {
            Console.WriteLine("\n==== B1. calculo (lo que se agrega al ETL)");
            Medir(cn, "usp_Exp_CalcularResumenVolumen", reps, c => Calcular(c));
            Info("generacion: " + Fila(cn, "SELECT TOP 1 FilasDia, FilasCategoria FROM dbo.ExpResumenGeneracion WHERE Estado = 'PUBLICADA' ORDER BY GeneracionId DESC") + " (filas dia, categorias)");
            foreach (var t in new[] { "dbo.ExpResumenDia", "dbo.ExpResumenCategoria" })
                Info("espacio " + t + " (2 generaciones): " + Fila(cn,
                    "SELECT SUM(row_count), SUM(reserved_page_count) * 8, SUM(used_page_count) * 8 FROM sys.dm_db_partition_stats WHERE object_id = OBJECT_ID(N'" + t + "')") + " (filas, KB reservados, KB usados)");
            Info("log de la base tras los calculos: " + Fila(cn, "SELECT CONVERT(DECIMAL(10,1), used_log_space_in_bytes / 1048576.0), CONVERT(DECIMAL(10,1), total_log_size_in_bytes / 1048576.0) FROM sys.dm_db_log_space_usage") + " (MB usados, MB total)");

            var g = Publicada(cn);
            Igual("B. (control) SLOT del resumen = COMPLETA", VivoSlot(cn), ResSlot(cn, g, null));
            Igual("B. (control) MES " + anio + " del resumen = vw_TBMesCAT", VivoMes(cn, anio), ResMes(cn, g, anio));
            Igual("B. (control) TI " + anio + " del resumen = una pasada", VivoTiNueva(cn, anio), ResTi(cn, g, anio, null));

            Console.WriteLine("\n==== B2. lecturas del sitio: resumen indexado vs en vivo");
            Medir(cn, "sello de hoy (ExperienciaCache.LeerSello)", reps, c => Fila(c, "SELECT CAST(DATEADD(HOUR,-6,SYSUTCDATETIME()) AS DATE), MAX(FechaUltimaCargaDW), COUNT_BIG(*) FROM dbo.Tickets"));
            Medir(cn, "sello ligero (fn_Exp_SelloLigero)", reps, c => Fila(c, "SELECT * FROM dbo.fn_Exp_SelloLigero()"));
            Medir(cn, "usp_Exp_ResumenVigente (sitio)", reps, c => Vigente(c));
            Medir(cn, "firma SHA2 (fn_Exp_FirmaTickets)", reps, c => Fila(c, "SELECT * FROM dbo.fn_Exp_FirmaTickets()"));
            Medir(cn, "firma BINARY_CHECKSUM (anterior)", reps, c => Fila(c, ResumenSql.FirmaChecksumSelect()));
            Medir(cn, "usp_Exp_VerificarResumen", reps, c => Verificar(c));
            Calcular(cn);
            g = Publicada(cn);
            Medir(cn, "resumen SLOT", reps, c => ResSlot(c, g, null));
            Medir(cn, "resumen MES", reps, c => ResMes(c, g, anio));
            Medir(cn, "resumen TI (SLOT+MES)", reps, c => ResTi(c, g, anio, null));
            Medir(cn, "en vivo SLOT COMPLETA", reps, c => VivoSlot(c));
            Medir(cn, "en vivo MES vw_TBMesCAT", reps, c => VivoMes(c, anio));
            Medir(cn, "en vivo TI una pasada", reps, c => VivoTiNueva(c, anio));
            Medir(cn, "en vivo TI original", reps, c => VivoTiOriginal(c, anio));
            Medir(cn, "en vivo COMBINADA (SLOT + mes)", reps, c => Filas(c, Cmd(LecturaCombinada(), anio), ""));

            Console.WriteLine("\n==== B3. lo que hace el sitio en un fallo de cache (sello + volumen + TI), sin el resto de la pestana");
            ExperienciaResumen.ActivoForzado = false;
            ExperienciaQueries.CombinadaForzada = false; ExperienciaQueries.TiUnaPasadaForzada = false;
            Medir(cn, "frio ANTES (sello + 2 vistas + TI original)", reps, c => { var se = ExperienciaResumen.LeerSello(c); SitioVol(c, anio, null); SitioTi(c, anio, null); });
            ExperienciaQueries.CombinadaForzada = null; ExperienciaQueries.TiUnaPasadaForzada = null;
            Medir(cn, "frio A (sello + COMBINADA + una pasada)", reps, c => { var se = ExperienciaResumen.LeerSello(c); SitioVol(c, anio, null); SitioTi(c, anio, null); });
            ExperienciaResumen.ActivoForzado = true;
            Medir(cn, "frio B' (ResumenVigente + resumen)", reps, c => { var se = ExperienciaResumen.LeerSello(c); SitioVol(c, anio, se.Generacion); SitioTi(c, anio, se.Generacion); });
            ExperienciaCache.MinutosForzados = 10;
            ExperienciaCache.Limpiar();
            Medir(cn, "tibio B' (ResumenVigente + 2 aciertos)", reps, c =>
            {
                var se = ExperienciaResumen.LeerSello(c);
                ExperienciaCache.Obtener("vol|" + se.Llave(), false, () => M_VOL.Invoke(null, new object[] { c, anio, se.Generacion, DiagnosticoTiempos.Apagado }));
                ExperienciaCache.Obtener("ti|" + se.Llave(), false, () => (object)SitioTi(c, anio, se.Generacion).Key);
            });
            ExperienciaResumen.ActivoForzado = false;
            Medir(cn, "tibio A (LeerSello + 2 aciertos)", reps, c =>
            {
                var se = ExperienciaResumen.LeerSello(c);
                ExperienciaCache.Obtener("vol|" + se.Llave(), false, () => M_VOL.Invoke(null, new object[] { c, anio, (int?)null, DiagnosticoTiempos.Apagado }));
                ExperienciaCache.Obtener("ti|" + se.Llave(), false, () => (object)SitioTi(c, anio, null).Key);
            });
            ExperienciaResumen.ActivoForzado = true; ExperienciaCache.MinutosForzados = null; ExperienciaCache.Limpiar();
        }
    }

    // Deja una base (sin objetos del resumen) para correr sql\diag\qa_resumen_volumen.sql
    // con sqlcmd. Agrega lo que la replica no trae y QA si: columnas del HashFila,
    // TicketsHist y EtlLog (vacias). Borrarla a mano al terminar.
    static void PrepararParaQa(string carpeta, int n)
    {
        var db = CrearBase("ResumenProto_" + Guid.NewGuid().ToString("N").Substring(0, 8), carpeta, n);
        using (var cn = Abrir(db))
        {
            Exec(cn, Plantilla.Rollback);
            Exec(cn, "ALTER TABLE dbo.Tickets ADD FechaEstimadaResolucion DATETIME2(0) NULL, SLA NVARCHAR(100) NULL, Prioridad NVARCHAR(100) NULL, " +
                     "Descripcion NVARCHAR(MAX) NULL, SolucionUsuario NVARCHAR(MAX) NULL, FechaFirmaSolucion DATETIME2(0) NULL, FechaFirmaCierre DATETIME2(0) NULL, " +
                     "FirmaCierreRevocacion NVARCHAR(200) NULL, ResponsableUltimaModificacion NVARCHAR(200) NULL, NotificadoPor NVARCHAR(200) NULL, " +
                     "FechaEstimadaOlaUc DATETIME2(0) NULL, TiempoResolucion NVARCHAR(50) NULL, TiempoAtencionHorasMin NVARCHAR(50) NULL, " +
                     "TiempoPrimeraRespuestaHorasMin NVARCHAR(50) NULL, IntentosSolucion INT NULL, TiempoPrimeraRespuesta NVARCHAR(50) NULL, " +
                     "TiempoAtencion NVARCHAR(50) NULL, RegistradoPor NVARCHAR(200) NULL, ReasignacionesGrupo INT NULL, " +
                     "CausaRaizGrupos NVARCHAR(200) NULL, CausaRaizFenix NVARCHAR(200) NULL, QA_MensajeError NVARCHAR(MAX) NULL, QA_Frecuencia NVARCHAR(200) NULL, " +
                     "QA_Aplicacion NVARCHAR(200) NULL, QA_PasoAPaso NVARCHAR(MAX) NULL, QARe_Causa NVARCHAR(MAX) NULL, QARe_UsuarioConfirmo NVARCHAR(50) NULL, " +
                     "QARe_AplicaOtrosCasos NVARCHAR(50) NULL, QARe_GenerarArticulo NVARCHAR(50) NULL, QARe_VerificoClasificacion NVARCHAR(50) NULL, " +
                     "QARe_Evidencia NVARCHAR(MAX) NULL, QARe_DescripcionSolucion NVARCHAR(MAX) NULL, QARe_TipoSolucion NVARCHAR(200) NULL, HashFila BINARY(32) NULL");
            Exec(cn, "CREATE TABLE dbo.TicketsHist (TicketHistId INT IDENTITY PRIMARY KEY, CodigoTicket NVARCHAR(100), VersionFila INT); " +
                     "CREATE TABLE dbo.EtlLog (EtlLogId INT IDENTITY PRIMARY KEY, Proceso NVARCHAR(100), LoteCarga UNIQUEIDENTIFIER, Inicio DATETIME2(0), Fin DATETIME2(0), " +
                     "Modo NVARCHAR(20), WatermarkDesde DATETIME2(0), FilasApi INT, FilasStaging INT, FilasInsertadas INT, FilasActualizadas INT, Estatus NVARCHAR(20), Mensaje NVARCHAR(MAX)); " +
                     "INSERT dbo.EtlLog (Proceso, Inicio, Estatus) VALUES (N'Tickets Proactivanet', SYSDATETIME(), N'OK');");
            // vw_Tickets es "t.*": sin refrescar, tras el ALTER devuelve columnas corridas.
            Exec(cn, "EXEC sp_refreshview N'dbo.vw_Tickets'; EXEC sp_refreshview N'dbo.vw_TicketsSlotsBase'; EXEC sp_refreshview N'dbo.vw_TBSlotCAT'; " +
                     "EXEC sp_refreshview N'dbo.vw_TicketsMesBase'; EXEC sp_refreshview N'dbo.vw_TBMesCAT';");
            Chk("base para QA: vw_Tickets con FechaRegistro", "True", (Convert.ToInt64(Escalar(cn, "SELECT COUNT_BIG(FechaRegistro) FROM dbo.vw_Tickets")) > 400000).ToString());
        }
        Console.WriteLine("base " + db + " lista (borrar a mano)");
    }

    // ================================================================ archivos generados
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

    static void Generar(string carpeta)
    {
        var utf8 = new UTF8Encoding(false);
        var sql = Path.GetFullPath(Path.Combine(carpeta, @"..\..\sql"));
        File.WriteAllText(Path.Combine(sql, "50_experiencia_resumen_volumen.sql"), ResumenSql.Objetos(), utf8);
        File.WriteAllText(Path.Combine(sql, "50_experiencia_resumen_volumen_rollback.sql"), Plantilla.Rollback, utf8);
        var qa = File.ReadAllText(Path.Combine(carpeta, "qa_sello_plantilla.sql"), Encoding.UTF8)
            .Replace("__SQL_SELLO_LIGERO__", Lit(ResumenSql.SelloLigeroSelect()))
            .Replace("__SQL_FIRMA_SHA2__", Lit(ResumenSql.FirmaSha2Select()))
            .Replace("__SQL_FIRMA_CHECKSUM__", Lit(ResumenSql.FirmaChecksumSelect()))
            .Replace("__SQL_CALCULO_DIA__", Lit(ResumenSql.CalculoDia()));
        if (qa.Contains("__SQL_")) throw new InvalidOperationException("marcador sin reemplazar en la plantilla de QA");
        File.WriteAllText(Path.Combine(sql, @"diag\qa_sello_sha2.sql"), qa, utf8);
        // R2 se reescribe solo en @sqlCalculoDia: los demas literales siguen siendo
        // los que ya pasaron en QA (seccion 0 lo comprueba) y @sqlSello es la firma
        // anterior, que ya no tiene fuente en C#.
        var r2Ruta = Path.Combine(sql, @"diag\qa_resumen_volumen.sql");
        var r2 = File.ReadAllText(r2Ruta, Encoding.UTF8);
        const string ini = "DECLARE @sqlCalculoDia NVARCHAR(MAX) = ";
        int i = r2.IndexOf(ini, StringComparison.Ordinal), j = r2.IndexOf("DECLARE @sqlCalculoCat ", StringComparison.Ordinal);
        if (i < 0 || j < i || r2.IndexOf(ini, i + 1, StringComparison.Ordinal) >= 0) throw new InvalidOperationException("qa_resumen_volumen.sql: @sqlCalculoDia no encontrado una sola vez");
        var fin = r2.Substring(i, j - i).EndsWith(";\r\n") ? ";\r\n" : ";\n";
        File.WriteAllText(r2Ruta, r2.Substring(0, i) + ini + Lit(ResumenSql.CalculoDia()) + fin + r2.Substring(j), utf8);
        Console.WriteLine("escritos sql/50_experiencia_resumen_volumen.sql, sql/50_experiencia_resumen_volumen_rollback.sql, sql/diag/qa_sello_sha2.sql y @sqlCalculoDia de sql/diag/qa_resumen_volumen.sql");
    }
}
