// tools/tests/VersionSitioSmoke.js - prueba de humo de admin/version-sitio.js.
//
// Fija que la cabecera de Admin solo muestra lo que el servidor devolvio y
// que cualquier respuesta incompleta (o un fallo de red) dice "Versión no
// identificada", nunca un numero o un commit armado en el navegador.
//
//   node tools\tests\VersionSitioSmoke.js   # sale 0 si todo paso
'use strict';
var path = require('path');
var VersionSitio = require(path.join(__dirname, '..', '..', 'admin', 'version-sitio.js'));

var fallos = 0, pasados = 0;
function check(caso, esperado, obtenido) {
  var ok = esperado === obtenido;
  if (ok) pasados++; else fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '  esperado=' + esperado + '  obtenido=' + obtenido));
}

var bueno = { identificada: true, version: '1.0.0', commit: '4c29a29abcde', fecha_compilacion: '2026-11-30T16:20:05Z' };
check('texto completo', 'Versión 1.0.0 · commit 4c29a29abcde · paquete 2026-11-30 16:20 UTC', VersionSitio.texto(bueno));

var malos = {
  'null': null,
  'no identificada': { identificada: false },
  'identificada como texto': Object.assign({}, bueno, { identificada: 'true' }),
  'sin version': Object.assign({}, bueno, { version: undefined }),
  'sin commit': Object.assign({}, bueno, { commit: null }),
  'sin fecha': Object.assign({}, bueno, { fecha_compilacion: 5 }),
};
Object.keys(malos).forEach(function (k) {
  check('fallback: ' + k, 'Versión no identificada', VersionSitio.texto(malos[k]));
});

function nodo() { return { textContent: 'Versión: consultando…' }; }
function respuesta(ok, json) { return Promise.resolve({ ok: ok, json: function () { return Promise.resolve(json); } }); }

var pedidos = [];
var casos = [
  ['montar: 200 valido', function (u) { pedidos.push(u); return respuesta(true, bueno); }, VersionSitio.texto(bueno)],
  ['montar: 403', function () { return respuesta(false, { error: 'x' }); }, 'Versión no identificada'],
  ['montar: red caida', function () { return Promise.reject(new Error('red')); }, 'Versión no identificada'],
  ['montar: JSON roto', function () { return Promise.resolve({ ok: true, json: function () { return Promise.reject(new Error('json')); } }); }, 'Versión no identificada'],
];

casos.reduce(function (p, c) {
  return p.then(function () {
    var n = nodo();
    return VersionSitio.montar(n, c[1]).then(function () { check(c[0], c[2], n.textContent); });
  });
}, Promise.resolve()).then(function () {
  check('montar pide el handler con GET relativo a admin/', '../handlers/admin_version.ashx', pedidos[0]);
  console.log('\n' + pasados + ' pasaron, ' + fallos + ' fallaron');
  process.exit(fallos === 0 ? 0 : 1);
});
