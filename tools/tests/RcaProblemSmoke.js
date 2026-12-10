// tools/tests/RcaProblemSmoke.js - "¿Cuenta con RCA?" en la pagina
// (admin/rca-problem.js y su uso en solicitudes-nuevas.js /
// iniciativa-admin.js / iniciativas.html), sin servidor.
//
//   F  campoHtml / leer / agregar: sin elegir = error; con Si el motivo no
//      viaja; con No viaja recortado (y solo si hay); tope de 2000; escape.
//   D  RcaDetalle: sin permiso o sin PRB no pide nada; sin sql/66 se oculta;
//      abierto = editor con lo guardado; Cerrado = sin editor y por que;
//      guardar sin elegir no envia; POST folio + campos; 409 se dice; sin
//      conexion = no se sabe; una respuesta vieja no pisa otro Problem.
//   S  Aprobar (solicitudes-nuevas.js): el campo sale solo con rca_problem;
//      sin elegir no se envia; Si / No + motivo viajan en el POST.
//   C  Crear (iniciativa-admin.js): pide solo en Problem con rca_problem;
//      sin elegir no se envia; los pares que viajan.
//   H  la pagina carga rca-problem.js y monta el editor; Crear tiene los campos.
//
//   node tools\tests\RcaProblemSmoke.js   # sale 0 si todo paso
'use strict';
var fs = require('fs');
var path = require('path');
var vm = require('vm');

var raiz = path.join(__dirname, '..', '..');
function cargar(archivos) {
  var caja = { Promise: Promise, FormData: FormData, encodeURIComponent: encodeURIComponent, Date: Date, isNaN: isNaN, console: console };
  caja.window = caja; caja.globalThis = caja;
  ['assets/js/escape.js'].concat(archivos).forEach(function (a) {
    vm.runInNewContext(fs.readFileSync(path.join(raiz, a), 'utf8'), caja);
  });
  return caja;
}
var caja = cargar(['admin/rca-problem.js', 'admin/solicitudes-nuevas.js']);
var R = caja.RcaProblem, N = caja.SolicitudesNuevas;

var fallos = 0;
function Check(titulo, esperado, obtenido) {
  var e = JSON.stringify(esperado), o = JSON.stringify(obtenido);
  if (e === o) console.log('PASS  ' + titulo);
  else { fallos++; console.log('FAIL  ' + titulo + '\n      esperado=' + e + '\n      obtenido=' + o); }
}
function Elemento(id) {
  var escuchas = {};
  return { id: id, hidden: false, innerHTML: '', value: '', className: '', escuchas: escuchas,
    addEventListener: function (t, f) { escuchas[t] = f; },
    classList: { toggle: function () {}, add: function () {}, remove: function () {}, contains: function () { return false; } },
    // Solo lo que usa RcaDetalle: el boton Guardar si esta en el HTML.
    querySelector: function (sel) {
      if (sel === '[data-rca-guardar]' && /data-rca-guardar/.test(this.innerHTML)) {
        if (!this.boton) this.boton = Elemento(id + '#guardar');
        return this.boton;
      }
      return null;
    } };
}
function Documento() {
  var els = {};
  return { els: els, getElementById: function (id) { if (!els[id]) els[id] = Elemento(id); return els[id]; } };
}
function Respuesta(status, json) { return Promise.resolve({ status: status, json: function () { return Promise.resolve(json); } }); }
function campos(fd) { var o = {}; fd.forEach(function (v, k) { o[k] = v; }); return o; }

(async function () {
  // ---------------- F ----------------
  var html = R.campoHtml('x', '', '');
  Check('F1 selector sin elegir, Si / No, motivo oculto', [true, true, true],
    [/<select id="xCuenta" data-rca-cuenta="x"><option value="" selected>Elige…<\/option><option value="Si">Sí<\/option><option value="No">No<\/option>/.test(html),
     /id="xMotivo" hidden/.test(html), /Motivo por el cual no se recibió el RCA \(opcional\)/.test(html)]);
  html = R.campoHtml('x', 'No', '<b>m</b>');
  Check('F2 con No guardado: motivo visible y escapado', [true, true, false],
    [/<option value="No" selected>/.test(html), /&lt;b&gt;m&lt;\/b&gt;<\/textarea>/.test(html), /id="xMotivo" hidden/.test(html)]);
  var doc = Documento();
  Check('F3 sin elegir = error', true, !!R.leer(doc, 'x').error);
  doc.getElementById('xCuenta').value = 'Si'; doc.getElementById('xExplicacion').value = 'se tira';
  Check('F4 Si: sin motivo', { valor: 'Si', explicacion: '', error: null }, R.leer(doc, 'x'));
  doc.getElementById('xCuenta').value = 'No'; doc.getElementById('xExplicacion').value = '  m  ';
  Check('F5 No: motivo recortado', { valor: 'No', explicacion: 'm', error: null }, R.leer(doc, 'x'));
  doc.getElementById('xExplicacion').value = 'y'.repeat(2001);
  Check('F6 motivo de 2001 = error', true, !!R.leer(doc, 'x').error);
  Check('F7 agregar: Si solo rca_cuenta; No con motivo los dos; No sin motivo solo uno',
    [[['rca_cuenta', 'Si']], [['rca_cuenta', 'No'], ['rca_explicacion', 'm']], [['rca_cuenta', 'No']]],
    [R.agregar([], { valor: 'Si', explicacion: 'z' }), R.agregar([], { valor: 'No', explicacion: 'm' }), R.agregar([], { valor: 'No', explicacion: '' })]);
  doc.getElementById('xCuenta').value = 'Si'; R.mostrarMotivo(doc, 'x');
  var oculto = doc.getElementById('xMotivo').hidden;
  doc.getElementById('xCuenta').value = 'No'; R.mostrarMotivo(doc, 'x');
  Check('F8 el motivo se ve solo con No', [true, false], [oculto, doc.getElementById('xMotivo').hidden]);

  // ---------------- D ----------------
  var pedidas = [], respuestas = [];
  function pedir(url, op) {
    pedidas.push({ url: url, metodo: (op && op.method) || 'GET', campos: op && op.body ? campos(op.body) : null });
    var r = respuestas.shift();
    return typeof r === 'function' ? r() : r;
  }
  doc = Documento();
  var det = new R.RcaDetalle(doc, pedir), cajaD = doc.getElementById('regRca');
  await det.mostrar({ folio: 'PRB 2026-000001' }, cajaD, false);
  Check('D1 sin permiso (no ADM o sin sql/66): oculto y sin pedir', [true, 0], [cajaD.hidden, pedidas.length]);
  await det.mostrar({ folio: 'ADO 2026-000001' }, cajaD, true);
  Check('D2 no PRB: oculto y sin pedir', [true, 0], [cajaD.hidden, pedidas.length]);
  respuestas.push(Respuesta(200, { disponible: false }));
  await det.mostrar({ folio: 'PRB 2026-000001' }, cajaD, true);
  Check('D3 sin sql/66 en la base: se oculta', [true, '../handlers/admin_iniciativas_rca.ashx?folio=PRB%202026-000001'], [cajaD.hidden, pedidas[0].url]);
  var abierto = { disponible: true, codigo: 'PRB 2026-000001', rca: 'No', rca_valor: 'No', rca_explicacion: '<x>', editable: true, cerrado: false };
  respuestas.push(Respuesta(200, abierto));
  await det.mostrar({ folio: 'PRB 2026-000001' }, cajaD, true);
  Check('D4 abierto: estado actual, motivo escapado, editor con lo guardado', [false, true, true, true, true],
    [cajaD.hidden, /<strong>¿Cuenta con RCA\?<\/strong> No/.test(cajaD.innerHTML), /<strong>Motivo:<\/strong> &lt;x&gt;/.test(cajaD.innerHTML),
     /<option value="No" selected>/.test(cajaD.innerHTML), /data-rca-guardar>Guardar RCA/.test(cajaD.innerHTML)]);
  respuestas.push(Respuesta(200, { disponible: true, codigo: 'PRB 2026-000002', rca: null, rca_valor: null, editable: false, cerrado: true,
    motivo_no_editable: 'El Problem está Cerrado: su RCA ya no se modifica.' }));
  await det.mostrar({ folio: 'PRB 2026-000002' }, cajaD, true);
  Check('D5 Cerrado / RCA NULL: "Sin registrar", sin editor, dice por que', [true, false, true],
    [/Sin registrar/.test(cajaD.innerHTML), /data-rca-guardar/.test(cajaD.innerHTML), /está Cerrado/.test(cajaD.innerHTML)]);
  respuestas.push(Respuesta(200, abierto));
  await det.mostrar({ folio: 'PRB 2026-000001' }, cajaD, true);
  doc.getElementById('regRcaEdCuenta').value = '';
  var n = pedidas.length;
  await det.guardar();
  Check('D6 guardar sin elegir: error, sin POST', [n, true], [pedidas.length, /Elige si cuenta con RCA/.test(doc.getElementById('regRcaMsg').innerHTML)]);
  doc.getElementById('regRcaEdCuenta').value = 'No';
  doc.getElementById('regRcaEdExplicacion').value = ' Motivo nuevo ';
  respuestas.push(Respuesta(200, Object.assign({}, abierto, { rca_explicacion: 'Motivo nuevo', guardada: true, cambio: true })));
  await det.guardar();
  var ult = pedidas[pedidas.length - 1];
  Check('D7 POST: folio + No + motivo recortado; dice guardado y repinta', ['POST', { folio: 'PRB 2026-000001', rca_cuenta: 'No', rca_explicacion: 'Motivo nuevo' }, true, true],
    [ult.metodo, ult.campos, /RCA guardado/.test(doc.getElementById('regRcaMsg').innerHTML), /Motivo nuevo/.test(cajaD.innerHTML)]);
  doc.getElementById('regRcaEdCuenta').value = 'Si';
  respuestas.push(Respuesta(409, { error: 'El Problem esta Cerrado.', tipo: 'ProblemCerrado', guardada: false }));
  await det.guardar();
  Check('D8 409: se dice el error del servidor; Si no manda motivo', [true, { folio: 'PRB 2026-000001', rca_cuenta: 'Si' }],
    [/El Problem esta Cerrado/.test(doc.getElementById('regRcaMsg').innerHTML), pedidas[pedidas.length - 1].campos]);
  respuestas.push(function () { return Promise.reject(new Error('red')); });
  await det.guardar();
  Check('D9 sin conexion: no se sabe si se guardo', true, /no se sabe si se guardó/.test(doc.getElementById('regRcaMsg').innerHTML));
  var tarde; respuestas.push(new Promise(function (ok) { tarde = ok; }));
  var p1 = det.mostrar({ folio: 'PRB 2026-000001' }, cajaD, true);
  respuestas.push(Respuesta(200, { disponible: true, codigo: 'PRB 2026-000009', rca_valor: 'Si', editable: true }));
  await det.mostrar({ folio: 'PRB 2026-000009' }, cajaD, true);
  tarde({ status: 200, json: function () { return Promise.resolve(abierto); } });
  await p1;
  Check('D10 respuesta vieja no pisa el Problem abierto despues', [true, false], [/value="Si" selected/.test(cajaD.innerHTML), /&lt;x&gt;/.test(cajaD.innerHTML)]);

  // ---------------- S ----------------
  function DetRev(o) {
    var d = { numero: 9, numero_texto: '#0000009', estado: 'ENVIADA', tipo: 'PRB', titulo: 'T', revision_disponible: true, crea_iniciativa: true,
      estados_problem: ['En Análisis'], eventos: [] };
    Object.keys(o || {}).forEach(function (k) { d[k] = o[k]; });
    return d;
  }
  Check('S1 campo solo con rca_problem', [true, false, false],
    [/id="snRcaCuenta"/.test(N.htmlDetalle(DetRev({ rca_problem: true }), true)), /snRcaCuenta/.test(N.htmlDetalle(DetRev({ rca_problem: false }), true)),
     /snRcaCuenta/.test(N.htmlDetalle(DetRev({ rca_problem: true, crea_iniciativa: false }), true))]);
  var docS = Documento(), envios = [], resp = [];
  var v = new N.RegistroSolicitudesNuevas(docS, function (url, op) {
    if (op && op.method === 'POST') envios.push(campos(op.body));
    var r = resp.shift(); return r || Respuesta(200, { solicitudes: [], total: 0 });
  });
  v.fijarRol('ADM');
  v.detalle = DetRev({ rca_problem: true });
  docS.getElementById('snEstado').value = 'En Análisis';
  docS.getElementById('snRcaCuenta').value = '';
  await v.aprobar();
  Check('S2 sin elegir RCA: no se envia y lo dice', [0, true], [envios.length, /Elige si cuenta con RCA/.test(docS.getElementById('snDetMsg').innerHTML)]);
  docS.getElementById('snRcaCuenta').value = 'No';
  docS.getElementById('snRcaExplicacion').value = ' Sin documento ';
  resp.push(Respuesta(200, { aprobada: true, codigo: 'PRB 2026-000010', rca_guardado: true }));
  await v.aprobar();
  Check('S3 No + motivo viajan con el Estado', { numero: '9', estado: 'En Análisis', rca_cuenta: 'No', rca_explicacion: 'Sin documento' }, envios[0]);
  v.detalle = DetRev({ rca_problem: false, tipo: 'ADO' });
  resp.push(Respuesta(200, { aprobada: true, codigo: 'ADO 2026-000011' }));
  await v.aprobar();
  Check('S4 sin rca_problem: no manda RCA', { numero: '9', estado: 'En Análisis' }, envios[1]);

  // ---------------- C ----------------
  var src = fs.readFileSync(path.join(raiz, 'admin', 'iniciativa-admin.js'), 'utf8');
  var cajaC = cargar(['admin/iniciativa-admin.js']);
  var Vista = cajaC.IniciativaAdmin.VistaCrearAdmin;
  var docC = Documento();
  var vc = Object.create(Vista.prototype);
  vc.doc = docC;
  vc.borrador = { esProblem: function () { return true; } };
  vc.fuenteValores = function () { return { rcaProblem: true }; };
  vc.pintarRcaAlta();
  Check('C1 Problem con rca_problem: se pide; motivo oculto', [false, true], [docC.getElementById('admRcaCuentaCampo').hidden, docC.getElementById('admRcaMotivoCampo').hidden]);
  Check('C2 sin elegir: error, nada viaja', true, !!vc.capturaRcaAlta().error);
  docC.getElementById('admRcaCuenta').value = 'No';
  docC.getElementById('admRcaExplicacion').value = '  porque si  ';
  vc.pintarRcaAlta();
  Check('C3 No: motivo visible; pares recortados', [false, [['rca_cuenta', 'No'], ['rca_explicacion', 'porque si']]],
    [docC.getElementById('admRcaMotivoCampo').hidden, vc.capturaRcaAlta().pares]);
  docC.getElementById('admRcaCuenta').value = 'Si';
  vc.pintarRcaAlta();
  Check('C4 Si: el motivo se oculta y se borra', [true, '', [['rca_cuenta', 'Si']]],
    [docC.getElementById('admRcaMotivoCampo').hidden, docC.getElementById('admRcaExplicacion').value, vc.capturaRcaAlta().pares]);
  vc.borrador = { esProblem: function () { return false; } };
  vc.pintarRcaAlta();
  Check('C5 otro tipo: no se pide, se olvida lo elegido, no viaja nada', [true, '', []],
    [docC.getElementById('admRcaCuentaCampo').hidden, docC.getElementById('admRcaCuenta').value, vc.capturaRcaAlta().pares]);
  vc.borrador = { esProblem: function () { return true; } };
  vc.fuenteValores = function () { return { rcaProblem: false }; };
  vc.pintarRcaAlta();
  Check('C6 sin sql/66: no se pide (Crear como antes)', [true, []], [docC.getElementById('admRcaCuentaCampo').hidden, vc.capturaRcaAlta().pares]);
  Check('C7 guardar no envia sin RCA elegido (capturaRcaAlta antes de enviarGestion)', true,
    /var rcaAlta = this\.capturaRcaAlta\(\);\s*if \(rcaAlta\.error\)[\s\S]*?return Promise\.resolve\(null\);[\s\S]*?enviarGestion\(pares/.test(src));

  // ---------------- H ----------------
  var pagina = fs.readFileSync(path.join(raiz, 'admin', 'iniciativas.html'), 'utf8');
  var iA = pagina.indexOf('<script src="rca-problem.js">'), iS = pagina.indexOf('<script src="solicitudes-nuevas.js">'), iP = pagina.indexOf('<script src="iniciativas.js">');
  Check('H1 rca-problem.js se carga antes de iniciativas.js', true, iA > 0 && iA < iP && iS > 0);
  Check('H2 Crear tiene el selector y el motivo', [true, true],
    [/<select id="admRcaCuenta">/.test(pagina), /<textarea id="admRcaExplicacion" rows="3" maxlength="2000">/.test(pagina)]);
  var pag = fs.readFileSync(path.join(raiz, 'admin', 'iniciativas.js'), 'utf8');
  Check('H3 la pagina monta el editor y pasa rca_problem a Crear', [true, true],
    [/this\.registro\.rcaProblem = new window\.RcaProblem\.RcaDetalle\(this\.doc, null\)/.test(pag), /rcaProblem: r\.rcaProblem === true/.test(pag)]);
  var reg = fs.readFileSync(path.join(raiz, 'admin', 'registro-iniciativas.js'), 'utf8');
  Check('H4 el detalle pinta #regRca solo con ADM y rca_problem', [true, true],
    [/'<div id="regRca" hidden><\/div>'/.test(reg), /this\.rcaProblem\.mostrar\(i, this\.\$\('regRca'\),\s*this\.rol === 'ADM' && !!\(this\.registro && this\.registro\.rcaProblem\)\)/.test(reg)]);

  console.log(fallos ? '\n' + fallos + ' FALLO(S)' : '\nOK: todo paso');
  process.exit(fallos ? 1 : 0);
})().catch(function (e) { console.log('FAIL  excepcion: ' + (e && e.stack || e)); process.exit(1); });
