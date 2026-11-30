/* =====================================================================================
   qa_bench_completa.sql  -  SOLO LECTURA.  Base: Tickets_Proactivanet
   Mide la lectura SLOT ORIGINAL de Experiencia contra COMPLETA (prototipo aislado,
   Claude outputs/prototipo_slot/ExperienciaSlotPrototipo.cs), con los TEXTOS
   EXACTOS de C# (los mismos de qa_equivalencia_completa.sql), los dos como lote
   suelto sin parametros (EXEC (texto)), como los manda la app.

   COMO CORRERLO (SSMS)
   - Query > Query Options > Results > Grid > "Discard results after execution":
     el cliente recibe las filas (como la app) pero no las pinta. Todo lo que hay
     que devolver sale en la pestana Messages.
   - Ejecutar y guardar Messages completo (clic derecho > Save Results As).

   @reps repeticiones; el orden se alterna (O,C / C,O / ...). Medianas de todas y
   "calientes" (sin la repeticion 1). NO limpia caches (nada de DBCC): la
   repeticion 1 puede compilar (CompiloMs en STATISTICS TIME) y LecturasFisicas
   > 0 indica paginas que no estaban en memoria.
   SET ARITHABORT OFF: la misma opcion que ADO.NET (el plan de la app).
   Numeros por ejecucion: deltas de sys.dm_exec_requests de ESTA sesion (visible
   sin VIEW SERVER STATE); STATISTICS TIME / IO en Messages es la referencia.
   Costo: @reps x (ORIGINAL ~6 s + COMPLETA). Con @reps = 7, ~1-1.5 minutos.
   Fuera de horario pico. Solo #tablas de sesion.
   Permisos: db_datareader + EXECUTE en dbo.fn_NormalizaCategoria.
   El texto usa NCHAR(243) para la o acentuada: el archivo queda en ASCII.
   ===================================================================================== */
SET NOCOUNT ON;
SET ARITHABORT OFF;
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

IF OBJECT_ID(N'tempdb..#q') IS NOT NULL DROP TABLE #q;
IF OBJECT_ID(N'tempdb..#plan') IS NOT NULL DROP TABLE #plan;
IF OBJECT_ID(N'tempdb..#bench') IS NOT NULL DROP TABLE #bench;

DECLARE @reps INT = 7;
DECLARE @o NCHAR(1) = NCHAR(243);

CREATE TABLE #q (Consulta VARCHAR(10) PRIMARY KEY, Texto NVARCHAR(MAX));
INSERT #q VALUES
  ('ORIGINAL',
      N'SELECT Periodo = Slot, Llave = [Categoria V2], Inc = SUM(ISNULL([Incidencia], 0))'
    + N', SorInc = SUM(ISNULL([SorIA Incidentes], 0))'
    + N', Pet = SUM(ISNULL([Petici' + @o + N'n de Servicio], 0))'
    + N', SorPet = SUM(ISNULL([SorIA Peticiones], 0))'
    + N', Total = SUM([Total general])'
    + N' FROM dbo.vw_TBSlotCAT GROUP BY Slot, [Categoria V2]'),
  ('COMPLETA',
      N'SELECT Periodo = g.Slot, Llave = g.Llave, '
    + N'       Inc = SUM(g.Inc), SorInc = SUM(g.SorInc), Pet = SUM(g.Pet), SorPet = SUM(g.SorPet), Total = SUM(g.Total) '
    + N'FROM (SELECT c.Slot, Llave = dbo.fn_NormalizaCategoria(c.Categoria COLLATE DATABASE_DEFAULT), '
    + N'             c.Inc, c.SorInc, c.Pet, c.SorPet, c.Total '
    + N'      FROM (SELECT t.Slot, '
    + N'                   Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2, '
    + N'                   Inc = SUM(CASE WHEN x.TipoTicket = N''Incidencia'' THEN 1 ELSE 0 END), '
    + N'                   SorInc = SUM(CASE WHEN x.TipoTicket = N''SorIA Incidentes'' THEN 1 ELSE 0 END), '
    + N'                   Pet = SUM(CASE WHEN x.TipoTicket IN (N''Petici' + @o + N'n de Servicio'', N''Peticion de Servicio'') THEN 1 ELSE 0 END), '
    + N'                   SorPet = SUM(CASE WHEN x.TipoTicket = N''SorIA Peticiones'' THEN 1 ELSE 0 END), '
    + N'                   Total = COUNT_BIG(*) '
    + N'            FROM dbo.vw_Tickets AS t '
    + N'            CROSS APPLY (SELECT TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''''), N''Sin tipo'')) AS x '
    + N'            WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL '
    + N'              AND NOT (t.Tipo IN (''SorIA Peticiones'', ''SorIA Incidentes'') '
    + N'                       AND ISNULL(t.FirmaSolucion, '''') = ''Desk, Smart'' '
    + N'                       AND t.Estado <> ''Rechazada'') '
    + N'            GROUP BY t.Slot, CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS c) AS g '
    + N'GROUP BY g.Slot, g.Llave '
    + N'ORDER BY g.Llave DESC, g.Slot DESC');

CREATE TABLE #plan (Paso INT IDENTITY(1,1), Rep INT, Consulta VARCHAR(10));
DECLARE @r INT = 1;
WHILE @r <= @reps
BEGIN
    IF @r % 2 = 1 INSERT #plan (Rep, Consulta) VALUES (@r, 'ORIGINAL'), (@r, 'COMPLETA');
    ELSE          INSERT #plan (Rep, Consulta) VALUES (@r, 'COMPLETA'), (@r, 'ORIGINAL');
    SET @r = @r + 1;
END;

CREATE TABLE #bench (Paso INT, Rep INT, Consulta VARCHAR(10), Filas BIGINT,
                     ElapsedMs BIGINT, CpuMs BIGINT, LecturasLogicas BIGINT, LecturasFisicas BIGINT);

DECLARE @paso INT = 1, @maxPaso INT = (SELECT MAX(Paso) FROM #plan), @c VARCHAR(10), @texto NVARCHAR(MAX),
        @rep INT, @t0 DATETIME2(7), @filas BIGINT,
        @cpu0 BIGINT, @lr0 BIGINT, @pr0 BIGINT, @cpu1 BIGINT, @lr1 BIGINT, @pr1 BIGINT, @msg NVARCHAR(400);
WHILE @paso <= @maxPaso
BEGIN
    SELECT @rep = p.Rep, @c = p.Consulta, @texto = q.Texto
    FROM #plan AS p JOIN #q AS q ON q.Consulta = p.Consulta WHERE p.Paso = @paso;

    SET @msg = N'---- paso ' + CAST(@paso AS NVARCHAR(10)) + N' rep ' + CAST(@rep AS NVARCHAR(10)) + N' consulta ' + @c;
    RAISERROR(@msg, 0, 1) WITH NOWAIT;

    SELECT @cpu0 = r.cpu_time, @lr0 = r.logical_reads, @pr0 = r.reads
    FROM sys.dm_exec_requests AS r WHERE r.session_id = @@SPID;
    SET @t0 = SYSDATETIME();

    EXEC (@texto);
    SET @filas = @@ROWCOUNT;

    SELECT @cpu1 = r.cpu_time, @lr1 = r.logical_reads, @pr1 = r.reads
    FROM sys.dm_exec_requests AS r WHERE r.session_id = @@SPID;

    INSERT #bench VALUES (@paso, @rep, @c, @filas, DATEDIFF(MILLISECOND, @t0, SYSDATETIME()),
                          @cpu1 - @cpu0, @lr1 - @lr0, @pr1 - @pr0);
    SET @paso = @paso + 1;
END;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

/* ------------------------------------------------------------ resumen (Messages) */
RAISERROR(N'', 0, 1) WITH NOWAIT;
RAISERROR(N'==== BENCH|Servidor|Base|Version|Compat|FinLocal', 0, 1) WITH NOWAIT;
SET @msg = N'==== BENCH|' + @@SERVERNAME + N'|' + DB_NAME() + N'|' + CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(30))
         + N'|' + CAST((SELECT compatibility_level FROM sys.databases WHERE database_id = DB_ID()) AS NVARCHAR(10))
         + N'|' + CONVERT(NVARCHAR(30), SYSDATETIME(), 126);
RAISERROR(@msg, 0, 1) WITH NOWAIT;

RAISERROR(N'==== RUN|Rep|Consulta|Filas|ElapsedMs|CpuMs|LecturasLogicas|LecturasFisicas', 0, 1) WITH NOWAIT;
SET @paso = 1;
WHILE @paso <= @maxPaso
BEGIN
    SELECT @msg = N'==== RUN|' + CAST(b.Rep AS NVARCHAR(10)) + N'|' + b.Consulta + N'|'
                + CAST(b.Filas AS NVARCHAR(20)) + N'|' + CAST(b.ElapsedMs AS NVARCHAR(20)) + N'|'
                + CAST(b.CpuMs AS NVARCHAR(20)) + N'|' + CAST(b.LecturasLogicas AS NVARCHAR(20)) + N'|'
                + CAST(b.LecturasFisicas AS NVARCHAR(20))
    FROM #bench AS b WHERE b.Paso = @paso;
    RAISERROR(@msg, 0, 1) WITH NOWAIT;
    SET @paso = @paso + 1;
END;

DECLARE @lineas TABLE (n INT IDENTITY(1,1), t NVARCHAR(400));
;WITH conjuntos AS (
    SELECT Conjunto = 'calientes', b.* FROM #bench AS b WHERE b.Rep > 1
    UNION ALL
    SELECT 'todas', b.* FROM #bench AS b),
med AS (
    SELECT DISTINCT c.Conjunto, c.Consulta,
           N = COUNT(*) OVER (PARTITION BY c.Conjunto, c.Consulta),
           FilasMin = MIN(c.Filas) OVER (PARTITION BY c.Conjunto, c.Consulta),
           FilasMax = MAX(c.Filas) OVER (PARTITION BY c.Conjunto, c.Consulta),
           ElapsedMed = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY c.ElapsedMs) OVER (PARTITION BY c.Conjunto, c.Consulta),
           CpuMed = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY c.CpuMs) OVER (PARTITION BY c.Conjunto, c.Consulta),
           LogicasMed = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY c.LecturasLogicas) OVER (PARTITION BY c.Conjunto, c.Consulta),
           FisicasTotal = SUM(c.LecturasFisicas) OVER (PARTITION BY c.Conjunto, c.Consulta)
    FROM conjuntos AS c)
INSERT @lineas (t)
SELECT N'==== MEDIANA|' + m.Conjunto + N'|' + m.Consulta + N'|' + CAST(m.N AS NVARCHAR(5)) + N'|'
     + CAST(m.FilasMin AS NVARCHAR(20)) + N'|' + CAST(m.FilasMax AS NVARCHAR(20)) + N'|'
     + CAST(CAST(m.ElapsedMed AS DECIMAL(18,1)) AS NVARCHAR(30)) + N'|' + CAST(CAST(m.CpuMed AS DECIMAL(18,1)) AS NVARCHAR(30)) + N'|'
     + CAST(CAST(m.LogicasMed AS DECIMAL(18,1)) AS NVARCHAR(30)) + N'|' + CAST(m.FisicasTotal AS NVARCHAR(20))
FROM med AS m
ORDER BY m.Conjunto, m.Consulta DESC;

RAISERROR(N'==== MEDIANA|Conjunto|Consulta|N|FilasMin|FilasMax|ElapsedMs|CpuMs|LecturasLogicas|LecturasFisicasTotal', 0, 1) WITH NOWAIT;
DECLARE @i INT = 1, @maxI INT = (SELECT COUNT(*) FROM @lineas);
WHILE @i <= @maxI
BEGIN
    SELECT @msg = t FROM @lineas WHERE n = @i;
    RAISERROR(@msg, 0, 1) WITH NOWAIT;
    SET @i = @i + 1;
END;

/* Mejora de COMPLETA contra ORIGINAL en las medianas calientes. */
SELECT @msg = N'==== MEJORA|calientes|elapsed ' + CAST(CAST(100.0 * (1 - c.e / NULLIF(o.e, 0)) AS DECIMAL(6,1)) AS NVARCHAR(20))
            + N'%%|cpu ' + CAST(CAST(100.0 * (1 - c.u / NULLIF(o.u, 0)) AS DECIMAL(6,1)) AS NVARCHAR(20)) + N'%%'   -- %% : RAISERROR
FROM (SELECT DISTINCT e = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY ElapsedMs) OVER (), u = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY CpuMs) OVER ()
      FROM #bench WHERE Rep > 1 AND Consulta = 'ORIGINAL') AS o
CROSS JOIN (SELECT DISTINCT e = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY ElapsedMs) OVER (), u = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY CpuMs) OVER ()
            FROM #bench WHERE Rep > 1 AND Consulta = 'COMPLETA') AS c;
RAISERROR(@msg, 0, 1) WITH NOWAIT;
RAISERROR(N'==== FIN', 0, 1) WITH NOWAIT;

DROP TABLE #q; DROP TABLE #plan; DROP TABLE #bench;
