<%@ WebHandler Language="C#" Class="IncidentesRoles" %>

// incidentes_roles.ashx - roles del modulo Gestion de incidentes, guardados en
// el modelo central (adm.*, sql/53 y 54). Entra quien tiene ADMIN en el modulo
// (su rol de modulo o ADM global); la base revalida con @Actor.
//
//   GET                  -> { roles: [ { Usuario, Nombre, Rol, VeRestringidos,
//                                        Activo, AdmGlobal, Motivo, ..., Version } ] }
//   POST ?accion=alta    usuario (DOMINIO\cuenta), rol, [ve_restringidos 1], [nombre], motivo
//                        -> { version }
//   POST ?accion=cambiar usuario, rol, ve_restringidos, activo, motivo, version -> { version }
//
// Nadie cambia su propia cuenta (403): asi nadie se da acceso a los
// restringidos ni se quita el ultimo ADMIN. El primer administrador no se
// crea aqui: es un ADM global que inicializa un DBA
// (adm.usp_Autorizacion_Inicializar, sql/53).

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
            if (req.HttpMethod != "POST") throw new IncidentesError(405, "MetodoNoPermitido", "Esta acción solo acepta GET o POST.");

            var f = req.Form;
            var motivo = IncidentesContrato.Texto(f["motivo"], IncidentesContrato.MaxMotivo, "motivo", true);
            string nueva;
            switch (req.QueryString["accion"])
            {
                case "alta":
                    nueva = IncidentesAlmacen.RolGuardar(actor,
                        IncidentesContrato.Cuenta(f["usuario"]),
                        IncidentesContrato.Rol(f["rol"]),
                        IncidentesContrato.Bandera(f["ve_restringidos"]),
                        true,
                        IncidentesContrato.Texto(f["nombre"], IncidentesContrato.MaxNombre, "nombre", false),
                        motivo,
                        null);
                    break;
                case "cambiar":
                    nueva = IncidentesAlmacen.RolGuardar(actor,
                        IncidentesContrato.Cuenta(f["usuario"]),
                        IncidentesContrato.Rol(f["rol"]),
                        IncidentesContrato.Bandera(f["ve_restringidos"]),
                        IncidentesContrato.Bandera(f["activo"]),
                        null,
                        motivo,
                        IncidentesContrato.VersionDe(f["version"]));
                    break;
                default:
                    throw IncidentesError.Invalida("Accion no valida.");
            }
            return new Dictionary<string, object> { { "version", nueva } };
        });
    }

    public bool IsReusable { get { return false; } }
}
