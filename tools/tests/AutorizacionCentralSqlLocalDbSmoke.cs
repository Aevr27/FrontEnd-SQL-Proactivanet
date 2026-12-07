// Prueba de INTEGRACION de sql/53 y sql/54 (+ rollbacks) y de
// App_Code/AccesoModulo.cs contra bases DESECHABLES de SQL Server LocalDB.
// Crea GestionAdminPrueba_Autz<n> (exenta de aprobacion, como toda base de
// prueba) y AutzGuarda<n> (sin la exencion, para la guarda); borra ambas al
// final. Nunca toca la VM, QA ni Tickets_Proactivanet.
//
// dbo.UsuariosAdmin con la forma verificada en la VM (2026-10-05): Acceso
// nvarchar(3) NOT NULL, CHECK MOD|ADM, DEFAULT MOD; mas NombreSolicitante
// (sql/35). La cuenta del sitio (PROACTIVANETAD) es db_datareader +
// db_datawriter con EXECUTE sobre adm, como en la VM.
//
// El sitio lee con FuenteAutorizacionSql (la clase real) por la cadena del
// .exe.config que la prueba escribe; las escrituras van como PROACTIVANETAD.
//
// Casos (prefijo del rotulo):
//   G  guardas: sin aprobar, triggers, blancos raros, 54 sin 53, reaplicar.
//   S  siembra: por cuenta, ADM -> INICIATIVAS.ADMIN y MOD ->
//      INICIATIVAS.GESTOR (sql/55) = RolAdmin.Resolver sobre Acceso (con
//      FuenteRolesAdminSql, la del sitio); ningun ADM global sembrado; la
//      promocion es aparte (Inicializar).
//   T  trigger de Acceso: un cambio a mano que cambia el rol efectivo se
//      rechaza; nombre, correo y filas que no lo cambian pasan.
//   P  permisos: el sitio no escribe tablas ni llama Inicializar/Sincronizar;
//      si escribe por los procedimientos (cadena de propietarios).
//   A  asignaciones: directorio + roles en una transaccion, multi-modulo,
//      multi-rol, version, sin cambios, un rol de nivel por modulo,
//      normalizacion y cuentas invalidas, inactivos (asignacion, rol,
//      modulo), modulo nuevo por catalogo, puente con Acceso.
//   D  administrador de modulo (Incidentes e Iniciativas): solo su modulo,
//      nunca ADM global, nunca su propia cuenta, sin otros modulos.
//   I  primer ADM global: db_owner + bandera + ninguno activo.
//   B  bitacora: cada cambio deja evento; historial con permisos.
//   M  sql/54: copia, paridad C# = inc.tvf_Acceso, restringidos (el ADM
//      global los ve en lista y detalle; el ADMIN del modulo no), procs
//      viejos congelados, handler de roles (proyeccion y guardar).
//   X  rollbacks: 53R se niega con 54; 54R devuelve el estado central a
//      inc.UsuarioRol; 54 se reaplica sin duplicar; 53R con y sin
//      confirmaciones; Acceso vuelve a NOT NULL.
//
// Compilar (C# 5) y correr con cwd = raiz del repo (Git Bash: MSYS_NO_PATHCONV=1):
//   csc /nologo /target:library /out:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll App_Code\*.cs
//   csc /nologo /out:AutorizacionCentralSqlLocalDbSmoke.exe /r:adm.dll /r:System.dll /r:System.Data.dll ^
//       tools\tests\AutorizacionCentralSqlLocalDbSmoke.cs
//   AutorizacionCentralSqlLocalDbSmoke.exe
using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;

public static class AutorizacionCentralSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    // Cuentas sembradas desde Acceso.
    const string Adm = @"SORIANA\T_ADM";
    const string Adm2 = @"SORIANA\T_ADM2";
    const string Mod = @"SORIANA\T_MOD";
    const string Mixto = @"SORIANA\T_MIX";
    // Cuentas que se crean en la prueba.
    const string Nuevo = @"SORIANA\T_NUEVO";
    const string IncAdmin = @"SORIANA\T_INCADM";
    const string Otro = @"SORIANA\T_OTRO";
    const string Nadie = @"SORIANA\T_NADIE";

    static string Base, Guarda;
    static int fallos = 0, pasados = 0;

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado, CultureInfo.InvariantCulture);
        var o = Convert.ToString(obtenido, CultureInfo.InvariantCulture);
        var ok = e == o; if (ok) pasados++; else fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }
    static void Contiene(string caso, string aguja, string pajar)
    {
        var ok = pajar != null && pajar.Contains(aguja); if (ok) pasados++; else fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  se esperaba \"" + aguja + "\" en: " + pajar));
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
    // Error SQL (numero) o "ok", como el sitio.
    static string ComoSitio(string sql)
    {
        try { using (var cn = Abrir(Base)) Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD'; " + sql); return "ok"; }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    static void Lotes(SqlConnection cn, string sql)
    {
        foreach (var lote in Regex.Split(sql, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
            if (lote.Trim().Length > 0) Exec(cn, lote);
    }
    // Primer error (numero:mensaje) o "sin error"; con `antes` se declaran
    // variables de sesion (confirmaciones de rollback).
    static string Script(string db, string archivo, string aprobar, string antes = null)
    {
        var sql = File.ReadAllText(Path.Combine("sql", archivo));
        using (var cn = Abrir(db))
        {
            if (aprobar != null) Exec(cn, "EXEC sys.sp_set_session_context N'aprobar_migracion', N'" + aprobar + "';");
            if (antes != null) Exec(cn, antes);
            try { Lotes(cn, sql); return "sin error"; }
            catch (SqlException ex) { return ex.Number + ":" + ex.Message; }
            finally { Exec(cn, "SET NOEXEC OFF; IF @@TRANCOUNT > 0 ROLLBACK;"); }
        }
    }
    static void Crear(string db) { Borrar(db); using (var m = Abrir("master")) Exec(m, "CREATE DATABASE [" + db + "]"); }
    static void Borrar(string db)
    {
        using (var m = Abrir("master"))
            Exec(m, "IF DB_ID(N'" + db + "') IS NOT NULL BEGIN ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "]; END");
    }

    const string Directorio = @"
CREATE TABLE dbo.UsuariosAdmin (Usuario nvarchar(50) NULL, CorreoUsuario nvarchar(50) NULL,
    Acceso nvarchar(3) NOT NULL CONSTRAINT CK_UsuariosAdmin_Acceso CHECK (Acceso IN (N'MOD', N'ADM')) CONSTRAINT DF_UsuariosAdmin_Acceso DEFAULT (N'MOD'),
    NombreSolicitante nvarchar(255) NULL);
INSERT dbo.UsuariosAdmin (Usuario, CorreoUsuario, Acceso, NombreSolicitante) VALUES
 (N'SORIANA\t_adm', N't_adm@soriana.com', N'ADM', N'Admin Uno'),
 (N' soriana\T_ADM2 ', N't_adm2@soriana.com', N'adm', NULL),
 (N'SORIANA\t_mod', N't_mod@soriana.com', N'MOD', N'Moderador'),
 (N'SORIANA\t_mix', N't_mix@soriana.com', N'ADM', NULL), (N'SORIANA\t_mix', N't_mix@soriana.com', N'MOD', NULL),
 (N'SORIANA\t_dup', N't_dup@soriana.com', N'ADM', NULL), (N'SORIANA\t_dup', N't_dup@soriana.com', N'ADM', NULL),
 (N'sindominio', NULL, N'ADM', NULL), (NULL, NULL, N'MOD', NULL);";

    static void Preparar(string db)
    {
        Crear(db);
        using (var cn = Abrir(db))
        {
            Exec(cn, "EXEC (N'CREATE SCHEMA adm AUTHORIZATION dbo');");
            Exec(cn, "CREATE USER [PROACTIVANETAD] WITHOUT LOGIN; ALTER ROLE db_datareader ADD MEMBER [PROACTIVANETAD]; " +
                     "ALTER ROLE db_datawriter ADD MEMBER [PROACTIVANETAD]; GRANT EXECUTE ON SCHEMA::adm TO [PROACTIVANETAD];");
            Exec(cn, Directorio);
        }
    }

    // ------------------------------------------------ llamadas como el sitio
    static string Asignar(string actor, string usuario, string nombre, string correo, string motivo,
                          string[] modulos, string[] roles, byte[] version, out byte[] nueva)
    {
        nueva = null;
        try
        {
            using (var cn = Abrir(Base))
            {
                Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD';");
                using (var c = new SqlCommand("adm.usp_Autorizacion_Asignar", cn) { CommandType = CommandType.StoredProcedure })
                {
                    c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor;
                    c.Parameters.Add("@Usuario", SqlDbType.NVarChar, 4000).Value = (object)usuario ?? DBNull.Value;
                    c.Parameters.Add("@Nombre", SqlDbType.NVarChar, 4000).Value = (object)nombre ?? DBNull.Value;
                    c.Parameters.Add("@Correo", SqlDbType.NVarChar, 4000).Value = (object)correo ?? DBNull.Value;
                    c.Parameters.Add("@Motivo", SqlDbType.NVarChar, 4000).Value = (object)motivo ?? DBNull.Value;
                    var tm = new DataTable(); tm.Columns.Add("Codigo", typeof(string));
                    foreach (var m in modulos) tm.Rows.Add(m);
                    var pm = c.Parameters.Add("@Modulos", SqlDbType.Structured); pm.TypeName = "adm.CodigoAutorizacionTipo"; pm.Value = tm;
                    var tr = new DataTable(); tr.Columns.Add("Modulo", typeof(string)); tr.Columns.Add("Rol", typeof(string));
                    foreach (var r in roles) { var p = r.Split('.'); tr.Rows.Add(p[0], p[1]); }
                    var pr = c.Parameters.Add("@Roles", SqlDbType.Structured); pr.TypeName = "adm.AsignacionAutorizacionTipo"; pr.Value = tr;
                    c.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = (object)version ?? DBNull.Value;
                    var v = c.Parameters.Add("@VersionNueva", SqlDbType.Binary, 8); v.Direction = ParameterDirection.Output;
                    c.ExecuteNonQuery();
                    nueva = v.Value as byte[];
                    return "ok";
                }
            }
        }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    static string Asignar(string actor, string usuario, string[] modulos, string[] roles, byte[] version)
    {
        byte[] n; return Asignar(actor, usuario, null, null, "prueba", modulos, roles, version, out n);
    }
    static string Global(string actor, string usuario, bool activo, byte[] version)
    {
        try
        {
            using (var cn = Abrir(Base))
            {
                Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD';");
                using (var c = new SqlCommand("adm.usp_Autorizacion_Global", cn) { CommandType = CommandType.StoredProcedure })
                {
                    c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor;
                    c.Parameters.Add("@Usuario", SqlDbType.NVarChar, 4000).Value = usuario;
                    c.Parameters.Add("@Activo", SqlDbType.Bit).Value = activo;
                    c.Parameters.Add("@Motivo", SqlDbType.NVarChar, 4000).Value = "prueba";
                    c.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = (object)version ?? DBNull.Value;
                    c.Parameters.Add("@VersionNueva", SqlDbType.Binary, 8).Direction = ParameterDirection.Output;
                    c.ExecuteNonQuery();
                    return "ok";
                }
            }
        }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    static DataSet Resultado;
    static string Leer(string proc, Action<SqlCommand> parametros)
    {
        Resultado = null;
        try
        {
            using (var cn = Abrir(Base))
            {
                Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD';");
                using (var c = new SqlCommand(proc, cn) { CommandType = CommandType.StoredProcedure })
                {
                    parametros(c);
                    var ds = new DataSet(); new SqlDataAdapter(c).Fill(ds); Resultado = ds;
                    return "ok";
                }
            }
        }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    static string Listar(string actor, string modulo)
    {
        return Leer("adm.usp_Autorizacion_Listar", delegate (SqlCommand c)
        {
            c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor;
            c.Parameters.Add("@Modulo", SqlDbType.VarChar, 30).Value = (object)modulo ?? DBNull.Value;
        });
    }
    static string Historial(string actor, string usuario, string modulo)
    {
        return Leer("adm.usp_Autorizacion_Historial", delegate (SqlCommand c)
        {
            c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor;
            c.Parameters.Add("@Usuario", SqlDbType.NVarChar, 4000).Value = usuario;
            c.Parameters.Add("@Modulo", SqlDbType.VarChar, 30).Value = (object)modulo ?? DBNull.Value;
        });
    }
    // VersionModulo de la cuenta en el modulo, como la ve la pantalla.
    static byte[] VersionDe(string actor, string usuario, string modulo)
    {
        Listar(actor, modulo);
        foreach (DataRow r in Resultado.Tables[0].Rows)
            if ((string)r["Usuario"] == usuario) return r["VersionModulo"] as byte[];
        return null;
    }
    static byte[] VersionGlobalDe(string usuario)
    {
        Listar(Adm, null);
        foreach (DataRow r in Resultado.Tables[0].Rows)
            if ((string)r["Usuario"] == usuario) return r["VersionGlobal"] as byte[];
        return null;
    }

    // ------------------------------------------- lo que decide el sitio
    static AutorizacionCuenta Sitio(string cuenta) { return AccesoModulo.Para(cuenta, new FuenteAutorizacionSql()); }
    // Lo que decide hoy Iniciativas en el sitio: la fuente real (dbo.UsuariosAdmin)
    // y RolAdmin.Resolver. Lo que hace un MOD/ADM depende solo de este valor.
    static string RolIniciativas(string cuenta) { return RolAdmin.Resolver(new FuenteRolesAdminSql().AccesosDe(cuenta)); }
    static string Derivado(string cuenta) { return Uno("SELECT CASE WHEN Acceso IS NULL THEN N'VIEWER' ELSE Acceso END FROM adm.tvf_Autorizacion_AccesoDerivado(N'" + cuenta + "')"); }
    static string Sql(string sql)
    {
        try { Exec(Base, sql); return "ok"; }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    // Incidentes restringidos que la lista devuelve al actor, o el error.
    static string RestringidosEnLista(string actor)
    {
        var e = Leer("inc.usp_Incidente_Listar", delegate (SqlCommand c)
        {
            c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor;
            foreach (var n in new[] { "@Severidades", "@Estados", "@Categorias" })
            {
                var t = new DataTable(); t.Columns.Add("Clave", typeof(string));
                var p = c.Parameters.Add(n, SqlDbType.Structured); p.TypeName = "inc.ClaveTipo"; p.Value = t;
            }
        });
        return e != "ok" ? e : Resultado.Tables[0].Select("Restringido = true").Length.ToString(CultureInfo.InvariantCulture);
    }
    static string Inc(string cuenta)
    {
        var r = AccesoModulo.RolEnIncidentes(Sitio(cuenta));
        return (r.Rol ?? "-") + "/" + (r.VeRestringidos ? "1" : "0");
    }
    static string IncBase(string cuenta)
    {
        using (var cn = Abrir(Base))
        using (var c = new SqlCommand("SELECT TOP (1) Rol, VeRestringidos FROM inc.tvf_Acceso(@u)", cn))
        {
            c.Parameters.Add("@u", SqlDbType.NVarChar, 4000).Value = cuenta;
            using (var r = c.ExecuteReader())
                return r.Read() ? r.GetString(0) + "/" + (r.GetBoolean(1) ? "1" : "0") : "-/0";
        }
    }
    static string Eventos(string usuario) { return Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento WHERE Usuario = N'" + usuario + "'"); }

    static int CrearIncidente(string actor, bool restringido)
    {
        using (var cn = Abrir(Base))
        {
            Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD';");
            using (var c = new SqlCommand("inc.usp_Incidente_Crear", cn) { CommandType = CommandType.StoredProcedure })
            {
                c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor;
                c.Parameters.Add("@Token", SqlDbType.UniqueIdentifier).Value = Guid.NewGuid();
                c.Parameters.Add("@Titulo", SqlDbType.NVarChar, 4000).Value = restringido ? "restringido" : "abierto";
                c.Parameters.Add("@Descripcion", SqlDbType.NVarChar, -1).Value = "desc";
                c.Parameters.Add("@Severidad", SqlDbType.VarChar, 30).Value = "SEV3";
                c.Parameters.Add("@Categoria", SqlDbType.VarChar, 30).Value = "RED";
                c.Parameters.Add("@ImpactoNegocio", SqlDbType.NVarChar, 4000).Value = DBNull.Value;
                c.Parameters.Add("@InicioImpactoUtc", SqlDbType.DateTime2).Value = DBNull.Value;
                c.Parameters.Add("@Restringido", SqlDbType.Bit).Value = restringido;
                var t = new DataTable(); t.Columns.Add("Tipo", typeof(string)); t.Columns.Add("Clave", typeof(string)); t.Columns.Add("Descripcion", typeof(string));
                var p = c.Parameters.Add("@Afectados", SqlDbType.Structured); p.TypeName = "inc.AfectadoTipo"; p.Value = t;
                var id = c.Parameters.Add("@IdIncidente", SqlDbType.Int); id.Direction = ParameterDirection.Output;
                c.Parameters.Add("@Version", SqlDbType.Binary, 8).Direction = ParameterDirection.Output;
                c.Parameters.Add("@Nuevo", SqlDbType.Bit).Direction = ParameterDirection.Output;
                c.ExecuteNonQuery();
                return (int)id.Value;
            }
        }
    }
    static string Visible(string actor, int id)
    {
        var e = Leer("inc.usp_Incidente_Detalle", delegate (SqlCommand c)
        {
            c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor;
            c.Parameters.Add("@IdIncidente", SqlDbType.Int).Value = id;
        });
        return e != "ok" ? e : (Resultado.Tables[0].Rows.Count == 1 ? "ve" : "no ve");
    }

    // ---------------------------------------------------------------- casos
    public static int Main()
    {
        // FuenteAutorizacionSql e IncidentesQueries leen la cadena del sitio
        // (ConnectionStringProvider): se escribe en el .exe.config y la
        // prueba se relanza para que .NET lo lea.
        var exe = Process.GetCurrentProcess().MainModule.FileName;
        if (Environment.GetEnvironmentVariable("AUTZ_BASE") == null)
        {
            var n = DateTime.Now.Ticks % 100000;
            var db = "GestionAdminPrueba_Autz" + n;
            File.WriteAllText(exe + ".config",
                "<?xml version=\"1.0\"?><configuration><connectionStrings><add name=\"TicketsProactivanet\" connectionString=\"" +
                Servidor + "Database=" + db + ";Pooling=false;\" /></connectionStrings></configuration>");
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Environment.CurrentDirectory };
            psi.EnvironmentVariables["AUTZ_BASE"] = db;
            psi.EnvironmentVariables["AUTZ_GUARDA"] = "AutzGuarda" + n;
            var p = Process.Start(psi);
            p.WaitForExit();
            File.Delete(exe + ".config");
            return p.ExitCode;
        }
        Base = Environment.GetEnvironmentVariable("AUTZ_BASE");
        Guarda = Environment.GetEnvironmentVariable("AUTZ_GUARDA");
        try
        {
            Correr();
        }
        catch (Exception ex)
        {
            fallos++;
            Console.WriteLine("FAIL  excepcion: " + ex);
        }
        finally
        {
            try { Borrar(Base); Borrar(Guarda); } catch (Exception ex) { Console.WriteLine("(no se pudo borrar: " + ex.Message + ")"); }
        }
        Console.WriteLine(fallos == 0 ? "OK " + pasados : fallos + " FALLOS de " + (pasados + fallos));
        return fallos == 0 ? 0 : 1;
    }

    static void Correr()
    {
        byte[] v, nueva;

        // ---------------------------------------------------------- G
        Preparar(Guarda);
        Contiene("G1 53 sin aprobar se niega", "SIN APROBAR", Script(Guarda, "53_autorizacion_central.sql", null));
        Contiene("G2 54 sin 53 se niega", "sql/53 no esta aplicada", Script(Guarda, "54_incidentes_autorizacion_central.sql", "54"));
        Contiene("G3 53R sin aprobar se niega", "SIN APROBAR", Script(Guarda, "53_autorizacion_central_rollback.sql", null));
        Exec(Guarda, "INSERT dbo.UsuariosAdmin (Usuario, Acceso) VALUES (N'SORIANA\\t_tab' + NCHAR(9), N'ADM');");
        Contiene("G4 blancos raros en Usuario se niega", "tabuladores", Script(Guarda, "53_autorizacion_central.sql", "53"));
        Exec(Guarda, "DELETE dbo.UsuariosAdmin WHERE Usuario LIKE N'%' + NCHAR(9); " +
                     "EXEC (N'CREATE TRIGGER dbo.tr_UA ON dbo.UsuariosAdmin AFTER INSERT AS SET NOCOUNT ON;');");
        Contiene("G5 trigger en UsuariosAdmin se niega", "triggers", Script(Guarda, "53_autorizacion_central.sql", "53"));
        Exec(Guarda, "DROP TRIGGER dbo.tr_UA; ALTER TABLE dbo.UsuariosAdmin ADD Extra int NOT NULL CONSTRAINT DF_X DEFAULT (0); " +
                     "ALTER TABLE dbo.UsuariosAdmin DROP CONSTRAINT DF_X;");
        Contiene("G6 columna obligatoria sin valor se niega", "columnas obligatorias", Script(Guarda, "53_autorizacion_central.sql", "53"));
        Check("G7 nada se creo en adm", "0", ScalarEn(Guarda, "SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'adm')"));
        Contiene("G9 55 sin 53 se niega", "sql/53 no esta aplicada", Script(Guarda, "55_rol_gestor_iniciativas.sql", "55"));
        Check("G8 Acceso sigue NOT NULL", "0", ScalarEn(Guarda, "SELECT COLUMNPROPERTY(OBJECT_ID(N'dbo.UsuariosAdmin'), N'Acceso', N'AllowsNull')"));

        // ---------------------------------------------------------- F / S
        Preparar(Base);
        Check("F1 53 aplica", "sin error", Script(Base, "53_autorizacion_central.sql", null));
        Check("F2 Acceso acepta NULL", "1", Uno("SELECT COLUMNPROPERTY(OBJECT_ID(N'dbo.UsuariosAdmin'), N'Acceso', N'AllowsNull')"));
        Check("F3 CHECK y DEFAULT de Acceso intactos", "2", Uno("SELECT COUNT(*) FROM sys.objects WHERE name IN (N'CK_UsuariosAdmin_Acceso', N'DF_UsuariosAdmin_Acceso')"));
        Contiene("F4 reaplicar se niega", "ya existen", Script(Base, "53_autorizacion_central.sql", null));
        Check("F6 55 aplica (INITIATIVE_HANDLER -> GESTOR)", "sin error", Script(Base, "55_rol_gestor_iniciativas.sql", null));
        Contiene("F7 55 dos veces se niega", "No se toca nada", Script(Base, "55_rol_gestor_iniciativas.sql", null));
        Check("F8 no queda codigo en ingles", "0", Uno("SELECT COUNT(*) FROM adm.RolModulo WHERE Codigo = 'INITIATIVE_HANDLER'"));
        Check("F5 la fila de prueba no quedo", "0", Uno("SELECT COUNT(*) FROM dbo.UsuariosAdmin WHERE Usuario LIKE N'SQL53%'"));

        foreach (var c in new[] { Adm, Adm2, Mod, Mixto, @"SORIANA\T_DUP", Nadie })
        {
            var rol = RolIniciativas(c);
            var a = Sitio(c);
            Check("S " + c + " nunca ADM global por la siembra", false, a.EsAdmGlobal);
            Check("S " + c + " INICIATIVAS.ADMIN = (RolAdmin " + rol + " == ADM)", rol == RolAdmin.Adm, a.Tiene("INICIATIVAS", "ADMIN"));
            Check("S " + c + " INICIATIVAS.GESTOR = (RolAdmin " + rol + " == MOD)", rol == RolAdmin.Mod, a.Tiene("INICIATIVAS", "GESTOR"));
            Check("S " + c + " lo derivado del modelo = lo que hoy da Acceso", rol, Derivado(c));
            Check("S " + c + " ni Incidentes ni GLPI", "False|False", a.Entra("INCIDENTES") + "|" + a.Entra("GLPI"));
        }
        // RolAdmin daria ADM a "sindominio", pero IIS siempre entrega DOMINIO\cuenta:
        // esa fila nunca coincide con nadie. 53 la omite y la cuenta.
        Check("S cuenta sin dominio: omitida, no sembrada", false, Sitio("sindominio").Entra("INICIATIVAS"));
        Check("S ningun ADM global sembrado", "0", Uno("SELECT COUNT(*) FROM adm.UsuarioRolGlobal"));
        Check("S Acceso no cambio con la siembra", "0", Uno("SELECT COUNT(*) FROM dbo.UsuariosAdmin WHERE Acceso IS NULL"));
        Check("S un evento MIGRACION por cuenta sembrada", "5", Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento WHERE Evento = 'MIGRACION'"));
        // Promocion aparte y explicita: el DBA hace ADM global a una cuenta.
        Check("S promocion: Inicializar hace ADM global a Adm", "ok", Inicializar(Adm, Adm));
        Check("S Adm sigue ADM en Iniciativas", RolAdmin.Adm, RolIniciativas(Adm));
        Check("S Adm2 sigue solo ADMIN de Iniciativas", "False|True", Sitio(Adm2).EsAdmGlobal + "|" + Sitio(Adm2).Administra("INICIATIVAS"));

        // ---------------------------------------------------------- T
        Check("T1 subir Acceso a mano (MOD -> ADM) = 51716", "51716", Sql("UPDATE dbo.UsuariosAdmin SET Acceso = N'ADM' WHERE Usuario = N'SORIANA\\t_mod'"));
        Check("T2 tampoco como la cuenta del sitio", "51716", ComoSitio("UPDATE dbo.UsuariosAdmin SET Acceso = N'ADM' WHERE Usuario = N'SORIANA\\t_mod'"));
        Check("T3 Mod sigue MOD", RolAdmin.Mod, RolIniciativas(Mod));
        Check("T4 borrar a mano la fila de un MOD = 51716", "51716", Sql("DELETE dbo.UsuariosAdmin WHERE Usuario = N'SORIANA\\t_mod'"));
        Check("T5 alta a mano con MOD = 51716", "51716", Sql("INSERT dbo.UsuariosAdmin (Usuario, Acceso) VALUES (N'SORIANA\\T_MANO', N'MOD')"));
        Check("T6 alta a mano sin Acceso pasa (no da nada)", "ok", Sql("INSERT dbo.UsuariosAdmin (Usuario, Acceso) VALUES (N'SORIANA\\T_MANO', NULL); DELETE dbo.UsuariosAdmin WHERE Usuario = N'SORIANA\\T_MANO'"));
        Check("T7 cambiar nombre y correo pasa", "ok", Sql("UPDATE dbo.UsuariosAdmin SET NombreSolicitante = N'Moderador', CorreoUsuario = N't_mod@soriana.com' WHERE Usuario = N'SORIANA\\t_mod'"));
        Check("T8 fila que no cambia el rol efectivo pasa (Mixto ADM -> MOD)", "ok", Sql("UPDATE dbo.UsuariosAdmin SET Acceso = N'MOD' WHERE Usuario = N'SORIANA\\t_mix'"));
        Check("T9 cuenta sin forma valida: subirla = 51716", "51716", Sql("UPDATE dbo.UsuariosAdmin SET Acceso = N'MOD' WHERE Usuario = N'sindominio'"));
        Check("T10 quitar ADM a mano = 51716", "51716", Sql("UPDATE dbo.UsuariosAdmin SET Acceso = N'MOD' WHERE Usuario = N'SORIANA\\t_adm'"));

        // ---------------------------------------------------------- P
        Check("P1 el sitio no inserta en adm.UsuarioRolGlobal", "229", ComoSitio("INSERT adm.UsuarioRolGlobal (Usuario, Rol, Activo, Motivo, AltaPor) VALUES (N'SORIANA\\X', 'ADM', 1, N'm', N'a');"));
        Check("P2 el sitio no cambia adm.UsuarioModuloRol", "229", ComoSitio("UPDATE adm.UsuarioModuloRol SET Activo = 1;"));
        Check("P3 el sitio no borra la bitacora", "229", ComoSitio("DELETE adm.UsuarioModuloRolEvento;"));
        Check("P4 el sitio no llama Inicializar", "229", ComoSitio("EXEC adm.usp_Autorizacion_Inicializar @Usuario = N'SORIANA\\X', @Motivo = N'm';"));
        Check("P5 el sitio no llama SincronizarAcceso", "229", ComoSitio("EXEC adm.usp_Autorizacion_SincronizarAcceso @Cuenta = N'SORIANA\\X';"));
        Check("P6 el sitio no da de alta modulos", "229", ComoSitio("INSERT adm.Modulo (Codigo, Nombre, CreadoPor) VALUES ('X', N'x', N'a');"));

        // ---------------------------------------------------------- A
        Check("A1 cuenta nueva: directorio + rol en una llamada", "ok",
              Asignar(Adm, "  soriana\\t_nuevo ", "Nuevo Usuario", "t_nuevo@soriana.com", "alta", new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }, null, out nueva));
        Check("A2 directorio: una fila, cuenta normalizada, Acceso NULL", "1|SORIANA\\T_NUEVO|NULL|Nuevo Usuario",
              Uno("SELECT CONVERT(nvarchar(10), COUNT(*)) + N'|' + MIN(Usuario) + N'|' + CASE WHEN MIN(Acceso) IS NULL THEN N'NULL' ELSE MIN(Acceso) END + N'|' + MIN(NombreSolicitante) FROM dbo.UsuariosAdmin WHERE UPPER(Usuario) = N'SORIANA\\T_NUEVO'"));
        Check("A3 entra a INCIDENTES", true, Sitio(Nuevo).Entra("INCIDENTES"));
        Check("A4 no entra a GLPI", false, Sitio(Nuevo).Entra("GLPI"));
        Check("A5 la fila del directorio no da Iniciativas", RolAdmin.Viewer, RolIniciativas(Nuevo));
        Check("A6 version vieja = 51707", "51707", Asignar(Adm, Nuevo, new[] { "INCIDENTES" }, new[] { "INCIDENTES.COORDINADOR" }, null));
        Check("A7 sin cambios = 51708", "51708", Asignar(Adm, Nuevo, new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }, nueva));
        Check("A8 dos roles de nivel en un modulo = 51713", "51713", Asignar(Adm, Nuevo, new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR", "INCIDENTES.ADMIN" }, nueva));
        Check("A9 rol de un modulo no indicado = 51705", "51705", Asignar(Adm, Nuevo, new[] { "INCIDENTES" }, new[] { "GLPI.OPERADOR" }, nueva));
        Check("A10 rol inexistente = 51705", "51705", Asignar(Adm, Nuevo, new[] { "INCIDENTES" }, new[] { "INCIDENTES.JEFE" }, nueva));
        Check("A11 modulo inexistente = 51704", "51704", Asignar(Adm, Nuevo, new[] { "NOEXISTE" }, new string[0], null));
        Check("A12 sin modulos = 51715", "51715", Asignar(Adm, Nuevo, new string[0], new string[0], null));
        foreach (var mala in new[] { "sindominio", @"A\B\C", @"a b\c", @"\x", @"x\", "a@b\\c", "" })
            Check("A13 cuenta invalida '" + mala + "' = 51702", "51702", Asignar(Adm, mala, new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }, null));
        Check("A14 sin motivo = 51703", "51703", Asignar(Adm, Otro, null, null, "  ", new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }, null, out nueva));
        Check("A15 cuenta que no cabe en UsuariosAdmin.Usuario (50) = 51702", "51702",
              Asignar(Adm, "SORIANA\\" + new string('X', 60), new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }, null));
        Check("A16 nada quedo a medias: Otro no esta en el directorio", "0", Uno("SELECT COUNT(*) FROM dbo.UsuariosAdmin WHERE UPPER(Usuario) = N'SORIANA\\T_OTRO'"));

        // Multi-modulo y multi-rol en una llamada.
        v = VersionDe(Adm, Nuevo, "INCIDENTES");
        Check("A17 multi-modulo: INCIDENTES.COORDINADOR + VER_RESTRINGIDOS + GLPI.OPERADOR", "ok",
              Asignar(Adm, Nuevo, new[] { "INCIDENTES", "GLPI" }, new[] { "INCIDENTES.COORDINADOR", "INCIDENTES.VER_RESTRINGIDOS", "GLPI.OPERADOR" }, v));
        var an = Sitio(Nuevo);
        Check("A18 entra a ambos", "True|True", an.Entra("INCIDENTES") + "|" + an.Entra("GLPI"));
        Check("A19 rol de Incidentes COORDINADOR con restringidos", "COORDINADOR/1", Inc(Nuevo));
        Check("A20 LECTOR quedo inactivo (no se borra)", "False", Uno("SELECT a.Activo FROM adm.UsuarioModuloRol a JOIN adm.RolModulo r ON r.IdRolModulo = a.IdRolModulo WHERE a.Usuario = N'SORIANA\\T_NUEVO' AND r.Codigo = 'LECTOR'"));

        // Solo el permiso, sin rol de nivel: no abre el modulo.
        Check("A21 alta solo con VER_RESTRINGIDOS", "ok", Asignar(Adm, Otro, null, "t_otro@soriana.com", "alta", new[] { "INCIDENTES" }, new[] { "INCIDENTES.VER_RESTRINGIDOS" }, null, out nueva));
        Check("A22 un permiso suelto no entra", false, Sitio(Otro).Entra("INCIDENTES"));
        Check("A23 ni da rol de Incidentes", "-/0", Inc(Otro));

        // Inactivos: asignacion, rol del catalogo, modulo.
        v = VersionDe(Adm, Otro, "INCIDENTES");
        Check("A24 quitar todo (baja)", "ok", Asignar(Adm, Otro, new[] { "INCIDENTES" }, new string[0], v));
        Check("A25 asignacion inactiva no cuenta", "0", Uno("SELECT COUNT(*) FROM adm.tvf_Autorizacion_Vigente(N'SORIANA\\T_OTRO')"));
        Exec(Base, "UPDATE adm.RolModulo SET Activo = 0 WHERE Codigo = 'OPERADOR';");
        Check("A26 rol de catalogo inactivo: no entra a GLPI", false, Sitio(Nuevo).Entra("GLPI"));
        v = VersionDe(Adm, Nuevo, "GLPI");
        Check("A27 rol de catalogo inactivo no se asigna", "51705", Asignar(Adm, Mod, new[] { "GLPI" }, new[] { "GLPI.OPERADOR" }, null));
        Exec(Base, "UPDATE adm.RolModulo SET Activo = 1 WHERE Codigo = 'OPERADOR'; UPDATE adm.Modulo SET Activo = 0 WHERE Codigo = 'GLPI';");
        Check("A28 modulo inactivo: ni el ADM global entra", "False|False", Sitio(Adm).Entra("GLPI") + "|" + Sitio(Nuevo).Entra("GLPI"));
        Check("A29 modulo inactivo no se asigna", "51704", Asignar(Adm, Mod, new[] { "GLPI" }, new[] { "GLPI.OPERADOR" }, null));
        Exec(Base, "UPDATE adm.Modulo SET Activo = 1 WHERE Codigo = 'GLPI';");

        // Modulo nuevo solo por catalogo.
        Exec(Base, "INSERT adm.Modulo (Codigo, Nombre, Orden, CreadoPor) VALUES ('REPORTES', N'Reportes', 90, N'prueba'); " +
                   "INSERT adm.RolModulo (IdModulo, Codigo, Nombre, Nivel, CreadoPor) SELECT IdModulo, 'LECTOR', N'Lector', 1, N'prueba' FROM adm.Modulo WHERE Codigo = 'REPORTES';");
        Check("A30 modulo nuevo: el ADM global entra sin asignacion", true, Sitio(Adm).Entra("REPORTES"));
        Check("A31 modulo nuevo: un gestor de Iniciativas no", false, Sitio(Mod).Entra("REPORTES"));
        Check("A31b modulo nuevo: un ADMIN de Iniciativas no", false, Sitio(Adm2).Entra("REPORTES"));
        Check("A31c modulo nuevo: el ADM global con rol ADMIN implicito", true, Sitio(Adm).Administra("REPORTES"));
        Check("A32 modulo nuevo: un usuario con otros modulos no", false, Sitio(Nuevo).Entra("REPORTES"));
        Check("A33 modulo nuevo se asigna como cualquiera", "ok", Asignar(Adm, Mod, new[] { "REPORTES" }, new[] { "REPORTES.LECTOR" }, null));
        Check("A34 y entonces entra", true, Sitio(Mod).Entra("REPORTES"));

        // Puente con Acceso.
        Check("A35 dar ADM global a Nuevo", "ok", Global(Adm, Nuevo, true, null));
        Check("A36 Acceso de Nuevo = ADM (RolAdmin ADM)", RolAdmin.Adm, RolIniciativas(Nuevo));
        Check("A37 quitar ADM global", "ok", Global(Adm, Nuevo, false, VersionGlobalDe(Nuevo)));
        Check("A38 Acceso vuelve a NULL (VIEWER)", RolAdmin.Viewer, RolIniciativas(Nuevo));
        v = VersionDe(Adm, Nuevo, "INICIATIVAS");
        Check("A39 dar INICIATIVAS.GESTOR", "ok", Asignar(Adm, Nuevo, new[] { "INICIATIVAS" }, new[] { "INICIATIVAS.GESTOR" }, v));
        Check("A40 Acceso = MOD", RolAdmin.Mod, RolIniciativas(Nuevo));
        Check("A41 ADM global gana sobre MOD en Acceso", "ok", Global(Adm, Nuevo, true, VersionGlobalDe(Nuevo)));
        Check("A42 Acceso = ADM", RolAdmin.Adm, RolIniciativas(Nuevo));
        Check("A43 quitar ADM deja MOD", "ok", Global(Adm, Nuevo, false, VersionGlobalDe(Nuevo)));
        Check("A44 Acceso = MOD", RolAdmin.Mod, RolIniciativas(Nuevo));
        v = VersionDe(Adm, Nuevo, "INICIATIVAS");
        Check("A44b dar INICIATIVAS.ADMIN", "ok", Asignar(Adm, Nuevo, new[] { "INICIATIVAS" }, new[] { "INICIATIVAS.ADMIN" }, v));
        Check("A44c Acceso = ADM sin ser ADM global", RolAdmin.Adm + "|False|False", RolIniciativas(Nuevo) + "|" + Sitio(Nuevo).EsAdmGlobal + "|" + Sitio(Nuevo).Entra("REPORTES"));
        v = VersionDe(Adm, Nuevo, "INICIATIVAS");
        Check("A44d regresar a GESTOR: Acceso = MOD", "ok|" + RolAdmin.Mod,
              Asignar(Adm, Nuevo, new[] { "INICIATIVAS" }, new[] { "INICIATIVAS.GESTOR" }, v) + "|" + RolIniciativas(Nuevo));
        v = VersionDe(Adm, Mixto, "INICIATIVAS");
        Check("A45 quitar el rol a la cuenta con dos filas", "ok", Asignar(Adm, Mixto, new[] { "INICIATIVAS" }, new string[0], v));
        Check("A46 sus dos filas quedan sin acceso (VIEWER), no se borran", RolAdmin.Viewer + "|2", RolIniciativas(Mixto) + "|" + Uno("SELECT COUNT(*) FROM dbo.UsuariosAdmin WHERE Usuario = N'SORIANA\\t_mix'"));
        Check("A47 ADM global sin directorio = 51706", "51706", Global(Adm, @"SORIANA\T_SINDIR", true, null));
        Check("A48 version global vieja = 51707", "51707", Global(Adm, Nuevo, true, null));

        // ---------------------------------------------------------- D
        Check("D1 IncAdmin queda ADMIN de Incidentes (administrador de modulo)", "ok",
              Asignar(Adm, IncAdmin, "Admin Incidentes", "t_incadm@soriana.com", "alta", new[] { "INCIDENTES" }, new[] { "INCIDENTES.ADMIN" }, null, out nueva));
        Check("D2 administra INCIDENTES, no GLPI", "True|False", Sitio(IncAdmin).Administra("INCIDENTES") + "|" + Sitio(IncAdmin).Administra("GLPI"));
        Check("D3 asigna en su modulo", "ok", Asignar(IncAdmin, Otro, new[] { "INCIDENTES" }, new[] { "INCIDENTES.RESPONDEDOR" }, VersionDe(Adm, Otro, "INCIDENTES")));
        Check("D4 no asigna en otro modulo", "51701", Asignar(IncAdmin, Otro, new[] { "GLPI" }, new[] { "GLPI.OPERADOR" }, null));
        Check("D5 no mezcla su modulo con otro", "51701", Asignar(IncAdmin, Otro, new[] { "INCIDENTES", "GLPI" }, new[] { "INCIDENTES.LECTOR" }, VersionDe(Adm, Otro, "INCIDENTES")));
        Check("D6 no da ni quita ADM global", "51701", Global(IncAdmin, Otro, true, null));
        Check("D7 no cambia su propia cuenta", "51710", Asignar(IncAdmin, IncAdmin, new[] { "INCIDENTES" }, new[] { "INCIDENTES.ADMIN", "INCIDENTES.VER_RESTRINGIDOS" }, VersionDe(Adm, IncAdmin, "INCIDENTES")));
        Check("D8 el ADM global tampoco", "51710", Global(Adm, Adm, false, VersionGlobalDe(Adm)));
        Check("D9 no lista todo", "51701", Listar(IncAdmin, null));
        Check("D10 no lista GLPI", "51701", Listar(IncAdmin, "GLPI"));
        Check("D11 lista su modulo", "ok", Listar(IncAdmin, "INCIDENTES"));
        Check("D12 y solo cuentas de su modulo", "0", Resultado.Tables[1].Select("Modulo <> 'INCIDENTES'").Length);
        Check("D13 no edita el directorio de una cuenta existente", "Moderador",
              AsignarYNombre(IncAdmin, Mod, "Nombre Cambiado"));
        Check("D14 un LECTOR no administra", "51701", Asignar(Otro, Nadie, new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }, null));
        Check("D15 sin rol, tampoco", "51701", Listar(Nadie, "INCIDENTES"));
        // ADMIN de Iniciativas (Adm2, sembrado de Acceso = ADM): solo Iniciativas.
        Check("D16 ADMIN de Iniciativas no entra a Incidentes ni GLPI", "False|False", Sitio(Adm2).Entra("INCIDENTES") + "|" + Sitio(Adm2).Entra("GLPI"));
        Check("D17 asigna gestores en Iniciativas", "ok", Asignar(Adm2, Otro, new[] { "INICIATIVAS" }, new[] { "INICIATIVAS.GESTOR" }, null));
        Check("D18 y el gestor queda MOD en Acceso", RolAdmin.Mod, RolIniciativas(Otro));
        Check("D19 no asigna en Incidentes", "51701", Asignar(Adm2, Otro, new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }, VersionDe(Adm, Otro, "INCIDENTES")));
        Check("D20 no da ADM global", "51701", Global(Adm2, Otro, true, null));
        Check("D21 no se da ADM global a si mismo", "51701", Global(Adm2, Adm2, true, null));
        Check("D22 no cambia su propia cuenta", "51710", Asignar(Adm2, Adm2, new[] { "INICIATIVAS" }, new[] { "INICIATIVAS.GESTOR" }, VersionDe(Adm, Adm2, "INICIATIVAS")));
        Check("D23 un gestor no administra Iniciativas", "51701", Asignar(Mod, Nadie, new[] { "INICIATIVAS" }, new[] { "INICIATIVAS.GESTOR" }, null));

        // ---------------------------------------------------------- I
        Check("I1 con ADM global activo = 51711", "51711", Inicializar(Nadie, Nadie));
        Exec(Base, "UPDATE adm.UsuarioRolGlobal SET Activo = 0;");
        Check("I2 sin bandera = 51712", "51712", Inicializar(Nadie, null));
        Check("I3 bandera de otra cuenta = 51712", "51712", Inicializar(Nadie, Adm));
        Check("I4 bandera con espacios de mas = 51712", "51712", Inicializar(Nadie, " " + Nadie));
        Check("I5 db_owner + bandera + ninguno activo", "ok", Inicializar(Nadie, Nadie));
        Check("I6 queda ADM global", true, Sitio(Nadie).EsAdmGlobal);
        Check("I7 entro al directorio (Acceso ADM)", RolAdmin.Adm, RolIniciativas(Nadie));
        Check("I8 la bandera se consume: repetir en la misma sesion sin declararla = 51712", "51712", InicializarDosVeces(Nadie));
        Exec(Base, @"UPDATE adm.UsuarioRolGlobal SET Activo = 1 WHERE Usuario <> N'SORIANA\T_NUEVO';");

        // ---------------------------------------------------------- B
        Check("B1 Historial del ADM global", "ok", Historial(Adm, Nuevo, null));
        Check("B2 cada cambio de Nuevo dejo evento", true, Resultado.Tables[0].Rows.Count >= 10);
        Check("B3 evento con actor, motivo y valores", "1",
              Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento WHERE Usuario = N'SORIANA\\T_NUEVO' AND Ambito = 'GLOBAL' AND Evento = 'ALTA' AND Actor = N'SORIANA\\T_ADM' AND ValorNuevo = N'activo'"));
        Check("B4 alta en directorio registrada", "1", Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento WHERE Usuario = N'SORIANA\\T_NUEVO' AND Ambito = 'DIRECTORIO'"));
        Check("B5 administrador de modulo ve historial de su modulo", "ok", Historial(IncAdmin, Otro, "INCIDENTES"));
        Check("B6 y no el de otro ni el completo", "51701|51701", Historial(IncAdmin, Otro, "GLPI") + "|" + Historial(IncAdmin, Otro, null));
        Check("B7 un intento rechazado no deja evento", Eventos(Otro), EventosTras(delegate { Asignar(IncAdmin, Otro, new[] { "GLPI" }, new[] { "GLPI.OPERADOR" }, null); }, Otro));

        // ---------------------------------------------------------- M (sql/54)
        Check("M0 sql/51", "sin error", Script(Base, "51_incidentes.sql", null));
        Check("M0 sql/51P", "sin error", Script(Base, "51_incidentes_permisos.sql", null));
        Contiene("M1 54 se niega con asignaciones previas de INCIDENTES", "ya hay", Script(Base, "54_incidentes_autorizacion_central.sql", null));
        // 54 parte de cero en INCIDENTES: lo de arriba se mueve a inc.UsuarioRol, como estaria en QA.
        Exec(Base, "DELETE a FROM adm.UsuarioModuloRol a JOIN adm.RolModulo r ON r.IdRolModulo = a.IdRolModulo JOIN adm.Modulo m ON m.IdModulo = r.IdModulo WHERE m.Codigo = 'INCIDENTES';");
        using (var cn = Abrir(Base))
        {
            Exec(cn, "EXEC sys.sp_set_session_context N'inc_inicializar_admin', N'" + IncAdmin + "'; " +
                     "EXEC inc.usp_UsuarioRol_Inicializar @Usuario = N'" + IncAdmin + "', @Nombre = N'Admin Inc', @Motivo = N'prueba';");
            foreach (var x in new[] { new[] { Otro, "RESPONDEDOR", "0" }, new[] { Mod, "LECTOR", "1" }, new[] { @"SORIANA\T_SOLOINC", "COORDINADOR", "1" }, new[] { @"SORIANA\T_BAJA", "LECTOR", "1" } })
                Exec(cn, "DECLARE @i int, @v binary(8); EXEC inc.usp_UsuarioRol_Alta @Actor = N'" + IncAdmin + "', @Usuario = N'" + x[0] +
                         "', @Rol = '" + x[1] + "', @VeRestringidos = " + x[2] + ", @Nombre = N'Nombre inc', @Motivo = N'prueba', @IdUsuarioRol = @i OUTPUT, @Version = @v OUTPUT;");
            Exec(cn, "UPDATE inc.UsuarioRol SET Activo = 0 WHERE Usuario = N'SORIANA\\T_BAJA';");
        }
        var cuentas = new[] { Adm, Adm2, IncAdmin, Otro, Mod, @"SORIANA\T_SOLOINC", @"SORIANA\T_BAJA", Nuevo, Nadie, @"SORIANA\T_NINGUNA" };
        var antes = new Dictionary<string, string>();
        foreach (var c in cuentas) antes[c] = IncBase(c);
        var huellaInc = Uno("SELECT CHECKSUM_AGG(CHECKSUM(*)) FROM inc.UsuarioRol");
        var eventosInc = Uno("SELECT COUNT(*) FROM inc.UsuarioRolEvento");
        Exec(Base, "ALTER PROCEDURE inc.usp_UsuarioRol_Listar @Actor nvarchar(4000) AS SELECT 1;");
        Contiene("M2 definicion cambiada a mano: 54 se niega", "definiciones de inc", Script(Base, "54_incidentes_autorizacion_central.sql", null));
        Exec(Base, "DROP PROCEDURE inc.usp_UsuarioRol_Listar;");
        Lotes(Abrir(Base), ExtraerDe51("CREATE PROCEDURE inc.usp_UsuarioRol_Listar"));
        Check("M3 54 aplica", "sin error", Script(Base, "54_incidentes_autorizacion_central.sql", null));
        Check("M4 ADM global sin rol propio: ADMIN con restringidos", "ADMIN/1", IncBase(Adm));
        foreach (var c in cuentas)
        {
            var esperado = Sitio(c).EsAdmGlobal ? "ADMIN/1" : antes[c];
            if (esperado.StartsWith("-")) esperado = "-/0";
            Check("M5 " + c + " inc.tvf_Acceso = lo de antes (o ADMIN si es ADM global)", esperado, IncBase(c));
            Check("M6 " + c + " C# (AccesoModulo) = inc.tvf_Acceso", IncBase(c), Inc(c));
        }
        Check("M7 inc.UsuarioRol intacto", huellaInc, Uno("SELECT CHECKSUM_AGG(CHECKSUM(*)) FROM inc.UsuarioRol"));
        Check("M8 bitacora de inc copiada completa", eventosInc, Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento WHERE Origen LIKE N'inc.UsuarioRolEvento#%'"));
        Check("M9 cuenta solo de Incidentes entro al directorio sin Iniciativas", "1|" + RolAdmin.Viewer,
              Uno("SELECT COUNT(*) FROM dbo.UsuariosAdmin WHERE Usuario = N'SORIANA\\T_SOLOINC' AND Acceso IS NULL AND NombreSolicitante = N'Nombre inc'") + "|" + RolIniciativas(@"SORIANA\T_SOLOINC"));
        Check("M10 proc viejo de alta congelado = 51640", "51640", ComoSitio("DECLARE @i int, @v binary(8); EXEC inc.usp_UsuarioRol_Alta @Actor = N'SORIANA\\T_INCADM', @Usuario = N'SORIANA\\X', @Rol = 'LECTOR', @VeRestringidos = 0, @Nombre = NULL, @Motivo = N'm', @IdUsuarioRol = @i OUTPUT, @Version = @v OUTPUT;"));
        Check("M11 Inicializar viejo congelado = 51640", "51640", InicializarInc(Nadie));
        Check("M12 51P sigue valida (21 objetos en inc)", "21", Uno("SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U','P','IF')"));

        // Restringidos: COORDINADOR con permiso crea uno; quien no lo tiene no lo ve.
        var restringido = CrearIncidente(@"SORIANA\T_SOLOINC", true);
        Check("M13 con VER_RESTRINGIDOS ve el restringido", "ve", Visible(Mod, restringido));
        Check("M14 ADM global lo ve sin el permiso", "ve", Visible(Adm, restringido));
        Check("M14b ADMIN de Incidentes sin el permiso no lo ve", "no ve", Visible(IncAdmin, restringido));
        Check("M14c ADMIN de Iniciativas sin asignacion en Incidentes = 51601", "51601", Visible(Adm2, restringido));
        Check("M14d lista: ADM global ve el restringido", "1", RestringidosEnLista(Adm));
        Check("M14e lista: ADMIN de Incidentes no", "0", RestringidosEnLista(IncAdmin));
        Check("M14f lista: RESPONDEDOR no", "0", RestringidosEnLista(Otro));
        Check("M14g lista: ADMIN de Iniciativas = 51601", "51601", RestringidosEnLista(Adm2));
        Check("M15 RESPONDEDOR sin el permiso no lo ve", "no ve", Visible(Otro, restringido));
        Check("M16 sin rol = 51601", "51601", Visible(@"SORIANA\T_NINGUNA", restringido));
        Check("M17 rol inactivo = 51601", "51601", Visible(@"SORIANA\T_BAJA", restringido));

        // Pantalla de roles: proyeccion y guardar (IncidentesQueries / IncidentesAlmacen reales).
        var filas = IncidentesQueries.Roles(IncAdmin);
        var fm = Buscar(filas, Mod);
        Check("M18 proyeccion: Mod = LECTOR, restringidos, activo", "LECTOR|True|True", fm["Rol"] + "|" + fm["VeRestringidos"] + "|" + fm["Activo"]);
        var fb = Buscar(filas, @"SORIANA\T_BAJA");
        Check("M19 proyeccion: inactiva conserva su ultimo rol", "LECTOR|False|False", fb["Rol"] + "|" + fb["VeRestringidos"] + "|" + fb["Activo"]);
        var ver = IncidentesContrato.VersionDe((string)fm["Version"]);
        var vnueva = IncidentesAlmacen.RolGuardar(IncAdmin, Mod, "COORDINADOR", false, true, null, "ascenso", ver);
        Check("M20 guardar: COORDINADOR sin restringidos", "COORDINADOR/0", IncBase(Mod));
        Check("M21 guardar devuelve la version nueva", true, vnueva != null && vnueva != (string)fm["Version"]);
        Check("M22 guardar con version vieja = 51707", "51707", Atrapar(delegate { IncidentesAlmacen.RolGuardar(IncAdmin, Mod, "LECTOR", false, true, null, "x", ver); }));
        Check("M23 alta por la pantalla", "ok", Atrapar(delegate { IncidentesAlmacen.RolGuardar(IncAdmin, @"SORIANA\T_PANTALLA", "LECTOR", true, true, "Desde Pantalla", "alta", null); }));
        Check("M24 la alta entra con su rol", "LECTOR/1", IncBase(@"SORIANA\T_PANTALLA"));
        Check("M25 desactivar por la pantalla", "ok", Atrapar(delegate
        {
            IncidentesAlmacen.RolGuardar(IncAdmin, @"SORIANA\T_PANTALLA", "LECTOR", true, false, null, "baja",
                IncidentesContrato.VersionDe((string)Buscar(IncidentesQueries.Roles(IncAdmin), @"SORIANA\T_PANTALLA")["Version"]));
        }));
        Check("M26 desactivada no entra", "-/0", IncBase(@"SORIANA\T_PANTALLA"));

        // sql/56: fuera inc.UsuarioRol, su bitacora y los procs congelados.
        // QA tiene objetos de inc que no son de sql/51 (p. ej. sql/52): la postcondicion no puede exigir un total fijo.
        Exec(Base, "EXEC (N'CREATE PROCEDURE inc.usp_Ajeno AS SELECT 1');");
        Check("M27 56 aplica", "sin error", Script(Base, "56_incidentes_quitar_roles_viejos.sql", null));
        Check("M28 sin roles viejos en inc (15 + el ajeno)", "0|16",
              Uno("SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND name LIKE N'%UsuarioRol%'") + "|" +
              Uno("SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U','P','IF')"));
        Check("M29 el detalle sigue: ADM global ve el restringido", "ve", Visible(Adm, restringido));
        Check("M30 y el ADMIN del modulo no", "no ve", Visible(IncAdmin, restringido));
        Check("M31 la lista sigue", "1", RestringidosEnLista(Adm));
        Check("M32 la pantalla de roles sigue", true, IncidentesQueries.Roles(IncAdmin).Count > 0);
        Contiene("M33 56 dos veces se niega", "No se toca nada", Script(Base, "56_incidentes_quitar_roles_viejos.sql", null));

        // ---------------------------------------------------------- X
        Contiene("X1 53R se niega mientras 54 este aplicada", "54R", Script(Base, "53_autorizacion_central_rollback.sql", null));
        Contiene("X1b 54R se niega con 56 aplicada", "No se toca nada", Script(Base, "54_incidentes_autorizacion_central_rollback.sql", null));
        Check("X1c 56R", "sin error", Script(Base, "56_incidentes_quitar_roles_viejos_rollback.sql", null));
        Check("X1d tablas vacias de vuelta (21 + el ajeno)", "0|22", Uno("SELECT COUNT(*) FROM inc.UsuarioRol") + "|" +
              Uno("SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U','P','IF')"));
        Contiene("X1e 56R dos veces se niega", "No se toca nada", Script(Base, "56_incidentes_quitar_roles_viejos_rollback.sql", null));
        Exec(Base, "DROP PROCEDURE inc.usp_Ajeno;");
        Check("X2 54R", "sin error", Script(Base, "54_incidentes_autorizacion_central_rollback.sql", null));
        Check("X3 el cambio hecho con 54 quedo en inc.UsuarioRol", "COORDINADOR/0", IncBase(Mod));
        Check("X4 la cuenta dada de alta con 54 quedo (inactiva)", "LECTOR|0", Uno("SELECT Rol + '|' + CONVERT(varchar(1), Activo) FROM inc.UsuarioRol WHERE Usuario = N'SORIANA\\T_PANTALLA'"));
        Check("X5 ADM global sin rol propio deja de entrar a Incidentes", "-/0", IncBase(Adm));
        Check("X6 el ADMIN del modulo sigue", "ADMIN/0", IncBase(IncAdmin));
        Check("X7 sin asignaciones centrales de INCIDENTES", "0", Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRol a JOIN adm.RolModulo r ON r.IdRolModulo = a.IdRolModulo JOIN adm.Modulo m ON m.IdModulo = r.IdModulo WHERE m.Codigo = 'INCIDENTES'"));
        Check("X8 procs viejos vivos otra vez", "ok", ComoSitio("EXEC inc.usp_UsuarioRol_Listar @Actor = N'SORIANA\\T_INCADM';"));
        Contiene("X9 54R dos veces se niega", "no son las de sql/54", Script(Base, "54_incidentes_autorizacion_central_rollback.sql", null));
        var eventosAntes = Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento WHERE Origen LIKE N'inc.UsuarioRolEvento#%'");
        Check("X10 54 se reaplica", "sin error", Script(Base, "54_incidentes_autorizacion_central.sql", null));
        Check("X11 sin duplicar la bitacora copiada", true,
              int.Parse(Uno("SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento WHERE Origen LIKE N'inc.UsuarioRolEvento#%'")) ==
              int.Parse(eventosAntes) + int.Parse(Uno("SELECT COUNT(*) FROM inc.UsuarioRolEvento WHERE Detalle LIKE N'Rollback 54%'")));
        Check("X12 54R otra vez", "sin error", Script(Base, "54_incidentes_autorizacion_central_rollback.sql", null));
        Contiene("X13 53R sin confirmar la bitacora se niega", "rollback53_bitacora", Script(Base, "53_autorizacion_central_rollback.sql", null));
        Contiene("X14 53R sin confirmar las filas sin Acceso se niega", "rollback53_sin_acceso",
                 Script(Base, "53_autorizacion_central_rollback.sql", null, "EXEC sys.sp_set_session_context N'rollback53_bitacora', N'DESCARTAR';"));
        var admAntes = Uno("SELECT COUNT(*) FROM dbo.UsuariosAdmin WHERE Acceso IS NOT NULL");
        Check("X15 53R con ambas confirmaciones", "sin error", Script(Base, "53_autorizacion_central_rollback.sql", null,
              "EXEC sys.sp_set_session_context N'rollback53_bitacora', N'DESCARTAR'; EXEC sys.sp_set_session_context N'rollback53_sin_acceso', N'BORRAR';"));
        Check("X16 Acceso NOT NULL otra vez", "0", Uno("SELECT COLUMNPROPERTY(OBJECT_ID(N'dbo.UsuariosAdmin'), N'Acceso', N'AllowsNull')"));
        Check("X17 las filas con ADM/MOD intactas", admAntes, Uno("SELECT COUNT(*) FROM dbo.UsuariosAdmin"));
        Check("X18 nada de 53 en adm", "0", Uno("SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'adm') AND (name LIKE N'%Autorizacion%' OR name IN (N'Modulo', N'RolModulo', N'UsuarioRolGlobal', N'UsuarioModuloRol', N'UsuarioModuloRolEvento'))"));
        Check("X19 Iniciativas tras el rollback: Nuevo sigue MOD", RolAdmin.Mod, RolIniciativas(Nuevo));
        Check("X20 Incidentes tras el rollback lee inc.UsuarioRol", "COORDINADOR/0", IncBase(Mod));
        Check("X21 53 se reaplica", "sin error", Script(Base, "53_autorizacion_central.sql", null));
        Check("X22 55 sobre 53 recien aplicada", "sin error", Script(Base, "55_rol_gestor_iniciativas.sql", null));
        Check("X23 55R", "sin error", Script(Base, "55_rol_gestor_iniciativas_rollback.sql", null));
        Check("X24 con 55R el gestor sigue MOD", RolAdmin.Mod + "|" + RolAdmin.Mod, RolIniciativas(Nuevo) + "|" + Derivado(Nuevo));
        Check("X25 55 otra vez", "sin error", Script(Base, "55_rol_gestor_iniciativas.sql", null));
        Check("X26 sigue MOD", RolAdmin.Mod, Derivado(Nuevo));
    }

    // ------------------------------------------------------------ apoyo
    static string ScalarEn(string db, string sql)
    {
        using (var cn = Abrir(db)) using (var c = new SqlCommand(sql, cn))
        {
            var v = c.ExecuteScalar();
            return v == null || v == DBNull.Value ? "NULL" : Convert.ToString(v, CultureInfo.InvariantCulture);
        }
    }
    static string AsignarYNombre(string actor, string usuario, string nombre)
    {
        byte[] n;
        Asignar(actor, usuario, nombre, null, "prueba", new[] { "INCIDENTES" }, new[] { "INCIDENTES.LECTOR" }, VersionDe(Adm, usuario, "INCIDENTES"), out n);
        return Uno("SELECT MIN(NombreSolicitante) FROM dbo.UsuariosAdmin WHERE UPPER(LTRIM(RTRIM(Usuario))) = N'" + usuario + "'");
    }
    static string EventosTras(Action a, string usuario) { a(); return Eventos(usuario); }
    // Como DBA (db_owner): la bandera se declara en la misma sesion.
    static string Inicializar(string usuario, string bandera)
    {
        try
        {
            using (var cn = Abrir(Base))
            {
                if (bandera != null) Exec(cn, "EXEC sys.sp_set_session_context N'adm_inicializar_global', N'" + bandera + "';");
                Exec(cn, "EXEC adm.usp_Autorizacion_Inicializar @Usuario = N'" + usuario + "', @Motivo = N'prueba';");
                return "ok";
            }
        }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    // Declara la bandera una vez y llama dos veces en la MISMA sesion (con
    // ningun ADM activo antes de cada llamada): la segunda debe fallar.
    static string InicializarDosVeces(string usuario)
    {
        using (var cn = Abrir(Base))
        {
            Exec(cn, "UPDATE adm.UsuarioRolGlobal SET Activo = 0; EXEC sys.sp_set_session_context N'adm_inicializar_global', N'" + usuario + "';");
            Exec(cn, "EXEC adm.usp_Autorizacion_Inicializar @Usuario = N'" + usuario + "', @Motivo = N'prueba';");
            Exec(cn, "UPDATE adm.UsuarioRolGlobal SET Activo = 0;");
            try { Exec(cn, "EXEC adm.usp_Autorizacion_Inicializar @Usuario = N'" + usuario + "', @Motivo = N'prueba';"); return "ok"; }
            catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
        }
    }
    static string InicializarInc(string usuario)
    {
        try
        {
            using (var cn = Abrir(Base))
            {
                Exec(cn, "EXEC sys.sp_set_session_context N'inc_inicializar_admin', N'" + usuario + "';");
                Exec(cn, "EXEC inc.usp_UsuarioRol_Inicializar @Usuario = N'" + usuario + "', @Nombre = NULL, @Motivo = N'prueba';");
                return "ok";
            }
        }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    static string Atrapar(Action a)
    {
        try { a(); return "ok"; }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }
    static Dictionary<string, object> Buscar(List<Dictionary<string, object>> filas, string usuario)
    {
        foreach (var f in filas) if ((string)f["Usuario"] == usuario) return f;
        throw new InvalidOperationException("sin fila para " + usuario);
    }
    static string ExtraerDe51(string inicio)
    {
        var lineas = File.ReadAllText(Path.Combine("sql", "51_incidentes.sql")).Replace("\r\n", "\n").Split('\n');
        var i = Array.FindIndex(lineas, l => l.StartsWith(inicio));
        var j = Array.FindIndex(lineas, i, l => l == "GO");
        return string.Join("\n", lineas, i, j - i);
    }
}
