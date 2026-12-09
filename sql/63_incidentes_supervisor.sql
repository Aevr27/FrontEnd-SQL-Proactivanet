/* =========================================================================
   sql/63_incidentes_supervisor.sql - rol SUPERVISOR en Gestion de incidentes
   y el tipo de registro de cada incidente capturado (equipo de Incidentes o
   supervisor).
                         ROLLBACK: 63_incidentes_supervisor_rollback.sql

   ESTADO: PROPUESTA. NO EJECUTADA. Solo se corrio en bases DESECHABLES de
   LocalDB (GestionAdminPrueba_*): IncidentesSupervisorSqlLocalDbSmoke.

   REGLAS (decididas por el usuario 2026-12-09)
     - SUPERVISOR ve todo lo que no es restringido y registra. Lo que registra
       queda SIEMPRE como registro de supervisor. Actualiza cualquier registro
       de supervisor y ningun registro del equipo. No asigna ni administra
       roles. No ve la bitacora IM ni sus observaciones (Excel ni capturados).
     - Restringidos: un supervisor los ve solo con INCIDENTES.VER_RESTRINGIDOS;
       sin el no hay excepcion por haberlo registrado o participar. No
       registra restringidos ni de seguridad (51656).
     - COORDINADOR / ADMIN: registran como equipo de Incidentes, actualizan y
       asignan en todos, tambien en los de supervisor, sin cambiar su tipo.
     - LECTOR, RESPONDEDOR, COORDINADOR y ADMIN no cambian en nada mas.
     - KPIs: inc.usp_Incidente_Listar cuenta un solo tipo; por omision el del
       equipo (lo de siempre). El sitio suma el Excel solo a ese.

   TRES CONCEPTOS DISTINTOS
     CreadoPor (quien lo registro), TipoRegistro (de quien es el registro,
     por el rol al registrarlo) e inc.IncidenteParticipante (a quien se
     asigno). Asignar o editar no toca TipoRegistro.

   QUE CAMBIA (una transaccion; ningun dato existente cambia)
     inc.Incidente.TipoRegistro varchar(12) NOT NULL DEFAULT 'INCIDENTES',
       CHECK INCIDENTES | SUPERVISOR. Lo ya capturado queda INCIDENTES.
     inc.tr_Incidente_TipoRegistro: un UPDATE que lo cambie falla (51659),
       venga de un procedimiento o de un UPDATE a mano.
     adm.RolModulo: INCIDENTES.SUPERVISOR (nivel 2; un rol de nivel por
       cuenta y modulo, como los demas).
     ALTER de inc.tvf_Acceso, usp_Incidente_Crear / _Detalle / _Listar /
       _Sugerencias / _Actualizar / _Asignar y usp_Historico_Listar /
       _Exportar. Parametros nuevos con default: el sitio de antes llama
       igual. Columnas nuevas solo al final de cada resultado.

   ERRORES (THROW) nuevos
     51655 supervisor con bitacora IM     51656 supervisor y restringido
     51657 tipo de registro invalido      51658 supervisor asignado a un
     51659 TipoRegistro no se cambia            registro del equipo

   REQUISITOS
     - sql/62 aplicada (huellas de los 9 objetos como los dejan 51, 54, 59
       y 62). Va DESPUES de 62, y 62 despues de desplegar su sitio.
     - Sin TipoRegistro, sin el trigger y sin INCIDENTES.SUPERVISOR.
   ORDEN DE DESPLIEGUE: el sitio de antes funciona con 63 (los supervisores
   aun no tendrian rol). El sitio nuevo sin 63: la lista y los KPIs por
   omision siguen; filtrar por supervisor responde 501.
   Rollback: 63R solo mientras no haya registros ni asignaciones de
   supervisor (se niega y no toca nada).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'63';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'63'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 63 SIN APROBAR: declara aprobar_migracion = 63 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_Acceso', N'FUNCTION inc.tvf_Acceso', 0x36C601E9D705945106EFA88E57C38F0062A491AE54AE4B213BB9D90A63EA729D),
    (N'inc.usp_Incidente_Crear', N'PROCEDURE inc.usp_Incidente_Crear', 0x53F931A429ED757DB51949C89ADFE8BA968719F4B67A3CD0CB415F0BA17A1579),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0x7AA61A9BFB24B92E56D883135E130BAFC40970D26C9ADC40C15EC70EA9F74F43),
    (N'inc.usp_Incidente_Listar', N'PROCEDURE inc.usp_Incidente_Listar', 0x43E458F9995BC156463682BEDCF5155ED145B7867CA7569653E0D94FAE04608D),
    (N'inc.usp_Incidente_Sugerencias', N'PROCEDURE inc.usp_Incidente_Sugerencias', 0xEFD69F2349B53D81439DD6E36CCCD3146098800B668B0D1DFEA4F52840446AB1),
    (N'inc.usp_Incidente_Actualizar', N'PROCEDURE inc.usp_Incidente_Actualizar', 0xC136E9D84E7763B6B27E926F8E55B77E09EDA7A95A261667CDB0A1574B284A05),
    (N'inc.usp_Incidente_Asignar', N'PROCEDURE inc.usp_Incidente_Asignar', 0x332DB333F9073CD9913BD87429B6B5909E9BC7B8F2490C6CCD73845DB8529BAC),
    (N'inc.usp_Historico_Listar', N'PROCEDURE inc.usp_Historico_Listar', 0xC11677A5B2049B02DC9A21D2010F1467DD7DD2C1B9DE483BF428255053575809),
    (N'inc.usp_Historico_Exportar', N'PROCEDURE inc.usp_Historico_Exportar', 0xC0185D3A7F661F84A4D4C3DE1C0A5B21CDAAA4F03C7757AE421F6CB55672E6F8);
-- Huella = SHA2_256 del texto desde "PROCEDURE nombre" (o "FUNCTION"), sin retornos, saltos, tabuladores ni espacios.
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @nuevos int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente', N'U') AND name = N'TipoRegistro')
                    + CASE WHEN OBJECT_ID(N'inc.tr_Incidente_TipoRegistro', N'TR') IS NULL THEN 0 ELSE 1 END
                    + (SELECT COUNT(*) FROM adm.RolModulo AS r JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
                       WHERE m.Codigo = 'INCIDENTES' AND r.Codigo = 'SUPERVISOR');
DECLARE @modulo int = (SELECT COUNT(*) FROM adm.Modulo WHERE Codigo = 'INCIDENTES');
IF @distintas > 0 OR @nuevos > 0 OR @modulo <> 1
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @distintas > 0
        RAISERROR (N'Migracion 63: %d de los 9 objetos no estan como los dejan sql/51, 54, 59 y 62 (falta sql/62?). No se toca nada.', 16, 1, @distintas);
    ELSE IF @nuevos > 0
        RAISERROR (N'Migracion 63: ya hay %d objetos de esta migracion. No se toca nada.', 16, 1, @nuevos);
    ELSE
        RAISERROR (N'Migracion 63: no existe el modulo INCIDENTES (sql/53). No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. inc.Incidente.TipoRegistro ---------- */
ALTER TABLE inc.Incidente ADD TipoRegistro varchar(12) NOT NULL
    CONSTRAINT DF_Incidente_TipoRegistro DEFAULT ('INCIDENTES')
    CONSTRAINT CK_Incidente_TipoRegistro CHECK (TipoRegistro IN ('INCIDENTES', 'SUPERVISOR'));
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. TipoRegistro no cambia despues del alta ----------
   Con un trigger y no solo en los procedimientos: tambien un UPDATE a mano
   (la cuenta del sitio ya tiene DENY UPDATE sobre la tabla). */
CREATE TRIGGER inc.tr_Incidente_TipoRegistro ON inc.Incidente
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF UPDATE(TipoRegistro)
       AND EXISTS (SELECT 1 FROM inserted AS i JOIN deleted AS d ON d.IdIncidente = i.IdIncidente
                   WHERE i.TipoRegistro <> d.TipoRegistro)
        THROW 51659, N'El tipo de registro (equipo de Incidentes o supervisor) no se cambia despues del alta.', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2b. El rol ---------- */
INSERT adm.RolModulo (IdModulo, Codigo, Nombre, Descripcion, Nivel, AdministraModulo, CreadoPor)
SELECT m.IdModulo, 'SUPERVISOR', N'Supervisor',
       N'Ve incidentes y registra los suyos como registro de supervisor; actualiza registros de supervisores. Sin bitacora IM.',
       2, 0, ISNULL(NULLIF(ORIGINAL_LOGIN(), N''), N'(login desconocido)')
FROM adm.Modulo AS m WHERE m.Codigo = 'INCIDENTES';
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. inc.tvf_Acceso: SUPERVISOR es un rol de nivel mas ---------- */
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 4. Alta: SUPERVISOR registra; TipoRegistro lo pone la base ----------
   Un supervisor no manda bitacora (51655) ni registra restringidos o de
   seguridad (51656). */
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 5. Detalle: TipoRegistro; supervisor sin excepcion de autor ni
   participante en restringidos; edita solo lo de supervisores. La bitacora
   sigue solo para COORDINADOR / ADMIN. */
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 6. Lista y KPIs del sitio: un tipo de registro a la vez ---------- */
ALTER PROCEDURE inc.usp_Incidente_Listar
    @Actor       nvarchar(4000),
    @Severidades inc.ClaveTipo READONLY,
    @Estados     inc.ClaveTipo READONLY,
    @Categorias  inc.ClaveTipo READONLY,
    @DesdeUtc    datetime2(0) = NULL,
    @HastaUtc    datetime2(0) = NULL,
    @Maximo      int = 500,
    -- sql/63: los KPIs son de un solo tipo de registro; por omision, el
    -- equipo de Incidentes (lo de siempre).
    @TipoRegistro varchar(12) = 'INCIDENTES'
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @rol varchar(12), @ve bit;
    SELECT @rol = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rol IS NULL THROW 51601, N'Sin rol en el modulo de incidentes.', 1;
    IF @Maximo IS NULL OR @Maximo < 1 OR @Maximo > 1000 SET @Maximo = 500;
    IF @TipoRegistro IS NULL OR @TipoRegistro NOT IN ('INCIDENTES', 'SUPERVISOR')
        THROW 51657, N'Tipo de registro invalido: INCIDENTES o SUPERVISOR.', 1;

    DECLARE @vis TABLE (IdIncidente int NOT NULL PRIMARY KEY);
    INSERT @vis (IdIncidente)
    SELECT i.IdIncidente
    FROM inc.Incidente AS i
    WHERE i.TipoRegistro = @TipoRegistro
      AND (i.Restringido = 0 OR @ve = 1
           OR (@rol <> 'SUPERVISOR'
               AND (i.CreadoPor = @a
                    OR EXISTS (SELECT 1 FROM inc.IncidenteParticipante AS p
                               WHERE p.IdIncidente = i.IdIncidente AND p.Usuario = @a AND p.RetiradoUtc IS NULL))));

    DECLARE @fs bit = CASE WHEN EXISTS (SELECT 1 FROM @Severidades) THEN 1 ELSE 0 END;
    DECLARE @fe bit = CASE WHEN EXISTS (SELECT 1 FROM @Estados) THEN 1 ELSE 0 END;
    DECLARE @fc bit = CASE WHEN EXISTS (SELECT 1 FROM @Categorias) THEN 1 ELSE 0 END;

    DECLARE @filtrados TABLE (IdIncidente int NOT NULL PRIMARY KEY);
    INSERT @filtrados (IdIncidente)
    SELECT i.IdIncidente
    FROM inc.Incidente AS i
    JOIN @vis AS v ON v.IdIncidente = i.IdIncidente
    JOIN inc.CatCategoria AS c ON c.IdCategoria = i.IdCategoria
    WHERE (@fs = 0 OR i.Severidad IN (SELECT Clave FROM @Severidades))
      AND (@fe = 0 OR i.Estado IN (SELECT Clave FROM @Estados))
      AND (@fc = 0 OR c.Clave IN (SELECT Clave FROM @Categorias))
      AND (@DesdeUtc IS NULL OR i.CreadoUtc >= @DesdeUtc)
      AND (@HastaUtc IS NULL OR i.CreadoUtc < @HastaUtc);

    SELECT TOP (@Maximo)
           i.IdIncidente, i.Folio, i.Titulo, i.Severidad, SeveridadNombre = s.Nombre, SeveridadOrden = s.Orden,
           Categoria = c.Clave, CategoriaNombre = c.Nombre, i.Estado, i.Restringido,
           i.CreadoPor, i.CreadoUtc, i.ModificadoUtc, i.InicioImpactoUtc, i.ResueltoUtc,
           Responsable = (SELECT TOP (1) p.Usuario FROM inc.IncidenteParticipante AS p
                          WHERE p.IdIncidente = i.IdIncidente AND p.Rol = 'RESPONSABLE' AND p.RetiradoUtc IS NULL),
           Afectados = (SELECT COUNT(*) FROM inc.IncidenteAfectado AS x
                        WHERE x.IdIncidente = i.IdIncidente AND x.RetiradoUtc IS NULL),
           i.Tipo, i.Aplicacion, i.Ubicacion, i.FinImpactoUtc, i.DuracionMin, i.TipoRegistro
    FROM inc.Incidente AS i
    JOIN @filtrados AS f ON f.IdIncidente = i.IdIncidente
    JOIN inc.CatSeveridad AS s ON s.Codigo = i.Severidad
    JOIN inc.CatCategoria AS c ON c.IdCategoria = i.IdCategoria
    ORDER BY CASE WHEN i.Estado IN ('RESUELTO', 'CERRADO', 'CANCELADO') THEN 1 ELSE 0 END,
             s.Orden, i.CreadoUtc DESC, i.IdIncidente DESC;

    -- Agregado sin GROUP BY: siempre UNA fila, tambien sin incidentes (SUM NULL -> 0).
    SELECT Total      = (SELECT COUNT(*) FROM @filtrados),
           Activos    = ISNULL(SUM(CASE WHEN i.Estado IN ('ABIERTO', 'EN_ATENCION', 'MITIGADO') THEN 1 ELSE 0 END), 0),
           Criticos   = ISNULL(SUM(CASE WHEN i.Estado IN ('ABIERTO', 'EN_ATENCION', 'MITIGADO') AND i.Severidad = 'SEV1' THEN 1 ELSE 0 END), 0),
           Altos      = ISNULL(SUM(CASE WHEN i.Estado IN ('ABIERTO', 'EN_ATENCION', 'MITIGADO') AND i.Severidad = 'SEV2' THEN 1 ELSE 0 END), 0),
           Resueltos7 = ISNULL(SUM(CASE WHEN i.ResueltoUtc >= DATEADD(DAY, -7, SYSUTCDATETIME()) THEN 1 ELSE 0 END), 0)
    FROM @vis AS v
    JOIN inc.Incidente AS i ON i.IdIncidente = v.IdIncidente;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 7. Sugerencias del formulario: tambien al supervisor ---------- */
ALTER PROCEDURE inc.usp_Incidente_Sugerencias
    @Actor nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@Actor) WHERE Rol IN ('SUPERVISOR', 'COORDINADOR', 'ADMIN'))
        THROW 51601, N'Solo un supervisor, coordinador o administrador del modulo puede registrar incidentes.', 1;
    SELECT Campo, Valor
    FROM (SELECT Campo, Valor, Veces, n = ROW_NUMBER() OVER (PARTITION BY Campo ORDER BY Veces DESC, Valor)
          FROM (SELECT v.Campo, v.Valor, Veces = COUNT(*)
                FROM crit.Incidente AS i
                CROSS APPLY (VALUES ('APLICACION', LTRIM(RTRIM(i.Aplicacion))), ('NOTIFICO', LTRIM(RTRIM(i.QuienNotifico))),
                                    ('RESOLUTOR', LTRIM(RTRIM(i.Resolutor))), ('UBICACION', LTRIM(RTRIM(i.Tienda))),
                                    ('CATEGORIA', LTRIM(RTRIM(i.Categoria)))) AS v (Campo, Valor)
                WHERE i.Anulado = 0 AND NULLIF(v.Valor, N'') IS NOT NULL AND LEN(v.Valor) <= 400
                GROUP BY v.Campo, v.Valor) AS c) AS r
    WHERE n <= 300
    ORDER BY Campo, n;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 8. Actualizar: supervisor solo registros de supervisores ---------- */
ALTER PROCEDURE inc.usp_Incidente_Actualizar
    @Actor          nvarchar(4000),
    @IdIncidente    int,
    @Version        binary(8),
    @Titulo         nvarchar(4000),
    @Descripcion    nvarchar(max),
    @ImpactoNegocio nvarchar(4000),
    @VersionNueva   binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @VersionNueva = NULL;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @rol varchar(12), @ve bit;
    SELECT @rol = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rol IS NULL OR @rol NOT IN ('RESPONDEDOR', 'SUPERVISOR', 'COORDINADOR', 'ADMIN')
        THROW 51601, N'Tu rol no permite actualizar incidentes.', 1;
    DECLARE @t nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Titulo)), N'');
    DECLARE @d nvarchar(max) = NULLIF(LTRIM(RTRIM(@Descripcion)), N'');
    DECLARE @i nvarchar(4000) = NULLIF(LTRIM(RTRIM(@ImpactoNegocio)), N'');
    IF @t IS NULL THROW 51621, N'Falta el titulo.', 1;
    IF LEN(@t) > 200 OR LEN(@d) > 4000 OR LEN(@i) > 1000
        THROW 51609, N'Titulo (200), descripcion (4000) o impacto (1000) demasiado largo.', 1;

    BEGIN TRY
        BEGIN TRAN;
            DECLARE @ver binary(8), @estado varchar(12), @restr bit, @creador nvarchar(256), @tr varchar(12),
                    @tAnt nvarchar(200), @dAnt nvarchar(4000), @iAnt nvarchar(1000);
            SELECT @ver = CONVERT(binary(8), Version), @estado = Estado, @restr = Restringido, @creador = CreadoPor, @tr = TipoRegistro,
                   @tAnt = Titulo, @dAnt = Descripcion, @iAnt = ImpactoNegocio
            FROM inc.Incidente WITH (UPDLOCK, HOLDLOCK) WHERE IdIncidente = @IdIncidente;
            DECLARE @part bit = CASE WHEN EXISTS (SELECT 1 FROM inc.IncidenteParticipante
                                                  WHERE IdIncidente = @IdIncidente AND Usuario = @a AND RetiradoUtc IS NULL)
                                     THEN 1 ELSE 0 END;
            IF @ver IS NULL OR NOT (@restr = 0 OR @ve = 1 OR (@rol <> 'SUPERVISOR' AND (@creador = @a OR @part = 1)))
                THROW 51620, N'El incidente no existe.', 1;
            IF @rol = 'RESPONDEDOR' AND @part = 0
                THROW 51601, N'Solo puedes actualizar incidentes en los que participas.', 1;
            IF @rol = 'SUPERVISOR' AND @tr <> 'SUPERVISOR'
                THROW 51601, N'Un supervisor solo actualiza registros de supervisores.', 1;
            IF @Version IS NULL OR @ver <> @Version
                THROW 51607, N'Otro usuario cambio este incidente: recarga el detalle.', 1;
            IF @estado IN ('CERRADO', 'CANCELADO') THROW 51631, N'El incidente esta cerrado o cancelado.', 1;

            DECLARE @cambios nvarchar(200) = STUFF(
                  CASE WHEN @tAnt COLLATE Latin1_General_BIN2 = @t COLLATE Latin1_General_BIN2 AND DATALENGTH(@tAnt) = DATALENGTH(@t)
                       THEN N'' ELSE N', titulo' END
                + CASE WHEN (@dAnt IS NULL AND @d IS NULL)
                         OR (@dAnt COLLATE Latin1_General_BIN2 = @d COLLATE Latin1_General_BIN2 AND DATALENGTH(@dAnt) = DATALENGTH(@d))
                       THEN N'' ELSE N', descripcion' END
                + CASE WHEN (@iAnt IS NULL AND @i IS NULL)
                         OR (@iAnt COLLATE Latin1_General_BIN2 = @i COLLATE Latin1_General_BIN2 AND DATALENGTH(@iAnt) = DATALENGTH(@i))
                       THEN N'' ELSE N', impacto' END, 1, 2, N'');
            IF @cambios IS NULL OR LEN(@cambios) = 0 THROW 51608, N'Sin cambios.', 1;

            UPDATE inc.Incidente
            SET Titulo = @t, Descripcion = @d, ImpactoNegocio = @i, ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME()
            WHERE IdIncidente = @IdIncidente;
            INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle)
            VALUES (@IdIncidente, 'ACTUALIZADO', @a, N'Cambio: ' + @cambios);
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 9. Asignar: igual para quien asigna; un supervisor solo participa en
   registros de supervisores (51658). */
ALTER PROCEDURE inc.usp_Incidente_Asignar
    @Actor        nvarchar(4000),
    @IdIncidente  int,
    @Version      binary(8),
    @Usuario      nvarchar(4000),
    @Rol          varchar(30),
    @VersionNueva binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @VersionNueva = NULL;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @u nvarchar(4000) = UPPER(LTRIM(RTRIM(@Usuario)));
    DECLARE @r varchar(30) = UPPER(LTRIM(RTRIM(@Rol)));
    DECLARE @rolActor varchar(12), @ve bit;
    SELECT @rolActor = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rolActor IS NULL OR @rolActor NOT IN ('COORDINADOR', 'ADMIN')
        THROW 51601, N'Solo un coordinador o administrador del modulo puede asignar.', 1;
    IF @r IS NULL OR @r NOT IN ('RESPONSABLE', 'APOYO') THROW 51630, N'Rol de participante invalido: RESPONSABLE o APOYO.', 1;
    DECLARE @rolU varchar(12) = (SELECT Rol FROM inc.tvf_Acceso(@u));
    IF @rolU IS NULL OR @rolU NOT IN ('RESPONDEDOR', 'SUPERVISOR', 'COORDINADOR', 'ADMIN')
        THROW 51628, N'La cuenta no tiene un rol vigente que le permita atender incidentes.', 1;

    BEGIN TRY
        BEGIN TRAN;
            DECLARE @ver binary(8), @estado varchar(12), @restr bit, @creador nvarchar(256), @tr varchar(12);
            SELECT @ver = CONVERT(binary(8), Version), @estado = Estado, @restr = Restringido, @creador = CreadoPor, @tr = TipoRegistro
            FROM inc.Incidente WITH (UPDLOCK, HOLDLOCK) WHERE IdIncidente = @IdIncidente;
            IF @ver IS NULL OR NOT (@restr = 0 OR @ve = 1 OR @creador = @a
                                    OR EXISTS (SELECT 1 FROM inc.IncidenteParticipante
                                               WHERE IdIncidente = @IdIncidente AND Usuario = @a AND RetiradoUtc IS NULL))
                THROW 51620, N'El incidente no existe.', 1;
            IF @Version IS NULL OR @ver <> @Version
                THROW 51607, N'Otro usuario cambio este incidente: recarga el detalle.', 1;
            IF @estado IN ('CERRADO', 'CANCELADO') THROW 51631, N'El incidente esta cerrado o cancelado.', 1;
            IF @rolU = 'SUPERVISOR' AND @tr <> 'SUPERVISOR'
                THROW 51658, N'Un supervisor solo puede participar en registros de supervisores.', 1;
            IF EXISTS (SELECT 1 FROM inc.IncidenteParticipante WITH (UPDLOCK, HOLDLOCK)
                       WHERE IdIncidente = @IdIncidente AND Usuario = @u AND RetiradoUtc IS NULL)
                THROW 51629, N'La cuenta ya participa en este incidente.', 1;

            DECLARE @relevado nvarchar(256) = NULL;
            IF @r = 'RESPONSABLE'
            BEGIN
                SELECT @relevado = Usuario FROM inc.IncidenteParticipante WITH (UPDLOCK, HOLDLOCK)
                WHERE IdIncidente = @IdIncidente AND Rol = 'RESPONSABLE' AND RetiradoUtc IS NULL;
                UPDATE inc.IncidenteParticipante SET RetiradoPor = @a, RetiradoUtc = SYSUTCDATETIME()
                WHERE IdIncidente = @IdIncidente AND Rol = 'RESPONSABLE' AND RetiradoUtc IS NULL;
            END;
            INSERT inc.IncidenteParticipante (IdIncidente, Usuario, Rol, AsignadoPor) VALUES (@IdIncidente, @u, @r, @a);
            UPDATE inc.Incidente SET ModificadoPor = @a, ModificadoUtc = SYSUTCDATETIME() WHERE IdIncidente = @IdIncidente;
            INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle)
            VALUES (@IdIncidente, 'ASIGNADO', @a, @r + N': ' + @u
                    + CASE WHEN @relevado IS NULL THEN N'' ELSE N' (releva a ' + @relevado + N')' END);
            SELECT @VersionNueva = CONVERT(binary(8), Version) FROM inc.Incidente WHERE IdIncidente = @IdIncidente;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @VersionNueva = NULL;
        IF ERROR_NUMBER() IN (2601, 2627) THROW 51629, N'La cuenta ya participa en este incidente.', 1;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 10. Lista unica: filtro y columna TipoRegistro ---------- */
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

    SELECT i.IncidenteId, i.FechaInicio, i.FechaFin, i.DuracionMin, i.Tipo, i.Severidad, i.Prioridad, i.Estado,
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 11. Descarga: filtro y columna TipoRegistro ---------- */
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 63: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_Acceso', N'FUNCTION inc.tvf_Acceso', 0x317277062AB68623580795A12A62FF268C4BB1E9F64D278D365E95F404E9BC6A),
    (N'inc.usp_Incidente_Crear', N'PROCEDURE inc.usp_Incidente_Crear', 0xD84297FDC3DAA9807905FDB699B8CF4616C16A8F943893B943BFC34283CEF81B),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0x8B8D749BA65C3117B19C3EF429D3A56FAFF7DCD12591A3233CCE5A21AE0412F0),
    (N'inc.usp_Incidente_Listar', N'PROCEDURE inc.usp_Incidente_Listar', 0x4CFF0C991535ED626BD80A432765A90E0F16ECB6454A24D41BFD742AEBEBF844),
    (N'inc.usp_Incidente_Sugerencias', N'PROCEDURE inc.usp_Incidente_Sugerencias', 0xB9EFC5E3F5FDCF82A948765BB93495C240972EB96948B7D0351C59CD47EA914E),
    (N'inc.usp_Incidente_Actualizar', N'PROCEDURE inc.usp_Incidente_Actualizar', 0x981D74C603BCA33D43C302BF9454BEDAF4EC751E34D63CAF93D58DD3808DC4A3),
    (N'inc.usp_Incidente_Asignar', N'PROCEDURE inc.usp_Incidente_Asignar', 0xDFF884370F69D3EAC71436502AC97D678A70A906DFF5844CCCF18E89B3C296A6),
    (N'inc.usp_Historico_Listar', N'PROCEDURE inc.usp_Historico_Listar', 0x667DCDDD0D8C19EA00B18AFF956A60730BB229D47D2FE51274722691AEBF6BCB),
    (N'inc.usp_Historico_Exportar', N'PROCEDURE inc.usp_Historico_Exportar', 0x2B65A9920FD71849CEA95DA4C973CB18AEF065A5E56D70B4EDD6EDA946A44B3B);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @ok int = CASE WHEN @distintas = 0 THEN 1 ELSE 0 END
    + (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente', N'U') AND name = N'TipoRegistro' AND is_nullable = 0)
    + CASE WHEN OBJECT_ID(N'inc.tr_Incidente_TipoRegistro', N'TR') IS NOT NULL THEN 1 ELSE 0 END
    + (SELECT COUNT(*) FROM adm.RolModulo AS r JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
       WHERE m.Codigo = 'INCIDENTES' AND r.Codigo = 'SUPERVISOR' AND r.Nivel = 2 AND r.AdministraModulo = 0 AND r.Activo = 1)
    + CASE WHEN EXISTS (SELECT 1 FROM inc.Incidente WHERE TipoRegistro <> 'INCIDENTES') THEN 0 ELSE 1 END;
IF @ok = 5
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'63', Resultado = 'APLICADA', Incidentes = (SELECT COUNT(*) FROM inc.Incidente);
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 63: no quedo como se esperaba (%d de 5); ROLLBACK de todo.', 16, 1, @ok);
END;
GO
SET NOEXEC OFF;
GO
