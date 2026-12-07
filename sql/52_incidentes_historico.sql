/* =========================================================================
   sql/52_incidentes_historico.sql - historico de solo lectura (crit.Incidente)
   para la pestaña Gestion de incidentes.
                                         ROLLBACK: 52_incidentes_historico_rollback.sql

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.
   Solo se corrio en bases DESECHABLES de LocalDB (GestionAdminPrueba_*):
   tools/tests/IncidentesHistoricoSqlLocalDbSmoke.cs.

   QUE CREA (una transaccion; no altera nada que ya exista)
     inc.usp_Historico_Listar   periodo (max. 400 dias) + texto; max. 500 filas
     inc.usp_Historico_Detalle  un registro y sus tickets de crit.TicketMA
   0 tablas, 0 copias de datos, 0 cambios en crit, dbo y adm.

   PERMISOS: sin GRANT nuevo.
     - EXECUTE: el GRANT EXECUTE ON SCHEMA::inc de sql/51_incidentes_permisos
       (51P) ya cubre los procedimientos nuevos del esquema.
     - Lectura de crit: inc, crit y las tablas que se leen son de dbo
       (comprobado abajo), asi que el procedimiento lee crit por encadenamiento
       de propietarios: SQL Server no revisa el permiso SELECT de quien llama
       sobre crit.Incidente / crit.TicketMA. Si alguien cambia el dueno de un
       esquema o de una tabla, la cadena se rompe y la llamada falla con 229
       (falla cerrado), no se abre nada.
     - Quien puede: cualquier cuenta con rol ACTIVO del modulo (inc.tvf_Acceso,
       la misma regla que el resto de inc.*). Sin rol: 51601. crit no tiene
       restringidos; no hay otra capa.

   FILTROS
     - Anulado = 0, igual que dbo.usp_Analisis_ModoAutonomo /
       ModoAutonomoServidor (revisado con sp_helptext el 2026-12-05).
     - DUPLICADOS: NO se aplica ninguna regla con Original ni Huella. Como las
       usan los procedimientos de Modo Autonomo no esta verificado (el cuerpo
       salio cortado en diag_crit_historico.sql). Lo unico comprobado es el
       indice unico UX_crit_Incidente_HojaFila (Hoja, Fila): una fila del Excel
       es un registro. Si Modo Autonomo descarta mas filas, este historico
       contara distinto hasta ajustarlo con su propio OK.
     - Periodo sobre FechaInicio (IX_crit_Incidente_Fecha): @Desde incluido,
       @Hasta excluido, como usp_Analisis_ModoAutonomo. Las filas sin
       FechaInicio no caen en ningun periodo: el resumen las cuenta (SinFecha).
     - @Texto busca SOLO en columnas de identificacion (Tienda, TiendaNombre,
       TicketPadreCodigo, Aplicacion, Categoria, Tipo), nunca en Descripcion,
       Solucion, Observaciones, CausaIM ni OrigenDetalle: esos textos pueden
       traer contraseñas y una busqueda por ellos dejaria adivinarlas letra por
       letra (la fila aparece o no) aunque la pantalla las tape.

   FECHAS
     FechaInicio, FechaFin, CreadoEn y ModificadoEn salen TAL CUAL estan
     guardadas (datetime2), sin convertir ni suponer zona horaria: de que reloj
     salen no esta verificado. @Desde / @Hasta se comparan contra ese mismo
     valor guardado.

   TEXTO LIBRE Y CONTRASEÑAS
     Estos procedimientos devuelven el texto como esta en crit. Taparlo es
     trabajo del sitio ANTES de serializar (App_Code/OcultarClaves.cs): el JSON
     no debe llevar el valor original. Original (la fila cruda del Excel) y
     Huella no se devuelven nunca.

   ERRORES (THROW)
     51601 sin rol activo en el modulo
     51620 el registro no existe o esta anulado
     51640 periodo invalido (falta, fin <= inicio o mas de 400 dias)
     51641 texto de busqueda de mas de 100 caracteres

   ORDEN
     Despues de sql/51 (y 51P). Para deshacer sql/51 hay que deshacer esta
     primero: el rollback de 51 se niega si el esquema inc tiene objetos que
     no son suyos. Por lo mismo, 51P ya no se puede volver a correr despues
     de esta (cuenta 21 objetos). Acepta inc con 21 objetos (sql/51) o 15
     (sql/56 ya quito los roles viejos).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'52';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'52'
BEGIN
    RAISERROR (N'Migracion 52 SIN APROBAR: declara aprobar_migracion = 52 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
-- Columnas que leen los procedimientos, con su tipo (diag_crit_historico.sql,
-- QA 2026-12-07). Si cambian, los procedimientos podrian compilar y devolver
-- otra cosa: mejor negarse.
DECLARE @columnas TABLE (Tabla sysname NOT NULL, Columna sysname NOT NULL, Tipo sysname NOT NULL);
INSERT @columnas (Tabla, Columna, Tipo) VALUES
    (N'Incidente', N'IncidenteId', N'int'), (N'Incidente', N'Fuente', N'varchar'), (N'Incidente', N'Hoja', N'nvarchar'),
    (N'Incidente', N'Fila', N'int'), (N'Incidente', N'Anio', N'smallint'), (N'Incidente', N'Tipo', N'nvarchar'),
    (N'Incidente', N'QuienNotifico', N'nvarchar'), (N'Incidente', N'Mes', N'nvarchar'), (N'Incidente', N'HoraIncidente', N'time'),
    (N'Incidente', N'HoraAvisoIM', N'time'), (N'Incidente', N'HoraWR', N'time'), (N'Incidente', N'FechaInicio', N'datetime2'),
    (N'Incidente', N'FechaFin', N'datetime2'), (N'Incidente', N'DuracionMin', N'int'), (N'Incidente', N'Tienda', N'nvarchar'),
    (N'Incidente', N'TiendaNumero', N'int'), (N'Incidente', N'TiendaNombre', N'nvarchar'), (N'Incidente', N'CantidadSucursales', N'int'),
    (N'Incidente', N'TicketPadre', N'nvarchar'), (N'Incidente', N'TicketPadreCodigo', N'nvarchar'), (N'Incidente', N'TicketsRelacionados', N'nvarchar'),
    (N'Incidente', N'Prioridad', N'nvarchar'), (N'Incidente', N'Severidad', N'nvarchar'), (N'Incidente', N'Estado', N'nvarchar'),
    (N'Incidente', N'Resolutor', N'nvarchar'), (N'Incidente', N'Aplicacion', N'nvarchar'), (N'Incidente', N'Categoria', N'nvarchar'),
    (N'Incidente', N'Descripcion', N'nvarchar'), (N'Incidente', N'Solucion', N'nvarchar'), (N'Incidente', N'LocucionIVR', N'nvarchar'),
    (N'Incidente', N'TicketProblema', N'nvarchar'), (N'Incidente', N'OtroTicket', N'nvarchar'), (N'Incidente', N'IM', N'nvarchar'),
    (N'Incidente', N'BitacoraIM', N'nvarchar'), (N'Incidente', N'Observaciones', N'nvarchar'), (N'Incidente', N'SeRealizoCambio', N'nvarchar'),
    (N'Incidente', N'C1', N'nvarchar'), (N'Incidente', N'C2', N'nvarchar'), (N'Incidente', N'C3', N'nvarchar'), (N'Incidente', N'C4', N'nvarchar'),
    (N'Incidente', N'AplicacionMA', N'nvarchar'), (N'Incidente', N'CausaIM', N'nvarchar'), (N'Incidente', N'FamiliaIM', N'varchar'),
    (N'Incidente', N'Origen', N'varchar'), (N'Incidente', N'OrigenDetalle', N'nvarchar'), (N'Incidente', N'RespaldoFallo', N'bit'),
    (N'Incidente', N'Alcance', N'varchar'), (N'Incidente', N'Intermitente', N'bit'), (N'Incidente', N'Detecto', N'nvarchar'),
    (N'Incidente', N'AvisoMin', N'int'), (N'Incidente', N'Avisos', N'nvarchar'), (N'Incidente', N'CreadoEn', N'datetime2'),
    (N'Incidente', N'ModificadoEn', N'datetime2'), (N'Incidente', N'Anulado', N'bit'), (N'Incidente', N'Nivel2', N'nvarchar'),
    (N'Incidente', N'Nivel3', N'nvarchar'),
    (N'TicketMA', N'CodigoTicket', N'nvarchar'), (N'TicketMA', N'FechaRegistro', N'datetime2'), (N'TicketMA', N'Tienda', N'int'),
    (N'TicketMA', N'IncidenteId', N'int'), (N'TicketMA', N'Motivo', N'varchar'), (N'TicketMA', N'MotivoFinal', N'varchar'),
    (N'TicketMA', N'SinContacto', N'bit'), (N'TicketMA', N'Alcance', N'varchar'), (N'TicketMA', N'Nivel2', N'nvarchar'),
    (N'TicketMA', N'Nivel3', N'nvarchar');
DECLARE @faltan int = (SELECT COUNT(*) FROM @columnas AS e
                       WHERE NOT EXISTS (SELECT 1 FROM sys.columns AS c
                                         JOIN sys.types AS t ON t.user_type_id = c.user_type_id
                                         WHERE c.object_id = OBJECT_ID(N'crit.' + e.Tabla, N'U')
                                           AND c.name = e.Columna COLLATE DATABASE_DEFAULT
                                           AND t.name = e.Tipo COLLATE DATABASE_DEFAULT));
DECLARE @dbo int = USER_ID(N'dbo');
-- Cadena de propietarios: esquemas de dbo y tablas / esquema sin dueno propio.
DECLARE @cadena bit = CASE WHEN (SELECT principal_id FROM sys.schemas WHERE name = N'inc') = @dbo
                            AND (SELECT principal_id FROM sys.schemas WHERE name = N'crit') = @dbo
                            AND NOT EXISTS (SELECT 1 FROM sys.objects
                                            WHERE object_id IN (OBJECT_ID(N'crit.Incidente', N'U'), OBJECT_ID(N'crit.TicketMA', N'U'))
                                              AND principal_id IS NOT NULL AND principal_id <> @dbo)
                           THEN 1 ELSE 0 END;
DECLARE @inc int = (SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U', 'P', 'IF'));
DECLARE @ya int = (SELECT COUNT(*) FROM sys.objects WHERE object_id IN (OBJECT_ID(N'inc.usp_Historico_Listar'), OBJECT_ID(N'inc.usp_Historico_Detalle')));
IF SCHEMA_ID(N'inc') IS NULL OR OBJECT_ID(N'inc.tvf_Acceso', N'IF') IS NULL OR @ya > 0 OR @inc NOT IN (21, 15)
   OR OBJECT_ID(N'crit.Incidente', N'U') IS NULL OR OBJECT_ID(N'crit.TicketMA', N'U') IS NULL
   OR @faltan > 0 OR @cadena = 0
BEGIN
    ROLLBACK;
    IF @ya > 0
        RAISERROR (N'Migracion 52: ya existen %d de los 2 procedimientos del historico (aplicada o a medias). No se toca nada.', 16, 1, @ya);
    ELSE IF SCHEMA_ID(N'inc') IS NULL OR OBJECT_ID(N'inc.tvf_Acceso', N'IF') IS NULL OR @inc NOT IN (21, 15)
        RAISERROR (N'Migracion 52: sql/51 no esta aplicada tal cual (%d objetos en inc; se esperan 21, o 15 tras sql/56). No se toca nada.', 16, 1, @inc);
    ELSE IF OBJECT_ID(N'crit.Incidente', N'U') IS NULL OR OBJECT_ID(N'crit.TicketMA', N'U') IS NULL
        RAISERROR (N'Migracion 52: falta crit.Incidente o crit.TicketMA en esta base. No se toca nada.', 16, 1);
    ELSE IF @faltan > 0
        RAISERROR (N'Migracion 52: %d columnas de crit no existen o cambiaron de tipo. No se toca nada.', 16, 1, @faltan);
    ELSE
        RAISERROR (N'Migracion 52: inc, crit o sus tablas no son de dbo; la cadena de propietarios no aplicaria. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 52: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE inc.usp_Historico_Listar
    @Actor  nvarchar(4000),
    @Desde  date,
    @Hasta  date,
    @Texto  nvarchar(4000) = NULL,
    @Maximo int = 500
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@Actor))
        THROW 51601, N'Tu cuenta no tiene un rol activo en Gestion de incidentes.', 1;
    IF @Desde IS NULL OR @Hasta IS NULL OR @Hasta <= @Desde OR DATEDIFF(DAY, @Desde, @Hasta) > 400
        THROW 51640, N'Periodo invalido: inicio y fin, fin despues del inicio, como mucho 400 dias.', 1;
    DECLARE @t nvarchar(4000) = NULLIF(LTRIM(RTRIM(@Texto)), N'');
    IF LEN(@t) > 100 THROW 51641, N'El texto de busqueda pasa de 100 caracteres.', 1;
    -- El texto es literal: % _ [ no son comodines.
    DECLARE @patron nvarchar(4000) = N'%' + REPLACE(REPLACE(REPLACE(@t, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]') + N'%';
    DECLARE @max int = CASE WHEN @Maximo BETWEEN 1 AND 500 THEN @Maximo ELSE 500 END;

    SELECT i.IncidenteId, i.FechaInicio, i.FechaFin, i.DuracionMin, i.Tipo, i.Severidad, i.Prioridad, i.Estado,
           i.Tienda, i.TiendaNumero, i.TiendaNombre, i.CantidadSucursales, i.Aplicacion, i.Categoria,
           i.TicketPadreCodigo, i.Resolutor, i.Alcance, i.Nivel2, i.Nivel3, i.Fuente,
           TicketsMA = (SELECT COUNT(*) FROM crit.TicketMA AS t WHERE t.IncidenteId = i.IncidenteId)
    INTO #filtro
    FROM crit.Incidente AS i
    WHERE i.Anulado = 0
      AND i.FechaInicio >= @Desde AND i.FechaInicio < @Hasta
      AND (@t IS NULL
           OR i.Tienda LIKE @patron OR i.TiendaNombre LIKE @patron OR i.TicketPadreCodigo LIKE @patron
           OR i.Aplicacion LIKE @patron OR i.Categoria LIKE @patron OR i.Tipo LIKE @patron);

    SELECT TOP (@max) * FROM #filtro ORDER BY FechaInicio DESC, IncidenteId DESC;

    SELECT Total = (SELECT COUNT(*) FROM #filtro),
           Maximo = @max,
           SinFecha = (SELECT COUNT(*) FROM crit.Incidente WHERE Anulado = 0 AND FechaInicio IS NULL);
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 52: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE inc.usp_Historico_Detalle
    @Actor       nvarchar(4000),
    @IncidenteId int
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@Actor))
        THROW 51601, N'Tu cuenta no tiene un rol activo en Gestion de incidentes.', 1;
    IF NOT EXISTS (SELECT 1 FROM crit.Incidente WHERE IncidenteId = @IncidenteId AND Anulado = 0)
        THROW 51620, N'El registro no existe.', 1;

    -- Sin Original, Huella, CargaId, ReglasVersion ni las columnas de anulacion
    -- y de quien cargo: son del cargador, no del incidente.
    SELECT IncidenteId, Fuente, Hoja, Fila, Anio, Mes, Tipo, QuienNotifico,
           HoraIncidente, HoraAvisoIM, HoraWR, FechaInicio, FechaFin, DuracionMin,
           Tienda, TiendaNumero, TiendaNombre, CantidadSucursales,
           TicketPadre, TicketPadreCodigo, TicketsRelacionados, TicketProblema, OtroTicket,
           Prioridad, Severidad, Estado, Resolutor, Aplicacion, Categoria,
           Descripcion, Solucion, Observaciones, LocucionIVR, IM, BitacoraIM, SeRealizoCambio,
           C1, C2, C3, C4, AplicacionMA, CausaIM, FamiliaIM, Origen, OrigenDetalle,
           RespaldoFallo, Alcance, Intermitente, Detecto, AvisoMin, Avisos, Nivel2, Nivel3,
           CreadoEn, ModificadoEn
    FROM crit.Incidente
    WHERE IncidenteId = @IncidenteId AND Anulado = 0;

    SELECT CodigoTicket, FechaRegistro, Tienda, Motivo, MotivoFinal, SinContacto, Alcance, Nivel2, Nivel3
    FROM crit.TicketMA
    WHERE IncidenteId = @IncidenteId
    ORDER BY FechaRegistro, CodigoTicket;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 52: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @procs int = (SELECT COUNT(*) FROM sys.procedures
                      WHERE object_id IN (OBJECT_ID(N'inc.usp_Historico_Listar'), OBJECT_ID(N'inc.usp_Historico_Detalle')));
DECLARE @inc int = (SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U', 'P', 'IF'));
-- Informativo: sin 51P la cuenta del sitio no ejecuta nada de inc (tampoco esto).
DECLARE @ejecuta int = NULL;
IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
BEGIN
    EXECUTE AS USER = N'PROACTIVANETAD';
    SET @ejecuta = HAS_PERMS_BY_NAME(N'inc.usp_Historico_Listar', N'OBJECT', N'EXECUTE')
                 + HAS_PERMS_BY_NAME(N'inc.usp_Historico_Detalle', N'OBJECT', N'EXECUTE');
    REVERT;
END;
IF @procs = 2 AND @inc = 23
BEGIN
    COMMIT;
    SELECT Migracion = N'52', Resultado = 'APLICADA', SitioEjecuta = @ejecuta;
END
ELSE
BEGIN
    ROLLBACK;
    RAISERROR (N'Migracion 52: quedaron %d de 2 procedimientos y %d objetos en inc; ROLLBACK de todo.', 16, 1, @procs, @inc);
END;
GO
SET NOEXEC OFF;
GO
