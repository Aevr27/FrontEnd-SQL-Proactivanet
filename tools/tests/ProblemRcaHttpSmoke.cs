// tools/tests/ProblemRcaHttpSmoke.cs - el RCA de los Problem por HTTP, sin
// base (fakes de IAlmacenRcaProblem y del revisor): autorizacion, validacion
// y como se dice cada respuesta. El SQL real lo cubre
// ProblemRcaSqlLocalDbSmoke.cs.
//
//   R  admin_iniciativas_rca.ashx: 403 a anonimo / VIEWER / MOD sin tocar el
//      almacen; 405; 400 sin folio; GET sin sql/66 = disponible false; GET
//      404; GET de un Problem abierto, de uno Cerrado y de uno con RCA NULL;
//      POST sin valor / valor raro / motivo largo = 422 sin escribir; POST
//      sin sql/66 = 501; POST Si (el motivo se tira), No con motivo, No sin
//      motivo; la base rechaza Cerrado = 409, no PRB = 422; un error
//      inesperado = 500 guardada null.
//   P  Leer / ParaAlta (los usan Crear y Aprobar): PRB sin RCA con sql/66 =
//      422 FaltaRca; sin sql/66 = sin pedir nada; otro tipo con RCA = 422;
//      con RCA sin sql/66 = 501; "sí" / "NO" se normalizan.
//   A  aprobar (admin_iniciativas_solicitudes_nuevas_revision.ashx): PRB sin
//      RCA = 422 sin aprobar; Si / No + motivo llegan al revisor; ADO con RCA
//      = 422; revisor sin IRevisorConRca = 501; la base rechaza el RCA =
//      aprobada false con el estado de ErrorRca; sin sql/66 aprueba como antes.
//
// Compilar y correr desde la raiz del repo (PowerShell):
//   $csc = "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
//   Get-Content handlers\admin_iniciativas_rca.ashx | Select-Object -Skip 1 | Set-Content <scratch>\rca.cs
//   Get-Content handlers\admin_iniciativas_solicitudes_nuevas_revision.ashx | Select-Object -Skip 1 | Set-Content <scratch>\rev.cs
//   & $csc /nologo /out:<scratch>\RcaHttp.exe /r:System.dll /r:System.Core.dll /r:System.Data.dll `
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll /r:System.Xml.dll `
//       App_Code\*.cs <scratch>\rca.cs <scratch>\rev.cs tools\tests\ProblemRcaHttpSmoke.cs
using System;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Web;
using System.Web.Script.Serialization;

sealed class RolesRcaFalsos : IFuenteRolesAdmin
{
    readonly Dictionary<string, string[]> filas = new Dictionary<string, string[]>();
    public RolesRcaFalsos Con(string cuenta, params string[] accesos) { filas[cuenta.ToUpperInvariant()] = accesos; return this; }
    public IList<string> AccesosDe(string cuenta) { string[] f; return filas.TryGetValue(cuenta.Trim().ToUpperInvariant(), out f) ? f : new string[0]; }
}

sealed class AlmacenRcaFalso : IAlmacenRcaProblem
{
    public bool Hay = true;
    public Exception LanzaGuardar;
    public readonly Dictionary<string, string[]> Filas = new Dictionary<string, string[]>();   // codigo -> prefijo, estado, rca, motivo
    public readonly List<string> Escrituras = new List<string>();
    public bool Disponible() { return Hay; }
    public Dictionary<string, object> Leer(string codigo)
    {
        string[] f;
        return Filas.TryGetValue(codigo, out f) ? RcaLectura.Armar(codigo, f[0], f[1], f[2], f[3]) : null;
    }
    public bool Guardar(string codigo, CapturaRca rca, string usuario)
    {
        Escrituras.Add(codigo + "|" + rca.Valor + "|" + (rca.Explicacion ?? "NULL") + "|" + usuario);
        if (LanzaGuardar != null) throw LanzaGuardar;
        var f = Filas[codigo];
        var cambio = f[2] != rca.Valor || f[3] != rca.Explicacion;
        f[2] = rca.Valor; f[3] = rca.Explicacion;
        return cambio;
    }
}

sealed class RevisorRcaFalso : IRevisorSolicitudesIniciativa, IRevisorConRca
{
    public readonly List<string> Llamadas = new List<string>();
    public Exception LanzaRca;
    public bool Disponible() { return true; }
    public bool CreaIniciativa() { return true; }
    public DateTime Aprobar(int numero, string revisor, string comentario) { throw new NotSupportedException(); }
    public DateTime Rechazar(int numero, string revisor, string comentario) { throw new NotSupportedException(); }
    public AprobacionConIniciativa AprobarYCrear(int numero, string revisor, string comentario, PlanCrearAdmin plan)
    {
        return AprobarYCrear(numero, revisor, comentario, plan, null);
    }
    public AprobacionConIniciativa AprobarYCrear(int numero, string revisor, string comentario, PlanCrearAdmin plan, CapturaRca rca)
    {
        Llamadas.Add(numero + "|" + (rca == null ? "sin rca" : rca.Valor + "|" + (rca.Explicacion ?? "NULL")));
        if (rca != null && LanzaRca != null) throw LanzaRca;
        return new AprobacionConIniciativa { Codigo = "PRB 2026-000077", Nueva = true, RevisadoPor = revisor, FechaRevisionUtc = DateTime.UtcNow, RcaGuardado = rca != null };
    }
}

// Sin IRevisorConRca: como un revisor de antes de sql/66.
sealed class RevisorViejoFalso : IRevisorSolicitudesIniciativa
{
    public int Llamadas;
    public bool Disponible() { return true; }
    public bool CreaIniciativa() { return true; }
    public DateTime Aprobar(int numero, string revisor, string comentario) { throw new NotSupportedException(); }
    public DateTime Rechazar(int numero, string revisor, string comentario) { throw new NotSupportedException(); }
    public AprobacionConIniciativa AprobarYCrear(int numero, string revisor, string comentario, PlanCrearAdmin plan)
    {
        Llamadas++;
        return new AprobacionConIniciativa { Codigo = "PRB 2026-000078", Nueva = true, RevisadoPor = revisor, FechaRevisionUtc = DateTime.UtcNow };
    }
}

sealed class LectorRcaFalso : ILectorSolicitudesIniciativa
{
    public string Tipo = "PRB";
    public bool Disponible() { return true; }
    public LecturaSolicitudesIniciativa Listar(int maximo, string estado) { return new LecturaSolicitudesIniciativa(); }
    public Dictionary<string, object> Detalle(int numero)
    {
        return new Dictionary<string, object>
        {
            { "numero", numero }, { "numero_texto", new NumeroSolicitud(numero).ToString() }, { "estado", "ENVIADA" }, { "tipo", Tipo },
            { "titulo", "T" }, { "descripcion", "D" }, { "observaciones", "O" }, { "po", "PO" }, { "so", "SO" }, { "categoria", "/A/Cat 1" },
            { "pct", "12.5" }, { "volumetria", 2 }, { "director", "Dir 1" }, { "rca_extension", "PDF" }, { "solicitante_cuenta", @"SORIANA\otro" },
        };
    }
}

public static class ProblemRcaHttpSmoke
{
    const string ADM = @"SORIANA\t_adm", MOD = @"SORIANA\t_mod", VIEWER = @"SORIANA\t_nadie";
    static int fallos, pasados;

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado); var o = Convert.ToString(obtenido);
        var ok = e == o; if (ok) pasados++; else fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }
    static void CabeceraNavegador(HttpRequest req, string nombre, string valor)
    {
        var h = req.Headers;
        var t = typeof(NameObjectCollectionBase);
        var f = BindingFlags.NonPublic | BindingFlags.Instance;
        var ro = t.GetProperty("IsReadOnly", f);
        ro.SetValue(h, false, null);
        t.GetMethod("BaseSet", f, null, new[] { typeof(string), typeof(object) }, null)
         .Invoke(h, new object[] { nombre, new System.Collections.ArrayList { valor } });
        ro.SetValue(h, true, null);
    }
    static Dictionary<string, object> Correr(IHttpHandler h, string archivo, string metodo, string query, string cuenta, string[] campos, out int estado)
    {
        var sw = new StringWriter();
        var ctx = new HttpContext(new HttpRequest(archivo, "http://localhost/handlers/" + archivo, query ?? ""), new HttpResponse(sw));
        if (cuenta != null) ctx.User = new GenericPrincipal(new GenericIdentity(cuenta, cuenta.Length == 0 ? "" : "Negotiate"), new string[0]);
        HttpContext.Current = ctx;
        var req = ctx.Request;
        typeof(HttpRequest).GetField("_httpMethod", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(req, metodo);
        CabeceraNavegador(req, "Sec-Fetch-Site", "same-origin");
        if (campos != null)
        {
            var form = (NameValueCollection)Activator.CreateInstance(typeof(HttpRequest).Assembly.GetType("System.Web.HttpValueCollection"), true);
            for (var i = 0; i < campos.Length; i += 2) form.Add(campos[i], campos[i + 1]);
            typeof(HttpRequest).GetField("_form", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(req, form);
        }
        h.ProcessRequest(ctx);
        estado = ctx.Response.StatusCode;
        HttpContext.Current = null;
        try { return new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(sw.ToString()) ?? new Dictionary<string, object>(); }
        catch { return new Dictionary<string, object> { { "(crudo)", sw.ToString() } }; }
    }
    static object C(Dictionary<string, object> j, string k) { object v; return j.TryGetValue(k, out v) ? (v ?? "null") : "(falta)"; }
    static Dictionary<string, object> Rca(string metodo, string query, string cuenta, out int st, params string[] campos)
    {
        return Correr(new AdminIniciativasRca(), "admin_iniciativas_rca.ashx", metodo, query, cuenta, campos.Length == 0 ? null : campos, out st);
    }
    static Dictionary<string, object> Aprobar(string cuenta, out int st, params string[] campos)
    {
        return Correr(new AdminIniciativasSolicitudesNuevasRevision(), "admin_iniciativas_solicitudes_nuevas_revision.ashx", "POST", "accion=aprobar", cuenta, campos, out st);
    }
    static NameValueCollection Form(params string[] kv)
    {
        var f = new NameValueCollection();
        for (var i = 0; i < kv.Length; i += 2) f.Add(kv[i], kv[i + 1]);
        return f;
    }
    static string Falla(FallaRca f) { return f == null ? "ok" : f.EstadoHttp + "|" + f.Tipo; }

    public static int Main()
    {
        AccesoAdmin.FuenteRoles = new RolesRcaFalsos().Con(ADM, "ADM").Con(MOD, "MOD");
        var alm = new AlmacenRcaFalso();
        RcaProblem.Almacen = alm;
        alm.Filas["PRB 2026-000001"] = new[] { "PRB", "En Análisis", null, null };
        alm.Filas["PRB 2026-000002"] = new[] { "PRB", " cerrado ", "No", "viejo" };
        alm.Filas["PRB 2026-000003"] = new[] { "PRB", "En Monitoreo", "SI ", null };
        int st;
        Dictionary<string, object> j;

        // ---------------- R: admin_iniciativas_rca.ashx ----------------
        foreach (var c in new[] { new[] { "anonimo", "" }, new[] { "VIEWER", VIEWER }, new[] { "MOD", MOD } })
        {
            Rca("GET", "folio=PRB 2026-000001", c[1], out st);
            var g = st;
            Rca("POST", "", c[1], out st, "folio", "PRB 2026-000001", "rca_cuenta", "Si");
            Check("R1 " + c[0] + ": GET y POST 403, nada escrito", "403|403|0", g + "|" + st + "|" + alm.Escrituras.Count);
        }
        Rca("PUT", "", ADM, out st);
        Check("R2 otro metodo: 405", 405, st);
        j = Rca("GET", "", ADM, out st);
        Check("R3 sin folio: 400", "400|SinFolio", st + "|" + C(j, "tipo"));
        alm.Hay = false;
        j = Rca("GET", "folio=PRB 2026-000001", ADM, out st);
        Check("R4 sin sql/66: GET 200 disponible false", "200|False", st + "|" + C(j, "disponible"));
        j = Rca("POST", "", ADM, out st, "folio", "PRB 2026-000001", "rca_cuenta", "Si");
        Check("R5 sin sql/66: POST 501 sin escribir", "501|RcaNoDisponible|0", st + "|" + C(j, "tipo") + "|" + alm.Escrituras.Count);
        alm.Hay = true;
        j = Rca("GET", "folio=PRB 2099-000001", ADM, out st);
        Check("R6 inexistente: 404", "404|ProblemNoExiste", st + "|" + C(j, "tipo"));
        j = Rca("GET", "folio=PRB 2026-000001", ADM, out st);
        Check("R7 abierto con RCA NULL: editable, rca y valor null", "200|True|null|null|True",
              st + "|" + C(j, "disponible") + "|" + C(j, "rca") + "|" + C(j, "rca_valor") + "|" + C(j, "editable"));
        j = Rca("GET", "folio=PRB 2026-000002", ADM, out st);
        Check("R8 ' cerrado ': no editable, muestra lo guardado y por que", "200|False|True|No|viejo|True",
              st + "|" + C(j, "editable") + "|" + C(j, "cerrado") + "|" + C(j, "rca_valor") + "|" + C(j, "rca_explicacion") + "|" + (C(j, "motivo_no_editable") is string));
        j = Rca("GET", "folio=PRB 2026-000003", ADM, out st);
        Check("R9 'SI ' (grafia vieja) se lee como Si", "SI |Si", C(j, "rca") + "|" + C(j, "rca_valor"));
        j = Rca("POST", "", ADM, out st, "folio", "PRB 2026-000001");
        Check("R10 POST sin valor: 422 FaltaRca", "422|FaltaRca|0", st + "|" + C(j, "tipo") + "|" + alm.Escrituras.Count);
        j = Rca("POST", "", ADM, out st, "folio", "PRB 2026-000001", "rca_cuenta", "Tal vez");
        Check("R11 valor raro: 422 RcaInvalido", "422|RcaInvalido|0", st + "|" + C(j, "tipo") + "|" + alm.Escrituras.Count);
        j = Rca("POST", "", ADM, out st, "folio", "PRB 2026-000001", "rca_explicacion", "solo motivo");
        Check("R12 motivo sin valor: 422", "422|0", st + "|" + alm.Escrituras.Count);
        j = Rca("POST", "", ADM, out st, "folio", "PRB 2026-000001", "rca_cuenta", "No", "rca_explicacion", new string('x', 2001));
        Check("R13 motivo de 2001: 422 ExplicacionLarga", "422|ExplicacionLarga|0", st + "|" + C(j, "tipo") + "|" + alm.Escrituras.Count);
        j = Rca("POST", "", ADM, out st, "folio", "PRB 2026-000001", "rca_cuenta", "Sí", "rca_explicacion", "se tira");
        Check("R14 Si: guarda Si SIN motivo, firma ADM, relee", "200|True|True|PRB 2026-000001|Si|NULL|" + ADM + "|Si",
              st + "|" + C(j, "guardada") + "|" + C(j, "cambio") + "|" + alm.Escrituras[0] + "|" + C(j, "rca_valor"));
        j = Rca("POST", "", ADM, out st, "folio", "PRB 2026-000001", "rca_cuenta", "no", "rca_explicacion", "  Proveedor no lo mando  ");
        Check("R15 No con motivo (recortado)", "200|PRB 2026-000001|No|Proveedor no lo mando|" + ADM + "|Proveedor no lo mando",
              st + "|" + alm.Escrituras[1] + "|" + C(j, "rca_explicacion"));
        j = Rca("POST", "", ADM, out st, "folio", "PRB 2026-000001", "rca_cuenta", "No", "rca_explicacion", "   ");
        Check("R16 No sin motivo (blancos = sin motivo)", "200|PRB 2026-000001|No|NULL|" + ADM, st + "|" + alm.Escrituras[2]);
        alm.LanzaGuardar = new ErrorRca(51806, "Problem cerrado", null);
        j = Rca("POST", "", ADM, out st, "folio", "PRB 2026-000002", "rca_cuenta", "Si");
        Check("R17 la base dice Cerrado: 409 ProblemCerrado, guardada false", "409|ProblemCerrado|False", st + "|" + C(j, "tipo") + "|" + C(j, "guardada"));
        alm.LanzaGuardar = new ErrorRca(51805, "No es PRB", null);
        j = Rca("POST", "", ADM, out st, "folio", "PRB 2026-000002", "rca_cuenta", "Si");
        Check("R18 la base dice no PRB: 422 NoEsProblem", "422|NoEsProblem", st + "|" + C(j, "tipo"));
        alm.LanzaGuardar = new TimeoutException("se corto");
        j = Rca("POST", "", ADM, out st, "folio", "PRB 2026-000002", "rca_cuenta", "Si");
        Check("R19 error inesperado: 500, guardada null (no se sabe)", "500|EscrituraNoConfirmada|null", st + "|" + C(j, "tipo") + "|" + C(j, "guardada"));
        alm.LanzaGuardar = null;

        // ---------------- P: Leer / ParaAlta ----------------
        CapturaRca cap;
        Check("P1 PRB sin RCA con sql/66: 422 FaltaRca", "422|FaltaRca", Falla(RcaProblem.ParaAlta("PRB", null, true)));
        Check("P2 PRB sin RCA sin sql/66: como antes", "ok", Falla(RcaProblem.ParaAlta("PRB", null, false)));
        Check("P3 ADO sin RCA: ok", "ok", Falla(RcaProblem.ParaAlta("ADO", null, true)));
        Check("P4 ADO con RCA: 422 RcaNoAplica", "422|RcaNoAplica", Falla(RcaProblem.ParaAlta("ADO", new CapturaRca { Valor = "Si" }, true)));
        Check("P5 PRB con RCA sin sql/66: 501 (no se tira)", "501|RcaNoDisponible", Falla(RcaProblem.ParaAlta("PRB", new CapturaRca { Valor = "No" }, false)));
        Check("P6 'NO' + motivo: No con motivo", "ok|No|m", Falla(RcaProblem.Leer(Form("rca_cuenta", "NO", "rca_explicacion", " m "), out cap)) + "|" + cap.Valor + "|" + cap.Explicacion);
        Check("P7 sin nada: sin captura (el tipo decide)", "ok|True", Falla(RcaProblem.Leer(Form(), out cap)) + "|" + (cap == null));

        // ---------------- A: aprobar una Nueva solicitud ----------------
        var lector = new LectorRcaFalso();
        RegistroSolicitudesIniciativa.Lector = lector;
        var rev = new RevisorRcaFalso();
        RevisionSolicitudesIniciativa.Revisor = rev;
        RevisionSolicitudesIniciativa.ValidarAlta = p => new ResultadoGestionAdmin { Accion = "crear", CatalogoRevisado = true };
        j = Aprobar(MOD, out st, "numero", "5", "estado", "", "rca_cuenta", "Si");
        Check("A0 MOD: 403 sin llamar al revisor", "403|0", st + "|" + rev.Llamadas.Count);
        j = Aprobar(ADM, out st, "numero", "5", "estado", "");
        Check("A1 PRB sin RCA (sql/66): 422 FaltaRca, no aprobada, revisor sin llamar", "422|FaltaRca|False|0",
              st + "|" + C(j, "tipo") + "|" + C(j, "aprobada") + "|" + rev.Llamadas.Count);
        j = Aprobar(ADM, out st, "numero", "5", "estado", "", "rca_cuenta", "Si", "rca_explicacion", "se tira");
        Check("A2 Si: al revisor sin motivo; rca_guardado", "200|5|Si|NULL|True", st + "|" + rev.Llamadas[0] + "|" + C(j, "rca_guardado"));
        j = Aprobar(ADM, out st, "numero", "5", "estado", "", "rca_cuenta", "No", "rca_explicacion", "Sin RCA del proveedor");
        Check("A3 No con motivo", "200|5|No|Sin RCA del proveedor", st + "|" + rev.Llamadas[1]);
        j = Aprobar(ADM, out st, "numero", "5", "estado", "", "rca_cuenta", "No");
        Check("A4 No sin motivo", "200|5|No|NULL", st + "|" + rev.Llamadas[2]);
        rev.LanzaRca = new ErrorRca(51805, "No es PRB", null);
        j = Aprobar(ADM, out st, "numero", "5", "estado", "", "rca_cuenta", "Si");
        Check("A5 la base rechaza el RCA: 422 aprobada false (nada se creo)", "422|NoEsProblem|False", st + "|" + C(j, "tipo") + "|" + C(j, "aprobada"));
        rev.LanzaRca = null;
        lector.Tipo = "ADO";
        var antes = rev.Llamadas.Count;
        j = Aprobar(ADM, out st, "numero", "6", "estado", "", "rca_cuenta", "Si");
        Check("A6 ADO con RCA: 422 RcaNoAplica sin llamar", "422|RcaNoAplica|0", st + "|" + C(j, "tipo") + "|" + (rev.Llamadas.Count - antes));
        j = Aprobar(ADM, out st, "numero", "6", "estado", "");
        Check("A7 ADO sin RCA: aprueba como antes", "200|6|sin rca", st + "|" + rev.Llamadas[rev.Llamadas.Count - 1]);
        lector.Tipo = "PRB";
        var viejo = new RevisorViejoFalso();
        RevisionSolicitudesIniciativa.Revisor = viejo;
        j = Aprobar(ADM, out st, "numero", "7", "estado", "", "rca_cuenta", "Si");
        Check("A8 revisor sin IRevisorConRca: 501, nada aprobado", "501|RcaNoDisponible|0", st + "|" + C(j, "tipo") + "|" + viejo.Llamadas);
        alm.Hay = false;
        RevisionSolicitudesIniciativa.Revisor = rev;
        j = Aprobar(ADM, out st, "numero", "8", "estado", "");
        Check("A9 sin sql/66: PRB sin RCA aprueba como antes", "200|8|sin rca|False", st + "|" + rev.Llamadas[rev.Llamadas.Count - 1] + "|" + C(j, "rca_guardado"));

        Console.WriteLine();
        Console.WriteLine(pasados + " PASS, " + fallos + " FAIL");
        return fallos == 0 ? 0 : 1;
    }
}
