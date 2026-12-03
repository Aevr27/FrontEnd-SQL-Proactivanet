// tools/tests/ExperienciaCacheSmoke.cs - ExperienciaCache (App_Code): acierto,
// llave por sello (y por generacion del resumen), una sola ejecucion con peticiones simultaneas, fallas que
// no se guardan, ?diag=1 y vida 0. C10-C11 leen el sello en LocalDB, en una
// base DESECHABLE que se crea y se borra; nunca QA.
//
// Compilar y correr desde la raiz del repo (PowerShell):
//   $csc = "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
//   & $csc /nologo /codepage:65001 /out:<scratch>\ExpCache.exe /r:System.dll /r:System.Core.dll `
//       /r:System.Data.dll /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll `
//       App_Code\*.cs tools\tests\ExperienciaCacheSmoke.cs
//   <scratch>\ExpCache.exe        # PASS/FALLA por caso, sale 0 si todo paso
using System;
using System.Collections.Generic;
using System.Data.SqlClient;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

public static class ExperienciaCacheSmoke
{
    static int fallos;

    static void Chk(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado);
        var o = Convert.ToString(obtenido);
        bool ok = e == o;
        if (!ok) fallos++;
        Console.WriteLine((ok ? "PASS   " : "FALLA  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    static ExperienciaCache.Sello S(string hoy, string corte, long n)
    {
        return new ExperienciaCache.Sello
        {
            HoySql = DateTime.Parse(hoy),
            Corte = corte == null ? (DateTime?)null : DateTime.Parse(corte),
            Tickets = n,
        };
    }

    static ExperienciaCache.Sello G(ExperienciaCache.Sello s, long versiones, int? generacion)
    {
        s.Versiones = versiones;
        s.Generacion = generacion;
        return s;
    }

    static ExperienciaCache.Sello R(ExperienciaCache.Sello s, string razon) { s.Razon = razon; return s; }

    public static int Main()
    {
        ExperienciaCache.MinutosForzados = 10;
        ExperienciaCache.Limpiar();
        int llamadas = 0;
        Func<List<int>> calc = () => { Interlocked.Increment(ref llamadas); return new List<int> { 1, 2, 3 }; };
        string estado;

        // C1 acierto: la segunda no calcula y devuelve la misma instancia.
        var a = ExperienciaCache.Obtener("t|c1", false, calc, out estado);
        var e1 = estado;
        var b = ExperienciaCache.Obtener("t|c1", false, calc, out estado);
        Chk("C1 miss y luego hit, una sola ejecucion", "miss|hit|1|True", e1 + "|" + estado + "|" + llamadas + "|" + ReferenceEquals(a, b));

        // C2-C4 la llave cambia con cada parte del sello.
        var base0 = S("2026-12-03", "2026-12-03 06:10:00", 404285);
        var llaves = new[] {
            base0.Llave(),
            S("2026-12-03", "2026-12-03 07:10:00", 404285).Llave(),   // ETL nuevo
            S("2026-12-03", "2026-12-03 06:10:00", 404280).Llave(),   // borrado
            S("2026-12-04", "2026-12-03 06:10:00", 404285).Llave(),   // medianoche (dia de SQL Server)
            S("2026-12-03", null, 0).Llave(),
            G(S("2026-12-03", "2026-12-03 06:10:00", 404285), 1364172, 7).Llave(),   // resumen: generacion 7
            G(S("2026-12-03", "2026-12-03 06:10:00", 404285), 1364172, 8).Llave(),   // generacion nueva publicada
            G(S("2026-12-03", "2026-12-03 06:10:00", 404285), 1364173, 8).Llave(),   // VersionFila
            G(S("2026-12-03", "2026-12-03 06:10:00", 404285), 1364172, null).Llave() };  // resumen no utilizable: vivo
        Chk("C2-C4 ETL, borrado, medianoche, generacion y VersionFila dan llaves distintas", llaves.Length, llaves.Distinct().Count());
        Chk("C4b sin generacion apuntada la razon no entra en la llave", true, S("2026-12-03", null, 0).Llave() == R(S("2026-12-03", null, 0), "error2812").Llave());
        // Mismo sello ligero antes y despues de que la firma SHA2 invalide la
        // generacion 8: lo calculado en vivo antes del UPDATE no debe servirse.
        Func<string, int, string> vivo = (razon, puntero) =>
        {
            var s = R(G(S("2026-12-03", "2026-12-03 06:10:00", 404285), 1364172, null), razon);
            s.Puntero = puntero;
            return s.Llave();
        };
        Chk("C4c en vivo, la razon y la generacion apuntada cambian la llave", 3,
            new[] { vivo("sello", 8), vivo("invalidada", 8), vivo("invalidada", 9) }.Distinct().Count());
        Chk("C2 el sello lleva la hora del corte con fraccion", true,
            S("2026-12-03", "2026-12-03 06:10:00.5", 1).Llave() != S("2026-12-03", "2026-12-03 06:10:00", 1).Llave());
        llamadas = 0;
        foreach (var ll in llaves) ExperienciaCache.Obtener("ti|2026|" + ll, false, calc, out estado);
        Chk("C2-C4 cada llave nueva vuelve a calcular", llaves.Length, llamadas);

        // C5 falla: no se guarda y la siguiente vuelve a calcular.
        int intentos = 0;
        Func<List<int>> fallaUnaVez = () =>
        {
            if (Interlocked.Increment(ref intentos) == 1) throw new InvalidOperationException("SQL fallo");
            return new List<int> { 7 };
        };
        string ex1 = "";
        try { ExperienciaCache.Obtener("t|c5", false, fallaUnaVez, out estado); } catch (InvalidOperationException ex) { ex1 = ex.Message; }
        var r5 = ExperienciaCache.Obtener("t|c5", false, fallaUnaVez, out estado);
        var e5 = estado;
        ExperienciaCache.Obtener("t|c5", false, fallaUnaVez, out estado);
        Chk("C5 la falla sale tal cual, no se guarda, y el reintento si", "SQL fallo|miss|7|hit|2", ex1 + "|" + e5 + "|" + r5[0] + "|" + estado + "|" + intentos);

        // C6 simultaneas con la misma llave: una sola ejecucion, todas el mismo valor.
        int lentas = 0;
        var barrera = new ManualResetEventSlim(false);
        Func<List<int>> lenta = () => { Interlocked.Increment(ref lentas); Thread.Sleep(400); return new List<int> { 42 }; };
        var tareas = Enumerable.Range(0, 12).Select(i => Task.Run(() =>
        {
            barrera.Wait();
            string est;
            var v = ExperienciaCache.Obtener("t|c6", false, lenta, out est);
            return Tuple.Create(v, est);
        })).ToArray();
        barrera.Set();
        Task.WaitAll(tareas);
        var estados = tareas.Select(t => t.Result.Item2).ToList();
        Chk("C6 12 simultaneas: 1 ejecucion, 1 miss, el resto wait/hit, misma instancia", "1|1|True|True",
            lentas + "|" + estados.Count(s => s == "miss") + "|" + estados.All(s => s == "miss" || s == "wait" || s == "hit") + "|" +
            tareas.All(t => ReferenceEquals(t.Result.Item1, tareas[0].Result.Item1)));

        // C7 simultaneas y la primera falla: todas ven la falla; despues se recalcula.
        int c7 = 0;
        var barrera7 = new ManualResetEventSlim(false);
        Func<List<int>> lentaFalla = () => { Interlocked.Increment(ref c7); Thread.Sleep(300); throw new TimeoutException("timeout"); };
        var t7 = Enumerable.Range(0, 6).Select(i => Task.Run(() =>
        {
            barrera7.Wait();
            string est;
            try { ExperienciaCache.Obtener("t|c7", false, lentaFalla, out est); return "ok"; }
            catch (TimeoutException) { return "falla"; }
        })).ToArray();
        barrera7.Set();
        Task.WaitAll(t7);
        var r7 = ExperienciaCache.Obtener("t|c7", false, calc, out estado);
        Chk("C7 la falla compartida no se guarda: luego se calcula de nuevo", "6|1|miss",
            t7.Count(t => t.Result == "falla") + "|" + c7 + "|" + estado);

        // C8 ?diag=1: no lee ni escribe la cache.
        llamadas = 0;
        ExperienciaCache.Obtener("t|c1", true, calc, out estado);
        var e8 = estado;
        ExperienciaCache.Obtener("t|c8", true, calc, out estado);
        ExperienciaCache.Obtener("t|c8", false, calc, out estado);
        Chk("C8 bypass calcula siempre y no deja entrada", "bypass|miss|3", e8 + "|" + estado + "|" + llamadas);

        // C9 vida 0 = apagada.
        ExperienciaCache.MinutosForzados = 0;
        llamadas = 0;
        ExperienciaCache.Obtener("t|c9", false, calc, out estado);
        ExperienciaCache.Obtener("t|c9", false, calc, out estado);
        Chk("C9 Experiencia.CacheMinutos = 0: off, calcula siempre", "off|2", estado + "|" + llamadas);
        ExperienciaCache.MinutosForzados = 10;

        // Sin HttpContext (Anunciar) no truena.
        Chk("C9b sin HttpContext la sobrecarga que anuncia no truena", 3, ExperienciaCache.Obtener("t|c9b", false, calc).Count);

        Sello();
        Console.WriteLine(fallos == 0 ? "\nTODO OK" : "\n" + fallos + " FALLO(S)");
        return fallos == 0 ? 0 : 1;
    }

    // C10-C11: LeerSello en SQL Server (LocalDB).
    static void Sello()
    {
        const string inst = @"(localdb)\MSSQLLocalDB";
        var db = "ExpCache_" + Guid.NewGuid().ToString("N").Substring(0, 8);
        Func<string, SqlConnection> abrir = d =>
        {
            var c = new SqlConnection("Server=" + inst + ";Integrated Security=true;Database=" + d + ";Pooling=false;");
            c.Open();
            return c;
        };
        Action<SqlConnection, string> exec = (c, sql) => { using (var cmd = new SqlCommand(sql, c)) cmd.ExecuteNonQuery(); };
        try
        {
            using (var m = abrir("master")) exec(m, "CREATE DATABASE [" + db + "]");
            using (var cn = abrir(db))
            {
                exec(cn, "CREATE TABLE dbo.Tickets (CodigoTicket NVARCHAR(30) PRIMARY KEY, FechaUltimaCargaDW DATETIME2(0) NULL)");
                var vacio = ExperienciaCache.LeerSello(cn);
                exec(cn, "INSERT dbo.Tickets VALUES (N'A', '2026-12-03T06:10:00'), (N'B', '2026-12-03T06:10:00')");
                var s1 = ExperienciaCache.LeerSello(cn);
                exec(cn, "INSERT dbo.Tickets VALUES (N'C', '2026-12-03T07:10:00')");
                var s2 = ExperienciaCache.LeerSello(cn);
                exec(cn, "DELETE dbo.Tickets WHERE CodigoTicket = N'C'; DELETE dbo.Tickets WHERE CodigoTicket = N'B'");
                var s3 = ExperienciaCache.LeerSello(cn);
                var hoySql = Convert.ToDateTime(new SqlCommand("SELECT CAST(DATEADD(HOUR, -6, SYSUTCDATETIME()) AS DATE)", cn).ExecuteScalar());
                Chk("C10 sello: dia de SQL UTC-06, corte y conteo", hoySql.ToString("yyyy-MM-dd") + "|2026-12-03 06:10:00|2",
                    s1.HoySql.ToString("yyyy-MM-dd") + "|" + s1.Corte.Value.ToString("yyyy-MM-dd HH:mm:ss") + "|" + s1.Tickets);
                Chk("C10 tabla vacia: corte NULL, 0 tickets", "-|0", (vacio.Corte.HasValue ? "x" : "-") + "|" + vacio.Tickets);
                Chk("C11 carga nueva y borrado cambian la llave", "True|True", (s1.Llave() != s2.Llave()) + "|" + (s1.Llave() != s3.Llave()));
            }
        }
        catch (SqlException ex) { fallos++; Console.WriteLine("FALLA  C10-C11 LocalDB: " + ex.Message); }
        finally
        {
            SqlConnection.ClearAllPools();
            try
            {
                using (var m = abrir("master"))
                    exec(m, "IF DB_ID(N'" + db + "') IS NOT NULL BEGIN ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "]; END");
            }
            catch (SqlException) { }
        }
    }
}
