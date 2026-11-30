// Prueba de humo SIN SQL de handlers/admin_iniciativas_solicitudes.ashx y de
// App_Code/SolicitudCambioAdmin.cs: quien puede enviar / revisar, que lo que
// manda el navegador como usuario, rol o clasificacion se ignora, el
// interruptor propio, la validacion de formato y el flujo de aplicar /
// rechazar con un almacen y un validador falsos. La base de verdad (sql/22)
// se prueba en SolicitudesCambioSqlLocalDbSmoke.
//
// Compilar y correr desde la raiz del repo (como AccesoAdminHttpSmoke):
//   csc /target:library /out:adm.dll ... App_Code\*.cs
//   csc /target:library /out:hnd.dll /r:adm.dll ... h\*.cs   (handlers sin la linea 1)
//   csc /out:SolicitudesCambioHttpSmoke.exe /r:adm.dll /r:hnd.dll /r:System.dll /r:System.Core.dll
//       /r:System.Web.dll tools\tests\SolicitudesCambioHttpSmoke.cs
using System;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Principal;
using System.Web;

// CatPersona + CatCategoriaDueno sin SQL (AccesoIniciativas.FuenteDuenos).
sealed class DuenosPso : IFuenteDuenosVigentes
{
    public readonly List<PersonaCatalogo> Personas = new List<PersonaCatalogo>();
    public readonly List<DirectorioOrganizacional.Dueno> Filas = new List<DirectorioOrganizacional.Dueno>();
    public int Lecturas;
    public bool Lanza;
    public DuenosPso Persona(string nombre, string correo) { Personas.Add(new PersonaCatalogo { Nombre = nombre, Correo = correo }); return this; }
    public DuenosPso Fila(string po, string so) { Filas.Add(new DirectorioOrganizacional.Dueno { CategoriaN2 = "/A/" + po, C1 = "/A", Po = po, So = so, Director = "Dir", Vigente = true }); return this; }
    // Otra categoria del mismo PO (sql/38: el equipo del PO).
    public DuenosPso FilaEn(string categoria, string po, string so, bool vigente) { Filas.Add(new DirectorioOrganizacional.Dueno { CategoriaN2 = categoria, C1 = "/B", Po = po, So = so, Director = "Dir", Vigente = vigente }); return this; }
    public DuenosVigentes Leer()
    {
        Lecturas++;
        if (Lanza) throw new InvalidOperationException("CatPersona no se pudo leer");
        var filas = Filas.Select(f => new DirectorioOrganizacional.Dueno { CategoriaN2 = f.CategoriaN2, C1 = f.C1, Po = f.Po, So = f.So, Director = f.Director, Vigente = f.Vigente }).ToList();
        return new DuenosVigentes { Personas = new List<PersonaCatalogo>(Personas), Directorio = new DirectorioOrganizacional(filas, new Dictionary<string, string>()) };
    }
}

sealed class RolesFalsos : IFuenteRolesAdmin
{
    public readonly Dictionary<string, string[]> Filas = new Dictionary<string, string[]>();
    public RolesFalsos Con(string cuenta, params string[] accesos) { Filas[cuenta.Trim().ToUpperInvariant()] = accesos; return this; }
    public IList<string> AccesosDe(string cuenta)
    {
        string[] f;
        return Filas.TryGetValue(cuenta.Trim().ToUpperInvariant(), out f) ? f : new string[0];
    }
}

sealed class AlmacenFalso : IAlmacenSolicitudesCambio
{
    public readonly List<string> Llamadas = new List<string>();
    public PeticionSolicitudCambio UltimaPeticion;
    public string UltimoUsuario, UltimoRol, UltimoRevisor, UltimoComentario;
    public List<ClasificacionSolicitud> UltimasClasificaciones;
    public Dictionary<string, object> Detalle_;
    public List<Dictionary<string, object>> Lista_ = new List<Dictionary<string, object>>();
    public ErrorSolicitudCambio LanzarAlAplicar, LanzarAlEnviar;
    public int UltimoNumeroFallo;
    // Lo que "devuelve la base" al enviar (seccion AV: reintento = Repetida).
    public int IdEnviar = 7;
    public bool RepetidaEnviar;
    public Exception LanzarOtroAlEnviar;   // p. ej. tiempo agotado (EnvioNoConfirmado)
    // Seccion AR: el estado que "deja la base" tras revisar con exito (la
    // relectura del aviso lo ve); y el 51202 de un rechazo ya revisado.
    public string EstadoTrasRevisar;
    public ErrorSolicitudCambio LanzarAlRechazar;

    public ResultadoEnvioSolicitud Enviar(PeticionSolicitudCambio p, string usuario, string rol)
    {
        Llamadas.Add("Enviar"); UltimaPeticion = p; UltimoUsuario = usuario; UltimoRol = rol;
        if (LanzarAlEnviar != null) throw LanzarAlEnviar;
        if (LanzarOtroAlEnviar != null) throw LanzarOtroAlEnviar;
        return new ResultadoEnvioSolicitud { IdSolicitud = IdEnviar, Repetida = RepetidaEnviar };
    }
    public List<Dictionary<string, object>> Listar(string estado, int maximo) { Llamadas.Add("Listar:" + estado); return Lista_; }
    public Dictionary<string, object> Detalle(int id) { Llamadas.Add("Detalle:" + id); return Detalle_; }
    public void Rechazar(int id, string revisor, string comentario)
    {
        Llamadas.Add("Rechazar:" + id); UltimoRevisor = revisor; UltimoComentario = comentario;
        if (LanzarAlRechazar != null) throw LanzarAlRechazar;
        Revisada();
    }
    public void Aplicar(int id, string revisor, string comentario, List<ClasificacionSolicitud> cls, DateTime hoy)
    {
        Llamadas.Add("Aplicar:" + id); UltimoRevisor = revisor; UltimoComentario = comentario; UltimasClasificaciones = cls;
        if (LanzarAlAplicar != null) throw LanzarAlAplicar;
        Revisada();
    }
    void Revisada() { if (EstadoTrasRevisar != null && Detalle_ != null) Detalle_["estado"] = EstadoTrasRevisar; }
    public void RegistrarFallo(int id, string revisor, int numero, string mensaje) { Llamadas.Add("RegistrarFallo:" + numero); UltimoRevisor = revisor; UltimoNumeroFallo = numero; }
}

// sql/41 sin SQL: lo que el handler pide cancelar / reemplazar.
sealed class CancelacionesFalsas : ICancelacionSolicitudesCambio
{
    public readonly List<string> Llamadas = new List<string>();
    public string UltimoUsuario, UltimoRol, UltimoMotivo;
    public PeticionSolicitudCambio UltimaPeticion;
    public Exception Lanza;
    public void Cancelar(int id, string usuario, string motivo)
    {
        Llamadas.Add("Cancelar:" + id); UltimoUsuario = usuario; UltimoMotivo = motivo;
        if (Lanza != null) throw Lanza;
    }
    public ResultadoEnvioSolicitud Reemplazar(int original, string motivoCancelacion, PeticionSolicitudCambio p, string usuario, string rol)
    {
        Llamadas.Add("Reemplazar:" + original); UltimoUsuario = usuario; UltimoRol = rol; UltimoMotivo = motivoCancelacion; UltimaPeticion = p;
        if (Lanza != null) throw Lanza;
        return new ResultadoEnvioSolicitud { IdSolicitud = 9, Repetida = false };
    }
}

// "Mis solicitudes" sin SQL: el estado de ahora de una solicitud de la cuenta.
sealed class MiasFalsas : ILectorMisSolicitudesCambio
{
    public readonly List<string> Llamadas = new List<string>();
    public string Estado = "APLICADA";
    public List<Dictionary<string, object>> ListarDe(string cuenta, string estado, int maximo) { Llamadas.Add("ListarDe"); return new List<Dictionary<string, object>>(); }
    public Dictionary<string, object> DetalleDe(int id, string cuenta)
    {
        Llamadas.Add("DetalleDe:" + id + ":" + cuenta);
        return new Dictionary<string, object> { { "id", id }, { "estado", Estado }, { "solicitado_por", cuenta } };
    }
}

public static class SolicitudesCambioHttpSmoke
{
    static int fallos = 0;
    // Lo que manda el navegador desde una pagina del propio sitio
    // (AccesoAdmin.ExigirMismoOrigen). Sin IIS los headers del request son
    // de solo lectura: se abren por reflexion solo para ponerlo.
    static void CabeceraNavegador(HttpRequest req, string nombre, string valor)
    {
        var h = req.Headers;
        var t = typeof(System.Collections.Specialized.NameObjectCollectionBase);
        var f = System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Instance;
        var ro = t.GetProperty("IsReadOnly", f);
        ro.SetValue(h, false, null);
        t.GetMethod("BaseSet", f, null, new[] { typeof(string), typeof(object) }, null)
         .Invoke(h, new object[] { nombre, new System.Collections.ArrayList { valor } });
        ro.SetValue(h, true, null);
    }
    // El diagnostico "aviso_teams" de la respuesta (AvisoTeams.Diagnostico).
    static string Aviso(string cuerpo)
    {
        try
        {
            var d = new System.Web.Script.Serialization.JavaScriptSerializer().Deserialize<Dictionary<string, object>>(cuerpo);
            object v;
            return d != null && d.TryGetValue("aviso_teams", out v) ? v as string : "(sin llave)";
        }
        catch (Exception) { return "(no JSON)"; }
    }


    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado); var o = Convert.ToString(obtenido);
        var ok = e == o; if (!ok) fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    const string ADM = @"SORIANA\t_adm";
    const string MOD = @"SORIANA\t_mod";
    const string VIEWER = @"SORIANA\t_nadie";

    static string Correr(string metodo, string query, string cuenta, string[][] campos, out int estado)
    {
        var sw = new StringWriter();
        var ctx = new HttpContext(new HttpRequest("admin_iniciativas_solicitudes.ashx",
            "http://localhost/handlers/admin_iniciativas_solicitudes.ashx", query ?? ""), new HttpResponse(sw));
        if (cuenta != null)
            ctx.User = new GenericPrincipal(new GenericIdentity(cuenta, cuenta.Length == 0 ? "" : "Negotiate"), new string[0]);
        HttpContext.Current = ctx;
        var req = ctx.Request;
        typeof(HttpRequest).GetField("_httpMethod", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(req, metodo);
        CabeceraNavegador(req, "Sec-Fetch-Site", "same-origin");
        if (campos != null)
        {
            var tipoForm = typeof(HttpRequest).Assembly.GetType("System.Web.HttpValueCollection");
            var form = (NameValueCollection)Activator.CreateInstance(tipoForm, true);
            foreach (var c in campos) form.Add(c[0], c[1]);
            typeof(HttpRequest).GetField("_form", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(req, form);
        }
        new AdminIniciativasSolicitudes().ProcessRequest(ctx);
        estado = ctx.Response.StatusCode;
        HttpContext.Current = null;
        return sw.ToString();
    }

    static string[][] F(params string[] kv)
    {
        var l = new List<string[]>();
        for (var i = 0; i < kv.Length; i += 2) l.Add(new[] { kv[i], kv[i + 1] });
        return l.ToArray();
    }

    static readonly string Llave = Guid.NewGuid().ToString();

    static Dictionary<string, object> Pendiente(string tipo, string solicitante, params Dictionary<string, object>[] cats)
    {
        return new Dictionary<string, object>
        {
            { "id", 5 }, { "folio", "PRB 2026-000001" }, { "tipo", tipo }, { "estado", "PENDIENTE" },
            { "estado_anterior", "En Soluci\u00f3n" }, { "estado_nuevo", tipo == "ESTADO" ? "En Monitoreo" : null },
            { "subestado_anterior", null }, { "subestado_nuevo", null },
            { "campo_fecha", tipo == "ESTADO" ? "FechaSolucion" : null }, { "fecha_anterior", tipo == "ESTADO" ? "2026-11-15" : null },
            { "fecha_nueva", tipo == "ESTADO" ? "2026-12-05" : null }, { "solicitado_por", solicitante },
            { "categorias_detalle", cats.Cast<object>().ToList() },
            { "actual", new Dictionary<string, object> { { "estado", "En Soluci\u00f3n" }, { "subestado", null }, { "FechaSolucion", "2026-11-15" } } },
            { "fecha_actual", "2026-11-15" },
        };
    }

    static Dictionary<string, object> Cat(string accion, string ruta, string pctNuevo, string ti, string ta, string pctAnt, string pctAct, bool ligada)
    {
        return new Dictionary<string, object>
        {
            { "categoria", ruta }, { "accion", accion }, { "pct_nuevo", pctNuevo }, { "pct_anterior", pctAnt }, { "pct_actual", pctAct },
            { "tipo_iniciativa", ti }, { "tipo_agrupado", ta }, { "ligada", ligada }, { "ligada_alguna_vez", ligada },
        };
    }

    // ---- AV) NEW_REQUEST de Change request (App_Code/AvisoNuevaSolicitud.cs) ----
    // Por el handler real (accion=enviar), con el almacen falso y un
    // transporte falso: nunca Power Automate. UN aviso por solicitud nueva
    // confirmada (NEW_REQUEST|Change request|correo|nombre|#id|fecha); ninguno
    // si es repetida o si la base o la validacion fallan; correo / nombre sin
    // resolver = posicion vacia; un fallo del aviso no cambia la respuesta.
    // AV11-12: tras un COMMIT sin respuesta, el reintento recupera UN aviso
    // solo dentro de la ventana y una sola vez.
    sealed class TransporteAvisoFalso : ITransporteAvisoTeams
    {
        public int Estado = 202;
        public Exception Lanza;
        public readonly List<string> Cuerpos = new List<string>();
        public int Post(Uri url, byte[] cuerpo, int timeoutMs)
        {
            Cuerpos.Add(System.Text.Encoding.UTF8.GetString(cuerpo));
            if (Lanza != null) throw Lanza;
            return Estado;
        }
    }

    sealed class SinFichas : IFuenteFichasUsuariosAdmin
    {
        public Dictionary<string, FichaUsuarioAdmin> Leer(ICollection<string> claves) { return new Dictionary<string, FichaUsuarioAdmin>(StringComparer.Ordinal); }
    }

    // El text del TextBlock (formato "texto"), o null.
    static string Texto(string cuerpo)
    {
        var m = new System.Web.Script.Serialization.JavaScriptSerializer().Deserialize<Dictionary<string, object>>(cuerpo);
        var adj = (Dictionary<string, object>)((System.Collections.ArrayList)m["attachments"])[0];
        var bloque = (Dictionary<string, object>)((System.Collections.ArrayList)((Dictionary<string, object>)adj["content"])["body"])[0];
        return bloque["text"] as string;
    }

    static void Avisos(AlmacenFalso alm, string[][] envioValido)
    {
        var t = new TransporteAvisoFalso();
        var configurado = true;
        AvisoNuevaSolicitud.Avisador = delegate
        {
            return new AvisoTeams(delegate { return configurado ? "https://prueba.invalid/hook?sig=FALSO" : ""; }, t, null, 1000);
        };
        AvisoNuevaSolicitud.AhoraUtc = delegate { return new DateTime(2026, 11, 19, 18, 0, 0, DateTimeKind.Utc); };
        AvisoNuevaSolicitud.SolicitanteCambio = AvisoNuevaSolicitud.ResolverSolicitanteCambio;
        var fuenteAntes = NombreSolicitante.Fuente;
        var fechaCambioAntes = AvisoNuevaSolicitud.FechaCambioUtc;
        NombreSolicitante.Fuente = new SinFichas();
        PersistenciaSolicitudesCambio.ForzadaParaPruebas = true;
        int estado; string cuerpo;
        try
        {
            alm.IdEnviar = 57; alm.RepetidaEnviar = false; alm.LanzarAlEnviar = null; alm.LanzarOtroAlEnviar = null;
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV1 nueva: 200 enviada", "200|True", estado + "|" + cuerpo.Contains("\"enviada\":true"));
            Check("AV1 nueva: exactamente un aviso", 1, t.Cuerpos.Count);
            Check("AV1 texto: seis campos, Change request, correo y nombre de quien envio (CatPersona), #id, fecha",
                  "NEW_REQUEST|Change request|t_mod@soriana.com|Mod Uno|#57|2026-11-19",
                  t.Cuerpos.Count == 1 ? Texto(t.Cuerpos[0]) : null);
            Check("AV1 respuesta igual que sin aviso", true, cuerpo.Contains("\"id_solicitud\":57") && cuerpo.Contains("\"repetida\":false"));
            Check("AVD1 nueva: aviso_teams = Enviado", "Enviado", Aviso(cuerpo));

            t.Cuerpos.Clear(); alm.RepetidaEnviar = true;
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV2 reintento (Repetida): 200 sin aviso", "200|0|True", estado + "|" + t.Cuerpos.Count + "|" + cuerpo.Contains("\"repetida\":true"));
            Check("AVD2 reintento: aviso_teams = NoAplica", "NoAplica", Aviso(cuerpo));
            alm.RepetidaEnviar = false;

            t.Cuerpos.Clear(); t.Estado = 500;
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV3 Power Automate 500: la solicitud sigue enviada (200)", "200|True|1", estado + "|" + cuerpo.Contains("\"enviada\":true") + "|" + t.Cuerpos.Count);
            Check("AVD3 Power Automate 500: aviso_teams = Fallido", "Fallido", Aviso(cuerpo));
            t.Estado = 202;

            t.Cuerpos.Clear(); t.Lanza = new System.Net.WebException("t", System.Net.WebExceptionStatus.Timeout);
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV4 timeout del aviso: 200 enviada, no EnvioNoConfirmado", "200|True|False", estado + "|" + cuerpo.Contains("\"enviada\":true") + "|" + cuerpo.Contains("EnvioNoConfirmado"));
            t.Lanza = null;

            // ADM sin CatPersona ni UsuariosAdmin: correo y nombre sin resolver.
            t.Cuerpos.Clear();
            cuerpo = Correr("POST", "accion=enviar", ADM, envioValido, out estado);
            Check("AV5 solicitante sin resolver: 200 enviada, aviso con correo y nombre vacios", "200|True|NEW_REQUEST|Change request|||#57|2026-11-19",
                  estado + "|" + cuerpo.Contains("\"enviada\":true") + "|" + (t.Cuerpos.Count == 1 ? Texto(t.Cuerpos[0]) : "n=" + t.Cuerpos.Count));

            t.Cuerpos.Clear(); alm.LanzarAlEnviar = new ErrorSolicitudCambio(51201, "La base la rechazo.", null);
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV6 la base rechaza: error y sin aviso", "False|0", (estado == 200) + "|" + t.Cuerpos.Count);
            alm.LanzarAlEnviar = null;

            t.Cuerpos.Clear(); alm.LanzarOtroAlEnviar = new TimeoutException("sql");
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV7 envio no confirmado (500): sin aviso", "500|True|0", estado + "|" + cuerpo.Contains("EnvioNoConfirmado") + "|" + t.Cuerpos.Count);
            alm.LanzarOtroAlEnviar = null;

            t.Cuerpos.Clear();
            var sinMotivo = new List<string[]>();
            foreach (var c in envioValido) if (c[0] != "folio") sinMotivo.Add(c);
            cuerpo = Correr("POST", "accion=enviar", MOD, sinMotivo.ToArray(), out estado);
            Check("AV8 validacion falla: sin aviso", "False|0", (estado == 200) + "|" + t.Cuerpos.Count);

            t.Cuerpos.Clear(); configurado = false;
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV9 webhook apagado: 200 enviada, sin aviso", "200|True|0", estado + "|" + cuerpo.Contains("\"enviada\":true") + "|" + t.Cuerpos.Count);
            Check("AVD9 webhook apagado: aviso_teams = Desactivado", "Desactivado", Aviso(cuerpo));
            configurado = true;

            t.Cuerpos.Clear(); alm.IdEnviar = 58;
            Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            alm.IdEnviar = 59;
            Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV10 dos solicitudes nuevas = dos avisos, cada una con su numero", "#58|#59",
                  t.Cuerpos.Count == 2 ? Texto(t.Cuerpos[0]).Split('|')[4] + "|" + Texto(t.Cuerpos[1]).Split('|')[4] : "n=" + t.Cuerpos.Count);

            // AV11 COMMIT y luego timeout (500 EnvioNoConfirmado, sin aviso); el
            // reintento con la MISMA llave (Repetida = 1) recupera UN aviso si la
            // solicitud es reciente; el siguiente reintento ya no.
            var fechaCambio = (DateTime?)new DateTime(2026, 11, 19, 17, 55, 0, DateTimeKind.Utc);
            AvisoNuevaSolicitud.FechaCambioUtc = delegate { return fechaCambio; };
            t.Cuerpos.Clear(); alm.IdEnviar = 60; alm.LanzarOtroAlEnviar = new TimeoutException("sql tras COMMIT");
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV11 primer envio no confirmado: 500 sin aviso", "500|0", estado + "|" + t.Cuerpos.Count);
            alm.LanzarOtroAlEnviar = null; alm.RepetidaEnviar = true;
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV11 reintento (Repetida): 200 enviada y UN aviso recuperado", "200|True|1|NEW_REQUEST|Change request|t_mod@soriana.com|Mod Uno|#60|2026-11-19",
                  estado + "|" + cuerpo.Contains("\"repetida\":true") + "|" + t.Cuerpos.Count + "|" + (t.Cuerpos.Count == 1 ? Texto(t.Cuerpos[0]) : ""));
            Check("AVD11 reintento recuperado: aviso_teams = Enviado", "Enviado", Aviso(cuerpo));
            t.Cuerpos.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV11 segundo reintento: sin duplicado (NoAplica)", "200|0|NoAplica", estado + "|" + t.Cuerpos.Count + "|" + Aviso(cuerpo));

            // AV12 repetida vieja (fuera de la ventana), sin fecha o con la lectura caida: no avisa y responde 200.
            alm.IdEnviar = 61; fechaCambio = new DateTime(2026, 11, 19, 17, 0, 0, DateTimeKind.Utc);
            t.Cuerpos.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV12 repetida fuera de la ventana: 200 sin aviso", "200|0|NoAplica", estado + "|" + t.Cuerpos.Count + "|" + Aviso(cuerpo));
            alm.IdEnviar = 62; fechaCambio = null;
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV12 repetida sin fecha: 200 sin aviso", "200|0|NoAplica", estado + "|" + t.Cuerpos.Count + "|" + Aviso(cuerpo));
            alm.IdEnviar = 63;
            AvisoNuevaSolicitud.FechaCambioUtc = delegate { throw new InvalidOperationException("detalle caido"); };
            cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
            Check("AV12 lectura de la fecha falla: 200 sin aviso", "200|True|0|NoAplica",
                  estado + "|" + cuerpo.Contains("\"enviada\":true") + "|" + t.Cuerpos.Count + "|" + Aviso(cuerpo));
        }
        finally
        {
            AvisoNuevaSolicitud.FechaCambioUtc = fechaCambioAntes;
            PersistenciaSolicitudesCambio.ForzadaParaPruebas = null;
            NombreSolicitante.Fuente = fuenteAntes;
            AvisoNuevaSolicitud.Avisador = delegate { return AvisoTeams.Sitio; };
            alm.IdEnviar = 7; alm.RepetidaEnviar = false; alm.LanzarAlEnviar = null; alm.LanzarOtroAlEnviar = null;
        }
    }

    // ---- AR) REQUEST_APPROVED / REQUEST_REJECTED de Change request ----------
    // (App_Code/AvisoRevisionSolicitud.cs) por el handler real. Envia MOD
    // (t_mod, en CatPersona); revisa ADM (t_adm): el mensaje privado va al
    // solicitante, nunca al revisor; [5] = folio al aplicar, comentario al
    // rechazar; un fallo del aviso no cambia la respuesta.
    static Dictionary<string, object> PendienteDe(string solicitante, string rol)
    {
        var d = Pendiente("ESTADO", solicitante);
        d["rol_solicitante"] = rol;
        return d;
    }

    static void AvisosRevision(AlmacenFalso alm)
    {
        var t = new TransporteAvisoFalso();
        var configurado = true;
        AvisoRevisionSolicitud.Avisador = delegate
        {
            return new AvisoTeams(delegate { return configurado ? "https://prueba.invalid/hook?sig=FALSO" : ""; }, t, null, 1000);
        };
        AvisoRevisionSolicitud.SolicitanteCambio = AvisoNuevaSolicitud.ResolverSolicitanteCambio;
        var fuenteAntes = NombreSolicitante.Fuente;
        NombreSolicitante.Fuente = new SinFichas();
        PersistenciaSolicitudesCambio.ForzadaParaPruebas = true;
        alm.EstadoTrasRevisar = null;
        int estado; string cuerpo;
        try
        {
            alm.Detalle_ = PendienteDe(MOD, "MOD"); alm.EstadoTrasRevisar = "APLICADA"; alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5", "comentario", "ok"), out estado);
            Check("AR1 aplicar: 200 aplicada y un aviso", "200|True|1", estado + "|" + cuerpo.Contains("\"aplicada\":true") + "|" + t.Cuerpos.Count);
            Check("AR1 texto: solicitante (no el revisor) y [5] = folio de la iniciativa, no el id",
                  "REQUEST_APPROVED|Change request|t_mod@soriana.com|Mod Uno|#5|PRB 2026-000001", t.Cuerpos.Count == 1 ? Texto(t.Cuerpos[0]) : null);
            Check("AR1 relee la solicitud despues de aplicar", "Detalle:5,Aplicar:5,Detalle:5", string.Join(",", alm.Llamadas.ToArray()));
            Check("ARD1 aplicar: aviso_teams = Enviado", "Enviado", Aviso(cuerpo));

            t.Cuerpos.Clear(); alm.Detalle_ = PendienteDe(MOD, "MOD"); alm.EstadoTrasRevisar = "RECHAZADA";
            cuerpo = Correr("POST", "accion=rechazar", ADM, F("id", "5", "comentario", "No procede"), out estado);
            Check("AR2 rechazar: 200 rechazada y un aviso", "200|True|1", estado + "|" + cuerpo.Contains("\"rechazada\":true") + "|" + t.Cuerpos.Count);
            Check("ARD2 rechazar: aviso_teams = Enviado", "Enviado", Aviso(cuerpo));
            Check("AR2 texto: solicitante y [5] = comentario", "REQUEST_REJECTED|Change request|t_mod@soriana.com|Mod Uno|#5|No procede",
                  t.Cuerpos.Count == 1 ? Texto(t.Cuerpos[0]) : null);

            t.Cuerpos.Clear(); alm.Detalle_ = PendienteDe(MOD, "MOD"); alm.Detalle_["estado"] = "APLICADA"; alm.EstadoTrasRevisar = null;
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5"), out estado);
            Check("AR3 aplicar ya revisada: 409 sin aviso", "409|0", estado + "|" + t.Cuerpos.Count);
            alm.LanzarAlRechazar = new ErrorSolicitudCambio(51202, "Ya revisada.", null);
            cuerpo = Correr("POST", "accion=rechazar", ADM, F("id", "5", "comentario", "x"), out estado);
            Check("AR3 rechazar ya revisada (51202): 409 sin aviso", "409|0", estado + "|" + t.Cuerpos.Count);
            alm.LanzarAlRechazar = null;

            alm.Detalle_ = PendienteDe(MOD, "MOD"); alm.LanzarAlAplicar = new ErrorSolicitudCambio(51204, "Desactualizada.", null);
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5"), out estado);
            Check("AR4 la base rechaza la aplicacion: sin aviso", "409|0", estado + "|" + t.Cuerpos.Count);
            alm.LanzarAlAplicar = null;

            t.Estado = 500; alm.Detalle_ = PendienteDe(MOD, "MOD"); alm.EstadoTrasRevisar = "APLICADA";
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5"), out estado);
            Check("AR5 Power Automate 500: sigue aplicada (200), no AplicacionNoConfirmada", "200|True|False|1",
                  estado + "|" + cuerpo.Contains("\"aplicada\":true") + "|" + cuerpo.Contains("AplicacionNoConfirmada") + "|" + t.Cuerpos.Count);
            t.Estado = 202; t.Cuerpos.Clear();
            t.Lanza = new System.Net.WebException("t", System.Net.WebExceptionStatus.Timeout);
            alm.Detalle_ = PendienteDe(MOD, "MOD"); alm.EstadoTrasRevisar = "RECHAZADA";
            cuerpo = Correr("POST", "accion=rechazar", ADM, F("id", "5", "comentario", "x"), out estado);
            Check("AR5 timeout del aviso: sigue rechazada (200)", "200|True", estado + "|" + cuerpo.Contains("\"rechazada\":true"));
            t.Lanza = null; t.Cuerpos.Clear();

            // PO/SO que no esta en CatPersona: sin correo, no se envia a nadie.
            alm.Detalle_ = PendienteDe(@"SORIANA\t_posin", "PSO"); alm.EstadoTrasRevisar = "APLICADA";
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5"), out estado);
            Check("AR6 PSO sin CatPersona: 200 aplicada, ningun aviso", "200|True|0", estado + "|" + cuerpo.Contains("\"aplicada\":true") + "|" + t.Cuerpos.Count);
            Check("ARD6 PSO sin correo: aviso_teams = Invalido (no se envia a otra persona)", "Invalido", Aviso(cuerpo));
            t.Cuerpos.Clear();

            // AB  Alice (t_mod) envia, Bob (t_adm) revisa, y Bob TAMBIEN se
            //     resuelve en CatPersona: si el aviso usara al revisor, saldria
            //     con su correo. Sin esto "el revisor no viaja" pasaria aunque
            //     el codigo leyera al revisor (no tendria correo que enviar).
            var personasAntes = SolicitudesCambio.PersonasSolicitante;
            SolicitudesCambio.PersonasSolicitante = delegate
            {
                return new List<PersonaCatalogo> { new PersonaCatalogo { Nombre = "Alice Solicitante", Correo = "t_mod@soriana.com" },
                    new PersonaCatalogo { Nombre = "Bob Revisor", Correo = "t_adm@soriana.com" } };
            };
            try
            {
                Check("AB Bob (revisor) si se resuelve a un correo", "t_adm@soriana.com",
                      AvisoNuevaSolicitud.ResolverSolicitanteCambio(IdentidadWindows.Desde(ADM, true), "ADM").Correo);
                var ab = new[]
                {
                    new[] { "aplicar", "APLICADA", "REQUEST_APPROVED|Change request|t_mod@soriana.com|Alice Solicitante|#5|PRB 2026-000001" },
                    new[] { "rechazar", "RECHAZADA", "REQUEST_REJECTED|Change request|t_mod@soriana.com|Alice Solicitante|#5|No procede" },
                };
                foreach (var c in ab)
                {
                    t.Cuerpos.Clear(); alm.Detalle_ = PendienteDe(MOD, "MOD"); alm.EstadoTrasRevisar = c[1];
                    cuerpo = Correr("POST", "accion=" + c[0], ADM, F("id", "5", "comentario", "No procede"), out estado);
                    var texto = t.Cuerpos.Count == 1 ? Texto(t.Cuerpos[0]) : null;
                    Check("AB " + c[0] + " por Bob: 200 y un solo aviso (Bob no es destinatario adicional)", "200|1", estado + "|" + t.Cuerpos.Count);
                    Check("AB " + c[0] + " por Bob: texto exacto, [2] = Alice", c[2], texto);
                    Check("AB " + c[0] + " por Bob: seis campos", 6, texto == null ? 0 : texto.Split('|').Length);
                    Check("AB " + c[0] + " por Bob: ni su correo ni su nombre", false, texto == null || texto.Contains("t_adm") || texto.Contains("Bob"));
                }
            }
            finally { SolicitudesCambio.PersonasSolicitante = personasAntes; }
            t.Cuerpos.Clear();

            configurado = false; alm.Detalle_ = PendienteDe(MOD, "MOD"); alm.EstadoTrasRevisar = "APLICADA"; alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5"), out estado);
            Check("AR7 webhook apagado: 200, sin aviso y sin releer la base", "200|0|Detalle:5,Aplicar:5",
                  estado + "|" + t.Cuerpos.Count + "|" + string.Join(",", alm.Llamadas.ToArray()));
            Check("ARD7 aplicar con webhook apagado: aviso_teams = Desactivado", "Desactivado", Aviso(cuerpo));
            configurado = true;
        }
        finally
        {
            PersistenciaSolicitudesCambio.ForzadaParaPruebas = null;
            NombreSolicitante.Fuente = fuenteAntes;
            AvisoRevisionSolicitud.Avisador = delegate { return AvisoTeams.Sitio; };
            alm.EstadoTrasRevisar = null; alm.LanzarAlRechazar = null; alm.LanzarAlAplicar = null; alm.Detalle_ = null;
        }
    }

    public static int Main()
    {
        AccesoAdmin.FuenteRoles = new RolesFalsos().Con(ADM, "ADM").Con(MOD, "MOD");
        var alm = new AlmacenFalso();
        SolicitudesCambio.Almacen = alm;
        // CatPersona sin SQL para el nombre de quien envio (solo pantalla).
        SolicitudesCambio.PersonasSolicitante = delegate
        {
            return new List<PersonaCatalogo> { new PersonaCatalogo { Nombre = "Mod Uno", Correo = "t_mod@soriana.com" },
                new PersonaCatalogo { Nombre = "Doble A", Correo = "t_doble@soriana.com" }, new PersonaCatalogo { Nombre = "Doble B", Correo = "t_doble@soriana.com" } };
        };
        // Sin SQL: PO / SO capturados por folio y el catalogo de cada par.
        //   000001 -> PO 1 / SO x (par del catalogo: /A/Cat 2, /A/Cat 3)
        //   000002 -> sin capturar; 000003 -> PO X / SO x (no es un par del catalogo)
        var leidasCatalogo = 0;
        var pedidosPar = new List<string>();
        SolicitudesCambio.DuenosCapturados = delegate (string folio)
        {
            if (folio == "PRB 2026-000001" || folio == "XYZ 2026-000001") return new[] { "PO 1", "SO x" };
            if (folio == "PRB 2026-000003") return new[] { "PO X", "SO x" };
            return new string[] { null, null };
        };
        SolicitudesCambio.RutasAgregables = delegate (string po, string so)
        {
            leidasCatalogo++;
            pedidosPar.Add(po + "|" + so);
            return po == "PO 1" && so == "SO x"
                ? new HashSet<string>(new[] { "/A/Cat 2", "/A/Cat 3" }, StringComparer.OrdinalIgnoreCase)
                : new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        };
        var validaciones = new List<NameValueCollection>();
        var validacionOk = true;
        SolicitudesCambio.ValidarAplicacion = delegate (NameValueCollection f)
        {
            validaciones.Add(f);
            var v = new ValidacionAplicar { Valida = validacionOk };
            if (!validacionOk) v.Errores.Add(new ErrorCampo { Campo = "pct", Mensaje = "/A/Cat 1: rebasa el 100% de la categoria." });
            return v;
        };
        // Tope al enviar, sin SQL: la iniciativa y los compromisos por folio
        // (sin dato = fuera del registro: no hay que revisar). Los casos C)
        // los llenan; lo de antes no los necesita.
        var capacidades = new Dictionary<string, SolicitudesCambio.DatosCapacidad>(StringComparer.OrdinalIgnoreCase);
        var leidasCapacidad = 0;
        var capacidadFalla = false;
        SolicitudesCambio.LeerCapacidad = delegate (string folio)
        {
            leidasCapacidad++;
            if (capacidadFalla) throw new InvalidOperationException("sin conexion");
            SolicitudesCambio.DatosCapacidad dc;
            return capacidades.TryGetValue(folio ?? "", out dc) ? dc : new SolicitudesCambio.DatosCapacidad();
        };
        int estado; string cuerpo;
        var envioValido = F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "estado", "estado_nuevo", "En Monitoreo",
                            "campo_fecha", "f_solucion", "fecha_nueva", "2026-12-05", "motivo", "Pasa a monitoreo",
                            // falsificados: se ignoran
                            "usuario", @"SORIANA\otro", "rol", "ADM", "solicitado_por", @"SORIANA\otro", "revisor", @"SORIANA\otro");

        // ---- A) quien entra ---------------------------------------------------
        PersistenciaSolicitudesCambio.ForzadaParaPruebas = true;
        cuerpo = Correr("POST", "accion=enviar", "", envioValido, out estado);
        Check("A1 anonimo no envia: 403 y el almacen no se toca", "403|0", estado + "|" + alm.Llamadas.Count);
        cuerpo = Correr("POST", "accion=enviar", VIEWER, envioValido, out estado);
        Check("A2 VIEWER (sin fila en UsuariosAdmin) no envia: 403", "403|0", estado + "|" + alm.Llamadas.Count);
        foreach (var a in new[] { "listar", "detalle&id=5", "aplicar", "rechazar" })
        {
            var metodo = a.StartsWith("listar") || a.StartsWith("detalle") ? "GET" : "POST";
            cuerpo = Correr(metodo, "accion=" + a, MOD, F("id", "5", "comentario", "x"), out estado);
            Check("A3 MOD no puede " + a.Split('&')[0] + ": 403 RolInsuficiente, nada se toca", "403|True|0",
                  estado + "|" + cuerpo.Contains("RolInsuficiente") + "|" + alm.Llamadas.Count);
        }
        cuerpo = Correr("POST", "accion=aplicar", "", F("id", "5"), out estado);
        Check("A4 anonimo no aplica: 403", "403|0", estado + "|" + alm.Llamadas.Count);

        // ---- B) enviar ---------------------------------------------------------
        cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
        Check("B1 MOD envia: 200 con el numero de la base", "200|True|True", estado + "|" + cuerpo.Contains("\"enviada\":true") + "|" + cuerpo.Contains("\"id_solicitud\":7"));
        Check("B2 usuario y rol del SERVIDOR, no del formulario", MOD + "|MOD", alm.UltimoUsuario + "|" + alm.UltimoRol);
        var p = alm.UltimaPeticion;
        Check("B3 Estado + fecha de Solucion: la etapa explicita viaja", "ESTADO|En Monitoreo|FechaSolucion|2026-12-05",
              p.Tipo + "|" + p.EstadoNuevo + "|" + p.CampoFecha + "|" + p.FechaNueva.Value.ToString("yyyy-MM-dd"));
        alm.Llamadas.Clear();
        cuerpo = Correr("POST", "accion=enviar", ADM, envioValido, out estado);
        Check("B4 ADM tambien envia (fase de pruebas), con su rol", "200|ADM", estado + "|" + alm.UltimoRol);
        alm.Llamadas.Clear();
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "estado", "estado_nuevo", "Cerrado",
                                                       "fecha_nueva", "2026-12-05", "motivo", "m"), out estado);
        Check("B5 fecha sin etapa: 422 y no se envia (no se deduce del Estado)", "422|True|0",
              estado + "|" + cuerpo.Contains("\"campo\":\"campo_fecha\"") + "|" + alm.Llamadas.Count);
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "tipo", "otros", "motivo", "m"), out estado);
        Check("B6 sin llave: 422", "422|True", estado + "|" + cuerpo.Contains("\"campo\":\"llave\""));
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "otros", "motivo", "  "), out estado);
        Check("B7 sin motivo: 422", "422|True", estado + "|" + cuerpo.Contains("\"campo\":\"motivo\""));
        cuerpo = Correr("GET", "accion=enviar", MOD, null, out estado);
        Check("B8 GET enviar: 405", 405, estado);
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "alcance",
            "pct_categoria", "/A/Cat 1", "pct_valor", "40", "agregar_categoria", "/A/Cat 2", "agregar_pct", "12",
            "agregar_tipo_iniciativa", "Inventado", "agregar_tipo_agrupado", "Inventado"), out estado);
        p = alm.UltimaPeticion;
        var pct = p.Categorias.First(c => c.Accion == "PCT");
        var agr = p.Categorias.First(c => c.Accion == "AGREGAR");
        Check("B9 % en fraccion; la clasificacion de una nueva sale del PREFIJO, no del formulario",
              "0.4000|0.1200|Problem|Problem|null|null",
              pct.Pct.ToString("0.0000", System.Globalization.CultureInfo.InvariantCulture) + "|" + agr.Pct.ToString("0.0000", System.Globalization.CultureInfo.InvariantCulture)
              + "|" + agr.TipoIniciativa + "|" + agr.TipoAgrupado + "|" + (pct.TipoIniciativa ?? "null") + "|" + (pct.TipoAgrupado ?? "null"));
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "XYZ 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
            "agregar_categoria", "/A/Cat 2", "agregar_pct", "10"), out estado);
        agr = alm.UltimaPeticion.Categorias[0];
        Check("B10 prefijo sin regla: sin clasificacion (ADM la elige al aplicar)", "200|null|null",
              estado + "|" + (agr.TipoIniciativa ?? "null") + "|" + (agr.TipoAgrupado ?? "null"));

        // ---- B11-B15) AGREGAR: catalogo de la cascada revisado en el servidor ----
        alm.Llamadas.Clear(); leidasCatalogo = 0;
        foreach (var mala in new[] { "/A", "/A/Inventada", "/Z/Cat 2" })
        {
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
                "agregar_categoria", mala, "agregar_pct", "10"), out estado);
            Check("B11 AGREGAR fuera del catalogo (carpeta / inventada / otra rama) '" + mala + "': 422 categoria, no se envia",
                  "422|True|True|0", estado + "|" + cuerpo.Contains("\"campo\":\"categoria\"") + "|" + cuerpo.Contains("ValidacionFallida") + "|" + alm.Llamadas.Count);
        }
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
            "agregar_categoria", " /a/cat 3 ", "agregar_pct", "10"), out estado);
        Check("B12 se compara como el catalogo (NBSP, espacios, sin mayusculas): 200", 200, estado);
        // Lo que manda "Tickets" (MetaCategoria.pctEntero: % ENTERO desde
        // 2026-11-05) se guarda exacto con la regla de siempre (Math.Round(pct/100, 4)).
        // Limites: 0 (minimo) y 100 (maximo).
        foreach (var caso in new[] { new[] { "43", "0.4300" }, new[] { "1", "0.0100" }, new[] { "24", "0.2400" }, new[] { "100", "1.0000" }, new[] { "0", "0.0000" } })
        {
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
                "agregar_categoria", "/A/Cat 2", "agregar_pct", caso[0]), out estado);
            Check("B12b % entero " + caso[0] + ": 200 y se guarda " + caso[1], "200|" + caso[1],
                  estado + "|" + alm.UltimaPeticion.Categorias[0].Pct.ToString("0.0000", System.Globalization.CultureInfo.InvariantCulture));
        }
        // Decimales (los que antes pasaban) y fuera de rango: 422, no se envia.
        int estado2;
        foreach (var malo in new[] { "42.86", "0.01", "12.5", "99.99", "100.0", "12.", ".5", "12,5", "101", "-1" })
        {
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
                "agregar_categoria", "/A/Cat 2", "agregar_pct", malo), out estado);
            var ligada = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
                "pct_categoria", "/A/Cat 1", "pct_valor", malo), out estado2);
            Check("B12c % '" + malo + "' (agregar y ligada): 422 con el aviso de % entero, no se envia", "422|True|422|True|0",
                  estado + "|" + cuerpo.Contains("porcentaje entero entre 0 y 100, sin decimales") + "|" + estado2 + "|" +
                  ligada.Contains("porcentaje entero entre 0 y 100, sin decimales") + "|" + alm.Llamadas.Count);
        }
        alm.Llamadas.Clear(); leidasCatalogo = 0;
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
            "pct_categoria", "/Ligada/Carpeta", "pct_valor", "15"), out estado);
        Check("B13 solo % de ligadas (aunque sea una carpeta ligada): no se revisa el catalogo, se envia", "200|0",
              estado + "|" + leidasCatalogo);
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
            "agregar_categoria", "/A/Cat 2", "agregar_pct", "150"), out estado);
        Check("B14 formato invalido: 422 sin leer el catalogo", "422|0", estado + "|" + leidasCatalogo);
        // ---- B16-B19) solo el par PO / SO capturado de la iniciativa ----
        pedidosPar.Clear(); alm.Llamadas.Clear();
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
            "agregar_categoria", "/A/Cat 3", "agregar_pct", "10"), out estado);
        Check("B16 par capturado valido: su categoria se envia; el catalogo se pide para ESE par", "200|PO 1|SO x",
              estado + "|" + (pedidosPar.Count == 1 ? pedidosPar[0] : "?"));
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000002", "llave", Llave, "tipo", "categorias", "motivo", "m",
            "agregar_categoria", "/A/Cat 2", "agregar_pct", "10"), out estado);
        Check("B17 sin PO / SO capturados: 422, no se agrega nada (no se cae a otro par)", "422|True|1",
              estado + "|" + cuerpo.Contains("no tiene Product Owner y Service Owner capturados") + "|" + pedidosPar.Count);
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000003", "llave", Llave, "tipo", "categorias", "motivo", "m",
            "agregar_categoria", "/A/Cat 2", "agregar_pct", "10"), out estado);
        Check("B18 par capturado que no esta en el catalogo: 422 (aunque la ruta sea de otro par valido)", "422|True",
              estado + "|" + cuerpo.Contains("no son un par del cat"));
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
            "agregar_categoria", "/B/Cat 4", "agregar_pct", "10"), out estado);
        Check("B19 categoria valida de OTRO par: 422 con el par de la iniciativa en el mensaje", "422|True",
              estado + "|" + cuerpo.Contains("del Product Owner y Service Owner de la iniciativa (PO 1 / SO x)"));
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000002", "llave", Llave, "tipo", "categorias", "motivo", "m",
            "pct_categoria", "/A/Cat 1", "pct_valor", "15"), out estado);
        Check("B19 sin par capturado, solo % de ligadas: se envia (las ligadas se conservan)", 200, estado);
        Check("B19 los mensajes del servidor van en ASCII escapado en el fuente", false,
              System.IO.File.ReadAllText(@"App_Code\SolicitudCambioAdmin.cs").Any(ch => ch > 127));

        // RutasDelPar: igualdad exacta de PO y SO, ruta normalizada.
        var filasCat = new List<object> {
            new Dictionary<string, object> { { "po", "PO 1" }, { "so", "SO x" }, { "categoria", "/A/Cat 2" } },
            new Dictionary<string, object> { { "po", "PO 1" }, { "so", "SO y" }, { "categoria", "/A/Cat 9" } },
            new Dictionary<string, object> { { "po", "PO 3" }, { "so", "SO x" }, { "categoria", "/B/Cat 4" } } };
        Check("B20 RutasDelPar: solo las del par exacto", "1|True|0|0",
              SolicitudesCambio.RutasDelPar(filasCat, " PO 1 ", "SO x").Count + "|" + SolicitudesCambio.RutasDelPar(filasCat, "PO 1", "SO x").Contains("/a/cat 2") +
              "|" + SolicitudesCambio.RutasDelPar(filasCat, "po 1", "SO x").Count + "|" + SolicitudesCambio.RutasDelPar(filasCat, null, "SO x").Count);

        var antes = SolicitudesCambio.RutasAgregables;
        SolicitudesCambio.RutasAgregables = delegate (string po, string so) { throw new InvalidOperationException("timeout"); };
        alm.Llamadas.Clear();
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
            "agregar_categoria", "/A/Cat 2", "agregar_pct", "10"), out estado);
        Check("B15 catalogo ilegible: 503 CatalogoNoDisponible, enviada false, nada se guarda", "503|True|True|0",
              estado + "|" + cuerpo.Contains("CatalogoNoDisponible") + "|" + cuerpo.Contains("\"enviada\":false") + "|" + alm.Llamadas.Count);
        cuerpo = Correr("POST", "accion=enviar", VIEWER, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
            "agregar_categoria", "/A/Cat 2", "agregar_pct", "10"), out estado);
        Check("B15 sin rol: 403 antes de tocar el catalogo", "403|0", estado + "|" + alm.Llamadas.Count);
        SolicitudesCambio.RutasAgregables = antes;
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "categorias", "motivo", "m",
            "pct_categoria", "/A/Cat 1", "pct_valor", "101"), out estado);
        Check("B11 % fuera de rango: 422", 422, estado);

        // ---- S) Subestado solo ADM (2026-10-26) ------------------------------
        // Quien no ve el Subestado no lo pide: subestado_nuevo de MOD = 422 y
        // nada llega al almacen; el cambio de Estado sin Subestado sigue igual.
        // El rol es el del servidor: un "rol=ADM" del formulario no cuenta.
        var conSub = F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "estado", "estado_nuevo", "Cerrado",
                       "subestado_nuevo", "Solucionado", "motivo", "m", "rol", "ADM");
        alm.Llamadas.Clear();
        cuerpo = Correr("POST", "accion=enviar", MOD, conSub, out estado);
        Check("S1 MOD pide Subestado: 422 en subestado_nuevo, nada se envia", "422|True|True|0",
              estado + "|" + cuerpo.Contains("\"campo\":\"subestado_nuevo\"") + "|" + cuerpo.Contains("Solo un administrador (ADM)") + "|" + alm.Llamadas.Count);
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "estado",
                                                       "subestado_nuevo", "Solucionado", "motivo", "m"), out estado);
        Check("S2 MOD pide SOLO Subestado: 422, nada se envia", "422|0", estado + "|" + alm.Llamadas.Count);
        cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "estado",
                                                       "estado_nuevo", "Cerrado", "motivo", "m"), out estado);
        Check("S3 MOD pide Estado sin Subestado: 200, sin Subestado", "200|MOD|Cerrado|null",
              estado + "|" + alm.UltimoRol + "|" + alm.UltimaPeticion.EstadoNuevo + "|" + (alm.UltimaPeticion.SubestadoNuevo ?? "null"));
        cuerpo = Correr("POST", "accion=enviar", ADM, conSub, out estado);
        Check("S4 ADM pide Estado y Subestado: 200, el Subestado viaja", "200|ADM|Solucionado",
              estado + "|" + alm.UltimoRol + "|" + alm.UltimaPeticion.SubestadoNuevo);
        var formSub = new System.Collections.Specialized.NameValueCollection();
        foreach (var par in conSub) formSub.Add(par[0], par[1]);
        var pSub = PeticionSolicitudCambio.DesdeFormulario(formSub);
        pSub.ExigirSubestadoDeAdm(null);
        Check("S5 sin rol resuelto (null): tambien se rechaza (falla cerrado)", "False|subestado_nuevo",
              pSub.Valida + "|" + (pSub.Errores.Count > 0 ? pSub.Errores[0].Campo : ""));

        // ---- VA) VARIOS cambios en UNA solicitud (sql/34) ---------------------
        // Sin sql/34 (interruptor apagado) no pasa: 422 y nada llega al almacen
        // (nunca se parte en varias solicitudes). Con sql/34: una sola peticion
        // con todo; las mismas reglas de rol (Subestado solo ADM) y de forma.
        var varios = F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "varios", "estado_nuevo", "Cerrado",
                       "f_analisis_nueva", "2026-12-01", "f_cierre_nueva", "2027-01-31", "titulo_nuevo", "T nuevo", "motivo", "m", "rol", "ADM");
        PersistenciaSolicitudesCambio.SolicitaVariosForzadaParaPruebas = false;
        alm.Llamadas.Clear();
        cuerpo = Correr("POST", "accion=enviar", MOD, varios, out estado);
        Check("VA1 sin sql/34: 422 que lo dice, nada se envia", "422|True|0", estado + "|" + cuerpo.Contains("sql/34") + "|" + alm.Llamadas.Count);
        PersistenciaSolicitudesCambio.SolicitaVariosForzadaParaPruebas = true;
        PersistenciaSolicitudesCambio.SolicitaDatosForzadaParaPruebas = true;   // VARIOS ya exige sql/25
        try
        {
            cuerpo = Correr("POST", "accion=enviar", MOD, varios, out estado);
            var pv = alm.UltimaPeticion;
            Check("VA2 con sql/34: UNA peticion VARIOS con todo; el rol es el del servidor", "200|1|VARIOS|Cerrado|2026-12-01|2027-01-31|True|T nuevo|MOD",
                  estado + "|" + alm.Llamadas.Count + "|" + pv.Tipo + "|" + pv.EstadoNuevo + "|" + pv.FechasVarias["FechaAnalisis"].ToString("yyyy-MM-dd") + "|" +
                  pv.FechasVarias["FechaCierre"].ToString("yyyy-MM-dd") + "|" + pv.CambiaTitulo + "|" + pv.TituloNuevo + "|" + alm.UltimoRol);
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "varios", "estado_nuevo", "Cerrado",
                                                           "subestado_nuevo", "Solucionado", "f_cierre_nueva", "2027-01-31", "motivo", "m", "rol", "ADM"), out estado);
            Check("VA3 MOD cuela Subestado en VARIOS: 422 en subestado_nuevo, nada se envia", "422|True|0",
                  estado + "|" + cuerpo.Contains("\"campo\":\"subestado_nuevo\"") + "|" + alm.Llamadas.Count);
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "varios", "estado_nuevo", "Cerrado",
                                                           "campo_fecha", "f_cierre", "fecha_nueva", "2027-01-31", "motivo", "m"), out estado);
            Check("VA4 VARIOS con campo_fecha (en vez de la fecha por etapa): 422", "422|0", estado + "|" + alm.Llamadas.Count);
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "fecha", "campo_fecha", "f_cierre",
                                                           "fecha_nueva", "2027-01-31", "f_analisis_nueva", "2026-12-01", "motivo", "m"), out estado);
            Check("VA5 una fecha por etapa en otro tipo: 422", "422|0", estado + "|" + alm.Llamadas.Count);
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "varios", "motivo", "m"), out estado);
            Check("VA6 VARIOS sin ningun cambio: 422", "422|True|0", estado + "|" + cuerpo.Contains("al menos un cambio") + "|" + alm.Llamadas.Count);
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "varios", "f_cierre_nueva", "2027-01-31",
                                                           "f_cierre_nueva", "2027-02-28", "motivo", "m"), out estado);
            Check("VA7 la misma fecha dos veces en una solicitud: 422 en f_cierre_nueva", "422|True|0",
                  estado + "|" + cuerpo.Contains("\"campo\":\"f_cierre_nueva\"") + "|" + alm.Llamadas.Count);
            PersistenciaSolicitudesCambio.SolicitaDatosForzadaParaPruebas = false;
            cuerpo = Correr("POST", "accion=enviar", MOD, varios, out estado);
            Check("VA8 VARIOS con Titulo sin el interruptor de sql/25: 422 (no 500), nada se envia", "422|True|0",
                  estado + "|" + cuerpo.Contains("sql/25") + "|" + alm.Llamadas.Count);
            PersistenciaSolicitudesCambio.SolicitaDatosForzadaParaPruebas = null;
        }
        finally
        {
            PersistenciaSolicitudesCambio.SolicitaVariosForzadaParaPruebas = null;
            PersistenciaSolicitudesCambio.SolicitaDatosForzadaParaPruebas = null;
        }

        // ---- C) interruptor apagado ------------------------------------------
        PersistenciaSolicitudesCambio.ForzadaParaPruebas = false;
        alm.Llamadas.Clear();
        cuerpo = Correr("POST", "accion=enviar", MOD, envioValido, out estado);
        Check("C1 sin sql/22: 501 PersistenciaNoHabilitada, enviada false, el almacen no se toca", "501|True|True|0",
              estado + "|" + cuerpo.Contains("PersistenciaNoHabilitada") + "|" + cuerpo.Contains("\"enviada\":false") + "|" + alm.Llamadas.Count);
        cuerpo = Correr("GET", "accion=listar", ADM, null, out estado);
        Check("C2 sin sql/22 la cola tampoco lee: 501", "501|0", estado + "|" + alm.Llamadas.Count);
        PersistenciaSolicitudesCambio.ForzadaParaPruebas = true;

        // ---- D) aplicar --------------------------------------------------------
        alm.Detalle_ = Pendiente("ESTADO", ADM);
        alm.Llamadas.Clear(); validaciones.Clear();
        cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5", "comentario", "ok", "revisor", @"SORIANA\otro"), out estado);
        Check("D1 ADM aplica la SUYA (fase de pruebas): valida y aplica; revisor = el del servidor", "200|Detalle:5,Aplicar:5|" + ADM,
              estado + "|" + string.Join(",", alm.Llamadas.ToArray()) + "|" + alm.UltimoRevisor);
        Check("D2 se valida como la edicion directa: estado y SOLO f_solucion", "modificar|En Monitoreo|2026-12-05|||",
              validaciones[0]["accion"] + "|" + validaciones[0]["estado"] + "|" + validaciones[0]["f_solucion"] + "|" + validaciones[0]["f_analisis"]
              + "|" + validaciones[0]["f_cierre"] + "|" + validaciones[0]["titulo"]);

        validacionOk = false; alm.Llamadas.Clear();
        cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5"), out estado);
        Check("D3 validacion que no pasa: 422 con el motivo, falla REGISTRADA, NO se aplica", "422|True|Detalle:5,RegistrarFallo:51230",
              estado + "|" + cuerpo.Contains("rebasa el 100%") + "|" + string.Join(",", alm.Llamadas.ToArray()));
        validacionOk = true;

        alm.Detalle_ = Pendiente("CATEGORIAS", MOD, Cat("AGREGAR", "/A/Cat 2", "10", null, null, null, null, false));
        alm.Llamadas.Clear();
        cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5"), out estado);
        Check("D4 categoria nueva sin clasificacion: 409 FaltaClasificacion, registrada, no se aplica", "409|True|Detalle:5,RegistrarFallo:51221",
              estado + "|" + cuerpo.Contains("FaltaClasificacion") + "|" + string.Join(",", alm.Llamadas.ToArray()));
        alm.Llamadas.Clear(); validaciones.Clear();
        cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5", "clas_categoria", "/A/Cat 2", "clas_tipo_iniciativa", "Problem", "clas_tipo_agrupado", "Problem"), out estado);
        Check("D5 con la clasificacion de ADM: se valida con ella y se aplica", "200|Problem|Problem|/A/Cat 2=Problem/Problem",
              estado + "|" + validaciones[0]["agregar_tipo_iniciativa"] + "|" + validaciones[0]["agregar_tipo_agrupado"] + "|"
              + alm.UltimasClasificaciones[0].Categoria + "=" + alm.UltimasClasificaciones[0].TipoIniciativa + "/" + alm.UltimasClasificaciones[0].TipoAgrupado);
        cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5", "clas_categoria", "/A/Cat 2", "clas_tipo_iniciativa", "Problem"), out estado);
        Check("D6 clasificacion desparejada: 422 ClasificacionInvalida", "422|True", estado + "|" + cuerpo.Contains("ClasificacionInvalida"));

        alm.Detalle_ = Pendiente("ESTADO", MOD);
        foreach (var n in new[] { 51204, 51202, 51010 })
        {
            alm.LanzarAlAplicar = new ErrorSolicitudCambio(n, "mensaje " + n, null);
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5"), out estado);
            Check("D7 error " + n + " de la base: 409 con su tipo y aplicada false", "409|True|True",
                  estado + "|" + cuerpo.Contains("\"numero\":" + n) + "|" + cuerpo.Contains("\"aplicada\":false"));
        }
        alm.LanzarAlAplicar = null;
        alm.Detalle_["estado"] = "APLICADA"; alm.Llamadas.Clear();
        cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5"), out estado);
        Check("D8 ya revisada: 409 sin validar ni aplicar", "409|Detalle:5", estado + "|" + string.Join(",", alm.Llamadas.ToArray()));
        alm.Detalle_ = null;
        cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "99"), out estado);
        Check("D9 no existe: 404", 404, estado);
        cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "x"), out estado);
        Check("D10 sin numero: 400", 400, estado);

        // ---- D11-D14) detalle: otras iniciativas activas de cada categoria ----
        var leidasCap = 0;
        SolicitudesCambio.Capacidad = delegate
        {
            leidasCap++;
            return new CapacidadCategoria(new[] {
                new CapacidadCategoria.Compromiso { Folio = "PRB 2026-000001", Categoria = "/A/Cat 2", Pct = 0.2m, Consume = true, Estado = "En Análisis" },
                new CapacidadCategoria.Compromiso { Folio = "PRB 2026-000009", Categoria = "/A/Cat 2", Pct = 0.3m, Consume = true, Estado = "En Solución" },
                new CapacidadCategoria.Compromiso { Folio = "PRB 2026-000010", Categoria = "/A/Cat 2", Pct = 0.4m, Consume = false, Estado = "Cerrado" } });
        };
        alm.Detalle_ = Pendiente("CATEGORIAS", MOD, Cat("AGREGAR", "/A/Cat 2", "10", null, null, null, null, false),
                                                      Cat("PCT", "/A/Cat 7", "15", null, null, "10", "10", true));
        cuerpo = Correr("GET", "accion=detalle&id=5", ADM, null, out estado);
        Check("D11 detalle ADM: cada categoria con sus otras (sin la de la solicitud ni las cerradas), una lectura", "200|True|False|False|True|1",
              estado + "|" + cuerpo.Contains("\"folio\":\"PRB 2026-000009\",\"pct\"") + "|" + cuerpo.Contains("\"folio\":\"PRB 2026-000001\",\"pct\"") + "|" +
              cuerpo.Contains("PRB 2026-000010") + "|" + cuerpo.Contains("\"otras_iniciativas\":[]") + "|" + leidasCap);
        Check("D12 lo que se pinta: % en fraccion y Estado", true, cuerpo.Contains("\"pct\":0.3") && cuerpo.Contains("Soluci"));
        SolicitudesCambio.Capacidad = delegate { throw new InvalidOperationException("timeout"); };
        cuerpo = Correr("GET", "accion=detalle&id=5", ADM, null, out estado);
        Check("D13 si la capacidad falla: 200, otras_iniciativas null y el detalle se muestra", "200|True|True",
              estado + "|" + cuerpo.Contains("\"otras_iniciativas\":null") + "|" + cuerpo.Contains("\"folio\":\"PRB 2026-000001\""));
        leidasCap = 0;
        SolicitudesCambio.Capacidad = delegate { leidasCap++; return new CapacidadCategoria(null); };
        cuerpo = Correr("GET", "accion=detalle&id=5", MOD, null, out estado);
        Check("D14 MOD: 403 y no se lee la capacidad", "403|0", estado + "|" + leidasCap);

        // Nombre de quien envio (solo pantalla): listar y detalle lo agregan;
        // solicitado_por sigue siendo la cuenta. Sin resolver o ambigua: null.
        alm.Lista_ = new List<Dictionary<string, object>>
        {
            new Dictionary<string, object> { { "id", 1 }, { "estado", "PENDIENTE" }, { "solicitado_por", MOD } },
            new Dictionary<string, object> { { "id", 2 }, { "estado", "APLICADA" }, { "solicitado_por", MOD } },
            new Dictionary<string, object> { { "id", 3 }, { "estado", "RECHAZADA" }, { "solicitado_por", MOD } },
            new Dictionary<string, object> { { "id", 4 }, { "estado", "PENDIENTE" }, { "solicitado_por", @"SORIANA\t_nadie" } },
            new Dictionary<string, object> { { "id", 5 }, { "estado", "PENDIENTE" }, { "solicitado_por", @"SORIANA\t_doble" } },
        };
        Func<string, string, int> veces = (texto, buscado) => (texto.Length - texto.Replace(buscado, "").Length) / buscado.Length;
        const string conNombre = "\"solicitante_nombre\":\"Mod Uno\"", cuentaMod = @"""solicitado_por"":""SORIANA\\t_mod""";
        cuerpo = Correr("GET", "accion=listar", ADM, null, out estado);
        Check("D15 listar: nombre en pendiente, aplicada y rechazada; la cuenta intacta", "200|3|3",
              estado + "|" + veces(cuerpo, conNombre) + "|" + veces(cuerpo, cuentaMod));
        Check("D16 listar: no resuelta y ambigua sin nombre (null)", 2, veces(cuerpo, "\"solicitante_nombre\":null"));
        alm.Lista_ = new List<Dictionary<string, object>>();
        alm.Detalle_ = Pendiente("ESTADO", MOD);
        cuerpo = Correr("GET", "accion=detalle&id=5", ADM, null, out estado);
        Check("D17 detalle: nombre y cuenta", "200|1|1", estado + "|" + veces(cuerpo, conNombre) + "|" + veces(cuerpo, cuentaMod));
        alm.Detalle_ = null;

        // ---- E) rechazar -------------------------------------------------------
        alm.Llamadas.Clear();
        cuerpo = Correr("POST", "accion=rechazar", ADM, F("id", "5", "comentario", "  "), out estado);
        Check("E1 rechazo sin comentario: 422 y no se toca", "422|0", estado + "|" + alm.Llamadas.Count);
        cuerpo = Correr("POST", "accion=rechazar", ADM, F("id", "5", "comentario", "No procede", "revisor", @"SORIANA\otro"), out estado);
        Check("E2 rechazo con comentario: el revisor es el del servidor", "200|Rechazar:5|" + ADM + "|No procede",
              estado + "|" + string.Join(",", alm.Llamadas.ToArray()) + "|" + alm.UltimoRevisor + "|" + alm.UltimoComentario);

        // ---- F) piezas puras ---------------------------------------------------
        var d = Pendiente("CATEGORIAS", MOD, Cat("PCT", "/A/Cat 1", "40", null, null, "30", "30", true),
                                            Cat("AGREGAR", "/A/Cat 2", "10", "Problem", "Problem", null, null, false));
        Check("F1 al dia: no desactualizada", false, SolicitudesCambio.Desactualizada(d));
        ((Dictionary<string, object>)((List<object>)d["categorias_detalle"])[0])["pct_actual"] = "35";
        Check("F2 el % actual ya no es el anterior: desactualizada", true, SolicitudesCambio.Desactualizada(d));
        var e = Pendiente("ESTADO", MOD);
        ((Dictionary<string, object>)e["actual"])["estado"] = "Cerrado";
        Check("F3 el Estado ya cambio: desactualizada", true, SolicitudesCambio.Desactualizada(e));
        var fm = SolicitudesCambio.ComoModificar(d, null);
        Check("F4 ComoModificar: los nombres de la edicion directa", "/A/Cat 1|40|/A/Cat 2|10|Problem",
              fm["pct_categoria"] + "|" + fm["pct_valor"] + "|" + fm["agregar_categoria"] + "|" + fm["agregar_pct"] + "|" + fm["agregar_tipo_iniciativa"]);

        // ---- G) DATOS: Titulo / PO / SO capturados (sql/25) ---------------------
        // Constantes encendidas (2026-10-21), pero sin DeteccionSolicitudesCambio
        // que haya visto sql/22 / sql/25 en la base (aqui no hay base) siguen
        // apagadas: lo prueba con LocalDB SolicitudesDatosSqlLocalDbSmoke (X).
        PersistenciaSolicitudesCambio.OlvidarParaPruebas();
        Check("G1 constantes encendidas; sin sql/22 / sql/25 vistos en la base, apagadas", "True|True|False|False",
              PersistenciaSolicitudesCambio.Habilitada + "|" + PersistenciaSolicitudesCambio.SolicitaDatos + "|" +
              PersistenciaSolicitudesCambio.SolicitaDatosActiva() + "|" + PersistenciaSolicitudesCambio.Vigente(DateTime.UtcNow));
        var forzadaG = PersistenciaSolicitudesCambio.ForzadaParaPruebas;
        PersistenciaSolicitudesCambio.ForzadaParaPruebas = null;
        PersistenciaSolicitudesCambio.Anotar(true, false, DateTime.UtcNow);
        var solo22 = PersistenciaSolicitudesCambio.Activa() + "|" + PersistenciaSolicitudesCambio.SolicitaDatosActiva();
        PersistenciaSolicitudesCambio.Anotar(true, true, DateTime.UtcNow);
        var con25 = PersistenciaSolicitudesCambio.Activa() + "|" + PersistenciaSolicitudesCambio.SolicitaDatosActiva();
        PersistenciaSolicitudesCambio.Anotar(true, true, DateTime.UtcNow - PersistenciaGestionAdmin.VigenciaRevisionSql24);
        var vencida = PersistenciaSolicitudesCambio.Vigente(DateTime.UtcNow);
        PersistenciaSolicitudesCambio.OlvidarParaPruebas();
        PersistenciaSolicitudesCambio.ForzadaParaPruebas = forzadaG;
        Check("G1b deteccion: sql/22 sola enciende Solicitar cambios, no DATOS; con sql/25 las dos; la revision vence", "True|False|True|True|False",
              solo22 + "|" + con25 + "|" + vencida);
        var envioDatos = F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "datos", "titulo_nuevo", "  Nuevo titulo ",
                           "po_nuevo", "PO 2", "motivo", "Cambio de responsable",
                           // falsificados: no hay clave para el Codigo ni para el PO de la categoria
                           "codigo", "PRB 2026-999999", "po", "PO inventado", "solicitado_por", @"SORIANA\otro");
        alm.Llamadas.Clear();
        cuerpo = Correr("POST", "accion=enviar", MOD, envioDatos, out estado);
        Check("G2 apagado: datos se rechaza (422, campo tipo, dice que faltan 23/24/25) y el almacen no se toca", "422|True|True|0",
              estado + "|" + cuerpo.Contains("\"campo\":\"tipo\"") + "|" + cuerpo.Contains("sql/25") + "|" + alm.Llamadas.Count);
        PersistenciaSolicitudesCambio.SolicitaDatosForzadaParaPruebas = true;
        try
        {
            cuerpo = Correr("POST", "accion=enviar", MOD, envioDatos, out estado);
            p = alm.UltimaPeticion;
            Check("G3 encendido: titulo + PO viajan con su bandera; SO no se pide; folio del formulario, sin Codigo aparte",
                  "200|DATOS|True|Nuevo titulo|True|PO 2|False||PRB 2026-000001",
                  estado + "|" + p.Tipo + "|" + p.CambiaTitulo + "|" + p.TituloNuevo + "|" + p.CambiaPo + "|" + p.PoNuevo + "|"
                  + p.CambiaSo + "|" + p.SoNuevo + "|" + p.Folio);
            // Una solicitud nunca deja vacios Titulo / PO / SO: pedido y vacio
            // (o solo espacios) = 422 y el almacen no se toca (peticion manipulada).
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "datos", "so_nuevo", "  ", "motivo", "m"), out estado);
            Check("G4 SO pedido vacio (solo espacios): 422 en so_nuevo, no se envia", "422|True|0",
                  estado + "|" + cuerpo.Contains("\"campo\":\"so_nuevo\"") + "|" + alm.Llamadas.Count);
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "datos", "titulo_nuevo", "", "motivo", "m"), out estado);
            Check("G4b Titulo pedido vacio: 422 en titulo_nuevo, no se envia", "422|True|0",
                  estado + "|" + cuerpo.Contains("\"campo\":\"titulo_nuevo\"") + "|" + alm.Llamadas.Count);
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "datos", "titulo_nuevo", " \u00a0 \t",
                                                           "po_nuevo", "PO 2", "motivo", "m"), out estado);
            Check("G4c Titulo de espacios (con NBSP y tab) junto a un PO valido: 422, nada se envia", "422|True|False|0",
                  estado + "|" + cuerpo.Contains("\"campo\":\"titulo_nuevo\"") + "|" + cuerpo.Contains("\"campo\":\"po_nuevo\"") + "|" + alm.Llamadas.Count);
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "datos", "po_nuevo", "", "so_nuevo", "", "motivo", "m"), out estado);
            Check("G4d PO y SO pedidos vacios: 422 en los dos, no se envia", "422|True|True|0",
                  estado + "|" + cuerpo.Contains("\"campo\":\"po_nuevo\"") + "|" + cuerpo.Contains("\"campo\":\"so_nuevo\"") + "|" + alm.Llamadas.Count);
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "datos", "so_nuevo", "SO x", "motivo", "m"), out estado);
            p = alm.UltimaPeticion;
            Check("G4e solo SO: viaja solo SO; Titulo y PO no se piden (null, no vacio)", "200|False|null|False|null|True|SO x",
                  estado + "|" + p.CambiaTitulo + "|" + (p.TituloNuevo ?? "null") + "|" + p.CambiaPo + "|" + (p.PoNuevo ?? "null") + "|" + p.CambiaSo + "|" + p.SoNuevo);
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "datos", "motivo", "m"), out estado);
            Check("G5 datos sin ningun dato: 422", "422|True|0", estado + "|" + cuerpo.Contains("\"campo\":\"tipo\"") + "|" + alm.Llamadas.Count);
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "datos", "titulo_nuevo", "t",
                                                           "estado_nuevo", "Cerrado", "motivo", "m"), out estado);
            Check("G6 datos con Estado: 422 (cada tipo trae solo lo suyo)", "422|0", estado + "|" + alm.Llamadas.Count);
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "estado", "estado_nuevo", "Cerrado",
                                                           "po_nuevo", "PO 2", "motivo", "m"), out estado);
            Check("G7 Estado con un PO colado: 422, no se envia", "422|0", estado + "|" + alm.Llamadas.Count);
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Llave, "tipo", "datos",
                                                           "po_nuevo", new string('x', 256), "motivo", "m"), out estado);
            Check("G8 PO de mas de 255: 422 en po_nuevo", "422|True", estado + "|" + cuerpo.Contains("\"campo\":\"po_nuevo\""));

            var dd = Pendiente("DATOS", MOD);
            dd["cambia_titulo"] = true; dd["titulo_anterior"] = "Titulo iniciativa"; dd["titulo_nuevo"] = "Nuevo titulo";
            dd["cambia_po"] = true; dd["po_anterior"] = "PO 1"; dd["po_nuevo"] = "PO 2";
            dd["cambia_so"] = false; dd["so_anterior"] = null; dd["so_nuevo"] = null;
            dd["actual"] = new Dictionary<string, object> { { "estado", "En Solución" }, { "titulo", "Titulo iniciativa" }, { "po", "PO 1" }, { "so", "SO x" } };
            alm.Detalle_ = dd; alm.Llamadas.Clear(); validaciones.Clear();
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5", "folio", "PRB 2026-999999", "codigo", "PRB 2026-999999", "so", "SO colado"), out estado);
            Check("G9 aplicar datos: se valida como la edicion directa con titulo / po (sin so); folio de la SOLICITUD, nada del formulario",
                  "200|Detalle:5,Aplicar:5|PRB 2026-000001|Nuevo titulo|PO 2|null|null",
                  estado + "|" + string.Join(",", alm.Llamadas.ToArray()) + "|" + validaciones[0]["folio"] + "|" + validaciones[0]["titulo"] + "|"
                  + validaciones[0]["po"] + "|" + (validaciones[0]["so"] ?? "null") + "|" + (validaciones[0]["codigo"] ?? "null"));
            Check("G10 datos al dia: no desactualizada", false, SolicitudesCambio.Desactualizada(dd));
            ((Dictionary<string, object>)dd["actual"])["po"] = "PO 3";
            Check("G11 el PO capturado ya cambio: desactualizada", true, SolicitudesCambio.Desactualizada(dd));
            ((Dictionary<string, object>)dd["actual"])["po"] = "PO 1";
            ((Dictionary<string, object>)dd["actual"])["so"] = "Otro SO";
            Check("G12 cambio en un dato que NO se pidio (SO): no desactualizada", false, SolicitudesCambio.Desactualizada(dd));
            dd["cambia_so"] = true; dd["so_nuevo"] = null; dd["so_anterior"] = "SO x";
            Check("G13 SO vacio: ComoModificar manda so = \"\" (vaciar), no lo omite", "True|",
                  (SolicitudesCambio.ComoModificar(dd, null)["so"] != null) + "|" + SolicitudesCambio.ComoModificar(dd, null)["so"]);
            // ...pero una solicitud guardada con un dato pedido y vacio (de antes
            // de que el envio lo rechazara) NUNCA se aplica: dejaria vacio el SO.
            alm.Llamadas.Clear(); validaciones.Clear();
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5"), out estado);
            Check("G13b aplicar con SO pedido vacio: 422, fallo registrado, ni se valida ni se aplica", "422|Detalle:5,RegistrarFallo:51230|0|True|False",
                  estado + "|" + string.Join(",", alm.Llamadas.ToArray()) + "|" + validaciones.Count + "|" + cuerpo.Contains("Service Owner")
                  + "|" + cuerpo.Contains("\"aplicada\":true"));
            dd["titulo_nuevo"] = "   ";
            Check("G13c DatosVacios: titulo de espacios y SO null pedidos; PO con valor no", "el T\u00edtulo|el Service Owner",
                  string.Join("|", SolicitudesCambio.DatosVacios(dd).ToArray()));
            dd["titulo_nuevo"] = "Nuevo titulo";
            dd["cambia_so"] = false; dd["so_nuevo"] = null; dd["so_anterior"] = null;
            Check("G13d sin datos vacios pedidos: DatosVacios vacio", 0, SolicitudesCambio.DatosVacios(dd).Count);
            dd["cambia_so"] = true; dd["so_nuevo"] = null; dd["so_anterior"] = "SO x";
            var otros = Pendiente("ESTADO", MOD);
            otros["cambia_titulo"] = true; otros["titulo_nuevo"] = "No";
            Check("G14 otro tipo con bandera de datos (no deberia existir: CHECK de sql/25): ComoModificar no la manda", "null",
                  SolicitudesCambio.ComoModificar(otros, null)["titulo"] ?? "null");

            // La validacion REAL de aplicar (sin SQL): ComoModificar ->
            // PeticionModificarAdmin -> ValidadorGestionAdmin con el catalogo.
            var catalogo = new CatalogoSolicitud(new object[] { "PRB" }, new[]
            {
                new CatalogoSolicitud.Asignacion { Po = "PO 1", So = "SO x", Categoria = "/A/Cat 1", Director = "Dir A" },
                new CatalogoSolicitud.Asignacion { Po = "PO 2", So = "SO z", Categoria = "/B/Cat 3", Director = "Dir B" },
            });
            var estados = new EstadosProblem(new[] { "En Solución" }, new string[0], new[] { "Problem" }, new[] { "Problem" });
            var actualIni = IniciativaActual.DesdeRegistro(new Dictionary<string, object>
            {
                { "folio", "PRB 2026-000001" }, { "titulo", "Titulo iniciativa" }, { "titulo_problem", "Titulo iniciativa" },
                { "estado", "En Solución" }, { "po_capturado", "PO 1" }, { "so_capturado", "SO x" }, { "sin_categoria", false },
                { "categorias", new List<object> { new Dictionary<string, object> { { "categoria", "/A/Cat 1" }, { "pct_dism", 0.3 }, { "agrup", "Problem" } } } },
            });
            Func<Dictionary<string, object>, ResultadoGestionAdmin> real = det =>
                new ValidadorGestionAdmin().Modificar(PeticionModificarAdmin.DesdeFormulario(SolicitudesCambio.ComoModificar(det, null)),
                                                      actualIni, new CapacidadCategoria.Compromiso[0], catalogo, estados);
            // HISTORICO: una solicitud de antes del % entero (pct_nuevo con
            // decimales, guardada en adm.SolicitudCambioCategoria) se sigue
            // aprobando con la validacion de aplicar de siempre.
            var historica = Pendiente("CATEGORIAS", MOD, Cat("PCT", "/A/Cat 1", "12.5", null, null, "30", "30", true));
            var rh = real(historica);
            var fh = SolicitudesCambio.ComoModificar(historica, null);
            Check("G14b solicitud historica con 12.5%: ComoModificar la manda tal cual y aplicar la valida", "12.5|True",
                  fh["pct_valor"] + "|" + rh.Valida);
            dd["cambia_so"] = false; dd["so_nuevo"] = null; dd["so_anterior"] = null;
            var sinDuenos = real(dd);
            Check("G15 sin sql/24 (ModificaDuenosYQuita false): el PO pedido NO se aplica (error po); nunca en silencio", "False|po",
                  sinDuenos.Valida + "|" + string.Join(",", sinDuenos.Errores.Select(x => x.Campo ?? "-").ToArray()));
            PersistenciaGestionAdmin.ModificaDuenosYQuitaForzadaParaPruebas = true;
            try
            {
                var ok = real(dd);
                var plan = PlanificadorGestionAdmin.Modificar(PeticionModificarAdmin.DesdeFormulario(SolicitudesCambio.ComoModificar(dd, null)),
                                                              actualIni, ok, new DateTime(2026, 10, 20));
                Check("G16 con sql/24: titulo y PO del catalogo validan; el plan lleva el Codigo LEIDO y solo titulo / po",
                      "True|PRB 2026-000001|po=PO 2|titulo=Nuevo titulo|0",
                      ok.Valida + "|" + plan.Codigo + "|" + string.Join("|", plan.Problem.OrderBy(x => x.Key, StringComparer.Ordinal)
                          .Select(x => x.Key + "=" + x.Value).ToArray()) + "|" + plan.Pendientes.Count);
                dd["po_nuevo"] = "Alguien Inventado";
                Check("G17 PO que ya no esta en el catalogo AL APLICAR: error po (se valida al aplicar, no solo al enviar)", "False|po",
                      real(dd).Valida + "|" + string.Join(",", real(dd).Errores.Select(x => x.Campo ?? "-").ToArray()));
                dd["po_nuevo"] = "PO 2";
                var dCod = SolicitudesCambio.ComoModificar(dd, null);
                Check("G18 ComoModificar nunca trae 'codigo' (la clave que el validador rechaza)", "null", dCod["codigo"] ?? "null");
            }
            finally { PersistenciaGestionAdmin.ModificaDuenosYQuitaForzadaParaPruebas = null; }
        }
        finally { PersistenciaSolicitudesCambio.SolicitaDatosForzadaParaPruebas = null; }

        // ---- C) tope de 100% por categoria AL ENVIAR ----------------------------
        // La regla de aplicar (TopeModificacion). /T/Cat 1: otras activas 34% +
        // 11.12% = 45.12% (una que no consume no cuenta; la fila de la propia
        // tampoco): cabe hasta 54.88%. /T/Hist: otras 90% (ya excedida con el
        // 30% propio). /T/Req: la propia es ReqOpr (no consume).
        Func<string, string, decimal, bool, CapacidadCategoria.Compromiso> Comp = (folio, ruta, pctC, consume) =>
            new CapacidadCategoria.Compromiso { Folio = folio, Categoria = ruta, Pct = pctC, Consume = consume, Estado = "En Solución" };
        Func<string, string, object[][], IniciativaActual> Ini = (folio, est, cats) => IniciativaActual.DesdeRegistro(new Dictionary<string, object>
        {
            { "folio", folio }, { "titulo", "T" }, { "estado", est }, { "po_capturado", "PO 1" }, { "so_capturado", "SO x" }, { "sin_categoria", false },
            { "categorias", cats.Select(c => (object)new Dictionary<string, object> { { "categoria", c[0] }, { "pct_dism", c[1] }, { "agrup", c[2] } }).ToList() },
        });
        var compromisos = new List<CapacidadCategoria.Compromiso>
        {
            Comp("PRB 2026-000101", "/T/Cat 1", 0.20m, true),     // la propia: no cuenta contra ella
            Comp("PRB 2026-000102", "/T/Cat 1", 0.34m, true),
            Comp("PRB 2026-000103", "/T/Cat 1", 0.1112m, true),
            Comp("PRB 2026-000104", "/T/Cat 1", 0.50m, false),    // cerrada / sin agrupador: no cuenta
            Comp("PRB 2026-000102", "/T/Hist", 0.90m, true),
            Comp("PRB 2026-000102", "/T/Req", 0.95m, true),
            Comp("PRB 2026-000102", "/A/Cat 2", 0.60m, true),
        };
        capacidades["PRB 2026-000101"] = new SolicitudesCambio.DatosCapacidad
        {
            Actual = Ini("PRB 2026-000101", "En Solución", new[] { new object[] { "/T/Cat 1", 0.2, "Problem" }, new object[] { "/T/Hist", 0.3, "Problem" },
                                                                    new object[] { "/T/Req", 0.1, "ReqOpr" } }),
            Compromisos = compromisos,
        };
        capacidades["PRB 2026-000105"] = new SolicitudesCambio.DatosCapacidad
        {
            Actual = Ini("PRB 2026-000105", "Detenido", new[] { new object[] { "/T/Cat 1", 0.6, "Problem" } }), Compromisos = compromisos,
        };
        capacidades["PRB 2026-000001"] = new SolicitudesCambio.DatosCapacidad
        {
            Actual = Ini("PRB 2026-000001", "En Solución", new[] { new object[] { "/A/Cat 1", 0.3, "Problem" } }), Compromisos = compromisos,
        };
        PersistenciaSolicitudesCambio.ForzadaParaPruebas = true;
        PersistenciaSolicitudesCambio.SolicitaVariosForzadaParaPruebas = true;
        try
        {
            Func<string, string[][]> Pct = v => F("folio", "PRB 2026-000101", "llave", Guid.NewGuid().ToString(), "tipo", "categorias", "motivo", "m",
                                                "pct_categoria", "/T/Cat 1", "pct_valor", v);
            Func<string> Res = () => estado + "|" + cuerpo.Contains("CapacidadExcedida") + "|" + alm.Llamadas.Count(x => x == "Enviar");

            alm.Llamadas.Clear(); leidasCapacidad = 0;
            // % ENTERO (2026-11-05): disponible 54.88% -> se puede pedir hasta 54.
            cuerpo = Correr("POST", "accion=enviar", MOD, Pct("54"), out estado);
            Check("C1 dentro del tope (54 <= 54.88 = 100 - 34 - 11.12; el 20% propio no se suma, el pedido lo reemplaza): 200, se guarda, se leyo la capacidad",
                  "200|False|1|1", Res() + "|" + leidasCapacidad);
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, Pct("55"), out estado);
            Check("C2 55: 422 CapacidadExcedida, enviada false, NO se guarda", "422|True|0|True", Res() + "|" + cuerpo.Contains("\"enviada\":false"));
            Check("C2 ... mensaje accionable con el disponible (el mismo de aplicar), campo categoria", "True|True",
                  cuerpo.Contains("/T/Cat 1: solo tiene 54.88% disponible sin contar esta iniciativa") + "|" + cuerpo.Contains("\"campo\":\"categoria\""));
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, Pct("54.89"), out estado);
            Check("C2b 54.89 (decimales): 422 por formato, sin leer capacidad ni guardar", "422|True|0|False",
                  estado + "|" + cuerpo.Contains("porcentaje entero entre 0 y 100, sin decimales") + "|" + alm.Llamadas.Count + "|" + cuerpo.Contains("CapacidadExcedida"));
            cuerpo = Correr("POST", "accion=enviar", MOD, Pct("100"), out estado);
            Check("C3 100%: 422, no se guarda", "422|True|0", Res());

            // Misma regla y mismo mensaje que aplicar (ValidadorGestionAdmin.Modificar).
            var fmTope = new NameValueCollection { { "accion", "modificar" }, { PeticionModificarAdmin.CFolio, "PRB 2026-000101" },
                                               { PeticionModificarAdmin.CPctCategoria, "/T/Cat 1" }, { PeticionModificarAdmin.CPctValor, "55" } };
            var alAplicar = new ValidadorGestionAdmin().Modificar(PeticionModificarAdmin.DesdeFormulario(fmTope), capacidades["PRB 2026-000101"].Actual, compromisos);
            var alEnviar = SolicitudesCambio.ErroresCapacidad(PeticionSolicitudCambio.DesdeFormulario(new NameValueCollection
                { { "folio", "PRB 2026-000101" }, { "llave", Llave }, { "tipo", "categorias" }, { "motivo", "m" },
                  { "pct_categoria", "/T/Cat 1" }, { "pct_valor", "55" } }), capacidades["PRB 2026-000101"]);
            Check("C4 el envio y aplicar dan el MISMO motivo", "True|" + string.Join(" ", alEnviar.ToArray()),
                  (!alAplicar.Valida) + "|" + string.Join(" ", alAplicar.Errores.Where(x => x.Campo == "pct").Select(x => x.Mensaje).ToArray()));

            foreach (var caso in new[] { new[] { "25", "200|False|1" }, new[] { "30", "200|False|1" }, new[] { "31", "422|True|0" } })
            {
                alm.Llamadas.Clear();
                cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000101", "llave", Guid.NewGuid().ToString(), "tipo", "categorias", "motivo", "m",
                    "pct_categoria", "/T/Hist", "pct_valor", caso[0]), out estado);
                Check("C5 ruta ya excedida (90% otras + 30% propio): " + caso[0] + "% -> " + caso[1] + " (bajar o dejar igual si; subir no)", caso[1], Res());
            }
            Check("C5 ... el mensaje da lo disponible (10%) sin contar el 30% propio", true, cuerpo.Contains("/T/Hist: solo tiene 10% disponible sin contar esta iniciativa"));
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000101", "llave", Guid.NewGuid().ToString(), "tipo", "categorias", "motivo", "m",
                "pct_categoria", "/T/Req", "pct_valor", "100"), out estado);
            Check("C6 fila ReqOpr (no consume): sin tope, 200", "200|False|1", Res());

            // Por agregar: la Agrupacion del prefijo (PRB -> Problem) consume.
            foreach (var caso in new[] { new[] { "40", "200|False|1" }, new[] { "41", "422|True|0" } })
            {
                alm.Llamadas.Clear();
                cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000001", "llave", Guid.NewGuid().ToString(), "tipo", "categorias", "motivo", "m",
                    "agregar_categoria", "/A/Cat 2", "agregar_pct", caso[0]), out estado);
                Check("C7 agregar /A/Cat 2 (otras 60%): " + caso[0] + "% -> " + caso[1], caso[1], Res());
            }

            // Estado: reactivar cuenta el % actual de sus ligadas.
            Func<string, string, string[][]> Est = (folio, en) => F("folio", folio, "llave", Guid.NewGuid().ToString(), "tipo", "estado", "estado_nuevo", en, "motivo", "m");
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, Est("PRB 2026-000105", "En Análisis"), out estado);
            Check("C8 Detenido -> En Analisis con 60% en /T/Cat 1 (otras 65.12%, aqui la 000101 tambien es otra): 422, no se guarda", "422|True|0|True",
                  Res() + "|" + cuerpo.Contains("solo tiene 34.88% disponible"));
            cuerpo = Correr("POST", "accion=enviar", MOD, Est("PRB 2026-000105", "Cerrado"), out estado);
            Check("C9 Detenido -> Cerrado (no vivo): sin tope, 200", "200|False|1", Res());
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, Est("PRB 2026-000101", "En Monitoreo"), out estado);
            Check("C10 Estado vivo -> vivo sin categorias: nada que reactivar, 200", "200|False|1", Res());

            // Varios: el Estado final de la MISMA solicitud decide.
            Func<string, string, string[][]> Var = (en, v) => F("folio", "PRB 2026-000101", "llave", Guid.NewGuid().ToString(), "tipo", "varios", "motivo", "m",
                "estado_nuevo", en, "pct_categoria", "/T/Cat 1", "pct_valor", v);
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, Var("En Monitoreo", "100"), out estado);
            Check("C11 varios (Estado vivo + 100% en /T/Cat 1): 422, no se guarda", "422|True|0", Res());
            cuerpo = Correr("POST", "accion=enviar", MOD, Var("Cerrado", "100"), out estado);
            Check("C12 varios (Cerrado + 100%): la iniciativa deja de consumir, 200", "200|False|1", Res());
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000105", "llave", Guid.NewGuid().ToString(), "tipo", "varios", "motivo", "m",
                "estado_nuevo", "En Solución", "f_cierre_nueva", "2026-12-31"), out estado);
            Check("C13 varios que reactiva (con una fecha): 422, no se guarda", "422|True|0", Res());

            // Sin poder leer la capacidad: 503, nada se guarda.
            capacidadFalla = true;
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", MOD, Pct("10"), out estado);
            Check("C14 lectura de capacidad falla: 503 CapacidadNoDisponible, enviada false, no se guarda", "503|True|True|0",
                  estado + "|" + cuerpo.Contains("CapacidadNoDisponible") + "|" + cuerpo.Contains("\"enviada\":false") + "|" + alm.Llamadas.Count(x => x == "Enviar"));
            leidasCapacidad = 0;
            cuerpo = Correr("POST", "accion=enviar", MOD, F("folio", "PRB 2026-000101", "llave", Guid.NewGuid().ToString(), "tipo", "fecha",
                "campo_fecha", "f_cierre", "fecha_nueva", "2026-12-31", "motivo", "m"), out estado);
            Check("C15 fecha (no toca la capacidad): ni la lee, 200 aunque la lectura falle", "200|0", estado + "|" + leidasCapacidad);
            cuerpo = Correr("POST", "accion=enviar", MOD, Pct("101"), out estado);
            Check("C16 formato invalido: 422 ValidacionFallida antes de leer la capacidad", "422|True|0",
                  estado + "|" + cuerpo.Contains("ValidacionFallida") + "|" + leidasCapacidad);
            capacidadFalla = false;
        }
        finally
        {
            PersistenciaSolicitudesCambio.ForzadaParaPruebas = null;
            PersistenciaSolicitudesCambio.SolicitaVariosForzadaParaPruebas = null;
        }

        // ---------------- P: "Solicitar cambios" del PO / SO (sql/37, PSO) ----------------
        // 000001: PO "PO 1" / SO "SO x"; 000003: PO "PO X" / SO "SO x";
        // 000002: sin capturar (DuenosCapturados de arriba).
        const string PO1 = @"SORIANA\t_po1", SOX = @"SORIANA\t_sox", POX = @"SORIANA\t_pox", COMUN = @"SORIANA\t_comun",
                     AMB = @"SORIANA\t_amb", REP = @"SORIANA\t_rep", ADMPO = @"SORIANA\t_admpo";
        var duenosPso = new DuenosPso()
            .Persona("PO 1", "t_po1@soriana.com").Persona("SO  X", " T_SOX@Soriana.com ").Persona("PO X", "t_pox@soriana.com")
            .Persona("Comun", "t_comun@soriana.com")
            .Persona("Amb Uno", "t_amb@soriana.com").Persona("Amb Dos", "t_amb@soriana.com")
            .Persona("Rep", "t_rep@soriana.com").Persona("REP", "rep.otro@soriana.com")
            .Persona("Adm Po", "t_admpo@soriana.com")
            .Persona("So Equipo", "t_soeq@soriana.com").Persona("So Baja", "t_sobaja@soriana.com")
            .Fila("PO 1", "SO x").Fila("PO X", "SO x").Fila("Amb Uno", "Rep").Fila("Adm Po", "SO x")
            // sql/38: "So Equipo" es SO de PO X en OTRA categoria; "So Baja" solo
            // en una fila NO vigente de PO 1.
            .FilaEn("/B/Equipo", "po  x", "So Equipo", true).FilaEn("/B/Baja", "PO 1", "So Baja", false);
        const string SOEQ = @"SORIANA\t_soeq", SOBAJA = @"SORIANA\t_sobaja";
        AccesoIniciativas.FuenteDuenos = duenosPso;
        AccesoAdmin.FuenteRoles = new RolesFalsos().Con(ADM, "ADM").Con(MOD, "MOD").Con(ADMPO, "ADM");
        PersistenciaSolicitudesCambio.ForzadaParaPruebas = true;
        PersistenciaSolicitudesCambio.SolicitaPsoForzadaParaPruebas = true;
        capacidades.Clear();
        Func<string, string, string[][]> envio = delegate (string folio, string extra)
        {
            var kv = new List<string> { "folio", folio, "llave", Guid.NewGuid().ToString(), "tipo", "estado", "estado_nuevo", "En Monitoreo",
                                        "campo_fecha", "f_solucion", "fecha_nueva", "2026-12-05", "motivo", "m" };
            if (extra == "forja") kv.AddRange(new[] { "rol", "ADM", "rol_solicitante", "ADM", "usuario", ADM, "solicitado_por", ADM, "pso", "0" });
            if (extra == "subestado") kv.AddRange(new[] { "subestado_nuevo", "X" });
            return F(kv.ToArray());
        };
        Func<string> enviados = delegate { return alm.Llamadas.Count(x => x == "Enviar").ToString(); };
        try
        {
            alm.Llamadas.Clear(); duenosPso.Lecturas = 0;
            cuerpo = Correr("POST", "accion=enviar", PO1, envio("PRB 2026-000001", null), out estado);
            Check("P1 PO de la iniciativa: 200, firma su cuenta con rol PSO puesto por el servidor; CatPersona leida UNA vez",
                  "200|1|" + PO1 + "|PSO|1", estado + "|" + enviados() + "|" + alm.UltimoUsuario + "|" + alm.UltimoRol + "|" + duenosPso.Lecturas);
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", SOX, envio("PRB 2026-000001", null), out estado);
            Check("P2 SO (nombre con otra grafia y correo con mayusculas/espacios): 200 PSO", "200|1|PSO", estado + "|" + enviados() + "|" + alm.UltimoRol);
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", PO1, envio("PRB 2026-000001", "forja"), out estado);
            Check("P3 rol / usuario / solicitante forjados en el formulario: se ignoran (PSO, su cuenta)", "200|PSO|" + PO1,
                  estado + "|" + alm.UltimoRol + "|" + alm.UltimoUsuario);
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", POX, envio("PRB 2026-000001", null), out estado);
            Check("P4 PO/SO vigente de OTRA iniciativa: 403 NoEsDueno, nada se guarda", "403|True|True|0",
                  estado + "|" + cuerpo.Contains("NoEsDueno") + "|" + cuerpo.Contains("\"enviada\":false") + "|" + enviados());
            cuerpo = Correr("POST", "accion=enviar", PO1, envio("PRB 2026-000002", null), out estado);
            Check("P5 iniciativa sin PO / SO capturados (o que no existe): 403 NoEsDueno", "403|True|0", estado + "|" + cuerpo.Contains("NoEsDueno") + "|" + enviados());
            cuerpo = Correr("POST", "accion=enviar", COMUN, envio("PRB 2026-000001", null), out estado);
            Check("P6 en CatPersona sin ser PO/SO vigente: 403 AccesoDenegado", "403|True|0", estado + "|" + cuerpo.Contains("AccesoDenegado") + "|" + enviados());
            cuerpo = Correr("POST", "accion=enviar", AMB, envio("PRB 2026-000001", null), out estado);
            Check("P7 correo en DOS personas (ambiguo): 403, nada se guarda", "403|0", estado + "|" + enviados());
            cuerpo = Correr("POST", "accion=enviar", REP, envio("PRB 2026-000001", null), out estado);
            Check("P8 nombre repetido en CatPersona: 403, nada se guarda", "403|0", estado + "|" + enviados());
            cuerpo = Correr("POST", "accion=enviar", @"SORIANA\nadie", envio("PRB 2026-000001", null), out estado);
            Check("P9 cuenta fuera de CatPersona: 403", "403|0", estado + "|" + enviados());
            cuerpo = Correr("POST", "accion=enviar", "", envio("PRB 2026-000001", null), out estado);
            Check("P10 anonimo: 403", "403|0", estado + "|" + enviados());
            cuerpo = Correr("POST", "accion=enviar", PO1, envio("PRB 2026-000001", "subestado"), out estado);
            Check("P11 PSO pidiendo Subestado: 422 en subestado_nuevo, nada se guarda", "422|True|0", estado + "|" + cuerpo.Contains("subestado_nuevo") + "|" + enviados());
            cuerpo = Correr("POST", "accion=enviar", PO1, F("llave", Guid.NewGuid().ToString(), "tipo", "estado", "estado_nuevo", "X", "motivo", "m"), out estado);
            Check("P12 sin folio: 422, nada se guarda", "422|0", estado + "|" + enviados());
            foreach (var q in new[] { "accion=listar", "accion=detalle&id=5", "accion=aplicar", "accion=rechazar" })
            {
                alm.Llamadas.Clear();
                cuerpo = Correr(q.StartsWith("accion=listar") || q.StartsWith("accion=detalle") ? "GET" : "POST", q, PO1, F("id", "5", "comentario", "x"), out estado);
                Check("P13 PO en " + q + ": 403 y el almacen ni se toca", "403|0", estado + "|" + alm.Llamadas.Count);
            }
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", ADMPO, envio("PRB 2026-000003", null), out estado);
            Check("P14 ADM que tambien es PO: sigue como ADM (no PSO), aun en una iniciativa que no es suya", "200|ADM", estado + "|" + alm.UltimoRol);
            cuerpo = Correr("POST", "accion=enviar", MOD, envio("PRB 2026-000003", null), out estado);
            Check("P15 MOD igual que antes", "200|MOD", estado + "|" + alm.UltimoRol);

            alm.Llamadas.Clear();
            alm.LanzarAlEnviar = new ErrorSolicitudCambio(51226, "La cuenta no es el Product Owner ni el Service Owner de la iniciativa.", null);
            cuerpo = Correr("POST", "accion=enviar", PO1, envio("PRB 2026-000001", null), out estado);
            Check("P16 la base re-chequea (51226, el dueno cambio en medio): 403 NoEsDueno, enviada false", "403|True|True",
                  estado + "|" + cuerpo.Contains("NoEsDueno") + "|" + cuerpo.Contains("\"enviada\":false"));
            alm.LanzarAlEnviar = new ErrorSolicitudCambio(51225, "El folio no identifica una sola iniciativa.", null);
            cuerpo = Correr("POST", "accion=enviar", PO1, envio("PRB 2026-000001", null), out estado);
            Check("P17 51225 de la base: 404 IniciativaNoExiste", "404|True", estado + "|" + cuerpo.Contains("IniciativaNoExiste"));
            alm.LanzarAlEnviar = null;

            var leerDuenos = SolicitudesCambio.DuenosCapturados;
            SolicitudesCambio.DuenosCapturados = delegate (string f) { throw new InvalidOperationException("sin conexion"); };
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", PO1, envio("PRB 2026-000001", null), out estado);
            Check("P18 no se pueden leer los duenos del folio: 503 DuenosNoDisponibles, nada se guarda", "503|True|0",
                  estado + "|" + cuerpo.Contains("DuenosNoDisponibles") + "|" + enviados());
            SolicitudesCambio.DuenosCapturados = leerDuenos;

            PersistenciaSolicitudesCambio.SolicitaPsoForzadaParaPruebas = false;
            cuerpo = Correr("POST", "accion=enviar", PO1, envio("PRB 2026-000001", null), out estado);
            Check("P19 sin sql/37: 403 (dice que falta sql/37), nada se guarda; ADM sigue", "403|True|0|200",
                  estado + "|" + cuerpo.Contains("sql/37") + "|" + enviados() + "|" +
                  (Correr("POST", "accion=enviar", ADM, envio("PRB 2026-000001", null), out estado) != null ? estado.ToString() : ""));
            PersistenciaSolicitudesCambio.SolicitaPsoForzadaParaPruebas = true;

            duenosPso.Lanza = true;
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", PO1, envio("PRB 2026-000001", null), out estado);
            Check("P20 CatPersona no se puede leer: no pasa (falla cerrado), nada se guarda", "403|0", estado + "|" + enviados());
            duenosPso.Lanza = false;

            // La regla sin HttpContext (lo que el handler ya filtro antes).
            var personas = duenosPso.Leer().Personas;
            Func<string, string[]> d1 = delegate (string f) { return new[] { "PO 1", "SO x" }; };
            Check("P21 Evaluar: ambiguo / nombre repetido aun con motivo null: 403 IdentidadNoResuelta", "IdentidadNoResuelta|IdentidadNoResuelta",
                  SolicitudCambioPso.Evaluar(IdentidadWindows.Desde(AMB, true), true, null, personas, "F", d1).Tipo + "|" +
                  SolicitudCambioPso.Evaluar(IdentidadWindows.Desde(REP, true), true, null, personas, "F", d1).Tipo);
            Check("P22 Evaluar: dueno con mayusculas, acentos y espacios de mas en dbo.Problem: puede", "True",
                  SolicitudCambioPso.Evaluar(IdentidadWindows.Desde(PO1, true), true, null, personas, "F",
                                             delegate (string f) { return new[] { "  po\u00a01 ", null }; }).Puede);
            var filas = new List<object>
            {
                new Dictionary<string, object> { { "folio", "A" }, { "po_capturado", "PO 1" }, { "so_capturado", "Otro" } },
                new Dictionary<string, object> { { "folio", "B" }, { "po_capturado", "Otro" }, { "so_capturado", "po 1" } },
                new Dictionary<string, object> { { "folio", "C" }, { "po_capturado", "PO X" }, { "so_capturado", null } },
            };
            Check("P23 FoliosPropios (boton del registro): solo las suyas; ambiguo: ninguna", "A,B|",
                  string.Join(",", SolicitudCambioPso.FoliosPropios(IdentidadWindows.Desde(PO1, true), personas, filas)) + "|" +
                  string.Join(",", SolicitudCambioPso.FoliosPropios(IdentidadWindows.Desde(AMB, true), personas, filas)));
            // ---- Q: sql/38, el SO del equipo del PO de la iniciativa ----
            PersistenciaSolicitudesCambio.SolicitaPsoEquipoForzadaParaPruebas = false;
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", SOEQ, envio("PRB 2026-000003", null), out estado);
            Check("Q1 SO del equipo de PO X sin sql/38: 403 NoEsDueno (regla de sql/37), nada se guarda", "403|True|True|0",
                  estado + "|" + cuerpo.Contains("NoEsDueno") + "|" + cuerpo.Contains("Service Owner capturado de esta") + "|" + enviados());
            PersistenciaSolicitudesCambio.SolicitaPsoEquipoForzadaParaPruebas = true;
            cuerpo = Correr("POST", "accion=enviar", SOEQ, envio("PRB 2026-000003", null), out estado);
            Check("Q2 con sql/38: el SO del equipo del PO (otra categoria, PO con otra grafia) guarda como PSO con su cuenta", "200|1|PSO|" + SOEQ,
                  estado + "|" + enviados() + "|" + alm.UltimoRol + "|" + alm.UltimoUsuario);
            alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=enviar", SOEQ, envio("PRB 2026-000001", null), out estado);
            Check("Q3 con sql/38, iniciativa de OTRO PO: 403 NoEsDueno con el aviso del equipo", "403|True|True|0",
                  estado + "|" + cuerpo.Contains("NoEsDueno") + "|" + cuerpo.Contains("un Service Owner de ese Product Owner") + "|" + enviados());
            cuerpo = Correr("POST", "accion=enviar", SOEQ, envio("PRB 2026-000002", null), out estado);
            Check("Q4 con sql/38, iniciativa sin PO capturado: 403", "403|0", estado + "|" + enviados());
            cuerpo = Correr("POST", "accion=enviar", SOBAJA, envio("PRB 2026-000001", null), out estado);
            Check("Q5 SO solo en una fila NO vigente del PO: 403, nada se guarda", "403|0", estado + "|" + enviados());
            cuerpo = Correr("POST", "accion=enviar", SOEQ, envio("PRB 2026-000003", "forja"), out estado);
            Check("Q6 SO del equipo con rol forjado: PSO igual", "200|PSO|" + SOEQ, estado + "|" + alm.UltimoRol + "|" + alm.UltimoUsuario);
            var dir = duenosPso.Leer().Directorio;
            Check("Q7 FoliosPropios: con el equipo, la de su PO (C); sin el equipo, ninguna; el PO / SO capturado no cambia", "C||A,B",
                  string.Join(",", SolicitudCambioPso.FoliosPropios(IdentidadWindows.Desde(SOEQ, true), personas, filas, dir)) + "|" +
                  string.Join(",", SolicitudCambioPso.FoliosPropios(IdentidadWindows.Desde(SOEQ, true), personas, filas, null)) + "|" +
                  string.Join(",", SolicitudCambioPso.FoliosPropios(IdentidadWindows.Desde(PO1, true), personas, filas, dir)));
            Check("Q8 PoDeMiEquipo: solo filas vigentes donde es SO", "1|0",
                  SolicitudCambioPso.PoDeMiEquipo(IdentidadAcuse.Resolver(IdentidadWindows.Desde(SOEQ, true), personas), dir).Count + "|" +
                  SolicitudCambioPso.PoDeMiEquipo(IdentidadAcuse.Resolver(IdentidadWindows.Desde(SOBAJA, true), personas), dir).Count);
            PersistenciaSolicitudesCambio.SolicitaPsoEquipoForzadaParaPruebas = null;
            var reg = File.ReadAllText(Path.Combine("handlers", "admin_iniciativas_registro.ashx"));
            var sol = File.ReadAllText(Path.Combine("handlers", "admin_iniciativas_solicitudes.ashx"));
            Check("Q9 el directorio del equipo solo va con sql/38 (registro y envio)", "True|True",
                  reg.Contains("PersistenciaSolicitudesCambio.SolicitaPsoEquipoActiva() ? lectura.Directorio : null") + "|" +
                  sol.Contains("PersistenciaSolicitudesCambio.SolicitaPsoEquipoActiva() ? lectura.Directorio : null"));
            Check("P24 el registro manda cambios_pso (FoliosPso: vacio para ADM / MOD, sin sql/37 o sin ser PO/SO)", "True|True",
                  reg.Contains("registro[\"cambios_pso\"] = FoliosPso(context, registro);") + "|" +
                  reg.Contains("RolAdmin.EsElevado(AccesoAdmin.Rol(context)) || !PersistenciaSolicitudesCambio.SolicitaPsoActiva()"));
        }
        finally
        {
            PersistenciaSolicitudesCambio.ForzadaParaPruebas = null;
            PersistenciaSolicitudesCambio.SolicitaPsoForzadaParaPruebas = null;
            PersistenciaSolicitudesCambio.SolicitaPsoEquipoForzadaParaPruebas = null;
            alm.LanzarAlEnviar = null;
        }

        // ---------------- X: cancelar / reemplazar por quien la envio (sql/41) ----------------
        var canc = new CancelacionesFalsas();
        var mias = new MiasFalsas();
        SolicitudesCambio.Cancelaciones = canc;
        SolicitudesCambio.Mias = mias;
        AccesoAdmin.FuenteRoles = new RolesFalsos().Con(ADM, "ADM").Con(MOD, "MOD").Con(ADMPO, "ADM");
        AccesoIniciativas.FuenteDuenos = duenosPso;
        PersistenciaSolicitudesCambio.ForzadaParaPruebas = true;
        PersistenciaSolicitudesCambio.CancelacionForzadaParaPruebas = true;
        PersistenciaSolicitudesCambio.SolicitaPsoForzadaParaPruebas = true;
        Func<string> llamadasX = delegate { return string.Join(",", canc.Llamadas.ToArray()); };
        Func<string, string[][]> reemplazo = delegate (string folio)
        {
            return F("reemplaza_a", "5", "motivo_cancelacion", "Me equivoque de fecha", "folio", folio, "llave", Guid.NewGuid().ToString(),
                     "tipo", "estado", "estado_nuevo", "En Monitoreo", "campo_fecha", "f_solucion", "fecha_nueva", "2026-12-06", "motivo", "Corregida",
                     "usuario", ADM, "solicitado_por", ADM, "rol", "ADM");
        };
        try
        {
            // Quien entra (la MISMA regla que enviar) y la cuenta que firma.
            alm.Llamadas.Clear(); canc.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=cancelar", "", F("id", "5", "motivo", "x"), out estado);
            Check("X1 anonimo no cancela: 403, nada se toca", "403|", estado + "|" + llamadasX());
            cuerpo = Correr("POST", "accion=cancelar", VIEWER, F("id", "5", "motivo", "x"), out estado);
            Check("X2 VIEWER sin PO/SO no cancela: 403", "403|", estado + "|" + llamadasX());
            cuerpo = Correr("POST", "accion=cancelar", MOD, F("id", "5", "motivo", "  Ya no aplica  ", "usuario", ADM, "solicitado_por", ADM), out estado);
            Check("X3 MOD cancela la suya: 200, firma SU cuenta (lo del formulario se ignora), motivo recortado", "200|True|Cancelar:5|" + MOD + "|Ya no aplica",
                  estado + "|" + cuerpo.Contains("\"cancelada\":true") + "|" + llamadasX() + "|" + canc.UltimoUsuario + "|" + canc.UltimoMotivo);
            canc.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=cancelar", PO1, F("id", "5", "motivo", "m"), out estado);
            Check("X4 PO/SO sin rol (ExigirSolicitud) cancela: 200 con su cuenta", "200|Cancelar:5|" + PO1, estado + "|" + llamadasX() + "|" + canc.UltimoUsuario);
            canc.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=cancelar", ADM, F("id", "5", "motivo", "m"), out estado);
            Check("X5 ADM tambien cancela LAS SUYAS (la base decide si es suya): firma ADM", "200|" + ADM, estado + "|" + canc.UltimoUsuario);
            canc.Llamadas.Clear();
            cuerpo = Correr("GET", "accion=cancelar&id=5", MOD, null, out estado);
            Check("X6 cancelar por GET: 405, nada se toca", "405|", estado + "|" + llamadasX());
            // Motivo y numero (antes de la base).
            cuerpo = Correr("POST", "accion=cancelar", MOD, F("id", "5", "motivo", "   "), out estado);
            Check("X7 motivo vacio: 422 FaltaMotivoCancelacion, nada se toca", "422|True|", estado + "|" + cuerpo.Contains("FaltaMotivoCancelacion") + "|" + llamadasX());
            cuerpo = Correr("POST", "accion=cancelar", MOD, F("id", "5", "motivo", new string('m', 2001)), out estado);
            Check("X8 motivo de 2001: 422 MotivoCancelacionLargo, nada se toca", "422|True|", estado + "|" + cuerpo.Contains("MotivoCancelacionLargo") + "|" + llamadasX());
            cuerpo = Correr("POST", "accion=cancelar", MOD, F("id", "5", "motivo", new string('m', 2000)), out estado);
            Check("X8b motivo de 2000: pasa", "200|Cancelar:5", estado + "|" + llamadasX());
            canc.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=cancelar", MOD, F("id", "abc", "motivo", "m"), out estado);
            Check("X9 sin numero: 400", "400|", estado + "|" + llamadasX());
            // Sin sql/41.
            PersistenciaSolicitudesCambio.CancelacionForzadaParaPruebas = false;
            cuerpo = Correr("POST", "accion=cancelar", MOD, F("id", "5", "motivo", "m"), out estado);
            Check("X10 sin sql/41: 501 CancelacionNoHabilitada, nada se toca", "501|True|True|", estado + "|" + cuerpo.Contains("CancelacionNoHabilitada") + "|" + cuerpo.Contains("sql/41") + "|" + llamadasX());
            cuerpo = Correr("POST", "accion=reemplazar", MOD, reemplazo("PRB 2026-000001"), out estado);
            Check("X10b sin sql/41 reemplazar: 501, nada se guarda", "501||0", estado + "|" + llamadasX() + "|" + alm.Llamadas.Count(x => x == "Enviar"));
            PersistenciaSolicitudesCambio.CancelacionForzadaParaPruebas = true;
            // Errores de la base: no es suya, carrera con ADM, motivo.
            canc.Lanza = new ErrorSolicitudCambio(51201, "La solicitud no existe.", null);
            cuerpo = Correr("POST", "accion=cancelar", MOD, F("id", "5", "motivo", "m"), out estado);
            Check("X11 de otra cuenta o inexistente (51201): 404 SolicitudNoExiste, sin decir de quien es", "404|True|True",
                  estado + "|" + cuerpo.Contains("SolicitudNoExiste") + "|" + cuerpo.Contains("\"cancelada\":false"));
            mias.Llamadas.Clear(); mias.Estado = "APLICADA";
            canc.Lanza = new ErrorSolicitudCambio(51230, "La solicitud ya no esta pendiente", null);
            cuerpo = Correr("POST", "accion=cancelar", MOD, F("id", "5", "motivo", "m"), out estado);
            Check("X12 ADM la aplico antes (51230, carrera): 409 SolicitudNoPendiente, dice como quedo (leido DENTRO de la cuenta)",
                  "409|True|True|True|DetalleDe:5:" + MOD,
                  estado + "|" + cuerpo.Contains("SolicitudNoPendiente") + "|" + cuerpo.Contains("\"estado_actual\":\"APLICADA\"") + "|" +
                  cuerpo.Contains("ya aplic") + "|" + string.Join(",", mias.Llamadas.ToArray()));
            mias.Estado = "RECHAZADA";
            cuerpo = Correr("POST", "accion=cancelar", MOD, F("id", "5", "motivo", "m"), out estado);
            Check("X12b ADM la rechazo antes: 409 que lo dice", "409|True", estado + "|" + cuerpo.Contains("ya rechaz"));
            canc.Lanza = new ErrorSolicitudCambio(51228, "x", null);
            cuerpo = Correr("POST", "accion=cancelar", MOD, F("id", "5", "motivo", "m"), out estado);
            Check("X13 51228 de la base: 422 con el mensaje propio (con acentos)", "422|True|True", estado + "|" + cuerpo.Contains("FaltaMotivoCancelacion") + "|" + cuerpo.Contains("cancelas la solicitud"));
            canc.Lanza = new TimeoutException("tiempo");
            cuerpo = Correr("POST", "accion=cancelar", MOD, F("id", "5", "motivo", "m"), out estado);
            Check("X14 tiempo agotado: 500 CancelacionNoConfirmada, cancelada null", "500|True|True", estado + "|" + cuerpo.Contains("CancelacionNoConfirmada") + "|" + cuerpo.Contains("\"cancelada\":null"));
            canc.Lanza = null;

            // Reemplazar: la MISMA validacion que enviar, y luego Reemplazar (nunca Enviar).
            canc.Llamadas.Clear(); alm.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=reemplazar", MOD, reemplazo("PRB 2026-000001"), out estado);
            Check("R1 MOD reemplaza: 200, la nueva (9) y la original (5); Reemplazar con SU cuenta y rol del servidor; Enviar no",
                  "200|True|True|True|Reemplazar:5|" + MOD + "|MOD|Me equivoque de fecha|0",
                  estado + "|" + cuerpo.Contains("\"id_solicitud\":9") + "|" + cuerpo.Contains("\"reemplaza_a\":5") + "|" + cuerpo.Contains("\"reemplazada\":true") + "|" +
                  llamadasX() + "|" + canc.UltimoUsuario + "|" + canc.UltimoRol + "|" + canc.UltimoMotivo + "|" + alm.Llamadas.Count(x => x == "Enviar"));
            Check("R1b la peticion nueva es la del formulario (fecha corregida, motivo nuevo, folio)", "PRB 2026-000001|2026-12-06|Corregida|FechaSolucion",
                  canc.UltimaPeticion.Folio + "|" + canc.UltimaPeticion.FechaNueva.Value.ToString("yyyy-MM-dd") + "|" + canc.UltimaPeticion.Motivo + "|" + canc.UltimaPeticion.CampoFecha);
            canc.Llamadas.Clear();
            var sinLlave = reemplazo("PRB 2026-000001").Where(x => x[0] != "llave").ToArray();
            cuerpo = Correr("POST", "accion=reemplazar", MOD, sinLlave, out estado);
            Check("R2 reemplazo invalido (sin llave): 422 como un envio, NO se llama a Reemplazar (la original sigue)", "422|True|", estado + "|" + cuerpo.Contains("\"campo\":\"llave\"") + "|" + llamadasX());
            var sinMotivo = reemplazo("PRB 2026-000001").Where(x => x[0] != "motivo_cancelacion").ToArray();
            cuerpo = Correr("POST", "accion=reemplazar", MOD, sinMotivo, out estado);
            Check("R3 sin motivo de cancelacion: 422, nada se toca", "422|True|", estado + "|" + cuerpo.Contains("FaltaMotivoCancelacion") + "|" + llamadasX());
            var sinOriginal = reemplazo("PRB 2026-000001").Where(x => x[0] != "reemplaza_a").ToArray();
            cuerpo = Correr("POST", "accion=reemplazar", MOD, sinOriginal, out estado);
            Check("R4 sin reemplaza_a: 400 SinSolicitud", "400|True|", estado + "|" + cuerpo.Contains("SinSolicitud") + "|" + llamadasX());
            // PSO: se vuelve a decidir si puede enviar (elegibilidad de envio).
            cuerpo = Correr("POST", "accion=reemplazar", PO1, reemplazo("PRB 2026-000001"), out estado);
            Check("R5 PO de la iniciativa reemplaza: 200 con rol PSO del servidor", "200|PSO|" + PO1, estado + "|" + canc.UltimoRol + "|" + canc.UltimoUsuario);
            canc.Llamadas.Clear();
            cuerpo = Correr("POST", "accion=reemplazar", POX, reemplazo("PRB 2026-000001"), out estado);
            Check("R6 PO/SO que ya no es dueno de ESA iniciativa: 403 NoEsDueno, NO se reemplaza (re-chequeo de envio)", "403|True|",
                  estado + "|" + cuerpo.Contains("NoEsDueno") + "|" + llamadasX());
            cuerpo = Correr("POST", "accion=reemplazar", MOD, reemplazo("PRB 2026-000001").Concat(new[] { new[] { "subestado_nuevo", "X" } }).ToArray(), out estado);
            Check("R7 MOD pidiendo Subestado en el reemplazo: 422 (solo ADM), nada se toca", "422|True|", estado + "|" + cuerpo.Contains("subestado_nuevo") + "|" + llamadasX());
            // Errores de la base en el reemplazo.
            canc.Lanza = new ErrorSolicitudCambio(51233, "x", null);
            cuerpo = Correr("POST", "accion=reemplazar", MOD, reemplazo("PRB 2026-000003"), out estado);
            Check("R8 otra iniciativa (51233): 422 OtraIniciativa, enviada false", "422|True|True", estado + "|" + cuerpo.Contains("OtraIniciativa") + "|" + cuerpo.Contains("\"enviada\":false"));
            mias.Estado = "RECHAZADA";
            canc.Lanza = new ErrorSolicitudCambio(51230, "x", null);
            cuerpo = Correr("POST", "accion=reemplazar", MOD, reemplazo("PRB 2026-000001"), out estado);
            Check("R9 ADM la reviso antes (51230): 409 que dice como quedo; no se creo la nueva", "409|True|True|True",
                  estado + "|" + cuerpo.Contains("SolicitudNoPendiente") + "|" + cuerpo.Contains("\"estado_actual\":\"RECHAZADA\"") + "|" + cuerpo.Contains("\"enviada\":false"));
            canc.Lanza = new ErrorSolicitudCambio(51226, "No es dueno", null);
            cuerpo = Correr("POST", "accion=reemplazar", PO1, reemplazo("PRB 2026-000001"), out estado);
            Check("R10 la base re-chequea PSO (51226) dentro del reemplazo: 403 NoEsDueno", "403|True", estado + "|" + cuerpo.Contains("NoEsDueno"));
            canc.Lanza = new ErrorSolicitudCambio(51232, "x", null);
            cuerpo = Correr("POST", "accion=reemplazar", MOD, reemplazo("PRB 2026-000001"), out estado);
            Check("R11 llave usada en otra (51232): 409 LlaveUsada", "409|True", estado + "|" + cuerpo.Contains("LlaveUsada"));
            canc.Lanza = new TimeoutException("tiempo");
            cuerpo = Correr("POST", "accion=reemplazar", MOD, reemplazo("PRB 2026-000001"), out estado);
            Check("R12 tiempo agotado: 500 EnvioNoConfirmado (reintentar con la misma llave)", "500|True", estado + "|" + cuerpo.Contains("EnvioNoConfirmado"));
            canc.Lanza = null;

            // ADM: sigue igual, y la carrera con quien la envio se dice clara.
            canc.Llamadas.Clear(); alm.Llamadas.Clear();
            foreach (var a in new[] { "aplicar", "rechazar" })
            {
                cuerpo = Correr("POST", "accion=" + a, MOD, F("id", "5", "comentario", "x"), out estado);
                Check("K1 MOD sigue sin poder " + a + " (solo cancela / reemplaza las suyas): 403", "403|0|", estado + "|" + alm.Llamadas.Count + "|" + llamadasX());
                cuerpo = Correr("POST", "accion=" + a, PO1, F("id", "5", "comentario", "x"), out estado);
                Check("K1b PO/SO sin rol no puede " + a + ": 403", "403|0", estado + "|" + alm.Llamadas.Count);
            }
            var cancelada = Pendiente("ESTADO", MOD);
            cancelada["estado"] = "CANCELADA"; cancelada["reemplazada_por"] = 9;
            alm.Detalle_ = cancelada;
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5", "comentario", "ok"), out estado);
            Check("K2 aplicar una CANCELADA: 409 SolicitudCancelada (la reemplazo #9), sin validar ni aplicar",
                  "409|True|True|Detalle:5", estado + "|" + cuerpo.Contains("SolicitudCancelada") + "|" + cuerpo.Contains("\"reemplazada_por\":9") + "|" + string.Join(",", alm.Llamadas.ToArray()));
            alm.Llamadas.Clear();
            alm.Detalle_ = Pendiente("ESTADO", MOD);
            alm.LanzarAlAplicar = new ErrorSolicitudCambio(51202, "ya revisada", new InvalidOperationException("como de la base"));
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5", "comentario", "ok"), out estado);
            Check("K3 51202 que no viene de SQL: el de siempre (sin releer)", "409|True|False", estado + "|" + cuerpo.Contains("SolicitudYaRevisada") + "|" + cuerpo.Contains("SolicitudCancelada"));
            alm.LanzarAlAplicar = null;

            // Lista y detalle de ADM: CANCELADA es un estado de la cola; es_propia / puede_cancelar.
            alm.Llamadas.Clear();
            cuerpo = Correr("GET", "accion=listar&estado=CANCELADA", ADM, null, out estado);
            Check("F1 ADM filtra CANCELADA: 200 y la base recibe el filtro", "200|Listar:CANCELADA", estado + "|" + string.Join(",", alm.Llamadas.ToArray()));
            cuerpo = Correr("GET", "accion=listar&estado=BORRADA", ADM, null, out estado);
            Check("F2 estado desconocido sigue 400", "400", estado);
            alm.Detalle_ = Pendiente("ESTADO", ADM);
            cuerpo = Correr("GET", "accion=detalle&id=5", ADM, null, out estado);
            Check("F3 detalle de ADM de una suya PENDIENTE: es_propia y puede_cancelar", "200|True|True", estado + "|" + cuerpo.Contains("\"es_propia\":true") + "|" + cuerpo.Contains("\"puede_cancelar\":true"));
            alm.Detalle_ = Pendiente("ESTADO", MOD);
            cuerpo = Correr("GET", "accion=detalle&id=5", ADM, null, out estado);
            Check("F4 detalle de ADM de otra cuenta: es_propia false, puede_cancelar false", "200|True|True", estado + "|" + cuerpo.Contains("\"es_propia\":false") + "|" + cuerpo.Contains("\"puede_cancelar\":false"));
            PersistenciaSolicitudesCambio.CancelacionForzadaParaPruebas = false;
            alm.Detalle_ = Pendiente("ESTADO", ADM);
            cuerpo = Correr("GET", "accion=detalle&id=5", ADM, null, out estado);
            Check("F5 sin sql/41: puede_cancelar false aunque sea suya", "True|True", cuerpo.Contains("\"es_propia\":true") + "|" + cuerpo.Contains("\"puede_cancelar\":false"));
            PersistenciaSolicitudesCambio.CancelacionForzadaParaPruebas = true;
            Check("F6 EstadosCola con CANCELADA", "PENDIENTE,APLICADA,RECHAZADA,CANCELADA", string.Join(",", SolicitudesCambio.EstadosCola));
            Check("F7 los mensajes de sql/41 tienen texto propio; los de antes, el de la base", "True|True|base",
                  (new ErrorSolicitudCambio(51230, "x", null).Message.IndexOf("pendiente", StringComparison.Ordinal) > 0) + "|" +
                  (new ErrorSolicitudCambio(51234, "x", null).EstadoHttp == 500) + "|" + new ErrorSolicitudCambio(51202, "base", null).Message);
            var srcSol = File.ReadAllText(Path.Combine("handlers", "admin_iniciativas_solicitudes.ashx"));
            Check("F8 la cuenta que cancela / reemplaza es la de IIS (id.Original), nunca del formulario", "True|True|False|False",
                  srcSol.Contains("SolicitudesCambio.Cancelaciones.Cancelar(n, id.Original, motivo)") + "|" +
                  srcSol.Contains("SolicitudesCambio.Cancelaciones.Reemplazar(reemplazaA, motivoCancelacion, p, usuario, rol)") + "|" +
                  srcSol.Contains("Form[\"usuario") + "|" + srcSol.Contains("Form[\"solicitado_por"));
        }
        finally
        {
            PersistenciaSolicitudesCambio.ForzadaParaPruebas = null;
            PersistenciaSolicitudesCambio.CancelacionForzadaParaPruebas = null;
            PersistenciaSolicitudesCambio.SolicitaPsoForzadaParaPruebas = null;
            canc.Lanza = null;
        }

        // ---- H) sql/83: reactivar una categoria que estuvo ligada --------------
        // Historicas sin SQL: 000001 tiene una de baja DENTRO del par (/A/Cat 2) y
        // otra FUERA (/Z/Fuera); 000003 (par PO X / SO x, sin catalogo) una.
        CategoriasHistoricas.LeerParaPruebas = delegate (string folio)
        {
            if (folio == "PRB 2026-000001")
                return new List<CategoriaHistorica> {
                    new CategoriaHistorica { Ruta = "/A/Cat 2", TipoIniciativa = "Problem", TipoAgrupado = null, Pct = 0.2m, FCreacion = "2026-01-05", FAnalisis = "2026-01-20" },
                    new CategoriaHistorica { Ruta = "/Z/Fuera", TipoIniciativa = "Problem", TipoAgrupado = "Problem", Pct = 0.1m, FCreacion = "2026-02-01", FAnalisis = "2026-02-16" } };
            if (folio == "PRB 2026-000003")
                return new List<CategoriaHistorica> { new CategoriaHistorica { Ruta = "/A/Cat 2", TipoIniciativa = "Problem", TipoAgrupado = "Problem" } };
            return new List<CategoriaHistorica>();
        };
        AccesoIniciativas.FuenteDuenos = duenosPso;
        AccesoAdmin.FuenteRoles = new RolesFalsos().Con(ADM, "ADM").Con(MOD, "MOD").Con(ADMPO, "ADM");
        PersistenciaSolicitudesCambio.ForzadaParaPruebas = true;
        PersistenciaSolicitudesCambio.SolicitaPsoForzadaParaPruebas = true;
        try
        {
            PersistenciaSolicitudesCambio.ReactivacionForzadaParaPruebas = false;
            cuerpo = Correr("GET", "accion=historicas&folio=PRB%202026-000001", ADM, null, out estado);
            Check("H1 sin sql/83: 200 disponible false, sin lista", "200|True|False", estado + "|" + cuerpo.Contains("\"disponible\":false") + "|" + cuerpo.Contains("/A/Cat 2"));
            PersistenciaSolicitudesCambio.ReactivacionForzadaParaPruebas = true;
            cuerpo = Correr("GET", "accion=historicas&folio=PRB%202026-000001", ADM, null, out estado);
            Check("H2 ADM: todas (filtro todas), con fechas y clasificacion historica", "200|True|True|True|True",
                  estado + "|" + cuerpo.Contains("\"filtro\":\"todas\"") + "|" + cuerpo.Contains("/A/Cat 2") + "|" + cuerpo.Contains("/Z/Fuera") + "|" + cuerpo.Contains("\"f_analisis\":\"2026-01-20\""));
            cuerpo = Correr("GET", "accion=historicas&folio=PRB%202026-000001", MOD, null, out estado);
            Check("H3 MOD: SOLO las del par PO / SO capturado (lo que puede pedir)", "200|True|True|False",
                  estado + "|" + cuerpo.Contains("\"filtro\":\"par_po_so\"") + "|" + cuerpo.Contains("/A/Cat 2") + "|" + cuerpo.Contains("/Z/Fuera"));
            cuerpo = Correr("GET", "accion=historicas&folio=PRB%202026-000001", PO1, null, out estado);
            Check("H4 PO de la iniciativa (PSO): solo las del par", "200|True|False", estado + "|" + cuerpo.Contains("/A/Cat 2") + "|" + cuerpo.Contains("/Z/Fuera"));
            cuerpo = Correr("GET", "accion=historicas&folio=PRB%202026-000001", POX, null, out estado);
            Check("H5 PO / SO de OTRA iniciativa: 403 NoEsDueno, sin lista", "403|True|False", estado + "|" + cuerpo.Contains("NoEsDueno") + "|" + cuerpo.Contains("/A/Cat 2"));
            cuerpo = Correr("GET", "accion=historicas&folio=PRB%202026-000001", COMUN, null, out estado);
            Check("H6 en CatPersona sin ser PO / SO vigente: 403", "403|False", estado + "|" + cuerpo.Contains("/A/Cat 2"));
            cuerpo = Correr("GET", "accion=historicas&folio=PRB%202026-000001", "", null, out estado);
            Check("H7 anonimo / VIEWER: 403", "403|403", estado + "|" + (Correr("GET", "accion=historicas&folio=PRB%202026-000001", VIEWER, null, out estado) != null ? estado.ToString() : ""));
            cuerpo = Correr("GET", "accion=historicas&folio=PRB%202026-000003", MOD, null, out estado);
            Check("H8 MOD con un par que no esta en el catalogo: 200 con lista vacia", "200|True|False", estado + "|" + cuerpo.Contains("\"historicas\":[]") + "|" + cuerpo.Contains("/A/Cat 2"));
            cuerpo = Correr("GET", "accion=historicas", ADM, null, out estado);
            Check("H9 sin folio: 400 SinFolio; POST: 405", "400|True|405", estado + "|" + cuerpo.Contains("SinFolio") + "|" +
                  (Correr("POST", "accion=historicas&folio=PRB%202026-000001", ADM, F("x", "y"), out estado) != null ? estado.ToString() : ""));

            // Desactualizada: con 83 solo una que YA esta vigente; sin 83, como antes.
            var reac = Cat("AGREGAR", "/A/Cat 2", "10", null, null, null, null, false);
            reac["ligada_alguna_vez"] = true;
            var dReac = Pendiente("CATEGORIAS", MOD, reac);
            var conReac = SolicitudesCambio.Desactualizada(dReac);
            PersistenciaSolicitudesCambio.ReactivacionForzadaParaPruebas = false;
            var sinReac = SolicitudesCambio.Desactualizada(dReac);
            PersistenciaSolicitudesCambio.ReactivacionForzadaParaPruebas = true;
            Check("H10 AGREGAR de una de baja: con 83 no desactualizada; sin 83 si (como antes)", "False|True", conReac + "|" + sinReac);
            var vig = Cat("AGREGAR", "/A/Cat 2", "10", null, null, null, null, true);
            Check("H11 con 83, AGREGAR de una que YA esta vigente: desactualizada", true, SolicitudesCambio.Desactualizada(Pendiente("CATEGORIAS", MOD, vig)));

            // Aprobar una reactivacion: solo lo que falta (la historica no trae Agrupacion).
            reac["reactivacion"] = true; reac["tipo_iniciativa_historica"] = "Problem"; reac["tipo_agrupado_historica"] = null;
            reac["faltan_clasificacion"] = new List<object> { "tipo_agrupado" };
            alm.Detalle_ = Pendiente("CATEGORIAS", MOD, reac); alm.Llamadas.Clear(); validaciones.Clear(); validacionOk = true;
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5"), out estado);
            Check("H12 reactivacion sin la Agrupacion que falta: 409 FaltaClasificacion con faltan = tipo_agrupado, registrada", "409|True|True|Detalle:5,RegistrarFallo:51221",
                  estado + "|" + cuerpo.Contains("FaltaClasificacion") + "|" + cuerpo.Contains("\"faltan\":{\"/A/Cat 2\":[\"tipo_agrupado\"]}") + "|" + string.Join(",", alm.Llamadas.ToArray()));
            alm.Llamadas.Clear(); validaciones.Clear();
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5", "clas_categoria", "/A/Cat 2", "clas_tipo_iniciativa", "", "clas_tipo_agrupado", "Problem"), out estado);
            Check("H13 ADM da solo la que falta: se valida con la EFECTIVA (historica Problem + Agrupacion de ADM) y se aplica", "200|Problem|Problem|Aplicar:5|/A/Cat 2=/Problem",
                  estado + "|" + validaciones[0]["agregar_tipo_iniciativa"] + "|" + validaciones[0]["agregar_tipo_agrupado"] + "|" + alm.Llamadas.Last() + "|" +
                  alm.UltimasClasificaciones[0].Categoria + "=" + alm.UltimasClasificaciones[0].TipoIniciativa + "/" + alm.UltimasClasificaciones[0].TipoAgrupado);
            var completa = Cat("AGREGAR", "/A/Cat 3", "10", "Mejora", "Mejora", null, null, false);
            completa["reactivacion"] = true; completa["tipo_iniciativa_historica"] = "Problem"; completa["tipo_agrupado_historica"] = "Problem";
            completa["faltan_clasificacion"] = new List<object>();
            alm.Detalle_ = Pendiente("CATEGORIAS", MOD, completa); alm.Llamadas.Clear(); validaciones.Clear();
            cuerpo = Correr("POST", "accion=aplicar", ADM, F("id", "5"), out estado);
            Check("H14 historica completa: sin clasificar no se pide (51221 no aplica) y la EFECTIVA es la historica, no la de la solicitud", "200|Problem|Problem",
                  estado + "|" + validaciones[0]["agregar_tipo_iniciativa"] + "|" + validaciones[0]["agregar_tipo_agrupado"]);

            Check("H15 errores de sql/83: 51032 403 ReactivacionSoloAdm; 51033 409 SolicitudNoCorresponde; 51034 422 ClasificacionHistorica",
                  "403|ReactivacionSoloAdm|409|SolicitudNoCorresponde|422|ClasificacionHistorica",
                  new ErrorSolicitudCambio(51032, "x", null).EstadoHttp + "|" + new ErrorSolicitudCambio(51032, "x", null).Tipo + "|" +
                  new ErrorSolicitudCambio(51033, "x", null).EstadoHttp + "|" + new ErrorSolicitudCambio(51033, "x", null).Tipo + "|" +
                  new ErrorSolicitudCambio(51034, "x", null).EstadoHttp + "|" + new ErrorSolicitudCambio(51034, "x", null).Tipo);
            Check("H16 en la edicion directa los mismos numeros dan su tipo", "ReactivacionSoloAdm|SolicitudNoCorresponde|ClasificacionHistorica",
                  new ErrorEscrituraGestionAdmin(51032, "x", null).Tipo + "|" + new ErrorEscrituraGestionAdmin(51033, "x", null).Tipo + "|" + new ErrorEscrituraGestionAdmin(51034, "x", null).Tipo);
            Check("H17 clasificacion efectiva: vacia ('', espacios) = falta; historica gana; conflicto sin distinguir mayusculas", "Problem|Mejora|null|False|True|False",
                  CategoriasHistoricas.Efectiva("Problem", "Mejora") + "|" + CategoriasHistoricas.Efectiva("   ", "Mejora") + "|" +
                  (CategoriasHistoricas.Efectiva("", " ") ?? "null") + "|" + CategoriasHistoricas.Conflicto("Problem", "PROBLEM") + "|" +
                  CategoriasHistoricas.Conflicto("Problem", "Mejora") + "|" + CategoriasHistoricas.Conflicto(null, "Mejora"));
        }
        finally
        {
            PersistenciaSolicitudesCambio.ReactivacionForzadaParaPruebas = null;
            PersistenciaSolicitudesCambio.ForzadaParaPruebas = null;
            PersistenciaSolicitudesCambio.SolicitaPsoForzadaParaPruebas = null;
            CategoriasHistoricas.LeerParaPruebas = null;
        }

        Avisos(alm, envioValido);
        AvisosRevision(alm);

        Console.WriteLine(fallos == 0 ? "OK: todo paso" : "FALLOS: " + fallos);
        return fallos == 0 ? 0 : 1;
    }
}
