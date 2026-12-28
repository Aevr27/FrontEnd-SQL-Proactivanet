// tools/tests/ReasignacionesContratoSmoke.cs - pestaña Reasignaciones.
// NO forma parte del sitio.
//
//   1) ReasignacionesContrato, puro: fechas, codigos, filtros, KPI, Top 10,
//      distribucion, aviso de reglas distintas y marca de regresos.
//   2) Los dos .ashx de punta a punta contra LocalDB, en una base TEMPORAL con
//      los cuerpos de usp_TicketEscalamiento_QA y _Detalle leidos en QA el
//      2026-12-22 (sin comentarios). Las cuatro columnas de retorno y SLA del
//      result set 1 se agregaron en QA el 2026-12-28 y NO se leyeron: su formula
//      aqui es la supuesta. Las vistas de abajo SI son de mentira:
//      tablas con las columnas que esos procedimientos leen.
//
// Compilar y correr desde la raiz (Git Bash; <s> = carpeta temporal):
//   for h in reasignaciones reasignaciones_detalle; do tail -n +2 handlers/$h.ashx > <s>/$h.cs; done
//   csc /nologo /langversion:5 /out:<s>\Rea.exe /r:System.dll /r:System.Core.dll /r:System.Data.dll
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll
//       App_Code\*.cs <s>\*.cs tools\tests\ReasignacionesContratoSmoke.cs
//   Rea.exe.config junto al exe, con la cadena TicketsProactivanet hacia
//     Server=(localdb)\MSSQLLocalDB;Initial Catalog=ReasignacionesSmoke;Integrated Security=true
//   Rea.exe        # PASS/FAIL por caso, sale 0 si todo paso
//   Rea.exe --sin-base   # solo la parte 1
using System;
using System.Collections.Generic;
using System.Configuration;
using System.Data.SqlClient;
using System.IO;
using System.Reflection;
using System.Web;
using System.Web.Script.Serialization;

public static class ReasignacionesContratoSmoke
{
    static int fallos;

    static void Chk(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado) ?? ""; var o = Convert.ToString(obtenido) ?? "";
        if (e != o) fallos++;
        Console.WriteLine((e == o ? "PASS  " : "FAIL  ") + caso + (e == o ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    static bool Lanza<T>(Action a) where T : Exception
    {
        try { a(); return false; } catch (T) { return true; }
    }

    static Dictionary<string, object> F(params object[] kv)
    {
        var d = new Dictionary<string, object>();
        for (int i = 0; i < kv.Length; i += 2) d[(string)kv[i]] = kv[i + 1];
        return d;
    }

    static Dictionary<string, object> T(string codigo, string categoria, string grupo, string lider, int cambios)
    {
        return F("CodigoTicket", codigo, "Categoria", categoria, "GrupoResolutor", grupo, "LiderResolutor", lider, "CambiosGrupo", cambios);
    }

    static string Codigos(List<Dictionary<string, object>> filas)
    {
        return string.Join(",", filas.ConvertAll(f => (string)f["CodigoTicket"]));
    }

    static string Tickets(List<Dictionary<string, object>> dist)
    {
        return string.Join(",", dist.ConvertAll(f => f["Tickets"].ToString()));
    }

    // ------------------------------------------------------------ 1. puro
    static void Puro()
    {
        var hoy = new DateTime(2026, 12, 22);
        DateTime i, f;
        ReasignacionesContrato.Rango(null, null, hoy, out i, out f);
        Chk("sin fechas: 15 dias que terminan hoy", "08|22", i.ToString("dd") + "|" + f.ToString("dd"));
        Chk("fechas invertidas", true, Lanza<ReasignacionesSolicitudInvalida>(() => ReasignacionesContrato.Rango("2026-12-02", "2026-12-01", hoy, out i, out f)));
        Chk("fecha mal formada", true, Lanza<ReasignacionesSolicitudInvalida>(() => ReasignacionesContrato.Rango("01/12/2026", null, hoy, out i, out f)));
        Chk("mas de 93 dias", true, Lanza<ReasignacionesSolicitudInvalida>(() => ReasignacionesContrato.Rango("2026-01-01", "2026-12-01", hoy, out i, out f)));

        Chk("codigo con espacios alrededor", "INC 2026-460095", ReasignacionesContrato.Codigo("  INC 2026-460095 "));
        Chk("codigo S2L", "S2L 2026-000001", ReasignacionesContrato.Codigo("S2L 2026-000001"));
        foreach (var malo in new[] { null, "", "   ", "INC'; DROP TABLE x", "<b>", "INC\n1", new string('A', 101) })
            Chk("codigo invalido: " + (malo ?? "null").Replace("\n", "\\n").Substring(0, Math.Min(12, (malo ?? "null").Length)), true,
                Lanza<ReasignacionesSolicitudInvalida>(() => ReasignacionesContrato.Codigo(malo)));

        var filas = new List<Dictionary<string, object>>
        {
            T("a", "/Redes/WiFi", "Mesa", "Ana", 0),
            T("b", "Redes/VPN", "Mesa ", "Ana", 1),
            T("c", "/Correo", "Campo", null, 2),
            T("d", null, "Campo", "  ", 7),
            T("e", "/redes/WiFi", "RETO", "Luis", 5),
        };
        Func<string, string, string, string> con = (c, g, l) =>
            Codigos(ReasignacionesContrato.Filtrar(filas, new ReasignacionesFiltro(c, g, l)));
        Chk("sin filtros", "a,b,c,d,e", con(null, "", " , "));
        Chk("C1 sin distinguir mayusculas ni diagonal inicial", "a,b,e", con("REDES", null, null));
        Chk("C1 sin categoria", "d", con("Sin categoria", null, null));
        Chk("varios C1", "a,b,c,e", con("Redes,Correo", null, null));
        Chk("varios grupos, espacio final ignorado", "a,b,e", con(null, "mesa,RETO", null));
        Chk("Sin Torre = lider vacio o NULL", "c,d", con(null, null, "Sin Torre"));
        Chk("varios lideres", "c,d,e", con(null, null, "Luis,Sin Torre"));
        Chk("los tres filtros se combinan con Y", "a,b", con("Redes", "Mesa", "Ana"));
        Chk("combinacion sin filas", "", con("Correo", "Mesa", null));

        var kpi = ReasignacionesContrato.Kpi(filas);
        Chk("KPI", "5|4|80", kpi["ResueltosConHistorialCompleto"] + "|" + kpi["TicketsReasignados"] + "|" + kpi["PorcentajeTicketsReasignados"]);
        // Un retorno sin SLA evaluable, y un fuera de SLA sin reasignar que no cuenta.
        var sla = new List<Dictionary<string, object>>();
        foreach (var x in new[] { "1|1|Fuera SLA", "2|0|Dentro SLA", "1|2|No evaluable", "0|0|Fuera SLA", "3|0|Fuera SLA" })
        {
            var p = x.Split('|');
            var t = T("x", null, null, null, int.Parse(p[0]));
            t["Regresos"] = int.Parse(p[1]); t["EstadoSLA"] = p[2];
            sla.Add(t);
        }
        var k2 = ReasignacionesContrato.Kpi(sla);
        Chk("KPI retorno y fuera de SLA", "2|3|2|66.67", k2["TicketsConRetornoGrupo"] + "|" + k2["ReasignadosEvaluablesSLA"] + "|" +
            k2["ReasignadosFueraSLA"] + "|" + Convert.ToString(k2["PorcentajeReasignadosFueraSLA"], System.Globalization.CultureInfo.InvariantCulture));

        // Los KPI nuevos en un result set propio: se unen al 1 y la tabla sigue siendo el 4.
        var aparte = Sets(5);
        aparte[0].Add(F("ResueltosConHistorialCompleto", 5));
        aparte[1].Add(F("TicketsConRetornoGrupo", 2));
        aparte[4].Add(F("CodigoTicket", "z"));
        ReasignacionesContrato.UnirKpis(aparte);
        Chk("KPI en result set propio", "4|5|2|z", aparte.Count + "|" + aparte[0][0]["ResueltosConHistorialCompleto"] + "|" +
            aparte[0][0]["TicketsConRetornoGrupo"] + "|" + aparte[3][0]["CodigoTicket"]);

        var vacio = ReasignacionesContrato.Kpi(new List<Dictionary<string, object>>());
        Chk("KPI vacio: 0, 0 y NULL", true, (int)vacio["ResueltosConHistorialCompleto"] == 0 && vacio["PorcentajeTicketsReasignados"] == null);
        Chk("distribucion: seis rangos, 5+ agrupa", "1,1,1,0,0,2", Tickets(ReasignacionesContrato.Distribucion(filas)));
        Chk("distribucion vacia: seis ceros", "0,0,0,0,0,0", Tickets(ReasignacionesContrato.Distribucion(new List<Dictionary<string, object>>())));

        // 12 categorias de 5+ y una de 4 toda reasignada, que no debe entrar.
        var muchas = new List<Dictionary<string, object>>();
        for (int c = 0; c < 12; c++)
            for (int n = 0; n < 5 + (c == 3 ? 5 : 0); n++)
                muchas.Add(T("x", "/C" + c.ToString("00"), "G", "L", n < (c == 3 ? 4 : 2) ? 1 : 0));
        for (int n = 0; n < 4; n++) muchas.Add(T("x", "/Chica", "G", "L", 1));
        muchas.Add(T("x", "/Sin", "G", "L", 0));
        var grafica = ReasignacionesContrato.Categorias(muchas);
        Chk("Top 10 de la grafica: por numero; a igual numero, mayor %", "/Chica 4,/C03 4,/C00 2",
            string.Join(",", grafica.GetRange(0, 3).ConvertAll(x => x["Categoria"] + " " + x["TicketsReasignados"])));
        Chk("Top 10 de la grafica: tope de diez", 10, grafica.Count);
        Chk("categorias sin reasignados: no salen", 0,
            ReasignacionesContrato.Categorias(new List<Dictionary<string, object>> { T("x", "/Sin", "G", "L", 0) }).Count);

        var top = ReasignacionesContrato.CategoriasDelSp(muchas);
        Chk("Top 10 del SP: tope de diez", 10, top.Count);
        Chk("Top 10 del SP: menos de 5 tickets fuera", false, top.Exists(x => (string)x["Categoria"] == "/Chica"));
        Chk("Top 10 del SP: a igual %, mas volumen primero; luego nombre", "/C03,/C00,/C01",
            top[0]["Categoria"] + "," + top[1]["Categoria"] + "," + top[2]["Categoria"]);

        // 1/160 = 0.625 -> 0.63 como DECIMAL(5,2); al par daria 0.62.
        var redondeo = new List<Dictionary<string, object>>();
        for (int n = 0; n < 160; n++) redondeo.Add(T("x", "/R", "G", "L", n == 0 ? 1 : 0));
        Chk("redondeo alejandose de cero", 0.63m, ReasignacionesContrato.Kpi(redondeo)["PorcentajeTicketsReasignados"]);

        // Contrato roto: se falla en vez de pintar ceros.
        var avisos = new List<string>();
        Chk("tres result sets", true, Lanza<ReasignacionesContratoRoto>(() => ReasignacionesContrato.Tickets(Sets(3), avisos)));
        var sinCambios = Sets(4); sinCambios[3].Add(F("CodigoTicket", "a", "Categoria", null, "GrupoResolutor", null, "LiderResolutor", null));
        Chk("sin CambiosGrupo", true, Lanza<ReasignacionesContratoRoto>(() => ReasignacionesContrato.Tickets(sinCambios, avisos)));
        var sinSla = Sets(4); sinSla[3].Add(T("a", null, null, null, 0));
        Chk("sin Regresos ni EstadoSLA", true, Lanza<ReasignacionesContratoRoto>(() => ReasignacionesContrato.Tickets(sinSla, avisos)));
        sinSla[3][0]["Regresos"] = 0; sinSla[3][0]["EstadoSLA"] = null;
        ReasignacionesContrato.Tickets(sinSla, avisos);
        Chk("columna solo de la tabla: avisa y sigue", true, avisos.Exists(a => a.Contains("'Prioridad'")));

        // El SP cambio de regla: dice en que bloque.
        avisos.Clear();
        var cambiado = Sets(4); cambiado[3].AddRange(filas);
        cambiado[0].Add(F("ResueltosConHistorialCompleto", 5, "TicketsReasignados", 3, "PorcentajeTicketsReasignados", 60m));
        cambiado[2].Add(F("RangoCambios", "0 cambios", "Tickets", 1));
        ReasignacionesContrato.Verificar(cambiado, avisos);
        Chk("aviso nombra KPI y distribucion, no Top 10", true,
            avisos.Count == 1 && avisos[0].Contains("KPI, ") && avisos[0].Contains("distribuci") && !avisos[0].Contains("Top 10"));

        Regresos();
    }

    static List<List<Dictionary<string, object>>> Sets(int n)
    {
        var s = new List<List<Dictionary<string, object>>>();
        for (int k = 0; k < n; k++) s.Add(new List<Dictionary<string, object>>());
        return s;
    }

    static Dictionary<string, object> M(string tipo, string origen, string destino)
    {
        return F("TipoCambio", tipo, "GrupoOrigen", origen, "GrupoDestino", destino);
    }

    static string Marcas(List<Dictionary<string, object>> m)
    {
        return string.Join("", m.ConvertAll(x => (bool)x["EsRegreso"] ? "R" : "-"));
    }

    static void Regresos()
    {
        // El de la referencia del modal: AMS, RETO, Campo, Dispatcher, RETO.
        var movs = new List<Dictionary<string, object>>
        {
            M("Asignacion inicial", null, "AMS"), M("Reasignacion grupo", "AMS", "RETO"), M("Reasignacion tecnico", "RETO", "RETO"),
            M("Escalamiento", "RETO", "Campo"), M("Reasignacion grupo", "Campo", "reto "), M("Algo nuevo", "RETO", "AMS"),
        };
        Chk("regreso: solo cambios de grupo a un grupo ya visto", true, ReasignacionesContrato.MarcarMovimientos(movs, F("Regresos", 1)));
        Chk("marcas", "----R-", Marcas(movs));
        Chk("clases", "inicial,grupo,tecnico,escalamiento,grupo,otro", string.Join(",", movs.ConvertAll(x => (string)x["Clase"])));
        Chk("no coincide con SQL", false, ReasignacionesContrato.MarcarMovimientos(movs, F("Regresos", 2)));
        Chk("no coincide: ninguna marca", "------", Marcas(movs));
        Chk("sin movimientos ni resumen", true, ReasignacionesContrato.MarcarMovimientos(new List<Dictionary<string, object>>(), null));
        var origen = new List<Dictionary<string, object>> { M("Reasignacion grupo", "A", "B"), M("Escalamiento", "B", "A") };
        ReasignacionesContrato.MarcarMovimientos(origen, F("Regresos", 1));
        Chk("volver al grupo de origen cuenta, y por escalamiento tambien", "-R", Marcas(origen));
        var nulos = new List<Dictionary<string, object>> { M("Reasignacion grupo", null, null), M("Reasignacion grupo", null, null) };
        Chk("grupos NULL no son regreso", true, ReasignacionesContrato.MarcarMovimientos(nulos, F("Regresos", 0)));
    }

    // -------------------------------------------------- 2. contra LocalDB
    const string Tablas = @"
CREATE TABLE dbo.vw_Dash_ProductividadBase (CodigoTicket NVARCHAR(100), Categoria NVARCHAR(500), Titulo NVARCHAR(500), Prioridad NVARCHAR(50),
  Estado NVARCHAR(50), Tipo NVARCHAR(50), Grupo NVARCHAR(255), Lider NVARCHAR(150), FechaRegistro DATETIME2(0), FechaEstimadaResolucion DATETIME2(0),
  FechaFirmaSolucion DATETIME2(0), FechaFirmaCierre DATETIME2(0), SlaEvaluable BIT, DentroSla BIT, SlaVencido BIT, EsRechazado BIT);
CREATE TABLE dbo.vw_Tickets (CodigoTicket NVARCHAR(100), Descripcion NVARCHAR(MAX), SolucionUsuario NVARCHAR(MAX));
CREATE TABLE dbo.vw_TicketReasignaciones (CodigoTicket NVARCHAR(100), Eventos INT, CambiosGrupo INT, CambiosTecnico INT, Regresos INT,
  GruposDistintos INT, GrupoInicial NVARCHAR(255), GrupoFinal NVARCHAR(255), HistoriaCompleta BIT);
CREATE TABLE dbo.TicketEscalamiento (CodigoTicket NVARCHAR(100), Orden INT, FechaEvento DATETIME2(0), TipoCambio NVARCHAR(50), GrupoOrigen NVARCHAR(255),
  GrupoDestino NVARCHAR(255), TecnicoOrigen NVARCHAR(255), TecnicoDestino NVARCHAR(255), RealizadoPor NVARCHAR(255), MinutosAsignacionAnterior INT);";

    // 300 tickets repartidos en 13 categorias, 4 grupos y 3 lideres (uno NULL);
    // los ultimos, rechazados, con historia incompleta, sin historia o en el borde del rango.
    const string Datos = @"
;WITH n AS (SELECT TOP (300) i = ROW_NUMBER() OVER (ORDER BY (SELECT 1)) FROM sys.all_columns)
INSERT dbo.vw_Dash_ProductividadBase
SELECT N'INC 2026-' + RIGHT('000000' + CAST(i AS VARCHAR(6)), 6),
  CASE WHEN i % 13 = 0 THEN NULL ELSE N'/Servicio' + CAST(i % 3 AS NVARCHAR(2)) + N'/Cat' + CAST(i % 13 AS NVARCHAR(3)) END,
  N'Titulo', N'Media', N'Cerrada', N'Incidente', N'Grupo ' + CAST(i % 4 AS NVARCHAR(2)),
  CASE i % 3 WHEN 0 THEN NULL WHEN 1 THEN N'Ana' ELSE N'Luis' END, '2026-12-01', NULL,
  DATEADD(MINUTE, i, '2026-12-05T00:00:00'), NULL, i % 2, CASE WHEN i % 4 = 1 THEN 1 ELSE 0 END, CASE WHEN i % 4 = 3 THEN 1 ELSE 0 END, 0 FROM n;
INSERT dbo.vw_TicketReasignaciones
SELECT CodigoTicket, 1 + k, k, 0, 0, 1, N'Mesa', Grupo, 1
FROM (SELECT *, k = CASE WHEN CAST(RIGHT(CodigoTicket, 6) AS INT) % 7 IN (0, 1) THEN CAST(RIGHT(CodigoTicket, 6) AS INT) % 9 ELSE 0 END FROM dbo.vw_Dash_ProductividadBase) b;
UPDATE dbo.vw_Dash_ProductividadBase SET EsRechazado = 1 WHERE CodigoTicket = N'INC 2026-000300';
UPDATE dbo.vw_TicketReasignaciones SET HistoriaCompleta = 0 WHERE CodigoTicket = N'INC 2026-000299';
DELETE dbo.vw_TicketReasignaciones WHERE CodigoTicket = N'INC 2026-000298';
UPDATE dbo.vw_Dash_ProductividadBase SET FechaFirmaSolucion = '2026-12-05T23:59:59' WHERE CodigoTicket = N'INC 2026-000297';
UPDATE dbo.vw_Dash_ProductividadBase SET FechaFirmaSolucion = '2026-12-06T00:00:00' WHERE CodigoTicket = N'INC 2026-000296';
INSERT dbo.vw_Tickets SELECT CodigoTicket, N'<script>x</script>', NULL FROM dbo.vw_Dash_ProductividadBase;
INSERT dbo.vw_Dash_ProductividadBase (CodigoTicket, SlaEvaluable, EsRechazado) VALUES (N'REQ 2026-000001', 0, 0);
INSERT dbo.vw_Tickets VALUES (N'REQ 2026-000001', NULL, NULL);
UPDATE dbo.vw_TicketReasignaciones SET Eventos = 3, CambiosGrupo = 2, Regresos = 1 WHERE CodigoTicket = N'INC 2026-000007';
UPDATE dbo.vw_TicketReasignaciones SET Eventos = 1, CambiosGrupo = 0, Regresos = 4 WHERE CodigoTicket = N'INC 2026-000002';
INSERT dbo.TicketEscalamiento VALUES
 (N'INC 2026-000007', 2, '2026-12-05T09:00:00', N'Escalamiento', N'Mesa', N'Campo', N'T1', N'T2', N'M. Mendoza', 60),
 (N'INC 2026-000007', 1, '2026-12-05T08:00:00', N'Asignacion inicial', NULL, N'Mesa', NULL, N'T1', NULL, NULL),
 (N'INC 2026-000007', 3, '2026-12-05T10:00:00', N'Reasignacion grupo', N'Campo', N'Mesa', N'T2', N'T1', N'M. Mendoza', 60),
 (N'INC 2026-000002', 1, '2026-12-05T08:00:00', N'Asignacion inicial', NULL, N'Mesa', NULL, NULL, NULL, NULL);";

    const string SpQa = @"CREATE PROCEDURE dbo.usp_TicketEscalamiento_QA @FechaInicio DATE, @FechaFin DATE, @MinimoTickets INT = 1,
  @Grupo NVARCHAR(255) = NULL, @Lider NVARCHAR(255) = NULL AS
BEGIN
 SET NOCOUNT ON;
 SELECT p.CodigoTicket, p.Categoria, p.Prioridad, p.Estado, p.Tipo, p.Grupo AS GrupoResolutor, p.Lider AS LiderResolutor, p.FechaFirmaSolucion,
  p.SlaEvaluable, p.DentroSla, p.SlaVencido,
  EstadoSLA = CASE WHEN p.SlaEvaluable = 0 THEN N'No evaluable' WHEN p.SlaVencido = 1 THEN N'Fuera SLA' WHEN p.DentroSla = 1 THEN N'Dentro SLA' ELSE N'Sin determinar' END,
  r.Eventos AS TotalMovimientos, r.CambiosGrupo, r.CambiosTecnico, r.Regresos, r.GruposDistintos, r.GrupoInicial, r.GrupoFinal, r.HistoriaCompleta
 INTO #TicketsPeriodo
 FROM dbo.vw_Dash_ProductividadBase AS p INNER JOIN dbo.vw_TicketReasignaciones AS r ON r.CodigoTicket = p.CodigoTicket
 WHERE p.FechaFirmaSolucion >= @FechaInicio AND p.FechaFirmaSolucion < DATEADD(DAY, 1, @FechaFin) AND p.EsRechazado = 0 AND r.HistoriaCompleta = 1
  AND (@Grupo IS NULL OR p.Grupo = @Grupo) AND (@Lider IS NULL OR p.Lider = @Lider);
 SELECT COUNT(*) AS ResueltosConHistorialCompleto, SUM(CASE WHEN CambiosGrupo >= 1 THEN 1 ELSE 0 END) AS TicketsReasignados,
  CAST(100.0 * SUM(CASE WHEN CambiosGrupo >= 1 THEN 1 ELSE 0 END) / NULLIF(COUNT(*), 0) AS DECIMAL(5,2)) AS PorcentajeTicketsReasignados,
  SUM(CASE WHEN Regresos >= 1 THEN 1 ELSE 0 END) AS TicketsConRetornoGrupo,
  SUM(CASE WHEN CambiosGrupo >= 1 AND SlaEvaluable = 1 THEN 1 ELSE 0 END) AS ReasignadosEvaluablesSLA,
  SUM(CASE WHEN CambiosGrupo >= 1 AND SlaEvaluable = 1 AND SlaVencido = 1 THEN 1 ELSE 0 END) AS ReasignadosFueraSLA,
  CAST(100.0 * SUM(CASE WHEN CambiosGrupo >= 1 AND SlaEvaluable = 1 AND SlaVencido = 1 THEN 1 ELSE 0 END)
   / NULLIF(SUM(CASE WHEN CambiosGrupo >= 1 AND SlaEvaluable = 1 THEN 1 ELSE 0 END), 0) AS DECIMAL(5,2)) AS PorcentajeReasignadosFueraSLA
 FROM #TicketsPeriodo;
 SELECT TOP (10) Categoria, COUNT(*) AS TicketsResueltos, SUM(CASE WHEN CambiosGrupo >= 1 THEN 1 ELSE 0 END) AS TicketsReasignados,
  CAST(100.0 * SUM(CASE WHEN CambiosGrupo >= 1 THEN 1 ELSE 0 END) / NULLIF(COUNT(*), 0) AS DECIMAL(5,2)) AS PorcentajeTicketsReasignados
 FROM #TicketsPeriodo GROUP BY Categoria HAVING COUNT(*) >= @MinimoTickets ORDER BY PorcentajeTicketsReasignados DESC, TicketsResueltos DESC;
 ;WITH Distribucion AS (SELECT OrdenRango = CASE WHEN CambiosGrupo >= 5 THEN 5 ELSE CambiosGrupo END,
   RangoCambios = CASE WHEN CambiosGrupo = 0 THEN N'0 cambios' WHEN CambiosGrupo = 1 THEN N'1 cambio' WHEN CambiosGrupo = 2 THEN N'2 cambios'
    WHEN CambiosGrupo = 3 THEN N'3 cambios' WHEN CambiosGrupo = 4 THEN N'4 cambios' ELSE N'5 o mas cambios' END FROM #TicketsPeriodo)
 SELECT RangoCambios, COUNT(*) AS Tickets FROM Distribucion GROUP BY OrdenRango, RangoCambios ORDER BY OrdenRango;
 SELECT CodigoTicket, Estado, Prioridad, Categoria, LiderResolutor, GrupoResolutor, FechaFirmaSolucion, EstadoSLA, TotalMovimientos, CambiosGrupo,
  Regresos, GrupoInicial, GrupoFinal FROM #TicketsPeriodo ORDER BY CambiosGrupo DESC, FechaFirmaSolucion DESC, CodigoTicket;
 DROP TABLE #TicketsPeriodo;
END";

    const string SpDetalle = @"CREATE PROCEDURE dbo.usp_TicketEscalamiento_Detalle @CodigoTicket NVARCHAR(100) AS
BEGIN
 SET NOCOUNT ON;
 SELECT p.CodigoTicket, p.Estado, p.Categoria, p.Titulo, t.Descripcion, t.SolucionUsuario, p.Grupo AS GrupoActual, p.FechaRegistro,
  p.FechaEstimadaResolucion, p.FechaFirmaSolucion, p.FechaFirmaCierre,
  EstadoSLA = CASE WHEN p.SlaEvaluable = 0 THEN N'No evaluable' WHEN p.SlaVencido = 1 THEN N'Fuera SLA' WHEN p.DentroSla = 1 THEN N'Dentro SLA' ELSE N'Sin determinar' END
 FROM dbo.vw_Dash_ProductividadBase p INNER JOIN dbo.vw_Tickets t ON t.CodigoTicket = p.CodigoTicket WHERE p.CodigoTicket = @CodigoTicket;
 SELECT CodigoTicket, Eventos AS TotalMovimientos, CambiosGrupo, Regresos FROM dbo.vw_TicketReasignaciones WHERE CodigoTicket = @CodigoTicket;
 SELECT CodigoTicket, Orden, FechaEvento, TipoCambio, GrupoOrigen, GrupoDestino, TecnicoOrigen, TecnicoDestino, RealizadoPor, MinutosAsignacionAnterior
 FROM dbo.TicketEscalamiento WHERE CodigoTicket = @CodigoTicket ORDER BY Orden, FechaEvento;
END";

    static Dictionary<string, object> Pedir(IHttpHandler h, string query, out int estado, string metodo = "GET")
    {
        var sw = new StringWriter();
        var ctx = new HttpContext(new HttpRequest("", "http://localhost/x.ashx", query), new HttpResponse(sw));
        typeof(HttpRequest).GetField("_httpMethod", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(ctx.Request, metodo);
        h.ProcessRequest(ctx);
        estado = ctx.Response.StatusCode;
        return (Dictionary<string, object>)new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(sw.ToString());
    }

    static Dictionary<string, object> Obj(object o) { return (Dictionary<string, object>)o; }
    static object[] Lista(object o) { return (object[])o; }

    // KPI, distribucion y Top 10 contra las filas de la tabla de la MISMA respuesta.
    static string Cuadra(Dictionary<string, object> d)
    {
        var filas = new List<Dictionary<string, object>>();
        foreach (var f in Lista(d["tickets"])) filas.Add(Obj(f));
        int suma = 0; foreach (var x in Lista(d["distribucion"])) suma += (int)Obj(x)["Tickets"];
        var kpi = Obj(d["kpi"]);
        if ((int)kpi["ResueltosConHistorialCompleto"] != filas.Count || suma != filas.Count) return "total";
        if ((int)kpi["TicketsReasignados"] != filas.FindAll(f => (int)f["CambiosGrupo"] >= 1).Count) return "reasignados";
        foreach (var x in Lista(d["categorias"]))
        {
            var c = Obj(x);
            var suyas = filas.FindAll(f => Equals(f["Categoria"], c["Categoria"]));
            if (suyas.Count != (int)c["TicketsResueltos"] ||
                suyas.FindAll(f => (int)f["CambiosGrupo"] >= 1).Count != (int)c["TicketsReasignados"]) return "categoria " + c["Categoria"];
        }
        return "ok";
    }

    static void Sql(string cadena, params string[] lotes)
    {
        using (var cn = new SqlConnection(cadena))
        {
            cn.Open();
            foreach (var l in lotes) new SqlCommand(l, cn).ExecuteNonQuery();
        }
    }

    static object Escalar(string cadena, string sql)
    {
        using (var cn = new SqlConnection(cadena)) { cn.Open(); return new SqlCommand(sql, cn).ExecuteScalar(); }
    }

    static void Integracion(string cadena)
    {
        const string dia = "fecha_inicio=2026-12-05&fecha_fin=2026-12-05";
        int estado;
        var d = Pedir(new Reasignaciones(), dia, out estado);
        Chk("tablero 200", 200, estado);
        // Fuera: 300 rechazado, 299 incompleto, 298 sin historia, 296 del dia siguiente.
        Chk("fin inclusivo; rechazados, incompletos y sin historia fuera", 296, Lista(d["tickets"]).Length);
        Chk("el calculo coincide con los result sets del SP (sin avisos)", 0, Lista(d["avisos"]).Length);
        Chk("bloques = filas de la tabla", "ok", Cuadra(d));
        Chk("trece columnas por ticket", 13, Obj(Lista(d["tickets"])[0]).Count);
        Chk("diez categorias", 10, Lista(d["categorias"]).Length);

        const string baseSql = "SELECT COUNT(*) FROM dbo.vw_Dash_ProductividadBase p JOIN dbo.vw_TicketReasignaciones r ON r.CodigoTicket=p.CodigoTicket " +
            "WHERE p.EsRechazado=0 AND r.HistoriaCompleta=1 AND p.FechaFirmaSolucion>='20261205' AND p.FechaFirmaSolucion<'20261206' ";
        var casos = new[]
        {
            new[] { "&grupos=Grupo 1,Grupo 2", "AND p.Grupo IN (N'Grupo 1',N'Grupo 2')" },
            new[] { "&lideres=Ana,Sin Torre", "AND (p.Lider=N'Ana' OR p.Lider IS NULL)" },
            new[] { "&c1=Servicio1,Sin categoria", "AND (p.Categoria LIKE N'/Servicio1/%' OR p.Categoria IS NULL)" },
            new[] { "&c1=servicio2&grupos=Grupo 0,Grupo 3&lideres=Luis", "AND p.Categoria LIKE N'/Servicio2/%' AND p.Grupo IN (N'Grupo 0',N'Grupo 3') AND p.Lider=N'Luis'" },
        };
        foreach (var c in casos)
        {
            var r = Pedir(new Reasignaciones(), dia + c[0].Replace(" ", "%20"), out estado);
            Chk("filtro " + c[0] + ": mismas filas que en SQL", Escalar(cadena, baseSql + c[1]), Lista(r["tickets"]).Length);
            Chk("filtro " + c[0] + ": bloques = filas", "ok", Cuadra(r));
        }

        d = Pedir(new Reasignaciones(), "fecha_inicio=2026-01-01&fecha_fin=2026-01-02", out estado);
        Chk("periodo vacio: 200, sin avisos, % NULL", true, estado == 200 && Lista(d["avisos"]).Length == 0 &&
            Lista(d["tickets"]).Length == 0 && Obj(d["kpi"])["PorcentajeTicketsReasignados"] == null && Lista(d["distribucion"]).Length == 6);

        d = Pedir(new Reasignaciones(), "fecha_inicio=2026-12-05&fecha_fin=2026-12-01", out estado);
        Chk("rango invertido: 400", "400|SolicitudInvalida", estado + "|" + d["tipo"]);
        d = Pedir(new Reasignaciones(), dia, out estado, "POST");
        Chk("POST: 405", 405, estado);

        d = Pedir(new ReasignacionesDetalle(), "ticket=INC%202026-000007", out estado);
        var movs = Lista(d["movimientos"]);
        Chk("detalle: 200, tres movimientos en orden", "200|1,2,3", estado + "|" + string.Join(",", Array.ConvertAll(movs, m => Obj(m)["Orden"].ToString())));
        Chk("detalle: el ultimo es regreso", "False,False,True", string.Join(",", Array.ConvertAll(movs, m => Obj(m)["EsRegreso"].ToString())));
        Chk("detalle: nueve columnas del SP + codigo + Clase + EsRegreso", 12, Obj(movs[0]).Count);
        Chk("detalle: resumen", "3|2|1", Obj(d["resumen"])["TotalMovimientos"] + "|" + Obj(d["resumen"])["CambiosGrupo"] + "|" + Obj(d["resumen"])["Regresos"]);
        Chk("detalle: texto intacto y NULL como null", true, (string)Obj(d["ticket"])["Descripcion"] == "<script>x</script>" && Obj(d["ticket"])["SolucionUsuario"] == null);
        Chk("detalle: regresos coinciden", true, d["regresosCoinciden"]);
        d = Pedir(new ReasignacionesDetalle(), "ticket=INC%202026-000002", out estado);
        Chk("detalle: regresos distintos a SQL: sin marcas, total intacto", "False|4", d["regresosCoinciden"] + "|" + Obj(d["resumen"])["Regresos"]);
        d = Pedir(new ReasignacionesDetalle(), "ticket=REQ%202026-000001", out estado);
        Chk("detalle: ticket sin historial", true, estado == 200 && d["resumen"] == null && Lista(d["movimientos"]).Length == 0);
        d = Pedir(new ReasignacionesDetalle(), "ticket=INC%202026-999999", out estado);
        Chk("detalle: desconocido 404", "404|NoEncontrado", estado + "|" + d["tipo"]);
        d = Pedir(new ReasignacionesDetalle(), "ticket=%27%20OR%201%3D1", out estado);
        Chk("detalle: codigo invalido 400", "400|SolicitudInvalida", estado + "|" + d["tipo"]);
        d = Pedir(new ReasignacionesDetalle(), "", out estado);
        Chk("detalle: sin codigo 400", 400, estado);

        // Cache: la base cambia por debajo y se ve cuando toca.
        Func<string, int> total = extra => Lista(Pedir(new Reasignaciones(), dia + extra, out estado)["tickets"]).Length;
        Sql(cadena, "CREATE TABLE dbo.EtlLog (Proceso NVARCHAR(100), Fin DATETIME2(0)); INSERT dbo.EtlLog VALUES (N'Proactivanet tickets', '2026-12-05T10:00:00')");
        int antes = total(""), grupo = total("&grupos=Grupo%201");
        Sql(cadena, "UPDATE dbo.vw_Dash_ProductividadBase SET EsRechazado = 1 WHERE CodigoTicket = N'INC 2026-000001'");
        Chk("cache: mismo periodo, y con filtro, sin repetir la consulta", antes + "|" + grupo, total("") + "|" + total("&grupos=Grupo%201"));
        Chk("cache: actualizar=1 consulta de nuevo", antes - 1, total("&actualizar=1"));
        Chk("cache: y deja guardado lo nuevo", (antes - 1) + "|" + (grupo - 1), total("") + "|" + total("&grupos=Grupo%201"));
        Sql(cadena, "UPDATE dbo.vw_Dash_ProductividadBase SET EsRechazado = 0 WHERE CodigoTicket = N'INC 2026-000001'; " +
            "INSERT dbo.EtlLog VALUES (N'Proactivanet tickets', '2026-12-05T11:00:00')");
        Chk("cache: una carga nueva la renueva", antes, total(""));

        Sql(cadena, "DROP PROCEDURE dbo.usp_TicketEscalamiento_QA");
        d = Pedir(new Reasignaciones(), dia + "&actualizar=1", out estado);
        Chk("sin el procedimiento: 500 que lo nombra", true, estado == 500 && ((string)d["error"]).Contains("usp_TicketEscalamiento_QA (error 2812)"));
    }

    public static int Main(string[] args)
    {
        Puro();
        if (Array.IndexOf(args, "--sin-base") < 0)
        {
            const string maestra = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true";
            var conexion = ConfigurationManager.ConnectionStrings[ConnectionStringProvider.ClaveConexion];
            if (conexion == null) { Console.WriteLine("Falta la cadena TicketsProactivanet en el .config; ver cabecera."); return 99; }
            var bd = new SqlConnectionStringBuilder(conexion.ConnectionString).InitialCatalog;
            var borrar = "IF DB_ID('" + bd + "') IS NOT NULL BEGIN ALTER DATABASE [" + bd + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + bd + "]; END";
            Sql(maestra, borrar, "CREATE DATABASE [" + bd + "]");
            try
            {
                Sql(conexion.ConnectionString, Tablas, Datos, SpQa, SpDetalle);
                Integracion(conexion.ConnectionString);
            }
            finally
            {
                SqlConnection.ClearAllPools();
                Sql(maestra, borrar);
            }
        }
        Console.WriteLine(fallos == 0 ? "TODO OK" : fallos + " FALLOS");
        return fallos;
    }
}
