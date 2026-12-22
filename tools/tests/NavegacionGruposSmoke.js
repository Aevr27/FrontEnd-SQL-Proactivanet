// tools/tests/NavegacionGruposSmoke.js - prueba de humo de los GRUPOS de la
// barra lateral (Observabilidad, Calidad de información y Servicios).
//
// NO forma parte del sitio: vive fuera de assets/, asi que ni IIS ni el
// navegador lo cargan nunca.
//
// BarraLateralSmoke.js fija el marcado; esta prueba fija el COMPORTAMIENTO:
// se extrae del ARCHIVO REAL de dashboard.js el bloque del router -GRUPOS,
// listo/montando, resolverModulo(), activarTab() y los listeners de clic- y se
// corre contra un DOM de mentira armado con los botones, selectores y
// contenedores que trae dashboard.html. Los modulos son de mentira y cuentan
// cuantas veces se llama su init() (= montaje + peticiones) y su
// redimensionar().
//
// Lo que se comprueba:
//   - la entrada del grupo abre su primer modulo, y despues el ultimo visto;
//   - en la barra se marca el grupo y en el selector el modulo;
//   - solo se ve el selector del grupo activo, y ninguno fuera de un grupo;
//   - ir y volver entre los dos modulos de un grupo, muchas veces, monta cada
//     uno UNA vez (init() = 1) y solo los remide al volver;
//   - un solo listener por boton, aunque se cambie de modulo muchas veces;
//   - los hashes de siempre (#qa, #qare, #orquestacion, #tablero, #analisis,
//     #concentracion) siguen.
//
// Como correrla (desde la raiz del repositorio):
//
//   node tools\tests\NavegacionGruposSmoke.js   # PASS/FAIL por caso, sale 0 si todo paso
//
'use strict';
var fs = require('fs');
var path = require('path');

var raiz = path.join(__dirname, '..', '..');
var html = fs.readFileSync(path.join(raiz, 'dashboard.html'), 'utf8').replace(/<!--[\s\S]*?-->/g, '');
var js = fs.readFileSync(path.join(raiz, 'dashboard.js'), 'utf8').replace(/\r\n/g, '\n');

var fallos = 0;
function comprobar(titulo, obtenido, esperado) {
  var ok = String(obtenido) === String(esperado);
  if (!ok) fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + titulo +
    '  esperado=' + esperado + '  obtenido=' + obtenido);
}

function todas(texto, re) {
  var salida = [], m;
  re.lastIndex = 0;
  while ((m = re.exec(texto)) !== null) salida.push(m);
  return salida;
}

// --- DOM de mentira, con lo que trae dashboard.html -----------------------
function Nodo(clases, atributos) {
  var self = this;
  this.clases = {};
  clases.forEach(function (c) { self.clases[c] = true; });
  this.atributos = atributos;
  this.id = atributos.id || '';
  this.dataset = {};
  if (atributos['data-tab']) this.dataset.tab = atributos['data-tab'];
  if (atributos['data-grupo']) this.dataset.grupo = atributos['data-grupo'];
  this.hidden = 'hidden' in atributos;
  this.oyentes = [];
  this.classList = {
    toggle: function (c, si) { if (si) self.clases[c] = true; else delete self.clases[c]; },
    contains: function (c) { return !!self.clases[c]; },
  };
}
Nodo.prototype.setAttribute = function (n, v) { this.atributos[n] = String(v); };
Nodo.prototype.removeAttribute = function (n) { delete this.atributos[n]; };
Nodo.prototype.addEventListener = function (tipo, fn) { if (tipo === 'click') this.oyentes.push(fn); };
Nodo.prototype.click = function () { this.oyentes.forEach(function (fn) { fn(); }); };

function atributosDe(etiqueta) {
  var a = {};
  todas(etiqueta, /\s([a-z-]+)(?:="([^"]*)")?/g).forEach(function (m) { a[m[1]] = m[2] === undefined ? '' : m[2]; });
  return a;
}

var nodos = [];
todas(html, /<(button|a|nav|div)\s[^>]*class="([^"]*)"[^>]*>/g).forEach(function (m) {
  var clases = m[2].split(/\s+/);
  if (['mnav', 'subnav', 'subnav-btn', 'maintab-content'].some(function (c) { return clases.indexOf(c) !== -1; })) {
    nodos.push(new Nodo(clases, atributosDe(m[0].replace(/^<[a-z]+/, '').replace(/>$/, ''))));
  }
});

function casa(nodo, selector) {
  var m = selector.match(/^\.([a-z-]+)(\[data-tab\])?$/);
  if (!m) throw new Error('selector no previsto en la prueba: ' + selector);
  return nodo.classList.contains(m[1]) && (!m[2] || 'data-tab' in nodo.atributos);
}
var documentFalso = {
  querySelectorAll: function (selector) {
    return nodos.filter(function (n) { return casa(n, selector); });
  },
};
var hash = { valor: '' };
var historyFalso = { replaceState: function (a, b, url) { hash.valor = url; } };
var windowFalso = { matchMedia: function () { return { matches: false }; } };

// --- modulos de mentira, con contadores -----------------------------------
var bloqueModulos = js.match(/const MODULOS = \{([\s\S]*?)\n\};/);
if (!bloqueModulos) throw new Error('no encontre MODULOS en dashboard.js');
var claves = (bloqueModulos[1].match(/^\s{2}([a-z]+):/gm) || []).map(function (l) { return l.trim().slice(0, -1); });
var cuenta = {};
var MODULOS = {};
claves.forEach(function (n) {
  cuenta[n] = { init: 0, redimensionar: 0 };
  MODULOS[n] = {
    init: function () { cuenta[n].init++; },
    redimensionar: function () { cuenta[n].redimensionar++; },
  };
});

// --- el router, tal cual esta en dashboard.js -----------------------------
var inicio = js.indexOf('const GRUPOS = {');
var fin = js.indexOf('4bis. Barra lateral');
if (inicio < 0 || fin < 0) throw new Error('no encontre el bloque del router en dashboard.js');
var router = js.slice(inicio, js.lastIndexOf('/*', fin));
var api = new Function('MODULOS', 'document', 'history', 'location', 'window', 'plegarLateral', 'console',
  router + '\nreturn { activarTab: activarTab, listo: listo, ultimoDeGrupo: ultimoDeGrupo };')(
  MODULOS, documentFalso, historyFalso, { hash: '' }, windowFalso, function () {}, console);

// activarTab encadena promesas: hay que dejar que se asienten entre pasos.
function esperar() { return new Promise(function (r) { setTimeout(r, 0); }); }

function boton(selector, tab) {
  return documentFalso.querySelectorAll(selector).filter(function (b) { return b.dataset.tab === tab; })[0];
}
function activos(selector) {
  return documentFalso.querySelectorAll(selector)
    .filter(function (b) { return b.classList.contains('active'); })
    .map(function (b) { return b.dataset.tab || b.id; }).join(',');
}
function selectorVisible() {
  return documentFalso.querySelectorAll('.subnav')
    .filter(function (n) { return !n.hidden; })
    .map(function (n) { return n.dataset.grupo; }).join(',');
}
function contenedorActivo() { return activos('.maintab-content'); }

(async function () {
  // Un solo listener por boton, puesto al evaluar dashboard.js.
  documentFalso.querySelectorAll('.mnav[data-tab]').concat(documentFalso.querySelectorAll('.subnav-btn[data-tab]'))
    .forEach(function (b) { comprobar('un listener en "' + b.dataset.tab + '" (' + b.id + ')', b.oyentes.length, 1); });

  comprobar('nacen ocultos los tres selectores', selectorVisible(), '');

  // --- arranque en SLA: ningun selector ------------------------------------
  api.activarTab('sla'); await esperar();
  comprobar('SLA: sin selector de grupo', selectorVisible(), '');
  comprobar('SLA: barra marca sla', activos('.mnav'), 'sla');

  // --- Calidad de información ----------------------------------------------
  boton('.mnav', 'calidad').click(); await esperar();
  comprobar('Calidad: abre QA la primera vez', contenedorActivo(), 'tab-qa');
  comprobar('Calidad: barra marca el grupo', activos('.mnav'), 'calidad');
  comprobar('Calidad: aria-current en el grupo', boton('.mnav', 'calidad').atributos['aria-current'], 'page');
  comprobar('Calidad: solo su selector visible', selectorVisible(), 'calidad');
  comprobar('Calidad: selector marca QA', activos('.subnav-btn'), 'qa');
  comprobar('Calidad: hash del modulo', hash.valor, '#qa');

  boton('.subnav-btn', 'qare').click(); await esperar();
  comprobar('QARE: contenedor', contenedorActivo(), 'tab-qare');
  comprobar('QARE: barra sigue en el grupo', activos('.mnav'), 'calidad');
  comprobar('QARE: selector marca QARE', activos('.subnav-btn'), 'qare');
  comprobar('QARE: aria-current pasa a QARE',
    [boton('.subnav-btn', 'qare').atributos['aria-current'], boton('.subnav-btn', 'qa').atributos['aria-current']].join('|'), 'page|');
  comprobar('QARE: hash del modulo', hash.valor, '#qare');

  // Ir y volver muchas veces: cada modulo se monta una sola vez.
  for (var i = 0; i < 5; i++) {
    boton('.subnav-btn', 'qa').click(); await esperar();
    boton('.subnav-btn', 'qare').click(); await esperar();
  }
  comprobar('QA montado una sola vez', cuenta.qa.init, 1);
  comprobar('QARE montado una sola vez', cuenta.qare.init, 1);
  comprobar('QA solo se remide al volver', cuenta.qa.redimensionar, 5);
  comprobar('QARE solo se remide al volver', cuenta.qare.redimensionar, 5);

  // Tecnicos: tercer modulo del grupo, carga perezosa (nada hasta su clic).
  comprobar('Tecnicos: no se monta hasta su clic', cuenta.tecnicos.init, 0);
  boton('.subnav-btn', 'tecnicos').click(); await esperar();
  comprobar('Tecnicos: contenedor', contenedorActivo(), 'tab-tecnicos');
  comprobar('Tecnicos: barra sigue en el grupo', activos('.mnav'), 'calidad');
  comprobar('Tecnicos: selector marca Tecnicos', activos('.subnav-btn'), 'tecnicos');
  comprobar('Tecnicos: hash del modulo', hash.valor, '#tecnicos');
  comprobar('Tecnicos: montado al primer clic', cuenta.tecnicos.init, 1);
  for (var t = 0; t < 3; t++) {
    boton('.subnav-btn', 'qare').click(); await esperar();
    boton('.subnav-btn', 'tecnicos').click(); await esperar();
  }
  comprobar('Tecnicos montado una sola vez', cuenta.tecnicos.init, 1);
  comprobar('Tecnicos solo se remide al volver', cuenta.tecnicos.redimensionar, 3);
  comprobar('QARE no se remonta al ir y volver desde Tecnicos', cuenta.qare.init, 1);

  comprobar('Reasignaciones: no se monta hasta su clic', cuenta.reasignaciones.init, 0);
  boton('.subnav-btn', 'reasignaciones').click(); await esperar();
  comprobar('Reasignaciones: contenedor', contenedorActivo(), 'tab-reasignaciones');
  comprobar('Reasignaciones: barra sigue en el grupo', activos('.mnav'), 'calidad');
  comprobar('Reasignaciones: hash del modulo', hash.valor, '#reasignaciones');
  boton('.subnav-btn', 'tecnicos').click(); await esperar();
  boton('.subnav-btn', 'reasignaciones').click(); await esperar();
  comprobar('Reasignaciones montado una sola vez', cuenta.reasignaciones.init, 1);
  comprobar('Reasignaciones se remide al volver', cuenta.reasignaciones.redimensionar, 1);
  boton('.subnav-btn', 'qare').click(); await esperar();

  // --- Observabilidad -------------------------------------------------------
  boton('.mnav', 'observabilidad').click(); await esperar();
  comprobar('Observabilidad: abre Orquestacion la primera vez', contenedorActivo(), 'tab-orquestacion');
  comprobar('Observabilidad: barra marca el grupo', activos('.mnav'), 'observabilidad');
  comprobar('Observabilidad: solo su selector visible', selectorVisible(), 'observabilidad');
  comprobar('Observabilidad: selector marca Orquestacion', activos('.subnav-btn'), 'orquestacion');
  comprobar('Observabilidad: Orquestacion montada al abrir el grupo', cuenta.orquestacion.init, 1);
  comprobar('Observabilidad: el marco espera a su clic', cuenta.tablero.init, 0);
  comprobar('Observabilidad: hash del modulo', hash.valor, '#orquestacion');

  boton('.subnav-btn', 'tablero').click(); await esperar();
  comprobar('Marco: contenedor', contenedorActivo(), 'tab-tablero');
  comprobar('Marco: barra sigue en el grupo', activos('.mnav'), 'observabilidad');
  comprobar('Marco: selector', activos('.subnav-btn'), 'tablero');
  comprobar('Marco: hash del modulo', hash.valor, '#tablero');

  boton('.subnav-btn', 'orquestacion').click(); await esperar();
  comprobar('Orquestacion: contenedor', contenedorActivo(), 'tab-orquestacion');
  comprobar('Orquestacion: barra sigue en el grupo', activos('.mnav'), 'observabilidad');
  comprobar('Orquestacion: selector', activos('.subnav-btn'), 'orquestacion');
  for (var j = 0; j < 3; j++) {
    boton('.subnav-btn', 'tablero').click(); await esperar();
    boton('.subnav-btn', 'orquestacion').click(); await esperar();
  }
  comprobar('el marco se monta una sola vez', cuenta.tablero.init, 1);
  comprobar('Orquestacion se monta una sola vez', cuenta.orquestacion.init, 1);

  // --- el grupo recuerda el ultimo modulo visto ----------------------------
  boton('.mnav', 'calidad').click(); await esperar();
  comprobar('volver a Calidad abre el ultimo visto (QARE)', contenedorActivo(), 'tab-qare');
  boton('.mnav', 'observabilidad').click(); await esperar();
  comprobar('volver a Observabilidad abre el ultimo visto (Orquestacion)', contenedorActivo(), 'tab-orquestacion');
  comprobar('volver al grupo no remonta', cuenta.qare.init + cuenta.orquestacion.init, 2);

  // --- Servicios: Vista general de servicios (primero) + Analisis ---------
  comprobar('Servicios: la Vista general va primero (izquierda) en el selector',
    (html.match(/data-grupo="servicios"[\s\S]*?<\/nav>/)[0].match(/data-tab="[a-z]+"/g) || []).join(','),
    'data-tab="concentracion",data-tab="analisis"');
  boton('.mnav', 'servicios').click(); await esperar();
  comprobar('Servicios: abre la Vista general la primera vez', contenedorActivo(), 'tab-concentracion');
  comprobar('Servicios: barra marca el grupo', activos('.mnav'), 'servicios');
  comprobar('Servicios: aria-current en el grupo', boton('.mnav', 'servicios').atributos['aria-current'], 'page');
  comprobar('Servicios: solo su selector visible', selectorVisible(), 'servicios');
  comprobar('Servicios: selector marca la Vista general', activos('.subnav-btn'), 'concentracion');
  comprobar('Servicios: Analisis espera a su clic', cuenta.analisis.init, 0);
  comprobar('Servicios: hash del modulo', hash.valor, '#concentracion');

  boton('.subnav-btn', 'analisis').click(); await esperar();
  comprobar('Analisis: contenedor', contenedorActivo(), 'tab-analisis');
  comprobar('Analisis: barra sigue en el grupo', activos('.mnav'), 'servicios');
  comprobar('Analisis: selector marca Analisis', activos('.subnav-btn'), 'analisis');
  comprobar('Analisis: aria-current pasa a Analisis',
    [boton('.subnav-btn', 'analisis').atributos['aria-current'], boton('.subnav-btn', 'concentracion').atributos['aria-current']].join('|'), 'page|');
  comprobar('Analisis: hash de siempre', hash.valor, '#analisis');
  for (var k = 0; k < 4; k++) {
    boton('.subnav-btn', 'concentracion').click(); await esperar();
    boton('.subnav-btn', 'analisis').click(); await esperar();
  }
  comprobar('Analisis montado una sola vez', cuenta.analisis.init, 1);
  comprobar('Vista general montada una sola vez', cuenta.concentracion.init, 1);
  comprobar('Vista general solo se remide al volver', cuenta.concentracion.redimensionar, 4);
  boton('.mnav', 'calidad').click(); await esperar();
  boton('.mnav', 'servicios').click(); await esperar();
  comprobar('volver a Servicios abre el ultimo visto (Analisis)', contenedorActivo(), 'tab-analisis');
  comprobar('volver a Servicios no remonta', cuenta.analisis.init, 1);

  // --- fuera de un grupo no queda selector ni grupo marcado ----------------
  boton('.mnav', 'backlog').click(); await esperar();
  comprobar('Backlog: sin selector', selectorVisible(), '');
  comprobar('Backlog: barra marca backlog', activos('.mnav'), 'backlog');

  // --- hashes de siempre y alias de grupo ----------------------------------
  api.activarTab('tecnicos'); await esperar();
  comprobar('#tecnicos abre Tecnicos con su grupo marcado', contenedorActivo() + '|' + activos('.mnav') + '|' + selectorVisible() + '|' + activos('.subnav-btn'), 'tab-tecnicos|calidad|calidad|tecnicos');
  comprobar('#tecnicos no remonta', cuenta.tecnicos.init, 1);
  api.activarTab('qa'); await esperar();
  comprobar('#qa abre QA con su grupo marcado', contenedorActivo() + '|' + activos('.mnav') + '|' + selectorVisible(), 'tab-qa|calidad|calidad');
  api.activarTab('tablero'); await esperar();
  comprobar('#tablero abre el marco con su grupo marcado', contenedorActivo() + '|' + activos('.mnav'), 'tab-tablero|observabilidad');
  api.activarTab('calidad'); await esperar();
  comprobar('#calidad abre el ultimo visto (QA, por el #qa de arriba)', contenedorActivo(), 'tab-qa');
  api.activarTab('concentracion'); await esperar();
  comprobar('#concentracion (marcador de siempre) abre la Vista general con Servicios marcado',
    contenedorActivo() + '|' + activos('.mnav') + '|' + selectorVisible() + '|' + activos('.subnav-btn'),
    'tab-concentracion|servicios|servicios|concentracion');
  api.activarTab('analisis'); await esperar();
  comprobar('#analisis abre Analisis con Servicios marcado', contenedorActivo() + '|' + activos('.mnav'), 'tab-analisis|servicios');
  api.activarTab('servicios'); await esperar();
  comprobar('#servicios abre el ultimo visto (Analisis, por el #analisis de arriba)', contenedorActivo(), 'tab-analisis');

  // --- ningun modulo montado dos veces en toda la prueba -------------------
  comprobar('ningun init() repetido', claves.filter(function (n) { return cuenta[n].init > 1; }).join(','), '');
  comprobar('solo se montaron los que se abrieron',
    claves.filter(function (n) { return cuenta[n].init === 1; }).sort().join(','),
    'analisis,backlog,concentracion,orquestacion,qa,qare,reasignaciones,sla,tablero,tecnicos');

  console.log('');
  if (fallos) {
    console.log(fallos + ' caso(s) FALLARON');
    process.exit(1);
  }
  console.log('TODO PASA');
})().catch(function (e) { console.error(e); process.exit(1); });
