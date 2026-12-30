/* =========================================================================
   incidentes/incidentes.js - Gestion de incidentes.

   1. Puro (IncidentesVista): formato y armado de consultas, sin DOM; lo
      prueba tools/tests/IncidentesVistaSmoke.js.
   2. Tablero: sesion -> lista unica (Excel + capturados) -> detalle, alta
      para SUPERVISOR / COORDINADOR / ADMIN (bitacora y restringido solo
      el equipo) y roles para ADMIN del modulo.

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

  // Los rotulos del formulario (sql/69). EN_ATENCION y CERRADO ya no se
  // eligen; un registro viejo que los tenga se muestra igual que la lista.
  var ESTADOS = {
    ABIERTO: 'En curso', EN_ATENCION: 'En curso', MITIGADO: 'En monitoreo',
    RESUELTO: 'Resuelto', CERRADO: 'Resuelto', CANCELADO: 'Cancelado',
  };
  // Rotulos de todo lo que puede estar guardado. SISTEMA y SERVICIO (usuario,
  // 2026-12-14) y TIENDA (2026-12-15) ya no se ofrecen pero hay registros que
  // los tienen; SUCURSAL necesita sql/72 (sin ella la base la rechaza, 51624).
  var TIPOS_AFECTADO = {
    TIENDA: 'Tienda', CITY_CLUB: 'City Club', CEDIS: 'CEDIS', CAD: 'CAD',
    CORPORATIVO: 'Corporativo', SISTEMA: 'Sistema', SERVICIO: 'Servicio', SUCURSAL: 'Sucursales', OTRO: 'Otro',
  };
  var TIPOS_AFECTADO_ALTA = ['SUCURSAL', 'CITY_CLUB', 'CEDIS', 'CAD', 'CORPORATIVO', 'OTRO'];
  // De donde salen las opciones de cada lista del Excel: fijas, el catalogo de
  // categorias (rutas), lo ya usado en el Excel (sugerencias, sql/59) y lo del
  // periodo de la lista (filtros, sql/60). Siempre con "Otro (escribir)": el
  // Excel tiene texto libre y no se le impone un catalogo, salvo CATEGORIA en
  // las aplicaciones de Modo Autónomo (categoriaEsCausa). max = largo que
  // acepta usp_Historico_Editar (51609).
  var LISTAS_HISTORICO = {
    TIPO: { fijas: ['Masivo', 'Puntual', 'Informativo'], periodo: 'tipo', max: 50 },
    SEVERIDAD: { periodo: 'severidad', max: 50 },
    APLICACION: { sugerencias: 'APLICACION', periodo: 'aplicacion', max: 200 },
    CATEGORIA: { rutas: true, sugerencias: 'CATEGORIA', max: 400 },
    RESOLUTOR: { sugerencias: 'RESOLUTOR', max: 200 },
    NOTIFICO: { sugerencias: 'NOTIFICO', max: 200 },
  };
  // Las aplicaciones que llevan causa de crit.Causa (Modo Autónomo, Sucursal
  // Aislada, Servidor TDA). La regla que manda es inc.tvf_AplicacionModoAutonomo
  // (sql/76); si cambia una, cambia la otra. Ehub y AGLSEHUBDB, solo si la base
  // ya la acepta (conEhub, sql/86): sin eso guardaria NULL en silencio.
  function aplicacionModoAutonomo(app, conEhub) {
    var t = String(app == null ? '' : app).normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
    if (conEhub && ['ehub', 'aglsehubdb'].indexOf(t.trim()) >= 0) return true;
    return ['autonom', 'aislad', 'servidor tda'].some(function (f) { return t.indexOf(f) >= 0; });
  }
  // Solo el rotulo: los codigos (COORDINADOR...) son los de la base y los procedimientos.
  var ROLES = { LECTOR: 'Solo consulta', RESPONDEDOR: 'Resolutor', SUPERVISOR: 'Supervisor', COORDINADOR: 'Incident manager', ADMIN: 'Administrador del módulo' };
  // Tipo de registro (sql/63): lo fija la base al registrar, por el rol.
  var REGISTROS = { INCIDENTES: 'Incident managers', SUPERVISOR: 'Supervisores' };

  function estadoTexto(e) { return ESTADOS[e] || (e || NULO); }
  function tipoAfectado(t) { return TIPOS_AFECTADO[t] || (t || NULO); }

  // SEV1 -> 'inc-sev inc-sev-1'. Un codigo raro no rompe la fila: sin nivel.
  function claseSeveridad(codigo) {
    var m = /^SEV([1-9])$/.exec(codigo || '');
    return 'inc-sev' + (m ? ' inc-sev-' + m[1] : '');
  }

  function activo(estado) { return estado === 'ABIERTO' || estado === 'EN_ATENCION' || estado === 'MITIGADO'; }

  // Codigo (CANCELADO) o rotulo de la lista unica (Cancelado).
  function cancelado(estado) { return String(estado || '').toUpperCase() === 'CANCELADO'; }

  // "aaaa-mm-ddThh:mm:ssZ" (UTC) -> "aaaa-mm-ddThh:mm" de Mexico, lo que pide
  // <input type="datetime-local">. Sin "Z" o raro: ''.
  function utcALocal(iso) {
    if (!iso || typeof iso !== 'string' || !/Z$/.test(iso)) return '';
    var ms = Date.parse(iso);
    if (!isFinite(ms)) return '';
    var d = new Date(ms + DESFASE_MS);
    return d.getUTCFullYear() + '-' + dos(d.getUTCMonth() + 1) + '-' + dos(d.getUTCDate()) +
      'T' + dos(d.getUTCHours()) + ':' + dos(d.getUTCMinutes());
  }

  // Solo lo que cambio entre dos lecturas del mismo formulario ({CAMPO:
  // valor}); '' y null son lo mismo, los lados del texto no cuentan. Asi lo
  // que no se toco no viaja (y un texto tapado por OcultarClaves no se
  // escribe de vuelta si no se edito).
  function cambiosEdicion(antes, ahora) {
    var norm = function (v) { v = v == null ? '' : String(v).trim(); return v; };
    var salida = {}, hay = false;
    Object.keys(ahora || {}).forEach(function (k) {
      if (norm((antes || {})[k]) === norm(ahora[k])) return;
      salida[k] = norm(ahora[k]) === '' ? null : norm(ahora[k]);
      hay = true;
    });
    return hay ? salida : null;
  }

  // Rotulos de inc.HistoricoCambio.Campo (sql/69).
  var CAMPOS_CAMBIO = {
    TIPO: 'Tipo', NOTIFICO: 'Quién notificó', HORA_INCIDENTE: 'Hora del incidente', HORA_AVISO: 'Hora de aviso al IM',
    HORA_WR: 'Hora de war room', INICIO: 'Inicio', FIN: 'Fin', TIENDA: 'Tienda', SUCURSALES: 'Sucursales',
    TICKET_PADRE: 'Ticket padre', TICKETS_RELACIONADOS: 'Tickets relacionados', TICKET_PROBLEMA: 'Ticket de problema',
    SEVERIDAD: 'Severidad', ESTADO: 'Estado', RESOLUTOR: 'Resolutor', APLICACION: 'Aplicación', CATEGORIA: 'Categoría',
    DESCRIPCION: 'Descripción', SOLUCION: 'Solución', LOCUCION_IVR: 'Locución de IVR', OBSERVACIONES: 'Observaciones de la bitácora',
    NOTIFICADO: 'Notificado / Enterado',
  };

  // Mensaje en español para una respuesta sin {error} del servidor (un
  // proxy, IIS o la red).
  function mensajeHttp(estado) {
    if (!estado) return 'No hubo respuesta del servidor. Revisa tu conexión e intenta de nuevo.';
    if (estado === 401 || estado === 403) return 'No tienes acceso a esta información.';
    if (estado === 404) return 'No se encontró lo que se pidió.';
    if (estado === 409) return 'Otro usuario cambió este registro: recarga e intenta de nuevo.';
    if (estado >= 500) return 'El servidor no pudo completar la solicitud (error ' + estado + '). Intenta de nuevo en un momento.';
    return 'La solicitud no se pudo completar (error ' + estado + ').';
  }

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
    if (r.TipoRegistro === 'SUPERVISOR') return 'Solo registros de supervisores. El Excel es de los Incident managers y no se suma aquí.';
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
      if (TIPOS_AFECTADO_ALTA.indexOf(t) < 0 || vistos[t]) return;
      vistos[t] = true;
      salida.push({ tipo: t, clave: null, descripcion: TIPOS_AFECTADO[t] });
    });
    return salida.length ? JSON.stringify(salida) : '';
  }

  // Que campos de lugar pide el alta segun lo elegido en "Que se afecto": con
  // un solo tipo se escribe el lugar; con varios, o con Sucursales (que ya es
  // "muchas tiendas"), cuantas sucursales. Sin nada elegido, los dos.
  function camposAfectacion(tipos) {
    tipos = tipos || [];
    if (!tipos.length) return { ubicacion: true, cantidad: true };
    var varios = tipos.length > 1 || tipos.indexOf('SUCURSAL') >= 0;
    return { ubicacion: !varios, cantidad: varios };
  }

  // Rotulo de una categoria del catalogo (ruta "/C1/C2/C3"): la jerarquia
  // "C1 › C2 › C3" si cabe; si no, solo la hoja, salvo que otra ruta de
  // `todas` tenga la misma hoja (entonces la jerarquia, para no confundirlas).
  // Solo cambia lo que se ve: el valor que se guarda sigue siendo la ruta.
  var MAX_ROTULO_CATEGORIA = 60;
  function partesRuta(ruta) {
    return String(ruta || '').split('/').map(function (x) { return x.trim(); }).filter(Boolean);
  }
  // La jerarquia completa; lo que no es ruta (texto del Excel) queda igual.
  function jerarquiaCategoria(ruta) {
    var partes = partesRuta(ruta);
    return String(ruta || '').charAt(0) === '/' && partes.length ? partes.join(' › ') : String(ruta || '');
  }
  function rotuloCategoria(ruta, todas) {
    var partes = partesRuta(ruta), completa = jerarquiaCategoria(ruta);
    if (completa === String(ruta || '')) return completa;
    var hoja = partes[partes.length - 1];
    if (completa.length <= MAX_ROTULO_CATEGORIA || partes.length === 1) return completa;
    var repetida = (todas || []).some(function (otra) {
      var p = partesRuta(otra);
      return otra !== ruta && p.length && p[p.length - 1].toLowerCase() === hoja.toLowerCase();
    });
    return repetida ? completa : hoja;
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
    if (REGISTROS[f.registro]) p.push('registro=' + f.registro);
    if (pagina !== undefined) p.push('pagina=' + (Math.floor(Number(pagina)) >= 1 ? Math.floor(Number(pagina)) : 1));
    return p.join('&');
  }

  // ------------------------------------------------- descarga del historico
  // Folio (vacio en lo del Excel; los capturados lo traen, sql/62) y las
  // columnas de la hoja "Masivo 2026" del Excel de incidentes criticos
  // (docs/INCIDENTES_MODELO_OPERATIVO_EXCEL.md §2.2), sin Factor ni
  // DuracionFact (casi vacias y sin columna en crit). [encabezado, campo,
  // ancho, formato, solo equipo].
  var COLUMNAS_EXCEL = [
    ['Folio', 'Folio', 13], ['Registrado por', 'TipoRegistro', 18, 'registro'], ['Tipo', 'Tipo', 12], ['Quien notifico', 'QuienNotifico', 18], ['Mes', 'Mes', 9],
    ['Hora en que paso el incidente', 'HoraIncidente', 13, 'hora'], ['Hora en que se aviso al IM', 'HoraAvisoIM', 13, 'hora'],
    ['Hora en que se subieron a WR', 'HoraWR', 13, 'hora'], ['Fecha inicio', 'FechaInicio', 16, 'fecha'],
    ['Fecha fin', 'FechaFin', 16, 'fecha'], ['Duración', 'DuracionMin', 11, 'duracion'], ['Tienda', 'Tienda', 28],
    ['Cantidad de Sucursales', 'CantidadSucursales', 12], ['Tickets', 'TicketPadre', 22], ['Tickets Relacionados', 'TicketsRelacionados', 12],
    ['Prioridad', 'Prioridad', 10], ['Severidad', 'Severidad', 10], ['Estado', 'Estado', 11], ['Resolutor', 'Resolutor', 22],
    ['Aplicación', 'Aplicacion', 22], ['Categoria', 'Categoria', 34], ['Descripción', 'Descripcion', 50],
    ['Solución', 'Solucion', 60], ['Ticket Problema', 'TicketProblema', 18],
    ['Otro Ticket', 'OtroTicket', 18], ['IM', 'IM', 16],
    ['Notificado / Enterado', 'Notificado', 12, 'sino', true],
    // Solo lo capturado lo tiene (sql/70): en las filas del Excel queda vacio.
    ['Reporte a Dirección', 'ReporteDireccion', 12, 'sinoCaptura', true],
    ['Observaciones Bitacora', 'Observaciones', 30, null, true],
    // Solo lo capturado (sql/76): en las filas del Excel la causa es la Categoria.
    ['Causa de Modo Autónomo', 'CausaModoAutonomo', 40],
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
    if (REGISTROS[f.registro]) sinFiltros = false;
    lineas.push(['Registrado por', REGISTROS[f.registro] || 'Todos']);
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
      if (c[3] === 'sino' && v === null) return 'No';
      if (v === null || v === undefined || v === '') return null;
      if (c[3] === 'fecha') return serialFecha(v);
      if (c[3] === 'hora') return serialHora(v);
      if (c[3] === 'duracion') return Number(v) / 1440;
      if (c[3] === 'registro') return REGISTROS[v] || v;
      if (c[3] === 'sino' || c[3] === 'sinoCaptura') return v === true ? 'Sí' : v === false ? 'No' : v;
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

  // ----- "Causa raiz y atribucion" (inc.usp_Causa_*): los valores que acepta
  // inc.usp_Causa_Guardar, con su rotulo.
  var CAUSA_OPCIONES = {
    COMPONENTE: [['TARJETAS', 'Pago con tarjeta (adquiriente)'], ['SERVICIOS', 'Pago de servicios y tiempo aire'],
      ['REMESAS', 'Remesas'], ['LEALTAD', 'Lealtad (Soriana YA)'], ['VALES', 'Vales electrónicos'],
      ['NUCLEO', 'Todo el eHUB'], ['NO_EHUB', 'No es del eHUB']],
    ATRIBUCION: [['PROVEEDOR', 'Proveedor'], ['SORIANA', 'Soriana'], ['TERCERO', 'Tercero'], ['MIXTO', 'Mixta'], ['PENDIENTE', 'Pendiente']],
    FUENTE_TRANSACCIONES: [['MONITOREO', 'Monitoreo del eHUB'], ['PROVEEDOR', 'Reporte del proveedor'], ['ESTIMADO', 'Estimado']],
    SLA: [['CUMPLIO', 'Cumplió'], ['NO_CUMPLIO', 'No cumplió'], ['SIN_SLA', 'Sin SLA'], ['PENDIENTE', 'Pendiente']],
    RCA: [['PENDIENTE', 'Pendiente'], ['SOLICITADO', 'Solicitado'], ['ENTREGADO', 'Entregado'], ['NO_APLICA', 'No aplica']],
  };
  var CAMPOS_CAUSA = {
    COMPONENTE: 'Componente', ATRIBUCION: 'Atribución', CONFIRMADA: 'Atribución confirmada', PROVEEDOR: 'Proveedor',
    CAUSA_RAIZ: 'Causa raíz', MINUTOS: 'Minutos de afectación', TRANSACCIONES: 'Transacciones afectadas',
    FUENTE_TRANSACCIONES: 'Fuente de las transacciones', SLA: 'SLA del proveedor', SLA_NOTA: 'Nota del SLA',
    RCA: 'RCA del proveedor', RCA_FECHA: 'Fecha del RCA', RCA_LIGA: 'Liga al RCA',
  };
  // Columna de inc.usp_Causa_Detalle para cada campo del formulario.
  var COLUMNA_CAUSA = {
    COMPONENTE: 'Componente', ATRIBUCION: 'Atribucion', CONFIRMADA: 'Confirmada', PROVEEDOR: 'Proveedor', CAUSA_RAIZ: 'CausaRaiz',
    MINUTOS: 'MinutosMonitoreo', TRANSACCIONES: 'Transacciones', FUENTE_TRANSACCIONES: 'FuenteTransacciones', SLA: 'Sla',
    SLA_NOTA: 'SlaNota', RCA: 'Rca', RCA_FECHA: 'RcaFecha', RCA_LIGA: 'RcaLiga',
  };

  // Tambien para los valores del rastro, que llegan como texto ('0' / '1', 'aaaa-mm-dd').
  function rotuloCausa(campo, valor) {
    if (valor === null || valor === undefined || valor === '') return NULO;
    if (campo === 'CONFIRMADA') return valor === true || valor === '1' ? 'Sí' : 'No (indicio)';
    if (campo === 'RCA_FECHA') return diaCausa(valor);
    var o = (CAUSA_OPCIONES[campo] || []).filter(function (x) { return x[0] === String(valor); })[0];
    return o ? o[1] : String(valor);
  }

  // "aaaa-mm-dd" (la base lo manda como texto: es un dia, no un instante) -> "dd/mm/aaaa".
  function diaCausa(v) {
    var m = typeof v === 'string' && /^(\d{4})-(\d{2})-(\d{2})$/.exec(v);
    return m ? m[3] + '/' + m[2] + '/' + m[1] : NULO;
  }

  // Del detalle a los valores del formulario, como los compara cambiosEdicion.
  function valoresCausa(c) {
    var v = {};
    Object.keys(COLUMNA_CAUSA).forEach(function (k) {
      var x = (c || {})[COLUMNA_CAUSA[k]];
      v[k] = k === 'CONFIRMADA' ? (x === true ? '1' : '0') : x === null || x === undefined ? '' : String(x);
    });
    return v;
  }

  // Si la atribucion cambia y no llega CONFIRMADA, la base la regresa a
  // indicio. Marcada en el formulario, se manda para confirmar la nueva.
  function cambiosCausa(antes, ahora) {
    var c = cambiosEdicion(antes, ahora);
    if (c && Object.prototype.hasOwnProperty.call(c, 'ATRIBUCION') && (ahora || {}).CONFIRMADA === '1') c.CONFIRMADA = '1';
    return c;
  }

  // ----- Notificacion para Teams (assets/js/notificacion-incidentes.js).

  // Tipo con el que se abre el dialogo; la persona puede elegir otro sin que
  // cambie el incidente. reciente = registrado en esta sesion y sin editar.
  // Un cancelado no tiene formato propio: Informativo es el que no afirma que
  // siga abierto ni que se haya resuelto.
  function tipoNotificacion(estado, reciente) {
    if (estado === 'RESUELTO' || estado === 'CERRADO') return 'FIN';
    if (estado === 'CANCELADO') return 'INFORMATIVO';
    return reciente ? 'INICIO' : 'SEGUIMIENTO';
  }

  // "aaaa-mm-ddThh:mm" -> "13:20hrs"; con la fecha si no es del dia `hoy`.
  function horaNotificacion(local, hoy) {
    if (!local) return '';
    return (local.slice(0, 10) === hoy.slice(0, 10) ? '' : diaTexto(local) + ' ') + local.slice(11, 16) + 'hrs';
  }

  function lugarNotificacion(i, afectados) {
    var n = Number(i.CantidadSucursales) || 0, partes = [];
    if (i.Ubicacion) partes.push(i.Ubicacion);
    else (afectados || []).forEach(function (a) {
      if (a.Tipo !== 'SUCURSAL' || !n) partes.push(tipoAfectado(a.Tipo) + (a.Clave ? ' ' + a.Clave : ''));
    });
    if (n) partes.push(n + (n === 1 ? ' sucursal' : ' sucursales'));
    return partes.join(', ');
  }

  // Detalle de incidentes_detalle -> datos de NotificacionIncidentes. No hay
  // un campo de avances: salen solo de lo registrado (aviso al IM, war room,
  // monitoreo y solucion); lo demas lo escribe la persona en la vista previa.
  function datosNotificacion(d, ahoraMs) {
    var i = d.incidente, hoy = ahoraMexicoLocal(ahoraMs), avances = [];
    var hora = function (iso) { return horaNotificacion(utcALocal(iso), hoy); };
    if (i.AvisoImUtc) avances.push('Se da aviso al Incident Manager: ' + hora(i.AvisoImUtc) + '.');
    if (i.WarRoomUtc) avances.push('Se sube a WR para la revisión del incidente: ' + hora(i.WarRoomUtc) + '.');
    if (i.Estado === 'MITIGADO') avances.push('El incidente se encuentra en monitoreo.');
    String(i.Solucion || '').split(/\r?\n/).forEach(function (l) {
      l = l.replace(/^\s*[•*-]\s+/, '').trim();
      if (l) avances.push(l);
    });
    return {
      severidad: i.Severidad,
      valores: {
        aplicacion: i.Aplicacion, ticket: i.TicketPadre, lugar: lugarNotificacion(i, d.afectados), notifico: i.QuienNotifico,
        inicio: hora(i.InicioImpactoUtc), fin: hora(i.FinImpactoUtc),
        descripcion: String(i.Descripcion || i.Titulo || '').replace(/\r\n/g, '\n'),
        impacto: String(i.ImpactoNegocio || '').replace(/\r\n/g, '\n').trim(),
        avances: avances, estatus: horaNotificacion(hoy, hoy),
      },
    };
  }

  // Solo una liga https se pinta como enlace (la base tambien lo exige).
  function ligaSegura(v) { return typeof v === 'string' && /^https:\/\/[^\s<>"']+$/i.test(v); }

  raiz.IncidentesVista = {
    fechaHora: fechaHora, estadoTexto: estadoTexto, tipoAfectado: tipoAfectado,
    claseSeveridad: claseSeveridad, activo: activo, consulta: consulta, entero: entero,
    textoCriticos: textoCriticos, ROLES: ROLES, TIPOS_AFECTADO: TIPOS_AFECTADO,
    TIPOS_AFECTADO_ALTA: TIPOS_AFECTADO_ALTA, camposAfectacion: camposAfectacion, opcionesListaHistorico: opcionesListaHistorico, aplicacionModoAutonomo: aplicacionModoAutonomo, categoriaEsCausa: categoriaEsCausa, rotuloCategoria: rotuloCategoria, jerarquiaCategoria: jerarquiaCategoria,
    uuidDesdeBytes: uuidDesdeBytes, afectadosJson: afectadosJson, ahoraMexicoLocal: ahoraMexicoLocal,
    fechaSinZona: fechaSinZona, horaSinZona: horaSinZona, errorPeriodo: errorPeriodo,
    periodoPorOmision: periodoPorOmision, consultaHistorico: consultaHistorico,
    paginasHistorico: paginasHistorico, textoSinFecha: textoSinFecha,
    duracionTexto: duracionTexto, textoFuenteKpis: textoFuenteKpis, minutosEntre: minutosEntre,
    tituloIncidente: tituloIncidente, resumenFiltrosHistorico: resumenFiltrosHistorico,
    nombreArchivoHistorico: nombreArchivoHistorico, serialFecha: serialFecha, serialHora: serialHora,
    filaExcelHistorico: filaExcelHistorico, columnasExcel: columnasExcel, REGISTROS: REGISTROS,
    cancelado: cancelado, utcALocal: utcALocal, cambiosEdicion: cambiosEdicion, mensajeHttp: mensajeHttp,
    CAMPOS_CAMBIO: CAMPOS_CAMBIO, ESTADOS: ESTADOS,
    CAUSA_OPCIONES: CAUSA_OPCIONES, CAMPOS_CAUSA: CAMPOS_CAUSA, rotuloCausa: rotuloCausa, diaCausa: diaCausa,
    valoresCausa: valoresCausa, cambiosCausa: cambiosCausa, ligaSegura: ligaSegura,
    tipoNotificacion: tipoNotificacion, datosNotificacion: datosNotificacion,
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
  var API_CAUSA = ruta('incidentes_causa.ashx');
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
    return fetch(url, o).catch(function () {
      var e = new Error(mensajeHttp(0)); e.estado = 0; throw e;
    }).then(function (r) {
      return r.text().then(function (t) {
        var d = null;
        try { d = t ? JSON.parse(t) : null; } catch (e) { d = null; }
        if (!r.ok) {
          var err = new Error((d && d.error) || mensajeHttp(r.status));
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
  var kpiRegistro = 'INCIDENTES';
  var enVuelo = 0, cargadoUnaVez = false, catalogosPuestos = false;
  var detalleAbierto = null;
  var categoriasSeguridad = {};

  // -------------------------------------------------------------- lista
  function elegidos(id) {
    return Array.prototype.map.call($(id).selectedOptions, function (o) { return o.value; });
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
      opcion($('al-severidad'), s.Codigo, s.Codigo + ' · ' + s.Nombre, s.Descripcion);
    });
    (c.categorias || []).forEach(function (s) {
      opcion($('al-categoria'), s.Clave, s.Nombre);
      if (s.EsSeguridad) categoriasSeguridad[s.Clave] = true;
    });
    $('btn-nuevo').disabled = false;
  }

  // Desplegables del alta con lo ya usado en el Excel (usp_Incidente_Sugerencias,
  // sql/59; solo llega a quien puede registrar). El Excel es texto libre, asi
  // que cada uno termina en "Otro (escribir)...": abre un campo para un valor
  // que aun no esta. [id del select, campo de las sugerencias, rotulo de "Otro"].
  // Categoria: el catalogo de iniciativas (categoriasRuta, sql/69); las
  // sugerencias del Excel solo si el catalogo no llego.
  var OTRO = '__otro__';
  var CAMPOS_SUGERIDOS = [['al-aplicacion', 'APLICACION', 'Otros (escribir)…'], ['al-ruta', 'CATEGORIA', 'Otra (escribir)…'],
    ['al-notifico', 'NOTIFICO', 'Otro (escribir)…'], ['al-resolutor', 'RESOLUTOR', 'Otro (escribir)…']];

  function prepararDesplegablesAlta() {
    CAMPOS_SUGERIDOS.forEach(function (c) {
      opcion($(c[0]), OTRO, c[2]);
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

  // Tambien las usa la edicion del Excel (opcionesListaHistorico). causas null =
  // no llegaron (base sin sql/76): el campo no se ofrece.
  var fuentesListas = { rutas: [], sugerencias: {}, periodo: {}, causas: null, ehub: false };
  var rutasPedidas = false, rutasPuestas = false;
  function ponerCategoriasRuta(rutas) {
    if (rutasPuestas || !rutas || !rutas.length) return;
    rutasPuestas = true;
    fuentesListas.rutas = rutas;
    var sel = $('al-ruta'), fin = sel.querySelector('option[value="' + OTRO + '"]');
    rutas.forEach(function (v) {
      var o = document.createElement('option');
      o.value = v; o.textContent = rotuloCategoria(v, rutas);
      sel.insertBefore(o, fin);
    });
    if (raiz.Desplegable) Desplegable.repintar();
  }

  function ponerCausasModoAutonomo(causas, ehub) {
    if (fuentesListas.causas || !causas) return;
    fuentesListas.causas = causas;
    fuentesListas.ehub = ehub === true;
    causas.forEach(function (v) { opcion($('al-causa-ma'), v, v); });
    sincronizarCausaMA();
  }

  // Al dejar una aplicacion de Modo Autonomo la causa se vacia, no solo se
  // oculta: la de antes no debe volver ni guardarse.
  function sincronizarCausaMA() {
    var aplica = !!fuentesListas.causas && aplicacionModoAutonomo(valorSugerido('al-aplicacion'), fuentesListas.ehub);
    $('al-causa-ma-campo').hidden = !aplica;
    if (!aplica && $('al-causa-ma').value) {
      $('al-causa-ma').value = '';
      if (raiz.Desplegable) Desplegable.repintar();
    }
  }

  // Una causa ya guardada que hoy esta inactiva se ve solo en su incidente.
  function quitarCausaVieja() {
    Array.prototype.forEach.call($('al-causa-ma').querySelectorAll('option[data-viejo]'), function (o) { o.remove(); });
  }
  function ponerCausaMA(valor) {
    var sel = $('al-causa-ma'), existe = function (o) { return o.value === valor; };
    quitarCausaVieja();
    valor = valor || '';
    if (!Array.prototype.some.call(sel.options, existe)) {
      opcion(sel, valor, valor);
      sel.options[sel.options.length - 1].setAttribute('data-viejo', '1');
    }
    sel.value = valor;
  }

  var sugerenciasPuestas = false;
  function ponerSugerencias(s) {
    if (sugerenciasPuestas || !s) return;
    sugerenciasPuestas = true;
    fuentesListas.sugerencias = s;
    CAMPOS_SUGERIDOS.forEach(function (c) {
      if (c[0] === 'al-ruta' && rutasPuestas) return;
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
      : r.TipoRegistro === 'SUPERVISOR' ? 'solo con los indicadores del Excel (equipo)' : 'requiere los indicadores del Excel';
    $('k-fuente').textContent = textoFuenteKpis(r);
    var t = textoCriticos(r.Criticos);
    $('banner-critico').hidden = !t;
    $('banner-texto').textContent = t || '';
  }

  function mostrarError(err) {
    $('error').hidden = false;
    $('error-msg').textContent = err.message;
  }

  // Indicadores, aviso de criticos y catalogos del alta (la lista sale de
  // incidentes_historico). fondo = refresco automatico: sin "Cargando..." y
  // lo de antes se queda si falla.
  function cargar(fondo) {
    enVuelo++;
    if (!fondo) raiz.DatosInfo && DatosInfo.mensaje($('estado'), 'Cargando…');
    var q = [];
    if (kpiRegistro === 'SUPERVISOR') q.push('registro=SUPERVISOR');
    if (!rutasPedidas) q.push('rutas=1');
    return pedir(API_LISTA + (q.length ? '?' + q.join('&') : ''))
      .then(function (r) {
        $('error').hidden = true;
        rutasPedidas = true;
        ponerCatalogos(r.datos.catalogos);
        ponerCategoriasRuta(r.datos.categoriasRuta);
        ponerSugerencias(r.datos.sugerencias);
        ponerCausasModoAutonomo(r.datos.causasModoAutonomo, r.datos.causaEnEhub);
        pintarResumen(r.datos.resumen);
        cargadoUnaVez = true;
        if (raiz.DatosInfo) DatosInfo.mensaje($('estado'), 'Actualizado', null, DatosInfo.ahoraLocal());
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
      // Con un detalle abierto en la tabla no se repinta: lo cerraria.
      if (histConsulta && histAbierto === null) cargarHistorico(histPagina, true);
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
    $('det-titulo').textContent = d.incidente.Folio + ' · ' + tituloIncidente(d.incidente);
    $('det-cuerpo').innerHTML = htmlDetalleCapturado(d);
    montarCausas($('det-cuerpo'));
  }

  // Ultimo detalle de cada capturado, para el boton Editar.
  var detallesCap = {};

  function esAdmin() { return !!(sesion && sesion.rol === 'ADMIN'); }

  // "Notificado / Enterado" (sql/69): se guarda al marcar. Marcado, solo un
  // ADMIN lo quita (la base lo exige: 51660). Sin el campo (base sin sql/69)
  // no se muestra.
  function htmlNotificado(origen, id, b, cuando) {
    if (!b || b.Notificado === undefined) return '';
    var marcado = b.Notificado === true, fijo = marcado && !esAdmin();
    return '<p class="inc-notificado"><label><input type="checkbox" data-notificar="' + origen + '" data-id="' + esc(id) + '"' +
      (marcado ? ' checked' : '') + (fijo ? ' disabled title="Solo un administrador puede quitar la marca"' : '') +
      '> Notificado / Enterado</label>' +
      (marcado && b.NotificadoPor ? ' <span class="inc-nota">' + esc(b.NotificadoPor) + ' · ' + esc(cuando) + '</span>' : '') +
      ' <span class="inc-msg" data-msg-notificar role="status"></span></p>';
  }

  // "Reporte a Dirección" (sql/70): se cambia editando el incidente. Sin el
  // campo (base sin sql/70) no se muestra.
  function htmlReporteDireccion(b) {
    if (b.ReporteDireccion === undefined) return '';
    var si = b.ReporteDireccion === true;
    return '<dt>Reporte a Dirección</dt><dd>' + (si ? 'Sí' : 'No') +
      (si && b.ReporteDireccionPor ? ' <span class="inc-nota">' + esc(b.ReporteDireccionPor) + ' · ' + esc(fechaHora(b.ReporteDireccionUtc)) + '</span>' : '') +
      '</dd>';
  }

  function htmlDetalleCapturado(d) {
    var i = d.incidente;
    detallesCap[i.IdIncidente] = d;
    var campos = [
      ['Severidad', '<span class="' + claseSeveridad(i.Severidad) + '">' + esc(i.Severidad) + ' · ' + esc(i.SeveridadNombre) + '</span>'],
      ['Estado', '<span class="' + (cancelado(i.Estado) ? 'inc-cancelado' : '') + '">' + esc(estadoTexto(i.Estado)) + '</span>'],
      ['Categoría', esc(i.CategoriaNombre)],
      ['Visibilidad', i.Restringido ? '<span class="inc-restr">Restringido</span>' : 'General'],
      ['Tipo', esc(i.Tipo ? i.Tipo.charAt(0) + i.Tipo.slice(1).toLowerCase() : NULO)],
      ['Aplicación', esc(i.Aplicacion || NULO)],
      ['Categoría (Excel)', esc(jerarquiaCategoria(i.CategoriaRuta) || NULO)],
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
      ['Registrado', esc(fechaHora(i.CreadoUtc)) + ' por ' + esc(i.CreadoPor)],
      ['Registro de', esc(REGISTROS[i.TipoRegistro] || REGISTROS.INCIDENTES)],
      ['Última modificación', i.ModificadoUtc ? esc(fechaHora(i.ModificadoUtc)) + ' por ' + esc(i.ModificadoPor) : NULO],
    ];
    // Sin sql/76 la columna no viene.
    if (i.CausaModoAutonomo !== undefined && (i.CausaModoAutonomo || aplicacionModoAutonomo(i.Aplicacion, fuentesListas.ehub))) {
      campos.splice(7, 0, ['Causa de Modo Autónomo', esc(i.CausaModoAutonomo || NULO)]);
    }
    var acciones = (puedeNotificarTeams() ? '<button type="button" class="btn" data-teams="' + esc(i.IdIncidente) + '">Copiar formato para notificación de Teams</button>' : '') +
      (i.PuedeEditar ? '<button type="button" class="btn chico" data-editar-cap="' + esc(i.IdIncidente) + '">Editar</button>' : '');
    var html = acciones ? '<p class="inc-acciones-det">' + acciones + '</p>' : '';
    html += '<dl class="inc-campos">' + campos.map(function (c) { return '<dt>' + c[0] + '</dt><dd>' + c[1] + '</dd>'; }).join('') + '</dl>';
    html += '<h4>Descripción</h4><p class="inc-texto">' + esc(i.Descripcion || NULO) + '</p>';
    html += '<h4>Solución</h4><p class="inc-texto">' + esc(i.Solucion || NULO) + '</p>';
    html += '<h4>Impacto en el negocio</h4><p class="inc-texto">' + esc(i.ImpactoNegocio || NULO) + '</p>';
    // Solo llega al equipo (sql/59 y el handler); a los demas, null.
    if (d.bitacora) {
      html += '<h4>Bitácora (Incident managers)</h4>' + htmlNotificado('SITIO', i.IdIncidente, d.bitacora, fechaHora(d.bitacora.NotificadoUtc)) +
        '<dl class="inc-campos">' + htmlReporteDireccion(d.bitacora) + '<dt>Observaciones</dt><dd><span class="inc-texto">' + esc(d.bitacora.Observaciones || NULO) + '</span></dd></dl>';
    }
    // Los registros de supervisor son actividades, no incidentes: no la llevan (inc.usp_Causa_*).
    if (i.TipoRegistro !== 'SUPERVISOR') html += marcoCausa('SITIO', i.IdIncidente);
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
    return html;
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
      : 'Solo lo ven quienes tienen «Ve incidentes de seguridad y restringidos», quien lo registra y sus participantes.';
  }

  function veBitacora() { return !!(sesion && sesion.permisos && sesion.permisos.verBitacoraHistorica); }

  function abrirAlta() {
    $('alta-ok').hidden = true;
    Array.prototype.forEach.call($('alta-form').querySelectorAll('.inc-solo-equipo'), function (el) { el.hidden = !veBitacora(); });
    modoFormulario(edicion && edicion.folio);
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
  // Fin obligatorio solo en Resuelto (sql/69), y la duracion mientras se escribe.
  function sincronizarFin() {
    var pendiente = $('al-estado').value !== 'RESUELTO';
    $('al-fin').required = !pendiente;
    $('al-fin-oblig').hidden = pendiente;
    var n = minutosEntre($('al-inicio').value, $('al-fin').value);
    $('al-duracion').textContent = n === null
      ? ($('al-inicio').value && $('al-fin').value ? 'El fin va antes del inicio.' : '')
      : 'Duración: ' + duracionTexto(n);
  }

  function limpiarAlta() {
    CAMPOS_SUGERIDOS.forEach(function (c) { sincronizarOtro(c[0], false); });
    quitarCausaVieja();
    sincronizarCausaMA();
    if (raiz.Desplegable) Desplegable.repintar();
    sincronizarFin();
    restrAutomatico = false;
    sincronizarRestringido();
    sincronizarAfectacion();
    msgAlta('');
    tokenAlta = nuevoToken();
  }

  function registrar(ev) {
    ev.preventDefault();
    if (edicion) return guardarEdicion();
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
      causa_modo_autonomo: $('al-causa-ma').value, categoria_ruta: valorSugerido('al-ruta'), notifico: valorSugerido('al-notifico'), resolutor: valorSugerido('al-resolutor'),
      // Lo que la fila de afectacion oculta no se manda, aunque se haya escrito antes.
      ubicacion: campoVisible('al-ubicacion') ? $('al-ubicacion').value : '',
      sucursales: campoVisible('al-sucursales') ? $('al-sucursales').value : '', ticket_padre: $('al-ticket').value,
      tickets_relacionados: $('al-relacionados').value, ticket_problema: $('al-problema').value,
      solucion: $('al-solucion').value, ocurrio: $('al-ocurrio').value,
      aviso_im: $('al-aviso').value, war_room: $('al-wr').value, fin_impacto: $('al-fin').value,
      // Solo el equipo la manda; el servidor rechaza la de otro rol (403).
      notificado: veBitacora() && $('al-notificado').checked ? '1' : '',
      reporte_direccion: veBitacora() && $('al-reporte-dir').checked ? '1' : '', bitacora_obs: veBitacora() ? $('al-bitacora-obs').value : '',
      restringido: veBitacora() && $('al-restr').checked ? '1' : '0', afectados: afectadosJson(elegidos('al-afectados')),
    }).then(function (r) {
      var d = r.datos || {};
      recienRegistrado = d.idIncidente;
      $('alta-form').reset();
      limpiarAlta();
      $('alta').hidden = true;
      var ok = $('alta-ok');
      ok.textContent = d.nuevo
        ? 'Incidente registrado.'
        : 'Esa captura ya se había registrado; se muestra el incidente que ya existía (lo que cambiaste después no se guardó).';
      ok.hidden = false;
      if (histConsulta) cargarHistorico(histPagina);
      return cargar(false).then(function () { return abrirDetalle(d.idIncidente, false); });
    }, function (err) {
      msgAlta(err.message, true);
    }).then(function () {
      enviandoAlta = false;
      $('al-enviar').disabled = false;
    });
  }

  // ------------------------------------------------------------ edicion
  // El formulario del alta sirve tambien para editar un capturado (sql/69):
  // se llena con el detalle, se lee una vez (original) y al guardar viaja
  // solo lo que cambio. Afectados se editan desde sql/73; la marca de
  // notificado no se edita aqui. [campo de usp_Incidente_Editar, control,
  // como se lee, solo equipo]
  var CAMPOS_FORM = [
    ['ESTADO', 'al-estado', 'valor'], ['TIPO', 'al-tipo', 'valor'], ['SEVERIDAD', 'al-severidad', 'valor'],
    ['CATEGORIA', 'al-categoria', 'valor'], ['RESTRINGIDO', 'al-restr', 'check', true], ['TITULO', 'al-titulo', 'valor'],
    ['DESCRIPCION', 'al-desc', 'valor'], ['IMPACTO', 'al-impacto', 'valor'], ['APLICACION', 'al-aplicacion', 'sugerido'],
    ['NOTIFICO', 'al-notifico', 'sugerido'], ['CATEGORIA_RUTA', 'al-ruta', 'sugerido'], ['UBICACION', 'al-ubicacion', 'valor'],
    ['SUCURSALES', 'al-sucursales', 'valor'], ['TICKET_PADRE', 'al-ticket', 'valor'], ['TICKETS_RELACIONADOS', 'al-relacionados', 'valor'],
    ['TICKET_PROBLEMA', 'al-problema', 'valor'], ['RESOLUTOR', 'al-resolutor', 'sugerido'], ['SOLUCION', 'al-solucion', 'valor'],
    ['OCURRIO', 'al-ocurrio', 'valor'], ['AVISO_IM', 'al-aviso', 'valor'],
    ['WAR_ROOM', 'al-wr', 'valor'], ['INICIO', 'al-inicio', 'valor'], ['FIN', 'al-fin', 'valor'],
    ['BITACORA_OBS', 'al-bitacora-obs', 'valor', true], ['REPORTE_DIRECCION', 'al-reporte-dir', 'check', true],
    ['AFECTADOS', 'al-afectados', 'tipos'], ['CAUSA_MODO_AUTONOMO', 'al-causa-ma', 'causa'],
  ];
  var edicion = null;   // { id, version, folio, original }

  function campoVisible(id) { return !$(id).closest('.campo').hidden; }

  // Al editar quedan los dos campos: ocultar uno escondería lo ya guardado.
  function sincronizarAfectacion() {
    var c = edicion ? { ubicacion: true, cantidad: true } : camposAfectacion(elegidos('al-afectados'));
    $('al-ubicacion').closest('.campo').hidden = !c.ubicacion;
    $('al-sucursales').closest('.campo').hidden = !c.cantidad;
  }

  function modoFormulario(folio) {
    var editar = !!folio;
    $('tit-alta').textContent = editar ? 'Editar ' + folio : 'Registrar incidente';
    $('al-enviar').textContent = editar ? 'Guardar cambios' : 'Registrar';
    Array.prototype.forEach.call($('alta-form').querySelectorAll('.inc-solo-alta'), function (el) {
      el.hidden = editar || (el.classList.contains('inc-solo-equipo') && !veBitacora());
    });
    $('alta-como').hidden = editar || !(sesion && sesion.rol === 'SUPERVISOR');
    if (!editar) quitarTiposViejos();
    sincronizarAfectacion();
  }

  function leerFormulario() {
    var v = {};
    CAMPOS_FORM.forEach(function (c) {
      if (c[3] && !veBitacora()) return;
      // Tipos en orden fijo: elegir los mismos en otro orden no es un cambio.
      v[c[0]] = c[2] === 'check' ? ($(c[1]).checked ? '1' : '0') : c[2] === 'sugerido' ? valorSugerido(c[1])
        : c[2] === 'tipos' ? elegidos(c[1]).sort().join(',') : $(c[1]).value;
    });
    return v;
  }

  // Un valor que no esta en la lista (otra version del catalogo, o escrito
  // con "Otro") se agrega como opcion: editar no lo cambia solo.
  function ponerValor(id, valor, rotulo) {
    var el = $(id);
    valor = valor == null ? '' : String(valor);
    if (el.tagName === 'SELECT' && valor !== '' && !Array.prototype.some.call(el.options, function (o) { return o.value === valor; })) {
      var o = document.createElement('option');
      o.value = valor; o.textContent = rotulo || valor;
      el.insertBefore(o, el.querySelector('option[value="' + OTRO + '"]'));
    }
    el.value = valor;
  }

  // Un tipo que ya no se ofrece (Tienda, Sistema, Servicio) pero que el
  // incidente tiene se muestra para poder conservarlo o quitarlo; la base no
  // deja agregarlo (sql/73). Se quita al volver al alta.
  function ponerTipos(afectados) {
    var sel = $('al-afectados'), tipos = (afectados || []).map(function (a) { return a.Tipo; });
    tipos.forEach(function (t) {
      if (!t || Array.prototype.some.call(sel.options, function (o) { return o.value === t; })) return;
      opcion(sel, t, tipoAfectado(t));
      sel.options[sel.options.length - 1].setAttribute('data-viejo', '1');
    });
    Array.prototype.forEach.call(sel.options, function (o) { o.selected = tipos.indexOf(o.value) >= 0; });
  }
  function quitarTiposViejos() {
    Array.prototype.forEach.call($('al-afectados').querySelectorAll('option[data-viejo]'), function (o) { o.remove(); });
  }

  function llenarFormulario(i, bitacora, afectados) {
    var valores = {
      ESTADO: i.Estado, TIPO: i.Tipo, SEVERIDAD: i.Severidad, CATEGORIA: i.Categoria, TITULO: i.Titulo,
      DESCRIPCION: i.Descripcion, IMPACTO: i.ImpactoNegocio, APLICACION: i.Aplicacion, NOTIFICO: i.QuienNotifico,
      CATEGORIA_RUTA: i.CategoriaRuta, UBICACION: i.Ubicacion, SUCURSALES: i.CantidadSucursales,
      TICKET_PADRE: i.TicketPadre, TICKETS_RELACIONADOS: i.TicketsRelacionados, TICKET_PROBLEMA: i.TicketProblema,
      RESOLUTOR: i.Resolutor, SOLUCION: i.Solucion,
      OCURRIO: utcALocal(i.OcurrioUtc), AVISO_IM: utcALocal(i.AvisoImUtc), WAR_ROOM: utcALocal(i.WarRoomUtc),
      INICIO: utcALocal(i.InicioImpactoUtc), FIN: utcALocal(i.FinImpactoUtc),
      BITACORA_OBS: bitacora ? bitacora.Observaciones : '',
      RESTRINGIDO: i.Restringido, REPORTE_DIRECCION: !!(bitacora && bitacora.ReporteDireccion),
    };
    CAMPOS_FORM.forEach(function (c) {
      if (c[2] === 'check') { $(c[1]).checked = !!valores[c[0]]; return; }
      if (c[2] === 'tipos') { ponerTipos(afectados); return; }
      if (c[2] === 'causa') { ponerCausaMA(i.CausaModoAutonomo); return; }
      ponerValor(c[1], valores[c[0]], c[0] === 'ESTADO' ? estadoTexto(i.Estado)
        : c[0] === 'CATEGORIA_RUTA' ? jerarquiaCategoria(i.CategoriaRuta) : null);
      if (c[2] === 'sugerido') sincronizarOtro(c[1], false);
    });
  }

  function abrirEdicion(d) {
    var i = d.incidente;
    edicion = { id: i.IdIncidente, version: i.Version, folio: i.Folio, original: null };
    // reset() programa limpiarAlta con setTimeout: el llenado va despues.
    $('alta-form').reset();
    abrirAlta();
    setTimeout(function () {
      if (!edicion || edicion.id !== i.IdIncidente) return;
      llenarFormulario(i, d.bitacora, d.afectados);
      sincronizarRestringido();
      sincronizarFin();
      sincronizarCausaMA();
      if (raiz.Desplegable) Desplegable.repintar();
      edicion.original = leerFormulario();
      msgAlta('Cambia lo que necesites y guarda. Queda registrado quién cambió qué.');
    }, 0);
  }

  function salirEdicion() {
    if (!edicion) return;
    edicion = null;
    $('alta-form').reset();
    modoFormulario(null);
  }

  function nuevaAlta() {
    salirEdicion();
    abrirAlta();
  }

  function guardarEdicion() {
    if (enviandoAlta || !edicion || !edicion.original) return;
    var cambios = cambiosEdicion(edicion.original, leerFormulario());
    if (!cambios) { msgAlta('No cambiaste nada.', true); return; }
    var id = edicion.id;
    enviandoAlta = true;
    $('al-enviar').disabled = true;
    msgAlta('Guardando…');
    return enviar(API_GUARDAR + '?accion=editar', { id: id, version: edicion.version, cambios: JSON.stringify(cambios) }).then(function () {
      if (recienRegistrado === id) recienRegistrado = null;
      salirEdicion();
      $('alta').hidden = true;
      var ok = $('alta-ok');
      ok.textContent = 'Cambios guardados.';
      ok.hidden = false;
      if (histConsulta) cargarHistorico(histPagina);
      return cargar(false).then(function () { return abrirDetalle(id, false); });
    }, function (err) {
      msgAlta(err.message, true);
    }).then(function () {
      enviandoAlta = false;
      $('al-enviar').disabled = false;
    });
  }

  // Marca o quita "Notificado / Enterado" y vuelve a pintar el detalle (quien
  // y cuando). Si falla, el control regresa a como estaba.
  function notificar(c) {
    var marca = c.checked, origen = c.getAttribute('data-notificar'), id = c.getAttribute('data-id');
    var msg = c.closest('.inc-notificado').querySelector('[data-msg-notificar]');
    c.disabled = true;
    msg.textContent = 'Guardando…';
    msg.classList.remove('inc-msg-error');
    return enviar(API_GUARDAR + '?accion=notificar', { origen: origen, id: id, notificado: marca ? '1' : '0' }).then(function () {
      if (c.closest('#' + PREFIJO + 'hist-detalle')) recargarDetalleHistorico();
      if (origen === 'SITIO' && detalleAbierto !== null && String(detalleAbierto) === id) abrirDetalle(detalleAbierto, true);
    }, function (err) {
      c.checked = !marca;
      c.disabled = !marca ? false : !esAdmin();
      msg.textContent = err.message;
      msg.classList.add('inc-msg-error');
    });
  }

  // ------------------------------------------ notificacion para Teams
  // Solo lee el detalle ya cargado: no pide ni guarda nada en el servidor.
  // El dialogo va fuera del detalle porque el refresco automatico lo repinta.
  // borradores: por incidente y solo mientras la pagina siga abierta, para no
  // perder lo escrito al cerrar el dialogo o al pasar de Inicio a Seguimiento.
  var recienRegistrado = null;
  var borradores = {}, notif = null;   // { d, version, tipo, datos, cambios, texto, impacto }

  function puedeNotificarTeams() { return !!raiz.NotificacionIncidentes && veBitacora(); }

  function pintarNotificacion() {
    var N = raiz.NotificacionIncidentes, i = notif.d.incidente, s = N.severidad(i.Severidad), avisos = [];
    notif.texto = N.generar(notif.tipo, notif.datos, notif.cambios);
    $('notif-texto').value = notif.texto;
    $('notif-tit').textContent = 'Notificación para Teams · ' + i.Folio;
    Array.prototype.forEach.call($('notif').querySelectorAll('[name="inc-notif-tipo"]'), function (r) { r.checked = r.value === notif.tipo; });
    $('notif-sev').textContent = N.PLANTILLAS[notif.tipo].indicador ? 'Informativo: no lleva severidad.'
      : 'Severidad del incidente: ' + (s ? s.indicador + ' ' + s.nombre : 'sin identificar');
    if (i.Restringido) avisos.push('Este incidente es restringido: revisa quién está en el grupo antes de pegarlo.');
    if (!s && !N.PLANTILLAS[notif.tipo].indicador) avisos.push('La severidad no se reconoce, así que el título va sin indicador. Corrígela en el incidente.');
    if (cancelado(i.Estado)) avisos.push('El incidente está cancelado.');
    $('notif-aviso').textContent = avisos.join(' ');
    $('notif-aviso').hidden = !avisos.length;
    $('notif-impacto-campo').hidden = N.PLANTILLAS[notif.tipo].campos.indexOf('impacto') < 0;
    $('notif-impacto').checked = N.llevaImpacto(notif.texto);
    msgNotificacion('');
  }

  function msgNotificacion(texto, error) {
    $('notif-msg').textContent = texto || '';
    $('notif-msg').classList.toggle('inc-msg-error', !!error);
  }

  function abrirNotificacion(d) {
    var N = raiz.NotificacionIncidentes, i = d.incidente, b = borradores[i.IdIncidente];
    var datos = datosNotificacion(d, Date.now()), cambios = {}, igual = !!b && b.version === i.Version;
    if (b) {
      cambios = N.cambiosDe(b.tipo, b.datos, b.cambios, b.texto);
      // La hora de un mensaje anterior no sirve para el siguiente.
      delete cambios.estatus;
      if (!igual) cambios = N.cambiosVigentes(cambios, b.datos, datos);
    }
    notif = borradores[i.IdIncidente] = {
      d: d, version: i.Version, datos: datos, cambios: cambios,
      tipo: igual ? b.tipo : tipoNotificacion(i.Estado, recienRegistrado === i.IdIncidente),
    };
    pintarNotificacion();
    if (Object.keys(cambios).length) msgNotificacion('Se conservó lo que habías escrito. «Restablecer» vuelve a lo registrado.');
    if (!$('notif').open) $('notif').showModal();
    $('notif-copiar').focus();
  }

  function cambiarTipoNotificacion(tipo) {
    notif.cambios = raiz.NotificacionIncidentes.cambiosDe(notif.tipo, notif.datos, notif.cambios, notif.texto);
    // "30 min" escrito para un seguimiento contradiria a un Fin ("Último Estatus").
    delete notif.cambios.proximo;
    notif.datos = datosNotificacion(notif.d, Date.now());
    notif.tipo = tipo;
    pintarNotificacion();
  }

  function alternarImpacto(incluir) {
    var N = raiz.NotificacionIncidentes, area = $('notif-texto');
    if (!incluir) notif.impacto = N.leer(area.value).impacto;
    area.value = notif.texto = N.conImpacto(area.value, incluir, notif.impacto || notif.datos.valores.impacto);
    msgNotificacion('');
  }

  function copiarNotificacion() {
    var area = $('notif-texto');
    if (!area.value.trim()) { msgNotificacion('No hay texto que copiar.', true); return null; }
    return raiz.NotificacionIncidentes.copiar(area).then(function () {
      msgNotificacion('Notificación copiada correctamente. Puedes pegarla en Microsoft Teams.');
    }, function () {
      msgNotificacion('El navegador no permitió copiar. El texto quedó seleccionado: cópialo con Ctrl+C.', true);
      area.focus();
      area.select();
    });
  }

  function conectarNotificacion() {
    $('notif-tipos').addEventListener('change', function (ev) { cambiarTipoNotificacion(ev.target.value); });
    $('notif-texto').addEventListener('input', function () {
      notif.texto = $('notif-texto').value;
      $('notif-impacto').checked = raiz.NotificacionIncidentes.llevaImpacto(notif.texto);
      msgNotificacion('');   // lo copiado antes ya no es lo que se ve
    });
    $('notif-impacto').addEventListener('change', function () { alternarImpacto($('notif-impacto').checked); });
    $('notif-copiar').addEventListener('click', copiarNotificacion);
    $('notif-restablecer').addEventListener('click', function () {
      notif.cambios = {};
      notif.impacto = '';
      notif.datos = datosNotificacion(notif.d, Date.now());
      pintarNotificacion();
    });
    $('notif-cerrar').addEventListener('click', function () { $('notif').close(); });
  }

  // ------------------------------------------- causa raiz y atribucion
  // inc.usp_Causa_*. El detalle pinta solo el lugar; la seccion se pide aparte para
  // que un sitio con la base sin inc.usp_Causa_* (501) siga mostrando el detalle.
  // Capturar es de los Incident managers: lo decide la base (PuedeEditar) y
  // el handler lo vuelve a exigir.
  var PROVEEDORES_CAUSA = ['EVO', 'Banamex', 'Transnetwork', 'Toka'];
  var causaSecuencia = 0;

  function marcoCausa(origen, id) {
    return '<section class="inc-causa" data-causa-origen="' + origen + '" data-causa-id="' + esc(id) + '"></section>';
  }

  function montarCausas(caja) {
    if (!caja) return;
    Array.prototype.forEach.call(caja.querySelectorAll('[data-causa-origen]'), function (s) {
      if (s.hasAttribute('data-causa-lista')) return;
      s.setAttribute('data-causa-lista', '');
      s.addEventListener('click', function (ev) {
        if (!ev.target.closest) return;
        if (ev.target.closest('[data-causa-editar]') && s._causa) abrirEdicionCausa(s);
        if (ev.target.closest('[data-causa-cancelar]') && s._causa) s.innerHTML = htmlCausa(s._causa);
      });
      s.addEventListener('submit', function (ev) {
        ev.preventDefault();
        guardarCausa(s, ev.target);
      });
      cargarCausa(s);
    });
  }

  function cargarCausa(s) {
    var q = '?origen=' + encodeURIComponent(s.getAttribute('data-causa-origen')) + '&id=' + encodeURIComponent(s.getAttribute('data-causa-id'));
    return pedir(API_CAUSA + q).then(function (r) {
      if (!s.isConnected) return;
      s._causa = r.datos || {};
      if (!s._causa.causa || s._causa.causa.Aplica === false) { s.remove(); return; }
      s.innerHTML = htmlCausa(s._causa);
    }, function (err) {
      if (!s.isConnected) return;
      // 501: base sin inc.usp_Causa_*. 404: el registro ya no se ve. En los dos la seccion no va.
      if (err.estado === 501 || err.estado === 404) { s.remove(); return; }
      s.innerHTML = '<h4>Causa raíz y atribución</h4><p class="inc-nota">No se pudo cargar: ' + esc(err.message) + '</p>';
    });
  }

  function htmlCausa(d) {
    var c = d.causa || {}, capturada = !!c.Version, R = rotuloCausa;
    var html = '<h4>Causa raíz y atribución</h4>';
    if (c.PuedeEditar) {
      html += '<p class="inc-acciones-det"><button type="button" class="btn chico" data-causa-editar>' + (capturada ? 'Editar' : 'Capturar') + '</button></p>';
    }
    if (!capturada) return html + '<p class="inc-nota">Sin capturar: en el reporte del eHUB sale como «sin documentar».</p>';
    var atribucion = esc(R('ATRIBUCION', c.Atribucion)) + (c.Atribucion
      ? (c.Confirmada ? ' <span class="inc-nota">confirmada' + (c.ConfirmadaPor ? ' por ' + esc(c.ConfirmadaPor) + ' · ' + esc(fechaHora(c.ConfirmadaUtc)) : '') + '</span>'
        : ' <span class="inc-nota">indicio, sin confirmar</span>') : '');
    var rca = esc(R('RCA', c.Rca)) + (c.RcaFecha ? ' · ' + esc(diaCausa(c.RcaFecha)) : '') +
      (ligaSegura(c.RcaLiga) ? ' · <a href="' + esc(c.RcaLiga) + '" target="_blank" rel="noopener noreferrer">abrir el RCA</a>' : '');
    var campos = [
      ['Componente', esc(R('COMPONENTE', c.Componente))],
      ['Atribución', atribucion],
      ['Proveedor', esc(c.Proveedor || NULO)],
      ['Causa raíz', '<span class="inc-texto">' + esc(c.CausaRaiz || 'Sin documentar') + '</span>'],
      ['Minutos de afectación', c.MinutosMonitoreo != null ? esc(entero(c.MinutosMonitoreo))
        : '<span class="inc-nota">Sin dato: el reporte usa la duración del incidente.</span>'],
      ['Transacciones afectadas', c.Transacciones != null ? esc(entero(c.Transacciones)) + ' <span class="inc-nota">' + esc(R('FUENTE_TRANSACCIONES', c.FuenteTransacciones)) + '</span>' : NULO],
      ['SLA del proveedor', esc(R('SLA', c.Sla)) + (c.SlaNota ? ' <span class="inc-nota inc-texto">' + esc(c.SlaNota) + '</span>' : '')],
      ['RCA del proveedor', rca],
      ['Capturado', esc(fechaHora(c.CreadoUtc)) + ' por ' + esc(c.CreadoPor)],
      ['Última modificación', c.ModificadoUtc ? esc(fechaHora(c.ModificadoUtc)) + ' por ' + esc(c.ModificadoPor) : NULO],
    ];
    html += '<dl class="inc-campos">' + campos.map(function (x) { return '<dt>' + x[0] + '</dt><dd>' + x[1] + '</dd>'; }).join('') + '</dl>';
    var cambios = d.cambios || [];
    if (cambios.length) {
      html += '<details class="inc-causa-cambios"><summary>Cambios (' + cambios.length + ')</summary>' + lista('', cambios, function (x) {
        return '<span class="inc-ev-fecha">' + esc(fechaHora(x.FechaUtc)) + '</span> <strong>' + esc(CAMPOS_CAUSA[x.Campo] || x.Campo) + '</strong> · ' +
          esc(x.Actor) + '<div class="inc-nota"><span class="inc-texto">' + esc(R(x.Campo, x.Antes)) + '</span> → <span class="inc-texto">' +
          esc(R(x.Campo, x.Despues)) + '</span></div>';
      }, '').replace('<h4></h4>', '') + '</details>';
    }
    return html;
  }

  function htmlEdicionCausa(c) {
    var v = valoresCausa(c), n = ++causaSecuencia;
    var id = function (k) { return PREFIJO + 'ca' + n + '-' + k.toLowerCase(); };
    var campo = function (k, control, completo, nota) {
      return '<div class="campo' + (completo ? ' inc-completo' : '') + '"><label for="' + id(k) + '">' + esc(CAMPOS_CAUSA[k]) + '</label>' + control +
        (nota ? '<span class="inc-nota">' + nota + '</span>' : '') + '</div>';
    };
    var lista = function (k) {
      return '<select id="' + id(k) + '" data-campo="' + k + '"><option value=""' + (v[k] === '' ? ' selected' : '') + '>' + NULO + '</option>' +
        CAUSA_OPCIONES[k].map(function (o) {
          return '<option value="' + o[0] + '"' + (o[0] === v[k] ? ' selected' : '') + '>' + esc(o[1]) + '</option>';
        }).join('') + '</select>';
    };
    var texto = function (k, max, extra) {
      return '<input type="text" id="' + id(k) + '" data-campo="' + k + '" maxlength="' + max + '" value="' + esc(v[k]) + '"' + (extra || '') + '>';
    };
    var numero = function (k, max) {
      return '<input type="number" id="' + id(k) + '" data-campo="' + k + '" min="0" max="' + max + '" step="1" value="' + esc(v[k]) + '">';
    };
    var html = '<form class="inc-form inc-causa-form" autocomplete="off">' +
      '<h4 class="inc-completo">Causa raíz y atribución</h4>' +
      '<p class="inc-nota inc-completo">Todo es opcional. Lo que no se capture sale como «sin documentar». Cada cambio queda registrado con tu cuenta y la hora.</p>';
    html += campo('COMPONENTE', lista('COMPONENTE'));
    html += campo('ATRIBUCION', lista('ATRIBUCION'));
    html += '<div class="campo inc-check"><label><input type="checkbox" id="' + id('CONFIRMADA') + '" data-campo="CONFIRMADA"' +
      (v.CONFIRMADA === '1' ? ' checked' : '') + '> Atribución confirmada</label>' +
      '<span class="inc-nota">Con el responsable del eHUB o el proveedor. Sin marcar, es un indicio.</span></div>';
    html += campo('PROVEEDOR', texto('PROVEEDOR', 100, ' list="' + id('lista-prov') + '"') + '<datalist id="' + id('lista-prov') + '">' +
      PROVEEDORES_CAUSA.map(function (p) { return '<option value="' + esc(p) + '">'; }).join('') + '</datalist>');
    html += campo('CAUSA_RAIZ', '<textarea rows="3" id="' + id('CAUSA_RAIZ') + '" data-campo="CAUSA_RAIZ" maxlength="1000">' + esc(v.CAUSA_RAIZ) + '</textarea>', true);
    html += campo('MINUTOS', numero('MINUTOS', 525600), false, 'Del monitoreo. Vacío: se usa la duración del incidente.');
    html += campo('TRANSACCIONES', numero('TRANSACCIONES', 2000000000));
    html += campo('FUENTE_TRANSACCIONES', lista('FUENTE_TRANSACCIONES'), false, 'Obligatoria si hay transacciones.');
    html += campo('SLA', lista('SLA'));
    html += campo('SLA_NOTA', texto('SLA_NOTA', 300));
    html += campo('RCA', lista('RCA'));
    html += campo('RCA_FECHA', '<input type="date" id="' + id('RCA_FECHA') + '" data-campo="RCA_FECHA" min="2020-01-01" value="' + esc(v.RCA_FECHA) + '">');
    html += campo('RCA_LIGA', '<input type="url" id="' + id('RCA_LIGA') + '" data-campo="RCA_LIGA" maxlength="400" placeholder="https://…" value="' + esc(v.RCA_LIGA) + '">',
      true, 'La liga al documento en SharePoint.');
    return html + '<div class="inc-completo inc-form-acciones"><button class="btn" type="submit">Guardar</button>' +
      '<button class="btn gris" type="button" data-causa-cancelar>Cancelar</button><p class="inc-msg" data-causa-msg role="status"></p></div></form>';
  }

  function leerCausa(form) {
    var v = {};
    Array.prototype.forEach.call(form.querySelectorAll('[data-campo]'), function (el) {
      v[el.getAttribute('data-campo')] = el.type === 'checkbox' ? (el.checked ? '1' : '0') : el.value;
    });
    return v;
  }

  function abrirEdicionCausa(s) {
    s.innerHTML = htmlEdicionCausa(s._causa.causa || {});
    var form = s.querySelector('form');
    if (raiz.Desplegable) Desplegable.montar(form);
    form.querySelector('[data-campo]').focus();
  }

  function guardarCausa(s, form) {
    var c = (s._causa || {}).causa || {}, msg = form.querySelector('[data-causa-msg]');
    if (form.getAttribute('aria-busy') === 'true') return null;
    var cambios = cambiosCausa(valoresCausa(c), leerCausa(form));
    if (!cambios) { msg.textContent = 'No cambiaste nada.'; msg.classList.add('inc-msg-error'); return null; }
    form.setAttribute('aria-busy', 'true');
    msg.classList.remove('inc-msg-error');
    msg.textContent = 'Guardando…';
    var origen = s.getAttribute('data-causa-origen'), id = s.getAttribute('data-causa-id');
    return enviar(API_CAUSA + '?accion=guardar', { origen: origen, id: id, version: c.Version || '', cambios: JSON.stringify(cambios) }).then(function () {
      // Arriba, el detalle completo: la linea de tiempo tambien cambio.
      if (origen === 'SITIO' && s.closest('#' + PREFIJO + 'detalle') && String(detalleAbierto) === id) return abrirDetalle(detalleAbierto, true);
      return cargarCausa(s);
    }, function (err) {
      form.removeAttribute('aria-busy');
      msg.textContent = err.message;
      msg.classList.add('inc-msg-error');
    });
  }

  // -------------------------------------------------------------- roles
  // Pestañas: los roles van aparte de la lista. Se reparte por los hermanos de
  // #inc-roles porque embebida (dashboard.js) la pagina pierde su contenedor
  // #tab-incidentes y los bloques cuelgan de otro padre.
  function verVista(vista) {
    var roles = $('roles'), enRoles = vista === 'roles';
    Array.prototype.forEach.call(roles.parentNode.children, function (el) {
      if (el.tagName === 'HEADER' || el === $('pestanas')) return;
      el.classList.toggle('inc-fuera-vista', (el === roles) !== enRoles);
    });
    $('btn-nuevo').classList.toggle('inc-fuera-vista', enRoles);
    Array.prototype.forEach.call($('pestanas').querySelectorAll('[data-vista]'), function (b) {
      var activa = b.getAttribute('data-vista') === vista;
      b.classList.toggle('activa', activa);
      b.setAttribute('aria-selected', activa ? 'true' : 'false');
    });
  }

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
      var global = f.AdmGlobal ? ' <span class="inc-nota" title="Administrador global: administra y ve todo en cada modulo">(ADM global)</span>' : '';
      return '<tr data-usuario="' + esc(f.Usuario) + '" data-version="' + esc(f.Version || '') + '">' +
        '<td>' + esc(f.Usuario) + global + '</td><td>' + esc(f.Nombre || NULO) + '</td>' +
        '<td><select data-campo="rol"' + dis + ' aria-label="Rol">' + opcionesRol(f.Rol) + '</select></td>' +
        '<td><input type="checkbox" data-campo="restr"' + (f.VeRestringidos ? ' checked' : '') + dis + ' aria-label="Ve incidentes de seguridad y restringidos"></td>' +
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

  // ------------------------------------------------------- lista unica
  // Excel (crit, solo lectura) y capturados (Captura, sql/62) en una tabla.
  // El refresco automatico la vuelve a pedir solo si no hay un detalle
  // abierto en ella.
  // Paginas de 100 que corta el servidor. histConsulta = los filtros de la
  // ultima busqueda (no lo que este escrito en el formulario sin buscar):
  // anterior / siguiente los conservan; Buscar vuelve a la pagina 1.
  // Detalle: uno a la vez, en una fila debajo de la suya, pedido al abrirlo.
  var histTurno = 0;
  var histConsulta = null, histPagina = 1, histInfo = null;
  var histAbierto = null, histDetTurno = 0;

  function filtrosHistorico() {
    var f = { desde: $('h-desde').value, hasta: $('h-hasta').value, texto: $('h-texto').value, registro: $('h-registro').value };
    FILTROS_HISTORICO.forEach(function (k) { f[k] = elegidos('h-' + k); });
    return f;
  }

  // Opciones del periodo (sql/60). Lo ya elegido se conserva aunque el
  // periodo nuevo no lo tenga, para que no se pierda el filtro en silencio.
  // Sin opciones (base sin sql/60) los filtros no se muestran.
  function ponerOpcionesHistorico(op) {
    Array.prototype.forEach.call(document.querySelectorAll('.inc-h-filtro'), function (c) { c.hidden = !op; });
    if (!op) return;
    fuentesListas.periodo = op;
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
      ? 'Atención: no elegiste ningún filtro. Se descargarán todos los incidentes del periodo' +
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
        $('h-conf-estado').textContent = err.estado === 403 ? 'Tu cuenta no tiene acceso a los incidentes.'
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
    info.addRow(['Nota', 'Contraseñas y claves en texto libre van tapadas.' + (d.bitacora ? '' : ' Sin Bitácora IM: es solo de los Incident managers.') +
      (d.capturados === false ? ' Solo el Excel: falta sql/62 para sumar lo registrado en el módulo.' : '')]);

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
    // Los KPIs siguen al filtro "Registrado por": Supervisores = solo los
    // suyos; Todos o Equipo = los del equipo (con el Excel).
    var kpi = f.registro === 'SUPERVISOR' ? 'SUPERVISOR' : 'INCIDENTES';
    if (kpi !== kpiRegistro) { kpiRegistro = kpi; if (cargadoUnaVez) cargar(false); }
    return cargarHistorico(1);
  }

  // delta -1 / +1 sobre la pagina que mostro el servidor, con los mismos filtros.
  function cambiarPaginaHistorico(delta) {
    if (!histConsulta || !histInfo) return;
    var p = histInfo.pagina + delta;
    if (p < 1 || p > histInfo.paginas) return;
    cargarHistorico(p);
  }

  // fondo = refresco automatico: sin "Cargando..." y, si falla, se queda lo de antes.
  function cargarHistorico(pagina, fondo) {
    if (!histConsulta) return buscarHistorico();
    var f = histConsulta, turno = ++histTurno;
    histPagina = pagina || histPagina || 1;
    if (!fondo) {
      cerrarDetalleHistorico();
      histError(null);
      histEstado('Cargando…');
      $('hist-ant').disabled = true;
      $('hist-sig').disabled = true;
    }
    return pedir(API_HISTORICO + '?' + consultaHistorico(f, histPagina)).then(function (r) {
      // Un detalle abierto mientras llegaba el refresco se respeta.
      if (turno !== histTurno || (fondo && histAbierto !== null)) return;
      histEstado('');
      ponerOpcionesHistorico((r.datos || {}).opciones);
      pintarHistorico(r.datos || {}, !!String(f.texto || '').trim() || FILTROS_HISTORICO.some(function (k) { return (f[k] || []).length; }));
    }, function (err) {
      if (turno !== histTurno || fondo) return;
      histEstado('');
      histError(err.estado === 403 ? 'Tu cuenta no tiene acceso a los incidentes.'
        : err.estado === 400 ? err.message
        : 'No se pudo cargar la lista: ' + err.message);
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
    $('hist-sincap').hidden = d.capturados !== false;
    $('hist-caja').scrollTop = 0;
    $('hist-tbody').innerHTML = filas.map(function (r) {
      var id = esc(r.IncidenteId), cap = r.Captura === true, llave = (cap ? 'C' : '') + id;
      var nombre = cap ? esc(r.Folio) : 'del Excel ' + id;
      return '<tr class="inc-hist-fila' + (cancelado(r.Estado) ? ' inc-fila-cancelada' : '') +
        (r.ReporteDireccion === true ? ' inc-fila-direccion' : '') + '" data-id="' + id + '" data-llave="' + llave + '"' + (cap ? ' data-captura="1"' : '') + '>' +
        '<td class="inc-chev-col"><button type="button" class="inc-chev" data-hist-exp="' + llave + '" aria-expanded="false"' +
          ' aria-controls="inc-hist-detalle" aria-label="Ver detalle del registro ' + nombre + '">' + CHEVRON + '</button></td>' +
        '<td class="inc-origen">' + (cap
          ? esc(r.Folio) + (r.Restringido ? ' <span class="inc-restr" title="Visibilidad restringida">Restringido</span>' : '') +
            (r.TipoRegistro === 'SUPERVISOR' ? ' <span class="inc-sup" title="Registrado por un supervisor">Supervisor</span>' : '') +
            (r.ReporteDireccion === true ? ' <span class="inc-dir" title="Se reporta a Dirección">Dirección</span>' : '')
          : '<span class="inc-origen-excel">Excel</span>' +
            (r.Editado ? ' <span class="inc-editado" title="Cambiado desde el tablero; el detalle dice qué y quién">Editado</span>' : '')) + '</td>' +
        '<td class="inc-fecha">' + esc(fechaSinZona(r.FechaInicio)) + '</td>' +
        '<td class="inc-fecha">' + esc(fechaSinZona(r.FechaFin)) + '</td>' +
        '<td class="num">' + esc(entero(r.DuracionMin)) + '</td>' +
        '<td>' + esc(r.Tipo || NULO) + '</td>' +
        '<td>' + esc(r.Severidad || NULO) + '</td>' +
        '<td>' + esc(r.Estado || NULO) + '</td>' +
        '<td>' + esc(tiendaTexto(r)) + '</td>' +
        '<td>' + esc(r.Aplicacion || NULO) + '</td>' +
        '<td title="' + esc(jerarquiaCategoria(r.Categoria)) + '">' + esc(rotuloCategoria(r.Categoria) || NULO) + '</td>' +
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
      ['Nivel2', 'Nivel 2'], ['Nivel3', 'Nivel 3'],
      ['C1', 'C1'], ['C2', 'C2'], ['C3', 'C3'], ['C4', 'C4']]],
    ['Texto libre', [['Descripcion', 'Descripción', 'texto'], ['Solucion', 'Solución', 'texto'], ['Avisos', 'Avisos', 'texto']]],
  ];
  // Solo llega si el servidor dice bitacora: true (COORDINADOR / ADMIN).
  // BitacoraIM (Aplica / N/A) ya no se muestra: la reemplaza Notificado (sql/69).
  var GRUPO_BITACORA = ['Bitácora (Incident managers)', [['Observaciones', 'Observaciones', 'texto']]];

  // Lo que se edita de un registro del Excel (usp_Historico_Editar, sql/69):
  // [campo, columna, rotulo, tipo]. Fechas y horas sin zona, como en crit.
  var EDITABLES_HISTORICO = [
    ['TIPO', 'Tipo', 'Tipo', 'lista'], ['ESTADO', 'Estado', 'Estado', 'estado'], ['SEVERIDAD', 'Severidad', 'Severidad', 'lista'],
    ['APLICACION', 'Aplicacion', 'Aplicación', 'lista'], ['CATEGORIA', 'Categoria', 'Categoría', 'lista'], ['RESOLUTOR', 'Resolutor', 'Resolutor', 'lista'],
    ['NOTIFICO', 'QuienNotifico', 'Quién notificó', 'lista'], ['TIENDA', 'Tienda', 'Tienda'], ['SUCURSALES', 'CantidadSucursales', 'Sucursales', 'numero'],
    ['INICIO', 'FechaInicio', 'Inicio', 'fecha'], ['FIN', 'FechaFin', 'Fin', 'fecha'],
    ['HORA_INCIDENTE', 'HoraIncidente', 'Hora del incidente', 'hora'], ['HORA_AVISO', 'HoraAvisoIM', 'Hora de aviso al IM', 'hora'],
    ['HORA_WR', 'HoraWR', 'Hora de war room', 'hora'], ['TICKET_PADRE', 'TicketPadre', 'Ticket padre'],
    ['TICKETS_RELACIONADOS', 'TicketsRelacionados', 'Tickets relacionados'], ['TICKET_PROBLEMA', 'TicketProblema', 'Ticket de problema'],
    ['DESCRIPCION', 'Descripcion', 'Descripción', 'texto'],
    ['SOLUCION', 'Solucion', 'Solución', 'texto'], ['OBSERVACIONES', 'Observaciones', 'Observaciones de la bitácora', 'texto'],
  ];
  var ESTADOS_EXCEL = ['En curso', 'En monitoreo', 'Resuelto', 'Cancelado', 'Pendiente'];

  // [valor, rotulo] de la lista de un campo del Excel, sin repetidos (sin
  // distinguir mayusculas); el valor actual siempre esta, primero si no venia.
  // app = aplicacion elegida en el formulario (solo cuenta para CATEGORIA).
  function opcionesListaHistorico(campo, actual, fuentes, app) {
    if (categoriaEsCausa(campo, fuentes, app)) {
      // Textos de crit.Causa tal cual y en su orden; lo ya guardado sigue a la vista.
      var causas = fuentes.causas.map(function (v) { return [v, v]; }), g = actual == null ? '' : String(actual);
      if (g.trim() && fuentes.causas.indexOf(g) < 0) causas.unshift([g, jerarquiaCategoria(g)]);
      return causas;
    }
    var def = LISTAS_HISTORICO[campo] || {}, f = fuentes || {}, salida = [], vistos = {};
    var rutas = def.rutas ? (f.rutas || []) : [];
    function agregar(v) {
      v = v == null ? '' : String(v).trim();
      if (!v || vistos[v.toUpperCase()]) return;
      vistos[v.toUpperCase()] = true;
      salida.push([v, campo === 'CATEGORIA' ? rotuloCategoria(v, rutas) : v]);
    }
    (def.fijas || []).forEach(agregar);
    rutas.forEach(agregar);
    if (def.sugerencias) ((f.sugerencias || {})[def.sugerencias] || []).forEach(agregar);
    if (def.periodo) ((f.periodo || {})[def.periodo] || []).forEach(function (o) { agregar(o && o.Valor); });
    var a = actual == null ? '' : String(actual);
    if (a.trim() && !salida.some(function (o) { return o[0] === a; })) {
      salida.unshift([a, campo === 'CATEGORIA' ? jerarquiaCategoria(a) : a]);
      // Mismo texto con otras mayusculas: se queda el guardado, tal cual.
      salida = salida.filter(function (o, i) { return i === 0 || o[0].toUpperCase() !== a.trim().toUpperCase(); });
    }
    return salida;
  }
  // En el Excel la causa de Modo Autonomo vive en Categoria: con esas
  // aplicaciones se elige de crit.Causa, sin "Otra" (sql/76, 51664).
  function categoriaEsCausa(campo, fuentes, app) {
    return campo === 'CATEGORIA' && !!(fuentes && fuentes.causas) && aplicacionModoAutonomo(app, fuentes.ehub);
  }
  var histEdicion = null;   // { id, version, original, d }

  function valorEntrada(tipo, v) {
    if (v === null || v === undefined) return '';
    if (tipo === 'fecha') return String(v).slice(0, 16);
    if (tipo === 'hora') return String(v).slice(0, 5);
    return String(v);
  }

  function htmlOpcionesHistorico(campo, v, app) {
    return '<option value=""' + (v === '' ? ' selected' : '') + '>' + NULO + '</option>' +
      opcionesListaHistorico(campo, v, fuentesListas, app).map(function (o) {
        return '<option value="' + esc(o[0]) + '"' + (o[0] === v ? ' selected' : '') + '>' + esc(o[1]) + '</option>';
      }).join('') + (categoriaEsCausa(campo, fuentesListas, app) ? ''
        : '<option value="' + OTRO + '">' + (campo === 'CATEGORIA' ? 'Otra' : 'Otro') + ' (escribir)…</option>');
  }

  // La aplicacion decide de donde sale la categoria: al pasar a Modo Autonomo
  // o salir de el se rehace la lista. Se conserva lo elegido si sigue en ella;
  // si no, vuelve lo guardado.
  function sincronizarCategoriaHistorico(form, guardada) {
    var sel = form.querySelector('[data-campo="CATEGORIA"]'), app = leerEdicionHistorico(form).APLICACION;
    if (app === undefined) return;
    var causa = categoriaEsCausa('CATEGORIA', fuentesListas, app) ? '1' : '0';
    if (sel.getAttribute('data-causa') === causa) return;
    var elegida = sel.value;
    sel.setAttribute('data-causa', causa);
    sel.innerHTML = htmlOpcionesHistorico('CATEGORIA', guardada, app);
    if (elegida !== OTRO && Array.prototype.some.call(sel.options, function (o) { return o.value === elegida; })) sel.value = elegida;
    var otra = form.querySelector('[data-otro-de="CATEGORIA"]');
    otra.hidden = true;
    otra.value = '';
    if (raiz.Desplegable) Desplegable.repintar();
  }

  function htmlEdicionHistorico(r) {
    var html = '<form class="inc-form inc-hist-edicion" data-hist-form autocomplete="off">' +
      '<h4 class="inc-completo">Editar registro del Excel</h4>' +
      '<p class="inc-nota inc-completo">Fechas y horas tal como están en el Excel. Cada cambio queda registrado con tu cuenta y la hora; ' +
      'el libro original sigue siendo el respaldo de lo que había antes.</p>';
    EDITABLES_HISTORICO.forEach(function (c) {
      var v = valorEntrada(c[3], r[c[1]]), id = PREFIJO + 'he-' + c[0].toLowerCase();
      var bloqueado = enLista(r.SinRevisar, c[1]) || enLista(r.Recortados, c[1]);
      var attrs = ' id="' + id + '" data-campo="' + c[0] + '"' + (bloqueado ? ' disabled' : '');
      var control;
      if (c[3] === 'texto') control = '<textarea rows="3"' + attrs + '>' + esc(v) + '</textarea>';
      else if (c[3] === 'lista') {
        control = '<select' + attrs + ' data-lista' + (c[0] === 'CATEGORIA' ? ' data-dd-completo data-causa="' +
          (categoriaEsCausa(c[0], fuentesListas, r.Aplicacion) ? '1' : '0') + '"' : '') + '>' + htmlOpcionesHistorico(c[0], v, r.Aplicacion) + '</select>' +
          '<input class="inc-otro" data-otro-de="' + c[0] + '" maxlength="' + LISTAS_HISTORICO[c[0]].max + '" aria-label="' + esc(c[2]) + ' (escribir)" hidden>';
      }
      else if (c[3] === 'estado') {
        var opciones = ESTADOS_EXCEL.slice();
        if (opciones.indexOf(v) < 0) opciones.unshift(v);
        control = '<select' + attrs + '>' + opciones.map(function (o) {
          return '<option value="' + esc(o) + '"' + (o === v ? ' selected' : '') + '>' + esc(o || NULO) + '</option>';
        }).join('') + '</select>';
      } else {
        var tipo = c[3] === 'fecha' ? 'datetime-local' : c[3] === 'hora' ? 'time' : c[3] === 'numero' ? 'number' : 'text';
        control = '<input type="' + tipo + '"' + attrs + (c[3] === 'numero' ? ' min="0" max="5000" step="1"' : '') + ' value="' + esc(v) + '">';
      }
      html += '<div class="campo' + (c[3] === 'texto' ? ' inc-completo' : '') + '"><label for="' + id + '">' + esc(c[2]) + '</label>' + control +
        (bloqueado ? '<span class="inc-nota">No se edita aquí: el texto no se pudo revisar o está recortado.</span>' : '') + '</div>';
    });
    return html + '<div class="inc-completo inc-form-acciones"><button class="btn" type="submit">Guardar cambios</button>' +
      '<button class="btn gris" type="button" data-hist-cancelar>Cancelar</button><p class="inc-msg" data-hist-msg role="status"></p></div></form>';
  }

  function leerEdicionHistorico(form) {
    var v = {};
    Array.prototype.forEach.call(form.querySelectorAll('[data-campo]'), function (el) {
      if (el.disabled) return;
      var campo = el.getAttribute('data-campo');
      v[campo] = el.value === OTRO ? form.querySelector('[data-otro-de="' + campo + '"]').value : el.value;
    });
    return v;
  }

  function abrirEdicionHistorico() {
    var e = histEdicion, caja = $('hist-detalle');
    if (!e) return;
    caja.innerHTML = htmlEdicionHistorico(e.d.registro || {});
    var form = caja.querySelector('[data-hist-form]');
    e.original = leerEdicionHistorico(form);
    form.addEventListener('submit', function (ev) { ev.preventDefault(); guardarEdicionHistorico(form); });
    form.addEventListener('change', function (ev) {
      var sel = ev.target;
      if (!sel.hasAttribute || !sel.hasAttribute('data-lista')) return;
      var otro = form.querySelector('[data-otro-de="' + sel.getAttribute('data-campo') + '"]');
      otro.hidden = sel.value !== OTRO;
      if (otro.hidden) otro.value = ''; else otro.focus();
      if (sel.getAttribute('data-campo') === 'APLICACION') sincronizarCategoriaHistorico(form, e.d.registro.Categoria || '');
    });
    form.querySelector('[data-otro-de="APLICACION"]').addEventListener('input', function () { sincronizarCategoriaHistorico(form, e.d.registro.Categoria || ''); });
    if (raiz.Desplegable) Desplegable.montar(form);
    var primero = form.querySelector('[data-campo]:not([disabled])');
    if (primero) primero.focus();
  }

  function guardarEdicionHistorico(form) {
    var e = histEdicion, msg = form.querySelector('[data-hist-msg]');
    if (!e || form.getAttribute('aria-busy') === 'true') return;
    var cambios = cambiosEdicion(e.original, leerEdicionHistorico(form));
    if (!cambios) { msg.textContent = 'No cambiaste nada.'; msg.classList.add('inc-msg-error'); return; }
    form.setAttribute('aria-busy', 'true');
    msg.classList.remove('inc-msg-error');
    msg.textContent = 'Guardando…';
    return enviar(API_GUARDAR + '?accion=editar_historico', { id: e.id, version: e.version, cambios: JSON.stringify(cambios) }).then(function () {
      var celda = $('hist-tbody').querySelector('tr.inc-hist-fila.abierta .inc-origen');
      if (celda && !celda.querySelector('.inc-editado')) {
        celda.insertAdjacentHTML('beforeend', ' <span class="inc-editado" title="Cambiado desde el tablero; el detalle dice qué y quién">Editado</span>');
      }
      recargarDetalleHistorico();
    }, function (err) {
      form.removeAttribute('aria-busy');
      msg.textContent = err.message;
      msg.classList.add('inc-msg-error');
    });
  }

  function recargarDetalleHistorico() {
    var tr = $('hist-tbody').querySelector('tr.inc-hist-fila.abierta');
    if (!tr) return;
    histAbierto = null;
    alternarDetalleHistorico(tr);
  }

  // FechaUtc llega sin "Z" (IncidentesHistorico.Valor), pero es UTC (sql/69).
  function htmlCambiosHistorico(cambios) {
    if (!cambios || !cambios.length) return '';
    var corto = function (v) { v = v == null || v === '' ? NULO : String(v); return v.length > 200 ? v.slice(0, 200) + '…' : v; };
    return lista('Cambios hechos desde el tablero', cambios, function (c) {
      return '<span class="inc-ev-fecha">' + esc(fechaHora(c.FechaUtc ? c.FechaUtc + 'Z' : null)) + '</span> <strong>' +
        esc(CAMPOS_CAMBIO[c.Campo] || c.Campo) + '</strong> · ' + esc(c.Actor) +
        '<div class="inc-nota"><span class="inc-texto">' + esc(corto(c.Antes)) + '</span> → <span class="inc-texto">' + esc(corto(c.Despues)) + '</span></div>';
    }, '');
  }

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
    histEdicion = d.editable ? { id: r.IncidenteId, version: r.VersionEdicion, original: null, d: d } : null;
    var html = '<h4 class="inc-hist-exp-tit"><span class="inc-hist-rotulo">Excel</span> ' + esc(tiendaTexto(r)) + ' · ' + esc(fechaSinZona(r.FechaInicio)) + '</h4>';
    if (d.editable) html += '<p class="inc-acciones-det"><button type="button" class="btn chico" data-editar-hist>Editar registro</button></p>';
    html += GRUPOS_HISTORICO.map(function (g) { return htmlGrupoHistorico(r, g); }).join('');
    html += d.bitacora === true
      ? htmlGrupoHistorico(r, GRUPO_BITACORA).replace('</h4>', '</h4>' +
          htmlNotificado('EXCEL', r.IncidenteId, r, fechaHora(r.NotificadoUtc ? r.NotificadoUtc + 'Z' : null)))
      : '<p class="inc-nota">La bitácora y sus observaciones solo las ven los Incident managers.</p>';
    html += marcoCausa('EXCEL', r.IncidenteId);
    html += htmlCambiosHistorico(d.cambios);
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
      if (b) { b.setAttribute('aria-expanded', 'false'); b.setAttribute('aria-label', b.getAttribute('aria-label').replace('Ocultar', 'Ver')); }
    });
  }

  // La misma fila la pliega; otra la reemplaza.
  // Excel y capturados pueden repetir id: la llave lleva el origen (C = capturado).
  function alternarDetalleHistorico(fila) {
    var id = fila.getAttribute('data-id'), llave = fila.getAttribute('data-llave') || id;
    var capturado = fila.getAttribute('data-captura') === '1';
    var mismo = histAbierto === llave;
    cerrarDetalleHistorico();
    if (mismo) return null;
    histAbierto = llave;
    var turno = histDetTurno;
    fila.classList.add('abierta');
    var b = fila.querySelector('[data-hist-exp]');
    if (b) { b.setAttribute('aria-expanded', 'true'); b.setAttribute('aria-label', b.getAttribute('aria-label').replace('Ver', 'Ocultar')); }
    var caja = $('hist-detalle');
    caja.setAttribute('aria-label', 'Detalle del registro ' + (capturado ? fila.querySelector('.inc-origen').textContent : id));
    caja.setAttribute('aria-busy', 'true');
    caja.innerHTML = '<p class="inc-nota">Cargando…</p>';
    caja.hidden = false;
    // El panel va debajo de la tabla y del paginador: se baja hasta el, al
    // abrir y otra vez cuando llega el contenido (crece y lo empujaria fuera).
    var bajar = function () { caja.scrollIntoView({ behavior: 'smooth', block: 'start' }); };
    bajar();
    return pedir((capturado ? API_DETALLE : API_HISTORICO_DETALLE) + '?id=' + encodeURIComponent(id)).then(function (r) {
      if (turno !== histDetTurno) return;
      var d = r.datos || {};
      caja.innerHTML = capturado
        ? '<h4 class="inc-hist-exp-tit"><span class="inc-hist-rotulo">Registrado aquí</span> ' + esc(d.incidente.Folio + ' · ' + tituloIncidente(d.incidente)) + '</h4>' +
          htmlDetalleCapturado(d)
        : htmlDetalleHistorico(d);
      montarCausas(caja);
      caja.removeAttribute('aria-busy');
      bajar();
    }, function (err) {
      if (turno !== histDetTurno) return;
      caja.removeAttribute('aria-busy');
      caja.innerHTML = '<p class="inc-nota inc-error-detalle">' + esc(
        err.estado === 404 ? (capturado ? 'El incidente no existe o no tienes acceso a él.' : 'El registro ya no existe en el histórico.')
          : err.estado === 403 ? 'Tu cuenta no tiene acceso al histórico de incidentes.'
            : 'No se pudo cargar el registro: ' + err.message) + '</p>';
      bajar();
    });
  }

  // ------------------------------------------------------------ arranque
  function conectar() {
    $('reintentar').addEventListener('click', function () { cargar(false); });
    if (raiz.RefrescoAuto) RefrescoAuto.cablearBoton($('btn-actualizar'), actualizarAhora);
    else $('btn-actualizar').addEventListener('click', actualizarAhora);
    $('det-cerrar').addEventListener('click', function () { detalleAbierto = null; $('detalle').hidden = true; });
    $('rol-alta').addEventListener('submit', altaRol);
    $('btn-nuevo').addEventListener('click', nuevaAlta);
    $('alta-cerrar').addEventListener('click', function () { salirEdicion(); $('alta').hidden = true; });
    // Editar y "Notificado" viven en los dos paneles de detalle (arriba y bajo la tabla).
    [$('detalle'), $('hist-detalle')].forEach(function (caja) {
      caja.addEventListener('click', function (ev) {
        if (!ev.target.closest) return;
        var b = ev.target.closest('[data-editar-cap]');
        if (b && detallesCap[b.getAttribute('data-editar-cap')]) abrirEdicion(detallesCap[b.getAttribute('data-editar-cap')]);
        var t = ev.target.closest('[data-teams]');
        if (t && detallesCap[t.getAttribute('data-teams')]) abrirNotificacion(detallesCap[t.getAttribute('data-teams')]);
        if (ev.target.closest('[data-editar-hist]')) abrirEdicionHistorico();
        if (ev.target.closest('[data-hist-cancelar]') && histEdicion) {
          $('hist-detalle').innerHTML = htmlDetalleHistorico(histEdicion.d);
          montarCausas($('hist-detalle'));
        }
      });
      caja.addEventListener('change', function (ev) {
        if (ev.target.matches && ev.target.matches('[data-notificar]')) notificar(ev.target);
      });
    });
    conectarNotificacion();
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
    TIPOS_AFECTADO_ALTA.forEach(function (k) { opcion(tipos, k, TIPOS_AFECTADO[k]); });
    tipos.addEventListener('change', sincronizarAfectacion);
    prepararDesplegablesAlta();
    // Despues de prepararDesplegablesAlta: "Otro" ya se sincronizo cuando se lee la aplicacion.
    $('al-aplicacion').addEventListener('change', sincronizarCausaMA);
    $('al-aplicacion-otro').addEventListener('input', sincronizarCausaMA);
    if (raiz.Desplegable) raiz.Desplegable.montar($('alta-form'));
    if (raiz.Desplegable) raiz.Desplegable.montar($('rol-alta'));
    if (raiz.Desplegable) raiz.Desplegable.montar($('hist-form'));
    $('pestanas').addEventListener('click', function (ev) {
      var b = ev.target.closest('[data-vista]');
      if (b) verVista(b.getAttribute('data-vista'));
    });
    $('roles-tbody').addEventListener('click', function (ev) {
      var b = ev.target.closest && ev.target.closest('[data-guardar]');
      if (b && !b.disabled) guardarRol(b.closest('tr'));
    });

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
      var p = periodoPorOmision(Date.now());
      $('h-desde').value = p.desde;
      $('h-hasta').value = p.hasta;
      buscarHistorico();
      if (sesion.permisos && sesion.permisos.administrarRoles) {
        $('roles').hidden = false;
        $('pestanas').hidden = false;
        verVista('incidentes');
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
