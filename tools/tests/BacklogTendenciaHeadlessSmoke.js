// tools/tests/BacklogTendenciaHeadlessSmoke.js - tendencias del Backlog por
// ventana, agrupacion y lideres, y el velo de carga / error del tablero
// (backlog/backlog.js: serieTotalVisible, velo, cargarTodo), en un Chrome de
// verdad (tools/tests/BancoHeadless.js; no escribe en disco).
//
// El mock de assets/js/mock-data.js no respeta la ventana ni la agrupacion,
// asi que aqui backlog_historico.ashx se reemplaza por uno con el mismo
// contrato que el real: ventana [corte - (dias-1), corte], porLider diario y
// filtrado por lideres con porLiderCompleto, y el total diario solo como
// respaldo. Ademas puede tardar o fallar a pedido, para ver el velo.
//
// Comprueba:
//   A) 3 x 3 x 3: sin lider / un lider / dos lideres x 30 / 90 / 365 dias x
//      Dia / Semana / Mes: lo pedido, las fechas de "Tendencia del backlog"
//      y sus cifras -por Semana y Mes, el ULTIMO corte de cada periodo, no la
//      suma que devuelve el SP-, "Tendencia por lider" siempre diaria, y
//      que cambiar Dia / Semana / Mes redibuja sin pedir nada;
//   B) durante una carga por cambio de filtro: velo "cargando" sobre graficas,
//      KPIs y tablas, y el puntero en progress; al terminar no queda nada;
//   C) si falla: velo de error opaco con la causa, en todas las zonas, y la
//      pastilla de la cabecera en error; la siguiente carga buena lo quita y
//      pinta lo nuevo;
//   D) un fallo de una carga ya superada por otra no pinta error;
//   E) si el handler avisa que la serie por lider llego al tope, se agrupa el
//      total diario de respaldo.
//
//   node tools\tests\BacklogTendenciaHeadlessSmoke.js   # sale 0 si todo paso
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

var LIDERES = ['Lider Norte', 'Lider Centro', 'Lider Sur', 'Lider Occidente', 'Lider Corporativo'];

// Servidor de historico de prueba: se usa en la pagina (inyectado) y aqui,
// para calcular lo esperado con la MISMA cuenta.
function historicoFalso(fin, dias, gran, elegidos, todos) {
  function iso(d) { return d.toISOString().slice(0, 10); }
  var lideres = elegidos.length ? elegidos : todos;
  var f = new Date(fin + 'T00:00:00Z'), filas = [], diarios = [];
  for (var i = dias - 1; i >= 0; i--) {
    var d = new Date(f.getTime() - i * 86400000), suma = 0;
    lideres.forEach(function (l) {
      var t = 10 * (todos.indexOf(l) + 1) + d.getUTCDate();
      suma += t;
      filas.push({ FechaCorte: iso(d) + 'T00:00:00', Lider: l, Tickets: t });
    });
    diarios.push({ d: d, v: suma });
  }
  function clave(d) {
    if (gran === 'Mes') return iso(d).slice(0, 8) + '01';
    if (gran === 'Semana') return iso(new Date(d.getTime() - ((d.getUTCDay() + 6) % 7) * 86400000));
    return iso(d);
  }
  // Como el SP real: por Semana / Mes SUMA los cortes del periodo. cierre =
  // lo que el tablero debe mostrar (el ultimo corte de cada periodo).
  var m = {}, cierre = {};
  diarios.forEach(function (x) { var k = clave(x.d); m[k] = (m[k] || 0) + x.v; cierre[k] = x.v; });
  var total = Object.keys(m).sort().map(function (k) { return { Periodo: k + 'T00:00:00', TicketsBacklog: m[k] }; });
  var cierres = Object.keys(cierre).sort().map(function (k) { return { Periodo: k, TicketsBacklog: cierre[k] }; });
  return { total: total, porLider: filas, cierres: cierres };
}

var ANTES = '<script>window.MockData.MOCK_DATA = true; Element.prototype.scrollIntoView = function () {};\n' +
  'window.__historicoFalso = ' + historicoFalso.toString() + ';\n' +
  'window.__LIDERES = ' + JSON.stringify(LIDERES) + ';\n' +
  '(' + function () {
    window.__rutas = [];
    window.__pendientes = 0;
    window.__retraso = 0;          // ms que tarda backlog_historico
    window.__fallaHist = false;    // falla backlog_historico
    window.__fallaUna = false;     // falla SOLO la proxima peticion de historico
    window.__capado = false;       // el SP llego al tope de lideres
    var original = window.MockData.obtenerJSONMock;
    window.MockData.obtenerJSONMock = function (ruta) {
      window.__rutas.push(ruta);
      if (ruta.indexOf('backlog_historico') !== 0) return original(ruta);
      var p = new URLSearchParams(ruta.split('?')[1]);
      var falla = window.__fallaHist || window.__fallaUna;
      window.__fallaUna = false;
      var retraso = window.__retraso;
      window.__pendientes++;
      return new Promise(function (ok, mal) {
        setTimeout(function () {
          window.__pendientes--;
          if (falla) return mal(new Error('backlog_historico.ashx -> HTTP 500. La tendencia tardo mas de 90 s y se cancelo'));
          var lideres = p.get('lideres') ? p.get('lideres').split(',') : [];
          var h = window.__historicoFalso(p.get('fecha_corte'), Number(p.get('dias')), p.get('granularidad') || 'Dia', lideres, window.__LIDERES);
          // Como backlog_historico.ashx: serie por lider completa y sin total,
          // o -si el SP llego al tope de lideres- el total DIARIO de respaldo.
          ok(window.__capado
            ? { porLider: h.porLider.slice(0, 1), porLiderCompleto: false, total: h.total }
            : { porLider: h.porLider, porLiderCompleto: true, total: [] });
        }, retraso);
      });
    };
  }.toString() + ')();</script>\n';

function sonda() {
  var R = {}, errores = [];
  window.addEventListener('error', function (e) { errores.push(String(e.message)); });
  function espera(ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); }
  async function termina() {
    await espera(320);
    for (var i = 0; i < 400 && window.__pendientes > 0; i++) await espera(25);
    await espera(60);
  }
  function poner(id, valores) {
    var s = document.getElementById(id);
    Array.prototype.forEach.call(s.options, function (o) { o.selected = valores.indexOf(o.value) >= 0; });
    s.dispatchEvent(new Event('change', { bubbles: true }));
  }
  function grafica(id) {
    var g = Chart.getChart(id);
    if (!g) return null;
    return { labels: g.data.labels.slice(), datos: g.data.datasets[0].data.slice(), series: g.data.datasets.length };
  }
  function nHist() { return window.__rutas.filter(function (x) { return x.indexOf('backlog_historico') === 0; }).length; }
  function hist() { var r = window.__rutas.filter(function (x) { return x.indexOf('backlog_historico') === 0; }); return r[r.length - 1]; }
  function velos() {
    return Array.prototype.map.call(document.querySelectorAll('.velo-bl'), function (v) {
      return { cls: v.className, zona: v.parentElement.id || v.parentElement.className, texto: v.textContent,
               fondo: getComputedStyle(v).backgroundColor };
    });
  }
  function estadoVelo() {
    return {
      velos: velos(),
      cursor: getComputedStyle(document.getElementById('chart-tendencia-bl')).cursor,
      cursorFiltro: getComputedStyle(document.getElementById('f-dias-bl')).cursor,
      pastilla: document.getElementById('estado-carga-bl').textContent,
    };
  }

  (async function () {
    try {
      await termina();
      var corte = document.getElementById('f-corte-bl').value;
      R.corte = corte;
      R.matriz = [];
      var grupos = [[], ['Lider Norte'], ['Lider Norte', 'Lider Sur']];
      for (var a = 0; a < grupos.length; a++) {
        poner('f-lideres-bl', grupos[a]);
        for (var dias of ['30', '90', '365']) {
          document.getElementById('f-granularidad-bl').value = 'Dia';
          document.getElementById('f-dias-bl').value = dias;
          document.getElementById('f-dias-bl').dispatchEvent(new Event('change', { bubbles: true }));
          await termina();
          var pedidas = nHist();
          for (var gran of ['Dia', 'Semana', 'Mes']) {
            document.getElementById('f-granularidad-bl').value = gran;
            document.getElementById('f-granularidad-bl').dispatchEvent(new Event('change', { bubbles: true }));
            await espera(30);
            R.matriz.push({ lideres: grupos[a], dias: Number(dias), gran: gran, ruta: hist(),
                            peticionesExtra: nHist() - pedidas,
                            total: grafica('chart-tendencia-bl'), lider: grafica('chart-tendencia-lider-bl'),
                            linea: document.getElementById('tendencia-linea-bl').textContent,
                            velos: velos().length });
          }
        }
      }
      poner('f-lideres-bl', ['Lider Norte']);
      document.getElementById('f-dias-bl').value = '30';
      document.getElementById('f-granularidad-bl').value = 'Dia';
      document.getElementById('f-granularidad-bl').dispatchEvent(new Event('change', { bubbles: true }));
      await termina();

      // B) carga lenta
      window.__retraso = 1500;
      document.getElementById('f-dias-bl').value = '90';
      document.getElementById('f-dias-bl').dispatchEvent(new Event('change', { bubbles: true }));
      await espera(80);
      R.bDebounce = estadoVelo();          // aun en el debounce: ya avisa
      await espera(500);
      R.bDurante = estadoVelo();
      R.bDuranteGrafica = grafica('chart-tendencia-bl');
      await termina();
      R.bDespues = estadoVelo();
      R.bDespuesGrafica = grafica('chart-tendencia-bl');

      // C) falla y se recupera
      window.__retraso = 200;
      window.__fallaHist = true;
      document.getElementById('f-granularidad-bl').value = 'Mes';
      document.getElementById('f-granularidad-bl').dispatchEvent(new Event('change', { bubbles: true }));
      document.getElementById('f-dias-bl').value = '30';
      document.getElementById('f-dias-bl').dispatchEvent(new Event('change', { bubbles: true }));
      await termina();
      R.cError = estadoVelo();
      window.__fallaHist = false;
      document.getElementById('f-dias-bl').value = '365';
      document.getElementById('f-dias-bl').dispatchEvent(new Event('change', { bubbles: true }));
      await termina();
      R.cRecupera = estadoVelo();
      R.cRecuperaGrafica = grafica('chart-tendencia-bl');
      R.cRecuperaRuta = hist();

      // D) fallo de una carga superada
      window.__retraso = 900;
      window.__fallaUna = true;
      document.getElementById('f-dias-bl').value = '90';
      document.getElementById('f-dias-bl').dispatchEvent(new Event('change', { bubbles: true }));
      await espera(450);                   // la primera ya salio y sigue en vuelo
      window.__retraso = 100;
      // Con una carga en vuelo la agrupacion no redibuja: la toma la carga.
      document.getElementById('f-granularidad-bl').value = 'Dia';
      document.getElementById('f-granularidad-bl').dispatchEvent(new Event('change', { bubbles: true }));
      document.getElementById('f-dias-bl').value = '30';
      document.getElementById('f-dias-bl').dispatchEvent(new Event('change', { bubbles: true }));
      await termina();
      await espera(700);                   // la superada ya respondio con error
      R.dFinal = estadoVelo();
      R.dGrafica = grafica('chart-tendencia-bl');

      // E) respaldo del handler: serie por lider topada, total diario del SP
      window.__retraso = 50;
      window.__capado = true;
      poner('f-lideres-bl', []);
      document.getElementById('f-dias-bl').value = '90';
      document.getElementById('f-granularidad-bl').value = 'Mes';
      document.getElementById('f-granularidad-bl').dispatchEvent(new Event('change', { bubbles: true }));
      await termina();
      R.eGrafica = grafica('chart-tendencia-bl');
      window.__capado = false;
    } catch (e) { errores.push('sonda: ' + e.message + ' ' + e.stack); }
    var pre = document.createElement('pre'); pre.id = '__res';
    pre.textContent = JSON.stringify({ errores: errores, r: R });
    document.body.appendChild(pre);
  })();
}

function iso(d) { return d.toISOString().slice(0, 10); }
function menos(fin, n) { return iso(new Date(new Date(fin + 'T00:00:00Z').getTime() - n * 86400000)); }

var BANCO = Banco.pagina('backlog/backlog.html', 'backlog.js', ANTES, sonda);
var t0 = Date.now();
Banco.correr({ '/backlog/__banco.html': BANCO }, ['/backlog/__banco.html'], 240000).then(function (res) {
  var x = res[0];
  if (!x) { console.log('FAIL  la pagina no respondio'); process.exit(1); }
  Check('sin errores de JS', [], x.errores);
  var R = x.r, corte = R.corte;

  // A) matriz
  R.matriz.forEach(function (c) {
    var n = (c.lideres.length || 'todos') + ' lider(es) ' + c.dias + ' ' + c.gran + ': ';
    var srv = historicoFalso(corte, c.dias, c.gran, c.lideres, LIDERES);
    var ruta = new URLSearchParams(c.ruta.split('?')[1]);
    Check(n + 'pide dias y lideres, sin granularidad (se agrupa aqui)',
      [String(c.dias), null, c.lideres.join(',') || null],
      [ruta.get('dias'), ruta.get('granularidad'), ruta.get('lideres')]);
    var diario = [];
    for (var i = c.dias - 1; i >= 0; i--) diario.push(menos(corte, i));
    // Siempre el backlog al cierre de cada periodo, NUNCA la suma del SP.
    var esperadoTotal = { labels: srv.cierres.map(function (p) { return p.Periodo; }),
                          datos: srv.cierres.map(function (p) { return p.TicketsBacklog; }) };
    if (c.gran === 'Dia') Check(n + 'por Dia el cierre es el dia', diario, esperadoTotal.labels);
    Check(n + 'tendencia total: periodos', esperadoTotal.labels, c.total.labels);
    Check(n + 'tendencia total: cifras', esperadoTotal.datos, c.total.datos);
    var ult = esperadoTotal.datos[esperadoTotal.datos.length - 1], pen = esperadoTotal.datos[esperadoTotal.datos.length - 2];
    Check(n + 'linea de resumen: cierre actual vs anterior', true,
      c.linea.indexOf(ult.toLocaleString('es-MX')) >= 0 && c.linea.indexOf(': ' + pen.toLocaleString('es-MX') + ')') >= 0);
    if (c.gran === 'Dia') Check(n + 'empieza en corte - (dias-1)', menos(corte, c.dias - 1), c.total.labels[0]);
    Check(n + 'por lider: diaria y completa', [diario[0], diario[diario.length - 1], diario.length],
      [c.lider.labels[0], c.lider.labels[c.lider.labels.length - 1], c.lider.labels.length]);
    Check(n + 'por lider: una linea por lider', c.lideres.length || LIDERES.length, c.lider.series);
    Check(n + 'sin velo al terminar', 0, c.velos);
    Check(n + 'cambiar la agrupacion no pide nada', 0, c.peticionesExtra);
  });

  // B) carga lenta
  function zonas(v) { return v.velos.map(function (z) { return z.cls; }); }
  var zonasEsperadas = 8;   // KPIs + 6 lienzos (subestado incluido) + tablas
  Check('B debounce: velo cargando ya visible', true, R.bDebounce.velos.length === zonasEsperadas &&
    zonas(R.bDebounce).every(function (c) { return c === 'velo-bl cargando'; }));
  Check('B durante: velo cargando en todas las zonas', zonasEsperadas, R.bDurante.velos.filter(function (z) { return z.cls === 'velo-bl cargando'; }).length);
  Check('B durante: zonas cubiertas', true, ['kpis-bl', 'lienzo alta', 'lienzo', 'card'].every(function (z) {
    return R.bDurante.velos.some(function (v) { return v.zona.split(' con-velo-bl')[0] === z; });
  }));
  Check('B durante: puntero progress sobre graficas', 'progress', R.bDurante.cursor);
  Check('B durante: puntero progress sobre filtros', 'progress', R.bDurante.cursorFiltro);
  Check('B durante: pastilla Cargando', true, /Cargando/.test(R.bDurante.pastilla));
  Check('B durante: grafica vieja aun (30 dias) bajo el velo', 30, R.bDuranteGrafica.labels.length);
  Check('B despues: sin velo', 0, R.bDespues.velos.length);
  Check('B despues: puntero normal', true, R.bDespues.cursor !== 'progress');
  Check('B despues: 90 dias pintados', 90, R.bDespuesGrafica.labels.length);

  // C) error y recuperacion
  Check('C error: velo de error en todas las zonas', zonasEsperadas, R.cError.velos.filter(function (z) { return z.cls === 'velo-bl error'; }).length);
  Check('C error: dice la causa', true, R.cError.velos.every(function (v) { return /tardo mas de 90 s/.test(v.texto); }));
  Check('C error: opaco (no deja ver lo viejo)', true, R.cError.velos.every(function (v) { return v.fondo === 'rgb(255, 255, 255)'; }));
  Check('C error: puntero normal', true, R.cError.cursor !== 'progress');
  Check('C error: pastilla en error', true, /Error al cargar/.test(R.cError.pastilla));
  Check('C recupera: sin velo', 0, R.cRecupera.velos.length);
  Check('C recupera: pide 365 (la agrupacion no viaja)', ['365', null], (function (p) { return [p.get('dias'), p.get('granularidad')]; })(new URLSearchParams(R.cRecuperaRuta.split('?')[1])));
  Check('C recupera: pinta los 13 meses', historicoFalso(corte, 365, 'Mes', ['Lider Norte'], LIDERES).cierres.map(function (p) { return p.Periodo; }), R.cRecuperaGrafica.labels);
  Check('C recupera: pastilla sin error', false, /Error/.test(R.cRecupera.pastilla));

  // D) fallo superado
  Check('D superado: sin velo de error', 0, R.dFinal.velos.length);
  Check('D superado: pinta la ultima (30 dias por Dia)', 30, R.dGrafica.labels.length);

  // E) respaldo
  var srvE = historicoFalso(corte, 90, 'Mes', [], LIDERES);
  Check('E respaldo: cierre mensual sobre el total diario del SP', [srvE.cierres.map(function (p) { return p.Periodo; }), srvE.cierres.map(function (p) { return p.TicketsBacklog; })],
    [R.eGrafica.labels, R.eGrafica.datos]);

  console.log('tiempo total: ' + ((Date.now() - t0) / 1000).toFixed(1) + ' s');
  console.log(fallos === 0 ? 'TODO OK' : fallos + ' FALLO(S)');
  process.exit(fallos === 0 ? 0 : 1);
});
