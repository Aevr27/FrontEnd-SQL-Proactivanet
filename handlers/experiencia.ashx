<%@ WebHandler Language="C#" Class="Experiencia" %>

// Endpoint del Tablero de Experiencia al Usuario (experiencia/experiencia.js).
//
// Devuelve, en una sola respuesta, el mismo objeto que antes venia congelado
// en experiencia/data/experiencia.mock.json. Toda la logica de consulta y
// ensamblado vive en App_Code/ExperienciaQueries.cs; aqui solo se leen los
// parametros, se serializa y se traducen los errores.
//
// Parametros (opcional):
//
//     anio=2026     año que acota las vistas por mes. Por omision, el actual.
//                   Las vistas por slot son ventanas relativas de 30 dias y
//                   no dependen de este valor.
//
// El detalle de tickets del boton "Descargar Tickets" no sale de aqui: lo
// sirve handlers/experiencia_exportar.ashx, ya filtrado por periodo y dueños.
//
// POR QUE NO USA DashboardHandler.Responder
// -----------------------------------------
// Ese helper serializa con un JavaScriptSerializer por omision, y su
// MaxJsonLength son 2 MB. Este payload los pasa (el mock, con el mismo
// contenido, ya pesa 1.6 MB y crece con cada mes de tickets), y al pasarse
// la serializacion truena con "Error during serialization or
// deserialization using the JSON JavaScriptSerializer", que en el navegador
// se ve como un 500 sin explicacion. Subir el tope aqui deja intacto el
// comportamiento del resto de los handlers, que no lo necesitan; el formato
// del error ({error, tipo} con HTTP 500) es el mismo a proposito, porque es
// el que ya entiende el cargador de experiencia.js.

using System;
using System.Collections.Generic;
using System.Web;
using System.Web.Script.Serialization;

/* Un error sale como {error, tipo} con el texto saneado de
   DashboardHandler.MensajeSeguro (ManejadorConsulta): ni la traza, ni la
   cadena de conexion, ni el mensaje crudo de SQL Server salen del servidor.
   experiencia.js lee "error" para caer al mock. */
public class Experiencia : ManejadorConsulta
{
    protected override string Origen { get { return "experiencia.ashx"; } }

    protected override void Atender(HttpContext context, JavaScriptSerializer serializador)
    {
        // Tiempos por paso en Server-Timing, solo con la llave de Web.config
        // Y ?diag=1 (DiagnosticoTiempos). Apagado, el cuerpo y los
        // encabezados son los de siempre; encendido, el cuerpo tambien.
        var diag = DiagnosticoTiempos.Desde(context.Request, ExperienciaQueries.LLAVE_DIAGNOSTICO);

        var anio = DashboardParams.Entero(context.Request, "anio", DashboardDataInfo.HoyEnPresentacion().Year);

        var salida = ExperienciaQueries.Construir(anio, diag);
        var cuerpo = diag.Serializar(serializador, salida);
        diag.Poner(context.Response);
        CompresionRespuesta.EscribirJson(context, cuerpo);
    }
}
