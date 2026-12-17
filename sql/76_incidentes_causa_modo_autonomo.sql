/* =========================================================================
   sql/76_incidentes_causa_modo_autonomo.sql - "Causa de Modo Autonomo" de los
   incidentes capturados en el tablero.
                     ROLLBACK: 76_incidentes_causa_modo_autonomo_rollback.sql

   ESTADO: PROPUESTA (usuario, 2026-12-17). NO APLICADA EN QA. Solo LocalDB:
   tools/tests/IncidentesGestionSqlLocalDbSmoke.cs (seccion W).

   REGLAS (usuario, 2026-12-17)
     - Aplicaciones con causa: las que contienen "autonom", "aislad" o
       "servidor tda", sin distinguir mayusculas ni acentos (Modo Autonomo,
       Sucursal Aislada, Servidor TDA). Una sola definicion:
       inc.tvf_AplicacionModoAutonomo.
     - Opcional. Con cualquier otra aplicacion se guarda NULL.
     - El valor es Categoria de crit.Causa con Activo = 1, tal cual. Una causa
       que falte la agrega el dueno del catalogo; aqui no hay "Otro".
     - En el Excel (crit.Incidente) la causa ya es la Categoria: no hay columna
       nueva; si cambia en un registro de esas aplicaciones, debe ser de
       crit.Causa.

   QUE CAMBIA (una transaccion; sin tablas nuevas, sin tocar datos)
     inc.Incidente.CausaModoAutonomo nvarchar(400) NULL.
     Nuevos: inc.tvf_AplicacionModoAutonomo y inc.usp_CausasModoAutonomo (las
       opciones en su orden, para quien registra o edita).
     ALTER inc.usp_Incidente_Crear (texto de 72), usp_Incidente_Editar (73),
       usp_Incidente_Detalle y usp_Historico_Exportar (70) y
       usp_Historico_Editar (71). Cada cambio queda donde los demas: valor
       anterior y nuevo en inc.IncidenteEvento, o en inc.HistoricoCambio si es
       del Excel.
     Nada escribe en crit.Causa, crit.TicketMA ni en las columnas de
       clasificacion de crit.Incidente (Origen, Alcance, Nivel2, Nivel3...).

   PERMISOS: ninguno nuevo sobre crit. El sitio ejecuta inc.* y crit.Causa se
     lee por la cadena de propietarios (todo de dbo), como en sql/52.

   REQUISITOS: sql/73 aplicada y crit.Causa con Categoria, Activo y Orden. La
     estructura de crit.Causa no esta en este repositorio: la precondicion la
     comprueba y, si no coincide, no toca nada.
   ORDEN DE DESPLIEGUE: esta migracion y despues el sitio. El sitio nuevo sin
     76 no ofrece el campo. El sitio de antes con 76 sigue igual, salvo que en
     un registro del Excel de esas aplicaciones rechaza una categoria que no
     sea una causa.
   Rollback: 76R solo mientras ningun incidente tenga causa (se niega).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'76';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'76'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 76 SIN APROBAR: declara aprobar_migracion = 76 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
-- Huella = SHA2_256 del texto desde "PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.usp_Incidente_Crear', N'PROCEDURE inc.usp_Incidente_Crear', 0x8BE4883F6C5F5A8DF1D7C266AE628B10570E4DE87CCFB7817670A8C767374B6D),
    (N'inc.usp_Incidente_Editar', N'PROCEDURE inc.usp_Incidente_Editar', 0xEDB9E136362DEE7A876D3E210FABAD66938223E091138ED4F903FA6524A37D42),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0x8E9FD1C4A51912FB34E12C8D6C3454B2046687C042D0F73DB0BBD954F942C3F1),
    (N'inc.usp_Historico_Exportar', N'PROCEDURE inc.usp_Historico_Exportar', 0x28B5DC32409097A7B13BB4BE7901BFB0030017FC6DF8381E94334BEC2492518E),
    (N'inc.usp_Historico_Editar', N'PROCEDURE inc.usp_Historico_Editar', 0xBFA257522B35058B3E32C01510CA2FF5708A8844F6E3992250EE39891F6E5B67);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @ya int = CASE WHEN COL_LENGTH(N'inc.Incidente', N'CausaModoAutonomo') IS NULL THEN 0 ELSE 1 END
    + (SELECT COUNT(*) FROM sys.objects WHERE object_id IN (OBJECT_ID(N'inc.tvf_AplicacionModoAutonomo'), OBJECT_ID(N'inc.usp_CausasModoAutonomo')));
DECLARE @columnas int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'crit.Causa', N'U')
                           AND (name IN (N'Activo', N'Orden')
                                OR (name = N'Categoria' AND TYPE_NAME(system_type_id) IN (N'nvarchar', N'varchar', N'nchar', N'char'))));
-- inc.* lee crit.Causa sin permisos del sitio solo si todo es de dbo (ver sql/52).
DECLARE @dbo int = USER_ID(N'dbo');
DECLARE @cadena bit = CASE WHEN (SELECT principal_id FROM sys.schemas WHERE name = N'inc') = @dbo
                            AND (SELECT principal_id FROM sys.schemas WHERE name = N'crit') = @dbo
                            AND NOT EXISTS (SELECT 1 FROM sys.objects WHERE object_id = OBJECT_ID(N'crit.Causa', N'U')
                                              AND principal_id IS NOT NULL AND principal_id <> @dbo)
                           THEN 1 ELSE 0 END;
DECLARE @largas int = 0;
IF @columnas = 3
    EXEC sys.sp_executesql N'SELECT @n = COUNT(*) FROM crit.Causa WHERE Activo = 1 AND DATALENGTH(CONVERT(nvarchar(max), Categoria)) > 800', N'@n int OUTPUT', @n = @largas OUTPUT;
IF @ya > 0 OR @distintas > 0 OR @columnas <> 3 OR @cadena = 0 OR @largas > 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @ya > 0
        RAISERROR (N'Migracion 76: ya existen %d de los 3 objetos nuevos (aplicada o a medias). No se toca nada.', 16, 1, @ya);
    ELSE IF @distintas > 0
        RAISERROR (N'Migracion 76: %d de los 5 procedimientos no estan como los dejan sql/70 a sql/73. No se toca nada.', 16, 1, @distintas);
    ELSE IF @columnas <> 3
        RAISERROR (N'Migracion 76: falta crit.Causa o no tiene Categoria (texto), Activo y Orden. No se toca nada.', 16, 1);
    ELSE IF @cadena = 0
        RAISERROR (N'Migracion 76: inc, crit o crit.Causa no son de dbo; la cadena de propietarios no aplicaria. No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 76: %d causas activas pasan de 400 caracteres. No se toca nada.', 16, 1, @largas);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 76: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER TABLE inc.Incidente ADD CausaModoAutonomo nvarchar(400) NULL;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 76: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE FUNCTION inc.tvf_AplicacionModoAutonomo (@Aplicacion nvarchar(4000))
RETURNS TABLE
AS
RETURN
    SELECT Aplica = CONVERT(bit, CASE WHEN @Aplicacion COLLATE Latin1_General_CI_AI LIKE N'%autonom%'
                                        OR @Aplicacion COLLATE Latin1_General_CI_AI LIKE N'%aislad%'
                                        OR @Aplicacion COLLATE Latin1_General_CI_AI LIKE N'%servidor tda%' THEN 1 ELSE 0 END);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 76: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE inc.usp_CausasModoAutonomo
    @Actor nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(UPPER(LTRIM(RTRIM(@Actor)))) WHERE Rol IN ('RESPONDEDOR', 'SUPERVISOR', 'COORDINADOR', 'ADMIN'))
        THROW 51601, N'Tu rol no permite registrar ni editar incidentes.', 1;
    SELECT Categoria FROM crit.Causa WHERE Activo = 1 ORDER BY Orden, Categoria;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 76: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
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
    @ReporteDireccion      bit            = NULL,
    -- sql/76: Categoria de crit.Causa; solo con una aplicacion de Modo Autonomo.
    @CausaModoAutonomo     nvarchar(4000) = NULL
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
    -- sql/76: con cualquier otra aplicacion la causa se guarda NULL, venga lo que venga.
    DECLARE @cau nvarchar(4000) = NULLIF(LTRIM(RTRIM(@CausaModoAutonomo)), N''), @cauCat nvarchar(400);
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_AplicacionModoAutonomo(@app) WHERE Aplica = 1) SET @cau = NULL;
    IF @cau IS NOT NULL
    BEGIN
        -- Se guarda el texto del catalogo, no el recibido.
        SELECT TOP (1) @cauCat = Categoria FROM crit.Causa
        WHERE Activo = 1 AND LTRIM(RTRIM(Categoria)) COLLATE Latin1_General_BIN2 = @cau COLLATE Latin1_General_BIN2 ORDER BY Orden;
        IF @cauCat IS NULL THROW 51664, N'Causa de Modo Autónomo inválida: elige una de la lista.', 1;
    END;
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
                                  LocucionIvr, OcurrioUtc, AvisoImUtc, WarRoomUtc, CausaModoAutonomo, TipoRegistro)
            VALUES (@t, @d, @sev, @idCat, @est, CASE WHEN @esSeg = 1 THEN 1 ELSE ISNULL(@Restringido, 0) END, @i,
                    @ini, @fin, CASE WHEN @est = 'RESUELTO' THEN @fin END, @a, @Token,
                    @tip, @not, @app, @ruta, @ubi, @CantidadSucursales,
                    @tp, @TicketsRelacionados, @tprob, @otro, @res, @sol,
                    @LocucionIvr, @ocu, @avi, @wr, @cauCat,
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
                    + CASE WHEN @rol = 'SUPERVISOR' THEN N'; registro de supervisor' ELSE N'' END
                    + ISNULL(N'; causa de Modo Autónomo «' + @cauCat + N'»', N''), 2000));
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 76: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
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
                                                    'REPORTE_DIRECCION', 'AFECTADOS', 'CAUSA_MODO_AUTONOMO'))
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
                    @oWr datetime2(0), @oFin datetime2(0), @oBobs nvarchar(4000), @oRdir bit = 0,
                    @oCau nvarchar(400);
            SELECT @ver = CONVERT(binary(8), Version), @creador = CreadoPor, @tr = TipoRegistro,
                   @oTit = Titulo, @oDesc = Descripcion, @oSev = Severidad, @oCat = IdCategoria, @oEst = Estado, @oRes = Restringido,
                   @oImp = ImpactoNegocio, @oIni = InicioImpactoUtc, @oTip = Tipo, @oNot = QuienNotifico, @oApp = Aplicacion,
                   @oRuta = CategoriaRuta, @oUbi = Ubicacion, @oSuc = CantidadSucursales, @oTp = TicketPadre,
                   @oTrel = TicketsRelacionados, @oTprob = TicketProblema, @oResol = Resolutor, @oSol = Solucion,
                   @oIvr = LocucionIvr, @oOcu = OcurrioUtc, @oAvi = AvisoImUtc, @oWr = WarRoomUtc, @oFin = FinImpactoUtc,
                   @oCau = CausaModoAutonomo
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

            -- sql/76: la causa vive solo mientras la aplicacion sea de Modo
            -- Autonomo, aunque el cambio traiga nada mas la aplicacion. La ya
            -- guardada se conserva aunque hoy este inactiva en el catalogo.
            DECLARE @nCau nvarchar(max) = @oCau, @cauCat nvarchar(400);
            SELECT @nCau = Valor FROM @c WHERE Campo = 'CAUSA_MODO_AUTONOMO';
            IF NOT EXISTS (SELECT 1 FROM inc.tvf_AplicacionModoAutonomo(@nApp) WHERE Aplica = 1)
                SET @nCau = NULL;
            ELSE IF @nCau COLLATE Latin1_General_BIN2 = LTRIM(RTRIM(@oCau)) COLLATE Latin1_General_BIN2
                SET @nCau = @oCau;
            ELSE IF @nCau IS NOT NULL
            BEGIN
                -- Se guarda el texto del catalogo, no el recibido.
                SELECT TOP (1) @cauCat = Categoria FROM crit.Causa
                WHERE Activo = 1 AND LTRIM(RTRIM(Categoria)) COLLATE Latin1_General_BIN2 = @nCau COLLATE Latin1_General_BIN2 ORDER BY Orden;
                IF @cauCat IS NULL THROW 51664, N'Causa de Modo Autónomo inválida: elige una de la lista.', 1;
                SET @nCau = @cauCat;
            END;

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

            -- sql/73: AFECTADOS = los tipos que quedan vigentes, separados por
            -- coma (vacio = ninguno). Se compara por tipo: lo que sale se retira
            -- (RetiradoPor/RetiradoUtc), no se borra. TIENDA, SISTEMA y SERVICIO
            -- ya no se ofrecen: el que ya los tiene los conserva o los quita,
            -- pero no se agregan. Sin STRING_SPLIT: pide nivel de compatibilidad 130.
            DECLARE @afAntes TABLE (Tipo varchar(15) NOT NULL PRIMARY KEY);
            INSERT @afAntes (Tipo)
            SELECT DISTINCT Tipo FROM inc.IncidenteAfectado WITH (UPDLOCK, HOLDLOCK)
            WHERE IdIncidente = @IdIncidente AND RetiradoUtc IS NULL;
            DECLARE @afNuevo TABLE (Tipo nvarchar(200) NOT NULL);
            DECLARE @tAf nvarchar(max), @hayAf bit = 0;
            SELECT @tAf = Valor, @hayAf = 1 FROM @c WHERE Campo = 'AFECTADOS';
            IF @hayAf = 1
            BEGIN
                IF LEN(@tAf) > 200 THROW 51624, N'Afectados inválidos: demasiados tipos.', 1;
                DECLARE @resto nvarchar(max) = ISNULL(@tAf, N'') + N',', @pos int, @uno nvarchar(200);
                WHILE DATALENGTH(@resto) > 0
                BEGIN
                    SET @pos = CHARINDEX(N',', @resto);
                    SET @uno = UPPER(LTRIM(RTRIM(LEFT(@resto, @pos - 1))));
                    SET @resto = STUFF(@resto, 1, @pos, N'');
                    IF @uno <> N'' AND NOT EXISTS (SELECT 1 FROM @afNuevo WHERE Tipo = @uno) INSERT @afNuevo (Tipo) VALUES (@uno);
                END;
                IF EXISTS (SELECT 1 FROM @afNuevo AS n
                           WHERE n.Tipo NOT IN (N'SUCURSAL', N'CITY_CLUB', N'CEDIS', N'CAD', N'CORPORATIVO', N'OTRO')
                             AND NOT EXISTS (SELECT 1 FROM @afAntes AS v WHERE v.Tipo = n.Tipo))
                    THROW 51624, N'Afectado inválido: Sucursales, City Club, CEDIS, CAD, Corporativo u Otro (Tienda, Sistema y Servicio solo se conservan o se quitan).', 1;
            END
            ELSE
                INSERT @afNuevo (Tipo) SELECT Tipo FROM @afAntes;
            DECLARE @afA nvarchar(max) = (SELECT STRING_AGG(CONVERT(nvarchar(200), Tipo), N',') WITHIN GROUP (ORDER BY Tipo) FROM @afAntes),
                    @afN nvarchar(max) = (SELECT STRING_AGG(Tipo, N',') WITHIN GROUP (ORDER BY Tipo) FROM @afNuevo);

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
                 CONVERT(nvarchar(1), @oRdir), CONVERT(nvarchar(1), @nRdir)),
                (27, N'afectados', @afA, @afN), (28, N'causa de Modo Autónomo', @oCau, @nCau);
            DELETE @d WHERE (Antes IS NULL AND Despues IS NULL)
                         OR (Antes COLLATE Latin1_General_BIN2 = Despues COLLATE Latin1_General_BIN2 AND DATALENGTH(Antes) = DATALENGTH(Despues));
            IF NOT EXISTS (SELECT 1 FROM @d) THROW 51608, N'No hay cambios que guardar.', 1;
            DECLARE @detalle nvarchar(2000) = LEFT(N'Editado: ' + (SELECT STRING_AGG(CASE WHEN Orden = 1 THEN N'estado ' + ISNULL(Antes, N'—') + N' → ' + Despues
                                                                                         WHEN Orden = 28 THEN Rotulo + N' ' + ISNULL(N'«' + Antes + N'»', N'—') + N' → ' + ISNULL(N'«' + Despues + N'»', N'—')
                                                                                         ELSE Rotulo END, N', ') WITHIN GROUP (ORDER BY Orden) FROM @d), 2000);

            UPDATE inc.Incidente
            SET Titulo = @nTit, Descripcion = @nDesc, Severidad = @nSev, IdCategoria = @nCat, Estado = @nEst, Restringido = @nRes,
                ImpactoNegocio = @nImp, InicioImpactoUtc = @nIni, FinImpactoUtc = @nFin, Tipo = @nTip, QuienNotifico = @nNot,
                Aplicacion = @nApp, CategoriaRuta = @nRuta, Ubicacion = @nUbi, CantidadSucursales = @nSuc, TicketPadre = @nTp,
                TicketsRelacionados = @nTrel, TicketProblema = @nTprob, Resolutor = @nResol, Solucion = @nSol, LocucionIvr = @nIvr,
                OcurrioUtc = @nOcu, AvisoImUtc = @nAvi, WarRoomUtc = @nWr, CausaModoAutonomo = @nCau,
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
            IF @hayAf = 1
            BEGIN
                UPDATE inc.IncidenteAfectado SET RetiradoPor = @a, RetiradoUtc = SYSUTCDATETIME()
                WHERE IdIncidente = @IdIncidente AND RetiradoUtc IS NULL AND Tipo NOT IN (SELECT Tipo FROM @afNuevo);
                -- La base exige descripcion (CK_IncidenteAfectado_Descripcion): el nombre del tipo, como el alta.
                INSERT inc.IncidenteAfectado (IdIncidente, Tipo, Clave, Descripcion, AgregadoPor)
                SELECT @IdIncidente, n.Tipo, NULL,
                       CASE n.Tipo WHEN N'SUCURSAL' THEN N'Sucursales' WHEN N'CITY_CLUB' THEN N'City Club'
                                   WHEN N'CORPORATIVO' THEN N'Corporativo' WHEN N'OTRO' THEN N'Otro' ELSE n.Tipo END, @a
                FROM @afNuevo AS n
                WHERE NOT EXISTS (SELECT 1 FROM @afAntes AS v WHERE v.Tipo = n.Tipo);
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 76: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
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
           i.LocucionIvr, i.OcurrioUtc, i.AvisoImUtc, i.WarRoomUtc, i.FinImpactoUtc, i.DuracionMin, i.TipoRegistro,
           i.CausaModoAutonomo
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 76: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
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
                 i.TicketProblema, i.OtroTicket, i.CausaModoAutonomo,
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
           i.OtroTicket, i.IM, TipoRegistro = CONVERT(varchar(12), 'INCIDENTES'),
           -- sql/76: en el Excel la causa ya es la Categoria.
           CausaModoAutonomo = CONVERT(nvarchar(400), NULL)
    FROM crit.Incidente AS i
    JOIN #ids AS x ON x.IncidenteId = i.IncidenteId
    UNION ALL
    SELECT CONVERT(bit, 1), c.Folio,
           c.IdIncidente, c.Tipo, c.QuienNotifico, NULL, c.HoraIncidente, c.HoraAvisoIM, c.HoraWR,
           c.Ini, c.Fin, c.DuracionMin, c.Ubicacion, c.CantidadSucursales,
           c.TicketPadre, c.TicketsRelacionados, NULL, c.Severidad, c.Estado, c.Resolutor,
           c.Aplicacion, c.CategoriaRuta, c.Descripcion, c.Solucion, c.LocucionIVR, c.TicketProblema,
           c.OtroTicket, c.IM, c.TipoRegistro, c.CausaModoAutonomo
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 76: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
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

            -- sql/76: en el Excel, la Categoria de un registro de Modo Autonomo
            -- es su causa (crit.Causa). Solo se valida si cambia: las rutas ya
            -- guardadas se quedan y las demas aplicaciones siguen igual.
            DECLARE @app nvarchar(max) = (SELECT Aplicacion FROM crit.Incidente WHERE IncidenteId = @IncidenteId);
            SELECT @app = Despues FROM @d WHERE Campo = 'APLICACION';
            IF EXISTS (SELECT 1 FROM @d WHERE Campo = 'CATEGORIA' AND Despues IS NOT NULL)
               AND EXISTS (SELECT 1 FROM inc.tvf_AplicacionModoAutonomo(@app) WHERE Aplica = 1)
            BEGIN
                DECLARE @cauCat nvarchar(400);
                SELECT TOP (1) @cauCat = k.Categoria
                FROM crit.Causa AS k JOIN @d AS d ON d.Campo = 'CATEGORIA'
                 AND LTRIM(RTRIM(k.Categoria)) COLLATE Latin1_General_BIN2 = d.Despues COLLATE Latin1_General_BIN2
                WHERE k.Activo = 1 ORDER BY k.Orden;
                IF @cauCat IS NULL THROW 51664, N'Causa de Modo Autónomo inválida: elige una de la lista.', 1;
                UPDATE @d SET Despues = @cauCat WHERE Campo = 'CATEGORIA';
            END;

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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 76: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- El GRANT EXECUTE es de todo el esquema inc; la funcion solo la usan los procedimientos.
IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
    DENY SELECT ON inc.tvf_AplicacionModoAutonomo TO [PROACTIVANETAD];
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 76: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.usp_Incidente_Crear', N'PROCEDURE inc.usp_Incidente_Crear', 0x0F9DC01EE35A4C964580A38052802FA48438BB92C2161977F1ED27F651B6A2C7),
    (N'inc.usp_Incidente_Editar', N'PROCEDURE inc.usp_Incidente_Editar', 0xF8081305BCAA63B7134BED883DA42FC7E10F844806B69C263E9E1AFD6E1F3B3E),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0x27FEB30D21C5D7847DFBFC7D35FA92721E87183AF4FC5FFCDC16E3DA21F0421D),
    (N'inc.usp_Historico_Exportar', N'PROCEDURE inc.usp_Historico_Exportar', 0xB1DE9F42CF142C3E91350667CFBAC8BC94A58E2831825E18B466DBD6E71E48FC),
    (N'inc.usp_Historico_Editar', N'PROCEDURE inc.usp_Historico_Editar', 0xDE92CFA23A1C411025586052BAAE50C6C14E5908415D87AB5BD5CBCD950E362D);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @nuevos int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente', N'U') AND name = N'CausaModoAutonomo'
                         AND TYPE_NAME(user_type_id) = N'nvarchar' AND max_length = 800 AND is_nullable = 1)
    + CASE WHEN OBJECT_ID(N'inc.tvf_AplicacionModoAutonomo', N'IF') IS NULL THEN 0 ELSE 1 END
    + CASE WHEN OBJECT_ID(N'inc.usp_CausasModoAutonomo', N'P') IS NULL THEN 0 ELSE 1 END;
IF @distintas = 0 AND @nuevos = 3
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    PRINT N'Migracion 76 APLICADA.';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 76: no quedo como se esperaba (%d procedimientos distintos, %d de 3 objetos nuevos); ROLLBACK de todo.', 16, 1, @distintas, @nuevos);
END;
GO
SET NOEXEC OFF;
GO
