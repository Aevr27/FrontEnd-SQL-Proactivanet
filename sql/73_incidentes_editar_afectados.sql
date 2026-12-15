/* =========================================================================
   sql/73_incidentes_editar_afectados.sql - "Que se afecto" se edita en los
   incidentes capturados en el tablero.
                         ROLLBACK: 73_incidentes_editar_afectados_rollback.sql

   ESTADO: PROPUESTA aprobada por el usuario el 2026-12-15. NO APLICADA EN QA.
   Solo LocalDB: tools/tests/IncidentesGestionSqlLocalDbSmoke.cs (seccion F).

   REGLAS (usuario, 2026-12-15)
     - Editan los afectados los mismos que editan el incidente
       (RESPONDEDOR donde participa, SUPERVISOR en registros de supervisor,
       COORDINADOR, ADMIN): son un campo mas de usp_Incidente_Editar.
     - Quitar un tipo lo retira (RetiradoPor/RetiradoUtc); no se borra.
     - TIENDA, SISTEMA y SERVICIO ya no se ofrecen: lo que ya los tiene los
       conserva o los quita; agregarlos = 51624.

   QUE CAMBIA (una transaccion; sin tablas ni columnas)
     ALTER inc.usp_Incidente_Editar: campo AFECTADOS (tipos separados por
       coma). Es el texto de sql/70 con esa unica diferencia. El cambio queda
       en la linea de tiempo ("Editado: afectados").

   REQUISITOS: sql/70 (huella de usp_Incidente_Editar) y sql/72 (SUCURSAL en
     CK_IncidenteAfectado_Tipo); sin ellas se niega y no toca nada.
   ORDEN DE DESPLIEGUE: esta migracion y despues el sitio. El sitio nuevo
     sin 73: guardar una edicion que cambie los afectados falla (51661) y
     nada se guarda. El sitio de antes con 73: todo sigue igual.
   Rollback: 73R vuelve el procedimiento a sql/70. Los afectados retirados
     o agregados mientras estuvo se quedan como estan.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'73';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'73'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 73 SIN APROBAR: declara aprobar_migracion = 73 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
-- Huella = SHA2_256 del texto desde "PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @editar int = CASE WHEN ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Incidente_Editar'))),
                       NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Incidente_Editar', CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Incidente_Editar')))), 0), 2147483647),
                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0xE10EFEF60BCB168E2B65D944BB808B370B620C555F4EB3669125EDEA3F412DAA THEN 1 ELSE 0 END;
DECLARE @suc int = CASE WHEN EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'CK_IncidenteAfectado_Tipo' AND definition LIKE N'%''SUCURSAL''%') THEN 1 ELSE 0 END;
IF @editar = 0 OR @suc = 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @editar = 0
        RAISERROR (N'Migracion 73: inc.usp_Incidente_Editar no esta como la deja sql/70. No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 73: falta sql/72 (SUCURSAL en CK_IncidenteAfectado_Tipo). No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 73: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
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
                                                    'REPORTE_DIRECCION', 'AFECTADOS'))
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
                (27, N'afectados', @afA, @afN);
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 73: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Incidente_Editar'))),
                       NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Incidente_Editar', CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Incidente_Editar')))), 0), 2147483647),
                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> 0xEDB9E136362DEE7A876D3E210FABAD66938223E091138ED4F903FA6524A37D42
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 73: el resultado no es el esperado. Se deshizo todo.', 16, 1);
    SET NOEXEC ON;
END;
GO
COMMIT;
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
PRINT N'Migracion 73: APLICADA.';
GO
SET NOEXEC OFF;
GO
