/* =====================================================================================
   qa_resumen_volumen.sql  -  SOLO LECTURA.  Base: Tickets_Proactivanet
   GENERADO (historial git 8eb0059) por Claude outputs/prototipo_resumen/ResumenLocalDbHarness.cs (--generar) con
   los textos EXACTOS de C# (lecturas en vivo del sitio y SQL del resumen propuesto);
   no editar a mano los literales.

   Resumen precalculado (PROPUESTA, sin objetos en la base): lo arma en #tablas y lo
   compara contra lo que el sitio lee hoy.
   W   Quien escribe en dbo.Tickets: disparadores, modulos, permisos, trabajos del
       Agente, contadores de escritura, cadencia de cargas, bitacora del ETL y
       consistencia HashFila / VersionFila (evidencia de escrituras fuera del ETL).
   R0  Definiciones (hash) y aislamiento de lectura de la base.
   R1  Calculo del resumen (dia x categoria cruda) en #dia / #cat / #dia_id, con tiempos.
   R2  Equivalencia exacta (Llave en bytes) del resumen contra:
         SLOT   = LECTURA_SLOT_CAT (COMPLETA)
         MES    = vw_TBMesCAT, para el año actual y los dos anteriores
         TI     = TI a TI original (dos consultas) y de una pasada, año actual y anterior
   R3  Estabilidad: sello (corte, conteo, VersionFila, firma) antes y despues.
   R4  Benchmark: calculo, sellos y lecturas del resumen (@reps rondas, medianas).
   R5  Espacio: filas y tamaño de una generacion.

   Solo SELECT, sp_executesql y #tablas de sesion. Ninguna escritura en la base,
   ningun DDL, ningun cambio de configuracion. Lo de W que pida permisos que la
   cuenta no tenga (msdb, VIEW DATABASE STATE) sale como "sin permiso" y sigue.
   Permisos: db_datareader + EXECUTE en dbo.fn_NormalizaCategoria y dbo.fn_CategoriaC1.
   Opcionales: VIEW DEFINITION (hashes R0, W2), VIEW DATABASE STATE (W4, R5),
   lectura en msdb (W5).
   Costo aproximado en QA: W ~1 min con @verificarHash = 1 (recalcula HashFila de
   cada ticket; poner 0 para saltarlo); R1+R2 ~1 min; R4 ~@reps x 15 s. Fuera de pico.
   Correr con:  sqlcmd -S <servidor> -d Tickets_Proactivanet -E -I -s "|" -y 0 -f 65001 -i <archivo> -o salida.txt
   ===================================================================================== */
SET NOCOUNT ON;

DECLARE @reps INT = 3;
DECLARE @verificarHash BIT = 1;
DECLARE @anio INT = YEAR(DATEADD(HOUR, -6, SYSUTCDATETIME()));
DECLARE @ahoraUtc DATETIME2(7) = NULL;   -- NULL = la misma hora que usa vw_Tickets
DECLARE @p NVARCHAR(400) = N'@anio INT, @ahoraUtc DATETIME2(7), @TiServicio NVARCHAR(200), @TiCliente NVARCHAR(100), @TiPermisos NVARCHAR(200)';
DECLARE @svc NVARCHAR(200) = N'S-Servicios TI', @cli NVARCHAR(100) = N'%OAT%', @perm NVARCHAR(200) = N'S-Acceso Aplicaciones - Permisos';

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
DECLARE @sqlCalculoCat NVARCHAR(MAX) = N'SELECT CategoriaId = CONVERT(INT, ROW_NUMBER() OVER (ORDER BY d.Categoria)), d.Categoria,
       Llave = dbo.fn_NormalizaCategoria(d.Categoria COLLATE DATABASE_DEFAULT),
       EsServicioTI = CONVERT(BIT, CASE WHEN k.C1 = @TiServicio THEN 1 ELSE 0 END),
       EsPermisos = CONVERT(BIT, CASE WHEN k.C1 = @TiPermisos THEN 1 ELSE 0 END)
FROM (SELECT DISTINCT Categoria FROM #dia) AS d
CROSS APPLY (SELECT C1 = LTRIM(RTRIM(dbo.fn_CategoriaC1(d.Categoria COLLATE DATABASE_DEFAULT))) COLLATE Latin1_General_CI_AI) AS k';
DECLARE @sqlResSlot NVARCHAR(MAX) = N'SELECT Periodo = s.Slot, Llave = c.Llave, Inc = SUM(d.SlotInc), SorInc = SUM(d.SlotSorInc), Pet = SUM(d.SlotPet), SorPet = SUM(d.SlotSorPet), Total = SUM(d.SlotTotal) FROM #dia_id AS d JOIN #cat AS c ON c.CategoriaId = d.CategoriaId CROSS APPLY (SELECT Slot = CONVERT(INT, FLOOR(DATEDIFF(DAY, d.Fecha, DATEADD(HOUR, -6, ISNULL(@ahoraUtc, SYSUTCDATETIME()))) / 30.0))) AS s WHERE d.SlotTotal > 0 GROUP BY s.Slot, c.Llave ORDER BY Llave DESC, Periodo DESC';
DECLARE @sqlResMes NVARCHAR(MAX) = N'SELECT Periodo = MONTH(d.Fecha), Llave = c.Llave, Inc = SUM(d.MesInc), SorInc = SUM(d.MesSorInc), Pet = SUM(d.MesPet), SorPet = SUM(d.MesSorPet), Total = SUM(d.MesTotal) FROM #dia_id AS d JOIN #cat AS c ON c.CategoriaId = d.CategoriaId WHERE d.Fecha >= DATEFROMPARTS(@anio, 1, 1) AND d.Fecha < DATEFROMPARTS(@anio + 1, 1, 1) GROUP BY MONTH(d.Fecha), c.Llave';
DECLARE @sqlResTi NVARCHAR(MAX) = N'SELECT EsMes = GROUPING(g.Slot), Periodo = CASE WHEN GROUPING(g.Slot) = 0 THEN g.Slot ELSE g.Mes END, Llave = g.Llave, Ti = SUM(g.Ti), TiPermisos = SUM(g.TiPermisos) FROM (SELECT Slot = CONVERT(INT, FLOOR(DATEDIFF(DAY, d.Fecha, DATEADD(HOUR, -6, ISNULL(@ahoraUtc, SYSUTCDATETIME()))) / 30.0)),              Mes = CASE WHEN d.Fecha >= DATEFROMPARTS(@anio, 1, 1) AND d.Fecha < DATEFROMPARTS(@anio + 1, 1, 1) THEN MONTH(d.Fecha) END,              Llave = c.Llave,              Ti = CASE WHEN c.EsServicioTI = 1 THEN d.TiPet ELSE d.TiPetOat END,              TiPermisos = CASE WHEN c.EsPermisos = 1 THEN d.TiPetOat ELSE 0 END       FROM #dia_id AS d JOIN #cat AS c ON c.CategoriaId = d.CategoriaId       WHERE d.TiPet > 0) AS g GROUP BY GROUPING SETS ((g.Slot, g.Llave), (g.Mes, g.Llave)) HAVING SUM(g.Ti) > 0 AND (GROUPING(g.Slot) = 0 OR g.Mes IS NOT NULL) ORDER BY EsMes, Llave, Periodo';
DECLARE @sqlCompleta NVARCHAR(MAX) = N'SELECT Periodo = g.Slot, Llave = g.Llave,        Inc = SUM(g.Inc), SorInc = SUM(g.SorInc), Pet = SUM(g.Pet), SorPet = SUM(g.SorPet), Total = SUM(g.Total) FROM (SELECT c.Slot, Llave = dbo.fn_NormalizaCategoria(c.Categoria COLLATE DATABASE_DEFAULT),              c.Inc, c.SorInc, c.Pet, c.SorPet, c.Total       FROM (SELECT t.Slot,                    Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2,                    Inc = SUM(CASE WHEN x.TipoTicket = N''Incidencia'' THEN 1 ELSE 0 END),                    SorInc = SUM(CASE WHEN x.TipoTicket = N''SorIA Incidentes'' THEN 1 ELSE 0 END),                    Pet = SUM(CASE WHEN x.TipoTicket IN (N''Petici' + NCHAR(243) + N'n de Servicio'', N''Peticion de Servicio'') THEN 1 ELSE 0 END),                    SorPet = SUM(CASE WHEN x.TipoTicket = N''SorIA Peticiones'' THEN 1 ELSE 0 END),                    Total = COUNT_BIG(*)             FROM dbo.vw_Tickets AS t             CROSS APPLY (SELECT TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''''), N''Sin tipo'')) AS x             WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL               AND NOT (t.Tipo IN (''SorIA Peticiones'', ''SorIA Incidentes'')                        AND ISNULL(t.FirmaSolucion, '''') = ''Desk, Smart''                        AND t.Estado <> ''Rechazada'')             GROUP BY t.Slot, CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS c) AS g GROUP BY g.Slot, g.Llave ORDER BY g.Llave DESC, g.Slot DESC';
DECLARE @sqlMesVista NVARCHAR(MAX) = N'SELECT Periodo = Mes, Llave = [Categoria V2], Inc = SUM(ISNULL([Incidencia], 0)), SorInc = SUM(ISNULL([SorIA Incidentes], 0)), Pet = SUM(ISNULL([Petici' + NCHAR(243) + N'n de Servicio], 0)), SorPet = SUM(ISNULL([SorIA Peticiones], 0)), Total = SUM([Total general]) FROM dbo.vw_TBMesCAT WHERE Anio = @anio GROUP BY Mes, [Categoria V2]';
DECLARE @sqlTiSlot NVARCHAR(MAX) = N'SELECT Periodo = b.Slot, Llave = b.CategoriaV2, Ti = COUNT_BIG(*),        TiPermisos = SUM(CASE WHEN x.Clase = 2 THEN 1 ELSE 0 END) FROM dbo.vw_TicketsSlotsBase AS b INNER JOIN dbo.Tickets AS t ON t.CodigoTicket = b.CodigoTicket CROSS APPLY (SELECT Clase = (CASE WHEN LTRIM(RTRIM(b.TipoTicket)) COLLATE Latin1_General_CI_AI = N''Peticion de Servicio'' AND (LTRIM(RTRIM(b.C1)) COLLATE Latin1_General_CI_AI = @TiServicio OR (t.Cliente COLLATE Latin1_General_CI_AI LIKE @TiCliente AND NOT (ISNULL(t.Tienda, N'''') LIKE N''[0-9]%'' OR ISNULL(t.Tienda, N'''') LIKE N''City Club%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cedis%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cad[ 0-9]%'' OR (ISNULL(t.Tienda, N'''') LIKE N''%[0-9]%'' AND ISNULL(t.Tienda, N'''') NOT LIKE N''%[\]%'')))) THEN CASE WHEN LTRIM(RTRIM(b.C1)) COLLATE Latin1_General_CI_AI = @TiPermisos THEN 2 ELSE 1 END ELSE 0 END)) AS x WHERE x.Clase <> 0 GROUP BY b.Slot, b.CategoriaV2';
DECLARE @sqlTiMes NVARCHAR(MAX) = N'SELECT Periodo = b.Mes, Llave = b.CategoriaV2, Ti = COUNT_BIG(*),        TiPermisos = SUM(CASE WHEN x.Clase = 2 THEN 1 ELSE 0 END) FROM dbo.vw_TicketsMesBase AS b INNER JOIN dbo.Tickets AS t ON t.CodigoTicket = b.CodigoTicket CROSS APPLY (SELECT Clase = (CASE WHEN LTRIM(RTRIM(b.TipoTicket)) COLLATE Latin1_General_CI_AI = N''Peticion de Servicio'' AND (LTRIM(RTRIM(b.C1)) COLLATE Latin1_General_CI_AI = @TiServicio OR (t.Cliente COLLATE Latin1_General_CI_AI LIKE @TiCliente AND NOT (ISNULL(t.Tienda, N'''') LIKE N''[0-9]%'' OR ISNULL(t.Tienda, N'''') LIKE N''City Club%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cedis%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cad[ 0-9]%'' OR (ISNULL(t.Tienda, N'''') LIKE N''%[0-9]%'' AND ISNULL(t.Tienda, N'''') NOT LIKE N''%[\]%'')))) THEN CASE WHEN LTRIM(RTRIM(b.C1)) COLLATE Latin1_General_CI_AI = @TiPermisos THEN 2 ELSE 1 END ELSE 0 END)) AS x WHERE x.Clase <> 0 AND b.Anio = @anio GROUP BY b.Mes, b.CategoriaV2';
DECLARE @sqlTiNueva NVARCHAR(MAX) = N'SELECT EsMes = GROUPING(g.Slot),        Periodo = CASE WHEN GROUPING(g.Slot) = 0 THEN g.Slot ELSE g.Mes END,        Llave = g.Llave, Ti = SUM(g.Ti), TiPermisos = SUM(g.TiPermisos) FROM (SELECT c.Slot, c.Mes, Llave = dbo.fn_NormalizaCategoria(c.Categoria COLLATE DATABASE_DEFAULT),              Ti = CASE WHEN k.C1 = @TiServicio THEN c.Pet ELSE c.PetOat END,              TiPermisos = CASE WHEN k.C1 = @TiPermisos THEN c.PetOat ELSE 0 END       FROM (SELECT t.Slot,                    Mes = CASE WHEN YEAR(t.FechaRegistro) = @anio THEN MONTH(t.FechaRegistro) END,                    Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2,                    Pet = COUNT_BIG(*),                    PetOat = SUM(CASE WHEN (t.Cliente COLLATE Latin1_General_CI_AI LIKE @TiCliente AND NOT (ISNULL(t.Tienda, N'''') LIKE N''[0-9]%'' OR ISNULL(t.Tienda, N'''') LIKE N''City Club%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cedis%'' OR ISNULL(t.Tienda, N'''') LIKE N''Cad[ 0-9]%'' OR (ISNULL(t.Tienda, N'''') LIKE N''%[0-9]%'' AND ISNULL(t.Tienda, N'''') NOT LIKE N''%[\]%''))) THEN 1 ELSE 0 END)             FROM dbo.vw_Tickets AS t             WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL               AND LTRIM(RTRIM(t.Tipo)) COLLATE Latin1_General_CI_AI = N''Peticion de Servicio''             GROUP BY t.Slot, CASE WHEN YEAR(t.FechaRegistro) = @anio THEN MONTH(t.FechaRegistro) END,                      CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS c       CROSS APPLY (SELECT C1 = LTRIM(RTRIM(dbo.fn_CategoriaC1(c.Categoria COLLATE DATABASE_DEFAULT)))                                COLLATE Latin1_General_CI_AI) AS k) AS g GROUP BY GROUPING SETS ((g.Slot, g.Llave), (g.Mes, g.Llave)) HAVING SUM(g.Ti) > 0 AND (GROUPING(g.Slot) = 0 OR g.Mes IS NOT NULL) ORDER BY EsMes, Llave, Periodo';
DECLARE @sqlSello NVARCHAR(MAX) = N'SELECT Corte = MAX(t.FechaUltimaCargaDW), Tickets = COUNT_BIG(*), Versiones = SUM(CONVERT(BIGINT, t.VersionFila)), Firma = SUM(CONVERT(DECIMAL(38, 0), BINARY_CHECKSUM(t.CodigoTicket, t.FechaRegistro, t.Grupo, t.Categoria, t.TipoRelacion, t.Estado, t.FirmaSolucion, t.Tipo, t.Cliente, t.Tienda)) * (CONVERT(DECIMAL(38, 0), BINARY_CHECKSUM(t.CodigoTicket)) * 2 + 4294967297)) FROM dbo.Tickets AS t';

IF OBJECT_ID(N'tempdb..#dia') IS NOT NULL DROP TABLE #dia;
IF OBJECT_ID(N'tempdb..#cat') IS NOT NULL DROP TABLE #cat;
IF OBJECT_ID(N'tempdb..#dia_id') IS NOT NULL DROP TABLE #dia_id;
IF OBJECT_ID(N'tempdb..#vivo') IS NOT NULL DROP TABLE #vivo;
IF OBJECT_ID(N'tempdb..#res') IS NOT NULL DROP TABLE #res;
IF OBJECT_ID(N'tempdb..#tvivo') IS NOT NULL DROP TABLE #tvivo;
IF OBJECT_ID(N'tempdb..#tres') IS NOT NULL DROP TABLE #tres;
IF OBJECT_ID(N'tempdb..#cmp') IS NOT NULL DROP TABLE #cmp;
IF OBJECT_ID(N'tempdb..#sello') IS NOT NULL DROP TABLE #sello;
IF OBJECT_ID(N'tempdb..#bench') IS NOT NULL DROP TABLE #bench;
IF OBJECT_ID(N'tempdb..#sink') IS NOT NULL DROP TABLE #sink;
IF OBJECT_ID(N'tempdb..#d2') IS NOT NULL DROP TABLE #d2;

/* ================= W: quien escribe en dbo.Tickets ================= */
-- W1 disparadores sobre la tabla (cualquiera cambia filas sin pasar por el ETL).
SELECT Paso = 'W1 disparadores', Disparador = tr.name, Deshabilitado = tr.is_disabled, EnLugarDe = tr.is_instead_of_trigger,
       Eventos = STUFF((SELECT N',' + te.type_desc FROM sys.trigger_events AS te WHERE te.object_id = tr.object_id FOR XML PATH('')), 1, 1, N'')
FROM sys.triggers AS tr WHERE tr.parent_id = OBJECT_ID(N'dbo.Tickets');

-- W2 modulos (procedimientos, funciones, disparadores, vistas) que escriben dbo.Tickets.
-- sys.sql_dependencies (is_updated) solo ve lo que el motor registro; el texto cubre el resto.
SELECT DISTINCT Paso = 'W2 modulos que actualizan (dependencias)', Modulo = OBJECT_SCHEMA_NAME(d.object_id) + N'.' + OBJECT_NAME(d.object_id),
       Tipo = o.type_desc, Modificado = o.modify_date
FROM sys.sql_dependencies AS d JOIN sys.objects AS o ON o.object_id = d.object_id
WHERE d.referenced_major_id = OBJECT_ID(N'dbo.Tickets') AND d.is_updated = 1;

SELECT Paso = 'W2 modulos con texto de escritura', Modulo = OBJECT_SCHEMA_NAME(m.object_id) + N'.' + OBJECT_NAME(m.object_id),
       Tipo = o.type_desc, Modificado = o.modify_date,
       InsertTickets = CASE WHEN m.definition LIKE N'%INSERT%Tickets%' THEN 1 ELSE 0 END,
       UpdateTickets = CASE WHEN m.definition LIKE N'%UPDATE%Tickets%' THEN 1 ELSE 0 END,
       DeleteTickets = CASE WHEN m.definition LIKE N'%DELETE%Tickets%' OR m.definition LIKE N'%TRUNCATE%Tickets%' THEN 1 ELSE 0 END,
       MergeTickets = CASE WHEN m.definition LIKE N'%MERGE%Tickets%' THEN 1 ELSE 0 END
FROM sys.sql_modules AS m JOIN sys.objects AS o ON o.object_id = m.object_id
WHERE m.definition LIKE N'%Tickets%'
  AND (m.definition LIKE N'%INSERT%Tickets%' OR m.definition LIKE N'%UPDATE%Tickets%' OR m.definition LIKE N'%DELETE%Tickets%'
       OR m.definition LIKE N'%MERGE%Tickets%' OR m.definition LIKE N'%TRUNCATE%Tickets%')
ORDER BY Modulo;
-- (W2 es un filtro amplio: incluye modulos que escriben OTRAS tablas *Tickets*; revisar la lista.)

-- W3 quien PUEDE escribir: permisos explicitos y roles con escritura.
SELECT Paso = 'W3 permisos de escritura', Principal = pr.name, TipoPrincipal = pr.type_desc, Permiso = pe.permission_name, Estado = pe.state_desc,
       Sobre = CASE pe.class WHEN 0 THEN N'BASE' WHEN 3 THEN N'ESQUEMA ' + SCHEMA_NAME(pe.major_id) ELSE OBJECT_SCHEMA_NAME(pe.major_id) + N'.' + OBJECT_NAME(pe.major_id) END
FROM sys.database_permissions AS pe JOIN sys.database_principals AS pr ON pr.principal_id = pe.grantee_principal_id
WHERE pe.permission_name IN (N'INSERT', N'UPDATE', N'DELETE', N'ALTER', N'CONTROL')
  AND (pe.class = 0 OR (pe.class = 3 AND pe.major_id = SCHEMA_ID(N'dbo')) OR (pe.class = 1 AND pe.major_id = OBJECT_ID(N'dbo.Tickets')));
SELECT Paso = 'W3 miembros de roles con escritura', Rol = r.name, Miembro = m.name, TipoMiembro = m.type_desc
FROM sys.database_role_members AS rm
JOIN sys.database_principals AS r ON r.principal_id = rm.role_principal_id
JOIN sys.database_principals AS m ON m.principal_id = rm.member_principal_id
WHERE r.name IN (N'db_owner', N'db_datawriter', N'db_ddladmin') ORDER BY r.name, m.name;

-- W4 escrituras reales a la tabla desde el ultimo reinicio (comparar dos corridas).
BEGIN TRY
    EXEC sp_executesql N'SELECT Paso = ''W4 escrituras desde el reinicio'', InicioServidor = (SELECT sqlserver_start_time FROM sys.dm_os_sys_info),
        Indice = i.name, Inserciones = SUM(s.leaf_insert_count), Actualizaciones = SUM(s.leaf_update_count), Borrados = SUM(s.leaf_delete_count + s.leaf_ghost_count)
        FROM sys.dm_db_index_operational_stats(DB_ID(), OBJECT_ID(N''dbo.Tickets''), NULL, NULL) AS s
        JOIN sys.indexes AS i ON i.object_id = s.object_id AND i.index_id = s.index_id
        WHERE s.index_id IN (0, 1) GROUP BY i.name;';
END TRY
BEGIN CATCH SELECT Paso = 'W4 escrituras desde el reinicio', Resultado = N'sin permiso: ' + ERROR_MESSAGE(); END CATCH;

-- W5 trabajos del Agente que mencionan Tickets o el ETL.
BEGIN TRY
    EXEC sp_executesql N'SELECT Paso = ''W5 trabajos del Agente'', Trabajo = j.name, Habilitado = j.enabled, Paso_ = s.step_name, Subsistema = s.subsystem,
        Base = s.database_name, Comando = LEFT(s.command, 400)
        FROM msdb.dbo.sysjobs AS j JOIN msdb.dbo.sysjobsteps AS s ON s.job_id = j.job_id
        WHERE s.command LIKE N''%Tickets%'' OR s.command LIKE N''%etl%'' OR s.command LIKE N''%usp[_]Cargar%'' OR s.command LIKE N''%usp[_]Exp[_]%''
        ORDER BY j.name, s.step_id;';
END TRY
BEGIN CATCH SELECT Paso = 'W5 trabajos del Agente', Resultado = N'sin permiso en msdb: ' + ERROR_MESSAGE(); END CATCH;

-- W6 cadencia de cargas: los ultimos cortes de FechaUltimaCargaDW y cuantas filas tocaron.
SELECT TOP (15) Paso = 'W6 cargas recientes', Corte = FechaUltimaCargaDW, Filas = COUNT_BIG(*)
FROM dbo.Tickets GROUP BY FechaUltimaCargaDW ORDER BY FechaUltimaCargaDW DESC;
SELECT Paso = 'W6 bitacora ETL', Proceso, Corridas = COUNT(*), Ultima = MAX(Inicio), Errores = SUM(CASE WHEN Estatus = N'ERROR' THEN 1 ELSE 0 END)
FROM dbo.EtlLog GROUP BY Proceso;
SELECT TOP (20) Paso = 'W6 bitacora ETL reciente', EtlLogId, Proceso, Inicio, Fin, Modo, FilasApi, FilasStaging, FilasInsertadas, FilasActualizadas, Estatus, Mensaje = LEFT(Mensaje, 300)
FROM dbo.EtlLog ORDER BY Inicio DESC;

-- W7 huellas de escrituras fuera del ETL:
--   HashFila guardado <> el que calcula el upsert (formula de 01_esquema_proactivanet.sql
--   en el repo de integracion; si el desplegado usa otra, saldran casi todas distintas:
--   en ese caso el resultado no prueba nada), y VersionFila - 1 <> filas en TicketsHist.
IF @verificarHash = 1
    SELECT Paso = 'W7 HashFila', Tickets = COUNT_BIG(*),
           HashDistinto = SUM(CASE WHEN h.Calculado <> t.HashFila THEN 1 ELSE 0 END),
           HashNulo = SUM(CASE WHEN t.HashFila IS NULL THEN 1 ELSE 0 END),
           UltimoCorteConHashDistinto = MAX(CASE WHEN h.Calculado <> t.HashFila THEN t.FechaUltimaCargaDW END)
    FROM dbo.Tickets AS t
    CROSS APPLY (SELECT Calculado = HASHBYTES('SHA2_256', CONCAT_WS('|',
        ISNULL(CONVERT(NVARCHAR(20), t.FechaRegistro, 126),''), ISNULL(CONVERT(NVARCHAR(20), t.FechaEstimadaResolucion, 126),''),
        ISNULL(t.SLA,''), ISNULL(t.Grupo,''), ISNULL(t.TecnicoSegundaLinea,''), ISNULL(t.Estado,''), ISNULL(t.Subestado,''),
        ISNULL(t.Prioridad,''), ISNULL(t.Titulo,''), ISNULL(t.Descripcion,''), ISNULL(t.Cliente,''), ISNULL(t.Sucursal,''),
        ISNULL(t.Categoria,''), ISNULL(t.SolucionUsuario,''), ISNULL(CONVERT(NVARCHAR(20), t.FechaFirmaSolucion, 126),''),
        ISNULL(CONVERT(NVARCHAR(20), t.FechaUltimaModificacion, 126),''), ISNULL(CONVERT(NVARCHAR(20), t.FechaFirmaCierre, 126),''),
        ISNULL(t.FirmaCierreRevocacion,''), ISNULL(t.FirmaSolucion,''), ISNULL(t.ResponsableUltimaModificacion,''),
        ISNULL(t.NotificadoPor,''), ISNULL(t.Tipo,''), ISNULL(CONVERT(NVARCHAR(20), t.FechaEstimadaOlaUc, 126),''),
        ISNULL(t.TiempoResolucion,''), ISNULL(t.TiempoAtencionHorasMin,''), ISNULL(t.TiempoPrimeraRespuestaHorasMin,''),
        ISNULL(CONVERT(NVARCHAR(20), t.IntentosSolucion),''), ISNULL(t.TiempoPrimeraRespuesta,''), ISNULL(t.TiempoAtencion,''),
        ISNULL(CONVERT(NVARCHAR(5), t.Caducada),''), ISNULL(t.RegistradoPor,''), ISNULL(t.TipoRelacion,''),
        ISNULL(CONVERT(NVARCHAR(20), t.ReasignacionesGrupo),''), ISNULL(t.CausaRaizGrupos,''), ISNULL(t.CausaRaizFenix,''),
        ISNULL(t.QA_MensajeError,''), ISNULL(t.QA_Frecuencia,''), ISNULL(t.QA_Aplicacion,''), ISNULL(t.QA_PasoAPaso,''),
        ISNULL(t.QARe_Causa,''), ISNULL(t.QARe_UsuarioConfirmo,''), ISNULL(t.QARe_AplicaOtrosCasos,''), ISNULL(t.QARe_GenerarArticulo,''),
        ISNULL(t.QARe_VerificoClasificacion,''), ISNULL(t.QARe_Evidencia,''), ISNULL(t.QARe_DescripcionSolucion,''),
        ISNULL(t.QARe_TipoSolucion,'')))) AS h;

SELECT Paso = 'W7 VersionFila vs TicketsHist', Tickets = COUNT_BIG(*),
       Distintas = SUM(CASE WHEN t.VersionFila - 1 <> ISNULL(h.n, 0) THEN 1 ELSE 0 END),
       MaxVersion = MAX(t.VersionFila)
FROM dbo.Tickets AS t
LEFT JOIN (SELECT CodigoTicket, n = COUNT_BIG(*) FROM dbo.TicketsHist GROUP BY CodigoTicket) AS h ON h.CodigoTicket = t.CodigoTicket;

/* ================= R0: definiciones y aislamiento ================= */
SELECT Paso = 'R0 definiciones', Objeto = v.Nombre, Existe = CASE WHEN OBJECT_ID(v.Nombre) IS NULL THEN 0 ELSE 1 END,
       Sha256 = CONVERT(VARCHAR(66), HASHBYTES('SHA2_256', OBJECT_DEFINITION(OBJECT_ID(v.Nombre))), 1), Modificado = o.modify_date
FROM (VALUES (N'dbo.vw_Tickets'), (N'dbo.vw_TicketsSlotsBase'), (N'dbo.vw_TicketsMesBase'), (N'dbo.vw_TBSlotCAT'),
             (N'dbo.vw_TBMesCAT'), (N'dbo.fn_NormalizaCategoria'), (N'dbo.fn_CategoriaC1')) AS v(Nombre)
LEFT JOIN sys.objects AS o ON o.object_id = OBJECT_ID(v.Nombre);
SELECT Paso = 'R0 aislamiento', is_read_committed_snapshot_on, snapshot_isolation_state_desc, compatibility_level, collation_name
FROM sys.databases WHERE database_id = DB_ID();

/* ================= R1: calculo en #tablas ================= */
CREATE TABLE #sello (Momento VARCHAR(10), Corte DATETIME2(0), Tickets BIGINT, Versiones BIGINT, Firma DECIMAL(38, 0));
INSERT #sello (Corte, Tickets, Versiones, Firma) EXEC sp_executesql @sqlSello;
UPDATE #sello SET Momento = 'antes';

DECLARE @t0 DATETIME2(7), @msDia INT, @msCat INT, @msCopia INT;
CREATE TABLE #dia (Fecha DATE NOT NULL, Categoria NVARCHAR(500) COLLATE Latin1_General_BIN2 NULL,
    SlotInc INT, SlotSorInc INT, SlotPet INT, SlotSorPet INT, SlotTotal INT,
    MesInc INT, MesSorInc INT, MesPet INT, MesSorPet INT, MesTotal INT, TiPet INT, TiPetOat INT);
SET @t0 = SYSDATETIME();
INSERT #dia EXEC sp_executesql @sqlCalculoDia, @p, @anio, @ahoraUtc, @svc, @cli, @perm;
SET @msDia = DATEDIFF(MILLISECOND, @t0, SYSDATETIME());

CREATE TABLE #cat (CategoriaId INT NOT NULL PRIMARY KEY, Categoria NVARCHAR(500) COLLATE Latin1_General_BIN2 NULL,
    Llave NVARCHAR(500) NOT NULL, EsServicioTI BIT NOT NULL, EsPermisos BIT NOT NULL);
SET @t0 = SYSDATETIME();
INSERT #cat EXEC sp_executesql @sqlCalculoCat, @p, @anio, @ahoraUtc, @svc, @cli, @perm;
SET @msCat = DATEDIFF(MILLISECOND, @t0, SYSDATETIME());

-- Mismo indice que dbo.ExpResumenDia, sin GeneracionId.
CREATE TABLE #dia_id (Fecha DATE NOT NULL, CategoriaId INT NOT NULL,
    SlotInc INT NOT NULL, SlotSorInc INT NOT NULL, SlotPet INT NOT NULL, SlotSorPet INT NOT NULL, SlotTotal INT NOT NULL,
    MesInc INT NOT NULL, MesSorInc INT NOT NULL, MesPet INT NOT NULL, MesSorPet INT NOT NULL, MesTotal INT NOT NULL,
    TiPet INT NOT NULL, TiPetOat INT NOT NULL,
    PRIMARY KEY CLUSTERED (Fecha, CategoriaId) WITH (DATA_COMPRESSION = PAGE));
SET @t0 = SYSDATETIME();
INSERT #dia_id
SELECT d.Fecha, c.CategoriaId, d.SlotInc, d.SlotSorInc, d.SlotPet, d.SlotSorPet, d.SlotTotal,
       d.MesInc, d.MesSorInc, d.MesPet, d.MesSorPet, d.MesTotal, d.TiPet, d.TiPetOat
FROM #dia AS d JOIN #cat AS c ON c.Categoria = d.Categoria
UNION ALL
SELECT d.Fecha, c.CategoriaId, d.SlotInc, d.SlotSorInc, d.SlotPet, d.SlotSorPet, d.SlotTotal,
       d.MesInc, d.MesSorInc, d.MesPet, d.MesSorPet, d.MesTotal, d.TiPet, d.TiPetOat
FROM #dia AS d JOIN #cat AS c ON c.Categoria IS NULL AND d.Categoria IS NULL;
SET @msCopia = DATEDIFF(MILLISECOND, @t0, SYSDATETIME());

SELECT Paso = 'R1 calculo', MsDia = @msDia, MsCategorias = @msCat, MsCopiaIndexada = @msCopia,
       FilasDia = (SELECT COUNT(*) FROM #dia), FilasDiaId = (SELECT COUNT(*) FROM #dia_id), Categorias = (SELECT COUNT(*) FROM #cat),
       Completo = CASE WHEN (SELECT COUNT(*) FROM #dia) = (SELECT COUNT(*) FROM #dia_id) THEN 'SI' ELSE 'NO (categorias sin llave)' END,
       Dias = (SELECT COUNT(DISTINCT Fecha) FROM #dia), PrimerDia = (SELECT MIN(Fecha) FROM #dia), UltimoDia = (SELECT MAX(Fecha) FROM #dia),
       TicketsMes = (SELECT SUM(CONVERT(BIGINT, MesTotal)) FROM #dia), TicketsSlot = (SELECT SUM(CONVERT(BIGINT, SlotTotal)) FROM #dia);

/* ================= R2: equivalencia exacta ================= */
CREATE TABLE #vivo (Caso VARCHAR(20), Periodo INT, Llave NVARCHAR(500), Inc BIGINT, SorInc BIGINT, Pet BIGINT, SorPet BIGINT, Total BIGINT);
CREATE TABLE #res  (Caso VARCHAR(20), Periodo INT, Llave NVARCHAR(500), Inc BIGINT, SorInc BIGINT, Pet BIGINT, SorPet BIGINT, Total BIGINT);
CREATE TABLE #tvivo (Caso VARCHAR(20), EsMes INT, Periodo INT, Llave NVARCHAR(500), Ti BIGINT, TiPermisos BIGINT);
CREATE TABLE #tres  (Caso VARCHAR(20), EsMes INT, Periodo INT, Llave NVARCHAR(500), Ti BIGINT, TiPermisos BIGINT);

INSERT #vivo (Periodo, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC sp_executesql @sqlCompleta;
UPDATE #vivo SET Caso = 'SLOT' WHERE Caso IS NULL;
INSERT #res (Periodo, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC sp_executesql @sqlResSlot, @p, @anio, @ahoraUtc, @svc, @cli, @perm;
UPDATE #res SET Caso = 'SLOT' WHERE Caso IS NULL;

DECLARE @a INT = @anio - 2, @caso VARCHAR(20);
WHILE @a <= @anio
BEGIN
    SET @caso = 'MES ' + CONVERT(VARCHAR(4), @a);
    INSERT #vivo (Periodo, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC sp_executesql @sqlMesVista, N'@anio INT', @a;
    UPDATE #vivo SET Caso = @caso WHERE Caso IS NULL;
    INSERT #res (Periodo, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC sp_executesql @sqlResMes, @p, @a, @ahoraUtc, @svc, @cli, @perm;
    UPDATE #res SET Caso = @caso WHERE Caso IS NULL;
    SET @a += 1;
END;

SET @a = @anio - 1;
WHILE @a <= @anio
BEGIN
    -- TI original: dos consultas (SLOT, mes)
    SET @caso = 'TI_ORIG ' + CONVERT(VARCHAR(4), @a);
    INSERT #tvivo (Periodo, Llave, Ti, TiPermisos) EXEC sp_executesql @sqlTiSlot, @p, @a, @ahoraUtc, @svc, @cli, @perm;
    UPDATE #tvivo SET Caso = @caso, EsMes = 0 WHERE Caso IS NULL;
    INSERT #tvivo (Periodo, Llave, Ti, TiPermisos) EXEC sp_executesql @sqlTiMes, @p, @a, @ahoraUtc, @svc, @cli, @perm;
    UPDATE #tvivo SET Caso = @caso, EsMes = 1 WHERE Caso IS NULL;
    INSERT #tres (EsMes, Periodo, Llave, Ti, TiPermisos) EXEC sp_executesql @sqlResTi, @p, @a, @ahoraUtc, @svc, @cli, @perm;
    UPDATE #tres SET Caso = @caso WHERE Caso IS NULL;
    -- TI de una pasada contra el mismo resumen
    SET @caso = 'TI_NUEVA ' + CONVERT(VARCHAR(4), @a);
    INSERT #tvivo (EsMes, Periodo, Llave, Ti, TiPermisos) EXEC sp_executesql @sqlTiNueva, @p, @a, @ahoraUtc, @svc, @cli, @perm;
    UPDATE #tvivo SET Caso = @caso WHERE Caso IS NULL;
    INSERT #tres (Caso, EsMes, Periodo, Llave, Ti, TiPermisos) SELECT @caso, EsMes, Periodo, Llave, Ti, TiPermisos FROM #tres WHERE Caso = 'TI_ORIG ' + CONVERT(VARCHAR(4), @a);
    SET @a += 1;
END;

-- Las filas sin periodo o sin llave no llegan al payload (C# las salta).
DELETE #vivo WHERE Periodo IS NULL OR Llave IS NULL;  DELETE #res WHERE Periodo IS NULL OR Llave IS NULL;
DELETE #tvivo WHERE Periodo IS NULL OR Llave IS NULL; DELETE #tres WHERE Periodo IS NULL OR Llave IS NULL;

CREATE TABLE #cmp (Caso VARCHAR(20), FilasVivo INT, FilasResumen INT, Faltan INT, Sobran INT, FaltanSinMayusculas INT, TotalVivo BIGINT, TotalResumen BIGINT);
INSERT #cmp
SELECT c.Caso,
       (SELECT COUNT(*) FROM #vivo WHERE Caso = c.Caso), (SELECT COUNT(*) FROM #res WHERE Caso = c.Caso),
       (SELECT COUNT(*) FROM (SELECT Periodo, CONVERT(VARBINARY(1000), Llave) B, Inc, SorInc, Pet, SorPet, Total FROM #vivo WHERE Caso = c.Caso
                              EXCEPT SELECT Periodo, CONVERT(VARBINARY(1000), Llave), Inc, SorInc, Pet, SorPet, Total FROM #res WHERE Caso = c.Caso) x),
       (SELECT COUNT(*) FROM (SELECT Periodo, CONVERT(VARBINARY(1000), Llave) B, Inc, SorInc, Pet, SorPet, Total FROM #res WHERE Caso = c.Caso
                              EXCEPT SELECT Periodo, CONVERT(VARBINARY(1000), Llave), Inc, SorInc, Pet, SorPet, Total FROM #vivo WHERE Caso = c.Caso) x),
       (SELECT COUNT(*) FROM (SELECT Periodo, Llave, Inc, SorInc, Pet, SorPet, Total FROM #vivo WHERE Caso = c.Caso
                              EXCEPT SELECT Periodo, Llave, Inc, SorInc, Pet, SorPet, Total FROM #res WHERE Caso = c.Caso) x),
       (SELECT SUM(Total) FROM #vivo WHERE Caso = c.Caso), (SELECT SUM(Total) FROM #res WHERE Caso = c.Caso)
FROM (SELECT DISTINCT Caso FROM #vivo UNION SELECT DISTINCT Caso FROM #res) AS c;
INSERT #cmp
SELECT c.Caso,
       (SELECT COUNT(*) FROM #tvivo WHERE Caso = c.Caso), (SELECT COUNT(*) FROM #tres WHERE Caso = c.Caso),
       (SELECT COUNT(*) FROM (SELECT EsMes, Periodo, CONVERT(VARBINARY(1000), Llave) B, Ti, TiPermisos FROM #tvivo WHERE Caso = c.Caso
                              EXCEPT SELECT EsMes, Periodo, CONVERT(VARBINARY(1000), Llave), Ti, TiPermisos FROM #tres WHERE Caso = c.Caso) x),
       (SELECT COUNT(*) FROM (SELECT EsMes, Periodo, CONVERT(VARBINARY(1000), Llave) B, Ti, TiPermisos FROM #tres WHERE Caso = c.Caso
                              EXCEPT SELECT EsMes, Periodo, CONVERT(VARBINARY(1000), Llave), Ti, TiPermisos FROM #tvivo WHERE Caso = c.Caso) x),
       (SELECT COUNT(*) FROM (SELECT EsMes, Periodo, Llave, Ti, TiPermisos FROM #tvivo WHERE Caso = c.Caso
                              EXCEPT SELECT EsMes, Periodo, Llave, Ti, TiPermisos FROM #tres WHERE Caso = c.Caso) x),
       (SELECT SUM(Ti) FROM #tvivo WHERE Caso = c.Caso), (SELECT SUM(Ti) FROM #tres WHERE Caso = c.Caso)
FROM (SELECT DISTINCT Caso FROM #tvivo UNION SELECT DISTINCT Caso FROM #tres) AS c;

-- PASS: identico byte a byte. PASS_CI: solo cambia la grafia (mayusculas) de alguna
-- llave que el motor agrupo junto (la elige el plan, igual de variable en vivo).
SELECT Paso = 'R2 equivalencia', Caso,
       Resultado = CASE WHEN Faltan = 0 AND Sobran = 0 AND FilasVivo = FilasResumen THEN 'PASS'
                        WHEN FaltanSinMayusculas = 0 AND FilasVivo = FilasResumen AND TotalVivo = TotalResumen THEN 'PASS_CI'
                        ELSE 'FAIL' END,
       FilasVivo, FilasResumen, Faltan, Sobran, TotalVivo, TotalResumen
FROM #cmp ORDER BY Caso;

SELECT TOP (60) Paso = 'R2 dif', Lado = 'falta en resumen', * FROM (
    SELECT Caso, Periodo, Llave, Inc, SorInc, Pet, SorPet, Total FROM #vivo EXCEPT SELECT Caso, Periodo, Llave, Inc, SorInc, Pet, SorPet, Total FROM #res) x
UNION ALL
SELECT TOP (60) 'R2 dif', 'sobra en resumen', * FROM (
    SELECT Caso, Periodo, Llave, Inc, SorInc, Pet, SorPet, Total FROM #res EXCEPT SELECT Caso, Periodo, Llave, Inc, SorInc, Pet, SorPet, Total FROM #vivo) x;
SELECT TOP (60) Paso = 'R2 dif TI', Lado = 'falta en resumen', * FROM (
    SELECT Caso, EsMes, Periodo, Llave, Ti, TiPermisos FROM #tvivo EXCEPT SELECT Caso, EsMes, Periodo, Llave, Ti, TiPermisos FROM #tres) x
UNION ALL
SELECT TOP (60) 'R2 dif TI', 'sobra en resumen', * FROM (
    SELECT Caso, EsMes, Periodo, Llave, Ti, TiPermisos FROM #tres EXCEPT SELECT Caso, EsMes, Periodo, Llave, Ti, TiPermisos FROM #tvivo) x;

/* ================= R3: estabilidad ================= */
INSERT #sello (Corte, Tickets, Versiones, Firma) EXEC sp_executesql @sqlSello;
UPDATE #sello SET Momento = 'despues' WHERE Momento IS NULL;
SELECT Paso = 'R3 estabilidad', Resultado = CASE WHEN EXISTS (SELECT Corte, Tickets, Versiones, Firma FROM #sello WHERE Momento = 'antes'
                                                            EXCEPT SELECT Corte, Tickets, Versiones, Firma FROM #sello WHERE Momento = 'despues')
                                                 THEN 'REPETIR (cambiaron los tickets durante la prueba)' ELSE 'OK' END;
SELECT Paso = 'R3 sellos', * FROM #sello;

/* ================= R4: benchmark ================= */
CREATE TABLE #bench (Ronda INT, Variante VARCHAR(20), Ms INT, CpuMs INT, Lecturas BIGINT);
SELECT * INTO #d2 FROM #dia WHERE 1 = 0;
CREATE TABLE #sink (A SQL_VARIANT NULL, B SQL_VARIANT NULL, C SQL_VARIANT NULL, D SQL_VARIANT NULL, E SQL_VARIANT NULL, F SQL_VARIANT NULL, G SQL_VARIANT NULL);
DECLARE @r INT = 0, @i INT, @v VARCHAR(20), @c0 INT, @l0 BIGINT;
WHILE @r < @reps
BEGIN
    SET @i = 0;
    WHILE @i < 6
    BEGIN
        SET @v = CHOOSE(((@i + @r) % 6) + 1, 'CALCULO_DIA', 'SELLO_LIGERO', 'SELLO_FIRMA', 'RES_SLOT', 'RES_MES', 'RES_TI');
        TRUNCATE TABLE #sink;
        SELECT @c0 = cpu_time, @l0 = logical_reads FROM sys.dm_exec_requests WHERE session_id = @@SPID;
        SET @t0 = SYSDATETIME();
        IF @v = 'CALCULO_DIA'   -- el barrido de vw_Tickets: lo caro del calculo
        BEGIN
            TRUNCATE TABLE #d2;
            INSERT #d2 EXEC sp_executesql @sqlCalculoDia, @p, @anio, @ahoraUtc, @svc, @cli, @perm;
        END
        ELSE IF @v = 'SELLO_LIGERO'
            INSERT #sink (A, B, C) SELECT CAST(DATEADD(HOUR, -6, SYSUTCDATETIME()) AS DATE), MAX(FechaUltimaCargaDW), COUNT_BIG(*) FROM dbo.Tickets;
        ELSE IF @v = 'SELLO_FIRMA'
            INSERT #sink (A, B, C, D) EXEC sp_executesql @sqlSello;
        ELSE IF @v = 'RES_SLOT'
            INSERT #sink (A, B, C, D, E, F, G) EXEC sp_executesql @sqlResSlot, @p, @anio, @ahoraUtc, @svc, @cli, @perm;
        ELSE IF @v = 'RES_MES'
            INSERT #sink (A, B, C, D, E, F, G) EXEC sp_executesql @sqlResMes, @p, @anio, @ahoraUtc, @svc, @cli, @perm;
        ELSE
            INSERT #sink (A, B, C, D, E) EXEC sp_executesql @sqlResTi, @p, @anio, @ahoraUtc, @svc, @cli, @perm;
        INSERT #bench (Ronda, Variante, Ms, CpuMs, Lecturas)
        SELECT @r, @v, DATEDIFF(MILLISECOND, @t0, SYSDATETIME()), cpu_time - @c0, logical_reads - @l0
        FROM sys.dm_exec_requests WHERE session_id = @@SPID;
        SET @i += 1;
    END
    SET @r += 1;
END

SELECT Paso = 'R4 rondas', * FROM #bench ORDER BY Ronda, Variante;
SELECT DISTINCT Paso = 'R4 medianas', Variante,
       MedianaMs = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY Ms) OVER (PARTITION BY Variante),
       MedianaCpuMs = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY CpuMs) OVER (PARTITION BY Variante),
       MedianaLecturas = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY Lecturas) OVER (PARTITION BY Variante)
FROM #bench ORDER BY Variante;

/* ================= R5: espacio de una generacion ================= */
SELECT Paso = 'R5 espacio (estimado)', FilasDia = (SELECT COUNT(*) FROM #dia_id), Categorias = (SELECT COUNT(*) FROM #cat),
       -- fila sin comprimir: 4 + 3 + 4 + 12 x 4 + cabecera ~ 70 bytes; PAGE suele dejarla en 25-40
       MBSinComprimir = CONVERT(DECIMAL(10, 1), (SELECT COUNT(*) FROM #dia_id) * 70 / 1048576.0),
       MBCategorias = CONVERT(DECIMAL(10, 1), (SELECT SUM(DATALENGTH(Categoria) + DATALENGTH(Llave) + 12) FROM #cat) / 1048576.0);
BEGIN TRY
    EXEC sp_executesql N'SELECT Paso = ''R5 espacio real en tempdb (#dia_id, PAGE)'', KBUsados = SUM(used_page_count) * 8, Filas = SUM(row_count)
        FROM tempdb.sys.dm_db_partition_stats WHERE object_id = OBJECT_ID(N''tempdb..#dia_id'');';
END TRY
BEGIN CATCH SELECT Paso = 'R5 espacio real', Resultado = N'sin permiso: ' + ERROR_MESSAGE(); END CATCH;

DROP TABLE #dia; DROP TABLE #cat; DROP TABLE #dia_id; DROP TABLE #vivo; DROP TABLE #res; DROP TABLE #tvivo; DROP TABLE #tres;
DROP TABLE #cmp; DROP TABLE #sello; DROP TABLE #bench; DROP TABLE #sink; DROP TABLE #d2;
