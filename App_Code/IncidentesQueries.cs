// Lecturas del modulo Gestion de incidentes: solo procedimientos inc.usp_*
// (sql/51). La cuenta del sitio tiene DENY SELECT sobre las tablas inc.*: la
// visibilidad de los restringidos la aplican los procedimientos con @Actor,
// asi que aqui no hay consultas de texto contra esas tablas.
//
// Fechas: la base guarda UTC; salen como "aaaa-mm-ddThh:mm:ssZ" (instante
// UTC explicito) y el navegador las muestra en hora de Mexico.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Globalization;

public static class IncidentesQueries
{
    public static Dictionary<string, object> Catalogos()
    {
        var sets = Ejecutar("inc.usp_Catalogos", null);
        return new Dictionary<string, object>
        {
            { "severidades", sets.Count > 0 ? sets[0] : new List<Dictionary<string, object>>() },
            { "categorias", sets.Count > 1 ? sets[1] : new List<Dictionary<string, object>>() },
        };
    }

    // { incidentes: [...], resumen: { total, activos, criticos, altos, resueltos7 } }
    public static Dictionary<string, object> Listar(string actor, FiltrosIncidentes f)
    {
        List<List<Dictionary<string, object>>> sets;
        try
        {
            sets = Ejecutar("inc.usp_Incidente_Listar", delegate (SqlCommand cmd)
            {
                Actor(cmd, actor);
                Claves(cmd, "@Severidades", f.Severidades);
                Claves(cmd, "@Estados", f.Estados);
                Claves(cmd, "@Categorias", f.Categorias);
                cmd.Parameters.Add("@DesdeUtc", SqlDbType.DateTime2).Value = (object)f.DesdeUtc ?? DBNull.Value;
                cmd.Parameters.Add("@HastaUtc", SqlDbType.DateTime2).Value = (object)f.HastaUtc ?? DBNull.Value;
                cmd.Parameters.Add("@Maximo", SqlDbType.Int).Value = 500;
                if (f.TipoRegistro != null) cmd.Parameters.Add("@TipoRegistro", SqlDbType.VarChar, 12).Value = f.TipoRegistro;
            });
        }
        catch (SqlException ex)
        {
            // Base sin sql/63: @TipoRegistro no es parametro suyo (8144 o 8145).
            if ((ex.Number == 8144 || ex.Number == 8145) && f.TipoRegistro != null) throw IncidentesContrato.SinSql63();
            throw;
        }
        var resumen = sets.Count > 1 && sets[1].Count > 0 ? sets[1][0] : new Dictionary<string, object>();
        return new Dictionary<string, object>
        {
            { "incidentes", sets.Count > 0 ? sets[0] : new List<Dictionary<string, object>>() },
            { "resumen", resumen },
        };
    }

    // Categorias del formulario: las hojas del catalogo de iniciativas (las
    // mismas que elige Nueva solicitud). La llave es la ruta completa, que es
    // lo que guarda inc.Incidente.CategoriaRuta: no hay catalogo propio.
    public static List<string> CategoriasRuta()
    {
        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        {
            cn.Open();
            return CatalogoRutasIniciativa.Hojas(CatalogoRutasIniciativa.LeerRutasActivas(cn));
        }
    }

    // Causas activas de Modo Autonomo (crit.Causa), en el orden del catalogo.
    // null = base sin sql/76 (2812): la pagina no ofrece el campo. ehub = la base
    // tambien la acepta en Ehub y AGLSEHUBDB (sql/86); sin ese resultado, no.
    public static List<string> CausasModoAutonomo(string actor, out bool ehub)
    {
        ehub = false;
        List<List<Dictionary<string, object>>> sets;
        try { sets = Ejecutar("inc.usp_CausasModoAutonomo", delegate (SqlCommand cmd) { Actor(cmd, actor); }); }
        catch (SqlException ex)
        {
            if (ex.Number == 2812) return null;
            throw;
        }
        var salida = new List<string>();
        foreach (var f in sets[0]) salida.Add((string)f["Categoria"]);
        ehub = sets.Count > 1 && sets[1].Count > 0 && (bool)sets[1][0]["Ehub"];
        return salida;
    }

    // null = no existe o el actor no lo puede ver (el handler responde 404).
    public static Dictionary<string, object> Detalle(string actor, int idIncidente)
    {
        var sets = Ejecutar("inc.usp_Incidente_Detalle", delegate (SqlCommand cmd)
        {
            Actor(cmd, actor);
            cmd.Parameters.Add("@IdIncidente", SqlDbType.Int).Value = idIncidente;
        });
        if (sets.Count == 0 || sets[0].Count == 0) return null;
        var d = new Dictionary<string, object>();
        d["incidente"] = sets[0][0];
        d["afectados"] = sets.Count > 1 ? sets[1] : new List<Dictionary<string, object>>();
        d["participantes"] = sets.Count > 2 ? sets[2] : new List<Dictionary<string, object>>();
        d["eventos"] = sets.Count > 3 ? sets[3] : new List<Dictionary<string, object>>();
        // Quinto resultado (sql/59): la bitacora, que la base solo manda al equipo.
        d["bitacora"] = sets.Count > 4 && sets[4].Count > 0 ? sets[4][0] : null;
        return d;
    }

    // { APLICACION: [...], NOTIFICO: [...], RESOLUTOR: [...], UBICACION: [...],
    // CATEGORIA: [...] }: valores ya usados en el Excel. null = base sin sql/59
    // (2812); el formulario queda sin sugerencias.
    public static Dictionary<string, object> Sugerencias(string actor)
    {
        List<List<Dictionary<string, object>>> sets;
        try { sets = Ejecutar("inc.usp_Incidente_Sugerencias", delegate (SqlCommand cmd) { Actor(cmd, actor); }); }
        catch (SqlException ex)
        {
            if (ex.Number == 2812) return null;
            throw;
        }
        var salida = new Dictionary<string, object>();
        foreach (var f in sets.Count > 0 ? sets[0] : new List<Dictionary<string, object>>())
        {
            var campo = (string)f["Campo"];
            object lista;
            if (!salida.TryGetValue(campo, out lista)) salida[campo] = lista = new List<string>();
            ((List<string>)lista).Add((string)f["Valor"]);
        }
        return salida;
    }

    // Una fila por cuenta con asignaciones en INCIDENTES (modelo central,
    // sql/54), con la forma que la pantalla de roles ya usaba con
    // inc.UsuarioRol: rol de nivel vigente (o el ultimo, si esta inactiva),
    // VeRestringidos y Version = la que adm.usp_Autorizacion_Asignar espera.
    public static List<Dictionary<string, object>> Roles(string actor)
    {
        var datos = AutorizacionAdmin.Listar(actor, AccesoModulo.Incidentes);
        var salida = new List<Dictionary<string, object>>();
        foreach (var c in datos.Cuentas)
        {
            var usuario = (string)c["Usuario"];
            Dictionary<string, object> vigente = null, ultimo = null;
            var ve = false;
            foreach (var r in datos.Roles)
            {
                if ((string)r["Usuario"] != usuario) continue;
                var activo = r["Activo"] is bool && (bool)r["Activo"];
                if ((string)r["Rol"] == "VER_RESTRINGIDOS") { ve |= activo; continue; }
                if (r["Nivel"] == null) continue;
                if (activo && (vigente == null || Convert.ToInt32(r["Nivel"]) < Convert.ToInt32(vigente["Nivel"]))) vigente = r;
                if (ultimo == null || string.CompareOrdinal(Cambio(r), Cambio(ultimo)) > 0) ultimo = r;
            }
            var fila = vigente ?? ultimo;
            if (fila == null) continue;
            salida.Add(new Dictionary<string, object>
            {
                { "Usuario", usuario }, { "Nombre", c["Nombre"] }, { "Rol", fila["Rol"] },
                { "VeRestringidos", ve }, { "Activo", vigente != null }, { "AdmGlobal", c["AdmGlobal"] },
                { "Motivo", fila["Motivo"] }, { "AltaPor", fila["AltaPor"] }, { "AltaUtc", fila["AltaUtc"] },
                { "ModificadoUtc", fila["ModificadoUtc"] }, { "Version", c["VersionModulo"] },
            });
        }
        salida.Sort(delegate (Dictionary<string, object> x, Dictionary<string, object> y)
        {
            var a = ((bool)y["Activo"]).CompareTo((bool)x["Activo"]);
            return a != 0 ? a : string.CompareOrdinal((string)x["Usuario"], (string)y["Usuario"]);
        });
        return salida;
    }

    // Fechas ISO con "Z": comparar el texto ordena en el tiempo.
    private static string Cambio(Dictionary<string, object> r)
    {
        return (r["ModificadoUtc"] ?? r["AltaUtc"] ?? string.Empty).ToString();
    }

    // ---------------------------------------------------------------- comun

    internal static void Actor(SqlCommand cmd, string actor)
    {
        cmd.Parameters.Add("@Actor", SqlDbType.NVarChar, 4000).Value = actor ?? string.Empty;
    }

    private static void Claves(SqlCommand cmd, string nombre, List<string> valores)
    {
        var t = new DataTable();
        t.Columns.Add("Clave", typeof(string));
        foreach (var v in valores) t.Rows.Add(v);
        var p = cmd.Parameters.Add(nombre, SqlDbType.Structured);
        p.TypeName = "inc.ClaveTipo";
        p.Value = t;
    }

    private static List<List<Dictionary<string, object>>> Ejecutar(string procedimiento, Action<SqlCommand> parametros)
    {
        return Ejecutar(procedimiento, parametros, Fila);
    }

    // fila: el mapeo de cada registro. El historico usa el suyo
    // (IncidentesHistorico.Fila): sus fechas no son UTC.
    internal static List<List<Dictionary<string, object>>> Ejecutar(string procedimiento, Action<SqlCommand> parametros,
                                                                  Func<IDataRecord, Dictionary<string, object>> fila)
    {
        var resultados = new List<List<Dictionary<string, object>>>();
        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        using (var cmd = new SqlCommand(procedimiento, cn))
        {
            cmd.CommandType = CommandType.StoredProcedure;
            if (parametros != null) parametros(cmd);
            cn.Open();
            using (var reader = cmd.ExecuteReader())
            {
                do
                {
                    var filas = new List<Dictionary<string, object>>();
                    while (reader.Read()) filas.Add(fila(reader));
                    resultados.Add(filas);
                } while (reader.NextResult());
            }
        }
        return resultados;
    }

    // Como SqlRowMapper.Fila, salvo dos cosas: las columnas *Utc salen con "Z"
    // (sin ella el navegador las leeria como hora local) y Version (rowversion)
    // sale en hexadecimal.
    internal static Dictionary<string, object> Fila(IDataRecord reader)
    {
        var fila = new Dictionary<string, object>();
        for (int i = 0; i < reader.FieldCount; i++)
        {
            var nombre = reader.GetName(i);
            object valor = reader.GetValue(i);
            if (valor is DBNull) valor = null;
            else if (valor is DateTime) valor = ((DateTime)valor).ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture) + "Z";
            else if (valor is byte[]) valor = IncidentesContrato.VersionTexto(valor);
            fila[nombre] = valor;
        }
        return fila;
    }
}
