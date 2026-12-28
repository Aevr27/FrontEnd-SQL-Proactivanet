// Lectura de los dos procedimientos de la pestaña Reasignaciones. Solo acceso a
// datos: reglas y calculos, en App_Code/ReasignacionesContrato.cs.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Globalization;

public sealed class ReasignacionesResultado
{
    public Dictionary<string, object> Kpi;
    public List<Dictionary<string, object>> Categorias;
    public List<Dictionary<string, object>> Distribucion;
    public List<Dictionary<string, object>> Tickets;
    public readonly List<string> Avisos = new List<string>();
}

public sealed class ReasignacionesTicket
{
    public Dictionary<string, object> Ticket;
    public Dictionary<string, object> Resumen;      // null: sin historial cargado
    public List<Dictionary<string, object>> Movimientos;
    public bool RegresosCoinciden;
}

public static class ReasignacionesQueries
{
    private const int TimeoutSegundos = 90;

    // Una sola llamada por periodo, sin @Grupo ni @Lider: aceptan un valor cada
    // uno, y los multiselect se aplican despues sobre las filas.
    public static ReasignacionesResultado Consultar(DateTime inicio, DateTime fin, ReasignacionesFiltro filtro)
    {
        var sets = Ejecutar(ReasignacionesContrato.SpTablero, p =>
        {
            p.Add("@FechaInicio", SqlDbType.Date).Value = inicio.Date;
            p.Add("@FechaFin", SqlDbType.Date).Value = fin.Date;
            p.Add("@MinimoTickets", SqlDbType.Int).Value = ReasignacionesContrato.MinimoTickets;
        });

        var r = new ReasignacionesResultado();
        ReasignacionesContrato.UnirKpis(sets);
        var filas = ReasignacionesContrato.Tickets(sets, r.Avisos);
        ReasignacionesContrato.Verificar(sets, r.Avisos);
        r.Tickets = ReasignacionesContrato.Filtrar(filas, filtro);
        r.Kpi = ReasignacionesContrato.Kpi(r.Tickets);
        r.Categorias = ReasignacionesContrato.Categorias(r.Tickets);
        r.Distribucion = ReasignacionesContrato.Distribucion(r.Tickets);
        return r;
    }

    // null = el ticket no existe.
    public static ReasignacionesTicket Detalle(string codigo)
    {
        var sets = Ejecutar(ReasignacionesContrato.SpDetalle, p =>
            p.Add("@CodigoTicket", SqlDbType.NVarChar, 100).Value = codigo);
        if (sets.Count < 3)
            throw new ReasignacionesContratoRoto(ReasignacionesContrato.SpDetalle + " devolvio " +
                sets.Count.ToString(CultureInfo.InvariantCulture) + " result sets; se esperaban 3.");
        if (sets[0].Count == 0) return null;

        var t = new ReasignacionesTicket();
        t.Ticket = sets[0][0];
        t.Resumen = sets[1].Count > 0 ? sets[1][0] : null;
        t.Movimientos = sets[2];
        t.RegresosCoinciden = ReasignacionesContrato.MarcarMovimientos(t.Movimientos, t.Resumen);
        return t;
    }

    private static List<List<Dictionary<string, object>>> Ejecutar(string procedimiento, Action<SqlParameterCollection> parametros)
    {
        var sets = new List<List<Dictionary<string, object>>>();
        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        using (var cmd = new SqlCommand(procedimiento, cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            cmd.CommandTimeout = TimeoutSegundos;
            parametros(cmd.Parameters);
            cn.Open();
            using (var rd = cmd.ExecuteReader())
            {
                do
                {
                    var filas = new List<Dictionary<string, object>>();
                    while (rd.Read()) filas.Add(SqlRowMapper.Fila(rd));
                    sets.Add(filas);
                } while (rd.NextResult());
            }
        }
        return sets;
    }

    // Mismo criterio que DashboardHandler.MensajeSeguro, pero nombra el
    // procedimiento: con 229 dice a que darle GRANT.
    public static string MensajeError(string procedimiento, Exception ex)
    {
        if (ex is ReasignacionesContratoRoto) return ex.Message;
        var sql = ex as SqlException;
        if (sql == null) return DashboardHandler.MensajeSeguro(ex);
        switch (sql.Number)
        {
            case 2812:   // procedimiento inexistente
            case 229:    // permiso denegado
                return "El sitio no puede ejecutar " + procedimiento + " (error " +
                       sql.Number.ToString(CultureInfo.InvariantCulture) + "): falta el procedimiento o el permiso EXECUTE.";
            case -2:
                return procedimiento + " tardo demasiado y se cancelo (error -2). Prueba con un rango de fechas menor.";
            default:
                return DashboardHandler.MensajeSeguro(ex);
        }
    }
}
