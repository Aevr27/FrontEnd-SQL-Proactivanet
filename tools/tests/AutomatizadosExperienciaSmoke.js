// tools/tests/AutomatizadosExperienciaSmoke.js - serie "Automatizados SLA"
// de la Evolucion y tarjeta "Volumen - Automatizado" de Experiencia.
//
// Automatizados SLA es TicketsAutomatizados de la tarjeta "Automatizado" de
// SLA, pedido en UNA llamada a handlers/experiencia_automatizados.ashx para
// todos los periodos de la grafica (antes: una a kpis.ashx por periodo) y
// repartido por dueño. La tarjeta es Volumen Actual - Automatizados SLA del
// mismo periodo. Lo que fija:
//
//   R)  rangos: los SLOTs 0..9 son los de dbo.vw_TicketsSlotsBase en la VM
//       el 2026-10-23 (SLOT 0 = 09-24..10-23 ... SLOT 9 = 2025-12-28..
//       2026-01-26), de 30 dias, sin hueco ni solape (ningun dia se cuenta
//       dos veces); un mes va del dia 1 al ultimo; lo invalido da null;
//   V)  valoresAutomatizados: sin filtro el total del periodo; con filtro la
//       suma de las filas de dueños que pasan; 0 es 0, periodo sin
//       resueltos sin llave (sin dato); rangoTotalAutomatizados cubre todos
//       los periodos;
//   G)  la linea de volumen no cambia con o sin barras; las barras van en
//       los mismos periodos y orden; el mes en curso lleva el real, sin
//       pronostico;
//       sin dato queda hueco (null), cero queda cero; sin respuesta no hay
//       barras;
//   K)  tarjeta: 9000 - 1500 = 7500; automatizados en cero; cargando /
//       error / respaldo / sin dato (ninguno se toma como cero ni se resta);
//       negativo con su signo y aviso; Mes con los reales del mes en
//       curso, sin pronostico;
//   M)  con un filtro de Director, PO, Manager o SO (o varios, con o sin
//       tipo) la tarjeta y las barras usan solo los automatizados de esos
//       dueños (nunca N/D por el filtro), sin pedir nada; el volumen
//       filtrado menos esos; sin filtros vuelve el total; dueños de otro SO /
//       PO no se restan; sin dueño no entra en ningun filtro;
//   S)  regresion Campa (VM 2026-10-30): los dos terminos con la misma
//       poblacion. Con los tipos SorIA en el volumen
//       (ExperienciaQueries.VolumenDeColumnas) y en los automatizados
//       (AutomatizadosPorCategoria): 667 - 236 = 431; mezclar un volumen sin
//       SorIA con automatizados con SorIA daba 226 - 236 = -10; sin filtros,
//       con otro Manager y con el SO de solo SorIA tambien cuadra;
//   E)  sin filtros, tarjetas, grafica y leyenda IGUALES a ANTES_UNA (la
//       version de una llamada a kpis.ashx por periodo) en SLOT y Mes, en
//       Todos / Incidentes / Requerimientos; 1 peticion en vez de N;
//   T)  tipo de registro: Incidentes / Requerimientos piden ?tipo=inc|req y
//       la tarjeta resta el volumen de ese tipo menos los automatizados de
//       ese tipo (6000 - 1000, 2500 - 0, Mes con reales); Todos da
//       EXACTAMENTE lo de ANTES_TIPO (tarjeta, grafica, URLs, demas
//       tarjetas); Todos -> Inc -> Req -> Todos; sin datos = N/D de "sin
//       dato", cero = cero; error / sin respuesta / respuesta tardia de
//       otro tipo no pasan por resultado; los filtros de dueño y "Ver por"
//       se conservan;
//   H)  la linea de volumen es la de BASE (fc83739, el commit anterior a esta
//       tarjeta); renderKPIs deja "Volumen Actual" igual que BASE y pone
//       UNA tarjeta "Volumen - Automatizado" justo
//       despues, sin la vieja "Tickets automatizados de SLA" ni el rotulo
//       anterior "Volumen sin Automatizar";
//   C)  cifra encima de cada barra Automatizados SLA: FMT con miles, 0 si,
//       null no; si no cabe arriba (borde o linea) va dentro, y si tampoco,
//       se omite; la linea no lleva cifras de este plugin;
//   N)  peticiones: UNA por modo y tipo, con modo, fecha_inicio / fecha_fin
//       de todos los periodos; con el corte guardado no se pide nada
//       (respaldo); una falla o una respuesta sin periodos deja la tarjeta
//       en error; se repinta solo si se sigue en el mismo modo.
//
// La regla del servidor (mismas filas que Kpis, reparto por dueño) la fija
// AutomatizadosDuenosSqlLocalDbSmoke.cs contra SQL.
//
// NO forma parte del sitio. Recorta las funciones del propio experiencia.js
// (patron de TipoRegistroExperienciaSmoke.js) y las corre con un DOM y una
// Chart de mentira.
//
// Como correrla (desde la raiz del repositorio):
//   node tools\tests\AutomatizadosExperienciaSmoke.js   # sale 0 si todo paso
'use strict';
var fs = require('fs');
var path = require('path');
var cp = require('child_process');

var raiz = path.join(__dirname, '..', '..');
function limpiar(s) { return s.split(String.fromCharCode(13)).join(''); }
// Las versiones viejas de git se comparan por comportamiento: con los textos
// de hoy ("Automatizados SLA" paso a "Cierres de incidentes masivos" y el
// signo de la resta de la tarjeta a "menos").
function conNombresNuevos(s) {
  return s.split('Volumen - Automatizado').join('Volumen menos Cierres de incidentes masivos')
    .split('} − ${FMT(auto').join('} menos ${FMT(auto')
    .split('${FMT(vol)} − ${FMT(auto)}').join('${FMT(vol)} menos ${FMT(auto)}')
    .split('${FMT(vol)} - ${FMT(auto)} = ').join('${FMT(vol)} menos ${FMT(auto)} = ')
    .split('Automatizados SLA').join('Cierres de incidentes masivos')
    .split('tickets resueltos por bot ').join('cierres de incidentes masivos ')
    .split('Los automatizados SLA no').join('Los cierres de incidentes masivos no');
}
var fuente = limpiar(fs.readFileSync(path.join(raiz, 'experiencia', 'experiencia.js'), 'utf8'));
var html = limpiar(fs.readFileSync(path.join(raiz, 'experiencia', 'experiencia.html'), 'utf8'));
var FUENTE = fuente;   // la de arnes() si no se le pasa otra

// La Paleta real del tablero (assets/js/paleta.js), como la carga la pagina.
var PALETA = (function () {
  var ventana = {};
  (new Function('window', fs.readFileSync(path.join(raiz, 'assets', 'js', 'paleta.js'), 'utf8')))(ventana);
  return ventana.Paleta;
})();

var fallos = 0;
function Check(caso, esperado, obtenido) {
  var ok = JSON.stringify(esperado) === JSON.stringify(obtenido);
  if (!ok) fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '  esperado=' + JSON.stringify(esperado) +
    '  obtenido=' + JSON.stringify(obtenido)));
}

// Funcion completa por llaves balanceadas (sirve tambien para las de una linea).
function recortar(src, nombre) {
  var ini = src.indexOf('\nfunction ' + nombre + '(');
  if (ini < 0) throw new Error(nombre + ' no esta en experiencia.js');
  var i = src.indexOf('{', ini), n = 0;
  for (; i < src.length; i++) {
    if (src[i] === '{') n++;
    else if (src[i] === '}' && --n === 0) break;
  }
  return src.slice(ini, i + 1) + '\n';
}
function bloque(src, a, b) {
  var i = src.indexOf(a), j = src.indexOf(b);
  if (i < 0 || j < 0) throw new Error('bloque ' + a + ' no esta en experiencia.js');
  return src.slice(i, j);
}

// ---- R / V) funciones puras --------------------------------------------
var puras = new Function(bloque(fuente, '/* === AUTOMATIZADOS SLA (inicio) === */', '/* === AUTOMATIZADOS SLA (fin) === */') +
  '\nreturn {rango: rangoAutomatizados, total: rangoTotalAutomatizados, valores: valoresAutomatizados};')();

var HOY = '2026-10-23';
Check('R1 SLOT 0 = hoy-29 .. hoy (acaba hoy)', { inicio: '2026-09-24', fin: '2026-10-23' },
  puras.rango('slot', 0, HOY));
Check('R2 SLOT 1 = hoy-59 .. hoy-30', { inicio: '2026-08-25', fin: '2026-09-23' }, puras.rango('slot', 1, HOY));
// MIN/MAX de FechaRegistro por Slot en dbo.vw_TicketsSlotsBase, VM, 2026-10-23.
var VM = [['2026-09-24', '2026-10-23'], ['2026-08-25', '2026-09-23'], ['2026-07-26', '2026-08-24'],
  ['2026-06-26', '2026-07-25'], ['2026-05-27', '2026-06-25'], ['2026-04-27', '2026-05-26'],
  ['2026-03-28', '2026-04-26'], ['2026-02-26', '2026-03-27'], ['2026-01-27', '2026-02-25'],
  ['2025-12-28', '2026-01-26']];
Check('R2 los diez SLOTs = los de la VM', VM,
  VM.map(function (_, k) { var r = puras.rango('slot', k, HOY); return [r.inicio, r.fin]; }));
Check('R3 acepta la fecha con hora', puras.rango('slot', 0, HOY), puras.rango('slot', 0, HOY + 'T10:00:00'));
function diaNum(iso) { var t = iso.split('-'); return Date.UTC(+t[0], +t[1] - 1, +t[2]) / 86400000; }
(function () {
  var contiguos = true, dias = 0, vistos = {};
  for (var k = 0; k <= 9; k++) {
    var r = puras.rango('slot', k, HOY);
    dias += diaNum(r.fin) - diaNum(r.inicio) + 1;
    for (var d = diaNum(r.inicio); d <= diaNum(r.fin); d++) {
      if (vistos[d]) contiguos = false;
      vistos[d] = true;
    }
    if (k > 0 && diaNum(r.fin) + 1 !== diaNum(puras.rango('slot', k - 1, HOY).inicio)) contiguos = false;
  }
  Check('R4 SLOTs 0..9 sin hueco ni solape (ningun dia dos veces)', true, contiguos);
  Check('R5 SLOTs 0..9 cubren 10 x 30 dias', 300, dias);
  Check('R5 cada SLOT mide 30 dias', [30, 30, 30, 30, 30, 30, 30, 30, 30, 30], VM.map(function (_, k) {
    var r = puras.rango('slot', k, HOY); return diaNum(r.fin) - diaNum(r.inicio) + 1; }));
  // SLOT 1 acaba el dia anterior al inicio del SLOT 0 (hoy-30), como en la VM.
  Check('R5 SLOT 1 acaba el dia antes de que empiece el SLOT 0', '2026-09-23', puras.rango('slot', 1, HOY).fin);
})();
Check('R6 mes: del 1 al ultimo dia', { inicio: '2026-10-01', fin: '2026-10-31' }, puras.rango('mes', 10, null, 2026));
Check('R7 febrero bisiesto', { inicio: '2028-02-01', fin: '2028-02-29' }, puras.rango('mes', 2, null, 2028));
Check('R8 diciembre', { inicio: '2026-12-01', fin: '2026-12-31' }, puras.rango('mes', 12, null, 2026));
Check('R9 invalidos dan null', [null, null, null, null, null],
  [puras.rango('mes', 0, null, 2026), puras.rango('mes', 13, null, 2026), puras.rango('mes', 5, null, undefined),
   puras.rango('slot', 0, undefined), puras.rango('slot', -1, HOY)]);

Check('R10 rango total SLOT 0..9 = inicio del SLOT 9 .. fin del SLOT 0', { inicio: '2025-12-28', fin: '2026-10-23' },
  puras.total('slot', [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], HOY));
Check('R10 rango total de meses = dia 1 del primero .. ultimo dia del ultimo', { inicio: '2026-01-01', fin: '2026-10-31' },
  puras.total('mes', [10, 1, 5], null, 2026));
Check('R10 sin periodos o con uno invalido: null', [null, null, null],
  [puras.total('slot', [], HOY), puras.total('slot', [0, -1], HOY), puras.total('mes', [1], null, undefined)]);

// Respuesta de experiencia_automatizados.ashx: totales por periodo y filas
// de dueños (la de null es la de los tickets sin categoria o sin dueño).
var RESP_V = {
  periodos: [{ periodo: 0, automatizados: 10, resueltos: 90 }, { periodo: 1, automatizados: 0, resueltos: 40 },
             { periodo: 2, automatizados: 7, resueltos: 30 }],
  duenos: [
    { periodo: 0, director: 'Dir A', po: 'PO X', manager: 'Mgr', so: 'SO X', automatizados: 6 },
    { periodo: 0, director: 'Dir B', po: 'PO Y', manager: 'Mgr', so: 'SO Y', automatizados: 3 },
    { periodo: 0, director: null, po: null, manager: null, so: null, automatizados: 1 },
    { periodo: 2, director: 'Dir A', po: 'PO X', manager: 'Mgr', so: 'SO X', automatizados: 7 },
    // Periodo que no viene en `periodos` (sin resueltos): no puede crear dato.
    { periodo: 5, director: 'Dir A', po: 'PO X', manager: 'Mgr', so: 'SO X', automatizados: 4 }]
};
function pasaV(f) { return function (o) { return (!f.dir || o.director === f.dir) && (!f.po || o.po === f.po) &&
  (!f.mgr || o.manager === f.mgr) && (!f.so || o.so === f.so); }; }
Check('V1 sin filtro: el total de cada periodo (= kpis.ashx), cero es cero', { 0: 10, 1: 0, 2: 7 }, puras.valores(RESP_V, null));
Check('V2 Director: solo sus filas', { 0: 6, 1: 0, 2: 7 }, puras.valores(RESP_V, pasaV({ dir: 'Dir A' })));
Check('V2 SO de otro dueño: sus filas, no las del primero', { 0: 3, 1: 0, 2: 0 }, puras.valores(RESP_V, pasaV({ so: 'SO Y' })));
Check('V2 Manager comun a los dos: los suma', { 0: 9, 1: 0, 2: 7 }, puras.valores(RESP_V, pasaV({ mgr: 'Mgr' })));
Check('V2 filtro combinado que nadie cumple: cero, no sin dato', { 0: 0, 1: 0, 2: 0 },
  puras.valores(RESP_V, pasaV({ dir: 'Dir A', po: 'PO Y' })));
Check('V3 sin dueño: en el total, en ningun filtro', [true, false],
  [puras.valores(RESP_V, null)[0] === 6 + 3 + 1, [pasaV({ dir: 'Dir A' }), pasaV({ dir: 'Dir B' }), pasaV({ mgr: 'Mgr' })]
    .some(function (p) { return p(RESP_V.duenos[2]); })]);
Check('V4 periodo sin resueltos: sin llave (sin dato), con o sin filtro', [false, false],
  ['5' in puras.valores(RESP_V, null), '5' in puras.valores(RESP_V, pasaV({ dir: 'Dir A' }))]);
Check('V5 sin respuesta o sin periodos: vacio', [{}, {}, {}],
  [puras.valores(null, null), puras.valores({}, pasaV({ dir: 'Dir A' })), puras.valores({ periodos: [] }, null)]);
Check('V6 total sin dato o invalido es null', { 0: null, 1: null }, puras.valores({ periodos: [
  { periodo: 0, automatizados: null }, { periodo: 1, automatizados: 'x' }] }, null));

// ---- arnes de pintado ---------------------------------------------------
var PAYLOAD = {
  slot_nums: [0, 1, 2], mes_nums: [8, 9, 10], meses: ['Ago', 'Sep', 'Oct'],
  // Sin dias_transcurridos_mes: ExperienciaQueries ya no lo publica (el
  // pronostico se retiro). Las versiones viejas comparadas abajo pintan
  // entonces los reales, igual que la de hoy.
  mes_actual: 10, anio: 2026,
  meta: { periodoInicio: '2026-09-23', periodoFin: HOY },
  categorias: [
    { categoria: 'A', nivel: 'C1', vol_slot: { 0: 10, 1: 20, 2: 30 }, vol_mes: { 8: 40, 9: 50, 10: 30 },
      vol_actual: 9000, vol_actual_mes: 4500, iniciativas: [], ini_total: 0, ret: 0,
      // Columnas [Incidencia] / [Peticion de Servicio] (ExperienciaQueries.VolTipo).
      vol_tipo: { inc: { slot: { 0: 6000, 1: 12, 2: 18 }, mes: { 8: 25, 9: 30, 10: 3000 } },
                  req: { slot: { 0: 2500, 1: 7, 2: 9 }, mes: { 8: 10, 9: 15, 10: 1200 } } } },
  ],
};

// Pronostico mensual (solo si la version lo trae).
function pronosticoDe(src) {
  var a = '/* === PRONOSTICO MES (inicio) === */', b = '/* === PRONOSTICO MES (fin) === */';
  if (src.indexOf(a) < 0) return '';
  return bloque(src, a, b) + recortar(src, 'pronosticoVista') +
    /const TAG_PRON=[^\n]*\n/.exec(src)[0].replace('const ', 'var ');
}

function arnes(opciones) {
  opciones = opciones || {};
  var fuente = opciones.fuente || FUENTE;
  // Version con experiencia_automatizados.ashx (estado {estado, datos}) o
  // anterior (una llamada a kpis.ashx por periodo, estado {estado, valores}).
  var nuevo = fuente.indexOf('\nfunction valoresAutomatizados(') >= 0;
  var codigo =
    'var fDir="", fPO="", fMgr="", fSO="", tipoRegistro="todos";\n' +
    'var modoTiempo="slot", chartEvol=null, errApi=' + (opciones.errApi ? 'new Error("x")' : 'undefined') + ';\n' +
    'var VERDE={pino:"#p",profundo:"#d",lima:"#l"}, AMBAR_SEM="#a", CIFRAS_EXTREMOS={}, CIFRAS_ENCIMA_BARRAS={};\n' +
    'var document={getElementById:function(id){return ELEMENTOS[id]||(ELEMENTOS[id]={style:{},innerHTML:""});}};\n' +
    'function FMT(n){return String(Math.round(n||0));}\n' +
    'var KPIS_SLA_URL="http://x/handlers/kpis.ashx", AUTOMATIZADOS_URL="http://x/handlers/experiencia_automatizados.ashx";\n' +
    'var REPINTADOS=[];\n' +
    'function aggCats(){return P.categorias;} function currentCats(){return P.categorias;}\n' +
    'function renderKPIs(){REPINTADOS.push("kpis:"+modoTiempo);}\n' +
    bloque(fuente, '/* === AUTOMATIZADOS SLA (inicio) === */', '/* === AUTOMATIZADOS SLA (fin) === */') +
    bloque(fuente, 'const automatizados = {};', '\nfunction periodosAutomatizados(').replace('const ', 'var ') +
    // pronosticoMes solo existe en las versiones viejas que se comparan;
    // el pronostico mensual nuevo y tarjetaVolumenActual, solo en la de hoy.
    pronosticoDe(fuente) +
    ['pasaFiltroGlobal', 'volSlotOMes', 'pronosticoMes', 'automatizadosDe', 'hayFiltrosAutomatizados', 'periodosAutomatizados', 'pedirAutomatizados',
     'tarjetaSinAutomatizar', 'tarjetaVolumenActual', 'volActualDe'].filter(function (n) {
       return (n !== 'pronosticoMes' && n !== 'tarjetaVolumenActual') || fuente.indexOf('\nfunction ' + n + '(') >= 0;
     }).map(function (n) { return recortar(fuente, n); }).join('') +
    bloque(fuente, 'const AYUDA_SIN_AUTOMATIZAR=', '\nfunction tarjetaSinAutomatizar(').replace('const ', 'var ') +
    // El selector de tipo de verdad: sustituye los campos de volumen.
    bloque(fuente, 'const TIPOS_REGISTRO=', '\n// Sin vol_tipo').replace(/const /g, 'var ') +
    ['camposVolumenTipo', 'aplicarTipoRegistro'].map(function (n) { return recortar(fuente, n); }).join('') +
    recortar(opciones.fuenteEvol || fuente, 'renderEvol') +
    // renderKPIs de verdad, con lo que no es de esta tarjeta de mentira.
    'var AGR=[], ESTADOS_ACTIVOS=[];\n' +
    // Sin SeleccionKpi: las tarjetas salen como antes del clic que filtra.
    'var seleccionKpi=null;\n' +
    'var Escape={attr:function(s){return String(s).replace(/&/g,"&amp;").replace(/"/g,"&quot;");}};\n' +
    'function PCT(n){return String(Math.round((n||0)*100))+"%";} function SEM(){return null;}\n' +
    'function volumenConIniciativa(){return 0;} function hojasSinIniciativa(){return [];} function volumenSinIniciativa(){return 0;}\n' +
    'function tarjetaEfectividad(){return {l:"Ef",v:"x",f:"",s:null};}\n' +
    // Tarjeta Soria: su propio handler, fuera de lo que mide esta prueba (SoriaExperienciaSmoke.js).
    'function tarjetaSoria(){return {l:"Soria",v:"x",f:"",s:null};}\n' +
    recortar(fuente, 'renderKPIs').replace('function renderKPIs(', 'function renderKPIsReal(') +
    '\nvar renderEvolReal=renderEvol; renderEvol=function(c){REPINTADOS.push("evol:"+modoTiempo); renderEvolReal(c);};' +
    '\nreturn {' +
    ' modo: function (m) { modoTiempo = m; },' +
    ' filtrar: function (d, p, m, s, t) { fDir = d || ""; fPO = p || ""; fMgr = m || ""; fSO = s || ""; aplicarTipoRegistro(t || "todos"); },' +
    // Lo que hace el boton de tipo antes de renderAll (que vuelve a pedir).
    ' tipo: function (t) { aplicarTipoRegistro(t); },' +
    ' filtros: function () { return {dir: fDir, po: fPO, mgr: fMgr, so: fSO, modo: modoTiempo, tipo: tipoRegistro}; },' +
    // estado(m, {estado, valores[, duenos]}): en la version nueva los valores
    // pasan a la forma de la respuesta del handler (null = periodo sin dato).
    ' estado: function (m, e) { if (e === undefined) { delete automatizados[m]; return; }' +
    (nuevo ? ' automatizados[m] = {estado: e.estado, datos: e.datos || (e.estado === "listo" ? aDatos(e.valores, e.duenos) : null)};'
           : ' automatizados[m] = e;') + ' },' +
    ' leer: function (m) { var a = automatizados[m]; return ' +
    (nuevo ? 'a && {estado: a.estado, valores: valoresAutomatizados(a.datos, null)}' : 'a') + '; },' +
    ' pedir: function (m) { pedirAutomatizados(m); },' +
    ' tarjeta: function (vol) { return tarjetaSinAutomatizar(vol === undefined ? 100 : vol); },' +
    // Sin la tarjeta Soria (la ultima): las comparaciones con versiones
    // anteriores son de las tarjetas que existian entonces.
    ' kpis: function () { renderKPIsReal(P.categorias); return ELEMENTOS["kpis-exp"].innerHTML' +
    '.replace(/<div class="kpi[^"]*"><div class="lbl">Soria<\\/div>[\\s\\S]*$/, ""); },' +
    ' repintados: REPINTADOS,' +
    ' evol: function () { CHARTS.length = 0; renderEvolReal(P.categorias); return CHARTS[0]; } };';
  var CHARTS = [];
  function Chart(ctx, cfg) { CHARTS.push(cfg); this.destroy = function () {}; }
  var ELEMENTOS = {};
  var A = new Function('ELEMENTOS', 'P', 'Chart', 'CHARTS', 'traer', 'console', 'Paleta', 'aDatos', codigo)(
    ELEMENTOS, JSON.parse(JSON.stringify(opciones.payload || PAYLOAD)), Chart, CHARTS, opciones.traer || function () {
      return Promise.reject(new Error('sin traer'));
    }, { warn: function () {} }, PALETA, aDatos);
  A.elementos = ELEMENTOS;
  return A;
}

// {periodo: n|null} -> respuesta de experiencia_automatizados.ashx.
function aDatos(valores, duenos) {
  var periodos = [];
  Object.keys(valores || {}).forEach(function (k) {
    if (valores[k] != null) periodos.push({ periodo: Number(k), automatizados: valores[k], resueltos: 1 });
  });
  return { periodos: periodos, duenos: duenos || [] };
}

// Las versiones con pronostico daban radio y color de punto por punto (para
// distinguir el del mes en curso); la de hoy, un solo valor. Sin pronostico
// un arreglo con todos sus valores iguales es ese mismo valor.
var PUNTOS = ['pointRadius', 'pointHoverRadius', 'pointBackgroundColor'];
function sinFunciones(o) {
  return JSON.parse(JSON.stringify(o), function (k, v) {
    if (PUNTOS.indexOf(k) >= 0 && Array.isArray(v) && v.length &&
        v.every(function (x) { return x === v[0]; })) return v[0];
    return v;
  });
}

// ---- G) grafica ---------------------------------------------------------
var A = arnes();
var antes = A.evol();
Check('G1 sin respuesta: una sola serie (la de siempre)', 1, antes.data.datasets.length);
Check('G1 sin respuesta: eje x sin offset', false, antes.options.scales.x.offset);
Check('G1 linea SLOT antiguo -> reciente', [30, 20, 10], antes.data.datasets[0].data);

A.estado('slot', { estado: 'listo', valores: { 0: 3, 1: 0, 2: null } });
var con = A.evol();
Check('G2 con barras la linea es identica', sinFunciones(antes.data.datasets[0]), sinFunciones(con.data.datasets[0]));
Check('G2 etiquetas identicas', antes.data.labels, con.data.labels);
Check('G3 barras en los mismos SLOTs y orden; cero es cero, sin dato es hueco', [null, 0, 3], con.data.datasets[1].data);
Check('G3 serie de barras por detras de la linea', ['bar', 1], [con.data.datasets[1].type, con.data.datasets[1].order]);
// Mismo azul que las barras de Call Center: AZUL = Paleta.porIndice(0) en
// dashboard.js, que es Paleta.AZUL_SERIE = #2563eb (assets/js/paleta.js).
Check('G9 Call Center pinta sus barras con Paleta.porIndice(0) = #2563eb', [true, '#2563eb', '#2563eb'],
  [/const AZUL = Paleta\.porIndice\(0\)/.test(fs.readFileSync(path.join(raiz, 'dashboard.js'), 'utf8')),
   PALETA.porIndice(0), PALETA.AZUL_SERIE]);
Check('G9 barras Cierres de incidentes masivos en #2563eb, sin borde de otro color', ['#2563eb', undefined],
  [con.data.datasets[1].backgroundColor, con.data.datasets[1].borderColor]);
Check('G9 la muestra de la leyenda es el mismo azul', true, /<i style="background:#2563eb"><\/i>Cierres de incidentes masivos/.test(A.elementos.legendEvol.innerHTML));
Check('G9 la linea conserva sus colores', ['#p', 'rgba(47,143,107,.14)'], [con.data.datasets[0].borderColor, con.data.datasets[0].backgroundColor]);
Check('G4 tooltip linea sin cambio', 'Volumen: 20',
  con.options.plugins.tooltip.callbacks.label({ datasetIndex: 0, dataIndex: 1, raw: 20 }));
Check('G4 tooltip barra / hueco', ['Cierres de incidentes masivos: 0', 'Cierres de incidentes masivos: sin dato'],
  [con.options.plugins.tooltip.callbacks.label({ datasetIndex: 1, dataIndex: 1, raw: 0 }),
   con.options.plugins.tooltip.callbacks.label({ datasetIndex: 1, dataIndex: 0, raw: null })]);
Check('G5 leyenda con las dos series', true,
  /Volumen total[\s\S]*Cierres de incidentes masivos/.test(A.elementos.legendEvol.innerHTML));
Check('G5 el HTML trae el contenedor de la leyenda', true, html.indexOf('id="legendEvol"') >= 0);

A.modo('mes');
var mesAntes = A.evol();
A.estado('mes', { estado: 'listo', valores: { 8: 12, 9: 0, 10: 6 } });
var mes = A.evol();
Check('G6 Mes: linea identica con y sin barras', sinFunciones(mesAntes.data.datasets[0]), sinFunciones(mes.data.datasets[0]));
Check('G6 Mes: mes en curso con el real, sin pronostico', [12, 0, 6], mes.data.datasets[1].data);
Check('G6 Mes: tooltip del mes en curso sin pronostico', ['Cierres de incidentes masivos: 6', 'Volumen: 30'],
  [mes.options.plugins.tooltip.callbacks.label({ datasetIndex: 1, dataIndex: 2, raw: 6 }),
   mes.options.plugins.tooltip.callbacks.label({ datasetIndex: 0, dataIndex: 2, raw: 30 })]);
Check('G6 Mes: la linea del mes en curso es el real y sin punto distinto', [[40, 50, 30], 3, '#d'],
  [mes.data.datasets[0].data, mes.data.datasets[0].pointRadius, mes.data.datasets[0].pointBackgroundColor]);
A.estado('mes', { estado: 'error', valores: {} });
Check('G7 error: sin barras y la leyenda lo dice', [1, true],
  [A.evol().data.datasets.length, /error al consultar SLA/.test(A.elementos.legendEvol.innerHTML)]);
A.estado('mes', { estado: 'respaldo', valores: {} });
Check('G8 respaldo: sin barras y la leyenda lo dice (no como error)', [1, true, false],
  [A.evol().data.datasets.length, /respaldo: SLA no disponible/.test(A.elementos.legendEvol.innerHTML),
   /error/.test(A.elementos.legendEvol.innerHTML)]);

// ---- M) filtros ---------------------------------------------------------
// Filas de dueños de la respuesta (SLOT 0: 2 + 1 = 3; SLOT 2: 4 + 1 sin
// dueño = 5). Un ticket esta en una sola fila.
var DUENOS_M = [
  { periodo: 0, director: 'Dir A', po: 'PO X', manager: 'Mgr', so: 'SO X', automatizados: 2 },
  { periodo: 0, director: 'Dir B', po: 'PO Y', manager: 'Mgr 2', so: 'SO Y', automatizados: 1 },
  { periodo: 2, director: 'Dir A', po: 'PO X', manager: 'Mgr', so: 'SO X', automatizados: 4 },
  { periodo: 2, director: null, po: null, manager: null, so: null, automatizados: 1 }];
var M = arnes();
var mBase = M.evol();
M.estado('slot', { estado: 'listo', valores: { 0: 3, 1: 0, 2: 5 }, duenos: DUENOS_M });
function conFiltro(d, p, m, s, t) {
  M.filtrar(d, p, m, s, t);
  var g = M.evol();
  return { series: g.data.datasets.length, linea: sinFunciones(g.data.datasets[0]), offset: g.options.scales.x.offset,
    barras: g.data.datasets[1] ? g.data.datasets[1].data : null,
    leyenda: M.elementos.legendEvol.innerHTML, tarjeta: M.tarjeta(9000) };
}
var libre = conFiltro();
Check('M0 sin filtros: barras con el total (antiguo -> reciente)', [2, [5, 0, 3]], [libre.series, libre.barras]);
Check('M0 sin filtros: resta el total (9000 - 3)', '8997', libre.tarjeta.v);
var DEL_FILTRO = 'Cierres de incidentes masivos (resueltos, dueños del filtro)';
[['M1 Director', ['Dir A'], [4, 0, 2], '8998'],
 ['M1 PO', ['', 'PO Y'], [0, 0, 1], '8999'],
 ['M1 Manager', ['', '', 'Mgr'], [4, 0, 2], '8998'],
 ['M1 SO', ['', '', '', 'SO Y'], [0, 0, 1], '8999'],
 ['M1 Director + PO de otro Director', ['Dir A', 'PO Y'], [0, 0, 0], '9000'],
 ['M1 SO sin automatizados', ['', '', '', 'SO Z'], [0, 0, 0], '9000'],
 ['M1 los cuatro a la vez', ['Dir A', 'PO X', 'Mgr', 'SO X'], [4, 0, 2], '8998']].forEach(function (c) {
  var r = conFiltro.apply(null, c[1]);
  Check(c[0] + ': barras solo de esos dueños y la leyenda lo dice', [2, c[2], true, true],
    [r.series, r.barras, r.leyenda.indexOf(DEL_FILTRO) >= 0, r.offset]);
  Check(c[0] + ': la linea es identica a la de sin dueños', sinFunciones(mBase.data.datasets[0]), r.linea);
  Check(c[0] + ': la tarjeta resta solo lo de esos dueños, nunca N/D', ['Volumen menos Cierres de incidentes masivos', c[3]],
    [r.tarjeta.l, r.tarjeta.v]);
  Check(c[0] + ': el pie da los dos terminos', true,
    r.tarjeta.f === '9000 menos ' + (9000 - Number(c[3])) + ' Cierres de incidentes masivos');
});
(function () {
  var a = conFiltro('Dir A').barras, b = conFiltro('Dir B').barras, t = conFiltro().barras;
  Check('M2 sin doble cuenta: Dir A + Dir B + sin dueño = total en cada periodo', t,
    a.map(function (v, i) { return v + b[i] + (i === 0 ? 1 : 0); }));
})();
var vuelta = conFiltro();
Check('M3 quitar los filtros pinta lo mismo que antes de filtrar', sinFunciones(libre), sinFunciones(vuelta));
Check('M3 quitar los filtros restaura leyenda global y resta', [true, '8997'],
  [/Cierres de incidentes masivos \(resueltos, global\)/.test(vuelta.leyenda), vuelta.tarjeta.v]);
M.modo('mes');
M.estado('mes', { estado: 'listo', valores: { 8: 1, 9: 2, 10: 3 },
  duenos: [{ periodo: 10, director: 'Dir A', po: 'PO X', manager: 'Mgr', so: 'SO X', automatizados: 2 }] });
Check('M4 Mes con Director: el mes en curso con el real de lo suyo', [0, 0, 2],
  conFiltro('Dir A').barras);
Check('M4 Mes con Director: tarjeta = 4500 - 2 reales', '4498',
  (M.filtrar('Dir A'), M.tarjeta(4500).v));
conFiltro();
M.modo('slot');
M.estado('slot', { estado: 'listo', valores: { 0: null, 1: 0, 2: 5 }, duenos: DUENOS_M });
Check('M5 periodo sin dato con filtro: N/D de sin dato (no de filtro)', ['N/D', 'SLA sin dato en el periodo'],
  [conFiltro('Dir A').tarjeta.v, conFiltro('Dir A').tarjeta.f]);
M.estado('slot', { estado: 'listo', valores: { 0: 0, 1: 0, 2: 0 } });
Check('M5 automatizados en cero, con o sin filtro: el volumen tal cual', ['9000', '9000'],
  [conFiltro('Dir A').tarjeta.v, conFiltro().tarjeta.v]);
M.estado('slot', { estado: 'listo', valores: { 0: 3, 1: 0, 2: 5 }, duenos: DUENOS_M });
M.estado('slot:inc', { estado: 'listo', valores: { 0: 4, 1: 0, 2: 2 }, duenos: [
  { periodo: 0, director: 'Dir A', po: 'PO X', manager: 'Mgr', so: 'SO X', automatizados: 3 },
  { periodo: 0, director: 'Dir B', po: 'PO Y', manager: 'Mgr 2', so: 'SO Y', automatizados: 1 },
  { periodo: 2, director: 'Dir A', po: 'PO X', manager: 'Mgr', so: 'SO X', automatizados: 2 }] });
var soloTipo = conFiltro('', '', '', '', 'inc');
Check('M6 el tipo solo no es filtro de dueño: total del tipo, leyenda global', [[2, 0, 4], '8996', true],
  [soloTipo.barras, soloTipo.tarjeta.v, /resueltos, global · Incidentes/.test(soloTipo.leyenda)]);
var dirTipo = conFiltro('Dir A', '', '', '', 'inc');
Check('M6 Director + Incidentes: los de ese dueño y ese tipo', [[2, 0, 3], '8997', true],
  [dirTipo.barras, dirTipo.tarjeta.v, /dueños del filtro · Incidentes/.test(dirTipo.leyenda)]);
conFiltro();

// ---- S) regresion Campa: SorIA en los DOS terminos ----------------------
// Tickets de mentira con las cifras de la VM (2026-10-30, SLOT 0, Manager
// Jesus Campa Morones): volumen 441 SorIA + 226 sin SorIA; automatizados 228
// 'SorIA Peticiones' (SO Laura) + 7 + 1. Volumen y respuesta del handler se
// arman con o sin SorIA; la tarjeta usa el aggCats real.
(function () {
  var CAMPA = 'Jesus Campa Morones', OTRO = 'Otro Manager';
  var CATS = {
    '/Soria/Punto de Venta': { director: 'Christian Israel Garcia Oseguera', po: 'Aaron Isui Estrada Morales',
      so: 'Laura Gabriela Angeles Reynoso', manager: CAMPA },
    '/S-Ops/X': { director: 'Eduardo Andres Ortiz Lopez', po: CAMPA, so: 'Reiner Vargas Jardines', manager: CAMPA },
    '/S-Ops/Y': { director: 'Eduardo Andres Ortiz Lopez', po: CAMPA, so: 'Edgar Ramos Davalos', manager: CAMPA },
    '/Otra/Z': { director: 'Dir Otro', po: 'PO Otro', so: 'SO Otro', manager: OTRO } };
  function lote(cat, tipo, n) { var a = []; for (var i = 0; i < n; i++) a.push({ cat: cat, tipo: tipo }); return a; }
  // Registrados en el SLOT 0.
  var registrados = [].concat(lote('/Soria/Punto de Venta', 'SorIA Peticiones', 441),
    lote('/Soria/Punto de Venta', 'Petición de Servicio', 18), lote('/S-Ops/X', 'Incidencia', 208),
    lote('/Otra/Z', 'Incidencia', 300), lote('/Otra/Z', 'SorIA Incidentes', 50));
  // Resueltos por bot en el SLOT 0.
  var bot = [].concat(lote('/Soria/Punto de Venta', 'SorIA Peticiones', 228), lote('/S-Ops/X', 'Petición de Servicio', 7),
    lote('/S-Ops/Y', 'Incidencia', 1), lote('/Otra/Z', 'SorIA Incidentes', 40), lote('/Otra/Z', 'Incidencia', 12));
  function esSorIA(t) { return t.tipo === 'SorIA Incidentes' || t.tipo === 'SorIA Peticiones'; }
  function payloadCon(conSorIA) {
    var categorias = Object.keys(CATS).map(function (k) {
      var v = registrados.filter(function (t) { return t.cat === k && (conSorIA || !esSorIA(t)); }).length;
      return Object.assign({ categoria: k, nivel: 'C2', vol_actual: v, vol_slot: { 0: v } }, CATS[k]);
    });
    return Object.assign({}, PAYLOAD, { categorias: categorias });
  }
  // experiencia_automatizados.ashx: total del periodo y filas por dueños.
  function respuesta(conSorIA) {
    var porDueno = {};
    var usados = bot.filter(function (t) { return conSorIA || !esSorIA(t); });
    usados.forEach(function (t) {
      var d = CATS[t.cat], k = [d.director, d.po, d.manager, d.so].join('|');
      porDueno[k] = porDueno[k] || { periodo: 0, director: d.director, po: d.po, manager: d.manager, so: d.so, automatizados: 0 };
      porDueno[k].automatizados++;
    });
    return { periodos: [{ periodo: 0, automatizados: usados.length, resueltos: usados.length + 100 }],
      duenos: Object.keys(porDueno).map(function (k) { return porDueno[k]; }) };
  }
  // El volumen de la tarjeta, con el aggCats / currentCats / pasaFiltroGlobal de verdad.
  var volumenDe = new Function('P', 'fDir', 'fPO', 'fMgr', 'fSO', 'var modoTiempo="slot";' +
    ['pasaFiltroGlobal', 'currentCats', 'aggCats', 'volActualDe'].map(function (n) { return recortar(fuente, n); }).join('') +
    'return aggCats().reduce(function (s, c) { return s + volActualDe(c); }, 0);');
  function tarjetaCon(volConSorIA, autConSorIA, mgr, so) {
    var payload = payloadCon(volConSorIA);
    var A = arnes({ payload: payload });
    A.estado('slot', { estado: 'listo', datos: respuesta(autConSorIA) });
    A.filtrar('', '', mgr || '', so || '');
    return A.tarjeta(volumenDe(payload, '', '', mgr || '', so || ''));
  }
  Check('S1 Campa: volumen con SorIA = 441 + 18 + 208; sin SorIA = 226', [667, 226],
    [volumenDe(payloadCon(true), '', '', CAMPA, ''), volumenDe(payloadCon(false), '', '', CAMPA, '')]);
  Check('S1 Campa: automatizados con SorIA = 236 (228 SorIA)', [236, 228],
    [respuesta(true).duenos.filter(function (d) { return d.manager === CAMPA; })
      .reduce(function (s, d) { return s + d.automatizados; }, 0),
     bot.filter(function (t) { return CATS[t.cat].manager === CAMPA && esSorIA(t); }).length]);
  var mezcla = tarjetaCon(false, true, CAMPA), ahora = tarjetaCon(true, true, CAMPA);
  Check('S2 Campa con poblaciones distintas: 226 - 236 = -10 (la falla)', '-10', mezcla.v);
  Check('S2 Campa con SorIA en los dos terminos: 667 - 236 = 431', ['431', '667 menos 236 Cierres de incidentes masivos'], [ahora.v, ahora.f]);
  Check('S3 sin filtros: (667 + 350) - (236 + 52) = 729', '729', tarjetaCon(true, true).v);
  Check('S3 otro Manager: 350 - 52 = 298 (sus SorIA en los dos lados)', '298', tarjetaCon(true, true, OTRO).v);
  Check('S4 SO Laura (casi todo SorIA): 459 - 228 = 231', '231',
    tarjetaCon(true, true, '', 'Laura Gabriela Angeles Reynoso').v);
})();

// ---- K) tarjeta ---------------------------------------------------------
var K = arnes();
var AYUDA = 'Aproximación: tickets registrados en el periodo menos cierres de incidentes masivos en el mismo periodo. ' +
  'Los cierres de incidentes masivos no necesariamente son un subconjunto del volumen registrado.';
// El aviso va en el title del rotulo, nunca como texto en el pie.
function sinAvisoEnPie(t) { return !/Aprox|subconjunto/i.test(t.f); }
Check('K1 sin pedir / cargando: no resta', ['…', '…'], [K.tarjeta(9000).v,
  (K.estado('slot', { estado: 'cargando', valores: {} }), K.tarjeta(9000).v)]);
K.estado('slot', { estado: 'error', valores: {} });
Check('K2 error: dice el error, no resta ni da N/D', ['—', 'Error al consultar SLA'],
  [K.tarjeta(9000).v, K.tarjeta(9000).f]);
K.estado('slot', { estado: 'respaldo', valores: {} });
Check('K2 respaldo: distinto del error, no resta', ['—', 'Respaldo: SLA no disponible'],
  [K.tarjeta(9000).v, K.tarjeta(9000).f]);
K.estado('slot', { estado: 'listo', valores: { 0: null } });
Check('K3 automatizados sin dato = N/D, no resta', ['N/D', 'SLA sin dato en el periodo'],
  [K.tarjeta(9000).v, K.tarjeta(9000).f]);
K.estado('slot', { estado: 'listo', valores: { 0: 0 } });
Check('K4 automatizados en cero: 9000 - 0 = 9000', '9000', K.tarjeta(9000).v);
K.estado('slot', { estado: 'listo', valores: { 0: 1500, 1: 99 } });
var k5 = K.tarjeta(9000);
Check('K5 9000 - 1500 = 7500 con el SLOT 0', ['Volumen menos Cierres de incidentes masivos', '7500'], [k5.l, k5.v]);
Check('K5 el pie da solo los dos terminos; el aviso va en el tooltip', ['9000 menos 1500 Cierres de incidentes masivos', AYUDA],
  [k5.f, k5.t]);
Check('K5 el tooltip va en todos los estados y nunca en el pie', [true, true],
  (function () {
    var vistos = [];
    [{ estado: 'listo', valores: { 0: 0 } }, { estado: 'listo', valores: { 0: null } }, { estado: 'error', valores: {} },
     { estado: 'respaldo', valores: {} }, { estado: 'cargando', valores: {} }].forEach(function (e) {
      K.estado('slot', e); vistos.push(K.tarjeta(9000)); vistos.push(K.tarjeta(0));
    });
    return [vistos.every(function (t) { return t.t === AYUDA; }), vistos.every(sinAvisoEnPie)];
  })());
K.estado('slot', { estado: 'listo', valores: { 0: 1500, 1: 99 } });
Check('K5 volumen en cero tambien resta', '-1500', K.tarjeta(0).v);
var kn = K.tarjeta(1000);
Check('K7 negativo: con signo, sin recortar a cero, y avisado', ['-500', true],
  [kn.v, /^Negativo: los valores pueden no ser directamente comparables · /.test(kn.f)]);
K.modo('mes');
K.estado('mes', { estado: 'listo', valores: { 9: 7000, 10: 750 } });
// Sin fecha de corte en el payload no hay pronostico: la cifra es la resta
// real y el pie, "Volumen Real - Automatizados SLA = diferencia".
var kp = K.tarjeta(4500);
Check('K6 Mes sin fecha de corte: la resta real, sin rotulo de pronostico', ['3750', 'Volumen Real: 4500 menos 750 = 3750', 'Volumen menos Cierres de incidentes masivos'],
  [kp.v, kp.f, kp.l]);
Check('K6 Mes: tooltip, sin aviso en el pie', [AYUDA, true], [kp.t, sinAvisoEnPie(kp)]);
Check('K7 negativo: tooltip y su aviso de siempre en el pie', [AYUDA, true], [kn.t, sinAvisoEnPie(kn)]);
Check('K6 Mes: los reales del mes en curso (no del mes 9)', '3750', K.tarjeta(4500).v);

// ---- H) Volumen Actual, la linea y la tarjeta en renderKPIs ---------------
// Linea base fija: el experiencia.js de antes de esta tarjeta. Con HEAD la
// comparacion dejaria de servir en cuanto la tarjeta se commiteara.
var BASE = 'fc83739';
(function () {
  var head;
  try {
    head = limpiar(cp.execSync('git show ' + BASE + ':experiencia/experiencia.js',
      { cwd: raiz, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }));
  } catch (err) { console.log('SKIP  H sin git o sin ' + BASE + ': no se compara la linea base'); return; }
  ['slot', 'mes'].forEach(function (m) {
    var a = arnes(), h = arnes({ fuenteEvol: head });
    var valores = m === 'mes' ? { 8: 1, 9: 2, 10: 3 } : { 0: 1, 1: 2, 2: 3 };
    a.modo(m); h.modo(m);
    a.estado(m, { estado: 'listo', valores: valores });
    Check('H1 ' + m + ': linea identica a la de BASE con las barras puestas',
      sinFunciones(h.evol().data.datasets[0]), sinFunciones(a.evol().data.datasets[0]));
  });
  var kh = recortar(head, 'renderKPIs'), kw = recortar(fuente, 'renderKPIs');
  // Lo unico distinto: la tarjeta nueva, el title opcional del rotulo
  // (solo lo pinta la tarjeta que lo trae) y el clic que filtra de las dos
  // tarjetas con panel (k y SeleccionKpi; sin el, la plantilla de antes).
  var PLANTILLA_CLIC = "  const sel=seleccionKpi;\n" +
    "  document.getElementById('kpis-exp').innerHTML=cards.map(c=>{\n" +
    "    const filtra=!!(c.k && sel);\n" +
    "    return `<div class=\"kpi ${c.s?('s'+c.s):''}${filtra?sel.clases(c.k):''}\"><div class=\"lbl\">${c.l}</div>\n" +
    "     <div class=\"val\">${c.v}</div><div class=\"foot\">${c.f}</div>${filtra?sel.boton(c.k, c.l+': '+c.v):''}</div>`;\n" +
    "  }).join('');\n";
  var PLANTILLA_BASE = "  document.getElementById('kpis-exp').innerHTML=cards.map(c=>\n" +
    "    `<div class=\"kpi ${c.s?('s'+c.s):''}\"><div class=\"lbl\">${c.l}</div>\n" +
    "     <div class=\"val\">${c.v}</div><div class=\"foot\">${c.f}</div></div>`).join('');\n";
  // Volumen Actual de BASE (pronostico de 30 dias fijos) pasa a su propia
  // funcion, tarjetaVolumenActual (pronostico por dias reales del mes; ver
  // P*). Es lo unico que cambia de el en renderKPIs.
  var VOL_PRONOSTICO = "  const esPron = modoTiempo==='mes' && !!P.dias_transcurridos_mes;\n" +
    "  const volMostrado = esPron ? pronosticoMes(vol) : vol;\n" +
    "  const etiquetaVol = (modoTiempo==='mes' ? 'Volumen Actual (Mes Actual)' : 'Volumen Actual (0-30d)')\n" +
    "    + (esPron ? ' <span class=\"tag-pron\">Pronóstico</span>' : '');\n" +
    "  const cards=[\n" +
    "    {l:etiquetaVol,v:FMT(volMostrado),f:(function(){\n" +
    "        const totalGlobal=P.categorias.filter(c=>c.nivel==='C1').reduce((s,c)=>s+volActualDe(c),0);\n" +
    "        const pct=totalGlobal>0?vol/totalGlobal:0;\n" +
    "        const base=`${cats.length} categorías · ${PCT(pct)} del total`;\n" +
    "        return esPron ? base+` · Real a la fecha: ${FMT(vol)}` : base;\n";
  var VOL_FUNCION = "  const cards=[\n    tarjetaVolumenActual(vol, cats),\n";
  Check('H2 BASE trae el bloque de pronostico de 30 dias', true, kh.indexOf(VOL_PRONOSTICO + "      })(),s:null},\n") >= 0);
  Check('H2 renderKPIs = BASE salvo la tarjeta nueva, el title opcional, el clic y Volumen Actual en su funcion',
    kh.replace(VOL_PRONOSTICO + "      })(),s:null},\n", VOL_FUNCION), kw.replace('    tarjetaSinAutomatizar(vol),\n', '').replace('    tarjetaSoria(),\n', '')
      .replace('<div class="lbl"${c.t?` title="${Escape.attr(c.t)}"`:\'\'}>', '<div class="lbl">')
      .replace(",s:null,k:'sin'}", ',s:null}').replace(",s:null,k:'ven'}", ',s:null}')
      .replace(PLANTILLA_CLIC, PLANTILLA_BASE));
})();
var KP = arnes();
KP.estado('slot', { estado: 'listo', valores: { 0: 1500 } });
var html1 = KP.kpis();
var rotulos = (html1.match(/<div class="lbl"[^>]*>[^<]*/g) || []).map(function (x) { return x.replace(/<div class="lbl"[^>]*>/, ''); });
var titles = (html1.match(/<div class="lbl"[^>]*>/g) || []).map(function (x) { var m = / title="([^"]*)"/.exec(x); return m ? m[1] : null; });
Check('H5 el rotulo de Volumen menos Cierres de incidentes masivos lleva el tooltip; los demas, ninguno',
  [null, AYUDA, null, null, null, null, null], titles);
Check('H5 sin texto de aviso visible en la tarjeta', false, /Aprox|subconjunto/.test(html1.replace(/ title="[^"]*"/g, '')));
Check('H3 Volumen Actual primero y Volumen menos Cierres de incidentes masivos justo despues', ['Volumen Actual (0-30d)', 'Volumen menos Cierres de incidentes masivos'],
  rotulos.slice(0, 2));
Check('H3 una sola tarjeta nueva y sin la de conteo', [1, false, false],
  [rotulos.filter(function (r) { return r === 'Volumen menos Cierres de incidentes masivos'; }).length,
   /Tickets automatizados de SLA/.test(html1), /tarjetaAutomatizados|Tickets automatizados de SLA|'Volumen sin Automatizar'/.test(fuente)]);
var vals = (html1.match(/<div class="val">[^<]*/g) || []).map(function (x) { return x.replace('<div class="val">', ''); });
Check('H4 por renderKPIs: Volumen Actual 9000 y Volumen menos Cierres de incidentes masivos 7500', ['9000', '7500'], vals.slice(0, 2));

// ---- C) cifra encima de las barras ----------------------------------------
(function () {
  var fuenteBarras = { fuente: function (px) { return 'bold ' + px + 'px x'; }, TINTA_FUERA: '#191919',
    tintaSobre: function (hex) { return hex === '#2563eb' ? '#fff' : '#191919'; } };
  var FMTmx = function (n) { return Math.round(n || 0).toLocaleString('es-MX'); };
  var crear = new Function('Barras', recortar(fuente, 'etiquetasEncimaBarras') + '\nreturn etiquetasEncimaBarras;')(fuenteBarras);
  var plugin = crear(FMTmx);
  // Grafica de mentira: area 0..300 de alto; barras con base en 300.
  function pintar(barras, linea, datosLinea) {
    var hechos = [];
    var ctx = { save: function () {}, restore: function () {}, fillText: function (t, x, y) {
      hechos.push({ t: t, x: x, y: y, base: ctx.textBaseline, tinta: ctx.fillStyle }); } };
    var dsBar = { type: 'bar', data: barras.map(function (b) { return b.v; }), backgroundColor: '#2563eb' };
    var dsLin = { label: 'Volumen', data: datosLinea || linea.map(function () { return 1; }) };
    var metas = [
      { type: 'line', hidden: false, data: linea.map(function (y, i) { return { x: i * 50, y: y }; }) },
      { type: 'bar', hidden: false, data: barras.map(function (b, i) { return { x: i * 50, y: b.y, base: 300 }; }) }];
    plugin.afterDatasetsDraw({ ctx: ctx, chartArea: { top: 0, bottom: 300 }, config: { type: 'line' },
      data: { datasets: [dsLin, dsBar] }, getDatasetMeta: function (k) { return metas[k]; } });
    return hechos;
  }
  // Linea muy por encima de las barras (y=20), barras bajas.
  var r = pintar([{ v: 1500, y: 250 }, { v: 0, y: 300 }, { v: null, y: 300 }, { v: 12345, y: 200 }], [20, 20, 20, 20]);
  Check('C1 una cifra por barra con dato, encima y con miles; null sin cifra', [
    { t: '1,500', x: 0, y: 246, base: 'bottom', tinta: '#191919' },
    { t: '0', x: 50, y: 296, base: 'bottom', tinta: '#191919' },
    { t: '12,345', x: 150, y: 196, base: 'bottom', tinta: '#191919' }], r);
  Check('C2 el cero se pinta y el hueco no se vuelve cero', [true, false],
    [r.some(function (h) { return h.t === '0'; }), r.some(function (h) { return h.x === 100; })]);
  // La linea pasa justo donde iria la cifra (punto intermedio, y=240): adentro.
  var dentro = pintar([{ v: 10, y: 100 }, { v: 900, y: 250 }, { v: 10, y: 100 }], [20, 240, 20]);
  Check('C3 encima chocaria con un punto de la linea: va dentro de la barra, en blanco',
    { t: '900', x: 50, y: 254, base: 'top', tinta: '#fff' }, dentro[1]);
  // Barra corta y punto encima: ni arriba ni dentro cabe -> se omite.
  var omite = pintar([{ v: 10, y: 100 }, { v: 5, y: 292 }, { v: 10, y: 100 }], [20, 284, 20]);
  Check('C4 sin hueco arriba ni dentro: sin cifra (queda el tooltip)', false,
    omite.some(function (h) { return h.t === '5'; }));
  // Ultimo punto de la linea en y=60: su cifra ocupa hasta ~35px alrededor.
  // Encima de la barra (94..106) cae en esa franja; dentro (114..126), no.
  var ext = pintar([{ v: 10, y: 290 }, { v: 700, y: 110 }], [20, 60]);
  Check('C5 respeta la franja de la cifra del ultimo punto de la linea', { t: '700', base: 'top' },
    { t: ext[1].t, base: ext[1].base });
  // Con un punto intermedio a la misma altura (franja de 8px) si cabe encima.
  var med = pintar([{ v: 10, y: 290 }, { v: 700, y: 110 }, { v: 10, y: 290 }], [20, 60, 20]);
  Check('C5 un punto intermedio solo reserva su franja corta', 'bottom', med[1].base);
  // Barra que toca el techo del area: no se sale, va dentro.
  var techo = pintar([{ v: 99999, y: 5 }], [280]);
  Check('C6 sin salirse del area por arriba', { t: '99,999', base: 'top', tinta: '#fff' },
    { t: techo[0].t, base: techo[0].base, tinta: techo[0].tinta });
  Check('C7 la linea no recibe cifras de este plugin: solo las 3 barras con dato', 3, r.length);
  Check('C8 la grafica de Evolucion lleva el plugin junto a CIFRAS_EXTREMOS', true,
    /plugins:\[CIFRAS_EXTREMOS,CIFRAS_ENCIMA_BARRAS\]/.test(recortar(fuente, 'renderEvol')));
})();

// ---- T) tipo de registro ------------------------------------------------
// kpis.ashx de mentira: TicketsAutomatizados por tipo (?tipo, sin el = Todos)
// y por fecha_fin del periodo. null = el rango no tiene ni un resuelto de
// ese tipo (el SUM sobre cero filas de DashboardQueries.Kpis).
var SLA_TIPO = {
  todos: { '2026-10-23': 1500, '2026-09-23': 99, '2026-08-24': 0,
           '2026-08-31': 700, '2026-09-30': 800, '2026-10-31': 750 },
  inc:   { '2026-10-23': 1000, '2026-09-23': 40, '2026-08-24': 0,
           '2026-08-31': 300, '2026-09-30': 350, '2026-10-31': 400 },
  req:   { '2026-10-23': 0, '2026-09-23': 30, '2026-08-24': null,
           '2026-08-31': 100, '2026-09-30': 0, '2026-10-31': 0 },
};
// Filas de dueños del SLOT 0 por tipo (suman el total de SLA_TIPO); los
// demas periodos van enteros en la fila sin dueño.
var SLA_DUENOS = {
  todos: [{ director: 'Dir A', po: 'PO X', manager: 'Mgr', so: 'SO X', automatizados: 1000 },
          { director: 'Dir B', po: 'PO Y', manager: 'Mgr 2', so: 'SO Y', automatizados: 400 },
          { director: null, po: null, manager: null, so: null, automatizados: 100 }],
  inc:   [{ director: 'Dir A', po: 'PO X', manager: 'Mgr', so: 'SO X', automatizados: 700 },
          { director: 'Dir B', po: 'PO Y', manager: 'Mgr 2', so: 'SO Y', automatizados: 300 }],
  req:   [],
};
// Lo que contestaria cada handler con las mismas cifras de SLA_TIPO:
// kpis.ashx (version anterior, un rango) o experiencia_automatizados.ashx
// (todos los periodos del rango pedido, con sus filas de dueños).
function respuestaSla(u, datos) {
  var url = new URL(u), q = url.searchParams, t = q.get('tipo') || 'todos', tabla = datos[t] || {};
  if (/kpis\.ashx$/.test(url.pathname)) {
    var v = tabla[q.get('fecha_fin')];
    return { TicketsAutomatizados: v === undefined ? null : v };
  }
  var modo = q.get('modo'), periodos = [], duenos = [];
  (modo === 'mes' ? PAYLOAD.mes_nums : PAYLOAD.slot_nums).forEach(function (p) {
    var r = puras.rango(modo, p, HOY, PAYLOAD.anio);
    if (r.inicio < q.get('fecha_inicio') || r.fin > q.get('fecha_fin')) return;
    var v = tabla[r.fin];
    if (v === undefined || v === null) return;
    periodos.push({ periodo: p, automatizados: v, resueltos: v + 1 });
    if (modo === 'slot' && p === 0 && datos === SLA_TIPO)
      (SLA_DUENOS[t] || []).forEach(function (d) { duenos.push(Object.assign({ periodo: p }, d)); });
    else if (v > 0) duenos.push({ periodo: p, director: null, po: null, manager: null, so: null, automatizados: v });
  });
  return { modo: modo, fechaInicio: q.get('fecha_inicio'), fechaFin: q.get('fecha_fin'), periodos: periodos, duenos: duenos };
}
function servidorTipo(urls, datos, especial) {
  return function (u) {
    urls.push(u);
    var t = new URL(u).searchParams.get('tipo') || 'todos';
    if (especial && especial[t]) return especial[t](u);
    return Promise.resolve(respuestaSla(u, datos));
  };
}
function espera() { return new Promise(function (r) { setTimeout(r, 0); }); }
// Las tarjetas de renderKPIs, una por <div class="kpi">: rotulo, valor y pie.
function tarjetas(A) {
  return A.kpis().split('<div class="kpi').slice(1).map(function (h) {
    function de(c) { var m = new RegExp('<div class="' + c + '"[^>]*>([^<]*)').exec(h); return m ? m[1] : null; }
    return { l: de('lbl'), v: de('val'), f: de('foot'), html: h };
  });
}
function rangosDe(urls) {
  return urls.map(function (u) { var q = new URL(u).searchParams;
    return q.get('fecha_inicio') + '|' + q.get('fecha_fin') + '|' + (q.get('tipo') || 'todos'); });
}
// Un tablero en `modo` y `tipo`, ya con la respuesta de SLA pintada.
async function escenario(fuenteX, modo, tipo) {
  var urls = [];
  var A = arnes({ fuente: fuenteX, traer: servidorTipo(urls, SLA_TIPO) });
  A.modo(modo); A.tipo(tipo); A.pedir(modo);
  await espera();
  var g = A.evol();
  return { A: A, urls: urls, tarjetas: tarjetas(A), linea: sinFunciones(g.data.datasets[0]),
    barras: g.data.datasets[1] ? g.data.datasets[1].data : null, grafica: sinFunciones(g),
    leyenda: A.elementos.legendEvol.innerHTML };
}

// En Mes los pies de Volumen Actual y Volumen - Automatizado cambiaron a
// "Volumen Real: X" y "X - Y = Z" (pronostico mensual); sin fecha de corte en
// el payload la cifra sigue siendo la real, asi que contra las versiones
// viejas se comparan rotulo y cifra de esas dos y las demas completas.
var NOTA_MES = { slot: '', mes: ' (las dos de volumen: rotulo y cifra)' };
function comparables(modo, ts) {
  if (modo !== 'mes') return ts;
  return ts.map(function (t, i) { return i < 2 ? { l: t.l, v: t.v } : t; });
}
// ---- P) pronostico mensual (solo "Ver por" = Mes Calendario) -------------
// Pronostico = real / dias transcurridos * dias del mes (dias reales del mes
// y año del periodo; transcurridos hasta la fecha de corte,
// P.fecha_actualizacion). Cada tarjeta pronostica su propia metrica real;
// el pie de Volumen - Automatizado da la resta REAL.
async function pronosticoMensual() {
  var PM = new Function(bloque(FUENTE, '/* === PRONOSTICO MES (inicio) === */', '/* === PRONOSTICO MES (fin) === */') +
    '\nreturn {dias: diasDelMes, trans: diasTranscurridosMes, pron: pronosticoMensual};')();

  // P1-P4) dias de cada mes.
  Check('P1 mes de 28 dias: febrero 2026 (y 2100, no bisiesto)', [28, 28], [PM.dias(2026, 2), PM.dias(2100, 2)]);
  Check('P2 febrero bisiesto: 2028 y 2000 = 29', [29, 29], [PM.dias(2028, 2), PM.dias(2000, 2)]);
  Check('P3 meses de 30 dias', [30, 30, 30, 30], [4, 6, 9, 11].map(function (m) { return PM.dias(2026, m); }));
  Check('P4 meses de 31 dias', [31, 31, 31, 31, 31, 31, 31], [1, 3, 5, 7, 8, 10, 12].map(function (m) { return PM.dias(2026, m); }));
  Check('P1 febrero 2026 al dia 14: 1400 / 14 * 28 = 2800', 2800, PM.pron(1400, 2026, 2, '14/02/2026'));
  Check('P2 febrero 2028 al dia 14: 1400 / 14 * 29 = 2900', 2900, PM.pron(1400, 2028, 2, '14/02/2028'));
  Check('P3 abril al dia 10: 1000 / 10 * 30 = 3000', 3000, PM.pron(1000, 2026, 4, '10/04/2026'));
  Check('P4 octubre al dia 10: 1000 / 10 * 31 = 3100 (ya no * 30)', 3100, PM.pron(1000, 2026, 10, '10/10/2026'));

  // P5) mes en curso: dias transcurridos = dia de la fecha de corte.
  Check('P5 mes en curso: transcurridos = dia del corte', [3, 23, 31], [PM.trans(2026, 11, '03/11/2026'),
    PM.trans(2026, 10, '23/10/2026'), PM.trans(2026, 10, '31/10/2026')]);
  Check('P5 corte en ISO (aaaa-mm-dd) da lo mismo', PM.trans(2026, 11, '03/11/2026'), PM.trans(2026, 11, '2026-11-03T06:10:00'));
  Check('P5 redondeo Math.round: 768 / 3 * 30 = 7680; 100 / 7 * 31 = 443', [7680, 443],
    [PM.pron(768, 2026, 11, '03/11/2026'), PM.pron(100, 2026, 10, '07/10/2026')]);
  Check('P5 ultimo dia del mes: pronostico = real', 4500, PM.pron(4500, 2026, 10, '31/10/2026'));

  // P6) mes historico ya concluido: el mes completo, pronostico = real.
  Check('P6 mes historico: el mes completo', [30, 31, 29], [PM.trans(2026, 9, '03/11/2026'),
    PM.trans(2025, 12, '03/11/2026'), PM.trans(2028, 2, '01/03/2028')]);
  Check('P6 mes historico: pronostico = real', [5000, 777], [PM.pron(5000, 2026, 9, '03/11/2026'), PM.pron(777, 2025, 12, '15/01/2026')]);

  // Sin division entre cero ni pronostico inventado.
  Check('P0 sin corte, corte ilegible, corte antes del mes o mes invalido: null', [null, null, null, null, null, null],
    [PM.pron(100, 2026, 10, null), PM.pron(100, 2026, 10, 'ayer'), PM.pron(100, 2026, 11, '31/10/2026'),
     PM.pron(100, 2026, 13, '03/11/2026'), PM.pron(100, 2026, 10, '00/10/2026'), PM.pron(null, 2026, 10, '03/10/2026')]);
  Check('P0 real 0 = 0; real negativo conserva el signo', [0, -62], [PM.pron(0, 2026, 10, '05/10/2026'), PM.pron(-10, 2026, 10, '05/10/2026')]);

  // Tablero: octubre 2026 (31 dias) con corte el dia 7. Volumen Actual 4500,
  // Automatizados SLA 750, Volumen - Automatizado real 3750.
  var CORTE = Object.assign(JSON.parse(JSON.stringify(PAYLOAD)), { fecha_actualizacion: '07/10/2026' });
  var B = arnes({ payload: CORTE, traer: servidorTipo([], SLA_TIPO) });
  B.modo('mes'); B.pedir('mes'); await espera();
  var t = tarjetas(B);
  var pVol = Math.round(4500 / 7 * 31), pDif = Math.round(3750 / 7 * 31);
  Check('P7 Volumen Actual: pronostico arriba (4500/7*31), "Volumen Real: 4500" abajo, con rotulo Pronostico',
    [String(pVol), 'Volumen Real: 4500', true], [t[0].v, t[0].f, /class="tag-pron">Pronóstico</.test(t[0].html)]);
  Check('P7 Volumen Actual en Mes ya no lleva "categorías · % del total"', false, /categorías|del total/.test(t[0].html));
  Check('P7 Volumen menos Cierres de incidentes masivos: pronostico de la resta real (3750/7*31), con rotulo Pronostico',
    [String(pDif), true], [t[1].v, /class="tag-pron">Pronóstico</.test(t[1].html)]);
  Check('P7 independientes: no es pronostico(vol) - pronostico(auto) (' + (pVol - Math.round(750 / 7 * 31)) + ')',
    true, t[1].v !== String(pVol - Math.round(750 / 7 * 31)));
  Check('P8 pie: "Volumen Real: 3750" y el desglose con los REALES, no los pronosticados', 'Volumen Real: 4500 menos 750 = 3750', t[1].f);
  Check('P8 el tooltip de aproximacion sigue en el rotulo', true, t[1].html.indexOf(' title="' + AYUDA + '"') >= 0);
  Check('P8 las demas tarjetas no cambian con el pronostico',
    tarjetas((function () { var Z = arnes({ payload: PAYLOAD, traer: servidorTipo([], SLA_TIPO) }); Z.modo('mes'); return Z; })())
      .slice(2), t.slice(2));

  // Negativo: el aviso se conserva delante del desglose real.
  var NEG = Object.assign(JSON.parse(JSON.stringify(CORTE)));
  NEG.categorias[0].vol_actual_mes = 500;
  var BN = arnes({ payload: NEG, traer: servidorTipo([], SLA_TIPO) });
  BN.modo('mes'); BN.pedir('mes'); await espera();
  var tn = tarjetas(BN)[1];
  Check('P8 negativo: pronostico de -250 con signo y aviso + "500 - 750 = -250"',
    [String(Math.round(-250 / 7 * 31)), 'Volumen Real: Negativo: los valores pueden no ser directamente comparables · 500 menos 750 = -250'], [tn.v, tn.f]);

  // P9) SLOT: nada de pronostico aunque haya fecha de corte.
  B.modo('slot'); B.pedir('slot'); await espera();
  var ts = tarjetas(B);
  Check('P9 SLOT con fecha de corte: real, sin rotulo, pies de siempre',
    ['9000', '1 categorías · 100% del total', '7500', '9000 menos 1500 Cierres de incidentes masivos', false],
    [ts[0].v, ts[0].f, ts[1].v, ts[1].f, /tag-pron/.test(B.kpis())]);
  var Z = arnes({ payload: PAYLOAD, traer: servidorTipo([], SLA_TIPO) }); Z.pedir('slot'); await espera();
  Check('P9 SLOT: igual que sin fecha de corte', tarjetas(Z), ts);
  Check('P9 SLOT: la Evolucion sin pronostico (reales, puntos uniformes)', [[30, 20, 10], 3, '#d'],
    (function (g) { var d = g.data.datasets[0]; return [d.data, d.pointRadius, d.pointBackgroundColor]; })(B.evol()));

  // P11) Evolucion en Mes: el punto del mes en curso es el pronostico de su
  // real (vol_mes[10] = 30 -> 30/7*31), en lugar del real y no sumado a el;
  // los meses historicos y las barras Automatizados SLA quedan reales.
  B.modo('mes');
  var ge = B.evol(), le = ge.data.datasets[0], pEvol = Math.round(30 / 7 * 31);
  Check('P11 Mes: historicos reales, mes en curso = pronostico (no real + pronostico)', [40, 50, pEvol], le.data);
  Check('P11 Mes: solo el punto del mes en curso va en ambar y mas grande', [[3, 3, 6], [6, 6, 9], ['#d', '#d', '#a']],
    [le.pointRadius, le.pointHoverRadius, le.pointBackgroundColor]);
  Check('P11 Mes: tooltip del pronostico con el real; historicos sin cambio',
    ['Volumen · Pronóstico: ' + pEvol + ' · Volumen Real: 30', 'Volumen: 50'],
    [ge.options.plugins.tooltip.callbacks.label({ datasetIndex: 0, dataIndex: 2, raw: pEvol }),
     ge.options.plugins.tooltip.callbacks.label({ datasetIndex: 0, dataIndex: 1, raw: 50 })]);
  var ZM = arnes({ payload: PAYLOAD, traer: servidorTipo([], SLA_TIPO) }); ZM.modo('mes'); ZM.pedir('mes'); await espera();
  var gz = ZM.evol();
  Check('P11 Mes: barras Cierres de incidentes masivos iguales a las de sin pronostico (reales)', [true, gz.data.datasets[1].data],
    [ge.data.datasets.length === 2, ge.data.datasets[1].data]);
  Check('P11 Mes: tooltip de barras sin pronostico', gz.options.plugins.tooltip.callbacks.label({ datasetIndex: 1, dataIndex: 2, raw: 6 }),
    ge.options.plugins.tooltip.callbacks.label({ datasetIndex: 1, dataIndex: 2, raw: 6 }));
  Check('P11 sin fecha de corte: la Evolucion es la de siempre', [[40, 50, 30], 3], [gz.data.datasets[0].data, gz.data.datasets[0].pointRadius]);

  // P12) cuadre: con vol_mes[mes_actual] = vol_actual_mes (asi los arma
  // ExperienciaQueries), el punto del mes en curso = cifra de Volumen Actual.
  var CUADRE = JSON.parse(JSON.stringify(CORTE));
  CUADRE.categorias[0].vol_mes['10'] = CUADRE.categorias[0].vol_actual_mes;
  var BC = arnes({ payload: CUADRE, traer: servidorTipo([], SLA_TIPO) }); BC.modo('mes'); BC.pedir('mes'); await espera();
  Check('P12 punto del mes en curso = Volumen Actual (4500/7*31)', [String(pVol), String(pVol)],
    [tarjetas(BC)[0].v, String(BC.evol().data.datasets[0].data[2])]);
  BC.tipo('inc'); BC.pedir('mes'); await espera();
  Check('P12 Incidentes: el punto es el pronostico del volumen del tipo, igual que la tarjeta', tarjetas(BC)[0].v,
    String(BC.evol().data.datasets[0].data[2]));
  BC.tipo('todos');

  // P10) cambiar de modo, tipo o filtros no deja cifras viejas.
  var seq = [];
  function foto(A) { var x = tarjetas(A); return x[0].v + '|' + x[1].v + '|' + x[1].f; }
  B.modo('mes'); seq.push(foto(B));
  B.modo('slot'); seq.push(foto(B));
  B.modo('mes'); seq.push(foto(B));
  B.tipo('inc'); B.pedir('mes'); await espera(); seq.push(foto(B));
  B.tipo('todos'); seq.push(foto(B));
  Check('P10 Mes -> SLOT -> Mes -> Incidentes -> Todos', [
    pVol + '|' + pDif + '|Volumen Real: 4500 menos 750 = 3750',
    '9000|7500|9000 menos 1500 Cierres de incidentes masivos',
    pVol + '|' + pDif + '|Volumen Real: 4500 menos 750 = 3750',
    Math.round(3000 / 7 * 31) + '|' + Math.round(2600 / 7 * 31) + '|Volumen Real: 3000 menos 400 = 2600',
    pVol + '|' + pDif + '|Volumen Real: 4500 menos 750 = 3750'], seq);
  B.filtrar('', '', '', 'SO X'); var conFiltro = tarjetas(B)[1];
  var autoFiltro = Number(/ 4500 menos (-?\d+) = /.exec(conFiltro.f)[1]);
  Check('P10 filtro de dueño: el pronostico es el de la resta filtrada real',
    String(Math.round((4500 - autoFiltro) / 7 * 31)), conFiltro.v);
  B.filtrar(); Check('P10 al quitar el filtro vuelve el pronostico sin filtro', pVol + '|' + pDif + '|Volumen Real: 4500 menos 750 = 3750', foto(B));

  // Mes historico en el tablero: corte en noviembre, mes_actual octubre.
  var HIST = Object.assign(JSON.parse(JSON.stringify(PAYLOAD)), { fecha_actualizacion: '01/11/2026' });
  var BH = arnes({ payload: HIST, traer: servidorTipo([], SLA_TIPO) });
  BH.modo('mes'); BH.pedir('mes'); await espera();
  var th = tarjetas(BH);
  Check('P6 tablero con mes concluido: pronostico = real en las dos', ['4500', 'Volumen Real: 4500', '3750', 'Volumen Real: 4500 menos 750 = 3750'],
    [th[0].v, th[0].f, th[1].v, th[1].f]);
  Check('P6 Evolucion con mes concluido: el punto es el real (pronostico = real)', [40, 50, 30], BH.evol().data.datasets[0].data);
}

var ANTES_TIPO = '0985851';   // experiencia.js antes de que la tarjeta respondiera al tipo
var ANTES_UNA = 'ab58e7d';    // experiencia.js con una llamada a kpis.ashx por periodo
async function tipoDeRegistro() {
  var antes = null;
  try {
    antes = conNombresNuevos(limpiar(cp.execSync('git show ' + ANTES_TIPO + ':experiencia/experiencia.js',
      { cwd: raiz, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] })));
  } catch (err) { console.log('SKIP  T1 sin git o sin ' + ANTES_TIPO + ': no se compara Todos con la version anterior'); }

  // T1) Todos: exactamente lo de antes, en SLOT y en Mes.
  for (var modo of ['slot', 'mes']) {
    var hoy = await escenario(null, modo, 'todos');
    if (antes) {
      var ant = await escenario(antes, modo, 'todos');
      Check('T1 ' + modo + ' Todos: 1 peticion en vez de una por periodo', [3, 1], [ant.urls.length, hoy.urls.length]);
      Check('T1 ' + modo + ' Todos: mismas tarjetas que ANTES_TIPO' + NOTA_MES[modo], comparables(modo, ant.tarjetas), comparables(modo, hoy.tarjetas));
      Check('T1 ' + modo + ' Todos: misma grafica y leyenda que ANTES_TIPO', [ant.grafica, ant.leyenda], [hoy.grafica, hoy.leyenda]);
    }
    Check('T1 ' + modo + ' Todos: ninguna peticion lleva ?tipo', false, hoy.urls.some(function (u) { return /[?&]tipo=/.test(u); }));
  }
  var todosSlot = await escenario(null, 'slot', 'todos');
  Check('T1 Todos SLOT: 9000 - 1500 = 7500', ['Volumen menos Cierres de incidentes masivos', '7500', '9000 menos 1500 Cierres de incidentes masivos'],
    [todosSlot.tarjetas[1].l, todosSlot.tarjetas[1].v, todosSlot.tarjetas[1].f]);

  // T2) Incidentes SLOT: volumen [Incidencia] del SLOT 0 menos automatizados Incidencia del SLOT 0.
  var inc = await escenario(null, 'slot', 'inc');
  Check('T2 Incidentes: Volumen Actual = vol_tipo.inc.slot[0]', '6000', inc.tarjetas[0].v);
  Check('T2 Incidentes: 6000 - 1000 = 5000', ['Volumen menos Cierres de incidentes masivos', '5000', '6000 menos 1000 Cierres de incidentes masivos'],
    [inc.tarjetas[1].l, inc.tarjetas[1].v, inc.tarjetas[1].f]);
  Check('T2 Incidentes: una peticion con los tres SLOTs y ?tipo=inc',
    ['2026-07-26|2026-10-23|inc'], rangosDe(inc.urls));
  Check('T2 Incidentes: barras del tipo (antiguo -> reciente), cero es cero', [0, 40, 1000], inc.barras);
  Check('T2 Incidentes: linea = vol_tipo.inc (antiguo -> reciente)', [18, 12, 6000], inc.linea.data);
  Check('T2 Incidentes: leyenda dice el tipo, sin "solo sin filtros"', [true, false],
    [/Cierres de incidentes masivos \(resueltos, global · Incidentes\)/.test(inc.leyenda), /solo sin filtros/.test(inc.leyenda)]);
  if (antes) {
    var incAntes = await escenario(antes, 'slot', 'inc');
    Check('T2 Incidentes: antes era N/D (la falla que se corrige)', 'N/D', incAntes.tarjetas[1].v);
    Check('T8 Incidentes: las demas tarjetas, igual que ANTES_TIPO',
      incAntes.tarjetas.filter(function (_, i) { return i !== 1; }),
      inc.tarjetas.filter(function (_, i) { return i !== 1; }));
  }

  // T3) Requerimientos SLOT: automatizados en CERO se restan como cero.
  var req = await escenario(null, 'slot', 'req');
  Check('T3 Requerimientos: 2500 - 0 = 2500 (cero no es sin dato)', ['2500', '2500 menos 0 Cierres de incidentes masivos'],
    [req.tarjetas[1].v, req.tarjetas[1].f]);
  Check('T3 Requerimientos: ?tipo=req en la peticion', ['req'],
    req.urls.map(function (u) { return new URL(u).searchParams.get('tipo'); }));
  Check('T3/T9 Requerimientos: barra sin dato = hueco, cero = cero', [null, 30, 0], req.barras);

  // T4) Mes: el mes en curso del tipo, con los reales (sin pronostico).
  var incMes = await escenario(null, 'mes', 'inc');
  Check('T4 Mes Incidentes: 3000 - 400 = 2600 reales', ['2600', 'Volumen Real: 3000 menos 400 = 2600'],
    [incMes.tarjetas[1].v, incMes.tarjetas[1].f]);
  Check('T4 Mes Incidentes: sin fecha de corte, Volumen Actual real y sin rotulo de pronostico',
    ['Volumen Actual (Mes Actual)', '3000', 'Volumen Real: 3000'],
    [incMes.tarjetas[0].l, incMes.tarjetas[0].v, incMes.tarjetas[0].f]);
  Check('T4 Mes Incidentes: los tres meses en una peticion con ?tipo=inc',
    ['2026-08-01|2026-10-31|inc'], rangosDe(incMes.urls));
  var reqMes = await escenario(null, 'mes', 'req');
  Check('T4 Mes Requerimientos: 1200 - 0 reales', ['1200', true],
    [reqMes.tarjetas[1].v, /1200 menos 0 = 1200/.test(reqMes.tarjetas[1].f)]);

  // T5) Todos -> Incidentes -> Requerimientos -> Todos en el mismo tablero.
  var urls5 = [], S = arnes({ traer: servidorTipo(urls5, SLA_TIPO) }), seq = [];
  for (var t of ['todos', 'inc', 'req', 'todos', 'inc']) {
    S.tipo(t); S.pedir('slot'); await espera();
    seq.push(tarjetas(S)[1].v);
  }
  Check('T5 Todos -> Inc -> Req -> Todos -> Inc', ['7500', '5000', '2500', '7500', '5000'], seq);
  Check('T5 cada tipo se pide una vez (la vuelta reusa lo pedido)', 3, urls5.length);

  // T6) Los filtros de dueño y "Ver por" se conservan al cambiar el tipo.
  var F6 = arnes({ traer: servidorTipo([], SLA_TIPO) });
  F6.filtrar('Dir A', 'PO X', 'Mgr', 'SO X');
  F6.modo('mes');
  var vistos6 = ['inc', 'req', 'todos'].map(function (t) { F6.tipo(t); return F6.filtros(); });
  Check('T6 Director / PO / Manager / SO y Mes intactos al cambiar el tipo', [
    { dir: 'Dir A', po: 'PO X', mgr: 'Mgr', so: 'SO X', modo: 'mes', tipo: 'inc' },
    { dir: 'Dir A', po: 'PO X', mgr: 'Mgr', so: 'SO X', modo: 'mes', tipo: 'req' },
    { dir: 'Dir A', po: 'PO X', mgr: 'Mgr', so: 'SO X', modo: 'mes', tipo: 'todos' }], vistos6);
  Check('T6 el boton de tipo solo aplica el tipo y repinta (sin tocar dueños ni modo)', [true, false],
    [/botonesTipo\.forEach\(b=>b\.onclick=\(\)=>\{\n  if\(b\.dataset\.tipo===tipoRegistro\) return;\n  aplicarTipoRegistro\(b\.dataset\.tipo\); pintarTipoRegistro\(\); renderAll\(\);\n\}\);/.test(fuente),
     /fDir|fPO|fMgr|fSO|modoTiempo/.test(recortar(fuente, 'aplicarTipoRegistro'))]);
  var conDueno = await (async function () {
    var A = arnes({ traer: servidorTipo([], SLA_TIPO) });
    A.filtrar('Dir A', '', '', '', 'inc'); A.pedir('slot'); await espera();
    return tarjetas(A)[1];
  })();
  Check('T6 dueño + tipo: Incidentes de ese Director (6000 - 700), ya no N/D',
    ['5300', '6000 menos 700 Cierres de incidentes masivos'], [conDueno.v, conDueno.f]);

  // T7) Un tipo sin datos: volumen 0 y SLA sin resueltos -> el N/D de "sin dato".
  var vacio = JSON.parse(JSON.stringify(PAYLOAD));
  vacio.categorias[0].vol_tipo.req = { slot: {}, mes: {} };
  var urls7 = [];
  var V = arnes({ payload: vacio, traer: servidorTipo(urls7, { req: {} }) });
  V.tipo('req'); V.pedir('slot'); await espera();
  var v7 = tarjetas(V);
  Check('T7 sin datos: Volumen Actual 0 y "Volumen menos Cierres de incidentes masivos" N/D de sin dato', ['0', 'N/D', 'SLA sin dato en el periodo'],
    [v7[0].v, v7[1].v, v7[1].f]);
  Check('T7 sin datos: no es el aviso de filtros', false, /No disponible con filtros/.test(v7[1].f));
  Check('T7 sin datos: sin barras con valor (huecos, no ceros)', [null, null, null], (V.evol().data.datasets[1] || {}).data);

  // T9) Error, sin respuesta, respaldo y respuesta tardia no pasan por resultado.
  var E = arnes({ traer: servidorTipo([], SLA_TIPO, { inc: function () { return Promise.reject(new Error('HTTP 500')); } }) });
  E.pedir('slot'); await espera();
  E.tipo('inc'); E.pedir('slot'); await espera();
  var e9 = tarjetas(E)[1], g9 = E.evol();
  Check('T9 error con Incidentes: "—" y el error, sin barras', ['—', 'Error al consultar SLA', 1, true],
    [e9.v, e9.f, g9.data.datasets.length, /error al consultar SLA/.test(E.elementos.legendEvol.innerHTML)]);
  E.tipo('todos');
  Check('T9 el error de Incidentes no toca Todos', '7500', tarjetas(E)[1].v);

  var colgado = arnes({ traer: servidorTipo([], SLA_TIPO, { req: function () { return new Promise(function () {}); } }) });
  colgado.tipo('req'); colgado.pedir('slot'); await espera();
  Check('T9 sin respuesta: consultando, sin resta ni barras', ['…', 'consultando SLA', 1],
    [tarjetas(colgado)[1].v, tarjetas(colgado)[1].f, colgado.evol().data.datasets.length]);

  var R9 = arnes({ errApi: true, traer: function () { throw new Error('no deberia pedir'); } });
  R9.tipo('inc'); R9.pedir('slot');
  Check('T9 respaldo con tipo: no pide y no resta', ['—', 'Respaldo: SLA no disponible'],
    [tarjetas(R9)[1].v, tarjetas(R9)[1].f]);

  var pendientes = [];
  function suelta() { pendientes.forEach(function (r) { r(r.respuesta); }); }
  var L = arnes({ traer: servidorTipo([], SLA_TIPO, { inc: function (u) {
    return new Promise(function (r) { r.respuesta = respuestaSla(u, SLA_TIPO); pendientes.push(r); }); } }) });
  L.pedir('slot'); await espera();
  L.tipo('inc'); L.pedir('slot'); await espera();
  L.tipo('todos');
  L.repintados.length = 0;
  suelta(); await espera();
  Check('T9 respuesta tardia de Incidentes ya en Todos: no repinta y Todos sigue 7500', [[], '7500'],
    [L.repintados.slice(), tarjetas(L)[1].v]);
  L.tipo('inc');
  Check('T9 al volver a Incidentes se usa lo que llego (6000 - 1000)', '5000', tarjetas(L)[1].v);

  // E) sin filtros de dueño, lo que se ve es IGUAL a ANTES_UNA (una llamada
  // a kpis.ashx por periodo) con las mismas cifras de SLA, en los dos modos
  // y los tres tipos; las demas tarjetas, iguales.
  var una = null;
  try {
    una = conNombresNuevos(limpiar(cp.execSync('git show ' + ANTES_UNA + ':experiencia/experiencia.js',
      { cwd: raiz, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] })));
  } catch (err) { console.log('SKIP  E sin git o sin ' + ANTES_UNA + ': no se compara con la version anterior'); }
  if (una) {
    for (var mE of ['slot', 'mes']) {
      for (var tE of ['todos', 'inc', 'req']) {
        var viejo = await escenario(una, mE, tE), actual = await escenario(null, mE, tE);
        var c = 'E ' + mE + ' ' + tE;
        Check(c + ': mismas tarjetas que ANTES_UNA' + NOTA_MES[mE], comparables(mE, viejo.tarjetas), comparables(mE, actual.tarjetas));
        Check(c + ': misma grafica y leyenda que ANTES_UNA', [viejo.grafica, viejo.leyenda], [actual.grafica, actual.leyenda]);
        Check(c + ': 1 peticion en vez de ' + viejo.urls.length, [3, 1], [viejo.urls.length, actual.urls.length]);
      }
    }
    var viejoDueno = await (async function () {
      var A = arnes({ fuente: una, traer: servidorTipo([], SLA_TIPO) });
      A.filtrar('', '', '', 'SO X'); A.pedir('slot'); await espera(); return tarjetas(A)[1];
    })();
    var nuevoDueno = await (async function () {
      var A = arnes({ traer: servidorTipo([], SLA_TIPO) });
      A.filtrar('', '', '', 'SO X'); A.pedir('slot'); await espera(); return tarjetas(A)[1];
    })();
    Check('E con SO: antes N/D (la falla que se corrige), ahora 9000 - 1000', ['N/D', '8000'], [viejoDueno.v, nuevoDueno.v]);
  }
}

// ---- N) peticiones ------------------------------------------------------
(async function () {
  var urls = [];
  var N = arnes({ traer: function (u) { urls.push(u); return Promise.resolve(respuestaSla(u, { todos: {
    '2026-10-23': 5, '2026-09-23': 0, '2026-08-24': 0, '2026-08-31': 1, '2026-09-30': 2, '2026-10-31': 3 } })); } });
  N.pedir('slot');
  Check('N1 queda cargando', 'cargando', N.leer('slot').estado);
  N.pedir('slot');
  await new Promise(function (r) { setTimeout(r, 0); });
  Check('N2 una sola peticion para todos los SLOTs, aunque se llame dos veces', 1, urls.length);
  Check('N2 al handler de Experiencia con modo y el rango de los tres SLOTs',
    ['http://x/handlers/experiencia_automatizados.ashx?modo=slot&fecha_inicio=2026-07-26&fecha_fin=2026-10-23'], urls);
  Check('N3 valores por SLOT', { estado: 'listo', valores: { 0: 5, 1: 0, 2: 0 } }, N.leer('slot'));
  Check('N4 repinta tarjeta y grafica del modo', ['kpis:slot', 'evol:slot'], N.repintados.slice());

  // Cambiar de dueño no pide nada: se filtra lo que ya llego.
  N.filtrar('Dir A'); N.pedir('slot'); N.filtrar('', 'PO X', 'Mgr'); N.pedir('slot'); N.filtrar();
  Check('N4 cambiar los filtros de dueño no pide de nuevo', 1, urls.length);

  urls.length = 0;
  N.repintados.length = 0;
  N.pedir('mes');
  N.modo('slot');   // el usuario vuelve a SLOT antes de que llegue la respuesta
  await new Promise(function (r) { setTimeout(r, 0); });
  Check('N5 Mes: los tres meses en una peticion', ['mes|2026-08-01|2026-10-31'],
    urls.map(function (u) { var q = new URL(u).searchParams; return q.get('modo') + '|' + q.get('fecha_inicio') + '|' + q.get('fecha_fin'); }));
  Check('N5 Mes: valores por mes', { estado: 'listo', valores: { 8: 1, 9: 2, 10: 3 } }, N.leer('mes'));
  Check('N6 no repinta si ya se cambio de modo', [], N.repintados.slice());

  var R = arnes({ errApi: true, traer: function () { throw new Error('no deberia pedir'); } });
  R.pedir('slot');
  Check('N7 corte guardado: no pide y queda en respaldo', ['respaldo', 'Respaldo: SLA no disponible'],
    [R.leer('slot').estado, R.tarjeta().f]);

  var F = arnes({ traer: function () { return Promise.reject(new Error('HTTP 500')); } });
  F.pedir('slot');
  await new Promise(function (r) { setTimeout(r, 0); });
  Check('N8 falla del handler: error, no cero ni N/D', ['error', '—', 'Error al consultar SLA'],
    [F.leer('slot').estado, F.tarjeta().v, F.tarjeta().f]);
  var J = arnes({ traer: function () { return Promise.reject(new SyntaxError('Unexpected token <')); } });
  J.pedir('slot');
  await new Promise(function (r) { setTimeout(r, 0); });
  Check('N9 respuesta que no es JSON: error, no cero', ['error', '—'], [J.leer('slot').estado, J.tarjeta().v]);
  var S = arnes({ traer: function () { return Promise.resolve({ modo: 'slot' }); } });
  S.pedir('slot');
  await new Promise(function (r) { setTimeout(r, 0); });
  Check('N9 respuesta sin periodos: error, no cero', ['error', '—'], [S.leer('slot').estado, S.tarjeta().v]);
  var X = arnes({ payload: Object.assign({}, PAYLOAD, { meta: {} }), traer: function () { throw new Error('no deberia pedir'); } });
  X.pedir('slot');
  Check('N10 sin fecha de corte: error sin pedir', 'error', X.leer('slot').estado);

  await tipoDeRegistro();
  await pronosticoMensual();

  console.log(fallos ? '\n' + fallos + ' FALLO(S)' : '\nTodo paso');
  process.exit(fallos ? 1 : 0);
})();
