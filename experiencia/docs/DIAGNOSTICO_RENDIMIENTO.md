# Diagnóstico de rendimiento — Tablero Experiencia al Usuario

Fecha: 2026-11-30 · Rama: `claude-branch` (HEAD `ec18bfe`) · Alcance: solo lectura.

No se modificó código, no se ejecutó SQL contra QA ni producción y no se
midió nada en vivo. Todo lo de este documento sale de leer el código, el
historial y los scripts del repositorio, más una medición del mock guardado
(`experiencia/data/experiencia.mock.json`). Cada hallazgo va marcado como:

- **[C] Confirmado**: se ve en el código o en un archivo del repositorio.
- **[H] Hipótesis**: es plausible, pero falta medirlo (ver §5).

---

## 1. Resumen ejecutivo

1. **Sin TI a TI no explica los 10.4 s de `experiencia.ashx` [C].** El
   navegador pide `experiencia_ti.ashx` **después** de que `experiencia.ashx`
   respondió y se pintó la pestaña (`renderAll(); pedirTIaTI();`, al final de
   `experiencia.js`). En la primera carga de una pestaña, los dos requests
   nunca se traslapan. TI a TI sí suma carga a SQL Server: son dos barridos
   más de la misma población, en cada apertura y en cada refresco de 5 min.
   Esa carga puede competir con las peticiones de **otros** usuarios
   [H, §4.4].
2. **El cuello de botella más probable es SQL Server, en las dos lecturas
   de volumen [H, con evidencia de código fuerte].** `LeerVolumen` lee
   `vw_TBSlotCAT` y `vw_TBMesCAT`. Esas dos vistas agrupan
   `vw_TicketsSlotsBase` / `vw_TicketsMesBase`, que llaman una **función
   escalar por ticket** (`fn_NormalizaCategoria`). Además:
   - **SLOT no tiene filtro [C].** `Slot` es
     `FLOOR(DATEDIFF(DAY, FechaRegistro, hoy)/30.0)` y nunca es NULL. La
     vista recorre todo el historial (~383 mil tickets desde 2025-01-01,
     según `sql/docs/PROPUESTA_qare_tecnicos.md` 4c) y devuelve unos 24
     slots, aunque el tablero solo usa del 0 al 9.
   - **MES filtra con `Anio = @anio` [C].** `Anio` es
     `YEAR(FechaRegistro)`, así que el filtro no aprovecha ningún índice:
     también recorre todo el historial.
   - Un UDF escalar que no se puede expandir dentro de la consulta suele
     impedir el plan en paralelo [H: depende de la versión de SQL Server y
     de `is_inlineable`, §7].
3. **El payload viaja sin comprimir [C].** `experiencia.ashx` escribe el
   JSON tal cual. La compresión dinámica de IIS está apagada en la VM, como
   ya documenta `App_Code/CompresionRespuesta.cs`. El sitio ya tiene la
   pieza que lo resuelve sin tocar el contrato: `CompresionRespuesta.EscribirJson`,
   que hoy usan `analisis.ashx` y los handlers de Admin.
4. **Casi todo el peso del payload son las iniciativas, repetidas [C en el
   mock].** En el mock (1.64 MB), `categorias[].iniciativas` ocupa el 57 %
   del total. Cada iniciativa viaja completa (descripción, observaciones,
   título) en su fila C1 **y** en su fila C2: en promedio 2.02 copias por
   folio. `categorias_por_folio` repite otra vez título y descripción. Los
   3 MB de QA tienen además `vol_tipo`, `efectividad`, más folios y los
   slots que sobran [H: hay que medir el payload real, §5.3].
5. **La pestaña Efectividad vuelve a ejecutar todo `Construir()` [C]**
   (`EfectividadQueries.Construir`). Abrir Experiencia y luego Efectividad
   cuesta dos cargas completas.

**Antes de cambiar nada:** medir con la instrumentación de §5 (o, sin
tocar código, con la pestaña *Timing* de DevTools). Así se sabe cuánto de
los 10.4 s es espera del servidor (TTFB) y cuánto es descarga.

---

## 2. Flujo de carga

```mermaid
sequenceDiagram
    autonumber
    participant U as Navegador (experiencia.js)
    participant E as experiencia.ashx
    participant S as SQL Server
    participant A as experiencia_automatizados.ashx
    participant T as experiencia_ti.ashx

    U->>E: GET (await traer(API_URL))
    Note over E,S: UNA conexión, todo secuencial
    E->>S: LeerVolumen vw_TBSlotCAT (sin WHERE)
    E->>S: LeerVolumen vw_TBMesCAT WHERE Anio=@anio
    Note over E: Replegar x4 (memoria)
    E->>S: OBJECT_ID ExpTicketsReduce
    E->>S: LeerIniciativas (vw_ProblemCategoria + Problem + ...)
    E->>S: MAX(FechaUltimaCargaDW) FROM dbo.Tickets
    E->>S: Directorio: CatCategoriaDueno, CatPersona
    E->>S: LeerIniciativasSinCategoria (Problem NOT EXISTS ...)
    E->>S: Efectividad: OBJECT_ID, TOP 1 Corrida, ExpEfectividad
    Note over E: ArmarCalendario / ArmarCategorias / ArmarCategoriasV2 / Catalogos
    Note over E: JavaScriptSerializer.Serialize (sin gzip)
    E-->>U: ~3 MB JSON
    Note over U: resp.json() → P
    U->>U: fillPO/fillSO + renderAll() (1er render, volumen completo)
    U->>A: pedirAutomatizados(modo) dentro de renderAll
    U->>T: pedirTIaTI() (después del 1er render)
    T->>S: LeerTIaTI SLOT (vw_TicketsSlotsBase ⨝ dbo.Tickets, sin WHERE de slot)
    T->>S: LeerTIaTI MES (vw_TicketsMesBase ⨝ dbo.Tickets, Anio=@anio)
    T-->>U: JSON pequeño
    Note over U: limpiarTIaTI() → ponerTIaTI(true) → aplicarTipoRegistro
    U->>U: renderAll() (2º render, Sin TI a TI)
    U->>A: pedirAutomatizados (nueva llave "|ti=excluir")
```

Si no se puede ver el diagrama: el primer request bloquea todo, el primer
render espera la respuesta completa, y TI a TI y los automatizados salen
después. Los segundos automatizados salen hasta que llega TI a TI.

### 2.1 Llamadas HTTP

| # | Llamada | Cuándo | Secuencia | Fuente |
|---|---|---|---|---|
| 1 | `experiencia.html/.css/.js` | Al montar la pestaña (`moduloEmbebido`) | Estático | `dashboard.js` |
| 2 | `admin_sesion.ashx` | Al montar el tablero | Independiente | dashboard |
| 3 | `experiencia.ashx?anio=` | Al montar, primer `await` | **Bloquea el primer render** | `experiencia.js` (`traer(API_URL)`) |
| 4 | `experiencia_automatizados.ashx` | Dentro de `renderAll()`, una vez por llave (modo, tipo, ti) | Después de 3 | `pedirAutomatizados` |
| 5 | `experiencia_ti.ashx?anio=` | Después del primer `renderAll()` | Después de 3; concurrente con 4 | `pedirTIaTI` |
| 6 | `experiencia_automatizados.ashx …&ti=excluir` | Cuando llega 5 y se aplica Sin TI a TI | Después de 5 | `renderAll` → `pedirAutomatizados` |
| 7 | `experiencia_exportar.ashx` | Solo al descargar | A pedido | `pedirTicketsExport` |
| 8 | `data/experiencia.mock.json` | Solo si falla 3 | Respaldo | `traer(MOCK_URL)` |

**Refresco automático [C]:** cada 5 min (`RefrescoAuto.INTERVALO_DATOS =
300000`), y solo si la pestaña está a la vista. Vuelve a pedir 3; después
`adoptarDatos` lanza 5 (`pedirTIaTI(true)`) y 4 en modo fondo. Cada 5 min
se repiten **cuatro** barridos completos (dos de 3 y dos de 5) por cada
usuario que tenga la pestaña abierta.

### 2.2 Qué pasa al cambiar algo en la pestaña [C]

| Acción | HTTP | Trabajo en el navegador |
|---|---|---|
| Director / PO / Manager / SO | Ninguno (los automatizados se filtran en memoria con `automatizadosDe`) | `renderAll()` completo |
| «Ver por» SLOT ↔ Mes | Automatizados, solo la primera vez por modo | `renderAll()` |
| Tipo de registro | Automatizados, una vez por (modo, tipo, ti) | `aplicarTipoRegistro` (recalcula los campos de **todas** las categorías) + `renderAll()` |
| Botón TI a TI | Automatizados, una vez por llave | `aplicarTipoRegistro` + `renderAll()` |
| Limpiar | Ninguno | `limpiarTIaTI` + `renderAll()` |
| Descargar | `experiencia_exportar.ashx` | Arma el XLSX con SheetJS |

Los filtros no vuelven a pedir `experiencia.ashx`: todo se recalcula en el
navegador. El costo de un cambio de filtro es solo de JS y DOM.

### 2.3 Dónde se procesa cada cosa

| Capa | Qué hace |
|---|---|
| SQL Server | Agregado de volumen por (periodo, categoría, Aplica, TipoRelación) con tres UDF disponibles por fila; iniciativas (vista con abanico); catálogos de dueños; efectividad ya calculada; TI a TI (JOIN + CASE + LIKE por fila). |
| C# | Repliegue C1 / C1&C2 (`Replegar` x4), dedupe de iniciativas, semáforos, armado de `categorias`, `categorias_v2`, `categorias_por_folio`, calendario y catálogos; serialización con `JavaScriptSerializer`. |
| JavaScript | Filtros de dueños, tipo de registro y resta de TI a TI (`camposVolumenTipo`), KPIs, pronóstico, cinco gráficas Chart.js, tablas de árbol (detalle, sin iniciativa, histórico), Vencidas / Activas, resumen. |

---

## 3. Inventario de consultas y operaciones

### 3.1 `ExperienciaQueries.Construir()` — todo en una conexión, en serie [C]

| Paso | SQL o proceso | Población | Costo esperado |
|---|---|---|---|
| `cn.Open()` | Conexión del pool | — | Bajo (ms) [H] |
| `LeerVolumen` SLOT | `SELECT Slot, [Categoria V2], SUM(...) FROM dbo.vw_TBSlotCAT GROUP BY Slot, [Categoria V2]` | **Todo el historial** (sin filtro de slot) → `vw_TicketsSlotsBase` → `vw_Tickets` | **Alto** [H] |
| `LeerVolumen` MES | Igual sobre `dbo.vw_TBMesCAT WHERE Anio = @anio` | El filtro no usa índices (`YEAR(FechaRegistro)`): todo el historial | **Alto** [H] |
| `Replegar` x4 | Diccionarios en memoria | Miles de filas | Bajo |
| `TieneTicketsReduceCalculado` | `OBJECT_ID(...)` | — | Una ida y vuelta (ms) |
| `LeerIniciativas` | `vw_ProblemCategoria ⨝ Problem ⟕ CatPrefijoProblem ⟕ ExpTicketsReduce WHERE VigenteEnOrigen = 1` | Iniciativas × **abanico** de la vista (28x en «Soria», según el comentario del código); se deduplica en C# | Medio [H]; trae `Descripcion`/`Observaciones` largas por cada copia |
| `LeerFechaCorte` | `SELECT MAX(FechaUltimaCargaDW) FROM dbo.Tickets` | Toda la tabla si no hay índice en la columna | Bajo a medio [H] |
| `DirectorioOrganizacional.Cargar` | `CatCategoriaDueno` + `CatPersona WHERE VigenteEnOrigen = 1` | Catálogos chicos | Bajo |
| `AlinearDuenos` | Memoria | — | Bajo |
| `LeerIniciativasSinCategoria` | `Problem ⟕ CatPrefijoProblem WHERE … NOT EXISTS (ProblemCategoria …)` | Problems vigentes | Bajo a medio |
| `LeerEfectividad` | `OBJECT_ID` x2, `TOP 1 … ORDER BY Id DESC`, `ExpEfectividad WHERE Orden IN (14,15)` | Tabla ya calculada | Bajo |
| `ArmarCalendario` | Memoria | — | Despreciable |
| `ArmarCategorias` | Memoria: `Acumular` x4, índices por C1/C1C2, iniciativas por rama | ~300 filas C1/C2 × iniciativas | Bajo a medio (crea muchos `Dictionary`) |
| `ArmarCategoriasV2` | Memoria | ~900 rutas | Bajo |
| `ArmarCatalogos` | Memoria | — | Despreciable |
| Serialización | `JavaScriptSerializer.Serialize` de ~3 MB (`Dictionary<string,object>` anidados) | — | Medio (cientos de ms) [H] |
| Escritura | `Response.Write` sin gzip | ~3 MB | Depende de la red [H] |

Son 11 a 13 idas y vueltas a SQL Server. Ninguna corre en paralelo.

### 3.2 `ExperienciaQueries.TIaTI()` — una conexión, en serie [C]

| Paso | SQL | Notas |
|---|---|---|
| Lectura SLOT | `vw_TicketsSlotsBase b ⨝ dbo.Tickets t ON CodigoTicket CROSS APPLY (Clase) WHERE Clase <> 0 GROUP BY b.Slot, b.CategoriaV2` | Sin filtro de slot: todo el historial. `Clase` usa `b.C1`, que es `fn_CategoriaC1` (anida `fn_NormalizaCategoria`), y `b.CategoriaV2`, que es otro UDF. |
| Lectura MES | Igual sobre `vw_TicketsMesBase … AND b.Anio = @anio` | El filtro no usa índices |
| JOIN `dbo.Tickets` | Por `CodigoTicket` (la llave, según el comentario del código) | Uno a uno; el costo es el acceso a `Cliente`/`Tienda` |
| `CROSS APPLY` Clase | `CASE` con `COLLATE … CI_AI`, `LIKE '%OAT%'` y 5 `LIKE` de tienda **por fila** | Solo CPU; `LIKE '%…%'` no puede usar índices |
| Ensamblado | `Replegar` x4 + `SeriesTIaTI` | Bajo |
| Transferencia y JS | JSON chico (solo categorías con TI) | Bajo; el costo en el navegador es el **segundo `renderAll()`** |

Timeout de 120 s por comando (`TIMEOUT_TI_SEGUNDOS`). El propio código
asume que puede tardar.

### 3.3 Trabajo repetido

| Repetición | Evidencia | Clasificación |
|---|---|---|
| Cuatro barridos completos de tickets por apertura (2 de volumen + 2 de TI a TI) | §3.1 y §3.2 | [C] |
| Lo mismo cada 5 min por usuario con la pestaña a la vista | `refresco-auto.js`, `adoptarDatos` | [C] |
| La pestaña Efectividad repite `Construir()` completo | `EfectividadQueries.cs:63` | [C] |
| Slots 10 a ~23 que se leen, agregan, serializan y viajan sin usarse | `LeerVolumen(..., 0)` sin `WHERE`; el JS solo lee `slot_nums` 0–9 | [C] en código; magnitud [H] |
| Iniciativas con texto largo duplicadas por nivel C1 y C2, y otra vez en `categorias_por_folio` | Medición del mock (§6) | [C] |
| Dos `renderAll()` completos al abrir (antes y después de TI a TI) | `pedirTIaTI` → `renderAll()` | [C] |

---

## 4. Análisis del cuello de botella

### 4.1 ¿Dónde se van los 10.4 s?

En DevTools, la columna *Time* suma **cola + espera del servidor (TTFB) +
descarga**. Sin abrir *Timing* no se sabe cuánto es cada parte. Hay dos
escenarios:

- **Si el TTFB es casi todo (≥ 8 s):** es SQL o C#. Por el código, lo más
  probable son las dos `LeerVolumen` [H1].
- **Si la descarga es importante:** son los ~3 MB sin gzip. En LAN 3 MB
  bajan en menos de 1 s; por VPN pueden ser varios segundos [H2].

### 4.2 Por qué las lecturas de volumen son las sospechosas [H1]

- Recorren **todo el historial** dos veces: SLOT sin filtro y MES con un
  filtro que no usa índices [C].
- Cada fila pasa por `fn_NormalizaCategoria`, un UDF escalar. El
  comentario de `ExperienciaQueries.cs` (líneas 63-69) ya lo identificó:
  *«un UDF escalar no inlineado se invoca una vez por fila y además
  serializa el plan»* [C, es documentación del propio repositorio].
- `vw_Tickets` calcula `Slot` con `SYSUTCDATETIME()` (`DASHBOARD.md`
  §Slot). Esa función no es determinista y el filtro sobre `Slot` tampoco
  puede usar índices [C, sobre el texto recuperado de la vista].
- Las dos lecturas van en serie: el tiempo total es la **suma** [C].

### 4.3 Otros costos en el servidor [H3]

- `LeerIniciativas` trae las copias del abanico de `vw_ProblemCategoria`
  con `Descripcion`/`Observaciones` en cada una, y luego las descarta en C#.
- Serializar ~3 MB de diccionarios con `JavaScriptSerializer` usa
  reflexión, es lento y genera mucha basura; el orden esperado son cientos
  de ms.

### 4.4 ¿TI a TI satura SQL Server? [H4]

- **En la misma pestaña, no se traslapa con el primer request [C].**
- **Entre usuarios, sí puede coincidir.** Las dos lecturas de TI a TI son
  tan caras como las de volumen o más: los mismos UDF, más `fn_CategoriaC1`,
  más el JOIN a `dbo.Tickets`, más los `LIKE` por fila. Si dos usuarios
  abren o refrescan a la vez, la consulta TI a TI de uno compite por CPU,
  `tempdb` y memoria de grant con `experiencia.ashx` del otro.
- Con Sin TI a TI por defecto, **toda** apertura y **todo** refresco lanza
  TI a TI. Antes de ese cambio también se pedía siempre (`pedirTIaTI()` ya
  estaba al montar); lo nuevo es el segundo render y el segundo request de
  automatizados.

Cómo comprobarlo, con aprobación (§7.4): `sys.dm_exec_query_stats` (CPU y
tiempo de cada texto) y `sys.dm_os_waiting_tasks` mientras se abre la
pestaña.

### 4.5 Navegador [H5]

- `resp.json()` de 3 MB: decenas a cientos de ms.
- Cada `renderAll()` destruye y vuelve a crear las gráficas Chart.js (Evolución,
  dona, histórico...) y reescribe con `innerHTML` las tablas de árbol
  completas (detalle, sin iniciativa, histórico), aunque no estén a la vista.
- El segundo `renderAll()` repite todo. Con Sin TI a TI solo cambian las
  cifras de volumen, pero se reconstruye también lo que no depende de ellas.

---

## 5. Instrumentación propuesta (temporal, apagada por omisión)

**Principio:** que no cambie el contrato JSON y que no salga nada sensible.
Los tiempos viajan en el encabezado estándar `Server-Timing`. DevTools lo
muestra en la pestaña *Timing* y JS lo lee en
`PerformanceResourceTiming.serverTiming`.

### 5.1 Cómo se enciende

Hacen falta **las dos** condiciones:

1. `Web.config` → `<add key="Diagnostico.Experiencia" value="1"/>`. Por
   omisión está ausente, es decir, apagado; producción no se entera.
2. La petición trae `?diag=1` (el JS la agrega solo si
   `localStorage.expDiag === '1'`).

Sin las dos, no se crea ningún `Stopwatch` ni se escribe nada.

### 5.2 Servidor (C#)

Una clase chica nueva en `App_Code` (por ejemplo `DiagnosticoTiempos`) que
junta tramos `(nombre, ms, filas)`:

```csharp
// Esbozo, NO aplicado.
var diag = DiagnosticoTiempos.Desde(context.Request, "Diagnostico.Experiencia"); // null si apagado
using (diag?.Tramo("total"))
{
    ...
    using (diag?.Tramo("cn_open")) cn.Open();

    // Dentro de LeerVolumen (y LeerTIaTI), para separar ejecución y lectura:
    var t0 = Stopwatch.StartNew();
    using (var rd = cmd.ExecuteReader())           // ≈ ejecución SQL hasta la 1ª fila
    {
        diag?.Agregar("vol_slot_exec", t0.ElapsedMilliseconds);
        var t1 = Stopwatch.StartNew(); int n = 0;
        while (rd.Read()) { n++; ... }              // lectura del SqlDataReader
        diag?.Agregar("vol_slot_read", t1.ElapsedMilliseconds, n);
    }
}
// Serialización: medir Serialize() y luego, ANTES de Response.Write:
context.Response.AppendHeader("Server-Timing", diag.Encabezado());
// p. ej.  vol_slot_exec;dur=6123, vol_slot_read;dur=40;desc="filas=4210", ...
```

Tramos a medir:

| Tramo | Dónde |
|---|---|
| `cn_open` | `Construir`, `TIaTI` |
| `vol_slot_exec` / `vol_slot_read` (+filas) | `LeerVolumen` SLOT |
| `vol_mes_exec` / `vol_mes_read` (+filas) | `LeerVolumen` MES |
| `replegar` | Los cuatro `Replegar` |
| `ini_exec` / `ini_read` (+filas leídas y conservadas) | `LeerIniciativasDe` (mide el abanico) |
| `corte` | `ExperienciaResumen.LeerSello`: MAX y COUNT de `dbo.Tickets` (con el resumen activo, `usp_Exp_ResumenVigente`); también es la llave de la caché |
| `dir` | `DirectorioOrganizacional.Cargar` |
| `sueltas` (+filas) | `LeerIniciativasSinCategoria` |
| `efect` (+filas) | `LeerEfectividad` |
| `cal`, `cat`, `cat_v2`, `catalogos` | `Armar*` |
| `serialize` (+bytes) | Handler |
| `total` | Handler |
| `vol_comb_exec/read` | `LeerVolumenPrincipal`: SLOT + mes en una pasada (`LECTURA_COMBINADA`); `vol_res_slot/mes_*` si sale del resumen; `vol_slot/mes_*` si cae a las lecturas de antes |
| `ti_exec/read`, `ti_armar` | `TIaTI` (una pasada); `ti_res_*` del resumen; `ti_orig_slot/mes_*` las de antes |
| `exp_cache`, `exp_fuente`, `exp_resumen` (sin duración) | Caché (hit/miss/wait/bypass/off), de dónde salió el volumen (resumen/combinada/una-pasada/original, `-tras-errorN` si la anterior no pudo correr) y por qué sí o no el resumen (ok/apagado/sin_publicar/invalidada/version/regla/definicion/sello/errorN) |

Además, **una** línea en la traza de ASP.NET (`DashboardHandler.Registrar` o
`System.Diagnostics.Trace`) con los mismos tramos, solo con el modo
encendido. **Nunca** se escriben folios, nombres, categorías, la cadena de
conexión ni el texto SQL: solo nombre de tramo, ms, número de filas y bytes.

### 5.3 Navegador (JS)

Va detrás de `localStorage.expDiag === '1'`:

```js
// Esbozo, NO aplicado.
const DIAG = localStorage.getItem('expDiag') === '1';
// 1) red: tras traer(API_URL)
const e = performance.getEntriesByName(urlConDiag).pop();
//    e.responseStart - e.requestStart  → espera del servidor (TTFB)
//    e.responseEnd   - e.responseStart → descarga
//    e.encodedBodySize / e.decodedBodySize → bytes en el cable / sin comprimir
//    e.serverTiming → tramos del servidor
// 2) parseo: medir await resp.json() con performance.now() dentro de traer()
// 3) renders: performance.mark/measure alrededor del 1er renderAll() y del
//    renderAll() que dispara pedirTIaTI; console.table con todo.
```

Para el tamaño por llave sin tocar el contrato, en consola con `P` cargado:
`Object.keys(P).map(k => [k, JSON.stringify(P[k]).length])`. Lo mismo para
`categorias[].iniciativas` y para las llaves de `vol_slot` (¿llegan slots
mayores que 9?).

### 5.3bis Implementado (fase 1)

Lo de §5.1–5.3 ya está en el código: `App_Code/DiagnosticoTiempos.cs`, las
sobrecargas `Construir(anio, diag)` y `TIaTI(anio, diag)`, los dos handlers
y el bloque `DIAGNOSTICO` de `experiencia.js`.

**Línea base medida (localhost, DevTools):** `experiencia.ashx` tarda
10 200 ms esperando al servidor y 17 ms en la descarga; `experiencia_ti.ashx`
tarda 14 410 ms esperando y 0.7 ms en la descarga. **Los dos son tiempo de
servidor**, así que §4.1-H2 (descarga) queda descartado en local.

Para encenderlo en local:

1. En el `Web.config` local, dentro de `appSettings`:
   `<add key="Diagnostico.Experiencia" value="1" />`.
2. En la consola del navegador: `localStorage.setItem('expDiag','1')`, y
   recargar.
3. Revisar DevTools → Network → `experiencia.ashx` / `experiencia_ti.ashx` →
   *Timing* (sección *Server Timing*), o `console.table(ExperienciaDiag)`.

Para apagarlo: `localStorage.removeItem('expDiag')` y quitar la llave.

| Request | Tramos (`Server-Timing`) |
|---|---|
| `experiencia.ashx` | `cn_open`, `corte`, `vol_comb_exec`, `vol_comb_read` (filas de SLOT y mes juntas), `replegar` (filas), `ini_check`, `ini_exec`, `ini_read` (filas leídas, con el abanico), `ini` (filas conservadas), `dir`, `alinear`, `sueltas` (filas), `efect` (filas), `cal`, `folio` (folios), `cat` (filas), `cat_v2` (filas), `resto`, `serializar` (bytes), `total` |
| `experiencia_ti.ashx` | `cn_open`, `ti_sello`, `ti_exec`, `ti_read` (filas de SLOT y mes juntas: una sola lectura), `ti_armar`, `total` (incluye la serialización de `DashboardHandler.Responder`); `exp_cache`, `exp_fuente`, `exp_resumen` |
| Navegador | `<archivo> fetch`, `json`, `espera_servidor`, `descarga` (bytes), `srv:<tramo>`, `renderAll #n` (marca si ya va Sin TI a TI) |

`*_exec` es lo que tarda `ExecuteReader` hasta la primera fila (ejecución
en SQL Server); `*_read` es recorrer el reader. En una consulta con
`GROUP BY` casi todo el trabajo cae en `_exec`.

### 5.4 Medición sin tocar código (Fase 0)

- DevTools → Network → `experiencia.ashx` → **Timing**: *Waiting for
  server response* contra *Content Download*. Basta para separar §4.1.
- Network → ver la columna *Size* contra *Content* (transferido y
  descomprimido): debe confirmar que hoy no hay gzip.

---

## 6. Análisis del payload

### 6.1 Medición sobre el mock (corte del 2026-09, 1 644 120 bytes) [C]

| Llave | Bytes | % |
|---|---:|---:|
| `categorias` (285 filas: 70 C1 + 215 C2) | 1 111 584 | 67.6 % |
| ↳ de eso, `iniciativas` embebidas | 933 216 | 56.8 % del total |
| `categorias_v2` (874 rutas) | 320 068 | 19.5 % |
| `categorias_por_folio` (701 folios) | 209 865 | 12.8 % |
| Resto (calendario, catálogos, metadatos) | < 3 000 | < 0.2 % |

- **1 297 iniciativas embebidas para 643 folios únicos: 2.02 copias por
  folio.** Cada copia lleva las 24 llaves completas, incluidas
  `descripcion`, `observaciones` y `titulo_problem` (unos 218 KB solo de
  texto largo).
- `categorias_por_folio` repite `titulo_problem` y `descripcion` en cada
  entrada (folio, ruta): unos 88 KB más.
- En `categorias_v2`, la mitad del peso son textos que se repiten en cada
  fila: `categoria` (54 KB) y los cuatro dueños (unos 94 KB).

### 6.2 Lo que cambió desde el mock [C en código]

- `vol_tipo` (inc/req × slot/mes) en las 1 100+ filas: tres mapas de serie
  por fila en lugar de uno.
- `vol_slot` con **todos** los slots del historial: el mock solo trae del 0
  al 9 porque venía del Excel; el SQL en vivo no filtra.
- `efectividad.filas`, `iniciativas_sin_categoria` (más llaves por
  iniciativa: `f_creacion`, `control_fecha`), `meta`.
- Más folios y más rutas desde septiembre.

La suma explica que el mock pase de 1.6 MB a unos 3 MB [H: confirmar con
§5.3].

### 6.3 Qué usa `experiencia.js`

- `vol_slot`: solo los slots de `P.slot_nums` (0–9) y `'0'` [C, grep].
- Iniciativas: `descripcion`, `observaciones` y `titulo_problem` solo se
  usan en el modal o tooltip de una iniciativa (`data-desc`, `obs`) y en el
  popup por folio (`entradas[0].descripcion`) [C]. Se mandan en cada copia.
- No se encontraron llaves de primer nivel que no se lean; `tickets_detalle`
  ya no viaja en el handler en vivo.

**No se propone cambiar el contrato en esta fase.** Las ideas de §8.4 lo
cambiarían y requieren aprobación.

### 6.4 Renders

- Cada `renderAll()` repinta 5 tarjetas, 3 o más gráficas (`new Chart`) y
  las tablas de árbol con `innerHTML`, aunque la subpestaña no esté a la
  vista.
- `aplicarTipoRegistro` recalcula los campos de volumen de todas las
  categorías (`camposVolumenTipo`) en cada cambio de tipo o de TI a TI.
- El segundo render de Sin TI a TI cambia cifras, pero reconstruye todo.

---

## 7. Hallazgos SQL

### 7.1 Objetos y funciones

| Objeto | Definición disponible | Qué cuesta |
|---|---|---|
| `dbo.vw_Tickets` | Texto recuperado, no idéntico byte a byte (`DASHBOARD.md`); `Slot = FLOOR(DATEDIFF(DAY, FechaRegistro, DATEADD(HOUR,-6,SYSUTCDATETIME()))/30.0)` | `Slot` no es determinista y el filtro no puede usar índices |
| `dbo.vw_TicketsSlotsBase` | Copia en `tools/tests/VolumenTiposVistasSqlLocalDbSmoke.cs` | 3 UDF escalares por fila (`fn_NormalizaCategoria`, `fn_CategoriaC1`, `fn_CategoriaC1C2`); `WHERE Slot IS NOT NULL` no descarta nada |
| `dbo.vw_TBSlotCAT` | Misma copia | `GROUP BY Slot, CategoriaV2, Aplica, TipoRelacion` sobre la base |
| `dbo.vw_TicketsMesBase` / `vw_TBMesCAT` | **Réplica**: `09_slots_por_mes.sql` no está en el repo | `Anio = YEAR(FechaRegistro)` |
| `dbo.vw_ProblemCategoria` | No está en el repo; el comportamiento sale de los comentarios del código | Abanico por el LEFT JOIN a `CatCategoriaDueno` por C1; además tiene columnas COUNT contra `dbo.Tickets` que **no** se seleccionan (el optimizador debería eliminarlas [H]) |
| `fn_NormalizaCategoria` | Copia | `LTRIM(RTRIM(REPLACE(...)))` con `DECLARE`: es un candidato para expandirse dentro de la consulta (SQL 2019+), pero hay que verificarlo |
| `fn_CategoriaC1` / `fn_CategoriaC1C2` | Copia | Anidan `fn_NormalizaCategoria` y usan `IF` y varios `RETURN` |

### 7.2 Riesgos del plan

- **Plan en serie [H].** Con UDF escalares que no se expanden, SQL Server
  marca `NonParallelPlanReason = TSQLUserDefinedFunctionsNotParallelizable`.
  Si se expanden (2019+, compatibilidad ≥ 150 y `is_inlineable = 1`), el
  problema desaparece. Hay que verificar la versión, el nivel de
  compatibilidad y `sys.sql_modules.is_inlineable`.
- **Recorridos completos [C/H].** Ningún filtro de las cuatro lecturas
  puede usar un índice. Aunque exista un índice en
  `dbo.Tickets(FechaRegistro)`, hoy no se aprovecha.
- **Agregación repetida [C].** La misma población se agrupa cuatro veces
  (volumen SLOT y MES, TI a TI SLOT y MES) con casi las mismas llaves.
- **Ventanas demasiado grandes [C].** SLOT lee unos 24 slots y se usan 10
  (≈ 42 %). MES lee todo el historial para quedarse con un año (con datos
  desde 2025-01-01, el año en curso es ≈ la mitad).

### 7.3 Índices: solo con justificación

| Índice | Qué operación ayudaría | Condición |
|---|---|---|
| `dbo.Tickets (FechaRegistro) INCLUDE (Categoria, Tipo, TipoRelacion)` | Las cuatro lecturas, **solo si** el predicado pasa a ser un rango sobre `FechaRegistro` (§8.2-P4) | Sin ese cambio no sirve de nada |
| `dbo.Tickets (FechaUltimaCargaDW)` | `ExperienciaResumen.LeerSello` (`MAX` pasa a ser una búsqueda) | Solo si §5 muestra que `corte` pesa |
| Ninguno para `CROSS APPLY` de TI a TI | `LIKE '%OAT%'` no puede usar índices | La clase se calcularía en el ETL (§8.4-S4) |

No se propone crear ninguno ahora.

### 7.4 Consultas de diagnóstico (solo propuesta; **no** ejecutadas)

Para correr en QA **con aprobación**, por quien la dé:

- Plan real (*Include Actual Execution Plan*) de los cuatro `SELECT` (texto
  de `LeerVolumen` y `ConsultaTIaTI`): ver filas por operador, *Compute
  Scalar* con UDF, `NonParallelPlanReason` y si el filtro de `Slot` se
  aplica antes o después de las UDF.
- `SELECT SERVERPROPERTY('ProductVersion')`, `compatibility_level` de la
  base y `is_inlineable` de las tres funciones.
- `sys.dm_exec_query_stats` filtrado por el texto de esas consultas: CPU,
  lecturas y duración promedio.
- La definición actual de `dbo.vw_Tickets`, `vw_TicketsMesBase` y
  `vw_TBMesCAT` (`OBJECT_DEFINITION`): cerraría las réplicas de §7.1.
- `SELECT MAX(Slot), COUNT(*) FROM dbo.vw_Tickets`: confirma cuántos slots
  se leen de más.

---

## 8. Oportunidades de optimización priorizadas

En cada propuesta: problema, evidencia, cambio, beneficio, riesgo, archivos
y cómo probarlo.

### 8.1 Impacto alto / riesgo bajo

**P1 — gzip en `experiencia.ashx` (y `experiencia_ti.ashx`, `efectividad.ashx`).**
- *Problema:* ~3 MB sin comprimir. *Evidencia:* [C], §1.3.
- *Cambio:* `CompresionRespuesta.EscribirJson(context, cuerpo)` en lugar de
  `Response.Write`. El cuerpo es idéntico y el contrato no cambia.
- *Beneficio:* menos bytes en el cable. Un JSON con llaves repetidas suele
  comprimir entre 8 y 12 veces [H]: de 3 MB a unos 300 KB. Pesa en VPN.
- *Riesgo:* CPU de gzip (decenas de ms). El navegador descomprime solo. El
  helper ya está probado en 3 handlers (`CompresionRespuestaSmoke.cs`).
- *Archivos:* `handlers/experiencia.ashx` (y opcionalmente los otros dos).
- *Prueba:* DevTools: *Size* ≪ *Content* y `Content-Encoding: gzip`;
  comparar el JSON descomprimido byte a byte con el de antes; correr las
  pruebas JS de Experiencia.

**P2 — Instrumentación de §5 (requisito para lo demás).**
- *Beneficio:* convierte H1–H5 en datos. *Riesgo:* nulo si está apagada.
- *Archivos:* `App_Code` (clase nueva), `ExperienciaQueries.cs`,
  `ExperienciaTIaTI.cs`, los dos handlers y `experiencia.js` (detrás del
  flag).
- *Prueba:* encendida en LocalDB/IIS Express; apagada, que no aparezca
  ningún encabezado `Server-Timing`.

**P3 — Leer solo los slots 0–9 (`WHERE Slot < 10`) en `LeerVolumen` SLOT y en `ConsultaTIaTI` SLOT.**
- *Problema:* se leen y se mandan slots que nadie usa. *Evidencia:* [C]
  en el código; magnitud [H].
- *Cambio:* agregar el filtro con `SLOTS` como parámetro. Ninguna llave del
  JSON cambia; `vol_slot` solo deja de traer valores 10+.
- *Beneficio:* menos filas en el `GROUP BY` y en el payload. Si el plan
  filtra **antes** de calcular las UDF (hay que verlo en el plan),
  ≈ −58 % del trabajo de la lectura SLOT [H].
- *Riesgo:* bajo. Hay que confirmar que ningún consumidor lee slots
  ≥ 10: el grep de `experiencia.js` no encontró ninguno, y
  `ExperienciaVolumetria` solo usa el 0. Efectividad reusa `Construir` y
  no lee `vol_slot` [H: revisar].
- *Archivos:* `ExperienciaQueries.cs`, `ExperienciaTIaTI.cs`.
- *Prueba:* `VolumenTiposVistasSqlLocalDbSmoke`, `TiATiSqlLocalDbSmoke`
  (LocalDB) y un script que compare el payload de antes y de después para
  los slots 0–9: deben ser idénticos.

### 8.2 Impacto alto / riesgo medio

**P4 — Ventana por `FechaRegistro` que use índices (volumen y TI a TI).**
- *Problema:* MES y SLOT recorren todo el historial. *Evidencia:* [C].
- *Cambio:* leer `vw_TicketsSlotsBase` / `vw_TicketsMesBase` con
  `WHERE FechaRegistro >= @desde AND FechaRegistro < @hasta` y hacer el
  `GROUP BY` en el texto de C#. Para MES, `@desde/@hasta` = año pedido;
  para SLOT, `hoy - 300 días` con un día de margen, sin dejar de agrupar
  por `Slot`.
- *Beneficio:* MES lee solo el año. Con un índice en `FechaRegistro`
  (§7.3), además deja de recorrer la tabla completa.
- *Riesgo:* medio. Duplica en C# los `CASE` de columnas de las vistas
  `CAT`; si alguien cambia la vista, las dos versiones se separan. Por eso
  hace falta una prueba de equivalencia contra la vista.
- *Archivos:* `ExperienciaQueries.cs`, `ExperienciaTIaTI.cs`.
- *Prueba:* misma prueba en LocalDB y, con aprobación, comparar en QA el
  resultado viejo contra el nuevo.

**P5 — Leer SLOT y MES en paralelo (dos conexiones).**
- *Cambio:* `LeerVolumen` SLOT y MES en dos `Task` con su propia conexión.
  Lo mismo dentro de `TIaTI`.
- *Beneficio:* el tiempo total pasa a ser el **máximo** y no la suma:
  ≈ −40 a −50 % de TTFB si dominan esas dos [H].
- *Riesgo:* el doble de concurrencia por usuario contra SQL Server. Si §4.4
  confirma que hay contención, **empeora** el caso con varios usuarios.
  Solo conviene después de P3/P4.
- *Archivos:* `ExperienciaQueries.cs`, `ExperienciaTIaTI.cs`.

**P6 — Efectividad sin volver a ejecutar `Construir()` completo.**
- *Problema:* la pestaña Efectividad cuesta otra carga completa [C].
- *Cambio:* separar la parte de `Construir` que da el universo de
  categorías y dueños sin leer iniciativas ni efectividad dos veces, o
  reusar el resultado entre pestañas. Esto último sería caché, y está
  **fuera** de esta fase.
- *Riesgo:* medio, por la equivalencia de cifras con la tarjeta (esa es la
  razón por la que hoy se reusa).
- *Archivos:* `EfectividadQueries.cs`, `ExperienciaQueries.cs`.

### 8.3 Impacto medio / riesgo bajo

- **P7 — Segundo render más barato.** Que lo que cambia con TI a TI se
  repinte sin reconstruir lo que no depende del volumen, y que las tablas
  de subpestañas ocultas se pinten al mostrarse. Archivo: `experiencia.js`.
  Riesgo bajo a medio por la cantidad de pruebas headless. Medir antes con
  §5.3.
- **P8 — Quitar idas y vueltas triviales.** `TieneTicketsReduceCalculado`
  y los dos `OBJECT_ID` de efectividad podrían ser un solo `SELECT` con los
  tres `OBJECT_ID`. Ahorra unos ms por carga.
- **P9 — Serialización.** Medir `serialize` (§5). Si pesa más de 0.5 s,
  escribir con `StringBuilder` con capacidad inicial y serializar una sola
  vez. Cambiar de serializador es un cambio mayor.
- **P10 — Refresco.** Que el refresco de 5 min no relance TI a TI si el
  año no cambió y el sello (`meta`) es el mismo. Requiere decidir qué tan
  frescos deben ser los datos de TI a TI; no es caché de respuesta, pero
  conviene validarlo.

### 8.4 Estructurales (requieren cambios SQL con aprobación)

- **S1 — Sacar `fn_NormalizaCategoria` de la ruta por fila.** Poner su
  expresión dentro de las vistas base (es un `LTRIM(RTRIM(REPLACE(...)))`)
  o en una columna calculada y persistida de `dbo.Tickets`. Habilita planes
  en paralelo y quita millones de llamadas a UDF. Es lo que más rinde en
  SQL [H hasta ver el plan].
- **S2 — Columna de categoría normalizada e índice** `(FechaRegistro)
  INCLUDE (CategoriaV2, Tipo, TipoRelacion)`, junto con P4.
- **S3 — Arreglar el abanico de `vw_ProblemCategoria`.** Usar un
  `OUTER APPLY TOP 1` en lugar del JOIN, como ya sugiere el comentario de
  `LeerIniciativasDe`. Menos filas y menos texto largo leídos.
  `vw_ProblemResumen` también la lee, así que hay que validar las dos.
- **S4 — Calcular la clase TI a TI en el ETL** (una columna por ticket).
  Quita el JOIN y los `LIKE` por fila de las dos lecturas de TI a TI.
- **S5 — Agregado materializado diario** de volumen por (periodo,
  categoría, tipo), con el patrón de `ExpEfectividad`. Es una forma de
  caché o materialización: **fuera de esta fase**, se anota como opción.
- **Contrato (solo como idea):** mandar las iniciativas una vez (por folio)
  y en las categorías solo referencias, o sacar
  `descripcion`/`observaciones` a una petición a demanda. Bajaría ≈ 50 %
  del payload [H], pero **cambia el contrato**: requiere aprobación
  explícita y cambios coordinados en `experiencia.js` y Efectividad.

---

## 9. Plan de implementación por fases

| Fase | Qué | Cambia código | Requiere aprobación |
|---|---|---|---|
| 0 | DevTools *Timing* y *Size/Content* de `experiencia.ashx` y `experiencia_ti.ashx`, en LAN y por VPN | No | No |
| 1 | P2: instrumentación apagada por omisión; medir en QA unos días a distintas horas | Sí (aditivo) | Despliegue a QA |
| 2 | P1 (gzip) + P3 (slots 0–9) + P8 | Sí | Despliegue a QA |
| 3 | Según los datos de la fase 1: P4 y/o P5; P7 si el render pesa | Sí | Despliegue a QA |
| 4 | Diagnóstico SQL de §7.4, y luego S1–S4 | SQL | **Sí**: DBA/negocio, scripts con rollback y hashes, como `sql/48` |
| — | Cambios de contrato y S5 (materialización) | Sí | Decisión aparte |

Criterio de salida de cada fase: los tramos de `Server-Timing` antes y
después, con el mismo `anio`, a la misma hora aproximada, en 3 o más
corridas.

---

## 10. Riesgos y pruebas necesarias

| Riesgo | Mitigación / prueba |
|---|---|
| Cifras distintas por cambiar las ventanas (P3/P4) | Comparar el payload de antes y de después (slots 0–9 y el mes) en LocalDB y, con aprobación, en QA; correr `VolumenTiposVistasSqlLocalDbSmoke` y `TiATiSqlLocalDbSmoke` |
| La resta de TI a TI deja de casar con el volumen | Las dos lecturas tienen que usar **la misma** ventana y llave; `TiATiExperienciaSmoke` (casos A, Q, D, C) |
| gzip rompe un consumidor | `CompresionRespuestaSmoke`; probar el refresco, el respaldo al mock y Efectividad |
| Más concurrencia en SQL (P5) | Medir antes y después con varios usuarios simulados; no aplicar sin P3/P4 |
| La instrumentación filtra datos sensibles | Revisión: solo nombres de tramo, ms, filas y bytes; prueba de que, apagada, no hay encabezado |
| Réplicas de vistas desactualizadas (`vw_Tickets`, `vw_TBMesCAT`) | Obtener `OBJECT_DEFINITION` en QA (§7.4) antes de la fase 3 |
| Regresiones de UI (P7) | Suite JS de Experiencia + pruebas headless (`*HeadlessSmoke.js`) |

Pruebas existentes relevantes: `TiATiExperienciaSmoke.js`,
`AutomatizadosExperienciaSmoke.js`, `TipoRegistroExperienciaSmoke.js`,
`KpiPanelesExperienciaSmoke.js`, `RefrescoAutoSmoke.js`,
`ExportarTicketsExperienciaSmoke.cs`, `VolumenTiposVistasSqlLocalDbSmoke.cs`,
`TiATiSqlLocalDbSmoke.cs` y `CompresionRespuestaSmoke.cs`.
