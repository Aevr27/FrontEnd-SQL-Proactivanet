/* =========================================================================
   sql/72_incidentes_afectado_sucursal.sql - tipo de afectado SUCURSAL
   ("Sucursales") para los incidentes capturados en el tablero.
                         ROLLBACK: 72_incidentes_afectado_sucursal_rollback.sql

   ESTADO: PROPUESTA (usuario, 2026-12-14). NO APLICADA EN QA. Solo LocalDB:
   tools/tests/IncidentesGestionSqlLocalDbSmoke.cs (seccion A).

   REGLA (usuario, 2026-12-14): el formulario deja de ofrecer Servicio y
   Sistema y ofrece Sucursales. SISTEMA y SERVICIO siguen siendo validos en
   la base: los registros que ya los tienen no se tocan y se siguen viendo.

   QUE CAMBIA (una transaccion; sin tablas ni columnas)
     CK_IncidenteAfectado_Tipo admite tambien 'SUCURSAL' (cabe en el
       varchar(15)); se recrea WITH CHECK: lo guardado ya cumple.
     ALTER inc.usp_Incidente_Crear: la misma lista en la validacion 51624.
       Es el texto de sql/70 con esa unica diferencia.

   REQUISITOS: sql/70 aplicada (huella de usp_Incidente_Crear); sin ella se
     niega y no toca nada.
   ORDEN DE DESPLIEGUE: esta migracion y despues el sitio. El sitio nuevo
     sin 72: elegir Sucursales al registrar falla (51624) y nada se guarda.
     El sitio de antes con 72: todo sigue igual.
   Rollback: 72R solo mientras ningun afectado sea SUCURSAL (se niega).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'72';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'72'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 72 SIN APROBAR: declara aprobar_migracion = 72 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
-- Huella = SHA2_256 del texto desde "PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @crear int = CASE WHEN ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Incidente_Crear'))),
                       NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Incidente_Crear', CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Incidente_Crear')))), 0), 2147483647),
                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0x703C1659AF6BB0F67B65D0FFDCCC06B62021A2F2FAC39961B96F227831D65B20 THEN 1 ELSE 0 END;
DECLARE @ck nvarchar(max) = (SELECT definition FROM sys.check_constraints WHERE name = N'CK_IncidenteAfectado_Tipo' AND parent_object_id = OBJECT_ID(N'inc.IncidenteAfectado'));
IF @crear = 0 OR @ck IS NULL OR @ck LIKE N'%SUCURSAL%'
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @crear = 0
        RAISERROR (N'Migracion 72: inc.usp_Incidente_Crear no esta como la deja sql/70 (aplicar 70 primero). No se toca nada.', 16, 1);
    ELSE IF @ck IS NULL
        RAISERROR (N'Migracion 72: falta CK_IncidenteAfectado_Tipo (sql/51). No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 72: CK_IncidenteAfectado_Tipo ya admite SUCURSAL. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 72: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER TABLE inc.IncidenteAfectado DROP CONSTRAINT CK_IncidenteAfectado_Tipo;
ALTER TABLE inc.IncidenteAfectado WITH CHECK ADD CONSTRAINT CK_IncidenteAfectado_Tipo CHECK (Tipo IN ('TIENDA', 'CITY_CLUB', 'CEDIS', 'CAD', 'CORPORATIVO', 'SISTEMA', 'SERVICIO', 'SUCURSAL', 'OTRO'));
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 72: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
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
               WHERE UPPER(LTRIM(RTRIM(ISNULL(Tipo, '')))) NOT IN ('TIENDA', 'CITY_CLUB', 'CEDIS', 'CAD', 'CORPORATIVO', 'SISTEMA', 'SERVICIO', 'SUCURSAL', 'OTRO')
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 72: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Incidente_Crear'))),
                       NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Incidente_Crear', CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Incidente_Crear')))), 0), 2147483647),
                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> 0x8BE4883F6C5F5A8DF1D7C266AE628B10570E4DE87CCFB7817670A8C767374B6D
   OR NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'CK_IncidenteAfectado_Tipo' AND is_not_trusted = 0 AND definition LIKE N'%''SUCURSAL''%')
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 72: el resultado no es el esperado. Se deshizo todo.', 16, 1);
    SET NOEXEC ON;
END;
GO
COMMIT;
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
PRINT N'Migracion 72: APLICADA.';
GO
SET NOEXEC OFF;
GO
