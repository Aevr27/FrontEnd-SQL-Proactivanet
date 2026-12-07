/* =========================================================================
   sql/56_incidentes_quitar_roles_viejos.sql - quita los roles de Incidentes
   de sql/51, que sql/54 dejo congelados.
                         ROLLBACK: 56_incidentes_quitar_roles_viejos_rollback.sql

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.

   REQUISITOS
     - sql/54 aplicada tal cual (las 6 huellas de sus definiciones).
     - Toda la bitacora de inc.UsuarioRolEvento ya copiada al modelo
       central (adm.UsuarioModuloRolEvento, Origen inc.UsuarioRolEvento#<id>).
     - Ningun otro objeto de la base referencia lo que se quita.
     - Recomendado: el sitio de incident-management desplegado y probado
       contra el modelo central. Despues de esta, 54R ya no sirve: el
       plan B es 56R y luego 54R.

   QUE HACE (una transaccion)
     1. Devuelve el contenido de inc.UsuarioRol e inc.UsuarioRolEvento como
        respaldo (dos tablas de resultados): guardalas.
     2. inc.usp_Incidente_Detalle: el nombre del participante sale solo del
        directorio (dbo.UsuariosAdmin.NombreSolicitante); ya no cae al
        inc.UsuarioRol. Sin nombre en el directorio, la pagina muestra la
        cuenta.
     3. Quita inc.usp_UsuarioRol_Listar/_Alta/_Cambiar/_Inicializar (todos
        responden 51640 desde 54), inc.UsuarioRolEvento e inc.UsuarioRol. Sus
        DENY se van con ellos (38 -> 29 en inc).

   DESPUES DE 56
     - inc tiene 6 objetos menos (15 si solo estaba sql/51; 17 con sql/52):
       sql/51P ya no se vuelve a correr (cuenta 21) y sql/52 acepta 21 o 15.
     - Orden de rollback: 56R -> 54R -> (53R) ; 52R -> 51R.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'56';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'56'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 56 SIN APROBAR: declara aprobar_migracion = 56 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF OBJECT_ID(N'adm.UsuarioModuloRol', N'U') IS NULL OR OBJECT_ID(N'inc.tvf_Acceso', N'IF') IS NULL
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 56: falta sql/53 o sql/51. No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_Acceso', N'FUNCTION inc.tvf_Acceso', 0x36C601E9D705945106EFA88E57C38F0062A491AE54AE4B213BB9D90A63EA729D),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle', 0xE62A4DF415F7EF04329120FACF214D4422023D1248F8A9EE694B989FF6EE6CBD),
    (N'inc.usp_UsuarioRol_Listar', N'PROCEDURE inc.usp_UsuarioRol_Listar', 0x69B7F97108017072729963068721FEA5F6E808CCC21868354D51AD202E0617AD),
    (N'inc.usp_UsuarioRol_Alta', N'PROCEDURE inc.usp_UsuarioRol_Alta', 0x1D27B16948A9CA860F13A102E539DD8294D15786BA5C688465362C11AE0D0AD6),
    (N'inc.usp_UsuarioRol_Cambiar', N'PROCEDURE inc.usp_UsuarioRol_Cambiar', 0x5441980D34F81A015F54617EAF399C6CA4A2DA47F9BA74BA804FB17FD5C30BC3),
    (N'inc.usp_UsuarioRol_Inicializar', N'PROCEDURE inc.usp_UsuarioRol_Inicializar', 0xF1D72728BB051B9B6EC476F5A673A914384BE4BF485261B17BEA64CAB5EF0056);
-- Huella = SHA2_256 del texto desde "FUNCTION|PROCEDURE nombre", sin retornos, saltos, tabuladores ni espacios.
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                       NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                       NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @sinCopiar int = 0;
IF OBJECT_ID(N'inc.UsuarioRolEvento', N'U') IS NOT NULL
    EXEC sys.sp_executesql N'SELECT @n = COUNT(*) FROM inc.UsuarioRolEvento AS e WITH (TABLOCKX, HOLDLOCK)
        WHERE NOT EXISTS (SELECT 1 FROM adm.UsuarioModuloRolEvento AS x
                          WHERE x.Origen = N''inc.UsuarioRolEvento#'' + CONVERT(nvarchar(20), e.IdEvento))',
        N'@n int OUTPUT', @n = @sinCopiar OUTPUT;
-- Quien mas referencia lo que se quita (no cuentan los propios objetos, sus
-- restricciones ni el Detalle, que se reescribe aqui).
DECLARE @ajenos int = (SELECT COUNT(DISTINCT d.referencing_id) FROM sys.sql_expression_dependencies AS d
                       JOIN sys.objects AS o ON o.object_id = d.referencing_id
                       LEFT JOIN sys.objects AS padre ON padre.object_id = o.parent_object_id
                       WHERE d.referenced_id IN (SELECT object_id FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND name IN (N'UsuarioRol', N'UsuarioRolEvento', N'usp_UsuarioRol_Listar', N'usp_UsuarioRol_Alta', N'usp_UsuarioRol_Cambiar', N'usp_UsuarioRol_Inicializar'))
                         AND NOT (ISNULL(padre.schema_id, o.schema_id) = SCHEMA_ID(N'inc')
                                  AND ISNULL(padre.name, o.name) IN (N'UsuarioRol', N'UsuarioRolEvento', N'usp_UsuarioRol_Listar', N'usp_UsuarioRol_Alta', N'usp_UsuarioRol_Cambiar', N'usp_UsuarioRol_Inicializar', N'usp_Incidente_Detalle')));
IF @distintas > 0 OR @sinCopiar > 0 OR @ajenos > 0
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @distintas > 0
        RAISERROR (N'Migracion 56: %d de 6 definiciones de inc no son las de sql/54 (54 no aplicada, ya quitadas o cambiadas). No se toca nada.', 16, 1, @distintas);
    ELSE IF @sinCopiar > 0
        RAISERROR (N'Migracion 56: %d eventos de inc.UsuarioRolEvento no estan en la bitacora central. No se toca nada.', 16, 1, @sinCopiar);
    ELSE
        RAISERROR (N'Migracion 56: %d objetos de la base referencian los roles viejos de inc. No se toca nada.', 16, 1, @ajenos);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
-- Objetos de inc antes del cambio: QA puede tener otros (p. ej. sql/52);
-- la postcondicion exige exactamente -6 objetos y -9 DENY, no un total fijo.
IF OBJECT_ID(N'tempdb..#inc56') IS NOT NULL DROP TABLE #inc56;
SELECT n = (SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U', 'P', 'IF')),
       d = (SELECT COUNT(*) FROM sys.database_permissions AS p JOIN sys.objects AS o ON o.object_id = p.major_id
            WHERE p.grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') AND p.state = 'D' AND o.schema_id = SCHEMA_ID(N'inc'))
INTO #inc56;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. Respaldo ---------- */
SELECT Respaldo = N'inc.UsuarioRol', * FROM inc.UsuarioRol ORDER BY IdUsuarioRol;
SELECT Respaldo = N'inc.UsuarioRolEvento', * FROM inc.UsuarioRolEvento ORDER BY IdEvento;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. Detalle: nombre solo del directorio ---------- */
ALTER PROCEDURE inc.usp_Incidente_Detalle
    @Actor       nvarchar(4000),
    @IdIncidente int
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @a nvarchar(4000) = UPPER(LTRIM(RTRIM(@Actor)));
    DECLARE @rol varchar(12), @ve bit;
    SELECT @rol = Rol, @ve = VeRestringidos FROM inc.tvf_Acceso(@a);
    IF @rol IS NULL THROW 51601, N'Sin rol en el modulo de incidentes.', 1;

    DECLARE @part bit = CASE WHEN EXISTS (SELECT 1 FROM inc.IncidenteParticipante
                                          WHERE IdIncidente = @IdIncidente AND Usuario = @a AND RetiradoUtc IS NULL)
                             THEN 1 ELSE 0 END;
    DECLARE @visible bit = 0, @abierto bit = 0;
    SELECT @visible = CASE WHEN i.Restringido = 0 OR @ve = 1 OR i.CreadoPor = @a OR @part = 1 THEN 1 ELSE 0 END,
           @abierto = CASE WHEN i.Estado IN ('CERRADO', 'CANCELADO') THEN 0 ELSE 1 END
    FROM inc.Incidente AS i WHERE i.IdIncidente = @IdIncidente;

    SELECT i.IdIncidente, i.Folio, i.Titulo, i.Descripcion, i.Severidad, SeveridadNombre = s.Nombre,
           Categoria = c.Clave, CategoriaNombre = c.Nombre, c.EsSeguridad, i.Estado, i.Restringido,
           i.ImpactoNegocio, i.InicioImpactoUtc, i.Origen, i.CreadoPor, i.CreadoUtc, i.ModificadoPor, i.ModificadoUtc,
           i.ResueltoUtc, i.CerradoUtc, Version = CONVERT(binary(8), i.Version),
           PuedeEditar = CASE WHEN @abierto = 1 AND (@rol IN ('COORDINADOR', 'ADMIN') OR (@rol = 'RESPONDEDOR' AND @part = 1)) THEN 1 ELSE 0 END,
           PuedeAsignar = CASE WHEN @abierto = 1 AND @rol IN ('COORDINADOR', 'ADMIN') THEN 1 ELSE 0 END
    FROM inc.Incidente AS i
    JOIN inc.CatSeveridad AS s ON s.Codigo = i.Severidad
    JOIN inc.CatCategoria AS c ON c.IdCategoria = i.IdCategoria
    WHERE i.IdIncidente = @IdIncidente AND @visible = 1;

    SELECT x.IdAfectado, x.Tipo, x.Clave, x.Descripcion, x.Fuente, x.AgregadoPor, x.AgregadoUtc
    FROM inc.IncidenteAfectado AS x
    WHERE x.IdIncidente = @IdIncidente AND x.RetiradoUtc IS NULL AND @visible = 1
    ORDER BY x.Tipo, x.Clave, x.IdAfectado;

    SELECT p.IdParticipante, p.Usuario, Nombre = d.Nombre, p.Rol, p.AsignadoPor, p.AsignadoUtc
    FROM inc.IncidenteParticipante AS p
    OUTER APPLY (SELECT Nombre = MIN(NULLIF(LTRIM(RTRIM(u.NombreSolicitante)), N''))
                 FROM dbo.UsuariosAdmin AS u WHERE UPPER(LTRIM(RTRIM(u.Usuario))) = p.Usuario) AS d
    WHERE p.IdIncidente = @IdIncidente AND p.RetiradoUtc IS NULL AND @visible = 1
    ORDER BY CASE p.Rol WHEN 'RESPONSABLE' THEN 0 ELSE 1 END, p.AsignadoUtc;

    SELECT TOP (500) e.IdEvento, e.Evento, e.Actor, e.FechaUtc, e.Detalle
    FROM inc.IncidenteEvento AS e
    WHERE e.IdIncidente = @IdIncidente AND @visible = 1
    ORDER BY e.IdEvento DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. Fuera lo viejo ---------- */
DROP PROCEDURE inc.usp_UsuarioRol_Inicializar;
DROP PROCEDURE inc.usp_UsuarioRol_Cambiar;
DROP PROCEDURE inc.usp_UsuarioRol_Alta;
DROP PROCEDURE inc.usp_UsuarioRol_Listar;
DROP TABLE inc.UsuarioRolEvento;
DROP TABLE inc.UsuarioRol;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 56: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 4. Postcondicion ---------- */
DECLARE @pid int = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD');
DECLARE @denyInc int = (SELECT COUNT(*) FROM sys.database_permissions AS p JOIN sys.objects AS o ON o.object_id = p.major_id
                        WHERE p.grantee_principal_id = @pid AND p.state = 'D' AND o.schema_id = SCHEMA_ID(N'inc'));
DECLARE @objInc int = (SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND type IN ('U', 'P', 'IF'));
IF NOT EXISTS (SELECT 1 FROM sys.objects WHERE schema_id = SCHEMA_ID(N'inc') AND name IN (N'UsuarioRol', N'UsuarioRolEvento', N'usp_UsuarioRol_Listar', N'usp_UsuarioRol_Alta', N'usp_UsuarioRol_Cambiar', N'usp_UsuarioRol_Inicializar'))
   AND CHARINDEX(N'UsuarioRol', CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(N'inc.usp_Incidente_Detalle')))) = 0
   AND @objInc = (SELECT n FROM #inc56) - 6 AND (@pid IS NULL OR @denyInc = (SELECT d FROM #inc56) - 9)
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'56', Resultado = 'APLICADA', ObjetosInc = @objInc, DenyInc = @denyInc;
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 56: quedaron %d objetos en inc y %d DENY; ROLLBACK de todo.', 16, 1, @objInc, @denyInc);
END;
GO
SET NOEXEC OFF;
GO
IF OBJECT_ID(N'tempdb..#inc56') IS NOT NULL DROP TABLE #inc56;
GO
EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
GO
