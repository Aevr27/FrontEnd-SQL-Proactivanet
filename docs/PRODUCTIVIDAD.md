# Productividad — decisiones vigentes y despliegue

Módulo de KPIs de productividad (Service Desk N1, End User N1.5, Supervisores,
Incident managers, Problem management). Base: `sql/67_productividad.sql`
(esquema `prod`, padrón, captura, configuración) y `sql/68_productividad_kpis.sql`
(vistas de fuente y cálculo). Referencia del análisis: artefacto
"Productivity KPIs — Phase 0 technical assessment" (secciones A–J).

## Estado

- Probado solo en LocalDB: `tools/tests/ProductividadSqlLocalDbSmoke.cs` (144 casos),
  `ProductividadVistaSmoke.js`, `ProductividadHeadlessSmoke.js`.
- **No aplicado en QA.** Aplicar 67 y 68 requiere aprobación explícita
  (guardia `aprobar_migracion`). Cada una tiene su rollback.
- Las ocho verificaciones de QA de la sección C siguen pendientes: son de solo
  lectura y requieren autorización aparte.

## Encender

1. Aplicar sql/67 y sql/68 (con aprobación).
2. Dar el rol ADMIN del módulo PRODUCTIVIDAD (adm.UsuarioModuloRol) o usar un ADM global.
3. `ProductividadHabilitado=true` en Web.config. Sin eso, todas las rutas responden 404.

## Reglas que no cambian

- 10 minutos por ticket por omisión (`prod.EstandarMinutos`), con estándares por
  categoría con vigencia. Nunca se multiplica por los pesos 1/2/4.
- Sin estándar de post-llamada: `LLAM.POST.MIN` vacío = 0 minutos y la pantalla lo avisa.
- No se usa `usp_Dash_KpisMulti`. SLA y reabiertos siguen la regla de la pestaña SLA.
- Abandono = colgó tras esperar más de 60 s / llamadas (la pestaña SLA incluye
  los cuelgues rápidos; aquí no).
- Las actividades del agente se muestran aparte y no suman a la utilización
  (**pendiente de confirmar con la dirección**).
- Preparación (READY/PARTIAL/NEW_CAPTURE/BLOCKED, `prod.CatKpi`) y calidad del
  periodo (COMPLETO/PARCIAL/SIN_DATOS) son marcas distintas; solo READY+COMPLETO
  se muestra sin "Provisional". No hay ranking de IM.
- No se duplica data fuente: las vistas `prod.vw_Fuente_*` aíslan el origen
  (punto de cambio para una futura migración a GLPI).

## Decisiones H con su respaldo (todas requieren confirmación de la dirección)

| | Respaldo implementado | Dónde se cambia |
|---|---|---|
| H1 padrón | Lo mantiene el ADMIN del módulo; la base lo exige con @Actor | rol ADMIN |
| H2 fuentes de incidentes | Excel (crit) y sitio (inc) con Fuente + id original; filtro CRIT/INC/AMBAS; sin fuente canónica ni fecha de corte | parámetro de consulta |
| H3 escalaciones a tiempo | BLOCKED: no hay plazo definido | `CatActividad.PlazoMinutos` |
| H4 disponibilidad | Turno capturado; si falta, jornada activa marcada PARCIAL | `DISP.RESPALDO.*` |
| H5 calificación 60/40 | BLOCKED: no se calcula | `SUP.PESO.*` |
| H6 actividades tardías / auditoría | Tardías cuentan marcadas; la auditoría no descuenta | `ACT.TARDIA.CUENTA`, `ACT.AUDITORIA.APLICA` |
| H7 visibilidad más amplia | Solo los roles del módulo: la persona, su supervisor (en las fechas del equipo) y ADMIN; GERENCIA existe y ve todo sin comentarios, pero no se asigna a nadie | asignación del rol GERENCIA |
| H8 objetivos IM | Propuesta (S1 1 h / S2 4 h; WR 15/30 min) sin validar | `IM.OBJ.*`, `IM.WR.*` |
| H9 hijos ligados | BLOCKED: falta la regla del script 101 (dependencia de validación, no se inventa) | — |
| H10 causa en registro IM | Se mide con inicio, fin, tienda y ticket padre | `IM.REGISTRO.CAUSA` |

Los scripts 101/102 faltantes son dependencias de validación: mientras no existan,
lo que dependa de ellos queda BLOCKED o PARTIAL.

Las horas del Excel de IM no traen fecha: un cruce de medianoche se asume y se
marca (`CruceMedianoche`); esos tiempos no son confiables.
