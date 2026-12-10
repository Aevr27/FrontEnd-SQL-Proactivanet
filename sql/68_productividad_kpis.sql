/* =========================================================================
   sql/68_productividad_kpis.sql - calculo de los KPIs de Productividad.
                              ROLLBACK: 68_productividad_kpis_rollback.sql
   Requiere sql/67. Diseno y decisiones: docs/PRODUCTIVIDAD.md.

   ESTADO: PROPUESTA. NO EJECUTADA EN QA NI EN PRODUCCION.
   Solo en bases DESECHABLES de LocalDB (GestionAdminPrueba_*):
   tools/tests/ProductividadSqlLocalDbSmoke.cs.

   FUENTES (no se copia nada: se leen donde ya viven)
     Cada fuente entra por UNA vista prod.vw_Fuente_*: el dia que Proactivanet
     se cambie por GLPI se reescriben esas vistas y no los calculos.
       vw_Fuente_TicketResuelto  dbo.vw_Dash_ProductividadBase con las reglas
                                 de la pestana de SLA (firma de solucion,
                                 rechazados fuera, dbo.CatCuentaNoPersona)
       vw_Fuente_Ticket          dbo.Tickets (existencia, tienda, categoria)
       vw_Fuente_TicketGrupo     dbo.TicketsHist (por que grupos paso)
       vw_Fuente_Llamada         dbo.Llamadas
       vw_Fuente_QA              dbo.vw_CorreoQA_Base
       vw_Fuente_Incidente       crit.Incidente (Excel) + inc.Incidente
                                 (sitio), cada uno con su fuente y su id
       vw_Fuente_IncidenteIm     quien fue IM de cada incidente
       vw_Fuente_Problema        dbo.Problem
     dbo.usp_Dash_KpisMulti NO se usa: mide el SLA contra la firma de cierre.

   QUE CREA (una transaccion; no altera ningun objeto existente)
     las vistas de arriba; prod.tvf_DiasHabiles; prod.tvf_ActividadValida;
     prod.usp_Kpi_Calcular (interno: DENY EXECUTE a la cuenta del sitio);
     prod.usp_Kpi_Consultar, usp_Periodo_Cerrar, usp_Periodo_Listar,
     usp_Periodo_Consultar, usp_Actividad_Listar, usp_Auditoria_Listar.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'68';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'68'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 68 SIN APROBAR: declara aprobar_migracion = 68 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @falta nvarchar(400) = STUFF(CONCAT(
      CASE WHEN OBJECT_ID(N'prod.Actividad', N'U') IS NULL THEN N', sql/67' END,
      CASE WHEN OBJECT_ID(N'prod.usp_Kpi_Calcular', N'P') IS NOT NULL THEN N', (sql/68 ya esta aplicada)' END,
      CASE WHEN OBJECT_ID(N'dbo.vw_Dash_ProductividadBase') IS NULL THEN N', dbo.vw_Dash_ProductividadBase' END,
      CASE WHEN OBJECT_ID(N'dbo.Tickets', N'U') IS NULL THEN N', dbo.Tickets' END,
      CASE WHEN OBJECT_ID(N'dbo.TicketsHist', N'U') IS NULL THEN N', dbo.TicketsHist' END,
      CASE WHEN OBJECT_ID(N'dbo.Llamadas', N'U') IS NULL THEN N', dbo.Llamadas' END,
      CASE WHEN OBJECT_ID(N'dbo.vw_CorreoQA_Base') IS NULL THEN N', dbo.vw_CorreoQA_Base' END,
      CASE WHEN OBJECT_ID(N'dbo.CatCuentaNoPersona', N'U') IS NULL THEN N', dbo.CatCuentaNoPersona' END,
      CASE WHEN OBJECT_ID(N'dbo.Problem', N'U') IS NULL THEN N', dbo.Problem' END,
      CASE WHEN OBJECT_ID(N'dbo.ExpEfectividad', N'U') IS NULL OR OBJECT_ID(N'dbo.ExpEfectividadCorrida', N'U') IS NULL THEN N', dbo.ExpEfectividad/Corrida' END,
      CASE WHEN OBJECT_ID(N'dbo.AvisoProblemsEnvio', N'U') IS NULL THEN N', dbo.AvisoProblemsEnvio' END,
      CASE WHEN OBJECT_ID(N'dbo.ProblemFechaEvento', N'U') IS NULL OR OBJECT_ID(N'dbo.ProblemEstadoEvento', N'U') IS NULL THEN N', dbo.ProblemFecha/EstadoEvento' END,
      CASE WHEN OBJECT_ID(N'crit.Incidente', N'U') IS NULL THEN N', crit.Incidente' END,
      CASE WHEN COL_LENGTH(N'inc.Incidente', N'TipoRegistro') IS NULL OR COL_LENGTH(N'inc.Incidente', N'WarRoomUtc') IS NULL
           THEN N', inc.Incidente con sql/59 y sql/63' END), 1, 2, N'');
IF @falta IS NOT NULL
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 68: falta o sobra: %s. No se toca nada.', 16, 1, @falta);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. Fuentes ----------
   Resuelto = con firma de solucion y no rechazado, como la pestana de SLA
   (DashboardQueries.SlaPorSolucion): el SLA se juzga contra la firma de
   SOLUCION, reabierto = mas de un intento de solucion, y las cuentas de
   dbo.CatCuentaNoPersona no son personas. Tecnico = b.Tecnico, el mismo
   campo que muestra y filtra el tablero. */
CREATE VIEW prod.vw_Fuente_TicketResuelto
AS
SELECT b.CodigoTicket,
       b.Tecnico,
       b.Grupo,
       Categoria = LTRIM(RTRIM(b.Categoria)),
       Tienda = NULLIF(LTRIM(RTRIM(b.Tienda)), N''),
       b.FechaRegistro,
       b.FechaFirmaSolucion,
       Dia = CONVERT(date, b.FechaFirmaSolucion),
       SlaEvaluable = CONVERT(bit, CASE WHEN b.FechaEstimadaResolucion IS NOT NULL THEN 1 ELSE 0 END),
       DentroSla = CONVERT(bit, CASE WHEN b.FechaEstimadaResolucion IS NOT NULL AND b.FechaFirmaSolucion <= b.FechaEstimadaResolucion THEN 1 ELSE 0 END),
       HorasResolucion = DATEDIFF(MINUTE, b.FechaRegistro, b.FechaFirmaSolucion) / 60.0,
       EsReabierto = CONVERT(bit, CASE WHEN b.IntentosSolucion > 1 THEN 1 ELSE 0 END),
       EsPersona = CONVERT(bit, CASE WHEN EXISTS (SELECT 1 FROM dbo.CatCuentaNoPersona AS c WHERE c.Habilitado = 1 AND c.Cuenta = b.Tecnico) THEN 0 ELSE 1 END)
FROM dbo.vw_Dash_ProductividadBase AS b
WHERE b.FechaFirmaSolucion IS NOT NULL
  AND (b.Estado IS NULL OR b.Estado <> N'Rechazada');
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE VIEW prod.vw_Fuente_Ticket
AS
SELECT t.CodigoTicket, t.Grupo, Categoria = LTRIM(RTRIM(t.Categoria)), Tienda = NULLIF(LTRIM(RTRIM(t.Tienda)), N''), t.FechaRegistro
FROM dbo.Tickets AS t;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Por corrida del ETL: un paso por un grupo que dure menos que una corrida no se ve.
CREATE VIEW prod.vw_Fuente_TicketGrupo
AS
SELECT h.CodigoTicket, h.Grupo, h.VigenteDesde
FROM dbo.TicketsHist AS h;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE VIEW prod.vw_Fuente_Llamada
AS
SELECT l.IdLlamada, l.FechaLlamada, Dia = l.FechaLlamadaDia, l.NumeroAgente, l.DuracionSeg,
       l.EsContestada, l.EsAbandonoContable
FROM dbo.Llamadas AS l;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE VIEW prod.vw_Fuente_QA
AS
SELECT q.CodigoTicket, q.Tecnico, q.FechaFirmaSolucion, Dia = CONVERT(date, q.FechaFirmaSolucion),
       Incorrecto = CONVERT(bit, CASE WHEN q.Validacion = N'Incorrecto' THEN 1 ELSE 0 END)
FROM dbo.vw_CorreoQA_Base AS q
WHERE q.FechaFirmaSolucion IS NOT NULL;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Los dos origenes de incidentes, sin elegir uno ni fecha de corte
   (decision H2): cada fila dice de donde viene y su id original. Fuera:
   anulados (crit), cancelados, restringidos y registros de supervisor
   (inc). Todo en hora de Mexico (inc guarda UTC; Mexico no cambia de horario).
   crit guarda las horas de aviso y de war room SIN fecha: se ponen en el
   dia del inicio y, si una hora queda antes que la anterior, al dia
   siguiente; CruceMedianoche lo marca para que el KPI lo diga. */
CREATE VIEW prod.vw_Fuente_Incidente
AS
SELECT Fuente = CONVERT(varchar(4), 'CRIT'), c.IncidenteId,
       Folio = CONVERT(nvarchar(30), CONCAT(N'CRIT-', c.IncidenteId)),
       Fecha = CONVERT(date, c.FechaInicio),
       Severidad = CONVERT(char(2), CASE WHEN LTRIM(RTRIM(c.Severidad)) IN (N'S1', N'S2', N'S3', N'S4') THEN LTRIM(RTRIM(c.Severidad)) END),
       Tipo = CONVERT(varchar(12), UPPER(LTRIM(RTRIM(c.Tipo)))),
       Inicio = c.FechaInicio, Fin = c.FechaFin, c.DuracionMin,
       AvisoIm = av.AvisoIm,
       WarRoom = CASE WHEN c.HoraWR IS NULL OR av.AvisoIm IS NULL THEN NULL
                      ELSE DATEADD(SECOND, DATEDIFF(SECOND, CONVERT(time(0), '00:00'), c.HoraWR),
                                   CONVERT(datetime2(0), CASE WHEN c.HoraWR < CONVERT(time(0), av.AvisoIm)
                                                              THEN DATEADD(DAY, 1, CONVERT(date, av.AvisoIm)) ELSE CONVERT(date, av.AvisoIm) END)) END,
       CruceMedianoche = CONVERT(bit, CASE WHEN av.Cruza = 1 OR (c.HoraWR IS NOT NULL AND av.AvisoIm IS NOT NULL AND c.HoraWR < CONVERT(time(0), av.AvisoIm)) THEN 1 ELSE 0 END),
       Ubicacion = NULLIF(LTRIM(RTRIM(c.Tienda)), N''),
       TicketPadre = NULLIF(LTRIM(RTRIM(c.TicketPadre)), N''),
       Causa = NULLIF(LTRIM(RTRIM(c.CausaIM)), N''),
       TicketProblema = NULLIF(LTRIM(RTRIM(c.TicketProblema)), N''),
       Aplicacion = NULLIF(LTRIM(RTRIM(c.Aplicacion)), N'')
FROM crit.Incidente AS c
OUTER APPLY (
    SELECT AvisoIm = CASE WHEN c.HoraAvisoIM IS NULL OR c.FechaInicio IS NULL THEN NULL
                          ELSE DATEADD(SECOND, DATEDIFF(SECOND, CONVERT(time(0), '00:00'), c.HoraAvisoIM),
                                       CONVERT(datetime2(0), CASE WHEN c.HoraAvisoIM < CONVERT(time(0), c.FechaInicio)
                                                                  THEN DATEADD(DAY, 1, CONVERT(date, c.FechaInicio)) ELSE CONVERT(date, c.FechaInicio) END)) END,
           Cruza = CASE WHEN c.HoraAvisoIM < CONVERT(time(0), c.FechaInicio) THEN 1 ELSE 0 END
) AS av
WHERE c.Anulado = 0 AND c.FechaInicio IS NOT NULL
UNION ALL
SELECT 'INC', i.IdIncidente, CONVERT(nvarchar(30), i.Folio),
       CONVERT(date, DATEADD(HOUR, -6, COALESCE(i.InicioImpactoUtc, i.OcurrioUtc, i.CreadoUtc))),
       CONVERT(char(2), 'S' + RIGHT(i.Severidad, 1)),
       CONVERT(varchar(12), i.Tipo),
       DATEADD(HOUR, -6, i.InicioImpactoUtc), DATEADD(HOUR, -6, i.FinImpactoUtc), i.DuracionMin,
       DATEADD(HOUR, -6, i.AvisoImUtc), DATEADD(HOUR, -6, i.WarRoomUtc),
       CONVERT(bit, 0),
       NULLIF(LTRIM(RTRIM(i.Ubicacion)), N''),
       NULLIF(LTRIM(RTRIM(i.TicketPadre)), N''),
       CONVERT(nvarchar(400), NULL),
       NULLIF(LTRIM(RTRIM(i.TicketProblema)), N''),
       NULLIF(LTRIM(RTRIM(i.Aplicacion)), N'')
FROM inc.Incidente AS i
WHERE i.Restringido = 0 AND i.Estado <> 'CANCELADO' AND i.TipoRegistro = 'INCIDENTES';
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Quien fue IM. Capturado: los RESPONSABLES vigentes (cuenta Windows).
   Excel: la columna IM, nombres de pila separados por '|'; se cruzan con el
   padron por alias NOMBRE_IM. Si hubo varios, cuenta para cada uno. */
CREATE VIEW prod.vw_Fuente_IncidenteIm
AS
SELECT Fuente = CONVERT(varchar(4), 'INC'), p.IdIncidente AS IncidenteId,
       Cuenta = UPPER(LTRIM(RTRIM(p.Usuario))), NombreIm = CONVERT(nvarchar(200), NULL)
FROM inc.IncidenteParticipante AS p
WHERE p.Rol = 'RESPONSABLE' AND p.RetiradoUtc IS NULL
UNION ALL
SELECT 'CRIT', c.IncidenteId, NULL, LTRIM(RTRIM(n.x.value(N'.', N'nvarchar(200)')))
FROM crit.Incidente AS c
CROSS APPLY (SELECT Xml = CONVERT(xml, N'<i>' + REPLACE(REPLACE(REPLACE(REPLACE(c.IM, N'&', N'&amp;'), N'<', N'&lt;'), N'>', N'&gt;'), N'|', N'</i><i>') + N'</i>')) AS s
CROSS APPLY s.Xml.nodes(N'/i') AS n (x)
WHERE c.Anulado = 0 AND c.IM IS NOT NULL
  AND LEN(LTRIM(RTRIM(n.x.value(N'.', N'nvarchar(200)')))) > 0;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE VIEW prod.vw_Fuente_Problema
AS
SELECT p.Codigo, OwnerProblem = NULLIF(LTRIM(RTRIM(p.OwnerProblem)), N''), p.Estado, p.FechaCreacion
FROM dbo.Problem AS p;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Dias habiles de @Desde (incluido) a @Hasta (excluido): lunes a viernes,
   sin feriados (no hay calendario en la base). Sin SET DATEFIRST: cuenta
   desde el lunes 2001-01-01. */
CREATE FUNCTION prod.tvf_DiasHabiles (@Desde date, @Hasta date)
RETURNS TABLE
AS
RETURN
    SELECT Dias = (b.n / 7) * 5 + CASE WHEN b.n % 7 > 5 THEN 5 ELSE b.n % 7 END
                - ((a.n / 7) * 5 + CASE WHEN a.n % 7 > 5 THEN 5 ELSE a.n % 7 END)
    FROM (SELECT n = DATEDIFF(DAY, '2001-01-01', @Desde)) AS a
    CROSS JOIN (SELECT n = DATEDIFF(DAY, '2001-01-01', @Hasta)) AS b;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. Si una actividad cuenta ----------
   Se decide al calcular, no al registrar: si el ETL aun no trae el ticket,
   la actividad cuenta en cuanto llegue. Evidencia:
     OK         la evidencia existe (ticket en dbo.Tickets, PRB en
                dbo.Problem, incidente visible) o, si no hay donde
                comprobarla (documento, articulo, cambio, solicitud, lista
                de folios, llamada), se capturo;
     FALTA      sin folio: se guarda pero no cuenta (regla de la propuesta);
     NO_EXISTE  el folio no esta en su fuente (o el incidente ya no es visible).
   Tardia y auditoria siguen los parametros de la decision H6. */
CREATE FUNCTION prod.tvf_ActividadValida (@Desde date, @Hasta date)
RETURNS TABLE
AS
RETURN
    SELECT a.ActividadId, a.PersonaId, a.Rol, a.Fecha, a.Codigo, c.Familia, c.ConDuracion, c.MinutosPorUnidad, c.PlazoMinutos,
           a.Cantidad, a.Inicio, a.Fin, a.DuracionMin, a.AgentePersonaId, a.Tardia, a.Anulada,
           ev.Evidencia,
           Cuenta = CONVERT(bit, CASE WHEN a.Anulada = 0 AND ev.Evidencia = 'OK'
                                       AND (a.Tardia = 0 OR ISNULL(pt.Valor, N'1') = N'1')
                                       AND NOT (au.Resultado = 'NO_CONFIRMADA' AND ISNULL(pa.Valor, N'0') = N'1')
                                      THEN 1 ELSE 0 END),
           NoCuenta = CONVERT(varchar(20), CASE WHEN a.Anulada = 1 THEN 'ANULADA'
                                                WHEN ev.Evidencia <> 'OK' THEN 'EVIDENCIA_' + ev.Evidencia
                                                WHEN a.Tardia = 1 AND ISNULL(pt.Valor, N'1') <> N'1' THEN 'TARDIA'
                                                WHEN au.Resultado = 'NO_CONFIRMADA' AND ISNULL(pa.Valor, N'0') = N'1' THEN 'AUDITORIA' END),
           Auditoria = au.Resultado
    FROM prod.Actividad AS a
    JOIN prod.CatActividad AS c ON c.Codigo = a.Codigo
    OUTER APPLY (SELECT TOP (1) 1 AS Si FROM prod.vw_Fuente_Incidente AS i
                 WHERE i.Fuente = a.IncidenteFuente AND i.IncidenteId = a.IncidenteId) AS inc
    OUTER APPLY (SELECT TOP (1) 1 AS Si FROM prod.vw_Fuente_Ticket AS t WHERE t.CodigoTicket = a.EvidenciaFolio) AS tk
    OUTER APPLY (SELECT TOP (1) 1 AS Si FROM prod.vw_Fuente_Problema AS p WHERE p.Codigo = a.EvidenciaFolio) AS pr
    OUTER APPLY (SELECT TOP (1) q.Resultado FROM prod.ActividadAuditoria AS q WHERE q.ActividadId = a.ActividadId) AS au
    OUTER APPLY prod.tvf_Parametro('ACT.TARDIA.CUENTA', a.Fecha) AS pt
    OUTER APPLY prod.tvf_Parametro('ACT.AUDITORIA.APLICA', a.Fecha) AS pa
    CROSS APPLY (SELECT Evidencia = CONVERT(varchar(9), CASE c.EvidenciaTipo
        WHEN 'INCIDENTE' THEN CASE WHEN inc.Si = 1 THEN 'OK' WHEN a.IncidenteId IS NULL THEN 'FALTA' ELSE 'NO_EXISTE' END
        WHEN 'INCIDENTE_O_TICKET' THEN CASE WHEN inc.Si = 1 OR tk.Si = 1 THEN 'OK'
                                            WHEN a.IncidenteId IS NULL AND a.EvidenciaFolio IS NULL THEN 'FALTA' ELSE 'NO_EXISTE' END
        WHEN 'TICKET' THEN CASE WHEN tk.Si = 1 THEN 'OK' WHEN a.EvidenciaFolio IS NULL THEN 'FALTA' ELSE 'NO_EXISTE' END
        WHEN 'TICKET_PROVEEDOR' THEN CASE WHEN tk.Si = 1 AND a.EvidenciaDetalle IS NOT NULL THEN 'OK'
                                          WHEN a.EvidenciaFolio IS NULL OR a.EvidenciaDetalle IS NULL THEN 'FALTA' ELSE 'NO_EXISTE' END
        WHEN 'PRB' THEN CASE WHEN pr.Si = 1 THEN 'OK' WHEN a.EvidenciaFolio IS NULL THEN 'FALTA' ELSE 'NO_EXISTE' END
        WHEN 'AGENTE' THEN CASE WHEN a.AgentePersonaId IS NOT NULL THEN 'OK' ELSE 'FALTA' END
        ELSE CASE WHEN a.EvidenciaFolio IS NOT NULL THEN 'OK' ELSE 'FALTA' END END)) AS ev
    WHERE a.Fecha >= @Desde AND a.Fecha <= @Hasta;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. El calculo ----------
   Interno: lo llaman usp_Kpi_Consultar y usp_Periodo_Cerrar, que crean
   antes las tablas temporales que este llena (asi no hay INSERT ... EXEC
   anidados):
     #vis (Pase, PersonaId, Desde, Hasta)  que dias de quien se agregan.
           Pase 'T' = todos (medianas y cierre); 'V' = lo que ve quien pide.
     #fte (Filtro)       fuentes de incidentes: CRIT, INC, AMBAS.
     #r   resultados; #det detalle diario; #sinalias; #est.
   La cuenta del sitio NO puede llamarlo (DENY): con sus propias temporales
   veria a todos. Los procedimientos que lo llaman si (mismo dueno).

   Utilizacion = (tickets x minutos estandar + minutos hablados + llamadas x
   minutos posteriores) / minutos disponibles, solo en dias con
   disponibilidad: un dia con trabajo y sin turno no infla el numerador.
   Disponible = turno menos ausencias dentro del turno; sin turno y con el
   respaldo activo (H4), de la primera a la ultima actividad del dia, y el
   KPI queda PARCIAL. Un ticket reabierto vale 0 minutos (el estandar se
   cuenta una vez). Las actividades se unen por bloques de 15 minutos: dos
   registros que se cruzan no cuentan doble. */
CREATE PROCEDURE prod.usp_Kpi_Calcular
    @Desde date,
    @Hasta date
AS
BEGIN
    SET NOCOUNT ON;
    IF OBJECT_ID(N'tempdb..#vis') IS NULL OR OBJECT_ID(N'tempdb..#r') IS NULL OR OBJECT_ID(N'tempdb..#fte') IS NULL
       OR OBJECT_ID(N'tempdb..#det') IS NULL OR OBJECT_ID(N'tempdb..#sinalias') IS NULL OR OBJECT_ID(N'tempdb..#est') IS NULL
        THROW 51860, N'usp_Kpi_Calcular es interno.', 1;
    IF @Desde IS NULL OR @Hasta IS NULL OR @Hasta < @Desde OR DATEDIFF(DAY, @Desde, @Hasta) > 92
        THROW 51820, N'Rango de fechas invalido (maximo 93 dias).', 1;

    DECLARE @fin date = DATEADD(DAY, 1, @Hasta);
    DECLARE @t0 datetime2(0) = @Desde, @t1 datetime2(0) = @fin;
    DECLARE @grSD nvarchar(255) = (SELECT Valor FROM prod.tvf_Parametro('GRUPO.SD', @Hasta)),
            @grEU nvarchar(255) = (SELECT Valor FROM prod.tvf_Parametro('GRUPO.EU', @Hasta)),
            @post decimal(9, 2) = (SELECT TRY_CONVERT(decimal(9, 2), Valor) FROM prod.tvf_Parametro('LLAM.POST.MIN', @Hasta)),
            @respActivo bit = CASE WHEN (SELECT Valor FROM prod.tvf_Parametro('DISP.RESPALDO.ACTIVO', @Hasta)) = N'1' THEN 1 ELSE 0 END,
            @respMin int = (SELECT TRY_CONVERT(int, Valor) FROM prod.tvf_Parametro('DISP.RESPALDO.MIN_EVENTOS', @Hasta)),
            @umbral decimal(9, 4) = ISNULL((SELECT TRY_CONVERT(decimal(9, 4), Valor) FROM prod.tvf_Parametro('SUP.COACH.UMBRAL', @Hasta)), 0.8),
            @minAg int = ISNULL((SELECT TRY_CONVERT(int, Valor) FROM prod.tvf_Parametro('SUP.DISPERSION.MIN_AGENTES', @Hasta)), 3),
            @metaReab decimal(9, 4) = (SELECT TRY_CONVERT(decimal(9, 4), Valor) FROM prod.tvf_Parametro('META.REABIERTOS.PCT', @Hasta)),
            @obj1 int = (SELECT TRY_CONVERT(int, Valor) FROM prod.tvf_Parametro('IM.OBJ.S1.MIN', @Hasta)),
            @obj2 int = (SELECT TRY_CONVERT(int, Valor) FROM prod.tvf_Parametro('IM.OBJ.S2.MIN', @Hasta)),
            @objValidado bit = ISNULL((SELECT CONVERT(bit, MIN(CONVERT(int, Validado))) FROM (
                                   SELECT Validado FROM prod.tvf_Parametro('IM.OBJ.S1.MIN', @Hasta)
                                   UNION ALL SELECT Validado FROM prod.tvf_Parametro('IM.OBJ.S2.MIN', @Hasta)) AS v), 0),
            @wr1 int = (SELECT TRY_CONVERT(int, Valor) FROM prod.tvf_Parametro('IM.WR.S1.MIN', @Hasta)),
            @wr2 int = (SELECT TRY_CONVERT(int, Valor) FROM prod.tvf_Parametro('IM.WR.S2.MIN', @Hasta)),
            @prbDias int = (SELECT TRY_CONVERT(int, Valor) FROM prod.tvf_Parametro('IM.PRB.DIAS_HABILES', @Hasta)),
            @conCausa bit = CASE WHEN (SELECT Valor FROM prod.tvf_Parametro('IM.REGISTRO.CAUSA', @Hasta)) = N'1' THEN 1 ELSE 0 END,
            @estA nvarchar(100) = (SELECT Valor FROM prod.tvf_Parametro('PRB.ESTADO.ANALISIS', @Hasta)),
            @estS nvarchar(100) = (SELECT Valor FROM prod.tvf_Parametro('PRB.ESTADO.SOLUCION', @Hasta)),
            @histDesde date = (SELECT TRY_CONVERT(date, Valor) FROM prod.tvf_Parametro('HIST.GRUPOS.DESDE', @Hasta));

    CREATE TABLE #cal (Fecha date NOT NULL PRIMARY KEY);
    INSERT #cal (Fecha)
    SELECT DATEADD(DAY, n, @Desde)
    FROM (SELECT TOP (DATEDIFF(DAY, @Desde, @Hasta) + 1) n = ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 FROM sys.all_objects) AS t;

    -- Rol de negocio de cada persona cada dia (prod.usp_PersonaRol_Definir no deja traslapes).
    CREATE TABLE #per (PersonaId int NOT NULL, Fecha date NOT NULL, Rol varchar(3) NOT NULL, TC bit NOT NULL, PRIMARY KEY (PersonaId, Fecha));
    INSERT #per (PersonaId, Fecha, Rol, TC)
    SELECT r.PersonaId, c.Fecha, r.Rol, r.TiempoCompleto
    FROM prod.PersonaRol AS r
    JOIN #cal AS c ON c.Fecha >= r.VigenteDesde AND (r.VigenteHasta IS NULL OR c.Fecha < r.VigenteHasta);

    -- Equipo de cada agente cada dia.
    CREATE TABLE #eq (PersonaId int NOT NULL, Fecha date NOT NULL, SupervisorId int NOT NULL, PRIMARY KEY (PersonaId, Fecha));
    INSERT #eq (PersonaId, Fecha, SupervisorId)
    SELECT e.PersonaId, c.Fecha, e.SupervisorId
    FROM prod.PersonaEquipo AS e
    JOIN #cal AS c ON c.Fecha >= e.VigenteDesde AND (e.VigenteHasta IS NULL OR c.Fecha < e.VigenteHasta);

    /* --- tickets resueltos, cargados por alias TECNICO vigente ese dia --- */
    CREATE TABLE #tk (CodigoTicket nvarchar(100) NOT NULL, PersonaId int NOT NULL, Rol varchar(3) NOT NULL, Fecha date NOT NULL,
                      Firma datetime2(0) NOT NULL, Registro datetime2(0) NULL, Grupo nvarchar(255) NULL, Categoria nvarchar(500) NULL,
                      Tienda nvarchar(500) NULL, SlaEvaluable bit NOT NULL, DentroSla bit NOT NULL, EsReabierto bit NOT NULL,
                      Horas decimal(19, 6) NULL, EstandarId int NULL, CategoriaEstandar nvarchar(500) NULL, Minutos decimal(9, 2) NULL,
                      Complejidad varchar(10) NULL, Reincide bit NULL);
    INSERT #tk (CodigoTicket, PersonaId, Rol, Fecha, Firma, Registro, Grupo, Categoria, Tienda, SlaEvaluable, DentroSla, EsReabierto,
                Horas, EstandarId, CategoriaEstandar, Minutos, Complejidad)
    SELECT t.CodigoTicket, a.PersonaId, p.Rol, t.Dia, t.FechaFirmaSolucion, t.FechaRegistro, t.Grupo, t.Categoria, t.Tienda,
           t.SlaEvaluable, t.DentroSla, t.EsReabierto, t.HorasResolucion, e.EstandarId, e.CategoriaClave,
           CASE WHEN t.EsReabierto = 1 THEN 0 ELSE e.Minutos END, e.Complejidad
    FROM prod.vw_Fuente_TicketResuelto AS t
    JOIN prod.PersonaAlias AS a ON a.Tipo = 'TECNICO' AND a.Valor = t.Tecnico
                               AND t.Dia >= a.VigenteDesde AND (a.VigenteHasta IS NULL OR t.Dia < a.VigenteHasta)
    JOIN #per AS p ON p.PersonaId = a.PersonaId AND p.Fecha = t.Dia
    OUTER APPLY prod.tvf_Estandar(t.Categoria, t.Dia) AS e
    WHERE t.FechaFirmaSolucion >= @t0 AND t.FechaFirmaSolucion < @t1 AND t.EsPersona = 1;

    -- Lo que el padron aun no cubre: tecnicos de N1/N1.5 con tickets y sin alias.
    INSERT #sinalias (Tecnico, Grupo, Tickets)
    SELECT t.Tecnico, MAX(t.Grupo), COUNT(*)
    FROM prod.vw_Fuente_TicketResuelto AS t
    WHERE t.FechaFirmaSolucion >= @t0 AND t.FechaFirmaSolucion < @t1 AND t.EsPersona = 1
      AND t.Grupo IN (@grSD, @grEU) AND t.Tecnico IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM prod.PersonaAlias AS a WHERE a.Tipo = 'TECNICO' AND a.Valor = t.Tecnico
                        AND t.Dia >= a.VigenteDesde AND (a.VigenteHasta IS NULL OR t.Dia < a.VigenteHasta))
    GROUP BY t.Tecnico;

    -- Reincidencia (EU): misma tienda y categoria, otro ticket en los 30 dias anteriores al registro.
    UPDATE t SET Reincide = CASE WHEN EXISTS (
                     SELECT 1 FROM prod.vw_Fuente_Ticket AS x
                     WHERE x.Tienda = t.Tienda AND x.Categoria = t.Categoria AND x.CodigoTicket <> t.CodigoTicket
                       AND x.FechaRegistro >= DATEADD(DAY, -30, t.Registro) AND x.FechaRegistro < t.Registro) THEN 1 ELSE 0 END
    FROM #tk AS t
    WHERE t.Rol = 'EU' AND t.Tienda IS NOT NULL AND t.Categoria IS NOT NULL AND t.Registro IS NOT NULL;

    INSERT #est (CategoriaClave, EstandarId, Minutos, Tickets)
    SELECT t.CategoriaEstandar, t.EstandarId, MAX(e.Minutos), COUNT(*)
    FROM #tk AS t JOIN prod.EstandarMinutos AS e ON e.EstandarId = t.EstandarId
    GROUP BY t.CategoriaEstandar, t.EstandarId;

    /* --- llamadas contestadas, por alias EXTENSION --- */
    CREATE TABLE #ll (PersonaId int NOT NULL, Fecha date NOT NULL, Contestadas int NOT NULL, Minutos decimal(19, 4) NOT NULL,
                      Primero datetime2(0) NULL, Ultimo datetime2(0) NULL, PRIMARY KEY (PersonaId, Fecha));
    INSERT #ll (PersonaId, Fecha, Contestadas, Minutos, Primero, Ultimo)
    SELECT a.PersonaId, l.Dia, COUNT(*), SUM(ISNULL(l.DuracionSeg, 0)) / 60.0,
           MIN(l.FechaLlamada), MAX(DATEADD(SECOND, ISNULL(l.DuracionSeg, 0), l.FechaLlamada))
    FROM prod.vw_Fuente_Llamada AS l
    JOIN prod.PersonaAlias AS a ON a.Tipo = 'EXTENSION' AND a.Valor = CONVERT(nvarchar(255), l.NumeroAgente)
                               AND l.Dia >= a.VigenteDesde AND (a.VigenteHasta IS NULL OR l.Dia < a.VigenteHasta)
    WHERE l.Dia >= @Desde AND l.Dia <= @Hasta AND l.EsContestada = 1
      AND EXISTS (SELECT 1 FROM #per AS p WHERE p.PersonaId = a.PersonaId AND p.Fecha = l.Dia)
    GROUP BY a.PersonaId, l.Dia;

    /* --- actividades --- */
    CREATE TABLE #act (ActividadId int NOT NULL PRIMARY KEY, PersonaId int NOT NULL, Rol varchar(3) NOT NULL, Fecha date NOT NULL,
                       Codigo varchar(6) NOT NULL, Familia nvarchar(40) NOT NULL, Cantidad decimal(9, 2) NOT NULL,
                       Inicio time(0) NULL, Fin time(0) NULL, DuracionMin int NULL, MinUnidad decimal(19, 4) NULL,
                       PlazoMinutos int NULL, AgentePersonaId int NULL, Cuenta bit NOT NULL);
    INSERT #act (ActividadId, PersonaId, Rol, Fecha, Codigo, Familia, Cantidad, Inicio, Fin, DuracionMin, MinUnidad, PlazoMinutos, AgentePersonaId, Cuenta)
    SELECT v.ActividadId, v.PersonaId, v.Rol, v.Fecha, v.Codigo, v.Familia, v.Cantidad, v.Inicio, v.Fin, v.DuracionMin,
           CASE WHEN v.ConDuracion = 0 AND v.MinutosPorUnidad IS NOT NULL THEN v.Cantidad * v.MinutosPorUnidad END,
           v.PlazoMinutos, v.AgentePersonaId, v.Cuenta
    FROM prod.tvf_ActividadValida(@Desde, @Hasta) AS v
    WHERE v.Anulada = 0;

    CREATE TABLE #slot (PersonaId int NOT NULL, Fecha date NOT NULL, Slot int NOT NULL, PRIMARY KEY (PersonaId, Fecha, Slot));
    INSERT #slot (PersonaId, Fecha, Slot)
    SELECT DISTINCT a.PersonaId, a.Fecha, n.n
    FROM #act AS a
    JOIN (SELECT TOP (96) n = ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 FROM sys.all_objects) AS n
      ON n.n >= DATEDIFF(MINUTE, CONVERT(time(0), '00:00'), a.Inicio) / 15
     AND n.n < DATEDIFF(MINUTE, CONVERT(time(0), '00:00'), a.Fin) / 15
    WHERE a.Cuenta = 1 AND a.Inicio IS NOT NULL;

    /* --- disponibilidad --- */
    CREATE TABLE #disp (PersonaId int NOT NULL, Fecha date NOT NULL, Minutos decimal(9, 2) NOT NULL, Fuente varchar(8) NOT NULL, PRIMARY KEY (PersonaId, Fecha));
    INSERT #disp (PersonaId, Fecha, Minutos, Fuente)
    SELECT t.PersonaId, t.Fecha,
           CASE WHEN t.Minutos - ISNULL(au.M, 0) < 0 THEN 0 ELSE t.Minutos - ISNULL(au.M, 0) END, 'TURNO'
    FROM prod.Turno AS t
    JOIN #per AS p ON p.PersonaId = t.PersonaId AND p.Fecha = t.Fecha
    CROSS APPLY (SELECT Ini = DATEADD(MINUTE, DATEDIFF(MINUTE, CONVERT(time(0), '00:00'), t.InicioTurno), CONVERT(datetime2(0), t.Fecha))) AS s
    CROSS APPLY (SELECT FinT = DATEADD(MINUTE, t.Minutos, s.Ini)) AS f
    -- Dos ausencias que se cruzan se restan dos veces; el CASE de arriba evita que quede negativo.
    OUTER APPLY (SELECT M = SUM(x.Minutos)
                 FROM (SELECT Minutos = DATEDIFF(MINUTE, CASE WHEN u.Inicio > s.Ini THEN u.Inicio ELSE s.Ini END,
                                                         CASE WHEN u.Fin < f.FinT THEN u.Fin ELSE f.FinT END)
                       FROM prod.Ausencia AS u
                       WHERE u.PersonaId = t.PersonaId AND u.Anulada = 0 AND u.Inicio < f.FinT AND u.Fin > s.Ini) AS x) AS au;

    IF @respActivo = 1
        INSERT #disp (PersonaId, Fecha, Minutos, Fuente)
        SELECT e.PersonaId, e.Fecha, DATEDIFF(MINUTE, MIN(e.T), MAX(e.T)), 'RESPALDO'
        FROM (
            SELECT PersonaId, Fecha, T = Firma, N = 1 FROM #tk
            UNION ALL SELECT PersonaId, Fecha, Primero, Contestadas FROM #ll
            UNION ALL SELECT PersonaId, Fecha, Ultimo, 0 FROM #ll
            UNION ALL SELECT PersonaId, Fecha, DATEADD(MINUTE, DATEDIFF(MINUTE, CONVERT(time(0), '00:00'), Inicio), CONVERT(datetime2(0), Fecha)), 1
                      FROM #act WHERE Cuenta = 1 AND Inicio IS NOT NULL
            UNION ALL SELECT PersonaId, Fecha, DATEADD(MINUTE, DATEDIFF(MINUTE, CONVERT(time(0), '00:00'), Fin), CONVERT(datetime2(0), Fecha)), 0
                      FROM #act WHERE Cuenta = 1 AND Fin IS NOT NULL
        ) AS e
        WHERE NOT EXISTS (SELECT 1 FROM #disp AS d WHERE d.PersonaId = e.PersonaId AND d.Fecha = e.Fecha)
          AND NOT EXISTS (SELECT 1 FROM prod.Turno AS t WHERE t.PersonaId = e.PersonaId AND t.Fecha = e.Fecha)
        GROUP BY e.PersonaId, e.Fecha
        HAVING DATEDIFF(MINUTE, MIN(e.T), MAX(e.T)) > 0 AND (@respMin IS NULL OR SUM(e.N) >= @respMin);

    /* --- hechos por persona y dia --- */
    CREATE TABLE #dia (PersonaId int NOT NULL, Fecha date NOT NULL, Rol varchar(3) NOT NULL, TC bit NOT NULL,
                       Tickets int NOT NULL, TicketsSinEstandar int NOT NULL, MinEstandar decimal(19, 4) NOT NULL,
                       Contestadas int NOT NULL, MinLlamada decimal(19, 4) NOT NULL, MinPost decimal(19, 4) NOT NULL,
                       MinActividad decimal(19, 4) NOT NULL, MinDisp decimal(9, 2) NULL, FuenteDisp varchar(8) NULL,
                       PRIMARY KEY (PersonaId, Fecha));
    INSERT #dia
    SELECT p.PersonaId, p.Fecha, p.Rol, p.TC,
           ISNULL(tk.N, 0), ISNULL(tk.SinEst, 0), ISNULL(tk.Mins, 0),
           ISNULL(ll.Contestadas, 0), ISNULL(ll.Minutos, 0), ISNULL(ll.Contestadas, 0) * ISNULL(@post, 0),
           ISNULL(sl.N, 0) * 15 + ISNULL(un.M, 0), d.Minutos, d.Fuente
    FROM #per AS p
    LEFT JOIN (SELECT PersonaId, Fecha, N = COUNT(*), SinEst = SUM(CASE WHEN EstandarId IS NULL THEN 1 ELSE 0 END), Mins = SUM(ISNULL(Minutos, 0))
               FROM #tk GROUP BY PersonaId, Fecha) AS tk ON tk.PersonaId = p.PersonaId AND tk.Fecha = p.Fecha
    LEFT JOIN #ll AS ll ON ll.PersonaId = p.PersonaId AND ll.Fecha = p.Fecha
    LEFT JOIN (SELECT PersonaId, Fecha, N = COUNT(*) FROM #slot GROUP BY PersonaId, Fecha) AS sl ON sl.PersonaId = p.PersonaId AND sl.Fecha = p.Fecha
    LEFT JOIN (SELECT PersonaId, Fecha, M = SUM(MinUnidad) FROM #act WHERE Cuenta = 1 AND MinUnidad IS NOT NULL GROUP BY PersonaId, Fecha) AS un
           ON un.PersonaId = p.PersonaId AND un.Fecha = p.Fecha
    LEFT JOIN #disp AS d ON d.PersonaId = p.PersonaId AND d.Fecha = p.Fecha
    WHERE tk.N IS NOT NULL OR ll.Contestadas IS NOT NULL OR sl.N IS NOT NULL OR un.M IS NOT NULL OR d.Minutos IS NOT NULL;

    INSERT #det (Pase, PersonaId, Fecha, Rol, Tickets, TicketsSinEstandar, MinEstandar, Contestadas, MinLlamada, MinPost, MinActividad, MinDisp, FuenteDisp)
    SELECT v.Pase, d.PersonaId, d.Fecha, d.Rol, d.Tickets, d.TicketsSinEstandar, d.MinEstandar, d.Contestadas, d.MinLlamada, d.MinPost,
           d.MinActividad, d.MinDisp, d.FuenteDisp
    FROM #dia AS d JOIN #vis AS v ON v.PersonaId = d.PersonaId AND d.Fecha >= v.Desde AND d.Fecha < v.Hasta;

    DECLARE @notaPost nvarchar(80) = CASE WHEN @post IS NULL THEN N'Trabajo posterior a la llamada sin medir (cuenta 0).' END;

    /* ======================= SD / EU por persona ======================= */
    -- Utilizacion (y tiempo con evidencia del supervisor, que suma sus actividades).
    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT x.Pase, 'PERSONA', x.Rol, x.PersonaId, CASE WHEN x.Rol = 'SUP' THEN 'SUP.TIEMPO_EVIDENCIA' ELSE x.Rol + '.UTILIZACION' END,
           x.Num, x.Den, x.Num / NULLIF(x.Den, 0), NULL,
           CASE WHEN x.Den IS NULL THEN 'SIN_DATOS' WHEN x.Respaldo > 0 OR (@post IS NULL AND x.Llamadas > 0) OR x.SinEst > 0 THEN 'PARCIAL' ELSE 'COMPLETO' END,
           NULLIF(CONCAT(
               CASE WHEN x.Den IS NULL THEN N'Sin turno capturado ni jornada activa en el periodo. ' END,
               CASE WHEN x.Respaldo > 0 THEN CONCAT(x.Respaldo, N' dia(s) sin turno: se uso la jornada activa (primera a ultima actividad). ') END,
               CASE WHEN x.SinDisp > 0 THEN CONCAT(x.SinDisp, N' dia(s) con trabajo y sin disponibilidad no entran. ') END,
               CASE WHEN x.SinEst > 0 THEN CONCAT(x.SinEst, N' ticket(s) sin estandar vigente valen 0. ') END,
               CASE WHEN x.Llamadas > 0 THEN @notaPost END), N'')
    FROM (
        SELECT v.Pase, d.PersonaId, d.Rol,
               Num = SUM(CASE WHEN d.MinDisp > 0 THEN d.MinEstandar + d.MinLlamada + d.MinPost
                                                      + CASE WHEN d.Rol = 'SUP' THEN d.MinActividad ELSE 0 END END),
               Den = SUM(CASE WHEN d.MinDisp > 0 THEN d.MinDisp END),
               Respaldo = SUM(CASE WHEN d.FuenteDisp = 'RESPALDO' THEN 1 ELSE 0 END),
               SinDisp = SUM(CASE WHEN ISNULL(d.MinDisp, 0) = 0 AND (d.Tickets > 0 OR d.Contestadas > 0 OR d.MinActividad > 0) THEN 1 ELSE 0 END),
               SinEst = SUM(d.TicketsSinEstandar), Llamadas = SUM(d.Contestadas)
        FROM #dia AS d JOIN #vis AS v ON v.PersonaId = d.PersonaId AND d.Fecha >= v.Desde AND d.Fecha < v.Hasta
        WHERE d.Rol IN ('SD', 'EU', 'SUP')
        GROUP BY v.Pase, d.PersonaId, d.Rol
    ) AS x;

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT v.Pase, 'PERSONA', t.Rol, t.PersonaId, t.Rol + '.SLA',
           SUM(CASE WHEN t.SlaEvaluable = 1 AND t.DentroSla = 1 THEN 1 ELSE 0 END), SUM(CASE WHEN t.SlaEvaluable = 1 THEN 1 ELSE 0 END),
           1.0 * SUM(CASE WHEN t.SlaEvaluable = 1 AND t.DentroSla = 1 THEN 1 ELSE 0 END) / NULLIF(SUM(CASE WHEN t.SlaEvaluable = 1 THEN 1 ELSE 0 END), 0), NULL,
           CASE WHEN SUM(CASE WHEN t.SlaEvaluable = 1 THEN 1 ELSE 0 END) = 0 THEN 'SIN_DATOS' ELSE 'COMPLETO' END, NULL
    FROM #tk AS t JOIN #vis AS v ON v.PersonaId = t.PersonaId AND t.Fecha >= v.Desde AND t.Fecha < v.Hasta
    WHERE t.Rol IN ('SD', 'EU')
    GROUP BY v.Pase, t.PersonaId, t.Rol;

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT v.Pase, 'PERSONA', t.Rol, t.PersonaId, t.Rol + '.REABIERTOS',
           SUM(CONVERT(int, t.EsReabierto)), COUNT(*), 1.0 * SUM(CONVERT(int, t.EsReabierto)) / COUNT(*), NULL, 'COMPLETO', NULL
    FROM #tk AS t JOIN #vis AS v ON v.PersonaId = t.PersonaId AND t.Fecha >= v.Desde AND t.Fecha < v.Hasta
    WHERE t.Rol IN ('SD', 'EU')
    GROUP BY v.Pase, t.PersonaId, t.Rol;

    -- QA: incorrectos / evaluados, por el tecnico que firmo la solucion.
    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT v.Pase, 'PERSONA', 'SD', a.PersonaId, 'SD.RECATEGORIZACION',
           SUM(CONVERT(int, q.Incorrecto)), COUNT(*), 1.0 * SUM(CONVERT(int, q.Incorrecto)) / COUNT(*), NULL, 'PARCIAL',
           N'Solo QA (correo); QARE por agente espera su regla.'
    FROM prod.vw_Fuente_QA AS q
    JOIN prod.PersonaAlias AS a ON a.Tipo = 'TECNICO' AND a.Valor = q.Tecnico
                               AND q.Dia >= a.VigenteDesde AND (a.VigenteHasta IS NULL OR q.Dia < a.VigenteHasta)
    JOIN #per AS p ON p.PersonaId = a.PersonaId AND p.Fecha = q.Dia AND p.Rol = 'SD'
    JOIN #vis AS v ON v.PersonaId = a.PersonaId AND q.Dia >= v.Desde AND q.Dia < v.Hasta
    WHERE q.FechaFirmaSolucion >= @t0 AND q.FechaFirmaSolucion < @t1
    GROUP BY v.Pase, a.PersonaId;

    -- Tiempo de resolucion (EU): mediana (Valor) y P90 (Valor2) por complejidad (Clave).
    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT DISTINCT x.Pase, 'PERSONA', x.Cx, x.PersonaId, 'EU.TIEMPO_RES', NULL,
           COUNT(*) OVER (PARTITION BY x.Pase, x.PersonaId, x.Cx),
           PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY x.Horas) OVER (PARTITION BY x.Pase, x.PersonaId, x.Cx),
           PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY x.Horas) OVER (PARTITION BY x.Pase, x.PersonaId, x.Cx),
           'PARCIAL', N'Horas transcurridas de la creacion a la solucion (incluye espera del usuario). Valor = mediana; Valor2 = P90.'
    FROM (SELECT v.Pase, t.PersonaId, Cx = ISNULL(t.Complejidad, 'SIN_CLASIFICAR'), t.Horas
          FROM #tk AS t JOIN #vis AS v ON v.PersonaId = t.PersonaId AND t.Fecha >= v.Desde AND t.Fecha < v.Hasta
          WHERE t.Rol = 'EU' AND t.Horas IS NOT NULL) AS x;

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT v.Pase, 'PERSONA', 'EU', t.PersonaId, 'EU.REINCIDENCIA',
           SUM(CONVERT(int, t.Reincide)), COUNT(*), 1.0 * SUM(CONVERT(int, t.Reincide)) / COUNT(*), NULL, 'PARCIAL',
           CONCAT(SUM(CASE WHEN t.Reincide IS NULL THEN 1 ELSE 0 END), N' ticket(s) sin tienda o categoria no entran.')
    FROM #tk AS t JOIN #vis AS v ON v.PersonaId = t.PersonaId AND t.Fecha >= v.Desde AND t.Fecha < v.Hasta
    WHERE t.Rol = 'EU'
    GROUP BY v.Pase, t.PersonaId
    HAVING COUNT(t.Reincide) > 0;

    /* ======================= SD / EU por grupo (sin nombres) ======================= */
    CREATE TABLE #flr (CodigoTicket nvarchar(100) NOT NULL PRIMARY KEY, Primero nvarchar(255) NULL, Final nvarchar(255) NULL,
                       FueraSD bit NOT NULL, PasoEU bit NOT NULL, FueraSDEU bit NOT NULL);
    INSERT #flr (CodigoTicket, Primero, Final, FueraSD, PasoEU, FueraSDEU)
    SELECT t.CodigoTicket, ISNULL(h1.Grupo, t.Grupo), t.Grupo,
           CASE WHEN ISNULL(t.Grupo, N'') <> @grSD OR EXISTS (SELECT 1 FROM prod.vw_Fuente_TicketGrupo AS h WHERE h.CodigoTicket = t.CodigoTicket AND ISNULL(h.Grupo, N'') <> @grSD) THEN 1 ELSE 0 END,
           CASE WHEN t.Grupo = @grEU OR EXISTS (SELECT 1 FROM prod.vw_Fuente_TicketGrupo AS h WHERE h.CodigoTicket = t.CodigoTicket AND h.Grupo = @grEU) THEN 1 ELSE 0 END,
           CASE WHEN ISNULL(t.Grupo, N'') NOT IN (@grSD, @grEU) OR EXISTS (SELECT 1 FROM prod.vw_Fuente_TicketGrupo AS h WHERE h.CodigoTicket = t.CodigoTicket AND ISNULL(h.Grupo, N'') NOT IN (@grSD, @grEU)) THEN 1 ELSE 0 END
    FROM (SELECT DISTINCT CodigoTicket, Grupo FROM prod.vw_Fuente_TicketResuelto
          WHERE FechaFirmaSolucion >= @t0 AND FechaFirmaSolucion < @t1 AND (@histDesde IS NULL OR FechaRegistro >= @histDesde)) AS t
    OUTER APPLY (SELECT TOP (1) h.Grupo FROM prod.vw_Fuente_TicketGrupo AS h WHERE h.CodigoTicket = t.CodigoTicket ORDER BY h.VigenteDesde) AS h1;

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT 'G', 'GRUPO', @grSD, NULL, 'SD.FLR', n.Num, n.Den, 1.0 * n.Num / NULLIF(n.Den, 0), NULL,
           CASE WHEN n.Den = 0 THEN 'SIN_DATOS' ELSE 'PARCIAL' END,
           CONCAT(N'Historial de grupos por corrida del ETL; tickets registrados desde ', CONVERT(nvarchar(10), @histDesde, 23), N'.')
    FROM (SELECT Num = SUM(CASE WHEN Primero = @grSD AND FueraSD = 0 THEN 1 ELSE 0 END), Den = SUM(CASE WHEN Primero = @grSD THEN 1 ELSE 0 END) FROM #flr) AS n;

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT 'G', 'GRUPO', @grEU, NULL, 'EU.CONTENCION', n.Num, n.Den, 1.0 * n.Num / NULLIF(n.Den, 0), NULL,
           CASE WHEN n.Den = 0 THEN 'SIN_DATOS' ELSE 'PARCIAL' END,
           N'Resuelto por End User sin pasar a N2/N3; historial por corrida del ETL.'
    FROM (SELECT Num = SUM(CASE WHEN PasoEU = 1 AND Final = @grEU AND FueraSDEU = 0 THEN 1 ELSE 0 END), Den = SUM(CONVERT(int, PasoEU)) FROM #flr) AS n;

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT 'G', 'GRUPO', N'LLAMADAS', NULL, 'SD.ABANDONO', n.Num, n.Den, 1.0 * n.Num / NULLIF(n.Den, 0), NULL,
           CASE WHEN n.Den = 0 THEN 'SIN_DATOS' ELSE 'COMPLETO' END,
           CONCAT(N'Ultima llamada cargada: ', ISNULL(CONVERT(nvarchar(16), n.Ultima, 120), N'(ninguna)'), N'.')
    FROM (SELECT Num = ISNULL(SUM(CONVERT(int, EsAbandonoContable)), 0), Den = COUNT(*),
                 Ultima = (SELECT MAX(FechaLlamada) FROM prod.vw_Fuente_Llamada)
          FROM prod.vw_Fuente_Llamada WHERE Dia >= @Desde AND Dia <= @Hasta) AS n;

    /* ======================= Supervisores ======================= */
    -- Utilizacion de cada agente en las fechas de cada equipo (base de equipo, dispersion y coaching).
    CREATE TABLE #ag (Pase char(1) NOT NULL, SupervisorId int NOT NULL, PersonaId int NOT NULL, Rol varchar(3) NOT NULL, TC bit NOT NULL,
                      Num decimal(19, 4) NULL, Den decimal(19, 4) NULL, NumTurno decimal(19, 4) NULL, DenTurno decimal(19, 4) NULL,
                      Tickets int NOT NULL, Reab int NOT NULL, SlaEval int NOT NULL, SlaDentro int NOT NULL);
    INSERT #ag
    SELECT v.Pase, e.SupervisorId, d.PersonaId, MAX(d.Rol), CONVERT(bit, MIN(CONVERT(int, d.TC))),
           SUM(CASE WHEN d.MinDisp > 0 THEN d.MinEstandar + d.MinLlamada + d.MinPost END), SUM(CASE WHEN d.MinDisp > 0 THEN d.MinDisp END),
           SUM(CASE WHEN d.FuenteDisp = 'TURNO' AND d.MinDisp > 0 THEN d.MinEstandar + d.MinLlamada + d.MinPost END),
           SUM(CASE WHEN d.FuenteDisp = 'TURNO' AND d.MinDisp > 0 THEN d.MinDisp END),
           ISNULL(SUM(tk.N), 0), ISNULL(SUM(tk.Reab), 0), ISNULL(SUM(tk.Ev), 0), ISNULL(SUM(tk.Den), 0)
    FROM #dia AS d
    JOIN #eq AS e ON e.PersonaId = d.PersonaId AND e.Fecha = d.Fecha
    JOIN #vis AS v ON v.PersonaId = e.SupervisorId AND d.Fecha >= v.Desde AND d.Fecha < v.Hasta
    LEFT JOIN (SELECT PersonaId, Fecha, N = COUNT(*), Reab = SUM(CONVERT(int, EsReabierto)), Ev = SUM(CONVERT(int, SlaEvaluable)),
                      Den = SUM(CASE WHEN SlaEvaluable = 1 AND DentroSla = 1 THEN 1 ELSE 0 END)
               FROM #tk GROUP BY PersonaId, Fecha) AS tk ON tk.PersonaId = d.PersonaId AND tk.Fecha = d.Fecha
    WHERE d.Rol IN ('SD', 'EU')
    GROUP BY v.Pase, e.SupervisorId, d.PersonaId;

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT g.Pase, 'EQUIPO', k.Clave, g.SupervisorId, 'SUP.EQUIPO', k.Num, k.Den, k.Num / NULLIF(k.Den, 0), NULL,
           CASE WHEN ISNULL(k.Den, 0) = 0 THEN 'SIN_DATOS' ELSE 'PARCIAL' END, NULL
    FROM (SELECT Pase, SupervisorId, Agentes = COUNT(*), Num = SUM(Num), Den = SUM(Den), Tickets = SUM(Tickets), Reab = SUM(Reab),
                 SlaEval = SUM(SlaEval), SlaDentro = SUM(SlaDentro)
          FROM #ag GROUP BY Pase, SupervisorId) AS g
    CROSS APPLY (VALUES ('SLA', CONVERT(decimal(19, 4), g.SlaDentro), CONVERT(decimal(19, 4), g.SlaEval)),
                        ('REABIERTOS', g.Reab, g.Tickets),
                        ('UTILIZACION', g.Num, g.Den),
                        ('AGENTES', g.Agentes, 1)) AS k (Clave, Num, Den);

    -- Mediana de utilizacion por rol: de todos (pase T), solo turno capturado y tiempo completo.
    DECLARE @medSD decimal(19, 6), @medEU decimal(19, 6);
    SELECT @medSD = MAX(CASE WHEN Rol = 'SD' THEN Med END), @medEU = MAX(CASE WHEN Rol = 'EU' THEN Med END)
    FROM (SELECT DISTINCT d.Rol, Med = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY d.U) OVER (PARTITION BY d.Rol), N = COUNT(*) OVER (PARTITION BY d.Rol)
          FROM (SELECT x.PersonaId, x.Rol, U = SUM(x.MinEstandar + x.MinLlamada + x.MinPost) / NULLIF(SUM(x.MinDisp), 0)
                FROM #dia AS x
                WHERE x.FuenteDisp = 'TURNO' AND x.MinDisp > 0 AND x.TC = 1 AND x.Rol IN ('SD', 'EU')
                GROUP BY x.PersonaId, x.Rol) AS d
          WHERE d.U IS NOT NULL) AS m
    WHERE m.N >= @minAg;

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT DISTINCT x.Pase, 'PERSONA', 'SUP', x.SupervisorId, 'SUP.DISPERSION', NULL, x.N,
           CASE WHEN x.N >= @minAg THEN x.Sd / NULLIF(x.Prom, 0) END, NULL,
           CASE WHEN x.N >= @minAg AND x.Prom > 0 THEN 'COMPLETO' ELSE 'SIN_DATOS' END,
           CASE WHEN x.N < @minAg THEN CONCAT(N'Menos de ', @minAg, N' agentes de tiempo completo con turno capturado.') END
    FROM (SELECT Pase, SupervisorId, N = COUNT(*) OVER (PARTITION BY Pase, SupervisorId),
                 Sd = STDEV(U) OVER (PARTITION BY Pase, SupervisorId), Prom = AVG(U) OVER (PARTITION BY Pase, SupervisorId)
          FROM (SELECT Pase, SupervisorId, U = NumTurno / NULLIF(DenTurno, 0) FROM #ag WHERE TC = 1 AND DenTurno > 0) AS a) AS x;

    -- Coaching: agentes bajo el umbral de la mediana de su rol o sobre la meta de reabiertos, y cuantos tuvieron CAL-03 del supervisor.
    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT a.Pase, 'PERSONA', 'SUP', a.SupervisorId, 'SUP.COACHING',
           SUM(c.Tiene), COUNT(*), NULL, NULL,
           CASE WHEN @medSD IS NULL AND @medEU IS NULL AND @metaReab IS NULL THEN 'SIN_DATOS' ELSE 'PARCIAL' END,
           CASE WHEN @medSD IS NULL OR @medEU IS NULL THEN N'Sin mediana de utilizacion para algun rol (pocos agentes con turno): cuentan solo los reabiertos.' END
    FROM #ag AS a
    CROSS APPLY (SELECT Tiene = CASE WHEN EXISTS (SELECT 1 FROM #act AS x WHERE x.Codigo = 'CAL-03' AND x.Cuenta = 1
                                                    AND x.PersonaId = a.SupervisorId AND x.AgentePersonaId = a.PersonaId) THEN 1 ELSE 0 END) AS c
    WHERE (a.DenTurno > 0 AND a.NumTurno / a.DenTurno < @umbral * CASE a.Rol WHEN 'SD' THEN @medSD ELSE @medEU END)
       OR (@metaReab IS NOT NULL AND a.Tickets > 0 AND 100.0 * a.Reab / a.Tickets > @metaReab)
    GROUP BY a.Pase, a.SupervisorId;
    UPDATE #r SET Valor = Numerador / NULLIF(Denominador, 0) WHERE Kpi = 'SUP.COACHING';

    -- Perfil del tiempo: minutos de actividades que cuentan, por familia (Clave).
    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT v.Pase, 'PERSONA', a.Familia, a.PersonaId, 'SUP.PERFIL', SUM(a.DuracionMin), MAX(t.Total),
           1.0 * SUM(a.DuracionMin) / NULLIF(MAX(t.Total), 0), NULL, 'COMPLETO', NULL
    FROM #act AS a
    JOIN #vis AS v ON v.PersonaId = a.PersonaId AND a.Fecha >= v.Desde AND a.Fecha < v.Hasta
    CROSS APPLY (SELECT Total = SUM(b.DuracionMin) FROM #act AS b
                 WHERE b.PersonaId = a.PersonaId AND b.Rol = 'SUP' AND b.Cuenta = 1 AND b.DuracionMin IS NOT NULL
                   AND b.Fecha >= v.Desde AND b.Fecha < v.Hasta) AS t
    WHERE a.Rol = 'SUP' AND a.Cuenta = 1 AND a.DuracionMin IS NOT NULL
    GROUP BY v.Pase, a.PersonaId, a.Familia;

    -- Escalaciones a tiempo: solo si hay plazo (decision H3); la duracion registrada va hasta la respuesta.
    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT v.Pase, 'PERSONA', 'SUP', a.PersonaId, 'SUP.ESCALACIONES',
           SUM(CASE WHEN a.PlazoMinutos IS NOT NULL AND a.DuracionMin <= a.PlazoMinutos THEN 1 ELSE 0 END),
           SUM(CASE WHEN a.PlazoMinutos IS NOT NULL THEN 1 ELSE 0 END),
           1.0 * SUM(CASE WHEN a.PlazoMinutos IS NOT NULL AND a.DuracionMin <= a.PlazoMinutos THEN 1 ELSE 0 END)
               / NULLIF(SUM(CASE WHEN a.PlazoMinutos IS NOT NULL THEN 1 ELSE 0 END), 0), NULL,
           CASE WHEN SUM(CASE WHEN a.PlazoMinutos IS NOT NULL THEN 1 ELSE 0 END) = 0 THEN 'SIN_DATOS' ELSE 'PARCIAL' END,
           CONCAT(COUNT(*), N' escalacion(es) registradas. ',
                  CASE WHEN SUM(CASE WHEN a.PlazoMinutos IS NOT NULL THEN 1 ELSE 0 END) = 0 THEN N'Sin plazo definido (decision H3): no se califica.' END)
    FROM #act AS a JOIN #vis AS v ON v.PersonaId = a.PersonaId AND a.Fecha >= v.Desde AND a.Fecha < v.Hasta
    WHERE a.Codigo LIKE 'ESC-%' AND a.Cuenta = 1 AND a.Rol = 'SUP'
    GROUP BY v.Pase, a.PersonaId;

    -- Auditorias: tickets y llamadas revisados / agentes del equipo en el periodo.
    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT g.Pase, 'PERSONA', 'SUP', g.SupervisorId, 'SUP.AUDITORIAS', ISNULL(r.Revisados, 0), g.Agentes,
           ISNULL(r.Revisados, 0) / NULLIF(g.Agentes, 0), NULL, 'COMPLETO', NULL
    FROM (SELECT Pase, SupervisorId, Agentes = CONVERT(decimal(19, 4), COUNT(*)) FROM #ag GROUP BY Pase, SupervisorId) AS g
    OUTER APPLY (SELECT Revisados = SUM(a.Cantidad) FROM #act AS a
                 JOIN #vis AS v ON v.Pase = g.Pase AND v.PersonaId = a.PersonaId AND a.Fecha >= v.Desde AND a.Fecha < v.Hasta
                 WHERE a.PersonaId = g.SupervisorId AND a.Codigo IN ('CAL-01', 'CAL-02') AND a.Cuenta = 1) AS r;

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT 'G', 'GLOBAL', 'SUP', NULL, 'SUP.COMPUESTA', NULL, NULL, NULL, NULL, 'SIN_DATOS',
           N'Bloqueado (decision H5): falta definir cada capa como un solo numero. Pesos propuestos 60/40 sin validar.';

    /* ======================= Incident Managers ======================= */
    CREATE TABLE #inc (Fuente varchar(4) NOT NULL, IncidenteId int NOT NULL, Fecha date NOT NULL, EnPeriodo bit NOT NULL,
                       Severidad char(2) NULL, Tipo varchar(12) NULL, Inicio datetime2(0) NULL, Fin datetime2(0) NULL, DuracionMin int NULL,
                       AvisoIm datetime2(0) NULL, WarRoom datetime2(0) NULL, Cruce bit NOT NULL, Ubicacion nvarchar(200) NULL,
                       TicketPadre nvarchar(400) NULL, Causa nvarchar(400) NULL, TicketProblema nvarchar(200) NULL, Aplicacion nvarchar(200) NULL,
                       PRIMARY KEY (Fuente, IncidenteId));
    INSERT #inc
    SELECT i.Fuente, i.IncidenteId, i.Fecha, CASE WHEN i.Fecha >= @Desde THEN 1 ELSE 0 END, i.Severidad, i.Tipo, i.Inicio, i.Fin,
           CASE WHEN i.DuracionMin IS NOT NULL THEN i.DuracionMin WHEN i.Fin >= i.Inicio THEN DATEDIFF(MINUTE, i.Inicio, i.Fin) END,
           i.AvisoIm, i.WarRoom, i.CruceMedianoche, i.Ubicacion, i.TicketPadre, i.Causa, i.TicketProblema, i.Aplicacion
    FROM prod.vw_Fuente_Incidente AS i
    WHERE i.Fecha >= DATEADD(DAY, -30, @Desde) AND i.Fecha <= @Hasta;

    CREATE TABLE #incIm (Fuente varchar(4) NOT NULL, IncidenteId int NOT NULL, PersonaId int NOT NULL, PRIMARY KEY (Fuente, IncidenteId, PersonaId));
    INSERT #incIm (Fuente, IncidenteId, PersonaId)
    SELECT DISTINCT i.Fuente, i.IncidenteId, COALESCE(pc.PersonaId, pa.PersonaId)
    FROM #inc AS i
    JOIN prod.vw_Fuente_IncidenteIm AS m ON m.Fuente = i.Fuente AND m.IncidenteId = i.IncidenteId
    LEFT JOIN prod.Persona AS pc ON pc.Cuenta = m.Cuenta
    LEFT JOIN prod.PersonaAlias AS pa ON m.NombreIm IS NOT NULL AND pa.Tipo = 'NOMBRE_IM' AND pa.Valor = m.NombreIm
                                     AND i.Fecha >= pa.VigenteDesde AND (pa.VigenteHasta IS NULL OR i.Fecha < pa.VigenteHasta)
    WHERE i.EnPeriodo = 1 AND COALESCE(pc.PersonaId, pa.PersonaId) IS NOT NULL;

    -- Cada incidente del periodo bajo cada filtro de fuente, con sus banderas.
    CREATE TABLE #incF (Filtro varchar(5) NOT NULL, Fuente varchar(4) NOT NULL, IncidenteId int NOT NULL, Fecha date NOT NULL,
                        Sev char(2) NULL, Peso int NOT NULL,
                        WrMin int NULL, WrEnMeta bit NULL, Cruce bit NOT NULL,
                        Restab bit NULL, Masivo bit NOT NULL, Completo bit NULL, PasoPrb bit NULL, Recurre bit NULL,
                        PRIMARY KEY (Filtro, Fuente, IncidenteId));
    INSERT #incF
    SELECT f.Filtro, i.Fuente, i.IncidenteId, i.Fecha, i.Severidad,
           CASE i.Severidad WHEN 'S1' THEN 8 WHEN 'S2' THEN 4 WHEN 'S3' THEN 2 WHEN 'S4' THEN 1 ELSE 0 END,
           w.Minutos,
           CASE WHEN w.Minutos IS NULL THEN NULL
                WHEN w.Minutos <= CASE i.Severidad WHEN 'S1' THEN @wr1 ELSE @wr2 END THEN 1 ELSE 0 END,
           i.Cruce,
           CASE WHEN i.Severidad IN ('S1', 'S2') AND i.DuracionMin IS NOT NULL
                THEN CASE WHEN i.DuracionMin <= CASE i.Severidad WHEN 'S1' THEN @obj1 ELSE @obj2 END THEN 1 ELSE 0 END END,
           CASE WHEN i.Tipo = 'MASIVO' THEN 1 ELSE 0 END,
           CASE WHEN i.Tipo = 'MASIVO'
                THEN CASE WHEN i.Inicio IS NOT NULL AND i.Fin IS NOT NULL AND i.Ubicacion IS NOT NULL AND i.TicketPadre IS NOT NULL
                               AND (@conCausa = 0 OR i.Causa IS NOT NULL) THEN 1 ELSE 0 END END,
           CASE WHEN i.Severidad IN ('S1', 'S2')
                THEN CASE WHEN EXISTS (SELECT 1 FROM prod.vw_Fuente_Problema AS p
                                       CROSS APPLY prod.tvf_DiasHabiles(i.Fecha, CONVERT(date, p.FechaCreacion)) AS dh
                                       WHERE p.Codigo = i.TicketProblema AND dh.Dias <= @prbDias) THEN 1 ELSE 0 END END,
           CASE WHEN i.Aplicacion IS NOT NULL
                THEN CASE WHEN EXISTS (SELECT 1 FROM #inc AS x
                                       WHERE (f.Filtro = 'AMBAS' OR x.Fuente = f.Filtro) AND x.Aplicacion = i.Aplicacion
                                         AND NOT (x.Fuente = i.Fuente AND x.IncidenteId = i.IncidenteId)
                                         AND ISNULL(x.Inicio, x.Fecha) < ISNULL(i.Inicio, i.Fecha)
                                         AND ISNULL(x.Inicio, x.Fecha) >= DATEADD(DAY, -30, ISNULL(i.Inicio, i.Fecha))) THEN 1 ELSE 0 END END
    FROM #fte AS f
    JOIN #inc AS i ON (f.Filtro = 'AMBAS' OR i.Fuente = f.Filtro)
    CROSS APPLY (SELECT Minutos = CASE WHEN i.Severidad IN ('S1', 'S2') AND i.AvisoIm IS NOT NULL AND i.WarRoom >= i.AvisoIm
                                       THEN DATEDIFF(MINUTE, i.AvisoIm, i.WarRoom) END) AS w
    WHERE i.EnPeriodo = 1;

    -- Por IM (PersonaId) y del equipo (PersonaId NULL); Clave = filtro de fuente.
    CREATE TABLE #imx (Filtro varchar(5) NOT NULL, Pase char(1) NOT NULL, PersonaId int NULL, Fuente varchar(4) NOT NULL, IncidenteId int NOT NULL);
    INSERT #imx (Filtro, Pase, PersonaId, Fuente, IncidenteId)
    SELECT f.Filtro, v.Pase, m.PersonaId, f.Fuente, f.IncidenteId
    FROM #incF AS f
    JOIN #incIm AS m ON m.Fuente = f.Fuente AND m.IncidenteId = f.IncidenteId
    JOIN #vis AS v ON v.PersonaId = m.PersonaId AND f.Fecha >= v.Desde AND f.Fecha < v.Hasta
    UNION ALL
    SELECT f.Filtro, 'G', NULL, f.Fuente, f.IncidenteId FROM #incF AS f;

    DECLARE @notaFte nvarchar(200) = N'Con las dos fuentes, un incidente capturado en el sitio y tambien en el Excel cuenta dos veces (sin fecha de corte, decision H2). ';

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT DISTINCT y.Pase, CASE WHEN y.PersonaId IS NULL THEN 'GLOBAL' ELSE 'PERSONA' END, y.Filtro, y.PersonaId, 'IM.WAR_ROOM',
           SUM(CONVERT(int, y.WrEnMeta)) OVER (PARTITION BY y.Pase, y.Filtro, y.PersonaId),
           COUNT(*) OVER (PARTITION BY y.Pase, y.Filtro, y.PersonaId),
           PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY y.WrMin) OVER (PARTITION BY y.Pase, y.Filtro, y.PersonaId), NULL,
           'PARCIAL',
           CONCAT(N'Valor = mediana de minutos; Numerador = dentro de la meta (S1 ', @wr1, N', S2 ', @wr2, N' min, por validar). ',
                  CASE WHEN SUM(CONVERT(int, y.Cruce)) OVER (PARTITION BY y.Pase, y.Filtro, y.PersonaId) > 0
                       THEN CONCAT(SUM(CONVERT(int, y.Cruce)) OVER (PARTITION BY y.Pase, y.Filtro, y.PersonaId), N' con horas del Excel que cruzan la medianoche (fecha supuesta). ') END,
                  CASE WHEN y.Filtro = 'AMBAS' THEN @notaFte END)
    FROM (SELECT x.Pase, x.Filtro, x.PersonaId, f.WrMin, f.WrEnMeta, f.Cruce
          FROM #imx AS x JOIN #incF AS f ON f.Filtro = x.Filtro AND f.Fuente = x.Fuente AND f.IncidenteId = x.IncidenteId
          WHERE f.WrMin IS NOT NULL) AS y;

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT x.Pase, CASE WHEN x.PersonaId IS NULL THEN 'GLOBAL' ELSE 'PERSONA' END, x.Filtro, x.PersonaId, k.Kpi,
           k.Num, k.Den, 1.0 * k.Num / NULLIF(k.Den, 0), NULL,
           CASE WHEN ISNULL(k.Den, 0) = 0 THEN 'SIN_DATOS' ELSE 'PARCIAL' END,
           NULLIF(CONCAT(k.Nota, CASE WHEN x.Filtro = 'AMBAS' THEN @notaFte END), N'')
    FROM (SELECT x.Pase, x.Filtro, x.PersonaId,
                 RestN = SUM(CONVERT(int, f.Restab)), RestD = COUNT(f.Restab),
                 RegN = SUM(CONVERT(int, f.Completo)), RegD = SUM(CONVERT(int, f.Masivo)),
                 PrbN = SUM(CONVERT(int, f.PasoPrb)), PrbD = COUNT(f.PasoPrb),
                 RecN = SUM(CONVERT(int, f.Recurre)), RecD = COUNT(f.Recurre)
          FROM #imx AS x JOIN #incF AS f ON f.Filtro = x.Filtro AND f.Fuente = x.Fuente AND f.IncidenteId = x.IncidenteId
          GROUP BY x.Pase, x.Filtro, x.PersonaId) AS x
    CROSS APPLY (VALUES
        ('IM.RESTABLECIDO', x.RestN, x.RestD, CONCAT(N'Objetivos S1 ', @obj1, N' y S2 ', @obj2, N' min',
                                                     CASE WHEN @objValidado = 0 THEN N' por validar (decision H8)' END, N'. ')),
        ('IM.REGISTRO', x.RegN, x.RegD, CASE WHEN @conCausa = 0 THEN N'Sin la causa del catalogo (decision H10): inicio, fin, tienda y ticket padre. '
                                             ELSE N'Con la causa (crit.CausaIM); lo capturado en el sitio no la tiene. ' END),
        ('IM.PASO_PRB', x.PrbN, x.PrbD, CONCAT(N'PRB en dbo.Problem creado a ', @prbDias, N' dias habiles o menos (sin feriados); TicketProblema es texto libre. ')),
        ('IM.RECURRENCIA', x.RecN, x.RecD, N'Misma aplicacion en los 30 dias anteriores; no hay campo de sintoma. ')
    ) AS k (Kpi, Num, Den, Nota);

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT 'G', 'GLOBAL', f.Filtro, NULL, 'IM.HIJOS', NULL, NULL, NULL, NULL, 'SIN_DATOS',
           N'Bloqueado (decision H9): falta la regla para ligar hijos (script 101).'
    FROM #fte AS f;

    -- Carga: incidentes ponderados (Numerador) + horas de war room conducido (INC-01, Valor2). Para repartir, no para ranking.
    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT x.Pase, 'PERSONA', x.Filtro, x.PersonaId, 'IM.CARGA', x.Peso, NULL, x.Peso + ISNULL(wr.Horas, 0), wr.Horas, 'PARCIAL',
           CONCAT(N'Incidentes ponderados S1=8, S2=4, S3=2, S4=1 mas horas de war room conducido (INC-01). ',
                  CASE WHEN x.Filtro = 'AMBAS' THEN @notaFte END)
    FROM (SELECT x.Pase, x.Filtro, x.PersonaId, Peso = SUM(f.Peso)
          FROM #imx AS x JOIN #incF AS f ON f.Filtro = x.Filtro AND f.Fuente = x.Fuente AND f.IncidenteId = x.IncidenteId
          WHERE x.PersonaId IS NOT NULL
          GROUP BY x.Pase, x.Filtro, x.PersonaId) AS x
    OUTER APPLY (SELECT Horas = SUM(a.DuracionMin) / 60.0 FROM #act AS a
                 JOIN #vis AS v ON v.Pase = x.Pase AND v.PersonaId = a.PersonaId AND a.Fecha >= v.Desde AND a.Fecha < v.Hasta
                 WHERE a.PersonaId = x.PersonaId AND a.Codigo = 'INC-01' AND a.Cuenta = 1) AS wr;

    /* ======================= Problemas ======================= */
    -- Totales oficiales: la corrida de efectividad mas reciente al cierre del periodo.
    DECLARE @corr TABLE (TicketsEvitados decimal(19, 6), Compromiso decimal(19, 6), Logro decimal(19, 6), IniciativasMedidas int,
                         IniciativasEfectivas int, EvaluablesRebote int, ConRebote int, FechaCalculo datetime2(0));
    INSERT @corr
    SELECT TOP (1) TicketsEvitados, Compromiso, Logro, IniciativasMedidas, IniciativasEfectivas, EvaluablesRebote, ConRebote, FechaCalculo
    FROM dbo.ExpEfectividadCorrida WHERE FechaCalculo < @t1 ORDER BY FechaCalculo DESC, Id DESC;
    DECLARE @notaCorr nvarchar(120) = (SELECT CONCAT(N'Calculo de efectividad del ', CONVERT(nvarchar(16), FechaCalculo, 120), N'.') FROM @corr);

    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT 'G', 'GLOBAL', 'PRB', NULL, k.Kpi, k.Num, k.Den, CASE WHEN k.Kpi = 'PRB.EVITADOS' THEN k.Num ELSE k.Num / NULLIF(k.Den, 0) END, NULL,
           CASE WHEN c.FechaCalculo IS NULL OR (k.Kpi <> 'PRB.EVITADOS' AND ISNULL(k.Den, 0) = 0) THEN 'SIN_DATOS' ELSE 'COMPLETO' END,
           ISNULL(@notaCorr, N'Sin calculo de efectividad antes del cierre del periodo.')
    FROM (SELECT x = 1) AS uno
    LEFT JOIN @corr AS c ON 1 = 1
    CROSS APPLY (VALUES ('PRB.EVITADOS', c.TicketsEvitados, CONVERT(decimal(19, 6), NULL)),
                        ('PRB.LOGRO', c.Logro, c.Compromiso),
                        ('PRB.EFECTIVAS', CONVERT(decimal(19, 6), c.IniciativasEfectivas), CONVERT(decimal(19, 6), c.IniciativasMedidas)),
                        ('PRB.REBOTE', CONVERT(decimal(19, 6), c.ConRebote), CONVERT(decimal(19, 6), c.EvaluablesRebote))) AS k (Kpi, Num, Den);

    -- Por owner (alias OWNER_PRB): reparto de la foto actual de dbo.ExpEfectividad, sin validar contra la corrida.
    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT x.Pase, 'PERSONA', 'PRB', x.PersonaId, k.Kpi, k.Num, k.Den, CASE WHEN k.Kpi = 'PRB.EVITADOS' THEN k.Num ELSE k.Num / NULLIF(k.Den, 0) END, NULL,
           'PARCIAL', N'Foto actual de dbo.ExpEfectividad repartida por OwnerProblem (sin validar contra los totales).'
    FROM (SELECT v.Pase, a.PersonaId, Evit = SUM(e.Evitados), Logro = SUM(e.Logro), Comp = SUM(e.Compromiso),
                 Ef = SUM(CASE WHEN e.Compromiso > 0 AND e.Logro >= 0.9 * e.Compromiso THEN 1 ELSE 0 END),
                 Med = SUM(CASE WHEN e.Compromiso > 0 THEN 1 ELSE 0 END)
          FROM dbo.ExpEfectividad AS e
          JOIN prod.vw_Fuente_Problema AS p ON p.Codigo = e.Codigo
          JOIN prod.PersonaAlias AS a ON a.Tipo = 'OWNER_PRB' AND a.Valor = p.OwnerProblem
                                     AND @Hasta >= a.VigenteDesde AND (a.VigenteHasta IS NULL OR @Hasta < a.VigenteHasta)
          JOIN #vis AS v ON v.PersonaId = a.PersonaId AND @Hasta >= v.Desde AND @Hasta < v.Hasta
          GROUP BY v.Pase, a.PersonaId) AS x
    CROSS APPLY (VALUES ('PRB.EVITADOS', x.Evit, CONVERT(decimal(19, 6), NULL)), ('PRB.LOGRO', x.Logro, x.Comp),
                        ('PRB.EFECTIVAS', CONVERT(decimal(19, 6), x.Ef), CONVERT(decimal(19, 6), x.Med))) AS k (Kpi, Num, Den);

    -- Vencidas: promedio por aviso enviado en el periodo.
    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT ISNULL(v.Pase, 'G'), CASE WHEN a.PersonaId IS NULL THEN 'GLOBAL' ELSE 'PERSONA' END, 'PRB', a.PersonaId, 'PRB.VENCIDAS',
           SUM(e.Vencidas), COUNT(*), 1.0 * SUM(e.Vencidas) / COUNT(*), NULL, 'COMPLETO', NULL
    FROM dbo.AvisoProblemsEnvio AS e
    CROSS APPLY (SELECT Dia = CONVERT(date, e.TerminadoEn)) AS d
    OUTER APPLY (SELECT G = 1 UNION ALL SELECT 2) AS dup
    LEFT JOIN prod.PersonaAlias AS a ON dup.G = 2 AND a.Tipo = 'OWNER_PRB' AND a.Valor = e.OwnerProblem
                                    AND d.Dia >= a.VigenteDesde AND (a.VigenteHasta IS NULL OR d.Dia < a.VigenteHasta)
    LEFT JOIN #vis AS v ON v.PersonaId = a.PersonaId AND d.Dia >= v.Desde AND d.Dia < v.Hasta
    WHERE e.TerminadoEn >= @t0 AND e.TerminadoEn < @t1 AND e.Vencidas IS NOT NULL AND e.Repetido = 0
      AND (dup.G = 1 OR v.Pase IS NOT NULL)
    GROUP BY ISNULL(v.Pase, 'G'), a.PersonaId;

    -- Fechas recorridas: cambios hacia adelante registrados en el periodo (sin reconstruidos).
    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT ISNULL(v.Pase, 'G'), CASE WHEN a.PersonaId IS NULL THEN 'GLOBAL' ELSE 'PERSONA' END, 'PRB', a.PersonaId, 'PRB.FECHAS',
           COUNT(*), NULL, COUNT(*), NULL, 'COMPLETO', N'Excluye filas reconstruidas.'
    FROM dbo.ProblemFechaEvento AS e
    JOIN prod.vw_Fuente_Problema AS p ON p.Codigo = e.Codigo
    CROSS APPLY (SELECT Dia = CONVERT(date, e.FechaRegistro)) AS d
    OUTER APPLY (SELECT G = 1 UNION ALL SELECT 2) AS dup
    LEFT JOIN prod.PersonaAlias AS a ON dup.G = 2 AND a.Tipo = 'OWNER_PRB' AND a.Valor = p.OwnerProblem
                                    AND d.Dia >= a.VigenteDesde AND (a.VigenteHasta IS NULL OR d.Dia < a.VigenteHasta)
    LEFT JOIN #vis AS v ON v.PersonaId = a.PersonaId AND d.Dia >= v.Desde AND d.Dia < v.Hasta
    WHERE e.FechaRegistro >= @t0 AND e.FechaRegistro < @t1 AND ISNULL(e.Reconstruido, 0) = 0
      AND e.FechaAnterior IS NOT NULL AND e.FechaNueva > e.FechaAnterior
      AND (dup.G = 1 OR v.Pase IS NOT NULL)
    GROUP BY ISNULL(v.Pase, 'G'), a.PersonaId;

    -- Tiempo a causa raiz: de la ultima entrada a Analisis a la entrada a Solucion, PRBs que llegaron a Solucion en el periodo.
    INSERT #r (Pase, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT DISTINCT y.Pase, CASE WHEN y.PersonaId IS NULL THEN 'GLOBAL' ELSE 'PERSONA' END, 'PRB', y.PersonaId, 'PRB.CAUSA_RAIZ', NULL,
           COUNT(*) OVER (PARTITION BY y.Pase, y.PersonaId),
           PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY y.Dias) OVER (PARTITION BY y.Pase, y.PersonaId), NULL, 'PARCIAL',
           CONCAT(N'Mediana de dias de "', @estA, N'" a "', @estS, N'"; exacto solo desde que existe el registro de estados.')
    FROM (SELECT Pase = ISNULL(v.Pase, 'G'), PersonaId = CASE WHEN dup.G = 2 THEN a.PersonaId END, s.Dias
          FROM (SELECT e.Codigo, Dia = CONVERT(date, e.FechaRegistro),
                       Dias = DATEDIFF(HOUR, an.FechaRegistro, e.FechaRegistro) / 24.0
                FROM dbo.ProblemEstadoEvento AS e
                CROSS APPLY (SELECT TOP (1) x.FechaRegistro FROM dbo.ProblemEstadoEvento AS x
                             WHERE x.Codigo = e.Codigo AND x.EstadoNuevo = @estA AND x.FechaRegistro <= e.FechaRegistro
                             ORDER BY x.FechaRegistro DESC) AS an
                WHERE e.EstadoNuevo = @estS AND e.FechaRegistro >= @t0 AND e.FechaRegistro < @t1) AS s
          JOIN prod.vw_Fuente_Problema AS p ON p.Codigo = s.Codigo
          CROSS APPLY (SELECT G = 1 UNION ALL SELECT 2) AS dup
          LEFT JOIN prod.PersonaAlias AS a ON dup.G = 2 AND a.Tipo = 'OWNER_PRB' AND a.Valor = p.OwnerProblem
                                          AND s.Dia >= a.VigenteDesde AND (a.VigenteHasta IS NULL OR s.Dia < a.VigenteHasta)
          LEFT JOIN #vis AS v ON v.PersonaId = a.PersonaId AND s.Dia >= v.Desde AND s.Dia < v.Hasta
          WHERE dup.G = 1 OR v.Pase IS NOT NULL) AS y;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 4. Consulta en vivo ----------
   Resultados:
     [0] contexto (rol, periodo, fuente, avisos generales)
     [1] KPIs: lo de las personas que quien pide ve (pase V), las medianas
         por rol de todos (pase T, sin nombres, solo con el minimo de
         personas) y lo de grupo y global
     [2] detalle diario de las personas visibles
     [3] tecnicos sin alias en el padron (solo ADMIN)
     [4] estandares usados en el periodo (cuantos tickets con cada uno)
   @Fuente: incidentes del Excel (CRIT), del sitio (INC) o de los dos (AMBAS). */
CREATE PROCEDURE prod.usp_Kpi_Consultar
    @Actor     nvarchar(256),
    @Desde     date,
    @Hasta     date,
    @Fuente    varchar(5) = 'AMBAS',
    @PersonaId int = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @rol varchar(12), @pid int;
    SELECT @rol = Rol, @pid = PersonaId FROM prod.tvf_Acceso(@Actor);
    IF @rol IS NULL THROW 51800, N'Sin rol en el modulo Productividad.', 1;
    IF @Fuente IS NULL OR @Fuente NOT IN ('CRIT', 'INC', 'AMBAS') THROW 51861, N'Fuente de incidentes invalida.', 1;
    IF @Desde IS NULL OR @Hasta IS NULL OR @Hasta < @Desde OR DATEDIFF(DAY, @Desde, @Hasta) > 92
        THROW 51820, N'Rango de fechas invalido (maximo 93 dias).', 1;

    CREATE TABLE #vis (Pase char(1) NOT NULL, PersonaId int NOT NULL, Desde date NOT NULL, Hasta date NOT NULL);
    CREATE TABLE #fte (Filtro varchar(5) NOT NULL PRIMARY KEY);
    CREATE TABLE #r (Pase char(1) NOT NULL, Ambito varchar(10) NOT NULL, Clave nvarchar(255) NOT NULL, PersonaId int NULL, Kpi varchar(40) NOT NULL,
                     Numerador decimal(19, 4) NULL, Denominador decimal(19, 4) NULL, Valor decimal(19, 6) NULL, Valor2 decimal(19, 6) NULL,
                     Calidad varchar(10) NOT NULL, Nota nvarchar(400) NULL);
    CREATE TABLE #det (Pase char(1) NOT NULL, PersonaId int NOT NULL, Fecha date NOT NULL, Rol varchar(3) NOT NULL, Tickets int NOT NULL,
                       TicketsSinEstandar int NOT NULL, MinEstandar decimal(19, 4) NOT NULL, Contestadas int NOT NULL, MinLlamada decimal(19, 4) NOT NULL,
                       MinPost decimal(19, 4) NOT NULL, MinActividad decimal(19, 4) NOT NULL, MinDisp decimal(9, 2) NULL, FuenteDisp varchar(8) NULL);
    CREATE TABLE #sinalias (Tecnico nvarchar(255) NOT NULL, Grupo nvarchar(255) NULL, Tickets int NOT NULL);
    CREATE TABLE #est (CategoriaClave nvarchar(500) NULL, EstandarId int NOT NULL, Minutos decimal(7, 2) NOT NULL, Tickets int NOT NULL);

    DECLARE @fin date = DATEADD(DAY, 1, @Hasta);
    INSERT #vis (Pase, PersonaId, Desde, Hasta) SELECT 'T', PersonaId, @Desde, @fin FROM prod.Persona;
    INSERT #vis (Pase, PersonaId, Desde, Hasta)
    SELECT 'V', v.PersonaId, v.Desde, v.Hasta FROM prod.tvf_Visible(@Actor, @Desde, @Hasta) AS v
    WHERE @PersonaId IS NULL OR v.PersonaId = @PersonaId;
    INSERT #fte (Filtro) VALUES (@Fuente);

    EXEC prod.usp_Kpi_Calcular @Desde = @Desde, @Hasta = @Hasta;

    DECLARE @minAg int = ISNULL((SELECT TRY_CONVERT(int, Valor) FROM prod.tvf_Parametro('SUP.DISPERSION.MIN_AGENTES', @Hasta)), 3);

    SELECT Rol = @rol, PersonaId = @pid, Desde = @Desde, Hasta = @Hasta, Fuente = @Fuente,
           PostMedido = CONVERT(bit, CASE WHEN (SELECT Valor FROM prod.tvf_Parametro('LLAM.POST.MIN', @Hasta)) IS NULL THEN 0 ELSE 1 END),
           EstandarOmision = (SELECT TOP (1) Minutos FROM prod.EstandarMinutos WHERE CategoriaClave IS NULL AND VigenteDesde <= @Hasta
                              AND (VigenteHasta IS NULL OR VigenteHasta > @Hasta)),
           MinimoPersonas = @minAg,
           -- Hora de Mexico, para que la pagina diga hasta cuando hay datos.
           UltimoTicket = (SELECT MAX(FechaFirmaSolucion) FROM prod.vw_Fuente_TicketResuelto),
           UltimaLlamada = (SELECT MAX(FechaLlamada) FROM prod.vw_Fuente_Llamada);

    -- Lo personal: pase V. Medianas por rol: pase T, sin nombres, solo con el minimo de personas.
    SELECT r.Ambito, r.Clave, r.PersonaId, Nombre = p.Nombre, r.Kpi, r.Numerador, r.Denominador, r.Valor, r.Valor2, r.Calidad, r.Nota
    FROM #r AS r LEFT JOIN prod.Persona AS p ON p.PersonaId = r.PersonaId
    WHERE r.Pase = 'V' OR r.Pase = 'G'
    UNION ALL
    SELECT DISTINCT 'ROL', m.Clave, NULL, NULL, m.Kpi, NULL, m.N, m.Med, NULL, 'COMPLETO', N'Mediana de las personas del rol.'
    FROM (SELECT r.Clave, r.Kpi, N = COUNT(*) OVER (PARTITION BY r.Clave, r.Kpi),
                 Med = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY r.Valor) OVER (PARTITION BY r.Clave, r.Kpi)
          FROM #r AS r
          WHERE r.Pase = 'T' AND r.Ambito = 'PERSONA' AND r.Valor IS NOT NULL AND r.Calidad <> 'SIN_DATOS'
            AND r.Kpi NOT IN ('IM.CARGA', 'SUP.PERFIL', 'EU.TIEMPO_RES')) AS m
    WHERE m.N >= @minAg
    ORDER BY 1, 5, 2;

    SELECT d.PersonaId, p.Nombre, d.Fecha, d.Rol, d.Tickets, d.TicketsSinEstandar, d.MinEstandar, d.Contestadas, d.MinLlamada,
           d.MinPost, d.MinActividad, d.MinDisp, d.FuenteDisp
    FROM #det AS d JOIN prod.Persona AS p ON p.PersonaId = d.PersonaId
    WHERE d.Pase = 'V'
    ORDER BY p.Nombre, d.Fecha;

    SELECT Tecnico, Grupo, Tickets FROM #sinalias WHERE @rol = 'ADMIN' ORDER BY Tickets DESC, Tecnico;

    SELECT CategoriaClave, EstandarId, Minutos, Tickets FROM #est ORDER BY Tickets DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 5. Periodos cerrados ----------
   Cerrar congela los resultados (las tres fuentes de incidentes) con los
   estandares y parametros de ese momento. Volver a cerrar el mismo periodo
   crea otra corrida oficial y deja la anterior, ya no oficial, para comparar. */
CREATE PROCEDURE prod.usp_Periodo_Cerrar
    @Actor     nvarchar(256),
    @Desde     date,
    @Hasta     date,
    @Motivo    nvarchar(500),
    @CorridaId int = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor) WHERE Rol = 'ADMIN') THROW 51810, N'Solo el administrador de Productividad cierra periodos.', 1;
    IF LEN(LTRIM(RTRIM(ISNULL(@Motivo, N'')))) = 0 THROW 51811, N'Falta el motivo.', 1;
    IF @Hasta >= CONVERT(date, DATEADD(HOUR, -6, SYSUTCDATETIME())) THROW 51862, N'Solo se cierra un periodo que ya termino.', 1;
    DECLARE @a nvarchar(256) = UPPER(LTRIM(RTRIM(@Actor)));

    CREATE TABLE #vis (Pase char(1) NOT NULL, PersonaId int NOT NULL, Desde date NOT NULL, Hasta date NOT NULL);
    CREATE TABLE #fte (Filtro varchar(5) NOT NULL PRIMARY KEY);
    CREATE TABLE #r (Pase char(1) NOT NULL, Ambito varchar(10) NOT NULL, Clave nvarchar(255) NOT NULL, PersonaId int NULL, Kpi varchar(40) NOT NULL,
                     Numerador decimal(19, 4) NULL, Denominador decimal(19, 4) NULL, Valor decimal(19, 6) NULL, Valor2 decimal(19, 6) NULL,
                     Calidad varchar(10) NOT NULL, Nota nvarchar(400) NULL);
    CREATE TABLE #det (Pase char(1) NOT NULL, PersonaId int NOT NULL, Fecha date NOT NULL, Rol varchar(3) NOT NULL, Tickets int NOT NULL,
                       TicketsSinEstandar int NOT NULL, MinEstandar decimal(19, 4) NOT NULL, Contestadas int NOT NULL, MinLlamada decimal(19, 4) NOT NULL,
                       MinPost decimal(19, 4) NOT NULL, MinActividad decimal(19, 4) NOT NULL, MinDisp decimal(9, 2) NULL, FuenteDisp varchar(8) NULL);
    CREATE TABLE #sinalias (Tecnico nvarchar(255) NOT NULL, Grupo nvarchar(255) NULL, Tickets int NOT NULL);
    CREATE TABLE #est (CategoriaClave nvarchar(500) NULL, EstandarId int NOT NULL, Minutos decimal(7, 2) NOT NULL, Tickets int NOT NULL);
    INSERT #vis (Pase, PersonaId, Desde, Hasta) SELECT 'T', PersonaId, @Desde, DATEADD(DAY, 1, @Hasta) FROM prod.Persona;
    INSERT #fte (Filtro) VALUES ('CRIT'), ('INC'), ('AMBAS');

    EXEC prod.usp_Kpi_Calcular @Desde = @Desde, @Hasta = @Hasta;

    DECLARE @minAg int = ISNULL((SELECT TRY_CONVERT(int, Valor) FROM prod.tvf_Parametro('SUP.DISPERSION.MIN_AGENTES', @Hasta)), 3);
    BEGIN TRAN;
    DECLARE @previa int = (SELECT CorridaId FROM prod.CalculoCorrida WITH (UPDLOCK, HOLDLOCK) WHERE Desde = @Desde AND Hasta = @Hasta AND Oficial = 1);
    UPDATE prod.CalculoCorrida SET Oficial = 0 WHERE CorridaId = @previa;
    INSERT prod.CalculoCorrida (Desde, Hasta, Oficial, Reemplaza, Motivo, CreadoPor) VALUES (@Desde, @Hasta, 1, @previa, LTRIM(RTRIM(@Motivo)), @a);
    SET @CorridaId = SCOPE_IDENTITY();
    INSERT prod.ResultadoKpi (CorridaId, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT @CorridaId, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota FROM #r;
    INSERT prod.ResultadoKpi (CorridaId, Ambito, Clave, PersonaId, Kpi, Numerador, Denominador, Valor, Valor2, Calidad, Nota)
    SELECT DISTINCT @CorridaId, 'ROL', m.Clave, NULL, m.Kpi, NULL, m.N, m.Med, NULL, 'COMPLETO', N'Mediana de las personas del rol.'
    FROM (SELECT r.Clave, r.Kpi, N = COUNT(*) OVER (PARTITION BY r.Clave, r.Kpi),
                 Med = PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY r.Valor) OVER (PARTITION BY r.Clave, r.Kpi)
          FROM #r AS r
          WHERE r.Ambito = 'PERSONA' AND r.Valor IS NOT NULL AND r.Calidad <> 'SIN_DATOS'
            AND r.Kpi NOT IN ('IM.CARGA', 'SUP.PERFIL', 'EU.TIEMPO_RES')) AS m
    WHERE m.N >= @minAg;
    INSERT prod.ResultadoEstandar (CorridaId, CategoriaClave, EstandarId, Minutos, Tickets)
    SELECT @CorridaId, CategoriaClave, EstandarId, Minutos, Tickets FROM #est;
    INSERT prod.Evento (Entidad, Clave, Accion, Detalle, Motivo, Actor)
    VALUES ('PERIODO', CONVERT(nvarchar(10), @Desde, 23) + N'..' + CONVERT(nvarchar(10), @Hasta, 23), 'CERRAR',
            CONCAT(N'corrida ', @CorridaId, ISNULL(N' reemplaza ' + CONVERT(nvarchar(20), @previa), N'')), @Motivo, @a);
    COMMIT;
    SELECT CorridaId = @CorridaId, Reemplaza = @previa, Filas = (SELECT COUNT(*) FROM prod.ResultadoKpi WHERE CorridaId = @CorridaId);
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE prod.usp_Periodo_Listar
    @Actor nvarchar(256)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor)) THROW 51800, N'Sin rol en el modulo Productividad.', 1;
    SELECT c.CorridaId, c.Desde, c.Hasta, c.Oficial, c.Reemplaza, c.Motivo, c.CreadoPor, c.CreadoUtc
    FROM prod.CalculoCorrida AS c ORDER BY c.Desde DESC, c.CorridaId DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Un periodo cerrado, con la misma regla de quien ve a quien. El resultado
   de una persona es de TODO el periodo: un supervisor lo ve solo si la
   persona estuvo en su equipo el periodo completo (si no, se ve en vivo,
   recortado a sus fechas). */
CREATE PROCEDURE prod.usp_Periodo_Consultar
    @Actor     nvarchar(256),
    @CorridaId int,
    @Fuente    varchar(5) = 'AMBAS'
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @rol varchar(12), @pid int, @d date, @h date;
    SELECT @rol = Rol, @pid = PersonaId FROM prod.tvf_Acceso(@Actor);
    IF @rol IS NULL THROW 51800, N'Sin rol en el modulo Productividad.', 1;
    IF @Fuente IS NULL OR @Fuente NOT IN ('CRIT', 'INC', 'AMBAS') THROW 51861, N'Fuente de incidentes invalida.', 1;
    SELECT @d = Desde, @h = Hasta FROM prod.CalculoCorrida WHERE CorridaId = @CorridaId;
    IF @d IS NULL THROW 51863, N'No existe ese periodo cerrado.', 1;
    SELECT c.CorridaId, c.Desde, c.Hasta, c.Oficial, c.Reemplaza, c.Motivo, c.CreadoPor, c.CreadoUtc, Rol = @rol, PersonaId = @pid, Fuente = @Fuente
    FROM prod.CalculoCorrida AS c WHERE c.CorridaId = @CorridaId;
    SELECT r.Ambito, r.Clave, r.PersonaId, p.Nombre, r.Kpi, r.Numerador, r.Denominador, r.Valor, r.Valor2, r.Calidad, r.Nota
    FROM prod.ResultadoKpi AS r
    LEFT JOIN prod.Persona AS p ON p.PersonaId = r.PersonaId
    WHERE r.CorridaId = @CorridaId
      AND (r.Kpi NOT LIKE 'IM.%' OR r.Clave = @Fuente OR r.Ambito = 'ROL')
      AND (   r.PersonaId IS NULL
           OR @rol IN ('ADMIN', 'GERENCIA')
           OR r.PersonaId = @pid
           OR (@rol = 'SUPERVISOR' AND r.Ambito = 'PERSONA'
               AND EXISTS (SELECT 1 FROM prod.PersonaEquipo AS e
                           WHERE e.PersonaId = r.PersonaId AND e.SupervisorId = @pid
                             AND e.VigenteDesde <= @d AND (e.VigenteHasta IS NULL OR e.VigenteHasta > @h))))
    ORDER BY r.Ambito, r.Kpi, r.Clave;
    SELECT s.CategoriaClave, s.EstandarId, s.Minutos, s.Tickets FROM prod.ResultadoEstandar AS s WHERE s.CorridaId = @CorridaId ORDER BY s.Tickets DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 6. Actividades y auditoria ----------
   El comentario solo lo ven su autor, el supervisor del autor en esa fecha
   y el ADMIN (prod.tvf_Visible.VeComentario); GERENCIA no. */
CREATE PROCEDURE prod.usp_Actividad_Listar
    @Actor     nvarchar(256),
    @Desde     date,
    @Hasta     date,
    @PersonaId int = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM prod.tvf_Acceso(@Actor)) THROW 51800, N'Sin rol en el modulo Productividad.', 1;
    IF @Desde IS NULL OR @Hasta IS NULL OR @Hasta < @Desde OR DATEDIFF(DAY, @Desde, @Hasta) > 92
        THROW 51820, N'Rango de fechas invalido (maximo 93 dias).', 1;
    SELECT a.ActividadId, a.PersonaId, p.Nombre, a.Rol, a.Fecha, a.Inicio, a.Fin, a.DuracionMin, a.Codigo, c.Nombre AS Actividad, c.Familia,
           a.Cantidad, a.EvidenciaFolio, a.EvidenciaDetalle, a.IncidenteFuente, a.IncidenteId, a.AgentePersonaId, ag.Nombre AS Agente,
           a.Resultado, Comentario = CASE WHEN vis.VeComentario = 1 THEN a.Comentario END,
           a.Tardia, a.Anulada, a.AnuladaPor, a.AnuladaUtc, a.MotivoAnulacion, a.CreadoPor, a.CreadoUtc,
           v.Evidencia, v.Cuenta, v.NoCuenta, v.Auditoria
    FROM prod.Actividad AS a
    JOIN prod.Persona AS p ON p.PersonaId = a.PersonaId
    JOIN prod.CatActividad AS c ON c.Codigo = a.Codigo
    CROSS APPLY (SELECT VeComentario = MAX(CONVERT(int, x.VeComentario)) FROM prod.tvf_Visible(@Actor, @Desde, @Hasta) AS x
                 WHERE x.PersonaId = a.PersonaId AND a.Fecha >= x.Desde AND a.Fecha < x.Hasta) AS vis
    JOIN prod.tvf_ActividadValida(@Desde, @Hasta) AS v ON v.ActividadId = a.ActividadId
    LEFT JOIN prod.Persona AS ag ON ag.PersonaId = a.AgentePersonaId
    WHERE a.Fecha >= @Desde AND a.Fecha <= @Hasta AND vis.VeComentario IS NOT NULL
      AND (@PersonaId IS NULL OR a.PersonaId = @PersonaId)
    ORDER BY a.Fecha DESC, a.Inicio DESC, a.ActividadId DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- La muestra de un mes: ADMIN toda; SUPERVISOR la de su equipo; nadie la suya.
CREATE PROCEDURE prod.usp_Auditoria_Listar
    @Actor nvarchar(256),
    @Mes   date
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @rol varchar(12), @pid int;
    SELECT @rol = Rol, @pid = PersonaId FROM prod.tvf_Acceso(@Actor);
    IF @rol NOT IN ('ADMIN', 'SUPERVISOR') OR @rol IS NULL THROW 51851, N'Solo el administrador o los supervisores auditan.', 1;
    DECLARE @m date = DATEFROMPARTS(YEAR(@Mes), MONTH(@Mes), 1);
    SELECT q.AuditoriaId, q.Mes, a.ActividadId, a.PersonaId, p.Nombre, a.Fecha, a.Inicio, a.Fin, a.Codigo, c.Nombre AS Actividad, a.Cantidad,
           a.EvidenciaFolio, a.EvidenciaDetalle, a.IncidenteFuente, a.IncidenteId, a.Resultado AS ResultadoActividad, a.Comentario,
           q.Resultado, q.Nota, q.RevisadaPor, q.RevisadaUtc, a.Anulada
    FROM prod.ActividadAuditoria AS q
    JOIN prod.Actividad AS a ON a.ActividadId = q.ActividadId
    JOIN prod.Persona AS p ON p.PersonaId = a.PersonaId
    JOIN prod.CatActividad AS c ON c.Codigo = a.Codigo
    WHERE q.Mes = @m AND a.PersonaId <> ISNULL(@pid, -1)
      AND (@rol = 'ADMIN'
           OR EXISTS (SELECT 1 FROM prod.PersonaEquipo AS e WHERE e.PersonaId = a.PersonaId AND e.SupervisorId = @pid
                        AND e.VigenteDesde <= a.Fecha AND (e.VigenteHasta IS NULL OR e.VigenteHasta > a.Fecha)))
    ORDER BY p.Nombre, a.Fecha;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 7. Permisos ----------
   GRANT EXECUTE ON SCHEMA::prod (sql/67) ya cubre lo nuevo; el calculo
   interno se niega aparte. */
IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
    DENY EXECUTE ON prod.usp_Kpi_Calcular TO [PROACTIVANETAD];
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
DECLARE @ok int =
      CASE WHEN (SELECT COUNT(*) FROM sys.views WHERE schema_id = SCHEMA_ID(N'prod')) = 8 THEN 1 ELSE 0 END
    + CASE WHEN OBJECT_ID(N'prod.usp_Kpi_Calcular', N'P') IS NOT NULL AND OBJECT_ID(N'prod.usp_Kpi_Consultar', N'P') IS NOT NULL
             AND OBJECT_ID(N'prod.usp_Periodo_Cerrar', N'P') IS NOT NULL AND OBJECT_ID(N'prod.usp_Auditoria_Listar', N'P') IS NOT NULL THEN 1 ELSE 0 END
    + CASE WHEN DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NULL
             OR EXISTS (SELECT 1 FROM sys.database_permissions WHERE class = 1 AND major_id = OBJECT_ID(N'prod.usp_Kpi_Calcular')
                          AND grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') AND permission_name = 'EXECUTE' AND state = 'D')
           THEN 1 ELSE 0 END;
IF @ok = 3
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'68', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 68: no quedo como se esperaba (%d de 3); ROLLBACK de todo.', 16, 1, @ok);
END;
GO
SET NOEXEC OFF;
GO
