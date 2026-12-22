// Reasignaciones del Backlog: los KPI "Abiertos multiples cambios" y "Tickets
// con retorno de grupo" y la tabla de la pestaña "Reasignaciones" de
// backlog/backlog.js. Solo lectura.
//
// dbo.usp_TicketEscalamiento_Backlog acepta UN grupo y UN lider, no filtra por
// servicio y sus filas no traen lider ni categoria. Se llama sin filtros y
// Lider y Categoria se leen de dbo.vw_Backlog, la misma vista que el usa; los
// multiselect del tablero se aplican despues sobre las filas.
//
// Son datos EN VIVO, no de dbo.CorreoBacklogSnapshot: el procedimiento no
// recibe fecha de corte. Por eso el tablero solo los pide con el corte mas
// reciente, y su total puede diferir un poco del de la foto.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Globalization;

public static class BacklogEscalamiento
{
    public const string Sp = "dbo.usp_TicketEscalamiento_Backlog";
    private const int TimeoutSegundos = 90;

    private const string SqlOrganizacion = "SELECT CodigoTicket, Lider, Categoria FROM dbo.vw_Backlog;";

    private static readonly string[] Columnas =
        { "CodigoTicket", "Prioridad", "EstadoSLA", "GrupoActual", "DiasBacklog", "CambiosGrupo", "Regresos" };

    public static Dictionary<string, object> Consultar(QaFiltroOrg filtro)
    {
        // @SoloAlertas = 1: exactamente los tickets que cuentan en alguno de los
        // dos KPI, asi que ambos se pueden recontar sobre las filas filtradas.
        var sets = DashboardDb.EjecutarMultiple(Sp, new Dictionary<string, object>
        {
            { "MinimoCambios", 1 },
            { "SoloAlertas", true },
        }, TimeoutSegundos);
        Validar(sets);

        var r = Armar(sets, Organizacion(), filtro);
        BacklogTicketIds.Agregar((List<Dictionary<string, object>>)r["tickets"], "backlog_reasignaciones");
        return r;
    }

    // Parte pura: sets del procedimiento + { codigo -> fila de vw_Backlog }.
    public static Dictionary<string, object> Armar(List<List<Dictionary<string, object>>> sets,
        Dictionary<string, Dictionary<string, object>> organizacion, QaFiltroOrg filtro)
    {
        Validar(sets);
        var tickets = new List<Dictionary<string, object>>();
        int cambios = 0, retorno = 0, cambiosSp = 0, retornoSp = 0;
        foreach (var fila in sets[1])
        {
            bool conCambios = Entero(fila, "CambiosGrupo") >= 1, conRetorno = Entero(fila, "Regresos") >= 1;
            if (conCambios) cambiosSp++;
            if (conRetorno) retornoSp++;

            Dictionary<string, object> org;
            organizacion.TryGetValue(ReasignacionesContrato.Texto(fila, "CodigoTicket") ?? "", out org);
            var lider = org == null ? null : ReasignacionesContrato.Texto(org, "Lider");
            lider = string.IsNullOrWhiteSpace(lider) ? QaFiltroOrg.SinTorre : lider.Trim(' ');
            var c1 = QaFiltroOrg.C1Etiqueta(org == null ? null : ReasignacionesContrato.Texto(org, "Categoria"));
            if (!Pasa(filtro.C1, c1) || !Pasa(filtro.Lideres, lider) ||
                !Pasa(filtro.Grupos, (ReasignacionesContrato.Texto(fila, "GrupoActual") ?? "").TrimEnd(' '))) continue;

            var salida = new Dictionary<string, object>();
            foreach (var c in Columnas) salida[c] = fila[c];
            salida["Lider"] = lider;
            tickets.Add(salida);
            if (conCambios) cambios++;
            if (conRetorno) retorno++;
        }

        // Si el procedimiento cambia sus reglas, el reconteo ya no vale: se
        // avisa en vez de dejar dos cifras distintas en silencio.
        var avisos = new List<string>();
        var resumen = sets[0][0];
        if (cambiosSp != Entero(resumen, "AbiertosMultiplesCambios") || retornoSp != Entero(resumen, "AbiertosConPingPong"))
            avisos.Add("El detalle de " + Sp + " no cuadra con su propio resumen; revisa si cambio el procedimiento.");

        return new Dictionary<string, object>
        {
            { "kpi", new Dictionary<string, object>
                { { "AbiertosMultiplesCambios", cambios }, { "AbiertosConPingPong", retorno } } },
            { "tickets", tickets },
            { "avisos", avisos },
        };
    }

    private static bool Pasa(List<string> elegidos, string valor)
    {
        return elegidos.Count == 0 || elegidos.Exists(v => string.Equals(v, valor, StringComparison.OrdinalIgnoreCase));
    }

    private static int Entero(Dictionary<string, object> fila, string campo)
    {
        object v;
        return fila.TryGetValue(campo, out v) && v != null && !(v is DBNull)
            ? Convert.ToInt32(v, CultureInfo.InvariantCulture) : 0;
    }

    private static void Validar(List<List<Dictionary<string, object>>> sets)
    {
        if (sets.Count < 2 || sets[0].Count != 1)
            throw new ReasignacionesContratoRoto(Sp + " no devolvio su resumen y su listado.");
        Exigir(sets[0][0], "AbiertosMultiplesCambios", "AbiertosConPingPong");
        if (sets[1].Count > 0) Exigir(sets[1][0], Columnas);
    }

    private static void Exigir(Dictionary<string, object> fila, params string[] columnas)
    {
        foreach (var c in columnas)
            if (!fila.ContainsKey(c)) throw new ReasignacionesContratoRoto(Sp + " ya no devuelve la columna " + c + ".");
    }

    private static Dictionary<string, Dictionary<string, object>> Organizacion()
    {
        var mapa = new Dictionary<string, Dictionary<string, object>>(StringComparer.OrdinalIgnoreCase);
        try
        {
            using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
            using (var cmd = new SqlCommand(SqlOrganizacion, cn))
            {
                cmd.CommandTimeout = TimeoutSegundos;
                cn.Open();
                using (var rd = cmd.ExecuteReader())
                    while (rd.Read())
                    {
                        var fila = SqlRowMapper.Fila(rd);
                        mapa[ReasignacionesContrato.Texto(fila, "CodigoTicket") ?? ""] = fila;
                    }
            }
        }
        catch (SqlException ex)
        {
            // EXECUTE sobre el procedimiento no da SELECT sobre la vista.
            if (ex.Number != 229 && ex.Number != 208) throw;
            throw new ReasignacionesContratoRoto("El sitio no puede leer dbo.vw_Backlog (error " +
                ex.Number.ToString(CultureInfo.InvariantCulture) + "): falta la vista o el permiso SELECT.");
        }
        return mapa;
    }
}
