/* =========================================================================
   sql/59_incidentes_captura_excel.sql - el alta de incidentes captura los
   campos del Excel de incidentes criticos (hoja vigente, docs/
   INCIDENTES_MODELO_OPERATIVO_EXCEL.md §3.1 y §4), con las respuestas
   recomendadas de ese documento para D-02 a D-10.
                         ROLLBACK: 59_incidentes_captura_excel_rollback.sql

   ESTADO: APLICADA el 2026-12-08 en Tickets_Proactivanet (AZVMBDCENTRALQA),
   que es la base que usa el sitio (no hay otro ambiente); segun el usuario,
   salida no guardada.
   Antes solo se corrio en bases DESECHABLES de LocalDB (GestionAdminPrueba_*):
   IncidentesHistoricoCentralSqlLocalDbSmoke.

   QUE CAMBIA (una transaccion)
     inc.Incidente
       - Titulo pasa a opcional (D-04): el Excel no tiene titulo.
       - Columnas nuevas, todas NULL (las filas ya capturadas no las tienen):
         Tipo, QuienNotifico, Aplicacion, CategoriaRuta, Ubicacion,
         CantidadSucursales, TicketPadre, TicketsRelacionados, TicketProblema,
         OtroTicket, Resolutor, Solucion, LocucionIvr, OcurrioUtc, AvisoImUtc,
         WarRoomUtc, FinImpactoUtc y DuracionMin (calculada, persistida, en
         minutos; igual que crit.Incidente.DuracionMin).
       - Severidad y Categoria siguen obligatorias: la lista y el detalle las
         unen con INNER JOIN y Categoria decide "Seguridad = restringido".
     inc.IncidenteBitacora (nueva, 1:1): Bitacora IM y sus observaciones,
       solo para COORDINADOR / ADMIN, como BitacoraIM del historico (sql/57). Tabla aparte para que ninguna consulta de
       inc.Incidente las devuelva por descuido. DENY a la cuenta del sitio.
     inc.usp_Incidente_Crear (ALTER; los parametros nuevos tienen default)
       - Exige aplicacion e inicio; fin tambien, salvo estado ABIERTO (D-09);
         fin >= inicio; nada en el futuro (+10 min); segundos en cero, para
         que DuracionMin cuente minutos exactos.
       - Estado inicial ABIERTO ("Pendiente" del Excel) o RESUELTO (D-02);
         sin estado = ABIERTO, como antes. RESUELTO escribe ResueltoUtc = fin
         del impacto: el KPI "Resueltos 7 dias" cuenta por cuando termino,
         no por cuando se capturo.
       - Bitacora: se guarda en inc.IncidenteBitacora (solo el equipo crea).
     inc.usp_Incidente_Detalle (ALTER)
       - Resultado 1: las columnas nuevas al final (lo demas igual).
       - Resultado 5 (nuevo): la bitacora, solo para COORDINADOR / ADMIN.
     inc.usp_Incidente_Sugerencias (nuevo): valores ya usados en el Excel
       (crit.Incidente) para aplicacion, quien notifico, resolutor, tienda y
       categoria, como sugerencias del formulario (texto libre; D-06/D-07:
       el catalogo con alta queda para cuando el equipo revise la semilla).
     inc.usp_Incidente_Listar (ALTER): Tipo, Aplicacion, Ubicacion,
       FinImpactoUtc y DuracionMin al final de cada fila (la lista los usa
       cuando no hay titulo). Filtros, orden y resumen, igual.

   SIN CAMBIO: _Actualizar (la edicion de los campos nuevos es otra entrega), _Asignar, roles y permisos existentes.

   ERRORES (THROW) nuevos
     51650 fin antes del inicio            51651 falta la aplicacion
     51652 falta inicio o fin              51653 tipo, estado o bitacora invalido
     51654 cantidad de sucursales o tickets relacionados fuera de rango
     51609 (ya existia) ahora cubre tambien los textos nuevos.

   REQUISITOS
     - usp_Incidente_Crear y _Listar como los deja sql/51 y
       usp_Incidente_Detalle como lo deja sql/56 (huellas).
     - inc.Incidente sin las columnas nuevas; inc.IncidenteBitacora y
       inc.usp_Incidente_Sugerencias no existen.
     - crit.Incidente con Aplicacion, QuienNotifico, Resolutor, Tienda,
       Categoria y Anulado.
   ORDEN DE DESPLIEGUE: esta migracion ANTES del sitio que captura los campos
   nuevos (contra la version de sql/51 ese sitio no puede registrar: 8145).
   El sitio de antes, con esta migracion, no puede registrar (no manda
   aplicacion: 51651); ver y asignar siguen igual.
   Rollback: 59R solo mientras nadie haya capturado con los campos nuevos
   (se niega si hay datos en ellos, bitacora o titulos vacios).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'59';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'59'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 59 SIN APROBAR: declara aprobar_migracion = 59 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.usp_Incidente_Crear', N'PROCEDURE inc.usp_Incidente_Crear', 0x9EFA356C4F7A74BF37DF8BF8C85BCB9840BCEEF5676063888DF1C6CDBAA8B684),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0xB7481505BEFF8910C905CA3F8FA6E14BAB7F1870787F3CDAF04CE842D62A3327),
    (N'inc.usp_Incidente_Listar', N'PROCEDURE inc.usp_Incidente_Listar', 0x9D7DF71E2A8A6EA00C9FB572DC5724C7DA7FD13530EA70CC94F90FC43432C001);
-- Huella = SHA2_256 del texto desde "PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @nuevos int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente', N'U')
                       AND name IN (N'Tipo', N'Aplicacion', N'FinImpactoUtc', N'DuracionMin', N'Solucion'))
                    + CASE WHEN OBJECT_ID(N'inc.IncidenteBitacora') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN OBJECT_ID(N'inc.usp_Incidente_Sugerencias') IS NULL THEN 0 ELSE 1 END;
DECLARE @titulo int = (SELECT COUNT(*) FROM sys.check_constraints WHERE parent_object_id = OBJECT_ID(N'inc.Incidente', N'U') AND name = N'CK_Incidente_Titulo');
DECLARE @crit int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'crit.Incidente', N'U')
                     AND name IN (N'Aplicacion', N'QuienNotifico', N'Resolutor', N'Tienda', N'Categoria', N'Anulado'));
IF @distintas > 0 OR @nuevos > 0 OR @titulo <> 1 OR @crit <> 6
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @distintas > 0
        RAISERROR (N'Migracion 59: %d de los 3 procedimientos (Crear y Listar de sql/51, Detalle de sql/56) cambiaron o faltan. No se toca nada.', 16, 1, @distintas);
    ELSE IF @nuevos > 0
        RAISERROR (N'Migracion 59: ya hay %d objetos o columnas de esta migracion. No se toca nada.', 16, 1, @nuevos);
    ELSE IF @titulo <> 1
        RAISERROR (N'Migracion 59: inc.Incidente no tiene CK_Incidente_Titulo como lo deja sql/51. No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 59: a crit.Incidente le faltan columnas para las sugerencias (%d de 6). No se toca nada.', 16, 1, @crit);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. inc.Incidente ---------- */
ALTER TABLE inc.Incidente DROP CONSTRAINT CK_Incidente_Titulo;
ALTER TABLE inc.Incidente ALTER COLUMN Titulo nvarchar(200) NULL;
ALTER TABLE inc.Incidente ADD CONSTRAINT CK_Incidente_Titulo CHECK (Titulo IS NULL OR LEN(LTRIM(RTRIM(Titulo))) > 0);
ALTER TABLE inc.Incidente ADD
    Tipo                varchar(12)    NULL CONSTRAINT CK_Incidente_Tipo CHECK (Tipo IN ('MASIVO', 'PUNTUAL', 'INFORMATIVO')),
    QuienNotifico       nvarchar(80)   NULL,
    Aplicacion          nvarchar(120)  NULL,
    CategoriaRuta       nvarchar(400)  NULL,
    Ubicacion           nvarchar(200)  NULL,
    CantidadSucursales  int            NULL CONSTRAINT CK_Incidente_Sucursales CHECK (CantidadSucursales BETWEEN 0 AND 5000),
    TicketPadre         nvarchar(400)  NULL,
    TicketsRelacionados int            NULL CONSTRAINT CK_Incidente_TicketsRel CHECK (TicketsRelacionados >= 0),
    TicketProblema      nvarchar(100)  NULL,
    OtroTicket          nvarchar(200)  NULL,
    Resolutor           nvarchar(150)  NULL,
    Solucion            nvarchar(4000) NULL,
    LocucionIvr         bit            NULL,
    OcurrioUtc          datetime2(0)   NULL,
    AvisoImUtc          datetime2(0)   NULL,
    WarRoomUtc          datetime2(0)   NULL,
    FinImpactoUtc       datetime2(0)   NULL,
    -- DATEDIFF cuenta fronteras de minuto: exacto porque _Crear guarda segundos en cero.
    DuracionMin AS DATEDIFF(MINUTE, InicioImpactoUtc, FinImpactoUtc) PERSISTED,
    CONSTRAINT CK_Incidente_Intervalo CHECK (FinImpactoUtc IS NULL OR InicioImpactoUtc IS NULL OR FinImpactoUtc >= InicioImpactoUtc);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. Bitacora privada del equipo ---------- */
CREATE TABLE inc.IncidenteBitacora
(
    IdIncidente   int            NOT NULL CONSTRAINT PK_IncidenteBitacora PRIMARY KEY CLUSTERED
                                 CONSTRAINT FK_IncidenteBitacora_Incidente REFERENCES inc.Incidente (IdIncidente),
    Estado        varchar(10)    NULL CONSTRAINT CK_IncidenteBitacora_Estado CHECK (Estado IN ('APLICA', 'NA', 'REVISAR', 'OK')),
    Observaciones nvarchar(4000) NULL,
    ModificadoPor nvarchar(256)  NOT NULL,
    ModificadoUtc datetime2(0)   NOT NULL CONSTRAINT DF_IncidenteBitacora_Modificado DEFAULT (SYSUTCDATETIME())
);
IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
    DENY SELECT, INSERT, UPDATE, DELETE ON inc.IncidenteBitacora TO [PROACTIVANETAD];
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. Alta ---------- */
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
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@a) WHERE Rol IN ('COORDINADOR', 'ADMIN'))
        THROW 51601, N'Solo un coordinador o administrador del modulo puede registrar incidentes.', 1;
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
                                  LocucionIvr, OcurrioUtc, AvisoImUtc, WarRoomUtc)
            VALUES (@t, @d, @sev, @idCat, @est, CASE WHEN @esSeg = 1 THEN 1 ELSE ISNULL(@Restringido, 0) END, @i,
                    @ini, @fin, CASE WHEN @est = 'RESUELTO' THEN @fin END, @a, @Token,
                    @tip, @not, @app, @ruta, @ubi, @CantidadSucursales,
                    @tp, @TicketsRelacionados, @tprob, @otro, @res, @sol,
                    @LocucionIvr, @ocu, @avi, @wr);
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
                    + CASE WHEN @esSeg = 1 OR @Restringido = 1 THEN N'; restringido' ELSE N'' END, 500));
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 4. Detalle ---------- */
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
    SELECT @visible = CASE WHEN i.Restringido = 0 OR @ve = 1 OR i.CreadoPor = @a OR @part = 1 THEN 1 ELSE 0 END,
           @abierto = CASE WHEN i.Estado IN ('CERRADO', 'CANCELADO') THEN 0 ELSE 1 END
    FROM inc.Incidente AS i WHERE i.IdIncidente = @IdIncidente;

    SELECT i.IdIncidente, i.Folio, i.Titulo, i.Descripcion, i.Severidad, SeveridadNombre = s.Nombre,
           Categoria = c.Clave, CategoriaNombre = c.Nombre, c.EsSeguridad, i.Estado, i.Restringido,
           i.ImpactoNegocio, i.InicioImpactoUtc, i.Origen, i.CreadoPor, i.CreadoUtc, i.ModificadoPor, i.ModificadoUtc,
           i.ResueltoUtc, i.CerradoUtc, Version = CONVERT(binary(8), i.Version),
           PuedeEditar = CASE WHEN @abierto = 1 AND (@rol IN ('COORDINADOR', 'ADMIN') OR (@rol = 'RESPONDEDOR' AND @part = 1)) THEN 1 ELSE 0 END,
           PuedeAsignar = CASE WHEN @abierto = 1 AND @rol IN ('COORDINADOR', 'ADMIN') THEN 1 ELSE 0 END,
           i.Tipo, i.QuienNotifico, i.Aplicacion, i.CategoriaRuta, i.Ubicacion, i.CantidadSucursales,
           i.TicketPadre, i.TicketsRelacionados, i.TicketProblema, i.OtroTicket, i.Resolutor, i.Solucion,
           i.LocucionIvr, i.OcurrioUtc, i.AvisoImUtc, i.WarRoomUtc, i.FinImpactoUtc, i.DuracionMin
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 4b. Lista: tipo, aplicacion, ubicacion, fin y duracion al final de cada fila ---------- */
ALTER PROCEDURE inc.usp_Incidente_Listar
    @Actor       nvarchar(4000),
    @Severidades inc.ClaveTipo READONLY,
    @Estados     inc.ClaveTipo READONLY,
    @Categorias  inc.ClaveTipo READONLY,
    @DesdeUtc    datetime2(0) = NULL,
    @HastaUtc    datetime2(0) = NULL,
    @Maximo      int = 500
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @rol varchar(12), @ve bit;
    SELECT @rol = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rol IS NULL THROW 51601, N'Sin rol en el modulo de incidentes.', 1;
    IF @Maximo IS NULL OR @Maximo < 1 OR @Maximo > 1000 SET @Maximo = 500;

    DECLARE @vis TABLE (IdIncidente int NOT NULL PRIMARY KEY);
    INSERT @vis (IdIncidente)
    SELECT i.IdIncidente
    FROM inc.Incidente AS i
    WHERE i.Restringido = 0 OR @ve = 1 OR i.CreadoPor = @a
       OR EXISTS (SELECT 1 FROM inc.IncidenteParticipante AS p
                  WHERE p.IdIncidente = i.IdIncidente AND p.Usuario = @a AND p.RetiradoUtc IS NULL);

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
           i.Tipo, i.Aplicacion, i.Ubicacion, i.FinImpactoUtc, i.DuracionMin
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 5. Sugerencias para el formulario ----------
   Los 300 valores mas usados de cada campo en el Excel, sin espacios de
   sobra. Solo el equipo (es quien captura). */
CREATE PROCEDURE inc.usp_Incidente_Sugerencias
    @Actor nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@Actor) WHERE Rol IN ('COORDINADOR', 'ADMIN'))
        THROW 51601, N'Solo un coordinador o administrador del modulo puede registrar incidentes.', 1;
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @ok int =
      (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente', N'U')
       AND name IN (N'Tipo', N'QuienNotifico', N'Aplicacion', N'CategoriaRuta', N'Ubicacion', N'CantidadSucursales', N'TicketPadre',
                    N'TicketsRelacionados', N'TicketProblema', N'OtroTicket', N'Resolutor', N'Solucion', N'LocucionIvr',
                    N'OcurrioUtc', N'AvisoImUtc', N'WarRoomUtc', N'FinImpactoUtc', N'DuracionMin'))
    + (SELECT COUNT(*) FROM sys.parameters WHERE object_id = OBJECT_ID(N'inc.usp_Incidente_Crear') AND name IN (N'@Aplicacion', N'@BitacoraEstado'))
    + CASE WHEN CHARINDEX(N'inc.IncidenteBitacora', OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Incidente_Detalle'))) > 0 THEN 1 ELSE 0 END
    + CASE WHEN OBJECT_ID(N'inc.usp_Incidente_Sugerencias', N'P') IS NOT NULL THEN 1 ELSE 0 END
    + CASE WHEN CHARINDEX(N'i.Aplicacion', OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Incidente_Listar'))) > 0 THEN 1 ELSE 0 END
    + CASE WHEN OBJECT_ID(N'inc.IncidenteBitacora', N'U') IS NOT NULL THEN 1 ELSE 0 END
    + (SELECT CASE WHEN is_nullable = 1 THEN 1 ELSE 0 END FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente', N'U') AND name = N'Titulo');
IF @ok = 25
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'59', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 59: no quedo como se esperaba (%d de 25); ROLLBACK de todo.', 16, 1, @ok);
END;
GO
SET NOEXEC OFF;
GO
