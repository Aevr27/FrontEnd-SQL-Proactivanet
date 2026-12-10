// Puerta del modulo Productividad (productividad/ y handlers/productividad_*).
// Diseno y decisiones: docs/PRODUCTIVIDAD.md.
//
// REGLA (falla cerrado), la misma que AccesoIncidentes:
//   1. Interruptor: ProductividadHabilitado = "true" en Web.config. Cualquier
//      otro valor o ausente: 404 en todas sus rutas, sin consultar nada. El
//      sitio se despliega como ZIP completo; esto lo mantiene apagado hasta
//      aplicar sql/67 y sql/68.
//   2. Identidad: AccesoAdmin.IdentidadEscritura (la de IIS). Nunca algo que
//      mande el navegador: los procedimientos reciben esa cuenta como @Actor.
//   3. Rol: modelo central (AccesoModulo): el rol de nivel en PRODUCTIVIDAD,
//      o ADMIN si es ADM global. La base vuelve a decidir con @Actor quien ve
//      a quien (prod.tvf_Visible); aqui solo se abre o cierra la puerta.
//   4. Todo lo que no es GET/HEAD: mismo origen (CSRF con Windows).
// handlers/productividad.ashx (el ranking de SLA del tablero) NO es de este
// modulo: el prefijo es "productividad_".
// productividad_sesion.ashx pasa sin rol para que el tablero sepa si mostrar
// la entrada sin un 403 por cada visitante.

using System;
using System.Collections.Generic;
using System.Configuration;
using System.Web;
using System.Web.Script.Serialization;

public static class AccesoProductividad
{
    public const string Modulo = "PRODUCTIVIDAD";
    public const string ClaveHabilitado = "ProductividadHabilitado";
    public const string RutaSesion = "~/handlers/productividad_sesion.ashx";

    // Las pruebas la cambian para no depender de Web.config.
    public static Func<string, string> LeerAjuste = delegate (string clave) { return ConfigurationManager.AppSettings[clave]; };

    public static readonly string[] Roles = { "AGENTE", "IM", "PROBLEMAS", "SUPERVISOR", "GERENCIA", "ADMIN" };

    public static bool Habilitado()
    {
        string v;
        try { v = LeerAjuste(ClaveHabilitado); }
        catch (Exception) { return false; }
        return v != null && string.Equals(v.Trim(), "true", StringComparison.OrdinalIgnoreCase);
    }

    public static bool EsRuta(string rutaRelativa)
    {
        var r = Normalizar(rutaRelativa);
        if (r == null) return false;
        return string.Equals(r, "~/productividad", StringComparison.OrdinalIgnoreCase)
            || r.StartsWith("~/productividad/", StringComparison.OrdinalIgnoreCase)
            || r.StartsWith("~/handlers/productividad_", StringComparison.OrdinalIgnoreCase);
    }

    // Windows ignora puntos y espacios al final de un nombre (ver AccesoIncidentes).
    private static string Normalizar(string ruta)
    {
        if (string.IsNullOrEmpty(ruta)) return null;
        var partes = ruta.Replace('\\', '/').Split('/');
        for (var i = 0; i < partes.Length; i++) partes[i] = partes[i].TrimEnd('.', ' ');
        return string.Join("/", partes);
    }

    public static IdentidadWindows Identidad(HttpContext ctx)
    {
        return AccesoAdmin.IdentidadEscritura(ctx);
    }

    // null = sin rol (o la consulta fallo: AccesoModulo falla cerrado).
    public static string Rol(HttpContext ctx)
    {
        return RolDe(AccesoModulo.De(ctx));
    }

    public static string RolDe(AutorizacionCuenta a)
    {
        if (a == null || !a.ModulosActivos.Contains(Modulo)) return null;
        var rol = a.EsAdmGlobal ? "ADMIN" : a.RolDeNivel(Modulo);
        return Array.IndexOf(Roles, rol) >= 0 ? rol : null;
    }

    // Para AdminAccesoModulo. true = sigue; false = ya respondio (404 / 403).
    public static bool Revisar(HttpContext ctx, string ruta)
    {
        var esHandler = ruta.EndsWith(".ashx", StringComparison.OrdinalIgnoreCase);
        if (!Habilitado()) { Responder(ctx, esHandler, 404, "NoEncontrado", "No encontrado."); return false; }
        if (Identidad(ctx) == null) { Responder(ctx, esHandler, 403, "AccesoDenegado", "Inicia sesion con tu cuenta de Windows."); return false; }
        if (string.Equals(Normalizar(ruta), RutaSesion, StringComparison.OrdinalIgnoreCase)) return true;
        if (Rol(ctx) != null) return true;
        Responder(ctx, esHandler, 403, "AccesoDenegado", "No tienes acceso a Productividad.");
        return false;
    }

    // Para cada handler, antes de leer nada. conRol = false solo en la sesion.
    public static bool Exigir(HttpContext ctx, bool conRol)
    {
        if (!Habilitado()) { Responder(ctx, true, 404, "NoEncontrado", "No encontrado."); return false; }
        if (Identidad(ctx) == null) { Responder(ctx, true, 403, "AccesoDenegado", "Inicia sesion con tu cuenta de Windows."); return false; }
        if (conRol && Rol(ctx) == null) { Responder(ctx, true, 403, "AccesoDenegado", "No tienes acceso a Productividad."); return false; }
        return AccesoAdmin.ExigirMismoOrigen(ctx);
    }

    private static void Responder(HttpContext ctx, bool json, int estado, string tipo, string texto)
    {
        var r = ctx.Response;
        r.Clear();
        r.StatusCode = estado;
        r.TrySkipIisCustomErrors = true;
        r.Cache.SetCacheability(HttpCacheability.NoCache);
        if (json)
        {
            r.ContentType = "application/json; charset=utf-8";
            r.Write(new JavaScriptSerializer().Serialize(new Dictionary<string, object> { { "error", texto }, { "tipo", tipo } }));
        }
        else
        {
            r.ContentType = "text/html; charset=utf-8";
            r.Write("<!doctype html><meta charset=\"utf-8\"><title>Productividad</title><p>" + HttpUtility.HtmlEncode(texto) +
                    "</p><p><a href=\"../dashboard.html\">Volver al tablero</a></p>");
        }
    }
}
