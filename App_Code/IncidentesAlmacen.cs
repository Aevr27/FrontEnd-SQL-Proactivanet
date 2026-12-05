// Escrituras del modulo Gestion de incidentes: una llamada a un procedimiento
// inc.usp_* de sql/51 por accion, que valida, comprueba el rol de @Actor y
// escribe la bitacora en la misma transaccion. @Actor sale SIEMPRE de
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

    public static Dictionary<string, object> RolAlta(string actor, string usuario, string rol, bool veRestringidos, string nombre, string motivo)
    {
        Dictionary<string, object> r = null;
        Ejecutar("inc.usp_UsuarioRol_Alta", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            Texto(cmd, "@Usuario", usuario, 4000);
            cmd.Parameters.Add("@Rol", SqlDbType.VarChar, 30).Value = rol;
            cmd.Parameters.Add("@VeRestringidos", SqlDbType.Bit).Value = veRestringidos;
            Texto(cmd, "@Nombre", nombre, 4000);
            Texto(cmd, "@Motivo", motivo, 4000);
            var id = Salida(cmd, "@IdUsuarioRol", SqlDbType.Int);
            var ver = Salida(cmd, "@Version", SqlDbType.Binary, 8);
            return delegate
            {
                r = new Dictionary<string, object>
                {
                    { "idUsuarioRol", (int)id.Value },
                    { "version", IncidentesContrato.VersionTexto(ver.Value) },
                };
            };
        });
        return r;
    }

    public static string RolCambiar(string actor, int idUsuarioRol, string rol, bool veRestringidos, bool activo, string motivo, byte[] version)
    {
        string nueva = null;
        Ejecutar("inc.usp_UsuarioRol_Cambiar", delegate (SqlCommand cmd)
        {
            IncidentesQueries.Actor(cmd, actor);
            cmd.Parameters.Add("@IdUsuarioRol", SqlDbType.Int).Value = idUsuarioRol;
            cmd.Parameters.Add("@Rol", SqlDbType.VarChar, 30).Value = rol;
            cmd.Parameters.Add("@VeRestringidos", SqlDbType.Bit).Value = veRestringidos;
            cmd.Parameters.Add("@Activo", SqlDbType.Bit).Value = activo;
            Texto(cmd, "@Motivo", motivo, 4000);
            cmd.Parameters.Add("@Version", SqlDbType.Binary, 8).Value = version;
            var v = Salida(cmd, "@VersionNueva", SqlDbType.Binary, 8);
            return delegate { nueva = IncidentesContrato.VersionTexto(v.Value); };
        });
        return nueva;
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
