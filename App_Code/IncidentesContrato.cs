// Contrato del modulo Gestion de incidentes (fase 1): roles y lo que puede
// cada uno, validacion de entrada y traduccion de errores a HTTP. Sin SQL ni
// HttpContext salvo en IncidentesHttp, para probarlo sin IIS
// (tools/tests/IncidentesContratoSmoke.cs).
//
// La base (sql/51_incidentes.sql) es la autoridad: vuelve a validar todo y a
// comprobar el rol de @Actor. Lo de aqui existe para responder 400/403 claros
// antes de abrir una conexion; los limites son los mismos que los de sql/51 y
// si cambia uno hay que cambiar el otro.

using System;
using System.Collections.Generic;
using System.Data.SqlClient;
using System.Globalization;
using System.Text.RegularExpressions;
using System.Web;
using System.Web.Script.Serialization;

public static class RolIncidentes
{
    public const string Lector = "LECTOR";
    public const string Respondedor = "RESPONDEDOR";
    // sql/63: registra como supervisor y edita solo registros de supervisores
    // (eso lo decide la base por fila).
    public const string Supervisor = "SUPERVISOR";
    public const string Coordinador = "COORDINADOR";
    public const string Admin = "ADMIN";

    public static readonly string[] Todos = { Lector, Respondedor, Supervisor, Coordinador, Admin };

    public static bool Valido(string rol)
    {
        return rol != null && Array.IndexOf(Todos, rol) >= 0;
    }
}

public enum AccionIncidentes
{
    Ver,
    Crear,
    // RESPONDEDOR solo en los incidentes en que participa: eso lo decide la
    // base por fila (usp_Incidente_Actualizar); aqui solo se descarta LECTOR.
    Actualizar,
    Asignar,
    AdministrarRoles,
    // BitacoraIM y Observaciones del historico (crit): solo el equipo, los
    // roles que registran incidentes. inc.usp_Historico_Detalle (sql/57)
    // aplica la misma regla con @Actor; el sitio la repite por si la base
    // aun no tiene sql/57.
    VerBitacoraHistorica,
    // sql/69: cambiar un registro del Excel (crit.Incidente) y marcar la
    // bitacora "Notificado / Enterado". Solo los Incident managers; quitar la
    // marca lo decide la base (solo ADMIN, 51660).
    EditarHistorico,
    Notificar,
}

public static class PermisosIncidentes
{
    // Sin rol (null) o con un valor desconocido: nada (falla cerrado).
    public static bool Puede(string rol, AccionIncidentes accion)
    {
        if (!RolIncidentes.Valido(rol)) return false;
        switch (accion)
        {
            case AccionIncidentes.Ver: return true;
            case AccionIncidentes.Actualizar: return rol != RolIncidentes.Lector;
            case AccionIncidentes.Crear: return rol == RolIncidentes.Supervisor || rol == RolIncidentes.Coordinador || rol == RolIncidentes.Admin;
            case AccionIncidentes.Asignar:
            case AccionIncidentes.EditarHistorico:
            case AccionIncidentes.Notificar:
            case AccionIncidentes.VerBitacoraHistorica: return rol == RolIncidentes.Coordinador || rol == RolIncidentes.Admin;
            case AccionIncidentes.AdministrarRoles: return rol == RolIncidentes.Admin;
            default: return false;
        }
    }

    public static Dictionary<string, object> Mapa(string rol)
    {
        var m = new Dictionary<string, object>();
        foreach (AccionIncidentes a in Enum.GetValues(typeof(AccionIncidentes)))
            m[Clave(a)] = Puede(rol, a);
        return m;
    }

    public static string Clave(AccionIncidentes a)
    {
        var s = a.ToString();
        return char.ToLowerInvariant(s[0]) + s.Substring(1);
    }
}

// Un rechazo con su estado HTTP y un "tipo" estable para la interfaz. El
// mensaje se muestra tal cual: nunca lleva detalles del servidor.
public sealed class IncidentesError : Exception
{
    public int Estado { get; private set; }
    public string Tipo { get; private set; }

    public IncidentesError(int estado, string tipo, string mensaje) : base(mensaje)
    {
        Estado = estado;
        Tipo = tipo;
    }

    public static IncidentesError Invalida(string mensaje) { return new IncidentesError(400, "SolicitudInvalida", mensaje); }
}

public sealed class FiltrosIncidentes
{
    public List<string> Severidades = new List<string>();
    public List<string> Estados = new List<string>();
    public List<string> Categorias = new List<string>();
    public DateTime? DesdeUtc;
    public DateTime? HastaUtc;     // exclusivo
    // sql/63: de quien son los KPIs. null = equipo de Incidentes (el default
    // de la base); asi el sitio no manda el parametro a una base sin sql/63.
    public string TipoRegistro;
}

public sealed class AfectadoIncidente
{
    public string Tipo;
    public string Clave;
    public string Descripcion;
}

public sealed class SolicitudCrearIncidente
{
    public Guid Token;
    public string Titulo;
    public string Descripcion;
    public string Severidad;
    public string Categoria;
    public string ImpactoNegocio;
    public DateTime? InicioImpactoUtc;
    public bool Restringido;
    public List<AfectadoIncidente> Afectados = new List<AfectadoIncidente>();
    // Campos del Excel (sql/59).
    public string Estado;
    public string Tipo;
    public string QuienNotifico;
    public string Aplicacion;
    public string CategoriaRuta;
    public string Ubicacion;
    public int? CantidadSucursales;
    public string TicketPadre;
    public int? TicketsRelacionados;
    public string TicketProblema;
    public string Resolutor;
    public string Solucion;
    public bool? LocucionIvr;
    public DateTime? OcurrioUtc;
    public DateTime? AvisoImUtc;
    public DateTime? WarRoomUtc;
    public DateTime? FinImpactoUtc;
    public string BitacoraEstado;
    public string BitacoraObservaciones;
    // sql/69: true = marcado al registrar; null = sin marcar (no se manda).
    public bool? Notificado;
    // sql/70: "Se reporta a Direccion", igual que Notificado.
    public bool? ReporteDireccion;
    // sql/76: Categoria de crit.Causa; la base la deja en NULL si la aplicacion no es de Modo Autonomo.
    public string CausaModoAutonomo;
}

public static class IncidentesContrato
{
    public const int MaxTitulo = 200;
    public const int MaxDescripcion = 4000;
    public const int MaxImpacto = 1000;
    public const int MaxAplicacion = 120;
    public const int MaxNotifico = 80;
    public const int MaxCategoriaRuta = 400;
    public const int MaxCausaModoAutonomo = 400;
    public const int MaxUbicacion = 200;
    public const int MaxTicketPadre = 400;
    public const int MaxTicketProblema = 100;
    public const int MaxResolutor = 150;
    public const int MaxSucursales = 5000;
    // En curso, En monitoreo, Resuelto, Cancelado (sql/69).
    public static readonly string[] EstadosAlta = { "ABIERTO", "MITIGADO", "RESUELTO", "CANCELADO" };
    public static readonly string[] TiposIncidente = { "MASIVO", "PUNTUAL", "INFORMATIVO" };
    public static readonly string[] EstadosBitacora = { "APLICA", "NA", "REVISAR", "OK" };
    public const int MaxAfectados = 200;
    public const int MaxAfectadoClave = 50;
    public const int MaxAfectadoDescripcion = 200;
    public const int MaxMotivo = 500;
    public const int MaxNombre = 200;
    public const int MaxCuenta = 256;
    public const int MaxRangoDias = 366;
    // El JSON de afectados entra por un campo de formulario: se acota antes
    // de deserializar (200 afectados de ~300 caracteres caben de sobra).
    public const int MaxJsonAfectados = 100000;

    public static readonly string[] Estados = { "ABIERTO", "EN_ATENCION", "MITIGADO", "RESUELTO", "CERRADO", "CANCELADO" };
    // Los que se aceptan al registrar. SISTEMA, SERVICIO y TIENDA ya no se ofrecen
    // (la base los sigue admitiendo por lo ya guardado); SUCURSAL requiere sql/72.
    public static readonly string[] TiposAfectado = { "SUCURSAL", "CITY_CLUB", "CEDIS", "CAD", "CORPORATIVO", "OTRO" };
    // Al editar (sql/73) se pueden conservar o quitar; agregarlos lo niega la base (51624).
    public static readonly string[] TiposAfectadoViejos = { "TIENDA", "SISTEMA", "SERVICIO" };
    public static readonly string[] RolesParticipante = { "RESPONSABLE", "APOYO" };

    private static readonly Regex Severidad = new Regex(@"^SEV[1-9]$", RegexOptions.CultureInvariant);
    private static readonly Regex ClaveCategoria = new Regex(@"^[A-Z_]{1,30}$", RegexOptions.CultureInvariant);
    private static readonly Regex Version = new Regex(@"^[0-9A-Fa-f]{16}$", RegexOptions.CultureInvariant);

    // ---------------- Filtros de la lista ----------------
    // Listas separadas por coma; vacio = sin filtro. Un valor desconocido es
    // 400 (no se ignora en silencio: la lista diria "filtrado" sin estarlo).
    // Fechas: dias de Mexico (aaaa-mm-dd), hasta incluido.
    public static FiltrosIncidentes Filtros(string severidades, string estados, string categorias, string desde, string hasta)
    {
        var f = new FiltrosIncidentes();
        foreach (var s in Lista(severidades))
        {
            if (!Severidad.IsMatch(s)) throw IncidentesError.Invalida("Severidad no valida: " + Recorte(s));
            f.Severidades.Add(s);
        }
        foreach (var s in Lista(estados))
        {
            if (Array.IndexOf(Estados, s) < 0) throw IncidentesError.Invalida("Estado no valido: " + Recorte(s));
            f.Estados.Add(s);
        }
        foreach (var s in Lista(categorias))
        {
            if (!ClaveCategoria.IsMatch(s)) throw IncidentesError.Invalida("Categoria no valida: " + Recorte(s));
            f.Categorias.Add(s);
        }
        DateTime d, h;
        var hayDesde = Dia(desde, "desde", out d);
        var hayHasta = Dia(hasta, "hasta", out h);
        if (hayDesde && hayHasta && h < d) throw IncidentesError.Invalida("La fecha final es anterior a la inicial.");
        if (hayDesde && hayHasta && (h - d).TotalDays > MaxRangoDias)
            throw IncidentesError.Invalida("El rango no puede pasar de " + MaxRangoDias + " dias.");
        if (hayDesde) f.DesdeUtc = MexicoAUtc(d);
        if (hayHasta) f.HastaUtc = MexicoAUtc(h.AddDays(1));
        return f;
    }

    private static List<string> Lista(string crudo)
    {
        var salida = new List<string>();
        if (string.IsNullOrWhiteSpace(crudo)) return salida;
        if (crudo.Length > 500) throw IncidentesError.Invalida("Filtro demasiado largo.");
        foreach (var parte in crudo.Split(','))
        {
            var v = parte.Trim().ToUpperInvariant();
            if (v.Length > 0 && !salida.Contains(v)) salida.Add(v);
        }
        return salida;
    }

    private static bool Dia(string crudo, string nombre, out DateTime dia)
    {
        dia = DateTime.MinValue;
        if (string.IsNullOrWhiteSpace(crudo)) return false;
        if (!DateTime.TryParseExact(crudo.Trim(), "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out dia))
            throw IncidentesError.Invalida("Fecha '" + nombre + "' no valida (aaaa-mm-dd).");
        return true;
    }

    // La zona del sitio sale de DashboardDataInfo (Mexico, UTC-06 fijo); se
    // deriva de ahi para no repetir el desfase.
    public static DateTime MexicoAUtc(DateTime local)
    {
        return DateTime.SpecifyKind(local - DesfaseMexico(), DateTimeKind.Utc);
    }

    // Hora de Mexico menos UTC (-6 h).
    public static TimeSpan DesfaseMexico()
    {
        var ancla = new DateTime(2000, 1, 1, 0, 0, 0, DateTimeKind.Utc);
        return DashboardDataInfo.UtcAPresentacion(ancla) - ancla;
    }

    // ---------------- Alta de incidente ----------------
    public static SolicitudCrearIncidente Crear(Func<string, string> campo)
    {
        var s = new SolicitudCrearIncidente();
        if (!Guid.TryParse(campo("token") ?? "", out s.Token) || s.Token == Guid.Empty)
            throw IncidentesError.Invalida("Falta el token de la captura (recarga la pagina).");
        s.Titulo = Texto(campo("titulo"), MaxTitulo, "titulo", false);
        s.Descripcion = Texto(campo("descripcion"), MaxDescripcion, "descripcion", false);
        s.ImpactoNegocio = Texto(campo("impacto"), MaxImpacto, "impacto", false);
        s.Severidad = (campo("severidad") ?? "").Trim().ToUpperInvariant();
        if (!Severidad.IsMatch(s.Severidad)) throw IncidentesError.Invalida("Severidad no valida.");
        s.Categoria = (campo("categoria") ?? "").Trim().ToUpperInvariant();
        if (!ClaveCategoria.IsMatch(s.Categoria)) throw IncidentesError.Invalida("Categoria no valida.");
        s.Restringido = Bandera(campo("restringido"));
        s.InicioImpactoUtc = InstanteMexico(campo("inicio_impacto"), "inicio del impacto");
        s.Afectados = Afectados(campo("afectados"));

        // Campos del Excel. Las mismas reglas que usp_Incidente_Crear (sql/59),
        // para responder 400 sin abrir conexion; la base las vuelve a aplicar.
        s.Estado = Opcion(campo("estado"), EstadosAlta, "estado") ?? "ABIERTO";
        s.Tipo = Opcion(campo("tipo"), TiposIncidente, "tipo");
        s.Aplicacion = Texto(campo("aplicacion"), MaxAplicacion, "aplicacion", true);
        s.QuienNotifico = Texto(campo("notifico"), MaxNotifico, "quien notifico", false);
        s.CategoriaRuta = Texto(campo("categoria_ruta"), MaxCategoriaRuta, "categoria del Excel", false);
        s.Ubicacion = Texto(campo("ubicacion"), MaxUbicacion, "tienda o ubicacion", false);
        s.CantidadSucursales = Entero(campo("sucursales"), 0, MaxSucursales, "cantidad de sucursales");
        s.TicketPadre = Texto(campo("ticket_padre"), MaxTicketPadre, "ticket padre", false);
        s.TicketsRelacionados = Entero(campo("tickets_relacionados"), 0, int.MaxValue, "numero de tickets");
        s.TicketProblema = Texto(campo("ticket_problema"), MaxTicketProblema, "ticket de problema", false);
        s.Resolutor = Texto(campo("resolutor"), MaxResolutor, "resolutor", false);
        s.Solucion = Texto(campo("solucion"), MaxDescripcion, "solucion", false);
        var ivr = (campo("locucion_ivr") ?? "").Trim();
        if (ivr.Length > 0 && ivr != "1" && ivr != "0") throw IncidentesError.Invalida("Locucion de IVR no valida.");
        s.LocucionIvr = ivr.Length == 0 ? (bool?)null : ivr == "1";
        s.OcurrioUtc = InstanteMexico(campo("ocurrio"), "hora en que paso");
        s.AvisoImUtc = InstanteMexico(campo("aviso_im"), "hora de aviso al IM");
        s.WarRoomUtc = InstanteMexico(campo("war_room"), "hora de war room");
        s.FinImpactoUtc = InstanteMexico(campo("fin_impacto"), "fin del impacto");
        s.BitacoraEstado = Opcion(campo("bitacora"), EstadosBitacora, "bitacora IM");
        s.BitacoraObservaciones = Texto(campo("bitacora_obs"), MaxDescripcion, "observaciones de la bitácora", false);
        s.Notificado = Bandera(campo("notificado")) ? true : (bool?)null;
        s.ReporteDireccion = Bandera(campo("reporte_direccion")) ? true : (bool?)null;
        s.CausaModoAutonomo = Texto(campo("causa_modo_autonomo"), MaxCausaModoAutonomo, "causa de Modo Autónomo", false);
        if (s.InicioImpactoUtc == null) throw IncidentesError.Invalida("Falta el inicio del impacto.");
        if (s.FinImpactoUtc == null && s.Estado == "RESUELTO")
            throw IncidentesError.Invalida("Falta el fin del impacto: un incidente resuelto debe tenerlo.");
        if (s.FinImpactoUtc < s.InicioImpactoUtc) throw IncidentesError.Invalida("El fin del impacto es anterior al inicio.");
        return s;
    }

    // "aaaa-mm-ddThh:mm" en hora de Mexico (lo que da <input type="datetime-local">).
    public static DateTime? InstanteMexico(string crudo)
    {
        return InstanteMexico(crudo, "inicio del impacto");
    }

    public static DateTime? InstanteMexico(string crudo, string nombre)
    {
        if (string.IsNullOrWhiteSpace(crudo)) return null;
        DateTime local;
        if (!DateTime.TryParseExact(crudo.Trim(), new[] { "yyyy-MM-ddTHH:mm", "yyyy-MM-ddTHH:mm:ss" },
                                    CultureInfo.InvariantCulture, DateTimeStyles.None, out local))
            throw IncidentesError.Invalida("Fecha de " + nombre + " no valida (aaaa-mm-ddThh:mm).");
        return MexicoAUtc(local);
    }

    // Vacio = null; si no, uno de los valores (sin distinguir mayusculas).
    public static string Opcion(string crudo, string[] valores, string nombre)
    {
        var v = (crudo ?? "").Trim().ToUpperInvariant();
        if (v.Length == 0) return null;
        if (Array.IndexOf(valores, v) < 0) throw IncidentesError.Invalida("Valor de " + nombre + " no valido.");
        return v;
    }

    public static int? Entero(string crudo, int min, int max, string nombre)
    {
        var v = (crudo ?? "").Trim();
        if (v.Length == 0) return null;
        int n;
        if (!int.TryParse(v, NumberStyles.None, CultureInfo.InvariantCulture, out n) || n < min || n > max)
            throw IncidentesError.Invalida("El campo " + nombre + " debe ser un entero entre " + min + " y " + max + ".");
        return n;
    }

    public static List<AfectadoIncidente> Afectados(string json)
    {
        var salida = new List<AfectadoIncidente>();
        if (string.IsNullOrWhiteSpace(json)) return salida;
        if (json.Length > MaxJsonAfectados) throw IncidentesError.Invalida("Demasiados afectados.");
        object raiz;
        try { raiz = new JavaScriptSerializer { MaxJsonLength = MaxJsonAfectados }.DeserializeObject(json); }
        catch (ArgumentException) { throw IncidentesError.Invalida("Afectados: JSON no valido."); }
        catch (InvalidOperationException) { throw IncidentesError.Invalida("Afectados: JSON no valido."); }
        var arreglo = raiz as object[];
        if (arreglo == null) throw IncidentesError.Invalida("Afectados: se esperaba una lista.");
        if (arreglo.Length > MaxAfectados) throw IncidentesError.Invalida("Mas de " + MaxAfectados + " afectados.");
        var vistos = new HashSet<string>(StringComparer.Ordinal);
        foreach (var o in arreglo)
        {
            var d = o as Dictionary<string, object>;
            if (d == null) throw IncidentesError.Invalida("Afectados: cada elemento debe ser un objeto.");
            var a = new AfectadoIncidente
            {
                Tipo = (Cadena(d, "tipo") ?? "").Trim().ToUpperInvariant(),
                Clave = Texto(Cadena(d, "clave"), MaxAfectadoClave, "clave del afectado", false),
                Descripcion = Texto(Cadena(d, "descripcion"), MaxAfectadoDescripcion, "descripcion del afectado", true),
            };
            if (Array.IndexOf(TiposAfectado, a.Tipo) < 0) throw IncidentesError.Invalida("Tipo de afectado no valido.");
            if (a.Clave != null)
            {
                a.Clave = a.Clave.ToUpperInvariant();
                if (!vistos.Add(a.Tipo + "|" + a.Clave)) throw IncidentesError.Invalida("Un afectado esta repetido (mismo tipo y clave).");
            }
            salida.Add(a);
        }
        return salida;
    }

    private static string Cadena(Dictionary<string, object> d, string clave)
    {
        object v;
        if (!d.TryGetValue(clave, out v) || v == null) return null;
        var s = v as string;
        if (s == null) throw IncidentesError.Invalida("Afectados: '" + clave + "' debe ser texto.");
        return s;
    }

    // Recortado; vacio = null. Obligatorio y vacio, o mas largo que el
    // limite: 400 (nunca se recorta en silencio).
    public static string Texto(string crudo, int max, string nombre, bool obligatorio)
    {
        var v = crudo == null ? null : crudo.Trim();
        if (string.IsNullOrEmpty(v))
        {
            if (obligatorio) throw IncidentesError.Invalida("Falta " + nombre + ".");
            return null;
        }
        if (v.Length > max) throw IncidentesError.Invalida("El campo " + nombre + " pasa de " + max + " caracteres.");
        return v;
    }

    public static bool Bandera(string crudo)
    {
        var v = (crudo ?? "").Trim();
        return v == "1" || string.Equals(v, "true", StringComparison.OrdinalIgnoreCase);
    }

    public static int Id(string crudo)
    {
        int id;
        if (!int.TryParse((crudo ?? "").Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out id) || id <= 0)
            throw IncidentesError.Invalida("Identificador no valido.");
        return id;
    }

    // rowversion (8 bytes) <-> 16 hex. Es lo que la interfaz devuelve tal como
    // lo recibio; no se interpreta.
    public static byte[] VersionDe(string crudo)
    {
        var v = (crudo ?? "").Trim();
        if (!Version.IsMatch(v)) throw IncidentesError.Invalida("Falta la version del registro (recarga).");
        var b = new byte[8];
        for (var i = 0; i < 8; i++) b[i] = Convert.ToByte(v.Substring(i * 2, 2), 16);
        return b;
    }

    public static string VersionTexto(object valor)
    {
        var b = valor as byte[];
        return b == null ? null : BitConverter.ToString(b).Replace("-", "");
    }

    // DOMINIO\cuenta en mayusculas, como la guarda el modelo central (la base revalida).
    public static string Cuenta(string crudo)
    {
        var v = (crudo ?? "").Trim();
        string dominio, usuario;
        IdentidadWindows.Separar(v, out dominio, out usuario);
        if (v.Length == 0 || v.Length > MaxCuenta || dominio == null || usuario == null
            || usuario.IndexOfAny(new[] { ' ', '@', '/' }) >= 0 || dominio.IndexOfAny(new[] { ' ', '@', '/', '\\' }) >= 0)
            throw IncidentesError.Invalida("Cuenta no valida: se espera DOMINIO\\cuenta.");
        return v.ToUpperInvariant();
    }

    // sql/63. Vacio = null (sin filtro, o el default de quien lo use).
    public static readonly string[] TiposRegistro = { "INCIDENTES", "SUPERVISOR" };
    public static string TipoRegistro(string crudo)
    {
        var v = (crudo ?? "").Trim().ToUpperInvariant();
        if (v.Length == 0) return null;
        if (Array.IndexOf(TiposRegistro, v) < 0) throw IncidentesError.Invalida("Registrado por: INCIDENTES o SUPERVISOR.");
        return v;
    }

    public static IncidentesError SinSql63()
    {
        return new IncidentesError(501, "SinMigracion", "El filtro por tipo de registro aun no esta instalado en la base (sql/63).");
    }

    public static string Rol(string crudo)
    {
        var v = (crudo ?? "").Trim().ToUpperInvariant();
        if (!RolIncidentes.Valido(v)) throw IncidentesError.Invalida("Rol no valido.");
        return v;
    }

    public static string RolParticipante(string crudo)
    {
        var v = (crudo ?? "").Trim().ToUpperInvariant();
        if (Array.IndexOf(RolesParticipante, v) < 0) throw IncidentesError.Invalida("Rol de participante no valido.");
        return v;
    }

    // ---------------- Edicion (sql/69) ----------------
    // El navegador manda solo lo que la persona cambio, como JSON
    // {"CAMPO": "valor" | null}; null o vacio = dejar el campo vacio. La lista
    // de campos es la de inc.usp_Incidente_Editar / _Historico_Editar: un
    // campo de mas es 400 aqui y 51661 en la base.
    public static readonly string[] CamposEdicion = {
        "ESTADO", "TIPO", "SEVERIDAD", "CATEGORIA", "RESTRINGIDO", "TITULO", "DESCRIPCION", "IMPACTO", "APLICACION",
        "NOTIFICO", "CATEGORIA_RUTA", "UBICACION", "SUCURSALES", "TICKET_PADRE", "TICKETS_RELACIONADOS",
        "TICKET_PROBLEMA", "RESOLUTOR", "SOLUCION", "LOCUCION_IVR", "OCURRIO", "AVISO_IM", "WAR_ROOM", "INICIO",
        "FIN", "BITACORA_OBS", "REPORTE_DIRECCION", "AFECTADOS", "CAUSA_MODO_AUTONOMO" };
    // Hora de Mexico en el formulario; a la base van en UTC.
    public static readonly string[] FechasEdicion = { "OCURRIO", "AVISO_IM", "WAR_ROOM", "INICIO", "FIN" };
    public static readonly string[] CamposEdicionHistorico = {
        "TIPO", "NOTIFICO", "HORA_INCIDENTE", "HORA_AVISO", "HORA_WR", "INICIO", "FIN", "TIENDA", "SUCURSALES",
        "TICKET_PADRE", "TICKETS_RELACIONADOS", "TICKET_PROBLEMA", "SEVERIDAD", "ESTADO", "RESOLUTOR", "APLICACION",
        "CATEGORIA", "DESCRIPCION", "SOLUCION", "LOCUCION_IVR", "OBSERVACIONES" };
    public const int MaxJsonCambios = 200000;
    public const int MaxValorCambio = 8000;
    private static readonly Regex VersionHistorico = new Regex(@"^[0-9A-Fa-f]{64}$", RegexOptions.CultureInvariant);

    public static Dictionary<string, string> CambiosIncidente(string json)
    {
        var c = Cambios(json, CamposEdicion);
        foreach (var f in FechasEdicion)
        {
            string v;
            if (!c.TryGetValue(f, out v) || v == null) continue;
            c[f] = InstanteMexico(v, "la fecha (" + f.ToLowerInvariant().Replace('_', ' ') + ")").Value
                .ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture);
        }
        string af;
        if (c.TryGetValue("AFECTADOS", out af) && af != null) c["AFECTADOS"] = TiposEdicion(af);
        return c;
    }

    // "SUCURSAL,CEDIS" -> tipos conocidos, sin repetir, en orden fijo; vacio = ninguno.
    private static string TiposEdicion(string crudo)
    {
        var tipos = new List<string>();
        foreach (var parte in crudo.Split(','))
        {
            var t = parte.Trim().ToUpperInvariant();
            if (t.Length == 0 || tipos.Contains(t)) continue;
            if (Array.IndexOf(TiposAfectado, t) < 0 && Array.IndexOf(TiposAfectadoViejos, t) < 0)
                throw IncidentesError.Invalida("Tipo de afectado no valido: " + Recorte(t));
            tipos.Add(t);
        }
        tipos.Sort(StringComparer.Ordinal);
        return tipos.Count == 0 ? null : string.Join(",", tipos);
    }

    // Fechas y horas del Excel van SIN zona, tal como estan en crit.
    public static Dictionary<string, string> CambiosHistorico(string json)
    {
        var c = Cambios(json, CamposEdicionHistorico);
        foreach (var k in new List<string>(c.Keys))
        {
            var v = c[k];
            if (v == null) continue;
            DateTime d;
            if (k == "INICIO" || k == "FIN")
            {
                if (!DateTime.TryParseExact(v, new[] { "yyyy-MM-ddTHH:mm", "yyyy-MM-ddTHH:mm:ss" }, CultureInfo.InvariantCulture, DateTimeStyles.None, out d))
                    throw IncidentesError.Invalida("La fecha de " + (k == "INICIO" ? "inicio" : "fin") + " no es válida (aaaa-mm-dd hh:mm).");
                c[k] = d.ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture);
            }
            else if (k.StartsWith("HORA_", StringComparison.Ordinal))
            {
                if (!DateTime.TryParseExact(v, new[] { "H:mm", "H:mm:ss" }, CultureInfo.InvariantCulture, DateTimeStyles.None, out d))
                    throw IncidentesError.Invalida("Una hora no es válida (hh:mm).");
                c[k] = d.ToString("HH:mm:ss", CultureInfo.InvariantCulture);
            }
        }
        return c;
    }

    public static Dictionary<string, string> Cambios(string json, string[] permitidos)
    {
        if (string.IsNullOrWhiteSpace(json)) throw IncidentesError.Invalida("No hay cambios que guardar.");
        if (json.Length > MaxJsonCambios) throw IncidentesError.Invalida("Los cambios son demasiado grandes.");
        object raiz;
        try { raiz = new JavaScriptSerializer { MaxJsonLength = MaxJsonCambios }.DeserializeObject(json); }
        catch (ArgumentException) { throw IncidentesError.Invalida("Los cambios no llegaron bien; recarga la página."); }
        catch (InvalidOperationException) { throw IncidentesError.Invalida("Los cambios no llegaron bien; recarga la página."); }
        var d = raiz as Dictionary<string, object>;
        if (d == null || d.Count == 0) throw IncidentesError.Invalida("No hay cambios que guardar.");
        var salida = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var kv in d)
        {
            var campo = (kv.Key ?? "").Trim().ToUpperInvariant();
            if (Array.IndexOf(permitidos, campo) < 0) throw IncidentesError.Invalida("Ese campo no se puede editar: " + Recorte(campo) + ".");
            string v;
            if (kv.Value == null) v = null;
            else if (kv.Value is string) v = ((string)kv.Value).Trim();
            else if (kv.Value is bool) v = (bool)kv.Value ? "1" : "0";
            else if (kv.Value is int || kv.Value is long || kv.Value is decimal) v = Convert.ToString(kv.Value, CultureInfo.InvariantCulture);
            else throw IncidentesError.Invalida("Valor no válido para " + campo.ToLowerInvariant() + ".");
            if (v != null && v.Length == 0) v = null;
            if (v != null && v.Length > MaxValorCambio) throw IncidentesError.Invalida("Un texto pasa de " + MaxValorCambio + " caracteres.");
            salida[campo] = v;
        }
        return salida;
    }

    // Huella de inc.tvf_HistoricoVersion: 32 bytes en 64 hex.
    public static byte[] VersionHistoricoDe(string crudo)
    {
        var v = (crudo ?? "").Trim();
        if (!VersionHistorico.IsMatch(v)) throw IncidentesError.Invalida("Falta la versión del registro; recarga el detalle.");
        var b = new byte[32];
        for (var i = 0; i < 32; i++) b[i] = Convert.ToByte(v.Substring(i * 2, 2), 16);
        return b;
    }

    public static bool Origen(string crudo, out string origen)
    {
        origen = (crudo ?? "").Trim().ToUpperInvariant();
        return origen == "SITIO" || origen == "EXCEL";
    }

    private static string Recorte(string s)
    {
        return s.Length <= 20 ? s : s.Substring(0, 20) + "...";
    }

    // ---------------- Errores de sql/51 -> HTTP ----------------
    // Solo los THROW 516xx propios: su texto lo escribio sql/51 y no lleva
    // nada del servidor. Cualquier otro error SQL sigue el camino generico
    // (DashboardHandler.MensajeSeguro).
    public static IncidentesError DesdeSql(SqlException ex)
    {
        if (ex == null || ex.Number < 51600 || ex.Number > 51699) return null;
        return DesdeNumero(ex.Number, ex.Message);
    }

    public static IncidentesError DesdeNumero(int numero, string mensaje)
    {
        int estado; string tipo;
        switch (numero)
        {
            case 51601: case 51610: case 51612: case 51655: case 51656: case 51660: estado = 403; tipo = "SinPermiso"; break;
            // Solo con una base sin sql/71 (o tras 71R).
            case 51663: estado = 409; tipo = "CargaExcelAbierta"; break;
            case 51606: case 51620: estado = 404; tipo = "NoEncontrado"; break;
            case 51607: estado = 409; tipo = "Desactualizado"; break;
            case 51604: case 51611: case 51629: estado = 409; tipo = "Duplicado"; break;
            case 51608: estado = 409; tipo = "SinCambios"; break;
            case 51631: estado = 409; tipo = "IncidenteCerrado"; break;
            default: estado = 400; tipo = "SolicitudInvalida"; break;
        }
        return new IncidentesError(estado, tipo, mensaje);
    }

    // Los mensajes de sql/51-64 y de varias clases del sitio se escribieron
    // sin acentos. Se corrigen al responder (IncidentesHttp.Escribir), para no
    // volver a crear 20 procedimientos por ortografia. Solo palabras y frases
    // cuyo acento no cambia con el contexto en un mensaje de error.
    private static readonly string[][] SinAcento = {
        new[] { "usuario cambio", "usuario cambió" }, new[] { "esta repetido", "está repetido" },
        new[] { "esta cerrado", "está cerrado" }, new[] { "asigna el.", "asigna él." },
        new[] { "modulo", "módulo" }, new[] { "Gestion", "Gestión" }, new[] { "invalida", "inválida" },
        new[] { "invalido", "inválido" }, new[] { "Invalida", "Inválida" }, new[] { "cambiala", "cámbiala" },
        new[] { "descripcion", "descripción" }, new[] { "solucion", "solución" }, new[] { "aplicacion", "aplicación" },
        new[] { "titulo", "título" }, new[] { "Titulo", "Título" }, new[] { "maximo", "máximo" },
        new[] { "sesion", "sesión" }, new[] { "region", "región" }, new[] { "despues", "después" },
        new[] { "dias", "días" }, new[] { "busqueda", "búsqueda" }, new[] { "Pagina", "Página" },
        new[] { "mas", "más" }, new[] { "Mas", "Más" }, new[] { "bitacora", "bitácora" }, new[] { "Periodo", "Período" },
        new[] { "periodo", "período" }, new[] { "Categoria", "Categoría" }, new[] { "categoria", "categoría" },
        new[] { "valida", "válida" }, new[] { "valido", "válido" }, new[] { "Accion", "Acción" }, new[] { "accion", "acción" },
        new[] { "version", "versión" }, new[] { "pagina", "página" }, new[] { "aun no", "aún no" }, new[] { "no esta", "no está" },
        new[] { "rechazo la", "rechazó la" }, new[] { "rechazo el", "rechazó el" }, new[] { "notifico", "notificó" }, new[] { "ubicacion", "ubicación" }, new[] { "numero", "número" },
        new[] { "Locucion", "Locución" }, new[] { "locucion", "locución" }, new[] { "conexion", "conexión" },
    };

    public static string Acentos(string mensaje)
    {
        if (string.IsNullOrEmpty(mensaje)) return mensaje;
        foreach (var par in SinAcento)
            mensaje = Regex.Replace(mensaje, @"(?<![\p{L}\\])" + Regex.Escape(par[0]) + @"(?!\p{L})", par[1], RegexOptions.CultureInvariant);
        return mensaje;
    }
}

// Respuesta JSON de los handlers incidentes_*: el contrato {error, tipo} de
// DashboardHandler, con el estado del rechazo cuando es nuestro.
public static class IncidentesHttp
{
    public static void Responder(HttpContext context, string categoria, Func<object> trabajo)
    {
        var r = context.Response;
        r.ContentType = "application/json; charset=utf-8";
        r.Cache.SetCacheability(HttpCacheability.NoCache);
        r.TrySkipIisCustomErrors = true;
        // El Excel del historico (hasta 5000 filas con texto libre) pasa del
        // tope por omision de JavaScriptSerializer (2 MB).
        var json = new JavaScriptSerializer { MaxJsonLength = 32 * 1024 * 1024 };
        try
        {
            CompresionRespuesta.EscribirJson(context, json.Serialize(trabajo()));
        }
        catch (IncidentesError ex)
        {
            Escribir(r, json, ex.Estado, ex.Tipo, ex.Message);
        }
        catch (HttpRequestValidationException)
        {
            Escribir(r, json, 400, "TextoNoPermitido", "El texto no se puede guardar porque parece código HTML (por ejemplo \"<x\"). Quita los signos < y >.");
        }
        catch (SqlException ex)
        {
            var propio = IncidentesContrato.DesdeSql(ex);
            if (propio != null) { Escribir(r, json, propio.Estado, propio.Tipo, propio.Message); return; }
            // 2812: el procedimiento no existe (base sin la migracion que el sitio ya usa).
            if (ex.Number == 2812) { Escribir(r, json, 501, "SinMigracion", "Esta función aún no está instalada en la base de datos. Avisa al administrador del tablero."); return; }
            int estado; string tipo;
            if (AutorizacionAdmin.Estado(ex, out estado, out tipo)) { Escribir(r, json, estado, tipo, ex.Message); return; }
            DashboardHandler.Registrar(categoria, ex);
            Escribir(r, json, 500, ex.GetType().Name, DashboardHandler.MensajeSeguro(ex));
        }
        catch (Exception ex)
        {
            DashboardHandler.Registrar(categoria, ex);
            Escribir(r, json, 500, ex.GetType().Name, DashboardHandler.MensajeSeguro(ex));
        }
    }

    public static void Escribir(HttpResponse r, JavaScriptSerializer json, int estado, string tipo, string mensaje)
    {
        r.Clear();
        r.StatusCode = estado;
        r.TrySkipIisCustomErrors = true;
        r.ContentType = "application/json; charset=utf-8";
        r.Cache.SetCacheability(HttpCacheability.NoCache);
        r.Write(json.Serialize(new Dictionary<string, object> { { "error", IncidentesContrato.Acentos(mensaje) }, { "tipo", tipo } }));
    }
}
