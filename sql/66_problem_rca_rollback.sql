/* =========================================================================
   sql/66_problem_rca_rollback.sql - deshace sql/66_problem_rca.sql:
   quita adm.usp_Problem_GuardarRca y la columna dbo.Problem.RCA_Explicacion.

   ESTADO: PROPUESTA PARA REVISION. Solo se corrio en LocalDB desechable
   (tools/tests/ProblemRcaSqlLocalDbSmoke.cs).

   QUE NO DESHACE (a proposito)
     - dbo.Problem.RCA: la columna ya existia antes de 66. Los Si / No que se
       guardaron desde el sitio se QUEDAN (no hay foto de lo que habia).
     - adm.IniciativaProtegida: las filas y sellos que dejo GuardarRca se
       quedan (nadie borra filas de esa tabla, sql/18).

   SE NIEGA (no toca nada) si
     - hay algun motivo guardado (RCA_Explicacion no NULL): se perderia.
       Para tirarlos a proposito, en la MISMA sesion:
           EXEC sys.sp_set_session_context N'rollback66_tirar_motivos', N'1';
     - algun otro objeto depende de la columna o del procedimiento
       (sys.sql_expression_dependencies): se deshace primero ese.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'66R';
     y el script completo (sqlcmd -b -I, o SSMS con el script entero).
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'66R'
BEGIN
    RAISERROR (N'Rollback 66 SIN APROBAR: declara aprobar_migracion = 66R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @col bit = CASE WHEN COL_LENGTH(N'dbo.Problem', N'RCA_Explicacion') IS NULL THEN 0 ELSE 1 END;
DECLARE @proc bit = CASE WHEN OBJECT_ID(N'adm.usp_Problem_GuardarRca', N'P') IS NULL THEN 0 ELSE 1 END;
DECLARE @motivos int = 0;
IF @col = 1
    EXEC sys.sp_executesql N'SELECT @n = COUNT(*) FROM dbo.Problem WHERE RCA_Explicacion IS NOT NULL;',
                           N'@n int OUTPUT', @n = @motivos OUTPUT;
-- Quien lee la columna o llama al procedimiento (sin contarse a si mismo).
DECLARE @dependientes int = (SELECT COUNT(*) FROM sys.sql_expression_dependencies AS d
    WHERE d.referencing_id <> ISNULL(OBJECT_ID(N'adm.usp_Problem_GuardarRca', N'P'), 0)
      AND (d.referenced_id = OBJECT_ID(N'adm.usp_Problem_GuardarRca', N'P')
           OR (d.referenced_id = OBJECT_ID(N'dbo.Problem', N'U') AND d.referenced_minor_id =
               ISNULL(COLUMNPROPERTY(OBJECT_ID(N'dbo.Problem', N'U'), N'RCA_Explicacion', 'ColumnId'), -1))));
DECLARE @tirar bit = CASE WHEN ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'rollback66_tirar_motivos')), N'') = N'1' THEN 1 ELSE 0 END;
IF (@col = 0 AND @proc = 0) OR @dependientes > 0 OR (@motivos > 0 AND @tirar = 0)
BEGIN
    ROLLBACK;
    IF @col = 0 AND @proc = 0
        RAISERROR (N'Rollback 66: no hay nada de sql/66 (ni la columna ni el procedimiento). No se toca nada.', 16, 1);
    ELSE IF @dependientes > 0
        RAISERROR (N'Rollback 66: %d objeto(s) dependen de RCA_Explicacion o de adm.usp_Problem_GuardarRca. Deshaz esos primero. No se toca nada.', 16, 1, @dependientes);
    ELSE
        RAISERROR (N'Rollback 66: %d Problem(s) tienen un motivo de RCA guardado y se perderia. Declara rollback66_tirar_motivos = 1 para tirarlos a proposito. No se toca nada.', 16, 1, @motivos);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Rollback 66: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF OBJECT_ID('tempdb..#antes66r') IS NOT NULL DROP TABLE #antes66r;
SELECT Filas = COUNT_BIG(*), Huella = CHECKSUM_AGG(BINARY_CHECKSUM(Codigo, RCA, Estado))
INTO #antes66r FROM dbo.Problem;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Rollback 66: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF OBJECT_ID(N'adm.usp_Problem_GuardarRca', N'P') IS NOT NULL DROP PROCEDURE adm.usp_Problem_GuardarRca;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Rollback 66: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF COL_LENGTH(N'dbo.Problem', N'RCA_Explicacion') IS NOT NULL ALTER TABLE dbo.Problem DROP COLUMN RCA_Explicacion;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Rollback 66: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF OBJECT_ID(N'adm.usp_Problem_GuardarRca', N'P') IS NULL
   AND COL_LENGTH(N'dbo.Problem', N'RCA_Explicacion') IS NULL
   AND EXISTS (SELECT 1 FROM #antes66r AS a
               WHERE a.Filas = (SELECT COUNT_BIG(*) FROM dbo.Problem)
                 AND ISNULL(a.Huella, 0) = ISNULL((SELECT CHECKSUM_AGG(BINARY_CHECKSUM(Codigo, RCA, Estado)) FROM dbo.Problem), 0))
BEGIN
    COMMIT;
    SELECT Script = N'66 rollback', Resultado = 'DESHECHA';
END
ELSE
BEGIN
    ROLLBACK;
    RAISERROR (N'Rollback 66: no quedo como se esperaba; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
