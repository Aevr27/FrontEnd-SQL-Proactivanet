/* =========================================================================
   sql/88_indice_tickets_fecha_solucion_rollback.sql - quita el indice de
   sql/88. No toca datos; Reasignaciones vuelve a los tiempos de antes.

   ESTADO: NO EJECUTADA.
   ========================================================================= */
SET LOCK_TIMEOUT 10000;

IF EXISTS (SELECT 1 FROM sys.indexes
           WHERE object_id = OBJECT_ID(N'dbo.Tickets')
             AND name = N'IX_Tickets_FechaFirmaSolucion')
    DROP INDEX IX_Tickets_FechaFirmaSolucion ON dbo.Tickets;
