// tools/tests/AnalisisEhubSmoke.js - las cuentas, el zoom, el texto escapado y el
// Excel de la vista del eHUB (analisis/ehub.js), sin navegador ni base.
//
// NO forma parte del sitio.
//   node tools\tests\AnalisisEhubSmoke.js   # PASS/FAIL, sale 0 si todo paso
'use strict';
var path = require('path');
var raiz = path.join(__dirname, '..', '..');
var E = require(path.join(raiz, 'analisis', 'ehub.js'));
var Motor = require(path.join(raiz, 'analisis', 'motor.js'));
var ExcelJS = require(path.join(raiz, 'analisis', 'vendor', 'exceljs.min.js'));
var datos = require('./fixtures/ehub');

var fallos = 0;
function Check(caso, esperado, obtenido) {
  var e = JSON.stringify(esperado), o = JSON.stringify(obtenido);
  if (e !== o) fallos++;
  console.log((e === o ? 'PASS  ' : 'FAIL  ') + caso + (e === o ? '' : '  esperado=' + e + '  obtenido=' + o));
}
function copia(x) { return JSON.parse(JSON.stringify(x)); }

var m = E.modelo(copia(datos), Motor.ocultarClaves);
Check('C1 fallas, S1, avisos; el doble cuenta una vez', [4, 1, 1, 1], [m.cifras.fallas, m.cifras.s1, m.cifras.avisos, m.dobles]);
Check('C2 lo encimado en una parte se cuenta una vez', [['Remesas', 150], ['Tarjetas', 90]], m.cifras.partes.map(function (p) { return [p.parte, p.minutos]; }));
Check('C3 mes a mes', [['2026-10', 2, 90, 0], ['2026-11', 2, 150, 1]], m.meses.map(function (x) { return [x.mes, x.fallas, x.minutos, x.avisos]; }));
Check('C4 atribucion capturada y por confirmar', [1, 1], [m.cifras.confirmadas, m.cifras.porConfirmar]);
Check('C5 solo se repite la causa conocida', [['Balanceador F5', 2, 'PRB-9']], m.repetidas.map(function (r) { return [r.causa, r.fallas, r.problem]; }));
Check('C6 un renglon por Problem; abierto y vencido', [1, 'PRB-9', true, 'Tarjetas, Remesas'],
      [m.abiertos.length, m.abiertos[0].codigo, m.abiertos[0].vencido, m.abiertos[0].partes]);
Check('C7 periodo cubierto por el calculo: solo el aviso del doble', 1, m.avisos.length);

var tarde = copia(datos); tarde.hasta = '2026-12-05';
Check('A1 avisa si el periodo pasa del ultimo calculo', true, /se calculó por última vez el 2026-12-01 05:10/.test(E.modelo(tarde, Motor.ocultarClaves).avisos.join()));
var vacio = copia(datos); vacio.bloques.eventos.filas = []; vacio.bloques.problems.filas = []; vacio.bloques.parametros.filas = [];
var v = E.modelo(vacio, Motor.ocultarClaves);
Check('A2 sin datos no truena', [0, ['Sin fallas del eHUB en el periodo.'], 1, 6], [v.cifras.fallas, v.hallazgos, v.avisos.length, E.kpis(v).length]);
var error = '';
try { E.modelo(copia(datos)); } catch (e) { error = e.message; }
Check('A3 exige la funcion que tapa contrasenas', true, /ocultarClaves/.test(error));

var a = { esc: function (s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return '&#' + c.charCodeAt(0) + ';'; }); },
          ancho: function () { return 1000; }, horizontales: function () { return '<svg></svg>'; }, columnas: function () { return '<svg></svg>'; } };
Check('P1 las siete hojas pintan, tambien sin datos', [], E.HOJAS.filter(function (h) {
  return !E.panel(m, h[0], { Causas: [] }, a) || !E.panel(v, h[0], { Causas: [] }, a);
}).map(function (h) { return h[0]; }));
var zoom = E.panel(m, 'Causas', { Causas: ['Balanceador F5'] }, a);
Check('P2 el zoom abre el detalle y la miga regresa', [true, true, false], [/Certificado/.test(zoom), /data-ma-ruta="\[\]"/.test(zoom), /Por confirmar<\/button>/.test(zoom)]);
Check('P3 una ruta que ya no existe se queda en la raiz', true, /Fallas por causa/.test(E.panel(m, 'Causas', { Causas: ['No existe'] }, a)));
var xss = copia(datos); xss.bloques.eventos.filas[0][7] = '<img src=x onerror=1>';
var mx = E.modelo(xss, Motor.ocultarClaves);
Check('P4 el texto de la base sale escapado en todas las hojas', false, E.HOJAS.some(function (h) { return /<img/.test(E.panel(mx, h[0], { Causas: ['Balanceador F5', 'Nodo'] }, a)); }));

var wb = E.armarLibro(m, ExcelJS);
wb.xlsx.writeBuffer().then(function (b) {
  var otro = new ExcelJS.Workbook();
  return otro.xlsx.load(b).then(function () {
    Check('X1 las hojas del Excel', ['Resumen', 'Por parte', 'Por mes', 'Causas', 'Causas que se repiten', 'Problems', 'Fallas', 'Avisos de rechazos'],
          otro.worksheets.map(function (w) { return w.name; }));
    var filas = JSON.stringify(otro.getWorksheet('Fallas').getSheetValues());
    Check('X2 cuatro fallas, SLA legible y sin la contrasena', [5, true, false], [otro.getWorksheet('Fallas').rowCount, /No cumplió/.test(filas), /Hola123/.test(filas)]);
  });
}).then(function () {
  console.log(fallos ? '\n' + fallos + ' FALLA(S)' : '\nTODO BIEN');
  process.exit(fallos ? 1 : 0);
}, function (e) { console.log('FAIL  ' + e.stack); process.exit(1); });
