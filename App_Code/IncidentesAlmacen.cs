// Escrituras del modulo Gestion de incidentes: una llamada a un procedimiento
// por accion (inc.usp_* de sql/51; roles: adm.usp_Autorizacion_Asignar de
// sql/53), que valida, comprueba el rol de @Actor y escribe la bitacora en la
// misma transaccion. @Actor sale SIEMPRE de
// AccesoIncidentes.Identidad en el handler, nunca del formulario.
//
// Los parametros de texto van como nvarchar(4000)/max, igual que en los
// procedimientos: con el tamano exacto ADO.NET truncaria en silencio un texto
// largo y se guardaria otro; asi llega entero y la base lo rechaza (51609).

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;

public sealed class ResultadoCrearIncidente
{
    public int IdIncidente;
    public string Version;
    public bool Nuevo;      // false = reintento con el mismo token: es el que ya existia
}

public static class IncidentesAlmacen
{
    public static ResultadoCrearIncidente Crear(string actor, SolicitudCrearIncidente s)
    {
        ResultadoCrearIncidente r = null;
        Ejecutar("inc.usp_Incidente_Crear", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@Token", SqlDbType.UniqueIdentifier).Value = s.Token;
            Texto(cmd, "@Titulo", s.Titulo, 4000);
            Texto(cmd, "@Descripcion", s.Descripcion, -1);
            cmd.Parameters.Add("@Severidad", SqlDbType.VarChar, 30).Value = s.Severidad;
            cmd.Parameters.Add("@Categoria", SqlDbType.VarChar, 30).Value = s.Categoria;
            Texto(cmd, "@ImpactoNegocio", s.ImpactoNegocio, 4000);
            cmd.Parameters.Add("@InicioImpactoUtc", SqlDbType.DateTime2).Value = (object)s.InicioImpactoUtc ?? DBNull.Value;
            cmd.Parameters.Add("@Restringido", SqlDbType.Bit).Value = s.Restringido;
            var t = new DataTable();
            t.Columns.Add("Tipo", typeof(string));
            t.Columns.Add("Clave", typeof(string));
            t.Columns.Add("Descripcion", typeof(string));
            foreach (var a in s.Afectados) t.Rows.Add(a.Tipo, (object)a.Clave ?? DBNull.Value, a.Descripcion);
            var p = cmd.Parameters.Add("@Afectados", SqlDbType.Structured);
            p.TypeName = "inc.AfectadoTipo";
            p.Value = t;
            // Campos del Excel (sql/59).
            cmd.Parameters.Add("@Estado", SqlDbType.VarChar, 30).Value = (object)s.Estado ?? DBNull.Value;
            cmd.Parameters.Add("@Tipo", SqlDbType.VarChar, 30).Value = (object)s.Tipo ?? DBNull.Value;
            Texto(cmd, "@QuienNotifico", s.QuienNotifico, 4000);
            Texto(cmd, "@Aplicacion", s.Aplicacion, 4000);
            Texto(cmd, "@CategoriaRuta", s.CategoriaRuta, 4000);
            Texto(cmd, "@Ubicacion", s.Ubicacion, 4000);
            cmd.Parameters.Add("@CantidadSucursales", SqlDbType.Int).Value = (object)s.CantidadSucursales ?? DBNull.Value;
            Texto(cmd, "@TicketPadre", s.TicketPadre, 4000);
            cmd.Parameters.Add("@TicketsRelacionados", SqlDbType.Int).Value = (object)s.TicketsRelacionados ?? DBNull.Value;
            Texto(cmd, "@TicketProblema", s.TicketProblema, 4000);
            // @OtroTicket ya no se captura (lo pidio el equipo 2026-12-08); la
            // columna de sql/59 se queda para no migrar y queda en NULL.
            Texto(cmd, "@Resolutor", s.Resolutor, 4000);
            Texto(cmd, "@Solucion", s.Solucion, -1);
            cmd.Parameters.Add("@LocucionIvr", SqlDbType.Bit).Value = (object)s.LocucionIvr ?? DBNull.Value;
            cmd.Parameters.Add("@OcurrioUtc", SqlDbType.DateTime2).Value = (object)s.OcurrioUtc ?? DBNull.Value;
            cmd.Parameters.Add("@AvisoImUtc", SqlDbType.DateTime2).Value = (object)s.AvisoImUtc ?? DBNull.Value;
            cmd.Parameters.Add("@WarRoomUtc", SqlDbType.DateTime2).Value = (object)s.WarRoomUtc ?? DBNull.Value;
            cmd.Parameters.Add("@FinImpactoUtc", SqlDbType.DateTime2).Value = (object)s.FinImpactoUtc ?? DBNull.Value;
            cmd.Parameters.Add("@BitacoraEstado", SqlDbType.VarChar, 30).Value = (object)s.BitacoraEstado ?? DBNull.Value;
            Texto(cmd, "@BitacoraObservaciones", s.BitacoraObservaciones, -1);
            // Solo si se marco: una base sin sql/69 no conoce el parametro.
            if (s.Notificado != null) cmd.Parameters.Add("@Notificado", SqlDbType.Bit).Value = s.Notificado.Value;
            // Igual, sql/70.
            if (s.ReporteDireccion != null) cmd.Parameters.Add("@ReporteDireccion", SqlDbType.Bit).Value = s.ReporteDireccion.Value;
            // Igual, sql/76.
            if (s.CausaModoAutonomo != null) Texto(cmd, "@CausaModoAutonomo", s.CausaModoAutonomo, 4000);
            var id = Salida(cmd, "@IdIncidente", SqlDbType.Int);
            var ver = Salida(cmd, "@Version", SqlDbType.Binary, 8);
            var nuevo = Salida(cmd, "@Nuevo", SqlDbType.Bit);
            return delegate
            {
                r = new ResultadoCrearIncidente
                {
                    IdIncidente = (int)id.Value,
                    Version = IncidentesContrato.VersionTexto(ver.Value),
                    Nuevo = !(nuevo.Value is DBNull) && (bool)nuevo.Value,
                };
            };
        });
        return r;
    }

    public static string Actualizar(string actor, int idIncidente, byte[] version, string titulo, string descripcion, string impacto)
    {
        string nueva = null;
        Ejecutar("inc.usp_Incidente_Actualizar", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@IdIncidente", SqlDbType.Int).Value = idIncidente;
            cmd.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = version;
            Texto(cmd, "@Titulo", titulo, 4000);
            Texto(cmd, "@Descripcion", descripcion, -1);
            Texto(cmd, "@ImpactoNegocio", impacto, 4000);
            var v = Salida(cmd, "@VersionNueva", SqlDbType.Binary, 8);
            return delegate { nueva = IncidentesContrato.VersionTexto(v.Value); };
        });
        return nueva;
    }

    public static string Asignar(string actor, int idIncidente, byte[] version, string usuario, string rol)
    {
        string nueva = null;
        Ejecutar("inc.usp_Incidente_Asignar", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@IdIncidente", SqlDbType.Int).Value = idIncidente;
            cmd.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = version;
            Texto(cmd, "@Usuario", usuario, 4000);
            cmd.Parameters.Add("@Rol", SqlDbType.VarChar, 30).Value = rol;
            var v = Salida(cmd, "@VersionNueva", SqlDbType.Binary, 8);
            return delegate { nueva = IncidentesContrato.VersionTexto(v.Value); };
        });
        return nueva;
    }

    // sql/69: solo los campos que la persona cambio; la base combina, valida
    // como en el alta y decide por fila quien puede.
    public static string Editar(string actor, int idIncidente, byte[] version, Dictionary<string, string> cambios)
    {
        string nueva = null;
        Ejecutar("inc.usp_Incidente_Editar", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@IdIncidente", SqlDbType.Int).Value = idIncidente;
            cmd.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = version;
            CamposValor(cmd, cambios);
            var v = Salida(cmd, "@VersionNueva", SqlDbType.Binary, 8);
            return delegate { nueva = IncidentesContrato.VersionTexto(v.Value); };
        });
        return nueva;
    }

    // Registro del Excel (crit.Incidente): cada campo cambiado queda en
    // inc.HistoricoCambio en la misma transaccion.
    public static string EditarHistorico(string actor, int incidenteId, byte[] version, Dictionary<string, string> cambios)
    {
        string nueva = null;
        Ejecutar("inc.usp_Historico_Editar", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@IncidenteId", SqlDbType.Int).Value = incidenteId;
            cmd.Parameters.Add("@Version", SqlDbType.VarBinary, 32).Value = version;
            CamposValor(cmd, cambios);
            var v = Salida(cmd, "@VersionNueva", SqlDbType.VarBinary, 32);
            return delegate { nueva = IncidentesContrato.VersionTexto(v.Value); };
        });
        return nueva;
    }

    // origen SITIO (inc.Incidente) o EXCEL (crit.Incidente).
    public static void Notificar(string actor, string origen, int id, bool notificado)
    {
        Ejecutar("inc.usp_Bitacora_Notificar", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@Origen", SqlDbType.VarChar, 10).Value = origen;
            cmd.Parameters.Add("@Id", SqlDbType.Int).Value = id;
            cmd.Parameters.Add("@Notificado", SqlDbType.Bit).Value = notificado;
            return null;
        });
    }

    private static void CamposValor(SqlCommand cmd, Dictionary<string, string> cambios)
    {
        var t = new DataTable();
        t.Columns.Add("Campo", typeof(string));
        t.Columns.Add("Valor", typeof(string));
        foreach (var kv in cambios) t.Rows.Add(kv.Key, (object)kv.Value ?? DBNull.Value);
        var p = cmd.Parameters.Add("@Cambios", SqlDbType.Structured);
        p.TypeName = "inc.CampoValorTipo";
        p.Value = t;
    }

    // Roles de INCIDENTES en el modelo central (sql/54). activo = false
    // desactiva todo lo de la cuenta en el modulo, VER_RESTRINGIDOS incluido.
    // version null = alta (la cuenta no tenia filas en INCIDENTES).
    public static string RolGuardar(string actor, string usuario, string rol, bool veRestringidos, bool activo,
                                    string nombre, string motivo, byte[] version)
    {
        var roles = new List<KeyValuePair<string, string>>();
        if (activo)
        {
            roles.Add(new KeyValuePair<string, string>(AccesoModulo.Incidentes, rol));
            if (veRestringidos) roles.Add(new KeyValuePair<string, string>(AccesoModulo.Incidentes, "VER_RESTRINGIDOS"));
        }
        return AutorizacionAdmin.Asignar(actor, usuario, nombre, null, motivo, new[] { AccesoModulo.Incidentes }, roles, version);
    }

    // ---------------------------------------------------------------- comun

    // `preparar` agrega los parametros y devuelve que leer de las salidas
    // despues de ejecutar.
    private static void Ejecutar(string procedimiento, Func<SqlCommand, Action> preparar)
    {
        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        using (var cmd = new SqlCommand(procedimiento, cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            var leer = preparar(cmd);
            cn.Open();
            cmd.ExecuteNonQuery();
            if (leer != null) leer();
        }
    }

    private static void Texto(SqlCommand cmd, string nombre, string valor, int tamano)
    {
        cmd.Parameters.Add(nombre, SqlDbType.NVarChar, tamano).Value = (object)valor ?? DBNull.Value;
    }

    private static SqlParameter Salida(SqlCommand cmd, string nombre, SqlDbType tipo, int tamano = 0)
    {
        var p = tamano > 0 ? cmd.Parameters.Add(nombre, tipo, tamano) : cmd.Parameters.Add(nombre, tipo);
        p.Direction = ParameterDirection.Output;
        return p;
    }
}
