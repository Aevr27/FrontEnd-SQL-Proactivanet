/* diag_grafias_fixture.sql - esquema y semilla DESECHABLES para probar
   diag_experiencia_grafias_por_slot.sql en LocalDB. NUNCA en QA.
   1) DDL y SEMILLA: copia exacta de las constantes DDL y SEMILLA de
      tools/tests/UniversoCategoriasSqlLocalDbSmoke.cs (el caso /red/wan del SLOT 15).
   2) Extras para los casos que esa prueba no cubre. */
GO

CREATE FUNCTION dbo.fn_NormalizaCategoria (@Categoria NVARCHAR(500))
RETURNS NVARCHAR(500) WITH SCHEMABINDING AS
BEGIN
    DECLARE @s NVARCHAR(500) = LTRIM(RTRIM(REPLACE(ISNULL(@Categoria,N''), NCHAR(160), N' ')));
    RETURN @s;
END;
GO
CREATE FUNCTION dbo.fn_CategoriaC1 (@Categoria NVARCHAR(500))
RETURNS NVARCHAR(500) WITH SCHEMABINDING AS
BEGIN
    DECLARE @s NVARCHAR(500) = dbo.fn_NormalizaCategoria(@Categoria);
    DECLARE @start INT, @next INT;
    IF @s = N'' RETURN N'';
    SET @start = CASE WHEN LEFT(@s,1) = N'/' THEN 2 ELSE 1 END;
    SET @next = CHARINDEX(N'/', @s, @start);
    IF @next = 0 RETURN LTRIM(RTRIM(SUBSTRING(@s, @start, 500)));
    RETURN LTRIM(RTRIM(SUBSTRING(@s, @start, @next - @start)));
END;
GO
CREATE FUNCTION dbo.fn_CategoriaC1C2 (@Categoria NVARCHAR(500))
RETURNS NVARCHAR(500) WITH SCHEMABINDING AS
BEGIN
    DECLARE @s NVARCHAR(500) = dbo.fn_NormalizaCategoria(@Categoria);
    DECLARE @p1 INT, @p2 INT, @p3 INT;
    IF @s = N'' RETURN N'';
    IF LEFT(@s,1) <> N'/' SET @s = N'/' + @s;
    SET @p1 = 1;
    SET @p2 = CHARINDEX(N'/', @s, @p1 + 1);
    IF @p2 = 0 RETURN @s;
    SET @p3 = CHARINDEX(N'/', @s, @p2 + 1);
    IF @p3 = 0 RETURN @s;
    RETURN LEFT(@s, @p3 - 1);
END;
GO
CREATE TABLE dbo.Tickets (
    CodigoTicket NVARCHAR(30) NOT NULL PRIMARY KEY, FechaRegistro DATETIME NULL, Categoria NVARCHAR(600) NULL,
    Tipo NVARCHAR(60) NULL, TipoRelacion NVARCHAR(60) NULL, Estado NVARCHAR(60) NULL, Subestado NVARCHAR(60) NULL,
    Grupo NVARCHAR(100) NULL, TecnicoSegundaLinea NVARCHAR(100) NULL, Tienda NVARCHAR(200) NULL, Cliente NVARCHAR(200) NULL,
    FechaUltimaCargaDW DATETIME NULL);
GO
CREATE VIEW dbo.vw_Tickets AS
SELECT t.CodigoTicket, t.FechaRegistro, t.Categoria, t.Tipo, t.TipoRelacion, t.Estado, t.Subestado, t.Grupo,
       t.TecnicoSegundaLinea, t.Tienda, t.Cliente, t.FechaUltimaCargaDW,
       Slot = FLOOR(DATEDIFF(DAY, t.FechaRegistro, DATEADD(HOUR, -6, SYSUTCDATETIME())) / 30.0)
FROM dbo.Tickets AS t;
GO
CREATE VIEW dbo.vw_TicketsSlotsBase AS
SELECT t.CodigoTicket, t.FechaRegistro, Slot = t.Slot,
    CategoriaV2 = dbo.fn_NormalizaCategoria(t.Categoria), C1 = dbo.fn_CategoriaC1(t.Categoria), C1C2 = dbo.fn_CategoriaC1C2(t.Categoria),
    Aplica = CONVERT(NVARCHAR(2), N'Si'),
    TipoRelacion = ISNULL(NULLIF(LTRIM(RTRIM(t.TipoRelacion)), N''), N'Sin tipo relacion'),
    TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo'),
    t.Estado, t.Subestado, t.Grupo, t.TecnicoSegundaLinea, t.Tienda, t.FechaUltimaCargaDW
FROM dbo.vw_Tickets AS t
WHERE t.FechaRegistro IS NOT NULL
  AND t.Slot IS NOT NULL;
GO
CREATE VIEW dbo.vw_TBSlotCAT AS
SELECT b.Slot, [Categoria V2] = b.CategoriaV2, b.Aplica, [Tipo relación] = b.TipoRelacion,
    [Incidencia] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END), 0),
    [Petición de Servicio] = NULLIF(SUM(CASE WHEN b.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END), 0),
    [SorIA Peticiones] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END), 0),
    [SorIA Incidentes] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END), 0),
    [Total general] = COUNT_BIG(*)
FROM dbo.vw_TicketsSlotsBase AS b
GROUP BY b.Slot, b.CategoriaV2, b.Aplica, b.TipoRelacion;
GO
CREATE VIEW dbo.vw_TicketsMesBase AS
SELECT t.CodigoTicket, t.FechaRegistro, Anio = YEAR(t.FechaRegistro), Mes = MONTH(t.FechaRegistro),
    CategoriaV2 = dbo.fn_NormalizaCategoria(t.Categoria), C1 = dbo.fn_CategoriaC1(t.Categoria), C1C2 = dbo.fn_CategoriaC1C2(t.Categoria),
    Aplica = CONVERT(NVARCHAR(2), N'Si'),
    TipoRelacion = ISNULL(NULLIF(LTRIM(RTRIM(t.TipoRelacion)), N''), N'Sin tipo relacion'),
    TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo'),
    t.Estado, t.Grupo
FROM dbo.vw_Tickets AS t
WHERE t.FechaRegistro IS NOT NULL;
GO
CREATE VIEW dbo.vw_TBMesCAT AS
SELECT b.Anio, b.Mes, [Categoria V2] = b.CategoriaV2, b.Aplica, [Tipo relación] = b.TipoRelacion,
    [Incidencia] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END), 0),
    [Petición de Servicio] = NULLIF(SUM(CASE WHEN b.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END), 0),
    [SorIA Peticiones] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END), 0),
    [SorIA Incidentes] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END), 0),
    [Total general] = COUNT_BIG(*)
FROM dbo.vw_TicketsMesBase AS b
GROUP BY b.Anio, b.Mes, b.CategoriaV2, b.Aplica, b.TipoRelacion;
GO
CREATE TABLE dbo.CatPrefijoProblem (Prefijo NVARCHAR(20), ControlDeFecha BIT);
CREATE TABLE dbo.Problem (Codigo NVARCHAR(30), Prefijo NVARCHAR(20), Titulo NVARCHAR(400), TipoIniciativa NVARCHAR(50), Estado NVARCHAR(50),
  FechaAnalisis DATE, FechaSolucion DATE, FechaCierre DATE, NroCambioFechaAnalisis INT, NroCambioFechaSolucion INT, NroCambioFechaCierre INT,
  Descripcion NVARCHAR(MAX), Observaciones NVARCHAR(MAX), FechaCreacion DATETIME, OwnerServicio NVARCHAR(200), OwnerProblem NVARCHAR(200),
  Direccion NVARCHAR(200), VigenteEnOrigen BIT);
CREATE TABLE dbo.ProblemCategoria (Codigo NVARCHAR(30), VigenteEnOrigen BIT);
CREATE TABLE dbo.vw_ProblemCategoria (Codigo NVARCHAR(30), Categoria NVARCHAR(500), C1 NVARCHAR(500), C1C2 NVARCHAR(500),
  Iniciativa NVARCHAR(400), Titulo NVARCHAR(400), Estado NVARCHAR(50), TipoAgrupado NVARCHAR(50), TicketsReduce INT, PctDisminucion FLOAT,
  FechaSolucion DATE, FechaCierre DATE, NroCambioFechaSolucion INT, NroCambioFechaCierre INT, VigenteEnOrigen BIT);
CREATE TABLE dbo.CatCategoriaDueno (CategoriaN2 NVARCHAR(500), C1 NVARCHAR(500), ProductOwner NVARCHAR(200), ServiceOwner NVARCHAR(200),
  DirectorPO NVARCHAR(200), VigenteEnOrigen BIT);
CREATE TABLE dbo.CatPersona (Nombre NVARCHAR(200), Manager NVARCHAR(200), VigenteEnOrigen BIT);
GO

GO

SET NOCOUNT ON;
DECLARE @ahora DATETIME = DATEADD(HOUR, -6, SYSUTCDATETIME());
CREATE TABLE #c (id INT IDENTITY(0,1), ruta NVARCHAR(600) NULL);
INSERT #c (ruta) VALUES (N'/Red/LAN/Switch'), (N'/Red/LAN/Switch' + NCHAR(160)), (N'  /Red/WAN  '), (N'/Soria/PV/Precios'),
  (N'/Arbol/Rama'), (N'/Larga/' + REPLICATE(N'x', 520)), (N'/Larga/' + REPLICATE(N'x', 520) + N'zz'), (NULL), (N''),
  (N'Sin barra/X/Y'), (N'/Svc1/Sub/Hoja'), (N'/Svc2/Sub/Hoja'), (N'/Svc3/Otra/Hoja');
DECLARE @n INT = (SELECT COUNT(*) FROM #c);
;WITH k AS (SELECT TOP (24000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS k FROM sys.all_objects a CROSS JOIN sys.all_objects b)
INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Categoria, Tipo, TipoRelacion, Cliente, FechaUltimaCargaDW)
SELECT N'G' + CAST(k AS NVARCHAR(20)), DATEADD(MINUTE, -CAST(k % 1440 AS INT), DATEADD(DAY, -CAST(k % 600 AS INT), @ahora)),
       (SELECT ruta FROM #c WHERE id = CAST((k * 7) % @n AS INT)),
       CHOOSE(CAST(k % 8 AS INT) + 1, N'Incidencia', N' SorIA Incidentes ', N'Petición de Servicio', N'Peticion de Servicio',
              N'SorIA Peticiones', N'', NULL, N'incidencia'),
       CHOOSE(CAST(k % 3 AS INT) + 1, N'Directa', N'Hija', NULL), N'X', @ahora
FROM k;
-- Bordes: (codigo, SLOT, ruta, cuantos). SLOT NULL = sin fecha.
DECLARE @b TABLE (pre NVARCHAR(10), slot INT NULL, ruta NVARCHAR(600), n INT);
INSERT @b VALUES
  (N'VJ', 12, N'/Viejo/Solo/Historico', 6), (N'VJ2', 13, N'/Viejo/Solo/Historico', 4),
  (N'CM', 12, N'/Caso/Mixto/Hoja', 5), (N'CMB', 14, N'/caso/mixto/hoja', 5),
  (N'RW', 15, N'/red/wan', 3),
  (N'AR', 16, N'/Arbol/Rama/Hoja', 4),
  (N'FU', -1, N'/Futuro/Solo', 2),
  (N'SF', NULL, N'/SinFecha/X', 2),
  (N'MX', 11, N'/Mixto/Mismo/Hoja', 3), (N'MXB', 11, N'/MIXTO/Mismo/Hoja', 3);
INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Categoria, Tipo, Cliente, FechaUltimaCargaDW)
SELECT b.pre + CAST(v.i AS NVARCHAR(5)),
       CASE WHEN b.slot IS NULL THEN NULL ELSE DATEADD(DAY, -(30 * b.slot + 5), @ahora) END,
       b.ruta, N'Incidencia', N'X', @ahora
FROM @b AS b CROSS APPLY (SELECT TOP (b.n) i = ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) FROM sys.all_objects) AS v;

INSERT dbo.CatPrefijoProblem VALUES (N'PRB', 1);
INSERT dbo.Problem VALUES
  (N'PRB1', N'PRB', N'Sobre historica', N'Problem', N'En Solución', '2026-10-01', '2026-12-31', NULL, 0, 0, 0, N'd1', N'o1', '2026-09-01', N'SO V', N'PO V', N'Dir V', 1),
  (N'PRB2', N'PRB', N'Sin tickets', N'Mejora', N'En Análisis', '2026-12-31', NULL, NULL, 0, 0, 0, N'd2', NULL, '2026-10-01', N'SO I', N'PO I', N'Dir I', 1);
INSERT dbo.ProblemCategoria VALUES (N'PRB1', 1), (N'PRB2', 1);
INSERT dbo.vw_ProblemCategoria VALUES
  (N'PRB1', N'/Viejo/Solo/Historico', N'Viejo', N'/Viejo/Solo', N'Sobre historica', N'Sobre historica', N'En Solución', N'Problem', 5, 0.1, '2026-12-31', NULL, 0, 0, 1),
  (N'PRB2', N'/Ini/Sin/Tickets', N'Ini', N'/Ini/Sin', N'Sin tickets', N'Sin tickets', N'En Análisis', N'Mejora', 2, 0.2, NULL, NULL, 0, 0, 1);
INSERT dbo.CatCategoriaDueno VALUES
  (N'/Viejo/Solo', N'Viejo', N'PO V', N'SO V', N'Dir V', 1), (N'/Red/WAN', N'Red', N'PO R', N'SO R', N'Dir R', 1),
  (N'/Arbol/Rama', N'Arbol', N'PO A', N'SO A', N'Dir A', 1), (N'/Caso/Mixto', N'Caso', N'PO C', N'SO C', N'Dir C', 1);
INSERT dbo.CatPersona VALUES (N'SO V', N'Mgr V', 1), (N'SO R', N'Mgr R', 1), (N'SO A', N'Mgr A', 1), (N'SO C', N'Mgr C', 1);

GO
/* ---- Extras para diag_experiencia_grafias_por_slot.sql (no estan en
   UniversoCategoriasSqlLocalDbSmoke.cs). Cada par comparte fecha, asi que cae
   en el mismo SLOT y en el mismo MES. ---- */
SET NOCOUNT ON;
DECLARE @ahora DATETIME = DATEADD(HOUR, -6, SYSUTCDATETIME());
DECLARE @x TABLE (pre NVARCHAR(10), slot INT, ruta NVARCHAR(600), n INT);
INSERT @x VALUES
  -- padre que siempre existe; sus dos hijas son un grupo mixto: alguna sale, el padre nunca es hoja
  (N'XPA', 2, N'/Padre/Ruta', 2), (N'XPH', 13, N'/Padre/Ruta/Hija', 2), (N'XPHB', 13, N'/Padre/Ruta/HIJA', 2),
  -- grupo mixto cuyo C1 y C1&C2 son iguales: el nivel existe siempre aunque ninguna ruta este asegurada
  (N'XGN', 18, N'/Grupo/Nivel/a', 2), (N'XGNB', 18, N'/Grupo/Nivel/A', 2),
  -- padre que siempre existe con UNA hija en riesgo: su es_hoja depende de que grafia gane
  (N'XHD', 4, N'/Hoja/Dep', 2), (N'XHX', 17, N'/Hoja/Dep/x', 2), (N'XHXB', 17, N'/HOJA/Dep/x', 2),
  -- grupo mixto en la ventana; la minuscula tiene iniciativa (PRB3) y queda asegurada
  (N'XIC', 5, N'/Ini/Caso/A', 2), (N'XICB', 5, N'/ini/caso/a', 2),
  -- grupo mixto en la ventana; la iniciativa PRB9 no tiene fila en dbo.Problem: C# no la lee
  (N'XHU', 6, N'/Huerfana/Caso/A', 2), (N'XHUB', 6, N'/huerfana/caso/a', 2),
  -- solo acento: mismo grupo en una base _AI, grupos distintos en _AS
  (N'XCF', 3, N'/Café/Menu', 2), (N'XCFB', 3, N'/Cafe/Menu', 2);
INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Categoria, Tipo, Cliente, FechaUltimaCargaDW)
SELECT x.pre + CAST(v.i AS NVARCHAR(5)), DATEADD(DAY, -(30 * x.slot + 5), @ahora), x.ruta, N'Incidencia', N'X', @ahora
FROM @x AS x CROSS APPLY (SELECT TOP (x.n) i = ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) FROM sys.all_objects) AS v;

-- Grupo mixto en un SLOT de la ventana cuyas dos grafias quedan SOLAS en meses
-- distintos del anio: la lectura por mes asegura las dos. Se busca un SLOT
-- 1..9 que cruce un cambio de mes dentro del anio; si no hay (enero), no se
-- siembra y la prueba lo informa.
DECLARE @hoy DATE = CAST(@ahora AS DATE), @k INT = 1, @tarde DATE = NULL, @hi DATE, @lo DATE;
WHILE @k <= 9 AND @tarde IS NULL
BEGIN
    SET @hi = DATEADD(DAY, -30 * @k, @hoy);
    SET @lo = DATEADD(DAY, -29, @hi);
    IF MONTH(@lo) <> MONTH(@hi) AND YEAR(@lo) = YEAR(@hoy)
        SET @tarde = DATEFROMPARTS(YEAR(@hi), MONTH(@hi), 1);
    SET @k = @k + 1;
END;
IF @tarde IS NOT NULL
    INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Categoria, Tipo, Cliente, FechaUltimaCargaDW) VALUES
      (N'XMS1', DATEADD(HOUR, 12, CAST(@tarde AS DATETIME)), N'/Mes/Salva', N'Incidencia', N'X', @ahora),
      (N'XMS2', DATEADD(HOUR, 12, CAST(@tarde AS DATETIME)), N'/Mes/Salva', N'Incidencia', N'X', @ahora),
      (N'XMSB1', DATEADD(HOUR, 12, CAST(DATEADD(DAY, -1, @tarde) AS DATETIME)), N'/MES/Salva', N'Incidencia', N'X', @ahora),
      (N'XMSB2', DATEADD(HOUR, 12, CAST(DATEADD(DAY, -1, @tarde) AS DATETIME)), N'/MES/Salva', N'Incidencia', N'X', @ahora);

INSERT dbo.Problem VALUES
  (N'PRB3', N'PRB', N'Sobre grafia mixta', N'Problem', N'En Solución', '2026-10-01', NULL, NULL, 0, 0, 0, N'd3', NULL, '2026-09-01', N'SO I', N'PO I', N'Dir I', 1);
INSERT dbo.ProblemCategoria VALUES (N'PRB3', 1), (N'PRB9', 1);
INSERT dbo.vw_ProblemCategoria VALUES
  (N'PRB3', N'/ini/caso/a', N'ini', N'/ini/caso', N'Sobre grafia mixta', N'Sobre grafia mixta', N'En Solución', N'Problem', 1, 0.1, NULL, NULL, 0, 0, 1),
  (N'PRB9', N'/huerfana/caso/a', N'huerfana', N'/huerfana/caso', N'Huerfana', N'Huerfana', N'En Solución', N'Problem', 1, 0.1, NULL, NULL, 0, 0, 1);
GO
