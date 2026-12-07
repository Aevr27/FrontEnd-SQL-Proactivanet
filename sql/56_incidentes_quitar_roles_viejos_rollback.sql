/* =========================================================================
   sql/56_incidentes_quitar_roles_viejos_rollback.sql - deshace sql/56.

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.

   QUE HACE (una transaccion)
     Recrea inc.UsuarioRol e inc.UsuarioRolEvento (DDL de sql/51) VACIAS, los
     4 procedimientos congelados y el Detalle tal como los deja sql/54, y sus
     9 DENY. Queda exactamente el estado de "54 aplicada": 54R vuelve a
     servir y llena inc.UsuarioRol con el estado del modelo central.
     La bitacora vieja no se recrea: vive en adm.UsuarioModuloRolEvento (y
     en el respaldo que devolvio 56). Sus ids siguen despues del ultimo
     copiado, para que reaplicar 54 no confunda eventos nuevos con viejos.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'56R';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'56R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 56R SIN APROBAR: declara aprobar_migracion = 56R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF OBJECT_ID(N'adm.UsuarioModuloRol', N'U') IS NULL OR OBJECT_ID(N'inc.tvf_Acceso', N'IF') IS NULL
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 56R: falta sql/53 o sql/51. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_Acceso', N'FUNCTION inc.tvf_Acceso', 0x36C601E9D705945106EFA88E57C38F0062A491AE54AE4B213BB9D90A63EA729D),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0xB7481505BEFF8910C905CA3F8FA6E14BAB7F1870787F3CDAF04CE842D62A3327);
-- Huella = SHA2_256 del texto desde "FUNCTION|PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
IF @distintas > 0 OR EXISTS (SELECT 1 FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND name IN (N'UsuarioRol', N'UsuarioRolEvento', N'usp_UsuarioRol_Listar', N'usp_UsuarioRol_Alta', N'usp_UsuarioRol_Cambiar', N'usp_UsuarioRol_Inicializar'))
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 56R: sql/56 no esta aplicada tal cual (inc.tvf_Acceso o el Detalle cambiaron, o ya existen los roles viejos). No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56R: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Objetos de inc antes del cambio: QA puede tener otros (p. ej. sql/52);
-- la postcondicion exige exactamente +6 objetos y +9 DENY, no un total fijo.
IF OBJECT_ID(N'tempdb..#inc56') IS NOT NULL DROP TABLE #inc56;
SELECT n = (SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U', 'P', 'IF')),
       d = (SELECT COUNT(*) FROM sys.database_permissions AS p JOIN sys.objects AS o ON o.object_id = p.major_id
            WHERE p.grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') AND p.state = 'D' AND o.schema_id = SCHEMA_ID(N'inc'))
INTO #inc56;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56R: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE TABLE inc.UsuarioRol
(
    IdUsuarioRol   int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_UsuarioRol PRIMARY KEY CLUSTERED,
    Usuario        nvarchar(256) NOT NULL
                   CONSTRAINT CK_UsuarioRol_Usuario CHECK (
                       CHARINDEX(N'\', Usuario) > 1
                       AND CHARINDEX(N'\', Usuario) < LEN(Usuario)
                       AND CHARINDEX(N'\', Usuario, CHARINDEX(N'\', Usuario) + 1) = 0
                       AND Usuario NOT LIKE N'%[ @/]%'
                       AND PATINDEX(N'%[' + NCHAR(0) + N'-' + NCHAR(31) + NCHAR(127) + N'-' + NCHAR(160) + N']%',
                                    Usuario COLLATE Latin1_General_BIN2) = 0
                       AND Usuario COLLATE Latin1_General_BIN2 = UPPER(Usuario) COLLATE Latin1_General_BIN2),
    Rol            varchar(12)   NOT NULL
                   CONSTRAINT CK_UsuarioRol_Rol CHECK (Rol IN ('LECTOR', 'RESPONDEDOR', 'COORDINADOR', 'ADMIN')),
    VeRestringidos bit           NOT NULL CONSTRAINT DF_UsuarioRol_VeRestringidos DEFAULT (0),
    Nombre         nvarchar(200) NULL,
    Activo         bit           NOT NULL CONSTRAINT DF_UsuarioRol_Activo DEFAULT (1),
    Motivo         nvarchar(500) NOT NULL CONSTRAINT CK_UsuarioRol_Motivo CHECK (LEN(LTRIM(RTRIM(Motivo))) > 0),
    AltaPor        nvarchar(256) NOT NULL CONSTRAINT CK_UsuarioRol_AltaPor CHECK (LEN(LTRIM(RTRIM(AltaPor))) > 0),
    AltaUtc        datetime2(0)  NOT NULL CONSTRAINT DF_UsuarioRol_AltaUtc DEFAULT (SYSUTCDATETIME()),
    ModificadoPor  nvarchar(256) NULL,
    ModificadoUtc  datetime2(0)  NULL,
    Version        rowversion    NOT NULL
);
CREATE UNIQUE INDEX UX_UsuarioRol_Usuario ON inc.UsuarioRol (Usuario) INCLUDE (Rol, VeRestringidos, Activo);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56R: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE TABLE inc.UsuarioRolEvento
(
    IdEvento          int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_UsuarioRolEvento PRIMARY KEY CLUSTERED,
    IdUsuarioRol      int           NOT NULL CONSTRAINT FK_UsuarioRolEvento_UsuarioRol REFERENCES inc.UsuarioRol (IdUsuarioRol),
    Evento            varchar(14)   NOT NULL
                      CONSTRAINT CK_UsuarioRolEvento_Evento CHECK (Evento IN ('ALTA', 'CAMBIO', 'INICIALIZACION')),
    Actor             nvarchar(256) NOT NULL CONSTRAINT CK_UsuarioRolEvento_Actor CHECK (LEN(LTRIM(RTRIM(Actor))) > 0),
    FechaUtc          datetime2(0)  NOT NULL CONSTRAINT DF_UsuarioRolEvento_Fecha DEFAULT (SYSUTCDATETIME()),
    RolAnterior       varchar(12)   NULL,
    RolNuevo          varchar(12)   NOT NULL,
    ActivoAnterior    bit           NULL,
    ActivoNuevo       bit           NOT NULL,
    RestringAnterior  bit           NULL,
    RestringNuevo     bit           NOT NULL,
    Detalle           nvarchar(500) NOT NULL
);
CREATE INDEX IX_UsuarioRolEvento_Usuario ON inc.UsuarioRolEvento (IdUsuarioRol, IdEvento);
-- sql/54 copia esta bitacora al modelo central con Origen = '#<IdEvento>' y
-- no copia un Origen que ya existe: si los ids volvieran a empezar en 1,
-- los eventos nuevos se perderian al reaplicar 54. Se sigue desde el ultimo
-- id ya copiado (tabla recien creada: el primer id es el valor del RESEED).
DECLARE @ultimo int = (SELECT MAX(TRY_CONVERT(int, SUBSTRING(Origen, LEN(N'inc.UsuarioRolEvento#') + 1, 20)))
                       FROM adm.UsuarioModuloRolEvento WHERE Origen LIKE N'inc.UsuarioRolEvento#%');
IF @ultimo IS NOT NULL
BEGIN
    DECLARE @siguiente int = @ultimo + 1;
    DBCC CHECKIDENT (N'inc.UsuarioRolEvento', RESEED, @siguiente) WITH NO_INFOMSGS;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56R: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE inc.usp_UsuarioRol_Listar
    @Actor nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    THROW 51640, N'Los roles de Incidentes se administran en el modelo central (adm.usp_Autorizacion_*, sql/54).', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56R: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE inc.usp_UsuarioRol_Alta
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
    SET @IdUsuarioRol = NULL; SET @Version = NULL;
    THROW 51640, N'Los roles de Incidentes se administran en el modelo central (adm.usp_Autorizacion_*, sql/54).', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56R: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE inc.usp_UsuarioRol_Cambiar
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
    SET @VersionNueva = NULL;
    THROW 51640, N'Los roles de Incidentes se administran en el modelo central (adm.usp_Autorizacion_*, sql/54).', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56R: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE inc.usp_UsuarioRol_Inicializar
    @Usuario nvarchar(4000),
    @Nombre  nvarchar(4000),
    @Motivo  nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    EXEC sys.sp_set_session_context N'inc_inicializar_admin', NULL;
    THROW 51640, N'El primer administrador ahora es un ADM global: adm.usp_Autorizacion_Inicializar (sql/53).', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56R: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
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

    SELECT p.IdParticipante, p.Usuario, Nombre = COALESCE(d.Nombre, r.Nombre), p.Rol, p.AsignadoPor, p.AsignadoUtc
    FROM inc.IncidenteParticipante AS p
    OUTER APPLY (SELECT Nombre = MIN(NULLIF(LTRIM(RTRIM(u.NombreSolicitante)), N''))
                 FROM dbo.UsuariosAdmin AS u WHERE UPPER(LTRIM(RTRIM(u.Usuario))) = p.Usuario) AS d
    LEFT JOIN inc.UsuarioRol AS r ON r.Usuario = p.Usuario
    WHERE p.IdIncidente = @IdIncidente AND p.RetiradoUtc IS NULL AND @visible = 1
    ORDER BY CASE p.Rol WHEN 'RESPONSABLE' THEN 0 ELSE 1 END, p.AsignadoUtc;

    SELECT TOP (500) e.IdEvento, e.Evento, e.Actor, e.FechaUtc, e.Detalle
    FROM inc.IncidenteEvento AS e
    WHERE e.IdIncidente = @IdIncidente AND @visible = 1
    ORDER BY e.IdEvento DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56R: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
BEGIN
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.UsuarioRol            TO [PROACTIVANETAD];
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.UsuarioRolEvento      TO [PROACTIVANETAD];
    DENY EXECUTE ON inc.usp_UsuarioRol_Inicializar TO [PROACTIVANETAD];
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56R: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
DECLARE @h54 TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @h54 VALUES
    (N'inc.tvf_Acceso', N'FUNCTION inc.tvf_Acceso', 0x36C601E9D705945106EFA88E57C38F0062A491AE54AE4B213BB9D90A63EA729D),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0xE62A4DF415F7EF04329120FACF214D4422023D1248F8A9EE694B989FF6EE6CBD),
    (N'inc.usp_UsuarioRol_Listar', N'PROCEDURE inc.usp_UsuarioRol_Listar', 0x69B7F97108017072729963068721FEA5F6E808CCC21868354D51AD202E0617AD),
    (N'inc.usp_UsuarioRol_Alta', N'PROCEDURE inc.usp_UsuarioRol_Alta', 0x1D27B16948A9CA860F13A102E539DD8294D15786BA5C688465362C11AE0D0AD6),
    (N'inc.usp_UsuarioRol_Cambiar', N'PROCEDURE inc.usp_UsuarioRol_Cambiar', 0x5441980D34F81A015F54617EAF399C6CA4A2DA47F9BA74BA804FB17FD5C30BC3),
    (N'inc.usp_UsuarioRol_Inicializar', N'PROCEDURE inc.usp_UsuarioRol_Inicializar', 0xF1D72728BB051B9B6EC476F5A673A914384BE4BF485261B17BEA64CAB5EF0056);
-- Huella = SHA2_256 del texto desde "FUNCTION|PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @dif54 int = (SELECT COUNT(*) FROM @h54 AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @pid int = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD');
DECLARE @denyInc int = (SELECT COUNT(*) FROM sys.database_permissions AS p JOIN sys.objects AS o ON o.object_id = p.major_id
                        WHERE p.grantee_principal_id = @pid AND p.state = 'D' AND o.schema_id = SCHEMA_ID(N'inc'));
DECLARE @objInc int = (SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U', 'P', 'IF'));
IF @dif54 = 0 AND @objInc = (SELECT n FROM #inc56) + 6 AND (@pid IS NULL OR @denyInc = (SELECT d FROM #inc56) + 9)
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'56R', Resultado = 'DESHECHA', ObjetosInc = @objInc, DenyInc = @denyInc;
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 56R: %d definiciones distintas de sql/54, %d objetos en inc, %d DENY; ROLLBACK de todo.', 16, 1, @dif54, @objInc, @denyInc);
END;
GO
SET NOEXEC OFF;
GO
IF OBJECT_ID(N'tempdb..#inc56') IS NOT NULL DROP TABLE #inc56;
GO
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
GO
