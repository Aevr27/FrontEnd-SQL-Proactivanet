/* =========================================================================
   sql/70_incidentes_reporte_direccion.sql - "Se reporta a Direccion" en la
   bitacora de los incidentes capturados en el tablero.
                         ROLLBACK: 70_incidentes_reporte_direccion_rollback.sql

   ESTADO: PROPUESTA aprobada por el usuario el 2026-12-11. NO APLICADA EN QA.
   Solo LocalDB: tools/tests/IncidentesGestionSqlLocalDbSmoke.cs.

   REGLAS (usuario, 2026-12-11)
     - Solo los Incident managers (COORDINADOR, ADMIN) la ven y la marcan,
       como el resto de la bitacora; un supervisor que la mande = 51655.
     - Solo lo capturado en el tablero: el Excel historico no la tiene.
     - Cualquier Incident manager la marca o la quita al editar (no es como
       "Notificado", que solo un ADMIN quita). Cada cambio queda en la linea
       de tiempo; quien y cuando se guardan mientras este marcada.

   QUE CAMBIA (una transaccion; sin tablas nuevas)
     inc.IncidenteBitacora + ReporteDireccion (bit, 0), ReporteDireccionPor,
       ReporteDireccionUtc.
     ALTER inc.usp_Incidente_Crear (+ @ReporteDireccion con default),
       inc.usp_Incidente_Detalle y inc.usp_Historico_Exportar (columnas al
       final del resultado de la bitacora), inc.usp_Incidente_Editar (campo
       REPORTE_DIRECCION).

   REQUISITOS: sql/69 aplicada (huellas de los 4 objetos).
   ORDEN DE DESPLIEGUE: esta migracion y despues el sitio. El sitio de antes
     con 70: todo sigue (no manda el campo). El sitio nuevo sin 70: el alta
     con la casilla marcada y editarla fallan.
   Rollback: 70R solo mientras ningun incidente este marcado.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'70';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'70'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 70 SIN APROBAR: declara aprobar_migracion = 70 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.usp_Incidente_Crear', N'PROCEDURE inc.usp_Incidente_Crear', 0xF37A5CE958CD9B869B5271833DA9B9FBE7EDC7373D53020A373262A59561D0D0),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0x7663CCC0B9474553F0F8A1C116A39F5B8516DEE023573602E8791FAE3CAF860E),
    (N'inc.usp_Incidente_Editar', N'PROCEDURE inc.usp_Incidente_Editar', 0x066B831BAE6B3F8A9DE915951DC1E7E5BCE03D33D4663D4808FAA62FE38D70CB),
    (N'inc.usp_Historico_Exportar', N'PROCEDURE inc.usp_Historico_Exportar', 0x7F9BB10DE9D8F003368E2CD413D53C2FC6BE3C52EEECA5E98E4BFA53386DB679);
-- Huella = SHA2_256 del texto desde "PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @nuevos int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.IncidenteBitacora', N'U') AND name LIKE N'ReporteDireccion%')
                    + (SELECT COUNT(*) FROM sys.parameters WHERE object_id = OBJECT_ID(N'inc.usp_Incidente_Crear') AND name = N'@ReporteDireccion');
IF @distintas > 0 OR @nuevos > 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @distintas > 0
        RAISERROR (N'Migracion 70: %d de los 4 objetos no estan como los deja sql/69. No se toca nada.', 16, 1, @distintas);
    ELSE
        RAISERROR (N'Migracion 70: ya hay %d objetos de esta migracion. No se toca nada.', 16, 1, @nuevos);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 70: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. Columnas ---------- */
ALTER TABLE inc.IncidenteBitacora ADD
    ReporteDireccion    bit           NOT NULL CONSTRAINT DF_IncidenteBitacora_ReporteDireccion DEFAULT (0),
    ReporteDireccionPor nvarchar(256) NULL,
    ReporteDireccionUtc datetime2(0)  NULL;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 70: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. inc.usp_Incidente_Crear ---------- */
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
    @Notificado            bit            = NULL,
    -- sql/70: "Se reporta a Direccion", del equipo como la bitacora.
    @ReporteDireccion      bit            = NULL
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
    IF @rol = 'SUPERVISOR' AND (@BitacoraEstado IS NOT NULL OR @BitacoraObservaciones IS NOT NULL OR @Notificado IS NOT NULL
                               OR @ReporteDireccion IS NOT NULL)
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
            IF @bitEst IS NOT NULL OR @bobs IS NOT NULL OR @Notificado = 1 OR @ReporteDireccion = 1
                INSERT inc.IncidenteBitacora (IdIncidente, Estado, Observaciones, ModificadoPor, Notificado, NotificadoPor, NotificadoUtc,
                                              ReporteDireccion, ReporteDireccionPor, ReporteDireccionUtc)
                VALUES (@IdIncidente, @bitEst, @bobs, @a, ISNULL(@Notificado, 0),
                        CASE WHEN @Notificado = 1 THEN @a END, CASE WHEN @Notificado = 1 THEN SYSUTCDATETIME() END,
                        ISNULL(@ReporteDireccion, 0),
                        CASE WHEN @ReporteDireccion = 1 THEN @a END, CASE WHEN @ReporteDireccion = 1 THEN SYSUTCDATETIME() END);
            INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle)
            VALUES (@IdIncidente, 'CREADO', @a,
                    LEFT(N'Estado ' + @est + N'; severidad ' + @sev + N'; categoria ' + UPPER(LTRIM(RTRIM(@Categoria)))
                    + N'; aplicacion ' + @app
                    + N'; afectados ' + CONVERT(nvarchar(10), (SELECT COUNT(*) FROM @Afectados))
                    + CASE WHEN @esSeg = 1 OR @Restringido = 1 THEN N'; restringido' ELSE N'' END
                    + CASE WHEN @Notificado = 1 THEN N'; bitácora notificada' ELSE N'' END
                    + CASE WHEN @ReporteDireccion = 1 THEN N'; se reporta a Dirección' ELSE N'' END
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 70: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. inc.usp_Incidente_Detalle ---------- */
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
               Notificado = ISNULL(b.Notificado, CONVERT(bit, 0)), b.NotificadoPor, b.NotificadoUtc,
               ReporteDireccion = ISNULL(b.ReporteDireccion, CONVERT(bit, 0)), b.ReporteDireccionPor, b.ReporteDireccionUtc
        FROM inc.Incidente AS i
        LEFT JOIN inc.IncidenteBitacora AS b ON b.IdIncidente = i.IdIncidente
        WHERE i.IdIncidente = @IdIncidente AND @visible = 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 70: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 4. inc.usp_Incidente_Editar ---------- */
ALTER PROCEDURE inc.usp_Incidente_Editar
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
                                                    'LOCUCION_IVR', 'OCURRIO', 'AVISO_IM', 'WAR_ROOM', 'INICIO', 'FIN', 'BITACORA_OBS',
                                                    'REPORTE_DIRECCION'))
        THROW 51661, N'Se recibió un campo que no se puede editar.', 1;
    IF @equipo = 0 AND EXISTS (SELECT 1 FROM @c WHERE Campo IN ('BITACORA_OBS', 'REPORTE_DIRECCION'))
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
                    @oWr datetime2(0), @oFin datetime2(0), @oBobs nvarchar(4000), @oRdir bit = 0;
            SELECT @ver = CONVERT(binary(8), Version), @creador = CreadoPor, @tr = TipoRegistro,
                   @oTit = Titulo, @oDesc = Descripcion, @oSev = Severidad, @oCat = IdCategoria, @oEst = Estado, @oRes = Restringido,
                   @oImp = ImpactoNegocio, @oIni = InicioImpactoUtc, @oTip = Tipo, @oNot = QuienNotifico, @oApp = Aplicacion,
                   @oRuta = CategoriaRuta, @oUbi = Ubicacion, @oSuc = CantidadSucursales, @oTp = TicketPadre,
                   @oTrel = TicketsRelacionados, @oTprob = TicketProblema, @oResol = Resolutor, @oSol = Solucion,
                   @oIvr = LocucionIvr, @oOcu = OcurrioUtc, @oAvi = AvisoImUtc, @oWr = WarRoomUtc, @oFin = FinImpactoUtc
            FROM inc.Incidente WITH (UPDLOCK, HOLDLOCK) WHERE IdIncidente = @IdIncidente;
            SELECT @oBobs = Observaciones, @oRdir = ReporteDireccion FROM inc.IncidenteBitacora WITH (UPDLOCK, HOLDLOCK) WHERE IdIncidente = @IdIncidente;
            -- sql/70: cualquier Incident manager lo marca o lo quita (decision del usuario).
            DECLARE @nRdir bit = @oRdir, @tRdir nvarchar(max), @hayRdir bit = 0;
            SELECT @tRdir = Valor, @hayRdir = 1 FROM @c WHERE Campo = 'REPORTE_DIRECCION';
            IF @hayRdir = 1 AND ISNULL(@tRdir, N'') NOT IN (N'0', N'1') THROW 51662, N'Valor inválido para el reporte a Dirección.', 1;
            IF @hayRdir = 1 SET @nRdir = CONVERT(bit, @tRdir);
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
                (25, N'observaciones de la bitácora', @oBobs, @nBobs),
                (26, CASE WHEN @nRdir = 1 THEN N'reporte a Dirección: sí' ELSE N'reporte a Dirección: no' END,
                 CONVERT(nvarchar(1), @oRdir), CONVERT(nvarchar(1), @nRdir));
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
            -- Quien y cuando solo mientras esta marcado; quitarlo queda en la linea de tiempo.
            IF @nRdir <> @oRdir
            BEGIN
                UPDATE inc.IncidenteBitacora
                SET ReporteDireccion = @nRdir, ReporteDireccionPor = CASE WHEN @nRdir = 1 THEN @a END,
                    ReporteDireccionUtc = CASE WHEN @nRdir = 1 THEN SYSUTCDATETIME() END,
                    ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME()
                WHERE IdIncidente = @IdIncidente;
                IF @@ROWCOUNT = 0
                    INSERT inc.IncidenteBitacora (IdIncidente, ModificadoPor, ReporteDireccion, ReporteDireccionPor, ReporteDireccionUtc)
                    VALUES (@IdIncidente, @a, 1, @a, SYSUTCDATETIME());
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 70: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 5. inc.usp_Historico_Exportar ---------- */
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
    -- sql/70: ReporteDireccion, solo de lo capturado (el Excel no lo tiene: NULL).
    IF @rol IN ('COORDINADOR', 'ADMIN')
        SELECT Captura = CONVERT(bit, 0), i.IncidenteId,
               Notificado = CONVERT(bit, CASE WHEN LTRIM(RTRIM(i.BitacoraIM)) = N'Notificado' THEN 1 ELSE 0 END), i.Observaciones,
               ReporteDireccion = CONVERT(bit, NULL)
        FROM crit.Incidente AS i
        JOIN #ids AS x ON x.IncidenteId = i.IncidenteId
        UNION ALL
        SELECT CONVERT(bit, 1), c.IdIncidente, ISNULL(b.Notificado, CONVERT(bit, 0)), b.Observaciones,
               ISNULL(b.ReporteDireccion, CONVERT(bit, 0))
        FROM #cap AS c
        LEFT JOIN inc.IncidenteBitacora AS b ON b.IdIncidente = c.IdIncidente;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 70: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @ok int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.IncidenteBitacora', N'U') AND name LIKE N'ReporteDireccion%')
    + (SELECT COUNT(*) FROM sys.parameters WHERE object_id = OBJECT_ID(N'inc.usp_Incidente_Crear') AND name = N'@ReporteDireccion');
IF @ok = 4
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'70', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 70: no quedo como se esperaba (%d de 4); ROLLBACK de todo.', 16, 1, @ok);
END;
GO
SET NOEXEC OFF;
GO
