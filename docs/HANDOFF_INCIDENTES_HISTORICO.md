# Entrega: Histórico de incidentes (crit) en Gestión de incidentes

Documento de traspaso para implementar la sección **Histórico** dentro del
módulo Incidentes. Escrito el 2026-12-07 sobre la rama `incident-management`,
revisando el repositorio (no de memoria). Cuando se implemente, lo que siga
vigente pasa a los encabezados del código y a `DASHBOARD.md`; este archivo se
puede borrar entonces.

Convención: **[verificado]** = leído en el repositorio o en una salida de QA
que pegó el usuario; **[no verificado]** = supuesto o pendiente de comprobar.

> **Estado (2026-12-07): implementado** en la rama `incident-management`
> (`App_Code/IncidentesHistorico.cs`, `handlers/incidentes_historico*.ashx`,
> vista "Histórico (Excel)" en `incidentes/`). Solo probado en LocalDB y con
> pruebas offline; **nada validado en QA**. Siguen abiertos: el defecto de
> sql/52 (§3.5), el periodo por omisión (se usó la sugerencia: últimos 365
> días) y las preguntas de §11. El tope de texto por campo del detalle
> (50 000 caracteres, recortado con aviso) es una decisión nueva, porque
> los largos reales no están verificados. Cuando se cierre §3.5 y §11, este
> archivo se puede borrar.
>
> **2026-12-08, en `claude-branch` (sin commit):** páginas de 100 en SQL,
> detalle en un panel bajo el paginador y `BitacoraIM` / `Observaciones` solo
> para el equipo (D-12). `sql/57` (§3.6) **aplicada 2026-12-08** (según el usuario);
> §3.1, §3.2 y la interfaz de §8 describen lo de sql/52 y lo que la
> sustituye se marca ahí.

---

## 1. Objetivo y alcance

Una sección de solo lectura, separada de la lista en vivo, que muestre los
incidentes del registro histórico `crit.Incidente` (lo llena el proceso del
Excel de incidentes críticos, `crit.usp_CargarExcel` y compañía).

| | En vivo | Histórico |
|---|---|---|
| Tabla | `inc.Incidente` (sql/51) | `crit.Incidente` (cargador del Excel) |
| Escritura | Formulario del tablero (`incidentes_guardar`) | **Nunca** desde el tablero |
| Restringidos | Sí (`Restringido`, `VeRestringidos`) | No existen en crit |
| KPIs | Activos, Críticos, Altos, Resueltos 7 días | **No cuenta en ningún KPI** |
| Fechas | UTC en base, se muestran en hora de México | Tal cual están guardadas, **sin zona** |

Debe permitir: periodo (máx. 400 días), búsqueda, hasta 500 filas, abrir el
detalle de un registro y ver sus tickets de `crit.TicketMA` ligados por
`IncidenteId`.

Fuera de alcance: escribir en crit, tocar el cargador, reglas de duplicados,
KPIs del histórico, tiempos medios, rediseñar el módulo.

## 2. Estado de la rama y del repositorio

- Rama: `incident-management` (no crear otra). HEAD al escribir esto:
  `444d6d0`. Árbol de trabajo limpio. **[verificado]**
- Commits relevantes, del más viejo al más nuevo:
  - `6e5a1f8` fase 1 del módulo (sql/51, handlers, página) detrás de
    `IncidentesHabilitado`.
  - `58992e5` formulario de alta.
  - `bae9c3a` `sql/diag/diag_crit_historico.sql` (diagnóstico de crit, solo lectura).
  - `5c60fc2` `sql/52` + rollback, `App_Code/OcultarClaves.cs`, pruebas de
    paridad e integración. **Solo SQL y la clase de tapado; ningún handler ni
    interfaz.**
  - `c259829` autorización central (sql/53, sql/54) con Incidentes y GLPI.
  - `94a13eb` sql/55 (rol `GESTOR` de Iniciativas).
  - `4699c10` + `444d6d0` sql/56 (quita `inc.UsuarioRol` y los procedimientos
    congelados) y retiro de `adm.Interruptor`.
- No hay en el sitio **ningún** consumidor de `inc.usp_Historico_*` ni de
  `OcultarClaves`: `grep` en `App_Code`, `handlers`, `incidentes` solo los
  encuentra en sql/52 y en las pruebas. **[verificado]**

## 3. sql/52 tal como está

Archivos: `sql/52_incidentes_historico.sql`, `sql/52_incidentes_historico_rollback.sql`.
Crea dos procedimientos; 0 tablas, 0 datos, no altera nada existente.

### 3.1 `inc.usp_Historico_Listar`

```
@Actor  nvarchar(4000)          -- identidad de IIS, nunca del navegador
@Desde  date                    -- incluido
@Hasta  date                    -- EXCLUIDO
@Texto  nvarchar(4000) = NULL   -- recortado; vacío = sin filtro; máx. 100
@Maximo int = 500               -- fuera de 1..500 se usa 500
```

- Acceso: `IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@Actor)) THROW 51601`.
- Periodo: `@Desde`/`@Hasta` no nulos, `@Hasta > @Desde`,
  `DATEDIFF(DAY, @Desde, @Hasta) <= 400`; si no, `THROW 51640`.
- Texto > 100 caracteres: `THROW 51641`. `%`, `_` y `[` son literales.
- Filtro: `Anulado = 0`, `FechaInicio >= @Desde AND FechaInicio < @Hasta`.
- Búsqueda **solo** en `Tienda, TiendaNombre, TicketPadreCodigo, Aplicacion,
  Categoria, Tipo`. Nunca en texto libre: buscar en Descripción/Solución
  permitiría adivinar contraseñas letra por letra aunque la pantalla las tape.
- Resultado 1 (hasta `@max` filas, `ORDER BY FechaInicio DESC, IncidenteId DESC`):
  `IncidenteId, FechaInicio, FechaFin, DuracionMin, Tipo, Severidad,
  Prioridad, Estado, Tienda, TiendaNumero, TiendaNombre, CantidadSucursales,
  Aplicacion, Categoria, TicketPadreCodigo, Resolutor, Alcance, Nivel2,
  Nivel3, Fuente, TicketsMA` (conteo de `crit.TicketMA` por `IncidenteId`).
- Resultado 2 (una fila): `Total` (todas las que cumplen, antes del tope),
  `Maximo`, `SinFecha` (registros no anulados sin `FechaInicio`, de **toda**
  la tabla, no del periodo).

### 3.2 `inc.usp_Historico_Detalle`

```
@Actor       nvarchar(4000)
@IncidenteId int
```

- Sin rol: `51601`. Inexistente o anulado: `51620`.
- Resultado 1 (una fila): `IncidenteId, Fuente, Hoja, Fila, Anio, Mes, Tipo,
  QuienNotifico, HoraIncidente, HoraAvisoIM, HoraWR, FechaInicio, FechaFin,
  DuracionMin, Tienda, TiendaNumero, TiendaNombre, CantidadSucursales,
  TicketPadre, TicketPadreCodigo, TicketsRelacionados, TicketProblema,
  OtroTicket, Prioridad, Severidad, Estado, Resolutor, Aplicacion, Categoria,
  Descripcion, Solucion, Observaciones, LocucionIVR, IM, BitacoraIM,
  SeRealizoCambio, C1, C2, C3, C4, AplicacionMA, CausaIM, FamiliaIM, Origen,
  OrigenDetalle, RespaldoFallo, Alcance, Intermitente, Detecto, AvisoMin,
  Avisos, Nivel2, Nivel3, CreadoEn, ModificadoEn`.
  **No** devuelve `Original`, `Huella`, `CargaId`, `ReglasVersion` ni datos
  de anulación o del cargador.
- Resultado 2: tickets de `crit.TicketMA WHERE IncidenteId = @IncidenteId`
  (`CodigoTicket, FechaRegistro, Tienda, Motivo, MotivoFinal, SinContacto,
  Alcance, Nivel2, Nivel3`), `ORDER BY FechaRegistro, CodigoTicket`.
- El texto sale **tal cual** está en crit: taparlo es trabajo del sitio.

### 3.3 Cómo lee crit

- Por **encadenamiento de propietarios**: `inc`, `crit` y las tablas son de
  `dbo`; la cuenta del sitio (`PROACTIVANETAD`) no necesita ni tiene SELECT
  sobre crit. La guarda de 52 lo comprueba y la prueba de LocalDB pone
  `DENY SELECT ON SCHEMA::crit` para demostrarlo. **[verificado en repo y LocalDB]**
- EXECUTE: lo da `GRANT EXECUTE ON SCHEMA::inc` de `sql/51_incidentes_permisos.sql` (51P).
- La guarda de 52 compara 65 columnas con su tipo (de
  `diag_crit_historico.sql` corrido en QA el 2026-12-07). Si crit cambia,
  52 se niega a instalarse; **ya instalada, no vuelve a comprobarlo**.

### 3.4 Errores (los traduce `IncidentesContrato.DesdeSql`, sin cambios)

| Número | Significado | HTTP / tipo actual |
|---|---|---|
| 51601 | sin rol activo en Incidentes | 403 `SinPermiso` |
| 51620 | registro no existe o anulado | 404 `NoEncontrado` |
| 51640 | periodo inválido | 400 `SolicitudInvalida` |
| 51641 | texto > 100 | 400 `SolicitudInvalida` |

(51640 también lo usaban los procedimientos congelados de sql/54; esos ya no
existen tras sql/56.)

### 3.5 Defecto conocido de sql/52 (no tocar sin aprobación)

La guarda acepta `inc` con 21 o 15 objetos, pero la postcondición exige
`@inc = 23` (`sql/52_incidentes_historico.sql:234`). Aplicada **después** de
sql/56 (15 + 2 = 17) siempre haría ROLLBACK. En QA no afecta (52 se aplicó
antes que 56). Importa para un ambiente nuevo (producción) si el orden es
otro. Corregirlo es un cambio de migración: proponerlo aparte, con
aprobación explícita del usuario. Para las pruebas, aplicar en el orden real
de QA (ver §14).

### 3.6 sql/57: páginas y bitácora del equipo (aplicada 2026-12-08)

Archivos: `sql/57_incidentes_historico_pagina_bitacora.sql` y su rollback.
`ALTER` de los dos procedimientos; 0 tablas, 0 datos, sin GRANT. La guarda
exige el texto de sql/52 (huella SHA2_256 sin espacios), `inc.tvf_Acceso`
con `Rol` y un índice único, habilitado y sin filtro cuya única columna
clave sea `IncidenteId` (PK, UNIQUE o índice único; las columnas incluidas
no cuentan). Si falta, se niega sin cambiar nada.

- `usp_Historico_Listar @Pagina int = NULL`. Con valor: 100 por página,
  `OFFSET/FETCH` después de filtrar; `< 1` = `51642` (400); más allá de la
  última = la última. Resumen: `Total` (del filtro activo), `Pagina`,
  `Paginas`, `PorPagina`, `SinFecha`. Sin `@Pagina`: el contrato de §3.1
  (TOP 500, `Maximo`), solo para que el sitio anterior siga listando entre
  la migración y el despliegue; el sitio nuevo siempre manda `@Pagina`.
- Orden en los dos modos: `FechaInicio DESC, IncidenteId DESC` (y
  `Hoja, Fila` al final, sin efecto). Determinista porque `IncidenteId` es
  único y la lista lee solo `crit.Incidente` (sin JOIN; `TicketsMA` es un
  `COUNT` escalar): una fila por incidente, sin repetidos ni faltantes
  entre páginas mientras los datos no cambien. `(Hoja, Fila)` no sirve de
  respaldo: en QA su índice único tiene filtro.
- Evidencia, **verificado en QA el 2026-12-08** (consultas de solo lectura
  del usuario en `Tickets_Proactivanet`, `AZVMBDCENTRALQA`):
  `PK_crit_Incidente` = PRIMARY KEY única sin filtro sobre `IncidenteId`;
  0 repetidos en 2918 filas, 0 sin Hoja/Fila; `UX_crit_Incidente_HojaFila`
  único **con filtro** (texto del filtro no visto); huellas de sql/52 y de
  `inc.tvf_Acceso` (sql/54) iguales al repositorio; `GRANT EXECUTE` sobre
  `inc` a `PROACTIVANETAD`; `inc` y `crit` de `dbo`; 0 dependencias de
  otros objetos sobre los dos procedimientos. Jobs de `msdb`: sin permiso
  para leerlos (no verificado).
- **Solo probado en LocalDB** (no en QA): aplicar 57 con el índice
  (Hoja, Fila) filtrado y la PK; los rechazos sin clave válida (sin PK, con
  filtro, compuesta, deshabilitada, no única) sin cambiar nada; 57R y
  reaplicar; el sitio anterior (`d107b80`) contra 57 (lista igual; el
  detalle ya no muestra la bitácora a nadie).
- `usp_Historico_Detalle`: `BitacoraIM` y `Observaciones` salen del
  resultado 1 y van en un **resultado 3** que solo existe si
  `inc.tvf_Acceso(@Actor)` da `COORDINADOR` o `ADMIN` (el ADM global es
  `ADMIN`). Son los roles que registran incidentes
  (`PermisosIncidentes`: `Crear`); `LECTOR` y `RESPONDEDOR` no lo reciben.
- El sitio (`IncidentesHistorico.ArmarDetalle`) además quita los dos campos
  si la acción `VerBitacoraHistorica` no se cumple con el rol del request;
  `bitacora: true` en la respuesta solo si de verdad se entregan.
- Despliegue: **primero 57**, después el sitio (contra sql/52 el sitio nuevo
  no lista: 8145). Rollback: 57R deja el texto de sql/52.

## 4. Objetos de base y esquemas verificados

- `crit.Incidente`: columnas y tipos de la lista de §3.1/§3.2 confirmados por
  la guarda de 52 (65 columnas). Índices: `IX_crit_Incidente_Fecha`
  (FechaInicio), `UX_crit_Incidente_HojaFila` (Hoja, Fila; con filtro en
  QA, 2026-12-08), `PK_crit_Incidente` (IncidenteId; QA, 2026-12-08). Tipos relevantes:
  fechas `datetime2`; horas `time`; `RespaldoFallo`, `Intermitente`, `Anulado`
  `bit`; texto `nvarchar` (longitudes **[no verificado]**; algunas pueden ser
  `max`).
- `crit.TicketMA`: `CodigoTicket nvarchar, FechaRegistro datetime2, Tienda int,
  IncidenteId int, Motivo varchar, MotivoFinal varchar, SinContacto bit,
  Alcance varchar, Nivel2 nvarchar, Nivel3 nvarchar`.
- Relación ticket–incidente: `TicketMA.IncidenteId` sin FK (crit solo tiene
  una FK, en `SrvEstadoAlias`). Inventario del usuario del 2026-12-05: 2906
  incidentes, 1622 tickets, **solo 102 con IncidenteId**; los demás se agrupan
  por `Grupo` (incidente "por tickets", que el detalle no muestra).
  **[cifras de QA según el usuario; no re-verificadas]**
- `inc.tvf_Acceso` (versión de sql/54, vigente en QA): ADMIN si la cuenta es
  ADM global y el módulo INCIDENTES está activo; si no, su rol de nivel más
  bajo en INCIDENTES (LECTOR < RESPONDEDOR < COORDINADOR < ADMIN). Sin fila =
  sin acceso.

## 5. Arquitectura C# y flujo de autorización

Petición a `handlers/incidentes_*.ashx`:

1. **Módulo HTTP** (`AdminAccesoModulo`, en `App_Code/AccesoAdmin.cs`) llama
   `AccesoIncidentes.Revisar` (`App_Code/AccesoIncidentes.cs:137`) para toda
   ruta que `EsRuta` reconoce: `~/incidentes/…` y `~/handlers/incidentes_*`.
   **Un handler nuevo debe llamarse `incidentes_…ashx` para quedar detrás de
   la puerta.**
2. **Handler**: primera línea `AccesoIncidentes.Exigir(context, AccionIncidentes.Ver)`
   (`:150`). Hace: interruptor `IncidentesHabilitado` (si no es `"true"`, 404),
   identidad de IIS (`AccesoAdmin.IdentidadEscritura`), permiso por acción
   (`PermisosIncidentes.Puede`) y **mismo origen** (`AccesoAdmin.ExigirMismoOrigen`)
   para todo lo que no es GET/HEAD.
3. **Rol**: `AccesoIncidentes.Rol` → `AccesoModulo.De(ctx)` (una llamada a
   `adm.usp_Autorizacion_Cuenta` por request) → `AccesoModulo.RolEnIncidentes`
   (`App_Code/AccesoModulo.cs:161`). ADM global = ADMIN con VeRestringidos;
   un rol de Iniciativas o GLPI no da nada aquí.
4. **Base**: el procedimiento repite la regla con `@Actor =
   AccesoIncidentes.Identidad(context).Original`.
5. **Respuesta**: `IncidentesHttp.Responder` (`App_Code/IncidentesContrato.cs`)
   serializa con `JavaScriptSerializer`; errores como `{error, tipo}`; los
   THROW 516xx con su texto; cualquier otro error, registrado y con mensaje
   seguro.

`AccionIncidentes.Ver` lo tiene cualquier rol válido (LECTOR en adelante), lo
mismo que exige `EXISTS inc.tvf_Acceso` en los procedimientos. **No hace falta
un rol nuevo ni una acción nueva.** El histórico no tiene restringidos.

Lecturas existentes: `App_Code/IncidentesQueries.cs` (`Ejecutar` es privado;
`Fila` en `:153` **agrega `Z` a todo `DateTime`** y pasa `byte[]` a
hexadecimal). Ese mapeo **no sirve para crit**: marcaría como UTC fechas de
zona desconocida. Ver §8.

## 6. Tapado de contraseñas (`App_Code/OcultarClaves.cs`)

- Copia en .NET de `Motor.ocultarClaves` (`analisis/motor.js`, la autoridad).
  `tools/tests/OcultarClavesParidadSmoke.cs` comprueba que den lo mismo en
  más de 20 000 casos.
- `OcultarClaves.Texto(string)`: reemplaza el valor después de una etiqueta
  (contraseña, clave, password, pwd, secreto…) por `****` cuando "parece
  clave" (separador `:`/`=`, dígito o símbolo). Lanza
  `RegexMatchTimeoutException` si pasa de 2 s.
- `OcultarClaves.Proteger(IDictionary<string, object> fila)`: aplica `Texto`
  a **todo valor string** de la fila; si alguno agota el tiempo lo deja en
  `null` y devuelve su nombre en la lista (vacía = todo revisado). Otras
  excepciones se propagan.
- **Hoy no lo usa nada del sitio.** **[verificado]**

Integración requerida:

- Aplicar `Proteger` a **cada fila** que salga del servidor: la del detalle,
  cada ticket y también cada fila de la lista (no traen texto libre, pero
  `Tienda`, `Categoria`, etc. vienen del Excel). Antes de serializar.
- Falla cerrada: campo no revisado = `null` más una lista
  (`"sinRevisar": ["Descripcion", …]`) para que la interfaz diga "no se pudo
  revisar este texto". Cualquier otra excepción: 500 por
  `IncidentesHttp.Responder`, sin datos. **Nunca** devolver el texto original
  como respaldo.
- Para poder probar la falla sin un texto patológico, dejar una costura
  (p. ej. `public static Func<IDictionary<string, object>, List<string>> Tapar
  = OcultarClaves.Proteger;`) en la clase nueva, no en `OcultarClaves`.
- Si se cambia la regla, se cambia en `motor.js` y en la copia, y se corre la
  paridad.

## 7. Archivos

Crear:

| Archivo | Qué |
|---|---|
| `App_Code/IncidentesHistorico.cs` | Validación de parámetros (periodo, texto), llamada a los dos procedimientos, mapeo de filas **sin zona**, tapado y armado del JSON. Sin `HttpContext` salvo lo mínimo, para probarlo sin IIS. |
| `handlers/incidentes_historico.ashx` | `GET ?desde=aaaa-mm-dd&hasta=aaaa-mm-dd&texto=…` → lista + resumen. |
| `handlers/incidentes_historico_detalle.ashx` | `GET ?id=<IncidenteId>` → registro + tickets. |
| Prueba de integración en LocalDB (nueva, o ampliar `IncidentesHistoricoSqlLocalDbSmoke.cs`) | Ver §10. |

Modificar:

| Archivo | Qué |
|---|---|
| `incidentes/incidentes.html` | Selector de vista y tarjeta del histórico (§8). Actualizar el comentario de cabecera (lista de handlers). |
| `incidentes/incidentes.js` | Vista histórica; funciones puras nuevas exportadas en `IncidentesVista`. |
| `incidentes/incidentes.css` | Estilos mínimos de la vista. |
| `tools/tests/IncidentesAccesoSmoke.cs` | Puerta y handlers nuevos (sin SQL). Su comentario de compilación enumera los `.ashx`: agregar los nuevos. |
| `tools/tests/IncidentesVistaSmoke.js` | Funciones puras nuevas. |
| `DASHBOARD.md` (sección de Incidentes) | Una línea: qué es el histórico y de dónde sale. |

No hace falta tocar `dashboard.js`/`dashboard.html`: `TableroIncidentes`
monta `incidentes.html` y carga `incidentes.js`; todo va dentro de esos tres
archivos.

## 8. Plan de interfaz

**Dónde.** Dentro de la pestaña Incidentes, bajo el encabezado, un selector de
dos vistas (botones con `aria-pressed` o `role="tablist"`):
`En vivo` | `Histórico (Excel)`. La vista en vivo queda exactamente como está.

**En vivo** (sin cambios): banner crítico, KPIs, filtros, lista, detalle,
alta, roles.

**Histórico**: al activarla se **ocultan** banner crítico, KPIs, filtros en
vivo, lista y detalle en vivo (no se borran ni se recargan). Se muestra una
tarjeta propia:

- Aviso fijo: "Registro histórico de incidentes críticos (Excel). Solo
  lectura; sus pendientes y resueltos se suman a los indicadores de En
  vivo." (antes "no cuenta"; cambió con sql/58).
- Filtros **dentro de la tarjeta** (regla del proyecto: los controles propios
  de una vista van en su tarjeta, no en la barra común): `Desde`, `Hasta`
  (ambos incluidos para la persona), `Buscar` con la nota "Busca en tienda,
  ticket padre, aplicación, categoría y tipo" y botón `Buscar`. Periodo por
  omisión: **[decisión abierta]** sugerencia: últimos 365 días hasta hoy.
- Carga perezosa: la primera petición al histórico se hace al abrir la vista,
  no al entrar a la pestaña.
- Tabla: Fecha inicio, Fecha fin, Duración (min), Tipo, Severidad, Estado,
  Tienda (número y nombre), Aplicación, Categoría, Ticket padre, Tickets.
  Total: "Se muestran N de T; acota el periodo o la búsqueda" si T > N.
  (Con sql/57: "Página p de n · T registros", Anterior / Siguiente con los
  filtros de la última búsqueda; Buscar vuelve a la página 1.)
  Si `SinFecha > 0`: nota "X registros sin fecha de inicio no aparecen en
  ningún periodo".
- Detalle: panel propio (`inc-hist-detalle`), distinto del detalle en vivo
  (los ids son de otra tabla). (Con sql/57: la tabla tiene scroll propio;
  el panel va debajo de Anterior / Siguiente, fuera de ese scroll; una fila
  marcada a la vez, pedido al abrirla; la bitácora va en su propio grupo
  solo con `bitacora: true`.) Título "Histórico · <Tienda> · <fecha>".
  Campos agrupados (identificación, tiempos, clasificación, texto libre,
  procedencia "Excel: hoja <Hoja>, fila <Fila>"). Texto libre con
  `textContent`/`Escape.escapar`, saltos de línea preservados. Campos en
  `sinRevisar`: "No se pudo revisar este texto; no se muestra."
- Tickets: lista o tabla dentro del detalle (Código, Fecha de registro,
  Tienda, Motivo, Motivo final, Sin contacto, Alcance). Vacío: "Sin tickets
  ligados a este registro." No afirmar que no hubo tickets: solo los ligados
  por `IncidenteId`.
- Estados: "Cargando…", vacío ("Ningún registro en ese periodo" /
  "…con esa búsqueda"), error con `Reintentar`, 403 ("Tu cuenta no tiene
  acceso…"), 400 con el mensaje del servidor.
- Distinción visual: rótulo "Histórico" en el título de la tarjeta y del
  detalle, sin las clases de severidad de la vista en vivo (`inc-sev-*`): la
  severidad de crit es texto libre del Excel, no `SEV1..9`.

**Fechas, sin zona.** Las fechas de crit salen como texto
`"aaaa-mm-ddThh:mm:ss"` **sin `Z`** y las horas `time` como `"hh:mm:ss"`. Se
muestran tal cual (`dd/mm/aaaa hh:mm`) **sin convertir ni decir "hora de
México"**: de qué reloj salen no está verificado. `fechaHora()` actual
devuelve `—` para textos sin `Z` (a propósito): usar una función nueva, no
cambiar esa. Los parámetros `desde`/`hasta` del histórico **no** pasan por
`MexicoAUtc`: se comparan contra el valor guardado.

**Periodo inclusivo.** La persona elige `hasta` incluido; el handler llama con
`@Hasta = hasta + 1 día`. Límite: `(hasta + 1) - desde <= 400` días, validado
en C# (400 antes de abrir conexión) y otra vez en la base.

**Refresco automático.** `refrescar()` hoy recarga lista, detalle y roles. El
histórico no necesita refresco automático; si se agrega, solo con la vista
visible y sin borrar lo que se ve si falla.

## 9. Seguridad

- Toda petición pasa por la puerta del módulo y por `Exigir(…, Ver)` en el
  handler. Nada de lo que la interfaz esconda cuenta como seguridad.
- Sin rol nuevo, sin tabla de permisos nueva, sin leer `Web.config` para
  permisos. ADM global entra (ADMIN); el ADMIN de Iniciativas o un operador
  de GLPI no.
- La identidad es la de IIS; `@Actor` nunca sale de la query string.
- Solo GET. Rechazar otros métodos con 405 como los handlers actuales.
  `Exigir` ya hace la verificación de mismo origen para lo que no es GET/HEAD.
- Tapado antes de serializar, falla cerrada (§6). Prueba: ningún valor
  sembrado (`Abc123`, etc.) aparece en el JSON.
- Búsqueda solo en columnas de identificación (ya lo impone sql/52; no
  agregar búsqueda en texto libre en C# ni en el navegador).
- No pedir ni agregar GRANT sobre crit. No usar consultas de texto contra
  crit o inc desde C#: solo los procedimientos.
- `JavaScriptSerializer` por omisión corta en ~2 MB: un detalle con
  `BitacoraIM` enorme daría 500. Fijar `MaxJsonLength` razonable o recortar
  con aviso **[tamaños reales no verificados]**.
- Restringidos en vivo: no tocar `inc.usp_Incidente_*` ni `inc.tvf_Acceso`.

## 10. Pruebas

Infraestructura existente: LocalDB desechable (`GestionAdminPrueba_*`, exenta
de aprobación), smoke offline con fuentes falsas, `node` para lo puro.
Compilar con `csc` de .NET 4 (C# 5). En Git Bash: `MSYS_NO_PATHCONV=1` y
rutas Windows en `/out:` y en los fuentes.

Base (antes de cambiar nada, 2026-12-07):

| Prueba | Resultado |
|---|---|
| `IncidentesHistoricoSqlLocalDbSmoke` | OK 58 |
| `IncidentesSqlLocalDbSmoke` | OK 127 |
| `IncidentesAccesoSmoke` | OK 184 |
| `AutorizacionCentralSqlLocalDbSmoke` | OK 256 |
| `IncidentesVistaSmoke.js` | OK 22 |
| `OcultarClavesParidadSmoke` (+ `OcultarClavesParidad.js`) | OK 8 (20 028 casos) |
| `MotorOcultarClavesSmoke.js` | Todo paso |

A cubrir:

1. **Integración SQL con el modelo central.** `IncidentesHistoricoSqlLocalDbSmoke`
   usa solo sql/51 (roles viejos); QA ya está en el modelo central. Hace
   falta una base con el orden real de QA: `51 → 51P → 52 → 53 → 54 → 56`
   (`AutorizacionCentralSqlLocalDbSmoke` tiene el armado de `dbo.UsuariosAdmin`
   y de 53). Casos: ADM global entra; LECTOR del módulo entra; ADMIN de
   Iniciativas, GESTOR, GLPI.OPERADOR y sin rol → 51601; asignación inactiva →
   51601.
2. **Lista**: límites del periodo (400 sí, 401 no, fin = inicio no),
   búsqueda literal y solo en identificación, tope 500 con `Total` real,
   vacío, anulados fuera.
3. **Detalle**: tickets ligados, anulado/inexistente → 404.
4. **C# sin IIS**: validación de parámetros (fechas mal formadas, `hasta <
   desde`, 400/401 días, texto > 100, `id` no numérico), mapeo de fechas sin
   `Z` y de `time`, `bit`, nulos.
5. **Tapado**: valores sembrados con contraseña en Descripcion, Solucion,
   Observaciones, BitacoraIM, CausaIM, OrigenDetalle, Motivo de ticket → el
   JSON no los contiene; falla simulada con la costura → campo `null` +
   `sinRevisar`; excepción → 500 sin datos.
6. **Puerta/handlers** (`IncidentesAccesoSmoke`): interruptor apagado → 404;
   sin rol / rol de otro módulo → 403; POST → 405 (o 403 por origen);
   cada rol del módulo pasa.
7. **Separación**: después de cargar el histórico, el resumen en vivo
   (`incidentes_lista`) no cambia; `inc.usp_Incidente_Listar` intacto; las
   suites existentes siguen con los mismos totales.
8. **Interfaz (puro)** en `IncidentesVistaSmoke.js`: consulta del histórico,
   fecha sin zona, texto de total/tope, `SinFecha`.

Ninguna prueba de LocalDB vale como validación en QA o producción.

## 11. Limitaciones y preguntas abiertas

- **Duplicados**: el histórico no descarta nada por `Original` ni `Huella`.
  Cómo los usa Modo Autónomo **no está verificado** (el cuerpo de los
  procedimientos salió cortado en el diagnóstico). Hasta revisarlo, los
  conteos pueden no coincidir con Análisis → Modo Autónomo. Mostrarlo en el
  aviso o en el pie si el usuario lo pide; no inventar regla.
- **Reloj de las fechas** de crit: desconocido. Se muestran sin zona.
- **Tickets por `Grupo`**: no se muestran (sql/52 solo liga por `IncidenteId`).
- **Periodo por omisión**: decisión del usuario.
- **Tamaño de textos** (`nvarchar(max)`?): sin verificar.
- **Versión de sql/52 en QA**: existen los dos procedimientos (§14), pero no
  se comparó su texto con el del repositorio.
- **Postcondición de sql/52** tras 56: §3.5.

## 12. Exclusiones: no tocar

- `crit.*` (tablas, procedimientos del cargador, datos).
- Migraciones `sql/51` a `sql/56` y sus rollbacks (aplicadas en QA). sql/52
  tampoco sin aprobación explícita (§3.5).
- `inc.tvf_Acceso`, `inc.usp_Incidente_*`, `adm.*`, `AccesoModulo`,
  `AutorizacionAdmin`, `AccesoIncidentes` (salvo que una prueba demuestre un
  defecto, y entonces en un commit aparte).
- `OcultarClaves.cs` y `analisis/motor.js` (salvo un defecto de paridad).
- KPIs en vivo, sus textos y `inc.usp_Incidente_Listar`.
- `Web.config` real, despliegue, QA, producción. `MOCK_DATA` nunca en `true`
  en el repositorio.
- `main`: no push, no merge.

## 13. Orden sugerido

1. Leer este documento y los archivos citados; `git status`/`git log`.
2. Correr las pruebas base (§10) y anotar resultados.
3. `App_Code/IncidentesHistorico.cs`: validación + mapeo sin zona + tapado
   con costura. Pruebas offline.
4. Los dos handlers. Ampliar `IncidentesAccesoSmoke`.
5. Prueba de integración LocalDB con el orden de QA y el modelo central.
6. Interfaz: selector, tarjeta, detalle, estados. Funciones puras + prueba.
7. Regresión completa (§10). Actualizar comentarios de cabecera tocados y
   `DASHBOARD.md`.
8. Revisar el diff; commit(s) y push a `origin/incident-management`.

## 14. Estado de SQL y despliegue

| Hecho | Estado | Fuente |
|---|---|---|
| sql/51 aplicada en QA | verificado | sys.objects pegado por el usuario 2026-12-07: objetos de inc creados 2026-12-06 21:46 |
| sql/52 aplicada en QA | **verificado que existen** `inc.usp_Historico_Listar` y `_Detalle` (creados 2026-12-07 12:18:03) | misma salida |
| Texto de sql/52 en QA = repositorio | **no verificado** | — |
| sql/51P (EXECUTE sobre `inc`) en QA | **no verificado** aquí | comprobar con `HAS_PERMS_BY_NAME` como en la postcondición de 52 |
| sql/53, 54, 55, 56 aplicadas en QA | verificado (salidas pegadas o confirmación del usuario, 2026-12-07) | 56: `APLICADA, ObjetosInc 17, DenyInc 29` |
| 30R (`adm.Interruptor` quitado) | aplicado según el usuario; salida no guardada | — |
| Orden real en QA | 51 → 52 → 53 → 54 → 55 → 56 | fechas de creación y conversación |
| Código de `incident-management` desplegado en el sitio de QA | **no verificado** | — |
| `IncidentesHabilitado` en el Web.config de QA | **no verificado** | — |
| Producción | no hay ambiente aparte: `AZVMBDCENTRALQA` y la VM son lo que usan los usuarios (dicho por el usuario 2026-12-08) | — |
| sql/58 (KPIs del Excel: `inc.usp_Historico_Indicadores`) | **aplicada 2026-12-08** según el usuario (salida no guardada); KPIs revisados por el usuario en el sitio | LocalDB: `IncidentesHistoricoCentralSqlLocalDbSmoke` (sección I) |
| sql/59 (alta con los campos del Excel; bitácora del equipo; sugerencias) | **aplicada 2026-12-08** según el usuario (salida no guardada). Con 59 el sitio de antes ya no registra (51651) |
| sql/61 (descarga en Excel del histórico: `inc.usp_Historico_Exportar`) | **aplicada 2026-12-08** según el usuario (salida no guardada). Sin ella el botón avisa que falta (501) | LocalDB: `IncidentesHistoricoCentralSqlLocalDbSmoke` (sección X), headless D1-D6 |
| sql/60 (filtros del histórico: severidad, estado, tipo, aplicación) | **aplicada 2026-12-08** según el usuario (salida no guardada); filtros probados por el usuario en el sitio | LocalDB: `IncidentesHistoricoCentralSqlLocalDbSmoke` (sección F), `IncidentesHistoricoSmoke` (FV), headless H1-H3 | LocalDB: `IncidentesHistoricoCentralSqlLocalDbSmoke` (sección E), `IncidentesAccesoSmoke` (V), headless A2-A5 |
| sql/57 (páginas, bitácora del equipo) | **aplicada 2026-12-08** según el usuario (salida no guardada); sitio nuevo desplegado y probado por el usuario | LocalDB: `IncidentesHistoricoCentralSqlLocalDbSmoke` |
| Precondiciones de sql/57 en QA | **verificadas 2026-12-08** (solo lectura): huellas, `tvf_Acceso`, PK sobre `IncidenteId`, permisos, dueños | salida pegada por el usuario; ver §3.6 |
| `IncidenteId` único en `crit.Incidente` | **verificado en QA 2026-12-08**: `PK_crit_Incidente`, 0 repetidos | misma salida |
| Jobs de `msdb` que usen los procedimientos | **no verificado** (sin permiso de lectura en `msdb`) | — |

Comprobación en QA (solo lectura, la corre el usuario):

```sql
SELECT OBJECT_ID(N'inc.usp_Historico_Listar'), OBJECT_ID(N'inc.usp_Historico_Detalle');
EXECUTE AS USER = N'PROACTIVANETAD';
SELECT HAS_PERMS_BY_NAME(N'inc.usp_Historico_Listar', N'OBJECT', N'EXECUTE'),
       HAS_PERMS_BY_NAME(N'inc.usp_Historico_Detalle', N'OBJECT', N'EXECUTE');
REVERT;
EXEC inc.usp_Historico_Listar @Actor = N'SORIANA\T_ANDRESVR', @Desde = '2025-12-07', @Hasta = '2026-12-08';
```

Antes de sql/57 (solo lectura): huellas que su guarda espera, la clave
única sobre `IncidenteId` (y el resto de índices) y si `IncidenteId` se
repite. Resultado en QA del 2026-12-08: §3.6.

```sql
SELECT h.Objeto, Igual = CASE WHEN HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
         CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 2147483647),
         NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')) = h.Huella THEN 1 ELSE 0 END
FROM (VALUES (N'inc.usp_Historico_Listar', N'PROCEDURE inc.usp_Historico_Listar', 0xE465484DFD4A384A14C527880730423647BE2E51100888D3DEE92AA414821EEC),
             (N'inc.usp_Historico_Detalle', N'PROCEDURE inc.usp_Historico_Detalle', 0xFCB5FCEA990AB353F4486FEB34AB2BDBBE897E160A7C6D2A1D2A79CA431CC89F)) AS h (Objeto, Cabecera, Huella);
SELECT x.name, x.is_unique, x.is_primary_key, x.has_filter, x.is_disabled, Columna = COL_NAME(c.object_id, c.column_id), c.key_ordinal, c.is_included_column
FROM sys.indexes AS x JOIN sys.index_columns AS c ON c.object_id = x.object_id AND c.index_id = x.index_id
WHERE x.object_id = OBJECT_ID(N'crit.Incidente') ORDER BY x.name, c.key_ordinal;
SELECT Repetidos = COUNT(*) - COUNT(DISTINCT IncidenteId) FROM crit.Incidente;
```
