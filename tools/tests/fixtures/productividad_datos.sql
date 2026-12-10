-- Datos de prueba de Productividad (solo LocalDB). Periodo = el mes pasado,
-- para que las reglas de fechas (no futuro, maximo 62 dias atras) se cumplan
-- cualquier dia que se corra. Los resultados esperados estan en
-- tools/tests/ProductividadSqlLocalDbSmoke.cs; cada dato existe para un caso.
SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @hoy date = CONVERT(date, DATEADD(HOUR, -6, SYSUTCDATETIME()));
DECLARE @m date = DATEADD(MONTH, -1, DATEFROMPARTS(YEAR(@hoy), MONTH(@hoy), 1));
DECLARE @antes date = DATEADD(MONTH, -2, @m);
DECLARE @d1 datetime2(0) = @m, @d2 datetime2(0) = DATEADD(DAY, 1, @m), @d4 datetime2(0) = DATEADD(DAY, 3, @m);
DECLARE @dia1 date = @m, @dia2 date = DATEADD(DAY, 1, @m);

-- Accesos (modelo central).
INSERT adm.UsuarioRolGlobal (Usuario, Rol, Activo, Motivo, AltaPor) VALUES (N'SORIANA\T_ADM', 'ADM', 1, N'prueba', N'prueba');
INSERT adm.UsuarioModuloRol (Usuario, IdRolModulo, Activo, Motivo, AltaPor)
SELECT v.U, r.IdRolModulo, 1, N'prueba', N'prueba'
FROM (VALUES (N'SORIANA\T_SUP', 'SUPERVISOR'), (N'SORIANA\T_SUP2', 'SUPERVISOR'), (N'SORIANA\T_AG1', 'AGENTE'),
             (N'SORIANA\T_AG2', 'AGENTE'), (N'SORIANA\T_AG3', 'AGENTE'), (N'SORIANA\T_IM', 'IM'),
             (N'SORIANA\T_PRB', 'PROBLEMAS'), (N'SORIANA\T_GER', 'GERENCIA')) AS v (U, R)
JOIN adm.RolModulo AS r ON r.Codigo = v.R
JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo AND m.Codigo = 'PRODUCTIVIDAD';

-- Padron, por los procedimientos (como lo haria el ADMIN).
DECLARE @A nvarchar(256) = N'SORIANA\T_ADM', @sup int, @sup2 int, @a1 int, @a2 int, @a3 int, @im int, @prb int, @ger int;
EXEC prod.usp_Persona_Guardar @Actor = @A, @Cuenta = N'soriana\t_sup', @Nombre = N'Supervisor Uno', @Motivo = N'alta', @PersonaIdNuevo = @sup OUTPUT;
EXEC prod.usp_Persona_Guardar @Actor = @A, @Cuenta = N'SORIANA\T_SUP2', @Nombre = N'Supervisor Dos', @Motivo = N'alta', @PersonaIdNuevo = @sup2 OUTPUT;
EXEC prod.usp_Persona_Guardar @Actor = @A, @Cuenta = N'SORIANA\T_AG1', @Nombre = N'Agente Uno', @Motivo = N'alta', @PersonaIdNuevo = @a1 OUTPUT;
EXEC prod.usp_Persona_Guardar @Actor = @A, @Cuenta = N'SORIANA\T_AG2', @Nombre = N'Agente Dos', @Motivo = N'alta', @PersonaIdNuevo = @a2 OUTPUT;
EXEC prod.usp_Persona_Guardar @Actor = @A, @Cuenta = N'SORIANA\T_AG3', @Nombre = N'Agente Tres', @Motivo = N'alta', @PersonaIdNuevo = @a3 OUTPUT;
EXEC prod.usp_Persona_Guardar @Actor = @A, @Cuenta = N'SORIANA\T_IM', @Nombre = N'Ivan IM', @Motivo = N'alta', @PersonaIdNuevo = @im OUTPUT;
EXEC prod.usp_Persona_Guardar @Actor = @A, @Cuenta = N'SORIANA\T_PRB', @Nombre = N'Owner Problemas', @Motivo = N'alta', @PersonaIdNuevo = @prb OUTPUT;
EXEC prod.usp_PersonaRol_Definir @A, @sup, 'SUP', 1, @antes, N'alta';
EXEC prod.usp_PersonaRol_Definir @A, @sup2, 'SUP', 1, @antes, N'alta';
EXEC prod.usp_PersonaRol_Definir @A, @a1, 'SD', 1, @antes, N'alta';
EXEC prod.usp_PersonaRol_Definir @A, @a2, 'SD', 1, @antes, N'alta';
EXEC prod.usp_PersonaRol_Definir @A, @a3, 'EU', 1, @antes, N'alta';
EXEC prod.usp_PersonaRol_Definir @A, @im, 'IM', 1, @antes, N'alta';
EXEC prod.usp_PersonaRol_Definir @A, @prb, 'PRB', 1, @antes, N'alta';
EXEC prod.usp_Alias_Agregar @A, @a1, 'TECNICO', N'Uno, Agente', @antes, NULL, N'alta';
EXEC prod.usp_Alias_Agregar @A, @a1, 'EXTENSION', N'101', @antes, NULL, N'alta';
EXEC prod.usp_Alias_Agregar @A, @a2, 'TECNICO', N'Dos, Agente', @antes, NULL, N'alta';
EXEC prod.usp_Alias_Agregar @A, @a3, 'TECNICO', N'Tres, Agente', @antes, NULL, N'alta';
EXEC prod.usp_Alias_Agregar @A, @im, 'NOMBRE_IM', N'Ivan', @antes, NULL, N'alta';
EXEC prod.usp_Alias_Agregar @A, @prb, 'OWNER_PRB', N'Owner, Prb', @antes, NULL, N'alta';
EXEC prod.usp_Equipo_Definir @A, @a1, @sup, @antes, N'alta';
EXEC prod.usp_Equipo_Definir @A, @a2, @sup, @antes, N'alta';
EXEC prod.usp_Equipo_Definir @A, @a3, @sup, @antes, N'alta';
EXEC prod.usp_Estandar_Definir @A, N'Cat B', 20, 'COMPLEJO', @antes, N'estudio de tiempos';

-- Disponibilidad: AG1 con turno los dos dias y permiso de 2 h el segundo; AG2 sin turno (respaldo); SUP turno el dia 1.
EXEC prod.usp_Turno_Guardar @A, @a1, @dia1, @dia2, '1111111', '08:00', '16:00', N'turno';
EXEC prod.usp_Turno_Guardar @A, @sup, @dia1, @dia1, '1111111', '09:00', '17:00', N'turno';
DECLARE @ai datetime2(0) = DATEADD(HOUR, 12, @d2), @af datetime2(0) = DATEADD(HOUR, 14, @d2);
EXEC prod.usp_Ausencia_Agregar @Actor = N'SORIANA\T_SUP', @PersonaId = @a1, @Tipo = 'PERMISO', @Inicio = @ai, @Fin = @af;

-- Tickets (dbo.Tickets y la vista de productividad, que aqui es tabla).
DECLARE @tk TABLE (C nvarchar(100), Tec nvarchar(255), Grupo nvarchar(255), Cat nvarchar(500), Reg datetime2(0), Firma datetime2(0),
                   Est datetime2(0), Intentos int, Estado nvarchar(100), Notif nvarchar(500));
INSERT @tk VALUES
 (N'T1',  N'Uno, Agente',    N'Service Desk', N'Cat A',   DATEADD(HOUR, 7, @d1),  DATEADD(HOUR, 9, @d1),  DATEADD(HOUR, 12, @d1), 1, N'Resuelto', N'Tienda 9, Ana'),
 (N'T2',  N'Uno, Agente',    N'Service Desk', N'Cat A',   DATEADD(MINUTE, 450, @d1), DATEADD(HOUR, 10, @d1), DATEADD(MINUTE, 570, @d1), 1, N'Resuelto', NULL),
 (N'T3',  N'Uno, Agente',    N'Service Desk', N'Cat A',   DATEADD(HOUR, 8, @d1),  DATEADD(HOUR, 11, @d1), NULL, 2, N'Resuelto', NULL),
 (N'T4',  N'Uno, Agente',    N'Service Desk', N' Cat B ', DATEADD(HOUR, 8, @d2),  DATEADD(HOUR, 9, @d2),  DATEADD(HOUR, 10, @d2), 1, N'Resuelto', NULL),
 (N'T5',  N'Dos, Agente',    N'Service Desk', N'Cat A',   DATEADD(HOUR, 8, @d1),  DATEADD(HOUR, 9, @d1),  DATEADD(HOUR, 20, @d1), 1, N'Resuelto', NULL),
 (N'T6',  N'Dos, Agente',    N'Service Desk', N'Cat A',   DATEADD(HOUR, 10, @d1), DATEADD(HOUR, 11, @d1), DATEADD(HOUR, 20, @d1), 1, N'Resuelto', NULL),
 (N'T7',  N'Desk, Smart',    N'Service Desk', N'Cat A',   DATEADD(HOUR, 8, @d1),  DATEADD(HOUR, 9, @d1),  NULL, 1, N'Resuelto', NULL),
 (N'T8',  N'Nadie, Tecnico', N'Service Desk', N'Cat A',   DATEADD(HOUR, 8, @d1),  DATEADD(HOUR, 9, @d1),  NULL, 1, N'Resuelto', NULL),
 (N'T9',  N'Tres, Agente',   N'End User',     N'Cat A',   DATEADD(HOUR, 6, @d1),  DATEADD(HOUR, 12, @d1), DATEADD(HOUR, 13, @d1), 1, N'Resuelto', N'Tienda 9, Luis'),
 (N'T10', N'Uno, Agente',    N'Service Desk', N'Cat A',   DATEADD(HOUR, 7, @d1),  DATEADD(MINUTE, 510, @d1), NULL, 1, N'Rechazada', NULL),
 (N'T0',  N'Otro, Tecnico',  N'End User',     N'Cat A',   DATEADD(DAY, -5, @d1),  DATEADD(DAY, -4, @d1),  NULL, 1, N'Resuelto', N'Tienda 9, Eva');
INSERT dbo.Tickets (CodigoTicket, FechaRegistro, FechaEstimadaResolucion, Grupo, Estado, Categoria, FechaFirmaSolucion, NotificadoPor,
                    IntentosSolucion, HashFila, FechaAltaDW, FechaUltimaCargaDW, VersionFila)
SELECT C, Reg, Est, Grupo, Estado, Cat, Firma, Notif, Intentos, 0x00, SYSUTCDATETIME(), SYSUTCDATETIME(), 1 FROM @tk;
INSERT dbo.vw_Dash_ProductividadBase (CodigoTicket, FechaRegistro, FechaEstimadaResolucion, FechaFirmaSolucion, Grupo, Tecnico, TecnicoAsignado,
                    TecnicoResolvio, Estado, Categoria, Tienda, IntentosSolucion, AgingBucket, FechaAltaDW, FechaUltimaCargaDW, VersionFila)
SELECT C, Reg, Est, Firma, Grupo, Tec, Tec, Tec, Estado, Cat,
       CASE WHEN Notif IS NULL THEN NULL ELSE LEFT(Notif, CHARINDEX(N',', Notif) - 1) END, Intentos, N'0-1', SYSUTCDATETIME(), SYSUTCDATETIME(), 1
FROM @tk;
INSERT dbo.TicketsHist (CodigoTicket, VersionFila, Grupo, VigenteDesde, VigenteHasta) VALUES
 (N'T5', 1, N'Service Desk', DATEADD(HOUR, 8, @d1), DATEADD(MINUTE, 500, @d1)),
 (N'T5', 2, N'N2 Aplicaciones', DATEADD(MINUTE, 500, @d1), DATEADD(MINUTE, 530, @d1)),
 (N'T5', 3, N'Service Desk', DATEADD(MINUTE, 530, @d1), '9999-12-31'),
 (N'T9', 1, N'Service Desk', DATEADD(HOUR, 6, @d1), DATEADD(HOUR, 7, @d1)),
 (N'T9', 2, N'End User', DATEADD(HOUR, 7, @d1), '9999-12-31');
INSERT dbo.CatCuentaNoPersona (Cuenta, Tipo, Habilitado, FechaAltaDW) VALUES (N'Desk, Smart', N'BOT', 1, SYSUTCDATETIME());
INSERT dbo.vw_CorreoQA_Base (CodigoTicket, Grupo, Tecnico, TecnicoAsignado, FechaFirmaSolucion, Validacion) VALUES
 (N'T1', N'Service Desk', N'Uno, Agente', N'Uno, Agente', DATEADD(HOUR, 9, @d1), N'OK'),
 (N'T2', N'Service Desk', N'Uno, Agente', N'Uno, Agente', DATEADD(HOUR, 10, @d1), N'Incorrecto');

-- Llamadas: dos contestadas por la extension 101 (5 min cada una), una abandonada tras 90 s, una colgada a los 30 s.
INSERT dbo.Llamadas (ClaveLlamada, FechaLlamada, NumeroAgente, DuracionSeg, EsperaSeg, Evento, FechaAltaDW) VALUES
 (0x01, DATEADD(MINUTE, 570, @d1), 101, 300, 5, N'Contestada', SYSUTCDATETIME()),
 (0x02, DATEADD(HOUR, 13, @d1), 101, 300, 5, N'Contestada', SYSUTCDATETIME()),
 (0x03, DATEADD(HOUR, 14, @d1), NULL, 0, 90, N'Abandonada', SYSUTCDATETIME()),
 (0x04, DATEADD(HOUR, 15, @d1), NULL, 0, 30, N'Abandonada', SYSUTCDATETIME());

-- Incidentes. Excel: S1 masivo completo; S2 que cruza la medianoche; uno anulado.
INSERT crit.Incidente (Fuente, Hoja, Fila, Tipo, HoraIncidente, HoraAvisoIM, HoraWR, FechaInicio, FechaFin, DuracionMin, Tienda, TicketPadre,
                       Severidad, Aplicacion, TicketProblema, IM, CreadoEn, CreadoPor, Anulado) VALUES
 ('EXCEL', N'P', 1, N'Masivo', '10:00', '10:05', '10:20', DATEADD(HOUR, 10, @d1), DATEADD(MINUTE, 650, @d1), 50, N'Tienda 9', N'T1',
  N'S1', N'POS', N'PRB-1', N'Ivan', SYSUTCDATETIME(), N'carga', 0),
 ('EXCEL', N'P', 2, N'Puntual', '23:40', '23:50', '00:10', DATEADD(MINUTE, 1420, @d2), DATEADD(MINUTE, 1720, @d2), 300, NULL, NULL,
  N'S2', N'POS', NULL, N'Ivan|Otro', SYSUTCDATETIME(), N'carga', 0),
 ('EXCEL', N'P', 3, N'Masivo', '10:00', '10:05', '10:20', DATEADD(HOUR, 10, @d1), DATEADD(HOUR, 11, @d1), 60, N'Tienda 1', N'T2',
  N'S1', N'POS', NULL, N'Ivan', SYSUTCDATETIME(), N'carga', 1);
DECLARE @crit1 int = (SELECT IncidenteId FROM crit.Incidente WHERE Fila = 1);

-- Sitio: SEV2 masivo sin ticket padre, con T_IM responsable; uno restringido y uno de supervisor (no cuentan).
DECLARE @cat smallint = (SELECT TOP (1) IdCategoria FROM inc.CatCategoria ORDER BY IdCategoria);
INSERT inc.Incidente (Titulo, Severidad, IdCategoria, Restringido, InicioImpactoUtc, FinImpactoUtc, AvisoImUtc, WarRoomUtc, Tipo, Ubicacion,
                      Aplicacion, CreadoPor, Token, TipoRegistro) VALUES
 (N'Caida SAP', 'SEV2', @cat, 0, DATEADD(HOUR, 16, @d1), DATEADD(MINUTE, 1060, @d1), DATEADD(MINUTE, 970, @d1), DATEADD(MINUTE, 1010, @d1), 'MASIVO', N'T7',
  N'SAP', N'SORIANA\T_IM', NEWID(), 'INCIDENTES'),
 (N'Seguridad', 'SEV1', @cat, 1, DATEADD(HOUR, 16, @d1), DATEADD(HOUR, 17, @d1), NULL, NULL, 'MASIVO', N'T7', N'SAP', N'SORIANA\T_IM', NEWID(), 'INCIDENTES'),
 (N'Supervisor', 'SEV2', @cat, 0, DATEADD(HOUR, 16, @d1), DATEADD(HOUR, 17, @d1), NULL, NULL, 'PUNTUAL', N'T7', N'SAP', N'SORIANA\T_SUP', NEWID(), 'SUPERVISOR');
INSERT inc.IncidenteParticipante (IdIncidente, Usuario, Rol, AsignadoPor)
SELECT IdIncidente, N'SORIANA\T_IM', 'RESPONSABLE', N'prueba' FROM inc.Incidente;
DECLARE @inc1 int = (SELECT IdIncidente FROM inc.Incidente WHERE Titulo = N'Caida SAP');
DECLARE @incR int = (SELECT IdIncidente FROM inc.Incidente WHERE Titulo = N'Seguridad');

-- Problemas.
INSERT dbo.Problem (Codigo, Estado, OwnerProblem, FechaCreacion, VigenteEnOrigen, FechaAltaDW, FechaUltimaCargaDW) VALUES
 (N'PRB-1', N'En Solución', N'Owner, Prb', DATEADD(DAY, 2, @d1), 1, SYSUTCDATETIME(), SYSUTCDATETIME());
INSERT dbo.ProblemEstadoEvento (Codigo, EstadoAnterior, EstadoNuevo, Operacion, Origen, LoginBD, FechaRegistro) VALUES
 (N'PRB-1', N'Nuevo', N'En Análisis', 'U', 'ETL', N'x', DATEADD(HOUR, 9, @d1)),
 (N'PRB-1', N'En Análisis', N'En Solución', 'U', 'ETL', N'x', DATEADD(HOUR, 9, @d4));
INSERT dbo.ProblemFechaEvento (Codigo, Campo, FechaAnterior, FechaNueva, Operacion, Origen, LoginBD, FechaRegistro) VALUES
 (N'PRB-1', 'FechaSolucion', @dia1, DATEADD(DAY, 10, @dia1), 'U', 'ETL', N'x', DATEADD(HOUR, 9, @d2)),
 (N'PRB-1', 'FechaSolucion', @dia1, DATEADD(DAY, 20, @dia1), 'B', 'ETL', N'x', DATEADD(HOUR, 9, @d2));
INSERT dbo.AvisoProblemsEnvio (Destinatario, OwnerProblem, Estado, Vencidas, SinFecha, Repetido, ReservadoEn, TerminadoEn) VALUES
 (N'a@x', N'Owner, Prb', 'ENVIADO', 4, 0, 0, @d2, @d2),
 (N'a@x', N'Owner, Prb', 'ENVIADO', 2, 0, 0, @d2, DATEADD(HOUR, 1, @d2));
INSERT dbo.ExpEfectividadCorrida (FechaCalculo, Hoy, Filas, IniciativasMedidas, CategoriasMedidas, Compromiso, Logro, IniciativasEnMedicion,
                                  IniciativasEfectivas, EvaluablesRebote, ConRebote, TicketsEvitados, SinBaseIniciativas, Segundos) VALUES
 (@d4, @dia1, 1, 4, 1, 100, 80, 4, 3, 4, 1, 50, 0, 1);
INSERT dbo.ExpEfectividad (Codigo, EsRama, Traducida, Orden, Motivo, Compromiso, Logro, Evitados, FechaCalculo) VALUES
 (N'PRB-1', 0, 0, 1, N'Medida', 10, 9.5, 12, @d4);

-- Actividades, por el procedimiento (como lo haria la pagina).
DECLARE @t uniqueidentifier, @id int, @x int, @n bit, @fol nvarchar(400);
SET @t = NEWID(); EXEC prod.usp_Actividad_Crear @Actor = N'SORIANA\T_SUP', @Token = @t, @Fecha = @dia1, @Inicio = '10:00', @Fin = '11:00', @Codigo = 'CAL-03',
     @AgentePersonaId = @a1, @EvidenciaDetalle = N'tema', @Comentario = N'ComentarioPrivado', @ActividadId = @id OUTPUT, @Traslape = @x OUTPUT, @Nuevo = @n OUTPUT;
SET @t = NEWID(); EXEC prod.usp_Actividad_Crear @Actor = N'SORIANA\T_SUP', @Token = @t, @Fecha = @dia1, @Inicio = '10:30', @Fin = '11:30', @Codigo = 'COO-01',
     @EvidenciaFolio = N'Minuta 1', @ActividadId = @id OUTPUT, @Traslape = @x OUTPUT, @Nuevo = @n OUTPUT;
SET @t = NEWID(); EXEC prod.usp_Actividad_Crear @Actor = N'SORIANA\T_SUP', @Token = @t, @Fecha = @dia1, @Inicio = '12:00', @Fin = '12:30', @Codigo = 'ESC-01',
     @EvidenciaFolio = N'NOEXISTE', @ActividadId = @id OUTPUT, @Traslape = @x OUTPUT, @Nuevo = @n OUTPUT;
SET @t = NEWID(); EXEC prod.usp_Actividad_Crear @Actor = N'SORIANA\T_SUP', @Token = @t, @Fecha = @dia1, @Inicio = '13:00', @Fin = '13:30', @Codigo = 'CAL-01',
     @Cantidad = 5, @EvidenciaFolio = N'T1, T2', @ActividadId = @id OUTPUT, @Traslape = @x OUTPUT, @Nuevo = @n OUTPUT;
SET @t = NEWID(); EXEC prod.usp_Actividad_Crear @Actor = N'SORIANA\T_SUP', @Token = @t, @Fecha = @dia1, @Inicio = '14:00', @Fin = '15:00', @Codigo = 'OPE-01',
     @EvidenciaFolio = N'T3', @ActividadId = @id OUTPUT, @Traslape = @x OUTPUT, @Nuevo = @n OUTPUT;
EXEC prod.usp_Actividad_Anular @Actor = N'SORIANA\T_SUP', @ActividadId = @id, @Motivo = N'duplicada';
SET @t = NEWID(); EXEC prod.usp_Actividad_Crear @Actor = N'SORIANA\T_IM', @Token = @t, @Fecha = @dia1, @Inicio = '10:00', @Fin = '11:00', @Codigo = 'INC-01',
     @IncidenteFuente = 'CRIT', @IncidenteId = @crit1, @ActividadId = @id OUTPUT, @Traslape = @x OUTPUT, @Nuevo = @n OUTPUT;
