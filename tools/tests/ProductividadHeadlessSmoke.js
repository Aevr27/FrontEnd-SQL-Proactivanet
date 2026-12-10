// tools/tests/ProductividadHeadlessSmoke.js - la pagina REAL
// productividad/productividad.html en un Chrome de verdad
// (tools/tests/BancoHeadless.js), con un fetch de mentira para los handlers.
//
//   P1-P4  marcas: preparacion y calidad por separado; solo READY+COMPLETO
//          sin "Provisional"; IM por nombre, no por valor.
//   S1-S3  secciones por rol: el agente no ve padron, turnos ni auditoria;
//          el ADMIN si. Sin rol: aviso y nada mas.
//   A1-A3  alta de actividad: solo las del rol de negocio; bloques de 15
//          minutos antes de enviar; lo enviado es JSON con token y el mismo
//          token en el reintento.
//
//   node tools\tests\ProductividadHeadlessSmoke.js   # sale 0 si todo paso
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

var ANTES = '<script>\n' +
  'window.__envios = []; window.__errores = [];\n' +
  'window.addEventListener("error", function (e) { window.__errores.push(String(e.message)); });\n' +
  'var __rol = (/rol=([A-Z]+)/.exec(location.search) || [])[1] || null;\n' +
  'function __resp(estado, j) { return new Promise(function (r) { setTimeout(function () { r({ ok: estado < 400, status: estado,\n' +
  '  text: function () { return Promise.resolve(JSON.stringify(j)); }, json: function () { return Promise.resolve(j); } }); }, 10); }); }\n' +
  'var __cat = [\n' +
  '  { Codigo: "SD.SLA", Area: "SD", Nombre: "SLA", Formula: "f", Preparacion: "READY", Unidad: "PCT" },\n' +
  '  { Codigo: "SD.FLR", Area: "SD", Nombre: "FLR", Formula: "f", Preparacion: "PARTIAL", Unidad: "PCT" },\n' +
  '  { Codigo: "IM.CARGA", Area: "IM", Nombre: "Carga", Formula: "f", Preparacion: "PARTIAL", Unidad: "RAZON" },\n' +
  '  { Codigo: "IM.HIJOS", Area: "IM", Nombre: "Hijos", Formula: "f", Preparacion: "BLOCKED", Unidad: "PCT" } ];\n' +
  'var __acts = [ { Codigo: "COO-01", Nombre: "Reunion", Unidad: "reunion", ConDuracion: true, EvidenciaTipo: "DOCUMENTO", EvidenciaTexto: "Minuta", Roles: "SD,SUP" },\n' +
  '  { Codigo: "CAL-01", Nombre: "Auditoria", Unidad: "tickets", ConDuracion: true, EvidenciaTipo: "LISTA_FOLIOS", EvidenciaTexto: "Folios", Roles: "SUP" } ];\n' +
  'window.fetch = function (u, o) { u = String(u && u.url || u);\n' +
  '  if (/productividad_sesion\\.ashx/.test(u)) return __resp(200, { habilitado: true, usuario: "X", rol: __rol,\n' +
  '    persona: __rol ? { id: 1, nombre: "Uno", rolNegocio: __rol === "ADMIN" ? null : "SD" } : null, hoy: "2026-12-10",\n' +
  '    actividades: __acts, resultados: [], kpis: __cat, equipo: [] });\n' +
  '  if (/productividad_kpis\\.ashx/.test(u)) return __resp(200, { contexto: { PostMedido: false, EstandarOmision: 10 }, detalle: [], sinAlias: [], estandares: [], kpis: [\n' +
  '    { Kpi: "SD.SLA", Ambito: "PERSONA", Clave: "SD", PersonaId: 1, Nombre: "Uno", Valor: 0.9, Numerador: 9, Denominador: 10, Calidad: "COMPLETO" },\n' +
  '    { Kpi: "SD.SLA", Ambito: "PERSONA", Clave: "SD", PersonaId: 2, Nombre: "Dos", Valor: 0.5, Numerador: 1, Denominador: 2, Calidad: "PARCIAL" },\n' +
  '    { Kpi: "SD.FLR", Ambito: "GRUPO", Clave: "Service Desk", Valor: 0.7, Numerador: 7, Denominador: 10, Calidad: "COMPLETO" },\n' +
  '    { Kpi: "IM.CARGA", Ambito: "PERSONA", Clave: "AMBAS", PersonaId: 5, Nombre: "Zoe", Valor: 30, Calidad: "PARCIAL" },\n' +
  '    { Kpi: "IM.CARGA", Ambito: "PERSONA", Clave: "AMBAS", PersonaId: 4, Nombre: "Ana", Valor: 2, Calidad: "PARCIAL" },\n' +
  '    { Kpi: "IM.HIJOS", Ambito: "GLOBAL", Clave: "AMBAS", Calidad: "SIN_DATOS", Nota: "Bloqueado" } ] });\n' +
  '  if (/productividad_registro\\.ashx/.test(u)) { if (o && o.method === "POST") { window.__envios.push(o); return __resp(500, { error: "falla de red", tipo: "Error" }); }\n' +
  '    return __resp(200, { actividades: [] }); }\n' +
  '  if (/productividad_admin\\.ashx/.test(u)) return __resp(200, { personas: [], alias: [], roles: [], equipos: [], sugerencias: [], eventos: [], estandares: [], parametros: [] });\n' +
  '  return __resp(500, { error: "sin datos en la prueba", tipo: "Error" }); };\n' +
  '</script>\n';

function sonda() {
  var R = [];
  function espera(ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); }
  function apunta(caso, v) { R.push([caso, v]); }
  function $(id) { return document.getElementById('prd-' + id); }
  function visible(sel) { var n = document.querySelector(sel); return !!n && !n.hidden; }
  (async function () {
    try {
      await espera(600);
      apunta('error', $('error').hidden ? null : $('error-msg').textContent);
      apunta('secciones', $('secciones').hidden ? [] : Array.prototype.filter.call(document.querySelectorAll('[data-seccion]'), function (b) { return !b.hidden; })
        .map(function (b) { return b.getAttribute('data-seccion'); }));
      var kpis = Array.prototype.map.call(document.querySelectorAll('.prd-kpi'), function (k) {
        return { nombre: k.querySelector('h4').textContent, prep: k.querySelector('.prd-prep').textContent,
                 filas: Array.prototype.map.call(k.querySelectorAll('tbody tr'), function (tr) {
                   return [tr.cells[0].textContent, tr.cells[2].textContent.trim(), tr.classList.contains('prd-prov'), !!tr.querySelector('.prd-prov-marca')]; }) };
      });
      apunta('kpis', kpis);
      apunta('contexto', $('contexto').textContent);
      apunta('acts', Array.prototype.map.call($('a-codigo').options, function (o) { return o.value; }));
      if (!$('alta').hidden) {
        $('a-codigo').value = 'COO-01'; $('a-codigo').dispatchEvent(new Event('change'));
        $('a-inicio').value = '09:10'; $('a-fin').value = '10:00';
        $('alta').dispatchEvent(new Event('submit', { cancelable: true }));
        await espera(100);
        apunta('bloque', [$('alta-msg').textContent, window.__envios.length]);
        $('a-inicio').value = '09:00';
        $('alta').dispatchEvent(new Event('submit', { cancelable: true }));
        await espera(200);
        $('alta').dispatchEvent(new Event('submit', { cancelable: true }));
        await espera(200);
        var b = window.__envios.map(function (o) { return JSON.parse(o.body); });
        apunta('envio', { n: b.length, json: (window.__envios[0] || { headers: {} }).headers['Content-Type'], accion: b[0] && b[0].accion,
          inicio: b[0] && b[0].inicio, mismoToken: b.length === 2 && b[0].token === b[1].token && /^[0-9a-f-]{36}$/.test(b[0].token) });
      }
      apunta('errores', window.__errores);
    } catch (e) { apunta('error-sonda', String(e && e.stack || e)); }
    var pre = document.createElement('pre'); pre.id = '__res';
    pre.textContent = JSON.stringify({ r: R }); document.body.appendChild(pre);
  })();
}

var paginas = { '/productividad/__banco.html': Banco.pagina('productividad/productividad.html', 'productividad.js', ANTES, sonda) };
Banco.correr(paginas, ['/productividad/__banco.html?rol=AGENTE', '/productividad/__banco.html?rol=ADMIN', '/productividad/__banco.html']).then(function (res) {
  var A = Banco.mapa(res[0]), D = Banco.mapa(res[1]), N = Banco.mapa(res[2]);
  [['agente', res[0], A], ['admin', res[1], D], ['sin rol', res[2], N]].forEach(function (x) {
    if (!x[1]) { fallos++; console.log('ERROR sin resultado de la sonda (' + x[0] + ')'); }
    if (x[2]['error-sonda']) { fallos++; console.log('ERROR en la sonda (' + x[0] + '): ' + x[2]['error-sonda']); }
  });
  var k = A.kpis || [];
  Check('P1 preparacion en cada KPI, con su texto', ['SLA:Listo', 'FLR:Parcial', 'Carga:Parcial', 'Hijos:Bloqueado'], k.map(function (x) { return x.nombre + ':' + x.prep; }));
  Check('P2 READY+COMPLETO sin marca; READY+PARCIAL provisional', [['Dos', '50 %', true, true], ['Uno', '90 %', false, false]], (k[0] || {}).filas);
  Check('P3 PARTIAL completo sigue provisional', [['Grupo Service Desk', '70 %', true, true]], (k[1] || {}).filas);
  Check('P4 IM por nombre, no por valor', ['Ana', 'Zoe'], ((k[2] || {}).filas || []).map(function (f) { return f[0]; }));
  Check('P5 aviso de post-llamada sin medir', true, /no está medido/.test(A.contexto || ''));
  Check('S1 agente: sin padron, turnos ni auditoria', ['kpis', 'registro', 'periodos'], A.secciones);
  Check('S2 admin: todas', ['kpis', 'registro', 'disponibilidad', 'auditoria', 'periodos', 'admin'], D.secciones);
  Check('S3 sin rol: aviso y sin secciones', [true, []], [/no tiene un rol/.test(N.error || ''), N.secciones]);
  Check('A1 agente SD: solo sus actividades', ['', 'COO-01'], A.acts);
  Check('A1b admin sin rol de negocio: no registra', [''], D.acts);
  Check('A2 fuera de bloque de 15: aviso y no se envia', [true, 0], [/15 minutos/.test((A.bloque || [])[0] || ''), (A.bloque || [])[1]]);
  Check('A3 JSON con token; el reintento lleva el mismo', { n: 2, json: 'application/json', accion: 'crear', inicio: '09:00', mismoToken: true }, A.envio);
  Check('E sin errores de JavaScript', [[], [], []], [A.errores, D.errores, N.errores]);
  console.log(fallos ? fallos + ' FALLO(S)' : 'TODO PASO');
  process.exit(fallos ? 1 : 0);
});
