// Autorizacion del modulo Admin -> Iniciativas.
//
// REGLA VIGENTE (2026-10-09): la PUERTA es el rol de dbo.UsuariosAdmin
// (RolAdmin): ADM o MOD entran, todo lo demas (VIEWER, sin fila, valor
// raro, consulta fallida, sin identidad Windows) no. La whitelist de abajo
// YA NO es puerta en el sitio desplegado: PuedeEntrar no la llama. Solo la
// usa el atajo de desarrollo local (AccesoDesarrolloLocal: AdminDevOverride + DEBUG + loopback
// + IIS Express + la cuenta de ADMIN_DEV_IDENTIDAD en la whitelist). Lo que
// sigue describe la whitelist como referencia.
//
// QUIEN ENTRA
// -----------
// TODO(TEMPORAL): HOY la lista sale de AdminWhitelistTemporal (App_Code/
// AdminWhitelistTemporal.cs), no de Web.config; ver Configurada(). Lo de
// abajo describe el formato, que es el mismo.
//
// Las cuentas Windows de la clave AdminAllowedUsers de Web.config
// (appSettings), separadas por ";" (tambien se acepta ","):
//
//     <add key="AdminAllowedUsers"
//          value="SORIANA\user1;SORIANA\user2;SORIANA\user3;SORIANA\user4" />
//
// La comparacion es contra la identidad de SEGURIDAD (IdentidadWindows:
// dominio + cuenta), sin distinguir mayusculas y sin espacios. Cada entrada
// TIENE que llevar dominio: "user1" a secas se ignora, porque casaria con la
// misma cuenta de cualquier dominio. Sin la clave, o vacia, no entra nadie
// (falla cerrado).
//
// No depende de la base: ni de CatPersona ni del correo. Alguien autorizado
// entra aunque no exista en ningun catalogo. Sin tabla de seguridad, sin
// contraseñas ni secretos en la configuracion.
//
// DONDE SE APLICA (en el SERVIDOR; ocultar la entrada del menu es solo UX)
// ---------------
//   1. Cada handler de Admin -> Iniciativas llama a Exigir() antes de hacer
//      nada: 403 si no esta autorizado. No depende de Web.config.
//   2. AdminAccesoModulo (abajo), registrado en <system.webServer><modules>,
//      cubre ademas la pagina estatica admin/iniciativas.html, que ningun
//      handler sirve. Ver Web.config.ejemplo.
//   EXCEPCIONES (2026-10-28, App_Code/AccesoIniciativas.cs): la pagina, el
//   registro y la Cobertura son de todos, tambien anonimos (2026-10-29,
//   AccesoIniciativas.ExigirRegistro); los cuatro handlers de Nueva
//   solicitud y Mis solicitudes, de ADM, MOD y de quien sea Product Owner
//   o Service Owner VIGENTE (AccesoIniciativas.ExigirSolicitud). El
//   interruptor INICIATIVAS_ABIERTAS ya no cuenta. No da rol: sigue siendo
//   VIEWER.
//
// ROL (ADM / MOD / VIEWER)
// ------------------------
// Entrar exige un rol ADM o MOD en dbo.UsuariosAdmin (RolAdmin,
// App_Code/RolAdmin.cs) para la identidad Windows del request. Sin fila,
// con un valor que no es ADM ni MOD, sin identidad o con la consulta
// fallando, el rol es VIEWER y Exigir() responde 403 AccesoDenegado (falla
// cerrado). Lo que es exclusivo de ADM (la consola de correos; crear y
// modificar directo, admin_iniciativas_gestion; el alta de categoria,
// admin_categorias_alta; los duenos de categoria, ?duenos=1 de
// admin_iniciativas_catalogos) llama a ExigirAdm():
// quien entra como MOD recibe 403 { "tipo": "RolInsuficiente" }. Nueva
// solicitud (catalogos, capacidad, volumetria, validar) es de ADM y MOD
// siempre y de los demas siendo PO/SO vigente:
// AccesoIniciativas.ExigirSolicitud. El rol se
// consulta una vez por request (HttpContext.Items); sin identidad
// autenticada no se consulta.

using System;
using System.Collections.Generic;
using System.Configuration;
using System.Web;
using System.Web.Script.Serialization;

public static class AccesoAdmin
{
    public const string ClaveConfig = "AdminAllowedUsers";

    // Lo que protege el modulo HTTP. La pagina, y TODO handler cuyo nombre
    // empiece por admin_iniciativas_ (los de hoy y los que vengan), comparado
    // sin distinguir mayusculas contra la ruta relativa a la aplicacion.
    public const string PaginaProtegida = "~/admin/iniciativas.html";
    public const string PrefijoHandlers = "~/handlers/admin_iniciativas_";

    // Solo ADM, tambien en el modulo: la prueba manual de avisos de Teams
    // manda un aviso real con lo que se escriba (App_Code/PruebaAvisoTeams.cs).
    public static readonly string[] RutasSoloAdm = { "~/admin/prueba-aviso-teams.html", "~/handlers/admin_prueba_aviso_teams.ashx" };
    public const string MensajeSoloAdmAviso = "Solo un administrador (ADM) puede usar la prueba de avisos de Teams.";

    public static bool EsRutaSoloAdm(string rutaRelativa)
    {
        if (string.IsNullOrEmpty(rutaRelativa)) return false;
        foreach (var r in RutasSoloAdm)
            if (string.Equals(rutaRelativa, r, StringComparison.OrdinalIgnoreCase)) return true;
        return false;
    }

    // La lista ya leida y normalizada: "dominio\cuenta" en minusculas.
    public sealed class ListaAutorizados
    {
        private readonly HashSet<string> _cuentas = new HashSet<string>(StringComparer.Ordinal);

        public int Ignoradas { get; private set; }
        public int Total { get { return _cuentas.Count; } }

        public static ListaAutorizados Leer(string crudo)
        {
            var lista = new ListaAutorizados();
            foreach (var parte in (crudo ?? string.Empty).Split(new[] { ';', ',' }))
            {
                if (parte.Trim().Length == 0) continue;

                string dominio, usuario;
                IdentidadWindows.Separar(parte, out dominio, out usuario);
                if (dominio == null || usuario == null) { lista.Ignoradas++; continue; }

                lista._cuentas.Add(dominio + "\\" + usuario);
            }
            return lista;
        }

        public bool Permite(IdentidadWindows id)
        {
            if (id == null || !id.Autenticada || id.Dominio == null || id.Usuario == null)
                return false;
            return _cuentas.Contains(id.Dominio + "\\" + id.Usuario);
        }
    }

    // TODO(TEMPORAL): la lista es la de AdminWhitelistTemporal y NO la de
    // Web.config (AdminAllowedUsers se ignora). Desde 2026-10-09 NO decide
    // la entrada en el sitio desplegado; solo la lee AccesoDesarrolloLocal.
    public static ListaAutorizados Configurada()
    {
        return ListaAutorizados.Leer(AdminWhitelistTemporal.Cuentas);
    }

    public static bool EstaAutorizado(IdentidadWindows id)
    {
        return Configurada().Permite(id);
    }

    // La entrada a Admin para el request en curso: el atajo de desarrollo
    // local (AccesoDesarrolloLocal: AdminDevOverride + DEBUG + request local + IIS Express +
    // cuenta de desarrollo en la whitelist); o la identidad Windows real con rol ADM o MOD en
    // dbo.UsuariosAdmin. El rol de la base manda: la whitelist temporal ya
    // no deja fuera a un ADM/MOD ni deja entrar a nadie por su nombre.
    // VIEWER (sin fila, valor raro, error, anonimo) no entra.
    public static bool PuedeEntrar(HttpContext context)
    {
        if (AccesoDesarrolloLocal.Activo(context)) return true;   // SOLO DESARROLLO LOCAL
        return RolAdmin.EsElevado(Rol(context));
    }

    public static bool EsRutaProtegida(string rutaRelativa)
    {
        if (string.IsNullOrEmpty(rutaRelativa)) return false;
        return string.Equals(rutaRelativa, PaginaProtegida, StringComparison.OrdinalIgnoreCase)
            || rutaRelativa.StartsWith(PrefijoHandlers, StringComparison.OrdinalIgnoreCase);
    }

    // Para los handlers: true si sigue; si no, ya respondio 403 en JSON
    // ({error, tipo}, el contrato de DashboardHandler) y hay que salir.
    public static bool Exigir(HttpContext context)
    {
        if (!PuedeEntrar(context))
        {
            Rechazar(context, true);
            return false;
        }
        return ExigirMismoOrigen(context);
    }

    // CSRF (2026-10-30). Con Autenticacion de Windows el navegador manda la
    // cuenta solo, tambien si el POST lo dispara OTRA pagina (un formulario
    // de un sitio externo abierto en la VM, un enlace de un correo): sin esto
    // esa pagina podria enviar correos, crear o aprobar con la cuenta de un
    // ADM. Todo lo que no es GET/HEAD tiene que venir de una pagina de ESTE
    // sitio:
    //   1. Sec-Fetch-Site (lo pone el navegador; una pagina no lo puede
    //      falsificar): solo "same-origin".
    //   2. Sin el (navegador viejo): Origin, o si falta Referer, con el mismo
    //      esquema, host y puerto que el request.
    //   3. Sin ninguno de los tres: no (falla cerrado).
    // Lo llaman Exigir y AccesoIniciativas.ExigirSolicitud DESPUES de decidir
    // el permiso: un 403 de rol sigue siendo el mismo.
    public static bool OrigenPermitido(string metodo, string secFetchSite, string origen, string referer, Uri url)
    {
        if (string.Equals(metodo, "GET", StringComparison.OrdinalIgnoreCase)
            || string.Equals(metodo, "HEAD", StringComparison.OrdinalIgnoreCase)) return true;
        if (!string.IsNullOrWhiteSpace(secFetchSite))
            return string.Equals(secFetchSite.Trim(), "same-origin", StringComparison.OrdinalIgnoreCase);
        var fuente = string.IsNullOrWhiteSpace(origen) ? referer : origen;
        Uri u;
        if (url == null || string.IsNullOrWhiteSpace(fuente) || !Uri.TryCreate(fuente.Trim(), UriKind.Absolute, out u)) return false;
        return Uri.Compare(u, url, UriComponents.SchemeAndServer, UriFormat.Unescaped, StringComparison.OrdinalIgnoreCase) == 0;
    }

    // true si sigue; si no, ya respondio 403 OrigenNoPermitido y hay que salir.
    public static bool ExigirMismoOrigen(HttpContext context)
    {
        var req = context.Request;
        if (OrigenPermitido(req.HttpMethod, req.Headers["Sec-Fetch-Site"], req.Headers["Origin"], req.Headers["Referer"], req.Url))
            return true;

        var r = context.Response;
        r.Clear();
        r.StatusCode = 403;
        r.TrySkipIisCustomErrors = true;
        r.Cache.SetCacheability(HttpCacheability.NoCache);
        r.ContentType = "application/json; charset=utf-8";
        r.Write(new JavaScriptSerializer().Serialize(new Dictionary<string, object>
        {
            { "error", "La petición no salió de una página de este sitio. Recarga la página e inténtalo de nuevo." },
            { "tipo", "OrigenNoPermitido" },
        }));
        return false;
    }

    // De donde sale el rol. La real lee dbo.UsuariosAdmin; las pruebas
    // ponen una propia para no necesitar SQL Server. Nada del sitio la
    // cambia.
    public static IFuenteRolesAdmin FuenteRoles = new FuenteRolesAdminSql();

    private const string ClaveRolRequest = "AccesoAdmin.Rol";

    // El rol de quien hace el request (ADM, MOD o VIEWER), resuelto una vez
    // por request (HttpContext.Items: el modulo, Exigir y ExigirAdm no
    // repiten la consulta) y nunca guardado entre requests. Sin identidad
    // autenticada no consulta la base: VIEWER (RolAdmin.Para).
    public static string Rol(HttpContext context)
    {
        var local = AccesoDesarrolloLocal.Rol(context);   // SOLO DESARROLLO LOCAL (whitelist)
        if (local != null) return local;
        var guardado = context == null ? null : context.Items[ClaveRolRequest] as string;
        if (guardado != null) return guardado;
        var rol = RolAdmin.Para(IdentidadWindows.DesdeContexto(context), FuenteRoles,
            delegate (Exception ex) { MarcarVerificacionIncompleta(context); DashboardHandler.Registrar("AccesoAdmin.Rol", ex); });
        if (context != null) context.Items[ClaveRolRequest] = rol;
        return rol;
    }

    private const string ClaveIncompletaRequest = "AccesoAdmin.VerificacionIncompleta";

    // Alguna consulta de autorizacion de ESTE request fallo (rol de
    // dbo.UsuariosAdmin, el interruptor o los dueños PO/SO): la respuesta
    // ya fallo cerrado (VIEWER / apagado / no es PO/SO), pero no es una
    // negativa confirmada. Solo lo lee admin_sesion para que la interfaz no
    // confunda "no se pudo saber" con "no tiene rol". No da ni quita nada:
    // ningun permiso lo mira. Vive en HttpContext.Items (un request).
    public static void MarcarVerificacionIncompleta(HttpContext context)
    {
        if (context != null) context.Items[ClaveIncompletaRequest] = true;
    }

    public static bool VerificacionIncompleta(HttpContext context)
    {
        return context != null && context.Items[ClaveIncompletaRequest] is bool;
    }

    // Quien firma lo que se escribe (@Usuario de adm.usp_*: bitacora y
    // atribucion), o null = nadie (el handler responde 403 SinUsuario).
    // La identidad Windows real manda siempre; solo sin ella, y solo si el
    // atajo de desarrollo local aplica, firma la cuenta que el atajo ya
    // valido (AccesoDesarrolloLocal.Identidad). En la VM / produccion el
    // atajo no existe y esto es exactamente la identidad Windows del request.
    public static IdentidadWindows IdentidadEscritura(HttpContext context)
    {
        return IdentidadEscrituraPara(IdentidadWindows.DesdeContexto(context),
            AccesoDesarrolloLocal.Identidad(context));   // SOLO DESARROLLO LOCAL
    }

    // La regla de arriba sin HttpContext, para probarla.
    public static IdentidadWindows IdentidadEscrituraPara(IdentidadWindows real, IdentidadWindows desarrollo)
    {
        if (Firma(real)) return real;
        return Firma(desarrollo) ? desarrollo : null;
    }

    private static bool Firma(IdentidadWindows id)
    {
        return id != null && id.Autenticada && !string.IsNullOrEmpty(id.Original);
    }

    // Para lo que es solo de ADM: Exigir (rol ADM o MOD, o el atajo de
    // desarrollo local) y ademas rol ADM. true si sigue;
    // si no, ya respondio 403 y hay que salir. `mensaje` cambia solo el
    // texto del 403 RolInsuficiente (p. ej. la consola de correos); la regla
    // es la misma.
    public static bool ExigirAdm(HttpContext context, string mensaje = null)
    {
        if (!Exigir(context)) return false;
        if (Rol(context) == RolAdmin.Adm) return true;

        var r = context.Response;
        r.Clear();
        r.StatusCode = 403;
        r.TrySkipIisCustomErrors = true;
        r.Cache.SetCacheability(HttpCacheability.NoCache);
        r.ContentType = "application/json; charset=utf-8";
        r.Write(new JavaScriptSerializer().Serialize(new Dictionary<string, object>
        {
            { "error", mensaje ?? "Solo un administrador (ADM) puede crear iniciativas." },
            { "tipo", "RolInsuficiente" },
        }));
        return false;
    }

    // `mensaje` cambia solo el texto (AccesoIniciativas: la solicitud no
    // esta abierta); el 403 y el tipo AccesoDenegado son los mismos.
    public static void Rechazar(HttpContext context, bool json, string mensaje = null)
    {
        var r = context.Response;
        r.Clear();
        r.StatusCode = 403;
        r.TrySkipIisCustomErrors = true;
        r.Cache.SetCacheability(HttpCacheability.NoCache);

        var Mensaje = mensaje ?? "No tienes acceso a la administracion de iniciativas.";
        if (json)
        {
            r.ContentType = "application/json; charset=utf-8";
            r.Write(new JavaScriptSerializer().Serialize(new Dictionary<string, object>
            {
                { "error", Mensaje },
                { "tipo", "AccesoDenegado" },
            }));
        }
        else
        {
            r.ContentType = "text/html; charset=utf-8";
            r.Write("<!doctype html><meta charset=\"utf-8\"><title>Acceso restringido</title>" +
                    "<p>" + HttpUtility.HtmlEncode(Mensaje) + "</p><p><a href=\"../dashboard.html\">Volver al tablero</a></p>");
        }
    }
}

// Protege la pagina estatica y, de paso, los handlers (segunda capa). Va sin
// preCondition="managedHandler" en Web.config para que corra tambien con los
// archivos estaticos. Si no se registra, los handlers siguen protegidos por
// Exigir(); solo la pagina (sin datos) quedaria a la vista.
public sealed class AdminAccesoModulo : IHttpModule
{
    public void Init(HttpApplication app)
    {
        app.AuthorizeRequest += delegate (object sender, EventArgs e)
        {
            var ctx = ((HttpApplication)sender).Context;
            if (Revisar(ctx, ctx.Request.AppRelativeCurrentExecutionFilePath)) return;
            ((HttpApplication)sender).CompleteRequest();
        };
    }

    // true = sigue; false = ya respondio 403 (la pagina en HTML, un handler
    // en JSON). Aparte para probarlo sin HttpApplication.
    public static bool Revisar(HttpContext ctx, string ruta)
    {
        if (AccesoGlpi.EsRuta(ruta)) return AccesoGlpi.Revisar(ctx, ruta);
        if (AccesoIncidentes.EsRuta(ruta)) return AccesoIncidentes.Revisar(ctx, ruta);
        if (AccesoProductividad.EsRuta(ruta)) return AccesoProductividad.Revisar(ctx, ruta);
        if (AccesoAdmin.EsRutaSoloAdm(ruta))
        {
            if (AccesoAdmin.PuedeEntrar(ctx) && AccesoAdmin.Rol(ctx) == RolAdmin.Adm) return true;
            AccesoAdmin.Rechazar(ctx, ruta.EndsWith(".ashx", StringComparison.OrdinalIgnoreCase), AccesoAdmin.MensajeSoloAdmAviso);
            return false;
        }
        if (!AccesoAdmin.EsRutaProtegida(ruta)) return true;
        // El registro (pagina, registro y Cobertura): todos, sin consultar
        // roles (App_Code/AccesoIniciativas.cs).
        var q = ctx.Request.QueryString;
        if (AccesoIniciativas.EsLecturaRegistro(ruta, q["rutas"], q["duenos"]) && AccesoIniciativas.PuedeVerRegistro(ctx)) return true;
        if (AccesoAdmin.PuedeEntrar(ctx)) return true;
        // Los cuatro handlers de Nueva solicitud y Mis solicitudes, siendo
        // PO/SO vigente (App_Code/AccesoIniciativas.cs).
        // Tambien "Solicitar cambios" (solo accion=enviar) del PO / SO: el
        // handler decide si la iniciativa es suya (SolicitudCambioPso).
        var solicitante = AccesoIniciativas.EsRutaSolicitante(ruta) || AccesoIniciativas.EsEnvioCambio(ruta, q["accion"]);
        var motivo = solicitante ? AccesoIniciativas.Motivo(ctx) : null;
        if (solicitante && motivo == null) return true;

        var esHandler = ruta.EndsWith(".ashx", StringComparison.OrdinalIgnoreCase);
        if (solicitante) AccesoIniciativas.Rechazar(ctx, esHandler, motivo);
        else AccesoAdmin.Rechazar(ctx, esHandler);
        return false;
    }

    public void Dispose() { }
}
