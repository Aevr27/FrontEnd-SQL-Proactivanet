// tools/tests/IncidentesCausaMaHeadlessSmoke.js - "Causa de Modo Autónomo"
// (sql/76) en Incidentes. Es otra cosa que "Causa raíz y atribución"
// (IncidentesCausaHeadlessSmoke.js).
//
//   En un Chrome de verdad (tools/tests/BancoHeadless.js), con la pagina REAL
//   incidentes/incidentes.html y un fetch de mentira que guarda lo enviado:
//   F1-F6  alta: el campo sale solo con las tres aplicaciones (tambien
//          escritas con "Otros"), con las causas tal cual y en orden, sin
//          "Otro"; opcional; al cambiar a otra aplicacion se vacia.
//   E1-E6  editar un capturado: trae lo guardado; viaja solo lo cambiado; a
//          una aplicacion sin causa manda null; una causa inactiva guardada se
//          conserva y no se ofrece en otro incidente; detalle y cambios.
//   X1-X6  Excel: con las tres aplicaciones Categoria ofrece crit.Causa sin
//          "Otra"; con otra, lo de siempre; cambiar la aplicacion rehace la lista.
//   S1     base sin sql/76: ni campo ni cambio en el Excel.
//   H1-H5  Ehub: con sql/86 como las otras tres (alta, edicion, Excel); sin
//          ella, ni campo ni cambio en el Excel.
//
//   node tools\tests\IncidentesCausaMaHeadlessSmoke.js   # sale 0 si todo paso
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

var CAUSAS = ['Servidor|Disco dañado', 'Comunicaciones|Enlace caído', 'Energía|Falla de CFE'];

var ANTES = '<script>\n' +
  'window.__posts = [];\n' +
  'var __causas = /sin76=1/.test(location.search) ? null : ' + JSON.stringify(CAUSAS) + ', __ehub = /ehub=1/.test(location.search);\n' +
  'function __inc(id, app, causa) { var i = { IdIncidente: id, Folio: "INC-00000" + id, Titulo: "T" + id, Aplicacion: app, Severidad: "SEV2", SeveridadNombre: "Alta",\n' +
  '  Estado: "ABIERTO", Categoria: "RED", PuedeEditar: true, Version: "00000000000007D" + id, TipoRegistro: "INCIDENTES", InicioImpactoUtc: "2026-12-08T14:00:00Z" };\n' +
  '  if (__causas) i.CausaModoAutonomo = causa; return i; }\n' +
  'var __caps = { 1: __inc(1, "Modo Autónomo", "Comunicaciones|Enlace caído"), 2: __inc(2, "POS", null), 3: __inc(3, "Servidor TDA", "Servidor|Causa retirada"), 4: __inc(4, "Sucursal Aislada", null), 5: __inc(5, "Ehub", __ehub ? "Energía|Falla de CFE" : null) };\n' +
  'var __hist = { 11: ["MODO AUTONOMO", "/POS/Vieja"], 12: ["Sucursal Aislada", "Energía|Falla de CFE"], 13: ["Servidor TDA", null], 14: ["POS", "/POS/Cobro/Falla"], 15: ["Ehub", "eHub"], 16: ["Jobs de eHub", null] };\n' +
  'function __resp(estado, j) { return new Promise(function (r) { setTimeout(function () { r({ ok: estado < 400, status: estado,\n' +
  '  text: function () { return Promise.resolve(JSON.stringify(j)); }, json: function () { return Promise.resolve(j); } }); }, 10); }); }\n' +
  'window.fetch = function (u, o) { u = String(u && u.url || u); var id = Number((/[?&]id=(\\d+)/.exec(u) || [])[1]);\n' +
  '  if (/incidentes_sesion\\.ashx/.test(u)) return __resp(200, { rol: "COORDINADOR", permisos: { ver: true, crear: true, actualizar: true, verBitacoraHistorica: true } });\n' +
  '  if (/incidentes_lista\\.ashx/.test(u)) return __resp(200, { incidentes: [], resumen: { Total: 0 }, catalogos: { severidades: [{ Codigo: "SEV2", Nombre: "Alta" }], categorias: [{ Clave: "RED", Nombre: "Red" }] },\n' +
  '    sugerencias: { APLICACION: ["POS", "Modo Autónomo", "Sucursal Aislada", "Servidor TDA", "ehub", "Jobs de eHub", "AGLSEHUBDB"], CATEGORIA: ["Red"] },\n' +
  '    categoriasRuta: /rutas=1/.test(u) ? ["/POS/Cobro/Falla"] : undefined, causasModoAutonomo: /rutas=1/.test(u) ? __causas : undefined, causaEnEhub: /rutas=1/.test(u) ? __ehub : undefined });\n' +
  '  if (/incidentes_guardar\\.ashx/.test(u)) { var b = new URLSearchParams(String(o && o.body || ""));\n' +
  '    window.__posts.push({ accion: /accion=(\\w+)/.exec(u)[1], id: b.get("id"), causa: b.get("causa_modo_autonomo"), aplicacion: b.get("aplicacion"), cambios: b.get("cambios") });\n' +
  '    return __resp(200, { idIncidente: 1, nuevo: true, version: "00000000000007FF" }); }\n' +
  '  if (/incidentes_causa\\.ashx/.test(u)) return __resp(501, { error: "x", tipo: "SinMigracion" });\n' +
  '  if (/incidentes_detalle\\.ashx/.test(u)) return __resp(200, { incidente: __caps[id], afectados: [], participantes: [], bitacora: null,\n' +
  '    eventos: [{ IdEvento: 1, Evento: "ACTUALIZADO", Actor: "SORIANA\\\\T_IM", FechaUtc: "2026-12-10T18:00:00Z", Detalle: "Editado: causa de Modo Autónomo «Servidor|Disco dañado» → «Comunicaciones|Enlace caído»" }] });\n' +
  '  if (/incidentes_historico_detalle\\.ashx/.test(u)) return __resp(200, { registro: { IncidenteId: id, Aplicacion: __hist[id][0], Categoria: __hist[id][1], Estado: "Resuelto", Severidad: "S2",\n' +
  '    FechaInicio: "2026-03-10T10:00:00", Hoja: "2026", Fila: id, VersionEdicion: new Array(65).join("A") }, bitacora: true, editable: true, tickets: [],\n' +
  '    cambios: [{ IdCambio: 1, Campo: "CATEGORIA", Antes: "/POS/Vieja", Despues: "Energía|Falla de CFE", Actor: "SORIANA\\\\T_IM", FechaUtc: "2026-12-11T18:00:00" }] });\n' +
  '  if (/incidentes_historico\\.ashx/.test(u)) return __resp(200, { capturados: true, resumen: { Total: 11, Pagina: 1, Paginas: 1, PorPagina: 100, SinFecha: 0 },\n' +
  '    registros: [1, 2, 3, 4, 5].map(function (n) { return { IncidenteId: n, Captura: true, Folio: "INC-00000" + n, TipoRegistro: "INCIDENTES", FechaInicio: "2026-12-08T08:00:00" }; })\n' +
  '      .concat([11, 12, 13, 14, 15, 16].map(function (n) { return { IncidenteId: n, FechaInicio: "2026-03-10T10:00:00" }; })) });\n' +
  '  return __resp(500, { error: "sin datos en la prueba", tipo: "Error" }); };\n' +
  'Element.prototype.scrollIntoView = function () {};\n' +
  '</script>\n';

function sonda() {
  var R = [];
  function espera(ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); }
  function apunta(caso, v) { R.push([caso, v]); }
  function $(id) { return document.getElementById('inc-' + id); }
  function clic(el) { el.dispatchEvent(new MouseEvent('click', { bubbles: true })); }
  function pon(el, v) { el.value = v; el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true })); }
  function valores(sel) { return Array.prototype.map.call(sel.options, function (o) { return o.value; }); }
  function seVe(el) { return getComputedStyle(el).display !== 'none'; }
  function campo() { return [seVe($('al-causa-ma-campo')), $('al-causa-ma').value]; }
  function rotulo(sel) { return sel.closest('.dd').querySelector('.dd-valor').textContent; }
  function enviar(f) { f.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true })); }
  function ultimo() { return window.__posts[window.__posts.length - 1]; }
  function fila(cap, id) { return document.querySelector('#inc-hist-tbody tr.inc-hist-fila[data-id="' + id + '"]' + (cap ? '[data-captura="1"]' : ':not([data-captura])')); }
  async function abrir(cap, id) {
    if (fila(cap, id).classList.contains('abierta')) clic(fila(cap, id).children[3]);
    clic(fila(cap, id).children[3]); await espera(150);
  }
  async function editarCap(id) { await abrir(true, id); clic($('hist-detalle').querySelector('[data-editar-cap]')); await espera(60); }
  async function editarHist(id) { await abrir(false, id); clic($('hist-detalle').querySelector('[data-editar-hist]')); await espera(60); }
  function he(k) { return $('hist-detalle').querySelector('[data-campo="' + k + '"]'); }
  function dato(caja, t) {
    var dt = Array.prototype.filter.call(caja.querySelectorAll('dt'), function (x) { return x.textContent === t; })[0];
    return dt ? dt.nextElementSibling.textContent : null;
  }
  (async function () {
    try {
      await espera(1200);
      // ---- alta
      clic($('btn-nuevo'));
      await espera(60);
      var F = { sin: campo(), por: {} };
      ['Modo Autónomo', 'POS', 'Sucursal Aislada', 'Servidor TDA'].forEach(function (a) { pon($('al-aplicacion'), a); F.por[a] = campo()[0]; });
      F.opciones = valores($('al-causa-ma')); F.montado = $('al-causa-ma').hasAttribute('data-dd-montado');
      pon($('al-causa-ma'), 'Energía|Falla de CFE');
      F.elegida = [campo(), rotulo($('al-causa-ma'))];
      pon($('al-aplicacion'), 'Modo Autónomo'); F.entreElegibles = campo();
      pon($('al-aplicacion'), 'POS'); F.aOtra = [campo(), rotulo($('al-causa-ma'))];
      pon($('al-aplicacion'), 'Servidor TDA'); F.deVuelta = campo();
      pon($('al-aplicacion'), '__otro__'); F.otroVacio = campo()[0];
      pon($('al-aplicacion-otro'), 'sucursal AISLADA norte'); F.otroSi = campo()[0];
      pon($('al-aplicacion-otro'), 'Kiosco'); F.otroNo = campo()[0];
      apunta('alta', F);
      async function registrar(app, causa) {
        if ($('alta').hidden) { clic($('btn-nuevo')); await espera(60); }
        pon($('al-estado'), 'ABIERTO'); pon($('al-severidad'), 'SEV2'); pon($('al-categoria'), 'RED'); pon($('al-inicio'), '2026-12-08T08:00');
        if (causa) { pon($('al-aplicacion'), 'Modo Autónomo'); pon($('al-causa-ma'), causa); }
        pon($('al-aplicacion'), app);
        enviar($('alta-form')); await espera(300);
        return [ultimo().accion, ultimo().aplicacion, ultimo().causa];
      }
      apunta('envios', [await registrar('Servidor TDA', 'Servidor|Disco dañado'), await registrar('Modo Autónomo', null), await registrar('POS', 'Servidor|Disco dañado')]);
      clic($('btn-nuevo')); await espera(60);
      apunta('trasRegistrar', campo());
      clic($('alta-cerrar')); await espera(60);

      // ---- editar un capturado
      if (__causas) {
        await abrir(true, 1);
        var det = $('hist-detalle');
        apunta('detalle', [dato(det, 'Causa de Modo Autónomo'), det.textContent.indexOf('causa de Modo Autónomo «Servidor|Disco dañado» → «Comunicaciones|Enlace caído»') >= 0, det.textContent.indexOf('SORIANA\\T_IM') >= 0]);
        await editarCap(1);
        var E = { trae: campo(), rot: rotulo($('al-causa-ma')) }, n = window.__posts.length;
        enviar($('alta-form')); await espera(60);
        E.sinCambios = [$('alta-msg').textContent, window.__posts.length - n];
        pon($('al-causa-ma'), 'Servidor|Disco dañado');
        enviar($('alta-form')); await espera(300);
        E.cambio = [ultimo().accion, ultimo().id, ultimo().cambios];
        await editarCap(1);
        pon($('al-causa-ma'), ''); enviar($('alta-form')); await espera(300);
        E.vaciar = ultimo().cambios;
        await editarCap(1);
        pon($('al-aplicacion'), 'POS'); E.oculto = campo();
        enviar($('alta-form')); await espera(300);
        E.aOtra = JSON.parse(ultimo().cambios);
        await editarCap(2); E.noElegible = campo();
        pon($('al-aplicacion'), 'Sucursal Aislada'); pon($('al-causa-ma'), 'Energía|Falla de CFE');
        enviar($('alta-form')); await espera(300);
        E.aElegible = JSON.parse(ultimo().cambios);
        await editarCap(3); E.inactiva = [campo(), valores($('al-causa-ma')).length];
        pon($('al-titulo'), 'nuevo'); enviar($('alta-form')); await espera(300);
        E.inactivaSeQueda = ultimo().cambios;
        await editarCap(4); E.enOtroIncidente = [campo(), valores($('al-causa-ma'))];
        clic($('alta-cerrar')); await espera(60);
        await abrir(true, 2); E.detalleOtra = dato($('hist-detalle'), 'Causa de Modo Autónomo');
        await abrir(true, 4); E.detalleSinCausa = dato($('hist-detalle'), 'Causa de Modo Autónomo');
        apunta('editar', E);
      } else {
        await abrir(true, 1);
        apunta('detalleSin76', dato($('hist-detalle'), 'Causa de Modo Autónomo'));
      }

      // ---- Excel
      var X = {};
      for (var id = 11; id <= 14; id++) { await editarHist(id); X[id] = [valores(he('CATEGORIA')), he('CATEGORIA').value, he('CATEGORIA').hasAttribute('data-dd-montado')]; }
      await editarHist(11);
      pon(he('CATEGORIA'), 'Servidor|Disco dañado');
      enviar($('hist-detalle').querySelector('form')); await espera(300);
      X.guardar = [ultimo().accion, ultimo().id, ultimo().cambios];
      await abrir(false, 12);
      X.cambios = /Categoría.*T_IM.*\/POS\/Vieja → Energía\|Falla de CFE/.test($('hist-detalle').textContent);
      await editarHist(14);
      pon(he('CATEGORIA'), '__otro__');
      var otra = $('hist-detalle').querySelector('[data-otro-de="CATEGORIA"]');
      otra.value = 'a mano';
      var otraAntes = otra.hidden;
      pon(he('APLICACION'), 'Modo Autónomo'); await espera(30);
      X.aElegible = [valores(he('CATEGORIA')), he('CATEGORIA').value, otraAntes, otra.hidden, otra.value, rotulo(he('CATEGORIA'))];
      pon(he('CATEGORIA'), 'Energía|Falla de CFE');
      pon(he('APLICACION'), 'Servidor TDA'); await espera(30); X.entreElegibles = he('CATEGORIA').value;
      pon(he('APLICACION'), 'POS'); await espera(30); X.deVuelta = [valores(he('CATEGORIA')), he('CATEGORIA').value];
      pon(he('APLICACION'), '__otro__');
      var apOtra = $('hist-detalle').querySelector('[data-otro-de="APLICACION"]');
      apOtra.value = 'Tienda aislada'; apOtra.dispatchEvent(new Event('input', { bubbles: true })); await espera(30);
      X.escrita = valores(he('CATEGORIA')).indexOf('__otro__') < 0;
      apunta('excel', X);

      // ---- Ehub
      var H = {};
      clic($('btn-nuevo')); await espera(60);
      pon($('al-aplicacion'), 'ehub'); H.campo = campo()[0];
      pon($('al-aplicacion'), 'Jobs de eHub'); H.jobs = campo()[0];
      pon($('al-aplicacion'), 'AGLSEHUBDB'); H.agls = campo()[0];
      H.envio = await registrar('ehub', 'Servidor|Disco dañado');
      await abrir(true, 5); H.detalle = dato($('hist-detalle'), 'Causa de Modo Autónomo');
      await editarCap(5); H.editar = campo();
      pon($('al-aplicacion'), 'POS'); H.aOtra = campo();
      pon($('al-titulo'), 'x'); enviar($('alta-form')); await espera(300);
      H.cambios = JSON.parse(ultimo().cambios);
      await editarHist(15); H.excel = [valores(he('CATEGORIA')), he('CATEGORIA').value];
      pon(he('APLICACION'), 'Jobs de eHub'); await espera(30); H.excelJobs = valores(he('CATEGORIA')).indexOf('__otro__') > 0;
      await editarHist(16); H.jobsExcel = valores(he('CATEGORIA'));
      apunta('ehub', H);
    } catch (e) { apunta('error-sonda', String(e && e.stack || e)); }
    var pre = document.createElement('pre'); pre.id = '__res';
    pre.textContent = JSON.stringify({ r: R }); document.body.appendChild(pre);
  })();
}

var paginas = { '/incidentes/__ma.html': Banco.pagina('incidentes/incidentes.html', 'incidentes.js', ANTES, sonda) };
Banco.correr(paginas, ['/incidentes/__ma.html', '/incidentes/__ma.html?sin76=1', '/incidentes/__ma.html?ehub=1'], 60000).then(function (res) {
  var C = Banco.mapa(res[0]), N = Banco.mapa(res[1]), H = Banco.mapa(res[2]);
  [C, N, H].forEach(function (m) { if (!Object.keys(m).length || m['error-sonda']) { fallos++; console.log('FAIL  sonda: ' + (m['error-sonda'] || 'sin resultado')); } });
  var conCausas = [''].concat(CAUSAS), a = C.alta || {}, e = C.editar || {}, x = C.excel || {}, n = N.excel || {};
  Check('F1 alta: el campo sale solo con Modo Autónomo, Sucursal Aislada y Servidor TDA', { sin: [false, ''], por: { 'Modo Autónomo': true, POS: false, 'Sucursal Aislada': true, 'Servidor TDA': true } }, { sin: a.sin, por: a.por });
  Check('F2 causas tal cual y en el orden del catálogo, sin "Otro", con el desplegable del tablero', [conCausas, true, [[true, 'Energía|Falla de CFE'], 'Energía|Falla de CFE']], [a.opciones, a.montado, a.elegida]);
  Check('F3 entre dos elegibles se conserva; con otra se vacía y no regresa', [[true, 'Energía|Falla de CFE'], [[false, ''], '—'], [true, '']], [a.entreElegibles, a.aOtra, a.deVuelta]);
  Check('F4 aplicación escrita con "Otros": también cuenta', [false, true, false], [a.otroVacio, a.otroSi, a.otroNo]);
  Check('F5 al registrar: con causa, sin causa (opcional) y con otra aplicación (vacía)',
    [['crear', 'Servidor TDA', 'Servidor|Disco dañado'], ['crear', 'Modo Autónomo', ''], ['crear', 'POS', '']], C.envios);
  Check('F6 el siguiente alta empieza limpio', [false, ''], C.trasRegistrar);
  Check('E1 detalle: la causa, y su cambio con anterior, nueva y quién', ['Comunicaciones|Enlace caído', true, true], C.detalle);
  Check('E2 editar trae lo guardado; sin cambios no manda nada', [[true, 'Comunicaciones|Enlace caído'], 'Comunicaciones|Enlace caído', ['No cambiaste nada.', 0]], [e.trae, e.rot, e.sinCambios]);
  Check('E3 viaja solo la causa; vaciarla manda null', [['editar', '1', '{"CAUSA_MODO_AUTONOMO":"Servidor|Disco dañado"}'], '{"CAUSA_MODO_AUTONOMO":null}'], [e.cambio, e.vaciar]);
  Check('E4 de elegible a no elegible manda null; de no elegible a elegible, la causa', [[false, ''], { APLICACION: 'POS', CAUSA_MODO_AUTONOMO: null }, [false, ''], { APLICACION: 'Sucursal Aislada', CAUSA_MODO_AUTONOMO: 'Energía|Falla de CFE' }],
    [e.oculto, e.aOtra, e.noElegible, e.aElegible]);
  Check('E5 una causa guardada ya inactiva se ve y se conserva; en otro incidente no se ofrece', [[[true, 'Servidor|Causa retirada'], 5], '{"TITULO":"nuevo"}', [[true, ''], conCausas]], [e.inactiva, e.inactivaSeQueda, e.enOtroIncidente]);
  Check('E6 detalle: otra aplicación sin el renglón; elegible sin causa, guion', [null, '—'], [e.detalleOtra, e.detalleSinCausa]);
  Check('X1 Excel, las tres aplicaciones: Categoría = crit.Causa en orden, sin "Otra"; lo guardado sigue a la vista',
    [[['', '/POS/Vieja'].concat(CAUSAS), '/POS/Vieja', true], [conCausas, 'Energía|Falla de CFE', true], [conCausas, '', true]], [x[11], x[12], x[13]]);
  Check('X2 Excel, otra aplicación: rutas, lo usado y "Otra", como siempre', [['', '/POS/Cobro/Falla', 'Red', '__otro__'], '/POS/Cobro/Falla', true], x[14]);
  Check('X3 Excel: guarda el texto exacto en CATEGORIA', ['editar_historico', '11', '{"CATEGORIA":"Servidor|Disco dañado"}'], x.guardar);
  Check('X4 Excel: el cambio de Categoría se ve con quién, antes y después', true, x.cambios);
  Check('X5 Excel: al pasar a Modo Autónomo se rehace la lista, "Otra" se cierra y vuelve lo guardado',
    [['', '/POS/Cobro/Falla'].concat(CAUSAS), '/POS/Cobro/Falla', false, true, '', 'POS › Cobro › Falla'], x.aElegible);
  Check('X6 Excel: entre elegibles se conserva lo elegido; de vuelta a POS, la lista de siempre; aplicación escrita también cuenta',
    ['Energía|Falla de CFE', [['', '/POS/Cobro/Falla', 'Red', '__otro__'], '/POS/Cobro/Falla'], true], [x.entreElegibles, x.deVuelta, x.escrita]);
  Check('S1 base sin sql/76: sin campo, sin renglón y el Excel como antes', [{ 'Modo Autónomo': false, POS: false, 'Sucursal Aislada': false, 'Servidor TDA': false }, null, true, false],
    [(N.alta || {}).por, N.detalleSin76, ['11', '12', '13', '14'].every(function (k) { return n[k] && n[k][0].indexOf('__otro__') > 0; }), n.escrita]);
  var s = C.ehub || {}, h = H.ehub || {}, libre = ['', 'eHub', '/POS/Cobro/Falla', 'Red', '__otro__'];
  Check('H1 con sql/86: el campo sale con Ehub y AGLSEHUBDB, no con Jobs de eHub; al registrar viaja la causa', [true, true, false, ['crear', 'ehub', 'Servidor|Disco dañado']], [h.campo, h.agls, h.jobs, h.envio]);
  Check('H2 con sql/86: detalle y edición; al cambiar de aplicación se vacía y viaja null', ['Energía|Falla de CFE', [true, 'Energía|Falla de CFE'], [false, ''], { TITULO: 'x', APLICACION: 'POS', CAUSA_MODO_AUTONOMO: null }],
    [h.detalle, h.editar, h.aOtra, h.cambios]);
  Check('H3 con sql/86: Excel de Ehub = crit.Causa sin "Otra" (lo guardado a la vista); Jobs de eHub como siempre',
    [[['', 'eHub'].concat(CAUSAS), 'eHub'], true, ['', '/POS/Cobro/Falla', 'Red', '__otro__']], [h.excel, h.excelJobs, h.jobsExcel]);
  Check('H4 sin sql/86: Ehub y AGLSEHUBDB sin campo, sin renglón, no manda causa y el Excel como antes', [false, false, ['crear', 'ehub', ''], null, [false, ''], { TITULO: 'x', APLICACION: 'POS' }, [libre, 'eHub']],
    [s.campo, s.agls, s.envio, s.detalle, s.editar, s.cambios, s.excel]);
  Check('H5 con sql/86 las otras aplicaciones siguen igual', [C.alta, C.envios, C.editar, C.excel], [H.alta, H.envios, H.editar, H.excel]);
  console.log(fallos ? fallos + ' FALLO(S)' : 'TODO PASO');
  process.exit(fallos ? 1 : 0);
});
