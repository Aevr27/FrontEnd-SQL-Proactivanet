/* =====================================================================================
   qa_equivalencia_slot_a_u1.sql  -  SOLO LECTURA.  Base: Tickets_Proactivanet
   Compara la lectura SLOT ACTUAL de Experiencia contra A + U1 (claude-branch, sin
   commitear, App_Code/ExperienciaQueries.cs) con los TEXTOS EXACTOS de C#:

     ORIGINAL  LeerVolumenMedido(vw_TBSlotCAT) de HEAD: todos los SLOT, sin WHERE.
     A         la misma lectura con WHERE Slot >= 0 AND Slot <= @slotMax (@slotMax INT = 9).
     U1        LeerUniversoFueraDeVentana: (Slot, Llave) fuera de 0..@slotMax.

   Que reproduce de C#
     - Ventana 0..9: C# usa las filas (Slot, Llave, Inc, SorInc, Pet, SorPet, Total).
       ORIGINAL[0..9] y A deben ser IDENTICAS fila por fila.
     - Universo: C# junta las llaves de TODAS las filas SLOT (ORIGINAL) o de A + U1
       (diccionario Ordinal; descarta NULL y ""). Los dos conjuntos deben ser iguales.
       C1 / C1&C2 salen de esas llaves con las mismas funciones C# (C1DeTsql /
       C1C2De) en los dos caminos: si el universo es igual, los niveles tambien.
     - U1 por SLOT: (Slot, llave) fuera de la ventana, ORIGINAL contra U1.
   Comparacion EXACTA: bytes (VARBINARY) + DATALENGTH. Ni '=' en BIN2 (ignora
   espacios al final) ni VARBINARY solo (ignora 0x00 al final) son exactos; los
   dos juntos si, como el Ordinal de C#. La agrupacion de cada consulta es la de
   la base, porque se corre su texto tal cual (INSERT ... EXEC).

   Solo SELECT sobre vistas y #tablas de sesion (se borran al principio y al
   final). Permisos: db_datareader + EXECUTE en dbo.fn_NormalizaCategoria (U1 la
   llama directo). Costo: ~ una carga SLOT completa (ORIGINAL) + A + U1 + dos
   recorridos de dbo.vw_Tickets sin funcion escalar (control de estabilidad).
   El texto usa NCHAR(243) para la o acentuada: el archivo queda en ASCII.
   ===================================================================================== */
SET NOCOUNT ON;

IF OBJECT_ID(N'tempdb..#orig') IS NOT NULL DROP TABLE #orig;
IF OBJECT_ID(N'tempdb..#a') IS NOT NULL DROP TABLE #a;
IF OBJECT_ID(N'tempdb..#u1') IS NOT NULL DROP TABLE #u1;
IF OBJECT_ID(N'tempdb..#estab') IS NOT NULL DROP TABLE #estab;
IF OBJECT_ID(N'tempdb..#chk') IS NOT NULL DROP TABLE #chk;

DECLARE @slotMax INT = 9;   -- ExperienciaQueries.SLOT_MAX

DECLARE @cols NVARCHAR(MAX) =
      N'SELECT Periodo = Slot, Llave = [Categoria V2], Inc = SUM(ISNULL([Incidencia], 0))'
    + N', SorInc = SUM(ISNULL([SorIA Incidentes], 0))'
    + N', Pet = SUM(ISNULL([Petici' + NCHAR(243) + N'n de Servicio], 0))'
    + N', SorPet = SUM(ISNULL([SorIA Peticiones], 0))'
    + N', Total = SUM([Total general])'
    + N' FROM dbo.vw_TBSlotCAT';
DECLARE @sqlOriginal NVARCHAR(MAX) = @cols + N' GROUP BY Slot, [Categoria V2]';
DECLARE @sqlA NVARCHAR(MAX) = @cols + N' WHERE Slot >= 0 AND Slot <= @slotMax GROUP BY Slot, [Categoria V2]';
DECLARE @sqlU1 NVARCHAR(MAX) =
      N'SELECT DISTINCT r.Slot, Llave = dbo.fn_NormalizaCategoria(r.Categoria) '
    + N'FROM (SELECT DISTINCT t.Slot, Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE DATABASE_DEFAULT '
    + N'      FROM dbo.vw_Tickets AS t '
    + N'      WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL '
    + N'        AND NOT (t.Slot >= 0 AND t.Slot <= @slotMax)) AS r';

/* K + L = llave exacta (L = -1 para NULL, 0 para ""). */
CREATE TABLE #orig (Slot INT NULL, Llave NVARCHAR(4000) COLLATE Latin1_General_BIN2 NULL,
                    Inc BIGINT NULL, SorInc BIGINT NULL, Pet BIGINT NULL, SorPet BIGINT NULL, Total BIGINT NULL,
                    K AS ISNULL(CAST(Llave AS VARBINARY(8000)), 0x), L AS ISNULL(DATALENGTH(Llave), -1));
CREATE TABLE #a    (Slot INT NULL, Llave NVARCHAR(4000) COLLATE Latin1_General_BIN2 NULL,
                    Inc BIGINT NULL, SorInc BIGINT NULL, Pet BIGINT NULL, SorPet BIGINT NULL, Total BIGINT NULL,
                    K AS ISNULL(CAST(Llave AS VARBINARY(8000)), 0x), L AS ISNULL(DATALENGTH(Llave), -1));
CREATE TABLE #u1   (Slot INT NULL, Llave NVARCHAR(4000) COLLATE Latin1_General_BIN2 NULL,
                    K AS ISNULL(CAST(Llave AS VARBINARY(8000)), 0x), L AS ISNULL(DATALENGTH(Llave), -1));
CREATE TABLE #estab (Momento VARCHAR(10), Tickets BIGINT, MaxFecha DATETIME2, HuellaSlots INT, Utc DATETIME2);
CREATE TABLE #chk (Orden INT, Chequeo VARCHAR(100), Resultado VARCHAR(10), Filas BIGINT, Nota VARCHAR(300));

/* Estabilidad: si entra una carga o cambia el dia (y con el los SLOT) entre las
   lecturas, la comparacion no vale y hay que repetir. */
INSERT #estab
SELECT 'antes', SUM(s.n), MAX(s.mx), CHECKSUM_AGG(BINARY_CHECKSUM(s.Slot, s.n)), SYSUTCDATETIME()
FROM (SELECT Slot = CONVERT(INT, t.Slot), n = COUNT_BIG(*), mx = MAX(t.FechaRegistro)
      FROM dbo.vw_Tickets AS t GROUP BY CONVERT(INT, t.Slot)) AS s;

INSERT #orig (Slot, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC (@sqlOriginal);
INSERT #a    (Slot, Llave, Inc, SorInc, Pet, SorPet, Total) EXEC sp_executesql @sqlA, N'@slotMax int', @slotMax = @slotMax;
INSERT #u1   (Slot, Llave) EXEC sp_executesql @sqlU1, N'@slotMax int', @slotMax = @slotMax;

INSERT #estab
SELECT 'despues', SUM(s.n), MAX(s.mx), CHECKSUM_AGG(BINARY_CHECKSUM(s.Slot, s.n)), SYSUTCDATETIME()
FROM (SELECT Slot = CONVERT(INT, t.Slot), n = COUNT_BIG(*), mx = MAX(t.FechaRegistro)
      FROM dbo.vw_Tickets AS t GROUP BY CONVERT(INT, t.Slot)) AS s;

/* ---------------------------------------------------------------- chequeos */
DECLARE @n BIGINT;

SELECT @n = COUNT(*) FROM (SELECT o.Slot FROM #orig AS o GROUP BY o.Slot, o.K, o.L HAVING COUNT(*) > 1) AS d;
INSERT #chk VALUES (1, 'ORIGINAL sin filas duplicadas (Slot, llave exacta)', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, NULL);
SELECT @n = COUNT(*) FROM (SELECT a.Slot FROM #a AS a GROUP BY a.Slot, a.K, a.L HAVING COUNT(*) > 1) AS d;
INSERT #chk VALUES (2, 'A sin filas duplicadas (Slot, llave exacta)', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, NULL);
SELECT @n = COUNT(*) FROM (SELECT u.Slot FROM #u1 AS u GROUP BY u.Slot, u.K, u.L HAVING COUNT(*) > 1) AS d;
INSERT #chk VALUES (3, 'U1 sin filas duplicadas (Slot, llave exacta)', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, NULL);

SELECT @n = COUNT(*) FROM #a AS a WHERE NOT (a.Slot >= 0 AND a.Slot <= @slotMax) OR a.Slot IS NULL;
INSERT #chk VALUES (4, 'A solo trae SLOT 0..9', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, NULL);
SELECT @n = COUNT(*) FROM #u1 AS u WHERE (u.Slot >= 0 AND u.Slot <= @slotMax) OR u.Slot IS NULL;
INSERT #chk VALUES (5, 'U1 solo trae SLOT fuera de 0..9', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, NULL);

SELECT @n = COUNT(*) FROM #orig AS o
WHERE o.Slot >= 0 AND o.Slot <= @slotMax
  AND NOT EXISTS (SELECT 1 FROM #a AS a WHERE a.Slot = o.Slot AND a.K = o.K AND a.L = o.L);
INSERT #chk VALUES (6, 'Ventana: filas de ORIGINAL que faltan en A', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D1');
SELECT @n = COUNT(*) FROM #a AS a
WHERE NOT EXISTS (SELECT 1 FROM #orig AS o WHERE o.Slot = a.Slot AND o.K = a.K AND o.L = a.L);
INSERT #chk VALUES (7, 'Ventana: filas de A que no estan en ORIGINAL', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D2');
SELECT @n = COUNT(*) FROM #orig AS o JOIN #a AS a ON a.Slot = o.Slot AND a.K = o.K AND a.L = o.L
WHERE o.Slot >= 0 AND o.Slot <= @slotMax
  AND NOT (ISNULL(a.Inc, -1) = ISNULL(o.Inc, -1) AND ISNULL(a.SorInc, -1) = ISNULL(o.SorInc, -1)
       AND ISNULL(a.Pet, -1) = ISNULL(o.Pet, -1) AND ISNULL(a.SorPet, -1) = ISNULL(o.SorPet, -1)
       AND ISNULL(a.Total, -1) = ISNULL(o.Total, -1));
INSERT #chk VALUES (8, 'Ventana: misma fila con conteos distintos (Inc/SorInc/Pet/SorPet/Total)', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D3');
SELECT @n = COUNT(*) FROM (
    SELECT Slot = ISNULL(x.Slot, y.Slot) FROM
      (SELECT o.Slot, F = COUNT(*), T = SUM(o.Total) FROM #orig AS o WHERE o.Slot >= 0 AND o.Slot <= @slotMax GROUP BY o.Slot) AS x
      FULL JOIN (SELECT a.Slot, F = COUNT(*), T = SUM(a.Total) FROM #a AS a GROUP BY a.Slot) AS y ON y.Slot = x.Slot
    WHERE x.Slot IS NULL OR y.Slot IS NULL OR x.F <> y.F OR ISNULL(x.T, -1) <> ISNULL(y.T, -1)) AS d;
INSERT #chk VALUES (9, 'Ventana: filas y Total por SLOT iguales', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D4');

SELECT @n = COUNT(*) FROM #orig AS o
WHERE NOT (o.Slot >= 0 AND o.Slot <= @slotMax) AND o.Llave IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM #u1 AS u WHERE u.Slot = o.Slot AND u.K = o.K AND u.L = o.L);
INSERT #chk VALUES (10, 'Fuera: (Slot, llave) de ORIGINAL que faltan en U1', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D5');
SELECT @n = COUNT(*) FROM #u1 AS u
WHERE u.Llave IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM #orig AS o WHERE o.Slot = u.Slot AND o.K = u.K AND o.L = u.L);
INSERT #chk VALUES (11, 'Fuera: (Slot, llave) de U1 que no estan en ORIGINAL', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D6');

/* Universo como C#: llaves no NULL y no vacias (L > 0; "" tiene L = 0, " " no). */
SELECT @n = COUNT(*) FROM (
    SELECT o.K, o.L FROM #orig AS o WHERE o.L > 0
    EXCEPT
    SELECT x.K, x.L FROM (SELECT a.K, a.L FROM #a AS a WHERE a.L > 0 UNION SELECT u.K, u.L FROM #u1 AS u WHERE u.L > 0) AS x) AS d;
INSERT #chk VALUES (12, 'Universo: llaves de ORIGINAL que faltan en A + U1', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D7');
SELECT @n = COUNT(*) FROM (
    SELECT x.K, x.L FROM (SELECT a.K, a.L FROM #a AS a WHERE a.L > 0 UNION SELECT u.K, u.L FROM #u1 AS u WHERE u.L > 0) AS x
    EXCEPT
    SELECT o.K, o.L FROM #orig AS o WHERE o.L > 0) AS d;
INSERT #chk VALUES (13, 'Universo: llaves de A + U1 que no estan en ORIGINAL', CASE WHEN @n = 0 THEN 'PASS' ELSE 'FAIL' END, @n, 'detalle en D8');

INSERT #chk
SELECT 14, 'Datos estables entre lecturas (tickets, fecha maxima, SLOT por ticket)',
       CASE WHEN a.Tickets = d.Tickets AND a.MaxFecha = d.MaxFecha AND a.HuellaSlots = d.HuellaSlots THEN 'PASS' ELSE 'REPETIR' END,
       d.Tickets - a.Tickets, 'si dice REPETIR, una carga o el cambio de dia movio los datos: correr de nuevo'
FROM #estab AS a CROSS JOIN #estab AS d WHERE a.Momento = 'antes' AND d.Momento = 'despues';

/* ---------------------------------------------------------------- salida */
SELECT Seccion = 'R0', Veredicto =
         CASE WHEN EXISTS (SELECT 1 FROM #chk WHERE Resultado = 'FAIL') THEN 'FAIL'
              WHEN EXISTS (SELECT 1 FROM #chk WHERE Resultado = 'REPETIR') THEN 'REPETIR'
              ELSE 'PASS' END,
       Chequeos = (SELECT COUNT(*) FROM #chk),
       Fallidos = (SELECT COUNT(*) FROM #chk WHERE Resultado <> 'PASS'),
       Servidor = @@SERVERNAME, Base = DB_NAME(),
       Version = CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(30)),
       IntercalacionBase = CAST(DATABASEPROPERTYEX(DB_NAME(), 'Collation') AS NVARCHAR(128)),
       InicioUtc = (SELECT Utc FROM #estab WHERE Momento = 'antes'),
       FinUtc = (SELECT Utc FROM #estab WHERE Momento = 'despues');

SELECT Seccion = 'R1', c.Orden, c.Chequeo, c.Resultado, c.Filas, c.Nota FROM #chk AS c ORDER BY c.Orden;

/* Tamanos e informacion. FilasFueraVentanaConVolumen: el volumen de SLOT >= 10
   (o negativos) que ORIGINAL entrega y A + U1 no. C# lo guarda en vol_slot /
   vol_tipo.slot con llaves "10".."23"; experiencia.js solo lee 0..9. Es una
   diferencia del JSON POR DISENO de A, no de categorias. */
SELECT Seccion = 'R2',
       FilasOriginal = (SELECT COUNT(*) FROM #orig),
       FilasOriginalVentana = (SELECT COUNT(*) FROM #orig WHERE Slot >= 0 AND Slot <= @slotMax),
       FilasA = (SELECT COUNT(*) FROM #a),
       FilasU1 = (SELECT COUNT(*) FROM #u1),
       FilasFueraVentanaConVolumen = (SELECT COUNT(*) FROM #orig WHERE NOT (Slot >= 0 AND Slot <= @slotMax)),
       TicketsFueraVentana = (SELECT SUM(Total) FROM #orig WHERE NOT (Slot >= 0 AND Slot <= @slotMax)),
       LlavesUniversoOriginal = (SELECT COUNT(*) FROM (SELECT DISTINCT K, L FROM #orig WHERE L > 0) AS d),
       LlavesUniversoAU1 = (SELECT COUNT(*) FROM (SELECT K, L FROM #a WHERE L > 0 UNION SELECT K, L FROM #u1 WHERE L > 0) AS d),
       LlavesSoloFueraVentana = (SELECT COUNT(*) FROM (SELECT K, L FROM #u1 WHERE L > 0 EXCEPT SELECT K, L FROM #a WHERE L > 0) AS d),
       FilasLlaveNullOriginal = (SELECT COUNT(*) FROM #orig WHERE Llave IS NULL),
       FilasLlaveNullU1 = (SELECT COUNT(*) FROM #u1 WHERE Llave IS NULL);

SELECT Seccion = 'R3', e.Momento, e.Tickets, e.MaxFecha, e.HuellaSlots, e.Utc FROM #estab AS e ORDER BY e.Utc;

/* Detalle (maximo 200 filas por seccion; vacio si el chequeo paso).
   LlaveHex permite ver espacios o caracteres invisibles. */
SELECT TOP (200) Seccion = 'D1', o.Slot, o.Llave, o.L, LlaveHex = CONVERT(VARCHAR(200), o.K, 1), o.Total
FROM #orig AS o
WHERE o.Slot >= 0 AND o.Slot <= @slotMax
  AND NOT EXISTS (SELECT 1 FROM #a AS a WHERE a.Slot = o.Slot AND a.K = o.K AND a.L = o.L)
ORDER BY o.Slot, o.K;
SELECT TOP (200) Seccion = 'D2', a.Slot, a.Llave, a.L, LlaveHex = CONVERT(VARCHAR(200), a.K, 1), a.Total
FROM #a AS a
WHERE NOT EXISTS (SELECT 1 FROM #orig AS o WHERE o.Slot = a.Slot AND o.K = a.K AND o.L = a.L)
ORDER BY a.Slot, a.K;
SELECT TOP (200) Seccion = 'D3', o.Slot, o.Llave,
       OrigInc = o.Inc, AInc = a.Inc, OrigSorInc = o.SorInc, ASorInc = a.SorInc, OrigPet = o.Pet, APet = a.Pet,
       OrigSorPet = o.SorPet, ASorPet = a.SorPet, OrigTotal = o.Total, ATotal = a.Total
FROM #orig AS o JOIN #a AS a ON a.Slot = o.Slot AND a.K = o.K AND a.L = o.L
WHERE o.Slot >= 0 AND o.Slot <= @slotMax
  AND NOT (ISNULL(a.Inc, -1) = ISNULL(o.Inc, -1) AND ISNULL(a.SorInc, -1) = ISNULL(o.SorInc, -1)
       AND ISNULL(a.Pet, -1) = ISNULL(o.Pet, -1) AND ISNULL(a.SorPet, -1) = ISNULL(o.SorPet, -1)
       AND ISNULL(a.Total, -1) = ISNULL(o.Total, -1))
ORDER BY o.Slot, o.K;
SELECT Seccion = 'D4', Slot = ISNULL(x.Slot, y.Slot), FilasOriginal = x.F, FilasA = y.F, TotalOriginal = x.T, TotalA = y.T
FROM (SELECT o.Slot, F = COUNT(*), T = SUM(o.Total) FROM #orig AS o WHERE o.Slot >= 0 AND o.Slot <= @slotMax GROUP BY o.Slot) AS x
FULL JOIN (SELECT a.Slot, F = COUNT(*), T = SUM(a.Total) FROM #a AS a GROUP BY a.Slot) AS y ON y.Slot = x.Slot
ORDER BY ISNULL(x.Slot, y.Slot);
SELECT TOP (200) Seccion = 'D5', o.Slot, o.Llave, o.L, LlaveHex = CONVERT(VARCHAR(200), o.K, 1),
       MismaLlaveSinMayusculasEnU1 = (SELECT TOP (1) u.Llave FROM #u1 AS u
                                      WHERE u.Slot = o.Slot AND u.Llave COLLATE DATABASE_DEFAULT = o.Llave COLLATE DATABASE_DEFAULT)
FROM #orig AS o
WHERE NOT (o.Slot >= 0 AND o.Slot <= @slotMax) AND o.Llave IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM #u1 AS u WHERE u.Slot = o.Slot AND u.K = o.K AND u.L = o.L)
ORDER BY o.Slot, o.K;
SELECT TOP (200) Seccion = 'D6', u.Slot, u.Llave, u.L, LlaveHex = CONVERT(VARCHAR(200), u.K, 1)
FROM #u1 AS u
WHERE u.Llave IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM #orig AS o WHERE o.Slot = u.Slot AND o.K = u.K AND o.L = u.L)
ORDER BY u.Slot, u.K;
SELECT TOP (200) Seccion = 'D7', d.Llave, d.L
FROM (SELECT o.K, o.L, Llave = MIN(o.Llave) FROM #orig AS o WHERE o.L > 0 GROUP BY o.K, o.L) AS d
WHERE NOT EXISTS (SELECT 1 FROM #a AS a WHERE a.K = d.K AND a.L = d.L)
  AND NOT EXISTS (SELECT 1 FROM #u1 AS u WHERE u.K = d.K AND u.L = d.L)
ORDER BY d.K;
SELECT TOP (200) Seccion = 'D8', d.Llave, d.L
FROM (SELECT x.K, x.L, Llave = MIN(x.Llave)
      FROM (SELECT a.K, a.L, a.Llave FROM #a AS a WHERE a.L > 0 UNION ALL SELECT u.K, u.L, u.Llave FROM #u1 AS u WHERE u.L > 0) AS x
      GROUP BY x.K, x.L) AS d
WHERE NOT EXISTS (SELECT 1 FROM #orig AS o WHERE o.K = d.K AND o.L = d.L)
ORDER BY d.K;

DROP TABLE #orig; DROP TABLE #a; DROP TABLE #u1; DROP TABLE #estab; DROP TABLE #chk;
