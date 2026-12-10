// Requerimientos "de TI a TI": el boton de la pestana Experiencia que los
// quita de toda la pestana.
//
// LA REGLA: un ticket es de TI a TI si es Peticion de Servicio (las "SorIA
// Peticiones" no) del servicio (C1) S-Servicios TI, lo notifique quien lo
// notifique.
//
// A PROPOSITO ya no es la de 89_mapa_reduccion.sql ("Camino a 7,000"): esa
// tambien quita las del cliente OAT que no notifica una tienda. Experiencia
// las deja en el volumen desde el 2026-12-10 (decision del usuario), y con
// ellas las de S-Acceso Aplicaciones - Permisos, que solo entraban por OAT.
// El 89 no se cambio; TiATiExperienciaSmoke.js (L4) cuida que la rama de OAT
// no regrese por descuido.
//
// Vive AQUI y solo aqui para el sitio: el volumen (ExperienciaQueries.TIaTI),
// los automatizados (DashboardQueries.Predicados) y la descarga
// (ExperienciaQueries.ConsultaExport) usan Clase().

using System;
using System.Data;
using System.Data.SqlClient;
using System.Web;

public static class TicketTIaTI
{
    public const string ServicioTI = "S-Servicios TI";

    // ?ti=excluir quita los de TI a TI. Cualquier otra cosa, o nada, es
    // "Todos" (sin predicado: el SQL de siempre, byte a byte).
    public const string ParametroQuery = "ti";
    public const string ValorExcluir = "excluir";

    public enum Modo { Todos = 0, SinTI = 1 }

    // Lo que devuelve Clase().
    public const int NoEs = 0, Es = 1;

    public static Modo Desde(HttpRequest request)
    {
        return Desde(request.QueryString[ParametroQuery]);
    }

    public static Modo Desde(string ti)
    {
        return string.Equals((ti ?? "").Trim(), ValorExcluir, StringComparison.OrdinalIgnoreCase)
            ? Modo.SinTI : Modo.Todos;
    }

    /* La clase de cada ticket como expresion SQL: 0 no es de TI a TI, 1 si.
       Las columnas las pone quien llama, porque cada consulta tiene la suya
       (TipoTicket o Tipo crudo, C1 de la vista o fn_CategoriaC1 de la
       categoria); son nombres fijos del codigo, nunca texto del usuario.

       El tipo y el C1 se comparan sin mayusculas ni acentos ("Peticion" con y
       sin tilde). El literal va sin tilde para que el archivo siga en ASCII:
       con CI_AI es el mismo.

       El servicio va como parametro. Llamarla dos veces en el mismo comando
       reusa el que ya esta (SqlCommand no deja declararlo dos veces). */
    public static string Clase(SqlCommand cmd, string tipo, string c1)
    {
        Parametros(cmd);
        return "(CASE WHEN " + EsPeticion(tipo) +
               " AND LTRIM(RTRIM(" + c1 + ")) COLLATE Latin1_General_CI_AI = @TiServicio" +
               " THEN 1 ELSE 0 END)";
    }

    // La parte de Clase que no depende del C1, suelta para la lectura de una
    // pasada de ExperienciaTIaTI (que resuelve el C1 por grupo).
    public static string EsPeticion(string tipo)
    {
        return "LTRIM(RTRIM(" + tipo + ")) COLLATE Latin1_General_CI_AI = N'Peticion de Servicio'";
    }

    // SinTI: " AND (clase) = 0". Todos: cadena vacia.
    public static string Predicado(SqlCommand cmd, Modo modo, string tipo, string c1)
    {
        if (modo == Modo.Todos) return "";
        return " AND " + Clase(cmd, tipo, c1) + " = 0";
    }

    // La misma decision en C#, sobre la clase ya calculada por SQL (el export
    // la trae como columna).
    public static bool Quita(Modo modo, int clase)
    {
        return modo == Modo.SinTI && clase != NoEs;
    }

    public static void Parametros(SqlCommand cmd)
    {
        if (cmd.Parameters.Contains("@TiServicio")) return;
        cmd.Parameters.Add("@TiServicio", SqlDbType.NVarChar, 200).Value = ServicioTI;
    }
}
