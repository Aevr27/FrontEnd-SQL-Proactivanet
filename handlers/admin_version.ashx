<%@ WebHandler Language="C#" Class="AdminVersion" %>

// Version del sitio desplegado para la cabecera de admin/admin.html.
//
//   GET handlers/admin_version.ashx
//     200 { "identificada": true, "version": "1.0.0", "commit": "<12 hex>",
//           "fecha_compilacion": "aaaa-mm-ddThh:mm:ssZ" }
//       | { "identificada": false }   (sin version.json valido)
//     403 sin rol ADM / MOD (la misma puerta que el resto de Admin).
//
// Solo lectura. La regla y la fuente: App_Code/VersionSitio.cs.

using System;
using System.Web;

public class AdminVersion : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoAdmin.Exigir(context)) return;
        DashboardHandler.Responder(context, delegate
        {
            if (!string.Equals(context.Request.HttpMethod, "GET", StringComparison.OrdinalIgnoreCase))
            {
                context.Response.StatusCode = 405;
                context.Response.TrySkipIisCustomErrors = true;
                return new System.Collections.Generic.Dictionary<string, object> { { "error", "Usa GET." }, { "tipo", "MetodoNoPermitido" } };
            }
            return VersionSitio.Leer(context.Server.MapPath("~/"));
        });
    }

    public bool IsReusable { get { return true; } }
}
