/* =========================================================================
   sql/65_incidentes_roles_iniciales.sql - alta de los roles de Gestion de
   incidentes para el equipo, el lider y los supervisores.

   ESTADO: PROPUESTA. NO EJECUTADA. Solo en LocalDB desechable
   (IncidentesRolesInicialesSqlLocalDbSmoke).

   Llama a adm.usp_Autorizacion_Asignar, lo mismo que la pantalla «Roles del
   modulo»: mismas validaciones, bitacora (adm.UsuarioModuloRolEvento, con el
   motivo) y alta en el directorio (dbo.UsuariosAdmin) si la cuenta no esta.
   No escribe en las tablas a mano.

   ANTES DE CORRER
     - Cuentas verificadas en el directorio de Windows
       (docs/INCIDENTES_DESPLIEGUE_62_63.md §Cuentas). Una cuenta mal escrita
       NO da error: se da de alta una cuenta que nadie usa.
     - @Actor = un ADM global distinto de las nueve cuentas.
     - Requiere sql/63 (rol SUPERVISOR).
     - Con una sola asignacion SUPERVISOR, 63R ya no corre.

   Todo o nada: si una cuenta falla, no queda ninguna. Una cuenta que ya tiene
   exactamente esos roles se salta (se puede correr dos veces). Una que tiene
   otro rol en INCIDENTES se cambia al de la lista.

   REGRESO: en la pantalla de roles, desactivar a cada uno (queda en la
   bitacora). El alta en el directorio se conserva.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'65';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'65'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Script 65 SIN APROBAR: declara aprobar_migracion = 65 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
SET NOCOUNT ON;

DECLARE @Actor  nvarchar(256) = N'SORIANA\T_ANDRESVR';
DECLARE @Motivo nvarchar(500) = N'Alta inicial de Gestion de incidentes: lider, equipo de Incidentes y supervisores.';

-- Cuentas segun el correo; CAMBIAR por las que devuelva la verificacion.
-- VeRestringidos del lider: propuesto (ve incidentes de seguridad).
DECLARE @gente TABLE (Usuario nvarchar(256) PRIMARY KEY, Correo nvarchar(255) NOT NULL, Rol varchar(30) NOT NULL, VeRestringidos bit NOT NULL);
INSERT @gente VALUES
    (N'SORIANA\t_gustavona',  N't_gustavona@soriana.com',  'ADMIN',       1),
    (N'SORIANA\t_mariajl',    N't_mariajl@soriana.com',    'COORDINADOR', 0),
    (N'SORIANA\t_karenvc',    N't_karenvc@soriana.com',    'COORDINADOR', 0),
    (N'SORIANA\t_genovevarm', N't_genovevarm@soriana.com', 'COORDINADOR', 0),
    (N'SORIANA\t_angeloi',    N't_angeloi@soriana.com',    'COORDINADOR', 0),
    (N'SORIANA\t_koraymarg',  N't_koraymarg@soriana.com',  'COORDINADOR', 0),
    (N'SORIANA\t_jorgeah',    N't_jorgeah@soriana.com',    'SUPERVISOR',  0),
    (N'SORIANA\t_miltonsv',   N't_miltonsv@soriana.com',   'SUPERVISOR',  0),
    (N'SORIANA\t_dulcega',    N't_dulcega@soriana.com',    'SUPERVISOR',  0);

IF NOT EXISTS (SELECT 1 FROM adm.RolModulo AS r JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
               WHERE m.Codigo = 'INCIDENTES' AND r.Codigo = 'SUPERVISOR' AND r.Activo = 1)
   OR NOT EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Vigente(@Actor) WHERE Ambito = 'GLOBAL')
   OR EXISTS (SELECT 1 FROM @gente AS g JOIN adm.tvf_Autorizacion_Cuenta(@Actor) AS a ON 1 = 1
              CROSS APPLY adm.tvf_Autorizacion_Cuenta(g.Usuario) AS u WHERE u.Cuenta = a.Cuenta)
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Script 65: falta sql/63, @Actor no es ADM global o esta en la lista. No se toca nada.', 16, 1);
    RETURN;
END;

BEGIN TRY
BEGIN TRAN;
DECLARE @resultado TABLE (Usuario nvarchar(256), Rol varchar(30), VeRestringidos bit, Accion varchar(10));
DECLARE @u nvarchar(256), @c nvarchar(255), @rol varchar(30), @ve bit, @cuenta nvarchar(256), @ver binary(8), @nueva binary(8);
DECLARE gente CURSOR LOCAL FAST_FORWARD FOR SELECT Usuario, Correo, Rol, VeRestringidos FROM @gente;
OPEN gente;
FETCH NEXT FROM gente INTO @u, @c, @rol, @ve;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @cuenta = (SELECT Cuenta FROM adm.tvf_Autorizacion_Cuenta(@u));
    DECLARE @mod adm.CodigoAutorizacionTipo, @roles adm.AsignacionAutorizacionTipo;
    DELETE @mod; DELETE @roles;
    INSERT @mod VALUES ('INCIDENTES');
    INSERT @roles VALUES ('INCIDENTES', @rol);
    IF @ve = 1 INSERT @roles VALUES ('INCIDENTES', 'VER_RESTRINGIDOS');

    -- La version que el procedimiento compara: la de la pantalla al abrirla.
    SET @ver = (SELECT MAX(CONVERT(binary(8), a.Version)) FROM adm.UsuarioModuloRol AS a
                JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
                JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
                WHERE m.Codigo = 'INCIDENTES' AND a.Usuario = @cuenta);

    IF NOT EXISTS (SELECT r.Codigo FROM adm.UsuarioModuloRol AS a
                   JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
                   JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
                   WHERE m.Codigo = 'INCIDENTES' AND a.Usuario = @cuenta AND a.Activo = 1
                   EXCEPT SELECT Rol FROM @roles)
       AND NOT EXISTS (SELECT Rol FROM @roles
                       EXCEPT SELECT r.Codigo FROM adm.UsuarioModuloRol AS a
                       JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
                       JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
                       WHERE m.Codigo = 'INCIDENTES' AND a.Usuario = @cuenta AND a.Activo = 1)
        INSERT @resultado VALUES (@cuenta, @rol, @ve, 'YA ESTABA');
    ELSE
    BEGIN
        EXEC adm.usp_Autorizacion_Asignar @Actor = @Actor, @Usuario = @u, @Nombre = NULL, @Correo = @c, @Motivo = @Motivo,
             @Modulos = @mod, @Roles = @roles, @Version = @ver, @VersionNueva = @nueva OUTPUT;
        INSERT @resultado VALUES (@cuenta, @rol, @ve, CASE WHEN @ver IS NULL THEN 'ALTA' ELSE 'CAMBIO' END);
    END;
    FETCH NEXT FROM gente INTO @u, @c, @rol, @ve;
END;
CLOSE gente; DEALLOCATE gente;
COMMIT;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    DECLARE @err nvarchar(2048) = N'Script 65: ' + ISNULL(@u, N'') + N' fallo (' + CONVERT(nvarchar(10), ERROR_NUMBER()) + N': '
                                + ERROR_MESSAGE() + N'). ROLLBACK de todo: no quedo ninguna cuenta.';
    THROW 50000, @err, 1;
END CATCH;
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;

-- Lo que el sitio leera para cada cuenta.
SELECT r.Usuario, r.Accion, Pedido = r.Rol, PedidoVe = r.VeRestringidos, EnSitio = a.Rol, VeEnSitio = a.VeRestringidos
FROM @resultado AS r OUTER APPLY inc.tvf_Acceso(r.Usuario) AS a
ORDER BY CASE r.Rol WHEN 'ADMIN' THEN 1 WHEN 'COORDINADOR' THEN 2 ELSE 3 END, r.Usuario;
GO
SET NOEXEC OFF;
GO
