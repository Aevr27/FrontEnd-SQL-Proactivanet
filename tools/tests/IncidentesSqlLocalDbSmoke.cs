// Prueba de INTEGRACION de sql/51_incidentes.sql (+ _permisos, _rollback)
// contra bases DESECHABLES de SQL Server LocalDB. Crea GestionAdminPrueba_Inc<n>
// (con la exencion de aprobacion de las bases de prueba) e IncGuarda<n> (sin
// ella, para la guarda), con el esquema adm y la cuenta del sitio como en la
// VM (db_datareader + db_datawriter). Borra ambas al final. Nunca toca la VM,
// QA ni Tickets_Proactivanet.
//
// Casos (prefijo del rotulo):
//   G  guarda y precondiciones (sin aprobar, sin adm, sin PROACTIVANETAD,
//      reaplicar, rollback/permisos antes de aplicar).
//   F  instalacion: objetos, DENY, catalogos, sin datos.
//   P  cuenta del sitio: procedimientos si; tablas, funcion e Inicializar no (229).
//   B  primer ADMIN: solo db_owner, bandera exacta y de un solo uso, solo
//      si no hay ADMIN activo, sin "ve restringidos".
//   R  roles: solo ADMIN, nadie se cambia a si mismo, rowversion, duplicados.
//   I  alta de incidente: rol, validacion, idempotencia, seguridad = restringido.
//   V  restringidos: lista, detalle, actualizar y asignar no los ven quienes
//      no deben (misma respuesta que "no existe").
//   U  RESPONDEDOR solo en lo suyo; LECTOR nunca escribe.
//   C  concurrencia: version vieja = 51607; sin cambios = 51608.
//   E  lista vacia: un renglon de resumen en ceros.
//   X  rollback: se niega con datos; con la bandera deja la base como antes.
//
// Compilar (C# 5) y correr con cwd = raiz del repo:
//   csc /nologo /out:IncidentesSqlLocalDbSmoke.exe /r:System.dll /r:System.Data.dll tools\tests\IncidentesSqlLocalDbSmoke.cs
using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.IO;
using System.Text.RegularExpressions;

public static class IncidentesSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    const string Admin1 = @"SORIANA\T_ADMIN1";
    const string Admin2 = @"SORIANA\T_ADMIN2";
    const string Coord = @"SORIANA\T_COORD";
    const string Coord2 = @"SORIANA\T_COORD2";
    const string Resp = @"SORIANA\T_RESP";
    const string Resp2 = @"SORIANA\T_RESP2";
    const string Lector = @"SORIANA\T_LECTOR";
    const string LectorSeg = @"SORIANA\T_LECTORSEG";
    const string Nadie = @"SORIANA\T_NADIE";

    static string Base;
    static int fallos = 0, pasados = 0;

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado); var o = Convert.ToString(obtenido);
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
    static SqlConnection ComoSitio()
    {
        var cn = Abrir(Base);
        Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD';");
        return cn;
    }
    static void Exec(SqlConnection cn, string sql) { using (var c = new SqlCommand(sql, cn) { CommandTimeout = 120 }) c.ExecuteNonQuery(); }
    static string Uno(string sql) { return Uno(Base, sql); }
    static string Uno(string db, string sql)
    {
        using (var cn = Abrir(db)) using (var c = new SqlCommand(sql, cn) { CommandTimeout = 120 })
        {
            var v = c.ExecuteScalar();
            return v == null || v == DBNull.Value ? "NULL" : Convert.ToString(v, System.Globalization.CultureInfo.InvariantCulture);
        }
    }
    static void Lotes(SqlConnection cn, string sql)
    {
        foreach (var lote in Regex.Split(sql, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
            if (lote.Trim().Length > 0) Exec(cn, lote);
    }
    // Primer error (numero:mensaje) o "sin error"; cierra lo que el script dejo abierto.
    static string Script(string db, string sql, string aprobar, string bandera)
    {
        using (var cn = Abrir(db))
        {
            if (aprobar != null) Exec(cn, "EXEC sys.sp_set_session_context N'aprobar_migracion', N'" + aprobar + "';");
            if (bandera != null) Exec(cn, "EXEC sys.sp_set_session_context N'rollback_51_perder_incidentes', N'" + bandera + "';");
            try { Lotes(cn, sql); return "sin error"; }
            catch (SqlException ex) { return ex.Number + ":" + ex.Message; }
            finally { Exec(cn, "SET NOEXEC OFF; IF @@TRANCOUNT > 0 ROLLBACK;"); }
        }
    }
    static string Leer(params string[] ruta) { return File.ReadAllText(Path.Combine(ruta)); }
    static void Crear(string db) { Borrar(db); using (var m = Abrir("master")) Exec(m, "CREATE DATABASE [" + db + "]"); }
    static void Borrar(string db)
    {
        using (var m = Abrir("master"))
            Exec(m, "IF DB_ID(N'" + db + "') IS NOT NULL BEGIN ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "]; END");
    }
    static void Preparar(string db, bool conAdm, bool conSitio)
    {
        Crear(db);
        using (var cn = Abrir(db))
        {
            if (conAdm) Exec(cn, "EXEC (N'CREATE SCHEMA adm AUTHORIZATION dbo');");
            if (conSitio)
                Exec(cn, "CREATE USER [PROACTIVANETAD] WITHOUT LOGIN; ALTER ROLE db_datareader ADD MEMBER [PROACTIVANETAD]; " +
                         "ALTER ROLE db_datawriter ADD MEMBER [PROACTIVANETAD];");
        }
    }
    static string Huella()
    {
        return Uno("SELECT CONVERT(varchar(70), HASHBYTES('SHA2_256', CONCAT(" +
                   "(SELECT s.name AS e, o.name AS n, o.type AS t, o.modify_date AS m FROM sys.objects AS o JOIN sys.schemas AS s ON s.schema_id = o.schema_id " +
                   " WHERE o.is_ms_shipped = 0 ORDER BY s.name, o.name FOR XML RAW), " +
                   "(SELECT name FROM sys.schemas ORDER BY name FOR XML RAW), " +
                   "(SELECT name FROM sys.types WHERE is_user_defined = 1 ORDER BY name FOR XML RAW), " +
                   "(SELECT p.class AS c, p.major_id AS id, p.permission_name AS pn, p.state AS st FROM sys.database_permissions AS p " +
                   " WHERE p.grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') ORDER BY p.class, p.major_id, p.permission_name FOR XML RAW))), 1)");
    }

    // ------------------------------------------------ llamadas como el sitio
    // Numero de error SQL, o "ok".
    static string Llamar(bool comoSitio, string proc, Action<SqlCommand> parametros)
    {
        try
        {
            using (var cn = comoSitio ? ComoSitio() : Abrir(Base))
            using (var c = new SqlCommand(proc, cn) { CommandType = CommandType.StoredProcedure, CommandTimeout = 60 })
            {
                parametros(c);
                using (var r = c.ExecuteReader()) { while (r.NextResult() || r.Read()) { } }
                return "ok";
            }
        }
        catch (SqlException ex) { return ex.Number.ToString(); }
    }
    static void Txt(SqlCommand c, string n, string v) { c.Parameters.Add(n, SqlDbType.NVarChar, -1).Value = (object)v ?? DBNull.Value; }
    static SqlParameter Sal(SqlCommand c, string n, SqlDbType t, int tam)
    {
        var p = tam > 0 ? c.Parameters.Add(n, t, tam) : c.Parameters.Add(n, t);
        p.Direction = ParameterDirection.Output; return p;
    }
    static DataTable Claves(params string[] v)
    {
        var t = new DataTable(); t.Columns.Add("Clave", typeof(string));
        foreach (var x in v) t.Rows.Add(x);
        return t;
    }
    static void Tvp(SqlCommand c, string n, string tipo, DataTable t)
    {
        var p = c.Parameters.Add(n, SqlDbType.Structured); p.TypeName = tipo; p.Value = t;
    }
    static DataTable Afectados(params string[] tipoClaveDesc)
    {
        var t = new DataTable();
        t.Columns.Add("Tipo", typeof(string)); t.Columns.Add("Clave", typeof(string)); t.Columns.Add("Descripcion", typeof(string));
        for (var i = 0; i + 2 < tipoClaveDesc.Length; i += 3) t.Rows.Add(tipoClaveDesc[i], (object)tipoClaveDesc[i + 1] ?? DBNull.Value, tipoClaveDesc[i + 2]);
        return t;
    }

    static string Inicializar(bool comoSitio, string bandera, string usuario)
    {
        try
        {
            using (var cn = comoSitio ? ComoSitio() : Abrir(Base))
            {
                if (bandera != null) Exec(cn, "EXEC sys.sp_set_session_context N'inc_inicializar_admin', N'" + bandera.Replace("'", "''") + "';");
                using (var c = new SqlCommand("inc.usp_UsuarioRol_Inicializar", cn) { CommandType = CommandType.StoredProcedure })
                {
                    Txt(c, "@Usuario", usuario); Txt(c, "@Nombre", "Admin inicial"); Txt(c, "@Motivo", "arranque del modulo");
                    using (var r = c.ExecuteReader()) { while (r.Read()) { } }
                }
                // La bandera se consume aunque la llamada falle.
                using (var c = new SqlCommand("SELECT CONVERT(nvarchar(400), SESSION_CONTEXT(N'inc_inicializar_admin'))", cn))
                    return c.ExecuteScalar() is DBNull ? "ok" : "ok-bandera-viva";
            }
        }
        catch (SqlException ex) { return ex.Number.ToString(); }
    }

    static string RolAlta(string actor, string usuario, string rol, bool restr, out int id, out byte[] version)
    {
        int i = 0; byte[] v = null;
        var r = Llamar(true, "inc.usp_UsuarioRol_Alta", delegate (SqlCommand c)
        {
            Txt(c, "@Actor", actor); Txt(c, "@Usuario", usuario);
            c.Parameters.Add("@Rol", SqlDbType.VarChar, 30).Value = rol;
            c.Parameters.Add("@VeRestringidos", SqlDbType.Bit).Value = restr;
            Txt(c, "@Nombre", null); Txt(c, "@Motivo", "prueba");
            var pi = Sal(c, "@IdUsuarioRol", SqlDbType.Int, 0); var pv = Sal(c, "@Version", SqlDbType.Binary, 8);
            c.Disposed += delegate { if (pi.Value is int) i = (int)pi.Value; v = pv.Value as byte[]; };
        });
        id = i; version = v;
        return r;
    }
    static string RolAlta(string actor, string usuario, string rol, bool restr)
    {
        int id; byte[] v; return RolAlta(actor, usuario, rol, restr, out id, out v);
    }
    static string RolCambiar(string actor, int id, string rol, bool restr, bool activo, byte[] version)
    {
        return Llamar(true, "inc.usp_UsuarioRol_Cambiar", delegate (SqlCommand c)
        {
            Txt(c, "@Actor", actor); c.Parameters.Add("@IdUsuarioRol", SqlDbType.Int).Value = id;
            c.Parameters.Add("@Rol", SqlDbType.VarChar, 30).Value = rol;
            c.Parameters.Add("@VeRestringidos", SqlDbType.Bit).Value = restr;
            c.Parameters.Add("@Activo", SqlDbType.Bit).Value = activo;
            Txt(c, "@Motivo", "prueba"); c.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = (object)version ?? DBNull.Value;
            Sal(c, "@VersionNueva", SqlDbType.Binary, 8);
        });
    }
    static byte[] VersionRol(string usuario)
    {
        using (var cn = Abrir(Base)) using (var c = new SqlCommand("SELECT CONVERT(binary(8), Version) FROM inc.UsuarioRol WHERE Usuario = @u", cn))
        { c.Parameters.AddWithValue("@u", usuario); return c.ExecuteScalar() as byte[]; }
    }
    static int IdRol(string usuario) { return int.Parse(Uno("SELECT IdUsuarioRol FROM inc.UsuarioRol WHERE Usuario = N'" + usuario.Replace("'", "''") + "'")); }

    sealed class Creado { public string Resultado; public int Id; public byte[] Version; public bool Nuevo; }
    static Creado Crear(string actor, Guid token, string titulo, string sev, string cat, bool restr, DataTable afectados)
    {
        var res = new Creado();
        res.Resultado = Llamar(true, "inc.usp_Incidente_Crear", delegate (SqlCommand c)
        {
            Txt(c, "@Actor", actor); c.Parameters.Add("@Token", SqlDbType.UniqueIdentifier).Value = token;
            Txt(c, "@Titulo", titulo); Txt(c, "@Descripcion", "desc");
            c.Parameters.Add("@Severidad", SqlDbType.VarChar, 30).Value = sev;
            c.Parameters.Add("@Categoria", SqlDbType.VarChar, 30).Value = cat;
            Txt(c, "@ImpactoNegocio", null);
            c.Parameters.Add("@InicioImpactoUtc", SqlDbType.DateTime2).Value = DBNull.Value;
            c.Parameters.Add("@Restringido", SqlDbType.Bit).Value = restr;
            Tvp(c, "@Afectados", "inc.AfectadoTipo", afectados ?? Afectados());
            var pi = Sal(c, "@IdIncidente", SqlDbType.Int, 0); var pv = Sal(c, "@Version", SqlDbType.Binary, 8); var pn = Sal(c, "@Nuevo", SqlDbType.Bit, 0);
            c.Disposed += delegate
            {
                if (pi.Value is int) res.Id = (int)pi.Value;
                res.Version = pv.Value as byte[];
                res.Nuevo = pn.Value is bool && (bool)pn.Value;
            };
        });
        return res;
    }
    static Creado Crear(string actor, string titulo, string sev, string cat, bool restr) { return Crear(actor, Guid.NewGuid(), titulo, sev, cat, restr, null); }

    static string Actualizar(string actor, int id, byte[] version, string titulo, out byte[] nueva)
    {
        byte[] n = null;
        var r = Llamar(true, "inc.usp_Incidente_Actualizar", delegate (SqlCommand c)
        {
            Txt(c, "@Actor", actor); c.Parameters.Add("@IdIncidente", SqlDbType.Int).Value = id;
            c.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = (object)version ?? DBNull.Value;
            Txt(c, "@Titulo", titulo); Txt(c, "@Descripcion", "desc"); Txt(c, "@ImpactoNegocio", null);
            var p = Sal(c, "@VersionNueva", SqlDbType.Binary, 8);
            c.Disposed += delegate { n = p.Value as byte[]; };
        });
        nueva = n;
        return r;
    }
    static string Actualizar(string actor, int id, byte[] version, string titulo) { byte[] n; return Actualizar(actor, id, version, titulo, out n); }

    static string Asignar(string actor, int id, byte[] version, string usuario, string rol)
    {
        return Llamar(true, "inc.usp_Incidente_Asignar", delegate (SqlCommand c)
        {
            Txt(c, "@Actor", actor); c.Parameters.Add("@IdIncidente", SqlDbType.Int).Value = id;
            c.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = (object)version ?? DBNull.Value;
            Txt(c, "@Usuario", usuario); c.Parameters.Add("@Rol", SqlDbType.VarChar, 30).Value = rol;
            Sal(c, "@VersionNueva", SqlDbType.Binary, 8);
        });
    }
    static byte[] VersionInc(int id)
    {
        using (var cn = Abrir(Base)) using (var c = new SqlCommand("SELECT CONVERT(binary(8), Version) FROM inc.Incidente WHERE IdIncidente = " + id, cn))
            return c.ExecuteScalar() as byte[];
    }

    // Folios visibles en la lista y el renglon de resumen ("Total/Activos/Criticos/Altos/Resueltos7").
    static List<int> Listar(string actor, out string resumen, params string[] severidades)
    {
        var ids = new List<int>(); var res = "";
        using (var cn = ComoSitio())
        using (var c = new SqlCommand("inc.usp_Incidente_Listar", cn) { CommandType = CommandType.StoredProcedure })
        {
            Txt(c, "@Actor", actor);
            Tvp(c, "@Severidades", "inc.ClaveTipo", Claves(severidades));
            Tvp(c, "@Estados", "inc.ClaveTipo", Claves());
            Tvp(c, "@Categorias", "inc.ClaveTipo", Claves());
            using (var r = c.ExecuteReader())
            {
                while (r.Read()) ids.Add((int)r["IdIncidente"]);
                r.NextResult();
                var n = 0;
                while (r.Read()) { n++; res = r["Total"] + "/" + r["Activos"] + "/" + r["Criticos"] + "/" + r["Altos"] + "/" + r["Resueltos7"]; }
                if (n != 1) res = "renglones=" + n;
            }
        }
        resumen = res;
        return ids;
    }
    static List<int> Listar(string actor) { string r; return Listar(actor, out r); }

    // Renglones de cada result set del detalle: "incidente/afectados/participantes/eventos".
    static string Detalle(string actor, int id)
    {
        var partes = new List<string>();
        using (var cn = ComoSitio())
        using (var c = new SqlCommand("inc.usp_Incidente_Detalle", cn) { CommandType = CommandType.StoredProcedure })
        {
            Txt(c, "@Actor", actor); c.Parameters.Add("@IdIncidente", SqlDbType.Int).Value = id;
            using (var r = c.ExecuteReader())
                do { var n = 0; while (r.Read()) n++; partes.Add(n.ToString()); } while (r.NextResult());
        }
        return string.Join("/", partes);
    }

    static string DirectoComoSitio(string sql)
    {
        try { using (var cn = ComoSitio()) Exec(cn, sql); return "ok"; }
        catch (SqlException ex) { return ex.Number.ToString(); }
    }

    // ================================================================== Main
    public static int Main()
    {
        var sufijo = Environment.TickCount.ToString().Replace("-", "");
        Base = "GestionAdminPrueba_Inc" + sufijo;
        var guarda = "IncGuarda" + sufijo;
        var sql51 = Leer("sql", "51_incidentes.sql");
        var perm51 = Leer("sql", "51_incidentes_permisos.sql");
        var rb51 = Leer("sql", "51_incidentes_rollback.sql");
        try
        {
            // ---- G guarda y precondiciones
            Preparar(guarda, false, false);
            Check("G base real sin aprobar: se niega", true, Script(guarda, sql51, null, null).Contains("SIN APROBAR"));
            Check("G base real sin aprobar: no crea inc", "NULL", Uno(guarda, "SELECT SCHEMA_ID('inc')"));
            Check("G aprobada sin esquema adm: se niega", true, Script(guarda, sql51, "51", null).Contains("esquema adm"));
            using (var cn = Abrir(guarda)) Exec(cn, "EXEC (N'CREATE SCHEMA adm AUTHORIZATION dbo');");
            Check("G aprobada sin PROACTIVANETAD: se niega", true, Script(guarda, sql51, "51", null).Contains("PROACTIVANETAD"));
            Check("G aprobacion de otra migracion (49): se niega", true, Script(guarda, sql51, "49", null).Contains("SIN APROBAR"));
            Check("G permisos sin aprobar: se niega", true, Script(guarda, perm51, null, null).Contains("SIN APROBAR"));
            Check("G rollback sin aprobar: se niega", true, Script(guarda, rb51, null, null).Contains("SIN APROBAR"));
            Check("G base real sigue sin inc", "NULL", Uno(guarda, "SELECT SCHEMA_ID('inc')"));

            Preparar(Base, true, true);
            var huellaAntes = Huella();
            Check("G rollback antes de aplicar: se niega", true, Script(Base, rb51, null, null).Contains("0 de 21"));
            Check("G permisos antes de aplicar: se niega", false, Script(Base, perm51, null, null) == "sin error");
            Check("G nada cambio", huellaAntes, Huella());

            // ---- F instalacion
            Check("F aplica", "sin error", Script(Base, sql51, null, null));
            Check("F 9 tablas", "9", Uno("SELECT COUNT(*) FROM sys.tables WHERE schema_id = SCHEMA_ID('inc')"));
            Check("F 11 procedimientos", "11", Uno("SELECT COUNT(*) FROM sys.procedures WHERE schema_id = SCHEMA_ID('inc')"));
            Check("F 2 tipos", "2", Uno("SELECT COUNT(*) FROM sys.types WHERE schema_id = SCHEMA_ID('inc')"));
            Check("F 38 DENY a PROACTIVANETAD", "38", Uno("SELECT COUNT(*) FROM sys.database_permissions WHERE grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') AND state = 'D'"));
            Check("F 4 severidades", "4", Uno("SELECT COUNT(*) FROM inc.CatSeveridad"));
            Check("F 8 categorias, 1 de seguridad", "8/1", Uno("SELECT CONCAT(COUNT(*), '/', SUM(CONVERT(int, EsSeguridad))) FROM inc.CatCategoria"));
            Check("F sin incidentes ni roles", "0", Uno("SELECT (SELECT COUNT(*) FROM inc.Incidente) + (SELECT COUNT(*) FROM inc.UsuarioRol)"));
            Check("F reaplicar: se niega", true, Script(Base, sql51, null, null).Contains("ya existe"));

            // ---- P cuenta del sitio
            Check("P antes de permisos: sitio no ejecuta (229)", "229", Llamar(true, "inc.usp_Catalogos", delegate { }));
            Check("P permisos aplican", "sin error", Script(Base, perm51, null, null));
            Check("P sitio ejecuta usp_Catalogos", "ok", Llamar(true, "inc.usp_Catalogos", delegate { }));
            Check("P SELECT directo a inc.Incidente = 229", "229", DirectoComoSitio("SELECT TOP 1 * FROM inc.Incidente"));
            Check("P SELECT directo a inc.UsuarioRol = 229", "229", DirectoComoSitio("SELECT TOP 1 * FROM inc.UsuarioRol"));
            Check("P INSERT directo a inc.UsuarioRol = 229", "229", DirectoComoSitio("INSERT inc.UsuarioRol (Usuario, Rol, VeRestringidos, Activo, Motivo, AltaPor) VALUES (N'SORIANA\\X', 'ADMIN', 1, 1, N'x', N'x')"));
            Check("P INSERT directo a inc.IncidenteEvento = 229", "229", DirectoComoSitio("INSERT inc.IncidenteEvento (IdIncidente, Evento, Actor) VALUES (1, 'CREADO', N'x')"));
            Check("P SELECT de tvf_Acceso = 229", "229", DirectoComoSitio("SELECT * FROM inc.tvf_Acceso(N'SORIANA\\X')"));
            Check("P sitio no inicializa ADMIN (229)", "229", Inicializar(true, Admin1, Admin1));
            Check("P sin roles: sitio tampoco da altas (51601)", "51601", RolAlta(Admin1, Admin2, "ADMIN", true));

            // ---- B primer ADMIN
            Check("B sin bandera = 51612", "51612", Inicializar(false, null, Admin1));
            Check("B bandera de otra cuenta = 51612", "51612", Inicializar(false, Admin2, Admin1));
            Check("B bandera con espacio final = 51612", "51612", Inicializar(false, Admin1 + " ", Admin1));
            Check("B cuenta sin dominio = 51602", "51602", Inicializar(false, "T_ADMIN1", "T_ADMIN1"));
            Check("B bandera exacta: crea ADMIN y consume la bandera", "ok", Inicializar(false, Admin1.ToLowerInvariant(), Admin1.ToLowerInvariant()));
            Check("B quedo ADMIN activo, sin ve restringidos", "ADMIN/1/0", Uno("SELECT CONCAT(Rol, '/', CONVERT(int, Activo), '/', CONVERT(int, VeRestringidos)) FROM inc.UsuarioRol WHERE Usuario = N'" + Admin1 + "'"));
            Check("B evento INICIALIZACION", "1", Uno("SELECT COUNT(*) FROM inc.UsuarioRolEvento WHERE Evento = 'INICIALIZACION'"));
            Check("B segundo con bandera: ya hay ADMIN = 51611", "51611", Inicializar(false, Admin2, Admin2));
            Check("B el segundo no se creo", "1", Uno("SELECT COUNT(*) FROM inc.UsuarioRol"));

            // ---- R roles
            int idAdmin2; byte[] verAdmin2;
            Check("R ADMIN da alta a otro ADMIN con restringidos", "ok", RolAlta(Admin1, Admin2, "ADMIN", true, out idAdmin2, out verAdmin2));
            Check("R alta devuelve version", 8, verAdmin2 == null ? 0 : verAdmin2.Length);
            Check("R alta COORDINADOR", "ok", RolAlta(Admin1, Coord, "COORDINADOR", false));
            Check("R alta COORDINADOR 2", "ok", RolAlta(Admin1, Coord2, "COORDINADOR", false));
            Check("R alta RESPONDEDOR", "ok", RolAlta(Admin1, Resp, "RESPONDEDOR", false));
            Check("R alta RESPONDEDOR 2", "ok", RolAlta(Admin1, Resp2, "RESPONDEDOR", false));
            Check("R alta LECTOR", "ok", RolAlta(Admin1, Lector, "LECTOR", false));
            Check("R alta LECTOR que ve restringidos", "ok", RolAlta(Admin2, LectorSeg, "LECTOR", true));
            Check("R COORDINADOR no da altas (51601)", "51601", RolAlta(Coord, Nadie, "LECTOR", false));
            Check("R cuenta sin rol no da altas (51601)", "51601", RolAlta(Nadie, Nadie, "LECTOR", false));
            Check("R duplicado (otra capitalizacion) = 51604", "51604", RolAlta(Admin1, Coord.ToLowerInvariant(), "LECTOR", false));
            Check("R rol invalido = 51605", "51605", RolAlta(Admin1, @"SORIANA\T_X", "SUPER", false));
            Check("R cuenta invalida = 51602", "51602", RolAlta(Admin1, "sin dominio", "LECTOR", false));
            Check("R ADMIN se da restringidos a si mismo = 51610", "51610", RolCambiar(Admin1, IdRol(Admin1), "ADMIN", true, true, VersionRol(Admin1)));
            Check("R ADMIN se desactiva a si mismo = 51610", "51610", RolCambiar(Admin2, IdRol(Admin2), "ADMIN", true, false, VersionRol(Admin2)));
            Check("R version vieja = 51607", "51607", RolCambiar(Admin1, IdRol(Admin2), "ADMIN", true, true, new byte[8]));
            Check("R sin cambios = 51608", "51608", RolCambiar(Admin1, IdRol(Lector), "LECTOR", false, true, VersionRol(Lector)));
            Check("R cuenta inexistente = 51606", "51606", RolCambiar(Admin1, 999999, "LECTOR", false, true, new byte[8]));
            Check("R listar: ADMIN si", "ok", Llamar(true, "inc.usp_UsuarioRol_Listar", delegate (SqlCommand c) { Txt(c, "@Actor", Admin1); }));
            Check("R listar: COORDINADOR no (51601)", "51601", Llamar(true, "inc.usp_UsuarioRol_Listar", delegate (SqlCommand c) { Txt(c, "@Actor", Coord); }));

            // ---- E lista vacia
            string resumen;
            Check("E lista vacia: 0 incidentes", 0, Listar(Lector, out resumen).Count);
            Check("E lista vacia: un renglon de resumen en ceros", "0/0/0/0/0", resumen);
            Check("E cuenta sin rol: no lista (51601)", "51601", Llamar(true, "inc.usp_Incidente_Listar", delegate (SqlCommand c)
            {
                Txt(c, "@Actor", Nadie); Tvp(c, "@Severidades", "inc.ClaveTipo", Claves()); Tvp(c, "@Estados", "inc.ClaveTipo", Claves()); Tvp(c, "@Categorias", "inc.ClaveTipo", Claves());
            }));

            // ---- I alta de incidente
            Check("I LECTOR no crea (51601)", "51601", Crear(Lector, "x", "SEV3", "RED", false).Resultado);
            Check("I RESPONDEDOR no crea (51601)", "51601", Crear(Resp, "x", "SEV3", "RED", false).Resultado);
            Check("I sin titulo = 51621", "51621", Crear(Coord, "  ", "SEV3", "RED", false).Resultado);
            Check("I severidad invalida = 51622", "51622", Crear(Coord, "x", "SEV9", "RED", false).Resultado);
            Check("I categoria invalida = 51623", "51623", Crear(Coord, "x", "SEV3", "NOEXISTE", false).Resultado);
            Check("I titulo de 201 = 51609", "51609", Crear(Coord, new string('a', 201), "SEV3", "RED", false).Resultado);
            Check("I afectado de tipo invalido = 51624", "51624", Crear(Coord, Guid.NewGuid(), "x", "SEV3", "RED", false, Afectados("PLANETA", "1", "x")).Resultado);
            Check("I afectado repetido = 51625", "51625", Crear(Coord, Guid.NewGuid(), "x", "SEV3", "RED", false, Afectados("TIENDA", "T1", "a", "TIENDA", "t1", "b")).Resultado);
            Check("I token vacio = 51626", "51626", Crear(Coord, Guid.Empty, "x", "SEV3", "RED", false, null).Resultado);
            Check("I nada se escribio con los rechazos", "0", Uno("SELECT COUNT(*) FROM inc.Incidente"));

            var token = Guid.NewGuid();
            var red = Crear(Coord, token, "Caida de red en tiendas norte", "SEV1", "RED", false, Afectados("TIENDA", "T100", "Tienda 100", "CEDIS", null, "CEDIS norte"));
            Check("I COORDINADOR crea", "ok/True", red.Resultado + "/" + red.Nuevo);
            Check("I folio", "INC-000001", Uno("SELECT Folio FROM inc.Incidente WHERE IdIncidente = " + red.Id));
            Check("I 2 afectados, evento CREADO", "2/1", Uno("SELECT CONCAT((SELECT COUNT(*) FROM inc.IncidenteAfectado WHERE IdIncidente = " + red.Id + "), '/', (SELECT COUNT(*) FROM inc.IncidenteEvento WHERE IdIncidente = " + red.Id + " AND Evento = 'CREADO'))"));
            var otra = Crear(Coord, token, "Caida de red en tiendas norte", "SEV1", "RED", false, null);
            Check("I reintento con el mismo token: mismo incidente, Nuevo = 0", "ok/" + red.Id + "/False", otra.Resultado + "/" + otra.Id + "/" + otra.Nuevo);
            Check("I el reintento no duplico", "1", Uno("SELECT COUNT(*) FROM inc.Incidente"));
            var mismoTokenOtro = Crear(Coord2, token, "otro actor", "SEV4", "OTRO", false, null);
            Check("I el mismo token de otro actor es otro incidente", "ok/True", mismoTokenOtro.Resultado + "/" + mismoTokenOtro.Nuevo);
            var seg = Crear(Coord, "Acceso sospechoso a POS", "SEV2", "SEGURIDAD", false);
            Check("I categoria de seguridad fuerza Restringido", "1", Uno("SELECT CONVERT(int, Restringido) FROM inc.Incidente WHERE IdIncidente = " + seg.Id));
            var restr = Crear(Coord, "Restringido a mano", "SEV3", "OPERACION", true);
            Check("I Restringido a mano", "1", Uno("SELECT CONVERT(int, Restringido) FROM inc.Incidente WHERE IdIncidente = " + restr.Id));

            // ---- V restringidos
            var visLector = Listar(Lector, out resumen);
            Check("V LECTOR ve los generales, no los restringidos", "True/True/False/False",
                  visLector.Contains(red.Id) + "/" + visLector.Contains(mismoTokenOtro.Id) + "/" + visLector.Contains(seg.Id) + "/" + visLector.Contains(restr.Id));
            Check("V resumen del LECTOR solo cuenta lo visible (Total/Activos/SEV1/SEV2/Res7)", "2/2/1/0/0", resumen);
            var visSeg = Listar(LectorSeg);
            Check("V LECTOR con ve restringidos los ve", "True/True", visSeg.Contains(seg.Id) + "/" + visSeg.Contains(restr.Id));
            Check("V el creador ve su restringido", true, Listar(Coord).Contains(seg.Id));
            Check("V otro COORDINADOR no lo ve", false, Listar(Coord2).Contains(seg.Id));
            Check("V ADMIN inicial (sin ve restringidos) no lo ve", false, Listar(Admin1).Contains(seg.Id));
            Check("V ADMIN con ve restringidos lo ve", true, Listar(Admin2).Contains(seg.Id));
            Check("V detalle restringido para LECTOR: todo vacio", "0/0/0/0", Detalle(Lector, seg.Id));
            Check("V detalle inexistente: igual de vacio", "0/0/0/0", Detalle(Lector, 999999));
            Check("V detalle general para LECTOR", "1/2/0/1", Detalle(Lector, red.Id));
            Check("V detalle restringido para quien ve restringidos", "1", Detalle(LectorSeg, seg.Id).Split('/')[0]);
            Check("V cuenta sin rol: detalle 51601", "51601", Llamar(true, "inc.usp_Incidente_Detalle", delegate (SqlCommand c) { Txt(c, "@Actor", Nadie); c.Parameters.Add("@IdIncidente", SqlDbType.Int).Value = red.Id; }));
            Check("V otro COORDINADOR no actualiza el restringido (51620)", "51620", Actualizar(Coord2, seg.Id, VersionInc(seg.Id), "nuevo"));
            Check("V otro COORDINADOR no asigna en el restringido (51620)", "51620", Asignar(Coord2, seg.Id, VersionInc(seg.Id), Resp, "APOYO"));
            Check("V ADMIN sin restringidos no asigna en el restringido (51620)", "51620", Asignar(Admin1, seg.Id, VersionInc(seg.Id), Resp, "APOYO"));

            // ---- U escritura por rol
            Check("U LECTOR no actualiza (51601)", "51601", Actualizar(Lector, red.Id, VersionInc(red.Id), "nuevo"));
            Check("U RESPONDEDOR no asignado no actualiza (51601)", "51601", Actualizar(Resp, red.Id, VersionInc(red.Id), "nuevo"));
            Check("U RESPONDEDOR no asigna (51601)", "51601", Asignar(Resp, red.Id, VersionInc(red.Id), Resp, "APOYO"));
            Check("U no se asigna a un LECTOR (51628)", "51628", Asignar(Coord, red.Id, VersionInc(red.Id), Lector, "APOYO"));
            Check("U no se asigna a una cuenta sin rol (51628)", "51628", Asignar(Coord, red.Id, VersionInc(red.Id), Nadie, "APOYO"));
            Check("U rol de participante invalido (51630)", "51630", Asignar(Coord, red.Id, VersionInc(red.Id), Resp, "JEFE"));
            Check("U COORDINADOR asigna RESPONSABLE", "ok", Asignar(Coord, red.Id, VersionInc(red.Id), Resp, "RESPONSABLE"));
            Check("U ya participa (51629)", "51629", Asignar(Coord, red.Id, VersionInc(red.Id), Resp, "APOYO"));
            Check("U nuevo RESPONSABLE reemplaza al anterior", "ok", Asignar(Coord, red.Id, VersionInc(red.Id), Resp2, "RESPONSABLE"));
            Check("U un solo RESPONSABLE activo", "1", Uno("SELECT COUNT(*) FROM inc.IncidenteParticipante WHERE IdIncidente = " + red.Id + " AND Rol = 'RESPONSABLE' AND RetiradoUtc IS NULL"));
            Check("U eventos ASIGNADO", "2", Uno("SELECT COUNT(*) FROM inc.IncidenteEvento WHERE IdIncidente = " + red.Id + " AND Evento = 'ASIGNADO'"));
            Check("U RESPONDEDOR asignado actualiza", "ok", Actualizar(Resp2, red.Id, VersionInc(red.Id), "Caida de red: 12 tiendas"));
            Check("U evento ACTUALIZADO", "1", Uno("SELECT COUNT(*) FROM inc.IncidenteEvento WHERE IdIncidente = " + red.Id + " AND Evento = 'ACTUALIZADO'"));
            Check("U asignado a un restringido, el RESPONDEDOR lo ve", "ok", Asignar(Coord, seg.Id, VersionInc(seg.Id), Resp, "APOYO"));
            Check("U ... y aparece en su lista", true, Listar(Resp).Contains(seg.Id));
            Check("U ... y su detalle trae participantes", "1/0/1", string.Join("/", Detalle(Resp, seg.Id).Split('/'), 0, 3));

            // ---- C concurrencia
            var v1 = VersionInc(red.Id);
            byte[] v2;
            Check("C actualizar con la version vigente", "ok", Actualizar(Coord, red.Id, v1, "Titulo A", out v2));
            Check("C la version cambia", false, Convert.ToBase64String(v1) == Convert.ToBase64String(v2 ?? new byte[0]));
            Check("C otro con la version vieja = 51607", "51607", Actualizar(Coord2, red.Id, v1, "Titulo B"));
            Check("C asignar con version vieja = 51607", "51607", Asignar(Coord2, red.Id, v1, Coord2, "APOYO"));
            Check("C sin version = 51607", "51607", Actualizar(Coord, red.Id, null, "Titulo C"));
            Check("C sin cambios = 51608", "51608", Actualizar(Coord, red.Id, v2, "Titulo A"));
            Check("C se quedo el primero", "Titulo A", Uno("SELECT Titulo FROM inc.Incidente WHERE IdIncidente = " + red.Id));
            using (var cn = Abrir(Base)) Exec(cn, "UPDATE inc.Incidente SET Estado = 'CERRADO' WHERE IdIncidente = " + restr.Id);
            Check("C incidente cerrado no se actualiza (51631)", "51631", Actualizar(Coord, restr.Id, VersionInc(restr.Id), "x"));

            // ---- X rollback
            var n = Uno("SELECT (SELECT COUNT(*) FROM inc.Incidente) + (SELECT COUNT(*) FROM inc.UsuarioRol)");
            Check("X con datos y sin bandera: se niega", true, Script(Base, rb51, null, null).Contains("SI:" + n));
            Check("X bandera con otro numero: se niega", true, Script(Base, rb51, null, "SI:1").Contains("No se toca nada"));
            Check("X bandera en minusculas: se niega", true, Script(Base, rb51, null, "si:" + n).Contains("No se toca nada"));
            Check("X sigue aplicada", "9", Uno("SELECT COUNT(*) FROM sys.tables WHERE schema_id = SCHEMA_ID('inc')"));
            Check("X con la bandera exacta: deshace", "sin error", Script(Base, rb51, null, "SI:" + n));
            Check("X sin esquema inc", "NULL", Uno("SELECT SCHEMA_ID('inc')"));
            Check("X la base quedo como antes (objetos, tipos, esquemas, permisos)", huellaAntes, Huella());
            Check("X reaplicar despues del rollback", "sin error", Script(Base, sql51, null, null));
        }
        catch (Exception ex)
        {
            fallos++;
            Console.WriteLine("FAIL  excepcion: " + ex);
        }
        finally
        {
            try { Borrar(Base); } catch (Exception ex) { Console.WriteLine("aviso: no se borro " + Base + ": " + ex.Message); }
            try { Borrar(guarda); } catch (Exception ex) { Console.WriteLine("aviso: no se borro " + guarda + ": " + ex.Message); }
        }
        Console.WriteLine(fallos == 0 ? "OK " + pasados : fallos + " FALLOS de " + (fallos + pasados));
        return fallos == 0 ? 0 : 1;
    }
}
