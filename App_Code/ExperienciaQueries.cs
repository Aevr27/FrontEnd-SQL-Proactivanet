// Capa de datos del Tablero de Experiencia al Usuario (experiencia/).
//
// Arma el mismo objeto que hasta ahora venia congelado en
// experiencia/data/experiencia.mock.json (el "const P = {...}" del monolito
// assets/Tablero_Experiencia.html), pero leyendolo de Tickets_Proactivanet.
// El contrato lo manda experiencia.js: aqui NO se rediseña ninguna llave ni
// se mueve al servidor ningun calculo que el tablero ya hace en el navegador.
//
// DE DONDE SALE CADA COSA
// -----------------------
//   volumen por slot     lo que da dbo.vw_TBSlotCAT        (script "Descargar
//                        (Slot, [Categoria V2])            script v2 usando
//                                                          vw_Tickets.sql")
//   volumen por mes      lo que da dbo.vw_TBMesCAT         (09_slots_por_mes.sql)
//                        Los dos en UNA pasada por dbo.vw_Tickets
//                        (LECTURA_COMBINADA), o del resumen precalculado
//                        (ExperienciaResumen); ver LeerVolumenPrincipal.
//
//   Los niveles C1 y C1&C2 ya NO se piden a vw_TBSlotC1 / _C2 ni a
//   vw_TBMesC1 / _C2: se repliegan de las dos vistas de arriba (ver
//   Replegar y la nota "UNA SOLA PASADA POR LAS VISTAS DE VOLUMEN").
//   Las cuatro vistas siguen existiendo en la base, sin usarse aqui.
//   iniciativas          dbo.vw_ProblemCategoria + dbo.Problem
//   duenos por categoria dbo.CatCategoriaDueno  \  DirectorioOrganizacional
//   manager de cada SO   dbo.CatPersona          /  (App_Code, compartido)
//   efectividad          dbo.ExpEfectividad + dbo.ExpEfectividadCorrida
//                        (60_efectividad_iniciativas.sql: ya calculada;
//                        el script no esta en este repositorio)
//
// Las tres vistas por slot y las tres por mes son la MISMA agrupacion con
// distinta primera columna, y las dos familias derivan C1/C1&C2/Categoria V2
// con fn_CategoriaC1 / fn_CategoriaC1C2 / fn_NormalizaCategoria. Por eso aqui
// se usan tal cual como llaves de cruce contra vw_ProblemCategoria, que
// deriva sus C1 y C1C2 con esas mismas funciones: si algun dia cambian, todo
// se mueve junto y no hay que tocar este archivo.
//
// POR QUE SE LEE LA VISTA Y NO LAS TABLAS
// ---------------------------------------
// dbo.vw_ProblemCategoria ya resuelve la herencia de dueños (el N2 exacto
// manda y, si no esta capturado, se hereda del C1). Repetir ese COALESCE aqui
// seria una segunda copia de una regla de negocio que ya vive en la base.
// De la vista se piden SOLO las columnas necesarias: sus columnas de volumen
// (Incidentes, Requerimientos, VolumenCategoria, VolumenUltimos30) son
// subconsultas COUNT contra dbo.Tickets y no se seleccionan, asi que el
// optimizador no las evalua. El volumen del tablero sale de las vistas de
// slot/mes, que es de donde salia en el Excel original.
//
// UNA CONSULTA POR CONCEPTO, NINGUNA DENTRO DE UN CICLO
// ----------------------------------------------------
// Son siete SELECT sueltos sobre una sola conexion; el cruce (categoria con
// sus iniciativas, folio con sus categorias, service owner con su manager) se
// hace en memoria con diccionarios. No hay N+1 ni un JOIN que multiplique
// iniciativas por tickets.
//
// UNA SOLA PASADA POR LAS VISTAS DE VOLUMEN
// -----------------------------------------
// De las seis vistas de volumen solo se leen DOS agregaciones: la de
// vw_TBSlotCAT y la de vw_TBMesCAT, reproducidas sobre vw_Tickets en una sola
// pasada (LECTURA_COMBINADA). Las de C1 y C1&C2 se repliegan en memoria (ver
// Replegar).
//
// No es un atajo: las seis salen de la misma vista base y C1 / C1&C2 son
// funcion pura de [Categoria V2] (fn_CategoriaC1 y fn_CategoriaC1C2 empiezan
// por normalizar su argumento, que es justo lo que ya trae esa columna). La
// llave gruesa se deriva de la fina, asi que sumar las filas finas da los
// mismos numeros, ticket por ticket.
//
// Lo que se ahorra son cuatro barridos completos de dbo.Tickets. Cada vista
// pasa por vw_TicketsSlotsBase / vw_TicketsMesBase, que evaluan POR FILA tres
// funciones escalares (fn_NormalizaCategoria, fn_CategoriaC1,
// fn_CategoriaC1C2). Un UDF escalar no inlineado se invoca una vez por fila y
// ademas serializa el plan -- con cientos de miles de tickets, seis
// agregaciones asi son la mayor parte del tiempo de este endpoint. Ahora son
// dos.
//
// Si algun dia se cambia fn_CategoriaC1 o fn_CategoriaC1C2 en la base, hay
// que reflejarlo en C1DeTsql / C1C2De: son las que replican ese corte. Lo
// mismo con fn_NormalizaCategoria y Normaliza.
//
// QUE CATEGORIAS EXISTEN: TICKETS *UNION* INICIATIVAS
// ---------------------------------------------------
// El universo de categorias NO sale solo de las vistas de volumen. Si
// saliera, una categoria con iniciativa pero sin un solo ticket en la
// ventana no existiria como categoria y su iniciativa no se pintaria en
// ningun lado, que es justo lo que pasaba.
//
// Las categorias entran por dos puertas:
//
//   Acumular      las que tuvieron tickets (vw_TBSlotCAT / vw_TBMesCAT),
//                 con su volumen por periodo;
//   AsegurarFila  las de las iniciativas ACTIVAS de dbo.vw_ProblemCategoria
//                 (VigenteEnOrigen = 1) que la primera puerta no trajo, en
//                 CERO: sin ninguna fila de volumen inventada.
//
// Las dos puertas usan la MISMA identidad de categoria -la ruta normalizada
// por fn_NormalizaCategoria, y sus cortes C1 / C1&C2 por fn_CategoriaC1 /
// fn_CategoriaC1C2-, asi que una categoria que llega por las dos se
// reconoce y queda una sola fila, con su volumen intacto.
//
// El catalogo de validez es la vigencia de la propia vista de iniciativas,
// que es la que este archivo ya consultaba. NO se usa dbo.Categorias: en
// este repo solo la lee la ruta de QA (sql/10_qa_web.sql), meterla aqui
// seria un segundo modelo de categoria en paralelo, y una categoria marcada
// inactiva en el catalogo puede tener una iniciativa activa perfectamente
// valida -precisamente la que hay que mostrar-.

using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Globalization;
using System.Text;

public static partial class ExperienciaQueries
{
    // Los cuatro agrupadores del tablero y su color. Son presentacion, no
    // datos: viven aqui -y no en la base- porque el mismo color tiene que
    // salir en la dona, en la leyenda y en las tarjetas. dbo.ProblemCategoria
    // .TipoAgrupado puede traer otros valores; experiencia.js ignora los que
    // no esten en esta lista (AGR.includes(i.agrup)).
    private static readonly string[] AGRUPADORES = { "Problem", "SorIA", "Adopcion", "Mejora" };
    private static readonly string[] AGRUPADOR_COLOR = { "#2563eb", "#7c3aed", "#0891b2", "#059669" };

    // Los tres estados que el tablero considera "iniciativa viva". Se comparan
    // sin acentos ni mayusculas (ver Clave): la base guarda "En Análisis" y
    // cualquier corte manual del Excel puede traerlo sin tilde.
    private static readonly string[] ESTADOS_ACTIVOS = { "En Análisis", "En Solución", "En Monitoreo" };

    private static readonly string[] MES_ABREV =
        { "Ene", "Feb", "Mar", "Abr", "May", "Jun", "Jul", "Ago", "Sep", "Oct", "Nov", "Dic" };

    // Cuantos slots pinta el tablero: 0 = ultimos 30 dias, 9 = el mas viejo.
    private const int SLOTS = 10;

    // Dias que mide un slot. Era un 30 suelto dentro de ArmarCalendario; ahora
    // viene del contrato compartido (DashboardDataInfo.DiasSlot) para que las
    // etiquetas del eje y el periodo que se publica en "meta" no puedan
    // separarse. No cambia la semantica: 0-30d, 31-60d, etc. siguen igual.
    private const int DIAS_SLOT = DashboardDataInfo.DiasSlot;

    // ------------------------------------------------------------------
    // Punto de entrada
    // ------------------------------------------------------------------

    // Arma el payload completo. 'anio' acota las vistas por mes (las de slot
    // son ventanas relativas y no llevan año). El detalle de tickets NO va
    // aqui: son decenas de miles de filas que el tablero solo necesita al
    // exportar, y las pide aparte (ExportarTickets).
    public static Dictionary<string, object> Construir(int anio)
    {
        return Construir(anio, DiagnosticoTiempos.Apagado);
    }

    // La llave de Web.config que, junto con ?diag=1, enciende los tiempos de
    // experiencia.ashx y experiencia_ti.ashx (DiagnosticoTiempos).
    public const string LLAVE_DIAGNOSTICO = "Diagnostico.Experiencia";

    // Lo mismo, midiendo cada paso en 'diag' (Server-Timing). Los tramos
    // envuelven las llamadas de siempre, en el mismo orden: no hay consultas
    // nuevas ni cambia ningun dato del payload.
    public static Dictionary<string, object> Construir(int anio, DiagnosticoTiempos diag)
    {
        if (diag == null) diag = DiagnosticoTiempos.Apagado;
        var hoy = DashboardDataInfo.HoyEnPresentacion();

        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        {
            using (diag.Medir("cn_open")) cn.Open();

            // El sello va primero: es la llave de la cache del volumen, dice si
            // hay resumen utilizable (ExperienciaResumen) y, su
            // MAX(FechaUltimaCargaDW), es el 'corte' de la pestana.
            ExperienciaCache.Sello sello;
            using (diag.Medir("corte")) sello = ExperienciaResumen.LeerSello(cn);
            DateTime? corte = sello.Corte;

            // --- volumen ---------------------------------------------------
            // Solo se consultan las DOS vistas de grano fino. Las de C1 y de
            // C1&C2 se derivan de ellas en memoria (ver Replegar): son la
            // misma poblacion agrupada mas grueso, y agrupar en el servidor
            // web cuesta microsegundos contra los segundos que cuesta volver
            // a barrer dbo.Tickets. Ver la nota "UNA SOLA PASADA POR LAS
            // VISTAS DE VOLUMEN" en la cabecera.
            // Solo esto sale de la cache (ExperienciaCache): depende nada mas
            // de dbo.Tickets. Iniciativas, dueños y efectividad se leen
            // siempre. Nadie modifica estas listas ni sus filas (Replegar
            // arma filas nuevas). De donde salen: LeerVolumenPrincipal.
            var volumen = ExperienciaCache.Obtener(
                "vol|" + anio.ToString(CultureInfo.InvariantCulture) + "|" + sello.Llave(),
                diag.Activo,
                () => LeerVolumenPrincipal(cn, anio, sello.Generacion, diag));
            ExperienciaCache.Anunciar("exp_fuente", volumen.Fuente);
            ExperienciaCache.Anunciar("exp_resumen", sello.Razon);
            var slotCat = volumen.Slot;
            var mesCat  = volumen.Mes;

            List<Volumen> slotC1, slotC2, mesC1, mesC2;
            using (var t = diag.Medir("replegar"))
            {
                slotC1 = Replegar(slotCat, true);
                slotC2 = Replegar(slotCat, false);
                mesC1  = Replegar(mesCat,  true);
                mesC2  = Replegar(mesCat,  false);
                t.Filas(slotC1.Count + slotC2.Count + mesC1.Count + mesC2.Count);
            }

            // --- iniciativas y catalogos -----------------------------------
            List<Detalle> detalle;
            using (var t = diag.Medir("ini"))
            {
                detalle = LeerIniciativasMedido(cn, hoy, null, diag);
                t.Filas(detalle.Count);
            }

            // --- ensamblado -------------------------------------------------
            // Un solo directorio de dueños para todo el payload: resolver la
            // herencia N2 -> C1 una vez y reusarla sale mas barato que
            // rearmar los diccionarios en cada bloque. Va antes que las
            // iniciativas sueltas porque esas ya necesitan resolver Manager.
            // Es el directorio compartido del sitio (App_Code/
            // DirectorioOrganizacional.cs): la regla de herencia no vive aqui.
            DirectorioOrganizacional dir;
            using (diag.Medir("dir")) dir = DirectorioOrganizacional.Cargar(cn);

            // Los dueños de cada iniciativa son los de su categoria, resueltos
            // por el MISMO directorio que resuelve los de las filas de
            // categoria. Ver AlinearDuenos.
            using (diag.Medir("alinear")) AlinearDuenos(detalle, dir);

            List<object> sueltas;
            using (var t = diag.Medir("sueltas"))
            {
                sueltas = LeerIniciativasSinCategoria(cn, hoy, dir);
                t.Filas(sueltas.Count);
            }
            Dictionary<string, object> efectividad;
            using (var t = diag.Medir("efect"))
            {
                efectividad = LeerEfectividad(cn, detalle);
                var filasEfect = efectividad != null ? efectividad["filas"] as List<object> : null;
                if (filasEfect != null) t.Filas(filasEfect.Count);
            }

            Dictionary<string, object> calendario;
            using (diag.Medir("cal")) calendario = ArmarCalendario(hoy, mesC1, anio);
            var mesActual = Convert.ToInt32(calendario["mes_actual"], CultureInfo.InvariantCulture);

            Dictionary<string, object> porFolio;
            using (var t = diag.Medir("folio"))
            {
                porFolio = AgruparPorFolio(detalle);
                t.Filas(porFolio.Count);
            }
            List<object> categorias;
            using (var t = diag.Medir("cat"))
            {
                categorias = ArmarCategorias(slotC1, slotC2, mesC1, mesC2, detalle, dir, mesActual);
                t.Filas(categorias.Count);
            }
            List<object> categoriasV2;
            using (var t = diag.Medir("cat_v2"))
            {
                categoriasV2 = ArmarCategoriasV2(slotCat, mesCat, detalle, dir);
                t.Filas(categoriasV2.Count);
            }
            var tResto = diag.Medir("resto");

            var salida = new Dictionary<string, object>();

            // El calendario va primero porque el resto de las llaves se leen
            // contra el (vol_slot/vol_mes usan estos mismos numeros).
            foreach (var kv in calendario)
                salida[kv.Key] = kv.Value;

            // El año con el que se armo el modo Mes: el export lo devuelve al
            // pedir el mes, para que el libro sea el mismo mes que se ve.
            salida["anio"] = anio;

            salida["categorias"] = categorias;
            salida["categorias_v2"] = categoriasV2;
            salida["categorias_por_folio"] = porFolio;
            salida["iniciativas_sin_categoria"] = sueltas;
            salida["efectividad"] = efectividad;

            foreach (var kv in ArmarCatalogos(dir))
                salida[kv.Key] = kv.Value;

            /* Metadato de frescura y periodo de ESTA pestana, en el contrato
               compartido (App_Code/DashboardDataInfo.cs). Los dos valores
               salen de donde ya salian los datos, no de un calculo nuevo:

                 sello    MAX(FechaUltimaCargaDW) de dbo.Tickets, el mismo
                          'corte' que ya alimentaba fecha_actualizacion -pero
                          con su hora, que el formato dd/MM/yyyy tiraba-. Lo
                          escribe el ETL con el reloj local del SQL Server
                          (UTC-06), como dbo.EtlLog.Fin, asi que va como
                          ZonaSello.YaLocal y se muestra tal cual (como Utc
                          se restaban otras seis horas);
                 periodo  el SLOT 0, que es la ventana de los ultimos
                          DIAS_SLOT dias contada desde el MISMO 'hoy' con el
                          que ArmarCalendario rotula el eje. Son fechas de
                          negocio: no cambian de zona. */
            var info = DashboardDataInfo.Periodo(
                "Experiencia al Usuario",
                corte,
                ZonaSello.YaLocal,
                hoy.AddDays(-DIAS_SLOT),
                hoy,
                "MAX(FechaUltimaCargaDW) de dbo.Tickets");

            salida["fecha_gen"] = hoy.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture);
            /* El dia del mismo sello, el que dice meta: se pide a
               SelloParaMostrar() para que las dos llaves no puedan discrepar
               si la zona del sello cambia. El mock y la pagina suelta siguen
               encontrando la llave con el mismo formato. */
            var selloLocal = info.SelloParaMostrar();
            salida["fecha_actualizacion"] = (selloLocal ?? hoy)
                .ToString("dd/MM/yyyy", CultureInfo.InvariantCulture);
            salida["liga_detalle"] = ExperienciaConfig.LigaDetalle();

            salida["meta"] = info.AJson();

            // Catalogos, sello, periodo y liga: lo que queda entre cat_v2 y
            // el return. Si algo de arriba truena, el tramo no se reporta.
            tResto.Dispose();
            return salida;
        }
    }

    // ------------------------------------------------------------------
    // 1) Volumen por slot y por mes
    // ------------------------------------------------------------------

    // Una fila de volumen: el periodo (slot 0..9 o mes 1..12), la llave de
    // categoria y el reparto por tipo de ticket.
    private sealed class Volumen
    {
        public int Periodo;
        public string Llave;
        public int Inc;      // Incidentes: [Incidencia] + [SorIA Incidentes]
        public int Pet;      // Requerimientos: [Petición de Servicio] + [SorIA Peticiones]
        public int Total;    // Total general (incluye 'Sin tipo' y cualquier otro tipo)
        // Solo en las filas de TIaTI (ExperienciaTIaTI.cs): los de TI a TI y,
        // de ellos, los de permisos. En las de volumen van en 0.
        public int Ti, TiPermisos;
    }

    // AGRUPACION DE TIPOS DE EXPERIENCIA: Incidentes = 'Incidencia' + 'SorIA
    // Incidentes'; Requerimientos = 'Petición de Servicio' + 'SorIA
    // Peticiones'. Las columnas de la vista son CASE excluyentes sobre el
    // mismo TipoTicket, asi que sumarlas no cuenta un ticket dos veces. Todos
    // es [Total general] sin restar nada, el mismo volumen con el que la foto
    // dbo.usp_Exp_CalcularTicketsReduce y la volumetria de Admin calculan
    // Tickets a reducir.
    private static Volumen VolumenDeColumnas(int periodo, string llave,
        int incidencia, int sorIAIncidentes, int peticion, int sorIAPeticiones, int total)
    {
        return new Volumen
        {
            Periodo = periodo,
            Llave = llave,
            Inc = incidencia + sorIAIncidentes,
            Pet = peticion + sorIAPeticiones,
            Total = total
        };
    }

    // LA LECTURA SLOT POR [Categoria V2], EN UNA PASADA
    // -------------------------------------------------
    // Devuelve exactamente lo que daria "SELECT ... FROM dbo.vw_TBSlotCAT GROUP
    // BY Slot, [Categoria V2]" (mismas filas, llaves y conteos, mismas columnas
    // y tipos), pero lee dbo.vw_Tickets y normaliza la categoria una vez por
    // valor crudo distinto, no por ticket: en QA (2026-11-30) 2.8 s contra 6.0 s.
    //   1) por (Slot, Categoria cruda exacta -BIN2-) cuenta los tickets de cada
    //      tipo con las MISMAS condiciones que vw_TBSlotCAT sobre el TipoTicket
    //      de vw_TicketsSlotsBase;
    //   2) fn_NormalizaCategoria una vez por grupo (NVARCHAR(500), intercalacion
    //      de la base, como en la vista) y se suma por (Slot, llave) con la
    //      intercalacion de la base, como el GROUP BY de la vista. Dos crudos
    //      iguales en BIN2 solo difieren en espacios al final, que la funcion
    //      recorta.
    // ACOPLAMIENTO: el WHERE es una copia del de vw_TicketsSlotsBase y las
    // condiciones de tipo, de vw_TBSlotCAT (definiciones de QA del 2026-11-30).
    // Si cambia cualquiera de las dos vistas, o fn_NormalizaCategoria, esto no
    // las sigue solo: hay que cambiarlo igual y volver a correr
    // sql/diag/qa_equivalencia_completa.sql (exige filas identicas).
    // ORDEN: la lectura por la vista no tenia ORDER BY; el plan de QA la
    // entregaba por [Categoria V2] DESC, Slot DESC. Se pide ese orden explicito.
    // Ninguna salida depende de el (C# y experiencia.js ordenan por valor), pero
    // fija los empates, que antes dependian del plan.
    // En una [Categoria V2] con grafias que la intercalacion junta (en QA no hay),
    // SQL elige una cualquiera, igual que la vista.
    private const string LECTURA_SLOT_CAT =
        "SELECT Periodo = g.Slot, Llave = g.Llave, " +
        "       Inc = SUM(g.Inc), SorInc = SUM(g.SorInc), Pet = SUM(g.Pet), SorPet = SUM(g.SorPet), Total = SUM(g.Total) " +
        "FROM (SELECT c.Slot, Llave = dbo.fn_NormalizaCategoria(c.Categoria COLLATE DATABASE_DEFAULT), " +
        "             c.Inc, c.SorInc, c.Pet, c.SorPet, c.Total " +
        "      FROM (SELECT t.Slot, " +
        "                   Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2, " +
        "                   Inc = SUM(CASE WHEN x.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END), " +
        "                   SorInc = SUM(CASE WHEN x.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END), " +
        "                   Pet = SUM(CASE WHEN x.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END), " +
        "                   SorPet = SUM(CASE WHEN x.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END), " +
        "                   Total = COUNT_BIG(*) " +
        "            FROM dbo.vw_Tickets AS t " +
        "            CROSS APPLY (SELECT TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo')) AS x " +
        "            WHERE t.FechaRegistro IS NOT NULL AND t.Slot IS NOT NULL " +
        "              AND NOT (t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes') " +
        "                       AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart' " +
        "                       AND t.Estado <> 'Rechazada') " +
        "            GROUP BY t.Slot, CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS c) AS g " +
        "GROUP BY g.Slot, g.Llave " +
        "ORDER BY g.Llave DESC, g.Slot DESC";

    // LA LECTURA SLOT + MES DEL AÑO, EN UNA PASADA
    // --------------------------------------------
    // Da lo mismo que LECTURA_SLOT_CAT mas "vw_TBMesCAT WHERE Anio = @anio" (en
    // QA, 2026-12-03, sin el filtro SorIA de abajo: 15,848 filas identicas,
    // sql/diag/qa_equivalencia_ti_a_ti.sql P2; 4.0 s contra 3.0 + 8.9 s; con el
    // filtro, P2 falta correrlo en QA), barriendo dbo.vw_Tickets UNA vez:
    //   - el WHERE es el de vw_TicketsMesBase (QA, 2026-11-27): FechaRegistro IS
    //     NOT NULL y sin las SorIA de 'Desk, Smart' no rechazadas. Va tal cual,
    //     sin ISNULL en Estado: con Estado NULL el NOT (...) da UNKNOWN y la vista
    //     tambien deja fuera esa fila. El de vw_TicketsSlotsBase se vuelve la
    //     columna EnSlot, y la fila de SLOT solo cuenta las EnSlot = 1. Mes es
    //     NULL fuera de @anio;
    //   - mismo truco que LECTURA_SLOT_CAT: se agrupa por la categoria cruda
    //     exacta (BIN2) y se normaliza una vez por grupo;
    //   - GROUPING SETS separa SLOT y mes sobre el agregado chico.
    // ACOPLAMIENTO: las mismas copias que LECTURA_SLOT_CAT, mas el WHERE de
    // vw_TicketsMesBase y las condiciones de tipo de vw_TBMesCAT. Si cambian,
    // cambiar esto y volver a correr qa_equivalencia_ti_a_ti.sql (P2).
    // Claude outputs/prototipo_resumen comprueba que el texto sigue siendo el
    // mismo que lleva ese script.
    private const string LECTURA_COMBINADA =
        "SELECT EsMes = GROUPING(g.Slot), Periodo = CASE WHEN GROUPING(g.Slot) = 0 THEN g.Slot ELSE g.Mes END, Llave = g.Llave, " +
        "       Inc = SUM(g.Inc), SorInc = SUM(g.SorInc), Pet = SUM(g.Pet), SorPet = SUM(g.SorPet), Total = SUM(g.Total) " +
        "FROM (SELECT c.Slot, c.Mes, c.EnSlot, Llave = dbo.fn_NormalizaCategoria(c.Categoria COLLATE DATABASE_DEFAULT), " +
        "             c.Inc, c.SorInc, c.Pet, c.SorPet, c.Total " +
        "      FROM (SELECT t.Slot, Mes = CASE WHEN YEAR(t.FechaRegistro) = @anio THEN MONTH(t.FechaRegistro) END, " +
        "                   EnSlot = CASE WHEN t.Slot IS NOT NULL AND NOT (t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes') " +
        "                                 AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart' AND t.Estado <> 'Rechazada') THEN 1 ELSE 0 END, " +
        "                   Categoria = CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2, " +
        "                   Inc = SUM(CASE WHEN x.TipoTicket = N'Incidencia' THEN 1 ELSE 0 END), " +
        "                   SorInc = SUM(CASE WHEN x.TipoTicket = N'SorIA Incidentes' THEN 1 ELSE 0 END), " +
        "                   Pet = SUM(CASE WHEN x.TipoTicket IN (N'Petición de Servicio', N'Peticion de Servicio') THEN 1 ELSE 0 END), " +
        "                   SorPet = SUM(CASE WHEN x.TipoTicket = N'SorIA Peticiones' THEN 1 ELSE 0 END), " +
        "                   Total = COUNT_BIG(*) " +
        "            FROM dbo.vw_Tickets AS t " +
        "            CROSS APPLY (SELECT TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(t.Tipo)), N''), N'Sin tipo')) AS x " +
        "            WHERE t.FechaRegistro IS NOT NULL " +
        "              AND NOT (t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes') " +
        "                       AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart' AND t.Estado <> 'Rechazada') " +
        "            GROUP BY t.Slot, CASE WHEN YEAR(t.FechaRegistro) = @anio THEN MONTH(t.FechaRegistro) END, " +
        "                     CASE WHEN t.Slot IS NOT NULL AND NOT (t.Tipo IN ('SorIA Peticiones', 'SorIA Incidentes') " +
        "                          AND ISNULL(t.FirmaSolucion, '') = 'Desk, Smart' AND t.Estado <> 'Rechazada') THEN 1 ELSE 0 END, " +
        "                     CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS c) AS g " +
        "GROUP BY GROUPING SETS ((g.EnSlot, g.Slot, g.Llave), (g.Mes, g.Llave)) " +
        "HAVING (GROUPING(g.Slot) = 0 AND g.EnSlot = 1) OR (GROUPING(g.Slot) = 1 AND g.Mes IS NOT NULL) " +
        "ORDER BY EsMes, Llave DESC, Periodo DESC";

    // Interruptores de Web.config para volver a las lecturas de antes sin
    // desplegar (por omision, las nuevas: su equivalencia ya paso en QA).
    public const string LLAVE_LECTURA_COMBINADA = "Experiencia.LecturaCombinada";
    public const string LLAVE_TI_UNA_PASADA = "Experiencia.TiUnaPasada";

    // Pruebas: fijan el interruptor o reemplazan el SQL nuevo (para forzar su falla).
    internal static bool? CombinadaForzada = null, TiUnaPasadaForzada = null;
    internal static string SqlCombinadaForzado = null, SqlTiUnaPasadaForzado = null;

    private static bool Interruptor(string llave, bool? forzado)
    {
        if (forzado.HasValue) return forzado.Value;
        try { return (System.Configuration.ConfigurationManager.AppSettings[llave] ?? "1").Trim() != "0"; }
        catch (System.Configuration.ConfigurationErrorsException) { return true; }
    }

    // Lo que guarda la cache del volumen: las filas finas y de donde salieron
    // (Server-Timing exp_fuente: resumen, combinada u original, con "-tras-errorN"
    // si la anterior no pudo correr).
    private sealed class VolumenLeido
    {
        public List<Volumen> Slot, Mes;
        public string Fuente;
    }

    // Del resumen si hay generacion utilizable; si no, la pasada combinada; y si
    // esa esta apagada o no puede correr, las dos lecturas de siempre. Cualquiera
    // da las mismas filas. Un tiempo agotado NO cae a la siguiente (ver
    // ExperienciaResumen.EsTiempoAgotado).
    private static VolumenLeido LeerVolumenPrincipal(SqlConnection cn, int anio, int? generacion, DiagnosticoTiempos diag)
    {
        string tras = "";
        if (generacion.HasValue)
        {
            try
            {
                var r = new VolumenLeido { Slot = new List<Volumen>(), Mes = new List<Volumen>(), Fuente = "resumen" };
                LeerFilasVolumen(ExperienciaResumen.Comando(cn, ExperienciaResumen.Slot(), generacion.Value, anio), diag, "vol_res_slot", r.Slot, null);
                LeerFilasVolumen(ExperienciaResumen.Comando(cn, ExperienciaResumen.Mes(), generacion.Value, anio), diag, "vol_res_mes", r.Mes, null);
                return r;
            }
            catch (SqlException ex)
            {
                if (ExperienciaResumen.EsTiempoAgotado(ex)) throw;
                tras = "-tras-error" + ex.Number.ToString(CultureInfo.InvariantCulture);
            }
        }
        if (Interruptor(LLAVE_LECTURA_COMBINADA, CombinadaForzada))
        {
            try
            {
                var r = new VolumenLeido { Slot = new List<Volumen>(), Mes = new List<Volumen>(), Fuente = "combinada" + tras };
                using (var cmd = new SqlCommand(SqlCombinadaForzado ?? LECTURA_COMBINADA, cn))
                {
                    cmd.CommandType = CommandType.Text;
                    cmd.Parameters.Add("@anio", SqlDbType.Int).Value = anio;
                    LeerFilasVolumen(cmd, diag, "vol_comb", r.Slot, r.Mes);
                }
                return r;
            }
            catch (SqlException ex)
            {
                if (ExperienciaResumen.EsTiempoAgotado(ex)) throw;
                tras = "-tras-error" + ex.Number.ToString(CultureInfo.InvariantCulture);
            }
        }
        return new VolumenLeido
        {
            Slot = LeerVolumenMedido(cn, "dbo.vw_TBSlotCAT", "Slot", "[Categoria V2]",  0, diag, "vol_slot"),
            Mes  = LeerVolumenMedido(cn, "dbo.vw_TBMesCAT",  "Mes",  "[Categoria V2]",  anio, diag, "vol_mes"),
            Fuente = "original" + tras,
        };
    }

    // Recorre filas (Periodo, Llave, Inc, SorInc, Pet, SorPet, Total). Con mes
    // distinto de null la primera columna es EsMes (LECTURA_COMBINADA) y reparte.
    // Sin periodo o sin llave la fila no se usa, como siempre.
    private static void LeerFilasVolumen(SqlCommand cmd, DiagnosticoTiempos diag, string prefijo,
                                         List<Volumen> slot, List<Volumen> mes)
    {
        int k = mes != null ? 1 : 0;
        var tExec = diag.Medir(prefijo + "_exec");
        using (var rd = cmd.ExecuteReader())
        {
            tExec.Dispose();
            using (var tRead = diag.Medir(prefijo + "_read"))
            {
                int n = 0;
                while (rd.Read())
                {
                    if (rd.IsDBNull(k) || rd.IsDBNull(k + 1))
                        continue;
                    var destino = mes != null && Convert.ToInt32(rd.GetValue(0), CultureInfo.InvariantCulture) == 1 ? mes : slot;
                    destino.Add(VolumenDeColumnas(
                        Convert.ToInt32(rd.GetValue(k), CultureInfo.InvariantCulture),
                        Convert.ToString(rd.GetValue(k + 1)),
                        Entero(rd.GetValue(k + 2)), Entero(rd.GetValue(k + 3)),
                        Entero(rd.GetValue(k + 4)), Entero(rd.GetValue(k + 5)),
                        Entero(rd.GetValue(k + 6))));
                    n++;
                }
                tRead.Filas(n);
            }
        }
    }

    // Lee una de las seis vistas de agregado. Todas tienen la misma forma;
    // lo unico que cambia es como se llama la primera columna (Slot o Mes) y
    // la de categoria (C1, [C1&C2] o [Categoria V2]).
    //
    // Las vistas ya vienen agrupadas por periodo + categoria + Aplica + Tipo
    // relacion, asi que aqui se vuelve a sumar para colapsar las dos ultimas:
    // el tablero no distingue por tipo de relacion.
    //
    // Las columnas de tipo salen NULL cuando no hubo tickets de ese tipo
    // (las vistas usan NULLIF(...,0) para imitar la tabla dinamica del Excel),
    // de ahi los ISNULL.
    private static List<Volumen> LeerVolumen(
        SqlConnection cn, string vista, string columnaPeriodo, string columnaLlave, int anio)
    {
        return LeerVolumenMedido(cn, vista, columnaPeriodo, columnaLlave, anio, DiagnosticoTiempos.Apagado, null);
    }

    // La misma lectura, con dos tramos: <prefijo>_exec (ExecuteReader, hasta
    // que SQL Server entrega la primera fila) y <prefijo>_read (recorrer el
    // reader, con las filas leidas). Nombre distinto, y no sobrecarga, porque
    // las pruebas buscan LeerVolumen por nombre con reflexion.
    private static List<Volumen> LeerVolumenMedido(
        SqlConnection cn, string vista, string columnaPeriodo, string columnaLlave, int anio,
        DiagnosticoTiempos diag, string prefijo)
    {
        string texto;
        if (anio <= 0 && vista == "dbo.vw_TBSlotCAT" && columnaPeriodo == "Slot" && columnaLlave == "[Categoria V2]")
        {
            texto = LECTURA_SLOT_CAT;
        }
        else
        {
            var sql = new StringBuilder();
            sql.Append("SELECT Periodo = ").Append(columnaPeriodo)
               .Append(", Llave = ").Append(columnaLlave)
               .Append(", Inc = SUM(ISNULL([Incidencia], 0))")
               .Append(", SorInc = SUM(ISNULL([SorIA Incidentes], 0))")
               .Append(", Pet = SUM(ISNULL([Petición de Servicio], 0))")
               .Append(", SorPet = SUM(ISNULL([SorIA Peticiones], 0))")
               .Append(", Total = SUM([Total general])")
               .Append(" FROM ").Append(vista);

            // Las vistas por mes acumulan años; las de slot son ventanas
            // relativas y no tienen columna Anio.
            if (anio > 0)
                sql.Append(" WHERE Anio = @anio");

            sql.Append(" GROUP BY ").Append(columnaPeriodo).Append(", ").Append(columnaLlave);
            texto = sql.ToString();
        }

        var filas = new List<Volumen>();

        using (var cmd = new SqlCommand(texto, cn))
        {
            cmd.CommandType = CommandType.Text;
            if (anio > 0)
                cmd.Parameters.AddWithValue("@anio", anio);
            LeerFilasVolumen(cmd, diag, prefijo, filas, null);
        }

        return filas;
    }

    // Repliega las filas de vw_TBSlotCAT / vw_TBMesCAT al nivel C1 (aC1 =
    // true) o C1&C2 (aC1 = false), o sea: lo mismo que devolvian
    // vw_TBSlotC1 / _C2 y vw_TBMesC1 / _C2, sin volver a la base.
    //
    // Es exacto, no una aproximacion. Las seis vistas salen de la MISMA vista
    // base (vw_TicketsSlotsBase / vw_TicketsMesBase), donde
    //
    //     CategoriaV2 = fn_NormalizaCategoria(Categoria)
    //     C1          = fn_CategoriaC1(Categoria)
    //     C1C2        = fn_CategoriaC1C2(Categoria)
    //
    // y las dos ultimas empiezan por normalizar su argumento. Como
    // fn_NormalizaCategoria es idempotente (recorta y cambia el NBSP), se
    // cumple C1 = fn_CategoriaC1(CategoriaV2) y C1C2 =
    // fn_CategoriaC1C2(CategoriaV2): la llave gruesa es funcion pura de la
    // fina, asi que agrupar por la fina y sumar da los mismos numeros que la
    // vista gruesa, ticket por ticket.
    //
    // El LEFT JOIN a CatServiceOwner de vw_TBSlotC2 tampoco cambia nada: esa
    // tabla tiene PK sobre C1C2 (0..1 coincidencias, sin multiplicar filas) y
    // su unica columna, ServiceOwner, ni siquiera se seleccionaba aqui.
    private static List<Volumen> Replegar(List<Volumen> origen, bool aC1)
    {
        // Indice periodo -> llave -> acumulado. Anidado, y no con una clave de
        // texto compuesta: cualquier separador que se eligiera podria aparecer
        // dentro de la categoria y juntar dos periodos distintos. La lista
        // aparte conserva el orden de aparicion, para que "categorias" salga
        // ordenado como hasta ahora.
        var indice = new Dictionary<int, Dictionary<string, Volumen>>();
        var salida = new List<Volumen>();

        foreach (var v in origen)
        {
            var llave = aC1 ? C1DeTsql(v.Llave) : C1C2De(v.Llave);
            // Llave vacia: la vista gruesa la habria emitido igual y
            // Acumular la descarta. Se descarta aqui, con el mismo efecto.
            if (string.IsNullOrEmpty(llave)) continue;

            Dictionary<string, Volumen> delPeriodo;
            if (!indice.TryGetValue(v.Periodo, out delPeriodo))
            {
                delPeriodo = new Dictionary<string, Volumen>(StringComparer.Ordinal);
                indice[v.Periodo] = delPeriodo;
            }

            Volumen acumulado;
            if (!delPeriodo.TryGetValue(llave, out acumulado))
            {
                acumulado = new Volumen();
                acumulado.Periodo = v.Periodo;
                acumulado.Llave = llave;
                delPeriodo[llave] = acumulado;
                salida.Add(acumulado);
            }

            acumulado.Inc += v.Inc;
            acumulado.Pet += v.Pet;
            acumulado.Total += v.Total;
            acumulado.Ti += v.Ti;
            acumulado.TiPermisos += v.TiPermisos;
        }

        return salida;
    }

    // Replica exacta de dbo.fn_CategoriaC1 sobre una ruta YA normalizada
    // (que es lo que trae la columna [Categoria V2] de las vistas CAT).
    //
    // No se reusa C1De: ese corte se salta los segmentos vacios y no recorta
    // el resultado, y aqui la llave tiene que salir caracter por caracter
    // igual a la que emitia vw_TBSlotC1 / vw_TBMesC1, o dejarian de cruzar
    // con las que ya arma Acumular. Sobre el catalogo real la unica ruta en
    // que difieren es "//", que la vista resolvia como cadena vacia (y
    // Acumular descarta) mientras que C1De la deja tal cual.
    private static string C1DeTsql(string rutaNormalizada)
    {
        if (string.IsNullOrEmpty(rutaNormalizada)) return string.Empty;

        var inicio = rutaNormalizada[0] == '/' ? 1 : 0;
        var siguiente = rutaNormalizada.IndexOf('/', inicio);

        var segmento = siguiente < 0
            ? rutaNormalizada.Substring(inicio)
            : rutaNormalizada.Substring(inicio, siguiente - inicio);

        return segmento.Trim();
    }

    // ------------------------------------------------------------------
    // 2) Iniciativas
    // ------------------------------------------------------------------

    // Una fila de dbo.vw_ProblemCategoria: la iniciativa contra UNA categoria.
    // Un folio con tres categorias son tres de estas.
    private sealed class Detalle
    {
        public string Folio;
        public string Categoria;
        public string C1;
        public string C1C2;
        public string Titulo;          // TituloIniciativa, o el del problem
        public string TituloProblem;
        public string Descripcion;
        public string Observaciones;
        public string Agrup;           // TipoAgrupado
        public string Estado;
        public int TicketsReduce;
        public double PctDisminucion;
        public string FAnalisis;       // yyyy-MM-dd, o null
        public string FSolucion;
        public string FCierre;
        public int NAnalisis;
        public int NSolucion;
        public int NCierre;
        public string Po;              // los de su categoria (AlinearDuenos)
        public string So;
        public string Director;
        public int Antiguedad;
        public string FCreacion;       // dbo.Problem.FechaCreacion, yyyy-MM-dd, o null
        public bool Activa;            // estado en ESTADOS_ACTIVOS
        public bool Retrasada;         // activa y con la fecha de su estado vencida
        public string SemFecha;        // verde / ambar / rojo
        public bool ControlFecha = true; // CatPrefijoProblem.ControlDeFecha de su prefijo
    }

    private static List<Detalle> LeerIniciativas(SqlConnection cn, DateTime hoy)
    {
        return LeerIniciativasDe(cn, hoy, null);
    }

    // soloFolio null = todas (lo de siempre); si no, el mismo SELECT con
    // "AND v.Codigo = @folio" (RegistroIniciativas(folio)). El filtro se
    // agrega al texto solo cuando hay folio: la consulta de todas no cambia.
    private static List<Detalle> LeerIniciativasDe(SqlConnection cn, DateTime hoy, string soloFolio)
    {
        return LeerIniciativasMedido(cn, hoy, soloFolio, DiagnosticoTiempos.Apagado);
    }

    // La misma lectura con tramos: ini_check (OBJECT_ID de ExpTicketsReduce),
    // ini_exec y ini_read. ini_read cuenta las filas LEIDAS, antes de
    // deduplicar: la diferencia con las conservadas ("ini" en Construir) es
    // el abanico de dbo.vw_ProblemCategoria (ver POR QUE SE DEDUPLICA).
    private static List<Detalle> LeerIniciativasMedido(
        SqlConnection cn, DateTime hoy, string soloFolio, DiagnosticoTiempos diag)
    {
        // p.Descripcion y p.Observaciones no las expone la vista y el tablero
        // las pinta en la tarjeta de la iniciativa, de ahi el JOIN a Problem.
        //
        // v.ProductOwner / v.ServiceOwner / v.DirectorPO ya NO se leen: los
        // dueños de la iniciativa son los de su categoria y los resuelve
        // AlinearDuenos con DirectorioOrganizacional, que es con lo que el
        // tablero filtra. Ver la nota "UNA SOLA RESOLUCION DE DUEÑOS" ahi.
        // TICKETS REDUCE: el calculado en la base (dbo.ExpTicketsReduce, del
        // 65_tickets_reduce_en_base.sql: % x tickets de la ruta en los
        // últimos 30 días), no el del Excel, que traía un volumen viejo o 0
        // (el 64 del 2026-10-09). Si la tabla aún no está instalada, o la
        // cuenta no la puede leer (para OBJECT_ID es lo mismo), se usa el del
        // Excel como antes. Una fila que el cálculo todavía no tiene (cargada
        // después) también cae al del Excel.
        //
        // El cálculo es una FOTO del día (tr.Pct = el % con el que se
        // calculó). Si el % de la fila ya no es ese -Admin lo cambió después
        // y adm.usp_GestionAdmin_TicketsReduce ya recalculó
        // ProblemCategoria.TicketsReduce con la misma regla-, la foto está
        // vieja y se usa el de la fila hasta el siguiente cálculo.
        bool calculado;
        using (diag.Medir("ini_check")) calculado = TieneTicketsReduceCalculado(cn);
        var SQL =
            "SELECT v.Codigo, v.Categoria, v.C1, v.C1C2, v.Iniciativa, v.Titulo, " +
            "       v.Estado, v.TipoAgrupado, " +
            (calculado ? "CASE WHEN tr.Codigo IS NOT NULL " +
                         "      AND (tr.Pct = v.PctDisminucion OR (tr.Pct IS NULL AND v.PctDisminucion IS NULL)) " +
                         "     THEN tr.TicketsReduce ELSE v.TicketsReduce END, "
                       : "v.TicketsReduce, ") +
            "       v.PctDisminucion, " +
            // La fecha de analisis (y su contador) es de la INICIATIVA, igual
            // en todas sus categorias: p.* y no v.*, porque la vista desplegada
            // (ADM_01) sustituye la de dbo.ProblemCategoria.FechaAnalisisCategoria
            // en las categorias ligadas despues, y con ella el semaforo y
            // NroCambio de esa fila divergian de la iniciativa.
            "       p.FechaAnalisis, v.FechaSolucion, v.FechaCierre, " +
            "       p.NroCambioFechaAnalisis, v.NroCambioFechaSolucion, v.NroCambioFechaCierre, " +
            "       p.Descripcion, p.Observaciones, p.FechaCreacion, " +
            "       ISNULL(cp.ControlDeFecha, 1) " +
            "FROM dbo.vw_ProblemCategoria AS v " +
            "INNER JOIN dbo.Problem AS p ON p.Codigo = v.Codigo " +
            "LEFT JOIN dbo.CatPrefijoProblem AS cp ON cp.Prefijo = p.Prefijo " +
            (calculado ? "LEFT JOIN dbo.ExpTicketsReduce AS tr ON tr.Codigo = v.Codigo AND tr.Categoria = v.Categoria " : "") +
            "WHERE v.VigenteEnOrigen = 1" +
            (soloFolio == null ? "" : " AND v.Codigo = @folio");

        var filas = new List<Detalle>();

        // POR QUE SE DEDUPLICA
        // --------------------
        // dbo.vw_ProblemCategoria abanica. Su LEFT JOIN contra
        // dbo.CatCategoriaDueno por C1 no es "el dueño de esta rama": es un
        // JOIN relacional que pega TODAS las filas N2 hermanas de ese C1, asi
        // que una fila de dbo.ProblemCategoria sale repetida tantas veces como
        // filas tenga su C1 en ese catalogo (28 para "Soria", 9 para
        // "S-FENIX WMS", 3 para "S-Punto de Venta").
        //
        // Sumar TicketsReduce sobre esas copias -que es lo que hacen
        // ArmarCategoriasV2, ArmarCategorias y reducePorFolio- multiplicaba el
        // compromiso por ese mismo factor: /Soria/Punto de Venta/Precios daba
        // 13.076 en vez de 467. Una hoja asi queda "cubierta al 100%" y
        // desaparece de Con/Sin Iniciativa, arrastrando su volumen fuera del
        // denominador del % de su rama.
        //
        // Se conserva la PRIMERA fila de cada (Codigo, Categoria), el mismo
        // criterio con el que DirectorioOrganizacional se queda con un solo
        // dueño por C1.
        // No es un recorte: esa pareja es unica en dbo.ProblemCategoria, asi
        // que las copias son identicas en todo lo que se lee aqui.
        //
        // Va en memoria y no como SELECT DISTINCT porque el SELECT arrastra
        // p.Descripcion y p.Observaciones: distinguir por esas dos columnas es
        // caro y depende de su tipo.
        //
        // Lo correcto de fondo seria que la vista resolviera el dueño de C1 con
        // un OUTER APPLY (SELECT TOP 1 ...) en vez de un JOIN, pero esa vista
        // la lee tambien dbo.vw_ProblemResumen y no se toca desde aqui.
        //
        // El separador de la clave es un espacio duro: fn_NormalizaCategoria lo
        // convierte en espacio normal, asi que no puede aparecer dentro de una
        // ruta ya normalizada y no puede confundir dos parejas distintas.
        const string SEP = " ";
        var vistas = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        using (var cmd = new SqlCommand(SQL, cn))
        {
            cmd.CommandType = CommandType.Text;
            if (soloFolio != null) ParametroFolio(cmd, soloFolio);
            var tExec = diag.Medir("ini_exec");
            using (var rd = cmd.ExecuteReader())
            using (var tRead = AbrirLectura(tExec, diag, "ini_read"))
            {
                long leidas = 0;
                while (rd.Read())
                {
                    leidas++;
                    var d = new Detalle();
                    d.Folio = Texto(rd.GetValue(0));

                    // La ruta se guarda NORMALIZADA, no cruda. Es la misma
                    // identidad de categoria que usa el resto del payload:
                    // [Categoria V2] de las vistas de volumen ya viene de
                    // fn_NormalizaCategoria, y v.C1 / v.C1C2 de esta misma
                    // vista salen de fn_CategoriaC1 / fn_CategoriaC1C2, que
                    // normalizan su argumento antes de cortar.
                    //
                    // Hace falta desde que el universo de categorias es la
                    // UNION de tickets e iniciativas (ver AsegurarFila): una
                    // ruta que traiga un NBSP o un espacio al final no
                    // cruzaria con su propia fila de volumen -los
                    // diccionarios de categoria comparan Ordinal- y se
                    // crearia una categoria duplicada, con el volumen en una
                    // copia y la iniciativa en la otra.
                    //
                    // Como fn_NormalizaCategoria es idempotente, las rutas
                    // que ya venian limpias -la inmensa mayoria- no cambian,
                    // y por tanto tampoco cambia lo que hoy publica
                    // categorias_por_folio ni el cruce de ticket_reduce.
                    d.Categoria = Normaliza(Texto(rd.GetValue(1)));

                    if (!vistas.Add((d.Folio ?? "") + SEP + (d.Categoria ?? "")))
                        continue;

                    d.C1 = Texto(rd.GetValue(2));
                    d.C1C2 = Texto(rd.GetValue(3));
                    d.TituloProblem = Texto(rd.GetValue(5));
                    // Un Problem recien creado puede tener su fila en
                    // ProblemCategoria antes de que alguien capture el titulo
                    // de la iniciativa. El titulo es un dato de PRESENTACION:
                    // se pinta el del Problem mientras tanto, igual que la
                    // tarjeta ya lo hacia con titulo_problem.
                    d.Titulo = Texto(rd.GetValue(4)) ?? d.TituloProblem;
                    d.Estado = Texto(rd.GetValue(6));
                    d.Agrup = Texto(rd.GetValue(7));
                    d.TicketsReduce = Entero(rd.GetValue(8));
                    d.PctDisminucion = Doble(rd.GetValue(9));
                    d.FAnalisis = Fecha(rd.GetValue(10));
                    d.FSolucion = Fecha(rd.GetValue(11));
                    d.FCierre = Fecha(rd.GetValue(12));
                    d.NAnalisis = Entero(rd.GetValue(13));
                    d.NSolucion = Entero(rd.GetValue(14));
                    d.NCierre = Entero(rd.GetValue(15));
                    d.Descripcion = Texto(rd.GetValue(16));
                    d.Observaciones = Texto(rd.GetValue(17));
                    d.Antiguedad = DiasDesde(rd.GetValue(18), hoy);
                    d.FCreacion = Fecha(rd.GetValue(18));
                    d.ControlFecha = Convert.ToBoolean(rd.GetValue(19));

                    Canonizar(d);
                    Semaforo(d, hoy);
                    filas.Add(d);
                }
                tRead.Filas(leidas);
            }
        }

        return filas;
    }

    // Cierra el tramo de ejecucion (ExecuteReader ya devolvio la primera
    // fila) y abre el de lectura del reader.
    private static DiagnosticoTiempos.Tramo AbrirLectura(
        DiagnosticoTiempos.Tramo exec, DiagnosticoTiempos diag, string nombre)
    {
        exec.Dispose();
        return diag.Medir(nombre);
    }

    // Detecta si está disponible el cálculo de Tickets Reduce (script 65).
    private static bool TieneTicketsReduceCalculado(SqlConnection cn)
    {
        using (var cmd = new SqlCommand(
            "SELECT CASE WHEN OBJECT_ID(N'dbo.ExpTicketsReduce', N'U') IS NOT NULL THEN 1 ELSE 0 END", cn))
        {
            return Convert.ToInt32(cmd.ExecuteScalar(), CultureInfo.InvariantCulture) == 1;
        }
    }

    // Iniciativas que todavia no tienen ninguna categoria asignada. El script
    // 13_experiencia_usuario.sql las esperaba (218 de 919 en el Excel de
    // referencia); el tablero las lista aparte porque no se pueden filtrar por
    // Director/PO/Manager/SO.
    //
    // Sin fila en ProblemCategoria no hay TipoAgrupado: se usa
    // Problem.TipoIniciativa, que es de donde sale aquel. Si no cae en uno de
    // los cuatro agrupadores, experiencia.js la ignora.
    private static List<object> LeerIniciativasSinCategoria(
        SqlConnection cn, DateTime hoy, DirectorioOrganizacional dir)
    {
        return LeerIniciativasSinCategoriaDe(cn, hoy, dir, null);
    }

    // soloFolio: como en LeerIniciativasDe.
    private static List<object> LeerIniciativasSinCategoriaDe(
        SqlConnection cn, DateTime hoy, DirectorioOrganizacional dir, string soloFolio)
    {
        var SQL =
            "SELECT p.Codigo, p.Titulo, p.TipoIniciativa, p.Estado, " +
            "       p.FechaAnalisis, p.FechaSolucion, p.FechaCierre, " +
            "       p.NroCambioFechaAnalisis, p.NroCambioFechaSolucion, p.NroCambioFechaCierre, " +
            "       p.Descripcion, p.Observaciones, p.FechaCreacion, " +
            "       p.OwnerServicio, p.OwnerProblem, p.Direccion, " +
            "       ISNULL(cp.ControlDeFecha, 1) " +
            "FROM dbo.Problem AS p " +
            "LEFT JOIN dbo.CatPrefijoProblem AS cp ON cp.Prefijo = p.Prefijo " +
            "WHERE p.VigenteEnOrigen = 1 " +
            "  AND NOT EXISTS (SELECT 1 FROM dbo.ProblemCategoria AS pc " +
            "                  WHERE pc.Codigo = p.Codigo AND pc.VigenteEnOrigen = 1)" +
            (soloFolio == null ? "" : " AND p.Codigo = @folio");

        var filas = new List<object>();

        using (var cmd = new SqlCommand(SQL, cn))
        {
            cmd.CommandType = CommandType.Text;
            if (soloFolio != null) ParametroFolio(cmd, soloFolio);
            using (var rd = cmd.ExecuteReader())
            {
                while (rd.Read())
                {
                    var d = new Detalle();
                    d.Folio = Texto(rd.GetValue(0));
                    d.Titulo = Texto(rd.GetValue(1));
                    d.TituloProblem = d.Titulo;
                    d.Agrup = Texto(rd.GetValue(2));
                    d.Estado = Texto(rd.GetValue(3));
                    d.FAnalisis = Fecha(rd.GetValue(4));
                    d.FSolucion = Fecha(rd.GetValue(5));
                    d.FCierre = Fecha(rd.GetValue(6));
                    d.NAnalisis = Entero(rd.GetValue(7));
                    d.NSolucion = Entero(rd.GetValue(8));
                    d.NCierre = Entero(rd.GetValue(9));
                    d.Descripcion = Texto(rd.GetValue(10));
                    d.Observaciones = Texto(rd.GetValue(11));
                    d.Antiguedad = DiasDesde(rd.GetValue(12), hoy);
                    d.FCreacion = Fecha(rd.GetValue(12));
                    d.So = Texto(rd.GetValue(13));
                    d.Po = Texto(rd.GetValue(14));
                    d.Director = Texto(rd.GetValue(15));
                    d.ControlFecha = Convert.ToBoolean(rd.GetValue(16));

                    Canonizar(d);
                    Semaforo(d, hoy);
                    filas.Add(Iniciativa(d, d.TicketsReduce, 0, dir));
                }
            }
        }

        return filas;
    }

    // Semaforo de la fecha comprometida, tal como lo pinta el tablero:
    //
    //   verde  la iniciativa no esta en ninguno de los tres estados vivos
    //          (cerrada: ya no hay compromiso que vencer)
    //   rojo   esta viva y la fecha del estado en el que esta ya paso
    //   ambar  esta viva y todavia no vence, o no tiene fecha capturada
    //
    // "retrazado" (asi, con z, es el nombre que usa el contrato) es el mismo
    // rojo en forma de 0/1, y fecha_retrasada lo repite como booleano porque
    // fdateSem() lo usa para pintar la celda de la fecha.
    private static void Semaforo(Detalle d, DateTime hoy)
    {
        d.Activa = EsActiva(d.Estado);

        if (!d.Activa)
        {
            d.SemFecha = "verde";
            d.Retrasada = false;
            return;
        }

        // Prefijos con CatPrefijoProblem.ControlDeFecha = 0 (REQ, RTI): no
        // tienen fecha comprometida que vencer. Siguen activas -cuentan en
        // totales-, pero nunca como retrasadas.
        if (!d.ControlFecha)
        {
            d.SemFecha = "ambar";
            d.Retrasada = false;
            return;
        }

        string fecha = null;
        var estado = Clave(d.Estado);
        if (estado == Clave("En Análisis")) fecha = d.FAnalisis;
        else if (estado == Clave("En Solución")) fecha = d.FSolucion;
        else if (estado == Clave("En Monitoreo")) fecha = d.FCierre;

        var compromiso = DateTime.MinValue;
        var hay = fecha != null && DateTime.TryParseExact(
            fecha, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out compromiso);

        d.Retrasada = hay && compromiso < hoy;
        d.SemFecha = d.Retrasada ? "rojo" : "ambar";
    }

    private static bool EsActiva(string estado)
    {
        var clave = Clave(estado);
        for (int i = 0; i < ESTADOS_ACTIVOS.Length; i++)
            if (Clave(ESTADOS_ACTIVOS[i]) == clave)
                return true;
        return false;
    }

    // Publica el estado y el agrupador con la grafia EXACTA del contrato
    // cuando el servidor ya los reconoce como uno de los suyos.
    //
    // El servidor compara tolerante (EsActiva por Clave: sin acentos, sin
    // mayusculas, sin espacios de sobra; EsAgrupador sin mayusculas), pero
    // experiencia.js compara exacto: ESTADOS_ACTIVOS.includes(i.estado) y
    // AGR.includes(i.agrup). Una iniciativa con "En Analisis" o "MEJORA"
    // sumaba a ini_total -la categoria se pintaba- y a la vez no salia en
    // Activas, Vencidas, la grafica de estados ni el modal. Se arregla el
    // dato que cruza el contrato, no se copia la tolerancia al navegador.
    //
    // Lo que no se reconoce sale tal cual (p. ej. "Cerrado"): el modal lo
    // cuenta por su grafia y no hay forma canonica que darle.
    //
    // El agrupador tambien se reconoce por Clave (2026-10-16): el alta de
    // Admin y la captura escriben "Adopcion" con tilde en la o, y negocio
    // confirmo que es el mismo agrupador. Con OrdinalIgnoreCase esas
    // iniciativas -activas- quedaban fuera de Activas, de la capacidad y de
    // la dona. EsAgrupador compara igual (la escritura de Admin).
    private static void Canonizar(Detalle d)
    {
        var estado = Clave(d.Estado);
        for (int i = 0; i < ESTADOS_ACTIVOS.Length; i++)
            if (Clave(ESTADOS_ACTIVOS[i]) == estado)
                d.Estado = ESTADOS_ACTIVOS[i];

        if (d.Agrup == null) return;
        var agrup = Clave(d.Agrup);
        for (int i = 0; i < AGRUPADORES.Length; i++)
            if (Clave(AGRUPADORES[i]) == agrup)
                d.Agrup = AGRUPADORES[i];
    }

    // ------------------------------------------------------------------
    // 2b) Efectividad de las iniciativas
    // ------------------------------------------------------------------

    // El KPI "% Efectividad Reducción". El calculo NO se hace aqui: lo deja
    // en dbo.ExpEfectividad el procedimiento del 60
    // (60_efectividad_iniciativas.sql), una vez al dia. Aqui solo se leen las
    // filas que cuentan -las medidas y las que estan en medicion- con lo
    // minimo para que experiencia.js sume Logro / Compromiso de las que pasan
    // sus filtros (efectividadDe).
    //
    // Cada fila lleva el C1 y el C1&C2 de SU iniciativa en el tablero, los de
    // 'detalle' por folio y ruta del Excel: son las llaves con las que
    // ArmarCategorias cuelga la iniciativa de sus categorias, asi que la
    // tarjeta se filtra igual que las demas. La ruta que se CUENTA
    // (categoria) puede ser otra -la traducida por dbo.CatRutaEquivalente-,
    // pero la iniciativa se filtra por donde el tablero la pinta. Si la fila
    // no esta en 'detalle', los cortes salen de la ruta del Excel.
    //
    // Sin el 60 instalado, sin calculo, o sin permiso de lectura (para
    // OBJECT_ID es lo mismo), devuelve null y la tarjeta dice S/D, como antes.
    // Las columnas que se leen son las del 60 segun el tablero de referencia;
    // su DDL no esta en este repositorio. Si no coinciden, la falla va a la
    // traza y la tarjeta queda en S/D: como el sello de DashboardDataInfo, es
    // un dato de mas que no puede tumbar el resto del tablero.
    private static Dictionary<string, object> LeerEfectividad(SqlConnection cn, List<Detalle> detalle)
    {
        try
        {
            using (var cmd = new SqlCommand(
                "SELECT CASE WHEN OBJECT_ID(N'dbo.ExpEfectividad', N'U') IS NOT NULL " +
                "             AND OBJECT_ID(N'dbo.ExpEfectividadCorrida', N'U') IS NOT NULL THEN 1 ELSE 0 END", cn))
            {
                if (Convert.ToInt32(cmd.ExecuteScalar(), CultureInfo.InvariantCulture) == 0) return null;
            }

            // El dia del calculo ya viene en la zona del negocio (el 60 lo saca
            // de UTC-06), no la hora del servidor.
            string calculado;
            using (var cmd = new SqlCommand("SELECT TOP (1) Hoy FROM dbo.ExpEfectividadCorrida ORDER BY Id DESC", cn))
            {
                calculado = Fecha(cmd.ExecuteScalar());
            }
            if (calculado == null) return null;

            // Espacio duro de separador, como en LeerIniciativas: no puede venir
            // dentro de una ruta normalizada.
            const string SEP = " ";
            var porFolioRuta = new Dictionary<string, Detalle>(StringComparer.OrdinalIgnoreCase);
            foreach (var d in detalle)
            {
                if (d.Folio == null || d.Categoria == null) continue;
                var k = d.Folio + SEP + d.Categoria;
                if (!porFolioRuta.ContainsKey(k)) porFolioRuta[k] = d;
            }

            const string SQL =
                "SELECT Codigo, CategoriaExcel, Categoria, Orden, Compromiso, Logro, SeMideDesde " +
                "FROM dbo.ExpEfectividad " +
                "WHERE Orden IN (14, 15) " +
                "ORDER BY Codigo, Categoria";

            var filas = new List<object>();
            using (var cmd = new SqlCommand(SQL, cn))
            {
                cmd.CommandType = CommandType.Text;
                using (var rd = cmd.ExecuteReader())
                {
                    while (rd.Read())
                    {
                        var folio = Texto(rd.GetValue(0));
                        var excel = Normaliza(Texto(rd.GetValue(1)));
                        Detalle d;
                        porFolioRuta.TryGetValue((folio ?? "") + SEP + (excel ?? ""), out d);

                        var f = new Dictionary<string, object>();
                        f["folio"] = folio;
                        f["categoria"] = Texto(rd.GetValue(2));
                        f["c1"] = d != null && !string.IsNullOrEmpty(d.C1) ? d.C1 : C1De(excel);
                        f["c1c2"] = d != null && !string.IsNullOrEmpty(d.C1C2) ? d.C1C2 : C1C2De(excel);
                        // 15 medida, 14 en medicion: los codigos del 41 / 60.
                        f["medida"] = Entero(rd.GetValue(3)) == 15;
                        f["comp"] = Math.Round(Doble(rd.GetValue(4)), 4);
                        f["logro"] = Math.Round(Doble(rd.GetValue(5)), 4);
                        f["se_mide_desde"] = Fecha(rd.GetValue(6));
                        filas.Add(f);
                    }
                }
            }

            var e = new Dictionary<string, object>();
            e["calculado"] = calculado;
            e["filas"] = filas;
            return e;
        }
        catch (Exception ex)
        {
            DashboardHandler.Registrar("ExperienciaQueries.Efectividad", ex);
            return null;
        }
    }

    // ------------------------------------------------------------------
    // 3) Fecha de corte
    // ------------------------------------------------------------------

    // Los dueños (dbo.CatCategoriaDueno) y el Manager de cada Service Owner
    // (dbo.CatPersona) ya no se leen aqui: los lee y los resuelve
    // DirectorioOrganizacional, que es compartido por todo el tablero.

    // ------------------------------------------------------------------
    // 4) Export de tickets (handlers/experiencia_exportar.ashx)
    // ------------------------------------------------------------------

    // Los dos periodos que sabe exportar el boton "Descargar Tickets", uno
    // por cada valor de "Ver por" del tablero. Son la lista blanca: el
    // handler rechaza cualquier otro valor antes de llegar aqui, y aqui se
    // vuelve a comprobar (ConsultaExport) para que ningun llamador pueda
    // meter otra cosa en el FROM.
    public const string MODO_SLOT = "slot";
    public const string MODO_MES = "mes";
    // Periodo cerrado que elige el usuario en el selector de "Descargar"
    // (Año o Rango personalizado): dias calendario inicio..fin, ambos
    // incluidos. "Mes pasado" no lo usa: va por MODO_MES.
    public const string MODO_RANGO = "rango";

    // Tope del rango: un año bisiesto completo. Un periodo mas largo
    // multiplica el costo de las UDF de la vista base sin que nadie lo pida.
    public const int DIAS_MAX_RANGO = 366;

    // Las vistas base pasan por tres UDF escalares por ticket; un mes
    // completo tarda mas que los 30 s por omision de SqlCommand.
    private const int TIMEOUT_EXPORT_SEGUNDOS = 180;
    // Un año entero son ~12 meses de ese mismo costo. Cabe en el
    // executionTimeout de 900 s de Web.config.
    private const int TIMEOUT_EXPORT_RANGO_SEGUNDOS = 600;

    // POR QUE EL EXPORT TIENE SU PROPIA CONSULTA
    // ------------------------------------------
    // Antes el boton pedia el payload COMPLETO del tablero con ?detalle=50000
    // -volvia a barrer las vistas de volumen y mandaba hasta 50.000 tickets- y
    // filtraba en el navegador. Tenia tres defectos: el SELECT estaba fijo en
    // Slot = 0, asi que en modo Mes solo salia la parte del mes que caia en
    // los ultimos 30 dias; el TOP (@tope) cortaba sin avisar lo mas viejo; y
    // cada descarga costaba una carga entera del tablero.
    //
    // Ahora el periodo lo resuelve SQL y los dueños el servidor, y solo viajan
    // los tickets que van a ir al libro.
    //
    // QUE REPRODUCE DEL TABLERO
    // -------------------------
    // Periodo: las MISMAS vistas base de las que salen los KPIs por categoria.
    //   slot  dbo.vw_TicketsSlotsBase, Slot = 0     (base de vw_TBSlotCAT)
    //   mes   dbo.vw_TicketsMesBase, Anio y Mes     (base de vw_TBMesCAT)
    // Ninguna filtra por Aplica, igual que LeerVolumen.
    //
    // Dueños: el MISMO DirectorioOrganizacional que resuelve las filas de
    // categoria (N2
    // exacto; si no hay, el del C1; Manager = CatPersona.Manager del SO), con
    // b.C1 / b.C1C2 de la vista, que salen de fn_CategoriaC1 /
    // fn_CategoriaC1C2 igual que las llaves de categoria. Un ticket queda con
    // los dueños de su fila C2 (o de su C1 si no tiene segundo nivel), y el
    // filtro se compara como pasaFiltroGlobal: igualdad exacta, vacio = sin
    // restriccion. Ver FiltroDuenos.
    //
    // No hay TOP: el export trae el periodo entero.
    public static List<object> ExportarTickets(string modo, int anio, int mes,
        string director, string po, string manager, string so, TicketTIaTI.Modo ti)
    {
        var sql = ConsultaExport(modo);
        var filtro = new FiltroDuenos(director, po, manager, so);
        bool porMes = modo == MODO_MES;

        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        {
            cn.Open();
            var dir = DirectorioOrganizacional.Cargar(cn);
            return LeerTicketsExport(cn, sql, TIMEOUT_EXPORT_SEGUNDOS, cmd =>
            {
                if (!porMes) return;
                cmd.Parameters.Add("@anio", SqlDbType.Int).Value = anio;
                cmd.Parameters.Add("@mes", SqlDbType.Int).Value = mes;
            }, dir, filtro, ti);
        }
    }

    // MODO_RANGO: tickets con FechaRegistro dentro de los dias inicio..fin
    // (los dos incluidos; solo cuenta la parte de fecha). En SQL va como
    // intervalo semiabierto [inicio, fin + 1 dia) para que entre todo el
    // ultimo dia, hasta 23:59:59.997, sin depender de la precision de la
    // columna. El handler ya valido inicio <= fin y el tope; aqui se vuelve
    // a comprobar para que ningun llamador se lo salte.
    public static List<object> ExportarTicketsRango(DateTime inicio, DateTime fin,
        string director, string po, string manager, string so, TicketTIaTI.Modo ti)
    {
        DateTime desde, hasta;
        LimitesRango(inicio, fin, out desde, out hasta);
        var sql = ConsultaExport(MODO_RANGO);
        var filtro = new FiltroDuenos(director, po, manager, so);

        using (var cn = new SqlConnection(DashboardDb.CadenaConexion()))
        {
            cn.Open();
            var dir = DirectorioOrganizacional.Cargar(cn);
            return LeerTicketsExport(cn, sql, TIMEOUT_EXPORT_RANGO_SEGUNDOS, cmd =>
            {
                cmd.Parameters.Add("@desde", SqlDbType.DateTime).Value = desde;
                cmd.Parameters.Add("@hasta", SqlDbType.DateTime).Value = hasta;
            }, dir, filtro, ti);
        }
    }

    // [desde, hasta) del rango inicio..fin en dias completos. Aparte para que
    // tools/tests/ExportarTicketsExperienciaSmoke.cs pruebe los bordes.
    private static void LimitesRango(DateTime inicio, DateTime fin, out DateTime desde, out DateTime hasta)
    {
        desde = inicio.Date;
        var ultimo = fin.Date;
        if (ultimo < desde)
            throw new ArgumentException("La fecha inicio es posterior a la fecha fin.");
        if ((ultimo - desde).TotalDays + 1 > DIAS_MAX_RANGO)
            throw new ArgumentException("El rango pasa del tope de dias.");
        hasta = ultimo.AddDays(1);
    }

    // Las 24 columnas del libro (COLUMNAS_TICKETS en experiencia.js) mas
    // C1 / C1C2 para resolver dueños y la clase de TI a TI (TicketTIaTI) para
    // el boton "Sin TI a TI"; esas tres no van al libro. Es la misma
    // proyeccion de siempre: solo cambia de que vista base sale el periodo.
    // Las dos vistas traen CodigoTicket, FechaRegistro, Grupo, Estado,
    // TipoRelacion, C1 y C1C2.
    private const string EXPORT_SELECT =
        "SELECT b.CodigoTicket, b.FechaRegistro, b.Grupo, b.Estado, " +
        "       t.Titulo, t.Descripcion, t.SolucionUsuario, b.TipoRelacion, " +
        "       b.C1, b.C1C2, " +
        "       t.FechaEstimadaResolucion, t.TecnicoSegundaLinea, t.Subestado, " +
        "       t.Prioridad, t.Cliente, t.Sucursal, t.Categoria, " +
        "       t.FechaFirmaSolucion, t.FechaUltimaModificacion, t.FechaFirmaCierre, " +
        "       t.FirmaCierreRevocacion, t.FirmaSolucion, " +
        "       t.ResponsableUltimaModificacion, t.NotificadoPor, t.Tipo, " +
        "       t.RegistradoPor ";

    // La clase de TI a TI con las columnas de dbo.vw_Tickets (t.* de
    // dbo.Tickets). Sus parametros los pone LeerTicketsExport.
    private static string ClaseTIaTIExport()
    {
        return ", TiATi = " + TicketTIaTI.Clase(new SqlCommand(), "t.Tipo", "b.C1", "t.Cliente", "t.Tienda") + " ";
    }

    // El texto completo sale de aqui y de nada mas: el modo solo elige entre
    // dos cadenas fijas. Ano y mes van como parametros.
    private static string ConsultaExport(string modo)
    {
        if (modo == MODO_SLOT)
            return EXPORT_SELECT + ClaseTIaTIExport() +
                "FROM dbo.vw_TicketsSlotsBase AS b " +
                "INNER JOIN dbo.vw_Tickets AS t ON t.CodigoTicket = b.CodigoTicket " +
                "WHERE b.Slot = 0 " +
                "ORDER BY b.FechaRegistro DESC";

        if (modo == MODO_MES)
            return EXPORT_SELECT + ClaseTIaTIExport() +
                "FROM dbo.vw_TicketsMesBase AS b " +
                "INNER JOIN dbo.vw_Tickets AS t ON t.CodigoTicket = b.CodigoTicket " +
                "WHERE b.Anio = @anio AND b.Mes = @mes " +
                "ORDER BY b.FechaRegistro DESC";

        // Misma vista base que MES (la que cubre todos los meses), pero por
        // fecha de registro: un rango no tiene por que empezar el dia 1.
        if (modo == MODO_RANGO)
            return EXPORT_SELECT + ClaseTIaTIExport() +
                "FROM dbo.vw_TicketsMesBase AS b " +
                "INNER JOIN dbo.vw_Tickets AS t ON t.CodigoTicket = b.CodigoTicket " +
                "WHERE b.FechaRegistro >= @desde AND b.FechaRegistro < @hasta " +
                "ORDER BY b.FechaRegistro DESC";

        throw new ArgumentException("Modo de export no reconocido.");
    }

    // Director / PO / Manager / SO del tablero. Mismo criterio que
    // pasaFiltroGlobal en experiencia.js: un filtro vacio no restringe y uno
    // puesto exige el valor exacto (tambien exige que el ticket TENGA dueño:
    // uno sin PO no pasa un filtro de PO). Los valores del select salen de
    // nombres ya pasados por Normaliza; se vuelve a normalizar aqui para que
    // un espacio de sobra en la URL no deje el export vacio.
    private sealed class FiltroDuenos
    {
        private readonly string _director, _po, _manager, _so;

        public FiltroDuenos(string director, string po, string manager, string so)
        {
            _director = Normaliza(director);
            _po = Normaliza(po);
            _manager = Normaliza(manager);
            _so = Normaliza(so);
        }

        public bool Pasa(string director, string po, string manager, string so)
        {
            return Igual(_director, director) && Igual(_po, po)
                && Igual(_manager, manager) && Igual(_so, so);
        }

        private static bool Igual(string filtro, string valor)
        {
            return filtro == null || string.Equals(filtro, valor, StringComparison.Ordinal);
        }
    }

    // Un ticket, por su C1 / C1C2: los dueños de su categoria contra el
    // filtro. Aparte del ciclo para que tools/tests/ExportarTicketsExperienciaSmoke.cs
    // pruebe exactamente esta decision.
    private static bool PasaExport(DirectorioOrganizacional dir, FiltroDuenos filtro, string c1, string c1c2)
    {
        string po, so, director, manager;
        dir.Resolver(c1, c1c2, out po, out so, out director, out manager);
        return filtro.Pasa(director, po, manager, so);
    }

    private static List<object> LeerTicketsExport(SqlConnection cn, string sql, int timeoutSegundos,
        Action<SqlCommand> parametros, DirectorioOrganizacional dir, FiltroDuenos filtro, TicketTIaTI.Modo ti)
    {
        var filas = new List<object>();

        using (var cmd = new SqlCommand(sql, cn))
        {
            cmd.CommandType = CommandType.Text;
            cmd.CommandTimeout = timeoutSegundos;
            parametros(cmd);
            TicketTIaTI.Parametros(cmd);

            using (var rd = cmd.ExecuteReader())
            {
                while (rd.Read())
                {
                    // Primero los dueños: el ticket que no pasa no se arma.
                    if (!PasaExport(dir, filtro, Texto(rd.GetValue(8)), Texto(rd.GetValue(9))))
                        continue;
                    // Con "Sin TI a TI" el libro es el mismo volumen que se ve.
                    if (TicketTIaTI.Quita(ti, Entero(rd.GetValue(26))))
                        continue;

                    // Solo las llaves de COLUMNAS_TICKETS. Categoria y Tipo
                    // van con sufijo _origen porque son los campos crudos de
                    // dbo.vw_Tickets, no CategoriaV2 / TipoTicket. Las fechas
                    // llevan hora: en firma y modificacion el dia solo no
                    // dice nada.
                    var t = new Dictionary<string, object>();
                    t["codigo"] = Texto(rd.GetValue(0));
                    t["fecha_registro"] = FechaHora(rd.GetValue(1));
                    t["grupo"] = Texto(rd.GetValue(2));
                    t["estado"] = Texto(rd.GetValue(3));
                    t["titulo"] = Texto(rd.GetValue(4));
                    t["descripcion"] = Texto(rd.GetValue(5));
                    t["solucion"] = Texto(rd.GetValue(6));
                    t["tipo_rel"] = Texto(rd.GetValue(7));
                    t["fecha_estimada_resolucion"] = FechaHora(rd.GetValue(10));
                    t["tecnico_segunda_linea"] = Texto(rd.GetValue(11));
                    t["subestado"] = Texto(rd.GetValue(12));
                    t["prioridad"] = Texto(rd.GetValue(13));
                    t["cliente"] = Texto(rd.GetValue(14));
                    t["sucursal"] = Texto(rd.GetValue(15));
                    t["categoria_origen"] = Texto(rd.GetValue(16));
                    t["fecha_firma_solucion"] = FechaHora(rd.GetValue(17));
                    t["fecha_ultima_modificacion"] = FechaHora(rd.GetValue(18));
                    t["fecha_firma_cierre"] = FechaHora(rd.GetValue(19));
                    t["firma_cierre_revocacion"] = Texto(rd.GetValue(20));
                    t["firma_solucion"] = Texto(rd.GetValue(21));
                    t["responsable_ultima_modificacion"] = Texto(rd.GetValue(22));
                    t["notificado_por"] = Texto(rd.GetValue(23));
                    t["tipo_origen"] = Texto(rd.GetValue(24));
                    t["registrado_por"] = Texto(rd.GetValue(25));
                    filas.Add(t);
                }
            }
        }

        return filas;
    }

    // ------------------------------------------------------------------
    // 5) Ensamblado: categorias
    // ------------------------------------------------------------------

    // Los dueños de una categoria -N2 exacto y, si no, heredados del C1- los
    // resuelve DirectorioOrganizacional.Resolver: es la misma regla del
    // COALESCE de dbo.vw_ProblemCategoria, aplicada aqui a las categorias que
    // salen de las vistas de volumen (que no pasan por esa vista).

    // UNA SOLA RESOLUCION DE DUEÑOS
    // -----------------------------
    // El filtro global del tablero (pasaFiltroGlobal en experiencia.js) se
    // aplica a las CATEGORIAS, y una iniciativa solo se ve a traves de la
    // categoria que la lleva: ese es el contrato -"no se pueden filtrar"
    // dice LeerIniciativasSinCategoria de las que no tienen categoria-. Los
    // dueños que pinta la iniciativa tienen que ser, por tanto, los mismos
    // con los que se filtra su categoria.
    //
    // No lo eran. La categoria se resolvia aqui, con el directorio; la
    // iniciativa traia los de dbo.vw_ProblemCategoria. Las dos aplican la
    // misma regla (N2 exacto, si no se hereda del C1), pero la vista hereda
    // con un LEFT JOIN por C1 que abanica a TODOS los N2 hermanos, y
    // LeerIniciativas se queda con la primera copia: para un N2 sin fila
    // propia en CatCategoriaDueno -justo el de una categoria recien creada-
    // la iniciativa se llevaba los dueños de un hermano cualquiera, y la
    // categoria los de otro. Resultado: la iniciativa decia "PO Y", se
    // filtraba por Y, y desaparecia porque su categoria era de otro PO.
    // Tambien divergian con espacios de sobra en CategoriaN2, que el "=" de
    // SQL ignora y el diccionario de aqui no.
    //
    // Ahora hay una sola resolucion para todo el payload -categorias,
    // categorias_v2, iniciativas, detalle de tickets y los catalogos de los
    // selects-: la de DirectorioOrganizacional, con la llave C1 / C1&C2 de la
    // propia
    // iniciativa (la misma que la pone en su fila de categoria).
    //
    // Las iniciativas sin categoria (LeerIniciativasSinCategoria) no pasan
    // por aqui: no tienen categoria de la que heredar y conservan los
    // dueños del propio Problem.
    private static void AlinearDuenos(List<Detalle> detalle, DirectorioOrganizacional dir)
    {
        foreach (var d in detalle)
        {
            var c1 = !string.IsNullOrEmpty(d.C1) ? d.C1 : C1De(d.Categoria);
            var c1c2 = !string.IsNullOrEmpty(d.C1C2) ? d.C1C2 : C1C2De(d.Categoria);
            string manager;
            dir.Resolver(c1, c1c2, out d.Po, out d.So, out d.Director, out manager);
        }
    }

    // Acumulador de una fila de "categorias": un C1 ("S-Punto de Venta") o un
    // C2 ("/S-Punto de Venta/Aplicativo"). El tablero distingue los dos con
    // el campo "nivel" y saca el C1 de un C2 partiendo por "/".
    private sealed class Fila
    {
        public string Categoria;
        public string Nivel;      // C1 o C2
        public string C1;
        public Dictionary<int, int> Slot = new Dictionary<int, int>();
        public Dictionary<int, int> Mes = new Dictionary<int, int>();
        public int Inc, Pet, Total;   // reparto por tipo del slot 0
        // Las mismas series que Slot / Mes, pero SOLO con los tickets de un
        // tipo: Inc = columna [Incidencia], Pet = [Petición de Servicio] de
        // la vista. Alimentan el selector Todos / Incidentes /
        // Requerimientos del tablero (ver VolTipo).
        public Dictionary<int, int> SlotInc = new Dictionary<int, int>();
        public Dictionary<int, int> SlotPet = new Dictionary<int, int>();
        public Dictionary<int, int> MesInc = new Dictionary<int, int>();
        public Dictionary<int, int> MesPet = new Dictionary<int, int>();
    }

    private static List<object> ArmarCategorias(
        List<Volumen> slotC1, List<Volumen> slotC2,
        List<Volumen> mesC1, List<Volumen> mesC2,
        List<Detalle> detalle, DirectorioOrganizacional dir, int mesActual)
    {
        var filas = new Dictionary<string, Fila>(StringComparer.Ordinal);

        Acumular(filas, slotC1, "C1", true);
        Acumular(filas, slotC2, "C2", true);
        Acumular(filas, mesC1, "C1", false);
        Acumular(filas, mesC2, "C2", false);

        // Iniciativas indexadas por la rama a la que pertenecen: un C1 recibe
        // todas las de su rama, un C2 solo las de su C1&C2. Las dos llaves
        // salen de las mismas funciones fn_CategoriaC1 / fn_CategoriaC1C2 con
        // las que las vistas de volumen arman C1 y [C1&C2], asi que cruzan
        // exactamente.
        var porC1 = new Dictionary<string, List<Detalle>>(StringComparer.OrdinalIgnoreCase);
        var porC1C2 = new Dictionary<string, List<Detalle>>(StringComparer.OrdinalIgnoreCase);
        foreach (var d in detalle)
        {
            // Mismo repliegue de emergencia que la UNION de mas abajo: si la
            // vista no poblo el nivel, se corta de la ruta. Asi la fila que
            // AsegurarFila crea con la llave derivada encuentra su
            // iniciativa, en vez de nacer vacia.
            Agregar(porC1, !string.IsNullOrEmpty(d.C1) ? d.C1 : C1De(d.Categoria), d);
            Agregar(porC1C2, !string.IsNullOrEmpty(d.C1C2) ? d.C1C2 : C1C2De(d.Categoria), d);
        }

        // UNION con el universo de iniciativas.
        //
        // Hasta aqui 'filas' solo tiene las ramas que tuvieron tickets. Una
        // rama cuyas categorias no registraron ni un ticket en ninguno de
        // los diez slots ni en ningun mes del año no aparece en las vistas
        // de volumen, asi que Acumular no le creo fila y las dos busquedas
        // de mas abajo (porC1 / porC1C2) nunca llegaban a hacerse: la
        // iniciativa existia en 'detalle' y no se pintaba en ningun lado.
        //
        // Las llaves son las de la propia vista de iniciativas (v.C1 y
        // v.C1C2, derivadas por fn_CategoriaC1 / fn_CategoriaC1C2), o sea
        // exactamente las mismas que emiten las vistas de volumen. Por eso
        // una categoria que SI tiene tickets se reconoce y AsegurarFila no
        // hace nada: no se duplica ninguna fila existente ni se toca su
        // volumen.
        //
        // El unico filtro es EsRegistroDeIniciativa: que la fila SEA una
        // iniciativa. Ni el estado ni el agrupador recortan aqui -ver la
        // nota "QUE NO PUEDE ESCONDER UNA INICIATIVA" en ese helper-, porque
        // una iniciativa cerrada o con un TipoAgrupado fuera de AGRUPADORES
        // SI se publica cuando su categoria tiene tickets (mas abajo,
        // c["iniciativas"] lleva la rama entera sin filtrar). Recortarla solo
        // cuando no hay volumen la escondia por una condicion de tickets, que
        // es justo lo que esta union existe para evitar.
        //
        // Las llaves C1 / C1&C2 salen de la vista; si vinieran vacias se
        // derivan de la propia ruta con los mismos cortes (C1De / C1C2De son
        // las replicas de fn_CategoriaC1 / fn_CategoriaC1C2), para que una
        // fila con el nivel sin poblar tampoco se quede sin donde colgarse.
        foreach (var d in detalle)
        {
            if (!EsRegistroDeIniciativa(d)) continue;

            var c1 = !string.IsNullOrEmpty(d.C1) ? d.C1 : C1De(d.Categoria);
            var c1c2 = !string.IsNullOrEmpty(d.C1C2) ? d.C1C2 : C1C2De(d.Categoria);

            AsegurarFila(filas, c1, "C1");
            AsegurarFila(filas, c1c2, "C2");
        }

        // vol_reduce_folio es del folio completo, no de la rama: se suma una
        // sola vez para todos.
        var reducePorFolio = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        foreach (var d in detalle)
        {
            if (d.Folio == null) continue;
            int v;
            reducePorFolio.TryGetValue(d.Folio, out v);
            reducePorFolio[d.Folio] = v + d.TicketsReduce;
        }

        var salida = new List<object>();

        foreach (var f in filas.Values)
        {
            List<Detalle> rama;
            if (f.Nivel == "C1")
            {
                if (!porC1.TryGetValue(f.Categoria, out rama)) rama = new List<Detalle>();
            }
            else
            {
                if (!porC1C2.TryGetValue(f.Categoria, out rama)) rama = new List<Detalle>();
            }

            string po, so, director, manager;
            dir.Resolver(f.C1, f.Nivel == "C2" ? f.Categoria : null,
                         out po, out so, out director, out manager);

            var c = new Dictionary<string, object>();
            c["categoria"] = f.Categoria;
            c["nivel"] = f.Nivel;
            c["c1"] = f.C1;

            var volActual = Periodo(f.Slot, 0);
            var volAnterior = Periodo(f.Slot, 1);
            c["vol_actual"] = volActual;
            c["vol_anterior"] = volAnterior;
            c["delta"] = volActual - volAnterior;

            var volMes = Periodo(f.Mes, mesActual);
            var volMesAnterior = Periodo(f.Mes, mesActual - 1);
            c["vol_actual_mes"] = volMes;
            c["vol_anterior_mes"] = volMesAnterior;
            c["delta_mes"] = volMes - volMesAnterior;

            // El reparto por tipo es el del periodo vigente (slot 0), igual
            // que vol_actual. inc y pet ya traen sus tipos SorIA
            // (VolumenDeColumnas); reqopr es el resto ("Sin tipo" y cualquier
            // tipo nuevo), para que inc + pet + reqopr siempre de el volumen
            // del slot.
            c["inc"] = f.Inc;
            c["pet"] = f.Pet;
            c["reqopr"] = Math.Max(0, f.Total - f.Inc - f.Pet);

            // ini/ini_total/ret son sobre iniciativas ACTIVAS de la rama, en
            // unidades de "tickets que la iniciativa se comprometio a
            // reducir". No dependen del modo SLOT/MES.
            var ini = new Dictionary<string, object>();
            var porAgrup = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            var iniTotal = 0;
            var ret = 0;

            foreach (var d in rama)
            {
                if (!d.Activa || !EsAgrupador(d.Agrup)) continue;
                int v;
                porAgrup.TryGetValue(d.Agrup, out v);
                porAgrup[d.Agrup] = v + d.TicketsReduce;
                iniTotal += d.TicketsReduce;
                if (d.Retrasada) ret += d.TicketsReduce;
            }

            for (int i = 0; i < AGRUPADORES.Length; i++)
            {
                int v;
                porAgrup.TryGetValue(AGRUPADORES[i], out v);
                ini[AGRUPADORES[i]] = v;
            }

            c["ini"] = ini;
            c["ini_total"] = iniTotal;
            // pct_inic lo recalcula el tablero contra el volumen de hojas
            // (KPI-2); aqui va en 0 igual que en el mock para no competir
            // con ese calculo.
            c["pct_inic"] = 0;
            c["ret"] = ret;
            c["pct_en_tiempo"] = iniTotal > 0
                ? Math.Max(0.0, Math.Min(1.0, 1.0 - (double)ret / iniTotal))
                : 1.0;

            c["po"] = po;
            c["so"] = so;
            c["director"] = director;
            c["manager"] = manager;

            c["vol_slot"] = Mapa(f.Slot);
            c["vol_mes"] = Mapa(f.Mes);
            c["vol_tipo"] = VolTipo(f);
            c["iniciativas"] = Iniciativas(rama, reducePorFolio, dir);

            salida.Add(c);
        }

        return salida;
    }

    // Las iniciativas de una rama, deduplicadas por folio: un folio que ataca
    // tres categorias del mismo C1 sale una vez, con la suma de lo que reduce
    // DENTRO de esa rama (tickets_reduce). vol_reduce_folio, en cambio, es lo
    // que reduce en total, aunque parte caiga en otra rama.
    private static List<object> Iniciativas(
        List<Detalle> rama, Dictionary<string, int> reducePorFolio, DirectorioOrganizacional dir)
    {
        var porFolio = new Dictionary<string, Detalle>(StringComparer.OrdinalIgnoreCase);
        var reduceRama = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        var orden = new List<string>();

        foreach (var d in rama)
        {
            if (d.Folio == null) continue;
            if (!porFolio.ContainsKey(d.Folio))
            {
                porFolio[d.Folio] = d;
                orden.Add(d.Folio);
            }
            int v;
            reduceRama.TryGetValue(d.Folio, out v);
            reduceRama[d.Folio] = v + d.TicketsReduce;
        }

        var salida = new List<object>();
        foreach (var folio in orden)
        {
            var d = porFolio[folio];
            int total;
            reducePorFolio.TryGetValue(folio, out total);
            salida.Add(Iniciativa(d, reduceRama[folio], total, dir));
        }

        return salida;
    }

    // Una iniciativa tal como la pinta el tablero.
    //   tickets_reduce    lo que reduce dentro de la rama que se esta viendo
    //   vol_reduce_folio  lo que reduce el folio completo
    //   riesgo_folio      vol_reduce_folio si va retrasada, 0 si no: es el
    //                     volumen comprometido que hoy esta en riesgo, y es
    //                     la columna por la que ordenan las tres tablas de
    //                     iniciativas
    private static Dictionary<string, object> Iniciativa(
        Detalle d, int ticketsReduce, int volReduceFolio, DirectorioOrganizacional dir)
    {
        var i = new Dictionary<string, object>();
        i["folio"] = d.Folio;
        i["titulo"] = d.Titulo;
        i["agrup"] = d.Agrup;
        i["estado"] = d.Estado;
        i["tickets_reduce"] = ticketsReduce;
        i["vol_reduce_folio"] = volReduceFolio;
        i["riesgo_folio"] = d.Retrasada ? volReduceFolio : 0;
        i["retrazado"] = d.Retrasada ? 1 : 0;
        i["antiguedad"] = d.Antiguedad;
        i["f_creacion"] = d.FCreacion;
        // CatPrefijoProblem.ControlDeFecha del prefijo (false: REQ/RTI, sin
        // fecha que vencer; ver Semaforo). Lo usa el semaforo del registro
        // de Admin para no contar esas como "Sin fecha".
        i["control_fecha"] = d.ControlFecha;
        i["f_analisis"] = d.FAnalisis;
        i["f_solucion"] = d.FSolucion;
        i["f_cierre"] = d.FCierre;
        i["n_analisis"] = d.NAnalisis;
        i["n_solucion"] = d.NSolucion;
        i["n_cierre"] = d.NCierre;
        i["po"] = d.Po;
        i["so"] = d.So;
        // El Manager no viene en la fila: se deriva del Service Owner por
        // dbo.CatPersona, la misma jerarquia que usan las categorias.
        i["manager"] = dir.ManagerDe(d.So);
        i["director"] = d.Director;
        i["sem_fecha"] = d.SemFecha;
        i["fecha_retrasada"] = d.Retrasada;
        i["observaciones"] = d.Observaciones;
        i["titulo_problem"] = d.TituloProblem;
        i["descripcion"] = d.Descripcion;
        return i;
    }

    // ------------------------------------------------------------------
    // 6) Ensamblado: categorias_v2 y categorias_por_folio
    // ------------------------------------------------------------------

    // categorias_v2 son las rutas COMPLETAS (C3, C4, ...), no solo C1/C2: es
    // la base con la que el tablero calcula "Con Iniciativa" y "Sin
    // Iniciativa" a nivel de hoja.
    private static List<object> ArmarCategoriasV2(
        List<Volumen> slotCat, List<Volumen> mesCat,
        List<Detalle> detalle, DirectorioOrganizacional dir)
    {
        var filas = new Dictionary<string, Fila>(StringComparer.Ordinal);

        Acumular(filas, slotCat, null, true);
        Acumular(filas, mesCat, null, false);

        // Tickets Reduce comprometido contra la ruta exacta, solo de
        // iniciativas activas: es lo que el tablero resta del volumen de la
        // hoja para separar Con/Sin Iniciativa.
        var reduce = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        var conIniciativa = new Dictionary<string, bool>(StringComparer.OrdinalIgnoreCase);
        foreach (var d in detalle)
        {
            if (d.Categoria == null) continue;
            conIniciativa[d.Categoria] = true;
            if (!d.Activa || !EsAgrupador(d.Agrup)) continue;
            int v;
            reduce.TryGetValue(d.Categoria, out v);
            reduce[d.Categoria] = v + d.TicketsReduce;
        }

        // UNION con el universo de iniciativas, igual que en
        // ArmarCategorias pero a nivel de ruta completa: la categoria de una
        // iniciativa activa que no tuvo tickets en ningun periodo no viene
        // en vw_TBSlotCAT ni en vw_TBMesCAT, y sin fila aqui el
        // tiene_iniciativa / ticket_reduce que se acaban de indexar no los
        // lee nadie.
        //
        // d.Categoria ya viene normalizado por LeerIniciativas, asi que la
        // llave es la misma cadena que trae [Categoria V2] para esa ruta.
        //
        // El filtro es el mismo que en ArmarCategorias: solo
        // EsRegistroDeIniciativa. Ni el estado ni el agrupador recortan, por
        // la misma razon -en una ruta CON tickets esas iniciativas ya se
        // publican hoy (tiene_iniciativa se marca sin mirar ninguno de los
        // dos, unas lineas mas arriba), asi que esconderlas cuando la ruta no
        // tiene volumen seria ocultarlas por una condicion de tickets.
        //
        // Va ANTES de calcular es_hoja a proposito: el comentario de abajo
        // define es_hoja sobre el catalogo completo y sin mirar el volumen
        // del periodo, y estas rutas ahora son parte de ese catalogo. Para
        // la vista de Con/Sin Iniciativa eso es inocuo -experiencia.js
        // reevalua "hoja del periodo" en esHojaPeriodo(), que solo mira
        // rutas con volumen > 0-, pero si afecta al historico, que filtra
        // por el es_hoja estatico: una ruta que hasta hoy era hoja y ahora
        // tiene una descendiente con iniciativa deja de serlo, que es la
        // jerarquia correcta.
        foreach (var d in detalle)
        {
            if (!EsRegistroDeIniciativa(d)) continue;
            AsegurarFila(filas, d.Categoria, null);
        }

        // es_hoja: una ruta deja de ser hoja si existe otra que cuelga de
        // ella. Se calcula sobre el catalogo completo, sin mirar el volumen
        // del periodo (experiencia.js ya reevalua "hoja del periodo" por su
        // cuenta en esHojaPeriodo()).
        var conHijos = new Dictionary<string, bool>(StringComparer.Ordinal);
        foreach (var ruta in filas.Keys)
        {
            var partes = ruta.Split('/');
            for (int i = 2; i < partes.Length; i++)
                conHijos[string.Join("/", partes, 0, i)] = true;
        }

        var salida = new List<object>();

        foreach (var f in filas.Values)
        {
            string po, so, director, manager;
            dir.Resolver(f.C1, C1C2De(f.Categoria), out po, out so, out director, out manager);

            int red;
            reduce.TryGetValue(f.Categoria, out red);

            var c = new Dictionary<string, object>();
            c["categoria"] = f.Categoria;
            c["vol_slot"] = Mapa(f.Slot);
            c["vol_mes"] = Mapa(f.Mes);
            c["vol_tipo"] = VolTipo(f);
            c["es_hoja"] = !conHijos.ContainsKey(f.Categoria);
            c["tiene_iniciativa"] = conIniciativa.ContainsKey(f.Categoria);
            c["ticket_reduce"] = red;
            c["po"] = po;
            c["so"] = so;
            c["director"] = director;
            c["manager"] = manager;
            salida.Add(c);
        }

        return salida;
    }

    // folio -> las categorias que ataca, con cuanto reduce en cada una.
    private static Dictionary<string, object> AgruparPorFolio(List<Detalle> detalle)
    {
        var salida = new Dictionary<string, object>(StringComparer.Ordinal);

        foreach (var d in detalle)
        {
            if (d.Folio == null) continue;

            object lista;
            if (!salida.TryGetValue(d.Folio, out lista))
            {
                lista = new List<object>();
                salida[d.Folio] = lista;
            }

            var fila = new Dictionary<string, object>();
            fila["categoria"] = d.Categoria;
            fila["tickets_reduce"] = d.TicketsReduce;
            fila["pct_dism"] = d.PctDisminucion;
            fila["titulo_problem"] = d.TituloProblem;
            fila["descripcion"] = d.Descripcion;
            ((List<object>)lista).Add(fila);
        }

        return salida;
    }

    // ------------------------------------------------------------------
    // 7) Catalogos y calendario
    // ------------------------------------------------------------------

    private static Dictionary<string, object> ArmarCatalogos(DirectorioOrganizacional dir)
    {
        // directores, managers, jerarquia y jerarquia_mgr: los selects de
        // personas, armados por el directorio compartido.
        var salida = dir.Catalogos();

        var agrupadores = new List<object>();
        var acolor = new Dictionary<string, object>();
        for (int i = 0; i < AGRUPADORES.Length; i++)
        {
            agrupadores.Add(AGRUPADORES[i]);
            acolor[AGRUPADORES[i]] = AGRUPADOR_COLOR[i];
        }
        salida["agrupadores"] = agrupadores;
        salida["acolor"] = acolor;

        return salida;
    }

    // slots      etiquetas del eje en modo SLOT: el 0 son los ultimos 30 dias
    //            y por eso lleva el sufijo; los demas son el mes en el que
    //            cae su ventana de 30 dias hacia atras.
    // meses      etiquetas en modo MES: de enero al mes en curso.
    private static Dictionary<string, object> ArmarCalendario(
        DateTime hoy, List<Volumen> mesC1, int anio)
    {
        var slots = new List<object>();
        var slotNums = new List<object>();
        for (int s = 0; s < SLOTS; s++)
        {
            var fecha = hoy.AddDays(-DIAS_SLOT * s);
            var etiqueta = MES_ABREV[fecha.Month - 1];
            slots.Add(s == 0 ? etiqueta + " (0-30d)" : etiqueta);
            slotNums.Add(s);
        }

        // Los meses se toman de los que realmente trae la vista para el año
        // pedido, no de un 1..12 fijo: si el año todavia no empieza en enero
        // (o si falta un mes sin tickets) el eje no inventa columnas.
        var conDatos = new SortedSet<int>();
        foreach (var v in mesC1)
            if (v.Periodo >= 1 && v.Periodo <= 12)
                conDatos.Add(v.Periodo);

        var meses = new List<object>();
        var mesNums = new List<object>();
        foreach (var m in conDatos)
        {
            meses.Add(MES_ABREV[m - 1]);
            mesNums.Add(m);
        }

        var salida = new Dictionary<string, object>();
        salida["slots"] = slots;
        salida["slot_nums"] = slotNums;
        salida["meses"] = meses;
        salida["mes_nums"] = mesNums;
        // mes_actual es el mes contra el que el tablero compara en modo MES.
        // Tiene que ser uno de los que trae mes_nums: el dia 1, antes del
        // primer ticket del mes, apuntar al mes en curso dejaria todas las
        // graficas en cero. Si el mes de hoy todavia no tiene filas -o se
        // esta consultando un año pasado-, se usa el ultimo con datos.
        var ultimoConDatos = conDatos.Count > 0 ? Ultimo(conDatos) : 12;
        salida["mes_actual"] = (anio == hoy.Year && conDatos.Contains(hoy.Month))
            ? hoy.Month
            : ultimoConDatos;
        return salida;
    }

    // ------------------------------------------------------------------
    // Utilidades
    // ------------------------------------------------------------------

    // Vuelca las filas de una vista de volumen en el acumulador por
    // categoria. 'nivel' null = categorias_v2 (rutas completas), donde el
    // nivel no aplica.
    private static void Acumular(
        Dictionary<string, Fila> filas, List<Volumen> volumen, string nivel, bool esSlot)
    {
        foreach (var v in volumen)
        {
            if (string.IsNullOrEmpty(v.Llave)) continue;

            Fila f;
            if (!filas.TryGetValue(v.Llave, out f))
            {
                f = new Fila();
                f.Categoria = v.Llave;
                f.Nivel = nivel;
                f.C1 = nivel == "C1" ? v.Llave : C1De(v.Llave);
                filas[v.Llave] = f;
            }

            var destino = esSlot ? f.Slot : f.Mes;
            int actual;
            destino.TryGetValue(v.Periodo, out actual);
            destino[v.Periodo] = actual + v.Total;

            Sumar(esSlot ? f.SlotInc : f.MesInc, v.Periodo, v.Inc);
            Sumar(esSlot ? f.SlotPet : f.MesPet, v.Periodo, v.Pet);

            // El reparto por tipo solo interesa en el periodo vigente.
            if (esSlot && v.Periodo == 0)
            {
                f.Inc += v.Inc;
                f.Pet += v.Pet;
                f.Total += v.Total;
            }
        }
    }

    // Asegura que exista la fila de una categoria, la haya visto Acumular o
    // no. Si ya esta, no toca nada: el volumen que ya acumulo manda.
    //
    // POR QUE EXISTE
    // --------------
    // Acumular es la unica puerta por la que entraban categorias, y solo ve
    // filas de vw_TBSlotCAT / vw_TBMesCAT. Una categoria sin UN SOLO ticket
    // en ningun periodo no tiene fila en esas vistas, asi que no existia
    // como categoria y su iniciativa no tenia donde colgarse: el
    // TryGetValue de ArmarCategorias / ArmarCategoriasV2 fallaba y la
    // iniciativa desaparecia del tablero. El universo de categorias pasa a
    // ser tickets UNION iniciativas.
    //
    // CERO TICKETS, NO TICKETS FABRICADOS
    // -----------------------------------
    // La fila nace con Slot y Mes VACIOS y con Inc/Pet/Total en 0. No se
    // inventa ninguna fila de volumen: Periodo() sobre un diccionario vacio
    // devuelve 0 -asi que vol_actual, vol_anterior y sus variantes de mes
    // salen en 0- y Mapa() devuelve un objeto vacio, que es lo que
    // experiencia.js ya espera (volSlotOMes cae a ||0). El reparto por tipo
    // queda en 0 y reqopr = max(0, 0-0-0) = 0.
    //
    // La llave tiene que salir de las mismas funciones que la de Acumular
    // (fn_CategoriaC1 / fn_CategoriaC1C2 / fn_NormalizaCategoria, o sus
    // replicas), porque el diccionario compara Ordinal; de ahi que quien
    // llama pase v.C1 / v.C1C2 de la vista, o la ruta ya normalizada.
    private static void AsegurarFila(Dictionary<string, Fila> filas, string llave, string nivel)
    {
        if (string.IsNullOrEmpty(llave)) return;
        if (filas.ContainsKey(llave)) return;

        var f = new Fila();
        f.Categoria = llave;
        f.Nivel = nivel;
        f.C1 = nivel == "C1" ? llave : C1De(llave);
        filas[llave] = f;
    }

    // "/A/B/C" -> "A". Mismo corte que dbo.fn_CategoriaC1.
    private static string C1De(string ruta)
    {
        if (string.IsNullOrEmpty(ruta)) return ruta;
        var partes = ruta.Split('/');
        for (int i = 0; i < partes.Length; i++)
            if (partes[i].Length > 0)
                return partes[i];
        return ruta;
    }

    // "/A/B/C" -> "/A/B". Mismo corte que dbo.fn_CategoriaC1C2.
    private static string C1C2De(string ruta)
    {
        if (string.IsNullOrEmpty(ruta)) return ruta;
        var s = ruta[0] == '/' ? ruta : "/" + ruta;
        var p2 = s.IndexOf('/', 1);
        if (p2 < 0) return s;
        var p3 = s.IndexOf('/', p2 + 1);
        if (p3 < 0) return s;
        return s.Substring(0, p3);
    }

    private static void Agregar(Dictionary<string, List<Detalle>> mapa, string llave, Detalle d)
    {
        if (string.IsNullOrEmpty(llave)) return;
        List<Detalle> lista;
        if (!mapa.TryGetValue(llave, out lista))
        {
            lista = new List<Detalle>();
            mapa[llave] = lista;
        }
        lista.Add(d);
    }

    // Si la fila de 'detalle' es un registro de iniciativa de verdad, y por
    // tanto merece que exista la categoria a la que apunta.
    //
    // Es el UNICO filtro de la union "tickets UNION iniciativas", y es de
    // integridad del dato, no de negocio:
    //
    //   Folio    el Problem al que pertenece. LeerIniciativas lo trae del
    //            INNER JOIN contra dbo.Problem y deduplica por
    //            (Codigo, Categoria), asi que sin Folio no hay registro que
    //            identificar.
    //
    // Ya NO se exige titulo de iniciativa (v.Iniciativa). Esa condicion solo
    // regia en la union: en una categoria CON tickets la misma fila se
    // publicaba igual -porC1 / porC1C2 no la miran-, asi que un Problem
    // recien creado, con su categoria asignada pero el titulo de la
    // iniciativa aun sin capturar, existia o no segun hubiera tickets. Es
    // justo la condicion de volumen que esta union existe para quitar. La
    // fila de dbo.ProblemCategoria vigente ES el registro; el titulo cae al
    // del Problem en LeerIniciativas.
    //
    // QUE NO PUEDE ESCONDER UNA INICIATIVA
    // ------------------------------------
    // Ni el estado (EsActiva), ni el TipoAgrupado (EsAgrupador), ni que la
    // categoria este marcada inactiva, ni que falte de dbo.Categorias, ni
    // que no tenga un solo ticket en ningun slot ni en ningun mes, ni que no
    // aparezca en vw_TBSlotCAT / vw_TBMesCAT. Todo eso son hechos del
    // CATALOGO o del VOLUMEN de tickets, y una iniciativa valida no deja de
    // existir por ellos: en una categoria que si tiene tickets esas mismas
    // filas ya se publican hoy.
    //
    // La elegibilidad (activa + agrupador) sigue viva donde le toca: en los
    // agregados ini / ini_total / ret, que son "tickets comprometidos por
    // iniciativas vivas". Esta funcion decide si la CATEGORIA existe, no
    // cuanto suma la iniciativa.
    //
    // La categoria en si la valida AsegurarFila, que ignora la llave vacia.
    private static bool EsRegistroDeIniciativa(Detalle d)
    {
        return d != null
            && !string.IsNullOrEmpty(d.Folio);
    }

    // Por Clave (sin acentos, mayusculas ni espacios), como Canonizar. Las
    // lecturas ya llegan canonizadas; quien la necesita asi es la escritura
    // de Admin (ConsumeAlEscribir sobre el dato crudo): el alta guarda
    // "Adopcion" con tilde y, comparada exacta, se saltaba el tope del 100%.
    private static bool EsAgrupador(string agrup)
    {
        if (agrup == null) return false;
        var clave = Clave(agrup);
        for (int i = 0; i < AGRUPADORES.Length; i++)
            if (Clave(AGRUPADORES[i]) == clave)
                return true;
        return false;
    }

    // Suma un valor al periodo de una serie. Un 0 no crea la llave: la serie
    // de un tipo sin tickets queda vacia, igual que Mapa espera.
    private static void Sumar(Dictionary<int, int> serie, int periodo, int valor)
    {
        if (valor == 0) return;
        int actual;
        serie.TryGetValue(periodo, out actual);
        serie[periodo] = actual + valor;
    }

    // Volumen por tipo de registro de una fila, para el selector Todos /
    // Incidentes / Requerimientos de experiencia.js:
    //
    //   inc  [Incidencia] + [SorIA Incidentes] de vw_TBSlotCAT / vw_TBMesCAT
    //   req  [Petición de Servicio] + [SorIA Peticiones]
    //
    // (ver VolumenDeColumnas). Las columnas Incidentes / Requerimientos de
    // dbo.vw_ProblemCategoria no se usan aqui; si tambien cuentan SorIA no
    // esta verificado. "Todos" no viaja aqui: es vol_slot / vol_mes, el
    // [Total general] de la vista, con "Sin tipo" y cualquier otro tipo. inc
    // y req no se obtienen restando: cada serie suma columnas de la vista.
    private static Dictionary<string, object> VolTipo(Fila f)
    {
        var inc = new Dictionary<string, object>();
        inc["slot"] = Mapa(f.SlotInc);
        inc["mes"] = Mapa(f.MesInc);
        var req = new Dictionary<string, object>();
        req["slot"] = Mapa(f.SlotPet);
        req["mes"] = Mapa(f.MesPet);
        var salida = new Dictionary<string, object>();
        salida["inc"] = inc;
        salida["req"] = req;
        return salida;
    }

    private static int Periodo(Dictionary<int, int> mapa, int p)
    {
        int v;
        return mapa.TryGetValue(p, out v) ? v : 0;
    }

    // El contrato pide las llaves como cadena ("0".."9", "1".."12"), que es
    // como las lee experiencia.js (c.vol_slot[String(periodo)]).
    private static Dictionary<string, object> Mapa(Dictionary<int, int> origen)
    {
        var salida = new Dictionary<string, object>();
        foreach (var kv in origen)
            salida[kv.Key.ToString(CultureInfo.InvariantCulture)] = kv.Value;
        return salida;
    }

    private static int Ultimo(SortedSet<int> valores)
    {
        var ultimo = 0;
        foreach (var v in valores) ultimo = v;
        return ultimo;
    }

    // Comparacion tolerante de estados: sin acentos, sin mayusculas y sin
    // espacios de sobra. La base guarda "En Análisis", pero un corte del
    // Excel puede traer "EN ANALISIS".
    private static string Clave(string s)
    {
        if (string.IsNullOrEmpty(s)) return "";
        var normal = s.Trim().ToUpperInvariant().Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(normal.Length);
        for (int i = 0; i < normal.Length; i++)
        {
            var c = normal[i];
            if (CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark)
                sb.Append(c);
        }
        return sb.ToString();
    }

    // Replica de dbo.fn_NormalizaCategoria: la definicion de identidad de una
    // categoria en todo el tablero (ver DirectorioOrganizacional.Normaliza,
    // que es la unica implementacion). Aqui se usa para las rutas.
    private static string Normaliza(string ruta)
    {
        return DirectorioOrganizacional.Normaliza(ruta);
    }

    private static string Texto(object v)
    {
        if (v == null || v is DBNull) return null;
        var s = Convert.ToString(v);
        return string.IsNullOrEmpty(s) ? null : s;
    }

    private static int Entero(object v)
    {
        if (v == null || v is DBNull) return 0;
        return Convert.ToInt32(v, CultureInfo.InvariantCulture);
    }

    private static double Doble(object v)
    {
        if (v == null || v is DBNull) return 0;
        return Convert.ToDouble(v, CultureInfo.InvariantCulture);
    }

    // El tablero parte las fechas con split('-'), asi que van como
    // yyyy-MM-dd y nunca como el ISO con hora que usan otros handlers.
    private static string Fecha(object v)
    {
        if (v == null || v is DBNull) return null;
        return Convert.ToDateTime(v, CultureInfo.InvariantCulture)
                      .ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    }

    // Fecha con hora, como texto: las columnas de dbo.Tickets son DATETIME2(0).
    private static string FechaHora(object v)
    {
        if (v == null || v is DBNull) return null;
        return Convert.ToDateTime(v, CultureInfo.InvariantCulture)
                      .ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture);
    }

    private static int DiasDesde(object v, DateTime hoy)
    {
        if (v == null || v is DBNull) return 0;
        var d = Convert.ToDateTime(v, CultureInfo.InvariantCulture);
        var dias = (hoy - d.Date).Days;
        return dias > 0 ? dias : 0;
    }
}

// Configuracion propia del tablero de Experiencia. Vive en Web.config, no en
// el codigo: la liga de detalle es una carpeta de SharePoint con token en la
// URL y cambia sin que cambie el tablero.
public static class ExperienciaConfig
{
    public static string LigaDetalle()
    {
        return System.Configuration.ConfigurationManager.AppSettings["ExperienciaLigaDetalle"];
    }
}
