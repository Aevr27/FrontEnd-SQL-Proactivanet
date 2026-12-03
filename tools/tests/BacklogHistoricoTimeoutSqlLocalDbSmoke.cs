// Prueba en SQL Server LocalDB del tiempo de espera de
// handlers/backlog_historico.ashx. NO forma parte del sitio y NO toca QA:
// arma una base desechable con dos procedimientos de PRUEBA que tienen la
// misma firma que los reales y tardan lo que diga dbo.EsperaPrueba.
// Comprueba:
//
//   T1) sin espera: 200, la ventana es [corte - (dias-1), corte] y los dos
//       procedimientos reciben los filtros;
//   T2) DashboardDb.Ejecutar sin timeout sigue cortando a los 30 s (error -2):
//       el resto de los handlers no cambia;
//   T3) el handler aguanta un procedimiento de 33 s (el caso medido en QA:
//       365 dias por Dia sin lider = 32 s);
//   T4) pasados los 90 s responde HTTP 500 con tipo "TiempoAgotado" y un
//       mensaje que dice que hacer, no el "error -2" generico;
//   T5) cualquier otro error de SQL sigue saliendo por DashboardHandler
//       (tipo SqlException, mensaje saneado con el numero).
//
// Tarda unos 3 minutos (T2 + T3 + T4 esperan de verdad).
//
// Compilar y correr desde la raiz del repo (el handler sin su linea 1,
// <%@ WebHandler %>, copiado a un .cs temporal):
//   csc /nologo /target:library /codepage:1252 /out:hist.dll /r:System.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll ^
//       App_Code\*.cs backlog_historico.cs
//   csc /nologo /r:hist.dll /r:System.Data.dll /r:System.Web.dll /r:System.Web.Extensions.dll ^
//       /out:BacklogHistoricoTimeoutSqlLocalDbSmoke.exe tools\tests\BacklogHistoricoTimeoutSqlLocalDbSmoke.cs
//   BacklogHistoricoTimeoutSqlLocalDbSmoke.exe
// La cadena de conexion la lee ConnectionStringProvider de
// BacklogHistoricoTimeoutSqlLocalDbSmoke.exe.config; la prueba la escribe
// sola junto al .exe si no existe y se vuelve a lanzar.
using System;
using System.Collections.Generic;
using System.Data.SqlClient;
using System.Diagnostics;
using System.IO;
using System.Text.RegularExpressions;
using System.Web;
using System.Web.Script.Serialization;

public static class BacklogHistoricoTimeoutSqlLocalDbSmoke
{
    const string BASE = "BacklogHistoricoTimeoutSmoke";
    const string MAESTRA = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;Database=master";
    static readonly string PRUEBA = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;Database=" + BASE;
    static int fallos = 0;

    static void Chk(string caso, object esperado, object obtenido)
    {
        bool ok = Equals(Convert.ToString(esperado), Convert.ToString(obtenido));
        if (!ok) fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + esperado + "  obtenido=" + obtenido));
    }

    static void Exec(string cadena, string sql)
    {
        using (var cn = new SqlConnection(cadena))
        {
            cn.Open();
            foreach (var lote in Regex.Split(sql, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
                if (lote.Trim().Length > 0) using (var c = new SqlCommand(lote, cn)) { c.CommandTimeout = 0; c.ExecuteNonQuery(); }
        }
    }

    const string ESQUEMA = @"
CREATE TABLE dbo.EsperaPrueba (Procedimiento sysname PRIMARY KEY, Espera char(8) NOT NULL, Falla bit NOT NULL DEFAULT 0);
INSERT INTO dbo.EsperaPrueba (Procedimiento, Espera) VALUES (N'Historico', '00:00:00'), (N'PorLider', '00:00:00');
GO
CREATE PROCEDURE dbo.usp_CorreoBacklog_Historico
    @FechaInicio date, @FechaFin date, @Granularidad nvarchar(20),
    @C1 nvarchar(max), @Grupos nvarchar(max), @Lideres nvarchar(max)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @e char(8), @f bit;
    SELECT @e = Espera, @f = Falla FROM dbo.EsperaPrueba WHERE Procedimiento = N'Historico';
    IF @f = 1 RAISERROR(N'falla de prueba', 16, 1);
    WAITFOR DELAY @e;
    SELECT CAST(@FechaInicio AS datetime) AS Periodo, 1 AS TicketsBacklog, @Granularidad AS Granularidad, @Lideres AS Lideres
    UNION ALL
    SELECT CAST(@FechaFin AS datetime), 2, @Granularidad, @Lideres;
END
GO
CREATE PROCEDURE dbo.usp_CorreoBacklog_HistoricoPorLider
    @FechaInicio date, @FechaFin date, @TopLideres int,
    @C1 nvarchar(max), @Grupos nvarchar(max), @Lideres nvarchar(max)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @e char(8);
    SELECT @e = Espera FROM dbo.EsperaPrueba WHERE Procedimiento = N'PorLider';
    WAITFOR DELAY @e;
    SELECT @FechaInicio AS FechaCorte, ISNULL(@Lideres, N'Todos') AS Lider, @TopLideres AS Tickets;
END";

    static void Espera(string proc, string espera, bool falla)
    {
        Exec(PRUEBA, "UPDATE dbo.EsperaPrueba SET Espera = '" + espera + "', Falla = " + (falla ? 1 : 0) +
                     " WHERE Procedimiento = N'" + proc + "'");
    }

    class Respuesta { public int Status; public Dictionary<string, object> Json; public double Segundos; }

    static Respuesta Llamar(string query)
    {
        var texto = new StringWriter();
        var ctx = new HttpContext(new HttpRequest("", "http://localhost/handlers/backlog_historico.ashx", query),
                                  new HttpResponse(texto));
        var reloj = Stopwatch.StartNew();
        new BacklogHistorico().ProcessRequest(ctx);
        reloj.Stop();
        return new Respuesta
        {
            Status = ctx.Response.StatusCode,
            Json = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(texto.ToString()),
            Segundos = reloj.Elapsed.TotalSeconds,
        };
    }

    static object Campo(Respuesta r, string serie, int fila, string columna)
    {
        var filas = (System.Collections.ArrayList)r.Json[serie];
        var f = (Dictionary<string, object>)filas[fila];
        var v = f[columna];
        // SqlRowMapper manda las fechas como texto ISO ("2025-12-04T00:00:00").
        var texto = v as string;
        return texto != null && Regex.IsMatch(texto, @"^\d{4}-\d{2}-\d{2}T") ? texto.Substring(0, 10) : v;
    }

    public static int Main()
    {
        var config = Process.GetCurrentProcess().MainModule.FileName + ".config";
        if (!File.Exists(config))
        {
            File.WriteAllText(config,
                "<?xml version=\"1.0\"?><configuration><connectionStrings><add name=\"TicketsProactivanet\" connectionString=\"" +
                PRUEBA + "\" /></connectionStrings></configuration>");
            var p = Process.Start(new ProcessStartInfo(Process.GetCurrentProcess().MainModule.FileName) { UseShellExecute = false });
            p.WaitForExit();
            return p.ExitCode;
        }

        Exec(MAESTRA, "IF DB_ID('" + BASE + "') IS NOT NULL BEGIN ALTER DATABASE [" + BASE +
                      "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + BASE + "]; END; CREATE DATABASE [" + BASE + "];");
        try
        {
            Exec(PRUEBA, ESQUEMA);

            var r = Llamar("fecha_corte=2026-12-03&dias=365&granularidad=Mes&lideres=Laura%20Cardenas");
            Chk("T1 status", 200, r.Status);
            Chk("T1 inicio = corte - 364", "2025-12-04", Campo(r, "total", 0, "Periodo"));
            Chk("T1 fin = corte", "2026-12-03", Campo(r, "total", 1, "Periodo"));
            Chk("T1 granularidad llega", "Mes", Campo(r, "total", 0, "Granularidad"));
            Chk("T1 lideres a Historico", "Laura Cardenas", Campo(r, "total", 0, "Lideres"));
            Chk("T1 lideres a PorLider", "Laura Cardenas", Campo(r, "porLider", 0, "Lider"));
            Chk("T1 TopLideres", 50, Campo(r, "porLider", 0, "Tickets"));

            Espera("Historico", "00:00:33", false);
            var reloj = Stopwatch.StartNew();
            int numero = 0;
            try
            {
                DashboardDb.Ejecutar("dbo.usp_CorreoBacklog_Historico", new Dictionary<string, object>
                {
                    { "FechaInicio", "2025-12-04" }, { "FechaFin", "2026-12-03" }, { "Granularidad", "Dia" },
                    { "C1", null }, { "Grupos", null }, { "Lideres", null },
                });
            }
            catch (SqlException ex) { numero = ex.Number; }
            Chk("T2 default sigue en 30 s (error -2)", -2, numero);
            Chk("T2 corto cerca de 30 s", true, reloj.Elapsed.TotalSeconds > 29 && reloj.Elapsed.TotalSeconds < 33);

            r = Llamar("fecha_corte=2026-12-03&dias=365&granularidad=Dia");
            Chk("T3 33 s: status", 200, r.Status);
            Chk("T3 33 s: trae total", "2025-12-04", Campo(r, "total", 0, "Periodo"));
            Console.WriteLine("      T3 tardo " + r.Segundos.ToString("0.0") + " s");

            Espera("Historico", "00:01:35", false);
            r = Llamar("fecha_corte=2026-12-03&dias=365&granularidad=Dia");
            Chk("T4 >90 s: status", 500, r.Status);
            Chk("T4 tipo", "TiempoAgotado", r.Json["tipo"]);
            Chk("T4 mensaje dice que hacer", true, Convert.ToString(r.Json["error"]).Contains("Semana o Mes"));
            Chk("T4 corto cerca de 90 s", true, r.Segundos > 89 && r.Segundos < 95);
            Console.WriteLine("      T4 tardo " + r.Segundos.ToString("0.0") + " s");

            Espera("Historico", "00:00:00", true);
            r = Llamar("fecha_corte=2026-12-03&dias=30&granularidad=Dia");
            Chk("T5 otro error: status", 500, r.Status);
            Chk("T5 otro error: tipo", "SqlException", r.Json["tipo"]);
            Chk("T5 otro error: numero 50000", true, Convert.ToString(r.Json["error"]).Contains("50000"));
        }
        finally
        {
            SqlConnection.ClearAllPools();
            Exec(MAESTRA, "ALTER DATABASE [" + BASE + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + BASE + "];");
        }

        Console.WriteLine(fallos == 0 ? "TODO OK" : fallos + " FALLO(S)");
        return fallos == 0 ? 0 : 1;
    }
}
