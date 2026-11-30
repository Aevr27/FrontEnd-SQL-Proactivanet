# Propuesta — Optimizar las consultas de volumen de Experiencia (fase 2)

Fecha: 2026-11-30 · Rama `claude-branch` (HEAD `e201f3a`) · Solo investigación.

En esta investigación no se modificó código, vistas ni procedimientos, no se
ejecutó SQL en QA ni en producción y no se crearon índices. Las consultas
SQL de este documento son **propuestas**: ninguna se ha corrido.

Cada afirmación lleva una marca:

- **[C] Confirmado**: está en el código o en el repositorio, o es una
  medición de la fase 1.
- **[H] Hipótesis**: es plausible, pero falta comprobarla (ver §6).

---

## 1. Línea base medida (fase 1, localhost contra QA) [C]

| Tramo (`Server-Timing`) | ms | Filas |
|---|---:|---:|
| `vol_slot_exec` | **5 907.8** | |
| `vol_slot_read` | 199.5 | 10 658 |
| `vol_mes_exec` | **3 392.9** | |
| `vol_mes_read` | 80.6 | 4 914 |
| `corte` | 429.2 | |
| `serializar` | 55 | |
| **total servidor** | **10 190.9** | |

Las dos lecturas de volumen suman **9 580.8 ms (94 % del servidor)**. Casi
todo es `_exec`, es decir, el tiempo hasta que SQL Server entrega la primera
fila; recorrer el reader cuesta 280 ms. En el navegador: fetch 10 199.5 ms,
`json` 51.8 ms, descarga 32.9 ms y primer `renderAll` 1 664.8 ms (fuera del
alcance de este documento; ver §9).

### 1.1 Distribución real por SLOT (2026-11-30, payload de localhost contra QA) [C]

Medida con el script de §3.3 sobre el payload de `experiencia.ashx`, sin
consultas SQL nuevas. En esa misma corrida el servidor midió
`vol_slot_read filas=10661`, igual a los 10 661 pares categoría–slot del
payload.

| Dato | Valor |
|---|---:|
| Slots que lee SQL | **0..23** (24; desde ~2024-12-11) |
| Tickets que agrega la lectura SLOT | **404 020** |
| En slots 0–9 (los que usa el tablero) | **132 853** (32.9 %) |
| En slots 10–23 (se leen y no se usan) | **271 167** (**67.1 %**) |
| Slots negativos | 0 |
| Pares categoría–slot: total / en 0–9 | 10 661 / 4 482 |
| Tickets del año en MES (meses 1–11 de 2026) | 149 282 |

### 1.2 Estimación corregida [H, sustentada en las mediciones]

La estimación lineal de antes (`vol_slot_exec` ≈ 1.9 s con 0–9) **era
demasiado optimista**. SLOT procesa 2.71 veces los tickets de MES, pero
tarda solo 1.74 veces más, así que el tiempo no es proporcional a los
tickets: tiene una parte fija. Un modelo de dos términos que reproduce las
dos mediciones:

- `T = a·N_todos + b·N_pasan`;
- `a` ≈ 4.7 µs por fila (recorrer `vw_Tickets` completa, ~1.9 s fijos por
  lectura);
- `b` ≈ 9.8 µs por ticket que pasa el filtro (UDF + agregación).

Con slots 0–9: **`vol_slot_exec` ≈ 3.2 s** (hoy 5.9 s; −2.6 s) y
`vol_slot_read` ≈ 84 ms. La parte fija solo se quita con la propuesta C + B
+ índice.

### 1.3 TI a TI (`experiencia_ti.ashx`, misma corrida) [C]

| Tramo | ms | Filas |
|---|---:|---:|
| `ti_slot_exec` | **7 617.3** | |
| `ti_slot_read` | 17.8 | 2 750 |
| `ti_mes_exec` | **6 795.9** | |
| `ti_mes_read` | 1.6 | 1 185 |
| **total** | **14 455.5** | |

- Medido: las dos lecturas suman **14.4 s**, más que todo
  `experiencia.ashx`. Como van en serie después del primer render, la
  pestaña queda en «Sin TI a TI» hasta los **~25 s**.
- Hipótesis: SLOT y MES casi empatan (1.12 veces), aunque MES filtra por
  año. Eso sugiere que en QA casi todo el costo de TI a TI es fijo sobre
  toda la tabla: el JOIN a `dbo.Tickets` y la clase (`fn_CategoriaC1` +
  `LIKE`) calculada por fila antes de filtrar. El plan lo confirmaría
  (§6.1).

---

## 2. Cómo se consulta hoy

### 2.1 SQL exacto de `LeerVolumen` [C]

`ExperienciaQueries.LeerVolumenMedido` arma este texto:

```sql
-- SLOT (anio = 0: sin WHERE)
SELECT Periodo = Slot, Llave = [Categoria V2],
       Inc = SUM(ISNULL([Incidencia], 0)), SorInc = SUM(ISNULL([SorIA Incidentes], 0)),
       Pet = SUM(ISNULL([Petición de Servicio], 0)), SorPet = SUM(ISNULL([SorIA Peticiones], 0)),
       Total = SUM([Total general])
FROM dbo.vw_TBSlotCAT
GROUP BY Slot, [Categoria V2]

-- MES
SELECT Periodo = Mes, Llave = [Categoria V2], ...mismo SELECT...
FROM dbo.vw_TBMesCAT
WHERE Anio = @anio
GROUP BY Mes, [Categoria V2]
```

El `GROUP BY` de afuera colapsa `Aplica` y `[Tipo relación]`, que la vista
sí agrupa.

### 2.2 Cadena de dependencias

```
LeerVolumen (SLOT)                       LeerVolumen (MES)
   │                                        │  WHERE Anio = @anio
dbo.vw_TBSlotCAT                         dbo.vw_TBMesCAT
   GROUP BY Slot, CategoriaV2,              GROUP BY Anio, Mes, CategoriaV2,
            Aplica, TipoRelacion                     Aplica, TipoRelacion
   SUM(CASE TipoTicket ...) x4, COUNT_BIG   (igual)
   │                                        │
dbo.vw_TicketsSlotsBase                  dbo.vw_TicketsMesBase
   CategoriaV2 = fn_NormalizaCategoria(t.Categoria)   (igual)
   C1   = fn_CategoriaC1(t.Categoria)       Anio = YEAR(t.FechaRegistro)
   C1C2 = fn_CategoriaC1C2(t.Categoria)     Mes  = MONTH(t.FechaRegistro)
   TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)),''),'Sin tipo')
   WHERE FechaRegistro IS NOT NULL          WHERE FechaRegistro IS NOT NULL
     AND Slot IS NOT NULL
   │                                        │
dbo.vw_Tickets  (Slot = FLOOR(DATEDIFF(DAY, FechaRegistro,
                 DATEADD(HOUR,-6,SYSUTCDATETIME()))/30.0))
   │
dbo.Tickets
```

| Objeto | Qué tan seguro es el texto |
|---|---|
| `vw_TicketsSlotsBase`, `vw_TBSlotCAT`, las tres funciones | Copia del script «Descargar script v2 usando vw_Tickets.sql» que se guarda en `tools/tests/VolumenTiposVistasSqlLocalDbSmoke.cs` [C en el repo; que sea igual a QA es H] |
| `vw_TicketsMesBase`, `vw_TBMesCAT` | **Réplica**: `09_slots_por_mes.sql` no está en ningún repositorio [H] |
| `vw_Tickets.Slot` | Texto recuperado, «no idéntico byte a byte» (`DASHBOARD.md`); los rangos de los slots 0–10 se comprobaron contra QA el 2026-11-09 [C/H] |

### 2.3 Funciones escalares [C, sobre la copia]

```sql
fn_NormalizaCategoria(@Categoria NVARCHAR(500)) -- WITH SCHEMABINDING
  = LTRIM(RTRIM(REPLACE(ISNULL(@Categoria,N''), NCHAR(160), N' ')))
fn_CategoriaC1 / fn_CategoriaC1C2 -- llaman a fn_NormalizaCategoria, DECLARE + IF + varios RETURN
```

Las vistas `CAT` solo usan `CategoriaV2`. `C1` y `C1C2` no salen de la
vista base hacia arriba, así que el optimizador debería quitarlas del plan
[H]. Por fila quedaría una sola llamada a UDF: `fn_NormalizaCategoria`.

Hay dos detalles de semántica que cualquier reemplazo debe conservar [C]:

- **Recorte a 500 caracteres.** El parámetro es `NVARCHAR(500)`, así que una
  categoría más larga se recorta sin aviso.
- **Intercalación.** El resultado de la UDF lleva la intercalación por
  defecto de la base, no la de la columna `Tickets.Categoria`. El
  `GROUP BY CategoriaV2` compara con esa intercalación.

---

## 3. Análisis de la causa

### 3.1 Qué es seguro [C]

1. **SLOT no tiene filtro de periodo.** `Slot` nunca es NULL para un ticket
   con `FechaRegistro` (es un `FLOOR` de un `DATEDIFF`). Por eso
   `WHERE Slot IS NOT NULL` no descarta nada y la consulta agrega **todo el
   historial**. El tablero solo usa `slot_nums` = 0..9 (`SLOTS = 10`). Las
   tarjetas, gráficas, histórico y pronóstico solo leen esos slots, y Admin
   (`VolumenSlot0PorCategoria`) solo el 0.
2. **MES filtra por `YEAR(FechaRegistro)`.** El predicado no usa índices
   sobre `FechaRegistro` y se evalúa fila por fila.
3. **Las dos lecturas van en serie** en una conexión. El tiempo es la suma.
4. **`corte` es `SELECT MAX(FechaUltimaCargaDW) FROM dbo.Tickets`**, una
   consulta aparte de 429 ms.
5. **Ya hay precedente en el sitio.** Concentración filtra
   `v.Slot >= 0 AND v.Slot <= @Slot` y usa rangos
   `FechaRegistro >= @Desde AND FechaRegistro < @HastaExcl`
   (`App_Code/ConcentracionQueries.cs`).

### 3.2 Qué dicen las mediciones [H, con evidencia]

- **SLOT procesa más filas que MES.** SLOT devuelve 10 658 filas
  (slot, categoría) y MES 4 914 (mes, categoría) del año en curso, 2.17
  veces más. Con unas 30 categorías activas por periodo, eso apunta a unos
  22 a 24 slots contra unos 11 meses: SLOT agrega cerca del doble de
  periodos, **más de la mitad fuera de 0–9**.
- **El filtro de MES llega antes que la UDF.** MES tarda 3.4 s contra 5.9 s
  de SLOT: 0.57 veces el tiempo para un año contra todo el historial. Si
  `WHERE Anio = @anio` no se aplicara **antes** de calcular
  `fn_NormalizaCategoria`, las dos tardarían casi lo mismo, porque
  recorrerían y normalizarían las mismas filas. La diferencia sugiere que el
  filtro baja por debajo del `GROUP BY` y del cálculo de la UDF.
  - *Para la fase 2:* un `WHERE Slot BETWEEN 0 AND 9` en SLOT bajaría igual
    y recortaría el trabajo en proporción a las filas que quedan fuera.
- **Lo más probable es que domine la UDF por fila, no la lectura.** Con
  unos 400 mil tickets, 5.9 s son unos 15 µs por fila. Es el orden típico de
  una UDF escalar que no se expande en la consulta (una invocación por fila,
  más un plan en serie). Leer unos 400 mil registros de una tabla con buen
  ancho de fila suele costar cientos de ms, no segundos. **Sin el plan real
  no se puede afirmar.**
- **La agregación pesa poco.** Son unos 400 mil registros a menos de 11 mil
  grupos con `SUM(CASE ...)`, lineal y barato frente a la UDF.

### 3.3 Qué falta para confirmarlo (ver §6.1)

- Plan real de las dos consultas: operador de lectura, filas por operador,
  dónde está el *Filter* respecto al *Compute Scalar* de la UDF y
  `NonParallelPlanReason`.
- Versión, nivel de compatibilidad y `is_inlineable` de las funciones (con
  SQL 2019+ y compatibilidad ≥ 150, la UDF podría expandirse ya).
- `MIN/MAX(Slot)` y filas por slot.
- Índices existentes en `dbo.Tickets`.

**Comprobación que no toca SQL**, en la consola del navegador con el tablero
abierto. Solo lee el payload que ya baja:

```js
fetch('/handlers/experiencia.ashx').then(r => r.json()).then(d => {
  const porSlot = {};
  d.categorias_v2.forEach(c => Object.entries(c.vol_slot).forEach(([k, v]) => porSlot[k] = (porSlot[k] || 0) + v));
  console.table(porSlot);   // slots que llegan y tickets en cada uno
});
```

Si aparecen slots ≥ 10 con volumen grande, §3.2 queda confirmado, junto con
el beneficio de la propuesta A.

---

## 4. Propuestas

Las tres conservan las cifras del tablero. Van de menor a mayor alcance.

### A. Acotar SLOT a 0–9 (solo C#, sin tocar vistas)

```sql
SELECT Periodo = Slot, Llave = [Categoria V2], ...igual...
FROM dbo.vw_TBSlotCAT
WHERE Slot >= 0 AND Slot <= @slotMax          -- @slotMax = SLOTS - 1 = 9
GROUP BY Slot, [Categoria V2]
```

Lo mismo en la lectura SLOT de TI a TI (`ConsultaTIaTI`, sobre
`vw_TicketsSlotsBase`), para que las dos ventanas coincidan.

| Revisión | Resultado |
|---|---|
| Numeración y zona horaria de SLOT | Sin cambio: se filtra **la misma columna** `vw_Tickets.Slot`, no se recalcula nada [C] |
| Slots 0–9 | Mismas filas y mismas sumas: un filtro sobre la llave de agrupación no cambia los grupos que quedan [C] |
| Qué deja de llegar | Slots ≥ 10, que nadie lee, y `Slot < 0` (tickets con fecha futura, que hoy llegan como slot −1 y tampoco se leen) [C] |
| Incidentes / requerimientos, normalización, Aplica / TipoRelación | Sin cambio: misma vista, mismas columnas [C] |
| Resta de TI a TI | Compatible: los dos lados con la misma ventana. `restarSerie` recorre las llaves del volumen [C] |
| Admin (`VolumenSlot0PorCategoria`) | Sin cambio en el resultado (solo usa el slot 0). Podría pedir `@slotMax = 0` y leer aún menos (opcional) |
| Contrato JSON | Mismas llaves; `vol_slot` deja de traer valores 10+ |

- **Beneficio esperado [H]:** si la mitad de las filas está en slots ≥ 10,
  `vol_slot_exec` baja cerca de 50 % (unos −3 s), `vol_slot_read` también
  cerca de 50 %, y la lectura SLOT de TI a TI en la misma proporción. Solo
  sirve si el filtro baja antes de la UDF; §3.2 lo sugiere y el plan lo
  confirmaría.
- **Riesgo:** bajo. Un consumidor externo que leyera slots ≥ 10: no se
  encontró ninguno (grep en `experiencia.js`, Efectividad y Admin).
- **Archivos:** `ExperienciaQueries.cs` (`LeerVolumenMedido`, con el filtro
  solo para la vista SLOT) y `ExperienciaTIaTI.cs`.

### B. Rango de fechas que pueda usar un índice (solo C#; ayuda de verdad **solo con índice**)

**MES.** `YEAR(FechaRegistro) = @anio` ⇔
`FechaRegistro >= @desde AND FechaRegistro < @hasta`, con
`@desde = anio-01-01 00:00` y `@hasta = (anio+1)-01-01 00:00`. Es exacto
para `datetime`, `datetime2` y `date` [C]. **Pero** `vw_TBMesCAT` no expone
`FechaRegistro`, así que el rango no se puede poner sobre la vista: hay que
leer la vista base (`vw_TicketsMesBase`) con el `GROUP BY` en el texto de C#.
Eso es la propuesta C.

**SLOT.** Hay un predicado redundante, que no cambia el resultado y que sí
podría usar un índice:

```sql
WHERE Slot >= 0 AND Slot <= 9                         -- el que decide (igual que A)
  AND FechaRegistro >= DATEADD(DAY, -300,             -- 1 día de margen
        CAST(CAST(DATEADD(HOUR, -6, SYSUTCDATETIME()) AS date) AS datetime))
```

Como `Slot ≤ 9` ⇔ `DATEDIFF(DAY, FechaRegistro, hoyMx) < 300` ⇔
`fecha(FechaRegistro) ≥ fecha(hoyMx) − 299`, el rango con 300 días incluye
todo lo que el `Slot` acepta. El `Slot` sigue decidiendo, así que el
resultado es exactamente el de A. `SYSUTCDATETIME()` se evalúa una sola vez
por sentencia [C]: los dos predicados ven el mismo «hoy».

- **Beneficio:** **casi nulo sin un índice** sobre `dbo.Tickets(FechaRegistro)`.
  Sin él, SQL Server recorre la tabla completa igual que hoy. Se documenta
  porque es el requisito para que el índice de §5 sirva [C, por cómo
  funcionan los índices].
- **Riesgo:** nulo para el resultado. Sirve solo si C se implementa.

### C. Leer las vistas base con la normalización en línea (C#; el mayor ahorro probable)

Se deja de pasar por las vistas `CAT` y se agrupa sobre la vista base. La
llamada a `fn_NormalizaCategoria` se reemplaza por **la misma expresión**,
escrita en la consulta y con su tipo e intercalación:

```sql
-- Propuesta para MES. SLOT: Periodo = t.Slot y el WHERE de A/B en lugar del rango del año.
SELECT Periodo = MONTH(t.FechaRegistro),
       Llave   = x.CategoriaV2,
       Inc     = SUM(CASE WHEN x.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END),
       SorInc  = SUM(CASE WHEN x.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END),
       Pet     = SUM(CASE WHEN x.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END),
       SorPet  = SUM(CASE WHEN x.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END),
       Total   = COUNT_BIG(*)
FROM dbo.vw_Tickets AS t
CROSS APPLY (SELECT
    -- = dbo.fn_NormalizaCategoria(t.Categoria): parametro NVARCHAR(500) y
    --   resultado con la intercalacion de la base
    CategoriaV2 = CAST(LTRIM(RTRIM(REPLACE(
                    ISNULL(CAST(t.Categoria AS NVARCHAR(500)) COLLATE DATABASE_DEFAULT, N''),
                    NCHAR(160), N' '))) AS NVARCHAR(500)),
    -- = TipoTicket de la vista base
    TipoTicket  = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo')) AS x
WHERE t.FechaRegistro IS NOT NULL
  AND t.FechaRegistro >= @desde AND t.FechaRegistro < @hasta     -- = YEAR(FechaRegistro) = @anio
GROUP BY MONTH(t.FechaRegistro), x.CategoriaV2
```

Las expresiones salen de la **copia** o la **réplica** de las vistas. Antes
de implementar hay que compararlas con el `OBJECT_DEFINITION` de QA (§6.1).

| Revisión | Cómo se conserva |
|---|---|
| Normalización | La misma expresión de la UDF, con `CAST(... AS NVARCHAR(500))` (el recorte del parámetro) y `COLLATE DATABASE_DEFAULT` (la intercalación del resultado de la UDF), para que el `GROUP BY` agrupe igual |
| Incidentes / requerimientos | Los mismos `CASE` de la vista `CAT`. Se suman los conteos sin `NULLIF`: `NULLIF(...,0)` + `ISNULL(...,0)` de hoy da lo mismo [C] |
| Aplica / TipoRelación | Hoy se agrupan en la vista y se vuelven a sumar en C#. Sin agruparlos, los `SUM`/`COUNT` dan lo mismo [C] |
| Llave vacía / NULL | `ISNULL(...,'')` igual que la UDF. `Acumular` sigue descartando la llave vacía [C] |
| Meses | `MONTH`/`YEAR` sobre la misma `FechaRegistro`, con rango exacto (B) |
| SLOT | Se lee `t.Slot` de `vw_Tickets` (no se recalcula) con el filtro de A |
| Resta de TI a TI | `ConsultaTIaTI` tiene que usar **la misma** expresión (o seguir con la UDF, que da lo mismo si la expresión es exacta). Las llaves tienen que coincidir carácter por carácter |

- **Beneficio esperado [H]:** si la UDF por fila domina (§3.2), quitarla
  elimina su costo por fila y además permite un plan en paralelo. Del orden
  de **9.6 s → 1–2 s** para las dos lecturas juntas. Con un índice en
  `FechaRegistro` (§5), MES leería solo su año.
- **Riesgos:**
  - Medio. Copia en C# la lógica de las vistas, y `vw_TicketsMesBase` /
    `vw_TBMesCAT` son **réplicas** sin verificar. Si alguien cambia una
    vista en QA, las dos versiones se separan sin avisar. Mitigación: la
    prueba de equivalencia de §6 en cada despliegue y un comentario que
    diga de dónde sale cada expresión.
  - Intercalación: si `Tickets.Categoria`/`Tipo` no usan la intercalación
    por defecto de la base, las comparaciones `= N'Incidencia'` del `CASE`
    hoy usan la de la columna (vista base) y tienen que seguir igual. Se
    verifica en §6.1.
  - Si la base ya expande la UDF (SQL 2019+), el ahorro es menor de lo
    esperado.
- **Archivos:** `ExperienciaQueries.cs` (lectura nueva de volumen; la de
  las vistas `CAT` se queda para Admin o se migra después).

### D. Fecha de corte (429 ms)

`SELECT MAX(FechaUltimaCargaDW) FROM dbo.Tickets` sin índice obliga a
recorrer la tabla completa [H: es lo que suele pasar sin índice; el plan
lo confirmaría].

| Opción | Semántica | Comentario |
|---|---|---|
| Índice `dbo.Tickets(FechaUltimaCargaDW)` | Idéntica | `MAX` pasa a ser una búsqueda (~1 ms). **Requiere aprobación** (no se crea en esta fase) |
| Sacar el `MAX` de la misma lectura de volumen | **Distinta** si la ventana se acota: un ETL que solo actualice tickets viejos movería el máximo fuera de la ventana | No se recomienda |
| Leer `dbo.EtlLog.Fin` | **Distinta fuente** | Cambia lo que se publica: no |

Se recomienda solo el índice, cuando se aprueben índices.

---

## 5. Índices (no se crean; solo para cuando se aprueben)

| Índice | Operación que mejora | Condición |
|---|---|---|
| `dbo.Tickets(FechaRegistro) INCLUDE (Categoria, Tipo)` | Lecturas MES y SLOT de la propuesta C, con rango (B) | Solo sirve con C+B; sobre las vistas `CAT` actuales no se usaría. Hay que revisar si `vw_Tickets` pone `WHERE`/`JOIN` que lo impidan |
| `dbo.Tickets(FechaUltimaCargaDW)` | `corte` | Independiente |

---

## 6. Estrategia de equivalencia antes / después

### 6.1 Requisitos (solo lectura en QA, **con aprobación**)

1. `OBJECT_DEFINITION` de `vw_Tickets`, `vw_TicketsSlotsBase`,
   `vw_TBSlotCAT`, `vw_TicketsMesBase`, `vw_TBMesCAT` y
   `fn_NormalizaCategoria`: cierra las réplicas de §2.2.
2. `SERVERPROPERTY('ProductVersion')`, `compatibility_level` y
   `sys.sql_modules.is_inlineable` de las tres funciones.
3. `collation_name` de `Tickets.Categoria`, `Tickets.Tipo` y
   `DATABASEPROPERTYEX(DB_NAME(), 'Collation')`.
4. `SELECT Slot, COUNT_BIG(*) FROM dbo.vw_Tickets GROUP BY Slot`: cuánto
   ahorra A.
5. Plan real (*actual*) de las dos lecturas de `LeerVolumen` (texto de §2.1).
6. `sys.indexes` / `sys.index_columns` de `dbo.Tickets`.

### 6.2 Pruebas sin QA

- Extender `VolumenTiposVistasSqlLocalDbSmoke.cs` (LocalDB desechable) con
  semillas de borde, y comparar la lectura vieja contra la nueva en cada
  caso:
  - categoría con NBSP, espacios al inicio o al final, más de 500
    caracteres, NULL, vacía, variantes de mayúsculas;
  - tipos con y sin tilde, NULL y vacío;
  - fechas en días 299/300 (borde del slot 9), 0 y −1 (fecha futura), y
    `31-dic 23:59:59.997` / `01-ene 00:00`.
- Mantener `TiATiSqlLocalDbSmoke.cs`: con la misma ventana, la resta
  nunca da negativo y las llaves coinciden.

### 6.3 Prueba en QA (solo lectura, **con aprobación**)

Para cada lectura, una sola sentencia (un solo «hoy»):

```sql
-- 0 filas = equivalentes
(SELECT ... consulta vieja ...  [filtrada a Slot 0..9 si se compara A]
 EXCEPT
 SELECT ... consulta nueva ...)
UNION ALL
(SELECT ... consulta nueva ...
 EXCEPT
 SELECT ... consulta vieja ...)
```

### 6.4 Prueba en la aplicación

- Mismo `anio`, con la instrumentación encendida: comparar el payload de
  antes y el de después. Deben ser idénticos en `categorias`,
  `categorias_v2`, `vol_tipo` y `vol_mes`, y en `vol_slot` para las llaves
  0..9; la única diferencia permitida son las llaves 10+ y −1.
- Comparar los tramos `vol_slot_exec`, `vol_mes_exec` y `ti_*` en tres o
  más corridas.
- Correr la suite JS de Experiencia, `TiATiExperienciaSmoke.js`,
  `DiagnosticoTiemposSmoke.cs` y `VolumenTiposVistasSqlLocalDbSmoke.cs`.

---

## 7. Orden recomendado

| Paso | Qué | Requiere |
|---|---|---|
| 0 | Comprobación en la consola del navegador (§3.3): cuántos slots llegan | Nada |
| 1 | Diagnóstico de solo lectura en QA (§6.1) | Aprobación |
| 2 | **A** (SLOT 0–9 en volumen y en TI a TI) | Cambio de código chico; payload comparado (§6.4) |
| 3 | Medir otra vez. Si `vol_mes_exec` y la parte que quede de SLOT siguen dominando, y el plan muestra la UDF por fila: **C** (con B adentro), probada en LocalDB y con el `EXCEPT` en QA | Aprobación para la prueba en QA |
| 4 | Índices de §5 (FechaRegistro solo si C está implementada; FechaUltimaCargaDW por separado) | Aprobación de DBA |
| 5 | Alternativa de fondo: poner la expresión de `fn_NormalizaCategoria` dentro de las vistas base. Beneficia a todos los consumidores (exportar, Admin, TI a TI) sin copiar lógica en C# | Cambio de vista con aprobación, script con rollback |

---

## 8. Resumen de riesgos

| Riesgo | Propuesta | Mitigación |
|---|---|---|
| Que cambie una cifra visible | A, C | Comparar el payload (§6.4) y el `EXCEPT` en QA (§6.3) |
| Llaves de TI a TI que dejen de casar | A, C | Misma ventana y misma expresión en los dos; `TiATiExperienciaSmoke` |
| Réplicas de vistas desactualizadas | C | `OBJECT_DEFINITION` antes de implementar (§6.1) |
| Intercalación distinta | C | `COLLATE DATABASE_DEFAULT` en la llave; comprobar la de las columnas |
| Ahorro menor al esperado | A, C | Decidir el siguiente paso con los tramos medidos, no con estimaciones |

## 9. Fuera de alcance

- `experiencia_automatizados.ashx` (1 468 ms en servidor): otra consulta
  (`ExperienciaAutomatizados` / `DashboardQueries`); merece su propio
  análisis.
- Primer `renderAll` (1 664.8 ms): costo del navegador; ver la propuesta
  P7 de `DIAGNOSTICO_RENDIMIENTO.md`.
- Lecturas en paralelo y caché: excluidas por instrucción.

---

## 10. Implementación de A y validación (2026-11-30, sin commit)

### 10.1 Cambio

- `ExperienciaQueries.LeerVolumenMedido`: en la vista por slot, el SQL lleva
  `WHERE Slot >= 0 AND Slot <= @slotMax` (`SLOT_MAX = SLOTS - 1 = 9`), sobre
  la columna de agrupación de `vw_TBSlotCAT`. MES no cambia
  (`WHERE Anio = @anio`). `LeerVolumen` (Admin, `VolumenSlot0PorCategoria`)
  pasa por la misma lectura: solo usa el slot 0, así que su resultado no
  cambia.
- `ExperienciaTIaTI.ConsultaTIaTI`: por SLOT, `AND b.Slot >= 0 AND b.Slot <= @slotMax`,
  la misma ventana que el volumen. MES no cambia.
- El filtro va en el SQL; no se trae el historial para filtrarlo en C#.

### 10.2 Banco A/B en LocalDB (desechable, borrado al terminar) [C]

Las funciones y las vistas son la copia del repositorio; `vw_Tickets`
calcula `Slot` con la fórmula de QA. Compatibilidad 140, sin expansión de
UDF, como el peor caso. Datos: 400 002 tickets en 720 días (slots −2..24) y
166 521 en 0–9 (41.6 %). Bordes: NBSP, espacios, mayúsculas, más de 500
caracteres, NULL, vacía, tipos con y sin tilde, fechas futuras y sin fecha.
Código de HEAD (`antes`) contra el del árbol de trabajo (`despues`); tres
corridas calientes cada uno, y otra vez `antes` al final.

| Tramo (ms, promedio de 3) | antes | antes (2ª vez) | después | Cambio |
|---|---:|---:|---:|---:|
| `vol_slot_exec` | 1 627 | 1 563 | **718** | **−55 %** |
| `vol_slot_read` (filas) | 2.1 (1 715) | 2.2 (1 715) | 1.2 (680) | |
| `vol_mes_exec` | 734 | 690 | 689 | sin cambio |
| `ti_slot_exec` | 1 407 | 1 345 | **664** | **−52 %** |
| `ti_mes_exec` | 648 | 641 | 645 | sin cambio |

**¿Se filtra antes del trabajo caro? Sí, en LocalDB [C].** Con
`sys.dm_exec_function_stats`, `fn_NormalizaCategoria` se ejecutó 400 002
veces sin el filtro y **166 521** con él: exactamente los tickets en 0–9.
El predicado baja por debajo del `GROUP BY` y de la UDF. En QA depende del
texto real de las vistas y del plan; se confirma con `Server-Timing` (o con
el plan, §6.1).

### 10.3 Equivalencia del payload [C, en el banco]

- Todo lo que no es `categorias` / `categorias_v2` (calendario, catálogos,
  `categorias_por_folio`, efectividad...) sale **idéntico**.
- En `categorias` y `categorias_v2`, slots 0–9 y meses: **idénticos al
  sumar por categoría sin distinción de mayúsculas**, que es como agrupa SQL.
  TI a TI también es idéntico con la misma regla.
- Ninguna llave de `vol_slot` fuera de 0..9 después (antes: 6 847 en
  volumen y 2 223 en TI a TI).

Dos diferencias que **no** son de cifras, pero hay que conocer:

1. **Categorías que solo difieren en mayúsculas** (`/Red/WAN` contra
   `/red/wan`). Con `SQL_Latin1_General_CP1_CI_AS` el `GROUP BY` las junta,
   pero devuelve **una grafía cualquiera** por grupo (periodo, categoría), y
   C# las separa porque compara exacto. Cuál grafía recibe cada periodo
   depende del plan. Es un comportamiento **que ya existía**: con el mismo
   código, dos corridas dan lo mismo, pero un plan distinto (el filtro lo
   cambia) puede mover tickets de una grafía a la otra. La suma por
   categoría no cambia. Solo importa si en QA hay categorías así (ver §10.5).
2. **El universo de categorías se acota. Es un cambio visible.** Hoy, una
   categoría que tuvo tickets en **cualquier** slot del historial existe
   como fila aunque no tenga volumen en 0–9, ni en el año, ni iniciativas.
   Con A, esas filas desaparecen (en el banco: la categoría que solo tenía
   tickets de hace más de 360 días, en sus tres niveles). En el tablero:
   - **el pie de «Volumen Actual» («N categorías»)**: `aggCats()` cuenta
     todas las filas, también las de volumen 0, así que **N baja** por cada
     una de esas categorías;
   - el detalle, Con/Sin Iniciativa y el histórico no las mostraban
     (filtran por volumen o iniciativa); las cifras de volumen no cambian;
   - caso raro: en la fila C1 del detalle **con un filtro de dueños**,
     `hijosDe` deja de contar ese hijo vacío y la fila podría pasar a usar
     los dueños de la fila C1 en vez de los comunes de los hijos (los
     números no cambian).

   Hoy (30-nov) los slots 0–9 caen dentro de 2026 y MES lee 2026, así que
   las que desaparecen son categorías **sin tickets en 2026 y sin iniciativa
   vigente**. El mock original (Excel) solo traía los slots 0–9, así que
   este universo acotado es el diseño original y el de hoy es un efecto de
   que `vw_Tickets` acumule historia. Aun así, cambia una cifra visible:
   **es una decisión de negocio** (§10.6).

### 10.4 Pruebas [C]

| Prueba | Resultado |
|---|---|
| Suite JS de Experiencia (18 archivos, con `TiATiExperienciaSmoke` y `DiagnosticoExperienciaSmoke`) | Pasan; `FrescuraDatosSmoke` L3 falla igual que en HEAD |
| `DiagnosticoTiemposSmoke.cs` | TODO OK |
| `VolumenTiposExperienciaSmoke.cs` | TODO OK. **Ya fallaba desde `e201f3a`** (fase 1): T7 leía el cuerpo de `LeerVolumen` como texto y ese cuerpo pasó a `LeerVolumenMedido`. Corregido aquí, con una verificación nueva de la ventana |
| `VolumenTiposVistasSqlLocalDbSmoke.cs` (LocalDB) | TODO OK |
| `TiATiSqlLocalDbSmoke.cs` (LocalDB) | TODO OK |
| Banco A/B (§10.2–10.3) | Equivalente con las dos salvedades de §10.3 |

### 10.5 Cuánto pesa la salvedad 2 en QA (sin SQL)

Con el tablero abierto en localhost, en la consola:

```js
fetch('/handlers/experiencia.ashx').then(r => r.json()).then(d => {
  const en09 = m => Object.keys(m || {}).some(k => +k >= 0 && +k <= 9 && m[k] > 0);
  const viva = c => en09(c.vol_slot) || Object.values(c.vol_mes || {}).some(v => v > 0)
                  || (c.iniciativas || []).length > 0 || (c.ini_total || 0) > 0 || (c.ticket_reduce || 0) > 0;
  const caen = l => l.filter(c => !viva(c)).map(c => (c.nivel ? c.nivel + ' ' : '') + c.categoria);
  const dup = l => { const m = {}; l.forEach(c => { const k = (c.nivel || '') + '|' + c.categoria.toLowerCase();
                     (m[k] = m[k] || new Set()).add(c.categoria); });
                     return Object.values(m).filter(s => s.size > 1).map(s => [...s].join(' / ')); };
  console.log('categorias que desaparecerian:', caen(d.categorias).length, caen(d.categorias));
  console.log('categorias_v2 que desaparecerian:', caen(d.categorias_v2).length);
  console.log('variantes de mayusculas:', dup(d.categorias).concat(dup(d.categorias_v2)));
});
```

### 10.6 Decisión pendiente

| Opción | Ahorro esperado en QA [H] | Efecto visible |
|---|---|---|
| **A completa** (implementada ahora) | `vol_slot_exec` −2.6 s; `ti_slot_exec` −50 % si se comporta como en LocalDB | «N categorías» baja por las categorías sin actividad en el año ni iniciativa (contar con §10.5) |
| **A solo en TI a TI** (revertir la parte de volumen) | `ti_slot_exec` | Ninguno |
| A completa + conservar el universo | Se pierde casi todo el ahorro: conservar esas filas obliga a leer otra vez el historial | Ninguno |
