/* =========================================================================
   sql/53_autorizacion_central_rollback.sql - deshace sql/53.

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.

   ORDEN: 54R antes que este (54 hace que inc lea las tablas de 53). Se niega
   si algun objeto fuera de sql/53 depende de los de 53.

   QUE HACE (una transaccion)
     Quita el trigger dbo.tr_UsuariosAdmin_AccesoCentral y las 5 tablas,
     3 funciones, 8 procedimientos y 2 tipos de 53, y regresa
     dbo.UsuariosAdmin.Acceso a NOT NULL si 53 lo cambio. Sin el trigger,
     Acceso vuelve a editarse a mano como antes de 53.
     Acceso conserva lo que el modelo central escribio (ADM/MOD por cuenta):
     Iniciativas sigue igual que justo antes del rollback.

   LO QUE SE PIERDE Y POR ESO PIDE CONFIRMACION EXPLICITA
     - Bitacora central: si tiene eventos que no son de la siembra (cambios
       hechos en el sitio) se niega, salvo con
         EXEC sys.sp_set_session_context N'rollback53_bitacora', N'DESCARTAR';
       Exportar adm.UsuarioModuloRolEvento antes.
     - Filas del directorio con Acceso NULL (cuentas sin rol de Iniciativas,
       o a las que se les quito): NOT NULL no las admite. Se niega, salvo con
         EXEC sys.sp_set_session_context N'rollback53_sin_acceso', N'BORRAR';
       que las borra (hoy no dan acceso a nada; se pierden nombre y correo).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'53R';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'53R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 53 SIN APROBAR: declara aprobar_migracion = 53R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @nombres TABLE (Nombre sysname PRIMARY KEY);
INSERT @nombres VALUES (N'Modulo'), (N'RolModulo'), (N'UsuarioRolGlobal'), (N'UsuarioModuloRol'), (N'UsuarioModuloRolEvento'),
    (N'tvf_Autorizacion_Cuenta'), (N'tvf_Autorizacion_Vigente'), (N'tvf_Autorizacion_AccesoDerivado'), (N'usp_Autorizacion_Cuenta'), (N'usp_Autorizacion_Catalogo'),
    (N'usp_Autorizacion_Listar'), (N'usp_Autorizacion_Historial'), (N'usp_Autorizacion_Asignar'), (N'usp_Autorizacion_Global'),
    (N'usp_Autorizacion_Inicializar'), (N'usp_Autorizacion_SincronizarAcceso');
DECLARE @hay int = (SELECT COUNT(*) FROM sys.objects AS o JOIN @nombres AS n ON n.Nombre = o.name WHERE o.schema_id = SCHEMA_ID(N'adm'))
                 + (SELECT COUNT(*) FROM sys.types WHERE schema_id = SCHEMA_ID(N'adm')
                    AND name IN (N'CodigoAutorizacionTipo', N'AsignacionAutorizacionTipo'));
-- Objetos ajenos a 53 que leen sus tablas o funciones (p. ej. inc.tvf_Acceso de 54).
-- El trigger de dbo.UsuariosAdmin es de 53: no cuenta.
DECLARE @trigger int = ISNULL(OBJECT_ID(N'dbo.tr_UsuariosAdmin_AccesoCentral', N'TR'), 0);
DECLARE @dependientes int = (SELECT COUNT(*) FROM sys.sql_expression_dependencies AS d
                             JOIN sys.objects AS r ON r.object_id = d.referenced_id
                             JOIN @nombres AS n ON n.Nombre = r.name
                             WHERE r.schema_id = SCHEMA_ID(N'adm') AND d.referencing_id <> @trigger
                               AND NOT EXISTS (SELECT 1 FROM sys.objects AS o
                                               LEFT JOIN sys.objects AS padre ON padre.object_id = o.parent_object_id
                                               JOIN @nombres AS m ON m.Nombre = ISNULL(padre.name, o.name)
                                               WHERE o.object_id = d.referencing_id AND ISNULL(padre.schema_id, o.schema_id) = SCHEMA_ID(N'adm')));
DECLARE @bitacora int = 0, @sinAcceso int = 0;
IF OBJECT_ID(N'adm.UsuarioModuloRolEvento', N'U') IS NOT NULL
    EXEC sys.sp_executesql N'SELECT @n = COUNT(*) FROM adm.UsuarioModuloRolEvento WHERE Evento <> ''MIGRACION''', N'@n int OUTPUT', @n = @bitacora OUTPUT;
DECLARE @eraNotNull bit = CASE WHEN EXISTS (SELECT 1 FROM sys.extended_properties
                                            WHERE major_id = OBJECT_ID(N'dbo.UsuariosAdmin') AND name = N'migracion53_acceso_era_not_null')
                               THEN 1 ELSE 0 END;
IF @eraNotNull = 1
    SELECT @sinAcceso = COUNT(*) FROM dbo.UsuariosAdmin WITH (UPDLOCK, HOLDLOCK) WHERE Acceso IS NULL;
IF @hay <> 18 OR @trigger = 0 OR @dependientes > 0
   OR (@bitacora > 0 AND ISNULL(CONVERT(nvarchar(20), SESSION_CONTEXT(N'rollback53_bitacora')), N'') <> N'DESCARTAR')
   OR (@sinAcceso > 0 AND ISNULL(CONVERT(nvarchar(20), SESSION_CONTEXT(N'rollback53_sin_acceso')), N'') <> N'BORRAR')
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @hay <> 18 OR @trigger = 0
        RAISERROR (N'Rollback 53: hay %d de 18 objetos de sql/53, o falta su trigger (no aplicada o a medias). No se toca nada.', 16, 1, @hay);
    ELSE IF @dependientes > 0
        RAISERROR (N'Rollback 53: %d referencias de otros objetos (sql/54?) a los de 53. Corre antes 54R. No se toca nada.', 16, 1, @dependientes);
    ELSE IF @bitacora > 0 AND ISNULL(CONVERT(nvarchar(20), SESSION_CONTEXT(N'rollback53_bitacora')), N'') <> N'DESCARTAR'
        RAISERROR (N'Rollback 53: la bitacora central tiene %d eventos del sitio. Exportala y declara rollback53_bitacora = DESCARTAR. No se toca nada.', 16, 1, @bitacora);
    ELSE
        RAISERROR (N'Rollback 53: %d filas de dbo.UsuariosAdmin con Acceso NULL. Revisalas y declara rollback53_sin_acceso = BORRAR. No se toca nada.', 16, 1, @sinAcceso);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 53: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
DROP TRIGGER dbo.tr_UsuariosAdmin_AccesoCentral;
DROP PROCEDURE adm.usp_Autorizacion_Inicializar;
DROP PROCEDURE adm.usp_Autorizacion_Global;
DROP PROCEDURE adm.usp_Autorizacion_Asignar;
DROP PROCEDURE adm.usp_Autorizacion_Historial;
DROP PROCEDURE adm.usp_Autorizacion_Listar;
DROP PROCEDURE adm.usp_Autorizacion_SincronizarAcceso;
DROP PROCEDURE adm.usp_Autorizacion_Catalogo;
DROP PROCEDURE adm.usp_Autorizacion_Cuenta;
DROP FUNCTION adm.tvf_Autorizacion_AccesoDerivado;
DROP FUNCTION adm.tvf_Autorizacion_Vigente;
DROP FUNCTION adm.tvf_Autorizacion_Cuenta;
DROP TYPE adm.AsignacionAutorizacionTipo;
DROP TYPE adm.CodigoAutorizacionTipo;
DROP TABLE adm.UsuarioModuloRolEvento;
DROP TABLE adm.UsuarioModuloRol;
DROP TABLE adm.UsuarioRolGlobal;
DROP TABLE adm.RolModulo;
DROP TABLE adm.Modulo;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 53: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF EXISTS (SELECT 1 FROM sys.extended_properties WHERE major_id = OBJECT_ID(N'dbo.UsuariosAdmin') AND name = N'migracion53_acceso_era_not_null')
BEGIN
    DELETE dbo.UsuariosAdmin WHERE Acceso IS NULL;
    DECLARE @tipo nvarchar(200);
    SELECT @tipo = QUOTENAME(TYPE_NAME(c.system_type_id)) + N'(' + CASE WHEN c.max_length = -1 THEN N'max'
                    ELSE CONVERT(nvarchar(10), c.max_length / CASE WHEN TYPE_NAME(c.system_type_id) LIKE N'n%' THEN 2 ELSE 1 END) END + N')'
                   + ISNULL(N' COLLATE ' + c.collation_name, N'')
    FROM sys.columns AS c WHERE c.object_id = OBJECT_ID(N'dbo.UsuariosAdmin', N'U') AND c.name = N'Acceso';
    EXEC (N'ALTER TABLE dbo.UsuariosAdmin ALTER COLUMN Acceso ' + @tipo + N' NOT NULL;');
    EXEC sys.sp_dropextendedproperty @name = N'migracion53_acceso_era_not_null',
         @level0type = N'SCHEMA', @level0name = N'dbo', @level1type = N'TABLE', @level1name = N'UsuariosAdmin',
         @level2type = N'COLUMN', @level2name = N'Acceso';
END;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 53: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF NOT EXISTS (SELECT 1 FROM sys.objects WHERE schema_id = SCHEMA_ID(N'adm')
               AND name IN (N'Modulo', N'RolModulo', N'UsuarioRolGlobal', N'UsuarioModuloRol', N'UsuarioModuloRolEvento',
                            N'tvf_Autorizacion_Cuenta', N'tvf_Autorizacion_Vigente', N'tvf_Autorizacion_AccesoDerivado', N'usp_Autorizacion_Cuenta',
                            N'usp_Autorizacion_Catalogo', N'usp_Autorizacion_Listar', N'usp_Autorizacion_Historial',
                            N'usp_Autorizacion_Asignar', N'usp_Autorizacion_Global', N'usp_Autorizacion_Inicializar',
                            N'usp_Autorizacion_SincronizarAcceso'))
   AND OBJECT_ID(N'dbo.tr_UsuariosAdmin_AccesoCentral', N'TR') IS NULL
   AND NOT EXISTS (SELECT 1 FROM sys.types WHERE schema_id = SCHEMA_ID(N'adm') AND name IN (N'CodigoAutorizacionTipo', N'AsignacionAutorizacionTipo'))
   AND NOT EXISTS (SELECT 1 FROM sys.extended_properties WHERE major_id = OBJECT_ID(N'dbo.UsuariosAdmin') AND name = N'migracion53_acceso_era_not_null')
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Rollback53 = N'53', Resultado = 'DESHECHA',
           AccesoNulo = CONVERT(bit, COLUMNPROPERTY(OBJECT_ID(N'dbo.UsuariosAdmin'), N'Acceso', N'AllowsNull'));
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 53: no quedo limpio; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
-- Red de seguridad: corre aunque un lote anterior haya activado NOEXEC.
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
EXEC sys.sp_set_session_context N'rollback53_bitacora', NULL;
EXEC sys.sp_set_session_context N'rollback53_sin_acceso', NULL;
GO
