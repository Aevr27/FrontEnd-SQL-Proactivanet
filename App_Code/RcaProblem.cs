// "¿Cuenta con RCA?" de los Problem (prefijo PRB), sql/66: Si / No en
// dbo.Problem.RCA y, con No, el motivo opcional en dbo.Problem.RCA_Explicacion.
// Tres entradas, una sola escritura (adm.usp_Problem_GuardarRca):
//   Aprobar y crear  handlers/admin_iniciativas_solicitudes_nuevas_revision.ashx
//   Crear (Admin)    handlers/admin_iniciativas_gestion.ashx
//   Editar           handlers/admin_iniciativas_rca.ashx (Problem ya creados)
// En las dos primeras GuardarRca corre en la MISMA transaccion que el alta:
// o queda la iniciativa con su RCA, o no queda nada.
//
// Solo PRB y solo abierto (Estado <> 'Cerrado') los decide la BASE con la
// fila bloqueada; aqui solo el formato y si la base ya tiene sql/66. Sin
// sql/66 el sitio se comporta como antes (no pide ni guarda RCA) y una
// captura que llegue igual se rechaza: nunca se tira en silencio.
// Solo ASCII en literales (App_Code sin BOM).

using System;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Data;
using System.Data.SqlClient;
using System.Globalization;
using System.Text;

public sealed class CapturaRca
{
    public string Valor;        // RcaProblem.Si | RcaProblem.No
    public string Explicacion;  // solo con No; null = sin motivo
}

public sealed class ErrorRca : Exception
{
    public readonly int Numero;
    public ErrorRca(int numero, string mensaje, Exception interna) : base(mensaje, interna) { Numero = numero; }

    public int EstadoHttp
    {
        get
        {
            if (Numero == 51804) return 404;
            if (Numero == 51806 || Numero == 51807) return 409;
            if (Numero == 51801) return 403;
            return 422;
        }
    }

    public string Tipo
    {
        get
        {
            switch (Numero)
            {
                case 51801: return "SinUsuario";
                case 51802: return "RcaInvalido";
                case 51803: return "ExplicacionLarga";
                case 51804: return "ProblemNoExiste";
                case 51805: return "NoEsProblem";
                case 51806: return "ProblemCerrado";
                case 51807: return "CargaEnCurso";
                default: return "RcaRechazado";
            }
        }
    }
}

// Un error de captura antes de la base: { campo, mensaje, tipo }.
public sealed class FallaRca
{
    public string Tipo, Mensaje;
    public int EstadoHttp;
    public FallaRca(int estado, string tipo, string mensaje) { EstadoHttp = estado; Tipo = tipo; Mensaje = mensaje; }

    public Dictionary<string, object> ComoJson()
    {
        return new Dictionary<string, object>
        {
            { "error", Mensaje }, { "tipo", Tipo },
            { "errores", new List<object> { new Dictionary<string, object> { { "campo", RcaProblem.CCuenta }, { "mensaje", Mensaje } } } },
        };
    }
}

// La base que lee y guarda el RCA. Las pruebas la cambian por una falsa.
public interface IAlmacenRcaProblem
{
    // sql/66 en la base. Un error de conexion se lanza.
    bool Disponible();
    // Codigo, prefijo, estado, RCA y motivo; null si no existe.
    Dictionary<string, object> Leer(string codigo);
    // true = cambio algo. ErrorRca si la base lo rechaza (518xx).
    bool Guardar(string codigo, CapturaRca rca, string usuario);
}

public static class RcaProblem
{
    // Claves del formulario. "rca" ya es el ARCHIVO de Nueva solicitud.
    public const string CCuenta = "rca_cuenta";
    public const string CExplicacion = "rca_explicacion";
    public const string Si = "Si";
    public const string No = "No";
    public const int MaximoExplicacion = 2000;

    public const string MensajeFalta = "Indica si el Problem cuenta con RCA (S\u00ed o No).";
    public const string MensajeInvalido = "\u00bfCuenta con RCA? tiene que ser S\u00ed o No.";
    public const string MensajeLargo = "El motivo por el cual no se recibi\u00f3 el RCA no puede pasar de 2000 caracteres.";
    public const string MensajeNoAplica = "Solo los Problem (PRB) registran RCA: quita \u00ab\u00bfCuenta con RCA?\u00bb.";
    public const string MensajeNoDisponible =
        "Registrar el RCA todav\u00eda no est\u00e1 habilitado en la base (falta aplicar sql/66, con su aprobaci\u00f3n). No se guard\u00f3 nada.";
    public const string MensajeSoloAdm = "Solo un administrador (ADM) puede registrar o corregir el RCA de un Problem.";

    public static IAlmacenRcaProblem Almacen = new AlmacenRcaProblemSql();

    // "Si" / "No" con o sin tilde ni mayusculas; lo demas, null.
    public static string Normalizar(string valor)
    {
        if (valor == null) return null;
        var v = SinAcentos(valor.Trim()).ToUpperInvariant();
        if (v == "SI") return Si;
        if (v == "NO") return No;
        return null;
    }

    // La misma regla que la base (sql/66, sql/40): Estado "Cerrado" sin
    // mayusculas, acentos ni espacios de mas. NULL o vacio = abierto. Aqui
    // solo sirve para PINTAR si se puede editar; quien decide es la base.
    public static bool EsCerrado(string estado)
    {
        return estado != null && SinAcentos(estado.Trim()).ToUpperInvariant() == "CERRADO";
    }

    // Lee rca_cuenta / rca_explicacion. captura = null si no se eligio nada.
    // Con Si el motivo se descarta (es el de NO tenerlo; la base hace lo mismo).
    public static FallaRca Leer(NameValueCollection f, out CapturaRca captura)
    {
        captura = null;
        var crudo = f == null ? null : f[CCuenta];
        var explicacion = f == null ? null : f[CExplicacion];
        explicacion = string.IsNullOrWhiteSpace(explicacion) ? null : explicacion.Trim();
        if (string.IsNullOrWhiteSpace(crudo))
            return explicacion == null ? null : new FallaRca(422, "RcaInvalido", MensajeInvalido);
        var valor = Normalizar(crudo);
        if (valor == null) return new FallaRca(422, "RcaInvalido", MensajeInvalido);
        if (valor == Si) explicacion = null;
        if (explicacion != null && explicacion.Length > MaximoExplicacion)
            return new FallaRca(422, "ExplicacionLarga", MensajeLargo);
        captura = new CapturaRca { Valor = valor, Explicacion = explicacion };
        return null;
    }

    // Lo que exige el alta (Aprobar y crear, Crear) segun el tipo y sql/66.
    public static FallaRca ParaAlta(string prefijo, CapturaRca captura, bool disponible)
    {
        var esProblem = TiposSolicitud.EsProblem(prefijo);
        if (captura != null && !esProblem) return new FallaRca(422, "RcaNoAplica", MensajeNoAplica);
        if (captura != null && !disponible) return new FallaRca(501, "RcaNoDisponible", MensajeNoDisponible);
        if (captura == null && esProblem && disponible) return new FallaRca(422, "FaltaRca", MensajeFalta);
        return null;
    }

    // Disponible() sin lanzar: un error al revisar cuenta como "sin sql/66",
    // la misma regla que DeteccionSql24 (el alta sigue como antes).
    public static bool DisponibleSeguro(string origen)
    {
        try { return Almacen.Disponible(); }
        catch (Exception ex) { DashboardHandler.Registrar(origen, ex); return false; }
    }

    private static string SinAcentos(string s)
    {
        var d = s.Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(d.Length);
        foreach (var ch in d)
            if (CharUnicodeInfo.GetUnicodeCategory(ch) != UnicodeCategory.NonSpacingMark) sb.Append(ch);
        return sb.ToString().Normalize(NormalizationForm.FormC);
    }
}

public sealed class AlmacenRcaProblemSql : IAlmacenRcaProblem
{
    public const string ConsultaDisponible =
        "SELECT CASE WHEN COL_LENGTH(N'dbo.Problem', N'RCA_Explicacion') IS NOT NULL " +
        " AND OBJECT_ID(N'adm.usp_Problem_GuardarRca', N'P') IS NOT NULL THEN 1 ELSE 0 END";

    // Se vuelve a revisar pasado un minuto: aplicar sql/66 (o su rollback)
    // se nota sin reciclar el sitio. Mismo criterio que DeteccionSql24.
    private static readonly TimeSpan Vigencia = TimeSpan.FromMinutes(1);
    private static readonly object candado = new object();
    private static bool? visto;
    private static DateTime revisadoUtc;

    private readonly Func<SqlConnection> abrir;
    public AlmacenRcaProblemSql() : this(null) { }
    public AlmacenRcaProblemSql(Func<SqlConnection> abrir)
    {
        this.abrir = abrir ?? delegate { return new SqlConnection(DashboardDb.CadenaConexion()); };
    }

    private SqlConnection Abierta()
    {
        var cn = abrir();
        if (cn.State != ConnectionState.Open) cn.Open();
        return cn;
    }

    public static void OlvidarParaPruebas() { lock (candado) { visto = null; } }

    public bool Disponible()
    {
        lock (candado)
            if (visto != null && DateTime.UtcNow - revisadoUtc < Vigencia) return visto.Value;
        bool hay;
        using (var cn = Abierta())
        using (var cmd = new SqlCommand(ConsultaDisponible, cn) { CommandTimeout = 15 })
            hay = Convert.ToInt32(cmd.ExecuteScalar(), CultureInfo.InvariantCulture) == 1;
        lock (candado) { visto = hay; revisadoUtc = DateTime.UtcNow; }
        return hay;
    }

    public Dictionary<string, object> Leer(string codigo)
    {
        using (var cn = Abierta())
        using (var cmd = new SqlCommand(
            "SELECT Codigo, Prefijo, Estado, RCA, RCA_Explicacion FROM dbo.Problem WHERE Codigo = @c", cn) { CommandTimeout = 30 })
        {
            cmd.Parameters.Add("@c", SqlDbType.NVarChar, 100).Value = codigo ?? "";
            using (var rd = cmd.ExecuteReader())
            {
                if (!rd.Read()) return null;
                return RcaLectura.Armar(Texto(rd, 0), Texto(rd, 1), Texto(rd, 2), Texto(rd, 3), Texto(rd, 4));
            }
        }
    }

    public bool Guardar(string codigo, CapturaRca rca, string usuario)
    {
        using (var cn = Abierta()) return Guardar(cn, null, codigo, rca, usuario);
    }

    // Con la transaccion del que llama (Aprobar y crear, Crear): un error de
    // la base hace ROLLBACK de TODO, alta incluida.
    public static bool Guardar(SqlConnection cn, SqlTransaction tx, string codigo, CapturaRca rca, string usuario)
    {
        if (rca == null) throw new ArgumentNullException("rca");
        using (var cmd = new SqlCommand("adm.usp_Problem_GuardarRca", cn, tx) { CommandType = CommandType.StoredProcedure, CommandTimeout = 60 })
        {
            cmd.Parameters.Add("@Usuario", SqlDbType.NVarChar, 256).Value = (object)usuario ?? DBNull.Value;
            cmd.Parameters.Add("@Codigo", SqlDbType.NVarChar, 100).Value = (object)codigo ?? DBNull.Value;
            cmd.Parameters.Add("@Rca", SqlDbType.NVarChar, 10).Value = (object)rca.Valor ?? DBNull.Value;
            cmd.Parameters.Add("@Explicacion", SqlDbType.NVarChar, 4000).Value = (object)rca.Explicacion ?? DBNull.Value;
            var cambio = cmd.Parameters.Add("@Cambio", SqlDbType.Bit);
            cambio.Direction = ParameterDirection.Output;
            try { cmd.ExecuteNonQuery(); }
            catch (SqlException ex)
            {
                if (ex.Number >= 51801 && ex.Number <= 51807) throw new ErrorRca(ex.Number, ex.Message, ex);
                throw;
            }
            return cambio.Value is bool && (bool)cambio.Value;
        }
    }

    private static string Texto(IDataRecord r, int i) { return r.IsDBNull(i) ? null : Convert.ToString(r.GetValue(i), CultureInfo.InvariantCulture); }
}

// Lo que ve la pagina de un Problem: el RCA tal cual esta guardado (un valor
// viejo fuera de Si / No se ensena como vino) y si se puede editar.
public static class RcaLectura
{
    public static Dictionary<string, object> Armar(string codigo, string prefijo, string estado, string rca, string explicacion)
    {
        var esProblem = TiposSolicitud.EsProblem(prefijo);
        var cerrado = RcaProblem.EsCerrado(estado);
        string motivo = null;
        if (!esProblem) motivo = "Solo los Problem (PRB) registran RCA.";
        else if (cerrado) motivo = "El Problem est\u00e1 Cerrado: su RCA ya no se modifica.";
        return new Dictionary<string, object>
        {
            { "codigo", codigo }, { "prefijo", prefijo }, { "estado", estado },
            { "es_problem", esProblem }, { "cerrado", cerrado },
            { "rca", rca }, { "rca_valor", RcaProblem.Normalizar(rca) }, { "rca_explicacion", explicacion },
            { "editable", esProblem && !cerrado }, { "motivo_no_editable", motivo },
        };
    }
}
