/* fixture_datos.sql - datos DESECHABLES para la replica de fixture_esquema.sql.
   El arnes reemplaza __N__ (tickets) y __MIXTAS__ (1 = grafias que solo difieren
   en mayusculas, para grupos mixtos en una base _CI). NUNCA en QA.

   Cubre: limites de SLOT (dias 0, 29/30, 299/300 y manana = SLOT -1), fecha
   NULL, todos los filtros de vw_Tickets (grupos y categorias de su lista, Grupo
   NULL, TipoRelacion 'Dependiente' y NULL, Estado 'Rechazada', FirmaSolucion
   'Desk, Smart'), las variantes de Tipo que cuentan o no en cada columna,
   categorias con NBSP, espacios, NULL, vacia, sin barra, '//', solo historicas
   (SLOT >= 12) y duplicadas por muchos tickets. */
SET NOCOUNT ON;
DECLARE @n INT = __N__, @mixtas BIT = __MIXTAS__;
DECLARE @hoy DATE = CAST(DATEADD(HOUR, -6, SYSUTCDATETIME()) AS DATE);
DECLARE @base DATETIME2(0) = CAST(@hoy AS DATETIME2(0));

DECLARE @gx TABLE (i INT PRIMARY KEY, g NVARCHAR(255));      -- excluidos por vw_Tickets
INSERT @gx VALUES (0, N'Datos Maestros'), (1, N'Datos Maestros - Análisis'), (2, N'SorIA'), (3, N'Soporte RH');
DECLARE @cx TABLE (i INT PRIMARY KEY, c NVARCHAR(500));      -- excluidas por vw_Tickets
INSERT @cx VALUES (0, N'/S-Energeticos/SAP'), (1, N'/S-Planogramas/Sistema/Sin acceso a la liga');
DECLARE @tipo TABLE (i INT PRIMARY KEY, t NVARCHAR(100));
INSERT @tipo VALUES (0, N'Incidencia'), (1, N' SorIA Incidentes '), (2, N'Petición de Servicio'), (3, N'Peticion de Servicio'),
                    (4, N'SorIA Peticiones'), (5, N''), (6, NULL), (7, N'incidencia'), (8, N'Otro tipo'),
                    (9, N'SorIA Incidentes'), (10, N'  Petición de Servicio'), (11, N'Incidencia ');

;WITH k AS (SELECT TOP (@n) k = ROW_NUMBER() OVER (ORDER BY (SELECT NULL))
            FROM sys.all_objects AS a CROSS JOIN sys.all_objects AS b CROSS JOIN sys.all_objects AS c),
x AS (
    SELECT k.k, d = k.k % 50,
           ruta = N'/S-Servicio ' + CAST(k.k % 37 AS NVARCHAR(10)) + N'/Sub ' + CAST((k.k / 37) % 9 AS NVARCHAR(10))
                + N'/Hoja ' + CAST((k.k / 333) % 5 AS NVARCHAR(10))
    FROM k)
INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Grupo, Categoria, Tipo, TipoRelacion, Estado, Subestado, FirmaSolucion,
                    TecnicoSegundaLinea, Tienda, Cliente, Sucursal, Titulo, FechaUltimaModificacion, FechaUltimaCargaDW)
SELECT N'T' + RIGHT(N'0000000' + CAST(x.k AS NVARCHAR(10)), 8),
       CASE WHEN x.k % 997 = 0 THEN NULL
            WHEN x.d = 5 THEN DATEADD(SECOND, (x.k * 7919) % 86400, DATEADD(DAY, -(360 + x.k % 300), @base))
            WHEN x.k % 1499 = 1 THEN DATEADD(SECOND, (x.k * 7919) % 86400, DATEADD(DAY, 1 + x.k % 20, @base))
            ELSE DATEADD(SECOND, (x.k * 7919) % 86400, DATEADD(DAY, -(x.k % 720), @base)) END,
       -- Grupo excluido segun (k / 50), NO segun k % 50: asi cada variante de
       -- categoria (d = k % 50) cae tanto en grupos excluidos como en validos y
       -- llega a las lecturas. NULL en Categoria lo excluye vw_Tickets (NOT IN).
       CASE WHEN x.k % 211 = 0 THEN NULL
            WHEN (x.k / 50) % 10 < 5 THEN (SELECT g FROM @gx WHERE i = x.k % 4)
            ELSE N'Grupo ' + CAST(x.k % 23 AS NVARCHAR(10)) END,
       CASE x.d WHEN 0 THEN x.ruta + NCHAR(160)
                WHEN 1 THEN N'  ' + x.ruta + N'   '
                WHEN 2 THEN NULL
                WHEN 3 THEN N''
                WHEN 4 THEN (SELECT c FROM @cx WHERE i = x.k % 2)
                WHEN 5 THEN N'/Historico/Solo ' + CAST(x.k % 40 AS NVARCHAR(10)) + N'/Hoja'
                WHEN 6 THEN CASE WHEN @mixtas = 1 THEN UPPER(x.ruta) ELSE x.ruta END
                WHEN 7 THEN CASE WHEN @mixtas = 1 THEN LOWER(x.ruta) ELSE x.ruta END
                WHEN 8 THEN N'Sin barra ' + CAST(x.k % 7 AS NVARCHAR(10)) + N'/X/Y'
                WHEN 9 THEN N'//Doble/Barra ' + CAST(x.k % 3 AS NVARCHAR(10))
                WHEN 10 THEN NCHAR(160) + x.ruta
                ELSE x.ruta END,
       (SELECT t FROM @tipo WHERE i = x.k % 12),
       CASE WHEN x.k % 33 = 0 THEN N'Dependiente' WHEN x.k % 47 = 0 THEN NULL
            ELSE CHOOSE(x.k % 3 + 1, N'Directa', N'Hija', N' Padre ') END,
       CASE WHEN x.k % 59 = 0 THEN N'Rechazada' WHEN x.k % 61 = 0 THEN NULL ELSE N'Cerrado' END,
       N'Subestado ' + CAST(x.k % 9 AS NVARCHAR(10)),
       CASE WHEN x.k % 71 = 0 THEN N'Desk, Smart' WHEN x.k % 73 = 0 THEN NULL ELSE N'Usuario' END,
       N'Tecnico ' + CAST(x.k % 120 AS NVARCHAR(10)),
       N'Tienda ' + CAST(x.k % 800 AS NVARCHAR(10)),
       N'Cliente ' + CAST(x.k % 5000 AS NVARCHAR(10)),
       N'Sucursal ' + CAST(x.k % 300 AS NVARCHAR(10)),
       N'Titulo del ticket ' + REPLICATE(N'x', 40 + x.k % 90),
       @base, @base
FROM x;

/* Bordes de SLOT: una categoria por caso, todo lo demas valido. */
INSERT dbo.Tickets (CodigoTicket, FechaRegistro, Grupo, Categoria, Tipo, TipoRelacion, Estado, Subestado, FirmaSolucion,
                    TecnicoSegundaLinea, Tienda, Cliente, Sucursal, Titulo, FechaUltimaModificacion, FechaUltimaCargaDW)
SELECT N'B' + b.codigo, b.fecha, N'Grupo borde', N'/Borde/' + b.codigo, N'Incidencia', N'Directa', N'Cerrado', N'S',
       N'Usuario', N'T', N'Ti', N'C', N'Su', N'Borde', @base, @base
FROM (VALUES (N'd0_ini',    DATEADD(DAY, 0, @base)),
             (N'd0_fin',    DATEADD(SECOND, 86399, @base)),
             (N'manana',    DATEADD(DAY, 1, @base)),
             (N'manana_fin', DATEADD(SECOND, 86399, DATEADD(DAY, 1, @base))),
             (N'pasado',    DATEADD(DAY, 2, @base)),
             (N'd29_fin',   DATEADD(SECOND, 86399, DATEADD(DAY, -29, @base))),
             (N'd30_ini',   DATEADD(DAY, -30, @base)),
             (N'd299_ini',  DATEADD(DAY, -299, @base)),
             (N'd299_fin',  DATEADD(SECOND, 86399, DATEADD(DAY, -299, @base))),
             (N'd300_ini',  DATEADD(DAY, -300, @base)),
             (N'd300_fin',  DATEADD(SECOND, 86399, DATEADD(DAY, -300, @base))),
             (N'd301_fin',  DATEADD(SECOND, 86399, DATEADD(DAY, -301, @base))),
             (N'sin_fecha', NULL)) AS b(codigo, fecha);

INSERT dbo.CatLiderGrupo (Grupo, Lider)
SELECT DISTINCT t.Grupo, N'Lider ' + t.Grupo FROM dbo.Tickets AS t WHERE t.Grupo IS NOT NULL;

/* Indices de QA (P0c) que importan a estas lecturas. */
CREATE NONCLUSTERED INDEX IX_Tickets_CorreoQA_FechaCategoriaGrupo ON dbo.Tickets (FechaRegistro)
    INCLUDE (Categoria, Cliente, CodigoTicket, Estado, FirmaSolucion, Grupo, Subestado, Sucursal, TecnicoSegundaLinea, Tienda, Tipo, TipoRelacion, Titulo);
CREATE NONCLUSTERED INDEX IX_Tickets_SlotsPivot ON dbo.Tickets (FechaRegistro, TipoRelacion, Tipo)
    INCLUDE (Categoria, Estado, Grupo, Subestado, TecnicoSegundaLinea);
CREATE NONCLUSTERED INDEX IX_Tickets_FechaRegistro ON dbo.Tickets (FechaRegistro) INCLUDE (Categoria, Estado);
CREATE NONCLUSTERED INDEX IX_Tickets_Subestado ON dbo.Tickets (Subestado);
CREATE NONCLUSTERED INDEX IX_Tickets_Grupo ON dbo.Tickets (Grupo);
CREATE NONCLUSTERED INDEX IX_Tickets_Categoria ON dbo.Tickets (Categoria);
CREATE UNIQUE NONCLUSTERED INDEX UQ_Tickets_ClaveTicket ON dbo.Tickets (ClaveTicket);
UPDATE STATISTICS dbo.Tickets WITH FULLSCAN;
UPDATE STATISTICS dbo.CatLiderGrupo WITH FULLSCAN;
