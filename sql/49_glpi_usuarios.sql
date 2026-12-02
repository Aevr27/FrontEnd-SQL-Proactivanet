/* =========================================================================
   sql/49_glpi_usuarios.sql - quien puede operar el modulo GLPI (/glpi/).

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.

   POR QUE UNA TABLA PROPIA Y NO dbo.UsuariosAdmin
     RolAdmin.Resolver baja a VIEWER a cualquier cuenta que tenga una fila con
     un Acceso distinto de ADM/MOD; un valor nuevo ahi le quitaria Admin a un
     ADM. Esta tabla no tiene rol: solo dice "esta cuenta opera GLPI". ADM se
     sigue decidiendo con dbo.UsuariosAdmin y un ADM NO opera GLPI sin su
     fila activa aqui.

   QUE CREA (una transaccion; no altera nada que ya exista)
     adm.GlpiUsuario         una fila por cuenta Windows (DOMINIO\CUENTA, en
                             mayusculas). Nunca se borra: se desactiva.
     adm.GlpiUsuarioEvento   bitacora de altas, bajas y reactivaciones; solo
                             crece. La FK impide borrar una cuenta con historia.
     adm.usp_GlpiUsuario_Autorizado     1 = fila activa. Cualquier entrada
                                        invalida da 0 (falla cerrado).
     adm.usp_GlpiUsuario_Listar         cuentas y, para una cuenta, su historia.
     adm.usp_GlpiUsuario_Alta           fila + evento ALTA, misma transaccion.
     adm.usp_GlpiUsuario_CambiarEstado  Activo + evento, con rowversion.
     DENY INSERT/UPDATE/DELETE de PROACTIVANETAD sobre las dos tablas: con
     db_datawriter podria escribirlas a mano y saltarse la bitacora. Los
     procedimientos si escriben (cadena de propiedad: dbo es dueno de adm).
   0 filas de dbo tocadas; dbo.UsuariosAdmin ni se lee.

   QUIEN FIRMA
     @Actor lo pone el sitio (AccesoAdmin.IdentidadEscritura, la cuenta de
     IIS) despues de exigir ADM; nunca el navegador. La base no puede
     comprobar que sea ADM: confia en el sitio, igual que pfe_usuario.

   ERRORES (THROW)
     51501 actor invalido          51502 cuenta invalida (DOMINIO\cuenta)
     51503 falta el motivo         51504 la cuenta ya existe
     51505 estado nulo             51506 la cuenta no existe
     51507 otro usuario la cambio (rowversion distinta): recargar
     51508 ya tenia ese estado     51509 nombre o motivo demasiado largo
     51500 precondicion de la migracion

   PERMISOS
     PROACTIVANETAD: lee (db_datareader) y ejecuta (EXECUTE sobre el esquema
     adm, de sql/18) sin nada nuevo. La postcondicion exige ese EXECUTE: sin
     el, el sitio no podria usar los procedimientos. Si el usuario no existe
     la migracion se NIEGA: sin el no habria DENY y la cuenta real del sitio
     (otro nombre) podria escribir las tablas a mano. Solo en las bases
     desechables GestionAdminPrueba_* se permite sin el (los DENY se omiten).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'49';
     y el script completo (sqlcmd -b -I, o SSMS con el script entero).
   Rollback: sql/49_glpi_usuarios_rollback.sql (se aprueba aparte, con 49R).
   Prueba: tools/tests/GlpiUsuariosSqlLocalDbSmoke.cs.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'49'
BEGIN
    RAISERROR (N'Migracion 49 SIN APROBAR: declara aprobar_migracion = 49 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @hay int = (CASE WHEN OBJECT_ID(N'adm.GlpiUsuario', N'U') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.GlpiUsuarioEvento', N'U') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.usp_GlpiUsuario_Autorizado', N'P') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.usp_GlpiUsuario_Listar', N'P') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.usp_GlpiUsuario_Alta', N'P') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.usp_GlpiUsuario_CambiarEstado', N'P') IS NULL THEN 0 ELSE 1 END);
DECLARE @sinSitio bit = CASE WHEN DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NULL
                              AND DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%' THEN 1 ELSE 0 END;
IF @hay > 0 OR SCHEMA_ID(N'adm') IS NULL OR @sinSitio = 1
BEGIN
    ROLLBACK;
    IF @hay = 6
        RAISERROR (N'Migracion 49: ya aplicada. No se toca nada.', 16, 1);
    ELSE IF @hay > 0
        RAISERROR (N'Migracion 49: hay %d de 6 objetos de sql/49 (a medias o a mano). No se toca nada.', 16, 1, @hay);
    ELSE IF SCHEMA_ID(N'adm') IS NULL
        RAISERROR (N'Migracion 49: la base no es la esperada (falta el esquema adm). No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 49: falta el usuario PROACTIVANETAD; sin el no se pueden poner los DENY. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 49: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. Tablas ----------
   El CHECK de Usuario repite la validacion de los procedimientos para que ni
   un INSERT a mano de dbo deje una cuenta que el sitio nunca encontraria.
   La comparacion en BIN2 es necesaria: con la intercalacion CI de la base,
   'soriana\x' = 'SORIANA\X' y el CHECK de mayusculas no detectaria nada.
   Caracteres de control (U+0000-U+001F, U+007F-U+009F) y el espacio no
   separable (U+00A0): LTRIM/RTRIM solo quitan el espacio comun y LIKE ' '
   no los ve; ninguna identidad de IIS los trae. El rango solo funciona en
   BIN2 (por punto de codigo); U+00A1 en adelante (acentos, Ñ) se permite. */
CREATE TABLE adm.GlpiUsuario
(
    IdGlpiUsuario int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_GlpiUsuario PRIMARY KEY CLUSTERED,
    Usuario       nvarchar(256) NOT NULL
                  CONSTRAINT CK_GlpiUsuario_Usuario CHECK (
                      CHARINDEX(N'\', Usuario) > 1
                      AND CHARINDEX(N'\', Usuario) < LEN(Usuario)
                      AND CHARINDEX(N'\', Usuario, CHARINDEX(N'\', Usuario) + 1) = 0
                      AND Usuario NOT LIKE N'%[ @/]%'
                      AND PATINDEX(N'%[' + NCHAR(0) + N'-' + NCHAR(31) + NCHAR(127) + N'-' + NCHAR(160) + N']%',
                                   Usuario COLLATE Latin1_General_BIN2) = 0
                      AND Usuario COLLATE Latin1_General_BIN2 = UPPER(Usuario) COLLATE Latin1_General_BIN2),
    Nombre        nvarchar(200) NULL,
    Activo        bit           NOT NULL CONSTRAINT DF_GlpiUsuario_Activo DEFAULT (1),
    Motivo        nvarchar(500) NOT NULL CONSTRAINT CK_GlpiUsuario_Motivo CHECK (LEN(LTRIM(RTRIM(Motivo))) > 0),
    AltaPor       nvarchar(256) NOT NULL CONSTRAINT CK_GlpiUsuario_AltaPor CHECK (LEN(LTRIM(RTRIM(AltaPor))) > 0),
    AltaUtc       datetime2(0)  NOT NULL CONSTRAINT DF_GlpiUsuario_AltaUtc DEFAULT (SYSUTCDATETIME()),
    ModificadoPor nvarchar(256) NULL,
    ModificadoUtc datetime2(0)  NULL,
    Version       rowversion    NOT NULL
);
CREATE UNIQUE INDEX UX_GlpiUsuario_Usuario ON adm.GlpiUsuario (Usuario) INCLUDE (Activo);

CREATE TABLE adm.GlpiUsuarioEvento
(
    IdEvento      int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_GlpiUsuarioEvento PRIMARY KEY CLUSTERED,
    IdGlpiUsuario int           NOT NULL
                  CONSTRAINT FK_GlpiUsuarioEvento_Usuario REFERENCES adm.GlpiUsuario (IdGlpiUsuario),
    Evento        varchar(12)   NOT NULL
                  CONSTRAINT CK_GlpiUsuarioEvento_Evento CHECK (Evento IN ('ALTA', 'DESACTIVADO', 'REACTIVADO')),
    Actor         nvarchar(256) NOT NULL CONSTRAINT CK_GlpiUsuarioEvento_Actor CHECK (LEN(LTRIM(RTRIM(Actor))) > 0),
    FechaUtc      datetime2(0)  NOT NULL CONSTRAINT DF_GlpiUsuarioEvento_Fecha DEFAULT (SYSUTCDATETIME()),
    Detalle       nvarchar(500) NOT NULL
);
CREATE INDEX IX_GlpiUsuarioEvento_Usuario ON adm.GlpiUsuarioEvento (IdGlpiUsuario, IdEvento);
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 49: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. adm.usp_GlpiUsuario_Autorizado ----------
   Lo llama el sitio en cada request a /glpi/. No lanza error por una entrada
   invalida: devuelve 0, y el sitio niega. */
CREATE PROCEDURE adm.usp_GlpiUsuario_Autorizado
    @Usuario    nvarchar(4000),
    @Autorizado bit OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @Autorizado = 0;
    DECLARE @u nvarchar(4000) = UPPER(LTRIM(RTRIM(@Usuario)));
    IF @u IS NULL OR LEN(@u) = 0 OR LEN(@u) > 256 RETURN;
    IF EXISTS (SELECT 1 FROM adm.GlpiUsuario WHERE Usuario = @u AND Activo = 1)
        SET @Autorizado = 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 49: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. adm.usp_GlpiUsuario_Listar ----------
   Sin @IdGlpiUsuario: todas las cuentas (activas primero).
   Con @IdGlpiUsuario: esa cuenta y, como segundo resultado, su historia. */
CREATE PROCEDURE adm.usp_GlpiUsuario_Listar
    @IdGlpiUsuario int = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT g.IdGlpiUsuario, g.Usuario, g.Nombre, g.Activo, g.Motivo, g.AltaPor, g.AltaUtc,
           g.ModificadoPor, g.ModificadoUtc, Version = CONVERT(binary(8), g.Version)
    FROM adm.GlpiUsuario AS g
    WHERE @IdGlpiUsuario IS NULL OR g.IdGlpiUsuario = @IdGlpiUsuario
    ORDER BY g.Activo DESC, g.Usuario;

    IF @IdGlpiUsuario IS NOT NULL
        SELECT e.IdEvento, e.Evento, e.Actor, e.FechaUtc, e.Detalle
        FROM adm.GlpiUsuarioEvento AS e
        WHERE e.IdGlpiUsuario = @IdGlpiUsuario
        ORDER BY e.IdEvento DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 49: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 4. adm.usp_GlpiUsuario_Alta ----------
   Los parametros de texto son nvarchar(4000) a proposito: con el tamano
   exacto, ADO.NET y SQL truncarian en silencio y se guardaria otra cuenta u
   otro motivo; aqui se mide y se rechaza (51502 / 51509).
   Una cuenta existente, activa o no, se rechaza: reactivar es otro evento. */
CREATE PROCEDURE adm.usp_GlpiUsuario_Alta
    @Usuario       nvarchar(4000),
    @Nombre        nvarchar(4000),
    @Motivo        nvarchar(4000),
    @Actor         nvarchar(4000),
    @IdGlpiUsuario int        OUTPUT,
    @Version       binary(8)  OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @IdGlpiUsuario = NULL; SET @Version = NULL;
    DECLARE @u nvarchar(4000) = UPPER(LTRIM(RTRIM(@Usuario)));
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @n nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Nombre)), N'');
    DECLARE @m nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Motivo)), N'');
    -- Mismo patron que CK_GlpiUsuario_Usuario (ver la tabla).
    DECLARE @prohibidos nvarchar(20) = N'%[' + NCHAR(0) + N'-' + NCHAR(31) + NCHAR(127) + N'-' + NCHAR(160) + N']%';

    IF @a IS NULL OR LEN(@a) > 256 OR CHARINDEX(N'\', @a) < 2 OR CHARINDEX(N'\', @a) = LEN(@a)
       OR CHARINDEX(N'\', @a, CHARINDEX(N'\', @a) + 1) > 0 OR @a LIKE N'%[ @/]%'
       OR PATINDEX(@prohibidos, @a COLLATE Latin1_General_BIN2) > 0
        THROW 51501, N'Actor invalido: se esperaba DOMINIO\cuenta.', 1;
    IF @u IS NULL OR LEN(@u) > 256 OR CHARINDEX(N'\', @u) < 2 OR CHARINDEX(N'\', @u) = LEN(@u)
       OR CHARINDEX(N'\', @u, CHARINDEX(N'\', @u) + 1) > 0 OR @u LIKE N'%[ @/]%'
       OR PATINDEX(@prohibidos, @u COLLATE Latin1_General_BIN2) > 0
        THROW 51502, N'Cuenta invalida: se esperaba DOMINIO\cuenta, sin espacios, @, / ni caracteres de control.', 1;
    IF @m IS NULL THROW 51503, N'Falta el motivo del alta.', 1;
    IF LEN(@m) > 500 OR LEN(@n) > 200 THROW 51509, N'Nombre (200) o motivo (500) demasiado largo.', 1;

    BEGIN TRY
        BEGIN TRAN;
            IF EXISTS (SELECT 1 FROM adm.GlpiUsuario WITH (UPDLOCK, HOLDLOCK) WHERE Usuario = @u)
                THROW 51504, N'La cuenta ya existe; si esta desactivada, reactivala.', 1;
            INSERT adm.GlpiUsuario (Usuario, Nombre, Activo, Motivo, AltaPor)
            VALUES (@u, @n, 1, @m, @a);
            SET @IdGlpiUsuario = CONVERT(int, SCOPE_IDENTITY());
            INSERT adm.GlpiUsuarioEvento (IdGlpiUsuario, Evento, Actor, Detalle)
            VALUES (@IdGlpiUsuario, 'ALTA', @a, @m);
            SELECT @Version = CONVERT(binary(8), Version) FROM adm.GlpiUsuario WHERE IdGlpiUsuario = @IdGlpiUsuario;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @IdGlpiUsuario = NULL; SET @Version = NULL;
        -- Dos altas simultaneas de la misma cuenta: la segunda choca con el
        -- indice unico; se reporta igual que el duplicado visto antes.
        IF ERROR_NUMBER() IN (2601, 2627)
            THROW 51504, N'La cuenta ya existe; si esta desactivada, reactivala.', 1;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 49: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 5. adm.usp_GlpiUsuario_CambiarEstado ----------
   @Version es la que vio el ADM al listar: si otro ADM cambio la fila
   despues, 51507 y nada se guarda (no se pisa la decision del otro).
   Repetir el mismo estado se rechaza para no llenar la bitacora de eventos
   que no cambiaron nada. */
CREATE PROCEDURE adm.usp_GlpiUsuario_CambiarEstado
    @IdGlpiUsuario int,
    @Activo        bit,
    @Motivo        nvarchar(4000),
    @Actor         nvarchar(4000),
    @Version       binary(8),
    @VersionNueva  binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @VersionNueva = NULL;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @m nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Motivo)), N'');
    DECLARE @prohibidos nvarchar(20) = N'%[' + NCHAR(0) + N'-' + NCHAR(31) + NCHAR(127) + N'-' + NCHAR(160) + N']%';

    IF @a IS NULL OR LEN(@a) > 256 OR CHARINDEX(N'\', @a) < 2 OR CHARINDEX(N'\', @a) = LEN(@a)
       OR CHARINDEX(N'\', @a, CHARINDEX(N'\', @a) + 1) > 0 OR @a LIKE N'%[ @/]%'
       OR PATINDEX(@prohibidos, @a COLLATE Latin1_General_BIN2) > 0
        THROW 51501, N'Actor invalido: se esperaba DOMINIO\cuenta.', 1;
    IF @Activo IS NULL THROW 51505, N'Falta el estado (Activo 0 o 1).', 1;
    IF @m IS NULL THROW 51503, N'Falta el motivo del cambio.', 1;
    IF LEN(@m) > 500 THROW 51509, N'Motivo (500) demasiado largo.', 1;

    BEGIN TRY
        BEGIN TRAN;
            DECLARE @actual bit, @ver binary(8);
            SELECT @actual = Activo, @ver = CONVERT(binary(8), Version)
            FROM adm.GlpiUsuario WITH (UPDLOCK, HOLDLOCK)
            WHERE IdGlpiUsuario = @IdGlpiUsuario;
            IF @actual IS NULL THROW 51506, N'La cuenta no existe.', 1;
            IF @Version IS NULL OR @ver <> @Version
                THROW 51507, N'Otro usuario cambio esta cuenta: recarga la lista.', 1;
            IF @actual = @Activo THROW 51508, N'La cuenta ya tenia ese estado.', 1;

            UPDATE adm.GlpiUsuario
            SET Activo = @Activo, Motivo = @m, ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME()
            WHERE IdGlpiUsuario = @IdGlpiUsuario;
            INSERT adm.GlpiUsuarioEvento (IdGlpiUsuario, Evento, Actor, Detalle)
            VALUES (@IdGlpiUsuario, CASE @Activo WHEN 1 THEN 'REACTIVADO' ELSE 'DESACTIVADO' END, @a, @m);
            SELECT @VersionNueva = CONVERT(binary(8), Version) FROM adm.GlpiUsuario WHERE IdGlpiUsuario = @IdGlpiUsuario;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @VersionNueva = NULL;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 49: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 6. Permisos ---------- */
IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
BEGIN
    DENY INSERT, UPDATE, DELETE ON adm.GlpiUsuario       TO [PROACTIVANETAD];
    DENY INSERT, UPDATE, DELETE ON adm.GlpiUsuarioEvento TO [PROACTIVANETAD];
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 49: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 7. Postcondicion ---------- */
DECLARE @obj int = (CASE WHEN OBJECT_ID(N'adm.GlpiUsuario', N'U') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.GlpiUsuarioEvento', N'U') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.usp_GlpiUsuario_Autorizado', N'P') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.usp_GlpiUsuario_Listar', N'P') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.usp_GlpiUsuario_Alta', N'P') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.usp_GlpiUsuario_CambiarEstado', N'P') IS NULL THEN 0 ELSE 1 END);
DECLARE @pid int = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD');
DECLARE @deny int = (SELECT COUNT(*) FROM sys.database_permissions AS p
                     WHERE p.grantee_principal_id = @pid
                       AND p.state = 'D' AND p.class = 1
                       AND p.permission_name IN (N'INSERT', N'UPDATE', N'DELETE')
                       AND p.major_id IN (OBJECT_ID(N'adm.GlpiUsuario'), OBJECT_ID(N'adm.GlpiUsuarioEvento')));
DECLARE @exec int = (SELECT COUNT(*) FROM sys.database_permissions AS p
                     WHERE p.grantee_principal_id = @pid
                       AND p.state IN ('G', 'W') AND p.class = 3
                       AND p.permission_name = N'EXECUTE' AND p.major_id = SCHEMA_ID(N'adm'));
DECLARE @esperados int = CASE WHEN @pid IS NULL THEN 0 ELSE 6 END;
IF @obj = 6 AND @deny = @esperados AND (@pid IS NULL OR @exec = 1)
   AND (@pid IS NOT NULL OR DB_NAME() LIKE N'GestionAdminPrueba[_]%')
   AND INDEXPROPERTY(OBJECT_ID(N'adm.GlpiUsuario'), N'UX_GlpiUsuario_Usuario', N'IsUnique') = 1
   AND NOT EXISTS (SELECT 1 FROM adm.GlpiUsuario) AND NOT EXISTS (SELECT 1 FROM adm.GlpiUsuarioEvento)
BEGIN
    COMMIT;
    SELECT Migracion = N'49', Resultado = 'APLICADA', DenyPROACTIVANETAD = @deny;
END
ELSE
BEGIN
    ROLLBACK;
    RAISERROR (N'Migracion 49: quedaron %d de 6 objetos, %d de %d DENY y %d EXECUTE sobre adm para PROACTIVANETAD; ROLLBACK de todo.', 16, 1, @obj, @deny, @esperados, @exec);
END;
GO
SET NOEXEC OFF;
GO
