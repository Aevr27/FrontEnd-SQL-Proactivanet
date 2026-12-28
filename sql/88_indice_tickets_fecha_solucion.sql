/* =========================================================================
   sql/88_indice_tickets_fecha_solucion.sql - indice de dbo.Tickets por
   FechaFirmaSolucion.   ROLLBACK: 88_indice_tickets_fecha_solucion_rollback.sql

   ESTADO: APLICADA EN QA el 2026-12-28 (usuario).

   POR QUE: usp_TicketEscalamiento_QA (Reasignaciones) filtra por la fecha de
     solucion y ningun indice empezaba por ella. Antes, con 15 dias:
     1,914,860 lecturas logicas en Tickets y 4.3 s.
     En el navegador, 15 dias pasaron de unos 4 s a 2.56 s (30 dias: 3.05 s).
     Las lecturas de despues no se midieron.

   Crearlo detiene las escrituras en Tickets mientras dura: fuera de horario y
   no durante la carga. Repetirlo no hace nada si ya existe.
   ========================================================================= */
SET LOCK_TIMEOUT 10000;   -- tabla ocupada: error 1222 en vez de bloquear a otros

IF NOT EXISTS (SELECT 1 FROM sys.indexes
               WHERE object_id = OBJECT_ID(N'dbo.Tickets')
                 AND name = N'IX_Tickets_FechaFirmaSolucion')
    CREATE NONCLUSTERED INDEX IX_Tickets_FechaFirmaSolucion
        ON dbo.Tickets (FechaFirmaSolucion);
