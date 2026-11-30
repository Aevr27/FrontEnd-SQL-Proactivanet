/* =========================================================================
   version-sitio.js — la version desplegada en la cabecera de Admin.

   Solo pinta lo que responde handlers/admin_version.ashx (que lee el
   version.json generado por tools/Empaquetar-Sitio.ps1). Aqui no hay ningun
   numero de version: si la respuesta no trae los tres datos, el texto es
   "Versión no identificada".
   ========================================================================= */

'use strict';

var VersionSitio = (function () {
  var NO_IDENTIFICADA = 'Versión no identificada';

  // json = respuesta del handler (o null). Devuelve el texto a mostrar.
  function texto(json) {
    if (!json || json.identificada !== true ||
        typeof json.version !== 'string' || typeof json.commit !== 'string' ||
        typeof json.fecha_compilacion !== 'string') {
      return NO_IDENTIFICADA;
    }
    // "2026-11-30T16:20:05Z" -> "2026-11-30 16:20 UTC": la hora del
    // empaquetado tal cual, sin convertir a la zona del navegador.
    var f = json.fecha_compilacion.replace('T', ' ').replace(/:\d\dZ$/, ' UTC');
    return 'Versión ' + json.version + ' · commit ' + json.commit + ' · paquete ' + f;
  }

  function montar(nodo, pedir) {
    if (!nodo) return Promise.resolve();
    pedir = pedir || fetch;
    return Promise.resolve()
      .then(function () { return pedir('../handlers/admin_version.ashx', { method: 'GET' }); })
      .then(function (r) { return r && r.ok ? r.json() : null; })
      .catch(function () { return null; })
      .then(function (json) { nodo.textContent = texto(json); });
  }

  return { texto: texto, montar: montar, NO_IDENTIFICADA: NO_IDENTIFICADA };
})();

if (typeof document !== 'undefined') {
  VersionSitio.montar(document.getElementById('versionSitio'));
}
if (typeof module !== 'undefined') module.exports = VersionSitio;
