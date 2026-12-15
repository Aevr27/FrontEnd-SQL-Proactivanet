/* =========================================================================
   sql/74_incidentes_lista_reporte_direccion.sql - la lista de incidentes
   dice que incidentes capturados tienen marcado "Se reporta a Direccion",
   para resaltarlos (amarillo) en el tablero.
                         ROLLBACK: 74_incidentes_lista_reporte_direccion_rollback.sql

   ESTADO: PROPUESTA. NO APLICADA EN QA. Solo LocalDB:
   tools/tests/IncidentesGestionSqlLocalDbSmoke.cs (seccion L).

   REGLAS (usuario, 2026-12-15)
     - El resaltado lo ve todo el que ve la lista, no solo el equipo. Solo
       viaja la marca (si/no); quien y cuando siguen en el detalle, solo
       para el equipo.
     - Solo capturados: el Excel no tiene la marca (sql/70), sale 0.

   QUE CAMBIA (una transaccion; sin tablas ni columnas)
     ALTER inc.usp_Historico_Listar: columna ReporteDireccion (bit) en el
       resultado paginado. Es el texto de sql/69 con esa unica diferencia.

   REQUISITOS: sql/69 (huella de usp_Historico_Listar) y sql/70 (columna
     inc.IncidenteBitacora.ReporteDireccion); sin ellas se niega.
   ORDEN DE DESPLIEGUE: indiferente. El sitio de antes ignora la columna; el
     sitio nuevo sin 74 no resalta nada.
   Rollback: 74R en cualquier momento; no hay datos que perder.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'74';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'74'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 74 SIN APROBAR: declara aprobar_migracion = 74 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
-- Huella = SHA2_256 del texto desde "PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @listar int = CASE WHEN ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Listar'))),
                       NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Listar', CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Listar')))), 0), 2147483647),
                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0xBF6C82EF9AA569A6AB3F4FDAD1F0CDC2D15ABF99EA99D6CF68B5BC37A9EEB875 THEN 1 ELSE 0 END;
DECLARE @col int = CASE WHEN COL_LENGTH(N'inc.IncidenteBitacora', N'ReporteDireccion') IS NOT NULL THEN 1 ELSE 0 END;
IF @listar = 0 OR @col = 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @listar = 0
        RAISERROR (N'Migracion 74: inc.usp_Historico_Listar no esta como la deja sql/69. No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 74: falta sql/70 (inc.IncidenteBitacora.ReporteDireccion). No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 74: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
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
                 -- sql/69: los rotulos del formulario.
                 Estado = CONVERT(nvarchar(60), CASE WHEN i.Estado IN ('RESUELTO', 'CERRADO') THEN N'Resuelto'
                                                     WHEN i.Estado = 'CANCELADO' THEN N'Cancelado'
                                                     WHEN i.Estado = 'MITIGADO' THEN N'En monitoreo' ELSE N'En curso' END)) AS m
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
    -- TicketsMA solo para las filas de la pagina. Editado (sql/69): un
    -- registro del Excel que se cambio desde el sitio; marcar notificado no
    -- cuenta. ReporteDireccion (sql/74): solo lo capturado (el Excel no lo
    -- tiene); va a todos los que ven la lista, sin quien ni cuando, que
    -- siguen siendo del equipo (usuario, 2026-12-15).
    SELECT f.IncidenteId, f.FechaInicio, f.FechaFin, f.DuracionMin, f.Tipo, f.Severidad, f.Prioridad, f.Estado,
           f.Tienda, f.TiendaNumero, f.TiendaNombre, f.CantidadSucursales, f.Aplicacion, f.Categoria,
           f.TicketPadreCodigo, f.Resolutor, f.Alcance, f.Nivel2, f.Nivel3, f.Fuente,
           TicketsMA = CASE WHEN f.Captura = 0 THEN (SELECT COUNT(*) FROM crit.TicketMA AS t WHERE t.IncidenteId = f.IncidenteId) END,
           f.Captura, f.Folio, f.Titulo, f.Restringido, f.TipoRegistro,
           Editado = CONVERT(bit, CASE WHEN f.Captura = 0 AND EXISTS (SELECT 1 FROM inc.HistoricoCambio AS h WHERE h.IncidenteId = f.IncidenteId AND h.Campo <> 'NOTIFICADO')
                                       THEN 1 ELSE 0 END),
           ReporteDireccion = CONVERT(bit, CASE WHEN f.Captura = 1 AND EXISTS (SELECT 1 FROM inc.IncidenteBitacora AS b
                                                                               WHERE b.IdIncidente = f.IncidenteId AND b.ReporteDireccion = 1)
                                                THEN 1 ELSE 0 END)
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 74: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF NOT (ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Listar'))),
                       NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Listar', CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Listar')))), 0), 2147483647),
                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0x5223E507A42705C3F493BC0FCA7EAEBA964EA90A99B7A45174F0AE44DC618007)
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 74: el resultado no es el esperado. Se deshizo todo.', 16, 1);
    SET NOEXEC ON;
END;
GO
COMMIT;
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
PRINT N'Migracion 74: APLICADA.';
GO
SET NOEXEC OFF;
GO
