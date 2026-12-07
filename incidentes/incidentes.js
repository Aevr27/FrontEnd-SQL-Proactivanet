/* =========================================================================
   incidentes/incidentes.js - Gestion de incidentes.

   1. Puro (IncidentesVista): formato y armado de consultas, sin DOM; lo
      prueba tools/tests/IncidentesVistaSmoke.js.
   2. Tablero: sesion -> lista -> detalle, alta para COORDINADOR / ADMIN y
      roles para ADMIN del modulo.

   Lo que la sesion dice solo esconde controles: cada handler decide de nuevo
   en el servidor. Todo texto del servidor entra por Escape.escapar o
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

  // 16 bytes aleatorios -> GUID v4 en texto (el token de la captura).
  function uuidDesdeBytes(bytes) {
    var b = Array.prototype.slice.call(bytes, 0, 16);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    var h = b.map(function (x) { return (x < 16 ? '0' : '') + x.toString(16); }).join('');
    return h.slice(0, 8) + '-' + h.slice(8, 12) + '-' + h.slice(12, 16) + '-' + h.slice(16, 20) + '-' + h.slice(20);
  }

  // Filas del formulario -> el JSON de `afectados` de incidentes_guardar, o ''
  // si no hay ninguna. Una fila sin clave ni descripcion es la que se agrego y
  // no se lleno: no se manda. Con clave y sin descripcion SI se manda, para que
  // el servidor la rechace con su mensaje en vez de perderla en silencio.
  function afectadosJson(filas) {
    var salida = [];
    (filas || []).forEach(function (f) {
      var clave = String(f.clave || '').trim(), desc = String(f.descripcion || '').trim();
      if (!clave && !desc) return;
      salida.push({ tipo: f.tipo, clave: clave || null, descripcion: desc });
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

  raiz.IncidentesVista = {
    fechaHora: fechaHora, estadoTexto: estadoTexto, tipoAfectado: tipoAfectado,
    claseSeveridad: claseSeveridad, activo: activo, consulta: consulta, entero: entero,
    textoCriticos: textoCriticos, ROLES: ROLES, TIPOS_AFECTADO: TIPOS_AFECTADO,
    uuidDesdeBytes: uuidDesdeBytes, afectadosJson: afectadosJson, ahoraMexicoLocal: ahoraMexicoLocal,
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

  var PREFIJO = 'inc-';
  function $(id) { return document.getElementById(PREFIJO + id); }
  var ENTIDADES = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
  function esc(v) {
    if (raiz.Escape) return raiz.Escape.escapar(v);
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

  function pintarResumen(r) {
    r = r || {};
    $('k-activos').textContent = entero(r.Activos);
    $('k-criticos').textContent = entero(r.Criticos);
    $('k-altos').textContent = entero(r.Altos);
    $('k-resueltos').textContent = entero(r.Resueltos7);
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
        '<td class="inc-titulo">' + esc(i.Titulo) + '</td>' +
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
    $('det-titulo').textContent = i.Folio + ' · ' + i.Titulo;
    var campos = [
      ['Severidad', '<span class="' + claseSeveridad(i.Severidad) + '">' + esc(i.Severidad) + ' · ' + esc(i.SeveridadNombre) + '</span>'],
      ['Estado', esc(estadoTexto(i.Estado))],
      ['Categoría', esc(i.CategoriaNombre)],
      ['Visibilidad', i.Restringido ? '<span class="inc-restr">Restringido</span>' : 'General'],
      ['Inicio del impacto', esc(fechaHora(i.InicioImpactoUtc))],
      ['Registrado', esc(fechaHora(i.CreadoUtc)) + ' por ' + esc(i.CreadoPor)],
      ['Última modificación', i.ModificadoUtc ? esc(fechaHora(i.ModificadoUtc)) + ' por ' + esc(i.ModificadoPor) : NULO],
    ];
    var html = '<dl class="inc-campos">' + campos.map(function (c) { return '<dt>' + c[0] + '</dt><dd>' + c[1] + '</dd>'; }).join('') + '</dl>';
    html += '<h4>Descripción</h4><p class="inc-texto">' + esc(i.Descripcion || NULO) + '</p>';
    html += '<h4>Impacto en el negocio</h4><p class="inc-texto">' + esc(i.ImpactoNegocio || NULO) + '</p>';
    html += '<div class="inc-det-cols"><div>' + lista('Afectados', d.afectados || [], function (a) {
      return '<strong>' + esc(tipoAfectado(a.Tipo)) + '</strong>' + (a.Clave ? ' ' + esc(a.Clave) : '') + ' — ' + esc(a.Descripcion);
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

  function agregarAfectado() {
    var caja = $('al-afectados');
    if (caja.children.length >= 200) { msgAlta('Más de 200 afectados: usa uno agrupado (p. ej. una región).', true); return; }
    var fila = document.createElement('div');
    fila.className = 'inc-af-fila';
    fila.innerHTML =
      '<select data-nativo data-campo="tipo" aria-label="Tipo de afectado">' +
        Object.keys(TIPOS_AFECTADO).map(function (k) { return '<option value="' + k + '">' + esc(TIPOS_AFECTADO[k]) + '</option>'; }).join('') +
      '</select>' +
      '<input data-campo="clave" maxlength="50" placeholder="Clave (opcional)" aria-label="Clave del afectado">' +
      '<input data-campo="descripcion" maxlength="200" placeholder="Descripción" aria-label="Descripción del afectado">' +
      '<button type="button" class="btn linea chico" data-quitar>Quitar</button>';
    caja.appendChild(fila);
    fila.querySelector('[data-campo="clave"]').focus();
  }

  function leerAfectados() {
    return Array.prototype.map.call($('al-afectados').children, function (fila) {
      var v = function (n) { return fila.querySelector('[data-campo="' + n + '"]').value; };
      return { tipo: v('tipo'), clave: v('clave'), descripcion: v('descripcion') };
    });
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
    $('al-inicio').max = ahoraMexicoLocal(Date.now());
    if (!tokenAlta) tokenAlta = nuevoToken();
    $('alta').scrollIntoView({ behavior: 'smooth', block: 'start' });
    $('al-titulo').focus({ preventScroll: true });
  }

  // Lo que form.reset() no conoce. Corre desde el evento reset: no llamar
  // reset() aqui.
  function limpiarAlta() {
    $('al-afectados').innerHTML = '';
    restrAutomatico = false;
    sincronizarRestringido();
    msgAlta('');
    tokenAlta = nuevoToken();
  }

  function registrar(ev) {
    ev.preventDefault();
    if (enviandoAlta) return;
    if (!tokenAlta) tokenAlta = nuevoToken();
    enviandoAlta = true;
    $('al-enviar').disabled = true;
    msgAlta('Registrando…');
    return enviar(API_GUARDAR + '?accion=crear', {
      token: tokenAlta,
      titulo: $('al-titulo').value, severidad: $('al-severidad').value, categoria: $('al-categoria').value,
      descripcion: $('al-desc').value, impacto: $('al-impacto').value, inicio_impacto: $('al-inicio').value,
      restringido: $('al-restr').checked ? '1' : '0', afectados: afectadosJson(leerAfectados()),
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
        '<td><select data-nativo data-campo="rol"' + dis + '>' + opcionesRol(f.Rol) + '</select></td>' +
        '<td><input type="checkbox" data-campo="restr"' + (f.VeRestringidos ? ' checked' : '') + dis + ' aria-label="Ve restringidos"></td>' +
        '<td><input type="checkbox" data-campo="activo"' + (f.Activo ? ' checked' : '') + dis + ' aria-label="Activo"></td>' +
        '<td><input data-campo="motivo" maxlength="500"' + dis + ' aria-label="Motivo del cambio"></td>' +
        '<td><button type="button" class="btn linea chico" data-guardar' + dis + '>Guardar</button></td></tr>';
    }).join('');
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
      msgRoles('Cuenta dada de alta.');
      return cargarRoles();
    }, function (err) { msgRoles(err.message, true); });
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
    $('al-restr').addEventListener('change', function () { restrAutomatico = false; });
    $('al-agregar').addEventListener('click', agregarAfectado);
    $('al-afectados').addEventListener('click', function (ev) {
      var b = ev.target.closest && ev.target.closest('[data-quitar]');
      if (b) b.closest('.inc-af-fila').remove();
    });
    $('roles-tbody').addEventListener('click', function (ev) {
      var b = ev.target.closest && ev.target.closest('[data-guardar]');
      if (b && !b.disabled) guardarRol(b.closest('tr'));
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
