// Prueba de lo puro de incidentes/incidentes.js (IncidentesVista): fechas en
// hora de Mexico sin importar la zona de esta maquina, consulta de filtros,
// clases de severidad y aviso critico. Correr: node tools/tests/IncidentesVistaSmoke.js
'use strict';
const path = require('path');
require(path.join(__dirname, '..', '..', 'incidentes', 'incidentes.js'));
const V = globalThis.IncidentesVista;

let fallos = 0, pasados = 0;
function check(caso, esperado, obtenido) {
  const ok = JSON.stringify(esperado) === JSON.stringify(obtenido);
  if (ok) pasados++; else fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '  esperado=' + JSON.stringify(esperado) + '  obtenido=' + JSON.stringify(obtenido)));
}

check('fecha UTC -> Mexico (cruza dia)', '31/12/2025 20:30', V.fechaHora('2026-01-01T02:30:00Z'));
check('fecha sin Z no se adivina', '—', V.fechaHora('2026-01-01T02:30:00'));
check('fecha nula', '—', V.fechaHora(null));
check('fecha basura', '—', V.fechaHora('ayerZ'));
check('consulta vacia', '', V.consulta({ severidades: [], estados: [], categorias: [], desde: '', hasta: '' }));
check('consulta completa y codificada', 'severidad=SEV1%2CSEV2&estado=EN_ATENCION&categoria=BASE_DATOS&desde=2026-01-01&hasta=2026-01-31',
  V.consulta({ severidades: ['SEV1', 'SEV2'], estados: ['EN_ATENCION'], categorias: ['BASE_DATOS'], desde: '2026-01-01', hasta: '2026-01-31' }));
check('clase SEV1', 'inc-sev inc-sev-1', V.claseSeveridad('SEV1'));
check('clase rara sin nivel', 'inc-sev', V.claseSeveridad('SEV1" onmouseover="x'));
check('estado activo', [true, true, true, false, false, false], ['ABIERTO', 'EN_ATENCION', 'MITIGADO', 'RESUELTO', 'CERRADO', 'CANCELADO'].map(V.activo));
check('estado texto', 'En atención', V.estadoTexto('EN_ATENCION'));
check('entero', ['3', '—', '—', '0'], [V.entero(3), V.entero(null), V.entero('x'), V.entero(0)]);
check('sin criticos no hay aviso', null, V.textoCriticos(0));
check('aviso singular', 'Hay 1 incidente crítico (SEV1) activo.', V.textoCriticos(1));
check('aviso plural', 'Hay 4 incidentes críticos (SEV1) activos.', V.textoCriticos(4));

// Token: los bits de version (4) y variante (10xx) los pone la funcion, sea
// cual sea el azar; sin ellos SQL Server lo acepta igual, pero ya no es un v4.
check('uuid ceros -> v4 valido', '00000000-0000-4000-8000-000000000000', V.uuidDesdeBytes(new Uint8Array(16)));
check('uuid unos -> v4 valido', 'ffffffff-ffff-4fff-bfff-ffffffffffff', V.uuidDesdeBytes(new Uint8Array(16).fill(255)));
const entrada = new Uint8Array(16);
V.uuidDesdeBytes(entrada);
check('uuid no altera los bytes de entrada', 0, entrada[6]);

check('afectados sin filas', '', V.afectadosJson([]));
check('afectados solo fila vacia', '', V.afectadosJson([{ tipo: 'TIENDA', clave: ' ', descripcion: '' }]));
check('afectados recorta y clave vacia = null', '[{"tipo":"CEDIS","clave":null,"descripcion":"CEDIS Monterrey"}]',
  V.afectadosJson([{ tipo: 'CEDIS', clave: '', descripcion: '  CEDIS Monterrey ' }]));
check('afectados con clave y sin descripcion se manda (lo rechaza el servidor)', '[{"tipo":"TIENDA","clave":"0123","descripcion":""}]',
  V.afectadosJson([{ tipo: 'TIENDA', clave: '0123', descripcion: '' }]));

check('ahora Mexico (cruza dia hacia atras)', '2025-12-31T20:30', V.ahoraMexicoLocal(Date.parse('2026-01-01T02:30:45Z')));

console.log(fallos === 0 ? 'OK ' + pasados : fallos + ' FALLOS');
process.exit(fallos === 0 ? 0 : 1);
