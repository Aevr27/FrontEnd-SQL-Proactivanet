// Prueba de lo puro de productividad/productividad.js (ProductividadVista):
// formato por unidad, marca de provisional, agrupacion sin ranking, periodo
// por omision y reglas de captura que la pantalla avisa antes de enviar.
// Correr: node tools/tests/ProductividadVistaSmoke.js
'use strict';
const path = require('path');
require(path.join(__dirname, '..', '..', 'productividad', 'productividad.js'));
const V = globalThis.ProductividadVista;

let fallos = 0, pasados = 0;
function check(caso, esperado, obtenido) {
  const ok = JSON.stringify(esperado) === JSON.stringify(obtenido);
  if (ok) pasados++; else fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '  esperado=' + JSON.stringify(esperado) + '  obtenido=' + JSON.stringify(obtenido)));
}

check('PCT llega como fraccion', '66.7 %', V.valor('PCT', 0.66666));
check('PCT entero sin decimales', '25 %', V.valor('PCT', 0.25));
check('minutos', '17.5 min', V.valor('MIN', 17.5));
check('conteo', '50', V.valor('CONTEO', 50));
check('razon', '1.67', V.valor('RAZON', 1.66666));
check('nulo', '—', V.valor('PCT', null));
check('cero no es nulo', '0 %', V.valor('PCT', 0));
check('fraccion', '2 / 3', V.fraccion(2, 3));
check('fraccion sin datos', '—', V.fraccion(null, null));

// La regla de la pantalla: solo READY + COMPLETO deja de ser provisional.
check('READY completo no es provisional', false, V.provisional('READY', 'COMPLETO'));
check('READY parcial es provisional', true, V.provisional('READY', 'PARCIAL'));
check('PARTIAL completo es provisional', true, V.provisional('PARTIAL', 'COMPLETO'));
check('NEW_CAPTURE es provisional', true, V.provisional('NEW_CAPTURE', 'COMPLETO'));
check('BLOCKED es provisional', true, V.provisional('BLOCKED', 'SIN_DATOS'));
check('textos de preparacion', ['Listo', 'Parcial', 'Captura nueva', 'Bloqueado'], ['READY', 'PARTIAL', 'NEW_CAPTURE', 'BLOCKED'].map(V.prepTexto));
check('clase segura', 'prd-prep-READY', V.clase('prd-prep-', 'READY'));
check('clase rara vacia', '', V.clase('prd-prep-', 'READY" onclick="x'));

const catalogo = [
  { Codigo: 'IM.CARGA', Area: 'IM' }, { Codigo: 'SD.SLA', Area: 'SD' }, { Codigo: 'IM.WAR_ROOM', Area: 'IM' },
];
const kpis = [
  { Kpi: 'IM.CARGA', Ambito: 'PERSONA', Nombre: 'Zeta', Clave: 'AMBAS', Valor: 99 },
  { Kpi: 'IM.CARGA', Ambito: 'PERSONA', Nombre: 'Alfa', Clave: 'AMBAS', Valor: 1 },
  { Kpi: 'IM.CARGA', Ambito: 'GLOBAL', Nombre: null, Clave: 'AMBAS', Valor: 50 },
  { Kpi: 'SD.SLA', Ambito: 'ROL', Nombre: null, Clave: 'SD', Denominador: 4, Valor: 0.9 },
  { Kpi: 'SD.SLA', Ambito: 'PERSONA', Nombre: 'Beta', Clave: 'SD', Valor: 0.5 },
];
const g = V.agrupar(kpis, catalogo);
check('areas en orden fijo y sin vacias', ['SD', 'IM'], g.map(a => a.codigo));
check('KPIs en orden del catalogo', ['IM.CARGA', 'IM.WAR_ROOM'], g[1].kpis.map(k => k.kpi.Codigo));
check('sin ranking: global y despues por nombre, no por valor', ['Global', 'Alfa', 'Zeta'], g[1].kpis[0].filas.map(V.sujeto));
check('mediana del rol con su n', 'Mediana del rol (4 personas)', V.sujeto(g[0].kpis[0].filas[0]));

check('periodo: mes anterior', { desde: '2026-11-01', hasta: '2026-11-30' }, V.periodoPorOmision('2026-12-10'));
check('periodo: enero -> diciembre', { desde: '2025-12-01', hasta: '2025-12-31' }, V.periodoPorOmision('2026-01-05'));
check('periodo: marzo -> febrero', { desde: '2028-02-01', hasta: '2028-02-29' }, V.periodoPorOmision('2028-03-01'));
check('fecha', '05/01/2026', V.fecha('2026-01-05'));
check('fecha hora sin zona', '05/01/2026 09:30', V.fechaHora('2026-01-05T09:30:00'));
check('bloques de 15', [true, true, false, false], ['09:00', '09:45', '09:10', '9:00'].map(V.enBloque));

const acts = [{ Codigo: 'COO-01', Roles: 'SD,EU,SUP,IM,PRB' }, { Codigo: 'CAL-01', Roles: 'SUP' }, { Codigo: 'INC-01', Roles: 'IM,SUP' }];
check('actividades de SD', ['COO-01'], V.actividadesDe(acts, 'SD').map(a => a.Codigo));
check('actividades de SUP', ['COO-01', 'CAL-01', 'INC-01'], V.actividadesDe(acts, 'SUP').map(a => a.Codigo));
check('sin rol de negocio no registra', [], V.actividadesDe(acts, null));
check('SU no es SUP', [], V.actividadesDe(acts, 'SU'));
check('validez', ['Anulada', 'Evidencia no encontrada', 'Sin evidencia', 'Cuenta (tardía)', 'Cuenta'],
  [{ Anulada: true }, { Evidencia: 'NO_EXISTE' }, { Evidencia: 'FALTA' }, { Evidencia: 'OK', Tardia: true }, { Evidencia: 'OK' }].map(V.validez));

console.log(fallos === 0 ? 'OK ' + pasados : fallos + ' FALLOS (' + pasados + ' PASS)');
process.exit(fallos === 0 ? 0 : 1);
