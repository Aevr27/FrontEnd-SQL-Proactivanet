/* =========================================================================
   sql/61_incidentes_historico_exportar.sql - descarga en Excel del historico
   (crit.Incidente) con los filtros de la pestaña.
                         ROLLBACK: 61_incidentes_historico_exportar_rollback.sql

   ESTADO: APLICADA el 2026-12-08 en Tickets_Proactivanet (AZVMBDCENTRALQA),
   que es la base que usa el sitio (no hay otro ambiente); segun el usuario,
   salida no guardada.
   Antes solo se corrio en bases DESECHABLES de LocalDB (GestionAdminPrueba_*):
   IncidentesHistoricoCentralSqlLocalDbSmoke.

   QUE CREA (una transaccion; 0 tablas, 0 datos, sin GRANT: el EXECUTE de
   sql/51P sobre el esquema inc lo cubre)
     inc.usp_Historico_Exportar: los mismos parametros y filtros que
       usp_Historico_Listar (periodo, texto y los de sql/60), sin paginar.
       Resultado 1: las columnas de la hoja "Masivo" del Excel, en orden
       cronologico. Resultado 2: BitacoraIM y Observaciones, solo para
       COORDINADOR / ADMIN (como usp_Historico_Detalle).
       51645 si pasan de 5000 registros; 51601, 51640, 51641, 51644 como
       la lista.

   COMPATIBILIDAD
     Solo la usa el boton "Descargar Excel" del sitio nuevo. Sin esta
     migracion ese boton avisa que falta y lo demas sigue igual.
     ORDEN DE DESPLIEGUE: indiferente.

   REQUISITOS
     - inc.tvf_Acceso con Rol; inc.ValorTipo (sql/60).
     - crit.Incidente con las columnas que lee.
     - inc.usp_Historico_Exportar no existe.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'61';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'61'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 61 SIN APROBAR: declara aprobar_migracion = 61 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @existe int = CASE WHEN OBJECT_ID(N'inc.usp_Historico_Exportar') IS NULL THEN 0 ELSE 1 END;
DECLARE @rol int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.tvf_Acceso', N'IF') AND name = N'Rol');
DECLARE @tipo int = CASE WHEN TYPE_ID(N'inc.ValorTipo') IS NULL THEN 0 ELSE 1 END;
DECLARE @columnas int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'crit.Incidente', N'U')
                         AND name IN (N'Tipo', N'QuienNotifico', N'Mes', N'HoraIncidente', N'HoraAvisoIM', N'HoraWR', N'FechaInicio', N'FechaFin', N'DuracionMin', N'Tienda', N'TiendaNombre', N'TicketPadreCodigo', N'CantidadSucursales', N'TicketPadre', N'TicketsRelacionados', N'Prioridad', N'Severidad', N'Estado', N'Resolutor', N'Aplicacion', N'Categoria', N'Descripcion', N'Solucion', N'LocucionIVR', N'TicketProblema', N'OtroTicket', N'IM', N'BitacoraIM', N'Observaciones', N'Anulado'));
IF @existe = 1 OR @rol <> 1 OR @tipo = 0 OR @columnas <> 30
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @existe = 1
        RAISERROR (N'Migracion 61: inc.usp_Historico_Exportar ya existe. No se toca nada.', 16, 1);
    ELSE IF @rol <> 1
        RAISERROR (N'Migracion 61: inc.tvf_Acceso no existe o no devuelve Rol. No se toca nada.', 16, 1);
    ELSE IF @tipo = 0
        RAISERROR (N'Migracion 61: falta inc.ValorTipo (sql/60). No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 61: a crit.Incidente le faltan columnas (%d de 30). No se toca nada.', 16, 1, @columnas);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 61: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE inc.usp_Historico_Exportar
    @Actor        nvarchar(4000),
    @Desde        date,
    @Hasta        date,
    @Texto        nvarchar(4000) = NULL,
    @Severidades  inc.ValorTipo READONLY,
    @Estados      inc.ValorTipo READONLY,
    @Tipos        inc.ValorTipo READONLY,
    @Aplicaciones inc.ValorTipo READONLY
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @rol varchar(12);
    SELECT @rol = Rol FROM inc.tvf_Acceso(@Actor);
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
    DECLARE @fs bit = CASE WHEN EXISTS (SELECT 1 FROM @Severidades) THEN 1 ELSE 0 END;
    DECLARE @fe bit = CASE WHEN EXISTS (SELECT 1 FROM @Estados) THEN 1 ELSE 0 END;
    DECLARE @ft bit = CASE WHEN EXISTS (SELECT 1 FROM @Tipos) THEN 1 ELSE 0 END;
    DECLARE @fa bit = CASE WHEN EXISTS (SELECT 1 FROM @Aplicaciones) THEN 1 ELSE 0 END;

    SELECT i.IncidenteId
    INTO #ids
    FROM crit.Incidente AS i
    WHERE i.Anulado = 0
      AND i.FechaInicio >= @Desde AND i.FechaInicio < @Hasta
      AND (@t IS NULL
           OR i.Tienda LIKE @patron OR i.TiendaNombre LIKE @patron OR i.TicketPadreCodigo LIKE @patron
           OR i.Aplicacion LIKE @patron OR i.Categoria LIKE @patron OR i.Tipo LIKE @patron)
      AND (@fs = 0 OR UPPER(LTRIM(RTRIM(i.Severidad))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Severidades))
      AND (@fe = 0 OR UPPER(LTRIM(RTRIM(i.Estado))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Estados))
      AND (@ft = 0 OR UPPER(LTRIM(RTRIM(i.Tipo))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Tipos))
      AND (@fa = 0 OR UPPER(LTRIM(RTRIM(i.Aplicacion))) IN (SELECT UPPER(LTRIM(RTRIM(Valor))) FROM @Aplicaciones));
    -- 400 dias del Excel son ~1 000 filas; el tope solo evita una respuesta
    -- que el sitio no podria serializar.
    IF @@ROWCOUNT > 5000
        THROW 51645, N'Son mas de 5000 registros; acota el periodo o los filtros.', 1;

    -- Las columnas de la hoja "Masivo" del Excel, en orden cronologico como
    -- el libro. Sin BitacoraIM ni Observaciones: van aparte, solo al equipo.
    SELECT i.IncidenteId, i.Tipo, i.QuienNotifico, i.Mes, i.HoraIncidente, i.HoraAvisoIM, i.HoraWR,
           i.FechaInicio, i.FechaFin, i.DuracionMin, i.Tienda, i.CantidadSucursales,
           i.TicketPadre, i.TicketsRelacionados, i.Prioridad, i.Severidad, i.Estado, i.Resolutor,
           i.Aplicacion, i.Categoria, i.Descripcion, i.Solucion, i.LocucionIVR, i.TicketProblema,
           i.OtroTicket, i.IM
    FROM crit.Incidente AS i
    JOIN #ids AS x ON x.IncidenteId = i.IncidenteId
    ORDER BY i.FechaInicio, i.IncidenteId;

    -- Bitacora del equipo (como en usp_Historico_Detalle): un resultado que a
    -- los demas no les llega.
    IF @rol IN ('COORDINADOR', 'ADMIN')
        SELECT i.IncidenteId, i.BitacoraIM, i.Observaciones
        FROM crit.Incidente AS i
        JOIN #ids AS x ON x.IncidenteId = i.IncidenteId;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 61: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @def nvarchar(max) = CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Exportar')));
IF ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(@def,
                              NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Exportar', @def), 0), 2147483647),
                              NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0x2CFD43E57C8C0C19443FD641BFD31EBCB83044EE13F78BC75EB9580389BE0BBE
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'61', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 61: el procedimiento no quedo como se esperaba; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
