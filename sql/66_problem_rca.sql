/* =========================================================================
   sql/66_problem_rca.sql - "¿Cuenta con RCA?" de los Problem (prefijo PRB):
   Si / No en dbo.Problem.RCA y, con No, el motivo opcional en una columna
   nueva, dbo.Problem.RCA_Explicacion.          ROLLBACK: _rollback.sql

   ESTADO: PROPUESTA PARA REVISION. NO EJECUTADA EN QA NI APROBADA.
   Solo se corrio en bases DESECHABLES de LocalDB (GestionAdminPrueba_*,
   tools/tests/ProblemRcaSqlLocalDbSmoke.cs).
   Antes: sql/diag/diag_66_problem_rca.sql (solo lectura) en QA.

   DECISIONES (2026-12-10, con el usuario)
     - La columna del Si / No es la que YA existe, dbo.Problem.RCA
       nvarchar(50) (esquema de QA del 2026-10-13; no hay otra columna de
       RCA). No se crea tabla de RCA ni otra columna para el Si / No.
     - Solo los Problem: Prefijo = 'PRB' (TiposSolicitud.PrefijoProblem).
     - Abierto = Estado distinto de 'Cerrado' (sin mayusculas, acentos ni
       espacios de mas; NULL cuenta como abierto). Es la regla de Cerrado de
       la edicion de Admin (PlanGestionAdmin.EstadoCerrado, sql/40), no los
       tres estados "activos" de Experiencia.
     - Guardar protege la iniciativa frente al cargador del Excel
       (adm.IniciativaProtegida, como Modificar): hoy el cargador no corre,
       pero su UPDATE pisaria RCA con lo del Excel si volviera a correr.

   QUE CAMBIA (una transaccion)
     dbo.Problem + RCA_Explicacion nvarchar(2000) NULL, sin valor por
       omision: las filas existentes quedan EXACTAMENTE igual (NULL).
     + adm.usp_Problem_GuardarRca  (nuevo)
     NO cambia: RCA ni ninguna otra columna, los procedimientos de Crear /
       Aprobar (el sitio llama a GuardarRca en la MISMA transaccion que
       ellos), triggers, permisos (EXECUTE sobre adm cubre el nuevo; escribe
       dbo.Problem e adm.IniciativaProtegida por encadenamiento de
       propietario, como Modificar).

   adm.usp_Problem_GuardarRca @Usuario, @Codigo, @Rca ('Si' | 'No'),
     @Explicacion, @Cambio OUTPUT
     Con Si la explicacion se guarda NULL: es el motivo de NO tenerlo.
     Sin cambio real (mismo RCA y misma explicacion, comparacion binaria):
     no escribe ni sella, @Cambio = 0. Con cambio: UPDATE de las DOS
     columnas y sello de adm.IniciativaProtegida (UltimoCambio*, sql/23; si
     no estaba protegida, fila MODIFICACION), con la fila de dbo.Problem
     bloqueada (UPDLOCK, HOLDLOCK) y el candado 'adm.proteccion' en Shared,
     el mismo orden que Modificar.
     Se puede llamar dentro de la transaccion de quien llama (Aprobar y
     crear, Crear): su BEGIN TRAN / COMMIT quedan anidados y un error hace
     ROLLBACK de TODO, como adm.usp_GestionAdmin_Crear dentro de
     _AprobarYCrear (sql/32).

   ERRORES
     51801 sin usuario
     51802 RCA distinto de Si / No
     51803 explicacion de mas de 2000 caracteres
     51804 la iniciativa no existe
     51805 no es Problem (Prefijo <> PRB)
     51806 el Problem esta Cerrado
     51807 el candado del cargador no se obtuvo a tiempo

   QUIEN PUEDE: que sea ADM lo decide el handler (AccesoAdmin.ExigirAdm);
     @Usuario lo pone el servidor (AccesoAdmin.IdentidadEscritura). Lo de
     abierto y Problem lo decide AQUI, con la fila bloqueada: el navegador
     no cuenta.

   PRECONDICION (si no se cumple, ROLLBACK y no toca nada)
     dbo.Problem con RCA de texto; SIN RCA_Explicacion ni otra columna cuyo
     nombre tenga "RCA" (algo equivalente ya existiria: se revisa a mano);
     adm.IniciativaProtegida con UltimoCambioUtc / UltimoCambioUsuario
     (sql/23); sin el procedimiento.
   POSTCONDICION (si no, ROLLBACK de todo)
     columna nvarchar(2000) NULL, procedimiento con su huella, QUOTED_
     IDENTIFIER / ANSI_NULLS ON, mismas filas y misma huella de
     (Codigo, RCA, Estado) que antes, RCA_Explicacion NULL en todas.

   COMO CORRERLO (solo con OK explicito de este script)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'66';
     y el script completo (sqlcmd -b -I, o SSMS con el script entero).
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'66'
BEGIN
    RAISERROR (N'Migracion 66 SIN APROBAR: declara aprobar_migracion = 66 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @tipoRca sysname = (SELECT TYPE_NAME(c.system_type_id) FROM sys.columns AS c
                            WHERE c.object_id = OBJECT_ID(N'dbo.Problem', N'U') AND c.name = N'RCA');
DECLARE @otras int = (SELECT COUNT(*) FROM sys.columns AS c
                      WHERE c.object_id = OBJECT_ID(N'dbo.Problem', N'U') AND c.name <> N'RCA'
                        AND c.name LIKE N'%RCA%');
DECLARE @sello int = (SELECT COUNT(*) FROM sys.columns AS c
                      WHERE c.object_id = OBJECT_ID(N'adm.IniciativaProtegida', N'U')
                        AND c.name IN (N'UltimoCambioUtc', N'UltimoCambioUsuario'));
IF @tipoRca IS NULL OR @tipoRca NOT IN (N'nvarchar', N'varchar', N'nchar', N'char')
   OR @otras > 0 OR @sello <> 2
   OR OBJECT_ID(N'adm.usp_Problem_GuardarRca', N'P') IS NOT NULL
BEGIN
    ROLLBACK;
    IF OBJECT_ID(N'adm.usp_Problem_GuardarRca', N'P') IS NOT NULL
        RAISERROR (N'Migracion 66: ya aplicada (existe adm.usp_Problem_GuardarRca). No se toca nada.', 16, 1);
    ELSE IF @otras > 0
        RAISERROR (N'Migracion 66: dbo.Problem ya tiene %d columna(s) con RCA en el nombre ademas de RCA (puede existir algo equivalente). Revisa sql/diag/diag_66_problem_rca.sql. No se toca nada.', 16, 1, @otras);
    ELSE IF @tipoRca IS NULL
        RAISERROR (N'Migracion 66: dbo.Problem no tiene la columna RCA. No se toca nada.', 16, 1);
    ELSE IF @tipoRca NOT IN (N'nvarchar', N'varchar', N'nchar', N'char')
        RAISERROR (N'Migracion 66: dbo.Problem.RCA no es de texto. No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 66: falta sql/23 (UltimoCambioUtc / UltimoCambioUsuario en adm.IniciativaProtegida). No se toca nada.', 16, 1);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 66: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* Foto de lo que NO debe cambiar (se compara en la postcondicion). */
IF OBJECT_ID('tempdb..#antes66') IS NOT NULL DROP TABLE #antes66;
SELECT Filas = COUNT_BIG(*),
       Huella = CHECKSUM_AGG(BINARY_CHECKSUM(Codigo, RCA, Estado))
INTO #antes66
FROM dbo.Problem;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 66: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 1. Columna ---------- */
ALTER TABLE dbo.Problem ADD RCA_Explicacion nvarchar(2000) NULL;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 66: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 2. adm.usp_Problem_GuardarRca ---------- */
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE PROCEDURE adm.usp_Problem_GuardarRca
    @Usuario     nvarchar(256),
    @Codigo      nvarchar(100),
    @Rca         nvarchar(10),
    @Explicacion nvarchar(4000) = NULL,
    @Cambio      bit = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    SET @Cambio = 0;
    SET @Usuario = NULLIF(LTRIM(RTRIM(@Usuario)), N'');
    SET @Codigo = NULLIF(LTRIM(RTRIM(@Codigo)), N'');
    SET @Rca = LTRIM(RTRIM(@Rca));
    SET @Explicacion = NULLIF(LTRIM(RTRIM(@Explicacion)), N'');
    IF @Usuario IS NULL THROW 51801, N'Falta el usuario autenticado: no se guarda nada sin atribucion.', 1;
    -- Se guarda siempre la misma grafia, la que ya usa la columna.
    SET @Rca = CASE WHEN @Rca COLLATE Latin1_General_CI_AI = N'Si' THEN N'Si'
                    WHEN @Rca COLLATE Latin1_General_CI_AI = N'No' THEN N'No' END;
    IF @Rca IS NULL THROW 51802, N'El RCA tiene que ser Si o No.', 1;
    IF @Rca = N'Si' SET @Explicacion = NULL;
    IF LEN(@Explicacion) > 2000 THROW 51803, N'El motivo pasa de 2000 caracteres.', 1;

    BEGIN TRY
        BEGIN TRAN;
            -- Como Modificar: el candado del cargador antes de bloquear la fila.
            DECLARE @rcProt int;
            EXEC @rcProt = sp_getapplock @Resource = N'adm.proteccion', @LockMode = 'Shared',
                                         @LockOwner = 'Transaction', @LockTimeout = 15000;
            IF @rcProt < 0 THROW 51807, N'La carga del Excel esta corriendo y no termino a tiempo. Intenta de nuevo.', 1;

            DECLARE @prefijo nvarchar(10), @estado nvarchar(100), @rcaAntes nvarchar(50), @explicacionAntes nvarchar(2000);
            SELECT @prefijo = p.Prefijo, @estado = p.Estado, @rcaAntes = p.RCA, @explicacionAntes = p.RCA_Explicacion
            FROM dbo.Problem AS p WITH (UPDLOCK, HOLDLOCK)
            WHERE p.Codigo = @Codigo;
            IF @@ROWCOUNT = 0 THROW 51804, N'La iniciativa no existe.', 1;
            IF ISNULL(UPPER(LTRIM(RTRIM(@prefijo))), N'') <> N'PRB'
                THROW 51805, N'Solo los Problem (PRB) registran RCA.', 1;
            IF LTRIM(RTRIM(ISNULL(@estado, N''))) COLLATE Latin1_General_CI_AI = N'Cerrado' COLLATE Latin1_General_CI_AI
                THROW 51806, N'El Problem esta Cerrado: su RCA ya no se modifica.', 1;

            -- Binario: "si" -> "Si" tambien es cambio (se corrige la grafia).
            IF ISNULL(CONVERT(varbinary(max), @rcaAntes), 0x) <> CONVERT(varbinary(max), @Rca)
               OR ISNULL(CONVERT(varbinary(max), @explicacionAntes), 0x) <> ISNULL(CONVERT(varbinary(max), @Explicacion), 0x)
               OR (@explicacionAntes IS NULL AND @Explicacion IS NOT NULL)
               OR (@explicacionAntes IS NOT NULL AND @Explicacion IS NULL)
            BEGIN
                UPDATE dbo.Problem SET RCA = @Rca, RCA_Explicacion = @Explicacion WHERE Codigo = @Codigo;
                UPDATE adm.IniciativaProtegida
                   SET UltimoCambioUtc = SYSUTCDATETIME(), UltimoCambioUsuario = @Usuario
                 WHERE Codigo = @Codigo;
                IF @@ROWCOUNT = 0
                    INSERT adm.IniciativaProtegida (Codigo, Motivo, Usuario, UltimoCambioUtc, UltimoCambioUsuario)
                    VALUES (@Codigo, 'MODIFICACION', @Usuario, SYSUTCDATETIME(), @Usuario);
                SET @Cambio = 1;
            END;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @Cambio = 0;
        THROW;
    END CATCH;
END;
GO
IF @@TRANCOUNT = 0 BEGIN RAISERROR (N'Migracion 66: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- 3. Postcondicion ---------- */
DECLARE @h66 varbinary(32) = HASHBYTES('SHA2_256', REPLACE(REPLACE(REPLACE(REPLACE(
            OBJECT_DEFINITION(OBJECT_ID(N'adm.usp_Problem_GuardarRca', N'P')),
            N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N''));
IF @h66 = 0xF8F926F9B572079779D493CB50C4577037255BA2D226469705B8199D8876B7B0 -- huella:adm.usp_Problem_GuardarRca
   AND EXISTS (SELECT 1 FROM sys.columns AS c
               WHERE c.object_id = OBJECT_ID(N'dbo.Problem', N'U') AND c.name = N'RCA_Explicacion'
                 AND TYPE_NAME(c.system_type_id) = N'nvarchar' AND c.max_length = 4000 AND c.is_nullable = 1
                 AND c.default_object_id = 0 AND c.is_computed = 0)
   AND EXISTS (SELECT 1 FROM sys.sql_modules WHERE object_id = OBJECT_ID(N'adm.usp_Problem_GuardarRca', N'P')
               AND uses_quoted_identifier = 1 AND uses_ansi_nulls = 1)
   AND (SELECT COUNT(*) FROM sys.parameters WHERE object_id = OBJECT_ID(N'adm.usp_Problem_GuardarRca', N'P')) = 5
   AND NOT EXISTS (SELECT 1 FROM dbo.Problem WHERE RCA_Explicacion IS NOT NULL)
   AND EXISTS (SELECT 1 FROM #antes66 AS a
               WHERE a.Filas = (SELECT COUNT_BIG(*) FROM dbo.Problem)
                 AND ISNULL(a.Huella, 0) = ISNULL((SELECT CHECKSUM_AGG(BINARY_CHECKSUM(Codigo, RCA, Estado)) FROM dbo.Problem), 0))
BEGIN
    COMMIT;
    SELECT Migracion = N'66', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    RAISERROR (N'Migracion 66: columna, procedimiento o filas no quedaron como se esperaba; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
