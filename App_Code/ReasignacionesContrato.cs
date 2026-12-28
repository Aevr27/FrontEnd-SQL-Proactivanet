// Contrato y calculos de la pestaña Reasignaciones. Parte PURA (sin SQL ni
// HTTP), probada en tools/tests/ReasignacionesContratoSmoke.cs. La lectura es
// de App_Code/ReasignacionesQueries.cs.
//
// POR QUE SE RECALCULA AQUI
//   dbo.usp_TicketEscalamiento_QA filtra por UN grupo y UN lider, y no por
//   servicio. Su result set 4 trae todos los tickets del periodo con categoria,
//   grupo y lider, asi que los multiselect se aplican sobre esas filas (como
//   hace QA con App_Code/QaFiltroOrg.cs) y KPI, Top 10 y distribucion se
//   recalculan de las MISMAS filas que ve la tabla. Las reglas son las del SP;
//   Verificar las compara con sus result sets 1 a 3 en cada consulta.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text.RegularExpressions;

public sealed class ReasignacionesSolicitudInvalida : Exception
{
    public ReasignacionesSolicitudInvalida(string mensaje) : base(mensaje) { }
}

// El SP ya no devuelve lo que el calculo necesita. Se falla en vez de pintar
// cifras falsas; el mensaje es apto para el navegador.
public sealed class ReasignacionesContratoRoto : Exception
{
    public ReasignacionesContratoRoto(string mensaje) : base(mensaje) { }
}

public sealed class ReasignacionesFiltro
{
    private readonly HashSet<string> _c1;
    private readonly HashSet<string> _grupos;
    private readonly HashSet<string> _lideres;

    // Listas separadas por comas, como en QA, QARE y Backlog. Vacia = sin filtro.
    public ReasignacionesFiltro(string c1, string grupos, string lideres)
    {
        _c1 = Conjunto(c1);
        _grupos = Conjunto(grupos);
        _lideres = Conjunto(lideres);
    }

    private static HashSet<string> Conjunto(string lista)
    {
        return new HashSet<string>(QaFiltroOrg.Partir(lista), StringComparer.OrdinalIgnoreCase);
    }

    public bool Coincide(Dictionary<string, object> fila)
    {
        if (_c1.Count > 0 && !_c1.Contains(QaFiltroOrg.C1Etiqueta(ReasignacionesContrato.Texto(fila, "Categoria"))))
            return false;
        if (_grupos.Count > 0 && !_grupos.Contains(ReasignacionesContrato.Clave(fila, "GrupoResolutor")))
            return false;
        if (_lideres.Count > 0)
        {
            // La columna que muestra la tabla, no CatLiderGrupo: el filtro y lo
            // que se ve no pueden discrepar.
            var lider = ReasignacionesContrato.Clave(fila, "LiderResolutor").Trim(' ');
            if (!_lideres.Contains(lider.Length == 0 ? QaFiltroOrg.SinTorre : lider)) return false;
        }
        return true;
    }
}

public static class ReasignacionesContrato
{
    public const string SpTablero = "dbo.usp_TicketEscalamiento_QA";
    public const string SpDetalle = "dbo.usp_TicketEscalamiento_Detalle";

    // Solo para el Top 10 del SP, que ordena por porcentaje (ver CategoriasDelSp).
    public const int MinimoTickets = 5;
    public const int TopeCategorias = 10;

    // Sin estas no se puede filtrar ni calcular.
    private static readonly string[] ColumnasCalculo =
    {
        "CodigoTicket", "Categoria", "GrupoResolutor", "LiderResolutor", "CambiosGrupo",
        "Regresos", "EstadoSLA",
    };

    private static readonly string[] ColumnasTabla =
    {
        "Estado", "Prioridad", "FechaFirmaSolucion", "TotalMovimientos",
        "GrupoInicial", "GrupoFinal",
    };

    // ---------------------------------------------------------- peticion

    // Mismas reglas de fechas que Tecnicos: 15 dias por omision, tope de 93.
    public static void Rango(string textoInicio, string textoFin, DateTime hoy, out DateTime inicio, out DateTime fin)
    {
        try { TecnicosContrato.Rango(textoInicio, textoFin, hoy, out inicio, out fin); }
        catch (TecnicosSolicitudInvalida ex) { throw new ReasignacionesSolicitudInvalida(ex.Message); }
    }

    // Holgado a proposito: los prefijos cambian (INC, REQ, S2L...). El valor
    // viaja como parametro; esto solo descarta lo que no puede ser un codigo.
    private static readonly Regex FormaCodigo = new Regex("^[A-Za-z0-9][A-Za-z0-9 ._/-]{0,99}\\z", RegexOptions.CultureInvariant);

    public static string Codigo(string valor)
    {
        var codigo = (valor ?? "").Trim();
        if (!FormaCodigo.IsMatch(codigo))
            throw new ReasignacionesSolicitudInvalida("Parametro 'ticket' invalido: se espera un codigo como INC 2026-000001.");
        return codigo;
    }

    // ---------------------------------------------------------- tablero

    /* Los KPI de retorno y SLA se agregaron al SP el 2026-12-28 y solo se vio su
       resultado, no el cuerpo: pueden venir en el result set 1 o en uno propio.
       Si es propio, se une al 1 para que los demas conserven su posicion. */
    public static void UnirKpis(List<List<Dictionary<string, object>>> sets)
    {
        for (int i = 1; i < sets.Count; i++)
        {
            if (sets[i].Count != 1 || !sets[i][0].ContainsKey("TicketsConRetornoGrupo")) continue;
            if (sets[0].Count == 0) sets[0].Add(new Dictionary<string, object>());
            foreach (var par in sets[i][0]) sets[0][0][par.Key] = par.Value;
            sets.RemoveAt(i);
            return;
        }
    }

    // Las filas de la tabla (result set 4), o ReasignacionesContratoRoto.
    public static List<Dictionary<string, object>> Tickets(List<List<Dictionary<string, object>>> sets, List<string> avisos)
    {
        if (sets == null || sets.Count < 4)
            throw new ReasignacionesContratoRoto(SpTablero + " devolvio " +
                Entero(sets == null ? 0 : sets.Count) + " result sets; se esperaban 4.");
        var filas = sets[3];
        if (filas.Count == 0) return filas;
        foreach (var col in ColumnasCalculo)
            if (!filas[0].ContainsKey(col))
                throw new ReasignacionesContratoRoto(SpTablero + " no devolvio la columna '" + col + "'.");
        foreach (var col in ColumnasTabla)
            if (!filas[0].ContainsKey(col)) avisos.Add(SpTablero + " no devolvio la columna '" + col + "'.");
        return filas;
    }

    public static List<Dictionary<string, object>> Filtrar(List<Dictionary<string, object>> filas, ReasignacionesFiltro filtro)
    {
        return filas.FindAll(filtro.Coincide);
    }

    public static Dictionary<string, object> Kpi(List<Dictionary<string, object>> filas)
    {
        int reasignados = 0, retorno = 0, evaluables = 0, fuera = 0;
        foreach (var f in filas)
        {
            if ((Numero(f, "Regresos") ?? 0) >= 1) retorno++;
            if (Cambios(f) < 1) continue;
            reasignados++;
            var sla = Clave(f, "EstadoSLA");
            if (!string.Equals(sla, "No evaluable", StringComparison.OrdinalIgnoreCase)) evaluables++;
            if (string.Equals(sla, "Fuera SLA", StringComparison.OrdinalIgnoreCase)) fuera++;
        }
        return new Dictionary<string, object>
        {
            { "ResueltosConHistorialCompleto", filas.Count },
            { "TicketsReasignados", reasignados },
            { "PorcentajeTicketsReasignados", Porcentaje(reasignados, filas.Count) },
            { "TicketsConRetornoGrupo", retorno },
            { "ReasignadosEvaluablesSLA", evaluables },
            { "ReasignadosFueraSLA", fuera },
            { "PorcentajeReasignadosFueraSLA", Porcentaje(fuera, evaluables) },
        };
    }

    private sealed class Cuenta
    {
        public object Categoria;
        public int Total;
        public int Reasignados;
    }

    /* El Top 10 de la grafica: por NUMERO de tickets reasignados, no por
       porcentaje como el SP. Con porcentaje llenaban la grafica categorias
       chicas al 100 % (en 30 dias, 168 de los 3,457 reasignados). */
    public static List<Dictionary<string, object>> Categorias(List<Dictionary<string, object>> filas)
    {
        return Top(filas, c => c.Reasignados > 0, (a, b) =>
        {
            int r = b.Reasignados.CompareTo(a.Reasignados);
            return r != 0 ? r : PorPorcentaje(a, b);
        });
    }

    // El result set 2 tal como lo calcula el SP: solo para Verificar.
    public static List<Dictionary<string, object>> CategoriasDelSp(List<Dictionary<string, object>> filas)
    {
        return Top(filas, c => c.Total >= MinimoTickets, PorPorcentaje);
    }

    // Porcentaje ya redondeado y volumen, como el SP, que no desempata mas: el
    // nombre evita que las barras cambien de lugar en cada refresco.
    private static int PorPorcentaje(Cuenta a, Cuenta b)
    {
        int r = Porcentaje(b.Reasignados, b.Total).Value.CompareTo(Porcentaje(a.Reasignados, a.Total).Value);
        if (r == 0) r = b.Total.CompareTo(a.Total);
        return r != 0 ? r : string.Compare(a.Categoria as string, b.Categoria as string, StringComparison.OrdinalIgnoreCase);
    }

    private static List<Dictionary<string, object>> Top(List<Dictionary<string, object>> filas, Predicate<Cuenta> entra, Comparison<Cuenta> orden)
    {
        var porClave = new Dictionary<string, Cuenta>(StringComparer.OrdinalIgnoreCase);
        foreach (var f in filas)
        {
            // GROUP BY separa NULL de cadena vacia.
            var clave = f["Categoria"] == null ? "\0" : Clave(f, "Categoria");
            Cuenta c;
            if (!porClave.TryGetValue(clave, out c)) porClave[clave] = c = new Cuenta { Categoria = f["Categoria"] };
            c.Total++;
            if (Cambios(f) >= 1) c.Reasignados++;
        }

        var lista = new List<Cuenta>();
        foreach (var c in porClave.Values) if (entra(c)) lista.Add(c);
        lista.Sort(orden);

        var salida = new List<Dictionary<string, object>>();
        for (int i = 0; i < lista.Count && i < TopeCategorias; i++)
        {
            salida.Add(new Dictionary<string, object>
            {
                { "Categoria", lista[i].Categoria },
                { "TicketsResueltos", lista[i].Total },
                { "TicketsReasignados", lista[i].Reasignados },
                { "PorcentajeTicketsReasignados", Porcentaje(lista[i].Reasignados, lista[i].Total) },
            });
        }
        return salida;
    }

    private static readonly string[] Rangos = { "0", "1", "2", "3", "4", "5+" };

    // Siempre los seis rangos: el SP omite los que no tienen tickets.
    public static List<Dictionary<string, object>> Distribucion(List<Dictionary<string, object>> filas)
    {
        var cuentas = new int[Rangos.Length];
        foreach (var f in filas) cuentas[Math.Min(Cambios(f), 5)]++;
        var salida = new List<Dictionary<string, object>>();
        for (int i = 0; i < Rangos.Length; i++)
            salida.Add(new Dictionary<string, object> { { "Rango", Rangos[i] }, { "Tickets", cuentas[i] } });
        return salida;
    }

    /* Recalcula SIN filtros y compara con lo que el SP calculo sobre las mismas
       filas. Si alguien cambia una regla del SP, el tablero lo dice en vez de
       seguir mostrando la regla vieja. */
    public static void Verificar(List<List<Dictionary<string, object>>> sets, List<string> avisos)
    {
        var filas = sets[3];
        var distintos = new List<string>();

        var kpi = Kpi(filas);
        var sp = sets[0].Count > 0 ? sets[0][0] : new Dictionary<string, object>();
        if (Numero(sp, "ResueltosConHistorialCompleto") != Numero(kpi, "ResueltosConHistorialCompleto") ||
            // SUM sobre cero filas es NULL.
            (Numero(sp, "TicketsReasignados") ?? 0) != Numero(kpi, "TicketsReasignados") ||
            Numero(sp, "PorcentajeTicketsReasignados") != Numero(kpi, "PorcentajeTicketsReasignados"))
            distintos.Add("KPI");
        if ((Numero(sp, "TicketsConRetornoGrupo") ?? 0) != Numero(kpi, "TicketsConRetornoGrupo"))
            distintos.Add("tickets con retorno de grupo");
        if ((Numero(sp, "ReasignadosEvaluablesSLA") ?? 0) != Numero(kpi, "ReasignadosEvaluablesSLA") ||
            (Numero(sp, "ReasignadosFueraSLA") ?? 0) != Numero(kpi, "ReasignadosFueraSLA") ||
            (Numero(sp, "PorcentajeReasignadosFueraSLA") ?? 0) != (Numero(kpi, "PorcentajeReasignadosFueraSLA") ?? 0))
            distintos.Add("reasignados fuera SLA");

        // Sin comparar nombres: con empates el SP puede elegir otra categoria.
        var cats = CategoriasDelSp(filas);
        bool iguales = sets[1].Count == cats.Count;
        for (int i = 0; iguales && i < cats.Count; i++)
            iguales = Numero(sets[1][i], "TicketsResueltos") == Numero(cats[i], "TicketsResueltos") &&
                      Numero(sets[1][i], "PorcentajeTicketsReasignados") == Numero(cats[i], "PorcentajeTicketsReasignados");
        if (!iguales) distintos.Add("Top 10");

        var conTickets = Distribucion(filas).FindAll(d => (int)d["Tickets"] > 0);
        iguales = sets[2].Count == conTickets.Count;
        for (int i = 0; iguales && i < conTickets.Count; i++)
            iguales = Numero(sets[2][i], "Tickets") == Numero(conTickets[i], "Tickets");
        if (!iguales) distintos.Add("distribuci\u00f3n");

        if (distintos.Count > 0)
            avisos.Add("El c\u00e1lculo del tablero no coincide con " + SpTablero + " en: " +
                       string.Join(", ", distintos) + ". Revisa si cambi\u00f3 el procedimiento.");
    }

    // ---------------------------------------------------------- detalle

    /* Agrega Clase y EsRegreso a cada movimiento. Devuelve false si los
       regresos derivados no suman los de SQL: entonces no se marca ninguno.

       Regreso = cambio de grupo cuyo destino ya aparecio, como origen o como
       destino, en un movimiento anterior. Se comprobo contra
       dbo.vw_TicketReasignaciones el 2026-12-22: 467,812 tickets, 0 diferencias.
       El SP no devuelve EsCambioGrupo; en esa misma revision solo Escalamiento y
       Reasignacion grupo lo tenian en 1. */
    public static bool MarcarMovimientos(List<Dictionary<string, object>> movimientos, Dictionary<string, object> resumen)
    {
        var visitados = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        int regresos = 0;
        foreach (var m in movimientos)
        {
            var clase = Clase(Clave(m, "TipoCambio"));
            var destino = Clave(m, "GrupoDestino");
            bool regreso = (clase == "grupo" || clase == "escalamiento") && destino.Length > 0 && visitados.Contains(destino);
            if (regreso) regresos++;
            m["Clase"] = clase;
            m["EsRegreso"] = regreso;
            var origen = Clave(m, "GrupoOrigen");
            if (origen.Length > 0) visitados.Add(origen);
            if (destino.Length > 0) visitados.Add(destino);
        }

        bool coincide = (Numero(resumen, "Regresos") ?? 0) == regresos;
        if (!coincide) foreach (var m in movimientos) m["EsRegreso"] = false;
        return coincide;
    }

    private static string Clase(string tipo)
    {
        switch (tipo.ToLowerInvariant())
        {
            case "asignacion inicial": return "inicial";
            case "reasignacion grupo": return "grupo";
            case "reasignacion tecnico": return "tecnico";
            case "escalamiento": return "escalamiento";
            default: return "otro";
        }
    }

    // ---------------------------------------------------------- celdas

    public static string Texto(Dictionary<string, object> fila, string columna)
    {
        object v;
        return fila != null && fila.TryGetValue(columna, out v) && v != null
            ? Convert.ToString(v, CultureInfo.InvariantCulture) : null;
    }

    // Para comparar como la base: el '=' de SQL ignora los espacios al final.
    public static string Clave(Dictionary<string, object> fila, string columna)
    {
        return (Texto(fila, columna) ?? "").TrimEnd(' ');
    }

    private static decimal? Numero(Dictionary<string, object> fila, string columna)
    {
        return TecnicosContrato.Numero(fila, columna);
    }

    private static int Cambios(Dictionary<string, object> fila)
    {
        return (int)Math.Max(0m, Numero(fila, "CambiosGrupo") ?? 0m);
    }

    // CAST(... AS DECIMAL(5,2)) redondea alejandose de cero, no al par.
    private static decimal? Porcentaje(int parte, int total)
    {
        if (total == 0) return null;
        return Math.Round(100m * parte / total, 2, MidpointRounding.AwayFromZero);
    }

    private static string Entero(int n) { return n.ToString(CultureInfo.InvariantCulture); }
}
