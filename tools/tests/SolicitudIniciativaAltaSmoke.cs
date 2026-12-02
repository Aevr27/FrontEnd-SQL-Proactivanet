// Prueba offline (sin IIS ni SQL) de quien solicita, el correo del Product
// Owner y el alta de Nueva solicitud: DestinatariosSolicitud e
// IniciativaService.Solicitar (App_Code/SolicitudIniciativaAlta.cs,
// App_Code/IniciativaService.cs) con un CatPersona y un almacen falsos.
//
//   I  identidad: conocida, normalizacion del dominio, desconocida,
//      correo en dos personas, nombre repetido, anonima, sin correo.
//   P  correo del PO: el del PO elegido, no el de un nombre parecido;
//      sin correo, correo invalido, dos personas, no esta: se rechaza.
//   B  lo que manda el navegador (nombre, cuenta, correo del solicitante o
//      del PO) no cambia nada.
//   S  almacen: sin sql/29 no guarda (como antes); con sql/29 guarda una
//      vez con la foto de los correos; sin token no guarda; invalida no
//      pide numero; el mismo token devuelve el mismo numero (nuevo=false);
//      un error de la base no se traga.
//   J  la respuesta JSON.
//   N  aviso NEW_REQUEST de punta a punta (servicio + AvisoNuevaSolicitud con
//      transporte falso): alta nueva = un aviso; fallo del aviso = la
//      solicitud sigue guardada; COMMIT y luego excepcion (timeout de SQL)
//      = el reintento con el mismo token recupera UN aviso; un segundo
//      reintento, un reintento tras un aviso ya intentado (aunque fallara)
//      o fuera de la ventana no avisa; reemplazo no avisa; webhook apagado
//      o URL invalido no envian.
//   X  ADM / MOD sin CatPersona (2026-10-29, sql/35): con rol ADM o MOD
//      (del servidor) y sin persona (no encontrado, ambiguo, nombre
//      repetido) se guarda con el CorreoUsuario de dbo.UsuariosAdmin y sin
//      nombre; quien esta en CatPersona sigue igual; cuenta nueva = mismo
//      trato; sin sql/35 o sin CorreoUsuario unico: 422 y nada se guarda;
//      sin rol (PO/SO, VIEWER), rol raro o sin identidad: regla estricta;
//      las demas validaciones siguen; nada del navegador cuenta.
//
// Compilar como SolicitudIniciativaSmoke (adm.dll) y correr.
using System;
using System.Collections.Generic;
using System.Collections.Specialized;

sealed class PersonasFalsas : IFuentePersonasAcuse
{
    public List<PersonaCatalogo> Lista = new List<PersonaCatalogo>();
    public PersonasFalsas Con(string nombre, string correo)
    {
        Lista.Add(new PersonaCatalogo { Nombre = nombre, Correo = correo });
        return this;
    }
    public List<PersonaCatalogo> Personas() { return new List<PersonaCatalogo>(Lista); }
}

sealed class AlmacenFalso : IAlmacenSolicitudes
{
    public bool Hay = true;
    public bool Admin = true;   // sql/36 en la base
    public Exception Lanza;
    // Guarda (como si la base hiciera COMMIT) y LUEGO lanza: un timeout de SQL
    // que llega despues del COMMIT.
    public Exception LanzaTrasGuardar;
    public string FuenteGuardada, NombreGuardado;   // lo que devolveria _Crear de sql/36
    public readonly List<AltaSolicitud> Altas = new List<AltaSolicitud>();
    readonly Dictionary<Guid, int> porToken = new Dictionary<Guid, int>();
    int ultimo = 0;
    public bool Disponible() { return Hay; }
    public bool AceptaSolicitanteAdmin() { return Admin; }
    public SolicitudGuardada Crear(AltaSolicitud a)
    {
        if (Lanza != null) throw Lanza;
        int n;
        if (porToken.TryGetValue(a.Token, out n))
            return new SolicitudGuardada { Numero = new NumeroSolicitud(n), Nuevo = false, FechaUtc = DateTime.UtcNow };
        Altas.Add(a);
        porToken[a.Token] = ++ultimo;
        if (LanzaTrasGuardar != null) { var x = LanzaTrasGuardar; LanzaTrasGuardar = null; throw x; }
        return new SolicitudGuardada { Numero = new NumeroSolicitud(ultimo), Nuevo = true, FechaUtc = DateTime.UtcNow,
                                       Fuente = a.ConFuente ? FuenteGuardada : null, NombreGuardado = a.ConFuente ? NombreGuardado : null };
    }
}

// sql/42 sin SQL: el reemplazo que pide el servicio.
sealed class CancelacionesIniFalsas : ICancelacionSolicitudesIniciativa
{
    public bool Hay = true;
    public Exception Lanza;
    public readonly List<AltaSolicitud> Reemplazos = new List<AltaSolicitud>();
    public readonly List<string> Cancelaciones = new List<string>();
    public bool Disponible() { return Hay; }
    public void Cancelar(int numero, string usuario, string motivo) { Cancelaciones.Add(numero + "|" + usuario + "|" + motivo); if (Lanza != null) throw Lanza; }
    public SolicitudGuardada Reemplazar(AltaSolicitud a)
    {
        if (Lanza != null) throw Lanza;
        Reemplazos.Add(a);
        return new SolicitudGuardada { Numero = new NumeroSolicitud(50), Nuevo = true, FechaUtc = DateTime.UtcNow };
    }
}

public static class SolicitudIniciativaAltaSmoke
{
    static int fallos = 0, pasados = 0;
    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado); var o = Convert.ToString(obtenido);
        var ok = e == o; if (ok) pasados++; else fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    const string PO = "Jesus Campa Morones";
    const string TOKEN = "6f1d2c3b-4a5e-4f60-8a7b-9c0d1e2f3a4b";

    static PersonasFalsas Directorio()
    {
        return new PersonasFalsas()
            .Con("Andres Vera Rios", "  AndresVR@Soriana.com ")      // el solicitante (correo con mayusculas y espacios)
            .Con(PO, "jesuscamor@soriana.com")                         // el PO
            .Con("Jesus Campa", "jcampa@soriana.com")                  // nombre PARECIDO al del PO
            .Con("PO Sin Correo", null)
            .Con("PO Correo Raro", "no es correo")
            .Con("PO Doble", "podoble1@soriana.com")
            .Con("po  doble", "podoble2@soriana.com")                  // mismo nombre (ClaveNombre)
            .Con("Ana Uno", "compartido@soriana.com")
            .Con("Ana Dos", "compartido@soriana.com")                 // correo en dos personas
            .Con("Rep Nombre", "repnombre@soriana.com")
            .Con("REP  NOMBRE", "otra@soriana.com");                  // nombre repetido
    }

    static CatalogoSolicitud Catalogo()
    {
        var filas = new List<CatalogoSolicitud.Asignacion>();
        foreach (var po in new[] { PO, "PO Sin Correo", "PO Correo Raro", "PO Doble", "PO Fantasma" })
            filas.Add(new CatalogoSolicitud.Asignacion { Po = po, So = "SO 1", Categoria = "/A/Cat 1", Director = "Dir 1" });
        return new CatalogoSolicitud(new object[] { "PRB", "ADO" }, filas);
    }

    static NameValueCollection Form(string po)
    {
        var f = new NameValueCollection();
        f["tipo"] = "ADO"; f["po"] = po; f["so"] = "SO 1"; f["categoria"] = "/A/Cat 1";
        f["titulo"] = "T"; f["descripcion"] = "D"; f["observaciones"] = "O";
        f["volumetria"] = "120"; f["pct"] = "20"; f["token"] = TOKEN;
        return f;
    }

    static ValidadorIniciativa.Resultado Enviar(IdentidadWindows id, NameValueCollection f, AlmacenFalso almacen, PersonasFalsas personas,
                                                string rol = null, Func<string> correoUsuariosAdmin = null)
    {
        var s = SolicitudIniciativa.DesdeFormulario(f, false, null);
        var svc = new IniciativaService(new GeneradorNumeroSolicitudPendiente(), almacen, personas ?? Directorio());
        return svc.Solicitar(s, id, Catalogo(), new CapacidadCategoria(new CapacidadCategoria.Compromiso[0]), rol, correoUsuariosAdmin);
    }

    static IdentidadWindows Win(string cuenta) { return IdentidadWindows.Desde(cuenta, true); }

    static string Mensajes(ValidadorIniciativa.Resultado r, string campo)
    {
        var l = new List<string>();
        foreach (var e in r.Errores) if (e.Campo == campo) l.Add(e.Mensaje);
        return string.Join(" / ", l.ToArray());
    }

    static string Campos(ValidadorIniciativa.Resultado r)
    {
        var l = new List<string>();
        foreach (var e in r.Errores) l.Add(e.Campo);
        return string.Join(",", l.ToArray());
    }

    public static int Main()
    {
        // ---------------- I: identidad ----------------
        var a = new AlmacenFalso();
        var r = Enviar(Win(@"SORIANA\andresvr"), Form(PO), a, null);
        Check("I1 cuenta conocida: valida, nombre y correo de CatPersona (minusculas, sin espacios)",
              "True|Andres Vera Rios|andresvr@soriana.com|SORIANA\\andresvr",
              r.Valida + "|" + r.Destinatarios.SolicitanteNombre + "|" + r.Destinatarios.SolicitanteCorreo + "|" + r.Destinatarios.Cuenta);
        foreach (var c in new[] { @"soriana\ANDRESVR", @"  SORIANA\AndresVR  ", @"OTRODOM\andresvr" })
            Check("I2 normalizacion del dominio '" + c + "': misma persona", "andresvr@soriana.com",
                  Enviar(Win(c), Form(PO), new AlmacenFalso(), null).Destinatarios.SolicitanteCorreo);
        Check("I2 Usuario sin dominio y en minusculas", "andresvr|soriana", Win(@"SORIANA\AndresVR").Usuario + "|" + Win(@"SORIANA\AndresVR").Dominio);

        a = new AlmacenFalso();
        r = Enviar(Win(@"SORIANA\t_andresvr"), Form(PO), a, null);
        Check("I3 cuenta desconocida (t_*): invalida en 'solicitante', no guarda", "False|solicitante|0|",
              r.Valida + "|" + Campos(r) + "|" + a.Altas.Count + "|" + r.Destinatarios.SolicitanteCorreo);
        Check("I3 el mensaje dice la cuenta y el correo buscado", true,
              Mensajes(r, "solicitante").Contains(@"SORIANA\t_andresvr") && Mensajes(r, "solicitante").Contains("t_andresvr@soriana.com"));
        r = Enviar(Win(@"SORIANA\compartido"), Form(PO), new AlmacenFalso(), null);
        Check("I4 correo en dos personas: ambiguo, no se elige", "False|solicitante|ambiguo",
              r.Valida + "|" + Campos(r) + "|" + r.Destinatarios.SolicitanteEstado);
        r = Enviar(Win(@"SORIANA\repnombre"), Form(PO), new AlmacenFalso(), null);
        Check("I5 nombre repetido en otra fila: no se atribuye", "False|solicitante|nombre_repetido",
              r.Valida + "|" + Campos(r) + "|" + r.Destinatarios.SolicitanteEstado);
        foreach (var anon in new[] { IdentidadWindows.Desde("", false), IdentidadWindows.Desde(@"SORIANA\andresvr", false), null })
        {
            a = new AlmacenFalso();
            r = Enviar(anon, Form(PO), a, null);
            Check("I6 sin identidad autenticada: invalida, no guarda", "False|solicitante|0", r.Valida + "|" + Campos(r) + "|" + a.Altas.Count);
        }
        var malCorreo = Directorio().Con("Sol Raro", "solraro@soriana.com ");
        malCorreo.Lista.Add(new PersonaCatalogo { Nombre = "Otro Raro", Correo = "OTRO@" });
        r = Enviar(Win(@"SORIANA\otro"), Form(PO), new AlmacenFalso(), malCorreo);
        Check("I7 cuenta cuyo correo no casa con ningun correo valido: no encontrado", "False|solicitante", r.Valida + "|" + Campos(r));

        // ---------------- P: correo del PO ----------------
        r = Enviar(Win(@"SORIANA\andresvr"), Form(PO), new AlmacenFalso(), null);
        Check("P1 correo del PO elegido (no el de 'Jesus Campa')", "jesuscamor@soriana.com", r.Destinatarios.ProductOwnerCorreo);
        foreach (var caso in new[] { new[] { "PO Sin Correo", "no tiene un correo" }, new[] { "PO Correo Raro", "no tiene un correo" },
                                      new[] { "PO Doble", "m\u00e1s de una persona" }, new[] { "PO Fantasma", "no est\u00e1 en el directorio" } })
        {
            a = new AlmacenFalso();
            r = Enviar(Win(@"SORIANA\andresvr"), Form(caso[0]), a, null);
            Check("P2 " + caso[0] + ": invalida en 'po', sin correo, no guarda", "False|po|True||0",
                  r.Valida + "|" + Campos(r) + "|" + Mensajes(r, "po").Contains(caso[1]) + "|" + r.Destinatarios.ProductOwnerCorreo + "|" + a.Altas.Count);
        }
        var acentos = new PersonasFalsas().Con("Andres Vera Rios", "andresvr@soriana.com").Con("Jes\u00fas  CAMPA morones", "jesus2@soriana.com");
        r = Enviar(Win(@"SORIANA\andresvr"), Form(PO), new AlmacenFalso(), acentos);
        Check("P3 mismo nombre con acentos/mayusculas/espacios (regla ClaveNombre del acuse)", "jesus2@soriana.com", r.Destinatarios.ProductOwnerCorreo);
        acentos.Con(PO, "jesuscamor@soriana.com");
        r = Enviar(Win(@"SORIANA\andresvr"), Form(PO), new AlmacenFalso(), acentos);
        Check("P4 ... y si las dos grafias existen: ambiguo, se rechaza", "False|po", r.Valida + "|" + Campos(r));
        var fpo = Form("PO Que No Esta En La Cascada");
        r = Enviar(Win(@"SORIANA\andresvr"), fpo, new AlmacenFalso(), null);
        Check("P5 PO fuera de la cascada: un solo error de catalogo, no se busca su correo", "False|po|True",
              r.Valida + "|" + Campos(r) + "|" + Mensajes(r, "po").Contains("catalogo"));
        var fcombo = Form(PO); fcombo["so"] = "SO Otro";
        r = Enviar(Win(@"SORIANA\andresvr"), fcombo, new AlmacenFalso(), null);
        Check("P6 PO que no forma fila con SO/Categoria: rechazada por la cascada", "False", r.Valida);

        // ---------------- B: lo que manda el navegador ----------------
        a = new AlmacenFalso();
        var fb = Form(PO);
        fb["solicitante"] = "Otro Nombre"; fb["nombre"] = "Otro Nombre"; fb["usuario"] = @"SORIANA\jefe";
        fb["cuenta"] = @"SORIANA\jefe"; fb["correo"] = "atacante@evil.com"; fb["solicitante_correo"] = "atacante@evil.com";
        fb["po_correo"] = "atacante@evil.com"; fb["product_owner_correo"] = "atacante@evil.com";
        r = Enviar(Win(@"SORIANA\andresvr"), fb, a, null);
        Check("B1 campos de identidad/correo del navegador ignorados: se guarda lo resuelto",
              "True|SORIANA\\andresvr|Andres Vera Rios|andresvr@soriana.com|jesuscamor@soriana.com",
              r.Valida + "|" + a.Altas[0].Cuenta + "|" + a.Altas[0].SolicitanteNombre + "|" + a.Altas[0].SolicitanteCorreo + "|" + a.Altas[0].ProductOwnerCorreo);
        var j = IniciativaService.ComoJson(r);
        var js = (Dictionary<string, object>)j["solicitante"];
        Check("B2 la respuesta tambien trae lo resuelto", "andresvr@soriana.com|jesuscamor@soriana.com", js["correo"] + "|" + j["product_owner_correo"]);

        // ---------------- S: almacen ----------------
        a = new AlmacenFalso { Hay = false };
        r = Enviar(Win(@"SORIANA\andresvr"), Form(PO), a, null);
        j = IniciativaService.ComoJson(r);
        Check("S1 sin sql/29: valida, NO guarda, numero pendiente (como antes)", "True|False|||True|0",
              r.Valida + "|" + j["guardada"] + "|" + j["numero_solicitud"] + "|" + (r.Numero == null ? "" : "x") + "|" +
              (j["numero_pendiente"] as string == GeneradorNumeroSolicitudPendiente.Motivo) + "|" + a.Altas.Count);

        a = new AlmacenFalso();
        r = Enviar(Win(@"SORIANA\andresvr"), Form(PO), a, null);
        j = IniciativaService.ComoJson(r);
        var alta = a.Altas[0];
        Check("S2 con sql/29: guarda UNA vez con #0000001", "True|True|True|#0000001|1", r.Valida + "|" + j["guardada"] + "|" + j["nuevo"] + "|" + j["numero_solicitud"] + "|" + a.Altas.Count);
        Check("S2 los campos que se guardan", "ADO|Jesus Campa Morones|SO 1|/A/Cat 1|Dir 1|T|D|O|120|0.2000|" + TOKEN,
              alta.Tipo + "|" + alta.Po + "|" + alta.So + "|" + alta.Categoria + "|" + alta.Director + "|" + alta.Titulo + "|" +
              alta.Descripcion + "|" + alta.Observaciones + "|" + alta.Volumetria + "|" +
              alta.Pct.ToString(System.Globalization.CultureInfo.InvariantCulture) + "|" + alta.Token);
        Check("S2 numero_pendiente null y pendientes de guardada", "|True", j["numero_pendiente"] + "|" +
              (((List<string>)j["pendientes"]).Count == IniciativaService.PendientesGuardada.Length));

        r = Enviar(Win(@"SORIANA\andresvr"), Form(PO), a, null);
        j = IniciativaService.ComoJson(r);
        Check("S3 mismo token otra vez: mismo numero, nuevo=false, sin otra alta", "True|False|#0000001|1",
              j["guardada"] + "|" + j["nuevo"] + "|" + j["numero_solicitud"] + "|" + a.Altas.Count);
        var f2 = Form(PO); f2["token"] = Guid.NewGuid().ToString();
        r = Enviar(Win(@"SORIANA\andresvr"), f2, a, null);
        Check("S4 otro borrador: #0000002", "#0000002|2", r.Numero + "|" + a.Altas.Count);

        foreach (var tok in new[] { null, "", "no-es-guid", "00000000-0000-0000-0000-000000000000" })
        {
            var ft = Form(PO); ft["token"] = tok;
            var at = new AlmacenFalso();
            r = Enviar(Win(@"SORIANA\andresvr"), ft, at, null);
            Check("S5 token '" + (tok ?? "(ausente)") + "' con sql/29: invalida en 'token', no guarda", "False|token|0",
                  r.Valida + "|" + Campos(r) + "|" + at.Altas.Count);
        }
        a = new AlmacenFalso();
        var fi = Form(PO); fi["titulo"] = " ";
        r = Enviar(Win(@"SORIANA\andresvr"), fi, a, null);
        Check("S6 invalida: no guarda ni pide numero", "False|0|", r.Valida + "|" + a.Altas.Count + "|" + r.Numero);
        a = new AlmacenFalso { Lanza = new ErrorSolicitud(51406, "x") };
        string capturado = "sin error";
        try { Enviar(Win(@"SORIANA\andresvr"), Form(PO), a, null); }
        catch (ErrorSolicitud ex) { capturado = ex.Numero.ToString(); }
        Check("S7 un error de la base (51406) llega al handler, no se traga", "51406", capturado);
        var rca = SolicitudIniciativa.DesdeFormulario(Form(PO), true, @"C:\x\RCA final.DOCX");
        a = new AlmacenFalso();
        new IniciativaService(new GeneradorNumeroSolicitudPendiente(), a, Directorio())
            .Solicitar(rca, Win(@"SORIANA\andresvr"), Catalogo(), new CapacidadCategoria(new CapacidadCategoria.Compromiso[0]));
        Check("S8 RCA: solo la extension original", "DOCX", a.Altas[0].RcaExtension);

        // ---------------- J: forma de la respuesta invalida ----------------
        r = Enviar(Win(@"SORIANA\t_andresvr"), Form("PO Sin Correo"), new AlmacenFalso(), null);
        j = IniciativaService.ComoJson(r);
        Check("J1 invalida: guardada=false, nuevo=false, sin correos resueltos", "False|False|||",
              j["guardada"] + "|" + j["nuevo"] + "|" + ((Dictionary<string, object>)j["solicitante"])["correo"] + "|" + j["product_owner_correo"] + "|" + j["numero_solicitud"]);

        // ---------------- X: ADM / MOD sin CatPersona (dbo.UsuariosAdmin, sql/35) ----------------
        // `correo` simula CorreoAdmin.Para (el CorreoUsuario de la cuenta
        // autenticada en dbo.UsuariosAdmin); `pedidos` cuenta cuantas veces
        // se consulto.
        int pedidos = 0;
        Func<string, Func<string>> correo = delegate (string c) { return delegate { pedidos++; return c; }; };

        foreach (var rol in new[] { RolAdmin.Adm, RolAdmin.Mod })
        {
            pedidos = 0;
            a = new AlmacenFalso();
            r = Enviar(Win(@"SORIANA\andresvr"), Form(PO), a, null, rol, correo("otro@soriana.com"));
            Check("X1 " + rol + " que SI esta en CatPersona: igual que siempre (nombre y correo de CatPersona), UsuariosAdmin ni se consulta",
                  "True|CATPERSONA|Andres Vera Rios|andresvr@soriana.com|1|Andres Vera Rios|0",
                  r.Valida + "|" + r.Destinatarios.FuenteSolicitante + "|" + r.Destinatarios.SolicitanteNombre + "|" +
                  r.Destinatarios.SolicitanteCorreo + "|" + a.Altas.Count + "|" + a.Altas[0].SolicitanteNombre + "|" + pedidos);
        }

        foreach (var rol in new[] { RolAdmin.Adm, RolAdmin.Mod })
        {
            a = new AlmacenFalso();
            r = Enviar(Win(@"SORIANA\t_olgado"), Form(PO), a, null, rol, correo("  T_Olgado@Soriana.com "));
            j = IniciativaService.ComoJson(r);
            js = (Dictionary<string, object>)j["solicitante"];
            Check("X2 " + rol + " de UsuariosAdmin SIN CatPersona: valida y GUARDA con su CorreoUsuario, sin nombre inventado",
                  @"True||USUARIOSADMIN|1|SORIANA\t_olgado||t_olgado@soriana.com|jesuscamor@soriana.com|True|#0000001",
                  r.Valida + "|" + Campos(r) + "|" + r.Destinatarios.FuenteSolicitante + "|" + a.Altas.Count + "|" + a.Altas[0].Cuenta + "|" +
                  a.Altas[0].SolicitanteNombre + "|" + a.Altas[0].SolicitanteCorreo + "|" + a.Altas[0].ProductOwnerCorreo + "|" +
                  j["guardada"] + "|" + j["numero_solicitud"]);
            Check("X2 " + rol + ": la respuesta dice la cuenta, el correo y la fuente; nombre null",
                  @"SORIANA\t_olgado|t_olgado@soriana.com|USUARIOSADMIN|",
                  js["cuenta"] + "|" + js["correo"] + "|" + js["fuente"] + "|" + js["nombre"]);
        }

        // Una cuenta cualquiera dada de alta HOY en UsuariosAdmin: nada en el
        // codigo la nombra; basta su rol y su CorreoUsuario.
        a = new AlmacenFalso();
        r = Enviar(Win(@"OTRODOM\cuenta.nueva2026"), Form(PO), a, null, RolAdmin.Mod, correo("cuenta.nueva2026@otro.mx"));
        Check("X3 cuenta nueva en UsuariosAdmin (otro dominio, sin CatPersona): mismo trato sin cambiar codigo",
              @"True|USUARIOSADMIN|OTRODOM\cuenta.nueva2026|cuenta.nueva2026@otro.mx",
              r.Valida + "|" + r.Destinatarios.FuenteSolicitante + "|" + a.Altas[0].Cuenta + "|" + a.Altas[0].SolicitanteCorreo);
        var fuenteAlta = System.IO.File.ReadAllText(System.IO.Path.Combine("App_Code", "SolicitudIniciativaAlta.cs")) +
                         System.IO.File.ReadAllText(System.IO.Path.Combine("App_Code", "IniciativaService.cs"));
        Check("X3 ninguna cuenta ni correo fijo en el codigo del alta", "False|False|False",
              fuenteAlta.Contains("t_olgado") + "|" + fuenteAlta.Contains("omaralus") + "|" + fuenteAlta.Contains("danielalc"));

        foreach (var rol in new[] { RolAdmin.Adm, RolAdmin.Mod })
        {
            a = new AlmacenFalso { Admin = false };
            r = Enviar(Win(@"SORIANA\t_olgado"), Form(PO), a, null, rol, correo("t_olgado@soriana.com"));
            Check("X4 " + rol + " sin CatPersona y la base SIN sql/35: 422 claro en 'solicitante', el almacen ni se llama",
                  "False|solicitante|True|0|False",
                  r.Valida + "|" + Campos(r) + "|" + (Mensajes(r, "solicitante") == DestinatariosSolicitud.MensajeSinSql35) + "|" +
                  a.Altas.Count + "|" + IniciativaService.ComoJson(r)["guardada"]);
        }
        a = new AlmacenFalso { Hay = false };
        r = Enviar(Win(@"SORIANA\t_olgado"), Form(PO), a, null, RolAdmin.Mod, correo("t_olgado@soriana.com"));
        j = IniciativaService.ComoJson(r);
        Check("X4 sin sql/29: valida y no guarda (numero pendiente), como cualquier solicitud",
              "True|0|False||True",
              r.Valida + "|" + a.Altas.Count + "|" + j["guardada"] + "|" + j["numero_solicitud"] + "|" +
              (j["numero_pendiente"] as string == GeneradorNumeroSolicitudPendiente.Motivo));

        foreach (var c in new[] { null, "", "   ", "no es correo", "a@b", "dos correos@soriana.com" })
        {
            a = new AlmacenFalso();
            r = Enviar(Win(@"SORIANA\t_olgado"), Form(PO), a, null, RolAdmin.Mod, correo(c));
            Check("X5 MOD sin CatPersona y CorreoUsuario " + (c == null ? "(ninguno o ambiguo)" : "'" + c + "'") + ": invalida en 'solicitante', no guarda",
                  "False|solicitante|True|0|",
                  r.Valida + "|" + Campos(r) + "|" +
                  (Mensajes(r, "solicitante") == DestinatariosSolicitud.MensajeSinCorreoAdmin(@"SORIANA\t_olgado")) + "|" +
                  a.Altas.Count + "|" + r.Destinatarios.SolicitanteCorreo);
        }
        a = new AlmacenFalso();
        r = Enviar(Win(@"SORIANA\t_olgado"), Form(PO), a, null, RolAdmin.Adm, null);
        Check("X5 ADM sin CatPersona y sin fuente de UsuariosAdmin: invalida, no guarda", "False|solicitante|0",
              r.Valida + "|" + Campos(r) + "|" + a.Altas.Count);

        foreach (var caso in new[] { new[] { @"SORIANA\compartido", "ambiguo" }, new[] { @"SORIANA\repnombre", "nombre_repetido" } })
        {
            a = new AlmacenFalso();
            r = Enviar(Win(caso[0]), Form(PO), a, null, RolAdmin.Adm, correo("adm.unico@soriana.com"));
            Check("X6 ADM " + caso[1] + " en CatPersona: no se elige ninguna fila; va por UsuariosAdmin",
                  "True|" + caso[1] + "|USUARIOSADMIN||adm.unico@soriana.com",
                  r.Valida + "|" + r.Destinatarios.SolicitanteEstado + "|" + r.Destinatarios.FuenteSolicitante + "|" +
                  a.Altas[0].SolicitanteNombre + "|" + a.Altas[0].SolicitanteCorreo);
        }

        // Sin rol ADM/MOD (PO/SO por la regla derivada, VIEWER, un rol raro):
        // la regla estricta de CatPersona de siempre; UsuariosAdmin ni se mira.
        foreach (var rol in new[] { null, RolAdmin.Viewer, "adm", "mod", "ADM ", "SUPER" })
        {
            pedidos = 0;
            a = new AlmacenFalso();
            r = Enviar(Win(@"SORIANA\t_olgado"), Form(PO), a, null, rol, correo("t_olgado@soriana.com"));
            Check("X7 rol " + (rol == null ? "(ninguno: PO/SO o VIEWER)" : "'" + rol + "'") + " sin CatPersona: regla estricta, sin UsuariosAdmin",
                  "False|solicitante|True|0|0",
                  r.Valida + "|" + Campos(r) + "|" +
                  (Mensajes(r, "solicitante") == DestinatariosSolicitud.MensajeSolicitante(IdentidadAcuse.NoEncontrado, Win(@"SORIANA\t_olgado"))) + "|" +
                  a.Altas.Count + "|" + pedidos);
        }
        a = new AlmacenFalso();
        r = Enviar(Win(@"SORIANA\andresvr"), Form(PO), a, null, null, correo("x@soriana.com"));
        Check("X7 PO/SO (sin rol) que esta en CatPersona: guarda como siempre", "True|CATPERSONA|Andres Vera Rios|andresvr@soriana.com",
              r.Valida + "|" + r.Destinatarios.FuenteSolicitante + "|" + a.Altas[0].SolicitanteNombre + "|" + a.Altas[0].SolicitanteCorreo);

        foreach (var anon in new[] { IdentidadWindows.Desde("", false), IdentidadWindows.Desde(@"SORIANA\t_olgado", false), null })
        {
            pedidos = 0;
            a = new AlmacenFalso();
            r = Enviar(anon, Form(PO), a, null, RolAdmin.Adm, correo("t_olgado@soriana.com"));
            Check("X8 ADM sin identidad autenticada: invalida, sin UsuariosAdmin", "False|solicitante|0|0",
                  r.Valida + "|" + Campos(r) + "|" + a.Altas.Count + "|" + pedidos);
        }

        var fx = Form(PO); fx["so"] = "SO Otro";
        var fcat = Form(PO); fcat["categoria"] = "/No/Existe";
        var fvacio = Form(PO); fvacio["titulo"] = ""; fvacio["descripcion"] = " ";
        var fpct = Form(PO); fpct["pct"] = "150";
        foreach (var caso in new[] { new object[] { "PO fuera de la cascada", Form("PO Que No Esta En La Cascada") },
                                      new object[] { "SO que no forma fila", fx }, new object[] { "categoria que no existe", fcat },
                                      new object[] { "PO sin correo", Form("PO Sin Correo") }, new object[] { "PO ambiguo", Form("PO Doble") },
                                      new object[] { "titulo y descripcion vacios", fvacio }, new object[] { "% fuera de rango", fpct } })
        {
            a = new AlmacenFalso();
            r = Enviar(Win(@"SORIANA\t_olgado"), (NameValueCollection)caso[1], a, null, RolAdmin.Mod, correo("t_olgado@soriana.com"));
            Check("X9 MOD por UsuariosAdmin + " + caso[0] + ": se sigue rechazando, sin error de solicitante, no guarda", "False|False|0",
                  r.Valida + "|" + Campos(r).Contains("solicitante") + "|" + a.Altas.Count);
        }

        var ft2 = Form(PO);
        ft2["rol"] = "ADM"; ft2["esAdm"] = "true"; ft2["excepcion_adm"] = "true"; ft2["fuente"] = "USUARIOSADMIN";
        r = Enviar(Win(@"SORIANA\t_olgado"), ft2, new AlmacenFalso(), null, null, null);
        Check("X10 rol/fuente mandados por el navegador no abren nada", "False|solicitante|",
              r.Valida + "|" + Campos(r) + "|" + r.Destinatarios.FuenteSolicitante);
        var ft3 = Form(PO);
        ft3["correo"] = "inventado@soriana.com"; ft3["solicitante_correo"] = "inventado@soriana.com"; ft3["nombre"] = "Inventado";
        a = new AlmacenFalso();
        r = Enviar(Win(@"SORIANA\t_olgado"), ft3, a, null, RolAdmin.Mod, correo("t_olgado@soriana.com"));
        Check("X10 nombre/correo del navegador no se usan: el correo es el de UsuariosAdmin", "True||t_olgado@soriana.com",
              r.Valida + "|" + a.Altas[0].SolicitanteNombre + "|" + a.Altas[0].SolicitanteCorreo);

        var hnd = System.IO.File.ReadAllText(System.IO.Path.Combine("handlers", "admin_iniciativas_validar.ashx"));
        Check("X11 handler: rol del servidor (AccesoAdmin.Rol) y correo de UsuariosAdmin por la cuenta autenticada; nada del formulario",
              "True|True|True|False",
              hnd.Contains("Solicitar(solicitud, identidad, AccesoAdmin.Rol(context), delegate") + "|" +
              hnd.Contains("CorreoAdmin.Para(identidad, CorreoAdmin.Fuente,") + "|" +
              (hnd.IndexOf("AccesoIniciativas.ExigirSolicitud(context)") < hnd.IndexOf("AccesoAdmin.Rol(context)")) + "|" +
              (hnd.Contains("req.Form[\"rol") || hnd.Contains("req.Form[\"correo") || hnd.Contains("QueryString")));
        Check("X11 handler: 51417 y 51418 de la base van a 'solicitante'", true,
              hnd.Contains("ex.Numero == 51405 || ex.Numero == 51417 || ex.Numero == 51418 ? DestinatariosSolicitud.CampoSolicitante"));
        a = new AlmacenFalso { Lanza = new ErrorSolicitud(51417, "x") };
        capturado = "sin error";
        try { Enviar(Win(@"SORIANA\t_olgado"), Form(PO), a, null, RolAdmin.Mod, correo("t_olgado@soriana.com")); }
        catch (ErrorSolicitud ex) { capturado = ex.Numero.ToString(); }
        Check("X11 la base rechaza (51417, UsuariosAdmin cambio): llega al handler, no se traga", "51417", capturado);
        Check("X12 MOD sigue sin ADM: RolAdmin MOD / ADM+MOD = MOD, solo todas ADM = ADM", "MOD|MOD|ADM|VIEWER|VIEWER",
              RolAdmin.Resolver(new[] { "MOD" }) + "|" + RolAdmin.Resolver(new[] { "ADM", "MOD" }) + "|" + RolAdmin.Resolver(new[] { "ADM" }) + "|" +
              RolAdmin.Resolver(new string[0]) + "|" + RolAdmin.Resolver(new[] { "ADM", null }));

        // X13 (sql/36): con la base nueva el almacen pide la fuente y la
        // respuesta dice lo GUARDADO (el nombre de UsuariosAdmin, no uno del
        // sitio); sin sql/36 no se piden esos parametros.
        a = new AlmacenFalso { FuenteGuardada = "USUARIOSADMIN", NombreGuardado = "Nombre en UsuariosAdmin" };
        r = Enviar(Win(@"SORIANA\t_olgado"), Form(PO), a, null, RolAdmin.Mod, correo("t_olgado@soriana.com"));
        js = (Dictionary<string, object>)IniciativaService.ComoJson(r)["solicitante"];
        Check("X13 sql/36: ConFuente y la respuesta con el nombre guardado por la base", "True|True|USUARIOSADMIN|Nombre en UsuariosAdmin",
              r.Guardada + "|" + a.Altas[0].ConFuente + "|" + js["fuente"] + "|" + js["nombre"]);
        a = new AlmacenFalso { Admin = false, FuenteGuardada = "X", NombreGuardado = "X" };
        r = Enviar(Win(@"SORIANA\andresvr"), Form(PO), a, null, null, null);
        Check("X13 sin sql/36: CatPersona guarda sin pedir la fuente; la respuesta es la del sitio", "True|False|CATPERSONA|Andres Vera Rios",
              r.Guardada + "|" + a.Altas[0].ConFuente + "|" + r.Destinatarios.FuenteSolicitante + "|" + r.Destinatarios.SolicitanteNombre);

        // ---------------- M: Modificar = reemplazo (sql/42) ----------------
        var canc = new CancelacionesIniFalsas();
        SolicitudesIniciativa.Cancelaciones = canc;
        {
            Func<NameValueCollection, int, string, ValidadorIniciativa.Resultado> reemplazar = delegate (NameValueCollection f, int original, string motivo)
            {
                a = new AlmacenFalso();
                var sol = SolicitudIniciativa.DesdeFormulario(f, false, null);
                var svc = new IniciativaService(new GeneradorNumeroSolicitudPendiente(), a, Directorio());
                return svc.Solicitar(sol, Win(@"SORIANA\andresvr"), Catalogo(), new CapacidadCategoria(new CapacidadCategoria.Compromiso[0]), null, null, original, motivo);
            };
            var fm = Form(PO); fm["titulo"] = "Titulo corregido";
            r = reemplazar(fm, 12, "Me equivoque de titulo");
            var altaR = canc.Reemplazos.Count == 1 ? canc.Reemplazos[0] : null;
            Check("M1 reemplazo valido: Reemplazar (no Crear) con la original, el motivo, la cuenta de IIS y los datos corregidos",
                  "True|1|0|12|Me equivoque de titulo|SORIANA\\andresvr|Titulo corregido|andresvr@soriana.com",
                  r.Guardada + "|" + canc.Reemplazos.Count + "|" + a.Altas.Count + "|" + altaR.ReemplazaA + "|" + altaR.MotivoCancelacion + "|" +
                  altaR.Cuenta + "|" + altaR.Titulo + "|" + altaR.SolicitanteCorreo);
            var jm = IniciativaService.ComoJson(r);
            Check("M2 la respuesta dice el numero nuevo y a cual reemplaza", "#0000050|#0000012", jm["numero_solicitud"] + "|" + jm["reemplaza_a"]);
            canc.Reemplazos.Clear();
            var mala = Form(PO); mala["titulo"] = "";
            r = reemplazar(mala, 12, "m");
            Check("M3 reemplazo que no pasa la validacion de envio: ni Reemplazar ni Crear (la original sigue)", "False|0|0",
                  r.Valida + "|" + canc.Reemplazos.Count + "|" + a.Altas.Count);
            r = reemplazar(Form("PO Fantasma"), 12, "m");
            Check("M4 PO sin correo unico en CatPersona: no valida, nada se guarda", "False|0", r.Valida + "|" + canc.Reemplazos.Count);
            var sinToken = Form(PO); sinToken["token"] = "";
            r = reemplazar(sinToken, 12, "m");
            Check("M5 sin token: no valida, nada se guarda", "False|0", r.Valida + "|" + canc.Reemplazos.Count);
            canc.Lanza = new ErrorSolicitud(51421, "ya no esta pendiente");
            var lanzo = "sin error";
            try { reemplazar(Form(PO), 12, "m"); }
            catch (ErrorSolicitud ex) { lanzo = ex.Numero + "|" + ex.EstadoHttp + "|" + ex.Tipo + "|" + (ex.Message.IndexOf("pendiente", StringComparison.Ordinal) > 0); }
            Check("M6 la base dice que ADM la reviso antes (51421): sube al handler (409 SolicitudNoPendiente)", "51421|409|SolicitudNoPendiente|True", lanzo);
            canc.Lanza = null;
            r = Enviar(Win(@"SORIANA\andresvr"), Form(PO), a = new AlmacenFalso(), null);
            Check("M7 envio normal: Crear, nunca Reemplazar; reemplaza_a null", "1|0|", a.Altas.Count + "|" + canc.Reemplazos.Count + "|" + IniciativaService.ComoJson(r)["reemplaza_a"]);
            Check("M8 mensajes / estados de sql/42", "404|422|422|500|409|True",
                  new ErrorSolicitud(51411, "x").EstadoHttp + "|" + new ErrorSolicitud(51419, "x").EstadoHttp + "|" + new ErrorSolicitud(51420, "x").EstadoHttp + "|" +
                  new ErrorSolicitud(51424, "x").EstadoHttp + "|" + new ErrorSolicitud(51423, "x").EstadoHttp + "|" +
                  (new ErrorSolicitud(51405, "texto de la base").Message == "texto de la base"));
            var hv = System.IO.File.ReadAllText(System.IO.Path.Combine("handlers", "admin_iniciativas_validar.ashx"));
            Check("M9 handler: cancelar / reemplazar firman con la cuenta de IIS; el motivo se revisa antes de la base", "True|True|True",
                  hv.Contains("c.Cancelar(numero, identidad.Original, motivo)") + "|" + hv.Contains("}, reemplazaA, motivoCancelacion);") + "|" +
                  (hv.IndexOf("ErrorMotivo(context, motivoCancelacion, \"motivo_cancelacion\")") < hv.IndexOf("new IniciativaService().Solicitar(")));
        }

        AvisoDePuntaAPunta();

        Console.WriteLine(fallos == 0 ? "OK: todo paso (" + pasados + ")" : "FALLOS: " + fallos);
        return fallos == 0 ? 0 : 1;
    }

    sealed class TransporteN : ITransporteAvisoTeams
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

    static string Diag(ValidadorIniciativa.Resultado r) { return AvisoTeams.Diagnostico(AvisoNuevaSolicitud.Iniciativa(r)); }

    static void AvisoDePuntaAPunta()
    {
        var t = new TransporteN();
        var url = "https://prueba.invalid/hook?sig=FALSO";
        AvisoNuevaSolicitud.Avisador = delegate { return new AvisoTeams(delegate { return url; }, t, null, 1000); };
        AvisoNuevaSolicitud.AhoraUtc = delegate { return DateTime.UtcNow; };
        var yo = Win(@"SORIANA\andresvr");

        // N1 alta nueva: un aviso con los datos guardados y el contrato de seis campos.
        AvisoNuevaSolicitud.Intentos = new RegistroIntentosAviso();
        var a = new AlmacenFalso();
        var r = Enviar(yo, Form(PO), a, null);
        Check("N1 alta nueva: aviso_teams = Enviado", "Enviado", Diag(r));
        Check("N1 un aviso", 1, t.Cuerpos.Count);
        var p = t.Cuerpos.Count == 1 ? t.Cuerpos[0] : "";
        Check("N1 seis campos: evento|tipo|correo|nombre|numero|fecha", true,
              p.Contains("NEW_REQUEST|Initiative|andresvr@soriana.com|Andres Vera Rios|#0000001|" + AvisoNuevaSolicitud.Fecha(DateTime.UtcNow) + "\""));
        t.Cuerpos.Clear();
        r = Enviar(yo, Form(PO), a, null);
        Check("N1 reintento tras un aviso: NoAplica, sin duplicado", "NoAplica|0|False", Diag(r) + "|" + t.Cuerpos.Count + "|" + r.Nuevo);

        // N2 el aviso falla: la solicitud sigue guardada y la respuesta lo dice.
        foreach (var falla in new[] { "500", "timeout", "red" })
        {
            AvisoNuevaSolicitud.Intentos = new RegistroIntentosAviso();
            a = new AlmacenFalso(); t.Cuerpos.Clear();
            t.Estado = falla == "500" ? 500 : 202;
            t.Lanza = falla == "timeout" ? new System.Net.WebException("t", System.Net.WebExceptionStatus.Timeout)
                    : falla == "red" ? new System.Net.WebException("r", System.Net.WebExceptionStatus.ConnectFailure) : null;
            r = Enviar(yo, Form(PO), a, null);
            var d = Diag(r);
            var j = IniciativaService.ComoJson(r);
            Check("N2 aviso " + falla + ": Fallido y la solicitud sigue guardada y nueva", "Fallido|True|True|True|#0000001",
                  d + "|" + r.Valida + "|" + j["guardada"] + "|" + j["nuevo"] + "|" + j["numero_solicitud"]);
            t.Cuerpos.Clear(); t.Estado = 202; t.Lanza = null;
            r = Enviar(yo, Form(PO), a, null);
            Check("N2 aviso " + falla + ": el reintento no reenvia (pudo haber llegado)", "NoAplica|0", Diag(r) + "|" + t.Cuerpos.Count);
        }

        // N3 COMMIT y luego excepcion: el handler responde 500 sin avisar; el
        // reintento del navegador (mismo token) recupera UN aviso.
        AvisoNuevaSolicitud.Intentos = new RegistroIntentosAviso();
        a = new AlmacenFalso { LanzaTrasGuardar = new TimeoutException("SQL timeout tras COMMIT") };
        t.Cuerpos.Clear();
        string lanzo = null;
        try { Enviar(yo, Form(PO), a, null); } catch (TimeoutException ex) { lanzo = ex.GetType().Name; }
        Check("N3 primer envio: guardado, lanza, ningun aviso", "1|TimeoutException|0", a.Altas.Count + "|" + lanzo + "|" + t.Cuerpos.Count);
        r = Enviar(yo, Form(PO), a, null);
        Check("N3 reintento: Nuevo = false y mismo numero", "False|#0000001", r.Nuevo + "|" + r.Numero);
        Check("N3 reintento: recupera el aviso (Enviado, uno)", "Enviado|1", Diag(r) + "|" + t.Cuerpos.Count);
        Check("N3 aviso recuperado con el mismo contrato", true,
              t.Cuerpos.Count == 1 && t.Cuerpos[0].Contains("NEW_REQUEST|Initiative|andresvr@soriana.com|Andres Vera Rios|#0000001|"));
        Check("N3 respuesta del reintento: guardada, no nueva", "True|False",
              IniciativaService.ComoJson(r)["guardada"] + "|" + IniciativaService.ComoJson(r)["nuevo"]);
        t.Cuerpos.Clear();
        r = Enviar(yo, Form(PO), a, null);
        Check("N3 segundo reintento: NoAplica, sin duplicado", "NoAplica|0", Diag(r) + "|" + t.Cuerpos.Count);

        // N4 reintento fuera de la ventana o sin fecha: no se avisa.
        AvisoNuevaSolicitud.Intentos = new RegistroIntentosAviso();
        a = new AlmacenFalso { LanzaTrasGuardar = new TimeoutException("x") };
        try { Enviar(yo, Form(PO), a, null); } catch (TimeoutException) { }
        t.Cuerpos.Clear();
        AvisoNuevaSolicitud.AhoraUtc = delegate { return DateTime.UtcNow + AvisoNuevaSolicitud.VentanaRecuperacion + TimeSpan.FromMinutes(1); };
        r = Enviar(yo, Form(PO), a, null);
        Check("N4 reintento fuera de la ventana: NoAplica", "NoAplica|0", Diag(r) + "|" + t.Cuerpos.Count);
        AvisoNuevaSolicitud.AhoraUtc = delegate { return DateTime.UtcNow; };
        r.FechaGuardadaUtc = null;
        Check("N4 reintento sin fecha guardada: NoAplica", "NoAplica|0", Diag(r) + "|" + t.Cuerpos.Count);

        // N5 un reintento concurrente recupero primero: el alta original ya no avisa.
        AvisoNuevaSolicitud.Intentos = new RegistroIntentosAviso();
        var ahora = DateTime.UtcNow;
        Check("N5 recuperacion primero y luego el alta: un solo aviso", "True|False|False",
              AvisoNuevaSolicitud.Intentos.MarcarRecuperacion("I#9", ahora) + "|" + AvisoNuevaSolicitud.Intentos.MarcarNuevo("I#9", ahora) + "|" +
              AvisoNuevaSolicitud.Intentos.MarcarRecuperacion("I#9", ahora));

        // N6 reemplazo (Modificar): no avisa (decision pendiente).
        AvisoNuevaSolicitud.Intentos = new RegistroIntentosAviso();
        t.Cuerpos.Clear();
        r = Enviar(yo, Form(PO), new AlmacenFalso(), null);
        r.ReemplazaA = 7;
        Check("N6 reemplazo: NoAplica", "NoAplica|0", Diag(r) + "|" + t.Cuerpos.Count);

        // N7 webhook apagado o URL invalido: nada sale y la solicitud sigue guardada.
        foreach (var caso in new[] { "", "http://prueba.invalid/hook", "no es url" })
        {
            AvisoNuevaSolicitud.Intentos = new RegistroIntentosAviso();
            url = caso; t.Cuerpos.Clear();
            r = Enviar(yo, Form(PO), new AlmacenFalso(), null);
            var esperado = caso == "" ? "Desactivado" : "Invalido";
            Check("N7 webhook '" + caso + "': " + esperado + ", 0 envios, guardada", esperado + "|0|True",
                  Diag(r) + "|" + t.Cuerpos.Count + "|" + r.Guardada);
        }

        // N8 solicitante sin correo ni nombre: posiciones vacias, el aviso sale.
        url = "https://prueba.invalid/hook?sig=FALSO";
        AvisoNuevaSolicitud.Intentos = new RegistroIntentosAviso();
        t.Cuerpos.Clear();
        r = Enviar(yo, Form(PO), new AlmacenFalso(), null);
        r.Destinatarios.SolicitanteNombre = null;
        r.Destinatarios.SolicitanteCorreo = null;
        Check("N8 sin correo ni nombre: Enviado con posiciones vacias", true,
              Diag(r) == "Enviado" && t.Cuerpos.Count == 1 && t.Cuerpos[0].Contains("NEW_REQUEST|Initiative|||#0000001|"));

        AvisoNuevaSolicitud.Avisador = delegate { return AvisoTeams.Sitio; };
        AvisoNuevaSolicitud.Intentos = new RegistroIntentosAviso();
    }
}
