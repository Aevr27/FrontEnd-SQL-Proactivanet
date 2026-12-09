// Prueba de sql/63 (rol SUPERVISOR y TipoRegistro) contra una base DESECHABLE
// de SQL Server LocalDB (GestionAdminPrueba_Sup<n>, exenta de aprobacion; se
// borra al final). Nunca toca la VM, QA ni Tickets_Proactivanet.
//
// Migraciones en el orden de QA (51 a 61) mas 62 y 63, que en QA aun no
// estan. Todo lo que hace el sitio va como PROACTIVANETAD (db_datareader +
// db_datawriter con los DENY de sql/51 y EXECUTE sobre inc): asi una llamada
// directa a un procedimiento es exactamente lo que podria hacer quien se
// salte la pagina.
//
//   M   migraciones; 63 dos veces se niega; lo ya capturado queda INCIDENTES.
//   R   63R recien aplicada vuelve exacto (huellas) y 63 se vuelve a aplicar;
//       con registros o asignaciones de supervisor se niega sin tocar nada.
//   K   sin sql/63 el sitio sigue y el filtro por tipo responde 501.
//   U5  LECTOR, RESPONDEDOR, COORDINADOR, ADMIN, ADM global y sin rol: lista,
//       KPIs, lista unica, detalle y descarga identicos antes y despues de 63.
//   S   alta: el supervisor registra SUPERVISOR; el equipo y el ADM global
//       INCIDENTES; supervisor con bitacora (51655), restringido o de
//       seguridad (51656) se rechaza; LECTOR y RESPONDEDOR no registran.
//   U1  TipoRegistro no cambia: UPDATE como dbo (51659, tambien en lote),
//       como la cuenta del sitio (229); editar y asignar no lo tocan.
//   U2  quien lo registro, de quien es y a quien se asigno son tres datos.
//   U7  COORDINADOR y ADMIN editan y asignan registros de supervisor.
//   E   supervisor: edita cualquier registro de supervisor, ninguno del
//       equipo; no asigna; solo se le asigna en registros de supervisor.
//   U4  restringidos: sin VER_RESTRINGIDOS el supervisor no los ve en lista,
//       KPIs, busqueda por folio, detalle, descarga ni al editar, tampoco uno
//       suyo; con el permiso, si.
//   U6  bitacora IM: ni el detalle capturado, ni el del Excel, ni la
//       descarga se la mandan al supervisor; los handlers tampoco, aunque el
//       request la pida; la tabla esta cerrada a la cuenta del sitio.
//   U8  KPIs: por omision los del equipo (iguales que antes de los
//       supervisores); SUPERVISOR solo los suyos y sin Excel; lista unica y
//       descarga con el mismo filtro; tipo invalido 51657 / 400.
//   P   permisos que la pagina recibe (sesion) por rol.
//
// Compilar (C# 5) y correr con cwd = raiz del repo (Git Bash: MSYS_NO_PATHCONV=1):
//   csc /nologo /target:library /out:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll App_Code\*.cs
//   (los .ashx sin su primera linea, <%@ WebHandler %>: h_lista.cs, h_historico.cs,
//    h_historico_detalle.cs, h_historico_exportar.cs, h_detalle.cs)
//   csc /nologo /out:IncidentesSupervisorSqlLocalDbSmoke.exe /r:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll tools\tests\IncidentesSupervisorSqlLocalDbSmoke.cs h_*.cs
//   IncidentesSupervisorSqlLocalDbSmoke.exe
using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security.Principal;
using System.Text.RegularExpressions;
using System.Web;
using System.Web.Script.Serialization;

public static class IncidentesSupervisorSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    const string Global = @"SORIANA\T_ADM";
    const string Lector = @"SORIANA\T_LECTOR";
    const string Resp = @"SORIANA\T_RESP";
    const string Coord = @"SORIANA\T_COORD";
    const string Admin = @"SORIANA\T_INCADM";
    const string Sup = @"SORIANA\T_SUP";
    const string Sup2 = @"SORIANA\T_SUP2";
    const string SupVer = @"SORIANA\T_SUPVER";
    const string Nadie = @"SORIANA\T_NADIE";
    static readonly string[] Equipo = { Lector, Resp, Coord, Admin, Global, Nadie };

    static string Base;
    static int fallos = 0, pasados = 0;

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
    static void Exec(SqlConnection cn, string sql) { using (var c = new SqlCommand(sql, cn) { CommandTimeout = 120 }) c.ExecuteNonQuery(); }
    static void Exec(string db, string sql) { using (var cn = Abrir(db)) Exec(cn, sql); }
    static string Uno(string sql)
    {
        using (var cn = Abrir(Base)) using (var c = new SqlCommand(sql, cn) { CommandTimeout = 120 })
        {
            var v = c.ExecuteScalar();
            return v == null || v == DBNull.Value ? "NULL" : Convert.ToString(v, CultureInfo.InvariantCulture);
        }
    }
    // Como dbo; devuelve "ok" o el numero de error.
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
    static string Script(string archivo)
    {
        var sql = File.ReadAllText(Path.Combine("sql", archivo));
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
    static void Borrar(string db)
    {
        using (var m = Abrir("master"))
            Exec(m, "IF DB_ID(N'" + db + "') IS NOT NULL BEGIN ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "]; END");
    }

    // crit con la forma de QA (como IncidentesHistoricoCentralSqlLocalDbSmoke).
    const string Crit = @"
EXEC (N'CREATE SCHEMA crit AUTHORIZATION dbo');
CREATE TABLE crit.Incidente (
    IncidenteId int NOT NULL CONSTRAINT PK_crit_Incidente PRIMARY KEY CLUSTERED,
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
    Nivel3 nvarchar(80) NULL, CargaId int NOT NULL, ReglasVersion varchar(20) NULL);
INSERT crit.Incidente (IncidenteId, Fuente, Hoja, Fila, FechaInicio, FechaFin, DuracionMin, Tienda, Tipo, Severidad, Estado, Aplicacion,
                       BitacoraIM, Observaciones, CreadoEn, CreadoPor, Anulado) VALUES
 (1, 'EXCEL', N'2026', 1, '2026-03-10T10:00:00', '2026-03-10T11:00:00', 60, N'Tienda 1', N'Masivo', N'S1', N'Pendiente', N'POS',
  N'Revisar', N'NotaPrivadaXYZ', '2026-12-01', N'cargador', 0),
 (2, 'EXCEL', N'2026', 2, '2026-04-10T10:00:00', '2026-04-10T10:30:00', 30, N'Tienda 2', N'Puntual', N'S3', N'Resuelto', N'SAP',
  NULL, NULL, '2026-12-01', N'cargador', 0);";

    const string Directorio = @"
CREATE TABLE dbo.UsuariosAdmin (Usuario nvarchar(50) NULL, CorreoUsuario nvarchar(50) NULL,
    Acceso nvarchar(3) NOT NULL CONSTRAINT CK_UsuariosAdmin_Acceso CHECK (Acceso IN (N'MOD', N'ADM')) CONSTRAINT DF_UsuariosAdmin_Acceso DEFAULT (N'MOD'),
    NombreSolicitante nvarchar(255) NULL);
INSERT dbo.UsuariosAdmin (Usuario, CorreoUsuario, Acceso, NombreSolicitante) VALUES
 (N'SORIANA\t_adm', N't_adm@soriana.com', N'ADM', N'Admin global');";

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
    static string Llamar(string proc, Action<SqlCommand> parametros)
    {
        Resultado = null;
        try
        {
            using (var cn = Abrir(Base))
            {
                Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD';");
                using (var c = new SqlCommand(proc, cn) { CommandType = CommandType.StoredProcedure, CommandTimeout = 60 })
                {
                    parametros(c);
                    var ds = new DataSet();
                    new SqlDataAdapter(c).Fill(ds);
                    Resultado = ds;
                    return "ok";
                }
            }
        }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    static void P(SqlCommand c, string nombre, SqlDbType tipo, object valor)
    {
        c.Parameters.Add(nombre, tipo).Value = valor ?? DBNull.Value;
    }
    static void Texto(SqlCommand c, string nombre, string valor)
    {
        c.Parameters.Add(nombre, SqlDbType.NVarChar, 4000).Value = (object)valor ?? DBNull.Value;
    }
    static SqlParameter Salida(SqlCommand c, string nombre, SqlDbType tipo, int tam)
    {
        var p = tam > 0 ? c.Parameters.Add(nombre, tipo, tam) : c.Parameters.Add(nombre, tipo);
        p.Direction = ParameterDirection.Output;
        return p;
    }

    static string Asignar(string actor, string usuario, string[] modulos, string[] roles)
    {
        return Llamar("adm.usp_Autorizacion_Asignar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor); Texto(c, "@Usuario", usuario);
            Texto(c, "@Nombre", null); Texto(c, "@Correo", null); Texto(c, "@Motivo", "prueba");
            var tm = new DataTable(); tm.Columns.Add("Codigo", typeof(string));
            foreach (var m in modulos) tm.Rows.Add(m);
            var pm = c.Parameters.Add("@Modulos", SqlDbType.Structured); pm.TypeName = "adm.CodigoAutorizacionTipo"; pm.Value = tm;
            var tr = new DataTable(); tr.Columns.Add("Modulo", typeof(string)); tr.Columns.Add("Rol", typeof(string));
            foreach (var r in roles) { var p = r.Split('.'); tr.Rows.Add(p[0], p[1]); }
            var pr = c.Parameters.Add("@Roles", SqlDbType.Structured); pr.TypeName = "adm.AsignacionAutorizacionTipo"; pr.Value = tr;
            var datos = AutorizacionAdmin.Listar(Global, modulos[0]);
            byte[] ver = null;
            foreach (var cu in datos.Cuentas)
                if (string.Equals((string)cu["Usuario"], usuario, StringComparison.OrdinalIgnoreCase) && cu["VersionModulo"] != null)
                    ver = IncidentesContrato.VersionDe((string)cu["VersionModulo"]);
            c.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = (object)ver ?? DBNull.Value;
            Salida(c, "@VersionNueva", SqlDbType.Binary, 8);
        });
    }

    // "ok:<id>" o el numero de error.
    static string Crear(string actor, string categoria, bool restringido, string bitacora, string titulo)
    {
        SqlParameter id = null;
        var r = Llamar("inc.usp_Incidente_Crear", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor);
            P(c, "@Token", SqlDbType.UniqueIdentifier, Guid.NewGuid());
            Texto(c, "@Titulo", titulo); Texto(c, "@Descripcion", "desc " + titulo);
            c.Parameters.Add("@Severidad", SqlDbType.VarChar, 30).Value = "SEV3";
            c.Parameters.Add("@Categoria", SqlDbType.VarChar, 30).Value = categoria;
            Texto(c, "@ImpactoNegocio", null);
            P(c, "@InicioImpactoUtc", SqlDbType.DateTime2, new DateTime(2026, 11, 10, 16, 0, 0));
            P(c, "@Restringido", SqlDbType.Bit, restringido);
            var t = new DataTable(); t.Columns.Add("Tipo", typeof(string)); t.Columns.Add("Clave", typeof(string)); t.Columns.Add("Descripcion", typeof(string));
            var pa = c.Parameters.Add("@Afectados", SqlDbType.Structured); pa.TypeName = "inc.AfectadoTipo"; pa.Value = t;
            id = Salida(c, "@IdIncidente", SqlDbType.Int, 0);
            Salida(c, "@Version", SqlDbType.Binary, 8);
            Salida(c, "@Nuevo", SqlDbType.Bit, 0);
            c.Parameters.Add("@Estado", SqlDbType.VarChar, 30).Value = "ABIERTO";
            Texto(c, "@Aplicacion", "POS");
            c.Parameters.Add("@BitacoraEstado", SqlDbType.VarChar, 30).Value = bitacora == null ? (object)DBNull.Value : "REVISAR";
            c.Parameters.Add("@BitacoraObservaciones", SqlDbType.NVarChar, -1).Value = (object)bitacora ?? DBNull.Value;
        });
        return r == "ok" ? "ok:" + id.Value : r;
    }
    static int IdDe(string r) { return int.Parse(r.Substring(3), CultureInfo.InvariantCulture); }
    static byte[] VersionDe(int id)
    {
        using (var cn = Abrir(Base)) using (var c = new SqlCommand("SELECT CONVERT(binary(8), Version) FROM inc.Incidente WHERE IdIncidente = " + id, cn))
            return (byte[])c.ExecuteScalar();
    }
    static string Actualizar(string actor, int id, string titulo)
    {
        var v = VersionDe(id);
        return Llamar("inc.usp_Incidente_Actualizar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor); P(c, "@IdIncidente", SqlDbType.Int, id);
            c.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = v;
            Texto(c, "@Titulo", titulo);
            c.Parameters.Add("@Descripcion", SqlDbType.NVarChar, -1).Value = DBNull.Value;
            Texto(c, "@ImpactoNegocio", null);
            Salida(c, "@VersionNueva", SqlDbType.Binary, 8);
        });
    }
    static string AsignarInc(string actor, int id, string usuario, string rol)
    {
        var v = VersionDe(id);
        return Llamar("inc.usp_Incidente_Asignar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor); P(c, "@IdIncidente", SqlDbType.Int, id);
            c.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = v;
            Texto(c, "@Usuario", usuario);
            c.Parameters.Add("@Rol", SqlDbType.VarChar, 30).Value = rol;
            Salida(c, "@VersionNueva", SqlDbType.Binary, 8);
        });
    }
    // Detalle: "-" si no lo ve; si lo ve, Editar/Asignar/resultados.
    static string Detalle(string actor, int id)
    {
        var r = Llamar("inc.usp_Incidente_Detalle", delegate (SqlCommand c) { Texto(c, "@Actor", actor); P(c, "@IdIncidente", SqlDbType.Int, id); });
        if (r != "ok") return r;
        var t = Resultado.Tables[0];
        if (t.Rows.Count == 0) return "-";
        return "E" + t.Rows[0]["PuedeEditar"] + "A" + t.Rows[0]["PuedeAsignar"] + "/" + Resultado.Tables.Count;
    }
    static string Campo(string actor, int id, string campo)
    {
        Llamar("inc.usp_Incidente_Detalle", delegate (SqlCommand c) { Texto(c, "@Actor", actor); P(c, "@IdIncidente", SqlDbType.Int, id); });
        return Convert.ToString(Resultado.Tables[0].Rows[0][campo], CultureInfo.InvariantCulture);
    }
    // Lista del sitio (KPIs): ids y el resumen.
    static string Listar(string actor, string tipo)
    {
        var r = Llamar("inc.usp_Incidente_Listar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor);
            foreach (var n in new[] { "@Severidades", "@Estados", "@Categorias" })
            {
                var t = new DataTable(); t.Columns.Add("Clave", typeof(string));
                var p = c.Parameters.Add(n, SqlDbType.Structured); p.TypeName = "inc.ClaveTipo"; p.Value = t;
            }
            if (tipo != null) c.Parameters.Add("@TipoRegistro", SqlDbType.VarChar, 12).Value = tipo;
        });
        if (r != "ok") return r;
        var ids = string.Join(",", Resultado.Tables[0].Rows.Cast<DataRow>().Select(x => Convert.ToString(x["IdIncidente"], CultureInfo.InvariantCulture)).OrderBy(x => x));
        var s = Resultado.Tables[1].Rows[0];
        return ids + "|" + s["Total"] + "/" + s["Activos"] + "/" + s["Criticos"] + "/" + s["Altos"] + "/" + s["Resueltos7"];
    }
    static string HistListar(string actor, string tipo, string texto)
    {
        var r = Llamar("inc.usp_Historico_Listar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor);
            P(c, "@Desde", SqlDbType.Date, new DateTime(2026, 1, 1)); P(c, "@Hasta", SqlDbType.Date, new DateTime(2026, 12, 31));
            Texto(c, "@Texto", texto); P(c, "@Pagina", SqlDbType.Int, 1); P(c, "@OffsetMin", SqlDbType.Int, -360);
            if (tipo != null) c.Parameters.Add("@TipoRegistro", SqlDbType.VarChar, 12).Value = tipo;
        });
        if (r != "ok") return r;
        return string.Join(",", Resultado.Tables[0].Rows.Cast<DataRow>().Select(x => ((bool)x["Captura"] ? "C" : "X") + x["IncidenteId"]));
    }
    static string Exportar(string actor, string tipo)
    {
        var r = Llamar("inc.usp_Historico_Exportar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor);
            P(c, "@Desde", SqlDbType.Date, new DateTime(2026, 1, 1)); P(c, "@Hasta", SqlDbType.Date, new DateTime(2026, 12, 31));
            Texto(c, "@Texto", null); P(c, "@OffsetMin", SqlDbType.Int, -360);
            if (tipo != null) c.Parameters.Add("@TipoRegistro", SqlDbType.VarChar, 12).Value = tipo;
        });
        if (r != "ok") return r;
        return string.Join(",", Resultado.Tables[0].Rows.Cast<DataRow>().Select(x => ((bool)x["Captura"] ? "C" : "X") + x["IncidenteId"]))
               + "/" + Resultado.Tables.Count;
    }
    static string HistDetalle(string actor, int id)
    {
        var r = Llamar("inc.usp_Historico_Detalle", delegate (SqlCommand c) { Texto(c, "@Actor", actor); P(c, "@IncidenteId", SqlDbType.Int, id); });
        if (r != "ok") return r;
        return Resultado.Tables.Cast<DataTable>().Any(t => t.Columns.Contains("BitacoraIM")) ? "con bitacora" : "sin bitacora";
    }

    // Todo lo que un rol ve, leido como el sitio. Debe ser igual antes y despues de 63.
    static string Foto(string actor, int[] ids)
    {
        var partes = new List<string> { Listar(actor, null), HistListar(actor, null, null), Exportar(actor, null) };
        foreach (var id in ids) partes.Add(id + ":" + Detalle(actor, id));
        return string.Join(" ; ", partes);
    }

    static int Correr(IHttpHandler h, string cuenta, string query, out string cuerpo)
    {
        var sw = new StringWriter();
        var ctx = new HttpContext(new HttpRequest("x", "http://localhost/handlers/x.ashx", query), new HttpResponse(sw));
        ctx.User = new GenericPrincipal(new GenericIdentity(cuenta, "Negotiate"), new string[0]);
        HttpContext.Current = ctx;
        h.ProcessRequest(ctx);
        cuerpo = Regex.Unescape(sw.ToString());
        HttpContext.Current = null;
        return ctx.Response.StatusCode;
    }

    public static int Main()
    {
        var exe = Process.GetCurrentProcess().MainModule.FileName;
        if (Environment.GetEnvironmentVariable("SUP_BASE") == null)
        {
            var db = "GestionAdminPrueba_Sup" + DateTime.Now.Ticks % 100000;
            File.WriteAllText(exe + ".config",
                "<?xml version=\"1.0\"?><configuration><connectionStrings><add name=\"TicketsProactivanet\" connectionString=\"" +
                Servidor + "Database=" + db + ";Pooling=false;\" /></connectionStrings></configuration>");
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Environment.CurrentDirectory };
            psi.EnvironmentVariables["SUP_BASE"] = db;
            var p = Process.Start(psi);
            p.WaitForExit();
            File.Delete(exe + ".config");
            return p.ExitCode;
        }
        Base = Environment.GetEnvironmentVariable("SUP_BASE");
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
        // ---- M migraciones hasta 62
        Preparar();
        foreach (var m in new[] { "51_incidentes.sql", "51_incidentes_permisos.sql", "52_incidentes_historico.sql", "53_autorizacion_central.sql",
                                  "54_incidentes_autorizacion_central.sql", "55_rol_gestor_iniciativas.sql", "56_incidentes_quitar_roles_viejos.sql",
                                  "57_incidentes_historico_pagina_bitacora.sql", "58_incidentes_historico_indicadores.sql", "59_incidentes_captura_excel.sql",
                                  "60_incidentes_historico_filtros.sql", "61_incidentes_historico_exportar.sql" })
            Check("M " + m, "sin error", Script(m));
        Check("M 63 antes de 62 se niega", true, Script("63_incidentes_supervisor.sql").StartsWith("50000:Migracion 63: 2 de los 9"));
        Check("M ... sin tocar nada", "0/0", Uno("SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente') AND name = N'TipoRegistro'") + "/" +
              Uno("SELECT COUNT(*) FROM adm.RolModulo WHERE Codigo = 'SUPERVISOR'"));
        Check("M 62_incidentes_vista_unica.sql", "sin error", Script("62_incidentes_vista_unica.sql"));
        Exec(Base, "DENY SELECT ON SCHEMA::crit TO [PROACTIVANETAD];");
        using (var cn = Abrir(Base))
        {
            Exec(cn, "EXEC sys.sp_set_session_context N'adm_inicializar_global', N'" + Global + "';");
            Exec(cn, "EXEC adm.usp_Autorizacion_Inicializar @Usuario = N'" + Global + "', @Motivo = N'prueba';");
        }
        Check("prep LECTOR", "ok", Asignar(Global, Lector, new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }));
        Check("prep RESPONDEDOR", "ok", Asignar(Global, Resp, new[] { "INCIDENTES" }, new[] { "INCIDENTES.RESPONDEDOR" }));
        Check("prep COORDINADOR", "ok", Asignar(Global, Coord, new[] { "INCIDENTES" }, new[] { "INCIDENTES.COORDINADOR" }));
        Check("prep ADMIN del modulo", "ok", Asignar(Global, Admin, new[] { "INCIDENTES" }, new[] { "INCIDENTES.ADMIN" }));
        Check("prep sin 63 no existe SUPERVISOR (51705)", "51705", Asignar(Global, Sup, new[] { "INCIDENTES" }, new[] { "INCIDENTES.SUPERVISOR" }));

        // Datos del equipo antes de 63: normal, restringido con participante, con bitacora.
        var a = Crear(Coord, "RED", false, null, "Equipo normal");
        var b = Crear(Coord, "SEGURIDAD", false, null, "Equipo restringido");
        var c = Crear(Admin, "POS", false, "NotaCapturadoXYZ", "Equipo con bitacora");
        Check("prep altas del equipo", "ok/ok/ok", a.Substring(0, 2) + "/" + b.Substring(0, 2) + "/" + c.Substring(0, 2));
        int idA = IdDe(a), idB = IdDe(b), idC = IdDe(c);
        Check("prep RESPONDEDOR en el restringido", "ok", AsignarInc(Coord, idB, Resp, "RESPONSABLE"));
        var ids = new[] { idA, idB, idC };

        // ---- K sitio nuevo sin 63
        string json;
        AccesoIncidentes.LeerAjuste = delegate (string clave) { return "true"; };
        Check("K sin 63: KPIs por omision siguen", 200, Correr(new IncidentesLista(), Lector, "", out json));
        Check("K sin 63: KPIs de supervisores = 501", 501, Correr(new IncidentesLista(), Lector, "registro=SUPERVISOR", out json));
        Check("K sin 63: lista unica sin filtro sigue", 200, Correr(new IncidentesHistoricoLista(), Lector, "desde=2026-01-01&hasta=2026-12-30", out json));
        Check("K sin 63: lista unica con registro = 501", 501, Correr(new IncidentesHistoricoLista(), Lector, "desde=2026-01-01&hasta=2026-12-30&registro=INCIDENTES", out json));
        Check("K sin 63: descarga con registro = 501", 501, Correr(new IncidentesHistoricoExportar(), Lector, "desde=2026-01-01&hasta=2026-12-30&registro=SUPERVISOR", out json));

        var antes = Equipo.ToDictionary(q => q, q => Foto(q, ids));

        // ---- M 63, R 63R limpio y 63 otra vez
        Check("M 63 sin aprobacion fuera de LocalDB: la guarda existe", true, File.ReadAllText(Path.Combine("sql", "63_incidentes_supervisor.sql")).Contains("aprobar_migracion', N'63'"));
        Check("M 63", "sin error", Script("63_incidentes_supervisor.sql"));
        Check("M 63 otra vez se niega", true, Script("63_incidentes_supervisor.sql").StartsWith("50000:Migracion 63: 9 de los 9"));
        Check("M lo ya capturado queda INCIDENTES", "3/3", Uno("SELECT CONVERT(varchar(9), COUNT(*)) + '/' + CONVERT(varchar(9), SUM(CASE WHEN TipoRegistro = 'INCIDENTES' THEN 1 ELSE 0 END)) FROM inc.Incidente"));
        Check("R 63R recien aplicada", "sin error", Script("63_incidentes_supervisor_rollback.sql"));
        Check("R 63R: sin columna, trigger ni rol", "0/0/0", Uno("SELECT CONVERT(varchar(9), COUNT(*)) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente') AND name = N'TipoRegistro'") + "/" +
              Uno("SELECT COUNT(*) FROM sys.triggers WHERE name = N'tr_Incidente_TipoRegistro'") + "/" + Uno("SELECT COUNT(*) FROM adm.RolModulo WHERE Codigo = 'SUPERVISOR'"));
        Check("R 63R otra vez se niega", true, Script("63_incidentes_supervisor_rollback.sql").StartsWith("50000:Rollback 63: sql/63 no esta aplicada"));
        Check("R tras 63R todo como antes (equipo)", string.Join("\n", Equipo.Select(q => antes[q])), string.Join("\n", Equipo.Select(q => Foto(q, ids))));
        Check("R 63 de nuevo", "sin error", Script("63_incidentes_supervisor.sql"));

        // ---- U5 los roles de antes no cambian
        foreach (var q in Equipo) Check("U5 " + q + ": lo mismo que antes de 63", antes[q], Foto(q, ids));

        // ---- roles de supervisor
        Check("prep SUPERVISOR", "ok", Asignar(Global, Sup, new[] { "INCIDENTES" }, new[] { "INCIDENTES.SUPERVISOR" }));
        Check("prep SUPERVISOR 2", "ok", Asignar(Global, Sup2, new[] { "INCIDENTES" }, new[] { "INCIDENTES.SUPERVISOR" }));
        Check("prep SUPERVISOR con VER_RESTRINGIDOS", "ok", Asignar(Global, SupVer, new[] { "INCIDENTES" }, new[] { "INCIDENTES.SUPERVISOR", "INCIDENTES.VER_RESTRINGIDOS" }));
        Check("prep SUPERVISOR y COORDINADOR a la vez = 51713", "51713", Asignar(Global, Nadie, new[] { "INCIDENTES" }, new[] { "INCIDENTES.SUPERVISOR", "INCIDENTES.COORDINADOR" }));
        Check("prep el ADMIN del modulo asigna SUPERVISOR", "ok", Asignar(Admin, @"SORIANA\T_SUP3", new[] { "INCIDENTES" }, new[] { "INCIDENTES.SUPERVISOR" }));
        Check("P el rol que ve el sitio", "SUPERVISOR", AccesoModulo.RolEnIncidentes(AccesoModulo.Fuente.De(Sup)).Rol);

        // ---- S alta
        var s1 = Crear(Sup, "RED", false, null, "Supervisor uno");
        var s2 = Crear(Sup2, "POS", false, null, "Supervisor dos");
        Check("S supervisor registra", "ok/ok", s1.Substring(0, 2) + "/" + s2.Substring(0, 2));
        int idS1 = IdDe(s1), idS2 = IdDe(s2);
        Check("S queda SUPERVISOR con quien lo registro", "SUPERVISOR/" + Sup, Campo(Coord, idS1, "TipoRegistro") + "/" + Campo(Coord, idS1, "CreadoPor"));
        var g = Crear(Global, "RED", false, null, "Global");
        var d = Crear(Coord, "RED", false, null, "Equipo despues");
        Check("S equipo y ADM global registran INCIDENTES", "INCIDENTES/INCIDENTES", Campo(Coord, IdDe(g), "TipoRegistro") + "/" + Campo(Coord, IdDe(d), "TipoRegistro"));
        Check("S supervisor con bitacora = 51655", "51655", Crear(Sup, "RED", false, "intento", "x"));
        Check("S supervisor restringido = 51656", "51656", Crear(Sup, "RED", true, null, "x"));
        Check("S supervisor categoria de seguridad = 51656", "51656", Crear(Sup, "SEGURIDAD", false, null, "x"));
        Check("S LECTOR no registra = 51601", "51601", Crear(Lector, "RED", false, null, "x"));
        Check("S RESPONDEDOR no registra = 51601", "51601", Crear(Resp, "RED", false, null, "x"));
        Check("S sin rol no registra = 51601", "51601", Crear(Nadie, "RED", false, null, "x"));
        Check("S nada quedo de los rechazos", "7", Uno("SELECT COUNT(*) FROM inc.Incidente"));

        // ---- U1 TipoRegistro no cambia
        Check("U1 UPDATE a mano (dbo) = 51659", "51659", ComoDbo("UPDATE inc.Incidente SET TipoRegistro = 'INCIDENTES' WHERE IdIncidente = " + idS1));
        Check("U1 UPDATE en lote (dbo) = 51659", "51659", ComoDbo("UPDATE inc.Incidente SET TipoRegistro = CASE TipoRegistro WHEN 'SUPERVISOR' THEN 'INCIDENTES' ELSE 'SUPERVISOR' END"));
        Check("U1 UPDATE al mismo valor y de otras columnas si (dbo)", "ok", ComoDbo("UPDATE inc.Incidente SET TipoRegistro = TipoRegistro, Descripcion = Descripcion WHERE IdIncidente = " + idS1));
        Check("U1 la cuenta del sitio no escribe la tabla (229)", "229", ComoSitio("UPDATE inc.Incidente SET TipoRegistro = 'INCIDENTES' WHERE IdIncidente = " + idS1));
        Check("U1 la cuenta del sitio no lee la tabla (229)", "229", ComoSitio("SELECT TOP 1 TipoRegistro FROM inc.Incidente"));
        Check("U1 la cuenta del sitio no deshabilita el trigger", true, ComoSitio("DISABLE TRIGGER inc.tr_Incidente_TipoRegistro ON inc.Incidente") != "ok");

        // ---- U7 / U2 el equipo edita y asigna registros de supervisor
        Check("U7 COORDINADOR edita un registro de supervisor", "ok", Actualizar(Coord, idS1, "Editado por coordinador"));
        Check("U7 ADMIN edita un registro de supervisor", "ok", Actualizar(Admin, idS2, "Editado por admin"));
        Check("U7 COORDINADOR asigna en un registro de supervisor", "ok", AsignarInc(Coord, idS1, Resp, "RESPONSABLE"));
        Check("U7 ... y asigna a un supervisor ahi", "ok", AsignarInc(Coord, idS1, Sup2, "APOYO"));
        Check("U1/U2 tras editar y asignar: sigue SUPERVISOR, mismo autor, modifico el coordinador",
              "SUPERVISOR/" + Sup + "/" + Coord, Campo(Coord, idS1, "TipoRegistro") + "/" + Campo(Coord, idS1, "CreadoPor") + "/" + Campo(Coord, idS1, "ModificadoPor"));
        Check("U2 participantes aparte (responsable y apoyo)", "RESPONSABLE:" + Resp + ",APOYO:" + Sup2,
              string.Join(",", Resultado.Tables[2].Rows.Cast<DataRow>().Select(x => x["Rol"] + ":" + x["Usuario"])));
        Check("U7 COORDINADOR y ADMIN ven PuedeEditar/PuedeAsignar en registros de supervisor", "E1A1/E1A1",
              Detalle(Coord, idS1).Substring(0, 4) + "/" + Detalle(Admin, idS2).Substring(0, 4));

        // ---- E supervisor edita lo de supervisores, nada del equipo
        Check("E supervisor edita el suyo", "ok", Actualizar(Sup, idS1, "Editado por supervisor"));
        Check("E supervisor edita el de otro supervisor", "ok", Actualizar(Sup, idS2, "Editado por otro supervisor"));
        Check("E supervisor no edita uno del equipo = 51601", "51601", Actualizar(Sup, idA, "x"));
        Check("E otro supervisor tampoco = 51601", "51601", Actualizar(Sup2, idA, "x"));
        Check("E supervisor no asigna = 51601", "51601", AsignarInc(Sup, idS2, Sup2, "APOYO"));
        Check("E asignar un supervisor a un registro del equipo = 51658", "51658", AsignarInc(Coord, idA, Sup, "APOYO"));
        Check("E el registro del equipo no cambio", "Equipo normal/0", Campo(Coord, idA, "Titulo") + "/" + Uno("SELECT COUNT(*) FROM inc.IncidenteParticipante WHERE IdIncidente = " + idA));
        Check("E detalle: supervisor puede editar lo de supervisores, no lo del equipo; nunca asignar", "E1A0/E0A0",
              Detalle(Sup, idS2).Substring(0, 4) + "/" + Detalle(Sup, idA).Substring(0, 4));
        Check("E LECTOR sigue sin editar registros de supervisor = 51601", "51601", Actualizar(Lector, idS1, "x"));
        Check("E RESPONDEDOR edita el de supervisor donde participa (regla de siempre)", "ok", Actualizar(Resp, idS1, "Editado por respondedor"));
        Check("E RESPONDEDOR no edita uno donde no participa = 51601", "51601", Actualizar(Resp, idS2, "x"));
        Check("E sigue SUPERVISOR tras todas las ediciones", "SUPERVISOR/SUPERVISOR", Campo(Coord, idS1, "TipoRegistro") + "/" + Campo(Coord, idS2, "TipoRegistro"));

        // ---- U4 restringidos
        // Un registro de supervisor restringido no lo crea el sitio (51656); se
        // simula a mano para probar que su autor tampoco lo ve sin el permiso.
        var sr = Crear(Sup, "RED", false, null, "Supervisor luego restringido");
        int idSR = IdDe(sr);
        Exec(Base, "UPDATE inc.Incidente SET Restringido = 1 WHERE IdIncidente = " + idSR);
        var folioB = Uno("SELECT Folio FROM inc.Incidente WHERE IdIncidente = " + idB);
        Check("U4 supervisor: detalle de restringido del equipo vacio (404)", "-", Detalle(Sup, idB));
        Check("U4 supervisor: ni el restringido que registro", "-", Detalle(Sup, idSR));
        Check("U4 supervisor: lista unica sin restringidos", false, HistListar(Sup, null, null).Split(',').Contains("C" + idB) || HistListar(Sup, null, null).Split(',').Contains("C" + idSR));
        Check("U4 supervisor: busqueda por folio del restringido vacia", "", HistListar(Sup, null, folioB));
        Check("U4 supervisor: descarga sin restringidos", false, Exportar(Sup, null).Split('/')[0].Split(',').Contains("C" + idB) || Exportar(Sup, null).Split('/')[0].Split(',').Contains("C" + idSR));
        Check("U4 supervisor: KPIs del equipo no cuentan el restringido", false, Listar(Sup, null).Split('|')[0].Split(',').Contains(idB.ToString(CultureInfo.InvariantCulture)));
        Check("U4 supervisor: KPIs de supervisores no cuentan el suyo restringido", false, Listar(Sup, "SUPERVISOR").Split('|')[0].Split(',').Contains(idSR.ToString(CultureInfo.InvariantCulture)));
        Check("U4 supervisor: editar el restringido = 51620 (no existe)", "51620", Actualizar(Sup, idSR, "x"));
        Check("U4 handler detalle: 404", 404, Correr(new IncidentesDetalle(), Sup, "id=" + idB, out json));
        Check("U4 handler detalle: sin datos", false, json.Contains("Equipo restringido"));
        Check("U4 con VER_RESTRINGIDOS: detalle", true, Detalle(SupVer, idB).StartsWith("E0A0"));
        Check("U4 con VER_RESTRINGIDOS: lista, busqueda y descarga", "True/C" + idB + "/True",
              HistListar(SupVer, null, null).Split(',').Contains("C" + idB) + "/" + HistListar(SupVer, null, folioB) + "/" + Exportar(SupVer, null).Split('/')[0].Split(',').Contains("C" + idB));
        Check("U4 RESPONDEDOR participante sigue viendo su restringido (regla de siempre)", true, Detalle(Resp, idB).StartsWith("E1"));

        // ---- U6 bitacora IM
        Check("U6 supervisor: detalle capturado con bitacora sin el 5o resultado", "E0A0/4", Detalle(Sup, idC));
        Check("U6 COORDINADOR si la recibe", "E1A1/5", Detalle(Coord, idC));
        Check("U6 supervisor: detalle del Excel sin bitacora; COORDINADOR con ella", "sin bitacora/con bitacora", HistDetalle(Sup, 1) + "/" + HistDetalle(Coord, 1));
        Check("U6 supervisor: descarga sin el resultado de bitacora", true, Exportar(Sup, null).EndsWith("/1"));
        Check("U6 COORDINADOR: descarga con bitacora", true, Exportar(Coord, null).EndsWith("/2"));
        Check("U6 la cuenta del sitio no lee inc.IncidenteBitacora (229)", "229", ComoSitio("SELECT * FROM inc.IncidenteBitacora"));
        Check("U6 handler detalle del Excel con parametros inventados: sin bitacora", 200, Correr(new IncidentesHistoricoDetalle(), Sup, "id=1&bitacora=1&verBitacora=true&rol=ADMIN", out json));
        Check("U6 ... nada de la nota", false, json.Contains("NotaPrivadaXYZ") || json.Contains("\"BitacoraIM\""));
        Check("U6 handler detalle capturado: sin bitacora", 200, Correr(new IncidentesDetalle(), Sup, "id=" + idC + "&bitacora=1", out json));
        Check("U6 ... nada de la nota", false, json.Contains("NotaCapturadoXYZ"));
        Check("U6 handler descarga: bitacora false", 200, Correr(new IncidentesHistoricoExportar(), Sup, "desde=2026-01-01&hasta=2026-12-30&bitacora=1", out json));
        Check("U6 ... sin notas", true, json.Contains("\"bitacora\":false") && !json.Contains("NotaPrivadaXYZ") && !json.Contains("NotaCapturadoXYZ"));
        Check("U6 permiso de la sesion: verBitacoraHistorica false", false, PermisosIncidentes.Puede("SUPERVISOR", AccionIncidentes.VerBitacoraHistorica));

        // ---- U8 KPIs y filtros
        var equipoAhora = Listar(Lector, null);
        var equipoAntes = antes[Lector].Split(new[] { " ; " }, StringSplitOptions.None)[0];
        Check("U8 KPIs del equipo por omision: los de antes mas lo que registro el equipo despues", true,
              equipoAhora.StartsWith(string.Join(",", new[] { idA, idC, IdDe(g), IdDe(d) }.Select(x => x.ToString(CultureInfo.InvariantCulture)).OrderBy(x => x)) + "|4/"));
        Check("U8 los KPIs del equipo no cuentan registros de supervisor", false, equipoAhora.Split('|')[0].Split(',').Contains(idS1.ToString(CultureInfo.InvariantCulture)));
        Check("U8 KPIs @TipoRegistro = INCIDENTES igual que sin el", equipoAhora, Listar(Lector, "INCIDENTES"));
        Check("U8 KPIs de supervisores: solo sus registros", string.Join(",", new[] { idS1, idS2 }.Select(x => x.ToString(CultureInfo.InvariantCulture)).OrderBy(x => x)) + "|2/2/0/0/0", Listar(Lector, "SUPERVISOR"));
        Check("U8 tipo invalido = 51657", "51657", Listar(Lector, "OTRO"));
        Check("U8 lista unica SUPERVISOR: solo capturados de supervisor", true, HistListar(Lector, "SUPERVISOR", null).Split(',').All(x => x == "C" + idS1 || x == "C" + idS2) && HistListar(Lector, "SUPERVISOR", null).Split(',').Length == 2);
        Check("U8 lista unica INCIDENTES: Excel y equipo, sin supervisor", false, HistListar(Lector, "INCIDENTES", null).Split(',').Contains("C" + idS1));
        Check("U8 lista unica INCIDENTES trae el Excel", true, HistListar(Lector, "INCIDENTES", null).Split(',').Contains("X1"));
        Check("U8 lista unica sin filtro: las dos", true, HistListar(Lector, null, null).Split(',').Contains("C" + idS1) && HistListar(Lector, null, null).Split(',').Contains("X1"));
        Check("U8 lista unica tipo invalido = 51657", "51657", HistListar(Lector, "OTRO", null));
        Check("U8 descarga SUPERVISOR: solo supervisor, sin bitacora (LECTOR)", "C" + idS1 + ",C" + idS2 + "/1", Exportar(Lector, "SUPERVISOR"));
        Check("U8 descarga: columna TipoRegistro", "SUPERVISOR", Convert.ToString(Resultado.Tables[0].Rows[0]["TipoRegistro"], CultureInfo.InvariantCulture));
        Check("U8 handler KPIs supervisores: sin Excel y marcado", 200, Correr(new IncidentesLista(), Lector, "registro=SUPERVISOR", out json));
        Check("U8 ... ", true, json.Contains("\"Excel\":null") && json.Contains("\"TipoRegistro\":\"SUPERVISOR\"") && json.Contains("\"Total\":2"));
        Check("U8 handler KPIs por omision: con Excel, del equipo", 200, Correr(new IncidentesLista(), Lector, "", out json));
        Check("U8 ... ", true, !json.Contains("\"Excel\":null") && json.Contains("\"TipoRegistro\":\"INCIDENTES\""));
        Check("U8 handler registro invalido = 400", 400, Correr(new IncidentesLista(), Lector, "registro=TODOS", out json));
        Check("U8 handler lista unica registro invalido = 400", 400, Correr(new IncidentesHistoricoLista(), Lector, "desde=2026-01-01&hasta=2026-12-30&registro=x", out json));
        Check("U8 handler lista unica SUPERVISOR", 200, Correr(new IncidentesHistoricoLista(), Lector, "desde=2026-01-01&hasta=2026-12-30&registro=supervisor", out json));
        Check("U8 ... ", true, json.Contains("\"Total\":2") && json.Contains("\"TipoRegistro\":\"SUPERVISOR\""));

        // ---- P permisos de la pagina
        Check("P SUPERVISOR: ver, crear, actualizar; no asignar, roles ni bitacora", "True/True/True/False/False/False",
              string.Join("/", new[] { AccionIncidentes.Ver, AccionIncidentes.Crear, AccionIncidentes.Actualizar, AccionIncidentes.Asignar, AccionIncidentes.AdministrarRoles, AccionIncidentes.VerBitacoraHistorica }
                  .Select(x => PermisosIncidentes.Puede("SUPERVISOR", x).ToString())));
        Check("P los demas roles como antes", "LECTOR:100000|RESPONDEDOR:101000|COORDINADOR:111101|ADMIN:111111",
              string.Join("|", new[] { "LECTOR", "RESPONDEDOR", "COORDINADOR", "ADMIN" }.Select(r => r + ":" + string.Concat(
                  new[] { AccionIncidentes.Ver, AccionIncidentes.Crear, AccionIncidentes.Actualizar, AccionIncidentes.Asignar, AccionIncidentes.AdministrarRoles, AccionIncidentes.VerBitacoraHistorica }
                      .Select(x => PermisosIncidentes.Puede(r, x) ? "1" : "0")))));
        Check("P errores 51655/51656 = 403; 51657/51658/51659 = 400", "403/403/400/400/400",
              string.Join("/", new[] { 51655, 51656, 51657, 51658, 51659 }.Select(n => IncidentesContrato.DesdeNumero(n, "x").Estado)));

        // ---- R 63R con datos de supervisor se niega sin tocar nada
        var r63 = Script("63_incidentes_supervisor_rollback.sql");
        Check("R 63R con registros de supervisor se niega", true, r63.StartsWith("50000:Rollback 63: hay 3 registros de supervisor"));
        Check("R ... y no toco nada", "3/1/1", Uno("SELECT COUNT(*) FROM inc.Incidente WHERE TipoRegistro = 'SUPERVISOR'") + "/" +
              Uno("SELECT COUNT(*) FROM sys.triggers WHERE name = N'tr_Incidente_TipoRegistro'") + "/" + Uno("SELECT COUNT(*) FROM adm.RolModulo WHERE Codigo = 'SUPERVISOR'"));
    }
}
