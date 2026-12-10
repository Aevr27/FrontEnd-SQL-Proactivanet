/* =========================================================================
   sql/diag/diag_66_problem_rca.sql - SOLO LECTURA. Correr en QA ANTES de
   decidir sql/66_problem_rca.sql y el filtro de Servicio de SLA. No crea,
   no altera, no escribe: solo SELECT sobre catalogos del sistema y tablas.

   R  RCA de dbo.Problem (sql/66)
     R1 columnas de dbo.Problem con RCA / Explic / Motivo en el nombre
        (esperado: solo RCA nvarchar(50); sin RCA_Explicacion)
     R2 valores de RCA en uso, con su grafia exacta (todas y solo PRB)
     R3 Estado de los PRB: cuantos cuentan como cerrados con la regla de
        sql/66 (Estado = 'Cerrado' sin mayusculas / acentos / espacios)
     R4 triggers de dbo.Problem y objetos con SCHEMABINDING sobre ella
     R5 piezas que sql/66 necesita o crea (sql/23, el procedimiento)
     R6 permisos de PROACTIVANETAD sobre el esquema adm
   S  Filtro de Servicio de SLA
     S1 columnas de dbo.vw_ServicioTickets / dbo.CatServicioCorreo que usa
        el filtro, y CodigoTicket en dbo.vw_Dash_ProductividadBase
     S2 servicios habilitados (el catalogo del selector)
     S3 tickets resueltos en 30 dias con / sin servicio, y lo que tarda el
        predicado EXISTS (SET STATISTICS TIME)
   ========================================================================= */
SET NOCOUNT ON;
SELECT Servidor = @@SERVERNAME, Base = DB_NAME(), Version = CONVERT(nvarchar(200), SERVERPROPERTY('ProductVersion')),
       Usuario = SUSER_SNAME(), Ahora = SYSDATETIME();

/* R1 */
SELECT R1 = 'columnas', c.name, Tipo = TYPE_NAME(c.user_type_id), c.max_length, c.is_nullable, c.collation_name
FROM sys.columns AS c
WHERE c.object_id = OBJECT_ID(N'dbo.Problem', N'U')
  AND (c.name LIKE N'%RCA%' OR c.name LIKE N'%Explic%' OR c.name LIKE N'%Motivo%')
ORDER BY c.column_id;

/* R2: la grafia exacta importa (Si, SI, Sí, ' Si'): sql/66 escribe 'Si' / 'No'. */
SELECT R2 = 'todas', RCA = ISNULL(RCA, N'<NULL>'), Largo = LEN(RCA), Bytes = CONVERT(varbinary(100), RCA), Filas = COUNT(*)
FROM dbo.Problem GROUP BY RCA ORDER BY Filas DESC;
SELECT R2b = 'PRB vigentes', RCA = ISNULL(RCA, N'<NULL>'), Filas = COUNT(*)
FROM dbo.Problem WHERE UPPER(LTRIM(RTRIM(Prefijo))) = N'PRB' AND VigenteEnOrigen = 1
GROUP BY RCA ORDER BY Filas DESC;

/* R3 */
SELECT R3 = 'Estado de PRB', Estado = ISNULL(Estado, N'<NULL>'),
       CerradoSegun66 = CASE WHEN LTRIM(RTRIM(ISNULL(Estado, N''))) COLLATE Latin1_General_CI_AI = N'Cerrado' COLLATE Latin1_General_CI_AI THEN 1 ELSE 0 END,
       Vigentes = SUM(CASE WHEN VigenteEnOrigen = 1 THEN 1 ELSE 0 END), Filas = COUNT(*)
FROM dbo.Problem WHERE UPPER(LTRIM(RTRIM(Prefijo))) = N'PRB'
GROUP BY Estado ORDER BY Filas DESC;

/* R4 */
SELECT R4 = 'triggers', t.name, t.is_disabled, t.is_instead_of_trigger
FROM sys.triggers AS t WHERE t.parent_id = OBJECT_ID(N'dbo.Problem', N'U');
SELECT R4b = 'schemabinding', Objeto = OBJECT_SCHEMA_NAME(m.object_id) + N'.' + OBJECT_NAME(m.object_id)
FROM sys.sql_expression_dependencies AS d
JOIN sys.sql_modules AS m ON m.object_id = d.referencing_id
WHERE d.referenced_id = OBJECT_ID(N'dbo.Problem', N'U') AND m.is_schema_bound = 1;

/* R5 */
SELECT R5 = 'piezas',
       RCA_Explicacion = CASE WHEN COL_LENGTH(N'dbo.Problem', N'RCA_Explicacion') IS NULL THEN 0 ELSE 1 END,
       GuardarRca = CASE WHEN OBJECT_ID(N'adm.usp_Problem_GuardarRca', N'P') IS NULL THEN 0 ELSE 1 END,
       Sello23 = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'adm.IniciativaProtegida', N'U')
                  AND name IN (N'UltimoCambioUtc', N'UltimoCambioUsuario')),
       AprobarYCrear = CASE WHEN OBJECT_ID(N'adm.usp_SolicitudIniciativa_AprobarYCrear', N'P') IS NULL THEN 0 ELSE 1 END,
       HashCrear = CONVERT(varchar(70), HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
                       OBJECT_DEFINITION(OBJECT_ID(N'adm.usp_GestionAdmin_Crear', N'P')),
                       N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')), 1);

/* R6 */
SELECT R6 = 'permisos', Principal = USER_NAME(p.grantee_principal_id), p.class_desc,
       Objeto = CASE p.class WHEN 3 THEN SCHEMA_NAME(p.major_id) ELSE OBJECT_SCHEMA_NAME(p.major_id) + N'.' + OBJECT_NAME(p.major_id) END,
       p.permission_name, p.state_desc
FROM sys.database_permissions AS p
WHERE p.grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD')
  AND ((p.class = 3 AND p.major_id = SCHEMA_ID(N'adm'))
       OR (p.class = 1 AND p.major_id IN (OBJECT_ID(N'dbo.Problem'), OBJECT_ID(N'adm.IniciativaProtegida'))));

/* S1 */
SELECT S1 = 'columnas', Objeto = OBJECT_SCHEMA_NAME(c.object_id) + N'.' + OBJECT_NAME(c.object_id), c.name, Tipo = TYPE_NAME(c.user_type_id), c.max_length
FROM sys.columns AS c
WHERE (c.object_id = OBJECT_ID(N'dbo.vw_ServicioTickets') AND c.name IN (N'CodigoTicket', N'Servicio'))
   OR (c.object_id = OBJECT_ID(N'dbo.CatServicioCorreo') AND c.name IN (N'Servicio', N'Descripcion', N'Habilitado'))
   OR (c.object_id = OBJECT_ID(N'dbo.vw_Dash_ProductividadBase') AND c.name IN (N'CodigoTicket', N'Categoria'));

/* S2 */
SELECT S2 = 'servicios habilitados', Servicio, Descripcion
FROM dbo.CatServicioCorreo WHERE Habilitado = 1 ORDER BY Descripcion, Servicio;

/* S3: los ultimos 30 dias, como el SLOT 0 del tablero. */
DECLARE @fin date = CONVERT(date, DATEADD(DAY, -1, DATEADD(HOUR, -6, SYSUTCDATETIME())));
DECLARE @ini date = DATEADD(DAY, -30, @fin);
/* Sin subconsulta dentro de un agregado: QA da Msg 130 con SUM(CASE WHEN EXISTS ...)
   aun desde una tabla derivada. DISTINCT evita contar dos veces un ticket con
   varios servicios. */
SELECT S3 = 'resueltos 30 dias', Total = COUNT(*), ConServicio = COUNT(st.CodigoTicket)
FROM dbo.vw_Dash_ProductividadBase AS b
LEFT JOIN (SELECT DISTINCT CodigoTicket FROM dbo.vw_ServicioTickets) AS st ON st.CodigoTicket = b.CodigoTicket
WHERE b.FechaFirmaSolucion >= @ini AND b.FechaFirmaSolucion < DATEADD(DAY, 1, @fin);

DECLARE @uno nvarchar(100) = (SELECT TOP (1) Servicio FROM dbo.CatServicioCorreo WHERE Habilitado = 1 ORDER BY Servicio);
SET STATISTICS TIME ON;
SELECT S3b = 'KPI con un servicio', Servicio = @uno, Tickets = COUNT(*)
FROM dbo.vw_Dash_ProductividadBase AS b
WHERE b.FechaFirmaSolucion >= @ini AND b.FechaFirmaSolucion < DATEADD(DAY, 1, @fin)
  AND EXISTS (SELECT 1 FROM dbo.vw_ServicioTickets AS st
              WHERE st.CodigoTicket = b.CodigoTicket AND LTRIM(RTRIM(st.Servicio)) IN (@uno));
SET STATISTICS TIME OFF;
