/* =========================================================================
   sql/51_incidentes_permisos.sql - EXECUTE de la cuenta del sitio sobre el
   esquema inc. Va APARTE y DESPUES de sql/51, con su propio OK (51P), como
   sql/22_solicitudes_cambio_permisos.sql.

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.

   QUE HACE
     GRANT EXECUTE ON SCHEMA::inc TO PROACTIVANETAD: los procedimientos y los
     dos tipos tabla (un TVP exige EXECUTE sobre su tipo; el del esquema lo
     cubre). Nada mas: los DENY de lectura y escritura directa ya los puso
     sql/51 y se comprueba que sigan.

   PRECONDICIONES (si falla una, no se toca nada)
     - sql/51 aplicada (esquema inc con sus 21 objetos y 38 DENY).
     - PROACTIVANETAD existe y NO es db_owner: un db_owner puede quitarse
       los DENY, y entonces leeria los restringidos y escribiria la bitacora
       a mano. Si el sitio entra con otra cuenta (Integrated Security, cuenta
       del App Pool), este script no le aplica: hay que adaptarlo a esa
       cuenta con su propio OK (ver SELECT SUSER_SNAME() en DASHBOARD.md §6).

   POSTCONDICION (como PROACTIVANETAD, con EXECUTE AS USER): puede ejecutar
   un procedimiento del modulo y usar el TVP; NO puede ejecutar
   _Inicializar ni leer inc.Incidente ni inc.UsuarioRol.

   ROLLBACK: lo de abajo (comentado), con su propio OK. Deshacer sql/51
   completo (51_incidentes_rollback.sql) tambien lo quita.
       REVOKE EXECUTE ON SCHEMA::inc FROM [PROACTIVANETAD];

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'51P';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'51P'
BEGIN
    RAISERROR (N'Permisos 51 SIN APROBAR: declara aprobar_migracion = 51P en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @pid int = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD');
DECLARE @objetos int = (SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U', 'P', 'IF'));
DECLARE @deny int = (SELECT COUNT(*) FROM sys.database_permissions AS p
                     JOIN sys.objects AS o ON o.object_id = p.major_id
                     WHERE p.grantee_principal_id = @pid AND p.state = 'D' AND p.class = 1
                       AND o.schema_id = SCHEMA_ID(N'inc'));
IF SCHEMA_ID(N'inc') IS NULL OR @objetos <> 21 OR @pid IS NULL OR @deny <> 38
   OR ISNULL(IS_ROLEMEMBER(N'db_owner', N'PROACTIVANETAD'), 0) = 1
BEGIN
    ROLLBACK;
    IF SCHEMA_ID(N'inc') IS NULL OR @objetos <> 21
        RAISERROR (N'Permisos 51: sql/51 no esta aplicada (%d de 21 objetos en inc). No se toca nada.', 16, 1, @objetos);
    ELSE IF @pid IS NULL
        RAISERROR (N'Permisos 51: no existe el usuario PROACTIVANETAD en esta base. No se toca nada.', 16, 1);
    ELSE IF @deny <> 38
        RAISERROR (N'Permisos 51: PROACTIVANETAD tiene %d de 38 DENY sobre inc (alguien los cambio). No se toca nada.', 16, 1, @deny);
    ELSE
        RAISERROR (N'Permisos 51: PROACTIVANETAD es db_owner; podria quitarse los DENY. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Permisos 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
GRANT EXECUTE ON SCHEMA::inc TO [PROACTIVANETAD];
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Permisos 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion: permisos EFECTIVOS de la cuenta del sitio ---------- */
EXECUTE AS USER = N'PROACTIVANETAD';
DECLARE @ejecuta int = HAS_PERMS_BY_NAME(N'inc.usp_Incidente_Listar', N'OBJECT', N'EXECUTE');
DECLARE @tipo int = HAS_PERMS_BY_NAME(N'inc.ClaveTipo', N'TYPE', N'EXECUTE');
DECLARE @inicializa int = HAS_PERMS_BY_NAME(N'inc.usp_UsuarioRol_Inicializar', N'OBJECT', N'EXECUTE');
DECLARE @lee int = HAS_PERMS_BY_NAME(N'inc.Incidente', N'OBJECT', N'SELECT') + HAS_PERMS_BY_NAME(N'inc.UsuarioRol', N'OBJECT', N'SELECT');
DECLARE @escribe int = HAS_PERMS_BY_NAME(N'inc.IncidenteEvento', N'OBJECT', N'INSERT') + HAS_PERMS_BY_NAME(N'inc.UsuarioRol', N'OBJECT', N'UPDATE');
REVERT;
IF @ejecuta = 1 AND @tipo = 1 AND @inicializa = 0 AND @lee = 0 AND @escribe = 0
BEGIN
    COMMIT;
    SELECT Permisos = N'51P', Resultado = 'APLICADOS';
END
ELSE
BEGIN
    ROLLBACK;
    RAISERROR (N'Permisos 51: efectivos inesperados (ejecuta %d, tipo %d, inicializa %d, lee %d, escribe %d); ROLLBACK.', 16, 1,
               @ejecuta, @tipo, @inicializa, @lee, @escribe);
END;
GO
SET NOEXEC OFF;
GO
