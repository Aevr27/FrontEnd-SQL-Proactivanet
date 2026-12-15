/* =====================================================================================
   qa_sello_sha2.sql  -  SOLO LECTURA.  Base: Tickets_Proactivanet
   GENERADO (historial git 8eb0059) por Claude outputs/prototipo_resumen/ResumenLocalDbHarness.cs (--generar) con
   los textos EXACTOS de ResumenSql.cs; no editar a mano los literales.

   Mide en QA lo que costaria la frescura del resumen precalculado (diseño B'), sin
   crear nada:
   S0  Entorno: hora, ventana del ETL, aislamiento, tipos de las columnas de la firma,
       columnas que leen las vistas del volumen y texto de vw_Tickets (revision manual).
   S1  Determinismo y estabilidad: la firma SHA2 dos veces seguidas; sellos antes/despues.
   S2  Benchmark (@reps rondas, orden rotado): sello ligero, firma SHA2, firma
       BINARY_CHECKSUM (la anterior), registro de definiciones, barrido del calculo y
       el CALCULO COMPLETO sin escribir (sellos + firma SHA2 antes, barrido, sellos +
       firma SHA2 despues). Tiempo, CPU, lecturas logicas y esperas de ESTA sesion
       (candados = bloqueo sufrido).
   S3  Memoria y derrames a tempdb: un plan real (STATISTICS XML) de cada firma y del
       calculo; uso de tempdb de la sesion si hay permiso.
   S4  Medianas, cociente SHA2 / BINARY_CHECKSUM y cargas del ETL que se cruzaron.

   Solo SELECT, sp_executesql y #tablas de sesion. Ninguna escritura en la base, ningun
   DDL, ningun cambio de configuracion ni de permisos. Lo que pida un permiso que la
   cuenta no tenga sale como "sin permiso" y sigue.
   Permisos: db_datareader + EXECUTE en dbo.fn_NormalizaCategoria y dbo.fn_CategoriaC1;
   SHOWPLAN para S3. Opcionales: VIEW DEFINITION (S0), VIEW SERVER/DATABASE
   PERFORMANCE STATE (esperas y tempdb).

   VENTANA: el ETL de QA corre cada hora (~:00:30 tickets, ~:01 categorias). Correr
   entre :10 y :45 para no cruzarse con el (S4 dice si se cruzo). Lee dbo.Tickets
   completa varias veces con READ COMMITTED (RCSI apagado en QA): mientras lee puede
   esperar, o hacer esperar, a un UPDATE del ETL. Costo esperado: ~2-4 min con @reps = 5.

   Correr en "Results to Grid" o con:
     sqlcmd -S <servidor> -d Tickets_Proactivanet -E -I -s "|" -y 0 -f 65001 -i qa_sello_sha2.sql -o salida.txt
   ("Results to Text" de SSMS corta cada columna a 256 caracteres: S0 y S3 quedarian cortados.)
   ===================================================================================== */
SET NOCOUNT ON;

DECLARE @reps INT = 5;
DECLARE @inicio DATETIME2(0) = SYSDATETIME();
DECLARE @p NVARCHAR(400) = N'@TiServicio NVARCHAR(200), @TiCliente NVARCHAR(100), @TiPermisos NVARCHAR(200)';
DECLARE @svc NVARCHAR(200) = N'S-Servicios TI', @cli NVARCHAR(100) = N'%OAT%', @perm NVARCHAR(200) = N'S-Acceso Aplicaciones - Permisos';

DECLARE @sqlLigero NVARCHAR(MAX) = N'SELECT Corte = MAX(t.FechaUltimaCargaDW), Tickets = COUNT_BIG(*), Versiones = SUM(CONVERT(BIGINT, t.VersionFila)) FROM dbo.Tickets AS t';
DECLARE @sqlFirmaSha2 NVARCHAR(MAX) = N'SELECT Tickets = COUNT_BIG(*),
       FirmaA = SUM(CONVERT(DECIMAL(38, 0), CONVERT(BIGINT, SUBSTRING(h.H, 1, 8)))),
       FirmaB = SUM(CONVERT(DECIMAL(38, 0), CONVERT(BIGINT, SUBSTRING(h.H, 9, 8))))
FROM dbo.Tickets AS t
CROSS APPLY (SELECT H = HASHBYTES(''SHA2_256'',
          ISNULL(CONVERT(BINARY(2), DATALENGTH(t.CodigoTicket)) + CONVERT(VARBINARY(8000), t.CodigoTicket), 0xFFFF)
        + ISNULL(0x01 + CONVERT(BINARY(8), t.FechaRegistro), 0x00)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.Grupo)) + CONVERT(VARBINARY(8000), t.Grupo), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.Categoria)) + CONVERT(VARBINARY(8000), t.Categoria), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.TipoRelacion)) + CONVERT(VARBINARY(8000), t.TipoRelacion), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.Estado)) + CONVERT(VARBINARY(8000), t.Estado), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.FirmaSolucion)) + CONVERT(VARBINARY(8000), t.FirmaSolucion), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.Tipo)) + CONVERT(VARBINARY(8000), t.Tipo), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.Cliente)) + CONVERT(VARBINARY(8000), t.Cliente), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.Tienda)) + CONVERT(VARBINARY(8000), t.Tienda), 0xFFFF)
        + ISNULL(0x01 + CONVERT(BINARY(1), t.Caducada), 0x00))) AS h';
DECLARE @sqlFirmaChecksum NVARCHAR(MAX) = N'SELECT Tickets = COUNT_BIG(*), Firma = SUM(CONVERT(DECIMAL(38, 0), BINARY_CHECKSUM(t.CodigoTicket, t.FechaRegistro, t.Grupo, t.Categoria, t.TipoRelacion, t.Estado, t.FirmaSolucion, t.Tipo, t.Cliente, t.Tienda, t.Caducada)) * (CONVERT(DECIMAL(38, 0), BINARY_CHECKSUM(t.CodigoTicket)) * 2 + 4294967297)) FROM dbo.Tickets AS t';
DECLARE @sqlCalculoDia NVARCHAR(MAX) = N'SELECT f.Fecha, f.Categoria,
       SlotInc    = SUM(CASE WHEN s.EnSlot = 1 AND x.TipoTicket = N''Incidencia'' THEN 1 ELSE 0 END),
       SlotSorInc = SUM(CASE WHEN s.EnSlot = 1 AND x.TipoTicket = N''SorIA Incidentes'' THEN 1 ELSE 0 END),
       SlotPet    = SUM(CASE WHEN s.EnSlot = 1 AND x.TipoTicket IN (N''Petici' + NCHAR(243) + N'n de Servicio'', N''Peticion de Servicio'') THEN 1 ELSE 0 END),
       SlotSorPet = SUM(CASE WHEN s.EnSlot = 1 AND x.TipoTicket = N''SorIA Peticiones'' THEN 1 ELSE 0 END),
       SlotTotal  = SUM(s.EnSlot),
       MesInc     = SUM(CASE WHEN x.TipoTicket = N''Incidencia'' THEN 1 ELSE 0 END),
       MesSorInc  = SUM(CASE WHEN x.TipoTicket = N''SorIA Incidentes'' THEN 1 ELSE 0 END),
       MesPet     = SUM(CASE WHEN x.TipoTicket IN (N''Petici' + NCHAR(243) + N'n de Servicio'', N''Peticion de Servicio'') THEN 1 ELSE 0 END),
       MesSorPet  = SUM(CASE WHEN x.TipoTicket = N''SorIA Peticiones'' THEN 1 ELSE 0 END),
       MesTotal   = COUNT(*),
       TiPet      = SUM(CASE WHEN LTRIM(RTRIM(t.Tipo)) COLLATE Latin1_General_CI_AI = N''Peticion de Servicio'' THEN 1 ELSE 0 END),
       TiPetOat   = SUM(CASE WHEN LTRIM(RTRIM(t.Tipo)) COLLATE Latin1_General_CI_AI = N''Peticion de Servicio'' AND (t.Cliente COLLATE Latin1_General_CI_AI LIKE @TiCliente AND NOT (ISNULL(t.Tienda, N'''') LIKE N''[0-9]%'' OR ISNULL(t.Tienda, N'''') LIKE N''City Club%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cedis%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cad[ 0-9]%'' OR (ISNULL(t.Tienda, N'''') LIKE N''%[0-9]%'' AND ISNULL(t.Tienda, N'''') NOT LIKE N''%[\]%''))) THEN 1 ELSE 0 END)
FROM dbo.vw_Tickets AS t
CROSS APPLY (SELECT Fecha = CONVERT(DATE, t.FechaRegistro),
                    Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS f
CROSS APPLY (SELECT TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''''), N''Sin tipo'')) AS x
CROSS APPLY (SELECT EnSlot = CASE WHEN t.Slot IS NOT NULL
                                   AND NOT (t.Tipo IN (''SorIA Peticiones'', ''SorIA Incidentes'')
                                            AND ISNULL(t.FirmaSolucion, '''') = ''Desk, Smart''
                                            AND t.Estado <> ''Rechazada'') THEN 1 ELSE 0 END) AS s
WHERE t.FechaRegistro IS NOT NULL
  AND NOT (t.Tipo IN (''SorIA Peticiones'', ''SorIA Incidentes'')
           AND ISNULL(t.FirmaSolucion, '''') = ''Desk, Smart''
           AND t.Estado <> ''Rechazada'')
GROUP BY f.Fecha, f.Categoria';
-- El registro de definiciones que compara usp_Exp_ResumenVigente en cada peticion.
DECLARE @sqlDefiniciones NVARCHAR(MAX) = N'SELECT COUNT(*), HASHBYTES(''SHA2_256'', STRING_AGG(CONVERT(VARCHAR(66), HASHBYTES(''SHA2_256'', OBJECT_DEFINITION(OBJECT_ID(o))), 1), ''|''))
FROM (VALUES (N''dbo.vw_Tickets''), (N''dbo.vw_TicketsSlotsBase''), (N''dbo.vw_TicketsMesBase''), (N''dbo.vw_TBSlotCAT''), (N''dbo.vw_TBMesCAT''),
             (N''dbo.fn_NormalizaCategoria''), (N''dbo.fn_CategoriaC1''), (N''dbo.fn_TicketAplica'')) AS v(o)';

IF OBJECT_ID(N'tempdb..#bench') IS NOT NULL DROP TABLE #bench;
IF OBJECT_ID(N'tempdb..#sello') IS NOT NULL DROP TABLE #sello;
IF OBJECT_ID(N'tempdb..#sink') IS NOT NULL DROP TABLE #sink;
IF OBJECT_ID(N'tempdb..#d2') IS NOT NULL DROP TABLE #d2;
IF OBJECT_ID(N'tempdb..#w') IS NOT NULL DROP TABLE #w;

/* ================= S0: entorno ================= */
SELECT Paso = 'S0 entorno', Servidor = @@SERVERNAME, Base = DB_NAME(), Cuenta = SUSER_SNAME(),
       HoraLocal = CONVERT(DATETIME2(0), DATEADD(HOUR, -6, SYSUTCDATETIME())),
       Ventana = CASE WHEN DATEPART(MINUTE, DATEADD(HOUR, -6, SYSUTCDATETIME())) BETWEEN 10 AND 45 THEN 'OK'
                      ELSE 'AVISO: cerca de la carga horaria del ETL; mejor entre :10 y :45' END,
       Tickets = (SELECT COUNT_BIG(*) FROM dbo.Tickets),
       d.is_read_committed_snapshot_on, d.snapshot_isolation_state_desc, d.compatibility_level
FROM sys.databases AS d WHERE d.database_id = DB_ID();

SELECT Paso = 'S0 columnas de la firma', Columna = c.name, Tipo = TYPE_NAME(c.user_type_id), c.max_length, c.is_nullable, c.is_computed,
       Esperado = CASE c.name WHEN N'FechaRegistro' THEN N'datetime2' WHEN N'FechaUltimaCargaDW' THEN N'datetime2' WHEN N'VersionFila' THEN N'int' WHEN N'Caducada' THEN N'bit' ELSE N'nvarchar' END,
       Coincide = CASE WHEN TYPE_NAME(c.user_type_id) = CASE c.name WHEN N'FechaRegistro' THEN N'datetime2' WHEN N'FechaUltimaCargaDW' THEN N'datetime2' WHEN N'VersionFila' THEN N'int' WHEN N'Caducada' THEN N'bit' ELSE N'nvarchar' END THEN 'SI' ELSE 'NO' END
FROM sys.columns AS c
WHERE c.object_id = OBJECT_ID(N'dbo.Tickets')
  AND c.name IN (N'CodigoTicket', N'FechaRegistro', N'Grupo', N'Categoria', N'TipoRelacion', N'Estado', N'FirmaSolucion', N'Tipo', N'Cliente', N'Tienda', N'Caducada',
                 N'FechaUltimaCargaDW', N'VersionFila')
ORDER BY c.name;

-- Columnas de vw_Tickets que leen las vistas base del volumen. Las que entran en un
-- WHERE, un CASE o un GROUP BY que llega a los conteos deben estar en la firma (o ser
-- Slot, que sale de FechaRegistro). Las que solo se SELECCIONAN y nadie usa en el
-- volumen salen "NO - REVISAR" sin ser un problema: en QA (2026-12-03) eran Subestado,
-- TecnicoSegundaLinea y FechaUltimaCargaDW. vw_Tickets es t.*: lo que
-- ELLA filtra se revisa a mano en su texto (siguiente resultado).
BEGIN TRY
    SELECT DISTINCT Paso = 'S0 columnas leidas por las vistas', Vista = v.o, Columna = r.referenced_minor_name,
           EnFirma = CASE WHEN r.referenced_minor_name IN (N'CodigoTicket', N'FechaRegistro', N'Grupo', N'Categoria', N'TipoRelacion', N'Estado',
                                                           N'FirmaSolucion', N'Tipo', N'Cliente', N'Tienda', N'Caducada', N'Slot') THEN 'SI'
                          -- Calendar_*: vw_Tickets las saca de FechaRegistro.
                          WHEN r.referenced_minor_name LIKE N'Calendar[_]%' THEN 'SI (de FechaRegistro)' ELSE 'NO - REVISAR' END
    FROM (VALUES (N'dbo.vw_TicketsSlotsBase'), (N'dbo.vw_TicketsMesBase')) AS v(o)
    CROSS APPLY sys.dm_sql_referenced_entities(v.o, N'OBJECT') AS r
    WHERE r.referenced_minor_name IS NOT NULL AND r.referenced_entity_name IN (N'vw_Tickets', N'Tickets')
    ORDER BY Vista, Columna;
END TRY
BEGIN CATCH SELECT Paso = 'S0 columnas leidas por las vistas', Resultado = N'sin permiso o sin dependencias: ' + ERROR_MESSAGE(); END CATCH;

SELECT Paso = 'S0 texto de vw_Tickets (revisar su WHERE)', Modificado = o.modify_date,
       Sha256 = HASHBYTES('SHA2_256', OBJECT_DEFINITION(o.object_id)),
       Definicion = (SELECT OBJECT_DEFINITION(o.object_id) AS [processing-instruction(definicion)] FOR XML PATH(''), TYPE)
FROM sys.objects AS o WHERE o.object_id = OBJECT_ID(N'dbo.vw_Tickets');

/* ================= S1: determinismo y estabilidad ================= */
CREATE TABLE #sello (Momento VARCHAR(10), Corte DATETIME2(0), Tickets BIGINT, Versiones BIGINT,
                     FirmaTickets BIGINT, FirmaA DECIMAL(38, 0), FirmaB DECIMAL(38, 0));
CREATE TABLE #sink (A SQL_VARIANT NULL, B SQL_VARIANT NULL, C SQL_VARIANT NULL, D SQL_VARIANT NULL);
DECLARE @l TABLE (Corte DATETIME2(0), Tickets BIGINT, Versiones BIGINT);
DECLARE @f TABLE (Tickets BIGINT, FirmaA DECIMAL(38, 0), FirmaB DECIMAL(38, 0));

INSERT @l EXEC sp_executesql @sqlLigero;
INSERT @f EXEC sp_executesql @sqlFirmaSha2;
INSERT #sello SELECT 'antes', l.Corte, l.Tickets, l.Versiones, f.Tickets, f.FirmaA, f.FirmaB FROM @l AS l CROSS JOIN @f AS f;
DELETE @l; DELETE @f;
INSERT @f EXEC sp_executesql @sqlFirmaSha2;
INSERT @l EXEC sp_executesql @sqlLigero;
INSERT #sello SELECT 'despues', l.Corte, l.Tickets, l.Versiones, f.Tickets, f.FirmaA, f.FirmaB FROM @l AS l CROSS JOIN @f AS f;

SELECT Paso = 'S1 sellos', * FROM #sello;
SELECT Paso = 'S1 estabilidad',
       Resultado = CASE WHEN EXISTS (SELECT Corte, Tickets, Versiones FROM #sello WHERE Momento = 'antes'
                                     EXCEPT SELECT Corte, Tickets, Versiones FROM #sello WHERE Momento = 'despues')
                        THEN 'REPETIR: los tickets cambiaron (ETL) entre las dos lecturas'
                        WHEN EXISTS (SELECT FirmaTickets, FirmaA, FirmaB FROM #sello WHERE Momento = 'antes'
                                     EXCEPT SELECT FirmaTickets, FirmaA, FirmaB FROM #sello WHERE Momento = 'despues')
                        THEN 'REVISAR: firma distinta con el sello ligero igual (escritura ajena al ETL, o firma no determinista)'
                        ELSE 'OK' END;

/* ================= S2: benchmark ================= */
-- Esperas de esta sesion (candados = esperar a otro; sin permiso, NULL).
CREATE TABLE #w (EsperaMs BIGINT, CandadoMs BIGINT);
DECLARE @hayEsperas BIT = 1;
BEGIN TRY
    EXEC sp_executesql N'SELECT TOP (1) wait_time_ms FROM sys.dm_exec_session_wait_stats WHERE session_id = @@SPID';
END TRY
BEGIN CATCH SET @hayEsperas = 0; SELECT Paso = 'S2 esperas', Resultado = N'sin permiso: ' + ERROR_MESSAGE(); END CATCH;

CREATE TABLE #bench (Ronda INT, Variante VARCHAR(20), Ms INT, CpuMs INT, Lecturas BIGINT, EsperaMs BIGINT, CandadoMs BIGINT);
CREATE TABLE #d2 (Fecha DATE NOT NULL, Categoria NVARCHAR(500) COLLATE Latin1_General_BIN2 NULL,
    SlotInc INT, SlotSorInc INT, SlotPet INT, SlotSorPet INT, SlotTotal INT,
    MesInc INT, MesSorInc INT, MesPet INT, MesSorPet INT, MesTotal INT, TiPet INT, TiPetOat INT);
DECLARE @r INT = 0, @i INT, @v VARCHAR(20), @c0 INT, @l0 BIGINT, @t0 DATETIME2(7), @w0 BIGINT, @k0 BIGINT;
WHILE @r < @reps
BEGIN
    SET @i = 0;
    WHILE @i < 6
    BEGIN
        SET @v = CHOOSE(((@i + @r) % 6) + 1, 'SELLO_LIGERO', 'FIRMA_SHA2', 'FIRMA_CHECKSUM', 'DEFINICIONES', 'CALCULO_DIA', 'CALCULO_COMPLETO');
        TRUNCATE TABLE #sink;
        TRUNCATE TABLE #w;
        IF @hayEsperas = 1
            INSERT #w EXEC sp_executesql N'SELECT ISNULL(SUM(wait_time_ms), 0), ISNULL(SUM(CASE WHEN wait_type LIKE N''LCK[_]%'' THEN wait_time_ms END), 0)
                                           FROM sys.dm_exec_session_wait_stats WHERE session_id = @@SPID';
        SELECT @w0 = EsperaMs, @k0 = CandadoMs FROM #w;
        SELECT @c0 = cpu_time, @l0 = logical_reads FROM sys.dm_exec_requests WHERE session_id = @@SPID;
        SET @t0 = SYSDATETIME();
        IF @v = 'SELLO_LIGERO'
            INSERT #sink (A, B, C) EXEC sp_executesql @sqlLigero;
        ELSE IF @v = 'FIRMA_SHA2'
            INSERT #sink (A, B, C) EXEC sp_executesql @sqlFirmaSha2;
        ELSE IF @v = 'FIRMA_CHECKSUM'
            INSERT #sink (A, B) EXEC sp_executesql @sqlFirmaChecksum;
        ELSE IF @v = 'DEFINICIONES'
            INSERT #sink (A, B) EXEC sp_executesql @sqlDefiniciones;
        ELSE IF @v = 'CALCULO_DIA'
        BEGIN
            TRUNCATE TABLE #d2;
            INSERT #d2 EXEC sp_executesql @sqlCalculoDia, @p, @svc, @cli, @perm;
        END
        ELSE   -- lo que haria usp_Exp_CalcularResumenVolumen, sin copiar ni publicar
        BEGIN
            INSERT #sink (A, B, C) EXEC sp_executesql @sqlLigero;
            INSERT #sink (A, B, C) EXEC sp_executesql @sqlFirmaSha2;
            TRUNCATE TABLE #d2;
            INSERT #d2 EXEC sp_executesql @sqlCalculoDia, @p, @svc, @cli, @perm;
            INSERT #sink (A, B, C) EXEC sp_executesql @sqlLigero;
            INSERT #sink (A, B, C) EXEC sp_executesql @sqlFirmaSha2;
        END;
        INSERT #bench (Ronda, Variante, Ms, CpuMs, Lecturas)
        SELECT @r, @v, DATEDIFF(MILLISECOND, @t0, SYSDATETIME()), cpu_time - @c0, logical_reads - @l0
        FROM sys.dm_exec_requests WHERE session_id = @@SPID;
        IF @hayEsperas = 1
        BEGIN
            TRUNCATE TABLE #w;
            INSERT #w EXEC sp_executesql N'SELECT ISNULL(SUM(wait_time_ms), 0), ISNULL(SUM(CASE WHEN wait_type LIKE N''LCK[_]%'' THEN wait_time_ms END), 0)
                                           FROM sys.dm_exec_session_wait_stats WHERE session_id = @@SPID';
            UPDATE b SET EsperaMs = w.EsperaMs - @w0, CandadoMs = w.CandadoMs - @k0
            FROM #bench AS b CROSS JOIN #w AS w WHERE b.Ronda = @r AND b.Variante = @v;
        END;
        SET @i += 1;
    END
    SET @r += 1;
END;
SELECT Paso = 'S2 rondas', * FROM #bench ORDER BY Ronda, Variante;

/* ================= S3: memoria y derrames (planes reales) ================= */
-- Cada EXEC devuelve su fila y, aparte, el plan real en XML: en el plan, MemoryGrantInfo
-- (GrantedMemory / MaxUsedMemory, KB) y avisos SpillToTempDb.
SELECT Paso = 'S3 planes reales: siguen FIRMA_SHA2, FIRMA_CHECKSUM y CALCULO_DIA (cada uno con su XML)';
SET STATISTICS XML ON;
EXEC sp_executesql @sqlFirmaSha2;
EXEC sp_executesql @sqlFirmaChecksum;
TRUNCATE TABLE #d2;
INSERT #d2 EXEC sp_executesql @sqlCalculoDia, @p, @svc, @cli, @perm;
SET STATISTICS XML OFF;
BEGIN TRY
    EXEC sp_executesql N'SELECT Paso = ''S3 tempdb de esta sesion (paginas de 8 KB)'', user_objects_alloc_page_count, internal_objects_alloc_page_count,
                                internal_objects_dealloc_page_count
                         FROM sys.dm_db_session_space_usage WHERE session_id = @@SPID';
END TRY
BEGIN CATCH SELECT Paso = 'S3 tempdb', Resultado = N'sin permiso: ' + ERROR_MESSAGE(); END CATCH;

/* ================= S4: medianas y cruces con el ETL ================= */
SELECT DISTINCT Paso = 'S4 medianas', Variante,
       MedianaMs = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY Ms) OVER (PARTITION BY Variante),
       MinMs = MIN(Ms) OVER (PARTITION BY Variante), MaxMs = MAX(Ms) OVER (PARTITION BY Variante),
       MedianaCpuMs = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY CpuMs) OVER (PARTITION BY Variante),
       MedianaLecturas = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY Lecturas) OVER (PARTITION BY Variante),
       MaxCandadoMs = MAX(CandadoMs) OVER (PARTITION BY Variante)
FROM #bench ORDER BY Variante;

SELECT Paso = 'S4 SHA2 / BINARY_CHECKSUM',
       VecesMs = CONVERT(DECIMAL(6, 2), MAX(CASE WHEN Variante = 'FIRMA_SHA2' THEN m END) / NULLIF(MAX(CASE WHEN Variante = 'FIRMA_CHECKSUM' THEN m END), 0)),
       VecesCpu = CONVERT(DECIMAL(6, 2), MAX(CASE WHEN Variante = 'FIRMA_SHA2' THEN c END) / NULLIF(MAX(CASE WHEN Variante = 'FIRMA_CHECKSUM' THEN c END), 0))
FROM (SELECT DISTINCT Variante, m = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY Ms) OVER (PARTITION BY Variante),
                                c = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY CpuMs) OVER (PARTITION BY Variante) FROM #bench) AS x;

BEGIN TRY
    EXEC sp_executesql N'SELECT Paso = ''S4 cargas del ETL durante la medicion'', Proceso, Inicio, Fin, Estatus,
                                Aviso = ''REPETIR fuera de la ventana: el ETL escribio mientras se media''
                         FROM dbo.EtlLog WHERE Fin >= @inicio OR Fin IS NULL AND Inicio >= DATEADD(HOUR, -1, @inicio)
                         ORDER BY Inicio', N'@inicio DATETIME2(0)', @inicio;
END TRY
BEGIN CATCH SELECT Paso = 'S4 cargas del ETL', Resultado = N'sin acceso a dbo.EtlLog: ' + ERROR_MESSAGE(); END CATCH;
SELECT Paso = 'S4 duracion total', Segundos = DATEDIFF(SECOND, @inicio, SYSDATETIME());

DROP TABLE #bench; DROP TABLE #sello; DROP TABLE #sink; DROP TABLE #d2; DROP TABLE #w;
