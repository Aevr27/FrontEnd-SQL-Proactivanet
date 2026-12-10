/* =========================================================================
   sql/67_productividad_rollback.sql - deshace sql/67: quita el esquema prod
   y el modulo PRODUCTIVIDAD del modelo central.

   ORDEN: si sql/68 esta aplicada, primero 68R (aqui se niega).

   DATOS: prod guarda lo que no existe en otro lado (padron, turnos,
   actividades, periodos cerrados). Si hay filas capturadas o asignaciones
   de roles del modulo, se niega salvo confirmacion explicita:
       EXEC sys.sp_set_session_context N'rollback67_datos', N'DESCARTAR';
   La bitacora central (adm.UsuarioModuloRolEvento) se conserva: guarda
   codigos, no llaves.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'67R';
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'67R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 67 SIN APROBAR: declara aprobar_migracion = 67R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @motivo nvarchar(300) =
    CASE WHEN SCHEMA_ID(N'prod') IS NULL THEN N'no existe el esquema prod (67 no aplicada)'
         WHEN OBJECT_ID(N'prod.usp_Kpi_Calcular', N'P') IS NOT NULL OR OBJECT_ID(N'prod.vw_Fuente_TicketResuelto', N'V') IS NOT NULL
         THEN N'sql/68 esta aplicada: corre primero 68R'
         WHEN ISNULL(CONVERT(nvarchar(20), SESSION_CONTEXT(N'rollback67_datos')), N'') <> N'DESCARTAR'
              AND (   EXISTS (SELECT 1 FROM prod.Persona) OR EXISTS (SELECT 1 FROM prod.Actividad)
                   OR EXISTS (SELECT 1 FROM prod.Turno) OR EXISTS (SELECT 1 FROM prod.Ausencia)
                   OR EXISTS (SELECT 1 FROM prod.CalculoCorrida)
                   OR EXISTS (SELECT 1 FROM adm.UsuarioModuloRol AS u JOIN adm.RolModulo AS r ON r.IdRolModulo = u.IdRolModulo
                              JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo WHERE m.Codigo = 'PRODUCTIVIDAD'))
         THEN N'hay datos capturados o asignaciones de roles: confirma rollback67_datos = DESCARTAR'
    END;
IF @motivo IS NOT NULL
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 67: %s. No se toca nada.', 16, 1, @motivo);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') IS NOT NULL
BEGIN
    REVOKE EXECUTE ON SCHEMA::prod FROM [PROACTIVANETAD];
    REVOKE SELECT, INSERT, UPDATE, DELETE ON SCHEMA::prod FROM [PROACTIVANETAD];
END;
-- Los triggers impiden borrar: se quitan antes que las tablas.
DROP TRIGGER prod.tr_Actividad_SoloAnular;
DROP TRIGGER prod.tr_Evento_SoloAgregar;
DROP TRIGGER prod.tr_Configuracion_SoloAgregar;
DROP TRIGGER prod.tr_EstandarMinutos_SoloCerrar;
DROP TRIGGER prod.tr_Resultado_SoloAgregar;
DROP PROCEDURE prod.usp_Auditoria_Registrar, prod.usp_Auditoria_Generar, prod.usp_Actividad_Anular, prod.usp_Actividad_Crear,
               prod.usp_Disponibilidad_Listar, prod.usp_Ausencia_Anular, prod.usp_Ausencia_Agregar, prod.usp_Turno_Guardar,
               prod.usp_Parametro_Listar, prod.usp_Parametro_Definir, prod.usp_Estandar_Listar, prod.usp_Estandar_Definir,
               prod.usp_Padron_Listar, prod.usp_Equipo_Definir, prod.usp_PersonaRol_Definir, prod.usp_Alias_Cerrar,
               prod.usp_Alias_Agregar, prod.usp_Persona_Guardar, prod.usp_Sesion;
DROP FUNCTION prod.tvf_PuedeCapturarDe, prod.tvf_Estandar, prod.tvf_Parametro, prod.tvf_Visible, prod.tvf_Acceso;
DROP TABLE prod.ResultadoEstandar, prod.ResultadoKpi, prod.CalculoCorrida, prod.CatKpi, prod.Evento,
           prod.ActividadAuditoria, prod.Actividad, prod.CatResultado, prod.CatActividad,
           prod.Ausencia, prod.Turno, prod.EstandarMinutos, prod.Parametro,
           prod.PersonaEquipo, prod.PersonaRol, prod.PersonaAlias, prod.Persona;
DROP SCHEMA prod;
DELETE u FROM adm.UsuarioModuloRol AS u JOIN adm.RolModulo AS r ON r.IdRolModulo = u.IdRolModulo
         JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo WHERE m.Codigo = 'PRODUCTIVIDAD';
DELETE r FROM adm.RolModulo AS r JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo WHERE m.Codigo = 'PRODUCTIVIDAD';
DELETE FROM adm.Modulo WHERE Codigo = 'PRODUCTIVIDAD';
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Rollback 67: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
IF SCHEMA_ID(N'prod') IS NULL AND NOT EXISTS (SELECT 1 FROM adm.Modulo WHERE Codigo = 'PRODUCTIVIDAD')
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback67_datos', NULL;
    SELECT Migracion = N'67R', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Rollback 67: no quedo como se esperaba; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
