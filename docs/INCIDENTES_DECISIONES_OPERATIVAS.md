# Incidentes: decisiones operativas pendientes

Preguntas para la junta con dirección y el líder de gestión de incidentes,
antes de completar el ciclo de vida del módulo (`inc.*`). Preparado sobre
`claude-branch` en `55250eb`, leyendo el repositorio. **Ninguna respuesta está
decidida**: todas quedan como `PENDIENTE DE DEFINIR` hasta la junta.

Convención: **Bloquea** = sin esta respuesta no se puede diseñar o construir
la parte indicada. **Puede esperar** = se puede construir lo demás y ajustar
después sin rehacer.

---

## 0. Estado actual (referencia para la junta)

Lo que sigue es lo implementado hoy, no una propuesta.

### 0.1 Estados (`inc.Incidente.Estado`, `CK_Incidente_Estado` en sql/51)

El CHECK admite seis valores; el DEFAULT es `ABIERTO`. Desde sql/69 el
formulario ofrece cuatro, con rótulos propios: En curso (`ABIERTO`), En
monitoreo (`MITIGADO`), Resuelto y Cancelado; se eligen al registrar
(`usp_Incidente_Crear`) y al editar (`usp_Incidente_Editar`), en cualquier
dirección. Esta tabla describe sql/72. **Ningún documento del repositorio
define el significado de negocio de ningún estado.**

| Estado | ¿La aplicación lo asigna? | Activo (KPIs Activos, Críticos, Altos) | Efecto actual | Fechas |
|---|---|---|---|---|
| `ABIERTO` | Sí, al registrar (DEFAULT) y al editar | Sí | Editable y asignable | `CreadoUtc` |
| `EN_ATENCION` | No: se conserva si ya lo tenía, pero no se puede pasar a él (51653) | Sí | Se muestra como "En curso"; editable y asignable | Ninguna |
| `MITIGADO` | Sí, al registrar y al editar | Sí | Editable y asignable | Ninguna |
| `RESUELTO` | Sí, al registrar y al editar; exige fin del impacto (51652) | No | Va al final de la lista; editable y asignable | `ResueltoUtc` = fin del impacto; alimenta "Resueltos 7 días". Al salir de `RESUELTO` se borra |
| `CERRADO` | No | No | Se muestra como "Resuelto"; va al final; editable, no asignable (`PuedeAsignar` = 0, 51631 en `usp_Incidente_Asignar`) | `CerradoUtc` existe, **nada la escribe**; sin `ResueltoUtc` no cuenta en "Resueltos 7 días" |
| `CANCELADO` | Sí, al registrar y al editar | No | Va al final, con estilo de cancelado; editable (se puede corregir o volver a otro estado), no asignable | Ninguna columna propia; `ResueltoUtc` queda vacío, así que **no** cuenta como resuelto |

En el histórico del Excel (`usp_Historico_Indicadores`) son activos Pendiente,
En curso y En monitoreo; Cancelado tampoco cuenta como activo ni como resuelto.

El estado **no** cambia quién puede ver un incidente: la visibilidad depende
solo de `Restringido`, del rol y de ser creador o participante.

### 0.2 Roles del módulo (modelo central, sql/53 y sql/54)

Se asignan en `adm.UsuarioModuloRol` (módulo `INCIDENTES`); el sitio los lee
con `AccesoModulo.RolEnIncidentes` y la base con `inc.tvf_Acceso`. Un ADM
global entra como `ADMIN` y ve restringidos. Un rol de Iniciativas o GLPI no
da nada aquí.

| Operación actual | LECTOR | RESPONDEDOR | SUPERVISOR (sql/63, sin aplicar) | COORDINADOR | ADMIN | Dónde se decide |
|---|---|---|---|---|---|---|
| Ver lista y detalle | Sí | Sí | Sí | Sí | Sí | `PermisosIncidentes`, `inc.tvf_Acceso` |
| Ver histórico (Excel) | Sí | Sí | Sí, sin bitácora IM | Sí | Sí | `inc.usp_Historico_*` |
| Registrar incidente | No | No | Sí, siempre como registro de supervisor; sin bitácora, restringidos ni de seguridad | Sí | Sí | `usp_Incidente_Crear` |
| Editar título, descripción, impacto | No | Solo si es participante vigente | Solo registros de supervisor | Sí | Sí | `usp_Incidente_Actualizar` (sin interfaz) |
| Asignar responsable o apoyo | No | No | No | Sí | Sí | `usp_Incidente_Asignar` (sin interfaz) |
| Ser asignado como participante | No | Sí | Solo en registros de supervisor | Sí | Sí | `usp_Incidente_Asignar` (51628, 51658) |
| Administrar roles del módulo | No | No | No | No | Sí | `incidentes_roles.ashx` → `adm.usp_Autorizacion_Asignar` |

**Tipo de registro (sql/63).** Cada incidente capturado es del equipo de
Incidentes o de supervisor, según el rol de quien lo registró. Lo fija la base
al registrarlo y no cambia después (trigger, 51659), aunque lo edite o asigne
el equipo. Es distinto de quién lo registró (`CreadoPor`) y de a quién se
asignó (participantes). Los KPIs son del equipo por omisión; el filtro
«Registrado por: Supervisores» muestra solo los de supervisor, sin el Excel.

**Lo que el supervisor todavía no puede hacer desde la pestaña.** No hay
pantalla para editar, asignar ni cambiar el estado; eso es igual para el
equipo de Incidentes. Mientras no exista:

- Editar un registro de supervisor, aunque la regla ya está en
  `usp_Incidente_Actualizar`. Ese procedimiento solo cambia título,
  descripción e impacto.
- Corregir lo que se capturó mal: severidad, categoría, aplicación,
  ubicación, tickets, horas. No hay procedimiento para eso, para nadie.
- Cambiar el estado, poner el fin del impacto o cerrar un incidente después
  de registrarlo, ni el supervisor ni el equipo. El estado y el fin solo se
  ponen al registrar.
- Asignar responsable o apoyo. El supervisor nunca puede; el equipo solo
  por procedimiento, sin pantalla.

El supervisor sí puede ver la lista, el detalle y el histórico (sin bitácora
IM), registrar, filtrar por «Registrado por» y descargar el Excel.

En la pantalla los roles se llaman distinto (solo el rótulo; los códigos de
la base no cambian): `LECTOR` = Solo consulta, `RESPONDEDOR` = Resolutor,
`COORDINADOR` = Incident manager, `ADMIN` = Administrador del módulo,
`VER_RESTRINGIDOS` = «Ve incidentes de seguridad y restringidos».

`VER_RESTRINGIDOS` es un permiso que se suma (no abre el módulo solo): da
acceso a los incidentes restringidos. Sin él, un restringido lo ven solo su
creador y sus participantes vigentes; el `ADMIN` del módulo **no** lo ve por
serlo. Un `SUPERVISOR` sin el permiso no ve ninguno, ni como creador ni como
participante (sql/63). Nadie cambia su propia cuenta.

### 0.3 Lo que hoy no existe

Cambio de estado, resolución, cierre, reapertura; cambio de severidad,
categoría o `Restringido` después de crear; prioridad; agregar o retirar
afectados después de crear; retirar participantes de apoyo; notas manuales;
valores anteriores y nuevos en la bitácora (el evento `ACTUALIZADO` solo
nombra los campos); referencia a Proactivanet; avisos (la tabla
`inc.Notificacion` existe sin uso); interfaz para editar y asignar.

---

## A. Registro

**A1. ¿Qué información es obligatoria al registrar un incidente?**
Hoy: título, severidad y categoría obligatorios; descripción, impacto, inicio
del impacto y afectados opcionales.
- Por qué importa: los obligatorios se validan en `IncidentesContrato.Crear` y en `inc.usp_Incidente_Crear`; volver obligatorio un campo es un cambio en ambos.
- Afecta: `usp_Incidente_Crear`, `IncidentesContrato`, formulario de alta en `incidentes/`.
- Bloquea: Puede esperar (el alta ya funciona).
- Respuesta: PENDIENTE DE DEFINIR

**A2. ¿Quién puede registrar incidentes?** Hoy: COORDINADOR y ADMIN.
- Por qué importa: si un RESPONDEDOR o un LECTOR debe poder registrar, cambia la matriz de permisos en el sitio y en la base.
- Afecta: `PermisosIncidentes.Puede`, `usp_Incidente_Crear`.
- Bloquea: Puede esperar.
- Respuesta: PENDIENTE DE DEFINIR

**A3. ¿Todo incidente necesita un responsable desde el registro?** Hoy: no; se asigna aparte.
- Por qué importa: si es obligatorio, el alta debe recibir el responsable en la misma transacción, y la lista necesita mostrar los incidentes sin responsable.
- Afecta: `usp_Incidente_Crear`, `usp_Incidente_Asignar`, formulario de alta.
- Bloquea: el diseño del alta definitiva y de los indicadores de asignación.
- Respuesta: PENDIENTE DE DEFINIR

**A4. ¿Cómo se evita que dos personas registren el mismo incidente?** Hoy: solo se evita el reenvío de la misma captura (token).
- Por qué importa: decidir si basta con revisión humana o si el sistema debe advertir posibles duplicados (y con qué criterio).
- Afecta: `usp_Incidente_Crear`, lista.
- Bloquea: Puede esperar.
- Respuesta: PENDIENTE DE DEFINIR

## B. Clasificación

**B1. ¿Cuál es la definición de cada severidad (SEV1 a SEV4)?** Hoy: nombres propuestos (Crítica, Alta, Media, Baja), descripciones vacías.
- Por qué importa: sin definición, cada quien clasifica distinto y los KPIs por severidad no son comparables.
- Afecta: datos de `inc.CatSeveridad` (no el esquema).
- Bloquea: el arranque en producción.
- Respuesta: PENDIENTE DE DEFINIR

**B2. ¿Las 8 categorías actuales son las correctas?** (Red, POS, Base de datos, Aplicaciones, Infraestructura, Seguridad, Operación, Otro).
- Por qué importa: `SEGURIDAD` fuerza que el incidente sea restringido; cambiar o agregar categorías es dato, pero cambiar cuál es de seguridad cambia la visibilidad.
- Afecta: `inc.CatCategoria`, `usp_Incidente_Crear`.
- Bloquea: el arranque en producción.
- Respuesta: PENDIENTE DE DEFINIR

**B3. ¿Se necesita prioridad, además de severidad?** Hoy no existe; el Excel histórico sí la tiene.
- Por qué importa: agregarla es un cambio de esquema en `inc.Incidente` y en sus procedimientos; conviene decidirlo antes de diseñar la reclasificación.
- Afecta: `inc.Incidente`, `usp_Incidente_Crear/Listar/Detalle`, interfaz.
- Bloquea: el diseño de la reclasificación.
- Respuesta: PENDIENTE DE DEFINIR

**B4. ¿Quién puede cambiar severidad, categoría o la marca de restringido después del registro?**
- Por qué importa: hoy no se pueden cambiar. Quitar la marca de restringido a un incidente de seguridad expone información: requiere una regla explícita.
- Afecta: procedimiento nuevo de reclasificación, `PermisosIncidentes`.
- Bloquea: la reclasificación.
- Respuesta: PENDIENTE DE DEFINIR

**B5. ¿Se puede reclasificar un incidente resuelto, cerrado o cancelado?**
- Afecta: mismas piezas que B4.
- Bloquea: la reclasificación.
- Respuesta: PENDIENTE DE DEFINIR

## C. Responsables y participantes

**C1. ¿Qué significa ser responsable de un incidente?** Hoy: uno vigente por incidente; un responsable nuevo releva al anterior.
- Por qué importa: define quién puede avanzar el estado y a quién se le miden los tiempos.
- Afecta: `inc.IncidenteParticipante`, `usp_Incidente_Asignar`, futuros cambios de estado.
- Bloquea: los permisos del ciclo de vida.
- Respuesta: PENDIENTE DE DEFINIR

**C2. ¿Qué pueden hacer los participantes de apoyo?** Hoy: un RESPONDEDOR de apoyo puede editar el texto del incidente.
- Afecta: `usp_Incidente_Actualizar`, futuros cambios de estado.
- Bloquea: los permisos del ciclo de vida.
- Respuesta: PENDIENTE DE DEFINIR

**C3. ¿Quién puede reasignar, y se debe dar un motivo?** Hoy: COORDINADOR y ADMIN, sin motivo.
- Afecta: `usp_Incidente_Asignar`, `inc.IncidenteEvento`.
- Bloquea: la interfaz de asignación (si el motivo es obligatorio).
- Respuesta: PENDIENTE DE DEFINIR

**C4. ¿Se puede retirar a un participante de apoyo? ¿Quién?** Hoy no se puede.
- Afecta: procedimiento nuevo; `inc.IncidenteParticipante` ya tiene `RetiradoPor`/`RetiradoUtc`.
- Bloquea: Puede esperar.
- Respuesta: PENDIENTE DE DEFINIR

**C5. ¿Se puede asignar a alguien que no tenga rol en el módulo?** Hoy no (debe ser RESPONDEDOR o más).
- Por qué importa: asignar a alguien en un incidente restringido le da visibilidad de ese incidente.
- Afecta: `usp_Incidente_Asignar`, alta de roles.
- Bloquea: Puede esperar.
- Respuesta: PENDIENTE DE DEFINIR

## D. Ciclo de vida

**D1. ¿Qué significa cada estado?** (ABIERTO, EN_ATENCION, MITIGADO, RESUELTO, CERRADO, CANCELADO; ver 0.1).
- Por qué importa: hoy solo hay nombres. Si un estado sobra o falta, cambiar el CHECK es un cambio de esquema; mejor saberlo antes del primer procedimiento.
- Afecta: `CK_Incidente_Estado`, `usp_Incidente_Listar` (qué cuenta como activo), interfaz.
- Bloquea: el diseño de los procedimientos del ciclo de vida.
- Respuesta: PENDIENTE DE DEFINIR

**D2. ¿Qué transiciones están permitidas?** (de qué estado a cuál; p. ej., si se puede saltar de ABIERTO a RESUELTO).
- Afecta: procedimiento nuevo de cambio de estado.
- Bloquea: el diseño de los procedimientos del ciclo de vida.
- Respuesta: PENDIENTE DE DEFINIR

**D3. ¿Quién puede hacer cada transición?** (rol del módulo y/o ser responsable).
- Afecta: `PermisosIncidentes`, procedimiento nuevo, `inc.tvf_Acceso` (sin cambios si se usan los roles actuales).
- Bloquea: autorización del ciclo de vida.
- Respuesta: PENDIENTE DE DEFINIR

**D4. ¿Cuál es la diferencia entre resolver y cerrar?** ¿Quién confirma el cierre?
- Por qué importa: hay dos fechas (`ResueltoUtc`, `CerradoUtc`); hoy el formulario ya no ofrece `CERRADO` y lo muestra como "Resuelto", pero `CerradoUtc` sigue sin escribirse.
- Afecta: `inc.Incidente`, KPIs.
- Bloquea: el diseño de los procedimientos y de los KPIs de tiempo.
- Respuesta: PENDIENTE DE DEFINIR

**D5. ¿Cuándo se usa CANCELADO y quién puede cancelar?** (p. ej., registro duplicado o por error).
- Afecta: procedimiento de cambio de estado; KPIs (excluirlo o no).
- Bloquea: el diseño de los procedimientos.
- Respuesta: PENDIENTE DE DEFINIR

**D6. ¿Se permite reabrir? ¿Desde qué estados, a cuál, quién y por cuánto tiempo?**
- Por qué importa: reabrir afecta las fechas de resolución y cierre (borrarlas, conservarlas o registrar varias) y los KPIs.
- Afecta: procedimiento nuevo, `ResueltoUtc`/`CerradoUtc`, bitácora.
- Bloquea: el diseño de los procedimientos.
- Respuesta: PENDIENTE DE DEFINIR

**D7. ¿Qué transiciones exigen motivo o datos adicionales?** (p. ej., solución al resolver, causa al cerrar).
- Por qué importa: los datos requeridos pueden necesitar columnas nuevas.
- Afecta: `inc.Incidente` o `inc.IncidenteEvento`, interfaz.
- Bloquea: el diseño de los procedimientos.
- Respuesta: PENDIENTE DE DEFINIR

**D8. ¿El estado debe cambiar la visibilidad o la edición?** Hoy CERRADO y CANCELADO solo bloquean la asignación; desde sql/69 se pueden editar. Nada cambia la visibilidad.
- Afecta: `usp_Incidente_Editar`, `_Asignar`, `_Detalle`.
- Bloquea: Puede esperar (la regla actual se puede conservar).
- Respuesta: PENDIENTE DE DEFINIR

## E. Afectados

**E1. ¿Se pueden agregar y retirar afectados después del registro? ¿Quién?**
- Afecta: `inc.usp_Incidente_Editar`; `inc.IncidenteAfectado` ya tiene `RetiradoPor`/`RetiradoUtc`.
- Bloquea: Puede esperar.
- Respuesta (usuario, 2026-12-15): sí, al editar el incidente y los mismos que lo editan (campo `AFECTADOS`, sql/73). Quitar un tipo lo retira, no lo borra. Tienda, Sistema y Servicio se conservan o se quitan, no se agregan. sql/73 está escrita y probada solo en LocalDB.

**E2. ¿Basta la captura libre (tipo + clave + texto), o hay que validar contra un catálogo de tiendas, CEDIS, sistemas y servicios?**
- Por qué importa: en este repositorio no hay un catálogo autoritativo de tiendas ni de CEDIS. Validar exige decidir cuál es la fuente.
- Afecta: `inc.IncidenteAfectado.Fuente` (hoy solo `CAPTURA`), formulario.
- Bloquea: Puede esperar (lo capturado hoy se conserva como foto).
- Respuesta: PENDIENTE DE DEFINIR

**E3. ¿Los tipos de afectado son los correctos?** (Tienda, City Club, CEDIS, CAD, Corporativo, Sistema, Servicio, Otro).
- Afecta: `CK_IncidenteAfectado_Tipo` (cambio de esquema), `IncidentesContrato.TiposAfectado`.
- Bloquea: Puede esperar.
- Respuesta (usuario, 2026-12-14): el formulario deja de ofrecer Sistema y Servicio y ofrece Sucursales (`SUCURSAL`, sql/72). Lo ya guardado como Sistema o Servicio se conserva y se sigue mostrando. 2026-12-15: tampoco se ofrece Tienda y Sucursales va primero; lo ya guardado con Tienda se conserva.

## F. Bitácora y auditoría

**F1. ¿Los usuarios pueden agregar notas manuales a la línea de tiempo? ¿Quién?**
- Afecta: `CK_IncidenteEvento_Evento` (cambio de esquema), procedimiento nuevo, interfaz.
- Bloquea: Puede esperar.
- Respuesta: PENDIENTE DE DEFINIR

**F2. ¿Qué cambios deben guardar el valor anterior y el nuevo?** Hoy el evento `ACTUALIZADO` solo nombra los campos.
- Afecta: `inc.IncidenteEvento`, todos los procedimientos de escritura.
- Bloquea: el diseño de los procedimientos (conviene definir el formato una sola vez).
- Respuesta: PENDIENTE DE DEFINIR

**F3. ¿Qué acciones exigen un motivo escrito?** (reasignar, reclasificar, quitar restringido, cancelar, reabrir…).
- Afecta: procedimientos nuevos, interfaz.
- Bloquea: el diseño de los procedimientos.
- Respuesta: PENDIENTE DE DEFINIR

## G. Integraciones

**G1. ¿Se requiere la referencia al ticket de Proactivanet? ¿Obligatoria u opcional? ¿Uno o varios?**
- Por qué importa: hoy no existe columna. El histórico usa `TicketPadreCodigo`. Sería una referencia suave (sin FK), igual que en crit.
- Afecta: `inc.Incidente` (cambio de esquema), alta, detalle.
- Bloquea: el arranque si se exige para operar.
- Respuesta: PENDIENTE DE DEFINIR

**G2. ¿Se necesitan avisos? ¿Por Teams, correo, ambos? ¿Ante qué eventos y a quién?**
- Afecta: `inc.Notificacion` (existe sin uso), un proceso de envío nuevo.
- Bloquea: Puede esperar.
- Respuesta: PENDIENTE DE DEFINIR

**G3. ¿El Excel deja de recibir incidentes nuevos de inmediato o tras un periodo de transición?**
- Por qué importa: un periodo en paralelo crea dos fuentes de verdad; hay que decidir cuál cuenta y cómo se concilian.
- Estado (usuario, 2026-12-14): el cargador del Excel está apagado; `crit.Incidente` es el registro permanente del histórico y los Incident managers lo editan (sql/69; sql/71 quita el requisito `CargaExcelCerrada`). Cada cambio queda en `inc.HistoricoCambio`.
- Observado en QA (diagnóstico de solo lectura, 2026-12-16): el cargador sigue corriendo (cargas 132 a 136, del 11 al 15 de diciembre) y cada carga reinserta todas las filas con IncidenteId nuevos; las ediciones hechas en el tablero el 14 de diciembre se perdieron en `crit.Incidente` y siguen en `inc.HistoricoCambio`. Decisión operativa pendiente con los responsables del libro; nada de esto cambia el cargador.
- Afecta: proceso del Excel y su cargador (no se tocan), KPIs, capacitación.
- Bloquea: el arranque en producción.
- Respuesta: PENDIENTE DE DEFINIR

**G4. ¿A partir de qué fecha `inc.Incidente` es la fuente oficial de incidentes nuevos?**
- Bloquea: el arranque en producción.
- Respuesta: PENDIENTE DE DEFINIR

## H. Reportes

**H1. ¿Qué indicadores operativos se necesitan?** (p. ej., activos por severidad, tiempo a mitigar, a resolver, a cerrar, reaperturas). Hoy: Activos, Críticos, Altos y Resueltos 7 días (este siempre 0).
- Por qué importa: los tiempos dependen de qué fechas registre el ciclo de vida (D4, D6).
- Afecta: `usp_Incidente_Listar` o procedimientos de reporte nuevos.
- Bloquea: el diseño del ciclo de vida (qué fechas guardar).
- Respuesta: PENDIENTE DE DEFINIR

**H2. ¿Los incidentes históricos del Excel siguen fuera de los indicadores en vivo?** Hoy están fuera.
- Afecta: `usp_Incidente_Listar`, `usp_Historico_*`.
- Bloquea: Puede esperar.
- Respuesta: PENDIENTE DE DEFINIR

**H3. ¿Dónde se registra la causa raíz y la atribución de cada incidente (reporte de afectaciones al eHUB para el CIO)?**
- Respuesta (usuario, 2026-12-15): en Gestión de incidentes, en el detalle de cada incidente, capturado o del Excel (sección «Causa raíz y atribución»).
- Respuesta (usuario, 2026-12-16): la capturan solo los Incident managers (COORDINADOR y ADMIN); quien ve el incidente ve la sección. Casi nunca hay causa raíz documentada: todo es opcional y lo que no se capture sale «sin documentar».
- Respuesta (usuario, 2026-12-16): no se crean tablas nuevas; se usan las que ya están en QA (`inc.IncidenteCausa`, `inc.IncidenteCausaCambio`, `inc.usp_Causa_Detalle`, `inc.usp_Causa_Guardar`, creadas el 2026-12-15, vacías al 2026-12-16). Su script SQL no está en el repo.
- Pendiente: la causa de un registro del Excel se guarda por su IncidenteId; el cargador sigue corriendo (ver G3) y cada carga da IDs nuevos, así que esa causa se desliga en la siguiente carga. Lo capturado en el sitio no se afecta.
- Estado: sitio con la sección (`App_Code/IncidentesCausa.cs`, `handlers/incidentes_causa.ashx`, `incidentes/incidentes.js`); pantalla probada en Chrome sin servidor con respuestas simuladas (`tools/tests/IncidentesCausaHeadlessSmoke.js`). Contra los procedimientos de QA no probado.

---

## Mapa de dependencias

| Para poder… | Decisiones obligatorias | Mejoras opcionales (pueden esperar) |
|---|---|---|
| Diseñar los procedimientos del ciclo de vida | D1, D2, D4, D5, D6, D7, F2, F3, H1, B3 | D8, F1 |
| Implementar la autorización | D3, B4, B5, C1, C2, C3 | A2, C4, C5, E1 |
| Completar la interfaz | Todo lo anterior + A3 | A4, E2, E3, F1, G2 |
| Arrancar en producción | B1, B2, G1, G3, G4 + lo anterior | G2, H2, E2 |

Lo que **no** depende de la junta: mostrar en la interfaz editar (texto) y
asignar tal como ya existen en el servidor (si C3 exige motivo, se agrega
después); y corregir la postcondición de
sql/52 (defecto de orden de migraciones), con su propia aprobación.
