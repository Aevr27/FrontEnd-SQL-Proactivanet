/* =========================================================================
   sql/49_glpi_usuarios_rollback.sql - deshace sql/49.

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.

   QUE HACE (una transaccion)
     Quita los cuatro procedimientos y las dos tablas de sql/49 (los DENY se
     van con ellas). Solo procede si estan las seis piezas; no toca nada que
     existiera antes ni dbo.UsuariosAdmin. Sin ellas nadie opera GLPI: el
     sitio niega (falla cerrado).

   APROBACION PROPIA (49R, no 49)
     SESSION_CONTEXT vive lo que dura la conexion (en SSMS, la ventana). Con
     el mismo valor que la migracion, abrir este script en la ventana donde
     se aplico sql/49 lo ejecutaria sin una aprobacion nueva.

   PERDIDA DE DATOS
     Las cuentas autorizadas y su bitacora son historia que no se
     reconstruye. Si hay cuentas se niega, salvo con la bandera
       EXEC sys.sp_set_session_context N'rollback_49_perder_glpi_usuarios', N'SI:<n>';
     donde <n> es EXACTAMENTE el numero de filas de adm.GlpiUsuario que se
     borrarian (el error lo dice). Un "SI" suelto no basta: la bandera tiene
     que corresponder a lo que hay ahora, no a lo que habia cuando se puso.
     Respaldo previo (recomendado):
       SELECT * FROM adm.GlpiUsuario;
       SELECT * FROM adm.GlpiUsuarioEvento;

   AL TERMINAR, BIEN O MAL, se borran aprobar_migracion y la bandera de la
   sesion: repetir el rollback exige declararlas otra vez. Se borran ANTES
   de cada RAISERROR para que el error que se ve sea el original. Con
   sqlcmd -b un error cierra la conexion y la sesion se va con ella.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'49R';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'49R'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback_49_perder_glpi_usuarios', NULL;
    RAISERROR (N'Rollback 49 SIN APROBAR: declara aprobar_migracion = 49R en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @hay int = (CASE WHEN OBJECT_ID(N'adm.GlpiUsuario', N'U') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.GlpiUsuarioEvento', N'U') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.usp_GlpiUsuario_Autorizado', N'P') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.usp_GlpiUsuario_Listar', N'P') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.usp_GlpiUsuario_Alta', N'P') IS NULL THEN 0 ELSE 1 END)
                 + (CASE WHEN OBJECT_ID(N'adm.usp_GlpiUsuario_CambiarEstado', N'P') IS NULL THEN 0 ELSE 1 END);
DECLARE @cuentas int = 0;
IF @hay = 6
    EXEC sys.sp_executesql N'SELECT @n = COUNT(*) FROM adm.GlpiUsuario WITH (UPDLOCK, HOLDLOCK)',
                           N'@n int OUTPUT', @n = @cuentas OUTPUT;
-- Comparacion binaria y de longitud: '=' ignora espacios finales y la
-- intercalacion CI aceptaria 'si:3'; ninguna variante debe valer.
DECLARE @bandera nvarchar(40) = CONVERT(nvarchar(40), SESSION_CONTEXT(N'rollback_49_perder_glpi_usuarios'));
DECLARE @esperada nvarchar(40) = N'SI:' + CONVERT(nvarchar(12), @cuentas);
DECLARE @perder bit = CASE WHEN @bandera COLLATE Latin1_General_BIN2 = @esperada COLLATE Latin1_General_BIN2
                            AND DATALENGTH(@bandera) = DATALENGTH(@esperada) THEN 1 ELSE 0 END;
IF @hay <> 6 OR (@cuentas > 0 AND @perder = 0)
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback_49_perder_glpi_usuarios', NULL;
    IF @hay <> 6
        RAISERROR (N'Rollback 49: hay %d de 6 objetos de sql/49 (no aplicada o a medias). No se toca nada.', 16, 1, @hay);
    ELSE
        RAISERROR (N'Rollback 49: hay %d cuentas GLPI y su bitacora. Se perderian: respaldalas y declara rollback_49_perder_glpi_usuarios = SI:%d (y aprobar_migracion = 49R otra vez). No se toca nada.', 16, 1, @cuentas, @cuentas);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback_49_perder_glpi_usuarios', NULL;
    RAISERROR (N'Rollback 49: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
DROP PROCEDURE adm.usp_GlpiUsuario_CambiarEstado;
DROP PROCEDURE adm.usp_GlpiUsuario_Alta;
DROP PROCEDURE adm.usp_GlpiUsuario_Listar;
DROP PROCEDURE adm.usp_GlpiUsuario_Autorizado;
DROP TABLE adm.GlpiUsuarioEvento;
DROP TABLE adm.GlpiUsuario;
GO
-- Si un DROP fallo (p. ej. un objeto ajeno depende de las tablas), XACT_ABORT
-- ya deshizo todo y el error original ya se reporto; aqui solo se limpia.
IF @@TRANCOUNT = 0
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback_49_perder_glpi_usuarios', NULL;
    RAISERROR (N'Rollback 49: transaccion cerrada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF OBJECT_ID(N'adm.GlpiUsuario', N'U') IS NULL AND OBJECT_ID(N'adm.GlpiUsuarioEvento', N'U') IS NULL
   AND OBJECT_ID(N'adm.usp_GlpiUsuario_Autorizado', N'P') IS NULL AND OBJECT_ID(N'adm.usp_GlpiUsuario_Listar', N'P') IS NULL
   AND OBJECT_ID(N'adm.usp_GlpiUsuario_Alta', N'P') IS NULL AND OBJECT_ID(N'adm.usp_GlpiUsuario_CambiarEstado', N'P') IS NULL
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback_49_perder_glpi_usuarios', NULL;
    SELECT Rollback49 = N'49', Resultado = 'DESHECHA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    EXEC sys.sp_set_session_context N'rollback_49_perder_glpi_usuarios', NULL;
    RAISERROR (N'Rollback 49: no quedo limpio; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
-- Red de seguridad: este lote corre aunque un lote anterior haya activado
-- NOEXEC o fallado (SSMS sigue con el siguiente lote).
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
EXEC sys.sp_set_session_context N'rollback_49_perder_glpi_usuarios', NULL;
GO
