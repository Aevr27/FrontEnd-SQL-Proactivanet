// tools/tests/RankingPersonasHeadlessSmoke.js - "Personas con mas tickets
// resueltos" (SLA) usa el rango de fechas del tablero, en un Chrome de verdad
// (tools/tests/BancoHeadless.js; no escribe en disco).
//
// Hoy queda fijo en 2026-12-30. Los agregados del tablero salen de
// assets/js/mock-data.js (encendido solo en la copia en memoria);
// productividad.ashx lo contesta aqui un juego de tickets propio, filtrado por
// los parametros que lleva la URL con los dos extremos dentro, como el servidor.
//
//   node tools\tests\RankingPersonasHeadlessSmoke.js   # sale 0 si todo paso
//
// Sin Chrome instalado dice SKIP y sale 0. Otra ruta: CHROME=<ruta>.
'use strict';
var Banco = require('./BancoHeadless');

var fallos = 0;
function Check(caso, esperado, obtenido) {
  var e = JSON.stringify(esperado), o = JSON.stringify(obtenido);
  var ok = e === o;
  if (!ok) fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '  esperado=' + e + '  obtenido=' + o));
}
if (!Banco.CHROME) { console.log('SKIP  sin Chrome/Edge (CHROME=<ruta> para indicar otro)'); process.exit(0); }

function servidorDePrueba() {
  var Real = Date, base = new Real(2026, 11, 30, 10, 0, 0).getTime() - performance.now();
  window.Date = class extends Real {
    constructor() { if (arguments.length) super(...arguments); else super(Date.now()); }
    static now() { return base + performance.now(); }
  };
  window.MockData.MOCK_DATA = true;
  Element.prototype.scrollIntoView = function () {};

  // dia, tecnico, grupo, servicio, resueltos, ya cerrados
  var T = [
    ['2026-01-01', 'Alfa, Ana', 'G1', 'S1', 40, 30],
    ['2026-06-15', 'Beta, Beto', 'G2', 'S2', 25, 25],
    ['2026-12-23', 'Alfa, Ana', 'G1', 'S1', 3, 3],
    ['2026-12-24', 'Gama, Gil', 'G1', 'S2', 7, 7],
    ['2026-12-29', 'Beta, Beto', 'G2', 'S2', 5, 1],
    ['2026-12-30', 'Alfa, Ana', 'G1', 'S1', 2, 0]
  ];
  // Doce personas mas en marzo, para el corte a 10.
  for (var i = 1; i <= 12; i++) T.push(['2026-03-10', 'Marzo, ' + (i < 10 ? '0' : '') + i, 'G2', 'S2', i, i]);

  window.__urls = [];
  var orig = window.MockData.obtenerJSONMock;
  window.MockData.obtenerJSONMock = async function (ruta) {
    var partes = String(ruta).split('?'), base = partes[0].split('/').pop();
    var q = new URLSearchParams(partes[1] || '');
    window.__urls.push([base, q]);
    if (base === 'catalogos.ashx') {
      return Object.assign({}, await orig(ruta), { grupos: ['G1', 'G2'], tecnicos: ['Alfa, Ana', 'Beta, Beto', 'Gama, Gil'],
        servicios: [{ servicio: 'S1', nombre: 'Uno' }, { servicio: 'S2', nombre: 'Dos' }] });
    }
    if (base === 'kpis.ashx') {
      return Object.assign({}, await orig(ruta), { meta: { periodoInicio: q.get('fecha_inicio') || '2026-12-01', periodoFin: q.get('fecha_fin') || '2026-12-30' } });
    }
    if (base !== 'productividad.ashx') return orig(ruta);
    var lista = function (k, sep) { return (q.get(k) || '').split(sep).filter(Boolean); };
    var g = lista('grupos', ','), t = lista('tecnicos', '|'), s = lista('servicios', '|'), por = {};
    T.forEach(function (x) {
      if (x[0] < (q.get('fecha_inicio') || '2026-12-01') || x[0] > (q.get('fecha_fin') || '2026-12-30')) return;
      if ((g.length && g.indexOf(x[2]) < 0) || (t.length && t.indexOf(x[1]) < 0) || (s.length && s.indexOf(x[3]) < 0)) return;
      var a = por[x[1]] || (por[x[1]] = { Tecnico: x[1], Grupo: x[2], TicketsTotales: 0, TicketsResueltos: 0, TicketsCerrados: 0 });
      a.TicketsTotales += x[4]; a.TicketsResueltos += x[4]; a.TicketsCerrados += x[5];
    });
    return Object.keys(por).map(function (k) { return por[k]; });
  };
}

function sonda() {
  var R = [], errores = [];
  window.addEventListener('error', function (e) { errores.push(String(e.message)); });
  window.addEventListener('unhandledrejection', function (e) { errores.push(String(e.reason)); });
  function el(id) { return document.getElementById(id); }
  function espera(ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); }
  function filas() {
    return Array.prototype.map.call(document.querySelectorAll('#tabla-top-cerrados tbody tr'), function (tr) {
      return Array.prototype.map.call(tr.cells, function (td) { return td.textContent.trim().replace(/\s+/g, ' '); });
    });
  }
  // Los rangos distintos que pidio la ultima carga a los agregados de SLA.
  function rangos() {
    var v = {};
    window.__urls.forEach(function (u) {
      if (['kpis.ashx', 'tendencia.ashx', 'distribucion.ashx', 'productividad.ashx'].indexOf(u[0]) >= 0) {
        v[u[1].get('fecha_inicio') + '..' + u[1].get('fecha_fin')] = 1;
      }
    });
    return Object.keys(v);
  }
  async function paso(caso, accion) {
    window.__urls = [];
    accion();
    await espera(900);
    R.push([caso, {
      rangos: rangos(),
      periodo: el('cap-top-cerrados').firstElementChild.textContent,
      cap: el('cap-top-cerrados').textContent,
      personas: filas().map(function (f) { return f[1] + '=' + f[3]; }),
      filas: filas(),
      barras: document.querySelectorAll('#tabla-top-cerrados tbody .mini, #tabla-top-cerrados tbody [style*="width"]').length,
      pedidasProd: window.__urls.filter(function (u) { return u[0] === 'productividad.ashx'; }).length,
      kpis: document.querySelectorAll('#kpis .kpi').length,
      fechas: [el('f-inicio').value, el('f-fin').value]
    }]);
  }
  function fecha(id, v) { el(id).value = v; el(id).dispatchEvent(new Event('change', { bubbles: true })); }
  function elegir(id, vs) {
    Array.prototype.forEach.call(el(id).options, function (o) { o.selected = vs.indexOf(o.value) >= 0; });
    el(id).dispatchEvent(new Event('change', { bubbles: true }));
  }
  function rapido(r) { document.querySelector('#filtros-sla [data-rango="' + r + '"]').click(); }
  (async function () {
    try {
      await espera(1500);
      await paso('anio', function () { rapido('anio'); });
      await paso('7d', function () { rapido('7d'); });
      await paso('inicio', function () { fecha('f-inicio', '2026-12-23'); });
      await paso('fin', function () { fecha('f-fin', '2026-12-29'); });
      await paso('libre', function () { fecha('f-inicio', '2026-06-01'); fecha('f-fin', '2026-06-15'); });
      await paso('vacio', function () { fecha('f-inicio', '2026-02-01'); fecha('f-fin', '2026-02-02'); });
      await paso('sinFechas', function () { fecha('f-inicio', ''); fecha('f-fin', ''); });
      await paso('slot', function () { el('slot-mas').click(); });
      await paso('anio2', function () { rapido('anio'); });
      await paso('grupo', function () { elegir('f-grupos', ['G1']); });
      await paso('tecnico', function () { elegir('f-grupos', []); elegir('f-tecnicos', ['Gama, Gil']); });
      await paso('servicio', function () { elegir('f-tecnicos', []); elegir('f-servicios', ['S1']); });
      await paso('limpiar', function () { el('btn-limpiar').click(); });
    } catch (e) { errores.push('sonda: ' + e.message); }
    var pre = document.createElement('pre');
    pre.id = '__res';
    pre.textContent = JSON.stringify({ errores: errores, r: R });
    document.body.appendChild(pre);
  })();
}

var html = Banco.pagina('dashboard.html', 'dashboard.js', '<script>(' + servidorDePrueba.toString() + ')();</script>\n', sonda);
Banco.correr({ '/__banco_ranking.html': html }, ['/__banco_ranking.html#sla'], 40000).then(function (res) {
  if (!res[0]) { console.log('FAIL  Chrome no devolvio el resultado de la sonda'); process.exit(1); }
  var o = Banco.mapa(res[0]);
  Check('sin errores de JS', [], res[0].errores);
  function caso(clave, titulo, rango, periodo, personas) {
    var c = o[clave] || {};
    Check(titulo + ': ranking y tablero piden el mismo rango', [rango], c.rangos);
    Check(titulo + ': periodo escrito', periodo, c.periodo);
    if (personas) Check(titulo + ': personas', personas, c.personas);
  }
  var ANIO = '2026-01-01..2026-12-30', P_ANIO = 'Periodo: 01/01/2026 → 30/12/2026';
  var TOP = ['Alfa, Ana=45', 'Beta, Beto=30', 'Marzo, 12=12', 'Marzo, 11=11', 'Marzo, 10=10', 'Marzo, 09=9',
             'Marzo, 08=8', 'Gama, Gil=7', 'Marzo, 07=7', 'Marzo, 06=6'];
  caso('anio', 'Año', ANIO, P_ANIO);
  // Empate a 7: el orden entre los dos lo pone el servidor, no la tabla.
  Check('Año: las 10 personas', TOP.slice().sort(), o.anio.personas.slice().sort());
  Check('Año: de mas a menos resueltos', [45, 30, 12, 11, 10, 9, 8, 7, 7, 6], o.anio.filas.map(function (f) { return Number(f[3]); }));
  Check('Año: sin tecnicos, una sola peticion de productividad', 1, o.anio.pedidasProd);
  Check('Año: total y corte a 10', true, /160 tickets resueltos/.test(o.anio.cap) && /top 10 de 15 personas/.test(o.anio.cap));
  Check('Año: grupo, resueltos, ya cerrados, % ya cerrados y % del total',
    ['1', 'Alfa, Ana', 'G1', '45', '33', '73%', '28%'], o.anio.filas[0]);
  Check('Año: una barra por fila', true, o.anio.barras >= 10);
  caso('7d', '7 días (hoy incluido)', '2026-12-24..2026-12-30', 'Periodo: 24/12/2026 → 30/12/2026',
    ['Gama, Gil=7', 'Beta, Beto=5', 'Alfa, Ana=2']);
  caso('inicio', 'Fecha inicio a mano', '2026-12-23..2026-12-30', 'Periodo: 23/12/2026 → 30/12/2026',
    ['Gama, Gil=7', 'Alfa, Ana=5', 'Beta, Beto=5']);
  caso('fin', 'Fecha fin a mano (su ultimo dia cuenta)', '2026-12-23..2026-12-29', 'Periodo: 23/12/2026 → 29/12/2026',
    ['Gama, Gil=7', 'Beta, Beto=5', 'Alfa, Ana=3']);
  caso('libre', 'Rango libre', '2026-06-01..2026-06-15', 'Periodo: 01/06/2026 → 15/06/2026', ['Beta, Beto=25']);
  caso('vacio', 'Rango sin tickets', '2026-02-01..2026-02-02', 'Periodo: 01/02/2026 → 02/02/2026', []);
  caso('sinFechas', 'Fechas borradas: las que puso el servidor', 'null..null', 'Periodo: 01/12/2026 → 30/12/2026');
  caso('slot', 'SLOT 1', o.slot.fechas.join('..'),
    'Periodo: SLOT 0-1 · 61 días hasta ayer · 30/10/2026 → 29/12/2026');
  caso('grupo', 'Grupo G1', ANIO, P_ANIO, ['Alfa, Ana=45', 'Gama, Gil=7']);
  caso('tecnico', 'Tecnico elegido', ANIO, P_ANIO, o.anio2.personas);
  Check('Tecnico elegido: el ranking se pide aparte', 2, o.tecnico.pedidasProd);
  // El filtro de Servicio acota el ranking desde que existe (PR #60).
  caso('servicio', 'Servicio S1 (acota, como antes)', ANIO, P_ANIO, ['Alfa, Ana=45']);
  caso('limpiar', 'Limpiar', '2026-12-01..2026-12-30', 'Periodo: 01/12/2026 → 30/12/2026');
  Check('los KPIs del tablero se pintan en todos los pasos', [],
    Object.keys(o).filter(function (k) { return !(o[k].kpis > 0); }));

  console.log(fallos === 0 ? '\nTODO OK' : '\n' + fallos + ' FALLO(S)');
  process.exit(fallos === 0 ? 0 : 1);
});
