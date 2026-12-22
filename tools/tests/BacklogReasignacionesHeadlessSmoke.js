// tools/tests/BacklogReasignacionesHeadlessSmoke.js - pestaña "Reasignaciones"
// del Backlog y sus dos KPI, en un Chrome de verdad (BancoHeadless.js).
//
// El tablero usa assets/js/mock-data.js SOLO en la copia en memoria; la
// respuesta de backlog_reasignaciones.ashx la pone esta prueba, con demora y
// con fallo a voluntad.
//
//   node tools\tests\BacklogReasignacionesHeadlessSmoke.js   # sale 0 si todo paso
//
// Sin Chrome instalado dice SKIP y sale 0. Otra ruta: CHROME=<ruta>.
'use strict';
var Banco = require('./BancoHeadless');

var fallos = 0;
function Check(caso, esperado, obtenido) {
  var e = JSON.stringify(esperado), o = JSON.stringify(obtenido);
  if (e !== o) fallos++;
  console.log((e === o ? 'PASS  ' : 'FAIL  ') + caso + (e === o ? '' : '  esperado=' + e + '  obtenido=' + o));
}
if (!Banco.CHROME) { console.log('SKIP  sin Chrome/Edge (CHROME=<ruta> para indicar otro)'); process.exit(0); }

var ANTES = '<script>window.MockData.MOCK_DATA = true;\n(' + function () {
  window.__rutas = []; window.__falla = false;
  var original = window.MockData.obtenerJSONMock;
  var P = ['Baja', 'Crítica', 'Alta', 'Media'], L = ['Lider Norte', 'Lider Centro'];
  var tickets = [];
  for (var i = 0; i < 60; i++) tickets.push({ CodigoTicket: 'INC ' + (100 + i), IdProactivanet: i ? null : 'guid', Prioridad: P[i % 4],
    EstadoSLA: ['Fuera SLA', 'Dentro SLA(Subestado)', 'Tramite de compra'][i % 3], GrupoActual: i === 1 ? '<b>x</b>' : 'Grupo ' + i % 2,
    Lider: L[i % 2], DiasBacklog: i, CambiosGrupo: 60 - i, Regresos: i < 10 ? 1 : 0 });
  window.MockData.obtenerJSONMock = function (ruta) {
    if (ruta.indexOf('backlog_reasignaciones') !== 0) return original(ruta);
    window.__rutas.push(ruta);
    return new Promise(function (ok, mal) {
      setTimeout(function () {
        if (window.__falla) mal(new Error('fallo <i>de prueba</i>'));
        else ok({ kpi: { AbiertosMultiplesCambios: 60, AbiertosConPingPong: 10 }, tickets: tickets, avisos: [] });
      }, 500);
    });
  };
}.toString() + ')();</script>\n';

function sonda() {
  var R = [], errores = [];
  window.addEventListener('error', function (e) { errores.push(String(e.message)); });
  window.addEventListener('unhandledrejection', function (e) { errores.push(String(e.reason)); });
  function espera(ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); }
  function $(s) { return document.querySelector(s); }
  function kpi(r) {
    var t = Array.prototype.filter.call(document.querySelectorAll('#kpis-bl .kpi'), function (x) { return x.querySelector('.lbl').textContent === r; })[0];
    return t ? t.querySelector('.val').textContent : null;
  }
  function kpis() { return [kpi('Abiertos múltiples cambios'), kpi('Tickets con retorno de grupo')]; }
  var T = '#tabla-reasignaciones-bl';
  function filas() { return Array.prototype.map.call(document.querySelectorAll(T + ' tbody tr'), function (tr) { return tr.cells[0].textContent; }); }
  function resumen() { var f = filas(); return [f.length, f[0], f[f.length - 1]]; }
  function clic(s) { $(s).click(); }
  function anota(c, v) { R.push([c, v]); }
  (async function () {
    try {
      for (var i = 0; i < 100 && !kpi('Backlog'); i++) await espera(20);
      anota('carga', [kpis(), kpi('Backlog') !== null, $(T).textContent]);
      await espera(900);
      anota('kpis', kpis());
      clic('[data-panel="p-reasignaciones-bl"]');
      anota('pestana', [$('#p-reasignaciones-bl').classList.contains('active'), $('[data-panel="p-reasignaciones-bl"]').textContent]);
      anota('encabezados', Array.prototype.map.call(document.querySelectorAll(T + ' th button'), function (b) { return b.firstChild.textContent; }));
      anota('p1', resumen());
      anota('enlace', [document.querySelectorAll(T + ' a').length, $(T + ' tbody tr:nth-child(2) td:nth-child(4)').textContent]);
      anota('pill', Array.prototype.map.call(document.querySelectorAll(T + ' .pill'), function (p) { return p.className; }).slice(0, 3));
      clic(T + ' [data-paso="1"]'); clic(T + ' [data-paso="1"]');
      anota('p3', [resumen(), $(T + ' [data-paso="1"]').disabled]);
      clic(T + ' [data-campo="DiasBacklog"]');
      anota('orden1', [resumen(), $(T + ' [data-campo="DiasBacklog"]').parentElement.getAttribute('aria-sort'), document.activeElement.dataset.campo]);
      clic(T + ' [data-campo="DiasBacklog"]'); anota('orden2', resumen());
      clic(T + ' [data-campo="DiasBacklog"]'); anota('orden3', resumen());
      clic(T + ' [data-campo="Prioridad"]');
      anota('gravedad', $(T + ' tbody tr td:nth-child(2)').textContent);
      clic(T + ' [data-campo="Prioridad"]'); clic(T + ' [data-campo="Prioridad"]');
      clic('#kpis-bl [data-indicador="criticos"]');
      anota('criticos', [filas().length, kpis()]);
      clic('#kpis-bl [data-indicador="criticos"]');
      // Clic en la barra de un lider: KPI y tabla se recortan.
      var g = Chart.getChart('chart-lider-bl');
      g.getElementsAtEventForMode = function () { return [{ index: g.data.labels.indexOf('Lider Norte') }]; };
      g.options.onClick({}, [], g);
      anota('lider', [kpis(), $('#cap-reasignaciones-bl').textContent.split(' ')[0]]);

      var s = $('#f-lideres-bl'); s.options[0].selected = true; s.options[1].selected = true;
      s.dispatchEvent(new Event('change', { bubbles: true })); await espera(1500);
      var q = new URLSearchParams(window.__rutas[window.__rutas.length - 1].split('?')[1]);
      anota('filtros', [q.get('lideres'), q.get('fecha_corte')]);

      var corte = $('#f-corte-bl'), n = window.__rutas.length;
      corte.value = corte.min; corte.dispatchEvent(new Event('change', { bubbles: true })); await espera(1500);
      anota('corte viejo', [kpis(), window.__rutas.length === n, /fecha de corte más reciente/.test($(T).textContent)]);
      window.__falla = true;
      corte.value = corte.max; corte.dispatchEvent(new Event('change', { bubbles: true })); await espera(1500);
      anota('fallo', [kpis(), kpi('Backlog') !== null, $(T).textContent, document.querySelectorAll('.velo-bl').length]);
    } catch (e) { errores.push('sonda: ' + e.message); }
    var pre = document.createElement('pre');
    pre.id = '__res';
    pre.textContent = JSON.stringify({ errores: errores, r: R });
    document.body.appendChild(pre);
  })();
}

var BANCO = Banco.pagina('backlog/backlog.html', 'backlog.js', ANTES, sonda);
Banco.correr({ '/backlog/__banco.html': BANCO }, ['/backlog/__banco.html'], 20000).then(function (res) {
  if (!res[0]) { console.log('FAIL  Chrome no devolvio el resultado de la sonda'); process.exit(1); }
  var o = Banco.mapa(res[0]);
  Check('sin errores de JS', [], res[0].errores);
  Check('su demora no retiene el tablero', [['…', '…'], true, 'Cargando reasignaciones…'], o.carga);
  Check('KPI del handler', ['60', '10'], o.kpis);
  Check('pestaña', [true, 'Reasignaciones'], o.pestana);
  Check('siete columnas', ['Ticket', 'Prioridad', 'SLA', 'Grupo actual', 'Días en backlog', 'Reasignaciones', 'Retornos'], o.encabezados);
  Check('pagina 1 en el orden del procedimiento', [25, 'INC 100', 'INC 124'], o.p1);
  Check('enlace solo con GUID; texto escapado', [1, '<b>x</b>'], o.enlace);
  Check('SLA: fuera, dentro por subestado, tramite', ['pill vencido', 'pill dentro', 'pill neutro'], o.pill);
  Check('ultima pagina', [[10, 'INC 150', 'INC 159'], true], o.p3);
  Check('ordena todas las filas, no la pagina; conserva el foco', [[25, 'INC 159', 'INC 135'], 'descending', 'DiasBacklog'], o.orden1);
  Check('segundo clic invierte', [25, 'INC 100', 'INC 124'], o.orden2);
  Check('tercer clic: orden del procedimiento', [25, 'INC 100', 'INC 124'], o.orden3);
  Check('prioridad por gravedad', 'Crítica', o.gravedad);
  Check('Criticos recorta la tabla (con o sin acento) y no los KPI', [15, ['60', '10']], o.criticos);
  Check('clic en un lider recorta KPI y tabla', [['30', '5'], '30'], o.lider);
  Check('viajan varios lideres; la fecha no', ['Lider Norte,Lider Centro', null], o.filtros);
  Check('corte anterior: sin cifra, sin peticion y lo explica', [['—', '—'], true, true], o['corte viejo']);
  Check('si falla, el resto del tablero sigue', [['n/d', 'n/d'], true, 'No se pudieron leer las reasignaciones: fallo <i>de prueba</i>', 0], o.fallo);
  console.log(fallos ? '\n' + fallos + ' FALLO(S)' : '\nTODO OK');
  process.exit(fallos ? 1 : 0);
});
