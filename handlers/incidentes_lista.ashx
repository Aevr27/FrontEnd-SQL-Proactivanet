<%@ WebHandler Language="C#" Class="IncidentesLista" %>

// incidentes_lista.ashx - lista de incidentes VISIBLES para quien pregunta.
//
//   GET ?severidad=SEV1,SEV2&estado=ABIERTO&categoria=RED&desde=aaaa-mm-dd&hasta=aaaa-mm-dd
//       [&registro=INCIDENTES|SUPERVISOR] (sql/63; por omision el equipo)
//       [&rutas=1] agrega categoriasRuta (hojas del catalogo de iniciativas) y
//       causasModoAutonomo (crit.Causa activas; null = base sin sql/76) con
//       causaEnEhub (true = base con sql/86)
//   -> { catalogos: { severidades, categorias },
//        incidentes: [ ... hasta 500, activos primero, por severidad ... ],
//        resumen: { Total, Activos, Criticos, Altos, Resueltos7, ResolucionMin,
//                   Resueltos30, Capturados: {...}, Excel: {...} | null } }
//   Filtro vacio = todos. Fechas = dias de Mexico sobre la fecha de registro.
//   El resumen es de todo lo visible de ese tipo de registro, sin filtros.
//   El Excel es del equipo: se suma solo a sus KPIs (IncidentesHistorico.
//   ConExcel; Excel null = base sin sql/58 o KPIs de supervisores).
//
// Rol: cualquiera del modulo (LECTOR en adelante). Los restringidos los
// filtra inc.usp_Incidente_Listar con la identidad de IIS.
// Errores {error, tipo}: 400 filtro invalido, 403, 404 (modulo apagado), 500.

using System;
using System.Collections.Generic;
using System.Web;

public class IncidentesLista : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoIncidentes.Exigir(context, AccionIncidentes.Ver)) return;
        IncidentesHttp.Responder(context, "incidentes_lista.ashx", delegate
        {
            var q = context.Request.QueryString;
            if (context.Request.HttpMethod != "GET") throw new IncidentesError(405, "MetodoNoPermitido", "Esta consulta solo acepta GET.");
            var filtros = IncidentesContrato.Filtros(q["severidad"], q["estado"], q["categoria"], q["desde"], q["hasta"]);
            filtros.TipoRegistro = IncidentesContrato.TipoRegistro(q["registro"]);
            var supervisores = filtros.TipoRegistro == "SUPERVISOR";
            if (!supervisores) filtros.TipoRegistro = null;
            var actor = AccesoIncidentes.Identidad(context).Original;
            var salida = IncidentesQueries.Listar(actor, filtros);
            salida["resumen"] = IncidentesHistorico.ConExcel((Dictionary<string, object>)salida["resumen"],
                supervisores ? null : IncidentesHistorico.Indicadores(actor, DashboardDataInfo.UtcAPresentacion(DateTime.UtcNow)));
            ((Dictionary<string, object>)salida["resumen"])["TipoRegistro"] = supervisores ? "SUPERVISOR" : "INCIDENTES";
            salida["catalogos"] = IncidentesQueries.Catalogos();
            var rol = AccesoIncidentes.Rol(context).Rol;
            // Sugerencias del formulario de alta: solo a quien puede registrar.
            if (PermisosIncidentes.Puede(rol, AccionIncidentes.Crear))
                salida["sugerencias"] = IncidentesQueries.Sugerencias(actor);
            // Catalogos del formulario (miles de rutas): solo en la primera carga
            // (rutas=1) y a quien registra o edita, no en cada refresco.
            if (q["rutas"] == "1" && PermisosIncidentes.Puede(rol, AccionIncidentes.Actualizar))
            {
                salida["categoriasRuta"] = IncidentesQueries.CategoriasRuta();
                bool ehub;
                salida["causasModoAutonomo"] = IncidentesQueries.CausasModoAutonomo(actor, out ehub);
                salida["causaEnEhub"] = ehub;
            }
            return salida;
        });
    }

    public bool IsReusable { get { return false; } }
}
