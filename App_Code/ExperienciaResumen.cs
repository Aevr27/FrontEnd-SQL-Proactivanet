// El resumen precalculado del volumen de Experiencia (dbo.ExpResumenDia por
// dia y categoria cruda): si se puede usar y como se lee. Lo crea y lo calcula
// sql/50_experiencia_resumen_volumen.sql, que NO esta aplicado; sin esos
// objetos, o con Experiencia.Resumen distinto de 1 (por omision 0), el sitio
// lee en vivo como siempre. El resumen solo puede hacer mas rapida la pestana:
// cualquier duda (no existe, sin permiso, otra version, otro sello) es "vivo".
//
// FRESCURA. usp_Exp_ResumenVigente compara, en cada peticion, el sello LIGERO
// (MAX(FechaUltimaCargaDW), COUNT_BIG(*), SUM(VersionFila)) contra el de la
// generacion, y las definiciones de las vistas contra las registradas. Detecta
// al momento: cargas del ETL, altas y bajas, cambios de vistas y funciones. NO
// detecta un UPDATE ajeno al ETL que no toque FechaUltimaCargaDW ni VersionFila:
// ese lo detecta la firma SHA2 de usp_Exp_VerificarResumen / del siguiente
// calculo, que es cara y no corre en las peticiones.
//
// Las lecturas devuelven las mismas columnas que LECTURA_SLOT_CAT, la vista de
// mes y ConsultaTIaTI: lo demas de la pestana no se entera de donde vienen.
// Su equivalencia con las de en vivo la prueba
// el prototipo en LocalDB (fuera del repo; historial de git 8eb0059, Claude outputs/prototipo_resumen)
// y sql/diag/qa_resumen_volumen.sql (QA).

using System;
using System.Configuration;
using System.Data;
using System.Data.SqlClient;
using System.Globalization;

public static class ExperienciaResumen
{
    public const string LlaveActivo = "Experiencia.Resumen";

    // Sube cuando cambia que calcula o que guarda el resumen: una generacion de
    // otra version no se usa.
    public const int VersionCalculo = 3;

    // Prueba: reemplaza la lectura de Web.config (null = leer Web.config).
    internal static bool? ActivoForzado = null;

    public static bool Activo()
    {
        if (ActivoForzado.HasValue) return ActivoForzado.Value;
        try { return (ConfigurationManager.AppSettings[LlaveActivo] ?? "").Trim() == "1"; }
        catch (ConfigurationErrorsException) { return false; }
    }

    // La regla de TI a TI con la que se calculo una generacion tiene que ser la
    // que el sitio aplica hoy (TicketTIaTI). sql/50 aun calcula con la regla con
    // OAT ("servicio|%OAT%|permisos"): esas generaciones no coinciden y el
    // sitio lee en vivo hasta regenerar sql/50 con la regla sin OAT.
    public static string ReglaTi()
    {
        return TicketTIaTI.ServicioTI;
    }

    // El sello de la peticion. Con el resumen activo sale de usp_Exp_ResumenVigente,
    // que en la misma pasada por dbo.Tickets dice si hay generacion utilizable; si
    // el procedimiento falla, la de siempre (ExperienciaCache.LeerSello).
    public static ExperienciaCache.Sello LeerSello(SqlConnection cn)
    {
        if (!Activo())
        {
            var s = ExperienciaCache.LeerSello(cn);
            s.Razon = "apagado";
            return s;
        }
        try
        {
            using (var c = new SqlCommand("dbo.usp_Exp_ResumenVigente", cn))
            {
                c.CommandType = CommandType.StoredProcedure;
                c.CommandTimeout = 30;
                c.Parameters.Add("@VersionCalculo", SqlDbType.Int).Value = VersionCalculo;
                c.Parameters.Add("@ReglaTi", SqlDbType.NVarChar, 400).Value = ReglaTi();
                using (var rd = c.ExecuteReader())
                {
                    if (!rd.Read()) throw new InvalidOperationException("usp_Exp_ResumenVigente no devolvio filas");
                    var razon = Convert.ToString(rd["Razon"], CultureInfo.InvariantCulture);
                    return new ExperienciaCache.Sello
                    {
                        HoySql = Convert.ToDateTime(rd["HoySql"], CultureInfo.InvariantCulture),
                        Corte = rd["Corte"] is DBNull ? (DateTime?)null : Convert.ToDateTime(rd["Corte"], CultureInfo.InvariantCulture),
                        Tickets = Convert.ToInt64(rd["Tickets"], CultureInfo.InvariantCulture),
                        Versiones = rd["Versiones"] is DBNull ? (long?)null : Convert.ToInt64(rd["Versiones"], CultureInfo.InvariantCulture),
                        Generacion = razon == "ok" && !(rd["GeneracionId"] is DBNull) ? Convert.ToInt32(rd["GeneracionId"], CultureInfo.InvariantCulture) : (int?)null,
                        Razon = razon,
                        Puntero = rd["Puntero"] is DBNull ? (int?)null : Convert.ToInt32(rd["Puntero"], CultureInfo.InvariantCulture),
                    };
                }
            }
        }
        catch (Exception ex)
        {
            if (!(ex is SqlException || ex is InvalidOperationException || ex is IndexOutOfRangeException)) throw;
            if (EsTiempoAgotado(ex)) throw;
            // 2812: no existe (sin instalar o tras el rollback); 229: sin permiso.
            var s = ExperienciaCache.LeerSello(cn);
            s.Razon = ex is SqlException ? "error" + ((SqlException)ex).Number : "error";
            return s;
        }
    }

    // Recaer en la otra lectura tiene sentido cuando la primera no puede correr
    // (objeto que no existe, permiso, columna); no cuando la base esta lenta:
    // repetir con una lectura mas cara solo alarga la espera.
    public static bool EsTiempoAgotado(Exception ex)
    {
        var s = ex as SqlException;
        return s != null && s.Number == -2;
    }

    public static SqlCommand Comando(SqlConnection cn, string sql, int generacion, int anio)
    {
        var c = new SqlCommand(sql, cn) { CommandType = CommandType.Text, CommandTimeout = 60 };
        c.Parameters.Add("@g", SqlDbType.Int).Value = generacion;
        c.Parameters.Add("@anio", SqlDbType.Int).Value = anio;
        c.Parameters.Add("@ahoraUtc", SqlDbType.DateTime2).Value = DBNull.Value;
        return c;
    }

    // ---- lecturas. El SLOT se calcula al leer con la formula de vw_Tickets
    // (solo depende de la fecha): la medianoche no obliga a recalcular. @ahoraUtc
    // solo lo usan las pruebas (NULL = SYSUTCDATETIME() del servidor, como la vista).
    private const string SLOT_EXPR = "CONVERT(INT, FLOOR(DATEDIFF(DAY, d.Fecha, DATEADD(HOUR, -6, ISNULL(@ahoraUtc, SYSUTCDATETIME()))) / 30.0))";
    private const string DIA = "dbo.ExpResumenDia", CAT = "dbo.ExpResumenCategoria";

    private static string Desde(string dia, string cat, bool conGeneracion)
    {
        return "FROM " + dia + " AS d JOIN " + cat + " AS c ON c.CategoriaId = d.CategoriaId" +
               (conGeneracion ? " AND c.GeneracionId = d.GeneracionId" : "") + " ";
    }

    private static string Gen(bool conGeneracion) { return conGeneracion ? " AND d.GeneracionId = @g" : ""; }

    public static string Slot() { return LecturaSlot(DIA, CAT, true); }
    public static string Mes() { return LecturaMes(DIA, CAT, true); }
    public static string Ti() { return LecturaTi(DIA, CAT, true); }

    // Mismas filas, columnas y orden que LECTURA_SLOT_CAT. dia/cat y sin
    // generacion: el diagnostico de QA lee lo mismo desde #tablas.
    public static string LecturaSlot(string dia, string cat, bool conGeneracion)
    {
        return
            "SELECT Periodo = s.Slot, Llave = c.Llave, Inc = SUM(d.SlotInc), SorInc = SUM(d.SlotSorInc), " +
            "Pet = SUM(d.SlotPet), SorPet = SUM(d.SlotSorPet), Total = SUM(d.SlotTotal) " +
            Desde(dia, cat, conGeneracion) +
            "CROSS APPLY (SELECT Slot = " + SLOT_EXPR + ") AS s " +
            "WHERE d.SlotTotal > 0" + Gen(conGeneracion) + " " +
            "GROUP BY s.Slot, c.Llave ORDER BY Llave DESC, Periodo DESC";
    }

    // Mismas filas que vw_TBMesCAT WHERE Anio = @anio, sumadas por (Mes, [Categoria V2]).
    public static string LecturaMes(string dia, string cat, bool conGeneracion)
    {
        return
            "SELECT Periodo = MONTH(d.Fecha), Llave = c.Llave, Inc = SUM(d.MesInc), SorInc = SUM(d.MesSorInc), " +
            "Pet = SUM(d.MesPet), SorPet = SUM(d.MesSorPet), Total = SUM(d.MesTotal) " +
            Desde(dia, cat, conGeneracion) +
            "WHERE d.Fecha >= DATEFROMPARTS(@anio, 1, 1) AND d.Fecha < DATEFROMPARTS(@anio + 1, 1, 1)" + Gen(conGeneracion) + " " +
            "GROUP BY MONTH(d.Fecha), c.Llave";
    }

    // Mismas filas que ExperienciaQueries.ConsultaTIaTI (EsMes, Periodo, Llave, Ti).
    public static string LecturaTi(string dia, string cat, bool conGeneracion)
    {
        return
            "SELECT EsMes = GROUPING(g.Slot), Periodo = CASE WHEN GROUPING(g.Slot) = 0 THEN g.Slot ELSE g.Mes END, " +
            "Llave = g.Llave, Ti = SUM(g.Ti) " +
            "FROM (SELECT Slot = " + SLOT_EXPR + ", " +
            "             Mes = CASE WHEN d.Fecha >= DATEFROMPARTS(@anio, 1, 1) AND d.Fecha < DATEFROMPARTS(@anio + 1, 1, 1) THEN MONTH(d.Fecha) END, " +
            "             Llave = c.Llave, " +
            "             Ti = CASE WHEN c.EsServicioTI = 1 THEN d.TiPet ELSE 0 END " +
            "      " + Desde(dia, cat, conGeneracion) +
            "      WHERE d.TiPet > 0" + Gen(conGeneracion) + ") AS g " +
            "GROUP BY GROUPING SETS ((g.Slot, g.Llave), (g.Mes, g.Llave)) " +
            "HAVING SUM(g.Ti) > 0 AND (GROUPING(g.Slot) = 0 OR g.Mes IS NOT NULL) " +
            "ORDER BY EsMes, Llave, Periodo";
    }
}
