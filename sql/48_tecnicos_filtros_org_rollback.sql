/* =========================================================================
   sql/48_tecnicos_filtros_org_rollback.sql - Deshace sql/48.

   ESTADO: PROPUESTA, NO EJECUTADA en ninguna base.

   QUE HACE (una transaccion; si algo no cuadra, ROLLBACK y no toca nada)
     1. Comprueba que los cuatro SP y la funcion tienen el texto de sql/48.
     2. Comprueba que nada mas usa dbo.tvf_QARE_CalidadCaptura.
     3. Devuelve los cuatro SP al texto de antes de sql/48 (el Detalle, con o
        sin sql/47, segun cual tenga) y borra la funcion.
     4. Comprueba que el texto guardado es el de antes.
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

   COMO CORRERLO (SSMS, base Tickets_Proactivanet; Results to Text)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'48R';
     y F5 sobre este archivo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'QarePrueba[_]%'
   AND (DB_NAME() <> N'Tickets_Proactivanet'
        OR ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'48R')
BEGIN
    RAISERROR (N'Rollback 48 SIN APROBAR: solo corre en Tickets_Proactivanet con aprobar_migracion = 48R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @ddl_kpis nvarchar(max) = N'ALTER PROCEDURE dbo.usp_QARE_CalidadCaptura_KPIs
    @FechaInicio DATE = NULL,
    @FechaFin    DATE = NULL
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


    FROM dbo.vw_QARE_CalidadCaptura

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
    @Grupo       VARCHAR(250) = NULL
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


    FROM dbo.vw_QARE_CalidadCaptura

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
    @Top           INT = NULL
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

    FROM dbo.vw_QARE_CalidadCaptura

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
    @ClasificacionRespuesta VARCHAR(150) = NULL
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




    FROM dbo.vw_QARE_CalidadCaptura AS q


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
    @ClasificacionRespuesta VARCHAR(150) = NULL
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




    FROM dbo.vw_QARE_CalidadCaptura AS q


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

DECLARE @conTipo bit = CASE WHEN @det = 0xD335F78CF58BE0E0B61187D86CD9CC9AA813D422B349C3D9FCB80C1861A4F394 THEN 1 ELSE 0 END;

IF @kpis = 0xEBAECA25172A93B09E4DA8A3258D9301E89C6A7EB1C888A562B8696AF4B3D3B1 AND @tec = 0x4F5364AE7FAC3FD489F44EDD7679C65109112BB57228D8D7C97C4D7F1061F033 AND @pat = 0x2473BF2D7DD50AA17B719F2A7DA025EF8A483433EF2F84F170B64FA8A16E9559 AND @det IN (0x39AAF29386370C5BF87B2EE2843B4163907216C3809C501B0D5A8E8954FD3115, 0xD7AC3BB0EA0DB1897F20BF73E702A70CD804E24438B8140BA7BF62D0112B2A47) AND @tvf IS NULL
BEGIN
    ROLLBACK TRANSACTION;
    RAISERROR (N'Rollback 48: sql/48 no esta aplicada. No se toca nada.', 16, 1);
    RETURN;
END
ELSE IF @kpis IS NULL OR @tec IS NULL OR @pat IS NULL OR @det IS NULL OR @tvf IS NULL
     OR @kpis <> 0xAEAC56FD01AC97228035430BE08EB898C21476AFFDF4F81C998E0D3FB6FFE3B2 OR @tec <> 0x4241A49CEDAD52D3AD521502BAA688F346E108633CDE4E03F35DD184F7828D54 OR @pat <> 0xC973D74C12C68920E9D53C56B5D3141E55CB35D21FFEEF095B4AFE0FA759959A OR @det NOT IN (0x87A5A7B35EAC3A3E5BE6F3720ABE2F37E8DDE42B28A9F2DA5391062DDE8C233D, 0xD335F78CF58BE0E0B61187D86CD9CC9AA813D422B349C3D9FCB80C1861A4F394) OR @tvf <> 0x63A59F23396CE31C406A41D16AF37150664A456D3478A9EDAAEAA8864ADCE467
BEGIN
    ROLLBACK TRANSACTION;
    RAISERROR (N'Rollback 48: algun objeto no tiene el texto de sql/48. Ningun objeto se modifico; la columna Estado de "antes" dice cual.', 16, 1);
    RETURN;
END
ELSE IF EXISTS (SELECT 1 FROM sys.sql_expression_dependencies AS d
                WHERE d.referenced_id = OBJECT_ID(N'dbo.tvf_QARE_CalidadCaptura')
                  AND d.referencing_id NOT IN (OBJECT_ID(N'dbo.usp_QARE_CalidadCaptura_KPIs'), OBJECT_ID(N'dbo.usp_QARE_CalidadCaptura_Tecnicos'),
                                               OBJECT_ID(N'dbo.usp_QARE_PatronesSolucion'), OBJECT_ID(N'dbo.usp_QARE_DetalleEvidencia')))
BEGIN
    ROLLBACK TRANSACTION;
    RAISERROR (N'Rollback 48: otro objeto usa dbo.tvf_QARE_CalidadCaptura. No se toca nada.', 16, 1);
    RETURN;
END;

EXEC sys.sp_executesql @ddl_kpis;
EXEC sys.sp_executesql @ddl_tec;
EXEC sys.sp_executesql @ddl_pat;
IF @conTipo = 1 EXEC sys.sp_executesql @ddl_det47; ELSE EXEC sys.sp_executesql @ddl_det46;
DROP FUNCTION dbo.tvf_QARE_CalidadCaptura;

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
IF @kpis <> 0xEBAECA25172A93B09E4DA8A3258D9301E89C6A7EB1C888A562B8696AF4B3D3B1 OR @tec <> 0x4F5364AE7FAC3FD489F44EDD7679C65109112BB57228D8D7C97C4D7F1061F033 OR @pat <> 0x2473BF2D7DD50AA17B719F2A7DA025EF8A483433EF2F84F170B64FA8A16E9559 OR @tvf IS NOT NULL
   OR @det <> CASE WHEN @conTipo = 1 THEN 0xD7AC3BB0EA0DB1897F20BF73E702A70CD804E24438B8140BA7BF62D0112B2A47 ELSE 0x39AAF29386370C5BF87B2EE2843B4163907216C3809C501B0D5A8E8954FD3115 END
BEGIN
    ROLLBACK TRANSACTION;
    RAISERROR (N'Rollback 48: el texto guardado no es el de antes de sql/48; se deshizo todo.', 16, 1);
END
ELSE
BEGIN
    COMMIT TRANSACTION;
    PRINT N'Rollback 48: aplicado.';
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
