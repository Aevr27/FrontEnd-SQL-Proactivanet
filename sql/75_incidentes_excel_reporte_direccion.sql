/* =========================================================================
   sql/75_incidentes_excel_reporte_direccion.sql - resalta en la lista el
   registro del Excel hoja "Masivo 2026", fila 867 (Carta Porte, 14/12/2026
   07:14) como "Se reporta a Direccion".
                         ROLLBACK: 75_incidentes_excel_reporte_direccion_rollback.sql

   ESTADO: PROPUESTA. NO APLICADA EN QA. Solo LocalDB:
   tools/tests/IncidentesGestionSqlLocalDbSmoke.cs (seccion P).

   REGLAS (usuario, 2026-12-15)
     - Solo este registro: el Excel ya no recibe registros nuevos, asi que
       no hay casilla en el sitio para marcar otros.
     - Como en lo capturado (sql/74): el resaltado lo ve todo el que ve la
       lista; quien y cuando, solo el equipo.

   QUE CAMBIA (una transaccion; sin tablas ni columnas)
     INSERT de una fila en inc.HistoricoCambio: Campo REPORTE_DIRECCION,
       No -> Si, Actor = la cuenta que corre el script.
     ALTER inc.usp_Historico_Listar (texto de sql/74): ReporteDireccion = 1
       tambien en el Excel con esa marca; la marca no cuenta como "Editado".
     ALTER inc.usp_Historico_Detalle (texto de sql/69): el cambio
       REPORTE_DIRECCION no llega a quien no es del equipo.

   REQUISITOS: sql/74 (huella de usp_Historico_Listar) y sql/69 (huella de
     usp_Historico_Detalle); exactamente un registro vigente en esa hoja,
     fila y hora de inicio; ninguna marca REPORTE_DIRECCION previa. Si algo
     no cuadra, se niega sin tocar nada.
   ORDEN DE DESPLIEGUE: indiferente. Cualquier sitio que ya resalte lo de
     sql/74 resalta tambien este; ningun cambio en el sitio.
   Rollback: 75R borra la marca (con su quien y cuando) y deja los dos
     procedimientos como estaban.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'75';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'75'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 75 SIN APROBAR: declara aprobar_migracion = 75 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
-- Huella = SHA2_256 del texto desde "PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @listar int = CASE WHEN ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Listar'))),
                       NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Listar', CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Listar')))), 0), 2147483647),
                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0x5223E507A42705C3F493BC0FCA7EAEBA964EA90A99B7A45174F0AE44DC618007 THEN 1 ELSE 0 END;
DECLARE @detalle int = CASE WHEN ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Detalle'))),
                       NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Detalle', CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Detalle')))), 0), 2147483647),
                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0x755B505A91D09D54E48FC16E3BF551308084331DF816C55248793D0F3340F8E1 THEN 1 ELSE 0 END;
DECLARE @registros int = (SELECT COUNT(*) FROM crit.Incidente
    WHERE Hoja = N'Masivo 2026' AND Fila = 867 AND Anulado = 0
      AND FechaInicio >= '2026-12-14T07:14:00' AND FechaInicio < '2026-12-14T07:15:00');
DECLARE @marcas int = (SELECT COUNT(*) FROM inc.HistoricoCambio WITH (UPDLOCK, HOLDLOCK) WHERE Campo = 'REPORTE_DIRECCION');
IF @listar = 0 OR @detalle = 0 OR @registros <> 1 OR @marcas > 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @listar = 0
        RAISERROR (N'Migracion 75: inc.usp_Historico_Listar no esta como la deja sql/74. No se toca nada.', 16, 1);
    ELSE IF @detalle = 0
        RAISERROR (N'Migracion 75: inc.usp_Historico_Detalle no esta como la deja sql/69. No se toca nada.', 16, 1);
    ELSE IF @registros <> 1
        RAISERROR (N'Migracion 75: %d registros vigentes en Masivo 2026 fila 867 del 14/12/2026 07:14 (se espera 1). No se toca nada.', 16, 1, @registros);
    ELSE
        RAISERROR (N'Migracion 75: ya hay %d marcas REPORTE_DIRECCION. No se toca nada.', 16, 1, @marcas);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 75: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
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
    -- cuenta, ni la marca de Direccion. ReporteDireccion (sql/74): va a
    -- todos los que ven la lista, sin quien ni cuando, que siguen siendo del
    -- equipo (usuario, 2026-12-15). En el Excel (sql/75) es el ultimo cambio
    -- REPORTE_DIRECCION de inc.HistoricoCambio: el libro no tiene la columna.
    SELECT f.IncidenteId, f.FechaInicio, f.FechaFin, f.DuracionMin, f.Tipo, f.Severidad, f.Prioridad, f.Estado,
           f.Tienda, f.TiendaNumero, f.TiendaNombre, f.CantidadSucursales, f.Aplicacion, f.Categoria,
           f.TicketPadreCodigo, f.Resolutor, f.Alcance, f.Nivel2, f.Nivel3, f.Fuente,
           TicketsMA = CASE WHEN f.Captura = 0 THEN (SELECT COUNT(*) FROM crit.TicketMA AS t WHERE t.IncidenteId = f.IncidenteId) END,
           f.Captura, f.Folio, f.Titulo, f.Restringido, f.TipoRegistro,
           Editado = CONVERT(bit, CASE WHEN f.Captura = 0 AND EXISTS (SELECT 1 FROM inc.HistoricoCambio AS h WHERE h.IncidenteId = f.IncidenteId AND h.Campo NOT IN ('NOTIFICADO', 'REPORTE_DIRECCION'))
                                       THEN 1 ELSE 0 END),
           ReporteDireccion = CONVERT(bit, CASE WHEN f.Captura = 1 AND EXISTS (SELECT 1 FROM inc.IncidenteBitacora AS b
                                                                               WHERE b.IdIncidente = f.IncidenteId AND b.ReporteDireccion = 1)
                                                  OR f.Captura = 0 AND (SELECT TOP (1) h.Despues FROM inc.HistoricoCambio AS h
                                                                        WHERE h.IncidenteId = f.IncidenteId AND h.Campo = 'REPORTE_DIRECCION'
                                                                        ORDER BY h.IdCambio DESC) = N'Si'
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 75: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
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
    DECLARE @equipo bit = CASE WHEN @rol IN ('COORDINADOR', 'ADMIN') THEN 1 ELSE 0 END;

    -- Sin Original, Huella, CargaId, ReglasVersion ni las columnas de anulacion
    -- y de quien cargo: son del cargador, no del incidente. Sin BitacoraIM ni
    -- Observaciones: van abajo, solo para el equipo.
    SELECT i.IncidenteId, i.Fuente, i.Hoja, i.Fila, i.Anio, i.Mes, i.Tipo, i.QuienNotifico,
           i.HoraIncidente, i.HoraAvisoIM, i.HoraWR, i.FechaInicio, i.FechaFin, i.DuracionMin,
           i.Tienda, i.TiendaNumero, i.TiendaNombre, i.CantidadSucursales,
           i.TicketPadre, i.TicketPadreCodigo, i.TicketsRelacionados, i.TicketProblema, i.OtroTicket,
           i.Prioridad, i.Severidad, i.Estado, i.Resolutor, i.Aplicacion, i.Categoria,
           i.Descripcion, i.Solucion, i.LocucionIVR, i.IM, i.SeRealizoCambio,
           i.C1, i.C2, i.C3, i.C4, i.AplicacionMA, i.CausaIM, i.FamiliaIM, i.Origen, i.OrigenDetalle,
           i.RespaldoFallo, i.Alcance, i.Intermitente, i.Detecto, i.AvisoMin, i.Avisos, i.Nivel2, i.Nivel3,
           i.CreadoEn, i.ModificadoEn,
           VersionEdicion = v.Version, PuedeEditar = @equipo
    FROM crit.Incidente AS i
    CROSS APPLY inc.tvf_HistoricoVersion(i.IncidenteId) AS v
    WHERE i.IncidenteId = @IncidenteId AND i.Anulado = 0;

    SELECT CodigoTicket, FechaRegistro, Tienda, Motivo, MotivoFinal, SinContacto, Alcance, Nivel2, Nivel3
    FROM crit.TicketMA
    WHERE IncidenteId = @IncidenteId
    ORDER BY FechaRegistro, CodigoTicket;

    -- Quien y cuando de la marca: el ultimo cambio NOTIFICADO que la puso.
    SELECT i.BitacoraIM, i.Observaciones, Notificado = CONVERT(bit, m.Marcado),
           NotificadoPor = CASE WHEN m.Marcado = 1 THEN u.Actor END, NotificadoUtc = CASE WHEN m.Marcado = 1 THEN u.FechaUtc END
    FROM crit.Incidente AS i
    CROSS APPLY (SELECT Marcado = CASE WHEN LTRIM(RTRIM(i.BitacoraIM)) = N'Notificado' THEN 1 ELSE 0 END) AS m
    OUTER APPLY (SELECT TOP (1) c.Actor, c.FechaUtc FROM inc.HistoricoCambio AS c
                 WHERE c.IncidenteId = i.IncidenteId AND c.Campo = 'NOTIFICADO' AND c.Despues = N'Notificado'
                 ORDER BY c.IdCambio DESC) AS u
    WHERE i.IncidenteId = @IncidenteId AND i.Anulado = 0 AND @equipo = 1;

    -- REPORTE_DIRECCION (sql/75): quien y cuando son solo del equipo, como en
    -- lo capturado (sql/74).
    SELECT TOP (200) c.IdCambio, c.Campo, c.Antes, c.Despues, c.Actor, c.FechaUtc
    FROM inc.HistoricoCambio AS c
    WHERE c.IncidenteId = @IncidenteId AND (@equipo = 1 OR c.Campo NOT IN ('OBSERVACIONES', 'NOTIFICADO', 'REPORTE_DIRECCION'))
    ORDER BY c.IdCambio DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 75: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
INSERT inc.HistoricoCambio (IncidenteId, Hoja, Fila, Campo, Antes, Despues, Actor)
SELECT IncidenteId, Hoja, Fila, 'REPORTE_DIRECCION', N'No', N'Si', UPPER(ORIGINAL_LOGIN())
FROM crit.Incidente
    WHERE Hoja = N'Masivo 2026' AND Fila = 867 AND Anulado = 0
      AND FechaInicio >= '2026-12-14T07:14:00' AND FechaInicio < '2026-12-14T07:15:00';
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 75: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF NOT (ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Listar'))),
                       NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Listar', CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Listar')))), 0), 2147483647),
                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0x714FD2437AAB231C57F0C4C85822700F17860664655F56F0CE838FC9F7184CB8
        AND ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Detalle'))),
                       NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Detalle', CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Detalle')))), 0), 2147483647),
                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0x8683B4541F31A048211558B8277C3DC458914680988950DA5C8C1506308C499C
        AND (SELECT COUNT(*) FROM inc.HistoricoCambio WHERE Campo = 'REPORTE_DIRECCION') = 1)
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 75: el resultado no es el esperado. Se deshizo todo.', 16, 1);
    SET NOEXEC ON;
END;
GO
COMMIT;
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
PRINT N'Migracion 75: APLICADA.';
GO
SET NOEXEC OFF;
GO
