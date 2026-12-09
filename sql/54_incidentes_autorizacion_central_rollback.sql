/* =========================================================================
   sql/54_incidentes_autorizacion_central_rollback.sql - deshace sql/54.

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.

   ORDEN: antes que 53R y que 51R.

   QUE HACE (una transaccion)
     1. Escribe en inc.UsuarioRol lo que el modelo central dice HOY de
        INCIDENTES (rol de nivel vigente, VER_RESTRINGIDOS, cuentas nuevas),
        con su evento en inc.UsuarioRolEvento (Detalle 'Rollback 54'): lo que
        se cambio en el sitio despues de 54 no se pierde.
        Cuenta con varios roles de nivel vigentes (no deberia haber): el de
        menor nivel, la misma regla de 54.
     2. Quita las asignaciones centrales de INCIDENTES (54 se puede volver a
        aplicar). La bitacora central se queda: solo crece.
     3. Regresa a la letra de sql/51 inc.tvf_Acceso, inc.usp_Incidente_Detalle
        e inc.usp_UsuarioRol_Listar/_Alta/_Cambiar/_Inicializar.

   QUIEN PIERDE ACCESO
     El ADM global que no tenga rol propio de INCIDENTES deja de entrar a
     Incidentes (como antes de 54). Si no queda ningun ADMIN activo en
     inc.UsuarioRol, el modulo se recupera con inc.usp_UsuarioRol_Inicializar.
     Las filas que 54 agrego al directorio se quedan (Acceso NULL): las
     maneja 53R.

   GUARDA: las 6 definiciones deben ser EXACTAMENTE las que dejo 54.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'54R';
     y el script completo, en UNA sesion.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'54R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 54 SIN APROBAR: declara aprobar_migracion = 54R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_Acceso', N'FUNCTION inc.tvf_Acceso',                  0x36C601E9D705945106EFA88E57C38F0062A491AE54AE4B213BB9D90A63EA729D),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle',       0xE62A4DF415F7EF04329120FACF214D4422023D1248F8A9EE694B989FF6EE6CBD),
    (N'inc.usp_UsuarioRol_Listar', N'PROCEDURE inc.usp_UsuarioRol_Listar',       0x69B7F97108017072729963068721FEA5F6E808CCC21868354D51AD202E0617AD),
    (N'inc.usp_UsuarioRol_Alta', N'PROCEDURE inc.usp_UsuarioRol_Alta',         0x1D27B16948A9CA860F13A102E539DD8294D15786BA5C688465362C11AE0D0AD6),
    (N'inc.usp_UsuarioRol_Cambiar', N'PROCEDURE inc.usp_UsuarioRol_Cambiar',      0x5441980D34F81A015F54617EAF399C6CA4A2DA47F9BA74BA804FB17FD5C30BC3),
    (N'inc.usp_UsuarioRol_Inicializar', N'PROCEDURE inc.usp_UsuarioRol_Inicializar',  0xF1D72728BB051B9B6EC476F5A673A914384BE4BF485261B17BEA64CAB5EF0056);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                     NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                     NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
IF @distintas > 0 OR OBJECT_ID(N'adm.UsuarioModuloRol', N'U') IS NULL
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 54: %d de 6 definiciones de inc no son las de sql/54 (no aplicada o cambiada despues), o falta sql/53. No se toca nada.', 16, 1, @distintas);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 54: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
/* ---------- 1. Estado central de INCIDENTES -> inc.UsuarioRol ---------- */
IF OBJECT_ID(N'tempdb..#central') IS NOT NULL DROP TABLE #central;
SELECT c.Usuario,
       Rol = (SELECT TOP (1) r.Codigo FROM adm.UsuarioModuloRol AS a JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
              WHERE a.Usuario = c.Usuario AND r.IdModulo = m.IdModulo AND r.Nivel IS NOT NULL
              ORDER BY a.Activo DESC, CASE WHEN a.Activo = 1 THEN r.Nivel ELSE 0 END, ISNULL(a.ModificadoUtc, a.AltaUtc) DESC),
       Activo = CONVERT(bit, CASE WHEN EXISTS (SELECT 1 FROM adm.UsuarioModuloRol AS a JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
                                               WHERE a.Usuario = c.Usuario AND r.IdModulo = m.IdModulo AND r.Nivel IS NOT NULL AND a.Activo = 1)
                                  THEN 1 ELSE 0 END),
       Ve = CONVERT(bit, CASE WHEN EXISTS (SELECT 1 FROM adm.UsuarioModuloRol AS a JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
                                           WHERE a.Usuario = c.Usuario AND r.IdModulo = m.IdModulo AND r.Codigo = 'VER_RESTRINGIDOS' AND a.Activo = 1)
                              THEN 1 ELSE 0 END),
       Nombre = (SELECT MIN(NULLIF(LTRIM(RTRIM(u.NombreSolicitante)), N'')) FROM dbo.UsuariosAdmin AS u WHERE UPPER(LTRIM(RTRIM(u.Usuario))) = c.Usuario)
INTO #central
FROM (SELECT DISTINCT a.Usuario FROM adm.UsuarioModuloRol AS a WITH (TABLOCKX, HOLDLOCK)
      JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
      JOIN adm.Modulo AS mm ON mm.IdModulo = r.IdModulo AND mm.Codigo = 'INCIDENTES') AS c
CROSS JOIN adm.Modulo AS m
WHERE m.Codigo = 'INCIDENTES';
-- Solo VER_RESTRINGIDOS sin rol de nivel: no hay rol que escribir; sin acceso de todos modos.
DELETE #central WHERE Rol IS NULL;

DECLARE @actor nvarchar(256) = ISNULL(NULLIF(ORIGINAL_LOGIN(), N''), N'(login desconocido)');
DECLARE @cambios TABLE (IdUsuarioRol int, RolAnt varchar(12), ActAnt bit, ResAnt bit, RolNuevo varchar(12), ActNuevo bit, ResNuevo bit);
UPDATE r
SET Rol = c.Rol, Activo = c.Activo, VeRestringidos = c.Ve, Motivo = N'Rollback 54', ModificadoPor = @actor, ModificadoUtc = SYSUTCDATETIME()
OUTPUT inserted.IdUsuarioRol, deleted.Rol, deleted.Activo, deleted.VeRestringidos, inserted.Rol, inserted.Activo, inserted.VeRestringidos INTO @cambios
FROM inc.UsuarioRol AS r WITH (TABLOCKX, HOLDLOCK)
JOIN #central AS c ON c.Usuario = r.Usuario
WHERE r.Rol <> c.Rol OR r.Activo <> c.Activo OR r.VeRestringidos <> c.Ve;
INSERT inc.UsuarioRolEvento (IdUsuarioRol, Evento, Actor, RolAnterior, RolNuevo, ActivoAnterior, ActivoNuevo, RestringAnterior, RestringNuevo, Detalle)
SELECT IdUsuarioRol, 'CAMBIO', @actor, RolAnt, RolNuevo, ActAnt, ActNuevo, ResAnt, ResNuevo, N'Rollback 54: estado del modelo central' FROM @cambios;

DELETE @cambios;
INSERT inc.UsuarioRol (Usuario, Rol, VeRestringidos, Nombre, Activo, Motivo, AltaPor)
OUTPUT inserted.IdUsuarioRol, NULL, NULL, NULL, inserted.Rol, inserted.Activo, inserted.VeRestringidos INTO @cambios
SELECT c.Usuario, c.Rol, c.Ve, LEFT(c.Nombre, 200), c.Activo, N'Rollback 54', @actor
FROM #central AS c
WHERE NOT EXISTS (SELECT 1 FROM inc.UsuarioRol AS r WHERE r.Usuario = c.Usuario);
INSERT inc.UsuarioRolEvento (IdUsuarioRol, Evento, Actor, RolNuevo, ActivoNuevo, RestringNuevo, Detalle)
SELECT IdUsuarioRol, 'ALTA', @actor, RolNuevo, ActNuevo, ResNuevo, N'Rollback 54: cuenta dada de alta en el modelo central' FROM @cambios;

/* ---------- 2. Fuera las asignaciones centrales de INCIDENTES ---------- */
INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Modulo, Rol, Evento, ValorAnterior, Actor, Motivo, Origen)
SELECT a.Usuario, 'MODULO', 'INCIDENTES', r.Codigo, 'MIGRACION', CASE WHEN a.Activo = 1 THEN N'activo' ELSE N'inactivo' END,
       @actor, N'Rollback 54: el rol vuelve a inc.UsuarioRol', N'sql/54R'
FROM adm.UsuarioModuloRol AS a JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo AND m.Codigo = 'INCIDENTES';
DELETE a FROM adm.UsuarioModuloRol AS a JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo AND m.Codigo = 'INCIDENTES';
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 54: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
/* ---------- 3. Definiciones de sql/51, copiadas letra por letra ---------- */
ALTER FUNCTION inc.tvf_Acceso (@Usuario nvarchar(4000))
RETURNS TABLE
AS
RETURN
    SELECT r.Rol, r.VeRestringidos
    FROM inc.UsuarioRol AS r
    WHERE r.Usuario = UPPER(LTRIM(RTRIM(@Usuario))) AND r.Activo = 1
      AND LEN(LTRIM(RTRIM(@Usuario))) BETWEEN 1 AND 256;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 54: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
ALTER PROCEDURE inc.usp_Incidente_Detalle
    @Actor       nvarchar(4000),
    @IdIncidente int
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @rol varchar(12), @ve bit;
    SELECT @rol = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rol IS NULL THROW 51601, N'Sin rol en el modulo de incidentes.', 1;

    DECLARE @part bit = CASE WHEN EXISTS (SELECT 1 FROM inc.IncidenteParticipante
                                          WHERE IdIncidente = @IdIncidente AND Usuario = @a AND RetiradoUtc IS NULL)
                             THEN 1 ELSE 0 END;
    DECLARE @visible bit = 0, @abierto bit = 0;
    SELECT @visible = CASE WHEN i.Restringido = 0 OR @ve = 1 OR i.CreadoPor = @a OR @part = 1 THEN 1 ELSE 0 END,
           @abierto = CASE WHEN i.Estado IN ('CERRADO', 'CANCELADO') THEN 0 ELSE 1 END
    FROM inc.Incidente AS i WHERE i.IdIncidente = @IdIncidente;

    SELECT i.IdIncidente, i.Folio, i.Titulo, i.Descripcion, i.Severidad, SeveridadNombre = s.Nombre,
           Categoria = c.Clave, CategoriaNombre = c.Nombre, c.EsSeguridad, i.Estado, i.Restringido,
           i.ImpactoNegocio, i.InicioImpactoUtc, i.Origen, i.CreadoPor, i.CreadoUtc, i.ModificadoPor, i.ModificadoUtc,
           i.ResueltoUtc, i.CerradoUtc, Version = CONVERT(binary(8), i.Version),
           PuedeEditar = CASE WHEN @abierto = 1 AND (@rol IN ('COORDINADOR', 'ADMIN') OR (@rol = 'RESPONDEDOR' AND @part = 1)) THEN 1 ELSE 0 END,
           PuedeAsignar = CASE WHEN @abierto = 1 AND @rol IN ('COORDINADOR', 'ADMIN') THEN 1 ELSE 0 END
    FROM inc.Incidente AS i
    JOIN inc.CatSeveridad AS s ON s.Codigo = i.Severidad
    JOIN inc.CatCategoria AS c ON c.IdCategoria = i.IdCategoria
    WHERE i.IdIncidente = @IdIncidente AND @visible = 1;

    SELECT x.IdAfectado, x.Tipo, x.Clave, x.Descripcion, x.Fuente, x.AgregadoPor, x.AgregadoUtc
    FROM inc.IncidenteAfectado AS x
    WHERE x.IdIncidente = @IdIncidente AND x.RetiradoUtc IS NULL AND @visible = 1
    ORDER BY x.Tipo, x.Clave, x.IdAfectado;

    SELECT p.IdParticipante, p.Usuario, Nombre = r.Nombre, p.Rol, p.AsignadoPor, p.AsignadoUtc
    FROM inc.IncidenteParticipante AS p
    LEFT JOIN inc.UsuarioRol AS r ON r.Usuario = p.Usuario
    WHERE p.IdIncidente = @IdIncidente AND p.RetiradoUtc IS NULL AND @visible = 1
    ORDER BY CASE p.Rol WHEN 'RESPONSABLE' THEN 0 ELSE 1 END, p.AsignadoUtc;

    SELECT TOP (500) e.IdEvento, e.Evento, e.Actor, e.FechaUtc, e.Detalle
    FROM inc.IncidenteEvento AS e
    WHERE e.IdIncidente = @IdIncidente AND @visible = 1
    ORDER BY e.IdEvento DESC;
END;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 54: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
ALTER PROCEDURE inc.usp_UsuarioRol_Listar
    @Actor nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@Actor) WHERE Rol = 'ADMIN')
        THROW 51601, N'Solo un administrador del modulo de incidentes puede ver los roles.', 1;
    SELECT r.IdUsuarioRol, r.Usuario, r.Nombre, r.Rol, r.VeRestringidos, r.Activo, r.Motivo,
           r.AltaPor, r.AltaUtc, r.ModificadoPor, r.ModificadoUtc, Version = CONVERT(binary(8), r.Version)
    FROM inc.UsuarioRol AS r
    ORDER BY r.Activo DESC, r.Usuario;
END;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 54: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
ALTER PROCEDURE inc.usp_UsuarioRol_Alta
    @Actor          nvarchar(4000),
    @Usuario        nvarchar(4000),
    @Rol            varchar(30),
    @VeRestringidos bit,
    @Nombre         nvarchar(4000),
    @Motivo         nvarchar(4000),
    @IdUsuarioRol   int       OUTPUT,
    @Version        binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @IdUsuarioRol = NULL; SET @Version = NULL;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @u nvarchar(4000) = UPPER(LTRIM(RTRIM(@Usuario)));
    DECLARE @r varchar(30) = UPPER(LTRIM(RTRIM(@Rol)));
    DECLARE @n nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Nombre)), N'');
    DECLARE @m nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Motivo)), N'');
    DECLARE @prohibidos nvarchar(20) = N'%[' + NCHAR(0) + N'-' + NCHAR(31) + NCHAR(127) + N'-' + NCHAR(160) + N']%';

    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@a) WHERE Rol = 'ADMIN')
        THROW 51601, N'Solo un administrador del modulo de incidentes puede asignar roles.', 1;
    IF @u IS NULL OR LEN(@u) > 256 OR CHARINDEX(N'\', @u) < 2 OR CHARINDEX(N'\', @u) = LEN(@u)
       OR CHARINDEX(N'\', @u, CHARINDEX(N'\', @u) + 1) > 0 OR @u LIKE N'%[ @/]%'
       OR PATINDEX(@prohibidos, @u COLLATE Latin1_General_BIN2) > 0
        THROW 51602, N'Cuenta invalida: se esperaba DOMINIO\cuenta, sin espacios, @, / ni caracteres de control.', 1;
    IF @r IS NULL OR @r NOT IN ('LECTOR', 'RESPONDEDOR', 'COORDINADOR', 'ADMIN')
        THROW 51605, N'Rol invalido: LECTOR, RESPONDEDOR, COORDINADOR o ADMIN.', 1;
    IF @m IS NULL THROW 51603, N'Falta el motivo.', 1;
    IF LEN(@m) > 500 OR LEN(@n) > 200 THROW 51609, N'Nombre (200) o motivo (500) demasiado largo.', 1;

    BEGIN TRY
        BEGIN TRAN;
            IF EXISTS (SELECT 1 FROM inc.UsuarioRol WITH (UPDLOCK, HOLDLOCK) WHERE Usuario = @u)
                THROW 51604, N'La cuenta ya tiene rol en el modulo; cambiala en vez de darla de alta.', 1;
            INSERT inc.UsuarioRol (Usuario, Rol, VeRestringidos, Nombre, Activo, Motivo, AltaPor)
            VALUES (@u, @r, ISNULL(@VeRestringidos, 0), @n, 1, @m, @a);
            SET @IdUsuarioRol = CONVERT(int, SCOPE_IDENTITY());
            INSERT inc.UsuarioRolEvento (IdUsuarioRol, Evento, Actor, RolNuevo, ActivoNuevo, RestringNuevo, Detalle)
            VALUES (@IdUsuarioRol, 'ALTA', @a, @r, 1, ISNULL(@VeRestringidos, 0), @m);
            SELECT @Version = CONVERT(binary(8), Version) FROM inc.UsuarioRol WHERE IdUsuarioRol = @IdUsuarioRol;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @IdUsuarioRol = NULL; SET @Version = NULL;
        IF ERROR_NUMBER() IN (2601, 2627)
            THROW 51604, N'La cuenta ya tiene rol en el modulo; cambiala en vez de darla de alta.', 1;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 54: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
ALTER PROCEDURE inc.usp_UsuarioRol_Cambiar
    @Actor          nvarchar(4000),
    @IdUsuarioRol   int,
    @Rol            varchar(30),
    @VeRestringidos bit,
    @Activo         bit,
    @Motivo         nvarchar(4000),
    @Version        binary(8),
    @VersionNueva   binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @VersionNueva = NULL;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @r varchar(30) = UPPER(LTRIM(RTRIM(@Rol)));
    DECLARE @m nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Motivo)), N'');

    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@a) WHERE Rol = 'ADMIN')
        THROW 51601, N'Solo un administrador del modulo de incidentes puede cambiar roles.', 1;
    IF @r IS NULL OR @r NOT IN ('LECTOR', 'RESPONDEDOR', 'COORDINADOR', 'ADMIN')
        THROW 51605, N'Rol invalido: LECTOR, RESPONDEDOR, COORDINADOR o ADMIN.', 1;
    IF @VeRestringidos IS NULL OR @Activo IS NULL THROW 51605, N'Faltan VeRestringidos o Activo.', 1;
    IF @m IS NULL THROW 51603, N'Falta el motivo.', 1;
    IF LEN(@m) > 500 THROW 51609, N'Motivo (500) demasiado largo.', 1;

    BEGIN TRY
        BEGIN TRAN;
            DECLARE @usuario nvarchar(256), @rolAnt varchar(12), @actAnt bit, @resAnt bit, @ver binary(8);
            SELECT @usuario = Usuario, @rolAnt = Rol, @actAnt = Activo, @resAnt = VeRestringidos,
                   @ver = CONVERT(binary(8), Version)
            FROM inc.UsuarioRol WITH (UPDLOCK, HOLDLOCK)
            WHERE IdUsuarioRol = @IdUsuarioRol;
            IF @usuario IS NULL THROW 51606, N'La cuenta no existe.', 1;
            IF @usuario = @a THROW 51610, N'No puedes cambiar tu propia cuenta: lo hace otro administrador.', 1;
            IF @Version IS NULL OR @ver <> @Version
                THROW 51607, N'Otro usuario cambio esta cuenta: recarga la lista.', 1;
            IF @rolAnt = @r AND @actAnt = @Activo AND @resAnt = @VeRestringidos
                THROW 51608, N'Sin cambios.', 1;

            UPDATE inc.UsuarioRol
            SET Rol = @r, Activo = @Activo, VeRestringidos = @VeRestringidos, Motivo = @m,
                ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME()
            WHERE IdUsuarioRol = @IdUsuarioRol;
            INSERT inc.UsuarioRolEvento (IdUsuarioRol, Evento, Actor, RolAnterior, RolNuevo, ActivoAnterior, ActivoNuevo,
                                         RestringAnterior, RestringNuevo, Detalle)
            VALUES (@IdUsuarioRol, 'CAMBIO', @a, @rolAnt, @r, @actAnt, @Activo, @resAnt, @VeRestringidos, @m);
            SELECT @VersionNueva = CONVERT(binary(8), Version) FROM inc.UsuarioRol WHERE IdUsuarioRol = @IdUsuarioRol;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @VersionNueva = NULL;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 54: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
ALTER PROCEDURE inc.usp_UsuarioRol_Inicializar
    @Usuario nvarchar(4000),
    @Nombre  nvarchar(4000),
    @Motivo  nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @u nvarchar(4000) = UPPER(LTRIM(RTRIM(@Usuario)));
    DECLARE @n nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Nombre)), N'');
    DECLARE @m nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Motivo)), N'');
    DECLARE @actor nvarchar(256) = ORIGINAL_LOGIN();
    DECLARE @bandera nvarchar(400) = CONVERT(nvarchar(400), SESSION_CONTEXT(N'inc_inicializar_admin'));
    DECLARE @prohibidos nvarchar(20) = N'%[' + NCHAR(0) + N'-' + NCHAR(31) + NCHAR(127) + N'-' + NCHAR(160) + N']%';

    -- La bandera se consume siempre: repetir exige declararla otra vez.
    EXEC sys.sp_set_session_context N'inc_inicializar_admin', NULL;

    IF ISNULL(IS_ROLEMEMBER(N'db_owner'), 0) <> 1
        THROW 51612, N'Inicializar el primer administrador lo hace un db_owner (DBA), no el sitio.', 1;
    IF @u IS NULL OR LEN(@u) > 256 OR CHARINDEX(N'\', @u) < 2 OR CHARINDEX(N'\', @u) = LEN(@u)
       OR CHARINDEX(N'\', @u, CHARINDEX(N'\', @u) + 1) > 0 OR @u LIKE N'%[ @/]%'
       OR PATINDEX(@prohibidos, @u COLLATE Latin1_General_BIN2) > 0
        THROW 51602, N'Cuenta invalida: se esperaba DOMINIO\cuenta.', 1;
    IF @bandera IS NULL OR UPPER(@bandera) COLLATE Latin1_General_BIN2 <> @u COLLATE Latin1_General_BIN2
       OR DATALENGTH(@bandera) <> DATALENGTH(@u)
        THROW 51612, N'Declara inc_inicializar_admin = la misma cuenta DOMINIO\CUENTA en esta sesion.', 1;
    IF @m IS NULL THROW 51603, N'Falta el motivo.', 1;
    IF LEN(@m) > 500 OR LEN(@n) > 200 THROW 51609, N'Nombre (200) o motivo (500) demasiado largo.', 1;
    IF @actor IS NULL OR LEN(@actor) = 0 SET @actor = N'(login desconocido)';

    BEGIN TRY
        BEGIN TRAN;
            IF EXISTS (SELECT 1 FROM inc.UsuarioRol WITH (UPDLOCK, HOLDLOCK) WHERE Rol = 'ADMIN' AND Activo = 1)
                THROW 51611, N'Ya hay un administrador activo: los roles los asigna el.', 1;
            DECLARE @id int, @rolAnt varchar(12), @actAnt bit, @resAnt bit;
            SELECT @id = IdUsuarioRol, @rolAnt = Rol, @actAnt = Activo, @resAnt = VeRestringidos
            FROM inc.UsuarioRol WITH (UPDLOCK, HOLDLOCK) WHERE Usuario = @u;
            IF @id IS NULL
            BEGIN
                INSERT inc.UsuarioRol (Usuario, Rol, VeRestringidos, Nombre, Activo, Motivo, AltaPor)
                VALUES (@u, 'ADMIN', 0, @n, 1, @m, @actor);
                SET @id = CONVERT(int, SCOPE_IDENTITY());
            END
            ELSE
                UPDATE inc.UsuarioRol
                SET Rol = 'ADMIN', Activo = 1, VeRestringidos = 0, Motivo = @m, ModificadoPor = @actor, ModificadoUtc = SYSUTCDATETIME()
                WHERE IdUsuarioRol = @id;
            INSERT inc.UsuarioRolEvento (IdUsuarioRol, Evento, Actor, RolAnterior, RolNuevo, ActivoAnterior, ActivoNuevo,
                                         RestringAnterior, RestringNuevo, Detalle)
            SELECT @id, 'INICIALIZACION', @actor, @rolAnt, 'ADMIN', @actAnt, 1, @resAnt, VeRestringidos, @m
            FROM inc.UsuarioRol WHERE IdUsuarioRol = @id;
        COMMIT;
        SELECT IdUsuarioRol = @id, Usuario = @u, Rol = 'ADMIN', Firmado = @actor;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 54: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
/* ---------- Postcondicion ----------
   Definiciones = las de sql/51 y, por cuenta, inc.tvf_Acceso da lo que el
   modelo central daba sin contar el ADM global. */
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_Acceso', N'FUNCTION inc.tvf_Acceso',                  0x987CC0ECEAE2C2448BBDA0E80B96CE55756947C65AA8AA6DA47DD2D93E4876C8),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle',       0x91F1B64392B4BB35DE7043BE30CEFE44766B6E9A95D6BDE159490A2114D32A06),
    (N'inc.usp_UsuarioRol_Listar', N'PROCEDURE inc.usp_UsuarioRol_Listar',       0x071553E704B87052B1CD6E3BA9EE60EAFB48311A9324F3437B1935C0E47BEAF9),
    (N'inc.usp_UsuarioRol_Alta', N'PROCEDURE inc.usp_UsuarioRol_Alta',         0x14A8E7E0DFF4F4DFF61FD1A41ACEB36741F763C2EC61AC4D6DC3AA527B805BE9),
    (N'inc.usp_UsuarioRol_Cambiar', N'PROCEDURE inc.usp_UsuarioRol_Cambiar',      0xC9CF6EE8665A3FA8D071E711A44D716D712BB5D989549BAF5144AD7A969D7A53),
    (N'inc.usp_UsuarioRol_Inicializar', N'PROCEDURE inc.usp_UsuarioRol_Inicializar',  0xC8CE8B054B96090B094B5B2F18DA436BD37B8DFCCF5F6E4B2308561AD3BE5BCB);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                     NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                     NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @dif int = (SELECT COUNT(*) FROM #central AS c
                    OUTER APPLY (SELECT TOP (1) t.Rol, t.VeRestringidos FROM inc.tvf_Acceso(c.Usuario) AS t) AS t
                    WHERE ISNULL(t.Rol, '-') <> CASE WHEN c.Activo = 1 THEN c.Rol ELSE '-' END
                       OR (t.Rol IS NOT NULL AND t.VeRestringidos <> c.Ve));
DECLARE @quedan int = (SELECT COUNT(*) FROM adm.UsuarioModuloRol AS a JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
                       JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo AND m.Codigo = 'INCIDENTES');
IF @distintas = 0 AND @dif = 0 AND @quedan = 0
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Rollback54 = N'54', Resultado = 'DESHECHA', CuentasEscritas = (SELECT COUNT(*) FROM #central),
           AdminActivos = (SELECT COUNT(*) FROM inc.UsuarioRol WHERE Rol = 'ADMIN' AND Activo = 1);
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 54: %d definiciones distintas de sql/51, %d cuentas con acceso distinto, %d asignaciones centrales; ROLLBACK de todo.',
               16, 1, @distintas, @dif, @quedan);
END;
GO
SET NOEXEC OFF;
GO
IF OBJECT_ID(N'tempdb..#central') IS NOT NULL DROP TABLE #central;
-- Red de seguridad: corre aunque un lote anterior haya activado NOEXEC.
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
GO
