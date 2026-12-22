// Respuesta inventada de analisis.ashx?accion=ehub, para AnalisisEhubSmoke.js y
// AnalisisEhubHeadlessSmoke.js. Las columnas son las de AnalisisQueries.EHUB_EVENTO.
'use strict';
var COLUMNAS = ['Clave', 'Fuente', 'Inicio', 'Minutos', 'MinutosDe', 'Mes', 'Clase', 'Parte', 'Causa', 'Detalle', 'Lado', 'LadoDe',
  'QuePaso', 'Severidad', 'Aplicacion', 'Emisor', 'Tickets', 'Tiendas', 'TicketPadre', 'Problem', 'Capturado',
  'Transacciones', 'Sla', 'Rca', 'Doble'];
function evento(o) {
  o.Mes = o.Inicio.slice(0, 7);
  return COLUMNAS.map(function (c) { return o[c] == null ? null : String(o[c]); });
}
function falla(clave, inicio, minutos, parte, causa, detalle, mas) {
  return evento(Object.assign({ Clave: clave, Fuente: 'IM', Inicio: inicio, Minutos: minutos, Clase: 'Falla', Parte: parte, Causa: causa,
    Detalle: detalle, Lado: 'Sin confirmar', Severidad: 'S2', Aplicacion: 'Ehub', Tickets: 3, Tiendas: 2, Capturado: 0, Doble: 0 }, mas));
}
module.exports = {
  servicio: 'ehub', desde: '2026-10-01', hasta: '2026-11-30',
  bloques: {
    parametros: { columnas: ['Clave', 'Valor'], filas: [['UltimoCalculo', '2026-12-01 05:10:00'], ['UltimoIntentoEstado', 'ok']] },
    eventos: { columnas: COLUMNAS, filas: [
      // Se enciman 30 min en la misma parte: 60 + 60 cuentan 90.
      falla('INC-1', '2026-10-05 10:00:00', 60, 'Tarjetas', 'Balanceador F5', 'Nodo', { Severidad: 'S1', Problem: 'PRB-9' }),
      falla('INC-2', '2026-10-05 10:30:00', 60, 'Tarjetas', 'Balanceador F5', 'Certificado'),
      falla('INC-3', '2026-11-08 09:00:00', 120, 'Remesas', 'Por confirmar', null),
      falla('INC-4', '2026-11-09 09:00:00', 30, 'Remesas', 'Banco o proveedor', 'Enlace',
            { Lado: 'Proveedor', LadoDe: 'Confirmada', Capturado: 1, QuePaso: 'password=Hola123 <b>x</b>', Sla: 'NO_CUMPLIO', Rca: 'SOLICITADO' }),
      falla('INC-1B', '2026-10-05 10:00:00', 60, 'Tarjetas', 'Balanceador F5', 'Nodo', { Doble: 1 }),
      evento({ Clave: 'AV-1', Fuente: 'IM', Inicio: '2026-11-10 08:00:00', Clase: 'Aviso', Parte: 'Tarjetas', Emisor: 'Banco de prueba', Tickets: 1, Doble: 0 })] },
    problems: { columnas: ['Codigo', 'Prefijo', 'Estado', 'Creacion', 'Solucion', 'Cierre', 'Corte', 'CambiosFechaSolucion', 'Parte', 'Categoria'], filas: [
      ['PRB-9', 'PRB', 'Abierto', '2026-10-06', '2026-11-01', null, '2026-12-01', '2', 'Tarjetas', 'Cat A'],
      ['PRB-9', 'PRB', 'Abierto', '2026-10-06', '2026-11-01', null, '2026-12-01', '2', 'Remesas', 'Cat B'],
      ['PRB-8', 'PRB', 'Cerrado', '2026-10-01', null, '2026-10-20', '2026-12-01', '0', 'Tarjetas', 'Cat A']] }
  }
};
