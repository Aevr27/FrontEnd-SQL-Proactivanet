/* =========================================================================
   sql/62_incidentes_vista_unica.sql - una sola lista de incidentes: el
   historico del Excel (crit.Incidente) y lo capturado en el sitio
   (inc.Incidente), con los mismos filtros, paginas y descarga.
                         ROLLBACK: 62_incidentes_vista_unica_rollback.sql

   ESTADO: APLICADA EN QA 2026-12-09 (por el usuario). En QA la lista dio
   544 (crit.Incidente.IncidenteId es IDENTITY): lo corrige sql/64.
   Prueba: IncidentesHistoricoCentralSqlLocalDbSmoke.

   QUE CAMBIA (una transaccion; 0 tablas, 0 datos, sin GRANT)
     inc.usp_Historico_Listar y inc.usp_Historico_Exportar reciben
     @OffsetMin (opcional). Con el, suman los incidentes capturados que quien
     pide puede ver (restringidos como en usp_Incidente_Listar), con los
     valores del Excel: severidad S1-S4, estado Pendiente / Resuelto /
     Cancelado, tipo Masivo / Puntual / Informativo, fechas en hora de
     Mexico. Columnas nuevas: Captura (1 = capturado), Folio, Titulo,
     Restringido (en la lista); Captura y Folio (en la descarga y su
     bitacora). 51646 si el desfase no es de -840 a 840.
     Sin @OffsetMin todo queda como en sql/60 y sql/61 (solo el Excel).

   COMPATIBILIDAD
     - Sitio de antes con esta migracion: no manda @OffsetMin; igual que hoy.
     - Sitio nuevo sin esta migracion: la base rechaza @OffsetMin (8145) y
       el sitio repite sin el; muestra solo el Excel y avisa que faltan los
       capturados.
     ORDEN DE DESPLIEGUE: indiferente.

   REQUISITOS
     - inc.usp_Historico_Listar como lo deja sql/60 y
       inc.usp_Historico_Exportar como lo deja sql/61 (huellas).
     - inc.Incidente con las columnas de sql/59; inc.IncidenteBitacora;
       inc.IncidenteParticipante; dbo.UsuariosAdmin.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'62';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'62'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 62 SIN APROBAR: declara aprobar_migracion = 62 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @def nvarchar(max) = CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Listar')));
DECLARE @lista int = CASE WHEN ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(@def,
                              NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Listar', @def), 0), 2147483647),
                              NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0xE6C5BCD6F0BEF5B9478EF16F1E5C03C199A58FA94489C2B5BDEAA9620ADE916C THEN 1 ELSE 0 END;
SET @def = CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Exportar')));
DECLARE @exporta int = CASE WHEN ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(@def,
                              NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Exportar', @def), 0), 2147483647),
                              NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0x2CFD43E57C8C0C19443FD641BFD31EBCB83044EE13F78BC75EB9580389BE0BBE THEN 1 ELSE 0 END;
DECLARE @columnas int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente', N'U')
                         AND name IN (N'Tipo', N'QuienNotifico', N'Aplicacion', N'CategoriaRuta', N'Ubicacion', N'CantidadSucursales', N'TicketPadre', N'TicketsRelacionados', N'TicketProblema', N'OtroTicket', N'Resolutor', N'Solucion', N'LocucionIvr', N'OcurrioUtc', N'AvisoImUtc', N'WarRoomUtc', N'FinImpactoUtc', N'DuracionMin'));
DECLARE @tablas int = CASE WHEN OBJECT_ID(N'inc.IncidenteBitacora', N'U') IS NOT NULL
                            AND OBJECT_ID(N'inc.IncidenteParticipante', N'U') IS NOT NULL
                            AND OBJECT_ID(N'dbo.UsuariosAdmin', N'U') IS NOT NULL THEN 1 ELSE 0 END;
IF @lista = 0 OR @exporta = 0 OR @columnas <> 18 OR @tablas = 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @lista = 0
        RAISERROR (N'Migracion 62: inc.usp_Historico_Listar no esta o no es el de sql/60. No se toca nada.', 16, 1);
    ELSE IF @exporta = 0
        RAISERROR (N'Migracion 62: inc.usp_Historico_Exportar no esta o no es el de sql/61. No se toca nada.', 16, 1);
    ELSE IF @columnas <> 18
        RAISERROR (N'Migracion 62: a inc.Incidente le faltan columnas de sql/59 (%d de 18). No se toca nada.', 16, 1, @columnas);
    ELSE
        RAISERROR (N'Migracion 62: falta inc.IncidenteBitacora, inc.IncidenteParticipante o dbo.UsuariosAdmin. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 62: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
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
    @OffsetMin    int = NULL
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
           Restringido = CONVERT(bit, 0)
    INTO #filtro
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
    DECLARE @total int = @@ROWCOUNT;

    -- Capturados en el sitio (sql/62), visibles como en usp_Incidente_Listar.
    -- #cap: los del periodo, antes de texto y filtros (de ahi las opciones).
    SELECT i.IdIncidente, i.Folio, i.Titulo, i.Restringido, i.DuracionMin, i.CantidadSucursales, i.Ubicacion,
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
      AND (i.Restringido = 0 OR @ve = 1 OR i.CreadoPor = @a
             OR EXISTS (SELECT 1 FROM inc.IncidenteParticipante AS p
                        WHERE p.IdIncidente = i.IdIncidente AND p.Usuario = @a AND p.RetiradoUtc IS NULL))
      AND m.Ini >= @Desde AND m.Ini < @Hasta;
    INSERT #filtro (IncidenteId, FechaInicio, FechaFin, DuracionMin, Tipo, Severidad, Estado, Tienda, CantidadSucursales,
                    Aplicacion, Categoria, TicketPadreCodigo, Resolutor, Fuente, Captura, Folio, Titulo, Restringido)
    SELECT c.IdIncidente, c.Ini, c.Fin, c.DuracionMin, c.Tipo, c.Severidad, c.Estado, c.Ubicacion, c.CantidadSucursales,
           c.Aplicacion, c.CategoriaRuta, c.TicketPadre, c.Resolutor, 'SITIO', 1, c.Folio, c.Titulo, c.Restringido
    FROM #cap AS c
    WHERE (@t IS NULL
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
           f.Captura, f.Folio, f.Titulo, f.Restringido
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 62: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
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
    @OffsetMin    int = NULL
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
    DECLARE @n int = @@ROWCOUNT;

    -- Capturados en el sitio (sql/62): mismas reglas que en la lista, con
    -- las columnas de la hoja. IM = quien lo registro (su nombre si esta en
    -- el directorio).
    SELECT c.*
    INTO #cap
    FROM (SELECT i.IdIncidente, i.Folio, i.Titulo, i.Ubicacion, i.TicketPadre, i.Aplicacion, i.CategoriaRuta,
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
            AND (i.Restringido = 0 OR @ve = 1 OR i.CreadoPor = @a
             OR EXISTS (SELECT 1 FROM inc.IncidenteParticipante AS p
                        WHERE p.IdIncidente = i.IdIncidente AND p.Usuario = @a AND p.RetiradoUtc IS NULL))) AS c
    WHERE c.Ini >= @Desde AND c.Ini < @Hasta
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
           i.OtroTicket, i.IM
    FROM crit.Incidente AS i
    JOIN #ids AS x ON x.IncidenteId = i.IncidenteId
    UNION ALL
    SELECT CONVERT(bit, 1), c.Folio,
           c.IdIncidente, c.Tipo, c.QuienNotifico, NULL, c.HoraIncidente, c.HoraAvisoIM, c.HoraWR,
           c.Ini, c.Fin, c.DuracionMin, c.Ubicacion, c.CantidadSucursales,
           c.TicketPadre, c.TicketsRelacionados, NULL, c.Severidad, c.Estado, c.Resolutor,
           c.Aplicacion, c.CategoriaRuta, c.Descripcion, c.Solucion, c.LocucionIVR, c.TicketProblema,
           c.OtroTicket, c.IM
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 62: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @def nvarchar(max) = CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Listar')));
DECLARE @lista int = CASE WHEN ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(@def,
                              NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Listar', @def), 0), 2147483647),
                              NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0xC11677A5B2049B02DC9A21D2010F1467DD7DD2C1B9DE483BF428255053575809 THEN 1 ELSE 0 END;
SET @def = CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Exportar')));
IF @lista = 1 AND ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(@def,
                              NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Exportar', @def), 0), 2147483647),
                              NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0xC0185D3A7F661F84A4D4C3DE1C0A5B21CDAAA4F03C7757AE421F6CB55672E6F8
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'62', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 62: no quedo como se esperaba; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
