// Prueba de INTEGRACION del historico (sql/52 + App_Code/IncidentesHistorico.cs)
// con la autorizacion central, contra una base DESECHABLE de SQL Server
// LocalDB (GestionAdminPrueba_HistC<n>, exenta de aprobacion; se borra al
// final). Nunca toca la VM, QA ni Tickets_Proactivanet.
//
// Las migraciones se aplican en el orden real de QA: 51 -> 51P -> 52 -> 53
// -> 54 -> 55 -> 56. IncidentesHistoricoSqlLocalDbSmoke prueba 52 sola con
// los roles viejos de sql/51; esta, el acceso como esta hoy en QA. (52
// aplicada DESPUES de 56 no es este caso: ver la postcondicion de sql/52.)
//
// crit.Incidente / crit.TicketMA con las columnas que dio
// diag_crit_historico.sql en QA; la cuenta del sitio (PROACTIVANETAD) es
// db_datareader + db_datawriter con DENY SELECT sobre crit.
//
//   M  migraciones en orden de QA; 17 objetos en inc tras 56.
//   A  acceso por el modelo central: ADM global y roles del modulo entran;
//      ADMIN de Iniciativas, GESTOR, GLPI.OPERADOR, asignacion inactiva,
//      modulo inactivo y sin rol = 51601.
//   P  el sitio no lee crit directo; los procedimientos si.
//   L  lista y D detalle por los procedimientos, como PROACTIVANETAD.
//   C  la clase del sitio (IncidentesHistorico) contra la base: hasta
//      incluido, fechas sin Z, contraseñas tapadas en el JSON, errores a HTTP.
//   S  separacion: el resumen en vivo no cambia ni cuenta el historico.
//
// Compilar (C# 5) y correr con cwd = raiz del repo (Git Bash: MSYS_NO_PATHCONV=1):
//   csc /nologo /target:library /out:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll App_Code\*.cs
//   csc /nologo /out:IncidentesHistoricoCentralSqlLocalDbSmoke.exe /r:adm.dll /r:System.dll /r:System.Data.dll ^
//       /r:System.Web.Extensions.dll tools\tests\IncidentesHistoricoCentralSqlLocalDbSmoke.cs
//   IncidentesHistoricoCentralSqlLocalDbSmoke.exe
using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

public static class IncidentesHistoricoCentralSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    const string Global = @"SORIANA\T_ADM";          // ADM global (Inicializar)
    const string IniAdmin = @"SORIANA\T_INIADM";     // ADM de Iniciativas (siembra de 53)
    const string Gestor = @"SORIANA\T_MOD";          // INICIATIVAS.GESTOR (siembra 53 + 55)
    const string Lector = @"SORIANA\T_LECTOR";
    const string Coord = @"SORIANA\T_COORD";
    const string Glpi = @"SORIANA\T_GLPI";
    const string Baja = @"SORIANA\T_BAJA";
    const string Nadie = @"SORIANA\T_NADIE";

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

    // Igual que en IncidentesHistoricoSqlLocalDbSmoke (forma de QA, 2026-12-07).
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
CREATE INDEX IX_crit_Incidente_Fecha ON crit.Incidente (FechaInicio);
CREATE UNIQUE INDEX UX_crit_Incidente_HojaFila ON crit.Incidente (Hoja, Fila);
CREATE TABLE crit.TicketMA (
    CodigoTicket nvarchar(30) NOT NULL, FechaRegistro datetime2(0) NOT NULL, Tienda int NULL, IncidenteId int NULL,
    Grupo nvarchar(30) NULL, Motivo varchar(20) NOT NULL, MotivoTienda varchar(20) NOT NULL, SinContacto bit NOT NULL,
    Alcance varchar(10) NULL, MotivoFinal varchar(20) NULL, FuenteMotivo varchar(12) NULL, Nivel2 nvarchar(80) NULL,
    Nivel3 nvarchar(80) NULL, CargaId int NOT NULL, ReglasVersion varchar(20) NULL);";

    // dbo.UsuariosAdmin con la forma de la VM (ver AutorizacionCentralSqlLocalDbSmoke).
    const string Directorio = @"
CREATE TABLE dbo.UsuariosAdmin (Usuario nvarchar(50) NULL, CorreoUsuario nvarchar(50) NULL,
    Acceso nvarchar(3) NOT NULL CONSTRAINT CK_UsuariosAdmin_Acceso CHECK (Acceso IN (N'MOD', N'ADM')) CONSTRAINT DF_UsuariosAdmin_Acceso DEFAULT (N'MOD'),
    NombreSolicitante nvarchar(255) NULL);
INSERT dbo.UsuariosAdmin (Usuario, CorreoUsuario, Acceso, NombreSolicitante) VALUES
 (N'SORIANA\t_adm', N't_adm@soriana.com', N'ADM', N'Admin global'),
 (N'SORIANA\t_iniadm', N't_iniadm@soriana.com', N'ADM', N'Admin Iniciativas'),
 (N'SORIANA\t_mod', N't_mod@soriana.com', N'MOD', N'Gestor');";

    static void Fila(SqlConnection cn, int id, string inicio, bool anulado, string tienda, string descripcion)
    {
        using (var c = new SqlCommand(
            "INSERT crit.Incidente (IncidenteId, Fuente, Hoja, Fila, FechaInicio, FechaFin, Tienda, Descripcion, Solucion, Original, Huella, " +
            " CreadoEn, CreadoPor, Anulado, Tipo, Categoria, Aplicacion, TicketPadreCodigo, HoraIncidente, RespaldoFallo) " +
            "VALUES (@id, 'EXCEL', N'2026', @id, @ini, DATEADD(MINUTE, 30, @ini), @tienda, @desc, N'Se reinicio; password=Q9w8e7', " +
            " N'fila cruda Abc123', 0x01, '2026-12-01T08:00:00', N'cargador', @anu, N'Caida', N'Red', N'POS', " +
            " N'IM' + CONVERT(nvarchar(10), @id), CONVERT(time(0), @ini), 1)", cn))
        {
            c.Parameters.Add("@id", SqlDbType.Int).Value = id;
            c.Parameters.Add("@ini", SqlDbType.DateTime2).Value = inicio == null ? (object)DBNull.Value : DateTime.Parse(inicio, CultureInfo.InvariantCulture);
            c.Parameters.Add("@tienda", SqlDbType.NVarChar, 200).Value = (object)tienda ?? DBNull.Value;
            c.Parameters.Add("@desc", SqlDbType.NVarChar, -1).Value = (object)descripcion ?? DBNull.Value;
            c.Parameters.Add("@anu", SqlDbType.Bit).Value = anulado;
            c.ExecuteNonQuery();
        }
    }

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
            Fila(cn, 1, "2026-03-10T10:00:00", false, "Tienda 0123 Monterrey", "Se cayo el POS; contraseña: Abc123");
            Fila(cn, 2, "2026-03-11T09:00:00", true, "Tienda anulada", null);
            Fila(cn, 3, null, false, "Sin fecha", null);
            Fila(cn, 4, "2026-02-28T23:59:59", false, "Antes del periodo", null);
            Fila(cn, 5, "2026-04-01T00:00:00", false, "Dia siguiente al periodo", null);
            Fila(cn, 6, "2026-03-31T23:59:59", false, "Ultimo segundo", null);
            Fila(cn, 7, "2026-03-01T00:00:00", false, "Primer segundo", null);
            for (var i = 0; i < 510; i++)
                Fila(cn, 1000 + i, new DateTime(2025, 6, 1).AddMinutes(i * 60).ToString("s", CultureInfo.InvariantCulture), false, "Masiva " + i, null);
            Exec(cn, "INSERT crit.TicketMA (CodigoTicket, FechaRegistro, Tienda, IncidenteId, Motivo, MotivoTienda, SinContacto, CargaId) VALUES " +
                     "(N'S2L-1', '2026-03-10T10:05:00', 123, 1, 'servidor', 'servidor', 0, 1), " +
                     "(N'S2L-2', '2026-03-10T10:07:00', 123, 1, 'servidor', 'servidor', 1, 1), " +
                     "(N'S2L-3', '2026-03-11T09:00:00', 9, 2, 'red', 'red', 0, 1);");
        }
    }

    // ------------------------------------------------ llamadas como el sitio
    static string Asignar(string actor, string usuario, string[] modulos, string[] roles)
    {
        try
        {
            using (var cn = Abrir(Base))
            {
                Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD';");
                using (var c = new SqlCommand("adm.usp_Autorizacion_Asignar", cn) { CommandType = CommandType.StoredProcedure })
                {
                    c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor;
                    c.Parameters.Add("@Usuario", SqlDbType.NVarChar, 4000).Value = usuario;
                    c.Parameters.Add("@Nombre", SqlDbType.NVarChar, 4000).Value = DBNull.Value;
                    c.Parameters.Add("@Correo", SqlDbType.NVarChar, 4000).Value = DBNull.Value;
                    c.Parameters.Add("@Motivo", SqlDbType.NVarChar, 4000).Value = "prueba";
                    var tm = new DataTable(); tm.Columns.Add("Codigo", typeof(string));
                    foreach (var m in modulos) tm.Rows.Add(m);
                    var pm = c.Parameters.Add("@Modulos", SqlDbType.Structured); pm.TypeName = "adm.CodigoAutorizacionTipo"; pm.Value = tm;
                    var tr = new DataTable(); tr.Columns.Add("Modulo", typeof(string)); tr.Columns.Add("Rol", typeof(string));
                    foreach (var r in roles) { var p = r.Split('.'); tr.Rows.Add(p[0], p[1]); }
                    var pr = c.Parameters.Add("@Roles", SqlDbType.Structured); pr.TypeName = "adm.AsignacionAutorizacionTipo"; pr.Value = tr;
                    c.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = (object)Version(usuario, modulos) ?? DBNull.Value;
                    var v = c.Parameters.Add("@VersionNueva", SqlDbType.Binary, 8); v.Direction = ParameterDirection.Output;
                    c.ExecuteNonQuery();
                    return "ok";
                }
            }
        }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    // La version que espera Asignar para la cuenta en ese modulo (null = sin asignaciones).
    static byte[] Version(string usuario, string[] modulos)
    {
        if (modulos.Length == 0) return null;
        var datos = AutorizacionAdmin.Listar(Global, modulos[0]);
        foreach (var c in datos.Cuentas)
            if (string.Equals((string)c["Usuario"], usuario, StringComparison.OrdinalIgnoreCase))
                return c["VersionModulo"] == null ? null : IncidentesContrato.VersionDe((string)c["VersionModulo"]);
        return null;
    }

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
    static string Listar(string actor, string desde, string hasta, string texto)
    {
        return Llamar("inc.usp_Historico_Listar", delegate (SqlCommand c)
        {
            c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor;
            c.Parameters.Add("@Desde", SqlDbType.Date).Value = DateTime.Parse(desde, CultureInfo.InvariantCulture);
            c.Parameters.Add("@Hasta", SqlDbType.Date).Value = DateTime.Parse(hasta, CultureInfo.InvariantCulture);
            c.Parameters.Add("@Texto", SqlDbType.NVarChar, 4000).Value = (object)texto ?? DBNull.Value;
        });
    }
    static string Detalle(string actor, int id)
    {
        return Llamar("inc.usp_Historico_Detalle", delegate (SqlCommand c)
        {
            c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor;
            c.Parameters.Add("@IncidenteId", SqlDbType.Int).Value = id;
        });
    }
    static string Ids(IEnumerable<Dictionary<string, object>> filas)
    {
        var ids = new List<string>();
        foreach (var r in filas) ids.Add(Convert.ToString(r["IncidenteId"], CultureInfo.InvariantCulture));
        return string.Join(",", ids);
    }
    static string Ids()
    {
        var ids = new List<string>();
        foreach (DataRow r in Resultado.Tables[0].Rows) ids.Add(Convert.ToString(r["IncidenteId"], CultureInfo.InvariantCulture));
        return string.Join(",", ids);
    }
    static string ComoSitio(string sql)
    {
        try { using (var cn = Abrir(Base)) Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD'; " + sql); return "ok"; }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    // Estado HTTP que daria el handler: 200, o el de IncidentesError / DesdeSql.
    static string Http(Func<object> trabajo, out string json)
    {
        json = null;
        try { json = new JavaScriptSerializer().Serialize(trabajo()); return "200"; }
        catch (IncidentesError ex) { return ex.Estado + "/" + ex.Tipo; }
        catch (SqlException ex)
        {
            var e = IncidentesContrato.DesdeSql(ex);
            return e == null ? "sql " + ex.Number : e.Estado + "/" + e.Tipo;
        }
    }
    static string ResumenVivo()
    {
        var r = (Dictionary<string, object>)IncidentesQueries.Listar(Lector, new FiltrosIncidentes())["resumen"];
        return r["Total"] + "/" + r["Activos"] + "/" + r["Criticos"] + "/" + r["Altos"] + "/" + r["Resueltos7"];
    }

    // ---------------------------------------------------------------- casos
    public static int Main()
    {
        // IncidentesHistorico y AutorizacionAdmin leen la cadena del sitio:
        // se escribe en el .exe.config y la prueba se relanza para que .NET la lea.
        var exe = Process.GetCurrentProcess().MainModule.FileName;
        if (Environment.GetEnvironmentVariable("HISTC_BASE") == null)
        {
            var db = "GestionAdminPrueba_HistC" + DateTime.Now.Ticks % 100000;
            File.WriteAllText(exe + ".config",
                "<?xml version=\"1.0\"?><configuration><connectionStrings><add name=\"TicketsProactivanet\" connectionString=\"" +
                Servidor + "Database=" + db + ";Pooling=false;\" /></connectionStrings></configuration>");
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Environment.CurrentDirectory };
            psi.EnvironmentVariables["HISTC_BASE"] = db;
            var p = Process.Start(psi);
            p.WaitForExit();
            File.Delete(exe + ".config");
            return p.ExitCode;
        }
        Base = Environment.GetEnvironmentVariable("HISTC_BASE");
        try { Correr(); }
        catch (Exception ex) { fallos++; Console.WriteLine("FAIL  excepcion: " + ex); }
        finally
        {
            try { Borrar(Base); } catch (Exception ex) { Console.WriteLine("aviso: no se borro la base de prueba: " + ex.Message); }
        }
        Console.WriteLine(fallos == 0 ? "OK " + pasados : fallos + " FALLOS (" + pasados + " PASS)");
        return fallos == 0 ? 0 : 1;
    }

    static void Correr()
    {
        // ---- M migraciones en el orden de QA
        Preparar();
        foreach (var m in new[] { "51_incidentes.sql", "51_incidentes_permisos.sql", "52_incidentes_historico.sql", "53_autorizacion_central.sql",
                                  "54_incidentes_autorizacion_central.sql", "55_rol_gestor_iniciativas.sql", "56_incidentes_quitar_roles_viejos.sql" })
            Check("M " + m, "sin error", Script(m));
        Check("M inc con 17 objetos tras 56 (como QA)", "17", Uno("SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U','P','IF')"));
        Check("M siguen los dos procedimientos del historico", "2", Uno("SELECT COUNT(*) FROM sys.procedures WHERE schema_id = SCHEMA_ID(N'inc') AND name LIKE N'usp[_]Historico[_]%'"));
        Exec(Base, "DENY SELECT ON SCHEMA::crit TO [PROACTIVANETAD];");

        // ---- roles: ADM global por Inicializar; el resto por el sitio.
        using (var cn = Abrir(Base))
        {
            Exec(cn, "EXEC sys.sp_set_session_context N'adm_inicializar_global', N'" + Global + "';");
            Exec(cn, "EXEC adm.usp_Autorizacion_Inicializar @Usuario = N'" + Global + "', @Motivo = N'prueba';");
        }
        Check("prep LECTOR", "ok", Asignar(Global, Lector, new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }));
        Check("prep COORDINADOR", "ok", Asignar(Global, Coord, new[] { "INCIDENTES" }, new[] { "INCIDENTES.COORDINADOR" }));
        Check("prep GLPI.OPERADOR", "ok", Asignar(Global, Glpi, new[] { "GLPI" }, new[] { "GLPI.OPERADOR" }));
        Check("prep baja: alta", "ok", Asignar(Global, Baja, new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }));
        Check("prep baja: quitar", "ok", Asignar(Global, Baja, new[] { "INCIDENTES" }, new string[0]));

        // ---- A acceso
        foreach (var q in new[] { Global, Lector, Coord })
            Check("A " + q + " entra", "ok", Listar(q, "2026-03-01", "2026-04-01", null));
        foreach (var q in new[] { IniAdmin, Gestor, Glpi, Baja, Nadie, "" })
        {
            Check("A " + (q.Length == 0 ? "actor vacio" : q) + " = 51601", "51601", Listar(q, "2026-03-01", "2026-04-01", null));
            Check("A detalle " + (q.Length == 0 ? "actor vacio" : q) + " = 51601", "51601", Detalle(q, 1));
        }
        Check("A minusculas: misma cuenta", "ok", Listar(Lector.ToLowerInvariant(), "2026-03-01", "2026-04-01", null));
        Exec(Base, "UPDATE adm.Modulo SET Activo = 0 WHERE Codigo = 'INCIDENTES';");
        Check("A modulo inactivo: ni el ADM global", "51601|51601", Listar(Global, "2026-03-01", "2026-04-01", null) + "|" + Listar(Lector, "2026-03-01", "2026-04-01", null));
        Exec(Base, "UPDATE adm.Modulo SET Activo = 1 WHERE Codigo = 'INCIDENTES';");

        // ---- P permisos
        Check("P el sitio no lee crit directo", "229", ComoSitio("SELECT TOP 1 * FROM crit.Incidente;"));
        Check("P ni crit.TicketMA", "229", ComoSitio("SELECT TOP 1 * FROM crit.TicketMA;"));
        Check("P el procedimiento si (cadena de propietarios)", "ok", Listar(Lector, "2026-03-01", "2026-04-01", null));

        // ---- L lista y D detalle (procedimientos)
        Listar(Lector, "2026-03-01", "2026-04-01", null);
        Check("L periodo, sin anulados, mas reciente primero", "6,1,7", Ids());
        Check("L SinFecha de toda la tabla", "1", Resultado.Tables[1].Rows[0]["SinFecha"]);
        Listar(Lector, "2026-03-01", "2026-04-01", "Abc123");
        Check("L no busca en el texto libre", "", Ids());
        Listar(Lector, "2025-06-01", "2025-07-01", null);
        Check("L tope 500, Total real", "500/510", Resultado.Tables[0].Rows.Count + "/" + Resultado.Tables[1].Rows[0]["Total"]);
        Check("D tickets ligados", "ok/2", Detalle(Lector, 1) + "/" + Resultado.Tables[1].Rows.Count);
        Check("D anulado = 51620", "51620", Detalle(Lector, 2));
        Check("D inexistente = 51620", "51620", Detalle(Lector, 99999));

        // ---- C la clase del sitio contra la base
        var vivoAntes = ResumenVivo();
        string json;
        Dictionary<string, object> lista = null;
        Check("C lista", "200", Http(() => lista = IncidentesHistorico.Listar(Lector, IncidentesHistorico.Periodo("2026-03-01", "2026-03-31", null)), out json));
        Check("C hasta incluido (31 mar 23:59:59 si, 1 abr no)", "6,1,7", Ids((List<Dictionary<string, object>>)lista["registros"]));
        Check("C fecha sin Z", true, json.Contains("\"FechaInicio\":\"2026-03-31T23:59:59\""));
        Check("C ninguna fecha con Z", false, Regex.IsMatch(json, "\\d{2}:\\d{2}:\\d{2}Z"));
        Check("C busqueda", "1", Ids((List<Dictionary<string, object>>)IncidentesHistorico.Listar(Lector, IncidentesHistorico.Periodo("2026-03-01", "2026-03-31", " monterrey "))["registros"]));
        Check("C detalle", "200", Http(() => IncidentesHistorico.Detalle(Lector, 1), out json));
        json = Regex.Unescape(json);
        Check("C contraseñas tapadas en el JSON", false, json.Contains("Abc123") || json.Contains("Q9w8e7"));
        Check("C etiqueta conservada", true, json.Contains("contraseña: ****") && json.Contains("password=****"));
        Check("C sin Original ni Huella", false, json.Contains("\"Original\"") || json.Contains("\"Huella\""));
        Check("C tickets en el detalle", true, json.Contains("S2L-1") && json.Contains("S2L-2") && !json.Contains("S2L-3"));
        Check("C bit como booleano", true, json.Contains("\"RespaldoFallo\":true"));
        Check("C hora (time) como hh:mm:ss", true, json.Contains("\"HoraIncidente\":\"10:00:00\""));
        Check("C fechas del detalle sin Z", true, json.Contains("\"FechaInicio\":\"2026-03-10T10:00:00\"") && json.Contains("\"CreadoEn\":\"2026-12-01T08:00:00\""));
        Check("C sin rol = 403", "403/SinPermiso", Http(() => IncidentesHistorico.Detalle(Gestor, 1), out json));
        Check("C sin rol en la lista = 403", "403/SinPermiso", Http(() => IncidentesHistorico.Listar(IniAdmin, IncidentesHistorico.Periodo("2026-03-01", "2026-03-31", null)), out json));
        Check("C anulado = 404", "404/NoEncontrado", Http(() => IncidentesHistorico.Detalle(Lector, 2), out json));
        Check("C 400 dias incluidos llega a la base y pasa", "200", Http(() => IncidentesHistorico.Listar(Lector, IncidentesHistorico.Periodo("2025-02-25", "2026-03-31", null)), out json));

        // ---- S separacion
        Check("S el resumen en vivo no cambio", vivoAntes, ResumenVivo());
        Check("S el en vivo no cuenta el historico", "0/0/0/0/0", ResumenVivo());
        Check("S crit intacto", "517", Uno("SELECT COUNT(*) FROM crit.Incidente"));
    }
}
