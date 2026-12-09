/* =========================================================================
   sql/59_incidentes_captura_excel_rollback.sql - deshace sql/59: quita las
   columnas del Excel de inc.Incidente, inc.IncidenteBitacora e
   inc.usp_Incidente_Sugerencias, y devuelve usp_Incidente_Crear y _Listar al
   texto de sql/51 y usp_Incidente_Detalle al de sql/56 (verbatim).

   PIERDE DATOS si se capturo con los campos nuevos; por eso se NIEGA si hay
   algun valor en ellos, alguna fila de bitacora o algun titulo vacio (el
   titulo vuelve a ser obligatorio). Tambien se niega si los 4
   procedimientos no son los que deja sql/59 (huellas).

   ORDEN: primero el sitio anterior (el nuevo no puede registrar contra
   sql/51: 8145), despues este script.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'59R';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'59R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 59 SIN APROBAR: declara aprobar_migracion = 59R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.usp_Incidente_Crear', N'PROCEDURE inc.usp_Incidente_Crear', 0x53F931A429ED757DB51949C89ADFE8BA968719F4B67A3CD0CB415F0BA17A1579),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0x7AA61A9BFB24B92E56D883135E130BAFC40970D26C9ADC40C15EC70EA9F74F43),
    (N'inc.usp_Incidente_Sugerencias', N'PROCEDURE inc.usp_Incidente_Sugerencias', 0xEFD69F2349B53D81439DD6E36CCCD3146098800B668B0D1DFEA4F52840446AB1),
    (N'inc.usp_Incidente_Listar', N'PROCEDURE inc.usp_Incidente_Listar', 0x43E458F9995BC156463682BEDCF5155ED145B7867CA7569653E0D94FAE04608D);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @datos int = 0;
IF @distintas = 0
    EXEC sys.sp_executesql N'SELECT @n = (SELECT COUNT(*) FROM inc.Incidente
        WHERE Titulo IS NULL OR Tipo IS NOT NULL OR QuienNotifico IS NOT NULL OR Aplicacion IS NOT NULL OR CategoriaRuta IS NOT NULL
           OR Ubicacion IS NOT NULL OR CantidadSucursales IS NOT NULL OR TicketPadre IS NOT NULL OR TicketsRelacionados IS NOT NULL
           OR TicketProblema IS NOT NULL OR OtroTicket IS NOT NULL OR Resolutor IS NOT NULL OR Solucion IS NOT NULL
           OR LocucionIvr IS NOT NULL OR OcurrioUtc IS NOT NULL OR AvisoImUtc IS NOT NULL OR WarRoomUtc IS NOT NULL
           OR FinImpactoUtc IS NOT NULL) + (SELECT COUNT(*) FROM inc.IncidenteBitacora);', N'@n int OUTPUT', @n = @datos OUTPUT;
IF @distintas > 0 OR @datos > 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @distintas > 0
        RAISERROR (N'Rollback 59: %d de los 4 procedimientos no estan como los deja sql/59. No se toca nada.', 16, 1, @distintas);
    ELSE
        RAISERROR (N'Rollback 59: %d incidentes o bitacoras tienen datos de los campos nuevos (o titulo vacio); se perderian. No se toca nada.', 16, 1, @datos);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
DROP PROCEDURE inc.usp_Incidente_Sugerencias;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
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
    SELECT @visible = CASE WHEN i.Restringido = 0 OR @ve = 1 OR i.CreadoPor = @a OR @part = 1 THEN 1 ELSE 0 END,
           @abierto = CASE WHEN i.Estado IN ('CERRADO', 'CANCELADO') THEN 0 ELSE 1 END
    FROM inc.Incidente AS i WHERE i.IdIncidente = @IdIncidente;

    SELECT i.IdIncidente, i.Folio, i.Titulo, i.Descripcion, i.Severidad, SeveridadNombre = s.Nombre,
           Categoria = c.Clave, CategoriaNombre = c.Nombre, c.EsSeguridad, i.Estado, i.Restringido,
           i.ImpactoNegocio, i.InicioImpactoUtc, i.Origen, i.CreadoPor, i.CreadoUtc, i.ModificadoPor, i.ModificadoUtc,
           i.ResueltoUtc, i.CerradoUtc, Version = CONVERT(binary(8), i.Version),
           PuedeEditar = CASE WHEN @abierto = 1 AND (@rol IN ('COORDINADOR', 'ADMIN') OR (@rol = 'RESPONDEDOR' AND @part = 1)) THEN 1 ELSE 0 END,
           PuedeAsignar = CASE WHEN @abierto = 1 AND @rol IN ('COORDINADOR', 'ADMIN') THEN 1 ELSE 0 END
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
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER PROCEDURE inc.usp_Incidente_Crear
    @Actor            nvarchar(4000),
    @Token            uniqueidentifier,
    @Titulo           nvarchar(4000),
    @Descripcion      nvarchar(max),
    @Severidad        varchar(30),
    @Categoria        varchar(30),
    @ImpactoNegocio   nvarchar(4000),
    @InicioImpactoUtc datetime2(0),
    @Restringido      bit,
    @Afectados        inc.AfectadoTipo READONLY,
    @IdIncidente      int       OUTPUT,
    @Version          binary(8) OUTPUT,
    @Nuevo            bit       OUTPUT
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
    IF @t IS NULL THROW 51621, N'Falta el titulo.', 1;
    IF LEN(@t) > 200 OR LEN(@d) > 4000 OR LEN(@i) > 1000
        THROW 51609, N'Titulo (200), descripcion (4000) o impacto (1000) demasiado largo.', 1;
    DECLARE @sev char(4) = (SELECT Codigo FROM inc.CatSeveridad WHERE Codigo = UPPER(LTRIM(RTRIM(@Severidad))) AND Activo = 1);
    IF @sev IS NULL THROW 51622, N'Severidad invalida.', 1;
    DECLARE @idCat smallint, @esSeg bit;
    SELECT @idCat = IdCategoria, @esSeg = EsSeguridad FROM inc.CatCategoria
    WHERE Clave = UPPER(LTRIM(RTRIM(@Categoria))) AND Activo = 1;
    IF @idCat IS NULL THROW 51623, N'Categoria invalida.', 1;
    IF @InicioImpactoUtc > DATEADD(MINUTE, 10, SYSUTCDATETIME())
        THROW 51627, N'El inicio del impacto no puede estar en el futuro.', 1;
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
            INSERT inc.Incidente (Titulo, Descripcion, Severidad, IdCategoria, Restringido, ImpactoNegocio,
                                  InicioImpactoUtc, CreadoPor, Token)
            VALUES (@t, @d, @sev, @idCat, CASE WHEN @esSeg = 1 THEN 1 ELSE ISNULL(@Restringido, 0) END, @i,
                    @InicioImpactoUtc, @a, @Token);
            SET @IdIncidente = CONVERT(int, SCOPE_IDENTITY());
            INSERT inc.IncidenteAfectado (IdIncidente, Tipo, Clave, Descripcion, AgregadoPor)
            SELECT @IdIncidente, UPPER(LTRIM(RTRIM(Tipo))), NULLIF(UPPER(LTRIM(RTRIM(Clave))), N''), LTRIM(RTRIM(Descripcion)), @a
            FROM @Afectados;
            INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle)
            VALUES (@IdIncidente, 'CREADO', @a,
                    N'Severidad ' + @sev + N'; categoria ' + UPPER(LTRIM(RTRIM(@Categoria)))
                    + N'; afectados ' + CONVERT(nvarchar(10), (SELECT COUNT(*) FROM @Afectados))
                    + CASE WHEN @esSeg = 1 OR @Restringido = 1 THEN N'; restringido' ELSE N'' END);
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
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
                        WHERE x.IdIncidente = i.IdIncidente AND x.RetiradoUtc IS NULL)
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
DROP TABLE inc.IncidenteBitacora;
ALTER TABLE inc.Incidente DROP CONSTRAINT CK_Incidente_Intervalo, CK_Incidente_Tipo, CK_Incidente_Sucursales, CK_Incidente_TicketsRel;
ALTER TABLE inc.Incidente DROP COLUMN DuracionMin;
ALTER TABLE inc.Incidente DROP COLUMN Tipo, QuienNotifico, Aplicacion, CategoriaRuta, Ubicacion, CantidadSucursales, TicketPadre,
    TicketsRelacionados, TicketProblema, OtroTicket, Resolutor, Solucion, LocucionIvr, OcurrioUtc, AvisoImUtc, WarRoomUtc, FinImpactoUtc;
ALTER TABLE inc.Incidente DROP CONSTRAINT CK_Incidente_Titulo;
ALTER TABLE inc.Incidente ALTER COLUMN Titulo nvarchar(200) NOT NULL;
ALTER TABLE inc.Incidente ADD CONSTRAINT CK_Incidente_Titulo CHECK (LEN(LTRIM(RTRIM(Titulo))) > 0);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 59: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion: textos de sql/51 y sql/56, sin restos de 59 ---------- */
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.usp_Incidente_Crear', N'PROCEDURE inc.usp_Incidente_Crear', 0x9EFA356C4F7A74BF37DF8BF8C85BCB9840BCEEF5676063888DF1C6CDBAA8B684),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0xB7481505BEFF8910C905CA3F8FA6E14BAB7F1870787F3CDAF04CE842D62A3327),
    (N'inc.usp_Incidente_Listar', N'PROCEDURE inc.usp_Incidente_Listar', 0x9D7DF71E2A8A6EA00C9FB572DC5724C7DA7FD13530EA70CC94F90FC43432C001);
DECLARE @iguales int = (SELECT COUNT(*) FROM @huellas AS h WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = h.Huella);
DECLARE @restos int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente', N'U')
                       AND name IN (N'Tipo', N'Aplicacion', N'FinImpactoUtc', N'DuracionMin', N'Solucion'))
                    + CASE WHEN OBJECT_ID(N'inc.IncidenteBitacora') IS NULL THEN 0 ELSE 1 END
                    + CASE WHEN OBJECT_ID(N'inc.usp_Incidente_Sugerencias') IS NULL THEN 0 ELSE 1 END
                    + (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente', N'U') AND name = N'Titulo' AND is_nullable = 1);
IF @iguales = 3 AND @restos = 0
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'59R', Resultado = 'APLICADO';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 59: no quedo como sql/51 + sql/56; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
