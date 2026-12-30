// tools/tests/ReasignacionesHeadlessSmoke.js - la pestaña Reasignaciones en un
// Chrome de verdad: suelta y embebida en dashboard.html. NO forma parte del
// sitio. Desde la raiz: node tools\tests\ReasignacionesHeadlessSmoke.js
// (CHROME=<ruta> si no esta en su sitio de siempre). Las respuestas son de
// mentira; el contrato con SQL lo prueba ReasignacionesContratoSmoke.cs.
'use strict';
var Banco = require('./BancoHeadless');
if (!Banco.CHROME) { console.log('SKIP  no hay Chrome'); process.exit(0); }

var fallos = 0;
function Check(caso, esperado, obtenido) {
  var e = JSON.stringify(esperado), o = JSON.stringify(obtenido), ok = e === o;
  if (!ok) fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '  esperado=' + e + '  obtenido=' + o));
}

var tickets = [];
for (var i = 1; i <= 60; i++) tickets.push({
  CodigoTicket: 'INC 2026-' + ('00000' + i).slice(-6), Estado: 'Cerrada', Prioridad: 'Media', Categoria: '/Redes/WiFi ' + (i % 4),
  LiderResolutor: i % 3 ? 'Ana' : null, GrupoResolutor: 'Campo', FechaFirmaSolucion: '2026-12-07T10:00:00',
  EstadoSLA: i % 2 ? 'Dentro SLA' : 'Fuera SLA', TotalMovimientos: 5, CambiosGrupo: i <= 30 ? 3 : 0, Regresos: 1,
  GrupoInicial: 'Soporte AMS', GrupoFinal: 'Soporte RETO',
});
tickets[59].Categoria = '<img src=x onerror="window.__xss=1">';
var BASE = {
  fechaInicio: '2026-12-08', fechaFin: '2026-12-22',
  kpi: { ResueltosConHistorialCompleto: 60, TicketsReasignados: 30, PorcentajeTicketsReasignados: 50,
    TicketsConRetornoGrupo: 12, ReasignadosEvaluablesSLA: 20, ReasignadosFueraSLA: 5, PorcentajeReasignadosFueraSLA: 25 },
  categorias: [{ Categoria: '/Redes/WiFi 1', TicketsResueltos: 15, TicketsReasignados: 8, PorcentajeTicketsReasignados: 53.33 },
    { Categoria: '/Redes/WiFi 2', TicketsResueltos: 15, TicketsReasignados: 8, PorcentajeTicketsReasignados: 53.33 }],
  distribucion: [['0', 30], ['1', 0], ['2', 0], ['3', 30], ['4', 0], ['5+', 0]].map(function (d) { return { Rango: d[0], Tickets: d[1] }; }),
  tickets: tickets, avisos: [], dataInfo: null,
};
function mov(orden, tipo, clase, go, gd, regreso) {
  return { Orden: orden, FechaEvento: '2026-12-07T1' + orden + ':00:00', TipoCambio: tipo, Clase: clase, EsRegreso: !!regreso, GrupoOrigen: go, GrupoDestino: gd,
    TecnicoOrigen: 'T1', TecnicoDestino: 'T2', RealizadoPor: 'M. Mendoza', MinutosAsignacionAnterior: orden === 1 ? null : 90 };
}
var DETALLE = {
  ticket: { CodigoTicket: 'INC', Estado: 'Cerrada', Categoria: '/Redes', Titulo: 'INTERNET <b>lento</b>', Descripcion: '<script>window.__xss=1</script>\nlinea 2',
    SolucionUsuario: '<img src=x onerror="window.__xss=1">', FechaRegistro: '2026-12-07T09:00:00', FechaEstimadaResolucion: null,
    FechaFirmaSolucion: '2026-12-14T18:00:00', FechaFirmaCierre: null, EstadoSLA: 'Dentro SLA' },
  resumen: { TotalMovimientos: 5, CambiosGrupo: 3, Regresos: 1 },
  movimientos: [mov(1, 'Asignacion inicial', 'inicial', null, 'Soporte AMS'), mov(2, 'Reasignacion grupo', 'grupo', 'Soporte AMS', 'Soporte RETO'),
    mov(3, 'Reasignacion tecnico', 'tecnico', 'Soporte RETO', 'Soporte RETO'), mov(4, 'Escalamiento', 'escalamiento', 'Soporte RETO', 'Campo'),
    mov(5, 'Reasignacion grupo', 'grupo', 'Campo', 'Soporte RETO', true)],
  regresosCoinciden: true,
};

// falla = error del tablero; vacio = sin tickets. El detalle del ticket 2 falla
// la primera vez, el del 3 no cuadra en regresos y el del 4 tarda.
var STUB = '<script>(function () { var B = ' + JSON.stringify(BASE) + ', D = ' + JSON.stringify(DETALLE).replace(/<\//g, '<\\/') + ', real = window.fetch;\n' +
  'window.__p = []; window.__falla = /falla=1/.test(location.search); window.__demora = 20; var veces = 0;\n' +
  'if (window.MockData) window.MockData.MOCK_DATA = true;\n' +
  'window.fetch = function (u) { u = String(u); if (u.indexOf(".ashx") < 0) return real.apply(this, arguments);\n' +
  '  var d = {}, estado = 200, ms = 20, c = function (o) { return JSON.parse(JSON.stringify(o)); };\n' +
  '  if (u.indexOf("backlog_catalogos") >= 0) d = { c1: ["Correo", "Redes"], grupos: ["Campo", "Mesa"], lideres: ["Ana", "Sin Torre"] };\n' +
  '  else if (u.indexOf("reasignaciones_detalle") >= 0) { __p.push(u); d = c(D); d.ticket.CodigoTicket = decodeURIComponent(u.split("ticket=")[1]);\n' +
  '    if (/000002$/.test(u) && !veces++) { estado = 500; d = { error: "Fallo de prueba." }; }\n' +
  '    if (/000003$/.test(u)) { d.regresosCoinciden = false; d.movimientos.forEach(function (m) { m.EsRegreso = false; }); }\n' +
  '    if (/000004$/.test(u)) ms = 400; }\n' +
  '  else if (u.indexOf("reasignaciones.ashx") >= 0) { __p.push(u); ms = __demora; d = c(B);\n' +
  '    if (/grupos=/.test(u)) { d.tickets = d.tickets.slice(0, 3); d.kpi = { ResueltosConHistorialCompleto: 3, TicketsReasignados: 3, PorcentajeTicketsReasignados: 100 }; }\n' +
  '    if (/vacio=1/.test(location.search)) { d.tickets = []; d.categorias = []; d.distribucion.forEach(function (x) { x.Tickets = 0; }); d.kpi = { ResueltosConHistorialCompleto: 0, TicketsReasignados: 0, PorcentajeTicketsReasignados: null }; }\n' +
  '    if (__falla) { estado = 500; d = { error: "Fallo de prueba." }; } }\n' +
  '  var txt = JSON.stringify(d);\n' +
  '  return new Promise(function (r) { setTimeout(function () { r({ ok: estado === 200, status: estado, text: function () { return Promise.resolve(txt); },\n' +
  '    json: function () { return Promise.resolve(JSON.parse(txt)); } }); }, ms); }); }; })();</script>\n';

function sonda() {
  var R = {}, errores = [];
  window.addEventListener('error', function (e) { errores.push(String(e.message)); });
  function $(id) { return document.getElementById('rea-' + id); }
  function espera(ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); }
  async function hasta(fn) { for (var t = 0; !fn() && t < 5000; t += 20) await espera(20); return !!fn(); }
  function qa(s) { return Array.prototype.slice.call(document.querySelectorAll(s)); }
  function txt(n) { return n ? n.textContent.trim() : null; }
  function pag() { return txt($('paginacion-txt')); }
  function cambiar(el, v, tipo) { el.value = v; el.dispatchEvent(new Event(tipo || 'change', { bubbles: true })); }
  function boton(codigo) { return qa('.rea-ticket').filter(function (b) { return b.textContent === codigo; })[0]; }
  function tablero() { return __p.filter(function (u) { return u.indexOf('detalle') < 0; }); }
  var M = null;
  async function abrir(n) { var b = boton('INC 2026-00000' + n); b.focus({ preventScroll: true }); b.click(); await hasta(function () { return document.querySelector('.rea-mov, #rea-m-cuerpo [role=alert]'); }); return b; }
  // Con temporizadores y no solo con el evento: sin ninguno pendiente, el reloj
  // virtual de Chrome salta al final y vuelca la pagina antes de que llegue.
  function cerrado() { var ya = false; $('modal').addEventListener('close', function () { ya = true; }, { once: true }); return (async function () { for (var t = 0; !ya && t < 3000; t++) await espera(4); if (!ya) throw new Error('no llego el close del modal'); })(); }
  async function cerrar() { var c = cerrado(); $('modal').close(); await c; }

  (async function () {
    try {
      await hasta(function () { return window.TableroReasignacionesModulo && $('kpis').textContent && !/Calculando/.test($('tabla').textContent); });
      M = window.TableroReasignacionesModulo;
      R.kpi = [txt(document.querySelector('#rea-kpis .val')), txt(document.querySelector('#rea-kpis .foot'))];
      R.kpis = qa('#rea-kpis .kpi').map(function (t) { return txt(t.querySelector('.lbl')) + '|' + txt(t.querySelector('.val')); });
      R.tabla = [txt($('tabla')).slice(0, 60), pag()];
      R.mensajes = [$('msg-categorias').hidden ? null : txt($('msg-categorias')), $('msg-distribucion').hidden ? null : txt($('msg-distribucion'))];
      R.error = [$('error').hidden, txt($('error-msg'))];
      if (location.search.indexOf('falla') >= 0) {
        window.__falla = false; $('reintentar').click();
        await hasta(function () { return $('error').hidden && pag(); });
        R.recuperado = pag();
      }
      if (!location.search && !location.hash) {
        R.columnas = qa('#rea-tabla th').length;
        var gc = Chart.getChart($('chart-categorias')), gd = Chart.getChart($('chart-distribucion'));
        R.graficas = [gc.options.indexAxis, gc.data.datasets[0].data, gc.options.plugins.tooltip.callbacks.title([{ dataIndex: 0 }]),
          gc.options.plugins.tooltip.callbacks.label({ dataIndex: 0 }), gd.data.labels, gd.data.datasets[0].data];

        $('f-solo').click(); R.solo = [pag(), txt(document.querySelector('#rea-kpis .val'))]; $('f-solo').click();
        cambiar($('f-buscar'), '000060', 'input'); await espera(260); R.buscar = [pag(), qa('#rea-tabla img').length];
        cambiar($('f-buscar'), 'nada de nada', 'input'); await espera(260); R.sinCoincidencia = txt($('tabla'));
        cambiar($('f-buscar'), '', 'input'); await espera(260);
        cambiar($('f-tamano'), '50'); R.cincuenta = pag(); cambiar($('f-tamano'), '25');

        // Ordenar: sobre todas las filas y no solo la pagina a la vista.
        var enc = function (c) { return document.querySelector('[data-orden="' + c + '"]'); };
        var primero = function () { return txt(document.querySelector('.rea-ticket')); };
        $('btn-next').click(); enc('CodigoTicket').click(); enc('CodigoTicket').click();
        R.orden = [primero(), pag(), enc('CodigoTicket').parentNode.getAttribute('aria-sort'), document.activeElement === enc('CodigoTicket'),
          qa('#rea-tabla th[aria-sort="none"]').length, qa('.rea-orden').length];
        await M.refrescar(); R.ordenTrasRefresco = primero();
        document.querySelector('.rea-ticket').click(); await hasta(function () { return document.querySelector('.rea-mov'); });
        R.ordenModal = txt(document.querySelector('#rea-m-cuerpo h3')).slice(0, 15); await cerrar();
        enc('CodigoTicket').click(); R.ordenOriginal = [primero(), qa('#rea-tabla th[aria-sort="none"]').length];

        // Modal: contenido, un movimiento a la vez, estado conservado.
        $('btn-next').click(); $('btn-prev').click();
        $('tabla').scrollTop = 40; window.scrollTo(0, 300);
        var antes = [pag(), window.scrollY, $('tabla').scrollTop, tablero().length, location.href];
        var b = await abrir(1), c = $('m-cuerpo');
        R.modal = [$('modal').open, txt($('m-titulo')), txt(c.querySelector('h3')), qa('.rea-m-id .pill').map(txt), qa('.rea-m-linea').map(txt), txt(c.querySelector('.rea-m-resumen'))];
        R.escape = [c.querySelectorAll('script, img, b').length, txt(c.querySelector('.rea-m-texto')), window.__xss === undefined];
        R.fechas = qa('.rea-m-plegable .rea-datos dd').map(txt);
        R.movs = qa('.rea-mov').map(function (m) { return m.className.replace('rea-mov rea-mov-', '') + '|' + txt(m.querySelector('.rea-mov-tipo')) + '|' + !!m.querySelector('.rea-regreso'); });
        var mb = qa('.rea-mov-btn'); mb[1].click(); mb[4].click();
        R.unoAbierto = [mb.map(function (x) { return x.getAttribute('aria-expanded'); }).join(), qa('.rea-mov-detalle').filter(function (d) { return !d.hidden; }).length];
        R.detalleMov = qa('.rea-mov-detalle')[4].querySelectorAll('dd').length + '|' + txt(qa('.rea-mov-detalle')[4].querySelector('dd'));
        mb[4].click(); R.todosCerrados = qa('.rea-mov-detalle').filter(function (d) { return !d.hidden; }).length;
        R.desborde = [getComputedStyle(c).overflowY, $('modal').getBoundingClientRect().bottom <= innerHeight];
        R.refrescoPausado = M.puedeRefrescar();
        var c1 = cerrado(); $('m-cerrar').click(); await c1;
        R.alCerrar = [M.puedeRefrescar(), document.activeElement === b, [pag(), window.scrollY, $('tabla').scrollTop, tablero().length, location.href].map(function (x, i) { return x === antes[i] || [antes[i], x]; })];

        // Error y reintento.
        await abrir(2); R.errorModal = txt(c.querySelector('[role=alert]'));
        c.querySelector('[data-reintentar]').click(); await hasta(function () { return c.querySelector('.rea-mov'); });
        R.reintento = c.querySelectorAll('.rea-mov').length; await cerrar();
        // Regresos que no cuadran.
        await abrir(3); R.sinMarcas = [c.querySelectorAll('.rea-regreso').length, !!c.querySelector('.rea-aviso'), txt(c.querySelector('.rea-m-resumen'))]; await cerrar();
        // Respuesta vieja: se cierra el 4 antes de que llegue y se abre el 1.
        boton('INC 2026-000004').click(); R.cargando = txt(c.querySelector('[role=status]')); await cerrar();
        await abrir(1); await espera(500); R.vieja = txt(c.querySelector('h3')).slice(0, 15); await cerrar();

        // Reabrir antes de que llegue el 'close' anterior no borra lo nuevo.
        boton('INC 2026-000001').click(); $('modal').close(); await abrir(5); await espera(60);
        R.reabrir = [$('modal').open, txt(c.querySelector('h3')).slice(0, 15)]; await cerrar();

        // Refresco en vuelo al abrir el modal: se pinta al cerrar y el foco vuelve.
        $('btn-next').click(); window.__demora = 150;
        var ref = M.refrescar(); var b2 = qa('.rea-ticket')[3], cod = b2.textContent; b2.focus(); b2.click();
        await ref; await espera(50); R.refrescoEspera = document.contains(b2);
        await cerrar(); R.refrescoTras = [document.contains(b2), document.activeElement.textContent === cod, pag()];
        window.__demora = 20;
        // Refresco fallido: lo que se ve se queda.
        var antesAct = tablero().length; $('btn-actualizar').click();
        await hasta(function () { return tablero().length > antesAct && !$('btn-actualizar').disabled; });
        R.actualizar = tablero().map(function (u, i) { return /&actualizar=1$/.test(u) ? i - antesAct : null; }).filter(function (i) { return i !== null; });
        window.__falla = true; await M.refrescar(); R.refrescoFallido = [pag(), $('error').hidden, /No se pudo actualizar/.test(txt($('estado')))]; window.__falla = false;

        // Filtros: varios valores, una sola peticion.
        var n = tablero().length;
        $('f-grupos').options[0].selected = $('f-grupos').options[1].selected = true; cambiarSolo('f-grupos');
        $('f-c1').options[1].selected = true; cambiarSolo('f-c1');
        await hasta(function () { return / de 3 /.test(pag()); });
        R.filtros = [tablero().length - n, tablero().pop().replace(/^.*fecha_fin=[\d-]+/, ''), pag(), txt(document.querySelector('#rea-kpis .val'))];
        var fechas = $('f-inicio').value;
        $('btn-limpiar').click(); await hasta(function () { return / de 60 /.test(pag()); });
        R.limpiar = [/c1|grupos|lideres/.test(tablero().pop().split('?')[1]), $('f-inicio').value === fechas];
        document.querySelector('#rea-filtros [data-dias="30"]').click(); await espera(80);
        R.treinta = (Date.parse($('f-fin').value) - Date.parse($('f-inicio').value)) / 864e5 + 1;
        n = tablero().length; cambiar($('f-inicio'), '2099-01-01'); await espera(60);
        R.invertido = [tablero().length - n, txt($('error-msg'))];
      }
      if (location.hash) {
        R.montaje = [document.getElementById('snav-reasignaciones').getAttribute('aria-current'), document.getElementById('mtab-calidad').classList.contains('active'),
          document.getElementById('tab-qa').childElementCount, document.getElementById('tab-tecnicos').childElementCount];
        await abrir(1);
        var caja = $('modal').getBoundingClientRect();
        R.centrado = Math.abs(caja.left - (document.documentElement.clientWidth - caja.right)) < 20 && caja.top > 0;
        R.embebido = [$('modal').open, getComputedStyle($('modal')).display, MODULOS.reasignaciones.puedeRefrescar()]; await cerrar();
        $('btn-next').click(); var pet = __p.length;
        activarTab('sla'); await espera(100); activarTab('reasignaciones'); await espera(200);
        R.volver = [__p.length - pet, pag(), MODULOS.reasignaciones.puedeRefrescar(), getComputedStyle($('modal')).display];
      }
    } catch (ex) { R.excepcion = String(ex && ex.stack || ex); }
    function cambiarSolo(id) { $(id).dispatchEvent(new Event('change', { bubbles: true })); }
    R.errores = errores;
    var pre = document.createElement('pre'); pre.id = '__res'; pre.textContent = JSON.stringify(R); document.body.appendChild(pre);
  })();
}

// El modal a varios tamaños de ventana: un iframe por tamaño, porque las media
// queries y vw/vh responden a el. Ticket 1 = 2 movimientos, 2 = 10, 3 = 80 y
// textos largos, 4 = sin datos opcionales.
function sondaAnchos() {
  var R = [], espera = function (ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); };
  var LARGO = Array(120).join('texto largo de prueba ') + Array(300).join('x');
  function detalle(D, n) {
    var d = JSON.parse(JSON.stringify(D)), base = d.movimientos, total = [0, 2, 10, 80, 1][n];
    d.movimientos = Array.from({ length: total }, function (_, i) { var m = JSON.parse(JSON.stringify(base[i % 5])); m.Orden = i + 1; return m; });
    if (n === 3) {
      d.ticket.Titulo = d.ticket.Descripcion = d.ticket.SolucionUsuario = d.ticket.Categoria = LARGO;
      d.movimientos[1].GrupoOrigen = d.movimientos[1].GrupoDestino = Array(12).join('GRUPO_SIN_ESPACIOS');
    }
    if (n === 4) { d.ticket = { CodigoTicket: 'INC' }; d.resumen = null; d.movimientos = [{ Clase: 'otro' }]; }
    return d;
  }
  (async function () {
    for (var tam of [[1920, 1080], [1366, 768], [1024, 768], [768, 1024], [390, 844]]) {
      var f = document.createElement('iframe');
      f.style.cssText = 'border:0;width:' + tam[0] + 'px;height:' + tam[1] + 'px'; f.src = '__banco_anchos.html';
      document.body.appendChild(f);
      for (var t = 0; t < 250 && !(f.contentDocument && f.contentDocument.querySelector('.rea-ticket')); t++) await espera(20);
      var w = f.contentWindow, doc = f.contentDocument, fetchBase = w.fetch, r = { tam: tam.join('x'), fallas: [] };
      w.fetch = function (u) {
        var n = Number((/detalle.*(\d)$/.exec(String(u)) || [])[1]);
        if (!n) return fetchBase.apply(w, arguments);
        return Promise.resolve({ ok: true, status: 200, text: function () { return Promise.resolve(JSON.stringify(detalle(w.__D, n))); } });
      };
      for (var n = 1; n <= 4; n++) {
        doc.querySelectorAll('.rea-ticket')[n - 1].click();
        for (t = 0; t < 100 && !doc.querySelector('.rea-mov'); t++) await espera(20);
        var modal = doc.getElementById('rea-modal'), c = doc.getElementById('rea-m-cuerpo'), caja = modal.getBoundingClientRect();
        doc.querySelectorAll('.rea-m-plegable').forEach(function (p) { p.open = true; });
        var movs = doc.querySelectorAll('.rea-mov-btn'); movs[movs.length - 1].click();
        [modal, c].concat(Array.from(c.querySelectorAll('*'))).forEach(function (el) {
          if (!el.matches('.rea-carril') && el.scrollWidth > el.clientWidth + 1 && el.clientWidth) r.fallas.push(n + ':desborda ' + (el.className || el.tagName));
        });
        var ultimo = doc.getElementById(movs[movs.length - 1].getAttribute('aria-controls'));
        ultimo.scrollIntoView({ block: 'end' }); caja = modal.getBoundingClientRect();
        if (ultimo.hidden || ultimo.getBoundingClientRect().bottom > caja.bottom + 1) r.fallas.push(n + ':ultimo detalle fuera de vista');
        if (caja.left < 0 || caja.top < 0 || caja.right > tam[0] || caja.bottom > tam[1]) r.fallas.push(n + ':modal fuera de la ventana');
        if (n === 1) r.pocos = doc.querySelector('.rea-m-pista').hidden;
        if (n === 2) {
          r.modal = Math.round(caja.width);
          var p = doc.querySelectorAll('.rea-m-textos > .rea-m-plegable');
          r.dosColumnas = Math.abs(p[0].getBoundingClientRect().top - p[1].getBoundingClientRect().top) < 1;
          var carril = doc.querySelector('.rea-carril'), nav = doc.querySelectorAll('.rea-carril-btn');
          var estado = function () { return [nav[0].disabled, nav[1].disabled]; };
          carril.scrollLeft = 0; await espera(60); r.inicio = [doc.querySelector('.rea-m-pista').hidden].concat(estado());
          nav[1].click(); await espera(900); r.avanza = carril.scrollLeft > 100;
          // A mano: con el reloj virtual de Chrome el iframe no recibe cuadros ni su scroll.
          carril.scrollLeft = 1e6; carril.dispatchEvent(new w.Event('scroll')); r.fin = estado();
          // Arrastrar con el raton desliza y no abre la tarjeta; un clic normal si.
          var pt = function (tipo, x) { movs[0].dispatchEvent(new w.PointerEvent(tipo, { bubbles: true, pointerType: 'mouse', button: 0, clientX: x })); };
          var abierta = movs[0].getAttribute('aria-expanded');
          carril.scrollLeft = 0; pt('pointerdown', 200); pt('pointermove', 120); pt('pointerup', 120); movs[0].click();
          r.arrastre = [carril.scrollLeft, movs[0].getAttribute('aria-expanded') === abierta];
          await espera(20); movs[0].click(); r.arrastre.push(movs[0].getAttribute('aria-expanded'));
        }
        modal.close(); await espera(40);
      }
      R.push(r); f.remove();
    }
    var pre = document.createElement('pre'); pre.id = '__res'; pre.textContent = JSON.stringify(R); document.body.appendChild(pre);
  })().catch(function (e) { var pre = document.createElement('pre'); pre.id = '__res'; pre.textContent = JSON.stringify([{ fallas: [String(e.stack)] }]); document.body.appendChild(pre); });
}

var U = '/reasignaciones/__banco.html', paginas = {};
paginas['/reasignaciones/__banco_anchos.html'] = Banco.pagina('reasignaciones/reasignaciones.html', 'reasignaciones.js',
  STUB.replace('real = window.fetch;', 'real = window.fetch; window.__D = D;'), function () {});
paginas['/reasignaciones/__anchos.html'] = '<!DOCTYPE html><meta charset="utf-8"><body><script>(' + sondaAnchos + ')();</script></body>';
paginas[U] = Banco.pagina('reasignaciones/reasignaciones.html', 'reasignaciones.js', STUB, sonda);
paginas['/__banco_dash.html'] = Banco.pagina('dashboard.html', 'dashboard.js', STUB, sonda);
module.exports = { BASE: BASE, DETALLE: DETALLE, STUB: STUB, paginas: paginas };
if (require.main !== module) return;

Banco.correr(paginas, [U, U + '?falla=1', U + '?vacio=1', '/__banco_dash.html#reasignaciones', '/reasignaciones/__anchos.html'], 60000).then(function (res) {
  if (res.some(function (r) { return !r; })) { console.log('FAIL  la sonda no devolvio resultado: ' + res.map(Boolean)); process.exit(1); }
  var o = res[0], f = res[1], v = res[2], d = res[3], P1 = '1–25 de 60 tickets · página 1 de 3';
  var anchos = res.pop();
  Check('tamaños: nada desborda ni queda fuera (2, 10 y 80 movimientos, textos largos, sin datos)', [[], [], [], [], []], anchos.map(function (r) { return r.fallas; }));
  var cinco = function (v) { return [v, v, v, v, v]; }, de = function (k) { return anchos.map(function (r) { return r[k]; }); };
  Check('tamaños: ancho del modal', [1300, 1202, 901, 736, 374], de('modal'));
  Check('carril: con 10 movimientos hay pista y solo se puede avanzar', cinco([false, true, false]), de('inicio'));
  Check('carril: la flecha avanza (en telefono no se ve, pero funciona)', cinco(true), de('avanza'));
  Check('carril: al final solo se puede retroceder', cinco([false, true]), de('fin'));
  Check('carril: arrastrar desliza sin abrir la tarjeta; el clic la abre', cinco([80, true, 'true']), de('arrastre'));
  Check('carril: con 2 movimientos sin pista, salvo en telefono', [true, true, true, true, false], de('pocos'));
  Check('tamaños: descripcion y solucion lado a lado salvo en telefono', [true, true, true, true, false], anchos.map(function (r) { return r.dosColumnas; }));
  res.forEach(function (r, i) { Check('pagina ' + (i + 1) + ': sin excepciones ni errores de JavaScript', [undefined, []], [r.excepcion, r.errores]); });

  Check('KPI', ['50.00 %', '30 de 60 con historial completo'], o.kpi);
  Check('los tres KPI', ['Tickets reasignados|50.00 %', 'Tickets con retorno de grupo|12', 'Reasignados fuera SLA|25.00 %'], o.kpis);
  Check('falla: los tres en n/d', true, f.kpis.length === 3 && f.kpis.every(function (t) { return /\|n\/d$/.test(t); }));
  Check('tabla: todos por omision, trece columnas', [P1, 13], [o.tabla[1], o.columnas]);
  Check('graficas', ['y', [8, 8], '/Redes/WiFi 1', '8 de 15 tickets reasignados · 53.33 %', ['0', '1', '2', '3', '4', '5+'], [30, 0, 0, 30, 0, 0]], o.graficas);
  Check('Solo reasignados cambia la tabla, no el KPI', ['1–25 de 30 tickets · página 1 de 2', '50.00 %'], o.solo);
  Check('busqueda; HTML de la categoria escapado', ['1–1 de 1 tickets · página 1 de 1', 0], o.buscar);
  Check('busqueda sin coincidencias', 'Ningún ticket coincide con la búsqueda.', o.sinCoincidencia);
  Check('50 por pagina', '1–50 de 60 tickets · página 1 de 2', o.cincuenta);

  Check('ordenar: ultimo codigo primero, pagina 1, encabezado marcado y con foco', ['INC 2026-000060', P1, 'descending', true, 12, 13], o.orden);
  Check('ordenar: el refresco lo conserva y el modal abre el ticket correcto', ['INC 2026-000060', 'INC 2026-000060'], [o.ordenTrasRefresco, o.ordenModal]);
  Check('ordenar: tercer clic vuelve al orden original', ['INC 2026-000001', 13], o.ordenOriginal);
  Check('modal: encabezado', [true, 'Trazabilidad del ticket', 'INC 2026-000001 · INTERNET <b>lento</b>', ['Cerrada', 'Dentro SLA'],
    ['Categoría: /Redes', 'Grupo inicial → grupo final: Soporte AMS → Soporte RETO'], '5 movimientos · 3 cambios de grupo · 1 regreso'], o.modal);
  Check('modal: descripcion y solucion como texto', [0, '<script>window.__xss=1</script>\nlinea 2', true], o.escape);
  Check('modal: fechas, NULL como guion', ['07/12/2026 09:00', '—', '14/12/2026 18:00', '—'], o.fechas);
  Check('modal: tipos distinguidos y regreso marcado', ['inicial|Asignación inicial|false', 'grupo|Reasignación de grupo|false', 'tecnico|Reasignación de técnico|false',
    'escalamiento|Escalamiento|false', 'grupo|Reasignación de grupo|true'], o.movs);
  Check('modal: un solo movimiento abierto', ['false,false,false,false,true', 1], o.unoAbierto);
  Check('modal: detalle del movimiento; segundo clic lo cierra', ['6|M. Mendoza', 0], [o.detalleMov, o.todosCerrados]);
  Check('modal: desplazamiento interno, dentro de la ventana', ['auto', true], o.desborde);
  Check('refresco en pausa con el modal abierto', false, o.refrescoPausado);
  Check('cerrar: refresco activo, foco en el codigo, pagina/scroll/datos/URL iguales', [true, true, [true, true, true, true, true]], o.alCerrar);
  Check('modal: error con reintento', [true, 5], [/No se pudo cargar.*Fallo de prueba\./.test(o.errorModal), o.reintento]);
  Check('regresos que no cuadran: sin marcas, con aviso y total', [0, true, '5 movimientos · 3 cambios de grupo · 1 regreso'], o.sinMarcas);
  Check('modal: cargando', 'Cargando la trazabilidad de INC 2026-000004…', o.cargando);
  Check('respuesta vieja descartada', 'INC 2026-000001', o.vieja);
  Check('reabrir enseguida conserva el ticket nuevo', [true, 'INC 2026-000005'], o.reabrir);
  Check('refresco en vuelo espera al cierre', true, o.refrescoEspera);
  Check('y despues repinta en la misma pagina con el foco en su codigo', [false, true, '26–50 de 60 tickets · página 2 de 3'], o.refrescoTras);
  Check('solo el boton Actualizar pide datos sin cache', [0], o.actualizar);
  Check('refresco fallido conserva los datos', ['26–50 de 60 tickets · página 2 de 3', true, true], o.refrescoFallido);

  Check('filtros: una peticion con las listas', [1, '&c1=Redes&grupos=Campo%2CMesa', '1–3 de 3 tickets · página 1 de 1', '100.00 %'], o.filtros);
  Check('Limpiar: sin filtros y con las mismas fechas', [false, true], o.limpiar);
  Check('30 dias', 30, o.treinta);
  Check('fechas invertidas: no pide y avisa', [0, 'La fecha inicio debe ser anterior o igual a la fecha fin.'], o.invertido);

  Check('falla: aviso con el mensaje y n/d', [[false, 'Fallo de prueba.'], 'n/d'], [f.error, f.kpi[0]]);
  Check('falla: Reintentar recupera', P1, f.recuperado);
  Check('vacio', ['—', 'Sin tickets con historial completo en esta selección.', 'Sin tickets reasignados en esta selección.'],
    [v.kpi[0], v.tabla[0], v.mensajes[0]]);
  Check('embebida: grupo marcado, QA y Tecnicos sin montar', ['page', true, 0, 0], d.montaje);
  Check('embebida: modal con sus estilos y refresco en pausa', [true, 'flex', false], d.embebido);
  Check('embebida: modal centrado', true, d.centrado);
  Check('embebida: ir y volver no repite peticiones ni pierde la pagina', [0, '26–50 de 60 tickets · página 2 de 3', true, 'none'], d.volver);

  console.log(fallos ? fallos + ' FALLOS' : 'TODO OK');
  process.exit(fallos ? 1 : 0);
});
