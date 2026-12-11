<%@ WebHandler Language="C#" Class="IncidentesDetalle" %>

// incidentes_detalle.ashx - un incidente con sus afectados, participantes y
// linea de tiempo.
//
//   GET ?id=<IdIncidente>
//   -> { incidente: { ..., Version, PuedeEditar, PuedeAsignar, campos del Excel },
//        afectados, participantes, eventos, bitacora: {...} | null }
//   bitacora: solo para el equipo (COORDINADOR / ADMIN). La base ya no la
//   manda a los demas (sql/59); aqui se quita igual si el rol del request no
//   es equipo, para que un rol cambiado a media peticion no la exponga.
//   404 si no existe O si quien pregunta no lo puede ver (restringido): la
//   respuesta es la misma para no confirmar que existe.

using System.Web;

public class IncidentesDetalle : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoIncidentes.Exigir(context, AccionIncidentes.Ver)) return;
        IncidentesHttp.Responder(context, "incidentes_detalle.ashx", delegate
        {
            if (context.Request.HttpMethod != "GET") throw new IncidentesError(405, "MetodoNoPermitido", "Esta consulta solo acepta GET.");
            var id = IncidentesContrato.Id(context.Request.QueryString["id"]);
            var d = IncidentesQueries.Detalle(AccesoIncidentes.Identidad(context).Original, id);
            if (d == null) throw new IncidentesError(404, "NoEncontrado", "El incidente no existe.");
            if (!PermisosIncidentes.Puede(AccesoIncidentes.Rol(context).Rol, AccionIncidentes.VerBitacoraHistorica)) d["bitacora"] = null;
            return d;
        });
    }

    public bool IsReusable { get { return false; } }
}
