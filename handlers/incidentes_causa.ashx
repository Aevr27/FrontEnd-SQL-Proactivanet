<%@ WebHandler Language="C#" Class="IncidentesCausaHandler" %>

// incidentes_causa.ashx - seccion "Causa raiz y atribucion" de un incidente
// (inc.usp_Causa_*; reporte de afectaciones al eHUB).
//
//   GET  ?origen=SITIO|EXCEL&id=<id>
//        -> { causa: {..., PuedeEditar, Aplica, Version}, cambios: [...] }
//        Cualquier rol que vea el registro (la base aplica las reglas del
//        detalle). 404 si no existe o no se ve.
//   POST ?accion=guardar   (solo Incident managers: COORDINADOR, ADMIN)
//        origen, id, version (16 hex; vacia en la primera captura),
//        cambios = JSON {CAMPO: valor} solo con lo cambiado -> { version }
//
// Errores: 400 invalido (y registro de supervisor), 403, 404, 409
// (Desactualizado, SinCambios), 405, 501 (base sin inc.usp_Causa_*: la pagina oculta
// la seccion), 500.

using System.Collections.Generic;
using System.Web;

public class IncidentesCausaHandler : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        var guardar = context.Request.QueryString["accion"] == "guardar";
        // Capturar es de los Incident managers, como editar el Excel (sql/69).
        if (!AccesoIncidentes.Exigir(context, guardar ? AccionIncidentes.EditarHistorico : AccionIncidentes.Ver)) return;
        IncidentesHttp.Responder(context, "incidentes_causa.ashx", delegate
        {
            var actor = AccesoIncidentes.Identidad(context).Original;
            string origen;
            if (!guardar)
            {
                if (context.Request.HttpMethod != "GET") throw new IncidentesError(405, "MetodoNoPermitido", "Esta consulta solo acepta GET.");
                var q = context.Request.QueryString;
                if (!IncidentesContrato.Origen(q["origen"], out origen)) throw IncidentesError.Invalida("Falta el origen del registro.");
                return IncidentesCausa.Detalle(actor, origen, IncidentesContrato.Id(q["id"]));
            }
            if (context.Request.HttpMethod != "POST") throw new IncidentesError(405, "MetodoNoPermitido", "Esta acción solo acepta envíos del formulario (POST).");
            var f = context.Request.Form;
            if (!IncidentesContrato.Origen(f["origen"], out origen)) throw IncidentesError.Invalida("Falta el origen del registro.");
            var id = IncidentesContrato.Id(f["id"]);
            var version = IncidentesCausa.VersionOpcional(f["version"]);
            var nueva = IncidentesCausa.Guardar(actor, origen, id, version, IncidentesCausa.Cambios(f["cambios"]));
            return new Dictionary<string, object> { { "version", nueva } };
        });
    }

    public bool IsReusable { get { return false; } }
}
