// tools/tests/ServicioSlaSqlLocalDbSmoke.cs - el filtro de Servicio del
// tablero de SLA (DashboardQueries.Filtros.Servicios / PredicadoServicios y
// DashboardCatalogos.Servicios) contra una base DESECHABLE de LocalDB que se
// crea y se borra en cada corrida. Nunca toca QA.
//
// LIMITE DECLARADO: vw_Dash_ProductividadBase, CatServicioCategoria y
// CatServicioCorreo son REPLICAS (tablas) con solo las columnas que se leen,
// y fn_RutaServicio una replica que solo recorta. Que el predicado de en QA
// los mismos tickets que dbo.vw_ServicioTickets, y lo que tarda, lo mide
// sql/diag/diag_66b_filtro_servicio.sql (F1, F2).
//
//   S1 Filtros.Desde: ?servicios= con | , recorta y descarta vacios; sin el
//      parametro, lista vacia.
//   S2 sin servicios (y "Limpiar") Predicados arma EXACTAMENTE el texto de
//      antes: ni el catalogo de servicios ni parametros @sv.
//   S3 con servicios: un EXISTS con un parametro por codigo, en los tres
//      predicados (resueltos, creados y rechazados).
//   S4 en SQL: la categoria casa si ES el prefijo o cuelga de el (RAX no
//      cuelga de RA); un servicio deja solo sus tickets; dos servicios = la
//      union sin duplicar el ticket que tiene los dos; el codigo con espacios
//      guardado igual casa; un ticket sin servicio y uno de un servicio
//      deshabilitado solo salen sin filtro; el filtro respeta las fechas y
//      los demas filtros (Grupo).
//   S5 catalogo: solo habilitados, codigo recortado y Descripcion (o el
//      codigo si no tiene), ordenado por nombre.
//
// Compilar y correr desde la raiz del repo (PowerShell):
//   $csc = "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
//   & $csc /nologo /out:<scratch>\ServicioSla.exe /r:System.dll /r:System.Core.dll `
//       /r:System.Data.dll /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll /r:System.Xml.dll `
//       App_Code\*.cs tools\tests\ServicioSlaSqlLocalDbSmoke.cs
//   <scratch>\ServicioSla.exe     # escribe su .exe.config y se relanza
using System;
using System.Collections.Generic;
using System.Data.SqlClient;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Web;

public static class ServicioSlaSqlLocalDbSmoke
{
    const string Servidor = @"Server=(localdb)\MSSQLLocalDB;Integrated Security=true;";
    static string Base;
    static int fallos, pasados;

    static void Chk(string caso, object esperado, object obtenido)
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
    static void Exec(SqlConnection cn, string sql) { using (var c = new SqlCommand(sql, cn) { CommandTimeout = 120 }) c.ExecuteNonQuery(); }

    static DashboardQueries.Filtros Desde(string query)
    {
        return DashboardQueries.Filtros.Desde(new HttpRequest("kpis.ashx", "http://localhost/handlers/kpis.ashx", query));
    }
    static DashboardQueries.Filtros Rango(params string[] servicios)
    {
        var f = Desde("fecha_inicio=2026-11-01&fecha_fin=2026-11-30");
        f.Servicios = servicios.ToList();
        return f;
    }
    // [porSolucion, porRegistro, rechazados] con los parametros cargados.
    static string[] Predicados(DashboardQueries.Filtros f, SqlCommand cmd)
    {
        var m = typeof(DashboardQueries).GetMethod("Predicados", BindingFlags.NonPublic | BindingFlags.Static);
        var args = new object[] { cmd, f, null, null, null };
        m.Invoke(null, args);
        return new[] { (string)args[2], (string)args[3], (string)args[4] };
    }
    static string Quedan(DashboardQueries.Filtros f)
    {
        using (var cn = Abrir(Base))
        using (var cmd = new SqlCommand { Connection = cn })
        {
            var p = Predicados(f, cmd);
            cmd.CommandText = "SELECT b.CodigoTicket FROM dbo.vw_Dash_ProductividadBase AS b WHERE " + p[0] + " ORDER BY b.CodigoTicket";
            var l = new List<string>();
            using (var rd = cmd.ExecuteReader()) while (rd.Read()) l.Add(rd.GetString(0));
            return string.Join(",", l);
        }
    }

    public static int Main()
    {
        var exe = Process.GetCurrentProcess().MainModule.FileName;
        if (Environment.GetEnvironmentVariable("SVSLA_BASE") == null)
        {
            var db = "GestionAdminPrueba_SvSla" + (DateTime.Now.Ticks % 100000);
            File.WriteAllText(exe + ".config",
                "<?xml version=\"1.0\"?><configuration><connectionStrings><add name=\"TicketsProactivanet\" connectionString=\"" +
                Servidor + "Database=" + db + ";Pooling=false;\" /></connectionStrings></configuration>");
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Environment.CurrentDirectory };
            psi.EnvironmentVariables["SVSLA_BASE"] = db;
            var pr = Process.Start(psi);
            pr.WaitForExit();
            File.Delete(exe + ".config");
            return pr.ExitCode;
        }
        Base = Environment.GetEnvironmentVariable("SVSLA_BASE");
        try
        {
            // ---- S1
            Chk("S1 ?servicios= con |: recortados, sin vacios", "SV1|SV 2|SV3",
                string.Join("|", Desde("servicios=SV1| SV 2 ||SV3|").Servicios));
            Chk("S1b sin el parametro: vacio", 0, Desde("grupos=G1").Servicios.Count);

            // ---- S2
            string[] sin, antes;
            using (var cmd = new SqlCommand()) { sin = Predicados(Rango(), cmd); Chk("S2 sin servicios: sin parametros @sv", 0, cmd.Parameters.Cast<SqlParameter>().Count(x => x.ParameterName.StartsWith("@sv"))); }
            using (var cmd = new SqlCommand()) { var f = Rango(); f.Servicios = null; antes = Predicados(f, cmd); }
            Chk("S2b sin servicios: ni rastro del catalogo de servicios", false, string.Join(" ", sin).Contains("CatServicio"));
            Chk("S2c lista null (antes del filtro) = lista vacia: mismo texto", string.Join("#", antes), string.Join("#", sin));

            // ---- S3
            using (var cmd = new SqlCommand())
            {
                var p = Predicados(Rango("A", "B"), cmd);
                Chk("S3 dos servicios: @sv0 y @sv1", "@sv0=A|@sv1=B",
                    string.Join("|", cmd.Parameters.Cast<SqlParameter>().Where(x => x.ParameterName.StartsWith("@sv")).Select(x => x.ParameterName + "=" + x.Value)));
                Chk("S3b EXISTS en resueltos, creados y rechazados", "True|True|True",
                    string.Join("|", p.Select(x => x.Contains("EXISTS (SELECT 1 FROM (SELECT Ruta = dbo.fn_RutaServicio(b.Categoria)) AS svr") && x.Contains("AND LTRIM(RTRIM(svc.Servicio)) IN (@sv0, @sv1))") && !x.Contains("vw_ServicioTickets"))));
            }

            // ---- S4
            using (var m = Abrir("master")) Exec(m, "CREATE DATABASE [" + Base + "]");
            using (var cn = Abrir(Base))
            {
                Exec(cn, @"
CREATE TABLE dbo.vw_Dash_ProductividadBase (CodigoTicket nvarchar(50) NOT NULL, FechaFirmaSolucion datetime NULL, FechaRegistro datetime NULL,
  Grupo nvarchar(200) NULL, Tecnico nvarchar(200) NULL, Estado nvarchar(50) NULL, Tipo nvarchar(50) NULL, Categoria nvarchar(1000) NULL);
CREATE TABLE dbo.CatServicioCategoria (Servicio nvarchar(50) NOT NULL, PrefijoCategoria nvarchar(500) NOT NULL);
CREATE TABLE dbo.CatServicioCorreo (Servicio nvarchar(50) NULL, Descripcion nvarchar(200) NULL, Habilitado bit NOT NULL);");
                Exec(cn, "CREATE FUNCTION dbo.fn_RutaServicio (@Categoria nvarchar(1000)) RETURNS nvarchar(1000) AS BEGIN RETURN LTRIM(RTRIM(@Categoria)); END");
                Exec(cn, @"
INSERT dbo.vw_Dash_ProductividadBase VALUES
 (N'T1', '2026-11-05', '2026-11-01', N'G1', N'X', N'Cerrada', N'Incidencia', N'RA/Uno'),
 (N'T2', '2026-11-06', '2026-11-02', N'G2', N'X', N'Cerrada', N'Incidencia', N'RB'),
 (N'T3', '2026-11-07', '2026-11-03', N'G1', N'X', N'Cerrada', N'Incidencia', N'RA/Dos/X'),
 (N'T4', '2026-11-08', '2026-11-04', N'G1', N'X', N'Cerrada', N'Incidencia', N'RC/Z'),
 (N'T5', '2026-10-08', '2026-10-04', N'G1', N'X', N'Cerrada', N'Incidencia', N'RA'),
 (N'T6', '2026-11-09', '2026-11-05', N'G1', N'X', N'Rechazada', N'Incidencia', N'RA'),
 (N'T7', '2026-11-10', '2026-11-06', N'G1', N'X', N'Cerrada', N'Incidencia', N'RAX/Y'),
 (N'T8', '2026-11-11', '2026-11-07', N'G1', N'X', N'Cerrada', N'Incidencia', N'RD/1');
-- T3 cuelga de RA (A) y de RA/Dos (B): tiene los dos servicios.
INSERT dbo.CatServicioCategoria VALUES
 (N'A', N'RA'), (N'B', N'RB'), (N'B', N'RA/Dos'), (N' C ', N'RC'), (N'D', N'RD');
INSERT dbo.CatServicioCorreo VALUES
 (N' C ', N'Zeta', 1), (N'A', N'Alfa', 1), (N'B', NULL, 1), (N'D', N'Apagado', 0);");
            }
            Chk("S4 sin filtro: todos los resueltos del rango (sin rechazados)", "T1,T2,T3,T4,T7,T8", Quedan(Rango()));
            Chk("S4b servicio A: sus tickets del rango; RAX no cuelga de RA", "T1,T3", Quedan(Rango("A")));
            Chk("S4c A o B: union, T3 (tiene los dos) una sola vez", "T1,T2,T3", Quedan(Rango("A", "B")));
            Chk("S4d codigo guardado con espacios casa con el recortado", "T4", Quedan(Rango("C")));
            Chk("S4e servicio deshabilitado: nada, aunque su prefijo case", "", Quedan(Rango("D")));
            var conGrupo = Rango("A", "B"); conGrupo.Grupos = new List<string> { "G2" };
            Chk("S4f se suma a los demas filtros (Grupo G2)", "T2", Quedan(conGrupo));
            Chk("S4g Limpiar (lista vacia otra vez) = sin filtro", "T1,T2,T3,T4,T7,T8", Quedan(Rango()));

            // ---- S5
            var cat = DashboardCatalogos.Servicios();
            Chk("S5 catalogo: habilitados, recortados, nombre (o codigo), por nombre", "A=Alfa|B=B|C=Zeta",
                string.Join("|", cat.Select(x => x["servicio"] + "=" + x["nombre"])));
        }
        catch (Exception ex) { fallos++; Console.WriteLine("FAIL  excepcion: " + ex); }
        finally
        {
            try
            {
                using (var m = Abrir("master"))
                    Exec(m, "IF DB_ID(N'" + Base + "') IS NOT NULL BEGIN ALTER DATABASE [" + Base + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [" + Base + "]; END");
            }
            catch (Exception ex) { Console.WriteLine("(no se pudo borrar " + Base + ": " + ex.Message + ")"); }
        }
        Console.WriteLine();
        Console.WriteLine(pasados + " PASS, " + fallos + " FAIL");
        return fallos == 0 ? 0 : 1;
    }
}
