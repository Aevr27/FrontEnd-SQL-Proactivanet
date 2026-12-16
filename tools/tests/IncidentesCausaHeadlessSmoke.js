// tools/tests/IncidentesCausaHeadlessSmoke.js - seccion "Causa raiz y
// atribucion" (inc.usp_Causa_*) del detalle de Incidentes.
//
//   P1-P5  lo puro (IncidentesVista): rotulos, dia aaaa-mm-dd, valores del
//          formulario, cambios (confirmar con la atribucion nueva), ligas.
//   En un Chrome de verdad (tools/tests/BancoHeadless.js), con la pagina
//   REAL incidentes/incidentes.html y un fetch de mentira con estado:
//   L1-L4  LECTOR: ve lo capturado sin Editar; sin capturar dice "sin
//          documentar"; un texto con HTML no se interpreta y una liga que
//          no es https no se vuelve enlace.
//   E1-E8  Incident manager: Editar con lo guardado; manda solo lo cambiado
//          (y CONFIRMADA al cambiar la atribucion confirmada); "No cambiaste
//          nada" sin pedir; error de validacion y conflicto 409 se quedan en
//          el formulario; Cancelar;
//          primera captura del Excel con version vacia.
//   S1-S4  sin seccion: registro de supervisor (ni se pide), base sin inc.usp_Causa_*
//          (501), Aplica false; un 500 avisa sin romper el detalle.
//
//   node tools\tests\IncidentesCausaHeadlessSmoke.js   # sale 0 si todo paso
//
// Sin Chrome instalado hace solo P y dice SKIP para lo demas.
'use strict';
var path = require('path');
var Banco = require('./BancoHeadless');
require(path.join(__dirname, '..', '..', 'incidentes', 'incidentes.js'));
var V = globalThis.IncidentesVista;

var fallos = 0;
function Check(caso, esperado, obtenido) {
  var e = JSON.stringify(esperado), o = JSON.stringify(obtenido);
  var ok = e === o;
  if (!ok) fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '  esperado=' + e + '  obtenido=' + o));
}

// ---- P lo puro
Check('P1 rotulos: lista, confirmada, vacio = guion', ['Pago con tarjeta (adquiriente)', 'Sí', 'No (indicio)', '—', 'RARO'],
  [V.rotuloCausa('COMPONENTE', 'TARJETAS'), V.rotuloCausa('CONFIRMADA', '1'), V.rotuloCausa('CONFIRMADA', '0'), V.rotuloCausa('SLA', null), V.rotuloCausa('SLA', 'RARO')]);
Check('P2 dia del RCA sin zona; otra forma = guion', ['01/12/2026', '—', '—'], [V.diaCausa('2026-12-01'), V.diaCausa('2026-12-01T00:00:00Z'), V.diaCausa(null)]);
var vals = V.valoresCausa({ Componente: 'TARJETAS', Confirmada: true, MinutosMonitoreo: 0, Transacciones: null });
Check('P3 valores del formulario: 0 se conserva, NULL vacio, confirmada 1/0', ['TARJETAS', '1', '0', '', '0'],
  [vals.COMPONENTE, vals.CONFIRMADA, vals.MINUTOS, vals.TRANSACCIONES, V.valoresCausa({}).CONFIRMADA]);
Check('P4 cambios: solo lo tocado; atribucion nueva con la casilla marcada lleva CONFIRMADA (desmarcada, 0); vaciar = null',
  [{ PROVEEDOR: 'Toka' }, { ATRIBUCION: 'SORIANA', CONFIRMADA: '1' }, { ATRIBUCION: 'SORIANA', CONFIRMADA: '0' }, { PROVEEDOR: null }, null],
  [V.cambiosCausa({ PROVEEDOR: 'EVO', CONFIRMADA: '1' }, { PROVEEDOR: 'Toka', CONFIRMADA: '1' }),
   V.cambiosCausa({ ATRIBUCION: 'PROVEEDOR', CONFIRMADA: '1' }, { ATRIBUCION: 'SORIANA', CONFIRMADA: '1' }),
   V.cambiosCausa({ ATRIBUCION: 'PROVEEDOR', CONFIRMADA: '1' }, { ATRIBUCION: 'SORIANA', CONFIRMADA: '0' }),
   V.cambiosCausa({ PROVEEDOR: 'EVO' }, { PROVEEDOR: '  ' }), V.cambiosCausa({ PROVEEDOR: 'EVO' }, { PROVEEDOR: 'EVO' })]);
Check('P5 solo https es enlace', [true, false, false, false],
  [V.ligaSegura('https://x.sharepoint.com/a'), V.ligaSegura('http://x.com'), V.ligaSegura('javascript:alert(1)'), V.ligaSegura('https://x.com/"onclick')]);

if (!Banco.CHROME) { console.log('SKIP  sin Chrome/Edge (CHROME=<ruta> para indicar otro)'); process.exit(fallos ? 1 : 0); }

var ANTES = '<script>\n' +
  'var __equipo = /equipo=1/.test(location.search);\n' +
  'window.__causaGet = []; window.__posts = [];\n' +
  'function __vacia() { return { Aplica: true, PuedeEditar: __equipo, Version: null, Confirmada: false, Componente: null, Atribucion: null, Proveedor: null,\n' +
  '  CausaRaiz: null, MinutosMonitoreo: null, Transacciones: null, FuenteTransacciones: null, Sla: null, SlaNota: null, Rca: null, RcaFecha: null, RcaLiga: null }; }\n' +
  'var __s7 = __vacia(); Object.assign(__s7, { Version: "00000000000000A1", Componente: "TARJETAS", Atribucion: "PROVEEDOR", Confirmada: true,\n' +
  '  ConfirmadaPor: "SORIANA\\\\T_IM", ConfirmadaUtc: "2026-12-10T18:00:00Z", Proveedor: "EVO", CausaRaiz: "Certificado vencido", Sla: "NO_CUMPLIO",\n' +
  '  Rca: "ENTREGADO", RcaFecha: "2026-12-01", RcaLiga: "https://soriana.sharepoint.com/rca/1", CreadoPor: "SORIANA\\\\T_IM", CreadoUtc: "2026-12-10T18:00:00Z" });\n' +
  'var __x12 = __vacia(); Object.assign(__x12, { Version: "00000000000000B1", CausaRaiz: "<img src=x onerror=\\"window.__xss=1\\">", Rca: "ENTREGADO",\n' +
  '  RcaLiga: "javascript:alert(1)", CreadoPor: "SORIANA\\\\T_IM", CreadoUtc: "2026-12-10T18:00:00Z" });\n' +
  'window.__causa = { "SITIO:7": { causa: __s7, cambios: [{ IdCambio: 2, Campo: "ATRIBUCION", Antes: null, Despues: "PROVEEDOR", Actor: "SORIANA\\\\T_IM", FechaUtc: "2026-12-10T18:00:00Z" },\n' +
  '  { IdCambio: 1, Campo: "CONFIRMADA", Antes: "0", Despues: "1", Actor: "SORIANA\\\\T_IM", FechaUtc: "2026-12-10T18:00:00Z" }] },\n' +
  '  "EXCEL:7": { causa: __vacia(), cambios: [] }, "EXCEL:11": { causa: Object.assign(__vacia(), { Aplica: false, PuedeEditar: false }), cambios: [] },\n' +
  '  "EXCEL:12": { causa: __x12, cambios: [] } };\n' +
  'var __col = { COMPONENTE: "Componente", ATRIBUCION: "Atribucion", CONFIRMADA: "Confirmada", PROVEEDOR: "Proveedor", CAUSA_RAIZ: "CausaRaiz", MINUTOS: "MinutosMonitoreo",\n' +
  '  TRANSACCIONES: "Transacciones", FUENTE_TRANSACCIONES: "FuenteTransacciones", SLA: "Sla", SLA_NOTA: "SlaNota", RCA: "Rca", RCA_FECHA: "RcaFecha", RCA_LIGA: "RcaLiga" };\n' +
  'function __resp(estado, j, ms) { return new Promise(function (r) { setTimeout(function () { r({ ok: estado < 400, status: estado,\n' +
  '  text: function () { return Promise.resolve(JSON.stringify(j)); }, json: function () { return Promise.resolve(j); } }); }, ms || 10); }); }\n' +
  'window.fetch = function (u, o) { u = String(u && u.url || u);\n' +
  '  if (/incidentes_sesion\\.ashx/.test(u)) return __resp(200, __equipo ? { rol: "COORDINADOR", permisos: { ver: true, crear: true, verBitacoraHistorica: true } } : { rol: "LECTOR", permisos: { ver: true } });\n' +
  '  if (/incidentes_lista\\.ashx/.test(u)) return __resp(200, { incidentes: [], resumen: { Total: 0 }, catalogos: { severidades: [], categorias: [] } });\n' +
  '  if (/incidentes_causa\\.ashx/.test(u) && /accion=guardar/.test(u)) { var b = new URLSearchParams(String(o && o.body || "")), k = b.get("origen") + ":" + b.get("id");\n' +
  '    window.__posts.push({ origen: b.get("origen"), id: b.get("id"), version: b.get("version"), cambios: b.get("cambios") });\n' +
  '    var c = JSON.parse(b.get("cambios"));\n' +
  '    if (c.PROVEEDOR === "ERROR") return __resp(400, { error: "Un valor no es válido: elige de la lista.", tipo: "SolicitudInvalida" });\n' +
  '    if (c.PROVEEDOR === "CHOQUE") { window.__causa[k].causa.Proveedor = "Lo del otro"; window.__causa[k].causa.Version = "00000000000000FF";\n' +
  '      return __resp(409, { error: "Otro usuario cambió la causa raíz de este registro: recarga el detalle.", tipo: "Desactualizado" }); }\n' +
  '    var d = window.__causa[k].causa; Object.keys(c).forEach(function (x) { d[__col[x]] = x === "CONFIRMADA" ? c[x] === "1" : x === "MINUTOS" || x === "TRANSACCIONES" ? (c[x] === null ? null : Number(c[x])) : c[x]; });\n' +
  '    d.Version = "00000000000000C" + window.__posts.length; d.CreadoPor = d.CreadoPor || "SORIANA\\\\T_COORD"; d.CreadoUtc = d.CreadoUtc || "2026-12-16T18:00:00Z";\n' +
  '    return __resp(200, { version: d.Version }); }\n' +
  '  if (/incidentes_causa\\.ashx/.test(u)) { var k2 = /origen=(\\w+)/.exec(u)[1] + ":" + /id=(\\d+)/.exec(u)[1]; window.__causaGet.push(k2);\n' +
  '    if (k2 === "EXCEL:9") return __resp(501, { error: "Esta función aún no está instalada en la base de datos.", tipo: "SinMigracion" });\n' +
  '    if (k2 === "EXCEL:10") return __resp(500, { error: "Error interno.", tipo: "Error" });\n' +
  '    return __resp(200, JSON.parse(JSON.stringify(window.__causa[k2]))); }\n' +
  '  if (/incidentes_detalle\\.ashx/.test(u)) { var id = Number(/id=(\\d+)/.exec(u)[1]);\n' +
  '    return __resp(200, { incidente: { IdIncidente: id, Folio: "INC-00000" + id, Titulo: "Caida eHUB", Aplicacion: "eHUB", Severidad: "SEV2", SeveridadNombre: "Alta",\n' +
  '      Estado: "RESUELTO", Categoria: "RED", PuedeEditar: __equipo, Version: "00000000000007D1", TipoRegistro: id === 8 ? "SUPERVISOR" : "INCIDENTES",\n' +
  '      InicioImpactoUtc: "2026-12-08T14:00:00Z", FinImpactoUtc: "2026-12-08T16:00:00Z", DuracionMin: 120 }, afectados: [], participantes: [], eventos: [] }); }\n' +
  '  if (/incidentes_historico_detalle\\.ashx/.test(u)) { var hid = Number(/id=(\\d+)/.exec(u)[1]);\n' +
  '    return __resp(200, { registro: { IncidenteId: hid, TiendaNombre: "Tienda " + hid, FechaInicio: "2026-03-10T10:00:00", Hoja: "2026", Fila: hid }, bitacora: false, editable: false, cambios: [], tickets: [] }); }\n' +
  '  if (/incidentes_historico\\.ashx/.test(u)) return __resp(200, { capturados: true, resumen: { Total: 7, Pagina: 1, Paginas: 1, PorPagina: 100, SinFecha: 0 }, registros: [\n' +
  '      { IncidenteId: 7, Captura: true, Folio: "INC-000007", TipoRegistro: "INCIDENTES", FechaInicio: "2026-12-08T08:00:00", Severidad: "S2", Estado: "Resuelto", Aplicacion: "eHUB" },\n' +
  '      { IncidenteId: 8, Captura: true, Folio: "INC-000008", TipoRegistro: "SUPERVISOR", FechaInicio: "2026-12-08T08:00:00", Severidad: "S3", Estado: "Resuelto", Aplicacion: "POS" }]\n' +
  '      .concat([7, 9, 10, 11, 12].map(function (n) { return { IncidenteId: n, FechaInicio: "2026-03-10T10:00:00", Severidad: "S2", Estado: "Resuelto", TiendaNombre: "Tienda " + n, Aplicacion: "eHUB" }; })) });\n' +
  '  return __resp(500, { error: "sin datos en la prueba", tipo: "Error" }); };\n' +
  'Element.prototype.scrollIntoView = function () {};\n' +
  '</script>\n';

function sonda() {
  var R = [];
  function espera(ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); }
  function apunta(caso, v) { R.push([caso, v]); }
  function $(id) { return document.getElementById('inc-' + id); }
  function clic(el) { el.dispatchEvent(new MouseEvent('click', { bubbles: true })); }
  function fila(cap, id) { return document.querySelector('#inc-hist-tbody tr.inc-hist-fila[data-id="' + id + '"]' + (cap ? '[data-captura="1"]' : ':not([data-captura])')); }
  async function abrir(cap, id) { clic(fila(cap, id).children[3]); await espera(250); }
  function sec() { return $('hist-detalle').querySelector('.inc-causa'); }
  function txt() { var s = sec(); return s ? s.textContent : null; }
  function campo(k) { return sec().querySelector('[data-campo="' + k + '"]'); }
  function pon(k, v) { var el = campo(k); if (el.type === 'checkbox') el.checked = v; else el.value = v; }
  function enviar() { sec().querySelector('form').dispatchEvent(new Event('submit', { bubbles: true, cancelable: true })); }
  function msg() { var m = sec().querySelector('[data-causa-msg]'); return m ? m.textContent : null; }
  (async function () {
    try {
      await espera(1500);
      $('h-texto').value = 'cap';
      $('hist-form').dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
      await espera(300);
      var equipo = /equipo=1/.test(location.search);

      await abrir(true, 7);
      var s = sec(), liga = s && s.querySelector('a[href]');
      apunta('capturado', { hay: !!s, titulo: !!s && txt().indexOf('Causa raíz y atribución') === 0,
        valores: ['Pago con tarjeta (adquiriente)', 'Proveedor', 'confirmada por SORIANA\\T_IM', 'EVO', 'Certificado vencido', 'No cumplió', 'Entregado · 01/12/2026', 'Cambios (2)']
          .filter(function (t) { return txt().indexOf(t) < 0; }),
        sinDato: txt().indexOf('Sin dato: el reporte usa la duración del incidente.') >= 0, liga: liga ? [liga.getAttribute('href'), liga.target, liga.rel] : null,
        editar: !!s.querySelector('[data-causa-editar]'), form: !!s.querySelector('form'), pedidos: window.__causaGet.slice() });

      if (equipo) {
        clic(sec().querySelector('[data-causa-editar]'));
        await espera(50);
        apunta('formulario', { componente: campo('COMPONENTE').value, atribucion: campo('ATRIBUCION').value, confirmada: campo('CONFIRMADA').checked,
          proveedor: campo('PROVEEDOR').value, minutos: campo('MINUTOS').value, fecha: campo('RCA_FECHA').value, tipoMinutos: campo('MINUTOS').type,
          opcionesSla: Array.prototype.map.call(campo('SLA').options, function (o) { return o.value; }), foco: document.activeElement === campo('COMPONENTE') });
        enviar();
        await espera(50);
        apunta('sinCambios', { msg: msg(), posts: window.__posts.length });
        pon('ATRIBUCION', 'SORIANA'); pon('PROVEEDOR', 'Toka');
        enviar();
        await espera(400);
        apunta('guardado', { post: window.__posts[0], lectura: !sec().querySelector('form'), toka: txt().indexOf('Toka') >= 0,
          soriana: txt().indexOf('Soriana') >= 0 });

        clic(sec().querySelector('[data-causa-editar]'));
        await espera(50);
        pon('PROVEEDOR', 'ERROR');
        enviar();
        await espera(200);
        apunta('invalido', { msg: msg(), error: sec().querySelector('[data-causa-msg]').classList.contains('inc-msg-error'), form: !!sec().querySelector('form'),
          libre: sec().querySelector('form').getAttribute('aria-busy') !== 'true', conservado: campo('PROVEEDOR').value });
        pon('PROVEEDOR', 'CHOQUE');
        enviar();
        await espera(200);
        apunta('conflicto', { msg: msg(), form: !!sec().querySelector('form'), version: window.__posts[2].version });
        pon('PROVEEDOR', 'NoSeGuarda');
        clic(sec().querySelector('[data-causa-cancelar]'));
        await espera(50);
        apunta('cancelar', { lectura: !sec().querySelector('form'), sinOtro: txt().indexOf('NoSeGuarda') < 0, posts: window.__posts.length });
      }

      var antes = window.__causaGet.length;
      await abrir(true, 8);
      apunta('supervisor', { seccion: !!sec(), pedido: window.__causaGet.slice(antes), detalle: $('hist-detalle').textContent.indexOf('INC-000008') >= 0 });

      await abrir(false, 7);
      apunta('vacia', { texto: txt(), capturar: !!sec().querySelector('[data-causa-editar]') && sec().querySelector('[data-causa-editar]').textContent });
      if (equipo) {
        clic(sec().querySelector('[data-causa-editar]'));
        await espera(50);
        apunta('vaciaForm', ['COMPONENTE', 'ATRIBUCION', 'PROVEEDOR', 'CAUSA_RAIZ', 'MINUTOS', 'TRANSACCIONES', 'FUENTE_TRANSACCIONES', 'SLA', 'SLA_NOTA', 'RCA', 'RCA_FECHA', 'RCA_LIGA']
          .map(function (k) { return campo(k).value; }).join('|') + '|' + campo('CONFIRMADA').checked);
        pon('MINUTOS', '30'); pon('TRANSACCIONES', '100'); pon('FUENTE_TRANSACCIONES', 'MONITOREO');
        enviar();
        await espera(400);
        var p = window.__posts[window.__posts.length - 1];
        apunta('primera', { post: p, lectura: !sec().querySelector('form'), minutos: txt().indexOf('Minutos de afectación30') >= 0,
          trx: txt().indexOf('100 Monitoreo del eHUB') >= 0, editar: sec().querySelector('[data-causa-editar]').textContent });
      }

      await abrir(false, 9);
      apunta('sinMigracion', { seccion: !!sec(), detalle: $('hist-detalle').textContent.indexOf('Procedencia') >= 0 });
      await abrir(false, 10);
      apunta('error500', { texto: txt(), detalle: $('hist-detalle').textContent.indexOf('Procedencia') >= 0 });
      await abrir(false, 11);
      apunta('noAplica', !!sec());
      await abrir(false, 12);
      apunta('seguro', { img: !!sec().querySelector('img'), xss: !!window.__xss, texto: txt().indexOf('<img src=x') >= 0, liga: !!sec().querySelector('a[href]'),
        entregado: txt().indexOf('Entregado') >= 0 });
    } catch (e) { apunta('error-sonda', String(e && e.stack || e)); }
    var pre = document.createElement('pre'); pre.id = '__res';
    pre.textContent = JSON.stringify({ r: R }); document.body.appendChild(pre);
  })();
}

var paginas = { '/incidentes/__causa.html': Banco.pagina('incidentes/incidentes.html', 'incidentes.js', ANTES, sonda) };
Banco.correr(paginas, ['/incidentes/__causa.html', '/incidentes/__causa.html?equipo=1'], 40000).then(function (res) {
  var L = Banco.mapa(res[0]), E = Banco.mapa(res[1]);
  if (L['error-sonda'] || E['error-sonda']) console.log('sonda: ' + (L['error-sonda'] || E['error-sonda']));
  var lec = L.capturado || {}, eq = E.capturado || {};
  Check('L1 LECTOR ve lo capturado: rotulos, confirmada por quien, dia del RCA, cambios', { hay: true, titulo: true, faltan: [], sinDato: true },
    { hay: lec.hay, titulo: lec.titulo, faltan: lec.valores, sinDato: lec.sinDato });
  Check('L2 LECTOR: sin Editar ni formulario; la liga https abre aparte', [false, false, ['https://soriana.sharepoint.com/rca/1', '_blank', 'noopener noreferrer']],
    [lec.editar, lec.form, lec.liga]);
  Check('L3 LECTOR sin capturar: "sin documentar", sin Capturar', { texto: 'Causa raíz y atribuciónSin capturar: en el reporte del eHUB sale como «sin documentar».', capturar: false }, L.vacia);
  Check('L4 un texto con HTML se ve como texto; liga que no es https no es enlace', { img: false, xss: false, texto: true, liga: false, entregado: true }, L.seguro);
  Check('E1 Incident manager: boton Editar; se pide solo la seccion de ese registro', [true, ['SITIO:7']], [eq.editar, eq.pedidos]);
  Check('E2 el formulario trae lo guardado; listas del ZIP; enteros como numero; foco en el primero',
    { componente: 'TARJETAS', atribucion: 'PROVEEDOR', confirmada: true, proveedor: 'EVO', minutos: '', fecha: '2026-12-01', tipoMinutos: 'number',
      opcionesSla: ['', 'CUMPLIO', 'NO_CUMPLIO', 'SIN_SLA', 'PENDIENTE'], foco: true }, E.formulario);
  Check('E3 sin cambios: avisa y no manda nada', { msg: 'No cambiaste nada.', posts: 0 }, E.sinCambios);
  Check('E4 guardar manda solo lo cambiado, CONFIRMADA por cambiar la atribucion confirmada, con la version; vuelve a la lectura con lo nuevo',
    { post: { origen: 'SITIO', id: '7', version: '00000000000000A1', cambios: '{"ATRIBUCION":"SORIANA","PROVEEDOR":"Toka","CONFIRMADA":"1"}' }, lectura: true, toka: true, soriana: true }, E.guardado);
  Check('E5 error de validacion: mensaje del servidor en el formulario, lo escrito se queda', { msg: 'Un valor no es válido: elige de la lista.', error: true, form: true, libre: true, conservado: 'ERROR' }, E.invalido);
  Check('E6 conflicto 409: mensaje y el formulario se queda',
    { msg: 'Otro usuario cambió la causa raíz de este registro: recarga el detalle.', form: true, version: '00000000000000C1' }, E.conflicto);
  Check('E7 Cancelar vuelve a la lectura sin guardar', { lectura: true, sinOtro: true, posts: 3 }, E.cancelar);
  Check('E8 Excel sin capturar: Capturar, formulario vacio (sin ceros), primera captura con version vacia',
    ['Capturar', '||||||||||||false', { origen: 'EXCEL', id: '7', version: '', cambios: '{"MINUTOS":"30","TRANSACCIONES":"100","FUENTE_TRANSACCIONES":"MONITOREO"}' }, true, true, true, 'Editar'],
    [(E.vacia || {}).capturar, E.vaciaForm, (E.primera || {}).post, (E.primera || {}).lectura, (E.primera || {}).minutos, (E.primera || {}).trx, (E.primera || {}).editar]);
  [['LECTOR', L], ['equipo', E]].forEach(function (x) {
    Check('S1 ' + x[0] + ': registro de supervisor sin seccion y sin pedirla', { seccion: false, pedido: [], detalle: true }, x[1].supervisor);
    Check('S2 ' + x[0] + ': base sin inc.usp_Causa_* (501): sin seccion, el detalle sigue', { seccion: false, detalle: true }, x[1].sinMigracion);
    Check('S3 ' + x[0] + ': error 500 avisa en la seccion sin romper el detalle', { texto: 'Causa raíz y atribuciónNo se pudo cargar: Error interno.', detalle: true }, x[1].error500);
    Check('S4 ' + x[0] + ': Aplica false = sin seccion', false, x[1].noAplica);
  });
  console.log(fallos ? fallos + ' FALLO(S)' : 'TODO PASO');
  process.exit(fallos ? 1 : 0);
});
