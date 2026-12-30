// tools/tests/IncidentesNotificacionHeadlessSmoke.js - notificacion para Teams
// en un Chrome de verdad (tools/tests/BancoHeadless.js), con la pagina REAL
// incidentes/incidentes.html y un fetch de mentira.
//
//   T1-T3  registrar: el boton va arriba del detalle; el dialogo abre en
//          Inicio, listo para copiar; el formulario manda lo de siempre.
//   T4-T6  lo editado es lo que se copia (texto y HTML), sin ClipboardItem
//          por el evento copy, y si nada funciona queda seleccionado.
//   T7-T9  cambiar de tipo, Impacto y cerrar no pierden lo escrito ni piden o
//          guardan nada en el servidor; el refresco automatico no lo cierra.
//   T10    ya resuelto y reabierto desde la lista: Fin, con los avances escritos.
//   T11    supervisor: sin boton.
//
//   node tools\tests\IncidentesNotificacionHeadlessSmoke.js   # sale 0 si todo paso
//
// Sin Chrome instalado dice SKIP y sale 0. Otra ruta: CHROME=<ruta>.
'use strict';
var Banco = require('./BancoHeadless');

var fallos = 0;
function Check(caso, esperado, obtenido) {
  var e = JSON.stringify(esperado), o = JSON.stringify(obtenido);
  if (e !== o) fallos++;
  console.log((e === o ? 'PASS  ' : 'FAIL  ') + caso + (e === o ? '' : '  esperado=' + e + '  obtenido=' + o));
}
if (!Banco.CHROME) { console.log('SKIP  sin Chrome/Edge (CHROME=<ruta> para indicar otro)'); process.exit(0); }

function antes() {
  window.__pedidos = [];
  window.__inc = { IdIncidente: 7, Folio: 'INC-000007', Aplicacion: 'Control M', Ubicacion: 'General', TicketPadre: null, QuienNotifico: 'Monitoreo',
    Descripcion: 'Jobs <b>con</b> error.', Severidad: 'SEV1', SeveridadNombre: 'Crítica', Estado: 'ABIERTO', PuedeEditar: true, Version: 'A1',
    ImpactoNegocio: 'Venta por hora ✅', InicioImpactoUtc: '2026-12-08T14:00:00Z' };
  var sup = /sup=1/.test(location.search);
  window.fetch = function (u, o) {
    u = String(u);
    var j = {}, estado = 200;
    window.__pedidos.push((o && o.method || 'GET') + ' ' + u.split('/').pop());
    if (/incidentes_sesion/.test(u)) j = sup ? { rol: 'SUPERVISOR', permisos: { ver: true, crear: true } } : { rol: 'COORDINADOR', permisos: { ver: true, crear: true, verBitacoraHistorica: true } };
    else if (/incidentes_lista/.test(u)) j = { resumen: {}, catalogos: { severidades: [{ Codigo: 'SEV1', Nombre: 'Crítica' }], categorias: [{ Clave: 'RED', Nombre: 'Red' }] }, sugerencias: { APLICACION: ['Control M'] } };
    else if (/incidentes_guardar/.test(u)) { window.__alta = String(o.body); j = { idIncidente: 7, nuevo: true }; }
    else if (/incidentes_detalle/.test(u)) j = { incidente: window.__inc, afectados: [], participantes: [], eventos: [], bitacora: null };
    else if (/incidentes_historico\.ashx/.test(u)) j = { capturados: true, resumen: { Total: 1, Pagina: 1, Paginas: 1 }, registros: [{ IncidenteId: 7, Captura: true, Folio: 'INC-000007', Estado: 'En curso' }] };
    else { estado = 501; j = { error: 'sin datos' }; }
    return Promise.resolve({ ok: estado < 400, status: estado, text: function () { return Promise.resolve(JSON.stringify(j)); } });
  };
}

function sonda() {
  var R = [];
  function espera(ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); }
  function apunta(caso, v) { R.push([caso, v]); }
  function $(id) { return document.getElementById('inc-' + id); }
  function pon(id, v) { $(id).value = v; $(id).dispatchEvent(new Event('change', { bubbles: true })); }
  function tipo() { return document.querySelector('[name="inc-notif-tipo"]:checked').value; }
  function elegir(t) { document.querySelector('[name="inc-notif-tipo"][value="' + t + '"]').click(); }
  function escribir(de, a) { $('notif-texto').value = $('notif-texto').value.replace(de, a); $('notif-texto').dispatchEvent(new Event('input', { bubbles: true })); }
  function linea1() { return $('notif-texto').value.split('\n')[0]; }
  function portapapeles(v) { Object.defineProperty(navigator, 'clipboard', { value: v, configurable: true }); }
  (async function () {
    try {
      await espera(500);
      $('btn-nuevo').click();
      pon('al-estado', 'ABIERTO'); pon('al-severidad', 'SEV1'); pon('al-categoria', 'RED'); pon('al-aplicacion', 'Control M'); pon('al-inicio', '2026-12-08T08:00');
      $('alta-form').dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
      await espera(500);
      var q = new URLSearchParams(window.__alta || '');
      apunta('alta', [q.get('estado'), q.get('severidad'), q.get('aplicacion'), $('alta-ok').textContent]);
      var boton = $('det-cuerpo').querySelector('[data-teams]');
      apunta('boton', boton ? [boton.textContent, $('det-cuerpo').querySelector('button, dl') === boton] : null);
      if (!boton) throw new Error('sin boton');
      var antes = window.__pedidos.length;
      boton.click();
      apunta('abre', { abierto: $('notif').open, tipo: tipo(), linea1: linea1(), literal: $('notif-texto').value.indexOf('Descripción: Jobs <b>con</b> error.') > 0,
                       impacto: !$('notif-impacto-campo').hidden, foco: document.activeElement.id });

      // Clipboard API
      var puesto = null;
      window.ClipboardItem = function (d) { this.d = d; };
      portapapeles({ write: async function (l) { puesto = [await l[0].d['text/plain'].text(), await l[0].d['text/html'].text()]; } });
      escribir('Avances:\n\n', 'Avances:\n\n• Se escala con SQL.\n');
      $('notif-copiar').click();
      // Blob.text() va en tiempo real y espera() en el virtual: se espera al aviso.
      for (var n = 0; n < 200 && !$('notif-msg').textContent; n++) { await new Promise(function (ok) { var c = new MessageChannel(); c.port1.onmessage = ok; c.port2.postMessage(0); }); await espera(10); }
      apunta('copia', { igual: puesto && puesto[0] === $('notif-texto').value, editado: !!puesto && puesto[0].indexOf('• Se escala con SQL.') > 0,
                        html: !!puesto && /<strong>Avances:<\/strong><br><br>• Se escala con SQL\.<br>/.test(puesto[1]) && puesto[1].indexOf('&lt;b&gt;') > 0, msg: $('notif-msg').textContent });
      escribir('General', 'Tienda 680');
      apunta('mensajeSeVa', $('notif-msg').textContent);

      // Sin Clipboard API (http): evento copy
      portapapeles(undefined);
      var dt = null;
      document.execCommand = function () {
        var ev = new ClipboardEvent('copy', { clipboardData: new DataTransfer(), bubbles: true, cancelable: true });
        document.activeElement.dispatchEvent(ev);
        dt = [ev.clipboardData.getData('text/plain') === $('notif-texto').value, /^<div><strong>/.test(ev.clipboardData.getData('text/html')), ev.defaultPrevented];
        return true;
      };
      $('notif-copiar').click();
      await espera(50);
      apunta('respaldo', { dt: dt, msg: $('notif-msg').textContent.trim() });
      document.execCommand = function () { return false; };
      $('notif-copiar').click();
      await espera(50);
      var a = $('notif-texto');
      apunta('sinCopiar', [a.selectionEnd - a.selectionStart === a.value.length, /Ctrl\+C/.test($('notif-msg').textContent), $('notif-msg').classList.contains('inc-msg-error')]);

      // Tipo, Impacto y refresco
      elegir('SEGUIMIENTO');
      var seg = { linea1: linea1(), avances: a.value.indexOf('• Se escala con SQL.') > 0, lugar: a.value.indexOf('Tienda 680') > 0, impacto: $('notif-impacto').checked };
      $('notif-impacto').click();
      seg.sinImpacto = a.value.indexOf('Impacto') < 0;
      $('notif-impacto').click();
      seg.deVuelta = a.value.indexOf('Impacto:\n\nVenta por hora ✅\n\nAvances:') > 0;
      elegir('INFORMATIVO');
      seg.informativo = [linea1(), $('notif-impacto-campo').hidden];
      elegir('INICIO');
      apunta('tipos', seg);
      apunta('sinPedidos', window.__pedidos.length - antes);
      await window.TableroIncidentesModulo.refrescar();
      await espera(100);
      apunta('refresco', [$('notif').open, a.value.indexOf('• Se escala con SQL.') > 0]);
      $('notif-cerrar').click();
      $('det-cuerpo').querySelector('[data-teams]').click();
      apunta('reabre', [tipo(), a.value.indexOf('• Se escala con SQL.') > 0]);
      $('notif-restablecer').click();
      apunta('restablece', a.value.indexOf('Se escala con SQL') < 0);
      escribir('Avances:\n\n', 'Avances:\n\n• Se escala con SQL.\n');
      $('notif-cerrar').click();

      // Resuelto en la base y abierto desde la lista
      window.__inc = Object.assign({}, window.__inc, { Estado: 'RESUELTO', Version: 'A2', Solucion: 'Se reinicia el agente.', FinImpactoUtc: '2026-12-08T16:00:00Z' });
      document.querySelector('#inc-hist-tbody tr[data-captura="1"]').children[3].click();
      await espera(200);
      $('hist-detalle').querySelector('[data-teams]').click();
      apunta('fin', { tipo: tipo(), linea1: linea1(), escritos: a.value.indexOf('• Se escala con SQL.') > 0, solucion: a.value.indexOf('• Se reinicia el agente.') > 0,
                      hora: a.value.indexOf('Hora Fin de Incidente: 08/12/2026 10:00hrs') > 0, ultimo: /Hora de próximo estatus: Último Estatus$/.test(a.value) });
      apunta('guardados', window.__pedidos.filter(function (p) { return /^POST/.test(p); }));
    } catch (e) { apunta('error', String(e && e.stack || e)); }
    var pre = document.createElement('pre');
    pre.id = '__res';
    pre.textContent = JSON.stringify({ r: R });
    document.body.appendChild(pre);
  })();
}

var paginas = { '/incidentes/__notif.html': Banco.pagina('incidentes/incidentes.html', 'incidentes.js', '<script>(' + antes + ')();</script>\n', sonda) };
Banco.correr(paginas, ['/incidentes/__notif.html', '/incidentes/__notif.html?sup=1'], 20000).then(function (res) {
  var m = Banco.mapa(res[0]), s = Banco.mapa(res[1]);
  Check('sin errores en la sonda', undefined, m.error);
  Check('T1 el alta manda lo de siempre', ['ABIERTO', 'SEV1', 'Control M', 'Incidente registrado.'], m.alta);
  Check('T2 boton arriba del detalle recien registrado', ['Copiar formato para notificación de Teams', true], m.boton);
  Check('T3 abre en Inicio, critica con 🚨, texto literal, foco en copiar',
    { abierto: true, tipo: 'INICIO', linea1: '🚨 NOTIFICACION DE INICIO DE INCIDENTE', literal: true, impacto: false, foco: 'inc-notif-copiar' }, m.abre);
  Check('T4 se copia lo editado, en texto y HTML', { igual: true, editado: true, html: true, msg: 'Notificación copiada correctamente. Puedes pegarla en Microsoft Teams.' }, m.copia);
  Check('T4 editar despues borra el "copiada"', '', m.mensajeSeVa);
  Check('T5 sin Clipboard API: evento copy con los dos formatos', { dt: [true, true, true], msg: 'Notificación copiada correctamente' }, { dt: (m.respaldo || {}).dt, msg: ((m.respaldo || {}).msg || '').slice(0, 34) });
  Check('T6 si no se puede, queda seleccionado y lo dice', [true, true, true], m.sinCopiar);
  Check('T7 otro tipo conserva lo escrito y la severidad; Impacto se quita y regresa',
    { linea1: '🚨 NOTIFICACION DE SEGUIMIENTO DE INCIDENTE', avances: true, lugar: true, impacto: true, sinImpacto: true, deVuelta: true, informativo: ['ℹ️ INFORMATIVO', true] }, m.tipos);
  Check('T8 nada de esto pide ni guarda en el servidor', 0, m.sinPedidos);
  Check('T9 el refresco automatico no lo cierra ni borra', [true, true], m.refresco);
  Check('T9 cerrar y reabrir conserva; Restablecer descarta', [['INICIO', true], true], [m.reabre, m.restablece]);
  Check('T10 resuelto: Fin, misma severidad, avances escritos + solucion',
    { tipo: 'FIN', linea1: '🚨 NOTIFICACION DE FIN DE INCIDENTE', escritos: true, solucion: true, hora: true, ultimo: true }, m.fin);
  Check('un solo POST en todo el recorrido: el alta', ['POST incidentes_guardar.ashx?accion=crear'], m.guardados);
  Check('T11 supervisor registra pero no ve el boton', [['ABIERTO', 'SEV1', 'Control M', 'Incidente registrado.'], null], [s.alta, s.boton]);
  console.log(fallos ? 'FALLOS ' + fallos : 'TODO PASO');
  process.exit(fallos ? 1 : 0);
});
