/* =========================================================================
   sql/30_interruptor_iniciativas_rollback.sql - deshace sql/30.

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN LA VM.

   USO ACTUAL: retirar adm.Interruptor. Desde 2026-10-28 el interruptor no
   decide nada (Nueva solicitud = ADM, MOD y PO/SO vigentes) y el sitio ya
   no tiene codigo que lo lea (App_Code/AccesoIniciativas.cs). Quitar la
   tabla no cambia el acceso de nadie.

   QUE HACE (una transaccion)
     Quita adm.Interruptor (el DENY se va con ella). No toca nada mas. Se
     niega si algun objeto de la base la referencia. Antes de quitarla
     devuelve su contenido como respaldo.

   PERDIDA DE DATOS
     Solo el valor del interruptor y quien lo cambio por ultima vez (sale en
     la primera tabla de resultados). Para volver: sql/30 (la recrea APAGADA).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'30';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'30'
BEGIN
    RAISERROR (N'Rollback 30 SIN APROBAR: declara aprobar_migracion = 30 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
-- Sin contar sus propias restricciones (el CHECK de Clave la referencia).
DECLARE @refs int = (SELECT COUNT(DISTINCT d.referencing_id) FROM sys.sql_expression_dependencies AS d
                     JOIN sys.objects AS o ON o.object_id = d.referencing_id
                     WHERE (d.referenced_id = OBJECT_ID(N'adm.Interruptor', N'U')
                            OR (d.referenced_schema_name = N'adm' AND d.referenced_entity_name = N'Interruptor'))
                       AND ISNULL(o.parent_object_id, 0) <> ISNULL(OBJECT_ID(N'adm.Interruptor', N'U'), -1));
IF OBJECT_ID(N'adm.Interruptor', N'U') IS NULL OR @refs > 0
BEGIN
    ROLLBACK;
    IF @refs > 0
        RAISERROR (N'Rollback 30: %d objetos de la base referencian adm.Interruptor. No se toca nada.', 16, 1, @refs);
    ELSE
        RAISERROR (N'Rollback 30: adm.Interruptor no existe (no aplicada). No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Rollback 30: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
SELECT Respaldo = N'adm.Interruptor', * FROM adm.Interruptor WITH (TABLOCKX, HOLDLOCK);
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Rollback 30: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
DROP TABLE adm.Interruptor;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Rollback 30: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF OBJECT_ID(N'adm.Interruptor', N'U') IS NULL
BEGIN
    COMMIT;
    SELECT Rollback30 = N'30', Resultado = 'DESHECHA';
END
ELSE
BEGIN
    ROLLBACK;
    RAISERROR (N'Rollback 30: no quedo limpio; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
