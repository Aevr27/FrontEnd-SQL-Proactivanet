/* =========================================================================
   sql/52_incidentes_historico_rollback.sql - deshace sql/52.

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.

   QUE HACE (una transaccion)
     Quita inc.usp_Historico_Listar e inc.usp_Historico_Detalle. Nada mas:
     sql/52 no creo tablas ni datos, asi que no se pierde nada. No toca crit,
     dbo, adm ni el resto de inc. Despues, la seccion del historico responde
     error (falla cerrado) hasta quitarla del sitio.

     Se niega si falta alguno de los dos (no aplicada o a medias): no adivina.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'52R';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'52R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 52 SIN APROBAR: declara aprobar_migracion = 52R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @hay int = (SELECT COUNT(*) FROM sys.procedures
                    WHERE object_id IN (OBJECT_ID(N'inc.usp_Historico_Listar'), OBJECT_ID(N'inc.usp_Historico_Detalle')));
IF @hay <> 2
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 52: hay %d de 2 procedimientos de sql/52 (no aplicada o a medias). No se toca nada.', 16, 1, @hay);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 52: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
DROP PROCEDURE inc.usp_Historico_Detalle;
DROP PROCEDURE inc.usp_Historico_Listar;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 52: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF OBJECT_ID(N'inc.usp_Historico_Listar') IS NULL AND OBJECT_ID(N'inc.usp_Historico_Detalle') IS NULL
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Rollback52 = N'52', Resultado = 'DESHECHA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 52: no quedo limpio; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
-- Red de seguridad: corre aunque un lote anterior haya activado NOEXEC.
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
GO
