/* =========================================================================
   sql/69_incidentes_gestion.sql - Gestion de incidentes: estados, edicion
   (capturados y Excel), "Notificado / Enterado" de la bitacora y los
   Incident managers con acceso a todo. Una sola tabla nueva
   (inc.HistoricoCambio); lo demas usa columnas que ya existen.
                         ROLLBACK: 69_incidentes_gestion_rollback.sql

   ESTADO: PROPUESTA. NO APLICADA EN QA. Solo LocalDB:
   tools/tests/IncidentesGestionSqlLocalDbSmoke.cs.

   REGLAS (decididas por el usuario 2026-12-11)
     - Estados del formulario: En curso (ABIERTO), En monitoreo (MITIGADO),
       Resuelto, Cancelado. Cancelar reemplaza a borrar: el registro y su
       linea de tiempo se quedan. En monitoreo cuenta como activo; Cancelado
       no. Los codigos ya estaban en CK_Incidente_Estado: no cambia la tabla.
     - Bitacora: el selector "Bitacora IM" (Aplica/NA/...) deja de usarse;
       en su lugar "Notificado / Enterado", guardado con quien y cuando. Una
       vez marcado lo puede quitar solo un ADMIN (51660). Lo ya capturado
       queda sin marcar: no se inventa quien lo vio. En lo capturado, Estado
       de inc.IncidenteBitacora se conserva, sin uso.
       En el Excel la marca es crit.Incidente.BitacoraIM = 'Notificado' (sin
       tabla aparte, decision del usuario): quien y cuando salen de
       inc.HistoricoCambio (campo NOTIFICADO), que guarda tambien el valor
       anterior de BitacoraIM; quitar la marca lo restituye. Ningun registro
       debe traer ya 'Notificado' del libro: saldria marcado sin quien ni
       cuando, por eso la migracion se niega si lo hay.
     - COORDINADOR y ADMIN (Incident managers) ven y editan todo, tambien lo
       restringido, sin VER_RESTRINGIDOS (inc.tvf_Acceso).
     - El Excel (crit.Incidente) se edita EN SU LUGAR: el ETL del Excel se
       deja de usar cuando el modulo funcione (usuario). Cada cambio queda en
       inc.HistoricoCambio (campo, antes, despues, quien, cuando), que solo
       crece; el libro original es el respaldo de lo de antes.
       crit.usp_CargarExcel (QA, diag 2026-12-11) BORRA las filas
       Fuente='Excel' de cada hoja y las vuelve a insertar con IncidenteId
       NUEVOS: una recarga borraria lo editado y dejaria la bitacora y los
       cambios apuntando a IDs que ya no existen. Por eso editar y marcar el
       Excel exigen crit.Parametro CargaExcelCerrada = 1 (51663), el mismo
       interruptor que hace que el cargador se niegue. HistoricoCambio guarda
       tambien Hoja y Fila para poder rastrear el registro.

   QUE CAMBIA (una transaccion)
     inc.IncidenteBitacora + Notificado, NotificadoPor, NotificadoUtc.
     inc.HistoricoCambio    bitacora de cambios al Excel; solo crece.
     inc.CampoValorTipo     TVP de cambios (campo, valor en texto).
     inc.tvf_HistoricoVersion  huella de lo editable de un registro del
                               Excel: control de concurrencia (crit no
                               tiene rowversion).
     DENY de la cuenta del sitio sobre la tabla nueva.
     ALTER inc.tvf_Acceso, usp_Incidente_Crear / _Detalle, usp_Historico_
       Listar / _Exportar / _Detalle / _Indicadores. Columnas nuevas solo al
       final; parametros nuevos con default.
     Nuevos: inc.usp_Incidente_Editar, inc.usp_Historico_Editar,
       inc.usp_Bitacora_Notificar.
   SIN CAMBIO: usp_Incidente_Listar (Activos ya era ABIERTO/EN_ATENCION/
     MITIGADO), _Actualizar y _Asignar (el sitio nuevo edita con _Editar).

   ERRORES (THROW) nuevos
     51660 solo un ADMIN quita "Notificado"
     51661 campo que no se puede editar     51662 valor invalido para un campo
     51663 la carga del Excel sigue abierta (editar o marcar el Excel)

   REQUISITOS: sql/64 aplicada (huellas de los 7 objetos que se alteran) y
     crit.Incidente con las columnas editables (nombre y tipo, no calculadas).
   ORDEN DE DESPLIEGUE: esta migracion y despues el sitio. El sitio de antes
     con 69: todo sigue, salvo que deja de ver la bitacora del Excel (llega
     Notificado y no BitacoraIM). El sitio nuevo sin 69: editar y notificar
     responden 501.
   Rollback: 69R solo mientras no haya cambios al Excel ni marcas de
     notificado (se niega y no toca nada).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'69';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'69'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 69 SIN APROBAR: declara aprobar_migracion = 69 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_Acceso', N'FUNCTION inc.tvf_Acceso', 0x317277062AB68623580795A12A62FF268C4BB1E9F64D278D365E95F404E9BC6A),
    (N'inc.usp_Incidente_Crear', N'PROCEDURE inc.usp_Incidente_Crear', 0xD84297FDC3DAA9807905FDB699B8CF4616C16A8F943893B943BFC34283CEF81B),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0x8B8D749BA65C3117B19C3EF429D3A56FAFF7DCD12591A3233CCE5A21AE0412F0),
    (N'inc.usp_Historico_Listar', N'PROCEDURE inc.usp_Historico_Listar', 0xD5E0DB9E830F18C43457BC7F3485E32FA4BFCC6CAC9DB4C37AC3F907C33AAF28),
    (N'inc.usp_Historico_Exportar', N'PROCEDURE inc.usp_Historico_Exportar', 0x2B65A9920FD71849CEA95DA4C973CB18AEF065A5E56D70B4EDD6EDA946A44B3B),
    (N'inc.usp_Historico_Detalle', N'PROCEDURE inc.usp_Historico_Detalle', 0xDB19336779A1952D539EF31CDB7C8DD777F3B1176BB7186BDEDFE85C8FD79D5C),
    (N'inc.usp_Historico_Indicadores', N'PROCEDURE inc.usp_Historico_Indicadores', 0xED9F37BDD48E6F202E9952836211F743FDA134C30A557478173E847A6E14071C);
-- Huella = SHA2_256 del texto desde "PROCEDURE nombre" (o "FUNCTION"), sin retornos, saltos, tabuladores ni espacios.
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @nuevos int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.IncidenteBitacora', N'U') AND name = N'Notificado')
                    + CASE WHEN OBJECT_ID(N'inc.HistoricoCambio') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN TYPE_ID(N'inc.CampoValorTipo') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN OBJECT_ID(N'inc.tvf_HistoricoVersion') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN OBJECT_ID(N'inc.usp_Incidente_Editar') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN OBJECT_ID(N'inc.usp_Historico_Editar') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN OBJECT_ID(N'inc.usp_Bitacora_Notificar') IS NULL THEN 0 ELSE 1 END;
-- Lo que _Historico_Editar escribe en crit.Incidente: nombre, tipo y que no
-- sea calculada. Un largo distinto no rompe nada (la base rechaza lo que no
-- cabe); otro tipo o una columna calculada si.
DECLARE @critEsperadas TABLE (Columna sysname PRIMARY KEY, Tipo sysname NOT NULL);
INSERT @critEsperadas VALUES
    (N'Tipo', N'nvarchar'), (N'QuienNotifico', N'nvarchar'), (N'HoraIncidente', N'time'), (N'HoraAvisoIM', N'time'),
    (N'HoraWR', N'time'), (N'FechaInicio', N'datetime2'), (N'FechaFin', N'datetime2'), (N'DuracionMin', N'int'),
    (N'Tienda', N'nvarchar'), (N'TiendaNumero', N'int'), (N'TiendaNombre', N'nvarchar'), (N'CantidadSucursales', N'int'),
    (N'TicketPadre', N'nvarchar'), (N'TicketPadreCodigo', N'nvarchar'), (N'TicketsRelacionados', N'nvarchar'),
    (N'TicketProblema', N'nvarchar'), (N'Severidad', N'nvarchar'), (N'Estado', N'nvarchar'), (N'Resolutor', N'nvarchar'),
    (N'Aplicacion', N'nvarchar'), (N'Categoria', N'nvarchar'), (N'Descripcion', N'nvarchar'), (N'Solucion', N'nvarchar'),
    (N'LocucionIVR', N'nvarchar'), (N'Observaciones', N'nvarchar'), (N'Anio', N'smallint'), (N'Mes', N'nvarchar'),
    (N'Anulado', N'bit'), (N'BitacoraIM', N'nvarchar');
DECLARE @crit int = (SELECT COUNT(*) FROM @critEsperadas AS e
                     JOIN sys.columns AS c ON c.object_id = OBJECT_ID(N'crit.Incidente', N'U') AND c.name = e.Columna
                     JOIN sys.types AS t ON t.user_type_id = c.user_type_id AND t.name = e.Tipo
                     WHERE c.is_computed = 0);
DECLARE @marcas int = CASE WHEN COL_LENGTH(N'crit.Incidente', N'BitacoraIM') IS NULL THEN 0
                           ELSE (SELECT COUNT(*) FROM crit.Incidente WHERE LTRIM(RTRIM(BitacoraIM)) = N'Notificado') END;
IF @distintas > 0 OR @nuevos > 0 OR @crit <> 29 OR @marcas > 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @distintas > 0
        RAISERROR (N'Migracion 69: %d de los 7 objetos no estan como los dejan sql/57, 58, 63 y 64. No se toca nada.', 16, 1, @distintas);
    ELSE IF @nuevos > 0
        RAISERROR (N'Migracion 69: ya hay %d objetos de esta migracion. No se toca nada.', 16, 1, @nuevos);
    ELSE IF @crit <> 29
        RAISERROR (N'Migracion 69: crit.Incidente no tiene las 29 columnas editables como se esperan (%d). No se toca nada.', 16, 1, @crit);
    ELSE
        RAISERROR (N'Migracion 69: %d registros del Excel ya dicen Notificado en BitacoraIM; saldrian marcados sin quien ni cuando. No se toca nada.', 16, 1, @marcas);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. Tablas y tipos ---------- */
ALTER TABLE inc.IncidenteBitacora ADD
    Notificado    bit           NOT NULL CONSTRAINT DF_IncidenteBitacora_Notificado DEFAULT (0),
    NotificadoPor nvarchar(256) NULL,
    NotificadoUtc datetime2(0)  NULL;

-- Sin FK a crit.Incidente: es del cargador; los procedimientos comprueban que exista.
CREATE TABLE inc.HistoricoCambio
(
    IdCambio    bigint IDENTITY(1, 1) NOT NULL CONSTRAINT PK_HistoricoCambio PRIMARY KEY CLUSTERED,
    IncidenteId int            NOT NULL,
    Hoja        nvarchar(100)  NULL,
    Fila        int            NULL,
    Campo       varchar(30)    NOT NULL,
    Antes       nvarchar(max)  NULL,
    Despues     nvarchar(max)  NULL,
    Actor       nvarchar(256)  NOT NULL CONSTRAINT CK_HistoricoCambio_Actor CHECK (LEN(LTRIM(RTRIM(Actor))) > 0),
    FechaUtc    datetime2(0)   NOT NULL CONSTRAINT DF_HistoricoCambio_Fecha DEFAULT (SYSUTCDATETIME())
);
CREATE INDEX IX_HistoricoCambio_Incidente ON inc.HistoricoCambio (IncidenteId, IdCambio);

IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
BEGIN
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.HistoricoCambio TO [PROACTIVANETAD];
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Valor en texto: fechas ISO (aaaa-mm-ddThh:mm:ss), horas hh:mm, numeros y
-- banderas 1/0. Mas ancho que cualquier columna: lo mide el procedimiento.
CREATE TYPE inc.CampoValorTipo AS TABLE (Campo varchar(40) NOT NULL PRIMARY KEY, Valor nvarchar(max) NULL);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. Huella de lo editable de un registro del Excel ----------
   NCHAR(30) marca NULL (distinto de vacio) y NCHAR(31) separa campos: sin
   ellos "ab"+"c" y "a"+"bc" darian la misma huella. */
CREATE FUNCTION inc.tvf_HistoricoVersion (@IncidenteId int)
RETURNS TABLE
AS
RETURN
    SELECT Version = HASHBYTES('SHA2_256', CONCAT(
               ISNULL(i.Tipo, NCHAR(30)), NCHAR(31), ISNULL(i.QuienNotifico, NCHAR(30)), NCHAR(31),
               ISNULL(CONVERT(nvarchar(8), i.HoraIncidente, 108), NCHAR(30)), NCHAR(31),
               ISNULL(CONVERT(nvarchar(8), i.HoraAvisoIM, 108), NCHAR(30)), NCHAR(31),
               ISNULL(CONVERT(nvarchar(8), i.HoraWR, 108), NCHAR(30)), NCHAR(31),
               ISNULL(CONVERT(nvarchar(19), i.FechaInicio, 126), NCHAR(30)), NCHAR(31),
               ISNULL(CONVERT(nvarchar(19), i.FechaFin, 126), NCHAR(30)), NCHAR(31),
               ISNULL(i.Tienda, NCHAR(30)), NCHAR(31), ISNULL(CONVERT(nvarchar(12), i.CantidadSucursales), NCHAR(30)), NCHAR(31),
               ISNULL(i.TicketPadre, NCHAR(30)), NCHAR(31), ISNULL(i.TicketsRelacionados, NCHAR(30)), NCHAR(31),
               ISNULL(i.TicketProblema, NCHAR(30)), NCHAR(31), ISNULL(i.Severidad, NCHAR(30)), NCHAR(31),
               ISNULL(i.Estado, NCHAR(30)), NCHAR(31), ISNULL(i.Resolutor, NCHAR(30)), NCHAR(31),
               ISNULL(i.Aplicacion, NCHAR(30)), NCHAR(31), ISNULL(i.Categoria, NCHAR(30)), NCHAR(31),
               ISNULL(i.Descripcion, NCHAR(30)), NCHAR(31), ISNULL(i.Solucion, NCHAR(30)), NCHAR(31),
               ISNULL(i.LocucionIVR, NCHAR(30)), NCHAR(31), ISNULL(i.Observaciones, NCHAR(30))))
    FROM crit.Incidente AS i
    WHERE i.IncidenteId = @IncidenteId AND i.Anulado = 0;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. inc.tvf_Acceso: los Incident managers ven lo restringido ---------- */
ALTER FUNCTION inc.tvf_Acceso (@Usuario nvarchar(4000))
RETURNS TABLE
AS
RETURN
    SELECT TOP (1)
           Rol = CONVERT(varchar(12), x.Rol),
           -- sql/69: COORDINADOR y ADMIN siempre; los demas roles, con
           -- INCIDENTES.VER_RESTRINGIDOS como hasta ahora.
           VeRestringidos = CONVERT(bit, CASE WHEN x.Rol IN ('COORDINADOR', 'ADMIN')
                                                   OR EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Vigente(@Usuario) AS v
                                                              WHERE v.Ambito = 'GLOBAL'
                                                                 OR (v.Modulo = 'INCIDENTES' AND v.Rol = 'VER_RESTRINGIDOS'))
                                              THEN 1 ELSE 0 END)
    FROM (SELECT Rol = 'ADMIN', Orden = 0
          FROM adm.tvf_Autorizacion_Vigente(@Usuario) AS v
          WHERE v.Ambito = 'GLOBAL'
            AND EXISTS (SELECT 1 FROM adm.Modulo AS m WHERE m.Codigo = 'INCIDENTES' AND m.Activo = 1)
          UNION ALL
          SELECT v.Rol, CONVERT(int, v.Nivel)
          FROM adm.tvf_Autorizacion_Vigente(@Usuario) AS v
          WHERE v.Modulo = 'INCIDENTES' AND v.Nivel IS NOT NULL
            AND v.Rol IN ('LECTOR', 'RESPONDEDOR', 'SUPERVISOR', 'COORDINADOR', 'ADMIN')) AS x
    ORDER BY x.Orden;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 4. Alta: cuatro estados y "Notificado" ----------
   Fin obligatorio solo en RESUELTO: En curso, En monitoreo o Cancelado
   pueden no tenerlo. */
ALTER PROCEDURE inc.usp_Incidente_Crear
    @Actor                 nvarchar(4000),
    @Token                 uniqueidentifier,
    @Titulo                nvarchar(4000),
    @Descripcion           nvarchar(max),
    @Severidad             varchar(30),
    @Categoria             varchar(30),
    @ImpactoNegocio        nvarchar(4000),
    @InicioImpactoUtc      datetime2(0),
    @Restringido           bit,
    @Afectados             inc.AfectadoTipo READONLY,
    @IdIncidente           int       OUTPUT,
    @Version               binary(8) OUTPUT,
    @Nuevo                 bit       OUTPUT,
    @Estado                varchar(30)    = NULL,
    @Tipo                  varchar(30)    = NULL,
    @QuienNotifico         nvarchar(4000) = NULL,
    @Aplicacion            nvarchar(4000) = NULL,
    @CategoriaRuta         nvarchar(4000) = NULL,
    @Ubicacion             nvarchar(4000) = NULL,
    @CantidadSucursales    int            = NULL,
    @TicketPadre           nvarchar(4000) = NULL,
    @TicketsRelacionados   int            = NULL,
    @TicketProblema        nvarchar(4000) = NULL,
    @OtroTicket            nvarchar(4000) = NULL,
    @Resolutor             nvarchar(4000) = NULL,
    @Solucion              nvarchar(max)  = NULL,
    @LocucionIvr           bit            = NULL,
    @OcurrioUtc            datetime2(0)   = NULL,
    @AvisoImUtc            datetime2(0)   = NULL,
    @WarRoomUtc            datetime2(0)   = NULL,
    @FinImpactoUtc         datetime2(0)   = NULL,
    @BitacoraEstado        varchar(30)    = NULL,
    @BitacoraObservaciones nvarchar(max)  = NULL,
    -- sql/69: reemplaza a @BitacoraEstado en el formulario (que se sigue aceptando).
    @Notificado            bit            = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @IdIncidente = NULL; SET @Version = NULL; SET @Nuevo = 0;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @rol varchar(12) = (SELECT Rol FROM inc.tvf_Acceso(@a));
    IF @rol IS NULL OR @rol NOT IN ('SUPERVISOR', 'COORDINADOR', 'ADMIN')
        THROW 51601, N'Solo un supervisor, coordinador o administrador del modulo puede registrar incidentes.', 1;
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
    DECLARE @app nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Aplicacion)), N'');
    DECLARE @not nvarchar(4000) = NULLIF(LTRIM(RTRIM(@QuienNotifico)), N'');
    DECLARE @ruta nvarchar(4000) = NULLIF(LTRIM(RTRIM(@CategoriaRuta)), N'');
    DECLARE @ubi nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Ubicacion)), N'');
    DECLARE @tp nvarchar(4000) = NULLIF(LTRIM(RTRIM(@TicketPadre)), N'');
    DECLARE @tprob nvarchar(4000) = NULLIF(LTRIM(RTRIM(@TicketProblema)), N'');
    DECLARE @otro nvarchar(4000) = NULLIF(LTRIM(RTRIM(@OtroTicket)), N'');
    DECLARE @res nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Resolutor)), N'');
    DECLARE @sol nvarchar(max) = NULLIF(LTRIM(RTRIM(@Solucion)), N'');
    DECLARE @bobs nvarchar(max) = NULLIF(LTRIM(RTRIM(@BitacoraObservaciones)), N'');
    DECLARE @est varchar(30) = ISNULL(UPPER(LTRIM(RTRIM(@Estado))), 'ABIERTO');
    DECLARE @tip varchar(30) = NULLIF(UPPER(LTRIM(RTRIM(@Tipo))), '');
    DECLARE @bitEst varchar(30) = NULLIF(UPPER(LTRIM(RTRIM(@BitacoraEstado))), '');
    IF LEN(@t) > 200 OR LEN(@d) > 4000 OR LEN(@i) > 1000 OR LEN(@app) > 120 OR LEN(@not) > 80 OR LEN(@ruta) > 400
       OR LEN(@ubi) > 200 OR LEN(@tp) > 400 OR LEN(@tprob) > 100 OR LEN(@otro) > 200 OR LEN(@res) > 150
       OR LEN(@sol) > 4000 OR LEN(@bobs) > 4000
        THROW 51609, N'Un texto excede su largo maximo (titulo 200, descripcion y solucion 4000, impacto 1000, aplicacion 120...).', 1;
    DECLARE @sev char(4) = (SELECT Codigo FROM inc.CatSeveridad WHERE Codigo = UPPER(LTRIM(RTRIM(@Severidad))) AND Activo = 1);
    IF @sev IS NULL THROW 51622, N'Severidad invalida.', 1;
    DECLARE @idCat smallint, @esSeg bit;
    SELECT @idCat = IdCategoria, @esSeg = EsSeguridad FROM inc.CatCategoria
    WHERE Clave = UPPER(LTRIM(RTRIM(@Categoria))) AND Activo = 1;
    IF @idCat IS NULL THROW 51623, N'Categoria invalida.', 1;
    -- Supervisor: la bitacora es del equipo y un restringido no lo podria
    -- volver a ver (sin VER_RESTRINGIDOS no hay excepcion de autor).
    IF @rol = 'SUPERVISOR' AND (@BitacoraEstado IS NOT NULL OR @BitacoraObservaciones IS NOT NULL OR @Notificado IS NOT NULL)
        THROW 51655, N'La bitacora IM y sus observaciones son solo del equipo de Incidentes.', 1;
    IF @rol = 'SUPERVISOR' AND (@esSeg = 1 OR @Restringido = 1)
        THROW 51656, N'Un supervisor no registra incidentes restringidos ni de seguridad: avisa al equipo de Incidentes.', 1;
    IF @est NOT IN ('ABIERTO', 'MITIGADO', 'RESUELTO', 'CANCELADO') OR @tip NOT IN ('MASIVO', 'PUNTUAL', 'INFORMATIVO')
       OR @bitEst NOT IN ('APLICA', 'NA', 'REVISAR', 'OK')
        THROW 51653, N'Estado (En curso, En monitoreo, Resuelto o Cancelado), tipo (MASIVO, PUNTUAL, INFORMATIVO) o bitacora invalido.', 1;
    IF @app IS NULL THROW 51651, N'Falta la aplicacion.', 1;
    IF @InicioImpactoUtc IS NULL THROW 51652, N'Falta el inicio del impacto.', 1;
    IF @FinImpactoUtc IS NULL AND @est = 'RESUELTO' THROW 51652, N'Falta el fin del impacto: un incidente resuelto debe tenerlo.', 1;
    -- Segundos en cero: la captura es hh:mm y DuracionMin cuenta fronteras de minuto.
    DECLARE @ini datetime2(0) = DATEADD(SECOND, -DATEPART(SECOND, @InicioImpactoUtc), @InicioImpactoUtc);
    DECLARE @fin datetime2(0) = DATEADD(SECOND, -DATEPART(SECOND, @FinImpactoUtc), @FinImpactoUtc);
    DECLARE @ocu datetime2(0) = DATEADD(SECOND, -DATEPART(SECOND, @OcurrioUtc), @OcurrioUtc);
    DECLARE @avi datetime2(0) = DATEADD(SECOND, -DATEPART(SECOND, @AvisoImUtc), @AvisoImUtc);
    DECLARE @wr datetime2(0) = DATEADD(SECOND, -DATEPART(SECOND, @WarRoomUtc), @WarRoomUtc);
    DECLARE @tope datetime2(0) = DATEADD(MINUTE, 10, SYSUTCDATETIME());
    IF @ini > @tope OR @fin > @tope OR @ocu > @tope OR @avi > @tope OR @wr > @tope
        THROW 51627, N'Ninguna fecha u hora puede estar en el futuro.', 1;
    IF @fin < @ini THROW 51650, N'El fin del impacto es anterior al inicio.', 1;
    IF @CantidadSucursales NOT BETWEEN 0 AND 5000 OR @TicketsRelacionados < 0
        THROW 51654, N'Cantidad de sucursales (0 a 5000) o tickets relacionados (0 o mas) fuera de rango.', 1;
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
            INSERT inc.Incidente (Titulo, Descripcion, Severidad, IdCategoria, Estado, Restringido, ImpactoNegocio,
                                  InicioImpactoUtc, FinImpactoUtc, ResueltoUtc, CreadoPor, Token,
                                  Tipo, QuienNotifico, Aplicacion, CategoriaRuta, Ubicacion, CantidadSucursales,
                                  TicketPadre, TicketsRelacionados, TicketProblema, OtroTicket, Resolutor, Solucion,
                                  LocucionIvr, OcurrioUtc, AvisoImUtc, WarRoomUtc, TipoRegistro)
            VALUES (@t, @d, @sev, @idCat, @est, CASE WHEN @esSeg = 1 THEN 1 ELSE ISNULL(@Restringido, 0) END, @i,
                    @ini, @fin, CASE WHEN @est = 'RESUELTO' THEN @fin END, @a, @Token,
                    @tip, @not, @app, @ruta, @ubi, @CantidadSucursales,
                    @tp, @TicketsRelacionados, @tprob, @otro, @res, @sol,
                    @LocucionIvr, @ocu, @avi, @wr,
                    -- Fijo desde aqui: el trigger de sql/63 impide cambiarlo despues.
                    CASE WHEN @rol = 'SUPERVISOR' THEN 'SUPERVISOR' ELSE 'INCIDENTES' END);
            SET @IdIncidente = CONVERT(int, SCOPE_IDENTITY());
            INSERT inc.IncidenteAfectado (IdIncidente, Tipo, Clave, Descripcion, AgregadoPor)
            SELECT @IdIncidente, UPPER(LTRIM(RTRIM(Tipo))), NULLIF(UPPER(LTRIM(RTRIM(Clave))), N''), LTRIM(RTRIM(Descripcion)), @a
            FROM @Afectados;
            IF @bitEst IS NOT NULL OR @bobs IS NOT NULL OR @Notificado = 1
                INSERT inc.IncidenteBitacora (IdIncidente, Estado, Observaciones, ModificadoPor, Notificado, NotificadoPor, NotificadoUtc)
                VALUES (@IdIncidente, @bitEst, @bobs, @a, ISNULL(@Notificado, 0),
                        CASE WHEN @Notificado = 1 THEN @a END, CASE WHEN @Notificado = 1 THEN SYSUTCDATETIME() END);
            INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle)
            VALUES (@IdIncidente, 'CREADO', @a,
                    LEFT(N'Estado ' + @est + N'; severidad ' + @sev + N'; categoria ' + UPPER(LTRIM(RTRIM(@Categoria)))
                    + N'; aplicacion ' + @app
                    + N'; afectados ' + CONVERT(nvarchar(10), (SELECT COUNT(*) FROM @Afectados))
                    + CASE WHEN @esSeg = 1 OR @Restringido = 1 THEN N'; restringido' ELSE N'' END
                    + CASE WHEN @Notificado = 1 THEN N'; bitácora notificada' ELSE N'' END
                    + CASE WHEN @rol = 'SUPERVISOR' THEN N'; registro de supervisor' ELSE N'' END, 500));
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 5. Detalle: se edita en cualquier estado; la bitacora del
   equipo llega siempre (una fila aunque no haya nada capturado) con
   Notificado. */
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
    SELECT @visible = CASE WHEN i.Restringido = 0 OR @ve = 1 OR (@rol <> 'SUPERVISOR' AND (i.CreadoPor = @a OR @part = 1)) THEN 1 ELSE 0 END,
           @abierto = CASE WHEN i.Estado IN ('CERRADO', 'CANCELADO') THEN 0 ELSE 1 END
    FROM inc.Incidente AS i WHERE i.IdIncidente = @IdIncidente;

    SELECT i.IdIncidente, i.Folio, i.Titulo, i.Descripcion, i.Severidad, SeveridadNombre = s.Nombre,
           Categoria = c.Clave, CategoriaNombre = c.Nombre, c.EsSeguridad, i.Estado, i.Restringido,
           i.ImpactoNegocio, i.InicioImpactoUtc, i.Origen, i.CreadoPor, i.CreadoUtc, i.ModificadoPor, i.ModificadoUtc,
           i.ResueltoUtc, i.CerradoUtc, Version = CONVERT(binary(8), i.Version),
           -- Las reglas de usp_Incidente_Editar; Cancelado se puede corregir.
           PuedeEditar = CASE WHEN @rol IN ('COORDINADOR', 'ADMIN') OR (@rol = 'RESPONDEDOR' AND @part = 1)
                                   OR (@rol = 'SUPERVISOR' AND i.TipoRegistro = 'SUPERVISOR') THEN 1 ELSE 0 END,
           PuedeAsignar = CASE WHEN @abierto = 1 AND @rol IN ('COORDINADOR', 'ADMIN') THEN 1 ELSE 0 END,
           i.Tipo, i.QuienNotifico, i.Aplicacion, i.CategoriaRuta, i.Ubicacion, i.CantidadSucursales,
           i.TicketPadre, i.TicketsRelacionados, i.TicketProblema, i.OtroTicket, i.Resolutor, i.Solucion,
           i.LocucionIvr, i.OcurrioUtc, i.AvisoImUtc, i.WarRoomUtc, i.FinImpactoUtc, i.DuracionMin, i.TipoRegistro
    FROM inc.Incidente AS i
    JOIN inc.CatSeveridad AS s ON s.Codigo = i.Severidad
    JOIN inc.CatCategoria AS c ON c.IdCategoria = i.IdCategoria
    WHERE i.IdIncidente = @IdIncidente AND @visible = 1;

    SELECT x.IdAfectado, x.Tipo, x.Clave, x.Descripcion, x.Fuente, x.AgregadoPor, x.AgregadoUtc
    FROM inc.IncidenteAfectado AS x
    WHERE x.IdIncidente = @IdIncidente AND x.RetiradoUtc IS NULL AND @visible = 1
    ORDER BY x.Tipo, x.Clave, x.IdAfectado;

    SELECT p.IdParticipante, p.Usuario, Nombre = d.Nombre, p.Rol, p.AsignadoPor, p.AsignadoUtc
    FROM inc.IncidenteParticipante AS p
    OUTER APPLY (SELECT Nombre = MIN(NULLIF(LTRIM(RTRIM(u.NombreSolicitante)), N''))
                 FROM dbo.UsuariosAdmin AS u WHERE UPPER(LTRIM(RTRIM(u.Usuario))) = p.Usuario) AS d
    WHERE p.IdIncidente = @IdIncidente AND p.RetiradoUtc IS NULL AND @visible = 1
    ORDER BY CASE p.Rol WHEN 'RESPONSABLE' THEN 0 ELSE 1 END, p.AsignadoUtc;

    SELECT TOP (500) e.IdEvento, e.Evento, e.Actor, e.FechaUtc, e.Detalle
    FROM inc.IncidenteEvento AS e
    WHERE e.IdIncidente = @IdIncidente AND @visible = 1
    ORDER BY e.IdEvento DESC;

    -- Bitacora del equipo (D-12): un resultado que a los demas no les llega.
    IF @rol IN ('COORDINADOR', 'ADMIN')
        SELECT b.Estado, b.Observaciones, b.ModificadoPor, b.ModificadoUtc,
               Notificado = ISNULL(b.Notificado, CONVERT(bit, 0)), b.NotificadoPor, b.NotificadoUtc
        FROM inc.Incidente AS i
        LEFT JOIN inc.IncidenteBitacora AS b ON b.IdIncidente = i.IdIncidente
        WHERE i.IdIncidente = @IdIncidente AND @visible = 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 6. Editar un incidente capturado ----------
   Solo los campos que llegan en @Cambios (lo que la persona toco): lo demas
   queda como esta. Las reglas del alta se aplican al resultado combinado.
   Quien: COORDINADOR / ADMIN cualquiera; SUPERVISOR los de supervisores;
   RESPONDEDOR donde participa (como usp_Incidente_Actualizar). Bitacora y
   visibilidad: solo COORDINADOR / ADMIN. Fechas en UTC, ISO. */
CREATE PROCEDURE inc.usp_Incidente_Editar
    @Actor        nvarchar(4000),
    @IdIncidente  int,
    @Version      binary(8),
    @Cambios      inc.CampoValorTipo READONLY,
    @VersionNueva binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @VersionNueva = NULL;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @rol varchar(12), @ve bit;
    SELECT @rol = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rol IS NULL OR @rol NOT IN ('RESPONDEDOR', 'SUPERVISOR', 'COORDINADOR', 'ADMIN')
        THROW 51601, N'Tu rol no permite editar incidentes.', 1;
    DECLARE @equipo bit = CASE WHEN @rol IN ('COORDINADOR', 'ADMIN') THEN 1 ELSE 0 END;

    DECLARE @c TABLE (Campo varchar(40) NOT NULL PRIMARY KEY, Valor nvarchar(max) NULL);
    INSERT @c (Campo, Valor) SELECT UPPER(LTRIM(RTRIM(Campo))), NULLIF(LTRIM(RTRIM(Valor)), N'') FROM @Cambios;
    IF NOT EXISTS (SELECT 1 FROM @c) THROW 51608, N'No hay cambios que guardar.', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE Campo NOT IN ('ESTADO', 'TIPO', 'SEVERIDAD', 'CATEGORIA', 'RESTRINGIDO', 'TITULO', 'DESCRIPCION',
                                                    'IMPACTO', 'APLICACION', 'NOTIFICO', 'CATEGORIA_RUTA', 'UBICACION', 'SUCURSALES',
                                                    'TICKET_PADRE', 'TICKETS_RELACIONADOS', 'TICKET_PROBLEMA', 'RESOLUTOR', 'SOLUCION',
                                                    'LOCUCION_IVR', 'OCURRIO', 'AVISO_IM', 'WAR_ROOM', 'INICIO', 'FIN', 'BITACORA_OBS'))
        THROW 51661, N'Se recibió un campo que no se puede editar.', 1;
    IF @equipo = 0 AND EXISTS (SELECT 1 FROM @c WHERE Campo = 'BITACORA_OBS')
        THROW 51655, N'La bitácora es solo de los Incident managers.', 1;
    IF @equipo = 0 AND EXISTS (SELECT 1 FROM @c WHERE Campo = 'RESTRINGIDO')
        THROW 51601, N'Solo un Incident manager cambia la visibilidad de un incidente.', 1;

    BEGIN TRY
        BEGIN TRAN;
            DECLARE @ver binary(8), @creador nvarchar(256), @tr varchar(12),
                    @oTit nvarchar(200), @oDesc nvarchar(4000), @oSev char(4), @oCat smallint, @oEst varchar(12), @oRes bit,
                    @oImp nvarchar(1000), @oIni datetime2(0), @oTip varchar(12), @oNot nvarchar(80), @oApp nvarchar(120),
                    @oRuta nvarchar(400), @oUbi nvarchar(200), @oSuc int, @oTp nvarchar(400), @oTrel int, @oTprob nvarchar(100),
                    @oResol nvarchar(150), @oSol nvarchar(4000), @oIvr bit, @oOcu datetime2(0), @oAvi datetime2(0),
                    @oWr datetime2(0), @oFin datetime2(0), @oBobs nvarchar(4000);
            SELECT @ver = CONVERT(binary(8), Version), @creador = CreadoPor, @tr = TipoRegistro,
                   @oTit = Titulo, @oDesc = Descripcion, @oSev = Severidad, @oCat = IdCategoria, @oEst = Estado, @oRes = Restringido,
                   @oImp = ImpactoNegocio, @oIni = InicioImpactoUtc, @oTip = Tipo, @oNot = QuienNotifico, @oApp = Aplicacion,
                   @oRuta = CategoriaRuta, @oUbi = Ubicacion, @oSuc = CantidadSucursales, @oTp = TicketPadre,
                   @oTrel = TicketsRelacionados, @oTprob = TicketProblema, @oResol = Resolutor, @oSol = Solucion,
                   @oIvr = LocucionIvr, @oOcu = OcurrioUtc, @oAvi = AvisoImUtc, @oWr = WarRoomUtc, @oFin = FinImpactoUtc
            FROM inc.Incidente WITH (UPDLOCK, HOLDLOCK) WHERE IdIncidente = @IdIncidente;
            SELECT @oBobs = Observaciones FROM inc.IncidenteBitacora WITH (UPDLOCK, HOLDLOCK) WHERE IdIncidente = @IdIncidente;
            DECLARE @part bit = CASE WHEN EXISTS (SELECT 1 FROM inc.IncidenteParticipante
                                                  WHERE IdIncidente = @IdIncidente AND Usuario = @a AND RetiradoUtc IS NULL)
                                     THEN 1 ELSE 0 END;
            IF @ver IS NULL OR NOT (@oRes = 0 OR @ve = 1 OR (@rol <> 'SUPERVISOR' AND (@creador = @a OR @part = 1)))
                THROW 51620, N'El incidente no existe.', 1;
            IF @rol = 'RESPONDEDOR' AND @part = 0
                THROW 51601, N'Solo puedes editar incidentes en los que participas.', 1;
            IF @rol = 'SUPERVISOR' AND @tr <> 'SUPERVISOR'
                THROW 51601, N'Un supervisor solo edita registros de supervisores.', 1;
            IF @Version IS NULL OR @ver <> @Version
                THROW 51607, N'Otro usuario cambió este incidente: recarga el detalle.', 1;

            -- Lo nuevo empieza igual a lo de antes; SELECT sin fila no asigna.
            DECLARE @nTit nvarchar(max) = @oTit, @nDesc nvarchar(max) = @oDesc, @nImp nvarchar(max) = @oImp,
                    @nApp nvarchar(max) = @oApp, @nNot nvarchar(max) = @oNot, @nRuta nvarchar(max) = @oRuta,
                    @nUbi nvarchar(max) = @oUbi, @nTp nvarchar(max) = @oTp, @nTprob nvarchar(max) = @oTprob,
                    @nResol nvarchar(max) = @oResol, @nSol nvarchar(max) = @oSol, @nBobs nvarchar(max) = @oBobs;
            SELECT @nTit = Valor FROM @c WHERE Campo = 'TITULO';
            SELECT @nDesc = Valor FROM @c WHERE Campo = 'DESCRIPCION';
            SELECT @nImp = Valor FROM @c WHERE Campo = 'IMPACTO';
            SELECT @nApp = Valor FROM @c WHERE Campo = 'APLICACION';
            SELECT @nNot = Valor FROM @c WHERE Campo = 'NOTIFICO';
            SELECT @nRuta = Valor FROM @c WHERE Campo = 'CATEGORIA_RUTA';
            SELECT @nUbi = Valor FROM @c WHERE Campo = 'UBICACION';
            SELECT @nTp = Valor FROM @c WHERE Campo = 'TICKET_PADRE';
            SELECT @nTprob = Valor FROM @c WHERE Campo = 'TICKET_PROBLEMA';
            SELECT @nResol = Valor FROM @c WHERE Campo = 'RESOLUTOR';
            SELECT @nSol = Valor FROM @c WHERE Campo = 'SOLUCION';
            SELECT @nBobs = Valor FROM @c WHERE Campo = 'BITACORA_OBS';
            IF LEN(@nTit) > 200 OR LEN(@nDesc) > 4000 OR LEN(@nImp) > 1000 OR LEN(@nApp) > 120 OR LEN(@nNot) > 80
               OR LEN(@nRuta) > 400 OR LEN(@nUbi) > 200 OR LEN(@nTp) > 400 OR LEN(@nTprob) > 100 OR LEN(@nResol) > 150
               OR LEN(@nSol) > 4000 OR LEN(@nBobs) > 4000
                THROW 51609, N'Un texto excede su largo máximo (título 200, descripción y solución 4000, impacto 1000, aplicación 120...).', 1;
            IF @nApp IS NULL AND EXISTS (SELECT 1 FROM @c WHERE Campo = 'APLICACION')
                THROW 51651, N'Falta la aplicación.', 1;

            DECLARE @nEst varchar(30) = @oEst, @nTip varchar(30) = @oTip, @tSev varchar(30) = NULL, @tCat varchar(30) = NULL;
            SELECT @nEst = UPPER(Valor) FROM @c WHERE Campo = 'ESTADO';
            SELECT @nTip = UPPER(Valor) FROM @c WHERE Campo = 'TIPO';
            SELECT @tSev = UPPER(ISNULL(Valor, '')) FROM @c WHERE Campo = 'SEVERIDAD';
            SELECT @tCat = UPPER(ISNULL(Valor, '')) FROM @c WHERE Campo = 'CATEGORIA';
            IF @nEst IS NULL OR @nEst NOT IN ('ABIERTO', 'EN_ATENCION', 'MITIGADO', 'RESUELTO', 'CERRADO', 'CANCELADO')
               OR (@nEst <> @oEst AND @nEst NOT IN ('ABIERTO', 'MITIGADO', 'RESUELTO', 'CANCELADO'))
               OR @nTip NOT IN ('MASIVO', 'PUNTUAL', 'INFORMATIVO')
                THROW 51653, N'Estado (En curso, En monitoreo, Resuelto o Cancelado) o tipo (Masivo, Puntual, Informativo) inválido.', 1;
            DECLARE @nSev char(4) = @oSev, @nCat smallint = @oCat, @esSeg bit;
            IF @tSev IS NOT NULL
            BEGIN
                SET @nSev = (SELECT Codigo FROM inc.CatSeveridad WHERE Codigo = @tSev AND Activo = 1);
                IF @nSev IS NULL THROW 51622, N'Severidad inválida.', 1;
            END;
            IF @tCat IS NOT NULL
            BEGIN
                SET @nCat = (SELECT IdCategoria FROM inc.CatCategoria WHERE Clave = @tCat AND Activo = 1);
                IF @nCat IS NULL THROW 51623, N'Categoría inválida.', 1;
            END;
            SET @esSeg = (SELECT EsSeguridad FROM inc.CatCategoria WHERE IdCategoria = @nCat);

            DECLARE @tRes nvarchar(max), @hayRes bit = 0, @nRes bit = @oRes;
            SELECT @tRes = Valor, @hayRes = 1 FROM @c WHERE Campo = 'RESTRINGIDO';
            IF @hayRes = 1 AND ISNULL(@tRes, N'') NOT IN (N'0', N'1') THROW 51662, N'Valor inválido para restringido.', 1;
            IF @hayRes = 1 SET @nRes = CONVERT(bit, @tRes);
            IF @esSeg = 1 SET @nRes = 1;
            IF @rol = 'SUPERVISOR' AND @nRes = 1
                THROW 51656, N'Un supervisor no registra incidentes restringidos ni de seguridad: avisa al equipo de Incidentes.', 1;

            DECLARE @tIvr nvarchar(max), @hayIvr bit = 0, @nIvr bit = @oIvr;
            SELECT @tIvr = Valor, @hayIvr = 1 FROM @c WHERE Campo = 'LOCUCION_IVR';
            IF @hayIvr = 1 AND @tIvr NOT IN (N'0', N'1') THROW 51662, N'Valor inválido para locución de IVR.', 1;
            IF @hayIvr = 1 SET @nIvr = CONVERT(bit, @tIvr);

            DECLARE @tSuc nvarchar(max), @haySuc bit = 0, @nSuc int = @oSuc, @tTrel nvarchar(max), @hayTrel bit = 0, @nTrel int = @oTrel;
            SELECT @tSuc = Valor, @haySuc = 1 FROM @c WHERE Campo = 'SUCURSALES';
            SELECT @tTrel = Valor, @hayTrel = 1 FROM @c WHERE Campo = 'TICKETS_RELACIONADOS';
            IF @haySuc = 1 SET @nSuc = TRY_CONVERT(int, @tSuc);
            IF @hayTrel = 1 SET @nTrel = TRY_CONVERT(int, @tTrel);
            IF (@tSuc IS NOT NULL AND @nSuc IS NULL) OR (@tTrel IS NOT NULL AND @nTrel IS NULL)
               OR @nSuc NOT BETWEEN 0 AND 5000 OR @nTrel < 0
                THROW 51654, N'Cantidad de sucursales (0 a 5000) o número de tickets (0 o más) fuera de rango.', 1;

            -- Fechas: segundos en cero, como en el alta.
            DECLARE @f TABLE (Campo varchar(40) NOT NULL PRIMARY KEY, Texto nvarchar(max) NULL, Valor datetime2(0) NULL);
            INSERT @f (Campo, Texto, Valor)
            SELECT Campo, Valor, DATEADD(SECOND, -DATEPART(SECOND, TRY_CONVERT(datetime2(0), Valor, 126)), TRY_CONVERT(datetime2(0), Valor, 126))
            FROM @c WHERE Campo IN ('INICIO', 'FIN', 'OCURRIO', 'AVISO_IM', 'WAR_ROOM');
            IF EXISTS (SELECT 1 FROM @f WHERE Texto IS NOT NULL AND Valor IS NULL)
                THROW 51662, N'Una fecha no tiene el formato esperado.', 1;
            DECLARE @nIni datetime2(0) = @oIni, @nFin datetime2(0) = @oFin, @nOcu datetime2(0) = @oOcu,
                    @nAvi datetime2(0) = @oAvi, @nWr datetime2(0) = @oWr;
            SELECT @nIni = Valor FROM @f WHERE Campo = 'INICIO';
            SELECT @nFin = Valor FROM @f WHERE Campo = 'FIN';
            SELECT @nOcu = Valor FROM @f WHERE Campo = 'OCURRIO';
            SELECT @nAvi = Valor FROM @f WHERE Campo = 'AVISO_IM';
            SELECT @nWr = Valor FROM @f WHERE Campo = 'WAR_ROOM';
            IF @nIni IS NULL AND EXISTS (SELECT 1 FROM @f WHERE Campo = 'INICIO')
                THROW 51652, N'Falta el inicio del impacto.', 1;
            IF @nFin IS NULL AND @nEst = 'RESUELTO'
                THROW 51652, N'Falta el fin del impacto: un incidente resuelto debe tenerlo.', 1;
            IF EXISTS (SELECT 1 FROM @f WHERE Valor > DATEADD(MINUTE, 10, SYSUTCDATETIME()))
                THROW 51627, N'Ninguna fecha u hora puede estar en el futuro.', 1;
            IF @nFin < @nIni THROW 51650, N'El fin del impacto es anterior al inicio.', 1;

            -- Que cambio, en texto (fechas ISO): para la linea de tiempo.
            DECLARE @d TABLE (Orden int NOT NULL, Rotulo nvarchar(40) NOT NULL, Antes nvarchar(max) NULL, Despues nvarchar(max) NULL);
            INSERT @d (Orden, Rotulo, Antes, Despues) VALUES
                (1, N'estado', @oEst, @nEst), (2, N'tipo', @oTip, @nTip), (3, N'severidad', @oSev, @nSev),
                (4, N'categoría', CONVERT(nvarchar(10), @oCat), CONVERT(nvarchar(10), @nCat)),
                (5, N'visibilidad', CONVERT(nvarchar(1), @oRes), CONVERT(nvarchar(1), @nRes)),
                (6, N'título', @oTit, @nTit), (7, N'descripción', @oDesc, @nDesc), (8, N'impacto', @oImp, @nImp),
                (9, N'aplicación', @oApp, @nApp), (10, N'quién notificó', @oNot, @nNot), (11, N'categoría (ruta)', @oRuta, @nRuta),
                (12, N'ubicación', @oUbi, @nUbi), (13, N'sucursales', CONVERT(nvarchar(12), @oSuc), CONVERT(nvarchar(12), @nSuc)),
                (14, N'ticket padre', @oTp, @nTp), (15, N'número de tickets', CONVERT(nvarchar(12), @oTrel), CONVERT(nvarchar(12), @nTrel)),
                (16, N'ticket de problema', @oTprob, @nTprob), (17, N'resolutor', @oResol, @nResol), (18, N'solución', @oSol, @nSol),
                (19, N'locución de IVR', CONVERT(nvarchar(1), @oIvr), CONVERT(nvarchar(1), @nIvr)),
                (20, N'hora en que pasó', CONVERT(nvarchar(19), @oOcu, 126), CONVERT(nvarchar(19), @nOcu, 126)),
                (21, N'aviso al IM', CONVERT(nvarchar(19), @oAvi, 126), CONVERT(nvarchar(19), @nAvi, 126)),
                (22, N'war room', CONVERT(nvarchar(19), @oWr, 126), CONVERT(nvarchar(19), @nWr, 126)),
                (23, N'inicio', CONVERT(nvarchar(19), @oIni, 126), CONVERT(nvarchar(19), @nIni, 126)),
                (24, N'fin', CONVERT(nvarchar(19), @oFin, 126), CONVERT(nvarchar(19), @nFin, 126)),
                (25, N'observaciones de la bitácora', @oBobs, @nBobs);
            DELETE @d WHERE (Antes IS NULL AND Despues IS NULL)
                         OR (Antes COLLATE Latin1_General_BIN2 = Despues COLLATE Latin1_General_BIN2 AND DATALENGTH(Antes) = DATALENGTH(Despues));
            IF NOT EXISTS (SELECT 1 FROM @d) THROW 51608, N'No hay cambios que guardar.', 1;
            DECLARE @detalle nvarchar(2000) = LEFT(N'Editado: ' + (SELECT STRING_AGG(CASE WHEN Orden = 1 THEN N'estado ' + ISNULL(Antes, N'—') + N' → ' + Despues
                                                                                         ELSE Rotulo END, N', ') WITHIN GROUP (ORDER BY Orden) FROM @d), 2000);

            UPDATE inc.Incidente
            SET Titulo = @nTit, Descripcion = @nDesc, Severidad = @nSev, IdCategoria = @nCat, Estado = @nEst, Restringido = @nRes,
                ImpactoNegocio = @nImp, InicioImpactoUtc = @nIni, FinImpactoUtc = @nFin, Tipo = @nTip, QuienNotifico = @nNot,
                Aplicacion = @nApp, CategoriaRuta = @nRuta, Ubicacion = @nUbi, CantidadSucursales = @nSuc, TicketPadre = @nTp,
                TicketsRelacionados = @nTrel, TicketProblema = @nTprob, Resolutor = @nResol, Solucion = @nSol, LocucionIvr = @nIvr,
                OcurrioUtc = @nOcu, AvisoImUtc = @nAvi, WarRoomUtc = @nWr,
                -- "Resueltos 7 dias" cuenta por el fin del impacto, como en el alta.
                ResueltoUtc = CASE WHEN @nEst = 'RESUELTO' THEN @nFin END,
                ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME()
            WHERE IdIncidente = @IdIncidente;
            IF EXISTS (SELECT 1 FROM @c WHERE Campo = 'BITACORA_OBS')
            BEGIN
                UPDATE inc.IncidenteBitacora SET Observaciones = @nBobs, ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME()
                WHERE IdIncidente = @IdIncidente;
                IF @@ROWCOUNT = 0 AND @nBobs IS NOT NULL
                    INSERT inc.IncidenteBitacora (IdIncidente, Observaciones, ModificadoPor) VALUES (@IdIncidente, @nBobs, @a);
            END;
            INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle) VALUES (@IdIncidente, 'ACTUALIZADO', @a, @detalle);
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 7. Editar un registro del Excel (crit.Incidente) ----------
   Solo COORDINADOR / ADMIN. Escribe en crit en su lugar y deja cada campo
   cambiado en inc.HistoricoCambio en la misma transaccion. @Version es la
   huella que vio quien edita (inc.tvf_HistoricoVersion): si otro cambio el
   registro (o el cargador lo rescribio), 51607.
   Columnas que deriva el cargador: DuracionMin se recalcula; TiendaNumero /
   TiendaNombre se vacian al cambiar la tienda (la lista muestra la tienda
   escrita); TicketPadreCodigo toma el ticket nuevo si cabe (30); Anio y Mes
   siguen a la fecha de inicio (Mes vacio: la descarga lo calcula). Fechas
   sin zona, como estan en el Excel. */
CREATE PROCEDURE inc.usp_Historico_Editar
    @Actor        nvarchar(4000),
    @IncidenteId  int,
    @Version      varbinary(32),
    @Cambios      inc.CampoValorTipo READONLY,
    @VersionNueva varbinary(32) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @VersionNueva = NULL;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@a) WHERE Rol IN ('COORDINADOR', 'ADMIN'))
        THROW 51601, N'Solo un Incident manager puede editar el histórico.', 1;
    IF NOT EXISTS (SELECT 1 FROM crit.Parametro WHERE Clave = 'CargaExcelCerrada' AND LTRIM(RTRIM(Valor)) = N'1')
        THROW 51663, N'La carga del Excel sigue abierta: una recarga borraría lo editado. Pide que se cierre antes de editar el histórico.', 1;

    DECLARE @c TABLE (Campo varchar(40) NOT NULL PRIMARY KEY, Valor nvarchar(max) NULL);
    INSERT @c (Campo, Valor) SELECT UPPER(LTRIM(RTRIM(Campo))), NULLIF(LTRIM(RTRIM(Valor)), N'') FROM @Cambios;
    IF NOT EXISTS (SELECT 1 FROM @c) THROW 51608, N'No hay cambios que guardar.', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE Campo NOT IN ('TIPO', 'NOTIFICO', 'HORA_INCIDENTE', 'HORA_AVISO', 'HORA_WR', 'INICIO', 'FIN',
                                                    'TIENDA', 'SUCURSALES', 'TICKET_PADRE', 'TICKETS_RELACIONADOS', 'TICKET_PROBLEMA',
                                                    'SEVERIDAD', 'ESTADO', 'RESOLUTOR', 'APLICACION', 'CATEGORIA', 'DESCRIPCION',
                                                    'SOLUCION', 'LOCUCION_IVR', 'OBSERVACIONES'))
        THROW 51661, N'Se recibió un campo que no se puede editar.', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE Campo = 'ESTADO' AND (Valor IS NULL OR UPPER(Valor) NOT IN (N'EN CURSO', N'EN MONITOREO', N'RESUELTO', N'CANCELADO', N'PENDIENTE')))
        THROW 51653, N'Estado inválido: En curso, En monitoreo, Resuelto, Cancelado o Pendiente.', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE Campo IN ('TIPO', 'SEVERIDAD', 'LOCUCION_IVR') AND LEN(Valor) > 50)
       OR EXISTS (SELECT 1 FROM @c WHERE Campo IN ('NOTIFICO', 'TIENDA', 'TICKET_PROBLEMA', 'RESOLUTOR', 'APLICACION') AND LEN(Valor) > 200)
       OR EXISTS (SELECT 1 FROM @c WHERE Campo IN ('TICKET_PADRE', 'TICKETS_RELACIONADOS', 'CATEGORIA') AND LEN(Valor) > 400)
       OR EXISTS (SELECT 1 FROM @c WHERE Campo IN ('DESCRIPCION', 'SOLUCION', 'OBSERVACIONES') AND LEN(Valor) > 8000)
        THROW 51609, N'Un texto excede su largo máximo (tipo y severidad 50, tienda y aplicación 200, categoría y tickets 400, textos 8000).', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE Campo IN ('HORA_INCIDENTE', 'HORA_AVISO', 'HORA_WR') AND Valor IS NOT NULL AND TRY_CONVERT(time(0), Valor) IS NULL)
       OR EXISTS (SELECT 1 FROM @c WHERE Campo IN ('INICIO', 'FIN') AND Valor IS NOT NULL AND TRY_CONVERT(datetime2(0), Valor, 126) IS NULL)
        THROW 51662, N'Una fecha u hora no tiene el formato esperado.', 1;
    IF EXISTS (SELECT 1 FROM @c WHERE Campo = 'SUCURSALES' AND Valor IS NOT NULL AND ISNULL(TRY_CONVERT(int, Valor), -1) NOT BETWEEN 0 AND 5000)
        THROW 51654, N'Cantidad de sucursales fuera de rango (0 a 5000).', 1;

    BEGIN TRY
        BEGIN TRAN;
            DECLARE @hay bit = 0, @ver varbinary(32);
            SELECT @hay = 1 FROM crit.Incidente WITH (UPDLOCK, HOLDLOCK) WHERE IncidenteId = @IncidenteId AND Anulado = 0;
            IF @hay = 0 THROW 51620, N'El registro no existe.', 1;
            SELECT @ver = Version FROM inc.tvf_HistoricoVersion(@IncidenteId);
            IF @Version IS NULL OR @ver <> @Version
                THROW 51607, N'Otro usuario cambió este registro: recarga el detalle.', 1;

            -- Antes y despues de cada campo, en texto (horas hh:mm:ss, fechas ISO).
            DECLARE @d TABLE (Campo varchar(30) NOT NULL PRIMARY KEY, Antes nvarchar(max) NULL, Despues nvarchar(max) NULL);
            INSERT @d (Campo, Antes, Despues)
            SELECT x.Campo, x.Antes,
                   CASE WHEN x.Campo IN ('HORA_INCIDENTE', 'HORA_AVISO', 'HORA_WR') THEN CONVERT(nvarchar(8), TRY_CONVERT(time(0), c.Valor), 108)
                        WHEN x.Campo IN ('INICIO', 'FIN') THEN CONVERT(nvarchar(19), TRY_CONVERT(datetime2(0), c.Valor, 126), 126)
                        WHEN x.Campo = 'SUCURSALES' THEN CONVERT(nvarchar(12), TRY_CONVERT(int, c.Valor))
                        ELSE c.Valor END
            FROM crit.Incidente AS i
            CROSS APPLY (VALUES ('TIPO', i.Tipo), ('NOTIFICO', i.QuienNotifico),
                                ('HORA_INCIDENTE', CONVERT(nvarchar(8), i.HoraIncidente, 108)), ('HORA_AVISO', CONVERT(nvarchar(8), i.HoraAvisoIM, 108)),
                                ('HORA_WR', CONVERT(nvarchar(8), i.HoraWR, 108)), ('INICIO', CONVERT(nvarchar(19), i.FechaInicio, 126)),
                                ('FIN', CONVERT(nvarchar(19), i.FechaFin, 126)), ('TIENDA', i.Tienda),
                                ('SUCURSALES', CONVERT(nvarchar(12), i.CantidadSucursales)), ('TICKET_PADRE', i.TicketPadre),
                                ('TICKETS_RELACIONADOS', i.TicketsRelacionados), ('TICKET_PROBLEMA', i.TicketProblema),
                                ('SEVERIDAD', i.Severidad), ('ESTADO', i.Estado), ('RESOLUTOR', i.Resolutor), ('APLICACION', i.Aplicacion),
                                ('CATEGORIA', i.Categoria), ('DESCRIPCION', i.Descripcion), ('SOLUCION', i.Solucion),
                                ('LOCUCION_IVR', i.LocucionIVR), ('OBSERVACIONES', i.Observaciones)) AS x (Campo, Antes)
            JOIN @c AS c ON c.Campo = x.Campo
            WHERE i.IncidenteId = @IncidenteId AND i.Anulado = 0;
            DELETE @d WHERE (Antes IS NULL AND Despues IS NULL)
                         OR (Antes COLLATE Latin1_General_BIN2 = Despues COLLATE Latin1_General_BIN2 AND DATALENGTH(Antes) = DATALENGTH(Despues));
            IF NOT EXISTS (SELECT 1 FROM @d) THROW 51608, N'No hay cambios que guardar.', 1;

            DECLARE @ini datetime2(0), @fin datetime2(0);
            SELECT @ini = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'INICIO') THEN (SELECT TRY_CONVERT(datetime2(0), Despues, 126) FROM @d WHERE Campo = 'INICIO') ELSE i.FechaInicio END,
                   @fin = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'FIN') THEN (SELECT TRY_CONVERT(datetime2(0), Despues, 126) FROM @d WHERE Campo = 'FIN') ELSE i.FechaFin END
            FROM crit.Incidente AS i WHERE i.IncidenteId = @IncidenteId;
            IF @fin < @ini THROW 51650, N'La fecha fin es anterior a la fecha inicio.', 1;

            UPDATE i
            SET Tipo = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'TIPO') THEN (SELECT Despues FROM @d WHERE Campo = 'TIPO') ELSE i.Tipo END,
                QuienNotifico = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'NOTIFICO') THEN (SELECT Despues FROM @d WHERE Campo = 'NOTIFICO') ELSE i.QuienNotifico END,
                HoraIncidente = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'HORA_INCIDENTE') THEN (SELECT CONVERT(time(0), Despues) FROM @d WHERE Campo = 'HORA_INCIDENTE') ELSE i.HoraIncidente END,
                HoraAvisoIM = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'HORA_AVISO') THEN (SELECT CONVERT(time(0), Despues) FROM @d WHERE Campo = 'HORA_AVISO') ELSE i.HoraAvisoIM END,
                HoraWR = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'HORA_WR') THEN (SELECT CONVERT(time(0), Despues) FROM @d WHERE Campo = 'HORA_WR') ELSE i.HoraWR END,
                FechaInicio = @ini,
                FechaFin = @fin,
                DuracionMin = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo IN ('INICIO', 'FIN')) THEN DATEDIFF(MINUTE, @ini, @fin) ELSE i.DuracionMin END,
                Anio = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'INICIO') THEN CONVERT(smallint, YEAR(@ini)) ELSE i.Anio END,
                Mes = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'INICIO') THEN NULL ELSE i.Mes END,
                Tienda = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'TIENDA') THEN (SELECT Despues FROM @d WHERE Campo = 'TIENDA') ELSE i.Tienda END,
                TiendaNumero = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'TIENDA') THEN NULL ELSE i.TiendaNumero END,
                TiendaNombre = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'TIENDA') THEN NULL ELSE i.TiendaNombre END,
                CantidadSucursales = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'SUCURSALES') THEN (SELECT CONVERT(int, Despues) FROM @d WHERE Campo = 'SUCURSALES') ELSE i.CantidadSucursales END,
                TicketPadre = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'TICKET_PADRE') THEN (SELECT Despues FROM @d WHERE Campo = 'TICKET_PADRE') ELSE i.TicketPadre END,
                TicketPadreCodigo = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'TICKET_PADRE')
                                         THEN (SELECT CASE WHEN LEN(Despues) <= 30 THEN Despues END FROM @d WHERE Campo = 'TICKET_PADRE') ELSE i.TicketPadreCodigo END,
                TicketsRelacionados = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'TICKETS_RELACIONADOS') THEN (SELECT Despues FROM @d WHERE Campo = 'TICKETS_RELACIONADOS') ELSE i.TicketsRelacionados END,
                TicketProblema = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'TICKET_PROBLEMA') THEN (SELECT Despues FROM @d WHERE Campo = 'TICKET_PROBLEMA') ELSE i.TicketProblema END,
                Severidad = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'SEVERIDAD') THEN (SELECT Despues FROM @d WHERE Campo = 'SEVERIDAD') ELSE i.Severidad END,
                Estado = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'ESTADO') THEN (SELECT Despues FROM @d WHERE Campo = 'ESTADO') ELSE i.Estado END,
                Resolutor = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'RESOLUTOR') THEN (SELECT Despues FROM @d WHERE Campo = 'RESOLUTOR') ELSE i.Resolutor END,
                Aplicacion = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'APLICACION') THEN (SELECT Despues FROM @d WHERE Campo = 'APLICACION') ELSE i.Aplicacion END,
                Categoria = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'CATEGORIA') THEN (SELECT Despues FROM @d WHERE Campo = 'CATEGORIA') ELSE i.Categoria END,
                Descripcion = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'DESCRIPCION') THEN (SELECT Despues FROM @d WHERE Campo = 'DESCRIPCION') ELSE i.Descripcion END,
                Solucion = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'SOLUCION') THEN (SELECT Despues FROM @d WHERE Campo = 'SOLUCION') ELSE i.Solucion END,
                LocucionIVR = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'LOCUCION_IVR') THEN (SELECT Despues FROM @d WHERE Campo = 'LOCUCION_IVR') ELSE i.LocucionIVR END,
                Observaciones = CASE WHEN EXISTS (SELECT 1 FROM @d WHERE Campo = 'OBSERVACIONES') THEN (SELECT Despues FROM @d WHERE Campo = 'OBSERVACIONES') ELSE i.Observaciones END
            FROM crit.Incidente AS i
            WHERE i.IncidenteId = @IncidenteId AND i.Anulado = 0;

            INSERT inc.HistoricoCambio (IncidenteId, Hoja, Fila, Campo, Antes, Despues, Actor)
            SELECT @IncidenteId, i.Hoja, i.Fila, d.Campo, d.Antes, d.Despues, @a
            FROM @d AS d CROSS JOIN crit.Incidente AS i WHERE i.IncidenteId = @IncidenteId;
            SELECT @VersionNueva = Version FROM inc.tvf_HistoricoVersion(@IncidenteId);
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @VersionNueva = NULL;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 8. "Notificado / Enterado" de la bitacora ----------
   @Origen SITIO = inc.Incidente, EXCEL = crit.Incidente. Marcar: COORDINADOR
   o ADMIN. Quitar la marca: solo ADMIN (51660). Repetir el mismo valor no
   cambia nada ni deja rastro. Cada cambio queda en la linea de tiempo
   (SITIO) o en inc.HistoricoCambio (EXCEL). */
CREATE PROCEDURE inc.usp_Bitacora_Notificar
    @Actor      nvarchar(4000),
    @Origen     varchar(10),
    @Id         int,
    @Notificado bit
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor))), @rol varchar(12), @ve bit;
    SELECT @rol = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rol IS NULL OR @rol NOT IN ('COORDINADOR', 'ADMIN')
        THROW 51601, N'Solo un Incident manager marca la bitácora.', 1;
    IF @Notificado IS NULL OR @Origen IS NULL OR @Origen NOT IN ('SITIO', 'EXCEL')
        THROW 51662, N'Falta el origen del registro o el valor de la marca.', 1;
    IF @Notificado = 0 AND @rol <> 'ADMIN'
        THROW 51660, N'Una vez marcada como notificada, solo un administrador puede quitar la marca.', 1;

    BEGIN TRY
        BEGIN TRAN;
            DECLARE @antes bit;
            IF @Origen = 'SITIO'
            BEGIN
                IF NOT EXISTS (SELECT 1 FROM inc.Incidente WITH (UPDLOCK, HOLDLOCK) WHERE IdIncidente = @Id AND (Restringido = 0 OR @ve = 1))
                    THROW 51620, N'El incidente no existe.', 1;
                SELECT @antes = Notificado FROM inc.IncidenteBitacora WITH (UPDLOCK, HOLDLOCK) WHERE IdIncidente = @Id;
                IF ISNULL(@antes, 0) <> @Notificado
                BEGIN
                    IF @antes IS NULL
                        INSERT inc.IncidenteBitacora (IdIncidente, ModificadoPor, Notificado, NotificadoPor, NotificadoUtc)
                        VALUES (@Id, @a, @Notificado, @a, SYSUTCDATETIME());
                    ELSE
                        UPDATE inc.IncidenteBitacora
                        SET Notificado = @Notificado, NotificadoPor = @a, NotificadoUtc = SYSUTCDATETIME(),
                            ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME()
                        WHERE IdIncidente = @Id;
                    INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle)
                    VALUES (@Id, 'ACTUALIZADO', @a, CASE WHEN @Notificado = 1 THEN N'Bitácora: notificado / enterado'
                                                         ELSE N'Bitácora: se quitó la marca de notificado' END);
                END;
            END
            ELSE
            BEGIN
                IF NOT EXISTS (SELECT 1 FROM crit.Parametro WHERE Clave = 'CargaExcelCerrada' AND LTRIM(RTRIM(Valor)) = N'1')
                    THROW 51663, N'La carga del Excel sigue abierta: una recarga borraría la marca. Pide que se cierre antes de marcar el histórico.', 1;
                IF NOT EXISTS (SELECT 1 FROM crit.Incidente WITH (UPDLOCK, HOLDLOCK) WHERE IncidenteId = @Id AND Anulado = 0)
                    THROW 51620, N'El registro no existe.', 1;
                -- La marca es BitacoraIM = 'Notificado'. Al marcar, el valor del libro
                -- queda en Antes; al quitarla vuelve ese valor (el de la ultima marca).
                DECLARE @textoAntes nvarchar(200) = (SELECT BitacoraIM FROM crit.Incidente WHERE IncidenteId = @Id);
                SET @antes = CASE WHEN LTRIM(RTRIM(@textoAntes)) = N'Notificado' THEN 1 ELSE 0 END;
                IF @antes <> @Notificado
                BEGIN
                    DECLARE @textoNuevo nvarchar(200) = N'Notificado';
                    IF @Notificado = 0
                        SET @textoNuevo = (SELECT TOP (1) Antes FROM inc.HistoricoCambio
                                           WHERE IncidenteId = @Id AND Campo = 'NOTIFICADO' AND Despues = N'Notificado'
                                           ORDER BY IdCambio DESC);
                    UPDATE crit.Incidente SET BitacoraIM = @textoNuevo WHERE IncidenteId = @Id;
                    INSERT inc.HistoricoCambio (IncidenteId, Hoja, Fila, Campo, Antes, Despues, Actor)
                    SELECT @Id, Hoja, Fila, 'NOTIFICADO', @textoAntes, @textoNuevo, @a
                    FROM crit.Incidente WHERE IncidenteId = @Id;
                END;
            END;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 9. Lista unica: estados nuevos y "Editado" ---------- */
ALTER PROCEDURE inc.usp_Historico_Listar
    @Actor  nvarchar(4000),
    @Desde  date,
    @Hasta  date,
    @Texto  nvarchar(4000) = NULL,
    @Maximo int = 500,
    @Pagina int = NULL,
    -- Filtros de la pagina (sql/60). Vacios = sin filtro; el sitio de antes
    -- no los manda.
    @Severidades  inc.ValorTipo READONLY,
    @Estados      inc.ValorTipo READONLY,
    @Tipos        inc.ValorTipo READONLY,
    @Aplicaciones inc.ValorTipo READONLY,
    -- sql/62: minutos de la hora de Mexico respecto de UTC (-360). Con el,
    -- tambien los incidentes capturados en el sitio; sin el (sitio de
    -- antes), solo el Excel, como hasta sql/61.
    @OffsetMin    int = NULL,
    -- sql/63: NULL = todo; INCIDENTES = Excel y lo del equipo; SUPERVISOR =
    -- solo lo de supervisores.
    @TipoRegistro varchar(12) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor))), @rol varchar(12), @ve bit;
    SELECT @rol = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rol IS NULL
        THROW 51601, N'Tu cuenta no tiene un rol activo en Gestion de incidentes.', 1;
    IF @Desde IS NULL OR @Hasta IS NULL OR @Hasta <= @Desde OR DATEDIFF(DAY, @Desde, @Hasta) > 400
        THROW 51640, N'Periodo invalido: inicio y fin, fin despues del inicio, como mucho 400 dias.', 1;
    DECLARE @t nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Texto)), N'');
    IF LEN(@t) > 100 THROW 51641, N'El texto de busqueda pasa de 100 caracteres.', 1;
    IF @Pagina < 1 THROW 51642, N'Pagina invalida: la primera es la 1.', 1;
    -- El texto es literal: % _ [ no son comodines.
    DECLARE @patron nvarchar(4000) = N'%' + REPLACE(REPLACE(REPLACE(@t, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]') + N'%';
    IF (SELECT COUNT(*) FROM @Severidades) > 200 OR (SELECT COUNT(*) FROM @Estados) > 200
       OR (SELECT COUNT(*) FROM @Tipos) > 200 OR (SELECT COUNT(*) FROM @Aplicaciones) > 200
        THROW 51644, N'Demasiados valores en un filtro (maximo 200).', 1;
    IF @OffsetMin NOT BETWEEN -840 AND 840
        THROW 51646, N'Desfase horario invalido (minutos, de -840 a 840).', 1;
    IF @TipoRegistro NOT IN ('INCIDENTES', 'SUPERVISOR')
        THROW 51657, N'Tipo de registro invalido: INCIDENTES o SUPERVISOR.', 1;
    -- Texto del Excel: se compara sin espacios a los lados ni mayusculas.
    DECLARE @fs bit = CASE WHEN EXISTS (SELECT 1 FROM @Severidades) THEN 1 ELSE 0 END;
    DECLARE @fe bit = CASE WHEN EXISTS (SELECT 1 FROM @Estados) THEN 1 ELSE 0 END;
    DECLARE @ft bit = CASE WHEN EXISTS (SELECT 1 FROM @Tipos) THEN 1 ELSE 0 END;
    DECLARE @fa bit = CASE WHEN EXISTS (SELECT 1 FROM @Aplicaciones) THEN 1 ELSE 0 END;

    -- CONVERT: en QA crit.Incidente.IncidenteId es IDENTITY y SELECT INTO
    -- copiaria esa propiedad a #filtro; el INSERT de los capturados de abajo
    -- fallaria entonces con 544.
    SELECT IncidenteId = CONVERT(int, i.IncidenteId), i.FechaInicio, i.FechaFin, i.DuracionMin, i.Tipo, i.Severidad, i.Prioridad, i.Estado,
           i.Tienda, i.TiendaNumero, i.TiendaNombre, i.CantidadSucursales, i.Aplicacion, i.Categoria,
           TicketPadreCodigo = CONVERT(nvarchar(400), i.TicketPadreCodigo), i.Resolutor, i.Alcance, i.Nivel2, i.Nivel3,
           i.Fuente, i.Hoja, i.Fila,
           Captura = CONVERT(bit, 0), Folio = CONVERT(varchar(14), NULL), Titulo = CONVERT(nvarchar(200), NULL),
           Restringido = CONVERT(bit, 0), TipoRegistro = CONVERT(varchar(12), 'INCIDENTES')
    INTO #filtro
    FROM crit.Incidente AS i
    WHERE i.Anulado = 0
      AND ISNULL(@TipoRegistro, 'INCIDENTES') = 'INCIDENTES'
      AND i.FechaInicio >= @Desde AND i.FechaInicio < @Hasta
      AND (@t IS NULL
           OR i.Tienda LIKE @patron OR i.TiendaNombre LIKE @patron OR i.TicketPadreCodigo LIKE @patron
           OR i.Aplicacion LIKE @patron OR i.Categoria LIKE @patron OR i.Tipo LIKE @patron)
      AND (@fs = 0 OR UPPER(LTRIM(RTRIM(i.Severidad))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Severidades))
      AND (@fe = 0 OR UPPER(LTRIM(RTRIM(i.Estado))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Estados))
      AND (@ft = 0 OR UPPER(LTRIM(RTRIM(i.Tipo))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Tipos))
      AND (@fa = 0 OR UPPER(LTRIM(RTRIM(i.Aplicacion))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Aplicaciones));
    DECLARE @total int = @@ROWCOUNT;

    -- Capturados en el sitio (sql/62), visibles como en usp_Incidente_Listar.
    -- #cap: los del periodo, antes de texto y filtros (de ahi las opciones).
    SELECT i.IdIncidente, i.Folio, i.Titulo, i.Restringido, i.TipoRegistro, i.DuracionMin, i.CantidadSucursales, i.Ubicacion,
           i.Aplicacion, i.CategoriaRuta, i.TicketPadre, i.Resolutor, m.Ini, m.Fin, m.Tipo, m.Severidad, m.Estado
    INTO #cap
    FROM inc.Incidente AS i
    CROSS APPLY (SELECT Ini = DATEADD(MINUTE, @OffsetMin, ISNULL(i.InicioImpactoUtc, i.CreadoUtc)),
                 Fin = DATEADD(MINUTE, @OffsetMin, i.FinImpactoUtc),
                 Tipo = CONVERT(nvarchar(60), CASE i.Tipo WHEN 'MASIVO' THEN N'Masivo' WHEN 'PUNTUAL' THEN N'Puntual'
                                                          WHEN 'INFORMATIVO' THEN N'Informativo' END),
                 Severidad = CONVERT(nvarchar(60), N'S' + RIGHT(i.Severidad, 1)),
                 -- sql/69: los rotulos del formulario.
                 Estado = CONVERT(nvarchar(60), CASE WHEN i.Estado IN ('RESUELTO', 'CERRADO') THEN N'Resuelto'
                                                     WHEN i.Estado = 'CANCELADO' THEN N'Cancelado'
                                                     WHEN i.Estado = 'MITIGADO' THEN N'En monitoreo' ELSE N'En curso' END)) AS m
    WHERE @OffsetMin IS NOT NULL
      AND (i.Restringido = 0 OR @ve = 1
             OR (@rol <> 'SUPERVISOR'
                 AND (i.CreadoPor = @a
                      OR EXISTS (SELECT 1 FROM inc.IncidenteParticipante AS p
                                 WHERE p.IdIncidente = i.IdIncidente AND p.Usuario = @a AND p.RetiradoUtc IS NULL))))
      AND m.Ini >= @Desde AND m.Ini < @Hasta;
    INSERT #filtro (IncidenteId, FechaInicio, FechaFin, DuracionMin, Tipo, Severidad, Estado, Tienda, CantidadSucursales,
                    Aplicacion, Categoria, TicketPadreCodigo, Resolutor, Fuente, Captura, Folio, Titulo, Restringido, TipoRegistro)
    SELECT c.IdIncidente, c.Ini, c.Fin, c.DuracionMin, c.Tipo, c.Severidad, c.Estado, c.Ubicacion, c.CantidadSucursales,
           c.Aplicacion, c.CategoriaRuta, c.TicketPadre, c.Resolutor, 'SITIO', 1, c.Folio, c.Titulo, c.Restringido, c.TipoRegistro
    FROM #cap AS c
    WHERE (@TipoRegistro IS NULL OR c.TipoRegistro = @TipoRegistro)
      AND (@t IS NULL
           OR c.Folio LIKE @patron OR c.Titulo LIKE @patron OR c.Ubicacion LIKE @patron OR c.TicketPadre LIKE @patron
           OR c.Aplicacion LIKE @patron OR c.CategoriaRuta LIKE @patron OR c.Tipo LIKE @patron)
      AND (@fs = 0 OR UPPER(c.Severidad) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Severidades))
      AND (@fe = 0 OR UPPER(c.Estado) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Estados))
      AND (@ft = 0 OR UPPER(c.Tipo) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Tipos))
      AND (@fa = 0 OR UPPER(LTRIM(RTRIM(c.Aplicacion))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Aplicaciones));
    SET @total = @total + @@ROWCOUNT;
    DECLARE @sinFecha int = (SELECT COUNT(*) FROM crit.Incidente WHERE Anulado = 0 AND FechaInicio IS NULL);

    -- Sin @Pagina: el contrato de sql/52, para el sitio anterior a esta migracion.
    IF @Pagina IS NULL
    BEGIN
        DECLARE @max int = CASE WHEN @Maximo BETWEEN 1 AND 500 THEN @Maximo ELSE 500 END;
        SELECT TOP (@max) f.IncidenteId, f.FechaInicio, f.FechaFin, f.DuracionMin, f.Tipo, f.Severidad, f.Prioridad, f.Estado,
               f.Tienda, f.TiendaNumero, f.TiendaNombre, f.CantidadSucursales, f.Aplicacion, f.Categoria,
               f.TicketPadreCodigo, f.Resolutor, f.Alcance, f.Nivel2, f.Nivel3, f.Fuente,
               TicketsMA = (SELECT COUNT(*) FROM crit.TicketMA AS t WHERE t.IncidenteId = f.IncidenteId)
        FROM #filtro AS f
        ORDER BY f.FechaInicio DESC, f.Captura DESC, f.IncidenteId DESC, f.Hoja, f.Fila;
        SELECT Total = @total, Maximo = @max, SinFecha = @sinFecha;
        RETURN;
    END;

    -- Tamaño fijo: el sitio no lo elige. Una pagina pedida despues de la
    -- ultima (los datos o el filtro cambiaron) devuelve la ultima.
    DECLARE @porPagina int = 100;
    DECLARE @paginas int = (@total + @porPagina - 1) / @porPagina;
    DECLARE @pag int = CASE WHEN @paginas = 0 THEN 1 WHEN @Pagina > @paginas THEN @paginas ELSE @Pagina END;
    -- TicketsMA solo para las filas de la pagina. Editado (sql/69): un
    -- registro del Excel que se cambio desde el sitio; marcar notificado no
    -- cuenta.
    SELECT f.IncidenteId, f.FechaInicio, f.FechaFin, f.DuracionMin, f.Tipo, f.Severidad, f.Prioridad, f.Estado,
           f.Tienda, f.TiendaNumero, f.TiendaNombre, f.CantidadSucursales, f.Aplicacion, f.Categoria,
           f.TicketPadreCodigo, f.Resolutor, f.Alcance, f.Nivel2, f.Nivel3, f.Fuente,
           TicketsMA = CASE WHEN f.Captura = 0 THEN (SELECT COUNT(*) FROM crit.TicketMA AS t WHERE t.IncidenteId = f.IncidenteId) END,
           f.Captura, f.Folio, f.Titulo, f.Restringido, f.TipoRegistro,
           Editado = CONVERT(bit, CASE WHEN f.Captura = 0 AND EXISTS (SELECT 1 FROM inc.HistoricoCambio AS h WHERE h.IncidenteId = f.IncidenteId AND h.Campo <> 'NOTIFICADO')
                                       THEN 1 ELSE 0 END)
    FROM #filtro AS f
    ORDER BY f.FechaInicio DESC, f.Captura DESC, f.IncidenteId DESC, f.Hoja, f.Fila
    OFFSET (@pag - 1) * @porPagina ROWS FETCH NEXT @porPagina ROWS ONLY;
    SELECT Total = @total, Pagina = @pag, Paginas = @paginas, PorPagina = @porPagina, SinFecha = @sinFecha;
    -- Tercer resultado (sql/60): los valores que hay en el periodo, para
    -- armar los filtros. No depende de los demas filtros ni del texto, para
    -- que las opciones no desaparezcan al elegir una. Hasta 200 por campo,
    -- los mas usados primero.
    WITH b AS (
        SELECT Severidad = LTRIM(RTRIM(Severidad)), Estado = LTRIM(RTRIM(Estado)),
               Tipo = LTRIM(RTRIM(Tipo)), Aplicacion = LTRIM(RTRIM(Aplicacion))
        FROM crit.Incidente
        WHERE Anulado = 0 AND FechaInicio >= @Desde AND FechaInicio < @Hasta
        UNION ALL
        SELECT Severidad, Estado, Tipo, LTRIM(RTRIM(Aplicacion)) FROM #cap),
    v AS (
        SELECT Campo = 'SEVERIDAD', Valor = CONVERT(nvarchar(200), Severidad) FROM b
        UNION ALL SELECT 'ESTADO', CONVERT(nvarchar(200), Estado) FROM b
        UNION ALL SELECT 'TIPO', CONVERT(nvarchar(200), Tipo) FROM b
        UNION ALL SELECT 'APLICACION', CONVERT(nvarchar(200), Aplicacion) FROM b),
    -- Cada escritura exacta (binaria), para mostrar la mas usada de las que
    -- son el mismo valor sin mayusculas ("Resuelto" y no " resuelto").
    e AS (
        SELECT Campo, Valor = Valor COLLATE Latin1_General_BIN2, M = COUNT(*)
        FROM v
        WHERE Valor <> N''
        GROUP BY Campo, Valor COLLATE Latin1_General_BIN2),
    g AS (
        SELECT Campo, Valor, N = SUM(M) OVER (PARTITION BY Campo, UPPER(Valor)),
               Rotulo = ROW_NUMBER() OVER (PARTITION BY Campo, UPPER(Valor) ORDER BY M DESC, Valor)
        FROM e),
    o AS (
        SELECT Campo, Valor, N, Orden = ROW_NUMBER() OVER (PARTITION BY Campo ORDER BY N DESC, Valor)
        FROM g WHERE Rotulo = 1)
    SELECT Campo, Valor, N FROM o WHERE Orden <= 200 ORDER BY Campo, Orden;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 10. Descarga: estados nuevos; Notificado en lugar de Bitacora IM ---------- */
ALTER PROCEDURE inc.usp_Historico_Exportar
    @Actor        nvarchar(4000),
    @Desde        date,
    @Hasta        date,
    @Texto        nvarchar(4000) = NULL,
    @Severidades  inc.ValorTipo READONLY,
    @Estados      inc.ValorTipo READONLY,
    @Tipos        inc.ValorTipo READONLY,
    @Aplicaciones inc.ValorTipo READONLY,
    -- sql/62: minutos de la hora de Mexico respecto de UTC (-360). Con el,
    -- tambien los incidentes capturados en el sitio; sin el (sitio de
    -- antes), solo el Excel, como hasta sql/61.
    @OffsetMin    int = NULL,
    -- sql/63: NULL = todo; INCIDENTES = Excel y lo del equipo; SUPERVISOR =
    -- solo lo de supervisores.
    @TipoRegistro varchar(12) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor))), @rol varchar(12), @ve bit;
    SELECT @rol = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rol IS NULL
        THROW 51601, N'Tu cuenta no tiene un rol activo en Gestion de incidentes.', 1;
    -- Mismas reglas y filtros que usp_Historico_Listar (sql/57 y sql/60):
    -- el Excel trae lo mismo que la tabla, sin paginar.
    IF @Desde IS NULL OR @Hasta IS NULL OR @Hasta <= @Desde OR DATEDIFF(DAY, @Desde, @Hasta) > 400
        THROW 51640, N'Periodo invalido: inicio y fin, fin despues del inicio, como mucho 400 dias.', 1;
    DECLARE @t nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Texto)), N'');
    IF LEN(@t) > 100 THROW 51641, N'El texto de busqueda pasa de 100 caracteres.', 1;
    DECLARE @patron nvarchar(4000) = N'%' + REPLACE(REPLACE(REPLACE(@t, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]') + N'%';
    IF (SELECT COUNT(*) FROM @Severidades) > 200 OR (SELECT COUNT(*) FROM @Estados) > 200
       OR (SELECT COUNT(*) FROM @Tipos) > 200 OR (SELECT COUNT(*) FROM @Aplicaciones) > 200
        THROW 51644, N'Demasiados valores en un filtro (maximo 200).', 1;
    IF @OffsetMin NOT BETWEEN -840 AND 840
        THROW 51646, N'Desfase horario invalido (minutos, de -840 a 840).', 1;
    IF @TipoRegistro NOT IN ('INCIDENTES', 'SUPERVISOR')
        THROW 51657, N'Tipo de registro invalido: INCIDENTES o SUPERVISOR.', 1;
    DECLARE @fs bit = CASE WHEN EXISTS (SELECT 1 FROM @Severidades) THEN 1 ELSE 0 END;
    DECLARE @fe bit = CASE WHEN EXISTS (SELECT 1 FROM @Estados) THEN 1 ELSE 0 END;
    DECLARE @ft bit = CASE WHEN EXISTS (SELECT 1 FROM @Tipos) THEN 1 ELSE 0 END;
    DECLARE @fa bit = CASE WHEN EXISTS (SELECT 1 FROM @Aplicaciones) THEN 1 ELSE 0 END;

    SELECT i.IncidenteId
    INTO #ids
    FROM crit.Incidente AS i
    WHERE i.Anulado = 0
      AND ISNULL(@TipoRegistro, 'INCIDENTES') = 'INCIDENTES'
      AND i.FechaInicio >= @Desde AND i.FechaInicio < @Hasta
      AND (@t IS NULL
           OR i.Tienda LIKE @patron OR i.TiendaNombre LIKE @patron OR i.TicketPadreCodigo LIKE @patron
           OR i.Aplicacion LIKE @patron OR i.Categoria LIKE @patron OR i.Tipo LIKE @patron)
      AND (@fs = 0 OR UPPER(LTRIM(RTRIM(i.Severidad))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Severidades))
      AND (@fe = 0 OR UPPER(LTRIM(RTRIM(i.Estado))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Estados))
      AND (@ft = 0 OR UPPER(LTRIM(RTRIM(i.Tipo))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Tipos))
      AND (@fa = 0 OR UPPER(LTRIM(RTRIM(i.Aplicacion))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Aplicaciones));
    DECLARE @n int = @@ROWCOUNT;

    -- Capturados en el sitio (sql/62): mismas reglas que en la lista, con
    -- las columnas de la hoja. IM = quien lo registro (su nombre si esta en
    -- el directorio).
    SELECT c.*
    INTO #cap
    FROM (SELECT i.IdIncidente, i.Folio, i.Titulo, i.TipoRegistro, i.Ubicacion, i.TicketPadre, i.Aplicacion, i.CategoriaRuta,
                 i.QuienNotifico, i.DuracionMin, i.CantidadSucursales, i.Resolutor, i.Descripcion, i.Solucion,
                 i.TicketProblema, i.OtroTicket,
                 TicketsRelacionados = CONVERT(nvarchar(400), i.TicketsRelacionados),
                 LocucionIVR = CASE i.LocucionIvr WHEN 1 THEN N'Sí' WHEN 0 THEN N'No' END,
                 HoraIncidente = CONVERT(time(0), DATEADD(MINUTE, @OffsetMin, i.OcurrioUtc)),
                 HoraAvisoIM = CONVERT(time(0), DATEADD(MINUTE, @OffsetMin, i.AvisoImUtc)),
                 HoraWR = CONVERT(time(0), DATEADD(MINUTE, @OffsetMin, i.WarRoomUtc)),
                 IM = ISNULL(d.Nombre, i.CreadoPor),
                 m.Ini, m.Fin, m.Tipo, m.Severidad, m.Estado
          FROM inc.Incidente AS i
          CROSS APPLY (SELECT Ini = DATEADD(MINUTE, @OffsetMin, ISNULL(i.InicioImpactoUtc, i.CreadoUtc)),
                 Fin = DATEADD(MINUTE, @OffsetMin, i.FinImpactoUtc),
                 Tipo = CONVERT(nvarchar(60), CASE i.Tipo WHEN 'MASIVO' THEN N'Masivo' WHEN 'PUNTUAL' THEN N'Puntual'
                                                          WHEN 'INFORMATIVO' THEN N'Informativo' END),
                 Severidad = CONVERT(nvarchar(60), N'S' + RIGHT(i.Severidad, 1)),
                 Estado = CONVERT(nvarchar(60), CASE WHEN i.Estado IN ('RESUELTO', 'CERRADO') THEN N'Resuelto'
                                                     WHEN i.Estado = 'CANCELADO' THEN N'Cancelado'
                                                     WHEN i.Estado = 'MITIGADO' THEN N'En monitoreo' ELSE N'En curso' END)) AS m
          OUTER APPLY (SELECT Nombre = MIN(NULLIF(LTRIM(RTRIM(u.NombreSolicitante)), N''))
                       FROM dbo.UsuariosAdmin AS u WHERE UPPER(LTRIM(RTRIM(u.Usuario))) = i.CreadoPor) AS d
          WHERE @OffsetMin IS NOT NULL
            AND (i.Restringido = 0 OR @ve = 1
             OR (@rol <> 'SUPERVISOR'
                 AND (i.CreadoPor = @a
                      OR EXISTS (SELECT 1 FROM inc.IncidenteParticipante AS p
                                 WHERE p.IdIncidente = i.IdIncidente AND p.Usuario = @a AND p.RetiradoUtc IS NULL))))) AS c
    WHERE c.Ini >= @Desde AND c.Ini < @Hasta
      AND (@TipoRegistro IS NULL OR c.TipoRegistro = @TipoRegistro)
      AND (@t IS NULL
           OR c.Folio LIKE @patron OR c.Titulo LIKE @patron OR c.Ubicacion LIKE @patron OR c.TicketPadre LIKE @patron
           OR c.Aplicacion LIKE @patron OR c.CategoriaRuta LIKE @patron OR c.Tipo LIKE @patron)
      AND (@fs = 0 OR UPPER(c.Severidad) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Severidades))
      AND (@fe = 0 OR UPPER(c.Estado) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Estados))
      AND (@ft = 0 OR UPPER(c.Tipo) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Tipos))
      AND (@fa = 0 OR UPPER(LTRIM(RTRIM(c.Aplicacion))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Aplicaciones));
    -- 400 dias del Excel son ~1 000 filas; el tope solo evita una respuesta
    -- que el sitio no podria serializar.
    IF @n + @@ROWCOUNT > 5000
        THROW 51645, N'Son mas de 5000 registros; acota el periodo o los filtros.', 1;

    -- Las columnas de la hoja "Masivo" del Excel, en orden cronologico como
    -- el libro. Sin BitacoraIM ni Observaciones: van aparte, solo al equipo.
    -- Captura y Folio: el IncidenteId de un capturado es su IdIncidente, que
    -- puede repetir uno del Excel.
    SELECT Captura = CONVERT(bit, 0), Folio = CONVERT(varchar(14), NULL),
           i.IncidenteId, i.Tipo, i.QuienNotifico, i.Mes, i.HoraIncidente, i.HoraAvisoIM, i.HoraWR,
           i.FechaInicio, i.FechaFin, i.DuracionMin, i.Tienda, i.CantidadSucursales,
           i.TicketPadre, i.TicketsRelacionados, i.Prioridad, i.Severidad, i.Estado, i.Resolutor,
           i.Aplicacion, i.Categoria, i.Descripcion, i.Solucion, i.LocucionIVR, i.TicketProblema,
           i.OtroTicket, i.IM, TipoRegistro = CONVERT(varchar(12), 'INCIDENTES')
    FROM crit.Incidente AS i
    JOIN #ids AS x ON x.IncidenteId = i.IncidenteId
    UNION ALL
    SELECT CONVERT(bit, 1), c.Folio,
           c.IdIncidente, c.Tipo, c.QuienNotifico, NULL, c.HoraIncidente, c.HoraAvisoIM, c.HoraWR,
           c.Ini, c.Fin, c.DuracionMin, c.Ubicacion, c.CantidadSucursales,
           c.TicketPadre, c.TicketsRelacionados, NULL, c.Severidad, c.Estado, c.Resolutor,
           c.Aplicacion, c.CategoriaRuta, c.Descripcion, c.Solucion, c.LocucionIVR, c.TicketProblema,
           c.OtroTicket, c.IM, c.TipoRegistro
    FROM #cap AS c
    ORDER BY FechaInicio, Captura, IncidenteId;

    -- Bitacora del equipo (como en usp_Historico_Detalle): un resultado que a
    -- los demas no les llega. sql/69: Notificado en lugar de Bitacora IM.
    IF @rol IN ('COORDINADOR', 'ADMIN')
        SELECT Captura = CONVERT(bit, 0), i.IncidenteId,
               Notificado = CONVERT(bit, CASE WHEN LTRIM(RTRIM(i.BitacoraIM)) = N'Notificado' THEN 1 ELSE 0 END), i.Observaciones
        FROM crit.Incidente AS i
        JOIN #ids AS x ON x.IncidenteId = i.IncidenteId
        UNION ALL
        SELECT CONVERT(bit, 1), c.IdIncidente, ISNULL(b.Notificado, CONVERT(bit, 0)), b.Observaciones
        FROM #cap AS c
        LEFT JOIN inc.IncidenteBitacora AS b ON b.IdIncidente = c.IdIncidente;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 11. Detalle del Excel: huella para editar, bitacora con
   Notificado (resultado 3, vacio para quien no es del equipo) y los cambios
   hechos desde el sitio (resultado 4; los de bitacora solo al equipo). */
ALTER PROCEDURE inc.usp_Historico_Detalle
    @Actor       nvarchar(4000),
    @IncidenteId int
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @rol varchar(12);
    SELECT @rol = Rol FROM inc.tvf_Acceso(@Actor);
    IF @rol IS NULL
        THROW 51601, N'Tu cuenta no tiene un rol activo en Gestion de incidentes.', 1;
    IF NOT EXISTS (SELECT 1 FROM crit.Incidente WHERE IncidenteId = @IncidenteId AND Anulado = 0)
        THROW 51620, N'El registro no existe.', 1;
    DECLARE @equipo bit = CASE WHEN @rol IN ('COORDINADOR', 'ADMIN') THEN 1 ELSE 0 END;

    -- Sin Original, Huella, CargaId, ReglasVersion ni las columnas de anulacion
    -- y de quien cargo: son del cargador, no del incidente. Sin BitacoraIM ni
    -- Observaciones: van abajo, solo para el equipo.
    SELECT i.IncidenteId, i.Fuente, i.Hoja, i.Fila, i.Anio, i.Mes, i.Tipo, i.QuienNotifico,
           i.HoraIncidente, i.HoraAvisoIM, i.HoraWR, i.FechaInicio, i.FechaFin, i.DuracionMin,
           i.Tienda, i.TiendaNumero, i.TiendaNombre, i.CantidadSucursales,
           i.TicketPadre, i.TicketPadreCodigo, i.TicketsRelacionados, i.TicketProblema, i.OtroTicket,
           i.Prioridad, i.Severidad, i.Estado, i.Resolutor, i.Aplicacion, i.Categoria,
           i.Descripcion, i.Solucion, i.LocucionIVR, i.IM, i.SeRealizoCambio,
           i.C1, i.C2, i.C3, i.C4, i.AplicacionMA, i.CausaIM, i.FamiliaIM, i.Origen, i.OrigenDetalle,
           i.RespaldoFallo, i.Alcance, i.Intermitente, i.Detecto, i.AvisoMin, i.Avisos, i.Nivel2, i.Nivel3,
           i.CreadoEn, i.ModificadoEn,
           VersionEdicion = v.Version, PuedeEditar = @equipo
    FROM crit.Incidente AS i
    CROSS APPLY inc.tvf_HistoricoVersion(i.IncidenteId) AS v
    WHERE i.IncidenteId = @IncidenteId AND i.Anulado = 0;

    SELECT CodigoTicket, FechaRegistro, Tienda, Motivo, MotivoFinal, SinContacto, Alcance, Nivel2, Nivel3
    FROM crit.TicketMA
    WHERE IncidenteId = @IncidenteId
    ORDER BY FechaRegistro, CodigoTicket;

    -- Quien y cuando de la marca: el ultimo cambio NOTIFICADO que la puso.
    SELECT i.BitacoraIM, i.Observaciones, Notificado = CONVERT(bit, m.Marcado),
           NotificadoPor = CASE WHEN m.Marcado = 1 THEN u.Actor END, NotificadoUtc = CASE WHEN m.Marcado = 1 THEN u.FechaUtc END
    FROM crit.Incidente AS i
    CROSS APPLY (SELECT Marcado = CASE WHEN LTRIM(RTRIM(i.BitacoraIM)) = N'Notificado' THEN 1 ELSE 0 END) AS m
    OUTER APPLY (SELECT TOP (1) c.Actor, c.FechaUtc FROM inc.HistoricoCambio AS c
                 WHERE c.IncidenteId = i.IncidenteId AND c.Campo = 'NOTIFICADO' AND c.Despues = N'Notificado'
                 ORDER BY c.IdCambio DESC) AS u
    WHERE i.IncidenteId = @IncidenteId AND i.Anulado = 0 AND @equipo = 1;

    SELECT TOP (200) c.IdCambio, c.Campo, c.Antes, c.Despues, c.Actor, c.FechaUtc
    FROM inc.HistoricoCambio AS c
    WHERE c.IncidenteId = @IncidenteId AND (@equipo = 1 OR c.Campo NOT IN ('OBSERVACIONES', 'NOTIFICADO'))
    ORDER BY c.IdCambio DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 12. KPIs del Excel: En curso y En monitoreo tambien son activos ---------- */
ALTER PROCEDURE inc.usp_Historico_Indicadores
    @Actor nvarchar(4000),
    @Ahora datetime2(0)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@Actor))
        THROW 51601, N'Tu cuenta no tiene un rol activo en Gestion de incidentes.', 1;
    IF @Ahora IS NULL
        THROW 51643, N'Falta la hora de referencia.', 1;
    DECLARE @hace7 datetime2(0) = DATEADD(DAY, -7, @Ahora), @hace30 datetime2(0) = DATEADD(DAY, -30, @Ahora);

    -- Agregado sin GROUP BY: siempre UNA fila, tambien sin registros.
    SELECT Activos       = ISNULL(SUM(x.Activo), 0),
           Criticos      = ISNULL(SUM(CASE WHEN x.Activo = 1 AND x.Severidad = N'S1' THEN 1 ELSE 0 END), 0),
           Altos         = ISNULL(SUM(CASE WHEN x.Activo = 1 AND x.Severidad = N'S2' THEN 1 ELSE 0 END), 0),
           Resueltos7    = ISNULL(SUM(CASE WHEN x.Estado = N'RESUELTO' AND x.FechaFin > @hace7 AND x.FechaFin <= @Ahora THEN 1 ELSE 0 END), 0),
           Resueltos30   = ISNULL(SUM(CASE WHEN x.Resuelto30 = 1 THEN 1 ELSE 0 END), 0),
           ResolucionMin = AVG(CASE WHEN x.Resuelto30 = 1 THEN CONVERT(decimal(12, 2), x.DuracionMin) END)
    FROM (SELECT Estado = UPPER(LTRIM(RTRIM(i.Estado))), Severidad = UPPER(LTRIM(RTRIM(i.Severidad))), i.FechaFin,
                 i.DuracionMin,
                 -- Pendiente es el del libro; En curso y En monitoreo, los que pone el sitio al editar (sql/69).
                 Activo = CASE WHEN UPPER(LTRIM(RTRIM(i.Estado))) IN (N'PENDIENTE', N'EN CURSO', N'EN MONITOREO') THEN 1 ELSE 0 END,
                 -- Sin duracion o negativa (fin antes del inicio en el Excel) no entra al promedio ni a su conteo.
                 Resuelto30 = CASE WHEN UPPER(LTRIM(RTRIM(i.Estado))) = N'RESUELTO' AND i.FechaFin > @hace30 AND i.FechaFin <= @Ahora
                                        AND i.DuracionMin >= 0 THEN 1 ELSE 0 END
          FROM crit.Incidente AS i
          WHERE i.Anulado = 0) AS x;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @ok int =
      (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.IncidenteBitacora', N'U') AND name IN (N'Notificado', N'NotificadoPor', N'NotificadoUtc'))
    + CASE WHEN OBJECT_ID(N'inc.HistoricoCambio', N'U') IS NOT NULL THEN 1 ELSE 0 END
    + CASE WHEN TYPE_ID(N'inc.CampoValorTipo') IS NOT NULL THEN 1 ELSE 0 END
    + CASE WHEN OBJECT_ID(N'inc.tvf_HistoricoVersion', N'IF') IS NOT NULL THEN 1 ELSE 0 END
    + CASE WHEN OBJECT_ID(N'inc.usp_Incidente_Editar', N'P') IS NOT NULL THEN 1 ELSE 0 END
    + CASE WHEN OBJECT_ID(N'inc.usp_Historico_Editar', N'P') IS NOT NULL THEN 1 ELSE 0 END
    + CASE WHEN OBJECT_ID(N'inc.usp_Bitacora_Notificar', N'P') IS NOT NULL THEN 1 ELSE 0 END
    + (SELECT COUNT(*) FROM sys.parameters WHERE object_id = OBJECT_ID(N'inc.usp_Incidente_Crear') AND name = N'@Notificado');
DECLARE @deny int = CASE WHEN DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NULL THEN 4
                         ELSE (SELECT COUNT(*) FROM sys.database_permissions
                               WHERE grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') AND state = 'D'
                                 AND major_id = OBJECT_ID(N'inc.HistoricoCambio')) END;
IF @ok = 10 AND @deny = 4
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'69', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 69: no quedo como se esperaba (%d de 10 objetos, %d de 4 DENY); ROLLBACK de todo.', 16, 1, @ok, @deny);
END;
GO
SET NOEXEC OFF;
GO
