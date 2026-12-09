// Prueba offline (sin IIS ni SQL Server) de App_Code/IncidentesHistorico.cs:
//
//   V  periodo: obligatorio, dias incluidos -> hasta exclusivo, 400 / 401
//      dias, texto recortado y tope de 100.
//   F  filas: fechas sin "Z" ni conversion, time como hh:mm:ss, bit, nulos.
//   T  tapado: contraseñas sembradas en el texto del Excel no llegan al JSON;
//      tiempo agotado = null + SinRevisar; otro error = 500 sin datos;
//      textos enormes se recortan despues de tapar y se avisa.
//   B  bitacora (BitacoraIM, Observaciones): solo con verBitacora; con la
//      base en sql/52 (campos en el registro) o en sql/57 (tercer resultado);
//      si el sitio o la base dicen que no, no sale.
//   G  pagina: falta = 1; 0, negativos, basura y > MaxPagina = 400.
//   K  KPIs en vivo = capturados + Excel (ConExcel); sin sql/58, intactos.
//
// Compilar y correr desde la raiz del repo (Git Bash: MSYS_NO_PATHCONV=1):
//   csc /nologo /target:library /out:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll App_Code\*.cs
//   csc /nologo /out:IncidentesHistoricoSmoke.exe /r:adm.dll /r:System.dll /r:System.Data.dll /r:System.Web.dll ^
//       /r:System.Web.Extensions.dll tools\tests\IncidentesHistoricoSmoke.cs
//   IncidentesHistoricoSmoke.exe
using System;
using System.Collections.Generic;
using System.Linq;
using System.Data;
using System.IO;
using System.Security.Principal;
using System.Text.RegularExpressions;
using System.Web;
using System.Web.Script.Serialization;

public static class IncidentesHistoricoSmoke
{
    static int fallos, pasados;

    static void Filtros()
    {
        Check("FV valores: sin espacios, vacios ni repetidos (sin mayusculas)", "Resuelto|POS",
              string.Join("|", IncidentesHistorico.Valores(new[] { " Resuelto ", "", null, "resuelto", "POS" }, "x")));
        Check("FV sin valores = lista vacia", 0, IncidentesHistorico.Valores(null, "x").Count);
        foreach (var malo in new[] { new[] { new string('a', 201) }, Enumerable.Range(1, 201).Select(i => "v" + i).ToArray() })
        {
            string estado;
            try { IncidentesHistorico.Valores(malo, "x"); estado = "200"; } catch (IncidentesError ex) { estado = ex.Estado.ToString(); }
            Check("FV " + (malo.Length > 1 ? "201 valores" : "valor de 201") + " = 400", "400", estado);
        }
        var sets = new List<List<Dictionary<string, object>>> { new List<Dictionary<string, object>>(), new List<Dictionary<string, object>>() };
        Check("FV dos resultados (base sin sql/60) = opciones null", true, IncidentesHistorico.ArmarLista(sets)["opciones"] == null);
        sets.Add(new List<Dictionary<string, object>> {
            new Dictionary<string, object> { { "Campo", "ESTADO" }, { "Valor", "Resuelto" }, { "N", 4 } },
            new Dictionary<string, object> { { "Campo", "APLICACION" }, { "Valor", "POS" }, { "N", 2 } },
            new Dictionary<string, object> { { "Campo", "OTRO" }, { "Valor", "x" }, { "N", 1 } } });
        var op = (Dictionary<string, object>)IncidentesHistorico.ArmarLista(sets)["opciones"];
        Check("FV opciones por campo; campo desconocido se ignora", "1/0/1/4",
              ((System.Collections.ICollection)op["estado"]).Count + "/" + ((System.Collections.ICollection)op["tipo"]).Count + "/" +
              ((System.Collections.ICollection)op["aplicacion"]).Count + "/" + ((List<Dictionary<string, object>>)op["estado"])[0]["N"]);
    }

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado);
        var o = Convert.ToString(obtenido);
        var ok = e == o;
        if (ok) pasados++; else fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    public static int Main()
    {
        Filtros();
        // ---- V periodo
        var p = IncidentesHistorico.Periodo(" 2026-01-01 ", "2026-01-31", "  Tienda 12 ");
        Check("V hasta incluido -> exclusivo el dia siguiente", "2026-01-01/2026-02-01/Tienda 12",
              p.Desde.ToString("yyyy-MM-dd") + "/" + p.HastaExclusivo.ToString("yyyy-MM-dd") + "/" + p.Texto);
        Check("V un solo dia vale", "2026-03-11", IncidentesHistorico.Periodo("2026-03-10", "2026-03-10", null).HastaExclusivo.ToString("yyyy-MM-dd"));
        Check("V texto en blanco = sin filtro", "null", IncidentesHistorico.Periodo("2026-01-01", "2026-01-02", "   ").Texto ?? "null");
        // 2025-02-25 .. 2026-03-31 incluidos = 400 dias (DATEDIFF hasta 2026-04-01).
        Check("V 400 dias pasa", 200, Estado(() => IncidentesHistorico.Periodo("2025-02-25", "2026-03-31", null)));
        Check("V 401 dias = 400", 400, Estado(() => IncidentesHistorico.Periodo("2025-02-24", "2026-03-31", null)));
        Check("V texto de 100 pasa", 200, Estado(() => IncidentesHistorico.Periodo("2026-01-01", "2026-01-02", new string('a', 100))));
        Check("V texto de 100 con espacios alrededor pasa", 200, Estado(() => IncidentesHistorico.Periodo("2026-01-01", "2026-01-02", "  " + new string('a', 100) + "  ")));
        Check("V texto de 101 = 400", 400, Estado(() => IncidentesHistorico.Periodo("2026-01-01", "2026-01-02", new string('a', 101))));
        foreach (var malo in new[] { new[] { null, "2026-01-01" }, new[] { "2026-01-01", null }, new[] { "", "" }, new[] { "01/01/2026", "2026-01-02" },
                                     new[] { "2026-01-01", "2026-13-01" }, new[] { "2026-02-01", "2026-01-31" }, new[] { "2026-01-01", "9999-12-31" },
                                     new[] { "2026-01-01T00:00", "2026-01-02" } })
            Check("V periodo (" + malo[0] + "|" + malo[1] + ") = 400", 400, Estado(() => IncidentesHistorico.Periodo(malo[0], malo[1], null)));

        // ---- F filas
        var t = new DataTable();
        t.Columns.Add("FechaInicio", typeof(DateTime));
        t.Columns.Add("HoraIncidente", typeof(TimeSpan));
        t.Columns.Add("RespaldoFallo", typeof(bool));
        t.Columns.Add("DuracionMin", typeof(int));
        t.Columns.Add("Tienda", typeof(string));
        t.Rows.Add(new DateTime(2026, 3, 10, 23, 5, 9, DateTimeKind.Unspecified), new TimeSpan(7, 4, 0), true, 30, "T1");
        t.Rows.Add(DBNull.Value, DBNull.Value, DBNull.Value, DBNull.Value, DBNull.Value);
        Dictionary<string, object> f1, f2;
        using (var r = t.CreateDataReader())
        {
            r.Read(); f1 = IncidentesHistorico.Fila(r);
            r.Read(); f2 = IncidentesHistorico.Fila(r);
        }
        Check("F fecha tal cual, sin Z", "2026-03-10T23:05:09", f1["FechaInicio"]);
        Check("F fecha marcada UTC tampoco se convierte", "2026-03-10T23:05:09", IncidentesHistorico.Valor(new DateTime(2026, 3, 10, 23, 5, 9, DateTimeKind.Utc)));
        Check("F hora time(0)", "07:04:00", f1["HoraIncidente"]);
        Check("F bit y entero", "True/30", f1["RespaldoFallo"] + "/" + f1["DuracionMin"]);
        Check("F nulos", "5", Nulos(f2));
        Check("F JSON sin Z", true, Json(f1).Contains("\"FechaInicio\":\"2026-03-10T23:05:09\""));

        // ---- T tapado
        var secretos = new[] { "Abc123", "Q9w8e7", "Zz#1", "P4ss", "S3cr3t", "M0tivo9", "Llave77" };
        var registro = Fila("IncidenteId", 1, "Descripcion", "Se cayo el POS; contraseña: Abc123",
                            "Solucion", "Se reinicio. password=Q9w8e7", "Observaciones", "clave Zz#1 del switch",
                            "BitacoraIM", "pwd: P4ss", "CausaIM", "secreto: S3cr3t", "OrigenDetalle", "clave temporal: Llave77",
                            "FechaInicio", "2026-03-10T10:00:00", "TicketsRelacionados", "S2L-1, S2L-2");
        var ticket = Fila("CodigoTicket", "S2L-1", "Motivo", "contraseña M0tivo9", "SinContacto", false);
        var detalle = IncidentesHistorico.ArmarDetalle(Sets(new[] { registro }, new[] { ticket }), true);
        var json = Json(detalle);
        foreach (var s in secretos) Check("T " + s + " no llega al JSON", false, json.Contains(s));
        Check("T la etiqueta se conserva", true, json.Contains("contraseña: ****"));
        Check("T texto sin contraseña intacto", "S2L-1, S2L-2", Registro(detalle)["TicketsRelacionados"]);
        Check("T todo revisado: sin SinRevisar", false, Registro(detalle).ContainsKey("SinRevisar"));

        var lista = IncidentesHistorico.ArmarLista(Sets(new[] { Fila("IncidenteId", 5, "Tienda", "Tienda 1 clave: 9x9x"), Fila("IncidenteId", 6, "Tienda", null) },
                                                        new[] { Fila("Total", 2, "Maximo", 500, "SinFecha", 0) }));
        Check("T la lista tambien se tapa", false, Json(lista).Contains("9x9x"));
        Check("T la lista conserva el resumen", "2", ((Dictionary<string, object>)lista["resumen"])["Total"]);

        // Tiempo agotado: el campo sale null y nombrado, nunca con el original.
        IncidentesHistorico.Tapar = delegate (IDictionary<string, object> fila)
        {
            var r = OcultarClaves.Proteger(fila);
            if (fila.ContainsKey("Descripcion")) { fila["Descripcion"] = null; r.Add("Descripcion"); }
            return r;
        };
        detalle = IncidentesHistorico.ArmarDetalle(Sets(new[] { Fila("IncidenteId", 1, "Descripcion", "contraseña: Abc123", "Solucion", "ok") }, new Dictionary<string, object>[0]), false);
        Check("T no revisado = null", "null", Registro(detalle)["Descripcion"] ?? "null");
        Check("T no revisado = nombrado", "Descripcion", string.Join(",", (List<string>)Registro(detalle)["SinRevisar"]));
        Check("T no revisado: el original no esta en el JSON", false, Json(detalle).Contains("Abc123"));

        // Cualquier otro error del tapado: 500 sin datos.
        IncidentesHistorico.Tapar = delegate (IDictionary<string, object> fila) { throw new InvalidOperationException("fallo del motor"); };
        string cuerpo;
        var estado = Responder(() => IncidentesHistorico.ArmarDetalle(Sets(new[] { Fila("Descripcion", "contraseña: Abc123") }, new Dictionary<string, object>[0]), false), out cuerpo);
        Check("T error del tapado = 500", 500, estado);
        Check("T error del tapado: sin datos ni el texto", false, cuerpo.Contains("Abc123") || cuerpo.Contains("Descripcion") || cuerpo.Contains("fallo del motor"));
        IncidentesHistorico.Tapar = OcultarClaves.Proteger;

        // Recorte: despues de tapar (la contraseña al final del texto no se
        // salva por quedar fuera del corte, ni una al inicio por el corte).
        var largo = "contraseña: Abc123 " + new string('x', IncidentesHistorico.MaxTextoCampo + 10);
        detalle = IncidentesHistorico.ArmarDetalle(Sets(new[] { Fila("Descripcion", largo, "Solucion", "corto") }, new Dictionary<string, object>[0]), false);
        Check("T recorte al tope", IncidentesHistorico.MaxTextoCampo, ((string)Registro(detalle)["Descripcion"]).Length);
        Check("T recorte nombrado", "Descripcion", string.Join(",", (List<string>)Registro(detalle)["Recortados"]));
        Check("T recorte despues de tapar", true, ((string)Registro(detalle)["Descripcion"]).StartsWith("contraseña: ****"));
        var tres = new string('<', IncidentesHistorico.MaxTextoCampo);
        detalle = IncidentesHistorico.ArmarDetalle(Sets(new[] { Fila("Descripcion", tres, "Solucion", tres, "Observaciones", tres) }, new Dictionary<string, object>[0]), true);
        Check("T tres campos al tope, todo escapado: cabe en el JSON por omision", 200, Responder(() => detalle, out cuerpo));

        Check("T detalle vacio = 404", 404, Estado(() => IncidentesHistorico.ArmarDetalle(Sets(new Dictionary<string, object>[0], new Dictionary<string, object>[0]), false)));

        // ---- B bitacora
        Func<Dictionary<string, object>> conCampos = () => Fila("IncidenteId", 1, "Solucion", "ok", "BitacoraIM", "Revisar", "Observaciones", "NotaPrivada clave: Kk11");
        var privado = Fila("BitacoraIM", "Aplica", "Observaciones", "Otra nota; password=Pp22");
        detalle = IncidentesHistorico.ArmarDetalle(Sets(new[] { conCampos() }, new Dictionary<string, object>[0]), false);
        json = Json(detalle);
        Check("B base en sql/52, no equipo: el sitio quita los dos campos", false, json.Contains("BitacoraIM") || json.Contains("Observaciones") || json.Contains("NotaPrivada"));
        Check("B ... bitacora = false y el resto sigue", true, json.Contains("\"bitacora\":false") && json.Contains("\"Solucion\":\"ok\""));
        detalle = IncidentesHistorico.ArmarDetalle(Sets(new[] { conCampos() }, new Dictionary<string, object>[0]), true);
        json = Json(detalle);
        Check("B base en sql/52, equipo: los dos campos, tapados", true, json.Contains("\"BitacoraIM\":\"Revisar\"") && json.Contains("NotaPrivada clave: ****") && !json.Contains("Kk11") && json.Contains("\"bitacora\":true"));
        detalle = IncidentesHistorico.ArmarDetalle(Sets(new[] { Fila("IncidenteId", 1, "Solucion", "ok") }, new Dictionary<string, object>[0], new[] { privado }), true);
        json = Json(detalle);
        Check("B sql/57, equipo: el tercer resultado entra al registro, tapado", true, json.Contains("\"BitacoraIM\":\"Aplica\"") && json.Contains("password=****") && !json.Contains("Pp22") && json.Contains("\"bitacora\":true"));
        detalle = IncidentesHistorico.ArmarDetalle(Sets(new[] { Fila("IncidenteId", 1, "Solucion", "ok") }, new Dictionary<string, object>[0], new[] { Fila("BitacoraIM", "Aplica", "Observaciones", "Otra nota") }), false);
        json = Json(detalle);
        Check("B sql/57 manda la bitacora pero el sitio dice que no: no sale", false, json.Contains("Aplica") || json.Contains("Otra nota"));
        detalle = IncidentesHistorico.ArmarDetalle(Sets(new[] { Fila("IncidenteId", 1, "Solucion", "ok") }, new Dictionary<string, object>[0]), true);
        json = Json(detalle);
        Check("B sql/57 dice que no (sin tercer resultado) y el sitio que si: bitacora = false", true, json.Contains("\"bitacora\":false") && !json.Contains("BitacoraIM"));

        // ---- G pagina
        Check("G pagina falta = 1", "1/1/1", IncidentesHistorico.Pagina(null) + "/" + IncidentesHistorico.Pagina("") + "/" + IncidentesHistorico.Pagina("  "));
        Check("G pagina valida", "3/" + IncidentesHistorico.MaxPagina, IncidentesHistorico.Pagina(" 3 ") + "/" + IncidentesHistorico.Pagina(IncidentesHistorico.MaxPagina.ToString()));
        foreach (var mala in new[] { "0", "-1", "x", "1.5", "+2", "1e2", "2147483648", (IncidentesHistorico.MaxPagina + 1).ToString() })
            Check("G pagina '" + mala + "' = 400", 400, Estado(() => IncidentesHistorico.Pagina(mala)));
        Check("G tamaño fijo 100", 100, IncidentesHistorico.PorPagina);

        // ---- K indicadores
        var vivo = Fila("Total", 3, "Activos", 2, "Criticos", 1, "Altos", 0, "Resueltos7", 1);
        var excel = Fila("Activos", 3, "Criticos", 0, "Altos", 2, "Resueltos7", 9, "Resueltos30", 40, "ResolucionMin", 125.5m);
        var k = IncidentesHistorico.ConExcel(vivo, excel);
        Check("K suma capturados + Excel", "5/1/2/10", k["Activos"] + "/" + k["Criticos"] + "/" + k["Altos"] + "/" + k["Resueltos7"]);
        Check("K resolucion y su base: solo del Excel", "125.5/40", Convert.ToString(k["ResolucionMin"], System.Globalization.CultureInfo.InvariantCulture) + "/" + k["Resueltos30"]);
        Check("K Total (de la lista) y los origenes aparte", true, (int)k["Total"] == 3 && k["Capturados"] == vivo && k["Excel"] == excel && (int)vivo["Activos"] == 2);
        k = IncidentesHistorico.ConExcel(vivo, null);
        Check("K sin sql/58: conteos de los capturados, Excel null, sin resolucion", "2/1/0/1/True/False",
              k["Activos"] + "/" + k["Criticos"] + "/" + k["Altos"] + "/" + k["Resueltos7"] + "/" + (k["Excel"] == null) + "/" + k.ContainsKey("ResolucionMin"));
        k = IncidentesHistorico.ConExcel(null, Fila("Activos", 1, "ResolucionMin", null));
        Check("K sin resumen en vivo ni promedio: no truena", "1/0/0/0/True", k["Activos"] + "/" + k["Criticos"] + "/" + k["Altos"] + "/" + k["Resueltos7"] + "/" + (k["ResolucionMin"] == null));

        Console.WriteLine(fallos == 0 ? "OK " + pasados : fallos + " FALLOS de " + (fallos + pasados));
        return fallos == 0 ? 0 : 1;
    }

    // ------------------------------------------------------------- ayudas
    static Dictionary<string, object> Fila(params object[] pares)
    {
        var d = new Dictionary<string, object>();
        for (var i = 0; i < pares.Length; i += 2) d[(string)pares[i]] = pares[i + 1];
        return d;
    }
    static List<List<Dictionary<string, object>>> Sets(params Dictionary<string, object>[][] conjuntos)
    {
        var s = new List<List<Dictionary<string, object>>>();
        foreach (var c in conjuntos) s.Add(new List<Dictionary<string, object>>(c));
        return s;
    }
    static Dictionary<string, object> Registro(Dictionary<string, object> d) { return (Dictionary<string, object>)d["registro"]; }
    static int Nulos(Dictionary<string, object> f) { var n = 0; foreach (var v in f.Values) if (v == null) n++; return n; }
    static string Json(object o) { return Regex.Unescape(new JavaScriptSerializer().Serialize(o)); }

    static int Estado(Action a)
    {
        try { a(); return 200; }
        catch (IncidentesError ex) { return ex.Estado; }
    }

    static int Responder(Func<object> trabajo, out string cuerpo)
    {
        var sw = new StringWriter();
        var ctx = new HttpContext(new HttpRequest("x", "http://localhost/handlers/x.ashx", ""), new HttpResponse(sw));
        ctx.User = new GenericPrincipal(new GenericIdentity("SORIANA\\lector", "Negotiate"), new string[0]);
        HttpContext.Current = ctx;
        IncidentesHttp.Responder(ctx, "prueba", trabajo);
        cuerpo = sw.ToString();
        HttpContext.Current = null;
        return ctx.Response.StatusCode;
    }
}
