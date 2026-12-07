/* =========================================================================
   diag_autorizacion_central.sql - SOLO LECTURA. Preflight de sql/53 y sql/54
   (autorizacion central; docs/AUTORIZACION_CENTRAL.md).

   Correr en QA con "Resultados a texto" (Ctrl+T). No escribe nada. Cada
   seccion dice que deberia salir; si algo no coincide, 53/54 se negarian o
   harian algo distinto de lo previsto: avisar antes de aprobarlas.
   ========================================================================= */
SET NOCOUNT ON;

-- 1. dbo.UsuariosAdmin: columnas reales. Esperado (VM 2026-10-05 + sql/35):
--    Usuario nvarchar(50) NULL, CorreoUsuario nvarchar(50) NULL,
--    Acceso nvarchar(3) NOT NULL, NombreSolicitante nvarchar(255) NULL.
--    Cualquier otra columna NOT NULL sin DEFAULT hace que 53 se niegue.
SELECT c.column_id AS N, c.name AS Columna, TYPE_NAME(c.system_type_id) AS Tipo,
       c.max_length AS LargoBytes, c.is_nullable AS Nulo, c.is_identity AS Identidad,
       OBJECT_NAME(c.default_object_id) AS DefaultNombre, OBJECT_DEFINITION(c.default_object_id) AS DefaultValor,
       c.collation_name AS Intercalacion
FROM sys.columns AS c WHERE c.object_id = OBJECT_ID(N'dbo.UsuariosAdmin', N'U') ORDER BY c.column_id;

-- 2. Restricciones, triggers, indices y dueno. Esperado: CHECK de Acceso
--    (MOD|ADM), sin triggers, dueno dbo. Con un trigger 53 se niega (53
--    crea el suyo, dbo.tr_UsuariosAdmin_AccesoCentral).
SELECT Tipo = o.type_desc, o.name AS Nombre, Definicion = OBJECT_DEFINITION(o.object_id)
FROM sys.objects AS o WHERE o.parent_object_id = OBJECT_ID(N'dbo.UsuariosAdmin', N'U');
SELECT i.name AS Indice, i.type_desc AS Tipo, i.is_unique AS Unico FROM sys.indexes AS i
WHERE i.object_id = OBJECT_ID(N'dbo.UsuariosAdmin', N'U') AND i.type > 0;
SELECT Dueno = USER_NAME(OBJECTPROPERTY(OBJECT_ID(N'dbo.UsuariosAdmin', N'U'), N'OwnerId')),
       DuenoAdm = (SELECT USER_NAME(principal_id) FROM sys.schemas WHERE name = N'adm'),
       DuenoInc = (SELECT USER_NAME(principal_id) FROM sys.schemas WHERE name = N'inc');

-- 3. Valores de Acceso tal como estan (53 siembra con UPPER/LTRIM/RTRIM).
SELECT Acceso = N'[' + Acceso + N']', Filas = COUNT(*) FROM dbo.UsuariosAdmin GROUP BY Acceso ORDER BY Acceso;

-- 4. Filas con tabuladores u otros blancos que LTRIM/RTRIM no quitan. Esperado
--    0; con alguna 53 se niega (la siembra podria no dar lo que da RolAdmin).
SELECT FilasConBlancosRaros = COUNT(*) FROM dbo.UsuariosAdmin
WHERE PATINDEX(N'%[' + NCHAR(0) + N'-' + NCHAR(31) + NCHAR(127) + N'-' + NCHAR(160) + NCHAR(8192) + N'-' + NCHAR(8203)
               + NCHAR(8232) + NCHAR(8233) + NCHAR(12288) + NCHAR(65279) + N']%',
               (ISNULL(Usuario, N'') + ISNULL(Acceso, N'')) COLLATE Latin1_General_BIN2) > 0;

-- 5. CONCILIACION CUENTA POR CUENTA (lo que 53 haria). Regla de
--    App_Code/RolAdmin.cs sobre TODAS las filas de la cuenta: ADM si todas
--    dicen ADM; MOD si todas son ADM/MOD y alguna MOD; si no, VIEWER.
--    53: ADM -> INICIATIVAS.ADMIN, MOD -> INICIATIVAS.INITIATIVE_HANDLER
--    (GESTOR desde sql/55);
--    nadie queda ADM global. El sitio sigue leyendo Acceso y 53 no lo cambia:
--    Iniciativas queda IGUAL para todas. Omitida = sin forma DOMINIO\cuenta
--    (IIS nunca la entrega: hoy tampoco entra). La columna RolIncidentesHoy
--    sale de inc.UsuarioRol (sql/51) si existe.
DECLARE @conIncidentes bit = CASE WHEN OBJECT_ID(N'inc.UsuarioRol', N'U') IS NOT NULL THEN 1 ELSE 0 END;
DECLARE @conciliacion nvarchar(max) = N'
SELECT Cuenta = f.Clave, f.Filas, FilasADM = f.Adm, FilasMOD = f.Modr, FilasOtras = f.Filas - f.Adm - f.Modr,
       RolIniciativasHoy = e.Rol,
       CapacidadesHoy = CASE WHEN c.Cuenta IS NULL THEN N''Ninguna: IIS nunca entrega esta cuenta'' ELSE CASE e.Rol
           WHEN N''ADM'' THEN N''Todo Iniciativas/Administracion: cola y revision, gestion directa, correos, categorias, duenos, subestado, aviso Teams de prueba, Nueva solicitud''
           WHEN N''MOD'' THEN N''Entra a Administracion > Iniciativas; Nueva solicitud, Mis solicitudes y solicitar cambios a nombre de PO/SO; nada exclusivo de ADM''
           ELSE N''Solo el registro publico; Nueva solicitud solo si es PO/SO vigente'' END END,
       RolCentralPropuesto = CASE WHEN c.Cuenta IS NULL THEN N''(ninguno: omitida por forma)''
                                  WHEN e.Rol = N''ADM'' THEN N''INICIATIVAS.ADMIN''
                                  WHEN e.Rol = N''MOD'' THEN N''INICIATIVAS.GESTOR'' ELSE N''(ninguno)'' END,
       CambiaIniciativas = N''No: Acceso no se toca y lo derivado = lo actual'',
       QuedaAdmGlobal = CASE WHEN e.Rol = N''ADM'' AND c.Cuenta IS NOT NULL THEN N''No (CANDIDATO: requiere aprobacion aparte)'' ELSE N''No'' END,
       GanaCon53y54 = N''Nada'',
       GanariaSiSePromueve = CASE WHEN e.Rol = N''ADM'' AND c.Cuenta IS NOT NULL
           THEN N''INCIDENTES ADMIN con restringidos, GLPI, todo modulo futuro y administrar la autorizacion central'' ELSE N''(no es candidato)'' END,
       RolIncidentesHoy = ' + CASE WHEN @conIncidentes = 1 THEN N'ISNULL((SELECT TOP (1) r.Rol + CASE WHEN r.Activo = 0 THEN N'' (inactivo)'' ELSE N'''' END
                                                          + CASE WHEN r.VeRestringidos = 1 THEN N'' + restringidos'' ELSE N'''' END
                                                   FROM inc.UsuarioRol AS r WHERE r.Usuario = f.Clave), N''-'')'
                                 ELSE N'N''(sql/51 no aplicada)''' END + N',
       Problema = CASE WHEN c.Cuenta IS NULL AND e.Rol <> N''VIEWER'' THEN N''Forma invalida: no se migra (hoy no da acceso)''
                       WHEN f.Adm > 0 AND f.Modr > 0 THEN N''Filas ADM y MOD mezcladas: hoy es MOD; queda gestor''
                       WHEN f.Filas - f.Adm - f.Modr > 0 AND f.Adm + f.Modr > 0 THEN N''Valor distinto de ADM/MOD: hoy VIEWER''
                       WHEN f.Filas > 1 THEN N''Varias filas (mismo rol)'' ELSE N'''' END
FROM (SELECT Clave = UPPER(LTRIM(RTRIM(u.Usuario))), Filas = COUNT(*),
             Adm = SUM(CASE WHEN UPPER(LTRIM(RTRIM(u.Acceso))) = N''ADM'' THEN 1 ELSE 0 END),
             Modr = SUM(CASE WHEN UPPER(LTRIM(RTRIM(u.Acceso))) = N''MOD'' THEN 1 ELSE 0 END)
      FROM dbo.UsuariosAdmin AS u GROUP BY UPPER(LTRIM(RTRIM(u.Usuario)))) AS f
CROSS APPLY (SELECT Rol = CASE WHEN f.Adm = f.Filas THEN N''ADM'' WHEN f.Adm + f.Modr = f.Filas THEN N''MOD'' ELSE N''VIEWER'' END) AS e
OUTER APPLY (SELECT Cuenta = f.Clave
             WHERE f.Clave IS NOT NULL AND LEN(f.Clave) BETWEEN 3 AND 256
               AND CHARINDEX(N''\'', f.Clave) > 1 AND CHARINDEX(N''\'', f.Clave) < LEN(f.Clave)
               AND CHARINDEX(N''\'', f.Clave, CHARINDEX(N''\'', f.Clave) + 1) = 0
               AND f.Clave NOT LIKE N''%[ @/]%'') AS c
ORDER BY CASE e.Rol WHEN N''ADM'' THEN 0 WHEN N''MOD'' THEN 1 ELSE 2 END, Cuenta;';
EXEC sys.sp_executesql @conciliacion;

-- 5b. PO/SO por ROL (CatPersona.Rol = Product/Service Owner, vigente) con
--     fila en el directorio. APROXIMADO: el sitio tambien califica por
--     dueno de categoria (CatCategoriaDueno) y exige que el correo resuelva a
--     una sola persona (IdentidadAcuse). 53/54 no cambian nada de PO/SO: su
--     Nueva solicitud sigue saliendo de CatPersona/CatCategoriaDueno en cada
--     request, tengan o no rol central.
IF OBJECT_ID(N'dbo.CatPersona', N'U') IS NOT NULL
    SELECT Cuenta = UPPER(LTRIM(RTRIM(u.Usuario))), p.Nombre, p.Rol,
           Acceso = u.Acceso
    FROM dbo.UsuariosAdmin AS u
    JOIN dbo.CatPersona AS p ON p.VigenteEnOrigen = 1
     AND p.Correo = SUBSTRING(LTRIM(RTRIM(u.Usuario)), CHARINDEX(N'\', LTRIM(RTRIM(u.Usuario))) + 1, 256) + N'@soriana.com'
    WHERE REPLACE(LOWER(LTRIM(RTRIM(p.Rol))), N' ', N'') IN (N'productowner', N'serviceowner')
    ORDER BY Cuenta;

-- 6. Incidentes (sql/51): lo que 54 copiaria. Cuentas, rol, activo,
--    restringidos; si estan en el directorio; si caben en Usuario (50).
IF OBJECT_ID(N'inc.UsuarioRol', N'U') IS NOT NULL
BEGIN
    SELECT r.Usuario, r.Rol, r.Activo, r.VeRestringidos,
           EnDirectorio = CASE WHEN EXISTS (SELECT 1 FROM dbo.UsuariosAdmin AS u WHERE UPPER(LTRIM(RTRIM(u.Usuario))) = r.Usuario) THEN 1 ELSE 0 END,
           NoCabe = CASE WHEN LEN(r.Usuario) > ISNULL(NULLIF(COLUMNPROPERTY(OBJECT_ID(N'dbo.UsuariosAdmin'), N'Usuario', N'charmaxlen'), -1), 4000) THEN 1 ELSE 0 END
    FROM inc.UsuarioRol AS r ORDER BY r.Usuario;
    SELECT EventosRoles = COUNT(*) FROM inc.UsuarioRolEvento;
END
ELSE SELECT Aviso = N'inc.UsuarioRol no existe: sql/51 no esta aplicada en esta base.';

-- 7. Huellas de las 6 definiciones que 54 altera. Esperado: las 6 en "si";
--    con alguna en "NO", 54 se niega (alguien las cambio despues de 51).
SELECT h.Objeto, CoincideConSql51 = CASE WHEN HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(SUBSTRING(d.Texto,
                         NULLIF(CHARINDEX(h.Cabecera, d.Texto), 0), 2147483647), NCHAR(13), N''), NCHAR(10), N''), NCHAR(9), N''), N' ', N'')) = h.Huella
                         THEN N'si' ELSE N'NO' END
FROM (VALUES
    (N'inc.tvf_Acceso',                 N'FUNCTION inc.tvf_Acceso',                  0x987CC0ECEAE2C2448BBDA0E80B96CE55756947C65AA8AA6DA47DD2D93E4876C8),
    (N'inc.usp_Incidente_Detalle',      N'PROCEDURE inc.usp_Incidente_Detalle',      0x91F1B64392B4BB35DE7043BE30CEFE44766B6E9A95D6BDE159490A2114D32A06),
    (N'inc.usp_UsuarioRol_Listar',      N'PROCEDURE inc.usp_UsuarioRol_Listar',      0x071553E704B87052B1CD6E3BA9EE60EAFB48311A9324F3437B1935C0E47BEAF9),
    (N'inc.usp_UsuarioRol_Alta',        N'PROCEDURE inc.usp_UsuarioRol_Alta',        0x14A8E7E0DFF4F4DFF61FD1A41ACEB36741F763C2EC61AC4D6DC3AA527B805BE9),
    (N'inc.usp_UsuarioRol_Cambiar',     N'PROCEDURE inc.usp_UsuarioRol_Cambiar',     0xC9CF6EE8665A3FA8D071E711A44D716D712BB5D989549BAF5144AD7A969D7A53),
    (N'inc.usp_UsuarioRol_Inicializar', N'PROCEDURE inc.usp_UsuarioRol_Inicializar', 0xC8CE8B054B96090B094B5B2F18DA436BD37B8DFCCF5F6E4B2308561AD3BE5BCB)
) AS h (Objeto, Cabecera, Huella)
CROSS APPLY (SELECT Texto = CONVERT(nvarchar(max), OBJECT_DEFINITION(OBJECT_ID(h.Objeto)))) AS d;

-- 8. Cuenta del sitio: EXECUTE sobre adm (sql/18). Esperado: una fila GRANT.
SELECT p.state_desc AS Estado, p.permission_name AS Permiso, Esquema = SCHEMA_NAME(p.major_id)
FROM sys.database_permissions AS p
WHERE p.grantee_principal_id = DATABASE_PRINCIPAL_ID(N'PROACTIVANETAD') AND p.class = 3 AND SCHEMA_NAME(p.major_id) IN (N'adm', N'inc');

-- 9. Nombres que 53 va a crear: esperado 0 (si no, 53 se niega).
SELECT ChoquesDeNombre = COUNT(*) FROM sys.objects WHERE schema_id = SCHEMA_ID(N'adm')
  AND name IN (N'Modulo', N'RolModulo', N'UsuarioRolGlobal', N'UsuarioModuloRol', N'UsuarioModuloRolEvento',
               N'tvf_Autorizacion_Cuenta', N'tvf_Autorizacion_Vigente', N'tvf_Autorizacion_AccesoDerivado', N'usp_Autorizacion_Cuenta', N'usp_Autorizacion_Catalogo',
               N'usp_Autorizacion_Listar', N'usp_Autorizacion_Historial', N'usp_Autorizacion_Asignar', N'usp_Autorizacion_Global',
               N'usp_Autorizacion_Inicializar', N'usp_Autorizacion_SincronizarAcceso');
