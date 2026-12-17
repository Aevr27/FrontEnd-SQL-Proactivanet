/* =========================================================================
   diag_87_aplicaciones.sql - SOLO LECTURA. Comprueba en QA que sql/87 (un
   solo nombre por aplicacion) quedo bien y no movio nada mas.

   Resultado 1: una fila por revision; OK, REVISAR o DATO (solo informa).
   Resultado 2: nombres que aun se repiten por acento o mayusculas (vacio = bien).
   Resultado 3: como quedo cada aplicacion de los reportes de Modo Autonomo.
   ========================================================================= */
SET NOCOUNT ON;
DECLARE @exc TABLE (IdCambio bigint PRIMARY KEY, IncidenteId int, Antes nvarchar(200) COLLATE Latin1_General_BIN2, Despues nvarchar(200) COLLATE Latin1_General_BIN2);
INSERT @exc SELECT IdCambio, IncidenteId, Antes, Despues FROM inc.HistoricoCambio WHERE Campo = 'APLICACION' AND Actor LIKE N'sql/87 %';
DECLARE @sit TABLE (IdEvento bigint PRIMARY KEY, IdIncidente int, Detalle nvarchar(2000) COLLATE Latin1_General_BIN2);
INSERT @sit SELECT IdEvento, IdIncidente, Detalle FROM inc.IncidenteEvento WHERE Evento = 'ACTUALIZADO' AND Actor LIKE N'sql/87 %';
DECLARE @app TABLE (Origen varchar(5), App nvarchar(400) COLLATE Latin1_General_BIN2);
INSERT @app SELECT 'Excel', Aplicacion FROM crit.Incidente WHERE Anulado = 0 AND Aplicacion IS NOT NULL
UNION ALL SELECT 'Sitio', Aplicacion FROM inc.Incidente WHERE Aplicacion IS NOT NULL;

DECLARE @perdidos int = (SELECT COUNT(*) FROM @exc AS e WHERE NOT EXISTS (SELECT 1 FROM crit.Incidente AS i WHERE i.IncidenteId = e.IncidenteId));
DECLARE @mal int = (SELECT COUNT(*) FROM @exc AS e JOIN crit.Incidente AS i ON i.IncidenteId = e.IncidenteId
    WHERE ISNULL(i.Aplicacion, N'') COLLATE Latin1_General_BIN2 <> e.Despues
      AND NOT EXISTS (SELECT 1 FROM inc.HistoricoCambio AS p WHERE p.IncidenteId = e.IncidenteId AND p.Campo = 'APLICACION' AND p.IdCambio > e.IdCambio));
DECLARE @malSitio int = (SELECT COUNT(*) FROM @sit AS s JOIN inc.Incidente AS i ON i.IdIncidente = s.IdIncidente
    WHERE CHARINDEX(N'→ «' + ISNULL(i.Aplicacion, N'') COLLATE Latin1_General_BIN2 + N'»', s.Detalle) = 0
      AND NOT EXISTS (SELECT 1 FROM inc.IncidenteEvento AS p WHERE p.IdIncidente = s.IdIncidente AND p.IdEvento > s.IdEvento AND p.Detalle LIKE N'%aplicación%'));
DECLARE @viejos int = (SELECT COUNT(*) FROM @app AS a WHERE EXISTS (SELECT 1 FROM @exc AS e WHERE e.Antes = a.App)
    OR EXISTS (SELECT 1 FROM @sit AS s WHERE CHARINDEX(N'aplicación «' + a.App + N'» →', s.Detalle) > 0));
DECLARE @repetidos int = (SELECT COUNT(*) FROM (SELECT N = COUNT(DISTINCT App) FROM @app GROUP BY App COLLATE Latin1_General_CI_AI) AS g WHERE N > 1);

SELECT N, Revision, Valor, Resultado
FROM (VALUES
    (1, N'Excel: cambios de 87 en el historial (QA, 2026-12-17: 416)', (SELECT COUNT(*) FROM @exc), CASE WHEN EXISTS (SELECT 1 FROM @exc) THEN 'DATO' ELSE 'REVISAR' END),
    (2, N'Sitio: cambios de 87 en la linea de tiempo (QA, 2026-12-17: 15)', (SELECT COUNT(*) FROM @sit), CASE WHEN EXISTS (SELECT 1 FROM @sit) THEN 'DATO' ELSE 'REVISAR' END),
    (3, N'Excel: corregidos que no tienen el nombre correcto', @mal, IIF(@mal = 0, 'OK', 'REVISAR')),
    (4, N'Sitio: corregidos que no tienen el nombre correcto', @malSitio, IIF(@malSitio = 0, 'OK', 'REVISAR')),
    (5, N'Incidentes que aun usan un nombre viejo', @viejos, IIF(@viejos = 0, 'OK', 'REVISAR')),
    (6, N'Aplicaciones repetidas por acento o mayusculas (resultado 2)', @repetidos, IIF(@repetidos = 0, 'OK', 'REVISAR')),
    (7, N'Corregidos que ya no existen (> 0: el cargador del Excel volvio a correr)', @perdidos, IIF(@perdidos = 0, 'OK', 'REVISAR')),
    (8, N'Excel: incidentes vigentes con aplicacion (QA antes de 87: 2941)', (SELECT COUNT(*) FROM @app WHERE Origen = 'Excel'), 'DATO'),
    (9, N'Sitio: incidentes con aplicacion (QA antes de 87: 68; sube con cada alta)', (SELECT COUNT(*) FROM @app WHERE Origen = 'Sitio'), 'DATO')
) AS r (N, Revision, Valor, Resultado) ORDER BY N;

SELECT Aplicacion = CONVERT(nvarchar(90), App), Incidentes = COUNT(*)
FROM @app AS a
WHERE App COLLATE Latin1_General_CI_AI IN (SELECT App COLLATE Latin1_General_CI_AI FROM @app GROUP BY App COLLATE Latin1_General_CI_AI HAVING COUNT(DISTINCT App) > 1)
GROUP BY App ORDER BY App COLLATE Latin1_General_CI_AI, COUNT(*) DESC;

SELECT AplicacionMA, Aplicacion = CONVERT(nvarchar(90), Aplicacion), Incidentes = COUNT(*)
FROM crit.Incidente WHERE Anulado = 0 AND AplicacionMA IS NOT NULL
GROUP BY AplicacionMA, CONVERT(nvarchar(90), Aplicacion) ORDER BY AplicacionMA, COUNT(*) DESC;
