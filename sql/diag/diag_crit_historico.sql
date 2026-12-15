/* =========================================================================
   diag_crit_historico.sql - SOLO LECTURA. Insumo para sql/52 (historico
   crit en Gestion de incidentes).

   El DDL de crit no esta en ningun repositorio: antes de escribir un
   procedimiento que lo lea hay que ver las columnas reales, como se marcan
   las filas anuladas o duplicadas (Anulado, Original, Huella) y como las
   leen hoy los procedimientos de Modo Autonomo.

   Correr en QA (Tickets_Proactivanet) con "Resultados a texto" (Ctrl+T) y
   Herramientas > Opciones > Resultados a texto > maximo de caracteres por
   columna = 8192, para que los cuerpos de los procedimientos no se corten.
   No escribe nada.
   ========================================================================= */
SET NOCOUNT ON;

-- 1. Dueno de los esquemas: si crit e inc son de dbo, un procedimiento inc.*
--    lee crit.* por encadenamiento de propietarios, sin GRANT sobre crit.
SELECT s.name AS Esquema, USER_NAME(s.principal_id) AS Dueno
FROM sys.schemas AS s WHERE s.name IN (N'crit', N'inc', N'dbo');

-- 2. Columnas de las tablas que entrarian al historico.
SELECT t.name AS Tabla, c.column_id AS N, c.name AS Columna, ty.name AS Tipo,
       c.max_length AS Largo, c.is_nullable AS Nulo
FROM sys.tables AS t
JOIN sys.columns AS c ON c.object_id = t.object_id
JOIN sys.types AS ty ON ty.user_type_id = c.user_type_id
WHERE t.schema_id = SCHEMA_ID(N'crit')
  AND t.name IN (N'Incidente', N'SrvEvento', N'SrvServidor', N'Causa', N'Lista', N'TicketMA')
ORDER BY t.name, c.column_id;

-- 3. Indices (para saber por que columna conviene filtrar fechas).
SELECT t.name AS Tabla, i.name AS Indice, i.type_desc AS Tipo,
       STRING_AGG(c.name, N', ') WITHIN GROUP (ORDER BY ic.key_ordinal) AS Columnas
FROM sys.tables AS t
JOIN sys.indexes AS i ON i.object_id = t.object_id AND i.index_id > 0
JOIN sys.index_columns AS ic ON ic.object_id = i.object_id AND ic.index_id = i.index_id AND ic.is_included_column = 0
JOIN sys.columns AS c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
WHERE t.schema_id = SCHEMA_ID(N'crit') AND t.name IN (N'Incidente', N'SrvEvento')
GROUP BY t.name, i.name, i.type_desc
ORDER BY t.name, i.name;

-- 4. Quien lee crit hoy.
SELECT DISTINCT OBJECT_SCHEMA_NAME(d.referencing_id) + N'.' + OBJECT_NAME(d.referencing_id) AS Quien,
       d.referenced_schema_name + N'.' + d.referenced_entity_name AS Lee
FROM sys.sql_expression_dependencies AS d
WHERE d.referenced_schema_name = N'crit'
ORDER BY Quien, Lee;

-- 5. Como los leen (filtros de Anulado / Original, fechas, horas).
SELECT N'dbo.usp_Analisis_ModoAutonomo' AS Procedimiento, OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_Analisis_ModoAutonomo')) AS Cuerpo
UNION ALL
SELECT N'dbo.usp_Analisis_ModoAutonomoServidor', OBJECT_DEFINITION(OBJECT_ID(N'dbo.usp_Analisis_ModoAutonomoServidor'));

-- 6. Permisos que ya tiene la cuenta del sitio sobre crit y Modo Autonomo.
SELECT p.state_desc AS Estado, p.permission_name AS Permiso,
       ISNULL(OBJECT_SCHEMA_NAME(p.major_id) + N'.' + OBJECT_NAME(p.major_id), SCHEMA_NAME(p.major_id)) AS Objeto,
       p.class_desc AS Clase
FROM sys.database_permissions AS p
WHERE p.grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD')
  AND ((p.class = 1 AND (OBJECT_SCHEMA_NAME(p.major_id) = N'crit' OR OBJECT_NAME(p.major_id) LIKE N'usp[_]Analisis[_]ModoAutonomo%'))
       OR (p.class = 3 AND SCHEMA_NAME(p.major_id) = N'crit'));
