/* =========================================================================
   sql/58_incidentes_historico_indicadores_rollback.sql - quita
   inc.usp_Historico_Indicadores (sql/58). Sin datos que perder.

   Se niega si el procedimiento no esta o no es el que deja sql/58 (huella
   SHA2_256 del texto desde "PROCEDURE nombre", sin espacios). El sitio sigue
   funcionando: los KPIs vuelven a contar solo los capturados y lo avisa.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'58R';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'58R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 58 SIN APROBAR: declara aprobar_migracion = 58R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @def nvarchar(max) = CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Historico_Indicadores')));
DECLARE @igual int = CASE WHEN ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(@def,
                              NULLIF(CHARINDEX(N'PROCEDURE inc.usp_Historico_Indicadores', @def), 0), 2147483647),
                              NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x)
                          = 0xED9F37BDD48E6F202E9952836211F743FDA134C30A557478173E847A6E14071C THEN 1 ELSE 0 END;
IF @igual = 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 58: inc.usp_Historico_Indicadores no esta o no es el de sql/58. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
DROP PROCEDURE inc.usp_Historico_Indicadores;
IF OBJECT_ID(N'inc.usp_Historico_Indicadores') IS NULL
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'58R', Resultado = 'APLICADO';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 58: el procedimiento sigue ahi; ROLLBACK.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
