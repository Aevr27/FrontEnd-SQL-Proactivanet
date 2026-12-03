<%@ WebHandler Language="C#" Class="BacklogHistorico" %>

// Series de tendencia del tablero de Backlog: el total por periodo y el
// desglose por lider, sobre los cortes guardados en
// dbo.CorreoBacklogSnapshot.
//
// dashboard.js lo pide en cargarTodo() con los filtros del tablero mas los
// dos controles propios de la grafica
// (backlog_historico.ashx?...&dias=30&granularidad=Dia) y espera:
//
//     { "total":    [ { "Periodo": "...", "TicketsBacklog": 0 }, ... ],
//       "porLider": [ { "FechaCorte": "...", "Lider": "...", "Tickets": 0 }, ... ] }
//
// Son dos procedimientos distintos, uno por serie:
// dbo.usp_CorreoBacklog_Historico para el total y
// dbo.usp_CorreoBacklog_HistoricoPorLider para el desglose, que es el
// formato que mock-data.js reproduce en mockBacklog().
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
// tablero se quedaba sin respuesta. Lo de fondo es el rendimiento de ese
// procedimiento; cuando se corrija, este valor puede volver al default. Si
// aun asi se agota, se responde con un mensaje que dice que hacer en vez del
// "error -2" generico.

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

            var total = BacklogUtil.Filtros(context.Request);
            total["FechaInicio"] = fechaInicio;
            total["FechaFin"] = fechaFin;
            total["Granularidad"] = Granularidad(context.Request);

            var porLider = BacklogUtil.Filtros(context.Request);
            porLider["FechaInicio"] = fechaInicio;
            porLider["FechaFin"] = fechaFin;
            porLider["TopLideres"] = DashboardParams.Entero(
                context.Request, "top_lideres", TopLideresPorDefecto);

            try
            {
                return new Dictionary<string, object>
                {
                    { "total",    DashboardDb.Ejecutar("dbo.usp_CorreoBacklog_Historico", total, TimeoutSegundos) },
                    { "porLider", DashboardDb.Ejecutar("dbo.usp_CorreoBacklog_HistoricoPorLider", porLider, TimeoutSegundos) },
                };
            }
            catch (SqlException ex)
            {
                if (ex.Number != ErrorTiempoAgotado) throw;
                return TiempoAgotado(context, ex);
            }
        });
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
