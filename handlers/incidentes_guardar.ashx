<%@ WebHandler Language="C#" Class="IncidentesGuardar" %>

// incidentes_guardar.ashx - escrituras de la fase 1 (sql/51).
//
//   POST ?accion=crear       (SUPERVISOR, COORDINADOR, ADMIN; bitacora solo el equipo)
//        token, titulo, severidad, categoria, [descripcion], [impacto],
//        [inicio_impacto aaaa-mm-ddThh:mm, hora de Mexico], [restringido 1],
//        [afectados = JSON [{tipo, clave, descripcion}]]
//        -> { idIncidente, version, nuevo }  (nuevo false = reintento del mismo token)
//   POST ?accion=actualizar  (RESPONDEDOR en lo suyo, SUPERVISOR en registros de
//        supervisor, COORDINADOR, ADMIN; lo de por fila lo decide la base)
//        id, version, titulo, [descripcion], [impacto]  -> { version }
//   POST ?accion=asignar     (COORDINADOR, ADMIN)
//        id, version, usuario (DOMINIO\cuenta), rol (RESPONSABLE|APOYO) -> { version }
//
// La accion viaja en el query string para decidir el permiso ANTES de leer
// el formulario. Quien firma es la identidad de IIS, nunca un campo.
// Errores: 400 invalido, 403, 404, 409 (Desactualizado, Duplicado,
// SinCambios, IncidenteCerrado), 405, 500.

using System.Collections.Generic;
using System.Web;

public class IncidentesGuardar : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        var accion = context.Request.QueryString["accion"];
        AccionIncidentes permiso;
        switch (accion)
        {
            case "crear": permiso = AccionIncidentes.Crear; break;
            case "actualizar": permiso = AccionIncidentes.Actualizar; break;
            case "asignar": permiso = AccionIncidentes.Asignar; break;
            default: permiso = AccionIncidentes.Ver; accion = null; break;
        }
        if (!AccesoIncidentes.Exigir(context, permiso)) return;

        IncidentesHttp.Responder(context, "incidentes_guardar.ashx", delegate
        {
            if (context.Request.HttpMethod != "POST") throw new IncidentesError(405, "MetodoNoPermitido", "Solo POST.");
            if (accion == null) throw IncidentesError.Invalida("Accion no valida.");
            var f = context.Request.Form;
            var actor = AccesoIncidentes.Identidad(context).Original;

            if (accion == "crear")
            {
                var s = IncidentesContrato.Crear(delegate (string campo) { return f[campo]; });
                // La base tambien lo rechaza (51655); aqui, antes de abrir conexion.
                if ((s.BitacoraEstado != null || s.BitacoraObservaciones != null)
                    && !PermisosIncidentes.Puede(AccesoIncidentes.Rol(context).Rol, AccionIncidentes.VerBitacoraHistorica))
                    throw new IncidentesError(403, "SinPermiso", "La bitacora IM y sus observaciones son solo del equipo de Incidentes.");
                var r = IncidentesAlmacen.Crear(actor, s);
                return new Dictionary<string, object>
                {
                    { "idIncidente", r.IdIncidente }, { "version", r.Version }, { "nuevo", r.Nuevo },
                };
            }

            var id = IncidentesContrato.Id(f["id"]);
            var version = IncidentesContrato.VersionDe(f["version"]);
            string nueva;
            if (accion == "actualizar")
                nueva = IncidentesAlmacen.Actualizar(actor, id, version,
                    IncidentesContrato.Texto(f["titulo"], IncidentesContrato.MaxTitulo, "titulo", true),
                    IncidentesContrato.Texto(f["descripcion"], IncidentesContrato.MaxDescripcion, "descripcion", false),
                    IncidentesContrato.Texto(f["impacto"], IncidentesContrato.MaxImpacto, "impacto", false));
            else
                nueva = IncidentesAlmacen.Asignar(actor, id, version,
                    IncidentesContrato.Cuenta(f["usuario"]), IncidentesContrato.RolParticipante(f["rol"]));
            return new Dictionary<string, object> { { "version", nueva } };
        });
    }

    public bool IsReusable { get { return false; } }
}
