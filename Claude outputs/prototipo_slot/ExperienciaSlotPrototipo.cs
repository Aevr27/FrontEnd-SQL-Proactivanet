// ExperienciaSlotPrototipo.cs - PROTOTIPO aislado (no esta en App_Code: el sitio no
// lo compila). Lecturas SLOT de Experiencia que devuelven las MISMAS columnas que
// ExperienciaQueries.LeerVolumenMedido (Periodo, Llave, Inc, SorInc, Pet, SorPet,
// Total), para poder compararlas contra la lectura original y descartarlas sin
// tocar nada mas. Se prueban con SlotPrototipoLocalDbHarness.cs (misma carpeta).
//
// POR QUE PUEDEN SER EQUIVALENTES (contra las definiciones de QA del 2026-11-30)
//   vw_TBSlotCAT agrupa vw_TicketsSlotsBase por (Slot, CategoriaV2, Aplica,
//   TipoRelacion) y LeerVolumenMedido lo repliega a (Slot, CategoriaV2) sumando
//   las columnas de tipo. Aplica es constante y TipoRelacion solo parte grupos que
//   C# vuelve a juntar, asi que el resultado es, por (Slot, CategoriaV2 con la
//   intercalacion de la base): cuantos tickets de cada tipo y cuantos en total.
//   Aqui se cuenta lo mismo en dos pasos:
//     1) por (Slot, Categoria CRUDA exacta) -BIN2-, con las mismas condiciones de
//        tipo que la vista (TipoTicket = ISNULL(NULLIF(LTRIM(RTRIM(Tipo)),''),
//        'Sin tipo'), comparado con la intercalacion de la columna);
//     2) fn_NormalizaCategoria una vez por grupo crudo (recibe NVARCHAR(500) con
//        la intercalacion de la base, como en la vista) y se suma por (Slot,
//        llave) con la intercalacion de la base, como el GROUP BY de la vista.
//   La funcion es determinista y dos crudos iguales en BIN2 (solo difieren en
//   espacios al final) dan la misma llave, porque la funcion los recorta.
//   Filtro de filas: el de vw_TicketsSlotsBase COPIADO (FechaRegistro y Slot no
//   nulos y su NOT (...)); si esa vista cambia en la base, esto tiene que cambiar
//   con ella (la comparacion de QA lo detecta).
//   Grafia: en un grupo (Slot, llave) con varias grafias que la intercalacion
//   junta, SQL devuelve una cualquiera, igual que la vista. En QA no hay ninguno
//   (diagnostico del 2026-11-30).
//   Orden: la lectura original no tiene ORDER BY; el plan de QA la entrega por
//   [Categoria V2] DESC, Slot DESC (Sort del plan real). Aqui se pide ese orden
//   explicito, para que el diccionario de C# inserte las categorias igual.
//
// COSTO QUE ATACA (planes reales de QA, 2026-11-30)
//   La normalizacion por ticket (2.05 s) y el Sort de 404k filas (1.34 s) de la
//   original. El recorrido de vw_Tickets (2.3 s, sus filtros sobre las 1.07M
//   filas de dbo.Tickets) queda: es de la vista compartida (Ruta 2, DBA).
using System;

public static class ExperienciaSlotPrototipo
{
    // Todos los SLOT: reemplazo directo de la lectura ORIGINAL (mismas filas, mismo
    // orden). C# no cambia nada mas: el universo de categorias y vol_slot de los
    // SLOT >= 10 siguen saliendo de aqui. Sin parametros.
    public static readonly string LecturaCompleta = Construir(false);

    // Solo SLOT 0..@slotMax, con un rango de FechaRegistro que el indice por fecha
    // puede buscar (un dia de margen a cada lado: SYSUTCDATETIME se evalua por
    // referencia) MAS el filtro exacto por Slot, que es el que decide. Necesita el
    // universo aparte (U1 o lo que lo sustituya). Parametro @slotMax INT.
    public static readonly string LecturaVentana = Construir(true);

    private static string Construir(bool ventana)
    {
        return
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
            (ventana
                ? "              AND t.FechaRegistro >= DATEADD(DAY, -30 * (@slotMax + 1), CAST(DATEADD(HOUR, -6, SYSUTCDATETIME()) AS DATE)) " +
                  "              AND t.FechaRegistro < DATEADD(DAY, 2, CAST(DATEADD(HOUR, -6, SYSUTCDATETIME()) AS DATE)) " +
                  "              AND t.Slot >= 0 AND t.Slot <= @slotMax "
                : "") +
            "            GROUP BY t.Slot, CAST(t.Categoria AS NVARCHAR(500)) COLLATE Latin1_General_BIN2) AS c) AS g " +
            "GROUP BY g.Slot, g.Llave " +
            "ORDER BY g.Llave DESC, g.Slot DESC";
    }
}
