// Prueba de sql/69 (estados, edicion de capturados y del Excel, "Notificado /
// Enterado", Incident managers con acceso a todo) contra una base DESECHABLE
// de SQL Server LocalDB (GestionAdminPrueba_Gest<n>, exenta de aprobacion; se
// borra al final). Nunca toca la VM, QA ni Tickets_Proactivanet.
//
// Migraciones 51 a 64 y 69. crit.Incidente con IncidenteId IDENTITY, como en
// QA. Lo que hace el sitio va como PROACTIVANETAD (DENY sobre las tablas de
// inc y sobre crit): una llamada directa a un procedimiento es exactamente lo
// que podria hacer quien se salte la pagina.
//
//   M   69 se aplica; otra vez se niega; 69R recien aplicada vuelve exacto y
//       69 se vuelve a aplicar; con cambios o marcas 69R se niega.
//   I   Incident managers (COORDINADOR / ADMIN): ven y editan lo de otros,
//       lo restringido y lo de supervisores, sin VER_RESTRINGIDOS.
//   E   permisos por fila: LECTOR no; RESPONDEDOR solo donde participa;
//       supervisor solo registros de supervisor, sin restringir ni bitacora;
//       la cuenta del sitio no escribe las tablas directo.
//   S   estados: En curso / En monitoreo / Cancelado sin fin, Resuelto con
//       fin; cancelado se queda (lista y detalle) y no cuenta como activo;
//       version vieja 51607, sin cambios 51608, campo desconocido 51661.
//   N   notificado: marcar el equipo, quitar solo ADMIN (51660), repetir no
//       deja rastro; supervisor no. En el Excel la marca es BitacoraIM =
//       'Notificado' (sin tabla aparte): quien y cuando salen del rastro y
//       quitarla devuelve el valor del libro; marcar no cuenta como editar.
//   H   Excel: con la carga abierta 51663; cada campo cambiado queda en
//       inc.HistoricoCambio (antes, despues, quien, hoja y fila); huella
//       vieja 51607; duracion, anio y mes siguen a las fechas; "Editado" en
//       la lista; los cambios de bitacora no llegan a quien no es equipo.
//   K   KPIs del Excel: En curso y En monitoreo son activos.
//   D   sql/70 "Se reporta a Direccion": se aplica, otra vez se niega, 70R
//       ida y vuelta; solo el equipo lo marca al registrar y al editar,
//       cualquier IM lo quita, queda en la linea de tiempo y en la descarga
//       (vacio en el Excel); con marcas 70R se niega.
//   C   el sitio (App_Code) contra la base: editar, editar el Excel y
//       notificar con los tipos de verdad; el detalle trae huella y cambios.
//   R   sql/71: sin 69 se niega; quita CargaExcelCerrada de editar y marcar
//       el Excel (sin la clave en crit.Parametro se edita y se marca); siguen
//       roles, 51660, huella 51607, rastro y que un error no cambie nada;
//       71R vuelve a exigirla.
//   A   sql/72: afectado SUCURSAL; sin 70 se niega; ida y vuelta 72/72R;
//       el sitio ya no acepta SISTEMA ni SERVICIO, guarda Sucursales y el
//       detalle lo devuelve; lo ya guardado como SISTEMA sigue valido; 72R
//       con Sucursales guardadas se niega.
//   F   sql/73: afectados al editar; sin 72 o sin 73 se niega; ida y vuelta
//       73/73R; quitar retira (no borra), agregar inserta, los viejos se
//       conservan o se quitan pero no se agregan (51624), el mismo conjunto
//       en otro orden no es cambio (51608), mismos permisos que editar,
//       version vieja 51607; queda en la linea de tiempo; el sitio normaliza
//       y rechaza un tipo desconocido; 73R deja los afectados como estan.
//   L   sql/74: la lista trae ReporteDireccion para resaltar; sin 69 como
//       la deja (huella) se niega; ida y vuelta 74/74R; la marca llega al
//       equipo y a LECTOR; el Excel nunca la trae.
//   P   sql/75: sin el registro de Masivo 2026 fila 867 se niega; marca ese
//       registro del Excel (lista para todos, sin "Editado"; quien y cuando
//       solo al equipo); otra vez se niega; ida y vuelta 75/75R.
//   W   sql/76 "Causa de Modo Autonomo": sin crit.Causa, con otro dueño o
//       repetida se niega; ida y vuelta 76/76R. Solo activas, en orden y por
//       el procedimiento (crit.Causa directo = 229). Alta y edicion por el
//       sitio: las tres aplicaciones la guardan, otra la deja en NULL, lo
//       inexistente o inactivo = 51664; cada cambio con anterior, nuevo,
//       quien y cuando. En el Excel la causa es la Categoria. La
//       clasificacion del reporte y crit.TicketMA no cambian.
//   Y   sql/86 (opcional) Ehub: sin 86 todo queda como en 76 y el sitio no lo
//       ofrece; con 86, solo Ehub y AGLSEHUBDB (no Jobs de eHub ni
//       corpehubdbcons), con alta, edicion, validacion, historial y Excel como W;
//       sin 76 se niega; 86R se niega con causas en Ehub.
//   Z   sql/87: cada nombre repetido queda con el correcto, con rastro y sin
//       tocar AplicacionMA; se puede repetir tras otra carga del Excel; 87R
//       respeta lo editado despues.
//
// Compilar (C# 5) y correr con cwd = raiz del repo:
//   csc /nologo /target:library /out:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll App_Code\*.cs
//   csc /nologo /out:IncidentesGestionSqlLocalDbSmoke.exe /r:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll tools\tests\IncidentesGestionSqlLocalDbSmoke.cs
//   IncidentesGestionSqlLocalDbSmoke.exe
using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

public static class IncidentesGestionSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    const string Global = @"SORIANA\T_ADM";
    const string Lector = @"SORIANA\T_LECTOR";
    const string Resp = @"SORIANA\T_RESP";
    const string Coord = @"SORIANA\T_COORD";
    const string Coord2 = @"SORIANA\T_COORD2";
    const string Admin = @"SORIANA\T_INCADM";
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

    // crit con la forma de QA: IncidenteId IDENTITY; el 3 anulado.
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
CREATE TABLE crit.Parametro (Clave varchar(60) NOT NULL PRIMARY KEY, Valor nvarchar(400) NULL);
INSERT crit.Parametro VALUES ('CargaExcelCerrada', N'0');
INSERT crit.Incidente (Fuente, Hoja, Fila, Anio, Mes, FechaInicio, FechaFin, DuracionMin, Tienda, TiendaNumero, TiendaNombre, Tipo, Severidad,
                       Estado, Aplicacion, TicketPadre, TicketPadreCodigo, BitacoraIM, Observaciones, CreadoEn, CreadoPor, Anulado) VALUES
 ('Excel', N'2026', 10, 2026, N'03 MAR', '2026-03-10T10:00:00', '2026-03-10T11:00:00', 60, N'Tienda 1', 1, N'Uno', N'Masivo', N'S1',
  N'Pendiente', N'POS', N'IM123', N'IM123', N'Revisar', N'NotaPrivadaXYZ', '2026-12-01', N'cargador', 0),
 ('Excel', N'2026', 11, 2026, N'04 ABR', '2026-04-10T10:00:00', '2026-04-10T10:30:00', 30, N'Tienda 2', 2, N'Dos', N'Puntual', N'S3',
  N'Resuelto', N'SAP', NULL, NULL, NULL, NULL, '2026-12-01', N'cargador', 0),
 ('Excel', N'2026', 12, 2026, N'05 MAY', '2026-05-10T10:00:00', NULL, NULL, N'Tienda 3', 3, N'Tres', N'Puntual', N'S2',
  N'Pendiente', N'SAP', NULL, NULL, NULL, NULL, '2026-12-01', N'cargador', 1);";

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
    static void P(SqlCommand c, string nombre, SqlDbType tipo, object valor) { c.Parameters.Add(nombre, tipo).Value = valor ?? DBNull.Value; }
    static void Texto(SqlCommand c, string nombre, string valor) { c.Parameters.Add(nombre, SqlDbType.NVarChar, 4000).Value = (object)valor ?? DBNull.Value; }
    static SqlParameter Salida(SqlCommand c, string nombre, SqlDbType tipo, int tam)
    {
        var p = tam > 0 ? c.Parameters.Add(nombre, tipo, tam) : c.Parameters.Add(nombre, tipo);
        p.Direction = ParameterDirection.Output;
        return p;
    }
    static void Cambios(SqlCommand c, string[] kv)
    {
        var t = new DataTable(); t.Columns.Add("Campo", typeof(string)); t.Columns.Add("Valor", typeof(string));
        for (var i = 0; i < kv.Length; i += 2) t.Rows.Add(kv[i], (object)kv[i + 1] ?? DBNull.Value);
        var p = c.Parameters.Add("@Cambios", SqlDbType.Structured); p.TypeName = "inc.CampoValorTipo"; p.Value = t;
    }

    static string Asignar(string usuario, params string[] roles)
    {
        return Llamar("adm.usp_Autorizacion_Asignar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", Global); Texto(c, "@Usuario", usuario);
            Texto(c, "@Nombre", null); Texto(c, "@Correo", null); Texto(c, "@Motivo", "prueba");
            var tm = new DataTable(); tm.Columns.Add("Codigo", typeof(string)); tm.Rows.Add("INCIDENTES");
            var pm = c.Parameters.Add("@Modulos", SqlDbType.Structured); pm.TypeName = "adm.CodigoAutorizacionTipo"; pm.Value = tm;
            var tr = new DataTable(); tr.Columns.Add("Modulo", typeof(string)); tr.Columns.Add("Rol", typeof(string));
            foreach (var r in roles) tr.Rows.Add("INCIDENTES", r);
            var pr = c.Parameters.Add("@Roles", SqlDbType.Structured); pr.TypeName = "adm.AsignacionAutorizacionTipo"; pr.Value = tr;
            c.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = DBNull.Value;
            Salida(c, "@VersionNueva", SqlDbType.Binary, 8);
        });
    }

    // "ok:<id>" o el numero de error.
    static string Crear(string actor, string categoria, bool restringido, string estado, DateTime? fin, bool? notificado, bool? reporte = null)
    {
        SqlParameter id = null;
        var r = Llamar("inc.usp_Incidente_Crear", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor);
            P(c, "@Token", SqlDbType.UniqueIdentifier, Guid.NewGuid());
            Texto(c, "@Titulo", "t " + estado); Texto(c, "@Descripcion", "d");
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
            c.Parameters.Add("@Estado", SqlDbType.VarChar, 30).Value = estado;
            Texto(c, "@Aplicacion", "POS");
            P(c, "@FinImpactoUtc", SqlDbType.DateTime2, fin);
            if (notificado != null) P(c, "@Notificado", SqlDbType.Bit, notificado.Value);
            if (reporte != null) P(c, "@ReporteDireccion", SqlDbType.Bit, reporte.Value);
        });
        return r == "ok" ? "ok:" + id.Value : r;
    }
    static int IdDe(string r) { return int.Parse(r.Substring(3), CultureInfo.InvariantCulture); }
    static byte[] VersionDe(int id)
    {
        using (var cn = Abrir(Base)) using (var c = new SqlCommand("SELECT CONVERT(binary(8), Version) FROM inc.Incidente WHERE IdIncidente = " + id, cn))
            return (byte[])c.ExecuteScalar();
    }
    static string Editar(string actor, int id, byte[] version, params string[] kv)
    {
        return Llamar("inc.usp_Incidente_Editar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor); P(c, "@IdIncidente", SqlDbType.Int, id);
            c.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = version;
            Cambios(c, kv);
            Salida(c, "@VersionNueva", SqlDbType.Binary, 8);
        });
    }
    static string Editar(string actor, int id, params string[] kv) { return Editar(actor, id, VersionDe(id), kv); }

    static byte[] HuellaExcel(int id)
    {
        using (var cn = Abrir(Base)) using (var c = new SqlCommand("SELECT Version FROM inc.tvf_HistoricoVersion(" + id + ")", cn))
            return (byte[])c.ExecuteScalar();
    }
    static string EditarExcel(string actor, int id, byte[] version, params string[] kv)
    {
        return Llamar("inc.usp_Historico_Editar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor); P(c, "@IncidenteId", SqlDbType.Int, id);
            c.Parameters.Add("@Version", SqlDbType.VarBinary, 32).Value = (object)version ?? DBNull.Value;
            Cambios(c, kv);
            Salida(c, "@VersionNueva", SqlDbType.VarBinary, 32);
        });
    }
    static string EditarExcel(string actor, int id, params string[] kv) { return EditarExcel(actor, id, HuellaExcel(id), kv); }

    static string Notificar(string actor, string origen, int id, bool marca)
    {
        return Llamar("inc.usp_Bitacora_Notificar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor); c.Parameters.Add("@Origen", SqlDbType.VarChar, 10).Value = origen;
            P(c, "@Id", SqlDbType.Int, id); P(c, "@Notificado", SqlDbType.Bit, marca);
        });
    }

    // Detalle capturado: "-" si no lo ve; si lo ve, PuedeEditar.
    static string Detalle(string actor, int id)
    {
        var r = Llamar("inc.usp_Incidente_Detalle", delegate (SqlCommand c) { Texto(c, "@Actor", actor); P(c, "@IdIncidente", SqlDbType.Int, id); });
        if (r != "ok") return r;
        var t = Resultado.Tables[0];
        return t.Rows.Count == 0 ? "-" : "E" + t.Rows[0]["PuedeEditar"];
    }
    static DateTime HastaLista = new DateTime(2026, 12, 14);
    static string LlamarLista(string actor)
    {
        return Llamar("inc.usp_Historico_Listar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor);
            P(c, "@Desde", SqlDbType.Date, new DateTime(2025, 12, 15)); P(c, "@Hasta", SqlDbType.Date, HastaLista);
            Texto(c, "@Texto", null); P(c, "@Pagina", SqlDbType.Int, 1); P(c, "@OffsetMin", SqlDbType.Int, -360);
        });
    }
    // Lista unica: "C<id>:<Estado>" / "X<id>:<Estado>:<Editado>".
    static string Lista(string actor)
    {
        var r = LlamarLista(actor);
        if (r != "ok") return r;
        return string.Join(",", Resultado.Tables[0].Rows.Cast<DataRow>().OrderBy(x => (bool)x["Captura"] ? 0 : 1).ThenBy(x => (int)x["IncidenteId"])
            .Select(x => ((bool)x["Captura"] ? "C" : "X") + x["IncidenteId"] + ":" + x["Estado"] + ((bool)x["Captura"] ? "" : ":" + ((bool)x["Editado"] ? "1" : "0"))));
    }
    // Filas con ReporteDireccion = 1 ("C<id>" / "X<id>"), "-" ninguna.
    static string ListaDireccion(string actor)
    {
        var r = LlamarLista(actor);
        if (r != "ok") return r;
        var t = Resultado.Tables[0];
        if (!t.Columns.Contains("ReporteDireccion")) return "sin columna";
        var s = string.Join(",", t.Rows.Cast<DataRow>().Where(x => (bool)x["ReporteDireccion"])
            .Select(x => ((bool)x["Captura"] ? "C" : "X") + x["IncidenteId"]));
        return s.Length == 0 ? "-" : s;
    }
    static string ActivosSitio(string actor)
    {
        Llamar("inc.usp_Incidente_Listar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", actor);
            foreach (var n in new[] { "@Severidades", "@Estados", "@Categorias" })
            {
                var t = new DataTable(); t.Columns.Add("Clave", typeof(string));
                var p = c.Parameters.Add(n, SqlDbType.Structured); p.TypeName = "inc.ClaveTipo"; p.Value = t;
            }
        });
        return Convert.ToString(Resultado.Tables[1].Rows[0]["Activos"], CultureInfo.InvariantCulture);
    }

    public static int Main()
    {
        var exe = Process.GetCurrentProcess().MainModule.FileName;
        if (Environment.GetEnvironmentVariable("GEST_BASE") == null)
        {
            var db = "GestionAdminPrueba_Gest" + DateTime.Now.Ticks % 100000;
            File.WriteAllText(exe + ".config",
                "<?xml version=\"1.0\"?><configuration><connectionStrings><add name=\"TicketsProactivanet\" connectionString=\"" +
                Servidor + "Database=" + db + ";Pooling=false;\" /></connectionStrings></configuration>");
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Environment.CurrentDirectory };
            psi.EnvironmentVariables["GEST_BASE"] = db;
            var p = Process.Start(psi);
            p.WaitForExit();
            File.Delete(exe + ".config");
            return p.ExitCode;
        }
        Base = Environment.GetEnvironmentVariable("GEST_BASE");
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
        // ---- M migraciones
        Preparar();
        foreach (var m in new[] { "51_incidentes.sql", "51_incidentes_permisos.sql", "52_incidentes_historico.sql", "53_autorizacion_central.sql",
                                  "54_incidentes_autorizacion_central.sql", "55_rol_gestor_iniciativas.sql", "56_incidentes_quitar_roles_viejos.sql",
                                  "57_incidentes_historico_pagina_bitacora.sql", "58_incidentes_historico_indicadores.sql", "59_incidentes_captura_excel.sql",
                                  "60_incidentes_historico_filtros.sql", "61_incidentes_historico_exportar.sql", "62_incidentes_vista_unica.sql",
                                  "63_incidentes_supervisor.sql", "64_incidentes_historico_identidad.sql" })
            Check("M " + m, "sin error", Script(m));
        Exec(Base, "DENY SELECT ON SCHEMA::crit TO [PROACTIVANETAD];");
        Check("A 72 sin 70 se niega", true, Script("72_incidentes_afectado_sucursal.sql").StartsWith("50000:Migracion 72: inc.usp_Incidente_Crear no esta como la deja sql/70"));
        Check("R 71 sin 69 se niega", true, Script("71_historico_sin_carga_excel.sql").StartsWith("50000:Migracion 71: sql/69 no esta aplicada"));
        Check("M 69", "sin error", Script("69_incidentes_gestion.sql"));
        Check("M 69 otra vez se niega", true, Script("69_incidentes_gestion.sql").StartsWith("50000:Migracion 69: 7 de los 7"));
        Check("M 69R recien aplicada", "sin error", Script("69_incidentes_gestion_rollback.sql"));
        Check("M ... sin restos", "0/0", Uno("SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.IncidenteBitacora') AND name LIKE N'Notificado%'") + "/" +
              Uno("SELECT COUNT(*) FROM sys.objects WHERE name IN (N'HistoricoCambio', N'usp_Incidente_Editar')"));
        Exec(Base, "UPDATE crit.Incidente SET BitacoraIM = N'Notificado' WHERE IncidenteId = 2;");
        Check("M 69 se niega si el libro ya trae Notificado en BitacoraIM", true,
              Script("69_incidentes_gestion.sql").StartsWith("50000:Migracion 69: 1 registros del Excel ya dicen Notificado"));
        Exec(Base, "UPDATE crit.Incidente SET BitacoraIM = NULL WHERE IncidenteId = 2;");
        Check("M 69 de nuevo", "sin error", Script("69_incidentes_gestion.sql"));
        Check("M una sola tabla nueva", "1", Uno("SELECT COUNT(*) FROM sys.tables WHERE SCHEMA_NAME(schema_id) = 'inc' AND name LIKE N'Historico%'"));
        using (var cn = Abrir(Base))
        {
            Exec(cn, "EXEC sys.sp_set_session_context N'adm_inicializar_global', N'" + Global + "';");
            Exec(cn, "EXEC adm.usp_Autorizacion_Inicializar @Usuario = N'" + Global + "', @Motivo = N'prueba';");
        }
        Check("prep roles", "ok/ok/ok/ok/ok/ok", string.Join("/", new[] {
            Asignar(Lector, "LECTOR"), Asignar(Resp, "RESPONDEDOR"), Asignar(Coord, "COORDINADOR"), Asignar(Coord2, "COORDINADOR"),
            Asignar(Admin, "ADMIN"), Asignar(Sup, "SUPERVISOR") }));

        // ---- S alta con los estados nuevos
        var abierto = Crear(Coord2, "RED", false, "ABIERTO", null, null);
        var monitoreo = Crear(Coord2, "POS", false, "MITIGADO", null, null);
        var cancelado = Crear(Coord2, "RED", false, "CANCELADO", null, null);
        Check("S alta: En curso, En monitoreo y Cancelado sin fin", "ok/ok/ok", abierto.Substring(0, 2) + "/" + monitoreo.Substring(0, 2) + "/" + cancelado.Substring(0, 2));
        Check("S alta: Resuelto sin fin = 51652", "51652", Crear(Coord2, "RED", false, "RESUELTO", null, null));
        Check("S alta: estado viejo EN_ATENCION = 51653", "51653", Crear(Coord2, "RED", false, "EN_ATENCION", null, null));
        var restringido = Crear(Admin, "SEGURIDAD", true, "ABIERTO", null, true);
        var deSup = Crear(Sup, "RED", false, "ABIERTO", null, null);
        int ia = IdDe(abierto), im = IdDe(monitoreo), ic = IdDe(cancelado), ir = IdDe(restringido), isu = IdDe(deSup);
        Check("N alta con Notificado: quien y cuando", "True/" + Admin.ToUpperInvariant() + "/1",
              Uno("SELECT CONCAT(Notificado, '/', NotificadoPor, '/', IIF(NotificadoUtc IS NULL, 0, 1)) FROM inc.IncidenteBitacora WHERE IdIncidente = " + ir)
                  .Replace("1/", "True/"));
        Check("N alta: supervisor con Notificado = 51655", "51655", Crear(Sup, "RED", false, "ABIERTO", null, true));
        Check("S activos del sitio: En curso + En monitoreo + restringido; Cancelado no", "3", ActivosSitio(Coord2));

        // ---- I Incident managers: todo, sin VER_RESTRINGIDOS
        Check("I coordinador sin VER_RESTRINGIDOS ve y edita el restringido de otro", "E1", Detalle(Coord, ir));
        Check("I ... y el de supervisor y el de otro coordinador", "E1/E1", Detalle(Coord, isu) + "/" + Detalle(Coord, ia));
        Check("I coordinador edita el restringido de otro", "ok", Editar(Coord, ir, "DESCRIPCION", "nota del IM"));
        Check("I coordinador edita el de otro coordinador", "ok", Editar(Coord, ia, "TITULO", "otro titulo"));
        Check("I coordinador edita el de supervisor", "ok", Editar(Coord, isu, "UBICACION", "Tienda 5"));
        Check("I admin del modulo edita y cambia la visibilidad", "ok/True", Editar(Admin, ia, "RESTRINGIDO", "1") + "/" + Uno("SELECT Restringido FROM inc.Incidente WHERE IdIncidente = " + ia).Replace("1", "True"));
        Check("I ADM global edita", "ok", Editar(Global, ia, "RESTRINGIDO", "0"));
        Check("I lista unica: el coordinador ve el restringido", true, Lista(Coord).Contains("C" + ir + ":"));
        Check("I lista unica: lector no ve el restringido", false, Lista(Lector).Contains("C" + ir + ":"));

        // ---- E permisos por fila
        Check("E lector no edita", "51601", Editar(Lector, ia, "TITULO", "x"));
        Check("E respondedor sin participar no edita", "51601", Editar(Resp, ia, "TITULO", "x"));
        Check("E supervisor no edita lo del equipo", "51601", Editar(Sup, ia, "TITULO", "x"));
        Check("E supervisor edita lo suyo", "ok", Editar(Sup, isu, "TITULO", "suyo"));
        Check("E supervisor no restringe ni toca la bitacora", "51601/51655", Editar(Sup, isu, "RESTRINGIDO", "1") + "/" + Editar(Sup, isu, "BITACORA_OBS", "x"));
        Check("E supervisor no ve el restringido (51620)", "51620", Editar(Sup, ir, "TITULO", "x"));
        Check("E la cuenta del sitio no lee ni escribe las tablas", "229/229/229",
              ComoSitio("UPDATE inc.Incidente SET Titulo = N'x'") + "/" + ComoSitio("SELECT * FROM inc.HistoricoCambio") + "/" +
              ComoSitio("INSERT inc.HistoricoCambio (IncidenteId, Campo, Actor) VALUES (1, 'X', N'x')"));

        // ---- S estados al editar
        Check("S cancelar sin fin", "ok/CANCELADO", Editar(Coord, ia, "ESTADO", "CANCELADO") + "/" + Uno("SELECT Estado FROM inc.Incidente WHERE IdIncidente = " + ia));
        Check("S ... queda en la linea de tiempo", "1",
              Uno("SELECT COUNT(*) FROM inc.IncidenteEvento WHERE IdIncidente = " + ia + " AND Detalle LIKE N'%estado ABIERTO → CANCELADO%'"));
        Check("S cancelado se sigue viendo y editando", "E1", Detalle(Coord, ia));
        Check("S resuelto sin fin = 51652", "51652", Editar(Coord, im, "ESTADO", "RESUELTO"));
        Check("S resuelto con fin: ResueltoUtc = fin", "ok/2026-11-10 18:00:00",
              Editar(Coord, im, "ESTADO", "RESUELTO", "FIN", "2026-11-10T18:00:00") + "/" +
              Uno("SELECT CONVERT(varchar(19), ResueltoUtc, 120) FROM inc.Incidente WHERE IdIncidente = " + im));
        Check("S de vuelta a En monitoreo: sin ResueltoUtc", "ok/NULL", Editar(Coord, im, "ESTADO", "MITIGADO") + "/" +
              Uno("SELECT ResueltoUtc FROM inc.Incidente WHERE IdIncidente = " + im));
        Check("S estado viejo CERRADO no se elige", "51653", Editar(Coord, im, "ESTADO", "CERRADO"));
        Check("S fin antes del inicio", "51650", Editar(Coord, im, "FIN", "2026-11-10T15:00:00"));
        Check("S campo desconocido / valor raro", "51661/51662", Editar(Coord, im, "CREADOPOR", "x") + "/" + Editar(Coord, im, "RESTRINGIDO", "si"));
        Check("S sin cambios de verdad", "51608", Editar(Coord, im, "ESTADO", "MITIGADO"));
        var vieja = VersionDe(im);
        Editar(Coord, im, "TITULO", "uno");
        Check("S version vieja = 51607", "51607", Editar(Coord2, im, vieja, "TITULO", "dos"));
        Check("S lista unica: rotulos nuevos", true, Lista(Coord).Contains("C" + im + ":En monitoreo") && Lista(Coord).Contains("C" + ia + ":Cancelado") && Lista(Coord).Contains("C" + ir + ":En curso"));

        // ---- N notificado de lo capturado
        var eventos = Uno("SELECT COUNT(*) FROM inc.IncidenteEvento WHERE IdIncidente = " + im);
        Check("N coordinador marca", "ok/1", Notificar(Coord, "SITIO", im, true) + "/" + Uno("SELECT CONVERT(int, Notificado) FROM inc.IncidenteBitacora WHERE IdIncidente = " + im));
        Check("N marcar otra vez no deja rastro", "ok/1", Notificar(Coord, "SITIO", im, true) + "/" +
              (int.Parse(Uno("SELECT COUNT(*) FROM inc.IncidenteEvento WHERE IdIncidente = " + im)) - int.Parse(eventos)));
        Check("N coordinador no la quita (51660)", "51660", Notificar(Coord, "SITIO", im, false));
        Check("N admin la quita", "ok/0", Notificar(Admin, "SITIO", im, false) + "/" + Uno("SELECT CONVERT(int, Notificado) FROM inc.IncidenteBitacora WHERE IdIncidente = " + im));
        Check("N lector y supervisor no marcan", "51601/51601", Notificar(Lector, "SITIO", im, true) + "/" + Notificar(Sup, "SITIO", isu, true));

        // ---- H el Excel
        Check("H con la carga del Excel abierta no se edita ni se marca (51663)", "51663/51663",
              EditarExcel(Coord, 1, "ESTADO", "En curso") + "/" + Notificar(Coord, "EXCEL", 1, true));
        Exec(Base, "UPDATE crit.Parametro SET Valor = N'1' WHERE Clave = 'CargaExcelCerrada';");
        var huella = HuellaExcel(1);
        Check("H coordinador edita estado y observaciones", "ok", EditarExcel(Coord, 1, huella, "ESTADO", "En curso", "OBSERVACIONES", "nueva nota"));
        Check("H ... en crit", "En curso/nueva nota", Uno("SELECT CONCAT(Estado, '/', Observaciones) FROM crit.Incidente WHERE IncidenteId = 1"));
        Check("H ... cada campo con antes, despues, quien, hoja y fila", "ESTADO:Pendiente>En curso|OBSERVACIONES:NotaPrivadaXYZ>nueva nota|" + Coord.ToUpperInvariant() + "|2026|10",
              Uno("SELECT STRING_AGG(CONCAT(Campo, ':', Antes, '>', Despues), '|') WITHIN GROUP (ORDER BY Campo) FROM inc.HistoricoCambio WHERE IncidenteId = 1") + "|" +
              Uno("SELECT MAX(Actor) FROM inc.HistoricoCambio WHERE IncidenteId = 1") + "|" + Uno("SELECT MAX(Hoja) FROM inc.HistoricoCambio") + "|" +
              Uno("SELECT MAX(Fila) FROM inc.HistoricoCambio"));
        Check("H huella vieja = 51607", "51607", EditarExcel(Coord2, 1, huella, "TIPO", "Puntual"));
        Check("H fechas: duracion, anio y mes siguen al inicio", "ok/90/2025/NULL",
              EditarExcel(Coord, 1, "INICIO", "2025-12-31T23:30:00", "FIN", "2026-01-01T01:00:00") + "/" +
              Uno("SELECT CONCAT(DuracionMin, '/', Anio, '/', ISNULL(Mes, 'NULL')) FROM crit.Incidente WHERE IncidenteId = 1"));
        Check("H tienda nueva vacia numero y nombre; ticket nuevo al codigo", "ok/NULL/IM999",
              EditarExcel(Coord, 1, "TIENDA", "Tienda 9", "TICKET_PADRE", "IM999") + "/" +
              Uno("SELECT CONCAT(ISNULL(CONVERT(varchar, TiendaNumero), 'NULL'), '/', TicketPadreCodigo) FROM crit.Incidente WHERE IncidenteId = 1"));
        Check("H fin antes del inicio / campo desconocido / estado raro", "51650/51661/51653",
              EditarExcel(Coord, 1, "FIN", "2020-01-01T00:00:00") + "/" + EditarExcel(Coord, 1, "ORIGINAL", "x") + "/" + EditarExcel(Coord, 1, "ESTADO", "Borrado"));
        Check("H lector, supervisor y respondedor no editan", "51601/51601/51601",
              EditarExcel(Lector, 1, "TIPO", "x") + "/" + EditarExcel(Sup, 1, "TIPO", "x") + "/" + EditarExcel(Resp, 1, "TIPO", "x"));
        Check("H anulado o inexistente = 51620", "51620/51620", EditarExcel(Coord, 3, new byte[32], "TIPO", "x") + "/" + EditarExcel(Coord, 99, new byte[32], "TIPO", "x"));
        Check("H sin cambios de verdad = 51608", "51608", EditarExcel(Coord, 2, "ESTADO", "Resuelto"));
        Check("H lista: Editado solo en el que se cambio", true, Lista(Lector).Contains("X1:En curso:1") && Lista(Lector).Contains("X2:Resuelto:0"));
        Check("H notificado del Excel: BitacoraIM, rastro y solo ADMIN quita", "ok/Notificado/NOTIFICADO:>Notificado/51660/ok/NULL",
              Notificar(Coord, "EXCEL", 2, true) + "/" + Uno("SELECT BitacoraIM FROM crit.Incidente WHERE IncidenteId = 2") + "/" +
              Uno("SELECT CONCAT(Campo, ':', Antes, '>', Despues) FROM inc.HistoricoCambio WHERE IncidenteId = 2") + "/" +
              Notificar(Coord, "EXCEL", 2, false) + "/" + Notificar(Admin, "EXCEL", 2, false) + "/" +
              Uno("SELECT BitacoraIM FROM crit.Incidente WHERE IncidenteId = 2"));
        Check("H ... marcar otra vez lo ya marcado no deja rastro", "ok/ok/3",
              Notificar(Coord, "EXCEL", 2, true) + "/" + Notificar(Coord, "EXCEL", 2, true) + "/" +
              Uno("SELECT COUNT(*) FROM inc.HistoricoCambio WHERE IncidenteId = 2"));
        Check("H ... marcar no cuenta como editar en la lista", true, Lista(Lector).Contains("X2:Resuelto:0"));
        Llamar("inc.usp_Historico_Detalle", delegate (SqlCommand c) { Texto(c, "@Actor", Coord); P(c, "@IncidenteId", SqlDbType.Int, 2); });
        Check("H ... detalle: marcado, quien (del rastro) y cuando", "True/" + Coord.ToUpperInvariant() + "/1",
              Resultado.Tables[2].Rows[0]["Notificado"] + "/" + Resultado.Tables[2].Rows[0]["NotificadoPor"] + "/" +
              (Resultado.Tables[2].Rows[0]["NotificadoUtc"] is DateTime ? "1" : "0"));
        Llamar("inc.usp_Historico_Detalle", delegate (SqlCommand c) { Texto(c, "@Actor", Lector); P(c, "@IncidenteId", SqlDbType.Int, 1); });
        Check("H detalle para lector: sin bitacora, sin cambios de bitacora, no editable", "4/0/ESTADO,FIN,INICIO,TICKET_PADRE,TIENDA/False",
              Resultado.Tables.Count + "/" + Resultado.Tables[2].Rows.Count + "/" +
              string.Join(",", Resultado.Tables[3].Rows.Cast<DataRow>().Select(x => (string)x["Campo"]).OrderBy(x => x)) + "/" + Resultado.Tables[0].Rows[0]["PuedeEditar"]);
        Llamar("inc.usp_Historico_Detalle", delegate (SqlCommand c) { Texto(c, "@Actor", Coord); P(c, "@IncidenteId", SqlDbType.Int, 1); });
        Check("H detalle para el equipo: bitacora, todos los cambios, huella", "1/6/32/True",
              Resultado.Tables[2].Rows.Count + "/" + Resultado.Tables[3].Rows.Count + "/" + ((byte[])Resultado.Tables[0].Rows[0]["VersionEdicion"]).Length + "/" +
              Resultado.Tables[0].Rows[0]["PuedeEditar"]);

        // ---- K KPIs del Excel
        Llamar("inc.usp_Historico_Indicadores", delegate (SqlCommand c) { Texto(c, "@Actor", Lector); P(c, "@Ahora", SqlDbType.DateTime2, new DateTime(2026, 12, 11)); });
        Check("K En curso cuenta como activo (el 1; el 3 esta anulado)", "1", Resultado.Tables[0].Rows[0]["Activos"]);

        // ---- C el sitio contra la base
        var vSitio = IncidentesContrato.VersionTexto(VersionDe(im));
        var nuevaSitio = IncidentesAlmacen.Editar(Coord, im, IncidentesContrato.VersionDe(vSitio),
            IncidentesContrato.CambiosIncidente("{\"ESTADO\":\"CANCELADO\",\"OCURRIO\":\"2026-11-10T09:30\"}"));
        Check("C editar desde el sitio: estado y hora de Mexico a UTC", "16/CANCELADO/2026-11-10 15:30",
              (nuevaSitio ?? "").Length + "/" + Uno("SELECT CONCAT(Estado, '/', CONVERT(varchar(16), OcurrioUtc, 120)) FROM inc.Incidente WHERE IdIncidente = " + im));
        var det = IncidentesHistorico.Detalle(Coord, 1, true);
        var reg = (Dictionary<string, object>)det["registro"];
        Check("C detalle del Excel en el sitio: huella en hex, editable, cambios", "64/True/6/False",
              ((string)reg["VersionEdicion"]).Length + "/" + det["editable"] + "/" + ((List<Dictionary<string, object>>)det["cambios"]).Count + "/" + reg.ContainsKey("BitacoraIM").Equals(false));
        var nuevaExcel = IncidentesAlmacen.EditarHistorico(Coord, 1, IncidentesContrato.VersionHistoricoDe((string)reg["VersionEdicion"]),
            IncidentesContrato.CambiosHistorico("{\"HORA_WR\":\"7:05\",\"SUCURSALES\":12}"));
        Check("C editar el Excel desde el sitio", "64/07:05:00/12",
              (nuevaExcel ?? "").Length + "/" + Uno("SELECT CONCAT(CONVERT(varchar(8), HoraWR, 108), '/', CantidadSucursales) FROM crit.Incidente WHERE IncidenteId = 1"));
        IncidentesAlmacen.Notificar(Coord, "SITIO", ia, true);
        Check("C notificar desde el sitio", "1", Uno("SELECT CONVERT(int, Notificado) FROM inc.IncidenteBitacora WHERE IdIncidente = " + ia));
        var detLector = IncidentesHistorico.Detalle(Lector, 1, false);
        Check("C detalle del Excel para lector: sin huella ni cambios de bitacora", "False/False/False",
              ((Dictionary<string, object>)detLector["registro"]).ContainsKey("VersionEdicion") + "/" + detLector["editable"] + "/" +
              ((List<Dictionary<string, object>>)detLector["cambios"]).Any(c => (string)c["Campo"] == "OBSERVACIONES"));
        try { IncidentesAlmacen.Notificar(Coord, "SITIO", ia, false); Check("C quitar la marca sin ser ADMIN = 403", "403", "sin error"); }
        catch (SqlException ex) { Check("C quitar la marca sin ser ADMIN = 403", "403", IncidentesContrato.DesdeSql(ex).Estado); }

        // ---- N el Excel: quitar la marca devuelve lo que decia el libro
        Check("N Excel: marcar y quitar devuelve Revisar", "ok/Notificado/ok/Revisar",
              Notificar(Admin, "EXCEL", 1, true) + "/" + Uno("SELECT BitacoraIM FROM crit.Incidente WHERE IncidenteId = 1") + "/" +
              Notificar(Admin, "EXCEL", 1, false) + "/" + Uno("SELECT BitacoraIM FROM crit.Incidente WHERE IncidenteId = 1"));
        Llamar("inc.usp_Historico_Detalle", delegate (SqlCommand c) { Texto(c, "@Actor", Coord); P(c, "@IncidenteId", SqlDbType.Int, 1); });
        Check("N ... sin marca no hay quien ni cuando", "False//",
              Resultado.Tables[2].Rows[0]["Notificado"] + "/" + Resultado.Tables[2].Rows[0]["NotificadoPor"] + "/" + Resultado.Tables[2].Rows[0]["NotificadoUtc"]);

        // ---- M 69R con cambios o marcas se niega
        var r69 = Script("69_incidentes_gestion_rollback.sql");
        Check("M 69R con cambios se niega", true, r69.StartsWith("50000:Rollback 69: ya hay"));
        Check("M ... y no toco nada", "1/1", Uno("SELECT COUNT(*) FROM sys.tables WHERE name = N'HistoricoCambio'") + "/" +
              Uno("SELECT COUNT(*) FROM sys.procedures WHERE name = N'usp_Incidente_Editar'"));

        // ---- D sql/70: Reporte a Direccion
        Check("D 70", "sin error", Script("70_incidentes_reporte_direccion.sql"));
        Check("D 70 otra vez se niega", true, Script("70_incidentes_reporte_direccion.sql").StartsWith("50000:Migracion 70: 4 de los 4"));
        Check("D 70R recien aplicada", "sin error", Script("70_incidentes_reporte_direccion_rollback.sql"));
        Check("D ... sin columnas ni parametro", "0/0",
              Uno("SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.IncidenteBitacora') AND name LIKE N'ReporteDireccion%'") + "/" +
              Uno("SELECT COUNT(*) FROM sys.parameters WHERE object_id = OBJECT_ID(N'inc.usp_Incidente_Crear') AND name = N'@ReporteDireccion'"));
        Check("D 70R otra vez se niega", true, Script("70_incidentes_reporte_direccion_rollback.sql").StartsWith("50000:Rollback 70: 4 de los 4"));
        Check("D 70 de nuevo", "sin error", Script("70_incidentes_reporte_direccion.sql"));
        Check("D ninguna tabla nueva", "1", Uno("SELECT COUNT(*) FROM sys.tables WHERE SCHEMA_NAME(schema_id) = 'inc' AND name LIKE N'Historico%'"));

        var conReporte = Crear(Coord, "RED", false, "ABIERTO", null, null, true);
        int idr = IdDe(conReporte);
        Check("D alta del equipo con la casilla: marcado, quien y cuando; en la linea de tiempo", "1/" + Coord.ToUpperInvariant() + "/1/1",
              Uno("SELECT CONCAT(CONVERT(int, ReporteDireccion), '/', ReporteDireccionPor, '/', IIF(ReporteDireccionUtc IS NULL, 0, 1)) FROM inc.IncidenteBitacora WHERE IdIncidente = " + idr) + "/" +
              Uno("SELECT COUNT(*) FROM inc.IncidenteEvento WHERE IdIncidente = " + idr + " AND Detalle LIKE N'%se reporta a Dirección%'"));
        Check("D alta sin la casilla: sin bitacora", "0", Uno("SELECT COUNT(*) FROM inc.IncidenteBitacora WHERE IdIncidente = " + IdDe(Crear(Coord, "RED", false, "ABIERTO", null, null))));
        Check("D supervisor con la casilla = 51655", "51655", Crear(Sup, "RED", false, "ABIERTO", null, null, true));
        Llamar("inc.usp_Incidente_Detalle", delegate (SqlCommand c) { Texto(c, "@Actor", Coord2); P(c, "@IdIncidente", SqlDbType.Int, idr); });
        var bit = Resultado.Tables[Resultado.Tables.Count - 1].Rows[0];
        Check("D detalle del equipo: Reporte a Direccion con quien", "True/" + Coord.ToUpperInvariant(), bit["ReporteDireccion"] + "/" + bit["ReporteDireccionPor"]);
        Check("D otro Incident manager lo quita al editar; quien y cuando se limpian", "ok/0/NULL",
              Editar(Coord2, idr, "REPORTE_DIRECCION", "0") + "/" +
              Uno("SELECT CONCAT(CONVERT(int, ReporteDireccion), '/', ISNULL(ReporteDireccionPor, 'NULL')) FROM inc.IncidenteBitacora WHERE IdIncidente = " + idr));
        Check("D ... y queda en la linea de tiempo", "1",
              Uno("SELECT COUNT(*) FROM inc.IncidenteEvento WHERE IdIncidente = " + idr + " AND Detalle LIKE N'%reporte a Dirección: no%'"));
        Check("D marcar al editar sin bitacora previa la crea", "ok/1/" + Coord2.ToUpperInvariant(),
              Editar(Coord2, im, "REPORTE_DIRECCION", "1") + "/" +
              Uno("SELECT CONCAT(CONVERT(int, ReporteDireccion), '/', ReporteDireccionPor) FROM inc.IncidenteBitacora WHERE IdIncidente = " + im));
        Check("D sin cambio real = 51608; valor raro = 51662", "51608/51662", Editar(Coord2, im, "REPORTE_DIRECCION", "1") + "/" + Editar(Coord2, im, "REPORTE_DIRECCION", "si"));
        Check("D supervisor no lo edita = 51655", "51655", Editar(Sup, isu, "REPORTE_DIRECCION", "1"));
        Check("D lector no lo edita = 51601", "51601", Editar(Lector, im, "REPORTE_DIRECCION", "0"));
        Check("D lector: el detalle no trae la bitacora", "4", (Llamar("inc.usp_Incidente_Detalle", delegate (SqlCommand c) { Texto(c, "@Actor", Lector); P(c, "@IdIncidente", SqlDbType.Int, im); }) == "ok" ? Resultado.Tables.Count : -1));
        Llamar("inc.usp_Historico_Exportar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", Coord); P(c, "@Desde", SqlDbType.Date, new DateTime(2025, 12, 15)); P(c, "@Hasta", SqlDbType.Date, new DateTime(2026, 12, 14));
            P(c, "@OffsetMin", SqlDbType.Int, -360);
        });
        var bt = Resultado.Tables[Resultado.Tables.Count - 1];
        Check("D descarga del equipo: ReporteDireccion al final; Excel vacio, capturado si/no", "ReporteDireccion/NULL/1",
              bt.Columns[bt.Columns.Count - 1].ColumnName + "/" +
              (bt.Rows.Cast<DataRow>().Where(r => !(bool)r["Captura"]).All(r => r["ReporteDireccion"] == DBNull.Value) ? "NULL" : "x") + "/" +
              bt.Rows.Cast<DataRow>().Count(r => (bool)r["Captura"] && Convert.ToInt32(r["IncidenteId"]) == im && (bool)r["ReporteDireccion"]));
        var sitio = IncidentesContrato.Crear(delegate (string campo)
        {
            switch (campo)
            {
                case "token": return Guid.NewGuid().ToString(); case "afectados": return "[]";
                case "titulo": return "desde el sitio"; case "severidad": return "SEV3"; case "categoria": return "RED";
                case "estado": return "ABIERTO"; case "aplicacion": return "POS"; case "inicio_impacto": return "2026-11-10T09:00";
                case "reporte_direccion": return "1"; default: return null;
            }
        });
        var creado = IncidentesAlmacen.Crear(Coord, sitio);
        Check("D desde el sitio: la casilla llega a la base", "1", Uno("SELECT CONVERT(int, ReporteDireccion) FROM inc.IncidenteBitacora WHERE IdIncidente = " + creado.IdIncidente));
        Check("D 70R con marcas se niega y no toca nada", "True/3", Script("70_incidentes_reporte_direccion_rollback.sql").StartsWith("50000:Rollback 70: 2 incidentes") + "/" +
              Uno("SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.IncidenteBitacora') AND name LIKE N'ReporteDireccion%'"));

        // ---- R sql/71: el historico se edita sin CargaExcelCerrada
        Exec(Base, "DELETE crit.Parametro WHERE Clave = 'CargaExcelCerrada';");
        Check("R antes de 71, sin la clave: editar y marcar = 51663", "51663/51663",
              EditarExcel(Coord, 2, "TIPO", "Masivo") + "/" + Notificar(Admin, "EXCEL", 1, true));
        Check("R 71", "sin error", Script("71_historico_sin_carga_excel.sql"));
        Check("R 71 otra vez se niega", true, Script("71_historico_sin_carga_excel.sql").StartsWith("50000:Migracion 71: 2 de los 2"));
        Check("R ... ya no leen la clave", "0", Uno("SELECT COUNT(*) FROM sys.sql_modules WHERE definition LIKE N'%CargaExcelCerrada%'"));
        var cambiosAntes = int.Parse(Uno("SELECT COUNT(*) FROM inc.HistoricoCambio"));
        var huella2 = HuellaExcel(2);
        Check("R coordinador edita sin la clave; queda en crit", "ok/Masivo",
              EditarExcel(Coord, 2, huella2, "TIPO", "Masivo") + "/" + Uno("SELECT Tipo FROM crit.Incidente WHERE IncidenteId = 2"));
        Check("R ... una fila de rastro con antes, despues, quien y fecha", "1/TIPO:Puntual>Masivo/" + Coord.ToUpperInvariant() + "/1",
              (int.Parse(Uno("SELECT COUNT(*) FROM inc.HistoricoCambio")) - cambiosAntes) + "/" +
              Uno("SELECT TOP (1) CONCAT(Campo, ':', Antes, '>', Despues) FROM inc.HistoricoCambio ORDER BY IdCambio DESC") + "/" +
              Uno("SELECT TOP (1) Actor FROM inc.HistoricoCambio ORDER BY IdCambio DESC") + "/" +
              Uno("SELECT TOP (1) IIF(FechaUtc IS NULL, 0, 1) FROM inc.HistoricoCambio ORDER BY IdCambio DESC"));
        Func<string> foto = () => Uno("SELECT CONVERT(varchar(64), HASHBYTES('SHA2_256', (SELECT * FROM crit.Incidente WHERE IncidenteId = 2 FOR XML RAW, BINARY BASE64)), 2)") +
                                  "/" + Uno("SELECT COUNT(*) FROM inc.HistoricoCambio");
        var antes = foto();
        Check("R huella vieja = 51607 y no cambia nada", "51607/" + antes, EditarExcel(Coord2, 2, huella2, "TIPO", "Puntual") + "/" + foto());
        Check("R fin antes del inicio = 51650 y no cambia nada", "51650/" + antes, EditarExcel(Coord, 2, "FIN", "2020-01-01T00:00:00") + "/" + foto());
        Check("R campo no editable = 51661 y no cambia nada", "51661/" + antes, EditarExcel(Coord, 2, "ORIGINAL", "x") + "/" + foto());
        Check("R lector, supervisor y respondedor no editan ni marcan", "51601/51601/51601/51601/51601/" + antes,
              EditarExcel(Lector, 2, "TIPO", "x") + "/" + EditarExcel(Sup, 2, "TIPO", "x") + "/" + EditarExcel(Resp, 2, "TIPO", "x") + "/" +
              Notificar(Lector, "EXCEL", 2, false) + "/" + Notificar(Sup, "EXCEL", 2, false) + "/" + foto());
        Check("R anulado sigue = 51620", "51620", EditarExcel(Coord, 3, new byte[32], "TIPO", "x"));
        Check("R marcar Notificado sin la clave; rastro; solo ADMIN quita", "ok/Notificado/NOTIFICADO:Revisar>Notificado/51660/ok/Revisar",
              Notificar(Coord, "EXCEL", 1, true) + "/" + Uno("SELECT BitacoraIM FROM crit.Incidente WHERE IncidenteId = 1") + "/" +
              Uno("SELECT TOP (1) CONCAT(Campo, ':', Antes, '>', Despues) FROM inc.HistoricoCambio WHERE IncidenteId = 1 ORDER BY IdCambio DESC") + "/" +
              Notificar(Coord, "EXCEL", 1, false) + "/" + Notificar(Admin, "EXCEL", 1, false) + "/" +
              Uno("SELECT BitacoraIM FROM crit.Incidente WHERE IncidenteId = 1"));
        var detR = IncidentesHistorico.Detalle(Coord, 2, true);
        var regR = (Dictionary<string, object>)detR["registro"];
        IncidentesAlmacen.EditarHistorico(Coord, 2, IncidentesContrato.VersionHistoricoDe((string)regR["VersionEdicion"]),
            IncidentesContrato.CambiosHistorico("{\"SUCURSALES\":7}"));
        Check("R desde el sitio sin la clave", "7", Uno("SELECT CantidadSucursales FROM crit.Incidente WHERE IncidenteId = 2"));
        Check("R 71R", "sin error", Script("71_historico_sin_carga_excel_rollback.sql"));
        Check("R ... vuelve a exigir la clave; lo editado y el rastro se quedan", "51663/Masivo/True",
              EditarExcel(Coord, 2, "TIPO", "Puntual") + "/" + Uno("SELECT Tipo FROM crit.Incidente WHERE IncidenteId = 2") + "/" +
              (int.Parse(Uno("SELECT COUNT(*) FROM inc.HistoricoCambio")) > cambiosAntes));
        Check("R 71R otra vez se niega", true, Script("71_historico_sin_carga_excel_rollback.sql").StartsWith("50000:Rollback 71: 2 de los 2"));
        Check("R 71 de nuevo", "sin error", Script("71_historico_sin_carga_excel.sql"));

        // ---- A sql/72: afectado Sucursales
        Func<string, ResultadoCrearIncidente> altaSitio = afectados => IncidentesAlmacen.Crear(Coord, IncidentesContrato.Crear(delegate (string campo)
        {
            switch (campo)
            {
                case "token": return Guid.NewGuid().ToString(); case "afectados": return afectados;
                case "titulo": return "afectados"; case "severidad": return "SEV3"; case "categoria": return "RED";
                case "estado": return "ABIERTO"; case "aplicacion": return "POS"; case "inicio_impacto": return "2026-11-10T09:00";
                default: return null;
            }
        }));
        const string conSucursal = "[{\"tipo\":\"CEDIS\",\"clave\":null,\"descripcion\":\"CEDIS\"},{\"tipo\":\"SUCURSAL\",\"clave\":null,\"descripcion\":\"Sucursales\"}]";
        foreach (var viejo in new[] { "SISTEMA", "SERVICIO", "TIENDA" })
        {
            try { altaSitio("[{\"tipo\":\"" + viejo + "\",\"clave\":null,\"descripcion\":\"x\"}]"); Check("A el sitio rechaza " + viejo, "400", "sin error"); }
            catch (IncidentesError ex) { Check("A el sitio rechaza " + viejo, "400", ex.Estado); }
        }
        var afectadosAntes = Uno("SELECT COUNT(*) FROM inc.IncidenteAfectado");
        try { altaSitio(conSucursal); Check("A sin 72 la base rechaza Sucursales (51624) y no guarda nada", "51624/" + afectadosAntes, "sin error"); }
        catch (SqlException ex) { Check("A sin 72 la base rechaza Sucursales (51624) y no guarda nada", "51624/" + afectadosAntes, ex.Number + "/" + Uno("SELECT COUNT(*) FROM inc.IncidenteAfectado")); }
        Check("F 73 sin 72 se niega", true, Script("73_incidentes_editar_afectados.sql").StartsWith("50000:Migracion 73: falta sql/72"));
        Check("A 72", "sin error", Script("72_incidentes_afectado_sucursal.sql"));
        Check("A 72 otra vez se niega", true, Script("72_incidentes_afectado_sucursal.sql").StartsWith("50000:Migracion 72:"));
        Check("A 72R recien aplicada", "sin error", Script("72_incidentes_afectado_sucursal_rollback.sql"));
        Check("A ... el CHECK vuelve sin SUCURSAL", "0", Uno("SELECT COUNT(*) FROM sys.check_constraints WHERE name = N'CK_IncidenteAfectado_Tipo' AND definition LIKE N'%SUCURSAL%'"));
        Check("A 72R otra vez se niega", true, Script("72_incidentes_afectado_sucursal_rollback.sql").StartsWith("50000:Rollback 72:"));
        Check("A 72 de nuevo", "sin error", Script("72_incidentes_afectado_sucursal.sql"));
        var conSuc = altaSitio(conSucursal);
        var detSuc = IncidentesQueries.Detalle(Coord, conSuc.IdIncidente);
        Check("A Sucursales se guarda y el detalle la devuelve", "CEDIS:CEDIS,SUCURSAL:Sucursales",
              string.Join(",", ((List<Dictionary<string, object>>)detSuc["afectados"]).Select(a => a["Tipo"] + ":" + a["Descripcion"]).OrderBy(x => x)));
        Exec(Base, "INSERT inc.IncidenteAfectado (IdIncidente, Tipo, Descripcion, AgregadoPor) VALUES (" + conSuc.IdIncidente + ", 'SISTEMA', N'Sistema', N'prueba');");
        Check("A lo guardado como SISTEMA sigue valido y se lee", "3/1",
              ((List<Dictionary<string, object>>)IncidentesQueries.Detalle(Coord, conSuc.IdIncidente)["afectados"]).Count + "/" +
              ((List<Dictionary<string, object>>)IncidentesQueries.Detalle(Coord, conSuc.IdIncidente)["afectados"]).Count(a => (string)a["Tipo"] == "SISTEMA"));
        Check("A 72R con Sucursales guardadas se niega y no toca nada", "True/1",
              Script("72_incidentes_afectado_sucursal_rollback.sql").StartsWith("50000:Rollback 72: 1 afectados ya son SUCURSAL") + "/" +
              Uno("SELECT COUNT(*) FROM sys.check_constraints WHERE name = N'CK_IncidenteAfectado_Tipo' AND definition LIKE N'%SUCURSAL%'"));

        // ---- F sql/73: afectados al editar
        const string M73 = "73_incidentes_editar_afectados.sql", R73 = "73_incidentes_editar_afectados_rollback.sql";
        var idF = conSuc.IdIncidente;
        Func<string> vig = () => Uno("SELECT ISNULL(STRING_AGG(Tipo, ',') WITHIN GROUP (ORDER BY Tipo), '-') FROM inc.IncidenteAfectado WHERE IdIncidente = " + idF + " AND RetiradoUtc IS NULL");
        Check("F 73R sin 73 se niega", true, Script(R73).StartsWith("50000:Rollback 73: inc.usp_Incidente_Editar no esta como la deja sql/73"));
        Check("F sin 73 la base no acepta AFECTADOS (51661)", "51661/CEDIS,SISTEMA,SUCURSAL", Editar(Coord, idF, "AFECTADOS", "CEDIS") + "/" + vig());
        Check("F 73", "sin error", Script(M73));
        Check("F 73 otra vez se niega", true, Script(M73).StartsWith("50000:Migracion 73: inc.usp_Incidente_Editar no esta como la deja sql/70"));
        Check("F 73R recien aplicada", "sin error", Script(R73));
        Check("F 73 de nuevo", "sin error", Script(M73));
        var filasAntes = int.Parse(Uno("SELECT COUNT(*) FROM inc.IncidenteAfectado WHERE IdIncidente = " + idF));
        string errSitio = "sin error";
        try { IncidentesAlmacen.Editar(Coord, idF, VersionDe(idF), IncidentesContrato.CambiosIncidente("{\"afectados\":\" cad, sucursal ,SISTEMA,cad\"}")); }
        catch (Exception ex) { errSitio = ex.Message; }
        Check("F el sitio: quitar retira, agregar inserta, el viejo se conserva", "sin error/CAD,SISTEMA,SUCURSAL/1/" + (filasAntes + 1),
              errSitio + "/" + vig() + "/" + Uno("SELECT COUNT(*) FROM inc.IncidenteAfectado WHERE IdIncidente = " + idF + " AND Tipo = 'CEDIS' AND RetiradoPor = N'" + Coord + "' AND RetiradoUtc IS NOT NULL") + "/" +
              Uno("SELECT COUNT(*) FROM inc.IncidenteAfectado WHERE IdIncidente = " + idF));
        Check("F ... queda en la linea de tiempo y el detalle trae solo los vigentes", "Editado: afectados/3",
              Uno("SELECT TOP (1) Detalle FROM inc.IncidenteEvento WHERE IdIncidente = " + idF + " AND Evento = 'ACTUALIZADO' ORDER BY IdEvento DESC") + "/" +
              ((List<Dictionary<string, object>>)IncidentesQueries.Detalle(Coord, idF)["afectados"]).Count);
        Check("F el sitio rechaza un tipo desconocido", "400", Estado400(() => IncidentesContrato.CambiosIncidente("{\"AFECTADOS\":\"CEDIS,PLANETA\"}")));
        Check("F agregar Tienda (ya no se ofrece) = 51624 y nada cambia", "51624/CAD,SISTEMA,SUCURSAL", Editar(Coord, idF, "AFECTADOS", "CAD,SISTEMA,SUCURSAL,TIENDA") + "/" + vig());
        Check("F agregar Servicio tampoco", "51624", Editar(Coord, idF, "AFECTADOS", "SERVICIO"));
        Check("F el mismo conjunto en otro orden no es cambio (51608)", "51608", Editar(Coord, idF, "AFECTADOS", "SUCURSAL,SISTEMA,CAD"));
        Check("F LECTOR no edita afectados", "51601/CAD,SISTEMA,SUCURSAL", Editar(Lector, idF, "AFECTADOS", "CAD") + "/" + vig());
        Check("F supervisor no edita un registro del equipo", "51601", Editar(Sup, idF, "AFECTADOS", "CAD"));
        Check("F RESPONDEDOR sin participar no edita", "51601", Editar(Resp, idF, "AFECTADOS", "CAD"));
        var versionVieja = VersionDe(idF);
        Check("F quitar el viejo lo retira y no se puede volver a poner", "ok/CAD,SUCURSAL/51624",
              Editar(Coord, idF, "AFECTADOS", "CAD,SUCURSAL") + "/" + vig() + "/" + Editar(Coord, idF, "AFECTADOS", "CAD,SISTEMA,SUCURSAL"));
        Check("F version vieja = 51607", "51607", Editar(Coord, idF, versionVieja, "AFECTADOS", "CAD"));
        Check("F volver a poner un tipo retirado agrega otra fila", "ok/CAD,CEDIS,SUCURSAL/2",
              Editar(Admin, idF, "AFECTADOS", "CAD,CEDIS,SUCURSAL") + "/" + vig() + "/" + Uno("SELECT COUNT(*) FROM inc.IncidenteAfectado WHERE IdIncidente = " + idF + " AND Tipo = 'CEDIS'"));
        Check("F con otros campos a la vez", "ok/OTRO/Lugar F", Editar(Coord, idF, "AFECTADOS", "otro", "UBICACION", "Lugar F") + "/" + vig() + "/" +
              Uno("SELECT Ubicacion FROM inc.Incidente WHERE IdIncidente = " + idF));
        Check("F vacio = ninguno", "ok/-", Editar(Coord, idF, "AFECTADOS", null) + "/" + vig());
        Check("F 73R con afectados editados: vuelve y los deja como estan", "sin error/-/51661",
              Script(R73) + "/" + vig() + "/" + Editar(Coord, idF, "AFECTADOS", "CAD"));
        Check("F 73 al final", "sin error", Script(M73));

        // ---- L sql/74: resaltado de "Se reporta a Direccion" en la lista
        const string M74 = "74_incidentes_lista_reporte_direccion.sql", R74 = "74_incidentes_lista_reporte_direccion_rollback.sql";
        Check("L 74R sin 74 se niega", true, Script(R74).StartsWith("50000:Rollback 74: inc.usp_Historico_Listar no esta como la deja sql/74"));
        Check("L sin 74 la lista no trae la marca", "sin columna", ListaDireccion(Coord));
        Check("L marcar al editar", "ok", Editar(Coord, idF, "REPORTE_DIRECCION", "1"));
        Check("L 74", "sin error", Script(M74));
        Check("L 74 otra vez se niega", true, Script(M74).StartsWith("50000:Migracion 74: inc.usp_Historico_Listar no esta como la deja sql/69"));
        Check("L 74R recien aplicada", "sin error/sin columna", Script(R74) + "/" + ListaDireccion(Coord));
        Check("L 74 de nuevo", "sin error", Script(M74));
        var marcados = Uno("SELECT ISNULL(STRING_AGG(CONCAT('C', IdIncidente), ','), '-') FROM inc.IncidenteBitacora WHERE ReporteDireccion = 1");
        Check("L la lista del equipo trae solo los marcados", true, ListaDireccion(Coord).Split(',').OrderBy(x => x).SequenceEqual(marcados.Split(',').OrderBy(x => x)));
        Check("L ... y LECTOR tambien los ve resaltados", true, ListaDireccion(Lector).Split(',').Contains("C" + idF));
        Check("L el Excel nunca viene marcado", false, ListaDireccion(Coord).Split(',').Any(x => x.StartsWith("X")));
        Check("L quitar la marca quita el resaltado", "ok/False", Editar(Coord, idF, "REPORTE_DIRECCION", "0") + "/" + ListaDireccion(Lector).Split(',').Contains("C" + idF));
        Check("L las demas columnas siguen igual", true, Lista(Coord).Contains("C" + idF + ":"));

        // ---- P sql/75: el registro del Excel Masivo 2026 fila 867, resaltado
        const string M75 = "75_incidentes_excel_reporte_direccion.sql", R75 = "75_incidentes_excel_reporte_direccion_rollback.sql";
        Check("P 75R sin 75 se niega", true, Script(R75).StartsWith("50000:Rollback 75: los procedimientos no estan como los deja sql/75"));
        Check("P sin el registro se niega", true, Script(M75).StartsWith("50000:Migracion 75: 0 registros vigentes en Masivo 2026 fila 867"));
        Exec(Base, "INSERT crit.Incidente (Fuente, Hoja, Fila, Anio, Mes, FechaInicio, FechaFin, DuracionMin, Tienda, TiendaNombre, Tipo, Severidad, " +
                   "Estado, Aplicacion, BitacoraIM, CreadoEn, CreadoPor, Anulado) VALUES ('Excel', N'Masivo 2026', 867, 2026, N'12 DIC', " +
                   "'2026-12-14T07:14:00', '2026-12-14T08:25:00', 71, N'CEDIS', N'Varias sucursales', N'Masivo', N'S2', N'Resuelto', N'Carta Porte', " +
                   "N'Notificado', '2026-12-15', N'cargador', 0)");
        var x75 = Uno("SELECT IncidenteId FROM crit.Incidente WHERE Hoja = N'Masivo 2026' AND Fila = 867");
        HastaLista = new DateTime(2026, 12, 16);
        Check("P sin 75 el registro no viene resaltado", false, ListaDireccion(Lector).Split(',').Contains("X" + x75));
        Check("P 75", "sin error", Script(M75));
        Check("P una sola marca, de ese registro, con quien la puso", "1/" + x75 + "/No/Si/1",
              Uno("SELECT CONCAT(COUNT(*), '/', MAX(IncidenteId), '/', MAX(Antes), '/', MAX(Despues), '/', MIN(IIF(LEN(Actor) > 0, 1, 0))) FROM inc.HistoricoCambio WHERE Campo = 'REPORTE_DIRECCION'"));
        Check("P 75 otra vez se niega", true, Script(M75).StartsWith("50000:Migracion 75: inc.usp_Historico_Listar no esta como la deja sql/74"));
        Check("P resaltado para el equipo y para LECTOR", "True/True",
              ListaDireccion(Coord).Split(',').Contains("X" + x75) + "/" + ListaDireccion(Lector).Split(',').Contains("X" + x75));
        Check("P ningun otro del Excel resaltado", 1, ListaDireccion(Coord).Split(',').Count(x => x.StartsWith("X")));
        Check("P la marca no cuenta como Editado", true, Lista(Coord).Contains("X" + x75 + ":Resuelto:0"));
        Check("P lo capturado sigue igual", "ok/True", Editar(Coord, idF, "REPORTE_DIRECCION", "1") + "/" + ListaDireccion(Lector).Split(',').Contains("C" + idF));
        Func<string, string> cambios75 = delegate (string actor)
        {
            Llamar("inc.usp_Historico_Detalle", delegate (SqlCommand c) { Texto(c, "@Actor", actor); P(c, "@IncidenteId", SqlDbType.Int, int.Parse(x75)); });
            return string.Join(",", Resultado.Tables[Resultado.Tables.Count - 1].Rows.Cast<DataRow>().Select(x => (string)x["Campo"]));
        };
        Check("P quien y cuando solo al equipo", "REPORTE_DIRECCION/", cambios75(Coord) + "/" + cambios75(Lector));
        Check("P 75R", "sin error/False/0", Script(R75) + "/" + ListaDireccion(Lector).Split(',').Contains("X" + x75) + "/" +
              Uno("SELECT COUNT(*) FROM inc.HistoricoCambio WHERE Campo = 'REPORTE_DIRECCION'"));
        Check("P 75R deja lo capturado resaltado", true, ListaDireccion(Lector).Split(',').Contains("C" + idF));
        Check("P 75 de nuevo", "sin error/True", Script(M75) + "/" + ListaDireccion(Lector).Split(',').Contains("X" + x75));
        HastaLista = new DateTime(2026, 12, 14);

        CausaModoAutonomo(idF);
    }

    // ---- W sql/76: Causa de Modo Autonomo
    const string M76 = "76_incidentes_causa_modo_autonomo.sql", R76 = "76_incidentes_causa_modo_autonomo_rollback.sql";
    const string C1 = "Comunicaciones|Enlace caído", C2 = "Servidor|Disco dañado", C3 = "Energía|Falla de CFE", CInactiva = "Servidor|Causa retirada";

    static string CausaDe(int id) { return Uno("SELECT CausaModoAutonomo FROM inc.Incidente WHERE IdIncidente = " + id); }
    static string UltimoEvento(int id)
    {
        return Uno("SELECT TOP (1) CONCAT(Evento, '|', Actor, '|', CASE WHEN ABS(DATEDIFF(MINUTE, FechaUtc, SYSUTCDATETIME())) < 5 THEN 'ahora' END, '|', Detalle) " +
                   "FROM inc.IncidenteEvento WHERE IdIncidente = " + id + " ORDER BY IdEvento DESC");
    }
    static int AltaMA(string actor, string aplicacion, string causa)
    {
        return IncidentesAlmacen.Crear(actor, IncidentesContrato.Crear(delegate (string campo)
        {
            switch (campo)
            {
                case "token": return Guid.NewGuid().ToString(); case "titulo": return "causa"; case "severidad": return "SEV3";
                case "categoria": return "RED"; case "estado": return "ABIERTO"; case "aplicacion": return aplicacion;
                case "inicio_impacto": return "2026-11-10T09:00"; case "causa_modo_autonomo": return causa;
                default: return null;
            }
        })).IdIncidente;
    }
    static string AltaMAError(string aplicacion, string causa)
    {
        try { AltaMA(Coord, aplicacion, causa); return "sin error"; }
        catch (SqlException ex) { return ex.Number + "/" + IncidentesContrato.DesdeSql(ex).Estado; }
        catch (IncidentesError ex) { return "sitio/" + ex.Estado; }
    }
    // Todo lo que esta funcion no debe tocar: la clasificacion del reporte y los tickets ligados.
    static string Protegido()
    {
        return Uno("SELECT CONVERT(varchar(64), HASHBYTES('SHA2_256', (SELECT IncidenteId, Origen, OrigenDetalle, Alcance, Nivel2, Nivel3, C1, C2, C3, C4, AplicacionMA, " +
                   "CausaIM, FamiliaIM, RespaldoFallo, Intermitente, Detecto, AvisoMin, ReglasVersion, Original, Huella, Avisos FROM crit.Incidente ORDER BY IncidenteId FOR XML RAW, BINARY BASE64)), 2)") +
               Uno("SELECT CONVERT(varchar(64), HASHBYTES('SHA2_256', (SELECT * FROM crit.TicketMA ORDER BY CodigoTicket FOR XML RAW)), 2)") +
               Uno("SELECT CONVERT(varchar(64), HASHBYTES('SHA2_256', (SELECT * FROM crit.Causa ORDER BY CausaId FOR XML RAW)), 2)");
    }
    static string CategoriaExcel(string id) { return Uno("SELECT Categoria FROM crit.Incidente WHERE IncidenteId = " + id); }

    static void CausaModoAutonomo(int idPos)
    {
        bool sinUso;
        Check("W 76R sin 76 se niega", true, Script(R76).StartsWith("50000:Rollback 76: 5 de los 5 procedimientos"));
        Check("W 76 sin crit.Causa se niega", true, Script(M76).StartsWith("50000:Migracion 76: falta crit.Causa"));
        Check("W sin 76 el sitio no recibe causas (no ofrece el campo)", true, IncidentesQueries.CausasModoAutonomo(Coord, out sinUso) == null);
        Check("W sin 76 registrar Modo Autonomo sin causa sigue igual", true, AltaMA(Coord, "Modo Autónomo", null) > 0);
        // Columnas Categoria, Activo y Orden: las del encargo. El resto de la tabla real no se conoce.
        Exec(Base, "CREATE TABLE crit.Causa (CausaId int IDENTITY(1,1) PRIMARY KEY, Categoria nvarchar(400) NOT NULL, Activo bit NOT NULL, Orden int NOT NULL);");
        Exec(Base, "INSERT crit.Causa (Categoria, Activo, Orden) VALUES (N'" + C3 + "', 1, 30), (N'" + CInactiva + "', 0, 5), (N'" + C1 + "', 1, 10), (N'" + C2 + "', 1, 20);");
        Exec(Base, "INSERT crit.Incidente (Fuente, Hoja, Fila, Anio, FechaInicio, Tipo, Severidad, Estado, Aplicacion, Categoria, Origen, OrigenDetalle, Alcance, Nivel2, Nivel3, " +
                   "AplicacionMA, CausaIM, FamiliaIM, CreadoEn, CreadoPor, Anulado) VALUES " +
                   "('Excel', N'W', 1, 2026, '2026-06-01', N'Puntual', N'S3', N'Resuelto', N'MODO AUTONOMO', N'/POS/Vieja', 'ENLACE', N'x', 'TIENDA', N'n2', N'n3', N'MA', N'ci', 'F', '2026-12-01', N'cargador', 0), " +
                   "('Excel', N'W', 2, 2026, '2026-06-02', N'Puntual', N'S3', N'Resuelto', N'Sucursal Aislada', N'" + C1 + "', 'ENERGIA', N'y', 'ZONA', N'm2', N'm3', N'SA', N'cj', 'G', '2026-12-01', N'cargador', 0), " +
                   "('Excel', N'W', 3, 2026, '2026-06-03', N'Puntual', N'S3', N'Resuelto', N'Servidor TDA', NULL, 'SERVIDOR', N'z', 'TIENDA', N'o2', N'o3', N'ST', N'ck', 'H', '2026-12-01', N'cargador', 0);");
        Exec(Base, "INSERT crit.TicketMA (CodigoTicket, FechaRegistro, Tienda, IncidenteId, Motivo, MotivoTienda, SinContacto, Nivel2, Nivel3, CargaId) " +
                   "SELECT N'S2L-W' + CONVERT(nvarchar(9), Fila), '2026-06-01', 1, IncidenteId, 'servidor', 'servidor', 0, Nivel2, Nivel3, 1 FROM crit.Incidente WHERE Hoja = N'W';");
        var antes = Protegido();
        var conteo = Uno("SELECT CONCAT((SELECT COUNT(*) FROM inc.Incidente), '/', (SELECT COUNT(*) FROM inc.IncidenteEvento), '/', (SELECT COUNT(*) FROM inc.HistoricoCambio))");
        Exec(Base, "CREATE USER W_OTRO WITHOUT LOGIN; ALTER AUTHORIZATION ON OBJECT::crit.Causa TO W_OTRO;");
        Check("W 76 con crit.Causa de otro dueño se niega (cadena de propietarios)", true, Script(M76).Contains("la cadena de propietarios no aplicaria"));
        Exec(Base, "ALTER AUTHORIZATION ON OBJECT::crit.Causa TO SCHEMA OWNER;");

        Check("W 76", "sin error", Script(M76));
        Check("W 76 otra vez se niega", true, Script(M76).StartsWith("50000:Migracion 76: ya existen 3 de los 3"));
        Check("W una columna, nvarchar(400) NULL; sin tocar datos", "nvarchar/800/1/0/" + conteo,
              Uno("SELECT CONCAT(TYPE_NAME(user_type_id), '/', max_length, '/', is_nullable) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente') AND name = N'CausaModoAutonomo'") + "/" +
              Uno("SELECT COUNT(*) FROM inc.Incidente WHERE CausaModoAutonomo IS NOT NULL") + "/" +
              Uno("SELECT CONCAT((SELECT COUNT(*) FROM inc.Incidente), '/', (SELECT COUNT(*) FROM inc.IncidenteEvento), '/', (SELECT COUNT(*) FROM inc.HistoricoCambio))"));
        Check("W 76R recien aplicada, y 76 de nuevo", "sin error/0/sin error", Script(R76) + "/" +
              Uno("SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.Incidente') AND name = N'CausaModoAutonomo'") + "/" + Script(M76));

        // Catalogo y permisos
        Check("W catalogo: solo activas, por Orden, texto exacto", C1 + ";" + C2 + ";" + C3, string.Join(";", IncidentesQueries.CausasModoAutonomo(Coord, out sinUso)));
        Check("W la cuenta del sitio las lee por el procedimiento; crit.Causa directo no", "ok/ok/ok/ok/51601/229/229",
              string.Join("/", new[] { Coord, Admin, Sup, Resp, Lector }.Select(a => Llamar("inc.usp_CausasModoAutonomo", c => Texto(c, "@Actor", a)))) + "/" +
              ComoSitio("DECLARE @n int = (SELECT COUNT(*) FROM crit.Causa);") + "/" + ComoSitio("DECLARE @n bit = (SELECT Aplica FROM inc.tvf_AplicacionModoAutonomo(N'x'));"));
        Check("W ningun permiso concedido sobre crit", "0", Uno("SELECT COUNT(*) FROM sys.database_permissions AS p LEFT JOIN sys.objects AS o ON p.class = 1 AND o.object_id = p.major_id " +
              "WHERE p.state IN ('G', 'W') AND ((p.class = 3 AND p.major_id = SCHEMA_ID(N'crit')) OR o.schema_id = SCHEMA_ID(N'crit'))"));
        Check("W aplicaciones: sin acentos ni mayusculas", "1111110000", string.Join("", new[] { "Modo Autónomo", "MODO AUTONOMO", "Sucursal Aislada", "sucursal áislada", "Servidor TDA", "SERVIDOR tda 2",
              "POS", "Servidor", "Autoservicio", "" }.Select(a => Uno("SELECT CONVERT(int, Aplica) FROM inc.tvf_AplicacionModoAutonomo(N'" + a + "')"))));

        // Alta por el sitio
        var ids = new List<int>();
        foreach (var app in new[] { "Modo Autónomo", "Sucursal Aislada", "Servidor TDA" })
        {
            var id = AltaMA(Coord, app, C2);
            ids.Add(id);
            Check("W alta con " + app + ": guarda la causa y queda en la linea de tiempo", C2 + "/True", CausaDe(id) + "/" + UltimoEvento(id).EndsWith("; causa de Modo Autónomo «" + C2 + "»"));
        }
        Check("W alta con otra aplicacion: NULL aunque llegue una causa", "NULL", CausaDe(AltaMA(Coord, "POS", C2)));
        Check("W alta sin causa (opcional)", "NULL", CausaDe(AltaMA(Coord, "Modo Autónomo", "  ")));
        Check("W alta: un supervisor tambien la captura", C1, CausaDe(AltaMA(Sup, "Sucursal Aislada", C1)));
        var altas = Uno("SELECT COUNT(*) FROM inc.Incidente");
        Check("W alta: causa inexistente, inactiva y con otras mayusculas se rechazan (51664 = 400) y no se guarda nada", "51664/400;51664/400;51664/400;" + altas,
              AltaMAError("Modo Autónomo", "Inventada") + ";" + AltaMAError("Servidor TDA", CInactiva) + ";" + AltaMAError("Modo Autónomo", C1.ToUpperInvariant()) + ";" + Uno("SELECT COUNT(*) FROM inc.Incidente"));
        Check("W alta: mas de 400 caracteres la rechaza el sitio", "sitio/400", AltaMAError("Modo Autónomo", new string('x', 401)));

        // Edicion
        var e1 = ids[0];
        IncidentesAlmacen.Editar(Coord2, e1, VersionDe(e1), IncidentesContrato.CambiosIncidente("{\"CAUSA_MODO_AUTONOMO\":\"" + C3 + "\"}"));
        Check("W cambiar: anterior, nueva, quien y cuando", C3 + "#ACTUALIZADO|" + Coord2 + "|ahora|Editado: causa de Modo Autónomo «" + C2 + "» → «" + C3 + "»", CausaDe(e1) + "#" + UltimoEvento(e1));
        var det = (Dictionary<string, object>)IncidentesQueries.Detalle(Lector, e1)["incidente"];
        Check("W detalle: la ve cualquier rol", C3, det["CausaModoAutonomo"]);
        Check("W vaciar: NULL y queda el cambio", "ok/NULL/True", Editar(Coord, e1, "CAUSA_MODO_AUTONOMO", null) + "/" + CausaDe(e1) + "/" + UltimoEvento(e1).EndsWith("«" + C3 + "» → —"));
        Check("W vacio otra vez no es cambio", "51608", Editar(Coord, e1, "CAUSA_MODO_AUTONOMO", null));
        Check("W volver a poner", "ok/True", Editar(Coord, e1, "CAUSA_MODO_AUTONOMO", C1) + "/" + UltimoEvento(e1).EndsWith("causa de Modo Autónomo — → «" + C1 + "»"));
        Check("W editar con causa inexistente o inactiva se rechaza y no cambia nada", "51664/51664/" + C1,
              Editar(Coord, e1, "CAUSA_MODO_AUTONOMO", "Inventada") + "/" + Editar(Coord, e1, "CAUSA_MODO_AUTONOMO", CInactiva, "TITULO", "no") + "/" + CausaDe(e1));
        Check("W editar otro campo no toca la causa ni la menciona", "ok/" + C1 + "/True", Editar(Coord, e1, "TITULO", "otro titulo") + "/" + CausaDe(e1) + "/" + UltimoEvento(e1).EndsWith("Editado: título"));
        Check("W LECTOR no la cambia; supervisor no en lo del equipo", "51601/51601", Editar(Lector, e1, "CAUSA_MODO_AUTONOMO", C2) + "/" + Editar(Sup, e1, "CAUSA_MODO_AUTONOMO", C2));
        Check("W a una aplicacion sin causa: se borra aunque solo viaje la aplicacion", "ok/NULL/True",
              Editar(Coord, e1, "APLICACION", "POS") + "/" + CausaDe(e1) + "/" + UltimoEvento(e1).EndsWith("Editado: aplicación, causa de Modo Autónomo «" + C1 + "» → —"));
        Check("W con aplicacion sin causa, mandar una no guarda nada", "51608/NULL", Editar(Coord, e1, "CAUSA_MODO_AUTONOMO", C1) + "/" + CausaDe(e1));
        Check("W de vuelta a una elegible: sigue vacia (no revive la de antes)", "ok/NULL", Editar(Coord, e1, "APLICACION", "Servidor TDA") + "/" + CausaDe(e1));
        Check("W de no elegible a elegible con causa en el mismo guardado", "ok/ok/" + C2,
              Editar(Coord, e1, "APLICACION", "SAP") + "/" + Editar(Coord, e1, "APLICACION", "Sucursal Aislada", "CAUSA_MODO_AUTONOMO", C2) + "/" + CausaDe(e1));
        Check("W entre dos elegibles la causa se conserva", "ok/" + C2, Editar(Coord, e1, "APLICACION", "Modo Autónomo") + "/" + CausaDe(e1));
        Exec(Base, "UPDATE crit.Causa SET Activo = 0 WHERE Categoria = N'" + C2 + "';");
        Check("W una causa guardada que se desactiva se conserva al editar lo demas, pero ya no se elige", "ok/" + C2 + "/51664",
              Editar(Coord, e1, "TITULO", "t3", "CAUSA_MODO_AUTONOMO", C2) + "/" + CausaDe(e1) + "/" + Editar(Coord, ids[1], "CAUSA_MODO_AUTONOMO", null).Replace("ok", "") + Editar(Coord, ids[1], "CAUSA_MODO_AUTONOMO", C2));
        Exec(Base, "UPDATE crit.Causa SET Activo = 1 WHERE Categoria = N'" + C2 + "';");
        Check("W los demas incidentes siguen editables", "ok/NULL", Editar(Coord, idPos, "TITULO", "pos") + "/" + CausaDe(idPos));

        // Descarga
        Llamar("inc.usp_Historico_Exportar", delegate (SqlCommand c)
        {
            Texto(c, "@Actor", Lector); P(c, "@Desde", SqlDbType.Date, new DateTime(2025, 12, 15)); P(c, "@Hasta", SqlDbType.Date, new DateTime(2026, 12, 16)); P(c, "@OffsetMin", SqlDbType.Int, -360);
        });
        var ex76 = Resultado.Tables[0];
        Check("W descarga: la columna va al final; capturado con su causa, Excel vacio", "CausaModoAutonomo/" + C2 + "/True",
              ex76.Columns[ex76.Columns.Count - 1].ColumnName + "/" + ex76.Rows.Cast<DataRow>().Single(x => (bool)x["Captura"] && (int)x["IncidenteId"] == e1)["CausaModoAutonomo"] + "/" +
              ex76.Rows.Cast<DataRow>().Where(x => !(bool)x["Captura"]).All(x => x["CausaModoAutonomo"] == DBNull.Value));

        // Excel: la causa es la Categoria
        string[] w = new[] { "1", "2", "3" }.Select(f => Uno("SELECT IncidenteId FROM crit.Incidente WHERE Hoja = N'W' AND Fila = " + f)).ToArray();
        Func<string, string> rastro = id => Uno("SELECT TOP (1) CONCAT(Campo, '|', ISNULL(Antes, '-'), '|', Despues, '|', Actor, '|', CASE WHEN ABS(DATEDIFF(MINUTE, FechaUtc, SYSUTCDATETIME())) < 5 THEN 'ahora' END) " +
                                                "FROM inc.HistoricoCambio WHERE IncidenteId = " + id + " ORDER BY IdCambio DESC");
        for (var n = 0; n < 3; n++)
        {
            var previa = CategoriaExcel(w[n]).Replace("NULL", "-");
            Check("W Excel " + new[] { "Modo Autonomo", "Sucursal Aislada", "Servidor TDA" }[n] + ": Categoria de crit.Causa, con rastro", "ok/" + C2 + "/CATEGORIA|" + previa + "|" + C2 + "|" + Coord + "|ahora",
                  EditarExcel(Coord, int.Parse(w[n]), "CATEGORIA", C2) + "/" + CategoriaExcel(w[n]) + "/" + rastro(w[n]));
        }
        Check("W Excel: ruta de iniciativas, causa inexistente o inactiva se rechazan", "51664/51664/51664/" + C2,
              EditarExcel(Coord, int.Parse(w[0]), "CATEGORIA", "/POS/Cobro/Falla") + "/" + EditarExcel(Coord, int.Parse(w[0]), "CATEGORIA", "Inventada") + "/" +
              EditarExcel(Coord, int.Parse(w[0]), "CATEGORIA", CInactiva) + "/" + CategoriaExcel(w[0]));
        Check("W Excel: vaciar la categoria se puede", "ok/NULL", EditarExcel(Coord, int.Parse(w[0]), "CATEGORIA", null) + "/" + CategoriaExcel(w[0]));
        Exec(Base, "UPDATE crit.Incidente SET Categoria = N'/POS/Vieja' WHERE IncidenteId = " + w[0]);
        Check("W Excel: editar otro campo no exige cambiar una ruta vieja", "ok//POS/Vieja", EditarExcel(Coord, int.Parse(w[0]), "RESOLUTOR", "Mesa") + "/" + CategoriaExcel(w[0]));
        Check("W Excel otra aplicacion: la categoria sigue siendo texto libre", "ok//SAP/Ruta/Nueva", EditarExcel(Coord, 2, "CATEGORIA", "/SAP/Ruta/Nueva") + "/" + CategoriaExcel("2"));
        Check("W Excel: cuenta la aplicacion que queda (a Modo Autonomo con ruta, no; a POS con ruta, si)", "51664/ok",
              EditarExcel(Coord, 2, "APLICACION", "Modo Autónomo", "CATEGORIA", "/SAP/Otra") + "/" + EditarExcel(Coord, int.Parse(w[2]), "APLICACION", "POS", "CATEGORIA", "/POS/Cobro"));
        Check("W integridad: Origen, Alcance, Nivel2, Nivel3 y demas clasificacion, crit.TicketMA y crit.Causa intactos", antes, Protegido());

        Check("W 76R con causas capturadas se niega", true, Script(R76).Contains("tienen causa de Modo Autonomo; se perderia"));
        Exec(Base, "UPDATE inc.Incidente SET CausaModoAutonomo = NULL;");
        Check("W 76R sin causas: vuelve a 73; la base deja de conocer el campo", "sin error/51661/ok", Script(R76) + "/" + Editar(Coord, e1, "CAUSA_MODO_AUTONOMO", C1) + "/" + Editar(Coord, e1, "TITULO", "fin"));
        Check("W 76 al final", "sin error", Script(M76));

        Ehub();
    }

    // ---- Y sql/86 (opcional): Ehub tambien lleva causa
    const string M86 = "86_incidentes_causa_ehub.sql", R86 = "86_incidentes_causa_ehub_rollback.sql";
    static bool SitioConEhub() { bool ehub; IncidentesQueries.CausasModoAutonomo(Coord, out ehub); return ehub; }

    static void Ehub()
    {
        // Sin 86: lo de sql/76 tal cual, con el sitio nuevo
        bool eh;
        Check("Y sin 86: el sitio recibe las causas y no ofrece Ehub", "3/False", IncidentesQueries.CausasModoAutonomo(Coord, out eh).Count + "/" + eh);
        Check("Y sin 86: alta de Ehub como siempre, y Modo Autonomo con su causa", "NULL/" + C1, CausaDe(AltaMA(Coord, "Ehub", null)) + "/" + CausaDe(AltaMA(Coord, "Modo Autónomo", C1)));
        Exec(Base, "INSERT crit.Incidente (Fuente, Hoja, Fila, Anio, FechaInicio, Tipo, Severidad, Estado, Aplicacion, Categoria, Origen, Alcance, Nivel2, Nivel3, CreadoEn, CreadoPor, Anulado) VALUES " +
                   "('Excel', N'Y', 1, 2026, '2026-07-01', N'Puntual', N'S3', N'Resuelto', N'Ehub', N'eHub', 'OTRO', 'ZONA', N'y2', N'y3', '2026-12-01', N'cargador', 0), " +
                   "('Excel', N'Y', 2, 2026, '2026-07-02', N'Puntual', N'S3', N'Resuelto', N'Jobs de eHub', N'/Archivos bancarios', 'OTRO', 'ZONA', N'y2', N'y3', '2026-12-01', N'cargador', 0);");
        var xe = int.Parse(Uno("SELECT IncidenteId FROM crit.Incidente WHERE Hoja = N'Y' AND Fila = 1"));
        var xj = int.Parse(Uno("SELECT IncidenteId FROM crit.Incidente WHERE Hoja = N'Y' AND Fila = 2"));
        Check("Y sin 86: la categoria de Ehub en el Excel sigue libre", "ok//Ehub/Ruta", EditarExcel(Coord, xe, "CATEGORIA", "/Ehub/Ruta") + "/" + CategoriaExcel(xe.ToString()));
        Check("Y 86R sin 86 se niega", true, Script(R86).StartsWith("50000:Rollback 86: 2 de los 2"));
        Check("Y 86 sin 76 se niega", "sin error/True/sin error", Script(R76Vacio()) + "/" + Script(M86).StartsWith("50000:Migracion 86: 2 de los 2") + "/" + Script(M76));
        var antes = Protegido();
        var objetos = Uno("SELECT CONCAT((SELECT COUNT(*) FROM sys.objects), '/', (SELECT COUNT(*) FROM sys.columns AS c JOIN sys.tables AS t ON t.object_id = c.object_id))");
        Check("Y 86", "sin error", Script(M86));
        Check("Y 86 otra vez se niega", true, Script(M86).StartsWith("50000:Migracion 86: 2 de los 2"));
        Check("Y 86R recien aplicada, y 86 de nuevo", "sin error/False/sin error/True", Script(R86) + "/" + SitioConEhub() + "/" + Script(M86) + "/" + SitioConEhub());
        Check("Y sin tablas, columnas ni objetos nuevos; la regla sigue vedada a la cuenta del sitio", objetos + "/229",
              Uno("SELECT CONCAT((SELECT COUNT(*) FROM sys.objects), '/', (SELECT COUNT(*) FROM sys.columns AS c JOIN sys.tables AS t ON t.object_id = c.object_id))") + "/" +
              ComoSitio("DECLARE @n bit = (SELECT Aplica FROM inc.tvf_AplicacionModoAutonomo(N'Ehub'));"));
        Check("Y solo Ehub y AGLSEHUBDB; las otras que lo contienen y las de antes, igual", "111100010011110", string.Join("", new[] { "Ehub", "ehub", "EHUB", " eHub ", "Job eHub", "Jobs de eHub", "Procesos eHub",
              "AGLSEHUBDB", "servidor corpehubdbcons", "E-hub", "Modo Autónomo", "sucursal aislada", "Servidor TDA", "MODO AUTONOMO", "POS" }
              .Select(a => Uno("SELECT CONVERT(int, Aplica) FROM inc.tvf_AplicacionModoAutonomo(N'" + a + "')"))));
        Check("Y mismas causas, en su orden", C1 + ";" + C2 + ";" + C3, string.Join(";", IncidentesQueries.CausasModoAutonomo(Coord, out eh)));

        // Alta y validacion
        var id = AltaMA(Coord, "Ehub", C2);
        Check("Y alta con Ehub: causa y linea de tiempo", C2 + "/True", CausaDe(id) + "/" + UltimoEvento(id).EndsWith("; causa de Modo Autónomo «" + C2 + "»"));
        Check("Y alta con ehub, sin causa (opcional)", "NULL", CausaDe(AltaMA(Coord, "ehub", null)));
        Check("Y alta: causa inexistente o inactiva se rechaza (51664 = 400)", "51664/400;51664/400", AltaMAError("Ehub", "Inventada") + ";" + AltaMAError("Ehub", CInactiva));
        Check("Y alta con Jobs de eHub: NULL aunque llegue una causa", "NULL", CausaDe(AltaMA(Coord, "Jobs de eHub", C2)));

        // Edicion
        Check("Y editar: anterior, nueva, quien y cuando", "ok/" + C3 + "#ACTUALIZADO|" + Coord2 + "|ahora|Editado: causa de Modo Autónomo «" + C2 + "» → «" + C3 + "»",
              Editar(Coord2, id, "CAUSA_MODO_AUTONOMO", C3) + "/" + CausaDe(id) + "#" + UltimoEvento(id));
        Check("Y editar con causa inexistente o inactiva: no cambia nada", "51664/51664/" + C3, Editar(Coord, id, "CAUSA_MODO_AUTONOMO", "Inventada") + "/" + Editar(Coord, id, "CAUSA_MODO_AUTONOMO", CInactiva) + "/" + CausaDe(id));
        Check("Y vaciar", "ok/NULL/True", Editar(Coord, id, "CAUSA_MODO_AUTONOMO", null) + "/" + CausaDe(id) + "/" + UltimoEvento(id).EndsWith("«" + C3 + "» → —"));
        Check("Y Ehub a Modo Autonomo conserva la causa; a POS y a Jobs de eHub la borra", "ok/ok/" + C1 + "/ok/NULL/ok/ok/NULL",
              Editar(Coord, id, "CAUSA_MODO_AUTONOMO", C1) + "/" + Editar(Coord, id, "APLICACION", "Modo Autónomo") + "/" + CausaDe(id) + "/" + Editar(Coord, id, "APLICACION", "POS") + "/" + CausaDe(id) + "/" +
              Editar(Coord, id, "APLICACION", "Ehub", "CAUSA_MODO_AUTONOMO", C1) + "/" + Editar(Coord, id, "APLICACION", "Jobs de eHub") + "/" + CausaDe(id));
        Check("Y de POS a Ehub con causa en el mismo guardado", "ok/ok/" + C2, Editar(Coord, id, "APLICACION", "POS") + "/" + Editar(Coord, id, "APLICACION", "Ehub", "CAUSA_MODO_AUTONOMO", C2) + "/" + CausaDe(id));

        // AGLSEHUBDB: la misma regla en los tres procedimientos
        Check("Y AGLSEHUBDB: alta, causa inexistente, edicion, y al pasar a Jobs de eHub se borra", C1 + "/51664/400/ok/" + C2 + "/ok/NULL", Agls());
        Exec(Base, "UPDATE crit.Incidente SET Aplicacion = N'AGLSEHUBDB' WHERE IncidenteId = " + xj + ";");
        Check("Y Excel AGLSEHUBDB: ruta se rechaza, causa de crit.Causa entra", "51664/ok/" + C1, EditarExcel(Coord, xj, "CATEGORIA", "/Otra/Ruta") + "/" + EditarExcel(Coord, xj, "CATEGORIA", C1) + "/" + CategoriaExcel(xj.ToString()));
        Exec(Base, "UPDATE crit.Incidente SET Aplicacion = N'Jobs de eHub' WHERE IncidenteId = " + xj + ";");

        // Excel
        Check("Y Excel Ehub: ruta o causa inactiva se rechazan; editar otro campo conserva la ruta", "51664/51664/ok//Ehub/Ruta",
              EditarExcel(Coord, xe, "CATEGORIA", "/Otra/Ruta") + "/" + EditarExcel(Coord, xe, "CATEGORIA", CInactiva) + "/" + EditarExcel(Coord, xe, "RESOLUTOR", "Mesa") + "/" + CategoriaExcel(xe.ToString()));
        Check("Y Excel Ehub: causa de crit.Causa, con rastro", "ok/CATEGORIA|/Ehub/Ruta|" + C2 + "|" + Coord, EditarExcel(Coord, xe, "CATEGORIA", C2) + "/" +
              Uno("SELECT TOP (1) CONCAT(Campo, '|', Antes, '|', Despues, '|', Actor) FROM inc.HistoricoCambio WHERE IncidenteId = " + xe + " ORDER BY IdCambio DESC"));
        Check("Y Excel Jobs de eHub: categoria libre", "ok//Archivos/Otra", EditarExcel(Coord, xj, "CATEGORIA", "/Archivos/Otra") + "/" + CategoriaExcel(xj.ToString()));
        Check("Y integridad: clasificacion, crit.TicketMA y crit.Causa intactos", antes, Protegido());

        Check("Y 86R con causas en Ehub se niega", true, Script(R86).StartsWith("50000:Rollback 86: 1 incidentes de Ehub o AGLSEHUBDB tienen causa"));
        Check("Y 86R sin ellas: vuelve a 76, y Modo Autonomo sigue", "ok/sin error/False/NULL/" + C1,
              Editar(Coord, id, "CAUSA_MODO_AUTONOMO", null) + "/" + Script(R86) + "/" + SitioConEhub() + "/" + CausaDe(AltaMA(Coord, "Ehub", C2)) + "/" + CausaDe(AltaMA(Coord, "Modo Autónomo", C1)));
        Exec(Base, "UPDATE inc.Incidente SET CausaModoAutonomo = NULL;");
        Check("Y 86 y despues 76R: 76 se puede deshacer con 86 puesta", "sin error/sin error", Script(M86) + "/" + Script(R76));

        Repetidas();
    }

    // ---- Z sql/87: un solo nombre por aplicacion (solo datos)
    const string M87 = "87_incidentes_aplicaciones_repetidas.sql", R87 = "87_incidentes_aplicaciones_repetidas_rollback.sql";
    static string Aplicaciones()
    {
        return Uno("SELECT CONVERT(varchar(64), HASHBYTES('SHA2_256', CONVERT(nvarchar(max), CONCAT((SELECT IncidenteId, Aplicacion FROM crit.Incidente ORDER BY IncidenteId FOR XML RAW), " +
                   "(SELECT IdIncidente, Aplicacion FROM inc.Incidente ORDER BY IdIncidente FOR XML RAW), (SELECT * FROM inc.HistoricoCambio ORDER BY IdCambio FOR XML RAW), " +
                   "(SELECT * FROM inc.IncidenteEvento ORDER BY IdEvento FOR XML RAW)))), 2)");
    }
    static string AppExcel(int fila) { return Uno("SELECT Aplicacion FROM crit.Incidente WHERE Hoja = N'Z' AND Fila = " + fila); }
    static string AppSitio(int id) { return Uno("SELECT Aplicacion FROM inc.Incidente WHERE IdIncidente = " + id); }
    static string Rastro87() { return Uno("SELECT CONCAT((SELECT COUNT(*) FROM inc.HistoricoCambio WHERE Actor LIKE N'sql/87 %'), '+', (SELECT COUNT(*) FROM inc.IncidenteEvento WHERE Actor LIKE N'sql/87 %'))"); }

    static string Diag87()
    {
        var salida = new List<string>();
        using (var cn = Abrir(Base)) using (var c = new SqlCommand(File.ReadAllText(Path.Combine("sql", "diag", "diag_87_aplicaciones.sql")), cn) { CommandTimeout = 120 })
        using (var r = c.ExecuteReader()) while (r.Read()) salida.Add((string)r["Resultado"]);
        return string.Join(",", salida);
    }

    static void Repetidas()
    {
        var pares = Regex.Matches(File.ReadAllText(Path.Combine("sql", M87)), @"^    \(N'(.+)', N'(.+)'\)[,;]", RegexOptions.Multiline).Cast<Match>().ToList();
        var pares87R = Regex.Matches(File.ReadAllText(Path.Combine("sql", R87)), @"^    \(N'(.+)', N'(.+)'\)[,;]", RegexOptions.Multiline).Cast<Match>().ToList();
        Check("Z 145 nombres, la misma lista en 87 y 87R; ninguno correcto esta tambien como equivocado", "145/True/0", pares.Count + "/" + pares.Select(p => p.Value).SequenceEqual(pares87R.Select(p => p.Value)) + "/" +
              pares.Select(p => p.Groups[2].Value).Intersect(pares.Select(p => p.Groups[1].Value)).Count());
        var valores = new List<string>();
        for (var f = 0; f < pares.Count; f++) valores.Add("('Excel', N'Z', " + (f + 1) + ", N'" + pares[f].Groups[1].Value + "', N'MA" + f + "', 0)");
        // 201-206: lo que no se toca (correcto, por decidir, anulado, parecido)
        valores.Add("('Excel', N'Z', 201, N'Modo Autónomo', N'MA', 0)"); valores.Add("('Excel', N'Z', 202, N'BY', NULL, 0)"); valores.Add("('Excel', N'Z', 203, N'RF', NULL, 0)");
        valores.Add("('Excel', N'Z', 204, N'Modo autonomo', N'MA', 1)"); valores.Add("('Excel', N'Z', 205, N'Lina de cajas Modo autonomo', N'MA', 0)"); valores.Add("('Excel', N'Z', 206, NULL, NULL, 0)");
        Exec(Base, "INSERT crit.Incidente (Fuente, Hoja, Fila, Aplicacion, AplicacionMA, Anulado, Anio, FechaInicio, Tipo, Severidad, Estado, CreadoEn, CreadoPor) " +
                   "SELECT v.F, v.H, v.N, v.A, v.M, v.X, 2026, '2026-08-01', N'Puntual', N'S3', N'Resuelto', '2026-12-01', N'cargador' FROM (VALUES " + string.Join(", ", valores) + ") AS v (F, H, N, A, M, X);");
        var s1 = AltaMA(Coord, "Linea de cajas", null); var s2 = AltaMA(Coord, "POS", null); var s3 = AltaMA(Coord, "Modo autonomo", null);
        var protegido = Protegido(); var antes = Aplicaciones();
        var otras = Uno("SELECT COUNT(*) FROM crit.Incidente WHERE Anulado = 0 AND Hoja <> N'Z'");
        Check("Z 87R sin 87 no cambia nada", "sin error/True", Script(R87) + "/" + (Aplicaciones() == antes));

        Check("Z 87", "sin error", Script(M87));
        Check("Z los 145 quedan con su nombre correcto", "", string.Join(";", pares.Select((p, f) => AppExcel(f + 1) == p.Groups[2].Value ? null : p.Groups[1].Value).Where(v => v != null)));
        Check("Z intactos: el correcto, los por decidir, el anulado, el parecido y el vacio", "Modo Autónomo/BY/RF/Modo autonomo/Lina de cajas Modo autonomo/NULL",
              string.Join("/", new[] { 201, 202, 203, 204, 205 }.Select(AppExcel)) + "/" + Uno("SELECT ISNULL(Aplicacion, N'NULL') FROM crit.Incidente WHERE Hoja = N'Z' AND Fila = 206"));
        Check("Z AplicacionMA, clasificacion, crit.TicketMA y crit.Causa intactos", protegido, Protegido());
        Check("Z sitio: nombre, linea de tiempo y POS igual", "Línea de cajas/True/POS/Modo Autónomo", AppSitio(s1) + "/" + UltimoEvento(s1).EndsWith("|ahora|Editado: aplicación «Linea de cajas» → «Línea de cajas»") + "/" + AppSitio(s2) + "/" + AppSitio(s3));
        Check("Z Excel: antes, despues, hoja, fila y quien", "APLICACION|" + pares[0].Groups[1].Value + "|" + pares[0].Groups[2].Value + "|Z|1|True",
              Uno("SELECT CONCAT(Campo, '|', Antes, '|', Despues, '|', Hoja, '|', Fila, '|', IIF(Actor = N'sql/87 ' + ORIGINAL_LOGIN(), 'True', 'False')) FROM inc.HistoricoCambio WHERE Hoja = N'Z' AND Fila = 1"));
        var lista = ((System.Collections.IEnumerable)IncidentesQueries.Sugerencias(Coord)["APLICACION"]).Cast<object>().Select(Convert.ToString).ToList();
        Check("Z la lista del alta: un solo Modo Autonomo, sin equivocados", "Modo Autónomo/0", string.Join(",", lista.Where(v => v.StartsWith("Modo"))) + "/" +
              lista.Count(v => pares.Any(p => p.Groups[1].Value == v)));
        Check("Z los registros corregidos se siguen editando en el sitio", "ok/ok", EditarExcel(Coord, int.Parse(Uno("SELECT IncidenteId FROM crit.Incidente WHERE Hoja = N'Z' AND Fila = 2")), "RESOLUTOR", "Mesa") + "/" + Editar(Coord, s1, "TITULO", "Otro"));
        var r = Rastro87(); var con = Aplicaciones();
        Check("Z 87 otra vez: sin error y sin cambios", "sin error/" + r + "/True", Script(M87) + "/" + Rastro87() + "/" + (Aplicaciones() == con));

        // El diagnostico: 6 sale por MODO AUTONOMO (hoja W), que 87 no lista
        Check("Z diagnostico con 87 bien aplicada", "DATO,DATO,OK,OK,OK,REVISAR,OK,DATO,DATO", Diag87());
        Exec(Base, "UPDATE crit.Incidente SET Aplicacion = N'Sevidor' WHERE Hoja = N'Z' AND Fila IN (5, 6); UPDATE inc.Incidente SET Aplicacion = N'Linea de cajas' WHERE IdIncidente = " + s1 + "; " +
                   "UPDATE crit.Incidente SET Aplicacion = N'Modo Autónomo' WHERE Aplicacion COLLATE Latin1_General_BIN2 = N'MODO AUTONOMO';");
        Check("Z diagnostico: avisa de nombres viejos que volvieron", "DATO,DATO,REVISAR,REVISAR,REVISAR,REVISAR,OK,DATO,DATO", Diag87());
        Exec(Base, "UPDATE crit.Incidente SET Aplicacion = N'" + pares[4].Groups[2].Value + "' WHERE Hoja = N'Z' AND Fila = 5; UPDATE crit.Incidente SET Aplicacion = N'" + pares[5].Groups[2].Value + "' WHERE Hoja = N'Z' AND Fila = 6; " +
                   "UPDATE inc.Incidente SET Aplicacion = N'Línea de cajas' WHERE IdIncidente = " + s1 + ";");
        Check("Z diagnostico sin repetidos", "DATO,DATO,OK,OK,OK,OK,OK,DATO,DATO", Diag87());

        // El cargador reinserta un nombre viejo: correrlo de nuevo lo corrige
        Exec(Base, "DELETE crit.Incidente WHERE Hoja = N'Z' AND Fila = 3; INSERT crit.Incidente (Fuente, Hoja, Fila, Aplicacion, Anulado, Anio, FechaInicio, CreadoEn, CreadoPor) VALUES ('Excel', N'Z', 3, N'Sevidor', 0, 2026, '2026-08-01', '2026-12-01', N'cargador');");
        Check("Z tras otra carga del Excel, 87 corrige lo que volvio", "sin error/Servidor", Script(M87) + "/" + AppExcel(3));

        // Rollback: respeta lo editado despues
        var e4 = int.Parse(Uno("SELECT IncidenteId FROM crit.Incidente WHERE Hoja = N'Z' AND Fila = 4"));
        Check("Z ediciones despues de 87", "ok/ok", EditarExcel(Coord, e4, "APLICACION", "Elegida despues") + "/" + Editar(Coord, s3, "APLICACION", "Sucursal Aislada"));
        Check("Z 87R", "sin error", Script(R87));
        Check("Z 87R: cada quien con su nombre de antes; lo editado despues se respeta", "/Linea de cajas/Elegida despues/Sucursal Aislada/1+1",
              string.Join(";", pares.Select((p, f) => f == 2 || f == 3 || AppExcel(f + 1) == p.Groups[1].Value ? null : p.Groups[1].Value).Where(v => v != null)) + "/" + AppSitio(s1) + "/" + AppExcel(4) + "/" + AppSitio(s3) + "/" +
              Uno("SELECT CONCAT((SELECT COUNT(*) FROM inc.HistoricoCambio AS h JOIN crit.Incidente AS i ON i.IncidenteId = h.IncidenteId WHERE h.Actor LIKE N'sql/87 %'), '+', (SELECT COUNT(*) FROM inc.IncidenteEvento WHERE Actor LIKE N'sql/87 %'))"));
        Check("Z 87 y 87R: clasificacion y AplicacionMA sin tocar", "sin error/sin error/True", Script(M87) + "/" + Script(R87) + "/" + (Uno("SELECT COUNT(*) FROM crit.Incidente WHERE Hoja = N'Z' AND Fila <> 3 AND AplicacionMA = CONCAT(N'MA', Fila - 1)") == "144"));
    }

    static string Agls()
    {
        var id = AltaMA(Coord, "AGLSEHUBDB", C1);
        return CausaDe(id) + "/" + AltaMAError("aglsehubdb", "Inventada") + "/" + Editar(Coord, id, "CAUSA_MODO_AUTONOMO", C2) + "/" + CausaDe(id) + "/" +
               Editar(Coord, id, "APLICACION", "Jobs de eHub") + "/" + CausaDe(id);
    }

    // 76R exige que no haya causas capturadas.
    static string R76Vacio() { Exec(Base, "UPDATE inc.Incidente SET CausaModoAutonomo = NULL;"); return R76; }

    static string Estado400(Action a)
    {
        try { a(); return "sin error"; }
        catch (IncidentesError ex) { return Convert.ToString(ex.Estado, CultureInfo.InvariantCulture); }
    }
}
