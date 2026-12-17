/* =========================================================================
   sql/86_incidentes_causa_ehub.sql - Ehub y AGLSEHUBDB tambien llevan "Causa
   de Modo Autonomo" (sql/76).       ROLLBACK: 86_incidentes_causa_ehub_rollback.sql

   ESTADO: PROPUESTA (usuario, 2026-12-17). NO APLICADA EN QA. OPCIONAL: sin
   ella el sitio sigue con las tres aplicaciones de sql/76 y estas dos no cambian.
   Solo LocalDB: tools/tests/IncidentesGestionSqlLocalDbSmoke.cs (seccion Y).

   REGLA: la aplicacion es "Ehub" o "AGLSEHUBDB" (usuario, 2026-12-17), sin
     distinguir mayusculas ni acentos. Son los valores reales en QA. Las demas
     que contienen "ehub" (Job eHub, Jobs de eHub, Procesos eHub, servidor
     corpehubdbcons) son otras aplicaciones y no cambian.

   EFECTO EN EL EXCEL: al cambiar la Categoria de un registro de estas dos, debe ser
     una causa activa de crit.Causa; las ya guardadas se quedan. Al
     2026-12-17 ninguna de las 44 causas es propia de Ehub.

   QUE CAMBIA (una transaccion; sin tablas, columnas, datos ni permisos)
     ALTER inc.tvf_AplicacionModoAutonomo: la regla. Es la unica definicion: la
       usan usp_Incidente_Crear, usp_Incidente_Editar y usp_Historico_Editar,
       que no se tocan (validacion 51664 e historial son los de sql/76).
     ALTER inc.usp_CausasModoAutonomo: segundo resultado (Ehub), con el que el
       sitio decide si ofrece el campo en las dos. El sitio que no lo lee sigue igual.

   REQUISITOS: sql/76 (huella de los dos objetos); sin ella se niega.
   ORDEN DE DESPLIEGUE: el sitio y 86 van en cualquier orden. Con el sitio
     nuevo ya puesto, aparecen al recargar la pagina.
   Rollback: 86R solo mientras ningun incidente de las dos tenga causa.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'86';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'86'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 86 SIN APROBAR: declara aprobar_migracion = 86 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
-- Huella = SHA2_256 del texto desde "FUNCTION/PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_AplicacionModoAutonomo', N'FUNCTION inc.tvf_AplicacionModoAutonomo', 0x81D17A4FDD38A97D8BDB398138B5C0955847871419844801ACA688504B0C529D),
    (N'inc.usp_CausasModoAutonomo', N'PROCEDURE inc.usp_CausasModoAutonomo', 0xECD3D97742DA5CA2D09FF4EA33DB208409277365D62655B37A2DFFC8519F6FEC);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
IF @distintas > 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 86: %d de los 2 objetos no estan como los deja sql/76 (falta 76, o 86 ya esta aplicada). No se toca nada.', 16, 1, @distintas);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 86: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER FUNCTION inc.tvf_AplicacionModoAutonomo (@Aplicacion nvarchar(4000))
RETURNS TABLE
AS
RETURN
    SELECT Aplica = CONVERT(bit, CASE WHEN @Aplicacion COLLATE Latin1_General_CI_AI LIKE N'%autonom%'
                                        OR @Aplicacion COLLATE Latin1_General_CI_AI LIKE N'%aislad%'
                                        OR @Aplicacion COLLATE Latin1_General_CI_AI LIKE N'%servidor tda%'
                                        -- sql/86: el nombre completo; Jobs de eHub o corpehubdbcons son otras aplicaciones.
                                        OR LTRIM(RTRIM(@Aplicacion)) COLLATE Latin1_General_CI_AI IN (N'ehub', N'aglsehubdb') THEN 1 ELSE 0 END);
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 86: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER PROCEDURE inc.usp_CausasModoAutonomo
    @Actor nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(UPPER(LTRIM(RTRIM(@Actor)))) WHERE Rol IN ('RESPONDEDOR', 'SUPERVISOR', 'COORDINADOR', 'ADMIN'))
        THROW 51601, N'Tu rol no permite registrar ni editar incidentes.', 1;
    SELECT Categoria FROM crit.Causa WHERE Activo = 1 ORDER BY Orden, Categoria;
    -- sql/86: el sitio ofrece la causa en Ehub y AGLSEHUBDB solo si la base la acepta.
    SELECT Ehub = Aplica FROM inc.tvf_AplicacionModoAutonomo(N'Ehub');
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 86: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_AplicacionModoAutonomo', N'FUNCTION inc.tvf_AplicacionModoAutonomo', 0xB5FA578A3FD789AFE9DFF37364E4D2BAF16A12DDB1D4E73F940A13897BF99ECB),
    (N'inc.usp_CausasModoAutonomo', N'PROCEDURE inc.usp_CausasModoAutonomo', 0x9AAC8A790EB913F84E3CB9E6A84F80FCB357B231D3B46E4E999D5EFE1B565FF7);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
IF @distintas = 0
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    PRINT N'Migracion 86 APLICADA.';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 86: %d de los 2 objetos no quedaron como se esperaba; ROLLBACK de todo.', 16, 1, @distintas);
END;
GO
SET NOEXEC OFF;
GO
