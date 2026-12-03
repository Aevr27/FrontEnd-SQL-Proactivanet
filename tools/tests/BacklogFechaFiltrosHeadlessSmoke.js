// tools/tests/BacklogFechaFiltrosHeadlessSmoke.js - en el Backlog, cambiar la
// fecha de corte o la ventana con Servicio / C1, Grupos o Lideres elegidos
// vuelve a pedir y a pintar el tablero con la fecha nueva, sin soltar los
// filtros (backlog/backlog.js, paramsFiltros / cargarTodo), en un Chrome de
// verdad (tools/tests/BancoHeadless.js; no escribe en disco).
//
// Datos: los de assets/js/mock-data.js, encendidos SOLO en la copia en memoria
// de backlog/backlog.html. El mock no tiene cortes distintos -devuelve lo mismo
// para cualquier fecha-, asi que la prueba lo envuelve: cada respuesta se
// multiplica por el dia de fecha_corte. Si una carga saliera con la fecha
// vieja, las cifras no cambiarian. Las peticiones se registran para comprobar
// que fecha_corte, dias y los filtros viajan juntos.
//
// La base no entra aqui: que los procedimientos apliquen @FechaCorte con
// @Lideres lo comprueba sql/diag/diag_backlog_fecha_filtros.sql en QA.
//
//   node tools\tests\BacklogFechaFiltrosHeadlessSmoke.js   # sale 0 si todo paso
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

var ANTES = '<script>window.MockData.MOCK_DATA = true; Element.prototype.scrollIntoView = function () {};\n' +
  '(' + function () {
    window.__rutas = [];
    var original = window.MockData.obtenerJSONMock;
    function escalar(o, f) {
      if (Array.isArray(o)) return o.map(function (x) { return escalar(x, f); });
      if (o && typeof o === 'object') { var r = {}; for (var k in o) r[k] = escalar(o[k], f); return r; }
      return typeof o === 'number' ? o * f : o;
    }
    window.MockData.obtenerJSONMock = function (ruta) {
      window.__rutas.push(ruta);
      var r = original(ruta);
      var m = /fecha_corte=\d{4}-\d{2}-(\d{2})/.exec(ruta);
      return m ? escalar(r, Number(m[1])) : r;
    };
  }.toString() + ')();</script>\n';

function sonda() {
  var R = [], errores = [];
  window.addEventListener('error', function (e) { errores.push(String(e.message)); });
  function espera(ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); }
  function kpi(rotulo) {
    var t = Array.prototype.filter.call(document.querySelectorAll('#kpis-bl .kpi'), function (x) {
      return x.querySelector('.lbl').textContent === rotulo;
    })[0];
    return t ? t.querySelector('.val').textContent : null;
  }
  // Las cifras de todas las piezas que dependen del corte: tarjetas, tendencia
  // (ultimo punto), tendencia por lider y barras por lider.
  function cifras() {
    var tend = Chart.getChart('chart-tendencia-bl');
    var tl = Chart.getChart('chart-tendencia-lider-bl');
    var bl = Chart.getChart('chart-lider-bl');
    var ultimo = function (g) { return g ? g.data.datasets.map(function (d) { return d.data[d.data.length - 1]; }).join(',') : null; };
    return ['Backlog', 'Criticos', '+30 dias', 'Reasignados', 'Reabiertos'].map(kpi)
      .concat([ultimo(tend), ultimo(tl), bl ? bl.data.datasets[0].data.join(',') : null]);
  }
  function seleccion(id) {
    return Array.prototype.filter.call(document.getElementById(id).options, function (o) { return o.selected; })
      .map(function (o) { return o.value; });
  }
  function elegir(id, n) {
    var s = document.getElementById(id);
    for (var i = 0; i < n && i < s.options.length; i++) s.options[i].selected = true;
    s.dispatchEvent(new Event('change', { bubbles: true }));
  }
  function poner(id, v) { var c = document.getElementById(id); c.value = v; c.dispatchEvent(new Event('change', { bubbles: true })); }
  function ultima(prefijo) {
    var r = window.__rutas.filter(function (x) { return x.indexOf(prefijo) === 0; });
    return new URLSearchParams(r[r.length - 1].split('?')[1] || '');
  }
  // Lo que viajo en la ultima carga: fecha y filtros de resumen e historico.
  function viaje() {
    var res = ultima('backlog_resumen'), his = ultima('backlog_historico'), ant = ultima('backlog_antiguos');
    return [res.get('fecha_corte'), his.get('fecha_corte'), ant.get('fecha_corte'), his.get('dias'),
            res.get('lideres'), res.get('grupos'), res.get('c1'), his.get('lideres')];
  }
  var paso = 0;
  async function cambio(fn) { var antes = window.__rutas.length; fn(); await espera(700); paso++; return window.__rutas.length > antes; }
  function anota(caso, pidio, previas) {
    var c = cifras();
    R.push([caso, { pidio: pidio, viaje: viaje(), cambio: previas ? JSON.stringify(c) !== JSON.stringify(previas) : null,
                    lideres: seleccion('f-lideres-bl'), grupos: seleccion('f-grupos-bl'), c1: seleccion('f-c1-bl') }]);
    return c;
  }
  (async function () {
    try {
      await espera(900);
      var corte = document.getElementById('f-corte-bl');
      var A = corte.min, B = corte.max;
      // Un corte intermedio para cambiar la fecha varias veces seguidas.
      var M = new Date(B + 'T00:00:00'); M.setDate(M.getDate() - 10);
      M = M.toISOString().slice(0, 10);
      R.push(['fechas', [A, M, B, corte.value === B]]);
      var sinFiltro = cifras();
      var c, p;

      p = await cambio(function () { poner('f-corte-bl', A); }); c = anota('F0', p, sinFiltro);
      var sinFiltroA = c;
      p = await cambio(function () { elegir('f-lideres-bl', 1); }); c = anota('F1a', p, c);
      p = await cambio(function () { poner('f-corte-bl', B); }); c = anota('F1b', p, c);
      p = await cambio(function () { elegir('f-lideres-bl', 3); }); c = anota('F2a', p, c);
      p = await cambio(function () { poner('f-corte-bl', A); }); c = anota('F2b', p, c);
      // Solo grupo y solo servicio.
      p = await cambio(function () { document.getElementById('btn-limpiar-bl').click(); }); c = anota('L1', p, c);
      R.push(['L1-restaura', JSON.stringify(c) === JSON.stringify(sinFiltroA)]);
      p = await cambio(function () { elegir('f-grupos-bl', 1); }); c = anota('F3a', p, c);
      p = await cambio(function () { poner('f-corte-bl', B); }); c = anota('F3b', p, c);
      p = await cambio(function () { document.getElementById('btn-limpiar-bl').click(); }); c = anota('L2', p, c);
      p = await cambio(function () { elegir('f-c1-bl', 1); }); c = anota('F4a', p, c);
      p = await cambio(function () { poner('f-corte-bl', A); }); c = anota('F4b', p, c);
      // Los tres juntos y la fecha varias veces seguidas.
      p = await cambio(function () { elegir('f-lideres-bl', 2); elegir('f-grupos-bl', 2); }); c = anota('F5a', p, c);
      p = await cambio(function () { poner('f-corte-bl', B); }); c = anota('F5b', p, c);
      p = await cambio(function () { poner('f-corte-bl', M); }); c = anota('F7a', p, c);
      p = await cambio(function () { poner('f-corte-bl', A); }); c = anota('F7b', p, c);
      // Ventana de tendencia con lider elegido: se vuelve a pedir el historico
      // con los dias nuevos y la misma fecha y filtros.
      p = await cambio(function () { poner('f-dias-bl', '90'); }); c = anota('F6', p, null);
      // Limpiar: vuelve a lo de sin filtros en el corte elegido.
      p = await cambio(function () { document.getElementById('btn-limpiar-bl').click(); }); c = anota('L3', p, null);
      R.push(['L3-restaura', JSON.stringify(c) === JSON.stringify(sinFiltroA)]);
    } catch (e) { errores.push('sonda: ' + e.message); }
    var pre = document.createElement('pre');
    pre.id = '__res';
    pre.textContent = JSON.stringify({ errores: errores, r: R });
    document.body.appendChild(pre);
  })();
}

var BANCO = Banco.pagina('backlog/backlog.html', 'backlog.js', ANTES, sonda);
Banco.correr({ '/backlog/__banco.html': BANCO }, ['/backlog/__banco.html'], 40000).then(function (res) {
  if (!res[0]) { console.log('FAIL  Chrome no devolvio el resultado de la sonda'); process.exit(1); }
  Check('S0 sin errores de JS en la pagina', [], res[0].errores);
  var o = Banco.mapa(res[0]);
  var f = o.fechas || [];
  var A = f[0], M = f[1], B = f[2];
  Check('S1 abre en el ultimo corte', true, f[3]);
  var L1 = 'Lider Norte', L3 = 'Lider Norte,Lider Centro,Lider Sur', L2 = 'Lider Norte,Lider Centro';
  // [fecha resumen, fecha historico, fecha antiguos, dias, lideres, grupos, c1, lideres del historico]
  // cambia = false solo donde el mock no puede mover las cifras.
  function caso(id, texto, viaje, lideres, grupos, c1, cambia) {
    var x = o[id] || {};
    Check(id + ' ' + texto, [true, viaje, cambia !== false, lideres, grupos, c1],
      [x.pidio, x.viaje, x.cambio, (x.lideres || []).join(','), (x.grupos || []).join(','), (x.c1 || []).join(',')]);
  }
  caso('F0', 'sin filtros, corte viejo: cifras nuevas', [A, A, A, '30', null, null, null, null], '', '', '');
  caso('F1a', 'un lider: pide con la fecha vigente', [A, A, A, '30', L1, null, null, L1], L1, '', '');
  caso('F1b', 'un lider, cambio de fecha: recalcula y conserva el lider', [B, B, B, '30', L1, null, null, L1], L1, '', '');
  caso('F2a', 'varios lideres', [B, B, B, '30', L3, null, null, L3], L3, '', '');
  caso('F2b', 'varios lideres, cambio de fecha', [A, A, A, '30', L3, null, null, L3], L3, '', '');
  caso('L1', 'Limpiar conserva la fecha y quita filtros', [A, A, A, '30', null, null, null, null], '', '', '');
  Check('L1 Limpiar vuelve a las cifras sin filtros del corte', true, o['L1-restaura']);
  caso('F3a', 'un grupo', [A, A, A, '30', null, 'Aplicaciones', null, null], '', 'Aplicaciones', '');
  caso('F3b', 'un grupo, cambio de fecha', [B, B, B, '30', null, 'Aplicaciones', null, null], '', 'Aplicaciones', '');
  // El mock no tiene C1 por fila y no filtra por servicio: aqui solo cuenta
  // que el servicio viaje; F4b comprueba que la fecha si mueve las cifras.
  caso('F4a', 'un servicio', [B, B, B, '30', null, null, 'Aplicaciones', null], '', '', 'Aplicaciones', false);
  caso('F4b', 'un servicio, cambio de fecha', [A, A, A, '30', null, null, 'Aplicaciones', null], '', '', 'Aplicaciones');
  var G2 = 'Aplicaciones,Infraestructura';
  caso('F5a', 'servicio + grupos + lideres', [A, A, A, '30', L2, G2, 'Aplicaciones', L2], L2, G2, 'Aplicaciones');
  caso('F5b', 'combinados, cambio de fecha', [B, B, B, '30', L2, G2, 'Aplicaciones', L2], L2, G2, 'Aplicaciones');
  caso('F7a', 'combinados, segundo cambio de fecha seguido', [M, M, M, '30', L2, G2, 'Aplicaciones', L2], L2, G2, 'Aplicaciones');
  caso('F7b', 'combinados, tercer cambio de fecha seguido', [A, A, A, '30', L2, G2, 'Aplicaciones', L2], L2, G2, 'Aplicaciones');
  var x6 = o.F6 || {};
  Check('F6 ventana de 90 dias con lideres: historico con dias=90, misma fecha y filtros',
    [true, [A, A, A, '90', L2, G2, 'Aplicaciones', L2], L2], [x6.pidio, x6.viaje, (x6.lideres || []).join(',')]);
  var x3 = o.L3 || {};
  Check('L3 Limpiar tras todo: sin filtros, fecha conservada, 30 dias',
    [true, [A, A, A, '30', null, null, null, null], true], [x3.pidio, x3.viaje, o['L3-restaura']]);
  console.log(fallos ? '\n' + fallos + ' FALLO(S)' : '\nTODO OK');
  process.exit(fallos ? 1 : 0);
});
