/* ==========================================================================
   Limpieza de incidentes de prueba capturados en el tablero (inc.*).
   Correr en SSMS (QUOTED_IDENTIFIER ON), con aprobacion explicita.

   Dos pasos:
   1. Tal cual (simulacro): muestra los incidentes de @Objetivo con todo lo
      que cuelga de ellos, lo que borraria, y una Huella. Hace ROLLBACK.
   2. Revisada la salida: copiar la Huella en @Huella, poner @Ejecutar = 1
      y, en la misma ventana, antes del script:
          EXEC sys.sp_set_session_context N'aprobar_migracion', N'limpieza-incidentes';
      Si alguien edito o agrego algo a esos incidentes entre el paso 1 y el
      2, la huella ya no coincide y no se toca nada: repetir el paso 1.

   - Solo inc.* de los Id de @Objetivo; no toca crit (historico del Excel)
     ni dbo.
   - No reinicia la identidad de inc.Incidente: el siguiente folio sigue
     despues del mas alto que ya existio. Reusar un folio confundiria a quien
     ya lo vio en un correo, un aviso o un Excel exportado.
   - Respaldo: cada fila borrada queda en inc.Respaldo_Limpieza_<tabla>
     (DENY para la cuenta del sitio). Se borran con DROP TABLE cuando ya no
     se necesiten; mientras existan, otra limpieza se niega.
   Orden obligatorio por las llaves (todas NO ACTION): Notificacion,
   IncidenteEvento, IncidenteBitacora, IncidenteParticipante,
   IncidenteAfectado, Incidente.
   ========================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @Ejecutar bit = 0;            -- 0 = simulacro (ROLLBACK); 1 = borrar
DECLARE @Huella varchar(66) = NULL;   -- la del simulacro, para @Ejecutar = 1

-- Folio = 'INC-' + IdIncidente a 6 digitos; se pide el folio tambien para
-- que un Id mal escrito no borre otro incidente.
DECLARE @Objetivo TABLE (IdIncidente int PRIMARY KEY, Folio varchar(20) NOT NULL);
INSERT @Objetivo VALUES
    (1, 'INC-000001'),
    (2, 'INC-000002');

-- Los indices filtrados de inc exigen QUOTED_IDENTIFIER ON (SSMS lo trae; sqlcmd necesita -I).
IF SESSIONPROPERTY('QUOTED_IDENTIFIER') = 0
BEGIN
    RAISERROR (N'Limpieza: correr con QUOTED_IDENTIFIER ON (en sqlcmd, -I). No se toca nada.', 16, 1);
    RETURN;
END;
IF @Ejecutar = 1 AND ISNULL(CONVERT(nvarchar(60), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'limpieza-incidentes'
BEGIN
    RAISERROR (N'Limpieza SIN APROBAR: declara aprobar_migracion = limpieza-incidentes en esta sesion.', 16, 1);
    RETURN;
END;
IF OBJECT_ID(N'inc.Respaldo_Limpieza_Incidente') IS NOT NULL
BEGIN
    RAISERROR (N'Limpieza: ya existe el respaldo de una limpieza anterior (inc.Respaldo_Limpieza_*). No se toca nada.', 16, 1);
    RETURN;
END;
IF EXISTS (SELECT 1 FROM @Objetivo o LEFT JOIN inc.Incidente i ON i.IdIncidente = o.IdIncidente
           WHERE i.IdIncidente IS NULL OR i.Folio <> o.Folio)
BEGIN
    SELECT N'NO COINCIDE' AS Paso, o.IdIncidente, o.Folio, i.Folio AS FolioReal
    FROM @Objetivo o LEFT JOIN inc.Incidente i ON i.IdIncidente = o.IdIncidente;
    RAISERROR (N'Limpieza: algun Id no existe o su folio no coincide. No se toca nada.', 16, 1);
    RETURN;
END;

-- Inventario y huella: cambia si cambia el incidente (rowversion) o algo que
-- cuelga de el (conteos y ultimo Id de cada tabla hija).
DECLARE @Inv TABLE (IdIncidente int PRIMARY KEY, Folio varchar(20), Titulo nvarchar(200), Estado varchar(20), CreadoPor nvarchar(128),
    CreadoUtc datetime2(0), Version varchar(20), Afectados int, Participantes int, Eventos int, Bitacora int, Notificaciones int, Firma varchar(400));
INSERT @Inv (IdIncidente, Folio, Titulo, Estado, CreadoPor, CreadoUtc, Version, Afectados, Participantes, Eventos, Bitacora, Notificaciones)
SELECT i.IdIncidente, i.Folio, i.Titulo, i.Estado, i.CreadoPor, i.CreadoUtc, CONVERT(varchar(20), CONVERT(binary(8), i.Version), 1),
       (SELECT COUNT(*) FROM inc.IncidenteAfectado x WHERE x.IdIncidente = i.IdIncidente),
       (SELECT COUNT(*) FROM inc.IncidenteParticipante x WHERE x.IdIncidente = i.IdIncidente),
       (SELECT COUNT(*) FROM inc.IncidenteEvento x WHERE x.IdIncidente = i.IdIncidente),
       (SELECT COUNT(*) FROM inc.IncidenteBitacora x WHERE x.IdIncidente = i.IdIncidente),
       (SELECT COUNT(*) FROM inc.Notificacion x WHERE x.IdIncidente = i.IdIncidente)
FROM inc.Incidente i
WHERE i.IdIncidente IN (SELECT IdIncidente FROM @Objetivo);
UPDATE v SET Firma = CONCAT(v.IdIncidente, '|', v.Version, '|', v.Afectados, '|', v.Participantes, '|', v.Eventos, '|', v.Bitacora, '|', v.Notificaciones,
    '|', (SELECT MAX(IdEvento) FROM inc.IncidenteEvento x WHERE x.IdIncidente = v.IdIncidente),
    '|', (SELECT MAX(CONVERT(varchar(30), ModificadoUtc, 126)) FROM inc.IncidenteBitacora x WHERE x.IdIncidente = v.IdIncidente))
FROM @Inv v;
DECLARE @HuellaActual varchar(66) = CONVERT(varchar(66), HASHBYTES('SHA2_256',
    (SELECT STRING_AGG(Firma, ';') WITHIN GROUP (ORDER BY IdIncidente) FROM @Inv)), 1);

SELECT N'Inventario' AS Paso, IdIncidente, Folio, Titulo, Estado, CreadoPor, CreadoUtc, Afectados, Participantes, Eventos, Bitacora, Notificaciones
FROM @Inv ORDER BY IdIncidente;
SELECT N'Huella (copiar en @Huella para borrar)' AS Paso, @HuellaActual AS Huella;

IF @Ejecutar = 1 AND (@Huella IS NULL OR @Huella <> @HuellaActual)
BEGIN
    RAISERROR (N'Limpieza: la huella no coincide; algo cambio desde el simulacro. No se toca nada; repetir el simulacro.', 16, 1);
    RETURN;
END;

DECLARE @IdentidadAntes numeric(38) = IDENT_CURRENT(N'inc.Incidente');

BEGIN TRANSACTION;

SELECT * INTO inc.Respaldo_Limpieza_Notificacion FROM inc.Notificacion WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);
SELECT * INTO inc.Respaldo_Limpieza_IncidenteEvento FROM inc.IncidenteEvento WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);
SELECT * INTO inc.Respaldo_Limpieza_IncidenteBitacora FROM inc.IncidenteBitacora WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);
SELECT * INTO inc.Respaldo_Limpieza_IncidenteParticipante FROM inc.IncidenteParticipante WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);
SELECT * INTO inc.Respaldo_Limpieza_IncidenteAfectado FROM inc.IncidenteAfectado WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);
SELECT * INTO inc.Respaldo_Limpieza_Incidente FROM inc.Incidente WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);

DENY SELECT, INSERT, UPDATE, DELETE ON inc.Respaldo_Limpieza_Notificacion TO [PROACTIVANETAD];
DENY SELECT, INSERT, UPDATE, DELETE ON inc.Respaldo_Limpieza_IncidenteEvento TO [PROACTIVANETAD];
DENY SELECT, INSERT, UPDATE, DELETE ON inc.Respaldo_Limpieza_IncidenteBitacora TO [PROACTIVANETAD];
DENY SELECT, INSERT, UPDATE, DELETE ON inc.Respaldo_Limpieza_IncidenteParticipante TO [PROACTIVANETAD];
DENY SELECT, INSERT, UPDATE, DELETE ON inc.Respaldo_Limpieza_IncidenteAfectado TO [PROACTIVANETAD];
DENY SELECT, INSERT, UPDATE, DELETE ON inc.Respaldo_Limpieza_Incidente TO [PROACTIVANETAD];

DECLARE @Borrados TABLE (Tabla sysname, Filas int);
DELETE inc.Notificacion WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);          INSERT @Borrados VALUES (N'Notificacion', @@ROWCOUNT);
DELETE inc.IncidenteEvento WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);       INSERT @Borrados VALUES (N'IncidenteEvento', @@ROWCOUNT);
DELETE inc.IncidenteBitacora WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);     INSERT @Borrados VALUES (N'IncidenteBitacora', @@ROWCOUNT);
DELETE inc.IncidenteParticipante WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo); INSERT @Borrados VALUES (N'IncidenteParticipante', @@ROWCOUNT);
DELETE inc.IncidenteAfectado WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);     INSERT @Borrados VALUES (N'IncidenteAfectado', @@ROWCOUNT);
DELETE inc.Incidente WHERE IdIncidente IN (SELECT IdIncidente FROM @Objetivo);             INSERT @Borrados VALUES (N'Incidente', @@ROWCOUNT);

-- Poscondicion: borro exactamente lo inventariado, el respaldo lo tiene todo
-- y la identidad no se movio.
DECLARE @esperado int = (SELECT SUM(Afectados + Participantes + Eventos + Bitacora + Notificaciones + 1) FROM @Inv);
DECLARE @borrado int = (SELECT SUM(Filas) FROM @Borrados);
DECLARE @respaldo int =
      (SELECT COUNT(*) FROM inc.Respaldo_Limpieza_Notificacion) + (SELECT COUNT(*) FROM inc.Respaldo_Limpieza_IncidenteEvento)
    + (SELECT COUNT(*) FROM inc.Respaldo_Limpieza_IncidenteBitacora) + (SELECT COUNT(*) FROM inc.Respaldo_Limpieza_IncidenteParticipante)
    + (SELECT COUNT(*) FROM inc.Respaldo_Limpieza_IncidenteAfectado) + (SELECT COUNT(*) FROM inc.Respaldo_Limpieza_Incidente);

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
