/* fixture_esquema.sql - replica DESECHABLE (LocalDB) del esquema de QA que leen las
   lecturas SLOT de Experiencia. NUNCA en QA.
   - fn_NormalizaCategoria, fn_CategoriaC1, fn_CategoriaC1C2, vw_Tickets,
     vw_TicketsSlotsBase y vw_TBSlotCAT: texto COMPLETO de QA (OBJECT_DEFINITION,
     2026-11-30, qa_planes_slot_a_u1.sql P0b), sin tocar.
   - dbo.Tickets: columnas que esas vistas usan, con los tipos de QA (P0d), y los
     indices de QA que importan al plan (P0c). ClaveTicket es una columna calculada
     PERSISTED con una funcion escalar NO inlineable, como en QA: su texto real
     (dbo.fn_ClaveTicket, 402 caracteres) no esta disponible, asi que se usa un
     sustituto con el mismo efecto sobre el plan (sin paralelismo).
   - dbo.CatLiderGrupo: PK por Grupo, como en QA. */
GO
/* ----------------------------------------------------------------------
   1) Funciones para normalizar Categoria y derivar C1 y C1&C2.

      Ejemplos:
        /S-Punto de Venta/Aplicativo/Error X
            C1    = S-Punto de Venta
            C1&C2 = /S-Punto de Venta/Aplicativo

        /Procesos comerciales de tienda (SAP)/
            C1    = Procesos comerciales de tienda (SAP)
            C1&C2 = /Procesos comerciales de tienda (SAP)/
   ---------------------------------------------------------------------- */
CREATE   FUNCTION dbo.fn_NormalizaCategoria (@Categoria NVARCHAR(500))
RETURNS NVARCHAR(500)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @s NVARCHAR(500) = LTRIM(RTRIM(REPLACE(ISNULL(@Categoria,N''), NCHAR(160), N' ')));
    RETURN @s;
END;
GO
CREATE   FUNCTION dbo.fn_CategoriaC1 (@Categoria NVARCHAR(500))
RETURNS NVARCHAR(500)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @s NVARCHAR(500) = dbo.fn_NormalizaCategoria(@Categoria);
    DECLARE @start INT, @next INT;

    IF @s = N'' RETURN N'';

    SET @start = CASE WHEN LEFT(@s,1) = N'/' THEN 2 ELSE 1 END;
    SET @next = CHARINDEX(N'/', @s, @start);

    IF @next = 0 RETURN LTRIM(RTRIM(SUBSTRING(@s, @start, 500)));

    RETURN LTRIM(RTRIM(SUBSTRING(@s, @start, @next - @start)));
END;
GO
CREATE   FUNCTION dbo.fn_CategoriaC1C2 (@Categoria NVARCHAR(500))
RETURNS NVARCHAR(500)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @s NVARCHAR(500) = dbo.fn_NormalizaCategoria(@Categoria);
    DECLARE @p1 INT, @p2 INT, @p3 INT;

    IF @s = N'' RETURN N'';
    IF LEFT(@s,1) <> N'/' SET @s = N'/' + @s;

    SET @p1 = 1;
    SET @p2 = CHARINDEX(N'/', @s, @p1 + 1);
    IF @p2 = 0 RETURN @s;

    SET @p3 = CHARINDEX(N'/', @s, @p2 + 1);
    IF @p3 = 0 RETURN @s;

    RETURN LEFT(@s, @p3 - 1);
END;
GO
/* Sustituto de dbo.fn_ClaveTicket (texto de QA no disponible). No inlineable a
   proposito (WHILE), como la de QA (EsInlineable no aplica a columnas calculadas). */
CREATE FUNCTION dbo.fn_ClaveTicket (@Codigo NVARCHAR(100))
RETURNS NVARCHAR(100) WITH SCHEMABINDING AS
BEGIN
    DECLARE @r NVARCHAR(100) = UPPER(LTRIM(RTRIM(@Codigo)));
    WHILE LEFT(@r, 1) = N'0' SET @r = SUBSTRING(@r, 2, 100);
    RETURN @r;
END;
GO
CREATE TABLE dbo.Tickets (
    CodigoTicket NVARCHAR(100) NOT NULL,
    FechaRegistro DATETIME2(0) NULL,
    Grupo NVARCHAR(255) NULL,
    Categoria NVARCHAR(500) NULL,
    Tipo NVARCHAR(100) NULL,
    TipoRelacion NVARCHAR(255) NULL,
    Estado NVARCHAR(100) NULL,
    Subestado NVARCHAR(100) NULL,
    FirmaSolucion NVARCHAR(200) NULL,
    TecnicoSegundaLinea NVARCHAR(200) NULL,
    Tienda NVARCHAR(200) NULL,
    Cliente NVARCHAR(200) NULL,
    Sucursal NVARCHAR(200) NULL,
    Titulo NVARCHAR(400) NULL,
    FechaUltimaModificacion DATETIME2(0) NULL,
    FechaUltimaCargaDW DATETIME2(0) NULL,
    ClaveTicket AS (dbo.fn_ClaveTicket(CodigoTicket)) PERSISTED,
    CONSTRAINT PK_Tickets PRIMARY KEY CLUSTERED (CodigoTicket)
);
CREATE TABLE dbo.CatLiderGrupo (Grupo NVARCHAR(150) NOT NULL CONSTRAINT PK_CatLiderGrupo PRIMARY KEY, Lider NVARCHAR(150) NULL);
GO
/* ============================================================================
   15 - dbo.vw_Tickets, TAL COMO ESTA EN PRODUCCION
   ============================================================================

   QUE ES ESTE ARCHIVO

   Un espejo. La vista que hay hoy en AZAUDITPRECIOS.Tickets_Proactivanet, copiada
   literal de EXEC sp_helptext dbo.vw_Tickets el 2026-09-15, con lo unico que se
   cambio siendo el encabezado -de CREATE a CREATE OR ALTER- para que se pueda
   volver a aplicar.

   Vuelta a copiar el 2026-09-25 desde SSMS (Script View as -> CREATE): despues
   del 15 le agregaron en produccion tres categorias de '/S-Ampliacion Punto de
   Venta/...'. Y con UN cambio a proposito: la hora del Slot. Ver LA HORA.

   POR QUE ESTA APARTE DE 01_esquema_proactivanet.sql

   01 crea una vw_Tickets de arranque, y lo hace bajo un IF OBJECT_ID(...) IS NULL
   justamente para no pisar esta. Su comentario ya lo dice: "si algun dia hay que
   modificar la vista en produccion, hay que sacarla de SSMS y editar ESA, no
   esta". Esto es ESA, versionada de una vez, porque llevaba meses existiendo solo
   dentro de la base y eso ya freno dos trabajos distintos.

   EN QUE SE DIFERENCIA DE LA DE 01

   La de 01 es una proyeccion de columnas y nada mas. Esta ademas:

     - Agrega lg.Lider, con LEFT JOIN a dbo.CatLiderGrupo por Grupo.
     - Agrega Calendar_Year, Calendar_Month, Calendar_YearMonth y Slot.
     - Y sobre todo FILTRA FILAS: excluye 37 grupos y 42 categorias -hay una 43a
       comentada, de Planogramas-, mas todo lo que tenga
       TipoRelacion = 'Dependiente'.

   Ese filtro es la diferencia que importa. Cualquier cosa que lea vw_Tickets
   -el tablero, el correo de backlog, el aviso de QA- esta viendo menos tickets
   de los que hay en dbo.Tickets, y no por accidente. Quien escriba una consulta
   nueva necesita saberlo, y hasta hoy no habia donde leerlo.

   Y una mas, menos visible: la de 01 lista las columnas una por una; esta hace
   t.* y las hereda de dbo.Tickets, asi que una columna nueva en la tabla
   aparece sola en la vista. Conviene tenerlo presente antes de agregar
   columnas a Tickets.

   UNA TRAMPA QUE CONVIENE CONOCER: LOS NULOS EN TipoRelacion

   La ultima linea del filtro es

       AND TipoRelacion <> 'Dependiente'

   y eso NO quiere decir "todo lo que no sea dependiente". En SQL, comparar
   contra NULL no da ni verdadero ni falso: da desconocido, y la fila se cae.
   Asi que ese filtro tira DOS cosas: los dependientes y todos los tickets
   cuyo TipoRelacion venga vacio.

   Medido sobre un SQL Server 2022, con 7 tickets de los cuales 1 es
   dependiente y 4 traen TipoRelacion nulo, la vista devuelve 2. No 6.

   Aqui no se toca, a proposito: cambiarlo a ISNULL(TipoRelacion, '') haria
   aparecer de golpe todos esos tickets en el tablero, en el correo de backlog
   y en el aviso de QA. Puede que sea lo correcto, pero es una decision de
   negocio con consecuencias visibles, no un arreglo de paso.

   Para saber si esto muerde en produccion:

       SELECT TipoRelacion, Tickets = COUNT(*)
       FROM   dbo.Tickets
       GROUP  BY TipoRelacion
       ORDER  BY COUNT(*) DESC;

   Si no aparece una fila con TipoRelacion en NULL, no muerde y este apartado
   es solo para que nadie se lleve la sorpresa mas adelante.

   CUIDADO CON LA CODIFICACION - ESTE ARCHIVO LLEVA BOM

   La lista de grupos excluidos trae acentos que son DATOS, no comentarios:
   'Datos Maestros - Analisis' con tilde, 'Servicios al Personal - Nomina de
   Linea' con tilde. Si el archivo se lee en la pagina de codigos ANSI en vez
   de UTF-8, esos nombres llegan mal escritos, dejan de cruzar con los grupos
   reales, y la vista deja de excluirlos -sin error, sin aviso, solo con mas
   tickets de los que debia-.

   Por eso este archivo, a diferencia de los demas del repositorio, se guarda
   con BOM de UTF-8: es lo que hace que sqlcmd y SSMS lo lean bien sin tener
   que acordarse de pasar -f 65001. Si lo edita, conserve el BOM.

   LA HORA

   El servidor SQL va en UTC y las fechas de Proactivanet en hora de Mexico
   (comprobado el 2026-09-24; ver README.md). El Slot se calculaba con
   GETDATE, asi que de las 18:00 a la medianoche el "hoy" era el dia
   siguiente. Ahora usa DATEADD(HOUR, -6, SYSUTCDATETIME()), como el resto de
   los scripts.

   CUIDADO AL CORRERLO

   En PRODUCCION cambia una sola cosa: la hora con la que se calcula el Slot.
   Al final refresca las vistas que dependen de esta; ver la nota ahi.

   En QA o en una base nueva NO lo es: si ahi vive la version de 01 -la simple-,
   esto la reemplaza por la filtrada, y de golpe el tablero y los correos
   empiezan a ver menos tickets. Eso puede ser lo que se quiere, pero es una
   decision, no un efecto secundario. Compare antes:

       SELECT COUNT(*) FROM dbo.vw_Tickets;

   MANTENIMIENTO

   Si la vista cambia en produccion, este archivo queda viejo y en silencio. Para
   comprobarlo, de vez en cuando:

       EXEC sp_helptext dbo.vw_Tickets;

   y compare con lo de abajo.
   ========================================================================== */

CREATE   VIEW [dbo].[vw_Tickets]
AS
SELECT
    t.*,
    lg.Lider,
    YEAR(t.FechaRegistro) AS Calendar_Year,
    MONTH(t.FechaRegistro) AS Calendar_Month,
    CONCAT(YEAR(t.FechaRegistro), '-',RIGHT('00'+CAST(MONTH(t.FechaRegistro) AS VARCHAR(2)),2)) AS Calendar_YearMonth,

    FLOOR(
        DATEDIFF(DAY, t.FechaRegistro, DATEADD(HOUR, -6, SYSUTCDATETIME())) / 30.0
    ) AS Slot
FROM dbo.Tickets t
LEFT JOIN dbo.CatLiderGrupo lg
    ON t.Grupo = lg.Grupo

WHERE t.Grupo NOT IN (
    'Datos Maestros',
    'Datos Maestros - Centros',
	'Datos Maestros - Análisis',
    'Datos Maestros - Envios Línea F&R',
    'Datos Maestros - Materiales',
    'Datos Maestros - Proveedores',
    'Datos Maestros - STIBO',
    'Dispatcher',
    'Mesa de Servicios al Personal',
    'Servicios al Personal -  Administración de Autos',
    'Servicios al Personal - Administración de Personal',
    'Servicios al Personal - Afiliación IMSS',
    'Servicios al Personal - Caja de Ahorro',
    'Servicios al Personal - Cálculo',
    'Servicios al Personal - Control de Accesos',
    'Servicios al Personal - CSC',
    'Servicios al Personal - Desvinculación',
    'Servicios al Personal - Fonacot',
    'Servicios al Personal - Incidencias',
    'Servicios al Personal - ISN',
    'Servicios al Personal - Nómina de Línea',
    'Servicios al Personal - Nómina Especial',
    'Servicios al Personal - Organización',
    'Servicios al Personal - Pagos IMSS - Infonavit',
    'Servicios al Personal - Pagos y Dispersiones',
    'Servicios al Personal - Proveedor ITX V6',
    'Servicios al Personal - Proyectos RH de Nómina (TI)',
    'Servicios al Personal - Timbrado - CFDI',
    'Soporte COCI',
    'Soporte Energeticos',
    'Soporte Planogramas Comestibles',
    'Soporte Planogramas No Comestibles',
    'Soporte RH',
    'SorIA',
	'Colaboracion Electronica',
	'Backoffice Promocional ( BOP )',
	'Portal de Servicios TI (Proactivanet)',
	'Soporte Proyectos',
	'Servicios al Personal - Procesos Especializados Nóminas'
)
AND t.Categoria NOT IN (
    '/Datos Maestros/Administracion de Articulos Datos Basicos/Desligar codigos SAP',
    '/S-Datos-Maestros/Productos/Administracion de Datos Básicos/Cambio de capacidad de empaque City Club',
    '/S-Datos-Maestros/Productos/Administracion de Datos Básicos/Desligar codigos SAP City Club',
    '/S-Datos-Maestros/Productos/Administracion de Datos Básicos/Desligar codigos SAP Soriana',
    '/S-Datos-Maestros/Productos/Envio BD10',
    '/S-Datos-Maestros/STIBO/Flujo Alta articulos/Alta por Smartsheet',
    '/S-Energeticos/SAP',
    '/S-Mesa de Servicios al Personal/Accesos y Permisos/No cuenta con los permisos que necesito',
    '/S-Mesa de Servicios al Personal/Caja General/No se descuenta faltante en nomina',
    '/S-Mesa de Servicios al Personal/Comisiones Panadería Intelexion/Asignación Permisos',
    '/S-Mesa de Servicios al Personal/CSC Digitalización/Modificación de datos generales',
    '/S-Mesa de Servicios al Personal/HR Corporate/Problemas con mi acceso a ITX',
    '/S-Mesa de Servicios al Personal/Incidencias/No se refleja descuento de pensión alimenticia',
    '/S-Mesa de Servicios al Personal/Incidente con ITX/Falla en aplicación ITX V6',
    '/S-Mesa de Servicios al Personal/Omonel y-o Bonomatic/No se actualiza el NIP',
    '/S-Mesa de Servicios al Personal/Omonel y-o Bonomatic/No se refleja el saldo correcto',
    '/S-Mesa de Servicios al Personal/Omonel y-o Bonomatic/Requiero reposición de mi tarjeta por daño o extravió/Tipo de Nómina Semanal',
    '/S-Mesa de Servicios al Personal/Omonel y-o Bonomatic/Solicitud de traspaso de saldo Omonel',
    '/S-Mesa de Servicios al Personal/Pagos IMSS - Infonavit/Solicitud de Autorización de Notificación de Crédito en el portal de Infonavit',
    '/S-Mesa de Servicios al Personal/Pagos y Dispersiones/No se refleja folio de reposición en caja general por rechazo de nomina',
    '/S-Mesa de Servicios al Personal/Pagos y Dispersiones/No se refleja pago de vales de despensa (omonel)',
    '/S-Mesa de Servicios al Personal/Pagos y Dispersiones/Reseteo de contraseña APP Santander',
    '/S-Mesa de Servicios al Personal/Soriana Con tigo/Falla relacionada a Espacio Soriana',
    '/S-Mesa de Servicios al Personal/Tiempos & Asistencia ITX/Error al realizar carga masiva de horarios',
    '/S-Planogramas/Citrix/Incidencia en información recibida en BY/Error en información de artículos,surtido , Tiendas',
    '/S-Planogramas/Sistema/Sin acceso a la liga',
    '/S-Mesa de Servicios al Personal/Pagos y Dispersiones/No se refleja folio  de reposición  en caja general por rechazo de nomina',
    '/S-Mesa de Servicios al Personal/Pagos y Dispersiones/Reseteo de contraseña  APP Santander',
    --'/S-Planogramas/Citrix/Incidencia en información recibida en BY/Error  en información de artículos,surtido , Tiendas',
	'/S-COCI/Proveedores de Importación/Cambios/Extension de org.compras Consumo interno',
	'/S-Punto de Venta/Aplicativo/Ampliación de importe de Forma de Pago por Límite Excedido City Club',
	'/S-Punto de Venta/Aplicativo/Ampliación de importe de Forma de Pago por Límite Excedido Tienda',
	'/S-Punto de Venta/Aplicativo/Ampliación de importe por límite excedido - Otras operaciones (Devolución, Cambio y Cancelación)',
	'/S-Portal Socios Aclaraciones automaticas/Facturación/Factura con diferencia en pago/Cargo - Abono no reconocido por Programa Promocion Compra 75 CONVENIO DE PERECE',
	'/S-Portal Socios Aclaraciones automaticas/Facturación/Factura pendiente de pago/Pago Facturas Mercancia Consultar estatus de factura pendiente de pago',
	'/S-Portal de Servicios TI (Proactivanet)',
	'/S-Portal de Servicios TI (Proactivanet)/Acceso a proactivanet',
	'/S-Portal de Servicios TI (Proactivanet)/Asignación, baja o modificación de licencia de técnico',
	'/S-Portal de Servicios TI (Proactivanet)/Creación de nuevas categorías',
	'/S-Portal de Servicios TI (Proactivanet)/Generación de reportes de volumetría en Proactivanet',
	'/S-Portal de Servicios TI (Proactivanet)/Modificación de categorías creadas',
	'/S-Portal de Servicios TI (Proactivanet)/Permisos de Visibilidad a grupos resolutores',
	'/S-Portal de Servicios TI (Proactivanet)/Problemas de accesibilidad o error en Proactivanet',
	'/S-Ampliacion Punto de Venta/Aplicativo/Ampliación de importe de Forma de Pago por Límite Excedido City Club',
	'/S-Ampliacion Punto de Venta/Aplicativo/Ampliación de importe de Forma de Pago por Límite Excedido Tienda',
	'/S-Ampliacion Punto de Venta/Aplicativo/Ampliación de importe por límite excedido - Otras operaciones (Devolución, Cambio y Cancelación)',
	'/S-Proyectos Infraestructura/Falla de comunicación/Falla en bascula',
	'/S-Proyectos Infraestructura/Falla de comunicación/Falla en biometrico',
	'/S-Proyectos Infraestructura/Falla de comunicación/Falla en impresora',
	'/S-Proyectos Infraestructura/Falla de comunicación/Falla en linea de caja',
	'/S-Proyectos Infraestructura/Falla de comunicación/Falla en PCs',
	'/S-Proyectos Infraestructura/Falla de comunicación/Falla en verificador',
	'/S-Proyectos Infraestructura/Falla de comunicación/Falla en WiFi',
	'/S-Proyectos Infraestructura/Solicitud de cambio/Infraestructura',
	'/S-Proyectos Infraestructura/Solicitud de cambio/Telecomunicaciones',
	'/Soria/Punto de Venta/Precios',
	'/Soria/Punto de Venta/Promociones-Empate de Catálogos'
)
AND TipoRelacion <> 'Dependiente'

AND ISNULL(t.Estado, N'') <> N'Rechazada'

AND ISNULL(t.FirmaSolucion, N'') <> N'Desk, Smart'

--AND Estado <> 'Rechazada'

--AND FirmaSolucion <> 'Desk, Smart'
GO
/* ----------------------------------------------------------------------
   2) Vista base con campos calculados para las 3 salidas.
      Importante: Slot se toma directamente de dbo.vw_Tickets.Slot.
   ---------------------------------------------------------------------- */
CREATE   VIEW [dbo].[vw_TicketsSlotsBase]
AS
SELECT
    t.CodigoTicket,
    t.FechaRegistro,
    Slot = t.Slot,
    CategoriaV2   = dbo.fn_NormalizaCategoria(t.Categoria),
    C1            = dbo.fn_CategoriaC1(t.Categoria),
    C1C2          = dbo.fn_CategoriaC1C2(t.Categoria),
    Aplica        = CONVERT(NVARCHAR(2), N'Si'),
    TipoRelacion  = ISNULL(NULLIF(LTRIM(RTRIM(t.TipoRelacion)), N''), N'Sin tipo relacion'),
    TipoTicket    = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo'),
    t.Estado,
    t.Subestado,
    t.Grupo,
    t.TecnicoSegundaLinea,
	t.FirmaSolucion,
    t.Tienda,
    t.FechaUltimaCargaDW
FROM dbo.vw_Tickets AS t
WHERE t.FechaRegistro IS NOT NULL
  AND t.Slot IS NOT NULL
  
  AND NOT (
    t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes')
    AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart'

	AND Estado <> 'Rechazada'
);
GO
/* ----------------------------------------------------------------------
   3) Hoja TBSlotCAT: SLOT + Categoria V2 + Aplica + Tipo relacion.
   ---------------------------------------------------------------------- */
CREATE   VIEW dbo.vw_TBSlotCAT
AS
SELECT
    b.Slot,
    [Categoria V2] = b.CategoriaV2,
    b.Aplica,
    [Tipo relación] = b.TipoRelacion,
    [Incidencia] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END), 0),
    [Petición de Servicio] = NULLIF(SUM(CASE WHEN b.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END), 0),
    [SorIA Peticiones] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END), 0),
    [SorIA Incidentes] = NULLIF(SUM(CASE WHEN b.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END), 0),
    [Total general] = COUNT_BIG(*)
FROM dbo.vw_TicketsSlotsBase AS b
GROUP BY
    b.Slot,
    b.CategoriaV2,
    b.Aplica,
    b.TipoRelacion;
GO
