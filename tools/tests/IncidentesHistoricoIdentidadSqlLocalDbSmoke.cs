// Prueba de sql/64 contra una base DESECHABLE de SQL Server LocalDB
// (GestionAdminPrueba_Idn<n>, exenta de aprobacion; se borra al final).
// Nunca toca la VM, QA ni Tickets_Proactivanet.
//
// En QA crit.Incidente.IncidenteId es IDENTITY. Con eso, la lista unica de
// sql/62 y sql/63 responde 544 (SELECT INTO hereda la propiedad y el INSERT
// de los capturados choca). Las demas pruebas crean crit sin IDENTITY, por
// eso no lo vieron; aqui crit es como en QA.
//
//   A   51..63: lista unica = 544 (el error de QA); descarga y KPIs si.
//   B   64: lista unica con Excel y capturados, los mismos que la descarga,
//       por rol y con filtros; el handler responde 200.
//   C   64 otra vez y 63R con 64 puesta se niegan; 64R vuelve a la huella de
//       63 (y al 544); 64 de nuevo.
//
// Compilar (C# 5) y correr con cwd = raiz del repo: como
// IncidentesSupervisorSqlLocalDbSmoke (adm.dll + h_*.cs del checkout).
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

public static class IncidentesHistoricoIdentidadSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    const string Global = @"SORIANA\T_ADM";
    const string Lector = @"SORIANA\T_LECTOR";
    const string Coord = @"SORIANA\T_COORD";
    const string Sup = @"SORIANA\T_SUP";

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

    // crit con la forma de QA, IncidenteId IDENTITY incluido.
    const string Crit = @"
EXEC (N'CREATE SCHEMA crit AUTHORIZATION dbo');
CREATE TABLE crit.Incidente (
    IncidenteId int IDENTITY(1,1) NOT NULL CONSTRAINT PK_crit_Incidente PRIMARY KEY CLUSTERED,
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
SET IDENTITY_INSERT crit.Incidente ON;
INSERT crit.Incidente (IncidenteId, Fuente, Hoja, Fila, FechaInicio, FechaFin, DuracionMin, Tienda, Tipo, Severidad, Estado, Aplicacion,
                       BitacoraIM, Observaciones, CreadoEn, CreadoPor, Anulado) VALUES
 (1, 'EXCEL', N'2026', 1, '2026-03-10T10:00:00', '2026-03-10T11:00:00', 60, N'Tienda 1', N'Masivo', N'S1', N'Pendiente', N'POS',
  N'Revisar', N'NotaPrivadaXYZ', '2026-12-01', N'cargador', 0),
 (2, 'EXCEL', N'2026', 2, '2026-04-10T10:00:00', '2026-04-10T10:30:00', 30, N'Tienda 2', N'Puntual', N'S3', N'Resuelto', N'SAP',
  NULL, NULL, '2026-12-01', N'cargador', 0);
SET IDENTITY_INSERT crit.Incidente OFF;";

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


    static string Ordenado(string ids) { return string.Join(",", ids.Split('/')[0].Split(',').OrderBy(x => x, StringComparer.Ordinal)); }

    public static int Main()
    {
        var exe = Process.GetCurrentProcess().MainModule.FileName;
        if (Environment.GetEnvironmentVariable("IDN_BASE") == null)
        {
            var db = "GestionAdminPrueba_Idn" + DateTime.Now.Ticks % 100000;
            File.WriteAllText(exe + ".config",
                "<?xml version=\"1.0\"?><configuration><connectionStrings><add name=\"TicketsProactivanet\" connectionString=\"" +
                Servidor + "Database=" + db + ";Pooling=false;\" /></connectionStrings></configuration>");
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Environment.CurrentDirectory };
            psi.EnvironmentVariables["IDN_BASE"] = db;
            var p = Process.Start(psi);
            p.WaitForExit();
            File.Delete(exe + ".config");
            return p.ExitCode;
        }
        Base = Environment.GetEnvironmentVariable("IDN_BASE");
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
        Check("prep crit.Incidente.IncidenteId es IDENTITY (como en QA)", "1", Uno("SELECT COLUMNPROPERTY(OBJECT_ID(N'crit.Incidente'), N'IncidenteId', N'IsIdentity')"));
        foreach (var m in new[] { "51_incidentes.sql", "51_incidentes_permisos.sql", "52_incidentes_historico.sql", "53_autorizacion_central.sql",
                                  "54_incidentes_autorizacion_central.sql", "55_rol_gestor_iniciativas.sql", "56_incidentes_quitar_roles_viejos.sql",
                                  "57_incidentes_historico_pagina_bitacora.sql", "58_incidentes_historico_indicadores.sql", "59_incidentes_captura_excel.sql",
                                  "60_incidentes_historico_filtros.sql", "61_incidentes_historico_exportar.sql", "62_incidentes_vista_unica.sql",
                                  "63_incidentes_supervisor.sql" })
            Check("prep " + m, "sin error", Script(m));
        Exec(Base, "DENY SELECT ON SCHEMA::crit TO [PROACTIVANETAD];");
        using (var cn = Abrir(Base))
        {
            Exec(cn, "EXEC sys.sp_set_session_context N'adm_inicializar_global', N'" + Global + "';");
            Exec(cn, "EXEC adm.usp_Autorizacion_Inicializar @Usuario = N'" + Global + "', @Motivo = N'prueba';");
        }
        Check("prep roles", "ok/ok/ok", Asignar(Global, Lector, new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }) + "/" +
              Asignar(Global, Coord, new[] { "INCIDENTES" }, new[] { "INCIDENTES.COORDINADOR" }) + "/" +
              Asignar(Global, Sup, new[] { "INCIDENTES" }, new[] { "INCIDENTES.SUPERVISOR" }));
        var a = Crear(Coord, "RED", false, null, "Equipo uno");
        var b = Crear(Sup, "RED", false, null, "Supervisor uno");
        Check("prep altas", "ok/ok", a.Substring(0, 2) + "/" + b.Substring(0, 2));
        AccesoIncidentes.LeerAjuste = delegate (string clave) { return "true"; };
        string cuerpo;

        // ---- A el error de QA
        Check("A 63: lista unica = 544", "544", HistListar(Lector, null, null));
        Check("A 63: tambien con filtro de tipo y con texto", "544/544", HistListar(Lector, "INCIDENTES", null) + "/" + HistListar(Coord, null, "uno"));
        Check("A 63: el handler responde 500", 500, Correr(new IncidentesHistoricoLista(), Lector, "desde=2026-01-01&hasta=2026-12-30", out cuerpo));
        Check("A 63: descarga y KPIs si responden", true, Exportar(Lector, null).StartsWith("X") && Listar(Lector, null).Length > 0 && !Listar(Lector, null).StartsWith("5"));

        // ---- B 64
        Check("B 64", "sin error", Script("64_incidentes_historico_identidad.sql"));
        foreach (var q in new[] { Lector, Coord, Sup, Global })
            foreach (var t in new[] { null, "INCIDENTES", "SUPERVISOR" })
                Check("B lista unica = descarga, " + q + " registro=" + (t ?? "todos"), Ordenado(Exportar(q, t)), Ordenado(HistListar(q, t, null)));
        Check("B todos: Excel y los dos capturados", "C1,C2,X1,X2", Ordenado(HistListar(Coord, null, null)));
        Check("B texto: solo lo que coincide", "C1,C2", Ordenado(HistListar(Coord, null, "uno")));
        Check("B handler 200 con Excel y capturados", true, Correr(new IncidentesHistoricoLista(), Lector, "desde=2026-01-01&hasta=2026-12-30", out cuerpo) == 200
              && cuerpo.Contains("\"Folio\":\"INC-000001\"") && cuerpo.Contains("\"Fuente\":\"EXCEL\""));
        Check("B handler con Registrado por = Supervisores", true, Correr(new IncidentesHistoricoLista(), Lector, "desde=2026-01-01&hasta=2026-12-30&registro=SUPERVISOR", out cuerpo) == 200
              && cuerpo.Contains("\"Folio\":\"INC-000002\"") && !cuerpo.Contains("INC-000001"));

        // ---- C guardas y regreso
        Check("C 64 otra vez se niega", true, Script("64_incidentes_historico_identidad.sql").StartsWith("50000:Migracion 64: inc.usp_Historico_Listar no es"));
        Check("C 63R con 64 puesta se niega", true, Script("63_incidentes_supervisor_rollback.sql").StartsWith("50000:Rollback 63: sql/63 no esta aplicada"));
        Check("C 64R", "sin error", Script("64_incidentes_historico_identidad_rollback.sql"));
        Check("C tras 64R vuelve el 544 (es el de 63)", "544", HistListar(Lector, null, null));
        Check("C 64R otra vez se niega", true, Script("64_incidentes_historico_identidad_rollback.sql").StartsWith("50000:Rollback 64: inc.usp_Historico_Listar no es"));
        Check("C 64 de nuevo", "sin error", Script("64_incidentes_historico_identidad.sql"));
        Check("C ... y la lista responde", "C1,C2,X1,X2", Ordenado(HistListar(Coord, null, null)));
    }
}
