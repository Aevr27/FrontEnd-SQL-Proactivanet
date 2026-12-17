/* =========================================================================
   sql/86_incidentes_causa_ehub_rollback.sql - deshace sql/86: los dos objetos
   vuelven al texto de sql/76; Ehub y AGLSEHUBDB dejan de llevar causa.

   ESTADO: PROPUESTA. NO EJECUTADA EN QA. Solo LocalDB (seccion Y de
   tools/tests/IncidentesGestionSqlLocalDbSmoke.cs).
   Se NIEGA (y no toca nada) si algun incidente de las dos tiene causa: con la
   regla de 76 se borraria en su siguiente edicion. Las categorias del Excel ya
   cambiadas se quedan como estan. El sitio no necesita cambiar.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'86R';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'86R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 86 SIN APROBAR: declara aprobar_migracion = 86R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_AplicacionModoAutonomo', N'FUNCTION inc.tvf_AplicacionModoAutonomo', 0xB5FA578A3FD789AFE9DFF37364E4D2BAF16A12DDB1D4E73F940A13897BF99ECB),
    (N'inc.usp_CausasModoAutonomo', N'PROCEDURE inc.usp_CausasModoAutonomo', 0x9AAC8A790EB913F84E3CB9E6A84F80FCB357B231D3B46E4E999D5EFE1B565FF7);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @con int = 0;
IF @distintas = 0
    SELECT @con = COUNT(*) FROM inc.Incidente
    WHERE CausaModoAutonomo IS NOT NULL AND LTRIM(RTRIM(Aplicacion)) COLLATE Latin1_General_CI_AI IN (N'ehub', N'aglsehubdb');
IF @distintas > 0 OR @con > 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @distintas > 0
        RAISERROR (N'Rollback 86: %d de los 2 objetos no estan como los deja sql/86. No se toca nada.', 16, 1, @distintas);
    ELSE
        RAISERROR (N'Rollback 86: %d incidentes de Ehub o AGLSEHUBDB tienen causa; se perderia al editarlos. No se toca nada.', 16, 1, @con);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 86: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER FUNCTION inc.tvf_AplicacionModoAutonomo (@Aplicacion nvarchar(4000))
RETURNS TABLE
AS
RETURN
    SELECT Aplica = CONVERT(bit, CASE WHEN @Aplicacion COLLATE Latin1_General_CI_AI LIKE N'%autonom%'
                                        OR @Aplicacion COLLATE Latin1_General_CI_AI LIKE N'%aislad%'
                                        OR @Aplicacion COLLATE Latin1_General_CI_AI LIKE N'%servidor tda%' THEN 1 ELSE 0 END);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 86: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER PROCEDURE inc.usp_CausasModoAutonomo
    @Actor nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(UPPER(LTRIM(RTRIM(@Actor)))) WHERE Rol IN ('RESPONDEDOR', 'SUPERVISOR', 'COORDINADOR', 'ADMIN'))
        THROW 51601, N'Tu rol no permite registrar ni editar incidentes.', 1;
    SELECT Categoria FROM crit.Causa WHERE Activo = 1 ORDER BY Orden, Categoria;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 86: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_AplicacionModoAutonomo', N'FUNCTION inc.tvf_AplicacionModoAutonomo', 0x81D17A4FDD38A97D8BDB398138B5C0955847871419844801ACA688504B0C529D),
    (N'inc.usp_CausasModoAutonomo', N'PROCEDURE inc.usp_CausasModoAutonomo', 0xECD3D97742DA5CA2D09FF4EA33DB208409277365D62655B37A2DFFC8519F6FEC);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
IF @distintas = 0
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    PRINT N'Rollback 86: DESHECHA.';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 86: %d de los 2 objetos no quedaron como se esperaba; ROLLBACK de todo.', 16, 1, @distintas);
END;
GO
SET NOEXEC OFF;
GO
