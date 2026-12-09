// Puerta de despliegue de sql/63 contra una base DESECHABLE de SQL Server
// LocalDB (GestionAdminPrueba_Dsp<n>, exenta de aprobacion; se borra al
// final). Nunca toca la VM, QA ni Tickets_Proactivanet.
//
// Reproduce el paso intermedio del despliegue: la VM con el sitio de sql/62
// (commit 7bbfbcb) y la base con 51..62; se aplica 63 ANTES de subir el
// sitio nuevo. Por eso se compila contra App_Code y handlers de 7bbfbcb, no
// contra los del checkout (que ya saben de sql/63).
//
//   S   el sitio de 62 responde lo mismo antes y despues de 63 (sesion, KPIs,
//       lista unica, filtro, detalle capturado y del Excel, descarga), para
//       LECTOR, RESPONDEDOR, COORDINADOR, ADMIN, ADM global, ve restringidos
//       y sin rol; registra y edita igual (y lo suyo queda INCIDENTES).
//   D   63 no cambia datos ni permisos: cada tabla de inc, adm, crit y dbo
//       igual (fuera de la columna nueva y la fila del rol nuevo), los mismos
//       GRANT/DENY y miembros de roles, y solo cambian los 9 objetos de 63.
//   R   63R deshace 63 y conserva todo: lo capturado antes y despues de 63,
//       ediciones, participantes y asignaciones de roles; los 9 objetos
//       vuelven a su huella de 62. 62R no corre con 63 puesta; tras 63R si
//       (orden: 63R y luego 62R) y no toca datos.
//   X   el sitio de 62 con una cuenta SUPERVISOR: sin rol (no ve ni hace
//       nada); con una asignacion SUPERVISOR, 63R se niega sin tocar nada.
//
// Compilar (C# 5) y correr con cwd = raiz del repo, con los fuentes de 7bbfbcb:
//   git archive 7bbfbcb App_Code handlers | tar -x -C <dir62>
//   csc /nologo /target:library /out:adm62.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll <dir62>\App_Code\*.cs
//   (los .ashx de <dir62> sin su primera linea, <%@ WebHandler %>, como h_*.cs)
//   csc /nologo /out:Dsp.exe /r:adm62.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll tools\tests\IncidentesSitio62ConSql63SqlLocalDbSmoke.cs h_*.cs
//   Dsp.exe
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

public static class IncidentesSitio62ConSql63SqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    const string Global = @"SORIANA\T_ADM";
    const string Lector = @"SORIANA\T_LECTOR";
    const string Resp = @"SORIANA\T_RESP";
    const string Coord = @"SORIANA\T_COORD";
    const string Admin = @"SORIANA\T_INCADM";
    const string LectorVer = @"SORIANA\T_LECTORVER";
    const string Lector2 = @"SORIANA\T_LECTOR2";
    const string Sup = @"SORIANA\T_SUP";
    const string Nadie = @"SORIANA\T_NADIE";
    static readonly string[] Cuentas = { Lector, Resp, Coord, Admin, Global, LectorVer, Nadie };
    static readonly string[] Objetos63 = { "inc.tvf_Acceso", "inc.usp_Incidente_Crear", "inc.usp_Incidente_Detalle", "inc.usp_Incidente_Listar",
        "inc.usp_Incidente_Sugerencias", "inc.usp_Incidente_Actualizar", "inc.usp_Incidente_Asignar", "inc.usp_Historico_Listar", "inc.usp_Historico_Exportar" };

    static string Base;
    static int fallos = 0, pasados = 0;

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado, CultureInfo.InvariantCulture);
        var o = Convert.ToString(obtenido, CultureInfo.InvariantCulture);
        var ok = e == o; if (ok) pasados++; else fallos++;
        if (!ok && e.Length + o.Length > 600)
        {
            // Respuestas largas del sitio: solo alrededor de la primera diferencia.
            int i = 0; while (i < e.Length && i < o.Length && e[i] == o[i]) i++;
            int d = Math.Max(0, i - 120);
            e = "..." + e.Substring(d, Math.Min(300, e.Length - d)); o = "..." + o.Substring(d, Math.Min(300, o.Length - d));
        }
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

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


    // ------------------------------------------------ foto de la base
    // Por tabla: huella SHA2 de todas sus filas (todas las columnas, en orden),
    // sin TipoRegistro (la columna de 63) ni la fila del rol SUPERVISOR: lo
    // demas debe quedar identico. Mas permisos, miembros de roles y objetos.
    static Dictionary<string, string> Estado()
    {
        var d = new Dictionary<string, string>();
        var tablas = new List<string[]>();
        using (var cn = Abrir(Base))
        using (var c = new SqlCommand(@"SELECT s.name, t.name, STUFF((SELECT N',' + QUOTENAME(co.name) FROM sys.columns AS co
                     WHERE co.object_id = t.object_id AND NOT (s.name = N'inc' AND t.name = N'Incidente' AND co.name = N'TipoRegistro')
                     ORDER BY co.column_id FOR XML PATH('')), 1, 1, N'')
             FROM sys.tables AS t JOIN sys.schemas AS s ON s.schema_id = t.schema_id ORDER BY s.name, t.name", cn))
        using (var r = c.ExecuteReader())
            while (r.Read()) tablas.Add(new[] { r.GetString(0), r.GetString(1), r.GetString(2) });
        foreach (var t in tablas)
        {
            var nombre = t[0] + "." + t[1];
            var filtro = nombre == "adm.RolModulo" ? " WHERE Codigo <> 'SUPERVISOR'" : "";
            d["T " + nombre] = Uno("SELECT CONVERT(varchar(9), COUNT(*)) FROM " + QuoteNombre(t) + filtro) + " filas " +
                Uno("SELECT CONVERT(varchar(64), HASHBYTES('SHA2_256', (SELECT " + t[2] + " FROM " + QuoteNombre(t) + filtro +
                    " ORDER BY " + t[2] + " FOR XML RAW, BINARY BASE64)), 2)");
        }
        d["P permisos"] = Uno(@"SELECT CONVERT(varchar(64), HASHBYTES('SHA2_256', (
            SELECT p.class_desc, Objeto = CASE p.class WHEN 1 THEN OBJECT_SCHEMA_NAME(p.major_id) + N'.' + OBJECT_NAME(p.major_id)
                                                       WHEN 3 THEN SCHEMA_NAME(p.major_id) ELSE CONVERT(nvarchar(20), p.major_id) END,
                   p.minor_id, Quien = pr.name, p.permission_name, p.state_desc
            FROM sys.database_permissions AS p JOIN sys.database_principals AS pr ON pr.principal_id = p.grantee_principal_id
            ORDER BY 1, 2, 3, 4, 5, 6 FOR XML RAW)), 2)");
        d["P miembros"] = Uno(@"SELECT CONVERT(varchar(64), HASHBYTES('SHA2_256', (
            SELECT Rol = r.name, Miembro = m.name FROM sys.database_role_members AS x
            JOIN sys.database_principals AS r ON r.principal_id = x.role_principal_id
            JOIN sys.database_principals AS m ON m.principal_id = x.member_principal_id ORDER BY 1, 2 FOR XML RAW)), 2)");
        using (var cn = Abrir(Base))
        using (var c = new SqlCommand(@"SELECT SCHEMA_NAME(o.schema_id) + N'.' + o.name, o.type, OBJECT_DEFINITION(o.object_id)
             FROM sys.objects AS o WHERE o.is_ms_shipped = 0", cn))
        using (var r = c.ExecuteReader())
            while (r.Read())
                d["O " + r.GetString(0)] = r.GetString(1).Trim() + " " + (r.IsDBNull(2) ? "" : Cuerpo(r.GetString(0), r.GetString(2)));
        return d;
    }

    // Como la huella de las migraciones: desde "PROCEDURE|FUNCTION|TRIGGER
    // nombre" y sin blancos. Lo de antes (comentarios, CREATE frente a ALTER)
    // cambia al reponer un objeto con ALTER sin cambiar lo que hace.
    static string Cuerpo(string nombre, string def)
    {
        var m = Regex.Match(def, @"(PROCEDURE|FUNCTION|TRIGGER|VIEW)\s+" + Regex.Escape(nombre), RegexOptions.IgnoreCase);
        var t = Regex.Replace(m.Success ? def.Substring(m.Index) : def, @"[ \t\r\n]", "");
        using (var h = System.Security.Cryptography.SHA256.Create())
            return BitConverter.ToString(h.ComputeHash(System.Text.Encoding.Unicode.GetBytes(t))).Replace("-", "");
    }
    static string QuoteNombre(string[] t) { return "[" + t[0] + "].[" + t[1] + "]"; }

    // Claves que cambian entre dos fotos.
    static string Cambios(Dictionary<string, string> a, Dictionary<string, string> b)
    {
        var k = a.Keys.Union(b.Keys).Where(x => !a.ContainsKey(x) || !b.ContainsKey(x) || a[x] != b[x])
                 .Select(x => (!a.ContainsKey(x) ? "+" : !b.ContainsKey(x) ? "-" : "~") + x).OrderBy(x => x.Substring(1), StringComparer.Ordinal);
        return string.Join(", ", k);
    }

    // ------------------------------------------------ el sitio de 62
    // Lo que cada cuenta recibe del sitio. TipoRegistro se quita: el sitio
    // de 62 lo pasaria tal cual si un procedimiento lo devuelve, y su pagina
    // no lo lee.
    static string Sitio(string cuenta, int[] ids)
    {
        var partes = new List<string>();
        Action<string, IHttpHandler, string> pide = delegate (string nombre, IHttpHandler h, string q)
        {
            string cuerpo; var st = Correr(h, cuenta, q, out cuerpo);
            partes.Add(nombre + "=" + st + ":" + Regex.Replace(cuerpo, ",\"TipoRegistro\":\"[A-Z]*\"|\"TipoRegistro\":\"[A-Z]*\",?", ""));
        };
        pide("sesion", new IncidentesSesion(), "");
        pide("lista", new IncidentesLista(), "");
        pide("hist", new IncidentesHistoricoLista(), "desde=2026-01-01&hasta=2026-12-30");
        pide("hist-texto", new IncidentesHistoricoLista(), "desde=2026-01-01&hasta=2026-12-30&texto=Equipo");
        pide("hist-filtro", new IncidentesHistoricoLista(), "desde=2026-01-01&hasta=2026-12-30&severidad=S1");
        pide("hist-excel", new IncidentesHistoricoDetalle(), "id=1");
        pide("exportar", new IncidentesHistoricoExportar(), "desde=2026-01-01&hasta=2026-12-30");
        foreach (var id in ids) pide("detalle" + id, new IncidentesDetalle(), "id=" + id);
        return string.Join("\n", partes);
    }
    static Dictionary<string, string> SitioTodos(int[] ids) { return Cuentas.ToDictionary(q => q, q => Sitio(q, ids)); }
    static void CompararSitio(string caso, Dictionary<string, string> antes, Dictionary<string, string> ahora)
    {
        foreach (var q in Cuentas) Check(caso + " " + q, antes[q], ahora[q]);
    }

    // Alta como la hace el sitio de 62 (IncidentesAlmacen.Crear de 7bbfbcb).
    static string CrearSitio(string actor, string titulo)
    {
        try
        {
            IncidentesAlmacen.Crear(actor, new SolicitudCrearIncidente
            {
                Token = Guid.NewGuid(), Titulo = titulo, Descripcion = "desc " + titulo, Severidad = "SEV2", Categoria = "RED",
                InicioImpactoUtc = new DateTime(2026, 11, 12, 16, 0, 0), Estado = "ABIERTO", Aplicacion = "SAP",
                BitacoraEstado = "OK", BitacoraObservaciones = "bitacora " + titulo,
            });
            return "ok";
        }
        catch (IncidentesError ex) { return ex.Estado.ToString(CultureInfo.InvariantCulture); }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    static string ActualizarSitio(string actor, int id, string titulo)
    {
        try { IncidentesAlmacen.Actualizar(actor, id, VersionDe(id), titulo, null, null); return "ok"; }
        catch (IncidentesError ex) { return ex.Estado.ToString(CultureInfo.InvariantCulture); }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }

    public static int Main()
    {
        var exe = Process.GetCurrentProcess().MainModule.FileName;
        if (Environment.GetEnvironmentVariable("DSP_BASE") == null)
        {
            var db = "GestionAdminPrueba_Dsp" + DateTime.Now.Ticks % 100000;
            File.WriteAllText(exe + ".config",
                "<?xml version=\"1.0\"?><configuration><connectionStrings><add name=\"TicketsProactivanet\" connectionString=\"" +
                Servidor + "Database=" + db + ";Pooling=false;\" /></connectionStrings></configuration>");
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Environment.CurrentDirectory };
            psi.EnvironmentVariables["DSP_BASE"] = db;
            var p = Process.Start(psi);
            p.WaitForExit();
            File.Delete(exe + ".config");
            return p.ExitCode;
        }
        Base = Environment.GetEnvironmentVariable("DSP_BASE");
        try { Casos(); }
        catch (Exception ex) { fallos++; Console.WriteLine("FAIL  excepcion: " + ex); }
        finally
        {
            try { Borrar(Base); } catch (Exception ex) { Console.WriteLine("aviso: no se borro la base de prueba: " + ex.Message); }
        }
        Console.WriteLine(fallos == 0 ? "OK " + pasados : fallos + " FALLOS (" + pasados + " PASS)");
        return fallos == 0 ? 0 : 1;
    }

    static readonly string[] Hasta62 = { "51_incidentes.sql", "51_incidentes_permisos.sql", "52_incidentes_historico.sql", "53_autorizacion_central.sql",
        "54_incidentes_autorizacion_central.sql", "55_rol_gestor_iniciativas.sql", "56_incidentes_quitar_roles_viejos.sql",
        "57_incidentes_historico_pagina_bitacora.sql", "58_incidentes_historico_indicadores.sql", "59_incidentes_captura_excel.sql",
        "60_incidentes_historico_filtros.sql", "61_incidentes_historico_exportar.sql", "62_incidentes_vista_unica.sql" };

    static void Casos()
    {
        // ---- la base como queda en QA tras el paso 62
        Preparar();
        foreach (var m in Hasta62) Check("prep " + m, "sin error", Script(m));
        Exec(Base, "DENY SELECT ON SCHEMA::crit TO [PROACTIVANETAD];");
        using (var cn = Abrir(Base))
        {
            Exec(cn, "EXEC sys.sp_set_session_context N'adm_inicializar_global', N'" + Global + "';");
            Exec(cn, "EXEC adm.usp_Autorizacion_Inicializar @Usuario = N'" + Global + "', @Motivo = N'prueba';");
        }
        Check("prep roles", "ok/ok/ok/ok/ok",
              Asignar(Global, Lector, new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }) + "/" +
              Asignar(Global, Resp, new[] { "INCIDENTES" }, new[] { "INCIDENTES.RESPONDEDOR" }) + "/" +
              Asignar(Global, Coord, new[] { "INCIDENTES" }, new[] { "INCIDENTES.COORDINADOR" }) + "/" +
              Asignar(Global, Admin, new[] { "INCIDENTES" }, new[] { "INCIDENTES.ADMIN" }) + "/" +
              Asignar(Global, LectorVer, new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR", "INCIDENTES.VER_RESTRINGIDOS" }));
        var a = Crear(Coord, "RED", false, null, "Equipo normal");
        var b = Crear(Coord, "SEGURIDAD", false, null, "Equipo restringido");
        var c = Crear(Admin, "POS", false, "NotaCapturadoXYZ", "Equipo con bitacora");
        Check("prep altas", "ok/ok/ok", a.Substring(0, 2) + "/" + b.Substring(0, 2) + "/" + c.Substring(0, 2));
        int idA = IdDe(a), idB = IdDe(b), idC = IdDe(c);
        Check("prep participante y edicion", "ok/ok", AsignarInc(Coord, idB, Resp, "RESPONSABLE") + "/" + Actualizar(Coord, idA, "Equipo normal editado"));
        var ids = new[] { idA, idB, idC };
        AccesoIncidentes.LeerAjuste = delegate (string clave) { return "true"; };

        var sitio62 = SitioTodos(ids);
        Check("prep el sitio de 62 responde (COORDINADOR: lista 200)", true, sitio62[Coord].Contains("lista=200:"));
        var e62 = Estado();

        // ---- D aplicar 63
        Check("D 63", "sin error", Script("63_incidentes_supervisor.sql"));
        var e63 = Estado();
        var esperados = string.Join(", ", Objetos63.Select(o => "~O " + o)
            .Concat(new[] { "+O inc.CK_Incidente_TipoRegistro", "+O inc.DF_Incidente_TipoRegistro", "+O inc.tr_Incidente_TipoRegistro" })
            .OrderBy(x => x.Substring(1), StringComparer.Ordinal));
        Check("D 63 solo cambia sus 9 objetos y agrega trigger, default y check; ninguna tabla, permiso ni miembro", esperados, Cambios(e62, e63));
        Check("D lo ya capturado queda INCIDENTES", "3/3", Uno("SELECT CONVERT(varchar(9), COUNT(*)) + '/' + CONVERT(varchar(9), SUM(CASE WHEN TipoRegistro = 'INCIDENTES' THEN 1 ELSE 0 END)) FROM inc.Incidente"));
        Check("D sin asignaciones nuevas: nadie tiene SUPERVISOR", "0", Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRol AS u JOIN adm.RolModulo AS r ON r.IdRolModulo = u.IdRolModulo WHERE r.Codigo = 'SUPERVISOR'"));

        // ---- S el sitio de 62 con 63 puesta
        CompararSitio("S sitio de 62 igual con 63:", sitio62, SitioTodos(ids));
        Check("S sitio de 62 registra (COORDINADOR) y queda INCIDENTES", "ok/INCIDENTES", CrearSitio(Coord, "Post 63 equipo") + "/" +
              Uno("SELECT TipoRegistro FROM inc.Incidente WHERE Titulo = N'Post 63 equipo'"));
        Check("S sitio de 62: LECTOR y RESPONDEDOR siguen sin registrar (51601, el sitio lo da como 403)", "51601/51601", CrearSitio(Lector, "x") + "/" + CrearSitio(Resp, "x"));
        int idD = int.Parse(Uno("SELECT IdIncidente FROM inc.Incidente WHERE Titulo = N'Post 63 equipo'"), CultureInfo.InvariantCulture);
        Check("S sitio de 62 edita (ADMIN) y el tipo no cambia", "ok/INCIDENTES", ActualizarSitio(Admin, idD, "Post 63 equipo editado") + "/" +
              Uno("SELECT TipoRegistro FROM inc.Incidente WHERE IdIncidente = " + idD));
        Check("S participante y rol nuevo despues de 63", "ok/ok", AsignarInc(Coord, idD, Resp, "APOYO") + "/" +
              Asignar(Global, Lector2, new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }));
        var ids2 = new[] { idA, idB, idC, idD };
        var sitio63 = SitioTodos(ids2);

        // ---- R 63R conserva lo de antes y lo de despues de 63
        Check("R 62R con 63 puesta se niega", true, Script("62_incidentes_vista_unica_rollback.sql").StartsWith("50000:Rollback 62:"));
        var antesR = Estado();
        Check("R ... y no toca nada", "", Cambios(antesR, Estado()));
        Check("R 63R", "sin error", Script("63_incidentes_supervisor_rollback.sql"));
        var trasR = Estado();
        var quitados = string.Join(", ", new[] { "-O inc.CK_Incidente_TipoRegistro", "-O inc.DF_Incidente_TipoRegistro", "-O inc.tr_Incidente_TipoRegistro" }
            .Concat(Objetos63.Select(o => "~O " + o)).OrderBy(x => x.Substring(1), StringComparer.Ordinal));
        Check("R 63R: todas las tablas (4 incidentes, participantes, eventos, asignaciones), permisos y miembros iguales; solo vuelven los objetos de 63",
              quitados, Cambios(antesR, trasR));
        Check("R 63R: los 9 objetos y todo lo demas como en 62", "", Cambios(e62, trasR).Split(new[] { ", " }, StringSplitOptions.RemoveEmptyEntries)
              .Where(x => x.StartsWith("~O ") || x.StartsWith("+O ") || x.StartsWith("-O ") || x.StartsWith("~P ")).Aggregate("", (s, x) => s + x + " "));
        Check("R 63R: sin columna, trigger ni rol", "0/0/0", Uno("SELECT CONVERT(varchar(9), COUNT(*)) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente') AND name = N'TipoRegistro'") + "/" +
              Uno("SELECT COUNT(*) FROM sys.triggers WHERE name = N'tr_Incidente_TipoRegistro'") + "/" + Uno("SELECT COUNT(*) FROM adm.RolModulo WHERE Codigo = 'SUPERVISOR'"));
        CompararSitio("R sitio de 62 igual tras 63R:", sitio63, SitioTodos(ids2));
        Check("R despues de 63R, 62R corre y 62 se vuelve a aplicar", "sin error/sin error",
              Script("62_incidentes_vista_unica_rollback.sql") + "/" + Script("62_incidentes_vista_unica.sql"));
        Check("R ... los datos siguen iguales", "", Cambios(trasR, Estado()).Split(new[] { ", " }, StringSplitOptions.RemoveEmptyEntries)
              .Where(x => !x.StartsWith("~O ")).Aggregate("", (t, x) => t + x + " "));

        // ---- X 63 otra vez; cuenta SUPERVISOR con el sitio de 62
        Check("X 63 de nuevo", "sin error", Script("63_incidentes_supervisor.sql"));
        Check("X SUPERVISOR asignado", "ok", Asignar(Global, Sup, new[] { "INCIDENTES" }, new[] { "INCIDENTES.SUPERVISOR" }));
        string cuerpo;
        Correr(new IncidentesSesion(), Sup, "", out cuerpo);
        Check("X sitio de 62: el supervisor no tiene rol", true, cuerpo.Contains("\"rol\":null"));
        Check("X sitio de 62: lista, lista unica, detalle y descarga = 403", "403/403/403/403",
              Correr(new IncidentesLista(), Sup, "", out cuerpo) + "/" + Correr(new IncidentesHistoricoLista(), Sup, "desde=2026-01-01&hasta=2026-12-30", out cuerpo) + "/" +
              Correr(new IncidentesDetalle(), Sup, "id=" + idA, out cuerpo) + "/" + Correr(new IncidentesHistoricoExportar(), Sup, "desde=2026-01-01&hasta=2026-12-30", out cuerpo));
        // GET a proposito: la puerta de rol va antes que la del metodo, asi que
        // el equipo llega a 405 y el supervisor se queda en 403.
        Check("X sitio de 62: el alta rechaza al supervisor en la puerta de rol (COORDINADOR pasa y llega a 405)", "403/405",
              Correr(new IncidentesGuardar(), Sup, "accion=crear", out cuerpo) + "/" + Correr(new IncidentesGuardar(), Coord, "accion=crear", out cuerpo));
        var conSup = Estado();
        Check("X 63R con una asignacion SUPERVISOR se niega", true, Script("63_incidentes_supervisor_rollback.sql").StartsWith("50000:Rollback 63: hay 0 registros de supervisor y 1 asignaciones"));
        Check("X ... sin tocar nada", "", Cambios(conSup, Estado()));
    }
}
