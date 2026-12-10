/* =========================================================================
   sql/diag/diag_66b_filtro_servicio.sql - SOLO LECTURA. Correr en QA
   (Tickets_Proactivanet). Solo SELECT; lo unico que crea es una tabla
   temporal #b en tempdb, que se borra al cerrar la sesion.

   Por que: el filtro de Servicio del tablero de SLA usa
   EXISTS (... dbo.vw_ServicioTickets ...) y en QA tarda 7.6 s por consulta
   (la vista sola, 296 s): su JOIN llama dbo.fn_RutaServicio por cada ticket
   de vw_Tickets y no puede usar indice. La propuesta es resolver el
   servicio desde b.Categoria del propio KPI, con la MISMA regla de prefijos
   que la vista, sobre los tickets del periodo nada mas.

     F1 equivalencia por servicio, 30 dias: tickets segun la vista contra
        tickets segun la categoria. Esperado: SoloVista = 0 y SoloNuevo = 0
        en todos. Esta seccion SI es lenta (recorre la vista; ~2 min).
     F2 tiempo del predicado nuevo con un servicio (SET STATISTICS TIME),
        comparable con T3 = 7.6 s.
     F3 permisos de PROACTIVANETAD sobre lo que el predicado nuevo lee
        directo (antes lo cubria el SELECT sobre la vista).
   ========================================================================= */
SET NOCOUNT ON;
DECLARE @fin date = CONVERT(date, DATEADD(DAY, -1, DATEADD(HOUR, -6, SYSUTCDATETIME())));
DECLARE @ini date = DATEADD(DAY, -30, @fin);

IF OBJECT_ID(N'tempdb..#b') IS NOT NULL DROP TABLE #b;
SELECT b.CodigoTicket, b.Categoria
INTO #b
FROM dbo.vw_Dash_ProductividadBase AS b
WHERE b.FechaFirmaSolucion >= @ini AND b.FechaFirmaSolucion < DATEADD(DAY, 1, @fin);

/* F1. La regla de la vista, copiada tal cual: la ruta ES el prefijo o
   cuelga de el (LEN(prefijo + '|') evita que LEN ignore espacios finales). */
;WITH Vista AS (
    SELECT DISTINCT b.CodigoTicket, Servicio = LTRIM(RTRIM(st.Servicio))
    FROM #b AS b
    JOIN dbo.vw_ServicioTickets AS st ON st.CodigoTicket = b.CodigoTicket
), Nuevo AS (
    SELECT DISTINCT b.CodigoTicket, Servicio = LTRIM(RTRIM(s.Servicio))
    FROM #b AS b
    CROSS APPLY (SELECT Ruta = dbo.fn_RutaServicio(b.Categoria)) AS r
    JOIN dbo.CatServicioCategoria AS sc
      ON r.Ruta = sc.PrefijoCategoria
      OR LEFT(r.Ruta, LEN(sc.PrefijoCategoria + N'|')) = sc.PrefijoCategoria + N'/'
    JOIN dbo.CatServicioCorreo AS s ON s.Servicio = sc.Servicio AND s.Habilitado = 1
)
SELECT F1 = 'equivalencia', Servicio = COALESCE(v.Servicio, n.Servicio),
       Vista     = COUNT(v.CodigoTicket),
       Nuevo     = COUNT(n.CodigoTicket),
       SoloVista = SUM(CASE WHEN n.CodigoTicket IS NULL THEN 1 ELSE 0 END),
       SoloNuevo = SUM(CASE WHEN v.CodigoTicket IS NULL THEN 1 ELSE 0 END)
FROM Vista AS v
FULL JOIN Nuevo AS n ON n.CodigoTicket = v.CodigoTicket AND n.Servicio = v.Servicio
GROUP BY COALESCE(v.Servicio, n.Servicio)
ORDER BY COUNT(*) - COUNT(v.CodigoTicket) + COUNT(*) - COUNT(n.CodigoTicket) DESC, Servicio;

/* F2. Igual que T3, pero con el predicado nuevo. */
DECLARE @uno nvarchar(100) = N'ABA';
SET STATISTICS TIME ON;
SELECT F2 = 'KPI con un servicio, predicado nuevo', Servicio = @uno, Tickets = COUNT(*)
FROM dbo.vw_Dash_ProductividadBase AS b
WHERE b.FechaFirmaSolucion >= @ini AND b.FechaFirmaSolucion < DATEADD(DAY, 1, @fin)
  AND EXISTS (SELECT 1
              FROM (SELECT Ruta = dbo.fn_RutaServicio(b.Categoria)) AS r
              JOIN dbo.CatServicioCategoria AS sc
                ON r.Ruta = sc.PrefijoCategoria
                OR LEFT(r.Ruta, LEN(sc.PrefijoCategoria + N'|')) = sc.PrefijoCategoria + N'/'
              JOIN dbo.CatServicioCorreo AS s ON s.Servicio = sc.Servicio AND s.Habilitado = 1
              WHERE LTRIM(RTRIM(s.Servicio)) IN (@uno));
SET STATISTICS TIME OFF;

/* F3. Como PROACTIVANETAD. Si EXECUTE AS falla (sin permiso de
   suplantar), se listan sus permisos explicitos y sus roles. */
BEGIN TRY
    EXECUTE AS USER = N'PROACTIVANETAD';
    SELECT F3 = 'como PROACTIVANETAD',
           RutaServicio      = HAS_PERMS_BY_NAME(N'dbo.fn_RutaServicio', N'OBJECT', N'EXECUTE'),
           ServicioCategoria = HAS_PERMS_BY_NAME(N'dbo.CatServicioCategoria', N'OBJECT', N'SELECT'),
           ServicioCorreo    = HAS_PERMS_BY_NAME(N'dbo.CatServicioCorreo', N'OBJECT', N'SELECT'),
           VistaServicios    = HAS_PERMS_BY_NAME(N'dbo.vw_ServicioTickets', N'OBJECT', N'SELECT');
    REVERT;
END TRY
BEGIN CATCH
    IF USER_NAME() = N'PROACTIVANETAD' REVERT;
    SELECT F3 = 'EXECUTE AS fallo', Error = ERROR_NUMBER(), Mensaje = ERROR_MESSAGE();
    SELECT F3b = 'permisos explicitos', Objeto = COALESCE(OBJECT_SCHEMA_NAME(p.major_id) + N'.' + OBJECT_NAME(p.major_id), SCHEMA_NAME(p.major_id)),
           p.class_desc, p.permission_name, p.state_desc
    FROM sys.database_permissions AS p
    WHERE p.grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD')
      AND ((p.class = 1 AND p.major_id IN (OBJECT_ID(N'dbo.fn_RutaServicio'), OBJECT_ID(N'dbo.CatServicioCategoria'),
                                           OBJECT_ID(N'dbo.CatServicioCorreo'), OBJECT_ID(N'dbo.vw_ServicioTickets')))
           OR (p.class = 3 AND p.major_id = SCHEMA_ID(N'dbo')) OR p.class = 0);
    SELECT F3c = 'roles', Rol = r.name
    FROM sys.database_role_members AS m JOIN sys.database_principals AS r ON r.principal_id = m.role_principal_id
    WHERE m.member_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD');
END CATCH;

DROP TABLE #b;
