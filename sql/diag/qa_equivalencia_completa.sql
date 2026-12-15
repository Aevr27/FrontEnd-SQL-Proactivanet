/* =====================================================================================
   qa_equivalencia_completa.sql  -  SOLO LECTURA.  Base: Tickets_Proactivanet
   Compara la lectura SLOT ORIGINAL de Experiencia contra COMPLETA (prototipo
   aislado, historial git 8eb0059: Claude outputs/prototipo_slot/ExperienciaSlotPrototipo.cs,
   LecturaCompleta), con los TEXTOS EXACTOS que mandaria C# (sin parametros,
   como un lote suelto):

     ORIGINAL  ExperienciaQueries.LeerVolumenMedido(vw_TBSlotCAT), todos los SLOT.
     COMPLETA  vw_Tickets agrupado por (Slot, Categoria cruda BIN2), normalizado una
               vez por grupo y reagrupado por (Slot, llave) con la intercalacion
               de la base; ORDER BY Llave DESC, Slot DESC.

   Que exige (PASS/FAIL)
     - Las mismas filas: (Slot, llave EXACTA) y los siete campos (Periodo, Llave,
       Inc, SorInc, Pet, SorPet, Total). Exacta = bytes + DATALENGTH (ni '=' en
       BIN2 ni VARBINARY solos lo son). Faltantes, sobrantes, duplicadas y
       conteos distintos, con detalle.
     - Las mismas columnas y tipos (sp_describe_first_result_set).
     - Filas y Total por SLOT iguales (incluye -1, 0, 9 y 10: bordes).
     - COMPLETA en el orden que declara (Llave DESC, Slot DESC, intercalacion de
       la base). La ORIGINAL no tiene ORDER BY, asi que su orden no es contrato:
       si coincide con el de COMPLETA se informa (INFO), no se exige.
     - Datos estables entre lecturas (si no: REPETIR).
   Que informa (INFO): cuantos tickets de QA caen en cada caso borde que la
   prueba de LocalDB cubrio (fecha nula, dias 0/29/30/299/300, futuro, NBSP,
   espacios, NULL, vacia, sin barra, '//', variantes de Tipo). Con datos reales
   no se pueden fabricar: se demuestra que COMPLETA coincide en los que existen.

   Solo SELECT y #tablas de sesion (se borran al principio y al final). Ninguna
   escritura en la base, ningun DDL, ningun cambio de configuracion.
   Permisos: db_datareader + EXECUTE en dbo.fn_NormalizaCategoria (COMPLETA la
   llama directo). Costo: ORIGINAL (~6 s) + COMPLETA + tres recorridos de
   dbo.vw_Tickets (~2 s c/u). Fuera de horario pico.
   El texto usa NCHAR(243) para la o acentuada: el archivo queda en ASCII.
   ===================================================================================== */
SET NOCOUNT ON;

IF OBJECT_ID(N'tempdb..#orig') IS NOT NULL DROP TABLE #orig;
IF OBJECT_ID(N'tempdb..#comp') IS NOT NULL DROP TABLE #comp;
IF OBJECT_ID(N'tempdb..#estab') IS NOT NULL DROP TABLE #estab;
IF OBJECT_ID(N'tempdb..#chk') IS NOT NULL DROP TABLE #chk;
IF OBJECT_ID(N'tempdb..#tipos') IS NOT NULL DROP TABLE #tipos;

DECLARE @o NCHAR(1) = NCHAR(243);
DECLARE @sqlOriginal NVARCHAR(MAX) =
      N'SELECT Periodo = Slot, Llave = [Categoria V2], Inc = SUM(ISNULL([Incidencia], 0))'
    + N', SorInc = SUM(ISNULL([SorIA Incidentes], 0))'
    + N', Pet = SUM(ISNULL([Petici' + @o + N'n de Servicio], 0))'
    + N', SorPet = SUM(ISNULL([SorIA Peticiones], 0))'
    + N', Total = SUM([Total general])'
    + N' FROM dbo.vw_TBSlotCAT GROUP BY Slot, [Categoria V2]';
DECLARE @sqlCompleta NVARCHAR(MAX) =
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
    + N'ORDER BY g.Llave DESC, g.Slot DESC';

/* Orden = posicion en que llego cada fila (IDENTITY en INSERT ... EXEC). */
CREATE TABLE #orig (Orden INT IDENTITY(1,1) PRIMARY KEY, Slot INT NULL, Llave NVARCHAR(4000) COLLATE Latin1_General_BIN2 NULL,
                    Inc BIGINT NULL, SorInc BIGINT NULL, Pet BIGINT NULL, SorPet BIGINT NULL, Total BIGINT NULL,
                    K AS ISNULL(CAST(Llave AS VARBINARY(8000)), 0x), L AS ISNULL(DATALENGTH(Llave), -1));
CREATE TABLE #comp (Orden INT IDENTITY(1,1) PRIMARY KEY, Slot INT NULL, Llave NVARCHAR(4000) COLLATE Latin1_General_BIN2 NULL,
                    Inc BIGINT NULL, SorInc BIGINT NULL, Pet BIGINT NULL, SorPet BIGINT NULL, Total BIGINT NULL,
                    K AS ISNULL(CAST(Llave AS VARBINARY(8000)), 0x), L AS ISNULL(DATALENGTH(Llave), -1));
CREATE TABLE #estab (Momento VARCHAR(10), Tickets BIGINT, MaxFecha DATETIME2, HuellaSlots INT, Utc DATETIME2);
CREATE TABLE #chk (Orden INT, Chequeo VARCHAR(120), Resultado VARCHAR(10), Filas BIGINT, Nota VARCHAR(300));
CREATE TABLE #tipos (Consulta VARCHAR(10), Pos INT, Nombre NVARCHAR(128), Tipo NVARCHAR(128));

INSERT #estab
SELECT 'antes', SUM(s.n), MAX(s.mx), CHECKSUM_AGG(BINARY_CHECKSUM(s.Slot, s.n)), SYSUTCDATETIME()
FROM (SELECT Slot = CONVERT(INT, t.Slot), n = COUNT_BIG(*), mx = MAX(t.FechaRegistro)
      FROM dbo.vw_Tickets AS t GROUP BY CONVERT(INT, t.Slot)) AS s;

INSERT #orig (Slot, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC (@sqlOriginal);
INSERT #comp (Slot, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC (@sqlCompleta);

INSERT #estab
SELECT 'despues', SUM(s.n), MAX(s.mx), CHECKSUM_AGG(BINARY_CHECKSUM(s.Slot, s.n)), SYSUTCDATETIME()
FROM (SELECT Slot = CONVERT(INT, t.Slot), n = COUNT_BIG(*), mx = MAX(t.FechaRegistro)
      FROM dbo.vw_Tickets AS t GROUP BY CONVERT(INT, t.Slot)) AS s;

/* Columnas y tipos que recibe C# (sin ejecutar las consultas). */
INSERT #tipos SELECT 'ORIGINAL', d.column_ordinal, d.name, d.system_type_name FROM sys.dm_exec_describe_first_result_set(@sqlOriginal, NULL, 0) AS d;
INSERT #tipos SELECT 'COMPLETA', d.column_ordinal, d.name, d.system_type_name FROM sys.dm_exec_describe_first_result_set(@sqlCompleta, NULL, 0) AS d;

/* ---------------------------------------------------------------- chequeos */
DECLARE @n BIGINT;

SELECT @n = COUNT(*) FROM (SELECT a.Pos FROM (SELECT * FROM #tipos WHERE Consulta = 'ORIGINAL') AS a
                           FULL JOIN (SELECT * FROM #tipos WHERE Consulta = 'COMPLETA') AS b ON b.Pos = a.Pos
                           WHERE a.Pos IS NULL OR b.Pos IS NULL OR a.Nombre <> b.Nombre OR a.Tipo <> b.Tipo) AS d;
INSERT #chk VALUES (1, 'Mismas columnas, en el mismo orden y con los mismos tipos', CASE WHEN @n = 0 AND EXISTS (SELECT 1 FROM #tipos) THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D0');

SELECT @n = COUNT(*) FROM (SELECT o.Slot FROM #orig AS o GROUP BY o.Slot, o.K, o.L HAVING COUNT(*) > 1) AS d;
INSERT #chk VALUES (2, 'ORIGINAL sin filas duplicadas (Slot, llave exacta)', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, NULL);
SELECT @n = COUNT(*) FROM (SELECT c.Slot FROM #comp AS c GROUP BY c.Slot, c.K, c.L HAVING COUNT(*) > 1) AS d;
INSERT #chk VALUES (3, 'COMPLETA sin filas duplicadas (Slot, llave exacta)', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, NULL);

SELECT @n = COUNT(*) FROM #orig AS o WHERE NOT EXISTS (SELECT 1 FROM #comp AS c WHERE c.Slot = o.Slot AND c.K = o.K AND c.L = o.L);
INSERT #chk VALUES (4, 'Filas de ORIGINAL que faltan en COMPLETA', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D1');
SELECT @n = COUNT(*) FROM #comp AS c WHERE NOT EXISTS (SELECT 1 FROM #orig AS o WHERE o.Slot = c.Slot AND o.K = c.K AND o.L = c.L);
INSERT #chk VALUES (5, 'Filas de COMPLETA que no estan en ORIGINAL', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D2');
SELECT @n = COUNT(*) FROM #orig AS o JOIN #comp AS c ON c.Slot = o.Slot AND c.K = o.K AND c.L = o.L
WHERE NOT (ISNULL(c.Inc, -1) = ISNULL(o.Inc, -1) AND ISNULL(c.SorInc, -1) = ISNULL(o.SorInc, -1)
       AND ISNULL(c.Pet, -1) = ISNULL(o.Pet, -1) AND ISNULL(c.SorPet, -1) = ISNULL(o.SorPet, -1)
       AND ISNULL(c.Total, -1) = ISNULL(o.Total, -1));
INSERT #chk VALUES (6, 'Misma fila con conteos distintos (Inc/SorInc/Pet/SorPet/Total)', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D3');
SELECT @n = COUNT(*) FROM (
    SELECT Slot = ISNULL(x.Slot, y.Slot) FROM
      (SELECT o.Slot, F = COUNT(*), T = SUM(o.Total) FROM #orig AS o GROUP BY o.Slot) AS x
      FULL JOIN (SELECT c.Slot, F = COUNT(*), T = SUM(c.Total) FROM #comp AS c GROUP BY c.Slot) AS y ON y.Slot = x.Slot
    WHERE x.Slot IS NULL OR y.Slot IS NULL OR x.F <> y.F OR ISNULL(x.T, -1) <> ISNULL(y.T, -1)) AS d;
INSERT #chk VALUES (7, 'Filas y Total por SLOT iguales (todos los SLOT, bordes incluidos)', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D4');
SELECT @n = COUNT(*) FROM (SELECT o.K, o.L FROM #orig AS o WHERE o.L > 0 EXCEPT SELECT c.K, c.L FROM #comp AS c WHERE c.L > 0
                           UNION ALL
                           SELECT c.K, c.L FROM #comp AS c WHERE c.L > 0 EXCEPT SELECT o.K, o.L FROM #orig AS o WHERE o.L > 0) AS d;
INSERT #chk VALUES (8, 'Universo de categorias (llaves no vacias, exactas) igual', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'C1 / C1&C2 / es_hoja salen de estas llaves en C#');

/* Orden declarado: cada fila >= la siguiente por (Llave DESC, Slot DESC) con la
   intercalacion de la base. */
SELECT @n = COUNT(*) FROM #comp AS a JOIN #comp AS b ON b.Orden = a.Orden + 1
WHERE NOT (a.Llave COLLATE DATABASE_DEFAULT > b.Llave COLLATE DATABASE_DEFAULT
           OR (a.Llave COLLATE DATABASE_DEFAULT = b.Llave COLLATE DATABASE_DEFAULT AND a.Slot > b.Slot));
INSERT #chk VALUES (9, 'COMPLETA en el orden que declara (Llave DESC, Slot DESC)', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, NULL);

INSERT #chk
SELECT 10, 'Datos estables entre lecturas (tickets, fecha maxima, SLOT por ticket)',
       CASE WHEN a.Tickets = d.Tickets AND a.MaxFecha = d.MaxFecha AND a.HuellaSlots = d.HuellaSlots THEN 'PASS' ELSE 'REPETIR' END,
       d.Tickets - a.Tickets, 'si dice REPETIR, una carga o el cambio de dia movio los datos: correr de nuevo'
FROM #estab AS a CROSS JOIN #estab AS d WHERE a.Momento = 'antes' AND d.Momento = 'despues';

/* Informativo: la ORIGINAL no tiene ORDER BY. */
SELECT @n = COUNT(*) FROM #orig AS o JOIN #comp AS c ON c.Orden = o.Orden
WHERE NOT (c.Slot = o.Slot AND c.K = o.K AND c.L = o.L);
INSERT #chk VALUES (11, 'INFO: ORIGINAL llego en el mismo orden que COMPLETA', CASE WHEN @n = 0 AND (SELECT COUNT(*) FROM #orig) = (SELECT COUNT(*) FROM #comp) THEN 'INFO-SI' ELSE 'INFO-NO' END, @n, 'no es contrato: la ORIGINAL no tiene ORDER BY');

/* ---------------------------------------------------------------- salida */
SELECT Seccion = 'R0', Veredicto =
         CASE WHEN EXISTS (SELECT 1 FROM #chk WHERE Resultado = 'FAIL') THEN 'FAIL'
              WHEN EXISTS (SELECT 1 FROM #chk WHERE Resultado = 'REPETIR') THEN 'REPETIR'
              ELSE 'PASS' END,
       Chequeos = (SELECT COUNT(*) FROM #chk WHERE Resultado NOT LIKE 'INFO%'),
       Fallidos = (SELECT COUNT(*) FROM #chk WHERE Resultado IN ('FAIL', 'REPETIR')),
       Servidor = @@SERVERNAME, Base = DB_NAME(),
       Version = CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(30)),
       IntercalacionBase = CAST(DATABASEPROPERTYEX(DB_NAME(), 'Collation') AS NVARCHAR(128)),
       InicioUtc = (SELECT Utc FROM #estab WHERE Momento = 'antes'),
       FinUtc = (SELECT Utc FROM #estab WHERE Momento = 'despues');

SELECT Seccion = 'R1', c.Orden, c.Chequeo, c.Resultado, c.Filas, c.Nota FROM #chk AS c ORDER BY c.Orden;

SELECT Seccion = 'R2',
       FilasOriginal = (SELECT COUNT(*) FROM #orig), FilasCompleta = (SELECT COUNT(*) FROM #comp),
       TotalOriginal = (SELECT SUM(Total) FROM #orig), TotalCompleta = (SELECT SUM(Total) FROM #comp),
       LlavesUniverso = (SELECT COUNT(*) FROM (SELECT DISTINCT K, L FROM #orig WHERE L > 0) AS d),
       FilasLlaveVacia = (SELECT COUNT(*) FROM #orig WHERE L = 0),
       SlotMin = (SELECT MIN(Slot) FROM #orig), SlotMax = (SELECT MAX(Slot) FROM #orig);

SELECT Seccion = 'R3', e.Momento, e.Tickets, e.MaxFecha, e.HuellaSlots, e.Utc FROM #estab AS e ORDER BY e.Utc;

/* Casos borde presentes en los datos de QA (los que COMPLETA tuvo que igualar).
   Un recorrido de dbo.vw_Tickets; d = dias desde FechaRegistro, como Slot. */
SELECT Seccion = 'E1',
       FechaNula = SUM(CASE WHEN t.FechaRegistro IS NULL THEN 1 ELSE 0 END),
       Futuro_SlotNegativo = SUM(CASE WHEN t.Slot < 0 THEN 1 ELSE 0 END),
       Dia0 = SUM(CASE WHEN x.d = 0 THEN 1 ELSE 0 END),
       Dia29 = SUM(CASE WHEN x.d = 29 THEN 1 ELSE 0 END),
       Dia30 = SUM(CASE WHEN x.d = 30 THEN 1 ELSE 0 END),
       Dia299 = SUM(CASE WHEN x.d = 299 THEN 1 ELSE 0 END),
       Dia300 = SUM(CASE WHEN x.d = 300 THEN 1 ELSE 0 END),
       CategoriaNula = SUM(CASE WHEN t.Categoria IS NULL THEN 1 ELSE 0 END),
       CategoriaVacia = SUM(CASE WHEN t.Categoria = N'' THEN 1 ELSE 0 END),
       CategoriaConNBSP = SUM(CASE WHEN CHARINDEX(NCHAR(160), t.Categoria) > 0 THEN 1 ELSE 0 END),
       CategoriaConEspaciosExtremos = SUM(CASE WHEN DATALENGTH(t.Categoria) <> DATALENGTH(LTRIM(RTRIM(t.Categoria))) THEN 1 ELSE 0 END),
       CategoriaSinBarraInicial = SUM(CASE WHEN t.Categoria NOT LIKE N'/%' THEN 1 ELSE 0 END),
       CategoriaConDobleBarra = SUM(CASE WHEN CHARINDEX(N'//', t.Categoria) > 0 THEN 1 ELSE 0 END),
       TipoNulo = SUM(CASE WHEN t.Tipo IS NULL THEN 1 ELSE 0 END),
       TipoVacioOEspacios = SUM(CASE WHEN t.Tipo IS NOT NULL AND LTRIM(RTRIM(t.Tipo)) = N'' THEN 1 ELSE 0 END),
       TipoConEspaciosExtremos = SUM(CASE WHEN DATALENGTH(t.Tipo) <> DATALENGTH(LTRIM(RTRIM(t.Tipo))) THEN 1 ELSE 0 END),
       FiltroNotSorIADeskSmart = SUM(CASE WHEN t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes') AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart' THEN 1 ELSE 0 END)
FROM dbo.vw_Tickets AS t
CROSS APPLY (SELECT d = DATEDIFF(DAY, t.FechaRegistro, DATEADD(HOUR, -6, SYSUTCDATETIME()))) AS x;

/* Valores de Tipo exactos (BIN2) y en que columna cuentan: cubre mayusculas,
   espacios y acentos ('Peticion' sin tilde). */
SELECT Seccion = 'E2', TipoExacto = LTRIM(RTRIM(t.Tipo)) COLLATE Latin1_General_BIN2,
       CuentaComo = CASE WHEN ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo') = N'Incidencia' THEN 'Inc'
                         WHEN ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo') = N'SorIA Incidentes' THEN 'SorInc'
                         WHEN ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo') IN (N'Petici' + NCHAR(243) + N'n de Servicio', N'Peticion de Servicio') THEN 'Pet'
                         WHEN ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo') = N'SorIA Peticiones' THEN 'SorPet'
                         ELSE 'solo Total' END,
       Tickets = COUNT_BIG(*)
FROM dbo.vw_Tickets AS t
WHERE t.FechaRegistro IS NOT NULL
GROUP BY LTRIM(RTRIM(t.Tipo)) COLLATE Latin1_General_BIN2,
         CASE WHEN ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo') = N'Incidencia' THEN 'Inc'
              WHEN ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo') = N'SorIA Incidentes' THEN 'SorInc'
              WHEN ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo') IN (N'Petici' + NCHAR(243) + N'n de Servicio', N'Peticion de Servicio') THEN 'Pet'
              WHEN ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo') = N'SorIA Peticiones' THEN 'SorPet'
              ELSE 'solo Total' END
ORDER BY Tickets DESC;

/* Detalle (maximo 200 por seccion; vacio si el chequeo paso). */
SELECT Seccion = 'D0', Consulta = ISNULL(a.Consulta, b.Consulta), Pos = ISNULL(a.Pos, b.Pos),
       NombreOriginal = a.Nombre, TipoOriginal = a.Tipo, NombreCompleta = b.Nombre, TipoCompleta = b.Tipo
FROM (SELECT * FROM #tipos WHERE Consulta = 'ORIGINAL') AS a
FULL JOIN (SELECT * FROM #tipos WHERE Consulta = 'COMPLETA') AS b ON b.Pos = a.Pos
WHERE a.Pos IS NULL OR b.Pos IS NULL OR a.Nombre <> b.Nombre OR a.Tipo <> b.Tipo;
SELECT TOP (200) Seccion = 'D1', o.Slot, o.Llave, o.L, LlaveHex = CONVERT(VARCHAR(200), o.K, 1), o.Total
FROM #orig AS o WHERE NOT EXISTS (SELECT 1 FROM #comp AS c WHERE c.Slot = o.Slot AND c.K = o.K AND c.L = o.L)
ORDER BY o.Slot, o.K;
SELECT TOP (200) Seccion = 'D2', c.Slot, c.Llave, c.L, LlaveHex = CONVERT(VARCHAR(200), c.K, 1), c.Total
FROM #comp AS c WHERE NOT EXISTS (SELECT 1 FROM #orig AS o WHERE o.Slot = c.Slot AND o.K = c.K AND o.L = c.L)
ORDER BY c.Slot, c.K;
SELECT TOP (200) Seccion = 'D3', o.Slot, o.Llave,
       OrigInc = o.Inc, CompInc = c.Inc, OrigSorInc = o.SorInc, CompSorInc = c.SorInc, OrigPet = o.Pet, CompPet = c.Pet,
       OrigSorPet = o.SorPet, CompSorPet = c.SorPet, OrigTotal = o.Total, CompTotal = c.Total
FROM #orig AS o JOIN #comp AS c ON c.Slot = o.Slot AND c.K = o.K AND c.L = o.L
WHERE NOT (ISNULL(c.Inc, -1) = ISNULL(o.Inc, -1) AND ISNULL(c.SorInc, -1) = ISNULL(o.SorInc, -1)
       AND ISNULL(c.Pet, -1) = ISNULL(o.Pet, -1) AND ISNULL(c.SorPet, -1) = ISNULL(o.SorPet, -1)
       AND ISNULL(c.Total, -1) = ISNULL(o.Total, -1))
ORDER BY o.Slot, o.K;
SELECT Seccion = 'D4', Slot = ISNULL(x.Slot, y.Slot), FilasOriginal = x.F, FilasCompleta = y.F, TotalOriginal = x.T, TotalCompleta = y.T
FROM (SELECT o.Slot, F = COUNT(*), T = SUM(o.Total) FROM #orig AS o GROUP BY o.Slot) AS x
FULL JOIN (SELECT c.Slot, F = COUNT(*), T = SUM(c.Total) FROM #comp AS c GROUP BY c.Slot) AS y ON y.Slot = x.Slot
ORDER BY ISNULL(x.Slot, y.Slot);

DROP TABLE #orig; DROP TABLE #comp; DROP TABLE #estab; DROP TABLE #chk; DROP TABLE #tipos;
