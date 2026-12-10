// Prueba de INTEGRACION de sql/66_problem_rca.sql (+ _rollback) y de su uso
// desde el sitio (App_Code/RcaProblem.cs, RevisionSolicitudesIniciativa.cs,
// GestionIniciativaAdminService.cs) contra bases DESECHABLES de LocalDB:
// crea GestionAdminPrueba_R66<n>, aplica la replica, el cargador 174bb51,
// las vistas del backend y la cadena 18-32 + 43 (como QA), corre los casos
// y BORRA las bases. Nunca toca QA.
//
//   G  migracion: sin aprobar se niega; rollback antes de aplicar se niega;
//      una columna con RCA en el nombre la detiene; aplicar = APLICADA con
//      la huella fijada; las filas viejas quedan IGUALES (RCA NULL, 'Si',
//      'No', 'SI ') y RCA_Explicacion NULL; volver a aplicar se niega.
//   L  Problem viejos: RCA NULL se lee como null y es editable; 'SI ' se
//      reconoce como Si; corregirlo a Si guarda la grafia 'Si'.
//   A  aprobar una Nueva solicitud PRB con RCA (como la cuenta del sitio):
//      Si; No con motivo; No sin motivo; protegida y sellada; reintento no
//      reescribe; Crear falla (Estado inventado) = nada queda y sube 51013;
//      GuardarRca falla (tipo ADO) = nada queda, sube 51805, sigue ENVIADA.
//   C  Crear de Administracion (GestionIniciativaAdminService.Guardar con
//      la cadena del sitio): PRB con Si y con No + motivo; PRB sin RCA
//      (sitio sin RCA) sigue creando; ADO con RCA = 51805 y no queda alta.
//   E  editar un Problem existente: registrar, cambiar a No con motivo,
//      cambiar solo el motivo, mismo valor = sin cambio ni sello; Si borra
//      el motivo; Cerrado (y ' cerrado ') = 51806 sin tocar nada; otro
//      Estado (Cancelado, NULL) se edita; no PRB = 51805; inexistente =
//      51804; sin usuario 51801; valor raro 51802; motivo > 2000 51803.
//      Otras columnas de dbo.Problem no cambian.
//   P  permisos: la cuenta del sitio (EXECUTE AS PROACTIVANETAD) guarda por
//      el procedimiento pero NO puede escribir adm.IniciativaProtegida a mano.
//   B  rollback: se niega con motivos guardados; con rollback66_tirar_motivos
//      quita columna y procedimiento, deja los Si / No; volver a aplicar.
//
// Uso: cwd = raiz del repo. Compilar (PowerShell):
//   $csc = "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
//   & $csc /nologo /out:<scratch>\R66.exe /r:System.dll /r:System.Core.dll /r:System.Data.dll `
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll /r:System.Xml.dll `
//       App_Code\*.cs tools\tests\ProblemRcaSqlLocalDbSmoke.cs
//   <scratch>\R66.exe          # escribe su .exe.config y se relanza

using System;
using System.Collections.Generic;
using System.Data.SqlClient;
using System.Diagnostics;
using System.IO;
using System.Text.RegularExpressions;

public static class ProblemRcaSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    const string Backend = @"..\backend_admin_persistencia";
    const string ADM = @"SORIANA\t_adm";
    // Huella de adm.usp_Problem_GuardarRca fijada en sql/66 (la misma regla
    // de 20-43: SHA2_256 sin espacios, tabs ni saltos de linea).
    static string Huella66;
    static readonly DateTime Hoy = new DateTime(2026, 12, 10);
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
    static void Exec(string sql) { using (var cn = Abrir(Base)) Exec(cn, sql); }
    static string Uno(string sql)
    {
        using (var cn = Abrir(Base)) using (var c = new SqlCommand(sql, cn) { CommandTimeout = 120 })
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
    // El resultado de un script: el SELECT final (APLICADA / DESHECHA) o el error.
    static string Script(string db, string sql, string contexto)
    {
        using (var cn = Abrir(db))
        {
            if (contexto != null) Exec(cn, contexto);
            string ultimo = "sin resultado";
            try
            {
                foreach (var lote in Regex.Split(sql, @"^\s*GO\s*$", RegexOptions.Multiline | RegexOptions.IgnoreCase))
                {
                    if (lote.Trim().Length == 0) continue;
                    using (var c = new SqlCommand(lote, cn) { CommandTimeout = 120 })
                    using (var rd = c.ExecuteReader())
                    {
                        do { while (rd.Read()) if (rd.FieldCount >= 2) ultimo = Convert.ToString(rd.GetValue(1)); }
                        while (rd.NextResult());
                    }
                }
                return ultimo;
            }
            catch (SqlException ex) { return ex.Number + ":" + ex.Message; }
            finally { Exec(cn, "SET NOEXEC OFF; IF @@TRANCOUNT > 0 ROLLBACK;"); }
        }
    }
    static string Leer(params string[] ruta) { return File.ReadAllText(Path.Combine(ruta)); }
    static void Borrar(string db)
    {
        using (var m = Abrir("master"))
            Exec(m, "IF DB_ID(N'" + db + "') IS NOT NULL BEGIN ALTER DATABASE [" + db + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + db + "]; END");
    }
    static string Error(Action a)
    {
        try { a(); return "sin error"; }
        catch (ErrorRca ex) { return ex.Numero.ToString(); }
        catch (ErrorRevisionSolicitudIniciativa ex) { return ex.Numero.ToString(); }
        catch (ErrorEscrituraGestionAdmin ex) { return ex.Numero.ToString(); }
        catch (SqlException ex) { return ex.Number.ToString(); }
    }

    const string HashDe =
        "SELECT CONVERT(varchar(70), HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(OBJECT_DEFINITION(OBJECT_ID(N'{0}', N'P')), " +
        "N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'')), 1)";

    // RCA | motivo | protegida (Motivo) | sello
    static string Rca(string codigo)
    {
        return Uno("SELECT CONCAT_WS('|', ISNULL(p.RCA, 'NULL'), ISNULL(p.RCA_Explicacion, 'NULL'), ISNULL(i.Motivo, 'sin proteger'), " +
                   "CASE WHEN i.UltimoCambioUtc IS NULL THEN 'sin sello' ELSE i.UltimoCambioUsuario END) " +
                   "FROM dbo.Problem AS p LEFT JOIN adm.IniciativaProtegida AS i ON i.Codigo = p.Codigo WHERE p.Codigo = N'" + codigo + "'");
    }
    // Todo lo demas de la fila: no debe moverse al guardar el RCA.
    static string Resto(string codigo)
    {
        return Uno("SELECT CONVERT(varchar(20), BINARY_CHECKSUM(Codigo, TipoIniciativa, Titulo, Descripcion, Estado, Subestado, OwnerProblem, " +
                   "OwnerServicio, Observaciones, FechaAnalisis, FechaSolucion, FechaCierre, VigenteEnOrigen, VolumetriaOriginal)) FROM dbo.Problem WHERE Codigo = N'" + codigo + "'");
    }
    static bool GuardarSitio(string codigo, string valor, string explicacion, string usuario = ADM)
    {
        return new AlmacenRcaProblemSql(ComoSitio).Guardar(codigo, new CapturaRca { Valor = valor, Explicacion = explicacion }, usuario);
    }
    static RevisorSolicitudesIniciativaSql Revisor() { return new RevisorSolicitudesIniciativaSql(ComoSitio); }
    static LectorSolicitudesIniciativaSql Lector() { return new LectorSolicitudesIniciativaSql(ComoSitio); }
    static int Solicitud(string tipo, string titulo)
    {
        return new AlmacenSolicitudesSql(ComoSitio).Crear(new AltaSolicitud
        {
            Cuenta = @"SORIANA\andresvr", Token = Guid.NewGuid(), Tipo = tipo, Po = "Jesus Campa Morones", So = "SO 1",
            Categoria = "/A/Cat 1", Director = "Dir 1", Titulo = titulo, Descripcion = "Desc " + titulo, Observaciones = "Obs " + titulo,
            Volumetria = 10, Pct = 0.0100m, RcaExtension = "PDF",
            SolicitanteNombre = "Andres Vera Rios", SolicitanteCorreo = "andresvr@soriana.com", ProductOwnerCorreo = "jesuscamor@soriana.com",
        }).Numero.Valor;
    }
    static PlanCrearAdmin PlanSolicitud(int numero, string estado)
    {
        var p = AprobacionIniciativa.Peticion(Lector().Detalle(numero), estado);
        return PlanificadorGestionAdmin.Crear(p, new ResultadoGestionAdmin { Accion = "crear", CatalogoRevisado = true }, Hoy);
    }
    static PlanCrearAdmin PlanAlta(string tipo, string titulo)
    {
        var p = PeticionCrearAdmin.Una(tipo, "/A/Cat 2", "1");
        p.Titulo = titulo;
        p.TipoIniciativa = TiposPorPrefijo.Clasificacion(tipo);
        p.TipoAgrupado = TiposPorPrefijo.Agrupacion(p.TipoIniciativa);
        return PlanificadorGestionAdmin.Crear(p, new ResultadoGestionAdmin { Accion = "crear", CatalogoRevisado = true }, Hoy);
    }
    static string Sol(int n) { return Uno("SELECT CONCAT_WS('|', Estado, ISNULL(CodigoIniciativa, 'sin codigo')) FROM adm.SolicitudIniciativa WHERE NumeroSolicitud = " + n); }
    static string Cuantos(string titulo) { return Uno("SELECT COUNT(*) FROM dbo.Problem WHERE Titulo = N'" + titulo + "'"); }

    static void Preparar(string db)
    {
        Borrar(db);
        using (var m = Abrir("master")) Exec(m, "CREATE DATABASE [" + db + "]");
        using (var cn = Abrir(db))
        {
            Lotes(cn, Leer("tools", "tests", "GestionAdminLocalDb_replica.sql"));
            Exec(cn, "CREATE USER [SORIANA_edgarrad] WITHOUT LOGIN; ALTER AUTHORIZATION ON SCHEMA::stg TO [SORIANA_edgarrad];");
            Lotes(cn, Leer("tools", "tests", "usp_CargarExperiencia_174bb51.sql"));
            Lotes(cn, File.ReadAllText(Path.Combine(Backend, "_origen", "vw_ProblemCategoria_38.sql")));
            Lotes(cn, File.ReadAllText(Path.Combine(Backend, "_origen", "vw_ProblemVencido_26.sql")));
            Lotes(cn, Leer("sql", "18_gestion_admin_persistencia.sql"));
            Lotes(cn, Leer("sql", "20_gestion_admin_duenos.sql"));
            Lotes(cn, Leer("sql", "21_gestion_admin_agrupacion_acentos.sql"));
            Lotes(cn, Leer("sql", "22_solicitudes_cambio.sql"));
            Exec(cn, "CREATE USER [PROACTIVANETAD] WITHOUT LOGIN; ALTER ROLE db_datareader ADD MEMBER [PROACTIVANETAD]; " +
                     "ALTER ROLE db_datawriter ADD MEMBER [PROACTIVANETAD]; GRANT EXECUTE ON SCHEMA::dbo TO [PROACTIVANETAD]; " +
                     "GRANT EXECUTE ON SCHEMA::adm TO [PROACTIVANETAD]; DENY INSERT, UPDATE, DELETE ON adm.IniciativaProtegida TO [PROACTIVANETAD];");
            Lotes(cn, Leer("sql", "22_solicitudes_cambio_permisos.sql"));
            Lotes(cn, Leer("sql", "23_cambios_recientes.sql"));
            Lotes(cn, Leer("sql", "26_gestion_admin_crear_volumetria.sql"));
            Lotes(cn, Leer("sql", "27_gestion_admin_crear_subestado.sql"));
            Lotes(cn, Leer("sql", "29_solicitud_iniciativa.sql"));
            Lotes(cn, Leer("sql", "31_solicitud_iniciativa_revision.sql"));
            Lotes(cn, Leer("sql", "32_solicitud_iniciativa_aprobar_crea.sql"));
            Lotes(cn, Leer("sql", "43_gestion_admin_crear_prefijo_alfanumerico.sql"));
            Exec(cn, @"
DELETE FROM dbo.CatPersona;
INSERT dbo.CatPersona (Nombre, Correo, VigenteEnOrigen) VALUES
 (N'Andres Vera Rios', N'andresvr@soriana.com', 1), (N'Jesus Campa Morones', N'jesuscamor@soriana.com', 1);
INSERT dbo.CatPrefijoProblem (Prefijo, Descripcion, ControlDeFecha) VALUES (N'PRB', N'Problem', 1), (N'ADO', N'Adopcion', 1);
INSERT dbo.Categorias (Id, RutaCompleta, VigenteEnOrigen) VALUES (N'c1', N'/A/Cat 1', 1), (N'c2', N'/A/Cat 2', 1);
-- Problem que ya existian (los carga el Excel): RCA como viene en QA.
INSERT dbo.Problem (Codigo, TipoIniciativa, Titulo, Estado, RCA, Descripcion, Observaciones) VALUES
 (N'PRB 2025-000001', N'Problem', N'Viejo sin RCA',      N'En An" + "á" + @"lisis', NULL,   N'd1', N'o1'),
 (N'PRB 2025-000002', N'Problem', N'Viejo con Si',       N'En Soluci" + "ó" + @"n', N'Si',  N'd2', N'o2'),
 (N'PRB 2025-000003', N'Problem', N'Viejo con No',       N'En Monitoreo', N'No',  N'd3', N'o3'),
 (N'PRB 2025-000004', N'Problem', N'Viejo grafia rara',  N'En Monitoreo', N'SI ', N'd4', N'o4'),
 (N'PRB 2025-000005', N'Problem', N'Viejo cerrado',      N'Cerrado',      NULL,   N'd5', N'o5'),
 (N'PRB 2025-000006', N'Problem', N'Viejo cerrado raro', N' cerrado ',    N'No',  N'd6', N'o6'),
 (N'PRB 2025-000007', N'Problem', N'Viejo cancelado',    N'Cancelado',    NULL,   N'd7', N'o7'),
 (N'PRB 2025-000008', N'Problem', N'Viejo sin estado',   NULL,            NULL,   N'd8', N'o8'),
 (N'ADO 2025-000001', N'Adopci" + "\u00f3" + @"n', N'Adopcion vieja', N'En Monitoreo', NULL, N'd9', N'o9');
-- Crear exige que la Clasificacion y la Agrupacion ya existan (51011 / 51012).
INSERT dbo.ProblemCategoria (Codigo, Categoria, TipoIniciativa, TipoAgrupado, PctDisminucion, VigenteEnOrigen) VALUES
 (N'PRB 2025-000002', N'/A/Cat 2', N'Problem', N'Problem', 0, 1),
 (N'ADO 2025-000001', N'/A/Cat 2', N'Adopci" + "\u00f3" + @"n', N'Adopci" + "\u00f3" + @"n', 0, 1);");
        }
    }

    public static int Main(string[] args)
    {
        if (!Directory.Exists(Backend))
        {
            Console.WriteLine("NO CORRIDO: falta ../backend_admin_persistencia (vistas del backend). Nada se dio por pasado.");
            return 2;
        }
        // GestionIniciativaAdminService abre con la cadena del sitio: se
        // escribe el .exe.config y la prueba se relanza para que .NET lo lea.
        var exe = Process.GetCurrentProcess().MainModule.FileName;
        if (Environment.GetEnvironmentVariable("R66_BASE") == null)
        {
            var db = "GestionAdminPrueba_R66" + (DateTime.Now.Ticks % 100000);
            File.WriteAllText(exe + ".config",
                "<?xml version=\"1.0\"?><configuration><connectionStrings><add name=\"TicketsProactivanet\" connectionString=\"" +
                Servidor + "Database=" + db + ";Pooling=false;\" /></connectionStrings></configuration>");
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Environment.CurrentDirectory };
            psi.EnvironmentVariables["R66_BASE"] = db;
            var p = Process.Start(psi);
            p.WaitForExit();
            File.Delete(exe + ".config");
            return p.ExitCode;
        }
        Base = Environment.GetEnvironmentVariable("R66_BASE");
        var otra = "R66Otra" + (DateTime.Now.Ticks % 100000);
        var sql66 = Leer("sql", "66_problem_rca.sql");
        var rb66 = Leer("sql", "66_problem_rca_rollback.sql");
        var m = Regex.Match(sql66, @"@h66 = (0x[0-9A-F]{64}) -- huella");
        Huella66 = m.Success ? m.Groups[1].Value : "(sin huella en el script)";
        try
        {
            Preparar(Base);

            // ---------------- G: migracion ----------------
            using (var mm = Abrir("master")) Exec(mm, "CREATE DATABASE [" + otra + "]");
            Check("G1 otra base sin aprobar: se niega", true, Script(otra, sql66, null).Contains("SIN APROBAR"));
            Check("G2 rollback antes de aplicar: se niega", true, Script(Base, rb66, null).Contains("no hay nada de sql/66"));
            var antes = Uno("SELECT CONVERT(varchar(20), CHECKSUM_AGG(BINARY_CHECKSUM(*))) FROM dbo.Problem");
            Exec("ALTER TABLE dbo.Problem ADD RCA_Fecha date NULL;");
            Check("G3 otra columna con RCA en el nombre: se niega", true, Script(Base, sql66, null).Contains("columna(s) con RCA"));
            Exec("ALTER TABLE dbo.Problem DROP COLUMN RCA_Fecha;");
            var aplicada = Script(Base, sql66, null);
            Check("G4 aplicar", "APLICADA", aplicada);
            var medida = Uno(string.Format(HashDe, "adm.usp_Problem_GuardarRca"));
            Check("G5 huella del procedimiento = la fijada en el script", Huella66, medida);
            Check("G6 columna nvarchar(2000) NULL",
                  "nvarchar|4000|1", Uno("SELECT CONCAT_WS('|', TYPE_NAME(system_type_id), max_length, is_nullable) FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.Problem') AND name = N'RCA_Explicacion'"));
            Check("G7 filas viejas iguales (sin la columna nueva)", antes,
                  Uno("SELECT CONVERT(varchar(20), CHECKSUM_AGG(BINARY_CHECKSUM(Codigo, Prefijo, TipoPrb, TipoIniciativa, Titulo, Descripcion, Estado, Subestado, Categoria, OwnerServicio, OwnerProblem, Gerencia, Direccion, Macroproceso, Proceso, Causa, Impacto, Prioridad, RCA, CuentaConWA, Observaciones, UltimoComentario, HistoricoComentarios, VolumetriaOriginal, VolumenUltimoMes, FechaCreacion, FechaEntregaPrb, FechaEntregaAnalisis, FechaAnalisis, FechaOriginalSolucion, FechaSolucion, FechaOriginalCierre, FechaCierre, NroCambioFechaAnalisis, NroCambioFechaSolucion, NroCambioFechaCierre, VigenteEnOrigen, FechaAltaDW, FechaUltimaCargaDW, HashFila))) FROM dbo.Problem"));
            Check("G8 RCA_Explicacion NULL en todas", "0", Uno("SELECT COUNT(*) FROM dbo.Problem WHERE RCA_Explicacion IS NOT NULL"));
            Check("G9 RCA de las viejas sin tocar", "NULL,Si,No,SI ,NULL,No,NULL,NULL,NULL",
                  Uno("SELECT STRING_AGG(ISNULL(RCA, 'NULL'), ',') WITHIN GROUP (ORDER BY CASE WHEN Codigo LIKE 'ADO%' THEN 1 ELSE 0 END, Codigo) FROM dbo.Problem"));
            Check("G10 volver a aplicar: ya aplicada", true, Script(Base, sql66, null).Contains("ya aplicada"));

            AlmacenRcaProblemSql.OlvidarParaPruebas();
            Check("G11 el sitio ve sql/66", true, new AlmacenRcaProblemSql(ComoSitio).Disponible());

            // ---------------- L: Problem viejos ----------------
            var lector = new AlmacenRcaProblemSql(ComoSitio);
            var l1 = lector.Leer("PRB 2025-000001");
            Check("L1 RCA NULL: rca y rca_valor null, editable", "||True", Convert.ToString(l1["rca"]) + "|" + Convert.ToString(l1["rca_valor"]) + "|" + l1["editable"]);
            var l4 = lector.Leer("PRB 2025-000004");
            Check("L2 'SI ' se reconoce como Si (se ensena como vino)", "SI |Si", l4["rca"] + "|" + l4["rca_valor"]);
            var l5 = lector.Leer("PRB 2025-000005");
            Check("L3 Cerrado: no editable, con motivo", "False|True", l5["editable"] + "|" + (l5["motivo_no_editable"] != null));
            Check("L4 inexistente: null", true, lector.Leer("PRB 2099-000001") == null);
            Check("L5 corregir 'SI ' a Si: cambio (grafia)", true, GuardarSitio("PRB 2025-000004", "Si", null));
            Check("L6 queda 'Si', protegida y sellada", "Si|NULL|MODIFICACION|" + ADM, Rca("PRB 2025-000004"));

            // ---------------- A: aprobar y crear ----------------
            var a1 = Solicitud("PRB", "Sol Si");
            var r1 = Revisor().AprobarYCrear(a1, ADM, null, PlanSolicitud(a1, ""), new CapturaRca { Valor = "Si" });
            Check("A1 aprobar PRB con Si: nueva, rca guardado", "True|True", r1.Nueva + "|" + r1.RcaGuardado);
            Check("A1b Problem con Si, sin motivo, protegido (ALTA) y sellado", "Si|NULL|ALTA|" + ADM, Rca(r1.Codigo));
            Check("A1c solicitud APROBADA con su codigo", "APROBADA|" + r1.Codigo, Sol(a1));
            var a2 = Solicitud("PRB", "Sol No motivo");
            var r2 = Revisor().AprobarYCrear(a2, ADM, null, PlanSolicitud(a2, ""), new CapturaRca { Valor = "No", Explicacion = "El proveedor no lo entrego" });
            Check("A2 aprobar PRB con No y motivo", "No|El proveedor no lo entrego|ALTA|" + ADM, Rca(r2.Codigo));
            var a3 = Solicitud("PRB", "Sol No sin motivo");
            var r3 = Revisor().AprobarYCrear(a3, ADM, null, PlanSolicitud(a3, ""), new CapturaRca { Valor = "No" });
            Check("A3 aprobar PRB con No sin motivo", "No|NULL|ALTA|" + ADM, Rca(r3.Codigo));
            var r3b = Revisor().AprobarYCrear(a3, @"SORIANA\otro_adm", null, null, new CapturaRca { Valor = "Si" });
            Check("A4 reintento: mismo codigo, no nueva, RCA sin reescribir", r3.Codigo + "|False|False|No|NULL|ALTA|" + ADM,
                  r3b.Codigo + "|" + r3b.Nueva + "|" + r3b.RcaGuardado + "|" + Rca(r3.Codigo));
            var a5 = Solicitud("PRB", "Sol Crear falla");
            Check("A5 Crear falla (Estado inventado): sube 51013, no un 266", "51013",
                  Error(() => Revisor().AprobarYCrear(a5, ADM, null, PlanSolicitud(a5, "Inventado"), new CapturaRca { Valor = "Si" })));
            Check("A5b nada queda: sigue ENVIADA, sin Problem", "ENVIADA|sin codigo|0", Sol(a5) + "|" + Cuantos("Sol Crear falla"));
            var a6 = Solicitud("ADO", "Sol ADO con RCA");
            Check("A6 GuardarRca falla (no PRB): sube 51805", "51805",
                  Error(() => Revisor().AprobarYCrear(a6, ADM, null, PlanSolicitud(a6, ""), new CapturaRca { Valor = "Si" })));
            Check("A6b rollback de TODO: sigue ENVIADA, sin Problem, sin evento APROBADA", "ENVIADA|sin codigo|0|0",
                  Sol(a6) + "|" + Cuantos("Sol ADO con RCA") + "|" + Uno("SELECT COUNT(*) FROM adm.SolicitudIniciativaEvento WHERE NumeroSolicitud = " + a6 + " AND Evento = 'APROBADA'"));
            var r6 = Revisor().AprobarYCrear(a6, ADM, null, PlanSolicitud(a6, ""));
            Check("A6c la misma ADO se aprueba sin RCA (como antes)", "True|NULL|NULL", r6.Nueva + "|" + Rca(r6.Codigo).Split('|')[0] + "|" + Rca(r6.Codigo).Split('|')[1]);

            // ---------------- C: Crear de Administracion ----------------
            var servicio = new GestionIniciativaAdminService();
            var c1 = servicio.Guardar(PlanAlta("PRB", "Alta Si"), null, ADM, new CapturaRca { Valor = "Si" });
            Check("C1 Crear PRB con Si", "Si|NULL|ALTA|" + ADM, Rca(c1));
            var c2 = servicio.Guardar(PlanAlta("PRB", "Alta No"), null, ADM, new CapturaRca { Valor = "No", Explicacion = "  Sin RCA del area  " });
            Check("C2 Crear PRB con No y motivo (recortado)", "No|Sin RCA del area|ALTA|" + ADM, Rca(c2));
            var c3 = servicio.Guardar(PlanAlta("PRB", "Alta sin RCA"), null, ADM);
            Check("C3 Crear PRB sin RCA (sitio sin sql/66) sigue creando", "NULL|NULL|ALTA|" + ADM, Rca(c3));
            Check("C4 Crear ADO con RCA: 51805", "51805",
                  Error(() => servicio.Guardar(PlanAlta("ADO", "Alta ADO con RCA"), null, ADM, new CapturaRca { Valor = "Si" })));
            Check("C4b no queda el alta", "0", Cuantos("Alta ADO con RCA"));

            // ---------------- E: editar Problem existentes ----------------
            var resto1 = Resto("PRB 2025-000001");
            Check("E1 registrar Si en uno viejo sin RCA", true, GuardarSitio("PRB 2025-000001", "Si", null));
            Check("E1b guardado, protegido (MODIFICACION) y sellado", "Si|NULL|MODIFICACION|" + ADM, Rca("PRB 2025-000001"));
            Check("E2 cambiar a No con motivo", true, GuardarSitio("PRB 2025-000001", "No", "Se perdio el documento"));
            Check("E2b", "No|Se perdio el documento|MODIFICACION|" + ADM, Rca("PRB 2025-000001"));
            Check("E3 cambiar solo el motivo", true, GuardarSitio("PRB 2025-000001", "No", "Otro motivo", @"SORIANA\otro_adm"));
            Check("E3b motivo nuevo, sello del ultimo", @"No|Otro motivo|MODIFICACION|SORIANA\otro_adm", Rca("PRB 2025-000001"));
            Exec("UPDATE adm.IniciativaProtegida SET UltimoCambioUtc = '2020-01-01' WHERE Codigo = N'PRB 2025-000001';");
            Check("E4 mismo valor: sin cambio", false, GuardarSitio("PRB 2025-000001", "No", "Otro motivo"));
            Check("E4b sin cambio no vuelve a sellar", "2020-01-01", Uno("SELECT CONVERT(varchar(10), UltimoCambioUtc, 23) FROM adm.IniciativaProtegida WHERE Codigo = N'PRB 2025-000001'"));
            Check("E5 Si borra el motivo", true, GuardarSitio("PRB 2025-000001", "Si", "esto se descarta"));
            Check("E5b", "Si|NULL", string.Join("|", Rca("PRB 2025-000001").Split('|'), 0, 2));
            Check("E6 otras columnas sin tocar", resto1, Resto("PRB 2025-000001"));
            var cerrado = Rca("PRB 2025-000005") + "#" + Resto("PRB 2025-000005");
            Check("E7 Cerrado: 51806", "51806", Error(() => GuardarSitio("PRB 2025-000005", "Si", null)));
            Check("E7b Cerrado: nada cambio, ni protegido", cerrado, Rca("PRB 2025-000005") + "#" + Resto("PRB 2025-000005"));
            Check("E8 ' cerrado ' tambien es Cerrado: 51806", "51806", Error(() => GuardarSitio("PRB 2025-000006", "Si", null)));
            Check("E8b sigue No", "No|NULL|sin proteger|sin sello", Rca("PRB 2025-000006"));
            Check("E9 Cancelado cuenta como abierto (regla Estado <> Cerrado)", true, GuardarSitio("PRB 2025-000007", "No", null));
            Check("E10 Estado NULL cuenta como abierto", true, GuardarSitio("PRB 2025-000008", "Si", null));
            Check("E11 no PRB: 51805", "51805", Error(() => GuardarSitio("ADO 2025-000001", "Si", null)));
            Check("E12 inexistente: 51804", "51804", Error(() => GuardarSitio("PRB 2099-000001", "Si", null)));
            Check("E13 sin usuario: 51801", "51801", Error(() => GuardarSitio("PRB 2025-000002", "No", null, "  ")));
            Check("E14 valor raro: 51802", "51802", Error(() => GuardarSitio("PRB 2025-000002", "Quizas", null)));
            Check("E15 motivo de 2001: 51803", "51803", Error(() => GuardarSitio("PRB 2025-000002", "No", new string('x', 2001))));
            Check("E15b motivo de 2000 si entra", true, GuardarSitio("PRB 2025-000002", "No", new string('x', 2000)));
            Check("E16 'si' con tilde y minusculas se guarda 'Si'", true, GuardarSitio("PRB 2025-000003", "sí", null));
            Check("E16b", "Si", Rca("PRB 2025-000003").Split('|')[0]);

            // ---------------- P: permisos ----------------
            Check("P1 la cuenta del sitio no escribe adm.IniciativaProtegida a mano", "229",
                  Error(() => { using (var cn = ComoSitio()) Exec(cn, "UPDATE adm.IniciativaProtegida SET UltimoCambioUsuario = N'x' WHERE Codigo = N'PRB 2025-000001'"); }));

            // ---------------- B: rollback ----------------
            Check("B1 rollback con motivos guardados: se niega", true, Script(Base, rb66, null).Contains("motivo de RCA guardado"));
            Check("B2 rollback tirando motivos", "DESHECHA", Script(Base, rb66, "EXEC sys.sp_set_session_context N'rollback66_tirar_motivos', N'1';"));
            Check("B3 sin columna ni procedimiento; los Si / No se quedan", "NULL|NULL|Si",
                  Uno("SELECT CONCAT_WS('|', ISNULL(CONVERT(varchar(5), COL_LENGTH(N'dbo.Problem', N'RCA_Explicacion')), 'NULL'), ISNULL(CONVERT(varchar(20), OBJECT_ID(N'adm.usp_Problem_GuardarRca')), 'NULL'), (SELECT RCA FROM dbo.Problem WHERE Codigo = N'PRB 2025-000001'))"));
            AlmacenRcaProblemSql.OlvidarParaPruebas();
            Check("B4 el sitio deja de ver sql/66", false, new AlmacenRcaProblemSql(ComoSitio).Disponible());
            Check("B5 volver a aplicar", "APLICADA", Script(Base, sql66, null));
        }
        catch (Exception ex)
        {
            fallos++;
            Console.WriteLine("FAIL  excepcion: " + ex);
        }
        finally
        {
            try { Borrar(Base); } catch (Exception ex) { Console.WriteLine("(no se pudo borrar " + Base + ": " + ex.Message + ")"); }
            try { Borrar(otra); } catch (Exception ex) { Console.WriteLine("(no se pudo borrar " + otra + ": " + ex.Message + ")"); }
        }
        Console.WriteLine();
        Console.WriteLine(pasados + " PASS, " + fallos + " FAIL");
        return fallos == 0 ? 0 : 1;
    }
}
