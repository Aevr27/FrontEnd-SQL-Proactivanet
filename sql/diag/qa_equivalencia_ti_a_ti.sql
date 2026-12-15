/* =====================================================================================
   qa_equivalencia_ti_a_ti.sql  -  SOLO LECTURA.  Base: Tickets_Proactivanet
   GENERADO (historial git 8eb0059) por Claude outputs/prototipo_ti/TiBenchLocalDb.cs (--qa) a partir de los
   textos EXACTOS que manda C#; no editar a mano los literales.

   P0  hash, largo y fecha de las vistas y funciones de las que dependen las lecturas.
       P0b texto COMPLETO de dbo.vw_Tickets en trozos de 200 caracteres (no se corta en
       ningun modo de SSMS) y P0c, sobre los datos: filas donde Calendar_Year /
       Calendar_Month / Calendar_YearMonth NO son YEAR / MONTH / 'aaaa-mm' de
       FechaRegistro (vw_TicketsMesBase toma Anio y Mes de ahi; las lecturas nuevas, de
       FechaRegistro).
   P1  TI a TI: la lectura de UNA pasada (ExperienciaQueries.ConsultaTIaTI) contra las
       DOS de antes (vw_TicketsSlotsBase / vw_TicketsMesBase + JOIN dbo.Tickets).
       Exige las mismas filas (EsMes, Periodo, Llave EXACTA en bytes, Ti, TiPermisos).
   P2  Pestana principal: SLOT + mes en una pasada (LECTURA_COMBINADA, ya con la
       exclusion SorIA 'Desk, Smart' del WHERE de vw_TicketsMesBase) contra las vistas
       (LECTURA_SLOT_CAT + vw_TBMesCAT). Mismas exigencias, 7 campos.
       P2b cuantos tickets quita hoy esa exclusion en cada vista base (si es 0, P2 no
       la ejercita con los datos de hoy; la prueba de los tres Estados esta en LocalDB).
   P3  Benchmark OPCIONAL (@reps = 0: no corre): rondas alternadas de las cinco
       lecturas; elapsed, CPU y lecturas logicas, con medianas.

   Solo SELECT, sp_executesql y #tablas de sesion. Ninguna escritura en la base,
   ningun DDL, ningun cambio de configuracion.
   Permisos: db_datareader + EXECUTE en dbo.fn_NormalizaCategoria y dbo.fn_CategoriaC1.
   Costo aproximado: P0c+P2b ~10 s; P1+P2 ~25 s; P3 ~(14 + 3 + 3 + 3.5 + 4) s por ronda.
   Fuera de pico (:10-:45). En SSMS: Resultados en cuadricula (Ctrl+D).
   Correr con:  sqlcmd -S <servidor> -d Tickets_Proactivanet -E -I -s "|" -y 0 -f 65001 -i <archivo> -o salida.txt
   ===================================================================================== */
SET NOCOUNT ON;

DECLARE @reps INT = 0;
DECLARE @anio INT = YEAR(DATEADD(HOUR, -6, SYSUTCDATETIME()));
DECLARE @p NVARCHAR(400) = N'@anio INT, @TiServicio NVARCHAR(200), @TiCliente NVARCHAR(100), @TiPermisos NVARCHAR(200)';
DECLARE @svc NVARCHAR(200) = N'S-Servicios TI', @cli NVARCHAR(100) = N'%OAT%', @perm NVARCHAR(200) = N'S-Acceso Aplicaciones - Permisos';

DECLARE @sqlTiSlot NVARCHAR(MAX) = N'SELECT Periodo = b.Slot, Llave = b.CategoriaV2, Ti = COUNT_BIG(*),        TiPermisos = SUM(CASE WHEN x.Clase = 2 THEN 1 ELSE 0 END) FROM dbo.vw_TicketsSlotsBase AS b INNER JOIN dbo.Tickets AS t ON t.CodigoTicket = b.CodigoTicket CROSS APPLY (SELECT Clase = (CASE WHEN LTRIM(RTRIM(b.TipoTicket)) COLLATE Latin1_General_CI_AI = N''Peticion de Servicio'' AND (LTRIM(RTRIM(b.C1)) COLLATE Latin1_General_CI_AI = @TiServicio OR (t.Cliente COLLATE Latin1_General_CI_AI LIKE @TiCliente AND NOT (ISNULL(t.Tienda, N'''') LIKE N''[0-9]%'' OR ISNULL(t.Tienda, N'''') LIKE N''City Club%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cedis%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cad[ 0-9]%'' OR (ISNULL(t.Tienda, N'''') LIKE N''%[0-9]%'' AND ISNULL(t.Tienda, N'''') NOT LIKE N''%[\]%'')))) THEN CASE WHEN LTRIM(RTRIM(b.C1)) COLLATE Latin1_General_CI_AI = @TiPermisos THEN 2 ELSE 1 END ELSE 0 END)) AS x WHERE x.Clase <> 0 GROUP BY b.Slot, b.CategoriaV2';
DECLARE @sqlTiMes NVARCHAR(MAX) = N'SELECT Periodo = b.Mes, Llave = b.CategoriaV2, Ti = COUNT_BIG(*),        TiPermisos = SUM(CASE WHEN x.Clase = 2 THEN 1 ELSE 0 END) FROM dbo.vw_TicketsMesBase AS b INNER JOIN dbo.Tickets AS t ON t.CodigoTicket = b.CodigoTicket CROSS APPLY (SELECT Clase = (CASE WHEN LTRIM(RTRIM(b.TipoTicket)) COLLATE Latin1_General_CI_AI = N''Peticion de Servicio'' AND (LTRIM(RTRIM(b.C1)) COLLATE Latin1_General_CI_AI = @TiServicio OR (t.Cliente COLLATE Latin1_General_CI_AI LIKE @TiCliente AND NOT (ISNULL(t.Tienda, N'''') LIKE N''[0-9]%'' OR ISNULL(t.Tienda, N'''') LIKE N''City Club%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cedis%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cad[ 0-9]%'' OR (ISNULL(t.Tienda, N'''') LIKE N''%[0-9]%'' AND ISNULL(t.Tienda, N'''') NOT LIKE N''%[\]%'')))) THEN CASE WHEN LTRIM(RTRIM(b.C1)) COLLATE Latin1_General_CI_AI = @TiPermisos THEN 2 ELSE 1 END ELSE 0 END)) AS x WHERE x.Clase <> 0 AND b.Anio = @anio GROUP BY b.Mes, b.CategoriaV2';
DECLARE @sqlTiNueva NVARCHAR(MAX) = N'SELECT EsMes = GROUPING(g.Slot),        Periodo = CASE WHEN GROUPING(g.Slot) = 0 THEN g.Slot ELSE g.Mes END,        Llave = g.Llave, Ti = SUM(g.Ti), TiPermisos = SUM(g.TiPermisos) FROM (SELECT c.Slot, c.Mes, Llave = dbo.fn_NormalizaCategoria(c.Categoria COLLATE DATABASE_DEFAULT),              Ti = CASE WHEN k.C1 = @TiServicio THEN c.Pet ELSE c.PetOat END,              TiPermisos = CASE WHEN k.C1 = @TiPermisos THEN c.PetOat ELSE 0 END       FROM (SELECT t.Slot,                    Mes = CASE WHEN YEAR(t.FechaRegistro) = @anio THEN MONTH(t.FechaRegistro) END,                    Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2,                    Pet = COUNT_BIG(*),                    PetOat = SUM(CASE WHEN (t.Cliente COLLATE Latin1_General_CI_AI LIKE @TiCliente AND NOT (ISNULL(t.Tienda, N'''') LIKE N''[0-9]%'' OR ISNULL(t.Tienda, N'''') LIKE N''City Club%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cedis%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cad[ 0-9]%'' OR (ISNULL(t.Tienda, N'''') LIKE N''%[0-9]%'' AND ISNULL(t.Tienda, N'''') NOT LIKE N''%[\]%''))) THEN 1 ELSE 0 END)             FROM dbo.vw_Tickets AS t             WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL               AND LTRIM(RTRIM(t.Tipo)) COLLATE Latin1_General_CI_AI = N''Peticion de Servicio''             GROUP BY t.Slot, CASE WHEN YEAR(t.FechaRegistro) = @anio THEN MONTH(t.FechaRegistro) END,                      CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS c       CROSS APPLY (SELECT C1 = LTRIM(RTRIM(dbo.fn_CategoriaC1(c.Categoria COLLATE DATABASE_DEFAULT)))                                COLLATE Latin1_General_CI_AI) AS k) AS g GROUP BY GROUPING SETS ((g.Slot, g.Llave), (g.Mes, g.Llave)) HAVING SUM(g.Ti) > 0 AND (GROUPING(g.Slot) = 0 OR g.Mes IS NOT NULL) ORDER BY EsMes, Llave, Periodo';
DECLARE @sqlCompleta NVARCHAR(MAX) = N'SELECT Periodo = g.Slot, Llave = g.Llave,        Inc = SUM(g.Inc), SorInc = SUM(g.SorInc), Pet = SUM(g.Pet), SorPet = SUM(g.SorPet), Total = SUM(g.Total) FROM (SELECT c.Slot, Llave = dbo.fn_NormalizaCategoria(c.Categoria COLLATE DATABASE_DEFAULT),              c.Inc, c.SorInc, c.Pet, c.SorPet, c.Total       FROM (SELECT t.Slot,                    Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2,                    Inc = SUM(CASE WHEN x.TipoTicket = N''Incidencia'' THEN 1 ELSE 0 END),                    SorInc = SUM(CASE WHEN x.TipoTicket = N''SorIA Incidentes'' THEN 1 ELSE 0 END),                    Pet = SUM(CASE WHEN x.TipoTicket IN (N''Petici' + NCHAR(243) + N'n de Servicio'', N''Peticion de Servicio'') THEN 1 ELSE 0 END),                    SorPet = SUM(CASE WHEN x.TipoTicket = N''SorIA Peticiones'' THEN 1 ELSE 0 END),                    Total = COUNT_BIG(*)             FROM dbo.vw_Tickets AS t             CROSS APPLY (SELECT TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''''), N''Sin tipo'')) AS x             WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL               AND NOT (t.Tipo IN (''SorIA Peticiones'', ''SorIA Incidentes'')                        AND ISNULL(t.FirmaSolucion, '''') = ''Desk, Smart''                        AND t.Estado <> ''Rechazada'')             GROUP BY t.Slot, CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS c) AS g GROUP BY g.Slot, g.Llave ORDER BY g.Llave DESC, g.Slot DESC';
DECLARE @sqlMesVista NVARCHAR(MAX) = N'SELECT Periodo = Mes, Llave = [Categoria V2], Inc = SUM(ISNULL([Incidencia], 0)), SorInc = SUM(ISNULL([SorIA Incidentes], 0)), Pet = SUM(ISNULL([Petici' + NCHAR(243) + N'n de Servicio], 0)), SorPet = SUM(ISNULL([SorIA Peticiones], 0)), Total = SUM([Total general]) FROM dbo.vw_TBMesCAT WHERE Anio = @anio GROUP BY Mes, [Categoria V2]';
DECLARE @sqlCombinada NVARCHAR(MAX) = N'SELECT EsMes = GROUPING(g.Slot), Periodo = CASE WHEN GROUPING(g.Slot) = 0 THEN g.Slot ELSE g.Mes END, Llave = g.Llave,        Inc = SUM(g.Inc), SorInc = SUM(g.SorInc), Pet = SUM(g.Pet), SorPet = SUM(g.SorPet), Total = SUM(g.Total) FROM (SELECT c.Slot, c.Mes, c.EnSlot, Llave = dbo.fn_NormalizaCategoria(c.Categoria COLLATE DATABASE_DEFAULT),              c.Inc, c.SorInc, c.Pet, c.SorPet, c.Total       FROM (SELECT t.Slot, Mes = CASE WHEN YEAR(t.FechaRegistro) = @anio THEN MONTH(t.FechaRegistro) END,                    EnSlot = CASE WHEN t.Slot IS NOT NULL AND NOT (t.Tipo IN (''SorIA Peticiones'', ''SorIA Incidentes'')                                  AND ISNULL(t.FirmaSolucion, '''') = ''Desk, Smart'' AND t.Estado <> ''Rechazada'') THEN 1 ELSE 0 END,                    Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2,                    Inc = SUM(CASE WHEN x.TipoTicket = N''Incidencia'' THEN 1 ELSE 0 END),                    SorInc = SUM(CASE WHEN x.TipoTicket = N''SorIA Incidentes'' THEN 1 ELSE 0 END),                    Pet = SUM(CASE WHEN x.TipoTicket IN (N''Petici' + NCHAR(243) + N'n de Servicio'', N''Peticion de Servicio'') THEN 1 ELSE 0 END),                    SorPet = SUM(CASE WHEN x.TipoTicket = N''SorIA Peticiones'' THEN 1 ELSE 0 END),                    Total = COUNT_BIG(*)             FROM dbo.vw_Tickets AS t             CROSS APPLY (SELECT TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''''), N''Sin tipo'')) AS x             WHERE t.FechaRegistro IS NOT NULL               AND NOT (t.Tipo IN (''SorIA Peticiones'', ''SorIA Incidentes'')                        AND ISNULL(t.FirmaSolucion, '''') = ''Desk, Smart'' AND t.Estado <> ''Rechazada'')             GROUP BY t.Slot, CASE WHEN YEAR(t.FechaRegistro) = @anio THEN MONTH(t.FechaRegistro) END,                      CASE WHEN t.Slot IS NOT NULL AND NOT (t.Tipo IN (''SorIA Peticiones'', ''SorIA Incidentes'')                           AND ISNULL(t.FirmaSolucion, '''') = ''Desk, Smart'' AND t.Estado <> ''Rechazada'') THEN 1 ELSE 0 END,                      CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS c) AS g GROUP BY GROUPING SETS ((g.EnSlot, g.Slot, g.Llave), (g.Mes, g.Llave)) HAVING (GROUPING(g.Slot) = 0 AND g.EnSlot = 1) OR (GROUPING(g.Slot) = 1 AND g.Mes IS NOT NULL) ORDER BY EsMes, Llave DESC, Periodo DESC';

IF OBJECT_ID(N'tempdb..#ti_o') IS NOT NULL DROP TABLE #ti_o;
IF OBJECT_ID(N'tempdb..#ti_n') IS NOT NULL DROP TABLE #ti_n;
IF OBJECT_ID(N'tempdb..#vo') IS NOT NULL DROP TABLE #vo;
IF OBJECT_ID(N'tempdb..#vn') IS NOT NULL DROP TABLE #vn;
IF OBJECT_ID(N'tempdb..#bench') IS NOT NULL DROP TABLE #bench;
IF OBJECT_ID(N'tempdb..#sink_ti') IS NOT NULL DROP TABLE #sink_ti;
IF OBJECT_ID(N'tempdb..#sink_v') IS NOT NULL DROP TABLE #sink_v;

/* ---------------- P0: definiciones ---------------- */
SELECT Paso = 'P0', Objeto = v.Nombre, Existe = CASE WHEN OBJECT_ID(v.Nombre) IS NULL THEN 0 ELSE 1 END,
       Caracteres = LEN(OBJECT_DEFINITION(OBJECT_ID(v.Nombre))),
       Sha256 = CONVERT(VARCHAR(66), HASHBYTES('SHA2_256', OBJECT_DEFINITION(OBJECT_ID(v.Nombre))), 1),
       Modificado = o.modify_date, Inlineable = m.is_inlineable
FROM (VALUES (N'dbo.vw_Tickets'), (N'dbo.vw_TicketsSlotsBase'), (N'dbo.vw_TicketsMesBase'), (N'dbo.vw_TBSlotCAT'),
             (N'dbo.vw_TBMesCAT'), (N'dbo.fn_NormalizaCategoria'), (N'dbo.fn_CategoriaC1'), (N'dbo.fn_ClaveTicket')) AS v(Nombre)
LEFT JOIN sys.objects AS o ON o.object_id = OBJECT_ID(v.Nombre)
LEFT JOIN sys.sql_modules AS m ON m.object_id = OBJECT_ID(v.Nombre);

;WITH n AS (SELECT TOP (500) i = ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 FROM sys.all_objects)
SELECT Paso = 'P0b vw_Tickets', Trozo = n.i + 1,
       Texto = REPLACE(REPLACE(SUBSTRING(OBJECT_DEFINITION(OBJECT_ID(N'dbo.vw_Tickets')), n.i * 200 + 1, 200), CHAR(13), N''), CHAR(10), N' | ')
FROM n
WHERE n.i * 200 < LEN(OBJECT_DEFINITION(OBJECT_ID(N'dbo.vw_Tickets')))
ORDER BY n.i;

SELECT Paso = 'P0c Calendar_* vs FechaRegistro', FilasConFecha = COUNT_BIG(*),
       AnioDistinto = SUM(CASE WHEN CONVERT(INT, Calendar_Year) = YEAR(FechaRegistro) THEN 0 ELSE 1 END),
       MesDistinto = SUM(CASE WHEN CONVERT(INT, Calendar_Month) = MONTH(FechaRegistro) THEN 0 ELSE 1 END),
       AnioMesDistinto = SUM(CASE WHEN CONVERT(VARCHAR(7), Calendar_YearMonth) = CONVERT(CHAR(7), FechaRegistro, 126) THEN 0 ELSE 1 END)
FROM dbo.vw_Tickets
WHERE FechaRegistro IS NOT NULL;

DECLARE @corte0 DATETIME2(0) = (SELECT MAX(FechaUltimaCargaDW) FROM dbo.Tickets);

/* ---------------- P1: TI a TI ---------------- */
CREATE TABLE #ti_o (EsMes INT NULL, Periodo INT NULL, Llave NVARCHAR(500) NULL, Ti BIGINT NULL, TiPermisos BIGINT NULL);
CREATE TABLE #ti_n (EsMes INT NULL, Periodo INT NULL, Llave NVARCHAR(500) NULL, Ti BIGINT NULL, TiPermisos BIGINT NULL);
INSERT #ti_o (Periodo, Llave, Ti, TiPermisos) EXEC sp_executesql @sqlTiSlot, @p, @anio, @svc, @cli, @perm;
UPDATE #ti_o SET EsMes = 0 WHERE EsMes IS NULL;
INSERT #ti_o (Periodo, Llave, Ti, TiPermisos) EXEC sp_executesql @sqlTiMes, @p, @anio, @svc, @cli, @perm;
UPDATE #ti_o SET EsMes = 1 WHERE EsMes IS NULL;
INSERT #ti_n (EsMes, Periodo, Llave, Ti, TiPermisos) EXEC sp_executesql @sqlTiNueva, @p, @anio, @svc, @cli, @perm;
-- Las filas sin periodo o sin llave no llegan al payload (C# las salta) en ninguna de las dos.
DELETE #ti_o WHERE Periodo IS NULL OR Llave IS NULL;
DELETE #ti_n WHERE Periodo IS NULL OR Llave IS NULL;

;WITH o AS (SELECT EsMes, Periodo, B = CONVERT(VARBINARY(1000), Llave), L = DATALENGTH(Llave), Ti, TiPermisos FROM #ti_o),
      n AS (SELECT EsMes, Periodo, B = CONVERT(VARBINARY(1000), Llave), L = DATALENGTH(Llave), Ti, TiPermisos FROM #ti_n)
SELECT Paso = 'P1', Prueba = 'TI una pasada = TI de antes (SLOT y mes)',
       Resultado = CASE WHEN (SELECT COUNT(*) FROM (SELECT * FROM o EXCEPT SELECT * FROM n) x) = 0
                         AND (SELECT COUNT(*) FROM (SELECT * FROM n EXCEPT SELECT * FROM o) x) = 0
                         AND (SELECT COUNT(*) FROM o) = (SELECT COUNT(*) FROM n) THEN 'PASS' ELSE 'FAIL' END,
       FilasAntes = (SELECT COUNT(*) FROM o), FilasNueva = (SELECT COUNT(*) FROM n),
       Faltan = (SELECT COUNT(*) FROM (SELECT * FROM o EXCEPT SELECT * FROM n) x),
       Sobran = (SELECT COUNT(*) FROM (SELECT * FROM n EXCEPT SELECT * FROM o) x),
       TiSlotAntes = (SELECT SUM(Ti) FROM o WHERE EsMes = 0), TiSlotNueva = (SELECT SUM(Ti) FROM n WHERE EsMes = 0),
       TiMesAntes = (SELECT SUM(Ti) FROM o WHERE EsMes = 1), TiMesNueva = (SELECT SUM(Ti) FROM n WHERE EsMes = 1),
       PermisosAntes = (SELECT SUM(TiPermisos) FROM o), PermisosNueva = (SELECT SUM(TiPermisos) FROM n);

-- Detalle de diferencias (vacio si PASS).
SELECT TOP (50) Paso = 'P1 dif', Lado = 'falta en nueva', * FROM (SELECT EsMes, Periodo, Llave, Ti, TiPermisos FROM #ti_o EXCEPT SELECT EsMes, Periodo, Llave, Ti, TiPermisos FROM #ti_n) x
UNION ALL
SELECT TOP (50) 'P1 dif', 'sobra en nueva', * FROM (SELECT EsMes, Periodo, Llave, Ti, TiPermisos FROM #ti_n EXCEPT SELECT EsMes, Periodo, Llave, Ti, TiPermisos FROM #ti_o) x;

/* ---------------- P2: pestana principal, COMBINADA ---------------- */
CREATE TABLE #vo (EsMes INT NULL, Periodo INT NULL, Llave NVARCHAR(500) NULL, Inc BIGINT, SorInc BIGINT, Pet BIGINT, SorPet BIGINT, Total BIGINT);
CREATE TABLE #vn (EsMes INT NULL, Periodo INT NULL, Llave NVARCHAR(500) NULL, Inc BIGINT, SorInc BIGINT, Pet BIGINT, SorPet BIGINT, Total BIGINT);
INSERT #vo (Periodo, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC sp_executesql @sqlCompleta;
UPDATE #vo SET EsMes = 0 WHERE EsMes IS NULL;
INSERT #vo (Periodo, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC sp_executesql @sqlMesVista, N'@anio INT', @anio;
UPDATE #vo SET EsMes = 1 WHERE EsMes IS NULL;
INSERT #vn (EsMes, Periodo, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC sp_executesql @sqlCombinada, N'@anio INT', @anio;
DELETE #vo WHERE Periodo IS NULL OR Llave IS NULL;
DELETE #vn WHERE Periodo IS NULL OR Llave IS NULL;

;WITH o AS (SELECT EsMes, Periodo, B = CONVERT(VARBINARY(1000), Llave), L = DATALENGTH(Llave), Inc, SorInc, Pet, SorPet, Total FROM #vo),
      n AS (SELECT EsMes, Periodo, B = CONVERT(VARBINARY(1000), Llave), L = DATALENGTH(Llave), Inc, SorInc, Pet, SorPet, Total FROM #vn)
SELECT Paso = 'P2', Prueba = 'COMBINADA = COMPLETA + vw_TBMesCAT',
       Resultado = CASE WHEN (SELECT COUNT(*) FROM (SELECT * FROM o EXCEPT SELECT * FROM n) x) = 0
                         AND (SELECT COUNT(*) FROM (SELECT * FROM n EXCEPT SELECT * FROM o) x) = 0
                         AND (SELECT COUNT(*) FROM o) = (SELECT COUNT(*) FROM n) THEN 'PASS' ELSE 'FAIL' END,
       FilasHoy = (SELECT COUNT(*) FROM o), FilasCombinada = (SELECT COUNT(*) FROM n),
       Faltan = (SELECT COUNT(*) FROM (SELECT * FROM o EXCEPT SELECT * FROM n) x),
       Sobran = (SELECT COUNT(*) FROM (SELECT * FROM n EXCEPT SELECT * FROM o) x),
       TotalSlotHoy = (SELECT SUM(Total) FROM o WHERE EsMes = 0), TotalSlotComb = (SELECT SUM(Total) FROM n WHERE EsMes = 0),
       TotalMesHoy = (SELECT SUM(Total) FROM o WHERE EsMes = 1), TotalMesComb = (SELECT SUM(Total) FROM n WHERE EsMes = 1);

SELECT TOP (50) Paso = 'P2 dif', Lado = 'falta en combinada', * FROM (SELECT EsMes, Periodo, Llave, Inc, SorInc, Pet, SorPet, Total FROM #vo EXCEPT SELECT EsMes, Periodo, Llave, Inc, SorInc, Pet, SorPet, Total FROM #vn) x
UNION ALL
SELECT TOP (50) 'P2 dif', 'sobra en combinada', * FROM (SELECT EsMes, Periodo, Llave, Inc, SorInc, Pet, SorPet, Total FROM #vn EXCEPT SELECT EsMes, Periodo, Llave, Inc, SorInc, Pet, SorPet, Total FROM #vo) x;

SELECT Paso = 'P2b exclusion SorIA Desk, Smart (tickets que quita hoy)',
       MesBase = (SELECT COUNT_BIG(*) FROM dbo.vw_Tickets AS t WHERE t.FechaRegistro IS NOT NULL
                  AND NOT (NOT (t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes') AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart' AND t.Estado <> 'Rechazada'))),
       MesBaseEstadoNull = (SELECT COUNT_BIG(*) FROM dbo.vw_Tickets AS t WHERE t.FechaRegistro IS NOT NULL AND t.Estado IS NULL
                  AND t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes') AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart'),
       DeskSmartEnVwTickets = (SELECT COUNT_BIG(*) FROM dbo.vw_Tickets AS t WHERE ISNULL(t.FirmaSolucion, '') = 'Desk, Smart'),
       VwTicketsMenosMesBase = (SELECT COUNT_BIG(*) FROM dbo.vw_Tickets WHERE FechaRegistro IS NOT NULL) - (SELECT COUNT_BIG(*) FROM dbo.vw_TicketsMesBase);

SELECT Paso = 'P1/P2 estabilidad', Resultado = CASE WHEN @corte0 = (SELECT MAX(FechaUltimaCargaDW) FROM dbo.Tickets) THEN 'OK' ELSE 'REPETIR (corrio un ETL en medio)' END;

/* ---------------- P3: benchmark alternado ---------------- */
CREATE TABLE #bench (Ronda INT, Variante VARCHAR(20), Ms INT, CpuMs INT, Lecturas BIGINT);
CREATE TABLE #sink_ti (EsMes INT NULL, Periodo INT NULL, Llave NVARCHAR(500) NULL, Ti BIGINT NULL, TiPermisos BIGINT NULL);
CREATE TABLE #sink_v (EsMes INT NULL, Periodo INT NULL, Llave NVARCHAR(500) NULL, Inc BIGINT, SorInc BIGINT, Pet BIGINT, SorPet BIGINT, Total BIGINT);
DECLARE @r INT = 0, @i INT, @v VARCHAR(20), @t0 DATETIME2(7), @c0 INT, @l0 BIGINT;
WHILE @r < @reps
BEGIN
    SET @i = 0;
    WHILE @i < 5
    BEGIN
        -- orden rotado por ronda: nadie corre siempre primero
        SET @v = CHOOSE(((@i + @r) % 5) + 1, 'TI_ANTES', 'TI_NUEVA', 'SLOT_COMPLETA', 'MES_VISTA', 'COMBINADA');
        TRUNCATE TABLE #sink_ti; TRUNCATE TABLE #sink_v;
        SELECT @c0 = cpu_time, @l0 = logical_reads FROM sys.dm_exec_requests WHERE session_id = @@SPID;
        SET @t0 = SYSDATETIME();
        IF @v = 'TI_ANTES'
        BEGIN
            INSERT #sink_ti (Periodo, Llave, Ti, TiPermisos) EXEC sp_executesql @sqlTiSlot, @p, @anio, @svc, @cli, @perm;
            INSERT #sink_ti (Periodo, Llave, Ti, TiPermisos) EXEC sp_executesql @sqlTiMes, @p, @anio, @svc, @cli, @perm;
        END
        ELSE IF @v = 'TI_NUEVA'
            INSERT #sink_ti (EsMes, Periodo, Llave, Ti, TiPermisos) EXEC sp_executesql @sqlTiNueva, @p, @anio, @svc, @cli, @perm;
        ELSE IF @v = 'SLOT_COMPLETA'
            INSERT #sink_v (Periodo, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC sp_executesql @sqlCompleta;
        ELSE IF @v = 'MES_VISTA'
            INSERT #sink_v (Periodo, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC sp_executesql @sqlMesVista, N'@anio INT', @anio;
        ELSE
            INSERT #sink_v (EsMes, Periodo, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC sp_executesql @sqlCombinada, N'@anio INT', @anio;
        INSERT #bench (Ronda, Variante, Ms, CpuMs, Lecturas)
        SELECT @r, @v, DATEDIFF(MILLISECOND, @t0, SYSDATETIME()), cpu_time - @c0, logical_reads - @l0
        FROM sys.dm_exec_requests WHERE session_id = @@SPID;
        SET @i += 1;
    END
    SET @r += 1;
END

SELECT Paso = 'P3 rondas', * FROM #bench ORDER BY Ronda, Variante;
SELECT DISTINCT Paso = 'P3 medianas', Variante,
       MedianaMs = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY Ms) OVER (PARTITION BY Variante),
       MedianaCpuMs = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY CpuMs) OVER (PARTITION BY Variante),
       MedianaLecturas = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY Lecturas) OVER (PARTITION BY Variante)
FROM #bench ORDER BY Variante;

DROP TABLE #ti_o; DROP TABLE #ti_n; DROP TABLE #vo; DROP TABLE #vn; DROP TABLE #bench; DROP TABLE #sink_ti; DROP TABLE #sink_v;
