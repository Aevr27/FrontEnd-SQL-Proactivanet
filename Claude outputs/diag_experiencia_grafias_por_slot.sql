/* =====================================================================================
   diag_experiencia_grafias_por_slot.sql  -  SOLO LECTURA.  (2026-11-30)
   Servidor: AZVMBDCENTRALQA   Base: Tickets_Proactivanet
   Validacion: DiagGrafiasPorSlotSqlLocalDbSmoke.cs, en una base DESECHABLE de LocalDB.
   NO se ha corrido en QA.

   Solo SELECT sobre catalogos del sistema, OBJECT_DEFINITION, dbo.vw_Tickets,
   dbo.vw_TBSlotCAT (solo T7), dbo.vw_ProblemCategoria y dbo.Problem, mas tablas
   TEMPORALES de sesion (#...) que se borran al principio y al final. Ningun
   INSERT/UPDATE/DELETE/MERGE sobre tablas de la base (los unicos INSERT son a
   #tablas), ningun DDL sobre objetos de la base, ningun EXEC, ninguna transaccion.
   Corre con un usuario que solo tenga db_datareader + EXECUTE sobre las tres
   funciones + VIEW DEFINITION.

   PARA QUE
   Experiencia (OPTIMIZACION_VOLUMEN_PROPUESTA.md, propuesta A + U1). Busca
   categorias cuya grafia normalizada difiere SOLO en lo que la intercalacion de
   la base no distingue (mayusculas; acentos si la base es _AI) DENTRO DEL MISMO
   SLOT. C# lee vw_TBSlotCAT con GROUP BY Slot, [Categoria V2] (y U1 con DISTINCT
   Slot, llave), asi que recibe UNA grafia cualquiera por (Slot, categoria) y la
   que gana depende del plan: hoy, con A (slots 0..9) y con U1 (fuera de 0..9).
   Como C# compara exacto (Ordinal), una grafia distinta es una fila C1/C2/ruta
   distinta. Grafias iguales en SLOT DISTINTOS no son problema: cada SLOT tiene
   la suya y salen las dos.

   QUE GRAFIA EXISTE SIEMPRE (como la arma C#, ArmarCategorias*ConUniverso)
   Una ruta existe si C# la recibe de alguna puerta:
     - un SLOT (cualquiera: 0..9 por vw_TBSlotCAT, el resto por U1) o un MES del
       anio (vw_TBMesCAT, WHERE Anio = @anio) donde es la UNICA grafia de su grupo;
     - una iniciativa (vw_ProblemCategoria JOIN Problem, VigenteEnOrigen = 1,
       Codigo no vacio: lo que lee LeerIniciativas y acepta EsRegistroDeIniciativa).
   Un C1 / C1&C2 existe siempre si lo da una iniciativa, o si TODAS las grafias de
   algun grupo (Slot o Mes, categoria) dan ese mismo C1 / C1&C2: el grupo siempre
   entrega una de ellas.

   COSTO
   Un recorrido de dbo.vw_Tickets agrupado por (Slot, Anio, Mes, Categoria cruda),
   SIN la funcion escalar por ticket. fn_NormalizaCategoria corre una vez por valor
   crudo distinto; fn_CategoriaC1 / fn_CategoriaC1C2 una vez por grafia. T7 lee
   dbo.vw_TBSlotCAT en el rango de los SLOT con grupos mixtos (ahi SI se normaliza
   ticket por ticket, como la pagina); se apaga con VerificarVista = 0 en #p.
   Correr fuera de horario pico.

   T0a  version, compatibilidad, intercalaciones (base, servidor, tempdb), parametros
   T0a2 expansion de UDF de la base (NULL = la version no la tiene)
   T0b  tipo e intercalacion de las columnas que se leen; IgualABase
   T0c  las tres funciones: EsInlineable (NULL si la version no tiene la columna)
   T0d  texto de las vistas y los supuestos de este script, SI/NO
   T1   resumen por ventana (ventana 0..SlotMax / fuera / mes): grupos con varias grafias
   T2   detalle FUERA de la ventana (lo que toca U1), una fila por grafia
   T3   detalle DENTRO de la ventana (lo que toca A), una fila por grafia
   T4   grafias en riesgo y si su C1 / C1&C2 existiria de todos modos
   T5a  grafia en riesgo: si sale, seria hoja del Historico?  (nunca/siempre/depende)
   T5b  rutas que siempre existen y cuyo es_hoja depende SOLO de rutas en riesgo
   T6   resumen del impacto maximo posible
   T7   comprobacion contra dbo.vw_TBSlotCAT: la vista agrupa con la misma
        intercalacion que este script (una fila por categoria y SLOT, y es una de
        las grafias candidatas). Veredicto OK / REVISAR.
   T7b  que grafia eligio la vista HOY en cada grupo mixto (informativo)
   ===================================================================================== */
SET NOCOUNT ON;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;

-- Re-ejecutable en la misma sesion aunque una corrida anterior se haya cortado.
IF OBJECT_ID(N'tempdb..#p') IS NOT NULL DROP TABLE #p;
IF OBJECT_ID(N'tempdb..#crudo') IS NOT NULL DROP TABLE #crudo;
IF OBJECT_ID(N'tempdb..#norm') IS NOT NULL DROP TABLE #norm;
IF OBJECT_ID(N'tempdb..#lvl') IS NOT NULL DROP TABLE #lvl;
IF OBJECT_ID(N'tempdb..#g') IS NOT NULL DROP TABLE #g;
IF OBJECT_ID(N'tempdb..#gx') IS NOT NULL DROP TABLE #gx;
IF OBJECT_ID(N'tempdb..#ini') IS NOT NULL DROP TABLE #ini;
IF OBJECT_ID(N'tempdb..#segura') IS NOT NULL DROP TABLE #segura;
IF OBJECT_ID(N'tempdb..#segNivel') IS NOT NULL DROP TABLE #segNivel;
IF OBJECT_ID(N'tempdb..#riesgo') IS NOT NULL DROP TABLE #riesgo;
IF OBJECT_ID(N'tempdb..#n') IS NOT NULL DROP TABLE #n;
IF OBJECT_ID(N'tempdb..#posible') IS NOT NULL DROP TABLE #posible;
IF OBJECT_ID(N'tempdb..#pref') IS NOT NULL DROP TABLE #pref;
IF OBJECT_ID(N'tempdb..#padreFijo') IS NOT NULL DROP TABLE #padreFijo;
IF OBJECT_ID(N'tempdb..#t5a') IS NOT NULL DROP TABLE #t5a;
IF OBJECT_ID(N'tempdb..#t5b') IS NOT NULL DROP TABLE #t5b;
IF OBJECT_ID(N'tempdb..#slotsVerif') IS NOT NULL DROP TABLE #slotsVerif;
IF OBJECT_ID(N'tempdb..#vista') IS NOT NULL DROP TABLE #vista;
IF OBJECT_ID(N'tempdb..#t7b') IS NOT NULL DROP TABLE #t7b;

/* Parametros. SlotMax = ExperienciaQueries.SLOT_MAX (SLOTS - 1 = 9).
   Anio = el que lee la vista por mes; el tablero pide el anio de "hoy" en
   Mexico (UTC-6, sin horario de verano desde 2022). Cambiarlo aqui si se
   diagnostica otro anio. */
SELECT SlotMax = CONVERT(INT, 9),
       Anio = YEAR(DATEADD(HOUR, -6, SYSUTCDATETIME())),
       VerificarVista = CONVERT(BIT, 1)
INTO #p;
GO

/* Cada consulta T0 va en su propio lote: si una falla en una version vieja,
   las demas salen igual. */

/* T0a) Servidor, compatibilidad, intercalaciones y parametros. */
SELECT Seccion = 'T0a',
       Version = CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(30)),
       Edicion = CAST(SERVERPROPERTY('Edition') AS NVARCHAR(128)),
       Compatibilidad = (SELECT d.compatibility_level FROM sys.databases AS d WHERE d.database_id = DB_ID()),
       IntercalacionBase = CAST(DATABASEPROPERTYEX(DB_NAME(), 'Collation') AS NVARCHAR(128)),
       IntercalacionServidor = CAST(SERVERPROPERTY('Collation') AS NVARCHAR(128)),
       IntercalacionTempdb = CAST(DATABASEPROPERTYEX(N'tempdb', 'Collation') AS NVARCHAR(128)),
       p.SlotMax, p.Anio, p.VerificarVista
FROM #p AS p;
GO

/* T0a2) Expansion de UDF escalares de la base (2019+). Sin fila = la version no
   la tiene. EsInlineable = 1 (T0c) solo se expande con esto en 1 Y
   compatibilidad >= 150. No cambia lo que devuelve este script; si cambia el
   plan de la vista (y por eso T7 lee la vista real). */
SELECT Seccion = 'T0a2',
       ExpansionUdfBase = (SELECT CONVERT(INT, c.value) FROM sys.database_scoped_configurations AS c
                           WHERE c.name = N'TSQL_SCALAR_UDF_INLINING');
GO

/* T0b) Tipo e intercalacion de las columnas que se leen. [Categoria V2] de
   vw_TBSlotCAT es la columna por la que agrupa C#: si su intercalacion NO es la
   de la base, este diagnostico no aplica tal cual (IgualABase = NO). */
SELECT Seccion = 'T0b', Objeto = OBJECT_SCHEMA_NAME(c.object_id) + N'.' + OBJECT_NAME(c.object_id),
       Columna = c.name, Tipo = TYPE_NAME(c.user_type_id), c.max_length, c.collation_name,
       IgualABase = CASE WHEN c.collation_name IS NULL THEN NULL
                         WHEN c.collation_name = CAST(DATABASEPROPERTYEX(DB_NAME(), 'Collation') AS NVARCHAR(128)) THEN 'SI'
                         ELSE 'NO' END
FROM sys.columns AS c
WHERE c.object_id IN (OBJECT_ID(N'dbo.Tickets'), OBJECT_ID(N'dbo.vw_Tickets'), OBJECT_ID(N'dbo.vw_TicketsSlotsBase'),
                      OBJECT_ID(N'dbo.vw_TBSlotCAT'), OBJECT_ID(N'dbo.vw_TicketsMesBase'), OBJECT_ID(N'dbo.vw_TBMesCAT'),
                      OBJECT_ID(N'dbo.vw_ProblemCategoria'))
  AND c.name IN (N'Categoria', N'CategoriaV2', N'Categoria V2', N'C1', N'C1C2', N'Slot', N'FechaRegistro',
                 N'Anio', N'Mes', N'Codigo', N'VigenteEnOrigen')
ORDER BY Objeto, Columna;
GO

/* T0c) Las tres funciones. sys.sql_modules.is_inlineable existe desde 2019:
   nombrarla directo en 2016/2017 es un error de compilacion de TODO el lote.
   Dentro del APPLY, "is_inlineable" sin prefijo se resuelve primero contra m2
   (sys.sql_modules) y, si esa columna no existe, contra f (el NULL de afuera). */
SELECT Seccion = 'T0c', Funcion = OBJECT_NAME(m.object_id),
       InlineableDisponible = CASE WHEN EXISTS (SELECT 1 FROM sys.all_columns AS ac
                                                WHERE ac.object_id = OBJECT_ID(N'sys.sql_modules')
                                                  AND ac.name = N'is_inlineable') THEN 1 ELSE 0 END,
       EsInlineable = i.v,
       Definicion = m.definition
FROM (SELECT is_inlineable = CONVERT(BIT, NULL)) AS f
CROSS JOIN sys.sql_modules AS m
OUTER APPLY (SELECT v = is_inlineable FROM sys.sql_modules AS m2 WHERE m2.object_id = m.object_id) AS i
WHERE m.object_id IN (OBJECT_ID(N'dbo.fn_NormalizaCategoria'), OBJECT_ID(N'dbo.fn_CategoriaC1'), OBJECT_ID(N'dbo.fn_CategoriaC1C2'))
ORDER BY Funcion;
GO

/* T0d) Supuestos de este script sobre el texto de las vistas (sin espacios ni
   saltos de linea). Un NO invalida la parte del diagnostico que dice Chequeo.
   La de vw_TicketsMesBase es la REPLICA del repo (09_slots_por_mes.sql no esta
   versionado): si dice NO, SolaEnUnMes (T2/T3) no esta verificado. */
SELECT Seccion = 'T0d', v.Vista,
       Existe = CASE WHEN OBJECT_ID(v.Vista) IS NULL THEN 0 ELSE 1 END,
       v.Chequeo,
       Resultado = CASE WHEN OBJECT_ID(v.Vista) IS NULL THEN 'NO'
                        WHEN v.Patron IS NULL THEN CASE WHEN COL_LENGTH(v.Vista, N'Categoria') IS NOT NULL THEN 'SI' ELSE 'NO' END
                        WHEN s.D LIKE v.Patron AND (v.Prohibido IS NULL OR s.D NOT LIKE v.Prohibido) THEN 'SI'
                        ELSE 'NO' END,
       Definicion = d.D
FROM (VALUES
        (N'dbo.vw_Tickets',          N'expone Categoria cruda (la que lee U1)', NULL, NULL),
        (N'dbo.vw_TicketsSlotsBase', N'WHERE FechaRegistro y Slot no nulos (el de U1 y #crudo)',
             N'%WHEREt.FechaRegistroISNOTNULLANDt.SlotISNOTNULL%', NULL),
        (N'dbo.vw_TicketsSlotsBase', N'CategoriaV2 = fn_NormalizaCategoria(Categoria), sin COLLATE',
             N'%CategoriaV2=dbo.fn_NormalizaCategoria(t.Categoria)%', N'%COLLATE%'),
        (N'dbo.vw_TBSlotCAT',        N'GROUP BY Slot, CategoriaV2 sin COLLATE',
             N'%GROUPBYb.Slot,b.CategoriaV2,%', N'%COLLATE%'),
        (N'dbo.vw_TicketsMesBase',   N'Anio/Mes de FechaRegistro, WHERE FechaRegistro no nula (replica)',
             N'%Anio=YEAR(t.FechaRegistro),Mes=MONTH(t.FechaRegistro)%WHEREt.FechaRegistroISNOTNULL%', NULL),
        (N'dbo.vw_TBMesCAT',         N'GROUP BY Anio, Mes, CategoriaV2 sin COLLATE',
             N'%GROUPBYb.Anio,b.Mes,b.CategoriaV2,%', N'%COLLATE%')
     ) AS v(Vista, Chequeo, Patron, Prohibido)
OUTER APPLY (SELECT D = OBJECT_DEFINITION(OBJECT_ID(v.Vista))) AS d
OUTER APPLY (SELECT D = REPLACE(REPLACE(REPLACE(REPLACE(d.D, N' ', N''), NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N'')) AS s
ORDER BY v.Vista, v.Chequeo;
GO

/* ---------------------------------------------------------------------------------
   Datos. Todo lo que compara grafias va en Latin1_General_BIN2 (exacto, como el
   Ordinal de C#) y lo que reproduce a la vista va en COLLATE DATABASE_DEFAULT:
   [Categoria V2] es el resultado de fn_NormalizaCategoria, que tiene la
   intercalacion de la base, y es lo que agrupa vw_TBSlotCAT (T0b y T7 lo
   comprueban). Dentro de un lote ejecutado en esta base, DATABASE_DEFAULT es la
   de esta base aunque tempdb tenga otra.
   --------------------------------------------------------------------------------- */
DECLARE @anio INT = (SELECT p.Anio FROM #p AS p);

/* Un recorrido: SLOT de todo el historial (mismo WHERE que vw_TicketsSlotsBase) y
   Anio/Mes para la vista por mes (replica: FechaRegistro no nula). El crudo va
   recortado a NVARCHAR(500), como lo recibe el parametro de la funcion. */
SELECT Slot = CONVERT(INT, t.Slot),
       Anio = YEAR(t.FechaRegistro),
       Mes = MONTH(t.FechaRegistro),
       Crudo = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2,
       Tickets = COUNT_BIG(*)
INTO #crudo
FROM dbo.vw_Tickets AS t
WHERE t.FechaRegistro IS NOT NULL
  AND (t.Slot IS NOT NULL OR YEAR(t.FechaRegistro) = @anio)
GROUP BY CONVERT(INT, t.Slot), YEAR(t.FechaRegistro), MONTH(t.FechaRegistro),
         CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2;

/* La funcion real, una vez por valor crudo distinto. BIN2 junta crudos que solo
   difieren en espacios al final, que la funcion recorta de todos modos. */
SELECT d.Crudo, Grafia = dbo.fn_NormalizaCategoria(d.Crudo) COLLATE Latin1_General_BIN2
INTO #norm
FROM (SELECT DISTINCT c.Crudo FROM #crudo AS c) AS d;

SELECT d.Grafia,
       C1 = dbo.fn_CategoriaC1(d.Grafia) COLLATE Latin1_General_BIN2,
       C1C2 = dbo.fn_CategoriaC1C2(d.Grafia) COLLATE Latin1_General_BIN2
INTO #lvl
FROM (SELECT DISTINCT n.Grafia FROM #norm AS n WHERE n.Grafia <> N'') AS d;

/* (Fuente, Periodo, grafia exacta, tickets). La llave vacia no es categoria
   (Acumular y AsegurarFila la descartan). */
SELECT Fuente = 'SLOT', Periodo = c.Slot,
       Ventana = CASE WHEN c.Slot BETWEEN 0 AND p.SlotMax THEN 'ventana' ELSE 'fuera' END,
       n.Grafia, Tickets = SUM(c.Tickets)
INTO #g
FROM #crudo AS c
JOIN #norm AS n ON n.Crudo = c.Crudo
CROSS JOIN #p AS p
WHERE c.Slot IS NOT NULL AND n.Grafia <> N''
GROUP BY c.Slot, p.SlotMax, n.Grafia
UNION ALL
SELECT 'MES', c.Mes, 'mes', n.Grafia, SUM(c.Tickets)
FROM #crudo AS c
JOIN #norm AS n ON n.Crudo = c.Crudo
CROSS JOIN #p AS p
WHERE c.Anio = p.Anio AND n.Grafia <> N''
GROUP BY c.Mes, n.Grafia;

/* Grupo = (Fuente, Periodo, categoria tal como agrupa la vista). */
SELECT g.Fuente, g.Periodo, g.Ventana, g.Grafia, g.Tickets, l.C1, l.C1C2,
       Grupo = DENSE_RANK() OVER (ORDER BY g.Fuente, g.Periodo, g.Grafia COLLATE DATABASE_DEFAULT),
       GrafiasEnGrupo = COUNT(*) OVER (PARTITION BY g.Fuente, g.Periodo, g.Grafia COLLATE DATABASE_DEFAULT)
INTO #gx
FROM #g AS g
JOIN #lvl AS l ON l.Grafia = g.Grafia;

/* Iniciativas como las lee C# (LeerIniciativasMedido + EsRegistroDeIniciativa):
   JOIN a Problem, VigenteEnOrigen = 1, folio no vacio. C1 / C1&C2 de la vista y,
   si vienen vacios, el corte de la ruta (C# usa C1De / C1C2De: igual salvo
   rutas como "//x"). COALESCE y no ISNULL: ISNULL tomaria el largo de v.C1. */
SELECT DISTINCT
       Ruta = dbo.fn_NormalizaCategoria(v.Categoria) COLLATE Latin1_General_BIN2,
       C1 = COALESCE(NULLIF(v.C1 COLLATE Latin1_General_BIN2, N''),
                     dbo.fn_CategoriaC1(v.Categoria) COLLATE Latin1_General_BIN2),
       C1C2 = COALESCE(NULLIF(v.C1C2 COLLATE Latin1_General_BIN2, N''),
                       dbo.fn_CategoriaC1C2(v.Categoria) COLLATE Latin1_General_BIN2)
INTO #ini
FROM dbo.vw_ProblemCategoria AS v
INNER JOIN dbo.Problem AS pr ON pr.Codigo = v.Codigo
WHERE v.VigenteEnOrigen = 1
  AND DATALENGTH(v.Codigo) > 0;

/* Rutas que existen siempre, y por que. */
SELECT u.Grafia, PorSlot = MAX(u.PorSlot), PorMes = MAX(u.PorMes), PorIniciativa = MAX(u.PorIniciativa)
INTO #segura
FROM (SELECT x.Grafia,
             PorSlot = CASE WHEN x.Fuente = 'SLOT' THEN 1 ELSE 0 END,
             PorMes = CASE WHEN x.Fuente = 'MES' THEN 1 ELSE 0 END,
             PorIniciativa = 0
      FROM #gx AS x
      WHERE x.GrafiasEnGrupo = 1
      UNION ALL
      SELECT i.Ruta, 0, 0, 1 FROM #ini AS i WHERE i.Ruta <> N'') AS u
GROUP BY u.Grafia;

/* C1 / C1&C2 que existen siempre: los de una iniciativa, y los de cualquier grupo
   cuyas grafias dan todas el mismo (el grupo entrega una de ellas). */
SELECT u.Nivel, u.Llave
INTO #segNivel
FROM (SELECT Nivel = 'C1', Llave = MIN(x.C1) FROM #gx AS x GROUP BY x.Grupo HAVING MIN(x.C1) = MAX(x.C1)
      UNION
      SELECT 'C2', MIN(x.C1C2) FROM #gx AS x GROUP BY x.Grupo HAVING MIN(x.C1C2) = MAX(x.C1C2)
      UNION
      SELECT 'C1', i.C1 FROM #ini AS i
      UNION
      SELECT 'C2', i.C1C2 FROM #ini AS i) AS u
WHERE u.Llave <> N'';

/* Grafias EN RIESGO: aparecen en SLOT solo dentro de grupos con varias grafias y
   ninguna puerta las asegura. Que existan como fila depende de la grafia que
   elija SQL en cada grupo. */
SELECT x.Grafia,
       EnVentana = MAX(CASE WHEN x.Ventana = 'ventana' THEN 1 ELSE 0 END),
       EnFuera = MAX(CASE WHEN x.Ventana = 'fuera' THEN 1 ELSE 0 END),
       Slots = COUNT(*), Tickets = SUM(x.Tickets),
       C1 = MIN(x.C1), C1C2 = MIN(x.C1C2)
INTO #riesgo
FROM #gx AS x
WHERE x.Fuente = 'SLOT'
  AND NOT EXISTS (SELECT 1 FROM #segura AS s WHERE s.Grafia = x.Grafia)
GROUP BY x.Grafia;

/* es_hoja como ArmarCategoriasV2ConUniverso: R deja de ser hoja si alguna ruta
   tiene a R como prefijo cortado en "/", con R conteniendo "/" (C# parte la ruta
   y une desde 2 segmentos: "A" no es padre de "A/B/C", "/A" si lo es de "/A/B").
   #pref = (Hijo, Padre) para toda ruta que puede existir. */
SELECT TOP (500) n = ROW_NUMBER() OVER (ORDER BY (SELECT NULL))
INTO #n
FROM sys.all_columns;

SELECT DISTINCT u.Ruta
INTO #posible
FROM (SELECT Ruta = x.Grafia FROM #gx AS x
      UNION ALL
      SELECT i.Ruta FROM #ini AS i WHERE i.Ruta <> N'') AS u;

SELECT DISTINCT Hijo = p.Ruta, Padre = LEFT(p.Ruta, n.n - 1)
INTO #pref
FROM #posible AS p
JOIN #n AS n ON n.n > 1 AND n.n <= LEN(p.Ruta)
WHERE SUBSTRING(p.Ruta, n.n, 1) = N'/'
  AND CHARINDEX(N'/', LEFT(p.Ruta, n.n - 1)) > 0;

/* Padres que NUNCA son hoja: tienen una hija que existe siempre, o un grupo cuyas
   grafias son TODAS hijas suyas (alguna sale). */
SELECT u.Padre
INTO #padreFijo
FROM (SELECT pr.Padre FROM #pref AS pr JOIN #segura AS s ON s.Grafia = pr.Hijo
      UNION
      SELECT pr.Padre FROM #pref AS pr JOIN #gx AS x ON x.Grafia = pr.Hijo
      GROUP BY pr.Padre, x.Grupo
      HAVING COUNT(*) = MAX(x.GrafiasEnGrupo)) AS u;

SELECT r.Grafia,
       SeriaHoja = CASE WHEN EXISTS (SELECT 1 FROM #padreFijo AS f WHERE f.Padre = r.Grafia) THEN 'nunca'
                        WHEN EXISTS (SELECT 1 FROM #pref AS pr WHERE pr.Padre = r.Grafia) THEN 'depende'
                        ELSE 'siempre' END
INTO #t5a
FROM #riesgo AS r;

SELECT Padre = pr.Padre, HijaEnRiesgo = pr.Hijo
INTO #t5b
FROM #pref AS pr
JOIN #riesgo AS r ON r.Grafia = pr.Hijo
WHERE EXISTS (SELECT 1 FROM #segura AS s WHERE s.Grafia = pr.Padre)
  AND NOT EXISTS (SELECT 1 FROM #padreFijo AS f WHERE f.Padre = pr.Padre);
GO

/* T1) Resumen por ventana. 'mes' es informativo: A y U1 no cambian la lectura
   por mes, pero un grupo mixto ahi tambien elige una grafia cualquiera. */
;WITH grupos AS (
    SELECT x.Ventana, x.Periodo, x.Grupo,
           Grafias = MAX(x.GrafiasEnGrupo), Tickets = SUM(x.Tickets),
           Clase = MIN(x.Grafia) COLLATE DATABASE_DEFAULT
    FROM #gx AS x
    GROUP BY x.Ventana, x.Periodo, x.Grupo)
SELECT Seccion = 'T1', g.Ventana,
       GruposPeriodoCategoria = COUNT(*),
       GruposConVariasGrafias = SUM(CASE WHEN g.Grafias > 1 THEN 1 ELSE 0 END),
       CategoriasAfectadas = COUNT(DISTINCT CASE WHEN g.Grafias > 1 THEN g.Clase END),
       TicketsEnGruposMixtos = SUM(CASE WHEN g.Grafias > 1 THEN g.Tickets ELSE 0 END),
       PeriodoMin = MIN(g.Periodo), PeriodoMax = MAX(g.Periodo)
FROM grupos AS g
GROUP BY g.Ventana
ORDER BY CASE g.Ventana WHEN 'ventana' THEN 1 WHEN 'fuera' THEN 2 ELSE 3 END;

/* T2) FUERA de la ventana: cada grupo (Slot, categoria) con varias grafias, una
   fila por grafia. SolaEnOtroSlot / SolaEnUnMes / PorIniciativa = por que existe
   de todos modos; EnRiesgo = 1 si ninguna. */
SELECT Seccion = 'T2', Slot = x.Periodo, x.Grupo, x.Grafia, x.Tickets, x.GrafiasEnGrupo,
       SolaEnOtroSlot = ISNULL(s.PorSlot, 0), SolaEnUnMes = ISNULL(s.PorMes, 0),
       PorIniciativa = ISNULL(s.PorIniciativa, 0),
       EnRiesgo = CASE WHEN s.Grafia IS NULL THEN 1 ELSE 0 END
FROM #gx AS x
LEFT JOIN #segura AS s ON s.Grafia = x.Grafia
WHERE x.Ventana = 'fuera' AND x.GrafiasEnGrupo > 1
ORDER BY x.Periodo, x.Grupo, x.Grafia;

/* T3) DENTRO de la ventana: igual. */
SELECT Seccion = 'T3', Slot = x.Periodo, x.Grupo, x.Grafia, x.Tickets, x.GrafiasEnGrupo,
       SolaEnOtroSlot = ISNULL(s.PorSlot, 0), SolaEnUnMes = ISNULL(s.PorMes, 0),
       PorIniciativa = ISNULL(s.PorIniciativa, 0),
       EnRiesgo = CASE WHEN s.Grafia IS NULL THEN 1 ELSE 0 END
FROM #gx AS x
LEFT JOIN #segura AS s ON s.Grafia = x.Grafia
WHERE x.Ventana = 'ventana' AND x.GrafiasEnGrupo > 1
ORDER BY x.Periodo, x.Grupo, x.Grafia;

/* T4) Grafias en riesgo y si su fila C1 / C1&C2 existiria de todos modos. */
SELECT Seccion = 'T4', r.Grafia, r.EnVentana, r.EnFuera, r.Slots, r.Tickets, r.C1, r.C1C2,
       C1SiempreExiste = CASE WHEN EXISTS (SELECT 1 FROM #segNivel AS s WHERE s.Nivel = 'C1' AND s.Llave = r.C1) THEN 1 ELSE 0 END,
       C2SiempreExiste = CASE WHEN EXISTS (SELECT 1 FROM #segNivel AS s WHERE s.Nivel = 'C2' AND s.Llave = r.C1C2) THEN 1 ELSE 0 END
FROM #riesgo AS r
ORDER BY r.Grafia COLLATE DATABASE_DEFAULT, r.Grafia;

/* T5a) Si la grafia en riesgo sale, es hoja? nunca = alguna hija sale siempre;
   siempre = no hay ninguna hija posible; depende = solo hijas en riesgo. */
SELECT Seccion = 'T5a', t.Grafia, t.SeriaHoja
FROM #t5a AS t
ORDER BY t.Grafia;

/* T5b) Rutas que existen siempre y cuyo es_hoja (Historico) depende SOLO de
   hijas en riesgo: si ninguna sale, pasan a ser hoja. */
SELECT Seccion = 'T5b', t.Padre, t.HijaEnRiesgo
FROM #t5b AS t
ORDER BY t.Padre, t.HijaEnRiesgo;

/* T6) Impacto maximo posible (no cual va a pasar: eso lo decide SQL en cada plan). */
SELECT Seccion = 'T6',
       RutasEnRiesgo = (SELECT COUNT(*) FROM #riesgo),
       RutasEnRiesgoSoloFuera = (SELECT COUNT(*) FROM #riesgo WHERE EnVentana = 0),
       RutasEnRiesgoEnVentana = (SELECT COUNT(*) FROM #riesgo WHERE EnVentana = 1),
       CategoriasConGrafiaInestable = (SELECT COUNT(DISTINCT r.Grafia COLLATE DATABASE_DEFAULT) FROM #riesgo AS r),
       C2EnRiesgo = (SELECT COUNT(DISTINCT r.C1C2) FROM #riesgo AS r
                     WHERE NOT EXISTS (SELECT 1 FROM #segNivel AS s WHERE s.Nivel = 'C2' AND s.Llave = r.C1C2)),
       C1EnRiesgo = (SELECT COUNT(DISTINCT r.C1) FROM #riesgo AS r
                     WHERE NOT EXISTS (SELECT 1 FROM #segNivel AS s WHERE s.Nivel = 'C1' AND s.Llave = r.C1)),
       HojasQueDependen = (SELECT COUNT(DISTINCT t.Padre) FROM #t5b AS t)
                        + (SELECT COUNT(*) FROM #t5a AS t WHERE t.SeriaHoja = 'depende'),
       TicketsEnGruposMixtos = (SELECT ISNULL(SUM(x.Tickets), 0) FROM #gx AS x
                                WHERE x.Fuente = 'SLOT' AND x.GrafiasEnGrupo > 1);
GO

/* T7) La vista real. Lee dbo.vw_TBSlotCAT con el GROUP BY de C#
   (LeerVolumenMedido) en el rango de los SLOT con grupos mixtos (o solo el 0 si
   no hay). Por SLOT: FilasVista debe ser = CategoriasDiag (si la vista agrupara
   con otra intercalacion, saldrian mas o menos filas), cada fila debe ser una
   grafia candidata, y cada grupo mixto debe tener exactamente UNA elegida. */
IF (SELECT p.VerificarVista FROM #p AS p) = 1
BEGIN
    DECLARE @smin INT, @smax INT;

    SELECT DISTINCT Slot = x.Periodo
    INTO #slotsVerif
    FROM #gx AS x
    WHERE x.Fuente = 'SLOT' AND x.GrafiasEnGrupo > 1;

    IF NOT EXISTS (SELECT 1 FROM #slotsVerif)
        INSERT #slotsVerif (Slot) VALUES (0);

    SELECT @smin = MIN(s.Slot), @smax = MAX(s.Slot) FROM #slotsVerif AS s;

    SELECT Slot = CONVERT(INT, v.Slot), Llave = v.[Categoria V2] COLLATE Latin1_General_BIN2
    INTO #vista
    FROM dbo.vw_TBSlotCAT AS v
    WHERE v.Slot >= @smin AND v.Slot <= @smax
    GROUP BY v.Slot, v.[Categoria V2];

    SELECT x.Periodo, x.Grupo, x.Grafia, Elegida = CASE WHEN v.Llave IS NULL THEN 0 ELSE 1 END
    INTO #t7b
    FROM #gx AS x
    LEFT JOIN #vista AS v ON v.Slot = x.Periodo AND v.Llave = x.Grafia
    WHERE x.Fuente = 'SLOT' AND x.GrafiasEnGrupo > 1
      AND x.Periodo IN (SELECT s.Slot FROM #slotsVerif AS s);

    SELECT Seccion = 'T7', s.Slot, a.FilasVista, b.CategoriasDiag, c.FilasSinGrafiaCandidata,
           d.GruposMixtos, GruposMixtosConUnaElegida = ISNULL(d.ConUna, 0),
           Veredicto = CASE WHEN a.FilasVista = b.CategoriasDiag
                             AND c.FilasSinGrafiaCandidata = 0
                             AND d.GruposMixtos = ISNULL(d.ConUna, 0) THEN 'OK' ELSE 'REVISAR' END
    FROM #slotsVerif AS s
    CROSS APPLY (SELECT FilasVista = COUNT(*) FROM #vista AS v WHERE v.Slot = s.Slot AND v.Llave <> N'') AS a
    CROSS APPLY (SELECT CategoriasDiag = COUNT(DISTINCT x.Grupo) FROM #gx AS x
                 WHERE x.Fuente = 'SLOT' AND x.Periodo = s.Slot) AS b
    CROSS APPLY (SELECT FilasSinGrafiaCandidata = COUNT(*) FROM #vista AS v
                 WHERE v.Slot = s.Slot AND v.Llave <> N''
                   AND NOT EXISTS (SELECT 1 FROM #gx AS x
                                   WHERE x.Fuente = 'SLOT' AND x.Periodo = v.Slot AND x.Grafia = v.Llave)) AS c
    CROSS APPLY (SELECT GruposMixtos = COUNT(*), ConUna = SUM(CASE WHEN m.Elegidas = 1 THEN 1 ELSE 0 END)
                 FROM (SELECT t.Grupo, Elegidas = SUM(t.Elegida) FROM #t7b AS t
                       WHERE t.Periodo = s.Slot GROUP BY t.Grupo) AS m) AS d
    ORDER BY s.Slot;

    SELECT Seccion = 'T7b', Slot = t.Periodo, t.Grupo, t.Grafia, ElegidaHoy = t.Elegida
    FROM #t7b AS t
    ORDER BY t.Periodo, t.Grupo, t.Grafia;
END;
GO

IF OBJECT_ID(N'tempdb..#p') IS NOT NULL DROP TABLE #p;
IF OBJECT_ID(N'tempdb..#crudo') IS NOT NULL DROP TABLE #crudo;
IF OBJECT_ID(N'tempdb..#norm') IS NOT NULL DROP TABLE #norm;
IF OBJECT_ID(N'tempdb..#lvl') IS NOT NULL DROP TABLE #lvl;
IF OBJECT_ID(N'tempdb..#g') IS NOT NULL DROP TABLE #g;
IF OBJECT_ID(N'tempdb..#gx') IS NOT NULL DROP TABLE #gx;
IF OBJECT_ID(N'tempdb..#ini') IS NOT NULL DROP TABLE #ini;
IF OBJECT_ID(N'tempdb..#segura') IS NOT NULL DROP TABLE #segura;
IF OBJECT_ID(N'tempdb..#segNivel') IS NOT NULL DROP TABLE #segNivel;
IF OBJECT_ID(N'tempdb..#riesgo') IS NOT NULL DROP TABLE #riesgo;
IF OBJECT_ID(N'tempdb..#n') IS NOT NULL DROP TABLE #n;
IF OBJECT_ID(N'tempdb..#posible') IS NOT NULL DROP TABLE #posible;
IF OBJECT_ID(N'tempdb..#pref') IS NOT NULL DROP TABLE #pref;
IF OBJECT_ID(N'tempdb..#padreFijo') IS NOT NULL DROP TABLE #padreFijo;
IF OBJECT_ID(N'tempdb..#t5a') IS NOT NULL DROP TABLE #t5a;
IF OBJECT_ID(N'tempdb..#t5b') IS NOT NULL DROP TABLE #t5b;
IF OBJECT_ID(N'tempdb..#slotsVerif') IS NOT NULL DROP TABLE #slotsVerif;
IF OBJECT_ID(N'tempdb..#vista') IS NOT NULL DROP TABLE #vista;
IF OBJECT_ID(N'tempdb..#t7b') IS NOT NULL DROP TABLE #t7b;
GO
