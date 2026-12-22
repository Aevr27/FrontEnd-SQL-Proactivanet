/* =========================================================================
   sql/75_incidentes_causa.sql - Gestion de incidentes: "Causa raiz y
   atribucion" de cada incidente (pedida para el reporte de afectaciones al
   eHUB del CIO). Dos tablas nuevas y dos procedimientos nuevos; no altera
   nada que ya exista.
                         ROLLBACK: 75_incidentes_causa_rollback.sql

   ESTADO: PROPUESTA. NO APLICADA EN QA. Solo LocalDB o el SQL Server de
   Docker: tools/tests/IncidentesCausaSqlSmoke.cs.

   REGLAS (decididas por el usuario 2026-12-15 y 16)
     - Va en Gestion de incidentes, el mismo modulo de los IMs, para los
       capturados (inc.Incidente, SITIO) y para el Excel (crit.Incidente,
       EXCEL). Una fila por registro: (Origen, IdRegistro).
     - Capturan SOLO los Incident managers (COORDINADOR y ADMIN); quien ve
       el incidente ve la seccion. Los registros de supervisor no la llevan
       (51670): son actividades, no incidentes.
     - Casi nunca hay causa raiz documentada: todo es opcional. Lo que no se
       capture sale "sin documentar" en el reporte.
     - La atribucion empieza como indicio; "Confirmada" guarda quien y
       cuando. Cambiar la atribucion sin volver a confirmarla la regresa a
       indicio. Confirmar exige proveedor, Soriana, tercero o mixto.
     - Transacciones sin fuente no se aceptan (monitoreo del eHUB, proveedor
       o estimado), ni fuente sin transacciones; vaciar las transacciones
       vacia la fuente.
     - El RCA va como liga (https) a SharePoint, no como adjunto.
     - Nada se borra: cada cambio queda en inc.IncidenteCausaCambio (campo,
       antes, despues, quien, cuando), que solo crece. En lo capturado,
       ademas, una linea en la linea de tiempo con los campos que cambiaron
       (sin los valores).

   QUE CAMBIA (una transaccion)
     inc.IncidenteCausa        la seccion, una fila por registro.
     inc.IncidenteCausaCambio  rastro de cambios; solo crece.
     inc.usp_Causa_Detalle     lectura (cualquier rol que vea el registro).
     inc.usp_Causa_Guardar     escritura (COORDINADOR, ADMIN), con control
                               de concurrencia por rowversion.
     DENY de la cuenta del sitio sobre las dos tablas.

   CAMPOS de inc.usp_Causa_Guardar (inc.CampoValorTipo; vacio = NULL)
     COMPONENTE  TARJETAS | SERVICIOS | REMESAS | LEALTAD | VALES | NUCLEO | NO_EHUB
     ATRIBUCION  PROVEEDOR | SORIANA | TERCERO | MIXTO | PENDIENTE
     CONFIRMADA  0 | 1           PROVEEDOR  texto (100)    CAUSA_RAIZ  texto (1000)
     MINUTOS     0 a 525600      TRANSACCIONES  0 a 2,000,000,000
     FUENTE_TRANSACCIONES  MONITOREO | PROVEEDOR | ESTIMADO
     SLA         CUMPLIO | NO_CUMPLIO | SIN_SLA | PENDIENTE   SLA_NOTA texto (300)
     RCA         PENDIENTE | SOLICITADO | ENTREGADO | NO_APLICA
     RCA_FECHA   aaaa-mm-dd      RCA_LIGA  https://... (400, sin espacios)

   ERRORES (THROW) que usa; solo 51670 es nuevo
     51601 sin rol / no es Incident manager      51607 version vieja
     51608 sin cambios                           51609 texto mas largo
     51620 el registro no existe (o no se ve)    51661 campo desconocido
     51662 valor invalido                        51670 registro de supervisor

   REQUISITOS: sql/63 (inc.Incidente.TipoRegistro) y sql/69 (inc.CampoValorTipo
     e inc.tvf_Acceso con los Incident managers, por huella); crit.Incidente
     con IncidenteId y Anulado. Sin ellas se niega.
   ORDEN DE DESPLIEGUE: esta migracion y despues el sitio
     (App_Code/IncidentesCausa.cs, handlers/incidentes_causa.ashx,
     incidentes/incidentes.js e incidentes.css). El sitio de antes la ignora.
     El sitio nuevo sin 75 no muestra la seccion (501).
   Rollback: 75R solo mientras inc.IncidenteCausa este vacia (se niega y no
     toca nada).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'75';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'75'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 75 SIN APROBAR: declara aprobar_migracion = 75 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
-- Huella = SHA2_256 del texto desde "FUNCTION nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @acceso int = CASE WHEN ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.tvf_Acceso'))),
                       NULLIF(CHARINDEX(N'FUNCTION inc.tvf_Acceso', CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.tvf_Acceso')))), 0), 2147483647),
                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0x7BDFFB7726C2E354A57AA78B964ACD9240CF5AB0E6AD67F55DE023F09F8AD357 THEN 1 ELSE 0 END;
DECLARE @requisitos int = CASE WHEN TYPE_ID(N'inc.CampoValorTipo') IS NOT NULL THEN 1 ELSE 0 END
                        + CASE WHEN COL_LENGTH(N'inc.Incidente', N'TipoRegistro') IS NOT NULL THEN 1 ELSE 0 END
                        + CASE WHEN COL_LENGTH(N'crit.Incidente', N'IncidenteId') IS NOT NULL THEN 1 ELSE 0 END
                        + CASE WHEN COL_LENGTH(N'crit.Incidente', N'Anulado') IS NOT NULL THEN 1 ELSE 0 END;
DECLARE @nuevos int = CASE WHEN OBJECT_ID(N'inc.IncidenteCausa') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN OBJECT_ID(N'inc.IncidenteCausaCambio') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN OBJECT_ID(N'inc.usp_Causa_Detalle') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN OBJECT_ID(N'inc.usp_Causa_Guardar') IS NULL THEN 0 ELSE 1 END;
IF @acceso = 0 OR @requisitos <> 4 OR @nuevos > 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @nuevos > 0
        RAISERROR (N'Migracion 75: ya hay %d de los 4 objetos de esta migracion. No se toca nada.', 16, 1, @nuevos);
    ELSE IF @requisitos <> 4
        RAISERROR (N'Migracion 75: faltan sql/63 o sql/69 (o crit.Incidente no tiene IncidenteId y Anulado). No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 75: inc.tvf_Acceso no esta como la deja sql/69. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 75: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. Tablas ----------
   Sin FK: IdRegistro apunta a inc.Incidente o a crit.Incidente segun el
   Origen; los procedimientos comprueban que exista. */
CREATE TABLE inc.IncidenteCausa
(
    IdCausa             int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_IncidenteCausa PRIMARY KEY CLUSTERED,
    Origen              varchar(10)    NOT NULL CONSTRAINT CK_IncidenteCausa_Origen CHECK (Origen IN ('SITIO', 'EXCEL')),
    IdRegistro          int            NOT NULL,
    Componente          varchar(12)    NULL CONSTRAINT CK_IncidenteCausa_Componente
                            CHECK (Componente IN ('TARJETAS', 'SERVICIOS', 'REMESAS', 'LEALTAD', 'VALES', 'NUCLEO', 'NO_EHUB')),
    Atribucion          varchar(10)    NULL CONSTRAINT CK_IncidenteCausa_Atribucion
                            CHECK (Atribucion IN ('PROVEEDOR', 'SORIANA', 'TERCERO', 'MIXTO', 'PENDIENTE')),
    Confirmada          bit            NOT NULL CONSTRAINT DF_IncidenteCausa_Confirmada DEFAULT (0),
    ConfirmadaPor       nvarchar(256)  NULL,
    ConfirmadaUtc       datetime2(0)   NULL,
    Proveedor           nvarchar(100)  NULL,
    CausaRaiz           nvarchar(1000) NULL,
    MinutosMonitoreo    int            NULL CONSTRAINT CK_IncidenteCausa_Minutos CHECK (MinutosMonitoreo BETWEEN 0 AND 525600),
    Transacciones       int            NULL CONSTRAINT CK_IncidenteCausa_Transacciones CHECK (Transacciones >= 0),
    FuenteTransacciones varchar(10)    NULL CONSTRAINT CK_IncidenteCausa_Fuente
                            CHECK (FuenteTransacciones IN ('MONITOREO', 'PROVEEDOR', 'ESTIMADO')),
    Sla                 varchar(10)    NULL CONSTRAINT CK_IncidenteCausa_Sla CHECK (Sla IN ('CUMPLIO', 'NO_CUMPLIO', 'SIN_SLA', 'PENDIENTE')),
    SlaNota             nvarchar(300)  NULL,
    Rca                 varchar(10)    NULL CONSTRAINT CK_IncidenteCausa_Rca CHECK (Rca IN ('PENDIENTE', 'SOLICITADO', 'ENTREGADO', 'NO_APLICA')),
    RcaFecha            date           NULL,
    RcaLiga             nvarchar(400)  NULL CONSTRAINT CK_IncidenteCausa_RcaLiga CHECK (RcaLiga LIKE N'https://_%'),
    CreadoPor           nvarchar(256)  NOT NULL CONSTRAINT CK_IncidenteCausa_CreadoPor CHECK (LEN(LTRIM(RTRIM(CreadoPor))) > 0),
    CreadoUtc           datetime2(0)   NOT NULL CONSTRAINT DF_IncidenteCausa_Creado DEFAULT (SYSUTCDATETIME()),
    ModificadoPor       nvarchar(256)  NULL,
    ModificadoUtc       datetime2(0)   NULL,
    Version             rowversion     NOT NULL,
    CONSTRAINT UQ_IncidenteCausa_Registro UNIQUE (Origen, IdRegistro),
    CONSTRAINT CK_IncidenteCausa_Confirmacion CHECK (Confirmada = 0 OR (Atribucion IN ('PROVEEDOR', 'SORIANA', 'TERCERO', 'MIXTO')
                                                                        AND ConfirmadaPor IS NOT NULL AND ConfirmadaUtc IS NOT NULL)),
    CONSTRAINT CK_IncidenteCausa_FuenteTransacciones CHECK ((Transacciones IS NULL AND FuenteTransacciones IS NULL)
                                                            OR (Transacciones IS NOT NULL AND FuenteTransacciones IS NOT NULL))
);

CREATE TABLE inc.IncidenteCausaCambio
(
    IdCambio   bigint IDENTITY(1, 1) NOT NULL CONSTRAINT PK_IncidenteCausaCambio PRIMARY KEY CLUSTERED,
    Origen     varchar(10)    NOT NULL CONSTRAINT CK_IncidenteCausaCambio_Origen CHECK (Origen IN ('SITIO', 'EXCEL')),
    IdRegistro int            NOT NULL,
    Campo      varchar(30)    NOT NULL,
    Antes      nvarchar(1000) NULL,
    Despues    nvarchar(1000) NULL,
    Actor      nvarchar(256)  NOT NULL CONSTRAINT CK_IncidenteCausaCambio_Actor CHECK (LEN(LTRIM(RTRIM(Actor))) > 0),
    FechaUtc   datetime2(0)   NOT NULL CONSTRAINT DF_IncidenteCausaCambio_Fecha DEFAULT (SYSUTCDATETIME())
);
CREATE INDEX IX_IncidenteCausaCambio_Registro ON inc.IncidenteCausaCambio (Origen, IdRegistro, IdCambio);

IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
BEGIN
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.IncidenteCausa TO [PROACTIVANETAD];
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.IncidenteCausaCambio TO [PROACTIVANETAD];
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 75: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. Lectura ----------
   Siempre una fila (todo NULL si aun no se captura) para que la pagina sepa
   si puede editar. Visibilidad: la de usp_Incidente_Detalle (sql/70) en lo
   capturado; en el Excel, que no este anulado (usp_Historico_Detalle). */
CREATE PROCEDURE inc.usp_Causa_Detalle
    @Actor  nvarchar(4000),
    @Origen varchar(10),
    @Id     int
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @rol varchar(12), @ve bit;
    SELECT @rol = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rol IS NULL THROW 51601, N'Sin rol en el modulo de incidentes.', 1;
    IF @Origen IS NULL OR @Origen NOT IN ('SITIO', 'EXCEL') THROW 51662, N'Falta el origen del registro.', 1;

    DECLARE @visible bit = 0, @supervisor bit = 0;
    IF @Origen = 'SITIO'
    BEGIN
        DECLARE @part bit = CASE WHEN EXISTS (SELECT 1 FROM inc.IncidenteParticipante
                                              WHERE IdIncidente = @Id AND Usuario = @a AND RetiradoUtc IS NULL)
                                 THEN 1 ELSE 0 END;
        SELECT @visible = CASE WHEN i.Restringido = 0 OR @ve = 1 OR (@rol <> 'SUPERVISOR' AND (i.CreadoPor = @a OR @part = 1)) THEN 1 ELSE 0 END,
               @supervisor = CASE WHEN i.TipoRegistro = 'SUPERVISOR' THEN 1 ELSE 0 END
        FROM inc.Incidente AS i WHERE i.IdIncidente = @Id;
    END
    ELSE
        SELECT @visible = 1 FROM crit.Incidente WHERE IncidenteId = @Id AND Anulado = 0;
    IF @visible = 0
        THROW 51620, N'El registro no existe.', 1;

    -- RcaFecha como texto: es un dia, no un instante (el sitio pone "Z" a toda fecha).
    SELECT Origen = @Origen, IdRegistro = @Id,
           PuedeEditar = CONVERT(bit, CASE WHEN @rol IN ('COORDINADOR', 'ADMIN') AND @supervisor = 0 THEN 1 ELSE 0 END),
           Aplica = CONVERT(bit, CASE WHEN @supervisor = 0 THEN 1 ELSE 0 END),
           c.Componente, c.Atribucion, Confirmada = ISNULL(c.Confirmada, CONVERT(bit, 0)), c.ConfirmadaPor, c.ConfirmadaUtc,
           c.Proveedor, c.CausaRaiz, c.MinutosMonitoreo, c.Transacciones, c.FuenteTransacciones, c.Sla, c.SlaNota,
           c.Rca, RcaFecha = CONVERT(char(10), c.RcaFecha, 23), c.RcaLiga,
           c.CreadoPor, c.CreadoUtc, c.ModificadoPor, c.ModificadoUtc, Version = CONVERT(binary(8), c.Version)
    FROM (VALUES (1)) AS u (x)
    LEFT JOIN inc.IncidenteCausa AS c ON c.Origen = @Origen AND c.IdRegistro = @Id;

    SELECT TOP (200) IdCambio, Campo, Antes, Despues, Actor, FechaUtc
    FROM inc.IncidenteCausaCambio
    WHERE Origen = @Origen AND IdRegistro = @Id
    ORDER BY IdCambio DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 75: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. Escritura ----------
   @Version NULL = aun no hay fila; si otra persona la crea primero, 51607.
   Solo los campos que llegan cambian; el rastro guarda los que de verdad
   cambiaron (incluida la confirmacion que se pierde al cambiar la
   atribucion y la fuente que se vacia sin transacciones). */
CREATE PROCEDURE inc.usp_Causa_Guardar
    @Actor        nvarchar(4000),
    @Origen       varchar(10),
    @Id           int,
    @Version      binary(8) = NULL,
    @Cambios      inc.CampoValorTipo READONLY,
    @VersionNueva binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @VersionNueva = NULL;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@a) WHERE Rol IN ('COORDINADOR', 'ADMIN'))
        THROW 51601, N'Solo un Incident manager captura la causa raíz y la atribución.', 1;
    IF @Origen IS NULL OR @Origen NOT IN ('SITIO', 'EXCEL')
        THROW 51662, N'Falta el origen del registro.', 1;

    DECLARE @c TABLE (Campo varchar(40) NOT NULL PRIMARY KEY, Valor nvarchar(max) NULL);
    INSERT @c (Campo, Valor) SELECT UPPER(LTRIM(RTRIM(Campo))), NULLIF(LTRIM(RTRIM(Valor)), N'') FROM @Cambios;
    IF NOT EXISTS (SELECT 1 FROM @c) THROW 51608, N'No hay cambios que guardar.', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE Campo NOT IN ('COMPONENTE', 'ATRIBUCION', 'CONFIRMADA', 'PROVEEDOR', 'CAUSA_RAIZ', 'MINUTOS',
                                                    'TRANSACCIONES', 'FUENTE_TRANSACCIONES', 'SLA', 'SLA_NOTA', 'RCA', 'RCA_FECHA', 'RCA_LIGA'))
        THROW 51661, N'Se recibió un campo que no se puede editar.', 1;
    UPDATE @c SET Valor = UPPER(Valor) WHERE Campo IN ('COMPONENTE', 'ATRIBUCION', 'FUENTE_TRANSACCIONES', 'SLA', 'RCA');
    IF EXISTS (SELECT 1 FROM @c WHERE Valor IS NOT NULL AND (
                   (Campo = 'COMPONENTE' AND Valor NOT IN (N'TARJETAS', N'SERVICIOS', N'REMESAS', N'LEALTAD', N'VALES', N'NUCLEO', N'NO_EHUB'))
                OR (Campo = 'ATRIBUCION' AND Valor NOT IN (N'PROVEEDOR', N'SORIANA', N'TERCERO', N'MIXTO', N'PENDIENTE'))
                OR (Campo = 'FUENTE_TRANSACCIONES' AND Valor NOT IN (N'MONITOREO', N'PROVEEDOR', N'ESTIMADO'))
                OR (Campo = 'SLA' AND Valor NOT IN (N'CUMPLIO', N'NO_CUMPLIO', N'SIN_SLA', N'PENDIENTE'))
                OR (Campo = 'RCA' AND Valor NOT IN (N'PENDIENTE', N'SOLICITADO', N'ENTREGADO', N'NO_APLICA'))))
        THROW 51662, N'Un valor no está en su lista (componente, atribución, fuente, SLA o RCA).', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE Campo = 'CONFIRMADA' AND ISNULL(Valor, N'') NOT IN (N'0', N'1'))
        THROW 51662, N'Valor inválido para confirmada (0 o 1).', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE Campo = 'MINUTOS' AND Valor IS NOT NULL AND ISNULL(TRY_CONVERT(int, Valor), -1) NOT BETWEEN 0 AND 525600)
        THROW 51662, N'Los minutos deben ser un número entero de 0 a 525600.', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE Campo = 'TRANSACCIONES' AND Valor IS NOT NULL AND ISNULL(TRY_CONVERT(int, Valor), -1) NOT BETWEEN 0 AND 2000000000)
        THROW 51662, N'Las transacciones deben ser un número entero de 0 en adelante.', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE Campo = 'RCA_FECHA' AND Valor IS NOT NULL
                                  AND (Valor NOT LIKE N'[12][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]'
                                       OR TRY_CONVERT(date, Valor, 23) IS NULL OR TRY_CONVERT(date, Valor, 23) < '2020-01-01'))
        THROW 51662, N'La fecha del RCA no es válida (aaaa-mm-dd).', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE Campo = 'RCA_LIGA' AND Valor IS NOT NULL
                                  AND (Valor NOT LIKE N'https://_%' OR Valor LIKE N'%[ <>"]%'
                                       OR CHARINDEX(NCHAR(9), Valor) > 0 OR CHARINDEX(NCHAR(10), Valor) > 0 OR CHARINDEX(NCHAR(13), Valor) > 0))
        THROW 51662, N'La liga del RCA debe empezar con https:// y no llevar espacios.', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE (Campo = 'PROVEEDOR' AND LEN(Valor) > 100) OR (Campo = 'SLA_NOTA' AND LEN(Valor) > 300)
                                   OR (Campo IN ('CAUSA_RAIZ', 'RCA_LIGA') AND LEN(Valor) > CASE Campo WHEN 'CAUSA_RAIZ' THEN 1000 ELSE 400 END))
        THROW 51609, N'Un texto excede su largo máximo (proveedor 100, nota del SLA 300, liga 400, causa raíz 1000).', 1;

    BEGIN TRY
        BEGIN TRAN;
            IF @Origen = 'SITIO'
            BEGIN
                IF NOT EXISTS (SELECT 1 FROM inc.Incidente WHERE IdIncidente = @Id)
                    THROW 51620, N'El incidente no existe.', 1;
                IF EXISTS (SELECT 1 FROM inc.Incidente WHERE IdIncidente = @Id AND TipoRegistro = 'SUPERVISOR')
                    THROW 51670, N'Los registros de supervisor no llevan causa raíz ni atribución.', 1;
            END
            ELSE IF NOT EXISTS (SELECT 1 FROM crit.Incidente WHERE IncidenteId = @Id AND Anulado = 0)
                THROW 51620, N'El registro no existe.', 1;

            -- UPDLOCK + HOLDLOCK tambien sin fila: bloquea la llave y el segundo
            -- que intente crearla espera y despues ve una version que no trae.
            DECLARE @hay bit = 0, @ver binary(8);
            SELECT @hay = 1, @ver = CONVERT(binary(8), Version)
            FROM inc.IncidenteCausa WITH (UPDLOCK, HOLDLOCK) WHERE Origen = @Origen AND IdRegistro = @Id;
            IF (@hay = 1 AND (@Version IS NULL OR @Version <> @ver)) OR (@hay = 0 AND @Version IS NOT NULL)
                THROW 51607, N'Otro usuario cambió la causa raíz de este registro: recarga el detalle.', 1;

            -- Cada campo en texto: antes, despues (el que llega, normalizado, o
            -- el mismo de antes) y si cambia.
            DECLARE @d TABLE (Campo varchar(30) NOT NULL PRIMARY KEY, Antes nvarchar(1000) NULL, Despues nvarchar(1000) NULL,
                              Llega bit NOT NULL, Cambia bit NULL);
            INSERT @d (Campo, Antes, Despues, Llega)
            SELECT x.Campo, x.Antes,
                   CASE WHEN c.Campo IS NULL THEN x.Antes
                        WHEN x.Campo IN ('MINUTOS', 'TRANSACCIONES') THEN CONVERT(nvarchar(12), TRY_CONVERT(int, c.Valor))
                        WHEN x.Campo = 'RCA_FECHA' THEN CONVERT(nvarchar(10), TRY_CONVERT(date, c.Valor, 23), 23)
                        ELSE c.Valor END,
                   CASE WHEN c.Campo IS NULL THEN 0 ELSE 1 END
            FROM (VALUES (1)) AS u (n)
            LEFT JOIN inc.IncidenteCausa AS k ON k.Origen = @Origen AND k.IdRegistro = @Id
            CROSS APPLY (VALUES ('COMPONENTE', CONVERT(nvarchar(1000), k.Componente)), ('ATRIBUCION', k.Atribucion),
                                ('CONFIRMADA', CONVERT(nvarchar(1), ISNULL(k.Confirmada, 0))), ('PROVEEDOR', k.Proveedor),
                                ('CAUSA_RAIZ', k.CausaRaiz), ('MINUTOS', CONVERT(nvarchar(12), k.MinutosMonitoreo)),
                                ('TRANSACCIONES', CONVERT(nvarchar(12), k.Transacciones)), ('FUENTE_TRANSACCIONES', k.FuenteTransacciones),
                                ('SLA', k.Sla), ('SLA_NOTA', k.SlaNota), ('RCA', k.Rca), ('RCA_FECHA', CONVERT(nvarchar(10), k.RcaFecha, 23)),
                                ('RCA_LIGA', k.RcaLiga)) AS x (Campo, Antes)
            LEFT JOIN @c AS c ON c.Campo = x.Campo;

            -- Otra atribucion sin volver a confirmarla regresa a indicio.
            IF NOT EXISTS (SELECT 1 FROM @d WHERE Campo = 'CONFIRMADA' AND Llega = 1)
               AND EXISTS (SELECT 1 FROM @d WHERE Campo = 'ATRIBUCION' AND Llega = 1
                                              AND NOT (Antes IS NULL AND Despues IS NULL) AND (Antes IS NULL OR Despues IS NULL OR Antes <> Despues))
                UPDATE @d SET Despues = N'0' WHERE Campo = 'CONFIRMADA';
            IF EXISTS (SELECT 1 FROM @d AS t JOIN @d AS f ON f.Campo = 'FUENTE_TRANSACCIONES'
                       WHERE t.Campo = 'TRANSACCIONES' AND t.Despues IS NULL AND f.Llega = 1 AND f.Despues IS NOT NULL)
                THROW 51662, N'La fuente va con el número de transacciones: escríbelo o deja la fuente vacía.', 1;
            IF EXISTS (SELECT 1 FROM @d WHERE Campo = 'TRANSACCIONES' AND Despues IS NULL)
                UPDATE @d SET Despues = NULL WHERE Campo = 'FUENTE_TRANSACCIONES';

            IF EXISTS (SELECT 1 FROM @d AS c JOIN @d AS t ON t.Campo = 'ATRIBUCION'
                       WHERE c.Campo = 'CONFIRMADA' AND c.Despues = N'1' AND ISNULL(t.Despues, N'PENDIENTE') = N'PENDIENTE')
                THROW 51662, N'Para confirmar la atribución elige proveedor, Soriana, tercero o mixto.', 1;
            IF EXISTS (SELECT 1 FROM @d AS t JOIN @d AS f ON f.Campo = 'FUENTE_TRANSACCIONES'
                       WHERE t.Campo = 'TRANSACCIONES' AND t.Despues IS NOT NULL AND f.Despues IS NULL)
                THROW 51662, N'Di de dónde sale el número de transacciones (monitoreo del eHUB, proveedor o estimado).', 1;

            UPDATE @d SET Cambia = CASE WHEN (Antes IS NULL AND Despues IS NULL)
                                             OR (Antes COLLATE Latin1_General_BIN2 = Despues COLLATE Latin1_General_BIN2
                                                 AND DATALENGTH(Antes) = DATALENGTH(Despues)) THEN 0 ELSE 1 END;
            IF NOT EXISTS (SELECT 1 FROM @d WHERE Cambia = 1) THROW 51608, N'No hay cambios que guardar.', 1;

            DECLARE @confirmada bit = (SELECT CONVERT(bit, Despues) FROM @d WHERE Campo = 'CONFIRMADA');
            -- Quien y cuando: al confirmar, o al confirmar otra atribucion.
            DECLARE @reconfirma bit = CASE WHEN @confirmada = 1
                                                AND EXISTS (SELECT 1 FROM @d WHERE Campo IN ('CONFIRMADA', 'ATRIBUCION') AND Cambia = 1)
                                           THEN 1 ELSE 0 END;

            IF @hay = 0
                INSERT inc.IncidenteCausa (Origen, IdRegistro, CreadoPor) VALUES (@Origen, @Id, @a);
            UPDATE k
            SET Componente = (SELECT Despues FROM @d WHERE Campo = 'COMPONENTE'),
                Atribucion = (SELECT Despues FROM @d WHERE Campo = 'ATRIBUCION'),
                Confirmada = @confirmada,
                ConfirmadaPor = CASE WHEN @confirmada = 0 THEN NULL WHEN @reconfirma = 1 THEN @a ELSE k.ConfirmadaPor END,
                ConfirmadaUtc = CASE WHEN @confirmada = 0 THEN NULL WHEN @reconfirma = 1 THEN SYSUTCDATETIME() ELSE k.ConfirmadaUtc END,
                Proveedor = (SELECT Despues FROM @d WHERE Campo = 'PROVEEDOR'),
                CausaRaiz = (SELECT Despues FROM @d WHERE Campo = 'CAUSA_RAIZ'),
                MinutosMonitoreo = (SELECT CONVERT(int, Despues) FROM @d WHERE Campo = 'MINUTOS'),
                Transacciones = (SELECT CONVERT(int, Despues) FROM @d WHERE Campo = 'TRANSACCIONES'),
                FuenteTransacciones = (SELECT Despues FROM @d WHERE Campo = 'FUENTE_TRANSACCIONES'),
                Sla = (SELECT Despues FROM @d WHERE Campo = 'SLA'),
                SlaNota = (SELECT Despues FROM @d WHERE Campo = 'SLA_NOTA'),
                Rca = (SELECT Despues FROM @d WHERE Campo = 'RCA'),
                RcaFecha = (SELECT CONVERT(date, Despues, 23) FROM @d WHERE Campo = 'RCA_FECHA'),
                RcaLiga = (SELECT Despues FROM @d WHERE Campo = 'RCA_LIGA'),
                ModificadoPor = @a,
                ModificadoUtc = SYSUTCDATETIME()
            FROM inc.IncidenteCausa AS k
            WHERE k.Origen = @Origen AND k.IdRegistro = @Id;

            INSERT inc.IncidenteCausaCambio (Origen, IdRegistro, Campo, Antes, Despues, Actor)
            SELECT @Origen, @Id, Campo, Antes, Despues, @a FROM @d WHERE Cambia = 1 ORDER BY Campo;

            IF @Origen = 'SITIO'
                INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle)
                SELECT @Id, 'ACTUALIZADO', @a, N'Causa raíz y atribución: ' + STRING_AGG(CASE Campo
                           WHEN 'COMPONENTE' THEN N'componente' WHEN 'ATRIBUCION' THEN N'atribución' WHEN 'CONFIRMADA' THEN N'confirmación'
                           WHEN 'PROVEEDOR' THEN N'proveedor' WHEN 'CAUSA_RAIZ' THEN N'causa raíz' WHEN 'MINUTOS' THEN N'minutos'
                           WHEN 'TRANSACCIONES' THEN N'transacciones' WHEN 'FUENTE_TRANSACCIONES' THEN N'fuente de las transacciones'
                           WHEN 'SLA' THEN N'SLA' WHEN 'SLA_NOTA' THEN N'nota del SLA' WHEN 'RCA' THEN N'RCA'
                           WHEN 'RCA_FECHA' THEN N'fecha del RCA' ELSE N'liga del RCA' END, N', ')
                                                                WITHIN GROUP (ORDER BY Campo)
                FROM @d WHERE Cambia = 1;

            SELECT @VersionNueva = CONVERT(binary(8), Version) FROM inc.IncidenteCausa WHERE Origen = @Origen AND IdRegistro = @Id;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @VersionNueva = NULL;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 75: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @ok int = CASE WHEN OBJECT_ID(N'inc.IncidenteCausa', N'U') IS NOT NULL THEN 1 ELSE 0 END
                + CASE WHEN OBJECT_ID(N'inc.IncidenteCausaCambio', N'U') IS NOT NULL THEN 1 ELSE 0 END
                + CASE WHEN OBJECT_ID(N'inc.usp_Causa_Detalle', N'P') IS NOT NULL THEN 1 ELSE 0 END
                + CASE WHEN OBJECT_ID(N'inc.usp_Causa_Guardar', N'P') IS NOT NULL THEN 1 ELSE 0 END;
DECLARE @deny int = CASE WHEN DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NULL THEN 8
                         ELSE (SELECT COUNT(*) FROM sys.database_permissions
                               WHERE grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') AND state = 'D'
                                 AND major_id IN (OBJECT_ID(N'inc.IncidenteCausa'), OBJECT_ID(N'inc.IncidenteCausaCambio'))) END;
IF @ok = 4 AND @deny = 8
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'75', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 75: no quedo como se esperaba (%d de 4 objetos, %d de 8 DENY); ROLLBACK de todo.', 16, 1, @ok, @deny);
END;
GO
SET NOEXEC OFF;
GO
