// tools/tests/AnalisisEhubHeadlessSmoke.js - el eHUB en la pestana "Analisis de
// servicios" (analisis/analisis.js + analisis/ehub.js) en un Chrome de verdad, y
// el cambio entre las dos vistas propias (eHUB y Modo Autonomo) y el motor.
//
// NO forma parte del sitio. Mismo banco que AnalisisModoAutonomoHeadlessSmoke.js.
//   node tools\tests\AnalisisEhubHeadlessSmoke.js   # PASS/FAIL, sale 0 si todo paso
// Sin Chrome instalado dice SKIP y sale 0. Otra ruta: CHROME=<ruta>.
'use strict';
var Banco = require('./BancoHeadless');
var EHUB = require('./fixtures/ehub');

var fallos = 0;
function Check(caso, esperado, obtenido) {
  var e = JSON.stringify(esperado), o = JSON.stringify(obtenido);
  if (e !== o) fallos++;
  console.log((e === o ? 'PASS  ' : 'FAIL  ') + caso + (e === o ? '' : '  esperado=' + e + '  obtenido=' + o));
}
if (!Banco.CHROME) { console.log('SKIP  sin Chrome/Edge (CHROME=<ruta> para indicar otro)'); process.exit(0); }

var MA = { servicio: 'modo_autonomo', desde: '2026-10-01', hasta: '2026-11-30', bloques: {
  parametros: { columnas: ['Clave', 'Valor'], filas: [['UltimaCargaExcel', '2026-11-30 07:51']] },
  eventos: { columnas: ['Mes', 'Inicio', 'Horas', 'Tienda', 'TiendaNombre', 'Aplicacion', 'Tipo', 'Origen', 'OrigenDetalle', 'RespaldoFallo', 'Alcance', 'Nivel2', 'Nivel3', 'CausaIM', 'TicketsMA'],
             filas: [['2026-10', '2026-10-10 10:00', '2', '101', 'Sucursal 101', 'Modo Autónomo', 'Puntual', 'electrica', '', '1', 'completo', 'El UPS no sostuvo', 'Sin pila', 'causa', '3']] },
  incidentes: { columnas: ['Mes', 'Fecha', 'Tienda', 'Tickets', 'Motivo', 'Fuente', 'Nivel2', 'Nivel3', 'SinContacto', 'Alcance', 'TiendaConEventoIM'], filas: [] } },
  servidor: { disponible: true, bloques: {
    parametros: { columnas: ['Clave', 'Valor'], filas: [] },
    fallas: { columnas: ['Mes', 'Inicio', 'Minutos', 'Tienda', 'TiendaNombre', 'Estado', 'Tipo', 'Causa', 'Horario', 'Cuenta', 'Reporte', 'CausaMA'], filas: [] },
    modoautonomo: { columnas: ['Fuente', 'Mes', 'Fecha', 'Tienda', 'Causa', 'Nivel2', 'Paso', 'PasoCausa', 'PasoInicio'], filas: [] },
    servidores: { columnas: ['Servidor', 'Tienda', 'TiendaNombre', 'Estado', 'EstadoClave', 'LogDesde', 'RedDesde', 'Alcanzado'],
                  filas: [['SRV101', '101', 'Sucursal 101', 'Nuevo León', 'NLE', '2026-01-01', '2026-01-01', '1']] },
    causas: { columnas: ['Tipo', 'Causa', 'Total', 'EnHorario', 'Servidores', 'SinReporte'], filas: [] } } } };
var SERVICIOS = { servicios: [
  { Servicio: 'ehub', Nombre: 'eHUB (pagos)', Descripcion: 'x', ReglasVersion: '1', Reglas: '0' },
  { Servicio: 'modo_autonomo', Nombre: 'Modo Autónomo', Descripcion: 'x', ReglasVersion: '1', Reglas: '0' },
  { Servicio: 'otro', Nombre: 'Otro servicio', Descripcion: 'x', ReglasVersion: '3', Reglas: '12' }] };

// </script> dentro de un dato cerraria el bloque.
function js(x) { return JSON.stringify(x).replace(/</g, '\\u003c'); }
var STUB = '<script>\n' +
  'window.__pedidas = []; window.__blobs = [];\n' +
  'window.fetch = function (u) { u = String(u); __pedidas.push(u); var j, ok = true;\n' +
  '  if (u.indexOf("accion=servicios") >= 0) j = ' + js(SERVICIOS) + ';\n' +
  '  else if (u.indexOf("accion=ehub") >= 0 && !/falla=1/.test(location.search)) j = ' + js(EHUB) + ';\n' +
  '  else if (u.indexOf("accion=modo_autonomo") >= 0) j = ' + js(MA) + ';\n' +
  '  else { ok = false; j = /falla=1/.test(location.search) ? {} : { error: "caido" }; }\n' +
  '  return new Promise(function (r) { setTimeout(function () { r({ ok: ok, status: ok ? 200 : 500,\n' +
  '    json: function () { return Promise.resolve(JSON.parse(JSON.stringify(j))); },\n' +
  '    arrayBuffer: function () { return Promise.resolve(new TextEncoder().encode(JSON.stringify(j)).buffer); } }); }, 30); }); };\n' +
  'URL.createObjectURL = function (b) { __blobs.push(b.size); return "blob:prueba"; }; URL.revokeObjectURL = function () {};\n' +
  'HTMLAnchorElement.prototype.click = function () {};\n</script>\n';

function sonda() {
  var R = [], errores = [];
  window.addEventListener('error', function (e) { errores.push(String(e.message)); });
  function $(id) { return document.getElementById('an-' + id); }
  function espera(cond, ms) {
    return new Promise(function (ok) {
      var t0 = Date.now();
      (function mira() { if (cond() || Date.now() - t0 > (ms || 4000)) return ok(!!cond()); setTimeout(mira, 20); })();
    });
  }
  function clic(el) { if (el) el.dispatchEvent(new MouseEvent('click', { bubbles: true })); }
  function hojas() { return Array.prototype.map.call($('pestanas').querySelectorAll('[data-hoja]'), function (b) { return b.getAttribute('data-hoja'); }); }
  function marcado() { var b = document.querySelector('#an-filtros [data-meses][aria-pressed="true"]'); return b ? b.getAttribute('data-meses') : null; }
  function abrir(s) { $('servicio').value = s; $('servicio').dispatchEvent(new Event('change', { bubbles: true })); clic($('analizar')); }
  function enEhub() { return espera(function () { return /Avisos de rechazos/.test($('kpis').textContent); }); }
  function fin() {
    R.push(['R1', errores]);
    var pre = document.createElement('pre'); pre.id = '__res'; pre.textContent = JSON.stringify({ r: R }); document.body.appendChild(pre);
  }
  espera(function () { return $('servicio').querySelector('option[value="ehub"]'); }).then(function () {
    if (/falla=1/.test(location.search)) return espera(function () { return !$('error').hidden; }).then(function () { R.push(['F', $('error-msg').textContent]); });
    if (/servicio=ehub/.test(location.search)) return enEhub().then(function (ok) { R.push(['L', [ok, $('servicio').value, marcado()]]); });
    R.push(['M1', [$('servicio').querySelector('option[value="ehub"]').textContent, /avisos de rechazos/.test($('lista').textContent)]]);
    abrir('ehub');
    return enEhub().then(function () {
      R.push(['M2', [$('titulo').textContent, $('kpis').querySelectorAll('.kpi').length, hojas(), $('excel').disabled, marcado(),
                     /calculado el 2026-12-01 05:10/.test($('sub').textContent)]]);
      R.push(['M3', __pedidas.filter(function (u) { return /accion=ehub&desde=\d{4}-01-01&hasta=/.test(u); }).length]);
      R.push(['H', hojas().filter(function (h) {
        clic($('pestanas').querySelector('[data-hoja="' + h + '"]'));
        return !$('panel').textContent || document.documentElement.scrollWidth > window.innerWidth + 1;
      })]);
      clic($('pestanas').querySelector('[data-hoja="Causas"]'));
      clic($('panel').querySelector('rect[data-ma-zoom="Balanceador F5"]'));
      var dentro = /Certificado/.test($('panel').textContent);
      clic($('panel').querySelector('button.an-miga'));
      R.push(['Z', [dentro, /Fallas por causa/.test($('panel').textContent)]]);
      clic($('excel'));
      return espera(function () { return /Excel listo/.test($('estado').textContent); }, 8000);
    }).then(function () {
      R.push(['X', [__blobs.length, /Analisis_ehub_20261001_20261130\.xlsx/.test($('estado').textContent)]]);
      abrir('modo_autonomo');
      return espera(function () { return /Eventos de los IMs/.test($('kpis').textContent); });
    }).then(function (ok) {
      clic($('pestanas').querySelector('[data-hoja="Causas"]'));
      clic($('panel').querySelector('rect[data-ma-zoom="electrica"]'));
      clic($('pestanas').querySelector('[data-hoja="Causas"]'));
      R.push(['V1', [ok, hojas().length, /Falla eléctrica: nivel 2/.test($('panel').textContent)]]);
      clic($('pestanas').querySelector('[data-hoja="Mapa"]'));
      var capa = $('panel').querySelector('select[data-ma-mapa="capa"]');
      if (capa) { capa.value = 'causa'; capa.dispatchEvent(new Event('change', { bubbles: true })); }
      R.push(['V2', !!$('panel').querySelector('select[data-ma-mapa="causa"]')]);
      abrir('ehub');
      return enEhub();
    }).then(function (ok) {
      R.push(['V3', [ok, hojas()[0], $('pestanas').querySelector('[aria-selected="true"]').getAttribute('data-hoja')]]);
      abrir('otro');
      return espera(function () { return !$('error').hidden; });
    }).then(function () {
      R.push(['V4', [/Lo de abajo es la selección anterior: eHUB/.test($('previo').textContent), hojas()[0], marcado()]]);
    });
  }).then(fin, function (e) { errores.push('sonda: ' + e.message); fin(); });
}

var P = '/analisis/__eh.html';
var paginas = {}; paginas[P] = Banco.pagina('analisis/analisis.html', 'analisis.js', STUB, sonda);
// Tres paginas independientes, a la vez.
Promise.all([P, P + '?servicio=ehub', P + '?servicio=ehub&falla=1'].map(function (u) { return Banco.correr(paginas, [u], 20000); })).then(function (x) {
  if (x.some(function (y) { return !y[0]; })) { console.log('FAIL  una pagina no dejo resultado'); process.exit(1); }
  var r = Banco.mapa(x[0][0]), l = Banco.mapa(x[1][0]), f = Banco.mapa(x[2][0]);
  var HOJAS = ['Partes', 'Mes', 'Causas', 'Acciones', 'S1', 'Fallas', 'Avisos'];
  Check('M1 en la lista, sin "(sin reglas)" y con su leyenda', ['eHUB (pagos)', true], r.M1);
  Check('M2 titulo, seis KPIs, siete hojas, Excel, el ano y cuando se calculo', ['eHUB (pagos)', 6, HOJAS, false, 'anio', true], r.M2);
  Check('M3 pide accion=ehub una vez, desde el 1 de enero', 1, r.M3);
  Check('H  las siete hojas pintan sin desbordar', [], r.H);
  Check('Z  el zoom abre y la miga regresa', [true, true], r.Z);
  Check('X  el Excel', [1, true], r.X);
  Check('V1 de eHUB a Modo Autonomo: sus hojas y su zoom', [true, 7, true], r.V1);
  Check('V2 y su mapa, con el selector vivo', true, r.V2);
  Check('V3 de regreso al eHUB', [true, 'Partes', true], [r.V3[0], r.V3[1], HOJAS.indexOf(r.V3[2]) >= 0]);
  Check('V4 si falla otro servicio, se queda el eHUB; regresa a 6 meses', [true, 'Partes', '6'], r.V4);
  Check('L  ?servicio=ehub lo abre solo, con el ano', [true, 'ehub', 'anio'], l.L);
  Check('F  un 500 sin mensaje dice que script falta', true, /HTTP 500 Revisa que pago_servicios_ehub\/106_ehub\.sql/.test(f.F));
  Check('R1 sin errores de JavaScript', [[], [], []], [r.R1, l.R1, f.R1]);
  console.log(fallos ? '\n' + fallos + ' FALLA(S)' : '\nTODO BIEN');
  process.exit(fallos ? 1 : 0);
});
