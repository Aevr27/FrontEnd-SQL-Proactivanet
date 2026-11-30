/* =====================================================================================
   qa_bench_slot_a_u1.sql  -  SOLO LECTURA.  Base: Tickets_Proactivanet
   Mide la lectura SLOT de Experiencia en tres variantes, con los TEXTOS EXACTOS de
   C# (los mismos de qa_equivalencia_slot_a_u1.sql):
     O     ORIGINAL: vw_TBSlotCAT, todos los SLOT             (texto suelto, como C#)
     A     solo A:   vw_TBSlotCAT, SLOT 0..9                   (sp_executesql @slotMax int)
     AU1   A + U1:   la de A y luego LeerUniversoFueraDeVentana (sp_executesql @slotMax int)
   "A" sola NO es equivalente (pierde categorias viejas): se mide solo para separar
   el costo de U1.

   COMO CORRERLO (SSMS)
   - Query > Query Options > Results > Grid > "Discard results after execution":
     el cliente recibe las filas (como la app) pero no las pinta. Todo lo que hay
     que devolver sale en la pestana Messages.
   - Ejecutar, y guardar Messages completo (clic derecho > Save Results As).
   Con sqlcmd: -o salida.txt guarda tambien las filas (~25 mil por repeticion).

   NO limpia caches (nada de DBCC). Frio / caliente se distingue asi:
     - la primera ejecucion de cada texto compila (CompiloMs en STATISTICS TIME);
     - LecturasFisicas > 0 = paginas que no estaban en memoria.
   SET ARITHABORT OFF: la misma opcion que ADO.NET, para que el plan sea el que
   usaria la app (SSMS trae ON por omision y tendria un plan aparte).
   Numeros por ejecucion: deltas de sys.dm_exec_requests de ESTA sesion (visible
   sin VIEW SERVER STATE). STATISTICS TIME / IO en Messages es la referencia si
   difieren (CPU con paralelismo).
   Costo: @reps x (ORIGINAL + A + A + U1). Con @reps = 7, ~1-2 minutos en QA.
   Fuera de horario pico. Solo #tablas de sesion.
   ===================================================================================== */
SET NOCOUNT ON;
SET ARITHABORT OFF;
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

IF OBJECT_ID(N'tempdb..#q') IS NOT NULL DROP TABLE #q;
IF OBJECT_ID(N'tempdb..#plan') IS NOT NULL DROP TABLE #plan;
IF OBJECT_ID(N'tempdb..#bench') IS NOT NULL DROP TABLE #bench;

DECLARE @reps INT = 7, @slotMax INT = 9;

DECLARE @cols NVARCHAR(MAX) =
      N'SELECT Periodo = Slot, Llave = [Categoria V2], Inc = SUM(ISNULL([Incidencia], 0))'
    + N', SorInc = SUM(ISNULL([SorIA Incidentes], 0))'
    + N', Pet = SUM(ISNULL([Petici' + NCHAR(243) + N'n de Servicio], 0))'
    + N', SorPet = SUM(ISNULL([SorIA Peticiones], 0))'
    + N', Total = SUM([Total general])'
    + N' FROM dbo.vw_TBSlotCAT';
CREATE TABLE #q (Consulta VARCHAR(5) PRIMARY KEY, Texto NVARCHAR(MAX), ConParametro BIT);
INSERT #q VALUES
  ('O',  @cols + N' GROUP BY Slot, [Categoria V2]', 0),
  ('A',  @cols + N' WHERE Slot >= 0 AND Slot <= @slotMax GROUP BY Slot, [Categoria V2]', 1),
  ('U1', N'SELECT DISTINCT r.Slot, Llave = dbo.fn_NormalizaCategoria(r.Categoria) '
       + N'FROM (SELECT DISTINCT t.Slot, Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE DATABASE_DEFAULT '
       + N'      FROM dbo.vw_Tickets AS t '
       + N'      WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL '
       + N'        AND NOT (t.Slot >= 0 AND t.Slot <= @slotMax)) AS r', 1);

/* Orden rotado por repeticion (O,A,AU1 / A,AU1,O / AU1,O,A ...) para repartir
   cualquier deriva de carga entre las variantes. */
CREATE TABLE #plan (Paso INT IDENTITY(1,1), Rep INT, Variante VARCHAR(5), Consulta VARCHAR(5));
DECLARE @r INT = 1, @k INT, @v VARCHAR(5);
WHILE @r <= @reps
BEGIN
    SET @k = 0;
    WHILE @k < 3
    BEGIN
        SET @v = CHOOSE(((@r - 1 + @k) % 3) + 1, 'O', 'A', 'AU1');
        IF @v = 'AU1'
            INSERT #plan (Rep, Variante, Consulta) VALUES (@r, 'AU1', 'A'), (@r, 'AU1', 'U1');
        ELSE
            INSERT #plan (Rep, Variante, Consulta) VALUES (@r, @v, @v);
        SET @k = @k + 1;
    END;
    SET @r = @r + 1;
END;

CREATE TABLE #bench (Paso INT, Rep INT, Variante VARCHAR(5), Consulta VARCHAR(5), Filas BIGINT,
                     ElapsedMs BIGINT, CpuMs BIGINT, LecturasLogicas BIGINT, LecturasFisicas BIGINT);

DECLARE @paso INT = 1, @maxPaso INT = (SELECT MAX(Paso) FROM #plan), @c VARCHAR(5), @texto NVARCHAR(MAX),
        @param BIT, @rep INT, @t0 DATETIME2(7), @filas BIGINT,
        @cpu0 BIGINT, @lr0 BIGINT, @pr0 BIGINT, @cpu1 BIGINT, @lr1 BIGINT, @pr1 BIGINT, @msg NVARCHAR(400);
WHILE @paso <= @maxPaso
BEGIN
    SELECT @rep = p.Rep, @v = p.Variante, @c = p.Consulta, @texto = q.Texto, @param = q.ConParametro
    FROM #plan AS p JOIN #q AS q ON q.Consulta = p.Consulta WHERE p.Paso = @paso;

    SET @msg = N'---- paso ' + CAST(@paso AS NVARCHAR(10)) + N' rep ' + CAST(@rep AS NVARCHAR(10))
             + N' variante ' + @v + N' consulta ' + @c;
    RAISERROR(@msg, 0, 1) WITH NOWAIT;

    SELECT @cpu0 = r.cpu_time, @lr0 = r.logical_reads, @pr0 = r.reads
    FROM sys.dm_exec_requests AS r WHERE r.session_id = @@SPID;
    SET @t0 = SYSDATETIME();

    IF @param = 1
        EXEC sp_executesql @texto, N'@slotMax int', @slotMax = @slotMax;
    ELSE
        EXEC (@texto);
    SET @filas = @@ROWCOUNT;

    SELECT @cpu1 = r.cpu_time, @lr1 = r.logical_reads, @pr1 = r.reads
    FROM sys.dm_exec_requests AS r WHERE r.session_id = @@SPID;

    INSERT #bench VALUES (@paso, @rep, @v, @c, @filas, DATEDIFF(MILLISECOND, @t0, SYSDATETIME()),
                          @cpu1 - @cpu0, @lr1 - @lr0, @pr1 - @pr0);
    SET @paso = @paso + 1;
END;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

/* ------------------------------------------------------------ resumen (Messages) */
RAISERROR(N'', 0, 1) WITH NOWAIT;
RAISERROR(N'==== BENCH|Servidor|Base|Version|Compat|InicioLocal', 0, 1) WITH NOWAIT;
SET @msg = N'==== BENCH|' + @@SERVERNAME + N'|' + DB_NAME() + N'|' + CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(30))
         + N'|' + CAST((SELECT compatibility_level FROM sys.databases WHERE database_id = DB_ID()) AS NVARCHAR(10))
         + N'|' + CONVERT(NVARCHAR(30), SYSDATETIME(), 126);
RAISERROR(@msg, 0, 1) WITH NOWAIT;

/* Una linea por ejecucion. AU1 trae dos consultas: la suma es la variante. */
RAISERROR(N'==== RUN|Rep|Variante|Consulta|Filas|ElapsedMs|CpuMs|LecturasLogicas|LecturasFisicas', 0, 1) WITH NOWAIT;
SET @paso = 1;
WHILE @paso <= @maxPaso
BEGIN
    SELECT @msg = N'==== RUN|' + CAST(b.Rep AS NVARCHAR(10)) + N'|' + b.Variante + N'|' + b.Consulta + N'|'
                + CAST(b.Filas AS NVARCHAR(20)) + N'|' + CAST(b.ElapsedMs AS NVARCHAR(20)) + N'|'
                + CAST(b.CpuMs AS NVARCHAR(20)) + N'|' + CAST(b.LecturasLogicas AS NVARCHAR(20)) + N'|'
                + CAST(b.LecturasFisicas AS NVARCHAR(20))
    FROM #bench AS b WHERE b.Paso = @paso;
    RAISERROR(@msg, 0, 1) WITH NOWAIT;
    SET @paso = @paso + 1;
END;

/* Mediana por variante: todas las repeticiones y sin la primera (caliente). */
DECLARE @lineas TABLE (n INT IDENTITY(1,1), t NVARCHAR(400));
;WITH porRep AS (
    SELECT b.Rep, b.Variante, Filas = SUM(b.Filas), ElapsedMs = SUM(b.ElapsedMs), CpuMs = SUM(b.CpuMs),
           LecturasLogicas = SUM(b.LecturasLogicas), LecturasFisicas = SUM(b.LecturasFisicas)
    FROM #bench AS b GROUP BY b.Rep, b.Variante),
conjuntos AS (
    SELECT Conjunto = 'todas', * FROM porRep
    UNION ALL
    SELECT 'sin_rep1', * FROM porRep WHERE Rep > 1),
med AS (
    SELECT DISTINCT c.Conjunto, c.Variante,
           N = COUNT(*) OVER (PARTITION BY c.Conjunto, c.Variante),
           FilasMin = MIN(c.Filas) OVER (PARTITION BY c.Conjunto, c.Variante),
           FilasMax = MAX(c.Filas) OVER (PARTITION BY c.Conjunto, c.Variante),
           ElapsedMed = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY c.ElapsedMs) OVER (PARTITION BY c.Conjunto, c.Variante),
           CpuMed = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY c.CpuMs) OVER (PARTITION BY c.Conjunto, c.Variante),
           LogicasMed = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY c.LecturasLogicas) OVER (PARTITION BY c.Conjunto, c.Variante),
           FisicasTotal = SUM(c.LecturasFisicas) OVER (PARTITION BY c.Conjunto, c.Variante)
    FROM conjuntos AS c)
INSERT @lineas (t)
SELECT N'==== MEDIANA|' + m.Conjunto + N'|' + m.Variante + N'|' + CAST(m.N AS NVARCHAR(5)) + N'|'
     + CAST(m.FilasMin AS NVARCHAR(20)) + N'|' + CAST(m.FilasMax AS NVARCHAR(20)) + N'|'
     + CAST(CAST(m.ElapsedMed AS DECIMAL(18,1)) AS NVARCHAR(30)) + N'|' + CAST(CAST(m.CpuMed AS DECIMAL(18,1)) AS NVARCHAR(30)) + N'|'
     + CAST(CAST(m.LogicasMed AS DECIMAL(18,1)) AS NVARCHAR(30)) + N'|' + CAST(m.FisicasTotal AS NVARCHAR(20))
FROM med AS m
ORDER BY m.Conjunto, CASE m.Variante WHEN 'O' THEN 1 WHEN 'A' THEN 2 ELSE 3 END;

RAISERROR(N'==== MEDIANA|Conjunto|Variante|N|FilasMin|FilasMax|ElapsedMs|CpuMs|LecturasLogicas|LecturasFisicasTotal', 0, 1) WITH NOWAIT;
DECLARE @i INT = 1, @maxI INT = (SELECT COUNT(*) FROM @lineas);
WHILE @i <= @maxI
BEGIN
    SELECT @msg = t FROM @lineas WHERE n = @i;
    RAISERROR(@msg, 0, 1) WITH NOWAIT;
    SET @i = @i + 1;
END;
RAISERROR(N'==== FIN', 0, 1) WITH NOWAIT;

DROP TABLE #q; DROP TABLE #plan; DROP TABLE #bench;
