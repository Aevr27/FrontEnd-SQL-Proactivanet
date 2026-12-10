<%@ WebHandler Language="C#" Class="ProductividadAdmin" %>

// productividad_admin.ashx - padron, estandares, parametros y muestra de auditoria.
//
//   GET  ?accion=padron       (ADMIN, GERENCIA) -> { personas, alias, roles, equipos, sugerencias, eventos }
//   GET  ?accion=estandares   (cualquier rol)   -> { estandares }
//   GET  ?accion=parametros   (cualquier rol)   -> { parametros }
//   POST { accion: "persona", id?, cuenta, nombre, activo, motivo }
//   POST { accion: "alias", persona, tipo, valor, desde, hasta?, motivo }
//   POST { accion: "cerrarAlias", id, hasta, motivo }
//   POST { accion: "rol", persona, rol?, tiempoCompleto, desde, motivo }
//   POST { accion: "equipo", persona, supervisor?, desde, motivo }
//   POST { accion: "estandar", categoria?, minutos, complejidad?, desde, motivo }
//   POST { accion: "parametro", clave, valor?, validado, desde, motivo }
//   POST { accion: "generarAuditoria", mes }
//
// Escribir es solo del ADMIN del modulo (decision H1); la base lo vuelve a
// exigir con @Actor en cada procedimiento.

using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Web;

public class ProductividadAdmin : IHttpHandler
{
    public void ProcessRequest(HttpContext context)
    {
        if (!AccesoProductividad.Exigir(context, true)) return;
        ProductividadHttp.Responder(context, "productividad_admin.ashx", delegate
        {
            ProductividadHttp.ExigirMetodo(context, "GET", "POST");
            var actor = ProductividadHttp.Actor(context);
            if (context.Request.HttpMethod == "GET") return Leer(actor, EntradaProductividad.DeQuery(context.Request));
            if (AccesoProductividad.Rol(context) != "ADMIN")
                throw new ProductividadError(403, "SinPermiso", "Solo el administrador de Productividad.");
            return Escribir(actor, EntradaProductividad.DeJson(context.Request));
        });
    }

    private static object Leer(string actor, EntradaProductividad e)
    {
        switch (e.Codigo("accion", 20, true))
        {
            case "PADRON":
            {
                var r = ProductividadDb.Llamar("prod.usp_Padron_Listar", actor, null);
                return new Dictionary<string, object>
                {
                    { "personas", r.Conjunto(0) }, { "alias", r.Conjunto(1) }, { "roles", r.Conjunto(2) },
                    { "equipos", r.Conjunto(3) }, { "sugerencias", r.Conjunto(4) }, { "eventos", r.Conjunto(5) },
                };
            }
            case "ESTANDARES":
                return new Dictionary<string, object> { { "estandares", ProductividadDb.Llamar("prod.usp_Estandar_Listar", actor, null).Conjunto(0) } };
            case "PARAMETROS":
                return new Dictionary<string, object> { { "parametros", ProductividadDb.Llamar("prod.usp_Parametro_Listar", actor, null).Conjunto(0) } };
            default:
                throw ProductividadError.Invalida("accion desconocida.");
        }
    }

    private static object Escribir(string actor, EntradaProductividad e)
    {
        var accion = e.Codigo("accion", 20, true);
        var motivo = accion == "GENERARAUDITORIA" ? null : e.Texto("motivo", 500, true);
        switch (accion)
        {
            case "PERSONA":
            {
                var id = e.Entero("id", false);
                var cuenta = e.Texto("cuenta", 256, true);
                var nombre = e.Texto("nombre", 200, true);
                var activo = e.Bool("activo") ?? true;
                var r = ProductividadDb.Llamar("prod.usp_Persona_Guardar", actor, delegate (SqlCommand c)
                {
                    ProductividadDb.Entero(c, "@PersonaId", id);
                    ProductividadDb.Texto(c, "@Cuenta", cuenta, 256);
                    ProductividadDb.Texto(c, "@Nombre", nombre, 200);
                    ProductividadDb.Bit(c, "@Activo", activo);
                    ProductividadDb.Texto(c, "@Motivo", motivo, 500);
                    ProductividadDb.Salida(c, "@PersonaIdNuevo", SqlDbType.Int);
                });
                return new Dictionary<string, object> { { "id", r.Salidas["PersonaIdNuevo"] } };
            }
            case "ALIAS":
            {
                var persona = e.Entero("persona", true);
                var tipo = e.Codigo("tipo", 12, true);
                var valor = e.Texto("valor", 255, true);
                var desde = e.Fecha("desde", true);
                var hasta = e.Fecha("hasta", false);
                ProductividadDb.Llamar("prod.usp_Alias_Agregar", actor, delegate (SqlCommand c)
                {
                    ProductividadDb.Entero(c, "@PersonaId", persona);
                    ProductividadDb.Codigo(c, "@Tipo", tipo, 12);
                    ProductividadDb.Texto(c, "@Valor", valor, 255);
                    ProductividadDb.Fecha(c, "@Desde", desde);
                    ProductividadDb.Fecha(c, "@Hasta", hasta);
                    ProductividadDb.Texto(c, "@Motivo", motivo, 500);
                });
                break;
            }
            case "CERRARALIAS":
            {
                var id = e.Entero("id", true);
                var hasta = e.Fecha("hasta", true);
                ProductividadDb.Llamar("prod.usp_Alias_Cerrar", actor, delegate (SqlCommand c)
                {
                    ProductividadDb.Entero(c, "@AliasId", id);
                    ProductividadDb.Fecha(c, "@Hasta", hasta);
                    ProductividadDb.Texto(c, "@Motivo", motivo, 500);
                });
                break;
            }
            case "ROL":
            {
                var persona = e.Entero("persona", true);
                var rol = e.Codigo("rol", 3, false);
                var tc = e.Bool("tiempoCompleto") ?? true;
                var desde = e.Fecha("desde", true);
                ProductividadDb.Llamar("prod.usp_PersonaRol_Definir", actor, delegate (SqlCommand c)
                {
                    ProductividadDb.Entero(c, "@PersonaId", persona);
                    ProductividadDb.Codigo(c, "@Rol", rol, 3);
                    ProductividadDb.Bit(c, "@TiempoCompleto", tc);
                    ProductividadDb.Fecha(c, "@Desde", desde);
                    ProductividadDb.Texto(c, "@Motivo", motivo, 500);
                });
                break;
            }
            case "EQUIPO":
            {
                var persona = e.Entero("persona", true);
                var supervisor = e.Entero("supervisor", false);
                var desde = e.Fecha("desde", true);
                ProductividadDb.Llamar("prod.usp_Equipo_Definir", actor, delegate (SqlCommand c)
                {
                    ProductividadDb.Entero(c, "@PersonaId", persona);
                    ProductividadDb.Entero(c, "@SupervisorId", supervisor);
                    ProductividadDb.Fecha(c, "@Desde", desde);
                    ProductividadDb.Texto(c, "@Motivo", motivo, 500);
                });
                break;
            }
            case "ESTANDAR":
            {
                var categoria = e.Texto("categoria", 500, false);
                var minutos = e.Decimal("minutos", true);
                var complejidad = e.Codigo("complejidad", 10, false);
                var desde = e.Fecha("desde", true);
                ProductividadDb.Llamar("prod.usp_Estandar_Definir", actor, delegate (SqlCommand c)
                {
                    ProductividadDb.Texto(c, "@Categoria", categoria, 500);
                    ProductividadDb.Decimal(c, "@Minutos", minutos, 7, 2);
                    ProductividadDb.Codigo(c, "@Complejidad", complejidad, 10);
                    ProductividadDb.Fecha(c, "@Desde", desde);
                    ProductividadDb.Texto(c, "@Motivo", motivo, 500);
                });
                break;
            }
            case "PARAMETRO":
            {
                var clave = e.Codigo("clave", 60, true);
                var valor = e.Texto("valor", 200, false);
                var validado = e.Bool("validado") ?? false;
                var desde = e.Fecha("desde", true);
                ProductividadDb.Llamar("prod.usp_Parametro_Definir", actor, delegate (SqlCommand c)
                {
                    ProductividadDb.Codigo(c, "@Clave", clave, 60);
                    ProductividadDb.Texto(c, "@Valor", valor, 200);
                    ProductividadDb.Bit(c, "@Validado", validado);
                    ProductividadDb.Fecha(c, "@Desde", desde);
                    ProductividadDb.Texto(c, "@Motivo", motivo, 500);
                });
                break;
            }
            case "GENERARAUDITORIA":
            {
                var mes = e.Fecha("mes", true);
                var r = ProductividadDb.Llamar("prod.usp_Auditoria_Generar", actor, delegate (SqlCommand c) { ProductividadDb.Fecha(c, "@Mes", mes); });
                return r.Conjunto(0).Count > 0 ? r.Conjunto(0)[0] : null;
            }
            default:
                throw ProductividadError.Invalida("accion desconocida.");
        }
        return new Dictionary<string, object> { { "ok", true } };
    }

    public bool IsReusable { get { return false; } }
}
