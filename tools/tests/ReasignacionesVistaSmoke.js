// tools/tests/ReasignacionesVistaSmoke.js - funciones puras de
// reasignaciones/reasignaciones.js (ReasignacionesDatos). NO forma parte del
// sitio. Desde la raiz: node tools\tests\ReasignacionesVistaSmoke.js
'use strict';
var fs = require('fs');
var path = require('path');
var ventana = {};
new Function('window', fs.readFileSync(path.join(__dirname, '..', '..', 'reasignaciones', 'reasignaciones.js'), 'utf8'))(ventana);
var D = ventana.ReasignacionesDatos;

var fallos = 0;
function Check(caso, esperado, obtenido) {
  var e = JSON.stringify(esperado), o = JSON.stringify(obtenido), ok = e === o;
  if (!ok) fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '  esperado=' + e + '  obtenido=' + o));
}

// 04:00 UTC del 22 sigue siendo 21 en Mexico.
Check('15 dias con el dia de Mexico', { inicio: '2026-12-07', fin: '2026-12-21' }, D.rangoRapido(15, Date.UTC(2026, 11, 22, 4)));
Check('30 dias', { inicio: '2026-11-23', fin: '2026-12-22' }, D.rangoRapido(30, Date.UTC(2026, 11, 22, 12)));
Check('rango valido', null, D.validarRango('2026-12-01', '2026-12-01'));
Check('93 dias si, 94 no', [true, false], [D.validarRango('2026-09-20', '2026-12-21') === null, D.validarRango('2026-09-19', '2026-12-21') === null]);
Check('invertido', true, /anterior/.test(D.validarRango('2026-12-02', '2026-12-01')));
Check('sin fecha', true, /Elige/.test(D.validarRango('', '2026-12-01')));
Check('consulta: listas por coma, vacios fuera', 'fecha_inicio=a&fecha_fin=b&c1=Redes%2CCorreo&lideres=Ana%20P',
  D.consulta('a', 'b', { c1: ['Redes', 'Correo'], grupos: [], lideres: ['Ana P'] }));

function kpis(k) { return D.tarjetasKpi(k).map(function (t) { return [t.titulo, t.valor, t.pie]; }); }
Check('KPI', [['Tickets reasignados', '19.40 %', '2,100 de 10,825 con historial completo'],
  ['Tickets con retorno de grupo', '309', 'regresaron a un grupo anterior'],
  ['Reasignados fuera SLA', '31.71 %', '955 de 3,012 reasignados con SLA evaluable']],
  kpis({ PorcentajeTicketsReasignados: 19.4, TicketsReasignados: 2100, ResueltosConHistorialCompleto: 10825,
    TicketsConRetornoGrupo: 309, ReasignadosEvaluablesSLA: 3012, ReasignadosFueraSLA: 955, PorcentajeReasignadosFueraSLA: 31.71 }));
Check('KPI sin tickets: guion, no 0 %', ['—', '0', '—'], kpis({ PorcentajeTicketsReasignados: null, TicketsReasignados: 0, ResueltosConHistorialCompleto: 0,
  TicketsConRetornoGrupo: 0, ReasignadosEvaluablesSLA: 0, ReasignadosFueraSLA: 0, PorcentajeReasignadosFueraSLA: null }).map(function (t) { return t[1]; }));
Check('KPI mientras carga', ['—', '—', '—'], kpis(null).map(function (t) { return t[1]; }));
Check('fecha', ['07/12/2026 15:27', '07/12/2026', '—'], ['2026-12-07T15:27:42', '2026-12-07', null].map(D.fechaHora));
Check('minutos', ['—', '0 min', '60 min', '90 min (1 h 30 min)', '1,440 min (1 d)', '2,945 min (2 d 1 h 5 min)'],
  [null, 0, 60, 90, 1440, 2945].map(D.minutos));
Check('rotulo: dos ultimos niveles', [['WiFi', 'Lento'], 'Correo', '(sin categoría)'],
  ['/Redes/WiFi/Lento', '/Correo', null].map(D.rotuloCategoria));
Check('rotulo largo recortado', 30, D.rotuloCategoria('/' + 'x'.repeat(60)).length);
Check('SLA', ['dentro', 'vencido', 'neutro', 'neutro', 'neutro'], ['Dentro SLA', 'Fuera SLA', 'No evaluable', 'Sin determinar', null].map(D.claseSla));

var filas = [
  { CodigoTicket: 'INC 1', Categoria: '/Redes', GrupoResolutor: 'Campo', LiderResolutor: 'José Núñez', CambiosGrupo: 2, FechaFirmaSolucion: '2026-12-07T10:00:00' },
  { CodigoTicket: 'INC 2', Categoria: '/Correo', GrupoResolutor: 'Mesa', LiderResolutor: null, CambiosGrupo: 0 },
  { CodigoTicket: 'INC 3', Categoria: null, GrupoResolutor: 'Mesa', LiderResolutor: null, CambiosGrupo: 1 },
];
var textos = D.indice(filas);
function cods(b, solo) { return D.filtrarTabla(filas, textos, b, solo).map(function (f) { return f.CodigoTicket.slice(4); }).join(); }
Check('tabla: todos por omision', '1,2,3', cods('', false));
Check('tabla: solo reasignados', '1,3', cods('', true));
Check('busqueda sin acentos', '1', cods('jose NUNEZ', false));
Check('busqueda por la fecha que se ve', '1', cods('07/12/2026', false));
Check('busqueda + solo reasignados', '3', cods('mesa', true));
Check('la busqueda no cruza columnas', '', cods('mesa —', false));
Check('sin buscar no hace falta el indice', 3, D.filtrarTabla(filas, null, '', false).length);
Check('trece columnas', 13, D.COLUMNAS.length);

// ---- ordenar ----
function ord(col, sentido, valores) {
  var fs = valores.map(function (v, i) { var f = { i: i }; f[col] = v; return f; });
  return D.ordenar(fs, { columna: col, sentido: sentido }).map(function (f) { return f[col]; });
}
Check('prioridad por gravedad', ['Crítica', 'Alta', 'Media', 'Baja', null], ord('Prioridad', -1, ['Baja', null, 'Crítica', 'Media', 'Alta']));
Check('texto sin acentos ni mayusculas; sin dato al final', ['Álvarez', 'bravo', 'Cruz', null], ord('LiderResolutor', 1, ['Cruz', null, 'bravo', 'Álvarez']));
Check('invertido: sin dato sigue al final', ['Cruz', 'Álvarez', null], ord('LiderResolutor', -1, [null, 'Álvarez', 'Cruz']));
Check('numeros como numeros', [10, 9, 0, null], ord('CambiosGrupo', -1, [9, null, 10, 0]));
Check('fecha', ['2026-12-01T00:00:00', '2026-12-07T10:00:00'], ord('FechaFirmaSolucion', 1, ['2026-12-07T10:00:00', '2026-12-01T00:00:00']));
Check('empates: orden de la base en los dos sentidos', ['0,1,2', '0,1,2'], [1, -1].map(function (s) {
  return D.ordenar([{ i: 0, Estado: 'x' }, { i: 1, Estado: 'X' }, { i: 2, Estado: 'x' }], { columna: 'Estado', sentido: s }).map(function (f) { return f.i; }).join(); }));
Check('sin orden: tal como llega', filas, D.ordenar(filas, null));
function ciclo(col) { var o = null; return [1, 2, 3].map(function () { o = D.siguienteOrden(o, col); return o && o.sentido; }); }
Check('clics: texto A-Z, Z-A, original; numero al reves', [[1, -1, null], [-1, 1, null]], [ciclo('Estado'), ciclo('Regresos')]);
Check('otra columna empieza de cero', { columna: 'Estado', sentido: 1 }, D.siguienteOrden({ columna: 'Regresos', sentido: 1 }, 'Estado'));

var cien = Array.from({ length: 60 }, function (_, i) { return i; });
Check('pagina 3 de 3', [51, 60, 3], (function (p) { return [p.desde, p.hasta, p.paginas]; })(D.paginar(cien, 3, 25)));
Check('pagina pasada del final se ajusta', 3, D.paginar(cien, 9, 25).pagina);
Check('sin filas', [0, 0, 1], (function (p) { return [p.desde, p.hasta, p.paginas]; })(D.paginar([], 1, 25)));

Check('resumen en singular y plural', '5 movimientos · 1 cambio de grupo · 0 regresos', D.resumenMovimientos({ TotalMovimientos: 5, CambiosGrupo: 1, Regresos: 0 }));
Check('sin resumen', 'Sin historial de movimientos cargado', D.resumenMovimientos(null));
function mov(m) { var v = D.vistaMovimiento(m); return [v.clase, v.orden, v.tipo, v.origen + ' → ' + v.destino, v.regreso]; }
Check('inicial: sin origen', ['inicial', '01', 'Asignación inicial', '— → Mesa', false], mov({ Clase: 'inicial', Orden: 1, GrupoDestino: 'Mesa', EsRegreso: false }));
Check('grupo: ruta de grupos y regreso', ['grupo', '12', 'Reasignación de grupo', 'A → B', true], mov({ Clase: 'grupo', Orden: 12, GrupoOrigen: 'A', GrupoDestino: 'B', EsRegreso: true }));
Check('tecnico: ruta de tecnicos', ['tecnico', '02', 'Reasignación de técnico', '— → Ana', false], mov({ Clase: 'tecnico', Orden: 2, GrupoOrigen: 'A', TecnicoDestino: 'Ana' }));
Check('tecnico: con su grupo; los demas no lo repiten', ['A', '', '', ''], [{ Clase: 'tecnico', GrupoOrigen: 'A' }, { Clase: 'grupo', GrupoOrigen: 'A', GrupoDestino: 'B' }]
  .reduce(function (r, m) { var v = D.vistaMovimiento(m); return r.concat(v.grupoOrigen, v.grupoDestino); }, []));
Check('tipo desconocido: tal como llega', ['otro', '100', 'Algo nuevo', 'A → B', false], mov({ Clase: 'otro', TipoCambio: 'Algo nuevo', Orden: 100, GrupoOrigen: 'A', GrupoDestino: 'B' }));
Check('detalle con NULL', true, D.vistaMovimiento({ Clase: 'grupo', Orden: 1 }).detalle.every(function (p) { return p[1] === '—'; }));

console.log(fallos ? fallos + ' FALLOS' : 'TODO OK');
process.exit(fallos ? 1 : 0);
