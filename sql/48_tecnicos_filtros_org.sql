/* =========================================================================
   sql/48_tecnicos_filtros_org.sql - Filtros Servicio (C1) / Grupo / Lider en
   los cuatro SP de la pestaña Tecnicos.
   ROLLBACK: sql/48_tecnicos_filtros_org_rollback.sql

   ESTADO: PROPUESTA, NO EJECUTADA en ninguna base. Solo se comprobo la
   sintaxis de cada cuerpo (SET PARSEONLY en LocalDB, sin crear nada).
   Aplicarla en QA requiere el OK explicito del usuario y el de la autora de
   los SP (Daniela).

   POR QUE
     QARE filtra por Servicio (C1), Grupos y Lideres (sql/16). Los SP de
     Tecnicos solo aceptaban fechas (KPIs) o un @Grupo de un solo valor, asi
     que los bloques no podian filtrarse igual sin que las tarjetas dejaran
     de cuadrar con la tabla y el Pareto (PROPUESTA_qare_tecnicos.md 14.4,
     X4/X5).

   QUE CAMBIA (0 tablas, 0 datos, 0 catalogos, 0 reglas de clasificacion)
     1. CREATE FUNCTION dbo.tvf_QARE_CalidadCaptura(@C1, @Grupos, @Lideres):
        la vista con los tres filtros, con el criterio de tvf_CorreoQARE_Base.
        Sin JOIN: no puede duplicar filas.
     2. ALTER de los cuatro SP: agrega @C1 / @Grupos / @Lideres NVARCHAR(MAX)
        = NULL al final de sus parametros y cambia SOLO su
        FROM dbo.vw_QARE_CalidadCaptura por la funcion. Fechas, @Grupo,
        @FirmaSolucion, @Top, calculos, columnas y ORDER BY no cambian.
     El Detalle puede estar con o sin sql/47: el script conserva lo que haya.
     OJO: despues de sql/48, sql/47 y su rollback ya no reconocen el Detalle
     (su precondicion es el texto sin sql/48). Si se quiere sql/47, aplicarlo
     ANTES que este.

   PRECONDICION (si no se cumple, ROLLBACK y no toca nada)
     Hash SHA2_256 de OBJECT_DEFINITION sin espacios, tabuladores ni saltos
     de linea. Tecnicos y Patrones: el de los cuerpos leidos en QA el
     2026-11-27; KPIs y Detalle: el que dejo sql/46 (y sql/47).
     Antes (los de QA, Detalle con o sin sql/47):
       KPIs     0xEBAECA25172A93B09E4DA8A3258D9301E89C6A7EB1C888A562B8696AF4B3D3B1
       Tecnicos 0x4F5364AE7FAC3FD489F44EDD7679C65109112BB57228D8D7C97C4D7F1061F033
       Patrones 0x2473BF2D7DD50AA17B719F2A7DA025EF8A483433EF2F84F170B64FA8A16E9559
       Detalle  0x39AAF29386370C5BF87B2EE2843B4163907216C3809C501B0D5A8E8954FD3115  (sql/46)
                0xD7AC3BB0EA0DB1897F20BF73E702A70CD804E24438B8140BA7BF62D0112B2A47  (sql/46 + sql/47)
     Despues:
       KPIs     0xAEAC56FD01AC97228035430BE08EB898C21476AFFDF4F81C998E0D3FB6FFE3B2
       Tecnicos 0x4241A49CEDAD52D3AD521502BAA688F346E108633CDE4E03F35DD184F7828D54
       Patrones 0xC973D74C12C68920E9D53C56B5D3141E55CB35D21FFEEF095B4AFE0FA759959A
       Detalle  0x87A5A7B35EAC3A3E5BE6F3720ABE2F37E8DDE42B28A9F2DA5391062DDE8C233D  (desde sql/46)
                0xD335F78CF58BE0E0B61187D86CD9CC9AA813D422B349C3D9FCB80C1861A4F394  (desde sql/47)
       tvf      0x63A59F23396CE31C406A41D16AF37150664A456D3478A9EDAAEAA8864ADCE467
     Ademas: la funcion no debe existir y deben existir
     dbo.fn_CorreoBacklog_CategoriaC1, dbo.fn_CorreoBacklog_SplitList,
     dbo.CatLiderGrupo y dbo.tvf_CorreoQARE_Base (sql/16).

   COMPROBACIONES ANTES DEL COMMIT (si una falla, ROLLBACK de todo)
     Ventana: los 7 dias que terminan hoy (dia de Mexico).
     a. Sin filtros, KPIs, Tecnicos y Detalle devuelven EXACTAMENTE lo mismo
        que antes del cambio (EXCEPT en los dos sentidos + numero de filas).
     b. La funcion sin filtros (NULL y cadena vacia) tiene las mismas filas
        que la vista.
     c. Mismo criterio que QARE: para cada Lider, cada Servicio (C1) y cada
        Grupo de la ventana, los tickets de la funcion = los de
        dbo.tvf_CorreoQARE_Base con el mismo filtro.
     d. Combinaciones: dos lideres (union), C1 + Lider y C1 + Grupo + Lider
        dan lo mismo que tvf_CorreoQARE_Base.
     e. Con un filtro (el lider con mas tickets): KPIs.TicketsTotales =
        tickets distintos de la funcion = tickets distintos del Detalle; filas
        del Detalle = filas de la funcion (sin duplicar); suma de Tecnicos =
        la misma cuenta por firma sobre la funcion.
     Patrones no entra en a/e: sus tres result sets no caben en un
     INSERT ... EXEC. Se revisa despues a mano (ver la documentacion).

   COMO CORRERLO (SSMS, base Tickets_Proactivanet; Results to Text)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'48';
     y F5 sobre este archivo. Pegar la salida completa.
     Es UN lote: los cuerpos van por sp_executesql para que todo quede en una
     transaccion. Mientras esta abierta, la pestaña Tecnicos espera.

   PERMISOS: la funcion es de dbo como los SP y la vista; el encadenamiento
   de propietarios cubre la llamada. La cuenta del sitio no necesita nada.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'QarePrueba[_]%'
   AND (DB_NAME() <> N'Tickets_Proactivanet'
        OR ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'48')
BEGIN
    RAISERROR (N'Migracion 48 SIN APROBAR: solo corre en Tickets_Proactivanet con aprobar_migracion = 48 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

-- Cuerpos nuevos. Van por sp_executesql: el Detalle se elige segun tenga
-- o no sql/47, y asi todo el cambio queda en UNA transaccion.
DECLARE @ddl_tvf nvarchar(max) = N'CREATE FUNCTION dbo.tvf_QARE_CalidadCaptura
(
    @C1      NVARCHAR(MAX),
    @Grupos  NVARCHAR(MAX),
    @Lideres NVARCHAR(MAX)
)
RETURNS TABLE
AS
/* Fuente comun de los cuatro SP de Tecnicos (sql/48): dbo.vw_QARE_CalidadCaptura
   con los filtros Servicio (C1), Grupo y Lider del tablero, con el MISMO
   criterio que dbo.tvf_CorreoQARE_Base (sql/16), el de QARE y el Backlog:
     C1    = ISNULL(dbo.fn_CorreoBacklog_CategoriaC1(Categoria), N''Sin categoria'')
     Grupo = igualdad
     Lider = dbo.CatLiderGrupo por Grupo; sin lider = N''Sin Torre''
     lista = dbo.fn_CorreoBacklog_SplitList; NULL o vacio = sin filtro.
   Solo filtra, sin JOIN: el lider se resuelve con EXISTS, asi que una fila de
   la vista sale a lo mas una vez aunque CatLiderGrupo repitiera un Grupo.
   Las fechas NO van aqui: cada SP conserva las suyas (NULL = sin limite).
   Columnas: las de la vista en su orden. Si la vista cambia de columnas, esta
   funcion se vuelve a crear con ellas. */
RETURN
(
    SELECT v.CodigoTicket,
           v.FechaRegistroDia,
           v.FechaFirmaSolucion,
           v.FirmaSolucion,
           v.Grupo,
           v.Categoria,
           v.Validacion,
           v.Slot,
           v.QARe_DescripcionSolucion,
           v.SolucionNoDescriptiva,
           v.EstadoDescripcion,
           v.ClasificacionRespuesta,
           v.PatronSolucion,
           v.IdReglaPatron,
           v.FrasePatron,
           v.IdReglaCalidad,
           v.FraseCalidad,
           v.IdReglaClasificacion,
           v.FraseClasificacion,
           v.TipoClasificacionRespuesta,
           v.QARe_Causa,
           v.QARe_AplicaOtrosCasos,
           v.QARe_GenerarArticulo,
           v.QARe_VerificoClasificacion,
           v.QARe_TipoSolucion
    FROM dbo.vw_QARE_CalidadCaptura AS v
    WHERE (NULLIF(LTRIM(RTRIM(@C1)), N'''') IS NULL
           OR ISNULL(dbo.fn_CorreoBacklog_CategoriaC1(v.Categoria), N''Sin categoria'')
              IN (SELECT Valor FROM dbo.fn_CorreoBacklog_SplitList(@C1)))
      AND (NULLIF(LTRIM(RTRIM(@Grupos)), N'''') IS NULL
           OR v.Grupo IN (SELECT Valor FROM dbo.fn_CorreoBacklog_SplitList(@Grupos)))
      AND (NULLIF(LTRIM(RTRIM(@Lideres)), N'''') IS NULL
           OR EXISTS (SELECT 1
                      FROM dbo.CatLiderGrupo AS lg
                      WHERE lg.Grupo = v.Grupo
                        AND COALESCE(NULLIF(LTRIM(RTRIM(lg.Lider)), N''''), N''Sin Torre'')
                            IN (SELECT Valor FROM dbo.fn_CorreoBacklog_SplitList(@Lideres)))
           OR (NOT EXISTS (SELECT 1 FROM dbo.CatLiderGrupo AS lg WHERE lg.Grupo = v.Grupo)
               AND N''Sin Torre'' IN (SELECT Valor FROM dbo.fn_CorreoBacklog_SplitList(@Lideres))))
);
';
DECLARE @ddl_kpis nvarchar(max) = N'ALTER PROCEDURE dbo.usp_QARE_CalidadCaptura_KPIs
    @FechaInicio DATE = NULL,
    @FechaFin    DATE = NULL,
    -- Filtros del tablero (sql/48): Servicio (C1), Grupo y Lider como listas
    -- separadas por comas, con el criterio de los SP QARE. NULL o vacio = sin
    -- filtro: quien no los manda recibe exactamente lo mismo que antes.
    @C1      NVARCHAR(MAX) = NULL,
    @Grupos  NVARCHAR(MAX) = NULL,
    @Lideres NVARCHAR(MAX) = NULL
AS
BEGIN

    SET NOCOUNT ON;


    /* ============================================================
       VALIDACION DE PARAMETROS
       ============================================================ */

    IF @FechaInicio IS NOT NULL
       AND @FechaFin IS NOT NULL
       AND @FechaInicio > @FechaFin
    BEGIN

        THROW 50001,
              ''La FechaInicio no puede ser mayor que la FechaFin.'',
              1;

    END;


    SELECT

        /* =====================================================
           1. TOTAL DE TICKETS
           ===================================================== */

        COUNT(DISTINCT CodigoTicket)
            AS TicketsTotales,


        /* =====================================================
           2. SIN INFORMACION QARE

           La pregunta no tiene contenido.
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN EstadoDescripcion = ''SIN INFORMACION QARE''
                THEN CodigoTicket
            END
        ) AS TicketsSinInformacionQARE,


        /* =====================================================
           3. TICKETS EVALUADOS

           Todo ticket que sí tiene contenido QARE.
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN EstadoDescripcion <> ''SIN INFORMACION QARE''
                THEN CodigoTicket
            END
        ) AS TicketsEvaluados,


        /* =====================================================
           4. NO EVALUABLE

           Respuestas inválidas:
           NA, N/A, 0, símbolos, etc.
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN EstadoDescripcion = ''NO EVALUABLE''
                THEN CodigoTicket
            END
        ) AS TicketsNoEvaluables,


        CAST(
            100.0 *
            COUNT(
                DISTINCT CASE
                    WHEN EstadoDescripcion = ''NO EVALUABLE''
                    THEN CodigoTicket
                END
            )
            /
            NULLIF(
                COUNT(
                    DISTINCT CASE
                        WHEN EstadoDescripcion <> ''SIN INFORMACION QARE''
                        THEN CodigoTicket
                    END
                ),
                0
            )
            AS DECIMAL(10,2)
        ) AS PctNoEvaluable,


        /* =====================================================
           5. TEXTO EVALUABLE

           Tiene contenido suficiente para intentar clasificarlo.
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                THEN CodigoTicket
            END
        ) AS TicketsTextoEvaluable,


        CAST(
            100.0 *
            COUNT(
                DISTINCT CASE
                    WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                    THEN CodigoTicket
                END
            )
            /
            NULLIF(
                COUNT(
                    DISTINCT CASE
                        WHEN EstadoDescripcion <> ''SIN INFORMACION QARE''
                        THEN CodigoTicket
                    END
                ),
                0
            )
            AS DECIMAL(10,2)
        ) AS PctTextoEvaluable


    FROM dbo.tvf_QARE_CalidadCaptura(@C1, @Grupos, @Lideres)

    WHERE

        (
            @FechaInicio IS NULL
            OR FechaFirmaSolucion >= @FechaInicio
        )

        AND

        (
            @FechaFin IS NULL
            OR FechaFirmaSolucion < DATEADD(DAY, 1, @FechaFin)
        );

END;
';
DECLARE @ddl_tec nvarchar(max) = N'ALTER PROCEDURE dbo.usp_QARE_CalidadCaptura_Tecnicos
    @FechaInicio DATE = NULL,
    @FechaFin    DATE = NULL,
    @Grupo       VARCHAR(250) = NULL,
    -- Filtros del tablero (sql/48): Servicio (C1), Grupo y Lider como listas
    -- separadas por comas, con el criterio de los SP QARE. NULL o vacio = sin
    -- filtro: quien no los manda recibe exactamente lo mismo que antes.
    @C1      NVARCHAR(MAX) = NULL,
    @Grupos  NVARCHAR(MAX) = NULL,
    @Lideres NVARCHAR(MAX) = NULL
AS
BEGIN

    SET NOCOUNT ON;


    /* ============================================================
       VALIDACION DE PARAMETROS
       ============================================================ */

    IF @FechaInicio IS NOT NULL
       AND @FechaFin IS NOT NULL
       AND @FechaInicio > @FechaFin
    BEGIN

        THROW 50001,
              ''La FechaInicio no puede ser mayor que la FechaFin.'',
              1;

    END;


    SELECT

        FirmaSolucion,


        /* =====================================================
           1. TOTAL
           ===================================================== */

        COUNT(DISTINCT CodigoTicket)
            AS TicketsTotales,


        /* =====================================================
           2. SIN INFORMACION QARE
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN EstadoDescripcion = ''SIN INFORMACION QARE''
                THEN CodigoTicket
            END
        ) AS TicketsSinInformacionQARE,


        /* =====================================================
           3. TICKETS EVALUADOS
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN EstadoDescripcion <> ''SIN INFORMACION QARE''
                THEN CodigoTicket
            END
        ) AS TicketsEvaluados,


        /* =====================================================
           4. NO EVALUABLE
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN EstadoDescripcion = ''NO EVALUABLE''
                THEN CodigoTicket
            END
        ) AS TicketsNoEvaluables,

        CAST(
            100.0 *
            COUNT(
                DISTINCT CASE
                    WHEN EstadoDescripcion = ''NO EVALUABLE''
                    THEN CodigoTicket
                END
            )
            /
            NULLIF(
                COUNT(
                    DISTINCT CASE
                        WHEN EstadoDescripcion <> ''SIN INFORMACION QARE''
                        THEN CodigoTicket
                    END
                ),
                0
            )
            AS DECIMAL(10,2)
        ) AS PctNoEvaluable,


        /* =====================================================
           5. TEXTO EVALUABLE
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                THEN CodigoTicket
            END
        ) AS TicketsTextoEvaluable,

        CAST(
            100.0 *
            COUNT(
                DISTINCT CASE
                    WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                    THEN CodigoTicket
                END
            )
            /
            NULLIF(
                COUNT(
                    DISTINCT CASE
                        WHEN EstadoDescripcion <> ''SIN INFORMACION QARE''
                        THEN CodigoTicket
                    END
                ),
                0
            )
            AS DECIMAL(10,2)
        ) AS PctTextoEvaluable,


        /* =====================================================
           6. TEXTO CON PATRON DE SOLUCION
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                 AND TipoClasificacionRespuesta = ''PATRON_SOLUCION''
                THEN CodigoTicket
            END
        ) AS TicketsConPatron,

        CAST(
            100.0 *
            COUNT(
                DISTINCT CASE
                    WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                     AND TipoClasificacionRespuesta = ''PATRON_SOLUCION''
                    THEN CodigoTicket
                END
            )
            /
            NULLIF(
                COUNT(
                    DISTINCT CASE
                        WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                        THEN CodigoTicket
                    END
                ),
                0
            )
            AS DECIMAL(10,2)
        ) AS PctConPatron,


        /* =====================================================
           7. REGLA DE CALIDAD

           Problema/no solucion
           o respuesta sin accion documentada.
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                 AND TipoClasificacionRespuesta = ''CALIDAD''
                THEN CodigoTicket
            END
        ) AS TicketsCalidad,

        CAST(
            100.0 *
            COUNT(
                DISTINCT CASE
                    WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                     AND TipoClasificacionRespuesta = ''CALIDAD''
                    THEN CodigoTicket
                END
            )
            /
            NULLIF(
                COUNT(
                    DISTINCT CASE
                        WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                        THEN CodigoTicket
                    END
                ),
                0
            )
            AS DECIMAL(10,2)
        ) AS PctCalidad,


        /* =====================================================
           8. SIN PATRON IDENTIFICADO
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                 AND TipoClasificacionRespuesta = ''SIN PATRON''
                THEN CodigoTicket
            END
        ) AS TicketsSinPatron,

        CAST(
            100.0 *
            COUNT(
                DISTINCT CASE
                    WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                     AND TipoClasificacionRespuesta = ''SIN PATRON''
                    THEN CodigoTicket
                END
            )
            /
            NULLIF(
                COUNT(
                    DISTINCT CASE
                        WHEN EstadoDescripcion = ''TEXTO EVALUABLE''
                        THEN CodigoTicket
                    END
                ),
                0
            )
            AS DECIMAL(10,2)
        ) AS PctSinPatron


    FROM dbo.tvf_QARE_CalidadCaptura(@C1, @Grupos, @Lideres)

    WHERE

        FirmaSolucion IS NOT NULL

        AND
        (
            @FechaInicio IS NULL
            OR FechaFirmaSolucion >= @FechaInicio
        )

        AND
        (
            @FechaFin IS NULL
            OR FechaFirmaSolucion < DATEADD(DAY, 1, @FechaFin)
        )

        AND
        (
            @Grupo IS NULL
            OR Grupo = @Grupo
        )


    GROUP BY
        FirmaSolucion


    ORDER BY
        TicketsEvaluados DESC;

END;
';
DECLARE @ddl_pat nvarchar(max) = N'ALTER PROCEDURE dbo.usp_QARE_PatronesSolucion
    @FechaInicio   DATE = NULL,
    @FechaFin      DATE = NULL,
    @Grupo         VARCHAR(250) = NULL,
    @FirmaSolucion VARCHAR(250) = NULL,
    @Top           INT = NULL,
    -- Filtros del tablero (sql/48): Servicio (C1), Grupo y Lider como listas
    -- separadas por comas, con el criterio de los SP QARE. NULL o vacio = sin
    -- filtro: quien no los manda recibe exactamente lo mismo que antes.
    @C1      NVARCHAR(MAX) = NULL,
    @Grupos  NVARCHAR(MAX) = NULL,
    @Lideres NVARCHAR(MAX) = NULL
AS
BEGIN

    SET NOCOUNT ON;


    /* ============================================================
       VALIDACION DE PARAMETROS
       ============================================================ */

    IF @FechaInicio IS NOT NULL
       AND @FechaFin IS NOT NULL
       AND @FechaInicio > @FechaFin
    BEGIN

        THROW 50001,
              ''La FechaInicio no puede ser mayor que la FechaFin.'',
              1;

    END;


    /* ============================================================
       1. UNIVERSO

       Solo trabaja con TEXTO EVALUABLE.

       ClasificacionRespuesta puede ser:
       - Patron de solucion reconocido
       - PROBLEMA / NO SOLUCION
       - RESPUESTA SIN ACCION DOCUMENTADA
       - SIN PATRON IDENTIFICADO
       ============================================================ */

    SELECT
        CodigoTicket,
        ClasificacionRespuesta,
        TipoClasificacionRespuesta

    INTO #Base

    FROM dbo.tvf_QARE_CalidadCaptura(@C1, @Grupos, @Lideres)

    WHERE
        EstadoDescripcion = ''TEXTO EVALUABLE''

        AND ClasificacionRespuesta IS NOT NULL

        AND
        (
            @FechaInicio IS NULL
            OR FechaFirmaSolucion >= @FechaInicio
        )

        AND
        (
            @FechaFin IS NULL
            OR FechaFirmaSolucion < DATEADD(DAY, 1, @FechaFin)
        )

        AND
        (
            @Grupo IS NULL
            OR Grupo = @Grupo
        )

        AND
        (
            @FirmaSolucion IS NULL
            OR FirmaSolucion = @FirmaSolucion
        );


    /* ============================================================
       RESULTADO 1
       DISTRIBUCION COMPLETA DE LA CLASIFICACION

       En este resultado aparecen al mismo nivel:
       - Patrones de solucion
       - Problema / no solucion
       - Respuesta sin accion documentada
       - Sin patron identificado

       Pregunta que responde:
       ¿Qué encontramos dentro del texto evaluable?
       ============================================================ */

    SELECT
        ClasificacionRespuesta,
        TipoClasificacionRespuesta,

        COUNT(DISTINCT CodigoTicket)
            AS Tickets,

        CAST(
            100.0 *
            COUNT(DISTINCT CodigoTicket)
            /
            NULLIF(
                (
                    SELECT
                        COUNT(DISTINCT CodigoTicket)
                    FROM #Base
                ),
                0
            )
            AS DECIMAL(10,2)
        ) AS Porcentaje

    FROM #Base

    GROUP BY
        ClasificacionRespuesta,
        TipoClasificacionRespuesta

    ORDER BY
        Tickets DESC,
        ClasificacionRespuesta;


    /* ============================================================
       RESULTADO 2
       PARETO DE PATRONES DE SOLUCION

       Solo entran clasificaciones con:
       TipoClasificacionRespuesta = PATRON_SOLUCION

       No entran:
       - PROBLEMA / NO SOLUCION
       - RESPUESTA SIN ACCION DOCUMENTADA
       - SIN PATRON IDENTIFICADO
       ============================================================ */

    ;WITH Conteo AS
    (
        SELECT
            ClasificacionRespuesta AS PatronSolucion,

            COUNT(DISTINCT CodigoTicket)
                AS Tickets

        FROM #Base

        WHERE
            TipoClasificacionRespuesta = ''PATRON_SOLUCION''

        GROUP BY
            ClasificacionRespuesta
    ),

    Ranking AS
    (
        SELECT
            PatronSolucion,
            Tickets,

            ROW_NUMBER() OVER
            (
                ORDER BY
                    Tickets DESC,
                    PatronSolucion ASC
            ) AS Posicion

        FROM Conteo
    ),

    Pareto AS
    (
        SELECT
            Posicion,
            PatronSolucion,
            Tickets,

            /* Total de tickets con un patrón reconocido */
            SUM(Tickets) OVER ()
                AS TotalConPatron,

            /* Acumulado según el ranking */
            SUM(Tickets) OVER
            (
                ORDER BY Posicion
                ROWS BETWEEN UNBOUNDED PRECEDING
                         AND CURRENT ROW
            ) AS TicketsAcumulados

        FROM Ranking
    )

    SELECT
        Posicion,
        PatronSolucion,
        Tickets,

        /* Porcentaje individual */
        CAST(
            100.0 * Tickets
            / NULLIF(TotalConPatron, 0)
            AS DECIMAL(10,2)
        ) AS Porcentaje,

        TicketsAcumulados,

        /* Porcentaje acumulado para la línea del Pareto */
        CAST(
            100.0 * TicketsAcumulados
            / NULLIF(TotalConPatron, 0)
            AS DECIMAL(10,2)
        ) AS PctAcumulado

    FROM Pareto

    WHERE
        @Top IS NULL
        OR Posicion <= @Top

    ORDER BY
        Posicion;


    /* ============================================================
       RESULTADO 3
       RESUMEN DE CLASIFICACION

       Divide todo el TEXTO EVALUABLE en:

       1. Patron de solucion reconocido
       2. Alerta de calidad
       3. Sin patron identificado

       Deben sumar TotalTextoEvaluable.
       ============================================================ */

    SELECT

        COUNT(DISTINCT CodigoTicket)
            AS TotalTextoEvaluable,


        /* =====================================================
           CON PATRON DE SOLUCION
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN TipoClasificacionRespuesta = ''PATRON_SOLUCION''
                THEN CodigoTicket
            END
        ) AS TicketsConPatron,

        CAST(
            100.0 *
            COUNT(
                DISTINCT CASE
                    WHEN TipoClasificacionRespuesta = ''PATRON_SOLUCION''
                    THEN CodigoTicket
                END
            )
            /
            NULLIF(
                COUNT(DISTINCT CodigoTicket),
                0
            )
            AS DECIMAL(10,2)
        ) AS PctConPatron,


        /* =====================================================
           CLASIFICACION DE CALIDAD

           Incluye:
           - PROBLEMA / NO SOLUCION
           - RESPUESTA SIN ACCION DOCUMENTADA
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN TipoClasificacionRespuesta = ''CALIDAD''
                THEN CodigoTicket
            END
        ) AS TicketsCalidad,

        CAST(
            100.0 *
            COUNT(
                DISTINCT CASE
                    WHEN TipoClasificacionRespuesta = ''CALIDAD''
                    THEN CodigoTicket
                END
            )
            /
            NULLIF(
                COUNT(DISTINCT CodigoTicket),
                0
            )
            AS DECIMAL(10,2)
        ) AS PctCalidad,


        /* =====================================================
           SIN PATRON IDENTIFICADO
           ===================================================== */

        COUNT(
            DISTINCT CASE
                WHEN TipoClasificacionRespuesta = ''SIN PATRON''
                THEN CodigoTicket
            END
        ) AS TicketsSinPatron,

        CAST(
            100.0 *
            COUNT(
                DISTINCT CASE
                    WHEN TipoClasificacionRespuesta = ''SIN PATRON''
                    THEN CodigoTicket
                END
            )
            /
            NULLIF(
                COUNT(DISTINCT CodigoTicket),
                0
            )
            AS DECIMAL(10,2)
        ) AS PctSinPatron


    FROM #Base;


    /* ============================================================
       4. LIMPIEZA
       ============================================================ */

    DROP TABLE #Base;

END;
';
DECLARE @ddl_det46 nvarchar(max) = N'ALTER PROCEDURE dbo.usp_QARE_DetalleEvidencia
    @FechaInicio            DATE = NULL,
    @FechaFin               DATE = NULL,
    @Grupo                  VARCHAR(250) = NULL,
    @FirmaSolucion          VARCHAR(250) = NULL,
    @Categoria              VARCHAR(500) = NULL,
    @EstadoDescripcion      VARCHAR(50) = NULL,
    @ClasificacionRespuesta VARCHAR(150) = NULL,
    -- Filtros del tablero (sql/48): Servicio (C1), Grupo y Lider como listas
    -- separadas por comas, con el criterio de los SP QARE. NULL o vacio = sin
    -- filtro: quien no los manda recibe exactamente lo mismo que antes.
    @C1      NVARCHAR(MAX) = NULL,
    @Grupos  NVARCHAR(MAX) = NULL,
    @Lideres NVARCHAR(MAX) = NULL
AS
BEGIN

    SET NOCOUNT ON;


    /* ============================================================
       VALIDACION DE PARAMETROS
       ============================================================ */

    IF @FechaInicio IS NOT NULL
       AND @FechaFin IS NOT NULL
       AND @FechaInicio > @FechaFin
    BEGIN

        THROW 50001,
              ''La FechaInicio no puede ser mayor que la FechaFin.'',
              1;

    END;


    /* La salida muestra EstadoDescripcionVisual: el filtro acepta esa
       etiqueta o el valor interno de la vista. */
    DECLARE @EstadoInterno VARCHAR(50) =
        CASE @EstadoDescripcion
            WHEN ''RESPUESTA INVALIDA''   THEN ''NO EVALUABLE''
            WHEN ''RESPUESTA ANALIZABLE'' THEN ''TEXTO EVALUABLE''
            ELSE @EstadoDescripcion
        END;


    /* ============================================================
       DETALLE QARE POR TICKET

       Objetivo:
       Mostrar evidencia completa para auditoria/exploracion.

       Incluye:
       - contexto del ticket
       - pregunta abierta
       - estado de la respuesta abierta
       - clasificacion encontrada
       - regla que genero la clasificacion
       - preguntas cerradas QARE

       IMPORTANTE:
       Este SP NO vuelve a clasificar.
       Consume el resultado de vw_QARE_CalidadCaptura.
       ============================================================ */

    SELECT

        /* =====================================================
           IDENTIFICACION DEL TICKET
           ===================================================== */

        q.CodigoTicket,
        --q.FechaRegistroDia,
        q.FechaFirmaSolucion,
        q.FirmaSolucion,
        q.Grupo,
        q.Categoria,
        q.Validacion,
        --q.Slot,

		q.QARe_Causa,
        q.QARe_AplicaOtrosCasos,
        q.QARe_GenerarArticulo,
        q.QARe_VerificoClasificacion,
        q.QARe_TipoSolucion,

        /* =====================================================
           PREGUNTA ABIERTA
           ===================================================== */

        q.QARe_DescripcionSolucion,


        /* Estado técnico guardado en la vista */
        --q.EstadoDescripcion,


        /* Etiqueta amigable para dashboard */
        CASE

            WHEN q.EstadoDescripcion = ''SIN INFORMACION QARE''
            THEN ''SIN INFORMACION QARE''

            WHEN q.EstadoDescripcion = ''NO EVALUABLE''
            THEN ''RESPUESTA INVALIDA''

            WHEN q.EstadoDescripcion = ''TEXTO EVALUABLE''
            THEN ''RESPUESTA ANALIZABLE''

            ELSE q.EstadoDescripcion

        END AS EstadoDescripcionVisual,


        /* =====================================================
           CLASIFICACION DE LA RESPUESTA ABIERTA

           Ejemplos:
           CONFIGURACION
           REINICIO / REACTIVACION
           PROBLEMA / NO SOLUCION
           RESPUESTA SIN ACCION DOCUMENTADA
           SIN PATRON IDENTIFICADO
           ===================================================== */

        q.ClasificacionRespuesta


        /* Tipo interno:
           PATRON_SOLUCION
           CALIDAD
           SIN PATRON
        */

        --q.TipoClasificacionRespuesta,


        /* Etiqueta visual */
        --CASE

            --WHEN q.TipoClasificacionRespuesta = ''PATRON_SOLUCION''
            --THEN ''SOLUCION IDENTIFICADA''

            --WHEN q.TipoClasificacionRespuesta = ''CALIDAD''
            --THEN ''RESPUESTA INCOMPLETA''

            --WHEN q.TipoClasificacionRespuesta = ''SIN PATRON''
            --THEN ''SIN CLASIFICAR''

            --ELSE NULL

        --END AS TipoClasificacionVisual,


        /* =====================================================
           AUDITORIA

           Permite saber qué regla del catálogo provocó
           la clasificación.
           ===================================================== */

        --q.IdReglaClasificacion,
        --q.FraseClasificacion,


        /* =====================================================
           PREGUNTAS CERRADAS QARE

           Se muestran TAL CUAL fueron registradas.

           Si contienen NA, N/A, vacíos, etc.,
           aquí podremos verlo directamente.
           ===================================================== */




    FROM dbo.tvf_QARE_CalidadCaptura(@C1, @Grupos, @Lideres) AS q


    WHERE

        /* =====================================================
           PERIODO
           ===================================================== */

        (
            @FechaInicio IS NULL
            OR q.FechaFirmaSolucion >= @FechaInicio
        )

        AND

        (
            @FechaFin IS NULL
            OR q.FechaFirmaSolucion < DATEADD(DAY, 1, @FechaFin)
        )


        /* =====================================================
           GRUPO
           ===================================================== */

        AND
        (
            @Grupo IS NULL
            OR q.Grupo = @Grupo
        )


        /* =====================================================
           TECNICO
           ===================================================== */

        AND
        (
            @FirmaSolucion IS NULL
            OR q.FirmaSolucion = @FirmaSolucion
        )


        /* =====================================================
           CATEGORIA
           ===================================================== */

        AND
        (
            @Categoria IS NULL
            OR q.Categoria = @Categoria
        )


        /* =====================================================
           ESTADO DE LA RESPUESTA ABIERTA
           ===================================================== */

        AND
        (
            @EstadoDescripcion IS NULL
            OR q.EstadoDescripcion = @EstadoInterno
        )


        /* =====================================================
           CLASIFICACION
           ===================================================== */

        AND
        (
            @ClasificacionRespuesta IS NULL
            OR q.ClasificacionRespuesta =
               @ClasificacionRespuesta
        )


    ORDER BY

        q.FechaFirmaSolucion DESC,
        q.CodigoTicket DESC;

END;
';
DECLARE @ddl_det47 nvarchar(max) = N'ALTER PROCEDURE dbo.usp_QARE_DetalleEvidencia
    @FechaInicio            DATE = NULL,
    @FechaFin               DATE = NULL,
    @Grupo                  VARCHAR(250) = NULL,
    @FirmaSolucion          VARCHAR(250) = NULL,
    @Categoria              VARCHAR(500) = NULL,
    @EstadoDescripcion      VARCHAR(50) = NULL,
    @ClasificacionRespuesta VARCHAR(150) = NULL,
    -- Filtros del tablero (sql/48): Servicio (C1), Grupo y Lider como listas
    -- separadas por comas, con el criterio de los SP QARE. NULL o vacio = sin
    -- filtro: quien no los manda recibe exactamente lo mismo que antes.
    @C1      NVARCHAR(MAX) = NULL,
    @Grupos  NVARCHAR(MAX) = NULL,
    @Lideres NVARCHAR(MAX) = NULL
AS
BEGIN

    SET NOCOUNT ON;


    /* ============================================================
       VALIDACION DE PARAMETROS
       ============================================================ */

    IF @FechaInicio IS NOT NULL
       AND @FechaFin IS NOT NULL
       AND @FechaInicio > @FechaFin
    BEGIN

        THROW 50001,
              ''La FechaInicio no puede ser mayor que la FechaFin.'',
              1;

    END;


    /* La salida muestra EstadoDescripcionVisual: el filtro acepta esa
       etiqueta o el valor interno de la vista. */
    DECLARE @EstadoInterno VARCHAR(50) =
        CASE @EstadoDescripcion
            WHEN ''RESPUESTA INVALIDA''   THEN ''NO EVALUABLE''
            WHEN ''RESPUESTA ANALIZABLE'' THEN ''TEXTO EVALUABLE''
            ELSE @EstadoDescripcion
        END;


    /* ============================================================
       DETALLE QARE POR TICKET

       Objetivo:
       Mostrar evidencia completa para auditoria/exploracion.

       Incluye:
       - contexto del ticket
       - pregunta abierta
       - estado de la respuesta abierta
       - clasificacion encontrada
       - regla que genero la clasificacion
       - preguntas cerradas QARE

       IMPORTANTE:
       Este SP NO vuelve a clasificar.
       Consume el resultado de vw_QARE_CalidadCaptura.
       ============================================================ */

    SELECT

        /* =====================================================
           IDENTIFICACION DEL TICKET
           ===================================================== */

        q.CodigoTicket,
        --q.FechaRegistroDia,
        q.FechaFirmaSolucion,
        q.FirmaSolucion,
        q.Grupo,
        q.Categoria,
        q.Validacion,
        --q.Slot,

		q.QARe_Causa,
        q.QARe_AplicaOtrosCasos,
        q.QARe_GenerarArticulo,
        q.QARe_VerificoClasificacion,
        q.QARe_TipoSolucion,

        /* =====================================================
           PREGUNTA ABIERTA
           ===================================================== */

        q.QARe_DescripcionSolucion,


        /* Estado técnico guardado en la vista */
        --q.EstadoDescripcion,


        /* Etiqueta amigable para dashboard */
        CASE

            WHEN q.EstadoDescripcion = ''SIN INFORMACION QARE''
            THEN ''SIN INFORMACION QARE''

            WHEN q.EstadoDescripcion = ''NO EVALUABLE''
            THEN ''RESPUESTA INVALIDA''

            WHEN q.EstadoDescripcion = ''TEXTO EVALUABLE''
            THEN ''RESPUESTA ANALIZABLE''

            ELSE q.EstadoDescripcion

        END AS EstadoDescripcionVisual,


        /* =====================================================
           CLASIFICACION DE LA RESPUESTA ABIERTA

           Ejemplos:
           CONFIGURACION
           REINICIO / REACTIVACION
           PROBLEMA / NO SOLUCION
           RESPUESTA SIN ACCION DOCUMENTADA
           SIN PATRON IDENTIFICADO
           ===================================================== */

        q.ClasificacionRespuesta,


        /* Tipo interno:
           PATRON_SOLUCION
           CALIDAD
           SIN PATRON
           NULL si el estado no es TEXTO EVALUABLE.
           Va al final para no mover las columnas anteriores; la pantalla
           lo usa para marcar "respuesta incompleta" (CALIDAD) sin conocer
           los nombres del catalogo.
        */

        q.TipoClasificacionRespuesta


        /* Etiqueta visual */
        --CASE

            --WHEN q.TipoClasificacionRespuesta = ''PATRON_SOLUCION''
            --THEN ''SOLUCION IDENTIFICADA''

            --WHEN q.TipoClasificacionRespuesta = ''CALIDAD''
            --THEN ''RESPUESTA INCOMPLETA''

            --WHEN q.TipoClasificacionRespuesta = ''SIN PATRON''
            --THEN ''SIN CLASIFICAR''

            --ELSE NULL

        --END AS TipoClasificacionVisual,


        /* =====================================================
           AUDITORIA

           Permite saber qué regla del catálogo provocó
           la clasificación.
           ===================================================== */

        --q.IdReglaClasificacion,
        --q.FraseClasificacion,


        /* =====================================================
           PREGUNTAS CERRADAS QARE

           Se muestran TAL CUAL fueron registradas.

           Si contienen NA, N/A, vacíos, etc.,
           aquí podremos verlo directamente.
           ===================================================== */




    FROM dbo.tvf_QARE_CalidadCaptura(@C1, @Grupos, @Lideres) AS q


    WHERE

        /* =====================================================
           PERIODO
           ===================================================== */

        (
            @FechaInicio IS NULL
            OR q.FechaFirmaSolucion >= @FechaInicio
        )

        AND

        (
            @FechaFin IS NULL
            OR q.FechaFirmaSolucion < DATEADD(DAY, 1, @FechaFin)
        )


        /* =====================================================
           GRUPO
           ===================================================== */

        AND
        (
            @Grupo IS NULL
            OR q.Grupo = @Grupo
        )


        /* =====================================================
           TECNICO
           ===================================================== */

        AND
        (
            @FirmaSolucion IS NULL
            OR q.FirmaSolucion = @FirmaSolucion
        )


        /* =====================================================
           CATEGORIA
           ===================================================== */

        AND
        (
            @Categoria IS NULL
            OR q.Categoria = @Categoria
        )


        /* =====================================================
           ESTADO DE LA RESPUESTA ABIERTA
           ===================================================== */

        AND
        (
            @EstadoDescripcion IS NULL
            OR q.EstadoDescripcion = @EstadoInterno
        )


        /* =====================================================
           CLASIFICACION
           ===================================================== */

        AND
        (
            @ClasificacionRespuesta IS NULL
            OR q.ClasificacionRespuesta =
               @ClasificacionRespuesta
        )


    ORDER BY

        q.FechaFirmaSolucion DESC,
        q.CodigoTicket DESC;

END;
';

BEGIN TRANSACTION;

DECLARE @kpis varbinary(32), @tec varbinary(32), @pat varbinary(32), @det varbinary(32), @tvf varbinary(32);
SELECT @kpis = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_QARE_CalidadCaptura_KPIs')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')),
       @tec  = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_QARE_CalidadCaptura_Tecnicos')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')),
       @pat  = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_QARE_PatronesSolucion')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')),
       @det  = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_QARE_DetalleEvidencia')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')),
       @tvf  = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.tvf_QARE_CalidadCaptura')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N''));

SELECT Momento = N'antes', v.Objeto,
       Estado = CASE WHEN v.Hash IS NULL THEN N'NO EXISTE'
                     WHEN v.Hash IN (v.Pre1, v.Pre2) THEN N'sin sql/48'
                     WHEN v.Hash IN (v.Post1, v.Post2) THEN N'con sql/48'
                     ELSE N'OTRO TEXTO (no es ni el de QA ni el de sql/48)' END,
       Encontrado = CONVERT(varchar(70), v.Hash, 1)
FROM (VALUES (N'KPIs',     @kpis, 0xEBAECA25172A93B09E4DA8A3258D9301E89C6A7EB1C888A562B8696AF4B3D3B1,  0xEBAECA25172A93B09E4DA8A3258D9301E89C6A7EB1C888A562B8696AF4B3D3B1,  0xAEAC56FD01AC97228035430BE08EB898C21476AFFDF4F81C998E0D3FB6FFE3B2,  0xAEAC56FD01AC97228035430BE08EB898C21476AFFDF4F81C998E0D3FB6FFE3B2),
             (N'Tecnicos', @tec,  0x4F5364AE7FAC3FD489F44EDD7679C65109112BB57228D8D7C97C4D7F1061F033,  0x4F5364AE7FAC3FD489F44EDD7679C65109112BB57228D8D7C97C4D7F1061F033,  0x4241A49CEDAD52D3AD521502BAA688F346E108633CDE4E03F35DD184F7828D54,  0x4241A49CEDAD52D3AD521502BAA688F346E108633CDE4E03F35DD184F7828D54),
             (N'Patrones', @pat,  0x2473BF2D7DD50AA17B719F2A7DA025EF8A483433EF2F84F170B64FA8A16E9559,  0x2473BF2D7DD50AA17B719F2A7DA025EF8A483433EF2F84F170B64FA8A16E9559,  0xC973D74C12C68920E9D53C56B5D3141E55CB35D21FFEEF095B4AFE0FA759959A,  0xC973D74C12C68920E9D53C56B5D3141E55CB35D21FFEEF095B4AFE0FA759959A),
             (N'Detalle',  @det,  0x39AAF29386370C5BF87B2EE2843B4163907216C3809C501B0D5A8E8954FD3115, 0xD7AC3BB0EA0DB1897F20BF73E702A70CD804E24438B8140BA7BF62D0112B2A47, 0x87A5A7B35EAC3A3E5BE6F3720ABE2F37E8DDE42B28A9F2DA5391062DDE8C233D, 0xD335F78CF58BE0E0B61187D86CD9CC9AA813D422B349C3D9FCB80C1861A4F394),
             (N'tvf_QARE_CalidadCaptura', @tvf, NULL, NULL, 0x63A59F23396CE31C406A41D16AF37150664A456D3478A9EDAAEAA8864ADCE467, 0x63A59F23396CE31C406A41D16AF37150664A456D3478A9EDAAEAA8864ADCE467))
     AS v (Objeto, Hash, Pre1, Pre2, Post1, Post2);

DECLARE @conTipo bit = CASE WHEN @det = 0xD335F78CF58BE0E0B61187D86CD9CC9AA813D422B349C3D9FCB80C1861A4F394 OR @det = 0xD7AC3BB0EA0DB1897F20BF73E702A70CD804E24438B8140BA7BF62D0112B2A47 THEN 1 ELSE 0 END;

IF @kpis = 0xAEAC56FD01AC97228035430BE08EB898C21476AFFDF4F81C998E0D3FB6FFE3B2 AND @tec = 0x4241A49CEDAD52D3AD521502BAA688F346E108633CDE4E03F35DD184F7828D54 AND @pat = 0xC973D74C12C68920E9D53C56B5D3141E55CB35D21FFEEF095B4AFE0FA759959A AND @det IN (0x87A5A7B35EAC3A3E5BE6F3720ABE2F37E8DDE42B28A9F2DA5391062DDE8C233D, 0xD335F78CF58BE0E0B61187D86CD9CC9AA813D422B349C3D9FCB80C1861A4F394) AND @tvf = 0x63A59F23396CE31C406A41D16AF37150664A456D3478A9EDAAEAA8864ADCE467
BEGIN
    ROLLBACK TRANSACTION;
    RAISERROR (N'Migracion 48: ya estaba aplicada. No se toca nada.', 16, 1);
    RETURN;
END
ELSE IF @kpis IS NULL OR @tec IS NULL OR @pat IS NULL OR @det IS NULL
     OR @kpis <> 0xEBAECA25172A93B09E4DA8A3258D9301E89C6A7EB1C888A562B8696AF4B3D3B1 OR @tec <> 0x4F5364AE7FAC3FD489F44EDD7679C65109112BB57228D8D7C97C4D7F1061F033 OR @pat <> 0x2473BF2D7DD50AA17B719F2A7DA025EF8A483433EF2F84F170B64FA8A16E9559 OR @det NOT IN (0x39AAF29386370C5BF87B2EE2843B4163907216C3809C501B0D5A8E8954FD3115, 0xD7AC3BB0EA0DB1897F20BF73E702A70CD804E24438B8140BA7BF62D0112B2A47)
     OR OBJECT_ID(N'dbo.tvf_QARE_CalidadCaptura') IS NOT NULL
BEGIN
    ROLLBACK TRANSACTION;
    RAISERROR (N'Migracion 48: algun objeto no es el esperado (o la funcion ya existe). Ningun objeto se modifico; la columna Estado de "antes" dice cual. No forzar: volver a leer su definicion.', 16, 1);
    RETURN;
END
ELSE IF OBJECT_ID(N'dbo.fn_CorreoBacklog_CategoriaC1') IS NULL OR OBJECT_ID(N'dbo.fn_CorreoBacklog_SplitList') IS NULL
     OR OBJECT_ID(N'dbo.CatLiderGrupo') IS NULL OR OBJECT_ID(N'dbo.tvf_CorreoQARE_Base') IS NULL
BEGIN
    ROLLBACK TRANSACTION;
    RAISERROR (N'Migracion 48: faltan objetos de sql/16 o del Backlog (fn_CorreoBacklog_CategoriaC1, fn_CorreoBacklog_SplitList, CatLiderGrupo, tvf_CorreoQARE_Base). No se toca nada.', 16, 1);
    RETURN;
END;

-- a. Lo que devuelven HOY, sin filtros, en la ventana.
DECLARE @Ff date = CONVERT(date, DATEADD(HOUR, -6, SYSUTCDATETIME()));
DECLARE @Fi date = DATEADD(DAY, -6, @Ff);
DECLARE @Fx datetime2 = DATEADD(DAY, 1, CONVERT(datetime2, @Ff));
DECLARE @falla nvarchar(max) = NULL, @d1 int, @d2 int, @n1 bigint, @n2 bigint;
CREATE TABLE #KpisAntes (c1 nvarchar(max) NULL, c2 nvarchar(max) NULL, c3 nvarchar(max) NULL, c4 nvarchar(max) NULL, c5 nvarchar(max) NULL, c6 nvarchar(max) NULL, c7 nvarchar(max) NULL);
CREATE TABLE #KpisDespues (c1 nvarchar(max) NULL, c2 nvarchar(max) NULL, c3 nvarchar(max) NULL, c4 nvarchar(max) NULL, c5 nvarchar(max) NULL, c6 nvarchar(max) NULL, c7 nvarchar(max) NULL);
CREATE TABLE #TecAntes (c1 nvarchar(max) NULL, c2 nvarchar(max) NULL, c3 nvarchar(max) NULL, c4 nvarchar(max) NULL, c5 nvarchar(max) NULL, c6 nvarchar(max) NULL, c7 nvarchar(max) NULL, c8 nvarchar(max) NULL, c9 nvarchar(max) NULL, c10 nvarchar(max) NULL, c11 nvarchar(max) NULL, c12 nvarchar(max) NULL, c13 nvarchar(max) NULL, c14 nvarchar(max) NULL);
CREATE TABLE #TecDespues (c1 nvarchar(max) NULL, c2 nvarchar(max) NULL, c3 nvarchar(max) NULL, c4 nvarchar(max) NULL, c5 nvarchar(max) NULL, c6 nvarchar(max) NULL, c7 nvarchar(max) NULL, c8 nvarchar(max) NULL, c9 nvarchar(max) NULL, c10 nvarchar(max) NULL, c11 nvarchar(max) NULL, c12 nvarchar(max) NULL, c13 nvarchar(max) NULL, c14 nvarchar(max) NULL);
CREATE TABLE #DetAntes (c1 nvarchar(max) NULL, c2 nvarchar(max) NULL, c3 nvarchar(max) NULL, c4 nvarchar(max) NULL, c5 nvarchar(max) NULL, c6 nvarchar(max) NULL, c7 nvarchar(max) NULL, c8 nvarchar(max) NULL, c9 nvarchar(max) NULL, c10 nvarchar(max) NULL, c11 nvarchar(max) NULL, c12 nvarchar(max) NULL, c13 nvarchar(max) NULL, c14 nvarchar(max) NULL, c15 nvarchar(max) NULL);
CREATE TABLE #DetDespues (c1 nvarchar(max) NULL, c2 nvarchar(max) NULL, c3 nvarchar(max) NULL, c4 nvarchar(max) NULL, c5 nvarchar(max) NULL, c6 nvarchar(max) NULL, c7 nvarchar(max) NULL, c8 nvarchar(max) NULL, c9 nvarchar(max) NULL, c10 nvarchar(max) NULL, c11 nvarchar(max) NULL, c12 nvarchar(max) NULL, c13 nvarchar(max) NULL, c14 nvarchar(max) NULL, c15 nvarchar(max) NULL);
CREATE TABLE #KpisF (c1 nvarchar(max) NULL, c2 nvarchar(max) NULL, c3 nvarchar(max) NULL, c4 nvarchar(max) NULL, c5 nvarchar(max) NULL, c6 nvarchar(max) NULL, c7 nvarchar(max) NULL);
CREATE TABLE #TecF (c1 nvarchar(max) NULL, c2 nvarchar(max) NULL, c3 nvarchar(max) NULL, c4 nvarchar(max) NULL, c5 nvarchar(max) NULL, c6 nvarchar(max) NULL, c7 nvarchar(max) NULL, c8 nvarchar(max) NULL, c9 nvarchar(max) NULL, c10 nvarchar(max) NULL, c11 nvarchar(max) NULL, c12 nvarchar(max) NULL, c13 nvarchar(max) NULL, c14 nvarchar(max) NULL);
CREATE TABLE #DetF (c1 nvarchar(max) NULL, c2 nvarchar(max) NULL, c3 nvarchar(max) NULL, c4 nvarchar(max) NULL, c5 nvarchar(max) NULL, c6 nvarchar(max) NULL, c7 nvarchar(max) NULL, c8 nvarchar(max) NULL, c9 nvarchar(max) NULL, c10 nvarchar(max) NULL, c11 nvarchar(max) NULL, c12 nvarchar(max) NULL, c13 nvarchar(max) NULL, c14 nvarchar(max) NULL, c15 nvarchar(max) NULL);
INSERT #KpisAntes (c1, c2, c3, c4, c5, c6, c7) EXEC dbo.usp_QARE_CalidadCaptura_KPIs @FechaInicio = @Fi, @FechaFin = @Ff;
INSERT #TecAntes (c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14) EXEC dbo.usp_QARE_CalidadCaptura_Tecnicos @FechaInicio = @Fi, @FechaFin = @Ff;
IF @conTipo = 1
    INSERT #DetAntes (c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15) EXEC dbo.usp_QARE_DetalleEvidencia @FechaInicio = @Fi, @FechaFin = @Ff;
ELSE
    INSERT #DetAntes (c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14) EXEC dbo.usp_QARE_DetalleEvidencia @FechaInicio = @Fi, @FechaFin = @Ff;

-- El cambio.
EXEC sys.sp_executesql @ddl_tvf;
EXEC sys.sp_executesql @ddl_kpis;
EXEC sys.sp_executesql @ddl_tec;
EXEC sys.sp_executesql @ddl_pat;
IF @conTipo = 1 EXEC sys.sp_executesql @ddl_det47; ELSE EXEC sys.sp_executesql @ddl_det46;

-- Postcondicion: el texto guardado es el de este script.
SELECT @kpis = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_QARE_CalidadCaptura_KPIs')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')),
       @tec  = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_QARE_CalidadCaptura_Tecnicos')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')),
       @pat  = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_QARE_PatronesSolucion')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')),
       @det  = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_QARE_DetalleEvidencia')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')),
       @tvf  = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.tvf_QARE_CalidadCaptura')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N''));
IF @kpis <> 0xAEAC56FD01AC97228035430BE08EB898C21476AFFDF4F81C998E0D3FB6FFE3B2 OR @tec <> 0x4241A49CEDAD52D3AD521502BAA688F346E108633CDE4E03F35DD184F7828D54 OR @pat <> 0xC973D74C12C68920E9D53C56B5D3141E55CB35D21FFEEF095B4AFE0FA759959A OR @tvf <> 0x63A59F23396CE31C406A41D16AF37150664A456D3478A9EDAAEAA8864ADCE467
   OR @det <> CASE WHEN @conTipo = 1 THEN 0xD335F78CF58BE0E0B61187D86CD9CC9AA813D422B349C3D9FCB80C1861A4F394 ELSE 0x87A5A7B35EAC3A3E5BE6F3720ABE2F37E8DDE42B28A9F2DA5391062DDE8C233D END
    SET @falla = N'el texto guardado no es el de sql/48';

-- a. Sin filtros, lo mismo que antes.
INSERT #KpisDespues (c1, c2, c3, c4, c5, c6, c7) EXEC dbo.usp_QARE_CalidadCaptura_KPIs @FechaInicio = @Fi, @FechaFin = @Ff;
INSERT #TecDespues (c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14) EXEC dbo.usp_QARE_CalidadCaptura_Tecnicos @FechaInicio = @Fi, @FechaFin = @Ff;
IF @conTipo = 1
    INSERT #DetDespues (c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15) EXEC dbo.usp_QARE_DetalleEvidencia @FechaInicio = @Fi, @FechaFin = @Ff;
ELSE
    INSERT #DetDespues (c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14) EXEC dbo.usp_QARE_DetalleEvidencia @FechaInicio = @Fi, @FechaFin = @Ff;
IF (SELECT COUNT(*) FROM #KpisAntes) <> (SELECT COUNT(*) FROM #KpisDespues)
   OR EXISTS (SELECT c1, c2, c3, c4, c5, c6, c7 FROM #KpisAntes EXCEPT SELECT c1, c2, c3, c4, c5, c6, c7 FROM #KpisDespues)
   OR EXISTS (SELECT c1, c2, c3, c4, c5, c6, c7 FROM #KpisDespues EXCEPT SELECT c1, c2, c3, c4, c5, c6, c7 FROM #KpisAntes)
    SET @falla = ISNULL(@falla + N'; ', N'') + N'a. KPIs sin filtros cambio';
IF (SELECT COUNT(*) FROM #TecAntes) <> (SELECT COUNT(*) FROM #TecDespues)
   OR EXISTS (SELECT c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14 FROM #TecAntes EXCEPT SELECT c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14 FROM #TecDespues)
   OR EXISTS (SELECT c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14 FROM #TecDespues EXCEPT SELECT c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14 FROM #TecAntes)
    SET @falla = ISNULL(@falla + N'; ', N'') + N'a. Tecnicos sin filtros cambio';
IF (SELECT COUNT(*) FROM #DetAntes) <> (SELECT COUNT(*) FROM #DetDespues)
   OR EXISTS (SELECT c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15 FROM #DetAntes EXCEPT SELECT c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15 FROM #DetDespues)
   OR EXISTS (SELECT c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15 FROM #DetDespues EXCEPT SELECT c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15 FROM #DetAntes)
    SET @falla = ISNULL(@falla + N'; ', N'') + N'a. Detalle sin filtros cambio';
SELECT Prueba = N'a. filas antes/despues', KPIs = (SELECT COUNT(*) FROM #KpisDespues),
       Tecnicos = (SELECT COUNT(*) FROM #TecDespues), Detalle = (SELECT COUNT(*) FROM #DetDespues);

-- b. Sin filtros, la funcion = la vista (NULL y cadena vacia).
SELECT @n1 = COUNT_BIG(*) FROM dbo.vw_QARE_CalidadCaptura WHERE FechaFirmaSolucion >= @Fi AND FechaFirmaSolucion < @Fx;
SELECT @n2 = COUNT_BIG(*) FROM dbo.tvf_QARE_CalidadCaptura(NULL, NULL, NULL) WHERE FechaFirmaSolucion >= @Fi AND FechaFirmaSolucion < @Fx;
SELECT Prueba = N'b. filas vista / funcion sin filtros', Vista = @n1, Funcion = @n2;
IF @n1 <> @n2 SET @falla = ISNULL(@falla + N'; ', N'') + N'b. la funcion sin filtros no tiene las filas de la vista';
SELECT @n2 = COUNT_BIG(*) FROM dbo.tvf_QARE_CalidadCaptura(N'', N' ', N'') WHERE FechaFirmaSolucion >= @Fi AND FechaFirmaSolucion < @Fx;
IF @n1 <> @n2 SET @falla = ISNULL(@falla + N'; ', N'') + N'b. una lista vacia filtra';

-- c. Cada valor, el mismo criterio que QARE.
;WITH V AS (SELECT DISTINCT Valor = Lider FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, NULL) WHERE Lider IS NOT NULL)
SELECT @d1 = COUNT(*) FROM (
    SELECT V.Valor, t.CodigoTicket FROM V CROSS APPLY dbo.tvf_QARE_CalidadCaptura(NULL, NULL, V.Valor) AS t
    WHERE t.FechaFirmaSolucion >= @Fi AND t.FechaFirmaSolucion < @Fx
    EXCEPT
    SELECT V.Valor, q.CodigoTicket FROM V CROSS APPLY dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, V.Valor) AS q) AS x;
;WITH V AS (SELECT DISTINCT Valor = Lider FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, NULL) WHERE Lider IS NOT NULL)
SELECT @d2 = COUNT(*) FROM (
    SELECT V.Valor, q.CodigoTicket FROM V CROSS APPLY dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, V.Valor) AS q
    EXCEPT
    SELECT V.Valor, t.CodigoTicket FROM V CROSS APPLY dbo.tvf_QARE_CalidadCaptura(NULL, NULL, V.Valor) AS t
    WHERE t.FechaFirmaSolucion >= @Fi AND t.FechaFirmaSolucion < @Fx) AS x;
SELECT Prueba = N'c. mismo criterio que QARE: Lider', SoloTecnicos = @d1, SoloQARE = @d2;
IF @d1 <> 0 OR @d2 <> 0 SET @falla = ISNULL(@falla + N'; ', N'') + N'c. Lider no filtra igual que QARE';
;WITH V AS (SELECT DISTINCT Valor = C1 FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, NULL) WHERE C1 IS NOT NULL)
SELECT @d1 = COUNT(*) FROM (
    SELECT V.Valor, t.CodigoTicket FROM V CROSS APPLY dbo.tvf_QARE_CalidadCaptura(V.Valor, NULL, NULL) AS t
    WHERE t.FechaFirmaSolucion >= @Fi AND t.FechaFirmaSolucion < @Fx
    EXCEPT
    SELECT V.Valor, q.CodigoTicket FROM V CROSS APPLY dbo.tvf_CorreoQARE_Base(@Fi, @Ff, V.Valor, NULL, NULL) AS q) AS x;
;WITH V AS (SELECT DISTINCT Valor = C1 FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, NULL) WHERE C1 IS NOT NULL)
SELECT @d2 = COUNT(*) FROM (
    SELECT V.Valor, q.CodigoTicket FROM V CROSS APPLY dbo.tvf_CorreoQARE_Base(@Fi, @Ff, V.Valor, NULL, NULL) AS q
    EXCEPT
    SELECT V.Valor, t.CodigoTicket FROM V CROSS APPLY dbo.tvf_QARE_CalidadCaptura(V.Valor, NULL, NULL) AS t
    WHERE t.FechaFirmaSolucion >= @Fi AND t.FechaFirmaSolucion < @Fx) AS x;
SELECT Prueba = N'c. mismo criterio que QARE: Servicio (C1)', SoloTecnicos = @d1, SoloQARE = @d2;
IF @d1 <> 0 OR @d2 <> 0 SET @falla = ISNULL(@falla + N'; ', N'') + N'c. Servicio (C1) no filtra igual que QARE';
;WITH V AS (SELECT DISTINCT Valor = Grupo FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, NULL) WHERE Grupo IS NOT NULL)
SELECT @d1 = COUNT(*) FROM (
    SELECT V.Valor, t.CodigoTicket FROM V CROSS APPLY dbo.tvf_QARE_CalidadCaptura(NULL, V.Valor, NULL) AS t
    WHERE t.FechaFirmaSolucion >= @Fi AND t.FechaFirmaSolucion < @Fx
    EXCEPT
    SELECT V.Valor, q.CodigoTicket FROM V CROSS APPLY dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, V.Valor, NULL) AS q) AS x;
;WITH V AS (SELECT DISTINCT Valor = Grupo FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, NULL) WHERE Grupo IS NOT NULL)
SELECT @d2 = COUNT(*) FROM (
    SELECT V.Valor, q.CodigoTicket FROM V CROSS APPLY dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, V.Valor, NULL) AS q
    EXCEPT
    SELECT V.Valor, t.CodigoTicket FROM V CROSS APPLY dbo.tvf_QARE_CalidadCaptura(NULL, V.Valor, NULL) AS t
    WHERE t.FechaFirmaSolucion >= @Fi AND t.FechaFirmaSolucion < @Fx) AS x;
SELECT Prueba = N'c. mismo criterio que QARE: Grupo', SoloTecnicos = @d1, SoloQARE = @d2;
IF @d1 <> 0 OR @d2 <> 0 SET @falla = ISNULL(@falla + N'; ', N'') + N'c. Grupo no filtra igual que QARE';

-- d. Combinaciones, con los valores con mas tickets de la ventana.
DECLARE @l1 nvarchar(400), @l2 nvarchar(400), @c1 nvarchar(400), @g1 nvarchar(400), @gl nvarchar(400);
SELECT TOP (1) @l1 = Lider FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, NULL) GROUP BY Lider ORDER BY COUNT(DISTINCT CodigoTicket) DESC, Lider;
SELECT TOP (1) @l2 = Lider FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, NULL) WHERE Lider <> @l1 GROUP BY Lider ORDER BY COUNT(DISTINCT CodigoTicket) DESC, Lider;
SELECT TOP (1) @c1 = C1 FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, @l1) GROUP BY C1 ORDER BY COUNT(DISTINCT CodigoTicket) DESC, C1;
SELECT TOP (1) @g1 = Grupo, @gl = MIN(Lider) FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, @c1, NULL, NULL)
    WHERE Grupo IS NOT NULL AND CHARINDEX(N',', Grupo) = 0 GROUP BY Grupo ORDER BY COUNT(DISTINCT CodigoTicket) DESC, Grupo;
DECLARE @dos nvarchar(max) = @l1 + N',' + ISNULL(@l2, @l1);
SELECT Prueba = N'd. valores usados', Lider1 = @l1, Lider2 = @l2, C1 = @c1, Grupo = @g1, LiderDelGrupo = @gl;
SELECT @d1 = COUNT(*) FROM (
    SELECT CodigoTicket FROM dbo.tvf_QARE_CalidadCaptura(NULL, NULL, @dos)
    WHERE FechaFirmaSolucion >= @Fi AND FechaFirmaSolucion < @Fx
    EXCEPT SELECT CodigoTicket FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, @dos)) AS x;
SELECT @d2 = COUNT(*) FROM (
    SELECT CodigoTicket FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, NULL, NULL, @dos)
    EXCEPT SELECT CodigoTicket FROM dbo.tvf_QARE_CalidadCaptura(NULL, NULL, @dos)
    WHERE FechaFirmaSolucion >= @Fi AND FechaFirmaSolucion < @Fx) AS x;
SELECT Prueba = N'd. dos lideres', SoloTecnicos = @d1, SoloQARE = @d2;
IF @d1 <> 0 OR @d2 <> 0 SET @falla = ISNULL(@falla + N'; ', N'') + N'd. dos lideres';
SELECT @d1 = COUNT(*) FROM (
    SELECT CodigoTicket FROM dbo.tvf_QARE_CalidadCaptura(@c1, NULL, @l1)
    WHERE FechaFirmaSolucion >= @Fi AND FechaFirmaSolucion < @Fx
    EXCEPT SELECT CodigoTicket FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, @c1, NULL, @l1)) AS x;
SELECT @d2 = COUNT(*) FROM (
    SELECT CodigoTicket FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, @c1, NULL, @l1)
    EXCEPT SELECT CodigoTicket FROM dbo.tvf_QARE_CalidadCaptura(@c1, NULL, @l1)
    WHERE FechaFirmaSolucion >= @Fi AND FechaFirmaSolucion < @Fx) AS x;
SELECT Prueba = N'd. C1 + Lider', SoloTecnicos = @d1, SoloQARE = @d2;
IF @d1 <> 0 OR @d2 <> 0 SET @falla = ISNULL(@falla + N'; ', N'') + N'd. C1 + Lider';
SELECT @d1 = COUNT(*) FROM (
    SELECT CodigoTicket FROM dbo.tvf_QARE_CalidadCaptura(@c1, @g1, @gl)
    WHERE FechaFirmaSolucion >= @Fi AND FechaFirmaSolucion < @Fx
    EXCEPT SELECT CodigoTicket FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, @c1, @g1, @gl)) AS x;
SELECT @d2 = COUNT(*) FROM (
    SELECT CodigoTicket FROM dbo.tvf_CorreoQARE_Base(@Fi, @Ff, @c1, @g1, @gl)
    EXCEPT SELECT CodigoTicket FROM dbo.tvf_QARE_CalidadCaptura(@c1, @g1, @gl)
    WHERE FechaFirmaSolucion >= @Fi AND FechaFirmaSolucion < @Fx) AS x;
SELECT Prueba = N'd. C1 + Grupo + Lider', SoloTecnicos = @d1, SoloQARE = @d2;
IF @d1 <> 0 OR @d2 <> 0 SET @falla = ISNULL(@falla + N'; ', N'') + N'd. C1 + Grupo + Lider';

-- e. Con un filtro, los SP cuentan lo mismo que la funcion y entre si.
INSERT #KpisF (c1, c2, c3, c4, c5, c6, c7) EXEC dbo.usp_QARE_CalidadCaptura_KPIs @FechaInicio = @Fi, @FechaFin = @Ff, @Lideres = @l1;
INSERT #TecF (c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14) EXEC dbo.usp_QARE_CalidadCaptura_Tecnicos @FechaInicio = @Fi, @FechaFin = @Ff, @Lideres = @l1;
IF @conTipo = 1
    INSERT #DetF (c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15) EXEC dbo.usp_QARE_DetalleEvidencia @FechaInicio = @Fi, @FechaFin = @Ff, @Lideres = @l1;
ELSE
    INSERT #DetF (c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14) EXEC dbo.usp_QARE_DetalleEvidencia @FechaInicio = @Fi, @FechaFin = @Ff, @Lideres = @l1;
DECLARE @fTickets bigint, @fFilas bigint, @fPorFirma bigint, @kTot bigint, @tSuma bigint, @dTickets bigint, @dFilas bigint;
SELECT @fTickets = COUNT_BIG(DISTINCT CodigoTicket), @fFilas = COUNT_BIG(*)
FROM dbo.tvf_QARE_CalidadCaptura(NULL, NULL, @l1) WHERE FechaFirmaSolucion >= @Fi AND FechaFirmaSolucion < @Fx;
SELECT @fPorFirma = SUM(n) FROM (SELECT n = COUNT_BIG(DISTINCT CodigoTicket)
    FROM dbo.tvf_QARE_CalidadCaptura(NULL, NULL, @l1)
    WHERE FechaFirmaSolucion >= @Fi AND FechaFirmaSolucion < @Fx AND FirmaSolucion IS NOT NULL
    GROUP BY FirmaSolucion) AS x;
SELECT @kTot = TRY_CONVERT(bigint, c1) FROM #KpisF;
SELECT @tSuma = SUM(TRY_CONVERT(bigint, c2)) FROM #TecF;
SELECT @dTickets = COUNT_BIG(DISTINCT c1), @dFilas = COUNT_BIG(*) FROM #DetF;
SELECT Prueba = N'e. con Lider = ' + ISNULL(@l1, N'(ninguno)'), Funcion_tickets = @fTickets, KPIs_total = @kTot,
       Detalle_tickets = @dTickets, Funcion_filas = @fFilas, Detalle_filas = @dFilas,
       Funcion_por_firma = @fPorFirma, Tecnicos_suma = @tSuma;
IF ISNULL(@kTot, 0) <> ISNULL(@fTickets, 0) OR ISNULL(@dTickets, 0) <> ISNULL(@fTickets, 0)
   OR ISNULL(@dFilas, 0) <> ISNULL(@fFilas, 0) OR ISNULL(@tSuma, 0) <> ISNULL(@fPorFirma, 0)
    SET @falla = ISNULL(@falla + N'; ', N'') + N'e. los SP filtrados no cuadran con la funcion';

IF @falla IS NOT NULL
BEGIN
    ROLLBACK TRANSACTION;
    SELECT Momento = N'despues (deshecho)', Falla = @falla;
    RAISERROR (N'Migracion 48: NO aplicada, se deshizo todo. Fallo: %s', 16, 1, @falla);
END
ELSE
BEGIN
    COMMIT TRANSACTION;
    PRINT N'Migracion 48: aplicada.';
END;

SELECT @kpis = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_QARE_CalidadCaptura_KPIs')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')),
       @tec  = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_QARE_CalidadCaptura_Tecnicos')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')),
       @pat  = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_QARE_PatronesSolucion')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')),
       @det  = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_QARE_DetalleEvidencia')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')),
       @tvf  = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.tvf_QARE_CalidadCaptura')) COLLATE Latin1_General_BIN2,
    N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N''));

SELECT Momento = N'despues', v.Objeto,
       Estado = CASE WHEN v.Hash IS NULL THEN N'NO EXISTE'
                     WHEN v.Hash IN (v.Pre1, v.Pre2) THEN N'sin sql/48'
                     WHEN v.Hash IN (v.Post1, v.Post2) THEN N'con sql/48'
                     ELSE N'OTRO TEXTO (no es ni el de QA ni el de sql/48)' END,
       Encontrado = CONVERT(varchar(70), v.Hash, 1)
FROM (VALUES (N'KPIs',     @kpis, 0xEBAECA25172A93B09E4DA8A3258D9301E89C6A7EB1C888A562B8696AF4B3D3B1,  0xEBAECA25172A93B09E4DA8A3258D9301E89C6A7EB1C888A562B8696AF4B3D3B1,  0xAEAC56FD01AC97228035430BE08EB898C21476AFFDF4F81C998E0D3FB6FFE3B2,  0xAEAC56FD01AC97228035430BE08EB898C21476AFFDF4F81C998E0D3FB6FFE3B2),
             (N'Tecnicos', @tec,  0x4F5364AE7FAC3FD489F44EDD7679C65109112BB57228D8D7C97C4D7F1061F033,  0x4F5364AE7FAC3FD489F44EDD7679C65109112BB57228D8D7C97C4D7F1061F033,  0x4241A49CEDAD52D3AD521502BAA688F346E108633CDE4E03F35DD184F7828D54,  0x4241A49CEDAD52D3AD521502BAA688F346E108633CDE4E03F35DD184F7828D54),
             (N'Patrones', @pat,  0x2473BF2D7DD50AA17B719F2A7DA025EF8A483433EF2F84F170B64FA8A16E9559,  0x2473BF2D7DD50AA17B719F2A7DA025EF8A483433EF2F84F170B64FA8A16E9559,  0xC973D74C12C68920E9D53C56B5D3141E55CB35D21FFEEF095B4AFE0FA759959A,  0xC973D74C12C68920E9D53C56B5D3141E55CB35D21FFEEF095B4AFE0FA759959A),
             (N'Detalle',  @det,  0x39AAF29386370C5BF87B2EE2843B4163907216C3809C501B0D5A8E8954FD3115, 0xD7AC3BB0EA0DB1897F20BF73E702A70CD804E24438B8140BA7BF62D0112B2A47, 0x87A5A7B35EAC3A3E5BE6F3720ABE2F37E8DDE42B28A9F2DA5391062DDE8C233D, 0xD335F78CF58BE0E0B61187D86CD9CC9AA813D422B349C3D9FCB80C1861A4F394),
             (N'tvf_QARE_CalidadCaptura', @tvf, NULL, NULL, 0x63A59F23396CE31C406A41D16AF37150664A456D3478A9EDAAEAA8864ADCE467, 0x63A59F23396CE31C406A41D16AF37150664A456D3478A9EDAAEAA8864ADCE467))
     AS v (Objeto, Hash, Pre1, Pre2, Post1, Post2);
SET NOEXEC OFF;
