// Prueba de INTEGRACION de sql/49_glpi_usuarios.sql (+ _rollback) contra una
// base REAL pero DESECHABLE de SQL Server LocalDB: crea GestionAdminPrueba_Glpi<n>
// con el esquema adm, dbo.UsuariosAdmin con filas ADM/MOD y la cuenta del
// sitio como en la VM (db_datareader + db_datawriter + EXECUTE sobre adm);
// corre los casos y BORRA las bases al final. Nunca toca la VM, QA ni
// Tickets_Proactivanet.
//
// Casos (prefijo del rotulo):
//   G  guarda y precondiciones: otra base sin aprobar, con aprobar_migracion
//      = 49, sin esquema adm, sin PROACTIVANETAD fuera de las bases de prueba
//      (se niega), rollback antes de aplicar, postcondicion que falla (sin
//      EXECUTE sobre adm) deja la base como estaba.
//   H  rollback en una base "real" (sin la exencion): aprobacion propia 49R,
//      bandera SI:<n> exacta, claves borradas al terminar, DROP que falla
//      (error original, sin transaccion abierta) y la regresion de la misma
//      sesion: aplicar, deshacer, reaplicar, alta, rollback sin aprobar.
//   F  instalacion limpia: 6 objetos, 6 DENY, indice unico; reaplicar no toca.
//   A  alta: normaliza, evento ALTA, duplicado, formatos y longitudes.
//   K  caracteres de control y NBSP en cuenta y actor; formatos validos.
//   Z  autorizado: activa, otra cuenta, entradas invalidas, ADM sin fila = 0.
//   D/R/C/E  desactivar, reactivar, rowversion, errores; 8 altas a la vez.
//   T  atomicidad: si el evento falla, la fila no cambia.
//   P  cuenta del sitio: procedimientos si, escritura directa no (229).
//   U  dbo.UsuariosAdmin intacto.
//   B  rollback: se niega con datos; con la bandera deja la base como antes.
//
// Compilar (C# 5, ver memoria csc): csc /r:System.Data.dll este archivo;
// correr con cwd = raiz del repo.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading;

public static class GlpiUsuariosSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    static string Base;
    static int fallos = 0, pasados = 0;

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado); var o = Convert.ToString(obtenido);
        var ok = e == o; if (ok) pasados++; else fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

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
    static string LotesError(SqlConnection cn, string sql)
    {
        try { Lotes(cn, sql); return "sin error"; }
        catch (SqlException ex) { return ex.Number + ":" + ex.Message; }
        finally { Exec(cn, "SET NOEXEC OFF; IF @@TRANCOUNT > 0 ROLLBACK;"); }
    }
    static string Leer(params string[] ruta) { return File.ReadAllText(Path.Combine(ruta)); }
    static void Crear(string db) { Borrar(db); using (var m = Abrir("master")) Exec(m, "CREATE DATABASE [" + db + "]"); }
    static void Borrar(string db)
    {
        using (var m = Abrir("master"))
            Exec(m, "IF DB_ID(N'" + db + "') IS NOT NULL BEGIN ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "]; END");
    }
    static string Error(Action a)
    {
        try { a(); return "sin error"; }
        catch (SqlException ex) { return ex.Number.ToString(); }
    }
    static int Cuenta(string tabla) { return int.Parse(Uno("SELECT COUNT(*) FROM " + tabla)); }

    // Huella de todo lo que el rollback debe devolver: objetos de usuario
    // (con su fecha de modificacion) y permisos de la cuenta del sitio.
    static string HuellaBase()
    {
        return Uno("SELECT CONVERT(varchar(70), HASHBYTES('SHA2_256', CONCAT(" +
                   "(SELECT s.name AS e, o.name AS n, o.type AS t, o.modify_date AS m FROM sys.objects AS o JOIN sys.schemas AS s ON s.schema_id = o.schema_id " +
                   " WHERE o.is_ms_shipped = 0 ORDER BY s.name, o.name FOR XML RAW), " +
                   "(SELECT p.class AS c, p.major_id AS id, p.permission_name AS pn, p.state AS st FROM sys.database_permissions AS p " +
                   " WHERE p.grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') ORDER BY p.class, p.major_id, p.permission_name FOR XML RAW))), 1)");
    }
    static string HuellaUsuariosAdmin()
    {
        return Uno("SELECT CONVERT(varchar(70), HASHBYTES('SHA2_256', (SELECT * FROM dbo.UsuariosAdmin ORDER BY Usuario, Acceso FOR XML RAW)), 1)");
    }
    static string Objetos49()
    {
        return Uno("SELECT (CASE WHEN OBJECT_ID('adm.GlpiUsuario') IS NULL THEN 0 ELSE 1 END) + (CASE WHEN OBJECT_ID('adm.GlpiUsuarioEvento') IS NULL THEN 0 ELSE 1 END) " +
                   "+ (CASE WHEN OBJECT_ID('adm.usp_GlpiUsuario_Autorizado') IS NULL THEN 0 ELSE 1 END) + (CASE WHEN OBJECT_ID('adm.usp_GlpiUsuario_Listar') IS NULL THEN 0 ELSE 1 END) " +
                   "+ (CASE WHEN OBJECT_ID('adm.usp_GlpiUsuario_Alta') IS NULL THEN 0 ELSE 1 END) + (CASE WHEN OBJECT_ID('adm.usp_GlpiUsuario_CambiarEstado') IS NULL THEN 0 ELSE 1 END)");
    }

    static string ObjetosGlpi(string db)
    {
        return Uno(db, "SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID('adm') AND name LIKE '%Glpi%' AND type IN ('U','P')");
    }
    static string DenyGlpi(string db)
    {
        return Uno(db, "SELECT COUNT(*) FROM sys.database_permissions WHERE grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') AND state = 'D' " +
                       "AND major_id IN (OBJECT_ID('adm.GlpiUsuario'), OBJECT_ID('adm.GlpiUsuarioEvento')) AND permission_name IN ('INSERT','UPDATE','DELETE')");
    }
    // Lo que queda en SESSION_CONTEXT de ESA conexion (la "ventana" de SSMS).
    static string Contexto(SqlConnection cn, string clave)
    {
        using (var c = new SqlCommand("SELECT CONVERT(nvarchar(40), SESSION_CONTEXT(@k))", cn))
        {
            c.Parameters.AddWithValue("@k", clave);
            var v = c.ExecuteScalar();
            return v == null || v == DBNull.Value ? "NULL" : Convert.ToString(v);
        }
    }
    static void AltaEn(SqlConnection cn, string usuario)
    {
        using (var c = Proc(cn, "adm.usp_GlpiUsuario_Alta"))
        {
            c.Parameters.AddWithValue("@Usuario", usuario);
            c.Parameters.AddWithValue("@Nombre", DBNull.Value);
            c.Parameters.AddWithValue("@Motivo", "prueba de rollback");
            c.Parameters.AddWithValue("@Actor", @"SORIANA\T_ADM");
            c.Parameters.Add("@IdGlpiUsuario", SqlDbType.Int).Direction = ParameterDirection.Output;
            c.Parameters.Add("@Version", SqlDbType.Binary, 8).Direction = ParameterDirection.Output;
            c.ExecuteNonQuery();
        }
    }
    // Como SSMS: un error no detiene el script, se sigue con el siguiente lote.
    // Devuelve el PRIMER error y deja la sesion tal cual (sin limpiar nada),
    // para poder revisar transacciones y SESSION_CONTEXT despues.
    static string LotesSsms(SqlConnection cn, string sql, out int tranAbiertas)
    {
        string primero = "sin error";
        foreach (var lote in Regex.Split(sql, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
        {
            if (lote.Trim().Length == 0) continue;
            try { Exec(cn, lote); }
            catch (SqlException ex) { if (primero == "sin error") primero = ex.Number + ":" + ex.Message; }
        }
        using (var c = new SqlCommand("SELECT @@TRANCOUNT", cn)) tranAbiertas = (int)c.ExecuteScalar();
        return primero;
    }

    // ---- Llamadas a los procedimientos, como lo haria el sitio ----
    static SqlCommand Proc(SqlConnection cn, string nombre)
    {
        return new SqlCommand(nombre, cn) { CommandType = CommandType.StoredProcedure, CommandTimeout = 60 };
    }
    static int Alta(string usuario, string nombre, string motivo, string actor, out byte[] version)
    {
        using (var cn = ComoSitio()) using (var c = Proc(cn, "adm.usp_GlpiUsuario_Alta"))
        {
            c.Parameters.Add("@Usuario", SqlDbType.NVarChar, 4000).Value = (object)usuario ?? DBNull.Value;
            c.Parameters.Add("@Nombre", SqlDbType.NVarChar, 4000).Value = (object)nombre ?? DBNull.Value;
            c.Parameters.Add("@Motivo", SqlDbType.NVarChar, 4000).Value = (object)motivo ?? DBNull.Value;
            c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = (object)actor ?? DBNull.Value;
            var id = c.Parameters.Add("@IdGlpiUsuario", SqlDbType.Int); id.Direction = ParameterDirection.Output;
            var ver = c.Parameters.Add("@Version", SqlDbType.Binary, 8); ver.Direction = ParameterDirection.Output;
            c.ExecuteNonQuery();
            version = ver.Value as byte[];
            return (int)id.Value;
        }
    }
    static string AltaError(string usuario, string nombre, string motivo, string actor)
    {
        byte[] v; return Error(() => Alta(usuario, nombre, motivo, actor, out v));
    }
    static byte[] CambiarEstado(int id, bool? activo, string motivo, string actor, byte[] version)
    {
        using (var cn = ComoSitio()) using (var c = Proc(cn, "adm.usp_GlpiUsuario_CambiarEstado"))
        {
            c.Parameters.Add("@IdGlpiUsuario", SqlDbType.Int).Value = id;
            c.Parameters.Add("@Activo", SqlDbType.Bit).Value = activo.HasValue ? (object)activo.Value : DBNull.Value;
            c.Parameters.Add("@Motivo", SqlDbType.NVarChar, 4000).Value = (object)motivo ?? DBNull.Value;
            c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = (object)actor ?? DBNull.Value;
            c.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = (object)version ?? DBNull.Value;
            var nueva = c.Parameters.Add("@VersionNueva", SqlDbType.Binary, 8); nueva.Direction = ParameterDirection.Output;
            c.ExecuteNonQuery();
            return nueva.Value as byte[];
        }
    }
    static string Autorizado(string usuario)
    {
        using (var cn = ComoSitio()) using (var c = Proc(cn, "adm.usp_GlpiUsuario_Autorizado"))
        {
            c.Parameters.Add("@Usuario", SqlDbType.NVarChar, 4000).Value = (object)usuario ?? DBNull.Value;
            var r = c.Parameters.Add("@Autorizado", SqlDbType.Bit); r.Direction = ParameterDirection.Output;
            c.ExecuteNonQuery();
            return Convert.ToString(r.Value);
        }
    }
    static byte[] VersionDe(int id)
    {
        using (var cn = Abrir(Base)) using (var c = new SqlCommand("SELECT CONVERT(binary(8), Version) FROM adm.GlpiUsuario WHERE IdGlpiUsuario = " + id, cn))
            return c.ExecuteScalar() as byte[];
    }
    static string Hex(byte[] b) { return b == null ? "NULL" : BitConverter.ToString(b); }

    public static int Main()
    {
        var sufijo = Environment.TickCount.ToString().Replace("-", "");
        Base = "GestionAdminPrueba_Glpi" + sufijo;
        var guarda = "GlpiGuarda" + sufijo;
        var sql49 = Leer("sql", "49_glpi_usuarios.sql");
        var rb49 = Leer("sql", "49_glpi_usuarios_rollback.sql");
        const string Adm = @"SORIANA\t_adm";
        try
        {
            Crear(Base);
            using (var cn = Abrir(Base))
            {
                Exec(cn, "EXEC (N'CREATE SCHEMA adm AUTHORIZATION dbo');");
                Exec(cn, "CREATE USER [PROACTIVANETAD] WITHOUT LOGIN; ALTER ROLE db_datareader ADD MEMBER [PROACTIVANETAD]; " +
                         "ALTER ROLE db_datawriter ADD MEMBER [PROACTIVANETAD]; GRANT EXECUTE ON SCHEMA::adm TO [PROACTIVANETAD];");
                // Misma forma que dbo.UsuariosAdmin en los otros smokes; sql/49 no debe tocarla.
                Exec(cn, "CREATE TABLE dbo.UsuariosAdmin (Usuario nvarchar(50) NULL, CorreoUsuario nvarchar(50) NULL, " +
                         "Acceso nvarchar(3) NOT NULL CONSTRAINT CK_UsuariosAdmin_Acceso CHECK (Acceso IN (N'MOD', N'ADM')) CONSTRAINT DF_UsuariosAdmin_Acceso DEFAULT (N'MOD'));" +
                         "INSERT dbo.UsuariosAdmin (Usuario, CorreoUsuario, Acceso) VALUES (N'SORIANA\\t_adm', N't_adm@soriana.com', N'ADM'), " +
                         "(N'SORIANA\\t_mod', N't_mod@soriana.com', N'MOD'), (N'SORIANA\\t_mix', N't_mix@soriana.com', N'ADM'), (N'SORIANA\\t_mix', N't_mix@soriana.com', N'MOD');");
                // Un objeto previo en adm: el rollback no debe llevarselo.
                Exec(cn, "EXEC (N'CREATE PROCEDURE adm.usp_Previo AS SELECT 1');");
            }
            var huellaAntes = HuellaBase();
            var adminAntes = HuellaUsuariosAdmin();

            // ---------------- G: guarda y precondiciones ----------------
            Crear(guarda);
            using (var g = Abrir(guarda))
            {
                Check("G1 otra base sin aprobar: migracion y rollback se niegan", "True|True",
                      LotesError(g, sql49).Contains("SIN APROBAR") + "|" + LotesError(g, rb49).Contains("SIN APROBAR"));
                Exec(g, "EXEC sys.sp_set_session_context N'aprobar_migracion', N'49';");
                Check("G2 aprobada pero sin esquema adm: se niega", true, LotesError(g, sql49).Contains("falta el esquema adm"));
                Exec(g, "EXEC (N'CREATE SCHEMA adm AUTHORIZATION dbo');");
                Check("G3 aprobada, base no desechable y SIN PROACTIVANETAD: se niega (no aplica sin DENY), 0 objetos", "True|0",
                      LotesError(g, sql49).Contains("falta el usuario PROACTIVANETAD") + "|" + ObjetosGlpi(guarda));
                Exec(g, "CREATE USER [PROACTIVANETAD] WITHOUT LOGIN; ALTER ROLE db_datareader ADD MEMBER [PROACTIVANETAD]; " +
                        "ALTER ROLE db_datawriter ADD MEMBER [PROACTIVANETAD]; GRANT EXECUTE ON SCHEMA::adm TO [PROACTIVANETAD];");
                Check("G3b con PROACTIVANETAD: aplica, 6 objetos y 6 DENY", "sin error|6|6",
                      LotesError(g, sql49) + "|" + ObjetosGlpi(guarda) + "|" + DenyGlpi(guarda));

                // ---------------- H: rollback, aprobacion propia y bandera ----------------
                Check("H1 rollback con la aprobacion de la migracion (49, aun en la sesion): se niega, nada cambia, aprobacion borrada", "True|6|NULL",
                      LotesError(g, rb49).Contains("SIN APROBAR") + "|" + ObjetosGlpi(guarda) + "|" + Contexto(g, "aprobar_migracion"));
                AltaEn(g, @"SORIANA\H_UNO");
                Exec(g, "EXEC sys.sp_set_session_context N'aprobar_migracion', N'49R';");
                Check("H2 49R sin bandera con 1 cuenta: se niega, cuenta y evento intactos, sesion limpia", "True|6|1|1|NULL|NULL",
                      LotesError(g, rb49).Contains("SI:1") + "|" + ObjetosGlpi(guarda) + "|" + Uno(guarda, "SELECT COUNT(*) FROM adm.GlpiUsuario") + "|" +
                      Uno(guarda, "SELECT COUNT(*) FROM adm.GlpiUsuarioEvento") + "|" + Contexto(g, "aprobar_migracion") + "|" + Contexto(g, "rollback_49_perder_glpi_usuarios"));
                var malas = new[] { "SI", "SI:", "SI:0", "SI:2", "si:1", "Si:1", "SI:1 ", " SI:1", "SI:01", "SI:+1", "SI:1;", "NO:1", "SI: 1" };
                var resultadosMalas = new List<string>();
                foreach (var mala in malas)
                {
                    Exec(g, "EXEC sys.sp_set_session_context N'aprobar_migracion', N'49R'; EXEC sys.sp_set_session_context N'rollback_49_perder_glpi_usuarios', N'" + mala + "';");
                    resultadosMalas.Add(LotesError(g, rb49).Contains("Se perderian") + "/" + Contexto(g, "rollback_49_perder_glpi_usuarios"));
                }
                Check("H3 banderas mal formadas o que no coinciden (" + malas.Length + "): todas se niegan, la bandera se borra, nada cambia",
                      string.Join(",", Enumerable.Repeat("True/NULL", malas.Length).ToArray()) + "|6|1",
                      string.Join(",", resultadosMalas.ToArray()) + "|" + ObjetosGlpi(guarda) + "|" + Uno(guarda, "SELECT COUNT(*) FROM adm.GlpiUsuario"));

                // Un objeto ajeno que depende de la tabla hace fallar el DROP. Se corre
                // como SSMS (sigue tras un error) para ver el error ORIGINAL y la limpieza.
                Exec(g, "EXEC (N'CREATE VIEW dbo.v_PruebaDependencia WITH SCHEMABINDING AS SELECT IdGlpiUsuario FROM adm.GlpiUsuario');");
                Exec(g, "EXEC sys.sp_set_session_context N'aprobar_migracion', N'49R'; EXEC sys.sp_set_session_context N'rollback_49_perder_glpi_usuarios', N'SI:1';");
                int tranTrasFalla;
                var primero = LotesSsms(g, rb49, out tranTrasFalla);
                Check("H4 DROP que falla: el primer error es el original (3729), se deshace todo, sin transaccion abierta, sesion limpia", "True|6|1|0|NULL|NULL",
                      primero.StartsWith("3729:") + "|" + ObjetosGlpi(guarda) + "|" + Uno(guarda, "SELECT COUNT(*) FROM adm.GlpiUsuario") + "|" + tranTrasFalla + "|" +
                      Contexto(g, "aprobar_migracion") + "|" + Contexto(g, "rollback_49_perder_glpi_usuarios"));
                Exec(g, "DROP VIEW dbo.v_PruebaDependencia;");

                Exec(g, "EXEC sys.sp_set_session_context N'aprobar_migracion', N'49R'; EXEC sys.sp_set_session_context N'rollback_49_perder_glpi_usuarios', N'SI:1';");
                Check("H5 49R + SI:1 exacto: DESHECHA, 0 objetos, ambas claves borradas", "sin error|0|NULL|NULL",
                      LotesError(g, rb49) + "|" + ObjetosGlpi(guarda) + "|" + Contexto(g, "aprobar_migracion") + "|" + Contexto(g, "rollback_49_perder_glpi_usuarios"));

                // Regresion del hallazgo H1: misma sesion, aplicar, deshacer, reaplicar,
                // dar de alta una cuenta y volver a correr el rollback SIN aprobar otra vez.
                Exec(g, "EXEC sys.sp_set_session_context N'aprobar_migracion', N'49';");
                Check("H6 misma sesion: reaplicar con 49", "sin error|6", LotesError(g, sql49) + "|" + ObjetosGlpi(guarda));
                AltaEn(g, @"SORIANA\H_DOS");
                Check("H7 misma sesion, rollback sin aprobacion nueva: se niega; objetos, cuenta y evento intactos", "True|6|1|1",
                      LotesError(g, rb49).Contains("SIN APROBAR") + "|" + ObjetosGlpi(guarda) + "|" +
                      Uno(guarda, "SELECT COUNT(*) FROM adm.GlpiUsuario WHERE Usuario = N'SORIANA\\H_DOS'") + "|" + Uno(guarda, "SELECT COUNT(*) FROM adm.GlpiUsuarioEvento"));
                Exec(g, "EXEC sys.sp_set_session_context N'aprobar_migracion', N'49R';");
                Check("H8 misma sesion, 49R otra vez pero la bandera SI:1 de antes ya no esta: se niega, cuenta intacta", "True|1|NULL",
                      LotesError(g, rb49).Contains("Se perderian") + "|" + Uno(guarda, "SELECT COUNT(*) FROM adm.GlpiUsuario") + "|" + Contexto(g, "rollback_49_perder_glpi_usuarios"));
            }
            Borrar(guarda);
            using (var cn = Abrir(Base))
            {
                Check("G4 rollback antes de aplicar: se niega", true, LotesError(cn, rb49).Contains("0 de 6"));
                // Sin EXECUTE sobre adm el sitio no podria usar los procedimientos: la
                // postcondicion debe fallar DESPUES de crear todo y dejar la base igual.
                Exec(cn, "REVOKE EXECUTE ON SCHEMA::adm FROM [PROACTIVANETAD];");
                var r = LotesError(cn, sql49);
                Exec(cn, "GRANT EXECUTE ON SCHEMA::adm TO [PROACTIVANETAD];");
                Check("G5 postcondicion falla (sin EXECUTE sobre adm): ROLLBACK de todo, 0 objetos, base igual", "True|0|True",
                      r.Contains("ROLLBACK de todo") + "|" + Objetos49() + "|" + (HuellaBase() == huellaAntes));
            }

            // ---------------- F: instalacion limpia ----------------
            using (var cn = Abrir(Base)) Check("F1 aplicar: sin error", "sin error", LotesError(cn, sql49));
            Check("F2 6 objetos, 6 DENY, indice unico, tablas vacias", "6|6|1|0",
                  Objetos49() + "|" +
                  Uno("SELECT COUNT(*) FROM sys.database_permissions WHERE grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') AND state = 'D' " +
                      "AND major_id IN (OBJECT_ID('adm.GlpiUsuario'), OBJECT_ID('adm.GlpiUsuarioEvento')) AND permission_name IN ('INSERT','UPDATE','DELETE')") + "|" +
                  Uno("SELECT INDEXPROPERTY(OBJECT_ID('adm.GlpiUsuario'), 'UX_GlpiUsuario_Usuario', 'IsUnique')") + "|" +
                  (Cuenta("adm.GlpiUsuario") + Cuenta("adm.GlpiUsuarioEvento")));
            using (var cn = Abrir(Base))
                Check("F3 reaplicar: se niega (ya aplicada), sigue con 6 objetos", "True|6", LotesError(cn, sql49).Contains("ya aplicada") + "|" + Objetos49());
            Check("F4 adm.usp_Previo y dbo.UsuariosAdmin intactos", "1|True",
                  Uno("SELECT CASE WHEN OBJECT_ID('adm.usp_Previo') IS NULL THEN 0 ELSE 1 END") + "|" + (HuellaUsuariosAdmin() == adminAntes));

            // ---------------- A: alta ----------------
            byte[] v1;
            var id1 = Alta(@"  soriana\Usuario1 ", "  Usuario Uno ", " Opera cargas de catalogos ", @"soriana\t_adm", out v1);
            Check("A1 alta: id, version, normalizada a mayusculas sin espacios, nombre recortado, activa", "True|True|SORIANA\\USUARIO1|Usuario Uno|True|SORIANA\\T_ADM",
                  (id1 > 0) + "|" + (v1 != null && v1.Length == 8) + "|" +
                  Uno("SELECT Usuario FROM adm.GlpiUsuario WHERE IdGlpiUsuario = " + id1) + "|" +
                  Uno("SELECT Nombre FROM adm.GlpiUsuario WHERE IdGlpiUsuario = " + id1) + "|" +
                  Uno("SELECT Activo FROM adm.GlpiUsuario WHERE IdGlpiUsuario = " + id1) + "|" +
                  Uno("SELECT AltaPor FROM adm.GlpiUsuario WHERE IdGlpiUsuario = " + id1));
            Check("A2 evento ALTA en la bitacora, con actor y motivo", "1|ALTA|SORIANA\\T_ADM|Opera cargas de catalogos",
                  Uno("SELECT COUNT(*) FROM adm.GlpiUsuarioEvento WHERE IdGlpiUsuario = " + id1) + "|" +
                  Uno("SELECT Evento FROM adm.GlpiUsuarioEvento WHERE IdGlpiUsuario = " + id1) + "|" +
                  Uno("SELECT Actor FROM adm.GlpiUsuarioEvento WHERE IdGlpiUsuario = " + id1) + "|" +
                  Uno("SELECT Detalle FROM adm.GlpiUsuarioEvento WHERE IdGlpiUsuario = " + id1));
            Check("A3 duplicado (otra capitalizacion y espacios): 51504, nada nuevo", "51504|1|1",
                  AltaError(@" SORIANA\usuario1", null, "otra vez", Adm) + "|" + Cuenta("adm.GlpiUsuario") + "|" + Cuenta("adm.GlpiUsuarioEvento"));
            var invalidas = new[] { "sinDominio", @"\cuenta", @"SORIANA\", @"SORIANA\a\b", @"SORIANA\con espacio",
                                    "usuario@soriana.com", @"SORIANA\a@b", "SORIANA/x", "", "   ", null, @"SORIANA\" + new string('x', 249) };
            var resultados = string.Join(",", invalidas.Select(u => AltaError(u, null, "motivo", Adm)).ToArray());
            Check("A4 formatos invalidos (sin dominio, vacio, dos \\, espacio, @, /, NULL, 257 caracteres): todos 51502, nada nuevo",
                  string.Join(",", Enumerable.Repeat("51502", invalidas.Length).ToArray()) + "|1",
                  resultados + "|" + Cuenta("adm.GlpiUsuario"));
            Check("A5 256 caracteres exactos: se acepta", "sin error", AltaError(@"SORIANA\" + new string('y', 248), null, "limite", Adm));
            Check("A6 actor invalido / NULL: 51501; motivo vacio: 51503; motivo 501 o nombre 201: 51509", "51501|51501|51503|51503|51509|51509",
                  AltaError(@"SORIANA\u2", null, "m", "sin_dominio") + "|" + AltaError(@"SORIANA\u2", null, "m", null) + "|" +
                  AltaError(@"SORIANA\u2", null, "   ", Adm) + "|" + AltaError(@"SORIANA\u2", null, null, Adm) + "|" +
                  AltaError(@"SORIANA\u2", null, new string('m', 501), Adm) + "|" + AltaError(@"SORIANA\u2", new string('n', 201), "m", Adm));
            Check("A7 ninguna alta rechazada dejo fila ni evento", "2|2", Cuenta("adm.GlpiUsuario") + "|" + Cuenta("adm.GlpiUsuarioEvento"));

            // ---------------- K: caracteres de control y espacio no separable ----------------
            // Los caracteres se arman con (char)n: un escape \u en este archivo
            // podria guardarse como UTF-8 literal y compilar distinto segun la codepage.
            var controles = new[] { 9, 160, 0, 1, 10, 13, 31, 127, 133, 159 };
            var resultadosK = string.Join(",", controles.Select(c => AltaError(@"SORIANA\ma" + (char)c + "la", null, "m", Adm)).ToArray());
            Check("K1 TAB, NBSP, NUL, 0x01, LF, CR, 0x1F, DEL, NEL (0x85), 0x9F dentro de la cuenta: todos 51502, nada nuevo",
                  string.Join(",", Enumerable.Repeat("51502", controles.Length).ToArray()) + "|2",
                  resultadosK + "|" + Cuenta("adm.GlpiUsuario"));
            Check("K2 TAB o NBSP al final (LTRIM/RTRIM no los quitan): 51502", "51502|51502",
                  AltaError(@"SORIANA\final" + (char)9, null, "m", Adm) + "|" + AltaError((char)160 + @"SORIANA\inicio", null, "m", Adm));
            Check("K3 actor con TAB: 51501 en Alta y en CambiarEstado (antes de mirar la version)", "51501|51501",
                  AltaError(@"SORIANA\u3", null, "m", @"SORIANA\ad" + (char)9 + "m") + "|" +
                  Error(() => CambiarEstado(id1, false, "m", @"SORIANA\ad" + (char)160 + "m", v1)));
            using (var cn = Abrir(Base))
                Check("K4 ni dbo inserta a mano una cuenta con TAB o NBSP (CHECK de la tabla): 547", "547|547",
                      Error(() => Exec(cn, "INSERT adm.GlpiUsuario (Usuario, Motivo, AltaPor) VALUES (N'SORIANA\\X' + NCHAR(9) + N'Y', N'm', N'SORIANA\\T_ADM')")) + "|" +
                      Error(() => Exec(cn, "INSERT adm.GlpiUsuario (Usuario, Motivo, AltaPor) VALUES (N'SORIANA\\X' + NCHAR(160) + N'Y', N'm', N'SORIANA\\T_ADM')")));
            var jose = @"SORIANA\jos" + (char)0xE9;
            var nandu = @"SORIANA\" + (char)0xF1 + "and" + (char)0xFA;
            var validas = new[] { @"SORIANA\t_andresvr", @"SORIANA\juan.perez", @"SORIANA\a-b_c$", "OTRODOM\\x1", jose, nandu };
            Check("K5 formatos validos siguen funcionando (punto, guion, $, otro dominio, acentos, enie)",
                  string.Join(",", Enumerable.Repeat("sin error", validas.Length).ToArray()) + "|8",
                  string.Join(",", validas.Select(u => AltaError(u, null, "m", Adm)).ToArray()) + "|" + Cuenta("adm.GlpiUsuario"));
            Check("K6 acentos y enie se guardan en mayusculas y se autorizan", "True|True|True",
                  (Uno("SELECT COUNT(*) FROM adm.GlpiUsuario WHERE Usuario COLLATE Latin1_General_BIN2 = N'SORIANA\\JOS' + NCHAR(201)") == "1") + "|" +
                  Autorizado(jose) + "|" + Autorizado(nandu.ToUpperInvariant()));
            Check("K7 ninguna cuenta guardada tiene caracteres de control o NBSP", "0",
                  Uno("SELECT COUNT(*) FROM adm.GlpiUsuario WHERE PATINDEX(N'%[' + NCHAR(0) + N'-' + NCHAR(31) + NCHAR(127) + N'-' + NCHAR(160) + N']%', Usuario COLLATE Latin1_General_BIN2) > 0"));

            // ---------------- Z: autorizado ----------------
            Check("Z1 cuenta activa (otra capitalizacion y espacios): 1", "True", Autorizado(@" Soriana\USUARIO1  "));
            Check("Z2 desconocida, NULL, vacia, basura, 300 caracteres: 0", "False|False|False|False|False",
                  Autorizado(@"SORIANA\otro") + "|" + Autorizado(null) + "|" + Autorizado("") + "|" + Autorizado("x' OR 1=1 --") + "|" + Autorizado(new string('z', 300)));
            Check("Z3 ADM y MOD de dbo.UsuariosAdmin sin fila GLPI: 0 (ADM no opera GLPI automaticamente)", "False|False",
                  Autorizado(Adm) + "|" + Autorizado(@"SORIANA\t_mod"));

            // ---------------- D / R / C / E: estado y concurrencia ----------------
            var v2 = CambiarEstado(id1, false, "Ya no participa", @"SORIANA\t_mix", v1);
            Check("D1 desactivar con la version vigente: version nueva, inactiva, ModificadoPor, evento DESACTIVADO", "True|False|SORIANA\\T_MIX|DESACTIVADO|Ya no participa|2",
                  (v2 != null && Hex(v2) != Hex(v1)) + "|" +
                  Uno("SELECT Activo FROM adm.GlpiUsuario WHERE IdGlpiUsuario = " + id1) + "|" +
                  Uno("SELECT ModificadoPor FROM adm.GlpiUsuario WHERE IdGlpiUsuario = " + id1) + "|" +
                  Uno("SELECT TOP (1) Evento FROM adm.GlpiUsuarioEvento WHERE IdGlpiUsuario = " + id1 + " ORDER BY IdEvento DESC") + "|" +
                  Uno("SELECT TOP (1) Detalle FROM adm.GlpiUsuarioEvento WHERE IdGlpiUsuario = " + id1 + " ORDER BY IdEvento DESC") + "|" +
                  Uno("SELECT COUNT(*) FROM adm.GlpiUsuarioEvento WHERE IdGlpiUsuario = " + id1));
            Check("D2 inactiva: Autorizado = 0", "False", Autorizado(@"SORIANA\USUARIO1"));
            Check("D3 desactivar otra vez: 51508, sin evento nuevo", "51508|2",
                  Error(() => CambiarEstado(id1, false, "de nuevo", Adm, v2)) + "|" + Uno("SELECT COUNT(*) FROM adm.GlpiUsuarioEvento WHERE IdGlpiUsuario = " + id1));
            Check("D4 alta de una cuenta desactivada: 51504 (se reactiva, no se duplica)", "51504", AltaError(@"SORIANA\USUARIO1", null, "m", Adm));
            Check("C1 version vieja (otro ADM ya la cambio): 51507, sigue inactiva, sin evento, version igual", "51507|False|2|True",
                  Error(() => CambiarEstado(id1, true, "reactivar con version vieja", Adm, v1)) + "|" +
                  Uno("SELECT Activo FROM adm.GlpiUsuario WHERE IdGlpiUsuario = " + id1) + "|" +
                  Uno("SELECT COUNT(*) FROM adm.GlpiUsuarioEvento WHERE IdGlpiUsuario = " + id1) + "|" + (Hex(VersionDe(id1)) == Hex(v2)));
            Check("C2 version NULL: 51507", "51507", Error(() => CambiarEstado(id1, true, "m", Adm, null)));
            var v3 = CambiarEstado(id1, true, "Vuelve al equipo", Adm, v2);
            Check("R1 reactivar: evento REACTIVADO, Autorizado = 1, historia completa ALTA/DESACTIVADO/REACTIVADO", "REACTIVADO|True|ALTA,DESACTIVADO,REACTIVADO",
                  Uno("SELECT TOP (1) Evento FROM adm.GlpiUsuarioEvento WHERE IdGlpiUsuario = " + id1 + " ORDER BY IdEvento DESC") + "|" +
                  Autorizado(@"SORIANA\usuario1") + "|" +
                  Uno("SELECT STUFF((SELECT ',' + Evento FROM adm.GlpiUsuarioEvento WHERE IdGlpiUsuario = " + id1 + " ORDER BY IdEvento FOR XML PATH('')), 1, 1, '')"));
            Check("E1 cuenta inexistente: 51506; estado NULL: 51505; motivo vacio: 51503; actor invalido: 51501", "51506|51505|51503|51501",
                  Error(() => CambiarEstado(999999, false, "m", Adm, v3)) + "|" + Error(() => CambiarEstado(id1, null, "m", Adm, v3)) + "|" +
                  Error(() => CambiarEstado(id1, false, " ", Adm, v3)) + "|" + Error(() => CambiarEstado(id1, false, "m", "nadie", v3)));

            // Dos ADM desactivando a la vez con la misma version: gana uno.
            var errores2 = new string[2];
            var hilos2 = Enumerable.Range(0, 2).Select(i => new Thread(() => { errores2[i] = Error(() => CambiarEstado(id1, false, "carrera " + i, Adm, v3)); })).ToList();
            hilos2.ForEach(t => t.Start()); hilos2.ForEach(t => t.Join());
            Check("C3 dos cambios simultaneos con la misma version: 1 gana, el otro 51507 o 51508; 1 solo evento nuevo", "1|1|4",
                  errores2.Count(e => e == "sin error") + "|" + errores2.Count(e => e == "51507" || e == "51508") + "|" +
                  Uno("SELECT COUNT(*) FROM adm.GlpiUsuarioEvento WHERE IdGlpiUsuario = " + id1));

            var errores8 = new string[8];
            var hilos8 = Enumerable.Range(0, 8).Select(i => new Thread(() => { errores8[i] = AltaError(@"SORIANA\simultanea", null, "hilo " + i, Adm); })).ToList();
            hilos8.ForEach(t => t.Start()); hilos8.ForEach(t => t.Join());
            Check("C4 8 altas simultaneas de la misma cuenta: 1 fila, 1 evento, 7 x 51504", "1|1|7",
                  Uno("SELECT COUNT(*) FROM adm.GlpiUsuario WHERE Usuario = N'SORIANA\\SIMULTANEA'") + "|" +
                  Uno("SELECT COUNT(*) FROM adm.GlpiUsuarioEvento AS e JOIN adm.GlpiUsuario AS g ON g.IdGlpiUsuario = e.IdGlpiUsuario WHERE g.Usuario = N'SORIANA\\SIMULTANEA'") + "|" +
                  errores8.Count(e => e == "51504"));

            // ---------------- T: atomicidad ----------------
            // Se fuerza que el INSERT del evento falle (CHECK temporal) y se
            // comprueba que la fila tampoco cambio: la bitacora no puede faltar.
            using (var cn = Abrir(Base)) Exec(cn, "ALTER TABLE adm.GlpiUsuarioEvento ADD CONSTRAINT CK_Prueba_Falla CHECK (Actor <> N'SORIANA\\FALLA');");
            var filasAntes = Cuenta("adm.GlpiUsuario");
            var vAntes = VersionDe(id1);
            Check("T1 alta cuyo evento falla: 547 y sin fila", "547|" + filasAntes + "|0",
                  AltaError(@"SORIANA\atomica", null, "m", @"SORIANA\falla") + "|" + Cuenta("adm.GlpiUsuario") + "|" +
                  Uno("SELECT COUNT(*) FROM adm.GlpiUsuario WHERE Usuario = N'SORIANA\\ATOMICA'"));
            var vActual = VersionDe(id1);
            var activoAntes = Uno("SELECT Activo FROM adm.GlpiUsuario WHERE IdGlpiUsuario = " + id1);
            Check("T2 cambio de estado cuyo evento falla: 547, Activo y version sin cambio", "547|" + activoAntes + "|True",
                  Error(() => CambiarEstado(id1, activoAntes != "True", "m", @"SORIANA\falla", vActual)) + "|" +
                  Uno("SELECT Activo FROM adm.GlpiUsuario WHERE IdGlpiUsuario = " + id1) + "|" + (Hex(VersionDe(id1)) == Hex(vActual)));
            using (var cn = Abrir(Base)) Exec(cn, "ALTER TABLE adm.GlpiUsuarioEvento DROP CONSTRAINT CK_Prueba_Falla;");
            Check("T3 sin transaccion abierta tras los errores (sesion del sitio)", "0", ((Func<string>)(() =>
            {
                using (var cn = ComoSitio())
                {
                    // Duplicado en la MISMA conexion: el CATCH del procedimiento
                    // debe cerrar su transaccion antes de relanzar.
                    try
                    {
                        using (var c = Proc(cn, "adm.usp_GlpiUsuario_Alta"))
                        {
                            c.Parameters.AddWithValue("@Usuario", @"SORIANA\USUARIO1");
                            c.Parameters.AddWithValue("@Nombre", DBNull.Value);
                            c.Parameters.AddWithValue("@Motivo", "dup");
                            c.Parameters.AddWithValue("@Actor", Adm);
                            c.Parameters.Add("@IdGlpiUsuario", SqlDbType.Int).Direction = ParameterDirection.Output;
                            c.Parameters.Add("@Version", SqlDbType.Binary, 8).Direction = ParameterDirection.Output;
                            c.ExecuteNonQuery();
                        }
                    }
                    catch (SqlException) { }
                    using (var c = new SqlCommand("SELECT @@TRANCOUNT", cn)) return Convert.ToString(c.ExecuteScalar());
                }
            }))());

            // ---------------- P: cuenta del sitio ----------------
            var directo = new List<string>();
            foreach (var sql in new[] {
                "INSERT adm.GlpiUsuario (Usuario, Motivo, AltaPor) VALUES (N'SORIANA\\MANO', N'm', N'SORIANA\\X')",
                "UPDATE adm.GlpiUsuario SET Activo = 1",
                "DELETE adm.GlpiUsuario WHERE IdGlpiUsuario = " + id1,
                "INSERT adm.GlpiUsuarioEvento (IdGlpiUsuario, Evento, Actor, Detalle) VALUES (" + id1 + ", 'ALTA', N'X', N'm')",
                "UPDATE adm.GlpiUsuarioEvento SET Detalle = N'editado'",
                "DELETE adm.GlpiUsuarioEvento" })
            {
                using (var cn = ComoSitio()) directo.Add(Error(() => Exec(cn, sql)));
            }
            Check("P1 como PROACTIVANETAD NO escribe ninguna de las dos tablas a mano (229 x 6)", "229,229,229,229,229,229", string.Join(",", directo.ToArray()));
            int filasListar = 0, eventosListar = 0;
            using (var cn = ComoSitio()) using (var c = Proc(cn, "adm.usp_GlpiUsuario_Listar"))
            {
                c.Parameters.AddWithValue("@IdGlpiUsuario", id1);
                using (var r = c.ExecuteReader())
                {
                    while (r.Read()) filasListar++;
                    if (r.NextResult()) while (r.Read()) eventosListar++;
                }
            }
            int todas = 0;
            using (var cn = ComoSitio()) using (var c = Proc(cn, "adm.usp_GlpiUsuario_Listar"))
            using (var r = c.ExecuteReader()) { while (r.Read()) todas++; if (r.NextResult()) todas = -1; }
            Check("P2 Listar como sitio: con id 1 fila + historia (4 eventos); sin id todas las cuentas y sin segundo resultado", "1|4|" + Cuenta("adm.GlpiUsuario"),
                  filasListar + "|" + eventosListar + "|" + todas);
            using (var cn = Abrir(Base))
                Check("P3 ni dbo puede borrar una cuenta con historia (FK): 547", "547", Error(() => Exec(cn, "DELETE adm.GlpiUsuario WHERE IdGlpiUsuario = " + id1)));

            Check("U1 dbo.UsuariosAdmin sin cambios tras todas las operaciones", true, HuellaUsuariosAdmin() == adminAntes);

            // ---------------- B: rollback ----------------
            using (var cn = Abrir(Base))
            {
                Check("B1 rollback con datos: se niega y no quita nada", "True|6", LotesError(cn, rb49).Contains("Se perderian") + "|" + Objetos49());
                Exec(cn, "EXEC sys.sp_set_session_context N'rollback_49_perder_glpi_usuarios', N'SI:" + Cuenta("adm.GlpiUsuario") + "';");
                Check("B2 rollback con la bandera SI:<cuentas>: DESHECHA, 0 objetos, bandera borrada", "sin error|0|NULL",
                      LotesError(cn, rb49) + "|" + Objetos49() + "|" + Contexto(cn, "rollback_49_perder_glpi_usuarios"));
            }
            Check("B3 base igual que antes de sql/49 (objetos y permisos), adm.usp_Previo y dbo.UsuariosAdmin intactos", "True|1|True",
                  (HuellaBase() == huellaAntes) + "|" + Uno("SELECT CASE WHEN OBJECT_ID('adm.usp_Previo') IS NULL THEN 0 ELSE 1 END") + "|" + (HuellaUsuariosAdmin() == adminAntes));
            using (var cn = Abrir(Base))
            {
                Check("B4 reaplicar tras el rollback: aplica, tablas vacias", "sin error|0", LotesError(cn, sql49) + "|" + Cuenta("adm.GlpiUsuario"));
                Check("B5 rollback sin filas no necesita bandera; la base vuelve a ser la de antes", "sin error|True", LotesError(cn, rb49) + "|" + (HuellaBase() == huellaAntes));
            }
        }
        catch (Exception ex)
        {
            fallos++;
            Console.WriteLine("ERROR  " + ex);
        }
        finally
        {
            try { Borrar(Base); Borrar(guarda); } catch (Exception ex) { Console.WriteLine("No se pudo borrar la base de prueba: " + ex.Message); }
        }
        Console.WriteLine(pasados + " pasaron, " + fallos + " fallaron");
        Console.WriteLine(fallos == 0 ? "OK: todo paso" : "FALLOS: " + fallos);
        return fallos == 0 ? 0 : 1;
    }
}
