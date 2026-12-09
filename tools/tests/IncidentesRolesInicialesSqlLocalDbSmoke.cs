// Prueba de sql/65 (alta de los roles de Incidentes) contra una base
// DESECHABLE de SQL Server LocalDB (GestionAdminPrueba_Rol<n>, exenta de
// aprobacion; se borra al final). Nunca toca la VM, QA ni Tickets_Proactivanet.
//
//   A   sin sql/63 se niega sin tocar nada.
//   B   con 63: los nueve quedan con su rol en inc.tvf_Acceso y en la sesion
//       del sitio; directorio con correo; bitacora con el motivo; una cuenta
//       que tenia otro rol se cambia.
//   C   correrla otra vez no cambia nada.
//   D   una cuenta invalida al final: no queda ninguna (todo o nada).
//
// Compilar y correr como IncidentesHistoricoIdentidadSqlLocalDbSmoke.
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

public static class IncidentesRolesInicialesSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    const string Global = @"SORIANA\T_ANDRESVR";

    static string Base;
    static int fallos = 0, pasados = 0;

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado, CultureInfo.InvariantCulture);
        var o = Convert.ToString(obtenido, CultureInfo.InvariantCulture);
        var ok = e == o; if (ok) pasados++; else fallos++;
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


    // Como Script, con el texto ya cambiado.
    static string ScriptCon(string archivo, string viejo, string nuevo)
    {
        var ruta = Path.Combine("sql", "__prueba_" + archivo);
        var t = File.ReadAllText(Path.Combine("sql", archivo));
        if (!t.Contains(viejo)) return "no se encontro el texto a cambiar";
        File.WriteAllText(ruta, t.Replace(viejo, nuevo));
        try { return Script("__prueba_" + archivo); } finally { File.Delete(ruta); }
    }
    const string Roles = "SELECT STUFF((SELECT N',' + RIGHT(u.Usuario, LEN(u.Usuario) - 8) + N'=' + ISNULL(a.Rol, N'-') + CASE a.VeRestringidos WHEN 1 THEN N'+VR' ELSE N'' END " +
        "FROM (VALUES (N'SORIANA\\T_GUSTAVONA'), (N'SORIANA\\T_MARIAJL'), (N'SORIANA\\T_KARENVC'), (N'SORIANA\\T_GENOVEVARM'), (N'SORIANA\\T_ANGELOI'), " +
        "(N'SORIANA\\T_KORAYMARG'), (N'SORIANA\\T_JORGEAH'), (N'SORIANA\\T_MILTONSV'), (N'SORIANA\\T_DULCEGA')) AS u (Usuario) " +
        "OUTER APPLY inc.tvf_Acceso(u.Usuario) AS a FOR XML PATH('')), 1, 1, N'')";
    const string Esperado = "T_GUSTAVONA=COORDINADOR,T_MARIAJL=COORDINADOR,T_KARENVC=COORDINADOR,T_GENOVEVARM=COORDINADOR,T_ANGELOI=COORDINADOR," +
        "T_KORAYMARG=COORDINADOR,T_JORGEAH=SUPERVISOR,T_MILTONSV=SUPERVISOR,T_DULCEGA=SUPERVISOR";
    const string Nadie = "T_GUSTAVONA=-,T_MARIAJL=-,T_KARENVC=-,T_GENOVEVARM=-,T_ANGELOI=-,T_KORAYMARG=-,T_JORGEAH=-,T_MILTONSV=-,T_DULCEGA=-";

    public static int Main()
    {
        var exe = Process.GetCurrentProcess().MainModule.FileName;
        if (Environment.GetEnvironmentVariable("ROL_BASE") == null)
        {
            var db = "GestionAdminPrueba_Rol" + DateTime.Now.Ticks % 100000;
            File.WriteAllText(exe + ".config",
                "<?xml version=\"1.0\"?><configuration><connectionStrings><add name=\"TicketsProactivanet\" connectionString=\"" +
                Servidor + "Database=" + db + ";Pooling=false;\" /></connectionStrings></configuration>");
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Environment.CurrentDirectory };
            psi.EnvironmentVariables["ROL_BASE"] = db;
            var p = Process.Start(psi);
            p.WaitForExit();
            File.Delete(exe + ".config");
            return p.ExitCode;
        }
        Base = Environment.GetEnvironmentVariable("ROL_BASE");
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
        Preparar();
        foreach (var m in new[] { "51_incidentes.sql", "51_incidentes_permisos.sql", "52_incidentes_historico.sql", "53_autorizacion_central.sql",
                                  "54_incidentes_autorizacion_central.sql", "55_rol_gestor_iniciativas.sql", "56_incidentes_quitar_roles_viejos.sql",
                                  "57_incidentes_historico_pagina_bitacora.sql", "58_incidentes_historico_indicadores.sql", "59_incidentes_captura_excel.sql",
                                  "60_incidentes_historico_filtros.sql", "61_incidentes_historico_exportar.sql", "62_incidentes_vista_unica.sql" })
            Check("prep " + m, "sin error", Script(m));
        using (var cn = Abrir(Base))
        {
            Exec(cn, "EXEC sys.sp_set_session_context N'adm_inicializar_global', N'" + Global + "';");
            Exec(cn, "EXEC adm.usp_Autorizacion_Inicializar @Usuario = N'" + Global + "', @Motivo = N'prueba';");
        }
        var eventos0 = Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento");

        // ---- A
        Check("A sin 63 se niega", true, Script("65_incidentes_roles_iniciales.sql").StartsWith("50000:Script 65: falta sql/63"));
        Check("A ... sin tocar nada", eventos0, Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento"));

        Check("prep 63", "sin error", Script("63_incidentes_supervisor.sql"));
        Check("prep t_karenvc ya era LECTOR", "ok", Asignar(Global, @"SORIANA\t_karenvc", new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }));
        Check("A con @Actor en la lista se niega", true, ScriptCon("65_incidentes_roles_iniciales.sql", "(N'SORIANA\\t_dulcega',", "(N'SORIANA\\T_ANDRESVR',")
              .StartsWith("50000:Script 65: falta sql/63, @Actor no es ADM global o esta en la lista"));

        // ---- D todo o nada
        var d = ScriptCon("65_incidentes_roles_iniciales.sql", "(N'SORIANA\\t_dulcega',", "(N'SORIANA\\t dulcega',");
        Check("D cuenta invalida: falla y lo dice", true, d.StartsWith("50000:Script 65:") && d.Contains("51702") && d.Contains("ROLLBACK de todo"));
        Check("D ... no queda ninguna (karenvc sigue LECTOR)", Nadie.Replace("T_KARENVC=-", "T_KARENVC=LECTOR"), Uno(Roles));

        // ---- B
        Check("B 65", "sin error", Script("65_incidentes_roles_iniciales.sql"));
        Check("B los nueve con su rol (tvf_Acceso)", Esperado, Uno(Roles));
        Check("B directorio: las nueve con su correo", "9", Uno("SELECT COUNT(*) FROM dbo.UsuariosAdmin WHERE CorreoUsuario LIKE N't[_]%@soriana.com' AND CorreoUsuario <> N't_adm@soriana.com'"));
        Check("B bitacora con el motivo: 8 altas de directorio + 9 de rol + 1 baja (LECTOR de karenvc)", "8/9/1",
              Uno("SELECT CONVERT(varchar(9), SUM(CASE WHEN Ambito = 'DIRECTORIO' AND Evento = 'ALTA' THEN 1 ELSE 0 END)) + '/' + " +
                  "CONVERT(varchar(9), SUM(CASE WHEN Ambito = 'MODULO' AND Evento IN ('ALTA', 'REACTIVACION') THEN 1 ELSE 0 END)) + '/' + " +
                  "CONVERT(varchar(9), SUM(CASE WHEN Ambito = 'MODULO' AND Evento = 'BAJA' THEN 1 ELSE 0 END)) " +
                  "FROM adm.UsuarioModuloRolEvento WHERE Motivo LIKE N'Alta inicial de Gestion de incidentes%' AND Actor = N'" + Global + "'"));
        AccesoIncidentes.LeerAjuste = delegate (string clave) { return "true"; };
        string cuerpo;
        Correr(new IncidentesSesion(), @"SORIANA\t_jorgeah", "", out cuerpo);
        Check("B sesion del sitio: supervisor", true, cuerpo.Contains("\"rol\":\"SUPERVISOR\""));
        Correr(new IncidentesSesion(), @"SORIANA\t_gustavona", "", out cuerpo);
        Check("B sesion del sitio: t_gustavona COORDINADOR, sin ver restringidos ni administrar roles", true,
              cuerpo.Contains("\"rol\":\"COORDINADOR\"") && cuerpo.Contains("\"veRestringidos\":false") && cuerpo.Contains("\"administrarRoles\":false"));
        Check("B nadie de la lista entra a Roles del modulo (403)", 403, Correr(new IncidentesRoles(), @"SORIANA\t_gustavona", "", out cuerpo));
        Check("B ... ni un supervisor (403)", 403, Correr(new IncidentesRoles(), @"SORIANA\t_jorgeah", "", out cuerpo));

        // ---- C
        var eventos2 = Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento");
        Check("C otra vez: sin error", "sin error", Script("65_incidentes_roles_iniciales.sql"));
        Check("C ... sin eventos nuevos ni cambios", eventos2 + "|" + Esperado, Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento") + "|" + Uno(Roles));
        Check("C ... ni filas nuevas en el directorio", "9", Uno("SELECT COUNT(*) FROM dbo.UsuariosAdmin WHERE CorreoUsuario LIKE N't[_]%@soriana.com' AND CorreoUsuario <> N't_adm@soriana.com'"));
    }
}
