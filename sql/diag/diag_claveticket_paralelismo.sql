/* =====================================================================================
   diag_claveticket_paralelismo.sql  -  SOLO LECTURA.  Base: Tickets_Proactivanet
   Lo que hace falta saber ANTES de proponer un cambio a dbo.Tickets.ClaveTicket
   (columna calculada PERSISTED sobre dbo.fn_ClaveTicket, escalar no inlineable),
   que deja en serie TODA consulta sobre dbo.Tickets.

   D1  texto COMPLETO de dbo.fn_ClaveTicket (XML clicable: SSMS lo abre entero) +
       largo, hash, inlineable.
   D2  columnas calculadas y CHECK de dbo.Tickets que llaman funciones (cualquiera
       de ellas tambien impide el paralelismo).
   D3  indices que usan ClaveTicket (unicos, filtros) y su uso desde el ultimo
       reinicio (requiere VIEW SERVER STATE; si no, sale vacio).
   D4  quien usa ClaveTicket o fn_ClaveTicket: dependencias declaradas y modulos
       cuyo texto los menciona (procedimientos, vistas, funciones, triggers).
   D5  FKs que apuntan a dbo.Tickets.
   D6  el motivo de plan serial en este servidor: plan estimado de un COUNT simple
       (SET SHOWPLAN_XML: NO ejecuta la consulta).

   Solo lectura de catalogos y un SHOWPLAN. Sin escrituras, sin DDL.
   Permisos: VIEW DEFINITION; VIEW SERVER STATE opcional (D3 uso).
   Correr con:  sqlcmd -S <servidor> -d Tickets_Proactivanet -E -I -s "|" -y 0 -f 65001 -i <archivo> -o salida.txt
   ===================================================================================== */
SET NOCOUNT ON;

/* D1 */
SELECT Paso = 'D1', Objeto = N'dbo.fn_ClaveTicket',
       Caracteres = LEN(OBJECT_DEFINITION(OBJECT_ID(N'dbo.fn_ClaveTicket'))),
       Sha256 = CONVERT(VARCHAR(66), HASHBYTES('SHA2_256', OBJECT_DEFINITION(OBJECT_ID(N'dbo.fn_ClaveTicket'))), 1),
       Inlineable = m.is_inlineable, SchemaBinding = m.is_schema_bound, Modificado = o.modify_date,
       Definicion = (SELECT [processing-instruction(definicion)] = OBJECT_DEFINITION(OBJECT_ID(N'dbo.fn_ClaveTicket')) FOR XML PATH(''), TYPE)
FROM sys.objects AS o JOIN sys.sql_modules AS m ON m.object_id = o.object_id
WHERE o.object_id = OBJECT_ID(N'dbo.fn_ClaveTicket');

/* D2 */
SELECT Paso = 'D2', Tipo = 'columna calculada', Nombre = c.name, c.is_persisted, Definicion = c.definition
FROM sys.computed_columns AS c WHERE c.object_id = OBJECT_ID(N'dbo.Tickets')
UNION ALL
SELECT 'D2', 'check', k.name, NULL, k.definition
FROM sys.check_constraints AS k WHERE k.parent_object_id = OBJECT_ID(N'dbo.Tickets')
UNION ALL
SELECT 'D2', 'default', d.name, NULL, d.definition
FROM sys.default_constraints AS d WHERE d.parent_object_id = OBJECT_ID(N'dbo.Tickets') AND d.definition LIKE N'%(%.%(%';

/* D3 */
SELECT Paso = 'D3', Indice = i.name, i.type_desc, i.is_unique, i.is_primary_key, i.has_filter, i.filter_definition,
       Columnas = STUFF((SELECT N', ' + c2.name + CASE WHEN ic2.is_included_column = 1 THEN N' (incl)' ELSE N'' END
                         FROM sys.index_columns AS ic2 JOIN sys.columns AS c2 ON c2.object_id = ic2.object_id AND c2.column_id = ic2.column_id
                         WHERE ic2.object_id = i.object_id AND ic2.index_id = i.index_id
                         ORDER BY ic2.is_included_column, ic2.key_ordinal, ic2.index_column_id FOR XML PATH('')), 1, 2, N''),
       Paginas = (SELECT SUM(ps.used_page_count) FROM sys.dm_db_partition_stats AS ps WHERE ps.object_id = i.object_id AND ps.index_id = i.index_id),
       u.user_seeks, u.user_scans, u.user_lookups, u.user_updates, u.last_user_seek, u.last_user_scan
FROM sys.indexes AS i
LEFT JOIN sys.dm_db_index_usage_stats AS u ON u.database_id = DB_ID() AND u.object_id = i.object_id AND u.index_id = i.index_id
WHERE i.object_id = OBJECT_ID(N'dbo.Tickets')
  AND EXISTS (SELECT 1 FROM sys.index_columns AS ic JOIN sys.columns AS c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
              WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id AND c.name = N'ClaveTicket');

/* D4 */
SELECT DISTINCT Paso = 'D4 dependencia declarada', Quien = OBJECT_SCHEMA_NAME(d.referencing_id) + N'.' + OBJECT_NAME(d.referencing_id),
       Tipo = o.type_desc, Usa = COALESCE(d.referenced_schema_name + N'.', N'') + d.referenced_entity_name + COALESCE(N'.' + COL_NAME(d.referenced_id, d.referenced_minor_id), N'')
FROM sys.sql_expression_dependencies AS d
JOIN sys.objects AS o ON o.object_id = d.referencing_id
WHERE d.referenced_id = OBJECT_ID(N'dbo.fn_ClaveTicket')
   OR (d.referenced_id = OBJECT_ID(N'dbo.Tickets') AND COL_NAME(d.referenced_id, d.referenced_minor_id) = N'ClaveTicket');

SELECT Paso = 'D4 texto menciona', Quien = OBJECT_SCHEMA_NAME(m.object_id) + N'.' + OBJECT_NAME(m.object_id), Tipo = o.type_desc,
       ClaveTicket = CASE WHEN m.definition LIKE N'%ClaveTicket%' THEN 1 ELSE 0 END,
       FnClaveTicket = CASE WHEN m.definition LIKE N'%fn[_]ClaveTicket%' THEN 1 ELSE 0 END
FROM sys.sql_modules AS m JOIN sys.objects AS o ON o.object_id = m.object_id
WHERE m.definition LIKE N'%ClaveTicket%' AND m.object_id <> OBJECT_ID(N'dbo.fn_ClaveTicket')
ORDER BY Quien;

/* D5 */
SELECT Paso = 'D5', Fk = fk.name, Desde = OBJECT_SCHEMA_NAME(fk.parent_object_id) + N'.' + OBJECT_NAME(fk.parent_object_id),
       Columnas = STUFF((SELECT N', ' + COL_NAME(fc.referenced_object_id, fc.referenced_column_id) FROM sys.foreign_key_columns AS fc
                         WHERE fc.constraint_object_id = fk.object_id FOR XML PATH('')), 1, 2, N'')
FROM sys.foreign_keys AS fk WHERE fk.referenced_object_id = OBJECT_ID(N'dbo.Tickets');

/* D6: plan estimado, sin ejecutar. Buscar NonParallelPlanReason en el XML. */
GO
SET SHOWPLAN_XML ON;
GO
SELECT COUNT_BIG(*) FROM dbo.Tickets AS t WHERE t.Categoria LIKE N'%x%' OPTION (USE HINT('ENABLE_PARALLEL_PLAN_PREFERENCE'));
GO
SET SHOWPLAN_XML OFF;
GO
