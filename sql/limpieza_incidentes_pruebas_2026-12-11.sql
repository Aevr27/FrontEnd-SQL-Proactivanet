/* ==========================================================================
   Limpieza de incidentes de prueba capturados en el tablero (inc.*).
   PROPUESTA. NO EJECUTADA. Correr solo con aprobacion explicita.

   Por defecto es SIMULACRO: hace todo dentro de una transaccion, muestra lo
   que borraria y hace ROLLBACK. Para borrar de verdad:
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'limpieza-2026-12-11';
   y cambiar @Ejecutar a 1.

   Solo borra los incidentes de @Objetivo, y solo si siguen siendo
   exactamente los del inventario (folio, titulo, quien lo creo y cuantas
   filas hijas tienen). Si alguien los edito o les agrego algo desde el
   inventario, se detiene sin tocar nada: hay que volver a inventariar.
   Inventario de QA del 2026-12-11 (diag_incidentes_pruebas_y_etl.sql):
       1  INC-000001  "Prueba"  SORIANA\T_GUSTAVONA  1 evento, 1 bitacora
   Antes de correrlo, confirmar si hay mas incidentes de prueba (alguien
   estaba capturando otro) y agregarlos a @Objetivo con sus conteos.

   - No toca crit (historico del Excel) ni dbo.
   - No reinicia la identidad de inc.Incidente: el siguiente folio sigue
     despues del mas alto que ya existio. Reusar folios confundiria a quien
     ya vio INC-000001 en un correo, un aviso o un Excel exportado.
   - Respaldo: copia cada fila borrada a inc.Respaldo_Limpieza20261211_*,
     con DENY para la cuenta del sitio. Se pueden borrar cuando ya no se
     necesiten (DROP TABLE).
   Orden obligatorio por las llaves (todas NO ACTION): Notificacion,
   IncidenteEvento, IncidenteBitacora, IncidenteParticipante,
   IncidenteAfectado, Incidente.
   ========================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @Ejecutar bit = 0;   -- 0 = simulacro (ROLLBACK); 1 = borrar (requiere la aprobacion de arriba)

DECLARE @Objetivo TABLE (
    IdIncidente int PRIMARY KEY, Folio varchar(20) NOT NULL, Titulo nvarchar(200) NOT NULL, CreadoPor nvarchar(128) NOT NULL,
    Afectados int NOT NULL, Participantes int NOT NULL, Eventos int NOT NULL, Bitacora int NOT NULL, Notificaciones int NOT NULL);
INSERT @Objetivo VALUES
    (1, 'INC-000001', N'Prueba', N'SORIANA\T_GUSTAVONA', 0, 0, 1, 1, 0);

IF @Ejecutar = 1 AND ISNULL(CONVERT(nvarchar(60), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'limpieza-2026-12-11'
BEGIN
    RAISERROR (N'Limpieza SIN APROBAR: declara aprobar_migracion = limpieza-2026-12-11 en esta sesion.', 16, 1);
    RETURN;
END;
-- Los indices filtrados de inc exigen QUOTED_IDENTIFIER ON (SSMS lo trae; sqlcmd necesita -I).
IF SESSIONPROPERTY('QUOTED_IDENTIFIER') = 0
BEGIN
    RAISERROR (N'Limpieza: correr con QUOTED_IDENTIFIER ON (en sqlcmd, -I). No se toca nada.', 16, 1);
    RETURN;
END;
IF OBJECT_ID(N'inc.Respaldo_Limpieza20261211_Incidente') IS NOT NULL
BEGIN
    RAISERROR (N'Limpieza: ya existe el respaldo de una corrida anterior. No se toca nada.', 16, 1);
    RETURN;
END;

-- Inventario actual contra el esperado.
DECLARE @Actual TABLE (IdIncidente int PRIMARY KEY, Folio varchar(20), Titulo nvarchar(200), CreadoPor nvarchar(128),
    Afectados int, Participantes int, Eventos int, Bitacora int, Notificaciones int);
INSERT @Actual
SELECT i.IdIncidente, i.Folio, i.Titulo, i.CreadoPor,
       (SELECT COUNT(*) FROM inc.IncidenteAfectado x WHERE x.IdIncidente = i.IdIncidente),
       (SELECT COUNT(*) FROM inc.IncidenteParticipante x WHERE x.IdIncidente = i.IdIncidente),
       (SELECT COUNT(*) FROM inc.IncidenteEvento x WHERE x.IdIncidente = i.IdIncidente),
       (SELECT COUNT(*) FROM inc.IncidenteBitacora x WHERE x.IdIncidente = i.IdIncidente),
       (SELECT COUNT(*) FROM inc.Notificacion x WHERE x.IdIncidente = i.IdIncidente)
FROM inc.Incidente i
WHERE i.IdIncidente IN (SELECT IdIncidente FROM @Objetivo);

SELECT N'Inventario' AS Paso, o.IdIncidente, o.Folio, a.Folio AS FolioActual, a.Titulo, a.CreadoPor,
       a.Afectados, a.Participantes, a.Eventos, a.Bitacora, a.Notificaciones,
       CASE WHEN a.IdIncidente IS NULL THEN N'NO EXISTE'
            WHEN a.Folio = o.Folio AND a.Titulo = o.Titulo AND a.CreadoPor = o.CreadoPor AND a.Afectados = o.Afectados
             AND a.Participantes = o.Participantes AND a.Eventos = o.Eventos AND a.Bitacora = o.Bitacora
             AND a.Notificaciones = o.Notificaciones THEN N'igual al inventario'
            ELSE N'CAMBIO desde el inventario' END AS Estado
FROM @Objetivo o LEFT JOIN @Actual a ON a.IdIncidente = o.IdIncidente;

IF EXISTS (SELECT 1 FROM @Objetivo o LEFT JOIN @Actual a ON a.IdIncidente = o.IdIncidente
           WHERE a.IdIncidente IS NULL OR a.Folio <> o.Folio OR a.Titulo <> o.Titulo OR a.CreadoPor <> o.CreadoPor
              OR a.Afectados <> o.Afectados OR a.Participantes <> o.Participantes OR a.Eventos <> o.Eventos
              OR a.Bitacora <> o.Bitacora OR a.Notificaciones <> o.Notificaciones)
BEGIN
    RAISERROR (N'Limpieza: los incidentes ya no son los del inventario. No se toca nada; volver a inventariar.', 16, 1);
    RETURN;
END;

DECLARE @IdentidadAntes numeric(38) = IDENT_CURRENT(N'inc.Incidente');

BEGIN TRANSACTION;

SELECT * INTO inc.Respaldo_Limpieza20261211_Notificacion FROM inc.Notificacion WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);
SELECT * INTO inc.Respaldo_Limpieza20261211_IncidenteEvento FROM inc.IncidenteEvento WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);
SELECT * INTO inc.Respaldo_Limpieza20261211_IncidenteBitacora FROM inc.IncidenteBitacora WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);
SELECT * INTO inc.Respaldo_Limpieza20261211_IncidenteParticipante FROM inc.IncidenteParticipante WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);
SELECT * INTO inc.Respaldo_Limpieza20261211_IncidenteAfectado FROM inc.IncidenteAfectado WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);
SELECT * INTO inc.Respaldo_Limpieza20261211_Incidente FROM inc.Incidente WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);

DENY SELECT, INSERT, UPDATE, DELETE ON inc.Respaldo_Limpieza20261211_Notificacion TO [PROACTIVANETAD];
DENY SELECT, INSERT, UPDATE, DELETE ON inc.Respaldo_Limpieza20261211_IncidenteEvento TO [PROACTIVANETAD];
DENY SELECT, INSERT, UPDATE, DELETE ON inc.Respaldo_Limpieza20261211_IncidenteBitacora TO [PROACTIVANETAD];
DENY SELECT, INSERT, UPDATE, DELETE ON inc.Respaldo_Limpieza20261211_IncidenteParticipante TO [PROACTIVANETAD];
DENY SELECT, INSERT, UPDATE, DELETE ON inc.Respaldo_Limpieza20261211_IncidenteAfectado TO [PROACTIVANETAD];
DENY SELECT, INSERT, UPDATE, DELETE ON inc.Respaldo_Limpieza20261211_Incidente TO [PROACTIVANETAD];

DECLARE @Borrados TABLE (Tabla sysname, Filas int);
DELETE inc.Notificacion WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);          INSERT @Borrados VALUES (N'Notificacion', @@ROWCOUNT);
DELETE inc.IncidenteEvento WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);       INSERT @Borrados VALUES (N'IncidenteEvento', @@ROWCOUNT);
DELETE inc.IncidenteBitacora WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);     INSERT @Borrados VALUES (N'IncidenteBitacora', @@ROWCOUNT);
DELETE inc.IncidenteParticipante WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo); INSERT @Borrados VALUES (N'IncidenteParticipante', @@ROWCOUNT);
DELETE inc.IncidenteAfectado WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);     INSERT @Borrados VALUES (N'IncidenteAfectado', @@ROWCOUNT);
DELETE inc.Incidente WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);             INSERT @Borrados VALUES (N'Incidente', @@ROWCOUNT);

-- Poscondicion: borro exactamente lo inventariado, el respaldo lo tiene todo y
-- la identidad no se movio.
DECLARE @esperado int = (SELECT SUM(Afectados + Participantes + Eventos + Bitacora + Notificaciones + 1) FROM @Objetivo);
DECLARE @borrado int = (SELECT SUM(Filas) FROM @Borrados);
DECLARE @respaldo int =
      (SELECT COUNT(*) FROM inc.Respaldo_Limpieza20261211_Notificacion) + (SELECT COUNT(*) FROM inc.Respaldo_Limpieza20261211_IncidenteEvento)
    + (SELECT COUNT(*) FROM inc.Respaldo_Limpieza20261211_IncidenteBitacora) + (SELECT COUNT(*) FROM inc.Respaldo_Limpieza20261211_IncidenteParticipante)
    + (SELECT COUNT(*) FROM inc.Respaldo_Limpieza20261211_IncidenteAfectado) + (SELECT COUNT(*) FROM inc.Respaldo_Limpieza20261211_Incidente);

SELECT N'Borrado' AS Paso, Tabla, Filas FROM @Borrados;
SELECT N'Resumen' AS Paso, @esperado AS Esperado, @borrado AS Borrado, @respaldo AS Respaldado,
       @IdentidadAntes AS IdentidadAntes, IDENT_CURRENT(N'inc.Incidente') AS IdentidadDespues,
       CASE WHEN @Ejecutar = 1 THEN N'SE CONFIRMA' ELSE N'SIMULACRO: ROLLBACK' END AS Resultado;

IF @borrado <> @esperado OR @respaldo <> @esperado OR IDENT_CURRENT(N'inc.Incidente') <> @IdentidadAntes
BEGIN
    ROLLBACK;
    RAISERROR (N'Limpieza: la poscondicion no se cumple (esperado %d, borrado %d, respaldo %d). Deshecho.', 16, 1, @esperado, @borrado, @respaldo);
    RETURN;
END;

IF @Ejecutar = 1
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
END
ELSE ROLLBACK;
