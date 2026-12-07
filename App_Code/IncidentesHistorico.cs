// Historico de solo lectura de la pestaña Incidentes: los registros de
// crit.Incidente (Excel de incidentes criticos) por inc.usp_Historico_Listar
// y _Detalle (sql/52). Nada aqui escribe ni cuenta en los KPIs en vivo.
//
// Dos diferencias con IncidentesQueries que no deben perderse:
//   - Fechas SIN zona: crit guarda datetime2 de un reloj no verificado. Salen
//     "aaaa-mm-ddThh:mm:ss" sin "Z" (con ella el navegador las tomaria como
//     UTC y las moveria 6 horas) y el periodo se compara contra ese valor,
//     sin MexicoAUtc.
//   - Tapado de contraseñas ANTES de serializar (OcultarClaves): el texto del
//     Excel puede traerlas en claro y el JSON es visible en DevTools. Falla
//     cerrado: lo que no se pudo revisar sale null y nombrado en SinRevisar;
//     nunca se devuelve el original como respaldo.
//
// La base revalida acceso, periodo y texto (THROW 516xx); los limites de aqui
// son los de sql/52 para responder 400 antes de abrir conexion.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Globalization;

public sealed class PeriodoHistorico
{
    public DateTime Desde;
    public DateTime HastaExclusivo;
    public string Texto;
}

public static class IncidentesHistorico
{
    public const int MaxDias = 400;
    public const int MaxTexto = 100;
    public const int MaxFilas = 500;
    // Descripcion, Solucion y Observaciones pueden ser nvarchar(max) (largos
    // reales no verificados). JavaScriptSerializer corta en ~2M caracteres y
    // escapa < > & ' como \uXXXX (6 por 1): 3 campos de este tope caben con
    // holgura aun en el peor caso. Se recorta DESPUES de tapar y se avisa.
    public const int MaxTextoCampo = 50000;

    // Costura para las pruebas (simular un texto que no se pudo revisar o un
    // error del tapado) sin tocar OcultarClaves.
    public static Func<IDictionary<string, object>, List<string>> Tapar = OcultarClaves.Proteger;

    // desde/hasta: dias aaaa-mm-dd, los dos obligatorios y los dos incluidos
    // para la persona; a la base va hasta + 1 dia (excluido), y el limite de
    // 400 dias es sobre ese intervalo, como DATEDIFF en sql/52.
    public static PeriodoHistorico Periodo(string desde, string hasta, string texto)
    {
        var d = Dia(desde, "desde");
        var h = Dia(hasta, "hasta");
        if (h < d) throw IncidentesError.Invalida("La fecha final es anterior a la inicial.");
        if (h >= DateTime.MaxValue.Date) throw IncidentesError.Invalida("Fecha 'hasta' fuera de rango.");
        var fin = h.AddDays(1);
        if ((fin - d).TotalDays > MaxDias) throw IncidentesError.Invalida("El periodo no puede pasar de " + MaxDias + " dias.");
        var t = texto == null ? null : texto.Trim();
        if (t != null && t.Length > MaxTexto) throw IncidentesError.Invalida("La busqueda no puede pasar de " + MaxTexto + " caracteres.");
        return new PeriodoHistorico { Desde = d, HastaExclusivo = fin, Texto = string.IsNullOrEmpty(t) ? null : t };
    }

    private static DateTime Dia(string crudo, string nombre)
    {
        DateTime dia;
        if (string.IsNullOrWhiteSpace(crudo)) throw IncidentesError.Invalida("Falta la fecha '" + nombre + "' (aaaa-mm-dd).");
        if (!DateTime.TryParseExact(crudo.Trim(), "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out dia))
            throw IncidentesError.Invalida("Fecha '" + nombre + "' no valida (aaaa-mm-dd).");
        return dia;
    }

    // { registros: [...], resumen: { Total, Maximo, SinFecha } }
    public static Dictionary<string, object> Listar(string actor, PeriodoHistorico p)
    {
        var sets = IncidentesQueries.Ejecutar("inc.usp_Historico_Listar", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@Desde", SqlDbType.Date).Value = p.Desde;
            cmd.Parameters.Add("@Hasta", SqlDbType.Date).Value = p.HastaExclusivo;
            cmd.Parameters.Add("@Texto", SqlDbType.NVarChar, 4000).Value = (object)p.Texto ?? DBNull.Value;
            cmd.Parameters.Add("@Maximo", SqlDbType.Int).Value = MaxFilas;
        }, Fila);
        return ArmarLista(sets);
    }

    // { registro: {...}, tickets: [...] }. Inexistente o anulado: la base
    // lanza 51620 (404).
    public static Dictionary<string, object> Detalle(string actor, int incidenteId)
    {
        var sets = IncidentesQueries.Ejecutar("inc.usp_Historico_Detalle", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@IncidenteId", SqlDbType.Int).Value = incidenteId;
        }, Fila);
        return ArmarDetalle(sets);
    }

    public static Dictionary<string, object> ArmarLista(List<List<Dictionary<string, object>>> sets)
    {
        var filas = sets.Count > 0 ? sets[0] : new List<Dictionary<string, object>>();
        foreach (var f in filas) Proteger(f);
        return new Dictionary<string, object>
        {
            { "registros", filas },
            { "resumen", sets.Count > 1 && sets[1].Count > 0 ? sets[1][0] : new Dictionary<string, object>() },
        };
    }

    public static Dictionary<string, object> ArmarDetalle(List<List<Dictionary<string, object>>> sets)
    {
        if (sets.Count == 0 || sets[0].Count == 0) throw new IncidentesError(404, "NoEncontrado", "El registro no existe.");
        var registro = sets[0][0];
        var tickets = sets.Count > 1 ? sets[1] : new List<Dictionary<string, object>>();
        Proteger(registro);
        foreach (var t in tickets) Proteger(t);
        return new Dictionary<string, object> { { "registro", registro }, { "tickets", tickets } };
    }

    // Tapa toda la fila (tambien la lista: Tienda, Categoria... vienen del
    // Excel) y recorta lo que no cabria en el JSON. Una excepcion que no sea
    // de tiempo se propaga: el handler responde 500 sin datos.
    private static void Proteger(Dictionary<string, object> fila)
    {
        var sinRevisar = Tapar(fila);
        var recortados = new List<string>();
        foreach (var clave in new List<string>(fila.Keys))
        {
            var s = fila[clave] as string;
            if (s == null || s.Length <= MaxTextoCampo) continue;
            fila[clave] = s.Substring(0, MaxTextoCampo);
            recortados.Add(clave);
        }
        if (sinRevisar != null && sinRevisar.Count > 0) fila["SinRevisar"] = sinRevisar;
        if (recortados.Count > 0) fila["Recortados"] = recortados;
    }

    public static Dictionary<string, object> Fila(IDataRecord reader)
    {
        var fila = new Dictionary<string, object>();
        for (int i = 0; i < reader.FieldCount; i++) fila[reader.GetName(i)] = Valor(reader.GetValue(i));
        return fila;
    }

    public static object Valor(object valor)
    {
        if (valor == null || valor is DBNull) return null;
        if (valor is DateTime) return ((DateTime)valor).ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture);
        if (valor is TimeSpan) return ((TimeSpan)valor).ToString("hh\\:mm\\:ss", CultureInfo.InvariantCulture);
        return valor;
    }
}
