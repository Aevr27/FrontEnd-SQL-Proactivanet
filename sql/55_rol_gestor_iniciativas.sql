/* =========================================================================
   sql/55_rol_gestor_iniciativas.sql - codigo del rol de gestor de iniciativas en espanol.
                                    ROLLBACK: 55_rol_gestor_iniciativas_rollback.sql
   Codigos de rol en espanol: INICIATIVAS.INITIATIVE_HANDLER -> GESTOR
   (gestor de iniciativas: quien registra iniciativas a nombre de los PO/SO;
   hoy Acceso = MOD). Los demas codigos ya estaban en espanol. sql/53 ya
   esta aplicada en QA y no se edita: este es el cambio encima.

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.
   Requiere sql/53. Independiente de 54.

   QUE HACE (una transaccion)
     - adm.RolModulo: el codigo INICIATIVAS.INITIATIVE_HANDLER pasa a GESTOR. Las
       asignaciones apuntan a IdRolModulo, asi que nadie gana ni pierde.
     - adm.tvf_Autorizacion_AccesoDerivado: la misma funcion de sql/53 con el
       codigo nuevo. Va en la MISMA transaccion: si el codigo y la funcion no
       coinciden, el puente derivaria NULL para los gestores y el trigger de
       dbo.UsuariosAdmin rechazaria su siguiente sincronizacion.
     - La bitacora (adm.UsuarioModuloRolEvento) no se reescribe: solo crece.
       Sus eventos anteriores conservan el codigo INITIATIVE_HANDLER.

   POSTCONDICION: para cada cuenta del directorio, lo derivado = Acceso (el
   rol de Iniciativas no cambia para nadie); el codigo viejo ya no existe.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'55';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'55'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 55_rol_gestor_iniciativas.sql: SIN APROBAR.', 16, 1);
    SET NOEXEC ON;
END;
GO
-- Sin sql/53 las tablas no existen: se para antes de compilar lo demas.
IF OBJECT_ID(N'dbo.tr_UsuariosAdmin_AccesoCentral', N'TR') IS NULL OR OBJECT_ID(N'adm.RolModulo', N'U') IS NULL
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 55_rol_gestor_iniciativas.sql: sql/53 no esta aplicada. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @def nvarchar(max) = OBJECT_DEFINITION(OBJECT_ID(N'adm.tvf_Autorizacion_AccesoDerivado'));
IF OBJECT_ID(N'dbo.tr_UsuariosAdmin_AccesoCentral', N'TR') IS NULL
   OR NOT EXISTS (SELECT 1 FROM adm.RolModulo AS r WITH (UPDLOCK, HOLDLOCK) JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
                  WHERE m.Codigo = 'INICIATIVAS' AND r.Codigo = 'INITIATIVE_HANDLER')
   OR EXISTS (SELECT 1 FROM adm.RolModulo AS r JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
              WHERE m.Codigo = 'INICIATIVAS' AND r.Codigo = 'GESTOR')
   OR @def IS NULL OR CHARINDEX(N'''INITIATIVE_HANDLER''', @def) = 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 55_rol_gestor_iniciativas.sql: falta sql/53, o el rol INICIATIVAS.INITIATIVE_HANDLER no existe, o ya existe GESTOR, o la funcion derivada no es la esperada. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 55_rol_gestor_iniciativas.sql: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
UPDATE r SET Codigo = 'GESTOR', ModificadoPor = ISNULL(NULLIF(ORIGINAL_LOGIN(), N''), N'(login desconocido)'), ModificadoUtc = SYSUTCDATETIME()
FROM adm.RolModulo AS r JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
WHERE m.Codigo = 'INICIATIVAS' AND r.Codigo = 'INITIATIVE_HANDLER';
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 55_rol_gestor_iniciativas.sql: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER FUNCTION adm.tvf_Autorizacion_AccesoDerivado (@Cuenta nvarchar(256))
RETURNS TABLE
AS
RETURN
    SELECT Acceso = CONVERT(nvarchar(3),
           CASE WHEN EXISTS (SELECT 1 FROM adm.UsuarioRolGlobal WHERE Usuario = @Cuenta AND Rol = 'ADM' AND Activo = 1)
                  OR EXISTS (SELECT 1 FROM adm.UsuarioModuloRol AS a
                             JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo AND r.Activo = 1
                             JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
                             WHERE a.Usuario = @Cuenta AND a.Activo = 1 AND m.Codigo = 'INICIATIVAS' AND r.Codigo = 'ADMIN') THEN N'ADM'
                WHEN EXISTS (SELECT 1 FROM adm.UsuarioModuloRol AS a
                             JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo AND r.Activo = 1
                             JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
                             WHERE a.Usuario = @Cuenta AND a.Activo = 1 AND m.Codigo = 'INICIATIVAS' AND r.Codigo = 'GESTOR') THEN N'MOD'
           END);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 55_rol_gestor_iniciativas.sql: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Rol efectivo por cuenta (regla de RolAdmin.Resolver sobre todas sus filas).
DECLARE @dif int = (SELECT COUNT(*)
                    FROM (SELECT Clave = UPPER(LTRIM(RTRIM(u.Usuario))), F = COUNT(*),
                                 A = SUM(CASE WHEN UPPER(LTRIM(RTRIM(u.Acceso))) = N'ADM' THEN 1 ELSE 0 END),
                                 M = SUM(CASE WHEN UPPER(LTRIM(RTRIM(u.Acceso))) = N'MOD' THEN 1 ELSE 0 END)
                          FROM dbo.UsuariosAdmin AS u GROUP BY UPPER(LTRIM(RTRIM(u.Usuario)))) AS f
                    OUTER APPLY adm.tvf_Autorizacion_AccesoDerivado(f.Clave) AS x
                    WHERE EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Cuenta(f.Clave))
                      AND ISNULL(x.Acceso, N'-') <> CASE WHEN f.A = f.F THEN N'ADM' WHEN f.A + f.M = f.F THEN N'MOD' ELSE N'-' END);
DECLARE @gestores int = (SELECT COUNT(*) FROM adm.UsuarioModuloRol AS a JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
                         JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
                         WHERE m.Codigo = 'INICIATIVAS' AND r.Codigo = 'GESTOR' AND a.Activo = 1);
IF @dif = 0
   AND NOT EXISTS (SELECT 1 FROM adm.RolModulo WHERE Codigo = 'INITIATIVE_HANDLER')
   AND CHARINDEX(N'''GESTOR''', OBJECT_DEFINITION(OBJECT_ID(N'adm.tvf_Autorizacion_AccesoDerivado'))) > 0
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'55_rol_gestor_iniciativas.sql', Resultado = 'APLICADA', Rol = N'INICIATIVAS.GESTOR', AsignacionesActivas = @gestores;
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 55_rol_gestor_iniciativas.sql: %d cuentas cuyo Acceso ya no coincide con lo derivado; ROLLBACK de todo.', 16, 1, @dif);
END;
GO
SET NOEXEC OFF;
GO
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
GO
