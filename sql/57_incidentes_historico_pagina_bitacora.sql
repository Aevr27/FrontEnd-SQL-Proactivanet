/* =========================================================================
   sql/57_incidentes_historico_pagina_bitacora.sql - historico (crit):
   paginas de 100 en la lista y BitacoraIM / Observaciones solo para el
   equipo de Incidentes en el detalle.
                         ROLLBACK: 57_incidentes_historico_pagina_bitacora_rollback.sql

   ESTADO: APLICADA el 2026-12-08 en Tickets_Proactivanet (AZVMBDCENTRALQA),
   que es la base que usa el sitio (no hay otro ambiente); segun el usuario,
   salida no guardada.
   Solo se corrio en bases DESECHABLES de LocalDB (GestionAdminPrueba_*):
   tools/tests/IncidentesHistoricoCentralSqlLocalDbSmoke.cs.

   QUE CAMBIA (una transaccion; ALTER de los dos procedimientos de sql/52)
     inc.usp_Historico_Detalle
       - BitacoraIM y Observaciones salen del primer resultado y van en un
         TERCER resultado que solo existe si la cuenta es del equipo: rol
         COORDINADOR o ADMIN en INCIDENTES por inc.tvf_Acceso (el ADM global
         es ADMIN ahi). Son los roles que pueden registrar incidentes
         (PermisosIncidentes.Crear). LECTOR y RESPONDEDOR no reciben ese
         resultado: el sitio no puede filtrarlo por error porque no llega.
       - Lo demas igual: mismas columnas en el mismo orden, mismos tickets.
     inc.usp_Historico_Listar
       - @Pagina (opcional). Con valor: paginas de 100 con OFFSET/FETCH sobre
         los filtros ya aplicados; < 1 = 51642; mas alla de la ultima = la
         ultima. Resumen: Total, Pagina, Paginas, PorPagina, SinFecha.
       - Sin @Pagina: lo de sql/52 (TOP @Maximo, resumen Total, Maximo,
         SinFecha). Se conserva para que el sitio de hoy siga funcionando
         entre esta migracion y el despliegue; el sitio nuevo siempre manda
         @Pagina. Quitarlo es otra migracion, cuando ya no haya sitio viejo.
       - Orden estable en los dos modos: FechaInicio DESC, IncidenteId DESC
         (y Hoja, Fila al final, sin efecto). Lo garantiza que IncidenteId
         sea unico y que la lista lea una sola tabla (crit.Incidente, sin
         JOIN; TicketsMA es un COUNT escalar): una fila por incidente, asi
         que ninguna sale en dos paginas ni se pierde mientras los datos no
         cambien. La guarda se niega si crit.Incidente no tiene un indice
         unico, habilitado y sin filtro cuya unica columna clave sea
         IncidenteId. (Hoja, Fila) no sirve: en QA su indice unico tiene
         filtro. El comentario de usp_Historico_Detalle que dice "no
         verificado" es anterior a esta evidencia; no se toca para no
         cambiar el texto de los procedimientos.

   EVIDENCIA
     Verificado en QA el 2026-12-08 (consultas de solo lectura que corrio el
     usuario en Tickets_Proactivanet, AZVMBDCENTRALQA):
       - PK_crit_Incidente: PRIMARY KEY, unica, sin filtro, sobre IncidenteId;
         0 IncidenteId repetidos en 2918 filas.
       - UX_crit_Incidente_HojaFila: unico pero CON filtro (has_filter = 1).
       - Huellas de los 2 procedimientos de sql/52 = las de esta guarda;
         inc.tvf_Acceso con Rol; GRANT EXECUTE sobre inc a PROACTIVANETAD;
         inc y crit de dbo.
     Solo probado en LocalDB (no en QA): la migracion, su rollback, la
     reaplicacion, la guarda con el indice filtrado y sin la clave unica.

   PERMISOS: sin GRANT nuevo (el EXECUTE de sql/51P cubre el esquema).
   0 tablas, 0 datos; no toca crit, dbo, adm ni roles.

   ERRORES (THROW) nuevos
     51642 pagina invalida (< 1)

   REQUISITOS
     - sql/52 aplicada tal cual (huella de sus 2 definiciones).
     - inc.tvf_Acceso con su columna Rol (sql/51 o sql/54).
     - crit.Incidente con indice unico, habilitado y sin filtro cuya unica
       columna clave es IncidenteId (en QA: PK_crit_Incidente).
   ORDEN DE DESPLIEGUE: esta migracion ANTES del sitio que pide paginas (el
   sitio nuevo manda @Pagina; contra la version de sql/52 falla con 8145).
   Rollback: 57R deja las definiciones de sql/52; el sitio nuevo deja de
   listar (falla cerrado) y el detalle vuelve a dar la bitacora a todos en
   la base, aunque el sitio nuevo la sigue quitando a quien no es equipo.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'57';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'57'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 57 SIN APROBAR: declara aprobar_migracion = 57 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.usp_Historico_Listar', N'PROCEDURE inc.usp_Historico_Listar', 0xE465484DFD4A384A14C527880730423647BE2E51100888D3DEE92AA414821EEC),
    (N'inc.usp_Historico_Detalle', N'PROCEDURE inc.usp_Historico_Detalle', 0xFCB5FCEA990AB353F4486FEB34AB2BDBBE897E160A7C6D2A1D2A79CA431CC89F);
-- Huella = SHA2_256 del texto desde "PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
-- El orden estable depende de que IncidenteId sea unico en TODA la tabla:
-- un indice unico (PK, UNIQUE o indice unico), habilitado, sin filtro y con
-- IncidenteId como su unica columna clave (las incluidas no cuentan).
DECLARE @indice int = (SELECT COUNT(*) FROM sys.indexes AS x
                       WHERE x.object_id = OBJECT_ID(N'crit.Incidente', N'U')
                         AND x.is_unique = 1 AND x.has_filter = 0 AND x.is_disabled = 0 AND x.is_hypothetical = 0
                         AND (SELECT COUNT(*) FROM sys.index_columns AS c
                              WHERE c.object_id = x.object_id AND c.index_id = x.index_id AND c.key_ordinal > 0) = 1
                         AND EXISTS (SELECT 1 FROM sys.index_columns AS c
                                     WHERE c.object_id = x.object_id AND c.index_id = x.index_id
                                       AND c.key_ordinal = 1 AND COL_NAME(c.object_id, c.column_id) = N'IncidenteId'));
DECLARE @rol int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.tvf_Acceso', N'IF') AND name = N'Rol');
IF @distintas > 0 OR @indice < 1 OR @rol <> 1
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @distintas > 0
        RAISERROR (N'Migracion 57: %d de los 2 procedimientos del historico no son los de sql/52 (faltan o cambiaron). No se toca nada.', 16, 1, @distintas);
    ELSE IF @indice < 1
        RAISERROR (N'Migracion 57: crit.Incidente no tiene un indice unico, habilitado y sin filtro sobre solo IncidenteId; el orden de las paginas no seria estable. No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 57: inc.tvf_Acceso no existe o no devuelve Rol. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 57: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER PROCEDURE inc.usp_Historico_Listar
    @Actor  nvarchar(4000),
    @Desde  date,
    @Hasta  date,
    @Texto  nvarchar(4000) = NULL,
    @Maximo int = 500,
    @Pagina int = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@Actor))
        THROW 51601, N'Tu cuenta no tiene un rol activo en Gestion de incidentes.', 1;
    IF @Desde IS NULL OR @Hasta IS NULL OR @Hasta <= @Desde OR DATEDIFF(DAY, @Desde, @Hasta) > 400
        THROW 51640, N'Periodo invalido: inicio y fin, fin despues del inicio, como mucho 400 dias.', 1;
    DECLARE @t nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Texto)), N'');
    IF LEN(@t) > 100 THROW 51641, N'El texto de busqueda pasa de 100 caracteres.', 1;
    IF @Pagina < 1 THROW 51642, N'Pagina invalida: la primera es la 1.', 1;
    -- El texto es literal: % _ [ no son comodines.
    DECLARE @patron nvarchar(4000) = N'%' + REPLACE(REPLACE(REPLACE(@t, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]') + N'%';

    SELECT i.IncidenteId, i.FechaInicio, i.FechaFin, i.DuracionMin, i.Tipo, i.Severidad, i.Prioridad, i.Estado,
           i.Tienda, i.TiendaNumero, i.TiendaNombre, i.CantidadSucursales, i.Aplicacion, i.Categoria,
           i.TicketPadreCodigo, i.Resolutor, i.Alcance, i.Nivel2, i.Nivel3, i.Fuente, i.Hoja, i.Fila
    INTO #filtro
    FROM crit.Incidente AS i
    WHERE i.Anulado = 0
      AND i.FechaInicio >= @Desde AND i.FechaInicio < @Hasta
      AND (@t IS NULL
           OR i.Tienda LIKE @patron OR i.TiendaNombre LIKE @patron OR i.TicketPadreCodigo LIKE @patron
           OR i.Aplicacion LIKE @patron OR i.Categoria LIKE @patron OR i.Tipo LIKE @patron);
    DECLARE @total int = @@ROWCOUNT;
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
        ORDER BY f.FechaInicio DESC, f.IncidenteId DESC, f.Hoja, f.Fila;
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
           TicketsMA = (SELECT COUNT(*) FROM crit.TicketMA AS t WHERE t.IncidenteId = f.IncidenteId)
    FROM #filtro AS f
    ORDER BY f.FechaInicio DESC, f.IncidenteId DESC, f.Hoja, f.Fila
    OFFSET (@pag - 1) * @porPagina ROWS FETCH NEXT @porPagina ROWS ONLY;
    SELECT Total = @total, Pagina = @pag, Paginas = @paginas, PorPagina = @porPagina, SinFecha = @sinFecha;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 57: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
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
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 57: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @pagina int = (SELECT COUNT(*) FROM sys.parameters
                       WHERE object_id = OBJECT_ID(N'inc.usp_Historico_Listar') AND name = N'@Pagina');
DECLARE @detalle int = CASE WHEN CHARINDEX(N'IN (''COORDINADOR'', ''ADMIN'')', OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Detalle'))) > 0 THEN 1 ELSE 0 END;
IF @pagina = 1 AND @detalle = 1
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'57', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 57: los procedimientos no quedaron como se esperaba; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
