/* =====================================================================================
   diag_backlog_fecha_filtros.sql  -  SOLO LECTURA (ningun INSERT/UPDATE/DELETE/DDL
   sobre tablas de la base; solo tablas temporales # de esta sesion)

   Para que sirve: reporte "con un lider elegido, cambiar la fecha de corte ya no
   cambia el Backlog". El navegador y los handlers ya se comprobaron fuera de la
   base (tools/tests/BacklogFechaFiltrosHeadlessSmoke.js): cada cambio de fecha
   manda fecha_corte nuevo junto con c1/grupos/lideres, y backlog_resumen.ashx /
   backlog_historico.ashx lo pasan como @FechaCorte / @FechaFin. Lo que falta ver
   es la base: la definicion VIVA de los procedimientos y los datos por corte.

   Como correrlo: SSMS, Resultados en CUADRICULA. Opcional: poner en @Lider el
   nombre EXACTO de un lider del filtro (si no, se toma el de mas backlog en el
   ultimo corte) y en @FechaA / @FechaB dos cortes a comparar. Guardar la salida
   FUERA del repo (trae nombres de personas).

     1) Metadatos de los procedimientos y la funcion de lista: fechas, largo y
        hash. Principal se compara con el respaldo del 2026-10-19
        (esquema_bd\respaldos), que si aplica @FechaCorte con los filtros.
     2) Definicion completa de los tres procedimientos (clic en la celda XML).
     3) Cortes y escenarios elegidos.
     4) ESPERADO: conteos directos sobre dbo.CorreoBacklogSnapshot por escenario
        y fecha, con la misma regla de filtro del procedimiento.
     5) OBTENIDO de los dos historicos (un result set cada uno, se capturan con
        INSERT ... EXEC) y su diferencia contra (4) en las dos fechas.
     6) OBTENIDO de usp_CorreoBacklog_Principal para el lider en las dos fechas
        (siete result sets cada uno; comparar el primero, BacklogTotal, con 4).
     7) Datos: tickets del lider en los ultimos 20 cortes y lideres distintos
        por corte, para ver si el lider existe en cortes viejos (Backfill).
     8) Ventana de tendencia x agrupacion, con el lider y sin el: las mismas
        dos llamadas que hace backlog_historico.ashx, con su tiempo y su error.
        Si una tarda mas de 30 s (el CommandTimeout por omision del sitio) o
        falla, el handler responde 500 y el tablero deja las graficas viejas.

   Esperado si la base esta bien: en (5) Diferencia = 0 en todas las filas; en (6)
   BacklogTotal de cada llamada = Esperado de (4) para S1 en esa fecha; en (7) el
   lider aparece en los cortes con cifras que cambian.
   ===================================================================================== */
SET NOCOUNT ON;

DECLARE @Lider  NVARCHAR(200) = NULL;   -- NULL = el de mas backlog en el ultimo corte
DECLARE @FechaB DATE = NULL;            -- NULL = el ultimo corte
DECLARE @FechaA DATE = NULL;            -- NULL = el corte mas cercano a @FechaB - 30 dias

IF @FechaB IS NULL SET @FechaB = (SELECT MAX(FechaCorte) FROM dbo.CorreoBacklogSnapshot);
IF @FechaA IS NULL
    SET @FechaA = (SELECT MAX(FechaCorte) FROM dbo.CorreoBacklogSnapshot
                   WHERE FechaCorte <= DATEADD(DAY, -30, @FechaB));
IF @FechaA IS NULL SET @FechaA = (SELECT MIN(FechaCorte) FROM dbo.CorreoBacklogSnapshot);

IF @Lider IS NULL
    SET @Lider = (SELECT TOP (1) Lider FROM dbo.CorreoBacklogSnapshot
                  WHERE FechaCorte = @FechaB GROUP BY Lider ORDER BY COUNT(*) DESC, Lider);

-- Tres lideres (el elegido + los dos siguientes por volumen), un grupo y un C1
-- del lider: los mismos valores que mandaria el tablero en c1/grupos/lideres.
DECLARE @Lideres3 NVARCHAR(MAX) = @Lider + N',' + ISNULL((
    SELECT STRING_AGG(Lider, N',') FROM (
        SELECT TOP (2) Lider FROM dbo.CorreoBacklogSnapshot
        WHERE FechaCorte = @FechaB AND Lider <> @Lider
        GROUP BY Lider ORDER BY COUNT(*) DESC, Lider) AS x), N'');
DECLARE @Grupo NVARCHAR(400) = (SELECT TOP (1) Grupo FROM dbo.CorreoBacklogSnapshot
    WHERE FechaCorte = @FechaB AND Lider = @Lider GROUP BY Grupo ORDER BY COUNT(*) DESC, Grupo);
DECLARE @C1 NVARCHAR(400) = (SELECT TOP (1) C1 FROM dbo.CorreoBacklogSnapshot
    WHERE FechaCorte = @FechaB AND Lider = @Lider GROUP BY C1 ORDER BY COUNT(*) DESC, C1);

/* 1) Metadatos */
SELECT Objeto          = OBJECT_SCHEMA_NAME(o.object_id) + N'.' + o.name,
       o.type_desc, o.create_date, o.modify_date,
       LargoDefinicion = LEN(m.definition),
       HashSha256      = CONVERT(VARCHAR(66), HASHBYTES('SHA2_256', CAST(m.definition AS VARBINARY(MAX))), 1),
       IgualRespaldo20261019 = CASE WHEN o.name <> N'usp_CorreoBacklog_Principal' THEN NULL
           WHEN CONVERT(VARCHAR(66), HASHBYTES('SHA2_256', CAST(m.definition AS VARBINARY(MAX))), 1)
                = '0x2465E2623994F638EA0DBC8D4DDB71C9C7299A6F677874EA8A2338D778B8A5BB' THEN 1 ELSE 0 END,
       MencionaFechaCorte = CASE WHEN CHARINDEX(N'@FechaCorte', m.definition) > 0 THEN 1 ELSE 0 END,
       MencionaFechaFin   = CASE WHEN CHARINDEX(N'@FechaFin', m.definition) > 0 THEN 1 ELSE 0 END,
       MencionaLideres    = CASE WHEN CHARINDEX(N'@Lideres', m.definition) > 0 THEN 1 ELSE 0 END
FROM sys.objects AS o
INNER JOIN sys.sql_modules AS m ON m.object_id = o.object_id
WHERE o.object_id IN (OBJECT_ID(N'dbo.usp_CorreoBacklog_Principal'),
                      OBJECT_ID(N'dbo.usp_CorreoBacklog_Historico'),
                      OBJECT_ID(N'dbo.usp_CorreoBacklog_HistoricoPorLider'),
                      OBJECT_ID(N'dbo.fn_CorreoBacklog_SplitList'))
ORDER BY o.name;

/* 2) Definiciones completas (clic en la celda) */
SELECT Objeto = o.name,
       Definicion = CAST(N'<?def --' + NCHAR(13) + NCHAR(10)
                         + REPLACE(m.definition, N'?>', N'? >')
                         + NCHAR(13) + NCHAR(10) + N'--?>' AS XML)
FROM sys.objects AS o
INNER JOIN sys.sql_modules AS m ON m.object_id = o.object_id
WHERE o.object_id IN (OBJECT_ID(N'dbo.usp_CorreoBacklog_Principal'),
                      OBJECT_ID(N'dbo.usp_CorreoBacklog_Historico'),
                      OBJECT_ID(N'dbo.usp_CorreoBacklog_HistoricoPorLider'))
ORDER BY o.name;

/* 3) Escenarios: mismos valores que mandaria el tablero */
IF OBJECT_ID('tempdb..#Esc') IS NOT NULL DROP TABLE #Esc;
CREATE TABLE #Esc (Esc VARCHAR(4) PRIMARY KEY, Descripcion NVARCHAR(100),
                   C1 NVARCHAR(MAX) NULL, Grupos NVARCHAR(MAX) NULL, Lideres NVARCHAR(MAX) NULL);
INSERT INTO #Esc VALUES
 ('S0', N'sin filtros',        NULL, NULL,   NULL),
 ('S1', N'un lider',           NULL, NULL,   @Lider),
 ('S2', N'tres lideres',       NULL, NULL,   @Lideres3),
 ('S3', N'lider + grupo',      NULL, @Grupo, @Lider),
 ('S4', N'lider + servicio',   @C1,  NULL,   @Lider),
 ('S5', N'solo grupo',         NULL, @Grupo, NULL),
 ('S6', N'solo servicio',      @C1,  NULL,   NULL),
 ('S7', N'lider+grupo+servicio', @C1, @Grupo, @Lider);

SELECT FechaA = @FechaA, FechaB = @FechaB, e.*
FROM #Esc AS e ORDER BY e.Esc;

/* 4) ESPERADO: misma regla de filtro que el procedimiento (NULL/vacio = sin
      filtro; si no, columna IN fn_CorreoBacklog_SplitList) */
IF OBJECT_ID('tempdb..#Esperado') IS NOT NULL DROP TABLE #Esperado;
SELECT e.Esc, f.FechaCorte, Esperado = COUNT(s.CodigoTicket)
INTO #Esperado
FROM #Esc AS e
CROSS JOIN (VALUES (@FechaA), (@FechaB)) AS f (FechaCorte)
LEFT JOIN dbo.CorreoBacklogSnapshot AS s
       ON s.FechaCorte = f.FechaCorte
      AND (NULLIF(LTRIM(RTRIM(e.C1)), N'')      IS NULL OR s.C1    IN (SELECT Valor FROM dbo.fn_CorreoBacklog_SplitList(e.C1)))
      AND (NULLIF(LTRIM(RTRIM(e.Grupos)), N'')  IS NULL OR s.Grupo IN (SELECT Valor FROM dbo.fn_CorreoBacklog_SplitList(e.Grupos)))
      AND (NULLIF(LTRIM(RTRIM(e.Lideres)), N'') IS NULL OR s.Lider IN (SELECT Valor FROM dbo.fn_CorreoBacklog_SplitList(e.Lideres)))
GROUP BY e.Esc, f.FechaCorte;

SELECT Esc,
       EsperadoA = MAX(CASE WHEN FechaCorte = @FechaA THEN Esperado END),
       EsperadoB = MAX(CASE WHEN FechaCorte = @FechaB THEN Esperado END),
       CambiaEntreFechas = CASE WHEN MAX(CASE WHEN FechaCorte = @FechaA THEN Esperado END)
                                  <> MAX(CASE WHEN FechaCorte = @FechaB THEN Esperado END) THEN 1 ELSE 0 END
FROM #Esperado GROUP BY Esc ORDER BY Esc;

/* 5) OBTENIDO de los historicos, con la misma ventana que manda el handler
      (FechaInicio = FechaFin - 29, granularidad Dia, TopLideres 50) */
IF OBJECT_ID('tempdb..#Hist') IS NOT NULL DROP TABLE #Hist;
IF OBJECT_ID('tempdb..#HistLider') IS NOT NULL DROP TABLE #HistLider;
-- sql_variant conserva el tipo que devuelva el procedimiento: con NVARCHAR un
-- datetime llegaba como 'Dec  3 2026' y no cuadraba con ninguna fecha.
CREATE TABLE #Hist (Periodo SQL_VARIANT, TicketsBacklog INT);
CREATE TABLE #HistLider (FechaCorte DATE, Lider NVARCHAR(200), Tickets INT);
IF OBJECT_ID('tempdb..#Obtenido') IS NOT NULL DROP TABLE #Obtenido;
CREATE TABLE #Obtenido (Esc VARCHAR(4), FechaCorte DATE, Historico INT NULL,
                        HistoricoPorLider INT NULL, Error NVARCHAR(400) NULL);

DECLARE @Esc VARCHAR(4), @eC1 NVARCHAR(MAX), @eGr NVARCHAR(MAX), @eLi NVARCHAR(MAX), @Fin DATE, @Ini DATE;
DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT e.Esc, e.C1, e.Grupos, e.Lideres, f.F
    FROM #Esc AS e CROSS JOIN (VALUES (@FechaA), (@FechaB)) AS f (F);
OPEN c;
FETCH NEXT FROM c INTO @Esc, @eC1, @eGr, @eLi, @Fin;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @Ini = DATEADD(DAY, -29, @Fin);
    TRUNCATE TABLE #Hist; TRUNCATE TABLE #HistLider;
    BEGIN TRY
        INSERT INTO #Hist EXEC dbo.usp_CorreoBacklog_Historico
            @FechaInicio = @Ini, @FechaFin = @Fin, @Granularidad = N'Dia',
            @C1 = @eC1, @Grupos = @eGr, @Lideres = @eLi;
        INSERT INTO #HistLider EXEC dbo.usp_CorreoBacklog_HistoricoPorLider
            @FechaInicio = @Ini, @FechaFin = @Fin, @TopLideres = 50,
            @C1 = @eC1, @Grupos = @eGr, @Lideres = @eLi;
        INSERT INTO #Obtenido (Esc, FechaCorte, Historico, HistoricoPorLider)
        SELECT @Esc, @Fin,
               (SELECT TicketsBacklog FROM #Hist WHERE TRY_CONVERT(DATE, Periodo) = @Fin),
               (SELECT SUM(Tickets) FROM #HistLider WHERE FechaCorte = @Fin);
    END TRY
    BEGIN CATCH
        INSERT INTO #Obtenido (Esc, FechaCorte, Error) VALUES (@Esc, @Fin, ERROR_MESSAGE());
    END CATCH;
    FETCH NEXT FROM c INTO @Esc, @eC1, @eGr, @eLi, @Fin;
END
CLOSE c; DEALLOCATE c;

SELECT o.Esc, o.FechaCorte, x.Esperado, o.Historico, o.HistoricoPorLider,
       DiferenciaHistorico = o.Historico - x.Esperado,
       DiferenciaPorLider  = o.HistoricoPorLider - x.Esperado,
       o.Error
FROM #Obtenido AS o
INNER JOIN #Esperado AS x ON x.Esc = o.Esc AND x.FechaCorte = o.FechaCorte
ORDER BY o.Esc, o.FechaCorte;

/* 6) OBTENIDO de Principal: lider (S1) en FechaA y en FechaB. Siete result
      sets por llamada; el primero (BacklogTotal) debe ser EsperadoA / EsperadoB
      de S1 en (4). */
SELECT Llamada = N'Principal S1 en FechaA', FechaCorte = @FechaA, Lider = @Lider;
EXEC dbo.usp_CorreoBacklog_Principal @FechaCorte = @FechaA, @C1 = NULL, @Grupos = NULL, @Lideres = @Lider;
SELECT Llamada = N'Principal S1 en FechaB', FechaCorte = @FechaB, Lider = @Lider;
EXEC dbo.usp_CorreoBacklog_Principal @FechaCorte = @FechaB, @C1 = NULL, @Grupos = NULL, @Lideres = @Lider;

/* 7) Datos: el lider en los ultimos 20 cortes */
SELECT TOP (20)
       s.FechaCorte,
       TicketsDelLider  = SUM(CASE WHEN s.Lider = @Lider THEN 1 ELSE 0 END),
       TicketsTotales   = COUNT(*),
       LideresDistintos = COUNT(DISTINCT s.Lider),
       Origen = CASE WHEN EXISTS (SELECT 1 FROM dbo.CorreoBacklogEjecucion AS e WHERE e.FechaCorte = s.FechaCorte)
                     THEN N'PrepararCorte (correo)' ELSE N'Backfill' END
FROM dbo.CorreoBacklogSnapshot AS s
GROUP BY s.FechaCorte
ORDER BY s.FechaCorte DESC;

/* 8) Ventana x agrupacion: cuanto tarda y que devuelve cada llamada del handler */
IF OBJECT_ID('tempdb..#Ventana') IS NOT NULL DROP TABLE #Ventana;
CREATE TABLE #Ventana (ConLider BIT, Dias INT, Granularidad NVARCHAR(20),
    MsHistorico INT NULL, FilasHistorico INT NULL, PrimerPeriodo SQL_VARIANT NULL,
    MsPorLider INT NULL, FilasPorLider INT NULL, PrimerCortePorLider DATE NULL, Error NVARCHAR(400) NULL);
DECLARE @cl BIT, @d INT, @g NVARCHAR(20), @li NVARCHAR(MAX), @t0 DATETIME2, @msH INT;
DECLARE v CURSOR LOCAL FAST_FORWARD FOR
    SELECT l.ConLider, d.Dias, g.Gr
    FROM (VALUES (CAST(0 AS BIT)), (CAST(1 AS BIT))) AS l (ConLider)
    CROSS JOIN (VALUES (30), (90), (365)) AS d (Dias)
    CROSS JOIN (VALUES (N'Dia'), (N'Semana'), (N'Mes')) AS g (Gr);
OPEN v;
FETCH NEXT FROM v INTO @cl, @d, @g;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @li = CASE WHEN @cl = 1 THEN @Lider END;
    SET @Ini = DATEADD(DAY, -(@d - 1), @FechaB);
    TRUNCATE TABLE #Hist; TRUNCATE TABLE #HistLider; SET @msH = NULL;
    BEGIN TRY
        SET @t0 = SYSDATETIME();
        INSERT INTO #Hist EXEC dbo.usp_CorreoBacklog_Historico
            @FechaInicio = @Ini, @FechaFin = @FechaB, @Granularidad = @g,
            @C1 = NULL, @Grupos = NULL, @Lideres = @li;
        SET @msH = DATEDIFF(MILLISECOND, @t0, SYSDATETIME());
        SET @t0 = SYSDATETIME();
        INSERT INTO #HistLider EXEC dbo.usp_CorreoBacklog_HistoricoPorLider
            @FechaInicio = @Ini, @FechaFin = @FechaB, @TopLideres = 50,
            @C1 = NULL, @Grupos = NULL, @Lideres = @li;
        INSERT INTO #Ventana
        SELECT @cl, @d, @g, @msH, (SELECT COUNT(*) FROM #Hist),
               (SELECT TOP (1) Periodo FROM #Hist ORDER BY TRY_CONVERT(DATE, Periodo)),
               DATEDIFF(MILLISECOND, @t0, SYSDATETIME()), (SELECT COUNT(*) FROM #HistLider),
               (SELECT MIN(FechaCorte) FROM #HistLider), NULL;
    END TRY
    BEGIN CATCH
        INSERT INTO #Ventana (ConLider, Dias, Granularidad, MsHistorico, Error)
        VALUES (@cl, @d, @g, @msH, CONCAT(ERROR_NUMBER(), N': ', ERROR_MESSAGE()));
    END CATCH;
    FETCH NEXT FROM v INTO @cl, @d, @g;
END
CLOSE v; DEALLOCATE v;

SELECT * FROM #Ventana ORDER BY ConLider, Dias, Granularidad;

DROP TABLE #Ventana; DROP TABLE #Esc; DROP TABLE #Esperado; DROP TABLE #Hist; DROP TABLE #HistLider; DROP TABLE #Obtenido;
