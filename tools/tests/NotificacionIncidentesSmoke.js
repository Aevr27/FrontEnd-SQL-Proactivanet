// Prueba de lo puro de la notificacion para Teams: los cuatro formatos, la
// severidad, lo editado al cambiar de tipo y el HTML que se copia
// (assets/js/notificacion-incidentes.js), y los datos que salen del detalle
// (IncidentesVista.datosNotificacion). Correr: node tools/tests/NotificacionIncidentesSmoke.js
'use strict';
const path = require('path');
const raiz = path.join(__dirname, '..', '..');
require(path.join(raiz, 'assets', 'js', 'notificacion-incidentes.js'));
require(path.join(raiz, 'incidentes', 'incidentes.js'));
const N = globalThis.NotificacionIncidentes, V = globalThis.IncidentesVista;

let fallos = 0, pasados = 0;
function check(caso, esperado, obtenido) {
  const ok = JSON.stringify(esperado) === JSON.stringify(obtenido);
  if (ok) pasados++; else fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '\n  esperado=' + JSON.stringify(esperado) + '\n  obtenido=' + JSON.stringify(obtenido)));
}

// 2026-12-30 13:20 en Mexico.
const AHORA = Date.parse('2026-12-30T19:20:00Z');
const detalle = (mas) => ({
  incidente: Object.assign({
    IdIncidente: 7, Folio: 'INC-000007', Severidad: 'SEV2', Estado: 'ABIERTO', Aplicacion: 'Control M', TicketPadre: 'S2L-1001',
    Ubicacion: 'General', QuienNotifico: 'Monitoreo', Descripcion: '16 Jobs del servidor azcontrolm01 finalizan con error.',
    InicioImpactoUtc: '2026-12-30T18:50:00Z', AvisoImUtc: '2026-12-30T18:55:00Z', WarRoomUtc: '2026-12-30T19:05:00Z',
  }, mas), afectados: [],
});
const datos = (mas) => V.datosNotificacion(detalle(mas), AHORA);

// ---- los cuatro formatos, completos
check('formato Inicio', [
  '🔴 NOTIFICACION DE INICIO DE INCIDENTE', '',
  'Aplicación/Servicio: Control M', 'Ticket: S2L-1001', 'Suc/Cedis/City: General', 'Notificado por: Monitoreo',
  'Descripción: 16 Jobs del servidor azcontrolm01 finalizan con error.', '',
  'Avances:', '', '• Se da aviso al Incident Manager: 12:55hrs.', '• Se sube a WR para la revisión del incidente: 13:05hrs.', '',
  'Hora de estatus: 13:20hrs', 'Hora de próximo estatus: 30 min'].join('\n'), N.generar('INICIO', datos(), {}));
check('formato Seguimiento, con impacto y sin hora de fin', [
  '🔴 NOTIFICACION DE SEGUIMIENTO DE INCIDENTE', '',
  'Aplicación/Servicio: Control M', 'Ticket: S2L-1001', 'Suc/Cedis/City: General', 'Notificado por: Monitoreo',
  'Hora Inicio de Incidente: 12:50hrs', 'Descripción: 16 Jobs del servidor azcontrolm01 finalizan con error.', '',
  'Impacto:', '', 'Venta por hora ✅', 'Intelixión ✅', '',
  'Avances:', '', '• Se da aviso al Incident Manager: 12:55hrs.', '• Se sube a WR para la revisión del incidente: 13:05hrs.',
  '• El incidente se encuentra en monitoreo.', '',
  'Hora de estatus: 13:20hrs', 'Hora de próximo estatus: 30 min'].join('\n'),
  N.generar('SEGUIMIENTO', datos({ Estado: 'MITIGADO', ImpactoNegocio: 'Venta por hora ✅\r\nIntelixión ✅' }), {}));
const resuelto = datos({ Estado: 'RESUELTO', AvisoImUtc: null, WarRoomUtc: null, FinImpactoUtc: '2026-12-30T19:15:00Z', Solucion: 'Se reinicia el agente.\n- Los Jobs terminan bien.' });
check('formato Fin: solucion registrada como avances, sin Impacto', [
  '🔴 NOTIFICACION DE FIN DE INCIDENTE', '',
  'Aplicación/Servicio: Control M', 'Ticket: S2L-1001', 'Suc/Cedis/City: General', 'Notificado por: Monitoreo',
  'Hora Inicio de Incidente: 12:50hrs', 'Hora Fin de Incidente: 13:15hrs',
  'Descripción: 16 Jobs del servidor azcontrolm01 finalizan con error.', '',
  'Avances:', '', '• Se reinicia el agente.', '• Los Jobs terminan bien.', '',
  'Hora de estatus: 13:20hrs', 'Hora de próximo estatus: Último Estatus'].join('\n'), N.generar('FIN', resuelto, {}));
check('formato Informativo, sin severidad', [
  'ℹ️ INFORMATIVO', '',
  'Aplicación/Servicio: Control M', 'Ticket: --', 'Suc/Cedis/City: General', 'Notificado por: Monitoreo',
  'Descripción: 16 Jobs del servidor azcontrolm01 finalizan con error.', '',
  'Avances:', '', '• Sin avances registrados.', '',
  'Hora de estatus: 13:20hrs', 'Hora de próximo estatus: --'].join('\n'),
  N.generar('INFORMATIVO', datos({ Severidad: null, TicketPadre: null, AvisoImUtc: null, WarRoomUtc: null }), {}));

// ---- severidad
const titulo = (tipo, sev) => N.generar(tipo, datos({ Severidad: sev }), {}).split('\n')[0];
check('severidad -> indicador', ['🚨', '🔴', '🟡', '🟢'], ['SEV1', 'SEV2', 'SEV3', 'SEV4'].map((s) => titulo('INICIO', s).split(' ')[0]));
check('critica 🚨 igual en Inicio, Seguimiento y Fin', ['🚨 NOTIFICACION DE INICIO DE INCIDENTE', '🚨 NOTIFICACION DE SEGUIMIENTO DE INCIDENTE', '🚨 NOTIFICACION DE FIN DE INCIDENTE'],
  ['INICIO', 'SEGUIMIENTO', 'FIN'].map((t) => titulo(t, 'SEV1')));
check('resolver no cambia la severidad', '🔴', N.generar('FIN', resuelto, {}).split(' ')[0]);
check('severidad desconocida o vacia: sin indicador, no se inventa', ['NOTIFICACION DE INICIO DE INCIDENTE', 'NOTIFICACION DE INICIO DE INCIDENTE', 'NOTIFICACION DE INICIO DE INCIDENTE'],
  ['SEV9', null, 'toString'].map((s) => titulo('INICIO', s)));
check('informativo ignora la severidad', 'ℹ️ INFORMATIVO', titulo('INFORMATIVO', 'SEV1'));

// ---- tipo inicial
check('tipo por estado', ['INICIO', 'INICIO', 'SEGUIMIENTO', 'SEGUIMIENTO', 'SEGUIMIENTO', 'FIN', 'FIN', 'FIN', 'INFORMATIVO'],
  [['ABIERTO', true], ['MITIGADO', true], ['ABIERTO', false], ['EN_ATENCION', false], ['MITIGADO', false], ['RESUELTO', false], ['RESUELTO', true], ['CERRADO', false], ['CANCELADO', false]]
    .map((x) => V.tipoNotificacion(x[0], x[1])));

// ---- datos del detalle
const vacio = V.datosNotificacion({ incidente: { Severidad: 'SEV3', Estado: 'ABIERTO' } }, AHORA);
check('sin datos opcionales: "--", nada de null / undefined', [true, false, 5],
  [N.generar('INICIO', vacio, {}).startsWith('🟡 '), /null|undefined|NaN/.test(N.generar('FIN', vacio, {})), N.generar('INICIO', vacio, {}).split(': --').length - 1]);
check('Fin sin hora registrada la deja en "--"', true, N.generar('FIN', vacio, {}).includes('Hora Fin de Incidente: --'));
const lugar = (i, af) => V.datosNotificacion({ incidente: i, afectados: af }, AHORA).valores.lugar;
check('lugar: ubicacion, cantidad, tipos', ['CEDIS Monterrey', '12 sucursales', 'CEDIS, 1 sucursal', 'City Club, Sucursales', ''],
  [lugar({ Ubicacion: 'CEDIS Monterrey' }, [{ Tipo: 'CEDIS' }]), lugar({ CantidadSucursales: 12 }, [{ Tipo: 'SUCURSAL' }]),
    lugar({ CantidadSucursales: 1 }, [{ Tipo: 'CEDIS' }, { Tipo: 'SUCURSAL' }]), lugar({}, [{ Tipo: 'CITY_CLUB' }, { Tipo: 'SUCURSAL' }]), lugar({}, [])]);
check('hora de otro dia (de Mexico) lleva la fecha', '29/12/2026 23:30hrs', datos({ InicioImpactoUtc: '2026-12-30T05:30:00Z' }).valores.inicio);

// ---- editar y cambiar de tipo
let d = datos();
let t = N.generar('INICIO', d, {}).replace('• Se sube a WR', '• Se escala con SQL.\n• Se sube a WR').replace('Ticket: S2L-1001', 'Ticket: S2L-2002');
let c = N.cambiosDe('INICIO', d, {}, t);
check('solo cuenta lo editado', ['avances', 'ticket'], Object.keys(c).sort());
let s = N.generar('SEGUIMIENTO', d, c);
check('lo editado pasa al otro tipo; el titulo es el del tipo, con la misma severidad', [true, true, '🔴 NOTIFICACION DE SEGUIMIENTO DE INCIDENTE'],
  [s.includes('• Se escala con SQL.\n• Se sube a WR'), s.includes('Ticket: S2L-2002'), s.split('\n')[0]]);
check('sin editar no hay cambios, en ningun tipo', [{}, {}, {}, {}], Object.keys(N.PLANTILLAS).map((k) => N.cambiosDe(k, d, {}, N.generar(k, d, {}))));
c = N.cambiosDe('SEGUIMIENTO', d, {}, N.generar('SEGUIMIENTO', d, {}).replace('SEGUIMIENTO', 'SEGUIMIENTO URGENTE'));
check('titulo editado: vale en su tipo y no en otro', [true, '🔴 NOTIFICACION DE FIN DE INCIDENTE'],
  [N.generar('SEGUIMIENTO', d, c).includes('URGENTE'), N.generar('FIN', d, c).split('\n')[0]]);
const rara = datos({ Descripcion: 'Falla general.\nImpacto: cajas lentas' });
check('una descripcion con "Impacto:" no se toma como edicion', {}, N.cambiosDe('INICIO', rara, {}, N.generar('INICIO', rara, {})));
c = N.cambiosDe('INICIO', d, {}, N.generar('INICIO', d, {}).replace(/Avances:[\s\S]*(?=Hora de estatus)/, ''));
check('una seccion borrada no regresa al cambiar de tipo', [null, false], [c.avances, N.generar('SEGUIMIENTO', d, c).includes('Avances:')]);

// ---- impacto
const conI = datos({ ImpactoNegocio: 'Venta por hora ✅' });
const base = N.generar('SEGUIMIENTO', conI, {});
const sinI = N.conImpacto(base, false);
check('quitar y poner Impacto no toca lo demas', [false, true, true], [N.llevaImpacto(sinI), sinI.includes('Avances:'), N.conImpacto(sinI, true, 'Venta por hora ✅') === base]);
check('Impacto sin dato registrado: seccion para escribir', true, N.conImpacto(N.generar('FIN', d, {}), true, '').includes('Impacto:\n\n• \n\nAvances:'));
check('Impacto quitado sigue quitado al cambiar de tipo', false, N.llevaImpacto(N.generar('FIN', conI, N.cambiosDe('SEGUIMIENTO', conI, {}, sinI))));

// ---- el incidente cambio en la base
c = N.cambiosVigentes({ avances: '• Se escala con SQL.', ticket: 'X', impacto: 'viejo' }, d, datos({ Solucion: 'Se reinicia.', ImpactoNegocio: 'nuevo' }));
check('avances escritos se conservan y se suman los nuevos; lo demas sale de lo registrado', { avances: '• Se escala con SQL.\n• Se reinicia.' }, c);

// ---- HTML
check('HTML: titulo y etiquetas en negritas, saltos, escape', '<div><strong>🚨 TITULO</strong><br><br><strong>Ticket:</strong> &lt;b&gt;1 &amp; 2<br><strong>Avances:</strong><br><br>• uno: dos<br>&nbsp; sangria</div>',
  N.aHtml('🚨 TITULO\n\nTicket: <b>1 & 2\nAvances:\n\n• uno: dos\n  sangria'));

console.log(fallos ? 'FALLOS ' + fallos : 'OK ' + pasados);
process.exit(fallos ? 1 : 0);
