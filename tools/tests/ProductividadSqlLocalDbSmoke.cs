// Prueba de sql/67 y sql/68 (modulo Productividad) contra una base DESECHABLE
// de SQL Server LocalDB (GestionAdminPrueba_Prod<n>, exenta de aprobacion; se
// borra al final). Nunca toca la VM, QA ni Tickets_Proactivanet.
//
// Las fuentes (tickets, llamadas, QA, problemas) tienen la forma de QA:
// tools/tests/fixtures/productividad_fuentes_qa.sql, generado del esquema
// exportado. crit.Incidente.IncidenteId es IDENTITY como en QA (la leccion
// de sql/64). Los datos: tools/tests/fixtures/productividad_datos.sql; los
// valores esperados de abajo salen de ellos, a mano.
//
//   M   migraciones 51-64, 67, 68; cada una dos veces se niega; 67R se niega
//       con 68 aplicada; 68R + 68 vuelven.
//   K   KPIs en vivo como ADMIN: utilizacion, SLA, reabiertos, QA, FLR,
//       contencion, abandono, equipo, coaching, auditorias, perfil, IM por
//       fuente, problemas; calidad PARCIAL / SIN_DATOS donde corresponde.
//   V   quien ve a quien: agente solo a si mismo; supervisor a su equipo y
//       solo en sus fechas; otro supervisor a nadie; gerencia a todos sin
//       comentarios; restringidos y registros de supervisor no existen aqui.
//   P   permisos: la cuenta del sitio no lee prod ni llama al calculo.
//   A   registro: reglas de fecha, bloques, rol, evidencia, reintento,
//       traslape, anulacion, inmutabilidad (triggers).
//   R   padron: alias que se cruzan, pasado que no se reescribe, solo ADMIN.
//   C   cierre: corrida oficial, reemplazo, resultados inmutables, consulta.
//   U   auditoria: muestra reproducible, nadie se audita.
//   H   handlers: interruptor (404), sin rol (403 salvo sesion), metodo,
//       mismo origen, sesion y KPIs por HTTP; JSON de entrada.
//
// Compilar (C# 5) y correr con cwd = raiz del repo (Git Bash: MSYS_NO_PATHCONV=1):
//   csc /nologo /target:library /out:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll App_Code\*.cs
//   (los .ashx productividad_* sin su primera linea: h_sesion.cs, h_kpis.cs, h_registro.cs, h_admin.cs)
//   csc /nologo /out:ProductividadSqlLocalDbSmoke.exe /r:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll tools\tests\ProductividadSqlLocalDbSmoke.cs h_*.cs
//   ProductividadSqlLocalDbSmoke.exe
using System;
using System.Collections;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Principal;
using System.Text.RegularExpressions;
using System.Web;

public static class ProductividadSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    const string Adm = @"SORIANA\T_ADM", Sup = @"SORIANA\T_SUP", Sup2 = @"SORIANA\T_SUP2", Ag1 = @"SORIANA\T_AG1",
                 Ag2 = @"SORIANA\T_AG2", Im = @"SORIANA\T_IM", Prb = @"SORIANA\T_PRB", Ger = @"SORIANA\T_GER", Nadie = @"SORIANA\T_NADIE";

    static string Base;
    static int fallos = 0, pasados = 0;
    static DateTime Mes, FinMes, Hoy;

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado, CultureInfo.InvariantCulture);
        var o = Convert.ToString(obtenido, CultureInfo.InvariantCulture);
        var ok = e == o; if (ok) pasados++; else fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    // ---------------------------------------------------------------- base
    static SqlConnection Abrir(string db)
    {
        var cn = new SqlConnection(Servidor + "Database=" + db + ";Pooling=false;");
        cn.Open();
        return cn;
    }
    static void Exec(SqlConnection cn, string sql) { using (var c = new SqlCommand(sql, cn) { CommandTimeout = 300 }) c.ExecuteNonQuery(); }
    static void Exec(string db, string sql) { using (var cn = Abrir(db)) Exec(cn, sql); }
    static string Uno(string sql)
    {
        using (var cn = Abrir(Base)) using (var c = new SqlCommand(sql, cn) { CommandTimeout = 120 })
        {
            var v = c.ExecuteScalar();
            return v == null || v == DBNull.Value ? "NULL" : Convert.ToString(v, CultureInfo.InvariantCulture);
        }
    }
    static string ComoDbo(string sql)
    {
        try { Exec(Base, sql); return "ok"; }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    static string ComoSitio(string sql)
    {
        try { using (var cn = Abrir(Base)) Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD'; " + sql); return "ok"; }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    static string Archivo(string ruta)
    {
        var sql = File.ReadAllText(ruta);
        using (var cn = Abrir(Base))
        {
            try
            {
                foreach (var lote in Regex.Split(sql, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
                    if (lote.Trim().Length > 0) Exec(cn, lote);
                return "sin error";
            }
            catch (SqlException ex) { return ex.Number + ":" + ex.Message; }
            finally { Exec(cn, "SET NOEXEC OFF; IF @@TRANCOUNT > 0 ROLLBACK;"); }
        }
    }
    static string Script(string archivo) { return Archivo(Path.Combine("sql", archivo)); }
    static void Borrar(string db)
    {
        using (var m = Abrir("master"))
            Exec(m, "IF DB_ID(N'" + db + "') IS NOT NULL BEGIN ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "]; END");
    }

    // crit con la forma de QA (IncidenteId IDENTITY).
    const string Crit = @"
EXEC (N'CREATE SCHEMA crit AUTHORIZATION dbo');
CREATE TABLE crit.Incidente (
    IncidenteId int IDENTITY(1, 1) NOT NULL CONSTRAINT PK_crit_Incidente PRIMARY KEY CLUSTERED,
    Fuente varchar(10) NOT NULL, Hoja nvarchar(60) NULL, Fila int NULL, CargaId int NULL, Anio smallint NULL,
    Tipo nvarchar(60) NULL, QuienNotifico nvarchar(200) NULL, Mes nvarchar(40) NULL,
    HoraIncidente time(0) NULL, HoraAvisoIM time(0) NULL, HoraWR time(0) NULL,
    FechaInicio datetime2(0) NULL, FechaFin datetime2(0) NULL, DuracionMin int NULL,
    Tienda nvarchar(200) NULL, TiendaNumero int NULL, TiendaNombre nvarchar(200) NULL, CantidadSucursales int NULL,
    TicketPadre nvarchar(400) NULL, TicketPadreCodigo nvarchar(30) NULL, TicketsRelacionados nvarchar(400) NULL,
    Prioridad nvarchar(60) NULL, Severidad nvarchar(60) NULL, Estado nvarchar(60) NULL, Resolutor nvarchar(200) NULL,
    Aplicacion nvarchar(200) NULL, Categoria nvarchar(400) NULL, Descripcion nvarchar(max) NULL, Solucion nvarchar(max) NULL,
    LocucionIVR nvarchar(100) NULL, TicketProblema nvarchar(200) NULL, OtroTicket nvarchar(400) NULL, IM nvarchar(200) NULL,
    BitacoraIM nvarchar(200) NULL, Observaciones nvarchar(max) NULL, SeRealizoCambio nvarchar(200) NULL,
    C1 nvarchar(200) NULL, C2 nvarchar(200) NULL, C3 nvarchar(200) NULL, C4 nvarchar(200) NULL,
    AplicacionMA nvarchar(40) NULL, CausaIM nvarchar(400) NULL, FamiliaIM varchar(20) NULL, Origen varchar(20) NULL,
    OrigenDetalle nvarchar(60) NULL, RespaldoFallo bit NULL, Alcance varchar(10) NULL, Intermitente bit NULL,
    Detecto nvarchar(40) NULL, AvisoMin int NULL, ReglasVersion varchar(20) NULL, Original nvarchar(max) NULL,
    Huella varbinary(32) NULL, Avisos nvarchar(1000) NULL, CreadoEn datetime2(0) NOT NULL, CreadoPor nvarchar(128) NOT NULL,
    ModificadoEn datetime2(0) NULL, ModificadoPor nvarchar(128) NULL, Anulado bit NOT NULL, AnuladoEn datetime2(0) NULL,
    AnuladoPor nvarchar(128) NULL, MotivoAnulacion nvarchar(500) NULL, Nivel2 nvarchar(80) NULL, Nivel3 nvarchar(80) NULL);
CREATE UNIQUE INDEX UX_crit_Incidente_HojaFila ON crit.Incidente (Hoja, Fila) WHERE Hoja IS NOT NULL AND Fila IS NOT NULL;
CREATE TABLE crit.TicketMA (
    CodigoTicket nvarchar(30) NOT NULL, FechaRegistro datetime2(0) NOT NULL, Tienda int NULL, IncidenteId int NULL,
    Grupo nvarchar(30) NULL, Motivo varchar(20) NOT NULL, MotivoTienda varchar(20) NOT NULL, SinContacto bit NOT NULL,
    Alcance varchar(10) NULL, MotivoFinal varchar(20) NULL, FuenteMotivo varchar(12) NULL, Nivel2 nvarchar(80) NULL,
    Nivel3 nvarchar(80) NULL, CargaId int NOT NULL, ReglasVersion varchar(20) NULL);";

    const string Directorio = @"
CREATE TABLE dbo.UsuariosAdmin (Usuario nvarchar(50) NULL, CorreoUsuario nvarchar(50) NULL,
    Acceso nvarchar(3) NOT NULL CONSTRAINT CK_UsuariosAdmin_Acceso CHECK (Acceso IN (N'MOD', N'ADM')) CONSTRAINT DF_UsuariosAdmin_Acceso DEFAULT (N'MOD'),
    NombreSolicitante nvarchar(255) NULL);";

    static void Preparar()
    {
        Borrar(Base);
        using (var m = Abrir("master")) Exec(m, "CREATE DATABASE [" + Base + "]");
        using (var cn = Abrir(Base))
        {
            Exec(cn, "EXEC (N'CREATE SCHEMA adm AUTHORIZATION dbo');");
            Exec(cn, "CREATE USER [PROACTIVANETAD] WITHOUT LOGIN; ALTER ROLE db_datareader ADD MEMBER [PROACTIVANETAD]; " +
                     "ALTER ROLE db_datawriter ADD MEMBER [PROACTIVANETAD]; GRANT EXECUTE ON SCHEMA::adm TO [PROACTIVANETAD];");
            Exec(cn, Directorio);
            Exec(cn, Crit);
        }
    }

    // ------------------------------------------------ llamadas como el sitio
    static DataSet Resultado;
    static string Llamar(string proc, string actor, Action<SqlCommand> parametros)
    {
        Resultado = null;
        try
        {
            using (var cn = Abrir(Base))
            {
                Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD';");
                using (var c = new SqlCommand(proc, cn) { CommandType = CommandType.StoredProcedure, CommandTimeout = 120 })
                {
                    c.Parameters.Add("@Actor", SqlDbType.NVarChar, 256).Value = actor;
                    if (parametros != null) parametros(c);
                    var ds = new DataSet();
                    new SqlDataAdapter(c).Fill(ds);
                    Resultado = ds;
                    return "ok";
                }
            }
        }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    static void P(SqlCommand c, string nombre, SqlDbType tipo, object valor) { c.Parameters.Add(nombre, tipo).Value = valor ?? DBNull.Value; }
    static void Periodo(SqlCommand c) { P(c, "@Desde", SqlDbType.Date, Mes); P(c, "@Hasta", SqlDbType.Date, FinMes); }

    static DataTable Kpis(string actor, string fuente = "AMBAS", int? persona = null)
    {
        var r = Llamar("prod.usp_Kpi_Consultar", actor, c => { Periodo(c); P(c, "@Fuente", SqlDbType.VarChar, fuente); P(c, "@PersonaId", SqlDbType.Int, persona); });
        if (r != "ok") throw new Exception("usp_Kpi_Consultar como " + actor + ": " + r);
        return Resultado.Tables[1];
    }
    // "num/den/valor redondeado a 4/calidad" o "-" si no hay fila.
    static string K(DataTable t, string ambito, string clave, int? persona, string kpi)
    {
        foreach (DataRow f in t.Rows)
            if ((string)f["Ambito"] == ambito && (string)f["Clave"] == clave && (string)f["Kpi"] == kpi
                && (persona.HasValue ? !(f["PersonaId"] is DBNull) && Convert.ToInt32(f["PersonaId"]) == persona.Value : f["PersonaId"] is DBNull))
                return N(f["Numerador"]) + "/" + N(f["Denominador"]) + "/" + N(f["Valor"]) + "/" + f["Calidad"];
        return "-";
    }
    static string N(object v)
    {
        if (v is DBNull) return "null";
        return Math.Round(Convert.ToDecimal(v), 4).ToString("0.####", CultureInfo.InvariantCulture);
    }
    static int Personas(DataTable t)
    {
        var s = new HashSet<int>();
        foreach (DataRow f in t.Rows) if ((string)f["Ambito"] == "PERSONA" && !(f["PersonaId"] is DBNull)) s.Add(Convert.ToInt32(f["PersonaId"]));
        return s.Count;
    }
    static int Pid(string cuenta) { return int.Parse(Uno("SELECT PersonaId FROM prod.Persona WHERE Cuenta = N'" + cuenta + "'")); }

    static string Crear(string actor, DateTime fecha, string inicio, string fin, string codigo, string folio = null, Guid? token = null,
                        string fuente = null, int? incidente = null, int? agente = null, decimal cantidad = 1)
    {
        return Llamar("prod.usp_Actividad_Crear", actor, c =>
        {
            P(c, "@Token", SqlDbType.UniqueIdentifier, token ?? Guid.NewGuid());
            P(c, "@Fecha", SqlDbType.Date, fecha);
            P(c, "@Inicio", SqlDbType.Time, inicio == null ? null : (object)TimeSpan.Parse(inicio, CultureInfo.InvariantCulture));
            P(c, "@Fin", SqlDbType.Time, fin == null ? null : (object)TimeSpan.Parse(fin, CultureInfo.InvariantCulture));
            P(c, "@Codigo", SqlDbType.VarChar, codigo);
            P(c, "@Cantidad", SqlDbType.Decimal, cantidad);
            P(c, "@EvidenciaFolio", SqlDbType.NVarChar, folio);
            P(c, "@IncidenteFuente", SqlDbType.VarChar, fuente);
            P(c, "@IncidenteId", SqlDbType.Int, incidente);
            P(c, "@AgentePersonaId", SqlDbType.Int, agente);
            c.Parameters.Add("@ActividadId", SqlDbType.Int).Direction = ParameterDirection.Output;
            c.Parameters.Add("@Traslape", SqlDbType.Int).Direction = ParameterDirection.Output;
            c.Parameters.Add("@Nuevo", SqlDbType.Bit).Direction = ParameterDirection.Output;
            UltimaSalida = c;
        });
    }
    static SqlCommand UltimaSalida;
    static string Salida(string nombre) { var v = UltimaSalida.Parameters[nombre].Value; return v is DBNull ? "NULL" : Convert.ToString(v, CultureInfo.InvariantCulture); }

    // ------------------------------------------------------------------ HTTP
    static string Habilitado = "true";
    static int Correr(IHttpHandler h, string cuenta, string metodo, string query, bool mismoOrigen, out string cuerpo)
    {
        var sw = new StringWriter();
        var ctx = new HttpContext(new HttpRequest("x", "http://localhost/handlers/x.ashx", query), new HttpResponse(sw));
        ctx.User = new GenericPrincipal(new GenericIdentity(cuenta, "Negotiate"), new string[0]);
        HttpContext.Current = ctx;
        typeof(HttpRequest).GetField("_httpMethod", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(ctx.Request, metodo);
        Cabecera(ctx.Request, "Sec-Fetch-Site", mismoOrigen ? "same-origin" : "cross-site");
        h.ProcessRequest(ctx);
        cuerpo = Regex.Unescape(sw.ToString());
        HttpContext.Current = null;
        return ctx.Response.StatusCode;
    }
    static void Cabecera(HttpRequest req, string nombre, string valor)
    {
        var h = req.Headers;
        var t = typeof(System.Collections.Specialized.NameObjectCollectionBase);
        var f = BindingFlags.NonPublic | BindingFlags.Instance;
        var ro = t.GetProperty("IsReadOnly", f);
        ro.SetValue(h, false, null);
        t.GetMethod("BaseSet", f, null, new[] { typeof(string), typeof(object) }, null).Invoke(h, new object[] { nombre, new ArrayList { valor } });
        ro.SetValue(h, true, null);
    }

    public static int Main()
    {
        var exe = Process.GetCurrentProcess().MainModule.FileName;
        if (Environment.GetEnvironmentVariable("PROD_BASE") == null)
        {
            var db = "GestionAdminPrueba_Prod" + DateTime.Now.Ticks % 100000;
            File.WriteAllText(exe + ".config",
                "<?xml version=\"1.0\"?><configuration><connectionStrings><add name=\"TicketsProactivanet\" connectionString=\"" +
                Servidor + "Database=" + db + ";Pooling=false;\" /></connectionStrings></configuration>");
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Environment.CurrentDirectory };
            psi.EnvironmentVariables["PROD_BASE"] = db;
            var p = Process.Start(psi);
            p.WaitForExit();
            File.Delete(exe + ".config");
            return p.ExitCode;
        }
        Base = Environment.GetEnvironmentVariable("PROD_BASE");
        try { Casos(); }
        catch (Exception ex) { fallos++; Console.WriteLine("FAIL  excepcion: " + ex); }
        finally
        {
            try { Borrar(Base); } catch (Exception ex) { Console.WriteLine("aviso: no se borro la base de prueba: " + ex.Message); }
        }
        Console.WriteLine(fallos == 0 ? "OK " + pasados : fallos + " FALLOS (" + pasados + " PASS)");
        return fallos == 0 ? 0 : 1;
    }

    static void Casos()
    {
        // ---- M
        Preparar();
        foreach (var m in new[] { "51_incidentes.sql", "51_incidentes_permisos.sql", "52_incidentes_historico.sql", "53_autorizacion_central.sql",
                                  "54_incidentes_autorizacion_central.sql", "55_rol_gestor_iniciativas.sql", "56_incidentes_quitar_roles_viejos.sql",
                                  "57_incidentes_historico_pagina_bitacora.sql", "58_incidentes_historico_indicadores.sql", "59_incidentes_captura_excel.sql",
                                  "60_incidentes_historico_filtros.sql", "61_incidentes_historico_exportar.sql", "62_incidentes_vista_unica.sql",
                                  "63_incidentes_supervisor.sql", "64_incidentes_historico_identidad.sql" })
            Check("M " + m, "sin error", Script(m));
        Check("M 68 antes de 67 se niega", true, Script("68_productividad_kpis.sql").StartsWith("50000:Migracion 68: falta o sobra: sql/67"));
        Check("M 67", "sin error", Script("67_productividad.sql"));
        Check("M 67 otra vez se niega", true, Script("67_productividad.sql").StartsWith("50000:Migracion 67: falta o sobra (el esquema prod ya existe)"));
        Check("M 68 sin las fuentes se niega", true, Script("68_productividad_kpis.sql").StartsWith("50000:Migracion 68: falta o sobra: dbo.vw_Dash_ProductividadBase"));
        Check("M fuentes con forma de QA", "sin error", Archivo(Path.Combine("tools", "tests", "fixtures", "productividad_fuentes_qa.sql")));
        Check("M 68", "sin error", Script("68_productividad_kpis.sql"));
        Check("M 68 otra vez se niega", true, Script("68_productividad_kpis.sql").Contains("(sql/68 ya esta aplicada)"));
        Check("M 67R con 68 aplicada se niega", true, Script("67_productividad_rollback.sql").Contains("sql/68 esta aplicada"));
        Check("M 68R", "sin error", Script("68_productividad_kpis_rollback.sql"));
        Check("M ... sin vistas", "0", Uno("SELECT COUNT(*) FROM sys.views WHERE schema_id = SCHEMA_ID(N'prod')"));
        Check("M 67R sin datos", "sin error", Script("67_productividad_rollback.sql"));
        Check("M ... sin esquema ni modulo", "0/0", Uno("SELECT CONCAT(COUNT(*), '/', (SELECT COUNT(*) FROM adm.Modulo WHERE Codigo = 'PRODUCTIVIDAD')) FROM sys.schemas WHERE name = N'prod'"));
        Check("M 67 de nuevo", "sin error", Script("67_productividad.sql"));
        Check("M 68 de nuevo", "sin error", Script("68_productividad_kpis.sql"));
        Check("M semillas: 20 actividades, 34 KPIs, estandar 10", "20/34/10.00",
              Uno("SELECT CONCAT((SELECT COUNT(*) FROM prod.CatActividad), '/', (SELECT COUNT(*) FROM prod.CatKpi), '/', (SELECT Minutos FROM prod.EstandarMinutos WHERE CategoriaClave IS NULL))"));
        Check("M preparacion: analisis de Fase 0 con las decisiones H5, H8 y H9", "11/13/7/3",
              Uno("SELECT CONCAT(SUM(CASE WHEN Preparacion='READY' THEN 1 END), '/', SUM(CASE WHEN Preparacion='PARTIAL' THEN 1 END), '/', " +
                  "SUM(CASE WHEN Preparacion='NEW_CAPTURE' THEN 1 END), '/', SUM(CASE WHEN Preparacion='BLOCKED' THEN 1 END)) FROM prod.CatKpi"));
        Check("M datos de prueba", "sin error", Archivo(Path.Combine("tools", "tests", "fixtures", "productividad_datos.sql")));

        Hoy = DateTime.Parse(Uno("SELECT CONVERT(char(10), CONVERT(date, DATEADD(HOUR, -6, SYSUTCDATETIME())), 23)"), CultureInfo.InvariantCulture);
        Mes = new DateTime(Hoy.Year, Hoy.Month, 1).AddMonths(-1);
        FinMes = Mes.AddMonths(1).AddDays(-1);
        int sup = Pid(Sup), a1 = Pid(Ag1), a2 = Pid(Ag2), a3 = Pid(@"SORIANA\T_AG3"), im = Pid(Im), prb = Pid(Prb);

        // ---- P
        Check("P sitio no lee prod.Actividad", "229", ComoSitio("SELECT TOP (1) * FROM prod.Actividad"));
        Check("P sitio no escribe prod.Persona", "229", ComoSitio("UPDATE prod.Persona SET Nombre = Nombre"));
        Check("P sitio no llama al calculo interno", "229", ComoSitio("EXEC prod.usp_Kpi_Calcular '2026-01-01', '2026-01-31'"));
        Check("P sin rol en el modulo", "51800", Llamar("prod.usp_Sesion", Nadie, null));
        Check("P sesion ADM global = ADMIN", "ok/ADMIN", Llamar("prod.usp_Sesion", Adm, null) + "/" + Resultado.Tables[0].Rows[0]["Rol"]);

        // ---- K (ADMIN ve todo)
        var t = Kpis(Adm);
        Check("K SD utilizacion AG1 = (2x10 + 10 llamada + 20 Cat B) / (480 + 360 - permiso)", "50/840/0.0595/PARCIAL", K(t, "PERSONA", "SD", a1, "SD.UTILIZACION"));
        Check("K SD utilizacion AG2 con jornada activa (respaldo)", "20/120/0.1667/PARCIAL", K(t, "PERSONA", "SD", a2, "SD.UTILIZACION"));
        Check("K EU sin disponibilidad = SIN_DATOS", "null/null/null/SIN_DATOS", K(t, "PERSONA", "EU", a3, "EU.UTILIZACION"));
        Check("K SLA AG1 (firma de solucion; sin compromiso no es evaluable)", "2/3/0.6667/COMPLETO", K(t, "PERSONA", "SD", a1, "SD.SLA"));
        Check("K reabiertos AG1 (rechazado no cuenta)", "1/4/0.25/COMPLETO", K(t, "PERSONA", "SD", a1, "SD.REABIERTOS"));
        Check("K QA AG1", "1/2/0.5/PARCIAL", K(t, "PERSONA", "SD", a1, "SD.RECATEGORIZACION"));
        Check("K reincidencia AG3 (misma tienda y categoria)", "1/1/1/PARCIAL", K(t, "PERSONA", "EU", a3, "EU.REINCIDENCIA"));
        Check("K FLR (T5 paso por N2, T9 a End User)", "7/9/0.7778/PARCIAL", K(t, "GRUPO", "Service Desk", null, "SD.FLR"));
        Check("K contencion End User", "1/1/1/PARCIAL", K(t, "GRUPO", "End User", null, "EU.CONTENCION"));
        Check("K abandono (solo tras esperar mas de 1 min)", "1/4/0.25/COMPLETO", K(t, "GRUPO", "LLAMADAS", null, "SD.ABANDONO"));
        Check("K equipo SLA", "5/6/0.8333/PARCIAL", K(t, "EQUIPO", "SLA", sup, "SUP.EQUIPO"));
        Check("K equipo utilizacion", "70/960/0.0729/PARCIAL", K(t, "EQUIPO", "UTILIZACION", sup, "SUP.EQUIPO"));
        Check("K tiempo con evidencia SUP (union de bloques; ESC sin evidencia y anulada fuera)", "120/480/0.25/COMPLETO", K(t, "PERSONA", "SUP", sup, "SUP.TIEMPO_EVIDENCIA"));
        Check("K coaching (AG1 sobre meta de reabiertos, con CAL-03)", "1/1/1/PARCIAL", K(t, "PERSONA", "SUP", sup, "SUP.COACHING"));
        Check("K auditorias 5 revisados / 3 agentes", "5/3/1.6667/COMPLETO", K(t, "PERSONA", "SUP", sup, "SUP.AUDITORIAS"));
        Check("K perfil: calidad 90 de 150 min", "90/150/0.6/COMPLETO", K(t, "PERSONA", "Calidad y equipo", sup, "SUP.PERFIL"));
        Check("K dispersion con 1 agente = SIN_DATOS", "null/1/null/SIN_DATOS", K(t, "PERSONA", "SUP", sup, "SUP.DISPERSION"));
        Check("K compuesta bloqueada", "null/null/null/SIN_DATOS", K(t, "GLOBAL", "SUP", null, "SUP.COMPUESTA"));
        Check("K IM war room (mediana 20; cruce de medianoche)", "2/3/20/PARCIAL", K(t, "PERSONA", "AMBAS", im, "IM.WAR_ROOM"));
        Check("K IM restablecido", "2/3/0.6667/PARCIAL", K(t, "PERSONA", "AMBAS", im, "IM.RESTABLECIDO"));
        Check("K IM registro completo", "1/2/0.5/PARCIAL", K(t, "PERSONA", "AMBAS", im, "IM.REGISTRO"));
        Check("K IM paso a problemas", "1/3/0.3333/PARCIAL", K(t, "PERSONA", "AMBAS", im, "IM.PASO_PRB"));
        Check("K IM recurrencia", "1/3/0.3333/PARCIAL", K(t, "PERSONA", "AMBAS", im, "IM.RECURRENCIA"));
        Check("K IM carga 8+4+4 + 1 h de war room", "16/null/17/PARCIAL", K(t, "PERSONA", "AMBAS", im, "IM.CARGA"));
        Check("K IM hijos bloqueado", "null/null/null/SIN_DATOS", K(t, "GLOBAL", "AMBAS", null, "IM.HIJOS"));
        var soloCrit = Kpis(Adm, "CRIT");
        Check("K IM solo Excel", "2/2/17.5/PARCIAL", K(soloCrit, "PERSONA", "CRIT", im, "IM.WAR_ROOM"));
        Check("K IM solo sitio (sin restringidos ni supervisor)", "0/1/40/PARCIAL", K(Kpis(Adm, "INC"), "PERSONA", "INC", im, "IM.WAR_ROOM"));
        Check("K PRB global (corrida)", "80/100/0.8/COMPLETO", K(t, "GLOBAL", "PRB", null, "PRB.LOGRO"));
        Check("K PRB vencidas por owner", "6/2/3/COMPLETO", K(t, "PERSONA", "PRB", prb, "PRB.VENCIDAS"));
        Check("K PRB fechas (sin reconstruidas)", "1/null/1/COMPLETO", K(t, "GLOBAL", "PRB", null, "PRB.FECHAS"));
        Check("K PRB causa raiz 3 dias", "null/1/3/PARCIAL", K(t, "GLOBAL", "PRB", null, "PRB.CAUSA_RAIZ"));
        Check("K tecnicos sin alias (ADMIN)", "Nadie, Tecnico", Resultado.Tables[3].Rows.Count == 1 ? Resultado.Tables[3].Rows[0]["Tecnico"] : "?");
        Check("K estandares usados", "2", Resultado.Tables[4].Rows.Count);
        Check("K medianas por rol ocultas con menos de 3", "0", t.Select("Ambito = 'ROL'").Length);

        // ---- V
        var ta = Kpis(Ag1);
        Check("V agente: solo el", "1/" + a1, Personas(ta) + "/" + ta.Select("Ambito = 'PERSONA'")[0]["PersonaId"]);
        Check("V agente: sin tecnicos sin alias", "0", Resultado.Tables[3].Rows.Count);
        Check("V agente: ve el grupo", "7/9/0.7778/PARCIAL", K(ta, "GRUPO", "Service Desk", null, "SD.FLR"));
        Check("V agente: sin equipos", "0", ta.Select("Ambito = 'EQUIPO'").Length);
        var ts = Kpis(Sup);
        Check("V supervisor: el y sus 3 agentes", "4", Personas(ts));
        Check("V supervisor: no ve al IM", "-", K(ts, "PERSONA", "AMBAS", im, "IM.CARGA"));
        Check("V otro supervisor: solo el", "0", Personas(Kpis(Sup2)));
        Check("V gerencia: todos los que tienen datos", "6", Personas(Kpis(Ger)));
        // AG1 deja el equipo el dia 2 del mes: el supervisor ya no ve sus dias desde ahi.
        Exec(Base, "EXEC prod.usp_Equipo_Definir N'SORIANA\\T_ADM', " + a1 + ", NULL, '" + Mes.AddDays(1).ToString("yyyy-MM-dd") + "', N'cambio';");
        Llamar("prod.usp_Kpi_Consultar", Sup, c => { Periodo(c); P(c, "@Fuente", SqlDbType.VarChar, "AMBAS"); P(c, "@PersonaId", SqlDbType.Int, a1); });
        Check("V supervisor ve a AG1 solo el dia en que estuvo", "1", Resultado.Tables[2].Rows.Count);
        Llamar("prod.usp_Actividad_Listar", Ger, Periodo);
        Check("V gerencia no ve comentarios", "0", Resultado.Tables[0].Select("Comentario IS NOT NULL").Length);
        Llamar("prod.usp_Actividad_Listar", Sup, Periodo);
        Check("V supervisor ve su comentario", "1", Resultado.Tables[0].Select("Comentario = 'ComentarioPrivado'").Length);
        Llamar("prod.usp_Actividad_Listar", Ag1, Periodo);
        Check("V agente no ve actividades del supervisor", "0", Resultado.Tables[0].Rows.Count);
        Check("V incidentes visibles: 2 Excel + 1 sitio", "3", Uno("SELECT COUNT(*) FROM prod.vw_Fuente_Incidente"));

        // ---- A
        var ayer = Hoy.AddDays(-1);
        Check("A fecha futura", "51832", Crear(Ag1, Hoy.AddDays(1), "09:00", "09:30", "COO-01", "Minuta"));
        Check("A hace mas de dos meses", "51832", Crear(Ag1, Hoy.AddDays(-70), "09:00", "09:30", "COO-01", "Minuta"));
        Check("A bloques de 15 minutos", "51837", Crear(Ag1, ayer, "09:10", "09:30", "COO-01", "Minuta"));
        Check("A fin antes del inicio", "51836", Crear(Ag1, ayer, "10:00", "09:30", "COO-01", "Minuta"));
        Check("A actividad de otro rol", "51835", Crear(Ag1, ayer, "09:00", "09:30", "CAL-01", "T1"));
        Check("A sin padron", "51830", Crear(Ger, ayer, "09:00", "09:30", "COO-01", "Minuta"));
        Check("A incidente restringido no se puede citar", "51840",
              Crear(Im, ayer, "09:00", "09:30", "INC-01", null, null, "INC", int.Parse(Uno("SELECT IdIncidente FROM inc.Incidente WHERE Restringido = 1"))));
        Check("A coaching a quien no es del equipo", "51843", Crear(Sup, ayer, "09:00", "09:30", "CAL-03", null, null, null, null, im));
        var token = Guid.NewGuid();
        Check("A alta", "ok", Crear(Ag1, ayer, "09:00", "10:00", "COO-01", "Minuta", token));
        var idA = Salida("@ActividadId");
        Check("A reintento con el mismo token = la misma", idA + "/False", Crear(Ag1, ayer, "09:00", "10:00", "COO-01", "Minuta", token) == "ok" ? Salida("@ActividadId") + "/" + Salida("@Nuevo") : "?");
        Check("A traslape se guarda y se avisa", "ok/1", Crear(Ag1, ayer, "09:30", "10:30", "COO-02", "Reporte") + "/" + Salida("@Traslape"));
        Check("A no se reescribe (trigger)", "51802", ComoDbo("UPDATE prod.Actividad SET Cantidad = 2 WHERE ActividadId = " + idA));
        Check("A no se borra (trigger)", "51801", ComoDbo("DELETE prod.Actividad WHERE ActividadId = " + idA));
        Check("A otro no la anula", "51846", Llamar("prod.usp_Actividad_Anular", Ag2, c => { P(c, "@ActividadId", SqlDbType.Int, int.Parse(idA)); P(c, "@Motivo", SqlDbType.NVarChar, "x"); }));
        Check("A su autor la anula", "ok", Llamar("prod.usp_Actividad_Anular", Ag1, c => { P(c, "@ActividadId", SqlDbType.Int, int.Parse(idA)); P(c, "@Motivo", SqlDbType.NVarChar, "x"); }));
        Check("A dos veces no", "51847", Llamar("prod.usp_Actividad_Anular", Ag1, c => { P(c, "@ActividadId", SqlDbType.Int, int.Parse(idA)); P(c, "@Motivo", SqlDbType.NVarChar, "x"); }));
        Check("A anulada ya no cambia", "51802", ComoDbo("UPDATE prod.Actividad SET MotivoAnulacion = N'otro' WHERE ActividadId = " + idA));

        // ---- R
        Check("R alias que se cruza", "51815", ComoDbo("EXEC prod.usp_Alias_Agregar N'SORIANA\\T_ADM', " + a2 + ", 'TECNICO', N'Uno, Agente', '2026-01-01', NULL, N'x'"));
        Check("R rol en el pasado no se reescribe", "51816", ComoDbo("EXEC prod.usp_PersonaRol_Definir N'SORIANA\\T_ADM', " + a1 + ", 'EU', 1, '2000-01-01', N'x'"));
        Check("R solo ADMIN mantiene el padron", "51810", ComoDbo("EXEC prod.usp_Persona_Guardar @Actor = N'SORIANA\\T_SUP', @Cuenta = N'SORIANA\\X', @Nombre = N'x', @Motivo = N'x'"));
        Check("R cuenta mal formada", "547", ComoDbo("EXEC prod.usp_Persona_Guardar @Actor = N'SORIANA\\T_ADM', @Cuenta = N'sin dominio', @Nombre = N'x', @Motivo = N'x'"));
        Check("R supervisor no captura turnos fuera de su equipo", "51822", ComoDbo("EXEC prod.usp_Turno_Guardar N'SORIANA\\T_SUP', " + im + ", '" + Mes.ToString("yyyy-MM-dd") + "', '" + Mes.ToString("yyyy-MM-dd") + "', '1111111', '08:00', '16:00'"));
        Check("R un parametro no se cambia, se agrega", "51804", ComoDbo("UPDATE prod.Parametro SET Valor = N'5' WHERE Clave = 'LLAM.POST.MIN'"));
        Check("R un estandar no se cambia", "51806", ComoDbo("UPDATE prod.EstandarMinutos SET Minutos = 11 WHERE CategoriaClave IS NULL"));
        Check("R bitacora solo crece", "51803", ComoDbo("DELETE TOP (1) prod.Evento"));

        // ---- C
        var cerrar = (Func<string, string>)(actor => Llamar("prod.usp_Periodo_Cerrar", actor, c =>
        {
            Periodo(c); P(c, "@Motivo", SqlDbType.NVarChar, "cierre");
            c.Parameters.Add("@CorridaId", SqlDbType.Int).Direction = ParameterDirection.Output;
        }));
        Check("C solo ADMIN cierra", "51810", cerrar(Sup));
        Check("C cierre", "ok", cerrar(Adm));
        var c1 = Resultado.Tables[0].Rows[0]["CorridaId"].ToString();
        Check("C cierra las tres fuentes", "3", Uno("SELECT COUNT(DISTINCT Clave) FROM prod.ResultadoKpi WHERE CorridaId = " + c1 + " AND Kpi = 'IM.HIJOS'"));
        Check("C recerrar reemplaza", "ok", cerrar(Adm));
        var c2 = Resultado.Tables[0].Rows[0]["CorridaId"].ToString();
        Check("C solo una oficial", "1/" + c1, Uno("SELECT CONCAT(COUNT(*), '/', MAX(Reemplaza)) FROM prod.CalculoCorrida WHERE Oficial = 1"));
        Check("C resultados inmutables", "51807", ComoDbo("DELETE prod.ResultadoKpi WHERE CorridaId = " + c1));
        Check("C periodo sin terminar no se cierra", "51862", Llamar("prod.usp_Periodo_Cerrar", Adm, c =>
        { P(c, "@Desde", SqlDbType.Date, Hoy); P(c, "@Hasta", SqlDbType.Date, Hoy); P(c, "@Motivo", SqlDbType.NVarChar, "x"); }));
        Llamar("prod.usp_Periodo_Consultar", Ag1, c => { P(c, "@CorridaId", SqlDbType.Int, int.Parse(c2)); });
        var vistos = new HashSet<string>();
        foreach (DataRow f in Resultado.Tables[1].Rows) if (!(f["PersonaId"] is DBNull)) vistos.Add(f["PersonaId"].ToString());
        Check("C agente en cerrado: solo el", a1.ToString(), string.Join(",", vistos));
        Llamar("prod.usp_Periodo_Consultar", Sup, c => { P(c, "@CorridaId", SqlDbType.Int, int.Parse(c2)); });
        Check("C supervisor no ve en cerrado a quien no estuvo el periodo completo", "0/1",
              Resultado.Tables[1].Select("PersonaId = " + a1).Length + "/" + (Resultado.Tables[1].Select("PersonaId = " + a2).Length > 0 ? 1 : 0));

        // ---- U
        Check("U generar muestra", "ok", Llamar("prod.usp_Auditoria_Generar", Adm, c => P(c, "@Mes", SqlDbType.Date, Mes)));
        var n1 = Uno("SELECT COUNT(*) FROM prod.ActividadAuditoria");
        Llamar("prod.usp_Auditoria_Generar", Adm, c => P(c, "@Mes", SqlDbType.Date, Mes));
        Check("U regenerar no repite", n1, Uno("SELECT COUNT(*) FROM prod.ActividadAuditoria"));
        var audSup = Uno("SELECT TOP (1) q.AuditoriaId FROM prod.ActividadAuditoria q JOIN prod.Actividad a ON a.ActividadId = q.ActividadId WHERE a.PersonaId = " + sup);
        Check("U nadie se audita", "51850", Llamar("prod.usp_Auditoria_Registrar", Sup, c => { P(c, "@AuditoriaId", SqlDbType.Int, int.Parse(audSup)); P(c, "@Resultado", SqlDbType.VarChar, "CONFIRMADA"); }));
        Check("U el ADMIN si", "ok", Llamar("prod.usp_Auditoria_Registrar", Adm, c => { P(c, "@AuditoriaId", SqlDbType.Int, int.Parse(audSup)); P(c, "@Resultado", SqlDbType.VarChar, "NO_CONFIRMADA"); }));

        // ---- H
        string cuerpo;
        AccesoProductividad.LeerAjuste = k => k == AccesoProductividad.ClaveHabilitado ? Habilitado : null;
        Habilitado = "false";
        Check("H apagado = 404", 404, Correr(new ProductividadSesion(), Adm, "GET", "", true, out cuerpo));
        Check("H apagado: la puerta de la pagina = 404", false, Revisar("~/productividad/productividad.html"));
        Habilitado = "true";
        Check("H el ranking de SLA no es del modulo", false, AccesoProductividad.EsRuta("~/handlers/productividad.ashx"));
        Check("H ruta con punto final tambien", true, AccesoProductividad.EsRuta("~/productividad./productividad.html"));
        Check("H sesion sin rol = 200 rol null", "200/True", Correr(new ProductividadSesion(), Nadie, "GET", "", true, out cuerpo) + "/" + cuerpo.Contains("\"rol\":null"));
        Check("H kpis sin rol = 403", 403, Correr(new ProductividadKpis(), Nadie, "GET", "desde=2026-01-01&hasta=2026-01-31", true, out cuerpo));
        Check("H sesion con rol", "200/True", Correr(new ProductividadSesion(), Sup, "GET", "", true, out cuerpo) + "/" + cuerpo.Contains("\"rol\":\"SUPERVISOR\""));
        Check("H sesion POST = 405", 405, Correr(new ProductividadSesion(), Sup, "POST", "", true, out cuerpo));
        Check("H POST de otro sitio = 403", 403, Correr(new ProductividadRegistro(), Sup, "POST", "", false, out cuerpo));
        var q = "desde=" + Mes.ToString("yyyy-MM-dd") + "&hasta=" + FinMes.ToString("yyyy-MM-dd");
        Check("H kpis agente", 200, Correr(new ProductividadKpis(), Ag1, "GET", q, true, out cuerpo));
        Check("H kpis agente: sin el nombre de otro agente", false, cuerpo.Contains("Agente Dos"));
        Check("H kpis fecha mal = 400", 400, Correr(new ProductividadKpis(), Ag1, "GET", "desde=01/11/2026&hasta=2026-11-30", true, out cuerpo));
        Check("H kpis rango largo = 400 (51820)", 400, Correr(new ProductividadKpis(), Ag1, "GET", "desde=2026-01-01&hasta=2026-12-31", true, out cuerpo));
        Check("H padron agente = 403 (de la base)", 403, Correr(new ProductividadAdmin(), Ag1, "GET", "accion=padron", true, out cuerpo));
        Check("H padron admin", 200, Correr(new ProductividadAdmin(), Adm, "GET", "accion=padron", true, out cuerpo));
        Check("H admin POST no admin = 403", 403, Correr(new ProductividadAdmin(), Sup, "POST", "", true, out cuerpo));
        Check("H actividades", 200, Correr(new ProductividadRegistro(), Sup, "GET", "accion=actividades&" + q, true, out cuerpo));
        Check("H fechas como texto, no \\/Date", false, cuerpo.Contains("/Date("));
        Check("H JSON: objeto requerido", "SolicitudInvalida", Tipo(() => EntradaProductividad.DeTexto("[1,2]")));
        Check("H JSON: hora mal", "SolicitudInvalida", Tipo(() => EntradaProductividad.DeTexto("{\"inicio\":\"9:5\"}").Hora("inicio", true)));
        Check("H JSON: codigo con espacios", "SolicitudInvalida", Tipo(() => EntradaProductividad.DeTexto("{\"codigo\":\"COO 01\"}").Codigo("codigo", 6, true)));
        Check("H JSON: bien", "COO-01|09:30", EntradaProductividad.DeTexto("{\"codigo\":\"coo-01\",\"inicio\":\"09:30\"}").Codigo("codigo", 6, true) + "|" +
              EntradaProductividad.DeTexto("{\"inicio\":\"09:30\"}").Hora("inicio", true).Value.ToString(@"hh\:mm"));
    }

    static bool Revisar(string ruta)
    {
        var sw = new StringWriter();
        var ctx = new HttpContext(new HttpRequest("x", "http://localhost/productividad/productividad.html", ""), new HttpResponse(sw));
        ctx.User = new GenericPrincipal(new GenericIdentity(Adm, "Negotiate"), new string[0]);
        return AccesoProductividad.Revisar(ctx, ruta);
    }

    static string Tipo(Action a)
    {
        try { a(); return "sin error"; }
        catch (ProductividadError ex) { return ex.Tipo; }
    }
}
