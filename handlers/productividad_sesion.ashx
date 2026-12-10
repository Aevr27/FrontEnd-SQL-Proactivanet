<%@ WebHandler Language="C#" Class="ProductividadSesion" %>

// productividad_sesion.ashx - quien mira y con que se dibuja la pagina.
//
//   GET -> { habilitado: true, usuario, rol: "AGENTE"|...|"ADMIN"|null,
//            persona: {id, nombre, rolNegocio} | null, hoy,
//            actividades: [...], resultados: [...], kpis: [...], equipo: [...] }
//
// Unica ruta del modulo que responde sin rol (rol: null), para que el tablero
// decida si muestra la entrada. Apagado = 404 (AccesoProductividad).

using System.Collections.Generic;
using System.Web;

public class ProductividadSesion : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoProductividad.Exigir(context, false)) return;
        ProductividadHttp.Responder(context, "productividad_sesion.ashx", delegate
        {
            ProductividadHttp.ExigirMetodo(context, "GET");
            var actor = ProductividadHttp.Actor(context);
            var salida = new Dictionary<string, object> { { "habilitado", true }, { "usuario", actor }, { "rol", null } };
            if (AccesoProductividad.Rol(context) == null) return salida;

            var r = ProductividadDb.Llamar("prod.usp_Sesion", actor, null);
            var s = r.Conjunto(0)[0];
            salida["rol"] = s["Rol"];
            salida["persona"] = s["PersonaId"] == null ? null : new Dictionary<string, object>
            {
                { "id", s["PersonaId"] }, { "nombre", s["Nombre"] }, { "rolNegocio", s["RolNegocio"] },
            };
            salida["hoy"] = s["Hoy"];
            salida["actividades"] = r.Conjunto(1);
            salida["resultados"] = r.Conjunto(2);
            salida["kpis"] = r.Conjunto(3);
            salida["equipo"] = r.Conjunto(4);
            return salida;
        });
    }

    public bool IsReusable { get { return false; } }
}
