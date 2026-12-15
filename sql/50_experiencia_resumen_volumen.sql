/* =====================================================================================
   50_experiencia_resumen_volumen.sql - GENERADO por prototipo_resumen (historial git 8eb0059)
   (ResumenSql.Objetos; no editar a mano). NO APLICADO. NO aplicar en QA ni produccion
   sin aprobacion: crea tablas, funciones y procedimientos (no toca dbo.Tickets, ni
   el ETL, ni permisos). Rollback: 50_experiencia_resumen_volumen_rollback.sql.

   Resumen precalculado del volumen de Experiencia (SLOT, mes y TI a TI) por
   (dia, categoria cruda). Lo calcula dbo.usp_Exp_CalcularResumenVolumen despues del
   ETL; el sitio (App_Code/ExperienciaResumen.cs, con Experiencia.Resumen = 1) lo usa
   SOLO si dbo.usp_Exp_ResumenVigente dice 'ok'. Si no, lee en vivo como hoy.

   FRESCURA EN DOS NIVELES
     - En cada peticion (barato, ~0.4 s en QA): sello LIGERO = MAX(FechaUltimaCargaDW),
       COUNT_BIG(*), SUM(VersionFila), mas definiciones, version y regla. Ve cargas del
       ETL, altas, bajas y cambios de vistas/funciones.
     - Firma SHA2 de las columnas que llegan a las salidas (cara): la calcula el
       calculo antes y despues de leer (no publica si cambio, y deja INVALIDADA la
       publicada si tampoco coincide con ella) y usp_Exp_VerificarResumen (deja la
       publicada INVALIDADA si ya no coincide).
     Un UPDATE ajeno al ETL que no toque FechaUltimaCargaDW ni VersionFila se ve
     en la siguiente verificacion o el siguiente calculo, no antes.

   PUBLICACION: los datos de una generacion se copian sin publicar (nadie los lee: el
   sitio solo lee la generacion del puntero) y el puntero cambia en una transaccion
   corta. Se conservan la publicada y la anterior (lecturas en curso); el resto se
   borra en lotes de 4,000 (sin escalar a candado de tabla).

   Al final registra los hashes de las definiciones (ExpResumenDefinicion): hacerlo
   SOLO despues de que la equivalencia (qa_resumen_volumen.sql) haya pasado con las
   definiciones actuales. Si una vista o funcion cambia, el resumen deja de usarse y
   de publicarse hasta volver a validar y registrar.
   ===================================================================================== */
IF DB_NAME() NOT LIKE N'ResumenProto[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_resumen')), N'') <> N'si'
BEGIN
    RAISERROR (N'50_experiencia_resumen_volumen.sql SIN APROBAR: fuera de una base ResumenProto_ hay que declarar aprobar_resumen = si.', 16, 1);
    SET NOEXEC ON;
END;
GO
CREATE TABLE dbo.ExpResumenGeneracion (
    GeneracionId INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_ExpResumenGeneracion PRIMARY KEY,
    Estado VARCHAR(12) NOT NULL CONSTRAINT CK_ExpResumenGeneracion_Estado
        CHECK (Estado IN ('CALCULANDO', 'PUBLICADA', 'RETIRADA', 'DESCARTADA', 'FALLIDA', 'INVALIDADA')),
    Inicio DATETIME2(3) NOT NULL, Fin DATETIME2(3) NULL,
    Corte DATETIME2(0) NULL, Tickets BIGINT NULL, Versiones BIGINT NULL,
    FirmaA DECIMAL(38, 0) NULL, FirmaB DECIMAL(38, 0) NULL, VerificadaEn DATETIME2(3) NULL,
    HashDefiniciones VARBINARY(32) NULL, ReglaTi NVARCHAR(400) NOT NULL, VersionCalculo INT NOT NULL,
    FilasDia INT NULL, FilasCategoria INT NULL, Mensaje NVARCHAR(2000) NULL);

CREATE TABLE dbo.ExpResumenPublicado (
    Id TINYINT NOT NULL CONSTRAINT PK_ExpResumenPublicado PRIMARY KEY CONSTRAINT CK_ExpResumenPublicado_Id CHECK (Id = 1),
    GeneracionId INT NOT NULL CONSTRAINT FK_ExpResumenPublicado_Gen REFERENCES dbo.ExpResumenGeneracion (GeneracionId),
    Anterior INT NULL, PublicadoEn DATETIME2(3) NOT NULL);

CREATE TABLE dbo.ExpResumenDefinicion (
    Objeto SYSNAME NOT NULL CONSTRAINT PK_ExpResumenDefinicion PRIMARY KEY,
    HashEsperado VARBINARY(32) NOT NULL,
    RegistradoEn DATETIME2(0) NOT NULL CONSTRAINT DF_ExpResumenDefinicion_En DEFAULT (SYSDATETIME()));

CREATE TABLE dbo.ExpResumenCategoria (
    GeneracionId INT NOT NULL, CategoriaId INT NOT NULL,
    CategoriaCruda NVARCHAR(500) COLLATE Latin1_General_BIN2 NULL,
    Llave NVARCHAR(500) NOT NULL, EsServicioTI BIT NOT NULL, EsPermisos BIT NOT NULL,
    CONSTRAINT PK_ExpResumenCategoria PRIMARY KEY CLUSTERED (GeneracionId, CategoriaId));

CREATE TABLE dbo.ExpResumenDia (
    GeneracionId INT NOT NULL, Fecha DATE NOT NULL, CategoriaId INT NOT NULL,
    SlotInc INT NOT NULL, SlotSorInc INT NOT NULL, SlotPet INT NOT NULL, SlotSorPet INT NOT NULL, SlotTotal INT NOT NULL,
    MesInc INT NOT NULL, MesSorInc INT NOT NULL, MesPet INT NOT NULL, MesSorPet INT NOT NULL, MesTotal INT NOT NULL,
    TiPet INT NOT NULL, TiPetOat INT NOT NULL,
    CONSTRAINT PK_ExpResumenDia PRIMARY KEY CLUSTERED (GeneracionId, Fecha, CategoriaId) WITH (DATA_COMPRESSION = PAGE));
GO
/* Sello ligero de dbo.Tickets: Corte/Versiones (upsert del ETL), Tickets (altas y bajas). */
CREATE OR ALTER FUNCTION dbo.fn_Exp_SelloLigero()
RETURNS TABLE
AS RETURN
SELECT Corte = MAX(t.FechaUltimaCargaDW), Tickets = COUNT_BIG(*), Versiones = SUM(CONVERT(BIGINT, t.VersionFila)) FROM dbo.Tickets AS t;
GO
/* Firma SHA2 de las columnas que llegan a las salidas (ResumenSql.FirmaSha2Select):
   cualquier cambio, lo haga quien lo haga. Cara: nunca en una peticion del sitio. */
CREATE OR ALTER FUNCTION dbo.fn_Exp_FirmaTickets()
RETURNS TABLE
AS RETURN
SELECT Tickets = COUNT_BIG(*),
       FirmaA = SUM(CONVERT(DECIMAL(38, 0), CONVERT(BIGINT, SUBSTRING(h.H, 1, 8)))),
       FirmaB = SUM(CONVERT(DECIMAL(38, 0), CONVERT(BIGINT, SUBSTRING(h.H, 9, 8))))
FROM dbo.Tickets AS t
CROSS APPLY (SELECT H = HASHBYTES('SHA2_256',
          ISNULL(CONVERT(BINARY(2), DATALENGTH(t.CodigoTicket)) + CONVERT(VARBINARY(8000), t.CodigoTicket), 0xFFFF)
        + ISNULL(0x01 + CONVERT(BINARY(8), t.FechaRegistro), 0x00)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.Grupo)) + CONVERT(VARBINARY(8000), t.Grupo), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.Categoria)) + CONVERT(VARBINARY(8000), t.Categoria), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.TipoRelacion)) + CONVERT(VARBINARY(8000), t.TipoRelacion), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.Estado)) + CONVERT(VARBINARY(8000), t.Estado), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.FirmaSolucion)) + CONVERT(VARBINARY(8000), t.FirmaSolucion), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.Tipo)) + CONVERT(VARBINARY(8000), t.Tipo), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.Cliente)) + CONVERT(VARBINARY(8000), t.Cliente), 0xFFFF)
        + ISNULL(CONVERT(BINARY(2), DATALENGTH(t.Tienda)) + CONVERT(VARBINARY(8000), t.Tienda), 0xFFFF)
        + ISNULL(0x01 + CONVERT(BINARY(1), t.Caducada), 0x00))) AS h;
GO
/* Definiciones actuales contra las registradas. Solo dentro de los procedimientos
   (EXECUTE AS OWNER): la cuenta del sitio no necesita VIEW DEFINITION. */
CREATE OR ALTER FUNCTION dbo.fn_Exp_DefinicionesDistintas()
RETURNS TABLE
AS RETURN
SELECT Objetos = COUNT(*),
       Distintas = ISNULL(SUM(CASE WHEN a.Actual IS NULL OR a.Actual <> e.HashEsperado THEN 1 ELSE 0 END), 0),
       Firma = HASHBYTES('SHA2_256', STRING_AGG(CONVERT(VARCHAR(66), e.HashEsperado, 1), '|') WITHIN GROUP (ORDER BY e.Objeto))
FROM dbo.ExpResumenDefinicion AS e
CROSS APPLY (SELECT Actual = HASHBYTES('SHA2_256', OBJECT_DEFINITION(OBJECT_ID(e.Objeto)))) AS a;
GO
CREATE OR ALTER PROCEDURE dbo.usp_Exp_CalcularResumenVolumen
    @TiServicio NVARCHAR(200) = N'S-Servicios TI',
    @TiCliente NVARCHAR(100) = N'%OAT%',
    @TiPermisos NVARCHAR(200) = N'S-Acceso Aplicaciones - Permisos',
    -- Solo pruebas (NULL en uso normal): pausa antes del 2o sello (1) o antes de publicar (2); falla en el calculo (1) o tras copiar (2).
    @PruebaPausa CHAR(8) = NULL, @PruebaPausaEn TINYINT = NULL, @PruebaFallaEn TINYINT = NULL
WITH EXECUTE AS OWNER
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @r INT, @g INT, @i INT, @max INT, @msg NVARCHAR(2000);
    DECLARE @c0 DATETIME2(0), @n0 BIGINT, @v0 BIGINT, @a0 DECIMAL(38, 0), @b0 DECIMAL(38, 0), @m0 BIGINT;
    DECLARE @c1 DATETIME2(0), @n1 BIGINT, @v1 BIGINT, @a1 DECIMAL(38, 0), @b1 DECIMAL(38, 0), @m1 BIGINT;
    DECLARE @objs INT, @dist INT, @firmaDef VARBINARY(32);
    DECLARE @regla NVARCHAR(400) = @TiServicio + N'|' + @TiCliente + N'|' + @TiPermisos;

    -- Una corrida a la vez (ETL y a mano). Del candado de sesion se encarga SQL
    -- Server si la sesion muere.
    EXEC @r = sp_getapplock @Resource = N'ExpResumenVolumen', @LockMode = 'Exclusive', @LockOwner = 'Session', @LockTimeout = 0;
    IF @r < 0 BEGIN SELECT Resultado = 'OCUPADO', GeneracionId = CONVERT(INT, NULL); RETURN; END;

    BEGIN TRY
        -- Con el candado tomado, una CALCULANDO es de una corrida que murio.
        UPDATE dbo.ExpResumenGeneracion SET Estado = 'FALLIDA', Fin = SYSDATETIME(), Mensaje = N'interrumpida'
        WHERE Estado = 'CALCULANDO';

        SELECT @objs = Objetos, @dist = Distintas, @firmaDef = Firma FROM dbo.fn_Exp_DefinicionesDistintas();
        -- Sellos ANTES de leer: el ligero (lo que comparara el sitio) y la firma SHA2.
        SELECT @c0 = Corte, @n0 = Tickets, @v0 = Versiones FROM dbo.fn_Exp_SelloLigero();
        SELECT @m0 = Tickets, @a0 = FirmaA, @b0 = FirmaB FROM dbo.fn_Exp_FirmaTickets();
        INSERT dbo.ExpResumenGeneracion (Estado, Inicio, Corte, Tickets, Versiones, FirmaA, FirmaB, HashDefiniciones, ReglaTi, VersionCalculo)
        VALUES ('CALCULANDO', SYSDATETIME(), @c0, @n0, @v0, @a0, @b0, @firmaDef, @regla, 3);
        SET @g = SCOPE_IDENTITY();

        IF @objs = 0 OR @dist > 0
        BEGIN
            UPDATE dbo.ExpResumenGeneracion SET Estado = 'FALLIDA', Fin = SYSDATETIME(),
                   Mensaje = N'definicion: ' + CONVERT(NVARCHAR(10), @dist) + N' de ' + CONVERT(NVARCHAR(10), @objs) + N' objetos no son los registrados'
            WHERE GeneracionId = @g;
            EXEC sp_releaseapplock @Resource = N'ExpResumenVolumen', @LockOwner = 'Session';
            SELECT Resultado = 'DEFINICION', GeneracionId = @g;
            RETURN;
        END;

        CREATE TABLE #dia (Fecha DATE NOT NULL, Categoria NVARCHAR(500) COLLATE Latin1_General_BIN2 NULL,
            SlotInc INT, SlotSorInc INT, SlotPet INT, SlotSorPet INT, SlotTotal INT,
            MesInc INT, MesSorInc INT, MesPet INT, MesSorPet INT, MesTotal INT, TiPet INT, TiPetOat INT);
        INSERT #dia
        SELECT f.Fecha, f.Categoria,
               SlotInc    = SUM(CASE WHEN s.EnSlot = 1 AND x.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END),
               SlotSorInc = SUM(CASE WHEN s.EnSlot = 1 AND x.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END),
               SlotPet    = SUM(CASE WHEN s.EnSlot = 1 AND x.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END),
               SlotSorPet = SUM(CASE WHEN s.EnSlot = 1 AND x.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END),
               SlotTotal  = SUM(s.EnSlot),
               MesInc     = SUM(CASE WHEN x.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END),
               MesSorInc  = SUM(CASE WHEN x.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END),
               MesPet     = SUM(CASE WHEN x.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END),
               MesSorPet  = SUM(CASE WHEN x.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END),
               MesTotal   = COUNT(*),
               TiPet      = SUM(CASE WHEN LTRIM(RTRIM(t.Tipo)) COLLATE Latin1_General_CI_AI = N'Peticion de Servicio' THEN 1 ELSE 0 END),
               TiPetOat   = SUM(CASE WHEN LTRIM(RTRIM(t.Tipo)) COLLATE Latin1_General_CI_AI = N'Peticion de Servicio' AND (t.Cliente COLLATE Latin1_General_CI_AI LIKE @TiCliente AND NOT (ISNULL(t.Tienda, N'') LIKE N'[0-9]%' OR ISNULL(t.Tienda, N'') LIKE N'City Club%' OR ISNULL(t.Tienda, N'') LIKE N'Cedis%' OR ISNULL(t.Tienda, N'') LIKE N'Cad[ 0-9]%' OR (ISNULL(t.Tienda, N'') LIKE N'%[0-9]%' AND ISNULL(t.Tienda, N'') NOT LIKE N'%[\]%'))) THEN 1 ELSE 0 END)
        FROM dbo.vw_Tickets AS t
        CROSS APPLY (SELECT Fecha = CONVERT(DATE, t.FechaRegistro),
                            Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS f
        CROSS APPLY (SELECT TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo')) AS x
        CROSS APPLY (SELECT EnSlot = CASE WHEN t.Slot IS NOT NULL
                                           AND NOT (t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes')
                                                    AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart'
                                                    AND t.Estado <> 'Rechazada') THEN 1 ELSE 0 END) AS s
        WHERE t.FechaRegistro IS NOT NULL
          AND NOT (t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes')
                   AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart'
                   AND t.Estado <> 'Rechazada')
        GROUP BY f.Fecha, f.Categoria;
        IF @PruebaFallaEn = 1 THROW 50001, N'falla de prueba en el calculo', 1;

        CREATE TABLE #cat (CategoriaId INT NOT NULL, Categoria NVARCHAR(500) COLLATE Latin1_General_BIN2 NULL,
            Llave NVARCHAR(500) NOT NULL, EsServicioTI BIT NOT NULL, EsPermisos BIT NOT NULL);
        INSERT #cat
        SELECT CategoriaId = CONVERT(INT, ROW_NUMBER() OVER (ORDER BY d.Categoria)), d.Categoria,
               Llave = dbo.fn_NormalizaCategoria(d.Categoria COLLATE DATABASE_DEFAULT),
               EsServicioTI = CONVERT(BIT, CASE WHEN k.C1 = @TiServicio THEN 1 ELSE 0 END),
               EsPermisos = CONVERT(BIT, CASE WHEN k.C1 = @TiPermisos THEN 1 ELSE 0 END)
        FROM (SELECT DISTINCT Categoria FROM #dia) AS d
        CROSS APPLY (SELECT C1 = LTRIM(RTRIM(dbo.fn_CategoriaC1(d.Categoria COLLATE DATABASE_DEFAULT))) COLLATE Latin1_General_CI_AI) AS k;

        IF @PruebaPausaEn = 1 WAITFOR DELAY @PruebaPausa;

        -- Si los tickets cambiaron mientras se leian (lo haya hecho el ETL o no), el
        -- calculo pudo ver un estado intermedio: no se publica (la siguiente corrida
        -- lo rehace). Sin RCSI ni SNAPSHOT en QA, comparar antes y despues es lo que
        -- da una foto consistente. Limite: un cambio que se revierte por completo
        -- entre los dos sellos no se ve.
        SELECT @c1 = Corte, @n1 = Tickets, @v1 = Versiones FROM dbo.fn_Exp_SelloLigero();
        SELECT @m1 = Tickets, @a1 = FirmaA, @b1 = FirmaB FROM dbo.fn_Exp_FirmaTickets();
        IF EXISTS (SELECT @c0, @n0, @v0, @m0, @a0, @b0 EXCEPT SELECT @c1, @n1, @v1, @m1, @a1, @b1)
        BEGIN
            UPDATE dbo.ExpResumenGeneracion SET Estado = 'DESCARTADA', Fin = SYSDATETIME(),
                   Mensaje = N'los tickets cambiaron durante el calculo' WHERE GeneracionId = @g;
            -- La firma de despues ya es la verificacion de la publicada: si tampoco
            -- coincide con ella, se invalida aqui mismo. Si no, el sitio seguiria en
            -- la anterior (su sello ligero no ve un cambio ajeno al ETL) hasta que
            -- corriera usp_Exp_VerificarResumen.
            UPDATE x SET Estado = 'INVALIDADA', Mensaje = N'la firma de los tickets ya no coincide (calculo descartado)'
            FROM dbo.ExpResumenGeneracion AS x
            JOIN dbo.ExpResumenPublicado AS p ON p.GeneracionId = x.GeneracionId AND p.Id = 1
            WHERE x.Estado = 'PUBLICADA'
              AND EXISTS (SELECT x.Corte, x.Tickets, x.Versiones, x.Tickets, x.FirmaA, x.FirmaB
                          EXCEPT SELECT @c1, @n1, @v1, @m1, @a1, @b1);
            EXEC sp_releaseapplock @Resource = N'ExpResumenVolumen', @LockOwner = 'Session';
            SELECT Resultado = 'DESCARTADA', GeneracionId = @g;
            RETURN;
        END;

        -- Copia sin publicar, en lotes: nadie lee @g hasta que el puntero lo diga.
        INSERT dbo.ExpResumenCategoria (GeneracionId, CategoriaId, CategoriaCruda, Llave, EsServicioTI, EsPermisos)
        SELECT @g, CategoriaId, Categoria, Llave, EsServicioTI, EsPermisos FROM #cat;

        SELECT n = IDENTITY(INT, 1, 1), d.CategoriaId, d.Fecha, d.SlotInc, d.SlotSorInc, d.SlotPet, d.SlotSorPet, d.SlotTotal,
               d.MesInc, d.MesSorInc, d.MesPet, d.MesSorPet, d.MesTotal, d.TiPet, d.TiPetOat
        INTO #fin
        FROM (SELECT d.*, c.CategoriaId FROM #dia AS d JOIN #cat AS c ON c.Categoria = d.Categoria
              UNION ALL   -- NULL aparte: un OR en el JOIN obligaria a nested loops
              SELECT d.*, c.CategoriaId FROM #dia AS d JOIN #cat AS c ON c.Categoria IS NULL AND d.Categoria IS NULL) AS d;
        IF (SELECT COUNT(*) FROM #fin) <> (SELECT COUNT(*) FROM #dia)
            THROW 50003, N'categorias sin llave: el resumen quedaria incompleto', 1;
        SELECT @i = 0, @max = ISNULL(MAX(n), 0) FROM #fin;
        WHILE @i < @max
        BEGIN
            INSERT dbo.ExpResumenDia (GeneracionId, Fecha, CategoriaId, SlotInc, SlotSorInc, SlotPet, SlotSorPet, SlotTotal,
                                      MesInc, MesSorInc, MesPet, MesSorPet, MesTotal, TiPet, TiPetOat)
            SELECT @g, Fecha, CategoriaId, SlotInc, SlotSorInc, SlotPet, SlotSorPet, SlotTotal,
                   MesInc, MesSorInc, MesPet, MesSorPet, MesTotal, TiPet, TiPetOat
            FROM #fin WHERE n > @i AND n <= @i + 4000;
            SET @i += 4000;
        END;
        IF @PruebaFallaEn = 2 THROW 50002, N'falla de prueba despues de copiar', 1;
        IF @PruebaPausaEn = 2 WAITFOR DELAY @PruebaPausa;

        -- Publicar: puntero y estado juntos, nada mas.
        BEGIN TRAN;
            UPDATE dbo.ExpResumenPublicado SET Anterior = GeneracionId, GeneracionId = @g, PublicadoEn = SYSDATETIME() WHERE Id = 1;
            IF @@ROWCOUNT = 0
                INSERT dbo.ExpResumenPublicado (Id, GeneracionId, Anterior, PublicadoEn) VALUES (1, @g, NULL, SYSDATETIME());
            -- La anterior deja de ser vigente aqui mismo; sus filas se quedan (lecturas en curso).
            UPDATE dbo.ExpResumenGeneracion SET Estado = 'RETIRADA' WHERE Estado = 'PUBLICADA' AND GeneracionId <> @g;
            UPDATE dbo.ExpResumenGeneracion SET Estado = 'PUBLICADA', Fin = SYSDATETIME(), VerificadaEn = SYSDATETIME(),
                   FilasDia = (SELECT COUNT(*) FROM #fin), FilasCategoria = (SELECT COUNT(*) FROM #cat)
            WHERE GeneracionId = @g;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @msg = ERROR_MESSAGE();
        IF @g IS NOT NULL
            UPDATE dbo.ExpResumenGeneracion SET Estado = 'FALLIDA', Fin = SYSDATETIME(), Mensaje = @msg
            WHERE GeneracionId = @g AND Estado = 'CALCULANDO';
        EXEC sp_releaseapplock @Resource = N'ExpResumenVolumen', @LockOwner = 'Session';
        THROW;
    END CATCH;

    -- Retiro: se quedan las filas de la publicada y de la anterior (lecturas en
    -- curso); las de las demas (retiradas, fallidas, descartadas) se borran.
    WHILE 1 = 1
    BEGIN
        DELETE TOP (4000) d FROM dbo.ExpResumenDia AS d
        WHERE NOT EXISTS (SELECT 1 FROM dbo.ExpResumenPublicado AS p WHERE d.GeneracionId = p.GeneracionId OR d.GeneracionId = p.Anterior);
        IF @@ROWCOUNT = 0 BREAK;
    END;
    WHILE 1 = 1
    BEGIN
        DELETE TOP (4000) c FROM dbo.ExpResumenCategoria AS c
        WHERE NOT EXISTS (SELECT 1 FROM dbo.ExpResumenPublicado AS p WHERE c.GeneracionId = p.GeneracionId OR c.GeneracionId = p.Anterior);
        IF @@ROWCOUNT = 0 BREAK;
    END;

    EXEC sp_releaseapplock @Resource = N'ExpResumenVolumen', @LockOwner = 'Session';
    SELECT Resultado = 'PUBLICADA', GeneracionId = @g;
END;
GO
/* Lo que pregunta el sitio en cada peticion (App_Code/ExperienciaResumen.cs). Devuelve
   SIEMPRE el sello ligero actual (es la llave de la cache del sitio: una sola pasada por
   dbo.Tickets) y GeneracionId solo si Razon = 'ok': generacion publicada y no
   invalidada, misma version y regla que el sitio, definiciones registradas que siguen
   siendo las actuales, y mismo sello ligero. Puntero = la generacion apuntada aunque no
   se use: entra en la llave de la cache en vivo, para que lo calculado en vivo antes de
   invalidarla no se sirva despues. NO calcula la firma SHA2. */
CREATE OR ALTER PROCEDURE dbo.usp_Exp_ResumenVigente
    @VersionCalculo INT, @ReglaTi NVARCHAR(400)
WITH EXECUTE AS OWNER
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @g INT, @estado VARCHAR(12), @gv INT, @regla NVARCHAR(400), @hd VARBINARY(32), @c DATETIME2(0), @n BIGINT, @v BIGINT;
    DECLARE @ac DATETIME2(0), @an BIGINT, @av BIGINT;
    DECLARE @razon VARCHAR(20) = 'ok';
    SELECT @ac = Corte, @an = Tickets, @av = Versiones FROM dbo.fn_Exp_SelloLigero();
    SELECT @g = p.GeneracionId, @estado = g.Estado, @gv = g.VersionCalculo, @regla = g.ReglaTi, @hd = g.HashDefiniciones,
           @c = g.Corte, @n = g.Tickets, @v = g.Versiones
    FROM dbo.ExpResumenPublicado AS p
    JOIN dbo.ExpResumenGeneracion AS g ON g.GeneracionId = p.GeneracionId
    WHERE p.Id = 1;

    IF @g IS NULL SET @razon = 'sin_publicar';
    ELSE IF @estado = 'INVALIDADA' SET @razon = 'invalidada';
    ELSE IF @estado <> 'PUBLICADA' SET @razon = 'sin_publicar';
    ELSE IF @gv <> @VersionCalculo SET @razon = 'version';
    ELSE IF @regla COLLATE Latin1_General_BIN2 <> @ReglaTi COLLATE Latin1_General_BIN2 SET @razon = 'regla';
    ELSE IF EXISTS (SELECT 1 FROM dbo.fn_Exp_DefinicionesDistintas() WHERE Objetos = 0 OR Distintas > 0 OR Firma <> @hd OR @hd IS NULL)
        SET @razon = 'definicion';
    ELSE IF EXISTS (SELECT @c, @n, @v EXCEPT SELECT @ac, @an, @av)
        SET @razon = 'sello';

    SELECT GeneracionId = CASE WHEN @razon = 'ok' THEN @g END, Razon = @razon, Puntero = @g,
           HoySql = CAST(DATEADD(HOUR, -6, SYSUTCDATETIME()) AS DATE), Corte = @ac, Tickets = @an, Versiones = @av;
END;
GO
/* Verificacion con la firma SHA2 (para correr entre calculos, p. ej. a la media hora;
   programarla es otra aprobacion). Si la publicada ya no coincide con los tickets
   -aunque el sello ligero si- la deja INVALIDADA: el sitio lee en vivo hasta el
   siguiente calculo. No recalcula. Comparte el candado del calculo: si hay uno
   corriendo devuelve OCUPADO (ese calculo ya compara su propia firma). */
CREATE OR ALTER PROCEDURE dbo.usp_Exp_VerificarResumen
WITH EXECUTE AS OWNER
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @r INT, @g INT, @c DATETIME2(0), @n BIGINT, @v BIGINT, @a DECIMAL(38, 0), @b DECIMAL(38, 0);
    DECLARE @c1 DATETIME2(0), @n1 BIGINT, @v1 BIGINT, @m1 BIGINT, @a1 DECIMAL(38, 0), @b1 DECIMAL(38, 0);
    EXEC @r = sp_getapplock @Resource = N'ExpResumenVolumen', @LockMode = 'Exclusive', @LockOwner = 'Session', @LockTimeout = 0;
    IF @r < 0 BEGIN SELECT Resultado = 'OCUPADO', GeneracionId = CONVERT(INT, NULL); RETURN; END;
    BEGIN TRY
        SELECT @g = g.GeneracionId, @c = g.Corte, @n = g.Tickets, @v = g.Versiones, @a = g.FirmaA, @b = g.FirmaB
        FROM dbo.ExpResumenPublicado AS p
        JOIN dbo.ExpResumenGeneracion AS g ON g.GeneracionId = p.GeneracionId AND g.Estado = 'PUBLICADA'
        WHERE p.Id = 1;
        IF @g IS NULL
        BEGIN
            EXEC sp_releaseapplock @Resource = N'ExpResumenVolumen', @LockOwner = 'Session';
            SELECT Resultado = 'SIN_PUBLICAR', GeneracionId = CONVERT(INT, NULL);
            RETURN;
        END;
        SELECT @c1 = Corte, @n1 = Tickets, @v1 = Versiones FROM dbo.fn_Exp_SelloLigero();
        SELECT @m1 = Tickets, @a1 = FirmaA, @b1 = FirmaB FROM dbo.fn_Exp_FirmaTickets();
        IF EXISTS (SELECT @c, @n, @v, @n, @a, @b EXCEPT SELECT @c1, @n1, @v1, @m1, @a1, @b1)
        BEGIN
            UPDATE dbo.ExpResumenGeneracion SET Estado = 'INVALIDADA', Mensaje = N'la firma de los tickets ya no coincide (verificacion)'
            WHERE GeneracionId = @g AND Estado = 'PUBLICADA';
            EXEC sp_releaseapplock @Resource = N'ExpResumenVolumen', @LockOwner = 'Session';
            SELECT Resultado = 'INVALIDADA', GeneracionId = @g;
            RETURN;
        END;
        UPDATE dbo.ExpResumenGeneracion SET VerificadaEn = SYSDATETIME() WHERE GeneracionId = @g;
        EXEC sp_releaseapplock @Resource = N'ExpResumenVolumen', @LockOwner = 'Session';
        SELECT Resultado = 'VIGENTE', GeneracionId = @g;
    END TRY
    BEGIN CATCH
        EXEC sp_releaseapplock @Resource = N'ExpResumenVolumen', @LockOwner = 'Session';
        THROW;
    END CATCH;
END;
GO
/* Registro de definiciones: la foto de lo validado. Volver a correr SOLO tras validar
   de nuevo la equivalencia (cambia la firma: las generaciones anteriores dejan de valer). */
DELETE dbo.ExpResumenDefinicion;
INSERT dbo.ExpResumenDefinicion (Objeto, HashEsperado)
SELECT v.Objeto, HASHBYTES('SHA2_256', OBJECT_DEFINITION(OBJECT_ID(v.Objeto)))
FROM (VALUES (N'dbo.vw_Tickets'), (N'dbo.vw_TicketsSlotsBase'), (N'dbo.vw_TicketsMesBase'), (N'dbo.vw_TBSlotCAT'), (N'dbo.vw_TBMesCAT'), (N'dbo.fn_NormalizaCategoria'), (N'dbo.fn_CategoriaC1'), (N'dbo.fn_TicketAplica'), (N'dbo.fn_Exp_SelloLigero'), (N'dbo.fn_Exp_FirmaTickets'), (N'dbo.usp_Exp_CalcularResumenVolumen')) AS v(Objeto);
GO
/* Permisos (cuentas reales; NO se ejecutan aqui):
   GRANT SELECT  ON dbo.ExpResumenDia                   TO [cuenta_del_sitio];
   GRANT SELECT  ON dbo.ExpResumenCategoria             TO [cuenta_del_sitio];
   GRANT EXECUTE ON dbo.usp_Exp_ResumenVigente          TO [cuenta_del_sitio];
   GRANT EXECUTE ON dbo.usp_Exp_CalcularResumenVolumen  TO [cuenta_del_etl];
   GRANT EXECUTE ON dbo.usp_Exp_VerificarResumen        TO [cuenta_del_etl];  */
