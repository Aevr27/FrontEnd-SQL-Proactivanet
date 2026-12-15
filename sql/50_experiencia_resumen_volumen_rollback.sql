/* =====================================================================================
   50_experiencia_resumen_volumen_rollback.sql - GENERADO (prototipo_resumen, historial git 8eb0059).
   NO APLICADO. Quita TODO lo de 50_experiencia_resumen_volumen.sql y nada mas: no toca
   dbo.Tickets ni ningun objeto existente. El sitio, sin usp_Exp_ResumenVigente, lee
   en vivo (el procedimiento no existe: error 2812). Se puede correr dos veces.
   ===================================================================================== */
IF DB_NAME() NOT LIKE N'ResumenProto[_]%'
   AND ISNULL(CONVERT(nvarchar(10), SESSION_CONTEXT(N'aprobar_resumen')), N'') <> N'si'
BEGIN
    RAISERROR (N'50_experiencia_resumen_volumen_rollback.sql SIN APROBAR: fuera de una base ResumenProto_ hay que declarar aprobar_resumen = si.', 16, 1);
    SET NOEXEC ON;
END;
GO
DROP PROCEDURE IF EXISTS dbo.usp_Exp_ResumenVigente;
DROP PROCEDURE IF EXISTS dbo.usp_Exp_VerificarResumen;
DROP PROCEDURE IF EXISTS dbo.usp_Exp_CalcularResumenVolumen;
DROP FUNCTION IF EXISTS dbo.fn_Exp_DefinicionesDistintas;
DROP FUNCTION IF EXISTS dbo.fn_Exp_SelloLigero;
DROP FUNCTION IF EXISTS dbo.fn_Exp_FirmaTickets;
DROP TABLE IF EXISTS dbo.ExpResumenDia;
DROP TABLE IF EXISTS dbo.ExpResumenCategoria;
DROP TABLE IF EXISTS dbo.ExpResumenPublicado;
DROP TABLE IF EXISTS dbo.ExpResumenDefinicion;
DROP TABLE IF EXISTS dbo.ExpResumenGeneracion;
