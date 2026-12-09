// Prueba de INTEGRACION de sql/52_incidentes_historico.sql (+ _rollback)
// contra bases DESECHABLES de SQL Server LocalDB. Crea GestionAdminPrueba_Hist<n>
// (exenta de aprobacion, como toda base de prueba) e IncHistGuarda<n> (sin la
// exencion, para la guarda), aplica sql/51 y 51P y arma crit.Incidente y
// crit.TicketMA con las columnas y tipos que dio diag_crit_historico.sql en QA
// (2026-12-07). Borra ambas al final. Nunca toca la VM, QA ni Tickets_Proactivanet.
//
// La cuenta del sitio es db_datareader + db_datawriter como en la VM, y ademas
// tiene DENY SELECT sobre el esquema crit: asi la prueba demuestra que el
// historico lee por la cadena de propietarios y no por un permiso de lectura.
//
// Casos (prefijo del rotulo):
//   G  guarda: sin aprobar, sin sql/51, sin crit, columna con otro tipo,
//      dueno distinto de dbo, reaplicar.
//   F  instalacion: 2 procedimientos, 23 objetos en inc, 51R se niega.
//   P  permisos: el sitio no lee crit directo; los procedimientos si.
//   A  acceso: sin rol o con rol inactivo, 51601; cualquier rol activo, si.
//   L  lista: anulados fuera, limites del periodo, sin fecha contada aparte,
//      orden, busqueda literal y solo en columnas de identificacion, topes.
//   D  detalle: sin Original/Huella ni datos del cargador; tickets ligados;
//      anulado o inexistente = 51620.
//   T  fechas: salen exactamente como estan guardadas.
//   X  rollback: quita solo lo de 52; se niega si no esta; se puede reaplicar.
//
// Compilar (C# 5) y correr con cwd = raiz del repo:
//   csc /nologo /out:IncidentesHistoricoSqlLocalDbSmoke.exe /r:System.dll /r:System.Data.dll tools\tests\IncidentesHistoricoSqlLocalDbSmoke.cs
using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;

public static class IncidentesHistoricoSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    const string Admin = @"SORIANA\T_ADMIN1";
    const string Lector = @"SORIANA\T_LECTOR";
    const string Inactivo = @"SORIANA\T_INACTIVO";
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
    static void Lotes(SqlConnection cn, string sql)
    {
        foreach (var lote in Regex.Split(sql, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
            if (lote.Trim().Length > 0) Exec(cn, lote);
    }
    // Primer error (numero:mensaje) o "sin error"; cierra lo que el script dejo abierto.
    static string Script(string db, string archivo, string aprobar)
    {
        var sql = File.ReadAllText(Path.Combine("sql", archivo));
        using (var cn = Abrir(db))
        {
            if (aprobar != null) Exec(cn, "EXEC sys.sp_set_session_context N'aprobar_migracion', N'" + aprobar + "';");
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

    // crit.* tal como lo describio diag_crit_historico.sql en QA (nombres,
    // tipos y largos; los largos de sys.columns son bytes: nvarchar(n) = 2n).
    // Sin las restricciones CHECK del cargador: no se conocen y 52 no las lee.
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

    static void Fila(SqlConnection cn, int id, string inicio, bool anulado, string tienda, string descripcion)
    {
        using (var c = new SqlCommand(
            "INSERT crit.Incidente (IncidenteId, Fuente, Hoja, Fila, FechaInicio, FechaFin, Tienda, Descripcion, Original, Huella, " +
            " CreadoEn, CreadoPor, Anulado, Tipo, Categoria, Aplicacion, TicketPadreCodigo, HoraIncidente) " +
            "VALUES (@id, 'EXCEL', N'2026', @id, @ini, DATEADD(MINUTE, 30, @ini), @tienda, @desc, N'fila cruda', 0x01, " +
            " '2026-12-01T08:00:00', N'cargador', @anu, N'Caida', N'Red', N'POS', N'IM' + CONVERT(nvarchar(10), @id), " +
            " CONVERT(time(0), @ini))", cn))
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
        Crear(Base);
        using (var cn = Abrir(Base))
        {
            Exec(cn, "EXEC (N'CREATE SCHEMA adm AUTHORIZATION dbo');");
            Exec(cn, "CREATE USER [PROACTIVANETAD] WITHOUT LOGIN; ALTER ROLE db_datareader ADD MEMBER [PROACTIVANETAD]; " +
                     "ALTER ROLE db_datawriter ADD MEMBER [PROACTIVANETAD];");
        }
        Check("prep sql/51", "sin error", Script(Base, "51_incidentes.sql", null));
        Check("prep sql/51P", "sin error", Script(Base, "51_incidentes_permisos.sql", null));
        using (var cn = Abrir(Base))
        {
            Exec(cn, "EXEC sys.sp_set_session_context N'inc_inicializar_admin', N'" + Admin + "'; " +
                     "EXEC inc.usp_UsuarioRol_Inicializar @Usuario = N'" + Admin + "', @Nombre = N'Admin', @Motivo = N'prueba';");
            foreach (var u in new[] { Lector, Inactivo })
                Exec(cn, "DECLARE @i int, @v binary(8); EXEC inc.usp_UsuarioRol_Alta @Actor = N'" + Admin + "', @Usuario = N'" + u +
                         "', @Rol = 'LECTOR', @VeRestringidos = 0, @Nombre = NULL, @Motivo = N'prueba', @IdUsuarioRol = @i OUTPUT, @Version = @v OUTPUT;");
            Exec(cn, "UPDATE inc.UsuarioRol SET Activo = 0 WHERE Usuario = N'" + Inactivo + "';");
        }
    }

    static void Datos()
    {
        using (var cn = Abrir(Base))
        {
            Fila(cn, 1, "2026-03-10T10:00:00", false, "Tienda 0123 Monterrey", "Se cayo el POS; contraseña: Abc123");
            Fila(cn, 2, "2026-03-11T09:00:00", true, "Tienda anulada", null);
            Fila(cn, 3, null, false, "Sin fecha", null);
            Fila(cn, 4, "2026-02-28T23:59:59", false, "Antes del periodo", null);
            Fila(cn, 5, "2026-04-01T00:00:00", false, "Justo en Hasta", null);
            Fila(cn, 6, "2026-03-31T23:59:59", false, "Ultimo segundo", null);
            Fila(cn, 7, "2026-03-01T00:00:00", false, "Justo en Desde", null);
            Fila(cn, 8, "2026-03-15T12:00:00", false, "Tienda 50%_off [x]", null);
            for (var i = 0; i < 520; i++)
                Fila(cn, 1000 + i, new DateTime(2025, 6, 1).AddMinutes(i * 60).ToString("s", CultureInfo.InvariantCulture), false, "Masiva " + i, null);
            Exec(cn, "INSERT crit.TicketMA (CodigoTicket, FechaRegistro, Tienda, IncidenteId, Motivo, MotivoTienda, SinContacto, CargaId) VALUES " +
                     "(N'S2L-1', '2026-03-10T10:05:00', 123, 1, 'servidor', 'servidor', 0, 1), " +
                     "(N'S2L-2', '2026-03-10T10:07:00', 123, 1, 'servidor', 'servidor', 1, 1), " +
                     "(N'S2L-3', '2026-03-11T09:00:00', 9, 2, 'red', 'red', 0, 1);");
            Exec(cn, "DENY SELECT ON SCHEMA::crit TO [PROACTIVANETAD];");
        }
    }

    // ------------------------------------------------ llamadas como el sitio
    static DataSet Resultado;
    // Numero de error SQL, o "ok" (y Resultado con los conjuntos).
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
    static string Listar(string actor, string desde, string hasta, string texto, int? maximo)
    {
        return Llamar("inc.usp_Historico_Listar", delegate (SqlCommand c)
        {
            c.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor;
            c.Parameters.Add("@Desde", SqlDbType.Date).Value = desde == null ? (object)DBNull.Value : DateTime.Parse(desde, CultureInfo.InvariantCulture);
            c.Parameters.Add("@Hasta", SqlDbType.Date).Value = hasta == null ? (object)DBNull.Value : DateTime.Parse(hasta, CultureInfo.InvariantCulture);
            c.Parameters.Add("@Texto", SqlDbType.NVarChar, 4000).Value = (object)texto ?? DBNull.Value;
            if (maximo.HasValue) c.Parameters.Add("@Maximo", SqlDbType.Int).Value = maximo.Value;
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
    static string Ids()
    {
        var ids = new List<string>();
        foreach (DataRow r in Resultado.Tables[0].Rows) ids.Add(Convert.ToString(r["IncidenteId"], CultureInfo.InvariantCulture));
        return string.Join(",", ids);
    }
    static object Resumen(string col) { return Resultado.Tables[1].Rows[0][col]; }
    static string LeerCritDirecto()
    {
        try { using (var cn = Abrir(Base)) Exec(cn, "EXECUTE AS USER = N'PROACTIVANETAD'; SELECT TOP 1 * FROM crit.Incidente;"); return "ok"; }
        catch (SqlException ex) { return ex.Number.ToString(CultureInfo.InvariantCulture); }
    }

    // ---------------------------------------------------------------- casos
    public static int Main()
    {
        var n = DateTime.Now.Ticks % 100000;
        Base = "GestionAdminPrueba_Hist" + n;
        Guarda = "IncHistGuarda" + n;
        try
        {
            // G sin aprobar: una base sin la exencion de prueba.
            Crear(Guarda);
            Contiene("G1 sin aprobar se niega", "SIN APROBAR", Script(Guarda, "52_incidentes_historico.sql", null));
            Contiene("G2 aprobada pero sin sql/51 se niega", "sql/51 no esta aplicada", Script(Guarda, "52_incidentes_historico.sql", "52"));
            Contiene("G3 rollback sin aprobar se niega", "SIN APROBAR", Script(Guarda, "52_incidentes_historico_rollback.sql", null));

            Preparar();
            Contiene("G4 sin crit se niega", "falta crit.Incidente", Script(Base, "52_incidentes_historico.sql", null));
            Exec(Base, Crit);
            Exec(Base, "ALTER TABLE crit.Incidente ALTER COLUMN DuracionMin bigint NULL;");
            Contiene("G5 columna con otro tipo se niega", "1 columnas de crit", Script(Base, "52_incidentes_historico.sql", null));
            Exec(Base, "ALTER TABLE crit.Incidente ALTER COLUMN DuracionMin int NULL;");
            Exec(Base, "CREATE USER [OtroDueno] WITHOUT LOGIN; ALTER AUTHORIZATION ON SCHEMA::crit TO [OtroDueno];");
            Contiene("G6 crit con otro dueno se niega", "no son de dbo", Script(Base, "52_incidentes_historico.sql", null));
            Exec(Base, "ALTER AUTHORIZATION ON SCHEMA::crit TO [dbo];");
            Exec(Base, "ALTER AUTHORIZATION ON OBJECT::crit.TicketMA TO [OtroDueno];");
            Contiene("G7 tabla de crit con otro dueno se niega", "no son de dbo", Script(Base, "52_incidentes_historico.sql", null));
            Exec(Base, "ALTER AUTHORIZATION ON OBJECT::crit.TicketMA TO SCHEMA OWNER;");
            Check("G8 nada se creo en los intentos fallidos", "21", Uno("SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U','P','IF')"));

            Datos();
            Check("F1 aplica", "sin error", Script(Base, "52_incidentes_historico.sql", null));
            Check("F2 dos procedimientos nuevos, 23 objetos en inc", "23", Uno("SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U','P','IF')"));
            Contiene("F3 reaplicar se niega", "ya existen 2", Script(Base, "52_incidentes_historico.sql", null));
            Contiene("F4 el rollback de 51 se niega mientras exista 52", "no son de sql/51", Script(Base, "51_incidentes_rollback.sql", null));
            Check("F5 crit intacto", "528", Uno("SELECT COUNT(*) FROM crit.Incidente"));

            // P: DENY SELECT sobre crit para el sitio; aun asi el procedimiento lee.
            Check("P1 el sitio no lee crit directo", "229", LeerCritDirecto());
            Check("P2 el procedimiento si (cadena de propietarios)", "ok", Listar(Lector, "2026-03-01", "2026-04-01", null, null));

            Check("A1 sin rol", "51601", Listar(Nadie, "2026-03-01", "2026-04-01", null, null));
            Check("A2 rol inactivo", "51601", Listar(Inactivo, "2026-03-01", "2026-04-01", null, null));
            Check("A3 detalle sin rol", "51601", Detalle(Nadie, 1));
            Check("A4 actor vacio", "51601", Listar("", "2026-03-01", "2026-04-01", null, null));
            Check("A5 ADMIN tambien", "ok", Listar(Admin, "2026-03-01", "2026-04-01", null, null));

            Listar(Lector, "2026-03-01", "2026-04-01", null, null);
            Check("L1 periodo: Desde incluido, Hasta excluido, sin anulados, mas reciente primero", "6,8,1,7", Ids());
            Check("L2 total", "4", Resumen("Total"));
            Check("L3 sin fecha contada aparte", "1", Resumen("SinFecha"));
            Check("L4 tickets ligados", "2", Resultado.Tables[0].Select("IncidenteId = 1")[0]["TicketsMA"]);
            Check("L5 la lista no trae texto libre", "False", Resultado.Tables[0].Columns.Contains("Descripcion") || Resultado.Tables[0].Columns.Contains("Solucion"));
            Listar(Lector, "2026-03-01", "2026-04-01", "monterrey", null);
            Check("L6 busca en la tienda", "1", Ids());
            Listar(Lector, "2026-03-01", "2026-04-01", "Abc123", null);
            Check("L7 NO busca en la descripcion (no deja adivinar contraseñas)", "", Ids());
            Listar(Lector, "2026-03-01", "2026-04-01", "%", null);
            Check("L8 % es literal", "8", Ids());
            Listar(Lector, "2026-03-01", "2026-04-01", "_off", null);
            Check("L9 _ es literal", "8", Ids());
            Listar(Lector, "2026-03-01", "2026-04-01", "[x]", null);
            Check("L10 [ es literal", "8", Ids());
            Listar(Lector, "2026-03-01", "2026-04-01", "   ", null);
            Check("L11 texto en blanco = sin filtro", "4", Resumen("Total"));
            Check("L12 periodo de 401 dias", "51640", Listar(Lector, "2025-03-01", "2026-04-06", null, null));
            Check("L13 periodo de 400 dias", "ok", Listar(Lector, "2025-02-24", "2026-03-31", null, null));
            Check("L14 fin = inicio", "51640", Listar(Lector, "2026-03-01", "2026-03-01", null, null));
            Check("L15 sin inicio", "51640", Listar(Lector, null, "2026-03-01", null, null));
            Check("L16 texto de 101", "51641", Listar(Lector, "2026-03-01", "2026-04-01", new string('a', 101), null));
            Listar(Lector, "2025-06-01", "2025-07-01", null, null);
            Check("L17 tope de 500 filas", "500", Resultado.Tables[0].Rows.Count);
            Check("L18 el total cuenta todas", "520", Resumen("Total"));
            Listar(Lector, "2025-06-01", "2025-07-01", null, 10);
            Check("L19 maximo menor", "10", Resultado.Tables[0].Rows.Count);
            Listar(Lector, "2025-06-01", "2025-07-01", null, 9999);
            Check("L20 maximo mayor a 500 = 500", "500", Resultado.Tables[0].Rows.Count);
            Listar(Lector, "2025-06-01", "2025-07-01", null, 0);
            Check("L21 maximo 0 = 500", "500", Resultado.Tables[0].Rows.Count);

            Check("D1 detalle", "ok", Detalle(Lector, 1));
            var cols = Resultado.Tables[0].Columns;
            Check("D2 sin Original, Huella, anulacion ni cargador", "False",
                  cols.Contains("Original") || cols.Contains("Huella") || cols.Contains("Anulado") || cols.Contains("MotivoAnulacion")
                  || cols.Contains("CreadoPor") || cols.Contains("CargaId"));
            Check("D3 trae el texto tal cual (taparlo es del sitio)", "Se cayo el POS; contraseña: Abc123", Resultado.Tables[0].Rows[0]["Descripcion"]);
            Check("D4 tickets del registro", "S2L-1,S2L-2", Resultado.Tables[1].Rows[0]["CodigoTicket"] + "," + Resultado.Tables[1].Rows[1]["CodigoTicket"]);
            Check("D5 anulado = no existe", "51620", Detalle(Lector, 2));
            Check("D6 inexistente", "51620", Detalle(Lector, 999));

            Detalle(Lector, 1);
            Check("T1 FechaInicio sin conversion", "2026-03-10T10:00:00",
                  ((DateTime)Resultado.Tables[0].Rows[0]["FechaInicio"]).ToString("s", CultureInfo.InvariantCulture));
            Check("T2 sin Kind (no se marca UTC ni local)", "Unspecified", ((DateTime)Resultado.Tables[0].Rows[0]["FechaInicio"]).Kind);
            Listar(Lector, "2026-03-01", "2026-04-01", null, null);
            Check("T3 en la lista igual", "2026-03-31T23:59:59",
                  ((DateTime)Resultado.Tables[0].Rows[0]["FechaInicio"]).ToString("s", CultureInfo.InvariantCulture));

            Check("X1 rollback", "sin error", Script(Base, "52_incidentes_historico_rollback.sql", null));
            Check("X2 inc vuelve a 21 objetos", "21", Uno("SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U','P','IF')"));
            Check("X3 crit intacto", "528", Uno("SELECT COUNT(*) FROM crit.Incidente"));
            Check("X4 el sitio ya no tiene historico", "2812", Listar(Lector, "2026-03-01", "2026-04-01", null, null));
            Contiene("X5 rollback otra vez se niega", "hay 0 de 2", Script(Base, "52_incidentes_historico_rollback.sql", null));
            Check("X6 se puede reaplicar", "sin error", Script(Base, "52_incidentes_historico.sql", null));
        }
        catch (Exception ex)
        {
            fallos++;
            Console.WriteLine("FAIL  excepcion: " + ex);
        }
        finally
        {
            try { Borrar(Base); Borrar(Guarda); } catch (Exception ex) { Console.WriteLine("aviso: no se borraron las bases de prueba: " + ex.Message); }
        }
        Console.WriteLine(fallos == 0 ? "OK " + pasados : fallos + " FALLOS (" + pasados + " PASS)");
        return fallos == 0 ? 0 : 1;
    }
}
