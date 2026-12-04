// Requerimientos de TI a TI por categoria y periodo, para el boton "Sin TI a
// TI" de Experiencia (handlers/experiencia_ti.ashx). La regla: TicketTIaTI.
//
// Van aparte de experiencia.ashx a proposito: es otra pasada por los tickets
// y la pestana no la espera para pintar; experiencia.js la pide aparte.
//
// Mismas filas que el volumen: las de vw_TicketsSlotsBase / vw_TicketsMesBase
// (bases de vw_TBSlotCAT / vw_TBMesCAT), con la misma llave ([Categoria V2])
// y el mismo periodo. Por eso el navegador las puede restar categoria por
// categoria: cada ticket de TI a TI ya esta contado en el volumen de su
// categoria. Ver ConsultaTIaTI para como se lee sin pasar por esas vistas.
//
// C1 y C1&C2 se repliegan como el volumen (Replegar), asi que las llaves
// casan con las de "categorias" y "categorias_v2" del payload principal.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Globalization;

public static partial class ExperienciaQueries
{
    // Una lectura sobre toda la historia: holgura sobre el tiempo por omision,
    // que la pestana ya pinto sin ella.
    private const int TIMEOUT_TI_SEGUNDOS = 120;

    public static Dictionary<string, object> TIaTI(int anio)
    {
        return TIaTI(anio, DiagnosticoTiempos.Apagado);
    }

    // Lo mismo, midiendo en diag (Server-Timing de experiencia_ti.ashx):
    // cn_open, ti_sello, ti_exec/ti_read (o ti_res_*, ti_orig_*) y ti_armar.
    // Con diag no se usa la cache (ExperienciaCache): se mide la lectura de verdad.
    public static Dictionary<string, object> TIaTI(int anio, DiagnosticoTiempos diag)
    {
        if (diag == null) diag = DiagnosticoTiempos.Apagado;
        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        {
            using (diag.Medir("cn_open")) cn.Open();
            ExperienciaCache.Sello sello;
            using (diag.Medir("ti_sello")) sello = ExperienciaResumen.LeerSello(cn);
            var r = ExperienciaCache.Obtener(
                "ti|" + anio.ToString(CultureInfo.InvariantCulture) + "|" + sello.Llave(),
                diag.Activo,
                () => CalcularTIaTI(cn, anio, sello.Generacion, diag));
            ExperienciaCache.Anunciar("exp_fuente", r.Fuente);
            ExperienciaCache.Anunciar("exp_resumen", sello.Razon);
            return r.Salida;
        }
    }

    // Lo que guarda la cache: el payload y de donde salieron sus filas (ver
    // LeerVolumenPrincipal); la fuente no viaja en el JSON.
    private sealed class TiLeido
    {
        public Dictionary<string, object> Salida;
        public string Fuente;
    }

    private static TiLeido CalcularTIaTI(SqlConnection cn, int anio, int? generacion, DiagnosticoTiempos diag)
    {
        List<Volumen> slot, mes;
        string fuente = LeerTIaTIPrincipal(cn, anio, generacion, diag, out slot, out mes);

        var tArmar = diag.Medir("ti_armar");
        var regla = new Dictionary<string, object>();
        regla["servicio_ti"] = TicketTIaTI.ServicioTI;
        regla["cliente"] = TicketTIaTI.ClienteOAT;
        regla["permisos"] = TicketTIaTI.ServicioPermisos;

        var salida = new Dictionary<string, object>();
        salida["anio"] = anio;
        salida["regla"] = regla;
        salida["categorias"] = SeriesTIaTI(Unir(Replegar(slot, true), Replegar(slot, false)),
                                           Unir(Replegar(mes, true), Replegar(mes, false)));
        salida["categorias_v2"] = SeriesTIaTI(slot, mes);
        tArmar.Dispose();
        return new TiLeido { Salida = salida, Fuente = fuente };
    }

    // Como LeerVolumenPrincipal: resumen, si no la lectura de una pasada, y si
    // esa esta apagada (Experiencia.TiUnaPasada = 0) o no puede correr, las dos
    // de antes (ConsultaTIaTIOriginal). Las tres dan las mismas filas.
    private static string LeerTIaTIPrincipal(SqlConnection cn, int anio, int? generacion, DiagnosticoTiempos diag,
                                             out List<Volumen> slot, out List<Volumen> mes)
    {
        string tras = "";
        if (generacion.HasValue)
        {
            try
            {
                slot = new List<Volumen>(); mes = new List<Volumen>();
                using (var cmd = ExperienciaResumen.Comando(cn, ExperienciaResumen.Ti(), generacion.Value, anio))
                    LeerFilasTIaTI(cmd, diag, "ti_res", slot, mes);
                return "resumen";
            }
            catch (SqlException ex)
            {
                if (ExperienciaResumen.EsTiempoAgotado(ex)) throw;
                tras = "-tras-error" + ex.Number.ToString(CultureInfo.InvariantCulture);
            }
        }
        if (Interruptor(LLAVE_TI_UNA_PASADA, TiUnaPasadaForzada))
        {
            try
            {
                LeerTIaTIMedido(cn, anio, diag, out slot, out mes);
                return "una-pasada" + tras;
            }
            catch (SqlException ex)
            {
                if (ExperienciaResumen.EsTiempoAgotado(ex)) throw;
                tras = "-tras-error" + ex.Number.ToString(CultureInfo.InvariantCulture);
            }
        }
        slot = LeerTIaTIOriginal(cn, false, 0, diag);
        mes = LeerTIaTIOriginal(cn, true, anio, diag);
        return "original" + tras;
    }

    // LA LECTURA TI A TI, EN UNA PASADA
    // ---------------------------------
    // Da lo mismo que, por separado,
    //   SELECT Slot, CategoriaV2, ... FROM vw_TicketsSlotsBase JOIN dbo.Tickets
    //   SELECT Mes,  CategoriaV2, ... FROM vw_TicketsMesBase   JOIN dbo.Tickets WHERE Anio = @anio
    // con la clase de TicketTIaTI.Clase, pero barre dbo.vw_Tickets UNA vez
    // (antes: dos barridos de la vista base mas el JOIN de vuelta a
    // dbo.Tickets) y llama a fn_CategoriaC1, que no es inlineable, una vez por
    // grupo y no por ticket. Por que da lo mismo:
    //   - solo una Peticion de Servicio puede ser de TI a TI, asi que filtrar
    //     el tipo en el WHERE no quita a nadie. Con ese tipo, la exclusion
    //     SorIA de las dos vistas base nunca aplica, y Slot no es NULL cuando
    //     FechaRegistro no lo es (vw_Tickets lo deriva de ella);
    //   - Cliente y Tienda vienen en vw_Tickets (t.*): son las de dbo.Tickets
    //     del mismo ticket, sin JOIN;
    //   - el C1 es funcion de la categoria: por (periodo, categoria cruda
    //     exacta -BIN2-) se cuentan las peticiones (Pet) y las que cumplen la
    //     parte de cliente y tienda (PetOat). Si el C1 es S-Servicios TI son
    //     todas; si no, las PetOat; y son de permisos solo si el C1 es ese.
    //     Dos crudos iguales en BIN2 solo difieren en espacios al final, que
    //     fn_CategoriaC1 y fn_NormalizaCategoria recortan (como LECTURA_SLOT_CAT);
    //   - un mismo grupo alimenta el SLOT y, si es del año, el mes: GROUPING
    //     SETS los separa sobre el agregado chico, no sobre los tickets.
    // ACOPLAMIENTO: repite la condicion de tipo de TicketTIaTI.Clase y los
    // WHERE de las dos vistas base. En QA (2026-12-03) dio las mismas 3,970
    // filas que ConsultaTIaTIOriginal (sql/diag/qa_equivalencia_ti_a_ti.sql, P1).
    // Si cambian las vistas o la regla, hay que cambiar esto y volver a correr
    // ese script.
    public static string ConsultaTIaTI(SqlCommand cmd)
    {
        TicketTIaTI.Parametros(cmd);
        return
            "SELECT EsMes = GROUPING(g.Slot), " +
            "       Periodo = CASE WHEN GROUPING(g.Slot) = 0 THEN g.Slot ELSE g.Mes END, " +
            "       Llave = g.Llave, Ti = SUM(g.Ti), TiPermisos = SUM(g.TiPermisos) " +
            "FROM (SELECT c.Slot, c.Mes, Llave = dbo.fn_NormalizaCategoria(c.Categoria COLLATE DATABASE_DEFAULT), " +
            "             Ti = CASE WHEN k.C1 = @TiServicio THEN c.Pet ELSE c.PetOat END, " +
            "             TiPermisos = CASE WHEN k.C1 = @TiPermisos THEN c.PetOat ELSE 0 END " +
            "      FROM (SELECT t.Slot, " +
            "                   Mes = CASE WHEN YEAR(t.FechaRegistro) = @anio THEN MONTH(t.FechaRegistro) END, " +
            "                   Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2, " +
            "                   Pet = COUNT_BIG(*), " +
            "                   PetOat = SUM(CASE WHEN " + TicketTIaTI.EsDeClienteSinTienda("t.Cliente", "t.Tienda") +
            " THEN 1 ELSE 0 END) " +
            "            FROM dbo.vw_Tickets AS t " +
            "            WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL " +
            "              AND " + TicketTIaTI.EsPeticion("t.Tipo") + " " +
            "            GROUP BY t.Slot, CASE WHEN YEAR(t.FechaRegistro) = @anio THEN MONTH(t.FechaRegistro) END, " +
            "                     CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS c " +
            "      CROSS APPLY (SELECT C1 = LTRIM(RTRIM(dbo.fn_CategoriaC1(c.Categoria COLLATE DATABASE_DEFAULT))) " +
            "                               COLLATE Latin1_General_CI_AI) AS k) AS g " +
            "GROUP BY GROUPING SETS ((g.Slot, g.Llave), (g.Mes, g.Llave)) " +
            "HAVING SUM(g.Ti) > 0 AND (GROUPING(g.Slot) = 0 OR g.Mes IS NOT NULL) " +
            "ORDER BY EsMes, Llave, Periodo";
    }

    // LA LECTURA DE ANTES (respaldo): una por SLOT y otra por mes, sobre las
    // vistas base con el JOIN a dbo.Tickets por Cliente y Tienda (CodigoTicket es
    // su llave: el JOIN no multiplica filas). Texto sin cambios desde antes de la
    // lectura de una pasada.
    public static string ConsultaTIaTIOriginal(SqlCommand cmd, bool porMes)
    {
        string clase = TicketTIaTI.Clase(cmd, "b.TipoTicket", "b.C1", "t.Cliente", "t.Tienda");
        string periodo = porMes ? "b.Mes" : "b.Slot";
        return
            "SELECT Periodo = " + periodo + ", Llave = b.CategoriaV2, Ti = COUNT_BIG(*), " +
            "       TiPermisos = SUM(CASE WHEN x.Clase = " + TicketTIaTI.EsDePermisos + " THEN 1 ELSE 0 END) " +
            "FROM " + (porMes ? "dbo.vw_TicketsMesBase" : "dbo.vw_TicketsSlotsBase") + " AS b " +
            "INNER JOIN dbo.Tickets AS t ON t.CodigoTicket = b.CodigoTicket " +
            "CROSS APPLY (SELECT Clase = " + clase + ") AS x " +
            "WHERE x.Clase <> " + TicketTIaTI.NoEs + (porMes ? " AND b.Anio = @anio" : "") + " " +
            "GROUP BY " + periodo + ", b.CategoriaV2";
    }

    private static List<Volumen> LeerTIaTIOriginal(SqlConnection cn, bool porMes, int anio, DiagnosticoTiempos diag)
    {
        var filas = new List<Volumen>();
        using (var cmd = new SqlCommand())
        {
            cmd.Connection = cn;
            cmd.CommandType = CommandType.Text;
            cmd.CommandTimeout = TIMEOUT_TI_SEGUNDOS;
            cmd.CommandText = ConsultaTIaTIOriginal(cmd, porMes);
            if (porMes) cmd.Parameters.Add("@anio", SqlDbType.Int).Value = anio;
            LeerFilasTIaTI(cmd, diag, porMes ? "ti_orig_mes" : "ti_orig_slot", filas, null);
        }
        return filas;
    }

    // La mitad que pide quien llama (SLOT o mes) de la lectura de una pasada.
    // Nombre y firma fijos: TiATiSqlLocalDbSmoke la busca por reflexion.
    private static List<Volumen> LeerTIaTI(SqlConnection cn, bool porMes, int anio)
    {
        List<Volumen> slot, mes;
        LeerTIaTIMedido(cn, anio, DiagnosticoTiempos.Apagado, out slot, out mes);
        return porMes ? mes : slot;
    }

    private static void LeerTIaTIMedido(SqlConnection cn, int anio, DiagnosticoTiempos diag,
                                        out List<Volumen> slot, out List<Volumen> mes)
    {
        slot = new List<Volumen>();
        mes = new List<Volumen>();
        using (var cmd = new SqlCommand())
        {
            cmd.Connection = cn;
            cmd.CommandType = CommandType.Text;
            cmd.CommandTimeout = TIMEOUT_TI_SEGUNDOS;
            cmd.CommandText = ConsultaTIaTI(cmd);
            cmd.CommandText = SqlTiUnaPasadaForzado ?? cmd.CommandText;
            cmd.Parameters.Add("@anio", SqlDbType.Int).Value = anio;
            LeerFilasTIaTI(cmd, diag, "ti", slot, mes);
        }
    }

    // Filas (Periodo, Llave, Ti, TiPermisos); con mes distinto de null, antes va
    // EsMes y reparte (una pasada y resumen). Como LeerVolumen: sin periodo o
    // sin categoria no hay fila de volumen de la cual restar.
    private static void LeerFilasTIaTI(SqlCommand cmd, DiagnosticoTiempos diag, string prefijo,
                                       List<Volumen> slot, List<Volumen> mes)
    {
        int k = mes != null ? 1 : 0;
        var tExec = diag.Medir(prefijo + "_exec");
        using (var rd = cmd.ExecuteReader())
        using (var tRead = AbrirLectura(tExec, diag, prefijo + "_read"))
        {
            int n = 0;
            while (rd.Read())
            {
                if (rd.IsDBNull(k) || rd.IsDBNull(k + 1)) continue;
                (mes != null && Convert.ToInt32(rd.GetValue(0), CultureInfo.InvariantCulture) == 1 ? mes : slot).Add(new Volumen
                {
                    Periodo = Convert.ToInt32(rd.GetValue(k), CultureInfo.InvariantCulture),
                    Llave = Convert.ToString(rd.GetValue(k + 1)),
                    Ti = Entero(rd.GetValue(k + 2)),
                    TiPermisos = Entero(rd.GetValue(k + 3)),
                });
                n++;
            }
            tRead.Filas(n);
        }
    }

    // C1 y C1&C2 van en el mismo mapa, como en "categorias": las llaves no
    // chocan (un C1 no empieza con "/", un C1&C2 si).
    private static List<Volumen> Unir(List<Volumen> a, List<Volumen> b)
    {
        var salida = new List<Volumen>(a);
        salida.AddRange(b);
        return salida;
    }

    // categoria -> {slot, mes, permisos_slot, permisos_mes}, solo las que
    // tienen alguno: las demas no restan nada y no viajan.
    private static Dictionary<string, object> SeriesTIaTI(List<Volumen> slot, List<Volumen> mes)
    {
        var series = new Dictionary<string, Dictionary<string, Dictionary<int, int>>>(StringComparer.Ordinal);
        Poner(series, slot, "slot", "permisos_slot");
        Poner(series, mes, "mes", "permisos_mes");

        var salida = new Dictionary<string, object>(StringComparer.Ordinal);
        foreach (var kv in series)
        {
            var c = new Dictionary<string, object>();
            foreach (var nombre in new[] { "slot", "mes", "permisos_slot", "permisos_mes" })
            {
                Dictionary<int, int> serie;
                c[nombre] = Mapa(kv.Value.TryGetValue(nombre, out serie) ? serie : new Dictionary<int, int>());
            }
            salida[kv.Key] = c;
        }
        return salida;
    }

    private static void Poner(Dictionary<string, Dictionary<string, Dictionary<int, int>>> series,
                              List<Volumen> filas, string total, string permisos)
    {
        foreach (var v in filas)
        {
            if (string.IsNullOrEmpty(v.Llave) || v.Ti <= 0) continue;
            Dictionary<string, Dictionary<int, int>> c;
            if (!series.TryGetValue(v.Llave, out c))
            {
                c = new Dictionary<string, Dictionary<int, int>>();
                series[v.Llave] = c;
            }
            Sumar(Serie(c, total), v.Periodo, v.Ti);
            if (v.TiPermisos > 0) Sumar(Serie(c, permisos), v.Periodo, v.TiPermisos);
        }
    }

    private static Dictionary<int, int> Serie(Dictionary<string, Dictionary<int, int>> c, string nombre)
    {
        Dictionary<int, int> serie;
        if (!c.TryGetValue(nombre, out serie))
        {
            serie = new Dictionary<int, int>();
            c[nombre] = serie;
        }
        return serie;
    }
}
