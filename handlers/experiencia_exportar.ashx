<%@ WebHandler Language="C#" Class="ExperienciaExportar" %>

// Tickets del boton "⬇ Descargar Tickets" del Tablero de Experiencia
// (descargarTickets en experiencia/experiencia.js).
//
// Devuelve SOLO los tickets que van al libro: los del periodo pedido y de
// los dueños filtrados en la pestana. El XLSX lo sigue armando el navegador
// (LibroTickets); aqui no se genera ningun archivo. La consulta y la
// resolucion de dueños viven en ExperienciaQueries.ExportarTickets.
//
// Solo lectura: un SELECT sobre vistas, ningun INSERT/UPDATE/DELETE.
//
// Parametros (GET):
//
//     modo=slot|mes|rango
//                     obligatorio. Lista blanca: cualquier otro valor es 400.
//     anio=2026       solo modo mes. 2000..2100.
//     mes=9           solo modo mes. 1..12. El selector de "Descargar" lo usa
//                     para "Mes pasado" (el mes calendario cerrado anterior).
//     fechaInicio=2026-08-15, fechaFin=2026-09-20
//                     solo modo rango; aaaa-mm-dd, los dos dias incluidos.
//                     inicio <= fin y como mucho DIAS_MAX_RANGO dias. Lo usan
//                     "Año" (1-ene..31-dic) y "Rango personalizado".
//     director=, po=, manager=, so=
//                     opcionales; vacio = sin restriccion. Viajan como
//                     valores a comparar en memoria, nunca como SQL.
//     ti=excluir      opcional: el boton "Sin TI a TI" de la pestana. Quita
//                     los de TI a TI (TicketTIaTI). Sin el, todos.
//
// Respuesta:
//
//     { "modo": "mes", "anio": 2026, "mes": 9,
//       "fechaInicio": null, "fechaFin": null, "total": 1234,
//       "tickets": [ { "codigo": "...", "fecha_registro": "...", ... } ] }
//
// Errores con la misma forma que experiencia.ashx ({error, tipo}): 400 si
// los parametros no son validos -el mensaje es nuestro y dice cual-, 405 si
// no es GET, 500 con el texto saneado de DashboardHandler.MensajeSeguro.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Web;
using System.Web.Script.Serialization;

public class ExperienciaExportar : ManejadorConsulta
{
    // Los nombres que salen del select del tablero son cortos; esto solo
    // evita que una URL armada a mano mande un texto enorme.
    private const int LARGO_MAX_FILTRO = 200;

    private sealed class ParametroInvalido : Exception
    {
        public ParametroInvalido(string mensaje) : base(mensaje) { }
    }

    protected override string Origen { get { return "experiencia_exportar.ashx"; } }

    protected override string TipoSolicitudInvalida(Exception ex)
    {
        return ex is ParametroInvalido ? "ParametroInvalido" : null;
    }

    // El periodo entero puede pasar de los 2 MB por omision: va sin tope
    // (ManejadorConsulta).
    protected override void Atender(HttpContext context, JavaScriptSerializer serializador)
    {
        // El 405 lleva el tipo ParametroInvalido, no MetodoNoPermitido: por eso
        // no usa SoloGet.
        if (context.Request.HttpMethod != "GET")
        {
            context.Response.AppendHeader("Allow", "GET");
            EscribirError(context, serializador, 405, "Solo se acepta GET.", "ParametroInvalido");
            return;
        }

        var q = context.Request.QueryString;

        var modo = (q["modo"] ?? "").Trim().ToLowerInvariant();
        if (modo != ExperienciaQueries.MODO_SLOT && modo != ExperienciaQueries.MODO_MES
            && modo != ExperienciaQueries.MODO_RANGO)
            throw new ParametroInvalido("El parametro 'modo' debe ser 'slot', 'mes' o 'rango'.");

        int anio = 0, mes = 0;
        if (modo == ExperienciaQueries.MODO_MES)
        {
            anio = EnteroEnRango(q["anio"], "anio", 2000, 2100);
            mes = EnteroEnRango(q["mes"], "mes", 1, 12);
        }

        DateTime inicio = DateTime.MinValue, fin = DateTime.MinValue;
        if (modo == ExperienciaQueries.MODO_RANGO)
        {
            inicio = Fecha(q["fechaInicio"], "fechaInicio");
            fin = Fecha(q["fechaFin"], "fechaFin");
            if (inicio > fin)
                throw new ParametroInvalido("La fecha inicio no puede ser posterior a la fecha fin.");
            if ((fin - inicio).TotalDays + 1 > ExperienciaQueries.DIAS_MAX_RANGO)
                throw new ParametroInvalido(string.Format(CultureInfo.InvariantCulture,
                    "El rango no puede pasar de {0} dias.", ExperienciaQueries.DIAS_MAX_RANGO));
        }

        var director = Filtro(q["director"], "director");
        var po = Filtro(q["po"], "po");
        var manager = Filtro(q["manager"], "manager");
        var so = Filtro(q["so"], "so");
        var ti = TicketTIaTI.Desde(context.Request);

        var tickets = modo == ExperienciaQueries.MODO_RANGO
            ? ExperienciaQueries.ExportarTicketsRango(inicio, fin, director, po, manager, so, ti)
            : ExperienciaQueries.ExportarTickets(modo, anio, mes, director, po, manager, so, ti);
        bool esRango = modo == ExperienciaQueries.MODO_RANGO;

        var salida = new Dictionary<string, object>
        {
            { "modo", modo },
            { "anio", modo == ExperienciaQueries.MODO_MES ? (object)anio : null },
            { "mes", modo == ExperienciaQueries.MODO_MES ? (object)mes : null },
            { "fechaInicio", esRango ? (object)Dia(inicio) : null },
            { "fechaFin", esRango ? (object)Dia(fin) : null },
            { "total", tickets.Count },
            { "tickets", tickets },
        };
        context.Response.Write(serializador.Serialize(salida));
    }

    private static int EnteroEnRango(string texto, string nombre, int min, int max)
    {
        int valor;
        if (!int.TryParse(texto, NumberStyles.None, CultureInfo.InvariantCulture, out valor)
            || valor < min || valor > max)
        {
            throw new ParametroInvalido(string.Format(CultureInfo.InvariantCulture,
                "El parametro '{0}' debe ser un entero entre {1} y {2}.", nombre, min, max));
        }
        return valor;
    }

    // aaaa-mm-dd exacto; cualquier otra forma (hora, otro orden) es 400.
    private static DateTime Fecha(string texto, string nombre)
    {
        DateTime valor;
        if (!DateTime.TryParseExact((texto ?? "").Trim(), "yyyy-MM-dd", CultureInfo.InvariantCulture,
                DateTimeStyles.None, out valor)
            || valor.Year < 2000 || valor.Year > 2100)
        {
            throw new ParametroInvalido("El parametro '" + nombre + "' debe ser una fecha aaaa-mm-dd.");
        }
        return valor;
    }

    private static string Dia(DateTime d)
    {
        return d.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    }

    // Vacio o solo espacios = sin filtro (null).
    private static string Filtro(string valor, string nombre)
    {
        if (string.IsNullOrWhiteSpace(valor)) return null;
        if (valor.Length > LARGO_MAX_FILTRO)
            throw new ParametroInvalido("El filtro '" + nombre + "' es demasiado largo.");
        return valor;
    }
}
