// tools/tests/BacklogReasignacionesSqlLocalDbSmoke.cs - KPI y tabla de
// reasignaciones del Backlog (handlers/backlog_reasignaciones.ashx), de punta a
// punta contra una base TEMPORAL de LocalDB. NO forma parte del sitio.
//
// El procedimiento es el cuerpo leido en QA el 2026-12-22 (sin comentarios).
// Las vistas SI son de mentira: tablas con las columnas que se leen.
//
// Compilar y correr desde la raiz (Git Bash; <s> = carpeta temporal):
//   tail -n +2 handlers/backlog_reasignaciones.ashx > <s>/h.cs
//   csc /nologo /langversion:5 /out:<s>\Br.exe /r:System.dll /r:System.Core.dll /r:System.Data.dll
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll
//       App_Code\*.cs <s>\h.cs tools\tests\BacklogReasignacionesSqlLocalDbSmoke.cs
//   Br.exe.config junto al exe, con la cadena TicketsProactivanet hacia
//     Server=(localdb)\MSSQLLocalDB;Initial Catalog=BacklogReasignacionesSmoke;Integrated Security=true
//   Br.exe        # PASS/FAIL por caso, sale 0 si todo paso
using System;
using System.Collections.Generic;
using System.Configuration;
using System.Data.SqlClient;
using System.IO;
using System.Reflection;
using System.Web;
using System.Web.Script.Serialization;

public static class BacklogReasignacionesSqlLocalDbSmoke
{
    static int fallos;

    static void Chk(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado); var o = Convert.ToString(obtenido);
        if (e != o) fallos++;
        Console.WriteLine((e == o ? "PASS  " : "FAIL  ") + caso + (e == o ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    const string Tablas = @"
CREATE TABLE dbo.vw_Backlog (CodigoTicket NVARCHAR(100), Prioridad NVARCHAR(100), Grupo NVARCHAR(255), Lider NVARCHAR(150),
  Categoria NVARCHAR(500), DiasBacklog INT, EstadoSLA VARCHAR(21));
CREATE TABLE dbo.vw_TicketReasignaciones (CodigoTicket NVARCHAR(100), CambiosGrupo INT, Regresos INT, HistoriaCompleta BIT);
INSERT dbo.vw_Backlog VALUES
 (N'INC 1', N'Baja',  N'Campo', N'Ana',  N'/Redes/WiFi', 106, 'Fuera SLA'),
 (N'INC 2', N'Alta',  N'Mesa',  N'Luis', N'/Punto de Venta/Caja', 63, 'Dentro SLA'),
 (N'INC 3', N'Media', N'Campo', N'Ana',  N'/Redes', 5, 'Dentro SLA(Subestado)'),
 (N'INC 4', N'Baja',  N'Otro',  NULL,    NULL, 9, 'Tramite de compra'),
 (N'INC 5', N'Baja',  N'Mesa',  N'Luis', N'/Redes/LAN', 1, 'Fuera SLA'),
 (N'INC 6', N'Baja',  N'Mesa',  N'Luis', N'/Redes/LAN', 1, 'Fuera SLA'),
 (N'INC 7', N'Baja',  N'Mesa',  N'Luis', N'/Redes/LAN', 1, 'Fuera SLA');
-- 5 sin cambios, 6 con historia parcial y 7 sin historia: ninguno cuenta.
INSERT dbo.vw_TicketReasignaciones VALUES (N'INC 1', 8, 4, 1), (N'INC 2', 1, 0, 1), (N'INC 3', 3, 1, 1), (N'INC 4', 2, 0, 1),
 (N'INC 5', 0, 0, 1), (N'INC 6', 9, 9, 0);";

    const string Sp = @"CREATE PROCEDURE dbo.usp_TicketEscalamiento_Backlog
  @MinimoCambios INT = 1, @SoloAlertas BIT = 1, @Grupo NVARCHAR(255) = NULL, @Lider NVARCHAR(255) = NULL AS
BEGIN
 SET NOCOUNT ON;
 SELECT b.CodigoTicket, b.Prioridad, b.Grupo AS GrupoActual, b.DiasBacklog, b.EstadoSLA, r.CambiosGrupo, r.Regresos, r.HistoriaCompleta,
  TieneHistorial = CASE WHEN r.CodigoTicket IS NULL THEN 0 ELSE 1 END
 INTO #BacklogEscalamientos
 FROM dbo.vw_Backlog AS b LEFT JOIN dbo.vw_TicketReasignaciones AS r ON r.CodigoTicket = b.CodigoTicket
 WHERE (@Grupo IS NULL OR b.Grupo = @Grupo) AND (@Lider IS NULL OR b.Lider = @Lider);
 SELECT COUNT(*) AS TotalAbiertos, SUM(CASE WHEN TieneHistorial = 1 THEN 1 ELSE 0 END) AS ConHistorial,
  SUM(CASE WHEN TieneHistorial = 0 THEN 1 ELSE 0 END) AS SinHistorial, SUM(CASE WHEN HistoriaCompleta = 1 THEN 1 ELSE 0 END) AS HistoriaCompleta,
  SUM(CASE WHEN HistoriaCompleta = 0 THEN 1 ELSE 0 END) AS HistoriaParcial,
  SUM(CASE WHEN HistoriaCompleta = 1 AND CambiosGrupo >= @MinimoCambios THEN 1 ELSE 0 END) AS AbiertosMultiplesCambios,
  SUM(CASE WHEN HistoriaCompleta = 1 AND Regresos >= 1 THEN 1 ELSE 0 END) AS AbiertosConPingPong
 FROM #BacklogEscalamientos;
 SELECT CodigoTicket, Prioridad, EstadoSLA, GrupoActual, DiasBacklog, CambiosGrupo, Regresos FROM #BacklogEscalamientos
 WHERE TieneHistorial = 1 AND HistoriaCompleta = 1 AND (@SoloAlertas = 0 OR CambiosGrupo >= @MinimoCambios OR Regresos >= 1)
 ORDER BY CambiosGrupo DESC, Regresos DESC, DiasBacklog DESC;
 SELECT RangoCambios = CASE WHEN CambiosGrupo = 0 THEN N'0 cambios' WHEN CambiosGrupo = 1 THEN N'1 cambio' WHEN CambiosGrupo = 2 THEN N'2 cambios' ELSE N'3 o mas cambios' END,
  COUNT(*) AS Tickets FROM #BacklogEscalamientos WHERE HistoriaCompleta = 1
 GROUP BY CASE WHEN CambiosGrupo = 0 THEN N'0 cambios' WHEN CambiosGrupo = 1 THEN N'1 cambio' WHEN CambiosGrupo = 2 THEN N'2 cambios' ELSE N'3 o mas cambios' END
 ORDER BY RangoCambios;
 DROP TABLE #BacklogEscalamientos;
END";

    static Dictionary<string, object> Pedir(string query, out int estado, string metodo = "GET")
    {
        var sw = new StringWriter();
        var ctx = new HttpContext(new HttpRequest("", "http://localhost/x.ashx", query), new HttpResponse(sw));
        typeof(HttpRequest).GetField("_httpMethod", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(ctx.Request, metodo);
        ((IHttpHandler)new BacklogReasignaciones()).ProcessRequest(ctx);
        estado = ctx.Response.StatusCode;
        return (Dictionary<string, object>)new JavaScriptSerializer().DeserializeObject(sw.ToString());
    }

    // "cambios|retorno|codigos en orden|avisos"
    static string Ver(string query)
    {
        int estado;
        var d = Pedir(query.Replace(" ", "%20"), out estado);
        if (estado != 200) return estado + " " + d["error"];
        var kpi = (Dictionary<string, object>)d["kpi"];
        var codigos = Array.ConvertAll((object[])d["tickets"], t => ((Dictionary<string, object>)t)["CodigoTicket"].ToString().Substring(4));
        return kpi["AbiertosMultiplesCambios"] + "|" + kpi["AbiertosConPingPong"] + "|" + string.Join(",", codigos) + "|" + ((object[])d["avisos"]).Length;
    }

    static void Sql(string cadena, params string[] lotes)
    {
        using (var cn = new SqlConnection(cadena))
        {
            cn.Open();
            foreach (var l in lotes) new SqlCommand(l, cn).ExecuteNonQuery();
        }
    }

    static void Casos(string cadena)
    {
        Chk("sin filtros: resumen y orden del procedimiento", "4|2|1,3,4,2|0", Ver(""));
        Chk("un servicio", "2|2|1,3|0", Ver("c1=Redes"));
        Chk("varios servicios, con Sin categoria", "2|0|4,2|0", Ver("c1=punto de venta,Sin categoria"));
        Chk("varios grupos", "3|2|1,3,2|0", Ver("grupos=Campo,Mesa"));
        Chk("varios lideres, con Sin Torre", "3|2|1,3,4|0", Ver("lideres=Ana,Sin Torre"));
        Chk("combinados", "1|0|2|0", Ver("grupos=Mesa,Campo&lideres=Luis"));
        Chk("sin coincidencias", "0|0||0", Ver("grupos=Nada"));

        int estado;
        var d = Pedir("", out estado);
        var t = (Dictionary<string, object>)((object[])d["tickets"])[2];
        Chk("lider vacio = Sin Torre", "Sin Torre", t["Lider"]);
        Chk("sin mapeo de GUID: null, no error", true, t.ContainsKey("IdProactivanet") && t["IdProactivanet"] == null);
        Chk("columnas del contrato", 9, t.Count);
        Pedir("", out estado, "POST");
        Chk("POST: 405", 405, estado);

        Sql(cadena, Sp.Replace("CREATE PROCEDURE", "ALTER PROCEDURE").Replace("AND Regresos >= 1 THEN", "AND Regresos >= 2 THEN"));
        Chk("si el SP cambia su regla, avisa", "4|2|1,3,4,2|1", Ver(""));

        Sql(cadena, "EXEC sp_rename 'dbo.vw_Backlog', 'vw_BacklogX'; EXEC('ALTER PROCEDURE dbo.usp_TicketEscalamiento_Backlog @MinimoCambios INT, @SoloAlertas BIT AS " +
            "SELECT AbiertosMultiplesCambios = 0, AbiertosConPingPong = 0; SELECT CodigoTicket = 1 WHERE 1 = 0;')");
        Chk("vista ilegible: el error la nombra", true, Ver("").Contains("dbo.vw_Backlog (error 208)"));
        Sql(cadena, "DROP PROCEDURE dbo.usp_TicketEscalamiento_Backlog");
        Chk("sin el procedimiento: 500 que lo nombra", true, Ver("").StartsWith("500 ") && Ver("").Contains("usp_TicketEscalamiento_Backlog (error 2812)"));
    }

    public static int Main()
    {
        const string maestra = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true";
        var conexion = ConfigurationManager.ConnectionStrings[ConnectionStringProvider.ClaveConexion];
        if (conexion == null) { Console.WriteLine("Falta la cadena TicketsProactivanet en el .config; ver cabecera."); return 99; }
        var bd = new SqlConnectionStringBuilder(conexion.ConnectionString).InitialCatalog;
        // El caso final borra objetos: jamas contra otra base.
        if (bd != "BacklogReasignacionesSmoke" || conexion.ConnectionString.IndexOf("(localdb)", StringComparison.OrdinalIgnoreCase) < 0)
        { Console.WriteLine("Solo corre contra LocalDB, base BacklogReasignacionesSmoke."); return 99; }
        var borrar = "IF DB_ID('" + bd + "') IS NOT NULL BEGIN ALTER DATABASE [" + bd + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + bd + "]; END";
        Sql(maestra, borrar, "CREATE DATABASE [" + bd + "]");
        try
        {
            Sql(conexion.ConnectionString, Tablas, Sp);
            Casos(conexion.ConnectionString);
        }
        finally
        {
            SqlConnection.ClearAllPools();
            Sql(maestra, borrar);
        }
        Console.WriteLine(fallos == 0 ? "\nTODO OK" : "\n" + fallos + " FALLO(S)");
        return fallos == 0 ? 0 : 1;
    }
}
