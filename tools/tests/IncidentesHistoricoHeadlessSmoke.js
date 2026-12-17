// tools/tests/IncidentesHistoricoHeadlessSmoke.js - pestaña Histórico de
// Incidentes en un Chrome de verdad (tools/tests/BancoHeadless.js; no escribe
// en disco), con la pagina REAL incidentes/incidentes.html y un fetch de
// mentira para la sesion y los dos handlers del historico.
//
//   G1-G6  paginas que corta el servidor: cada consulta lleva pagina=n y los
//          filtros de la ULTIMA busqueda (no lo escrito sin buscar); Buscar
//          vuelve a la 1; limites de anterior / siguiente; ultima parcial;
//          vacio; nunca se pide la lista sin pagina.
//   X8     al abrir un registro la pagina baja hasta su panel.
//   X1-X7  detalle en un panel debajo del paginador (fuera del scroll de la
//          tabla), pedido solo al abrirlo; una fila marcada a la vez; el
//          mismo clic lo cierra; clic dentro no; error; cambiar de pagina lo
//          cierra y una respuesta tardia no lo revive; tickets.
//   B1-B2  bitacora: la seccion solo si el servidor dice bitacora: true.
//   D1-D6  descarga en Excel: confirmacion con los filtros del formulario,
//          aviso sin filtros, el libro real (ExcelJS de analisis/vendor)
//          leido de vuelta (la fecha vuelve como Date UTC: sin corrimiento
//          de zona); bitacora solo con sesion de equipo.
//   H1-H3  filtros del historico (sql/60): ocultos sin opciones de la base;
//          con ellas, conteo por valor y el filtro elegido viaja en la URL.
//   A1-A5  alta: afectados = un selector multiple (desplegable del tablero);
//          con sesion de equipo, el formulario con los campos del Excel
//          (sugerencias, fin obligatorio salvo Pendiente, duracion) y lo que
//          manda a incidentes_guardar; LECTOR no ve el boton.
//   V1-V3  lista unica (sql/62): Excel y capturados juntos; el mismo id no
//          se confunde y cada origen abre su propio detalle.
//   V4     la fila marcada "Se reporta a Dirección" se resalta (sql/74).
//   M7     "Se reporta a Dirección" (sql/70): casilla del equipo en el alta y
//          en la edicion; el detalle dice "Reporte a Dirección".
//   M1-M6  gestion (sql/69): categoria del catalogo de iniciativas; editar un
//          capturado con el formulario del alta (solo lo cambiado); casilla
//          Notificado / Enterado; editar un registro del Excel con su huella.
//   R1-R4  pestañas Incidentes / Roles del modulo: solo ADMIN del modulo.
//   U5     clic en la etiqueta de un campo: abre el desplegable propio.
//   U1-U4  supervisor (sql/63): alta sin bitacora ni restringido, ni aunque
//          se llenen a mano; "Registrado por" en la lista y en los KPIs.
//   S1-S2  la tabla tiene su propio scroll (encabezado fijo) y Anterior /
//          Siguiente quedan fuera de el; otra pagina empieza arriba.
//
//   node tools\tests\IncidentesHistoricoHeadlessSmoke.js   # sale 0 si todo paso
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

// 234 registros sin texto (3 paginas: 100, 100, 34), 7 con "zeta", 0 con
// otro texto. Ids del mas reciente (234) al mas viejo (1). El detalle 150
// falla; el 140 tarda (para probar la respuesta que llega tarde).
var ANTES = '<script>\n' +
  'window.__urls = []; window.__detalles = []; window.__listas = [];\n' +
  'var __equipo = /equipo=1/.test(location.search), __sup = /sup=1/.test(location.search), __admin = /admin=1/.test(location.search);\n' +
  'function __resp(estado, j, ms) { return new Promise(function (r) { setTimeout(function () { r({ ok: estado < 400, status: estado,\n' +
  '  text: function () { return Promise.resolve(JSON.stringify(j)); }, json: function () { return Promise.resolve(j); } }); }, ms || 10); }); }\n' +
  'window.fetch = function (u, o) { u = String(u && u.url || u);\n' +
  '  if (/incidentes_roles\\.ashx/.test(u)) return __resp(200, { roles: [{ Usuario: "SORIANA\\\\T_X", Nombre: "Equis", Rol: "LECTOR", VeRestringidos: false,\n' +
  '    Activo: true, AdmGlobal: false, Motivo: "alta", Version: "0000000000000001" }] });\n' +
  '  if (/incidentes_sesion\\.ashx/.test(u) && __admin) return __resp(200, { rol: "ADMIN", permisos: { ver: true, crear: true, actualizar: true,\n' +
  '    asignar: true, administrarRoles: true, verBitacoraHistorica: true } });\n' +
  '  if (/incidentes_sesion\\.ashx/.test(u)) return __resp(200, __sup ? { rol: "SUPERVISOR", permisos: { ver: true, crear: true, actualizar: true } } : __equipo ? { rol: "COORDINADOR", permisos: { ver: true, crear: true, verBitacoraHistorica: true } } : { rol: "LECTOR", permisos: { ver: true } });\n' +
  '  if (/incidentes_lista\\.ashx/.test(u)) { window.__listas.push(u.split("?")[1] || ""); return __resp(200, { incidentes: [],\n' +
  '    resumen: /registro=SUPERVISOR/.test(u) ? { Total: 0, TipoRegistro: "SUPERVISOR", Excel: null } : { Total: 0 }, catalogos: { severidades: [{ Codigo: "SEV2", Nombre: "Alta" }],\n' +
  '    categorias: [{ Clave: "RED", Nombre: "Red" }] }, sugerencias: __equipo || __sup ? { APLICACION: ["POS", "Intelexion"], UBICACION: ["Varias sucursales"] } : undefined,\n' +
  '    categoriasRuta: /rutas=1/.test(u) && (__equipo || __sup) ? ["/POS/Cobro/Falla", "/Red/Enlace/Caido", "/Sistemas Comerciales y Operacion de Tiendas/Punto de Venta Corporativo/Cobro con tarjeta", "/Sistemas Comerciales y Operacion de Tiendas/Punto de Venta Corporativo/Falla"] : undefined }); }\n' +
  '  if (/incidentes_guardar\\.ashx/.test(u)) { window.__alta = String(o && o.body || ""); window.__altaUrl = u; return __resp(200, { idIncidente: 7, nuevo: true, version: "00000000000007D2" }); }\n' +
  '  if (/incidentes_detalle\\.ashx/.test(u)) return __resp(200, { incidente: { IdIncidente: 7, Folio: "INC-000007", Titulo: null, Aplicacion: "POS", Ubicacion: "Varias sucursales",\n' +
  '    Severidad: "SEV2", SeveridadNombre: "Alta", Estado: "RESUELTO", DuracionMin: 120, Categoria: "RED", PuedeEditar: __equipo, Version: "00000000000007D1",\n' +
  '    CategoriaRuta: "/Ruta/Vieja", InicioImpactoUtc: "2026-12-08T14:00:00Z", FinImpactoUtc: "2026-12-08T16:00:00Z" },\n' +
  '    afectados: [{ Tipo: "SUCURSAL", Clave: null, Descripcion: "Sucursales" }, { Tipo: "SISTEMA", Clave: null, Descripcion: "Sistema" }],\n' +
  '    participantes: [], eventos: [], bitacora: { Estado: "REVISAR", Observaciones: "NotaEquipo", Notificado: false,\n' +
  '    ReporteDireccion: true, ReporteDireccionPor: "SORIANA\\\\T_DIR", ReporteDireccionUtc: "2026-12-08T17:00:00Z" } });\n' +
  '  if (/incidentes_historico\\.ashx/.test(u)) { window.__urls.push(u.split("?")[1]);\n' +
  '    var t = decodeURIComponent((/texto=([^&]*)/.exec(u) || [])[1] || ""), total = t ? (t === "zeta" ? 7 : 0) : 234;\n' +
  '    if (t === "cap") return __resp(200, { capturados: true, resumen: { Total: 2, Pagina: 1, Paginas: 1, PorPagina: 100, SinFecha: 0 }, registros: [\n' +
  '      { IncidenteId: 7, Captura: true, Folio: "INC-000007", Restringido: !/registro=SUPERVISOR/.test(u), TipoRegistro: /registro=SUPERVISOR/.test(u) ? "SUPERVISOR" : "INCIDENTES", FechaInicio: "2026-12-08T08:00:00", Severidad: "S2", Estado: "Resuelto", Aplicacion: "POS", ReporteDireccion: true },\n' +
  '      { IncidenteId: 7, FechaInicio: "2026-03-10T10:00:00", Severidad: "S2", Estado: "Resuelto", TiendaNumero: 7, TiendaNombre: "Tienda 7", Aplicacion: "POS" }] });\n' +
  '    var paginas = Math.ceil(total / 100), p = Math.min(Number((/pagina=(\\d+)/.exec(u) || [])[1]), Math.max(paginas, 1)), l = [];\n' +
  '    for (var i = total - (p - 1) * 100; i > Math.max(0, total - p * 100); i--)\n' +
  '      l.push({ IncidenteId: i, FechaInicio: "2026-03-10T10:00:00", FechaFin: null, DuracionMin: 30, Tipo: "Caida", Severidad: "S2",\n' +
  '               Estado: "Resuelto", TiendaNumero: i, TiendaNombre: "Tienda " + i, Aplicacion: "POS", Categoria: "Red", TicketPadreCodigo: "IM" + i, TicketsMA: 1 });\n' +
  '    return __resp(200, { registros: l, resumen: { Total: total, Pagina: p, Paginas: paginas, PorPagina: 100, SinFecha: 0 },\n' +
  '      opciones: __equipo ? { severidad: [{ Valor: "S1", N: 3 }], estado: [{ Valor: "Resuelto", N: 200 }, { Valor: "Pendiente", N: 34 }], tipo: [], aplicacion: [{ Valor: "POS", N: 234 }] } : null }); }\n' +
  '  if (/incidentes_historico_exportar\\.ashx/.test(u)) { window.__exportar = u.split("?")[1];\n' +
  '    var fx = { IncidenteId: 1, Tipo: "Masivo", Mes: null, HoraIncidente: "09:55:00", FechaInicio: "2026-03-10T10:00:00", FechaFin: "2026-03-10T12:30:00",\n' +
  '      DuracionMin: 150, Severidad: "S1", Estado: "Resuelto", Aplicacion: "POS", Descripcion: "Caida; password=****" };\n' +
  '    if (__equipo) { fx.BitacoraIM = "Revisar"; fx.Observaciones = "Nota"; }\n' +
  '    return __resp(200, { registros: [fx, { IncidenteId: 2, Tipo: "Puntual", FechaInicio: "2026-03-11T08:00:00", Severidad: "S3", Estado: "Pendiente" }], bitacora: __equipo, total: 2 }); }\n' +
  '  if (/incidentes_historico_detalle\\.ashx/.test(u)) { var id = Number(/id=(\\d+)/.exec(u)[1]); window.__detalles.push(id);\n' +
  '    if (id === 150) return __resp(500, { error: "Error interno.", tipo: "Error" });\n' +
  '    var reg = { IncidenteId: id, TiendaNumero: id, TiendaNombre: "Tienda " + id, FechaInicio: "2026-03-10T10:00:00", Descripcion: "Caida del POS " + id,\n' +
  '                Solucion: "Se reinicio; password=****", Hoja: "2026", Fila: id };\n' +
  '    if (__equipo) { reg.BitacoraIM = "Revisar"; reg.Observaciones = "Nota del equipo " + id; reg.Notificado = id === 234;\n' +
  '      reg.NotificadoPor = "SORIANA\\\\T_IM"; reg.NotificadoUtc = "2026-12-11T18:00:00"; reg.Estado = "Pendiente"; reg.VersionEdicion = new Array(65).join("A"); }\n' +
  '    return __resp(200, { registro: reg, bitacora: __equipo, editable: __equipo, cambios: __equipo ? [{ IdCambio: 1, Campo: "ESTADO", Antes: "Pendiente",\n' +
  '      Despues: "En curso", Actor: "SORIANA\\\\T_IM", FechaUtc: "2026-12-11T18:00:00" }] : [], tickets: [{ CodigoTicket: "S2L-" + id, FechaRegistro: "2026-03-10T10:05:00", Tienda: id, Motivo: "servidor", SinContacto: false }] },\n' +
  '                  id === 140 ? 400 : 10); }\n' +
  '  return __resp(500, { error: "sin datos en la prueba", tipo: "Error" }); };\n' +
  'window.__bajadas = [];\n' +
  'Element.prototype.scrollIntoView = function (o) { window.__bajadas.push(this.id + ":" + (o && o.block)); };\n' +
  '</script>\n';

function sonda() {
  var R = [];
  function espera(ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); }
  function apunta(caso, v) { R.push([caso, v]); }
  function $(id) { return document.getElementById('inc-' + id); }
  function clic(el) { el.dispatchEvent(new MouseEvent('click', { bubbles: true })); }
  function filas() { return Array.prototype.map.call(document.querySelectorAll('#inc-hist-tbody tr.inc-hist-fila'), function (tr) { return Number(tr.getAttribute('data-id')); }); }
  function fila(id) { return document.querySelector('#inc-hist-tbody tr.inc-hist-fila[data-id="' + id + '"]'); }
  function chev(id) { return document.querySelector('#inc-hist-tbody [data-hist-exp="' + id + '"]'); }
  // El panel abierto, como lista de 0 o 1 elementos.
  function exp() { var d = $('hist-detalle'); return d.hidden ? [] : [d]; }
  function ubicacion() {
    var d = $('hist-detalle'), marcadas = document.querySelectorAll('#inc-hist-tbody tr.inc-hist-fila.abierta');
    if (d.hidden) return { n: 0 };
    return { n: 1, fila: marcadas.length === 1 ? Number(marcadas[0].getAttribute('data-id')) : marcadas.length,
             fueraDeCaja: !$('hist-caja').contains(d), trasPaginador: !!($('hist-paginas').compareDocumentPosition(d) & Node.DOCUMENT_POSITION_FOLLOWING),
             filasEnTabla: document.querySelectorAll('#inc-hist-tbody tr').length };
  }
  function texto() { var e = exp(); return e.length ? e[0].textContent : ''; }
  function pager() { return { visible: !$('hist-paginas').hidden, pagina: $('hist-pagina').textContent, ant: $('hist-ant').disabled, sig: $('hist-sig').disabled }; }
  function buscar(t) { $('h-texto').value = t; $('hist-form').dispatchEvent(new Event('submit', { bubbles: true, cancelable: true })); }
  (async function () {
    try {
      await espera(1500);
      var af = $('al-afectados');
      apunta('afectados', { multiple: af.multiple, opciones: af.options.length, montado: af.hasAttribute('data-dd-montado'),
                             valores: Array.prototype.map.call(af.options, function (o) { return o.value + ':' + o.text; }) });
      apunta('inicio', { url: window.__urls[0], total: $('hist-total').textContent, filas: filas().length, primera: filas()[0], ultima: filas()[99],
                         pager: pager(), detalles: window.__detalles.length, chevrones: document.querySelectorAll('#inc-hist-tbody .inc-chev').length });
      var hc = $('hist-caja'), th = document.querySelector('#inc-hist-tabla thead th');
      apunta('scroll', { desplaza: hc.scrollHeight > hc.clientHeight, cabe: hc.clientHeight <= Math.max(320, window.innerHeight - 230) + 1,
                         overflow: getComputedStyle(hc).overflowY, fijo: getComputedStyle(th).position,
                         pagerFuera: !hc.contains($('hist-paginas')), pagerDespues: hc.nextElementSibling !== null && !!(hc.compareDocumentPosition($('hist-paginas')) & Node.DOCUMENT_POSITION_FOLLOWING) });
      window.__bajadas.length = 0;
      clic(fila(234).children[3]);
      var bajadaAlAbrir = window.__bajadas.slice();
      apunta('cargando', { ubic: ubicacion(), texto: texto(), busy: !!exp()[0] && exp()[0].getAttribute('aria-busy') === 'true' });
      await espera(150);
      apunta('bajada', { alAbrir: bajadaAlAbrir, alLlegar: window.__bajadas.slice(bajadaAlAbrir.length) });
      apunta('expandir', { ubic: ubicacion(), detalles: window.__detalles.slice(), aria: chev(234).getAttribute('aria-expanded'),
                           controla: chev(234).getAttribute('aria-controls') === 'inc-hist-detalle',
                           tiene: ['Tienda 234', 'Caida del POS 234', 'S2L-234', 'Tickets ligados'].filter(function (t) { return texto().indexOf(t) < 0; }),
                           tapado: texto().indexOf('password=****') >= 0, abierta: fila(234).classList.contains('abierta') });
      apunta('bitacora', { seccion: texto().indexOf('Bitácora (Incident managers)') >= 0, valor: texto().indexOf('Nota del equipo 234') >= 0,
                           aviso: texto().indexOf('solo las ven los Incident managers') >= 0 });
      var botonExcel = exp()[0].querySelector('[data-editar-hist]'), marca = exp()[0].querySelector('[data-notificar="EXCEL"]');
      if (!botonExcel) apunta('editarExcel', [false, !!marca]);
      else {
        var datosExcel = { boton: true, marcado: !!marca && marca.checked, fijo: !!marca && marca.disabled,
                           cambios: texto().indexOf('Cambios hechos desde el tablero') >= 0 && texto().indexOf('SORIANA\\T_IM') >= 0,
                           bitacoraIM: texto().indexOf('Bitácora IM') >= 0 };
        clic(botonExcel);
        await espera(100);
        var est = document.getElementById('inc-he-estado');
        var listas = {};
        ['tipo', 'severidad', 'aplicacion', 'categoria', 'resolutor', 'notifico'].forEach(function (k) {
          var sel = document.getElementById('inc-he-' + k);
          listas[k] = { select: sel.tagName === 'SELECT', montado: sel.hasAttribute('data-dd-montado'),
                        opciones: Array.prototype.map.call(sel.options, function (o) { return o.text; }) };
        });
        datosExcel.listas = listas;
        datosExcel.tiendaTexto = document.getElementById('inc-he-tienda').tagName;
        est.value = 'Resuelto';
        var ap = document.getElementById('inc-he-aplicacion'), apOtro = exp()[0].querySelector('[data-otro-de="APLICACION"]');
        ap.value = '__otro__'; ap.dispatchEvent(new Event('change', { bubbles: true }));
        datosExcel.otroVisible = !apOtro.hidden;
        apOtro.value = 'App nueva';
        var cat = document.getElementById('inc-he-categoria');
        cat.value = '/POS/Cobro/Falla'; cat.dispatchEvent(new Event('change', { bubbles: true }));
        window.__alta = undefined;
        exp()[0].querySelector('[data-hist-form]').dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
        await espera(300);
        var qx = new URLSearchParams(window.__alta || '');
        datosExcel.envio = [/accion=editar_historico$/.test(window.__altaUrl || ''), qx.get('id'), (qx.get('version') || '').length, qx.get('cambios')];
        apunta('editarExcel', datosExcel);
        await espera(200);
        window.__alta = undefined;
      }
      clic(chev(230));
      await espera(150);
      apunta('otra', { ubic: ubicacion(), a234: chev(234).getAttribute('aria-expanded'), a230: chev(230).getAttribute('aria-expanded'),
                       abiertas: document.querySelectorAll('#inc-hist-tbody tr.inc-hist-fila.abierta').length });
      clic(exp()[0].querySelector('dd'));
      await espera(50);
      apunta('dentro', exp().length);
      clic(fila(230).children[2]);
      await espera(50);
      apunta('plegar', { n: exp().length, aria: chev(230).getAttribute('aria-expanded'), pedidos: window.__detalles.length });
      clic(chev(150));
      await espera(150);
      apunta('error', { ubic: ubicacion(), msg: texto() });
      // La respuesta del 140 tarda 400 ms; antes de que llegue, otra pagina.
      clic(chev(140));
      await espera(50);
      hc.scrollTop = 100000;
      var bajado = hc.scrollTop > 0;
      clic($('hist-sig'));
      await espera(600);
      apunta('scrollPag', { bajado: bajado, arriba: hc.scrollTop });
      apunta('pag2', { url: window.__urls[1], total: $('hist-total').textContent, primera: filas()[0], n: filas().length, exp: exp().length,
                       pager: pager(), aria: document.querySelectorAll('#inc-hist-tbody [aria-expanded="true"]').length });
      // Escrito sin buscar: siguiente conserva los filtros de la busqueda.
      $('h-texto').value = 'sin buscar';
      clic($('hist-sig'));
      await espera(300);
      apunta('pag3', { url: window.__urls[2], filas: filas().length, primera: filas()[0], ultima: filas()[filas().length - 1], pager: pager() });
      clic($('hist-ant'));
      await espera(300);
      apunta('volver', { url: window.__urls[3], pager: pager() });
      clic(chev(100)); await espera(150);
      buscar('zeta');
      await espera(300);
      apunta('filtro', { url: window.__urls[4], total: $('hist-total').textContent, filas: filas(), exp: exp().length, pager: pager() });
      buscar('nada');
      await espera(300);
      apunta('vacio', { url: window.__urls[5], total: $('hist-total').textContent, tabla: $('hist-tabla').hidden,
                        vacio: !$('hist-vacio').hidden && $('hist-vacio').textContent, pager: pager() });
      // Excel y capturado con el mismo id (sql/62): cada uno abre su detalle.
      buscar('cap');
      await espera(300);
      var pedidosAntes = window.__detalles.length, cf = document.querySelector('#inc-hist-tbody tr[data-captura="1"]');
      var ex = document.querySelector('#inc-hist-tbody tr.inc-hist-fila:not([data-captura])');
      var origen = [cf && cf.querySelector('.inc-origen').textContent, ex && ex.querySelector('.inc-origen').textContent];
      clic(cf.children[3]);
      await espera(150);
      var capDet = { texto: texto().slice(0, 40), excelPedidos: window.__detalles.length - pedidosAntes, abierta: cf.classList.contains('abierta') };
      clic(ex.children[3]);
      await espera(150);
      apunta('capturado', { origen: origen, llaves: [cf.getAttribute('data-llave'), ex.getAttribute('data-llave')], cap: capDet,
                            direccion: [cf.classList.contains('inc-fila-direccion'), ex.classList.contains('inc-fila-direccion')],
                            excel: { ubic: ubicacion(), pedidos: window.__detalles.slice(pedidosAntes), rotulo: texto().indexOf('Excel') === 0 } });
      apunta('urls', window.__urls.slice());
      // ---- descarga en Excel: confirmacion con los filtros del formulario
      var blobs = [];
      var crear = URL.createObjectURL;
      URL.createObjectURL = function (b) { blobs.push(b); return crear.call(URL, b); };
      // Sin esto Chrome guarda el libro de prueba en la carpeta Descargas real.
      var clicAncla = HTMLAnchorElement.prototype.click;
      HTMLAnchorElement.prototype.click = function () { if (!this.hasAttribute('download')) clicAncla.call(this); };
      buscar('');
      await espera(300);
      clic($('h-descargar'));
      var panel = $('h-confirmar');
      var conf1 = { visible: !panel.hidden, tit: $('h-conf-tit').textContent, aviso: !$('h-conf-aviso').hidden && $('h-conf-aviso').textContent,
                    boton: $('h-conf-si').textContent, clase: panel.classList.contains('sin-filtros'),
                    lineas: Array.prototype.map.call($('h-conf-lista').children, function (li) { return li.textContent; }) };
      clic($('h-conf-si'));
      for (var w = 0; w < 50 && !blobs.length; w++) await espera(100);
      await espera(100);
      var libro = null;
      if (blobs.length && window.ExcelJS) {
        var wb = new ExcelJS.Workbook();
        await wb.xlsx.load(await blobs[0].arrayBuffer());
        var hj = wb.getWorksheet('Incidentes'), fl = wb.getWorksheet('Filtros');
        var cab = []; hj.getRow(1).eachCell(function (c) { cab.push(c.value); });
        libro = { hojas: wb.worksheets.map(function (s) { return s.name; }), columnas: cab.length, primera: cab[0], ultima: cab[cab.length - 1],
                  filas: hj.rowCount - 1, inicio: hj.getCell('I2').value, fmt: hj.getCell('I2').numFmt, dur: hj.getCell('K2').numFmt,
                  mes: hj.getCell('E2').value, sev: hj.getCell('Q2').fill && hj.getCell('Q2').fill.fgColor.argb,
                  filtro: !!hj.autoFilter, periodo: fl.getCell('B2').value, registros: fl.getCell('B9').value };
      }
      apunta('descarga', { conf1: conf1, url: window.__exportar, estado: $('h-conf-estado').textContent, libro: libro });
      $('h-texto').value = 'zeta';
      clic($('h-descargar'));
      apunta('descarga2', { aviso: !$('h-conf-aviso').hidden, boton: $('h-conf-si').textContent, busqueda: $('h-conf-lista').lastChild.textContent });
      clic($('h-conf-no'));
      apunta('descarga3', $('h-confirmar').hidden);
      $('h-texto').value = '';
      // ---- filtros del historico (sql/60): solo si la base manda opciones
      var visibles = Array.prototype.filter.call(document.querySelectorAll('.inc-h-filtro'), function (c) { return !c.hidden; }).length;
      var opcEstado = Array.prototype.map.call($('h-estado').options, function (o) { return o.text; });
      var montado = $('h-estado').hasAttribute('data-dd-montado');
      if (visibles) {
        $('h-estado').querySelector('option[value="Pendiente"]').selected = true;
        $('h-texto').value = '';
        $('hist-form').dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
        await espera(300);
      }
      apunta('filtrosHist', { visibles: visibles, estado: opcEstado, montado: montado,
                              url: visibles ? window.__urls[window.__urls.length - 1] : null,
                              sigueElegido: visibles ? $('h-estado').querySelector('option[value="Pendiente"]').selected : null });
      // ---- alta con los campos del Excel (solo la sesion de equipo puede)
      apunta('altaVisible', !!$('btn-nuevo') && !$('btn-nuevo').hidden);
      if ($('btn-nuevo') && !$('btn-nuevo').hidden) {
        clic($('btn-nuevo'));
        await espera(100);
        var pon = function (id, v) { var el = $(id); el.value = v; el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true })); };
        var textos = function (id) { return Array.prototype.map.call($(id).options, function (o) { return o.text; }); };
        apunta('sugerencias', [textos('al-aplicacion'), $('al-aplicacion').hasAttribute('data-dd-montado'), $('al-ubicacion').tagName, $('al-fin').required]);
        // Sin aplicacion: aviso propio (el select montado no muestra el de required) y no se envia.
        $('alta-form').dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
        await espera(100);
        apunta('sinAplicacion', [$('alta-msg').textContent, window.__alta === undefined]);
        apunta('sinNativos', Array.prototype.filter.call(document.querySelectorAll('select'), function (s) {
          return !s.hasAttribute('data-dd-montado');
        }).map(function (s) { return s.id || s.getAttribute('data-campo'); }));
        pon('al-estado', 'ABIERTO');
        var finPendiente = $('al-fin').required;
        pon('al-estado', 'RESUELTO');
        pon('al-severidad', 'SEV2'); pon('al-categoria', 'RED'); pon('al-tipo', 'MASIVO'); pon('al-aplicacion', 'POS');
        pon('al-ubicacion', 'Varias sucursales'); pon('al-sucursales', '12');
        pon('al-resolutor', '__otro__');
        var otroVisible = !$('al-resolutor-otro').hidden;
        $('al-resolutor-otro').value = 'Mesa nueva'; $('al-notificado').checked = true; $('al-reporte-dir').checked = true;
        pon('al-inicio', '2026-12-08T08:00'); pon('al-fin', '2026-12-08T10:00'); pon('al-ocurrio', '2026-12-08T07:55');
        var dur = $('al-duracion').textContent;
        var visibles = function () { return [!$('al-ubicacion').closest('.campo').hidden, !$('al-sucursales').closest('.campo').hidden]; };
        var marcar = function (tipos) {
          Array.prototype.forEach.call($('al-afectados').options, function (o) { o.selected = tipos.indexOf(o.value) >= 0; });
          $('al-afectados').dispatchEvent(new Event('change', { bubbles: true }));
          return visibles();
        };
        var arriba = function (id) { return Math.round($(id).closest('.campo').getBoundingClientRect().top); };
        var filaAfect = { ninguno: visibles(), misma: arriba('al-afectados') === arriba('al-ubicacion') && arriba('al-ubicacion') === arriba('al-sucursales'),
                          uno: marcar(['CEDIS']), varios: marcar(['CAD', 'CEDIS']), sucursales: marcar(['SUCURSAL']) };
        marcar(['CAD', 'SUCURSAL']);
        apunta('filaAfectacion', filaAfect);
        $('alta-form').dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
        await espera(400);
        var q = new URLSearchParams(window.__alta || '');
        apunta('alta', { finPendiente: finPendiente, dur: dur, estado: q.get('estado'), tipo: q.get('tipo'), aplicacion: q.get('aplicacion'),
                         ubicacion: q.get('ubicacion'), sucursales: q.get('sucursales'), ivr: q.get('locucion_ivr'), ivrCampo: !!$('al-ivr'), reporte: q.get('reporte_direccion'), notificado: q.get('notificado'),
                         inicio: q.get('inicio_impacto'), fin: q.get('fin_impacto'), ocurrio: q.get('ocurrio'), wr: q.get('war_room'),
                         afectados: q.get('afectados'), titulo: q.get('titulo'), resolutor: q.get('resolutor'), otroVisible: otroVisible });
        await espera(300);
        apunta('reporteDetalle', /Reporte a DirecciónSí.*SORIANA\\T_DIR/.test($('det-cuerpo').textContent));
        var ddRuta = $('al-ruta').closest('.dd');
        clic(ddRuta.querySelector('.dd-boton'));
        await espera(50);
        var spans = Array.prototype.slice.call(ddRuta.querySelectorAll('.dd-opcion span'));
        apunta('rutaCompleta', { clase: ddRuta.classList.contains('dd-completo'), maxAncho: ddRuta.querySelector('.dd-panel').style.maxWidth,
                                 cortadas: spans.filter(function (x) { return x.scrollWidth > x.clientWidth + 1; }).length,
                                 otroSinCambio: !$('al-aplicacion').closest('.dd').classList.contains('dd-completo') });
        clic(ddRuta.querySelector('.dd-boton'));
        await espera(50);
        apunta('afectadosDetalle', ['Sucursales', 'Sistema'].map(function (t) { return $('det-cuerpo').textContent.indexOf(t) >= 0; }));
        apunta('altaDetalle', { titulo: $('det-titulo').textContent, bitacora: $('det-cuerpo').textContent.indexOf('NotaEquipo') >= 0,
                                duracion: $('det-cuerpo').textContent.indexOf('2 h') >= 0 });
        apunta('rutas', [window.__listas[0].indexOf('rutas=1') >= 0, window.__listas.slice(1).some(function (q) { return q.indexOf('rutas=1') >= 0; }),
                         textos('al-ruta').slice(1, 5), Array.prototype.map.call($('al-ruta').options, function (o) { return o.value; }).slice(1, 4),
                         $('det-cuerpo').textContent.indexOf('Ruta › Vieja') >= 0]);

        // ---- editar el capturado (sql/69): el mismo formulario, solo lo cambiado
        clic($('det-cuerpo').querySelector('[data-editar-cap]'));
        await espera(200);
        var editar = { titulo: $('tit-alta').textContent, estado: $('al-estado').value, reporte: $('al-reporte-dir').checked,
                       reporteVisible: !$('al-reporte-dir').closest('.campo').hidden, ruta: $('al-ruta').value,
                       rutaTexto: $('al-ruta').options[$('al-ruta').selectedIndex].text, inicio: $('al-inicio').value,
                       afectadosOculto: document.querySelector('#inc-alta-form .inc-afectados').hidden,
                       lugarYCantidad: [!$('al-ubicacion').closest('.campo').hidden, !$('al-sucursales').closest('.campo').hidden], boton: $('al-enviar').textContent,
                       afectados: Array.prototype.map.call($('al-afectados').selectedOptions, function (o) { return o.value + ':' + o.textContent; }) };
        pon('al-estado', 'CANCELADO');
        // sql/73: se quita Sistema (ya no se ofrece) y se agrega CEDIS.
        Array.prototype.forEach.call($('al-afectados').options, function (o) { o.selected = o.value === 'SUCURSAL' || o.value === 'CEDIS'; });
        $('al-afectados').dispatchEvent(new Event('change', { bubbles: true }));
        window.__alta = undefined;
        $('alta-form').dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
        await espera(400);
        var qe = new URLSearchParams(window.__alta || '');
        editar.url = /accion=editar$/.test(window.__altaUrl || '');
        editar.envio = [qe.get('id'), qe.get('version'), qe.get('cambios')];
        await espera(100);
        editar.sinViejosAlVolver = Array.prototype.map.call($('al-afectados').options, function (o) { return o.value; }).indexOf('SISTEMA') < 0;
        apunta('editar', editar);

        // ---- notificado / enterado del capturado: se guarda al marcar
        await espera(200);
        var caja = $('det-cuerpo').querySelector('[data-notificar]');
        window.__alta = undefined;
        if (caja) { caja.checked = true; caja.dispatchEvent(new Event('change', { bubbles: true })); }
        await espera(300);
        var qn = new URLSearchParams(window.__alta || '');
        apunta('notificar', [!!caja, /accion=notificar$/.test(window.__altaUrl || ''), qn.get('origen'), qn.get('id'), qn.get('notificado')]);
      }
    } catch (e) { apunta('error-sonda', String(e && e.stack || e)); }
    var pre = document.createElement('pre'); pre.id = '__res';
    pre.textContent = JSON.stringify({ r: R }); document.body.appendChild(pre);
  })();
}

// Supervisor (sql/63): el alta sin bitacora ni restringido (y sin mandarlos
// aunque alguien los llene); "Registrado por" en la lista y en los KPIs.
function sondaSup() {
  var R = [];
  function espera(ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); }
  function apunta(caso, v) { R.push([caso, v]); }
  function $(id) { return document.getElementById('inc-' + id); }
  function clic(el) { el.dispatchEvent(new MouseEvent('click', { bubbles: true })); }
  (async function () {
    try {
      await espera(1500);
      clic($('btn-nuevo'));
      await espera(100);
      var ocultos = Array.prototype.map.call(document.querySelectorAll('#inc-alta-form .inc-solo-equipo'), function (el) { return el.hidden; });
      apunta('altaSup', { ocultos: ocultos, nota: !$('alta-como').hidden });
      apunta('pestanas', !$('pestanas').hidden);
      var etq = document.querySelector('label[for="inc-al-severidad"]'), caja = $('al-severidad').parentNode;
      var clicEtq = new MouseEvent('click', { bubbles: true, cancelable: true });
      etq.dispatchEvent(clicEtq);
      await espera(50);
      apunta('etiqueta', { abierto: caja.classList.contains('abierto'), foco: caja.contains(document.activeElement),
                           nativoSinFoco: document.activeElement !== $('al-severidad'), sinDefault: clicEtq.defaultPrevented });
      document.body.dispatchEvent(new MouseEvent('mousedown', { bubbles: true }));
      document.body.dispatchEvent(new MouseEvent('click', { bubbles: true }));
      await espera(50);
      var pon = function (id, v) { var el = $(id); el.value = v; el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true })); };
      pon('al-estado', 'ABIERTO'); pon('al-severidad', 'SEV2'); pon('al-categoria', 'RED'); pon('al-aplicacion', 'POS');
      pon('al-inicio', '2026-12-08T08:00');
      // Campos ocultos llenados a mano (como desde DevTools): no viajan.
      $('al-notificado').checked = true; $('al-bitacora-obs').value = 'intento'; $('al-restr').checked = true;
      $('alta-form').dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
      await espera(400);
      var q = new URLSearchParams(window.__alta || '');
      apunta('altaSupEnvio', { notificado: q.get('notificado'), obs: q.get('bitacora_obs'), restringido: q.get('restringido'), aplicacion: q.get('aplicacion') });
      var listasAntes = window.__listas.length;
      $('h-registro').value = 'SUPERVISOR';
      $('h-texto').value = 'cap';
      $('hist-form').dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
      await espera(400);
      apunta('filtroSup', { url: window.__urls[window.__urls.length - 1], kpis: window.__listas.slice(listasAntes),
                            fuente: $('k-fuente').textContent, insignia: !!document.querySelector('#inc-hist-tbody .inc-sup'),
                            montado: $('h-registro').hasAttribute('data-dd-montado') });
      $('h-registro').value = '';
      $('hist-form').dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }));
      await espera(400);
      apunta('filtroTodos', { url: window.__urls[window.__urls.length - 1], kpis: window.__listas.slice(-1)[0] });
    } catch (e) { apunta('error-sonda', String(e && e.stack || e)); }
    var pre = document.createElement('pre'); pre.id = '__res';
    pre.textContent = JSON.stringify({ r: R }); document.body.appendChild(pre);
  })();
}

// Pestañas Incidentes / Roles del modulo: solo ADMIN del modulo.
function sondaAdmin() {
  var R = [];
  function espera(ms) { return new Promise(function (ok) { setTimeout(ok, ms); }); }
  function apunta(caso, v) { R.push([caso, v]); }
  function $(id) { return document.getElementById('inc-' + id); }
  function se(el) { return !el.hidden && getComputedStyle(el).display !== 'none'; }
  function estado() {
    return { pestanas: se($('pestanas')), lista: se($('hist')), kpis: se($('kpis')), roles: se($('roles')), nuevo: se($('btn-nuevo')),
             activa: $('pestanas').querySelector('[aria-selected="true"]').getAttribute('data-vista'),
             filasRoles: document.querySelectorAll('#inc-roles-tbody tr').length };
  }
  (async function () {
    try {
      await espera(1500);
      apunta('inicio', estado());
      $('pestanas').querySelector('[data-vista="roles"]').dispatchEvent(new MouseEvent('click', { bubbles: true }));
      await espera(50);
      apunta('roles', estado());
      $('pestanas').querySelector('[data-vista="incidentes"]').dispatchEvent(new MouseEvent('click', { bubbles: true }));
      await espera(50);
      apunta('vuelta', estado());
    } catch (e) { apunta('error-sonda', String(e && e.stack || e)); }
    var pre = document.createElement('pre'); pre.id = '__res';
    pre.textContent = JSON.stringify({ r: R }); document.body.appendChild(pre);
  })();
}

var paginas = { '/incidentes/__hist.html': Banco.pagina('incidentes/incidentes.html', 'incidentes.js', ANTES, sonda),
                '/incidentes/__sup.html': Banco.pagina('incidentes/incidentes.html', 'incidentes.js', ANTES, sondaSup),
                '/incidentes/__admin.html': Banco.pagina('incidentes/incidentes.html', 'incidentes.js', ANTES, sondaAdmin) };

// 80 s de tiempo virtual (no de reloj): la sonda del equipo crecio con la edicion (sql/69) y el
// reporte a Direccion (sql/70); si no cabe, Chrome corta sin entregar resultado.
Banco.correr(paginas, ['/incidentes/__hist.html', '/incidentes/__hist.html?equipo=1', '/incidentes/__sup.html?sup=1', '/incidentes/__admin.html?admin=1'], 80000).then(function (res) {
  var L = Banco.mapa(res[0]), E = Banco.mapa(res[1]), U = Banco.mapa(res[2]), A = Banco.mapa(res[3]);
  [['lector', res[0], L], ['equipo', res[1], E], ['supervisor', res[2], U], ['admin', res[3], A]].forEach(function (x) {
    if (!x[1]) console.log('ERROR sin resultado de la sonda (' + x[0] + ')');
    if (x[2]['error-sonda']) console.log('ERROR en la sonda (' + x[0] + '): ' + x[2]['error-sonda']);
  });
  var P = /^desde=\d{4}-\d{2}-\d{2}&hasta=\d{4}-\d{2}-\d{2}/;
  var i = L.inicio || {};
  Check('G1 al abrir: pagina=1 con el periodo', [true, true], [P.test(i.url || ''), /&pagina=1$/.test(i.url || '')]);
  Check('G1 ...100 filas (234..135), "Página 1 de 3 · 234 registros", anterior deshabilitado; ningun detalle pedido',
    { total: 'Página 1 de 3 · 234 registros', filas: 100, primera: 234, ultima: 135, pager: { visible: true, pagina: 'Página 1 de 3', ant: true, sig: false }, detalles: 0, chevrones: 100 },
    { total: i.total, filas: i.filas, primera: i.primera, ultima: i.ultima, pager: i.pager, detalles: i.detalles, chevrones: i.chevrones });
  Check('X1 clic en la fila: panel bajo el paginador, fuera del scroll; fila marcada; "Cargando…" mientras llega',
    { ubic: { n: 1, fila: 234, fueraDeCaja: true, trasPaginador: true, filasEnTabla: 100 }, texto: 'Cargando…', busy: true }, L.cargando);
  Check('X8 clic en la fila: la pagina baja hasta el panel al abrir y otra vez cuando llega el detalle',
    { alAbrir: ['inc-hist-detalle:start'], alLlegar: ['inc-hist-detalle:start'] }, L.bajada);
  var x = L.expandir || {};
  Check('X1 ...detalle pedido una vez (bajo demanda), con tickets y texto tapado; chevron y fila abiertos',
    { ubic: { n: 1, fila: 234, fueraDeCaja: true, trasPaginador: true, filasEnTabla: 100 }, detalles: [234], aria: 'true', controla: true, tiene: [], tapado: true, abierta: true }, x);
  Check('X2 otra fila: un solo panel, ahora de la 230', { ubic: { n: 1, fila: 230, fueraDeCaja: true, trasPaginador: true, filasEnTabla: 100 }, a234: 'false', a230: 'true', abiertas: 1 }, L.otra);
  Check('X3 clic dentro del detalle no lo pliega', 1, L.dentro);
  Check('X4 el mismo registro otra vez lo pliega, sin pedir de nuevo', { n: 0, aria: 'false', pedidos: 2 }, L.plegar);
  Check('X5 error del servidor: dentro del panel', { ubic: { n: 1, fila: 150, fueraDeCaja: true, trasPaginador: true, filasEnTabla: 100 }, msg: 'No se pudo cargar el registro: Error interno.' }, L.error);
  var p2 = L.pag2 || {};
  Check('G2 siguiente: pagina=2 con los mismos filtros', [true, true, (i.url || '').replace('pagina=1', 'pagina=2')], [P.test(p2.url || ''), /&pagina=2$/.test(p2.url || ''), p2.url]);
  Check('X6 cambiar de pagina cierra el detalle y la respuesta tardia (140) no lo revive',
    { total: 'Página 2 de 3 · 234 registros', primera: 134, n: 100, exp: 0, pager: { visible: true, pagina: 'Página 2 de 3', ant: false, sig: false }, aria: 0 },
    { total: p2.total, primera: p2.primera, n: p2.n, exp: p2.exp, pager: p2.pager, aria: p2.aria });
  var p3 = L.pag3 || {};
  Check('G3 lo escrito sin buscar no cuenta: pagina=3 con los filtros de la busqueda', (i.url || '').replace('pagina=1', 'pagina=3'), p3.url);
  Check('G3 ultima pagina parcial (34), siguiente deshabilitado',
    { filas: 34, primera: 34, ultima: 1, pager: { visible: true, pagina: 'Página 3 de 3', ant: false, sig: true } }, { filas: p3.filas, primera: p3.primera, ultima: p3.ultima, pager: p3.pager });
  Check('G4 anterior: pagina=2', [(i.url || '').replace('pagina=1', 'pagina=2'), 'Página 2 de 3'], [(L.volver || {}).url, ((L.volver || {}).pager || {}).pagina]);
  var f = L.filtro || {};
  Check('G5 buscar: pagina 1 con el texto, cierra el detalle', [true, true, 'Página 1 de 1 · 7 registros', [7, 6, 5, 4, 3, 2, 1], 0],
    [/texto=zeta/.test(f.url || ''), /&pagina=1$/.test(f.url || ''), f.total, f.filas, f.exp]);
  Check('G5 una sola pagina: sin paginador', false, (f.pager || {}).visible);
  Check('G6 vacio: aviso, sin tabla ni paginador', { total: '0 registros', tabla: true, vacio: 'Ningún registro en ese periodo con esa búsqueda.', visible: false },
    { total: (L.vacio || {}).total, tabla: (L.vacio || {}).tabla, vacio: (L.vacio || {}).vacio, visible: ((L.vacio || {}).pager || {}).visible });
  Check('G6 toda consulta lleva pagina (nunca la lista de 500 de antes)', [], (L.urls || ['sin urls']).filter(function (u) { return !/&pagina=\d+$/.test(u); }));
  var cp = L.capturado || {};
  Check('V1 lista unica: capturado con Folio (y Restringido), Excel rotulado; llaves distintas con el mismo id',
    { origen: ['INC-000007 Restringido Dirección', 'Excel'], llaves: ['C7', '7'] }, { origen: cp.origen, llaves: cp.llaves });
  Check('V4 se reporta a Dirección (sql/74): la fila se resalta; la del Excel no', [true, false], cp.direccion);
  Check('V2 capturado: detalle del modulo (incidentes_detalle), no el del Excel', { texto: 'Registrado aquí INC-000007 · POS · Varia', excelPedidos: 0, abierta: true }, cp.cap);
  Check('V3 la fila del Excel con el mismo id reemplaza el panel y pide su propio detalle',
    { ubic: { n: 1, fila: 7, fueraDeCaja: true, trasPaginador: true, filasEnTabla: 2 }, pedidos: [7], rotulo: true }, cp.excel);
  Check('A1 alta: afectados es un selector multiple de 6 tipos (Sucursales primero; sin Tienda, Servicio ni Sistema), con el desplegable del tablero',
    { multiple: true, opciones: 6, montado: true, valores: ['SUCURSAL:Sucursales', 'CITY_CLUB:City Club', 'CEDIS:CEDIS', 'CAD:CAD', 'CORPORATIVO:Corporativo', 'OTRO:Otro'] }, L.afectados);
  Check('M8 categoria: menu ancho (data-dd-completo) y ninguna opcion cortada; los demas desplegables igual',
    { clase: true, maxAncho: '560px', cortadas: 0, otroSinCambio: true }, E.rutaCompleta);
  Check('A8 alta: Que se afecto, Tienda/ubicacion y Cantidad en la misma fila; un tipo pide el lugar, varios o Sucursales la cantidad; sin tipo, los dos (lo oculto no se manda: A4)',
    { ninguno: [true, true], misma: true, uno: [true, false], varios: [false, true], sucursales: [false, true] }, E.filaAfectacion);
  Check('A7 detalle: Sucursales y lo ya guardado como Sistema se siguen viendo', [true, true], E.afectadosDetalle);
  Check('H1 sin opciones de la base (sin sql/60): no hay filtros extra', 0, (L.filtrosHist || {}).visibles);
  var fh = E.filtrosHist || {};
  Check('H2 con opciones: 4 filtros, con conteo, montados con el desplegable', [4, ['Resuelto (200)', 'Pendiente (34)'], true], [fh.visibles, fh.estado, fh.montado]);
  Check('H3 elegir y buscar: el filtro va en la URL, pagina 1, y sigue elegido', [true, true, true],
    [/&estado=Pendiente&/.test(fh.url || ''), /&pagina=1$/.test(fh.url || ''), fh.sigueElegido]);
  var D = L.descarga || {}, c1 = D.conf1 || {}, lb = D.libro || {};
  Check('D1 sin filtros: confirmacion con los filtros, aviso con el total y "Descargar todo"',
    { visible: true, tit: 'Vas a descargar la información que corresponde a los filtros actuales:', clase: true, boton: 'Descargar todo',
      aviso: 'Atención: no elegiste ningún filtro. Se descargarán todos los incidentes del periodo (234 registros). Si solo necesitas una parte, cancela y elige filtros.',
      lineas: 7, ultima: 'Búsqueda: Sin búsqueda' },
    { visible: c1.visible, tit: c1.tit, clase: c1.clase, boton: c1.boton, aviso: c1.aviso, lineas: (c1.lineas || []).length, ultima: (c1.lineas || [])[6] });
  Check('D2 pide el exportador con los mismos filtros, sin pagina', [true, false], [/^desde=\d{4}-\d{2}-\d{2}&hasta=\d{4}-\d{2}-\d{2}$/.test(D.url || ''), /pagina/.test(D.url || '')]);
  Check('D3 el libro: hojas, Folio, Registrado por + columnas de Masivo sin bitacora (LECTOR), fechas como en el Excel',
    { hojas: ['Incidentes', 'Filtros'], columnas: 27, primera: 'Folio', ultima: 'Causa de Modo Autónomo', filas: 2, inicio: '2026-03-10T10:00:00.000Z', fmt: 'm/d/yy h:mm', dur: '[h]:mm:ss',
      mes: '03 MAR', sev: 'FFF4CCCC', filtro: true, registros: 2 },
    { hojas: lb.hojas, columnas: lb.columnas, primera: lb.primera, ultima: lb.ultima, filas: lb.filas, inicio: lb.inicio, fmt: lb.fmt, dur: lb.dur,
      mes: lb.mes, sev: lb.sev, filtro: lb.filtro, registros: lb.registros });
  Check('D4 aviso de listo', 'Listo: se descargaron 2 registros.', D.estado);
  Check('D5 con texto (sin buscar): cuenta como filtro, sin aviso; Cerrar oculta', [false, 'Descargar', 'Búsqueda: “zeta”', true],
    [(L.descarga2 || {}).aviso, (L.descarga2 || {}).boton, (L.descarga2 || {}).busqueda, L.descarga3]);
  Check('D6 equipo: el libro trae ademas Notificado, Reporte a Direccion y Observaciones', [30, 'Causa de Modo Autónomo'], [((E.descarga || {}).libro || {}).columnas, ((E.descarga || {}).libro || {}).ultima]);
  Check('A2 LECTOR: sin boton de registrar', false, L.altaVisible);
  Check('A3 equipo: aplicacion = desplegable del tablero con lo del Excel y "Otro"; tienda = texto; fin obligatorio con Resuelto',
    [['Elige…', 'POS', 'Intelexion', 'Otros (escribir)…'], true, 'INPUT', true], E.sugerencias);
  Check('A3b sin severidad: aviso propio y no se envia', ['Elige la severidad.', true], E.sinAplicacion);
  Check('A6 todos los select de la pestaña usan el desplegable del tablero (ninguno nativo)', [], E.sinNativos);
  Check('A4 equipo: el alta manda los campos del Excel; Pendiente no exige fin; duracion a la vista; afectados por tipo',
    { finPendiente: false, dur: 'Duración: 2 h', estado: 'RESUELTO', tipo: 'MASIVO', aplicacion: 'POS', ubicacion: '', sucursales: '12',
      ivr: null, ivrCampo: false, reporte: '1', notificado: '1', inicio: '2026-12-08T08:00', fin: '2026-12-08T10:00', ocurrio: '2026-12-08T07:55', wr: '',
      afectados: '[{"tipo":"SUCURSAL","clave":null,"descripcion":"Sucursales"},{"tipo":"CAD","clave":null,"descripcion":"CAD"}]', titulo: '', resolutor: 'Mesa nueva', otroVisible: true }, E.alta);
  Check('A5 detalle tras el alta: titulo de aplicacion · ubicacion, bitacora del equipo, duracion',
    { titulo: 'INC-000007 · POS · Varias sucursales', bitacora: true, duracion: true }, E.altaDetalle);
  Check('S1 la tabla desplaza dentro de su caja (cabe en la ventana, encabezado fijo); el paginador va fuera, despues',
    { desplaza: true, cabe: true, overflow: 'auto', fijo: 'sticky', pagerFuera: true, pagerDespues: true }, L.scroll);
  Check('S2 otra pagina vuelve arriba de la caja', { bajado: true, arriba: 0 }, L.scrollPag);
  Check('B1 LECTOR (bitacora: false): sin seccion de bitacora, con el aviso', { seccion: false, valor: false, aviso: true }, L.bitacora);
  Check('B2 equipo (bitacora: true): seccion con sus valores, sin el aviso', { seccion: true, valor: true, aviso: false }, E.bitacora);
  Check('U1 supervisor: el alta oculta bitacora (notificado, reporte a Direccion), observaciones y restringido; avisa como queda', { ocultos: [true, true, true, true, true], nota: true }, U.altaSup);
  Check('U5 clic en la etiqueta: abre el desplegable propio, no la lista nativa del <select> escondido',
    { abierto: true, foco: true, nativoSinFoco: true, sinDefault: true }, U.etiqueta);
  Check('R1 admin del modulo: pestañas visibles; abre en Incidentes, roles fuera de vista',
    { pestanas: true, lista: true, kpis: true, roles: false, nuevo: true, activa: 'incidentes', filasRoles: 1 }, A.inicio);
  Check('R2 pestaña Roles: solo los roles; sin lista, KPIs ni Registrar',
    { pestanas: true, lista: false, kpis: false, roles: true, nuevo: false, activa: 'roles', filasRoles: 1 }, A.roles);
  Check('R3 de vuelta a Incidentes: como al abrir', A.inicio, A.vuelta);
  Check('R4 sin administrar roles (supervisor): sin pestañas', false, U.pestanas);
  Check('U2 supervisor: lo llenado a mano en campos ocultos no se envia', { notificado: '', obs: '', restringido: '0', aplicacion: 'POS' }, U.altaSupEnvio);
  Check('M1 categoria = hojas del catalogo de iniciativas, pedidas solo en la primera carga; se ve la jerarquia (o solo la hoja si es larga), se guarda la ruta',
    [true, false, ['POS › Cobro › Falla', 'Red › Enlace › Caido', 'Cobro con tarjeta', 'Sistemas Comerciales y Operacion de Tiendas › Punto de Venta Corporativo › Falla'], ['/POS/Cobro/Falla', '/Red/Enlace/Caido', '/Sistemas Comerciales y Operacion de Tiendas/Punto de Venta Corporativo/Cobro con tarjeta'], true], E.rutas);
  Check('M2 editar: el formulario del alta con lo guardado (valor fuera del catalogo se conserva), con afectados (el tipo viejo a la vista); viaja solo lo cambiado; al volver al alta el viejo se va',
    { titulo: 'Editar INC-000007', estado: 'RESUELTO', reporte: true, reporteVisible: true, ruta: '/Ruta/Vieja', rutaTexto: 'Ruta › Vieja', inicio: '2026-12-08T08:00', afectadosOculto: false, lugarYCantidad: [true, true], boton: 'Guardar cambios',
      afectados: ['SUCURSAL:Sucursales', 'SISTEMA:Sistema'], url: true, envio: ['7', '00000000000007D1', '{"ESTADO":"CANCELADO","AFECTADOS":"CEDIS,SUCURSAL"}'], sinViejosAlVolver: true }, E.editar);
  Check('M7 detalle del capturado: "Reporte a Dirección" Sí con quien', true, E.reporteDetalle);
  Check('M3 notificado del capturado: casilla del equipo, se guarda al marcar', [true, true, 'SITIO', '7', '1'], E.notificar);
  var he = E.editarExcel || {};
  Check('M4 Excel: Editar, notificado marcado (fijo para un coordinador), cambios con quien y cuando; sin Bitacora IM', [true, true, true, true, false],
    [he.boton, he.marcado, he.fijo, he.cambios, he.bitacoraIM]);
  Check('M5 Excel: editar manda solo lo cambiado, con la huella; Otro escrito y categoria del catalogo',
    [true, '234', 64, '{"ESTADO":"Resuelto","APLICACION":"App nueva","CATEGORIA":"/POS/Cobro/Falla"}'], he.envio);
  var li = he.listas || {};
  Check('M9 Excel: Tipo, Severidad, Aplicacion, Categoria, Resolutor y Notifico son listas del tablero con "Otro"; Tienda sigue en texto',
    [true, true, true, true, true, true, true, 'INPUT', true],
    ['tipo', 'severidad', 'aplicacion', 'categoria', 'resolutor', 'notifico'].map(function (k) { return !!li[k] && li[k].select && li[k].montado && /\(escribir\)…$/.test(li[k].opciones[li[k].opciones.length - 1]); })
      .concat([!!li.tipo && li.tipo.opciones.indexOf('Masivo') > 0, he.tiendaTexto, he.otroVisible]));
  Check('M10 Excel: opciones de cada lista (valor actual, catalogo, lo usado en el Excel y el periodo)',
    { tipo: ['—', 'Masivo', 'Puntual', 'Informativo', 'Otro (escribir)…'], severidad: ['—', 'S1', 'Otro (escribir)…'],
      aplicacion: ['—', 'POS', 'Intelexion', 'Otro (escribir)…'],
      categoria: ['—', 'POS › Cobro › Falla', 'Red › Enlace › Caido', 'Cobro con tarjeta', 'Sistemas Comerciales y Operacion de Tiendas › Punto de Venta Corporativo › Falla', 'Otra (escribir)…'] },
    { tipo: (li.tipo || {}).opciones, severidad: (li.severidad || {}).opciones, aplicacion: (li.aplicacion || {}).opciones, categoria: (li.categoria || {}).opciones });
  Check('M6 LECTOR: sin Editar ni casilla en el Excel', [false, false], L.editarExcel);
  var fs = U.filtroSup || {};
  Check('U3 Registrado por = Supervisores: va en la lista, los KPIs se piden de supervisores, insignia; desplegable del tablero',
    [true, ['registro=SUPERVISOR'], 'Solo registros de supervisores. El Excel es de los Incident managers y no se suma aquí.', true, true],
    [/&registro=SUPERVISOR&pagina=1$/.test(fs.url || ''), fs.kpis, fs.fuente, fs.insignia, fs.montado]);
  Check('U4 Todos: sin registro en la URL y los KPIs vuelven a los del equipo', [false, ''], [/registro=/.test((U.filtroTodos || {}).url || 'registro='), (U.filtroTodos || {}).kpis]);
  console.log(fallos ? fallos + ' FALLO(S)' : 'TODO PASO');
  process.exit(fallos ? 1 : 0);
});
