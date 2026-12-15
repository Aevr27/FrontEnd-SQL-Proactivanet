/* =========================================================================
   sql/53_autorizacion_central.sql - autorizacion central por modulo.
                                   ROLLBACK: 53_autorizacion_central_rollback.sql

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.
   Solo se corrio en bases DESECHABLES de LocalDB (GestionAdminPrueba_*):
   tools/tests/AutorizacionCentralSqlLocalDbSmoke.cs. Antes de aplicarla,
   correr sql/diag/diag_autorizacion_central.sql en QA (solo lectura).

   ORDEN Y DEPENDENCIAS (docs/AUTORIZACION_CENTRAL.md)
     53 no depende de 49, 51 ni 52. 54 (Incidentes al modelo central) exige
     51 y 53. Rollback: 54R antes que 53R; 54R antes que 51R.

   QUE CREA (una transaccion)
     adm.Modulo                  catalogo de modulos del tablero
     adm.RolModulo               roles de cada modulo. Nivel NOT NULL = rol
                                 jerarquico (uno vigente por modulo y cuenta);
                                 Nivel NULL = permiso que se suma (p. ej.
                                 VER_RESTRINGIDOS). AdministraModulo = puede
                                 asignar roles DE ESE modulo, nunca ADM global.
     adm.UsuarioRolGlobal        ADM global: entra a todo modulo ACTIVO, de hoy
                                 y futuro, sin una fila por modulo.
     adm.UsuarioModuloRol        cuenta -> rol de modulo. Nunca se borra: se
                                 desactiva (BajaPor / BajaUtc).
     adm.UsuarioModuloRolEvento  bitacora central (global, modulo y
                                 directorio); solo crece.
     adm.tvf_Autorizacion_Cuenta  normaliza y valida DOMINIO\CUENTA
     adm.tvf_Autorizacion_Vigente lo vigente de una cuenta (global + modulos)
     adm.tvf_Autorizacion_AccesoDerivado  el Acceso que se deriva del modelo
     dbo.tr_UsuariosAdmin_AccesoCentral   rechaza un cambio de Acceso que
                                 contradiga el modelo central (ver PUENTE)
     adm.usp_Autorizacion_Cuenta / _Catalogo / _Listar / _Historial /
       _Asignar / _Global / _Inicializar / _SincronizarAcceso
     Datos: modulos INICIATIVAS, INCIDENTES, GLPI y sus roles. Desde
     dbo.UsuariosAdmin.Acceso, con la MISMA regla de App_Code/RolAdmin.cs:
       ADM -> INICIATIVAS.ADMIN (administrador de ESE modulo)
       MOD -> INICIATIVAS.INITIATIVE_HANDLER (registra iniciativas a nombre
              de los PO/SO; no es administrador de nada)
     NO siembra ADM global: ADM en Acceso significa hoy todo Iniciativas /
     Administracion, no Incidentes ni GLPI. Promover a alguien a ADM global
     es un paso aparte y aprobado (adm.usp_Autorizacion_Inicializar el
     primero, adm.usp_Autorizacion_Global los demas). Nadie gana ni pierde
     acceso con 53.

   DIRECTORIO: dbo.UsuariosAdmin (Usuario, CorreoUsuario, NombreSolicitante)
     Una cuenta necesita filas ahi para tener nombre y correo; las
     asignaciones solo guardan la cuenta. _Asignar crea la fila si la cuenta
     no tiene ninguna. Nunca borra filas.
     UNICO CAMBIO DE ESQUEMA FUERA DE adm: Acceso (hoy nvarchar(3) NOT NULL,
     CHECK MOD|ADM, DEFAULT MOD; verificado en la VM 2026-10-05) pasa a
     aceptar NULL, mismo tipo y largo; CHECK y DEFAULT quedan igual. Sin eso
     una cuenta solo de Incidentes no podria estar en el directorio sin
     recibir MOD de Iniciativas. NULL = sin rol para todos los lectores de
     hoy: RolAdmin (VIEWER), sql/36 _Crear (51417 en vez de 51405) y sql/83
     (no es ADM). Queda marcado con la propiedad extendida
     migracion53_acceso_era_not_null para que 53R lo regrese.

   PUENTE CON Acceso (transicion; ver el documento)
     Iniciativas sigue leyendo Acceso (RolAdmin en el sitio; sql/36 _Crear y
     sql/83 en la base). Para que no haya dos verdades, todo cambio central de
     ADM global o de INICIATIVAS reescribe Acceso de esa cuenta con lo que
     se deriva del modelo central (_SincronizarAcceso y
     tvf_Autorizacion_AccesoDerivado): ADM si es ADM global o
     INICIATIVAS.ADMIN, MOD si es INICIATIVAS.INITIATIVE_HANDLER, si no NULL.
     El trigger dbo.tr_UsuariosAdmin_AccesoCentral rechaza (51716) cualquier
     INSERT/UPDATE/DELETE que cambie el rol EFECTIVO de una cuenta (lo que
     RolAdmin.Resolver daria con todas sus filas) a algo distinto de lo
     derivado: Acceso ya no se puede editar a mano. Cambiar nombre o correo,
     o filas que no cambian el rol efectivo, sigue igual.
     Mientras el sitio lea Acceso, Modulo.Activo de INICIATIVAS no apaga
     Iniciativas (la derivacion no lo mira).

   QUIEN FIRMA / QUIEN AUTORIZA
     @Actor lo pone el sitio (identidad de IIS). La base valida que ese actor
     sea ADM global o administre el modulo que toca; nadie cambia su propia
     cuenta (asi nadie se da ADM ni VER_RESTRINGIDOS a si mismo).
     _Inicializar: solo db_owner, solo sin ningun ADM global activo, con la
     bandera de sesion adm_inicializar_global = la misma cuenta. La cuenta
     del sitio tiene DENY EXECUTE ahi y en _SincronizarAcceso.

   ERRORES (THROW)
     51701 sin permiso            51702 cuenta invalida (DOMINIO\cuenta)
     51703 falta el motivo        51704 modulo inexistente o inactivo
     51705 rol inexistente, inactivo o de otro modulo
     51706 la cuenta no esta en el directorio
     51707 otro usuario lo cambio: recargar     51708 sin cambios
     51709 texto demasiado largo  51710 no se cambia la propia cuenta
     51711 ya hay un ADM global activo         51712 inicializar sin db_owner
                                                     o sin la bandera
     51713 mas de un rol de nivel en un modulo 51714 falta el correo para el
                                                     directorio
     51715 no se indico ningun modulo
     51716 cambio de Acceso que contradice el modelo central (trigger)
   PERMISOS
     PROACTIVANETAD: EXECUTE sobre adm (sql/18, se comprueba) y DENY
     INSERT/UPDATE/DELETE sobre las cinco tablas nuevas. No se le da nada.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'53';
     y el script completo (sqlcmd -b -I, o SSMS con el script entero).
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'53'
BEGIN
    RAISERROR (N'Migracion 53 SIN APROBAR: declara aprobar_migracion = 53 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @nuevos int = (SELECT COUNT(*) FROM sys.objects
                       WHERE schema_id = SCHEMA_ID(N'adm')
                         AND name IN (N'Modulo', N'RolModulo', N'UsuarioRolGlobal', N'UsuarioModuloRol', N'UsuarioModuloRolEvento',
                                      N'tvf_Autorizacion_Cuenta', N'tvf_Autorizacion_Vigente', N'tvf_Autorizacion_AccesoDerivado', N'usp_Autorizacion_Cuenta',
                                      N'usp_Autorizacion_Catalogo', N'usp_Autorizacion_Listar', N'usp_Autorizacion_Historial',
                                      N'usp_Autorizacion_Asignar', N'usp_Autorizacion_Global', N'usp_Autorizacion_Inicializar',
                                      N'usp_Autorizacion_SincronizarAcceso'))
                    + (SELECT COUNT(*) FROM sys.types WHERE schema_id = SCHEMA_ID(N'adm')
                         AND name IN (N'CodigoAutorizacionTipo', N'AsignacionAutorizacionTipo'));
DECLARE @pid int = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD');
DECLARE @prueba bit = CASE WHEN DB_NAME() LIKE N'GestionAdminPrueba[_]%' THEN 1 ELSE 0 END;
-- Columnas de dbo.UsuariosAdmin que un INSERT de (Usuario, CorreoUsuario,
-- NombreSolicitante, Acceso) dejaria sin valor: con alguna, crear una cuenta
-- en el directorio fallaria.
DECLARE @obligatorias int = (SELECT COUNT(*) FROM sys.columns AS c
                             WHERE c.object_id = OBJECT_ID(N'dbo.UsuariosAdmin', N'U')
                               AND c.is_nullable = 0 AND c.is_identity = 0 AND c.is_computed = 0
                               AND c.default_object_id = 0 AND TYPE_NAME(c.system_type_id) NOT IN (N'timestamp')
                               AND c.name NOT IN (N'Usuario', N'CorreoUsuario', N'NombreSolicitante', N'Acceso'));
DECLARE @accesoOk bit = CASE WHEN EXISTS (SELECT 1 FROM sys.columns AS c
                                          WHERE c.object_id = OBJECT_ID(N'dbo.UsuariosAdmin', N'U') AND c.name = N'Acceso'
                                            AND TYPE_NAME(c.system_type_id) IN (N'varchar', N'nvarchar', N'char', N'nchar')
                                            AND (c.max_length = -1 OR c.max_length / CASE WHEN TYPE_NAME(c.system_type_id) LIKE N'n%' THEN 2 ELSE 1 END >= 3))
                             THEN 1 ELSE 0 END;
DECLARE @textoOk bit = CASE WHEN EXISTS (SELECT 1 FROM sys.columns AS c
                                         WHERE c.object_id = OBJECT_ID(N'dbo.UsuariosAdmin', N'U')
                                           AND c.name IN (N'Usuario', N'CorreoUsuario', N'NombreSolicitante')
                                           AND TYPE_NAME(c.system_type_id) NOT IN (N'varchar', N'nvarchar', N'char', N'nchar'))
                            THEN 0 ELSE 1 END;
-- LTRIM/RTRIM solo quitan el espacio comun; String.Trim de RolAdmin quita
-- tambien tabuladores y otros blancos. Con alguno de esos en Usuario o
-- Acceso la siembra podria no dar el mismo rol que hoy da el sitio.
DECLARE @raros int = 0;
IF OBJECT_ID(N'dbo.UsuariosAdmin', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.UsuariosAdmin', N'Acceso') IS NOT NULL
   AND COL_LENGTH(N'dbo.UsuariosAdmin', N'Usuario') IS NOT NULL
    EXEC sys.sp_executesql N'SELECT @n = COUNT(*) FROM dbo.UsuariosAdmin
        WHERE PATINDEX(N''%['' + NCHAR(0) + N''-'' + NCHAR(31) + NCHAR(127) + N''-'' + NCHAR(160) + NCHAR(8192) + N''-'' + NCHAR(8203) + NCHAR(8232) + NCHAR(8233) + NCHAR(12288) + NCHAR(65279) + N'']%'',
                       (ISNULL(CONVERT(nvarchar(4000), Usuario), N'''') + ISNULL(CONVERT(nvarchar(4000), Acceso), N'''')) COLLATE Latin1_General_BIN2) > 0',
        N'@n int OUTPUT', @n = @raros OUTPUT;

IF @nuevos > 0 OR SCHEMA_ID(N'adm') IS NULL
   OR (SELECT USER_NAME(principal_id) FROM sys.schemas WHERE name = N'adm') <> N'dbo'
   OR OBJECT_ID(N'dbo.UsuariosAdmin', N'U') IS NULL
   OR ISNULL(OBJECTPROPERTY(OBJECT_ID(N'dbo.UsuariosAdmin', N'U'), N'OwnerId'), -1) <> USER_ID(N'dbo')
   OR COL_LENGTH(N'dbo.UsuariosAdmin', N'Usuario') IS NULL OR COL_LENGTH(N'dbo.UsuariosAdmin', N'CorreoUsuario') IS NULL
   OR COL_LENGTH(N'dbo.UsuariosAdmin', N'NombreSolicitante') IS NULL OR @accesoOk = 0 OR @textoOk = 0
   OR @obligatorias > 0 OR @raros > 0
   OR EXISTS (SELECT 1 FROM sys.triggers WHERE parent_id = OBJECT_ID(N'dbo.UsuariosAdmin', N'U'))
   OR (@pid IS NULL AND @prueba = 0)
BEGIN
    ROLLBACK;
    IF @nuevos > 0
        RAISERROR (N'Migracion 53: ya existen %d objetos de sql/53 (aplicada, a medias o a mano). No se toca nada.', 16, 1, @nuevos);
    ELSE IF SCHEMA_ID(N'adm') IS NULL OR (SELECT USER_NAME(principal_id) FROM sys.schemas WHERE name = N'adm') <> N'dbo'
        RAISERROR (N'Migracion 53: falta el esquema adm o su dueno no es dbo (sin dbo no hay cadena de propietarios). No se toca nada.', 16, 1);
    ELSE IF OBJECT_ID(N'dbo.UsuariosAdmin', N'U') IS NULL OR COL_LENGTH(N'dbo.UsuariosAdmin', N'NombreSolicitante') IS NULL
        RAISERROR (N'Migracion 53: falta dbo.UsuariosAdmin o NombreSolicitante (sql/35). No se toca nada.', 16, 1);
    ELSE IF @accesoOk = 0 OR @textoOk = 0
        RAISERROR (N'Migracion 53: Acceso no es texto de al menos 3, o Usuario/CorreoUsuario/NombreSolicitante no son texto. No se toca nada.', 16, 1);
    ELSE IF @obligatorias > 0
        RAISERROR (N'Migracion 53: dbo.UsuariosAdmin tiene %d columnas obligatorias sin valor por omision; no se podria crear una cuenta. No se toca nada.', 16, 1, @obligatorias);
    ELSE IF @raros > 0
        RAISERROR (N'Migracion 53: %d filas de dbo.UsuariosAdmin tienen tabuladores u otros blancos en Usuario o Acceso; la siembra no seria exacta. No se toca nada.', 16, 1, @raros);
    ELSE IF EXISTS (SELECT 1 FROM sys.triggers WHERE parent_id = OBJECT_ID(N'dbo.UsuariosAdmin', N'U'))
        RAISERROR (N'Migracion 53: dbo.UsuariosAdmin tiene triggers (no revisados). No se toca nada.', 16, 1);
    ELSE IF @pid IS NULL AND @prueba = 0
        RAISERROR (N'Migracion 53: falta el usuario PROACTIVANETAD; sin el no se pueden poner los DENY. No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 53: dbo.UsuariosAdmin no es de dbo. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 0. Acceso acepta NULL (ver DIRECTORIO en la cabecera) ----------
   Mismo tipo, largo e intercalacion: solo cambia la nulabilidad. La fila de
   prueba confirma, dentro de la transaccion, que ningun CHECK ni otra regla
   no revisada rechaza una cuenta sin Acceso; si la rechaza, XACT_ABORT
   deshace todo. */
DECLARE @tipo nvarchar(200), @nulo bit;
SELECT @nulo = c.is_nullable,
       @tipo = QUOTENAME(TYPE_NAME(c.system_type_id)) + N'(' + CASE WHEN c.max_length = -1 THEN N'max'
                ELSE CONVERT(nvarchar(10), c.max_length / CASE WHEN TYPE_NAME(c.system_type_id) LIKE N'n%' THEN 2 ELSE 1 END) END + N')'
               + ISNULL(N' COLLATE ' + c.collation_name, N'')
FROM sys.columns AS c WHERE c.object_id = OBJECT_ID(N'dbo.UsuariosAdmin', N'U') AND c.name = N'Acceso';
IF @nulo = 0
BEGIN
    EXEC (N'ALTER TABLE dbo.UsuariosAdmin ALTER COLUMN Acceso ' + @tipo + N' NULL;');
    EXEC sys.sp_addextendedproperty @name = N'migracion53_acceso_era_not_null', @value = N'1',
         @level0type = N'SCHEMA', @level0name = N'dbo', @level1type = N'TABLE', @level1name = N'UsuariosAdmin',
         @level2type = N'COLUMN', @level2name = N'Acceso';
END;
EXEC (N'INSERT dbo.UsuariosAdmin (Usuario, CorreoUsuario, NombreSolicitante, Acceso) VALUES (N''SQL53\PRUEBA'', NULL, NULL, NULL);
       DELETE dbo.UsuariosAdmin WHERE Usuario = N''SQL53\PRUEBA'' AND Acceso IS NULL;');
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. Catalogos ----------
   Codigo en mayusculas ASCII: lo compara el sitio y lo escribe un DBA. */
CREATE TABLE adm.Modulo
(
    IdModulo      int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Modulo PRIMARY KEY CLUSTERED,
    Codigo        varchar(30)   NOT NULL
                  CONSTRAINT CK_Modulo_Codigo CHECK (Codigo COLLATE Latin1_General_BIN2 NOT LIKE '%[^A-Z0-9_]%' AND LEN(Codigo) > 0),
    Nombre        nvarchar(100) NOT NULL,
    Descripcion   nvarchar(500) NULL,
    Activo        bit           NOT NULL CONSTRAINT DF_Modulo_Activo DEFAULT (1),
    Orden         int           NOT NULL CONSTRAINT DF_Modulo_Orden DEFAULT (100),
    CreadoPor     nvarchar(256) NOT NULL,
    CreadoUtc     datetime2(0)  NOT NULL CONSTRAINT DF_Modulo_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    ModificadoPor nvarchar(256) NULL,
    ModificadoUtc datetime2(0)  NULL
);
CREATE UNIQUE INDEX UX_Modulo_Codigo ON adm.Modulo (Codigo);

CREATE TABLE adm.RolModulo
(
    IdRolModulo      int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_RolModulo PRIMARY KEY CLUSTERED,
    IdModulo         int           NOT NULL CONSTRAINT FK_RolModulo_Modulo REFERENCES adm.Modulo (IdModulo),
    Codigo           varchar(30)   NOT NULL
                     CONSTRAINT CK_RolModulo_Codigo CHECK (Codigo COLLATE Latin1_General_BIN2 NOT LIKE '%[^A-Z0-9_]%' AND LEN(Codigo) > 0),
    Nombre           nvarchar(100) NOT NULL,
    Descripcion      nvarchar(500) NULL,
    Nivel            tinyint       NULL,
    AdministraModulo bit           NOT NULL CONSTRAINT DF_RolModulo_Administra DEFAULT (0),
    Activo           bit           NOT NULL CONSTRAINT DF_RolModulo_Activo DEFAULT (1),
    CreadoPor        nvarchar(256) NOT NULL,
    CreadoUtc        datetime2(0)  NOT NULL CONSTRAINT DF_RolModulo_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    ModificadoPor    nvarchar(256) NULL,
    ModificadoUtc    datetime2(0)  NULL,
    -- Un permiso suelto (sin nivel) no administra nada: administrar es de un rol.
    CONSTRAINT CK_RolModulo_Administra CHECK (AdministraModulo = 0 OR Nivel IS NOT NULL)
);
CREATE UNIQUE INDEX UX_RolModulo_Codigo ON adm.RolModulo (IdModulo, Codigo);
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. Asignaciones y bitacora ----------
   El CHECK de Usuario es el de inc.UsuarioRol y adm.GlpiUsuario:
   DOMINIO\CUENTA en mayusculas, sin espacios, @, / ni caracteres de control;
   BIN2 porque con la intercalacion CI el CHECK de mayusculas no veria nada. */
CREATE TABLE adm.UsuarioRolGlobal
(
    IdUsuarioRolGlobal int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_UsuarioRolGlobal PRIMARY KEY CLUSTERED,
    Usuario       nvarchar(256) NOT NULL
                  CONSTRAINT CK_UsuarioRolGlobal_Usuario CHECK (
                      CHARINDEX(N'\', Usuario) > 1 AND CHARINDEX(N'\', Usuario) < LEN(Usuario)
                      AND CHARINDEX(N'\', Usuario, CHARINDEX(N'\', Usuario) + 1) = 0
                      AND Usuario NOT LIKE N'%[ @/]%'
                      AND PATINDEX(N'%[' + NCHAR(0) + N'-' + NCHAR(31) + NCHAR(127) + N'-' + NCHAR(160) + N']%', Usuario COLLATE Latin1_General_BIN2) = 0
                      AND Usuario COLLATE Latin1_General_BIN2 = UPPER(Usuario) COLLATE Latin1_General_BIN2),
    Rol           varchar(12)   NOT NULL CONSTRAINT CK_UsuarioRolGlobal_Rol CHECK (Rol IN ('ADM')),
    Activo        bit           NOT NULL,
    Motivo        nvarchar(500) NOT NULL CONSTRAINT CK_UsuarioRolGlobal_Motivo CHECK (LEN(LTRIM(RTRIM(Motivo))) > 0),
    AltaPor       nvarchar(256) NOT NULL,
    AltaUtc       datetime2(0)  NOT NULL CONSTRAINT DF_UsuarioRolGlobal_AltaUtc DEFAULT (SYSUTCDATETIME()),
    BajaPor       nvarchar(256) NULL,
    BajaUtc       datetime2(0)  NULL,
    ModificadoPor nvarchar(256) NULL,
    ModificadoUtc datetime2(0)  NULL,
    Version       rowversion    NOT NULL
);
CREATE UNIQUE INDEX UX_UsuarioRolGlobal ON adm.UsuarioRolGlobal (Usuario, Rol) INCLUDE (Activo);

CREATE TABLE adm.UsuarioModuloRol
(
    IdUsuarioModuloRol int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_UsuarioModuloRol PRIMARY KEY CLUSTERED,
    Usuario       nvarchar(256) NOT NULL
                  CONSTRAINT CK_UsuarioModuloRol_Usuario CHECK (
                      CHARINDEX(N'\', Usuario) > 1 AND CHARINDEX(N'\', Usuario) < LEN(Usuario)
                      AND CHARINDEX(N'\', Usuario, CHARINDEX(N'\', Usuario) + 1) = 0
                      AND Usuario NOT LIKE N'%[ @/]%'
                      AND PATINDEX(N'%[' + NCHAR(0) + N'-' + NCHAR(31) + NCHAR(127) + N'-' + NCHAR(160) + N']%', Usuario COLLATE Latin1_General_BIN2) = 0
                      AND Usuario COLLATE Latin1_General_BIN2 = UPPER(Usuario) COLLATE Latin1_General_BIN2),
    IdRolModulo   int           NOT NULL CONSTRAINT FK_UsuarioModuloRol_Rol REFERENCES adm.RolModulo (IdRolModulo),
    Activo        bit           NOT NULL,
    Motivo        nvarchar(500) NOT NULL CONSTRAINT CK_UsuarioModuloRol_Motivo CHECK (LEN(LTRIM(RTRIM(Motivo))) > 0),
    AltaPor       nvarchar(256) NOT NULL,
    AltaUtc       datetime2(0)  NOT NULL CONSTRAINT DF_UsuarioModuloRol_AltaUtc DEFAULT (SYSUTCDATETIME()),
    BajaPor       nvarchar(256) NULL,
    BajaUtc       datetime2(0)  NULL,
    ModificadoPor nvarchar(256) NULL,
    ModificadoUtc datetime2(0)  NULL,
    Version       rowversion    NOT NULL
);
-- Una fila por cuenta y rol: reactivar reusa la fila, asi no hay dos activas.
CREATE UNIQUE INDEX UX_UsuarioModuloRol ON adm.UsuarioModuloRol (Usuario, IdRolModulo) INCLUDE (Activo);
CREATE INDEX IX_UsuarioModuloRol_Rol ON adm.UsuarioModuloRol (IdRolModulo) INCLUDE (Usuario, Activo);

-- Codigos y no llaves: la bitacora se lee sola aunque un rol cambie de nombre.
CREATE TABLE adm.UsuarioModuloRolEvento
(
    IdEvento      int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_UsuarioModuloRolEvento PRIMARY KEY CLUSTERED,
    Usuario       nvarchar(256) NOT NULL,
    Ambito        varchar(10)   NOT NULL CONSTRAINT CK_UMREvento_Ambito CHECK (Ambito IN ('GLOBAL', 'MODULO', 'DIRECTORIO')),
    Modulo        varchar(30)   NULL,
    Rol           varchar(30)   NULL,
    Evento        varchar(16)   NOT NULL
                  CONSTRAINT CK_UMREvento_Evento CHECK (Evento IN ('ALTA', 'BAJA', 'REACTIVACION', 'CAMBIO', 'INICIALIZACION', 'MIGRACION', 'DIRECTORIO')),
    ValorAnterior nvarchar(400) NULL,
    ValorNuevo    nvarchar(400) NULL,
    Actor         nvarchar(256) NOT NULL CONSTRAINT CK_UMREvento_Actor CHECK (LEN(LTRIM(RTRIM(Actor))) > 0),
    FechaUtc      datetime2(0)  NOT NULL CONSTRAINT DF_UMREvento_Fecha DEFAULT (SYSUTCDATETIME()),
    Motivo        nvarchar(500) NOT NULL,
    Origen        nvarchar(100) NOT NULL CONSTRAINT DF_UMREvento_Origen DEFAULT (N'SITIO')
);
CREATE INDEX IX_UMREvento_Usuario ON adm.UsuarioModuloRolEvento (Usuario, IdEvento);
CREATE INDEX IX_UMREvento_Modulo ON adm.UsuarioModuloRolEvento (Modulo, IdEvento);
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE TYPE adm.CodigoAutorizacionTipo AS TABLE (Codigo varchar(30) NOT NULL PRIMARY KEY);
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE TYPE adm.AsignacionAutorizacionTipo AS TABLE (Modulo varchar(30) NOT NULL, Rol varchar(30) NOT NULL, PRIMARY KEY (Modulo, Rol));
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. Lectura ----------
   tvf_Autorizacion_Cuenta: la cuenta normalizada o ninguna fila (falla
   cerrado). Es la regla del CHECK, para no repetirla en cada procedimiento. */
CREATE FUNCTION adm.tvf_Autorizacion_Cuenta (@Usuario nvarchar(4000))
RETURNS TABLE
AS
RETURN
    SELECT Cuenta = CONVERT(nvarchar(256), c.u)
    FROM (SELECT u = UPPER(LTRIM(RTRIM(@Usuario)))) AS c
    WHERE c.u IS NOT NULL AND LEN(c.u) BETWEEN 3 AND 256
      AND CHARINDEX(N'\', c.u) > 1 AND CHARINDEX(N'\', c.u) < LEN(c.u)
      AND CHARINDEX(N'\', c.u, CHARINDEX(N'\', c.u) + 1) = 0
      AND c.u NOT LIKE N'%[ @/]%'
      AND PATINDEX(N'%[' + NCHAR(0) + N'-' + NCHAR(31) + NCHAR(127) + N'-' + NCHAR(160) + N']%', c.u COLLATE Latin1_General_BIN2) = 0;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Lo vigente: el ADM global (Modulo NULL) y cada rol de modulo activo, de
   un rol activo y de un modulo activo. Un modulo inactivo no lo abre ni el
   ADM global: eso lo decide quien lee (el sitio y inc.tvf_Acceso) con la
   lista de modulos activos. */
CREATE FUNCTION adm.tvf_Autorizacion_Vigente (@Usuario nvarchar(4000))
RETURNS TABLE
AS
RETURN
    SELECT Ambito = CONVERT(varchar(10), 'GLOBAL'), Modulo = CONVERT(varchar(30), NULL), Rol = CONVERT(varchar(30), g.Rol),
           Nivel = CONVERT(tinyint, NULL), AdministraModulo = CONVERT(bit, 1)
    FROM adm.tvf_Autorizacion_Cuenta(@Usuario) AS c
    JOIN adm.UsuarioRolGlobal AS g ON g.Usuario = c.Cuenta AND g.Activo = 1
    UNION ALL
    SELECT 'MODULO', m.Codigo, r.Codigo, r.Nivel, r.AdministraModulo
    FROM adm.tvf_Autorizacion_Cuenta(@Usuario) AS c
    JOIN adm.UsuarioModuloRol AS a ON a.Usuario = c.Cuenta AND a.Activo = 1
    JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo AND r.Activo = 1
    JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo AND m.Activo = 1;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Lo llama el sitio una vez por request (App_Code/AccesoModulo.cs): lo
-- vigente de la cuenta y los modulos activos (para el ADM global).
CREATE PROCEDURE adm.usp_Autorizacion_Cuenta
    @Usuario nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT v.Ambito, v.Modulo, v.Rol, v.Nivel, v.AdministraModulo FROM adm.tvf_Autorizacion_Vigente(@Usuario) AS v;
    SELECT m.Codigo FROM adm.Modulo AS m WHERE m.Activo = 1 ORDER BY m.Orden, m.Codigo;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE adm.usp_Autorizacion_Catalogo
AS
BEGIN
    SET NOCOUNT ON;
    SELECT m.Codigo, m.Nombre, m.Descripcion, m.Activo, m.Orden FROM adm.Modulo AS m ORDER BY m.Orden, m.Codigo;
    SELECT Modulo = m.Codigo, Rol = r.Codigo, r.Nombre, r.Descripcion, r.Nivel, r.AdministraModulo, r.Activo
    FROM adm.RolModulo AS r JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
    ORDER BY m.Orden, m.Codigo, CASE WHEN r.Nivel IS NULL THEN 1 ELSE 0 END, r.Nivel, r.Codigo;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 4. Puente con dbo.UsuariosAdmin.Acceso ----------
   Lo que Acceso debe decir para una cuenta (normalizada) segun el modelo
   central. No mira Modulo.Activo: mientras Iniciativas lea Acceso, apagar
   el modulo no tendria a quien avisar (ver PUENTE en la cabecera). */
CREATE FUNCTION adm.tvf_Autorizacion_AccesoDerivado (@Cuenta nvarchar(256))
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
                             WHERE a.Usuario = @Cuenta AND a.Activo = 1 AND m.Codigo = 'INICIATIVAS' AND r.Codigo = 'INITIATIVE_HANDLER') THEN N'MOD'
           END);
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Solo toca las filas de ESA cuenta y solo si cambian:
   derivado ADM o MOD => todas sus filas con ese valor; derivado NULL => solo
   las filas que hoy dicen ADM o MOD pasan a NULL (un VIEWER u otro valor ya
   no da nada en RolAdmin, igual que NULL). */
CREATE PROCEDURE adm.usp_Autorizacion_SincronizarAcceso
    @Cuenta nvarchar(256)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @derivado nvarchar(3) = (SELECT Acceso FROM adm.tvf_Autorizacion_AccesoDerivado(@Cuenta));
    UPDATE dbo.UsuariosAdmin
    SET Acceso = @derivado
    WHERE UPPER(LTRIM(RTRIM(Usuario))) = @Cuenta
      AND ((@derivado IS NOT NULL AND ISNULL(UPPER(LTRIM(RTRIM(Acceso))), N'') <> @derivado)
        OR (@derivado IS NULL AND UPPER(LTRIM(RTRIM(Acceso))) IN (N'ADM', N'MOD')));
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Rol efectivo = RolAdmin.Resolver sobre TODAS las filas de la cuenta: ADM
   si todas dicen ADM, MOD si todas son ADM/MOD y alguna MOD, si no nada.
   Antes = despues - inserted + deleted, por conteos (la tabla no tiene
   llave). Solo se rechaza si el efectivo CAMBIA y no queda en lo derivado:
   asi una cuenta que ya no coincidia (forma invalida, filas mezcladas) se
   puede renombrar o borrar, y _SincronizarAcceso pasa siempre. No es una
   frontera de seguridad (la cuenta del sitio no escribe esta tabla): evita
   que una edicion a mano de Acceso cambie permisos sin dejar rastro. */
CREATE TRIGGER dbo.tr_UsuariosAdmin_AccesoCentral ON dbo.UsuariosAdmin
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    IF EXISTS (
        SELECT 1
        FROM (SELECT Clave = UPPER(LTRIM(RTRIM(Usuario))) FROM inserted
              UNION SELECT UPPER(LTRIM(RTRIM(Usuario))) FROM deleted) AS k
        CROSS APPLY (SELECT F = COUNT(*), A = ISNULL(SUM(CASE WHEN UPPER(LTRIM(RTRIM(Acceso))) = N'ADM' THEN 1 ELSE 0 END), 0),
                            M = ISNULL(SUM(CASE WHEN UPPER(LTRIM(RTRIM(Acceso))) = N'MOD' THEN 1 ELSE 0 END), 0)
                     FROM dbo.UsuariosAdmin WHERE UPPER(LTRIM(RTRIM(Usuario))) = k.Clave) AS d
        CROSS APPLY (SELECT F = COUNT(*), A = ISNULL(SUM(CASE WHEN UPPER(LTRIM(RTRIM(Acceso))) = N'ADM' THEN 1 ELSE 0 END), 0),
                            M = ISNULL(SUM(CASE WHEN UPPER(LTRIM(RTRIM(Acceso))) = N'MOD' THEN 1 ELSE 0 END), 0)
                     FROM inserted WHERE UPPER(LTRIM(RTRIM(Usuario))) = k.Clave) AS i
        CROSS APPLY (SELECT F = COUNT(*), A = ISNULL(SUM(CASE WHEN UPPER(LTRIM(RTRIM(Acceso))) = N'ADM' THEN 1 ELSE 0 END), 0),
                            M = ISNULL(SUM(CASE WHEN UPPER(LTRIM(RTRIM(Acceso))) = N'MOD' THEN 1 ELSE 0 END), 0)
                     FROM deleted WHERE UPPER(LTRIM(RTRIM(Usuario))) = k.Clave) AS b
        CROSS APPLY (SELECT Despues = CASE WHEN d.F = 0 THEN N'-' WHEN d.A = d.F THEN N'ADM' WHEN d.A + d.M = d.F THEN N'MOD' ELSE N'-' END,
                            Antes = CASE WHEN d.F - i.F + b.F = 0 THEN N'-'
                                         WHEN d.A - i.A + b.A = d.F - i.F + b.F THEN N'ADM'
                                         WHEN d.A - i.A + b.A + d.M - i.M + b.M = d.F - i.F + b.F THEN N'MOD' ELSE N'-' END) AS e
        OUTER APPLY adm.tvf_Autorizacion_AccesoDerivado(k.Clave) AS x
        WHERE k.Clave IS NOT NULL AND e.Antes <> e.Despues AND e.Despues <> ISNULL(x.Acceso, N'-'))
        THROW 51716, N'Acceso lo decide la autorizacion central: cambia el rol con adm.usp_Autorizacion_Asignar / _Global (sql/53).', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 5. Listar e historial ----------
   @Modulo NULL: todo, solo ADM global. @Modulo dado: solo ese modulo, para
   el ADM global o quien lo administra. Version = la mayor rowversion de las
   filas de la cuenta en ese modulo: es la que _Asignar espera de vuelta. */
CREATE PROCEDURE adm.usp_Autorizacion_Listar
    @Actor  nvarchar(4000),
    @Modulo varchar(30) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @global bit = CASE WHEN EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Vigente(@Actor) WHERE Ambito = 'GLOBAL') THEN 1 ELSE 0 END;
    IF @Modulo IS NULL AND @global = 0
        THROW 51701, N'Solo un administrador global (ADM) puede ver todas las asignaciones.', 1;
    IF @Modulo IS NOT NULL AND @global = 0
       AND NOT EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Vigente(@Actor) WHERE Modulo = @Modulo AND AdministraModulo = 1)
        THROW 51701, N'No administras ese modulo.', 1;
    IF @Modulo IS NOT NULL AND NOT EXISTS (SELECT 1 FROM adm.Modulo WHERE Codigo = @Modulo)
        THROW 51704, N'Modulo inexistente.', 1;

    DECLARE @cuentas TABLE (Cuenta nvarchar(256) NOT NULL PRIMARY KEY);
    IF @Modulo IS NULL
        INSERT @cuentas (Cuenta)
        SELECT c.Cuenta FROM dbo.UsuariosAdmin AS u CROSS APPLY adm.tvf_Autorizacion_Cuenta(u.Usuario) AS c
        UNION SELECT Usuario FROM adm.UsuarioRolGlobal
        UNION SELECT Usuario FROM adm.UsuarioModuloRol;
    ELSE
        INSERT @cuentas (Cuenta)
        SELECT DISTINCT a.Usuario FROM adm.UsuarioModuloRol AS a
        JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
        JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
        WHERE m.Codigo = @Modulo;

    SELECT Usuario = x.Cuenta, d.Nombre, d.Correo, FilasDirectorio = ISNULL(d.Filas, 0),
           AdmGlobal = CONVERT(bit, CASE WHEN g.Activo = 1 THEN 1 ELSE 0 END),
           VersionGlobal = CONVERT(binary(8), g.Version),
           VersionModulo = (SELECT MAX(CONVERT(binary(8), a.Version)) FROM adm.UsuarioModuloRol AS a
                            JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
                            JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
                            WHERE a.Usuario = x.Cuenta AND m.Codigo = @Modulo)
    FROM @cuentas AS x
    OUTER APPLY (SELECT Filas = COUNT(*), Nombre = MIN(LTRIM(RTRIM(u.NombreSolicitante))), Correo = MIN(LTRIM(RTRIM(u.CorreoUsuario)))
                 FROM dbo.UsuariosAdmin AS u WHERE UPPER(LTRIM(RTRIM(u.Usuario))) = x.Cuenta) AS d
    LEFT JOIN adm.UsuarioRolGlobal AS g ON g.Usuario = x.Cuenta AND g.Rol = 'ADM'
    ORDER BY x.Cuenta;

    SELECT a.Usuario, Modulo = m.Codigo, Rol = r.Codigo, r.Nivel, a.Activo, a.Motivo, a.AltaPor, a.AltaUtc,
           a.BajaPor, a.BajaUtc, a.ModificadoUtc, Version = CONVERT(binary(8), a.Version)
    FROM adm.UsuarioModuloRol AS a
    JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
    JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
    JOIN @cuentas AS x ON x.Cuenta = a.Usuario
    WHERE @Modulo IS NULL OR m.Codigo = @Modulo
    ORDER BY a.Usuario, m.Orden, m.Codigo, r.Nivel, r.Codigo;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE adm.usp_Autorizacion_Historial
    @Actor   nvarchar(4000),
    @Usuario nvarchar(4000),
    @Modulo  varchar(30) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @global bit = CASE WHEN EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Vigente(@Actor) WHERE Ambito = 'GLOBAL') THEN 1 ELSE 0 END;
    IF @global = 0 AND (@Modulo IS NULL
        OR NOT EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Vigente(@Actor) WHERE Modulo = @Modulo AND AdministraModulo = 1))
        THROW 51701, N'No puedes ver ese historial.', 1;
    DECLARE @u nvarchar(256) = (SELECT Cuenta FROM adm.tvf_Autorizacion_Cuenta(@Usuario));
    IF @u IS NULL THROW 51702, N'Cuenta invalida: se esperaba DOMINIO\cuenta.', 1;
    SELECT TOP (1000) e.IdEvento, e.Ambito, e.Modulo, e.Rol, e.Evento, e.ValorAnterior, e.ValorNuevo, e.Actor, e.FechaUtc, e.Motivo, e.Origen
    FROM adm.UsuarioModuloRolEvento AS e
    WHERE e.Usuario = @u AND (@Modulo IS NULL OR e.Modulo = @Modulo)
    ORDER BY e.IdEvento DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 6. Asignar ----------
   Fija el estado de la cuenta en los modulos de @Modulos: quedan activos
   exactamente los roles de @Roles (de esos modulos) y se desactiva el resto.
   Crea la cuenta en el directorio si no tiene fila. Todo o nada.
   @Version: la VersionModulo que vio quien edita, la mayor de las filas de
   la cuenta en esos modulos (NULL = no tenia ninguna). Otra = 51707.
   @Nombre/@Correo: al crear la cuenta en el directorio; despues solo los
   cambia un ADM global (un administrador de modulo no edita el directorio). */
CREATE PROCEDURE adm.usp_Autorizacion_Asignar
    @Actor        nvarchar(4000),
    @Usuario      nvarchar(4000),
    @Nombre       nvarchar(4000),
    @Correo       nvarchar(4000),
    @Motivo       nvarchar(4000),
    @Modulos      adm.CodigoAutorizacionTipo READONLY,
    @Roles        adm.AsignacionAutorizacionTipo READONLY,
    @Version      binary(8),
    @VersionNueva binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @VersionNueva = NULL;
    DECLARE @a nvarchar(256) = (SELECT Cuenta FROM adm.tvf_Autorizacion_Cuenta(@Actor));
    DECLARE @u nvarchar(256) = (SELECT Cuenta FROM adm.tvf_Autorizacion_Cuenta(@Usuario));
    DECLARE @n nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Nombre)), N'');
    DECLARE @c nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Correo)), N'');
    DECLARE @m nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Motivo)), N'');
    IF @a IS NULL THROW 51701, N'Actor invalido.', 1;
    IF @u IS NULL OR LEN(@u) > ISNULL(NULLIF(COLUMNPROPERTY(OBJECT_ID(N'dbo.UsuariosAdmin'), N'Usuario', N'charmaxlen'), -1), 4000)
        THROW 51702, N'Cuenta invalida: se esperaba DOMINIO\cuenta, sin espacios, @, / ni caracteres de control.', 1;
    IF @m IS NULL THROW 51703, N'Falta el motivo.', 1;
    IF LEN(@m) > 500 OR LEN(@n) > 255 OR LEN(@c) > 255 THROW 51709, N'Nombre (255), correo (255) o motivo (500) demasiado largo.', 1;
    IF NOT EXISTS (SELECT 1 FROM @Modulos) THROW 51715, N'No se indico ningun modulo.', 1;
    IF EXISTS (SELECT 1 FROM @Modulos AS x LEFT JOIN adm.Modulo AS m ON m.Codigo = x.Codigo AND m.Activo = 1 WHERE m.IdModulo IS NULL)
        THROW 51704, N'Modulo inexistente o inactivo.', 1;
    IF EXISTS (SELECT 1 FROM @Roles AS x
               LEFT JOIN @Modulos AS y ON y.Codigo = x.Modulo
               LEFT JOIN adm.Modulo AS m ON m.Codigo = x.Modulo
               LEFT JOIN adm.RolModulo AS r ON r.IdModulo = m.IdModulo AND r.Codigo = x.Rol AND r.Activo = 1
               WHERE y.Codigo IS NULL OR r.IdRolModulo IS NULL)
        THROW 51705, N'Rol inexistente, inactivo o de un modulo que no se esta asignando.', 1;
    IF EXISTS (SELECT 1 FROM @Roles AS x JOIN adm.Modulo AS m ON m.Codigo = x.Modulo
               JOIN adm.RolModulo AS r ON r.IdModulo = m.IdModulo AND r.Codigo = x.Rol
               WHERE r.Nivel IS NOT NULL GROUP BY x.Modulo HAVING COUNT(*) > 1)
        THROW 51713, N'Solo un rol de nivel por modulo.', 1;
    DECLARE @global bit = CASE WHEN EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Vigente(@a) WHERE Ambito = 'GLOBAL') THEN 1 ELSE 0 END;
    IF @global = 0 AND EXISTS (SELECT 1 FROM @Modulos AS x
                               WHERE NOT EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Vigente(@a) AS v
                                                 WHERE v.Modulo = x.Codigo AND v.AdministraModulo = 1))
        THROW 51701, N'No administras alguno de esos modulos.', 1;
    IF @u = @a THROW 51710, N'No puedes cambiar tu propia cuenta: lo hace otro administrador.', 1;

    BEGIN TRY
        BEGIN TRAN;
            -- Estado actual de la cuenta en esos modulos (bloqueado hasta el COMMIT).
            DECLARE @actual TABLE (IdRolModulo int PRIMARY KEY, IdUsuarioModuloRol int NULL, Activo bit NULL, Modulo varchar(30), Rol varchar(30), Deseado bit);
            INSERT @actual (IdRolModulo, IdUsuarioModuloRol, Activo, Modulo, Rol, Deseado)
            SELECT r.IdRolModulo, a.IdUsuarioModuloRol, a.Activo, m.Codigo, r.Codigo,
                   CASE WHEN EXISTS (SELECT 1 FROM @Roles AS x WHERE x.Modulo = m.Codigo AND x.Rol = r.Codigo) THEN 1 ELSE 0 END
            FROM @Modulos AS y
            JOIN adm.Modulo AS m ON m.Codigo = y.Codigo
            JOIN adm.RolModulo AS r ON r.IdModulo = m.IdModulo
            LEFT JOIN adm.UsuarioModuloRol AS a WITH (UPDLOCK, HOLDLOCK) ON a.IdRolModulo = r.IdRolModulo AND a.Usuario = @u;
            DECLARE @ver binary(8) = (SELECT MAX(CONVERT(binary(8), a.Version)) FROM adm.UsuarioModuloRol AS a
                                      JOIN @actual AS x ON x.IdUsuarioModuloRol = a.IdUsuarioModuloRol);
            IF ISNULL(@ver, 0x) <> ISNULL(@Version, 0x)
                THROW 51707, N'Otro usuario cambio esta cuenta: recarga la lista.', 1;

            -- Directorio.
            DECLARE @cambios int = 0;
            IF NOT EXISTS (SELECT 1 FROM dbo.UsuariosAdmin WITH (UPDLOCK, HOLDLOCK) WHERE UPPER(LTRIM(RTRIM(Usuario))) = @u)
            BEGIN
                IF @c IS NULL AND COLUMNPROPERTY(OBJECT_ID(N'dbo.UsuariosAdmin'), N'CorreoUsuario', N'AllowsNull') = 0
                    THROW 51714, N'La cuenta no esta en el directorio y falta su correo.', 1;
                INSERT dbo.UsuariosAdmin (Usuario, CorreoUsuario, NombreSolicitante, Acceso) VALUES (@u, @c, @n, NULL);
                INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Evento, ValorNuevo, Actor, Motivo)
                VALUES (@u, 'DIRECTORIO', 'ALTA', LEFT(N'nombre=' + ISNULL(@n, N'') + N'; correo=' + ISNULL(@c, N''), 400), @a, @m);
                SET @cambios += 1;
            END
            ELSE IF @global = 1 AND (@n IS NOT NULL OR @c IS NOT NULL)
            BEGIN
                DECLARE @nAnt nvarchar(4000), @cAnt nvarchar(4000);
                SELECT @nAnt = MIN(LTRIM(RTRIM(NombreSolicitante))), @cAnt = MIN(LTRIM(RTRIM(CorreoUsuario)))
                FROM dbo.UsuariosAdmin WHERE UPPER(LTRIM(RTRIM(Usuario))) = @u;
                IF (@n IS NOT NULL AND ISNULL(@nAnt, N'') <> @n) OR (@c IS NOT NULL AND ISNULL(@cAnt, N'') <> @c)
                BEGIN
                    UPDATE dbo.UsuariosAdmin
                    SET NombreSolicitante = ISNULL(@n, NombreSolicitante), CorreoUsuario = ISNULL(@c, CorreoUsuario)
                    WHERE UPPER(LTRIM(RTRIM(Usuario))) = @u;
                    INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Evento, ValorAnterior, ValorNuevo, Actor, Motivo)
                    VALUES (@u, 'DIRECTORIO', 'CAMBIO',
                            LEFT(N'nombre=' + ISNULL(@nAnt, N'') + N'; correo=' + ISNULL(@cAnt, N''), 400),
                            LEFT(N'nombre=' + ISNULL(ISNULL(@n, @nAnt), N'') + N'; correo=' + ISNULL(ISNULL(@c, @cAnt), N''), 400), @a, @m);
                    SET @cambios += 1;
                END;
            END;

            -- Bajas.
            UPDATE a SET Activo = 0, Motivo = @m, BajaPor = @a, BajaUtc = SYSUTCDATETIME(), ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME()
            FROM adm.UsuarioModuloRol AS a JOIN @actual AS x ON x.IdUsuarioModuloRol = a.IdUsuarioModuloRol
            WHERE x.Activo = 1 AND x.Deseado = 0;
            INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Modulo, Rol, Evento, ValorAnterior, ValorNuevo, Actor, Motivo)
            SELECT @u, 'MODULO', x.Modulo, x.Rol, 'BAJA', N'activo', N'inactivo', @a, @m FROM @actual AS x WHERE x.Activo = 1 AND x.Deseado = 0;
            SET @cambios += @@ROWCOUNT;
            -- Reactivaciones.
            UPDATE a SET Activo = 1, Motivo = @m, BajaPor = NULL, BajaUtc = NULL, ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME()
            FROM adm.UsuarioModuloRol AS a JOIN @actual AS x ON x.IdUsuarioModuloRol = a.IdUsuarioModuloRol
            WHERE x.Activo = 0 AND x.Deseado = 1;
            INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Modulo, Rol, Evento, ValorAnterior, ValorNuevo, Actor, Motivo)
            SELECT @u, 'MODULO', x.Modulo, x.Rol, 'REACTIVACION', N'inactivo', N'activo', @a, @m FROM @actual AS x WHERE x.Activo = 0 AND x.Deseado = 1;
            SET @cambios += @@ROWCOUNT;
            -- Altas.
            INSERT adm.UsuarioModuloRol (Usuario, IdRolModulo, Activo, Motivo, AltaPor)
            SELECT @u, x.IdRolModulo, 1, @m, @a FROM @actual AS x WHERE x.IdUsuarioModuloRol IS NULL AND x.Deseado = 1;
            INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Modulo, Rol, Evento, ValorNuevo, Actor, Motivo)
            SELECT @u, 'MODULO', x.Modulo, x.Rol, 'ALTA', N'activo', @a, @m FROM @actual AS x WHERE x.IdUsuarioModuloRol IS NULL AND x.Deseado = 1;
            SET @cambios += @@ROWCOUNT;

            IF @cambios = 0 THROW 51708, N'Sin cambios.', 1;
            IF EXISTS (SELECT 1 FROM @Modulos WHERE Codigo = 'INICIATIVAS')
                EXEC adm.usp_Autorizacion_SincronizarAcceso @Cuenta = @u;
            SELECT @VersionNueva = MAX(CONVERT(binary(8), a.Version)) FROM adm.UsuarioModuloRol AS a
            JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
            JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
            JOIN @Modulos AS y ON y.Codigo = m.Codigo
            WHERE a.Usuario = @u;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @VersionNueva = NULL;
        -- Dos altas simultaneas de la misma cuenta y rol chocan con el indice unico.
        IF ERROR_NUMBER() IN (2601, 2627) THROW 51707, N'Otro usuario cambio esta cuenta: recarga la lista.', 1;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 7. ADM global ----------
   Solo otro ADM global; nunca la propia cuenta. La cuenta debe estar en el
   directorio. @Version: la VersionGlobal que vio (NULL = nunca fue ADM). */
CREATE PROCEDURE adm.usp_Autorizacion_Global
    @Actor        nvarchar(4000),
    @Usuario      nvarchar(4000),
    @Activo       bit,
    @Motivo       nvarchar(4000),
    @Version      binary(8),
    @VersionNueva binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @VersionNueva = NULL;
    DECLARE @a nvarchar(256) = (SELECT Cuenta FROM adm.tvf_Autorizacion_Cuenta(@Actor));
    DECLARE @u nvarchar(256) = (SELECT Cuenta FROM adm.tvf_Autorizacion_Cuenta(@Usuario));
    DECLARE @m nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Motivo)), N'');
    IF @a IS NULL OR NOT EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Vigente(@a) WHERE Ambito = 'GLOBAL')
        THROW 51701, N'Solo un administrador global (ADM) puede dar o quitar ADM.', 1;
    IF @u IS NULL THROW 51702, N'Cuenta invalida: se esperaba DOMINIO\cuenta.', 1;
    IF @Activo IS NULL THROW 51708, N'Falta el estado.', 1;
    IF @m IS NULL THROW 51703, N'Falta el motivo.', 1;
    IF LEN(@m) > 500 THROW 51709, N'Motivo (500) demasiado largo.', 1;
    IF @u = @a THROW 51710, N'No puedes cambiar tu propia cuenta: lo hace otro administrador.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.UsuariosAdmin WHERE UPPER(LTRIM(RTRIM(Usuario))) = @u)
        THROW 51706, N'La cuenta no esta en el directorio: registrala primero.', 1;

    BEGIN TRY
        BEGIN TRAN;
            DECLARE @id int, @act bit, @ver binary(8);
            SELECT @id = IdUsuarioRolGlobal, @act = Activo, @ver = CONVERT(binary(8), Version)
            FROM adm.UsuarioRolGlobal WITH (UPDLOCK, HOLDLOCK) WHERE Usuario = @u AND Rol = 'ADM';
            IF ISNULL(@ver, 0x) <> ISNULL(@Version, 0x) THROW 51707, N'Otro usuario cambio esta cuenta: recarga la lista.', 1;
            IF ISNULL(@act, 0) = @Activo THROW 51708, N'Sin cambios.', 1;
            IF @id IS NULL
                INSERT adm.UsuarioRolGlobal (Usuario, Rol, Activo, Motivo, AltaPor) VALUES (@u, 'ADM', 1, @m, @a);
            ELSE
                UPDATE adm.UsuarioRolGlobal
                SET Activo = @Activo, Motivo = @m, ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME(),
                    BajaPor = CASE WHEN @Activo = 0 THEN @a END, BajaUtc = CASE WHEN @Activo = 0 THEN SYSUTCDATETIME() END
                WHERE IdUsuarioRolGlobal = @id;
            INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Rol, Evento, ValorAnterior, ValorNuevo, Actor, Motivo)
            VALUES (@u, 'GLOBAL', 'ADM', CASE WHEN @id IS NULL THEN 'ALTA' WHEN @Activo = 1 THEN 'REACTIVACION' ELSE 'BAJA' END,
                    CASE WHEN @id IS NULL THEN NULL WHEN @act = 1 THEN N'activo' ELSE N'inactivo' END,
                    CASE WHEN @Activo = 1 THEN N'activo' ELSE N'inactivo' END, @a, @m);
            EXEC adm.usp_Autorizacion_SincronizarAcceso @Cuenta = @u;
            SELECT @VersionNueva = CONVERT(binary(8), Version) FROM adm.UsuarioRolGlobal WHERE Usuario = @u AND Rol = 'ADM';
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @VersionNueva = NULL;
        IF ERROR_NUMBER() IN (2601, 2627) THROW 51707, N'Otro usuario cambio esta cuenta: recarga la lista.', 1;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 8. Primer ADM global ----------
   La unica puerta que no pasa por un ADM, con los tres candados de
   inc.usp_UsuarioRol_Inicializar: db_owner (la cuenta del sitio no lo es y
   tiene DENY EXECUTE), bandera de sesion con EXACTAMENTE la cuenta, y ningun
   ADM global activo (tambien recupera el sistema si todos quedaron
   inactivos). Firma ORIGINAL_LOGIN(). */
CREATE PROCEDURE adm.usp_Autorizacion_Inicializar
    @Usuario nvarchar(4000),
    @Motivo  nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @u nvarchar(256) = (SELECT Cuenta FROM adm.tvf_Autorizacion_Cuenta(@Usuario));
    DECLARE @m nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Motivo)), N'');
    DECLARE @actor nvarchar(256) = ISNULL(NULLIF(ORIGINAL_LOGIN(), N''), N'(login desconocido)');
    DECLARE @bandera nvarchar(400) = CONVERT(nvarchar(400), SESSION_CONTEXT(N'adm_inicializar_global'));

    -- La bandera se consume siempre: repetir exige declararla otra vez.
    EXEC sys.sp_set_session_context N'adm_inicializar_global', NULL;

    IF ISNULL(IS_ROLEMEMBER(N'db_owner'), 0) <> 1
        THROW 51712, N'Inicializar el primer ADM global lo hace un db_owner (DBA), no el sitio.', 1;
    IF @u IS NULL THROW 51702, N'Cuenta invalida: se esperaba DOMINIO\cuenta.', 1;
    IF @bandera IS NULL OR UPPER(@bandera) COLLATE Latin1_General_BIN2 <> @u COLLATE Latin1_General_BIN2
       OR DATALENGTH(@bandera) <> DATALENGTH(@u)
        THROW 51712, N'Declara adm_inicializar_global = la misma cuenta DOMINIO\CUENTA en esta sesion.', 1;
    IF @m IS NULL THROW 51703, N'Falta el motivo.', 1;
    IF LEN(@m) > 500 THROW 51709, N'Motivo (500) demasiado largo.', 1;

    BEGIN TRY
        BEGIN TRAN;
            IF EXISTS (SELECT 1 FROM adm.UsuarioRolGlobal WITH (UPDLOCK, HOLDLOCK) WHERE Rol = 'ADM' AND Activo = 1)
                THROW 51711, N'Ya hay un ADM global activo: los roles los asigna el.', 1;
            IF NOT EXISTS (SELECT 1 FROM dbo.UsuariosAdmin WITH (UPDLOCK, HOLDLOCK) WHERE UPPER(LTRIM(RTRIM(Usuario))) = @u)
            BEGIN
                IF COLUMNPROPERTY(OBJECT_ID(N'dbo.UsuariosAdmin'), N'CorreoUsuario', N'AllowsNull') = 0
                    THROW 51714, N'La cuenta no esta en el directorio y CorreoUsuario es obligatorio: registrala primero.', 1;
                INSERT dbo.UsuariosAdmin (Usuario, CorreoUsuario, NombreSolicitante, Acceso) VALUES (@u, NULL, NULL, NULL);
                INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Evento, Actor, Motivo, Origen)
                VALUES (@u, 'DIRECTORIO', 'ALTA', @actor, @m, N'INICIALIZACION');
            END;
            DECLARE @id int, @act bit;
            SELECT @id = IdUsuarioRolGlobal, @act = Activo FROM adm.UsuarioRolGlobal WITH (UPDLOCK, HOLDLOCK) WHERE Usuario = @u AND Rol = 'ADM';
            IF @id IS NULL
                INSERT adm.UsuarioRolGlobal (Usuario, Rol, Activo, Motivo, AltaPor) VALUES (@u, 'ADM', 1, @m, @actor);
            ELSE
                UPDATE adm.UsuarioRolGlobal
                SET Activo = 1, Motivo = @m, BajaPor = NULL, BajaUtc = NULL, ModificadoPor = @actor, ModificadoUtc = SYSUTCDATETIME()
                WHERE IdUsuarioRolGlobal = @id;
            INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Rol, Evento, ValorAnterior, ValorNuevo, Actor, Motivo, Origen)
            VALUES (@u, 'GLOBAL', 'ADM', 'INICIALIZACION', CASE WHEN @id IS NULL THEN NULL ELSE N'inactivo' END, N'activo', @actor, @m, N'DBA');
            EXEC adm.usp_Autorizacion_SincronizarAcceso @Cuenta = @u;
        COMMIT;
        SELECT Usuario = @u, Rol = 'ADM', Firmado = @actor;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 9. Datos ----------
   Modulos que HOY tienen autorizacion propia. Las pestanas de tableros (SLA,
   Backlog, QA, QARE, Experiencia, ...) no tienen puerta: registrarlas aqui
   las cerraria a quien hoy las ve. Quedan fuera hasta que se decida. */
DECLARE @actor nvarchar(256) = ISNULL(NULLIF(ORIGINAL_LOGIN(), N''), N'(login desconocido)');
INSERT adm.Modulo (Codigo, Nombre, Descripcion, Orden, CreadoPor) VALUES
    ('INICIATIVAS', N'Administracion de iniciativas', N'admin/iniciativas.html y handlers admin_*', 10, @actor),
    ('INCIDENTES',  N'Gestion de incidentes',         N'incidentes/ y handlers incidentes_*', 20, @actor),
    ('GLPI',        N'Cargador GLPI',                 N'glpi/ y handlers glpi_* (pruebas)', 30, @actor);
-- INICIATIVAS: lo que hoy dan Acceso ADM y MOD (App_Code/RolAdmin.cs y AccesoAdmin).
--   INITIATIVE_HANDLER (MOD): entra a Administracion > Iniciativas y registra
--   iniciativas a nombre de los PO/SO que lo designan (Nueva solicitud, Mis
--   solicitudes, solicitar cambios); no hace lo exclusivo de ADM.
--   ADMIN (ADM): todo Iniciativas / Administracion y asigna roles de ESE modulo.
-- INCIDENTES: los cuatro roles de sql/51 y VeRestringidos como permiso aparte.
-- GLPI: hoy solo entra ADM; OPERADOR queda para abrirlo sin dar ADM (sql/49 no aplicada).
INSERT adm.RolModulo (IdModulo, Codigo, Nombre, Descripcion, Nivel, AdministraModulo, CreadoPor)
SELECT m.IdModulo, v.Codigo, v.Nombre, v.Descripcion, v.Nivel, v.Administra, @actor
FROM (VALUES
    ('INICIATIVAS', 'INITIATIVE_HANDLER', N'Gestor de iniciativas',   N'Hoy Acceso = MOD: registra iniciativas a nombre de PO/SO y pide cambios; no hace lo exclusivo de ADM.', CONVERT(tinyint, 1), CONVERT(bit, 0)),
    ('INICIATIVAS', 'ADMIN',            N'Administrador de Iniciativas', N'Hoy Acceso = ADM: todo Iniciativas / Administracion y asigna roles de Iniciativas. No da otros modulos.', 2, 1),
    ('INCIDENTES',  'LECTOR',           N'Lector',                    N'Ve incidentes.', 1, 0),
    ('INCIDENTES',  'RESPONDEDOR',      N'Respondedor',               N'Actualiza los incidentes en que participa.', 2, 0),
    ('INCIDENTES',  'COORDINADOR',      N'Coordinador',               N'Registra, actualiza y asigna.', 3, 0),
    ('INCIDENTES',  'ADMIN',            N'Administrador del modulo',  N'Todo lo del coordinador y asigna roles de Incidentes.', 4, 1),
    ('INCIDENTES',  'VER_RESTRINGIDOS', N'Ve incidentes restringidos', N'Permiso aparte: ve incidentes restringidos (seguridad).', NULL, 0),
    ('GLPI',        'OPERADOR',         N'Operador',                  N'Usa el cargador de GLPI.', 1, 0)
) AS v (Modulo, Codigo, Nombre, Descripcion, Nivel, Administra)
JOIN adm.Modulo AS m ON m.Codigo = v.Modulo;

-- Siembra desde Acceso con la regla de RolAdmin.Resolver: ADM si TODAS las
-- filas de la cuenta dicen ADM; MOD si todas son ADM o MOD y alguna MOD; si
-- no, nada. Solo cuentas con forma DOMINIO\CUENTA: las demas nunca coinciden
-- con la identidad de IIS y hoy tampoco entran.
DECLARE @semilla TABLE (Cuenta nvarchar(256) PRIMARY KEY, Rol varchar(3) NOT NULL);
INSERT @semilla (Cuenta, Rol)
SELECT c.Cuenta, CASE WHEN f.Adm = f.Filas THEN 'ADM' ELSE 'MOD' END
FROM (SELECT Clave = UPPER(LTRIM(RTRIM(u.Usuario))), Filas = COUNT(*),
             Adm = SUM(CASE WHEN UPPER(LTRIM(RTRIM(u.Acceso))) = N'ADM' THEN 1 ELSE 0 END),
             Modr = SUM(CASE WHEN UPPER(LTRIM(RTRIM(u.Acceso))) = N'MOD' THEN 1 ELSE 0 END)
      FROM dbo.UsuariosAdmin AS u GROUP BY UPPER(LTRIM(RTRIM(u.Usuario)))) AS f
CROSS APPLY adm.tvf_Autorizacion_Cuenta(f.Clave) AS c
WHERE f.Adm + f.Modr = f.Filas;

INSERT adm.UsuarioModuloRol (Usuario, IdRolModulo, Activo, Motivo, AltaPor)
SELECT s.Cuenta, r.IdRolModulo, 1, N'Migracion 53: ' + s.Rol + N' en dbo.UsuariosAdmin.Acceso', @actor
FROM @semilla AS s
JOIN adm.Modulo AS m ON m.Codigo = 'INICIATIVAS'
JOIN adm.RolModulo AS r ON r.IdModulo = m.IdModulo
                       AND r.Codigo = CASE s.Rol WHEN 'ADM' THEN 'ADMIN' ELSE 'INITIATIVE_HANDLER' END;
INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Modulo, Rol, Evento, ValorNuevo, Actor, Motivo, Origen)
SELECT Cuenta, 'MODULO', 'INICIATIVAS', CASE Rol WHEN 'ADM' THEN 'ADMIN' ELSE 'INITIATIVE_HANDLER' END,
       'MIGRACION', N'activo', @actor, N'Sembrado desde dbo.UsuariosAdmin.Acceso = ' + Rol, N'dbo.UsuariosAdmin.Acceso'
FROM @semilla;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 10. Permisos ---------- */
IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
BEGIN
    DENY INSERT, UPDATE, DELETE ON adm.Modulo                 TO [PROACTIVANETAD];
    DENY INSERT, UPDATE, DELETE ON adm.RolModulo              TO [PROACTIVANETAD];
    DENY INSERT, UPDATE, DELETE ON adm.UsuarioRolGlobal       TO [PROACTIVANETAD];
    DENY INSERT, UPDATE, DELETE ON adm.UsuarioModuloRol       TO [PROACTIVANETAD];
    DENY INSERT, UPDATE, DELETE ON adm.UsuarioModuloRolEvento TO [PROACTIVANETAD];
    DENY EXECUTE ON adm.usp_Autorizacion_Inicializar       TO [PROACTIVANETAD];
    DENY EXECUTE ON adm.usp_Autorizacion_SincronizarAcceso TO [PROACTIVANETAD];
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 53: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 11. Postcondicion ----------
   La siembra se vuelve a calcular con la regla y se compara contra lo que
   quedo (y contra lo que derivaria el puente): ni una cuenta de mas ni de
   menos, ningun ADM global. Acceso no se toco. */
DECLARE @obj int = (SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'adm')
                    AND name IN (N'Modulo', N'RolModulo', N'UsuarioRolGlobal', N'UsuarioModuloRol', N'UsuarioModuloRolEvento',
                                 N'tvf_Autorizacion_Cuenta', N'tvf_Autorizacion_Vigente', N'tvf_Autorizacion_AccesoDerivado', N'usp_Autorizacion_Cuenta',
                                 N'usp_Autorizacion_Catalogo', N'usp_Autorizacion_Listar', N'usp_Autorizacion_Historial',
                                 N'usp_Autorizacion_Asignar', N'usp_Autorizacion_Global', N'usp_Autorizacion_Inicializar',
                                 N'usp_Autorizacion_SincronizarAcceso'))
                 + (SELECT COUNT(*) FROM sys.types WHERE schema_id = SCHEMA_ID(N'adm')
                    AND name IN (N'CodigoAutorizacionTipo', N'AsignacionAutorizacionTipo'));
DECLARE @esperado TABLE (Cuenta nvarchar(256) PRIMARY KEY, Rol varchar(3));
INSERT @esperado
SELECT c.Cuenta, CASE WHEN f.Adm = f.Filas THEN 'ADM' ELSE 'MOD' END
FROM (SELECT Clave = UPPER(LTRIM(RTRIM(u.Usuario))), Filas = COUNT(*),
             Adm = SUM(CASE WHEN UPPER(LTRIM(RTRIM(u.Acceso))) = N'ADM' THEN 1 ELSE 0 END),
             Modr = SUM(CASE WHEN UPPER(LTRIM(RTRIM(u.Acceso))) = N'MOD' THEN 1 ELSE 0 END)
      FROM dbo.UsuariosAdmin AS u GROUP BY UPPER(LTRIM(RTRIM(u.Usuario)))) AS f
CROSS APPLY adm.tvf_Autorizacion_Cuenta(f.Clave) AS c
WHERE f.Adm + f.Modr = f.Filas;
DECLARE @quedo TABLE (Cuenta nvarchar(256) PRIMARY KEY, Rol varchar(3));
INSERT @quedo SELECT a.Usuario, CASE r.Codigo WHEN 'ADMIN' THEN 'ADM' ELSE 'MOD' END
              FROM adm.UsuarioModuloRol AS a
              JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo AND r.Codigo IN ('ADMIN', 'INITIATIVE_HANDLER')
              JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo AND m.Codigo = 'INICIATIVAS'
              WHERE a.Activo = 1;
DECLARE @dif int = (SELECT COUNT(*) FROM (SELECT * FROM @esperado EXCEPT SELECT * FROM @quedo
                                          UNION ALL SELECT * FROM @quedo EXCEPT SELECT * FROM @esperado) AS d)
                 + (SELECT COUNT(*) FROM @esperado AS e CROSS APPLY adm.tvf_Autorizacion_AccesoDerivado(e.Cuenta) AS x
                    WHERE ISNULL(x.Acceso, N'-') <> e.Rol)
                 + (SELECT COUNT(*) FROM adm.UsuarioRolGlobal);
DECLARE @pid int = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD');
DECLARE @deny int = (SELECT COUNT(*) FROM sys.database_permissions AS p
                     JOIN sys.objects AS o ON o.object_id = p.major_id
                     WHERE p.grantee_principal_id = @pid AND p.state = 'D' AND p.class = 1
                       AND o.schema_id = SCHEMA_ID(N'adm')
                       AND o.name IN (N'Modulo', N'RolModulo', N'UsuarioRolGlobal', N'UsuarioModuloRol', N'UsuarioModuloRolEvento',
                                      N'usp_Autorizacion_Inicializar', N'usp_Autorizacion_SincronizarAcceso'));
DECLARE @exec int = (SELECT COUNT(*) FROM sys.database_permissions AS p
                     WHERE p.grantee_principal_id = @pid AND p.state IN ('G', 'W') AND p.class = 3
                       AND p.permission_name = N'EXECUTE' AND p.major_id = SCHEMA_ID(N'adm'));
DECLARE @esperados int = CASE WHEN @pid IS NULL THEN 0 ELSE 17 END;
DECLARE @trigger bit = CASE WHEN OBJECT_ID(N'dbo.tr_UsuariosAdmin_AccesoCentral', N'TR') IS NOT NULL THEN 1 ELSE 0 END;
DECLARE @eventos int = (SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento);
DECLARE @sembrados int = (SELECT COUNT(*) FROM @esperado);
IF @obj = 18 AND @trigger = 1 AND @dif = 0 AND @deny = @esperados AND (@pid IS NULL OR @exec = 1)
   AND (@pid IS NOT NULL OR DB_NAME() LIKE N'GestionAdminPrueba[_]%')
   AND (SELECT COUNT(*) FROM adm.Modulo) = 3 AND (SELECT COUNT(*) FROM adm.RolModulo) = 8
   AND @eventos = @sembrados
   AND COLUMNPROPERTY(OBJECT_ID(N'dbo.UsuariosAdmin'), N'Acceso', N'AllowsNull') = 1
BEGIN
    COMMIT;
    SELECT Migracion = N'53', Resultado = 'APLICADA',
           -- ADMIN de Iniciativas = candidatos a ADM global (promocion aparte).
           AdminIniciativas = (SELECT COUNT(*) FROM @esperado WHERE Rol = 'ADM'),
           GestoresIniciativas = (SELECT COUNT(*) FROM @esperado WHERE Rol = 'MOD'),
           AdmGlobal = 0,
           -- ADM/MOD con Usuario sin forma DOMINIO\cuenta: nunca coinciden con
           -- la identidad de IIS, asi que hoy no dan acceso; no se siembran.
           OmitidasPorForma = (SELECT COUNT(*) FROM (SELECT Clave = UPPER(LTRIM(RTRIM(u.Usuario))) FROM dbo.UsuariosAdmin AS u
                                                     WHERE UPPER(LTRIM(RTRIM(u.Acceso))) IN (N'ADM', N'MOD')
                                                     GROUP BY UPPER(LTRIM(RTRIM(u.Usuario)))) AS f
                               WHERE NOT EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Cuenta(f.Clave))),
           DenyPROACTIVANETAD = @deny;
END
ELSE
BEGIN
    ROLLBACK;
    RAISERROR (N'Migracion 53: quedaron %d de 18 objetos (y el trigger), %d diferencias de siembra, %d de %d DENY, %d EXECUTE sobre adm; ROLLBACK de todo.',
               16, 1, @obj, @dif, @deny, @esperados, @exec);
END;
GO
SET NOEXEC OFF;
GO
