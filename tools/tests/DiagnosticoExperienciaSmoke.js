// tools/tests/DiagnosticoExperienciaSmoke.js - tiempos TEMPORALES del
// navegador en experiencia.js (bloque DIAGNOSTICO; DIAGNOSTICO_RENDIMIENTO.md,
// fase 1). Recorta el bloque y traer() del propio archivo y los corre con un
// window, fetch y performance de mentira.
//
//   O)  apagado (sin localStorage.expDiag): URLs y respuesta de siempre, nada
//       se anota ni se escribe en consola;
//   N)  encendido: ?diag=1 en la URL, fetch / json / espera / descarga /
//       tramos del servidor anotados; mismos datos;
//   F)  una falla del diagnostico no cambia lo que devuelve traer();
//   S)  cableado: API_URL y TI_URL pasan por conDiag (el mock no) y la
//       medicion de renderAll solo existe con DIAG, antes del primer render.
//
//   node tools\tests\DiagnosticoExperienciaSmoke.js   # sale 0 si todo paso
'use strict';
var fs = require('fs');
var path = require('path');

var fuente = fs.readFileSync(path.join(__dirname, '..', '..', 'experiencia', 'experiencia.js'), 'utf8')
  .split(String.fromCharCode(13)).join('');

var fallos = 0;
function Check(caso, esperado, obtenido) {
  var ok = JSON.stringify(esperado) === JSON.stringify(obtenido);
  if (!ok) fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '  esperado=' + JSON.stringify(esperado) +
    '  obtenido=' + JSON.stringify(obtenido)));
}

var ini = fuente.indexOf('/* === DIAGNOSTICO (inicio) ===');
var fin = fuente.indexOf('/* === DIAGNOSTICO (fin) === */');
var bloque = fuente.slice(ini, fin);
var traerIni = fuente.indexOf('async function traer(url){');
var traerSrc = fuente.slice(traerIni, fuente.indexOf('\n}\n', traerIni) + 3);

var URL_EXP = 'http://localhost/handlers/experiencia.ashx';
var DATOS = { categorias: [{ categoria: '/Red' }], anio: 2026 };

function entorno(opciones) {
  var consola = [];
  var ventana = {
    localStorage: { getItem: function (k) {
      if (opciones.storageTruena) throw new Error('bloqueado');
      return k === 'expDiag' ? opciones.expDiag : null;
    } },
  };
  var reloj = 0;
  var perf = {
    now: function () { reloj += 10; return reloj; },
    getEntriesByName: function (url) {
      if (opciones.perfTruena) throw new Error('sin resource timing');
      return [{ requestStart: 100, responseStart: 10300, responseEnd: 10317, encodedBodySize: 3000000,
        decodedBodySize: 3000000, serverTiming: [{ name: 'vol_slot_exec', duration: 6123.4, description: '' },
          { name: 'vol_slot_read', duration: 40, description: 'filas=4210' }] }];
    },
  };
  var pedidas = [];
  function fetchFalso(url) {
    pedidas.push(url);
    return Promise.resolve({ ok: true, url: url, json: function () { return Promise.resolve(JSON.parse(JSON.stringify(DATOS))); } });
  }
  var codigo = bloque + traerSrc +
    'return { DIAG: DIAG, conDiag: conDiag, traer: traer, registros: diagRegistros };';
  var api = new Function('window', 'performance', 'fetch', 'console', 'URL', codigo)(
    ventana, perf, fetchFalso, { info: function () { consola.push([].slice.call(arguments)); } }, URL);
  api.consola = consola; api.pedidas = pedidas; api.ventana = ventana;
  return api;
}

async function correr() {
  // ---- O) apagado ----
  var O = entorno({ expDiag: null });
  Check('O1 sin expDiag: apagado', false, O.DIAG);
  Check('O2 apagado: la URL no cambia', URL_EXP, O.conDiag(URL_EXP));
  var d0 = await O.traer(URL_EXP);
  Check('O3 apagado: traer devuelve los datos de siempre', DATOS, d0);
  Check('O4 apagado: nada anotado ni en consola', [0, 0, false], [O.registros.length, O.consola.length, 'ExperienciaDiag' in O.ventana]);
  Check('O5 expDiag distinto de "1": apagado', false, entorno({ expDiag: 'true' }).DIAG);
  Check('O6 localStorage bloqueado: apagado, sin tronar', false, entorno({ storageTruena: true }).DIAG);

  // ---- N) encendido ----
  var N = entorno({ expDiag: '1' });
  Check('N1 expDiag=1: encendido', true, N.DIAG);
  Check('N0 ExperienciaDiag existe desde el arranque y la consola avisa', [true, 0, true],
    [N.ventana.ExperienciaDiag === N.registros, N.registros.length,
     N.consola.length === 1 && /\[Experiencia diag\] activo/.test(N.consola[0][0])]);
  Check('N2 los dos endpoints llevan ?diag=1 (TI conserva anio)',
    ['http://localhost/handlers/experiencia.ashx?diag=1', 'http://localhost/handlers/experiencia_ti.ashx?anio=2026&diag=1'],
    [N.conDiag(URL_EXP), N.conDiag('http://localhost/handlers/experiencia_ti.ashx?anio=2026')]);
  var url = N.conDiag(URL_EXP);
  var d1 = await N.traer(url);
  Check('N3 encendido: mismos datos', DATOS, d1);
  Check('N4 lo anotado', ['experiencia.ashx fetch', 'experiencia.ashx json', 'experiencia.ashx espera_servidor',
    'experiencia.ashx descarga', 'experiencia.ashx srv:vol_slot_exec', 'experiencia.ashx srv:vol_slot_read'],
    N.registros.map(function (r) { return r.nombre; }));
  Check('N5 espera, descarga con bytes y tramo del servidor con filas',
    [10200, 17, 3000000, 6123.4, 'filas=4210'],
    [N.registros[2].ms, N.registros[3].ms, N.registros[3].bytes_cable, N.registros[4].ms, N.registros[5].desc]);
  Check('N6 queda en window.ExperienciaDiag', true, N.ventana.ExperienciaDiag === N.registros);

  // ---- F) fallas ----
  var F = entorno({ expDiag: '1', perfTruena: true });
  var d2 = await F.traer(F.conDiag(URL_EXP));
  Check('F1 sin resource timing: mismos datos, se anota lo demas', [DATOS, 2], [d2, F.registros.length]);
  Check('F2 URL ilegible: conDiag la deja igual', 'no es url', N.conDiag('no es url'));

  // ---- S) cableado ----
  Check('S1 API_URL y TI_URL pasan por conDiag; el mock no', [true, true, true], [
    /const API_URL\s*=\s*conDiag\(new URL\('\.\.\/handlers\/experiencia\.ashx', BASE\)\.href\);/.test(fuente),
    /const TI_URL = conDiag\(new URL\('\.\.\/handlers\/experiencia_ti\.ashx', BASE\)\.href\);/.test(fuente),
    /const MOCK_URL = new URL\('data\/experiencia\.mock\.json', BASE\)\.href;/.test(fuente)]);
  var envoltura = fuente.indexOf('if (DIAG) {\n  const renderOriginal = renderAll;');
  var primero = fuente.indexOf('fillPO(); fillSO(); renderAll();');
  Check('S2 renderAll se mide solo con DIAG y antes del primer render', true, envoltura > 0 && envoltura < primero);
  Check('S3 la envoltura llama al original y anota en finally', true,
    /try \{ return renderOriginal\.apply\(this, arguments\); \}\s*finally \{ diagAnotar\(/.test(fuente));
  Check('S4 traer solo mide con DIAG', true, /const t0 = DIAG \? performance\.now\(\) : 0;/.test(traerSrc) && /if \(DIAG\) \{/.test(traerSrc));
}

correr().catch(function (e) { fallos++; console.log('FAIL  excepcion: ' + (e && e.stack || e)); }).then(function () {
  console.log(fallos ? '\n' + fallos + ' FALLO(S)' : '\nTODO OK');
  process.exit(fallos ? 1 : 0);
});
