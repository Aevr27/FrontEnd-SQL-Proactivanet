// tools/tests/UniversoCategoriasSqlLocalDbSmoke.cs - la lectura SLOT acotada
// a 0..SLOT_MAX (propuesta A) mas el universo de categorias fuera de esa
// ventana (U1, LeerUniversoFueraDeVentana) contra el comportamiento de antes,
// en una base DESECHABLE de SQL Server LocalDB que se crea y se borra en cada
// corrida. Nunca toca QA. OPTIMIZACION_VOLUMEN_PROPUESTA.md §10-11.
//
// REFERENCIA ("antes"): la lectura SLOT completa con el texto de antes (sin
// WHERE, todos los SLOT) pasada por los MISMOS Replegar / ArmarCategorias /
// ArmarCategoriasV2 de hoy. "Despues": LeerVolumen (acotada) + el universo +
// ArmarCategoriasConUniverso / ArmarCategoriasV2ConUniverso. Asi se aisla el
// cambio A + U1 y nada mas. Mes, iniciativas y dueños son la misma lectura.
//
// LIMITE DECLARADO: funciones y vistas = copia de
// VolumenTiposVistasSqlLocalDbSmoke.cs; vw_Tickets calcula Slot con la
// formula recuperada de QA (DASHBOARD.md); compatibilidad 140 (sin inlining
// de UDF, el peor caso). Que QA sea igual lo dice la validacion en QA, no
// esta prueba.
//
// Casos:
//   U1 llaves: universo de antes == ventana 0..9 + U1, comparacion EXACTA;
//   U2 categorias (C1/C2): mismas filas (nivel + categoria exactos) y, en
//      cada una, todo igual salvo los SLOT >= 10 que ya no viajan: volumenes
//      0..9, meses, vol_tipo, dueños, ini, iniciativas;
//   U3 categorias_v2: igual, con es_hoja, tiene_iniciativa y ticket_reduce;
//   U4 N categorias (aggCats de experiencia.js) y hojas del Historico iguales;
//   U5 bordes: solo historica, grafias distintas por SLOT, grafia en ventana
//      y otra solo historica, > 500 caracteres, NULL / vacia, fecha futura,
//      sin fecha, ruta que deja de ser hoja por una hija historica,
//      iniciativa sobre una categoria historica y otra sin tickets;
//   U6 ninguna llave de SLOT fuera de 0..9 despues;
//   U7 la UDF corre una vez por ticket en la ventana y una vez por (SLOT,
//      valor crudo) distinto fuera de ella, no por ticket;
//   U8 el WHERE de U1 es el de vw_TicketsSlotsBase;
//   U9 orden: se informa (el de antes no esta definido: GROUP BY sin
//      ORDER BY); y una grafia mezclada en un mismo SLOT se informa (era
//      arbitraria antes tambien).
//
// Compilar y correr desde la raiz del repo (PowerShell):
//   $csc = "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
//   & $csc /nologo /out:<scratch>\UniversoSmoke.exe /r:System.dll /r:System.Core.dll `
//       /r:System.Data.dll /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll `
//       App_Code\*.cs tools\tests\UniversoCategoriasSqlLocalDbSmoke.cs
//   <scratch>\UniversoSmoke.exe        # PASS/FAIL por caso, sale 0 si todo paso
using System;
using System.Collections;
using System.Collections.Generic;
using System.Data.SqlClient;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Web.Script.Serialization;

public static class UniversoCategoriasSqlLocalDbSmoke
{
    static int fallos;
    static readonly Type T = typeof(ExperienciaQueries);
    static readonly JavaScriptSerializer JS = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };

    static void Chk(string caso, object esperado, object obtenido)
    {
        var ok = Equals(esperado, obtenido);
        if (!ok) fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + esperado + "  obtenido=" + obtenido));
    }
    static void Info(string texto) { Console.WriteLine("INFO  " + texto); }

    static MethodInfo M(string nombre)
    {
        return T.GetMethod(nombre, BindingFlags.NonPublic | BindingFlags.Static);
    }

    static void Exec(SqlConnection cn, string sql)
    {
        foreach (var lote in sql.Split(new[] { "\nGO\n" }, StringSplitOptions.RemoveEmptyEntries))
            using (var cmd = new SqlCommand(lote, cn) { CommandTimeout = 300 }) cmd.ExecuteNonQuery();
    }
    static object Scalar(SqlConnection cn, string sql)
    {
        using (var cmd = new SqlCommand(sql, cn) { CommandTimeout = 300 }) return cmd.ExecuteScalar();
    }
    static long UdfEjecuciones(SqlConnection cn)
    {
        return Convert.ToInt64(Scalar(cn,
            "SELECT ISNULL(SUM(execution_count), 0) FROM sys.dm_exec_function_stats " +
            "WHERE object_id = OBJECT_ID('dbo.fn_NormalizaCategoria')"));
    }

    // ---- esquema: copia de VolumenTiposVistasSqlLocalDbSmoke + vw_Tickets con Slot como QA ----
    const string DDL = @"
CREATE FUNCTION dbo.fn_NormalizaCategoria (@Categoria NVARCHAR(500))
RETURNS NVARCHAR(500) WITH SCHEMABINDING AS
BEGIN
    DECLARE @s NVARCHAR(500) = LTRIM(RTRIM(REPLACE(ISNULL(@Categoria,N''), NCHAR(160), N' ')));
    RETURN @s;
END;
GO
CREATE FUNCTION dbo.fn_CategoriaC1 (@Categoria NVARCHAR(500))
RETURNS NVARCHAR(500) WITH SCHEMABINDING AS
BEGIN
    DECLARE @s NVARCHAR(500) = dbo.fn_NormalizaCategoria(@Categoria);
    DECLARE @start INT, @next INT;
    IF @s = N'' RETURN N'';
    SET @start = CASE WHEN LEFT(@s,1) = N'/' THEN 2 ELSE 1 END;
    SET @next = CHARINDEX(N'/', @s, @start);
    IF @next = 0 RETURN LTRIM(RTRIM(SUBSTRING(@s, @start, 500)));
    RETURN LTRIM(RTRIM(SUBSTRING(@s, @start, @next - @start)));
END;
GO
CREATE FUNCTION dbo.fn_CategoriaC1C2 (@Categoria NVARCHAR(500))
RETURNS NVARCHAR(500) WITH SCHEMABINDING AS
BEGIN
    DECLARE @s NVARCHAR(500) = dbo.fn_NormalizaCategoria(@Categoria);
    DECLARE @p1 INT, @p2 INT, @p3 INT;
    IF @s = N'' RETURN N'';
    IF LEFT(@s,1) <> N'/' SET @s = N'/' + @s;
    SET @p1 = 1;
    SET @p2 = CHARINDEX(N'/', @s, @p1 + 1);
    IF @p2 = 0 RETURN @s;
    SET @p3 = CHARINDEX(N'/', @s, @p2 + 1);
    IF @p3 = 0 RETURN @s;
    RETURN LEFT(@s, @p3 - 1);
END;
GO
CREATE TABLE dbo.Tickets (
    CodigoTicket NVARCHAR(30) NOT NULL PRIMARY KEY, FechaRegistro DATETIME NULL, Categoria NVARCHAR(600) NULL,
    Tipo NVARCHAR(60) NULL, TipoRelacion NVARCHAR(60) NULL, Estado NVARCHAR(60) NULL, Subestado NVARCHAR(60) NULL,
    Grupo NVARCHAR(100) NULL, TecnicoSegundaLinea NVARCHAR(100) NULL, Tienda NVARCHAR(200) NULL, Cliente NVARCHAR(200) NULL,
    FechaUltimaCargaDW DATETIME NULL);
GO
CREATE VIEW dbo.vw_Tickets AS
SELECT t.CodigoTicket, t.FechaRegistro, t.Categoria, t.Tipo, t.TipoRelacion, t.Estado, t.Subestado, t.Grupo,
       t.TecnicoSegundaLinea, t.Tienda, t.Cliente, t.FechaUltimaCargaDW,
       Slot = FLOOR(DATEDIFF(DAY, t.FechaRegistro, DATEADD(HOUR, -6, SYSUTCDATETIME())) / 30.0)
FROM dbo.Tickets AS t;
GO
CREATE VIEW dbo.vw_TicketsSlotsBase AS
SELECT t.CodigoTicket, t.FechaRegistro, Slot = t.Slot,
    CategoriaV2 = dbo.fn_NormalizaCategoria(t.Categoria), C1 = dbo.fn_CategoriaC1(t.Categoria), C1C2 = dbo.fn_CategoriaC1C2(t.Categoria),
    Aplica = CONVERT(NVARCHAR(2), N'Si'),
    TipoRelacion = ISNULL(NULLIF(LTRIM(RTRIM(t.TipoRelacion)), N''), N'Sin tipo relacion'),
    TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo'),
    t.Estado, t.Subestado, t.Grupo, t.TecnicoSegundaLinea, t.Tienda, t.FechaUltimaCargaDW
FROM dbo.vw_Tickets AS t
WHERE t.FechaRegistro IS NOT NULL
  AND t.Slot IS NOT NULL;
GO
CREATE VIEW dbo.vw_TBSlotCAT AS
SELECT b.Slot, [Categoria V2] = b.CategoriaV2, b.Aplica, [Tipo relación] = b.TipoRelacion,
    [Incidencia] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END), 0),
    [Petición de Servicio] = NULLIF(SUM(CASE WHEN b.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END), 0),
    [SorIA Peticiones] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END), 0),
    [SorIA Incidentes] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END), 0),
    [Total general] = COUNT_BIG(*)
FROM dbo.vw_TicketsSlotsBase AS b
GROUP BY b.Slot, b.CategoriaV2, b.Aplica, b.TipoRelacion;
GO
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
GROUP BY b.Anio, b.Mes, b.CategoriaV2, b.Aplica, b.TipoRelacion;
GO
CREATE TABLE dbo.CatPrefijoProblem (Prefijo NVARCHAR(20), ControlDeFecha BIT);
CREATE TABLE dbo.Problem (Codigo NVARCHAR(30), Prefijo NVARCHAR(20), Titulo NVARCHAR(400), TipoIniciativa NVARCHAR(50), Estado NVARCHAR(50),
  FechaAnalisis DATE, FechaSolucion DATE, FechaCierre DATE, NroCambioFechaAnalisis INT, NroCambioFechaSolucion INT, NroCambioFechaCierre INT,
  Descripcion NVARCHAR(MAX), Observaciones NVARCHAR(MAX), FechaCreacion DATETIME, OwnerServicio NVARCHAR(200), OwnerProblem NVARCHAR(200),
  Direccion NVARCHAR(200), VigenteEnOrigen BIT);
CREATE TABLE dbo.ProblemCategoria (Codigo NVARCHAR(30), VigenteEnOrigen BIT);
CREATE TABLE dbo.vw_ProblemCategoria (Codigo NVARCHAR(30), Categoria NVARCHAR(500), C1 NVARCHAR(500), C1C2 NVARCHAR(500),
  Iniciativa NVARCHAR(400), Titulo NVARCHAR(400), Estado NVARCHAR(50), TipoAgrupado NVARCHAR(50), TicketsReduce INT, PctDisminucion FLOAT,
  FechaSolucion DATE, FechaCierre DATE, NroCambioFechaSolucion INT, NroCambioFechaCierre INT, VigenteEnOrigen BIT);
CREATE TABLE dbo.CatCategoriaDueno (CategoriaN2 NVARCHAR(500), C1 NVARCHAR(500), ProductOwner NVARCHAR(200), ServiceOwner NVARCHAR(200),
  DirectorPO NVARCHAR(200), VigenteEnOrigen BIT);
CREATE TABLE dbo.CatPersona (Nombre NVARCHAR(200), Manager NVARCHAR(200), VigenteEnOrigen BIT);
GO
";

    // Semilla: un volumen comun (en ventana y fuera) y bordes explicitos.
    // dias = 30*SLOT + 5 cae en ese SLOT (fecha de Mexico, como vw_Tickets).
    const string SEMILLA = @"
SET NOCOUNT ON;
DECLARE @ahora DATETIME = DATEADD(HOUR, -6, SYSUTCDATETIME());
CREATE TABLE #c (id INT IDENTITY(0,1), ruta NVARCHAR(600) NULL);
INSERT #c (ruta) VALUES (N'/Red/LAN/Switch'), (N'/Red/LAN/Switch' + NCHAR(160)), (N'  /Red/WAN  '), (N'/Soria/PV/Precios'),
  (N'/Arbol/Rama'), (N'/Larga/' + REPLICATE(N'x', 520)), (N'/Larga/' + REPLICATE(N'x', 520) + N'zz'), (NULL), (N''),
  (N'Sin barra/X/Y'), (N'/Svc1/Sub/Hoja'), (N'/Svc2/Sub/Hoja'), (N'/Svc3/Otra/Hoja');
DECLARE @n INT = (SELECT COUNT(*) FROM #c);
;WITH k AS (SELECT TOP (24000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS k FROM sys.all_objects a CROSS JOIN sys.all_objects b)
INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Categoria, Tipo, TipoRelacion, Cliente, FechaUltimaCargaDW)
SELECT N'G' + CAST(k AS NVARCHAR(20)), DATEADD(MINUTE, -CAST(k % 1440 AS INT), DATEADD(DAY, -CAST(k % 600 AS INT), @ahora)),
       (SELECT ruta FROM #c WHERE id = CAST((k * 7) % @n AS INT)),
       CHOOSE(CAST(k % 8 AS INT) + 1, N'Incidencia', N' SorIA Incidentes ', N'Petición de Servicio', N'Peticion de Servicio',
              N'SorIA Peticiones', N'', NULL, N'incidencia'),
       CHOOSE(CAST(k % 3 AS INT) + 1, N'Directa', N'Hija', NULL), N'X', @ahora
FROM k;
-- Bordes: (codigo, SLOT, ruta, cuantos). SLOT NULL = sin fecha.
DECLARE @b TABLE (pre NVARCHAR(10), slot INT NULL, ruta NVARCHAR(600), n INT);
INSERT @b VALUES
  (N'VJ', 12, N'/Viejo/Solo/Historico', 6), (N'VJ2', 13, N'/Viejo/Solo/Historico', 4),
  (N'CM', 12, N'/Caso/Mixto/Hoja', 5), (N'CMB', 14, N'/caso/mixto/hoja', 5),
  (N'RW', 15, N'/red/wan', 3),
  (N'AR', 16, N'/Arbol/Rama/Hoja', 4),
  (N'FU', -1, N'/Futuro/Solo', 2),
  (N'SF', NULL, N'/SinFecha/X', 2),
  (N'MX', 11, N'/Mixto/Mismo/Hoja', 3), (N'MXB', 11, N'/MIXTO/Mismo/Hoja', 3);
INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Categoria, Tipo, Cliente, FechaUltimaCargaDW)
SELECT b.pre + CAST(v.i AS NVARCHAR(5)),
       CASE WHEN b.slot IS NULL THEN NULL ELSE DATEADD(DAY, -(30 * b.slot + 5), @ahora) END,
       b.ruta, N'Incidencia', N'X', @ahora
FROM @b AS b CROSS APPLY (SELECT TOP (b.n) i = ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) FROM sys.all_objects) AS v;

INSERT dbo.CatPrefijoProblem VALUES (N'PRB', 1);
INSERT dbo.Problem VALUES
  (N'PRB1', N'PRB', N'Sobre historica', N'Problem', N'En Solución', '2026-10-01', '2026-12-31', NULL, 0, 0, 0, N'd1', N'o1', '2026-09-01', N'SO V', N'PO V', N'Dir V', 1),
  (N'PRB2', N'PRB', N'Sin tickets', N'Mejora', N'En Análisis', '2026-12-31', NULL, NULL, 0, 0, 0, N'd2', NULL, '2026-10-01', N'SO I', N'PO I', N'Dir I', 1);
INSERT dbo.ProblemCategoria VALUES (N'PRB1', 1), (N'PRB2', 1);
INSERT dbo.vw_ProblemCategoria VALUES
  (N'PRB1', N'/Viejo/Solo/Historico', N'Viejo', N'/Viejo/Solo', N'Sobre historica', N'Sobre historica', N'En Solución', N'Problem', 5, 0.1, '2026-12-31', NULL, 0, 0, 1),
  (N'PRB2', N'/Ini/Sin/Tickets', N'Ini', N'/Ini/Sin', N'Sin tickets', N'Sin tickets', N'En Análisis', N'Mejora', 2, 0.2, NULL, NULL, 0, 0, 1);
INSERT dbo.CatCategoriaDueno VALUES
  (N'/Viejo/Solo', N'Viejo', N'PO V', N'SO V', N'Dir V', 1), (N'/Red/WAN', N'Red', N'PO R', N'SO R', N'Dir R', 1),
  (N'/Arbol/Rama', N'Arbol', N'PO A', N'SO A', N'Dir A', 1), (N'/Caso/Mixto', N'Caso', N'PO C', N'SO C', N'Dir C', 1);
INSERT dbo.CatPersona VALUES (N'SO V', N'Mgr V', 1), (N'SO R', N'Mgr R', 1), (N'SO A', N'Mgr A', 1), (N'SO C', N'Mgr C', 1);
";

    // La lectura SLOT de ANTES (todos los SLOT), con el SELECT de LeerVolumen.
    const string SLOT_ANTES =
        "SELECT Periodo = Slot, Llave = [Categoria V2], Inc = SUM(ISNULL([Incidencia], 0)), " +
        "SorInc = SUM(ISNULL([SorIA Incidentes], 0)), Pet = SUM(ISNULL([Petición de Servicio], 0)), " +
        "SorPet = SUM(ISNULL([SorIA Peticiones], 0)), Total = SUM([Total general]) " +
        "FROM dbo.vw_TBSlotCAT GROUP BY Slot, [Categoria V2]";

    static IList SlotAntes(SqlConnection cn)
    {
        var tipo = T.GetNestedType("Volumen", BindingFlags.NonPublic);
        var lista = (IList)Activator.CreateInstance(typeof(List<>).MakeGenericType(tipo));
        var crear = M("VolumenDeColumnas");
        using (var cmd = new SqlCommand(SLOT_ANTES, cn) { CommandTimeout = 300 })
        using (var rd = cmd.ExecuteReader())
            while (rd.Read())
            {
                if (rd.IsDBNull(0) || rd.IsDBNull(1)) continue;   // como LeerVolumen
                lista.Add(crear.Invoke(null, new object[] {
                    Convert.ToInt32(rd.GetValue(0)), Convert.ToString(rd.GetValue(1)),
                    Ent(rd.GetValue(2)), Ent(rd.GetValue(3)), Ent(rd.GetValue(4)), Ent(rd.GetValue(5)), Ent(rd.GetValue(6)) }));
            }
        return lista;
    }
    static int Ent(object v) { return v == null || v is DBNull ? 0 : Convert.ToInt32(v); }

    static List<string> Llaves(IList volumen)
    {
        var s = new List<string>();
        foreach (var v in volumen) s.Add((string)v.GetType().GetField("Llave").GetValue(v));
        return s;
    }

    // Fila del payload sin los SLOT fuera de 0..9 (los unicos que A deja de
    // mandar), serializada para comparar TODO lo demas.
    static string SinSlotsFuera(Dictionary<string, object> fila)
    {
        var copia = new Dictionary<string, object>(fila);
        copia["vol_slot"] = Recortar(fila["vol_slot"]);
        object vt;
        if (copia.TryGetValue("vol_tipo", out vt) && vt != null)
        {
            var t = (Dictionary<string, object>)vt;
            var n = new Dictionary<string, object>();
            foreach (var kv in t)
            {
                var d = new Dictionary<string, object>((Dictionary<string, object>)kv.Value);
                d["slot"] = Recortar(d["slot"]);
                n[kv.Key] = d;
            }
            copia["vol_tipo"] = n;
        }
        return JS.Serialize(copia);
    }
    static Dictionary<string, object> Recortar(object mapa)
    {
        var r = new Dictionary<string, object>();
        foreach (var kv in (Dictionary<string, object>)mapa)
        {
            var p = int.Parse(kv.Key);
            if (p >= 0 && p <= 9) r[kv.Key] = kv.Value;
        }
        return r;
    }
    static int LlavesFuera(IList filas)
    {
        int n = 0;
        foreach (Dictionary<string, object> f in filas)
        {
            var mapas = new List<object> { f["vol_slot"] };
            object vt;
            if (f.TryGetValue("vol_tipo", out vt) && vt != null)
                foreach (var kv in (Dictionary<string, object>)vt) mapas.Add(((Dictionary<string, object>)kv.Value)["slot"]);
            foreach (Dictionary<string, object> m in mapas)
                foreach (var k in m.Keys) { var p = int.Parse(k); if (p < 0 || p > 9) n++; }
        }
        return n;
    }
    static string Llave(Dictionary<string, object> f)
    {
        object nivel;
        return (f.TryGetValue("nivel", out nivel) ? nivel as string : null) + "|" + f["categoria"];
    }
    // aggCats() de experiencia.js sin filtros: C2 + los C1 sin hijos C2.
    static List<string> AggCats(IList cats)
    {
        var conHijos = new HashSet<string>(StringComparer.Ordinal);
        foreach (Dictionary<string, object> c in cats)
            if ((string)c["nivel"] == "C2") { var p = ((string)c["categoria"]).Split('/'); if (p.Length > 1) conHijos.Add(p[1]); }
        var r = new List<string>();
        foreach (Dictionary<string, object> c in cats)
            if ((string)c["nivel"] == "C2" || !conHijos.Contains((string)c["categoria"])) r.Add(Llave(c));
        return r;
    }

    static void Comparar(string nombre, IList antes, IList despues)
    {
        var a = new Dictionary<string, string>(StringComparer.Ordinal);
        var d = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (Dictionary<string, object> f in antes) a[Llave(f)] = SinSlotsFuera(f);
        foreach (Dictionary<string, object> f in despues) d[Llave(f)] = SinSlotsFuera(f);
        var soloAntes = a.Keys.Where(k => !d.ContainsKey(k)).OrderBy(k => k, StringComparer.Ordinal).ToList();
        var soloDespues = d.Keys.Where(k => !a.ContainsKey(k)).OrderBy(k => k, StringComparer.Ordinal).ToList();
        Chk(nombre + ": mismas filas (llave exacta)", "|",
            string.Join(",", soloAntes) + "|" + string.Join(",", soloDespues));
        var distintas = a.Keys.Where(k => d.ContainsKey(k) && a[k] != d[k]).ToList();
        Chk(nombre + ": cada fila igual (dueños, iniciativas, ini, meses, SLOT 0..9" +
            (nombre.Contains("v2") ? ", es_hoja" : "") + ")", "", string.Join(",", distintas));

        // Orden: el de antes sale de un GROUP BY sin ORDER BY, no esta definido.
        var ordenA = antes.Cast<Dictionary<string, object>>().Select(Llave).Where(d.ContainsKey).ToList();
        var ordenD = despues.Cast<Dictionary<string, object>>().Select(Llave).Where(a.ContainsKey).ToList();
        int movidas = 0;
        for (int i = 0; i < ordenA.Count; i++) if (ordenA[i] != ordenD[i]) movidas++;
        Info(nombre + ": filas en otra posicion del arreglo = " + movidas + " de " + ordenA.Count +
             " (el orden de antes no esta definido: GROUP BY sin ORDER BY)");
    }

    public static int Main()
    {
        var db = "UniversoSmoke_" + Guid.NewGuid().ToString("N").Substring(0, 8);
        var maestro = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=True;Database=master";
        var cadena = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=True;Database=" + db;
        using (var m = new SqlConnection(maestro))
        {
            m.Open();
            Exec(m, "CREATE DATABASE [" + db + "]");
            Exec(m, "ALTER DATABASE [" + db + "] SET COMPATIBILITY_LEVEL = 140");
        }
        try
        {
            using (var cn = new SqlConnection(cadena))
            {
                cn.Open();
                Exec(cn, DDL.Replace("\r\n", "\n"));
                Exec(cn, SEMILLA);
                Correr(cn);
            }
        }
        catch (Exception ex)
        {
            fallos++;
            Console.WriteLine("FAIL  excepcion: " + ex);
        }
        finally
        {
            SqlConnection.ClearAllPools();
            using (var m = new SqlConnection(maestro))
            {
                m.Open();
                Exec(m, "IF DB_ID('" + db + "') IS NOT NULL BEGIN ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "]; END");
            }
        }
        Console.WriteLine(fallos == 0 ? "\nTODO OK" : "\n" + fallos + " FALLO(S)");
        return fallos == 0 ? 0 : 1;
    }

    static void Correr(SqlConnection cn)
    {
        var hoy = DashboardDataInfo.HoyEnPresentacion();
        var anio = hoy.Year;
        var apagado = DiagnosticoTiempos.Apagado;

        // ---- lecturas ----
        var u0 = UdfEjecuciones(cn);
        var slotAntes = SlotAntes(cn);
        var u1 = UdfEjecuciones(cn);
        var slotA = (IList)M("LeerVolumen").Invoke(null, new object[] { cn, "dbo.vw_TBSlotCAT", "Slot", "[Categoria V2]", 0 });
        var u2 = UdfEjecuciones(cn);
        var universo = (List<string>)M("LeerUniversoFueraDeVentana").Invoke(null, new object[] { cn, apagado });
        var u3 = UdfEjecuciones(cn);
        var mesCat = (IList)M("LeerVolumen").Invoke(null, new object[] { cn, "dbo.vw_TBMesCAT", "Mes", "[Categoria V2]", anio });
        var detalle = M("LeerIniciativas").Invoke(null, new object[] { cn, hoy });
        var dir = DirectorioOrganizacional.Cargar(cn);
        M("AlinearDuenos").Invoke(null, new object[] { detalle, dir });

        // ---- U7 UDF ----
        var ticketsVentana = Convert.ToInt64(Scalar(cn,
            "SELECT COUNT_BIG(*) FROM dbo.vw_Tickets WHERE FechaRegistro IS NOT NULL AND Slot >= 0 AND Slot <= 9"));
        var ticketsTodos = Convert.ToInt64(Scalar(cn,
            "SELECT COUNT_BIG(*) FROM dbo.vw_Tickets WHERE FechaRegistro IS NOT NULL AND Slot IS NOT NULL"));
        var paresFuera = Convert.ToInt64(Scalar(cn,
            "SELECT COUNT_BIG(*) FROM (SELECT DISTINCT t.Slot, c = CAST(t.Categoria AS NVARCHAR(500)) COLLATE DATABASE_DEFAULT " +
            "FROM dbo.vw_Tickets t WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL AND NOT (t.Slot >= 0 AND t.Slot <= 9)) x"));
        Chk("U7 antes: la UDF corre una vez por ticket (todo el historial)", ticketsTodos, u1 - u0);
        Chk("U7 ventana 0..9: una vez por ticket de la ventana", ticketsVentana, u2 - u1);
        Chk("U7 universo: una vez por (SLOT, valor crudo) distinto fuera de la ventana, no por ticket", paresFuera, u3 - u2);
        Info("UDF: antes " + (u1 - u0) + ", A " + (u2 - u1) + ", U1 " + (u3 - u2) + " (tickets fuera de la ventana: " + (ticketsTodos - ticketsVentana) + ")");

        // ---- U1 llaves ----
        var llavesAntes = new HashSet<string>(Llaves(slotAntes), StringComparer.Ordinal);
        var llavesDespues = new HashSet<string>(Llaves(slotA), StringComparer.Ordinal);
        llavesDespues.UnionWith(universo);
        Chk("U1 universo de llaves: antes == ventana + U1 (exacto)", "|",
            string.Join(",", llavesAntes.Where(k => !llavesDespues.Contains(k)).OrderBy(k => k, StringComparer.Ordinal)) + "|" +
            string.Join(",", llavesDespues.Where(k => !llavesAntes.Contains(k)).OrderBy(k => k, StringComparer.Ordinal)));

        // ---- armado ----
        var replegar = M("Replegar");
        Func<IList, bool, object> rep = (l, c1) => replegar.Invoke(null, new object[] { l, c1 });
        var mesC1 = rep(mesCat, true); var mesC2 = rep(mesCat, false);
        var calendario = (Dictionary<string, object>)M("ArmarCalendario").Invoke(null, new object[] { hoy, mesC1, anio });
        var mesActual = Convert.ToInt32(calendario["mes_actual"]);

        var catsAntes = (IList)M("ArmarCategorias").Invoke(null, new object[] {
            rep(slotAntes, true), rep(slotAntes, false), mesC1, mesC2, detalle, dir, mesActual });
        var v2Antes = (IList)M("ArmarCategoriasV2").Invoke(null, new object[] { slotAntes, mesCat, detalle, dir });
        var catsDespues = (IList)M("ArmarCategoriasConUniverso").Invoke(null, new object[] {
            rep(slotA, true), rep(slotA, false), mesC1, mesC2, detalle, dir, mesActual, universo });
        var v2Despues = (IList)M("ArmarCategoriasV2ConUniverso").Invoke(null, new object[] { slotA, mesCat, detalle, dir, universo });

        // ---- U2 / U3 ----
        Comparar("U2 categorias", catsAntes, catsDespues);
        Comparar("U3 categorias_v2", v2Antes, v2Despues);

        // ---- U4 N categorias e Historico ----
        var aggA = AggCats(catsAntes); var aggD = AggCats(catsDespues);
        Chk("U4 N categorias (aggCats) igual", aggA.Count, aggD.Count);
        Chk("U4 las mismas categorias en aggCats", string.Join(",", aggA.OrderBy(x => x, StringComparer.Ordinal)),
            string.Join(",", aggD.OrderBy(x => x, StringComparer.Ordinal)));
        Func<IList, string> hojas = l => string.Join(",", l.Cast<Dictionary<string, object>>()
            .Where(f => (bool)f["es_hoja"]).Select(f => (string)f["categoria"]).OrderBy(x => x, StringComparer.Ordinal));
        Chk("U4 hojas del Historico (es_hoja) iguales", hojas(v2Antes), hojas(v2Despues));
        Info("N categorias = " + aggD.Count + "; filas categorias = " + catsDespues.Count + "; rutas = " + v2Despues.Count);

        // ---- U5 bordes ----
        Func<IList, string, bool> hay = (l, k) => l.Cast<Dictionary<string, object>>().Any(f => Llave(f) == k);
        Chk("U5 historica pura: C1, C2 y ruta siguen", "True|True|True",
            hay(catsDespues, "C1|Viejo") + "|" + hay(catsDespues, "C2|/Viejo/Solo") + "|" + hay(v2Despues, "|/Viejo/Solo/Historico"));
        Chk("U5 grafias distintas en SLOT distintos: las dos siguen (como antes)", "True|True|True|True",
            hay(v2Antes, "|/Caso/Mixto/Hoja") + "|" + hay(v2Antes, "|/caso/mixto/hoja") + "|" +
            hay(v2Despues, "|/Caso/Mixto/Hoja") + "|" + hay(v2Despues, "|/caso/mixto/hoja"));
        Chk("U5 grafia en ventana y otra solo historica: las dos siguen", "True|True",
            hay(v2Despues, "|/Red/WAN") + "|" + hay(v2Despues, "|/red/wan"));
        Chk("U5 fecha futura (SLOT negativo) sigue; sin fecha no entra (antes tampoco)", "True|False|False",
            hay(v2Despues, "|/Futuro/Solo") + "|" + hay(v2Despues, "|/SinFecha/X") + "|" + hay(v2Antes, "|/SinFecha/X"));
        Chk("U5 > 500 caracteres: una sola llave (recorte del parametro)", 1,
            v2Despues.Cast<Dictionary<string, object>>().Count(f => ((string)f["categoria"]).StartsWith("/Larga/", StringComparison.Ordinal)));
        Chk("U5 /Arbol/Rama sigue sin ser hoja (su hija es historica)", false,
            v2Despues.Cast<Dictionary<string, object>>().First(f => (string)f["categoria"] == "/Arbol/Rama")["es_hoja"]);
        Chk("U5 iniciativa sin tickets sigue creando su categoria", "True|True",
            hay(catsDespues, "C2|/Ini/Sin") + "|" + hay(v2Despues, "|/Ini/Sin/Tickets"));
        var viejo = catsDespues.Cast<Dictionary<string, object>>().First(f => Llave(f) == "C2|/Viejo/Solo");
        Chk("U5 la historica conserva sus dueños y su iniciativa", "PO V|SO V|Dir V|Mgr V|1",
            viejo["po"] + "|" + viejo["so"] + "|" + viejo["director"] + "|" + viejo["manager"] + "|" + ((IList)viejo["iniciativas"]).Count);
        // Misma grafia mezclada en un SLOT: era arbitraria antes tambien.
        Func<IList, string> mixto = l => string.Join(",", l.Cast<Dictionary<string, object>>()
            .Select(f => (string)f["categoria"]).Where(c => c.ToLowerInvariant() == "/mixto/mismo/hoja").OrderBy(x => x, StringComparer.Ordinal));
        Info("grafia mezclada en un mismo SLOT: antes [" + mixto(v2Antes) + "] despues [" + mixto(v2Despues) + "] (la de cada grupo la elige SQL)");

        // ---- U6 ----
        Chk("U6 ninguna llave de SLOT fuera de 0..9 despues (categorias, v2)", "0|0",
            LlavesFuera(catsDespues) + "|" + LlavesFuera(v2Despues));
        Info("llaves de SLOT fuera de 0..9 antes: " + (LlavesFuera(catsAntes) + LlavesFuera(v2Antes)));

        // ---- U8 WHERE ----
        var vista = Convert.ToString(Scalar(cn, "SELECT OBJECT_DEFINITION(OBJECT_ID('dbo.vw_TicketsSlotsBase'))"));
        var fuente = File.ReadAllText(Path.Combine(Directory.GetCurrentDirectory(), @"App_Code\ExperienciaQueries.cs"));
        var i = fuente.IndexOf("private static List<string> LeerUniversoFueraDeVentana", StringComparison.Ordinal);
        var sql = i < 0 ? "" : fuente.Substring(i, Math.Min(1200, fuente.Length - i));
        Chk("U8 la vista base filtra FechaRegistro y Slot no nulos (copia del repo)", "True|True",
            vista.Contains("WHERE t.FechaRegistro IS NOT NULL") + "|" + vista.Contains("AND t.Slot IS NOT NULL"));
        Chk("U8 U1 usa el mismo WHERE, sobre dbo.vw_Tickets, con el tipo del parametro de la UDF", "True|True|True|True",
            sql.Contains("FROM dbo.vw_Tickets AS t") + "|" + sql.Contains("WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL") + "|"
            + sql.Contains("CAST(t.Categoria AS NVARCHAR(500)) COLLATE DATABASE_DEFAULT") + "|" + sql.Contains("dbo.fn_NormalizaCategoria(r.Categoria)"));
    }
}
