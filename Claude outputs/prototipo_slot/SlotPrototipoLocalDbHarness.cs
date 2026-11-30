// SlotPrototipoLocalDbHarness.cs - compara ExperienciaSlotPrototipo contra la
// lectura SLOT ORIGINAL (y A / U1) en bases DESECHABLES de LocalDB con la replica
// del esquema de QA (fixture_esquema.sql + fixture_datos.sql). Nunca toca QA: solo
// acepta instancias "(localdb)...".
//
// Escenarios
//   CI_MIXTAS  SQL_Latin1_General_CP1_CI_AS, 200k tickets, grafias que solo difieren
//              en mayusculas (grupos mixtos): equivalencia salvo la grafia elegida.
//   CS_MIXTAS  Latin1_General_CS_AS, 200k tickets, las mismas grafias: exacta.
//   CI_LIMPIO  SQL_Latin1_General_CP1_CI_AS, 1,072,297 tickets (como QA), sin grafias
//              mixtas (como QA): exacta + benchmark + planes reales.
//
// Compilar (C# 5, .NET Framework):
//   csc /nologo /out:SlotProto.exe /r:System.dll /r:System.Core.dll /r:System.Data.dll /r:System.Xml.dll
//       SlotPrototipoLocalDbHarness.cs ExperienciaSlotPrototipo.cs
// Correr:
//   SlotProto.exe <carpeta con fixture_*.sql> <carpeta de salida> [reps] [instancia]
using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml;

public static class SlotPrototipoHarness
{
    static string Instancia = @"(localdb)\MSSQLLocalDB";
    static int fallos;
    static string salida;

    // Textos EXACTOS de C# (ExperienciaQueries de claude-branch): ORIGINAL = HEAD,
    // A y U1 = lo sin commitear. Los mismos que se comprobaron byte a byte para los
    // scripts de QA.
    const string COLS =
        "SELECT Periodo = Slot, Llave = [Categoria V2], Inc = SUM(ISNULL([Incidencia], 0)), " +
        "SorInc = SUM(ISNULL([SorIA Incidentes], 0)), Pet = SUM(ISNULL([Petición de Servicio], 0)), " +
        "SorPet = SUM(ISNULL([SorIA Peticiones], 0)), Total = SUM([Total general]) FROM dbo.vw_TBSlotCAT";
    static readonly string ORIGINAL = COLS + " GROUP BY Slot, [Categoria V2]";
    static readonly string A = COLS + " WHERE Slot >= 0 AND Slot <= @slotMax GROUP BY Slot, [Categoria V2]";
    const string U1 =
        "SELECT DISTINCT r.Slot, Llave = dbo.fn_NormalizaCategoria(r.Categoria) " +
        "FROM (SELECT DISTINCT t.Slot, Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE DATABASE_DEFAULT " +
        "      FROM dbo.vw_Tickets AS t " +
        "      WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL " +
        "        AND NOT (t.Slot >= 0 AND t.Slot <= @slotMax)) AS r";
    const int SLOT_MAX = 9;

    class Escenario { public string Nombre, Collation; public int N; public bool Mixtas, Bench; }

    class Fila
    {
        public string Slot, Llave, Inc, SorInc, Pet, SorPet, Total;
        public int SlotN;
        public string Firma
        {
            get { return Slot + "\u0001" + (Llave == null ? "\u0002NULL" : Llave) + "\u0001" + Inc + "|" + SorInc + "|" + Pet + "|" + SorPet + "|" + Total; }
        }
    }

    class Lectura { public List<Fila> Filas = new List<Fila>(); public string Esquema; }

    // ------------------------------------------------------------------ util

    static void Chk(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado, CultureInfo.InvariantCulture);
        var o = Convert.ToString(obtenido, CultureInfo.InvariantCulture);
        var ok = string.Equals(e, o, StringComparison.Ordinal);
        if (!ok) fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "\n        esperado=" + Corto(e) + "\n        obtenido=" + Corto(o)));
    }
    static string Corto(string s) { return s != null && s.Length > 1500 ? s.Substring(0, 1500) + "..." : s; }
    static void Info(string t) { Console.WriteLine("INFO  " + t); }
    static string Txt(object v) { return v == null || v is DBNull ? null : Convert.ToString(v, CultureInfo.InvariantCulture); }

    static SqlConnection Abrir(string db)
    {
        var cn = new SqlConnection("Server=" + Instancia + ";Integrated Security=true;Pooling=false;Database=" + db + ";");
        cn.Open();
        return cn;
    }

    static void Exec(SqlConnection cn, string sql)
    {
        foreach (var lote in Regex.Split(sql.Replace("\r\n", "\n"), @"^[ \t]*GO[ \t]*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
        {
            var sinCom = Regex.Replace(Regex.Replace(lote, @"/\*.*?\*/", "", RegexOptions.Singleline), @"--[^\n]*", "");
            if (sinCom.Trim().Length == 0) continue;
            using (var c = new SqlCommand(lote, cn) { CommandTimeout = 3600 }) c.ExecuteNonQuery();
        }
    }

    static object Escalar(SqlConnection cn, string sql)
    {
        using (var c = new SqlCommand(sql, cn) { CommandTimeout = 600 }) return c.ExecuteScalar();
    }

    // Como la app: SqlCommand de texto, @slotMax INT solo si el texto lo usa.
    static SqlCommand Comando(SqlConnection cn, string sql)
    {
        var c = new SqlCommand(sql, cn) { CommandType = CommandType.Text, CommandTimeout = 600 };
        if (sql.Contains("@slotMax")) c.Parameters.Add("@slotMax", SqlDbType.Int).Value = SLOT_MAX;
        return c;
    }

    static Lectura Leer(SqlConnection cn, string sql)
    {
        var r = new Lectura();
        using (var c = Comando(cn, sql))
        using (var rd = c.ExecuteReader())
        {
            var esq = new List<string>();
            for (int i = 0; i < rd.FieldCount; i++) esq.Add(rd.GetName(i) + ":" + rd.GetFieldType(i).Name);
            r.Esquema = string.Join(",", esq);
            while (rd.Read())
            {
                var f = new Fila();
                f.Slot = Txt(rd.GetValue(0));
                f.SlotN = Convert.ToInt32(rd.GetValue(0), CultureInfo.InvariantCulture);
                f.Llave = Txt(rd.GetValue(1));
                if (rd.FieldCount > 2)
                {
                    f.Inc = Txt(rd.GetValue(2)); f.SorInc = Txt(rd.GetValue(3)); f.Pet = Txt(rd.GetValue(4));
                    f.SorPet = Txt(rd.GetValue(5)); f.Total = Txt(rd.GetValue(6));
                }
                r.Filas.Add(f);
            }
        }
        return r;
    }

    // Replicas de ExperienciaQueries (C1 / C1&C2 que arma C# desde las llaves).
    static string C1DeTsql(string ruta)
    {
        if (string.IsNullOrEmpty(ruta)) return string.Empty;
        var inicio = ruta[0] == '/' ? 1 : 0;
        var sig = ruta.IndexOf('/', inicio);
        var seg = sig < 0 ? ruta.Substring(inicio) : ruta.Substring(inicio, sig - inicio);
        return seg.Trim();
    }
    static string C1C2De(string ruta)
    {
        if (string.IsNullOrEmpty(ruta)) return ruta;
        var s = ruta[0] == '/' ? ruta : "/" + ruta;
        var p2 = s.IndexOf('/', 1);
        if (p2 < 0) return s;
        var p3 = s.IndexOf('/', p2 + 1);
        if (p3 < 0) return s;
        return s.Substring(0, p3);
    }

    static HashSet<string> Universo(IEnumerable<Fila> filas)
    {
        return new HashSet<string>(filas.Where(f => !string.IsNullOrEmpty(f.Llave)).Select(f => f.Llave), StringComparer.Ordinal);
    }
    static string Orden(IEnumerable<string> xs) { return string.Join(" ; ", xs.OrderBy(x => x, StringComparer.Ordinal)); }
    static string Dif(HashSet<string> a, HashSet<string> b)
    {
        var falta = a.Where(x => !b.Contains(x)).OrderBy(x => x, StringComparer.Ordinal).Take(10).ToList();
        var sobra = b.Where(x => !a.Contains(x)).OrderBy(x => x, StringComparer.Ordinal).Take(10).ToList();
        return falta.Count == 0 && sobra.Count == 0 ? "" : "faltan[" + string.Join(" ; ", falta) + "] sobran[" + string.Join(" ; ", sobra) + "]";
    }

    // ------------------------------------------------------------------ main

    public static int Main(string[] args)
    {
        if (args.Length < 2) { Console.WriteLine("uso: SlotProto.exe <carpeta fixtures> <carpeta salida> [reps] [instancia]"); return 2; }
        var esquema = File.ReadAllText(Path.Combine(args[0], "fixture_esquema.sql"), Encoding.UTF8);
        var datos = File.ReadAllText(Path.Combine(args[0], "fixture_datos.sql"), Encoding.UTF8);
        salida = args[1];
        Directory.CreateDirectory(salida);
        var reps = args.Length > 2 ? int.Parse(args[2], CultureInfo.InvariantCulture) : 5;
        if (args.Length > 3) Instancia = args[3];
        if (!Instancia.StartsWith("(localdb)", StringComparison.OrdinalIgnoreCase)) { Console.WriteLine("Solo LocalDB."); return 2; }

        using (var m = Abrir("master"))
            Info("instancia " + Instancia + ": " + Txt(Escalar(m, "SELECT CONVERT(NVARCHAR(200), SERVERPROPERTY('ProductVersion')) + N' ' + CONVERT(NVARCHAR(200), SERVERPROPERTY('Edition'))")));

        var escenarios = new[] {
            new Escenario { Nombre = "CI_MIXTAS", Collation = "SQL_Latin1_General_CP1_CI_AS", N = 200000, Mixtas = true },
            new Escenario { Nombre = "CS_MIXTAS", Collation = "Latin1_General_CS_AS", N = 200000, Mixtas = true },
            new Escenario { Nombre = "CI_LIMPIO", Collation = "SQL_Latin1_General_CP1_CI_AS", N = 1072297, Mixtas = false, Bench = true } };

        foreach (var e in escenarios)
        {
            Console.WriteLine();
            Console.WriteLine("==================== " + e.Nombre + " (" + e.Collation + ", " + e.N + " tickets, mixtas=" + e.Mixtas + ")");
            var db = "ProtoSlot_" + e.Nombre + "_" + Guid.NewGuid().ToString("N").Substring(0, 8);
            try
            {
                using (var m = Abrir("master"))
                {
                    Exec(m, "CREATE DATABASE [" + db + "] COLLATE " + e.Collation);
                    Exec(m, "ALTER DATABASE [" + db + "] SET COMPATIBILITY_LEVEL = 150");
                }
                var sw = Stopwatch.StartNew();
                using (var cn = Abrir(db))
                {
                    Exec(cn, esquema);
                    Exec(cn, datos.Replace("__N__", e.N.ToString(CultureInfo.InvariantCulture)).Replace("__MIXTAS__", e.Mixtas ? "1" : "0"));
                }
                Info(e.Nombre + " base cargada en " + sw.Elapsed.TotalSeconds.ToString("0.0", CultureInfo.InvariantCulture) + " s");
                Escenario1(e, db, reps);
            }
            catch (Exception ex) { fallos++; Console.WriteLine("FAIL  " + e.Nombre + ": excepcion " + ex); }
            finally
            {
                SqlConnection.ClearAllPools();
                using (var m = Abrir("master"))
                {
                    Exec(m, "IF DB_ID(N'" + db + "') IS NOT NULL BEGIN ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "]; END");
                    Chk(e.Nombre + " base desechable borrada", "0", Txt(Escalar(m, "SELECT COUNT(*) FROM sys.databases WHERE name = N'" + db + "'")));
                }
            }
        }
        Console.WriteLine();
        Console.WriteLine(fallos == 0 ? "TODO OK" : fallos + " FALLO(S)");
        return fallos == 0 ? 0 : 1;
    }

    static void Escenario1(Escenario e, string db, int reps)
    {
        var p = e.Nombre + " ";
        using (var cn = Abrir(db))
        {
            // ---- la replica filtra como QA (si los literales con acento no cruzaran, no excluiria) ----
            Info(p + "dbo.Tickets=" + Txt(Escalar(cn, "SELECT COUNT_BIG(*) FROM dbo.Tickets")) +
                 " vw_Tickets=" + Txt(Escalar(cn, "SELECT COUNT_BIG(*) FROM dbo.vw_Tickets")) +
                 " vw_TicketsSlotsBase=" + Txt(Escalar(cn, "SELECT COUNT_BIG(*) FROM dbo.vw_TicketsSlotsBase")));
            Chk(p + "0. vw_Tickets excluye los grupos y categorias de su lista (incluidos los acentuados)", "0",
                Txt(Escalar(cn, "SELECT COUNT_BIG(*) FROM dbo.vw_Tickets WHERE Grupo IN (N'Datos Maestros', N'Datos Maestros - Análisis', N'SorIA', N'Soporte RH') " +
                                "OR Categoria IN (N'/S-Energeticos/SAP', N'/S-Planogramas/Sistema/Sin acceso a la liga') OR Grupo IS NULL OR TipoRelacion IS NULL")));

            // Cobertura: cada variante de categoria pasa los filtros de vw_Tickets
            // (si no, la equivalencia no las estaria probando).
            Chk(p + "0b. llegan a las lecturas: NBSP, espacios extremos, vacia, sin barra, '//', historicas", "1|1|1|1|1|1",
                Txt(Escalar(cn,
                    "SELECT CONCAT(SIGN(SUM(CASE WHEN CHARINDEX(NCHAR(160), Categoria) > 0 THEN 1 ELSE 0 END)), '|', " +
                    "SIGN(SUM(CASE WHEN DATALENGTH(Categoria) <> DATALENGTH(LTRIM(RTRIM(Categoria))) THEN 1 ELSE 0 END)), '|', " +
                    "SIGN(SUM(CASE WHEN Categoria = N'' THEN 1 ELSE 0 END)), '|', " +
                    "SIGN(SUM(CASE WHEN Categoria NOT LIKE N'/%' THEN 1 ELSE 0 END)), '|', " +
                    "SIGN(SUM(CASE WHEN CHARINDEX(N'//', Categoria) > 0 THEN 1 ELSE 0 END)), '|', " +
                    "SIGN(SUM(CASE WHEN Categoria LIKE N'/Historico/%' THEN 1 ELSE 0 END))) " +
                    "FROM dbo.vw_Tickets WHERE FechaRegistro IS NOT NULL AND Slot IS NOT NULL")));

            var orig = Leer(cn, ORIGINAL);
            var a = Leer(cn, A);
            var u1 = Leer(cn, U1);
            var comp = Leer(cn, ExperienciaSlotPrototipo.LecturaCompleta);
            var vent = Leer(cn, ExperienciaSlotPrototipo.LecturaVentana);
            Info(p + "filas: ORIGINAL=" + orig.Filas.Count + " A=" + a.Filas.Count + " U1=" + u1.Filas.Count +
                 " COMPLETA=" + comp.Filas.Count + " VENTANA=" + vent.Filas.Count);

            // Grafias posibles por SLOT (la vista base, exacta).
            var candidatas = new HashSet<string>(StringComparer.Ordinal);
            using (var c = new SqlCommand("SELECT DISTINCT CONVERT(INT, Slot), CONVERT(VARBINARY(1000), CategoriaV2) FROM dbo.vw_TicketsSlotsBase", cn) { CommandTimeout = 600 })
            using (var rd = c.ExecuteReader())
                while (rd.Read()) candidatas.Add(rd.GetInt32(0) + "|" + Encoding.Unicode.GetString((byte[])rd.GetValue(1)));

            // ---- 1. COMPLETA = ORIGINAL ----
            Chk(p + "1. COMPLETA: mismas columnas y tipos .NET que ORIGINAL", orig.Esquema, comp.Esquema);
            Comparar(p + "1. COMPLETA = ORIGINAL (todas las filas, 5 conteos)", orig.Filas, comp.Filas, !(e.Mixtas && e.Collation.Contains("_CI_")), candidatas);
            Info(p + "1. COMPLETA en el MISMO orden de filas que ORIGINAL en esta base: " +
                 orig.Filas.Select(f => f.Firma).SequenceEqual(comp.Filas.Select(f => f.Firma), StringComparer.Ordinal) +
                 " (ORIGINAL sin ORDER BY: su orden depende del plan; en QA es Llave DESC, Slot DESC)");
            Chk(p + "1. COMPLETA ordenada por Llave DESC, Slot DESC (intercalacion de la base)", "True", OrdenadoComoQA(cn, comp.Filas).ToString());

            // ---- 2. VENTANA = ORIGINAL[0..9] = A ----
            var origVent = orig.Filas.Where(f => f.SlotN >= 0 && f.SlotN <= SLOT_MAX).ToList();
            Chk(p + "2. VENTANA: mismas columnas y tipos .NET que A", a.Esquema, vent.Esquema);
            Chk(p + "2. VENTANA solo SLOT 0..9", "0", vent.Filas.Count(f => f.SlotN < 0 || f.SlotN > SLOT_MAX).ToString());
            Comparar(p + "2. VENTANA = ORIGINAL en SLOT 0..9", origVent, vent.Filas, !(e.Mixtas && e.Collation.Contains("_CI_")), candidatas);
            Comparar(p + "2. VENTANA = A", a.Filas, vent.Filas, !(e.Mixtas && e.Collation.Contains("_CI_")), candidatas);

            // ---- 3. universo, C1 y C1&C2 como los arma C# (Ordinal, sin vacias) ----
            var uOrig = Universo(orig.Filas);
            var uComp = Universo(comp.Filas);
            var uVentU1 = Universo(vent.Filas.Concat(u1.Filas));
            var exacto = !(e.Mixtas && e.Collation.Contains("_CI_"));
            if (exacto)
            {
                Chk(p + "3. universo de llaves: COMPLETA = ORIGINAL", "", Dif(uOrig, uComp));
                Chk(p + "3. universo de llaves: VENTANA + U1 = ORIGINAL", "", Dif(uOrig, uVentU1));
                Chk(p + "3. C1 (C1DeTsql): COMPLETA = ORIGINAL", "", Dif(new HashSet<string>(uOrig.Select(C1DeTsql).Where(x => x.Length > 0)), new HashSet<string>(uComp.Select(C1DeTsql).Where(x => x.Length > 0))));
                Chk(p + "3. C1&C2 (C1C2De): COMPLETA = ORIGINAL", "", Dif(new HashSet<string>(uOrig.Select(C1C2De)), new HashSet<string>(uComp.Select(C1C2De))));
                Chk(p + "3. es_hoja: mismas rutas con hijas (COMPLETA = ORIGINAL)", "", Dif(ConHijos(uOrig), ConHijos(uComp)));
            }
            else
            {
                // En grupos mixtos la grafia es arbitraria en las dos: se exige que
                // cada llave de una sea una grafia posible y que los grupos coincidan.
                var posibles = new HashSet<string>(candidatas.Select(c => c.Substring(c.IndexOf('|') + 1)), StringComparer.Ordinal);
                Chk(p + "3. universo: toda llave de COMPLETA es una grafia posible", "",
                    string.Join(" ; ", uComp.Where(k => !posibles.Contains(k)).Take(10)));
                Chk(p + "3. universo: mismos grupos sin mayusculas (COMPLETA = ORIGINAL)", "",
                    Dif(new HashSet<string>(uOrig.Select(k => k.ToUpperInvariant())), new HashSet<string>(uComp.Select(k => k.ToUpperInvariant()))));
                Info(p + "3. llaves que difieren solo en la grafia elegida: " + uOrig.Count(k => !uComp.Contains(k)) + " de " + uOrig.Count);
            }

            // ---- 4. limites de SLOT ----
            var bordes = "d0_ini=0 d0_fin=0 manana=-1 manana_fin=-1 pasado=-1 d29_fin=0 d30_ini=1 d299_ini=9 d299_fin=9 d300_ini=10 d300_fin=10 d301_fin=10 sin_fecha=(no)";
            Chk(p + "4. bordes de SLOT en ORIGINAL", bordes, Bordes(orig.Filas));
            Chk(p + "4. bordes de SLOT en COMPLETA", bordes, Bordes(comp.Filas));
            Chk(p + "4. bordes en VENTANA (solo 0..9)", "d0_ini=0 d0_fin=0 manana=(no) manana_fin=(no) pasado=(no) d29_fin=0 d30_ini=1 d299_ini=9 d299_fin=9 d300_ini=(no) d300_fin=(no) d301_fin=(no) sin_fecha=(no)", Bordes(vent.Filas));

            // ---- 5. combinaciones de tipo: la replica las ejercita ----
            Info(p + "5. tickets por columna (ORIGINAL): Inc=" + orig.Filas.Sum(f => long.Parse(f.Inc)) + " SorInc=" + orig.Filas.Sum(f => long.Parse(f.SorInc)) +
                 " Pet=" + orig.Filas.Sum(f => long.Parse(f.Pet)) + " SorPet=" + orig.Filas.Sum(f => long.Parse(f.SorPet)) + " Total=" + orig.Filas.Sum(f => long.Parse(f.Total)));
            Chk(p + "5. cada columna de tipo tiene tickets (si no, la prueba no ejercita esa condicion)", "True",
                (orig.Filas.Sum(f => long.Parse(f.Inc)) > 0 && orig.Filas.Sum(f => long.Parse(f.SorInc)) > 0 && orig.Filas.Sum(f => long.Parse(f.Pet)) > 0 &&
                 orig.Filas.Sum(f => long.Parse(f.SorPet)) > 0 && orig.Filas.Sum(f => long.Parse(f.Total)) > orig.Filas.Sum(f => long.Parse(f.Inc) + long.Parse(f.SorInc) + long.Parse(f.Pet) + long.Parse(f.SorPet))).ToString());

            if (e.Bench)
            {
                Planes(cn, e.Nombre);
                Benchmark(cn, e.Nombre, reps);
            }
        }
    }

    static HashSet<string> ConHijos(IEnumerable<string> rutas)
    {
        var con = new HashSet<string>(StringComparer.Ordinal);
        foreach (var ruta in rutas)
        {
            var partes = ruta.Split('/');
            for (int i = 2; i < partes.Length; i++) con.Add(string.Join("/", partes, 0, i));
        }
        return con;
    }

    static string Bordes(List<Fila> filas)
    {
        var nombres = new[] { "d0_ini", "d0_fin", "manana", "manana_fin", "pasado", "d29_fin", "d30_ini", "d299_ini", "d299_fin", "d300_ini", "d300_fin", "d301_fin", "sin_fecha" };
        return string.Join(" ", nombres.Select(n =>
        {
            var f = filas.Where(x => x.Llave == "/Borde/" + n).ToList();
            return n + "=" + (f.Count == 0 ? "(no)" : string.Join(",", f.Select(x => x.Slot)));
        }));
    }

    // El orden lo decide la base (intercalacion); se comprueba alla.
    static bool OrdenadoComoQA(SqlConnection cn, List<Fila> filas)
    {
        using (var c = new SqlCommand("IF OBJECT_ID(N'tempdb..#o') IS NOT NULL DROP TABLE #o; CREATE TABLE #o (n INT PRIMARY KEY, Slot INT, Llave NVARCHAR(500) COLLATE DATABASE_DEFAULT NULL);", cn)) c.ExecuteNonQuery();
        using (var bulk = new SqlBulkCopy(cn) { DestinationTableName = "#o" })
        {
            var t = new DataTable();
            t.Columns.Add("n", typeof(int)); t.Columns.Add("Slot", typeof(int)); t.Columns.Add("Llave", typeof(string));
            for (int i = 0; i < filas.Count; i++) t.Rows.Add(i, filas[i].SlotN, (object)filas[i].Llave ?? DBNull.Value);
            bulk.WriteToServer(t);
        }
        var malos = Convert.ToInt32(Escalar(cn,
            "SELECT COUNT(*) FROM #o AS a JOIN #o AS b ON b.n = a.n + 1 " +
            "WHERE NOT (a.Llave > b.Llave OR (a.Llave = b.Llave AND a.Slot > b.Slot) OR (a.Llave = b.Llave AND a.Slot = b.Slot) " +
            "           OR (a.Llave IS NOT NULL AND b.Llave IS NULL) OR (a.Llave IS NULL AND b.Llave IS NULL AND a.Slot >= b.Slot)); DROP TABLE #o;"));
        return malos == 0;
    }

    static void Comparar(string caso, List<Fila> esperado, List<Fila> obtenido, bool exacto, HashSet<string> candidatas)
    {
        var e = esperado.Select(f => f.Firma).OrderBy(x => x, StringComparer.Ordinal).ToList();
        var o = obtenido.Select(f => f.Firma).OrderBy(x => x, StringComparer.Ordinal).ToList();
        if (e.SequenceEqual(o, StringComparer.Ordinal)) { Chk(caso + " [exacta]", "", ""); return; }
        if (exacto)
        {
            var se = new HashSet<string>(e, StringComparer.Ordinal); var so = new HashSet<string>(o, StringComparer.Ordinal);
            Chk(caso + " [exacta]", "filas=" + e.Count + " " , "filas=" + o.Count + " " + Dif(se, so).Replace("\u0001", " | ").Replace("\u0002", ""));
            return;
        }
        // Grupos mixtos (base _CI): por (Slot, llave sin mayusculas) los conteos deben
        // coincidir, cada lado una fila por grupo, y la grafia elegida ser posible.
        Func<List<Fila>, Dictionary<string, List<Fila>>> agrupar = l => l.GroupBy(f => f.Slot + "|" + (f.Llave == null ? "\u0002" : f.Llave.ToUpperInvariant()))
                                                                         .ToDictionary(g => g.Key, g => g.ToList(), StringComparer.Ordinal);
        var ge = agrupar(esperado); var go = agrupar(obtenido);
        var problemas = new List<string>();
        foreach (var k in ge.Keys.Union(go.Keys))
        {
            List<Fila> x, y;
            if (!ge.TryGetValue(k, out x) || !go.TryGetValue(k, out y)) { problemas.Add("grupo solo de un lado: " + k); continue; }
            if (x.Count != 1 || y.Count != 1) { problemas.Add("grupo con " + x.Count + "/" + y.Count + " filas: " + k); continue; }
            var fx = x[0]; var fy = y[0];
            if (fx.Inc != fy.Inc || fx.SorInc != fy.SorInc || fx.Pet != fy.Pet || fx.SorPet != fy.SorPet || fx.Total != fy.Total) problemas.Add("conteos distintos: " + k);
            if (fy.Llave != null && !candidatas.Contains(fy.SlotN + "|" + fy.Llave)) problemas.Add("grafia no posible: " + fy.Slot + " " + fy.Llave);
        }
        Chk(caso + " [salvo grafia elegida en grupos mixtos]", "", string.Join(" ; ", problemas.Take(10)));
        Info(caso + ": grupos donde la grafia elegida difiere de ORIGINAL: " +
             ge.Keys.Count(k => go.ContainsKey(k) && ge[k][0].Llave != go[k][0].Llave) + " de " + ge.Count);
    }

    // ------------------------------------------------------------------ planes

    static readonly string[] VARIANTES = { "ORIGINAL", "A", "U1", "COMPLETA", "VENTANA" };
    static string Texto(string v)
    {
        switch (v)
        {
            case "ORIGINAL": return ORIGINAL;
            case "A": return A;
            case "U1": return U1;
            case "COMPLETA": return ExperienciaSlotPrototipo.LecturaCompleta;
            default: return ExperienciaSlotPrototipo.LecturaVentana;
        }
    }

    static void Planes(SqlConnection cn, string esc)
    {
        Console.WriteLine();
        Console.WriteLine("---- planes reales (" + esc + ") ----");
        foreach (var v in VARIANTES)
        {
            string xml = null;
            using (var on = new SqlCommand("SET STATISTICS XML ON;", cn)) on.ExecuteNonQuery();
            using (var c = Comando(cn, Texto(v)))
            using (var rd = c.ExecuteReader())
            {
                do
                {
                    if (rd.FieldCount == 1 && rd.GetName(0).Contains("Showplan")) { while (rd.Read()) xml = rd.GetString(0); }
                    else while (rd.Read()) { }
                } while (rd.NextResult());
            }
            using (var off = new SqlCommand("SET STATISTICS XML OFF;", cn)) off.ExecuteNonQuery();
            var archivo = Path.Combine(salida, esc + "_" + v + ".sqlplan");
            File.WriteAllText(archivo, xml ?? "", Encoding.UTF8);
            Resumir(v, xml);
        }
    }

    static void Resumir(string v, string xml)
    {
        if (xml == null) { fallos++; Console.WriteLine("FAIL  plan de " + v + " no capturado"); return; }
        var d = new XmlDocument(); d.LoadXml(xml);
        var ns = new XmlNamespaceManager(d.NameTable); ns.AddNamespace("p", "http://schemas.microsoft.com/sqlserver/2004/07/showplan");
        var qp = d.SelectSingleNode("//p:QueryPlan", ns);
        var qts = qp.SelectSingleNode("p:QueryTimeStats", ns);
        var mg = qp.SelectSingleNode("p:MemoryGrantInfo", ns);
        var avisos = d.SelectNodes("//p:Warnings", ns).Count;
        var accesos = new List<string>();
        foreach (XmlNode op in d.SelectNodes("//p:RelOp[p:IndexScan]", ns))
        {
            var isc = op.SelectSingleNode("p:IndexScan", ns);
            var obj = isc.SelectSingleNode("p:Object", ns);
            long leidas = 0, filas = 0;
            foreach (XmlNode t in op.SelectNodes("p:RunTimeInformation/p:RunTimeCountersPerThread", ns))
            {
                leidas += t.Attributes["ActualRowsRead"] != null ? long.Parse(t.Attributes["ActualRowsRead"].Value) : 0;
                filas += long.Parse(t.Attributes["ActualRows"].Value);
            }
            accesos.Add(op.Attributes["PhysicalOp"].Value + " " + (obj.Attributes["Index"] != null ? obj.Attributes["Index"].Value : obj.Attributes["Table"].Value) +
                        (isc.SelectSingleNode("p:SeekPredicates", ns) != null ? " [SEEK]" : "") + " leidas=" + leidas + " salen=" + filas);
        }
        // Donde se evalua la normalizacion: filas del operador que la calcula.
        var norm = new List<string>();
        foreach (XmlNode op in d.SelectNodes("//p:RelOp[p:ComputeScalar]", ns))
        {
            var dv = op.SelectNodes("p:ComputeScalar/p:DefinedValues/p:DefinedValue/p:ScalarOperator", ns).Cast<XmlNode>()
                       .Any(s => s.Attributes["ScalarString"] != null && s.Attributes["ScalarString"].Value.Contains("replace(isnull("));
            if (!dv) continue;
            long filas = 0;
            foreach (XmlNode t in op.SelectNodes("p:RunTimeInformation/p:RunTimeCountersPerThread", ns)) filas += long.Parse(t.Attributes["ActualRows"].Value);
            norm.Add(filas.ToString(CultureInfo.InvariantCulture));
        }
        var ops = d.SelectNodes("//p:RelOp", ns).Cast<XmlNode>().Select(o => o.Attributes["PhysicalOp"].Value).GroupBy(x => x).Select(g => g.Key + "x" + g.Count());
        Info("PLAN " + v + ": CPU=" + qts.Attributes["CpuTime"].Value + "ms Elapsed=" + qts.Attributes["ElapsedTime"].Value + "ms DOP=" +
             qp.Attributes["DegreeOfParallelism"].Value + " NonParallel=" + (qp.Attributes["NonParallelPlanReason"] != null ? qp.Attributes["NonParallelPlanReason"].Value : "-") +
             " grant=" + (mg != null && mg.Attributes["GrantedMemory"] != null ? mg.Attributes["GrantedMemory"].Value : "0") + "KB usado=" +
             (mg != null && mg.Attributes["MaxUsedMemory"] != null ? mg.Attributes["MaxUsedMemory"].Value : "0") + "KB avisos=" + avisos);
        Info("      accesos: " + string.Join(" | ", accesos));
        Info("      normalizacion evaluada sobre filas: [" + string.Join(",", norm) + "]  operadores: " + string.Join(" ", ops));
    }

    // ------------------------------------------------------------------ benchmark

    class Medida { public string Var; public int Rep; public long Filas; public double Ms; public long Cpu, Logicas, Fisicas; }

    static long[] Contadores(SqlConnection cn)
    {
        using (var c = new SqlCommand("SELECT cpu_time, logical_reads, reads FROM sys.dm_exec_sessions WHERE session_id = @@SPID", cn))
        using (var rd = c.ExecuteReader()) { rd.Read(); return new[] { (long)rd.GetInt32(0), rd.GetInt64(1), rd.GetInt64(2) }; }
    }

    static Medida Medir(SqlConnection cn, string v, int rep)
    {
        var antes = Contadores(cn);
        var sw = Stopwatch.StartNew();
        long filas = 0;
        using (var c = Comando(cn, Texto(v)))
        using (var rd = c.ExecuteReader())
            while (rd.Read()) { filas++; for (int i = 0; i < rd.FieldCount; i++) rd.GetValue(i); }
        sw.Stop();
        var despues = Contadores(cn);
        return new Medida { Var = v, Rep = rep, Filas = filas, Ms = sw.Elapsed.TotalMilliseconds,
                            Cpu = despues[0] - antes[0], Logicas = despues[1] - antes[1], Fisicas = despues[2] - antes[2] };
    }

    static double Mediana(IEnumerable<double> xs)
    {
        var l = xs.OrderBy(x => x).ToList();
        return l.Count == 0 ? 0 : (l.Count % 2 == 1 ? l[l.Count / 2] : (l[l.Count / 2 - 1] + l[l.Count / 2]) / 2.0);
    }

    static void Benchmark(SqlConnection cn, string esc, int reps)
    {
        Console.WriteLine();
        Console.WriteLine("---- benchmark (" + esc + "): 1 calentamiento + " + reps + " repeticiones rotadas, sin limpiar caches ----");
        var med = new List<Medida>();
        foreach (var v in VARIANTES) Medir(cn, v, 0);
        for (int r = 1; r <= reps; r++)
            for (int k = 0; k < VARIANTES.Length; k++)
            {
                var v = VARIANTES[(r - 1 + k) % VARIANTES.Length];
                var m = Medir(cn, v, r);
                med.Add(m);
                Console.WriteLine(string.Format(CultureInfo.InvariantCulture, "RUN   rep={0} {1,-9} filas={2,7} elapsed={3,8:0.0}ms cpu={4,6}ms logicas={5,8} fisicas={6}",
                                                r, v, m.Filas, m.Ms, m.Cpu, m.Logicas, m.Fisicas));
            }
        Console.WriteLine();
        Console.WriteLine("MEDIANA variante    filas  elapsed_ms  cpu_ms  lecturas_logicas");
        var combos = new Dictionary<string, string[]> {
            { "ORIGINAL", new[] { "ORIGINAL" } }, { "A", new[] { "A" } }, { "U1", new[] { "U1" } },
            { "A+U1", new[] { "A", "U1" } }, { "COMPLETA", new[] { "COMPLETA" } }, { "VENTANA", new[] { "VENTANA" } }, { "VENTANA+U1", new[] { "VENTANA", "U1" } } };
        foreach (var kv in combos)
        {
            var porRep = Enumerable.Range(1, reps).Select(r => med.Where(m => m.Rep == r && kv.Value.Contains(m.Var)).ToList()).ToList();
            Console.WriteLine(string.Format(CultureInfo.InvariantCulture, "MEDIANA {0,-11} {1,6} {2,10:0.0} {3,7:0.0} {4,12:0}",
                kv.Key, porRep[0].Sum(m => m.Filas), Mediana(porRep.Select(l => l.Sum(m => m.Ms))), Mediana(porRep.Select(l => (double)l.Sum(m => m.Cpu))),
                Mediana(porRep.Select(l => (double)l.Sum(m => m.Logicas)))));
        }
    }
}
