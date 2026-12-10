/* =========================================================================
   admin/rca-problem.js - "¿Cuenta con RCA?" de un Problem (sql/66:
   dbo.Problem.RCA + RCA_Explicacion).

   Tres lugares lo capturan; los tres los revalida el servidor:
     - Aprobar una Nueva solicitud PRB (admin/solicitudes-nuevas.js, campos
       de campoHtml + leer + agregar).
     - Crear de Administracion (admin/iniciativa-admin.js, sus propios
       campos admRcaCuenta / admRcaExplicacion).
     - RcaDetalle: el detalle de una iniciativa ya creada (registro de
       Iniciativas), solo ADM, solo Problem no Cerrado.
       handlers/admin_iniciativas_rca.ashx: GET ?folio= / POST.

   El motivo es opcional y solo existe con "No": con "Sí" no viaja. Que el
   Problem este abierto, sea PRB y que quien escribe sea ADM lo decide el
   servidor con la fila bloqueada; aqui solo se evita ofrecer lo que se
   rechazaria.
   Se prueba en node: tools/tests/RcaProblemSmoke.js.
   ========================================================================= */
window.RcaProblem = (function () {
  'use strict';

  var URL = '../handlers/admin_iniciativas_rca.ashx';
  var MAXIMO_EXPLICACION = 2000;   // RcaProblem.MaximoExplicacion
  var C_CUENTA = 'rca_cuenta', C_EXPLICACION = 'rca_explicacion';

  function h(s) { return Escape.html(s === null || s === undefined ? '' : String(s)); }
  function esProblem(folio) { return /^PRB(\s|$)/i.test(String(folio || '').trim()); }
  function textoValor(v) { return v === 'Si' ? 'Sí' : v === 'No' ? 'No' : 'Sin registrar'; }

  // Selector + motivo (oculto hasta elegir "No"). valor / explicacion: lo
  // que ya tiene el Problem (editar) o nada (alta).
  function campoHtml(id, valor, explicacion) {
    var v = valor === 'Si' || valor === 'No' ? valor : '';
    function op(x, t) { return '<option value="' + x + '"' + (v === x ? ' selected' : '') + '>' + t + '</option>'; }
    return '<div class="campo" data-rca-campo="' + h(id) + '"><label for="' + h(id) + 'Cuenta">¿Cuenta con RCA?</label>' +
      '<select id="' + h(id) + 'Cuenta" data-rca-cuenta="' + h(id) + '">' + op('', 'Elige…') + op('Si', 'Sí') + op('No', 'No') + '</select></div>' +
      '<div class="campo ini-cambio-ancho" id="' + h(id) + 'Motivo"' + (v === 'No' ? '' : ' hidden') + '>' +
      '<label for="' + h(id) + 'Explicacion">Motivo por el cual no se recibió el RCA (opcional)</label>' +
      '<textarea id="' + h(id) + 'Explicacion" rows="2" maxlength="' + MAXIMO_EXPLICACION + '">' + (v === 'No' ? h(explicacion) : '') + '</textarea></div>';
  }

  // { valor: 'Si' | 'No' | '', explicacion, error }. Sin elegir = error:
  // donde se pide, es obligatorio elegir (el motivo nunca).
  function leer(doc, id) {
    var s = doc.getElementById(id + 'Cuenta');
    var t = doc.getElementById(id + 'Explicacion');
    var valor = s ? String(s.value || '') : '';
    var explicacion = valor === 'No' && t ? String(t.value || '').trim() : '';
    var error = valor !== 'Si' && valor !== 'No' ? 'Elige si cuenta con RCA (Sí o No).'
      : explicacion.length > MAXIMO_EXPLICACION ? 'El motivo no puede pasar de ' + MAXIMO_EXPLICACION + ' caracteres.' : null;
    return { valor: valor, explicacion: explicacion, error: error };
  }

  // Al FormData (o a una lista de pares [clave, valor]).
  function agregar(destino, captura) {
    if (!captura || !captura.valor) return destino;
    var pares = [[C_CUENTA, captura.valor]];
    if (captura.valor === 'No' && captura.explicacion) pares.push([C_EXPLICACION, captura.explicacion]);
    pares.forEach(function (p) { if (Array.isArray(destino)) destino.push(p); else destino.append(p[0], p[1]); });
    return destino;
  }

  // El motivo solo se ve con "No". Un solo listener para todo el documento:
  // los campos se pintan con innerHTML una y otra vez.
  function mostrarMotivo(doc, id) {
    var s = doc.getElementById(id + 'Cuenta');
    var m = doc.getElementById(id + 'Motivo');
    if (m) m.hidden = !(s && s.value === 'No');
  }
  if (typeof document !== 'undefined' && document.addEventListener) {
    document.addEventListener('change', function (e) {
      var id = e.target && e.target.getAttribute && e.target.getAttribute('data-rca-cuenta');
      if (id) mostrarMotivo(document, id);
    });
  }

  function leerRespuesta(r) {
    return r.json().catch(function () { return {}; }).then(function (j) { return { status: r.status, json: j || {} }; });
  }

  // Editor del detalle de iniciativas. mostrar(i, caja, permitido): pinta
  // solo si la pagina lo permite (ADM + rca_problem) y el folio es PRB;
  // lo demas lo dice el GET del servidor.
  class RcaDetalle {
    constructor(doc, pedir) {
      this.doc = doc;
      this.pedir = pedir || function (url, op) { return fetch(url, op); };
      this.folio = null;
      this.caja = null;
      this.ocupado = false;
    }

    mostrar(i, caja, permitido) {
      this.caja = caja || null;
      this.folio = i && i.folio ? String(i.folio) : null;
      if (!caja) return Promise.resolve(null);
      if (!permitido || !esProblem(this.folio)) {
        caja.hidden = true;
        caja.innerHTML = '';
        return Promise.resolve(null);
      }
      var self = this, folio = this.folio;
      caja.hidden = false;
      caja.innerHTML = '<section class="ini-det-sec"><h5>RCA</h5><p class="ini-nota">Cargando el RCA…</p></section>';
      return Promise.resolve().then(function () {
        return self.pedir(URL + '?folio=' + encodeURIComponent(folio), { credentials: 'same-origin' });
      }).then(leerRespuesta).then(function (r) {
        if (self.folio !== folio || self.caja !== caja) return null;   // ya se abrio otro
        if (r.status === 200 && r.json.disponible === false) { caja.hidden = true; caja.innerHTML = ''; return r; }
        caja.innerHTML = r.status === 200 ? self.html(r.json)
          : '<section class="ini-det-sec"><h5>RCA</h5><p class="ini-nota">' + h(r.json.error || ('No se pudo leer el RCA (respuesta ' + r.status + ').')) + '</p></section>';
        self.cablear(caja);
        return r;
      }, function () {
        if (self.folio !== folio) return null;
        caja.innerHTML = '<section class="ini-det-sec"><h5>RCA</h5><p class="ini-nota">No se pudo contactar al servidor para leer el RCA.</p></section>';
        return null;
      });
    }

    html(d) {
      var actual = '<p><strong>¿Cuenta con RCA?</strong> ' + h(textoValor(d.rca_valor)) +
        (d.rca && !d.rca_valor ? ' <span class="ini-sub">(guardado como «' + h(d.rca) + '»)</span>' : '') + '</p>' +
        (d.rca_valor === 'No' ? '<p><strong>Motivo:</strong> ' + (d.rca_explicacion ? h(d.rca_explicacion) : '—') + '</p>' : '');
      var editar = d.editable === true
        ? '<div class="ini-cambio-campos">' + campoHtml('regRcaEd', d.rca_valor, d.rca_explicacion) + '</div>' +
          '<div class="ini-cambio-pie"><button type="button" class="btn chico" data-rca-guardar>Guardar RCA</button></div>'
        : '<p class="ini-nota">' + h(d.motivo_no_editable || 'El RCA de esta iniciativa no se puede cambiar.') + '</p>';
      return '<section class="ini-det-sec"><h5>RCA</h5>' + actual + editar +
        '<div class="ini-cambio-msg" id="regRcaMsg" role="status" aria-live="polite"></div></section>';
    }

    cablear(caja) {
      var self = this;
      var b = caja.querySelector ? caja.querySelector('[data-rca-guardar]') : null;
      if (b) b.addEventListener('click', function () { self.guardar(); });
    }

    mensaje(clase, html) {
      var m = this.doc.getElementById('regRcaMsg');
      if (!m) return;
      m.className = 'ini-cambio-msg' + (clase ? ' ' + clase : '');
      m.innerHTML = html;
    }

    guardar() {
      if (this.ocupado || !this.folio) return Promise.resolve(null);
      var c = leer(this.doc, 'regRcaEd');
      if (c.error) { this.mensaje('error', h(c.error)); return Promise.resolve(null); }
      var self = this, folio = this.folio, caja = this.caja;
      var datos = new FormData();
      datos.append('folio', folio);
      agregar(datos, c);
      this.ocupado = true;
      this.mensaje('', '<span>Guardando el RCA…</span>');
      return Promise.resolve().then(function () {
        return self.pedir(URL, { method: 'POST', body: datos, credentials: 'same-origin' });
      }).then(leerRespuesta).then(function (r) {
        self.ocupado = false;
        if (self.folio !== folio) return r;
        var j = r.json;
        if (r.status === 200 && j.guardada === true) {
          caja.innerHTML = self.html(j);
          self.cablear(caja);
          self.mensaje('listo', j.cambio === false ? 'Sin cambios: ya tenía ese RCA.' : '<strong>RCA guardado.</strong>');
        } else {
          self.mensaje(j.guardada === null ? 'aviso' : 'error', h(j.error || ('No se guardó (respuesta ' + r.status + ').')));
        }
        return r;
      }, function () {
        self.ocupado = false;
        self.mensaje('aviso', 'No se pudo contactar al servidor: no se sabe si se guardó. Vuelve a abrir la iniciativa antes de reintentar.');
        return null;
      });
    }
  }

  return { URL: URL, MAXIMO_EXPLICACION: MAXIMO_EXPLICACION, C_CUENTA: C_CUENTA, C_EXPLICACION: C_EXPLICACION,
           esProblem: esProblem, campoHtml: campoHtml, leer: leer, agregar: agregar, mostrarMotivo: mostrarMotivo,
           textoValor: textoValor, RcaDetalle: RcaDetalle };
})();
