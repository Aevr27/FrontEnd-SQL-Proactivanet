/* =========================================================================
   sql/71_historico_sin_carga_excel.sql - editar y marcar "Notificado" en
   el historico del Excel (crit.Incidente) ya no exige crit.Parametro
   CargaExcelCerrada = 1 (error 51663): el cargador del Excel se retiro
   (usuario, 2026-12-14) y crit.Incidente queda como registro permanente.
                         ROLLBACK: 71_historico_sin_carga_excel_rollback.sql

   ESTADO: PROPUESTA. NO APLICADA EN QA. Solo LocalDB:
   tools/tests/IncidentesGestionSqlLocalDbSmoke.cs (seccion R).

   QUE CAMBIA (una transaccion; sin tablas ni columnas)
     ALTER inc.usp_Historico_Editar y inc.usp_Bitacora_Notificar: solo se
     quita la comprobacion de CargaExcelCerrada. Roles (COORDINADOR/ADMIN),
     51660 (solo ADMIN quita la marca), huella de version (51607), validacion
     de campos y el rastro en inc.HistoricoCambio quedan igual.
     crit.Parametro no se toca: si el cargador lee esa clave, sigue cerrado.

   REQUISITOS
     - sql/69 aplicada: sin ella se niega con "sql/69 no esta aplicada" y
       no toca nada. Los 2 procedimientos como los deja 69 (huellas); sql/70
       no los toca, asi que 71 va antes o despues de 70 indistintamente.
     - El cargador del Excel apagado (usuario, 2026-12-14). Lo que lo
       llamaba vive fuera de este repositorio (no verificado desde aqui).
       Si corre despues de 71, borra y reinserta las filas Fuente='Excel'
       con IncidenteId nuevos y lo editado se pierde; inc.HistoricoCambio
       quedaria apuntando a IDs que ya no existen (Hoja/Fila lo rastrean).
   ORDEN: independiente del sitio; el sitio no necesita cambios para 71.
   Rollback: 71R en cualquier momento; con 71R editar vuelve a exigir
     CargaExcelCerrada = 1.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'71';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'71'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 71 SIN APROBAR: declara aprobar_migracion = 71 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.usp_Historico_Editar', N'PROCEDURE inc.usp_Historico_Editar', 0xC695BCB880BB25EFE4F9C8A913D4D020905ADDDBBA38C679F8757757E82A9E28),
    (N'inc.usp_Bitacora_Notificar', N'PROCEDURE inc.usp_Bitacora_Notificar', 0x314B8E3D95D0474518A691FA0875F6BB50D6815DB0D23A84499A2BBBF9AEA344);
-- Huella = SHA2_256 del texto desde "PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @faltan int = (SELECT COUNT(*) FROM @huellas WHERE OBJECT_ID(Objeto, N'P') IS NULL)
                    + CASE WHEN OBJECT_ID(N'inc.HistoricoCambio', N'U') IS NULL THEN 1 ELSE 0 END;
IF @faltan > 0 OR @distintas > 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @faltan > 0
        RAISERROR (N'Migracion 71: sql/69 no esta aplicada (faltan %d objetos suyos). Aplicar 69 primero. No se toca nada.', 16, 1, @faltan);
    ELSE IF @distintas > 0
        RAISERROR (N'Migracion 71: %d de los 2 procedimientos no estan como los deja sql/69. No se toca nada.', 16, 1, @distintas);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 71: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER PROCEDURE inc.usp_Historico_Editar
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 71: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER PROCEDURE inc.usp_Bitacora_Notificar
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 71: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.usp_Historico_Editar', N'PROCEDURE inc.usp_Historico_Editar', 0xBFA257522B35058B3E32C01510CA2FF5708A8844F6E3992250EE39891F6E5B67),
    (N'inc.usp_Bitacora_Notificar', N'PROCEDURE inc.usp_Bitacora_Notificar', 0xAD61E1B654ED4C6AC4CD03D9C0E266A1629626B9639E43640AEADF92E4BDA1CD);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
IF @distintas > 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 71: %d procedimientos no quedaron como se esperaba. Se deshizo todo.', 16, 1, @distintas);
    SET NOEXEC ON;
END;
GO
COMMIT;
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
PRINT N'Migracion 71: APLICADA.';
GO
SET NOEXEC OFF;
GO
