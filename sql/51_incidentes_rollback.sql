/* =========================================================================
   sql/51_incidentes_rollback.sql - deshace sql/51 (y con ello sql/51 permisos).

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.

   QUE HACE (una transaccion)
     Quita los once procedimientos, la funcion, las nueve tablas, los dos
     tipos y el esquema inc. Los DENY y el GRANT EXECUTE sobre el esquema
     (51 permisos) se van con ellos. Solo procede si el esquema tiene
     EXACTAMENTE las piezas de sql/51: si alguien agrego otro objeto en inc,
     se niega y no toca nada. No toca dbo ni adm. Sin el esquema el modulo
     responde error (falla cerrado); apagar IncidentesHabilitado antes.

   APROBACION PROPIA (51R, no 51): ver sql/49_glpi_usuarios_rollback.sql.

   PERDIDA DE DATOS
     Incidentes, roles y sus bitacoras no se reconstruyen. Si hay incidentes
     o cuentas con rol se niega, salvo con la bandera
       EXEC sys.sp_set_session_context N'rollback_51_perder_incidentes', N'SI:<n>';
     con <n> = incidentes + cuentas con rol que se borrarian (el error lo
     dice). Respaldo previo recomendado: SELECT * de las nueve tablas inc.*.

   AL TERMINAR, BIEN O MAL, se borran aprobar_migracion y la bandera de la
   sesion (antes de cada RAISERROR, para que el error visible sea el original).

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'51R';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'51R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback_51_perder_incidentes', NULL;
    RAISERROR (N'Rollback 51 SIN APROBAR: declara aprobar_migracion = 51R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
-- COLLATE en las comparaciones: el catalogo y la tabla variable (intercalacion
-- de la base) pueden tener intercalaciones distintas.
DECLARE @esperados TABLE (Nombre sysname NOT NULL PRIMARY KEY, Tipo char(2) NOT NULL);
INSERT @esperados (Nombre, Tipo) VALUES
    (N'CatSeveridad', 'U'), (N'CatCategoria', 'U'), (N'UsuarioRol', 'U'), (N'UsuarioRolEvento', 'U'),
    (N'Incidente', 'U'), (N'IncidenteAfectado', 'U'), (N'IncidenteParticipante', 'U'), (N'IncidenteEvento', 'U'),
    (N'Notificacion', 'U'), (N'tvf_Acceso', 'IF'),
    (N'usp_Acceso_Rol', 'P'), (N'usp_Catalogos', 'P'), (N'usp_UsuarioRol_Listar', 'P'), (N'usp_UsuarioRol_Alta', 'P'),
    (N'usp_UsuarioRol_Cambiar', 'P'), (N'usp_UsuarioRol_Inicializar', 'P'), (N'usp_Incidente_Listar', 'P'),
    (N'usp_Incidente_Detalle', 'P'), (N'usp_Incidente_Crear', 'P'), (N'usp_Incidente_Actualizar', 'P'),
    (N'usp_Incidente_Asignar', 'P');
-- Objetos "de primer nivel" del esquema (PK, CHECK, DEFAULT... cuelgan de su
-- tabla). Cada tipo tabla deja ademas un objeto 'TT' con nombre generado: se
-- cuenta por sys.types, no aqui.
DECLARE @hay int = (SELECT COUNT(*) FROM sys.objects AS o JOIN @esperados AS e ON e.Nombre = o.name COLLATE DATABASE_DEFAULT AND e.Tipo = o.type COLLATE DATABASE_DEFAULT
                    WHERE o.schema_id = SCHEMA_ID(N'inc'));
DECLARE @ajenos int = (SELECT COUNT(*) FROM sys.objects AS o
                       WHERE o.schema_id = SCHEMA_ID(N'inc') AND o.parent_object_id = 0 AND o.type <> 'TT'
                         AND NOT EXISTS (SELECT 1 FROM @esperados AS e WHERE e.Nombre = o.name COLLATE DATABASE_DEFAULT AND e.Tipo = o.type COLLATE DATABASE_DEFAULT))
                    + (SELECT COUNT(*) FROM sys.types AS t WHERE t.schema_id = SCHEMA_ID(N'inc') AND t.is_user_defined = 1
                         AND t.name NOT IN (N'AfectadoTipo', N'ClaveTipo'));
DECLARE @tipos int = (SELECT COUNT(*) FROM sys.types WHERE schema_id = SCHEMA_ID(N'inc') AND name IN (N'AfectadoTipo', N'ClaveTipo'));
DECLARE @datos int = 0;
IF @hay = 21
    EXEC sys.sp_executesql N'SELECT @n = (SELECT COUNT(*) FROM inc.Incidente WITH (UPDLOCK, HOLDLOCK))
                                       + (SELECT COUNT(*) FROM inc.UsuarioRol WITH (UPDLOCK, HOLDLOCK))',
                           N'@n int OUTPUT', @n = @datos OUTPUT;
-- Comparacion binaria y de longitud: '=' ignora espacios finales y la
-- intercalacion CI aceptaria 'si:3'; ninguna variante debe valer.
DECLARE @bandera nvarchar(40) = CONVERT(nvarchar(40), SESSION_CONTEXT(N'rollback_51_perder_incidentes'));
DECLARE @esperada nvarchar(40) = N'SI:' + CONVERT(nvarchar(12), @datos);
DECLARE @perder bit = CASE WHEN @bandera COLLATE Latin1_General_BIN2 = @esperada COLLATE Latin1_General_BIN2
                            AND DATALENGTH(@bandera) = DATALENGTH(@esperada) THEN 1 ELSE 0 END;
IF @hay <> 21 OR @tipos <> 2 OR @ajenos > 0 OR (@datos > 0 AND @perder = 0)
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback_51_perder_incidentes', NULL;
    IF @hay <> 21 OR @tipos <> 2
        RAISERROR (N'Rollback 51: hay %d de 21 objetos y %d de 2 tipos de sql/51 (no aplicada o a medias). No se toca nada.', 16, 1, @hay, @tipos);
    ELSE IF @ajenos > 0
        RAISERROR (N'Rollback 51: el esquema inc tiene %d objetos que no son de sql/51. No se toca nada.', 16, 1, @ajenos);
    ELSE
        RAISERROR (N'Rollback 51: hay %d incidentes y cuentas con rol. Se perderian: respaldalos y declara rollback_51_perder_incidentes = SI:%d (y aprobar_migracion = 51R otra vez). No se toca nada.', 16, 1, @datos, @datos);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback_51_perder_incidentes', NULL;
    RAISERROR (N'Rollback 51: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
DROP PROCEDURE inc.usp_Incidente_Asignar;
DROP PROCEDURE inc.usp_Incidente_Actualizar;
DROP PROCEDURE inc.usp_Incidente_Crear;
DROP PROCEDURE inc.usp_Incidente_Detalle;
DROP PROCEDURE inc.usp_Incidente_Listar;
DROP PROCEDURE inc.usp_UsuarioRol_Inicializar;
DROP PROCEDURE inc.usp_UsuarioRol_Cambiar;
DROP PROCEDURE inc.usp_UsuarioRol_Alta;
DROP PROCEDURE inc.usp_UsuarioRol_Listar;
DROP PROCEDURE inc.usp_Catalogos;
DROP PROCEDURE inc.usp_Acceso_Rol;
DROP FUNCTION inc.tvf_Acceso;
DROP TABLE inc.Notificacion;
DROP TABLE inc.IncidenteEvento;
DROP TABLE inc.IncidenteParticipante;
DROP TABLE inc.IncidenteAfectado;
DROP TABLE inc.Incidente;
DROP TABLE inc.UsuarioRolEvento;
DROP TABLE inc.UsuarioRol;
DROP TABLE inc.CatCategoria;
DROP TABLE inc.CatSeveridad;
DROP TYPE inc.AfectadoTipo;
DROP TYPE inc.ClaveTipo;
EXEC (N'DROP SCHEMA inc');
GO
-- Si un DROP fallo (p. ej. un objeto ajeno depende de las tablas), XACT_ABORT
-- ya deshizo todo y el error original ya se reporto; aqui solo se limpia.
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback_51_perder_incidentes', NULL;
    RAISERROR (N'Rollback 51: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF SCHEMA_ID(N'inc') IS NULL
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback_51_perder_incidentes', NULL;
    SELECT Rollback51 = N'51', Resultado = 'DESHECHA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback_51_perder_incidentes', NULL;
    RAISERROR (N'Rollback 51: no quedo limpio; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
-- Red de seguridad: este lote corre aunque un lote anterior haya activado
-- NOEXEC o fallado (SSMS sigue con el siguiente lote).
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
EXEC sys.sp_set_session_context N'rollback_51_perder_incidentes', NULL;
GO
