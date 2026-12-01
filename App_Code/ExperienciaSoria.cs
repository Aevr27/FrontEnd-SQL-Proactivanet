// Tarjeta "Tickets atendidos por Soria" de Experiencia
// (handlers/experiencia_soria.ashx).
//
// La regla vive en dbo.usp_Soria_KPIs (universo: dbo.vw_Soria_Tickets,
// FirmaSolucion = 'Desk, Smart'). Aqui solo se valida el periodo y se lee el
// PRIMER result set; no hay categoria ni dueño, asi que los filtros de
// Director / PO / Manager / SO, el tipo de registro y "Sin TI a TI" no le
// aplican.
//
// SOLO LECTURA.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text.RegularExpressions;

public static partial class ExperienciaQueries
{
    public static Dictionary<string, object> Soria(string modo, int slot, string mes)
    {
        var parametros = new Dictionary<string, object>();
        if (modo == MODO_SLOT)
        {
            if (slot < 0) throw new ArgumentException("El slot debe ser 0 o mayor.");
            parametros["TipoPeriodo"] = "SLOT";
            parametros["Slot"] = slot;
            parametros["Mes"] = null;
        }
        else if (modo == MODO_MES)
        {
            mes = (mes ?? "").Trim();
            if (!Regex.IsMatch(mes, @"^\d{4}-(0[1-9]|1[0-2])$"))
                throw new ArgumentException("El mes va como aaaa-mm.");
            parametros["TipoPeriodo"] = "MES";
            parametros["Slot"] = 0;
            parametros["Mes"] = mes;
        }
        else
        {
            throw new ArgumentException("modo debe ser slot o mes.");
        }

        var filas = DashboardDb.Ejecutar("dbo.usp_Soria_KPIs", parametros);
        var fila = filas.Count > 0 ? filas[0] : null;

        return new Dictionary<string, object>
        {
            { "modo", modo },
            { "periodo", modo == MODO_SLOT ? (object)slot : mes },
            { "atendidos", Numero(fila, "TicketsAtendidosSoria") },
            // AVG de un periodo sin tickets es NULL: se deja null, no 0.
            { "promedioSegundos", Numero(fila, "TiempoPromedioSegundos") },
        };
    }

    private static object Numero(Dictionary<string, object> fila, string columna)
    {
        object valor;
        if (fila == null || !fila.TryGetValue(columna, out valor) || valor == null || valor is DBNull)
            return null;
        return Convert.ToDecimal(valor, CultureInfo.InvariantCulture);
    }
}
