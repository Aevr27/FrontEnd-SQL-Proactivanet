# Tableros HTML — SLA, Productividad, Backlog y demás pestañas

Tableros web para consultar información de tickets de Proactivanet desde SQL Server. Funcionan en **IIS con ASP.NET** y no requieren Python en el servidor.

> Este documento describe lo que hace el **código de este repositorio** (rama `claude-branch`). Lo que depende de cada servidor —qué versión está copiada, qué trae su `Web.config`, si los procedimientos existen en la base, cada cuánto corre el ETL— se indica como tal y hay que comprobarlo en el propio servidor.

## 1. Arquitectura

Una sola página, `dashboard.html`, con una barra lateral de pestañas (registro `MODULOS` en `dashboard.js`):

| Pestaña | Dónde vive | Cómo se monta |
|---|---|---|
| SLA y productividad | `dashboard.html` / `dashboard.js` | propia de la página |
| Backlog | `backlog/` | `moduloEmbebido()`: se trae su HTML, su hoja y su script la primera vez que se abre |
| Experiencia | `experiencia/` | `moduloEmbebido()` |
| Efectividad de iniciativas | `efectividad/` | `moduloEmbebido()`; enseña el cálculo diario de la base, no lo recalcula (ver «Objetos que vienen de fuera» en §4) |
| Calidad de información › QA | `qa/` | `moduloEmbebido()` |
| Calidad de información › QARE | `qare/` | `moduloEmbebido()` |
| Calidad de información › Técnicos | `tecnicos/` | `moduloEmbebido()`; independiente de QARE: lee `handlers/tecnicos.ashx` (los cuatro `usp_QARE_*` del prototipo de Daniela; contrato en `App_Code/TecnicosContrato.cs`). Mismos filtros que QARE (fechas, Servicio / C1, Grupos, Líderes); los cuatro SP los aplican con `sql/48_tecnicos_filtros_org.sql` (propuesta, sin aplicar: hasta entonces, elegir un filtro deja cada bloque con el aviso de que falta) |
| Calidad de información › Reasignaciones | `reasignaciones/` | `moduloEmbebido()`; lee `handlers/reasignaciones.ashx` (`usp_TicketEscalamiento_QA`, una llamada por periodo, guardada en memoria hasta la siguiente carga de tickets o `Experiencia.CacheMinutos`; «Actualizar» la salta) y, al abrir un ticket, `handlers/reasignaciones_detalle.ashx` (`usp_TicketEscalamiento_Detalle`). Servicio / C1, Grupos y Líderes se aplican en C# sobre las filas del procedimiento, y de esas mismas filas salen los tres KPI (reasignados, con retorno de grupo = `Regresos` ≥ 1, y reasignados fuera SLA sobre los reasignados con SLA evaluable), Top 10 (por número de tickets reasignados) y distribución (`App_Code/ReasignacionesContrato.cs`). Solo cuentan tickets con historial completo; los que no lo tienen no son «0 cambios» |
| Servicios › Vista general de servicios | `concentracion/` | `moduloEmbebido()`, independiente de Análisis de servicios (ver §2bis) |
| Servicios › Análisis de servicios | `analisis/` | `moduloEmbebido()` |
| Observabilidad › Observabilidad | `assets/Tablero_Experiencia.html` | `<iframe>` (ver §2.4) |
| Observabilidad › Orquestación | `orquestacion/` | `moduloEmbebido()` |
| Call Center | `dashboard.html` / `dashboard.js` | comparte la barra de filtros de SLA (`adoptarControlesSla`) |
| Incidentes | `incidentes/` | `moduloEmbebido()`, detrás de `IncidentesHabilitado` (ver §3bis) |
| Productividad | `productividad/` | `moduloEmbebido()`, detrás de `ProductividadHabilitado` (ver §3ter) |

Incidentes y Productividad arrancan ocultas: la entrada aparece cuando `handlers/incidentes_sesion.ashx` o `handlers/productividad_sesion.ashx` confirma un rol. Ocultarla es solo comodidad visual; cada handler exige su rol.

**Observabilidad**, **Calidad de información** y **Servicios** (Vista general de servicios + Análisis de servicios) son entradas de grupo (`GRUPOS` en `dashboard.js`): la barra muestra una sola entrada y un selector interno (`.subnav`) cambia entre sus módulos (dos, o cuatro en Calidad: QA, QARE, Técnicos y Reasignaciones), que siguen siendo los mismos de `MODULOS`. Los hashes de siempre siguen valiendo (`#tablero`, `#orquestacion`, `#qa`, `#qare`, `#tecnicos`, `#reasignaciones`, `#analisis`, `#concentracion`); `#observabilidad`, `#calidad` y `#servicios` abren el último módulo visto del grupo (el primero, la primera vez).

La entrada **Iniciativas** es un enlace a `admin/iniciativas.html`, no una pestaña; se ve para toda cuenta Windows autenticada (`handlers/admin_sesion.ashx` dice `"registro": true`). Dentro, el registro es de todos; **Solicitar una iniciativa** y **Solicitudes** (las propias) son de ADM, MOD y de los Product Owner / Service Owner vigentes (dueño de una fila vigente de `dbo.CatCategoriaDueno` **o** `dbo.CatPersona.Rol` = Product Owner / Service Owner, con la cuenta resuelta a una sola persona vigente por correo; Director no califica por rol; regla aditiva, ADM/MOD igual); **Administración** sigue siendo de ADM/MOD. La autorización real está en el servidor (`App_Code/AccesoIniciativas.cs` y `App_Code/AccesoAdmin.cs`); el interruptor `INICIATIVAS_ABIERTAS` ya no decide el acceso.

**RCA de los Problem** (`sql/66`, aplicada en QA 2026-12-10 según el usuario): «¿Cuenta con RCA?» (Sí / No) y un motivo opcional con No, en `dbo.Problem.RCA` / `RCA_Explicacion`. Solo PRB. Se pide al aprobar una Nueva solicitud y en Crear de Administración (en la misma transacción que el alta), y ADM lo corrige en el detalle de un Problem no `Cerrado` (`handlers/admin_iniciativas_rca.ashx`). El procedimiento `adm.usp_Problem_GuardarRca` revalida tipo, estado y protege el Codigo en `adm.IniciativaProtegida`. En una base sin `sql/66` el sitio no lo ofrece. Lógica: `App_Code/RcaProblem.cs`, `admin/rca-problem.js`; pruebas `tools/tests/ProblemRca*` y `RcaProblemSmoke.js`.

**Cargador de GLPI** (`glpi/index.html`, sin enlace en la barra): herramienta **de prueba** para subir catálogos a una instancia de GLPI (`handlers/glpi_catalogos.ashx`, `App_Code/GlpiCarga.cs`, `App_Code/GlpiApi.cs`). Entra el ADM global o quien tenga `GLPI.OPERADOR`; con `GlpiApiUrl` vacía todas sus rutas responden 404. Simula antes de cargar y solo admite una operación a la vez.

Cada carpeta de módulo sigue funcionando también como página suelta (`backlog/backlog.html`, `experiencia/experiencia.html`, ...).

### Velocidad de carga y ajustes visuales

- **Respuestas comprimidas:** las consultas mandan su JSON con gzip si el navegador lo acepta (`CompresionRespuesta.EscribirJson`; menos de 1 KB va sin comprimir). Un handler nuevo que escriba su propio JSON debe usarlo también. Referencia: el respaldo de Experiencia (`experiencia.mock.json`) baja de 1.64 MB a 0.27 MB. El tiempo ganado en la VM no está medido.
- **Montaje de pestañas:** `moduloEmbebido()` pide hoja, HTML y script a la vez y los revalida en cada carga de la página (304 si no cambiaron); un despliegue nuevo se ve sin forzar la recarga.
- **Experiencia:** las tablas de los paneles tienen su propio desplazamiento horizontal; en ventanas angostas no ensanchan la página.
- **SLA › Personas con más tickets resueltos:** usa el mismo rango de fechas que el resto del tablero (o el SLOT) y lo escribe en su propio renglón, arriba del total. No lo mueven Técnicos ni los filtros por clic.

### Agregar un handler o una pestaña

- **Handler de consulta JSON:** una clase que hereda `ManejadorConsulta` (`App_Code/ManejadoresJson.cs`) y define `Origen` (la categoría en la bitácora) y `Atender`. `SoloGet` si solo lee; `TipoSolicitudInvalida` para que una excepción propia salga como 400. Cualquier otra falla sale como 500 `{error, tipo}` con el mensaje saneado y el detalle en la bitácora (§7). Si exige rol, sobrescribe `ProcessRequest` con la compuerta primero y luego `base.ProcessRequest`.
- **Handler de administración:** hereda `ManejadorAdmin` (`Error(context, estado, mensaje, tipo)`). La primera línea de `ProcessRequest` es la compuerta (`AccesoAdmin.Exigir*` / `AccesoIniciativas.Exigir*`); para todo lo que no es GET/HEAD esa compuerta también exige mismo origen.
- **Incidentes y Productividad** tienen su propio contrato (`IncidentesHttp`, `ProductividadHttp`): un handler nuevo de esos módulos sigue el del módulo.
- **Pestaña:** carpeta `<modulo>/` con su html, css y js; `moduloEmbebido({ nombre, base, id, pagina, hoja, guion, alVolver, refresco })` en `dashboard.js`, su entrada en `MODULOS` y su botón en la barra de `dashboard.html`. El script publica `window.Tablero<Modulo>Modulo`. `tools/tests/BarraLateralSmoke.js` cuenta las entradas de la barra.
- **Restricciones:** `App_Code` se compila en el servidor con C# 5, todo en un solo ensamblado: un error de compilación en cualquier archivo tumba todo el sitio. Los literales no ASCII van como `\uXXXX` (`tools/tests/LiteralesAsciiSmoke.cs`).

### Componentes

- **`handlers/*.ashx` + `App_Code/`** — API ASP.NET/C# consumida por los tableros (`dashboard.js` pide a `handlers/`).
- **`assets/`** — piezas compartidas (`datos-info.js`, `escape.js`, `desplegable.js`, `mock-data.js`, ...) y `assets/vendor/chart.umd.min.js`.
- **`Web.config.ejemplo`** — plantilla de configuración de IIS y conexión a SQL Server.
- **`sql/`** — las migraciones numeradas del sitio con su `_rollback`, los diagnósticos de solo lectura (`sql/diag/`) y las correcciones sueltas (`sql/fixes/`); ver §4. Los scripts base (`04_dashboard_sla.sql`, `07_correo_backlog.sql`, `08_ids_proactivanet.sql`, `16_cruce_llamadas_tickets.sql`, ...) **no están en este repositorio**: viven en el de integración (Integracion_SQL-Proactivanet).

Recorrido de una petición: el módulo de la pestaña pide a su `handlers/<nombre>.ashx`; el handler revisa el acceso, lee parámetros y traduce errores; la lectura vive en `App_Code/*Queries.cs` y las reglas puras (validación, orden, periodos) en `App_Code/*Contrato.cs`, que se prueban sin IIS ni base. La cadena de conexión sale siempre de `ConnectionStringProvider`. Los errores salen como `{error, tipo}` sin datos del servidor (`DashboardHandler.MensajeSeguro`). Hay tres envolturas de respuesta: `DashboardHandler` (500 genérico), `IncidentesHttp` y `ProductividadHttp` (con sus propios códigos de negocio).

IIS compila `App_Code/` automáticamente durante la primera solicitud. No hay un proyecto de Visual Studio ni es necesario ejecutar `dotnet build`.

## 2. Dashboard de SLA y productividad

La pestaña de SLA contiene:

- filtros por fecha (inicio, fin, rango rápido y «Últimos SLOTs»);
- filtros por grupo, técnico y servicio (selección múltiple; sin selección se incluyen todos). Servicio usa el catálogo `dbo.CatServicioCorreo` y se oculta si el catálogo no llega;
- interruptor **Todos / Sin proveedores**;
- tarjetas KPI;
- cumplimiento de SLA por líder y grupo (tabla plegada);
- entra vs sale y productividad por técnico;
- cumplimiento de SLA en el tiempo, dónde se pierde el SLA, prioridad de lo resuelto;
- reabiertos por grupo y en el tiempo;
- personas con más tickets resueltos.

El rango mide **lo resuelto** en el periodo (fecha de solución; los «creados» van por fecha de registro).

### Filtros de fecha

Rango libre o accesos rápidos: **7 días** y **Año** en SLA; **7 días** y **Mes** en el Call Center. El stepper **Últimos SLOTs** (0 a 12) reescribe el rango a bloques de 30 días; 0 lo apaga.

**Limpiar** quita Grupos, Técnicos, Servicio, Campañas y «Sin proveedores», apaga el SLOT, quita los filtros por clic en las gráficas, vuelve al mes en curso y vuelve a pedir los datos al servidor (vacía la caché de 60 s de los agregados de SLA). El botón lo dice en su texto emergente.

### KPIs y gráficos

Sin filtros por clic, los KPIs salen del servidor: resueltos, creados, tiempo de 1ª respuesta, cumplimiento SLA, vencidos SLA, horas de resolución (mediana y 90 %), reabiertos, automatizado, técnicos activos y reasignaciones promedio.

Al hacer clic en una barra o rebanada (prioridad, SLA) se activa un **filtro por clic**: las gráficas y los KPIs se recalculan sobre las filas de detalle cargadas. El pie de «Resueltos (filtrado)» dice qué filtro por clic está puesto (por ejemplo `por clic: Prioridad: Alta · 120 de 900 cargados`); otro clic en la misma barra lo quita.

El interruptor **Todos / Sin proveedores** saca de toda la pestaña de SLA —KPIs, tendencia, productividad, distribución, detalle y la tabla por líder y grupo— los grupos de proveedor: los que, sin espacios a la izquierda, empiezan por `Proveedor` (sin distinguir mayúsculas). «Vendor Managment» no entra en la regla y se queda. El grupo excluido sale del numerador y del denominador del SLA. La regla vive solo en `DashboardQueries.GrupoProveedor` (`App_Code/DashboardQueries.cs`); viaja como `?proveedores=excluir` y «Todos» no manda nada, así que da exactamente los números de siempre. No toca la base de datos: la tabla por líder y grupo filtra en `sla_lider_grupo.ashx` las filas que devuelve `dbo.usp_Dash_SlaLiderGrupo`. En el Call Center el interruptor se retira, igual que Grupos.

Los gráficos usan Chart.js servido **localmente** desde `assets/vendor/chart.umd.min.js` (no hace falta salida a internet).

### Call Center y carga combinada

Es su **propia pestaña** (Call Center), con la misma barra de filtros que SLA: Grupos, Servicio, el SLOT y «Sin proveedores» se retiran y aparece Campañas.

- **Call Center** — tarjetas y gráficos de llamadas, servidos por `llamadas.ashx`. El filtro de grupo no se aplica: una llamada no tiene grupo resolutor. El de técnico solo acota «Atención por agente»: el handler traduce el nombre a extensiones con `dbo.CatAgenteTecnico` (y `dbo.CatAgenteTecnicoAlias` para nombres viejos) y descarta las filas del resto. Los procedimientos no cambian.
- **Carga combinada** — tickets y llamadas por técnico en la misma fila, servido por `carga_combinada.ashx`. Solo incluye a los técnicos con extensión telefónica registrada en `dbo.CatAgenteTecnico`; el filtro de técnico lo acota. Los tickets se cuentan por fecha de firma de solución y las llamadas únicamente si fueron contestadas.

Ambos bloques requieren que se hayan ejecutado `14_llamadas_callcenter.sql`, `15_dashboard_llamadas.sql` (en `sql/`) y `16_cruce_llamadas_tickets.sql` (repo Integracion_SQL, rama `feature/tablero-sla-productividad`). El filtro de técnico no necesita ningún script nuevo: usa los catálogos que ya crea el 16. Si faltan, el resto del tablero sigue funcionando y el bloque de carga combinada se desactiva indicando el motivo.

### 2.4. Origen y frescura de los datos

Lo que hace el código; si un handler responde o no, y la fecha que muestra, depende del servidor.

| Pestaña | Origen | Qué fecha muestra |
|---|---|---|
| SLA, Call Center | `handlers/*.ashx` contra SQL en cada carga (los agregados de SLA se reutilizan hasta 60 s en el navegador; «Limpiar» los descarta) | «Última actualización»: sello del ETL que manda el servidor en `kpis.meta` |
| Backlog | `handlers/backlog_*.ashx` | «Última actualización»: la fecha de corte con la que respondió el servidor (un corte, sin periodo) |
| Experiencia | `handlers/experiencia.ashx`; **si no responde**, `experiencia/data/experiencia.mock.json` (corte guardado a mano) | En vivo: sello y periodo del servidor. Respaldo: aviso «Datos de respaldo, no en vivo» arriba y la pastilla dice «Datos de respaldo, no en vivo · Corte: dd/mm/aaaa» con la fecha guardada en el propio archivo |
| Efectividad | `handlers/efectividad.ashx`: el último cálculo por lotes (`dbo.ExpEfectividadCorrida`) | la fecha de ese cálculo, no la del ETL |
| QA, QARE, Técnicos, Reasignaciones | `handlers/qa.ashx`, `handlers/qare.ashx`, `handlers/tecnicos.ashx`, `handlers/reasignaciones.ashx` | sello (y periodo) de `dataInfo` |
| Incidentes | `handlers/incidentes_*.ashx`: lo capturado (`inc.*`) y el Excel (`crit.Incidente`), sin caché | no muestra sello del ETL: no sale de él |
| Productividad | `handlers/productividad_kpis.ashx`, calculado al consultar | el periodo consultado |
| Análisis de servicios | `handlers/analisis.ashx` | no muestra sello de frescura |
| Vista general de servicios | `handlers/concentracion.ashx` (filas de ticket de `dbo.vw_ServicioTickets` del periodo; caché de 5 min por mes —o por rango de Slots— y día; cabecera `Server-Timing`) | «Última actualización»: sello del ETL (`dbo.EtlLog`); «Periodo»: las fechas del Slot o del mes, calculadas en el servidor |
| Orquestación | `handlers/orquestacion.ashx` (vistas del `sql/77_tablero_orquestacion.sql` sobre el esquema `orq` del 76) | «Carga del Excel»: `FechaFin` de la última `orq.CargaLote` aplicada |
| Tablero (Observabilidad) | `assets/Tablero_Experiencia.html`, un archivo **generado** (TableroExperiencia_v3.7.exe) con los datos dentro; no consulta SQL | «Instantánea generada el dd/mm/aaaa · no se actualiza en vivo» en la cabecera de cada panel, copiada del pie «Generado el ...» que pone el generador. Si el archivo no trae esa fecha, no se muestra ninguna |

Además:

- `observabilidad/` es página suelta, **sin enlace** desde la navegación. Lee `data/*.mock.json` (el JSON que traía el monolito) y su pie es texto fijo. No son datos en vivo. `orquestacion/` ya es pestaña y lee la base.
- `MOCK_DATA` (`assets/js/mock-data.js`) debe ser `false` en el repositorio. Con `true` (solo pruebas locales) SLA, Call Center y Backlog usan datos simulados y la pastilla lo dice («Datos simulados (MOCK_DATA), no reales»).
- Ninguna fecha de frescura se calcula en el navegador: si el servidor o el archivo no la traen, la pastilla queda vacía. La única hora del navegador es «Consultado: …» (ver abajo), que dice cuándo se consultó el servidor, no de cuándo son los datos.

#### Refresco automático

- **Intervalo:** `RefrescoAuto.INTERVALO_DATOS` en `assets/js/refresco-auto.js` (5 min). Es el único sitio donde se cambia. Las listas de Solicitudes en Admin siguen con `RefrescoAuto.INTERVALO` (2 min).
- **Qué se refresca:** solo la pestaña a la vista. En el tablero: SLA y Call Center (una sola carga), Backlog, QARE, QA, Técnicos, Reasignaciones (en pausa con el detalle de un ticket abierto), Experiencia, Efectividad, Orquestación, Vista general de servicios e Incidentes, con un único temporizador (`dashboard.js`, sección 4ter; cada módulo publica su `refrescar()` y el router lo conoce por `refrescoDe()`). En Admin: el registro de Iniciativas (`VistaRegistro.refrescarFondo`), solo con la lista a la vista y sin detalle abierto. No se refrescan Análisis (se calcula con el botón Analizar sobre el servicio elegido, con una descarga grande que procesa un Worker, y su hoja «Reglas» tiene cambios de prueba sin guardar) ni Observabilidad (instantánea generada, no consulta SQL) ni Productividad (sus KPIs pueden tardar hasta 120 s: solo se piden a mano).
- **Montaje:** cada pestaña se sigue montando la primera vez que se abre, no al cargar la página. Montarlas todas al arrancar no habilitaba el refresco (lo que faltaba era la carga en modo «fondo» de cada módulo) y sumaría al inicio el HTML, el script y la consulta de cada una —Experiencia y la segunda fase de QA son las más pesadas— además de gráficas medidas en cero dentro de un contenedor oculto. Una pestaña ya montada que no se está viendo no pide nada; al volver a ella, si sus datos ya pasaron el intervalo, se refresca en ese momento y sin volver a montarse.
- **Cómo:** la misma carga del botón, en modo «fondo». Se conservan los filtros, la selección por clic y lo que se está escribiendo. No se refresca con la pestaña del navegador oculta (al volver, si ya pasó el intervalo, refresca una vez), con un campo con el foco ni con un desplegable abierto. Nunca hay dos peticiones encimadas.
- **Por módulo:**
  - *QA:* resumen y distribución por estado sin «Calculando…»; el Top 10 por grupo y técnico (que siempre es la vista por omisión) también se refresca: con la vista por omisión sale de la misma petición, con otro rango o filtros es una petición más. Si el detalle está abierto se vuelve a pedir con sus filtros y su página. Pasa por la caché de `qa.ashx` (5 min el resumen, 2 min el detalle), así que un dato nuevo puede tardar hasta ese tiempo más.
  - *Experiencia:* vuelve a pedir `experiencia.ashx` (nunca el respaldo) y repinta con `renderAll()`, como al cambiar un filtro. Se conservan Director / PO / Manager / SO, «Ver por», tipo de registro, la selección de las gráficas, las casillas del Histórico, la tarjeta elegida, el panel a la vista y las filas desplegadas de los árboles (por nombre). Con un modal abierto no se refresca. Si la carga inicial cayó al respaldo y el refresco trae datos en vivo, el aviso de respaldo se quita. `experiencia.ashx` no tiene caché en el servidor: cada refresco es la consulta completa. Los automatizados de SLA del modo a la vista (`experiencia_automatizados.ashx`: una llamada con todos los periodos, repartida por dueño; misma caché de 5 min que `kpis.ashx`) se vuelven a pedir sin pasar por «cargando». Cambiar Director / PO / Manager / SO no los pide: se filtran en el navegador. Los de TI a TI (`experiencia_ti.ashx`, del botón «TI a TI»; ver `experiencia/INSTALAR_TI_A_TI.md`) también se vuelven a pedir, y hasta que llegan el botón resta con los anteriores. La tarjeta «Tickets atendidos por Soria» (`experiencia_soria.ashx`, primer result set de `dbo.usp_Soria_KPIs` del SLOT 0 o del mes actual; sin filtros de dueño) también se vuelve a pedir sin pasar por «cargando».
  - *Efectividad:* una petición; se conservan filtros, búsqueda, orden, hoja y motivos desplegados. Con la boleta abierta no se refresca. Su dato cambia cuando corre el cálculo por lotes (`dbo.ExpEfectividadCorrida`); entre corridas el refresco trae lo mismo.
  - *Orquestación:* una petición; se conservan filtros, direcciones desplegadas, indicador del histórico y la lista de jobs. La lista (`?detalle=1`) solo se vuelve a pedir si llegó otra carga del Excel (`orq.CargaLote`). Su dato cambia con esa carga, no con el ETL de tickets.
- **«Actualizar»:** cada una de esas pestañas tiene el botón. Pide en ese momento y queda deshabilitado mientras la petición está en vuelo.
- **«Consultado: dd/mm/aaaa · hh:mm»:** renglón aparte en la pastilla (o junto al título en Admin). Solo avanza con una respuesta correcta. Si un refresco falla, los datos anteriores se quedan y se agrega «⚠ No se pudo actualizar (hh:mm); se muestran los datos anteriores».
- **Límites de origen:** el refresco solo trae lo que ya está en SQL. SLA y Call Center pasan además por la caché del servidor (`DashboardQueries.SegundosCache`, 300 s), así que un cambio puede tardar hasta unos 5 min más. Backlog es una foto diaria (`dbo.CorreoBacklogSnapshot`): si se está viendo el último corte y llega uno nuevo, el refresco cambia a ese corte. El registro de Iniciativas lee `dbo.Problem` sin caché: un PRB editado en Proactivanet aparece cuando el ETL del repositorio de integración lo carga. Este repositorio no cambia la programación del ETL.

## 2bis. Vista general de servicios

Primer módulo de la entrada **Servicios** de la barra lateral, junto a **Análisis de servicios**. Se llamó «Concentración de tickets» hasta el 2026-11-09; la carpeta (`concentracion/`), el handler (`concentracion.ashx`), el contenedor y el hash (`#concentracion`) conservan ese nombre para no romper enlaces. Es una vista **global**: carga sola al abrirse, sin elegir servicio, y no lee, cambia ni comparte nada con Análisis de servicios, que sigue esperando a que se elija un servicio y se pulse Analizar.

### Filtros

| Filtro | Qué hace |
|---|---|
| **Periodo por: Slot / Mes** | Uno a la vez; el botón elegido muestra su control y oculta el otro. Nunca se combinan (la intersección de una ventana rodante y un mes calendario sería parcial y ambigua). |
| **Slot** (0–12, 0 por omisión) | La columna `Slot` de `dbo.vw_Tickets`, sin cambiar su cálculo: **Slot k = hoy−(30k+29) … hoy−30k**, 30 días con hoy dentro del Slot 0 (comprobado contra QA el 2026-11-09). No es el SLOT del stepper de SLA (cuenta desde ayer y el 0 mide 31 días). |
| **Mes** | Mes calendario por `FechaRegistro`: el mes en curso (hasta hoy) y los 12 anteriores, el mismo alcance que los Slots. |
| **Service Owner** (varios) | El SO de la **categoría** del ticket según `dbo.CatCategoriaDueno`: el de su C1&C2 exacto o, si no está capturado, el de su C1 (`App_Code/DirectorioOrganizacional.cs`, la única resolución de dueños del sitio, la misma de Experiencia; llaves `fn_CategoriaC1` / `fn_CategoriaC1C2` de la categoría). Los tickets sin SO resuelto se eligen como «(Sin Service Owner)». No se usa `dbo.CatServiceOwner` (la tabla de las vistas viejas de slots). |
| **Grupo** (varios) | `Grupo` del ticket (el grupo asignado). |

Varios valores de un filtro = cualquiera de ellos; filtros distintos = todos a la vez. Los filtros se aplican a las **cuatro** gráficas (en la comparación, a los dos periodos). Bajo los controles, una línea dice lo aplicado (periodo con sus fechas reales, SO, Grupo y «N de M tickets del periodo»). Las listas de SO y Grupo salen de los tickets del periodo, con su conteo; lo elegido que ya no aparece se conserva con 0. **Limpiar** vuelve al estado de arranque: Slot 0 (también desde Mes), sin meses, SO ni Grupo; si ya está así, no vuelve a pedir. «Actualizar» y el refresco automático piden con los mismos filtros y no los reinician.

### Gráficas

| Gráfica | Qué pinta |
|---|---|
| Concentración de tickets por servicio (Pareto, a todo el ancho) | Top 10 por **código de servicio** (`CatServicioCorreo.Servicio`, rotulado con su `Descripcion`; PU y WMS son una barra cada uno), % acumulado en línea y referencia 80 % punteada |
| Tickets generados por día (debajo del Pareto, a todo el ancho; 2026-11-25) | Una línea por cada uno de los **3 primeros servicios del Pareto** ya filtrado (mismo código, orden y desempate), con el conteo **diario** (no acumulado) de tickets distintos por `FechaRegistroDia`; cada día de los rangos del periodo, con 0 donde el servicio no tuvo tickets (con meses no seguidos, los meses de en medio no se rellenan). Colores: azul cielo `rgb(54, 162, 235)` (el de las barras, sin transparencia), verde `#4CAF50` y rojo `#ff4646`, en el orden del Pareto. Tooltip: fecha, los tres y su suma (`TicketsTotalDia`, solo de las líneas pintadas). **Selector propio** «Servicios (hasta 3)»: solo afecta a esta gráfica (`?servicios=COD|COD`); sin elegir dice «Top 3 por volumen» (no hay «Todos»); con 3 elegidos las demás opciones se deshabilitan y el servidor rechaza más de 3 (400); las líneas siguen el orden de la elección (el color va con el servicio, no con el ranking); un elegido sin tickets con los filtros sale en 0; **Limpiar** lo vuelve al Top 3 |
| Tickets por categoría (abajo, izquierda) | Top 15 en barras horizontales; el eje muestra los dos últimos niveles de la ruta en dos líneas y el tooltip la ruta completa |
| Tickets por grupo (abajo, derecha) | Top 15 en barras horizontales |
| Servicios con mayor cambio de tickets (abajo, a todo el ancho; 2026-11-18) | Top 5 que más subieron (rojo `#ff4646`, el de «SLA vencidos») y Top 5 que más bajaron (verde `#4CAF50`, el de «Dentro SLA»; los mismos de las barras de SLA) contra el periodo anterior, barras horizontales divergentes desde 0 con eje simétrico y la diferencia con signo |

### Comparación con el periodo anterior

- **Qué se compara:** por **código de servicio** (como el Pareto: un servicio que cambia de rama de categoría sigue siendo una sola entrada), tickets distintos del periodo actual contra los del periodo anterior, con **los mismos filtros** de Service Owner (mismo catálogo de dueños) y Grupo en los dos. Diferencia = actual − anterior; las de 0 no salen. A igual diferencia, por código. No usa `dbo.usp_DashboardServicios_Comparativo` (agrupa por rama y no filtra por SO ni Grupo; ver `sql/diag/ADM_DIAG_usp_DashboardServicios_Comparativo.sql`).
- **Periodo anterior** (`ConcentracionContrato.PeriodoAnterior`, misma duración, pegado al actual, con el hoy de México):
  - Slot N (acumulado, 30·(N+1) días): los 30·(N+1) días anteriores a su inicio.
  - Mes cerrado: el mes anterior completo. Mes en curso (del 1 a hoy): los mismos días del mes anterior, acotados a su último día.
  - Varios meses: cada mes se corre hacia atrás tantos meses como abarca la selección (del más viejo al más reciente). Seguidos → los mismos meses justo antes; no seguidos → el mismo patrón, nunca un rango continuo.
- **Historia insuficiente:** el periodo anterior se lee por `FechaRegistro` y se exige que **cada día** tenga al menos un ticket (la misma cobertura de la pestaña, sobre todos los tickets y antes de filtros). Nunca se compara contra un periodo a medias ni se recorta solo el anterior.
- **Ventana máxima comparable** (2026-11-18, `ConcentracionContrato.VentanaComparable`): si el anterior pedido no está completo y la selección es continua (Slot, o meses seguidos), se comparan dos ventanas de **L días**, iguales, pegadas y sin solape, que terminan en el fin del periodo elegido. La historia continua empieza el día siguiente al último día **sin ningún ticket** (hoy no cuenta; los días bajos, como los feriados, no son hueco); con T días cubiertos hasta el fin, `L = floor(min(lo pedido, floor(T/2)) / 7) · 7` (semanas completas: los dos lados con los mismos días de la semana). Se parten de las filas ya leídas (sin otra consulta), con los mismos filtros y la misma cuenta. La gráfica muestra un aviso ámbar con lo pedido, desde cuándo hay historia y las dos ventanas; las otras tres gráficas siguen con el periodo completo. `cambios.ventana` trae lo pedido (`solicitado`) y `actual`/`anterior` lo comparado.
  - Sin ventana posible: `historiaInsuficiente` con `motivo` — `ventanaMinima` (L < 28 días) o `noConsecutivos` (meses con hueco: una ventana continua metería meses no elegidos).
  - En QA al 2026-11-18: Slots 0–4 comparan su periodo completo; Slots 5–12 y los 13 meses comparan 175 días (28/05/2026–18/11/2026 contra 04/12/2025–27/05/2026); solo Dic 2025 no alcanza (14 días).
- **Errores:** si no se puede leer el periodo anterior, `cambios.estado = error` y `errores.cambios`; las otras tres gráficas siguen.
- **Costo:** una lectura más por petición para el periodo anterior, con la misma caché de 5 min (en modo Mes, un mes completo comparte la llave de la pestaña).
- **Por qué no la USP** (2026-11-18): se comparó contra `dbo.usp_DashboardServicios_Comparativo` en la rama `experiment/servicios-usp` (réplica en LocalDB, no QA). C# fue más rápido en frío en los cinco casos y leyó 2–4 veces menos páginas: la USP vuelve a leer el periodo actual, que la pestaña ya tiene en memoria, y no cubre Service Owner, Grupo, varios meses ni la historia. La USP no se usa ni se modificó.

#### Limitaciones conocidas de la comparación

- **Días sin tickets vs. carga faltante.** La historia se da por completa solo si cada día tiene al menos un ticket en `vw_ServicioTickets` (todos los servicios y grupos, antes de filtros). Con los datos no se puede distinguir un día real sin tickets de un día que el ETL no cargó; los dos cuentan como hueco. Verificado en QA (`sql/diag/DIAG_Concentracion_CoberturaDiaria.sql`, 2026-11-18): la historia continua empieza el **2025-12-01**; desde entonces los 352 días tienen tickets (~423/día, 16–24 horas con registros cada día) y ningún día en cero; antes solo hay diez tickets sueltos (uno por día, del 2025-08-19 al 2025-11-28) que no son historia. Los días bajos son feriados reales (1 de enero: 80; 25 de diciembre: 135), por eso solo un cero es hueco.
- **Hoy va a medias.** Slot 0 y el mes en curso incluyen el día de hoy, incompleto, contra días completos del periodo anterior. En Slot 0 el actual cuenta de menos hasta ~1/30 del volumen del periodo (≈3 %) al empezar el día; en el mes en curso el efecto es mayor al principio del mes (el día 1 es un día parcial contra uno completo). Inclina las diferencias pequeñas hacia «reducción». Es la regla aprobada (la misma de la pestaña); excluir hoy en los dos lados sería un cambio de comportamiento aparte.
- **Slot anterior por fechas.** El actual se lee por la columna `Slot` y el anterior por `FechaRegistro`. Son el mismo corte porque `vw_Tickets` calcula `Slot = FLOOR(DATEDIFF(DAY, FechaRegistro, DATEADD(HOUR, -6, SYSUTCDATETIME())) / 30.0)`: los rangos de los Slots 0–10 coinciden con los de QA (2026-11-09, `ConcentracionContratoSmoke`). El texto de `vw_Tickets` usado para comprobarlo es el recuperado, no idéntico byte a byte; si esa fórmula cambiara en QA, los dos periodos dejarían de estar pegados. La ventana acotada parte por `FechaRegistroDia` filas de las dos lecturas (su anterior puede caer dentro del actual pedido); depende del mismo corte.
- **Lectura adicional.** En la réplica de LocalDB, la lectura del periodo anterior es ~35–50 % del tiempo de una petición en frío (0.35 s en mes en curso, 0.6 s en Slot 0, 2.2 s en Slots 0–3, 3.4 s en Slots 0–6) y 3–30 ms con caché. El refresco automático (cada 5 min) coincide con el vencimiento de la caché, así que en la práctica cada refresco paga las dos lecturas. Pendiente de medir en QA (`sql/diag/BENCH_cambios_csharp_vs_usp_QA.sql`, rama experimental).

- **Cuenta:** la misma de los procedimientos `usp_CorreoServicio_*`, sobre los tickets ya filtrados: tickets distintos por etiqueta, total = suma, orden por cantidad y nombre, porcentajes a 2 decimales. El acumulado y el 80 % se calculan sobre **todas** las filas; el Top 10/15 solo recorta lo que se pinta. Cada gráfica muestra **su propio** total (categorías sin categoría y grupos sin grupo quedan fuera).
- **Colores** (2026-11-09): azul acero `#5b84b1` hasta alcanzar el 80 % (la barra que lo cruza incluida), azul claro `#c3d5ea` el resto, acumulado en ámbar apagado `#d39a3a`, referencia en gris pizarra punteado `#8a94a6`.
- **Cobertura:** si el periodo tiene tickets en menos días de los que mide (sin contar hoy), sale un aviso discreto con el primer y último día con datos. Se mide sobre todos los tickets del periodo, antes de SO y Grupo. En QA la historia continua empieza el 2025-12-01 (antes, solo tickets sueltos).

### De dónde salen los datos

- **Tendencia diaria** (2026-11-25): los días y conteos salen de `dbo.usp_DashboardServicios_TendenciaDiaria` (`ConcentracionQueries.TendenciaDesdeSp`), con los filtros de la pestaña: `SLOTS` (Slot acumulado) o `MESES`, `@CodigosServicio` (las líneas), `@ServiceOwners` y `@Grupos`. Qué líneas (Top 3 del Pareto o las elegidas, en su orden), sus nombres y las opciones del selector los decide `ConcentracionContrato.Tendencia` sobre las filas ya filtradas; sus cuentas en C# son el oráculo de la prueba de paridad. Sin líneas no se llama a la USP. Si la USP falla, solo esta gráfica muestra el error (`errores.tendencia`); no se cae a la cuenta en C#.
  - **`sql/44_tendencia_diaria_filtros.sql`** (aplicado en QA el 2026-11-25): agregó a la USP `SLOTS`, `MESES`, `@CodigosServicio`, `@ServiceOwners` y `@Grupos`, con la regla de dueños de `DirectorioOrganizacional` copiada en SQL (si una cambia, la otra también). Las llamadas de antes no cambian (dos columnas nuevas al final). Rollback: `44_..._rollback.sql`, la versión de QA del 2026-11-25 10:45; con él, la gráfica mostraría error hasta volver a 44. `ConcentracionContratoSmoke.cs` (2e) prueba en LocalDB las llamadas de antes y que la tendencia de la USP es la de C# día por día.
- Los tres procedimientos (`dbo.usp_CorreoServicio_Pareto`, `_TicketsCategoria`, `_TicketsGrupo`, versionados tal cual en `sql/81_concentracion_tickets.sql`) solo aceptan `@Slot`. Para Mes, Service Owner y Grupo había que cambiarles el contrato o crear objetos nuevos; se decidió (2026-11-09) que la pestaña **ya no los llame** y lea la misma vista, `dbo.vw_ServicioTickets`, con una consulta parametrizada de solo lectura (`App_Code/ConcentracionQueries.cs`), como Experiencia con sus vistas. Los procedimientos quedan en la base **sin tocar**.
- `sql/82_pareto_por_servicio.sql` sigue **pendiente** (propiedad y consumidores del procedimiento sin confirmar) y ya no hace falta para la pestaña: el Pareto por código se calcula en la aplicación. La prueba de paridad comprueba que, con los mismos datos, categorías y grupos salen idénticos a 81 y el Pareto idéntico a 82.
- **Conexión y permisos:** la cadena `TicketsProactivanet` de siempre. Necesita SELECT sobre `dbo.vw_ServicioTickets`, `dbo.CatServicioCorreo`, `dbo.CatCategoriaDueno` y `dbo.CatPersona`, y EXECUTE sobre `dbo.fn_CategoriaC1C2` (desde 2026-11-11 solo para categorías con caracteres fuera de `ConcentracionContrato.C1C2Verificable`: el resto se calcula en C#, una vez por categoría distinta). En QA, el usuario SQL `PROACTIVANETAD` tiene `db_datareader` y EXECUTE sobre el esquema `dbo`. Qué login usa el sitio lo dice el `Web.config` del servidor (`sql/diag/diag_concentracion_consumidores_identidad.sql`, sección I).
- **Errores:** si no se puede leer el periodo, 500 y la banda de error. Si no se puede leer el catálogo de dueños, las gráficas siguen sin el filtro de SO y lo dicen en avisos; con un SO elegido, 500 (no se ignora un filtro en silencio).
- **Pruebas:** `tools/tests/ConcentracionVistaSmoke.js` (parte pura), `ConcentracionContratoSmoke.cs` (contrato, paridad con 81/82 y filtros sobre LocalDB) y `ConcentracionHeadlessSmoke.js` (Chrome: filtros, refrescos, la pestaña suelta y `dashboard.html#concentracion`).

## 3. Dashboard de Backlog

`backlog/backlog.html` utiliza los datos de `dbo.CorreoBacklogSnapshot` mediante los procedimientos `usp_CorreoBacklog_*`.

Incluye:

- KPIs;
- tendencia total;
- tendencia por líder;
- backlog por líder;
- backlog por prioridad;
- antigüedad apilada por líder;
- tabla resumen por antigüedad, con drill-down: cada antigüedad se despliega en los grupos que tienen tickets en ella;
- tickets más antiguos por líder.

**Limpiar** quita Servicio / C1, Grupos y Líderes, vuelve a la ventana de 30 días agrupada por día y quita los filtros por clic en las gráficas. La fecha de corte se conserva.

El listado de tickets antiguos no exige una antigüedad mínima: es **una tarjeta por líder** con sus tickets más viejos que pasan los filtros, del más viejo al más nuevo por fecha de registro (empates por código; sin fecha al final). Cada tarjeta abre con 10 y su botón «Ver 25 más» destapa 25 más solo para ese líder, hasta 100 (10 → 35 → 60 → 85 → 100), con lo ya cargado: no vuelve a pedir nada al servidor. Para que el filtro por clic de líder o prioridad encuentre los más viejos de lo filtrado, `backlog_antiguos.ashx` manda la unión de los 100 más viejos de cada líder y de cada prioridad, más `total` (cuántos tenía el corte entero), en vez del backlog completo. Permite mostrar la descripción al pasar el ratón sobre el código. El código también puede funcionar como enlace directo al ticket en Proactivanet cuando existe su GUID correspondiente.

Las descripciones pueden contener HTML procedente de Outlook y ser muy grandes. Para el tablero se limita el contenido recibido y posteriormente se limpia y recorta en el navegador.

### Enlaces a Proactivanet

El enlace utiliza el formato:

```text
formIncidents.paw?id=<GUID>
```

El GUID no procede directamente del ETL. `sincronizar_ids.py` (repositorio de integración) obtiene el mapeo mediante la API y lo almacena en `dbo.TicketProactivanetId`, creado por `08_ids_proactivanet.sql`.

El servidor web únicamente consulta esa tabla; no necesita el token de Proactivanet ni acceso a internet para resolver el enlace.

Si un ticket todavía no tiene GUID en el mapeo, su código se muestra como texto sin crear un enlace roto.

## 3bis. Incidentes

Gestión de incidentes (`incidentes/`, `handlers/incidentes_*.ashx`, `App_Code/Incidentes*.cs`, `App_Code/AccesoIncidentes.cs`). Una sola lista junta dos orígenes:

| Origen | Dónde vive | Quién lo edita |
|---|---|---|
| Capturado en el tablero (columna Folio) | esquema `inc` (`sql/51`) | según el rol, por fila (lo decide la base) |
| Histórico del Excel | `crit.Incidente` | `COORDINADOR` y `ADMIN`; cada cambio queda en `inc.HistoricoCambio` |

- **Roles** (autorización central, `adm.*`): `LECTOR` (Solo consulta) ve; `RESPONDEDOR` edita donde participa; `SUPERVISOR` registra y edita registros de supervisor; `COORDINADOR` (Incident manager) ve y edita todo, asigna, marca la bitácora y captura la causa raíz; `ADMIN` además administra los roles y es el único que quita «Notificado / Enterado». Mapa: `PermisosIncidentes` en `App_Code/IncidentesContrato.cs`; la base lo revalida con `@Actor`, que sale siempre de la identidad de IIS.
- **Estados:** En curso, En monitoreo, Resuelto y Cancelado. En monitoreo cuenta como activo; Cancelado no, y sustituye al borrado.
- **Lista:** páginas de 100, filtros por severidad, estado, tipo, aplicación y «Registrado por» (equipo / supervisores), periodo de hasta 400 días. Las fechas del Excel se muestran como están guardadas, sin zona; las contraseñas se tapan en el servidor (`App_Code/OcultarClaves.cs`). «Descargar Excel» baja lo filtrado con las columnas de la hoja «Masivo».
- **Edición:** concurrencia por versión (409 `Desactualizado`). «Qué se afectó» se puede cambiar; lo que se quita queda retirado, no borrado.
- **Se reporta a Dirección:** lo marca el equipo; el resaltado amarillo de la lista lo ve todo el que entra, pero quién y cuándo solo el equipo.
- **Notificación para Teams:** en el detalle de lo capturado, solo para `COORDINADOR` y `ADMIN`. Arma el texto (Inicio, Seguimiento, Fin o Informativo) con el detalle ya cargado; no guarda nada ni cambia el incidente. Formatos y copia al portapapeles: `assets/js/notificacion-incidentes.js`.
- **Causa de Modo Autónomo:** se ofrece con Modo Autónomo, Sucursal Aislada y Servidor TDA; los valores salen de `crit.Causa`. Ehub y AGLSEHUBDB se suman solo con `sql/86`.
- **Causa raíz y atribución:** componente, proveedor, minutos, transacciones, SLA y RCA del proveedor (`handlers/incidentes_causa.ashx`). Sus objetos `inc.usp_Causa_*` **no los crea ningún script de este repositorio**; si faltan, el handler responde 501 y la sección se oculta.

Preguntas de negocio abiertas: `docs/INCIDENTES_DECISIONES_OPERATIVAS.md`. Referencia técnica del Histórico (crit, sql/52 y 57, tapado de contraseñas): `docs/HANDOFF_INCIDENTES_HISTORICO.md`. Diseño del modelo Excel → SQL: `docs/INCIDENTES_MODELO_OPERATIVO_EXCEL.md`.

## 3ter. Productividad

KPIs de productividad por persona (`productividad/`, `handlers/productividad_*.ashx`, `App_Code/ProductividadDatos.cs`, `App_Code/AccesoProductividad.cs`) sobre el esquema `prod` (`sql/67` y `sql/68`). **Apagada y sin aplicar en QA**: probada solo en LocalDB. Con `ProductividadHabilitado` distinto de `true`, todas sus rutas responden 404. Reglas, decisiones pendientes y pasos para encenderla: `docs/PRODUCTIVIDAD.md`.

## 4. Primera configuración de la base de datos

Ejecutar sobre la base `Tickets_Proactivanet`. Los scripts 04, 07, 08 y 16_cruce están en el repositorio de integración; 14 y 15, en `sql/` de este:

```powershell
# Dashboard de SLA y productividad
sqlcmd -S AZVMBDCENTRALQA -d Tickets_Proactivanet -i 04_dashboard_sla.sql

# Dashboard de Backlog
sqlcmd -S AZVMBDCENTRALQA -d Tickets_Proactivanet -i 07_correo_backlog.sql

# Mapeo de GUID de Proactivanet
sqlcmd -S AZVMBDCENTRALQA -d Tickets_Proactivanet -i 08_ids_proactivanet.sql

# Call Center y carga combinada
sqlcmd -S AZVMBDCENTRALQA -d Tickets_Proactivanet -i 14_llamadas_callcenter.sql
sqlcmd -S AZVMBDCENTRALQA -d Tickets_Proactivanet -i 15_dashboard_llamadas.sql
sqlcmd -S AZVMBDCENTRALQA -d Tickets_Proactivanet -i 16_cruce_llamadas_tickets.sql
```

El mapeo de GUID lo llena `sincronizar_ids.py` desde el equipo donde se ejecuta el ETL. El tablero funciona aunque el mapeo todavía no esté cargado; en ese caso los códigos de ticket simplemente no tendrán enlace.

Las demás pestañas (Experiencia, QA, QARE, Análisis, Administración) usan otros objetos de la base: los que vienen de fuera de este repositorio están en la tabla de abajo; los de este, en `sql/`. Instalación detallada que sigue en su carpeta: `analisis/INSTALAR.md` (scripts por servicio y reglas de motivo) y `experiencia/INSTALAR_TI_A_TI.md`. `experiencia/INSTALAR_TICKETS_REDUCE.md` es histórico (lo cita `sql/18`).

### Objetos que vienen de fuera de este repositorio

Los crean el ETL, los cargadores del Excel y los scripts del repositorio de integración. El sitio los lee pero no los crea; si faltan, la pestaña lo dice o queda vacía.

| Pestaña | Origen (repositorio de integración) | Lo que lee el sitio | Permiso de la cuenta del sitio |
|---|---|---|---|
| SLA, Backlog, enlaces a Proactivanet, Call Center | `04`, `07`, `08`, `16_cruce` (arriba) y el ETL | procedimientos `usp_Dash_*` y tablas del ETL | `EXECUTE` / `SELECT` |
| Efectividad y la tarjeta «% Efectividad Reducción» de Experiencia | `43_equivalencias_categorias.sql` (`dbo.CatRutaEquivalente`) y `60_efectividad_iniciativas.sql`. Según el tablero de referencia, `etl_proactivanet.py` calcula una vez al día y `cargar_experiencia.py` recalcula tras cargar el Excel (no verificado) | `dbo.ExpEfectividadCorrida` (`Id`, `Hoy`) y `dbo.ExpEfectividad` (`Codigo`, `CategoriaExcel`, `Categoria`, `Orden`: 15 = medida, 14 = en medición; `Compromiso`, `Logro`, `SeMideDesde`) | `SELECT` sobre las dos; la cuenta del ETL, `EXECUTE` sobre `dbo.usp_Exp_CalcularEfectividad` |
| Orquestación | `76_orquestacion.sql` y `cargar_orquestacion.py`; encima, `sql/77` de este repositorio | vistas `orq.vw_TableroJob`, `vw_TableroDecomiso`, `vw_TableroDetalle`; `orq.CargaLote`, `orq.Parametro` | `GRANT SELECT ON SCHEMA::orq` |
| Tickets a reducir | `65_tickets_reduce_en_base.sql` | lo que suma Experiencia y el registro de iniciativas | — |
| Análisis de servicios | los `48`–`75` de cada servicio; eHUB, `106_ehub.sql` y `109_analisis_ehub.sql` | ver `analisis/INSTALAR.md` | eHUB: `EXECUTE` sobre `dbo.usp_Analisis_Ehub` |

**Efectividad.** La base califica cada iniciativa una vez al día: compara los 90 días antes y los 90 después de su cierre, corregido por lo que pasó con el resto del volumen (regla acordada el 2026-10-02). La pestaña y la tarjeta de Experiencia no recalculan ni escriben: leen la última corrida y suman lo que pasa los filtros (Director, Product Owner, Manager, Service Owner y, en la pestaña, el tipo de iniciativa). Con los mismos filtros dan el mismo %.
- «Todavía no hay cálculo» en la pestaña mientras la tarjeta de Experiencia trae un %: falta el `SELECT` sobre las dos tablas.
- Si las tablas existen pero sus columnas no coinciden, la tarjeta queda en S/D y el error va a la bitácora (categoría `ExperienciaQueries.Efectividad`).
- Para calcular a mano: `EXEC dbo.usp_Exp_CalcularEfectividad;`.
- Pruebas: `tools/tests/EfectividadPestanaSmoke.*` (necesita SQL Server en Docker) y `EfectividadExperienciaSmoke.js`.

**Orquestación.**
- Los costos de `orq.Parametro` **no se leen, no se muestran ni se exportan**: son información reservada.
- `orq.Parametro.Valor` se trata como número aunque la columna sea texto; antes las ejecuciones futuras se concatenaban ("17" + 5 = "175").
- En `sql/77`, `Campos` usa `OUTER APPLY TOP (1)` en vez de `LEFT JOIN` a `orq.ValorRelleno`: con dos rellenos iguales bajo `Latin1_General_CI_AI` ("Huerfanos" / "Huérfanos") el join los duplicaba.
- `sql/77` es `CREATE OR ALTER VIEW`, se puede volver a correr y sin el 76 avisa y no crea nada. Deshacer: `DROP VIEW orq.vw_TableroDetalle, orq.vw_TableroDecomiso, orq.vw_TableroJob;`.
- Diagnóstico de solo lectura: `sql/diag/diag_orquestacion_tablero.sql` (objetos y columnas, tipo de `Valor`, cargas aplicadas, si `FechaFin` parece UTC, rellenos y `JobName` repetidos, quién tiene `SELECT` sobre `orq`).
- «Todavía no hay datos de orquestación»: falta el 77, falta el `GRANT` (`OBJECT_ID` no ve lo que no se puede leer), el `Web.config` apunta a otra base, o no hay ninguna carga `Aplicado`.
- Comprobar: `handlers/orquestacion.ashx` responde 200 con `"hay_datos":true`; `?detalle=1` trae `detalle.cols` y `detalle.filas`; un POST, 405.
- Prueba: `bash tools/tests/OrquestacionLocalDb.sh` (LocalDB, sobre un esquema `orq` de mentira; no prueba el 76 real).

### Migraciones del sitio

Los scripts `sql/NN_*.sql` se aplican a mano, uno por uno y con aprobación previa; cada uno dice en su encabezado qué cambia, qué requiere y cómo se deshace. Muchos revisan la huella de los objetos que tocan y se niegan si la base no está como esperan.

El número **no** es un orden único: `77`–`82` (Orquestación, Análisis, Vista general) y `83`–`85` (Iniciativas, Experiencia) son series aparte, y hay dos scripts `16`…, dos `47` y dos `75` distintos. El siguiente número libre es `88`.

**Dos repositorios, la misma numeración.** Los scripts del repositorio de integración (`04`, `07`, `08`, `16_cruce`, `43`, `60`, `65`, `76_orquestacion`, los `48`–`75` de Análisis, `89`, `95`, `97`, `98`…) usan números que también existen aquí con otro contenido: `50_variacion_mensual_y_compromiso.sql` allá y `sql/50_experiencia_resumen_volumen.sql` aquí. Al citar un script, decir de qué repositorio es.

Estado en QA (`AZVMBDCENTRALQA`) **según lo confirmado por el usuario el 2026-12-17**: todos los scripts de despliegue de `sql/` que se pretendía aplicar están ejecutados. No hay tabla de control en la base, así que esto no se comprueba desde el repositorio; ante la duda, comprobar los objetos en la base. Los encabezados que dicen «NO APLICADA» o «PROPUESTA» se escribieron antes de correrlos. La confirmación **no** cubre `sql/diag/`, `sql/fixes/`, los rollbacks ni los `.sql` de `tools/tests/`: esos no se dan por ejecutados.

| Scripts | Tema | Estado |
|---|---|---|
| 10, 14–16 | QA, Call Center, filtros de QARE | Ejecutados |
| 17–46 | Iniciativas (gestión, solicitudes, acuse, S2L), tendencia diaria, correcciones de QARE | Ejecutados |
| 47 (Análisis), 77–81 | Análisis de servicios, Orquestación, Concentración | Ejecutados |
| 51–66 | Incidentes, autorización central, RCA de los Problem | Ejecutados |
| 69–76 | Incidentes: edición, Dirección, afectados, Causa de Modo Autónomo | Ejecutados |
| 83–85 | Reactivación de categoría y tickets a reducir (redondeo hacia arriba) | Ejecutados |
| 87 | Un solo nombre por aplicación repetida | Ejecutado |

Ocho scripts quedan **sin resolver**: la confirmación cubre lo que se pretendía desplegar y, para estos, el repositorio no dice si lo era. Si se ejecutó, si la función está encendida y si era parte del despliegue son tres preguntas distintas; ninguna se deduce de otra.

| Script | ¿Ejecutado? | ¿Encendido? (lo que dice el repositorio) | ¿Parte del despliegue? |
|---|---|---|---|
| 47 (QARE): tipo de clasificación en el Detalle | Sin confirmar | Sin interruptor: la columna se muestra sola si la base la trae (`TecnicosContrato.cs`) | Sin confirmar; su encabezado dice propuesta |
| 48: filtros Servicio / Grupo / Líder en Técnicos | Sin confirmar | Sin interruptor: sin filtros todo funciona igual; con filtros y sin el 48, la base responde 8145 y la pestaña dice que falta el 48 | Sin confirmar; encabezado «PROPUESTA, NO EJECUTADA» |
| 49: usuarios de GLPI (`adm.GlpiUsuario`) | Sin confirmar | El sitio no la usa: la reemplazó el rol central `GLPI.OPERADOR` (`AccesoGlpi.cs`) | Sin confirmar |
| 50: resumen precalculado de Experiencia | Sin confirmar | Apagado en la plantilla (`Experiencia.Resumen` = 0); el valor del servidor no se ve desde aquí. Encendido no cambia cifras: el 50 calcula TI a TI con la regla anterior, el sitio lo detecta y lee en vivo (`ExperienciaResumen.cs`) | Sin confirmar; estaba en pausa |
| 67, 68: Productividad | Sin confirmar | Apagado en la plantilla (`ProductividadHabilitado` = false) | Sin confirmar; en espera de decisión (`docs/PRODUCTIVIDAD.md`) |
| 82: Pareto por servicio | Sin confirmar | La pestaña no lo usa (`ConcentracionContrato.cs`) | Sin confirmar |
| 86: Causa de Modo Autónomo para Ehub y AGLSEHUBDB | Sin confirmar | Sin interruptor: el sitio ofrece esos valores solo si la base los acepta (`IncidentesQueries.cs`) | Sin confirmar; marcado opcional |

## 5. Despliegue en IIS

Los archivos `.ashx` son ASP.NET y IIS compila `App_Code/` automáticamente.

### Requisito

El servidor debe tener ASP.NET 4.x habilitado en IIS. La documentación original especifica ASP.NET 4.8 cuando esa versión está disponible.

### Archivos del sitio

Copia al sitio de IIS el árbol del tablero, con las mismas rutas relativas:

```text
dashboard.html
dashboard.css
dashboard.js
assets/          (incluye Tablero_Experiencia.html y vendor/)
backlog/
experiencia/     (con data/: es el respaldo si el handler no responde)
efectividad/
qa/
qare/
tecnicos/
reasignaciones/
concentracion/
analisis/        (su vendor/ también lo usa Incidentes)
orquestacion/
incidentes/
productividad/
admin/
glpi/
handlers/        (todos los .ashx)
App_Code/        (completa: todo se compila junto)
VERSION
version.json
```

`docs/`, `sql/` y `tools/` no hacen falta en el servidor. `Web.config.ejemplo` bloquea por HTTP `sql/`, `tools/` y los `.json`, `.sql` y `.ps1`.

`dashboard.js` pide los datos a `handlers/<nombre>.ashx`; si falta un handler, solo se vacía o marca error el bloque que lo usa.

**Despliegue y versión:** se copia un ZIP del repositorio con este árbol. **No trae `Web.config`** (no está versionado): el servidor conserva el suyo. Respaldar el sitio actual antes de copiar; para volver atrás, restaurar ese respaldo.

**`version.json` versionado a mano:** la raíz del repositorio lleva `version.json`, actualizado a mano en un commit propio cada vez que se entrega algo importante: `version` = el archivo `VERSION` (semver), `commit` (12 caracteres) y `commit_completo` = el último commit de código anterior a ese (un archivo no puede nombrar el commit que lo contiene), `fecha_compilacion` = hora UTC en que se escribió. `admin/admin.html` lo muestra bajo el título (`handlers/admin_version.ashx`, solo ADM/MOD; `.json` sigue bloqueado por HTTP). Sin el archivo o con un campo mal formado dice *Versión no identificada*. Si se despliega código sin actualizarlo, la cabecera muestra la versión anterior: actualizarlo es parte de preparar la entrega.

Copia `Web.config.ejemplo` como `Web.config` en el servidor y ajusta la conexión a SQL Server.

> **Si el servidor ya tiene un `Web.config`**, no basta con copiar los archivos del sitio: hay que añadirle **a mano, una sola vez**, el bloque `<staticContent><clientCache>` de `Web.config.ejemplo` (y los tres `<location path="*/vendor">` que lo acompañan). Sin él, IIS manda los `.css` y `.js` sin `Cache-Control`, el navegador aplica su heurística y **un despliegue puede quedar invisible**: se copian los archivos nuevos y el navegador sigue pintando la hoja anterior, sin ningún aviso. Ya pasó una vez.
>
> Para comprobarlo: DevTools → Network, recargar sin forzar. `dashboard.css` debe traer `cache-control: no-cache` en la respuesta y salir como `304`; `assets/vendor/chart.umd.min.js` debe salir de caché.

`Web.config.ejemplo` registra también el módulo `AdminAccesoModulo`, que protege `admin/iniciativas.html`, `admin/prueba-aviso-teams.html` y las páginas de `incidentes/`, `productividad/` y `glpi/`. `admin/admin.html` no está cubierta: se abre, pero sus handlers exigen rol (ADM; la versión, también MOD). Si el `Web.config` del servidor no lo tiene, esas páginas no quedan protegidas por el módulo (los handlers siguen exigiendo rol por su cuenta).

Interruptores y ajustes de `appSettings` (valores por omisión de `Web.config.ejemplo`):

| Clave | Omisión | Qué hace |
|---|---|---|
| `IncidentesHabilitado` | `false` | `true` enciende Incidentes; si no, 404 en sus rutas |
| `ProductividadHabilitado` | `false` | `true` enciende Productividad; requiere `sql/67` y `sql/68` |
| `GlpiApiUrl` (y `GlpiUserToken`, `GlpiAppToken`…) | vacía | vacía = cargador de GLPI apagado; los tokens quedan en texto plano en `Web.config` |
| `TeamsWebhookUrl`, `TeamsWebhookFormato` | vacía, `texto` | avisos de Power Automate (abajo) |
| `RcaRemitente` y demás `Rca*` | vacía | Correo RCA de prueba (abajo) |
| `AdminScriptsDir`, `AdminServiciosPermitidos` | ejemplo | carpeta y lista blanca de los scripts de correo |
| `ExperienciaLigaDetalle` | vacía | liga del botón «Ver detalle» de Experiencia; vacía = sin botón |
| `Experiencia.CacheMinutos` | `10` | caché del volumen de Experiencia y de los periodos de Reasignaciones; `0` la apaga |
| `Experiencia.LecturaCombinada`, `Experiencia.TiUnaPasada` | `1` | lecturas rápidas; `0` vuelve a las anteriores |
| `Experiencia.Resumen` | `0` | usa el resumen de `sql/50`, que no está aplicado |
| `ErroresDirDatos` | `~/App_Data` | carpeta de la bitácora de errores (sección 7) |
| `ErroresDiasRetencion` | `30` | días de bitácora que se conservan, hoy incluido; `0` = no borrar |

`AdminAllowedUsers` sigue en la plantilla pero se ignora: la entrada a Administración la decide el rol en la base.

### Admin en desarrollo local (`AdminDevOverride`)

IIS Express no tiene Autenticación de Windows: en local todo request llega anónimo y Admin responde 403. Para probar Admin en la máquina de desarrollo existe un atajo (`App_Code/AccesoDesarrolloLocal.cs`) que da el rol de desarrollo (ADM por omisión, o MOD) a la cuenta de `ADMIN_DEV_IDENTIDAD` **solo si se cumplen todas** estas condiciones, evaluadas en el servidor:

1. `<add key="AdminDevOverride" value="true" />` en `appSettings` del `Web.config` **local**. Ausente, vacía o cualquier otro valor = apagado. **Apagado por omisión**: `Web.config.ejemplo` no la trae.
2. `<compilation debug="true">` (sin `DEBUG` el código del atajo ni se compila).
3. `Request.IsLocal`: la dirección de la conexión es de esta máquina. No se lee `Host`, URL, query, cookie, header ni nada del navegador.
4. El proceso es `iisexpress.exe` (en la VM el sitio corre en `w3wp.exe`).
5. La cuenta (`ADMIN_DEV_IDENTIDAD`, entorno del proceso que pone `dev-local.cmd`) está en `App_Code/AdminWhitelistTemporal.cs`.
6. (2026-10-28; QA desde 2026-10-29) La cadena `TicketsProactivanet` del `Web.config` apunta **exactamente** a la base desechable de desarrollo (`(localdb)\MSSQLLocalDB` / `GestionAdminPrueba_Dev`) o a la de QA (`AZVMBDCENTRALQA` / `Tickets_Proactivanet`), sin `AttachDbFilename` ni `Failover Partner` (`AccesoDesarrolloLocal.BasePermitida`, con `SqlConnectionStringBuilder`). Otro servidor (producción, `localhost`, otra instancia de LocalDB), otra base (aunque empiece igual) o una cadena que no se puede leer: sin atajo. Contra QA, lo que se guarda desde localhost queda firmado con la cuenta de desarrollo (`ADMIN_DEV_IDENTIDAD`) y su rol de desarrollo.

Encenderlo en local:

```text
1. En el Web.config local (está en .gitignore), dentro de <appSettings>:
       <add key="AdminDevOverride" value="true" />
   y <compilation debug="true" ...>.
2. dev-local.cmd 8081                         (t_andresvr como ADM)
   dev-local.cmd 8081 SORIANA\t_andresvr MOD  (probar restricciones de MOD)
   Desde Git Bash: ./dev-local.cmd 8081 'SORIANA\t_andresvr' MOD
3. http://localhost:8081/admin/iniciativas.html
   handlers/admin_sesion.ashx debe responder "desarrollo_local": true.
```

Para apagarlo, quitar la clave (o cualquier valor distinto de `true`) y reiniciar IIS Express.

Alcance: solo el rol de Admin del request. No cambia la cadena de conexión ni los permisos SQL (la web sigue con su cuenta de servicio), no salta validaciones de los handlers ni modifica `dbo.UsuariosAdmin` ni el rol de otros usuarios. Con MOD, lo exclusivo de ADM (crear/modificar directo, aplicar o rechazar solicitudes de cambio, aprobar o rechazar Nuevas solicitudes, correos, alta de categoría, dueños) sigue en 403 `RolInsuficiente`. MOD es el rol de consulta de los Product Owner y Service Owner: lee el registro y puede pedir cambios, pero no ve el Subestado (el registro no lo manda) ni puede pedir un cambio de Subestado (422). Crear, modificar y enviar solicitudes los firma (`@Usuario`, bitácora) `AccesoAdmin.IdentidadEscritura`: la identidad Windows real si IIS la trae; si no, y solo con el atajo activo, la cuenta de `ADMIN_DEV_IDENTIDAD` que ya pasó por la whitelist. Nunca algo que mande el navegador. Sin ninguna de las dos: 403 `SinUsuario`.

> Desde 2026-10-28 (condición 6; QA permitida desde 2026-10-29), si el `Web.config` de IIS Express apunta a cualquier base que no sea `(localdb)\MSSQLLocalDB` / `GestionAdminPrueba_Dev` ni `AZVMBDCENTRALQA` / `Tickets_Proactivanet`, el atajo no se activa: Admin sigue la regla normal (anónimo → 403). El sitio IIS de la VM (`w3wp.exe`) sigue la regla normal.

Comprobar que en la VM no está activo:

- En el `Web.config` de la VM: no debe existir `AdminDevOverride` y `compilation debug` debe ser `"false"`. Aun si alguien copiara ambas cosas, la condición 4 (`w3wp.exe`) lo corta.
- Abrir `handlers/admin_sesion.ashx` en la VM: la respuesta **nunca** debe traer `"desarrollo_local"`. Una cuenta sin fila ADM/MOD en `dbo.UsuariosAdmin` debe ver `"autorizado":false` (y `"registro":true`: el registro es de todos).

Pruebas: `tools/tests/AccesoAdminHttpSmoke.cs` (bloques L y W; compilar en Release y con `/define:DEBUG`) y `tools/tests/AccesoDesarrolloLocalIisExpress.ps1` (IIS Express real: con la clave apagada corre I0; con `true`, I1–I4) y `tools/tests/AdminEscrituraLocalIisExpress.ps1` (POST real de crear / modificar / enviar solicitud en un sitio temporal con base inalcanzable: nunca escribe; no usa el `Web.config` local).

**No copies `requirements.txt` ni `config.json` al sitio IIS.** Esos archivos pertenecen al ETL. La conexión del tablero se configura mediante `Web.config`.

### Correo RCA de prueba (`admin/admin.html`)

Prueba **aislada** del envío de un RCA por correo: un *Título de prueba* y **un** documento salen con asunto `PRUEBA RCA - <Título de prueba>` y adjunto `Prueba_RCA.<extensión original>` hacia el **Correo RCA** (Para) y el **CC RCA** guardados. No crea iniciativas ni solicitudes, no consume consecutivos, no toca SQL Server y no guarda el documento: se lee a memoria, se valida y se descarta. Código: `handlers/admin_rca_correo.ashx`, `App_Code/RcaCorreoPrueba.cs`, `admin/rca-correo.js`.

- **Acceso:** solo ADM (`AccesoAdmin.ExigirAdm`, también contra POST desde otro sitio). MOD recibe 403 `RolInsuficiente`; VIEWER y anónimo, 403.
- **Remitente:** Microsoft Graph (`POST /me/sendMail`, permiso delegado `Mail.Send`) con OAuth 2.0. Outlook.com no acepta usuario y contraseña (SMTP básico) para aplicaciones, y `SmtpClient` de .NET no implementa XOAUTH2. En `Web.config`: `RcaRemitente`, `RcaOAuthClientId`, `RcaOAuthTenant` (ver `Web.config.ejemplo`). Ni contraseñas ni tokens van en `Web.config`, en el repositorio ni al navegador.
- **Conexión de la cuenta (una vez):** un ADM pulsa *Conectar cuenta remitente*; la página muestra un código, se abre `microsoft.com/link`, se inicia sesión **con la cuenta remitente** y se escribe el código (flujo de código de dispositivo). El servidor comprueba que la cuenta conectada sea `RcaRemitente` y guarda el refresh token **cifrado con DPAPI de Windows en ámbito de máquina** en `RcaDirDatos\remitente.token` (por omisión `App_Data\rca`, que IIS no sirve). La llave la custodia Windows: no está en `Web.config` ni en el repositorio, no depende del perfil del App Pool y sobrevive a reciclados y reinicios. El archivo solo se descifra en ese servidor; protégelo con los permisos NTFS de la carpeta. No se usa `MachineKey`: sin `<machineKey>` explícito su llave autogenerada puede cambiar al reciclar. Microsoft rota el token en cada uso y el servidor guarda el nuevo; si se revoca, vence (unos 90 días sin uso) o se cambia de servidor, la página pide volver a conectar.
- **Remitente alterno: SMTP (`RcaModo = smtp`).** Para cuando no se puede registrar la aplicación en Microsoft Entra (el directorio pide consentimiento de un administrador o un editor verificado). Envía con `System.Net.Mail.SmtpClient`; en `Web.config`: `RcaModo=smtp`, `RcaRemitente`, `RcaSmtpServidor`, y opcionales `RcaSmtpPuerto` (587), `RcaSmtpSsl` (true, STARTTLS) y `RcaSmtpAutenticar` (true). .NET no soporta el puerto 465 (TLS implícito). Con autenticación, el usuario es `RcaRemitente` y un ADM escribe la contraseña **una vez** en la página (*Guardar contraseña*): el servidor la guarda **cifrada con el mismo DPAPI de máquina** en `RcaDirDatos\remitente.smtp`, el campo se vacía y nunca se devuelve al navegador; *Borrar contraseña* la elimina. No se comprueba al guardar: el primer envío lo hace (`SmtpAutenticacion` si se rechaza).
  - **Gmail:** `smtp.gmail.com`, 587. Requiere verificación en dos pasos y una **contraseña de aplicación** (<https://myaccount.google.com/apppasswords>); la contraseña normal no sirve. Se acepta con o sin los espacios con que Google la muestra.
  - **Relevo interno** (p. ej. el servidor de correo de la empresa): `RcaSmtpAutenticar=false`, sin contraseña; el servidor de correo autoriza por IP.
  - Comprobar la salida desde el servidor: `Test-NetConnection smtp.gmail.com -Port 587` (`TcpTestSucceeded : True`). Abrir Gmail en el navegador (puerto 443) no lo demuestra.
  - Códigos: `SmtpAutenticacion` (usuario o contraseña rechazados), `SinConexion` (no se pudo conectar: no salió), `SmtpTls`, `SmtpDestinatario`, `SmtpNoDisponible` (4xx temporal), `SmtpTamano`, `SmtpRechazo`, y `ResultadoDesconocido` cuando la conexión se corta a medio envío o se agota el tiempo (pudo salir: revisar el buzón antes de reintentar).
- **Destinatarios:** `RcaDirDatos\destinatarios.json` (una dirección en cada campo; CC opcional; quién y cuándo los guardó). El envío usa siempre los guardados y **los vuelve a validar** con la misma regla antes de enviar: si el archivo se editó a mano o se dañó, no sale nada y la página dice qué campo corregir.
- **Documento:** uno; `pdf`, `docx`, `xlsx`, `pptx`, `doc`, `xls`, `ppt`; máximo 3 MB (límite de Graph para un adjunto en línea; `RcaMaxBytes` solo lo baja). Se valida extensión, tipo MIME y la firma del contenido.
- **Duplicados:** el botón se deshabilita mientras envía y el servidor admite un solo envío a la vez (`EnvioEnCurso`). Si Microsoft no responde a tiempo, el resultado es *desconocido* y la página pide revisar el buzón antes de reintentar.
- **Requisitos del servidor:** salida HTTPS a `login.microsoftonline.com` y `graph.microsoft.com` (o el proxy configurado en `system.net/defaultProxy`) y permiso de **escritura** de la cuenta del App Pool en `RcaDirDatos`.

Registro de la aplicación (una vez, en <https://entra.microsoft.com> con cualquier cuenta que pueda registrar aplicaciones; con una cuenta personal se crea un directorio gratuito):

1. *App registrations › New registration*. Tipos de cuenta: **Personal Microsoft accounts only** (o *Accounts in any organizational directory and personal Microsoft accounts*). Sin URI de redirección.
2. *Authentication › Advanced settings › Allow public client flows* = **Yes** (necesario para el código de dispositivo).
3. *API permissions*: Microsoft Graph, **Delegated**: `Mail.Send`, `User.Read`, `offline_access`. No se crea ningún *client secret*.
4. Copiar el *Application (client) ID* a `RcaOAuthClientId`.

Pruebas automáticas (sin red ni IIS; no prueban la entrega real): `tools/tests/RcaCorreoPruebaSmoke.cs` (configuración, adjunto, asunto, mensaje, fallos de Microsoft, reintentos, conexión y permisos del handler) , `tools/tests/RcaCorreoSmoke.js` (reglas de la página) y `tools/tests/RcaCorreoHeadlessSmoke.js` (la sección en Chrome con un servidor falso). `RcaCorreoPruebaSmoke` también cifra con DPAPI de verdad y descifra desde otro proceso, como tras un reciclado, y manda con el `SmtpClient` real a un servidor SMTP local (127.0.0.1) para comprobar el mensaje armado y los errores de autenticación, destinatario y conexión. La entrega real se comprueba a mano: conectar la cuenta, guardar destinatarios, enviar y revisar Bandeja de entrada y Enviados del buzón.

### Avisos de Power Automate (`TeamsWebhookUrl`)

`App_Code/AvisoTeams.cs` manda NEW_REQUEST, REQUEST_APPROVED y REQUEST_REJECTED al trigger HTTP de Power Automate. Los tres están conectados a los flujos reales: NEW_REQUEST al chat de revisores y aprobar / rechazar como mensaje privado al solicitante original (abajo).

- **URL:** `TeamsWebhookUrl` en `appSettings` del `Web.config` del servidor. La firma `sig=` del URL es la credencial (trigger *Anyone*): nunca en el repositorio, en el navegador ni en la traza. Vacía o ausente = apagado.
- **Formato (`TeamsWebhookFormato`):**
  - `texto` (por omisión): mensaje de webhook de Teams con una Adaptive Card y un `TextBlock`; el flujo lee `attachments[0].content.body[0].text`. Un `|` dentro de un valor se cambia por `/` y los saltos de línea por espacios; un valor vacío deja su posición vacía (nunca corre las demás).
    - Los tres eventos, **seis campos, sin estado** (el evento ya lo dice): `evento|tipo|correo|nombre|numero|<5>`.
    - NEW_REQUEST (chat de revisores): `<5>` = fecha `aaaa-mm-dd`. Tipo `Initiative` = iniciativa nueva, `Change request` = solicitud de cambio.
    - REQUEST_APPROVED (mensaje privado): `<5>` = Código de la iniciativa.
    - REQUEST_REJECTED (mensaje privado): `<5>` = comentario del revisor.
  - `json`: `{ evento, tipo, solicitanteEmail, solicitanteNombre, requestNumber, estado, codigo, comentario }` (las ocho llaves siempre, `null` si no aplica). Antes de usarlo hay que cambiar el flujo: el trigger con el esquema de esas ocho llaves (o *Parse JSON*), y las expresiones que hoy hacen `split(..., '|')[n]` pasan a `triggerBody()?['solicitanteEmail']`, etc.
- **Envío:** síncrono, 5 s de timeout, sin seguir redirecciones; nunca lanza. Los fallos van a la bitácora de errores del servidor (sección 7; también a la traza de ASP.NET si está encendida), categoría `AvisoTeams`, sin URL ni datos personales. Requiere salida HTTPS desde el servidor hacia Power Automate (no verificado en la VM).

**NEW_REQUEST real** (`App_Code/AvisoNuevaSolicitud.cs`): al chat de revisores, una vez por solicitud nueva, después del `COMMIT`.

| | Initiative | Change request |
|---|---|---|
| Punto | `admin_iniciativas_validar.ashx`, tras `IniciativaService.Solicitar` | `admin_iniciativas_solicitudes.ashx` (`accion=enviar`), tras `Almacen.Enviar`, fuera del `try` |
| Condición | `Guardada` y `Nuevo` (mismo token = `Nuevo` falso: ver *Aviso perdido*) | `Repetida` falsa (misma llave: ver *Aviso perdido*) |
| Correo `[2]` | El guardado por el alta (`adm.SolicitudIniciativa.SolicitanteCorreo`) | `SolicitadoPor` → `CatPersona` (una sola persona); si no, y es ADM/MOD, el único `UsuariosAdmin.CorreoUsuario` |
| Nombre `[3]` | El guardado por el alta (`adm.SolicitudIniciativa.SolicitanteNombre`) | `SolicitadoPor` → el nombre de la cola (`UsuariosAdmin.NombreSolicitante`, luego `CatPersona`) |
| Número `[4]` | `#0000142` (devuelto por la base) | `#57` (`IdSolicitud`, como la cola) |

- **Fecha `[5]`:** reloj del servidor al avisar, en la zona del sitio (`DashboardDataInfo.UtcAPresentacion`: México, UTC-06 fijo, sin horario de verano), `aaaa-mm-dd`. No depende de la zona de Windows de la VM ni del navegador.
- **Correo o nombre sin resolver:** su posición vacía (`NEW_REQUEST|Change request|||#57|2026-11-19`); el aviso sale igual. Nunca se arma `cuenta@soriana.com` ni se usa el correo o la cuenta como nombre.
- **Sin aviso** (la solicitud se responde igual): webhook vacío (ni se consulta la base); validación o base fallan; envío no confirmado (500); reintento ya avisado o fuera de la ventana; *Modificar* / reemplazar (pendiente de decidir). Si Power Automate falla, la solicitud sigue guardada y la respuesta no cambia.
- **Aviso perdido tras el COMMIT:** si la base guardó pero el request murió antes de avisar (timeout de SQL después del COMMIT, reciclaje del pool), el reintento del navegador con el mismo token / llave avisa UNA vez si la fila tiene menos de 30 minutos y ese proceso no intentó ya el aviso (`RegistroIntentosAviso`, en memoria). Un intento fallido no se repite (un timeout pudo llegar a Power Automate). Límite: si el pool se recicla entre un aviso que sí salió y un reintento dentro de la ventana, sale duplicado; cerrarlo exige marcar el aviso en la base (sin cambio aprobado).
- **Power Automate (las tres ramas; cambiarlas a mano):** con `p = split(<texto>, '|')`: `p[1]` Tipo, `p[2]` Correo, `p[3]` Solicitante, `p[4]` Solicitud #, `p[5]` Fecha (NEW_REQUEST) / Código (aprobar) / Comentario (rechazar). Respecto del texto anterior de siete campos, `p[0]`–`p[4]` no cambian; el estado (`p[5]`) desaparece, lo que estaba en `p[6]` pasa a `p[5]`, y `p[6]` ya no existe. En aprobar y rechazar hay que cambiar `p[6]` por `p[5]` y dejar de leer el estado.
- **Probarlo a mano (local / QA, nunca producción):**
  1. Primero el botón *Probar nueva solicitud* del panel: manda `NEW_REQUEST|Initiative|<correo de prueba>|Usuario de Prueba|TEST-PA-001|aaaa-mm-dd` y sirve para ajustar el flujo sin crear datos.
  2. Después, en `http://localhost:8081/admin/iniciativas.html` (contra QA), una **Nueva solicitud** de iniciativa con título que empiece por `PRUEBA PA -`; en el chat de revisores revisar tipo `Initiative`, correo y nombre de quien la envió, `Solicitud #` igual al número que muestra la pantalla y la fecha de hoy (UTC-06).
  3. Luego una **Solicitud de cambio** sobre una iniciativa de prueba (motivo `PRUEBA PA`); revisar tipo `Change request` y `#id` igual al de la cola.
  4. Reenviar el mismo borrador (reintento) no debe generar un segundo mensaje.
  5. Limpiar: un ADM **rechaza** ambas solicitudes desde la pestaña Solicitudes (motivo `Prueba Power Automate`). No se borra nada a mano. Cada rechazo manda ahora REQUEST_REJECTED privado a quien envió la solicitud (abajo): sirve de prueba del rechazo.

**REQUEST_APPROVED / REQUEST_REJECTED reales** (`App_Code/AvisoRevisionSolicitud.cs`): mensaje privado al **solicitante original**, nunca a quien revisa, una vez por revisión confirmada, después del `COMMIT`.

| | Initiative | Change request |
|---|---|---|
| Aprobar | `admin_iniciativas_solicitudes_nuevas_revision.ashx` (`Aprobar`), tras `AprobarYCrear`, solo con `Nueva` verdadero | `admin_iniciativas_solicitudes.ashx` (`Aplicar`), tras `AplicadorSolicitudCambio.Aplicar` con éxito, fuera del `try` |
| Rechazar | el mismo handler (`accion=rechazar`), tras `Rechazar` | el mismo handler (`accion=rechazar`), tras `Almacen.Rechazar` |
| Correo `[2]` | `adm.SolicitudIniciativa.SolicitanteCorreo` guardado | `SolicitadoPor` → `CatPersona` (una sola persona); si no, y `RolSolicitante` es ADM/MOD, el único `UsuariosAdmin.CorreoUsuario` |
| Nombre `[3]` | `adm.SolicitudIniciativa.SolicitanteNombre` guardado | el de la cola (`UsuariosAdmin.NombreSolicitante`, luego `CatPersona`) |
| Número `[4]` | `#0000142` | `#57` (`IdSolicitud`) |
| `[5]` aprobar | Código emitido por `AprobarYCrear` | Código de la iniciativa modificada (`adm.SolicitudCambio.Codigo`), no el `IdSolicitud` |
| `[5]` rechazar | comentario del revisor | comentario del revisor |

- **Rol del solicitante:** en Change request se usa `RolSolicitante` guardado con la solicitud (ADM, MOD o PSO), nunca el del revisor. Un PO/SO (PSO) que no está en `CatPersona` no tiene respaldo de `UsuariosAdmin`: queda sin correo y **no se envía**.
- **Sin correo válido no hay mensaje** (`AvisoTeams.MotivoInvalido`, registrado en la traza); nunca se manda a otra persona ni se arma `cuenta@soriana.com`. Nombre sin resolver = posición vacía.
- **Sin aviso:** webhook vacío (ni se relee la base); aprobación repetida (`Nueva` falso: reintento u otro ADM ganó); ya revisada (409); validación o base fallan; la solicitud releída no quedó `RECHAZADA` / `APLICADA`. No hay reintentos.
- **Aviso perdido (aceptado):** si el `COMMIT` ocurre pero la respuesta falla (500 `RevisionNoConfirmada` / `AplicacionNoConfirmada`), no se avisa, y el reintento tampoco (`Nueva` falso o 409).
- **Power Automate:** la rama de aprobación recibe en `p[5]` un Código en los dos tipos; si su texto dice que se *creó* una iniciativa, debe distinguir `p[1]` (`Initiative` / `Change request`). No verificado en el flujo guardado.
- **Probarlo a mano (QA):** enviar con la cuenta A, aprobar o rechazar con la cuenta B (ADM) y confirmar que el mensaje privado llega a A, no a B, con el Código o el comentario en `p[5]`; repetir con una solicitud de cambio.

**Diagnóstico `aviso_teams`.** Las respuestas exitosas de los cuatro flujos reales (`admin_iniciativas_validar`, `enviar` / `reemplazar` / `aplicar` / `rechazar` de `admin_iniciativas_solicitudes`, `aprobar` / `rechazar` de `admin_iniciativas_solicitudes_nuevas_revision`) traen `aviso_teams`: `Enviado` (2xx del webhook), `Fallido` (red, timeout o no 2xx), `Invalido` (sin correo válido del solicitante o configuración inválida), `Desactivado` (sin `TeamsWebhookUrl`) o `NoAplica` (la regla no avisa: reintento, modificar / reemplazar, aprobación repetida, la releída no quedó en el estado final). Esto (pestaña Red del navegador) y la bitácora de errores del servidor (sección 7) es lo que se mira cuando un aviso real no llega. Sin la llave, el servidor tiene una versión anterior del handler.

**Prueba manual de avisos (VM, solo ADM).** `admin/prueba-aviso-teams.html` (enlace en `admin/admin.html`, sección *Aviso de Teams*, visible solo si el handler responde 200 a un ADM): el administrador escribe los seis campos (`evento`, `tipo` INICIATIVA / CAMBIO, `correo`, `nombre`, `numero`, `dato` = fecha / Código / comentario según el evento) y pulsa *Enviar notificación de prueba*; el servidor rechaza (400 `NumeroSinPrueba`) un `numero` que no empiece con `PRUEBA`, para que todo aviso se reconozca como prueba; nada se envía al cargar y no se toca ninguna solicitud. Código: `handlers/admin_prueba_aviso_teams.ashx`, `App_Code/PruebaAvisoTeams.cs`, `admin/prueba-aviso-teams.js`.

- **Mismo emisor:** el handler envía con `AvisoTeams.Sitio.EnviarConDetalle`, la instancia de los flujos reales: misma `TeamsWebhookUrl`, mismo formato (sin `TeamsWebhookFormato` = `texto`, la Adaptive Card de seis campos), timeout de 5 s, sin redirecciones y la misma traza `AvisoTeams`. `tipo` viaja como `Initiative` / `Change request`.
- **Puerta:** `AccesoAdmin.ExigirAdm` en el handler (MOD 403 `RolInsuficiente`, VIEWER / anónimo 403, POST de otra página 403 `OrigenNoPermitido`) y `AdminAccesoModulo` para la página y el handler (`AccesoAdmin.RutasSoloAdm`). Si el módulo no está registrado en el `Web.config` de la VM, la página (sin datos) queda a la vista, pero el handler sigue cerrado.
- **Resultado:** `Aceptado` (2xx: el endpoint aceptó la petición, no confirma que el flujo terminó ni que el mensaje llegó), `HttpNoExitoso` (código), `TiempoAgotado`, `FalloRed` (`WebExceptionStatus`), `FalloInterno`, `SinWebhook`, `ConfiguracionInvalida`, o un rechazo antes de enviar (`AvisoInvalido`, `CorreoInvalido`, `CampoDemasiadoLargo`, `EventoDesconocido`, `TipoDesconocido`). Nunca devuelve ni registra el URL; la traza lleva evento, tipo y clase, sin correo, nombre, número ni dato.

- **Pruebas:** `tools/tests/PruebaAvisoTeamsSmoke.cs`, `tools/tests/AvisoTeamsSmoke.cs`, `tools/tests/AvisoNuevaSolicitudSmoke.cs`, `tools/tests/AvisoRevisionSolicitudSmoke.cs` y las secciones AV / AR de `tools/tests/SolicitudesCambioHttpSmoke.cs` y AR de `tools/tests/RevisionSolicitudesIniciativaHttpSmoke.cs` (sin red externa). La llegada real a Teams se comprueba a mano.

### Application Pool

El Application Pool debe utilizar:

- .NET CLR Version `v4.0`;
- pipeline `Integrated`.

`dashboard.html` está configurado como documento predeterminado mediante `Web.config.ejemplo`.

## 6. Conexión y permisos SQL

La configuración de `Web.config` puede utilizar autenticación integrada de Windows o autenticación de SQL Server.

Con autenticación integrada (`Integrated Security=SSPI`), el principal que necesita permisos en SQL Server es la identidad utilizada por el Application Pool, que es un login de Windows: `[SORIANA\CuentaAppPool]`.

Con autenticación SQL (`User ID=PROACTIVANETAD`), los permisos deben asignarse al **login de SQL Server** `[PROACTIVANETAD]`, que no es el usuario de Windows del mismo nombre. Son dos principales distintos aunque coincida el nombre.

Otorgar el permiso al principal equivocado produce un síntoma engañoso: la conexión se abre correctamente, porque el login existe, pero cada llamada devuelve `The EXECUTE permission was denied`. Para evitarlo, otorga sobre el login con el que se conecta el sitio (`SELECT SUSER_SNAME()` ejecutado con esa misma cadena de conexión).

La opción recomendada es otorgar `EXECUTE` sobre el esquema `dbo`:

```sql
GRANT EXECUTE ON SCHEMA::dbo TO [Principal];
```

También pueden otorgarse permisos únicamente sobre los procedimientos necesarios. La lista de abajo cubre SLA y Backlog; **no es completa**: Call Center, Experiencia, QA, QARE, Técnicos, Reasignaciones (`usp_TicketEscalamiento_QA` y `usp_TicketEscalamiento_Detalle`), Análisis, Incidentes, Productividad y Administración usan más procedimientos, varios fuera de `dbo` (`adm`, `inc`, `prod`) (ver los handlers y `App_Code/`).

```sql
GRANT EXECUTE ON dbo.usp_Dash_Catalogos                  TO [Principal];
GRANT EXECUTE ON dbo.usp_Dash_KpisMulti                  TO [Principal];
GRANT EXECUTE ON dbo.usp_Dash_TendenciaMulti             TO [Principal];
GRANT EXECUTE ON dbo.usp_Dash_ProductividadTecnicoMulti  TO [Principal];
GRANT EXECUTE ON dbo.usp_Dash_DistribucionMulti          TO [Principal];
GRANT EXECUTE ON dbo.usp_Dash_DetalleMulti               TO [Principal];

GRANT EXECUTE ON dbo.usp_CorreoBacklog_Catalogos         TO [Principal];
GRANT EXECUTE ON dbo.usp_CorreoBacklog_Principal         TO [Principal];
GRANT EXECUTE ON dbo.usp_CorreoBacklog_Historico         TO [Principal];
GRANT EXECUTE ON dbo.usp_CorreoBacklog_HistoricoPorLider  TO [Principal];
GRANT EXECUTE ON dbo.usp_CorreoBacklog_Datos             TO [Principal];
GRANT EXECUTE ON dbo.usp_TicketIds_Obtener               TO [Principal];
```

No es necesario otorgar `db_owner` para que el tablero funcione. Los procedimientos pertenecen al esquema `dbo` y pueden utilizar ownership chaining para acceder a las tablas y vistas que necesitan.

Quién entra a qué módulo (Incidentes, GLPI y, en transición, Iniciativas) se decide con la autorización central de `sql/53` y `sql/54`: ver [docs/AUTORIZACION_CENTRAL.md](docs/AUTORIZACION_CENTRAL.md).

### Cifrar la cadena de conexión

Si se utiliza autenticación SQL, la contraseña queda en texto plano dentro de `Web.config`. Puede cifrarse esa sección en el propio servidor:

```powershell
cd C:\Windows\Microsoft.NET\Framework64\v4.0.30319
.\aspnet_regiis.exe -pef "connectionStrings" "C:\ruta\del\sitio"
```

## 7. Diagnóstico y troubleshooting

### El sitio abre pero no muestra datos

Revisa primero:

1. Que exista `Web.config` en la raíz del sitio.
2. Que la cadena `TicketsProactivanet` esté configurada correctamente.
3. Que el Application Pool esté usando `.NET CLR v4.0` e `Integrated`.
4. Que ASP.NET esté habilitado en IIS.
5. Que la identidad correcta tenga permisos `EXECUTE` en SQL Server.
6. Que los scripts SQL requeridos se hayan ejecutado.

Si la pestaña Experiencia muestra «Datos de respaldo, no en vivo», `handlers/experiencia.ashx` no respondió: lo que se ve es el corte guardado, no la base.

### Bitácora de errores del servidor

La traza de ASP.NET está apagada en la VM, así que el detalle de los errores va a un archivo: `App_Data/errores-aaaa-mm-dd.jsonl`, uno por día (`App_Code/RegistroErrores.cs`, llamado desde `DashboardHandler.Registrar`). Funciona con la traza apagada; si está encendida, el error también va ahí. El navegador recibe solo un mensaje saneado que termina en «El detalle quedo en la bitacora de errores del servidor.», sin ruta ni detalle.

- **Una línea JSON por error:** fecha, categoría (el handler o la clase), método, ruta del handler, cuenta Windows, parámetros de la URL y la cadena de excepciones (hasta 8) con tipo, mensaje, pila y, si es de SQL Server, número, procedimiento y línea.
- **Dónde:** `App_Data` del sitio, que IIS no sirve (se crea sola si falta), u otra carpeta con `ErroresDirDatos`; esa no debe estar dentro de una carpeta que IIS sirva.
- **Solo archivo.** No hay respaldo en el visor de eventos: escribir ahí exige un origen registrado por un administrador y, sin él, fallaba en silencio. Si el archivo no se puede escribir (permiso, disco), el error se pierde, la respuesta al usuario no cambia y la siguiente línea que sí se escriba empieza con un aviso «N error(es) anterior(es) no se pudieron escribir (ultima falla: …)». Si el sitio se recicla antes, ese conteo se pierde.
- **Tope:** 10 MB por día; al llegar, una línea de aviso y nada más ese día.
- **Retención:** `ErroresDiasRetencion` (omisión 30, hoy incluido; `0` = no borrar; vacía o inválida = 30; máximo 3650). Se purga con el primer error de cada día, una vez por proceso: si no hay errores, no se borra nada. Solo se borran archivos de esa carpeta (sin subcarpetas) cuyo nombre es exactamente `errores-aaaa-mm-dd.jsonl`, por la fecha del nombre; hoy y fechas futuras nunca. Un archivo que no se pueda borrar se salta. Disco máximo: unos 10 MB × días de retención (300 MB con 30).
- **Lo que no se escribe:** formularios, cookies y cabeceras. De la URL, solo los valores de filtros conocidos (fechas, `accion`, `folio`…); de los demás, solo el nombre. Se reemplazan por `***`: los valores de las cadenas de conexión y de las claves de `appSettings` con token, password, secret, clave o webhookurl; contraseñas, usuarios y tokens con su etiqueta; la firma `sig=`; los valores de fila que copia SQL Server (clave duplicada, valor truncado, valor que no se pudo convertir, cuenta de un inicio de sesión fallido); el texto que ASP.NET rechazó por peligroso, y la parte local de los correos (el dominio se queda).
- **Privacidad, lo que sí queda:** la cuenta Windows de quien hizo la petición (IIS también la anota en su log por omisión), los valores de los filtros conocidos (`folio`, `id`) y el texto de mensajes de error propios de procedimientos o de la aplicación, que podría incluir nombres. El archivo es para quien administra el servidor; no se debe compartir completo.
- **Permisos:** la cuenta del Application Pool necesita crear y escribir en `App_Data` (o en la carpeta de `ErroresDirDatos`), y borrar en ella para la retención. Que la cuenta de la VM pueda hacerlo: no verificado.
- **Leerla:** `Get-Content App_Data\errores-2026-12-17.jsonl | ConvertFrom-Json`.

### Probar un endpoint directamente

Por ejemplo:

```text
https://<sitio>/handlers/catalogos.ashx
```

Una respuesta con los catálogos indica que la conexión y permisos básicos funcionan.

Una respuesta con:

```json
{"error":"...","tipo":"..."}
```

indica un error dentro del procesamiento.

Si IIS devuelve una página HTML de error en lugar de JSON, revisa primero la configuración de ASP.NET y el Application Pool.

### Diagnóstico de permisos

Este repositorio **no** incluye un `diagnostico.ashx` general. Para saber con qué login se conecta el sitio y qué permisos tiene, consulta en SQL Server con esa misma cadena de conexión (`SELECT SUSER_SNAME(), USER_NAME(), HAS_PERMS_BY_NAME('dbo.usp_Dash_KpisMulti','OBJECT','EXECUTE')`) y otorga los `GRANT` a ese login.

### Errores frecuentes

| Mensaje | Causa probable |
|---|---|
| `Falta la cadena de conexion 'TicketsProactivanet'` | Falta `Web.config` o la cadena está mal configurada. |
| `Parser Error` / `Could not load type '...'` | No compila `App_Code/`. Habitualmente falta el bloque `<assemblies>` con `System.Web.Extensions` dentro de `<compilation>` en `Web.config` —incluido en `Web.config.ejemplo`—, ya que la directiva `<%@ Assembly %>` de un `.ashx` no se aplica a `App_Code`. También ocurre si la carpeta `App_Code/` no se copió completa. |
| `Login failed for user 'DOMINIO\SERVIDOR$'` | El Application Pool usa `ApplicationPoolIdentity` y SQL Server está en otro servidor. Utiliza una cuenta de dominio o autenticación SQL. |
| `Login failed for user ...` | La identidad del Application Pool no puede autenticarse contra SQL Server. |
| `EXECUTE permission was denied` | Falta `GRANT EXECUTE` o se otorgó al principal equivocado. |
| `Invalid object name 'dbo.vw_Dash_ProductividadBase'` | No se ejecutó `04_dashboard_sla.sql`. |
| `A network-related ... error occurred` | El servidor IIS no puede alcanzar SQL Server. |

Los errores de ASP.NET también pueden consultarse en el Visor de eventos de Windows, en `Registros de Windows → Application`.

## 8. Notas

- Los procedimientos `usp_Dash_*Multi` son los utilizados por los filtros múltiples del tablero y conviven con los procedimientos anteriores de productividad.
- El tablero no requiere Python ni el token de Proactivanet en el servidor IIS.
- El ETL y el servidor web pueden ejecutarse en máquinas diferentes.
- El correo de Backlog comparte parte de la infraestructura SQL utilizada por la pestaña de Backlog.
- Administración (`admin/`): crear y modificar iniciativas **escriben en la base** (`PersistenciaGestionAdmin.Habilitada` = `true`; procedimientos `adm.usp_GestionAdmin_*`). El alta de categorías en Proactivanet **solo valida** (`IntegracionCategoriasProactivanet.Habilitada` = `false`: no hay cliente HTTP).
- El acuse de PO / SO está oculto hasta su aprobación (`AcusesIniciativa.Habilitado` = `false`, y `HABILITADO` en `admin/acuse-iniciativa.js`).
