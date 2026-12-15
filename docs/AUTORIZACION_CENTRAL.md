# Autorización central por módulo

Estado: **propuesta en la rama `incident-management`, sin aplicar en QA ni en
producción y sin desplegar.** Probada solo en LocalDB desechable
(`tools/tests/AutorizacionCentralSqlLocalDbSmoke.cs`).

## Modelo

| Pieza | Dónde | Qué guarda |
|---|---|---|
| Directorio | `dbo.UsuariosAdmin` | Una cuenta, su `CorreoUsuario` y su `NombreSolicitante`. `Acceso` queda como puente de transición (ver abajo). |
| Módulos | `adm.Modulo` | Catálogo: `INICIATIVAS`, `INCIDENTES`, `GLPI`. Un módulo inactivo no lo abre nadie. |
| Roles por módulo | `adm.RolModulo` | `Nivel` no nulo = rol jerárquico, uno vigente por cuenta y módulo. `Nivel` nulo = permiso que se suma (`INCIDENTES.VER_RESTRINGIDOS`). `AdministraModulo` = asigna roles de ese módulo. |
| ADM global | `adm.UsuarioRolGlobal` | Administración sin restricciones del tablero (ver abajo). |
| Asignaciones | `adm.UsuarioModuloRol` | Cuenta y rol de módulo. Nunca se borran: se desactivan. |
| Bitácora | `adm.UsuarioModuloRolEvento` | Solo crece. Ámbitos: global, módulo y directorio. Incluye la bitácora copiada de `inc.UsuarioRolEvento` (`Origen = 'inc.UsuarioRolEvento#<id>'`). |

**Regla de entrada** (`AutorizacionCuenta.Entra`, igual en la base): el módulo
está activo y la cuenta es ADM global o tiene ahí un rol de nivel vigente, de
un rol activo. Un permiso suelto no abre el módulo. Sin identidad, con una
cuenta mal formada o si la consulta falla: nada (falla cerrado). Se consulta
una vez por request y nunca se guarda entre requests.

## Política

**ADM global** (grupo muy chico, aprobado uno por uno):

- Entra a todo módulo activo, de hoy y futuro, sin asignaciones.
- Es ADMIN en cada módulo y ve los incidentes restringidos sin
  `VER_RESTRINGIDOS`.
- Administra usuarios y permisos de todos los módulos, incluido dar o quitar
  ADM global (`adm.usp_Autorizacion_Global`).

**ADMIN de un módulo** (`AdministraModulo = 1`):

- Asigna roles solo en su módulo. No edita el directorio de cuentas
  existentes, nunca da ADM global y no gana otros módulos.
- En Incidentes no ve restringidos sin `VER_RESTRINGIDOS`.

**Nadie cambia su propia cuenta.** La base lo valida con `@Actor`, que el sitio
toma siempre de la identidad de IIS.

**Primer ADM global, o recuperación si ninguno queda activo:** lo hace un DBA
(`db_owner`) con la bandera de sesión. El sitio tiene `DENY EXECUTE` sobre ese
procedimiento. Los siguientes los da un ADM global con `_Global`.

```sql
EXEC sys.sp_set_session_context N'adm_inicializar_global', N'SORIANA\CUENTA';
EXEC adm.usp_Autorizacion_Inicializar @Usuario = N'SORIANA\CUENTA', @Motivo = N'...';
```

## Iniciativas (sql/53)

`Acceso` no son dos roles de administrador equivalentes:

| Hoy (`Acceso`) | Qué hace en el sitio | Rol central |
|---|---|---|
| `ADM` | Todo Iniciativas / Administración: cola y revisión, gestión directa, correos, categorías, dueños, subestado, aviso de Teams de prueba. | `INICIATIVAS.ADMIN` |
| `MOD` | Entra a Administración › Iniciativas y registra iniciativas a nombre de los PO/SO que lo designan (Nueva solicitud, Mis solicitudes, solicitar cambios). Nada exclusivo de ADM. | `INICIATIVAS.GESTOR` (gestor de iniciativas) |

53 siembra esas dos asignaciones con la regla de `RolAdmin.Resolver` y **no
crea ningún ADM global**. En 53 el gestor se llamaba `INITIATIVE_HANDLER`;
`sql/55` lo renombra a `GESTOR` (los eventos anteriores de la bitácora
conservan el código viejo). Las cuentas con `ADM` son candidatas a ADM global,
pero cada promoción se aprueba aparte. `sql/diag/diag_autorizacion_central.sql`
sección 5 lista cada cuenta con lo que tiene hoy, lo que recibiría y lo que
ganaría si se promueve.

**Puente con `Acceso`.** El sitio (`RolAdmin`) y la base (`sql/36`, `sql/83`)
siguen decidiendo Iniciativas con `Acceso`:

- Cada cambio central de ADM global o de `INICIATIVAS` reescribe `Acceso` de
  esa cuenta (`adm.usp_Autorizacion_SincronizarAcceso`, con
  `adm.tvf_Autorizacion_AccesoDerivado`):
  - `ADM` si es ADM global o `INICIATIVAS.ADMIN`;
  - `MOD` si es gestor;
  - si no, NULL.
- El trigger `dbo.tr_UsuariosAdmin_AccesoCentral` rechaza con 51716 cualquier
  `INSERT`, `UPDATE` o `DELETE` que cambie el rol efectivo de una cuenta a algo
  distinto de lo derivado. Así una edición a mano de `Acceso` ya no cambia
  permisos en silencio.
- Cambiar nombre o correo sigue igual.
- Mientras el sitio lea `Acceso`, desactivar el módulo `INICIATIVAS` en
  `adm.Modulo` no lo apaga.

## Incidentes (sql/54)

`inc.tvf_Acceso` lee el modelo central. Todos los procedimientos de `inc` (51 y
52: lista, detalle, crear, actualizar, asignar, histórico) la usan, así que
ninguno cambia. La regla:

- Si el módulo está inactivo, nadie entra.
- El ADM global entra como `ADMIN` y ve restringidos.
- Cualquier otra cuenta, incluido el ADMIN del módulo, tiene su rol de nivel
  (si tuviera más de uno, el de menor nivel). Ve restringidos solo con
  `INCIDENTES.VER_RESTRINGIDOS`.
- Quien no tiene rol en Incidentes no ve nada (51601), sea ADMIN de otro
  módulo o no.

`AccesoModulo.RolEnIncidentes` repite la regla en C#. La prueba compara las
dos versiones cuenta por cuenta.

**Lo que pasa al aplicar 54:**

- Los procedimientos viejos de roles (`inc.usp_UsuarioRol_*`) quedan
  congelados y responden 51640.
- `inc.UsuarioRol` e `inc.UsuarioRolEvento` quedan intactas hasta `sql/56`.
- La pantalla de roles de Incidentes usa `adm.usp_Autorizacion_Listar` y
  `_Asignar`.
- Nadie pierde acceso. Como 53 no crea ADM globales, nadie gana Incidentes
  con 54. 54 devuelve el conteo en `AdmGlobalQueGananIncidentes`.

## GLPI

Decide con el modelo central: ADM global o `GLPI.OPERADOR`. `sql/49` queda
reemplazada.

En esta rama la puerta era antes `Acceso = ADM`. Con el modelo central, un
`INICIATIVAS.ADMIN` no entra a GLPI hasta que se le promueva o se le asigne
`OPERADOR`. El cargador de GLPI no está desplegado en la VM, así que nadie
pierde acceso en vivo.

## Lo que sigue usando autorización heredada

| Mecanismo | Dónde | Estado |
|---|---|---|
| `dbo.UsuariosAdmin.Acceso` + `RolAdmin` | `AccesoAdmin` (puerta de `admin/iniciativas.html` y de los handlers `admin_*`, incluidos correos, aviso de Teams, versión y diagnóstico); `AccesoIniciativas`; `SolicitudCambioAdmin`, `GestionIniciativaAdmin`, `RevisionSolicitudesIniciativa`, `RegistroSolicitudesIniciativa`, `SolicitudIniciativaAlta`, `AvisoNuevaSolicitud` | Sin migrar. El puente y el trigger lo mantienen igual al modelo central. |
| `Acceso` en SQL | `sql/36` (`usp_SolicitudIniciativa_Crear`: solicitante `USUARIOSADMIN`, 51417/51405); `sql/83` (reactivar categoría: solo ADM, 51032) | Sin migrar. |
| PO/SO derivado | `AccesoIniciativas` (`dbo.CatPersona` + `dbo.CatCategoriaDueno`, por request) | Se queda como regla de negocio (ver abajo). |
| `inc.UsuarioRol` / `inc.UsuarioRolEvento` | Tras 54 solo el respaldo de nombre del detalle y 54R | `sql/56` los quita, con los 4 procedimientos congelados. |
| `adm.Interruptor` (sql/30) | Nadie: el sitio ya no tiene código que lo lea | Se quita con `sql/30_interruptor_iniciativas_rollback.sql`; no cambia el acceso de nadie. |
| GLPI | Solo el atajo de desarrollo local (`AccesoDesarrolloLocal`) | Ya migrado. |
| Atajo de desarrollo local | `AccesoDesarrolloLocal` (solo DEBUG + loopback + IIS Express) | No existe en la VM. |

**PO/SO.** Nueva solicitud y Mis solicitudes para un PO/SO vigente se derivan
en cada request del catálogo. No es una asignación: quien deja de ser dueño o
cambia de rol pierde el permiso solo, sin que nadie lo dé de baja. 53 y 54 no
lo tocan. Meterlo al modelo central lo convertiría en una lista a mano que se
desincroniza del catálogo. Por eso se queda derivado, salvo que se decida otra
cosa.

**Las pestañas analíticas** (SLA, Backlog, QA, QARE, Experiencia, etc.) no
tienen puerta y no se registran como módulos sin una decisión aparte.

**Para que Iniciativas deje de decidir con `Acceso`:**

1. `AccesoAdmin.Rol` lee `adm.usp_Autorizacion_Cuenta` (ADMIN o ADM global =
   ADM; gestor = MOD), con una prueba de paridad contra `RolAdmin` sobre
   `Acceso`.
2. `sql/36` y `sql/83` leen `adm.tvf_Autorizacion_AccesoDerivado`.
3. Después: quitar el trigger y el puente, y al final `Acceso` con su CHECK.

## Orden de migraciones

| Paso | Requiere | Rollback | Nota |
|---|---|---|---|
| 53 | esquema `adm` de `dbo`, `dbo.UsuariosAdmin` con sql/35 | 53R | Fuera de `adm`: `Acceso` acepta NULL (mismo tipo; CHECK y DEFAULT intactos) y el trigger. |
| promoción de ADM global | 53, aprobación cuenta por cuenta | `_Global` con `@Activo = 0` | Opcional; no la hace ninguna migración. |
| 55 | 53 | 55R | Renombra `INICIATIVAS.INITIATIVE_HANDLER` a `GESTOR` y la función derivada, en una transacción. |
| 54 | 51 y 53; las 6 definiciones de `inc` idénticas a sql/51 | 54R | No agrega ni quita objetos en `inc`: 51P sigue válida. |
| 56 | 54 tal cual; bitácora de `inc` copiada | 56R | Quita `inc.UsuarioRol`, `inc.UsuarioRolEvento` y los 4 procedimientos congelados; el detalle toma el nombre solo del directorio. Devuelve su contenido como respaldo. `inc` queda con 15 objetos: 51P ya no se vuelve a correr. |
| 52 | 51 (21 objetos en `inc`, o 15 tras 56) | 52R | Independiente de 53 y 54. |

**Orden de rollback:**

- Con 56 aplicada, 54R se niega: primero 56R. 56R recrea las tablas vacías
  (54R las llena desde el modelo central) y los procedimientos tal como los
  deja 54.
- Para deshacer 53: primero 54R, después 53R. 53R se niega mientras algo
  dependa de 53.
- Para deshacer 51: primero 54R, después 51R. Si 52 está aplicada, también
  52R antes que 51R.

**Lo que hace 54R:**

- Escribe en `inc.UsuarioRol` el estado central de `INCIDENTES`.
- Quita las asignaciones centrales de ese módulo.
- Restaura la letra de sql/51.

**Lo que pide 53R:** confirmación explícita para descartar la bitácora central
(`rollback53_bitacora = DESCARTAR`) y para borrar las filas del directorio con
`Acceso` NULL (`rollback53_sin_acceso = BORRAR`). Quita el trigger y regresa
`Acceso` a NOT NULL.

**Despliegue:** primero 53 y 54 en la base, después el sitio. Sin ellas,
Incidentes y GLPI no dejan entrar a nadie (falla cerrado). Antes de aprobar,
correr `sql/diag/diag_autorizacion_central.sql` (solo lectura) y revisar la
conciliación.

## Agregar un módulo

1. `INSERT adm.Modulo` e `INSERT adm.RolModulo` en una migración. Desde ese
   momento solo entra el ADM global.
2. En el sitio, la puerta del módulo llama
   `AccesoModulo.De(ctx).Entra("CODIGO")`, más `AccesoAdmin.ExigirMismoOrigen`
   en las escrituras.
3. Las asignaciones se hacen con `adm.usp_Autorizacion_Asignar`.

No hay pantalla para el ADM global (directorio, ADM global, roles de
cualquier módulo). Los procedimientos existen y están probados. La pantalla
de Incidentes cubre ese módulo.
