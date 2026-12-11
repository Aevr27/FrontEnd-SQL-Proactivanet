/* =========================================================================
   sql/69_incidentes_gestion_rollback.sql - deshace sql/69: los 7 objetos
   vuelven a como los dejan sql/57, 58, 63 y 64; se quitan las tablas, el
   tipo, la funcion y los procedimientos nuevos y las columnas Notificado de
   inc.IncidenteBitacora.

   ESTADO: PROPUESTA. NO EJECUTADA. Solo en LocalDB desechable.
   Se NIEGA (y no toca nada) si ya hay cambios al Excel (inc.HistoricoCambio),
   marcas en inc.HistoricoBitacora o algun incidente marcado como notificado:
   borrarlos perderia quien vio o cambio que. Los cambios que el sitio hizo
   en crit.Incidente o en inc.Incidente NO se deshacen.
   Antes de correrlo: el sitio de antes de 69 (el nuevo pide _Editar,
   _Historico_Editar y _Bitacora_Notificar).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'69R';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'69R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 69 SIN APROBAR: declara aprobar_migracion = 69R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_Acceso', N'FUNCTION inc.tvf_Acceso', 0x7BDFFB7726C2E354A57AA78B964ACD9240CF5AB0E6AD67F55DE023F09F8AD357),
    (N'inc.usp_Incidente_Crear', N'PROCEDURE inc.usp_Incidente_Crear', 0xF37A5CE958CD9B869B5271833DA9B9FBE7EDC7373D53020A373262A59561D0D0),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0x7663CCC0B9474553F0F8A1C116A39F5B8516DEE023573602E8791FAE3CAF860E),
    (N'inc.usp_Historico_Listar', N'PROCEDURE inc.usp_Historico_Listar', 0x16E5F1BD5101C96B73653932B9EACE60318C38743F7973EDE328D3D5F06FFF40),
    (N'inc.usp_Historico_Exportar', N'PROCEDURE inc.usp_Historico_Exportar', 0x3B9E967A93E30AFB0D3AD1AF44142AA20C73F8B2780C480AF2C93203FC504620),
    (N'inc.usp_Historico_Detalle', N'PROCEDURE inc.usp_Historico_Detalle', 0xC2D2885C09D03D0E0B370C77EEBC0FD1F591A4335BD40CCFE99018438695021A),
    (N'inc.usp_Historico_Indicadores', N'PROCEDURE inc.usp_Historico_Indicadores', 0x08F9668EC84306064E7B320EC64D879F441A49E4FF8D7FA5B2E90D61E26124D5);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @datos int = CASE WHEN OBJECT_ID(N'inc.HistoricoCambio') IS NULL OR OBJECT_ID(N'inc.HistoricoBitacora') IS NULL THEN -1
                          ELSE (SELECT COUNT(*) FROM inc.HistoricoCambio) + (SELECT COUNT(*) FROM inc.HistoricoBitacora) END;
IF @datos = 0
    SET @datos = (SELECT COUNT(*) FROM inc.IncidenteBitacora WHERE Notificado = 1);
IF @distintas > 0 OR @datos <> 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @distintas > 0
        RAISERROR (N'Rollback 69: %d de los 7 objetos no estan como los deja sql/69. No se toca nada.', 16, 1, @distintas);
    ELSE IF @datos < 0
        RAISERROR (N'Rollback 69: faltan las tablas de sql/69. No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Rollback 69: ya hay %d cambios o marcas de notificado; se perderian. No se toca nada.', 16, 1, @datos);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
DROP PROCEDURE inc.usp_Bitacora_Notificar;
DROP PROCEDURE inc.usp_Historico_Editar;
DROP PROCEDURE inc.usp_Incidente_Editar;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- inc.tvf_Acceso como lo deja sql/63 ---------- */
ALTER FUNCTION inc.tvf_Acceso (@Usuario nvarchar(4000))
RETURNS TABLE
AS
RETURN
    SELECT TOP (1)
           Rol = CONVERT(varchar(12), x.Rol),
           VeRestringidos = CONVERT(bit, CASE WHEN EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Vigente(@Usuario) AS v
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- inc.usp_Incidente_Crear como lo deja sql/63 ---------- */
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
    @BitacoraObservaciones nvarchar(max)  = NULL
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
    -- Supervisor: la bitacora IM es del equipo y un restringido no lo podria
    -- volver a ver (sin VER_RESTRINGIDOS no hay excepcion de autor).
    IF @rol = 'SUPERVISOR' AND (@BitacoraEstado IS NOT NULL OR @BitacoraObservaciones IS NOT NULL)
        THROW 51655, N'La bitacora IM y sus observaciones son solo del equipo de Incidentes.', 1;
    IF @rol = 'SUPERVISOR' AND (@esSeg = 1 OR @Restringido = 1)
        THROW 51656, N'Un supervisor no registra incidentes restringidos ni de seguridad: avisa al equipo de Incidentes.', 1;
    IF @est NOT IN ('ABIERTO', 'RESUELTO') OR @tip NOT IN ('MASIVO', 'PUNTUAL', 'INFORMATIVO')
       OR @bitEst NOT IN ('APLICA', 'NA', 'REVISAR', 'OK')
        THROW 51653, N'Estado (ABIERTO o RESUELTO), tipo (MASIVO, PUNTUAL, INFORMATIVO) o bitacora (APLICA, NA, REVISAR, OK) invalido.', 1;
    IF @app IS NULL THROW 51651, N'Falta la aplicacion.', 1;
    IF @InicioImpactoUtc IS NULL THROW 51652, N'Falta el inicio del impacto.', 1;
    IF @FinImpactoUtc IS NULL AND @est <> 'ABIERTO' THROW 51652, N'Falta el fin del impacto (solo un incidente pendiente puede no tenerlo).', 1;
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
            IF @bitEst IS NOT NULL OR @bobs IS NOT NULL
                INSERT inc.IncidenteBitacora (IdIncidente, Estado, Observaciones, ModificadoPor)
                VALUES (@IdIncidente, @bitEst, @bobs, @a);
            INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle)
            VALUES (@IdIncidente, 'CREADO', @a,
                    LEFT(N'Estado ' + @est + N'; severidad ' + @sev + N'; categoria ' + UPPER(LTRIM(RTRIM(@Categoria)))
                    + N'; aplicacion ' + @app
                    + N'; afectados ' + CONVERT(nvarchar(10), (SELECT COUNT(*) FROM @Afectados))
                    + CASE WHEN @esSeg = 1 OR @Restringido = 1 THEN N'; restringido' ELSE N'' END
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- inc.usp_Incidente_Detalle como lo deja sql/63 ---------- */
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
           PuedeEditar = CASE WHEN @abierto = 1 AND (@rol IN ('COORDINADOR', 'ADMIN') OR (@rol = 'RESPONDEDOR' AND @part = 1)
                                                      OR (@rol = 'SUPERVISOR' AND i.TipoRegistro = 'SUPERVISOR')) THEN 1 ELSE 0 END,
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
        SELECT b.Estado, b.Observaciones, b.ModificadoPor, b.ModificadoUtc
        FROM inc.IncidenteBitacora AS b
        WHERE b.IdIncidente = @IdIncidente AND @visible = 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- inc.usp_Historico_Listar como lo deja sql/64 ---------- */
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
                 Estado = CONVERT(nvarchar(60), CASE WHEN i.Estado IN ('RESUELTO', 'CERRADO') THEN N'Resuelto'
                                                     WHEN i.Estado = 'CANCELADO' THEN N'Cancelado' ELSE N'Pendiente' END)) AS m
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
    -- TicketsMA solo para las filas de la pagina.
    SELECT f.IncidenteId, f.FechaInicio, f.FechaFin, f.DuracionMin, f.Tipo, f.Severidad, f.Prioridad, f.Estado,
           f.Tienda, f.TiendaNumero, f.TiendaNombre, f.CantidadSucursales, f.Aplicacion, f.Categoria,
           f.TicketPadreCodigo, f.Resolutor, f.Alcance, f.Nivel2, f.Nivel3, f.Fuente,
           TicketsMA = CASE WHEN f.Captura = 0 THEN (SELECT COUNT(*) FROM crit.TicketMA AS t WHERE t.IncidenteId = f.IncidenteId) END,
           f.Captura, f.Folio, f.Titulo, f.Restringido, f.TipoRegistro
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- inc.usp_Historico_Exportar como lo deja sql/63 ---------- */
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
                                                     WHEN i.Estado = 'CANCELADO' THEN N'Cancelado' ELSE N'Pendiente' END)) AS m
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
    -- los demas no les llega.
    IF @rol IN ('COORDINADOR', 'ADMIN')
        SELECT Captura = CONVERT(bit, 0), i.IncidenteId, i.BitacoraIM, i.Observaciones
        FROM crit.Incidente AS i
        JOIN #ids AS x ON x.IncidenteId = i.IncidenteId
        UNION ALL
        SELECT CONVERT(bit, 1), b.IdIncidente,
               CASE b.Estado WHEN 'APLICA' THEN N'Aplica' WHEN 'NA' THEN N'N/A' WHEN 'REVISAR' THEN N'Revisar' WHEN 'OK' THEN N'OK' END,
               b.Observaciones
        FROM inc.IncidenteBitacora AS b
        JOIN #cap AS c ON c.IdIncidente = b.IdIncidente;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- inc.usp_Historico_Detalle como lo deja sql/57 ---------- */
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

    -- Sin Original, Huella, CargaId, ReglasVersion ni las columnas de anulacion
    -- y de quien cargo: son del cargador, no del incidente. Sin BitacoraIM ni
    -- Observaciones: van abajo, solo para el equipo. ORDER BY Hoja, Fila
    -- empareja las dos consultas si IncidenteId se repitiera (no verificado).
    SELECT IncidenteId, Fuente, Hoja, Fila, Anio, Mes, Tipo, QuienNotifico,
           HoraIncidente, HoraAvisoIM, HoraWR, FechaInicio, FechaFin, DuracionMin,
           Tienda, TiendaNumero, TiendaNombre, CantidadSucursales,
           TicketPadre, TicketPadreCodigo, TicketsRelacionados, TicketProblema, OtroTicket,
           Prioridad, Severidad, Estado, Resolutor, Aplicacion, Categoria,
           Descripcion, Solucion, LocucionIVR, IM, SeRealizoCambio,
           C1, C2, C3, C4, AplicacionMA, CausaIM, FamiliaIM, Origen, OrigenDetalle,
           RespaldoFallo, Alcance, Intermitente, Detecto, AvisoMin, Avisos, Nivel2, Nivel3,
           CreadoEn, ModificadoEn
    FROM crit.Incidente
    WHERE IncidenteId = @IncidenteId AND Anulado = 0
    ORDER BY Hoja, Fila;

    SELECT CodigoTicket, FechaRegistro, Tienda, Motivo, MotivoFinal, SinContacto, Alcance, Nivel2, Nivel3
    FROM crit.TicketMA
    WHERE IncidenteId = @IncidenteId
    ORDER BY FechaRegistro, CodigoTicket;

    -- Bitacora del equipo (politica D-12): un resultado que a los demas no
    -- les llega, en vez de columnas en NULL que se confundirian con vacias.
    IF @rol IN ('COORDINADOR', 'ADMIN')
        SELECT BitacoraIM, Observaciones
        FROM crit.Incidente
        WHERE IncidenteId = @IncidenteId AND Anulado = 0
        ORDER BY Hoja, Fila;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- inc.usp_Historico_Indicadores como lo deja sql/58 ---------- */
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
    SELECT Activos       = ISNULL(SUM(CASE WHEN x.Estado = N'PENDIENTE' THEN 1 ELSE 0 END), 0),
           Criticos      = ISNULL(SUM(CASE WHEN x.Estado = N'PENDIENTE' AND x.Severidad = N'S1' THEN 1 ELSE 0 END), 0),
           Altos         = ISNULL(SUM(CASE WHEN x.Estado = N'PENDIENTE' AND x.Severidad = N'S2' THEN 1 ELSE 0 END), 0),
           Resueltos7    = ISNULL(SUM(CASE WHEN x.Estado = N'RESUELTO' AND x.FechaFin > @hace7 AND x.FechaFin <= @Ahora THEN 1 ELSE 0 END), 0),
           Resueltos30   = ISNULL(SUM(CASE WHEN x.Resuelto30 = 1 THEN 1 ELSE 0 END), 0),
           ResolucionMin = AVG(CASE WHEN x.Resuelto30 = 1 THEN CONVERT(decimal(12, 2), x.DuracionMin) END)
    FROM (SELECT Estado = UPPER(LTRIM(RTRIM(i.Estado))), Severidad = UPPER(LTRIM(RTRIM(i.Severidad))), i.FechaFin,
                 i.DuracionMin,
                 -- Sin duracion o negativa (fin antes del inicio en el Excel) no entra al promedio ni a su conteo.
                 Resuelto30 = CASE WHEN UPPER(LTRIM(RTRIM(i.Estado))) = N'RESUELTO' AND i.FechaFin > @hace30 AND i.FechaFin <= @Ahora
                                        AND i.DuracionMin >= 0 THEN 1 ELSE 0 END
          FROM crit.Incidente AS i
          WHERE i.Anulado = 0) AS x;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Despues de los ALTER: usp_Historico_Detalle ya no usa la funcion ni la tabla.
DROP FUNCTION inc.tvf_HistoricoVersion;
DROP TABLE inc.HistoricoCambio;
DROP TABLE inc.HistoricoBitacora;
DROP TYPE inc.CampoValorTipo;
ALTER TABLE inc.IncidenteBitacora DROP CONSTRAINT DF_IncidenteBitacora_Notificado;
ALTER TABLE inc.IncidenteBitacora DROP COLUMN Notificado, NotificadoPor, NotificadoUtc;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 69: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_Acceso', N'FUNCTION inc.tvf_Acceso', 0x317277062AB68623580795A12A62FF268C4BB1E9F64D278D365E95F404E9BC6A),
    (N'inc.usp_Incidente_Crear', N'PROCEDURE inc.usp_Incidente_Crear', 0xD84297FDC3DAA9807905FDB699B8CF4616C16A8F943893B943BFC34283CEF81B),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0x8B8D749BA65C3117B19C3EF429D3A56FAFF7DCD12591A3233CCE5A21AE0412F0),
    (N'inc.usp_Historico_Listar', N'PROCEDURE inc.usp_Historico_Listar', 0xD5E0DB9E830F18C43457BC7F3485E32FA4BFCC6CAC9DB4C37AC3F907C33AAF28),
    (N'inc.usp_Historico_Exportar', N'PROCEDURE inc.usp_Historico_Exportar', 0x2B65A9920FD71849CEA95DA4C973CB18AEF065A5E56D70B4EDD6EDA946A44B3B),
    (N'inc.usp_Historico_Detalle', N'PROCEDURE inc.usp_Historico_Detalle', 0xDB19336779A1952D539EF31CDB7C8DD777F3B1176BB7186BDEDFE85C8FD79D5C),
    (N'inc.usp_Historico_Indicadores', N'PROCEDURE inc.usp_Historico_Indicadores', 0xED9F37BDD48E6F202E9952836211F743FDA134C30A557478173E847A6E14071C);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @quedan int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.IncidenteBitacora', N'U') AND name LIKE N'Notificado%')
                    + CASE WHEN OBJECT_ID(N'inc.HistoricoBitacora') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN OBJECT_ID(N'inc.HistoricoCambio') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN TYPE_ID(N'inc.CampoValorTipo') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN OBJECT_ID(N'inc.tvf_HistoricoVersion') IS NULL THEN 0 ELSE 1 END;
IF @distintas = 0 AND @quedan = 0
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'69R', Resultado = 'DESHECHA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 69: no quedo como se esperaba (%d objetos distintos, %d restos); ROLLBACK de todo.', 16, 1, @distintas, @quedan);
END;
GO
SET NOEXEC OFF;
GO
