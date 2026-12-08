# Incidentes: rediseño Excel → SQL y modelo operativo

**Tipo de documento:** auditoría y diseño. **No implementa nada.** No se
modificó código, SQL ni migraciones; no se ejecutó nada contra QA ni
producción; no se asignaron roles.

**Base revisada:** `claude-branch` en `d107b80` (el pedido citaba `55250eb`;
encima hay 3 commits solo de documentación: `ffd207d`, `fe5235f`, `d107b80`).
Árbol limpio, igual a `origin/claude-branch`.

**Libro revisado:** `01. Consolidado de críticos.xlsx` (copia local del
SharePoint del equipo de Incident Management). Se leyó con openpyxl y, para
las listas desplegables que openpyxl no interpreta (extensión `x14`), el XML
de cada hoja directamente.

**Convención de etiquetas** (se usan en todo el documento):

- **[HECHO-LIBRO]** verificado en el libro (hoja y columna citadas).
- **[HECHO-REPO]** verificado en el repositorio (archivo, objeto, método).
- **[REUNIÓN]** supuesto que viene de la reunión con el equipo (lo que dice
  el pedido), no verificado en datos.
- **[RECOMENDACIÓN]** propuesta de este documento.
- **[DECISIÓN]** requiere aprobación; enlaza a la sección 15.
- **[NO VERIFICADO]** dato que no se pudo comprobar desde aquí (QA, cargador
  externo, etc.).

**Privacidad de este documento:** el libro contiene datos personales (hoja
`Usuarios IM`: correos, nombres, fechas de cumpleaños) y nombres de personas
en columnas operativas (`IM`, comentarios de celda, `Resolutor`). Aquí se
describen esas columnas **sin copiar sus valores**.

---

## 1. Resumen ejecutivo

1. **El módulo debe ser un registro, no un flujo de atención.** [REUNIÓN] El
   equipo registra incidentes ya terminados. [HECHO-LIBRO] Lo confirma el
   libro: en `Masivo 2026`, 827 de 830 registros tienen `Estado = Resuelto`
   y 3 `Pendiente`; la lista de estados del libro (`Listas!D2:D5`) solo
   ofrece esos dos.
2. **El modelo de campos sale de la hoja vigente `Masivo 2026`** (29
   columnas con encabezado, A:AC; `Masivo 2027` es la plantilla vacía del año
   siguiente con las mismas 29 columnas y validaciones). Las hojas de años
   anteriores muestran cómo evolucionó el formato; las hojas ocultas y las
   de tablas dinámicas son reportes, no campos.
3. **`inc.Incidente` hoy no puede recibir un registro tipo Excel:** exige
   `Titulo`, `Severidad` e `IdCategoria` (NOT NULL, `sql/51_incidentes.sql`)
   y el libro no tiene título y usa otra clasificación; no tiene fin del
   incidente, aplicativo, tipo, notificador, tickets, resolutor, solución ni
   bitácora. Se propone **ampliar `inc.Incidente`** con las columnas del
   Excel, **una tabla 1:1 para la bitácora privada**, **catálogos chicos**
   solo donde el libro ya tiene lista desplegable o hay un problema real de
   variantes, y **una tabla de cambios campo por campo** colgada de la línea
   de tiempo que ya existe (`inc.IncidenteEvento`).
4. **Obligatorio al registrar: aplicativo, inicio y fin (fecha y hora).** Todo
   lo demás opcional y editable después. La duración se **calcula** (columna
   calculada persistida en minutos) y no se captura.
5. **Acceso:** se puede expresar con el modelo central existente
   (`adm.*`, sql/53–54) sin crear otro sistema: "equipo de Incidentes" =
   `COORDINADOR` o `ADMIN` del módulo; "los demás" = `LECTOR`. Hay **dos
   cambios de regla** que requieren aprobación porque contradicen la regla
   documentada hoy: (a) que el rol de equipo implique ver restringidos, y
   (b) que un restringido deje de ser visible para su creador o participantes
   por serlo. Ver §7 y §15.
6. **La bitácora del Excel no es un texto narrativo:** [HECHO-LIBRO] la
   columna `Bitacora IM` (`Masivo 2026!AB`) es un estado con lista
   desplegable (`N/A`, `Ok`, `Revisar`, `Aplica`) y `Observaciones Bitacora`
   (`AC`) es texto libre casi vacío (2 filas). Se diseñan las dos como
   privadas del equipo. Si el equipo además quiere una bitácora narrativa,
   es un campo nuevo que el Excel no tiene ([DECISIÓN] D-05).
7. **Hallazgo de seguridad en el histórico:** [HECHO-REPO]
   `inc.usp_Historico_Detalle` (sql/52) devuelve `BitacoraIM` y
   `Observaciones` de `crit.Incidente` a **cualquier** rol del módulo. Con la
   nueva política (bitácora privada del equipo) eso tendría que restringirse
   también en el histórico ([DECISIÓN] D-12).
8. **Histórico paginado y detalle expandible:** hoy el histórico trae hasta
   500 filas en una sola respuesta y abre el detalle en un panel aparte. El
   cambio mínimo es un parámetro `@Pagina` con `OFFSET/FETCH` en
   `inc.usp_Historico_Listar` y reutilizar el patrón de fila expandible de
   la cola de Solicitudes de cambio de la página de Iniciativas
   (`admin/solicitudes-cambio.js`, `ColaSolicitudes`). §16.

---

## 2. Inventario del libro

### 2.1 Hojas

[HECHO-LIBRO] 22 hojas; 5 ocultas. No hay nombres definidos salvo los filtros
automáticos. Hay 8 cachés de tablas dinámicas.

| # | Hoja | Visible | Tamaño usado | Qué es | Uso en el diseño |
|---|---|---|---|---|---|
| 1 | `Hoja2` | Oculta | A3:B129 | Tabla dinámica: cuenta por Resolutor | Reporte; no aporta campos |
| 2 | `Puntual` | Oculta | A1:S40 | Registro 2023 de incidentes "puntuales" (formato viejo) | Evidencia de campos históricos (`War room`) |
| 3 | `Dashboard Pie` | Oculta | A1:BY86 | Tabla dinámica por Resolutor | Reporte; muestra la dispersión de nombres de Resolutor |
| 4 | `Dashboard` | Oculta | A1:F13 | Tabla dinámica por fecha y Resolutor | Reporte |
| 5 | `gráfico S1` | Oculta | A2:G20 | Tabla dinámica S1 por Resolutor y mes | Reporte |
| 6 | `Masivo 2023` | Visible | A1:W628 (627 registros) | Registro 2023 | Evidencia; formato viejo |
| 7 | `Masivo 2024` | Visible | A1:Y881 (763 registros) | Registro 2024 | Evidencia; primera lista de `Bitacora IM` |
| 8 | `Usuarios IM` | Visible | B2:G14 | Integrantes del equipo IM: cuenta, nombre, cumpleaños, rol de reporte a Dirección y fecha | **No** son campos de incidente. Datos personales: no migrar. Ver §2.5 |
| 9 | `Masivo 2025` | Visible | A1:AC1096 (690 registros) | Registro 2025 | Evidencia; aparecen las tres horas y `c1..c4` |
| 10 | `Detalle6` | Oculta | A1:AC17 | Tabla `Tabla6`: detalle de una tabla dinámica ("Promedio de Duración - Severidad: S1") | Reporte (drill-down) |
| 11 | `Masivo 2026` | Visible | A1:BA1125 (830 registros) | **Registro vigente** | **Fuente principal del inventario** |
| 12 | `Masivo 2027` | Visible | A1:BA1125 (0 registros) | Plantilla del año siguiente: mismos 29 encabezados y validaciones que 2026 | Confirma el formato vigente |
| 13 | `Revisar ` | Visible | A1:E81 | Listas en limpieza: dos versiones de Resolutor (55 y 60 valores) y dos de Aplicación (80 y 68) | Semilla posible de catálogos ([DECISIÓN] D-07) |
| 14 | `Hoja5` | Visible | A3:C6 | Tabla dinámica: cuenta y promedio de duración por severidad | Reporte (el KPI que el módulo debería poder dar) |
| 15 | `Monitoreo` | Visible | A3:F26 | Tabla dinámica por "Quién notificó" + resumen por "Madurez" (`VLOOKUP` a `Listas!L:M`) | Reporte; da el atributo Madurez del notificador |
| 16 | `Hoja6` | Visible | A3:F8 | Tabla dinámica por "Otro Ticket" (ECAB/PRB) | Reporte |
| 17 | `Hoja1` | Visible | C2:D8 | Seis pares Descripción/Resolutor sueltos | Borrador; sin campos nuevos |
| 18 | `Categorias de causas MA ` | Visible | B1:C45 | 44 categorías de causa de Modo Autónomo con su severidad sugerida (S2: 12, S3: 32); validación `B2:B45 ∈ Listas!C2:C7` | Catálogo de categorías MA |
| 19 | `Listas` | Visible | A1:M822 | **Listas de las validaciones** (ver 2.3) | Fuente de catálogos |
| 20 | `Modo autonomo` | Visible | A1:F51 | Tabla dinámica: categoría × aplicación (Modo Autónomo, Sucursal Aislada, Servidor TDA) | Reporte |
| 21 | `Hoja4` | Visible | A1:R38 | Tablas dinámicas por severidad y aplicación | Reporte |
| 22 | `Hoja3` | Visible | A3:C17 | Tabla dinámica por mes: cuenta y suma de tickets | Reporte |

### 2.2 Columnas de la hoja vigente (`Masivo 2026`)

[HECHO-LIBRO] Encabezados en la fila 1, filtro `A1:AC834`, panel inmovilizado
en `G800`. Conteos sobre 830 registros (filas con `Fecha inicio`).

| Col | Encabezado (literal) | Llenado | Tipo real / formato | Validación (lista) | Fórmula | Observaciones |
|---|---|---|---|---|---|---|
| A | `Tipo` | 829 | texto | `Listas!A2:A6` (Masivo, Puntual, Informativo) | — | 464 Puntual, 236 Masivo, 129 Informativo |
| B | `Quien notifico` | 303 | texto (`@`) | `Listas!L3:L12` (9 valores + 1) | — | Se empezó a llenar a mitad del año: 527 vacíos |
| C | `Mes` | 830 | texto `01 ENE`..`12 DIC` | `Listas!E2:E15` | — | **Coincide con el mes de `Fecha inicio` en 830/830** |
| D | `Hora en que paso el incidente` | 819 | hora (`h:mm`) o `-` | — | — | 662 horas, 151 `-` (sin dato), 6 fecha-hora |
| E | `Hora en que se aviso al IM` | 819 | hora (`h:mm`) o `-` | — | — | 800 horas; 16 casos con E < D (cruce de medianoche o error) |
| F | `Hora en que se subieron a WR` | 821 | hora o `-` | — | — | 585 `-` (no hubo war room), 235 horas |
| G | `Fecha inicio ` (con espacio) | 830 | fecha-hora (`m/d/yy h:mm`) | — | — | Su hora coincide con D en 203 casos, con E en 169, con ninguna en 458: **no se deriva de D ni de E** |
| H | `Fecha fin` | 826 | fecha-hora | — | — | 4 vacíos; 0 con fin < inicio; 84 cruzan medianoche; 44 duran ≥ 24 h |
| I | `Duración` | 825 valores | duración `[h]:mm:ss` | — | `=IF(H="","",H-G)` | Calculada; 11 registros con 0:00:00 |
| J | `Factor` (**columna oculta**) | 12 | número 0 / 0.3 / 0.5 / 1 | — | — | Significado no documentado en el libro |
| K | `DuracionFact` | 12 | duración | — | `=+I*J` | Duración ponderada por el factor |
| L | `Tienda` | 830 | texto | (ninguna; `Listas!I` existe con 820 valores pero no está ligada) | — | 347 valores distintos; solo 351/830 coinciden con `Listas!I` |
| M | `Cantidad de Sucursales` | 255 | entero o `-` | — | — | 142 enteros, 109 `-` |
| N | `Tickets` | 830 | texto (`INC aaaa-nnnnnn`, a veces varios) o `-` | — | — | 647 `-` |
| O | `Tickects\nRelacionados` | 828 | entero o `-` | — | — | Cantidad de tickets hijos (no la lista) |
| P | `Prioridad` | 829 | texto | — | `=IF(Q<>"",IF(Q="S1",Listas!$B$3,IF(Q="S2",Listas!$B$4,IF(Q="S3",Listas!$B$5,IF(Q="S4",Listas!$B$6,"Revisar")))),"")` | **Calculada desde Severidad**: S1 Crítico, S2 Alto, S3 Medio, S4 Bajo |
| Q | `Severidad` | 829 | texto S1..S4 | `Listas!C2:C7` | — | 478 S3, 329 S2, 15 S1, 7 S4 |
| R | `Estado` | 830 | texto | `Listas!D2:D5` (Resuelto, Pendiente) | — | 827 Resuelto, 3 Pendiente |
| S | `Resolutor` | 827 | texto libre | — | — | 151 valores distintos; 52 `-` |
| T | `Aplicación` | 830 | texto libre | — | — | 214 distintos; variantes de mayúsculas/acentos (p. ej. "Modo Autónomo" 257 y "Modo autónomo" 11) |
| U | `Categoria` | 827 | texto (`@`) | — | — | 316 distintos; dos formatos: ruta de Proactivanet (`/S-…/…`) y ruta MA con `|` (de `Categorias de causas MA`) |
| V | `Descripción` | 828 | texto libre | — | — | Máx. 280 caracteres en 2026 (750 en 2025) |
| W | `Solución` | 826 | texto libre | — | — | Máx. 1 050 en 2026 (3 478 en 2024); suele traer "Causa: … Solución: …" |
| X | `Locución de IVR` | 829 | texto | — | — | 826 `N/A`; 3 valores atípicos (uno `SI`, dos con códigos de otro sistema) |
| Y | `Ticket Problema` | 7 | texto `PRB aaaa-nnnnnn` | — | — | |
| Z | `Otro Ticket` | 829 | texto libre o número | — | — | 768 `N/A`; códigos de proveedores, ECAB, PRB; 1 hipervínculo (Z798) |
| AA | `IM ` | 830 | texto: nombre(s) de pila separados por `|` | — | — | 67 combinaciones; quién del equipo IM atendió |
| AB | `Bitacora IM` | 830 | texto | `Listas!H2:H7` (Aplica, N/A, Revisar, Ok) | — | 647 N/A, 181 Ok, 1 Revisar, 1 Aplica. Formato condicional pinta N/A y OK |
| AC | `Observaciones Bitacora` | 2 | texto libre | — | — | Casi sin uso |
| AD:AX | (sin encabezado) | 0 | — | — | — | Vacías |
| AY:BA | (sin encabezado) | 1 c/u, fila 699 | texto | — | — | Valores sueltos de una fila (parecen pegados por error) |

Otros elementos de `Masivo 2026`: [HECHO-LIBRO]

- **Formato condicional** en `Q` (resalta S1/S2/S3) y en `AB` (resalta N/A y OK).
  En años anteriores, valores duplicados en la columna de tickets.
- **Comentarios de celda** (5): anotaciones operativas de integrantes del
  equipo (p. ej. "no se realizó notificación en Teams", nota sobre una
  migración de BD) en `L485` y `T577..T582`. Son notas libres sobre un
  registro: hoy no tienen columna.
- Columna `B` tiene validación `allowBlank`; las demás listas no.

### 2.3 Listas de validación (`Listas`)

[HECHO-LIBRO] Encabezados en la fila 1, valores desde la fila 2 o 3. Celdas con
espacio no separable (`U+00A0`) rellenan los rangos (se ignoran).

| Col | Encabezado | Valores | La usa |
|---|---|---|---|
| A | Tipo | Masivo, Puntual, Informativo | `Masivo 2026!A` |
| B | Prioridad | Crítico, Alto, Medio, Bajo | Fórmula de `P` |
| C | Severidad | S1, S2, S3, S4 | `Q`; `Categorias de causas MA!B` |
| D | Estado | Resuelto, Pendiente | `R` |
| E | Mes | 01 ENE … 12 DIC | `C` |
| F | IM | (Tdos y cuatro nombres de pila) | Ninguna validación activa |
| G | Locución de IVR | Si, N/A | Ninguna validación activa |
| H | Bitacora IM | Aplica, N/A, Revisar, Ok | `AB` |
| I | Tienda | 820 valores (General, Sucursales, City Club, Cedis, OAT, CEDIS por ciudad, sucursales…) | **Ninguna** (no ligada) |
| J | Resolutor | vacía | — |
| K | Aplicación | vacía | — |
| L | Notifico | Monitoreo, ServiceDesk, Soporte Aplicaciones, Otros Equipos de Monitoreo, Reto, Usuario, Chat Tiendas, Equipo Liderazgo, Equipo Directivo, y un nombre de persona | `B` |
| M | (sin encabezado) | Madurez de cada notificador (Plus, Alto, Medio, Bajo, Negativo, Crítico), fila a fila con L | `Monitoreo!C` (`VLOOKUP`) |

### 2.4 Evolución del formato por año

[HECHO-LIBRO] Encabezados de cada hoja de registro (resumen de diferencias):

| Campo | 2023 | 2024 | 2025 | 2026/2027 | `crit.Incidente` (sql/52) |
|---|---|---|---|---|---|
| Tipo | A | A | A | A | `Tipo` |
| Quién notificó | — | — | — | B | `QuienNotifico` |
| Mes | B | B | B | C | `Mes` |
| Hora del incidente / aviso a IM / subida a WR | — | — | C/D/E | D/E/F | `HoraIncidente`, `HoraAvisoIM`, `HoraWR` |
| Fecha inicio / fin | C/D | C/D | F/G | G/H | `FechaInicio`, `FechaFin` |
| Duración | E (`=D-C`) | E | H (`=IF(G="","",G-F)`) | I | `DuracionMin` |
| Factor / DuracionFact | — | — | — | J (oculta) / K | **no está** |
| Tienda | F | F | I | L | `Tienda`, `TiendaNumero`, `TiendaNombre` |
| Cantidad de sucursales | — | — | — | M | `CantidadSucursales` |
| Ticket(s) | G "Ticket Padre" | G (encabezado repetido "Tienda") | J "Tickets" | N "Tickets" | `TicketPadre`, `TicketPadreCodigo` |
| Tickets relacionados | H | H | K | O | `TicketsRelacionados` |
| Prioridad | I (capturada) | I | L | P (calculada) | `Prioridad` |
| Severidad | J "SEV" | J | M | Q | `Severidad` |
| Estado | K | K | N | R | `Estado` |
| Resolutor | L | L | O | S | `Resolutor` |
| Aplicación | M | M | P | T | `Aplicacion` |
| Categoría | N (oculta) | N | Q | U | `Categoria` |
| Descripción / Solución | O / P | O / P | R / S | V / W | `Descripcion`, `Solucion` |
| Locución de IVR | Q | Q | T | X | `LocucionIVR` |
| Ticket problema | R | R | U | Y | `TicketProblema` |
| Otro ticket | — | S | V | Z | `OtroTicket` |
| IM | S | T | W | AA | `IM` |
| Bitácora | T "Bitácora" (Si/No/texto) | U "Bitacora IM" (lista OK/N/A en `Y2:Y3`) | X | AB | `BitacoraIM` |
| Observaciones | V "Observaciones …" | V "Observaciones Bitacora" | Y | AC | `Observaciones` [NO VERIFICADO: qué columna carga] |
| ¿Se realizó cambio? | U | — | — | — | `SeRealizoCambio` |
| c1..c4 (ruta de categoría partida) | — | — | Z..AC | — | `C1..C4` |
| War room (Si/No) | `Puntual!R` | — | — | (reemplazado por "Hora en que se subieron a WR") | — |

Columnas de `crit.Incidente` que **no** vienen de un encabezado del libro
(las agrega el cargador): `Fuente`, `Hoja`, `Fila`, `Anio`, `AplicacionMA`,
`CausaIM`, `FamiliaIM`, `Origen`, `OrigenDetalle`, `RespaldoFallo`, `Alcance`,
`Intermitente`, `Detecto`, `AvisoMin`, `Avisos`, `Nivel2`, `Nivel3`,
`CreadoEn`, `ModificadoEn`, `Anulado` y las internas `Original`, `Huella`,
`CargaId`, `ReglasVersion` (lista de sql/52 y
`docs/HANDOFF_INCIDENTES_HISTORICO.md`). [NO VERIFICADO] cómo se derivan:
el cargador (script 98 y su motor) vive fuera de este repositorio.

### 2.5 Hojas que no son campos

- **`Usuarios IM`**: integrantes del equipo con cuenta, nombre, cumpleaños y
  una rotación ("Roll reporte de Dirección" + fecha). [RECOMENDACIÓN] No
  migrar: la pertenencia al equipo se expresa con roles del modelo central
  (§7). Los cumpleaños son datos personales sin relación con incidentes. La
  rotación de reportes a Dirección queda fuera de alcance.
- **Tablas dinámicas** (`Hoja1..6`, `Dashboard*`, `gráfico S1`, `Detalle6`,
  `Monitoreo`, `Modo autonomo`): son los reportes que hoy se hacen a mano:
  conteo por resolutor, por severidad, promedio de duración por severidad,
  conteo por notificador y por madurez, categoría × aplicación de Modo
  Autónomo, suma de tickets por mes. [RECOMENDACIÓN] Sirven de lista de KPIs
  futuros; ninguna agrega un campo.

---

## 3. Mapeo Excel → SQL

Clasificación pedida: **1** editable · **2** calculado · **3** generado por el
sistema · **4** referencia de solo lectura · **5** interno/carga/auditoría
(fuera de la UI) · **6** obsoleto o innecesario.

"Visible a no-equipo": **Sí** = lo ve un `LECTOR` en incidentes no
restringidos; **No** = solo el equipo.

### 3.1 Campos de `Masivo 2026`

| Excel | Clase | Propuesta SQL | Tipo | Nulo | Validación | Catálogo | Sensible | Visible a no-equipo |
|---|---|---|---|---|---|---|---|---|
| A `Tipo` | 1 | `inc.Incidente.Tipo` | `varchar(12)` | NULL | CHECK `IN ('MASIVO','PUNTUAL','INFORMATIVO')` | No (CHECK; 3 valores fijos de `Listas!A`) | No | Sí |
| B `Quien notifico` | 1 | `inc.Incidente.IdNotificador` → `inc.CatNotificador` | `smallint` | NULL | FK a activo | **Sí** (`Listas!L`, con `Madurez` de `Listas!M`) | No | Sí |
| C `Mes` | 2 | No se guarda: `MONTH(InicioImpactoUtc → hora México)` en consultas | — | — | — | — | No | Sí |
| D `Hora en que paso el incidente` | 1 | `inc.Incidente.OcurrioUtc` | `datetime2(0)` | NULL | ≤ ahora + 10 min | No | No | Sí |
| E `Hora en que se aviso al IM` | 1 | `inc.Incidente.AvisoImUtc` | `datetime2(0)` | NULL | ≤ ahora + 10 min | No | No | Sí |
| F `Hora en que se subieron a WR` | 1 | `inc.Incidente.WarRoomUtc` | `datetime2(0)` | NULL (NULL = no hubo war room, lo que el Excel marca con `-`) | ≤ ahora + 10 min | No | No | Sí |
| G `Fecha inicio` | 1 **obligatorio** | `inc.Incidente.InicioImpactoUtc` (ya existe, hoy NULL) | `datetime2(0)` | **NOT NULL en registros nuevos** (§4.2) | ≤ ahora + 10 min; segundos = 0 | No | No | Sí |
| H `Fecha fin` | 1 **obligatorio** | `inc.Incidente.FinImpactoUtc` (nueva) | `datetime2(0)` | **NOT NULL** salvo [DECISIÓN] D-09 | ≥ inicio; ≤ ahora + 10 min; segundos = 0 | No | No | Sí |
| I `Duración` | 2 | `inc.Incidente.DuracionMin` calculada persistida | `int` | (calculada) | No editable | — | No | Sí |
| J `Factor` (oculta) | 5 o 6 | Ninguna por ahora | (`decimal(3,2)` si se aprueba) | — | — | — | No | — |
| K `DuracionFact` | 2 | Ninguna por ahora (sería `DuracionMin * Factor`) | — | — | — | — | No | — |
| L `Tienda` | 1 | `inc.Incidente.Ubicacion` | `nvarchar(200)` | NULL | 1–200 tras recortar | Sugerencias de `Listas!I`, sin FK ([DECISIÓN] D-08) | No | Sí |
| M `Cantidad de Sucursales` | 1 | `inc.Incidente.CantidadSucursales` | `int` | NULL (NULL = `-`) | 0–5000 | No | No | Sí |
| N `Tickets` | 1 | `inc.Incidente.TicketPadre` | `nvarchar(400)` | NULL | Texto; uno o varios códigos | No | No | Sí |
| O `Tickects Relacionados` | 1 | `inc.Incidente.TicketsRelacionados` | `int` | NULL | ≥ 0 | No | No | Sí |
| P `Prioridad` | 2 | No se guarda: `inc.CatSeveridad.Prioridad` (columna nueva del catálogo) | `nvarchar(20)` en el catálogo | — | — | En `CatSeveridad` | No | Sí |
| Q `Severidad` | 1 | `inc.Incidente.Severidad` (ya existe; **pasa a NULL**) | `char(4)` FK `inc.CatSeveridad` | NULL | S1→SEV1 … S4→SEV4 | Sí (existe) | No | Sí |
| R `Estado` | 1 | `inc.Incidente.Estado` (ya existe) | `varchar(12)` | NOT NULL | CHECK actual | No | No | Sí |
| S `Resolutor` | 1 | `inc.Incidente.Resolutor` | `nvarchar(150)` | NULL | 1–150 | Sugerencias ([DECISIÓN] D-07) | No | Sí |
| T `Aplicación` | 1 **obligatorio** | `inc.Incidente.IdAplicacion` → `inc.CatAplicacion` | `smallint` | **NOT NULL** en registros nuevos | FK a activo | **Sí** ([DECISIÓN] D-06) | No | Sí |
| U `Categoria` | 1 | `inc.Incidente.CategoriaRuta` | `nvarchar(400)` | NULL | 1–400 | Sugerencias de `Categorias de causas MA` y de rutas usadas | No | Sí |
| V `Descripción` | 1 | `inc.Incidente.Descripcion` (ya existe, `nvarchar(4000)`) | `nvarchar(4000)` | NULL | ≤ 4000 | No | **Puede traer contraseñas** (§6.4) | Sí, tapado |
| W `Solución` | 1 | `inc.Incidente.Solucion` | `nvarchar(4000)` | NULL | ≤ 4000 (máx. real 3 478) | No | **Puede traer contraseñas** | Sí, tapado |
| X `Locución de IVR` | 1 | `inc.Incidente.LocucionIvr` | `bit` | NULL | Sí/No/sin dato | No | No | Sí |
| Y `Ticket Problema` | 1 | `inc.Incidente.TicketProblema` | `nvarchar(100)` | NULL | Texto | No | No | Sí |
| Z `Otro Ticket` | 1 | `inc.Incidente.OtroTicket` | `nvarchar(200)` | NULL | Texto (puede ser URL) | No | No | Sí |
| AA `IM` | 1 | `inc.IncidenteParticipante` (ya existe) | filas | — | Cuentas con rol del equipo | Directorio central | Nombres de personas | Sí (nombres) — [DECISIÓN] D-10 |
| AB `Bitacora IM` | 1 | `inc.IncidenteBitacora.Estado` (tabla 1:1 nueva) | `varchar(10)` | NULL | CHECK `IN ('APLICA','NA','REVISAR','OK')` | No (CHECK; 4 valores de `Listas!H`) | **Privado** | **No** |
| AC `Observaciones Bitacora` | 1 | `inc.IncidenteBitacora.Observaciones` | `nvarchar(4000)` | NULL | ≤ 4000 | No | **Privado** | **No** |
| Comentarios de celda | 1 | `inc.IncidenteBitacora.Notas` **solo si** se aprueba D-05 | `nvarchar(max)` | NULL | ≤ 20 000 | No | **Privado** | **No** |
| AD:BA | 6 | Ninguna | — | — | — | — | — | — |

Notas al mapeo:

- **`Mes` (C)** [HECHO-LIBRO] coincide con el mes de `Fecha inicio` en las 830
  filas. Guardarlo duplicaría un dato que se puede contradecir.
- **`Prioridad` (P)** [HECHO-LIBRO] es una fórmula sobre la severidad. Los
  nombres de `inc.CatSeveridad` sembrados en sql/51 (`Crítica`, `Alta`,
  `Media`, `Baja`) no coinciden con los del libro (`Crítico`, `Alto`,
  `Medio`, `Bajo`). [RECOMENDACIÓN] columna `Prioridad` en el catálogo con
  los textos del libro y mostrar "S1 · Crítico" como en el Excel.
- **Horas D/E/F** [HECHO-LIBRO] son solo hora, sin fecha; 16 casos con aviso
  antes que ocurrencia muestran que a veces cruzan medianoche. [RECOMENDACIÓN]
  guardarlas como instante completo (fecha + hora, en UTC como el resto de
  `inc`); en la captura, la fecha se propone igual a la de inicio y se puede
  cambiar. Así un cruce de medianoche no es ambiguo.
- **`Factor`/`DuracionFact` (J/K)** [HECHO-LIBRO] columna oculta, 12 valores,
  sin explicación en el libro. [RECOMENDACIÓN] no implementarlo hasta que el
  equipo diga qué pondera ([DECISIÓN] D-11). Si se aprueba: `Factor
  decimal(3,2) NULL CHECK (Factor BETWEEN 0 AND 1)` y `DuracionFactMin`
  calculada.
- **`Tienda` (L)** [HECHO-LIBRO] es texto libre: valores como "Sucursales",
  "OAT", "General", "Cedis Salinas Secos", "Sucursal 680", con 347 variantes
  y solo 42 % dentro de la lista `Listas!I`. El modelo actual
  `inc.IncidenteAfectado` (tipo + clave + descripción, varios por incidente)
  es más rico que el Excel. [RECOMENDACIÓN] un campo `Ubicacion` de texto
  igual al Excel para fase 1; `IncidenteAfectado` se conserva (no se borra) y
  queda opcional ([DECISIÓN] D-08).
- **`Locución de IVR` (X)** [HECHO-LIBRO] la lista dice Si / N/A, pero 2 de
  829 valores son códigos de otro sistema capturados en la columna
  equivocada. [RECOMENDACIÓN] `bit`; esos valores, si importan, van a
  `OtroTicket`.
- **`Tickets` (N)** a veces trae varios códigos en una celda (separados por
  salto de línea en 2024). [RECOMENDACIÓN] texto en fase 1; una tabla de
  tickets ligados sería sobre-ingeniería mientras nadie la consulte por
  ticket.

### 3.2 Campos de hojas anteriores que no están en 2026

| Campo (hoja) | Clase | Recomendación |
|---|---|---|
| `¿Se realizó cambio?` (`Masivo 2023!U`) | 6 | No se usa desde 2024. Sigue visible en el histórico (`crit.SeRealizoCambio`). |
| `War room` (`Puntual!R`, Si/No) | 6 | Reemplazado por `WarRoomUtc` (NULL = no hubo). |
| `Observaciones Connie / Gaby` (`Puntual!S`, `Masivo 2023!V`) | 6 | Reemplazado por `Observaciones Bitacora`; el histórico lo conserva. |
| `c1..c4` (`Masivo 2025!Z:AC`) | 2 | Partición de la ruta de categoría; se calcula si hace falta, no se captura. |

### 3.3 Campos actuales de `inc.Incidente` que el Excel no tiene

[HECHO-REPO] `sql/51_incidentes.sql`, sección 3.

| Columna | Hoy | Propuesta |
|---|---|---|
| `Titulo nvarchar(200) NOT NULL` | Obligatorio en alta y edición (51621) | **Pasa a NULL**. La lista muestra Aplicación + Descripción recortada cuando no hay título ([DECISIÓN] D-04). |
| `IdCategoria smallint NOT NULL` (`inc.CatCategoria`, 8 valores) | Obligatoria; `SEGURIDAD` fuerza `Restringido = 1` | **Pasa a NULL**. No hay equivalente en el libro; la categoría del Excel va a `CategoriaRuta`. Se conserva el catálogo para no romper datos ([DECISIÓN] D-03). |
| `ImpactoNegocio nvarchar(1000)` | Opcional | Se conserva opcional; no está en el Excel. |
| `Origen varchar(12)` = `DASHBOARD` | Sistema | Clase 3, se conserva. |
| `Folio`, `CreadoPor/Utc`, `ModificadoPor/Utc`, `Token`, `Version` | Sistema | Clase 3, se conservan. |
| `ResueltoUtc`, `CerradoUtc` | Nadie las escribe | Ver §9. |
| `Restringido bit` | Casilla en el alta | Se conserva; ahora editable después (§6). |

---

## 4. Cambios de esquema propuestos

[RECOMENDACIÓN] Todo en **una migración nueva** (número libre siguiente;
según la memoria del proyecto, `sql/57`) con su rollback, guardas por huella
de las definiciones vigentes (patrón de sql/54 y sql/56) y aprobación
explícita antes de correrla. Nada aquí se ejecutó.

### 4.1 `inc.Incidente` (ALTER)

```sql
-- Propuesta, no ejecutada.
ALTER TABLE inc.Incidente ALTER COLUMN Titulo      nvarchar(200) NULL;
ALTER TABLE inc.Incidente ALTER COLUMN Severidad   char(4)       NULL;
ALTER TABLE inc.Incidente ALTER COLUMN IdCategoria smallint      NULL;

ALTER TABLE inc.Incidente ADD
    Tipo                varchar(12)    NULL CONSTRAINT CK_Incidente_Tipo CHECK (Tipo IN ('MASIVO','PUNTUAL','INFORMATIVO')),
    IdNotificador       smallint       NULL CONSTRAINT FK_Incidente_Notificador REFERENCES inc.CatNotificador (IdNotificador),
    IdAplicacion        smallint       NULL CONSTRAINT FK_Incidente_Aplicacion  REFERENCES inc.CatAplicacion (IdAplicacion),
    OcurrioUtc          datetime2(0)   NULL,
    AvisoImUtc          datetime2(0)   NULL,
    WarRoomUtc          datetime2(0)   NULL,
    FinImpactoUtc       datetime2(0)   NULL,
    Ubicacion           nvarchar(200)  NULL,
    CantidadSucursales  int            NULL CONSTRAINT CK_Incidente_Sucursales CHECK (CantidadSucursales BETWEEN 0 AND 5000),
    TicketPadre         nvarchar(400)  NULL,
    TicketsRelacionados int            NULL CONSTRAINT CK_Incidente_TicketsRel CHECK (TicketsRelacionados >= 0),
    TicketProblema      nvarchar(100)  NULL,
    OtroTicket          nvarchar(200)  NULL,
    Resolutor           nvarchar(150)  NULL,
    CategoriaRuta       nvarchar(400)  NULL,
    Solucion            nvarchar(4000) NULL,
    LocucionIvr         bit            NULL,
    DuracionMin AS DATEDIFF(MINUTE, InicioImpactoUtc, FinImpactoUtc) PERSISTED,
    CONSTRAINT CK_Incidente_Intervalo CHECK (FinImpactoUtc IS NULL OR InicioImpactoUtc IS NULL OR FinImpactoUtc >= InicioImpactoUtc);
```

Por qué así:

- **NULL en la tabla, obligatorio en el procedimiento.** Las filas que ya
  existan en QA (creadas con el alta de fase 1) no tienen aplicativo ni fin;
  un `NOT NULL` en la tabla rompería la migración o exigiría inventar datos.
  `usp_Incidente_Crear` exige aplicativo, inicio y fin a todo registro nuevo
  y `usp_Incidente_Actualizar` no permite dejarlos vacíos. [NO VERIFICADO]
  cuántas filas tiene `inc.Incidente` en QA (sql/51 se aplicó en QA el
  2026-12-06 según la memoria del proyecto).
- **Columnas en `inc.Incidente` y no en tablas aparte**: son 1:1 con el
  incidente, como en el Excel. Separar en tablas de detalle no aporta
  consultas ni integridad nuevas.
- **Fechas en UTC** como todo `inc` (`IncidentesQueries`: "la base guarda
  UTC"; `IncidentesContrato.MexicoAUtc`). La captura es en hora de México.

### 4.2 Duración

- **Representación:** minutos enteros, columna calculada **persistida**
  `DuracionMin`. Igual que `crit.Incidente.DuracionMin` (`int`), lo que
  permite comparar con el histórico y ordenar o filtrar sin recalcular.
  `DATEDIFF` sobre `datetime2` es determinista, así que se puede persistir e
  indexar.
- **Precisión:** `DATEDIFF(MINUTE, …)` cuenta fronteras de minuto: con
  segundos (10:00:59 → 10:01:00) daría 1 minuto. Por eso el procedimiento
  pone los segundos en cero al guardar (la captura es `hh:mm`; [HECHO-LIBRO]
  solo 14 de 830 registros de 2026 traen segundos). Con eso la duración es
  exacta.
- **Medianoche:** se guardan instantes completos (fecha + hora), así que
  cruzar medianoche no requiere regla. [HECHO-LIBRO] 84 registros de 2026
  cruzan medianoche y 44 duran 24 h o más: no se puede suponer "fin el mismo
  día".
- **Zona horaria:** el sitio usa México UTC−06 fijo
  (`DashboardDataInfo`, citado en `IncidentesContrato.MexicoAUtc`); sin
  horario de verano, la conversión a UTC no altera la duración.
- **Intervalos inválidos:** `CK_Incidente_Intervalo` (fin ≥ inicio) en la
  tabla y la misma validación en `IncidentesContrato` (400 antes de abrir
  conexión) y en el procedimiento (THROW nuevo, p. ej. 51650). Fin = inicio
  (0 min) se permite: [HECHO-LIBRO] 11 registros de 2026 lo tienen.
  [DECISIÓN] D-09 si se quiere un tope (p. ej. avisar con más de 7 días).
- **No se captura:** no hay parámetro de duración en ningún procedimiento;
  la UI la muestra calculada mientras se escribe.
- **Comparación con el histórico:** posible con un diagnóstico de solo
  lectura en QA: `crit.DuracionMin` contra `DATEDIFF(MINUTE, FechaInicio,
  FechaFin)`. [NO VERIFICADO] cómo calcula el cargador `DuracionMin` (vive
  fuera del repo); hasta verlo, una diferencia no prueba un error.

### 4.3 Catálogos nuevos

Solo donde el libro ya tiene lista o donde las variantes rompen reportes:

```sql
-- Propuesta, no ejecutada.
CREATE TABLE inc.CatAplicacion (
    IdAplicacion smallint IDENTITY PRIMARY KEY,
    Nombre       nvarchar(120) NOT NULL,            -- único sin distinguir mayúsculas ni acentos
    Activo       bit NOT NULL DEFAULT 1,
    AltaPor      nvarchar(256) NOT NULL,
    AltaUtc      datetime2(0)  NOT NULL DEFAULT SYSUTCDATETIME());
CREATE UNIQUE INDEX UX_CatAplicacion_Nombre ON inc.CatAplicacion (Nombre) ; -- con intercalación CI_AI

CREATE TABLE inc.CatNotificador (
    IdNotificador smallint IDENTITY PRIMARY KEY,
    Nombre        nvarchar(80) NOT NULL UNIQUE,
    Madurez       nvarchar(20) NULL,                -- Listas!M
    Orden         smallint NOT NULL,
    Activo        bit NOT NULL DEFAULT 1);

ALTER TABLE inc.CatSeveridad ADD Prioridad nvarchar(20) NULL;   -- Crítico/Alto/Medio/Bajo
```

- `inc.CatAplicacion`: [HECHO-LIBRO] 214 valores con variantes de
  mayúsculas/acentos de lo mismo. Es el campo obligatorio y la llave de casi
  todos los reportes del libro. El equipo puede agregar una aplicación desde
  el formulario (procedimiento `inc.usp_Aplicacion_Alta`, auditado), así el
  catálogo no frena el registro. Semilla: [DECISIÓN] D-07 (valores distintos
  de `crit.Incidente.Aplicacion` revisados por el equipo, o la lista de
  `Revisar!D:E`).
- `inc.CatNotificador`: 9 valores de `Listas!L` con su madurez.
- `Tipo`, `Bitacora IM`, `Estado`: CHECK, no catálogo (valores fijos y
  pocos; igual que `Estado` hoy).
- `Resolutor`, `Ubicacion`, `CategoriaRuta`: texto libre con sugerencias.
  Volverlos catálogo forzaría al equipo a mantener 150–350 valores que hoy
  no tienen lista. Se puede normalizar después sin perder datos.

### 4.4 Bitácora privada: `inc.IncidenteBitacora` (1:1)

```sql
-- Propuesta, no ejecutada.
CREATE TABLE inc.IncidenteBitacora (
    IdIncidente   int NOT NULL PRIMARY KEY REFERENCES inc.Incidente (IdIncidente),
    Estado        varchar(10)    NULL CHECK (Estado IN ('APLICA','NA','REVISAR','OK')),
    Observaciones nvarchar(4000) NULL,
    Notas         nvarchar(max)  NULL,   -- solo si se aprueba D-05
    ModificadoPor nvarchar(256)  NOT NULL,
    ModificadoUtc datetime2(0)   NOT NULL DEFAULT SYSUTCDATETIME());
```

Por qué tabla aparte y no columnas en `inc.Incidente`: cada `SELECT` que
toque `inc.Incidente` (lista, detalle, búsquedas, reportes futuros, la propia
auditoría) tendría que acordarse de no devolver esas columnas. Con tabla
aparte, solo el procedimiento que la une explícitamente (y solo para el
equipo) puede filtrarla. Hereda el `DENY SELECT, INSERT, UPDATE, DELETE` a
`PROACTIVANETAD` que se agrega en la migración (como las 9 tablas de sql/51).

### 4.5 Auditoría: `inc.IncidenteCambio`

Ver §5.

### 4.6 Procedimientos afectados

| Objeto | Cambio |
|---|---|
| `inc.usp_Incidente_Crear` | Nuevos parámetros (todos los campos del §3); exige aplicativo, inicio y fin; ya no exige título, severidad ni categoría; recibe estado inicial ([DECISIÓN] D-02); escribe bitácora (si es equipo) y las filas de `IncidenteCambio` en la misma transacción. Conserva token e idempotencia. |
| `inc.usp_Incidente_Actualizar` | Pasa de 3 campos a todos los editables; compara por campo (BIN2 + longitud, como hoy) y escribe una fila de `IncidenteCambio` por campo cambiado; acepta `@Motivo`; mantiene `@Version` (51607) y 51608 sin cambios. |
| `inc.usp_Incidente_Bitacora_Guardar` (nuevo) o dentro de `_Actualizar` | Solo equipo. Ver §6. |
| `inc.usp_Incidente_Listar` | Columnas nuevas para la lista (aplicativo, tipo, inicio, fin, duración, ubicación, estado); filtros por aplicativo, tipo, severidad, estado, periodo sobre `InicioImpactoUtc` ([DECISIÓN] D-13); nueva regla de visibilidad (§6); paginación igual a la del histórico (§16). |
| `inc.usp_Incidente_Detalle` | Campos nuevos; bitácora y cambios privados solo al equipo; `PuedeEditar` con la regla nueva. |
| `inc.usp_Catalogos` | Agrega aplicaciones y notificadores; prioridad en severidades. |
| `inc.usp_Incidente_Asignar` | Sin cambio de lógica; solo la regla de visibilidad. |

---

## 5. Historial de cambios (auditoría)

### 5.1 Lo que existe

[HECHO-REPO] `inc.IncidenteEvento` (sql/51 §3): una fila por acción
(`CREADO`, `ACTUALIZADO`, `ASIGNADO`), con `Actor`, `FechaUtc` y `Detalle`
de texto. Se escribe en la misma transacción que el cambio en `_Crear`,
`_Actualizar` y `_Asignar`. `ACTUALIZADO` solo **nombra** los campos
(`"Cambio: titulo, descripcion"`), sin valores anteriores ni nuevos
(`usp_Incidente_Actualizar`, variable `@cambios`). El sitio tiene `DENY` de
SELECT/INSERT/UPDATE/DELETE sobre la tabla; ningún procedimiento actualiza ni
borra eventos.

### 5.2 Opciones

| | Una fila por campo cambiado | Una fila por modificación con antes/después estructurado (JSON) |
|---|---|---|
| Consultar "quién cambió la severidad" | `WHERE Campo = 'Severidad'` | `OPENJSON` en cada fila |
| Ocultar un campo privado (bitácora) a no-equipo | Filtrar filas por `EsPrivado` | Reescribir el JSON por fila (fácil de olvidar un campo) |
| Atomicidad de un cambio de varios campos | Varias filas con el mismo `IdEvento` en una transacción | Una fila |
| Tamaño | Más filas | Menos filas |
| Validación en SQL Server | Tipos y CHECK por columna | `ISJSON` y nada más |
| Compatibilidad | SQL Server cualquiera | `OPENJSON` exige nivel de compatibilidad ≥ 130 [NO VERIFICADO en QA] |

### 5.3 Recomendación: una fila por campo, colgada de `inc.IncidenteEvento`

[RECOMENDACIÓN] No crear otra cabecera: **`inc.IncidenteEvento` ya es la
cabecera** (quién, cuándo, qué acción, en la misma transacción). Se agrega
el detalle por campo:

```sql
-- Propuesta, no ejecutada.
CREATE TABLE inc.IncidenteCambio (
    IdCambio      bigint IDENTITY PRIMARY KEY,
    IdEvento      bigint NOT NULL REFERENCES inc.IncidenteEvento (IdEvento),
    IdIncidente   int    NOT NULL REFERENCES inc.Incidente (IdIncidente),  -- redundante a propósito: índice por incidente sin unir
    Campo         varchar(40)   NOT NULL,      -- nombre estable ('Severidad', 'FinImpactoUtc', 'Bitacora.Estado'...)
    ValorAnterior nvarchar(max) NULL,          -- texto canónico (fechas ISO UTC, bit 0/1, códigos)
    ValorNuevo    nvarchar(max) NULL,
    EsPrivado     bit NOT NULL);               -- 1 = bitácora: solo equipo
CREATE INDEX IX_IncidenteCambio_Incidente ON inc.IncidenteCambio (IdIncidente, IdEvento);

ALTER TABLE inc.IncidenteEvento ADD Motivo nvarchar(500) NULL;
-- CK_IncidenteEvento_Evento se amplía: 'CREADO','ACTUALIZADO','ASIGNADO',
-- 'ESTADO','RESTRINGIDO','BITACORA'.
```

Cómo cumple cada requisito:

| Requisito | Cómo |
|---|---|
| Qué incidente | `IdIncidente` |
| Quién | `IncidenteEvento.Actor` = `@Actor` del sitio = `AccesoIncidentes.Identidad(context).Original` (identidad de IIS, nunca un campo; `handlers/incidentes_guardar.ashx`) |
| Cuándo | `IncidenteEvento.FechaUtc` (`SYSUTCDATETIME()` del servidor SQL) |
| Qué campos, antes y después | Una fila de `IncidenteCambio` por campo |
| Acción | `IncidenteEvento.Evento` |
| Motivo | `IncidenteEvento.Motivo` (opcional; obligatorio para quitar `Restringido` — [DECISIÓN] D-14) |
| Alta auditada | `CREADO` + una fila por campo con valor (`ValorAnterior` NULL) |
| Varios campos | Mismo `IdEvento`, misma transacción |
| Fallas sin auditoría engañosa | Todo dentro de `BEGIN TRAN … COMMIT` con `XACT_ABORT ON` (patrón actual); 51607 y 51608 se lanzan antes de insertar |
| Inmutable desde la aplicación | `DENY` a `PROACTIVANETAD` sobre la tabla (como las demás de `inc`) y ningún procedimiento con UPDATE/DELETE. Opcional: trigger `INSTEAD OF UPDATE, DELETE` que lance error, contra errores de un DBA |
| Bitácora auditada | Filas con `EsPrivado = 1` |
| Respeta restringidos | El detalle solo devuelve eventos y cambios si el incidente es visible (`@visible`, como hoy) |
| Bitácora fuera del alcance de no-equipo | El detalle filtra `EsPrivado = 1` si no es equipo; `IncidenteEvento.Detalle` nunca lleva valores de bitácora (solo "bitácora actualizada") |

Valores largos: `Descripcion` y `Solucion` hasta 4 000 caracteres cada vez
que cambian. Volumen esperado: [HECHO-LIBRO] ~800 registros/año; aun con
varias ediciones por registro es despreciable.

Contraseñas: el texto anterior de `Descripcion`/`Solucion` puede traer
contraseñas; al mostrar el historial se tapa igual que el campo vigente
(§6.4).

---

## 6. Privacidad de la bitácora y restringidos

### 6.1 Reglas propuestas

| Dato | Equipo (COORDINADOR/ADMIN) | Lector |
|---|---|---|
| Incidente normal: campos | Sí | Sí (texto tapado) |
| Incidente normal: bitácora (estado, observaciones, notas) | Sí | **No** |
| Incidente normal: cambios de bitácora en el historial | Sí | **No** (ni la fila) |
| Incidente restringido | Sí | **No existe** (404 igual que inexistente, como hoy 51620) |
| Conteos y KPIs | Cuentan restringidos | No cuentan restringidos |

### 6.2 Dónde se aplica

1. **SQL (autoridad).** Cada procedimiento calcula una vez `@equipo` desde
   `inc.tvf_Acceso(@Actor)` (rol `COORDINADOR`/`ADMIN`, [DECISIÓN] D-01) y:
   - restringidos: `WHERE i.Restringido = 0 OR @ve = 1` (hoy además
     `OR CreadoPor = @a OR participante`: [DECISIÓN] D-15);
   - bitácora: `LEFT JOIN inc.IncidenteBitacora` **solo** en una consulta
     protegida por `IF @equipo = 1`, como **resultado aparte**; un lector no
     recibe ese resultado (el C# no puede filtrarlo por error: no llega);
   - historial: `AND (c.EsPrivado = 0 OR @equipo = 1)`;
   - escrituras de bitácora y `Restringido`: `THROW 51601` si no es equipo.
2. **C# (primera capa).** `PermisosIncidentes.Puede` con las acciones nuevas
   (§7); `IncidentesQueries.Detalle` arma `bitacora` solo si llegó el
   resultado. El contrato no confía en la UI.
3. **UI.** Esconde controles; no es control de acceso.

### 6.3 Búsqueda

[HECHO-REPO] sql/52 ya documenta el riesgo: buscar en texto libre permite
"adivinar letra por letra" un contenido oculto viendo si la fila aparece. La
lista en vivo no debe buscar en `IncidenteBitacora` para nadie que no sea
equipo, y ningún filtro debe tocar `Descripcion`/`Solucion` si su contenido
se tapa (mismo criterio que `inc.usp_Historico_Listar`).

### 6.4 Contraseñas en texto libre

[HECHO-REPO] El histórico tapa contraseñas antes de serializar
(`IncidentesHistorico.Proteger` → `OcultarClaves.Proteger`, falla cerrado
con `SinRevisar`). La vista en vivo **no** lo hace hoy
(`IncidentesQueries.Fila` no tapa). Con `Solucion` llegando al registro vivo
(el Excel trae credenciales en esos textos; ver la advertencia en sql/52),
[RECOMENDACIÓN] aplicar el mismo `Proteger` a `Descripcion`, `Solucion`,
`ImpactoNegocio`, a la bitácora y a los valores de `IncidenteCambio` antes
de serializar. [DECISIÓN] D-16: si al equipo se le muestra el original
(necesita corregirlo) o también tapado.

### 6.5 Marca de restringido

- Se conserva la casilla actual (`incidentes.html`, `#inc-al-restr`;
  `sincronizarRestringido` en `incidentes.js`) en alta y edición.
- Cambiarla después es nuevo: evento `RESTRINGIDO` con motivo.
- Con la categoría de seguridad: hoy `SEGURIDAD` fuerza `Restringido = 1`
  (`usp_Incidente_Crear`). Si la categoría pasa a opcional (D-03), esa regla
  solo actúa cuando se elige esa categoría.

---

## 7. Autorización central

### 7.1 Lo que existe [HECHO-REPO]

- `adm.Modulo` (`INCIDENTES`), `adm.RolModulo` con `LECTOR`(1),
  `RESPONDEDOR`(2), `COORDINADOR`(3), `ADMIN`(4, administra) y el permiso
  suelto `VER_RESTRINGIDOS` (`sql/53_autorizacion_central.sql` l. 828–839).
- `adm.UsuarioModuloRol` (asignaciones), `adm.UsuarioModuloRolEvento`
  (bitácora de asignaciones), `adm.UsuarioRolGlobal` (ADM global).
- `inc.tvf_Acceso` lee el modelo central (`sql/54`, sección 3): ADM global →
  `ADMIN` + ve restringidos; si no, su rol de nivel; ve restringidos solo
  con `VER_RESTRINGIDOS`. `sql/56` quitó `inc.UsuarioRol` e
  `inc.UsuarioRolEvento`.
- `AccesoModulo.RolEnIncidentes` repite esa regla en C#;
  `AutorizacionCentralSqlLocalDbSmoke.cs` compara ambas.
- `AccesoIncidentes`: interruptor `IncidentesHabilitado`, identidad de IIS,
  rol por request, mismo origen en escrituras.
- `PermisosIncidentes.Puede` (`IncidentesContrato.cs`): Ver = todos;
  Actualizar = no LECTOR; Crear/Asignar = COORDINADOR/ADMIN;
  AdministrarRoles = ADMIN.

### 7.2 Propuesta sin un sistema nuevo

| Persona | Rol central | Ya existe |
|---|---|---|
| Equipo de Incidentes | `INCIDENTES.COORDINADOR` | Sí |
| Quien además administra roles del módulo | `INCIDENTES.ADMIN` | Sí |
| Resto de usuarios con acceso de lectura | `INCIDENTES.LECTOR` | Sí |
| `RESPONDEDOR` | Sin uso en el nuevo modelo | Sí; queda en el catálogo, no se asigna ([DECISIÓN] D-17) |

Cambios de regla (requieren aprobación, contradicen lo documentado hoy en
`docs/AUTORIZACION_CENTRAL.md` §Incidentes):

1. **Ver restringidos.** Hoy ni el `ADMIN` del módulo los ve sin
   `VER_RESTRINGIDOS`. La política nueva dice que el equipo los ve.
   - Opción A (sin código): asignar `VER_RESTRINGIDOS` a cada integrante. Riesgo:
     dos asignaciones que pueden divergir (alguien del equipo no ve lo que
     marcó).
   - Opción B (recomendada): en `inc.tvf_Acceso` y
     `AccesoModulo.RolEnIncidentes`, `VeRestringidos = ADM global OR
     VER_RESTRINGIDOS OR Rol IN ('COORDINADOR','ADMIN')`. Requiere ALTER de
     `inc.tvf_Acceso` con guarda de huella, actualizar la prueba de paridad y
     el documento de autorización. [DECISIÓN] D-01.
2. **Creador y participantes.** Hoy un restringido lo ven además su creador y
   sus participantes vigentes (`usp_Incidente_Listar`, `_Detalle`,
   `_Actualizar`, `_Asignar`). Con la regla nueva sobran (son equipo) y, si
   alguien deja el equipo, seguiría viendo lo que creó. [RECOMENDACIÓN] quitar
   esas dos condiciones. [DECISIÓN] D-15.
3. **Acciones nuevas** en `AccionIncidentes`: `EditarBitacora`,
   `CambiarRestringido`, `CambiarEstado` (o reusar `Actualizar` restringido a
   equipo). `Actualizar` pasa de "no LECTOR" a "COORDINADOR/ADMIN".
4. **Lectura para "todos los usuarios del tablero".** Hoy sin asignación no
   se entra (51601, 403). [RECOMENDACIÓN] asignar `LECTOR` explícitamente
   (auditable, reversible, sin código). Alternativa: lectura implícita para
   cualquier cuenta del directorio, que es un cambio de la regla de entrada
   del modelo central para todos los módulos. [DECISIÓN] D-18.

No se cambian permisos ni se asignan roles en esta tarea.

---

## 8. Flujo de registro y edición

### 8.1 Registro (equipo)

1. Botón "Registrar incidente" (hoy `#inc-btn-nuevo`, visible con
   `permisos.crear`).
2. Formulario con el orden del Excel. Obligatorios: **Aplicación**, **inicio
   (fecha y hora)**, **fin (fecha y hora)**. La duración aparece calculada al
   llenar fin.
3. Opcionales visibles: tipo, severidad (con prioridad mostrada), estado,
   ubicación, cantidad de sucursales, tickets, relacionados, resolutor,
   categoría, descripción, solución, IVR, ticket problema, otro ticket, quién
   notificó, horas de ocurrencia / aviso IM / war room, IM (participantes).
4. Sección "Bitácora (privada)" para el equipo.
5. Casilla "Restringido" pequeña como hoy.
6. Envío con el token actual (`nuevoToken`, `UX_Incidente_Token`): un
   reenvío devuelve el mismo incidente.

### 8.2 Edición (equipo)

- Mismo formulario precargado desde el detalle, con `Version` (rowversion,
  51607 si otro cambió).
- Se envían todos los campos; el procedimiento calcula qué cambió (no confía
  en una lista del navegador) y audita solo eso.
- Motivo opcional (obligatorio al quitar "Restringido", D-14).
- Edición posible en cualquier momento mientras el estado lo permita (§9).

### 8.3 Lectura (lector)

Lista y detalle sin bitácora y sin restringidos; sin botones de escritura.

### 8.4 Lo que ya existe y se reaprovecha

Token antiduplicado, rowversion, eventos automáticos, `IncidentesHttp`
(errores 516xx → HTTP), `IncidentesContrato.Texto` (400 sin recortar en
silencio), parámetros `nvarchar(4000)/max` para que la base mida
(`IncidentesAlmacen`).

---

## 9. Estados

[HECHO-REPO] Seis estados en `CK_Incidente_Estado`; solo se crea `ABIERTO`;
nada escribe `ResueltoUtc` ni `CerradoUtc`; `CERRADO` y `CANCELADO` bloquean
editar (51631). Detalle en `docs/INCIDENTES_DECISIONES_OPERATIVAS.md` §0.1.

[HECHO-LIBRO] El Excel solo usa `Resuelto` (827) y `Pendiente` (3).

[RECOMENDACIÓN] (no implementar hasta D-02):

| Excel | Estado `inc` | Uso |
|---|---|---|
| Resuelto | `RESUELTO` | El caso normal. Propuesto como valor por omisión **del formulario**, no del DEFAULT de la tabla (la tabla queda con `ABIERTO` para no cambiar el comportamiento de quien llame sin estado). |
| Pendiente | `ABIERTO` (o `EN_ATENCION`) | Excepción: aún no termina o falta confirmar. |
| — | `MITIGADO` | Sin equivalente; se puede ocultar de la UI. |
| — | `CERRADO` | Si se usa, congela el registro (hoy bloquea edición). Con "editable siempre" conviene **no** ofrecerlo, o permitir editar en `CERRADO` solo al `ADMIN`. |
| — | `CANCELADO` | Registro hecho por error (en vez de borrar). |

Contradicción a resolver: [HECHO-LIBRO] 4 registros de 2026 no tienen
`Fecha fin` (y 3 están `Pendiente`): son incidentes registrados antes de
terminar. Con "fin obligatorio" esos casos no se podrían registrar.
[DECISIÓN] D-09: fin obligatorio solo cuando el estado es `RESUELTO`/`CERRADO`.

`ResueltoUtc`: [RECOMENDACIÓN] escribirlo cuando el estado pasa a `RESUELTO`
(momento del sistema) y basar el KPI de "resueltos en 7 días" en
`FinImpactoUtc` (momento del negocio). [DECISIÓN] D-02.

---

## 10. Compatibilidad con el histórico

- `crit.Incidente` y `crit.TicketMA` quedan intactos; sin escrituras ni
  sincronización. El histórico sigue siendo vista aparte ("Histórico" en
  `incidentes.html`), identificado como tal (`inc-hist-rotulo`).
- No se importan registros históricos a `inc.Incidente`.
- El mapeo §2.4 permite **mejorar la vista histórica sin tocar datos**:
  - rotular campos con los encabezados del Excel (p. ej. "Hora en que pasó
    el incidente", "Quién notificó", "Bitácora IM") y ordenarlos como el libro
    (`GRUPOS_HISTORICO` en `incidentes.js`);
  - mostrar "S2 · Alto" como en el libro;
  - mostrar la hoja y fila de origen (ya se muestra en "Procedencia").
- Bitácora en el histórico: [HECHO-REPO] `inc.usp_Historico_Detalle` devuelve
  `BitacoraIM` y `Observaciones` a cualquier rol del módulo. Con la política
  nueva, [RECOMENDACIÓN] devolverlas solo al equipo (mismo patrón de
  resultado condicionado). [DECISIÓN] D-12.
- Restringidos en el histórico: `crit` no tiene marca de restringido; todo
  el histórico es visible para cualquier rol. [DECISIÓN] D-12 si hay
  registros históricos de seguridad que deban ocultarse (requeriría una
  lista de exclusión en `inc`, sin tocar `crit`).
- Reportes que combinen vivo e histórico: posibles con las columnas comunes
  (aplicación, severidad, tipo, duración, mes) marcando el origen. Fuera de
  esta fase.

---

## 11. Funcionalidad que se conserva

| Funcionalidad | Dónde | Se conserva así |
|---|---|---|
| Alta de incidentes | `usp_Incidente_Crear`, `incidentes_guardar.ashx?accion=crear` | Se amplía; mismo token e idempotencia |
| Lista y detalle | `usp_Incidente_Listar/_Detalle`, `incidentes_lista.ashx`, `incidentes_detalle.ashx` | Se amplían columnas; misma forma de respuesta + llaves nuevas |
| Autorización central | `inc.tvf_Acceso`, `AccesoModulo`, `AccesoIncidentes` | Igual, con D-01/D-15 |
| Restringidos | Procedimientos con `@Actor` | Regla ajustada, misma capa (SQL) |
| Token antiduplicado | `UX_Incidente_Token` | Igual |
| Rowversion | `Version`, 51607 | Igual; también para la bitácora |
| Eventos automáticos | `inc.IncidenteEvento` | Igual + detalle por campo |
| Histórico solo lectura | sql/52, `IncidentesHistorico` | Igual + paginación §16 |
| Tapado de contraseñas | `OcultarClaves`, `IncidentesHistorico.Proteger` | Igual; se extiende a la vista en vivo |
| Edición y asignación en servidor | `usp_Incidente_Actualizar/_Asignar`, `incidentes_guardar.ashx` | Se amplía edición; falta UI |
| Pantalla de roles | `incidentes_roles.ashx` → `adm.usp_Autorizacion_Asignar` | Igual |
| `inc.IncidenteAfectado`, `inc.Notificacion` | sql/51 | Sin uso nuevo; no se borran |

---

## 12. Riesgos de migración y despliegue

| Riesgo | Detalle | Mitigación |
|---|---|---|
| **Defecto de orden de sql/52** (conocido, sin corregir) | [HECHO-REPO] la guarda de entrada acepta 21 o 15 objetos en `inc` (`@inc NOT IN (21, 15)`), pero la postcondición exige `@inc = 23`. Si 56 corrió antes, quedan 17 y 52 hace ROLLBACK. `IncidentesHistoricoCentralSqlLocalDbSmoke.cs` lo evita aplicando 52 antes de 56. | En QA ya están 52 y 56 (memoria del proyecto). La migración nueva **no** debe contar objetos totales: usar postcondición relativa (antes + N), como sql/56. |
| Definiciones de QA distintas a las del repo | [NO VERIFICADO] definiciones vigentes en QA y permisos EXECUTE históricos | Guardas por huella SHA2 de cada objeto que se altera (patrón sql/54/56); diagnóstico de solo lectura antes |
| `ALTER COLUMN … NULL` | Operación de metadatos; no pierde datos | Rollback vuelve a NOT NULL **solo si** no hay filas con NULL (guarda) |
| Filas existentes sin aplicativo ni fin | Registros de prueba de fase 1 en QA | NULL permitido en tabla; la UI los marca "incompletos" |
| DENY | Cada tabla nueva necesita su DENY a `PROACTIVANETAD`; la postcondición cuenta DENY | Contar relativo (+3 tablas × 4 + …) |
| Paridad C#/SQL | `RolEnIncidentes` vs `inc.tvf_Acceso` | Actualizar `AutorizacionCentralSqlLocalDbSmoke.cs` en el mismo cambio |
| KPI "Resueltos 7 días" en cero | [HECHO-REPO] nada escribe `ResueltoUtc` | Se resuelve con D-02; no tocar en esta tarea |
| Despliegue del sitio | El sitio se despliega como ZIP completo (`AccesoIncidentes` cabecera); módulo apagado por `IncidentesHabilitado` | Desplegar con el interruptor apagado hasta probar en QA |
| Mismo origen / CSRF | Escrituras nuevas | Todas por `AccesoIncidentes.Exigir` (ya llama a `ExigirMismoOrigen`) |
| LocalDB ≠ QA | Las pruebas `*SqlLocalDbSmoke` usan bases desechables | Verificación real en QA con diagnósticos de solo lectura y prueba de usuario |
| Referencia rota | [HECHO-REPO] la cabecera de `IncidentesContrato.cs` cita `tools/tests/IncidentesContratoSmoke.cs`, que no existe | Corregir al tocar el archivo |

---

## 13. Estrategia de pruebas

Pruebas existentes que se mantienen y amplían [HECHO-REPO]:
`IncidentesSqlLocalDbSmoke.cs`, `IncidentesAccesoSmoke.cs`,
`AutorizacionCentralSqlLocalDbSmoke.cs`, `IncidentesHistoricoSmoke.cs`,
`IncidentesHistoricoSqlLocalDbSmoke.cs`,
`IncidentesHistoricoCentralSqlLocalDbSmoke.cs`, `IncidentesVistaSmoke.js`,
`OcultarClavesParidadSmoke.cs`.

Nuevas (LocalDB y C# sin IIS; luego QA):

1. **Alta:** sin aplicativo/inicio/fin → 400 y THROW; fin < inicio → 400 y
   THROW; fin = inicio → 0 min; cruce de medianoche; ≥ 24 h; segundos se
   ponen en cero; todos los opcionales vacíos pasan; token repetido devuelve
   el mismo; no se puede mandar duración.
2. **Edición:** cada campo cambia y deja una fila de `IncidenteCambio` con
   antes/después; varios campos = un evento; sin cambios → 51608 sin filas;
   versión vieja → 51607 sin filas; error en medio → ninguna fila (rollback).
3. **Permisos:** lector no crea, no edita, no cambia restringido, no edita
   bitácora (403 en sitio y 51601 en base, llamando el procedimiento
   directo con `@Actor` de lector).
4. **Privacidad:** el JSON de un lector no contiene la bitácora ni sus
   cambios (buscar el texto sembrado en la respuesta cruda); el resultado de
   bitácora no llega al lector desde SQL; restringido → 404 en detalle,
   ausente en lista y en conteos; quitar al usuario del equipo le quita la
   vista del restringido que creó (si D-15).
5. **Auditoría:** `PROACTIVANETAD` no puede SELECT/UPDATE/DELETE
   `IncidenteCambio`; ningún procedimiento la modifica.
6. **Paridad** `inc.tvf_Acceso` vs `AccesoModulo.RolEnIncidentes` con la
   regla nueva.
7. **Contraseñas:** `Solucion` con una contraseña sembrada no aparece en el
   JSON del lector; tampoco en `ValorAnterior`.
8. **Migración:** se niega con huellas distintas; postcondición relativa;
   rollback deja todo como estaba; `crit` intacto.
9. **QA (no LocalDB):** diagnóstico de solo lectura de definiciones y
   permisos; prueba manual del equipo con una cuenta de cada rol.

---

## 14. Fases sugeridas

| Fase | Contenido | Depende de |
|---|---|---|
| 0 | Respuestas de §15 (al menos D-01, D-02, D-06, D-09, D-15). Diagnóstico de solo lectura en QA: definiciones de `inc.*`, filas de `inc.Incidente`, EXECUTE de la cuenta del sitio. | — |
| 1 | Histórico paginado y detalle expandible (§16). Independiente del modelo nuevo. | Diagnóstico de `usp_Historico_Listar` en QA |
| 2 | Migración de esquema (§4) + procedimientos ampliados + auditoría (§5) + regla de acceso (§7), con pruebas LocalDB. | Fase 0 |
| 3 | C#: contrato, almacén, consultas, handlers, tapado en vivo. | Fase 2 |
| 4 | UI: formulario de alta/edición tipo Excel, bitácora, historial, lista paginada. | Fase 3 |
| 5 | Ajustes del histórico por política (bitácora privada, rótulos del Excel). | D-12 |
| 6 | Reportes del libro (por severidad, aplicación, notificador). | Datos reales |

Cada fase con aprobación explícita antes de tocar la BD y una línea en
`CAMBIOS.md` al fusionar a `main`.

---

## 15. Decisiones pendientes

| Id | Pregunta | Recomendación | Bloquea |
|---|---|---|---|
| D-01 | ¿El rol de equipo (`COORDINADOR`/`ADMIN`) implica ver restringidos, o se sigue exigiendo `VER_RESTRINGIDOS`? | Implica (Opción B §7.2) | Fase 2 |
| D-02 | Estado inicial del formulario; mapeo de "Pendiente"; qué escribe `ResueltoUtc`; base del KPI de resueltos | `RESUELTO` en formulario; Pendiente→`ABIERTO`; `ResueltoUtc` al pasar a RESUELTO; KPI por `FinImpactoUtc` | Fase 2 |
| D-03 | ¿Qué pasa con `inc.CatCategoria` (8 categorías que el Excel no tiene)? | Opcional; categoría del Excel en `CategoriaRuta` | Fase 2 |
| D-04 | ¿Se conserva "Título"? | Opcional; la lista usa aplicación + descripción | Fase 2 |
| D-05 | ¿La bitácora es solo el estado y observaciones del Excel, o también notas narrativas? | Estado + observaciones; notas solo si el equipo las pide | Fase 2 |
| D-06 | ¿Aplicación con catálogo (alta por el equipo) o texto libre? | Catálogo con alta desde el formulario | Fase 2 |
| D-07 | Semilla de catálogos (aplicación, resolutor) | Distintos de `crit` revisados por el equipo; `Revisar!` como apoyo | Fase 2 |
| D-08 | Ubicación: texto como el Excel o afectados estructurados | Texto; afectados opcionales | Fase 2 |
| D-09 | ¿Fin obligatorio siempre, o solo en RESUELTO/CERRADO? ¿Tope de duración? | Obligatorio salvo estado abierto; aviso (no bloqueo) arriba de 7 días | Fase 2 |
| D-10 | IM: ¿participantes con cuenta (y nombre visible a lectores) o texto? | Participantes con cuenta; nombre visible | Fase 2 |
| D-11 | ¿Qué es `Factor` / `DuracionFact` (columna oculta)? | No implementar hasta saberlo | No |
| D-12 | Histórico: ¿bitácora y observaciones solo para el equipo? ¿hay registros históricos a ocultar? | Sí, solo equipo | Fase 5. La primera parte la pidió el usuario el 2026-12-08 (sql/57, sin aplicar; equipo = `COORDINADOR`/`ADMIN`, sin `RESPONDEDOR`). Sigue abierto: si `RESPONDEDOR` cuenta como equipo y si hay registros a ocultar. |
| D-13 | Periodo de la lista en vivo: ¿por inicio del incidente o por fecha de registro? | Por inicio (como el Excel) | Fase 2 |
| D-14 | ¿Motivo obligatorio al quitar "Restringido"? ¿Y en toda edición? | Obligatorio al quitar; opcional en lo demás | Fase 2 |
| D-15 | ¿Creador y participantes dejan de ver restringidos por serlo? | Sí | Fase 2 |
| D-16 | ¿El equipo ve el texto con contraseñas en claro para corregirlo? | Tapado para todos; el equipo edita el original en el formulario | Fase 3 |
| D-17 | ¿Qué se hace con `RESPONDEDOR`? | Dejarlo sin asignar | No |
| D-18 | Lectura para todo el tablero: ¿`LECTOR` explícito o implícito? | Explícito | Fase 4 |
| D-19 | ¿Se permite editar un `CERRADO`? ¿Se ofrecen `MITIGADO`, `CERRADO` en la UI? | No ofrecerlos en fase 1 | Fase 4 |

---

## 16. Histórico: paginación de 100 y detalle expandible

> **Estado 2026-12-08:** implementado en `claude-branch` sin commit, junto
> con la parte de D-12 que toca al histórico (bitácora y observaciones solo
> para `COORDINADOR`/`ADMIN`). `sql/57` aplicada el 2026-12-08 (según el usuario).
> Lo que quedó está en `docs/HANDOFF_INCIDENTES_HISTORICO.md` §3.6; lo de
> abajo es el diseño previo. Diferencias: el desempate del orden agrega
> `Hoja, Fila` (único verificado) en vez de suponer `IncidenteId` único, y la
> página fuera de rango devuelve la última.

### 16.1 Lo que existe [HECHO-REPO]

- **`inc.usp_Historico_Listar`** (`sql/52_incidentes_historico.sql`):
  valida rol (`inc.tvf_Acceso`, 51601), periodo obligatorio ≤ 400 días
  (51640), texto ≤ 100 (51641) que busca solo en columnas de identificación
  y trata `% _ [` como literales. Llena `#filtro` con todo lo filtrado,
  devuelve `TOP (@max)` (1–500, por omisión 500) ordenado por
  `FechaInicio DESC, IncidenteId DESC` y un resumen `Total` (todo el filtro),
  `Maximo`, `SinFecha`. **No tiene paginación:** no hay parámetro de
  desplazamiento.
- **`IncidentesHistorico`** (`App_Code/IncidentesHistorico.cs`): `Periodo`
  valida igual que la base; `Listar` manda `@Maximo = MaxFilas (500)`;
  `ArmarLista` tapa cada fila (`Proteger` → `OcultarClaves`, `SinRevisar`,
  `Recortados`); `Detalle` → `inc.usp_Historico_Detalle` y tapa registro y
  tickets.
- **Handlers:** `incidentes_historico.ashx` (GET `desde`, `hasta`, `texto`) y
  `incidentes_historico_detalle.ashx` (GET `id`); los dos con
  `AccesoIncidentes.Exigir(context, AccionIncidentes.Ver)`.
- **UI** (`incidentes/incidentes.js`, sección "historico"): una tabla de 11
  columnas (`#inc-hist-tabla`), "N de Total" (`textoTotalHistorico`); clic o
  Enter/Espacio en una fila abre el detalle en **un panel aparte debajo de
  la tabla** (`#inc-hist-detalle`, `abrirDetalleHistorico`, con
  `scrollIntoView`); la respuesta vieja no pisa a la nueva
  (`histDetalleAbierto`, `histTurno`). Los filtros se leen del formulario en
  cada consulta (`filtrosHistorico`).

### 16.2 Qué se reutiliza de Iniciativas [HECHO-REPO]

El detalle de una **iniciativa** se abre en un panel fijo encima de la página
(`VistaRegistro.abrirDetalle`, `#regDetalle`, `admin/registro-iniciativas.js`):
no es una fila expandible. El patrón de fila expandible y paginada de la
página de Iniciativas está en la **cola de Solicitudes de cambio**
(`admin/solicitudes-cambio.js`, clase `ColaSolicitudes`; prueba
`tools/tests/SolicitudesCambioColaSmoke.js`):

| Pieza | Cómo lo hace `ColaSolicitudes` | Se reutiliza |
|---|---|---|
| Fila expandible | Botón chevron por fila con `aria-expanded` y `aria-controls` (`htmlLista`) | Sí, misma marca y CSS análogo |
| Detalle debajo de la fila | **Una sola** caja `#solDetalle` que se mueve a un `<tr class="ini-sol-exp"><td colspan=N>` insertado tras la fila (`ubicarDetalle`) y se devuelve a su lugar antes de repintar (`rescatarDetalle`) | Sí: `#inc-hist-detalle` hace ese papel |
| Una a la vez | Clic en la abierta la pliega; otra la reemplaza | Sí |
| Clic dentro del detalle | No pliega (`closest('.ini-sol-exp')` → return) | Sí |
| Respuesta vieja | `lecturaDetalle` (contador) | Ya existe `histDetalleAbierto`; se conserva |
| Delegación | Un escucha en la lista (`solLista`) | Ya existe en `#inc-hist-tbody` |
| Paginación | `paginar(total, pagina)`, `htmlPaginas(info)`: "Página X de Y", anterior/siguiente deshabilitados en los extremos, "desde–hasta de total"; `cambiarPagina` cierra el detalle; el filtro vuelve a la página 1 | Sí, la misma UX |
| **Diferencia** | Pagina **en el navegador** (20 por página, el servidor manda todo) | **No** se copia: aquí se pagina en SQL |

`paginar` y `htmlPaginas` son funciones privadas del cierre de
`solicitudes-cambio.js` y su CSS (`.ini-sol-paginas`) vive en la hoja de
Administración, que la página de Incidentes no carga
(`incidentes.html` carga `boton.css`, `dashboard.css` e `incidentes.css`).
[RECOMENDACIÓN] escribir en `incidentes.js` un `paginar`/`htmlPaginas`
equivalente (≈15 líneas, botones `btn linea chico` de `boton.css`) en vez de
mover las de Administración a un archivo compartido: mover código de otro
módulo es una limpieza aparte (regla de alcance de `CLAUDE.md`). Si después
se quiere compartir, se propone por separado.

### 16.3 Cambios requeridos

**SQL (migración nueva con huella de la definición de sql/52):**

```sql
-- Propuesta, no ejecutada. Solo cambia la última consulta y el resumen.
ALTER PROCEDURE inc.usp_Historico_Listar
    @Actor  nvarchar(4000), @Desde date, @Hasta date,
    @Texto  nvarchar(4000) = NULL,
    @Maximo int = 500,            -- tamaño de página (1..500); el sitio manda 100
    @Pagina int = 1               -- nuevo; por omisión = comportamiento actual
AS
...  -- validaciones y #filtro sin cambios
    DECLARE @total int = (SELECT COUNT(*) FROM #filtro);
    DECLARE @paginas int = CASE WHEN @total = 0 THEN 1 ELSE (@total + @max - 1) / @max END;
    DECLARE @p int = CASE WHEN @Pagina IS NULL OR @Pagina < 1 THEN 1
                          WHEN @Pagina > @paginas THEN @paginas ELSE @Pagina END;
    SELECT * FROM #filtro
    ORDER BY FechaInicio DESC, IncidenteId DESC
    OFFSET (@p - 1) * @max ROWS FETCH NEXT @max ROWS ONLY;
    SELECT Total = @total, Maximo = @max, Pagina = @p, Paginas = @paginas,
           SinFecha = (SELECT COUNT(*) FROM crit.Incidente WHERE Anulado = 0 AND FechaInicio IS NULL);
```

- **Compatibilidad:** `@Pagina` opcional con valor 1 = el resultado de hoy
  (TOP en el mismo orden). Llamadores viejos no cambian.
- **Página fuera de rango:** se ajusta a la última (como `paginar` de
  Iniciativas); el resumen devuelve la página real. Con 0 resultados: página
  1 de 1, lista vacía.
- **Orden determinista:** `FechaInicio DESC, IncidenteId DESC` ya existe.
  [NO VERIFICADO] que `crit.Incidente.IncidenteId` sea único (lo comprobado
  es `UX_crit_Incidente_HojaFila`). La migración debe verificarlo (PK o
  índice único sobre `IncidenteId`) y negarse si no; si no lo fuera, el
  desempate sería `Hoja, Fila`.
- **Total con filtros:** ya sale de `#filtro`.
- **Costo:** `#filtro` se llena completo en cada página. [HECHO-LIBRO]
  ~700–830 registros por año y periodo ≤ 400 días: a lo más ~1 000 filas;
  aceptable. Si el cargador de `crit` corre entre dos páginas, el conjunto
  puede moverse (un registro nuevo desplaza una fila). Riesgo aceptado: el
  Excel se carga por lotes; se documenta.
- **Límites sin cambio:** 400 días, 100 caracteres, búsqueda solo en
  identificación.
- **Sin escrituras** en `crit`: el procedimiento solo lee.

**C# (extender clases existentes, sin clases paralelas):**

| Clase / archivo | Cambio |
|---|---|
| `IncidentesHistorico` | `PorPagina = 100` (reemplaza el uso de `MaxFilas` en `Listar`); `Periodo` → acepta `pagina` (entero ≥ 1, tope razonable p. ej. 100 000; inválido = 400) o un método `Pagina(string)` aparte; `Listar` manda `@Pagina`. `ArmarLista` y `Proteger` sin cambio: cada página se tapa igual. |
| `incidentes_historico.ashx` | Lee `q["pagina"]`; sigue delgado. |
| `incidentes_historico_detalle.ashx`, `usp_Historico_Detalle` | Sin cambio (salvo D-12). Cada expansión vuelve a pasar por `Exigir` y por la base. |
| `AccesoIncidentes` / `PermisosIncidentes` | Sin cambio. |

**JS (`incidentes/incidentes.js`):**

- Estado `histAplicados` (los filtros de la **última consulta enviada**, no
  lo que esté escrito en el formulario) y `histPagina`.
- Enviar el formulario: toma los filtros, `histPagina = 1`, cierra el
  detalle.
- Anterior/siguiente: misma consulta con `histAplicados` y otra página;
  cierra el detalle; respeta `histTurno`.
- `pintarHistorico`: "Página X de Y · desde–hasta de Total"; botones
  deshabilitados en extremos; columna de chevron (12 columnas).
- Detalle: `abrirDetalleHistorico` deja de usar el panel separado y
  `scrollIntoView` de bloque; mueve `#inc-hist-detalle` a la fila insertada
  (`ubicar`/`rescatar` como `ColaSolicitudes`); clic en la abierta la pliega;
  "Cargando…" y error dentro de la fila expandida sin tocar la lista;
  `pintarDetalleHistorico` sin cambio (tickets de `crit.TicketMA`,
  `SinRevisar`, `Recortados`).
- Funciones puras nuevas exportadas en `IncidentesVista` (`paginar`,
  `consultaHistorico` con página) para probarlas en Node.

### 16.4 Pruebas

| Caso | Dónde |
|---|---|
| Máximo 100 por página; límites de página; vacío; última página con menos de 100; página > última se ajusta | `IncidentesHistoricoSqlLocalDbSmoke.cs` (L17–L21 hoy prueban el tope de 500: se amplían, no se borran) |
| Orden estable y sin duplicados ni faltantes: unir todas las páginas = el conjunto completo, con empates de `FechaInicio` | Mismo archivo |
| Filtros (periodo + texto) iguales en todas las páginas; `Total` con filtros | Mismo archivo + `IncidentesHistoricoCentralSqlLocalDbSmoke.cs` |
| `@Pagina` omitido = comportamiento anterior | Mismo archivo |
| `pagina` inválida (0, -1, texto, enorme) = 400 antes de la base | `IncidentesHistoricoSmoke.cs` |
| Contraseñas tapadas en cada página y en el detalle expandido | `IncidentesHistoricoCentralSqlLocalDbSmoke.cs` (ya hay "C contraseñas tapadas en el JSON") |
| Sin rol: lista y detalle 403 / 51601 | Existentes; agregar con `pagina` |
| Sin escrituras: `crit` intacto tras listar y detallar | Existente "F5 crit intacto"; repetir tras paginar |
| Cambio de filtro → página 1; anterior/siguiente conservan filtros aplicados aunque el formulario cambió | Prueba nueva headless del DOM en el estilo de `SolicitudesCambioColaSmoke.js` |
| Expandir, plegar, una sola abierta, clic dentro no pliega, cambio de página cierra | Misma prueba headless |
| Cargando y error en la fila sin borrar la lista; respuesta vieja no pinta | Misma prueba headless |
| Tickets de `crit.TicketMA` en el detalle expandido | Existente "D tickets ligados" + headless |
| Funciones puras (`paginar`, consulta con página) | `IncidentesVistaSmoke.js` |

### 16.5 Dependencias y riesgos

- Requiere aprobación para una migración nueva que altera
  `inc.usp_Historico_Listar` en QA, con guarda de huella de la definición de
  sql/52. [NO VERIFICADO] que la definición en QA sea idéntica.
- **No** depende del modelo nuevo de incidentes (§4–§9): se puede hacer
  antes (Fase 1).
- No arreglar el defecto de orden de sql/52 en esta tarea; la migración nueva
  no debe contar objetos totales de `inc`.
- Si se decide D-12 (bitácora del histórico solo para el equipo), toca
  `usp_Historico_Detalle` en la misma migración o en otra; no afecta la
  paginación.
- `IncidenteId` único: verificar en QA antes de prometer "sin duplicados".
