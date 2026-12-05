<%@ WebHandler Language="C#" Class="IncidentesRoles" %>

// incidentes_roles.ashx - roles del modulo Gestion de incidentes. Solo ADMIN
// del modulo (inc.UsuarioRol); ADM de Iniciativas no basta.
//
//   GET                  -> { roles: [ { IdUsuarioRol, Usuario, Nombre, Rol,
//                                        VeRestringidos, Activo, Motivo, ..., Version } ] }
//   POST ?accion=alta    usuario (DOMINIO\cuenta), rol, [ve_restringidos 1], [nombre], motivo
//                        -> { idUsuarioRol, version }
//   POST ?accion=cambiar id, rol, ve_restringidos, activo, motivo, version -> { version }
//
// Nadie cambia su propia cuenta (403): asi nadie se da acceso a los
// restringidos ni se quita el ultimo ADMIN. El primer ADMIN no se crea aqui:
// lo inicializa un DBA (inc.usp_UsuarioRol_Inicializar, sql/51).

using System.Collections.Generic;
using System.Web;

public class IncidentesRoles : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoIncidentes.Exigir(context, AccionIncidentes.AdministrarRoles)) return;
        IncidentesHttp.Responder(context, "incidentes_roles.ashx", delegate
        {
            var req = context.Request;
            var actor = AccesoIncidentes.Identidad(context).Original;
            if (req.HttpMethod == "GET")
                return new Dictionary<string, object> { { "roles", IncidentesQueries.Roles(actor) } };
            if (req.HttpMethod != "POST") throw new IncidentesError(405, "MetodoNoPermitido", "Solo GET y POST.");

            var f = req.Form;
            var motivo = IncidentesContrato.Texto(f["motivo"], IncidentesContrato.MaxMotivo, "motivo", true);
            switch (req.QueryString["accion"])
            {
                case "alta":
                    return IncidentesAlmacen.RolAlta(actor,
                        IncidentesContrato.Cuenta(f["usuario"]),
                        IncidentesContrato.Rol(f["rol"]),
                        IncidentesContrato.Bandera(f["ve_restringidos"]),
                        IncidentesContrato.Texto(f["nombre"], IncidentesContrato.MaxNombre, "nombre", false),
                        motivo);
                case "cambiar":
                    var nueva = IncidentesAlmacen.RolCambiar(actor,
                        IncidentesContrato.Id(f["id"]),
                        IncidentesContrato.Rol(f["rol"]),
                        IncidentesContrato.Bandera(f["ve_restringidos"]),
                        IncidentesContrato.Bandera(f["activo"]),
                        motivo,
                        IncidentesContrato.VersionDe(f["version"]));
                    return new Dictionary<string, object> { { "version", nueva } };
                default:
                    throw IncidentesError.Invalida("Accion no valida.");
            }
        });
    }

    public bool IsReusable { get { return false; } }
}
