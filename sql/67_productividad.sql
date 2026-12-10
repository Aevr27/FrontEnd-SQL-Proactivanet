/* =========================================================================
   sql/67_productividad.sql - base del modulo Productividad (esquema prod):
   lo que no existe en ninguna otra fuente. Tickets, llamadas, incidentes e
   iniciativas NO se copian: los lee sql/68 desde donde ya viven.
                              ROLLBACK: 67_productividad_rollback.sql
   Diseno y decisiones: docs/PRODUCTIVIDAD.md.

   ESTADO: PROPUESTA. NO EJECUTADA EN QA NI EN PRODUCCION.
   Solo en bases DESECHABLES de LocalDB (GestionAdminPrueba_*):
   tools/tests/ProductividadSqlLocalDbSmoke.cs.

   QUE CREA (una transaccion; no altera ningun objeto existente)
     adm.Modulo PRODUCTIVIDAD y sus roles en adm.RolModulo (modelo central,
       sql/53): AGENTE, IM, PROBLEMAS, SUPERVISOR, GERENCIA, ADMIN.
     prod.Persona / PersonaAlias / PersonaRol / PersonaEquipo   el padron
     prod.Parametro          metas, pesos, objetivos (con vigencia)
     prod.EstandarMinutos    minutos estandar por categoria (con vigencia)
     prod.Turno / Ausencia   disponibilidad
     prod.CatActividad       las 20 actividades de la propuesta
     prod.CatResultado       lista corta de resultados por actividad (vacia)
     prod.Actividad          el registro; nunca se borra, se anula
     prod.ActividadAuditoria muestra mensual de 10 por persona
     prod.CatKpi             los KPIs y su preparacion (Ready/Partial/...)
     prod.CalculoCorrida / ResultadoKpi / ResultadoEstandar  periodos cerrados
     prod.Evento             bitacora de cambios del padron y la configuracion
     procedimientos prod.usp_* (todo acceso del sitio pasa por ellos)

   PERMISOS (si existe el usuario PROACTIVANETAD)
     GRANT EXECUTE ON SCHEMA::prod; DENY SELECT/INSERT/UPDATE/DELETE ON
     SCHEMA::prod. Con db_datareader la cuenta del sitio leeria la
     productividad de todos y los comentarios con un SELECT directo; los
     procedimientos aplican quien ve a quien. Leen dbo, crit e inc por
     encadenamiento de propietarios (todo es de dbo, como sql/52).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'67';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'67'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 67 SIN APROBAR: declara aprobar_migracion = 67 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @falta nvarchar(200) =
      CASE WHEN OBJECT_ID(N'adm.Modulo', N'U') IS NULL OR OBJECT_ID(N'adm.tvf_Autorizacion_Vigente', N'IF') IS NULL
           THEN N'el modelo central de autorizacion (sql/53)'
           WHEN SCHEMA_ID(N'prod') IS NOT NULL THEN N'(el esquema prod ya existe)'
           WHEN EXISTS (SELECT 1 FROM adm.Modulo WHERE Codigo = 'PRODUCTIVIDAD') THEN N'(el modulo PRODUCTIVIDAD ya existe)'
           WHEN DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
                AND ISNULL(IS_ROLEMEMBER(N'db_owner', N'PROACTIVANETAD'), 0) = 1
           THEN N'(PROACTIVANETAD es db_owner: podria quitarse los DENY)'
      END;
IF @falta IS NOT NULL
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 67: falta o sobra %s. No se toca nada.', 16, 1, @falta);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
EXEC (N'CREATE SCHEMA prod AUTHORIZATION dbo');
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. Modulo y roles (modelo central) ----------
   Rol de acceso (que ve) y rol de negocio (prod.PersonaRol: contra quien
   se compara) son cosas distintas: un supervisor de Service Desk tiene
   acceso SUPERVISOR y rol de negocio SUP. */
DECLARE @actor nvarchar(256) = ISNULL(NULLIF(ORIGINAL_LOGIN(), N''), N'(login desconocido)');
INSERT adm.Modulo (Codigo, Nombre, Descripcion, Orden, CreadoPor)
VALUES ('PRODUCTIVIDAD', N'Productividad', N'productividad/ y handlers productividad_*', 40, @actor);
INSERT adm.RolModulo (IdModulo, Codigo, Nombre, Descripcion, Nivel, AdministraModulo, CreadoPor)
SELECT m.IdModulo, v.Codigo, v.Nombre, v.Descripcion, v.Nivel, v.Administra, @actor
FROM (VALUES
    ('AGENTE',     N'Agente',            N'Ve su productividad y la mediana de su rol (sin nombres).', CONVERT(tinyint, 1), CONVERT(bit, 0)),
    ('IM',         N'Incident Manager',  N'Ve sus KPIs y los agregados del equipo IM; registra sus actividades.', 2, 0),
    ('PROBLEMAS',  N'Gestion de problemas', N'Ve los KPIs de gestion de problemas; registra sus actividades.', 3, 0),
    ('SUPERVISOR', N'Supervisor',        N'Ve y registra lo de su equipo vigente; captura turnos y ausencias de su equipo.', 4, 0),
    ('GERENCIA',   N'Gerencia',          N'Ve todos los KPIs y periodos cerrados; no ve comentarios.', 5, 0),
    ('ADMIN',      N'Administrador del modulo', N'Padron, estandares, parametros, cierres; asigna roles de Productividad.', 6, 1)
) AS v (Codigo, Nombre, Descripcion, Nivel, Administra)
CROSS JOIN adm.Modulo AS m WHERE m.Codigo = 'PRODUCTIVIDAD';
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. Padron ----------
   La cuenta Windows es la identidad (la de IIS). Los alias son como la
   misma persona aparece en cada fuente: nombre del tecnico en Proactivanet
   ("Apellidos, Nombre"), extension del conmutador, nombre de pila en el
   Excel de criticos, OwnerProblem. Un alias apunta a UNA persona por fecha;
   lo valida prod.usp_Alias_Agregar (la tabla no puede expresar intervalos). */
CREATE TABLE prod.Persona
(
    PersonaId     int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Persona PRIMARY KEY CLUSTERED,
    Cuenta        nvarchar(256) NOT NULL
                  CONSTRAINT CK_Persona_Cuenta CHECK (
                      CHARINDEX(N'\', Cuenta) > 1 AND CHARINDEX(N'\', Cuenta) < LEN(Cuenta)
                      AND CHARINDEX(N'\', Cuenta, CHARINDEX(N'\', Cuenta) + 1) = 0
                      AND Cuenta NOT LIKE N'%[ @/]%'
                      AND Cuenta COLLATE Latin1_General_BIN2 = UPPER(Cuenta) COLLATE Latin1_General_BIN2),
    Nombre        nvarchar(200) NOT NULL CONSTRAINT CK_Persona_Nombre CHECK (LEN(LTRIM(RTRIM(Nombre))) > 0),
    Activo        bit           NOT NULL CONSTRAINT DF_Persona_Activo DEFAULT (1),
    CreadoPor     nvarchar(256) NOT NULL,
    CreadoUtc     datetime2(0)  NOT NULL CONSTRAINT DF_Persona_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    ModificadoPor nvarchar(256) NULL,
    ModificadoUtc datetime2(0)  NULL
);
CREATE UNIQUE INDEX UX_Persona_Cuenta ON prod.Persona (Cuenta);

CREATE TABLE prod.PersonaAlias
(
    AliasId      int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_PersonaAlias PRIMARY KEY CLUSTERED,
    PersonaId    int           NOT NULL CONSTRAINT FK_PersonaAlias_Persona REFERENCES prod.Persona (PersonaId),
    Tipo         varchar(12)   NOT NULL CONSTRAINT CK_PersonaAlias_Tipo CHECK (Tipo IN ('TECNICO', 'EXTENSION', 'NOMBRE_IM', 'OWNER_PRB')),
    Valor        nvarchar(255) NOT NULL CONSTRAINT CK_PersonaAlias_Valor CHECK (LEN(LTRIM(RTRIM(Valor))) > 0),
    VigenteDesde date          NOT NULL,
    VigenteHasta date          NULL,     -- excluido; NULL = vigente
    CreadoPor    nvarchar(256) NOT NULL,
    CreadoUtc    datetime2(0)  NOT NULL CONSTRAINT DF_PersonaAlias_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_PersonaAlias_Vigencia CHECK (VigenteHasta IS NULL OR VigenteHasta > VigenteDesde),
    -- Una extension es un numero (dbo.Llamadas.NumeroAgente es int).
    CONSTRAINT CK_PersonaAlias_Extension CHECK (Tipo <> 'EXTENSION' OR TRY_CONVERT(int, Valor) IS NOT NULL)
);
CREATE INDEX IX_PersonaAlias_Valor ON prod.PersonaAlias (Tipo, Valor) INCLUDE (PersonaId, VigenteDesde, VigenteHasta);
CREATE INDEX IX_PersonaAlias_Persona ON prod.PersonaAlias (PersonaId);

-- Rol de NEGOCIO: con quien se compara (regla 5). Uno por persona y fecha.
CREATE TABLE prod.PersonaRol
(
    PersonaRolId   int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_PersonaRol PRIMARY KEY CLUSTERED,
    PersonaId      int           NOT NULL CONSTRAINT FK_PersonaRol_Persona REFERENCES prod.Persona (PersonaId),
    Rol            varchar(3)    NOT NULL CONSTRAINT CK_PersonaRol_Rol CHECK (Rol IN ('SD', 'EU', 'SUP', 'IM', 'PRB')),
    TiempoCompleto bit           NOT NULL CONSTRAINT DF_PersonaRol_TC DEFAULT (1),
    VigenteDesde   date          NOT NULL,
    VigenteHasta   date          NULL,
    CreadoPor      nvarchar(256) NOT NULL,
    CreadoUtc      datetime2(0)  NOT NULL CONSTRAINT DF_PersonaRol_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_PersonaRol_Vigencia CHECK (VigenteHasta IS NULL OR VigenteHasta > VigenteDesde)
);
CREATE INDEX IX_PersonaRol_Persona ON prod.PersonaRol (PersonaId, VigenteDesde);

-- Equipo: que agente reporta a que supervisor, y desde cuando. Un supervisor
-- ve a un agente SOLO en las fechas en que estuvo en su equipo.
CREATE TABLE prod.PersonaEquipo
(
    PersonaEquipoId int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_PersonaEquipo PRIMARY KEY CLUSTERED,
    PersonaId       int           NOT NULL CONSTRAINT FK_PersonaEquipo_Persona REFERENCES prod.Persona (PersonaId),
    SupervisorId    int           NOT NULL CONSTRAINT FK_PersonaEquipo_Supervisor REFERENCES prod.Persona (PersonaId),
    VigenteDesde    date          NOT NULL,
    VigenteHasta    date          NULL,
    CreadoPor       nvarchar(256) NOT NULL,
    CreadoUtc       datetime2(0)  NOT NULL CONSTRAINT DF_PersonaEquipo_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_PersonaEquipo_Vigencia CHECK (VigenteHasta IS NULL OR VigenteHasta > VigenteDesde),
    CONSTRAINT CK_PersonaEquipo_Distinto CHECK (PersonaId <> SupervisorId)
);
CREATE INDEX IX_PersonaEquipo_Supervisor ON prod.PersonaEquipo (SupervisorId, VigenteDesde) INCLUDE (PersonaId, VigenteHasta);
CREATE INDEX IX_PersonaEquipo_Persona ON prod.PersonaEquipo (PersonaId, VigenteDesde);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. Configuracion ----------
   Parametro y EstandarMinutos solo crecen: un cambio es una fila nueva con
   su fecha de vigencia, asi un mes ya calculado se puede reproducir con lo
   que valia entonces. Validado = 0 marca lo que la propuesta deja "por
   validar" (la pantalla lo dice). */
CREATE TABLE prod.Parametro
(
    Clave        varchar(60)   NOT NULL,
    VigenteDesde date          NOT NULL,
    Valor        nvarchar(200) NULL,      -- NULL = sin definir (el KPI que lo usa no se calcula)
    Validado     bit           NOT NULL CONSTRAINT DF_Parametro_Validado DEFAULT (0),
    Descripcion  nvarchar(400) NOT NULL,
    Motivo       nvarchar(500) NOT NULL,
    CreadoPor    nvarchar(256) NOT NULL,
    CreadoUtc    datetime2(0)  NOT NULL CONSTRAINT DF_Parametro_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT PK_Parametro PRIMARY KEY CLUSTERED (Clave, VigenteDesde),
    CONSTRAINT CK_Parametro_Clave CHECK (Clave COLLATE Latin1_General_BIN2 NOT LIKE '%[^A-Z0-9_.]%')
);

/* CategoriaClave = la ruta de la categoria tal como viene en
   dbo.Tickets.Categoria (sin espacios a los lados); NULL = el estandar por
   omision, que aplica a toda categoria sin fila propia. Los pesos 1/2/4 de
   complejidad NO multiplican nada: Complejidad solo agrupa el KPI de tiempo
   de resolucion. */
CREATE TABLE prod.EstandarMinutos
(
    EstandarId     int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_EstandarMinutos PRIMARY KEY CLUSTERED,
    CategoriaClave nvarchar(500) NULL,
    Minutos        decimal(7, 2) NOT NULL CONSTRAINT CK_EstandarMinutos_Minutos CHECK (Minutos > 0 AND Minutos <= 1440),
    Complejidad    varchar(10)   NULL CONSTRAINT CK_EstandarMinutos_Complejidad CHECK (Complejidad IN ('SENCILLO', 'ESTANDAR', 'COMPLEJO')),
    VigenteDesde   date          NOT NULL,
    VigenteHasta   date          NULL,
    Motivo         nvarchar(500) NOT NULL,
    CreadoPor      nvarchar(256) NOT NULL,
    CreadoUtc      datetime2(0)  NOT NULL CONSTRAINT DF_EstandarMinutos_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    CerradoPor     nvarchar(256) NULL,
    CerradoUtc     datetime2(0)  NULL,
    CONSTRAINT CK_EstandarMinutos_Vigencia CHECK (VigenteHasta IS NULL OR VigenteHasta > VigenteDesde),
    CONSTRAINT CK_EstandarMinutos_Clave CHECK (CategoriaClave IS NULL OR LEN(CategoriaClave) > 0)
);
-- Un solo estandar abierto por clave (NULL incluido: el indice filtrado lo cuenta como valor).
CREATE UNIQUE INDEX UX_EstandarMinutos_Abierto ON prod.EstandarMinutos (CategoriaClave) WHERE VigenteHasta IS NULL;
CREATE UNIQUE INDEX UX_EstandarMinutos_Inicio ON prod.EstandarMinutos (CategoriaClave, VigenteDesde);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 4. Disponibilidad ----------
   Turno = el plan del dia (hora local de Mexico). FinTurno <= InicioTurno
   cruza la medianoche. Ausencia = intervalo que se resta del turno (se recorta
   a el). Lo que hoy no hay en ninguna base. */
CREATE TABLE prod.Turno
(
    PersonaId     int           NOT NULL CONSTRAINT FK_Turno_Persona REFERENCES prod.Persona (PersonaId),
    Fecha         date          NOT NULL,
    InicioTurno   time(0)       NOT NULL,
    FinTurno      time(0)       NOT NULL,
    Minutos       AS (CASE WHEN FinTurno > InicioTurno THEN DATEDIFF(MINUTE, InicioTurno, FinTurno)
                           ELSE 1440 - DATEDIFF(MINUTE, FinTurno, InicioTurno) END) PERSISTED,
    CreadoPor     nvarchar(256) NOT NULL,
    CreadoUtc     datetime2(0)  NOT NULL CONSTRAINT DF_Turno_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    ModificadoPor nvarchar(256) NULL,
    ModificadoUtc datetime2(0)  NULL,
    CONSTRAINT PK_Turno PRIMARY KEY CLUSTERED (PersonaId, Fecha),
    CONSTRAINT CK_Turno_Distinto CHECK (InicioTurno <> FinTurno)
);

CREATE TABLE prod.Ausencia
(
    AusenciaId      int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Ausencia PRIMARY KEY CLUSTERED,
    PersonaId       int           NOT NULL CONSTRAINT FK_Ausencia_Persona REFERENCES prod.Persona (PersonaId),
    Tipo            varchar(22)   NOT NULL CONSTRAINT CK_Ausencia_Tipo CHECK (Tipo IN ('VACACIONES', 'INCAPACIDAD', 'PERMISO', 'CAPACITACION_RECIBIDA')),
    Inicio          datetime2(0)  NOT NULL,
    Fin             datetime2(0)  NOT NULL,
    Nota            nvarchar(200) NULL,
    CreadoPor       nvarchar(256) NOT NULL,
    CreadoUtc       datetime2(0)  NOT NULL CONSTRAINT DF_Ausencia_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    Anulada         bit           NOT NULL CONSTRAINT DF_Ausencia_Anulada DEFAULT (0),
    AnuladaPor      nvarchar(256) NULL,
    AnuladaUtc      datetime2(0)  NULL,
    MotivoAnulacion nvarchar(500) NULL,
    CONSTRAINT CK_Ausencia_Intervalo CHECK (Fin > Inicio),
    CONSTRAINT CK_Ausencia_Anulacion CHECK ((Anulada = 0 AND AnuladaPor IS NULL) OR (Anulada = 1 AND AnuladaPor IS NOT NULL AND MotivoAnulacion IS NOT NULL))
);
CREATE INDEX IX_Ausencia_Persona ON prod.Ausencia (PersonaId, Inicio) INCLUDE (Fin, Tipo, Anulada);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 5. Catalogo de actividades y registro ----------
   ConDuracion = 0: la actividad cuenta por cantidad (tickets ligados,
   comunicados, articulos, propuestas) y NO suma minutos a la utilizacion
   mientras MinutosPorUnidad sea NULL; no se inventa un estandar.
   PlazoMinutos: plazo de respuesta de una escalacion (decision H3); NULL =
   sin plazo, y el KPI "Escalaciones a tiempo" no se calcula.
   Roles: roles de negocio que la pueden registrar, separados por coma. */
CREATE TABLE prod.CatActividad
(
    Codigo           varchar(6)    NOT NULL CONSTRAINT PK_CatActividad PRIMARY KEY CLUSTERED,
    Familia          nvarchar(40)  NOT NULL,
    Nombre           nvarchar(120) NOT NULL,
    Unidad           nvarchar(40)  NOT NULL,
    ConDuracion      bit           NOT NULL,
    EvidenciaTipo    varchar(20)   NOT NULL CONSTRAINT CK_CatActividad_Evidencia CHECK (EvidenciaTipo IN
                         ('INCIDENTE', 'INCIDENTE_O_TICKET', 'TICKET', 'TICKET_PROVEEDOR', 'TICKET_O_SOLICITUD', 'SOLICITUD',
                          'LISTA_FOLIOS', 'LLAMADA', 'AGENTE', 'DOCUMENTO', 'ARTICULO', 'CAMBIO', 'PRB')),
    EvidenciaTexto   nvarchar(200) NOT NULL,
    Roles            varchar(30)   NOT NULL,
    MinutosPorUnidad decimal(7, 2) NULL CONSTRAINT CK_CatActividad_MinUnidad CHECK (MinutosPorUnidad > 0),
    PlazoMinutos     int           NULL CONSTRAINT CK_CatActividad_Plazo CHECK (PlazoMinutos > 0),
    Activa           bit           NOT NULL CONSTRAINT DF_CatActividad_Activa DEFAULT (1),
    Orden            int           NOT NULL
);

-- "Resultado (lista corta por actividad)": la propuesta no da los valores.
-- Vacia: mientras una actividad no tenga lista, el resultado es texto corto libre.
CREATE TABLE prod.CatResultado
(
    Codigo    varchar(6)   NOT NULL CONSTRAINT FK_CatResultado_Actividad REFERENCES prod.CatActividad (Codigo),
    Resultado nvarchar(60) NOT NULL,
    Activo    bit          NOT NULL CONSTRAINT DF_CatResultado_Activo DEFAULT (1),
    CONSTRAINT PK_CatResultado PRIMARY KEY CLUSTERED (Codigo, Resultado)
);

/* El registro. Reglas de la propuesta:
   - bloques de 15 minutos (CHECK), mismo dia, fin despues del inicio;
   - Tardia: capturada mas de 24 h despues de terminar (la fija el alta);
   - sin folio se guarda pero no cuenta (lo decide el calculo, sql/68);
   - nunca se borra: se anula con motivo (trigger);
   - el traslape no se impide aqui: el calculo une los intervalos.
   Rol se congela al alta: si la persona cambia de rol, lo ya registrado
   sigue contando para el rol con que se hizo. */
CREATE TABLE prod.Actividad
(
    ActividadId      int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Actividad PRIMARY KEY CLUSTERED,
    PersonaId        int           NOT NULL CONSTRAINT FK_Actividad_Persona REFERENCES prod.Persona (PersonaId),
    Rol              varchar(3)    NOT NULL,
    Fecha            date          NOT NULL,
    Inicio           time(0)       NULL,
    Fin              time(0)       NULL,
    DuracionMin      AS (CASE WHEN Inicio IS NOT NULL AND Fin IS NOT NULL THEN DATEDIFF(MINUTE, Inicio, Fin) END) PERSISTED,
    Codigo           varchar(6)    NOT NULL CONSTRAINT FK_Actividad_Codigo REFERENCES prod.CatActividad (Codigo),
    Cantidad         decimal(9, 2) NOT NULL CONSTRAINT CK_Actividad_Cantidad CHECK (Cantidad > 0),
    EvidenciaFolio   nvarchar(400) NULL,
    EvidenciaDetalle nvarchar(200) NULL,
    IncidenteFuente  varchar(4)    NULL CONSTRAINT CK_Actividad_Fuente CHECK (IncidenteFuente IN ('CRIT', 'INC')),
    IncidenteId      int           NULL,
    AgentePersonaId  int           NULL CONSTRAINT FK_Actividad_Agente REFERENCES prod.Persona (PersonaId),
    Resultado        nvarchar(60)  NULL,
    Comentario       nvarchar(280) NULL,
    Tardia           bit           NOT NULL,
    Token            uniqueidentifier NOT NULL,
    CreadoPor        nvarchar(256) NOT NULL,
    CreadoUtc        datetime2(0)  NOT NULL CONSTRAINT DF_Actividad_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    Anulada          bit           NOT NULL CONSTRAINT DF_Actividad_Anulada DEFAULT (0),
    AnuladaPor       nvarchar(256) NULL,
    AnuladaUtc       datetime2(0)  NULL,
    MotivoAnulacion  nvarchar(500) NULL,
    CONSTRAINT CK_Actividad_Bloques CHECK (
        (Inicio IS NULL AND Fin IS NULL)
        OR (Inicio IS NOT NULL AND Fin IS NOT NULL AND Fin > Inicio
            AND DATEPART(MINUTE, Inicio) % 15 = 0 AND DATEPART(SECOND, Inicio) = 0
            AND DATEPART(MINUTE, Fin) % 15 = 0 AND DATEPART(SECOND, Fin) = 0)),
    CONSTRAINT CK_Actividad_Incidente CHECK ((IncidenteFuente IS NULL AND IncidenteId IS NULL) OR (IncidenteFuente IS NOT NULL AND IncidenteId IS NOT NULL)),
    CONSTRAINT CK_Actividad_Anulacion CHECK ((Anulada = 0 AND AnuladaPor IS NULL AND MotivoAnulacion IS NULL)
                                          OR (Anulada = 1 AND AnuladaPor IS NOT NULL AND AnuladaUtc IS NOT NULL AND LEN(LTRIM(RTRIM(MotivoAnulacion))) > 0))
);
CREATE UNIQUE INDEX UX_Actividad_Token ON prod.Actividad (CreadoPor, Token);
CREATE INDEX IX_Actividad_Persona ON prod.Actividad (PersonaId, Fecha) INCLUDE (Codigo, Inicio, Fin, Cantidad, Anulada);
CREATE INDEX IX_Actividad_Fecha ON prod.Actividad (Fecha) INCLUDE (PersonaId, Codigo, Anulada);

CREATE TABLE prod.ActividadAuditoria
(
    AuditoriaId    int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_ActividadAuditoria PRIMARY KEY CLUSTERED,
    ActividadId    int           NOT NULL CONSTRAINT FK_ActividadAuditoria_Actividad REFERENCES prod.Actividad (ActividadId),
    Mes            date          NOT NULL CONSTRAINT CK_ActividadAuditoria_Mes CHECK (DAY(Mes) = 1),
    SeleccionadaPor nvarchar(256) NOT NULL,
    SeleccionadaUtc datetime2(0) NOT NULL CONSTRAINT DF_ActividadAuditoria_Sel DEFAULT (SYSUTCDATETIME()),
    Resultado      varchar(14)   NULL CONSTRAINT CK_ActividadAuditoria_Resultado CHECK (Resultado IN ('CONFIRMADA', 'NO_CONFIRMADA')),
    Nota           nvarchar(280) NULL,
    RevisadaPor    nvarchar(256) NULL,
    RevisadaUtc    datetime2(0)  NULL
);
CREATE UNIQUE INDEX UX_ActividadAuditoria ON prod.ActividadAuditoria (ActividadId);
CREATE INDEX IX_ActividadAuditoria_Mes ON prod.ActividadAuditoria (Mes);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Lo registrado no se reescribe ni se borra. La cuenta del sitio ya tiene
   DENY; el trigger cubre tambien un UPDATE o DELETE a mano. Lo unico que
   cambia despues del alta es la anulacion, una sola vez. */
CREATE TRIGGER prod.tr_Actividad_SoloAnular ON prod.Actividad
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted)
    BEGIN
        IF EXISTS (SELECT 1 FROM deleted)
            THROW 51801, N'Una actividad registrada no se borra: se anula con motivo.', 1;
        RETURN;
    END;
    IF EXISTS (SELECT 1 FROM inserted AS i JOIN deleted AS d ON d.ActividadId = i.ActividadId
               WHERE d.Anulada = 1
                  OR i.PersonaId <> d.PersonaId OR i.Rol <> d.Rol OR i.Fecha <> d.Fecha
                  OR ISNULL(CONVERT(varchar(8), i.Inicio), '') <> ISNULL(CONVERT(varchar(8), d.Inicio), '')
                  OR ISNULL(CONVERT(varchar(8), i.Fin), '') <> ISNULL(CONVERT(varchar(8), d.Fin), '')
                  OR i.Codigo <> d.Codigo OR i.Cantidad <> d.Cantidad
                  OR ISNULL(i.EvidenciaFolio, N'') <> ISNULL(d.EvidenciaFolio, N'')
                  OR ISNULL(i.EvidenciaDetalle, N'') <> ISNULL(d.EvidenciaDetalle, N'')
                  OR ISNULL(i.IncidenteFuente, '') <> ISNULL(d.IncidenteFuente, '')
                  OR ISNULL(i.IncidenteId, -1) <> ISNULL(d.IncidenteId, -1)
                  OR ISNULL(i.AgentePersonaId, -1) <> ISNULL(d.AgentePersonaId, -1)
                  OR ISNULL(i.Resultado, N'') <> ISNULL(d.Resultado, N'')
                  OR ISNULL(i.Comentario, N'') <> ISNULL(d.Comentario, N'')
                  OR i.Tardia <> d.Tardia OR i.CreadoPor <> d.CreadoPor OR i.CreadoUtc <> d.CreadoUtc)
        THROW 51802, N'Una actividad registrada no cambia: solo se anula, una vez, con motivo.', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 6. KPIs, periodos cerrados y bitacora ----------
   Preparacion = la del analisis de Fase 0 (Ready / Partial / New capture /
   Blocked). Es una propiedad del KPI y no del dato: un KPI Partial se
   muestra como provisional aunque el mes tenga todos sus datos. */
CREATE TABLE prod.CatKpi
(
    Codigo      varchar(40)   NOT NULL CONSTRAINT PK_CatKpi PRIMARY KEY CLUSTERED,
    Area        varchar(3)    NOT NULL CONSTRAINT CK_CatKpi_Area CHECK (Area IN ('SD', 'EU', 'SUP', 'IM', 'PRB')),
    Nombre      nvarchar(120) NOT NULL,
    Formula     nvarchar(400) NOT NULL,
    Preparacion varchar(11)   NOT NULL CONSTRAINT CK_CatKpi_Preparacion CHECK (Preparacion IN ('READY', 'PARTIAL', 'NEW_CAPTURE', 'BLOCKED')),
    Nota        nvarchar(600) NULL,
    Unidad      varchar(8)    NOT NULL CONSTRAINT CK_CatKpi_Unidad CHECK (Unidad IN ('PCT', 'MIN', 'DIAS', 'HORAS', 'CONTEO', 'RAZON')),
    MayorEsMejor bit          NULL,
    Orden       int           NOT NULL
);

CREATE TABLE prod.CalculoCorrida
(
    CorridaId  int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_CalculoCorrida PRIMARY KEY CLUSTERED,
    Desde      date          NOT NULL,
    Hasta      date          NOT NULL,
    Oficial    bit           NOT NULL,
    Reemplaza  int           NULL CONSTRAINT FK_CalculoCorrida_Reemplaza REFERENCES prod.CalculoCorrida (CorridaId),
    Motivo     nvarchar(500) NOT NULL CONSTRAINT CK_CalculoCorrida_Motivo CHECK (LEN(LTRIM(RTRIM(Motivo))) > 0),
    CreadoPor  nvarchar(256) NOT NULL,
    CreadoUtc  datetime2(0)  NOT NULL CONSTRAINT DF_CalculoCorrida_CreadoUtc DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_CalculoCorrida_Periodo CHECK (Hasta >= Desde)
);
-- Una sola corrida oficial por periodo; recalcular la reemplaza (la vieja queda, ya no oficial).
CREATE UNIQUE INDEX UX_CalculoCorrida_Oficial ON prod.CalculoCorrida (Desde, Hasta) WHERE Oficial = 1;

CREATE TABLE prod.ResultadoKpi
(
    CorridaId   int            NOT NULL CONSTRAINT FK_ResultadoKpi_Corrida REFERENCES prod.CalculoCorrida (CorridaId),
    Ambito      varchar(10)    NOT NULL,
    Clave       nvarchar(255)  NOT NULL,
    PersonaId   int            NULL,
    Kpi         varchar(40)    NOT NULL,
    Numerador   decimal(19, 4) NULL,
    Denominador decimal(19, 4) NULL,
    Valor       decimal(19, 6) NULL,
    Valor2      decimal(19, 6) NULL,      -- segundo valor del mismo KPI (P90 del tiempo de resolucion)
    Calidad     varchar(10)    NOT NULL,
    Nota        nvarchar(400)  NULL
);
CREATE CLUSTERED INDEX CX_ResultadoKpi ON prod.ResultadoKpi (CorridaId, Ambito, Kpi);

CREATE TABLE prod.ResultadoEstandar
(
    CorridaId      int           NOT NULL CONSTRAINT FK_ResultadoEstandar_Corrida REFERENCES prod.CalculoCorrida (CorridaId),
    CategoriaClave nvarchar(500) NULL,
    EstandarId     int           NOT NULL,
    Minutos        decimal(7, 2) NOT NULL,
    Tickets        int           NOT NULL
);
CREATE CLUSTERED INDEX CX_ResultadoEstandar ON prod.ResultadoEstandar (CorridaId);

-- Padron, turnos, estandares, parametros, anulaciones: quien, cuando y por que.
CREATE TABLE prod.Evento
(
    EventoId  bigint IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Evento PRIMARY KEY CLUSTERED,
    Entidad   varchar(20)    NOT NULL,
    Clave     nvarchar(200)  NOT NULL,
    Accion    varchar(20)    NOT NULL,
    Detalle   nvarchar(2000) NULL,
    Motivo    nvarchar(500)  NULL,
    Actor     nvarchar(256)  NOT NULL,
    Utc       datetime2(0)   NOT NULL CONSTRAINT DF_Evento_Utc DEFAULT (SYSUTCDATETIME())
);
CREATE INDEX IX_Evento_Entidad ON prod.Evento (Entidad, Clave);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE TRIGGER prod.tr_Evento_SoloAgregar ON prod.Evento
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted)
        THROW 51803, N'La bitacora de Productividad solo crece.', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE TRIGGER prod.tr_Configuracion_SoloAgregar ON prod.Parametro
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted)
        THROW 51804, N'Un parametro no se cambia: se agrega uno nuevo con su fecha de vigencia.', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Un estandar solo puede cerrarse (VigenteHasta, una vez); minutos, clave e inicio no cambian.
CREATE TRIGGER prod.tr_EstandarMinutos_SoloCerrar ON prod.EstandarMinutos
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
        THROW 51805, N'Un estandar no se borra: se cierra y se abre otro.', 1;
    IF EXISTS (SELECT 1 FROM inserted AS i JOIN deleted AS d ON d.EstandarId = i.EstandarId
               WHERE d.VigenteHasta IS NOT NULL
                  OR i.Minutos <> d.Minutos OR i.VigenteDesde <> d.VigenteDesde
                  OR ISNULL(i.CategoriaClave, N'') <> ISNULL(d.CategoriaClave, N'')
                  OR ISNULL(i.Complejidad, '') <> ISNULL(d.Complejidad, ''))
        THROW 51806, N'Un estandar solo se cierra, una vez; para cambiarlo se abre uno nuevo.', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE TRIGGER prod.tr_Resultado_SoloAgregar ON prod.ResultadoKpi
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted)
        THROW 51807, N'Un resultado de un periodo cerrado no cambia: se recalcula en otra corrida.', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 7. Semillas ----------
   Catalogo de actividades: las 20 de la propuesta ("Catalogo de actividades
   para el front"), con su unidad, si lleva duracion, su evidencia y quien.
   "Todos" = los cinco roles de negocio. */
DECLARE @actor nvarchar(256) = ISNULL(NULLIF(ORIGINAL_LOGIN(), N''), N'(login desconocido)');
INSERT prod.CatActividad (Codigo, Familia, Nombre, Unidad, ConDuracion, EvidenciaTipo, EvidenciaTexto, Roles, Orden) VALUES
 ('INC-01', N'Incidentes', N'Conducir war room', N'evento', 1, 'INCIDENTE_O_TICKET', N'Folio del incidente o ticket padre', 'IM,SUP', 10),
 ('INC-02', N'Incidentes', N'Participar en war room', N'evento', 1, 'INCIDENTE', N'Folio del incidente', 'SUP', 20),
 ('INC-03', N'Incidentes', N'Ligar hijos de un masivo', N'tickets ligados', 0, 'TICKET', N'Ticket padre', 'IM,SUP', 30),
 ('INC-04', N'Incidentes', N'Comunicado a tiendas o negocio', N'comunicado', 0, 'INCIDENTE', N'Folio del incidente', 'IM,SUP', 40),
 ('ESC-01', N'Escalaciones', N'Escalacion funcional a N2 o N3', N'escalacion', 1, 'TICKET', N'Ticket (la duracion va hasta la respuesta)', 'SUP', 50),
 ('ESC-02', N'Escalaciones', N'Escalacion a proveedor', N'escalacion', 1, 'TICKET_PROVEEDOR', N'Ticket y folio del proveedor (la duracion va hasta la respuesta)', 'SUP', 60),
 ('ESC-03', N'Escalaciones', N'Escalacion jerarquica (direccion, VIP)', N'escalacion', 1, 'TICKET', N'Ticket', 'SUP,IM', 70),
 ('CAL-01', N'Calidad y equipo', N'Auditoria de tickets', N'tickets revisados', 1, 'LISTA_FOLIOS', N'Lista de folios', 'SUP', 80),
 ('CAL-02', N'Calidad y equipo', N'Escucha de llamadas', N'llamadas revisadas', 1, 'LLAMADA', N'Identificador de la llamada', 'SUP', 90),
 ('CAL-03', N'Calidad y equipo', N'Retroalimentacion o coaching 1:1', N'sesion', 1, 'AGENTE', N'Codigo del agente y tema', 'SUP', 100),
 ('CAL-04', N'Calidad y equipo', N'Capacitacion impartida', N'asistentes', 1, 'DOCUMENTO', N'Lista de asistencia', 'SUP,IM', 110),
 ('CON-01', N'Conocimiento', N'Error conocido o articulo creado o actualizado', N'articulo', 0, 'ARTICULO', N'Identificador del articulo', 'SUP,IM,PRB', 120),
 ('OPE-01', N'Operacion', N'Depuracion de backlog', N'tickets revisados', 1, 'LISTA_FOLIOS', N'Lista de folios', 'SUP', 130),
 ('OPE-02', N'Operacion', N'Planeacion de turnos y cobertura', N'plan', 1, 'DOCUMENTO', N'Plan publicado', 'SUP', 140),
 ('OPE-03', N'Operacion', N'Ventana de cambio o prueba', N'evento', 1, 'CAMBIO', N'Folio del cambio', 'SUP,IM', 150),
 ('MEJ-01', N'Mejora', N'Propuesta de iniciativa o candidato a problema', N'propuesta', 0, 'SOLICITUD', N'Folio de la solicitud en el tablero', 'SUP,IM', 160),
 ('MEJ-02', N'Mejora', N'Sesion de analisis de causa raiz', N'sesion', 1, 'PRB', N'PRB', 'SUP,IM', 170),
 ('MEJ-03', N'Mejora', N'Propuesta de automatizacion (regla del agente, respuesta de SorIA)', N'propuesta', 0, 'TICKET_O_SOLICITUD', N'Ticket o solicitud', 'SUP', 180),
 ('COO-01', N'Coordinacion', N'Reunion con area de negocio o proveedor', N'reunion', 1, 'DOCUMENTO', N'Minuta o invitacion', 'SD,EU,SUP,IM,PRB', 190),
 ('COO-02', N'Coordinacion', N'Reporte manual', N'reporte', 1, 'DOCUMENTO', N'Nombre del reporte', 'SD,EU,SUP,IM,PRB', 200);

/* El estandar por omision: 10 minutos por ticket para TODAS las categorias,
   decision de la direccion mientras sale el analisis por categoria. Desde
   2025-12-01, primer dia de historia continua de tickets (DASHBOARD.md):
   un periodo anterior no tendria estandar y no se calcularia. */
INSERT prod.EstandarMinutos (CategoriaClave, Minutos, Complejidad, VigenteDesde, Motivo, CreadoPor)
VALUES (NULL, 10, NULL, '2025-12-01', N'Estandar temporal por omision: 10 minutos por ticket (decision de la direccion; sin pesos por complejidad).', @actor);

/* Parametros. Los valores son los de la propuesta; Validado = 0 donde ella
   misma dice "por validar" o donde falta una decision (docs/PRODUCTIVIDAD.md,
   tabla de decisiones H1-H10). NULL = sin definir: el KPI no se calcula. */
INSERT prod.Parametro (Clave, VigenteDesde, Valor, Validado, Descripcion, Motivo, CreadoPor) VALUES
 ('GRUPO.SD',                 '2025-12-01', N'Service Desk', 1, N'Nombre del grupo de Service Desk (N1) en Proactivanet', N'DashboardQueries.GruposCallCenter', @actor),
 ('GRUPO.EU',                 '2025-12-01', N'End User',     1, N'Nombre del grupo de End User (N1.5) en Proactivanet', N'DashboardQueries.GruposCallCenter', @actor),
 ('HIST.GRUPOS.DESDE',        '2025-12-01', N'2025-12-01', 1, N'Primer dia con historial continuo de grupos (dbo.TicketsHist): tickets registrados antes no entran a FLR ni contencion', N'DASHBOARD.md', @actor),
 ('LLAM.POST.MIN',            '2025-12-01', NULL,  0, N'Minutos de trabajo posterior a cada llamada contestada', N'Sin medir (estudio de tiempos de enero): cuenta 0 y la pantalla lo dice', @actor),
 ('DISP.RESPALDO.ACTIVO',     '2025-12-01', N'1',  0, N'1 = sin turno capturado se usa la jornada activa (primera a ultima firma del dia)', N'Decision H4: respaldo marcado parcial', @actor),
 ('DISP.RESPALDO.MIN_EVENTOS','2025-12-01', NULL,  0, N'Eventos minimos del dia para usar la jornada activa (NULL = sin minimo)', N'Decision H4 pendiente', @actor),
 ('ACT.TARDIA.CUENTA',        '2025-12-01', N'1',  0, N'1 = una actividad capturada despues de 24 h cuenta (marcada tardia)', N'Decision H6 pendiente', @actor),
 ('ACT.AUDITORIA.APLICA',     '2025-12-01', N'0',  0, N'1 = una actividad NO_CONFIRMADA en auditoria deja de contar', N'Decision H6 pendiente', @actor),
 ('ACT.AUDITORIA.MUESTRA',    '2025-12-01', N'10', 1, N'Registros al azar por persona y mes para auditar', N'Propuesta: 10 por persona al mes', @actor),
 ('SUP.PESO.EQUIPO',          '2025-12-01', N'0.60', 0, N'Peso de la capa de equipo en la calificacion del supervisor', N'Propuesta 60/40; decision H5: no se calcula la compuesta', @actor),
 ('SUP.PESO.PROPIO',          '2025-12-01', N'0.40', 0, N'Peso de la capa propia en la calificacion del supervisor', N'Propuesta 60/40; decision H5', @actor),
 ('SUP.COACH.UMBRAL',         '2025-12-01', N'0.80', 1, N'Agente "bajo la mediana": utilizacion menor a este factor por la mediana de su rol', N'Propuesta: bajo 80% de la mediana', @actor),
 ('SUP.DISPERSION.MIN_AGENTES','2025-12-01', N'3', 1, N'Agentes minimos para calcular dispersion o mostrar una mediana', N'Analisis Fase 0: con menos, la mediana es el dato de un companero', @actor),
 ('META.REABIERTOS.PCT',      '2025-12-01', N'10', 0, N'Meta de reabiertos (%) por agente', N'Propuesta: 10% o menos', @actor),
 ('IM.OBJ.S1.MIN',            '2025-12-01', N'60',  0, N'Objetivo de restablecimiento S1 (minutos)', N'Propuesta: S1 en 1 h (por validar, decision H8)', @actor),
 ('IM.OBJ.S2.MIN',            '2025-12-01', N'240', 0, N'Objetivo de restablecimiento S2 (minutos)', N'Propuesta: S2 en 4 h (por validar, decision H8)', @actor),
 ('IM.WR.S1.MIN',             '2025-12-01', N'15',  0, N'Meta de tiempo a war room S1 (minutos)', N'Propuesta (decision H8)', @actor),
 ('IM.WR.S2.MIN',             '2025-12-01', N'30',  0, N'Meta de tiempo a war room S2 (minutos)', N'Propuesta (decision H8)', @actor),
 ('IM.PRB.DIAS_HABILES',      '2025-12-01', N'5',   0, N'Dias habiles (lunes a viernes, sin feriados) para abrir el PRB de un S1/S2', N'Propuesta; sin calendario de feriados en la base', @actor),
 ('IM.REGISTRO.CAUSA',        '2025-12-01', NULL,  0, N'1 = el registro completo exige la causa (crit.Incidente.CausaIM; lo capturado en el sitio no la tiene). NULL = se mide con los otros cuatro campos', N'Decision H10 pendiente: falta confirmar que CausaIM es la causa del catalogo', @actor),
 ('PRB.ESTADO.ANALISIS',      '2025-12-01', N'En Análisis', 0, N'Estado de dbo.Problem que inicia el tiempo a causa raiz', N'Texto de la propuesta; verificar en QA', @actor),
 ('PRB.ESTADO.SOLUCION',      '2025-12-01', N'En Solución', 0, N'Estado de dbo.Problem que termina el tiempo a causa raiz', N'Texto de la propuesta; verificar en QA', @actor);

/* Los KPIs de la propuesta con la preparacion del analisis de Fase 0
   (seccion B y decisiones H). */
INSERT prod.CatKpi (Codigo, Area, Nombre, Formula, Preparacion, Nota, Unidad, MayorEsMejor, Orden) VALUES
 ('SD.UTILIZACION', 'SD', N'Utilizacion normalizada', N'(tickets x minutos estandar + minutos hablados) / minutos disponibles', 'NEW_CAPTURE', N'Requiere padron y turnos. Estandar por omision 10 min. Trabajo posterior a la llamada sin medir (0). Las actividades registradas se muestran aparte y no suman.', 'PCT', 1, 10),
 ('SD.FLR',         'SD', N'Resolucion en primer nivel', N'resueltos por N1 sin pasar a otro grupo / tickets que entraron por N1', 'PARTIAL', N'Sin listado de escalamientos: historial de grupos por corrida del ETL. Por grupo, no por agente.', 'PCT', 1, 20),
 ('SD.SLA',         'SD', N'SLA', N'resueltos en tiempo / resueltos evaluables (rechazar no es resolver)', 'READY', N'Misma regla que la pestana de SLA (firma de solucion).', 'PCT', 1, 30),
 ('SD.ABANDONO',    'SD', N'Abandono de llamadas', N'colgo tras esperar mas de 1 minuto / llamadas', 'READY', N'Del equipo: una llamada abandonada no tiene agente. Sin las que colgaron antes del minuto, a diferencia del % de la pestana de SLA. Tan fresco como la ultima carga del conmutador.', 'PCT', 0, 40),
 ('SD.REABIERTOS',  'SD', N'Reabiertos', N'resueltos con mas de un intento de solucion / resueltos', 'READY', N'Se cargan al que firmo la ultima solucion.', 'PCT', 0, 50),
 ('SD.RECATEGORIZACION', 'SD', N'Recategorizacion (QA)', N'QA incorrectos / evaluables', 'PARTIAL', N'QA listo por tecnico; la parte QARE por agente espera su regla.', 'PCT', 0, 60),
 ('EU.UTILIZACION', 'EU', N'Utilizacion normalizada', N'igual que N1', 'NEW_CAPTURE', N'Requiere padron y turnos.', 'PCT', 1, 110),
 ('EU.CONTENCION',  'EU', N'Resuelto sin escalar', N'resueltos por End User / tickets que pasaron por End User', 'PARTIAL', N'Historial de grupos por corrida del ETL: un paso breve por End User puede no verse.', 'PCT', 1, 120),
 ('EU.SLA',         'EU', N'SLA', N'igual que N1', 'READY', NULL, 'PCT', 1, 130),
 ('EU.TIEMPO_RES',  'EU', N'Tiempo de resolucion (mediana y P90)', N'de la creacion a la solucion, por complejidad', 'PARTIAL', N'Tiempo transcurrido (incluye espera del usuario). Sin complejidad asignada se agrupa en "Sin clasificar".', 'HORAS', 0, 140),
 ('EU.REABIERTOS',  'EU', N'Reabiertos', N'igual que N1', 'READY', NULL, 'PCT', 0, 150),
 ('EU.REINCIDENCIA','EU', N'Reincidencia a 30 dias', N'tickets de la misma tienda y categoria con uno en los 30 dias anteriores / resueltos', 'PARTIAL', N'Tienda sale del texto NotificadoPor; sin tienda no entra.', 'PCT', 0, 160),
 ('SUP.EQUIPO',     'SUP', N'Tablero del equipo', N'SLA del equipo (con reabiertos, utilizacion y agentes como detalle)', 'PARTIAL', N'Por equipo del padron, en las fechas en que cada agente estuvo en el.', 'PCT', NULL, 210),
 ('SUP.DISPERSION', 'SUP', N'Dispersion entre agentes', N'desviacion estandar / promedio de la utilizacion (tiempo completo)', 'NEW_CAPTURE', N'Solo con utilizacion de turno capturado y al menos el minimo de agentes.', 'PCT', 0, 220),
 ('SUP.COACHING',   'SUP', N'Coaching que funciona', N'agentes bajo 80% de la mediana o sobre la meta de reabiertos con CAL-03 en el mes', 'NEW_CAPTURE', NULL, 'PCT', 1, 230),
 ('SUP.TIEMPO_EVIDENCIA', 'SUP', N'Tiempo con evidencia', N'(minutos de actividades con folio + minutos estandar de lo que atendio) / minutos disponibles', 'NEW_CAPTURE', NULL, 'PCT', 1, 240),
 ('SUP.PERFIL',     'SUP', N'Perfil del tiempo', N'% del tiempo con evidencia por familia de actividad', 'NEW_CAPTURE', NULL, 'PCT', NULL, 250),
 ('SUP.ESCALACIONES','SUP', N'Escalaciones a tiempo', N'escalaciones respondidas dentro del plazo / escalaciones registradas', 'BLOCKED', N'Decision H3: no hay plazo definido.', 'PCT', 1, 260),
 ('SUP.AUDITORIAS', 'SUP', N'Auditoria de calidad', N'tickets o llamadas revisadas por agente al mes', 'NEW_CAPTURE', NULL, 'RAZON', 1, 270),
 ('SUP.COMPUESTA',  'SUP', N'Calificacion 60/40', N'equipo x peso + propia x peso', 'BLOCKED', N'Decision H5: falta definir cada capa como un solo numero.', 'RAZON', 1, 280),
 ('IM.WAR_ROOM',    'IM', N'Tiempo a war room', N'hora del war room - hora del aviso al IM, S1 y S2', 'PARTIAL', N'En el Excel (crit) las horas no traen fecha: un cruce de medianoche se marca.', 'MIN', 0, 310),
 ('IM.RESTABLECIDO','IM', N'Restablecido en objetivo', N'incidentes dentro del objetivo de su severidad / incidentes', 'PARTIAL', N'Objetivos por validar (decision H8).', 'PCT', 1, 320),
 ('IM.REGISTRO',    'IM', N'Registro completo', N'masivos con inicio, fin, tienda, causa y ticket padre / masivos', 'PARTIAL', N'Causa del catalogo sin mapear (decision H10): se calcula con los otros cuatro campos.', 'PCT', 1, 330),
 ('IM.HIJOS',       'IM', N'Hijos ligados al padre', N'tickets del masivo ligados / tickets del masivo', 'BLOCKED', N'Decision H9: falta la regla del script 101.', 'PCT', 1, 340),
 ('IM.PASO_PRB',    'IM', N'Paso a problemas', N'S1 y S2 con PRB abierto en 5 dias habiles / S1 y S2', 'PARTIAL', N'TicketProblema es texto libre; dias habiles sin feriados.', 'PCT', 1, 350),
 ('IM.RECURRENCIA', 'IM', N'Recurrencia', N'incidentes con la misma aplicacion en los 30 dias anteriores / incidentes', 'PARTIAL', N'No hay campo de sintoma: solo aplicacion.', 'PCT', 0, 360),
 ('IM.CARGA',       'IM', N'Carga por IM', N'incidentes ponderados (S1=8, S2=4, S3=2, S4=1) + horas de war room', 'PARTIAL', N'Para repartir, no para ranking. En el Excel el IM es nombre de pila.', 'RAZON', NULL, 370),
 ('PRB.EVITADOS',   'PRB', N'Tickets evitados', N'esperado - real en la categoria de cada iniciativa medida', 'READY', NULL, 'CONTEO', 1, 410),
 ('PRB.LOGRO',      'PRB', N'Logro contra compromiso', N'suma logro / suma compromiso', 'READY', NULL, 'PCT', 1, 420),
 ('PRB.EFECTIVAS',  'PRB', N'Iniciativas efectivas', N'medidas con 90% o mas de su compromiso / medidas', 'READY', NULL, 'PCT', 1, 430),
 ('PRB.VENCIDAS',   'PRB', N'Vencidas', N'promedio de vencidas por aviso', 'READY', NULL, 'RAZON', 0, 440),
 ('PRB.FECHAS',     'PRB', N'Fechas recorridas', N'cambios de fecha compromiso hacia adelante en el periodo', 'READY', N'Excluye filas reconstruidas.', 'CONTEO', 0, 450),
 ('PRB.CAUSA_RAIZ', 'PRB', N'Tiempo a causa raiz', N'mediana de dias de En Analisis a En Solucion', 'PARTIAL', N'Exacto solo desde que existe el registro de estados.', 'DIAS', 0, 460),
 ('PRB.REBOTE',     'PRB', N'Rebote', N'iniciativas que bajaron y volvieron a subir / evaluables', 'READY', NULL, 'PCT', 0, 470);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 8. Acceso ----------
   El rol del modulo sale del modelo central (adm.tvf_Autorizacion_Vigente);
   el ADM global entra como ADMIN mientras el modulo este activo. PersonaId =
   la fila del padron con la misma cuenta (puede no haber: un ADMIN puede no
   ser medido). */
CREATE FUNCTION prod.tvf_Acceso (@Actor nvarchar(4000))
RETURNS TABLE
AS
RETURN
    SELECT TOP (1)
           Rol = CONVERT(varchar(12), x.Rol),
           PersonaId = (SELECT p.PersonaId FROM prod.Persona AS p
                        WHERE p.Cuenta = UPPER(LTRIM(RTRIM(@Actor))) AND p.Activo = 1)
    FROM (
        SELECT Rol = 'ADMIN', Orden = 0
        FROM adm.tvf_Autorizacion_Vigente(@Actor) AS v
        WHERE v.Ambito = 'GLOBAL'
          AND EXISTS (SELECT 1 FROM adm.Modulo AS m WHERE m.Codigo = 'PRODUCTIVIDAD' AND m.Activo = 1)
        UNION ALL
        SELECT v.Rol, 1
        FROM adm.tvf_Autorizacion_Vigente(@Actor) AS v
        WHERE v.Ambito = 'MODULO' AND v.Modulo = 'PRODUCTIVIDAD' AND v.Nivel IS NOT NULL
    ) AS x
    ORDER BY x.Orden;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Quien ve los datos PERSONALES de quien, y en que fechas (seccion E del
   analisis). VeComentario: el autor, su supervisor y ADMIN; GERENCIA no.
     ADMIN, GERENCIA  todos, todo el rango.
     cualquiera       a si mismo.
     SUPERVISOR       a los agentes de su equipo, solo en las fechas en que
                      estuvieron en el (un cambio de equipo no filtra historia).
   Hasta es EXCLUIDO, como en el padron. */
CREATE FUNCTION prod.tvf_Visible (@Actor nvarchar(4000), @Desde date, @Hasta date)
RETURNS TABLE
AS
RETURN
    SELECT p.PersonaId, Desde = @Desde, Hasta = DATEADD(DAY, 1, @Hasta),
           VeComentario = CONVERT(bit, CASE WHEN a.Rol = 'ADMIN' THEN 1 ELSE 0 END)
    FROM prod.tvf_Acceso(@Actor) AS a
    CROSS JOIN prod.Persona AS p
    WHERE a.Rol IN ('ADMIN', 'GERENCIA') AND p.PersonaId <> ISNULL(a.PersonaId, -1)
    UNION ALL
    SELECT a.PersonaId, @Desde, DATEADD(DAY, 1, @Hasta), CONVERT(bit, 1)
    FROM prod.tvf_Acceso(@Actor) AS a
    WHERE a.PersonaId IS NOT NULL
    UNION ALL
    SELECT e.PersonaId,
           CASE WHEN e.VigenteDesde > @Desde THEN e.VigenteDesde ELSE @Desde END,
           CASE WHEN e.VigenteHasta IS NULL OR e.VigenteHasta > DATEADD(DAY, 1, @Hasta) THEN DATEADD(DAY, 1, @Hasta) ELSE e.VigenteHasta END,
           CONVERT(bit, 1)
    FROM prod.tvf_Acceso(@Actor) AS a
    JOIN prod.PersonaEquipo AS e ON e.SupervisorId = a.PersonaId
    WHERE a.Rol = 'SUPERVISOR'
      AND e.VigenteDesde <= @Hasta
      AND (e.VigenteHasta IS NULL OR e.VigenteHasta > @Desde)
      AND e.PersonaId <> a.PersonaId;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- El valor vigente de un parametro en una fecha (NULL si no hay o esta sin definir).
CREATE FUNCTION prod.tvf_Parametro (@Clave varchar(60), @Fecha date)
RETURNS TABLE
AS
RETURN
    SELECT TOP (1) p.Valor, p.Validado, p.VigenteDesde
    FROM prod.Parametro AS p
    WHERE p.Clave = @Clave AND p.VigenteDesde <= @Fecha
    ORDER BY p.VigenteDesde DESC;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* El estandar de una categoria en una fecha: el de la categoria si lo hay,
   si no el por omision (CategoriaClave NULL). Sin ninguno vigente: nada (el
   ticket no se valora y el calculo lo cuenta). */
CREATE FUNCTION prod.tvf_Estandar (@Categoria nvarchar(500), @Fecha date)
RETURNS TABLE
AS
RETURN
    SELECT TOP (1) e.EstandarId, e.Minutos, e.Complejidad, e.CategoriaClave
    FROM prod.EstandarMinutos AS e
    WHERE (e.CategoriaClave = LTRIM(RTRIM(@Categoria)) OR e.CategoriaClave IS NULL)
      AND e.VigenteDesde <= @Fecha
      AND (e.VigenteHasta IS NULL OR e.VigenteHasta > @Fecha)
    ORDER BY CASE WHEN e.CategoriaClave IS NULL THEN 1 ELSE 0 END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 9. Sesion ----------
   Lo que la pagina necesita para dibujarse. 51800 = sin rol en el modulo. */
CREATE PROCEDURE prod.usp_Sesion
    @Actor nvarchar(256)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @rol varchar(12), @pid int;
    SELECT @rol = Rol, @pid = PersonaId FROM prod.tvf_Acceso(@Actor);
    IF @rol IS NULL THROW 51800, N'Sin rol en el modulo Productividad.', 1;
    DECLARE @hoy date = CONVERT(date, DATEADD(HOUR, -6, SYSUTCDATETIME()));
    SELECT Rol = @rol, PersonaId = @pid,
           Nombre = (SELECT Nombre FROM prod.Persona WHERE PersonaId = @pid),
           RolNegocio = (SELECT TOP (1) r.Rol FROM prod.PersonaRol AS r
                         WHERE r.PersonaId = @pid AND r.VigenteDesde <= @hoy AND (r.VigenteHasta IS NULL OR r.VigenteHasta > @hoy)),
           Hoy = @hoy;
    SELECT Codigo, Familia, Nombre, Unidad, ConDuracion, EvidenciaTipo, EvidenciaTexto, Roles, MinutosPorUnidad, PlazoMinutos
    FROM prod.CatActividad WHERE Activa = 1 ORDER BY Orden;
    SELECT Codigo, Resultado FROM prod.CatResultado WHERE Activo = 1 ORDER BY Codigo, Resultado;
    SELECT Codigo, Area, Nombre, Formula, Preparacion, Nota, Unidad, MayorEsMejor FROM prod.CatKpi ORDER BY Orden;
    -- Agentes del equipo vigente (supervisor) o todos (ADMIN/GERENCIA): para filtros y coaching.
    SELECT p.PersonaId, p.Nombre
    FROM prod.Persona AS p
    WHERE p.Activo = 1
      AND (   @rol IN ('ADMIN', 'GERENCIA')
           OR EXISTS (SELECT 1 FROM prod.PersonaEquipo AS e
                      WHERE e.PersonaId = p.PersonaId AND e.SupervisorId = @pid
                        AND e.VigenteDesde <= @hoy AND (e.VigenteHasta IS NULL OR e.VigenteHasta > @hoy)))
    ORDER BY p.Nombre;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 10. Padron (solo ADMIN, decision H1) ---------- */
CREATE PROCEDURE prod.usp_Persona_Guardar
    @Actor     nvarchar(256),
    @PersonaId int = NULL,          -- NULL = alta
    @Cuenta    nvarchar(256),
    @Nombre    nvarchar(200),
    @Activo    bit = 1,
    @Motivo    nvarchar(500),
    @PersonaIdNuevo int = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor) WHERE Rol = 'ADMIN') THROW 51810, N'Solo el administrador de Productividad mantiene el padron.', 1;
    IF LEN(LTRIM(RTRIM(ISNULL(@Motivo, N'')))) = 0 THROW 51811, N'Falta el motivo.', 1;
    DECLARE @cuentaNorm nvarchar(256) = UPPER(LTRIM(RTRIM(@Cuenta)));
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    BEGIN TRAN;
    IF @PersonaId IS NULL
    BEGIN
        IF EXISTS (SELECT 1 FROM prod.Persona WITH (UPDLOCK, HOLDLOCK) WHERE Cuenta = @cuentaNorm) THROW 51812, N'La cuenta ya esta en el padron.', 1;
        INSERT prod.Persona (Cuenta, Nombre, Activo, CreadoPor) VALUES (@cuentaNorm, LTRIM(RTRIM(@Nombre)), ISNULL(@Activo, 1), @a);
        SET @PersonaIdNuevo = SCOPE_IDENTITY();
        INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor)
        VALUES ('PERSONA', CONVERT(nvarchar(20), @PersonaIdNuevo), 'ALTA', @cuentaNorm + N' | ' + LTRIM(RTRIM(@Nombre)), @Motivo, @a);
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM prod.Persona WITH (UPDLOCK) WHERE PersonaId = @PersonaId) THROW 51813, N'No existe esa persona.', 1;
        IF EXISTS (SELECT 1 FROM prod.Persona WHERE Cuenta = @cuentaNorm AND PersonaId <> @PersonaId) THROW 51812, N'La cuenta ya esta en el padron.', 1;
        UPDATE prod.Persona SET Cuenta = @cuentaNorm, Nombre = LTRIM(RTRIM(@Nombre)), Activo = ISNULL(@Activo, 1),
               ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME()
        WHERE PersonaId = @PersonaId;
        SET @PersonaIdNuevo = @PersonaId;
        INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor)
        VALUES ('PERSONA', CONVERT(nvarchar(20), @PersonaId), 'CAMBIO',
                @cuentaNorm + N' | ' + LTRIM(RTRIM(@Nombre)) + N' | activo=' + CONVERT(nvarchar(1), ISNULL(@Activo, 1)), @Motivo, @a);
    END;
    COMMIT;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Alias con vigencia. El mismo valor (p. ej. un nombre de tecnico) no puede
   apuntar a dos personas en fechas que se cruzan: el KPI de una se cargaria
   a la otra. */
CREATE PROCEDURE prod.usp_Alias_Agregar
    @Actor     nvarchar(256),
    @PersonaId int,
    @Tipo      varchar(12),
    @Valor     nvarchar(255),
    @Desde     date,
    @Hasta     date = NULL,
    @Motivo    nvarchar(500)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor) WHERE Rol = 'ADMIN') THROW 51810, N'Solo el administrador de Productividad mantiene el padron.', 1;
    IF LEN(LTRIM(RTRIM(ISNULL(@Motivo, N'')))) = 0 THROW 51811, N'Falta el motivo.', 1;
    IF @Desde IS NULL OR (@Hasta IS NOT NULL AND @Hasta <= @Desde) THROW 51814, N'Vigencia invalida.', 1;
    DECLARE @v nvarchar(255) = LTRIM(RTRIM(@Valor));
    IF @Tipo = 'EXTENSION' SET @v = CONVERT(nvarchar(255), TRY_CONVERT(int, @v));
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    BEGIN TRAN;
    IF NOT EXISTS (SELECT 1 FROM prod.Persona WHERE PersonaId = @PersonaId) THROW 51813, N'No existe esa persona.', 1;
    IF EXISTS (SELECT 1 FROM prod.PersonaAlias WITH (UPDLOCK, HOLDLOCK)
               WHERE Tipo = @Tipo AND Valor = @v
                 AND VigenteDesde < ISNULL(@Hasta, '9999-12-31')
                 AND ISNULL(VigenteHasta, '9999-12-31') > @Desde)
        THROW 51815, N'Ese alias ya apunta a alguien en esas fechas: cierre el anterior primero.', 1;
    INSERT prod.PersonaAlias (PersonaId, Tipo, Valor, VigenteDesde, VigenteHasta, CreadoPor)
    VALUES (@PersonaId, @Tipo, @v, @Desde, @Hasta, @a);
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor)
    VALUES ('ALIAS', CONVERT(nvarchar(20), @PersonaId), 'ALTA',
            @Tipo + N' ' + @v + N' desde ' + CONVERT(nvarchar(10), @Desde, 23) + ISNULL(N' hasta ' + CONVERT(nvarchar(10), @Hasta, 23), N''), @Motivo, @a);
    COMMIT;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Cierra un alias desde una fecha (excluida). No se borra: la historia lo usa.
CREATE PROCEDURE prod.usp_Alias_Cerrar
    @Actor   nvarchar(256),
    @AliasId int,
    @Hasta   date,
    @Motivo  nvarchar(500)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor) WHERE Rol = 'ADMIN') THROW 51810, N'Solo el administrador de Productividad mantiene el padron.', 1;
    IF LEN(LTRIM(RTRIM(ISNULL(@Motivo, N'')))) = 0 THROW 51811, N'Falta el motivo.', 1;
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    BEGIN TRAN;
    IF NOT EXISTS (SELECT 1 FROM prod.PersonaAlias WITH (UPDLOCK) WHERE AliasId = @AliasId AND VigenteHasta IS NULL AND VigenteDesde < @Hasta)
        THROW 51814, N'Vigencia invalida o alias ya cerrado.', 1;
    UPDATE prod.PersonaAlias SET VigenteHasta = @Hasta WHERE AliasId = @AliasId;
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor)
    SELECT 'ALIAS', CONVERT(nvarchar(20), PersonaId), 'CIERRE', Tipo + N' ' + Valor + N' hasta ' + CONVERT(nvarchar(10), @Hasta, 23), @Motivo, @a
    FROM prod.PersonaAlias WHERE AliasId = @AliasId;
    COMMIT;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Rol de negocio o equipo desde una fecha: cierra el vigente y abre el
   nuevo. @Rol NULL / @SupervisorId NULL = queda sin rol / sin equipo.
   No se reescribe el pasado: @Desde debe ser posterior al inicio del vigente. */
CREATE PROCEDURE prod.usp_PersonaRol_Definir
    @Actor          nvarchar(256),
    @PersonaId      int,
    @Rol            varchar(3) = NULL,
    @TiempoCompleto bit = 1,
    @Desde          date,
    @Motivo         nvarchar(500)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor) WHERE Rol = 'ADMIN') THROW 51810, N'Solo el administrador de Productividad mantiene el padron.', 1;
    IF LEN(LTRIM(RTRIM(ISNULL(@Motivo, N'')))) = 0 THROW 51811, N'Falta el motivo.', 1;
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    BEGIN TRAN;
    IF NOT EXISTS (SELECT 1 FROM prod.Persona WHERE PersonaId = @PersonaId) THROW 51813, N'No existe esa persona.', 1;
    IF EXISTS (SELECT 1 FROM prod.PersonaRol WITH (UPDLOCK, HOLDLOCK) WHERE PersonaId = @PersonaId AND VigenteDesde >= @Desde)
        THROW 51816, N'Ya hay un rol que empieza en esa fecha o despues: no se reescribe el pasado.', 1;
    UPDATE prod.PersonaRol SET VigenteHasta = @Desde
    WHERE PersonaId = @PersonaId AND (VigenteHasta IS NULL OR VigenteHasta > @Desde);
    IF @Rol IS NOT NULL
        INSERT prod.PersonaRol (PersonaId, Rol, TiempoCompleto, VigenteDesde, CreadoPor)
        VALUES (@PersonaId, @Rol, ISNULL(@TiempoCompleto, 1), @Desde, @a);
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor)
    VALUES ('ROL', CONVERT(nvarchar(20), @PersonaId), 'DEFINIR',
            ISNULL(@Rol, N'(sin rol)') + N' tc=' + CONVERT(nvarchar(1), ISNULL(@TiempoCompleto, 1)) + N' desde ' + CONVERT(nvarchar(10), @Desde, 23), @Motivo, @a);
    COMMIT;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE prod.usp_Equipo_Definir
    @Actor        nvarchar(256),
    @PersonaId    int,
    @SupervisorId int = NULL,
    @Desde        date,
    @Motivo       nvarchar(500)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor) WHERE Rol = 'ADMIN') THROW 51810, N'Solo el administrador de Productividad mantiene el padron.', 1;
    IF LEN(LTRIM(RTRIM(ISNULL(@Motivo, N'')))) = 0 THROW 51811, N'Falta el motivo.', 1;
    IF @SupervisorId = @PersonaId THROW 51817, N'Una persona no es su propio supervisor.', 1;
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    BEGIN TRAN;
    IF NOT EXISTS (SELECT 1 FROM prod.Persona WHERE PersonaId = @PersonaId)
       OR (@SupervisorId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM prod.Persona WHERE PersonaId = @SupervisorId))
        THROW 51813, N'No existe esa persona.', 1;
    IF EXISTS (SELECT 1 FROM prod.PersonaEquipo WITH (UPDLOCK, HOLDLOCK) WHERE PersonaId = @PersonaId AND VigenteDesde >= @Desde)
        THROW 51816, N'Ya hay un equipo que empieza en esa fecha o despues: no se reescribe el pasado.', 1;
    UPDATE prod.PersonaEquipo SET VigenteHasta = @Desde
    WHERE PersonaId = @PersonaId AND (VigenteHasta IS NULL OR VigenteHasta > @Desde);
    IF @SupervisorId IS NOT NULL
        INSERT prod.PersonaEquipo (PersonaId, SupervisorId, VigenteDesde, CreadoPor) VALUES (@PersonaId, @SupervisorId, @Desde, @a);
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor)
    VALUES ('EQUIPO', CONVERT(nvarchar(20), @PersonaId), 'DEFINIR',
            N'supervisor ' + ISNULL(CONVERT(nvarchar(20), @SupervisorId), N'(ninguno)') + N' desde ' + CONVERT(nvarchar(10), @Desde, 23), @Motivo, @a);
    COMMIT;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* El padron completo (ADMIN, GERENCIA) con sugerencias de extensiones:
   dbo.CatAgenteTecnico (y Alias) ya relaciona extension y tecnico; se
   sugiere la extension de quien tiene ese nombre de tecnico como alias y
   aun no la tiene. Se sugiere, no se da de alta: lo confirma el ADMIN. */
CREATE PROCEDURE prod.usp_Padron_Listar
    @Actor nvarchar(256)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor) WHERE Rol IN ('ADMIN', 'GERENCIA')) THROW 51810, N'Solo administracion y gerencia ven el padron.', 1;
    SELECT PersonaId, Cuenta, Nombre, Activo FROM prod.Persona ORDER BY Nombre;
    SELECT AliasId, PersonaId, Tipo, Valor, VigenteDesde, VigenteHasta FROM prod.PersonaAlias ORDER BY PersonaId, Tipo, VigenteDesde;
    SELECT PersonaRolId, PersonaId, Rol, TiempoCompleto, VigenteDesde, VigenteHasta FROM prod.PersonaRol ORDER BY PersonaId, VigenteDesde;
    SELECT PersonaEquipoId, PersonaId, SupervisorId, VigenteDesde, VigenteHasta FROM prod.PersonaEquipo ORDER BY PersonaId, VigenteDesde;
    IF OBJECT_ID(N'dbo.CatAgenteTecnico', N'U') IS NOT NULL
        EXEC (N'
        SELECT DISTINCT a.PersonaId, Extension = CONVERT(nvarchar(20), c.NumeroAgente), c.Tecnico
        FROM prod.PersonaAlias AS a
        JOIN dbo.CatAgenteTecnico AS c ON c.Tecnico = a.Valor AND c.Habilitado = 1
        WHERE a.Tipo = ''TECNICO'' AND a.VigenteHasta IS NULL
          AND NOT EXISTS (SELECT 1 FROM prod.PersonaAlias AS x
                          WHERE x.Tipo = ''EXTENSION'' AND x.Valor = CONVERT(nvarchar(20), c.NumeroAgente) AND x.VigenteHasta IS NULL)
        ORDER BY a.PersonaId;');
    ELSE
        SELECT PersonaId = CONVERT(int, NULL), Extension = CONVERT(nvarchar(20), NULL), Tecnico = CONVERT(nvarchar(255), NULL) WHERE 1 = 0;
    SELECT TOP (200) EventoId, Entidad, Clave, Accion, Detalle, Motivo, Actor, Utc FROM prod.Evento ORDER BY EventoId DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 11. Estandares y parametros ----------
   Definir un estandar desde una fecha cierra el vigente de esa clave en esa
   fecha y abre el nuevo. Fechas pasadas se permiten (p. ej. el estudio de
   tiempos vale desde su inicio), pero un periodo CERRADO no cambia: sus
   resultados estan congelados (prod.ResultadoKpi). Antes del inicio del
   vigente, no: eso reescribiria un estandar que ya se uso. */
CREATE PROCEDURE prod.usp_Estandar_Definir
    @Actor       nvarchar(256),
    @Categoria   nvarchar(500) = NULL,     -- NULL = por omision
    @Minutos     decimal(7, 2),
    @Complejidad varchar(10) = NULL,
    @Desde       date,
    @Motivo      nvarchar(500)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor) WHERE Rol = 'ADMIN') THROW 51810, N'Solo el administrador de Productividad define estandares.', 1;
    IF LEN(LTRIM(RTRIM(ISNULL(@Motivo, N'')))) = 0 THROW 51811, N'Falta el motivo.', 1;
    IF @Minutos IS NULL OR @Minutos <= 0 OR @Minutos > 1440 THROW 51818, N'Minutos fuera de rango (0 a 1440).', 1;
    IF @Desde IS NULL THROW 51814, N'Vigencia invalida.', 1;
    DECLARE @cat nvarchar(500) = NULLIF(LTRIM(RTRIM(@Categoria)), N'');
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    BEGIN TRAN;
    IF EXISTS (SELECT 1 FROM prod.EstandarMinutos WITH (UPDLOCK, HOLDLOCK)
               WHERE ((@cat IS NULL AND CategoriaClave IS NULL) OR CategoriaClave = @cat) AND VigenteDesde >= @Desde)
        THROW 51816, N'Ya hay un estandar de esa categoria que empieza en esa fecha o despues: no se reescribe el pasado.', 1;
    UPDATE prod.EstandarMinutos SET VigenteHasta = @Desde, CerradoPor = @a, CerradoUtc = SYSUTCDATETIME()
    WHERE ((@cat IS NULL AND CategoriaClave IS NULL) OR CategoriaClave = @cat) AND VigenteHasta IS NULL;
    INSERT prod.EstandarMinutos (CategoriaClave, Minutos, Complejidad, VigenteDesde, Motivo, CreadoPor)
    VALUES (@cat, @Minutos, @Complejidad, @Desde, @Motivo, @a);
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor)
    VALUES ('ESTANDAR', ISNULL(@cat, N'(por omision)'), 'DEFINIR',
            CONVERT(nvarchar(20), @Minutos) + N' min' + ISNULL(N' ' + @Complejidad, N'') + N' desde ' + CONVERT(nvarchar(10), @Desde, 23), @Motivo, @a);
    COMMIT;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Cualquier rol del modulo ve los estandares: la regla del calculo es publica.
CREATE PROCEDURE prod.usp_Estandar_Listar
    @Actor nvarchar(256)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor)) THROW 51800, N'Sin rol en el modulo Productividad.', 1;
    SELECT EstandarId, CategoriaClave, Minutos, Complejidad, VigenteDesde, VigenteHasta, Motivo, CreadoPor, CreadoUtc
    FROM prod.EstandarMinutos ORDER BY CASE WHEN CategoriaClave IS NULL THEN 0 ELSE 1 END, CategoriaClave, VigenteDesde;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE prod.usp_Parametro_Definir
    @Actor    nvarchar(256),
    @Clave    varchar(60),
    @Valor    nvarchar(200) = NULL,
    @Validado bit = 0,
    @Desde    date,
    @Motivo   nvarchar(500)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor) WHERE Rol = 'ADMIN') THROW 51810, N'Solo el administrador de Productividad define parametros.', 1;
    IF LEN(LTRIM(RTRIM(ISNULL(@Motivo, N'')))) = 0 THROW 51811, N'Falta el motivo.', 1;
    DECLARE @desc nvarchar(400) = (SELECT TOP (1) Descripcion FROM prod.Parametro WHERE Clave = @Clave ORDER BY VigenteDesde DESC);
    IF @desc IS NULL THROW 51819, N'Parametro desconocido.', 1;
    IF EXISTS (SELECT 1 FROM prod.Parametro WHERE Clave = @Clave AND VigenteDesde >= @Desde)
        THROW 51816, N'Ya hay un valor que empieza en esa fecha o despues: no se reescribe el pasado.', 1;
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    BEGIN TRAN;
    INSERT prod.Parametro (Clave, VigenteDesde, Valor, Validado, Descripcion, Motivo, CreadoPor)
    VALUES (@Clave, @Desde, NULLIF(LTRIM(RTRIM(@Valor)), N''), ISNULL(@Validado, 0), @desc, @Motivo, @a);
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor)
    VALUES ('PARAMETRO', @Clave, 'DEFINIR', ISNULL(@Valor, N'(sin definir)') + N' validado=' + CONVERT(nvarchar(1), ISNULL(@Validado, 0))
            + N' desde ' + CONVERT(nvarchar(10), @Desde, 23), @Motivo, @a);
    COMMIT;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE prod.usp_Parametro_Listar
    @Actor nvarchar(256)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor)) THROW 51800, N'Sin rol en el modulo Productividad.', 1;
    SELECT Clave, VigenteDesde, Valor, Validado, Descripcion, Motivo, CreadoPor, CreadoUtc
    FROM prod.Parametro ORDER BY Clave, VigenteDesde;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 12. Disponibilidad ----------
   ADMIN para cualquiera; SUPERVISOR solo para su equipo en esa fecha. */
CREATE FUNCTION prod.tvf_PuedeCapturarDe (@Actor nvarchar(4000), @PersonaId int, @Fecha date)
RETURNS TABLE
AS
RETURN
    SELECT Puede = CONVERT(bit, CASE
        WHEN a.Rol = 'ADMIN' THEN 1
        WHEN a.Rol = 'SUPERVISOR' AND EXISTS (SELECT 1 FROM prod.PersonaEquipo AS e
                                              WHERE e.PersonaId = @PersonaId AND e.SupervisorId = a.PersonaId
                                                AND e.VigenteDesde <= @Fecha AND (e.VigenteHasta IS NULL OR e.VigenteHasta > @Fecha)) THEN 1
        ELSE 0 END)
    FROM prod.tvf_Acceso(@Actor) AS a;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Turnos de un rango de fechas en los dias de la semana marcados
   (@Dias = 7 caracteres '1'/'0', lunes primero). @Inicio NULL = quitar el
   turno de esos dias. Todo o nada: si una fecha no se puede, ninguna. */
CREATE PROCEDURE prod.usp_Turno_Guardar
    @Actor     nvarchar(256),
    @PersonaId int,
    @Desde     date,
    @Hasta     date,
    @Dias      char(7) = '1111111',
    @Inicio    time(0) = NULL,
    @Fin       time(0) = NULL,
    @Motivo    nvarchar(500) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @Desde IS NULL OR @Hasta IS NULL OR @Hasta < @Desde OR DATEDIFF(DAY, @Desde, @Hasta) > 92 THROW 51820, N'Rango de fechas invalido (maximo 93 dias).', 1;
    IF @Dias IS NULL OR @Dias LIKE '%[^01]%' OR LEN(@Dias) <> 7 THROW 51820, N'Dias de la semana invalidos.', 1;
    IF (@Inicio IS NULL AND @Fin IS NOT NULL) OR (@Inicio IS NOT NULL AND @Fin IS NULL) OR @Inicio = @Fin THROW 51821, N'Turno invalido.', 1;
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @f TABLE (Fecha date PRIMARY KEY);
    -- Lunes = 1 sin depender de SET DATEFIRST: 2001-01-01 fue lunes.
    INSERT @f (Fecha)
    SELECT d FROM (SELECT d = DATEADD(DAY, n, @Desde)
                   FROM (SELECT TOP (DATEDIFF(DAY, @Desde, @Hasta) + 1) n = ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1
                         FROM sys.all_objects) AS t) AS x
    WHERE SUBSTRING(@Dias, DATEDIFF(DAY, '2001-01-01', d) % 7 + 1, 1) = '1';
    IF EXISTS (SELECT 1 FROM @f AS f OUTER APPLY prod.tvf_PuedeCapturarDe(@Actor, @PersonaId, f.Fecha) AS p WHERE ISNULL(p.Puede, 0) = 0)
        THROW 51822, N'Solo el administrador o el supervisor del equipo en esas fechas captura su disponibilidad.', 1;
    BEGIN TRAN;
    IF @Inicio IS NULL
        DELETE t FROM prod.Turno AS t JOIN @f AS f ON f.Fecha = t.Fecha WHERE t.PersonaId = @PersonaId;
    ELSE
    BEGIN
        UPDATE t SET InicioTurno = @Inicio, FinTurno = @Fin, ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME()
        FROM prod.Turno AS t JOIN @f AS f ON f.Fecha = t.Fecha WHERE t.PersonaId = @PersonaId;
        INSERT prod.Turno (PersonaId, Fecha, InicioTurno, FinTurno, CreadoPor)
        SELECT @PersonaId, f.Fecha, @Inicio, @Fin, @a FROM @f AS f
        WHERE NOT EXISTS (SELECT 1 FROM prod.Turno AS t WHERE t.PersonaId = @PersonaId AND t.Fecha = f.Fecha);
    END;
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor)
    VALUES ('TURNO', CONVERT(nvarchar(20), @PersonaId), CASE WHEN @Inicio IS NULL THEN 'QUITAR' ELSE 'GUARDAR' END,
            CONVERT(nvarchar(10), @Desde, 23) + N'..' + CONVERT(nvarchar(10), @Hasta, 23) + N' dias ' + @Dias
            + ISNULL(N' ' + CONVERT(nvarchar(5), @Inicio, 108) + N'-' + CONVERT(nvarchar(5), @Fin, 108), N'')
            + N' (' + CONVERT(nvarchar(10), (SELECT COUNT(*) FROM @f)) + N' dias)', @Motivo, @a);
    COMMIT;
    SELECT Dias = COUNT(*) FROM @f;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE prod.usp_Ausencia_Agregar
    @Actor     nvarchar(256),
    @PersonaId int,
    @Tipo      varchar(22),
    @Inicio    datetime2(0),
    @Fin       datetime2(0),
    @Nota      nvarchar(200) = NULL,
    @AusenciaId int = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @Inicio IS NULL OR @Fin IS NULL OR @Fin <= @Inicio OR DATEDIFF(DAY, @Inicio, @Fin) > 366 THROW 51823, N'Intervalo de ausencia invalido.', 1;
    IF ISNULL((SELECT Puede FROM prod.tvf_PuedeCapturarDe(@Actor, @PersonaId, CONVERT(date, @Inicio))), 0) = 0
        THROW 51822, N'Solo el administrador o el supervisor del equipo en esas fechas captura su disponibilidad.', 1;
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    BEGIN TRAN;
    INSERT prod.Ausencia (PersonaId, Tipo, Inicio, Fin, Nota, CreadoPor) VALUES (@PersonaId, @Tipo, @Inicio, @Fin, NULLIF(LTRIM(RTRIM(@Nota)), N''), @a);
    SET @AusenciaId = SCOPE_IDENTITY();
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor)
    VALUES ('AUSENCIA', CONVERT(nvarchar(20), @AusenciaId), 'ALTA',
            CONVERT(nvarchar(20), @PersonaId) + N' ' + @Tipo + N' ' + CONVERT(nvarchar(16), @Inicio, 120) + N'..' + CONVERT(nvarchar(16), @Fin, 120), NULL, @a);
    COMMIT;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE prod.usp_Ausencia_Anular
    @Actor      nvarchar(256),
    @AusenciaId int,
    @Motivo     nvarchar(500)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF LEN(LTRIM(RTRIM(ISNULL(@Motivo, N'')))) = 0 THROW 51811, N'Falta el motivo.', 1;
    DECLARE @pid int, @ini date;
    SELECT @pid = PersonaId, @ini = CONVERT(date, Inicio) FROM prod.Ausencia WHERE AusenciaId = @AusenciaId AND Anulada = 0;
    IF @pid IS NULL THROW 51824, N'No existe o ya esta anulada.', 1;
    IF ISNULL((SELECT Puede FROM prod.tvf_PuedeCapturarDe(@Actor, @pid, @ini)), 0) = 0
        THROW 51822, N'Solo el administrador o el supervisor del equipo en esas fechas captura su disponibilidad.', 1;
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    BEGIN TRAN;
    UPDATE prod.Ausencia SET Anulada = 1, AnuladaPor = @a, AnuladaUtc = SYSUTCDATETIME(), MotivoAnulacion = @Motivo
    WHERE AusenciaId = @AusenciaId AND Anulada = 0;
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor) VALUES ('AUSENCIA', CONVERT(nvarchar(20), @AusenciaId), 'ANULAR', NULL, @Motivo, @a);
    COMMIT;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Turnos y ausencias visibles para quien pide (mismas reglas que los KPIs).
CREATE PROCEDURE prod.usp_Disponibilidad_Listar
    @Actor     nvarchar(256),
    @Desde     date,
    @Hasta     date,
    @PersonaId int = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor)) THROW 51800, N'Sin rol en el modulo Productividad.', 1;
    IF @Desde IS NULL OR @Hasta IS NULL OR @Hasta < @Desde OR DATEDIFF(DAY, @Desde, @Hasta) > 92 THROW 51820, N'Rango de fechas invalido (maximo 93 dias).', 1;
    SELECT t.PersonaId, p.Nombre, t.Fecha, t.InicioTurno, t.FinTurno, t.Minutos
    FROM prod.Turno AS t
    JOIN prod.Persona AS p ON p.PersonaId = t.PersonaId
    JOIN prod.tvf_Visible(@Actor, @Desde, @Hasta) AS v ON v.PersonaId = t.PersonaId AND t.Fecha >= v.Desde AND t.Fecha < v.Hasta
    WHERE t.Fecha BETWEEN @Desde AND @Hasta AND (@PersonaId IS NULL OR t.PersonaId = @PersonaId)
    ORDER BY p.Nombre, t.Fecha;
    SELECT u.AusenciaId, u.PersonaId, p.Nombre, u.Tipo, u.Inicio, u.Fin, u.Nota, u.Anulada, u.MotivoAnulacion
    FROM prod.Ausencia AS u
    JOIN prod.Persona AS p ON p.PersonaId = u.PersonaId
    JOIN prod.tvf_Visible(@Actor, @Desde, @Hasta) AS v ON v.PersonaId = u.PersonaId
         AND CONVERT(date, u.Inicio) < v.Hasta AND CONVERT(date, u.Fin) >= v.Desde
    WHERE u.Inicio < DATEADD(DAY, 1, CONVERT(datetime2(0), @Hasta)) AND u.Fin > CONVERT(datetime2(0), @Desde)
      AND (@PersonaId IS NULL OR u.PersonaId = @PersonaId)
    ORDER BY p.Nombre, u.Inicio;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 13. Registro de actividades ----------
   Cada quien registra lo SUYO (la identidad es la de IIS, nunca un valor
   del navegador), con el rol de negocio vigente en esa fecha; el codigo
   debe estar permitido para ese rol.
   La referencia a un incidente es (fuente, id) sin llave foranea: crit no
   tiene llaves y el modulo de Incidentes no se toca. Aqui se comprueba que
   exista, que no este anulado (crit) o cancelado (inc) y que no sea
   restringido (inc): un incidente de seguridad no se puede ni confirmar
   desde Productividad.
   @Traslape devuelve cuantas actividades vigentes del mismo dia se cruzan:
   se guarda igual (el calculo une los intervalos) y la pagina avisa. */
CREATE PROCEDURE prod.usp_Actividad_Crear
    @Actor            nvarchar(256),
    @Token            uniqueidentifier,
    @Fecha            date,
    @Inicio           time(0) = NULL,
    @Fin              time(0) = NULL,
    @Codigo           varchar(6),
    @Cantidad         decimal(9, 2) = 1,
    @EvidenciaFolio   nvarchar(400) = NULL,
    @EvidenciaDetalle nvarchar(200) = NULL,
    @IncidenteFuente  varchar(4) = NULL,
    @IncidenteId      int = NULL,
    @AgentePersonaId  int = NULL,
    @Resultado        nvarchar(60) = NULL,
    @Comentario       nvarchar(280) = NULL,
    @ActividadId      int = NULL OUTPUT,
    @Traslape         int = NULL OUTPUT,
    @Nuevo            bit = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @pid int = (SELECT PersonaId FROM prod.tvf_Acceso(@Actor));
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor)) THROW 51800, N'Sin rol en el modulo Productividad.', 1;
    IF @pid IS NULL THROW 51830, N'Su cuenta no esta en el padron de Productividad: pida su alta al administrador.', 1;
    IF @Token IS NULL THROW 51831, N'Falta el token de la captura.', 1;

    -- Reintento del navegador: mismo usuario y token = la misma actividad.
    -- @ActividadId es OUTPUT: un valor que traiga el llamador pareceria un reintento.
    SET @ActividadId = NULL;
    SELECT @ActividadId = ActividadId FROM prod.Actividad WHERE CreadoPor = @a AND Token = @Token;
    IF @ActividadId IS NOT NULL
    BEGIN
        SET @Nuevo = 0; SET @Traslape = 0;
        RETURN;
    END;

    DECLARE @hoyLocal datetime2(0) = DATEADD(HOUR, -6, SYSUTCDATETIME());
    IF @Fecha IS NULL OR @Fecha > CONVERT(date, @hoyLocal) THROW 51832, N'La fecha no puede ser futura.', 1;
    IF @Fecha < DATEADD(DAY, -62, CONVERT(date, @hoyLocal)) THROW 51832, N'La fecha es de hace mas de dos meses.', 1;

    DECLARE @conDur bit, @evid varchar(20), @roles varchar(30), @activa bit;
    SELECT @conDur = ConDuracion, @evid = EvidenciaTipo, @roles = Roles, @activa = Activa FROM prod.CatActividad WHERE Codigo = @Codigo;
    IF @conDur IS NULL OR @activa = 0 THROW 51833, N'Actividad desconocida o inactiva.', 1;

    DECLARE @rol varchar(3) = (SELECT TOP (1) r.Rol FROM prod.PersonaRol AS r
                               WHERE r.PersonaId = @pid AND r.VigenteDesde <= @Fecha AND (r.VigenteHasta IS NULL OR r.VigenteHasta > @Fecha));
    IF @rol IS NULL THROW 51834, N'No tiene rol de negocio en esa fecha: pida al administrador que lo registre.', 1;
    IF CHARINDEX(',' + @rol + ',', ',' + @roles + ',') = 0 THROW 51835, N'Esa actividad no es de su rol.', 1;

    IF @conDur = 1 AND (@Inicio IS NULL OR @Fin IS NULL) THROW 51836, N'Esta actividad lleva hora de inicio y de fin.', 1;
    IF @Inicio IS NOT NULL AND (@Fin IS NULL OR @Fin <= @Inicio) THROW 51836, N'El fin debe ser posterior al inicio (mismo dia).', 1;
    IF @Inicio IS NOT NULL AND (DATEPART(MINUTE, @Inicio) % 15 <> 0 OR DATEPART(MINUTE, @Fin) % 15 <> 0
                                OR DATEPART(SECOND, @Inicio) <> 0 OR DATEPART(SECOND, @Fin) <> 0)
        THROW 51837, N'Las horas van en bloques de 15 minutos.', 1;
    IF @Cantidad IS NULL OR @Cantidad <= 0 THROW 51838, N'La cantidad debe ser mayor que cero.', 1;
    IF DATEADD(MINUTE, DATEDIFF(MINUTE, 0, ISNULL(@Inicio, '00:00')), CONVERT(datetime2(0), @Fecha)) > DATEADD(MINUTE, 10, @hoyLocal)
        THROW 51832, N'La actividad no puede empezar en el futuro.', 1;

    IF (@IncidenteFuente IS NULL AND @IncidenteId IS NOT NULL) OR (@IncidenteFuente IS NOT NULL AND @IncidenteId IS NULL) THROW 51839, N'El incidente lleva fuente y numero.', 1;
    IF @IncidenteFuente = 'CRIT'
       AND NOT EXISTS (SELECT 1 FROM crit.Incidente WHERE IncidenteId = @IncidenteId AND Anulado = 0)
        THROW 51840, N'No existe ese incidente en el historico de criticos (o esta anulado).', 1;
    IF @IncidenteFuente = 'INC'
       AND NOT EXISTS (SELECT 1 FROM inc.Incidente WHERE IdIncidente = @IncidenteId AND Restringido = 0 AND Estado <> 'CANCELADO')
        THROW 51840, N'No existe ese incidente capturado (o esta cancelado o es restringido).', 1;
    IF @evid = 'INCIDENTE' AND @IncidenteId IS NULL AND LEN(LTRIM(RTRIM(ISNULL(@EvidenciaFolio, N'')))) > 0
        THROW 51841, N'Para esta actividad la evidencia es el incidente: eligalo por fuente y numero.', 1;

    IF @evid = 'AGENTE'
    BEGIN
        IF @AgentePersonaId IS NULL THROW 51842, N'El coaching lleva el agente.', 1;
        IF NOT EXISTS (SELECT 1 FROM prod.PersonaEquipo AS e WHERE e.PersonaId = @AgentePersonaId AND e.SupervisorId = @pid
                         AND e.VigenteDesde <= @Fecha AND (e.VigenteHasta IS NULL OR e.VigenteHasta > @Fecha))
           AND NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor) WHERE Rol = 'ADMIN')
            THROW 51843, N'El agente no estaba en su equipo en esa fecha.', 1;
    END
    ELSE IF @AgentePersonaId IS NOT NULL THROW 51842, N'Solo el coaching lleva agente.', 1;

    IF EXISTS (SELECT 1 FROM prod.CatResultado WHERE Codigo = @Codigo AND Activo = 1)
       AND @Resultado IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM prod.CatResultado WHERE Codigo = @Codigo AND Activo = 1 AND Resultado = LTRIM(RTRIM(@Resultado)))
        THROW 51844, N'Resultado fuera de la lista de esta actividad.', 1;

    DECLARE @tardia bit = CASE WHEN DATEADD(HOUR, 24, DATEADD(MINUTE, DATEDIFF(MINUTE, 0, ISNULL(@Fin, '23:59')), CONVERT(datetime2(0), @Fecha))) < @hoyLocal
                               THEN 1 ELSE 0 END;
    BEGIN TRAN;
    INSERT prod.Actividad (PersonaId, Rol, Fecha, Inicio, Fin, Codigo, Cantidad, EvidenciaFolio, EvidenciaDetalle,
                           IncidenteFuente, IncidenteId, AgentePersonaId, Resultado, Comentario, Tardia, Token, CreadoPor)
    VALUES (@pid, @rol, @Fecha, @Inicio, @Fin, @Codigo, @Cantidad,
            NULLIF(LTRIM(RTRIM(@EvidenciaFolio)), N''), NULLIF(LTRIM(RTRIM(@EvidenciaDetalle)), N''),
            @IncidenteFuente, @IncidenteId, @AgentePersonaId, NULLIF(LTRIM(RTRIM(@Resultado)), N''),
            NULLIF(LTRIM(RTRIM(@Comentario)), N''), @tardia, @Token, @a);
    SET @ActividadId = SCOPE_IDENTITY();
    COMMIT;
    SET @Nuevo = 1;
    SET @Traslape = (SELECT COUNT(*) FROM prod.Actividad AS x
                     WHERE x.PersonaId = @pid AND x.Fecha = @Fecha AND x.Anulada = 0 AND x.ActividadId <> @ActividadId
                       AND @Inicio IS NOT NULL AND x.Inicio < @Fin AND x.Fin > @Inicio);
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Anula una actividad: su autor o el ADMIN. Nunca se borra (trigger).
CREATE PROCEDURE prod.usp_Actividad_Anular
    @Actor       nvarchar(256),
    @ActividadId int,
    @Motivo      nvarchar(500)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF LEN(LTRIM(RTRIM(ISNULL(@Motivo, N'')))) = 0 THROW 51811, N'Falta el motivo.', 1;
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @rol varchar(12), @pid int;
    SELECT @rol = Rol, @pid = PersonaId FROM prod.tvf_Acceso(@Actor);
    IF @rol IS NULL THROW 51800, N'Sin rol en el modulo Productividad.', 1;
    BEGIN TRAN;
    DECLARE @autor int, @anulada bit;
    SELECT @autor = PersonaId, @anulada = Anulada FROM prod.Actividad WITH (UPDLOCK) WHERE ActividadId = @ActividadId;
    IF @autor IS NULL THROW 51845, N'No existe esa actividad.', 1;
    IF @rol <> 'ADMIN' AND ISNULL(@pid, -1) <> @autor THROW 51846, N'Solo su autor o el administrador la anulan.', 1;
    IF @anulada = 1 THROW 51847, N'Ya esta anulada.', 1;
    UPDATE prod.Actividad SET Anulada = 1, AnuladaPor = @a, AnuladaUtc = SYSUTCDATETIME(), MotivoAnulacion = LTRIM(RTRIM(@Motivo))
    WHERE ActividadId = @ActividadId;
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor) VALUES ('ACTIVIDAD', CONVERT(nvarchar(20), @ActividadId), 'ANULAR', NULL, @Motivo, @a);
    COMMIT;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 14. Auditoria mensual ----------
   10 registros (parametro) al azar por persona y mes, reproducible: el
   orden es un hash del id y del mes, no NEWID(). Volver a generar no
   repite ni cambia los ya elegidos. Solo ADMIN genera; revisan ADMIN o el
   supervisor del autor, nunca el propio autor. */
CREATE PROCEDURE prod.usp_Auditoria_Generar
    @Actor nvarchar(256),
    @Mes   date
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor) WHERE Rol = 'ADMIN') THROW 51810, N'Solo el administrador de Productividad genera la muestra.', 1;
    DECLARE @m date = DATEFROMPARTS(YEAR(@Mes), MONTH(@Mes), 1);
    DECLARE @n int = ISNULL((SELECT TRY_CONVERT(int, Valor) FROM prod.tvf_Parametro('ACT.AUDITORIA.MUESTRA', @m)), 10);
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    BEGIN TRAN;
    INSERT prod.ActividadAuditoria (ActividadId, Mes, SeleccionadaPor)
    SELECT x.ActividadId, @m, @a
    FROM (
        SELECT a.ActividadId, a.PersonaId,
               Ya = (SELECT COUNT(*) FROM prod.ActividadAuditoria AS q JOIN prod.Actividad AS qa ON qa.ActividadId = q.ActividadId
                     WHERE q.Mes = @m AND qa.PersonaId = a.PersonaId),
               Orden = ROW_NUMBER() OVER (PARTITION BY a.PersonaId
                                          ORDER BY HASHBYTES('SHA2_256', CONVERT(nvarchar(20), a.ActividadId) + N'|' + CONVERT(nvarchar(10), @m, 23)))
        FROM prod.Actividad AS a WITH (HOLDLOCK)
        WHERE a.Fecha >= @m AND a.Fecha < DATEADD(MONTH, 1, @m) AND a.Anulada = 0
          AND NOT EXISTS (SELECT 1 FROM prod.ActividadAuditoria AS q WHERE q.ActividadId = a.ActividadId)
    ) AS x
    WHERE x.Orden <= @n - x.Ya;
    DECLARE @filas int = @@ROWCOUNT;
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor)
    VALUES ('AUDITORIA', CONVERT(nvarchar(10), @m, 23), 'GENERAR', CONVERT(nvarchar(10), @filas) + N' registros', NULL, @a);
    COMMIT;
    SELECT Seleccionadas = @filas;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE prod.usp_Auditoria_Registrar
    @Actor       nvarchar(256),
    @AuditoriaId int,
    @Resultado   varchar(14),
    @Nota        nvarchar(280) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @rol varchar(12), @pid int, @autor int, @fecha date;
    SELECT @rol = Rol, @pid = PersonaId FROM prod.tvf_Acceso(@Actor);
    SELECT @autor = a.PersonaId, @fecha = a.Fecha FROM prod.ActividadAuditoria AS q JOIN prod.Actividad AS a ON a.ActividadId = q.ActividadId
    WHERE q.AuditoriaId = @AuditoriaId;
    IF @autor IS NULL THROW 51848, N'No existe esa auditoria.', 1;
    IF @Resultado NOT IN ('CONFIRMADA', 'NO_CONFIRMADA') THROW 51849, N'Resultado invalido.', 1;
    IF ISNULL(@pid, -1) = @autor THROW 51850, N'Nadie audita sus propios registros.', 1;
    IF NOT (@rol = 'ADMIN'
            OR (@rol = 'SUPERVISOR' AND EXISTS (SELECT 1 FROM prod.PersonaEquipo AS e WHERE e.PersonaId = @autor AND e.SupervisorId = @pid
                                                  AND e.VigenteDesde <= @fecha AND (e.VigenteHasta IS NULL OR e.VigenteHasta > @fecha))))
        THROW 51851, N'Solo el administrador o el supervisor del autor auditan.', 1;
    BEGIN TRAN;
    UPDATE prod.ActividadAuditoria SET Resultado = @Resultado, Nota = NULLIF(LTRIM(RTRIM(@Nota)), N''), RevisadaPor = @a, RevisadaUtc = SYSUTCDATETIME()
    WHERE AuditoriaId = @AuditoriaId;
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor) VALUES ('AUDITORIA', CONVERT(nvarchar(20), @AuditoriaId), 'REVISAR', @Resultado, @Nota, @a);
    COMMIT;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 15. Permisos ---------- */
IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
BEGIN
    GRANT EXECUTE ON SCHEMA::prod TO [PROACTIVANETAD];
    DENY SELECT, INSERT, UPDATE, DELETE ON SCHEMA::prod TO [PROACTIVANETAD];
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @ok int =
      CASE WHEN (SELECT COUNT(*) FROM adm.RolModulo AS r JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo WHERE m.Codigo = 'PRODUCTIVIDAD') = 6 THEN 1 ELSE 0 END
    + CASE WHEN (SELECT COUNT(*) FROM prod.CatActividad) = 20 THEN 1 ELSE 0 END
    + CASE WHEN (SELECT COUNT(*) FROM prod.CatKpi) = 34 THEN 1 ELSE 0 END
    + CASE WHEN EXISTS (SELECT 1 FROM prod.EstandarMinutos WHERE CategoriaClave IS NULL AND Minutos = 10 AND VigenteHasta IS NULL) THEN 1 ELSE 0 END
    + CASE WHEN DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NULL
             OR EXISTS (SELECT 1 FROM sys.database_permissions WHERE class = 3 AND major_id = SCHEMA_ID(N'prod')
                          AND grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') AND permission_name = 'SELECT' AND state = 'D')
           THEN 1 ELSE 0 END;
IF @ok = 5
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'67', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 67: no quedo como se esperaba (%d de 5); ROLLBACK de todo.', 16, 1, @ok);
END;
GO
SET NOEXEC OFF;
GO
