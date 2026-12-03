/* =========================================================================
   aviso-teams-entrada.js — muestra en admin.html la seccion "Aviso de Teams"
   solo a un ADM.

   Pregunta al mismo handler de la prueba (GET, solo lee el estado: nada se
   envia). Ese handler y AdminAccesoModulo son la puerta real; aqui solo se
   evita que MOD, VIEWER o anonimo vean un enlace que les daria 403.
   ========================================================================= */

(function () {
  'use strict';

  function iniciar() {
    var seccion = document.getElementById('paSeccion');
    if (!seccion || typeof fetch !== 'function') { return; }
    fetch('../handlers/admin_prueba_aviso_teams.ashx', { credentials: 'same-origin', cache: 'no-store' })
      .then(function (r) { if (r.status === 200) { seccion.hidden = false; } })
      .catch(function () { /* sin respuesta: la seccion sigue oculta */ });
  }

  if (document.readyState === 'loading') { document.addEventListener('DOMContentLoaded', iniciar); }
  else { iniciar(); }
})();
