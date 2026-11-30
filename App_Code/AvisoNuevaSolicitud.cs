// NEW_REQUEST de verdad: aviso al chat de revisores (Power Automate,
// App_Code/AvisoTeams.cs) cuando una solicitud NUEVA quedo guardada.
// Contrato (AvisoTeams.ComoTexto): NEW_REQUEST|tipo|correo|nombre|numero|fecha.
//
//   Iniciativa(resultado)   handlers/admin_iniciativas_validar.ashx, despues de
//                           IniciativaService.Solicitar (adm.usp_SolicitudIniciativa_Crear).
//   Cambio(id, repetida, quien, rol)
//                           handlers/admin_iniciativas_solicitudes.ashx (accion=enviar),
//                           despues de SolicitudesCambio.Almacen.Enviar
//                           (adm.usp_SolicitudCambio_Crear).
//
// CUANDO: solo con la solicitud confirmada. Los dos procedimientos devuelven
// sus OUTPUT despues de su COMMIT (un error lanza y aqui no se llega). Una
// NUEVA avisa (Initiative: Guardada y Nuevo; Change request: Repetida =
// false). El mismo token / llave otra vez (Nuevo = false / Repetida = 1) solo
// avisa para recuperar un aviso perdido (abajo). Modificar / reemplazar
// (sql/41, sql/42) NO avisa todavia: es una decision pendiente.
//
// AVISO PERDIDO TRAS EL COMMIT: si el alta se confirmo pero el request murio
// antes de avisar (tiempo agotado de SQL despues del COMMIT, reciclaje del
// pool), el navegador reintenta con el MISMO token / llave y la base contesta
// Nuevo = false / Repetida = 1: sin esto el aviso no saldria nunca. Por eso
// un reintento SI avisa cuando (a) la fila se guardo hace menos de
// VentanaRecuperacion y (b) este proceso no registro ya un intento para ese
// numero (Intentos). Un intento cuenta aunque haya fallado: un timeout puede
// haber llegado a Power Automate, y reenviarlo seria un duplicado. Limite
// aceptado: Intentos vive en memoria; si el pool se recicla ENTRE un aviso
// que si salio y un reintento dentro de la ventana, sale un duplicado. Para
// cerrarlo del todo haria falta marcar el intento en la base (sin cambio de
// BD aprobado).
//
// NUNCA LANZA y nunca cambia la respuesta: la solicitud ya esta guardada. Un
// fallo (Power Automate, la lectura del solicitante) se registra en la traza
// (categoria AvisoTeams) sin URL ni datos personales. Sin TeamsWebhookUrl no
// hace nada, ni consulta la base.
//
// DATOS
//   Initiative: correo y nombre GUARDADOS por el alta (resultado.Destinatarios:
//     la foto de adm.SolicitudIniciativa.SolicitanteCorreo / SolicitanteNombre)
//     y el numero que devolvio (#0000142).
//   Change request: la base solo guarda la cuenta (SolicitadoPor = quien).
//     Correo: el de CatPersona si la cuenta se resuelve a UNA persona
//     (SolicitudesCambio.CorreosSolicitante, la regla de IdentidadAcuse); si
//     no y el rol es ADM / MOD, el UNICO dbo.UsuariosAdmin.CorreoUsuario
//     (CorreoAdmin.Elegir) - la misma regla que Nueva solicitud
//     (DestinatariosSolicitud.Resolver). Nombre: el que muestra la cola de
//     cambios (NombreSolicitante.Elegir: UsuariosAdmin.NombreSolicitante,
//     luego CatPersona). Numero #<IdSolicitud> (como la pantalla).
//   Sin correo o sin nombre inequivoco: su posicion va vacia y el aviso sale
//     igual (es para los revisores, no enruta). Nunca se inventa ni se arma
//     cuenta@soriana.com.
//   Fecha: la del servidor al avisar, en la zona de presentacion del sitio
//     (DashboardDataInfo.UtcAPresentacion: Mexico, UTC-06 fijo), aaaa-mm-dd.
//     No la del navegador.
//
// Pruebas: tools/tests/AvisoNuevaSolicitudSmoke.cs y la seccion AV de
// tools/tests/SolicitudesCambioHttpSmoke.cs (sin red ni SQL).

using System;
using System.Collections.Generic;
using System.Globalization;

public sealed class SolicitanteAviso
{
    public string Correo;   // null si no hay uno inequivoco
    public string Nombre;   // null si no hay uno verificado
}

public static class AvisoNuevaSolicitud
{
    // Las pruebas cambian estas tres; el sitio usa las de abajo.
    public static Func<AvisoTeams> Avisador = delegate { return AvisoTeams.Sitio; };
    public static Func<DateTime> AhoraUtc = delegate { return DateTime.UtcNow; };
    public static Func<IdentidadWindows, string, SolicitanteAviso> SolicitanteCambio = ResolverSolicitanteCambio;
    // FechaSolicitudUtc de una solicitud de cambio; solo se lee en un reintento.
    public static Func<int, DateTime?> FechaCambioUtc = LeerFechaCambioUtc;
    public static RegistroIntentosAviso Intentos = new RegistroIntentosAviso();
    public static readonly TimeSpan VentanaRecuperacion = TimeSpan.FromMinutes(30);

    public static string Fecha(DateTime utc)
    {
        return DashboardDataInfo.UtcAPresentacion(utc).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    }

    // null = no aplica (no es una solicitud nueva confirmada, o es un
    // reintento ya avisado / fuera de la ventana): no se intento.
    public static ResultadoAvisoTeams? Iniciativa(ValidadorIniciativa.Resultado r)
    {
        try
        {
            if (r == null || !r.Valida || !r.Guardada || r.ReemplazaA > 0 || r.Numero == null) return null;
            var clave = "I" + r.Numero.ToString();
            if (!Reclamar(clave, r.Nuevo, r.FechaGuardadaUtc)) return null;
            var avisador = Avisador();
            if (avisador == null || !avisador.Configurado()) return ResultadoAvisoTeams.Desactivado;
            var d = r.Destinatarios;
            return avisador.Enviar(Aviso(AvisoTeams.TipoIniciativa, d == null ? null : d.SolicitanteCorreo,
                                         d == null ? null : d.SolicitanteNombre, r.Numero.ToString()));
        }
        catch (Exception ex)
        {
            Registrar("Aviso NEW_REQUEST de iniciativa no enviado: " + ex.GetType().Name + ".");
            return ResultadoAvisoTeams.Fallido;
        }
    }

    // null = no aplica (id invalido, o repetida ya avisada / fuera de la
    // ventana): no se intento.
    public static ResultadoAvisoTeams? Cambio(int idSolicitud, bool repetida, IdentidadWindows quien, string rol)
    {
        var numero = "#" + idSolicitud.ToString(CultureInfo.InvariantCulture);
        try
        {
            if (idSolicitud <= 0) return null;
            DateTime? guardada = null;
            if (repetida && !Intentos.Existe("C" + numero))
            {
                try { guardada = FechaCambioUtc(idSolicitud); }
                catch (Exception ex) { Registrar("Fecha de la solicitud de cambio " + numero + " no leida: " + ex.GetType().Name + "."); }
            }
            if (!Reclamar("C" + numero, !repetida, guardada)) return null;
            var avisador = Avisador();
            if (avisador == null || !avisador.Configurado()) return ResultadoAvisoTeams.Desactivado;
            SolicitanteAviso s = null;
            try { s = SolicitanteCambio(quien, rol); }
            catch (Exception ex)
            {
                // Sin solicitante el aviso sale igual (posiciones vacias).
                Registrar("Solicitante de la solicitud de cambio " + numero + " no leido: " + ex.GetType().Name + ".");
            }
            return avisador.Enviar(Aviso(AvisoTeams.TipoCambio, s == null ? null : s.Correo, s == null ? null : s.Nombre, numero));
        }
        catch (Exception ex)
        {
            Registrar("Aviso NEW_REQUEST de la solicitud de cambio " + numero + " no enviado: " + ex.GetType().Name + ".");
            return ResultadoAvisoTeams.Fallido;
        }
    }

    // true = este request debe avisar. Un alta nueva siempre avisa, salvo que
    // un reintento concurrente ya la haya recuperado (la base devuelve Nuevo
    // = 1 a uno solo, pero el reintento puede llegar a este punto primero).
    // Un reintento solo avisa dentro de la ventana y si nadie lo intento.
    private static bool Reclamar(string clave, bool nuevo, DateTime? guardadaUtc)
    {
        var ahora = AhoraUtc();
        if (nuevo) return Intentos.MarcarNuevo(clave, ahora);
        if (!guardadaUtc.HasValue) return false;
        var edad = ahora - DateTime.SpecifyKind(guardadaUtc.Value, DateTimeKind.Utc);
        // Unos minutos de tolerancia: FechaUtc es el reloj del servidor SQL.
        if (edad < TimeSpan.FromMinutes(-5) || edad > VentanaRecuperacion) return false;
        return Intentos.MarcarRecuperacion(clave, ahora);
    }

    private static DateTime? LeerFechaCambioUtc(int idSolicitud)
    {
        return FechaDeDetalle(SolicitudesCambio.Almacen.Detalle(idSolicitud));
    }

    // "fecha_solicitud_utc" del detalle de la cola (aaaa-mm-ddThh:mm:ssZ).
    public static DateTime? FechaDeDetalle(Dictionary<string, object> d)
    {
        object v;
        if (d == null || !d.TryGetValue("fecha_solicitud_utc", out v) || !(v is string)) return null;
        DateTime f;
        return DateTime.TryParseExact((string)v, "yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture,
                                      DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out f)
            ? f : (DateTime?)null;
    }

    private static AvisoSolicitud Aviso(string tipo, string correo, string nombre, string numero)
    {
        return new AvisoSolicitud
        {
            Evento = AvisoTeams.NuevaSolicitud, Tipo = tipo, SolicitanteEmail = correo, SolicitanteNombre = nombre,
            RequestNumber = numero, Fecha = Fecha(AhoraUtc()),
        };
    }

    // La regla de DATOS (Change request) con las fuentes del sitio
    // (SolicitudesCambio.PersonasSolicitante y NombreSolicitante.Fuente, que
    // las pruebas cambian). Correo y Nombre pueden venir null; null entero
    // solo sin cuenta autenticada.
    public static SolicitanteAviso ResolverSolicitanteCambio(IdentidadWindows quien, string rol)
    {
        if (quien == null || !quien.Autenticada || string.IsNullOrWhiteSpace(quien.Original)) return null;
        var cuenta = quien.Original;
        var cuentas = new[] { cuenta };

        IList<PersonaCatalogo> personas = null;
        try { personas = SolicitudesCambio.PersonasSolicitante(); }
        catch (Exception ex) { DashboardHandler.Registrar("AvisoNuevaSolicitud", ex); }
        string correoCat = null, nombreCat = null;
        if (personas != null)
        {
            SolicitudesCambio.CorreosSolicitante(cuentas, personas).TryGetValue(cuenta, out correoCat);
            IdentidadAcuse.NombresPorCuenta(cuentas, personas).TryGetValue(cuenta, out nombreCat);
        }

        FichaUsuarioAdmin ficha;
        NombreSolicitante.LeerSinFallar(cuentas).TryGetValue(NombreSolicitante.Clave(cuenta) ?? "", out ficha);

        var correo = correoCat;
        if (correo == null && RolAdmin.EsElevado(rol) && ficha != null) correo = CorreoAdmin.Elegir(ficha.Correos);
        correo = IdentidadAcuse.ClaveCorreo(correo);
        if (!DestinatariosSolicitud.EsCorreo(correo)) correo = null;

        var visible = NombreSolicitante.Elegir(cuenta, ficha, nombreCat, null);
        var esNombre = visible.Fuente == NombreSolicitante.FuenteNombreAdmin || visible.Fuente == NombreSolicitante.FuenteNombreVerificado;
        return new SolicitanteAviso { Correo = correo, Nombre = esNombre ? visible.Texto : null };
    }

    private static void Registrar(string mensaje)
    {
        try { DashboardHandler.Registrar(AvisoTeams.CategoriaTraza, new ErrorAvisoTeams(mensaje)); }
        catch (Exception) { }
    }
}

// Que NEW_REQUEST ya intento ESTE proceso (ver AVISO PERDIDO TRAS EL COMMIT).
// Thread-safe: dos requests del mismo numero pueden llegar a la vez.
public sealed class RegistroIntentosAviso
{
    private const int Tope = 2000;
    private readonly object _candado = new object();
    // clave -> (cuando, si fue recuperacion)
    private readonly Dictionary<string, KeyValuePair<DateTime, bool>> _intentos =
        new Dictionary<string, KeyValuePair<DateTime, bool>>(StringComparer.Ordinal);

    public bool Existe(string clave)
    {
        lock (_candado) return _intentos.ContainsKey(clave);
    }

    // Un alta nueva: false solo si un reintento ya la recupero.
    public bool MarcarNuevo(string clave, DateTime ahoraUtc)
    {
        lock (_candado)
        {
            KeyValuePair<DateTime, bool> previo;
            if (_intentos.TryGetValue(clave, out previo) && previo.Value) return false;
            Guardar(clave, ahoraUtc, false);
            return true;
        }
    }

    // Un reintento: false si ya hubo cualquier intento.
    public bool MarcarRecuperacion(string clave, DateTime ahoraUtc)
    {
        lock (_candado)
        {
            if (_intentos.ContainsKey(clave)) return false;
            Guardar(clave, ahoraUtc, true);
            return true;
        }
    }

    // Solo se olvida lo que ya salio de la ventana: olvidar antes permitiria
    // un duplicado.
    private void Guardar(string clave, DateTime ahoraUtc, bool recuperacion)
    {
        if (_intentos.Count >= Tope)
        {
            var viejas = new List<string>();
            foreach (var p in _intentos)
                if (ahoraUtc - p.Value.Key > AvisoNuevaSolicitud.VentanaRecuperacion + AvisoNuevaSolicitud.VentanaRecuperacion) viejas.Add(p.Key);
            foreach (var k in viejas) _intentos.Remove(k);
        }
        _intentos[clave] = new KeyValuePair<DateTime, bool>(ahoraUtc, recuperacion);
    }
}
