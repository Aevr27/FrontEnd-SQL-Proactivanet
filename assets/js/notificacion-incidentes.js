/* =========================================================================
   assets/js/notificacion-incidentes.js - Texto de las notificaciones de
   incidentes para el grupo de Teams, y su copia al portapapeles.

   No sabe de donde salen los datos: incidentes/incidentes.js los arma del
   detalle (datosNotificacion) y pinta el dialogo. Un formato nuevo es una
   entrada mas en PLANTILLAS.

   El tipo de notificacion pone el titulo; la severidad, solo el indicador.
   Son independientes: cambiar de tipo no toca la severidad.
   Lo prueba tools/tests/NotificacionIncidentesSmoke.js.
   ========================================================================= */
(function (raiz) {
  'use strict';

  var SIN_DATO = '--';
  var SIN_AVANCES = '• Sin avances registrados.';

  // Codigos de inc.CatSeveridad (sql/51).
  var SEVERIDADES = {
    SEV1: { nombre: 'Crítica', indicador: '🚨' },
    SEV2: { nombre: 'Alta', indicador: '🔴' },
    SEV3: { nombre: 'Media', indicador: '🟡' },
    SEV4: { nombre: 'Baja', indicador: '🟢' },
  };

  // bloque: el valor va en sus propias lineas, separado por renglones vacios.
  var CAMPOS = {
    aplicacion: { etiqueta: 'Aplicación/Servicio' },
    ticket: { etiqueta: 'Ticket' },
    lugar: { etiqueta: 'Suc/Cedis/City' },
    notifico: { etiqueta: 'Notificado por' },
    inicio: { etiqueta: 'Hora Inicio de Incidente' },
    fin: { etiqueta: 'Hora Fin de Incidente' },
    descripcion: { etiqueta: 'Descripción' },
    impacto: { etiqueta: 'Impacto', bloque: true },
    avances: { etiqueta: 'Avances', bloque: true },
    estatus: { etiqueta: 'Hora de estatus' },
    proximo: { etiqueta: 'Hora de próximo estatus' },
  };

  var BREVE = ['aplicacion', 'ticket', 'lugar', 'notifico', 'descripcion', 'avances', 'estatus', 'proximo'];
  var COMPLETA = ['aplicacion', 'ticket', 'lugar', 'notifico', 'inicio', 'fin', 'descripcion', 'impacto', 'avances', 'estatus', 'proximo'];

  // opcionales: sin dato no salen; los demas salen con "--".
  // proximo: el tablero no guarda ese dato; es el valor inicial, editable.
  var PLANTILLAS = {
    INICIO: { nombre: 'Inicio', titulo: 'NOTIFICACION DE INICIO DE INCIDENTE', campos: BREVE, opcionales: [], proximo: '30 min' },
    SEGUIMIENTO: { nombre: 'Seguimiento', titulo: 'NOTIFICACION DE SEGUIMIENTO DE INCIDENTE', campos: COMPLETA, opcionales: ['fin', 'impacto'], proximo: '30 min' },
    FIN: { nombre: 'Fin', titulo: 'NOTIFICACION DE FIN DE INCIDENTE', campos: COMPLETA, opcionales: ['impacto'], proximo: 'Último Estatus' },
    INFORMATIVO: { nombre: 'Informativo', titulo: 'INFORMATIVO', campos: BREVE, opcionales: [], proximo: SIN_DATO, indicador: 'ℹ️' },
  };

  var CLAVE_DE = {};
  Object.keys(CAMPOS).forEach(function (k) { CLAVE_DE[CAMPOS[k].etiqueta.toLowerCase()] = k; });

  function tiene(o, k) { return Object.prototype.hasOwnProperty.call(o || {}, k); }

  // Un codigo desconocido no recibe indicador: inventarlo diria una severidad falsa.
  function severidad(codigo) { return tiene(SEVERIDADES, codigo) ? SEVERIDADES[codigo] : null; }

  function tituloDe(tipo, codigoSeveridad) {
    var p = PLANTILLAS[tipo], s = severidad(codigoSeveridad);
    var indicador = p.indicador || (s ? s.indicador : '');
    return (indicador ? indicador + ' ' : '') + p.titulo;
  }

  function valorBase(tipo, datos, clave) {
    if (clave === 'proximo') return PLANTILLAS[tipo].proximo;
    var v = (datos.valores || {})[clave];
    if (clave === 'avances') return (v || []).map(function (a) { return '• ' + a; }).join('\n') || SIN_AVANCES;
    return String(v == null ? '' : v).trim();
  }

  // cambios: lo que la persona edito, { clave: texto | null = seccion quitada }.
  // El titulo editado solo vale para el tipo en que se edito.
  function generar(tipo, datos, cambios) {
    var p = PLANTILLAS[tipo];
    var titulo = tiene(cambios, 'titulo') && cambios.titulo.tipo === tipo ? cambios.titulo.texto : tituloDe(tipo, datos.severidad);
    var lineas = [titulo, ''];
    p.campos.forEach(function (k) {
      var v = tiene(cambios, k) ? cambios[k] : valorBase(tipo, datos, k);
      if (v === null || (v === '' && !tiene(cambios, k) && p.opcionales.indexOf(k) >= 0)) return;
      if (v === '' && !tiene(cambios, k)) v = SIN_DATO;
      if (!CAMPOS[k].bloque) { lineas.push((CAMPOS[k].etiqueta + ': ' + v).trim()); return; }
      if (lineas[lineas.length - 1] !== '') lineas.push('');
      lineas.push(CAMPOS[k].etiqueta + ':', '', v, '');
    });
    return lineas.join('\n').trim();
  }

  // Clave del campo que abre esta linea ("Ticket: ..."), o null.
  function claveDeLinea(linea) {
    var n = linea.indexOf(':');
    return (n > 0 && CLAVE_DE[linea.slice(0, n).trim().toLowerCase()]) || null;
  }

  // Texto (quiza editado) -> { titulo, clave: valor }. Lo escrito entre dos
  // campos se queda con el de arriba, asi no se pierde al cambiar de tipo.
  function leer(texto) {
    var salida = { titulo: [] }, actual = 'titulo';
    String(texto || '').split('\n').forEach(function (linea) {
      var k = claveDeLinea(linea);
      if (k && !tiene(salida, k)) {
        actual = k;
        salida[k] = [linea.slice(linea.indexOf(':') + 1)];
      } else salida[actual].push(linea);
    });
    Object.keys(salida).forEach(function (k) { salida[k] = salida[k].join('\n').trim(); });
    return salida;
  }

  // Lo editado a mano en `texto`, sumado a lo editado antes en otros tipos.
  function cambiosDe(tipo, datos, previos, texto) {
    var base = leer(generar(tipo, datos, {})), ahora = leer(texto), salida = {};
    Object.keys(previos || {}).forEach(function (k) { salida[k] = previos[k]; });
    if (ahora.titulo === base.titulo) delete salida.titulo;
    else salida.titulo = { tipo: tipo, texto: ahora.titulo };
    Object.keys(CAMPOS).forEach(function (k) {
      if (tiene(ahora, k)) {
        if (ahora[k] !== base[k]) salida[k] = ahora[k];
        else if (PLANTILLAS[tipo].campos.indexOf(k) >= 0) delete salida[k];
      } else if (tiene(base, k) || (PLANTILLAS[tipo].campos.indexOf(k) >= 0 && salida[k])) salida[k] = null;
    });
    return salida;
  }

  // El incidente cambio en la base: manda lo registrado. De lo escrito a mano
  // solo siguen los avances (con los registrados despues al final) y el
  // impacto si el registrado es el mismo.
  function cambiosVigentes(cambios, antes, ahora) {
    var salida = {}, va = antes.valores || {}, vn = ahora.valores || {};
    if (tiene(cambios, 'impacto') && (va.impacto || '') === (vn.impacto || '')) salida.impacto = cambios.impacto;
    if (tiene(cambios, 'avances') && cambios.avances !== null) {
      var nuevos = (vn.avances || []).filter(function (a) {
        return (va.avances || []).indexOf(a) < 0 && cambios.avances.indexOf(a) < 0;
      }).map(function (a) { return '• ' + a; });
      salida.avances = [cambios.avances].concat(nuevos).join('\n').trim();
    }
    return salida;
  }

  function llevaImpacto(texto) { return tiene(leer(texto), 'impacto'); }

  // Pone o quita la seccion sin tocar el resto del texto.
  function conImpacto(texto, incluir, valor) {
    var lineas = String(texto || '').split('\n'), claves = lineas.map(claveDeLinea);
    var i = claves.indexOf('impacto');
    if (!incluir) {
      if (i < 0) return texto;
      var fin = i + 1;
      while (fin < lineas.length && !claves[fin]) fin++;
      lineas.splice(i, fin - i);
      return lineas.join('\n').trim();
    }
    if (i >= 0) return texto;
    var destino = claves.indexOf('avances');
    if (destino < 0) destino = claves.indexOf('estatus');
    if (destino < 0) destino = lineas.length;
    var seccion = [CAMPOS.impacto.etiqueta + ':', '', valor || '• ', ''];
    if (destino > 0 && lineas[destino - 1].trim() !== '') seccion.unshift('');
    Array.prototype.splice.apply(lineas, [destino, 0].concat(seccion));
    return lineas.join('\n').trim();
  }

  // ------------------------------------------------------------ portapapeles
  var ENTIDADES = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
  function esc(v) {
    return String(v).replace(/[&<>"']/g, function (c) { return ENTIDADES[c]; })
      .replace(/^ /, '&nbsp;').replace(/ {2}/g, ' &nbsp;');
  }

  // El mismo texto con titulo y etiquetas en negritas. Un solo bloque con <br>
  // y las viñetas como caracter: con <p> o <ul> el editor que recibe pone sus
  // propios espacios y ya no se veria como la vista previa.
  function aHtml(texto) {
    var conTitulo = false;
    return '<div>' + String(texto || '').split('\n').map(function (linea) {
      if (!linea.trim()) return '';
      if (!conTitulo) { conTitulo = true; return '<strong>' + esc(linea) + '</strong>'; }
      var n = claveDeLinea(linea) ? linea.indexOf(':') + 1 : 0;
      return n ? '<strong>' + esc(linea.slice(0, n)) + '</strong>' + esc(linea.slice(n)).replace(/^&nbsp;/, ' ') : esc(linea);
    }).join('<br>') + '</div>';
  }

  // execCommand esta obsoleto, pero es lo unico que hay en http con nombre de
  // host (contexto no seguro: navigator.clipboard no existe). El evento copy
  // permite poner los dos formatos; si no llega, se copia la seleccion.
  function copiarPorEvento(texto, area) {
    var conFormato = false, ok = false;
    var desde = area.selectionStart, hasta = area.selectionEnd, alto = area.scrollTop;
    function alCopiar(ev) {
      if (!ev.clipboardData) return;
      ev.clipboardData.setData('text/plain', texto);
      ev.clipboardData.setData('text/html', aHtml(texto));
      ev.preventDefault();
      ev.stopImmediatePropagation();
      conFormato = true;
    }
    document.addEventListener('copy', alCopiar, true);
    area.focus();
    area.select();
    try { ok = document.execCommand('copy'); } catch (e) { ok = false; }
    document.removeEventListener('copy', alCopiar, true);
    if (!ok) return null;   // queda seleccionado, listo para Ctrl+C
    area.setSelectionRange(desde, hasta);
    area.scrollTop = alto;
    return conFormato ? 'formato' : 'texto';
  }

  // Copia el contenido de `area` tal como esta. Promesa: 'formato' (texto y
  // HTML) o 'texto'; se rechaza si nada funciono.
  function copiar(area) {
    var texto = area.value, portapapeles = raiz.navigator && raiz.navigator.clipboard;
    function respaldo() {
      var r = copiarPorEvento(texto, area);
      if (r) return r;
      if (portapapeles && portapapeles.writeText) return portapapeles.writeText(texto).then(function () { return 'texto'; });
      throw new Error('El navegador no permitió copiar.');
    }
    if (!portapapeles || !portapapeles.write || !raiz.ClipboardItem) {
      return new Promise(function (ok) { ok(respaldo()); });
    }
    return new Promise(function (ok) {
      ok(portapapeles.write([new raiz.ClipboardItem({
        'text/plain': new Blob([texto], { type: 'text/plain' }),
        'text/html': new Blob([aHtml(texto)], { type: 'text/html' }),
      })]));
    }).then(function () { return 'formato'; }, respaldo);
  }

  raiz.NotificacionIncidentes = {
    PLANTILLAS: PLANTILLAS, SEVERIDADES: SEVERIDADES, severidad: severidad, generar: generar, leer: leer,
    cambiosDe: cambiosDe, cambiosVigentes: cambiosVigentes, llevaImpacto: llevaImpacto, conImpacto: conImpacto,
    aHtml: aHtml, copiar: copiar,
  };
})(typeof window !== 'undefined' ? window : globalThis);
