/* =========================================================================
   sql/54_incidentes_autorizacion_central.sql - Incidentes pasa al modelo
                                   central de sql/53.
                                   ROLLBACK: 54_incidentes_autorizacion_central_rollback.sql

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI EN PRODUCCION.
   Solo se corrio en bases DESECHABLES de LocalDB
   (tools/tests/AutorizacionCentralSqlLocalDbSmoke.cs).

   ORDEN: exige 51 y 53 aplicadas. 52 da igual (no se toca ni cuenta). Se
   deshace con 54R ANTES de 53R y de 51R. 51P sigue valida: 54 no agrega ni
   quita objetos en inc (siguen 21 sin 52, 23 con 52).

   QUE HACE (una transaccion)
     1. Copia inc.UsuarioRol al modelo central: INCIDENTES.<Rol> con el mismo
        Activo, y VeRestringidos = 1 como el permiso INCIDENTES.VER_RESTRINGIDOS
        (con el mismo Activo). Cuentas que no estan en dbo.UsuariosAdmin se
        agregan al directorio con su Nombre y Acceso NULL (no les da
        Iniciativas).
     2. Copia inc.UsuarioRolEvento a adm.UsuarioModuloRolEvento. Origen =
        'inc.UsuarioRolEvento#<IdEvento>': reaplicar tras 54R no duplica.
     3. inc.tvf_Acceso lee el modelo central. Todos los procedimientos de inc
        (51 y 52) la usan, asi que ninguno cambia. Regla:
          - modulo INCIDENTES inactivo: nadie (ni el ADM global);
          - ADM global: ADMIN y ve restringidos (administracion sin
            restricciones del tablero, de todo modulo de hoy y futuro);
          - si no: su rol de nivel en INCIDENTES; si hubiera mas de uno
            (no deberia: _Asignar lo impide), el de MENOR nivel;
          - cualquier otro, incluido el ADMIN del modulo: VeRestringidos
            solo con INCIDENTES.VER_RESTRINGIDOS vigente, como en sql/51.
     4. inc.usp_Incidente_Detalle toma el nombre del participante del
        directorio (dbo.UsuariosAdmin.NombreSolicitante) y, si no hay, del
        inc.UsuarioRol congelado.
     5. Congela inc.usp_UsuarioRol_Listar/_Alta/_Cambiar/_Inicializar: THROW
        51640. inc.UsuarioRol e inc.UsuarioRolEvento quedan como estaban,
        solo lectura de hecho; se quitaran en otra migracion con su rollback
        cuando todo este probado.

   CUANTO CAMBIA EL ACCESO
     Nadie pierde. Gana Incidentes ADMIN con restringidos cada ADM global
     que hoy no es ADMIN de Incidentes: la postcondicion lo cuenta y lo
     devuelve (AdmGlobalQueGananIncidentes). sql/53 no siembra ningun ADM
     global: el conteo es 0 salvo que alguien se haya promovido antes.

   GUARDAS
     Las 6 definiciones que altera deben ser EXACTAMENTE las de sql/51 (hash
     sin retornos de carro): si alguien las cambio, no las pisa. Sin
     asignaciones centrales previas de INCIDENTES. Cuentas que caben en
     dbo.UsuariosAdmin.Usuario. Postcondicion: para cada cuenta con fila en
     inc.UsuarioRol o ADM global, inc.tvf_Acceso da lo esperado.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'54';
     y el script completo, en UNA sesion (usa #tablas entre lotes).
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'54'
BEGIN
    RAISERROR (N'Migracion 54 SIN APROBAR: declara aprobar_migracion = 54 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @obj53 int = (SELECT COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'adm')
                      AND name IN (N'Modulo', N'RolModulo', N'UsuarioRolGlobal', N'UsuarioModuloRol', N'UsuarioModuloRolEvento',
                                   N'tvf_Autorizacion_Cuenta', N'tvf_Autorizacion_Vigente', N'usp_Autorizacion_Cuenta',
                                   N'usp_Autorizacion_Catalogo', N'usp_Autorizacion_Listar', N'usp_Autorizacion_Historial',
                                   N'usp_Autorizacion_Asignar', N'usp_Autorizacion_Global', N'usp_Autorizacion_Inicializar',
                                   N'usp_Autorizacion_SincronizarAcceso'));
DECLARE @roles int = 0, @previas int = 0;
IF @obj53 = 15
    EXEC sys.sp_executesql N'
        SELECT @r = COUNT(*) FROM adm.RolModulo AS r JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
        WHERE m.Codigo = ''INCIDENTES'' AND r.Activo = 1
          AND ((r.Codigo = ''LECTOR'' AND r.Nivel = 1) OR (r.Codigo = ''RESPONDEDOR'' AND r.Nivel = 2)
            OR (r.Codigo = ''COORDINADOR'' AND r.Nivel = 3) OR (r.Codigo = ''ADMIN'' AND r.Nivel = 4 AND r.AdministraModulo = 1)
            OR (r.Codigo = ''VER_RESTRINGIDOS'' AND r.Nivel IS NULL));
        SELECT @p = COUNT(*) FROM adm.UsuarioModuloRol AS a JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
        JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo WHERE m.Codigo = ''INCIDENTES'';',
        N'@r int OUTPUT, @p int OUTPUT', @r = @roles OUTPUT, @p = @previas OUTPUT;

-- Huella de las definiciones de sql/51 que se alteran: desde "FUNCTION|PROCEDURE
-- nombre" (sin el comentario previo ni CREATE/ALTER) y sin espacios, tabuladores
-- ni saltos de linea: SSMS, sqlcmd y copiar de GitHub cambian esos, no el codigo.
DECLARE @huellas TABLE (Objeto sysname PRIMARY KEY, Cabecera nvarchar(200) NOT NULL, Huella varbinary(32) NOT NULL);
INSERT @huellas VALUES
    (N'inc.tvf_Acceso', N'FUNCTION inc.tvf_Acceso',                  0x987CC0ECEAE2C2448BBDA0E80B96CE55756947C65AA8AA6DA47DD2D93E4876C8),
    (N'inc.usp_Incidente_Detalle', N'PROCEDURE inc.usp_Incidente_Detalle',       0x91F1B64392B4BB35DE7043BE30CEFE44766B6E9A95D6BDE159490A2114D32A06),
    (N'inc.usp_UsuarioRol_Listar', N'PROCEDURE inc.usp_UsuarioRol_Listar',       0x071553E704B87052B1CD6E3BA9EE60EAFB48311A9324F3437B1935C0E47BEAF9),
    (N'inc.usp_UsuarioRol_Alta', N'PROCEDURE inc.usp_UsuarioRol_Alta',         0x14A8E7E0DFF4F4DFF61FD1A41ACEB36741F763C2EC61AC4D6DC3AA527B805BE9),
    (N'inc.usp_UsuarioRol_Cambiar', N'PROCEDURE inc.usp_UsuarioRol_Cambiar',      0xC9CF6EE8665A3FA8D071E711A44D716D712BB5D989549BAF5144AD7A969D7A53),
    (N'inc.usp_UsuarioRol_Inicializar', N'PROCEDURE inc.usp_UsuarioRol_Inicializar',  0xC8CE8B054B96090B094B5B2F18DA436BD37B8DFCCF5F6E4B2308561AD3BE5BCB);
DECLARE @distintas int = (SELECT COUNT(*) FROM @huellas AS h
                          WHERE ISNULL(HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto))),
                                     NULLIF(CHARINDEX(h.Cabecera, CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))), 0), 2147483647),
                                     NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')), 0x) <> h.Huella);
DECLARE @largo int = ISNULL(NULLIF(COLUMNPROPERTY(OBJECT_ID(N'dbo.UsuariosAdmin'), N'Usuario', N'charmaxlen'), -1), 4000);
DECLARE @largas int = 0;
IF OBJECT_ID(N'inc.UsuarioRol', N'U') IS NOT NULL
    EXEC sys.sp_executesql N'SELECT @n = COUNT(*) FROM inc.UsuarioRol WITH (TABLOCKX, HOLDLOCK) WHERE LEN(Usuario) > @largo',
        N'@n int OUTPUT, @largo int', @n = @largas OUTPUT, @largo = @largo;

IF @obj53 <> 15 OR @roles <> 5 OR @previas > 0 OR @distintas > 0 OR @largas > 0
   OR OBJECT_ID(N'inc.UsuarioRol', N'U') IS NULL OR OBJECT_ID(N'inc.UsuarioRolEvento', N'U') IS NULL
BEGIN
    ROLLBACK;
    IF @obj53 <> 15 OR @roles <> 5
        RAISERROR (N'Migracion 54: sql/53 no esta aplicada o el modulo INCIDENTES no tiene sus 5 roles (%d). No se toca nada.', 16, 1, @roles);
    ELSE IF OBJECT_ID(N'inc.UsuarioRol', N'U') IS NULL OR OBJECT_ID(N'inc.UsuarioRolEvento', N'U') IS NULL
        RAISERROR (N'Migracion 54: sql/51 no esta aplicada. No se toca nada.', 16, 1);
    ELSE IF @distintas > 0
        RAISERROR (N'Migracion 54: %d de 6 definiciones de inc no son las de sql/51 (54 ya aplicada, o alguien las cambio). No se toca nada.', 16, 1, @distintas);
    ELSE IF @previas > 0
        RAISERROR (N'Migracion 54: ya hay %d asignaciones centrales de INCIDENTES. No se toca nada.', 16, 1, @previas);
    ELSE
        RAISERROR (N'Migracion 54: %d cuentas de inc.UsuarioRol no caben en dbo.UsuariosAdmin.Usuario. No se toca nada.', 16, 1, @largas);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 54: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. Lo que inc.tvf_Acceso daba ANTES, para la postcondicion ---------- */
IF OBJECT_ID(N'tempdb..#antes') IS NOT NULL DROP TABLE #antes;
SELECT r.Usuario, r.Rol, r.VeRestringidos
INTO #antes
FROM inc.UsuarioRol AS r WITH (TABLOCKX, HOLDLOCK)
WHERE r.Activo = 1;
SELECT TOP (0) IdEvento INTO #lock FROM inc.UsuarioRolEvento WITH (TABLOCKX, HOLDLOCK);
DROP TABLE #lock;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 54: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. Copia ---------- */
DECLARE @actor nvarchar(256) = ISNULL(NULLIF(ORIGINAL_LOGIN(), N''), N'(login desconocido)');

DECLARE @nuevas TABLE (Usuario nvarchar(256) NOT NULL, Nombre nvarchar(255) NULL);
INSERT dbo.UsuariosAdmin (Usuario, CorreoUsuario, NombreSolicitante, Acceso)
OUTPUT inserted.Usuario, inserted.NombreSolicitante INTO @nuevas (Usuario, Nombre)
SELECT r.Usuario, NULL, NULLIF(LTRIM(RTRIM(r.Nombre)), N''), NULL
FROM inc.UsuarioRol AS r
WHERE NOT EXISTS (SELECT 1 FROM dbo.UsuariosAdmin AS u WHERE UPPER(LTRIM(RTRIM(u.Usuario))) = r.Usuario);
INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Evento, ValorNuevo, Actor, Motivo, Origen)
SELECT n.Usuario, 'DIRECTORIO', 'ALTA', LEFT(N'nombre=' + ISNULL(n.Nombre, N''), 400), @actor,
       N'Migracion 54: cuenta de inc.UsuarioRol sin fila en el directorio', N'sql/54'
FROM @nuevas AS n;

INSERT adm.UsuarioModuloRol (Usuario, IdRolModulo, Activo, Motivo, AltaPor, AltaUtc, ModificadoPor, ModificadoUtc)
SELECT r.Usuario, rm.IdRolModulo, r.Activo, r.Motivo, r.AltaPor, r.AltaUtc, r.ModificadoPor, r.ModificadoUtc
FROM inc.UsuarioRol AS r
JOIN adm.Modulo AS m ON m.Codigo = 'INCIDENTES'
JOIN adm.RolModulo AS rm ON rm.IdModulo = m.IdModulo AND rm.Codigo = r.Rol
UNION ALL
SELECT r.Usuario, rm.IdRolModulo, r.Activo, r.Motivo, r.AltaPor, r.AltaUtc, r.ModificadoPor, r.ModificadoUtc
FROM inc.UsuarioRol AS r
JOIN adm.Modulo AS m ON m.Codigo = 'INCIDENTES'
JOIN adm.RolModulo AS rm ON rm.IdModulo = m.IdModulo AND rm.Codigo = 'VER_RESTRINGIDOS'
WHERE r.VeRestringidos = 1;

INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Modulo, Rol, Evento, ValorAnterior, ValorNuevo, Actor, FechaUtc, Motivo, Origen)
SELECT r.Usuario, 'MODULO', 'INCIDENTES', e.RolNuevo, e.Evento,
       CASE WHEN e.RolAnterior IS NULL AND e.ActivoAnterior IS NULL AND e.RestringAnterior IS NULL THEN NULL
            ELSE N'rol=' + ISNULL(e.RolAnterior, N'') + N'; activo=' + ISNULL(CONVERT(nvarchar(1), e.ActivoAnterior), N'')
                 + N'; restringidos=' + ISNULL(CONVERT(nvarchar(1), e.RestringAnterior), N'') END,
       N'rol=' + e.RolNuevo + N'; activo=' + CONVERT(nvarchar(1), e.ActivoNuevo) + N'; restringidos=' + CONVERT(nvarchar(1), e.RestringNuevo),
       e.Actor, e.FechaUtc, e.Detalle, N'inc.UsuarioRolEvento#' + CONVERT(nvarchar(12), e.IdEvento)
FROM inc.UsuarioRolEvento AS e
JOIN inc.UsuarioRol AS r ON r.IdUsuarioRol = e.IdUsuarioRol
WHERE NOT EXISTS (SELECT 1 FROM adm.UsuarioModuloRolEvento AS x
                  WHERE x.Origen = N'inc.UsuarioRolEvento#' + CONVERT(nvarchar(12), e.IdEvento))
ORDER BY e.IdEvento;

INSERT adm.UsuarioModuloRolEvento (Usuario, Ambito, Modulo, Rol, Evento, ValorNuevo, Actor, Motivo, Origen)
SELECT r.Usuario, 'MODULO', 'INCIDENTES', r.Rol, 'MIGRACION',
       N'rol=' + r.Rol + N'; activo=' + CONVERT(nvarchar(1), r.Activo) + N'; restringidos=' + CONVERT(nvarchar(1), r.VeRestringidos),
       @actor, N'Migracion 54: rol copiado de inc.UsuarioRol', N'sql/54'
FROM inc.UsuarioRol AS r;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 54: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. inc.tvf_Acceso lee el modelo central ----------
   Mismas columnas y a lo mas una fila: los procedimientos de inc no cambian. */
ALTER FUNCTION inc.tvf_Acceso (@Usuario nvarchar(4000))
RETURNS TABLE
AS
RETURN
    SELECT TOP (1)
           Rol = CONVERT(varchar(12), x.Rol),
           VeRestringidos = CONVERT(bit, CASE WHEN EXISTS (SELECT 1 FROM adm.tvf_Autorizacion_Vigente(@Usuario) AS v
                                                           WHERE v.Ambito = 'GLOBAL'
                                                              OR (v.Modulo = 'INCIDENTES' AND v.Rol = 'VER_RESTRINGIDOS'))
                                              THEN 1 ELSE 0 END)
    FROM (SELECT Rol = 'ADMIN', Orden = 0
          FROM adm.tvf_Autorizacion_Vigente(@Usuario) AS v
          WHERE v.Ambito = 'GLOBAL'
            AND EXISTS (SELECT 1 FROM adm.Modulo AS m WHERE m.Codigo = 'INCIDENTES' AND m.Activo = 1)
          UNION ALL
          SELECT v.Rol, CONVERT(int, v.Nivel)
          FROM adm.tvf_Autorizacion_Vigente(@Usuario) AS v
          WHERE v.Modulo = 'INCIDENTES' AND v.Nivel IS NOT NULL
            AND v.Rol IN ('LECTOR', 'RESPONDEDOR', 'COORDINADOR', 'ADMIN')) AS x
    ORDER BY x.Orden;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 54: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 4. Detalle: nombre del participante desde el directorio ----------
   Igual que en sql/51 salvo el nombre del participante. */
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

    SELECT p.IdParticipante, p.Usuario, Nombre = COALESCE(d.Nombre, r.Nombre), p.Rol, p.AsignadoPor, p.AsignadoUtc
    FROM inc.IncidenteParticipante AS p
    OUTER APPLY (SELECT Nombre = MIN(NULLIF(LTRIM(RTRIM(u.NombreSolicitante)), N''))
                 FROM dbo.UsuariosAdmin AS u WHERE UPPER(LTRIM(RTRIM(u.Usuario))) = p.Usuario) AS d
    LEFT JOIN inc.UsuarioRol AS r ON r.Usuario = p.Usuario
    WHERE p.IdIncidente = @IdIncidente AND p.RetiradoUtc IS NULL AND @visible = 1
    ORDER BY CASE p.Rol WHEN 'RESPONSABLE' THEN 0 ELSE 1 END, p.AsignadoUtc;

    SELECT TOP (500) e.IdEvento, e.Evento, e.Actor, e.FechaUtc, e.Detalle
    FROM inc.IncidenteEvento AS e
    WHERE e.IdIncidente = @IdIncidente AND @visible = 1
    ORDER BY e.IdEvento DESC;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 54: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 5. Roles viejos congelados ----------
   Mismos parametros (un llamador viejo recibe 51640, no un error de firma).
   Escribir en inc.UsuarioRol ya no daria ni quitaria acceso: por eso no
   escriben. El primer ADM global: adm.usp_Autorizacion_Inicializar. */
ALTER PROCEDURE inc.usp_UsuarioRol_Listar
    @Actor nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    THROW 51640, N'Los roles de Incidentes se administran en el modelo central (adm.usp_Autorizacion_*, sql/54).', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 54: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER PROCEDURE inc.usp_UsuarioRol_Alta
    @Actor          nvarchar(4000),
    @Usuario        nvarchar(4000),
    @Rol            varchar(30),
    @VeRestringidos bit,
    @Nombre         nvarchar(4000),
    @Motivo         nvarchar(4000),
    @IdUsuarioRol   int       OUTPUT,
    @Version        binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @IdUsuarioRol = NULL; SET @Version = NULL;
    THROW 51640, N'Los roles de Incidentes se administran en el modelo central (adm.usp_Autorizacion_*, sql/54).', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 54: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER PROCEDURE inc.usp_UsuarioRol_Cambiar
    @Actor          nvarchar(4000),
    @IdUsuarioRol   int,
    @Rol            varchar(30),
    @VeRestringidos bit,
    @Activo         bit,
    @Motivo         nvarchar(4000),
    @Version        binary(8),
    @VersionNueva   binary(8) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @VersionNueva = NULL;
    THROW 51640, N'Los roles de Incidentes se administran en el modelo central (adm.usp_Autorizacion_*, sql/54).', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 54: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
ALTER PROCEDURE inc.usp_UsuarioRol_Inicializar
    @Usuario nvarchar(4000),
    @Nombre  nvarchar(4000),
    @Motivo  nvarchar(4000)
AS
BEGIN
    SET NOCOUNT ON;
    EXEC sys.sp_set_session_context N'inc_inicializar_admin', NULL;
    THROW 51640, N'El primer administrador ahora es un ADM global: adm.usp_Autorizacion_Inicializar (sql/53).', 1;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 54: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 6. Postcondicion ----------
   Esperado por cuenta: ADM global => ADMIN con restringidos; si no,
   exactamente lo de antes. Se compara
   contra inc.tvf_Acceso ya alterada, para cada cuenta de inc.UsuarioRol y
   cada ADM global. */
DECLARE @esperado TABLE (Usuario nvarchar(256) PRIMARY KEY, Rol varchar(12) NULL, Ve bit NOT NULL);
INSERT @esperado (Usuario, Rol, Ve)
SELECT c.Usuario,
       CASE WHEN g.Usuario IS NOT NULL THEN 'ADMIN' ELSE a.Rol END,
       CASE WHEN g.Usuario IS NOT NULL THEN CONVERT(bit, 1) ELSE ISNULL(a.VeRestringidos, 0) END
FROM (SELECT Usuario FROM inc.UsuarioRol UNION SELECT Usuario FROM adm.UsuarioRolGlobal WHERE Activo = 1) AS c
LEFT JOIN #antes AS a ON a.Usuario = c.Usuario
LEFT JOIN adm.UsuarioRolGlobal AS g ON g.Usuario = c.Usuario AND g.Activo = 1;
DECLARE @dif int = (SELECT COUNT(*) FROM @esperado AS e
                    OUTER APPLY (SELECT TOP (1) t.Rol, t.VeRestringidos FROM inc.tvf_Acceso(e.Usuario) AS t) AS t
                    WHERE ISNULL(t.Rol, '-') <> ISNULL(e.Rol, '-')
                       OR (t.Rol IS NOT NULL AND t.VeRestringidos <> e.Ve));
DECLARE @eventosInc int = (SELECT COUNT(*) FROM inc.UsuarioRolEvento);
DECLARE @eventosCopiados int = (SELECT COUNT(*) FROM adm.UsuarioModuloRolEvento WHERE Origen LIKE N'inc.UsuarioRolEvento#%');
DECLARE @filasInc int = (SELECT COUNT(*) + SUM(CASE WHEN VeRestringidos = 1 THEN 1 ELSE 0 END) FROM inc.UsuarioRol);
DECLARE @filasCentral int = (SELECT COUNT(*) FROM adm.UsuarioModuloRol AS a JOIN adm.RolModulo AS r ON r.IdRolModulo = a.IdRolModulo
                             JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo WHERE m.Codigo = 'INCIDENTES');
DECLARE @sinDirectorio int = (SELECT COUNT(*) FROM inc.UsuarioRol AS r
                              WHERE NOT EXISTS (SELECT 1 FROM dbo.UsuariosAdmin AS u WHERE UPPER(LTRIM(RTRIM(u.Usuario))) = r.Usuario));
DECLARE @ganan int = (SELECT COUNT(*) FROM adm.UsuarioRolGlobal AS g
                      WHERE g.Activo = 1 AND NOT EXISTS (SELECT 1 FROM #antes AS a WHERE a.Usuario = g.Usuario AND a.Rol = 'ADMIN'));
DECLARE @pid int = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD');
DECLARE @denyInc int = (SELECT COUNT(*) FROM sys.database_permissions AS p JOIN sys.objects AS o ON o.object_id = p.major_id
                        WHERE p.grantee_principal_id = @pid AND p.state = 'D' AND o.schema_id = SCHEMA_ID(N'inc'));
IF @dif = 0 AND @eventosCopiados >= @eventosInc AND @filasCentral = ISNULL(@filasInc, 0) AND @sinDirectorio = 0
   AND (@pid IS NULL OR @denyInc = 38)
BEGIN
    COMMIT;
    SELECT Migracion = N'54', Resultado = 'APLICADA', CuentasCopiadas = (SELECT COUNT(*) FROM inc.UsuarioRol),
           EventosCopiados = @eventosCopiados, AdmGlobalQueGananIncidentes = @ganan;
END
ELSE
BEGIN
    ROLLBACK;
    RAISERROR (N'Migracion 54: %d cuentas con acceso distinto al esperado, %d/%d eventos, %d/%d asignaciones, %d sin directorio, %d DENY en inc; ROLLBACK de todo.',
               16, 1, @dif, @eventosCopiados, @eventosInc, @filasCentral, @filasInc, @sinDirectorio, @denyInc);
END;
GO
SET NOEXEC OFF;
GO
IF OBJECT_ID(N'tempdb..#antes') IS NOT NULL DROP TABLE #antes;
GO
