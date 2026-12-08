/* =========================================================================
   sql/58_incidentes_historico_indicadores.sql - indicadores (KPIs) del
   historico del Excel (crit.Incidente), para sumarlos a los capturados en
   el modulo en la vista En vivo.
                         ROLLBACK: 58_incidentes_historico_indicadores_rollback.sql

   ESTADO: APLICADA el 2026-12-08 en Tickets_Proactivanet (AZVMBDCENTRALQA),
   que es la base que usa el sitio (no hay otro ambiente); segun el usuario,
   salida no guardada. El usuario reviso los KPIs en el sitio: correctos.
   Antes solo se corrio en bases DESECHABLES de LocalDB (GestionAdminPrueba_*):
   IncidentesHistoricoCentralSqlLocalDbSmoke.

   QUE CREA (una transaccion; 0 tablas, 0 datos, sin GRANT: el EXECUTE de
   sql/51P cubre el esquema inc)
     inc.usp_Historico_Indicadores @Actor, @Ahora -> UNA fila:
       Activos       Estado "Pendiente"
       Criticos      Pendiente y Severidad S1
       Altos         Pendiente y Severidad S2
       Resueltos7    Estado "Resuelto" con FechaFin en los 7 dias antes de @Ahora
       Resueltos30   lo mismo en 30 dias (base del promedio)
       ResolucionMin promedio de DuracionMin de esos Resueltos30 (NULL si no hay)
     Solo filas no anuladas. Estado y Severidad se comparan sin espacios ni
     mayusculas: son texto del Excel (Listas!C2:C7 y D2:D5).

   @Ahora: la hora de Mexico la pone el sitio. Se asume que las fechas del
   Excel son hora de Mexico sin zona (el reloj de crit no esta verificado;
   ver App_Code/IncidentesHistorico.cs); comparar contra SYSDATETIME() del
   servidor (UTC) correria la ventana seis horas.

   Mismo acceso que el resto del historico: cualquier rol del modulo
   (51601 sin rol). Sin restringidos: el historico no los tiene.

   REQUISITOS
     - inc.tvf_Acceso con su columna Rol (sql/51 o sql/54).
     - crit.Incidente con Estado, Severidad, FechaFin, DuracionMin y Anulado.
     - inc.usp_Historico_Indicadores no existe.
   ORDEN DE DESPLIEGUE: indiferente. El sitio que lo usa, sin esta migracion,
   sigue mostrando solo los capturados y avisa que faltan los del Excel.

   COMO CORRERLO (solo con OK)
       EXEC sys.sp_set_session_context N'aprobar_migracion', N'58';
     y el script completo.
   ========================================================================= */
IF DB_NAME() NOT LIKE N'GestionAdminPrueba[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_migracion')), N'') <> N'58'
BEGIN
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 58 SIN APROBAR: declara aprobar_migracion = 58 en esta sesion.', 16, 1);
    SET NOEXEC ON;
END;
GO
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @existe int = CASE WHEN OBJECT_ID(N'inc.usp_Historico_Indicadores') IS NULL THEN 0 ELSE 1 END;
DECLARE @rol int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'inc.tvf_Acceso', N'IF') AND name = N'Rol');
DECLARE @columnas int = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'crit.Incidente', N'U')
                         AND name IN (N'Estado', N'Severidad', N'FechaFin', N'DuracionMin', N'Anulado'));
IF @existe = 1 OR @rol <> 1 OR @columnas <> 5
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    IF @existe = 1
        RAISERROR (N'Migracion 58: inc.usp_Historico_Indicadores ya existe. No se toca nada.', 16, 1);
    ELSE IF @rol <> 1
        RAISERROR (N'Migracion 58: inc.tvf_Acceso no existe o no devuelve Rol. No se toca nada.', 16, 1);
    ELSE
        RAISERROR (N'Migracion 58: a crit.Incidente le faltan columnas (%d de 5). No se toca nada.', 16, 1, @columnas);
    SET NOEXEC ON;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 58: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
CREATE PROCEDURE inc.usp_Historico_Indicadores
    @Actor nvarchar(4000),
    @Ahora datetime2(0)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inc.tvf_Acceso(@Actor))
        THROW 51601, N'Tu cuenta no tiene un rol activo en Gestion de incidentes.', 1;
    IF @Ahora IS NULL
        THROW 51643, N'Falta la hora de referencia.', 1;
    DECLARE @hace7 datetime2(0) = DATEADD(DAY, -7, @Ahora), @hace30 datetime2(0) = DATEADD(DAY, -30, @Ahora);

    -- Agregado sin GROUP BY: siempre UNA fila, tambien sin registros.
    SELECT Activos       = ISNULL(SUM(CASE WHEN x.Estado = N'PENDIENTE' THEN 1 ELSE 0 END), 0),
           Criticos      = ISNULL(SUM(CASE WHEN x.Estado = N'PENDIENTE' AND x.Severidad = N'S1' THEN 1 ELSE 0 END), 0),
           Altos         = ISNULL(SUM(CASE WHEN x.Estado = N'PENDIENTE' AND x.Severidad = N'S2' THEN 1 ELSE 0 END), 0),
           Resueltos7    = ISNULL(SUM(CASE WHEN x.Estado = N'RESUELTO' AND x.FechaFin > @hace7 AND x.FechaFin <= @Ahora THEN 1 ELSE 0 END), 0),
           Resueltos30   = ISNULL(SUM(CASE WHEN x.Resuelto30 = 1 THEN 1 ELSE 0 END), 0),
           ResolucionMin = AVG(CASE WHEN x.Resuelto30 = 1 THEN CONVERT(decimal(12, 2), x.DuracionMin) END)
    FROM (SELECT Estado = UPPER(LTRIM(RTRIM(i.Estado))), Severidad = UPPER(LTRIM(RTRIM(i.Severidad))), i.FechaFin,
                 i.DuracionMin,
                 -- Sin duracion o negativa (fin antes del inicio en el Excel) no entra al promedio ni a su conteo.
                 Resuelto30 = CASE WHEN UPPER(LTRIM(RTRIM(i.Estado))) = N'RESUELTO' AND i.FechaFin > @hace30 AND i.FechaFin <= @Ahora
                                        AND i.DuracionMin >= 0 THEN 1 ELSE 0 END
          FROM crit.Incidente AS i
          WHERE i.Anulado = 0) AS x;
END;
GO
IF @@TRANCOUNT = 0 BEGIN EXEC sys.sp_set_session_context N'aprobar_migracion', NULL; RAISERROR (N'Migracion 58: transaccion cerrada.', 16, 1); SET NOEXEC ON; END;
GO
/* ---------- Postcondicion ---------- */
IF OBJECT_ID(N'inc.usp_Historico_Indicadores', N'P') IS NOT NULL
   AND (SELECT COUNT(*) FROM sys.parameters WHERE object_id = OBJECT_ID(N'inc.usp_Historico_Indicadores')) = 2
BEGIN
    COMMIT;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    SELECT Migracion = N'58', Resultado = 'APLICADA';
END
ELSE
BEGIN
    ROLLBACK;
    EXEC sys.sp_set_session_context N'aprobar_migracion', NULL;
    RAISERROR (N'Migracion 58: el procedimiento no quedo como se esperaba; ROLLBACK de todo.', 16, 1);
END;
GO
SET NOEXEC OFF;
GO
