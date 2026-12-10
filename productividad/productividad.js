/* =========================================================================
   productividad/productividad.js - KPIs de productividad.

   1. Puro (ProductividadVista): formato, etiquetas y agrupacion, sin DOM; lo
      prueba tools/tests/ProductividadVistaSmoke.js.
   2. Tablero: sesion -> KPIs del periodo, registro de actividades,
      disponibilidad, auditoria, periodos cerrados y padron.

   Reglas de la pantalla (docs/PRODUCTIVIDAD.md):
   - La preparacion (prod.CatKpi) y la calidad del periodo son dos marcas
     distintas; solo READY + COMPLETO se muestra sin "Provisional".
   - Las filas se ordenan por nombre, nunca por valor: no hay ranking (en
     particular de Incident managers, que la propuesta descarta).
   - Lo que la sesion no permite solo se esconde; cada procedimiento decide
     con @Actor. Todo texto del servidor entra por esc() o textContent.
   ========================================================================= */
(function (raiz) {
  'use strict';

  // ================================================================ 1. puro

  var NULO = '—';

  var PREPARACION = { READY: 'Listo', PARTIAL: 'Parcial', NEW_CAPTURE: 'Captura nueva', BLOCKED: 'Bloqueado' };
  var CALIDAD = { COMPLETO: 'Completo', PARCIAL: 'Parcial', SIN_DATOS: 'Sin datos' };
  var AREAS = [
    { codigo: 'SD', nombre: 'Service Desk (N1)' },
    { codigo: 'EU', nombre: 'End User (N1.5)' },
    { codigo: 'SUP', nombre: 'Supervisores' },
    { codigo: 'IM', nombre: 'Incident managers' },
    { codigo: 'PRB', nombre: 'Problem management' },
  ];
  var ROLES = { AGENTE: 'Agente', IM: 'Incident manager', PROBLEMAS: 'Problem management', SUPERVISOR: 'Supervisor', GERENCIA: 'Gerencia', ADMIN: 'Administrador' };
  var ROLES_NEGOCIO = { SD: 'Service Desk', EU: 'End User', SUP: 'Supervisor', IM: 'Incident manager', PRB: 'Problem management' };
  var FUENTE_DISP = { TURNO: 'Turno capturado', RESPALDO: 'Jornada activa (respaldo)', SIN: 'Sin dato' };
  // Valor2 solo lo llenan estos KPIs (sql/68); su sentido no se deduce del numero.
  var SEGUNDO_VALOR = { 'EU.TIEMPO_RES': 'P90', 'IM.CARGA': 'horas de war room' };

  function num(v) {
    if (v === null || v === undefined || v === '') return null;
    var n = Number(v);
    return isFinite(n) ? n : null;
  }

  function decimales(n, d) {
    var s = n.toFixed(d);
    return d > 0 ? s.replace(/\.?0+$/, '') : s;
  }

  // Valor de un KPI segun su unidad (prod.CatKpi.Unidad). PCT llega como fraccion.
  function valor(unidad, v) {
    var n = num(v);
    if (n === null) return NULO;
    switch (unidad) {
      case 'PCT': return decimales(n * 100, 1) + ' %';
      case 'MIN': return decimales(n, 1) + ' min';
      case 'HORAS': return decimales(n, 1) + ' h';
      case 'DIAS': return decimales(n, 1) + ' d';
      case 'CONTEO': return decimales(n, 0);
      default: return decimales(n, 2);
    }
  }

  function fraccion(numerador, denominador) {
    var a = num(numerador), b = num(denominador);
    if (a === null && b === null) return NULO;
    return (a === null ? NULO : decimales(a, 2)) + ' / ' + (b === null ? NULO : decimales(b, 2));
  }

  // Provisional = todo lo que no es un KPI READY calculado con datos completos.
  function provisional(preparacion, calidad) { return !(preparacion === 'READY' && calidad === 'COMPLETO'); }

  function prepTexto(p) { return PREPARACION[p] || (p || NULO); }
  function calidadTexto(c) { return CALIDAD[c] || (c || NULO); }
  function rolTexto(r) { return ROLES[r] || (r || NULO); }
  function rolNegocioTexto(r) { return ROLES_NEGOCIO[r] || (r || NULO); }
  function clase(prefijo, codigo) { return /^[A-Z_]+$/.test(codigo || '') ? prefijo + codigo : ''; }

  // Quien es la fila: persona, equipo, grupo, mediana del rol o global.
  function sujeto(f) {
    switch (f.Ambito) {
      case 'PERSONA': return f.Nombre || ('Persona ' + f.PersonaId);
      case 'EQUIPO': return 'Equipo de ' + (f.Nombre || f.PersonaId);
      case 'GRUPO': return 'Grupo ' + f.Clave;
      case 'ROL': return 'Mediana del rol (' + (num(f.Denominador) || 0) + ' personas)';
      default: return 'Global';
    }
  }

  // kpis (filas de usp_Kpi_Consultar) + catalogo (prod.CatKpi) -> areas con
  // sus KPIs en el orden del catalogo y sus filas: primero lo general, despues
  // personas por nombre. Nunca por valor.
  var ORDEN_AMBITO = { GLOBAL: 1, GRUPO: 2, ROL: 3, EQUIPO: 4, PERSONA: 5 };
  function agrupar(kpis, catalogo) {
    var porKpi = {};
    (kpis || []).forEach(function (f) { (porKpi[f.Kpi] = porKpi[f.Kpi] || []).push(f); });
    return AREAS.map(function (a) {
      var lista = (catalogo || []).filter(function (c) { return c.Area === a.codigo; }).map(function (c) {
        var filas = (porKpi[c.Codigo] || []).slice().sort(function (x, y) {
          var d = (ORDEN_AMBITO[x.Ambito] || 9) - (ORDEN_AMBITO[y.Ambito] || 9);
          if (d) return d;
          var n = String(x.Nombre || '').localeCompare(String(y.Nombre || ''), 'es');
          return n || String(x.Clave || '').localeCompare(String(y.Clave || ''), 'es');
        });
        return { kpi: c, filas: filas };
      });
      return { codigo: a.codigo, nombre: a.nombre, kpis: lista };
    }).filter(function (a) { return a.kpis.some(function (k) { return k.filas.length; }); });
  }

  function dos(n) { return (n < 10 ? '0' : '') + n; }

  // "aaaa-mm-dd" de hoy -> el mes anterior completo.
  function periodoPorOmision(hoy) {
    var m = /^(\d{4})-(\d{2})-\d{2}$/.exec(hoy || '');
    if (!m) return { desde: '', hasta: '' };
    var anio = +m[1], mes = +m[2] - 1;
    if (mes === 0) { mes = 12; anio--; }
    var dias = new Date(Date.UTC(anio, mes, 0)).getUTCDate();
    return { desde: anio + '-' + dos(mes) + '-01', hasta: anio + '-' + dos(mes) + '-' + dos(dias) };
  }

  function fecha(iso) {
    var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso || '');
    return m ? m[3] + '/' + m[2] + '/' + m[1] : NULO;
  }
  function fechaHora(iso) {
    var m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})/.exec(iso || '');
    return m ? m[3] + '/' + m[2] + '/' + m[1] + ' ' + m[4] + ':' + m[5] : NULO;
  }

  // La base exige bloques de 15 minutos (51837); se avisa antes de enviar.
  function enBloque(hhmm) {
    var m = /^(\d{2}):(\d{2})$/.exec(hhmm || '');
    return !!m && +m[2] % 15 === 0;
  }

  // Actividades del catalogo que puede registrar un rol de negocio (CatActividad.Roles).
  function actividadesDe(catalogo, rolNegocio) {
    if (!rolNegocio) return [];
    return (catalogo || []).filter(function (a) { return String(a.Roles || '').split(',').indexOf(rolNegocio) >= 0; });
  }

  function validez(a) {
    if (a.Anulada) return 'Anulada';
    if (a.Evidencia === 'NO_EXISTE') return 'Evidencia no encontrada';
    if (a.Evidencia === 'FALTA') return 'Sin evidencia';
    if (a.Cuenta === false || a.Cuenta === 0) return 'No cuenta' + (a.NoCuenta ? ' (' + a.NoCuenta + ')' : '');
    return a.Tardia ? 'Cuenta (tardía)' : 'Cuenta';
  }

  raiz.ProductividadVista = {
    valor: valor, fraccion: fraccion, provisional: provisional, prepTexto: prepTexto, calidadTexto: calidadTexto,
    rolTexto: rolTexto, rolNegocioTexto: rolNegocioTexto, clase: clase, sujeto: sujeto, agrupar: agrupar,
    periodoPorOmision: periodoPorOmision, fecha: fecha, fechaHora: fechaHora, enBloque: enBloque,
    actividadesDe: actividadesDe, validez: validez, SEGUNDO_VALOR: SEGUNDO_VALOR,
  };

  if (typeof document === 'undefined') return;

  // ============================================================ 2. tablero

  var PREFIJO = 'prd-';
  function $(id) { return document.getElementById(PREFIJO + id); }
  var API = 'handlers/productividad_';
  // La pagina suelta vive en productividad/; embebida, en la raiz del sitio.
  var BASE = /\/productividad\/[^\/]*$/.test(location.pathname) ? '../' : '';

  var ENTIDADES = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
  function esc(v) {
    if (raiz.Escape) return raiz.Escape.html(v);
    return String(v == null ? '' : v).replace(/[&<>"']/g, function (c) { return ENTIDADES[c]; });
  }

  function pedir(ruta, opciones) {
    var o = opciones || {};
    o.headers = o.headers || {};
    o.headers.Accept = 'application/json';
    o.cache = 'no-store';
    o.credentials = 'same-origin';
    return fetch(BASE + API + ruta, o).then(function (r) {
      return r.text().then(function (t) {
        var d = null;
        try { d = t ? JSON.parse(t) : null; } catch (e) { d = null; }
        if (!r.ok) {
          var err = new Error((d && d.error) || ('HTTP ' + r.status));
          err.estado = r.status; err.tipo = d && d.tipo;
          throw err;
        }
        return d;
      });
    });
  }
  function enviar(ruta, cuerpo) {
    return pedir(ruta, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(cuerpo) });
  }

  function aviso(id, texto, error) {
    var n = $(id);
    if (!n) return;
    n.hidden = !texto;
    n.textContent = texto || '';
    n.classList.toggle('prd-aviso-error', !!error);
    n.classList.toggle('prd-aviso-info', !error);
  }

  function uuid() {
    var b = new Uint8Array(16);
    (raiz.crypto || raiz.msCrypto).getRandomValues(b);
    b[6] = (b[6] & 0x0f) | 0x40; b[8] = (b[8] & 0x3f) | 0x80;
    var h = Array.prototype.map.call(b, function (x) { return (x < 16 ? '0' : '') + x.toString(16); }).join('');
    return h.slice(0, 8) + '-' + h.slice(8, 12) + '-' + h.slice(12, 16) + '-' + h.slice(16, 20) + '-' + h.slice(20);
  }

  var sesion = null, catalogo = [], porCodigo = {}, enVuelo = 0;
  var personas = [];   // padron (ADMIN/GERENCIA) o equipo (SUPERVISOR) para los selectores
  var tokenAlta = null;

  function periodo() { return { desde: $('desde').value, hasta: $('hasta').value }; }
  function qPeriodo(extra) {
    var p = periodo();
    return 'desde=' + encodeURIComponent(p.desde) + '&hasta=' + encodeURIComponent(p.hasta) + (extra || '');
  }

  function estado(texto) {
    if (!texto) { $('estado').textContent = ''; return; }
    if (raiz.DatosInfo) DatosInfo.mensaje($('estado'), texto); else $('estado').textContent = texto;
  }

  function ocupado(promesa, texto) {
    enVuelo++;
    estado(texto || 'Cargando…');
    return promesa.then(function (r) { enVuelo--; if (!enVuelo) estado(''); return r; },
      function (e) { enVuelo--; if (!enVuelo) estado(''); throw e; });
  }

  // ----------------------------------------------------------------- KPIs
  function filaKpi(c, f) {
    var prov = provisional(c.Preparacion, f.Calidad);
    var segundo = num(f.Valor2) === null ? '' :
      '<span class="prd-v2">' + esc((SEGUNDO_VALOR[c.Codigo] || 'Segundo valor') + ': ' + valor(c.Codigo === 'IM.CARGA' ? 'HORAS' : c.Unidad, f.Valor2)) + '</span>';
    var detalle = f.Ambito === 'PERSONA' || f.Ambito === 'ROL' ? f.Clave : (f.Ambito === 'EQUIPO' ? f.Clave : '');
    return '<tr' + (prov ? ' class="prd-prov"' : '') + '>' +
      '<td>' + esc(sujeto(f)) + '</td>' +
      '<td>' + esc(detalle ? rolNegocioTexto(detalle) : '') + '</td>' +
      '<td class="num prd-valor">' + esc(valor(c.Unidad, f.Valor)) + segundo + '</td>' +
      '<td class="num">' + esc(fraccion(f.Numerador, f.Denominador)) + '</td>' +
      '<td><span class="prd-cal ' + clase('prd-cal-', f.Calidad) + '">' + esc(calidadTexto(f.Calidad)) + '</span>' +
      (prov ? ' <span class="prd-prov-marca">Provisional</span>' : '') + '</td>' +
      '<td class="prd-nota-celda">' + esc(f.Nota || '') + '</td></tr>';
  }

  function pintarKpis(d, destino) {
    var areas = agrupar(d.kpis, catalogo);
    var html = areas.map(function (a) {
      return '<section class="card prd-area"><h3>' + esc(a.nombre) + '</h3>' +
        (a.codigo === 'IM' ? '<p class="prd-nota">Por nombre: no es un ranking. La carga sirve para repartir trabajo.</p>' : '') +
        a.kpis.filter(function (k) { return k.filas.length; }).map(function (k) {
          var c = k.kpi;
          return '<div class="prd-kpi">' +
            '<div class="prd-kpi-cab"><h4>' + esc(c.Nombre) + '</h4>' +
            '<span class="prd-prep ' + clase('prd-prep-', c.Preparacion) + '" title="Preparación del dato fuente">' + esc(prepTexto(c.Preparacion)) + '</span></div>' +
            '<p class="prd-formula">' + esc(c.Formula) + (c.Nota ? ' · ' + esc(c.Nota) : '') + '</p>' +
            '<div class="prd-tabla-caja"><table class="prd-tabla-kpi"><thead><tr><th>Quién</th><th>Detalle</th><th class="num">Valor</th>' +
            '<th class="num">Numerador / denominador</th><th>Calidad</th><th>Nota del cálculo</th></tr></thead><tbody>' +
            k.filas.map(function (f) { return filaKpi(c, f); }).join('') + '</tbody></table></div></div>';
        }).join('') + '</section>';
    }).join('');
    destino.innerHTML = html || '<p class="vacio">No hay indicadores para lo que puedes ver en este periodo.</p>';
  }

  function cuerpoTabla(id, filas, celdas, vacio) {
    var tb = $(id).tBodies[0];
    tb.innerHTML = filas.length ? filas.map(function (f) { return '<tr>' + celdas(f) + '</tr>'; }).join('')
      : '<tr><td colspan="' + $(id).tHead.rows[0].cells.length + '" class="vacio">' + esc(vacio || 'Sin registros.') + '</td></tr>';
  }
  function td(v, numerica) { return '<td' + (numerica ? ' class="num"' : '') + '>' + esc(v == null || v === '' ? NULO : v) + '</td>'; }

  function contexto(c) {
    if (!c) { aviso('contexto', ''); return; }
    var partes = [];
    if (!c.PostMedido) partes.push('El trabajo posterior a la llamada no está medido: cuenta 0 minutos y la utilización con llamadas es parcial.');
    if (c.EstandarOmision != null) partes.push('Estándar por omisión: ' + valor('MIN', c.EstandarOmision) + ' por ticket.');
    partes.push('Datos de tickets hasta ' + fechaHora(c.UltimoTicket) + '; llamadas hasta ' + fechaHora(c.UltimaLlamada) + '.');
    aviso('contexto', partes.join(' '));
  }

  function consultar() {
    var p = periodo();
    if (!p.desde || !p.hasta) return;
    var persona = $('persona').value;
    aviso('error', '');
    $('error').hidden = true;
    return ocupado(pedir('kpis.ashx?' + qPeriodo('&fuente=' + encodeURIComponent($('fuente').value) + (persona ? '&persona=' + encodeURIComponent(persona) : ''))),
      'Calculando indicadores…').then(function (d) {
      contexto(d.contexto);
      pintarKpis(d, $('areas'));
      $('detalle-caja').hidden = !d.detalle.length;
      cuerpoTabla('detalle', d.detalle, function (f) {
        return td(f.Nombre) + td(fecha(f.Fecha)) + td(rolNegocioTexto(f.Rol)) + td(f.Tickets, 1) + td(f.TicketsSinEstandar, 1) +
          td(f.MinEstandar, 1) + td(f.Contestadas, 1) + td(f.MinLlamada, 1) + td(f.MinPost, 1) + td(f.MinActividad, 1) + td(f.MinDisp, 1) +
          td(FUENTE_DISP[f.FuenteDisp] || f.FuenteDisp);
      });
      $('estandares-caja').hidden = !d.estandares.length;
      cuerpoTabla('estandares-usados', d.estandares, function (f) {
        return td(f.CategoriaClave || 'Todas (por omisión)') + td(f.Minutos, 1) + td(f.Tickets, 1);
      });
      $('sinalias-caja').hidden = !d.sinAlias.length;
      cuerpoTabla('sinalias', d.sinAlias, function (f) { return td(f.Tecnico) + td(f.Grupo) + td(f.Tickets, 1); });
    }).catch(mostrarError);
  }

  // ------------------------------------------------------------- registro
  function ponerActividadesAlta() {
    var sel = $('a-codigo');
    var rol = sesion.persona && sesion.persona.rolNegocio;
    $('alta-sin-rol').hidden = !!rol;
    $('alta').hidden = !rol;
    sel.length = 1;
    actividadesDe(sesion.actividades, rol).forEach(function (a) {
      var o = document.createElement('option');
      o.value = a.Codigo; o.textContent = a.Codigo + ' · ' + a.Nombre;
      sel.appendChild(o);
    });
    alCambiarActividad();
  }

  function alCambiarActividad() {
    var a = porCodigo[$('a-codigo').value];
    var conDuracion = !a || a.ConDuracion;
    Array.prototype.forEach.call(document.querySelectorAll('#' + PREFIJO + 'alta .prd-dur'), function (n) { n.hidden = !conDuracion; });
    var inc = !!a && /^INCIDENTE/.test(a.EvidenciaTipo || '');
    Array.prototype.forEach.call(document.querySelectorAll('#' + PREFIJO + 'alta .prd-inc'), function (n) { n.hidden = !inc; });
    var agente = !!a && a.EvidenciaTipo === 'AGENTE';
    Array.prototype.forEach.call(document.querySelectorAll('#' + PREFIJO + 'alta .prd-agente'), function (n) { n.hidden = !agente; });
    $('a-evidencia').textContent = a ? a.EvidenciaTexto : 'Evidencia';
    $('a-unidad').textContent = a ? 'Cantidad (' + a.Unidad + ')' : 'Cantidad';
    tokenAlta = null;
  }

  function guardarActividad(ev) {
    ev.preventDefault();
    var a = porCodigo[$('a-codigo').value];
    if (!a) return;
    var ini = $('a-inicio').value, fin = $('a-fin').value;
    if (a.ConDuracion && (!enBloque(ini) || !enBloque(fin))) { aviso('alta-msg', 'Inicio y fin van en bloques de 15 minutos (:00, :15, :30, :45).', true); return; }
    // El token se conserva entre reintentos del mismo envio: la base no duplica.
    tokenAlta = tokenAlta || uuid();
    var cuerpo = {
      accion: 'crear', token: tokenAlta, fecha: $('a-fecha').value, codigo: a.Codigo,
      inicio: a.ConDuracion ? ini : null, fin: a.ConDuracion ? fin : null,
      cantidad: Number($('a-cantidad').value) || 1, evidenciaFolio: $('a-folio').value || null,
      evidenciaDetalle: $('a-detalle').value || null, comentario: $('a-comentario').value || null,
    };
    if (/^INCIDENTE/.test(a.EvidenciaTipo || '') && $('a-inc-id').value) {
      cuerpo.incidenteFuente = $('a-inc-fuente').value || null;
      cuerpo.incidenteId = Number($('a-inc-id').value);
    }
    if (a.EvidenciaTipo === 'AGENTE' && $('a-agente').value) cuerpo.agente = Number($('a-agente').value);
    ocupado(enviar('registro.ashx', cuerpo), 'Guardando…').then(function (r) {
      tokenAlta = null;
      aviso('alta-msg', (r.nuevo ? 'Actividad guardada.' : 'Ya estaba guardada (reintento).') +
        (r.traslape ? ' Se cruza con ' + r.traslape + ' actividad(es) tuya(s) de ese día; el tiempo cruzado cuenta una sola vez.' : ''));
      $('a-folio').value = ''; $('a-detalle').value = ''; $('a-comentario').value = '';
      cargarActividades();
    }, function (e) { aviso('alta-msg', e.message, true); });
  }

  function cargarActividades() {
    var persona = $('persona').value;
    return ocupado(pedir('registro.ashx?accion=actividades&' + qPeriodo(persona ? '&persona=' + persona : ''))).then(function (d) {
      cuerpoTabla('actividades', d.actividades, function (f) {
        var propia = sesion.persona && f.PersonaId === sesion.persona.id;
        return td(f.Nombre) + td(fecha(f.Fecha)) + td(f.Inicio ? f.Inicio + '–' + f.Fin : '') +
          td(f.Codigo + ' · ' + f.Actividad + (f.Agente ? ' (' + f.Agente + ')' : '')) + td(f.Cantidad, 1) +
          td([f.EvidenciaFolio, f.IncidenteId ? f.IncidenteFuente + ' ' + f.IncidenteId : null, f.EvidenciaDetalle].filter(Boolean).join(' · ')) +
          td(validez(f)) + td(f.Comentario) +
          '<td>' + (propia && !f.Anulada ? '<button type="button" class="btn linea chico" data-anular="' + esc(f.ActividadId) + '">Anular</button>' : '') + '</td>';
      }, 'Sin actividades en el periodo.');
    }).catch(mostrarError);
  }

  function anularActividad(id) {
    var motivo = raiz.prompt ? raiz.prompt('Motivo para anular la actividad') : null;
    if (!motivo) return;
    ocupado(enviar('registro.ashx', { accion: 'anular', id: Number(id), motivo: motivo })).then(cargarActividades, function (e) { aviso('alta-msg', e.message, true); });
  }

  // ------------------------------------------------------- disponibilidad
  function cargarDisponibilidad() {
    return ocupado(pedir('registro.ashx?accion=disponibilidad&' + qPeriodo())).then(function (d) {
      cuerpoTabla('turnos', d.turnos, function (f) { return td(f.Nombre) + td(fecha(f.Fecha)) + td(f.InicioTurno) + td(f.FinTurno) + td(f.Minutos, 1); });
      cuerpoTabla('ausencias', d.ausencias, function (f) {
        return td(f.Nombre) + td(f.Tipo) + td(fechaHora(f.Inicio)) + td(fechaHora(f.Fin)) +
          td(f.Anulada ? 'Anulada: ' + (f.MotivoAnulacion || '') : f.Nota) +
          '<td>' + (f.Anulada ? '' : '<button type="button" class="btn linea chico" data-anular-ausencia="' + esc(f.AusenciaId) + '">Anular</button>') + '</td>';
      });
    }).catch(mostrarError);
  }

  function guardarTurno(ev) {
    ev.preventDefault();
    ocupado(enviar('registro.ashx', {
      accion: 'turno', persona: Number($('t-persona').value), desde: $('t-desde').value, hasta: $('t-hasta').value,
      dias: $('t-dias').value, inicio: $('t-inicio').value || null, fin: $('t-fin').value || null, motivo: $('t-motivo').value || null,
    })).then(function () { aviso('disp-msg', 'Turno guardado.'); cargarDisponibilidad(); }, function (e) { aviso('disp-msg', e.message, true); });
  }

  function guardarAusencia(ev) {
    ev.preventDefault();
    ocupado(enviar('registro.ashx', {
      accion: 'ausencia', persona: Number($('u-persona').value), tipo: $('u-tipo').value,
      inicio: $('u-inicio').value, fin: $('u-fin').value, nota: $('u-nota').value || null,
    })).then(function () { aviso('disp-msg', 'Ausencia guardada.'); cargarDisponibilidad(); }, function (e) { aviso('disp-msg', e.message, true); });
  }

  function anularAusencia(id) {
    var motivo = raiz.prompt ? raiz.prompt('Motivo para anular la ausencia') : null;
    if (!motivo) return;
    ocupado(enviar('registro.ashx', { accion: 'anularAusencia', id: Number(id), motivo: motivo }))
      .then(cargarDisponibilidad, function (e) { aviso('disp-msg', e.message, true); });
  }

  // ------------------------------------------------------------ auditoria
  function mesAuditoria() { return $('aud-mes').value ? $('aud-mes').value + '-01' : ''; }

  function cargarAuditoria(ev) {
    if (ev) ev.preventDefault();
    if (!mesAuditoria()) return;
    ocupado(pedir('registro.ashx?accion=auditoria&mes=' + encodeURIComponent(mesAuditoria()))).then(function (d) {
      cuerpoTabla('auditoria', d.muestra, function (f) {
        var propia = sesion.persona && f.PersonaId === sesion.persona.id;
        return td(f.Nombre) + td(fecha(f.Fecha)) + td(f.Codigo + ' · ' + f.Actividad) +
          td([f.EvidenciaFolio, f.IncidenteId ? f.IncidenteFuente + ' ' + f.IncidenteId : null, f.EvidenciaDetalle].filter(Boolean).join(' · ')) +
          td(f.Resultado ? (f.Resultado === 'CONFIRMADA' ? 'Confirmada' : 'No confirmada') + (f.Nota ? ': ' + f.Nota : '') : 'Pendiente') +
          '<td>' + (propia || f.Anulada ? '' :
            '<button type="button" class="btn linea chico" data-auditar="' + esc(f.AuditoriaId) + '" data-resultado="CONFIRMADA">Confirmar</button> ' +
            '<button type="button" class="btn linea chico" data-auditar="' + esc(f.AuditoriaId) + '" data-resultado="NO_CONFIRMADA">No confirmar</button>') + '</td>';
      }, 'Sin muestra para ese mes.');
    }).catch(function (e) { aviso('aud-msg', e.message, true); });
  }

  function auditar(id, resultado) {
    var nota = resultado === 'NO_CONFIRMADA' && raiz.prompt ? raiz.prompt('¿Qué no se pudo confirmar?') : null;
    ocupado(enviar('registro.ashx', { accion: 'revisarAuditoria', id: Number(id), resultado: resultado, nota: nota || null }))
      .then(function () { cargarAuditoria(); }, function (e) { aviso('aud-msg', e.message, true); });
  }

  function generarAuditoria() {
    if (!mesAuditoria()) return;
    ocupado(enviar('admin.ashx', { accion: 'generarAuditoria', mes: mesAuditoria() })).then(function (r) {
      aviso('aud-msg', 'Muestra generada' + (r && r.Seleccionadas != null ? ': ' + r.Seleccionadas + ' registros nuevos.' : '.'));
      cargarAuditoria();
    }, function (e) { aviso('aud-msg', e.message, true); });
  }

  // ------------------------------------------------------------- periodos
  function cargarPeriodos() {
    return ocupado(pedir('kpis.ashx?accion=periodos')).then(function (d) {
      cuerpoTabla('periodos', d.periodos, function (f) {
        return td(f.CorridaId) + td(fecha(f.Desde)) + td(fecha(f.Hasta)) + td(f.Oficial ? 'Sí' : 'Reemplazada') + td(f.Motivo) + td(f.CreadoPor) +
          '<td><button type="button" class="btn linea chico" data-corrida="' + esc(f.CorridaId) + '">Ver</button></td>';
      }, 'No hay periodos cerrados.');
    }).catch(mostrarError);
  }

  function verCorrida(id) {
    ocupado(pedir('kpis.ashx?accion=cerrado&corrida=' + encodeURIComponent(id) + '&fuente=' + encodeURIComponent($('fuente').value))).then(function (d) {
      var c = d.corrida;
      var caja = $('cerrado');
      caja.innerHTML = '<div class="prd-aviso prd-aviso-info">' + esc('Corrida ' + id + (c ? ' · ' + fecha(c.Desde) + ' a ' + fecha(c.Hasta) + (c.Oficial ? ' · oficial' : ' · reemplazada') : '') +
        '. Los valores son los guardados al cerrar; la preparación es la del catálogo actual.') + '</div><div></div>';
      pintarKpis(d, caja.lastChild);
    }).catch(mostrarError);
  }

  function cerrarPeriodo(ev) {
    ev.preventDefault();
    ocupado(enviar('kpis.ashx', { accion: 'cerrar', desde: $('c-desde').value, hasta: $('c-hasta').value, motivo: $('c-motivo').value }), 'Cerrando periodo…')
      .then(function (r) { aviso('cerrar-msg', 'Periodo cerrado (corrida ' + (r && r.CorridaId) + ').'); cargarPeriodos(); },
        function (e) { aviso('cerrar-msg', e.message, true); });
  }

  // ---------------------------------------------------------------- admin
  function vigente(filas, personaId) {
    return filas.filter(function (f) { return f.PersonaId === personaId && !f.VigenteHasta; });
  }

  function cargarAdmin() {
    return ocupado(Promise.all([pedir('admin.ashx?accion=padron'), pedir('admin.ashx?accion=estandares'), pedir('admin.ashx?accion=parametros')])).then(function (r) {
      var p = r[0];
      var nombres = {};
      p.personas.forEach(function (x) { nombres[x.PersonaId] = x.Nombre; });
      personas = p.personas.filter(function (x) { return x.Activo; }).map(function (x) { return { PersonaId: x.PersonaId, Nombre: x.Nombre }; });
      ponerSelectoresPersona();
      cuerpoTabla('padron', p.personas, function (x) {
        var rol = vigente(p.roles, x.PersonaId)[0];
        var eq = vigente(p.equipos, x.PersonaId)[0];
        return td(x.Nombre + (x.Activo ? '' : ' (inactiva)')) + td(x.Cuenta) + td(rol ? rolNegocioTexto(rol.Rol) + (rol.TiempoCompleto ? '' : ' (parcial)') : '') +
          td(eq && eq.SupervisorId ? nombres[eq.SupervisorId] : '') +
          td(vigente(p.alias, x.PersonaId).map(function (a) { return a.Tipo + ': ' + a.Valor; }).join(' · '));
      });
      cuerpoTabla('eventos', p.eventos, function (e) { return td(fechaHora(e.Utc)) + td(e.Actor) + td(e.Entidad + ' ' + e.Accion) + td(e.Detalle) + td(e.Motivo); });
      cuerpoTabla('estandares', r[1].estandares, function (e) {
        return td(e.CategoriaClave || 'Todas (por omisión)') + td(e.Minutos, 1) + td(e.Complejidad) + td(fecha(e.VigenteDesde)) + td(fecha(e.VigenteHasta)) + td(e.Motivo);
      });
      cuerpoTabla('parametros', r[2].parametros, function (e) {
        return td(e.Clave) + td(fecha(e.VigenteDesde)) + td(e.Valor == null ? 'sin valor' : e.Valor) + td(e.Validado ? 'Sí' : 'No') + td(e.Descripcion) + td(e.Motivo);
      });
      var claves = $('adm-clave');
      if (!claves.length) {
        r[2].parametros.map(function (e) { return e.Clave; }).filter(function (c, i, a) { return a.indexOf(c) === i; }).forEach(function (c) {
          var o = document.createElement('option'); o.value = c; o.textContent = c; claves.appendChild(o);
        });
      }
    }).catch(mostrarError);
  }

  function alCambiarAccionAdmin() {
    var accion = $('adm-accion').value;
    Array.prototype.forEach.call(document.querySelectorAll('#' + PREFIJO + 'adm [data-para]'), function (n) {
      n.hidden = n.getAttribute('data-para').split(' ').indexOf(accion) < 0;
    });
  }

  function guardarAdmin(ev) {
    ev.preventDefault();
    var accion = $('adm-accion').value;
    var c = { accion: accion, motivo: $('adm-motivo').value, desde: $('adm-desde').value || null };
    var persona = Number($('adm-persona').value) || null;
    switch (accion) {
      case 'persona': c.cuenta = $('adm-cuenta').value; c.nombre = $('adm-nombre').value; c.activo = true; break;
      case 'alias': c.persona = persona; c.tipo = $('adm-tipo').value; c.valor = $('adm-valor').value; break;
      case 'rol': c.persona = persona; c.rol = $('adm-rol').value || null; c.tiempoCompleto = true; break;
      case 'equipo': c.persona = persona; c.supervisor = Number($('adm-supervisor').value) || null; break;
      case 'estandar': c.categoria = $('adm-categoria').value || null; c.minutos = Number($('adm-minutos').value); c.complejidad = $('adm-complejidad').value || null; break;
      case 'parametro': c.clave = $('adm-clave').value; c.valor = $('adm-pvalor').value || null; c.validado = $('adm-validado').checked; break;
    }
    ocupado(enviar('admin.ashx', c)).then(function () { aviso('adm-msg', 'Guardado.'); cargarAdmin(); }, function (e) { aviso('adm-msg', e.message, true); });
  }

  // ------------------------------------------------------------ comunes
  function ponerSelectoresPersona() {
    Array.prototype.forEach.call(document.querySelectorAll('#tab-productividad .prd-sel-persona, .prd-sel-persona'), function (sel) {
      var previo = sel.value;
      sel.innerHTML = '';
      var vacio = sel.getAttribute('data-vacio');
      if (vacio) { var v = document.createElement('option'); v.value = ''; v.textContent = vacio; sel.appendChild(v); }
      personas.forEach(function (p) {
        var o = document.createElement('option'); o.value = p.PersonaId; o.textContent = p.Nombre; sel.appendChild(o);
      });
      sel.value = previo;
    });
    var filtro = $('persona');
    filtro.length = 1;
    personas.forEach(function (p) { var o = document.createElement('option'); o.value = p.PersonaId; o.textContent = p.Nombre; filtro.appendChild(o); });
    $('campo-persona').hidden = !personas.length;
    var ag = $('a-agente');
    ag.length = 1;
    personas.forEach(function (p) { var o = document.createElement('option'); o.value = p.PersonaId; o.textContent = p.Nombre; ag.appendChild(o); });
  }

  function mostrarError(err) {
    $('error-msg').textContent = err && err.message ? err.message : String(err);
    $('error').hidden = false;
  }

  var cargadas = {};
  function mostrarSeccion(nombre) {
    Array.prototype.forEach.call(document.querySelectorAll('[data-seccion]'), function (b) { b.classList.toggle('activo', b.getAttribute('data-seccion') === nombre); });
    ['kpis', 'registro', 'disponibilidad', 'auditoria', 'periodos', 'admin'].forEach(function (s) { $('sec-' + s).hidden = s !== nombre; });
    if (nombre === 'registro') cargarActividades();
    if (nombre === 'disponibilidad') cargarDisponibilidad();
    if (nombre === 'periodos' && !cargadas.periodos) { cargadas.periodos = true; cargarPeriodos(); }
    if (nombre === 'admin' && !cargadas.admin) { cargadas.admin = true; cargarAdmin(); }
  }

  function permitir(rol) {
    Array.prototype.forEach.call(document.querySelectorAll('[data-roles]'), function (n) {
      n.hidden = n.getAttribute('data-roles').split(',').indexOf(rol) < 0;
    });
  }

  function conectar() {
    $('filtros').addEventListener('submit', function (ev) { ev.preventDefault(); consultar(); });
    $('secciones').addEventListener('click', function (ev) {
      var b = ev.target.closest && ev.target.closest('[data-seccion]');
      if (b) mostrarSeccion(b.getAttribute('data-seccion'));
    });
    $('a-codigo').addEventListener('change', alCambiarActividad);
    $('alta').addEventListener('submit', guardarActividad);
    $('alta').addEventListener('input', function (ev) { if (ev.target.id !== PREFIJO + 'a-codigo') tokenAlta = null; });
    $('actividades').addEventListener('click', function (ev) {
      var b = ev.target.closest && ev.target.closest('[data-anular]');
      if (b) anularActividad(b.getAttribute('data-anular'));
    });
    $('turno').addEventListener('submit', guardarTurno);
    $('ausencia').addEventListener('submit', guardarAusencia);
    $('ausencias').addEventListener('click', function (ev) {
      var b = ev.target.closest && ev.target.closest('[data-anular-ausencia]');
      if (b) anularAusencia(b.getAttribute('data-anular-ausencia'));
    });
    $('aud-form').addEventListener('submit', cargarAuditoria);
    $('aud-generar').addEventListener('click', generarAuditoria);
    $('auditoria').addEventListener('click', function (ev) {
      var b = ev.target.closest && ev.target.closest('[data-auditar]');
      if (b) auditar(b.getAttribute('data-auditar'), b.getAttribute('data-resultado'));
    });
    $('cerrar').addEventListener('submit', cerrarPeriodo);
    $('periodos').addEventListener('click', function (ev) {
      var b = ev.target.closest && ev.target.closest('[data-corrida]');
      if (b) verCorrida(b.getAttribute('data-corrida'));
    });
    $('adm-accion').addEventListener('change', alCambiarAccionAdmin);
    $('adm').addEventListener('submit', guardarAdmin);
    alCambiarAccionAdmin();
  }

  var arrancado = false;
  function arrancar() {
    if (arrancado || !$('areas')) return;
    arrancado = true;
    conectar();
    estado('Cargando…');
    pedir('sesion.ashx').then(function (s) {
      estado('');
      sesion = s;
      if (!s || !s.rol) {
        mostrarError(new Error('Tu cuenta no tiene un rol en Productividad. Pídelo al administrador del módulo.'));
        return;
      }
      catalogo = s.kpis || [];
      (s.actividades || []).forEach(function (a) { porCodigo[a.Codigo] = a; });
      personas = s.equipo || [];
      $('quien').textContent = rolTexto(s.rol) + (s.persona ? ' · ' + s.persona.nombre + (s.persona.rolNegocio ? ' (' + rolNegocioTexto(s.persona.rolNegocio) + ')' : '') : ' · sin persona en el padrón');
      $('secciones').hidden = false;
      permitir(s.rol);
      ponerSelectoresPersona();
      ponerActividadesAlta();
      var p = periodoPorOmision(s.hoy);
      $('desde').value = p.desde; $('hasta').value = p.hasta;
      $('c-desde').value = p.desde; $('c-hasta').value = p.hasta;
      $('a-fecha').value = s.hoy;
      $('a-fecha').max = s.hoy;
      $('aud-mes').value = p.desde.slice(0, 7);
      consultar();
    }, function (err) {
      estado('');
      mostrarError(err.estado === 404 ? new Error('El módulo no está habilitado en este servidor.') : err);
    });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', arrancar);
  else arrancar();

  raiz.TableroProductividadModulo = { redimensionar: function () {} };
})(typeof window !== 'undefined' ? window : globalThis);
