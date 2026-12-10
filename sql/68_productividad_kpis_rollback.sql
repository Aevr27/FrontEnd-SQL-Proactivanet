/* =========================================================================
   sql/68_productividad_kpis_rollback.sql - deshace sql/68: quita las vistas
   de fuentes y los procedimientos de calculo. No toca datos: los periodos
   cerrados viven en tablas de sql/67 y se quedan.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'68R';
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'68R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 68 SIN APROBAR: declara aprobar_migracion = 68R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF OBJECT_ID(N'prod.usp_Kpi_Calcular', N'P') IS NULL
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 68: sql/68 no esta aplicada. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
    REVOKE EXECUTE ON prod.usp_Kpi_Calcular FROM [PROACTIVANETAD];
DROP PROCEDURE prod.usp_Auditoria_Listar, prod.usp_Actividad_Listar, prod.usp_Periodo_Consultar, prod.usp_Periodo_Listar,
               prod.usp_Periodo_Cerrar, prod.usp_Kpi_Consultar, prod.usp_Kpi_Calcular;
DROP FUNCTION prod.tvf_ActividadValida, prod.tvf_DiasHabiles;
DROP VIEW prod.vw_Fuente_Problema, prod.vw_Fuente_IncidenteIm, prod.vw_Fuente_Incidente, prod.vw_Fuente_QA,
          prod.vw_Fuente_Llamada, prod.vw_Fuente_TicketGrupo, prod.vw_Fuente_Ticket, prod.vw_Fuente_TicketResuelto;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 68: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF OBJECT_ID(N'prod.usp_Kpi_Calcular', N'P') IS NULL AND NOT EXISTS (SELECT 1 FROM sys.views WHERE schema_id = SCHEMA_ID(N'prod'))
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'68R', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 68: no quedo como se esperaba; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
