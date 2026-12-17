<%@ WebHandler Language="C#" Class="IncidentesGuardar" %>

// incidentes_guardar.ashx - escrituras de la fase 1 (sql/51).
//
//   POST ?accion=crear       (SUPERVISOR, COORDINADOR, ADMIN; bitacora solo el equipo)
//        token, titulo, severidad, categoria, [descripcion], [impacto],
//        [inicio_impacto aaaa-mm-ddThh:mm, hora de Mexico], [restringido 1],
//        [afectados = JSON [{tipo, clave, descripcion}]],
//        [causa_modo_autonomo = Categoria de crit.Causa; sql/76]
//        -> { idIncidente, version, nuevo }  (nuevo false = reintento del mismo token)
//   POST ?accion=actualizar  (RESPONDEDOR en lo suyo, SUPERVISOR en registros de
//        supervisor, COORDINADOR, ADMIN; lo de por fila lo decide la base)
//        id, version, titulo, [descripcion], [impacto]  -> { version }
//   POST ?accion=asignar     (COORDINADOR, ADMIN)
//        id, version, usuario (DOMINIO\cuenta), rol (RESPONSABLE|APOYO) -> { version }
//   POST ?accion=editar      (sql/69; mismos roles que actualizar, la base decide
//        por fila: COORDINADOR y ADMIN todos)
//        id, version, cambios = JSON {CAMPO: valor} solo con lo cambiado -> { version }
//   POST ?accion=editar_historico  (COORDINADOR, ADMIN) registro del Excel
//        id, version (64 hex), cambios = JSON -> { version }
//   POST ?accion=notificar   (COORDINADOR, ADMIN; quitar la marca solo ADMIN)
//        origen SITIO|EXCEL, id, notificado 1|0 -> { notificado }
//
// La accion viaja en el query string para decidir el permiso ANTES de leer
// el formulario. Quien firma es la identidad de IIS, nunca un campo.
// Errores: 400 invalido, 403, 404, 409 (Desactualizado, Duplicado,
// SinCambios, IncidenteCerrado, CargaExcelAbierta solo sin sql/71), 405,
// 501 (base sin sql/69), 500.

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
            case "editar": permiso = AccionIncidentes.Actualizar; break;
            case "editar_historico": permiso = AccionIncidentes.EditarHistorico; break;
            case "notificar": permiso = AccionIncidentes.Notificar; break;
            default: permiso = AccionIncidentes.Ver; accion = null; break;
        }
        if (!AccesoIncidentes.Exigir(context, permiso)) return;

        IncidentesHttp.Responder(context, "incidentes_guardar.ashx", delegate
        {
            if (context.Request.HttpMethod != "POST") throw new IncidentesError(405, "MetodoNoPermitido", "Esta acción solo acepta envíos del formulario (POST).");
            if (accion == null) throw IncidentesError.Invalida("Acción no válida.");
            var f = context.Request.Form;
            var actor = AccesoIncidentes.Identidad(context).Original;

            if (accion == "crear")
            {
                var s = IncidentesContrato.Crear(delegate (string campo) { return f[campo]; });
                // La base tambien lo rechaza (51655); aqui, antes de abrir conexion.
                if ((s.BitacoraEstado != null || s.BitacoraObservaciones != null || s.Notificado != null || s.ReporteDireccion != null)
                    && !PermisosIncidentes.Puede(AccesoIncidentes.Rol(context).Rol, AccionIncidentes.VerBitacoraHistorica))
                    throw new IncidentesError(403, "SinPermiso", "La bitácora y sus observaciones son solo del equipo de Incidentes.");
                var r = IncidentesAlmacen.Crear(actor, s);
                return new Dictionary<string, object>
                {
                    { "idIncidente", r.IdIncidente }, { "version", r.Version }, { "nuevo", r.Nuevo },
                };
            }

            var id = IncidentesContrato.Id(f["id"]);
            if (accion == "notificar")
            {
                string origen;
                if (!IncidentesContrato.Origen(f["origen"], out origen)) throw IncidentesError.Invalida("Falta el origen del registro.");
                var marca = IncidentesContrato.Bandera(f["notificado"]);
                IncidentesAlmacen.Notificar(actor, origen, id, marca);
                return new Dictionary<string, object> { { "notificado", marca } };
            }
            if (accion == "editar_historico")
                return new Dictionary<string, object> { { "version", IncidentesAlmacen.EditarHistorico(actor, id,
                    IncidentesContrato.VersionHistoricoDe(f["version"]), IncidentesContrato.CambiosHistorico(f["cambios"])) } };
            var version = IncidentesContrato.VersionDe(f["version"]);
            string nueva;
            if (accion == "editar")
                nueva = IncidentesAlmacen.Editar(actor, id, version, IncidentesContrato.CambiosIncidente(f["cambios"]));
            else if (accion == "actualizar")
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
