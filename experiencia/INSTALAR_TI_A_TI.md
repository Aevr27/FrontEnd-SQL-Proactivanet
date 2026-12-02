# Botón «TI a TI» de Experiencia: cómo se instala

El botón **TI a TI** de la pestaña Experiencia quita de toda la pestaña los
requerimientos de TI a TI. Abre **sin** ellos («Sin TI a TI»): en cuanto
llega su conteo se restan solos. Al picarlo cambia a «Incluidos» y los
vuelve a sumar. Mientras llega el conteo (o si falla) el volumen va completo.
Funciona como «Sin proveedores» de SLA.

## Qué quita

La misma regla de la página «Camino a 7,000» (el `89_mapa_reduccion.sql` v2,
que decidió el dueño; ese script no está en este repositorio). La regla del
sitio vive en `App_Code/TicketTIaTI.cs`. Son **peticiones de
servicio** (las SorIA Peticiones no) que cumplen una de dos condiciones:

- son del servicio **S-Servicios TI**, las notifique quien las notifique;
- son del cliente **OAT** y **no las notifica una tienda**. «Tienda» es la
  regla de sitio del 89: empieza con número, City Club, Cedis o Cad, o trae
  algún dígito y ninguna `\` (las cuentas de dominio la llevan). CEDIS y
  City Club se quedan.

Las de **S-Acceso Aplicaciones - Permisos** que cumplen la regla se quitan
igual que las demás: no hay opción para dejarlas.

Cómo se comporta en la pantalla:

- **El número entre paréntesis.** El rótulo («TI a TI (1,180)») dice cuántos
  hay en lo que se ve: el SLOT 0 o el mes en curso, con los filtros de dueño y
  el tipo de registro. Con «Incidentes» es 0, porque todos son requerimientos.
- **Qué cambia.** Con el botón puesto cambian:
  - las tarjetas, gráficas y tablas;
  - el histórico y el pronóstico;
  - «Volumen menos Cierres de incidentes masivos» y su serie en la Evolución.
- **La nota.** Arriba de las tarjetas aparece una nota con cuántos se quitaron
  y qué incluye.
- **Qué no cambia.** Tickets Reduce, % Efectividad Reducción, las listas de
  iniciativas y la descarga de tickets, que siempre va sin filtros.
- **Cuándo vuelve a «Sin TI a TI».** Con «Limpiar», al cambiar de pestaña y al
  volver a abrir el tablero. No se guarda en ningún lado. El estado por
  omisión es la constante `TI_SIN_POR_OMISION` de `experiencia.js`.

## Qué se copia al servidor

**No hay cambios en la base de datos.** Se copian estos archivos del sitio:

| Archivo | Qué cambia |
|---|---|
| `App_Code/TicketTIaTI.cs` | **Nuevo.** La regla, en un solo lugar. |
| `App_Code/ExperienciaTIaTI.cs` | **Nuevo.** Cuántos de TI a TI hay por categoría y periodo. |
| `handlers/experiencia_ti.ashx` | **Nuevo.** Lo sirve a la pestaña. |
| `App_Code/ExperienciaQueries.cs` | La descarga trae la clase de TI a TI (el handler pide siempre «Todos»). |
| `App_Code/ExperienciaAutomatizados.cs`, `App_Code/DashboardQueries.cs` | Los automatizados aceptan el botón. SLA no lo ofrece. |
| `handlers/experiencia_automatizados.ashx` | Lee `?ti=excluir`. `experiencia_exportar.ashx` no lo lee: la descarga va sin filtros. |
| `experiencia/experiencia.js`, `.html`, `.css` | El botón, la nota y la ayuda. |
| `dashboard.js` | Avisa a Experiencia al volver a su pestaña desde otra. |

Hay que copiar todo `App_Code` junto: si falta `TicketTIaTI.cs` o
`ExperienciaTIaTI.cs`, el sitio no compila.

## Cómo se ve que quedó

1. Abre la pestaña Experiencia. El botón aparece deshabilitado con «TI a TI
   (…)» y en un momento muestra su número y cambia a «Sin TI a TI»: «Volumen
   Actual» baja exactamente lo que dice el rótulo y aparece la nota. Los datos
   se piden después de pintar la pestaña, así que la pestaña no tarda más en
   abrir.
2. Para ver la respuesta directa, abre
   `handlers/experiencia_ti.ashx?anio=2026`. Debe traer `regla`, `categorias`
   y `categorias_v2`.
3. Pica el botón. Cambia a «Incluidos», «Volumen Actual» vuelve a subir lo
   mismo y la nota se va.
4. Revisa «Volumen menos Cierres de incidentes masivos». Si dice «Error al consultar SLA» solo con
   el botón puesto, la cuenta del sitio no puede ejecutar `dbo.fn_CategoriaC1`
   (con el botón, los automatizados la usan directo). Concentración ya llama
   igual a `dbo.fn_CategoriaC1C2`. Prueba
   `handlers/experiencia_automatizados.ashx?modo=mes&fecha_inicio=2026-01-01&fecha_fin=2026-11-30&ti=excluir`.
   Solo hace falta si la cuenta del sitio no tiene ya EXECUTE sobre el
   esquema `dbo` (según `DASHBOARD.md`, en QA `PROACTIVANETAD` lo tiene; qué
   login usa el sitio lo dice el `Web.config` del servidor). En ese caso el
   permiso sería `GRANT EXECUTE ON dbo.fn_CategoriaC1 TO [cuenta del sitio];`,
   y se pide aparte, con aprobación: no forma parte de esta instalación.

Si `experiencia_ti.ashx` falla, el botón dice «TI a TI (sin dato)» y se
queda deshabilitado. El resto de la pestaña sigue igual. Con el corte de
respaldo (sin handler), el botón no aparece.

## Cómo se probó

- `tools/tests/TiATiExperienciaSmoke.js` (node). Con datos inventados prueba
  el volumen con y sin el botón, el tipo de registro, el modo Mes,
  que nada quede negativo, que todo vuelva igual al apagarlo, lo que se pide
  al servidor, «Limpiar» y la vuelta a la pestaña. Si `89_mapa_reduccion.sql`
  está junto a la raíz del repositorio, compara las constantes de la regla
  contra las del 89; si no, ese caso sale como SKIP.
- `tools/tests/TiATiSqlLocalDbSmoke.cs` (LocalDB, base desechable). Corre
  el SQL del sitio sobre tickets escritos a mano, cada uno con la clase que
  la regla le debe dar: la columna del export, la lectura de
  `experiencia_ti.ashx` por SLOT y por mes, y el predicado de los
  automatizados con y sin el botón. Las vistas son réplicas y la
  colación es la de LocalDB: no sustituye la comprobación en QA de arriba.
- El arnés de Docker original, `pruebas/correr_ti_a_ti_experiencia.sh`
  (comparaba contra los tickets de la prueba del 89), **no está en este
  repositorio** y no se corrió.
