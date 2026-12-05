/* =========================================================================
   sql/51_incidentes.sql - base del modulo Gestion de incidentes (esquema inc).
                                         ROLLBACK: 51_incidentes_rollback.sql
                                         PERMISOS: 51_incidentes_permisos.sql (aparte)

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.
   Solo se corrio en bases DESECHABLES de LocalDB (GestionAdminPrueba_*):
   tools/tests/IncidentesSqlLocalDbSmoke.cs.

   ALCANCE (fase 1): la base para registrar incidentes, sus afectados y
   participantes, su bitacora y los roles del modulo. NO hay ciclo de vida
   (cambios de estado), avisos, escalamiento ni integraciones: las columnas y
   tablas que los esperan (Estado, Notificacion) quedan sin procedimiento que
   las mueva.

   QUE CREA (una transaccion; no altera nada que ya exista)
     esquema inc (dueno dbo: los procedimientos escriben por cadena de propiedad)
     inc.CatSeveridad         SEV1-SEV4 (nombres propuestos, se ajustan con datos)
     inc.CatCategoria         naturaleza del incidente; SEGURIDAD es la unica
                              con EsSeguridad = 1 (fuerza Restringido)
     inc.UsuarioRol           rol del modulo por cuenta Windows (LECTOR,
                              RESPONDEDOR, COORDINADOR, ADMIN) + VeRestringidos
     inc.UsuarioRolEvento     bitacora de roles; solo crece
     inc.Incidente            un incidente; Folio INC-000001 derivado del Id
     inc.IncidenteAfectado    tiendas, CEDIS, sistemas... (tipo + clave + texto)
     inc.IncidenteParticipante  cuentas asignadas (RESPONSABLE / APOYO)
     inc.IncidenteEvento      linea de tiempo; solo crece
     inc.Notificacion         bandeja de salida de avisos (sin uso en fase 1)
     inc.AfectadoTipo, inc.ClaveTipo   TVP
     inc.tvf_Acceso           rol vigente de una cuenta
     inc.usp_Acceso_Rol, inc.usp_Catalogos,
     inc.usp_UsuarioRol_Listar / _Alta / _Cambiar / _Inicializar,
     inc.usp_Incidente_Listar / _Detalle / _Crear / _Actualizar / _Asignar
     DENY SELECT/INSERT/UPDATE/DELETE de PROACTIVANETAD sobre las nueve
     tablas y SELECT sobre inc.tvf_Acceso: TODO acceso pasa por los
     procedimientos, que aplican la visibilidad de los restringidos. Con
     db_datareader la cuenta del sitio podria leer un incidente de seguridad
     con un SELECT directo; con db_datawriter, reescribir la bitacora.
     DENY EXECUTE de PROACTIVANETAD sobre inc.usp_UsuarioRol_Inicializar.
   0 cambios en dbo y adm.

   POR QUE ROLES PROPIOS Y NO dbo.UsuariosAdmin
     ADM/MOD son los roles de Iniciativas. Un ADM no es administrador de
     incidentes por serlo: necesita su fila aqui. Ademas RolAdmin baja a
     VIEWER a una cuenta con un Acceso distinto de ADM/MOD (ver sql/49).

   UBICACIONES AFECTADAS: SIN CATALOGO A PROPOSITO
     En este repositorio no hay catalogo autoritativo de tiendas ni de CEDIS:
     dbo.vw_Tickets.Tienda es texto libre del ticket (sql/47 lo interpreta
     con heuristicas), el Portal de Indicadores (crit.*, script 98) vive
     fuera y analisis/motor.js tiene un mapa de CEDIS escrito a mano. Por eso
     IncidenteAfectado guarda Tipo + Clave + Descripcion (la FOTO de lo que
     se capturo) y Fuente = 'CAPTURA', sin FK. Cuando exista un catalogo
     validado, se agrega otra Fuente y su llave; nada de lo capturado cambia.

   VISIBILIDAD DE RESTRINGIDOS (seguridad)
     Un incidente Restringido solo lo ve quien tiene VeRestringidos = 1, quien
     lo creo o un participante vigente. Se aplica en Listar, Detalle,
     Actualizar y Asignar; un incidente que no se puede ver responde igual que
     uno que no existe (51620), para no confirmar que existe.

   QUIEN FIRMA
     @Actor lo pone el sitio (AccesoIncidentes, identidad de IIS); la base no
     puede comprobarlo, pero SI comprueba que esa cuenta tenga el rol
     necesario en inc.UsuarioRol (segunda capa, igual que la del sitio).

   PRIMER ADMINISTRADOR
     inc.usp_UsuarioRol_Inicializar: solo db_owner (un DBA), solo si NO hay
     ningun ADMIN activo, y con la bandera de sesion
       EXEC sys.sp_set_session_context N'inc_inicializar_admin', N'DOMINIO\CUENTA';
     igual a la cuenta que se nombra. Firma ORIGINAL_LOGIN(). La cuenta del
     sitio tiene DENY EXECUTE sobre el procedimiento. No hay administrador por
     omision: sin esa llamada nadie entra al modulo.

   ERRORES (THROW)
     51601 sin permiso para la accion     51602 cuenta invalida (DOMINIO\cuenta)
     51603 falta el motivo                51604 la cuenta ya tiene rol
     51605 rol invalido                   51606 la cuenta no existe
     51607 otro usuario lo cambio (rowversion): recargar
     51608 sin cambios                    51609 texto demasiado largo
     51610 no se cambia la propia cuenta  51611 ya hay un ADMIN activo
     51612 inicializar sin db_owner o sin la bandera de sesion
     51620 el incidente no existe (o no es visible para quien pregunta)
     51621 falta el titulo                51622 severidad invalida
     51623 categoria invalida             51624 afectado invalido
     51625 afectado repetido              51626 falta el token
     51627 inicio de impacto en el futuro 51628 la cuenta no puede participar
     51629 ya es participante             51630 rol de participante invalido
     51631 incidente cerrado o cancelado  51632 mas de 200 afectados

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'51';
     y el script completo (sqlcmd -b -I, o SSMS con el script entero).
     Despues, con su propio OK, sql/51_incidentes_permisos.sql (51P).
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'51'
BEGIN
    RAISERROR (N'Migracion 51 SIN APROBAR: declara aprobar_migracion = 51 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @objetos int = (SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND parent_object_id = 0 AND type <> 'TT')
                     + (SELECT COUNT(*) FROM sys.types WHERE schema_id = SCHEMA_ID(N'inc') AND is_user_defined = 1);
DECLARE @sinSitio bit = CASE WHEN DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NULL
                              AND DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%' THEN 1 ELSE 0 END;
IF SCHEMA_ID(N'inc') IS NOT NULL OR SCHEMA_ID(N'adm') IS NULL OR @sinSitio = 1
BEGIN
    ROLLBACK;
    IF SCHEMA_ID(N'inc') IS NOT NULL
        RAISERROR (N'Migracion 51: el esquema inc ya existe (%d objetos: aplicada, a medias o ajena). No se toca nada.', 16, 1, @objetos);
    ELSE IF SCHEMA_ID(N'adm') IS NULL
        RAISERROR (N'Migracion 51: la base no es la esperada (falta el esquema adm del tablero). No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 51: falta el usuario PROACTIVANETAD; sin el no se pueden poner los DENY. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
EXEC (N'CREATE SCHEMA inc AUTHORIZATION dbo');
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. Catalogos ---------- */
CREATE TABLE inc.CatSeveridad
(
    Codigo      char(4)       NOT NULL CONSTRAINT PK_CatSeveridad PRIMARY KEY CLUSTERED
                CONSTRAINT CK_CatSeveridad_Codigo CHECK (Codigo LIKE 'SEV[1-9]'),
    Nombre      nvarchar(40)  NOT NULL CONSTRAINT CK_CatSeveridad_Nombre CHECK (LEN(LTRIM(RTRIM(Nombre))) > 0),
    Descripcion nvarchar(300) NULL,
    Orden       tinyint       NOT NULL CONSTRAINT UQ_CatSeveridad_Orden UNIQUE,
    Activo      bit           NOT NULL CONSTRAINT DF_CatSeveridad_Activo DEFAULT (1)
);
CREATE TABLE inc.CatCategoria
(
    IdCategoria smallint IDENTITY(1, 1) NOT NULL CONSTRAINT PK_CatCategoria PRIMARY KEY CLUSTERED,
    Clave       varchar(30)   NOT NULL CONSTRAINT UQ_CatCategoria_Clave UNIQUE
                CONSTRAINT CK_CatCategoria_Clave CHECK (Clave NOT LIKE '%[^A-Z_]%' COLLATE Latin1_General_BIN2 AND LEN(Clave) > 0),
    Nombre      nvarchar(80)  NOT NULL CONSTRAINT CK_CatCategoria_Nombre CHECK (LEN(LTRIM(RTRIM(Nombre))) > 0),
    EsSeguridad bit           NOT NULL CONSTRAINT DF_CatCategoria_EsSeguridad DEFAULT (0),
    Orden       smallint      NOT NULL,
    Activo      bit           NOT NULL CONSTRAINT DF_CatCategoria_Activo DEFAULT (1)
);
-- Nombres propuestos para la fase 1; el negocio los ajusta. Las
-- descripciones de severidad se dejan NULL: no hay definicion aprobada.
INSERT inc.CatSeveridad (Codigo, Nombre, Orden) VALUES
    ('SEV1', N'Crítica', 1), ('SEV2', N'Alta', 2), ('SEV3', N'Media', 3), ('SEV4', N'Baja', 4);
-- La ubicacion (tienda, CEDIS, corporativo) NO es categoria: va en los afectados.
INSERT inc.CatCategoria (Clave, Nombre, EsSeguridad, Orden) VALUES
    ('RED',             N'Red y conectividad',              0, 10),
    ('POS',             N'Punto de venta (POS)',            0, 20),
    ('BASE_DATOS',      N'Base de datos',                   0, 30),
    ('APLICACION',      N'Aplicaciones',                    0, 40),
    ('INFRAESTRUCTURA', N'Infraestructura',                 0, 50),
    ('SEGURIDAD',       N'Seguridad',                       1, 60),
    ('OPERACION',       N'Operación y continuidad',         0, 70),
    ('OTRO',            N'Otro',                            0, 80);
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. Roles del modulo ----------
   Una fila por cuenta (un rol, jerarquico). El CHECK de Usuario es el de
   sql/49 (adm.GlpiUsuario): DOMINIO\CUENTA en mayusculas, sin espacios, @, /
   ni caracteres de control; BIN2 porque con la intercalacion CI el CHECK de
   mayusculas no veria nada. */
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
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. Incidentes ----------
   Estado admite el ciclo completo, pero en la fase 1 solo se crea ABIERTO.
   Origen admite solo DASHBOARD: otro origen (Proactivanet, sistemas
   externos) se agrega ampliando el CHECK cuando se decida. */
CREATE TABLE inc.Incidente
(
    IdIncidente      int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Incidente PRIMARY KEY CLUSTERED,
    Folio            AS CONVERT(varchar(14), 'INC-' + CASE WHEN IdIncidente < 1000000
                                                         THEN RIGHT('00000' + CONVERT(varchar(10), IdIncidente), 6)
                                                         ELSE CONVERT(varchar(10), IdIncidente) END) PERSISTED,
    Titulo           nvarchar(200)  NOT NULL CONSTRAINT CK_Incidente_Titulo CHECK (LEN(LTRIM(RTRIM(Titulo))) > 0),
    Descripcion      nvarchar(4000) NULL,
    Severidad        char(4)        NOT NULL CONSTRAINT FK_Incidente_Severidad REFERENCES inc.CatSeveridad (Codigo),
    IdCategoria      smallint       NOT NULL CONSTRAINT FK_Incidente_Categoria REFERENCES inc.CatCategoria (IdCategoria),
    Estado           varchar(12)    NOT NULL CONSTRAINT DF_Incidente_Estado DEFAULT ('ABIERTO')
                     CONSTRAINT CK_Incidente_Estado CHECK (Estado IN ('ABIERTO', 'EN_ATENCION', 'MITIGADO', 'RESUELTO', 'CERRADO', 'CANCELADO')),
    Restringido      bit            NOT NULL CONSTRAINT DF_Incidente_Restringido DEFAULT (0),
    ImpactoNegocio   nvarchar(1000) NULL,
    InicioImpactoUtc datetime2(0)   NULL,
    Origen           varchar(12)    NOT NULL CONSTRAINT DF_Incidente_Origen DEFAULT ('DASHBOARD')
                     CONSTRAINT CK_Incidente_Origen CHECK (Origen IN ('DASHBOARD')),
    CreadoPor        nvarchar(256)  NOT NULL,
    CreadoUtc        datetime2(0)   NOT NULL CONSTRAINT DF_Incidente_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    ModificadoPor    nvarchar(256)  NULL,
    ModificadoUtc    datetime2(0)   NULL,
    ResueltoUtc      datetime2(0)   NULL,
    CerradoUtc       datetime2(0)   NULL,
    -- Mismo usuario + mismo token = el mismo incidente (reintento del navegador).
    Token            uniqueidentifier NOT NULL,
    Version          rowversion     NOT NULL
);
CREATE UNIQUE INDEX UX_Incidente_Token ON inc.Incidente (CreadoPor, Token);
CREATE INDEX IX_Incidente_Estado ON inc.Incidente (Estado, Severidad) INCLUDE (Restringido, CreadoUtc, ResueltoUtc);
CREATE INDEX IX_Incidente_Creado ON inc.Incidente (CreadoUtc DESC);

/* Tipo sigue las clases de sitio que el tablero ya distingue (sql/47:
   Tienda, City Club, CEDIS, CAD) mas lo que no es un sitio. Clave es el
   numero o codigo tal como se capturo; Descripcion, la foto legible. */
CREATE TABLE inc.IncidenteAfectado
(
    IdAfectado  int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_IncidenteAfectado PRIMARY KEY CLUSTERED,
    IdIncidente int            NOT NULL CONSTRAINT FK_IncidenteAfectado_Incidente REFERENCES inc.Incidente (IdIncidente),
    Tipo        varchar(15)    NOT NULL
                CONSTRAINT CK_IncidenteAfectado_Tipo CHECK (Tipo IN ('TIENDA', 'CITY_CLUB', 'CEDIS', 'CAD', 'CORPORATIVO', 'SISTEMA', 'SERVICIO', 'OTRO')),
    Clave       nvarchar(50)   NULL,
    Descripcion nvarchar(200)  NOT NULL CONSTRAINT CK_IncidenteAfectado_Descripcion CHECK (LEN(LTRIM(RTRIM(Descripcion))) > 0),
    Fuente      varchar(10)    NOT NULL CONSTRAINT DF_IncidenteAfectado_Fuente DEFAULT ('CAPTURA')
                CONSTRAINT CK_IncidenteAfectado_Fuente CHECK (Fuente IN ('CAPTURA')),
    AgregadoPor nvarchar(256)  NOT NULL,
    AgregadoUtc datetime2(0)   NOT NULL CONSTRAINT DF_IncidenteAfectado_Agregado DEFAULT (SYSUTCDATETIME()),
    RetiradoPor nvarchar(256)  NULL,
    RetiradoUtc datetime2(0)   NULL,
    CONSTRAINT CK_IncidenteAfectado_Retiro CHECK ((RetiradoPor IS NULL AND RetiradoUtc IS NULL) OR (RetiradoPor IS NOT NULL AND RetiradoUtc IS NOT NULL))
);
CREATE INDEX IX_IncidenteAfectado_Incidente ON inc.IncidenteAfectado (IdIncidente);
CREATE UNIQUE INDEX UX_IncidenteAfectado_Vigente ON inc.IncidenteAfectado (IdIncidente, Tipo, Clave)
    WHERE Clave IS NOT NULL AND RetiradoUtc IS NULL;

CREATE TABLE inc.IncidenteParticipante
(
    IdParticipante int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_IncidenteParticipante PRIMARY KEY CLUSTERED,
    IdIncidente    int           NOT NULL CONSTRAINT FK_IncidenteParticipante_Incidente REFERENCES inc.Incidente (IdIncidente),
    Usuario        nvarchar(256) NOT NULL,
    Rol            varchar(12)   NOT NULL CONSTRAINT CK_IncidenteParticipante_Rol CHECK (Rol IN ('RESPONSABLE', 'APOYO')),
    AsignadoPor    nvarchar(256) NOT NULL,
    AsignadoUtc    datetime2(0)  NOT NULL CONSTRAINT DF_IncidenteParticipante_Asignado DEFAULT (SYSUTCDATETIME()),
    RetiradoPor    nvarchar(256) NULL,
    RetiradoUtc    datetime2(0)  NULL,
    CONSTRAINT CK_IncidenteParticipante_Retiro CHECK ((RetiradoPor IS NULL AND RetiradoUtc IS NULL) OR (RetiradoPor IS NOT NULL AND RetiradoUtc IS NOT NULL))
);
CREATE UNIQUE INDEX UX_IncidenteParticipante_Vigente ON inc.IncidenteParticipante (IdIncidente, Usuario) WHERE RetiradoUtc IS NULL;
CREATE UNIQUE INDEX UX_IncidenteParticipante_Responsable ON inc.IncidenteParticipante (IdIncidente)
    WHERE Rol = 'RESPONSABLE' AND RetiradoUtc IS NULL;
CREATE INDEX IX_IncidenteParticipante_Usuario ON inc.IncidenteParticipante (Usuario) WHERE RetiradoUtc IS NULL;

CREATE TABLE inc.IncidenteEvento
(
    IdEvento    bigint IDENTITY(1, 1) NOT NULL CONSTRAINT PK_IncidenteEvento PRIMARY KEY CLUSTERED,
    IdIncidente int            NOT NULL CONSTRAINT FK_IncidenteEvento_Incidente REFERENCES inc.Incidente (IdIncidente),
    Evento      varchar(20)    NOT NULL
                CONSTRAINT CK_IncidenteEvento_Evento CHECK (Evento IN ('CREADO', 'ACTUALIZADO', 'ASIGNADO')),
    Actor       nvarchar(256)  NOT NULL CONSTRAINT CK_IncidenteEvento_Actor CHECK (LEN(LTRIM(RTRIM(Actor))) > 0),
    FechaUtc    datetime2(0)   NOT NULL CONSTRAINT DF_IncidenteEvento_Fecha DEFAULT (SYSUTCDATETIME()),
    Detalle     nvarchar(2000) NULL
);
CREATE INDEX IX_IncidenteEvento_Incidente ON inc.IncidenteEvento (IdIncidente, IdEvento);

/* Bandeja de salida: un aviso se escribe en la MISMA transaccion que su
   evento y se envia despues del COMMIT (la fase de avisos). Ningun
   procedimiento de la fase 1 la escribe. */
CREATE TABLE inc.Notificacion
(
    IdNotificacion    bigint IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Notificacion PRIMARY KEY CLUSTERED,
    IdIncidente       int           NOT NULL CONSTRAINT FK_Notificacion_Incidente REFERENCES inc.Incidente (IdIncidente),
    IdEvento          bigint        NOT NULL CONSTRAINT FK_Notificacion_Evento REFERENCES inc.IncidenteEvento (IdEvento),
    Canal             varchar(10)   NOT NULL CONSTRAINT CK_Notificacion_Canal CHECK (Canal IN ('TEAMS', 'CORREO')),
    Destino           nvarchar(320) NULL,
    Estado            varchar(10)   NOT NULL CONSTRAINT DF_Notificacion_Estado DEFAULT ('PENDIENTE')
                      CONSTRAINT CK_Notificacion_Estado CHECK (Estado IN ('PENDIENTE', 'ENVIADA', 'FALLIDA', 'DESCARTADA')),
    Intentos          int           NOT NULL CONSTRAINT DF_Notificacion_Intentos DEFAULT (0)
                      CONSTRAINT CK_Notificacion_Intentos CHECK (Intentos >= 0),
    UltimoError       nvarchar(500) NULL,
    CreadaUtc         datetime2(0)  NOT NULL CONSTRAINT DF_Notificacion_Creada DEFAULT (SYSUTCDATETIME()),
    ProximoIntentoUtc datetime2(0)  NULL,
    EnviadaUtc        datetime2(0)  NULL
);
CREATE INDEX IX_Notificacion_Pendiente ON inc.Notificacion (Estado, ProximoIntentoUtc);
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 4. Tipos ----------
   Columnas MAS ANCHAS que las de la tabla a proposito: con el tamano exacto
   un valor largo se truncaria antes de llegar al procedimiento; asi llega
   entero y el procedimiento lo mide y lo rechaza (51624 / 51609). */
CREATE TYPE inc.AfectadoTipo AS TABLE
(
    Tipo        varchar(30)    NULL,
    Clave       nvarchar(200)  NULL,
    Descripcion nvarchar(1000) NULL
);
GO
CREATE TYPE inc.ClaveTipo AS TABLE (Clave varchar(30) NOT NULL PRIMARY KEY);
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 5. Acceso ----------
   El rol VIGENTE de una cuenta. Cualquier entrada invalida no encuentra fila
   (falla cerrado): la columna Usuario solo guarda cuentas bien formadas. */
CREATE FUNCTION inc.tvf_Acceso (@Usuario nvarchar(4000))
RETURNS TABLE
AS
RETURN
    SELECT r.Rol, r.VeRestringidos
    FROM inc.UsuarioRol AS r
    WHERE r.Usuario = UPPER(LTRIM(RTRIM(@Usuario))) AND r.Activo = 1
      AND LEN(LTRIM(RTRIM(@Usuario))) BETWEEN 1 AND 256;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Lo llama el sitio en cada request del modulo. Sin fila: NULL / 0.
CREATE PROCEDURE inc.usp_Acceso_Rol
    @Usuario        nvarchar(4000),
    @Rol            varchar(12) OUTPUT,
    @VeRestringidos bit         OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @Rol = NULL; SET @VeRestringidos = 0;
    SELECT @Rol = a.Rol, @VeRestringidos = a.VeRestringidos FROM inc.tvf_Acceso(@Usuario) AS a;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE inc.usp_Catalogos
AS
BEGIN
    SET NOCOUNT ON;
    SELECT Codigo, Nombre, Descripcion, Orden FROM inc.CatSeveridad WHERE Activo = 1 ORDER BY Orden;
    SELECT Clave, Nombre, EsSeguridad, Orden FROM inc.CatCategoria WHERE Activo = 1 ORDER BY Orden, Clave;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 6. Roles: listar, alta, cambio ----------
   Solo un ADMIN vigente. Nadie cambia su propia fila: asi nadie se da
   VeRestringidos ni se quita el ultimo ADMIN (quien cambia a otro ADMIN
   sigue siendo ADMIN, asi que siempre queda uno). */
CREATE PROCEDURE inc.usp_UsuarioRol_Listar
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
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Parametros de texto nvarchar(4000): con el tamano exacto ADO.NET y SQL
   truncarian en silencio y se guardaria otra cuenta; aqui se mide. */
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
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- @Version es la que vio el ADMIN al listar: si otro la cambio, 51607.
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
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 7. Primer administrador ----------
   La unica puerta que no pasa por un ADMIN, por eso tres candados: quien
   llama es db_owner (un DBA; la cuenta del sitio no lo es y ademas tiene
   DENY EXECUTE aqui), la bandera de sesion nombra EXACTAMENTE la cuenta, y
   no hay ningun ADMIN activo (tambien sirve para recuperar el modulo si
   todos los ADMIN quedaron inactivos). Se da ADMIN SIN VeRestringidos: ver
   incidentes de seguridad lo concede despues OTRO administrador. */
CREATE PROCEDURE inc.usp_UsuarioRol_Inicializar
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
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 8. Incidentes: lectura ----------
   Visibles = no restringidos, o el actor tiene VeRestringidos, o lo creo, o
   es participante vigente. Se calcula UNA vez en @vis y todo lo demas
   (lista y conteos) sale de ahi: un conteo no puede ver lo que la lista no.
   Filtro vacio = sin filtro. Los conteos de arriba son de todo lo visible,
   sin los filtros (el estado del modulo, no de la busqueda). */
CREATE PROCEDURE inc.usp_Incidente_Listar
    @Actor       nvarchar(4000),
    @Severidades inc.ClaveTipo READONLY,
    @Estados     inc.ClaveTipo READONLY,
    @Categorias  inc.ClaveTipo READONLY,
    @DesdeUtc    datetime2(0) = NULL,
    @HastaUtc    datetime2(0) = NULL,
    @Maximo      int = 500
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @rol varchar(12), @ve bit;
    SELECT @rol = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rol IS NULL THROW 51601, N'Sin rol en el modulo de incidentes.', 1;
    IF @Maximo IS NULL OR @Maximo < 1 OR @Maximo > 1000 SET @Maximo = 500;

    DECLARE @vis TABLE (IdIncidente int NOT NULL PRIMARY KEY);
    INSERT @vis (IdIncidente)
    SELECT i.IdIncidente
    FROM inc.Incidente AS i
    WHERE i.Restringido = 0 OR @ve = 1 OR i.CreadoPor = @a
       OR EXISTS (SELECT 1 FROM inc.IncidenteParticipante AS p
                  WHERE p.IdIncidente = i.IdIncidente AND p.Usuario = @a AND p.RetiradoUtc IS NULL);

    DECLARE @fs bit = CASE WHEN EXISTS (SELECT 1 FROM @Severidades) THEN 1 ELSE 0 END;
    DECLARE @fe bit = CASE WHEN EXISTS (SELECT 1 FROM @Estados) THEN 1 ELSE 0 END;
    DECLARE @fc bit = CASE WHEN EXISTS (SELECT 1 FROM @Categorias) THEN 1 ELSE 0 END;

    DECLARE @filtrados TABLE (IdIncidente int NOT NULL PRIMARY KEY);
    INSERT @filtrados (IdIncidente)
    SELECT i.IdIncidente
    FROM inc.Incidente AS i
    JOIN @vis AS v ON v.IdIncidente = i.IdIncidente
    JOIN inc.CatCategoria AS c ON c.IdCategoria = i.IdCategoria
    WHERE (@fs = 0 OR i.Severidad IN (SELECT Clave FROM @Severidades))
      AND (@fe = 0 OR i.Estado IN (SELECT Clave FROM @Estados))
      AND (@fc = 0 OR c.Clave IN (SELECT Clave FROM @Categorias))
      AND (@DesdeUtc IS NULL OR i.CreadoUtc >= @DesdeUtc)
      AND (@HastaUtc IS NULL OR i.CreadoUtc < @HastaUtc);

    SELECT TOP (@Maximo)
           i.IdIncidente, i.Folio, i.Titulo, i.Severidad, SeveridadNombre = s.Nombre, SeveridadOrden = s.Orden,
           Categoria = c.Clave, CategoriaNombre = c.Nombre, i.Estado, i.Restringido,
           i.CreadoPor, i.CreadoUtc, i.ModificadoUtc, i.InicioImpactoUtc, i.ResueltoUtc,
           Responsable = (SELECT TOP (1) p.Usuario FROM inc.IncidenteParticipante AS p
                          WHERE p.IdIncidente = i.IdIncidente AND p.Rol = 'RESPONSABLE' AND p.RetiradoUtc IS NULL),
           Afectados = (SELECT COUNT(*) FROM inc.IncidenteAfectado AS x
                        WHERE x.IdIncidente = i.IdIncidente AND x.RetiradoUtc IS NULL)
    FROM inc.Incidente AS i
    JOIN @filtrados AS f ON f.IdIncidente = i.IdIncidente
    JOIN inc.CatSeveridad AS s ON s.Codigo = i.Severidad
    JOIN inc.CatCategoria AS c ON c.IdCategoria = i.IdCategoria
    ORDER BY CASE WHEN i.Estado IN ('RESUELTO', 'CERRADO', 'CANCELADO') THEN 1 ELSE 0 END,
             s.Orden, i.CreadoUtc DESC, i.IdIncidente DESC;

    -- Agregado sin GROUP BY: siempre UNA fila, tambien sin incidentes (SUM NULL -> 0).
    SELECT Total      = (SELECT COUNT(*) FROM @filtrados),
           Activos    = ISNULL(SUM(CASE WHEN i.Estado IN ('ABIERTO', 'EN_ATENCION', 'MITIGADO') THEN 1 ELSE 0 END), 0),
           Criticos   = ISNULL(SUM(CASE WHEN i.Estado IN ('ABIERTO', 'EN_ATENCION', 'MITIGADO') AND i.Severidad = 'SEV1' THEN 1 ELSE 0 END), 0),
           Altos      = ISNULL(SUM(CASE WHEN i.Estado IN ('ABIERTO', 'EN_ATENCION', 'MITIGADO') AND i.Severidad = 'SEV2' THEN 1 ELSE 0 END), 0),
           Resueltos7 = ISNULL(SUM(CASE WHEN i.ResueltoUtc >= DATEADD(DAY, -7, SYSUTCDATETIME()) THEN 1 ELSE 0 END), 0)
    FROM @vis AS v
    JOIN inc.Incidente AS i ON i.IdIncidente = v.IdIncidente;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Sin fila en el primer resultado = no existe o no es visible (el sitio
   responde 404 en los dos casos). PuedeEditar / PuedeAsignar son las mismas
   reglas que aplican _Actualizar y _Asignar, para que la interfaz no ofrezca
   lo que la base va a rechazar. */
CREATE PROCEDURE inc.usp_Incidente_Detalle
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
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 9. Incidentes: escritura ----------
   Crear: COORDINADOR o ADMIN. Mismo actor + mismo token = devuelve el que
   ya existe (@Nuevo = 0) sin comparar el contenido: es el reintento de la
   misma captura. Categoria de seguridad => Restringido = 1 siempre. */
CREATE PROCEDURE inc.usp_Incidente_Crear
    @Actor            nvarchar(4000),
    @Token            uniqueidentifier,
    @Titulo           nvarchar(4000),
    @Descripcion      nvarchar(max),
    @Severidad        varchar(30),
    @Categoria        varchar(30),
    @ImpactoNegocio   nvarchar(4000),
    @InicioImpactoUtc datetime2(0),
    @Restringido      bit,
    @Afectados        inc.AfectadoTipo READONLY,
    @IdIncidente      int       OUTPUT,
    @Version          binary(8) OUTPUT,
    @Nuevo            bit       OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @IdIncidente = NULL; SET @Version = NULL; SET @Nuevo = 0;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@a) WHERE Rol IN ('COORDINADOR', 'ADMIN'))
        THROW 51601, N'Solo un coordinador o administrador del modulo puede registrar incidentes.', 1;
    -- El GUID en ceros es lo que manda un cliente que no genero token: con el,
    -- cada alta de ese actor "reintentaria" la primera y no se crearia nada.
    IF @Token IS NULL OR @Token = CONVERT(uniqueidentifier, 0x0)
        THROW 51626, N'Falta el token de la captura.', 1;

    SELECT @IdIncidente = IdIncidente, @Version = CONVERT(binary(8), Version)
    FROM inc.Incidente WHERE CreadoPor = @a AND Token = @Token;
    IF @IdIncidente IS NOT NULL RETURN;

    DECLARE @t nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Titulo)), N'');
    DECLARE @d nvarchar(max) = NULLIF(LTRIM(RTRIM(@Descripcion)), N'');
    DECLARE @i nvarchar(4000) = NULLIF(LTRIM(RTRIM(@ImpactoNegocio)), N'');
    IF @t IS NULL THROW 51621, N'Falta el titulo.', 1;
    IF LEN(@t) > 200 OR LEN(@d) > 4000 OR LEN(@i) > 1000
        THROW 51609, N'Titulo (200), descripcion (4000) o impacto (1000) demasiado largo.', 1;
    DECLARE @sev char(4) = (SELECT Codigo FROM inc.CatSeveridad WHERE Codigo = UPPER(LTRIM(RTRIM(@Severidad))) AND Activo = 1);
    IF @sev IS NULL THROW 51622, N'Severidad invalida.', 1;
    DECLARE @idCat smallint, @esSeg bit;
    SELECT @idCat = IdCategoria, @esSeg = EsSeguridad FROM inc.CatCategoria
    WHERE Clave = UPPER(LTRIM(RTRIM(@Categoria))) AND Activo = 1;
    IF @idCat IS NULL THROW 51623, N'Categoria invalida.', 1;
    IF @InicioImpactoUtc > DATEADD(MINUTE, 10, SYSUTCDATETIME())
        THROW 51627, N'El inicio del impacto no puede estar en el futuro.', 1;
    IF (SELECT COUNT(*) FROM @Afectados) > 200 THROW 51632, N'Mas de 200 afectados: usa un afectado agrupado (p. ej. una region).', 1;
    IF EXISTS (SELECT 1 FROM @Afectados
               WHERE UPPER(LTRIM(RTRIM(ISNULL(Tipo, '')))) NOT IN ('TIENDA', 'CITY_CLUB', 'CEDIS', 'CAD', 'CORPORATIVO', 'SISTEMA', 'SERVICIO', 'OTRO')
                  OR NULLIF(LTRIM(RTRIM(Descripcion)), N'') IS NULL
                  OR LEN(LTRIM(RTRIM(Descripcion))) > 200
                  OR LEN(LTRIM(RTRIM(Clave))) > 50)
        THROW 51624, N'Afectado invalido: tipo conocido, descripcion (1-200) y clave (hasta 50).', 1;
    IF EXISTS (SELECT 1 FROM @Afectados WHERE NULLIF(LTRIM(RTRIM(Clave)), N'') IS NOT NULL
               GROUP BY UPPER(LTRIM(RTRIM(Tipo))), UPPER(LTRIM(RTRIM(Clave))) HAVING COUNT(*) > 1)
        THROW 51625, N'Un afectado esta repetido (mismo tipo y clave).', 1;

    BEGIN TRY
        BEGIN TRAN;
            INSERT inc.Incidente (Titulo, Descripcion, Severidad, IdCategoria, Restringido, ImpactoNegocio,
                                  InicioImpactoUtc, CreadoPor, Token)
            VALUES (@t, @d, @sev, @idCat, CASE WHEN @esSeg = 1 THEN 1 ELSE ISNULL(@Restringido, 0) END, @i,
                    @InicioImpactoUtc, @a, @Token);
            SET @IdIncidente = CONVERT(int, SCOPE_IDENTITY());
            INSERT inc.IncidenteAfectado (IdIncidente, Tipo, Clave, Descripcion, AgregadoPor)
            SELECT @IdIncidente, UPPER(LTRIM(RTRIM(Tipo))), NULLIF(UPPER(LTRIM(RTRIM(Clave))), N''), LTRIM(RTRIM(Descripcion)), @a
            FROM @Afectados;
            INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle)
            VALUES (@IdIncidente, 'CREADO', @a,
                    N'Severidad ' + @sev + N'; categoria ' + UPPER(LTRIM(RTRIM(@Categoria)))
                    + N'; afectados ' + CONVERT(nvarchar(10), (SELECT COUNT(*) FROM @Afectados))
                    + CASE WHEN @esSeg = 1 OR @Restringido = 1 THEN N'; restringido' ELSE N'' END);
            SELECT @Version = CONVERT(binary(8), Version) FROM inc.Incidente WHERE IdIncidente = @IdIncidente;
            SET @Nuevo = 1;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @IdIncidente = NULL; SET @Version = NULL; SET @Nuevo = 0;
        -- Dos envios simultaneos con el mismo token: el segundo devuelve el primero.
        IF ERROR_NUMBER() IN (2601, 2627)
        BEGIN
            SELECT @IdIncidente = IdIncidente, @Version = CONVERT(binary(8), Version)
            FROM inc.Incidente WHERE CreadoPor = @a AND Token = @Token;
            IF @IdIncidente IS NOT NULL RETURN;
        END;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Actualizar: titulo, descripcion e impacto. COORDINADOR / ADMIN en lo que
   ven; RESPONDEDOR solo si es participante vigente. Se compara en BIN2 y por
   longitud: con la intercalacion CI, corregir una mayuscula seria "sin
   cambios". */
CREATE PROCEDURE inc.usp_Incidente_Actualizar
    @Actor          nvarchar(4000),
    @IdIncidente    int,
    @Version        binary(8),
    @Titulo         nvarchar(4000),
    @Descripcion    nvarchar(max),
    @ImpactoNegocio nvarchar(4000),
    @VersionNueva   binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @VersionNueva = NULL;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @rol varchar(12), @ve bit;
    SELECT @rol = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rol IS NULL OR @rol NOT IN ('RESPONDEDOR', 'COORDINADOR', 'ADMIN')
        THROW 51601, N'Tu rol no permite actualizar incidentes.', 1;
    DECLARE @t nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Titulo)), N'');
    DECLARE @d nvarchar(max) = NULLIF(LTRIM(RTRIM(@Descripcion)), N'');
    DECLARE @i nvarchar(4000) = NULLIF(LTRIM(RTRIM(@ImpactoNegocio)), N'');
    IF @t IS NULL THROW 51621, N'Falta el titulo.', 1;
    IF LEN(@t) > 200 OR LEN(@d) > 4000 OR LEN(@i) > 1000
        THROW 51609, N'Titulo (200), descripcion (4000) o impacto (1000) demasiado largo.', 1;

    BEGIN TRY
        BEGIN TRAN;
            DECLARE @ver binary(8), @estado varchar(12), @restr bit, @creador nvarchar(256),
                    @tAnt nvarchar(200), @dAnt nvarchar(4000), @iAnt nvarchar(1000);
            SELECT @ver = CONVERT(binary(8), Version), @estado = Estado, @restr = Restringido, @creador = CreadoPor,
                   @tAnt = Titulo, @dAnt = Descripcion, @iAnt = ImpactoNegocio
            FROM inc.Incidente WITH (UPDLOCK, HOLDLOCK) WHERE IdIncidente = @IdIncidente;
            DECLARE @part bit = CASE WHEN EXISTS (SELECT 1 FROM inc.IncidenteParticipante
                                                  WHERE IdIncidente = @IdIncidente AND Usuario = @a AND RetiradoUtc IS NULL)
                                     THEN 1 ELSE 0 END;
            IF @ver IS NULL OR NOT (@restr = 0 OR @ve = 1 OR @creador = @a OR @part = 1)
                THROW 51620, N'El incidente no existe.', 1;
            IF @rol = 'RESPONDEDOR' AND @part = 0
                THROW 51601, N'Solo puedes actualizar incidentes en los que participas.', 1;
            IF @Version IS NULL OR @ver <> @Version
                THROW 51607, N'Otro usuario cambio este incidente: recarga el detalle.', 1;
            IF @estado IN ('CERRADO', 'CANCELADO') THROW 51631, N'El incidente esta cerrado o cancelado.', 1;

            DECLARE @cambios nvarchar(200) = STUFF(
                  CASE WHEN @tAnt COLLATE Latin1_General_BIN2 = @t COLLATE Latin1_General_BIN2 AND DATALENGTH(@tAnt) = DATALENGTH(@t)
                       THEN N'' ELSE N', titulo' END
                + CASE WHEN (@dAnt IS NULL AND @d IS NULL)
                         OR (@dAnt COLLATE Latin1_General_BIN2 = @d COLLATE Latin1_General_BIN2 AND DATALENGTH(@dAnt) = DATALENGTH(@d))
                       THEN N'' ELSE N', descripcion' END
                + CASE WHEN (@iAnt IS NULL AND @i IS NULL)
                         OR (@iAnt COLLATE Latin1_General_BIN2 = @i COLLATE Latin1_General_BIN2 AND DATALENGTH(@iAnt) = DATALENGTH(@i))
                       THEN N'' ELSE N', impacto' END, 1, 2, N'');
            IF @cambios IS NULL OR LEN(@cambios) = 0 THROW 51608, N'Sin cambios.', 1;

            UPDATE inc.Incidente
            SET Titulo = @t, Descripcion = @d, ImpactoNegocio = @i, ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME()
            WHERE IdIncidente = @IdIncidente;
            INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle)
            VALUES (@IdIncidente, 'ACTUALIZADO', @a, N'Cambio: ' + @cambios);
            SELECT @VersionNueva = CONVERT(binary(8), Version) FROM inc.Incidente WHERE IdIncidente = @IdIncidente;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @VersionNueva = NULL;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Asignar: COORDINADOR / ADMIN en lo que ven. La cuenta asignada tiene que
   tener un rol vigente que no sea LECTOR. Un RESPONSABLE nuevo releva al
   anterior en la misma transaccion. Asignar a alguien en un incidente
   restringido le da visibilidad de ESE incidente (necesita saberlo), no de
   los demas. Cambiar participantes mueve la Version del incidente. */
CREATE PROCEDURE inc.usp_Incidente_Asignar
    @Actor        nvarchar(4000),
    @IdIncidente  int,
    @Version      binary(8),
    @Usuario      nvarchar(4000),
    @Rol          varchar(30),
    @VersionNueva binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @VersionNueva = NULL;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @u nvarchar(4000) = UPPER(LTRIM(RTRIM(@Usuario)));
    DECLARE @r varchar(30) = UPPER(LTRIM(RTRIM(@Rol)));
    DECLARE @rolActor varchar(12), @ve bit;
    SELECT @rolActor = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rolActor IS NULL OR @rolActor NOT IN ('COORDINADOR', 'ADMIN')
        THROW 51601, N'Solo un coordinador o administrador del modulo puede asignar.', 1;
    IF @r IS NULL OR @r NOT IN ('RESPONSABLE', 'APOYO') THROW 51630, N'Rol de participante invalido: RESPONSABLE o APOYO.', 1;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@u) WHERE Rol IN ('RESPONDEDOR', 'COORDINADOR', 'ADMIN'))
        THROW 51628, N'La cuenta no tiene un rol vigente que le permita atender incidentes.', 1;

    BEGIN TRY
        BEGIN TRAN;
            DECLARE @ver binary(8), @estado varchar(12), @restr bit, @creador nvarchar(256);
            SELECT @ver = CONVERT(binary(8), Version), @estado = Estado, @restr = Restringido, @creador = CreadoPor
            FROM inc.Incidente WITH (UPDLOCK, HOLDLOCK) WHERE IdIncidente = @IdIncidente;
            IF @ver IS NULL OR NOT (@restr = 0 OR @ve = 1 OR @creador = @a
                                    OR EXISTS (SELECT 1 FROM inc.IncidenteParticipante
                                               WHERE IdIncidente = @IdIncidente AND Usuario = @a AND RetiradoUtc IS NULL))
                THROW 51620, N'El incidente no existe.', 1;
            IF @Version IS NULL OR @ver <> @Version
                THROW 51607, N'Otro usuario cambio este incidente: recarga el detalle.', 1;
            IF @estado IN ('CERRADO', 'CANCELADO') THROW 51631, N'El incidente esta cerrado o cancelado.', 1;
            IF EXISTS (SELECT 1 FROM inc.IncidenteParticipante WITH (UPDLOCK, HOLDLOCK)
                       WHERE IdIncidente = @IdIncidente AND Usuario = @u AND RetiradoUtc IS NULL)
                THROW 51629, N'La cuenta ya participa en este incidente.', 1;

            DECLARE @relevado nvarchar(256) = NULL;
            IF @r = 'RESPONSABLE'
            BEGIN
                SELECT @relevado = Usuario FROM inc.IncidenteParticipante WITH (UPDLOCK, HOLDLOCK)
                WHERE IdIncidente = @IdIncidente AND Rol = 'RESPONSABLE' AND RetiradoUtc IS NULL;
                UPDATE inc.IncidenteParticipante SET RetiradoPor = @a, RetiradoUtc = SYSUTCDATETIME()
                WHERE IdIncidente = @IdIncidente AND Rol = 'RESPONSABLE' AND RetiradoUtc IS NULL;
            END;
            INSERT inc.IncidenteParticipante (IdIncidente, Usuario, Rol, AsignadoPor) VALUES (@IdIncidente, @u, @r, @a);
            UPDATE inc.Incidente SET ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME() WHERE IdIncidente = @IdIncidente;
            INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle)
            VALUES (@IdIncidente, 'ASIGNADO', @a, @r + N': ' + @u
                    + CASE WHEN @relevado IS NULL THEN N'' ELSE N' (releva a ' + @relevado + N')' END);
            SELECT @VersionNueva = CONVERT(binary(8), Version) FROM inc.Incidente WHERE IdIncidente = @IdIncidente;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @VersionNueva = NULL;
        IF ERROR_NUMBER() IN (2601, 2627) THROW 51629, N'La cuenta ya participa en este incidente.', 1;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 10. DENY a la cuenta del sitio ----------
   Ver la cabecera. El GRANT EXECUTE sobre inc va en 51_incidentes_permisos. */
IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
BEGIN
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.CatSeveridad          TO [PROACTIVANETAD];
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.CatCategoria          TO [PROACTIVANETAD];
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.UsuarioRol            TO [PROACTIVANETAD];
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.UsuarioRolEvento      TO [PROACTIVANETAD];
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.Incidente             TO [PROACTIVANETAD];
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.IncidenteAfectado     TO [PROACTIVANETAD];
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.IncidenteParticipante TO [PROACTIVANETAD];
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.IncidenteEvento       TO [PROACTIVANETAD];
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.Notificacion          TO [PROACTIVANETAD];
    DENY SELECT ON inc.tvf_Acceso TO [PROACTIVANETAD];
    DENY EXECUTE ON inc.usp_UsuarioRol_Inicializar TO [PROACTIVANETAD];
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 51: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 11. Postcondicion ---------- */
DECLARE @tablas int = (SELECT COUNT(*) FROM sys.tables WHERE schema_id = SCHEMA_ID(N'inc'));
DECLARE @procs int = (SELECT COUNT(*) FROM sys.procedures WHERE schema_id = SCHEMA_ID(N'inc'));
DECLARE @funcs int = (SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type = 'IF');
DECLARE @tipos int = (SELECT COUNT(*) FROM sys.types WHERE schema_id = SCHEMA_ID(N'inc') AND is_user_defined = 1);
DECLARE @pid int = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD');
DECLARE @deny int = (SELECT COUNT(*) FROM sys.database_permissions AS p
                     JOIN sys.objects AS o ON o.object_id = p.major_id
                     WHERE p.grantee_principal_id = @pid AND p.state = 'D' AND p.class = 1
                       AND o.schema_id = SCHEMA_ID(N'inc'));
DECLARE @esperados int = CASE WHEN @pid IS NULL THEN 0 ELSE 38 END;
IF @tablas = 9 AND @procs = 11 AND @funcs = 1 AND @tipos = 2 AND @deny = @esperados
   AND (@pid IS NOT NULL OR DB_NAME() LIKE N'GestionAdminPrueba[_]%')
   AND (SELECT COUNT(*) FROM inc.CatSeveridad) = 4
   AND (SELECT COUNT(*) FROM inc.CatCategoria) = 8
   AND (SELECT COUNT(*) FROM inc.CatCategoria WHERE EsSeguridad = 1) = 1
   AND NOT EXISTS (SELECT 1 FROM inc.UsuarioRol) AND NOT EXISTS (SELECT 1 FROM inc.Incidente)
BEGIN
    COMMIT;
    SELECT Migracion = N'51', Resultado = 'APLICADA', DenyPROACTIVANETAD = @deny;
END
ELSE
BEGIN
    ROLLBACK;
    RAISERROR (N'Migracion 51: quedaron %d tablas, %d procedimientos, %d funciones, %d tipos y %d de %d DENY; ROLLBACK de todo.',
               16, 1, @tablas, @procs, @funcs, @tipos, @deny, @esperados);
END;
GO
SET NOEXEC OFF;
GO
