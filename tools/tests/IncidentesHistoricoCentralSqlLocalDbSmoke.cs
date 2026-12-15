// Prueba de INTEGRACION del historico (sql/52 + App_Code/IncidentesHistorico.cs)
// con la autorizacion central, contra una base DESECHABLE de SQL Server
// LocalDB (GestionAdminPrueba_HistC<n>, exenta de aprobacion; se borra al
// final). Nunca toca la VM, QA ni Tickets_Proactivanet.
//
// Las migraciones se aplican en el orden real de QA: 51 -> 51P -> 52 -> 53
// -> 54 -> 55 -> 56, y despues la propuesta 57 (paginas y bitacora del
// equipo; NO aplicada en QA). IncidentesHistoricoSqlLocalDbSmoke prueba 52
// sola con los roles viejos de sql/51; esta, el acceso como esta hoy en QA.
// (52 aplicada DESPUES de 56 no es este caso: ver la postcondicion de sql/52.)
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
//   G  paginas de 100 en la base (sql/57): filtros antes de paginar, ultima
//      incompleta, vacia, fuera de rango, sin repetidos ni faltantes con
//      empates de FechaInicio; una fila por incidente (sin JOIN; un
//      incidente con varios tickets sale una vez); el orden es exactamente
//      FechaInicio DESC, IncidenteId DESC; sin @Pagina, el contrato de sql/52.
//   B  bitacora (BitacoraIM, Observaciones) solo para el equipo: base,
//      clase y handler de punta a punta; parametros del navegador no
//      cuentan; rol que no se puede leer = 403 sin datos.
//   R  57R devuelve sql/52 tal cual y 57 se vuelve a aplicar; solo lectura.
//   K  guarda de la clave: (Hoja, Fila) con filtro, como en QA, no estorba
//      si IncidenteId tiene indice unico valido; sin el (sin PK, con filtro,
//      compuesto, deshabilitado o no unico) 57 se niega y no cambia nada;
//      un indice unico no PK con columnas incluidas tambien vale.
//   I  sql/58: indicadores del Excel (pendientes, S1/S2, resueltos 7 y 30
//      dias contra @Ahora, promedio de duracion), sumados a los capturados
//      por el sitio; sin rol = 403; 58R lo quita y el sitio sigue (null);
//      las guardas de 58 y 58R se niegan sin cambiar nada.
//   E  sql/59: alta con los campos del Excel por el sitio (contrato, almacen,
//      detalle): duracion exacta, segundos en cero, Resuelto = fin; bitacora
//      solo al equipo y fuera del alcance directo de la cuenta del sitio;
//      reglas de la base (51650-51654, 51627); el alta del sitio de antes
//      falla con 51651; sugerencias del Excel; 59R limpio y su negativa con
//      datos.
//   F  sql/60: filtros del historico (severidad, estado, tipo, aplicacion)
//      antes de paginar, sin mayusculas ni espacios; opciones del periodo;
//      el sitio sin sql/60 sigue listando; el contrato sin @Pagina no cambia;
//      60R vuelve exacto a 57 y las guardas se niegan.
//   X  sql/61: descarga del historico con los mismos filtros, sin paginar,
//      cronologica; bitacora solo al equipo; contraseñas tapadas; sin sql/61
//      = null (el handler responde 501); 61R y sus guardas.
//   V  sql/62: lista y descarga unicas (Excel + capturados): hora de Mexico,
//      valores del Excel, restringidos ocultos, mismos filtros y opciones,
//      bitacora sin cruzar ids iguales; sin sql/62 el sitio repite sin
//      @OffsetMin (8145) y avisa; el contrato de antes no cambia; 62R.
//
// Compilar (C# 5) y correr con cwd = raiz del repo (Git Bash: MSYS_NO_PATHCONV=1):
//   csc /nologo /target:library /out:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll App_Code\*.cs
//   (los .ashx sin su primera linea, <%@ WebHandler %>, como h_historico.cs y h_historico_detalle.cs)
//   csc /nologo /out:IncidentesHistoricoCentralSqlLocalDbSmoke.exe /r:adm.dll /r:System.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll tools\tests\IncidentesHistoricoCentralSqlLocalDbSmoke.cs ^
//       h_historico.cs h_historico_detalle.cs
//   IncidentesHistoricoCentralSqlLocalDbSmoke.exe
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

sealed class AutorizacionQueFalla : IFuenteAutorizacion
{
    public AutorizacionCuenta De(string cuenta) { throw new InvalidOperationException("sin base"); }
}

public static class IncidentesHistoricoCentralSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    const string Global = @"SORIANA\T_ADM";          // ADM global (Inicializar)
    const string IniAdmin = @"SORIANA\T_INIADM";     // ADM de Iniciativas (siembra de 53)
    const string Gestor = @"SORIANA\T_MOD";          // INICIATIVAS.GESTOR (siembra 53 + 55)
    const string Lector = @"SORIANA\T_LECTOR";
    const string Coord = @"SORIANA\T_COORD";
    const string Resp = @"SORIANA\T_RESP";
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
            // 250 con la MISMA FechaInicio: el orden entre paginas depende del desempate.
            for (var i = 0; i < 250; i++)
                Fila(cn, 5000 + i, "2024-01-15T10:00:00", false, "Empate " + i, null);
            Exec(cn, "UPDATE crit.Incidente SET BitacoraIM = N'Revisar', Observaciones = N'NotaPrivadaXYZ; clave: Zx9q' WHERE IncidenteId = 1;");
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
        // QA (2026-12-08): UX_crit_Incidente_HojaFila es unico pero con filtro
        // (has_filter = 1; el texto del filtro no se vio). La PK sobre
        // IncidenteId es la que sostiene el orden de sql/57.
        Exec(Base, "DROP INDEX UX_crit_Incidente_HojaFila ON crit.Incidente; " +
                   "CREATE UNIQUE INDEX UX_crit_Incidente_HojaFila ON crit.Incidente (Hoja, Fila) WHERE Hoja IS NOT NULL AND Fila IS NOT NULL;");
        Check("M (Hoja, Fila) unico con filtro y PK en IncidenteId, como QA", "1/1",
              Uno("SELECT CONVERT(varchar(5), (SELECT has_filter FROM sys.indexes WHERE object_id = OBJECT_ID(N'crit.Incidente') AND name = N'UX_crit_Incidente_HojaFila')) + '/' + " +
                  "CONVERT(varchar(5), (SELECT COUNT(*) FROM sys.indexes WHERE object_id = OBJECT_ID(N'crit.Incidente') AND is_primary_key = 1))"));
        foreach (var m in new[] { "51_incidentes.sql", "51_incidentes_permisos.sql", "52_incidentes_historico.sql", "53_autorizacion_central.sql",
                                  "54_incidentes_autorizacion_central.sql", "55_rol_gestor_iniciativas.sql", "56_incidentes_quitar_roles_viejos.sql",
                                  Migracion57 })
            Check("M " + m, "sin error", Script(m));
        Check("M inc con 17 objetos tras 56 y 57 (57 no agrega)", "17", Uno("SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U','P','IF')"));
        Check("M 57 otra vez: la guarda se niega (ya no es sql/52)", true, Script(Migracion57).StartsWith("50000:Migracion 57: 2 de los 2"));
        Check("M 57 no tiene DML sobre tablas", false, Regex.IsMatch(Uno("SELECT OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Listar')) + OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Detalle'))"),
                                                                    @"\b(INSERT|UPDATE|DELETE|MERGE|TRUNCATE)\b", RegexOptions.IgnoreCase));
        var critAntes = Uno("SELECT CONVERT(varchar(20), COUNT(*)) + '/' + CONVERT(varchar(20), CHECKSUM_AGG(BINARY_CHECKSUM(IncidenteId, FechaInicio, BitacoraIM, Observaciones, Descripcion, Anulado))) FROM crit.Incidente");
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
        Check("prep RESPONDEDOR", "ok", Asignar(Global, Resp, new[] { "INCIDENTES" }, new[] { "INCIDENTES.RESPONDEDOR" }));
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
        Check("L sin @Pagina: contrato de sql/52 (tope 500, Total real)", "500/510/500", Resultado.Tables[0].Rows.Count + "/" + Resultado.Tables[1].Rows[0]["Total"] + "/" + Resultado.Tables[1].Rows[0]["Maximo"]);
        Check("D tickets ligados", "ok/2", Detalle(Lector, 1) + "/" + Resultado.Tables[1].Rows.Count);
        Check("D anulado = 51620", "51620", Detalle(Lector, 2));
        Check("D inexistente = 51620", "51620", Detalle(Lector, 99999));

        // ---- C la clase del sitio contra la base
        var vivoAntes = ResumenVivo();
        string json;
        Dictionary<string, object> lista = null;
        Check("C lista", "200", Http(() => lista = IncidentesHistorico.Listar(Lector, IncidentesHistorico.Periodo("2026-03-01", "2026-03-31", null), 1), out json));
        Check("C hasta incluido (31 mar 23:59:59 si, 1 abr no)", "6,1,7", Ids((List<Dictionary<string, object>>)lista["registros"]));
        Check("C fecha sin Z", true, json.Contains("\"FechaInicio\":\"2026-03-31T23:59:59\""));
        Check("C ninguna fecha con Z", false, Regex.IsMatch(json, "\\d{2}:\\d{2}:\\d{2}Z"));
        Check("C busqueda", "1", Ids((List<Dictionary<string, object>>)IncidentesHistorico.Listar(Lector, IncidentesHistorico.Periodo("2026-03-01", "2026-03-31", " monterrey "), 1)["registros"]));
        Check("C detalle", "200", Http(() => IncidentesHistorico.Detalle(Lector, 1, false), out json));
        json = Regex.Unescape(json);
        Check("C contraseñas tapadas en el JSON", false, json.Contains("Abc123") || json.Contains("Q9w8e7"));
        Check("C etiqueta conservada", true, json.Contains("contraseña: ****") && json.Contains("password=****"));
        Check("C sin Original ni Huella", false, json.Contains("\"Original\"") || json.Contains("\"Huella\""));
        Check("C tickets en el detalle", true, json.Contains("S2L-1") && json.Contains("S2L-2") && !json.Contains("S2L-3"));
        Check("C bit como booleano", true, json.Contains("\"RespaldoFallo\":true"));
        Check("C hora (time) como hh:mm:ss", true, json.Contains("\"HoraIncidente\":\"10:00:00\""));
        Check("C fechas del detalle sin Z", true, json.Contains("\"FechaInicio\":\"2026-03-10T10:00:00\"") && json.Contains("\"CreadoEn\":\"2026-12-01T08:00:00\""));
        Check("C sin rol = 403", "403/SinPermiso", Http(() => IncidentesHistorico.Detalle(Gestor, 1, true), out json));
        Check("C sin rol en la lista = 403", "403/SinPermiso", Http(() => IncidentesHistorico.Listar(IniAdmin, IncidentesHistorico.Periodo("2026-03-01", "2026-03-31", null), 1), out json));
        Check("C anulado = 404", "404/NoEncontrado", Http(() => IncidentesHistorico.Detalle(Lector, 2, false), out json));
        Check("C 400 dias incluidos llega a la base y pasa", "200", Http(() => IncidentesHistorico.Listar(Lector, IncidentesHistorico.Periodo("2025-02-25", "2026-03-31", null), 1), out json));

        Paginas();
        Bitacora();
        Handlers();

        // ---- S separacion
        Check("S el resumen en vivo no cambio", vivoAntes, ResumenVivo());
        Check("S el en vivo no cuenta el historico", "0/0/0/0/0", ResumenVivo());
        Check("S crit intacto (filas y contenido)", critAntes, Uno("SELECT CONVERT(varchar(20), COUNT(*)) + '/' + CONVERT(varchar(20), CHECKSUM_AGG(BINARY_CHECKSUM(IncidenteId, FechaInicio, BitacoraIM, Observaciones, Descripcion, Anulado))) FROM crit.Incidente"));
        Check("S crit: 767 filas", "767", Uno("SELECT COUNT(*) FROM crit.Incidente"));

        // ---- R rollback y reaplicar
        Check("R 57R", "sin error", Script("57_incidentes_historico_pagina_bitacora_rollback.sql"));
        Check("R tras 57R: sin @Pagina", "0", Uno("SELECT COUNT(*) FROM sys.parameters WHERE object_id = OBJECT_ID(N'inc.usp_Historico_Listar') AND name = N'@Pagina'"));
        Check("R tras 57R: el detalle vuelve a dar la bitacora a todos (sql/52)", "ok/True", Detalle(Lector, 1) + "/" + Resultado.Tables[0].Columns.Contains("BitacoraIM"));
        Check("R tras 57R: el sitio la sigue quitando a LECTOR", false, Json(IncidentesHistorico.Detalle(Lector, 1, false)).Contains("NotaPrivadaXYZ"));
        // 8145 por @OffsetMin; el reintento sin el, 8144 por @Pagina y lo demas de sql/57.
        Check("R tras 57R: el sitio nuevo no lista (falla cerrado)", "sql 8144", Http(() => IncidentesHistorico.Listar(Lector, IncidentesHistorico.Periodo("2026-03-01", "2026-03-31", null), 1), out json));
        Check("R 57R otra vez se niega", true, Script("57_incidentes_historico_pagina_bitacora_rollback.sql").StartsWith("50000:Rollback 57: 2 de los 2"));
        Clave();
        Check("R 57 de nuevo", "sin error", Script(Migracion57));
        Check("R 57 de nuevo: paginas", "ok/100", ListarPagina(Lector, "2025-06-01", "2025-07-01", null, 1) + "/" + Resultado.Tables[0].Rows.Count);
        Indicadores();
        CapturaExcel();
        FiltrosHistorico();
    }

    const string Migracion60 = "60_incidentes_historico_filtros.sql";
    const string Rollback60 = "60_incidentes_historico_filtros_rollback.sql";

    static PeriodoHistorico PeriodoF(params string[] filtros)
    {
        var p = IncidentesHistorico.Periodo("2028-02-01", "2028-02-28", null);
        for (int i = 0; i + 1 < filtros.Length; i += 2)
        {
            List<string> l;
            if (!p.Valores.TryGetValue(filtros[i], out l)) p.Valores[filtros[i]] = l = new List<string>();
            l.Add(filtros[i + 1]);
        }
        return p;
    }

    static string IdsF(Dictionary<string, object> lista)
    {
        return string.Join(",", ((List<Dictionary<string, object>>)lista["registros"]).Select(f => Convert.ToString(f["IncidenteId"], CultureInfo.InvariantCulture)));
    }

    // ---- F filtros del historico (sql/60)
    static void FiltrosHistorico()
    {
        string json;
        // 9101-9106 en febrero de 2028, con el texto como lo escribe el Excel.
        var filas = new object[][] {
            new object[] { 9101, "Pendiente", "S1", "Masivo", "POS", 0 },
            new object[] { 9102, " resuelto ", "S2", "Puntual", "pos ", 0 },
            new object[] { 9103, "Resuelto", "S2", "Masivo", "Intelexión", 0 },
            new object[] { 9104, "Resuelto", "S3", null, "SAP", 0 },
            new object[] { 9105, "Resuelto", "S1", "Masivo", "POS", 0 },
            new object[] { 9106, "Pendiente", "S1", "Masivo", "Anulada", 1 } };
        using (var cn = Abrir(Base))
            foreach (var f in filas)
                using (var c = new SqlCommand("INSERT crit.Incidente (IncidenteId, Fuente, Hoja, Fila, Estado, Severidad, Tipo, Aplicacion, FechaInicio, CreadoEn, CreadoPor, Anulado) " +
                                              "VALUES (@id, 'EXCEL', N'FIL', @id, @e, @s, @t, @a, DATEADD(HOUR, @id - 9100, '2028-02-10T00:00:00'), '2028-03-01T00:00:00', N'prueba', @anu)", cn))
                {
                    c.Parameters.Add("@id", SqlDbType.Int).Value = f[0];
                    c.Parameters.Add("@e", SqlDbType.NVarChar, 60).Value = f[1];
                    c.Parameters.Add("@s", SqlDbType.NVarChar, 60).Value = f[2];
                    c.Parameters.Add("@t", SqlDbType.NVarChar, 60).Value = (object)f[3] ?? DBNull.Value;
                    c.Parameters.Add("@a", SqlDbType.NVarChar, 120).Value = f[4];
                    c.Parameters.Add("@anu", SqlDbType.Bit).Value = f[5];
                    c.ExecuteNonQuery();
                }

        Dictionary<string, object> l = null;
        Check("F sin sql/60: el sitio nuevo lista igual, sin opciones", "200/9105,9104,9103,9102,9101/True",
              Http(() => l = IncidentesHistorico.Listar(Lector, PeriodoF(), 1), out json) + "/" + (l == null ? "" : IdsF(l) + "/" + (l["opciones"] == null)));
        Check("F sin sql/60: un filtro elegido falla (no hay opciones para elegirlo)", true,
              Http(() => IncidentesHistorico.Listar(Lector, PeriodoF("estado", "Resuelto"), 1), out json).StartsWith("sql"));

        Check("F 60", "sin error", Script(Migracion60));
        Check("F 60 otra vez se niega", true, Script(Migracion60).StartsWith("50000:Migracion 60: inc.usp_Historico_Listar no esta o no es el de sql/57"));
        Check("F la cuenta del sitio puede usar inc.ValorTipo", "ok",
              ComoSitio("DECLARE @v inc.ValorTipo; INSERT @v VALUES (N'x'); EXEC inc.usp_Historico_Listar @Actor = N'" + Lector + "', @Desde = '2028-02-01', @Hasta = '2028-03-01', @Pagina = 1, @Estados = @v;"));

        Check("F sin filtros", "9105,9104,9103,9102,9101", IdsF(IncidentesHistorico.Listar(Lector, PeriodoF(), 1)));
        Check("F estado Resuelto: sin espacios ni mayusculas", "9105,9104,9103,9102", IdsF(IncidentesHistorico.Listar(Lector, PeriodoF("estado", "RESUELTO"), 1)));
        Check("F aplicacion POS (y 'pos ')", "9105,9102,9101", IdsF(IncidentesHistorico.Listar(Lector, PeriodoF("aplicacion", "POS"), 1)));
        Check("F dos severidades", "9105,9103,9102,9101", IdsF(IncidentesHistorico.Listar(Lector, PeriodoF("severidad", "S1", "severidad", "s2"), 1)));
        Check("F filtros combinados (Y entre campos)", "9105,9103", IdsF(IncidentesHistorico.Listar(Lector, PeriodoF("estado", "Resuelto", "tipo", "Masivo"), 1)));
        Check("F acento: Intelexión", "9103", IdsF(IncidentesHistorico.Listar(Lector, PeriodoF("aplicacion", "Intelexión"), 1)));
        Check("F valor que no hay: 0 y resumen en 0", "/0", IdsF(l = IncidentesHistorico.Listar(Lector, PeriodoF("tipo", "Planeta"), 1)) + "/" + ((Dictionary<string, object>)l["resumen"])["Total"]);

        var op = (Dictionary<string, object>)IncidentesHistorico.Listar(Lector, PeriodoF("estado", "Pendiente"), 1)["opciones"];
        Func<string, string> ops = k => string.Join(",", ((List<Dictionary<string, object>>)op[k]).Select(o => o["Valor"] + ":" + o["N"]));
        Check("F opciones del periodo, no del filtro; sin anuladas ni vacios; agrupadas sin mayusculas", "Resuelto:4,Pendiente:1|S1:2,S2:2,S3:1|Masivo:3,Puntual:1|POS:3,Intelexión:1,SAP:1",
              ops("estado") + "|" + ops("severidad") + "|" + ops("tipo") + "|" + ops("aplicacion"));

        using (var cn = Abrir(Base))
        using (var c = new SqlCommand("EXEC inc.usp_Historico_Listar @Actor = @a, @Desde = '2028-02-01', @Hasta = '2028-03-01'", cn))
        {
            c.Parameters.Add("@a", SqlDbType.NVarChar, 4000).Value = Lector;
            int sets = 0;
            using (var r = c.ExecuteReader()) { do sets++; while (r.NextResult()); }
            Check("F sin @Pagina sigue con 2 resultados", 2, sets);
        }
        var muchos = PeriodoF();
        muchos.Valores["tipo"] = Enumerable.Range(1, 201).Select(i => "t" + i).ToList();
        Check("F 201 valores en la base = 51644 (400)", true, Http(() => IncidentesHistorico.Listar(Lector, muchos, 1), out json).StartsWith("400"));
        Check("F sin rol = 403", true, Http(() => IncidentesHistorico.Listar(Nadie, PeriodoF("estado", "Resuelto"), 1), out json).StartsWith("403"));

        Check("F 60R", "sin error", Script(Rollback60));
        Check("F tras 60R: Listar = el de 57 y sin inc.ValorTipo", "1/0",
              Uno("SELECT CONVERT(varchar(5), (SELECT COUNT(*) FROM sys.objects WHERE name = N'usp_Historico_Listar')) + '/' + CONVERT(varchar(5), (SELECT COUNT(*) FROM sys.types WHERE name = N'ValorTipo'))"));
        Check("F tras 60R el sitio lista sin opciones", "9105,9104,9103,9102,9101/True",
              IdsF(l = IncidentesHistorico.Listar(Lector, PeriodoF(), 1)) + "/" + (l["opciones"] == null));
        Check("F 60R otra vez se niega", true, Script(Rollback60).StartsWith("50000:Rollback 60: inc.usp_Historico_Listar no esta o no es el de sql/60"));
        Check("F 60 de nuevo", "sin error", Script(Migracion60));
        Exportacion();
        VistaUnica();
        Exec(Base, "DELETE crit.Incidente WHERE Hoja = N'FIL';");
    }

    const string Migracion61 = "61_incidentes_historico_exportar.sql";
    const string Rollback61 = "61_incidentes_historico_exportar_rollback.sql";

    // ---- X descarga del historico (sql/61), sobre las filas de F
    static void Exportacion()
    {
        string json;
        Exec(Base, "UPDATE crit.Incidente SET BitacoraIM = N'Revisar', Observaciones = N'NotaEquipo', Solucion = N'Se reinicio; password=Q9w8e7' WHERE IncidenteId = 9103;");
        Dictionary<string, object> x = null;
        Check("X sin sql/61 = null (501 en el handler)", "200/True", Http(() => x = IncidentesHistorico.Exportar(Coord, PeriodoF(), true), out json) + "/" + (x == null));
        Check("X 61", "sin error", Script(Migracion61));
        Check("X 61 otra vez se niega", true, Script(Migracion61).StartsWith("50000:Migracion 61: inc.usp_Historico_Exportar ya existe"));

        Check("X todo el periodo, cronologico (al reves de la lista)", "200/9101,9102,9103,9104,9105/5",
              Http(() => x = IncidentesHistorico.Exportar(Lector, PeriodoF(), false), out json) + "/" + IdsF(x) + "/" + x["total"]);
        Check("X mismos filtros que la lista", IdsF(IncidentesHistorico.Listar(Lector, PeriodoF("estado", "Resuelto", "tipo", "Masivo"), 1)),
              string.Join(",", IdsF(IncidentesHistorico.Exportar(Lector, PeriodoF("estado", "Resuelto", "tipo", "Masivo"), false)).Split(',').Reverse()));
        var fila = ((List<Dictionary<string, object>>)x["registros"]).First(f => Convert.ToInt32(f["IncidenteId"]) == 9103);
        Check("X LECTOR: sin bitacora (ni la llave), contraseña tapada", "False/False/False/True",
              x["bitacora"] + "/" + fila.ContainsKey("BitacoraIM") + "/" + Convert.ToString(fila["Solucion"]).Contains("Q9w8e7") + "/" + fila.ContainsKey("Severidad"));
        var e = IncidentesHistorico.Exportar(Coord, PeriodoF("aplicacion", "Intelexión"), true);
        var fe = ((List<Dictionary<string, object>>)e["registros"])[0];
        Check("X equipo: bitacora en su fila", "True/Revisar/NotaEquipo", e["bitacora"] + "/" + fe["BitacoraIM"] + "/" + fe["Observaciones"]);
        var c = IncidentesHistorico.Exportar(Coord, PeriodoF(), false);
        Check("X equipo pero el handler dice que no: sin bitacora", "False/False", c["bitacora"] + "/" + ((List<Dictionary<string, object>>)c["registros"])[0].ContainsKey("BitacoraIM"));
        Check("X la base no manda la bitacora a un LECTOR aunque se pida", "False", IncidentesHistorico.Exportar(Lector, PeriodoF(), true)["bitacora"]);
        Check("X sin rol = 403", true, Http(() => IncidentesHistorico.Exportar(Nadie, PeriodoF(), false), out json).StartsWith("403"));
        Check("X periodo de 401 dias = 400", true, Http(() => IncidentesHistorico.Exportar(Lector, IncidentesHistorico.Periodo("2025-01-01", "2026-02-05", null), false), out json).StartsWith("400"));
        Check("X la cuenta del sitio puede ejecutarlo", "ok",
              ComoSitio("EXEC inc.usp_Historico_Exportar @Actor = N'" + Lector + "', @Desde = '2028-02-01', @Hasta = '2028-03-01';"));
        Check("X la cuenta del sitio sigue sin leer crit directo", "229", ComoSitio("SELECT TOP (1) BitacoraIM FROM crit.Incidente;"));

        Check("X 61R", "sin error", Script(Rollback61));
        Check("X tras 61R: null otra vez", true, IncidentesHistorico.Exportar(Lector, PeriodoF(), false) == null);
        Check("X 61R otra vez se niega", true, Script(Rollback61).StartsWith("50000:Rollback 61: inc.usp_Historico_Exportar no esta"));
        Check("X 61 de nuevo", "sin error", Script(Migracion61));
    }

    const string Migracion62 = "62_incidentes_vista_unica.sql";
    const string Rollback62 = "62_incidentes_vista_unica_rollback.sql";

    // Ids con el origen: C = capturado, sin letra = Excel.
    static string IdsV(Dictionary<string, object> lista)
    {
        return string.Join(",", ((List<Dictionary<string, object>>)lista["registros"]).Select(f =>
            (f.ContainsKey("Captura") && f["Captura"] is bool && (bool)f["Captura"] ? "C" : "") + Convert.ToString(f["IncidenteId"], CultureInfo.InvariantCulture)));
    }

    // ---- V lista unica (sql/62), sobre las filas de F
    static void VistaUnica()
    {
        string json;
        Dictionary<string, object> l = null;
        Check("V sin sql/62: el sitio repite sin @OffsetMin; solo Excel y lo avisa", "200/9105,9104,9103,9102,9101/False",
              Http(() => l = IncidentesHistorico.Listar(Lector, PeriodoF(), 1), out json) + "/" + (l == null ? "" : IdsV(l) + "/" + l["capturados"]));
        Check("V sin sql/62: la descarga tambien", "False", IncidentesHistorico.Exportar(Lector, PeriodoF(), false)["capturados"]);

        // Capturados en UTC (Mexico = UTC-6). 9103 repite a proposito un id
        // del Excel. 9201 cae el 31 de enero en Mexico (fuera); 9202 en marzo.
        var rojo = Uno("SELECT IdCategoria FROM inc.CatCategoria WHERE Clave = 'RED'");
        Exec(Base, "SET IDENTITY_INSERT inc.Incidente ON; " +
            "INSERT inc.Incidente (IdIncidente, Titulo, Severidad, IdCategoria, Estado, Restringido, InicioImpactoUtc, FinImpactoUtc, CreadoPor, Token, " +
            " Tipo, Aplicacion, CategoriaRuta, Ubicacion, TicketPadre, QuienNotifico, Resolutor, LocucionIvr, OcurrioUtc, TicketsRelacionados, Solucion) VALUES " +
            "(9103, NULL, 'SEV1', " + rojo + ", 'ABIERTO', 0, '2028-02-10T07:30:00', NULL, N'SORIANA\\T_MOD', NEWID(), " +
            " 'MASIVO', N'POS', N'/POS/Caida', N'Sucursal 112', N'S2L-77', N'Tienda', N'Mesa POS', 1, '2028-02-10T07:20:00', 4, N'clave: Zz88'), " +
            "(9200, N'Fuga de datos', 'SEV2', " + rojo + ", 'RESUELTO', 1, '2028-02-12T18:00:00', '2028-02-12T19:00:00', N'" + Coord + "', NEWID(), " +
            " 'PUNTUAL', N'SAP', NULL, N'Sucursal 680', NULL, NULL, NULL, NULL, NULL, NULL, NULL), " +
            "(9201, NULL, 'SEV3', " + rojo + ", 'ABIERTO', 0, '2028-02-01T03:00:00', NULL, N'" + Coord + "', NEWID(), " +
            " NULL, N'POS', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL), " +
            "(9202, NULL, 'SEV3', " + rojo + ", 'ABIERTO', 0, '2028-03-01T07:00:00', NULL, N'" + Coord + "', NEWID(), " +
            " NULL, N'POS', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL); " +
            "SET IDENTITY_INSERT inc.Incidente OFF; " +
            "INSERT inc.IncidenteBitacora (IdIncidente, Estado, Observaciones, ModificadoPor) VALUES (9103, 'APLICA', N'NotaCapturado', N'prueba');");

        Check("V 62", "sin error", Script(Migracion62));
        Check("V 62 otra vez se niega", true, Script(Migracion62).StartsWith("50000:Migracion 62: inc.usp_Historico_Listar no esta o no es el de sql/60"));

        Check("V LECTOR: las dos fuentes en un orden; hora de Mexico; sin el restringido ni lo de fuera", "200/9105,9104,9103,9102,C9103,9101/True",
              Http(() => l = IncidentesHistorico.Listar(Lector, PeriodoF(), 1), out json) + "/" + IdsV(l) + "/" + l["capturados"]);
        Check("V el total cuenta las dos fuentes", "6", Convert.ToString(((Dictionary<string, object>)l["resumen"])["Total"], CultureInfo.InvariantCulture));
        var cap = ((List<Dictionary<string, object>>)l["registros"]).First(f => (bool)f["Captura"]);
        Check("V capturado con los valores del Excel", "INC-009103/SITIO/S1/Pendiente/Masivo/2028-02-10T01:30:00/Sucursal 112/S2L-77//POS/Caida/null",
              cap["Folio"] + "/" + cap["Fuente"] + "/" + cap["Severidad"] + "/" + cap["Estado"] + "/" + cap["Tipo"] + "/" + cap["FechaInicio"] + "/" +
              cap["Tienda"] + "/" + cap["TicketPadreCodigo"] + "/" + cap["Categoria"] + "/" + (cap["TicketsMA"] ?? "null"));
        Check("V el Excel sigue con sus tickets y Captura = false", "False/0",
              ((List<Dictionary<string, object>>)l["registros"]).First(f => Convert.ToInt32(f["IncidenteId"]) == 9103 && !(bool)f["Captura"])["Captura"] + "/" +
              ((List<Dictionary<string, object>>)l["registros"]).First(f => Convert.ToInt32(f["IncidenteId"]) == 9103 && !(bool)f["Captura"])["TicketsMA"]);
        Check("V quien lo registro ve su restringido (con hora de Mexico)", "C9200,9105,9104,9103,9102,C9103,9101",
              IdsV(IncidentesHistorico.Listar(Coord, PeriodoF(), 1)));
        Check("V ADM global ve el restringido", true, IdsV(IncidentesHistorico.Listar(Global, PeriodoF(), 1)).StartsWith("C9200,"));
        Check("V filtro estado Pendiente: las dos fuentes", "C9103,9101", IdsV(IncidentesHistorico.Listar(Lector, PeriodoF("estado", "pendiente"), 1)));
        Check("V filtro severidad S1", "9105,C9103,9101", IdsV(IncidentesHistorico.Listar(Lector, PeriodoF("severidad", "S1"), 1)));
        Check("V filtro tipo Puntual: el restringido no se cuela", "9102", IdsV(IncidentesHistorico.Listar(Lector, PeriodoF("tipo", "Puntual"), 1)));
        var pt = PeriodoF(); pt.Texto = "Sucursal 680";
        Check("V texto en la ubicacion del capturado", "C9200", IdsV(IncidentesHistorico.Listar(Coord, pt, 1)));
        pt.Texto = "INC-009103";
        Check("V texto por folio", "C9103", IdsV(IncidentesHistorico.Listar(Lector, pt, 1)));
        var op = (Dictionary<string, object>)IncidentesHistorico.Listar(Lector, PeriodoF(), 1)["opciones"];
        Func<string, string> ops = k => string.Join(",", ((List<Dictionary<string, object>>)op[k]).Select(o => o["Valor"] + ":" + o["N"]));
        Check("V opciones de las dos fuentes, sin el restringido", "Resuelto:4,Pendiente:2|S1:3,S2:2,S3:1|Masivo:4,Puntual:1|POS:4,Intelexión:1,SAP:1",
              ops("estado") + "|" + ops("severidad") + "|" + ops("tipo") + "|" + ops("aplicacion"));

        using (var cn = Abrir(Base))
        using (var c = new SqlCommand("EXEC inc.usp_Historico_Listar @Actor = @a, @Desde = '2028-02-01', @Hasta = '2028-03-01', @Pagina = 1", cn))
        {
            c.Parameters.Add("@a", SqlDbType.NVarChar, 4000).Value = Lector;
            var t = new DataSet();
            new SqlDataAdapter(c).Fill(t);
            Check("V sin @OffsetMin (sitio de antes): solo el Excel", "5", Convert.ToString(t.Tables[1].Rows[0]["Total"], CultureInfo.InvariantCulture));
        }
        Check("V desfase fuera de rango = 51646", true,
              ComoSitio("EXEC inc.usp_Historico_Listar @Actor = N'" + Lector + "', @Desde = '2028-02-01', @Hasta = '2028-03-01', @Pagina = 1, @OffsetMin = 900;") == "51646");
        Check("V la cuenta del sitio puede ejecutarlos", "ok/ok",
              ComoSitio("EXEC inc.usp_Historico_Listar @Actor = N'" + Lector + "', @Desde = '2028-02-01', @Hasta = '2028-03-01', @Pagina = 1, @OffsetMin = -360;") + "/" +
              ComoSitio("EXEC inc.usp_Historico_Exportar @Actor = N'" + Coord + "', @Desde = '2028-02-01', @Hasta = '2028-03-01', @OffsetMin = -360;"));

        Dictionary<string, object> x = null;
        Check("V descarga: las dos fuentes en orden cronologico", "200/9101,C9103,9102,9103,9104,9105/True",
              Http(() => x = IncidentesHistorico.Exportar(Lector, PeriodoF(), false), out json) + "/" + IdsV(x) + "/" + x["capturados"]);
        var fx = ((List<Dictionary<string, object>>)x["registros"]).First(f => (bool)f["Captura"]);
        Check("V descarga del capturado: columnas de la hoja; IM = nombre del directorio; clave tapada", "INC-009103/Tienda/01:20:00/4/Sí/Gestor/False/False",
              fx["Folio"] + "/" + fx["QuienNotifico"] + "/" + fx["HoraIncidente"] + "/" + fx["TicketsRelacionados"] + "/" + fx["LocucionIVR"] + "/" + fx["IM"] + "/" +
              Convert.ToString(fx["Solucion"]).Contains("Zz88") + "/" + fx.ContainsKey("BitacoraIM"));
        var xe = IncidentesHistorico.Exportar(Coord, PeriodoF(), true);
        Func<bool, Dictionary<string, object>> de = capt => ((List<Dictionary<string, object>>)xe["registros"]).First(f => Convert.ToInt32(f["IncidenteId"]) == 9103 && (bool)f["Captura"] == capt);
        Check("V bitacora: el mismo id en las dos fuentes no se cruza", "Aplica/NotaCapturado|Revisar/NotaEquipo",
              de(true)["BitacoraIM"] + "/" + de(true)["Observaciones"] + "|" + de(false)["BitacoraIM"] + "/" + de(false)["Observaciones"]);
        Check("V descarga de quien lo registro incluye su restringido", true, IdsV(xe).EndsWith(",C9200"));

        Check("V 62R", "sin error", Script(Rollback62));
        Check("V tras 62R: solo Excel otra vez", "9105,9104,9103,9102,9101/False",
              IdsV(l = IncidentesHistorico.Listar(Lector, PeriodoF(), 1)) + "/" + l["capturados"]);
        Check("V 62R otra vez se niega", true, Script(Rollback62).StartsWith("50000:Rollback 62:"));
        Check("V 62 de nuevo", "sin error", Script(Migracion62));
        Exec(Base, "DELETE inc.IncidenteBitacora WHERE IdIncidente = 9103; DELETE inc.Incidente WHERE IdIncidente IN (9103, 9200, 9201, 9202);");
    }

    const string Migracion59 = "59_incidentes_captura_excel.sql";
    const string Rollback59 = "59_incidentes_captura_excel_rollback.sql";

    static Func<string, string> Campos(Dictionary<string, string> d)
    {
        return delegate (string k) { string v; return d.TryGetValue(k, out v) ? v : null; };
    }

    // Alta directa al procedimiento, como la manda un sitio: solo los
    // parametros dados (el resto, su default). Devuelve "ok" o el numero.
    static string CrearDirecto(string actor, string extra)
    {
        return CrearDirecto(actor, extra, "'2026-12-01T10:00:00'");
    }
    static string CrearDirecto(string actor, string extra, string inicio)
    {
        try
        {
            using (var cn = Abrir(Base))
                Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD'; DECLARE @af inc.AfectadoTipo, @id int, @v binary(8), @n bit; " +
                         "EXEC inc.usp_Incidente_Crear @Actor = N'" + actor + "', @Token = '" + Guid.NewGuid() + "', @Titulo = NULL, @Descripcion = NULL, " +
                         "@Severidad = 'SEV2', @Categoria = 'RED', @ImpactoNegocio = NULL, @InicioImpactoUtc = " + inicio + ", @Restringido = 0, " +
                         "@Afectados = @af, @IdIncidente = @id OUTPUT, @Version = @v OUTPUT, @Nuevo = @n OUTPUT" + extra + ";");
            return "ok";
        }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }

    // ---- E captura con los campos del Excel (sql/59)
    static void CapturaExcel()
    {
        string json;
        Check("E 59", "sin error", Script(Migracion59));
        Check("E 59 otra vez se niega", true, Script(Migracion59).StartsWith("50000:Migracion 59: 3 de los 3"));
        Check("E 59R sin datos nuevos", "sin error", Script(Rollback59));
        Check("E tras 59R: titulo obligatorio otra vez, sin columnas ni objetos de 59", "0/0/0",
              Uno("SELECT CONVERT(varchar(5), (SELECT is_nullable FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente') AND name = N'Titulo')) + '/' + " +
                  "CONVERT(varchar(5), (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente') AND name IN (N'Aplicacion', N'DuracionMin'))) + '/' + " +
                  "CONVERT(varchar(5), (SELECT COUNT(*) FROM sys.objects WHERE name IN (N'IncidenteBitacora', N'usp_Incidente_Sugerencias')))"));
        Check("E 59R otra vez se niega", true, Script(Rollback59).StartsWith("50000:Rollback 59: 4 de los 4"));
        Check("E 59 de nuevo", "sin error", Script(Migracion59));

        // Hora de Mexico de hace 3 h y 1 h, como las da <input type="datetime-local">.
        var mx = DashboardDataInfo.UtcAPresentacion(DateTime.UtcNow);
        Func<double, string> local = h => mx.AddHours(h).ToString("yyyy-MM-ddTHH:mm", CultureInfo.InvariantCulture);
        var campos = new Dictionary<string, string>
        {
            { "token", Guid.NewGuid().ToString() }, { "severidad", "SEV2" }, { "categoria", "RED" }, { "descripcion", "Caida de ventas" },
            { "estado", "RESUELTO" }, { "tipo", "MASIVO" }, { "aplicacion", "POS" }, { "notifico", "Tienda" }, { "categoria_ruta", "/POS/Caida" },
            { "ubicacion", "Varias sucursales" }, { "sucursales", "12" }, { "ticket_padre", "S2L-1" }, { "tickets_relacionados", "3" },
            { "ticket_problema", "PRB-9" }, { "otro_ticket", "ya no se captura" }, { "resolutor", "Mesa POS" }, { "solucion", "Se reinicio" },
            { "locucion_ivr", "1" }, { "ocurrio", local(-3.2) }, { "aviso_im", local(-3.1) }, { "inicio_impacto", local(-3) },
            { "fin_impacto", local(-1) }, { "bitacora", "REVISAR" }, { "bitacora_obs", "NotaEquipoXYZ" },
            { "afectados", "[{\"tipo\":\"SUCURSAL\",\"clave\":null,\"descripcion\":\"Sucursales\"},{\"tipo\":\"CEDIS\",\"clave\":null,\"descripcion\":\"CEDIS\"}]" },
        };
        ResultadoCrearIncidente alta = null;
        Check("E alta completa por el sitio (COORDINADOR)", "200", Http(() => alta = IncidentesAlmacen.Crear(Coord, IncidentesContrato.Crear(Campos(campos))), out json));
        var id = alta == null ? 0 : alta.IdIncidente;
        var d = IncidentesQueries.Detalle(Coord, id) ?? new Dictionary<string, object>();
        var inc = (Dictionary<string, object>)(d.ContainsKey("incidente") ? d["incidente"] : new Dictionary<string, object>());
        Func<string, string> v = k => inc.ContainsKey(k) && inc[k] != null ? Convert.ToString(inc[k], CultureInfo.InvariantCulture) : "null";
        Check("E detalle: campos del Excel (otro_ticket ya no se guarda)", "null/RESUELTO/MASIVO/POS/Tienda/Varias sucursales/12/S2L-1/3/PRB-9/null/Mesa POS/Se reinicio/True//POS/Caida",
              v("Titulo") + "/" + v("Estado") + "/" + v("Tipo") + "/" + v("Aplicacion") + "/" + v("QuienNotifico") + "/" + v("Ubicacion") + "/" +
              v("CantidadSucursales") + "/" + v("TicketPadre") + "/" + v("TicketsRelacionados") + "/" + v("TicketProblema") + "/" + v("OtroTicket") + "/" +
              v("Resolutor") + "/" + v("Solucion") + "/" + v("LocucionIvr") + "/" + v("CategoriaRuta"));
        Check("E duracion 120 min; Resuelto = fin del impacto; sin war room", "120/True/null",
              v("DuracionMin") + "/" + (v("ResueltoUtc") == v("FinImpactoUtc") && v("FinImpactoUtc") != "null") + "/" + v("WarRoomUtc"));
        Check("E afectados: un renglon por tipo", 2, ((List<Dictionary<string, object>>)d["afectados"]).Count);
        var bit = d.ContainsKey("bitacora") ? (Dictionary<string, object>)d["bitacora"] : null;
        Check("E bitacora para el equipo", "REVISAR/NotaEquipoXYZ", bit == null ? "null" : bit["Estado"] + "/" + bit["Observaciones"]);
        var dl = IncidentesQueries.Detalle(Lector, id);
        Check("E LECTOR: detalle sin bitacora (la base no la manda)", "True/False",
              (dl != null && dl["bitacora"] == null) + "/" + Json(dl).Contains("NotaEquipoXYZ"));
        Check("E la cuenta del sitio no lee la bitacora directo", "229", ComoSitio("SELECT * FROM inc.IncidenteBitacora;"));
        Check("E segundos en cero en lo guardado", "0", Uno("SELECT SUM(DATEPART(SECOND, InicioImpactoUtc) + DATEPART(SECOND, FinImpactoUtc)) FROM inc.Incidente WHERE IdIncidente = " + id));
        var filaLista = ((List<Dictionary<string, object>>)IncidentesQueries.Listar(Coord, new FiltrosIncidentes())["incidentes"])
                        .FirstOrDefault(f => Convert.ToInt32(f["IdIncidente"]) == id);
        Check("E lista: sin titulo, con tipo, aplicacion, ubicacion y duracion", "null/MASIVO/POS/Varias sucursales/120",
              filaLista == null ? "sin fila" : (filaLista["Titulo"] ?? "null") + "/" + filaLista["Tipo"] + "/" + filaLista["Aplicacion"] + "/" + filaLista["Ubicacion"] + "/" + filaLista["DuracionMin"]);
        var vivo = (Dictionary<string, object>)IncidentesQueries.Listar(Coord, new FiltrosIncidentes())["resumen"];
        Check("E KPI: el resuelto de hace 1 h cuenta en Resueltos7", true, Convert.ToInt32(vivo["Resueltos7"]) >= 1);

        Check("E LECTOR no registra", "51601", CrearDirecto(Lector, ", @Aplicacion = N'POS', @Estado = 'ABIERTO'"));
        Check("E sitio de antes (sin @Aplicacion) no registra: 51651", "51651", CrearDirecto(Coord, ""));
        Check("E pendiente sin fin vale", "ok", CrearDirecto(Coord, ", @Aplicacion = N'POS', @Estado = 'ABIERTO'"));
        Check("E resuelto sin fin = 51652", "51652", CrearDirecto(Coord, ", @Aplicacion = N'POS', @Estado = 'RESUELTO'"));
        Check("E fin antes del inicio = 51650", "51650", CrearDirecto(Coord, ", @Aplicacion = N'POS', @Estado = 'RESUELTO', @FinImpactoUtc = '2026-12-01T09:59:00'"));
        Check("E fin en el futuro = 51627", "51627", CrearDirecto(Coord, ", @Aplicacion = N'POS', @Estado = 'RESUELTO', @FinImpactoUtc = '2099-01-01T00:00:00'"));
        Check("E tipo invalido = 51653", "51653", CrearDirecto(Coord, ", @Aplicacion = N'POS', @Tipo = 'GRANDE'"));
        Check("E bitacora invalida = 51653", "51653", CrearDirecto(Coord, ", @Aplicacion = N'POS', @BitacoraEstado = 'SI'"));
        Check("E sucursales fuera de rango = 51654", "51654", CrearDirecto(Coord, ", @Aplicacion = N'POS', @CantidadSucursales = 5001"));
        Check("E aplicacion de 121 = 51609", "51609", CrearDirecto(Coord, ", @Aplicacion = N'" + new string('x', 121) + "'"));
        Check("E sin inicio = 51652", "51652", CrearDirecto(Coord, ", @Aplicacion = N'POS'", "NULL"));

        Dictionary<string, object> sug = null;
        Check("E sugerencias para el equipo", "200", Http(() => sug = IncidentesQueries.Sugerencias(Coord), out json));
        Func<string, int> cuantos = k => sug != null && sug.ContainsKey(k) ? ((List<string>)sug[k]).Count : -1;
        Check("E ...del Excel: aplicacion POS; tiendas con tope de 300; sin anulados", "True/True/False",
              (cuantos("APLICACION") > 0 && ((List<string>)sug["APLICACION"]).Contains("POS")) + "/" +
              (cuantos("UBICACION") > 0 && cuantos("UBICACION") <= 300) + "/" +
              (cuantos("UBICACION") > 0 && ((List<string>)sug["UBICACION"]).Contains("Tienda anulada")));
        Check("E sugerencias: LECTOR no", true, Http(() => IncidentesQueries.Sugerencias(Lector), out json).StartsWith("403"));

        Check("E 59R con datos capturados se niega", true, Script(Rollback59).StartsWith("50000:Rollback 59:") && Script(Rollback59).Contains("tienen datos"));
        Check("E ...y no quito nada", "1", Uno("SELECT COUNT(*) FROM sys.objects WHERE name = N'IncidenteBitacora'"));
    }

    const string Migracion58 = "58_incidentes_historico_indicadores.sql";
    const string Rollback58 = "58_incidentes_historico_indicadores_rollback.sql";

    static string Kpis(Dictionary<string, object> k)
    {
        if (k == null) return "null";
        return k["Activos"] + "/" + k["Criticos"] + "/" + k["Altos"] + "/" + k["Resueltos7"] + "/" + k["Resueltos30"] + "/" +
               Convert.ToString(k["ResolucionMin"], CultureInfo.InvariantCulture);
    }

    // ---- I indicadores del Excel (sql/58). Filas propias con fechas de 2030
    // para que ninguna otra seccion las vea; se borran al final.
    static void Indicadores()
    {
        var ahora = new DateTime(2030, 1, 10, 12, 0, 0);
        string json;
        Check("I sin sql/58: el sitio no truena (null)", "null", Kpis(IncidentesHistorico.Indicadores(Lector, ahora)));
        Check("I 58", "sin error", Script(Migracion58));
        Check("I 58: un objeto mas en inc (18)", "18", Uno("SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U','P','IF')"));
        Check("I sin filas de 2030: todo en cero, sin promedio", "0/0/0/0/0/", Kpis(IncidentesHistorico.Indicadores(Lector, ahora)));
        var filas = new[] {
            // id, estado, severidad, fin, duracion, anulado
            new object[] { 9001, " pendiente ", "S1", null, null, false },          // activo, critico (espacios y minusculas)
            new object[] { 9002, "Pendiente", "s2", null, null, false },            // activo, alto
            new object[] { 9003, "Pendiente", "S1", null, null, true },             // anulado: no cuenta
            new object[] { 9004, "Resuelto", "S3", "2030-01-09T08:00:00", 60, false },   // 7 y 30 dias
            new object[] { 9005, "RESUELTO", "S2", "2030-01-01T08:00:00", 120, false },  // solo 30 dias
            new object[] { 9006, "Resuelto", "S3", "2029-12-01T08:00:00", 999, false },  // fuera de 30
            new object[] { 9007, "Resuelto", "S3", "2030-01-08T08:00:00", -5, false },   // 7 dias; duracion negativa fuera del promedio
            new object[] { 9008, "Resuelto", "S3", "2030-01-11T08:00:00", 15, false },   // despues de @Ahora: no
            new object[] { 9009, "Resuelto", "S3", "2030-01-03T12:00:00", 30, false },   // justo hace 7 dias: solo 30
            new object[] { 9010, "Resuelto", "S3", "2030-01-09T09:00:00", null, false }, // 7 dias; sin duracion fuera del promedio
        };
        using (var cn = Abrir(Base))
            foreach (var f in filas)
                using (var c = new SqlCommand("INSERT crit.Incidente (IncidenteId, Fuente, Hoja, Fila, Estado, Severidad, FechaInicio, FechaFin, DuracionMin, CreadoEn, CreadoPor, Anulado) " +
                                              "VALUES (@id, 'EXCEL', N'KPI', @id, @e, @s, '2029-06-01T00:00:00', @fin, @dur, '2030-01-01T00:00:00', N'prueba', @anu)", cn))
                {
                    c.Parameters.Add("@id", SqlDbType.Int).Value = f[0];
                    c.Parameters.Add("@e", SqlDbType.NVarChar, 60).Value = f[1];
                    c.Parameters.Add("@s", SqlDbType.NVarChar, 60).Value = f[2];
                    c.Parameters.Add("@fin", SqlDbType.DateTime2).Value = f[3] == null ? (object)DBNull.Value : DateTime.Parse((string)f[3], CultureInfo.InvariantCulture);
                    c.Parameters.Add("@dur", SqlDbType.Int).Value = f[4] ?? DBNull.Value;
                    c.Parameters.Add("@anu", SqlDbType.Bit).Value = f[5];
                    c.ExecuteNonQuery();
                }
        var k = IncidentesHistorico.Indicadores(Lector, ahora);
        Check("I pendientes 2 (S1 1, S2 1), resueltos 7 dias 3, 30 dias 3 con promedio (60+120+30)/3", "2/1/1/3/3/70.000000", Kpis(k));
        Check("I la cuenta del sitio lo ejecuta (crit por cadena de propietarios)", "ok",
              ComoSitio("EXEC inc.usp_Historico_Indicadores @Actor = N'" + Lector + "', @Ahora = '2030-01-10T12:00:00';"));
        Check("I sin rol = 403", true, Http(() => IncidentesHistorico.Indicadores(Nadie, ahora), out json).StartsWith("403"));
        var vivo = (Dictionary<string, object>)IncidentesQueries.Listar(Lector, new FiltrosIncidentes())["resumen"];
        var suma = IncidentesHistorico.ConExcel(vivo, k);
        Check("I el resumen del sitio suma capturados + Excel", (Convert.ToInt32(vivo["Activos"]) + 2) + "/" + (Convert.ToInt32(vivo["Resueltos7"]) + 3),
              suma["Activos"] + "/" + suma["Resueltos7"]);
        Check("I 58 otra vez se niega (ya existe)", true, Script(Migracion58).StartsWith("50000:Migracion 58: inc.usp_Historico_Indicadores ya existe"));

        Exec(Base, "ALTER PROCEDURE inc.usp_Historico_Indicadores @Actor nvarchar(4000), @Ahora datetime2(0) AS SELECT Activos = 0;");
        Check("I 58R con el procedimiento cambiado se niega", true, Script(Rollback58).StartsWith("50000:Rollback 58: inc.usp_Historico_Indicadores no esta o no es el de sql/58"));
        Check("I ...y no lo quito", "1", Uno("SELECT COUNT(*) FROM sys.procedures WHERE object_id = OBJECT_ID(N'inc.usp_Historico_Indicadores')"));
        Exec(Base, "DROP PROCEDURE inc.usp_Historico_Indicadores;");
        Check("I 58 sobre la base limpia", "sin error", Script(Migracion58));
        Check("I 58R", "sin error", Script(Rollback58));
        Check("I tras 58R: el sitio sigue, sin Excel", "null/True", Kpis(IncidentesHistorico.Indicadores(Lector, ahora)) + "/" +
              (IncidentesHistorico.ConExcel(vivo, IncidentesHistorico.Indicadores(Lector, ahora))["Excel"] == null));
        Check("I 58R otra vez se niega", true, Script(Rollback58).StartsWith("50000:Rollback 58"));
        Check("I 58 de nuevo", "sin error", Script(Migracion58));
        Check("I 58 de nuevo: mismos numeros", "2/1/1/3/3/70.000000", Kpis(IncidentesHistorico.Indicadores(Lector, ahora)));
        Exec(Base, "DELETE crit.Incidente WHERE Hoja = N'KPI';");
        Check("I filas de prueba borradas", "767", Uno("SELECT COUNT(*) FROM crit.Incidente"));
    }

    const string Migracion57 = "57_incidentes_historico_pagina_bitacora.sql";

    // "@Pagina/huellas iguales a sql/52": "0/2" = los procedimientos siguen como los deja sql/52.
    static string Estado52()
    {
        return Uno(@"SELECT CONVERT(varchar(5), (SELECT COUNT(*) FROM sys.parameters WHERE object_id = OBJECT_ID(N'inc.usp_Historico_Listar') AND name = N'@Pagina')) + '/' +
            CONVERT(varchar(5), (SELECT COUNT(*) FROM (VALUES
              (N'inc.usp_Historico_Listar', N'PROCEDURE inc.usp_Historico_Listar', 0xE465484DFD4A384A14C527880730423647BE2E51100888D3DEE92AA414821EEC),
              (N'inc.usp_Historico_Detalle', N'PROCEDURE inc.usp_Historico_Detalle', 0xFCB5FCEA990AB353F4486FEB34AB2BDBBE897E160A7C6D2A1D2A79CA431CC89F)) AS h (Objeto, Cabecera, Huella)
            WHERE HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                  CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 2147483647),
                  NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')) = h.Huella))");
    }

    // ---- K guarda de la clave unica (se corre con la base en sql/52, tras 57R)
    static void Clave()
    {
        const string Niega = "50000:Migracion 57: crit.Incidente no tiene un indice unico";
        Check("K punto de partida: sql/52", "0/2", Estado52());
        Exec(Base, "ALTER TABLE crit.Incidente DROP CONSTRAINT PK_crit_Incidente;");
        var casos = new[] {
            new[] { "sin ninguna clave sobre IncidenteId", "" },
            new[] { "unico CON filtro", "CREATE UNIQUE INDEX UX_k ON crit.Incidente (IncidenteId) WHERE IncidenteId > 0;" },
            new[] { "unico compuesto (IncidenteId, Fila)", "CREATE UNIQUE INDEX UX_k ON crit.Incidente (IncidenteId, Fila);" },
            new[] { "unico deshabilitado", "CREATE UNIQUE INDEX UX_k ON crit.Incidente (IncidenteId); ALTER INDEX UX_k ON crit.Incidente DISABLE;" },
            new[] { "no unico", "CREATE INDEX UX_k ON crit.Incidente (IncidenteId);" },
            new[] { "unico sobre (Hoja, Fila) sin filtro y nada sobre IncidenteId", "CREATE UNIQUE INDEX UX_k ON crit.Incidente (Hoja, Fila);" },
        };
        foreach (var c in casos)
        {
            if (c[1].Length > 0) Exec(Base, c[1]);
            var r = Script(Migracion57);
            Check("K " + c[0] + ": 57 se niega", true, r.StartsWith(Niega));
            Check("K " + c[0] + ": no cambio nada", "0/2", Estado52());
            if (c[1].Length > 0) Exec(Base, "DROP INDEX UX_k ON crit.Incidente;");
        }
        Exec(Base, "CREATE UNIQUE NONCLUSTERED INDEX UX_k ON crit.Incidente (IncidenteId) INCLUDE (Hoja, Fila);");
        Check("K unico no PK con columnas incluidas: 57 pasa", "sin error", Script(Migracion57));
        Check("K ...y 57R lo deshace", "sin error", Script("57_incidentes_historico_pagina_bitacora_rollback.sql"));
        Exec(Base, "DROP INDEX UX_k ON crit.Incidente; ALTER TABLE crit.Incidente ADD CONSTRAINT PK_crit_Incidente PRIMARY KEY CLUSTERED (IncidenteId);");
        Check("K PK restaurada, de vuelta en sql/52", "0/2", Estado52());
    }

    // Ids del periodo en el orden que promete sql/57, leidos directo como dbo.
    static string OrdenEsperado(string desde, string hasta)
    {
        return Uno("SELECT STUFF((SELECT ',' + CONVERT(varchar(12), IncidenteId) FROM crit.Incidente WHERE Anulado = 0 AND FechaInicio >= '" + desde +
                   "' AND FechaInicio < '" + hasta + "' ORDER BY FechaInicio DESC, IncidenteId DESC FOR XML PATH(''), TYPE).value('.', 'varchar(max)'), 1, 1, '')");
    }

    static string ListarPagina(string actor, string desde, string hasta, string texto, int? pagina)
    {
        return Llamar("inc.usp_Historico_Listar", delegate (SqlCommand c)
        {
            c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor;
            c.Parameters.Add("@Desde", SqlDbType.Date).Value = DateTime.Parse(desde, CultureInfo.InvariantCulture);
            c.Parameters.Add("@Hasta", SqlDbType.Date).Value = DateTime.Parse(hasta, CultureInfo.InvariantCulture);
            c.Parameters.Add("@Texto", SqlDbType.NVarChar, 4000).Value = (object)texto ?? DBNull.Value;
            c.Parameters.Add("@Pagina", SqlDbType.Int).Value = (object)pagina ?? DBNull.Value;
        });
    }
    static string Resumen()
    {
        var r = Resultado.Tables[1].Rows[0];
        return r["Total"] + "/" + r["Pagina"] + "/" + r["Paginas"] + "/" + r["PorPagina"];
    }
    static string Json(object o) { return Regex.Unescape(new JavaScriptSerializer().Serialize(o)); }

    // ---- G paginas (sql/57)
    static void Paginas()
    {
        Check("G pagina 1: 100 filas", "ok/100/510/1/6/100", ListarPagina(Lector, "2025-06-01", "2025-07-01", null, 1) + "/" + Resultado.Tables[0].Rows.Count + "/" + Resumen());
        var p1 = Ids();
        Check("G pagina 1 empieza por la mas reciente", true, p1.StartsWith("1509,1508,"));
        ListarPagina(Lector, "2025-06-01", "2025-07-01", null, 2);
        Check("G pagina 2: las siguientes 100", true, Ids().StartsWith("1409,") && Resultado.Tables[0].Rows.Count == 100);
        Check("G ultima pagina incompleta (10)", "ok/10/510/6/6/100", ListarPagina(Lector, "2025-06-01", "2025-07-01", null, 6) + "/" + Resultado.Tables[0].Rows.Count + "/" + Resumen());
        Check("G ultima: las 10 mas viejas", "1009,1008,1007,1006,1005,1004,1003,1002,1001,1000", Ids());
        Check("G despues de la ultima = la ultima", "ok/10/510/6/6/100", ListarPagina(Lector, "2025-06-01", "2025-07-01", null, 999) + "/" + Resultado.Tables[0].Rows.Count + "/" + Resumen());
        Check("G pagina 0 = 51642", "51642", ListarPagina(Lector, "2025-06-01", "2025-07-01", null, 0));
        Check("G pagina negativa = 51642", "51642", ListarPagina(Lector, "2025-06-01", "2025-07-01", null, -3));
        Check("G pagina enorme no desborda", "ok/6", ListarPagina(Lector, "2025-06-01", "2025-07-01", null, int.MaxValue) + "/" + Resultado.Tables[1].Rows[0]["Pagina"]);
        Check("G vacio: 0 filas, pagina 1 de 0", "ok/0/0/1/0/100", ListarPagina(Lector, "2020-01-01", "2020-02-01", null, 1) + "/" + Resultado.Tables[0].Rows.Count + "/" + Resumen());
        Check("G sin rol = 51601 (antes de paginar)", "51601", ListarPagina(Gestor, "2025-06-01", "2025-07-01", null, 1));
        // Filtro antes de paginar: "Masiva 50" casa 11 filas (50, 500..509).
        Check("G total del filtro activo", "ok/11/11/1/1/100", ListarPagina(Lector, "2025-06-01", "2025-07-01", "Masiva 50", 1) + "/" + Resultado.Tables[0].Rows.Count + "/" + Resumen());
        Check("G el filtro no se pierde en la pagina 2 (no hay)", "ok/11/1/1", ListarPagina(Lector, "2025-06-01", "2025-07-01", "Masiva 50", 2) + "/" + Resultado.Tables[1].Rows[0]["Total"] + "/" + Resultado.Tables[1].Rows[0]["Pagina"] + "/" + Resultado.Tables[1].Rows[0]["Paginas"]);
        Check("G anulados no cuentan en el total", "ok/3", ListarPagina(Lector, "2026-03-01", "2026-04-01", null, 1) + "/" + Resultado.Tables[1].Rows[0]["Total"]);
        Check("G SinFecha sigue en el resumen", "1", Resultado.Tables[1].Rows[0]["SinFecha"]);
        Check("G columnas de la lista iguales a sql/52 (sin Hoja/Fila)", "False/False/True", Resultado.Tables[0].Columns.Contains("Hoja") + "/" + Resultado.Tables[0].Columns.Contains("Fila") + "/" + Resultado.Tables[0].Columns.Contains("TicketsMA"));

        // 250 empates exactos de FechaInicio: tres paginas sin repetidos ni faltantes, y el mismo orden dos veces.
        var vistos = new List<string>();
        for (var p = 1; p <= 3; p++)
        {
            ListarPagina(Lector, "2024-01-15", "2024-01-16", null, p);
            vistos.AddRange(Ids().Split(','));
        }
        Check("G empates: 250 en 3 paginas", "250/250", vistos.Count + "/" + vistos.Distinct().Count());
        var otraVez = new List<string>();
        for (var p = 1; p <= 3; p++) { ListarPagina(Lector, "2024-01-15", "2024-01-16", null, p); otraVez.AddRange(Ids().Split(',')); }
        Check("G empates: mismo orden en otra lectura", string.Join(",", vistos), string.Join(",", otraVez));
        Check("G empates: exactamente FechaInicio DESC, IncidenteId DESC", OrdenEsperado("2024-01-15", "2024-01-16"), string.Join(",", vistos));

        // Una fila por incidente: la lista lee solo crit.Incidente (TicketsMA es un COUNT escalar).
        Check("G la lista no tiene JOIN", false, Regex.IsMatch(Uno("SELECT OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Listar'))"), @"\bJOIN\b", RegexOptions.IgnoreCase));
        ListarPagina(Lector, "2026-03-01", "2026-04-01", null, 1);
        var una = new List<string>();
        foreach (DataRow r in Resultado.Tables[0].Rows) if (Convert.ToInt32(r["IncidenteId"]) == 1) una.Add(Convert.ToString(r["TicketsMA"], CultureInfo.InvariantCulture));
        Check("G incidente con 2 tickets: una sola fila, TicketsMA = 2", "2", string.Join(",", una));
        var todas = new List<string>();
        for (var p = 1; p <= 6; p++) { ListarPagina(Lector, "2025-06-01", "2025-07-01", null, p); todas.AddRange(Ids().Split(',')); }
        Check("G 6 paginas: 510 filas, 510 incidentes distintos", "510/510", todas.Count + "/" + todas.Distinct().Count());
        Check("G 6 paginas: exactamente FechaInicio DESC, IncidenteId DESC", OrdenEsperado("2025-06-01", "2025-07-01"), string.Join(",", todas));

        // La clase del sitio: siempre pide pagina.
        string json;
        Dictionary<string, object> lista = null;
        Check("G clase: pagina 2", "200", Http(() => lista = IncidentesHistorico.Listar(Lector, IncidentesHistorico.Periodo("2025-06-01", "2025-06-30", null), 2), out json));
        var res = (Dictionary<string, object>)lista["resumen"];
        Check("G clase: 100 registros y resumen", "100/510/2/6/100", ((List<Dictionary<string, object>>)lista["registros"]).Count + "/" + res["Total"] + "/" + res["Pagina"] + "/" + res["Paginas"] + "/" + res["PorPagina"]);
        Check("G clase: nunca el tope de 500", false, res.ContainsKey("Maximo"));
    }

    // ---- B bitacora del equipo (D-12)
    static void Bitacora()
    {
        Check("B base: LECTOR no recibe el resultado de bitacora", "ok/2/False/False", Detalle(Lector, 1) + "/" + Resultado.Tables.Count + "/" +
              Resultado.Tables[0].Columns.Contains("BitacoraIM") + "/" + Resultado.Tables[0].Columns.Contains("Observaciones"));
        Check("B base: RESPONDEDOR tampoco", "ok/2", Detalle(Resp, 1) + "/" + Resultado.Tables.Count);
        foreach (var q in new[] { Coord, Global })
            Check("B base: " + q + " recibe bitacora y observaciones", "ok/3/Revisar/NotaPrivadaXYZ; clave: Zx9q", Detalle(q, 1) + "/" + Resultado.Tables.Count + "/" +
                  Resultado.Tables[2].Rows[0]["BitacoraIM"] + "/" + Resultado.Tables[2].Rows[0]["Observaciones"]);
        Check("B base: el resto del detalle igual para LECTOR (tickets)", "ok/2", Detalle(Lector, 1) + "/" + Resultado.Tables[1].Rows.Count);
        Check("B base: sin rol sigue en 51601", "51601", Detalle(Nadie, 1));

        Dictionary<string, object> d = null;
        string json;
        Check("B clase equipo", "200", Http(() => d = IncidentesHistorico.Detalle(Coord, 1, true), out json));
        json = Regex.Unescape(json);
        Check("B clase equipo: los dos campos y bitacora = true", true, json.Contains("\"BitacoraIM\":\"Revisar\"") && json.Contains("NotaPrivadaXYZ") && json.Contains("\"bitacora\":true"));
        Check("B clase equipo: la contraseña de Observaciones tapada", true, json.Contains("clave: ****") && !json.Contains("Zx9q"));
        Check("B clase LECTOR", "200", Http(() => d = IncidentesHistorico.Detalle(Lector, 1, false), out json));
        json = Regex.Unescape(json);
        Check("B clase LECTOR: sin los campos ni sus valores", false, json.Contains("BitacoraIM") || json.Contains("Observaciones") || json.Contains("NotaPrivadaXYZ"));
        Check("B clase LECTOR: bitacora = false y el resto visible", true, json.Contains("\"bitacora\":false") && json.Contains("\"Solucion\"") && json.Contains("S2L-1"));
        // El sitio cree que es equipo pero la base no (rol cambiado): gana el "no".
        Check("B clase: equipo para el sitio, LECTOR para la base", "200", Http(() => d = IncidentesHistorico.Detalle(Lector, 1, true), out json));
        Check("B ... sin valores y bitacora = false", true, !Regex.Unescape(json).Contains("NotaPrivadaXYZ") && json.Contains("\"bitacora\":false"));
    }

    // ---- B por el handler, de punta a punta: identidad de IIS, rol del modelo central.
    static void Handlers()
    {
        AccesoIncidentes.LeerAjuste = delegate (string clave) { return "true"; };
        string cuerpo;
        Check("B handler LECTOR = 200", 200, Correr(new IncidentesHistoricoDetalle(), Lector, "id=1", out cuerpo));
        cuerpo = Regex.Unescape(cuerpo);
        Check("B handler LECTOR: sin bitacora ni observaciones", false, cuerpo.Contains("NotaPrivadaXYZ") || cuerpo.Contains("\"BitacoraIM\"") || cuerpo.Contains("\"Observaciones\""));
        Check("B handler LECTOR: el resto del detalle", true, cuerpo.Contains("S2L-1") && cuerpo.Contains("contraseña: ****") && !cuerpo.Contains("Abc123"));
        Correr(new IncidentesHistoricoDetalle(), Lector, "id=1&bitacora=1&verBitacora=true&rol=ADMIN&equipo=1", out cuerpo);
        Check("B handler LECTOR con parametros inventados: igual", false, Regex.Unescape(cuerpo).Contains("NotaPrivadaXYZ"));
        Correr(new IncidentesHistoricoDetalle(), Resp, "id=1", out cuerpo);
        Check("B handler RESPONDEDOR: sin bitacora", false, Regex.Unescape(cuerpo).Contains("NotaPrivadaXYZ"));
        foreach (var q in new[] { Coord, Global })
        {
            Check("B handler " + q + " = 200", 200, Correr(new IncidentesHistoricoDetalle(), q, "id=1", out cuerpo));
            cuerpo = Regex.Unescape(cuerpo);
            Check("B handler " + q + ": bitacora y observaciones (tapadas)", true, cuerpo.Contains("\"BitacoraIM\":\"Revisar\"") && cuerpo.Contains("NotaPrivadaXYZ; clave: ****") && cuerpo.Contains("\"bitacora\":true"));
        }
        Check("B handler sin rol = 403", 403, Correr(new IncidentesHistoricoDetalle(), Nadie, "id=1", out cuerpo));
        Check("B handler sin rol: sin datos", false, cuerpo.Contains("registro") || cuerpo.Contains("NotaPrivadaXYZ"));
        var fuente = AccesoModulo.Fuente;
        AccesoModulo.Fuente = new AutorizacionQueFalla();
        Check("B handler: rol que no se puede leer = 403 (equipo incluido)", 403, Correr(new IncidentesHistoricoDetalle(), Coord, "id=1", out cuerpo));
        Check("B handler: ... sin datos", false, cuerpo.Contains("registro") || cuerpo.Contains("NotaPrivadaXYZ"));
        AccesoModulo.Fuente = fuente;

        Check("G handler pagina 2", 200, Correr(new IncidentesHistoricoLista(), Lector, "desde=2025-06-01&hasta=2025-06-30&pagina=2", out cuerpo));
        Check("G handler: resumen de la pagina", true, cuerpo.Contains("\"Pagina\":2") && cuerpo.Contains("\"Paginas\":6") && cuerpo.Contains("\"Total\":510"));
        Check("G handler sin pagina = la 1", true, Correr(new IncidentesHistoricoLista(), Lector, "desde=2025-06-01&hasta=2025-06-30", out cuerpo) == 200 && cuerpo.Contains("\"Pagina\":1"));
        foreach (var mala in new[] { "0", "-1", "x", "1.5", "100001", "2147483648" })
            Check("G handler pagina=" + mala + " = 400", 400, Correr(new IncidentesHistoricoLista(), Lector, "desde=2025-06-01&hasta=2025-06-30&pagina=" + mala, out cuerpo));
    }

    static int Correr(IHttpHandler h, string cuenta, string query, out string cuerpo)
    {
        var sw = new StringWriter();
        var ctx = new HttpContext(new HttpRequest("x", "http://localhost/handlers/x.ashx", query), new HttpResponse(sw));
        ctx.User = new GenericPrincipal(new GenericIdentity(cuenta, "Negotiate"), new string[0]);
        HttpContext.Current = ctx;
        h.ProcessRequest(ctx);
        cuerpo = sw.ToString();
        HttpContext.Current = null;
        return ctx.Response.StatusCode;
    }
}
