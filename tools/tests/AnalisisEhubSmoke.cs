// tools/tests/AnalisisEhubSmoke.cs - prueba de humo, sin base, de
// analisis.ashx?accion=ehub (App_Code/AnalisisQueries.cs): lo que sale del
// servidor. Datos inventados.
//
// NO forma parte del sitio: IIS no lo compila ni lo ejecuta nunca.
// usp_Analisis_Ehub (106/109) no esta en este repositorio: no se prueba.
//
// Compilar y correr como AnalisisModoAutonomoHandlerSmoke.cs (sin .config,
// para que falte la cadena a proposito).
using System;
using System.Collections.Generic;
using System.IO;
using System.Web;
using System.Web.Script.Serialization;

public static class AnalisisEhubSmoke
{
    static int fallas = 0;

    static void Ver(bool ok, string que, string detalle = "")
    {
        Console.WriteLine((ok ? "   PASS  " : "   FAIL  ") + que + (ok || detalle == "" ? "" : ": " + detalle));
        if (!ok) fallas++;
    }

    static Dictionary<string, object> Bloque(string[] columnas, params object[][] filas)
    {
        return new Dictionary<string, object> { { "columnas", new List<string>(columnas) }, { "filas", new List<object[]>(filas) } };
    }

    static readonly string[] COLUMNAS = { "Clave", "Clase", "Tema", "Nivel2", "Nivel3", "Lado", "LadoDe", "QuePaso", "Sla", "Rca",
                                          "Capturado", "PosibleDobleDe", "Indicio" };

    static object[] Evento(string clave, string tema, string nivel2, string nivel3, string lado, string ladoDe,
                           string capturado = "False", string dobleDe = null)
    {
        return new object[] { clave, "Falla", tema, nivel2, nivel3, lado, ladoDe, "TEXTO-" + clave, "NO_CUMPLIO", "SOLICITADO",
                              capturado, dobleDe, "INDICIO-SECRETO" };
    }

    static Dictionary<string, object> Publico(params object[][] eventos)
    {
        return AnalisisQueries.EhubPublico(new Dictionary<string, object>
        {
            { "parametros", Bloque(new[] { "Clave", "Valor" }, new object[] { "UltimoCalculo", "2026-12-22 05:00" }, new object[] { "Interno", "x" }) },
            { "eventos", Bloque(COLUMNAS, eventos) },
            { "problems", Bloque(new[] { "Codigo" }, new object[] { "PRB-1" }) },
        });
    }

    static string Campo(Dictionary<string, object> publico, int fila, string columna)
    {
        var b = (Dictionary<string, object>)publico["eventos"];
        int i = ((List<string>)b["columnas"]).IndexOf(columna);
        return i < 0 ? "(no viaja)" : (string)((List<object[]>)b["filas"])[fila][i] ?? "null";
    }

    static string Campos(Dictionary<string, object> p, int fila, params string[] columnas)
    {
        var s = new List<string>();
        foreach (var c in columnas) s.Add(Campo(p, fila, c));
        return string.Join("|", s.ToArray());
    }

    static void Igual(string que, string esperado, string obtenido)
    {
        Ver(esperado == obtenido, que, "esperado " + esperado + ", obtenido " + obtenido);
    }

    static string Pedir(string metodo, string consulta, out int estado)
    {
        var salida = new StringWriter();
        var req = new HttpRequest("analisis.ashx", "http://localhost/handlers/analisis.ashx", consulta);
        var resp = new HttpResponse(salida);
        if (metodo != "GET")
            foreach (var nombre in new[] { "_httpMethod", "http_method" })
            {
                var campo = typeof(HttpRequest).GetField(nombre,
                    System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Instance);
                if (campo != null) campo.SetValue(req, metodo);
            }
        new AnalisisHandler().ProcessRequest(new HttpContext(req, resp));
        estado = resp.StatusCode;
        return salida.ToString();
    }

    static string Tipo(string cuerpo)
    {
        try { return (string)new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(cuerpo)["tipo"]; }
        catch (Exception) { return "(sin JSON)"; }
    }

    public static int Main(string[] args)
    {
        string[] ver = { "Causa", "Detalle", "Lado", "LadoDe", "QuePaso", "Sla", "Rca" };
        string tapado = "Por confirmar|null|Sin confirmar|null|null|null|null";

        Console.WriteLine("A) sin atribucion capturada, el lado no sale");
        var p = Publico(Evento("a", "PROV", "Banco o proveedor", "Banco X", "Proveedor", "Lectura"),
                        Evento("b", "", "Sin detalle", null, "Soriana", "Lectura"),
                        Evento("c", "NUEVO", "Tema nuevo", "n3", "Proveedor", "Lectura"),
                        Evento("d", "F5", "Balanceador F5", "Nodo", "Soriana", "Lectura"),
                        Evento("e", "CAM", "Cambio de Soriana", "Otro cambio de Soriana", "Soriana", "Lectura"));
        Igual("banco o proveedor: por confirmar", tapado, Campos(p, 0, ver));
        Igual("sin detalle sale identico al proveedor", tapado, Campos(p, 1, ver));
        Igual("un tema desconocido: por confirmar", tapado, Campos(p, 2, ver));
        Igual("causa tecnica: se ve, sin lado, SLA ni RCA", "Balanceador F5|Nodo|Sin confirmar|null|null|null|null", Campos(p, 3, ver));
        Igual("un cambio no nombra a Soriana", "Cambio o mantenimiento|Otro cambio", Campos(p, 4, "Causa", "Detalle"));
        string json = new JavaScriptSerializer().Serialize(p);
        Ver(json.IndexOf("INDICIO", StringComparison.Ordinal) < 0 && json.IndexOf("TEXTO-", StringComparison.Ordinal) < 0
            && json.IndexOf("Banco X", StringComparison.Ordinal) < 0 && json.IndexOf("Soriana", StringComparison.Ordinal) < 0,
            "nada de eso aparece en el JSON", json);
        Igual("Tema e Indicio no viajan", "(no viaja)|(no viaja)", Campos(p, 0, "Tema", "Indicio"));
        Ver(json.Contains("UltimoCalculo") && !json.Contains("Interno"), "solo los parametros conocidos");
        Ver(json.Contains("PRB-1"), "los Problems viajan");

        Console.WriteLine("B) con atribucion capturada");
        p = Publico(Evento("a", "PROV", "Banco o proveedor", "Banco X", "Proveedor", "Confirmada", "True"),
                    Evento("b", "PROV", "Banco o proveedor", "Banco X", "Soriana", "Capturada", "True", "a"));
        Igual("proveedor confirmado: todo", "Banco o proveedor|Banco X|Proveedor|Confirmada|TEXTO-a|NO_CUMPLIO|SOLICITADO|1|0",
              Campos(p, 0, "Causa", "Detalle", "Lado", "LadoDe", "QuePaso", "Sla", "Rca", "Capturado", "Doble"));
        Igual("si fue Soriana, la causa proveedor no se muestra", "Por confirmar|null|Soriana|Capturada|1",
              Campos(p, 1, "Causa", "Detalle", "Lado", "LadoDe", "Doble"));

        Console.WriteLine("C) el servicio debe estar activo");
        var fila = new Dictionary<string, object> { { "Servicio", "ehub" } };
        var lista = new List<Dictionary<string, object>> { fila };
        Ver(AnalisisQueries.EnLista(lista, "ehub") && !AnalisisQueries.ModoAutonomoEnLista(lista) && !AnalisisQueries.EnLista(null, "ehub"), "EnLista");

        Console.WriteLine("D) el handler, sin base");
        int estado;
        string c = Pedir("GET", "accion=ehub&desde=2026-13-01", out estado);
        Igual("fecha mal escrita", "400 SolicitudInvalida", estado + " " + Tipo(c));
        c = Pedir("GET", "accion=ehub&desde=2025-01-01&hasta=2026-06-01", out estado);
        Igual("mas de 400 dias", "400 SolicitudInvalida", estado + " " + Tipo(c));
        c = Pedir("POST", "accion=ehub", out estado);
        Igual("POST", "405 MetodoNoPermitido", estado + " " + Tipo(c));
        c = Pedir("GET", "accion=ehub&desde=2026-01-01&hasta=2026-01-31", out estado);
        Ver(estado == 500 && Tipo(c) != "(sin JSON)" && c.IndexOf(" at ", StringComparison.Ordinal) < 0 && !c.Contains("bloques"),
            "sin cadena de conexion = 500 con JSON, sin traza", estado + " " + c);

        Console.WriteLine(fallas == 0 ? "TODO PASA" : fallas + " FALLA(S)");
        return fallas == 0 ? 0 : 1;
    }
}
