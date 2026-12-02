/* =====================================================================================
   qa_planes_slot_a_u1.sql  -  SOLO LECTURA.  Base: Tickets_Proactivanet
   Planes de ejecucion REALES (SET STATISTICS XML) de la lectura SLOT de
   Experiencia, con los TEXTOS EXACTOS de C# (los mismos de
   qa_equivalencia_slot_a_u1.sql y qa_bench_slot_a_u1.sql):

     P1  ORIGINAL  vw_TBSlotCAT, todos los SLOT          EXEC (texto), como el lote suelto de C#
     P2  A         vw_TBSlotCAT, SLOT 0..9                sp_executesql @slotMax int = 9
     P3  U1        LeerUniversoFueraDeVentana             sp_executesql @slotMax int = 9
   Sondas (para separar el costo fijo que el bench midio en ~2.1-2.5 s):
     P4  COUNT_BIG(*) FROM dbo.Tickets                    recorrido crudo de la tabla
     P5  COUNT_BIG(*) FROM dbo.vw_Tickets                 + filtros NOT IN (Grupo, Categoria) y JOIN
     P6  idem con WHERE Slot >= 0 AND Slot <= 9           + calculo de Slot por ticket
   P0  contexto: version, paralelismo, definiciones COMPLETAS de las vistas y
       funciones, indices y estadisticas de dbo.Tickets.

   Cada consulta va en su PROPIO lote, con STATISTICS XML encendido solo
   alrededor de ella: cada plan sale aparte, justo despues de sus filas.
   STATISTICS IO / TIME salen en Messages.

   PERMISOS: db_datareader + EXECUTE en dbo.fn_NormalizaCategoria + VIEW
   DEFINITION + **SHOWPLAN** (sin SHOWPLAN, P1..P6 fallan con el error 262).
   NO limpia caches. NO cambia configuracion. Solo lee; ni #tablas usa.
   SET ARITHABORT OFF: las mismas opciones que ADO.NET (el plan de la app).
   Costo: ~ ORIGINAL + A + U1 (~12 s en QA) + tres sondas (unos segundos).
   El texto usa NCHAR(243) para la o acentuada: el archivo queda en ASCII.
   ===================================================================================== */
SET NOCOUNT ON;
SET ARITHABORT OFF;
GO

/* ---------------------------------------------------------------- P0 contexto */
SELECT Seccion = 'P0a',
       Servidor = @@SERVERNAME, Base = DB_NAME(),
       Version = CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(30)),
       Edicion = CAST(SERVERPROPERTY('Edition') AS NVARCHAR(128)),
       Compatibilidad = (SELECT d.compatibility_level FROM sys.databases AS d WHERE d.database_id = DB_ID()),
       IntercalacionBase = CAST(DATABASEPROPERTYEX(DB_NAME(), 'Collation') AS NVARCHAR(128)),
       MaxdopBase = (SELECT CONVERT(INT, c.value) FROM sys.database_scoped_configurations AS c WHERE c.name = N'MAXDOP'),
       ExpansionUdfBase = (SELECT CONVERT(INT, c.value) FROM sys.database_scoped_configurations AS c WHERE c.name = N'TSQL_SCALAR_UDF_INLINING'),
       MaxdopServidor = (SELECT CONVERT(INT, c.value_in_use) FROM sys.configurations AS c WHERE c.name = N'max degree of parallelism'),
       UmbralParalelismo = (SELECT CONVERT(INT, c.value_in_use) FROM sys.configurations AS c WHERE c.name = N'cost threshold for parallelism'),
       Usuario = USER_NAME(),
       TieneShowplan = HAS_PERMS_BY_NAME(DB_NAME(), 'DATABASE', 'SHOWPLAN'),
       InicioLocal = SYSDATETIME();

/* Definiciones completas: cada celda XML se abre entera en SSMS (clic).
   Caracteres y Sha256 permiten comprobar que no se corto nada. */
SELECT Seccion = 'P0b', Objeto = v.Nombre, o.type_desc,
       Caracteres = LEN(OBJECT_DEFINITION(OBJECT_ID(v.Nombre))),
       Sha256 = CONVERT(VARCHAR(66), HASHBYTES('SHA2_256', OBJECT_DEFINITION(OBJECT_ID(v.Nombre))), 1),
       EsInlineable = m.is_inlineable,
       Modificado = o.modify_date,
       Definicion = (SELECT [processing-instruction(definicion)] = OBJECT_DEFINITION(OBJECT_ID(v.Nombre))
                     FOR XML PATH(''), TYPE)
FROM (VALUES (1, N'dbo.vw_Tickets'), (2, N'dbo.vw_TicketsSlotsBase'), (3, N'dbo.vw_TBSlotCAT'),
             (4, N'dbo.fn_NormalizaCategoria'), (5, N'dbo.fn_CategoriaC1'), (6, N'dbo.fn_CategoriaC1C2')) AS v(Orden, Nombre)
LEFT JOIN sys.objects AS o ON o.object_id = OBJECT_ID(v.Nombre)
LEFT JOIN sys.sql_modules AS m ON m.object_id = OBJECT_ID(v.Nombre)
ORDER BY v.Orden;
GO

/* Indices de dbo.Tickets (y de dbo.CatLiderGrupo, que vw_Tickets une por Grupo).
   STRING_AGG y no FOR XML ... .value(): los metodos xml exigen ARITHABORT ON y
   este script lo deja en OFF (como ADO.NET). */
SELECT Seccion = 'P0c', Tabla = OBJECT_SCHEMA_NAME(i.object_id) + N'.' + OBJECT_NAME(i.object_id),
       Indice = i.name, i.type_desc, i.is_unique, i.is_primary_key, i.has_filter, i.filter_definition,
       Llave = (SELECT STRING_AGG(CONVERT(NVARCHAR(MAX), c.name + CASE WHEN ic.is_descending_key = 1 THEN N' DESC' ELSE N'' END), N', ')
                       WITHIN GROUP (ORDER BY ic.key_ordinal)
                FROM sys.index_columns AS ic JOIN sys.columns AS c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
                WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id AND ic.is_included_column = 0),
       Incluidas = (SELECT STRING_AGG(CONVERT(NVARCHAR(MAX), c.name), N', ') WITHIN GROUP (ORDER BY c.name)
                    FROM sys.index_columns AS ic JOIN sys.columns AS c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
                    WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id AND ic.is_included_column = 1),
       Filas = (SELECT SUM(p.rows) FROM sys.partitions AS p WHERE p.object_id = i.object_id AND p.index_id = i.index_id),
       Compresion = (SELECT MIN(p.data_compression_desc) FROM sys.partitions AS p WHERE p.object_id = i.object_id AND p.index_id = i.index_id)
FROM sys.indexes AS i
WHERE i.object_id IN (OBJECT_ID(N'dbo.Tickets'), OBJECT_ID(N'dbo.CatLiderGrupo')) AND i.type > 0
ORDER BY Tabla, i.index_id;
GO

/* Columnas que tocan las tres consultas. */
SELECT Seccion = 'P0d', Tabla = OBJECT_SCHEMA_NAME(c.object_id) + N'.' + OBJECT_NAME(c.object_id), Columna = c.name,
       Tipo = TYPE_NAME(c.user_type_id), c.max_length, c.is_nullable, c.is_computed, c.collation_name
FROM sys.columns AS c
WHERE c.object_id IN (OBJECT_ID(N'dbo.Tickets'), OBJECT_ID(N'dbo.CatLiderGrupo'))
  AND c.name IN (N'CodigoTicket', N'FechaRegistro', N'Categoria', N'Grupo', N'Tipo', N'TipoRelacion', N'Lider')
ORDER BY Tabla, c.column_id;
GO

/* Estadisticas de dbo.Tickets: antiguedad (explica estimado vs real). */
SELECT Seccion = 'P0e', Estadistica = s.name, s.auto_created, s.user_created,
       Columnas = (SELECT STRING_AGG(CONVERT(NVARCHAR(MAX), c.name), N', ') WITHIN GROUP (ORDER BY sc.stats_column_id)
                   FROM sys.stats_columns AS sc
                   JOIN sys.columns AS c ON c.object_id = sc.object_id AND c.column_id = sc.column_id
                   WHERE sc.object_id = s.object_id AND sc.stats_id = s.stats_id),
       ActualizadaEl = STATS_DATE(s.object_id, s.stats_id)
FROM sys.stats AS s
WHERE s.object_id = OBJECT_ID(N'dbo.Tickets')
ORDER BY s.stats_id;
GO

/* ---------------------------------------------------------------- P1 ORIGINAL */
DECLARE @t NVARCHAR(MAX) =
      N'SELECT Periodo = Slot, Llave = [Categoria V2], Inc = SUM(ISNULL([Incidencia], 0))'
    + N', SorInc = SUM(ISNULL([SorIA Incidentes], 0))'
    + N', Pet = SUM(ISNULL([Petici' + NCHAR(243) + N'n de Servicio], 0))'
    + N', SorPet = SUM(ISNULL([SorIA Peticiones], 0))'
    + N', Total = SUM([Total general])'
    + N' FROM dbo.vw_TBSlotCAT GROUP BY Slot, [Categoria V2]';
RAISERROR(N'==== P1 ORIGINAL', 0, 1) WITH NOWAIT;
SELECT Seccion = 'P1', Consulta = 'ORIGINAL', Texto = @t, InicioLocal = SYSDATETIME();
SET STATISTICS IO ON; SET STATISTICS TIME ON; SET STATISTICS XML ON;
EXEC (@t);
SET STATISTICS XML OFF; SET STATISTICS TIME OFF; SET STATISTICS IO OFF;
GO

/* ---------------------------------------------------------------- P2 A */
DECLARE @slotMax INT = 9;
DECLARE @t NVARCHAR(MAX) =
      N'SELECT Periodo = Slot, Llave = [Categoria V2], Inc = SUM(ISNULL([Incidencia], 0))'
    + N', SorInc = SUM(ISNULL([SorIA Incidentes], 0))'
    + N', Pet = SUM(ISNULL([Petici' + NCHAR(243) + N'n de Servicio], 0))'
    + N', SorPet = SUM(ISNULL([SorIA Peticiones], 0))'
    + N', Total = SUM([Total general])'
    + N' FROM dbo.vw_TBSlotCAT WHERE Slot >= 0 AND Slot <= @slotMax GROUP BY Slot, [Categoria V2]';
RAISERROR(N'==== P2 A', 0, 1) WITH NOWAIT;
SELECT Seccion = 'P2', Consulta = 'A', Texto = @t, InicioLocal = SYSDATETIME();
SET STATISTICS IO ON; SET STATISTICS TIME ON; SET STATISTICS XML ON;
EXEC sp_executesql @t, N'@slotMax int', @slotMax = @slotMax;
SET STATISTICS XML OFF; SET STATISTICS TIME OFF; SET STATISTICS IO OFF;
GO

/* ---------------------------------------------------------------- P3 U1 */
DECLARE @slotMax INT = 9;
DECLARE @t NVARCHAR(MAX) =
      N'SELECT DISTINCT r.Slot, Llave = dbo.fn_NormalizaCategoria(r.Categoria) '
    + N'FROM (SELECT DISTINCT t.Slot, Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE DATABASE_DEFAULT '
    + N'      FROM dbo.vw_Tickets AS t '
    + N'      WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL '
    + N'        AND NOT (t.Slot >= 0 AND t.Slot <= @slotMax)) AS r';
RAISERROR(N'==== P3 U1', 0, 1) WITH NOWAIT;
SELECT Seccion = 'P3', Consulta = 'U1', Texto = @t, InicioLocal = SYSDATETIME();
SET STATISTICS IO ON; SET STATISTICS TIME ON; SET STATISTICS XML ON;
EXEC sp_executesql @t, N'@slotMax int', @slotMax = @slotMax;
SET STATISTICS XML OFF; SET STATISTICS TIME OFF; SET STATISTICS IO OFF;
GO

/* ---------------------------------------------------------------- P4..P6 sondas */
RAISERROR(N'==== P4 SONDA dbo.Tickets', 0, 1) WITH NOWAIT;
SELECT Seccion = 'P4', Consulta = 'COUNT dbo.Tickets', InicioLocal = SYSDATETIME();
SET STATISTICS IO ON; SET STATISTICS TIME ON; SET STATISTICS XML ON;
SELECT Filas = COUNT_BIG(*) FROM dbo.Tickets;
SET STATISTICS XML OFF; SET STATISTICS TIME OFF; SET STATISTICS IO OFF;
GO

RAISERROR(N'==== P5 SONDA dbo.vw_Tickets', 0, 1) WITH NOWAIT;
SELECT Seccion = 'P5', Consulta = 'COUNT dbo.vw_Tickets', InicioLocal = SYSDATETIME();
SET STATISTICS IO ON; SET STATISTICS TIME ON; SET STATISTICS XML ON;
SELECT Filas = COUNT_BIG(*) FROM dbo.vw_Tickets;
SET STATISTICS XML OFF; SET STATISTICS TIME OFF; SET STATISTICS IO OFF;
GO

RAISERROR(N'==== P6 SONDA dbo.vw_Tickets SLOT 0..9', 0, 1) WITH NOWAIT;
SELECT Seccion = 'P6', Consulta = 'COUNT dbo.vw_Tickets SLOT 0..9', InicioLocal = SYSDATETIME();
SET STATISTICS IO ON; SET STATISTICS TIME ON; SET STATISTICS XML ON;
SELECT Filas = COUNT_BIG(*) FROM dbo.vw_Tickets AS t WHERE t.Slot >= 0 AND t.Slot <= 9;
SET STATISTICS XML OFF; SET STATISTICS TIME OFF; SET STATISTICS IO OFF;
GO

RAISERROR(N'==== FIN', 0, 1) WITH NOWAIT;
SELECT Seccion = 'FIN', FinLocal = SYSDATETIME();
GO
