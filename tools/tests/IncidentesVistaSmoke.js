// Prueba de lo puro de incidentes/incidentes.js (IncidentesVista): fechas en
// hora de Mexico sin importar la zona de esta maquina, consulta de filtros,
// clases de severidad, aviso critico y lo del historico (fechas sin zona,
// periodo, paginas, textos). Correr: node tools/tests/IncidentesVistaSmoke.js
'use strict';
const path = require('path');
require(path.join(__dirname, '..', '..', 'incidentes', 'incidentes.js'));
const V = globalThis.IncidentesVista;

let fallos = 0, pasados = 0;
function check(caso, esperado, obtenido) {
  const ok = JSON.stringify(esperado) === JSON.stringify(obtenido);
  if (ok) pasados++; else fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '  esperado=' + JSON.stringify(esperado) + '  obtenido=' + JSON.stringify(obtenido)));
}

check('fecha UTC -> Mexico (cruza dia)', '31/12/2025 20:30', V.fechaHora('2026-01-01T02:30:00Z'));
check('fecha sin Z no se adivina', '—', V.fechaHora('2026-01-01T02:30:00'));
check('fecha nula', '—', V.fechaHora(null));
check('fecha basura', '—', V.fechaHora('ayerZ'));
check('consulta vacia', '', V.consulta({ severidades: [], estados: [], categorias: [], desde: '', hasta: '' }));
check('consulta completa y codificada', 'severidad=SEV1%2CSEV2&estado=EN_ATENCION&categoria=BASE_DATOS&desde=2026-01-01&hasta=2026-01-31',
  V.consulta({ severidades: ['SEV1', 'SEV2'], estados: ['EN_ATENCION'], categorias: ['BASE_DATOS'], desde: '2026-01-01', hasta: '2026-01-31' }));
check('clase SEV1', 'inc-sev inc-sev-1', V.claseSeveridad('SEV1'));
check('clase rara sin nivel', 'inc-sev', V.claseSeveridad('SEV1" onmouseover="x'));
check('estado activo', [true, true, true, false, false, false], ['ABIERTO', 'EN_ATENCION', 'MITIGADO', 'RESUELTO', 'CERRADO', 'CANCELADO'].map(V.activo));
// sql/69: los rotulos del formulario; los codigos viejos se muestran como la lista unica.
check('estado texto', ['En curso', 'En curso', 'En monitoreo', 'Resuelto', 'Resuelto', 'Cancelado'],
  ['ABIERTO', 'EN_ATENCION', 'MITIGADO', 'RESUELTO', 'CERRADO', 'CANCELADO'].map(V.estadoTexto));
check('cancelado: codigo o rotulo', [true, true, false, false], ['CANCELADO', 'Cancelado', 'RESUELTO', null].map(V.cancelado));
check('UTC -> datetime-local de Mexico', ['2025-12-31T20:30', '', ''],
  [V.utcALocal('2026-01-01T02:30:00Z'), V.utcALocal('2026-01-01T02:30:00'), V.utcALocal(null)]);
check('cambios: solo lo distinto; vacio = null; lados no cuentan',
  JSON.stringify({ ESTADO: 'CANCELADO', FIN: null }),
  JSON.stringify(V.cambiosEdicion({ ESTADO: 'ABIERTO', TITULO: 'a', FIN: '2026-01-01T10:00', X: null },
                                  { ESTADO: 'CANCELADO', TITULO: ' a ', FIN: '', X: '' })));
check('cambios: nada distinto = null', null, V.cambiosEdicion({ A: '1' }, { A: '1' }));
check('mensaje sin respuesta del servidor', 'No hubo respuesta del servidor. Revisa tu conexión e intenta de nuevo.', V.mensajeHttp(0));
check('mensaje 502 en español', true, /error 502/.test(V.mensajeHttp(502)) && !/HTTP/.test(V.mensajeHttp(502)));
check('Excel: Notificado en lugar de Bitacora IM', ['Notificado / Enterado', 'Sí', 'No', 'No'],
  [V.columnasExcel(true).filter(function (c) { return c[1] === 'Notificado'; })[0][0]].concat(
    [true, false, null].map(function (v) {
      return V.filaExcelHistorico({ Notificado: v }, V.columnasExcel(true).filter(function (c) { return c[1] === 'Notificado'; }))[0];
    })));
check('entero', ['3', '—', '—', '0'], [V.entero(3), V.entero(null), V.entero('x'), V.entero(0)]);
check('sin criticos no hay aviso', null, V.textoCriticos(0));
check('aviso singular', 'Hay 1 incidente crítico (SEV1) activo.', V.textoCriticos(1));
check('aviso plural', 'Hay 4 incidentes críticos (SEV1) activos.', V.textoCriticos(4));

// Token: los bits de version (4) y variante (10xx) los pone la funcion, sea
// cual sea el azar; sin ellos SQL Server lo acepta igual, pero ya no es un v4.
check('uuid ceros -> v4 valido', '00000000-0000-4000-8000-000000000000', V.uuidDesdeBytes(new Uint8Array(16)));
check('uuid unos -> v4 valido', 'ffffffff-ffff-4fff-bfff-ffffffffffff', V.uuidDesdeBytes(new Uint8Array(16).fill(255)));
const entrada = new Uint8Array(16);
V.uuidDesdeBytes(entrada);
check('uuid no altera los bytes de entrada', 0, entrada[6]);

check('afectados sin filas', '', V.afectadosJson([]));
check('afectados: un tipo, sin clave, con su nombre como descripcion (la base la exige)', '[{"tipo":"CEDIS","clave":null,"descripcion":"CEDIS"}]',
  V.afectadosJson(['CEDIS']));
check('afectados: varios tipos en orden; repetidos y desconocidos fuera', '[{"tipo":"CAD","clave":null,"descripcion":"CAD"},{"tipo":"SUCURSAL","clave":null,"descripcion":"Sucursales"}]',
  V.afectadosJson(['CAD', 'NADA', 'SUCURSAL', 'CAD']));
// Ya no se ofrecen, pero lo guardado con ellos se sigue rotulando.
check('afectados: Servicio, Sistema y Tienda no se envian', '', V.afectadosJson(['SISTEMA', 'SERVICIO', 'TIENDA']));
check('afectados: se ofrecen 6 tipos, Sucursales primero, sin Tienda, Servicio ni Sistema', ['SUCURSAL', 'CITY_CLUB', 'CEDIS', 'CAD', 'CORPORATIVO', 'OTRO'], V.TIPOS_AFECTADO_ALTA);
check('afectados: rotulos de lo guardado', ['Sucursales', 'Sistema', 'Servicio', 'Tienda'], ['SUCURSAL', 'SISTEMA', 'SERVICIO', 'TIENDA'].map(V.tipoAfectado));
check('categoria corta: jerarquia', 'POS › Cobro › Falla', V.rotuloCategoria('/POS/Cobro/Falla', ['/POS/Cobro/Falla']));
check('categoria larga: solo la hoja', 'Cobro con tarjeta',
  V.rotuloCategoria('/Sistemas Comerciales y Operacion de Tiendas/Punto de Venta Corporativo/Cobro con tarjeta', []));
check('categoria larga con la hoja repetida en otra rama: jerarquia', 'Sistemas Comerciales y Operacion de Tiendas › Punto de Venta Corporativo › Falla',
  V.rotuloCategoria('/Sistemas Comerciales y Operacion de Tiendas/Punto de Venta Corporativo/Falla',
    ['/Sistemas Comerciales y Operacion de Tiendas/Punto de Venta Corporativo/Falla', '/Red/Falla']));
check('categoria: texto que no es ruta (Excel) y vacio quedan igual', ['Caida de POS', ''], [V.rotuloCategoria('Caida de POS'), V.rotuloCategoria(null)]);
check('categoria: jerarquia completa para el detalle', 'A › B', V.jerarquiaCategoria('/A//B/'));
check('afectacion: sin tipo, uno, varios, Sucursales', [{ ubicacion: true, cantidad: true }, { ubicacion: true, cantidad: false }, { ubicacion: false, cantidad: true }, { ubicacion: false, cantidad: true }],
  [[], ['CEDIS'], ['CEDIS', 'CAD'], ['SUCURSAL']].map(V.camposAfectacion));
// Edicion del Excel: listas con lo que ya conoce la pagina.
const F = { rutas: ['/POS/Cobro/Falla'], sugerencias: { APLICACION: ['POS', 'pos', 'SAP'], CATEGORIA: ['Red'] }, periodo: { tipo: [{ Valor: 'masivo', N: 2 }, { Valor: 'Especial', N: 1 }], severidad: [{ Valor: 'S1', N: 4 }] } };
check('lista Excel: tipo fijo + periodo, sin repetidos', ['Masivo', 'Puntual', 'Informativo', 'Especial'], V.opcionesListaHistorico('TIPO', 'Puntual', F).map(o => o[0]));
check('lista Excel: valor actual que no venia va primero', ['S9', 'S1'], V.opcionesListaHistorico('SEVERIDAD', 'S9', F).map(o => o[0]));
check('lista Excel: aplicacion sin repetir por mayusculas', ['POS', 'SAP'], V.opcionesListaHistorico('APLICACION', '', F).map(o => o[0]));
check('lista Excel: categoria = catalogo (rotulo) + lo usado en el Excel', [['/POS/Cobro/Falla', 'POS › Cobro › Falla'], ['Red', 'Red']], V.opcionesListaHistorico('CATEGORIA', null, F));
check('lista Excel: actual con otras mayusculas se queda tal cual, sin duplicar', ['pos ', 'SAP'], V.opcionesListaHistorico('APLICACION', 'pos ', F).map(o => o[0]));
check('lista Excel: sin fuentes no falla', [], V.opcionesListaHistorico('RESOLUTOR', '', null));
check('Modo Autonomo: aplicaciones sin distinguir acentos ni mayusculas', [true, true, true, true, true, true, false, false, false, false],
  ['Modo Autónomo', 'MODO AUTONOMO', 'Sucursal Aislada', 'sucursal áislada', 'Servidor TDA', 'SERVIDOR tda 2', 'POS', 'Servidor', 'Autoservicio', null].map(a => V.aplicacionModoAutonomo(a)));
check('Ehub: y AGLSEHUBDB: solo si la base lo acepta (sql/86) y solo esos nombres', [false, false, true, true, true, false, true, false, false, true],
  [V.aplicacionModoAutonomo('Ehub'), V.aplicacionModoAutonomo('AGLSEHUBDB'), V.aplicacionModoAutonomo('Ehub', true), V.aplicacionModoAutonomo('ehub', true), V.aplicacionModoAutonomo(' EHUB ', true),
   V.aplicacionModoAutonomo('Jobs de eHub', true), V.aplicacionModoAutonomo('AGLSEHUBDB', true), V.aplicacionModoAutonomo('servidor corpehubdbcons', true), V.aplicacionModoAutonomo('POS', true), V.aplicacionModoAutonomo('Modo Autónomo', true)]);
const FC = Object.assign({}, F, { causas: ['Red|B', 'Red|A', 'Otro|red'] });
check('lista Excel: con Modo Autonomo la categoria es crit.Causa, en su orden y tal cual', [['Red|B', 'Red|B'], ['Red|A', 'Red|A'], ['Otro|red', 'Otro|red']], V.opcionesListaHistorico('CATEGORIA', 'Red|A', FC, 'Sucursal Aislada'));
check('lista Excel: ... la ruta ya guardada sigue a la vista', ['/POS/Vieja', 'Red|B', 'Red|A', 'Otro|red'], V.opcionesListaHistorico('CATEGORIA', '/POS/Vieja', FC, 'modo autonomo').map(o => o[0]));
check('lista Excel: otra aplicacion, u otro campo, igual que antes', [V.opcionesListaHistorico('CATEGORIA', null, F), V.opcionesListaHistorico('APLICACION', '', F)],
  [V.opcionesListaHistorico('CATEGORIA', null, FC, 'POS'), V.opcionesListaHistorico('APLICACION', '', FC, 'Modo Autónomo')]);
check('lista Excel: base sin sql/76 (sin causas) igual que antes', V.opcionesListaHistorico('CATEGORIA', null, F), V.opcionesListaHistorico('CATEGORIA', null, F, 'Modo Autónomo'));

check('ahora Mexico (cruza dia hacia atras)', '2025-12-31T20:30', V.ahoraMexicoLocal(Date.parse('2026-01-01T02:30:45Z')));

// Historico (crit): fechas sin zona, tal cual; una con Z NO se acepta aqui
// (seria del en vivo) y la de en vivo no acepta las del historico.
check('historico fecha sin zona tal cual (no se mueve 6 h)', '01/01/2026 02:30', V.fechaSinZona('2026-01-01T02:30:00'));
check('historico fecha sin segundos', '10/03/2026 23:59', V.fechaSinZona('2026-03-10T23:59'));
check('historico fecha con Z no se acepta', '—', V.fechaSinZona('2026-01-01T02:30:00Z'));
check('historico fecha nula / basura', ['—', '—'], [V.fechaSinZona(null), V.fechaSinZona('10/03/2026')]);
check('historico hora time', ['07:04', '—'], [V.horaSinZona('07:04:00'), V.horaSinZona('7:04')]);
check('historico consulta sin texto', 'desde=2026-01-01&hasta=2026-01-31', V.consultaHistorico({ desde: '2026-01-01', hasta: '2026-01-31', texto: '  ' }));
check('historico consulta con texto recortado y codificado', 'desde=2026-01-01&hasta=2026-01-31&texto=50%25%20%26%20x',
  V.consultaHistorico({ desde: '2026-01-01', hasta: '2026-01-31', texto: ' 50% & x ' }));
check('historico periodo valido', null, V.errorPeriodo('2026-01-01', '2026-01-01'));
check('historico 400 dias incluidos pasa', null, V.errorPeriodo('2025-02-25', '2026-03-31'));
check('historico 401 dias no', 'El periodo no puede pasar de 400 días.', V.errorPeriodo('2025-02-24', '2026-03-31'));
check('historico hasta < desde', 'La fecha final es anterior a la inicial.', V.errorPeriodo('2026-02-01', '2026-01-31'));
check('historico fecha faltante o imposible', ['Elige las dos fechas del periodo.', 'Elige las dos fechas del periodo.'],
  [V.errorPeriodo('', '2026-01-01'), V.errorPeriodo('2026-02-30', '2026-03-01')]);
check('historico periodo por omision: 365 dias hasta hoy en Mexico', { desde: '2025-01-01', hasta: '2025-12-31' },
  V.periodoPorOmision(Date.parse('2026-01-01T02:30:00Z')));
check('historico periodo por omision es valido', null, (function (p) { return V.errorPeriodo(p.desde, p.hasta); })(V.periodoPorOmision(Date.parse('2024-03-01T12:00:00Z'))));
check('historico consulta con filtros repetidos (sql/60)', 'desde=2026-01-01&hasta=2026-01-31&estado=Resuelto&estado=Pendiente&aplicacion=Intelexi%C3%B3n%20%26%20POS&pagina=1',
  V.consultaHistorico({ desde: '2026-01-01', hasta: '2026-01-31', estado: ['Resuelto', 'Pendiente'], severidad: [], aplicacion: ['Intelexión & POS'] }, 1));
var rf = V.resumenFiltrosHistorico({ desde: '2026-11-01', hasta: '2026-12-08', texto: '  ', severidad: [], estado: [] });
check('descarga sin filtros: solo periodo -> aviso', [true, ['Periodo', 'Del 01/11/2026 al 08/12/2026'], ['Severidad', 'Todas'], ['Registrado por', 'Todos'], ['Búsqueda', 'Sin búsqueda']],
  [rf.sinFiltros, rf.lineas[0], rf.lineas[1], rf.lineas[5], rf.lineas[6]]);
var rf3 = V.resumenFiltrosHistorico({ desde: '2026-11-01', hasta: '2026-12-08', registro: 'SUPERVISOR' });
check('descarga solo de supervisores: cuenta como filtro (sql/63)', [false, ['Registrado por', 'Supervisores']], [rf3.sinFiltros, rf3.lineas[5]]);
check('consulta con registro; valor desconocido no viaja', ['desde=a&hasta=b&registro=SUPERVISOR&pagina=1', 'desde=a&hasta=b&pagina=1'],
  [V.consultaHistorico({ desde: 'a', hasta: 'b', registro: 'SUPERVISOR' }, 1), V.consultaHistorico({ desde: 'a', hasta: 'b', registro: 'OTRO' }, 1)]);
var rf2 = V.resumenFiltrosHistorico({ desde: '2026-11-01', hasta: '2026-12-08', estado: ['Resuelto', 'Pendiente'] });
check('descarga con un filtro: sin aviso, valores en la linea', [false, ['Estado', 'Resuelto, Pendiente']], [rf2.sinFiltros, rf2.lineas[2]]);
check('descarga solo con texto: cuenta como filtro', false, V.resumenFiltrosHistorico({ desde: '2026-11-01', hasta: '2026-12-08', texto: 'pos' }).sinFiltros);
check('nombre del archivo', 'incidentes_criticos_2026-11-01_a_2026-12-08.xlsx', V.nombreArchivoHistorico({ desde: '2026-11-01', hasta: '2026-12-08' }));
check('serial de Excel: fecha sin zona y hora', [46091 + 10 / 24, 46023, (9 * 60 + 55) / 1440, null, null],
  [V.serialFecha('2026-03-10T10:00:00'), V.serialFecha('2026-01-01T00:00'), V.serialHora('09:55:00'), V.serialFecha(''), V.serialHora('-')]);
var cols = V.columnasExcel(false);
check('columnas: 27 sin bitacora, 30 con ella (Notificado, Reporte a Direccion, Observaciones; sin Locucion de IVR); Folio, Registrado por y luego Tipo', [27, 30, 'Folio', 'Registrado por', 'Tipo', 'IM'],
  [cols.length, V.columnasExcel(true).length, cols[0][0], cols[1][0], cols[2][0], cols[25][0]]);
check('columnas: Causa de Modo Autonomo va al final, las demas no se mueven', ['Causa de Modo Autónomo', 'Causa de Modo Autónomo', 'Observaciones Bitacora'],
  [cols[26][0], V.columnasExcel(true)[29][0], V.columnasExcel(true)[28][0]]);
check('fila: causa tal cual; Excel o base sin sql/76 = vacio', ['Servidor|Disco dañado', null, null],
  ['Servidor|Disco dañado', null, undefined].map(function (v) { return V.filaExcelHistorico({ CausaModoAutonomo: v }, cols)[26]; }));
var fx = V.filaExcelHistorico({ Tipo: 'Masivo', Mes: null, FechaInicio: '2026-03-10T10:00:00', DuracionMin: 90, Tienda: '', CantidadSucursales: 0 }, cols);
check('fila: sin Folio (Excel) = null, Mes del inicio si falta, duracion en dias, vacio = null, 0 se queda', [null, 'Masivo', '03 MAR', 46091 + 10 / 24, 90 / 1440, null, 0],
  [fx[0], fx[2], fx[4], fx[8], fx[10], fx[11], fx[12]]);
check('fila capturada: Folio primero', 'INC-000007', V.filaExcelHistorico({ Folio: 'INC-000007', Tipo: 'Puntual' }, cols)[0]);
check('fila: Registrado por legible; sin dato (base sin sql/63) vacio', ['Supervisores', 'Incident managers', null],
  ['SUPERVISOR', 'INCIDENTES', undefined].map(function (t) { return V.filaExcelHistorico({ TipoRegistro: t }, cols)[1]; }));
check('historico consulta con pagina', 'desde=2026-01-01&hasta=2026-01-31&texto=x&pagina=3', V.consultaHistorico({ desde: '2026-01-01', hasta: '2026-01-31', texto: 'x' }, 3));
check('historico consulta: pagina rara = 1', ['pagina=1', 'pagina=1', 'pagina=1', 'pagina=2'],
  [0, -4, 'x', 2.7].map(function (p) { return V.consultaHistorico({ desde: 'a', hasta: 'b' }, p).split('&').pop(); }));
check('historico paginas: medio', { pagina: 2, paginas: 8, total: 734, anterior: true, siguiente: true, texto: 'Página 2 de 8 · 734 registros' },
  V.paginasHistorico({ Total: 734, Pagina: 2, Paginas: 8, PorPagina: 100 }));
check('historico paginas: primera y ultima', [[false, true], [true, false]],
  [V.paginasHistorico({ Total: 734, Pagina: 1, Paginas: 8 }), V.paginasHistorico({ Total: 734, Pagina: 8, Paginas: 8 })].map(function (i) { return [i.anterior, i.siguiente]; }));
check('historico paginas: una sola', { anterior: false, siguiente: false, texto: 'Página 1 de 1 · 1 registro' },
  (function (i) { return { anterior: i.anterior, siguiente: i.siguiente, texto: i.texto }; })(V.paginasHistorico({ Total: 1, Pagina: 1, Paginas: 1 })));
check('historico paginas: vacio', { anterior: false, siguiente: false, texto: '0 registros' },
  (function (i) { return { anterior: i.anterior, siguiente: i.siguiente, texto: i.texto }; })(V.paginasHistorico({ Total: 0, Pagina: 1, Paginas: 0 })));
check('historico paginas: sin resumen', '0 registros', V.paginasHistorico(null).texto);
check('historico sin fecha', [null, '1 registro sin fecha de inicio no aparece en ningún periodo.', '3 registros sin fecha de inicio no aparecen en ningún periodo.'],
  [V.textoSinFecha(0), V.textoSinFecha(1), V.textoSinFecha(3)]);

check('duracion', ['—', '—', '0 min', '45 min', '1 h', '4 h 12 min', '1 d', '2 d 3 h', '2 h'],
  [V.duracionTexto(null), V.duracionTexto(-5), V.duracionTexto(0), V.duracionTexto(45.4), V.duracionTexto(60), V.duracionTexto(252),
   V.duracionTexto(1440), V.duracionTexto(3060), V.duracionTexto('119.6')]);
check('minutos entre (como DuracionMin)', [120, 0, 1500, null, null, null],
  [V.minutosEntre('2026-12-08T08:00', '2026-12-08T10:00'), V.minutosEntre('2026-12-08T08:00', '2026-12-08T08:00'),
   V.minutosEntre('2026-12-07T23:00', '2026-12-09T00:00'), V.minutosEntre('2026-12-08T10:00', '2026-12-08T09:59'),
   V.minutosEntre('', '2026-12-08T10:00'), V.minutosEntre('2026-12-08T10:00', 'x')]);
check('titulo: el propio, o aplicacion · ubicacion, o "Sin título"', ['Caida', 'POS · Varias sucursales', 'POS', 'Sin título'],
  [V.tituloIncidente({ Titulo: 'Caida', Aplicacion: 'POS' }), V.tituloIncidente({ Titulo: null, Aplicacion: 'POS', Ubicacion: 'Varias sucursales' }),
   V.tituloIncidente({ Aplicacion: 'POS' }), V.tituloIncidente({})]);
check('fuente de los KPIs: con Excel', 'Suma lo capturado en este módulo (0 activos) y el histórico del Excel (3 pendientes).',
  V.textoFuenteKpis({ Activos: 3, Capturados: { Activos: 0 }, Excel: { Activos: 3 } }));
check('fuente de los KPIs: sin sql/58', 'Solo lo capturado en este módulo: la base todavía no da los indicadores del Excel.',
  V.textoFuenteKpis({ Activos: 0, Capturados: { Activos: 0 }, Excel: null }));

console.log(fallos === 0 ? 'OK ' + pasados : fallos + ' FALLOS');
process.exit(fallos === 0 ? 0 : 1);
