/* =========================================================================
   sql/61_incidentes_historico_exportar_rollback.sql - quita
   inc.usp_Historico_Exportar (sql/61). Sin datos que perder.

   Se niega si el procedimiento no esta o no es el que deja sql/61 (huella).
   El sitio sigue funcionando: el boton "Descargar Excel" avisa que falta.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'61R';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'61R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 61 SIN APROBAR: declara aprobar_migracion = 61R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @def nvarchar(max) = CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Exportar')));
IF NOT (ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(@def,
                              NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Exportar', @def), 0), 2147483647),
                              NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) = 0x2CFD43E57C8C0C19443FD641BFD31EBCB83044EE13F78BC75EB9580389BE0BBE)
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 61: inc.usp_Historico_Exportar no esta o no es el de sql/61. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
DROP PROCEDURE inc.usp_Historico_Exportar;
IF OBJECT_ID(N'inc.usp_Historico_Exportar') IS NULL
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'61R', Resultado = 'APLICADO';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 61: el procedimiento sigue ahi; ROLLBACK.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
