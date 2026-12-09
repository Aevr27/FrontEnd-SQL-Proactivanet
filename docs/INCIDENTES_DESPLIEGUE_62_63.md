# Despliegue de sql/62 y sql/63 (Gestión de incidentes)

Estado (2026-12-09, aplicado por el usuario en QA): sql/62, sql/63, sql/64
(la lista única carga) y sql/65 (roles). Pendiente: el sitio de 63 en la VM.
Las cuentas no se verificaron contra el directorio de Windows. Con
asignaciones SUPERVISOR, 63R ya no corre. Cada paso necesita la aprobación explícita del responsable. QA es la
base que usan los usuarios reales.

- sql/62: lista única (Excel + capturados).
- sql/63: rol `SUPERVISOR` y tipo de registro. Las reglas están en
  `INCIDENTES_DECISIONES_OPERATIVAS.md` §Permisos.

## Lo verificado en LocalDB (no en QA)

| Prueba | Qué demuestra |
|---|---|
| `tools/tests/IncidentesSitio62ConSql63SqlLocalDbSmoke.cs` (OK 54) | Compilado con el sitio de 62 (`7bbfbcb`). Sesión, KPIs, lista, filtros, detalle, Excel y descarga responden igual antes y después de 63, para todos los roles. El sitio registra y edita igual. 63 no cambia ninguna tabla, permiso ni miembro de rol; solo sus 9 objetos más el trigger, el default y el check. 63R conserva lo capturado antes y después de 63, las ediciones, los participantes y las asignaciones. 62R no corre con 63 puesta. Una cuenta `SUPERVISOR` no entra al sitio de 62. |
| `tools/tests/IncidentesSupervisorSqlLocalDbSmoke.cs` (OK 134) | Las reglas del supervisor y sus casos prohibidos, con llamadas directas a procedimientos y handlers. Que LECTOR, RESPONDEDOR, COORDINADOR y ADMIN no cambian. 63R y sus negativas. |

LocalDB no es QA. La edición de SQL Server, el volumen y los datos reales de
QA pueden dar otro resultado. Por eso cada paso trae su verificación en QA.

## Antes de empezar

1. **Respaldo.** Respaldo de la base de QA o confirmación del DBA de que
   existe uno reciente. Los scripts se deshacen solos, pero un respaldo cubre
   lo que ningún script prevé.
2. **Paquete anterior del sitio.** Guardar el ZIP del sitio que corre hoy en
   la VM. Es el regreso del paso 1.
3. **Cuentas.** Verificar las nueve cuentas (sección «Cuentas»). El alta de
   roles da de alta en `dbo.UsuariosAdmin` una cuenta que no existe, así que
   una cuenta mal escrita no da error: queda una cuenta que nadie usa.
4. **Foto de la base.** Correr la consulta de «Foto antes/después» y guardar
   el resultado. Es de solo lectura.

## Pasos

### 1. Subir a la VM el sitio de sql/62 (commit `7bbfbcb`)

- **Esperado:** la pestaña abre. La lista muestra solo el Excel con el aviso
  «falta instalar en la base la parte que suma lo registrado aquí (sql/62)».
  Los KPIs y el alta funcionan como hoy.
- **Si falla:** volver a subir el ZIP guardado. No toca la base.

### 2. Aplicar sql/62

```sql
EXEC sys.sp_set_session_context N'aprobar_migracion', N'62';
-- y el script 62_incidentes_vista_unica.sql completo
```

- **Esperado:** `Migracion = 62, Resultado = APLICADA`. Si la base no está
  como la dejan 59, 60 y 61, se niega con un mensaje «No se toca nada».
- **En la pestaña:** desaparece el aviso y la lista trae Excel y capturados,
  con folio en los capturados.
- **Regreso:** `aprobar_migracion = '62R'` y
  `62_incidentes_vista_unica_rollback.sql`. Devuelve
  `Migracion = 62R, Resultado = APLICADO`. Solo cambia procedimientos, no
  datos. El sitio de 62 vuelve solo al aviso.

### 3. Aplicar sql/63

```sql
EXEC sys.sp_set_session_context N'aprobar_migracion', N'63';
-- y el script 63_incidentes_supervisor.sql completo
```

- **Esperado:** `Migracion = 63, Resultado = APLICADA, Incidentes = <total>`,
  el mismo total que había antes.
- **Se niega sin tocar nada** si los 9 objetos no son los de 54, 59, 51 y 62,
  o si ya existen la columna, el trigger o el rol.
- **Verificación (solo lectura):**
  ```sql
  SELECT TipoRegistro, COUNT(*) FROM inc.Incidente GROUP BY TipoRegistro;   -- solo INCIDENTES, = total
  SELECT name, is_disabled FROM sys.triggers WHERE name = N'tr_Incidente_TipoRegistro';   -- 1 fila, 0
  SELECT r.Codigo, r.Nivel FROM adm.RolModulo AS r JOIN adm.Modulo AS m ON m.IdModulo = r.IdModulo
  WHERE m.Codigo = 'INCIDENTES' ORDER BY r.Nivel;                            -- aparece SUPERVISOR, nivel 2
  ```
  Y repetir la «Foto antes/después». Debe salir igual en conteos y en la
  huella de permisos.
- **En la pestaña (todavía el sitio de 62):** todo igual que tras el paso 2.
  Es el caso que prueba `IncidentesSitio62ConSql63SqlLocalDbSmoke`.
- **Regreso:** `aprobar_migracion = '63R'` y
  `63_incidentes_supervisor_rollback.sql`. Devuelve
  `Migracion = 63R, Resultado = APLICADO`. Quita el trigger, la columna y el
  rol, y repone los 9 objetos. Conserva todos los incidentes, participantes,
  eventos y asignaciones.
- **Cuándo 63R se niega:** si hay algún registro de supervisor o alguna
  asignación del rol `SUPERVISOR`, aunque ya esté desactivada. En ese caso
  dice cuántos hay y no toca nada. Desde el paso 5, el regreso es corregir
  hacia adelante, no 63R.
- **Orden para deshacer los dos:** 63R y después 62R. 62R con 63 puesta se
  niega.

### 3b. Aplicar sql/64 (la lista única con 544 en QA)

En QA, `crit.Incidente.IncidenteId` es IDENTITY; en las bases de prueba no lo
era. `SELECT INTO #filtro` hereda esa propiedad, y el INSERT de los
capturados falla con 544. sql/64 solo convierte esa columna en el
`SELECT INTO`; no toca datos ni permisos. La prueba es
`IncidentesHistoricoIdentidadSqlLocalDbSmoke` (OK 45): reproduce el 544 con
crit como en QA y muestra que 64 lo quita.

```sql
SELECT COLUMNPROPERTY(OBJECT_ID(N'crit.Incidente'), N'IncidenteId', N'IsIdentity');   -- antes, solo lectura: 1
EXEC sys.sp_set_session_context N'aprobar_migracion', N'64';
-- y el script 64_incidentes_historico_identidad.sql completo
```

- **Esperado:** `Migracion = 64, Resultado = APLICADA`. La pestaña carga la
  lista (Excel y capturados) sin el error 544. Se niega sin tocar nada si
  `inc.usp_Historico_Listar` no es el de sql/63.
- **Regreso:** `aprobar_migracion = '64R'` y
  `64_incidentes_historico_identidad_rollback.sql`. Vuelve el 544. Para
  deshacer más: 64R, luego 63R, luego 62R; con 64 puesta, 63R se niega.

### 4. Subir a la VM el sitio de sql/63 (commit `b60ab2b` o el que se apruebe)

- **Esperado:**
  - Filtro «Registrado por» (Todos, Equipo de Incidentes, Supervisores) en
    la lista, la descarga y los KPIs.
  - Columna «Registrado por» en el Excel.
  - `Supervisor` en el combo de roles.
  - Con «Supervisores», los KPIs muestran 0 y la nota «Solo registros de
    supervisores…».
  - Con «Todos» o «Equipo», los mismos números que antes.
- **Si falla:** volver a subir el sitio de 62 (`7bbfbcb`). Funciona con 63
  puesta, como prueba el paso 3. El sitio de 63 con una base sin 63 también
  funciona, salvo el filtro, que responde 501.

### 5. Asignar los roles (pantalla «Roles del módulo», solo el ADM global)

Solo con las cuentas ya verificadas.

| Persona | Rol |
|---|---|
| t_gustavona, t_mariajl, t_karenvc, t_genovevarm, t_angeloi, t_koraymarg | COORDINADOR |
| t_jorgeah, t_miltonsv, t_dulcega | SUPERVISOR |

O con `sql/65_incidentes_roles_iniciales.sql` (aprobación `65`). Llama al
mismo procedimiento que la pantalla y lleva el mismo motivo y la misma
bitácora. Es todo o nada y se puede correr dos veces. Antes hay que poner en
el script las cuentas verificadas. Prueba:
`IncidentesRolesInicialesSqlLocalDbSmoke` (OK 31).

- **Esperado:** cada persona entra con su rol. Un supervisor ve el alta sin
  bitácora ni «Restringido», con el aviso de que queda como registro de
  supervisor. Lo que registra sale con la insignia «Supervisor» y solo
  cuenta en los KPIs con el filtro «Supervisores».
- **Regreso:** desactivar la asignación en la misma pantalla. No borra
  nada. Una vez asignado un `SUPERVISOR`, 63R ya no corre (ver el paso 3).

## Cuentas

No se pudo verificar desde la máquina de desarrollo: no está en el dominio.
Correr en la VM, o en un equipo del dominio. Las dos consultas son de solo
lectura.

```powershell
# Busca cada persona por correo y por cuenta; dice la cuenta de Windows real.
$dominio = $env:USERDOMAIN
't_jorgeah','t_miltonsv','t_dulcega','t_mariajl','t_karenvc','t_genovevarm','t_angeloi','t_koraymarg','t_gustavona' | ForEach-Object {
  $s = [adsisearcher]"(&(objectCategory=person)(|(mail=$_@soriana.com)(userPrincipalName=$_@soriana.com)(sAMAccountName=$_)))"
  $r = $s.FindAll()
  if ($r.Count -eq 0) { "$_`tNO ENCONTRADA" }
  foreach ($u in $r) {
    $p = $u.Properties
    $activa = -not ([int]$p.useraccountcontrol[0] -band 2)
    "$_`t$dominio\$($p.samaccountname[0])`t$($p.mail[0])`tactiva=$activa"
  }
}
```

```sql
-- Lo que ya hay en el directorio del sitio y su rol en INCIDENTES, si tiene.
SELECT u.Usuario, u.CorreoUsuario, u.NombreSolicitante, u.Acceso
FROM dbo.UsuariosAdmin AS u
WHERE u.CorreoUsuario IN (N't_jorgeah@soriana.com', N't_miltonsv@soriana.com', N't_dulcega@soriana.com',
                          N't_mariajl@soriana.com', N't_karenvc@soriana.com', N't_genovevarm@soriana.com',
                          N't_angeloi@soriana.com', N't_koraymarg@soriana.com', N't_gustavona@soriana.com')
   OR UPPER(u.Usuario) IN (N'SORIANA\T_JORGEAH', N'SORIANA\T_MILTONSV', N'SORIANA\T_DULCEGA', N'SORIANA\T_MARIAJL',
                           N'SORIANA\T_KARENVC', N'SORIANA\T_GENOVEVARM', N'SORIANA\T_ANGELOI', N'SORIANA\T_KORAYMARG',
                           N'SORIANA\T_GUSTAVONA');
```

**Esperado:** nueve filas `activa=True`. La cuenta a dar de alta es la
columna `DOMINIO\cuenta` que devuelve el script. Si el dominio no es
`SORIANA` o la cuenta no es igual al correo, se usa la que devuelve el
script, no la supuesta. Sin verificar todavía: que el dominio de la VM sea el
de los usuarios y que la VM pueda consultar el directorio.

## Foto antes/después (solo lectura)

Correr antes del paso 3 y después. Los conteos y las dos huellas deben
coincidir, salvo `adm.RolModulo` (+1, la fila `SUPERVISOR`).

```sql
SELECT Tabla = s.name + N'.' + t.name, Filas = SUM(p.rows)
FROM sys.tables AS t JOIN sys.schemas AS s ON s.schema_id = t.schema_id
JOIN sys.partitions AS p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
WHERE s.name IN (N'inc', N'adm', N'crit') GROUP BY s.name, t.name ORDER BY 1;

SELECT Permisos = CONVERT(varchar(64), HASHBYTES('SHA2_256', (
    SELECT p.class_desc, Objeto = CASE p.class WHEN 1 THEN OBJECT_SCHEMA_NAME(p.major_id) + N'.' + OBJECT_NAME(p.major_id)
                                               WHEN 3 THEN SCHEMA_NAME(p.major_id) ELSE CONVERT(nvarchar(20), p.major_id) END,
           p.minor_id, Quien = pr.name, p.permission_name, p.state_desc
    FROM sys.database_permissions AS p JOIN sys.database_principals AS pr ON pr.principal_id = p.grantee_principal_id
    ORDER BY 1, 2, 3, 4, 5, 6 FOR XML RAW)), 2),
       Asignaciones = CONVERT(varchar(64), HASHBYTES('SHA2_256', (
    SELECT * FROM adm.UsuarioModuloRol ORDER BY 1 FOR XML RAW, BINARY BASE64)), 2);
```

## Lo que queda fuera de este despliegue

- Las pantallas de editar, asignar y cambiar estado no existen. Lo que eso
  deja fuera para el supervisor está en `INCIDENTES_DECISIONES_OPERATIVAS.md`
  §Permisos.
- Se mantienen las restricciones del supervisor: no registra restringidos ni
  de seguridad, no asigna, no ve la bitácora IM ni las observaciones. El
  equipo de Incidentes conserva su flujo.
