<%@ WebHandler Language="C#" Class="IncidentesSesion" %>

// incidentes_sesion.ashx - quien mira y que puede hacer en Gestion de incidentes.
//
//   GET -> { habilitado: true, usuario, rol: "LECTOR"|...|null, veRestringidos,
//            permisos: { ver, crear, actualizar, asignar, administrarRoles },
//            verificacion: "confirmada"|"incompleta" }
//
// La unica ruta del modulo que responde sin rol (ver AccesoIncidentes): el
// tablero la usa para decidir si muestra la entrada. Apagado = 404. Los
// permisos son solo para la interfaz: cada handler vuelve a decidir.

using System.Collections.Generic;
using System.Web;

public class IncidentesSesion : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoIncidentes.Exigir(context, null)) return;
        IncidentesHttp.Responder(context, "incidentes_sesion.ashx", delegate
        {
            if (context.Request.HttpMethod != "GET") throw new IncidentesError(405, "MetodoNoPermitido", "Esta consulta solo acepta GET.");
            var rol = AccesoIncidentes.Rol(context);
            return new Dictionary<string, object>
            {
                { "habilitado", true },
                { "usuario", AccesoIncidentes.Identidad(context).Original },
                { "rol", rol.Rol },
                { "veRestringidos", rol.VeRestringidos },
                { "permisos", PermisosIncidentes.Mapa(rol.Rol) },
                { "verificacion", AccesoIncidentes.VerificacionIncompleta(context) ? "incompleta" : "confirmada" },
            };
        });
    }

    public bool IsReusable { get { return false; } }
}
