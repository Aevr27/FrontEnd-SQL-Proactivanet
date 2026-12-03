<%@ WebHandler Language="C#" Class="BacklogHistorico" %>

// Series de tendencia del tablero de Backlog: el total por periodo y el
// desglose por lider, sobre los cortes guardados en
// dbo.CorreoBacklogSnapshot.
//
// backlog/backlog.js lo pide en cargarTodo() con los filtros del tablero y la
// ventana (backlog_historico.ashx?...&dias=30) y espera:
//
//     { "porLider":         [ { "FechaCorte": "...", "Lider": "...", "Tickets": 0 }, ... ],
//       "porLiderCompleto": true,
//       "total":            [ { "Periodo": "...", "TicketsBacklog": 0 }, ... ] }
//
// El tablero arma las dos tendencias con la serie por lider
// (dbo.usp_CorreoBacklog_HistoricoPorLider) y agrupa por semana / mes el
// mismo; el total de dbo.usp_CorreoBacklog_Historico solo hace falta cuando
// esa serie puede venir incompleta (ver Series, abajo). porLiderCompleto dice
// cual de las dos usar.
//
// Los dos piden la ventana como un rango de fechas, no como un numero de
// dias, y ninguno de sus parametros tiene default:
//
//     usp_CorreoBacklog_Historico
//         @FechaInicio date, @FechaFin date, @Granularidad nvarchar(20),
//         @C1, @Grupos, @Lideres
//     usp_CorreoBacklog_HistoricoPorLider
//         @FechaInicio date, @FechaFin date, @TopLideres int,
//         @C1, @Grupos, @Lideres
//
// Asi que el rango se calcula aqui: @FechaFin es el corte que el tablero
// tiene seleccionado (fecha_corte) y @FechaInicio son "dias" cortes hacia
// atras contando ese mismo dia (fin.AddDays(-(dias - 1))): con dias=30 la
// ventana son 30 dias, no 31. Es la misma cuenta del ancho que hace
// QaParams.Rango, pero no el mismo corte: alli el fin por defecto es ayer,
// aqui es el fecha_corte que el tablero tenga seleccionado.
//
// Los filtros se leen con BacklogUtil, igual que en los demas handlers de
// backlog. Los defaults de dias y granularidad son los mismos que trae el
// HTML, asi que una llamada sin esos parametros devuelve lo que muestra el
// tablero al abrirse.
//
// TIEMPO DE ESPERA: los dos procedimientos corren con 90 s y no con los 30 s
// por defecto de SqlCommand. Es una mitigacion TEMPORAL: en QA (2026-12-03,
// sql/diag/diag_backlog_fecha_filtros.sql seccion 8) usp_CorreoBacklog_Historico
// tardo 32 s con 365 dias agrupado por Dia y sin lider, y a los 30 s el
// tablero se quedaba sin respuesta. Con el camino rapido de Series ese
// procedimiento solo corre en el respaldo, pero el margen se queda para ese
// caso. Lo de fondo es el rendimiento de los dos procedimientos; cuando se
// corrija, este valor puede volver al default. Si aun asi se agota, se
// responde con un mensaje que dice que hacer en vez del "error -2" generico.

using System;
using System.Collections.Generic;
using System.Data.SqlClient;
using System.Globalization;
using System.Web;

public class BacklogHistorico : IHttpHandler
{
    // El tablero dibuja una linea por cada lider que le llegue -"avance de
    // cada torre"-, asi que el tope solo esta para que el procedimiento no
    // devuelva una serie por lider sin limite. Se puede bajar con
    // ?top_lideres=N.
    private const int TopLideresPorDefecto = 50;

    private const int TimeoutSegundos = 90;

    // SqlException.Number cuando el cliente cancela por CommandTimeout.
    private const int ErrorTiempoAgotado = -2;

    public void ProcessRequest(HttpContext context)
    {
        DashboardHandler.Responder(context, delegate
        {
            var fechaFin = FechaFin(context.Request);
            var dias = DashboardParams.Entero(context.Request, "dias", 30);
            if (dias < 1) dias = 1;
            var fechaInicio = fechaFin.AddDays(-(dias - 1));

            var top = DashboardParams.Entero(context.Request, "top_lideres", TopLideresPorDefecto);
            try
            {
                return Series(context.Request, fechaInicio, fechaFin, top);
            }
            catch (SqlException ex)
            {
                if (ex.Number != ErrorTiempoAgotado) throw;
                return TiempoAgotado(context, ex);
            }
        });
    }

    /* Camino rapido: la serie por lider SIN @Lideres -con @C1 y @Grupos- y el
       recorte a los lideres elegidos aqui. En QA (2026-12-03, diag seccion 8)
       el procedimiento tarda mas del doble con @Lideres que sin el (365 dias:
       10.7 s con un lider, 4.4 s sin filtro) y las cifras por lider son las
       mismas, asi que filtrar despues no cambia nada. Tampoco se llama a
       usp_CorreoBacklog_Historico (10 s con un lider, 32 s sin lider por Dia):
       con la serie completa el tablero no lo necesita.

       Respaldo, si el procedimiento llega al tope de lideres (TopLideres):
       sin filtro ya no trae a todos, asi que se vuelve al camino exacto de
       antes -la serie por lider CON @Lideres y, si aun asi esta topada o no
       hay lideres elegidos, el total diario del SP-. */
    private static Dictionary<string, object> Series(
        HttpRequest request, DateTime fechaInicio, DateTime fechaFin, int top)
    {
        var filtros = BacklogUtil.Filtros(request);
        var pedidos = Lista(filtros["Lideres"] as string);

        var sinLider = Parametros(filtros, fechaInicio, fechaFin);
        sinLider["Lideres"] = null;
        sinLider["TopLideres"] = top;
        var filas = DashboardDb.Ejecutar("dbo.usp_CorreoBacklog_HistoricoPorLider", sinLider, TimeoutSegundos);

        List<Dictionary<string, object>> porLider;
        bool completo;
        if (Distintos(filas) < top)
        {
            porLider = pedidos == null ? filas : filas.FindAll(f => pedidos.Contains(Convert.ToString(f["Lider"]).Trim()));
            completo = true;
        }
        else if (pedidos != null)
        {
            var conLider = Parametros(filtros, fechaInicio, fechaFin);
            conLider["TopLideres"] = top;
            porLider = DashboardDb.Ejecutar("dbo.usp_CorreoBacklog_HistoricoPorLider", conLider, TimeoutSegundos);
            completo = Distintos(porLider) < top;
        }
        else
        {
            porLider = filas;
            completo = false;
        }

        var total = new List<Dictionary<string, object>>();
        if (!completo)
        {
            var parametros = Parametros(filtros, fechaInicio, fechaFin);
            parametros["Granularidad"] = Granularidad(request);
            total = DashboardDb.Ejecutar("dbo.usp_CorreoBacklog_Historico", parametros, TimeoutSegundos);
        }

        return new Dictionary<string, object>
        {
            { "porLider", porLider },
            { "porLiderCompleto", completo },
            { "total", total },
        };
    }

    private static Dictionary<string, object> Parametros(
        Dictionary<string, object> filtros, DateTime fechaInicio, DateTime fechaFin)
    {
        var p = new Dictionary<string, object>(filtros);
        p["FechaInicio"] = fechaInicio;
        p["FechaFin"] = fechaFin;
        return p;
    }

    // Mismo corte que dbo.fn_CorreoBacklog_SplitList: comas, sin vacios.
    private static HashSet<string> Lista(string valor)
    {
        if (string.IsNullOrWhiteSpace(valor)) return null;
        var set = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var v in valor.Split(','))
            if (v.Trim().Length > 0) set.Add(v.Trim());
        return set.Count == 0 ? null : set;
    }

    private static int Distintos(List<Dictionary<string, object>> filas)
    {
        var set = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var f in filas) set.Add(Convert.ToString(f["Lider"]));
        return set.Count;
    }

    // Mismo contrato que el error de DashboardHandler.Responder -HTTP 500 con
    // {error, tipo}-, que es lo que el tablero ya sabe mostrar; solo cambia el
    // texto, que aqui si puede decir la causa y la salida.
    private static Dictionary<string, object> TiempoAgotado(HttpContext context, SqlException ex)
    {
        DashboardHandler.Registrar("BacklogHistorico", ex);
        context.Response.StatusCode = 500;
        context.Response.TrySkipIisCustomErrors = true;
        return new Dictionary<string, object>
        {
            { "error", "La tendencia tardo mas de " + TimeoutSegundos +
                       " s y se cancelo (tiempo de espera agotado). " +
                       "Prueba con una ventana mas corta o agrupando por Semana o Mes." },
            { "tipo", "TiempoAgotado" },
        };
    }

    // Fin de la ventana: el corte seleccionado en el tablero. El <select> lo
    // manda como yyyy-MM-dd; si no viene -o no se puede leer- se usa hoy,
    // el mismo default que DashboardParams.RangoFechas da a fecha_fin.
    private static DateTime FechaFin(HttpRequest request)
    {
        var valor = BacklogUtil.FechaCorte(request) as string;
        if (!string.IsNullOrWhiteSpace(valor))
        {
            DateTime fecha;
            if (DateTime.TryParse(valor, CultureInfo.InvariantCulture,
                    DateTimeStyles.None, out fecha))
                return fecha.Date;
        }
        return DashboardDataInfo.HoyEnPresentacion();
    }

    private static object Granularidad(HttpRequest request)
    {
        var valor = request.QueryString["granularidad"];
        // Los valores que manda el <select> son Dia / Semana / Mes.
        return string.IsNullOrWhiteSpace(valor) ? "Dia" : valor;
    }

    public bool IsReusable { get { return false; } }
}
