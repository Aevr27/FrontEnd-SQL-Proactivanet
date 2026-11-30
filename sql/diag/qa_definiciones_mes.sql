/* =====================================================================================
   qa_definiciones_mes.sql  -  SOLO LECTURA.  Base: Tickets_Proactivanet
   Texto COMPLETO de las dos vistas por mes (T0d las marco NO y la salida de texto
   de SSMS las corto a ~256 caracteres). Requiere VIEW DEFINITION.

   Sale como XML (una celda clicable por vista): SSMS abre un XML completo en una
   pestana aparte, sin el corte de 65,535 caracteres de la cuadricula. Si el
   "Maximum Characters Retrieved > XML data" de SSMS esta por debajo del largo,
   subirlo a "Unlimited" (Tools > Options > Query Results > SQL Server > Results to Grid).
   La segunda consulta da largo y hash para comprobar que no se corto nada.
   ===================================================================================== */
SET NOCOUNT ON;

SELECT Vista = v.Nombre,
       Definicion = (SELECT [processing-instruction(definicion)] = OBJECT_DEFINITION(OBJECT_ID(v.Nombre))
                     FOR XML PATH(''), TYPE)
FROM (VALUES (N'dbo.vw_TicketsMesBase'), (N'dbo.vw_TBMesCAT')) AS v(Nombre);

SELECT Vista = v.Nombre,
       Existe = CASE WHEN OBJECT_ID(v.Nombre) IS NULL THEN 0 ELSE 1 END,
       Caracteres = LEN(OBJECT_DEFINITION(OBJECT_ID(v.Nombre))),
       Sha256 = CONVERT(VARCHAR(66), HASHBYTES('SHA2_256', OBJECT_DEFINITION(OBJECT_ID(v.Nombre))), 1),
       Modificada = o.modify_date
FROM (VALUES (N'dbo.vw_TicketsMesBase'), (N'dbo.vw_TBMesCAT')) AS v(Nombre)
LEFT JOIN sys.objects AS o ON o.object_id = OBJECT_ID(v.Nombre);
