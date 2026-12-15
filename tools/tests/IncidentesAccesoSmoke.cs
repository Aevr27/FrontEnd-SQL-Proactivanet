// Prueba offline (sin IIS ni SQL Server) del modulo Gestion de incidentes:
// la puerta (App_Code/AccesoIncidentes.cs y su enganche en
// AdminAccesoModulo), los handlers handlers/incidentes_*.ashx hasta antes de
// tocar la base, la matriz de permisos y la validacion de
// App_Code/IncidentesContrato.cs. El rol sale de una fuente falsa
// (AccesoIncidentes.Fuente) y el interruptor de AccesoIncidentes.LeerAjuste.
//
//   K  interruptor: apagado = 404 en todo, tambien para ADMIN; solo "true".
//   M  modulo: cada rol entra; sin rol, anonimo o consulta que falla = 403;
//      el ADM de Iniciativas no da nada aqui; variantes de ruta; lo demas
//      del sitio sigue igual.
//   H  handlers: permiso por accion antes de leer el formulario, CSRF,
//      sesion sin rol = 200 {rol: null}, metodo; historico y su detalle.
//   P  matriz de permisos por rol.
//   V  validacion de filtros, alta, cuentas, versiones; errores 516xx a HTTP.
//
// Compilar y correr desde la raiz del repo (Git Bash: MSYS_NO_PATHCONV=1);
// los .ashx se compilan sin su primera linea (<%@ WebHandler %>):
//   csc /nologo /target:library /out:adm.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll ^
//       /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Configuration.dll App_Code\*.cs
//   csc /nologo /out:IncidentesAccesoSmoke.exe /r:adm.dll /r:System.dll /r:System.Data.dll /r:System.Web.dll ^
//       /r:System.Web.Extensions.dll tools\tests\IncidentesAccesoSmoke.cs h_sesion.cs h_lista.cs h_detalle.cs h_guardar.cs h_roles.cs ^
//       h_historico.cs h_historico_detalle.cs
//   IncidentesAccesoSmoke.exe
using System;
using System.Collections;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Data.SqlClient;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Principal;
using System.Web;

sealed class RolesIncPrueba : IFuenteRolIncidentes
{
    public readonly Dictionary<string, string> Filas = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
    public bool Falla;
    public int Consultas;
    public RolIncidentesCuenta RolDe(string cuenta)
    {
        Consultas++;
        if (Falla) throw new InvalidOperationException("sin base");
        string r;
        return new RolIncidentesCuenta { Rol = Filas.TryGetValue(cuenta, out r) ? r : null, VeRestringidos = false };
    }
}

sealed class RolesAdminPrueba : IFuenteRolesAdmin
{
    public IList<string> AccesosDe(string cuenta) { return new[] { "ADM" }; }
}

public static class IncidentesAccesoSmoke
{
    const string Admin = "SORIANA\\inc_admin";
    const string Coord = "SORIANA\\inc_coord";
    const string Resp = "SORIANA\\inc_resp";
    const string Lector = "SORIANA\\inc_lector";
    const string Raro = "SORIANA\\inc_raro";
    const string AdmIniciativas = "SORIANA\\adm_iniciativas";

    static int fallos, pasados;
    static string interruptor;

    static void Check(string caso, object esperado, object obtenido)
    {
        var e = Convert.ToString(esperado);
        var o = Convert.ToString(obtenido);
        var ok = e == o;
        if (ok) pasados++; else fallos++;
        Console.WriteLine((ok ? "PASS  " : "FAIL  ") + caso + (ok ? "" : "  esperado=" + e + "  obtenido=" + o));
    }

    public static int Main()
    {
        var roles = new RolesIncPrueba();
        roles.Filas[Admin] = "ADMIN";
        roles.Filas[Coord] = "COORDINADOR";
        roles.Filas[Resp] = "RESPONDEDOR";
        roles.Filas[Lector] = "LECTOR";
        roles.Filas[Raro] = "SUPERUSUARIO";     // rol que no existe: cuenta como sin rol
        AccesoIncidentes.Fuente = roles;
        AccesoIncidentes.LeerAjuste = delegate (string clave) { return clave == AccesoIncidentes.ClaveHabilitado ? interruptor : null; };
        AccesoAdmin.FuenteRoles = new RolesAdminPrueba();   // todos son ADM de Iniciativas: no debe importar

        int estado; string cuerpo;

        // ---- K interruptor
        foreach (var v in new[] { null, "", "  ", "false", "1", "yes", "verdadero", "true1" })
        {
            interruptor = v;
            Check("K '" + v + "' = apagado", false, AccesoIncidentes.Habilitado());
        }
        interruptor = null;
        Check("K pagina ADMIN = 404", true, !Modulo("~/incidentes/incidentes.html", Admin, out estado, out cuerpo) && estado == 404);
        Check("K handler ADMIN = 404 JSON", true, !Modulo("~/handlers/incidentes_lista.ashx", Admin, out estado, out cuerpo) && estado == 404 && cuerpo.Contains("NoEncontrado"));
        Check("K sesion = 404 (la entrada del menu no aparece)", 404, Correr(new IncidentesSesion(), Admin, "GET", "", true, out cuerpo));
        Check("K apagado no consulta roles", 0, roles.Consultas);
        foreach (var v in new[] { "true", "TRUE", " True " })
        {
            interruptor = v;
            Check("K '" + v + "' = encendido", true, AccesoIncidentes.Habilitado());
        }
        AccesoIncidentes.LeerAjuste = delegate (string clave) { throw new System.Configuration.ConfigurationErrorsException("Web.config roto"); };
        Check("K Web.config ilegible = apagado", false, AccesoIncidentes.Habilitado());
        AccesoIncidentes.LeerAjuste = delegate (string clave) { return clave == AccesoIncidentes.ClaveHabilitado ? interruptor : null; };
        interruptor = "true";

        // ---- M modulo encendido
        foreach (var ruta in new[] { "~/incidentes", "~/incidentes/", "~/incidentes/incidentes.html", "~/incidentes/incidentes.js",
                                     "~/handlers/incidentes_lista.ashx", "~/handlers/incidentes_roles.ashx",
                                     "~/handlers/incidentes_historico.ashx", "~/handlers/incidentes_historico_detalle.ashx" })
        {
            foreach (var quien in new[] { Admin, Coord, Resp, Lector })
                Check("M " + ruta + " " + quien + " pasa", true, Modulo(ruta, quien, out estado, out cuerpo));
            foreach (var quien in new[] { AdmIniciativas, Raro, "" })
                Check("M " + ruta + " " + (quien.Length == 0 ? "anonimo" : quien) + " = 403", true,
                      !Modulo(ruta, quien, out estado, out cuerpo) && estado == 403);
        }
        Check("M sin usuario = 403", true, !Modulo("~/incidentes/incidentes.html", null, out estado, out cuerpo) && estado == 403);
        Check("M handler sin rol = 403 JSON", true, !Modulo("~/handlers/incidentes_lista.ashx", AdmIniciativas, out estado, out cuerpo) && cuerpo.Contains("AccesoDenegado"));
        Check("M pagina sin rol = 403 HTML", true, !Modulo("~/incidentes/incidentes.html", AdmIniciativas, out estado, out cuerpo) && cuerpo.Contains("<!doctype html>"));
        Check("M sesion: cuenta sin rol pasa la puerta", true, Modulo("~/handlers/incidentes_sesion.ashx", AdmIniciativas, out estado, out cuerpo));
        Check("M sesion: anonimo = 403", true, !Modulo("~/handlers/incidentes_sesion.ashx", "", out estado, out cuerpo) && estado == 403);
        foreach (var ruta in new[] { "~/Incidentes/Incidentes.html", "~/incidentes./incidentes.html", "~/incidentes. ./x.js",
                                     "~/Handlers/INCIDENTES_Lista.ashx", "~/handlers./incidentes_roles.ashx" })
            Check("M variante " + ruta + " sin rol = 403", true, !Modulo(ruta, AdmIniciativas, out estado, out cuerpo) && estado == 403);
        Check("M variante de sesion con punto final no esquiva: ~/handlers./incidentes_sesion.ashx pasa sin rol solo como sesion", true,
              Modulo("~/handlers./incidentes_sesion.ashx", AdmIniciativas, out estado, out cuerpo));
        foreach (var ruta in new[] { "~/incidentesx/a.html", "~/incidentes.html", "~/handlers/incidente.ashx", "~/dashboard.html", "~/tecnicos/tecnicos.html" })
            Check("M " + ruta + " no es del modulo", false, AccesoIncidentes.EsRuta(ruta));
        roles.Falla = true;
        Check("M consulta de rol falla = 403", true, !Modulo("~/incidentes/incidentes.html", Admin, out estado, out cuerpo) && estado == 403);
        roles.Falla = false;

        // ---- H handlers
        Check("H sesion LECTOR GET = 200", 200, Correr(new IncidentesSesion(), Lector, "GET", "", true, out cuerpo));
        Check("H sesion LECTOR trae su rol y permisos", true, cuerpo.Contains("\"rol\":\"LECTOR\"") && cuerpo.Contains("\"crear\":false") && cuerpo.Contains("\"ver\":true"));
        Check("H sesion sin rol = 200 con rol null", true, Correr(new IncidentesSesion(), AdmIniciativas, "GET", "", true, out cuerpo) == 200 && cuerpo.Contains("\"rol\":null"));
        Check("H sesion sin rol: ningun permiso", true, cuerpo.Contains("\"ver\":false") && cuerpo.Contains("\"administrarRoles\":false"));
        Check("H sesion sin rol: verificacion confirmada", true, cuerpo.Contains("\"verificacion\":\"confirmada\""));
        roles.Falla = true;
        Check("H sesion con la base caida: incompleta y sin rol", true,
              Correr(new IncidentesSesion(), Admin, "GET", "", true, out cuerpo) == 200 && cuerpo.Contains("\"verificacion\":\"incompleta\"") && cuerpo.Contains("\"rol\":null"));
        roles.Falla = false;
        Check("H sesion POST = 405", 405, Correr(new IncidentesSesion(), Lector, "POST", "", true, out cuerpo));
        Check("H sesion POST de otro sitio = 403", 403, Correr(new IncidentesSesion(), Lector, "POST", "", false, out cuerpo));
        Check("H lista sin rol = 403", 403, Correr(new IncidentesLista(), AdmIniciativas, "GET", "", true, out cuerpo));
        Check("H lista filtro invalido = 400 antes de la base", true,
              Correr(new IncidentesLista(), Lector, "GET", "severidad=SEV1,DROP", true, out cuerpo) == 400 && cuerpo.Contains("SolicitudInvalida"));
        Check("H lista POST = 405", 405, Correr(new IncidentesLista(), Lector, "POST", "", true, out cuerpo));
        Check("H detalle id invalido = 400", 400, Correr(new IncidentesDetalle(), Lector, "GET", "id=abc", true, out cuerpo));
        Check("H detalle sin rol = 403", 403, Correr(new IncidentesDetalle(), Raro, "GET", "id=1", true, out cuerpo));
        foreach (var a in new[] { "crear", "asignar" })
        {
            Check("H guardar " + a + " LECTOR = 403", 403, Correr(new IncidentesGuardar(), Lector, "POST", "accion=" + a, true, out cuerpo));
            Check("H guardar " + a + " RESPONDEDOR = 403", 403, Correr(new IncidentesGuardar(), Resp, "POST", "accion=" + a, true, out cuerpo));
            Check("H guardar " + a + " COORDINADOR de otro sitio = 403 OrigenNoPermitido", true,
                  Correr(new IncidentesGuardar(), Coord, "POST", "accion=" + a, false, out cuerpo) == 403 && cuerpo.Contains("OrigenNoPermitido"));
        }
        Check("H guardar actualizar LECTOR = 403", 403, Correr(new IncidentesGuardar(), Lector, "POST", "accion=actualizar", true, out cuerpo));
        Check("H guardar crear COORDINADOR sin token = 400 antes de la base", true,
              Correr(new IncidentesGuardar(), Coord, "POST", "accion=crear", true, out cuerpo) == 400 && cuerpo.Contains("token"));
        Check("H guardar actualizar RESPONDEDOR sin version = 400", 400, Correr(new IncidentesGuardar(), Resp, "POST", "accion=actualizar", true, out cuerpo));
        Check("H guardar accion desconocida = 400", 400, Correr(new IncidentesGuardar(), Coord, "POST", "accion=borrar", true, out cuerpo));
        Check("H guardar accion desconocida sin rol = 403", 403, Correr(new IncidentesGuardar(), AdmIniciativas, "POST", "accion=borrar", true, out cuerpo));
        Check("H guardar GET = 405", 405, Correr(new IncidentesGuardar(), Coord, "GET", "accion=crear", true, out cuerpo));
        foreach (var quien in new[] { Coord, Resp, Lector, AdmIniciativas })
            Check("H roles " + quien + " = 403", 403, Correr(new IncidentesRoles(), quien, "GET", "", true, out cuerpo));
        Check("H roles ADMIN alta sin motivo = 400", 400, Correr(new IncidentesRoles(), Admin, "POST", "accion=alta", true, out cuerpo));
        Check("H roles ADMIN POST de otro sitio = 403", 403, Correr(new IncidentesRoles(), Admin, "POST", "accion=alta", false, out cuerpo));
        Check("H roles ADMIN PUT = 405", 405, Correr(new IncidentesRoles(), Admin, "PUT", "", true, out cuerpo));
        // Historico (crit): cualquier rol del modulo; un parametro malo responde
        // 400 antes de abrir conexion, asi que llegar al 400 prueba que la
        // puerta y Exigir lo dejaron pasar.
        foreach (var quien in new[] { Admin, Coord, Resp, Lector })
        {
            Check("H historico " + quien + " pasa (400 sin fechas, antes de la base)", true,
                  Correr(new IncidentesHistoricoLista(), quien, "GET", "", true, out cuerpo) == 400 && cuerpo.Contains("SolicitudInvalida"));
            Check("H historico detalle " + quien + " pasa (400 id invalido)", 400, Correr(new IncidentesHistoricoDetalle(), quien, "GET", "id=x", true, out cuerpo));
        }
        foreach (var quien in new[] { AdmIniciativas, Raro, "" })
        {
            Check("H historico " + (quien.Length == 0 ? "anonimo" : quien) + " = 403", 403,
                  Correr(new IncidentesHistoricoLista(), quien, "GET", "desde=2026-01-01&hasta=2026-01-31", true, out cuerpo));
            Check("H historico detalle " + (quien.Length == 0 ? "anonimo" : quien) + " = 403", 403,
                  Correr(new IncidentesHistoricoDetalle(), quien, "GET", "id=1", true, out cuerpo));
        }
        Check("H historico sin rol: no responde datos", false, cuerpo.Contains("registro"));
        Check("H historico hasta < desde = 400", 400, Correr(new IncidentesHistoricoLista(), Lector, "GET", "desde=2026-02-01&hasta=2026-01-01", true, out cuerpo));
        Check("H historico 401 dias = 400", 400, Correr(new IncidentesHistoricoLista(), Lector, "GET", "desde=2025-01-01&hasta=2026-02-05", true, out cuerpo));
        Check("H historico texto de 101 = 400", 400, Correr(new IncidentesHistoricoLista(), Lector, "GET", "desde=2026-01-01&hasta=2026-01-31&texto=" + new string('a', 101), true, out cuerpo));
        foreach (var mala in new[] { "0", "-2", "x", "100001" })
            Check("H historico pagina=" + mala + " = 400 antes de la base", 400,
                  Correr(new IncidentesHistoricoLista(), Lector, "GET", "desde=2026-01-01&hasta=2026-01-31&pagina=" + mala, true, out cuerpo));
        Check("H historico POST = 405", 405, Correr(new IncidentesHistoricoLista(), Lector, "POST", "", true, out cuerpo));
        Check("H historico POST de otro sitio = 403", 403, Correr(new IncidentesHistoricoLista(), Lector, "POST", "", false, out cuerpo));
        Check("H historico detalle POST = 405", 405, Correr(new IncidentesHistoricoDetalle(), Lector, "POST", "id=1", true, out cuerpo));
        Check("H historico detalle DELETE de otro sitio = 403", 403, Correr(new IncidentesHistoricoDetalle(), Admin, "DELETE", "id=1", false, out cuerpo));
        interruptor = "false";
        Check("H historico con modulo apagado = 404", 404, Correr(new IncidentesHistoricoLista(), Admin, "GET", "desde=2026-01-01&hasta=2026-01-31", true, out cuerpo));
        Check("H historico detalle con modulo apagado = 404", 404, Correr(new IncidentesHistoricoDetalle(), Admin, "GET", "id=1", true, out cuerpo));
        Check("H guardar con modulo apagado = 404", 404, Correr(new IncidentesGuardar(), Admin, "POST", "accion=crear", true, out cuerpo));
        interruptor = "true";

        // ---- P matriz de permisos
        var esperado = new Dictionary<string, string>
        {
            { "LECTOR", "ver" }, { "RESPONDEDOR", "ver,actualizar" }, { "COORDINADOR", "ver,crear,actualizar,asignar,verBitacoraHistorica,editarHistorico,notificar" },
            { "ADMIN", "ver,crear,actualizar,asignar,administrarRoles,verBitacoraHistorica,editarHistorico,notificar" }, { "", "" }, { "ADM", "" }, { "lector", "" },
        };
        foreach (var par in esperado)
        {
            var mapa = PermisosIncidentes.Mapa(par.Key.Length == 0 ? null : par.Key);
            var si = string.Join(",", mapa.Where(k => (bool)k.Value).Select(k => k.Key));
            Check("P " + (par.Key.Length == 0 ? "(sin rol)" : par.Key), par.Value, si);
        }

        // ---- V validacion
        Check("V filtros vacios = sin filtro", "0/0/0/False/False", Filtros("", null, " ", "", ""));
        Check("V filtros normaliza y quita repetidos", "2/1/1/True/True", Filtros("sev1, SEV2,sev1", "abierto", "red", "2026-01-01", "2026-01-31"));
        Check("V hasta incluido: 31 ene MX = 1 feb 06:00 UTC", "2026-02-01T06:00:00", IncidentesContrato.Filtros(null, null, null, null, "2026-01-31").HastaUtc.Value.ToString("s"));
        Check("V desde 1 ene MX = 1 ene 06:00 UTC", "2026-01-01T06:00:00", IncidentesContrato.Filtros(null, null, null, "2026-01-01", null).DesdeUtc.Value.ToString("s"));
        foreach (var malo in new[] { new[] { "SEV0", null, null, null, null }, new[] { null, "BORRADO", null, null, null }, new[] { null, null, "red;x", null, null },
                                     new[] { null, null, null, "01/02/2026", null }, new[] { null, null, null, "2026-02-01", "2026-01-01" },
                                     new[] { null, null, null, "2024-01-01", "2026-01-01" }, new[] { new string('a', 501), null, null, null, null } })
            Check("V filtro invalido (" + string.Join("|", malo.Select(x => x == null ? "" : (x.Length > 12 ? x.Substring(0, 12) : x))) + ") = 400", 400, Estado(() => IncidentesContrato.Filtros(malo[0], malo[1], malo[2], malo[3], malo[4])));

        var ok = new Dictionary<string, string>
        {
            { "token", Guid.NewGuid().ToString() }, { "titulo", " Caida " }, { "severidad", "sev1" }, { "categoria", "red" },
            { "afectados", "[{\"tipo\":\"sucursal\",\"clave\":\"t100\",\"descripcion\":\"Tienda 100\"},{\"tipo\":\"CEDIS\",\"descripcion\":\"CEDIS norte\"}]" },
            { "inicio_impacto", "2026-01-01T08:30" }, { "restringido", "1" }, { "aplicacion", " POS " },
        };
        var s = IncidentesContrato.Crear(Campos(ok));
        Check("V alta valida normaliza", "Caida/SEV1/RED/True/2/SUCURSAL:T100/2026-01-01T14:30:00",
              s.Titulo + "/" + s.Severidad + "/" + s.Categoria + "/" + s.Restringido + "/" + s.Afectados.Count + "/" + s.Afectados[0].Tipo + ":" + s.Afectados[0].Clave + "/" + s.InicioImpactoUtc.Value.ToString("s"));
        foreach (var cambio in new[] {
            new[] { "token", "" }, new[] { "token", Guid.Empty.ToString() }, new[] { "token", "abc" },
            new[] { "titulo", new string('x', 201) }, new[] { "severidad", "SEV" }, new[] { "categoria", "red-x" },
            new[] { "descripcion", new string('x', 4001) }, new[] { "impacto", new string('x', 1001) }, new[] { "inicio_impacto", "ayer" },
            new[] { "afectados", "{}" }, new[] { "afectados", "[1]" }, new[] { "afectados", "no json" },
            new[] { "afectados", "[{\"tipo\":\"PLANETA\",\"descripcion\":\"x\"}]" }, new[] { "afectados", "[{\"tipo\":\"CEDIS\"}]" },
            // Tienda ya no se ofrece (2026-12-15): lo guardado se conserva, uno nuevo es 400.
            new[] { "afectados", "[{\"tipo\":\"TIENDA\",\"descripcion\":\"Tienda\"}]" },
            new[] { "afectados", "[{\"tipo\":\"CEDIS\",\"clave\":5,\"descripcion\":\"x\"}]" },
            new[] { "afectados", "[{\"tipo\":\"CEDIS\",\"clave\":\"a\",\"descripcion\":\"x\"},{\"tipo\":\"cedis\",\"clave\":\"A\",\"descripcion\":\"y\"}]" },
            new[] { "afectados", "[" + string.Join(",", Enumerable.Repeat("{\"tipo\":\"OTRO\",\"descripcion\":\"x\"}", 201)) + "]" },
            // Campos del Excel (sql/59)
            new[] { "aplicacion", " " }, new[] { "aplicacion", new string('x', 121) }, new[] { "inicio_impacto", "" },
            new[] { "estado", "CERRADO" }, new[] { "estado", "RESUELTO" }, new[] { "fin_impacto", "2026-01-01T08:29" },
            new[] { "tipo", "GRANDE" }, new[] { "bitacora", "SI" }, new[] { "sucursales", "-1" }, new[] { "sucursales", "5001" },
            new[] { "sucursales", "1.5" }, new[] { "tickets_relacionados", "-2" }, new[] { "locucion_ivr", "2" },
            new[] { "ocurrio", "ayer" }, new[] { "notifico", new string('x', 81) }, new[] { "resolutor", new string('x', 151) },
            new[] { "ubicacion", new string('x', 201) }, new[] { "categoria_ruta", new string('x', 401) },
            new[] { "ticket_padre", new string('x', 401) }, new[] { "ticket_problema", new string('x', 101) },
            new[] { "solucion", new string('x', 4001) },
            new[] { "bitacora_obs", new string('x', 4001) } })
        {
            var d = new Dictionary<string, string>(ok); d[cambio[0]] = cambio[1];
            Check("V alta con " + cambio[0] + " = '" + (cambio[1].Length > 24 ? cambio[1].Substring(0, 24) + "..." : cambio[1]) + "' = 400", 400, Estado(() => IncidentesContrato.Crear(Campos(d))));
        }
        var sinTitulo = new Dictionary<string, string>(ok); sinTitulo["titulo"] = "  ";
        Check("V alta sin titulo vale (el Excel no tiene; sql/59) y sin estado = ABIERTO sin fin", "null/ABIERTO/POS/False",
              (IncidentesContrato.Crear(Campos(sinTitulo)).Titulo ?? "null") + "/" + s.Estado + "/" + s.Aplicacion + "/" + s.FinImpactoUtc.HasValue);
        var completo = new Dictionary<string, string>(ok);
        foreach (var kv in new[] { new[] { "estado", "resuelto" }, new[] { "tipo", "masivo" }, new[] { "fin_impacto", "2026-01-01T10:00" },
                                   new[] { "ocurrio", "2026-01-01T08:10" }, new[] { "aviso_im", "2026-01-01T08:20" }, new[] { "bitacora", "revisar" },
                                   new[] { "sucursales", "12" }, new[] { "tickets_relacionados", "0" }, new[] { "locucion_ivr", "1" },
                                   new[] { "notifico", " Tienda " }, new[] { "bitacora_obs", " nota " } })
            completo[kv[0]] = kv[1];
        var sc = IncidentesContrato.Crear(Campos(completo));
        Check("V alta completa normaliza (horas de Mexico a UTC)", "RESUELTO/MASIVO/REVISAR/12/0/True/Tienda/nota/2026-01-01T16:00:00/2026-01-01T14:10:00/2026-01-01T14:20:00/False",
              sc.Estado + "/" + sc.Tipo + "/" + sc.BitacoraEstado + "/" + sc.CantidadSucursales + "/" + sc.TicketsRelacionados + "/" + sc.LocucionIvr + "/" +
              sc.QuienNotifico + "/" + sc.BitacoraObservaciones + "/" + sc.FinImpactoUtc.Value.ToString("s") + "/" + sc.OcurrioUtc.Value.ToString("s") + "/" +
              sc.AvisoImUtc.Value.ToString("s") + "/" + sc.WarRoomUtc.HasValue);
        completo["fin_impacto"] = completo["inicio_impacto"];
        Check("V fin = inicio (0 min) vale", 0, (int)(IncidentesContrato.Crear(Campos(completo)).FinImpactoUtc.Value - IncidentesContrato.Crear(Campos(completo)).InicioImpactoUtc.Value).TotalMinutes);
        // sql/69: En curso / En monitoreo / Cancelado sin fin; Resuelto lo exige (arriba).
        foreach (var est in new[] { "abierto", "mitigado", "cancelado" })
        {
            var d = new Dictionary<string, string>(ok); d["estado"] = est;
            Check("V alta " + est + " sin fin vale", est.ToUpperInvariant(), IncidentesContrato.Crear(Campos(d)).Estado);
        }
        var notif = new Dictionary<string, string>(ok); notif["notificado"] = "1";
        Check("V alta notificado = true; sin el = null", "True/null", IncidentesContrato.Crear(Campos(notif)).Notificado + "/" + (s.Notificado == null ? "null" : "x"));

        // Edicion (sql/69): solo campos conocidos; fechas de Mexico a UTC; vacio = null.
        var ce = IncidentesContrato.CambiosIncidente("{\"estado\":\"cancelado\",\"fin\":\"2026-01-01T10:00\",\"titulo\":\"  \",\"restringido\":true,\"sucursales\":12}");
        Check("V cambios normaliza", "cancelado/2026-01-01T16:00:00/null/1/12",
              ce["ESTADO"] + "/" + ce["FIN"] + "/" + (ce["TITULO"] ?? "null") + "/" + ce["RESTRINGIDO"] + "/" + ce["SUCURSALES"]);
        foreach (var malo in new[] { "", "{}", "[]", "no json", "{\"Folio\":\"x\"}", "{\"CREADO_POR\":\"x\"}", "{\"fin\":\"ayer\"}",
                                     "{\"titulo\":{\"a\":1}}", "{\"descripcion\":\"" + new string('x', 8001) + "\"}" })
            Check("V cambios '" + (malo.Length > 24 ? malo.Substring(0, 24) + "..." : malo) + "' = 400", 400, Estado(() => IncidentesContrato.CambiosIncidente(malo)));
        var ch = IncidentesContrato.CambiosHistorico("{\"HORA_INCIDENTE\":\"8:05\",\"INICIO\":\"2026-03-10T10:00\",\"OBSERVACIONES\":null,\"ESTADO\":\"En curso\"}");
        Check("V cambios del Excel: sin zona, horas hh:mm:ss", "08:05:00/2026-03-10T10:00:00/null/En curso",
              ch["HORA_INCIDENTE"] + "/" + ch["INICIO"] + "/" + (ch["OBSERVACIONES"] ?? "null") + "/" + ch["ESTADO"]);
        foreach (var malo in new[] { "{\"TITULO\":\"x\"}", "{\"HORA_WR\":\"25:00\"}", "{\"FIN\":\"10/03/2026\"}" })
            Check("V cambios del Excel '" + malo + "' = 400", 400, Estado(() => IncidentesContrato.CambiosHistorico(malo)));
        Check("V version del Excel ida y vuelta", new string('A', 64), IncidentesContrato.VersionTexto(IncidentesContrato.VersionHistoricoDe(new string('a', 64))));
        Check("V version del Excel corta = 400", 400, Estado(() => IncidentesContrato.VersionHistoricoDe("00000000000007D1")));
        string origen;
        Check("V origen", "True:SITIO/True:EXCEL/False", IncidentesContrato.Origen(" sitio ", out origen) + ":" + origen + "/"
              + IncidentesContrato.Origen("excel", out origen) + ":" + origen + "/" + IncidentesContrato.Origen("crit", out origen));
        Check("V acentos al responder", "Categoría inválida. Más de 200; Gestión, módulo, búsqueda, más. DOMINIO\\cuenta",
              IncidentesContrato.Acentos("Categoria invalida. Mas de 200; Gestion, modulo, busqueda, mas. DOMINIO\\cuenta"));
        Check("V acentos no tocan lo ya acentuado ni partes de palabras", "Más maslow demasiado; válida",
              IncidentesContrato.Acentos("Más maslow demasiado; válida"));

        Check("V cuenta normaliza", "SORIANA\\JPEREZ", IncidentesContrato.Cuenta(" soriana\\jperez "));
        foreach (var c in new[] { "", "jperez", "soriana\\", "\\jperez", "a\\b\\c", "soriana\\j perez", "jperez@soriana.com", new string('a', 250) + "\\" + new string('b', 10) })
            Check("V cuenta '" + (c.Length > 20 ? c.Substring(0, 20) + "..." : c) + "' = 400", 400, Estado(() => IncidentesContrato.Cuenta(c)));
        Check("V version ida y vuelta", "00000000000007D1", IncidentesContrato.VersionTexto(IncidentesContrato.VersionDe("00000000000007d1")));
        foreach (var v in new[] { "", "7D1", "00000000000007D1FF", "zzzzzzzzzzzzzzzz" })
            Check("V version '" + v + "' = 400", 400, Estado(() => IncidentesContrato.VersionDe(v)));
        foreach (var i in new[] { "0", "-1", "1.5", "+3", " ", "99999999999" })
            Check("V id '" + i + "' = 400", 400, Estado(() => IncidentesContrato.Id(i)));
        Check("V bandera", "True/True/False/False", IncidentesContrato.Bandera("1") + "/" + IncidentesContrato.Bandera("TRUE") + "/" + IncidentesContrato.Bandera("si") + "/" + IncidentesContrato.Bandera(null));

        // 516xx de sql/51 -> HTTP; los demas errores SQL no se traducen.
        var mapa516 = new Dictionary<int, string>
        {
            { 51601, "403/SinPermiso" }, { 51610, "403/SinPermiso" }, { 51612, "403/SinPermiso" }, { 51606, "404/NoEncontrado" },
            { 51620, "404/NoEncontrado" }, { 51607, "409/Desactualizado" }, { 51604, "409/Duplicado" }, { 51611, "409/Duplicado" },
            { 51629, "409/Duplicado" }, { 51608, "409/SinCambios" }, { 51631, "409/IncidenteCerrado" }, { 51621, "400/SolicitudInvalida" },
            { 51632, "400/SolicitudInvalida" }, { 51660, "403/SinPermiso" }, { 51661, "400/SolicitudInvalida" },
            { 51662, "400/SolicitudInvalida" }, { 51663, "409/CargaExcelAbierta" },
        };
        foreach (var par in mapa516)
        {
            var e = IncidentesContrato.DesdeSql(ErrorSql(par.Key, "texto de sql/51"));
            Check("V error " + par.Key, par.Value, e == null ? "null" : e.Estado + "/" + e.Tipo);
        }
        Check("V error 229 (permiso de SQL) no se traduce", "null", IncidentesContrato.DesdeSql(ErrorSql(229, "The SELECT permission was denied")) == null ? "null" : "traducido");
        Check("V error 51599 no se traduce", true, IncidentesContrato.DesdeSql(ErrorSql(51599, "x")) == null);
        Check("V Responder: 51607 = 409 con el texto de sql/51", true,
              Responder(() => { throw ErrorSql(51607, "Otro usuario cambio este incidente"); }, out cuerpo) == 409 && cuerpo.Contains("Desactualizado") && cuerpo.Contains("Otro usuario"));
        Check("V Responder: texto de la base con acentos", true,
              Responder(() => { throw ErrorSql(51623, "Categoria invalida."); }, out cuerpo) == 400 && (cuerpo.Contains("Categor\\u00eda inv\\u00e1lida") || cuerpo.Contains("Categoría inválida")));
        Check("V Responder: procedimiento que falta (base sin sql/69) = 501", true,
              Responder(() => { throw ErrorSql(2812, "Could not find stored procedure 'inc.usp_Incidente_Editar'."); }, out cuerpo) == 501 && !cuerpo.Contains("usp_"));
        Check("V Responder: error SQL ajeno = 500 sin el texto del servidor", true,
              Responder(() => { throw ErrorSql(208, "Invalid object name 'inc.Secreto'"); }, out cuerpo) == 500 && !cuerpo.Contains("inc.Secreto"));
        Check("V Responder: excepcion cualquiera = 500 sin su texto", true,
              Responder(() => { throw new InvalidOperationException("ruta C:\\secreta"); }, out cuerpo) == 500 && !cuerpo.Contains("secreta"));

        Console.WriteLine(fallos == 0 ? "OK " + pasados : fallos + " FALLOS de " + (fallos + pasados));
        return fallos == 0 ? 0 : 1;
    }

    // ------------------------------------------------------------- ayudas
    static string Filtros(string s, string e, string c, string d, string h)
    {
        var f = IncidentesContrato.Filtros(s, e, c, d, h);
        return f.Severidades.Count + "/" + f.Estados.Count + "/" + f.Categorias.Count + "/" + f.DesdeUtc.HasValue + "/" + f.HastaUtc.HasValue;
    }

    static Func<string, string> Campos(Dictionary<string, string> d)
    {
        return delegate (string k) { string v; return d.TryGetValue(k, out v) ? v : null; };
    }

    static int Estado(Action a)
    {
        try { a(); return 200; }
        catch (IncidentesError ex) { return ex.Estado; }
    }

    // SqlException no tiene constructor publico: se arma como lo haria SqlClient.
    static SqlException ErrorSql(int numero, string mensaje)
    {
        var f = BindingFlags.NonPublic | BindingFlags.Instance;
        var ctor = typeof(SqlError).GetConstructors(f).OrderByDescending(c => c.GetParameters().Length).First();
        var args = ctor.GetParameters().Select(p =>
            p.ParameterType == typeof(int) ? (object)(p.Name.Contains("number") || p.Name.Contains("Number") ? numero : 0)
            : p.ParameterType == typeof(byte) ? (object)(byte)16
            : p.ParameterType == typeof(string) ? (object)(p.Name.ToLowerInvariant().Contains("message") ? mensaje : "x")
            : p.ParameterType == typeof(uint) ? (object)0u
            : null).ToArray();
        var error = (SqlError)ctor.Invoke(args);
        var col = (SqlErrorCollection)typeof(SqlErrorCollection).GetConstructor(f, null, Type.EmptyTypes, null).Invoke(null);
        typeof(SqlErrorCollection).GetMethod("Add", f).Invoke(col, new object[] { error });
        var crear = typeof(SqlException).GetMethods(BindingFlags.NonPublic | BindingFlags.Static)
            .Where(m => m.Name == "CreateException").OrderBy(m => m.GetParameters().Length).First();
        var pars = crear.GetParameters();
        var valores = new object[pars.Length];
        valores[0] = col; valores[1] = "11.0.0";
        return (SqlException)crear.Invoke(null, valores);
    }

    static int Responder(Func<object> trabajo, out string cuerpo)
    {
        var sw = new StringWriter();
        var ctx = Contexto(Lector, sw, "");
        IncidentesHttp.Responder(ctx, "prueba", trabajo);
        cuerpo = sw.ToString();
        HttpContext.Current = null;
        return ctx.Response.StatusCode;
    }

    // null = sin usuario; "" = anonimo.
    static HttpContext Contexto(string cuenta, StringWriter salida, string query)
    {
        var ctx = new HttpContext(new HttpRequest("x", "http://localhost/handlers/x.ashx", query), new HttpResponse(salida));
        if (cuenta != null)
            ctx.User = new GenericPrincipal(new GenericIdentity(cuenta, cuenta.Length == 0 ? "" : "Negotiate"), new string[0]);
        HttpContext.Current = ctx;
        return ctx;
    }

    static bool Modulo(string ruta, string cuenta, out int estado, out string cuerpo)
    {
        var sw = new StringWriter();
        var ctx = Contexto(cuenta, sw, "");
        var r = AdminAccesoModulo.Revisar(ctx, ruta);
        estado = ctx.Response.StatusCode;
        cuerpo = sw.ToString();
        HttpContext.Current = null;
        return r;
    }

    static int Correr(IHttpHandler h, string cuenta, string metodo, string query, bool mismoOrigen, out string cuerpo)
    {
        var sw = new StringWriter();
        var ctx = Contexto(cuenta, sw, query);
        typeof(HttpRequest).GetField("_httpMethod", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(ctx.Request, metodo);
        Cabecera(ctx.Request, "Sec-Fetch-Site", mismoOrigen ? "same-origin" : "cross-site");
        h.ProcessRequest(ctx);
        cuerpo = sw.ToString();
        HttpContext.Current = null;
        return ctx.Response.StatusCode;
    }

    static void Cabecera(HttpRequest req, string nombre, string valor)
    {
        var h = req.Headers;
        var t = typeof(NameObjectCollectionBase);
        var f = BindingFlags.NonPublic | BindingFlags.Instance;
        var ro = t.GetProperty("IsReadOnly", f);
        ro.SetValue(h, false, null);
        t.GetMethod("BaseSet", f, null, new[] { typeof(string), typeof(object) }, null)
         .Invoke(h, new object[] { nombre, new ArrayList { valor } });
        ro.SetValue(h, true, null);
    }
}
