/* =========================================================================
   incidentes/incidentes.js - Gestion de incidentes.

   1. Puro (IncidentesVista): formato y armado de consultas, sin DOM; lo
      prueba tools/tests/IncidentesVistaSmoke.js.
   2. Tablero: sesion -> lista -> detalle, alta para COORDINADOR / ADMIN y
      roles para ADMIN del modulo; vista aparte del historico (crit, solo
      lectura, fechas sin zona).

   Lo que la sesion dice solo esconde controles: cada handler decide de nuevo
   en el servidor. Todo texto del servidor entra por Escape.html o
   textContent (titulos, descripciones y afectados los escribe la gente).
   ========================================================================= */
(function (raiz) {
  'use strict';

  // ================================================================ 1. puro

  var NULO = '—';
  // Zona del tablero: Mexico, UTC-06 fijo (App_Code/DashboardDataInfo.cs).
  // No es la zona del navegador: la misma hora para todos los que miran.
  var DESFASE_MS = -6 * 3600 * 1000;

  function dos(n) { return (n < 10 ? '0' : '') + n; }

  // "aaaa-mm-ddThh:mm:ssZ" (UTC, como lo manda el servidor) -> "dd/mm/aaaa hh:mm" de Mexico.
  function fechaHora(iso) {
    if (!iso || typeof iso !== 'string' || !/Z$/.test(iso)) return NULO;
    var ms = Date.parse(iso);
    if (!isFinite(ms)) return NULO;
    var d = new Date(ms + DESFASE_MS);
    return dos(d.getUTCDate()) + '/' + dos(d.getUTCMonth() + 1) + '/' + d.getUTCFullYear() +
      ' ' + dos(d.getUTCHours()) + ':' + dos(d.getUTCMinutes());
  }

  var ESTADOS = {
    ABIERTO: 'Abierto', EN_ATENCION: 'En atención', MITIGADO: 'Mitigado',
    RESUELTO: 'Resuelto', CERRADO: 'Cerrado', CANCELADO: 'Cancelado',
  };
  var TIPOS_AFECTADO = {
    TIENDA: 'Tienda', CITY_CLUB: 'City Club', CEDIS: 'CEDIS', CAD: 'CAD',
    CORPORATIVO: 'Corporativo', SISTEMA: 'Sistema', SERVICIO: 'Servicio', OTRO: 'Otro',
  };
  var ROLES = { LECTOR: 'Lector', RESPONDEDOR: 'Respondedor', COORDINADOR: 'Coordinador', ADMIN: 'Administrador' };

  function estadoTexto(e) { return ESTADOS[e] || (e || NULO); }
  function tipoAfectado(t) { return TIPOS_AFECTADO[t] || (t || NULO); }

  // SEV1 -> 'inc-sev inc-sev-1'. Un codigo raro no rompe la fila: sin nivel.
  function claseSeveridad(codigo) {
    var m = /^SEV([1-9])$/.exec(codigo || '');
    return 'inc-sev' + (m ? ' inc-sev-' + m[1] : '');
  }

  function activo(estado) { return estado === 'ABIERTO' || estado === 'EN_ATENCION' || estado === 'MITIGADO'; }

  // Los filtros como query string del handler; vacio = sin filtro.
  function consulta(f) {
    var p = [];
    function lista(clave, valores) {
      if (valores && valores.length) p.push(clave + '=' + encodeURIComponent(valores.join(',')));
    }
    lista('severidad', f.severidades);
    lista('estado', f.estados);
    lista('categoria', f.categorias);
    if (f.desde) p.push('desde=' + encodeURIComponent(f.desde));
    if (f.hasta) p.push('hasta=' + encodeURIComponent(f.hasta));
    return p.join('&');
  }

  function entero(v) {
    var n = Number(v);
    return v === null || v === undefined || v === '' || !isFinite(n) ? NULO : String(Math.round(n));
  }

  // Texto del aviso critico, o null si no hay SEV1 activos.
  function textoCriticos(n) {
    n = Number(n) || 0;
    if (n <= 0) return null;
    return n === 1 ? 'Hay 1 incidente crítico (SEV1) activo.' : 'Hay ' + n + ' incidentes críticos (SEV1) activos.';
  }

  // Minutos -> "45 min", "4 h 12 min", "2 d 3 h"; sin dato, NULO.
  function duracionTexto(min) {
    var n = Number(min);
    if (min === null || min === undefined || min === '' || !isFinite(n) || n < 0) return NULO;
    n = Math.round(n);
    if (n < 60) return n + ' min';
    var h = Math.floor(n / 60), m = n % 60;
    if (h < 24) return h + ' h' + (m ? ' ' + m + ' min' : '');
    var d = Math.floor(h / 24);
    h = h % 24;
    return d + ' d' + (h ? ' ' + h + ' h' : '');
  }

  // Minutos entre dos valores de <input type="datetime-local"> (misma zona),
  // o null si falta alguno o el fin va antes. Es lo que guardara DuracionMin.
  function minutosEntre(inicio, fin) {
    var re = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})/;
    var a = re.exec(inicio || ''), b = re.exec(fin || '');
    if (!a || !b) return null;
    var ms = function (m) { return Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5]); };
    var n = (ms(b) - ms(a)) / 60000;
    return n < 0 ? null : n;
  }

  // Titulo de un incidente capturado; desde sql/59 el titulo es opcional y
  // se muestra lo que el Excel usa para reconocerlo.
  function tituloIncidente(i) {
    i = i || {};
    if (i.Titulo) return i.Titulo;
    var partes = [i.Aplicacion, i.Ubicacion].filter(function (x) { return x; });
    return partes.length ? partes.join(' · ') : 'Sin título';
  }

  // De donde salen los KPIs (resumen.Excel / Capturados de incidentes_lista).
  function textoFuenteKpis(r) {
    r = r || {};
    var cap = r.Capturados || r;
    if (!r.Excel) return 'Solo lo capturado en este módulo: la base todavía no da los indicadores del Excel.';
    return 'Suma lo capturado en este módulo (' + (Number(cap.Activos) || 0) + ' activos) y el histórico del Excel (' +
      (Number(r.Excel.Activos) || 0) + ' pendientes).';
  }

  // 16 bytes aleatorios -> GUID v4 en texto (el token de la captura).
  function uuidDesdeBytes(bytes) {
    var b = Array.prototype.slice.call(bytes, 0, 16);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    var h = b.map(function (x) { return (x < 16 ? '0' : '') + x.toString(16); }).join('');
    return h.slice(0, 8) + '-' + h.slice(8, 12) + '-' + h.slice(12, 16) + '-' + h.slice(16, 20) + '-' + h.slice(20);
  }

  // Tipos elegidos en el selector -> el JSON de `afectados` de
  // incidentes_guardar, o '' si no hay ninguno. Uno por tipo, sin clave: la
  // tienda concreta va en Ubicacion. La base exige descripcion
  // (CK_IncidenteAfectado_Descripcion): va el nombre del tipo.
  function afectadosJson(tipos) {
    var salida = [], vistos = {};
    (tipos || []).forEach(function (t) {
      if (!TIPOS_AFECTADO[t] || vistos[t]) return;
      vistos[t] = true;
      salida.push({ tipo: t, clave: null, descripcion: TIPOS_AFECTADO[t] });
    });
    return salida.length ? JSON.stringify(salida) : '';
  }

  // "Ahora" en hora de Mexico como valor de <input type="datetime-local">:
  // el tope del inicio del impacto (la base rechaza el futuro, 51627).
  function ahoraMexicoLocal(ms) {
    var d = new Date(ms + DESFASE_MS);
    return d.getUTCFullYear() + '-' + dos(d.getUTCMonth() + 1) + '-' + dos(d.getUTCDate()) +
      'T' + dos(d.getUTCHours()) + ':' + dos(d.getUTCMinutes());
  }

  // ---- Historico (crit). Sus fechas NO son UTC: el servidor las manda sin
  // "Z" tal como estan en el Excel, y se muestran sin convertir ni decir de
  // que zona son (no esta verificado). fechaHora() las rechaza a proposito.

  // "aaaa-mm-ddThh:mm[:ss]" sin zona -> "dd/mm/aaaa hh:mm"; con zona o raro, '—'.
  function fechaSinZona(s) {
    var m = typeof s === 'string' && /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::\d{2})?$/.exec(s);
    return m ? m[3] + '/' + m[2] + '/' + m[1] + ' ' + m[4] + ':' + m[5] : NULO;
  }

  // "hh:mm:ss" (time de SQL) -> "hh:mm".
  function horaSinZona(s) {
    var m = typeof s === 'string' && /^(\d{2}):(\d{2})(?::\d{2})?$/.exec(s);
    return m ? m[1] + ':' + m[2] : NULO;
  }

  var MAX_DIAS_HISTORICO = 400;   // sql/52 y App_Code/IncidentesHistorico.cs
  var DIA_MS = 24 * 3600 * 1000;

  function diaMs(s) {
    var m = typeof s === 'string' && /^(\d{4})-(\d{2})-(\d{2})$/.exec(s);
    if (!m) return NaN;
    var ms = Date.UTC(+m[1], +m[2] - 1, +m[3]);
    var d = new Date(ms);
    return d.getUTCDate() === +m[3] && d.getUTCMonth() === +m[2] - 1 ? ms : NaN;
  }

  // Mensaje para la persona, o null si el periodo es valido. Los dos dias
  // incluidos; el servidor vuelve a validar.
  function errorPeriodo(desde, hasta) {
    var d = diaMs(desde), h = diaMs(hasta);
    if (!isFinite(d) || !isFinite(h)) return 'Elige las dos fechas del periodo.';
    if (h < d) return 'La fecha final es anterior a la inicial.';
    if ((h - d) / DIA_MS + 1 > MAX_DIAS_HISTORICO) return 'El periodo no puede pasar de ' + MAX_DIAS_HISTORICO + ' días.';
    return null;
  }

  // Ultimos 365 dias (incluidos) hasta hoy en hora de Mexico.
  function periodoPorOmision(ms) {
    var hoy = ahoraMexicoLocal(ms).slice(0, 10);
    var d = new Date(diaMs(hoy) - 364 * DIA_MS);
    return { desde: d.getUTCFullYear() + '-' + dos(d.getUTCMonth() + 1) + '-' + dos(d.getUTCDate()), hasta: hoy };
  }

  // pagina: la que se pide (1 si falta); la corta el servidor (sql/57).
  var FILTROS_HISTORICO = ['severidad', 'estado', 'tipo', 'aplicacion'];

  function consultaHistorico(f, pagina) {
    var p = ['desde=' + encodeURIComponent(f.desde || ''), 'hasta=' + encodeURIComponent(f.hasta || '')];
    var t = String(f.texto || '').trim();
    if (t) p.push('texto=' + encodeURIComponent(t));
    FILTROS_HISTORICO.forEach(function (k) {
      (f[k] || []).forEach(function (v) { p.push(k + '=' + encodeURIComponent(v)); });
    });
    if (pagina !== undefined) p.push('pagina=' + (Math.floor(Number(pagina)) >= 1 ? Math.floor(Number(pagina)) : 1));
    return p.join('&');
  }

  // ------------------------------------------------- descarga del historico
  // Columnas de la hoja "Masivo 2026" del Excel de incidentes criticos
  // (docs/INCIDENTES_MODELO_OPERATIVO_EXCEL.md §2.2), sin Factor ni
  // DuracionFact (casi vacias y sin columna en crit). [encabezado, campo,
  // ancho, formato, solo equipo].
  var COLUMNAS_EXCEL = [
    ['Tipo', 'Tipo', 12], ['Quien notifico', 'QuienNotifico', 18], ['Mes', 'Mes', 9],
    ['Hora en que paso el incidente', 'HoraIncidente', 13, 'hora'], ['Hora en que se aviso al IM', 'HoraAvisoIM', 13, 'hora'],
    ['Hora en que se subieron a WR', 'HoraWR', 13, 'hora'], ['Fecha inicio', 'FechaInicio', 16, 'fecha'],
    ['Fecha fin', 'FechaFin', 16, 'fecha'], ['Duración', 'DuracionMin', 11, 'duracion'], ['Tienda', 'Tienda', 28],
    ['Cantidad de Sucursales', 'CantidadSucursales', 12], ['Tickets', 'TicketPadre', 22], ['Tickets Relacionados', 'TicketsRelacionados', 12],
    ['Prioridad', 'Prioridad', 10], ['Severidad', 'Severidad', 10], ['Estado', 'Estado', 11], ['Resolutor', 'Resolutor', 22],
    ['Aplicación', 'Aplicacion', 22], ['Categoria', 'Categoria', 34], ['Descripción', 'Descripcion', 50],
    ['Solución', 'Solucion', 60], ['Locución de IVR', 'LocucionIVR', 11], ['Ticket Problema', 'TicketProblema', 18],
    ['Otro Ticket', 'OtroTicket', 18], ['IM', 'IM', 16],
    ['Bitacora IM', 'BitacoraIM', 12, null, true], ['Observaciones Bitacora', 'Observaciones', 30, null, true],
  ];
  var MESES_EXCEL = ['ENE', 'FEB', 'MAR', 'ABR', 'MAY', 'JUN', 'JUL', 'AGO', 'SEP', 'OCT', 'NOV', 'DIC'];
  var ROTULOS_FILTRO = { severidad: ['Severidad', 'Todas'], estado: ['Estado', 'Todos'], tipo: ['Tipo', 'Todos'], aplicacion: ['Aplicación', 'Todas'] };

  function diaTexto(iso) {
    var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso || '');
    return m ? m[3] + '/' + m[2] + '/' + m[1] : '';
  }

  // Lo que dice la confirmacion y la hoja "Filtros" del libro. sinFiltros:
  // solo el periodo (que siempre va), sin texto ni valores elegidos.
  function resumenFiltrosHistorico(f) {
    f = f || {};
    var texto = String(f.texto || '').trim(), sinFiltros = !texto;
    var lineas = [['Periodo', 'Del ' + diaTexto(f.desde) + ' al ' + diaTexto(f.hasta)]];
    FILTROS_HISTORICO.forEach(function (k) {
      var v = f[k] || [];
      if (v.length) sinFiltros = false;
      lineas.push([ROTULOS_FILTRO[k][0], v.length ? v.join(', ') : ROTULOS_FILTRO[k][1]]);
    });
    lineas.push(['Búsqueda', texto ? '“' + texto + '”' : 'Sin búsqueda']);
    return { lineas: lineas, sinFiltros: sinFiltros };
  }

  function nombreArchivoHistorico(f) {
    return 'incidentes_criticos_' + (f.desde || '') + '_a_' + (f.hasta || '') + '.xlsx';
  }

  // Fechas y horas del Excel van como numero de serie (dias desde
  // 1899-12-30) y no como Date: un Date se correria a la zona del navegador
  // y las fechas de crit no tienen zona (se guardan tal como en el libro).
  var EPOCA_EXCEL = Date.UTC(1899, 11, 30);
  function serialFecha(iso) {
    var m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2}))?/.exec(iso || '');
    if (!m) return null;
    return (Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +(m[6] || 0)) - EPOCA_EXCEL) / DIA_MS;
  }
  function serialHora(hms) {
    var m = /^(\d{1,2}):(\d{2})(?::(\d{2}))?$/.exec(hms || '');
    return m ? (+m[1] * 3600 + +m[2] * 60 + +(m[3] || 0)) / 86400 : null;
  }

  // Valores de una fila del libro, en el orden de las columnas dadas.
  function filaExcelHistorico(r, columnas) {
    return columnas.map(function (c) {
      var v = r[c[1]];
      if (c[1] === 'Mes' && !v) {
        var m = /^\d{4}-(\d{2})/.exec(r.FechaInicio || '');
        return m ? m[1] + ' ' + MESES_EXCEL[+m[1] - 1] : null;
      }
      if (v === null || v === undefined || v === '') return null;
      if (c[3] === 'fecha') return serialFecha(v);
      if (c[3] === 'hora') return serialHora(v);
      if (c[3] === 'duracion') return Number(v) / 1440;
      return v;
    });
  }

  function columnasExcel(conBitacora) {
    return COLUMNAS_EXCEL.filter(function (c) { return !c[4] || conBitacora; });
  }

  // Del resumen del servidor (Total, Pagina, Paginas): lo que dice la
  // cabecera y si hay anterior / siguiente. La pagina es la que el servidor
  // devolvio (si se pidio una despues de la ultima, manda la ultima).
  function paginasHistorico(resumen) {
    var r = resumen || {};
    var total = Math.max(0, Math.floor(Number(r.Total)) || 0);
    var paginas = Math.max(0, Math.floor(Number(r.Paginas)) || 0);
    var pagina = Math.max(1, Math.floor(Number(r.Pagina)) || 1);
    var registros = total + (total === 1 ? ' registro' : ' registros');
    return {
      pagina: pagina, paginas: paginas, total: total,
      anterior: pagina > 1, siguiente: pagina < paginas,
      texto: paginas > 0 ? 'Página ' + pagina + ' de ' + paginas + ' · ' + registros : registros,
    };
  }

  function textoSinFecha(n) {
    n = Number(n) || 0;
    if (n <= 0) return null;
    return n === 1
      ? '1 registro sin fecha de inicio no aparece en ningún periodo.'
      : n + ' registros sin fecha de inicio no aparecen en ningún periodo.';
  }

  raiz.IncidentesVista = {
    fechaHora: fechaHora, estadoTexto: estadoTexto, tipoAfectado: tipoAfectado,
    claseSeveridad: claseSeveridad, activo: activo, consulta: consulta, entero: entero,
    textoCriticos: textoCriticos, ROLES: ROLES, TIPOS_AFECTADO: TIPOS_AFECTADO,
    uuidDesdeBytes: uuidDesdeBytes, afectadosJson: afectadosJson, ahoraMexicoLocal: ahoraMexicoLocal,
    fechaSinZona: fechaSinZona, horaSinZona: horaSinZona, errorPeriodo: errorPeriodo,
    periodoPorOmision: periodoPorOmision, consultaHistorico: consultaHistorico,
    paginasHistorico: paginasHistorico, textoSinFecha: textoSinFecha,
    duracionTexto: duracionTexto, textoFuenteKpis: textoFuenteKpis, minutosEntre: minutosEntre,
    tituloIncidente: tituloIncidente, resumenFiltrosHistorico: resumenFiltrosHistorico,
    nombreArchivoHistorico: nombreArchivoHistorico, serialFecha: serialFecha, serialHora: serialHora,
    filaExcelHistorico: filaExcelHistorico, columnasExcel: columnasExcel,
  };

  // ============================================================ 2. tablero
  if (typeof document === 'undefined') return;

  function ruta(handler) {
    var yo = document.currentScript && document.currentScript.src;
    try { return new URL('../handlers/' + handler, yo).href; }
    catch (e) { return 'handlers/' + handler; }
  }
  var API_SESION = ruta('incidentes_sesion.ashx');
  var API_LISTA = ruta('incidentes_lista.ashx');
  var API_DETALLE = ruta('incidentes_detalle.ashx');
  var API_ROLES = ruta('incidentes_roles.ashx');
  var API_GUARDAR = ruta('incidentes_guardar.ashx');
  var API_HISTORICO = ruta('incidentes_historico.ashx');
  var API_HISTORICO_DETALLE = ruta('incidentes_historico_detalle.ashx');
  var API_HISTORICO_EXPORTAR = ruta('incidentes_historico_exportar.ashx');
  // ExcelJS 4.4 del modulo Analisis (analisis/vendor/LEEME.md): la VM no
  // tiene salida a CDN. Se carga solo al descargar.
  var EXCELJS_URL = (function () {
    var yo = document.currentScript && document.currentScript.src;
    try { return new URL('../analisis/vendor/exceljs.min.js', yo).href; }
    catch (e) { return 'analisis/vendor/exceljs.min.js'; }
  })();

  var PREFIJO = 'inc-';
  function $(id) { return document.getElementById(PREFIJO + id); }
  var ENTIDADES = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
  function esc(v) {
    if (raiz.Escape) return raiz.Escape.html(v);
    return String(v == null ? '' : v).replace(/[&<>"']/g, function (c) { return ENTIDADES[c]; });
  }

  // Error con el estado HTTP y el {error, tipo} del servidor.
  function pedir(url, opciones) {
    var o = opciones || {};
    o.headers = o.headers || {};
    o.headers.Accept = 'application/json';
    o.cache = 'no-store';
    o.credentials = 'same-origin';
    return fetch(url, o).then(function (r) {
      return r.text().then(function (t) {
        var d = null;
        try { d = t ? JSON.parse(t) : null; } catch (e) { d = null; }
        if (!r.ok) {
          var err = new Error((d && d.error) || ('HTTP ' + r.status));
          err.estado = r.status; err.tipo = d && d.tipo;
          throw err;
        }
        return { estado: r.status, datos: d };
      });
    });
  }

  function enviar(url, campos) {
    return pedir(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
      body: new URLSearchParams(campos).toString(),
    });
  }

  var sesion = null;
  var enVuelo = 0, cargadoUnaVez = false, catalogosPuestos = false;
  var detalleAbierto = null;
  var categoriasSeguridad = {};

  // -------------------------------------------------------------- lista
  function elegidos(id) {
    return Array.prototype.map.call($(id).selectedOptions, function (o) { return o.value; });
  }
  function filtros() {
    return {
      severidades: elegidos('f-severidad'), estados: elegidos('f-estado'), categorias: elegidos('f-categoria'),
      desde: $('f-desde').value, hasta: $('f-hasta').value,
    };
  }

  function opcion(select, valor, texto, titulo) {
    var o = document.createElement('option');
    o.value = valor; o.textContent = texto;
    if (titulo) o.title = titulo;
    select.appendChild(o);
  }

  function ponerCatalogos(c) {
    if (catalogosPuestos || !c) return;
    catalogosPuestos = true;
    (c.severidades || []).forEach(function (s) {
      opcion($('f-severidad'), s.Codigo, s.Codigo + ' · ' + s.Nombre);
      opcion($('al-severidad'), s.Codigo, s.Codigo + ' · ' + s.Nombre, s.Descripcion);
    });
    (c.categorias || []).forEach(function (s) {
      opcion($('f-categoria'), s.Clave, s.Nombre);
      opcion($('al-categoria'), s.Clave, s.Nombre);
      if (s.EsSeguridad) categoriasSeguridad[s.Clave] = true;
    });
    if (raiz.Desplegable) raiz.Desplegable.montar($('filtros'));
    $('btn-nuevo').disabled = false;
  }

  // Desplegables del alta con lo ya usado en el Excel (usp_Incidente_Sugerencias,
  // sql/59; solo llega a quien puede registrar). El Excel es texto libre, asi
  // que cada uno termina en "Otro (escribir)...": abre un campo para un valor
  // que aun no esta. [id del select, campo de las sugerencias].
  var OTRO = '__otro__';
  var CAMPOS_SUGERIDOS = [['al-aplicacion', 'APLICACION'], ['al-ruta', 'CATEGORIA'], ['al-notifico', 'NOTIFICO'], ['al-resolutor', 'RESOLUTOR']];

  function prepararDesplegablesAlta() {
    CAMPOS_SUGERIDOS.forEach(function (c) {
      opcion($(c[0]), OTRO, 'Otro (escribir)…');
      $(c[0]).addEventListener('change', function () { sincronizarOtro(c[0], true); });
    });
  }

  function sincronizarOtro(id, enfocar) {
    var otro = $(id + '-otro'), activo = $(id).value === OTRO;
    otro.hidden = !activo;
    otro.required = activo && $(id).hasAttribute('data-obligatorio');
    if (!activo) otro.value = '';
    else if (enfocar) otro.focus();
  }

  function valorSugerido(id) {
    return $(id).value === OTRO ? $(id + '-otro').value : $(id).value;
  }

  var sugerenciasPuestas = false;
  function ponerSugerencias(s) {
    if (sugerenciasPuestas || !s) return;
    sugerenciasPuestas = true;
    CAMPOS_SUGERIDOS.forEach(function (c) {
      var sel = $(c[0]), fin = sel.querySelector('option[value="' + OTRO + '"]');
      (s[c[1]] || []).forEach(function (v) {
        var o = document.createElement('option');
        o.value = v; o.textContent = v;
        sel.insertBefore(o, fin);
      });
    });
  }

  function pintarResumen(r) {
    r = r || {};
    $('k-activos').textContent = entero(r.Activos);
    $('k-criticos').textContent = entero(r.Criticos);
    $('k-altos').textContent = entero(r.Altos);
    $('k-resueltos').textContent = entero(r.Resueltos7);
    $('k-resolucion').textContent = duracionTexto(r.ResolucionMin);
    $('k-resolucion-nota').textContent = r.Excel
      ? 'resueltos del Excel, últimos 30 días (' + (Number(r.Resueltos30) || 0) + ')'
      : 'requiere los indicadores del Excel';
    $('k-fuente').textContent = textoFuenteKpis(r);
    var t = textoCriticos(r.Criticos);
    $('banner-critico').hidden = !t;
    $('banner-texto').textContent = t || '';
  }

  function pintarLista(d) {
    var filas = (d && d.incidentes) || [];
    var total = d && d.resumen ? Number(d.resumen.Total) || 0 : filas.length;
    $('total').textContent = total > filas.length
      ? 'Se muestran ' + filas.length + ' de ' + total + '; acota con los filtros.'
      : total + (total === 1 ? ' incidente' : ' incidentes');
    $('tabla').hidden = filas.length === 0;
    var vacio = $('vacio');
    vacio.hidden = filas.length > 0;
    if (!filas.length) {
      var hayFiltro = consulta(filtros()) !== '';
      vacio.textContent = hayFiltro
        ? 'Ningún incidente coincide con los filtros.'
        : 'No hay incidentes registrados que puedas ver.';
    }
    $('tbody').innerHTML = filas.map(function (i) {
      return '<tr tabindex="0" data-id="' + esc(i.IdIncidente) + '" class="' + (activo(i.Estado) ? 'inc-activo' : 'inc-inactivo') + '">' +
        '<td class="inc-folio">' + esc(i.Folio) + (i.Restringido ? ' <span class="inc-restr" title="Visibilidad restringida">Restringido</span>' : '') + '</td>' +
        '<td><span class="' + claseSeveridad(i.Severidad) + '">' + esc(i.Severidad) + ' · ' + esc(i.SeveridadNombre) + '</span></td>' +
        '<td class="inc-titulo">' + esc(tituloIncidente(i)) + '</td>' +
        '<td>' + esc(i.CategoriaNombre) + '</td>' +
        '<td>' + esc(estadoTexto(i.Estado)) + '</td>' +
        '<td>' + esc(i.Responsable || NULO) + '</td>' +
        '<td class="num">' + esc(entero(i.Afectados)) + '</td>' +
        '<td>' + esc(fechaHora(i.CreadoUtc)) + '</td></tr>';
    }).join('');
  }

  function mostrarError(err) {
    $('error').hidden = false;
    $('error-msg').textContent = err.message;
  }

  // fondo = refresco automatico: sin "Cargando..." y lo de antes se queda si falla.
  function cargar(fondo) {
    enVuelo++;
    if (!fondo) raiz.DatosInfo && DatosInfo.mensaje($('estado'), 'Cargando…');
    var q = consulta(filtros());
    return pedir(API_LISTA + (q ? '?' + q : ''))
      .then(function (r) {
        $('error').hidden = true;
        ponerCatalogos(r.datos.catalogos);
        ponerSugerencias(r.datos.sugerencias);
        pintarResumen(r.datos.resumen);
        pintarLista(r.datos);
        cargadoUnaVez = true;
        if (raiz.DatosInfo) DatosInfo.mensaje($('estado'), 'En vivo', null, DatosInfo.ahoraLocal());
        return r.estado;
      }, function (err) {
        if (fondo && cargadoUnaVez && raiz.DatosInfo) {
          DatosInfo.mensaje($('estado'), '⚠ No se pudo actualizar; se muestran los datos anteriores', err.message);
        } else {
          mostrarError(err);
          if (raiz.DatosInfo) DatosInfo.mensaje($('estado'), 'Error al cargar', err.message);
        }
        return err.estado || null;
      })
      .then(function (estado) { enVuelo--; return estado; });
  }

  function refrescar() {
    if (enVuelo > 0 || !cargadoUnaVez) return Promise.resolve(null);
    return cargar(true).then(function (e) {
      if (detalleAbierto) abrirDetalle(detalleAbierto, true);
      if (sesion && sesion.permisos && sesion.permisos.administrarRoles) cargarRoles();
      return e;
    });
  }
  function actualizarAhora() {
    if (enVuelo > 0) return Promise.resolve(null);
    return refrescar().then(function (e) { return e === null && !cargadoUnaVez ? cargar(false) : e; });
  }
  // Con el alta de un rol a medio escribir, el repintado no estorba (no toca
  // el formulario), pero el refresco no corre mientras se escribe en el.
  function puedeRefrescar() {
    return !(raiz.RefrescoAuto && RefrescoAuto.editando(document, $('roles')));
  }

  // ------------------------------------------------------------ detalle
  function lista(titulo, filas, pintar, vacio) {
    return '<h4>' + esc(titulo) + '</h4>' + (filas.length
      ? '<ul class="inc-lista">' + filas.map(function (f) { return '<li>' + pintar(f) + '</li>'; }).join('') + '</ul>'
      : '<p class="inc-nota">' + esc(vacio) + '</p>');
  }

  function pintarDetalle(d) {
    var i = d.incidente;
    $('det-titulo').textContent = i.Folio + ' · ' + tituloIncidente(i);
    var campos = [
      ['Severidad', '<span class="' + claseSeveridad(i.Severidad) + '">' + esc(i.Severidad) + ' · ' + esc(i.SeveridadNombre) + '</span>'],
      ['Estado', esc(estadoTexto(i.Estado))],
      ['Categoría', esc(i.CategoriaNombre)],
      ['Visibilidad', i.Restringido ? '<span class="inc-restr">Restringido</span>' : 'General'],
      ['Tipo', esc(i.Tipo ? i.Tipo.charAt(0) + i.Tipo.slice(1).toLowerCase() : NULO)],
      ['Aplicación', esc(i.Aplicacion || NULO)],
      ['Categoría (Excel)', esc(i.CategoriaRuta || NULO)],
      ['Quién notificó', esc(i.QuienNotifico || NULO)],
      ['Resolutor', esc(i.Resolutor || NULO)],
      ['Tienda / ubicación', esc(i.Ubicacion || NULO)],
      ['Sucursales', esc(entero(i.CantidadSucursales))],
      ['Hora en que pasó', esc(fechaHora(i.OcurrioUtc))],
      ['Aviso al IM', esc(fechaHora(i.AvisoImUtc))],
      ['War room', i.WarRoomUtc ? esc(fechaHora(i.WarRoomUtc)) : 'No hubo'],
      ['Inicio del impacto', esc(fechaHora(i.InicioImpactoUtc))],
      ['Fin del impacto', esc(fechaHora(i.FinImpactoUtc))],
      ['Duración', esc(duracionTexto(i.DuracionMin))],
      ['Ticket(s) padre', esc(i.TicketPadre || NULO)],
      ['Número de tickets', esc(entero(i.TicketsRelacionados))],
      ['Ticket de problema', esc(i.TicketProblema || NULO)],
      ['Locución de IVR', i.LocucionIvr === true ? 'Sí' : i.LocucionIvr === false ? 'No' : NULO],
      ['Registrado', esc(fechaHora(i.CreadoUtc)) + ' por ' + esc(i.CreadoPor)],
      ['Última modificación', i.ModificadoUtc ? esc(fechaHora(i.ModificadoUtc)) + ' por ' + esc(i.ModificadoPor) : NULO],
    ];
    var html = '<dl class="inc-campos">' + campos.map(function (c) { return '<dt>' + c[0] + '</dt><dd>' + c[1] + '</dd>'; }).join('') + '</dl>';
    html += '<h4>Descripción</h4><p class="inc-texto">' + esc(i.Descripcion || NULO) + '</p>';
    html += '<h4>Solución</h4><p class="inc-texto">' + esc(i.Solucion || NULO) + '</p>';
    html += '<h4>Impacto en el negocio</h4><p class="inc-texto">' + esc(i.ImpactoNegocio || NULO) + '</p>';
    // Solo llega al equipo (sql/59 y el handler); a los demas, null.
    if (d.bitacora) {
      html += '<h4>Bitácora (equipo de Incidentes)</h4><dl class="inc-campos"><dt>Bitácora IM</dt><dd>' +
        esc({ APLICA: 'Aplica', NA: 'N/A', REVISAR: 'Revisar', OK: 'OK' }[d.bitacora.Estado] || NULO) +
        '</dd><dt>Observaciones</dt><dd><span class="inc-texto">' + esc(d.bitacora.Observaciones || NULO) + '</span></dd></dl>';
    }
    html += '<div class="inc-det-cols"><div>' + lista('Afectados', d.afectados || [], function (a) {
      // Lo capturado ahora repite el codigo o el nombre del tipo en la descripcion.
      var repetida = !a.Descripcion || a.Descripcion === a.Clave || a.Descripcion === tipoAfectado(a.Tipo);
      return '<strong>' + esc(tipoAfectado(a.Tipo)) + '</strong>' + (a.Clave ? ' ' + esc(a.Clave) : '') +
        (repetida ? '' : ' — ' + esc(a.Descripcion));
    }, 'Sin afectados registrados.') + '</div><div>' + lista('Participantes', d.participantes || [], function (p) {
      return '<strong>' + esc(p.Rol === 'RESPONSABLE' ? 'Responsable' : 'Apoyo') + '</strong> ' + esc(p.Nombre || p.Usuario);
    }, 'Sin participantes asignados.') + '</div></div>';
    html += lista('Línea de tiempo', d.eventos || [], function (e) {
      return '<span class="inc-ev-fecha">' + esc(fechaHora(e.FechaUtc)) + '</span> <strong>' + esc(e.Evento) + '</strong> · ' +
        esc(e.Actor) + (e.Detalle ? '<div class="inc-nota">' + esc(e.Detalle) + '</div>' : '');
    }, 'Sin eventos.');
    html += '<p class="inc-nota inc-proxima">Actualizar, asignar y cambiar el estado desde aquí llegan en la siguiente fase.</p>';
    $('det-cuerpo').innerHTML = html;
  }

  function abrirDetalle(id, fondo) {
    detalleAbierto = id;
    var caja = $('detalle');
    caja.hidden = false;
    if (!fondo) $('det-cuerpo').innerHTML = '<p class="inc-nota">Cargando…</p>';
    return pedir(API_DETALLE + '?id=' + encodeURIComponent(id)).then(function (r) {
      if (detalleAbierto !== id) return;
      pintarDetalle(r.datos);
      if (!fondo) caja.scrollIntoView({ behavior: 'smooth', block: 'start' });
    }, function (err) {
      if (detalleAbierto !== id || fondo) return;
      $('det-titulo').textContent = 'Detalle';
      $('det-cuerpo').innerHTML = '<p class="inc-nota">' + esc(err.estado === 404 ? 'El incidente no existe o no tienes acceso a él.' : err.message) + '</p>';
    });
  }

  // --------------------------------------------------------------- alta
  // El token identifica UNA captura: se conserva en los reintentos (un envio
  // que llego a la base pero cuya respuesta se perdio regresa el mismo
  // incidente, nuevo=false, en vez de duplicarlo) y se renueva al registrar o
  // limpiar. crypto.randomUUID solo existe en contexto seguro (https o
  // localhost); getRandomValues existe tambien en http con nombre de host.
  var tokenAlta = null, enviandoAlta = false, restrAutomatico = false;

  function nuevoToken() {
    var b = new Uint8Array(16);
    raiz.crypto.getRandomValues(b);
    return uuidDesdeBytes(b);
  }

  function msgAlta(texto, error) {
    var m = $('alta-msg');
    m.textContent = texto || '';
    m.classList.toggle('inc-msg-error', !!error);
  }

  // Seguridad siempre se guarda restringida (usp_Incidente_Crear): el control
  // lo muestra marcado y fijo para que no parezca que se puede elegir.
  function sincronizarRestringido() {
    var restr = $('al-restr');
    var seg = !!categoriasSeguridad[$('al-categoria').value];
    if (seg) {
      if (!restr.checked) { restr.checked = true; restrAutomatico = true; }
    } else if (restrAutomatico) {
      restr.checked = false; restrAutomatico = false;
    }
    restr.disabled = seg;
    $('al-restr-nota').textContent = seg
      ? 'Los incidentes de seguridad siempre son restringidos.'
      : 'Solo lo ven quienes tienen «Ve restringidos», quien lo registra y sus participantes.';
  }

  function abrirAlta() {
    $('alta-ok').hidden = true;
    $('alta').hidden = false;
    var tope = ahoraMexicoLocal(Date.now());
    Array.prototype.forEach.call($('alta-form').querySelectorAll('[data-tope]'), function (el) { el.max = tope; });
    sincronizarFin();
    if (!tokenAlta) tokenAlta = nuevoToken();
    $('alta').scrollIntoView({ behavior: 'smooth', block: 'start' });
    $('al-aplicacion').focus({ preventScroll: true });
  }

  // Lo que form.reset() no conoce. Corre desde el evento reset: no llamar
  // reset() aqui.
  // Fin obligatorio salvo "Pendiente" (D-09), y la duracion mientras se escribe.
  function sincronizarFin() {
    var pendiente = $('al-estado').value === 'ABIERTO';
    $('al-fin').required = !pendiente;
    $('al-fin-oblig').hidden = pendiente;
    var n = minutosEntre($('al-inicio').value, $('al-fin').value);
    $('al-duracion').textContent = n === null
      ? ($('al-inicio').value && $('al-fin').value ? 'El fin va antes del inicio.' : '')
      : 'Duración: ' + duracionTexto(n);
  }

  function limpiarAlta() {
    CAMPOS_SUGERIDOS.forEach(function (c) { sincronizarOtro(c[0], false); });
    if (raiz.Desplegable) Desplegable.repintar();
    sincronizarFin();
    restrAutomatico = false;
    sincronizarRestringido();
    msgAlta('');
    tokenAlta = nuevoToken();
  }

  function registrar(ev) {
    ev.preventDefault();
    if (enviandoAlta) return;
    // Los select del alta no llevan "required": montados quedan ocultos y el
    // navegador bloquearia el envio con un aviso que no se ve. Se revisan aqui
    // (y la base los vuelve a exigir).
    var falta = !$('al-severidad').value ? 'la severidad' : !$('al-categoria').value ? 'la categoría del módulo'
      : !valorSugerido('al-aplicacion').trim() ? 'la aplicación (o escribe una con «Otro»)' : null;
    if (falta) {
      msgAlta('Elige ' + falta + '.', true);
      return;
    }
    if (!tokenAlta) tokenAlta = nuevoToken();
    enviandoAlta = true;
    $('al-enviar').disabled = true;
    msgAlta('Registrando…');
    return enviar(API_GUARDAR + '?accion=crear', {
      token: tokenAlta,
      titulo: $('al-titulo').value, severidad: $('al-severidad').value, categoria: $('al-categoria').value,
      descripcion: $('al-desc').value, impacto: $('al-impacto').value, inicio_impacto: $('al-inicio').value,
      estado: $('al-estado').value, tipo: $('al-tipo').value, aplicacion: valorSugerido('al-aplicacion'),
      categoria_ruta: valorSugerido('al-ruta'), notifico: valorSugerido('al-notifico'), resolutor: valorSugerido('al-resolutor'),
      ubicacion: $('al-ubicacion').value, sucursales: $('al-sucursales').value, ticket_padre: $('al-ticket').value,
      tickets_relacionados: $('al-relacionados').value, ticket_problema: $('al-problema').value,
      locucion_ivr: $('al-ivr').value, solucion: $('al-solucion').value, ocurrio: $('al-ocurrio').value,
      aviso_im: $('al-aviso').value, war_room: $('al-wr').value, fin_impacto: $('al-fin').value,
      bitacora: $('al-bitacora').value, bitacora_obs: $('al-bitacora-obs').value,
      restringido: $('al-restr').checked ? '1' : '0', afectados: afectadosJson(elegidos('al-afectados')),
    }).then(function (r) {
      var d = r.datos || {};
      $('alta-form').reset();
      limpiarAlta();
      $('alta').hidden = true;
      var ok = $('alta-ok');
      ok.textContent = d.nuevo
        ? 'Incidente registrado.'
        : 'Esa captura ya se había registrado; se muestra el incidente que ya existía (lo que cambiaste después no se guardó).';
      ok.hidden = false;
      return cargar(false).then(function () { return abrirDetalle(d.idIncidente, false); });
    }, function (err) {
      msgAlta(err.message, true);
    }).then(function () {
      enviandoAlta = false;
      $('al-enviar').disabled = false;
    });
  }

  // -------------------------------------------------------------- roles
  function msgRoles(texto, error) {
    var m = $('roles-msg');
    m.textContent = texto || '';
    m.classList.toggle('inc-msg-error', !!error);
  }

  function cargarRoles() {
    return pedir(API_ROLES).then(function (r) { pintarRoles(r.datos.roles || []); }, function (err) { msgRoles(err.message, true); });
  }

  function opcionesRol(actual) {
    return Object.keys(ROLES).map(function (k) {
      return '<option value="' + k + '"' + (k === actual ? ' selected' : '') + '>' + esc(ROLES[k]) + '</option>';
    }).join('');
  }

  function pintarRoles(filas) {
    var yo = sesion && sesion.usuario ? String(sesion.usuario).toUpperCase() : '';
    $('roles-tbody').innerHTML = filas.map(function (f) {
      var propia = String(f.Usuario).toUpperCase() === yo;
      var dis = propia ? ' disabled title="Tu propia cuenta la cambia otro administrador"' : '';
      // ADM global: ADMIN con restringidos aunque su fila diga otra cosa.
      var global = f.AdmGlobal ? ' <span class="inc-nota" title="Administrador global: es ADMIN y ve restringidos en todo modulo">(ADM global)</span>' : '';
      return '<tr data-usuario="' + esc(f.Usuario) + '" data-version="' + esc(f.Version || '') + '">' +
        '<td>' + esc(f.Usuario) + global + '</td><td>' + esc(f.Nombre || NULO) + '</td>' +
        '<td><select data-campo="rol"' + dis + ' aria-label="Rol">' + opcionesRol(f.Rol) + '</select></td>' +
        '<td><input type="checkbox" data-campo="restr"' + (f.VeRestringidos ? ' checked' : '') + dis + ' aria-label="Ve restringidos"></td>' +
        '<td><input type="checkbox" data-campo="activo"' + (f.Activo ? ' checked' : '') + dis + ' aria-label="Activo"></td>' +
        '<td><input data-campo="motivo" maxlength="500"' + dis + ' aria-label="Motivo del cambio"></td>' +
        '<td><button type="button" class="btn linea chico" data-guardar' + dis + '>Guardar</button></td></tr>';
    }).join('');
    if (raiz.Desplegable) Desplegable.montar($('roles-tbody'));
  }

  function guardarRol(tr) {
    var campo = function (n) { return tr.querySelector('[data-campo="' + n + '"]'); };
    return enviar(API_ROLES + '?accion=cambiar', {
      usuario: tr.getAttribute('data-usuario'), version: tr.getAttribute('data-version'),
      rol: campo('rol').value, ve_restringidos: campo('restr').checked ? '1' : '0',
      activo: campo('activo').checked ? '1' : '0', motivo: campo('motivo').value,
    }).then(function () { msgRoles('Cambio guardado.'); return cargarRoles(); },
            function (err) { msgRoles(err.message, true); });
  }

  function altaRol(ev) {
    ev.preventDefault();
    return enviar(API_ROLES + '?accion=alta', {
      usuario: $('ra-usuario').value, nombre: $('ra-nombre').value, rol: $('ra-rol').value,
      ve_restringidos: $('ra-restr').checked ? '1' : '0', motivo: $('ra-motivo').value,
    }).then(function () {
      $('rol-alta').reset();
      if (raiz.Desplegable) Desplegable.repintar();
      msgRoles('Cuenta dada de alta.');
      return cargarRoles();
    }, function (err) { msgRoles(err.message, true); });
  }

  // ---------------------------------------------------------- historico
  // Vista aparte de solo lectura (crit). Al abrirla se esconde la vista en
  // vivo sin borrarla ni recargarla; la primera consulta se hace al abrirla,
  // no al entrar a la pestaña. No tiene refresco automatico: el Excel no
  // cambia mientras se mira.
  // Paginas de 100 que corta el servidor. histConsulta = los filtros de la
  // ultima busqueda (no lo que este escrito en el formulario sin buscar):
  // anterior / siguiente los conservan; Buscar vuelve a la pagina 1.
  // Detalle: uno a la vez, en una fila debajo de la suya, pedido al abrirlo.
  var vistaHistorica = false, histPedida = false, histTurno = 0;
  var histConsulta = null, histPagina = 1, histInfo = null;
  var histAbierto = null, histDetTurno = 0;

  function ponerVista(historica) {
    vistaHistorica = historica;
    $('vista-vivo').setAttribute('aria-selected', historica ? 'false' : 'true');
    $('vista-hist').setAttribute('aria-selected', historica ? 'true' : 'false');
    $('vista-vivo').tabIndex = historica ? -1 : 0;
    $('vista-hist').tabIndex = historica ? 0 : -1;
    $('vivo').hidden = historica;
    $('hist-vista').hidden = !historica;
    // Registrar y Actualizar son de la vista en vivo.
    $('btn-nuevo').hidden = historica || !(sesion && sesion.permisos && sesion.permisos.crear);
    $('btn-actualizar').hidden = historica;
    $('estado').hidden = historica;
    if (historica && !histPedida) {
      histPedida = true;
      var p = periodoPorOmision(Date.now());
      $('h-desde').value = p.desde;
      $('h-hasta').value = p.hasta;
      buscarHistorico();
    }
  }

  function filtrosHistorico() {
    var f = { desde: $('h-desde').value, hasta: $('h-hasta').value, texto: $('h-texto').value };
    FILTROS_HISTORICO.forEach(function (k) { f[k] = elegidos('h-' + k); });
    return f;
  }

  // Opciones del periodo (sql/60). Lo ya elegido se conserva aunque el
  // periodo nuevo no lo tenga, para que no se pierda el filtro en silencio.
  // Sin opciones (base sin sql/60) los filtros no se muestran.
  function ponerOpcionesHistorico(op) {
    Array.prototype.forEach.call(document.querySelectorAll('.inc-h-filtro'), function (c) { c.hidden = !op; });
    if (!op) return;
    FILTROS_HISTORICO.forEach(function (k) {
      var sel = $('h-' + k), marcados = elegidos('h-' + k), vistos = {};
      var nuevas = (op[k] || []).map(function (o) { vistos[String(o.Valor).toUpperCase()] = true; return [o.Valor, o.Valor + ' (' + entero(o.N) + ')']; });
      marcados.forEach(function (v) { if (!vistos[v.toUpperCase()]) nuevas.push([v, v + ' (0)']); });
      var actual = Array.prototype.map.call(sel.options, function (o) { return o.value + '|' + o.text; }).join('\n');
      if (actual === nuevas.map(function (n) { return n[0] + '|' + n[1]; }).join('\n')) return;
      sel.innerHTML = '';
      nuevas.forEach(function (n) {
        var o = document.createElement('option');
        o.value = n[0]; o.textContent = n[1]; o.selected = marcados.indexOf(n[0]) >= 0;
        sel.appendChild(o);
      });
    });
    if (raiz.Desplegable) Desplegable.repintar();
  }

  function histEstado(texto) { $('hist-estado').textContent = texto || ''; }

  // ------------------------------------------------ descarga en Excel
  // Primero se confirma en la pagina (no con confirm(): bloquearia el
  // refresco y no se puede estilizar) con los filtros tal como estan en el
  // formulario al pulsar; eso es lo que se descarga.
  var excelListo = null, descargaPendiente = null, descargando = false;
  function cargarExcelJS() {
    return excelListo || (excelListo = new Promise(function (ok, mal) {
      if (raiz.ExcelJS) return ok(raiz.ExcelJS);
      var s = document.createElement('script');
      s.src = EXCELJS_URL;
      s.onload = function () { raiz.ExcelJS ? ok(raiz.ExcelJS) : mal(new Error('ExcelJS no se inicio.')); };
      s.onerror = function () { mal(new Error('No se pudo cargar el generador de Excel.')); };
      document.head.appendChild(s);
    }).catch(function (e) { excelListo = null; throw e; }));
  }

  function igualesFiltros(a, b) { return !!a && !!b && consultaHistorico(a) === consultaHistorico(b); }

  function confirmarDescarga() {
    if (descargando) return;
    var f = filtrosHistorico(), panel = $('h-confirmar');
    var invalido = errorPeriodo(f.desde, f.hasta);
    $('h-conf-estado').textContent = '';
    if (invalido) {
      descargaPendiente = null;
      panel.hidden = false;
      panel.classList.remove('sin-filtros');
      $('h-conf-tit').textContent = 'No se puede descargar: ' + invalido;
      $('h-conf-lista').innerHTML = '';
      $('h-conf-aviso').hidden = true;
      $('h-conf-si').hidden = true;
      return;
    }
    var res = resumenFiltrosHistorico(f);
    descargaPendiente = f;
    $('h-conf-tit').textContent = 'Vas a descargar la información que corresponde a los filtros actuales:';
    $('h-conf-lista').innerHTML = res.lineas.map(function (l) {
      return '<li><strong>' + esc(l[0]) + ':</strong> ' + esc(l[1]) + '</li>';
    }).join('');
    // El total solo se conoce si la tabla muestra justo esa consulta.
    var total = igualesFiltros(f, histConsulta) && histInfo ? histInfo.total : null;
    $('h-conf-aviso').hidden = !res.sinFiltros;
    $('h-conf-aviso').textContent = res.sinFiltros
      ? 'Atención: no elegiste ningún filtro. Se descargará todo el histórico del periodo' +
        (total !== null ? ' (' + entero(total) + ' registros)' : '') + '. Si solo necesitas una parte, cancela y elige filtros.'
      : '';
    panel.classList.toggle('sin-filtros', res.sinFiltros);
    $('h-conf-si').hidden = false;
    $('h-conf-si').textContent = res.sinFiltros ? 'Descargar todo' : 'Descargar';
    panel.hidden = false;
    $('h-conf-si').focus();
  }

  function cerrarConfirmacion() {
    descargaPendiente = null;
    $('h-confirmar').hidden = true;
  }

  function descargarHistorico() {
    var f = descargaPendiente;
    if (!f || descargando) return Promise.resolve(null);
    descargando = true;
    $('h-conf-si').disabled = true;
    $('h-conf-estado').textContent = 'Preparando el Excel…';
    return Promise.all([pedir(API_HISTORICO_EXPORTAR + '?' + consultaHistorico(f)), cargarExcelJS()])
      .then(function (r) { return armarLibro(r[1], r[0].datos || {}, f); })
      .then(function (n) {
        $('h-conf-estado').textContent = 'Listo: se descargaron ' + entero(n) + (n === 1 ? ' registro.' : ' registros.');
        descargaPendiente = null;
        $('h-conf-si').hidden = true;
      }, function (err) {
        $('h-conf-estado').textContent = err.estado === 403 ? 'Tu cuenta no tiene acceso al histórico de incidentes.'
          : 'No se pudo descargar: ' + err.message;
      })
      .then(function () { descargando = false; $('h-conf-si').disabled = false; });
  }

  var RELLENO_SEVERIDAD = { S1: 'FFF4CCCC', S2: 'FFFCE4CC', S3: 'FFFFF6CC' };
  function armarLibro(ExcelJS, d, f) {
    var filas = d.registros || [];
    var columnas = columnasExcel(!!d.bitacora);
    var libro = new ExcelJS.Workbook();
    libro.created = new Date();
    var hoja = libro.addWorksheet('Incidentes', { views: [{ state: 'frozen', ySplit: 1 }] });
    hoja.columns = columnas.map(function (c) {
      var fmt = c[3] === 'fecha' ? 'm/d/yy h:mm' : c[3] === 'hora' ? 'h:mm' : c[3] === 'duracion' ? '[h]:mm:ss' : undefined;
      return { header: c[0], width: c[2], style: fmt ? { numFmt: fmt } : {} };
    });
    filas.forEach(function (r) { hoja.addRow(filaExcelHistorico(r, columnas)); });
    var cab = hoja.getRow(1);
    cab.font = { bold: true, color: { argb: 'FFFFFFFF' } };
    cab.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF1F3864' } };
    cab.alignment = { vertical: 'middle', wrapText: true };
    cab.height = 32;
    hoja.autoFilter = { from: { row: 1, column: 1 }, to: { row: 1, column: columnas.length } };
    var colSev = columnas.map(function (c) { return c[1]; }).indexOf('Severidad') + 1;
    if (colSev > 0) hoja.getColumn(colSev).eachCell(function (celda, n) {
      var argb = n > 1 && RELLENO_SEVERIDAD[String(celda.value || '').trim().toUpperCase()];
      if (argb) celda.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb } };
    });

    var info = libro.addWorksheet('Filtros');
    info.columns = [{ header: 'Filtro', width: 16 }, { header: 'Valor', width: 60 }];
    info.getRow(1).font = { bold: true };
    resumenFiltrosHistorico(f).lineas.forEach(function (l) { info.addRow(l); });
    info.addRow(['Registros', filas.length]);
    info.addRow(['Generado', ahoraMexicoLocal(Date.now()).replace('T', ' ') + ' (hora de México)']);
    info.addRow(['Nota', 'Contraseñas y claves en texto libre van tapadas.' + (d.bitacora ? '' : ' Sin Bitácora IM: es solo del equipo de Incidentes.')]);

    return libro.xlsx.writeBuffer().then(function (buf) {
      var url = URL.createObjectURL(new Blob([buf], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' }));
      var a = document.createElement('a');
      a.href = url;
      a.download = nombreArchivoHistorico(f);
      document.body.appendChild(a);
      a.click();
      a.remove();
      setTimeout(function () { URL.revokeObjectURL(url); }, 10000);
      return filas.length;
    });
  }

  // Con error no se dejan a la vista los resultados de la consulta anterior:
  // parecerian la respuesta a la que fallo.
  function histError(texto) {
    $('hist-error').hidden = !texto;
    $('hist-error-msg').textContent = texto || '';
    if (!texto) return;
    cerrarDetalleHistorico();
    $('hist-tabla').hidden = true;
    $('hist-tbody').innerHTML = '';
    $('hist-vacio').hidden = true;
    $('hist-sinfecha').hidden = true;
    $('hist-paginas').hidden = true;
    $('hist-total').textContent = '';
  }

  // Buscar (o abrir la vista): filtros nuevos, pagina 1.
  function buscarHistorico() {
    var f = filtrosHistorico();
    var invalido = errorPeriodo(f.desde, f.hasta);
    // Sin consulta valida, Reintentar vuelve a leer el formulario.
    if (invalido) { histConsulta = null; histError(invalido); return Promise.resolve(null); }
    histConsulta = f;
    return cargarHistorico(1);
  }

  // delta -1 / +1 sobre la pagina que mostro el servidor, con los mismos filtros.
  function cambiarPaginaHistorico(delta) {
    if (!histConsulta || !histInfo) return;
    var p = histInfo.pagina + delta;
    if (p < 1 || p > histInfo.paginas) return;
    cargarHistorico(p);
  }

  function cargarHistorico(pagina) {
    if (!histConsulta) return buscarHistorico();
    var f = histConsulta, turno = ++histTurno;
    histPagina = pagina || histPagina || 1;
    cerrarDetalleHistorico();
    histError(null);
    histEstado('Cargando…');
    $('hist-ant').disabled = true;
    $('hist-sig').disabled = true;
    return pedir(API_HISTORICO + '?' + consultaHistorico(f, histPagina)).then(function (r) {
      if (turno !== histTurno) return;
      histEstado('');
      ponerOpcionesHistorico((r.datos || {}).opciones);
      pintarHistorico(r.datos || {}, !!String(f.texto || '').trim() || FILTROS_HISTORICO.some(function (k) { return (f[k] || []).length; }));
    }, function (err) {
      if (turno !== histTurno) return;
      histEstado('');
      histError(err.estado === 403 ? 'Tu cuenta no tiene acceso al histórico de incidentes.'
        : err.estado === 400 ? err.message
        : 'No se pudo cargar el histórico: ' + err.message);
    });
  }

  function tiendaTexto(r) {
    var partes = [];
    if (r.TiendaNumero != null) partes.push(String(r.TiendaNumero));
    if (r.TiendaNombre) partes.push(r.TiendaNombre);
    return partes.length ? partes.join(' · ') : (r.Tienda || NULO);
  }

  var CHEVRON = '<svg class="inc-chev-ico" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M9.5 6.5 15 12l-5.5 5.5"/></svg>';

  function pintarHistorico(d, conTexto) {
    var filas = d.registros || [];
    var resumen = d.resumen || {};
    var info = histInfo = paginasHistorico(resumen);
    histPagina = info.pagina;
    $('hist-total').textContent = info.texto;
    $('hist-paginas').hidden = info.paginas <= 1;
    $('hist-pagina').textContent = info.paginas > 0 ? 'Página ' + info.pagina + ' de ' + info.paginas : '';
    $('hist-ant').disabled = !info.anterior;
    $('hist-sig').disabled = !info.siguiente;
    $('hist-tabla').hidden = filas.length === 0;
    var vacio = $('hist-vacio');
    vacio.hidden = filas.length > 0;
    vacio.textContent = conTexto ? 'Ningún registro en ese periodo con esa búsqueda.' : 'Ningún registro en ese periodo.';
    var sinFecha = textoSinFecha(resumen.SinFecha);
    $('hist-sinfecha').hidden = !sinFecha;
    $('hist-sinfecha').textContent = sinFecha || '';
    $('hist-caja').scrollTop = 0;
    $('hist-tbody').innerHTML = filas.map(function (r) {
      var id = esc(r.IncidenteId);
      return '<tr class="inc-hist-fila" data-id="' + id + '">' +
        '<td class="inc-chev-col"><button type="button" class="inc-chev" data-hist-exp="' + id + '" aria-expanded="false"' +
          ' aria-controls="inc-hist-detalle" aria-label="Ver detalle del registro ' + id + '">' + CHEVRON + '</button></td>' +
        '<td class="inc-fecha">' + esc(fechaSinZona(r.FechaInicio)) + '</td>' +
        '<td class="inc-fecha">' + esc(fechaSinZona(r.FechaFin)) + '</td>' +
        '<td class="num">' + esc(entero(r.DuracionMin)) + '</td>' +
        '<td>' + esc(r.Tipo || NULO) + '</td>' +
        '<td>' + esc(r.Severidad || NULO) + '</td>' +
        '<td>' + esc(r.Estado || NULO) + '</td>' +
        '<td>' + esc(tiendaTexto(r)) + '</td>' +
        '<td>' + esc(r.Aplicacion || NULO) + '</td>' +
        '<td>' + esc(r.Categoria || NULO) + '</td>' +
        '<td>' + esc(r.TicketPadreCodigo || NULO) + '</td>' +
        '<td class="num">' + esc(entero(r.TicketsMA)) + '</td></tr>';
    }).join('');
  }

  // Detalle. Cada campo: [columna, rotulo, tipo]; tipo 'texto' preserva
  // saltos de linea. Lo que el servidor no pudo revisar llega null y nombrado
  // en SinRevisar: se dice, no se muestra.
  var GRUPOS_HISTORICO = [
    ['Identificación', [['Tienda', 'Tienda'], ['TiendaNumero', 'Número de tienda'], ['TiendaNombre', 'Nombre de tienda'],
      ['CantidadSucursales', 'Sucursales'], ['TicketPadre', 'Ticket padre'], ['TicketPadreCodigo', 'Código del ticket padre'],
      ['TicketsRelacionados', 'Número de tickets'], ['TicketProblema', 'Ticket de problema'], ['OtroTicket', 'Otro ticket'], ['IM', 'IM']]],
    ['Tiempos (tal como están en el Excel)', [['FechaInicio', 'Inicio', 'fecha'], ['FechaFin', 'Fin', 'fecha'], ['DuracionMin', 'Duración (min)'],
      ['HoraIncidente', 'Hora del incidente', 'hora'], ['HoraAvisoIM', 'Hora de aviso a IM', 'hora'], ['HoraWR', 'Hora WR', 'hora'],
      ['AvisoMin', 'Aviso (min)'], ['Anio', 'Año'], ['Mes', 'Mes']]],
    ['Clasificación', [['Tipo', 'Tipo'], ['Severidad', 'Severidad'], ['Prioridad', 'Prioridad'], ['Estado', 'Estado'],
      ['Resolutor', 'Resolutor'], ['Aplicacion', 'Aplicación'], ['Categoria', 'Categoría'], ['AplicacionMA', 'Aplicación (MA)'],
      ['FamiliaIM', 'Familia IM'], ['CausaIM', 'Causa IM'], ['Origen', 'Origen'], ['OrigenDetalle', 'Detalle del origen'],
      ['Alcance', 'Alcance'], ['Intermitente', 'Intermitente', 'bool'], ['RespaldoFallo', 'Falló el respaldo', 'bool'],
      ['Detecto', 'Detectó'], ['QuienNotifico', 'Quién notificó'], ['SeRealizoCambio', '¿Se realizó cambio?'],
      ['LocucionIVR', 'Locución IVR'], ['Nivel2', 'Nivel 2'], ['Nivel3', 'Nivel 3'],
      ['C1', 'C1'], ['C2', 'C2'], ['C3', 'C3'], ['C4', 'C4']]],
    ['Texto libre', [['Descripcion', 'Descripción', 'texto'], ['Solucion', 'Solución', 'texto'], ['Avisos', 'Avisos', 'texto']]],
  ];
  // Solo llega si el servidor dice bitacora: true (equipo de Incidentes).
  var GRUPO_BITACORA = ['Bitácora (equipo de Incidentes)', [['BitacoraIM', 'Bitácora IM', 'texto'], ['Observaciones', 'Observaciones', 'texto']]];

  function enLista(lista, clave) { return !!lista && lista.indexOf(clave) >= 0; }

  function valorHistorico(r, c) {
    var clave = c[0], tipo = c[2], v = r[clave];
    if (enLista(r.SinRevisar, clave)) return '<span class="inc-no-revisado">No se pudo revisar este texto; no se muestra.</span>';
    var html;
    if (tipo === 'fecha') html = esc(fechaSinZona(v));
    else if (tipo === 'hora') html = esc(horaSinZona(v));
    else if (tipo === 'bool') html = v === true ? 'Sí' : v === false ? 'No' : NULO;
    else if (v === null || v === undefined || v === '') html = NULO;
    else html = tipo === 'texto' ? '<span class="inc-texto">' + esc(v) + '</span>' : esc(v);
    if (enLista(r.Recortados, clave)) html += ' <span class="inc-nota">(recortado: el texto completo es más largo)</span>';
    return html;
  }

  function htmlGrupoHistorico(r, g) {
    return '<h4>' + esc(g[0]) + '</h4><dl class="inc-campos">' + g[1].map(function (c) {
      return '<dt>' + esc(c[1]) + '</dt><dd>' + valorHistorico(r, c) + '</dd>';
    }).join('') + '</dl>';
  }

  function htmlDetalleHistorico(d) {
    var r = d.registro || {};
    var html = '<h4 class="inc-hist-exp-tit"><span class="inc-hist-rotulo">Histórico</span> ' + esc(tiendaTexto(r)) + ' · ' + esc(fechaSinZona(r.FechaInicio)) + '</h4>';
    html += GRUPOS_HISTORICO.map(function (g) { return htmlGrupoHistorico(r, g); }).join('');
    html += d.bitacora === true ? htmlGrupoHistorico(r, GRUPO_BITACORA)
      : '<p class="inc-nota">La bitácora IM y las observaciones solo las ve el equipo de Incidentes.</p>';
    html += '<h4>Procedencia</h4><dl class="inc-campos">' +
      '<dt>Origen</dt><dd>' + esc('Excel: hoja ' + (r.Hoja || NULO) + ', fila ' + (r.Fila != null ? r.Fila : NULO)) + '</dd>' +
      '<dt>Fuente</dt><dd>' + esc(r.Fuente || NULO) + '</dd>' +
      '<dt>Cargado</dt><dd>' + esc(fechaSinZona(r.CreadoEn)) + '</dd>' +
      '<dt>Modificado</dt><dd>' + esc(fechaSinZona(r.ModificadoEn)) + '</dd></dl>';
    var tickets = d.tickets || [];
    html += '<h4>Tickets ligados</h4>';
    html += tickets.length
      ? '<div class="inc-tabla-caja"><table><thead><tr><th scope="col">Código</th><th scope="col">Fecha de registro</th>' +
        '<th scope="col">Tienda</th><th scope="col">Motivo</th><th scope="col">Motivo final</th><th scope="col">Sin contacto</th>' +
        '<th scope="col">Alcance</th></tr></thead><tbody>' + tickets.map(function (t) {
          return '<tr><td>' + valorHistorico(t, ['CodigoTicket']) + '</td><td class="inc-fecha">' + esc(fechaSinZona(t.FechaRegistro)) + '</td>' +
            '<td>' + valorHistorico(t, ['Tienda']) + '</td><td>' + valorHistorico(t, ['Motivo']) + '</td>' +
            '<td>' + valorHistorico(t, ['MotivoFinal']) + '</td><td>' + valorHistorico(t, ['SinContacto', '', 'bool']) + '</td>' +
            '<td>' + valorHistorico(t, ['Alcance']) + '</td></tr>';
        }).join('') + '</tbody></table></div>'
      : '<p class="inc-nota">Sin tickets ligados a este registro.</p>';
    html += '<p class="inc-nota">Solo se listan los tickets ligados al registro en el Excel; puede haber otros que no se ligaron.</p>';
    return html;
  }

  // Vacia y oculta el panel y devuelve el chevron a cerrado. Una respuesta
  // que llegue despues ya no encuentra su turno y se descarta.
  function cerrarDetalleHistorico() {
    histDetTurno++;
    histAbierto = null;
    var det = $('hist-detalle');
    det.hidden = true;
    det.innerHTML = '';
    det.removeAttribute('aria-busy');
    Array.prototype.forEach.call($('hist-tbody').querySelectorAll('tr.inc-hist-fila.abierta'), function (tr) {
      tr.classList.remove('abierta');
      var b = tr.querySelector('[data-hist-exp]');
      if (b) { b.setAttribute('aria-expanded', 'false'); b.setAttribute('aria-label', 'Ver detalle del registro ' + tr.getAttribute('data-id')); }
    });
  }

  // La misma fila la pliega; otra la reemplaza.
  function alternarDetalleHistorico(fila) {
    var id = fila.getAttribute('data-id');
    var mismo = histAbierto === id;
    cerrarDetalleHistorico();
    if (mismo) return null;
    histAbierto = id;
    var turno = histDetTurno;
    fila.classList.add('abierta');
    var b = fila.querySelector('[data-hist-exp]');
    if (b) { b.setAttribute('aria-expanded', 'true'); b.setAttribute('aria-label', 'Ocultar detalle del registro ' + id); }
    var caja = $('hist-detalle');
    caja.setAttribute('aria-label', 'Detalle del registro ' + id);
    caja.setAttribute('aria-busy', 'true');
    caja.innerHTML = '<p class="inc-nota">Cargando…</p>';
    caja.hidden = false;
    // Solo lo necesario para ver que el panel abrio; la tabla sigue a la mano.
    caja.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
    return pedir(API_HISTORICO_DETALLE + '?id=' + encodeURIComponent(id)).then(function (r) {
      if (turno !== histDetTurno) return;
      caja.innerHTML = htmlDetalleHistorico(r.datos || {});
      caja.removeAttribute('aria-busy');
    }, function (err) {
      if (turno !== histDetTurno) return;
      caja.removeAttribute('aria-busy');
      caja.innerHTML = '<p class="inc-nota inc-error-detalle">' + esc(
        err.estado === 404 ? 'El registro ya no existe en el histórico.'
          : err.estado === 403 ? 'Tu cuenta no tiene acceso al histórico de incidentes.'
            : 'No se pudo cargar el registro: ' + err.message) + '</p>';
    });
  }

  // Teclado del selector (patron tablist): flechas cambian de pestaña.
  function teclaVistas(ev) {
    if (ev.key !== 'ArrowLeft' && ev.key !== 'ArrowRight' && ev.key !== 'Home' && ev.key !== 'End') return;
    ev.preventDefault();
    var historica = ev.key === 'Home' ? false : ev.key === 'End' ? true : !vistaHistorica;
    ponerVista(historica);
    $(historica ? 'vista-hist' : 'vista-vivo').focus();
  }

  // ------------------------------------------------------------ arranque
  function limpiar() {
    ['f-severidad', 'f-estado', 'f-categoria'].forEach(function (id) {
      Array.prototype.forEach.call($(id).options, function (o) { o.selected = false; });
    });
    $('f-desde').value = ''; $('f-hasta').value = '';
    if (raiz.Desplegable) Desplegable.repintar();
    cargar(false);
  }

  function conectar() {
    ['f-severidad', 'f-estado', 'f-categoria', 'f-desde', 'f-hasta'].forEach(function (id) {
      $(id).addEventListener('change', function () { cargar(false); });
    });
    $('btn-limpiar').addEventListener('click', limpiar);
    $('reintentar').addEventListener('click', function () { cargar(false); });
    if (raiz.RefrescoAuto) RefrescoAuto.cablearBoton($('btn-actualizar'), actualizarAhora);
    else $('btn-actualizar').addEventListener('click', actualizarAhora);
    var abrir = function (ev) {
      var tr = ev.target.closest && ev.target.closest('tr[data-id]');
      if (tr) abrirDetalle(Number(tr.getAttribute('data-id')), false);
    };
    $('tbody').addEventListener('click', abrir);
    $('tbody').addEventListener('keydown', function (ev) {
      if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); abrir(ev); }
    });
    $('det-cerrar').addEventListener('click', function () { detalleAbierto = null; $('detalle').hidden = true; });
    $('rol-alta').addEventListener('submit', altaRol);
    $('btn-nuevo').addEventListener('click', abrirAlta);
    $('alta-cerrar').addEventListener('click', function () { $('alta').hidden = true; });
    $('alta-form').addEventListener('submit', registrar);
    // El evento reset llega ANTES de que el navegador limpie los campos: lo
    // demas se ajusta despues, con los campos ya vacios.
    $('alta-form').addEventListener('reset', function () { setTimeout(limpiarAlta, 0); });
    $('al-categoria').addEventListener('change', sincronizarRestringido);
    ['al-estado', 'al-inicio', 'al-fin'].forEach(function (id) {
      $(id).addEventListener('change', sincronizarFin);
      $(id).addEventListener('input', sincronizarFin);
    });
    $('al-restr').addEventListener('change', function () { restrAutomatico = false; });
    var tipos = $('al-afectados');
    Object.keys(TIPOS_AFECTADO).forEach(function (k) { opcion(tipos, k, TIPOS_AFECTADO[k]); });
    prepararDesplegablesAlta();
    if (raiz.Desplegable) raiz.Desplegable.montar($('alta-form'));
    if (raiz.Desplegable) raiz.Desplegable.montar($('rol-alta'));
    if (raiz.Desplegable) raiz.Desplegable.montar($('hist-form'));
    $('roles-tbody').addEventListener('click', function (ev) {
      var b = ev.target.closest && ev.target.closest('[data-guardar]');
      if (b && !b.disabled) guardarRol(b.closest('tr'));
    });

    $('vista-vivo').addEventListener('click', function () { ponerVista(false); });
    $('vista-hist').addEventListener('click', function () { ponerVista(true); });
    $('vistas').addEventListener('keydown', teclaVistas);
    $('hist-form').addEventListener('submit', function (ev) { ev.preventDefault(); buscarHistorico(); });
    $('h-descargar').addEventListener('click', confirmarDescarga);
    $('h-conf-si').addEventListener('click', descargarHistorico);
    $('h-conf-no').addEventListener('click', cerrarConfirmacion);
    // Reintentar repite la ultima consulta (misma pagina); sin una, busca.
    $('hist-reintentar').addEventListener('click', function () { cargarHistorico(histPagina); });
    $('hist-ant').addEventListener('click', function () { cambiarPaginaHistorico(-1); });
    $('hist-sig').addEventListener('click', function () { cambiarPaginaHistorico(1); });
    // Clic en la fila o en su chevron (Enter / espacio llegan como clic al boton).
    $('hist-tbody').addEventListener('click', function (ev) {
      if (!ev.target.closest) return;
      var tr = ev.target.closest('tr.inc-hist-fila');
      if (tr) alternarDetalleHistorico(tr);
    });
  }

  var arrancado = false;
  function arrancar() {
    if (arrancado || !$('kpis')) return;
    arrancado = true;
    conectar();
    if (raiz.DatosInfo) DatosInfo.mensaje($('estado'), 'Cargando…');
    pedir(API_SESION).then(function (r) {
      sesion = r.datos;
      if (!sesion || !sesion.rol) {
        mostrarError(new Error(sesion && sesion.verificacion === 'incompleta'
          ? 'No se pudo verificar tu acceso; intenta de nuevo.'
          : 'Tu cuenta no tiene un rol en Gestión de incidentes. Pídelo a un administrador del módulo.'));
        if (raiz.DatosInfo) DatosInfo.mensaje($('estado'), 'Sin acceso');
        return null;
      }
      if (sesion.permisos && sesion.permisos.crear) $('btn-nuevo').hidden = false;
      $('vistas').hidden = false;
      if (sesion.permisos && sesion.permisos.administrarRoles) {
        $('roles').hidden = false;
        cargarRoles();
      }
      return cargar(false);
    }, function (err) {
      mostrarError(err.estado === 404 ? new Error('El módulo no está habilitado en este servidor.') : err);
    });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', arrancar);
  else arrancar();

  raiz.TableroIncidentesModulo = {
    redimensionar: function () {},
    refrescar: refrescar,
    puedeRefrescar: puedeRefrescar,
  };
})(typeof window !== 'undefined' ? window : globalThis);
