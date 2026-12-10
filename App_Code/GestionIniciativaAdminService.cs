// Servicio de la gestion directa de ADM (App_Code/GestionIniciativaAdmin.cs):
// arma, en el momento de cada llamada, lo que ValidadorGestionAdmin
// necesita. Lectura; la escritura (Guardar) solo con la persistencia activa.
//
//   Crear(p)       antes, si la base tiene sql/26 (DeteccionSql26:
//                  Volumetria fijada por ADM) y sql/27 (DeteccionSql27:
//                  Subestado inicial); catalogo (CatPrefijoProblem + rutas de dbo.Categorias:
//                  TODAS las activas para ADM aunque les falten duenos,
//                  CatalogoAdm), capacidad y los
//                  Estado / TipoIniciativa / TipoAgrupado que ya existen.
//   Modificar(p)   la iniciativa actual de la MISMA lectura del registro
//                  (ExperienciaQueries.RegistroIniciativas), la capacidad,
//                  las rutas vigentes (agregar) y los Estado/Subestado que
//                  ya existen en dbo.Problem; antes, si la base tiene
//                  sql/24 (DeteccionSql24: PO / SO y quitar).
//
// Si la lectura falla, la excepcion sube: el handler responde que no se pudo
// validar (503), nunca que la validacion paso.

using System;
using System.Collections.Generic;
using System.Data.SqlClient;

public sealed class GestionIniciativaAdminService
{
    // La iniciativa leida por el ultimo Modificar (null si no estaba): el
    // plan de escritura sale de ella, no de lo que mande el cliente.
    public IniciativaActual Actual { get; private set; }

    public ResultadoGestionAdmin Crear(PeticionCrearAdmin p)
    {
        using (var cn = Abrir())
        {
            // Volumetria de ADM: solo si la base ya tiene sql/26 (antes de
            // validar: validador, plan y escritor dicen lo mismo).
            DeteccionSql26.Revisar(cn);
            DeteccionSql27.Revisar(cn);
            var tipos = DashboardCatalogos.Llaves(DashboardCatalogos.PrefijosIniciativa(cn));
            var catalogo = CatalogoAdm(cn, tipos);
            var capacidad = new CapacidadCategoria(ExperienciaQueries.CompromisosCapacidad(cn));
            var valores = ExperienciaQueries.LeerEstadosProblem(cn).Valores;
            return new ValidadorGestionAdmin().Crear(p, catalogo, capacidad, TiposSolicitud.ValorProblem(tipos), valores);
        }
    }

    public ResultadoGestionAdmin Modificar(PeticionModificarAdmin p)
    {
        var folio = (p.Folio ?? "").Trim();
        IniciativaActual actual = null;
        var registro = ExperienciaQueries.RegistroIniciativas(folio);
        foreach (Dictionary<string, object> i in (List<object>)registro["iniciativas"])
        {
            if (string.Equals(i["folio"] as string, folio, StringComparison.OrdinalIgnoreCase))
            {
                actual = IniciativaActual.DesdeRegistro(i);
                break;
            }
        }
        Actual = actual;
        using (var cn = Abrir())
        {
            // PO / SO y quitar: solo si la base ya tiene sql/24 (antes de
            // validar, para que validador, plan y escritor digan lo mismo).
            DeteccionSql24.Revisar(cn);
            // sql/83: con la reactivacion en la base, las asociaciones de baja
            // de esta iniciativa (agregar una la reactiva: misma fila, fechas y
            // clasificacion historica). Sin 83: nada (la base dice 51008).
            DeteccionSolicitudesCambio.Revisar(cn);
            if (actual != null && PersistenciaSolicitudesCambio.ReactivacionActiva())
                actual.Historicas = CategoriasHistoricas.Leer(cn, folio);
            // Rutas vigentes (para agregar categorias) y los valores de
            // Estado/Subestado que ya existen: las mismas lecturas que Crear
            // y que el registro.
            var tipos = DashboardCatalogos.Llaves(DashboardCatalogos.PrefijosIniciativa(cn));
            var catalogo = CatalogoAdm(cn, tipos);
            var estados = ExperienciaQueries.LeerEstadosProblem(cn).Valores;
            return new ValidadorGestionAdmin().Modificar(p, actual, ExperienciaQueries.CompromisosCapacidad(cn), catalogo, estados);
        }
    }

    // ESCRITURA (solo con PersistenciaGestionAdmin.Activa(); hoy nunca). Una
    // llamada = una transaccion dentro del procedimiento de sql/18.
    // Devuelve el Codigo (el emitido en un alta, solo tras el COMMIT; el
    // mismo en Modificar).
    public string Guardar(PlanCrearAdmin crear, PlanModificarAdmin modificar, string usuario)
    {
        return Guardar(crear, modificar, usuario, null);
    }

    // rca: el "¿Cuenta con RCA?" del alta de un Problem (sql/66), o null. Con
    // rca, Crear y adm.usp_Problem_GuardarRca van en UNA transaccion: si el
    // RCA no se puede guardar, tampoco queda la iniciativa (Crear anida su
    // transaccion y, si falla, hace ROLLBACK de todo).
    public string Guardar(PlanCrearAdmin crear, PlanModificarAdmin modificar, string usuario, CapturaRca rca)
    {
        if (string.IsNullOrEmpty(usuario)) throw new ArgumentException("Sin usuario autenticado no se escribe.");
        if (rca != null && crear == null) throw new ArgumentException("El RCA solo acompana al alta.");
        var escritor = new EscritorGestionAdminSql();
        using (var cn = Abrir())
        {
            if (crear != null && rca != null)
            {
                var tx = cn.BeginTransaction();
                try
                {
                    var codigo = escritor.Crear(cn, tx, crear, usuario);
                    if (string.IsNullOrEmpty(codigo))
                        throw new InvalidOperationException("La base no devolvio el Codigo del alta: no se guarda el RCA.");
                    AlmacenRcaProblemSql.Guardar(cn, tx, codigo, rca, usuario);
                    tx.Commit();
                    return codigo;
                }
                catch
                {
                    try { if (tx.Connection != null) tx.Rollback(); }
                    catch (InvalidOperationException) { }
                    catch (SqlException) { }
                    throw;
                }
            }
            if (crear != null) return escritor.Crear(cn, null, crear, usuario);
            escritor.Modificar(cn, null, modificar, usuario);
            return modificar.Codigo;
        }
    }

    // El catalogo de ADM: PO / SO de las rutas con sus tres dueños vigentes
    // (los mismos que Nueva solicitud) y, como categorias, TODAS las rutas
    // activas y unicas aunque les falten dueños (ElegiblesAdm). Es lo mismo
    // que ADM ve en admin_iniciativas_catalogos.ashx (rutas_adm).
    private static CatalogoSolicitud CatalogoAdm(SqlConnection cn, List<object> tipos)
    {
        var dir = DirectorioOrganizacional.Cargar(cn);
        var activas = CatalogoRutasIniciativa.LeerRutasActivas(cn);
        var rutas = CatalogoRutasIniciativa.Asignaciones(activas, dir);
        var adm = CatalogoRutasIniciativa.ElegiblesAdm(activas, dir);
        return CatalogoSolicitud.ParaAdm(tipos, (System.Collections.IEnumerable)rutas["rutas"],
            (System.Collections.IEnumerable)adm["rutas_adm"]);
    }

    private static SqlConnection Abrir()
    {
        var cn = new SqlConnection(DashboardDb.CadenaConexion());
        try { cn.Open(); }
        catch { cn.Dispose(); throw; }
        return cn;
    }
}
