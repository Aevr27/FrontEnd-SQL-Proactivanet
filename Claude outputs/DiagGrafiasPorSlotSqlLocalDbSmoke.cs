// DiagGrafiasPorSlotSqlLocalDbSmoke.cs - prueba sql/diag/diag_experiencia_grafias_por_slot.sql
// en bases DESECHABLES de SQL Server LocalDB que se crean y se borran en cada
// corrida. Nunca toca QA: la instancia es (localdb)\MSSQLLocalDB salvo que se
// pase otra que tambien sea LocalDB (se rechaza cualquier otra).
//
// Esquema y datos: diag_grafias_fixture.sql (copia de las constantes DDL y
// SEMILLA de tools/tests/UniversoCategoriasSqlLocalDbSmoke.cs + extras).
//
// Escenarios (misma semilla):
//   CI_AS_140  SQL_Latin1_General_CP1_CI_AS (la de QA), compatibilidad 140
//   CI_AS_MAX  igual, compatibilidad maxima de la instancia (expansion de UDF
//              si es 2019+); se omite si la maxima es 140
//   CS_AS      Latin1_General_CS_AS: la vista separa mayusculas -> nada mixto
//   CI_AI      Latin1_General_CI_AI: tambien junta acentos
// tempdb queda con la intercalacion del servidor, distinta de CS_AS / CI_AI.
//
// En cada escenario:
//   - corre el diagnostico DOS veces en la misma sesion como un usuario con
//     solo db_datareader + EXECUTE en las 3 funciones + VIEW DEFINITION;
//   - foto de la base antes / despues (objetos, definiciones, principales,
//     filas + CHECKSUM_AGG por tabla, contadores de escritura de
//     sys.dm_db_index_operational_stats) y que no queden #tablas;
//   - oraculo independiente de los grupos mixtos desde dbo.vw_TicketsSlotsBase
//     con la intercalacion de la propia columna (no con DATABASE_DEFAULT);
//   - lo que la vista devolvio HOY (lectura de antes y de A + U1, mismo texto
//     que ExperienciaQueries) contra lo que el diagnostico dice que puede
//     faltar: toda ruta / C1 / C1&C2 ausente debe estar en T4, y toda la que
//     T4 no marca debe estar; es_hoja estable para los padres que T5b no lista;
//   - consistencia T1..T7 y los casos esperados de la semilla.
// Con un tercer argumento corre tambien el script ORIGINAL en CI_AS_140 e
// informa (sin contar como fallo) en que difiere.
//
// Compilar y correr (Windows, .NET Framework, C# 5):
//   %windir%\Microsoft.NET\Framework64\v4.0.30319\csc.exe /nologo /out:DiagGrafias.exe ^
//       /r:System.dll /r:System.Core.dll /r:System.Data.dll DiagGrafiasPorSlotSqlLocalDbSmoke.cs
//   DiagGrafias.exe diag_experiencia_grafias_por_slot.sql diag_grafias_fixture.sql [original.sql] [instancia]
// Sale 0 si todo paso.
using System;
using System.Collections.Generic;
using System.Data.SqlClient;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

public static class DiagGrafiasPorSlotSmoke
{
    static string Instancia = @"(localdb)\MSSQLLocalDB";
    static int fallos;
    const string LECTOR = "diag_lector";

    // Orden en que el diagnostico devuelve sus conjuntos de resultados. Un
    // conjunto vacio no trae la columna Seccion con valor, por eso se nombran
    // por posicion y, si traen filas, se comprueba que coincida.
    static readonly string[] SECCIONES = { "T0a", "T0a2", "T0b", "T0c", "T0d", "T1", "T2", "T3", "T4", "T5a", "T5b", "T6", "T7", "T7b" };

    class Escenario
    {
        public string Nombre, Collation, Tipo;
        public int Compat;
    }

    class Tabla
    {
        public string Nombre;
        public List<string> Cols = new List<string>();
        public List<object[]> Filas = new List<object[]>();
        public int Col(string n)
        {
            var i = Cols.IndexOf(n);
            if (i < 0) throw new Exception("la seccion " + Nombre + " no tiene la columna " + n);
            return i;
        }
        public string S(object[] f, string c)
        {
            var v = f[Col(c)];
            return v == null || v is DBNull ? null : Convert.ToString(v, CultureInfo.InvariantCulture);
        }
        public long L(object[] f, string c)
        {
            var v = f[Col(c)];
            return v == null || v is DBNull ? long.MinValue : Convert.ToInt64(v, CultureInfo.InvariantCulture);
        }
    }

    class Corrida
    {
        public List<Tabla> Tablas = new List<Tabla>();
        public List<string> Errores = new List<string>();
        public Tabla Sec(string nombre)
        {
            var t = Tablas.FirstOrDefault(x => x.Nombre == nombre);
            if (t == null) throw new Exception("falta la seccion " + nombre);
            return t;
        }
        public bool Tiene(string nombre) { return Tablas.Any(x => x.Nombre == nombre); }
    }

    // ---------------------------------------------------------------- utilidades

    static void Chk(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado, CultureInfo.InvariantCulture);
        var o = Convert.ToString(obtenido, CultureInfo.InvariantCulture);
        var ok = string.Equals(e, o, StringComparison.Ordinal);
        if (!ok) fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "\n        esperado=" + e + "\n        obtenido=" + o));
    }
    static void Info(string texto) { Console.WriteLine("INFO  " + texto); }

    static SqlConnection Abrir(string db)
    {
        var cn = new SqlConnection("Server=" + Instancia + ";Integrated Security=true;Pooling=false;Database=" + db + ";");
        cn.Open();
        return cn;
    }

    static List<string> Lotes(string sql)
    {
        var lotes = new List<string>();
        foreach (var l in Regex.Split(sql.Replace("\r\n", "\n"), @"^[ \t]*GO[ \t]*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
        {
            var sinComentarios = Regex.Replace(Regex.Replace(l, @"/\*.*?\*/", "", RegexOptions.Singleline), @"--[^\n]*", "");
            if (sinComentarios.Trim().Length > 0) lotes.Add(l);
        }
        return lotes;
    }

    static void Exec(SqlConnection cn, string sql)
    {
        foreach (var lote in Lotes(sql))
            using (var c = new SqlCommand(lote, cn) { CommandTimeout = 600 }) c.ExecuteNonQuery();
    }

    static List<object[]> Filas(SqlConnection cn, string sql, params object[] pares)
    {
        var r = new List<object[]>();
        using (var c = new SqlCommand(sql, cn) { CommandTimeout = 600 })
        {
            for (int i = 0; i + 1 < pares.Length; i += 2) c.Parameters.AddWithValue((string)pares[i], pares[i + 1]);
            using (var rd = c.ExecuteReader())
                while (rd.Read())
                {
                    var v = new object[rd.FieldCount];
                    rd.GetValues(v);
                    r.Add(v);
                }
        }
        return r;
    }

    static object Escalar(SqlConnection cn, string sql)
    {
        using (var c = new SqlCommand(sql, cn) { CommandTimeout = 600 }) return c.ExecuteScalar();
    }

    static string Txt(object v) { return v == null || v is DBNull ? null : Convert.ToString(v, CultureInfo.InvariantCulture); }

    // Corre un script por lotes, como sqlcmd sin -b: un lote que falla se
    // registra y se sigue con el siguiente.
    static Corrida Correr(SqlConnection cn, string sql, string[] nombres)
    {
        var r = new Corrida();
        int pos = 0, nLote = 0;
        foreach (var lote in Lotes(sql))
        {
            nLote++;
            try
            {
                using (var c = new SqlCommand(lote, cn) { CommandTimeout = 1200 })
                using (var rd = c.ExecuteReader())
                {
                    do
                    {
                        if (rd.FieldCount == 0) continue;
                        var t = new Tabla();
                        for (int i = 0; i < rd.FieldCount; i++) t.Cols.Add(rd.GetName(i));
                        while (rd.Read())
                        {
                            var v = new object[rd.FieldCount];
                            rd.GetValues(v);
                            t.Filas.Add(v);
                        }
                        var porFila = t.Cols.Count > 0 && t.Cols[0] == "Seccion" && t.Filas.Count > 0 ? Txt(t.Filas[0][0]) : null;
                        if (nombres != null)
                        {
                            t.Nombre = pos < nombres.Length ? nombres[pos] : "extra" + pos;
                            if (porFila != null && porFila != t.Nombre)
                                r.Errores.Add("conjunto " + (pos + 1) + ": se esperaba " + t.Nombre + " y trae Seccion=" + porFila);
                        }
                        else
                            t.Nombre = porFila ?? ("vacia" + pos);
                        pos++;
                        r.Tablas.Add(t);
                    } while (rd.NextResult());
                }
            }
            catch (SqlException ex)
            {
                r.Errores.Add("lote " + nLote + ": " + ex.Message.Replace("\n", " "));
            }
        }
        return r;
    }

    // ------------------------------------------------- replicas de ExperienciaQueries

    static string C1DeTsql(string ruta)
    {
        if (string.IsNullOrEmpty(ruta)) return string.Empty;
        var inicio = ruta[0] == '/' ? 1 : 0;
        var sig = ruta.IndexOf('/', inicio);
        var seg = sig < 0 ? ruta.Substring(inicio) : ruta.Substring(inicio, sig - inicio);
        return seg.Trim();
    }
    static string C1De(string ruta)
    {
        if (string.IsNullOrEmpty(ruta)) return ruta;
        var partes = ruta.Split('/');
        for (int i = 0; i < partes.Length; i++) if (partes[i].Length > 0) return partes[i];
        return ruta;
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
    // es_hoja de ArmarCategoriasV2ConUniverso.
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

    // ------------------------------------------------------------------- main

    public static int Main(string[] args)
    {
        if (args.Length < 2)
        {
            Console.WriteLine("uso: DiagGrafias.exe diag.sql fixture.sql [original.sql] [instancia LocalDB]");
            return 2;
        }
        var diag = File.ReadAllText(args[0], Encoding.UTF8);
        fixtureTexto = File.ReadAllText(args[1], Encoding.UTF8);
        string original = null;
        if (args.Length > 2 && args[2].Length > 0 && args[2] != "-") original = File.ReadAllText(args[2], Encoding.UTF8);
        if (args.Length > 3) Instancia = args[3];
        if (!Instancia.StartsWith("(localdb)", StringComparison.OrdinalIgnoreCase))
        {
            Console.WriteLine("Solo LocalDB: la instancia debe empezar con (localdb).");
            return 2;
        }

        int mayor;
        string version;
        using (var m = Abrir("master"))
        {
            mayor = Convert.ToInt32(Escalar(m, "SELECT CONVERT(INT, SERVERPROPERTY('ProductMajorVersion'))"));
            version = Txt(Escalar(m, "SELECT CONVERT(NVARCHAR(200), SERVERPROPERTY('ProductVersion')) + N' ' + CONVERT(NVARCHAR(200), SERVERPROPERTY('Edition'))"));
        }
        Info("instancia " + Instancia + ": " + version);
        if (mayor < 13)
        {
            Console.WriteLine("FAIL  se necesita SQL Server 2016+ (HASHBYTES sin limite y sys.database_scoped_configurations)");
            return 1;
        }
        var maxCompat = mayor * 10;

        var escenarios = new List<Escenario>();
        escenarios.Add(new Escenario { Nombre = "CI_AS_140", Collation = "SQL_Latin1_General_CP1_CI_AS", Compat = 140, Tipo = "CI_AS" });
        if (maxCompat != 140)
            escenarios.Add(new Escenario { Nombre = "CI_AS_" + maxCompat, Collation = "SQL_Latin1_General_CP1_CI_AS", Compat = maxCompat, Tipo = "CI_AS" });
        escenarios.Add(new Escenario { Nombre = "CS_AS", Collation = "Latin1_General_CS_AS", Compat = 140, Tipo = "CS" });
        escenarios.Add(new Escenario { Nombre = "CI_AI", Collation = "Latin1_General_CI_AI", Compat = 140, Tipo = "CI_AI" });

        var riesgoPorEscenario = new Dictionary<string, string>();
        foreach (var e in escenarios)
        {
            Console.WriteLine();
            Console.WriteLine("==================== " + e.Nombre + " (" + e.Collation + ", compatibilidad " + e.Compat + ")");
            var db = "DiagGrafias_" + e.Nombre + "_" + Guid.NewGuid().ToString("N").Substring(0, 8);
            try
            {
                using (var m = Abrir("master"))
                {
                    Exec(m, "CREATE DATABASE [" + db + "] COLLATE " + e.Collation);
                    Exec(m, "ALTER DATABASE [" + db + "] SET COMPATIBILITY_LEVEL = " + e.Compat);
                    // Sin estadisticas automaticas: el motor las crea en cualquier
                    // SELECT y la foto de antes / despues las contaria como cambio.
                    Exec(m, "ALTER DATABASE [" + db + "] SET AUTO_CREATE_STATISTICS OFF");
                    Exec(m, "ALTER DATABASE [" + db + "] SET AUTO_UPDATE_STATISTICS OFF");
                }
                var riesgo = Escenario1(e, db, diag, e.Nombre == "CI_AS_140" ? original : null);
                if (riesgo != null) riesgoPorEscenario[e.Nombre] = riesgo;
            }
            catch (Exception ex)
            {
                fallos++;
                Console.WriteLine("FAIL  " + e.Nombre + ": excepcion " + ex);
            }
            finally
            {
                SqlConnection.ClearAllPools();
                using (var m = Abrir("master"))
                    Exec(m, "IF DB_ID(N'" + db + "') IS NOT NULL BEGIN ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "]; END");
                using (var m = Abrir("master"))
                    Chk(e.Nombre + " base desechable borrada", "0", Convert.ToString(Escalar(m, "SELECT COUNT(*) FROM sys.databases WHERE name = N'" + db + "'")));
            }
        }

        string a, b;
        if (riesgoPorEscenario.TryGetValue("CI_AS_140", out a) && riesgoPorEscenario.TryGetValue("CI_AS_" + maxCompat, out b))
            Chk("CI_AS: mismas grafias en riesgo con compatibilidad 140 y " + maxCompat + " (no dependen del plan)", a, b);

        Console.WriteLine();
        Console.WriteLine(fallos == 0 ? "TODO OK" : fallos + " FALLO(S)");
        return fallos == 0 ? 0 : 1;
    }

    // Devuelve el conjunto de grafias de T4 (para comparar escenarios).
    static string Escenario1(Escenario e, string db, string diag, string original)
    {
        using (var dbo = Abrir(db))
        {
            Exec(dbo, fixtureTexto);
            Exec(dbo, "CREATE USER " + LECTOR + " WITHOUT LOGIN;\n" +
                      "ALTER ROLE db_datareader ADD MEMBER " + LECTOR + ";\n" +
                      "GRANT EXECUTE ON dbo.fn_NormalizaCategoria TO " + LECTOR + ";\n" +
                      "GRANT EXECUTE ON dbo.fn_CategoriaC1 TO " + LECTOR + ";\n" +
                      "GRANT EXECUTE ON dbo.fn_CategoriaC1C2 TO " + LECTOR + ";\n" +
                      "GRANT VIEW DEFINITION TO " + LECTOR + ";\n" +
                      "GRANT VIEW DATABASE STATE TO " + LECTOR + ";");

            var antes = Foto(dbo);
            Corrida r1, r2;
            List<string> tempQuedan;
            using (var cn = Abrir(db))
            {
                Exec(cn, "EXECUTE AS USER = N'" + LECTOR + "';");
                Chk(e.Nombre + " corre como usuario de solo lectura", LECTOR, Txt(Escalar(cn, "SELECT USER_NAME()")));
                r1 = Correr(cn, diag, SECCIONES);
                r2 = Correr(cn, diag, SECCIONES);
                Exec(cn, "REVERT;");
                tempQuedan = TemporalesVivas(cn, diag);
            }
            var despues = Foto(dbo);

            // ---- 1. corre completo, y otra vez en la misma sesion ----
            Chk(e.Nombre + " 1. corrida completa sin errores", "", string.Join(" | ", r1.Errores));
            Chk(e.Nombre + " 1. conjuntos de resultados (T0a..T7b)", string.Join(",", SECCIONES), string.Join(",", r1.Tablas.Select(t => t.Nombre)));
            Chk(e.Nombre + " 1. segunda corrida en la misma sesion sin errores", "", string.Join(" | ", r2.Errores));
            Chk(e.Nombre + " 1. segunda corrida: mismas filas por seccion",
                string.Join(",", r1.Tablas.Select(t => t.Nombre + "=" + t.Filas.Count)),
                string.Join(",", r2.Tablas.Select(t => t.Nombre + "=" + t.Filas.Count)));
            if (r1.Errores.Count > 0 || !r1.Tiene("T7b")) return null;

            // ---- 7. solo tempdb ----
            Chk(e.Nombre + " 7. la base no cambio (objetos, definiciones, principales, filas, checksums, escrituras)", "", Diferencias(antes, despues));
            Chk(e.Nombre + " 7. no quedan #tablas en la sesion", "", string.Join(",", tempQuedan));

            Imprimir(r1);

            // ---- 5. T0 ----
            ChequeosT0(e, dbo, r1);

            // ---- 4. consistencia interna ----
            Consistencia(e, r1);

            // ---- 6. intercalacion: oraculo + vista real ----
            Oraculo(e, dbo, r1);
            Universos(e, dbo, r1);

            // ---- 2 y 3. casos de la semilla ----
            Casos(e, r1);

            if (original != null) CompararOriginal(db, original, r1);

            var t4 = r1.Sec("T4");
            return string.Join(",", t4.Filas.Select(f => t4.S(f, "Grafia")).OrderBy(x => x, StringComparer.Ordinal));
        }
    }

    static string fixtureTexto;

    // ------------------------------------------------------------- solo lectura

    static SortedDictionary<string, string> Foto(SqlConnection cn)
    {
        var d = new SortedDictionary<string, string>(StringComparer.Ordinal);
        foreach (var f in Filas(cn, "SELECT s.name, o.name, o.type, CONVERT(NVARCHAR(30), o.create_date, 126), CONVERT(NVARCHAR(30), o.modify_date, 126) " +
                                   "FROM sys.objects AS o JOIN sys.schemas AS s ON s.schema_id = o.schema_id WHERE o.is_ms_shipped = 0"))
            d["obj|" + Txt(f[0]) + "." + Txt(f[1]) + "|" + Txt(f[2])] = Txt(f[3]) + "|" + Txt(f[4]);
        foreach (var f in Filas(cn, "SELECT OBJECT_NAME(m.object_id), CONVERT(NVARCHAR(100), HASHBYTES('SHA2_256', m.definition), 2) " +
                                   "FROM sys.sql_modules AS m JOIN sys.objects AS o ON o.object_id = m.object_id WHERE o.is_ms_shipped = 0"))
            d["def|" + Txt(f[0])] = Txt(f[1]);
        foreach (var f in Filas(cn, "SELECT name, type FROM sys.database_principals"))
            d["princ|" + Txt(f[0])] = Txt(f[1]);
        d["permisos"] = Txt(Escalar(cn, "SELECT COUNT(*) FROM sys.database_permissions"));
        foreach (var f in Filas(cn, "SELECT s.name, t.name FROM sys.tables AS t JOIN sys.schemas AS s ON s.schema_id = t.schema_id WHERE t.is_ms_shipped = 0"))
        {
            var nombre = "[" + Txt(f[0]).Replace("]", "]]") + "].[" + Txt(f[1]).Replace("]", "]]") + "]";
            var v = Filas(cn, "SELECT COUNT_BIG(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM " + nombre)[0];
            d["tabla|" + nombre] = Txt(v[0]) + "|" + Txt(v[1]);
        }
        d["escrituras"] = Txt(Escalar(cn,
            "SELECT ISNULL(SUM(s.leaf_insert_count + s.leaf_delete_count + s.leaf_update_count + s.leaf_ghost_count + " +
            "s.nonleaf_insert_count + s.nonleaf_delete_count + s.nonleaf_update_count), 0) " +
            "FROM sys.dm_db_index_operational_stats(DB_ID(), NULL, NULL, NULL) AS s " +
            "JOIN sys.objects AS o ON o.object_id = s.object_id WHERE o.is_ms_shipped = 0"));
        return d;
    }

    static string Diferencias(SortedDictionary<string, string> a, SortedDictionary<string, string> b)
    {
        var dif = new List<string>();
        foreach (var k in a.Keys.Union(b.Keys).OrderBy(x => x, StringComparer.Ordinal))
        {
            string va, vb;
            a.TryGetValue(k, out va);
            b.TryGetValue(k, out vb);
            if (va != vb) dif.Add(k + ": " + (va ?? "(no estaba)") + " -> " + (vb ?? "(ya no esta)"));
        }
        return string.Join(" | ", dif);
    }

    static List<string> TemporalesVivas(SqlConnection cn, string script)
    {
        var nombres = Regex.Matches(script, @"#[A-Za-z_][A-Za-z0-9_]*").Cast<Match>().Select(m => m.Value)
                           .Distinct(StringComparer.OrdinalIgnoreCase).ToList();
        var vivas = new List<string>();
        foreach (var n in nombres)
            if (Escalar(cn, "SELECT OBJECT_ID(N'tempdb.." + n + "')") is int) vivas.Add(n);
        return vivas;
    }

    // ---------------------------------------------------------------------- T0

    static void ChequeosT0(Escenario e, SqlConnection dbo, Corrida r)
    {
        var p = e.Nombre + " 5. ";
        var t0a = r.Sec("T0a");
        Chk(p + "T0a una fila; compatibilidad e intercalacion de la base", "1|" + e.Compat + "|" + e.Collation,
            t0a.Filas.Count + "|" + t0a.S(t0a.Filas[0], "Compatibilidad") + "|" + t0a.S(t0a.Filas[0], "IntercalacionBase"));
        Info("T0a tempdb = " + t0a.S(t0a.Filas[0], "IntercalacionTempdb") + "; servidor = " + t0a.S(t0a.Filas[0], "IntercalacionServidor"));

        var t0a2 = r.Sec("T0a2");
        Chk(p + "T0a2 una fila (NULL si la version no tiene expansion de UDF)", 1, t0a2.Filas.Count);

        var t0b = r.Sec("T0b");
        Func<string, string, string> igual = (obj, col) =>
        {
            var f = t0b.Filas.FirstOrDefault(x => t0b.S(x, "Objeto") == obj && t0b.S(x, "Columna") == col);
            return f == null ? "(sin fila)" : t0b.S(f, "collation_name") + "|" + t0b.S(f, "IgualABase");
        };
        Chk(p + "T0b [Categoria V2] de vw_TBSlotCAT con la intercalacion de la base", e.Collation + "|SI", igual("dbo.vw_TBSlotCAT", "Categoria V2"));
        Chk(p + "T0b CategoriaV2 de vw_TicketsSlotsBase con la intercalacion de la base", e.Collation + "|SI", igual("dbo.vw_TicketsSlotsBase", "CategoriaV2"));

        var t0c = r.Sec("T0c");
        var hay = Convert.ToInt32(Escalar(dbo, "SELECT COUNT(*) FROM sys.all_columns WHERE object_id = OBJECT_ID(N'sys.sql_modules') AND name = N'is_inlineable'"));
        Chk(p + "T0c tres funciones, InlineableDisponible = la columna existe en esta version", "3|" + hay + "|" + hay + "|" + hay,
            t0c.Filas.Count + "|" + string.Join("|", t0c.Filas.Select(f => t0c.S(f, "InlineableDisponible"))));
        Chk(p + "T0c EsInlineable NULL solo si la version no tiene la columna", hay == 1 ? "NN|NN|NN" : "NULL|NULL|NULL",
            string.Join("|", t0c.Filas.Select(f => t0c.S(f, "EsInlineable") == null ? "NULL" : "NN")));
        Info("T0c EsInlineable = " + string.Join(", ", t0c.Filas.Select(f => t0c.S(f, "Funcion") + ":" + (t0c.S(f, "EsInlineable") ?? "NULL")))
             + "; T0a2 ExpansionUdfBase = " + (t0a2.S(t0a2.Filas[0], "ExpansionUdfBase") ?? "NULL"));

        var t0d = r.Sec("T0d");
        Chk(p + "T0d seis supuestos sobre las vistas, todos SI", "6|SI,SI,SI,SI,SI,SI",
            t0d.Filas.Count + "|" + string.Join(",", t0d.Filas.Select(f => t0d.S(f, "Resultado"))));
    }

    // --------------------------------------------------------- consistencia

    static void Consistencia(Escenario e, Corrida r)
    {
        var p = e.Nombre + " 4. ";
        var t1 = r.Sec("T1"); var t2 = r.Sec("T2"); var t3 = r.Sec("T3"); var t4 = r.Sec("T4");
        var t5a = r.Sec("T5a"); var t5b = r.Sec("T5b"); var t6 = r.Sec("T6"); var t7 = r.Sec("T7"); var t7b = r.Sec("T7b");

        Func<string, string, long> t1v = (ventana, col) =>
        {
            var f = t1.Filas.FirstOrDefault(x => t1.S(x, "Ventana") == ventana);
            return f == null ? 0 : t1.L(f, col);
        };
        foreach (var par in new[] { new { V = "fuera", T = t2 }, new { V = "ventana", T = t3 } })
        {
            var t = par.T;
            Chk(p + "T1 " + par.V + ": grupos mixtos y tickets = los de " + t.Nombre,
                t1v(par.V, "GruposConVariasGrafias") + "|" + t1v(par.V, "TicketsEnGruposMixtos"),
                t.Filas.Select(f => t.L(f, "Grupo")).Distinct().Count() + "|" + t.Filas.Sum(f => t.L(f, "Tickets")));
            Chk(p + t.Nombre + ": cada grupo trae tantas filas como GrafiasEnGrupo (> 1) y un solo SLOT", "",
                string.Join(",", t.Filas.GroupBy(f => t.L(f, "Grupo"))
                    .Where(g => g.Count() != t.L(g.First(), "GrafiasEnGrupo") || g.Count() < 2
                                || g.Select(f => t.L(f, "Slot")).Distinct().Count() != 1)
                    .Select(g => g.Key.ToString(CultureInfo.InvariantCulture))));
            Chk(p + t.Nombre + ": EnRiesgo = 1 solo si ninguna puerta la asegura", "",
                string.Join(",", t.Filas.Where(f => (t.L(f, "EnRiesgo") == 1) != (t.L(f, "SolaEnOtroSlot") + t.L(f, "SolaEnUnMes") + t.L(f, "PorIniciativa") == 0))
                                        .Select(f => t.S(f, "Grafia"))));
            Chk(p + "T1 " + par.V + ": CategoriasAfectadas <= GruposConVariasGrafias", "True",
                t1v(par.V, "CategoriasAfectadas") <= t1v(par.V, "GruposConVariasGrafias"));
        }

        var mixtas = t2.Filas.Select(f => new { S = t2.S(f, "Grafia"), F = 1, V = 0, T = t2.L(f, "Tickets"), R = t2.L(f, "EnRiesgo") })
            .Concat(t3.Filas.Select(f => new { S = t3.S(f, "Grafia"), F = 0, V = 1, T = t3.L(f, "Tickets"), R = t3.L(f, "EnRiesgo") })).ToList();
        var enRiesgoT23 = new HashSet<string>(mixtas.Where(x => x.R == 1).Select(x => x.S), StringComparer.Ordinal);
        var enT4 = new HashSet<string>(t4.Filas.Select(f => t4.S(f, "Grafia")), StringComparer.Ordinal);
        Chk(p + "T4 = las grafias con EnRiesgo = 1 en T2/T3", Orden(enRiesgoT23), Orden(enT4));
        Chk(p + "T4: EnFuera / EnVentana / Slots / Tickets = lo de T2/T3", "",
            string.Join(",", t4.Filas.Where(f =>
            {
                var g = t4.S(f, "Grafia");
                var m = mixtas.Where(x => x.S == g).ToList();
                return t4.L(f, "EnFuera") != (m.Any(x => x.F == 1) ? 1 : 0) || t4.L(f, "EnVentana") != (m.Any(x => x.V == 1) ? 1 : 0)
                       || t4.L(f, "Slots") != m.Count || t4.L(f, "Tickets") != m.Sum(x => x.T);
            }).Select(f => t4.S(f, "Grafia"))));

        var f6 = t6.Filas[0];
        var c1 = t4.Filas.Where(f => t4.L(f, "C1SiempreExiste") == 0).Select(f => t4.S(f, "C1")).Distinct(StringComparer.Ordinal).Count();
        var c2 = t4.Filas.Where(f => t4.L(f, "C2SiempreExiste") == 0).Select(f => t4.S(f, "C1C2")).Distinct(StringComparer.Ordinal).Count();
        var dep = t5b.Filas.Select(f => t5b.S(f, "Padre")).Distinct(StringComparer.Ordinal).Count() + t5a.Filas.Count(f => t5a.S(f, "SeriaHoja") == "depende");
        Chk(p + "T6 = T4/T5/T1 (rutas, solo fuera, en ventana, C1, C2, hojas, tickets)",
            t4.Filas.Count + "|" + t4.Filas.Count(f => t4.L(f, "EnVentana") == 0) + "|" + t4.Filas.Count(f => t4.L(f, "EnVentana") == 1) + "|" +
            c1 + "|" + c2 + "|" + dep + "|" + (t1v("fuera", "TicketsEnGruposMixtos") + t1v("ventana", "TicketsEnGruposMixtos")),
            t6.L(f6, "RutasEnRiesgo") + "|" + t6.L(f6, "RutasEnRiesgoSoloFuera") + "|" + t6.L(f6, "RutasEnRiesgoEnVentana") + "|" +
            t6.L(f6, "C1EnRiesgo") + "|" + t6.L(f6, "C2EnRiesgo") + "|" + t6.L(f6, "HojasQueDependen") + "|" + t6.L(f6, "TicketsEnGruposMixtos"));
        Chk(p + "T6 CategoriasConGrafiaInestable entre 1 y RutasEnRiesgo (0 si no hay)", "True",
            t6.L(f6, "RutasEnRiesgo") == 0 ? t6.L(f6, "CategoriasConGrafiaInestable") == 0
                                            : t6.L(f6, "CategoriasConGrafiaInestable") >= 1 && t6.L(f6, "CategoriasConGrafiaInestable") <= t6.L(f6, "RutasEnRiesgo"));
        Chk(p + "T5a: una fila por grafia de T4", Orden(enT4), Orden(t5a.Filas.Select(f => t5a.S(f, "Grafia"))));
        Chk(p + "T5b: la hija esta en T4 y el padre no", "",
            string.Join(",", t5b.Filas.Where(f => !enT4.Contains(t5b.S(f, "HijaEnRiesgo")) || enT4.Contains(t5b.S(f, "Padre")))
                                       .Select(f => t5b.S(f, "Padre"))));

        Chk(p + "T7 veredicto OK en todos los SLOT verificados", "",
            string.Join(",", t7.Filas.Where(f => t7.S(f, "Veredicto") != "OK")
                .Select(f => t7.S(f, "Slot") + ":vista=" + t7.S(f, "FilasVista") + ",diag=" + t7.S(f, "CategoriasDiag") +
                             ",sinCandidata=" + t7.S(f, "FilasSinGrafiaCandidata") + ",mixtos=" + t7.S(f, "GruposMixtos") + ",conUna=" + t7.S(f, "GruposMixtosConUnaElegida"))));
        var slotsMixtos = mixtas.Count == 0 ? "0"
            : string.Join(",", t2.Filas.Select(f => t2.L(f, "Slot")).Concat(t3.Filas.Select(f => t3.L(f, "Slot"))).Distinct().OrderBy(x => x));
        Chk(p + "T7 verifica justo los SLOT con grupos mixtos (o el 0 si no hay)", slotsMixtos,
            string.Join(",", t7.Filas.Select(f => t7.L(f, "Slot")).OrderBy(x => x)));
        Chk(p + "T7b: una fila por grafia mixta de T2/T3, una elegida por grupo",
            mixtas.Count + "|" + (t2.Filas.Select(f => t2.L(f, "Grupo")).Distinct().Count() + t3.Filas.Select(f => t3.L(f, "Grupo")).Distinct().Count()),
            t7b.Filas.Count + "|" + t7b.Filas.Sum(f => t7b.L(f, "ElegidaHoy")));
    }

    static string Orden(IEnumerable<string> xs) { return string.Join(",", xs.OrderBy(x => x, StringComparer.Ordinal)); }

    // --------------------------------------------------- intercalacion: oraculo

    // Grupos mixtos leidos de la vista base REAL con la intercalacion de su
    // propia columna (#o.V la hereda por SELECT INTO): no usa DATABASE_DEFAULT,
    // asi que si el diagnostico agrupara con otra intercalacion, no coincide.
    static void Oraculo(Escenario e, SqlConnection dbo, Corrida r)
    {
        var filas = Filas(dbo,
            "IF OBJECT_ID(N'tempdb..#o') IS NOT NULL DROP TABLE #o;\n" +
            "SELECT DISTINCT Slot = CONVERT(INT, b.Slot), V = b.CategoriaV2, B = CONVERT(VARBINARY(1000), b.CategoriaV2) INTO #o\n" +
            "FROM dbo.vw_TicketsSlotsBase AS b WHERE b.CategoriaV2 <> N'';\n" +
            "SELECT o.Slot, o.B FROM #o AS o WHERE EXISTS (SELECT 1 FROM #o AS o2 WHERE o2.Slot = o.Slot AND o2.V = o.V AND o2.B <> o.B);\n" +
            "DROP TABLE #o;");
        var oraculo = filas.Select(f => Txt(f[0]) + "|" + Encoding.Unicode.GetString((byte[])f[1]));
        var t2 = r.Sec("T2"); var t3 = r.Sec("T3");
        var diag = t2.Filas.Select(f => t2.S(f, "Slot") + "|" + t2.S(f, "Grafia")).Concat(t3.Filas.Select(f => t3.S(f, "Slot") + "|" + t3.S(f, "Grafia")));
        Chk(e.Nombre + " 6. grupos mixtos (Slot|grafia) = oraculo sobre dbo.vw_TicketsSlotsBase", Orden(oraculo), Orden(diag));
    }

    // ------------------------------------------- intercalacion: lo que vio C# hoy

    const string SLOT_ANTES = "SELECT Slot, [Categoria V2] FROM dbo.vw_TBSlotCAT GROUP BY Slot, [Categoria V2]";
    const string SLOT_VENTANA = "SELECT Slot, [Categoria V2] FROM dbo.vw_TBSlotCAT WHERE Slot >= 0 AND Slot <= @slotMax GROUP BY Slot, [Categoria V2]";
    // Texto de ExperienciaQueries.LeerUniversoFueraDeVentana (U1).
    const string U1 =
        "SELECT DISTINCT r.Slot, Llave = dbo.fn_NormalizaCategoria(r.Categoria) " +
        "FROM (SELECT DISTINCT t.Slot, Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE DATABASE_DEFAULT " +
        "      FROM dbo.vw_Tickets AS t " +
        "      WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL " +
        "        AND NOT (t.Slot >= 0 AND t.Slot <= @slotMax)) AS r";
    const string MES = "SELECT Mes, [Categoria V2] FROM dbo.vw_TBMesCAT WHERE Anio = @anio GROUP BY Mes, [Categoria V2]";
    const string INI =
        "SELECT v.Codigo, Ruta = dbo.fn_NormalizaCategoria(v.Categoria), v.C1, v.C1C2 " +
        "FROM dbo.vw_ProblemCategoria AS v INNER JOIN dbo.Problem AS p ON p.Codigo = v.Codigo WHERE v.VigenteEnOrigen = 1";

    static IEnumerable<string> Llaves(List<object[]> filas)
    {
        return filas.Select(f => Txt(f[1])).Where(k => !string.IsNullOrEmpty(k));
    }

    static void Universos(Escenario e, SqlConnection dbo, Corrida r)
    {
        var t0a = r.Sec("T0a");
        var anio = Convert.ToInt32(t0a.L(t0a.Filas[0], "Anio"));
        var slotMax = Convert.ToInt32(t0a.L(t0a.Filas[0], "SlotMax"));

        var slotAntes = Filas(dbo, SLOT_ANTES);
        var slotVentana = Filas(dbo, SLOT_VENTANA, "@slotMax", slotMax);
        var u1 = Filas(dbo, U1, "@slotMax", slotMax);
        var mes = Filas(dbo, MES, "@anio", anio);
        var ini = Filas(dbo, INI).Where(f => !string.IsNullOrEmpty(Txt(f[0]))).ToList();

        var iniRutas = ini.Select(f => Txt(f[1])).Where(k => !string.IsNullOrEmpty(k)).ToList();
        var iniC1 = ini.Select(f => !string.IsNullOrEmpty(Txt(f[2])) ? Txt(f[2]) : C1De(Txt(f[1]))).Where(k => !string.IsNullOrEmpty(k)).ToList();
        var iniC2 = ini.Select(f => !string.IsNullOrEmpty(Txt(f[3])) ? Txt(f[3]) : C1C2De(Txt(f[1]))).Where(k => !string.IsNullOrEmpty(k)).ToList();

        // Grafias posibles: todas las exactas de las vistas base (SLOT de todo el
        // historial y MES del anio).
        var posibles = new HashSet<string>(StringComparer.Ordinal);
        foreach (var f in Filas(dbo,
            "SELECT DISTINCT B = CONVERT(VARBINARY(1000), b.CategoriaV2) FROM dbo.vw_TicketsSlotsBase AS b WHERE b.CategoriaV2 <> N'' " +
            "UNION SELECT CONVERT(VARBINARY(1000), m.CategoriaV2) FROM dbo.vw_TicketsMesBase AS m WHERE m.Anio = @anio AND m.CategoriaV2 <> N''", "@anio", anio))
            posibles.Add(Encoding.Unicode.GetString((byte[])f[0]));
        foreach (var k in iniRutas) posibles.Add(k);

        var t4 = r.Sec("T4"); var t5a = r.Sec("T5a"); var t5b = r.Sec("T5b");
        var riesgo = new HashSet<string>(t4.Filas.Select(f => t4.S(f, "Grafia")), StringComparer.Ordinal);
        var c1Riesgo = new HashSet<string>(t4.Filas.Where(f => t4.L(f, "C1SiempreExiste") == 0).Select(f => t4.S(f, "C1")), StringComparer.Ordinal);
        var c2Riesgo = new HashSet<string>(t4.Filas.Where(f => t4.L(f, "C2SiempreExiste") == 0).Select(f => t4.S(f, "C1C2")), StringComparer.Ordinal);
        var posC1 = new HashSet<string>(posibles.Select(C1DeTsql).Concat(iniC1).Where(k => k.Length > 0), StringComparer.Ordinal);
        var posC2 = new HashSet<string>(posibles.Select(C1C2De).Concat(iniC2).Where(k => !string.IsNullOrEmpty(k)), StringComparer.Ordinal);
        var todasHijas = ConHijos(posibles);
        var padresT5b = new HashSet<string>(t5b.Filas.Select(f => t5b.S(f, "Padre")), StringComparer.Ordinal);

        var lecturas = new[] {
            new { N = "antes (SLOT completo)", Slot = Llaves(slotAntes).ToList() },
            new { N = "A + U1 (ventana + fuera)", Slot = Llaves(slotVentana).Concat(Llaves(u1)).ToList() } };
        foreach (var l in lecturas)
        {
            var p = e.Nombre + " 6. lectura " + l.N + ": ";
            var rutas = new HashSet<string>(l.Slot.Concat(Llaves(mes)).Concat(iniRutas), StringComparer.Ordinal);
            var c1 = new HashSet<string>(l.Slot.Concat(Llaves(mes)).Select(C1DeTsql).Concat(iniC1).Where(k => k.Length > 0), StringComparer.Ordinal);
            var c2 = new HashSet<string>(l.Slot.Concat(Llaves(mes)).Select(C1C2De).Concat(iniC2).Where(k => !string.IsNullOrEmpty(k)), StringComparer.Ordinal);

            Chk(p + "toda ruta que falto hoy esta en T4", "", Orden(posibles.Where(g => !rutas.Contains(g) && !riesgo.Contains(g))));
            Chk(p + "toda ruta que T4 no marca salio hoy", "", Orden(posibles.Where(g => !riesgo.Contains(g) && !rutas.Contains(g))));
            Chk(p + "las rutas que salieron son posibles (no hay grafia que el diagnostico no conozca)", "", Orden(rutas.Where(g => !posibles.Contains(g))));
            Chk(p + "todo C1 que falto hoy esta en T4 con C1SiempreExiste = 0", "", Orden(posC1.Where(k => !c1.Contains(k) && !c1Riesgo.Contains(k))));
            Chk(p + "todo C1 con C1SiempreExiste = 1 salio hoy", "",
                Orden(t4.Filas.Where(f => t4.L(f, "C1SiempreExiste") == 1 && !c1.Contains(t4.S(f, "C1"))).Select(f => t4.S(f, "C1"))));
            Chk(p + "todo C1&C2 que falto hoy esta en T4 con C2SiempreExiste = 0", "", Orden(posC2.Where(k => !c2.Contains(k) && !c2Riesgo.Contains(k))));
            Chk(p + "todo C1&C2 con C2SiempreExiste = 1 salio hoy", "",
                Orden(t4.Filas.Where(f => t4.L(f, "C2SiempreExiste") == 1 && !c2.Contains(t4.S(f, "C1C2"))).Select(f => t4.S(f, "C1C2"))));

            // es_hoja: un padre que siempre existe y que T5b NO lista debe tener el
            // mismo es_hoja que con todas las rutas posibles.
            var hijasHoy = ConHijos(rutas);
            Chk(p + "es_hoja de las rutas aseguradas que T5b no lista = el de todas las rutas posibles", "",
                Orden(rutas.Where(g => !riesgo.Contains(g) && !padresT5b.Contains(g) && hijasHoy.Contains(g) != todasHijas.Contains(g))));
            Chk(p + "T5a: 'nunca' / 'siempre' se cumplen para las grafias en riesgo que salieron", "",
                Orden(t5a.Filas.Where(f =>
                {
                    var g = t5a.S(f, "Grafia");
                    if (!rutas.Contains(g)) return false;
                    var s = t5a.S(f, "SeriaHoja");
                    return (s == "nunca" && !hijasHoy.Contains(g)) || (s == "siempre" && hijasHoy.Contains(g));
                }).Select(f => t5a.S(f, "Grafia"))));
            Info(e.Nombre + " lectura " + l.N + ": de " + riesgo.Count + " grafias en riesgo salieron [" +
                 Orden(riesgo.Where(rutas.Contains)) + "] y faltaron [" + Orden(riesgo.Where(g => !rutas.Contains(g))) + "]");
        }
    }

    // ---------------------------------------------------------- casos esperados

    static void Casos(Escenario e, Corrida r)
    {
        var p = e.Nombre + " ";
        var t2 = r.Sec("T2"); var t3 = r.Sec("T3"); var t4 = r.Sec("T4");
        var t5a = r.Sec("T5a"); var t5b = r.Sec("T5b"); var t6 = r.Sec("T6"); var t1 = r.Sec("T1");
        Func<Tabla, string, object[]> fila = (t, g) => t.Filas.FirstOrDefault(f => t.S(f, "Grafia") == g);
        Func<Tabla, long, string, object[]> filaSlot = (t, s, g) => t.Filas.FirstOrDefault(f => t.L(f, "Slot") == s && t.S(f, "Grafia") == g);
        Func<string, bool> enT23 = g => fila(t2, g) != null || fila(t3, g) != null;
        Func<string, bool> enT4 = g => fila(t4, g) != null;
        Func<string, string> t5 = g => { var f = fila(t5a, g); return f == null ? "(sin fila)" : t5a.S(f, "SeriaHoja"); };
        Func<string, string> nivel = g =>
        {
            var f = fila(t4, g);
            return f == null ? "(no esta en T4)" : t4.S(f, "C1") + "|" + t4.S(f, "C1SiempreExiste") + "|" + t4.S(f, "C1C2") + "|" + t4.S(f, "C2SiempreExiste");
        };
        var mesEjercitado = fila(t2, "/Mes/Salva") != null || fila(t3, "/Mes/Salva") != null || fila(t3, "/mes/salva") != null;

        if (e.Tipo == "CS")
        {
            Chk(p + "6. base _CS: mayusculas distintas no se juntan -> T2, T3 y T4 vacios", "0|0|0", t2.Filas.Count + "|" + t3.Filas.Count + "|" + t4.Filas.Count);
            Chk(p + "6. base _CS: T1 sin grupos mixtos", "0",
                t1.Filas.Sum(f => t1.L(f, "GruposConVariasGrafias")));
            return;
        }

        // ---- 2. la colision conocida: /Red/WAN y /red/wan en el SLOT 15 ----
        var a = filaSlot(t2, 15, "/Red/WAN"); var b = filaSlot(t2, 15, "/red/wan");
        Chk(p + "2. SLOT 15: /Red/WAN y /red/wan en T2, mismo grupo, 2 grafias",
            "True|True|True|2|2",
            (a != null) + "|" + (b != null) + "|" + (a != null && b != null && t2.L(a, "Grupo") == t2.L(b, "Grupo")) + "|" +
            (a == null ? "-" : t2.S(a, "GrafiasEnGrupo")) + "|" + (b == null ? "-" : t2.S(b, "GrafiasEnGrupo")));
        Chk(p + "2. /red/wan en riesgo; /Red/WAN asegurada por ser la unica de su grupo en otros SLOT", "1|0|1",
            (b == null ? "-" : t2.S(b, "EnRiesgo")) + "|" + (a == null ? "-" : t2.S(a, "EnRiesgo")) + "|" + (a == null ? "-" : t2.S(a, "SolaEnOtroSlot")));
        var w = fila(t4, "/red/wan");
        Chk(p + "2. T4 /red/wan: solo fuera, 1 SLOT, 3 tickets, C1 'red' y C2 '/red/wan' en riesgo",
            "0|1|1|3|red|0|/red/wan|0",
            w == null ? "(no esta en T4)" : t4.S(w, "EnVentana") + "|" + t4.S(w, "EnFuera") + "|" + t4.S(w, "Slots") + "|" + t4.S(w, "Tickets") + "|" + nivel("/red/wan"));
        Chk(p + "2. T5a /red/wan: si sale, siempre es hoja", "siempre", t5("/red/wan"));
        Chk(p + "2. /Red/WAN no esta en T4", "False", enT4("/Red/WAN"));

        // ---- 3. mismo SLOT contra SLOT distintos ----
        Chk(p + "3. /Caso/Mixto/Hoja (SLOT 12) y /caso/mixto/hoja (SLOT 14): no son grupo mixto ni riesgo", "False|False|False|False",
            enT23("/Caso/Mixto/Hoja") + "|" + enT23("/caso/mixto/hoja") + "|" + enT4("/Caso/Mixto/Hoja") + "|" + enT4("/caso/mixto/hoja"));
        var m1 = filaSlot(t2, 11, "/Mixto/Mismo/Hoja"); var m2 = filaSlot(t2, 11, "/MIXTO/Mismo/Hoja");
        Chk(p + "3. /Mixto/Mismo/Hoja y /MIXTO/Mismo/Hoja (SLOT 11): mismo grupo, las dos en riesgo", "True|True|1|1|True|True",
            (m1 != null && m2 != null) + "|" + (m1 != null && m2 != null && t2.L(m1, "Grupo") == t2.L(m2, "Grupo")) + "|" +
            (m1 == null ? "-" : t2.S(m1, "EnRiesgo")) + "|" + (m2 == null ? "-" : t2.S(m2, "EnRiesgo")) + "|" + enT4("/Mixto/Mismo/Hoja") + "|" + enT4("/MIXTO/Mismo/Hoja"));
        Chk(p + "3. lo que la normalizacion junta (NBSP, > 500 caracteres) no es grupo mixto", "",
            Orden(t2.Filas.Select(f => t2.S(f, "Grafia")).Concat(t3.Filas.Select(f => t3.S(f, "Grafia")))
                  .Where(g => g.StartsWith("/Red/LAN", StringComparison.Ordinal) || g.StartsWith("/Larga/", StringComparison.Ordinal))));

        // ---- correcciones ----
        Chk(p + "C. hijas mixtas del mismo padre: el padre nunca es hoja (no va en T5b)", "False|siempre|siempre",
            t5b.Filas.Any(f => t5b.S(f, "Padre") == "/Padre/Ruta") + "|" + t5("/Padre/Ruta/Hija") + "|" + t5("/Padre/Ruta/HIJA"));
        Chk(p + "C. padre con UNA hija en riesgo: en T5b", "True",
            t5b.Filas.Any(f => t5b.S(f, "Padre") == "/Hoja/Dep" && t5b.S(f, "HijaEnRiesgo") == "/Hoja/Dep/x"));
        Chk(p + "C. grupo cuyas grafias dan el mismo C1 y C1&C2: los niveles existen siempre", "Grupo|1|/Grupo/Nivel|1;Grupo|1|/Grupo/Nivel|1",
            nivel("/Grupo/Nivel/a") + ";" + nivel("/Grupo/Nivel/A"));
        Chk(p + "C. iniciativa vigente asegura /ini/caso/a; /Ini/Caso/A sigue en riesgo (C1 'Ini' por PRB2)", "1|0|False|Ini|1|/Ini/Caso|0",
            (fila(t3, "/ini/caso/a") == null ? "-" : t3.S(fila(t3, "/ini/caso/a"), "PorIniciativa")) + "|" +
            (fila(t3, "/ini/caso/a") == null ? "-" : t3.S(fila(t3, "/ini/caso/a"), "EnRiesgo")) + "|" + enT4("/ini/caso/a") + "|" + nivel("/Ini/Caso/A"));
        Chk(p + "C. iniciativa sin fila en dbo.Problem (C# no la lee) no asegura nada", "True|True|0",
            enT4("/Huerfana/Caso/A") + "|" + enT4("/huerfana/caso/a") + "|" +
            (fila(t3, "/huerfana/caso/a") == null ? "-" : t3.S(fila(t3, "/huerfana/caso/a"), "PorIniciativa")));
        if (mesEjercitado)
        {
            var ms = fila(t3, "/Mes/Salva"); var mb = fila(t3, "/MES/Salva");
            Chk(p + "C. grupo mixto en un SLOT pero cada grafia sola en su MES: aseguradas, fuera de T4", "1|1|False|False",
                (ms == null ? "-" : t3.S(ms, "SolaEnUnMes")) + "|" + (mb == null ? "-" : t3.S(mb, "SolaEnUnMes")) + "|" + enT4("/Mes/Salva") + "|" + enT4("/MES/Salva"));
        }
        else Info(p + "caso MES no sembrado (no hay SLOT 1..9 que cruce un cambio de mes dentro del anio)");

        // ---- acento: depende de la intercalacion ----
        var cafe = filaSlot(t3, 3, "/Caf\u00e9/Menu"); var cafe2 = filaSlot(t3, 3, "/Cafe/Menu");
        if (e.Tipo == "CI_AI")
            Chk(p + "6. base _AI: /Caf\u00e9/Menu y /Cafe/Menu (SLOT 3) son un grupo mixto", "True|True",
                (cafe != null && cafe2 != null) + "|" + (cafe != null && cafe2 != null && t3.L(cafe, "Grupo") == t3.L(cafe2, "Grupo")));
        else
            Chk(p + "6. base _AS: /Caf\u00e9/Menu y /Cafe/Menu NO son grupo mixto", "False|False", (cafe != null) + "|" + (cafe2 != null));

        // ---- el total esperado de la semilla ----
        var esperado = new List<string> { "/red/wan", "/Mixto/Mismo/Hoja", "/MIXTO/Mismo/Hoja", "/Padre/Ruta/Hija", "/Padre/Ruta/HIJA",
            "/Grupo/Nivel/a", "/Grupo/Nivel/A", "/Hoja/Dep/x", "/HOJA/Dep/x", "/Ini/Caso/A", "/Huerfana/Caso/A", "/huerfana/caso/a" };
        if (e.Tipo == "CI_AI") { esperado.Add("/Caf\u00e9/Menu"); esperado.Add("/Cafe/Menu"); }
        Chk(p + "T4 = exactamente las grafias en riesgo de la semilla", Orden(esperado), Orden(t4.Filas.Select(f => t4.S(f, "Grafia"))));
        var f6 = t6.Filas[0];
        Chk(p + "T6 C1EnRiesgo / C2EnRiesgo / SoloFuera / HojasQueDependen", e.Tipo == "CI_AI" ? "8|9|9|1" : "6|7|9|1",
            t6.S(f6, "C1EnRiesgo") + "|" + t6.S(f6, "C2EnRiesgo") + "|" + t6.S(f6, "RutasEnRiesgoSoloFuera") + "|" + t6.S(f6, "HojasQueDependen"));
    }

    // --------------------------------------------------------- script original

    static void CompararOriginal(string db, string original, Corrida corregido)
    {
        Console.WriteLine();
        Console.WriteLine("---- script ORIGINAL en la misma base (informativo, no cuenta como fallo) ----");
        Corrida o;
        using (var cn = Abrir(db)) o = Correr(cn, original, null);
        Info("original: errores = " + (o.Errores.Count == 0 ? "ninguno" : string.Join(" | ", o.Errores)));
        Info("original: secciones con filas = " + string.Join(",", o.Tablas.Where(t => t.Filas.Count > 0).Select(t => t.Nombre)));
        var t4o = o.Tablas.FirstOrDefault(t => t.Nombre == "T4");
        var t4c = corregido.Sec("T4");
        if (t4o != null)
        {
            var so = new HashSet<string>(t4o.Filas.Select(f => t4o.S(f, "Grafia")), StringComparer.Ordinal);
            var sc = new HashSet<string>(t4c.Filas.Select(f => t4c.S(f, "Grafia")), StringComparer.Ordinal);
            Info("original T4: solo en el original [" + Orden(so.Where(x => !sc.Contains(x))) + "]; solo en el corregido [" + Orden(sc.Where(x => !so.Contains(x))) + "]");
            Info("original T4 con C1SiempreExiste = 0: [" + Orden(t4o.Filas.Where(f => t4o.L(f, "C1SiempreExiste") == 0).Select(f => t4o.S(f, "Grafia"))) + "]");
        }
        var t5o = o.Tablas.FirstOrDefault(t => t.Nombre == "T5b");
        if (t5o != null) Info("original T5b: " + string.Join("; ", t5o.Filas.Select(f => t5o.S(f, "Padre") + " <- " + t5o.S(f, "HijaEnRiesgo"))));
        var t6o = o.Tablas.FirstOrDefault(t => t.Nombre == "T6");
        if (t6o != null) Info("original T6: " + string.Join(", ", t6o.Cols.Skip(1).Select(c => c + "=" + t6o.S(t6o.Filas[0], c))));
    }

    // --------------------------------------------------------------- impresion

    static void Imprimir(Corrida r)
    {
        foreach (var t in r.Tablas)
        {
            if (t.Nombre == "T0c" || t.Nombre == "T0d") continue;   // definiciones largas
            Console.WriteLine("  -- " + t.Nombre + " (" + t.Filas.Count + " filas)");
            Console.WriteLine("     " + string.Join(" | ", t.Cols));
            foreach (var f in t.Filas.Take(40))
                Console.WriteLine("     " + string.Join(" | ", f.Select(v => { var s = Txt(v) ?? "NULL"; return s.Length > 60 ? s.Substring(0, 57) + "..." : s; })));
            if (t.Filas.Count > 40) Console.WriteLine("     ...");
        }
    }
}
