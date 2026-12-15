/* =========================================================================
   sql/diag/diag_incidentes_pruebas_y_etl.sql - SOLO LECTURA. No escribe nada.

   Dos preguntas antes de limpiar o de editar el historico:
     A. Que incidentes se registraron en el sitio (inc.*) y cuales hoy, con
        todo lo que cuelga de cada uno (para la limpieza de pruebas, fase 8).
     B. Si algo fuera del modulo escribe en inc.* o rehace crit.Incidente
        (para saber si IncidenteId es una llave estable, fase 5).

   Todo lo de inc.Incidente lo registro el sitio: solo usp_Incidente_Crear
   inserta ahi (Origen solo admite 'DASHBOARD') y la cuenta del sitio tiene
   DENY INSERT sobre la tabla. El Excel vive en crit.Incidente y nunca entra a
   inc. Que un registro sea DE PRUEBA no lo dice ningun dato: lo confirma
   quien lo capturo, fila por fila.

   "Hoy" = dia de Mexico (UTC-06 fijo, como DashboardDataInfo): CreadoUtc en
   [@Dia 06:00 UTC, @Dia+1 06:00 UTC).

   Correr en SSMS con "Results to Grid" (a texto se cortan las columnas).
   ========================================================================= */
SET NOCOUNT ON;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;

DECLARE @Dia date = '2026-12-11';
DECLARE @DesdeUtc datetime2(0) = DATEADD(HOUR, 6, CONVERT(datetime2(0), @Dia));
DECLARE @HastaUtc datetime2(0) = DATEADD(DAY, 1, @DesdeUtc);

/* ---------- A1. Todos los incidentes del sitio (EsHoy marca los de @Dia) ---------- */
SELECT i.IdIncidente, i.Folio,
       EsHoy          = CASE WHEN i.CreadoUtc >= @DesdeUtc AND i.CreadoUtc < @HastaUtc THEN 1 ELSE 0 END,
       CreadoMexico   = DATEADD(HOUR, -6, i.CreadoUtc),
       i.CreadoPor, i.Origen, i.TipoRegistro, i.Estado, i.Restringido,
       i.Titulo, i.Aplicacion, i.Ubicacion,
       Descripcion    = LEFT(i.Descripcion, 150),
       ModificadoMexico = DATEADD(HOUR, -6, i.ModificadoUtc), i.ModificadoPor,
       Afectados      = (SELECT COUNT(*) FROM inc.IncidenteAfectado AS x WHERE x.IdIncidente = i.IdIncidente),
       Participantes  = (SELECT COUNT(*) FROM inc.IncidenteParticipante AS x WHERE x.IdIncidente = i.IdIncidente),
       Eventos        = (SELECT COUNT(*) FROM inc.IncidenteEvento AS x WHERE x.IdIncidente = i.IdIncidente),
       Bitacora       = (SELECT COUNT(*) FROM inc.IncidenteBitacora AS x WHERE x.IdIncidente = i.IdIncidente),
       Notificaciones = (SELECT COUNT(*) FROM inc.Notificacion AS x WHERE x.IdIncidente = i.IdIncidente)
FROM inc.Incidente AS i
ORDER BY i.IdIncidente;

/* ---------- A2. Totales ---------- */
SELECT Total = COUNT(*),
       Hoy   = SUM(CASE WHEN CreadoUtc >= @DesdeUtc AND CreadoUtc < @HastaUtc THEN 1 ELSE 0 END),
       Antes = SUM(CASE WHEN CreadoUtc < @DesdeUtc THEN 1 ELSE 0 END),
       IdentidadActual = IDENT_CURRENT(N'inc.Incidente')
FROM inc.Incidente;

/* ---------- A3. Linea de tiempo de los de hoy (lo que se borraria con ellos) ---------- */
SELECT e.IdIncidente, e.IdEvento, e.Evento, e.Actor, FechaMexico = DATEADD(HOUR, -6, e.FechaUtc), e.Detalle
FROM inc.IncidenteEvento AS e
JOIN inc.Incidente AS i ON i.IdIncidente = e.IdIncidente
WHERE i.CreadoUtc >= @DesdeUtc AND i.CreadoUtc < @HastaUtc
ORDER BY e.IdIncidente, e.IdEvento;

/* ---------- A4. Toda FK que apunta a una tabla de inc (si sale una que no
   sea Afectado, Participante, Evento, Bitacora o Notificacion, la limpieza
   propuesta NO esta completa: avisar antes de aprobarla) ---------- */
SELECT Hija = OBJECT_SCHEMA_NAME(fk.parent_object_id) + N'.' + OBJECT_NAME(fk.parent_object_id),
       Padre = OBJECT_SCHEMA_NAME(fk.referenced_object_id) + N'.' + OBJECT_NAME(fk.referenced_object_id),
       fk.name, fk.delete_referential_action_desc
FROM sys.foreign_keys AS fk
WHERE fk.referenced_object_id IN (SELECT object_id FROM sys.tables WHERE schema_id = SCHEMA_ID(N'inc'))
ORDER BY Padre, Hija;

/* ---------- B1. Objetos FUERA de inc que mencionan inc.* (un ETL o un
   procedimiento ajeno que escriba en el modulo saldria aqui) ---------- */
SELECT Objeto = OBJECT_SCHEMA_NAME(d.referencing_id) + N'.' + OBJECT_NAME(d.referencing_id),
       Tipo = o.type_desc, Menciona = d.referenced_schema_name + N'.' + d.referenced_entity_name
FROM sys.sql_expression_dependencies AS d
JOIN sys.objects AS o ON o.object_id = d.referencing_id
WHERE d.referenced_schema_name = N'inc' AND o.schema_id <> SCHEMA_ID(N'inc')
ORDER BY Objeto;

/* ---------- B2. Triggers sobre tablas de inc y crit, y DDL triggers de la base ---------- */
SELECT Tabla = OBJECT_SCHEMA_NAME(t.parent_id) + N'.' + OBJECT_NAME(t.parent_id), Trigger_ = t.name, t.is_disabled
FROM sys.triggers AS t
WHERE t.parent_class = 1 AND OBJECT_SCHEMA_NAME(t.parent_id) IN (N'inc', N'crit')
UNION ALL
SELECT N'(base)', t.name, t.is_disabled FROM sys.triggers AS t WHERE t.parent_class = 0;

/* ---------- B3. Como escribe el cargador del Excel en crit.Incidente. Si
   borra/trunca y vuelve a insertar, IncidenteId NO es estable y una tabla de
   ajustes no se puede colgar de el. Las banderas son pistas; la definicion
   completa (Definicion) es lo que hay que pegar. ---------- */
SELECT Objeto = s.name + N'.' + o.name, o.type_desc,
       Trunca      = CASE WHEN m.definition LIKE N'%TRUNCATE%TABLE%crit.Incidente%' THEN 1 ELSE 0 END,
       BorraFilas  = CASE WHEN m.definition LIKE N'%DELETE%crit.Incidente%' OR m.definition LIKE N'%DELETE%FROM%Incidente%' THEN 1 ELSE 0 END,
       Merge_      = CASE WHEN m.definition LIKE N'%MERGE%crit.Incidente%' THEN 1 ELSE 0 END,
       Actualiza   = CASE WHEN m.definition LIKE N'%UPDATE%crit.Incidente%' THEN 1 ELSE 0 END,
       Anula       = CASE WHEN m.definition LIKE N'%Anulado%=%1%' THEN 1 ELSE 0 END,
       Reseed      = CASE WHEN m.definition LIKE N'%CHECKIDENT%' THEN 1 ELSE 0 END,
       Definicion  = m.definition
FROM sys.sql_modules AS m
JOIN sys.objects AS o ON o.object_id = m.object_id
JOIN sys.schemas AS s ON s.schema_id = o.schema_id
WHERE m.definition LIKE N'%crit.Incidente%' AND s.name <> N'inc'
ORDER BY Objeto;

/* ---------- B4. crit.Incidente: identidad, anulados y ultima carga ---------- */
SELECT Filas = COUNT(*), Anulados = SUM(CASE WHEN Anulado = 1 THEN 1 ELSE 0 END),
       MinId = MIN(IncidenteId), MaxId = MAX(IncidenteId),
       IdentidadActual = IDENT_CURRENT(N'crit.Incidente'),
       EsIdentidad = COLUMNPROPERTY(OBJECT_ID(N'crit.Incidente'), N'IncidenteId', 'IsIdentity'),
       UltimoCreado = MAX(CreadoEn), UltimoModificado = MAX(ModificadoEn)
FROM crit.Incidente;

/* Huecos grandes entre MaxId y Filas indican cargas que borraron y
   reinsertaron; el texto del indice unico filtrado dice que identifica una
   fila del Excel entre cargas. */
SELECT i.name, i.is_unique, i.has_filter, i.filter_definition,
       Columnas = STUFF((SELECT N', ' + c.name FROM sys.index_columns AS ic
                         JOIN sys.columns AS c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
                         WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id AND ic.is_included_column = 0
                         ORDER BY ic.key_ordinal FOR XML PATH('')), 1, 2, N'')
FROM sys.indexes AS i
WHERE i.object_id = OBJECT_ID(N'crit.Incidente') AND i.index_id > 0;

/* ---------- B5. Cuentas con escritura directa sobre inc (fuera de db_owner) ---------- */
SELECT Principal = pr.name, p.permission_name, p.state_desc,
       Objeto = ISNULL(OBJECT_SCHEMA_NAME(p.major_id) + N'.' + OBJECT_NAME(p.major_id), SCHEMA_NAME(p.major_id))
FROM sys.database_permissions AS p
JOIN sys.database_principals AS pr ON pr.principal_id = p.grantee_principal_id
WHERE p.permission_name IN (N'INSERT', N'UPDATE', N'DELETE', N'ALTER', N'CONTROL')
  AND ((p.class = 1 AND OBJECT_SCHEMA_NAME(p.major_id) = N'inc') OR (p.class = 3 AND p.major_id = SCHEMA_ID(N'inc')))
ORDER BY Principal, Objeto, p.permission_name;
