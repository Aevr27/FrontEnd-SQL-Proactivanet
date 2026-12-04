// ResumenSql.cs - PROTOTIPO (no esta en App_Code): el SQL que CALCULA el resumen
// precalculado de Experiencia y su DDL. Las lecturas del sitio viven en
// App_Code/ExperienciaResumen.cs. Un solo lugar para el texto que usan
//   - sql/50_experiencia_resumen_volumen.sql (generado: tablas, funciones y procedimientos),
//   - sql/diag/qa_sello_sha2.sql (generado: medicion de solo lectura en QA),
//   - el arnes de LocalDB.
//
// GRANO: (dia de FechaRegistro, categoria cruda exacta BIN2). El SLOT se calcula
// al LEER (ExperienciaResumen): la medianoche no obliga a recalcular.
//
// UNA agregacion alimenta las cuatro salidas:
//   Slot*  = filas que pasan el WHERE de vw_TicketsSlotsBase (EnSlot), tipos de vw_TBSlotCAT
//   Mes*   = las filas del WHERE de vw_TicketsMesBase: con fecha y sin las SorIA de
//            'Desk, Smart' no rechazadas (Estado NULL tambien queda fuera, como
//            en la vista). Ese WHERE filtra TODO el calculo; el de SLOT ya lo
//            incluye, asi que EnSlot no cambia. Tipos de vw_TBMesCAT
//   TiPet / TiPetOat = las peticiones / las que cumplen cliente y tienda
//            (TicketTIaTI); el C1 se resuelve por categoria (ExpResumenCategoria).
// ACOPLAMIENTO: copia condiciones de LECTURA_SLOT_CAT, de las vistas de mes y de
// TicketTIaTI. Lo protege ExpResumenDefinicion (hash de cada objeto del que
// depende) + VersionCalculo + ReglaTi: si cambia algo, el resumen no se publica
// ni se usa (ver usp_Exp_ResumenVigente).
using System;
using System.Text;

public static class ResumenSql
{
    public static int VersionCalculo { get { return ExperienciaResumen.VersionCalculo; } }
    public static string ReglaTi() { return ExperienciaResumen.ReglaTi(); }

    // Objetos cuya definicion fija el resultado (del resumen y de la ruta en vivo)
    // o su frescura.
    public static readonly string[] Definiciones = {
        "dbo.vw_Tickets", "dbo.vw_TicketsSlotsBase", "dbo.vw_TicketsMesBase", "dbo.vw_TBSlotCAT", "dbo.vw_TBMesCAT",
        "dbo.fn_NormalizaCategoria", "dbo.fn_CategoriaC1", "dbo.fn_TicketAplica",
        "dbo.fn_Exp_SelloLigero", "dbo.fn_Exp_FirmaTickets", "dbo.usp_Exp_CalcularResumenVolumen" };

    // ---- calculo: (dia, categoria cruda) -> 12 conteos. Usa @TiServicio, @TiCliente, @TiPermisos ----
    public static string CalculoDia()
    {
        string pet = TicketTIaTI.EsPeticion("t.Tipo");
        string oat = TicketTIaTI.EsDeClienteSinTienda("t.Cliente", "t.Tienda");
        return
            "SELECT f.Fecha, f.Categoria,\n" +
            "       SlotInc    = SUM(CASE WHEN s.EnSlot = 1 AND x.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END),\n" +
            "       SlotSorInc = SUM(CASE WHEN s.EnSlot = 1 AND x.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END),\n" +
            "       SlotPet    = SUM(CASE WHEN s.EnSlot = 1 AND x.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END),\n" +
            "       SlotSorPet = SUM(CASE WHEN s.EnSlot = 1 AND x.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END),\n" +
            "       SlotTotal  = SUM(s.EnSlot),\n" +
            "       MesInc     = SUM(CASE WHEN x.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END),\n" +
            "       MesSorInc  = SUM(CASE WHEN x.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END),\n" +
            "       MesPet     = SUM(CASE WHEN x.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END),\n" +
            "       MesSorPet  = SUM(CASE WHEN x.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END),\n" +
            "       MesTotal   = COUNT(*),\n" +
            "       TiPet      = SUM(CASE WHEN " + pet + " THEN 1 ELSE 0 END),\n" +
            "       TiPetOat   = SUM(CASE WHEN " + pet + " AND " + oat + " THEN 1 ELSE 0 END)\n" +
            "FROM dbo.vw_Tickets AS t\n" +
            "CROSS APPLY (SELECT Fecha = CONVERT(DATE, t.FechaRegistro),\n" +
            "                    Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS f\n" +
            "CROSS APPLY (SELECT TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo')) AS x\n" +
            "CROSS APPLY (SELECT EnSlot = CASE WHEN t.Slot IS NOT NULL\n" +
            "                                   AND NOT (t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes')\n" +
            "                                            AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart'\n" +
            "                                            AND t.Estado <> 'Rechazada') THEN 1 ELSE 0 END) AS s\n" +
            "WHERE t.FechaRegistro IS NOT NULL\n" +
            "  AND NOT (t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes')\n" +
            "           AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart'\n" +
            "           AND t.Estado <> 'Rechazada')\n" +
            "GROUP BY f.Fecha, f.Categoria";
    }

    // ---- categorias: llave y C1 una vez por categoria cruda de @origen ----
    public static string CalculoCategorias(string origen)
    {
        return
            "SELECT CategoriaId = CONVERT(INT, ROW_NUMBER() OVER (ORDER BY d.Categoria)), d.Categoria,\n" +
            "       Llave = dbo.fn_NormalizaCategoria(d.Categoria COLLATE DATABASE_DEFAULT),\n" +
            "       EsServicioTI = CONVERT(BIT, CASE WHEN k.C1 = @TiServicio THEN 1 ELSE 0 END),\n" +
            "       EsPermisos = CONVERT(BIT, CASE WHEN k.C1 = @TiPermisos THEN 1 ELSE 0 END)\n" +
            "FROM (SELECT DISTINCT Categoria FROM " + origen + ") AS d\n" +
            "CROSS APPLY (SELECT C1 = LTRIM(RTRIM(dbo.fn_CategoriaC1(d.Categoria COLLATE DATABASE_DEFAULT))) COLLATE Latin1_General_CI_AI) AS k";
    }

    // ---- sello LIGERO: lo que pregunta el sitio en cada peticion (un barrido sin
    // calculo por fila). Corte y Versiones los mueve el upsert del ETL; Tickets,
    // altas y bajas. NO ve un UPDATE que no toque FechaUltimaCargaDW ni VersionFila.
    public static string SelloLigeroSelect()
    {
        return "SELECT Corte = MAX(t.FechaUltimaCargaDW), Tickets = COUNT_BIG(*), Versiones = SUM(CONVERT(BIGINT, t.VersionFila)) " +
               "FROM dbo.Tickets AS t";
    }

    // ---- FIRMA SHA2: cualquier cambio en una columna que llega a las salidas, lo
    // haga quien lo haga. Solo la calculan usp_Exp_CalcularResumenVolumen (antes y
    // despues de leer) y usp_Exp_VerificarResumen; nunca una peticion del sitio.
    //
    // Por fila: SHA2_256 de los BYTES de cada columna, con su largo delante en 2
    // bytes (0xFFFF si es NULL; ningun largo real llega ahi): sin separadores
    // ambiguos, NULL distinto de '', y mayusculas, acentos y espacios finales
    // cuentan. FechaRegistro va como 0x01 + sus 8 bytes, o 0x00 si es NULL. El
    // ticket va dentro del hash: intercambiar valores entre dos tickets cambia los
    // dos hashes. En binario y no en texto: ~13% menos CPU; SHA2_512 salio mas
    // lento (LocalDB). Lo caro es hashear ~400 bytes por ticket.
    // Agregado: SUMA exacta (DECIMAL(38,0); sin desborde hasta ~10^19 filas) de los
    // bytes 1-8 y 9-16 del hash como BIGINT: no depende del orden (sin ordenar 1M
    // filas) y un cambio se pierde solo si la suma de las diferencias da 0 en las
    // DOS mitades (~2^-128 para cambios que nadie busca a proposito).
    // Columnas: las que leen las vistas del volumen. Tienda es calculada (de
    // NotificadoPor). Grupo y TipoRelacion no cambian ningun conteo hoy, pero las
    // vistas base las exponen: entran para que un cambio de vista que las use no
    // quede ciego. Caducada (bit) entra por lo mismo: vw_TicketsMesBase la pasa a
    // dbo.fn_TicketAplica para su columna Aplica (S0 de qa_sello_sha2.sql en QA,
    // 2026-12-03). Hoy el sitio suma vw_TBMesCAT sobre todos los Aplica y el
    // calculo no la usa, pero el ETL la cambia sola (entra en HashFila) y otro
    // proceso tambien podria: sin ella en la firma, ese cambio no se veria.
    // Va como 0x01 + su byte, o 0x00 si es NULL.
    // Los VARBINARY(8000) concatenados se truncarian pasando 8,000 bytes: con los
    // tipos de QA (nvarchar de 100 a 500) una fila llega a ~4,700.
    static readonly string[] FIRMA_COLUMNAS_TEXTO = { "CodigoTicket", "Grupo", "Categoria", "TipoRelacion", "Estado", "FirmaSolucion", "Tipo", "Cliente", "Tienda" };

    public static string FirmaSha2Select()
    {
        var ser = new StringBuilder();
        foreach (var c in FIRMA_COLUMNAS_TEXTO)
        {
            if (ser.Length > 0) ser.Append("\n        + ");
            ser.Append("ISNULL(CONVERT(BINARY(2), DATALENGTH(t.").Append(c).Append(")) + CONVERT(VARBINARY(8000), t.").Append(c).Append("), 0xFFFF)");
            if (c == "CodigoTicket") ser.Append("\n        + ISNULL(0x01 + CONVERT(BINARY(8), t.FechaRegistro), 0x00)");
        }
        ser.Append("\n        + ISNULL(0x01 + CONVERT(BINARY(1), t.Caducada), 0x00)");
        return "SELECT Tickets = COUNT_BIG(*),\n" +
               "       FirmaA = SUM(CONVERT(DECIMAL(38, 0), CONVERT(BIGINT, SUBSTRING(h.H, 1, 8)))),\n" +
               "       FirmaB = SUM(CONVERT(DECIMAL(38, 0), CONVERT(BIGINT, SUBSTRING(h.H, 9, 8))))\n" +
               "FROM dbo.Tickets AS t\n" +
               "CROSS APPLY (SELECT H = HASHBYTES('SHA2_256',\n          " + ser + ")) AS h";
    }

    // La firma ANTERIOR (BINARY_CHECKSUM x multiplicador impar por ticket), solo
    // para compararla en el benchmark. Ya no la usa ningun objeto.
    public static string FirmaChecksumSelect()
    {
        return "SELECT Tickets = COUNT_BIG(*), " +
               "Firma = SUM(CONVERT(DECIMAL(38, 0), BINARY_CHECKSUM(t.CodigoTicket, t.FechaRegistro, t.Grupo, t.Categoria, t.TipoRelacion, t.Estado, t.FirmaSolucion, t.Tipo, t.Cliente, t.Tienda, t.Caducada)) " +
               "* (CONVERT(DECIMAL(38, 0), BINARY_CHECKSUM(t.CodigoTicket)) * 2 + 4294967297)) " +
               "FROM dbo.Tickets AS t";
    }

    // ---- DDL completo ----
    public static string Objetos()
    {
        var defs = new StringBuilder();
        for (int i = 0; i < Definiciones.Length; i++)
            defs.Append(i == 0 ? "" : ", ").Append("(N'").Append(Definiciones[i]).Append("')");

        return Plantilla.Objetos
            .Replace("__SELLO_LIGERO__", SelloLigeroSelect())
            .Replace("__FIRMA__", FirmaSha2Select())
            .Replace("__CALCULO_DIA__", Indentar(CalculoDia(), "        "))
            .Replace("__CALCULO_CAT__", Indentar(CalculoCategorias("#dia"), "        "))
            .Replace("__VERSION__", VersionCalculo.ToString())
            .Replace("__DEFINICIONES__", defs.ToString())
            .Replace("__REGLA_SERVICIO__", TicketTIaTI.ServicioTI)
            .Replace("__REGLA_CLIENTE__", "%" + TicketTIaTI.ClienteOAT + "%")
            .Replace("__REGLA_PERMISOS__", TicketTIaTI.ServicioPermisos);
    }

    static string Indentar(string s, string sangria)
    {
        return sangria + s.Replace("\n", "\n" + sangria);
    }
}
