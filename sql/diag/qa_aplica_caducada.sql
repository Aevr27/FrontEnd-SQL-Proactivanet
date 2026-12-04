/* =====================================================================================
   qa_aplica_caducada.sql  -  SOLO LECTURA.  Base: Tickets_Proactivanet
   Una sola corrida para cerrar lo que queda de Caducada / Aplica (S0 de
   qa_sello_sha2.sql, 2026-12-03):
     A1  texto completo de dbo.fn_TicketAplica, dbo.vw_TicketsMesBase y dbo.vw_TBMesCAT
         (para ver si algun WHERE / HAVING filtra por Aplica) y de que depende la funcion.
     A2  por año: tickets con FechaRegistro, filas de vw_TicketsMesBase y suma de
         [Total general] de vw_TBMesCAT. Si las tres coinciden, Aplica no deja fuera a
         ningun ticket hoy (el sitio suma vw_TBMesCAT sobre todos los Aplica).
     A3  reparto de Aplica por año y Caducada.
   Solo SELECT. Nada se crea ni se escribe. ~1-2 min (vw_TBMesCAT recorre todo).

   Correr con sqlcmd para que los textos no se corten:
     sqlcmd -S AZVMBDCENTRALQA -d Tickets_Proactivanet -E -I -s "|" -y 0 -f 65001 -i qa_aplica_caducada.sql -o qa_aplica_caducada_salida.txt
   ===================================================================================== */
SET NOCOUNT ON;

SELECT Paso = 'A0 entorno', Servidor = @@SERVERNAME, Base = DB_NAME(), Hora = SYSDATETIME();

SELECT Paso = 'A1 definicion', Objeto = o.name, o.type_desc, o.modify_date,
       EsDeterminista = OBJECTPROPERTY(o.object_id, 'IsDeterministic'),
       Texto = OBJECT_DEFINITION(o.object_id)
FROM sys.objects AS o
WHERE o.object_id IN (OBJECT_ID(N'dbo.fn_TicketAplica'), OBJECT_ID(N'dbo.vw_TicketsMesBase'), OBJECT_ID(N'dbo.vw_TBMesCAT'))
ORDER BY o.name;

SELECT Paso = 'A1 dependencias de fn_TicketAplica', d.referenced_schema_name, d.referenced_entity_name, d.referenced_minor_name
FROM sys.dm_sql_referenced_entities(N'dbo.fn_TicketAplica', N'OBJECT') AS d;

SELECT Paso = 'A2 por año', a.Anio, a.TicketsConFecha, b.FilasMesBase, c.TotalMesCAT,
       Coinciden = CASE WHEN a.TicketsConFecha = b.FilasMesBase AND b.FilasMesBase = c.TotalMesCAT THEN 'SI' ELSE 'NO' END
FROM (SELECT Anio = YEAR(FechaRegistro), TicketsConFecha = COUNT_BIG(*) FROM dbo.vw_Tickets
      WHERE FechaRegistro IS NOT NULL GROUP BY YEAR(FechaRegistro)) AS a
FULL JOIN (SELECT Anio, FilasMesBase = COUNT_BIG(*) FROM dbo.vw_TicketsMesBase GROUP BY Anio) AS b ON b.Anio = a.Anio
FULL JOIN (SELECT Anio, TotalMesCAT = SUM(CONVERT(BIGINT, [Total general])) FROM dbo.vw_TBMesCAT GROUP BY Anio) AS c ON c.Anio = COALESCE(a.Anio, b.Anio)
ORDER BY COALESCE(a.Anio, b.Anio, c.Anio);

SELECT Paso = 'A3 Aplica por año y Caducada', b.Anio, b.Aplica, t.Caducada, Tickets = COUNT_BIG(*)
FROM dbo.vw_TicketsMesBase AS b
JOIN dbo.Tickets AS t ON t.CodigoTicket = b.CodigoTicket
GROUP BY b.Anio, b.Aplica, t.Caducada
ORDER BY b.Anio, b.Aplica, t.Caducada;
