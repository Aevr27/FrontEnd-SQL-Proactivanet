/* =========================================================================
   sql/57_incidentes_historico_pagina_bitacora_rollback.sql - deshace sql/57.

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.

   QUE HACE (una transaccion)
     Devuelve inc.usp_Historico_Listar e inc.usp_Historico_Detalle al texto
     de sql/52 (sin @Pagina; el detalle con BitacoraIM y Observaciones en el
     primer resultado, para cualquier rol del modulo). 0 tablas, 0 datos.
     Se niega si no estan como los deja sql/57: no adivina.

   DESPUES
     - El sitio que pide paginas deja de listar (8145: falla cerrado).
     - El sitio que ya quita la bitacora a quien no es equipo la sigue
       quitando; un sitio anterior la vuelve a mostrar a todos.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'57R';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'57R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 57 SIN APROBAR: declara aprobar_migracion = 57R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.usp_Historico_Listar', N'PROCEDURE inc.usp_Historico_Listar', 0x0E299CD47966B7CE973F4F033DA431403DB8A702DB0B08932543B87FB2020832),
    (N'inc.usp_Historico_Detalle', N'PROCEDURE inc.usp_Historico_Detalle', 0xDB19336779A1952D539EF31CDB7C8DD777F3B1176BB7186BDEDFE85C8FD79D5C);
-- Huella = SHA2_256 del texto desde "PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
IF @distintas > 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 57: %d de los 2 procedimientos no estan como los deja sql/57. No se toca nada.', 16, 1, @distintas);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 57: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Texto de sql/52, sin cambios.
ALTER PROCEDURE inc.usp_Historico_Listar
    @Actor  nvarchar(4000),
    @Desde  date,
    @Hasta  date,
    @Texto  nvarchar(4000) = NULL,
    @Maximo int = 500
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@Actor))
        THROW 51601, N'Tu cuenta no tiene un rol activo en Gestion de incidentes.', 1;
    IF @Desde IS NULL OR @Hasta IS NULL OR @Hasta <= @Desde OR DATEDIFF(DAY, @Desde, @Hasta) > 400
        THROW 51640, N'Periodo invalido: inicio y fin, fin despues del inicio, como mucho 400 dias.', 1;
    DECLARE @t nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Texto)), N'');
    IF LEN(@t) > 100 THROW 51641, N'El texto de busqueda pasa de 100 caracteres.', 1;
    -- El texto es literal: % _ [ no son comodines.
    DECLARE @patron nvarchar(4000) = N'%' + REPLACE(REPLACE(REPLACE(@t, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]') + N'%';
    DECLARE @max int = CASE WHEN @Maximo BETWEEN 1 AND 500 THEN @Maximo ELSE 500 END;

    SELECT i.IncidenteId, i.FechaInicio, i.FechaFin, i.DuracionMin, i.Tipo, i.Severidad, i.Prioridad, i.Estado,
           i.Tienda, i.TiendaNumero, i.TiendaNombre, i.CantidadSucursales, i.Aplicacion, i.Categoria,
           i.TicketPadreCodigo, i.Resolutor, i.Alcance, i.Nivel2, i.Nivel3, i.Fuente,
           TicketsMA = (SELECT COUNT(*) FROM crit.TicketMA AS t WHERE t.IncidenteId = i.IncidenteId)
    INTO #filtro
    FROM crit.Incidente AS i
    WHERE i.Anulado = 0
      AND i.FechaInicio >= @Desde AND i.FechaInicio < @Hasta
      AND (@t IS NULL
           OR i.Tienda LIKE @patron OR i.TiendaNombre LIKE @patron OR i.TicketPadreCodigo LIKE @patron
           OR i.Aplicacion LIKE @patron OR i.Categoria LIKE @patron OR i.Tipo LIKE @patron);

    SELECT TOP (@max) * FROM #filtro ORDER BY FechaInicio DESC, IncidenteId DESC;

    SELECT Total = (SELECT COUNT(*) FROM #filtro),
           Maximo = @max,
           SinFecha = (SELECT COUNT(*) FROM crit.Incidente WHERE Anulado = 0 AND FechaInicio IS NULL);
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 57: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER PROCEDURE inc.usp_Historico_Detalle
    @Actor       nvarchar(4000),
    @IncidenteId int
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@Actor))
        THROW 51601, N'Tu cuenta no tiene un rol activo en Gestion de incidentes.', 1;
    IF NOT EXISTS (SELECT 1 FROM crit.Incidente WHERE IncidenteId = @IncidenteId AND Anulado = 0)
        THROW 51620, N'El registro no existe.', 1;

    -- Sin Original, Huella, CargaId, ReglasVersion ni las columnas de anulacion
    -- y de quien cargo: son del cargador, no del incidente.
    SELECT IncidenteId, Fuente, Hoja, Fila, Anio, Mes, Tipo, QuienNotifico,
           HoraIncidente, HoraAvisoIM, HoraWR, FechaInicio, FechaFin, DuracionMin,
           Tienda, TiendaNumero, TiendaNombre, CantidadSucursales,
           TicketPadre, TicketPadreCodigo, TicketsRelacionados, TicketProblema, OtroTicket,
           Prioridad, Severidad, Estado, Resolutor, Aplicacion, Categoria,
           Descripcion, Solucion, Observaciones, LocucionIVR, IM, BitacoraIM, SeRealizoCambio,
           C1, C2, C3, C4, AplicacionMA, CausaIM, FamiliaIM, Origen, OrigenDetalle,
           RespaldoFallo, Alcance, Intermitente, Detecto, AvisoMin, Avisos, Nivel2, Nivel3,
           CreadoEn, ModificadoEn
    FROM crit.Incidente
    WHERE IncidenteId = @IncidenteId AND Anulado = 0;

    SELECT CodigoTicket, FechaRegistro, Tienda, Motivo, MotivoFinal, SinContacto, Alcance, Nivel2, Nivel3
    FROM crit.TicketMA
    WHERE IncidenteId = @IncidenteId
    ORDER BY FechaRegistro, CodigoTicket;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 57: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion: las huellas de sql/52 ---------- */
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.usp_Historico_Listar', N'PROCEDURE inc.usp_Historico_Listar', 0xE465484DFD4A384A14C527880730423647BE2E51100888D3DEE92AA414821EEC),
    (N'inc.usp_Historico_Detalle', N'PROCEDURE inc.usp_Historico_Detalle', 0xFCB5FCEA990AB353F4486FEB34AB2BDBBE897E160A7C6D2A1D2A79CA431CC89F);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
IF @distintas = 0
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Rollback57 = N'57', Resultado = 'DESHECHA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 57: los procedimientos no quedaron como en sql/52; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
