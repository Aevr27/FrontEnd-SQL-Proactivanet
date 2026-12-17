/* =========================================================================
   sql/87_incidentes_aplicaciones_repetidas.sql - un solo nombre por
   aplicacion: corrige 145 formas mal escritas (acentos, mayusculas, plurales
   y errores de dedo) que salian repetidas en las listas de Incidentes.
              ROLLBACK: 87_incidentes_aplicaciones_repetidas_rollback.sql

   ESTADO: PROPUESTA (usuario, 2026-12-17). NO APLICADA EN QA. Solo LocalDB:
   tools/tests/IncidentesGestionSqlLocalDbSmoke.cs (seccion Z).

   QUE CAMBIA (una transaccion; solo datos: sin tablas, columnas ni permisos)
     Aplicacion en crit.Incidente (vigentes) y en inc.Incidente, solo donde
       el texto es exactamente uno de #Nombres. Al 2026-12-17 son 432
       incidentes de QA: 417 del Excel y 15 del sitio.
     Cada cambio deja rastro con Actor "sql/87 <cuenta>": inc.HistoricoCambio
       (el registro del Excel sale como "Editado") o inc.IncidenteEvento.

   QUE NO CAMBIA: AplicacionMA, que es la que leen el cruce de tickets y los
     reportes de Modo Autonomo, ni la clasificacion. Si algo de eso cambiara,
     se deshace todo.

   CARGADOR DEL EXCEL: cada carga borra y reinserta las filas con el texto del
     libro, asi que los nombres viejos volverian. Este script se puede correr
     otra vez: solo toca lo que siga mal escrito.
   ORDEN: independiente del sitio y de las demas migraciones.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'87';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'87'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 87 SIN APROBAR: declara aprobar_migracion = 87 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
-- Abierto con otra codificacion, los acentos llegan rotos y nada coincidiria.
IF LEN(N'ó') <> 1 OR UNICODE(N'ó') <> 243
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 87: el archivo se abrio con otra codificacion (debe ser UTF-8). No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF OBJECT_ID(N'crit.Incidente', N'U') IS NULL OR OBJECT_ID(N'inc.HistoricoCambio', N'U') IS NULL OR COL_LENGTH(N'inc.Incidente', N'Aplicacion') IS NULL
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 87: faltan crit.Incidente, inc.HistoricoCambio (sql/69) o inc.Incidente.Aplicacion (sql/59). No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF OBJECT_ID(N'tempdb..#Nombres') IS NOT NULL DROP TABLE #Nombres;
CREATE TABLE #Nombres (Mal nvarchar(200) COLLATE Latin1_General_BIN2 NOT NULL PRIMARY KEY, Bien nvarchar(200) COLLATE Latin1_General_BIN2 NOT NULL);
INSERT #Nombres (Mal, Bien) VALUES
    (N'ADmanager', N'ADManager'),
    (N'aplicación', N'Aplicación'),
    (N'APP Evolución', N'App Evolución'),
    (N'App Evolucion', N'App Evolución'),
    (N'APP inventarios', N'App Inventarios'),
    (N'App Inventario', N'App Inventarios'),
    (N'App inventarios', N'App Inventarios'),
    (N'Asistente Electornico', N'ASISTENTE ELECTRONICO'),
    (N'Autocobros', N'Autocobro'),
    (N'BanCoppel', N'Bancoppel'),
    (N'Biz Talk', N'Biztalk'),
    (N'BizTalk', N'Biztalk'),
    (N'biztalk', N'Biztalk'),
    (N'Biztalk 20-20', N'Biztalk 2020'),
    (N'Caja chica', N'Caja Chica'),
    (N'Caja general', N'Caja General'),
    (N'Caja general.', N'Caja General'),
    (N'caja general', N'Caja General'),
    (N'Capital del trabajo', N'Capital de Trabajo'),
    (N'Carta porte', N'Carta Porte'),
    (N'Cierre de caja', N'Cierre de Caja'),
    (N'Cierre de Cajas General', N'Cierre de caja general'),
    (N'Citas cedis', N'Citas CEDIS'),
    (N'Cloud Briedge', N'Cloudbridge'),
    (N'Cloudbrige', N'Cloudbridge'),
    (N'COMPARTAMOS', N'Compartamos'),
    (N'COMPROPAGO', N'Compropago'),
    (N'compropago', N'Compropago'),
    (N'Coinciliacion Bancaria', N'Conciliación Bancaria'),
    (N'Conciliacion Bancaria', N'Conciliación Bancaria'),
    (N'Conciliación bancaria', N'Conciliación Bancaria'),
    (N'Coniliación Bancaria', N'Conciliación Bancaria'),
    (N'Data price', N'Data Price'),
    (N'Descuento Platillo', N'Descuento de platillos'),
    (N'Destruccion de vales', N'Destrucción de vales'),
    (N'Destrucción de Vales', N'Destrucción de vales'),
    (N'Destrución de vales', N'Destrucción de vales'),
    (N'Devolución', N'Devoluciones'),
    (N'E-Commerce', N'Ecommerce'),
    (N'E-commerce', N'Ecommerce'),
    (N'EDENRED', N'Edenred'),
    (N'eHub', N'Ehub'),
    (N'ehub', N'Ehub'),
    (N'Embarque', N'Embarques'),
    (N'Energia Electica', N'Energia Electrica'),
    (N'ESCRITORIO VIRTUAL', N'Escritorio Virtual'),
    (N'Escritorio virtual', N'Escritorio Virtual'),
    (N'Etiquetadora', N'Etiquetadoras'),
    (N'Factura Cliente', N'Factura cliente'),
    (N'Facturacion', N'Facturación'),
    (N'iDocs', N'IDOCS'),
    (N'Impresión RF', N'Impresiones RF'),
    (N'Impresion de Etiquetas', N'Impresión de etiquetas'),
    (N'Impresión de Etiqueta', N'Impresión de etiquetas'),
    (N'impresión de etiquetas', N'Impresión de etiquetas'),
    (N'Inconcer', N'Inconcert'),
    (N'Integracion de Venta', N'Integración de Venta'),
    (N'Integración de Ventas', N'Integración de Venta'),
    (N'Integración de ventas', N'Integración de Venta'),
    (N'Intelexion', N'Intelexión'),
    (N'Inventario', N'Inventarios'),
    (N'Inventario mensual', N'Inventarios mensuales'),
    (N'Job pago de Servicios', N'Job Pago de servicios'),
    (N'Job pago de servicios', N'Job Pago de servicios'),
    (N'Job pagos de servicios.', N'Job Pago de servicios'),
    (N'Jobs pago de servicios', N'Job Pago de servicios'),
    (N'Job', N'Jobs'),
    (N'LOGILE', N'Logile'),
    (N'LOGIN', N'Login'),
    (N'Linea de cajas', N'Línea de cajas'),
    (N'Membresias', N'Membresías'),
    (N'Mesa de Control', N'Mesa de control'),
    (N'Modo Autonomo', N'Modo Autónomo'),
    (N'Modo autonomo', N'Modo Autónomo'),
    (N'Modo autónomo', N'Modo Autónomo'),
    (N'Nota de credito', N'Notas de Credito'),
    (N'Notas de credito', N'Notas de Credito'),
    (N'Pago con Tarjeta', N'Pago con tarjeta'),
    (N'Pago con tarjeta Bancarias', N'Pago con tarjeta'),
    (N'Pago con tarjetas', N'Pago con tarjeta'),
    (N'Pagos con tarjetas', N'Pago con tarjeta'),
    (N'/Pago de Servicios', N'Pago de Servicios'),
    (N'Pago de Servicio', N'Pago de Servicios'),
    (N'Pago de servicio', N'Pago de Servicios'),
    (N'Pago de servicios', N'Pago de Servicios'),
    (N'Pagos de servicio', N'Pago de Servicios'),
    (N'Pago proveedores', N'Pago Proveedores'),
    (N'PC', N'PC´s'),
    (N'POLIZAS', N'Polizas'),
    (N'PORTAL DE PROVEEDORES', N'Portal de proveedores'),
    (N'Portal Proveedores', N'Portal de proveedores'),
    (N'Portal Socio', N'Portal Socios'),
    (N'Portal de socios', N'Portal Socios'),
    (N'Portal socios', N'Portal Socios'),
    (N'Power Bi', N'Power BI'),
    (N'PowerBI', N'Power BI'),
    (N'Powerbi', N'Power BI'),
    (N'PRECIOS Y PROMOCIONES', N'Precios y Promociones'),
    (N'Precio Promocion', N'Precios y Promociones'),
    (N'Precio y promociones', N'Precios y Promociones'),
    (N'Precios y promociones', N'Precios y Promociones'),
    (N'precios y promociones', N'Precios y Promociones'),
    (N'Proactivanet.', N'Proactivanet'),
    (N'Programa de Lealtad', N'Programa Lealtad'),
    (N'PROMOCIONES', N'Promociones'),
    (N'Promocion', N'Promociones'),
    (N'Promoción', N'Promociones'),
    (N'Punto de venta', N'Punto de Venta'),
    (N'Puntos de Venta', N'Punto de Venta'),
    (N'punto de venta', N'Punto de Venta'),
    (N'Recarga de Telcel', N'Recargas Telcel'),
    (N'REMESAS', N'Remesas'),
    (N'Reporte de Ventas', N'Reporte de ventas'),
    (N'Reporte de venta', N'Reporte de ventas'),
    (N'/RF', N'RF'),
    (N'FR´s', N'RF´s'),
    (N'Sap', N'SAP'),
    (N'SAP comissions', N'SAP comisiones'),
    (N'Sap PO', N'SAP PO'),
    (N'Servicios Bancarios', N'Servicios bancarios'),
    (N'Servicio de Impresión', N'Servicios de Impresión'),
    (N'Servicios de impresión', N'Servicios de Impresión'),
    (N'Sevidor', N'Servidor'),
    (N'SideCar', N'Sidecar'),
    (N'Sistema Custodias', N'Sistema de Custodias'),
    (N'SorIa', N'SorIA'),
    (N'SoriA', N'SorIA'),
    (N'Soria', N'SorIA'),
    (N'soriana.com | App soriana', N'Soriana.com | App Soriana'),
    (N'Tarjeta de puntos', N'Tarjeta de Puntos'),
    (N'Tarjetas de Puntos', N'Tarjeta de Puntos'),
    (N'Tarjetra de puntos', N'Tarjeta de Puntos'),
    (N'TAXPORTAL', N'TaxPortal'),
    (N'Transferencia Electronica', N'Transferencias Electronicas'),
    (N'Transferencia electronicas', N'Transferencias Electronicas'),
    (N'Transferencias eletronicas', N'Transferencias Electronicas'),
    (N'VALES', N'Vales'),
    (N'Vales y Subproductos', N'Vales y subproductos'),
    (N'Vales y suproductos', N'Vales y subproductos'),
    (N'Venta empleado', N'Venta Empleado'),
    (N'Ventas digitales', N'Ventas Digitales'),
    (N'VoCollets', N'Vocollect'),
    (N'Vocollet', N'Vocollect'),
    (N'Vocollets', N'Vocollect'),
    (N'WEB inventarios', N'Web Inventarios');
-- Un solo lote: si algo falla, XACT_ABORT deshace todo.
BEGIN TRAN;
DECLARE @protegido varchar(64) = (SELECT CONVERT(varchar(64), HASHBYTES('SHA2_256', CONVERT(nvarchar(max), (SELECT IncidenteId, AplicacionMA, CausaIM, FamiliaIM, Categoria, Origen, OrigenDetalle,
    Alcance, Nivel2, Nivel3, C1, C2, C3, C4, Estado, Severidad, FechaInicio, FechaFin FROM crit.Incidente ORDER BY IncidenteId FOR XML RAW))), 2));
DECLARE @actor nvarchar(256) = LEFT(N'sql/87 ' + ORIGINAL_LOGIN(), 256);
DECLARE @x TABLE (IncidenteId int PRIMARY KEY, Hoja nvarchar(100) NULL, Fila int NULL, Antes nvarchar(200), Despues nvarchar(200));
DECLARE @s TABLE (IdIncidente int PRIMARY KEY, Antes nvarchar(200), Despues nvarchar(200));

UPDATE i SET Aplicacion = n.Bien
OUTPUT inserted.IncidenteId, inserted.Hoja, inserted.Fila, deleted.Aplicacion, inserted.Aplicacion INTO @x
FROM crit.Incidente AS i JOIN #Nombres AS n ON n.Mal = i.Aplicacion COLLATE Latin1_General_BIN2
WHERE i.Anulado = 0;
INSERT inc.HistoricoCambio (IncidenteId, Hoja, Fila, Campo, Antes, Despues, Actor)
SELECT IncidenteId, Hoja, Fila, 'APLICACION', Antes, Despues, @actor FROM @x;

UPDATE i SET Aplicacion = n.Bien
OUTPUT inserted.IdIncidente, deleted.Aplicacion, inserted.Aplicacion INTO @s
FROM inc.Incidente AS i JOIN #Nombres AS n ON n.Mal = i.Aplicacion COLLATE Latin1_General_BIN2;
INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor, Detalle)
SELECT IdIncidente, 'ACTUALIZADO', @actor, N'Editado: aplicación «' + Antes + N'» → «' + Despues + N'»' FROM @s;

IF @protegido <> (SELECT CONVERT(varchar(64), HASHBYTES('SHA2_256', CONVERT(nvarchar(max), (SELECT IncidenteId, AplicacionMA, CausaIM, FamiliaIM, Categoria, Origen, OrigenDetalle,
    Alcance, Nivel2, Nivel3, C1, C2, C3, C4, Estado, Severidad, FechaInicio, FechaFin FROM crit.Incidente ORDER BY IncidenteId FOR XML RAW))), 2))
BEGIN
    ROLLBACK;
    RAISERROR (N'Migracion 87: cambio algo mas que Aplicacion; ROLLBACK de todo.', 16, 1);
END
ELSE
BEGIN
    COMMIT;
    DECLARE @nx int = (SELECT COUNT(*) FROM @x), @ns int = (SELECT COUNT(*) FROM @s);
    PRINT CONCAT(N'Migracion 87 APLICADA: ', @nx, N' incidentes del Excel y ', @ns, N' del sitio.');
    SELECT Aplicacion = Despues, Antes, Incidentes = COUNT(*)
    FROM (SELECT Antes = Antes COLLATE Latin1_General_BIN2, Despues FROM @x UNION ALL SELECT Antes COLLATE Latin1_General_BIN2, Despues FROM @s) AS t
    GROUP BY Despues, Antes ORDER BY Despues, Antes;
END;
GO
IF OBJECT_ID(N'tempdb..#Nombres') IS NOT NULL DROP TABLE #Nombres;
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
SET NOEXEC OFF;
GO
