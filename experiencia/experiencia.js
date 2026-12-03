/* Tablero de Experiencia al Usuario -- logica de pagina.
 *
 * Extraido del monolitico assets/Tablero_Experiencia.html (que queda intacto
 * como version legacy/referencia). El cuerpo de este archivo son las mismas
 * lineas del monolito, sin reescribir logica. Cambios minimos, solo los que
 * exige que el modulo cargue por si solo:
 *
 * - P ya no es un const con el JSON incrustado: se pide a
 *   handlers/experiencia.ashx y, si ese endpoint no responde, se cae a
 *   data/experiencia.mock.json (mismo contrato, ultimo corte manual).
 * - Se quitaron los bloques de Observabilidad y Orquestacion (ahora modulos
 *   aparte) y el manejador de la nav .mtab que alternaba entre las 3 pestanas.
 * Nota: fetch() no funciona sobre file://. Hay que servir la carpeta por HTTP.
 */
(async function () {

/* Origen de los datos.

   API_URL es el handler de IIS, que arma exactamente la misma forma que el
   mock (mismas llaves de primer nivel) leyendo de Tickets_Proactivanet. Si
   no responde -- todavia no esta publicado, IIS caido, o la pagina se abrio
   sin ASP.NET detras -- se cae a MOCK_URL para que el tablero siga pintando
   con el ultimo corte generado a mano. El banner de arriba avisa cuando se
   esta viendo el mock, para no confundirlo con datos frescos.

   Las dos rutas se resuelven contra la carpeta de ESTE archivo, no contra la
   del documento: el modulo se sirve suelto desde /experiencia/experiencia.html
   y tambien embebido en /dashboard.html (pestaña "Experiencia"), donde el
   documento vive un nivel mas arriba. Con rutas relativas al documento, el
   segundo caso pediria /handlers/../handlers y /data. document.currentScript
   es valido aqui porque estas lineas corren antes del primer await. */
const BASE = (document.currentScript && document.currentScript.src)
  ? new URL('.', document.currentScript.src).href
  : new URL('.', location.href).href;
/* === DIAGNOSTICO (inicio) ===
   Tiempos TEMPORALES (experiencia/docs/DIAGNOSTICO_RENDIMIENTO.md, fase 1).
   Apagado salvo localStorage.expDiag === '1'. Encendido:
     - las URLs de experiencia.ashx y experiencia_ti.ashx llevan ?diag=1; el
       servidor solo responde Server-Timing si ademas su Web.config lo
       permite (DiagnosticoTiempos);
     - la consola recibe, por request, el fetch hasta los encabezados, el
       resp.json() (incluye bajar el cuerpo), la espera y la descarga de
       PerformanceResourceTiming y los tramos del servidor; y la duracion de
       cada renderAll(). Todo queda en window.ExperienciaDiag
       (console.table(ExperienciaDiag)).
   Apagado no cambia nada: las URLs son las de siempre y nada se mide. Un
   error aqui nunca llega al tablero (todo va en try/catch). */
const DIAG = (function(){
  try { return window.localStorage.getItem('expDiag') === '1'; } catch (e) { return false; }
})();
const diagRegistros = [];
// Encendido, ExperienciaDiag existe desde el arranque (vacio hasta la primera
// medicion) y la consola lo dice: si no aparece este aviso, el navegador no
// esta corriendo esta version de experiencia.js. Apagado no existe.
if (DIAG) {
  try {
    window.ExperienciaDiag = diagRegistros;
    console.info('[Experiencia diag] activo: las peticiones llevan ?diag=1; ver console.table(ExperienciaDiag)');
  } catch (e) { /* el diagnostico no rompe el tablero */ }
}
function diagAnotar(nombre, ms, extra){
  if (!DIAG) return;
  try {
    const r = Object.assign({nombre: nombre, ms: Math.round(ms * 10) / 10}, extra || {});
    diagRegistros.push(r);
    console.info('[Experiencia diag]', nombre, r.ms + ' ms', extra || '');
  } catch (e) { /* el diagnostico no rompe el tablero */ }
}
function conDiag(url){
  if (!DIAG) return url;
  try { const u = new URL(url); u.searchParams.set('diag', '1'); return u.href; } catch (e) { return url; }
}
// Red y Server-Timing de una respuesta ya leida.
function diagRed(etiqueta, url){
  if (!DIAG) return;
  try {
    const e = performance.getEntriesByName(url, 'resource').pop();
    if (!e) return;
    diagAnotar(etiqueta + ' espera_servidor', e.responseStart - e.requestStart);
    diagAnotar(etiqueta + ' descarga', e.responseEnd - e.responseStart,
      {bytes_cable: e.encodedBodySize, bytes: e.decodedBodySize});
    (e.serverTiming || []).forEach(function(s){
      diagAnotar(etiqueta + ' srv:' + s.name, s.duration, s.description ? {desc: s.description} : null);
    });
  } catch (err) { /* idem */ }
}
/* === DIAGNOSTICO (fin) === */

const API_URL  = conDiag(new URL('../handlers/experiencia.ashx', BASE).href);
const MOCK_URL = new URL('data/experiencia.mock.json', BASE).href;

/* Raiz del modulo dentro del DOM. Suelto es su propio contenedor; embebido en
   dashboard.html es la pestaña que lo hospeda, que lleva ese mismo id. Se usa
   para las consultas por CLASE (.tab, .panel), que si se lanzan contra
   `document` alcanzan tambien las subpestañas de SLA y de Backlog. Las
   consultas por id siguen yendo contra `document`: son unicas. */
const RAIZ = document.getElementById('tab-experiencia') || document.body;

// La clase marca el aviso para que un refresco que vuelve a traer datos en
// vivo lo quite (ver adoptarDatos).
function avisar(html, color){
  RAIZ.insertAdjacentHTML('afterbegin',
    '<div class="exp-aviso-origen" style="background:' + color.bg + ';border:1px solid ' + color.bd + ';' +
    'color:' + color.fg + ';border-radius:10px;padding:14px 18px;' +
    'margin-bottom:14px;font-size:13px">' + html + '</div>');
}

async function traer(url){
  const t0 = DIAG ? performance.now() : 0;
  const resp = await fetch(url, {headers: {'Accept': 'application/json'}});
  if (!resp.ok) throw new Error('HTTP ' + resp.status + ' ' + resp.statusText);
  const t1 = DIAG ? performance.now() : 0;
  const datos = await resp.json();
  if (DIAG) {
    let etiqueta = url;
    try { etiqueta = new URL(url).pathname.split('/').pop(); } catch (e) { /* queda la URL */ }
    diagAnotar(etiqueta + ' fetch', t1 - t0);
    diagAnotar(etiqueta + ' json', performance.now() - t1);
    diagRed(etiqueta, resp.url || url);
  }
  /* El handler reporta sus errores con 200 + {error:...}; sin esto el
     tablero pintaria vacio en lugar de decir que fallo la consulta. */
  if (datos && datos.error) throw new Error(datos.error);
  return datos;
}

/* TI a TI tarda mas que experiencia.ashx y "Sin TI a TI" es la vista por
   omision: se pide ya, en paralelo, y no al terminar la primera carga. Va sin
   anio porque los dos handlers toman el mismo año por omision; pedirTIaTI
   compara el anio de la respuesta con P.anio antes de usarla. El catch vacio
   evita un rechazo sin manejar si nadie la llega a leer (respaldo). */
const TI_URL = conDiag(new URL('../handlers/experiencia_ti.ashx', BASE).href);
let tiTemprano = traer(TI_URL);
tiTemprano.catch(() => {});

let DATOS, errApi;
try {
  DATOS = await traer(API_URL);
} catch (err) {
  errApi = err;
  try {
    DATOS = await traer(MOCK_URL);
    avisar('<b>Datos de respaldo, no en vivo.</b> El endpoint ' + API_URL + ' no respondio (' +
           String(errApi) + '), se esta mostrando el corte guardado en ' + MOCK_URL + '.',
           {bg:'#fef3c7', bd:'#d97706', fg:'#78350f'});
  } catch (err2) {
    avisar('<b>No se pudo cargar ' + API_URL + ' ni ' + MOCK_URL + '.</b><br>' +
           'API: ' + String(errApi) + '<br>Mock: ' + String(err2) +
           '<br>Si abriste el archivo con doble clic (file://), el navegador bloquea ' +
           'fetch(). Sirve la carpeta por HTTP.',
           {bg:'#fdf4f2', bd:'#982a18', fg:'#5c1a0e'});
    throw err2;
  }
}

/* `let` y no `const`: el refresco automatico (adoptarDatos, al final) pone
   aqui la respuesta nueva. Todo lo que pinta lee P al llamarse, asi que
   basta con cambiarlo y repintar. */
let P = DATOS;

/* Escape de HTML. La implementacion es la compartida de assets/js/escape.js:
   todo lo que sale del handler -categorias, titulos, descripciones, folios,
   estados, nombres de Director/PO/Service Owner- se pega con innerHTML y
   tiene que entrar como TEXTO. Los numeros pasan por FMT/PCT y no hace falta
   escaparlos. */
const esc = v => Escape.html(v);

const FMT = n => Math.round(n||0).toLocaleString('es-MX');
const PCT = n => Math.round((n||0)*100)+'%';
/* Cifra del primer y del ultimo punto de una linea: el plugin compartido
   de assets/js/lineas.js atado al FMT de esta pagina. Se enchufa por
   grafica en su arreglo `plugins`, igual que la cifra dentro de la barra. */
const CIFRAS_EXTREMOS = Lineas.cifrasExtremos(FMT);
/* Cifra ENCIMA de cada barra de una grafica mixta barra + linea (la serie
   Automatizados SLA de la Evolucion). Ver etiquetasEncimaBarras. */
const CIFRAS_ENCIMA_BARRAS = etiquetasEncimaBarras(FMT);
/* =========================================================================
   PALETA DE GRAFICAS — verdes de DATOS, separados de la marca.

   La marca vive en experiencia.css (--g-50 ... --g-900). Estos verdes
   codifican dato y estado, estan validados por contraste sobre blanco y
   no siguen a la marca: ver la misma nota en dashboard.js.
   ========================================================================= */
const VERDE = {
  lima:'#8cbf1e', marca:'#5aa726', pino:'#2f8f6b', profundo:'#356b2c', claro:'#78c96b',
};
/* Tinta legible encima de un relleno de la escala. Los verdes claros
   (lima, --g-300, --g-200) hunden el texto blanco: sobre ellos va carbon.
   Vive en assets/js/barras.js, que la comparte con dashboard.js. */
const tintaSobre = Barras.tintaSobre;
const ROJO_SEM = '#982a18';   // negativo
const AMBAR_SEM = '#d97706';  // advertencia
const NEUTRO_SEM = '#8a8578'; // referencia / sin dato

/* PALETA CATEGORICA — ya NO se define aqui. Vive en assets/js/paleta.js
   (window.Paleta) y la comparten SLA, Backlog, QA, Experiencia y
   Orquestacion, para que una categoria lleve el mismo color en todos.
   Ese archivo explica como consumirla en una grafica nueva: Paleta.escala(),
   Paleta.color(), Paleta.registro(). NO se copia el arreglo.

   Embebido en dashboard.html este modulo pierde sus <script> (asi lo monta
   moduloEmbebido) y usa la copia que ya cargo dashboard.html; suelto, la
   carga experiencia.html. En las dos rutas hay un unico window.Paleta.

   Aqui abajo, ROJO_SEM / AMBAR_SEM / NEUTRO_SEM, el semaforo SEMC y
   COLOR_ESTADO son ESTADO y ORDEN, no identidad: no salen de la paleta. */
const PALETA_CATEGORICA = Paleta.PALETA_CATEGORICA;

let AGR = P.agrupadores;
/* Identidad de AGRUPADOR. El color no se toma de P.acolor -lo manda el
   servidor (App_Code/ExperienciaQueries.cs) y ahi no se toca un cambio de
   tema-: se reasigna en presentacion contra la paleta compartida. Se
   conserva el ORDEN y el juego de claves del servidor, que es canonico y
   estable, asi que un agrupador lleva siempre el mismo color -en los chips,
   en la grafica de historico y donde aparezca- sin depender del repintado. */
let ACOLOR = Paleta.mapa(AGR || Object.keys(P.acolor || {}));

// Los chips de agrupador se distinguen por el TINTE de fondo; la tinta es
// siempre la misma para que el texto se lea a 5.7:1 sobre blanco.
const TINTA_CHIP = '#3a7431';
const SEM = v => v>=0.9?'v':(v>=0.7?'a':'r');
// Semaforo: verde de marca, ambar de advertencia y el rojo de lo negativo.
const SEMC = {v:VERDE.profundo,a:AMBAR_SEM,r:ROJO_SEM};
const ESTADOS_ACTIVOS=["En Análisis","En Solución","En Monitoreo"];

/* Presentacion por defecto de Chart.js, a juego con dashboard.js: rejilla
   suave y BARRAS ESBELTAS. Sin el tope de grosor, una grafica de tres cubos
   -"Iniciativas por Estado"- estiraba cada barra hasta llenar su categoria y
   pintaba tres bloques enormes. Solo toca presentacion: ninguna grafica
   cambia de datos, escala ni eventos, y la que declare lo suyo sigue
   mandando. */
if (typeof Chart !== 'undefined') {
  Chart.defaults.color = '#393939';
  Chart.defaults.borderColor = '#f2f5ed';
  if (Chart.defaults.scale && Chart.defaults.scale.grid) {
    Chart.defaults.scale.grid.color = '#f2f5ed';
    Chart.defaults.scale.grid.drawTicks = false;
    Chart.defaults.scale.grid.tickLength = 8;
  }
  /* Geometria de barra, la MISMA que el resto de los tableros: el default
     ya no es un juego propio de este modulo -tope de 26px y .72/.80 de
     ranura, que dejaba palitos- sino el compartido de assets/js/barras.js.
     Solo toca `Chart.defaults.datasets.bar`: linea, dona y pastel no lo
     miran. */
  Barras.aplicarDefaults();
  if (Chart.defaults.plugins && Chart.defaults.plugins.tooltip) {
    Object.assign(Chart.defaults.plugins.tooltip, {
      backgroundColor: 'rgba(25, 25, 25, .92)',
      borderColor: '#258d2e', borderWidth: 1,
    });
  }
}
const badge = v => `<span class="badge b${SEM(v)}">${PCT(v)}</span>`;
// Semaforo binario (TAREA 4, pestaña "Categorias sin iniciativa"): 0% =
// rojo, mayor a 0% = amarillo. Sin verde, sin degradado -- deliberadamente
// distinto de SEM()/badge() (que usan la escala de 3 niveles verde/ambar/
// rojo del resto del tablero).
const badgeBin = v => `<span class="badge ${v>0?'ba':'br'}">${PCT(v)}</span>`;
const miniBar = v => {const s=SEM(v);return `<span class="mini"><i style="width:${Math.round(v*100)}%;background:${SEMC[s]}"></i></span>`;};
const fdate = s => s? s.split('-').reverse().join('/') : '—';
// Pinta una fecha en rojo+negritas si corresponde al estado y esta retrasada.
function fdateSem(i, campo){
  const val = esc(fdate(i[campo]));
  const mapa = {'En Análisis':'f_analisis','En Solución':'f_solucion','En Monitoreo':'f_cierre'};
  if(i.fecha_retrasada && mapa[i.estado]===campo){
    return `<b style="color:#982a18">${val}</b>`;
  }
  return val;
}

let chartEvol=null, chartDona=null;
let fDir='', fPO='', fMgr='', fSO='';
// Filtro global combinado (AND): Director/PO (jerarquia organizacional) y
// Manager/Service Owner (jerarquia independiente, Manager se deriva del
// Service Owner via la hoja Equipo -- ver generar.py). Todo objeto con
// campos director/po/so/manager (categorias y categorias_v2) se filtra con
// esta misma funcion para no repetir la logica en cada sitio.
function pasaFiltroGlobal(o){
  if(fDir && o.director!==fDir) return false;
  if(fPO && o.po!==fPO) return false;
  if(fMgr && o.manager!==fMgr) return false;
  if(fSO && o.so!==fSO) return false;
  return true;
}
// TAREA 3: filtro cruzado por graficas en Vencidas/Activas (sustituye los
// selects de Agrupador/Estado que existian antes). Estado independiente por
// pestaña: "dim" es la dimension elegida para el Treemap 1 (director|po),
// "dimVal"/"agrup"/"estado" son las selecciones activas (una por grafica,
// clic para alternar on/off). Se combinan entre si por AND.
const filtroGraf = {
  ven: {dim:'director', dimVal:'', agrup:'', estado:''},
  act: {dim:'director', dimVal:'', agrup:'', estado:''},
};
let modoTiempo='slot';   // 'slot' | 'mes' -- [NAV]

// Helpers que abstraen el modo SLOT/MES sobre una categoria serializada.
function volActualDe(c){ return modoTiempo==='mes' ? c.vol_actual_mes : c.vol_actual; }
function volAnteriorDe(c){ return modoTiempo==='mes' ? c.vol_anterior_mes : c.vol_anterior; }
function deltaDe(c){ return modoTiempo==='mes' ? c.delta_mes : c.delta; }
function volSlotOMes(c, periodo){
  return modoTiempo==='mes' ? (c.vol_mes[String(periodo)]||0) : (c.vol_slot[String(periodo)]||0);
}

// ---- Tipo de registro: Todos / Incidentes / Requerimientos [TIPO] ----
// El handler manda, ademas del volumen de siempre (vol_slot / vol_mes =
// [Total general] de vw_TBSlotCAT / vw_TBMesCAT, con todos los tipos), dos
// series por categoria en vol_tipo (ExperienciaQueries.VolumenDeColumnas):
//   inc  [Incidencia] + [SorIA Incidentes]
//   req  [Petición de Servicio] + [SorIA Peticiones]
// Ninguna sale de restar: cada una suma columnas de la vista. Elegir un tipo
// sustituye en cada categoria (categorias y categorias_v2) los campos de
// volumen por los de ese tipo, y "Todos" devuelve los originales tal cual,
// asi que todas las graficas, tablas y KPIs siguen leyendo los mismos
// campos por los mismos helpers. Iniciativas, Tickets Reduce, retraso y
// Efectividad no tienen tipo de ticket y no cambian.
let tipoRegistro='todos';   // 'todos' | 'inc' | 'req'
const TIPOS_REGISTRO={todos:'Todos', inc:'Incidentes', req:'Requerimientos'};
const CAMPOS_VOL=['vol_slot','vol_mes','vol_actual','vol_anterior','delta',
  'vol_actual_mes','vol_anterior_mes','delta_mes'];
// ---- Sin TI a TI [TI] ----
// Los requerimientos de TI a TI (App_Code/TicketTIaTI.cs, la regla de Camino
// a 7,000) llegan aparte, de handlers/experiencia_ti.ashx: por categoria
// (categorias y categorias_v2, con las mismas llaves) y periodo, cuantos son.
// Con el boton, camposVolumenTipo los resta del volumen de cada categoria,
// asi que todo lo que lee esos campos -KPIs, graficas, tablas, historico,
// pronostico- se mueve junto. Solo son peticiones: con "Incidentes" no restan
// nada. Los de permisos son TI a TI como los demas: no hay opcion para
// dejarlos.
//   sin       se estan restando ahora. Solo puede ser true con datos: hasta
//             que llegan (o si fallan) el volumen va completo
//   datos     la respuesta del handler; estado: pendiente | listo | error
//             | respaldo
// Por omision la pestaña va SIN TI a TI (decision de negocio): al llegar los
// datos se restan solos, y "Limpiar" y volver a la pestaña regresan a eso.
const TI_SIN_POR_OMISION=true;
const tiATi={sin:false, datos:null, estado:'pendiente'};
// a - b por periodo, sin bajar de 0: las lecturas del volumen y de TI a TI
// no son la misma consulta, y un ticket que entra entre las dos no debe dejar
// un volumen negativo.
function restarSerie(a, b){
  const r={};
  Object.keys(a||{}).forEach(k=>{ r[k]=Math.max(0, (a[k]||0)-((b||{})[k]||0)); });
  return r;
}
// {slot, mes} de TI a TI de una categoria, con el boton puesto o no; null si
// no tiene.
function seriesTIaTI(c){
  if(!tiATi.datos) return null;
  const s=((c.nivel ? tiATi.datos.categorias : tiATi.datos.categorias_v2) || {})[c.categoria];
  if(!s) return null;
  return {slot:s.slot||{}, mes:s.mes||{}};
}
// Cuantos de TI a TI hay en lo que se ve -el periodo actual de `cats`, con su
// tipo de registro-: lo que quita el boton o lo que quitaria. Topado al
// volumen de cada categoria, igual que la resta.
function cuantosTIaTI(cats){
  if(tipoRegistro==='inc') return 0;
  const serie=modoTiempo==='mes' ? 'mes' : 'slot';
  const k=String(modoTiempo==='mes' ? P.mes_actual : 0);
  return cats.reduce((n,c)=>{
    const s=seriesTIaTI(c);
    if(!s) return n;
    const base=tipoRegistro==='todos' ? (c._todos||c)['vol_'+serie] : ((c.vol_tipo||{})[tipoRegistro]||{})[serie];
    return n+Math.min((base||{})[k]||0, s[serie][k]||0);
  }, 0);
}
// Lo que el boton pide al servidor (TicketTIaTI.Desde), para los
// automatizados y la descarga. Apagado, nada: la URL de siempre.
function parametrosTIaTI(){
  return tiATi.sin ? [['ti','excluir']] : [];
}
function textoEstadoTIaTI(){
  return tiATi.sin ? 'Sin TI a TI' : 'Incluidos';
}
// Sin vol_tipo (el mock, o un handler anterior) el selector no se ofrece.
const hayTiposEn=d=>d.categorias.length>0
  && d.categorias.concat(d.categorias_v2||[]).every(c=>!!c.vol_tipo);
let HAY_TIPOS=hayTiposEn(P);
// Los campos de volumen de una categoria para un tipo. 'todos' son los que
// mando el handler (guardados en c._todos). Para inc/req se recalculan de
// la serie como ExperienciaQueries.ArmarCategorias: actual = SLOT 0 / mes
// en curso, anterior = SLOT 1 / mes en curso - 1. Con "Sin TI a TI" las dos
// series van sin esos tickets (ver [TI]).
function camposVolumenTipo(c, tipo, mesActual){
  const quita=tiATi.sin && tipo!=='inc' ? seriesTIaTI(c) : null;
  if(tipo==='todos' && !quita) return c._todos;
  const t=tipo==='todos' ? {slot:c._todos.vol_slot, mes:c._todos.vol_mes} : ((c.vol_tipo||{})[tipo]||{});
  const slot=quita ? restarSerie(t.slot, quita.slot) : (t.slot||{});
  const mes=quita ? restarSerie(t.mes, quita.mes) : (t.mes||{});
  const v={vol_slot:slot, vol_mes:mes};
  if('vol_actual' in c._todos){
    v.vol_actual=slot['0']||0; v.vol_anterior=slot['1']||0; v.delta=v.vol_actual-v.vol_anterior;
    v.vol_actual_mes=mes[String(mesActual)]||0; v.vol_anterior_mes=mes[String(mesActual-1)]||0;
    v.delta_mes=v.vol_actual_mes-v.vol_anterior_mes;
  }
  return v;
}
function aplicarTipoRegistro(tipo){
  if(!TIPOS_REGISTRO[tipo]) tipo='todos';
  tipoRegistro=tipo;
  P.categorias.concat(P.categorias_v2||[]).forEach(c=>{
    if(!c._todos){
      c._todos={};
      CAMPOS_VOL.forEach(k=>{ if(k in c) c._todos[k]=c[k]; });
    }
    Object.assign(c, camposVolumenTipo(c, tipo, P.mes_actual));
  });
}

/* PRONOSTICO MENSUAL [KPI-1] (solo "Ver por" = Mes Calendario)
   -------------------------------------------------------------------------
   Pronostico = real acumulado / dias transcurridos del mes * dias del mes.

     - dias del mes: los reales del mes y año del periodo (P.mes_actual de
       P.anio): 28 o 29 en febrero, 30 o 31 en los demas. Ya no un 30 fijo
       como el pronostico retirado en d9d19a6.
     - dias transcurridos: hasta la fecha de corte de los datos, el dia de
       P.fecha_actualizacion (MAX(FechaUltimaCargaDW) de dbo.Tickets, la
       misma "Ultima actualizacion" de la cabecera; sin corte el servidor ya
       pone ahi el dia de hoy). Mes del corte = el del periodo: el dia del
       corte. Mes ya concluido (el corte cae despues): el mes completo, y
       el pronostico es el real. Corte antes del mes o ilegible: sin
       pronostico (null), nunca una division entre cero.
     - redondeo: Math.round, el mismo del pronostico anterior; se pinta con
       FMT como cualquier cifra del tablero.

   Cada tarjeta pronostica su propia metrica real (Volumen Actual el volumen,
   Volumen - Automatizado la resta real). Sin document ni P para que
   tools/tests/AutomatizadosExperienciaSmoke.js las corra tal cual. */
/* === PRONOSTICO MES (inicio) === */
function diasDelMes(anio, mes) {
  return new Date(Date.UTC(Number(anio), Number(mes), 0)).getUTCDate();
}
// 'dd/MM/yyyy' (fecha_actualizacion) o 'aaaa-mm-dd[...]' -> {anio, mes, dia}.
function fechaDeCorte(texto) {
  var s = String(texto || ''), t;
  if ((t = /^(\d{2})\/(\d{2})\/(\d{4})/.exec(s))) return { anio: +t[3], mes: +t[2], dia: +t[1] };
  if ((t = /^(\d{4})-(\d{2})-(\d{2})/.exec(s))) return { anio: +t[1], mes: +t[2], dia: +t[3] };
  return null;
}
function diasTranscurridosMes(anio, mes, corte) {
  var y = Number(anio), m = Number(mes), c = fechaDeCorte(corte);
  if (!(y > 0) || !(m >= 1 && m <= 12) || !c || !(c.dia >= 1)) return null;
  var total = diasDelMes(y, m);
  var periodo = y * 12 + m, delCorte = c.anio * 12 + c.mes;
  if (delCorte > periodo) return total;                 // mes concluido
  if (delCorte < periodo) return null;                  // el corte aun no llega al mes
  return Math.min(c.dia, total);
}
// null si no se puede pronosticar (sin real o sin dias transcurridos).
function pronosticoMensual(real, anio, mes, corte) {
  var dias = diasTranscurridosMes(anio, mes, corte);
  if (real == null || isNaN(Number(real)) || !dias) return null;
  return Math.round(Number(real) / dias * diasDelMes(anio, mes));
}
/* === PRONOSTICO MES (fin) === */
// El pronostico del periodo que se ve: solo en Mes; en SLOT, null.
function pronosticoVista(real){
  return modoTiempo==='mes' ? pronosticoMensual(real, P.anio, P.mes_actual, P.fecha_actualizacion) : null;
}
const TAG_PRON=' <span class="tag-pron">Pronóstico</span>';

/* TICKETS AUTOMATIZADOS DE SLA
   -------------------------------------------------------------------------
   Es la tarjeta "Automatizado" de SLA: TicketsAutomatizados de
   DashboardQueries.Kpis, los tickets RESUELTOS en el rango por una cuenta de
   dbo.CatCuentaNoPersona. Aqui no se calcula nada: se piden TODOS los
   periodos de la grafica en una sola llamada a
   handlers/experiencia_automatizados.ashx, que cuenta las mismas filas que
   Kpis (DashboardQueries.AutomatizadosPorCategoria) y las reparte por los
   dueños de la categoria del ticket (DirectorioOrganizacional, el mismo de
   las categorias del tablero y del export). Con los tipos SorIA, igual que
   el volumen (ExperienciaQueries.VolumenDeColumnas). Antes era una llamada a
   kpis.ashx por periodo -10 en SLOT, hasta 12 en Mes- con la consulta de
   KPIs entera detras.

   Lo que eso implica, y por lo que va como serie aparte:
     - cuenta por fecha de firma de solucion, no por fecha de registro como
       el volumen de Experiencia;
     - Director / PO / Manager / SO se aplican aqui, con pasaFiltroGlobal,
       sobre las filas de dueños de la respuesta: cambiar de filtro no pide
       nada. Sin filtros se usa el total del periodo (incluye los tickets
       sin categoria o sin dueño, que ningun filtro deja pasar);
     - el tipo de registro: con Incidentes / Requerimientos se pide
       ?tipo=inc|req y se cuentan solo los de ese Tipo de ticket, con el
       mismo corte que vol_tipo (DashboardQueries.TipoRegistroSla). En Todos
       la peticion va sin ese parametro;
     - con el corte guardado (sin handler) no se pide: se mezclaria un dato
       en vivo con uno viejo.

   Rangos (los dos extremos dentro, como fecha_inicio/fecha_fin del handler):
     slot k  hoy-30k-29 .. hoy-30k, 30 dias cada uno, con hoy =
             P.meta.periodoFin. Son los limites de dbo.vw_TicketsSlotsBase en
             la VM (MIN/MAX de FechaRegistro por Slot, 2026-10-23: SLOT 0 =
             09-24..10-23, SLOT 1 = 08-25..09-23), no el periodo de P.meta
             (hoy-30 .. hoy, un dia de mas); se suceden sin hueco ni solape;
     mes m   del dia 1 al ultimo dia del mes m de P.anio.
   Sin document ni P para que tools/tests/AutomatizadosExperienciaSmoke.js
   las corra tal cual. */
/* === AUTOMATIZADOS SLA (inicio) === */
var AUTOMATIZADOS_DIAS_SLOT = 30;   // = DashboardDataInfo.DiasSlot
function isoDiaUTC(ms) {
  var d = new Date(ms);
  return d.getUTCFullYear() + '-' + String(d.getUTCMonth() + 1).padStart(2, '0') + '-' +
    String(d.getUTCDate()).padStart(2, '0');
}
// {inicio, fin} aaaa-mm-dd del periodo, o null si no se puede armar.
function rangoAutomatizados(modo, periodo, hoyISO, anio) {
  var n = Number(periodo);
  if (modo === 'mes') {
    var y = Number(anio);
    if (!(n >= 1 && n <= 12) || !(y > 0)) return null;
    return { inicio: isoDiaUTC(Date.UTC(y, n - 1, 1)), fin: isoDiaUTC(Date.UTC(y, n, 0)) };
  }
  var t = /^(\d{4})-(\d{2})-(\d{2})/.exec(hoyISO || '');
  if (!t || !(n >= 0) || Math.floor(n) !== n) return null;
  var hoy = Date.UTC(+t[1], +t[2] - 1, +t[3]);
  var D = AUTOMATIZADOS_DIAS_SLOT, dia = 86400000;
  return {
    inicio: isoDiaUTC(hoy - (D * n + D - 1) * dia),
    fin: isoDiaUTC(hoy - D * n * dia),
  };
}
// {inicio, fin} que cubre todos los periodos: lo que se pide en una llamada.
function rangoTotalAutomatizados(modo, periodos, hoyISO, anio) {
  var inicio = null, fin = null;
  for (var i = 0; i < (periodos || []).length; i++) {
    var r = rangoAutomatizados(modo, periodos[i], hoyISO, anio);
    if (!r) return null;
    if (inicio === null || r.inicio < inicio) inicio = r.inicio;
    if (fin === null || r.fin > fin) fin = r.fin;
  }
  return inicio === null ? null : { inicio: inicio, fin: fin };
}
function numeroAutomatizado(v) {
  return (v === null || v === undefined || v === '' || isNaN(Number(v))) ? null : Number(v);
}
// {periodo: n} de la respuesta de experiencia_automatizados.ashx. Sin
// `pasa` (sin filtros de dueño) es el total del periodo; con `pasa`, la suma de las filas de dueños que pasan el filtro
// (cada ticket esta en una sola fila: no se cuenta dos veces). Un periodo
// sin ningun resuelto no viene en `periodos` y queda sin llave: sin dato
// (Kpis daba NULL, la tarjeta de SLA pinta N/D); 0 es cero.
function valoresAutomatizados(datos, pasa) {
  var valores = {};
  ((datos && datos.periodos) || []).forEach(function (p) {
    valores[String(p.periodo)] = pasa ? 0 : numeroAutomatizado(p.automatizados);
  });
  if (pasa) ((datos && datos.duenos) || []).forEach(function (d) {
    var k = String(d.periodo);
    if (k in valores && pasa(d)) valores[k] += numeroAutomatizado(d.automatizados) || 0;
  });
  return valores;
}
/* === AUTOMATIZADOS SLA (fin) === */

const AUTOMATIZADOS_URL = new URL('../handlers/experiencia_automatizados.ashx', BASE).href;
// Por modo y tipo de registro: 'slot' / 'mes' en Todos, 'slot:inc',
// 'mes:req'... con un tipo; con "Sin TI a TI", ademas, lo que pide el boton
// ('slot|ti=excluir'). Sin llave = no pedido;
// {estado:'cargando'|'listo'|'error'|'respaldo', datos}: datos es la
// respuesta del handler, sin filtrar.
const automatizados = {};
function claveAutomatizados(modo){
  const ti=parametrosTIaTI().map(p=>p.join('=')).join('&');
  return (tipoRegistro==='todos' ? modo : modo+':'+tipoRegistro) + (ti ? '|'+ti : '');
}
// {estado, valores} con los filtros de dueño de AHORA.
function automatizadosDe(modo){
  const a=automatizados[claveAutomatizados(modo)];
  if(!a) return null;
  return {estado:a.estado,
    valores:valoresAutomatizados(a.datos, hayFiltrosAutomatizados() ? pasaFiltroGlobal : null)};
}
// Algun filtro de dueño puesto. "Ver por" SLOT/Mes no es filtro, y el tipo
// de registro tampoco: ese se le pide al handler (ver pedirAutomatizados).
// Con filtros de dueño se suman solo las filas de esos dueños.
function hayFiltrosAutomatizados(){
  return !!(fDir || fPO || fMgr || fSO);
}
function periodosAutomatizados(modo){
  return modo==='mes' ? P.mes_nums : P.slot_nums;
}
// Se pide la primera vez que se ve cada modo con cada tipo de registro, UNA
// llamada con todos los periodos; al llegar se repintan solo la tarjeta y la
// grafica, y solo si se sigue en ese modo y ese tipo. Los filtros de dueño no
// se mandan: se aplican al leer (automatizadosDe). En Todos va sin ?tipo.
// fondo = refresco: se vuelve a pedir aunque ya este; lo que habia se sigue
// viendo (sin "cargando") y, si falla, se queda.
function pedirAutomatizados(modo, fondo){
  const tipo=tipoRegistro, clave=claveAutomatizados(modo);
  const previo=automatizados[clave];
  if(previo && !(fondo && (previo.estado==='listo' || previo.estado==='error'))) return;
  const hoyISO = P.meta && P.meta.periodoFin;
  const rango = rangoTotalAutomatizados(modo, periodosAutomatizados(modo), hoyISO, P.anio);
  if(errApi){
    automatizados[clave] = {estado:'respaldo', datos:null};
    return;
  }
  if(!rango){
    automatizados[clave] = {estado:'error', datos:null};
    return;
  }
  if(!previo) automatizados[clave] = {estado:'cargando', datos:null};
  const url=new URL(AUTOMATIZADOS_URL);
  url.searchParams.set('modo', modo);
  url.searchParams.set('fecha_inicio', rango.inicio);
  url.searchParams.set('fecha_fin', rango.fin);
  if(tipo!=='todos') url.searchParams.set('tipo', tipo);
  parametrosTIaTI().forEach(([k,v])=>url.searchParams.set(k, v));
  return traer(url.href).then(datos=>{
    if(!datos || !Array.isArray(datos.periodos)) throw new Error('respuesta sin periodos');
    automatizados[clave] = {estado:'listo', datos};
  }).catch(err=>{
    console.warn('[Experiencia] automatizados SLA:', err);
    if(!previo) automatizados[clave] = {estado:'error', datos:null};
  }).then(()=>{
    if(modoTiempo!==modo || claveAutomatizados(modo)!==clave) return;
    const agg=aggCats();
    renderKPIs(agg, currentCats()); renderEvol(agg);
  });
}

/* TICKETS ATENDIDOS POR SORIA
   -------------------------------------------------------------------------
   Primer result set de dbo.usp_Soria_KPIs (handlers/experiencia_soria.ashx)
   del periodo de las tarjetas: SLOT 0, o P.mes_actual de P.anio en Mes. El SP
   no tiene categoria ni dueño: la tarjeta es siempre el total, sin filtros
   de Director / PO / Manager / SO, tipo de registro ni "Sin TI a TI". Como
   Automatizados SLA, con el corte guardado no se pide (respaldo). */
/* === SORIA (inicio) === */
// Parametros del handler para el periodo de las tarjetas, o null.
function parametrosSoria(modo, anio, mesActual) {
  if (modo === 'mes') {
    var y = Number(anio), m = Number(mesActual);
    if (!(y > 0) || !(m >= 1 && m <= 12)) return null;
    return { modo: 'mes', mes: y + '-' + String(m).padStart(2, '0') };
  }
  return { modo: 'slot', slot: '0' };
}
// "45 s", "1 min 5 s", "2 h 3 min". null si no hay promedio.
function duracionSoria(segundos) {
  if (segundos === null || segundos === undefined || segundos === '' || isNaN(Number(segundos))) return null;
  var s = Math.round(Number(segundos));
  if (s < 60) return s + ' s';
  if (s < 3600) return Math.floor(s / 60) + ' min' + (s % 60 ? ' ' + (s % 60) + ' s' : '');
  var min = Math.round((s % 3600) / 60);
  return Math.floor(s / 3600) + ' h' + (min ? ' ' + min + ' min' : '');
}
/* === SORIA (fin) === */

const SORIA_URL = new URL('../handlers/experiencia_soria.ashx', BASE).href;
const AYUDA_SORIA='Tickets con firma de solución de Soria (Desk, Smart) en el periodo. '
  +'No se divide por categoría: no cambia con los filtros de dueño, el tipo de registro ni "Sin TI a TI".';
// Por periodo ('slot' / 'mes:2026-09'): {estado:'cargando'|'listo'|'error'|'respaldo', datos}.
const soria = {};
function claveSoria(modo){
  const p=parametrosSoria(modo, P.anio, P.mes_actual);
  return p ? (p.modo==='mes' ? 'mes:'+p.mes : 'slot') : modo+':invalido';
}
// Mismo ciclo que pedirAutomatizados: una vez por periodo; fondo = refresco
// que conserva lo que ya se ve.
function pedirSoria(modo, fondo){
  const clave=claveSoria(modo), previo=soria[clave];
  if(previo && !(fondo && (previo.estado==='listo' || previo.estado==='error'))) return;
  if(errApi){ soria[clave]={estado:'respaldo', datos:null}; return; }
  const p=parametrosSoria(modo, P.anio, P.mes_actual);
  if(!p){ soria[clave]={estado:'error', datos:null}; return; }
  if(!previo) soria[clave]={estado:'cargando', datos:null};
  const url=new URL(SORIA_URL);
  Object.keys(p).forEach(k=>url.searchParams.set(k, p[k]));
  return traer(url.href).then(datos=>{
    if(!datos || typeof datos!=='object') throw new Error('respuesta vacia');
    soria[clave]={estado:'listo', datos};
  }).catch(err=>{
    console.warn('[Experiencia] Soria:', err);
    if(!previo) soria[clave]={estado:'error', datos:null};
  }).then(()=>{
    if(modoTiempo!==modo || claveSoria(modo)!==clave) return;
    renderKPIs(aggCats(), currentCats());
  });
}
function tarjetaSoria(){
  const l='Tickets atendidos por Soria';
  const tarjeta=(v, f)=>({l, v, f, s:null, t:AYUDA_SORIA});
  const a=soria[claveSoria(modoTiempo)];
  if(!a || a.estado==='cargando') return tarjeta('…', 'consultando Soria');
  if(a.estado==='error') return tarjeta('—', 'Error al consultar Soria');
  if(a.estado==='respaldo') return tarjeta('—', 'Respaldo: Soria no disponible');
  const n=a.datos.atendidos;
  if(n===null || n===undefined) return tarjeta('N/D', 'Soria sin dato en el periodo');
  const prom=duracionSoria(a.datos.promedioSegundos);
  return tarjeta(FMT(n), prom ? 'promedio '+prom+' de registro a solución' : 'sin tiempo promedio');
}

/* Enlace "Consulta el Detalle" (header y modal) desde LIGADETALLE.

   La URL viene de fuera -AppSettings["ExperienciaLigaDetalle"], via el
   handler-, asi que se valida el ESQUEMA antes de ponerla en un href. Un
   `javascript:...` no tiene ni un caracter que el escape de HTML cambie, y
   en un <a href> se ejecuta al hacer clic.

   LIGA_DETALLE es '' cuando el valor no sirve, que es exactamente lo mismo
   que cuando no hay valor: los dos enlaces nacen con display:none en el
   marcado y se quedan asi. No se avisa de nada al usuario -no es un error
   suyo- y el resto del tablero no cambia. */
let LIGA_DETALLE = '';

// Al cargar y en cada refresco (consultado: la hora de esa respuesta buena).
function pintarCabecera(consultado){
  LIGA_DETALLE = Escape.url(P.liga_detalle);
  const url=LIGA_DETALLE;
  const h=document.getElementById('ligaHeader');
  if(h){ if(url) h.href=url; h.style.display=url?'inline-flex':'none'; }
  const m=document.getElementById('ligaModal');
  if(m && url){m.href=url;}
  pintarCorteExperiencia(document.getElementById('corteFecha'), P, !!errApi, consultado);
}
pintarCabecera(DatosInfo.ahoraLocal());

/* Pastilla de la cabecera: "Última actualización" y "Periodo" de P.meta
   (el backend lo arma en App_Code/ExperienciaQueries.cs). El mock guardado
   no trae P.meta: ahi se cae a fecha_actualizacion, que ya viene como
   dd/MM/yyyy. `respaldo` = el handler no respondio y P es el corte guardado:
   la pastilla lo dice en vez de "Última actualización", para que una fecha
   vieja no se lea como dato en vivo aunque el aviso de arriba quede fuera de
   la vista. Sin fecha no se inventa ninguna. `consultado` ("Consultado:
   ...", cuando el tablero recibio la respuesta) solo en vivo: el respaldo
   no se consulto al servidor. Lo prueba tools/tests/FrescuraDatosSmoke.js. */
function pintarCorteExperiencia(cf, P, respaldo, consultado){
  if(!cf) return;
  const opciones = respaldo ? { rotuloSello: 'Datos de respaldo, no en vivo · Corte' } : { consultado };
  if(P.meta){
    DatosInfo.pintar(cf, P.meta, opciones);
  } else if(P.fecha_actualizacion){
    DatosInfo.pintar(cf, DatosInfo.armar({
      fuente: 'Experiencia al Usuario',
      sello: P.fecha_actualizacion,
      origen: 'Corte guardado en data/experiencia.mock.json',
    }), opciones);
  } else if(respaldo){
    DatosInfo.mensaje(cf, 'Datos de respaldo, no en vivo · sin fecha de corte');
  }
}

// ---- filtrar categorias segun Director / PO ----
function currentCats(){
  return P.categorias.filter(c=>{
    if(!pasaFiltroGlobal(c)) return false;
    return true;
  });
}
// Para TOTALES agregados (KPIs, gráfica, dona) usamos C2 + los C1 que NO
// tengan ningun hijo C2 presente en el filtro actual (mismo patron que
// "detReal" en renderKPIs y "fuente" en renderVen/renderAct). Sumar solo
// C1 asumiendo que ya cubre el 100% de los tickets SOLO es seguro cuando
// el filtro de Director/PO deja pasar tanto al C1 como a todos sus hijos
// C2 -- si el PO es dueño de un C2 pero no de su C1 padre (dueños
// distintos por nivel, caso real), el C1 no pasa el filtro y quedaba
// fuera de currentCats(), dejando el total en 0 aunque su hijo si tenga
// tickets. Sumando por C2 (mas los C1 sin hijos, para no perder los que
// no tienen ninguna subcategoria) el total sigue sin duplicar y ademas
// no depende de que el dueño del C1 y de sus hijos coincida.
function aggCats(){
  const cats = currentCats();
  const c1conHijos = new Set(cats.filter(c=>c.nivel==='C2').map(c=>c.categoria.split('/')[1]));
  return cats.filter(c=>c.nivel==='C2' || !c1conHijos.has(c.categoria));
}

// ---- KPIs ----
function renderKPIs(cats, det){
  det = det || cats;
  const vol=cats.reduce((s,c)=>s+volActualDe(c),0);       // volumen: solo C1 (sin duplicar)
  // --- fuente de detalle real: subcategorias C2 + C1 que no tienen hijos C2 ---
  const c1conHijos=new Set(det.filter(c=>c.nivel==='C2').map(c=>c.categoria.split('/')[1]));
  const detReal=det.filter(c=>c.nivel==='C2' || !c1conHijos.has(c.categoria));
  // Cobertura y retraso: sumar los agregados ini_total/ret de las categorias del
  // detalle real (C2 + C1 sin hijos). Se usa el ini_total del motor (que ya suma
  // todos los tickets_reduce), no la lista de detalle (que deduplica folios).
  // ini_total/ret no varian por modo SLOT/MES (son sobre iniciativas, no tickets del periodo).
  // iniCobertura (tickets_reduce declarados en iniciativas activas) solo se
  // usa para "% Tickets en Tiempo" (ret/iniCobertura), que no forma parte de
  // este ajuste. "% Tickets con Iniciativa" (ini) usa volumenConIniciativa()
  // [KPI-2]: volumen real de hojas C3 con iniciativa activa, misma base que
  // KPI-5, para que KPI-2 + KPI-5 = KPI-1 exactamente.
  const iniCobertura=detReal.reduce((s,c)=>s+(c.ini_total||0),0);
  const ret=detReal.reduce((s,c)=>s+(c.ret||0),0);
  const ini=volumenConIniciativa();
  const pctIni=vol>0?Math.min(ini/vol,1):0;
  const pctTiempo=iniCobertura>0?Math.max(0,Math.min(1,1-ret/iniCobertura)):1;
  // Categorias sin iniciativa [KPI-5]: nodos hoja (ultimo nivel real, C3+)
  // con tickets y sin ninguna iniciativa contra la rama completa (ver hojasSinIniciativa).
  const nSin=hojasSinIniciativa().length;
  const volSin=volumenSinIniciativa();
  // Iniciativas retrasadas: activas, deduplicadas por folio
  const vistos=new Set();
  detReal.forEach(c=>c.iniciativas.forEach(i=>{
    if(i.retrazado>0 && AGR.includes(i.agrup) && ESTADOS_ACTIVOS.includes(i.estado))
      vistos.add(i.folio);
  }));
  const nVen=vistos.size;
  const cards=[
    tarjetaVolumenActual(vol, cats),
    tarjetaSinAutomatizar(vol),
    {l:'% Tickets con Iniciativa',v:PCT(pctIni),f:FMT(ini)+' con iniciativa',s:SEM(pctIni)},
    {l:'% Tickets en Tiempo',v:PCT(pctTiempo),f:FMT(ret)+' en riesgo',s:SEM(pctTiempo)},
    tarjetaEfectividad(detReal),
    {l:'Categorías sin Iniciativa',v:FMT(nSin),f:`oportunidades · ${FMT(volSin)} tickets sin iniciativa`,s:null,k:'sin'},
    {l:'Iniciativas Retrasadas',v:FMT(nVen),f:FMT(ret)+' tickets en riesgo',s:null,k:'ven'},
    tarjetaSoria(),
  ];
  const sel=seleccionKpi;
  document.getElementById('kpis-exp').innerHTML=cards.map(c=>{
    const filtra=!!(c.k && sel);
    return `<div class="kpi ${c.s?('s'+c.s):''}${filtra?sel.clases(c.k):''}"><div class="lbl"${c.t?` title="${Escape.attr(c.t)}"`:''}>${c.l}</div>
     <div class="val">${c.v}</div><div class="foot">${c.f}</div>${filtra?sel.boton(c.k, c.l+': '+c.v):''}</div>`;
  }).join('');
}

// ---- Tarjetas que abren su panel ----
// "Categorías sin Iniciativa" e "Iniciativas Retrasadas" cuentan lo mismo
// que listan los paneles pSin y pVen: un clic abre ese panel (y lo marca,
// SeleccionKpi), otro clic en la misma quita la marca y el panel se queda,
// otra tarjeta la reemplaza, y abrir otro panel a mano tambien la quita.
// Nada mas: no toca los filtros de dueño ni el filtro de graficas del
// panel, y las cifras no cambian. Las demas tarjetas son volumenes y
// porcentajes, sin un registro detras.
const PANEL_KPI={sin:'pSin', ven:'pVen'};
const seleccionKpi=window.SeleccionKpi
  ? new window.SeleccionKpi({valida:k=>Object.prototype.hasOwnProperty.call(PANEL_KPI,k), accion:'Mostrar su lista en esta pestaña'}) : null;
// Muestra un panel de la tabla de abajo. Si la tarjeta elegida es de otro
// panel, la quita y repinta las tarjetas.
function mostrarPanel(id){
  RAIZ.querySelectorAll('.tab').forEach(x=>x.classList.toggle('active', x.dataset.panel===id));
  RAIZ.querySelectorAll('.panel').forEach(x=>x.classList.toggle('active', x.id===id));
  if(seleccionKpi && seleccionKpi.clave && PANEL_KPI[seleccionKpi.clave]!==id){
    seleccionKpi.limpiar();
    renderKPIs(aggCats(), currentCats());
  }
}

// ---- Volumen Actual [KPI-1] ----
// SLOT: el volumen real y su parte del total, como siempre. Mes: el
// pronostico mensual del volumen real (ver PRONOSTICO MENSUAL) y, debajo, el
// real acumulado. Sin pronostico posible, el real con el mismo pie.
function tarjetaVolumenActual(vol, cats){
  // Con "Sin TI a TI", el pie dice cuantos se quitaron de este periodo. En
  // SLOT va primero: el pie se corta con puntos suspensivos.
  const sinTI=tiATi.sin ? `sin ${FMT(cuantosTIaTI(cats))} de TI a TI` : '';
  if(modoTiempo==='mes'){
    const pron=pronosticoVista(vol);
    return {l:'Volumen Actual (Mes Actual)'+(pron!=null?TAG_PRON:''), v:FMT(pron!=null?pron:vol),
      f:`Volumen Real: ${FMT(vol)}`+(sinTI ? ' · '+sinTI : ''), s:null};
  }
  const totalGlobal=P.categorias.filter(c=>c.nivel==='C1').reduce((s,c)=>s+volActualDe(c),0);
  const pct=totalGlobal>0?vol/totalGlobal:0;
  return {l:'Volumen Actual (0-30d)', v:FMT(vol), f:(sinTI ? sinTI+' · ' : '')+`${cats.length} categorías · ${PCT(pct)} del total`, s:null};
}

// ---- Volumen - Automatizado ----
// Volumen Actual - Automatizados SLA del MISMO periodo: SLOT 0 (los rangos de
// pedirAutomatizados son los de vw_TicketsSlotsBase) o el mes en curso.
// `vol` es el mismo real que pinta "Volumen Actual" y los automatizados son
// los reales del periodo. En SLOT la cifra es esa resta. En Mes la cifra es
// el pronostico mensual de la resta REAL (no la resta de dos pronosticos) y
// el pie da "Volumen Real: diferencia" y la resta real "Volumen - SLA = dif".
//
// Es una resta APROXIMADA, decidida asi y dicha en el title del rotulo
// (AYUDA_SIN_AUTOMATIZAR: el title nativo de las tarjetas de Admin y de los
// folios de esta pagina, sin globo nuevo): el volumen cuenta
// tickets registrados con categoria; Automatizados SLA, los resueltos en el
// periodo por cuentas de CatCuentaNoPersona (handlers/kpis.ashx), sin
// importar cuando se registraron. No es un subconjunto del volumen, asi que
// puede salir negativo: se muestra con su signo y se avisa, sin recortar a 0.
//
// Con filtros de dueño los dos terminos son de esos dueños: `vol` el de las
// categorias que pasan el filtro y los automatizados los de los tickets cuya
// categoria tiene esos dueños (automatizadosDe). Con un tipo de registro los
// dos terminos son de ese tipo: `vol` ya es el de vol_tipo y los
// automatizados se pidieron con ?tipo (pedirAutomatizados).
// Error, respaldo y "sin dato" nunca se toman como cero.
const AYUDA_SIN_AUTOMATIZAR='Aproximación: tickets registrados en el periodo menos cierres de incidentes masivos '
  +'en el mismo periodo. Los cierres de incidentes masivos no necesariamente son un subconjunto del volumen registrado.';
function tarjetaSinAutomatizar(vol){
  const l='Volumen menos Cierres de incidentes masivos';
  const tarjeta=(v, f)=>({l, v, f, s:null, t:AYUDA_SIN_AUTOMATIZAR});
  const a=automatizadosDe(modoTiempo);
  if(!a || a.estado==='cargando') return tarjeta('…', 'consultando SLA');
  // Error y respaldo no son "sin dato": no llevan N/D, que queda para el
  // periodo que SLA devuelve sin valor.
  if(a.estado==='error') return tarjeta('—', 'Error al consultar SLA');
  if(a.estado==='respaldo') return tarjeta('—', 'Respaldo: SLA no disponible');
  const auto=a.valores[String(modoTiempo==='mes' ? P.mes_actual : 0)];
  if(auto==null) return tarjeta('N/D', 'SLA sin dato en el periodo');
  const dif=vol-auto;
  const aviso=dif<0 ? 'Negativo: los valores pueden no ser directamente comparables · ' : '';
  if(modoTiempo==='mes'){
    const pron=pronosticoVista(dif);
    // Como Volumen Actual: el real de la tarjeta primero, luego su desglose.
    const pie=`Volumen Real: `+aviso+`${FMT(vol)} menos ${FMT(auto)} = ${FMT(dif)}`;
    return pron!=null ? {l:l+TAG_PRON, v:FMT(pron), f:pie, s:null, t:AYUDA_SIN_AUTOMATIZAR} : tarjeta(FMT(dif), pie);
  }
  const f=aviso+`${FMT(vol)} menos ${FMT(auto)} Cierres de incidentes masivos`;
  return tarjeta(FMT(dif), f);
}

// ---- [KPI-4] % Efectividad Reducción ----
// El cálculo lo deja hecho la base (60_efectividad_iniciativas.sql, una vez
// al día) en P.efectividad.filas: una fila por iniciativa y categoría, medida
// (ya pasaron 90 días de su FechaCierre) o en medición. Aquí solo se suman
// las medidas que pasan el filtro: KPI = Σ logro / Σ compromiso, con el
// semáforo de las demás tarjetas.
//
// El filtro es el de las demás tarjetas: una fila pasa si su C1&C2, o su C1,
// es una de las categorías de detReal, que es donde ArmarCategorias cuelga
// su iniciativa. Sin filtros pasan todas: la tarjeta da lo mismo que el 60.
const MES_CORTO=['ene','feb','mar','abr','may','jun','jul','ago','sep','oct','nov','dic'];
function diaMes(s){
  const p=(s||'').split('-');
  return p.length===3 ? p[2]+'-'+MES_CORTO[+p[1]-1] : '—';
}
function efectividadDe(detReal){
  const E=P.efectividad;
  if(!E || !Array.isArray(E.filas)) return null;
  const sinFiltro=!fDir && !fPO && !fMgr && !fSO;
  const nodos=new Set(detReal.map(c=>c.categoria));
  let comp=0, logro=0, primera=null;
  const medidas=new Set(), enMedicion=new Set();
  E.filas.forEach(r=>{
    if(!sinFiltro && !nodos.has(r.c1c2) && !nodos.has(r.c1)) return;
    if(r.medida){ comp+=r.comp||0; logro+=r.logro||0; medidas.add(r.folio); return; }
    enMedicion.add(r.folio);
    if(r.se_mide_desde && (!primera || r.se_mide_desde<primera)) primera=r.se_mide_desde;
  });
  return {comp, logro, kpi: comp>0 ? logro/comp : null,
          medidas: medidas.size, enMedicion: enMedicion.size, primera, calculado: E.calculado};
}
function tarjetaEfectividad(detReal){
  const l='% Efectividad Reducción';
  const e=efectividadDe(detReal);
  if(!e) return {l, v:'S/D', f:'sin datos disponibles', s:null};
  const al=e.calculado ? ' · al '+fdate(e.calculado).slice(0,5) : '';
  if(e.kpi===null){
    const f=e.enMedicion>0
      ? `${FMT(e.enMedicion)} en medición, la primera el ${diaMes(e.primera)}`
      : 'sin iniciativas medidas';
    return {l, v:'S/D', f:f+al, s:null};
  }
  const med=FMT(e.medidas)+(e.medidas===1?' medida':' medidas');
  return {l, v:PCT(e.kpi), f:`${med} · ${FMT(e.enMedicion)} en medición${al}`, s:SEM(e.kpi)};
}

/* CIFRA ENCIMA DE CADA BARRA — plugin de Chart.js para la serie de barras de
   una grafica mixta (Automatizados SLA en la Evolucion). Hermano de
   Barras.etiquetasDentro y de CIFRA_PUNTA (dashboard.js): misma tipografia
   (Barras.fuente) y tinta (Barras.TINTA_FUERA), pero la cifra va SOBRE la
   punta, porque la barra comparte area con la linea de volumen.

     - el valor es el que dibuja la barra, con el FMT de la pagina (miles
       con coma); siempre el real, igual que la cifra del ultimo punto de
       la linea;
     - null (sin dato) no lleva cifra: ni "0" ni nada; 0 si la lleva, justo
       sobre el eje;
     - si encima no cabe -se saldria del area o caeria sobre un punto de la
       linea o sobre las cifras de sus extremos (Lineas.cifrasExtremos las
       pone hasta ~35px del punto)- se mete dentro de la barra, arriba, en la
       tinta que contrasta con su relleno; si tampoco cabe ahi, se omite y
       queda el tooltip. Mas vale una barra sin cifra que una cifra encima
       de otra.
   Solo mira datasets de tipo `bar`: la linea no se toca. */
function etiquetasEncimaBarras(FMT){
  var ALTO=12;          // alto de caja del texto de 12px
  var AIRE=4;           // hueco entre la punta y la cifra
  var FRANJA_PUNTO=8;   // reserva alrededor de un punto de la linea
  var FRANJA_EXTREMO=40;// alrededor del primer y del ultimo punto (sus cifras)
  return {
    id:'cifrasEncimaBarras',
    afterDatasetsDraw:function(chart){
      var ctx=chart.ctx, area=chart.chartArea;
      // Los puntos de la linea, para no encimarse con ellos.
      var puntos=[], extremos={};
      chart.data.datasets.forEach(function(ds, k){
        var meta=chart.getDatasetMeta(k);
        if(meta.hidden || (ds.type||meta.type||chart.config.type)!=='line') return;
        var conDato=[];
        ds.data.forEach(function(v, i){ if(v!=null) conDato.push(i); });
        if(conDato.length){ extremos[conDato[0]]=true; extremos[conDato[conDato.length-1]]=true; }
        meta.data.forEach(function(p, i){ if(ds.data[i]!=null) (puntos[i]=puntos[i]||[]).push(p.y); });
      });
      function choca(i, arriba, abajo){
        var f=extremos[i] ? FRANJA_EXTREMO : FRANJA_PUNTO;
        return (puntos[i]||[]).some(function(y){ return y>=arriba-f && y<=abajo+f; });
      }
      chart.data.datasets.forEach(function(ds, k){
        var meta=chart.getDatasetMeta(k);
        if(meta.hidden || (ds.type||meta.type||chart.config.type)!=='bar') return;
        meta.data.forEach(function(bar, i){
          var val=ds.data[i];
          if(val==null || !isFinite(val)) return;
          var texto=FMT(val);
          ctx.save();
          ctx.font=Barras.fuente(12);
          ctx.textAlign='center';
          var abajo=bar.y-AIRE, arriba=abajo-ALTO;
          if(arriba>=area.top && !choca(i, arriba, abajo)){
            ctx.textBaseline='bottom';
            ctx.fillStyle=Barras.TINTA_FUERA;
            ctx.fillText(texto, bar.x, abajo);
          } else {
            var dArriba=bar.y+AIRE, dAbajo=dArriba+ALTO;
            var relleno=(bar.options && bar.options.backgroundColor) || ds.backgroundColor;
            if(bar.base-bar.y>=ALTO+AIRE*2 && !choca(i, dArriba, dAbajo)){
              ctx.textBaseline='top';
              ctx.fillStyle=Barras.tintaSobre(relleno);
              ctx.fillText(texto, bar.x, dArriba);
            }
          }
          ctx.restore();
        });
      });
    }
  };
}

// ---- Evolucion por SLOT o por MES [GRAF-1] (antiguo->reciente) ----
// Mes: el punto del mes en curso (P.mes_actual) es el pronostico mensual de
// su volumen real, el mismo pronosticoVista que la tarjeta Volumen Actual
// sobre la misma suma (cats = aggCats, como la tarjeta). SUSTITUYE al real
// en ese punto, no se le suma; el real va en el tooltip. Los meses
// historicos y la serie Automatizados SLA quedan con sus reales. SLOT o sin
// pronostico posible: todos los puntos reales, como siempre.
function renderEvol(cats){
  let labels, vals, nums, idxPron=-1, valReal=null;
  if(modoTiempo==='mes'){
    // Orden cronologico: mes 0 (Dic ant.) a la izquierda, mas reciente a la derecha.
    nums=[...P.mes_nums].sort((a,b)=>a-b);
    labels=nums.map(m=>P.meses[P.mes_nums.indexOf(m)]);
    vals=nums.map(m=>cats.reduce((t,c)=>t+volSlotOMes(c,m),0));
    const i=nums.indexOf(P.mes_actual);
    const pron=i>=0 ? pronosticoVista(vals[i]) : null;
    if(pron!=null){ idxPron=i; valReal=vals[i]; vals[i]=pron; }
  } else {
    // Etiquetas de SLOT: solo el rango de dias (0-30d, 31-60d, ...), sin mes.
    nums=[...P.slot_nums].sort((a,b)=>b-a); // antiguo->reciente (SLOT alto -> 0)
    labels=nums.map(s=>s===0?'0-30d':((s*30+1)+'-'+((s+1)*30)));
    vals=nums.map(s=>cats.reduce((t,c)=>t+volSlotOMes(c,s),0));
  }
  const ctx=document.getElementById('chartEvol');
  if(chartEvol)chartEvol.destroy();
  // Puntos reales: mismo color y radio. El del pronostico, en ambar y mas
  // grande (es una advertencia, no otra serie), como antes de d9d19a6.
  const conPron=idxPron>=0;
  const datasets=[{label:'Volumen',data:vals,
    borderColor:VERDE.pino,backgroundColor:'rgba(47,143,107,.14)',fill:true,tension:.3,
    pointRadius:conPron ? vals.map((_,i)=>i===idxPron?6:3) : 3,
    pointHoverRadius:conPron ? vals.map((_,i)=>i===idxPron?9:6) : 6,
    pointBackgroundColor:conPron ? vals.map((_,i)=>i===idxPron?AMBAR_SEM:VERDE.profundo) : VERDE.profundo,
    borderWidth:2}];
  // Automatizados de SLA: barras en los MISMOS periodos y en el mismo orden
  // que la linea, por detras de ella (order). Son otra cuenta (ver
  // pedirAutomatizados), no se suman al volumen. Mientras no hay dato la
  // grafica es exactamente la de antes. Con filtros de dueño son las de esos
  // dueños y con un tipo de registro las de ese tipo, como la linea.
  const auto=automatizadosDe(modoTiempo);
  const filtrado=hayFiltrosAutomatizados();
  if(auto && auto.estado==='listo'){
    const barras=nums.map(p=>{ const v=auto.valores[String(p)]; return v==null?null:v; });
    // El azul de una barra ordinaria (Paleta.AZUL_SERIE, #2563eb): el mismo
    // de las barras de Call Center (AZUL = Paleta.porIndice(0) en dashboard.js).
    datasets.push({type:'bar',label:'Cierres de incidentes masivos',data:barras,order:1,
      backgroundColor:Paleta.AZUL_SERIE,maxBarThickness:28});
  }
  const hayBarras=datasets.length>1;
  const leg=document.getElementById('legendEvol');
  if(leg) leg.innerHTML='<span><i style="background:#65bb2b"></i>Volumen total</span>'
    +`<span><i style="background:${Paleta.AZUL_SERIE}"></i>${
      'Cierres de incidentes masivos (resueltos, '+(filtrado ? 'dueños del filtro' : 'global')
        +(tipoRegistro!=='todos' ? ' · '+TIPOS_REGISTRO[tipoRegistro] : '')+')'+(
        !auto||auto.estado==='cargando' ? ' · cargando…'
        : auto.estado==='error' ? ' · error al consultar SLA'
        : auto.estado==='respaldo' ? ' · respaldo: SLA no disponible' : '')}</span>`;
  // De cuanto volumen arranca la ventana y en cuanto acaba, sobre la linea.
  // CIFRAS_ENCIMA_BARRAS solo pinta barras: sin la serie no hace nada.
  chartEvol=new Chart(ctx,{type:'line',plugins:[CIFRAS_EXTREMOS,CIFRAS_ENCIMA_BARRAS],data:{labels,datasets},
    options:{responsive:true,plugins:{legend:{display:false},
      tooltip:{callbacks:{label:c=>c.datasetIndex===1
        ? (c.raw==null ? 'Cierres de incidentes masivos: sin dato' : `Cierres de incidentes masivos: ${FMT(c.raw)}`)
        : c.dataIndex===idxPron
        ? `Volumen · Pronóstico: ${FMT(c.raw)} · Volumen Real: ${FMT(valReal)}`
        : `Volumen: ${FMT(c.raw)}`}}},
      // Con barras el eje deja medio hueco a cada lado para que la primera
      // y la ultima no salgan cortadas a la mitad.
      scales:{x:{offset:hayBarras},y:{beginAtZero:true,ticks:{callback:v=>FMT(v)}}}}});
}

function renderDona(cats){
  // Composicion por tipo de iniciativa (des): unica fuente que distingue el
  // tipo (AGR) por categoria es tickets_reduce (c.ini[a]) -- se conserva esa
  // proporcion relativa entre tipos, pero se reescala para que la SUMA total
  // de "con iniciativa" cuadre exactamente con KPI-2 (volumenConIniciativa,
  // a nivel de hoja C3), en vez de con el total viejo de tickets_reduce.
  const iniPorAgr=AGR.map(a=>cats.reduce((t,c)=>t+(c.ini[a]||0),0));
  const totalIniPorAgr=iniPorAgr.reduce((a,b)=>a+b,0);
  const volConIni=volumenConIniciativa();
  const factor=totalIniPorAgr>0 ? volConIni/totalIniPorAgr : 0;
  const des=iniPorAgr.map(v=>v*factor);
  // "Sin iniciativa" usa la misma definicion [KPI-5] que el KPI y la
  // pestaña "Categorias sin iniciativa" (volumenSinIniciativa(), a nivel
  // de ruta completa C3) -- antes se calculaba como vol_total-ini_total a
  // nivel C1/C2, que no cuadraba con la suma real de esa pestaña.
  const sinIni=volumenSinIniciativa();
  const labels=[...AGR,'Sin iniciativa'];
  const data=[...des,sinIni];
  // "Sin iniciativa" no es un agrupador mas: va en neutro, fuera de la rampa.
  const colors=[...AGR.map(a=>ACOLOR[a]),NEUTRO_SEM];
  const ctx=document.getElementById('chartDona');
  if(chartDona)chartDona.destroy();
  chartDona=new Chart(ctx,{type:'doughnut',data:{labels,datasets:[{data,backgroundColor:colors,borderWidth:2,borderColor:'#fff'}]},
    options:{responsive:true,cutout:'58%',plugins:{legend:{display:false},
      tooltip:{callbacks:{label:c=>c.label+': '+FMT(c.raw)}}}}});
  document.getElementById('legendDona').innerHTML=labels.map((l,i)=>
    `<span><i style="background:${colors[i]}"></i>${esc(l)}: ${FMT(data[i])}</span>`).join('');
}

function tend(delta){
  if(delta>0) return '<span class="arrow-up">&#9650;</span>';
  if(delta<0) return '<span class="arrow-down">&#9660;</span>';
  return '<span class="arrow-eq">&#8212;</span>';
}

// ---- Detalle drill-down ----
function renderDet(cats){
  const byC1={};
  cats.forEach(c=>{(byC1[c.c1]=byC1[c.c1]||[]).push(c);});
  // Cuantos subniveles (C2) tiene cada C1 en todo el payload, sin filtro.
  const hijosDe={};
  P.categorias.forEach(c=>{ if(c.nivel==='C2') hijosDe[c.c1]=(hijosDe[c.c1]||0)+1; });
  // Una categoria "tiene datos" si su Volumen Actual (segun modo SLOT/Mes)
  // o su Con Iniciativa es mayor a 0. Las ramas sin datos no se muestran.
  const tieneDatos=c=>volActualDe(c)>0 || (c.ini_total||0)>0;
  // El renglon del servicio (C1) POR SUBNIVEL, con la misma regla que las
  // tarjetas (aggCats): la suma de los subniveles que se ven. La fila C1 se
  // usa tal cual solo si el filtro deja ver todos sus subniveles (o ninguno:
  // ahi aggCats tambien cuenta la fila C1). La fila C1 trae el servicio
  // entero con los dueños de su primera fila del catalogo: con un filtro, al
  // dueño de Aplicativo de S-Basculas le contaba tambien Hardware, que es de
  // otro (73, 2026-10-14).
  const cabecera=c1=>{
    const grp=byC1[c1];
    const padre=grp.find(c=>c.nivel==='C1');
    const hijosTodos=grp.filter(c=>c.nivel==='C2').sort((a,b)=>volActualDe(b)-volActualDe(a));
    const hijos=hijosTodos.filter(tieneDatos);
    const completo=!!padre && (hijosTodos.length===0 || hijosTodos.length===(hijosDe[c1]||0));
    const suma=campo=>hijos.reduce((s,h)=>s+(h[campo]||0),0);
    // Con la suma, el dueño que comparten los subniveles que se ven.
    const comun=campo=>{const v=new Set(hijos.map(h=>h[campo]||'')); return v.size===1?[...v][0]:'';};
    const iniTotal=suma('ini_total'), ret=suma('ret');
    const agg=completo ? padre : {vol_actual:suma('vol_actual'),vol_anterior:suma('vol_anterior'),delta:suma('delta'),
      vol_actual_mes:suma('vol_actual_mes'),vol_anterior_mes:suma('vol_anterior_mes'),delta_mes:suma('delta_mes'),
      ini_total:iniTotal,pct_inic:0,ret:ret,
      pct_en_tiempo: iniTotal>0 ? Math.max(0,Math.min(1,1-ret/iniTotal)) : 1,
      po:comun('po'),so:comun('so'),categoria:c1};
    return {padre, hijosTodos, hijos, completo, agg};
  };
  const cabeceras={};
  Object.keys(byC1).forEach(c1=>{ cabeceras[c1]=cabecera(c1); });
  const iniRet=iniRetPorRutaDet();
  // ordenar los grupos C1 por el volumen de su renglon (mayor a menor) - punto 1
  const volC1=c1=>volActualDe(cabeceras[c1].agg);
  let h='';
  Object.keys(byC1).sort((a,b)=>volC1(b)-volC1(a)).forEach((c1,idx)=>{
    const {padre, hijosTodos, hijos, completo, agg}=cabeceras[c1];
    // El nivel C1 se muestra solo si alguno de sus hijos C2 tiene datos;
    // si el C1 no tiene ningun hijo C2 (rama de un solo nivel), se evalua
    // el propio C1 como si fuera hoja.
    if(hijosTodos.length>0 ? hijos.length===0 : !tieneDatos(padre)) return;
    const aVol=volActualDe(agg), aPrev=volAnteriorDe(agg), aDelta=deltaDe(agg);
    // "Con Iniciativa" [KPI-2]: volumen real (no tickets_reduce) de hojas C3
    // con iniciativa activa bajo esta categoria -- misma definicion que
    // volumenConIniciativa(), para que la suma de los C1 mostrados cuadre
    // exactamente con ese KPI. Con la suma, el de los subniveles que se ven.
    const aConIni=completo ? conIniVolDe({nivel:'C1', categoria:c1})
                           : hijos.reduce((s,x)=>s+conIniVolDe(x),0);
    const aPctInic = aVol>0 ? Math.min(aConIni/aVol,1) : 0;
    h+=`<tr class="c1row" data-g="g${idx}">
      <td><span class="catclick" data-cat="${encodeURIComponent(agg.categoria)}">${esc(c1)}</span></td>
      <td class="num">${FMT(aPrev)}</td><td class="num">${FMT(aVol)}</td>
      <td class="num">${tend(aDelta)}</td><td class="num">${FMT(aConIni)}</td>
      <td class="num">${miniBar(aPctInic)} ${badge(aPctInic)}</td>
      <td class="num">${FMT(agg.ret)}</td><td class="num">${badge(agg.pct_en_tiempo)}</td>
      <td>${esc(agg.po||'—')}</td><td>${esc(agg.so||'—')}</td></tr>`;
    hijos.forEach((c,jdx)=>{
      const cVol=volActualDe(c), cPrev=volAnteriorDe(c), cDelta=deltaDe(c);
      const cConIni=conIniVolDe(c);
      const cPctInic = cVol>0 ? Math.min(cConIni/cVol,1) : 0;
      // Descendientes (C3, C4, ...) del subnivel, igual que en "Categorias
      // sin iniciativa": salen de las rutas completas de categorias_v2.
      const gid='g'+idx+'_'+jdx;
      const sub=filasDescendientesDet(arbolDescendientesDet(c.categoria), 'g'+idx, [gid], 1, iniRet, {n:0});
      h+=`<tr class="c2row g${idx}${sub?' c2exp':''}"${sub?` data-g2="${gid}"`:''}>
        <td><span class="catclick" data-cat="${encodeURIComponent(c.categoria)}">${esc(c.categoria)}</span></td>
        <td class="num">${FMT(cPrev)}</td><td class="num">${FMT(cVol)}</td>
        <td class="num">${tend(cDelta)}</td><td class="num">${FMT(cConIni)}</td>
        <td class="num">${miniBar(cPctInic)} ${badge(cPctInic)}</td>
        <td class="num">${FMT(c.ret)}</td><td class="num">${badge(c.pct_en_tiempo)}</td>
        <td>${esc(c.po||'—')}</td><td>${esc(c.so||'—')}</td></tr>`+sub;
    });
  });
  document.getElementById('bodyDet').innerHTML=h||'<tr><td colspan="10" class="empty">Sin datos</td></tr>';
  bindC1toggle('bodyDet');
  bindArbolToggle('bodyDet');
  bindCatClicks();
}
// Arbol de las rutas completas (categorias_v2) que cuelgan de un subnivel
// C2. Una ruta intermedia que no trae fila propia (sin tickets en esa ruta
// exacta) se arma igual con el segmento, para no perder a sus hijas. Cada
// nodo guarda en "cvs" todas las rutas de su subarbol: vw_TBSlotCAT /
// vw_TBMesCAT agrupan por la ruta exacta del ticket, asi que el volumen de un
// nodo es la suma de su ruta y la de sus descendientes (la misma cuenta con
// la que Replegar arma la fila C2 en ExperienciaQueries.cs). Una ruta de un
// solo segmento ("/Red") no tiene subniveles: sus "/Red/..." ya son los C2.
function arbolDescendientesDet(ruta){
  const raiz={ruta, hijos:new Map(), cvs:[]};
  if(ruta.split('/').length<3) return raiz;
  const pref=ruta+'/';
  (P.categorias_v2||[]).forEach(cv=>{
    if(!cv.categoria.startsWith(pref)) return;
    if(!pasaFiltroGlobal(cv)) return;
    let n=raiz;
    cv.categoria.slice(pref.length).split('/').forEach(seg=>{
      if(!n.hijos.has(seg)) n.hijos.set(seg,{ruta:n.ruta+'/'+seg, nombre:seg, hijos:new Map(), cvs:[]});
      n=n.hijos.get(seg);
      n.cvs.push(cv);
    });
  });
  return raiz;
}
// Tickets Reduce de las iniciativas activas por ruta exacta, para "Tickets
// en Riesgo" y "% en Tiempo" de los descendientes. Es la regla de
// ExperienciaQueries.ArmarCategorias para ini_total / ret de C1 y C2
// (iniciativa activa de un agrupador; en riesgo si va retrasada), aplicada a
// la ruta: categorias_por_folio da cuanto reduce cada folio en cada ruta, y
// las iniciativas de las filas de categorias su estado, agrupador y retraso.
function iniRetPorRutaDet(){
  const inis={};
  P.categorias.forEach(c=>(c.iniciativas||[]).forEach(i=>{ if(!inis[i.folio]) inis[i.folio]=i; }));
  const filas=[];
  Object.keys(P.categorias_por_folio||{}).forEach(folio=>{
    const i=inis[folio];
    if(!i || !AGR.includes(i.agrup) || !ESTADOS_ACTIVOS.includes(i.estado)) return;
    P.categorias_por_folio[folio].forEach(e=>{
      if(e.categoria) filas.push({categoria:e.categoria, reduce:e.tickets_reduce||0, retrasada:i.retrazado>0});
    });
  });
  return filas;
}
function filasDescendientesDet(nodo, gC1, ancestros, nivel, iniRet, cont){
  const anterior = modoTiempo==='mes' ? P.mes_actual-1 : 1;
  const nodos=[...nodo.hijos.values()].map(n=>{
    const pref=n.ruta+'/';
    const vol=n.cvs.reduce((s,cv)=>s+volCatV2(cv),0);
    const prev=n.cvs.reduce((s,cv)=>s+volSlotOMes(cv,anterior),0);
    let ini=0, ret=0;
    iniRet.forEach(f=>{
      if(f.categoria!==n.ruta && !f.categoria.startsWith(pref)) return;
      ini+=f.reduce; if(f.retrasada) ret+=f.reduce;
    });
    return {n, vol, prev, ini, ret};
  // Misma regla que los C2 del Detalle: una rama sin volumen ni iniciativa no se muestra.
  }).filter(x=>x.vol>0 || x.ini>0).sort((a,b)=>b.vol-a.vol);
  let h='';
  nodos.forEach(({n, vol, prev, ini, ret})=>{
    const gid=ancestros[0]+'_'+(++cont.n);
    const sub=filasDescendientesDet(n, gC1, ancestros.concat(gid), nivel+1, iniRet, cont);
    const conIni=conIniVolDe({categoria:n.ruta});
    const pctInic = vol>0 ? Math.min(conIni/vol,1) : 0;
    const pctTiempo = ini>0 ? Math.max(0,Math.min(1,1-ret/ini)) : 1;
    const cv=n.cvs[0];
    h+=`<tr class="c3row ${gC1} ${ancestros.join(' ')}${sub?' c2exp':''}" data-p="${ancestros[ancestros.length-1]}"${sub?` data-g2="${gid}"`:''}>
      <td style="padding-left:${22+12*nivel}px;color:#5e5e5f" title="${esc(n.ruta)}">${esc(n.nombre)}</td>
      <td class="num">${FMT(prev)}</td><td class="num">${FMT(vol)}</td>
      <td class="num">${tend(vol-prev)}</td><td class="num">${FMT(conIni)}</td>
      <td class="num">${miniBar(pctInic)} ${badge(pctInic)}</td>
      <td class="num">${FMT(ret)}</td><td class="num">${badge(pctTiempo)}</td>
      <td>${esc(cv.po||'—')}</td><td>${esc(cv.so||'—')}</td></tr>`+sub;
  });
  return h;
}

// ---- Sin iniciativa (drill-down C1 -> C1&C2 -> Categoria completa) [SEC-SIN] ----
// Indice de Categoria V2 (categoria completa) por su C1&C2 padre, para el tercer nivel.
function catV2PorPadre(c1c2){
  const pref = c1c2 + '/';
  return (P.categorias_v2||[]).filter(cv=>{
    if(cv.categoria===c1c2) return false;   // ya se muestra como C1&C2
    return cv.categoria.startsWith(pref);
  });
}
function volCatV2(cv){
  return modoTiempo==='mes'
    ? (cv.vol_mes[String(P.mes_actual)]||0)
    : (cv.vol_slot['0']||0);
}
// "es_hoja" (generar.py) es estatico: una categoria de categorias_v2 se
// marca como NO-hoja si existe *alguna* clave hija en *cualquier* periodo,
// aunque esa hija tenga 0 volumen en el periodo que se esta mostrando. Esto
// hacia que categorias con Tickets Reduce propio (ej. una iniciativa
// asociada directamente a "/Soria/Fallas de equipos o dispositivos") se
// excluyeran por completo de Con/Sin Iniciativa cuando sus hijas (con datos
// solo en OTROS periodos historicos) estaban en 0 en el periodo actual.
// esHojaPeriodo() redefine "hoja" evaluando solo el periodo vigente (SLOT 0
// o mes actual, el mismo que ya resuelve volCatV2()): una categoria cuenta
// como hoja para ese periodo si NINGUNA de sus descendientes tiene volumen
// en ese mismo periodo -- matematicamente seguro (nunca duplica volumen,
// porque solo "activa" al padre cuando sus hijas estan en 0 para ese
// periodo). Memoizado por modoTiempo y tipoRegistro (no depende de filtros
// Director/PO/Manager/SO, asi que no hace falta invalidarlo en cada render).
let _cacheHojaPeriodo={modo:null, tipo:null, set:null};
function getConDescendienteConVolumen(){
  if(_cacheHojaPeriodo.modo===modoTiempo && _cacheHojaPeriodo.tipo===tipoRegistro
     && _cacheHojaPeriodo.set) return _cacheHojaPeriodo.set;
  const set=new Set();
  (P.categorias_v2||[]).forEach(cv=>{
    if(volCatV2(cv)<=0) return;
    const partes=cv.categoria.split('/');
    for(let i=2;i<partes.length;i++) set.add(partes.slice(0,i).join('/'));
  });
  _cacheHojaPeriodo={modo:modoTiempo, tipo:tipoRegistro, set};
  return set;
}
function esHojaPeriodo(cv){
  return !getConDescendienteConVolumen().has(cv.categoria);
}
// Base [KPI-2]/[KPI-5] pedida por el usuario: "Con Iniciativa" es el volumen
// de una hoja cubierto por el compromiso de Tickets Reduce de sus iniciativas
// activas, topado a su propio volumen actual (no puede cubrir mas de lo que
// existe); "Sin Iniciativa" es el volumen restante no cubierto -- incluye
// tanto hojas sin ninguna iniciativa activa (ticket_reduce=0, todo el volumen
// queda sin cubrir) como hojas con iniciativa cuyo Tickets Reduce no cubre el
// 100% del volumen (el faltante cuenta como sin iniciativa). Por construccion
// conDeCatV2(cv)+sinDeCatV2(cv)===volCatV2(cv) siempre, asi que KPI-2+KPI-5
// siguen sumando exactamente el volumen actual (KPI-1).
function conDeCatV2(cv){
  return Math.min(cv.ticket_reduce||0, volCatV2(cv));
}
function sinDeCatV2(cv){
  return Math.max(0, volCatV2(cv)-(cv.ticket_reduce||0));
}
// Nodos "hoja" (ultimo nivel real de la rama completa: C3/C4/C5, o C2 sin
// hijos) con volumen no cubierto al 100% por Tickets Reduce: sin ninguna
// iniciativa activa, o con iniciativa que no abarca el 100% del volumen.
function hojasSinIniciativa(){
  return (P.categorias_v2||[]).filter(cv=>{
    if(!esHojaPeriodo(cv)) return false;
    if(sinDeCatV2(cv)<=0) return false;
    if(!pasaFiltroGlobal(cv)) return false;
    return true;
  });
}
// Volumen de tickets sin iniciativa [KPI-5]: suma el residual no cubierto de
// las mismas hojas que cuenta hojasSinIniciativa(), para que el KPI, la dona
// "Composicion del Volumen Actual" y la pestaña "Categorias sin iniciativa"
// usen siempre la misma definicion.
function volumenSinIniciativa(){
  return hojasSinIniciativa().reduce((s,cv)=>s+sinDeCatV2(cv),0);
}
// Volumen con iniciativa [KPI-2]: complemento exacto de volumenSinIniciativa()
// -- misma hoja (C3), volumen cubierto por Tickets Reduce topado a su propio
// volumen -- para que KPI-2 + KPI-5 sumen siempre el volumen actual (KPI-1).
function volumenConIniciativa(){
  return (P.categorias_v2||[]).filter(cv=>{
    if(!esHojaPeriodo(cv)) return false;
    if(!pasaFiltroGlobal(cv)) return false;
    return true;
  }).reduce((s,cv)=>s+conDeCatV2(cv),0);
}
// Volumen con iniciativa (Tickets Reduce topado) de una categoria (C1 o C2)
// puntual: suma las hojas de categorias_v2 bajo su ruta (ella misma o sus
// descendientes C3+). Usado en Detalle por categoria y en las tablas de
// Indicadores por Director/PO para que la columna "Con Iniciativa" sume
// exactamente igual que volumenConIniciativa().
function conIniVolDe(c){
  const pref=(c.nivel==='C1' ? '/'+c.categoria : c.categoria)+'/';
  return (P.categorias_v2||[]).filter(cv=>{
    if(!esHojaPeriodo(cv)) return false;
    return cv.categoria===c.categoria || cv.categoria.startsWith(pref);
  }).reduce((s,cv)=>s+conDeCatV2(cv),0);
}
function renderSin(cats){
  const byCat={}; cats.forEach(c=>{byCat[c.categoria]=c;});
  const hojas=hojasSinIniciativa();
  const grupos={};   // c1 -> { c1c2 -> [hojas] }
  hojas.forEach(hj=>{
    const partes=hj.categoria.split('/');
    const c1=partes[1];
    const c1c2=partes.length>=3 ? ('/'+partes[1]+'/'+partes[2]) : hj.categoria;
    grupos[c1]=grupos[c1]||{};
    (grupos[c1][c1c2]=grupos[c1][c1c2]||[]).push(hj);
  });
  // % Con Iniciativa (cobertura) de un conjunto de nodos: con topado / volumen total.
  function grupos_c1c2_sin(nodos){ return nodos.reduce((s,x)=>s+sinDeCatV2(x),0); }
  function grupos_c1c2_pct(nodos){
    const vol=nodos.reduce((s,x)=>s+volCatV2(x),0);
    const con=nodos.reduce((s,x)=>s+conDeCatV2(x),0);
    return vol>0?con/vol:0;
  }
  const sinGrp=c1=>Object.values(grupos[c1]).reduce((s,nodos)=>s+grupos_c1c2_sin(nodos),0);
  const pctGrp=c1=>{
    const nodos=Object.values(grupos[c1]).flat();
    return grupos_c1c2_pct(nodos);
  };
  let h='';
  Object.keys(grupos).sort((a,b)=>sinGrp(b)-sinGrp(a)).forEach((c1,idx)=>{
    const c1Info=byCat[c1]||{};
    const sinC1=sinGrp(c1);
    const pctC1=pctGrp(c1);
    h+=`<tr class="c1row" data-g="s${idx}"><td>${c1}</td><td class="num">${FMT(sinC1)}</td>
      <td class="num">${badgeBin(pctC1)}</td><td>${c1Info.po||'—'}</td><td>${c1Info.so||'—'}</td></tr>`;
    Object.keys(grupos[c1]).sort((a,b)=>grupos_c1c2_sin(grupos[c1][b])-grupos_c1c2_sin(grupos[c1][a]))
      .forEach((c1c2,jdx)=>{
      const nodos=grupos[c1][c1c2];
      const c2Info=byCat[c1c2]||{};
      const sC2=grupos_c1c2_sin(nodos);
      const pC2=grupos_c1c2_pct(nodos);
      const gid='s'+idx+'_'+jdx;
      const esHojaC2=nodos.length===1 && nodos[0].categoria===c1c2;
      if(esHojaC2){
        h+=`<tr class="c2row s${idx}"><td>${c1c2}</td>
          <td class="num">${FMT(sC2)}</td><td class="num">${badgeBin(pC2)}</td>
          <td>${esc(c2Info.po||nodos[0].po||'—')}</td><td>${esc(c2Info.so||nodos[0].so||'—')}</td></tr>`;
      }else{
        h+=`<tr class="c2row s${idx} c2exp" data-g2="${gid}"><td>${c1c2}</td>
          <td class="num">${FMT(sC2)}</td><td class="num">${badgeBin(pC2)}</td>
          <td>${esc(c2Info.po||'—')}</td><td>${esc(c2Info.so||'—')}</td></tr>`;
        nodos.sort((a,b)=>sinDeCatV2(b)-sinDeCatV2(a)).forEach(n=>{
          const nombreCorto=n.categoria.split('/').pop();
          const volN=volCatV2(n); const pctN=volN>0?conDeCatV2(n)/volN:0;
          h+=`<tr class="c3row s${idx} ${gid}"><td style="padding-left:34px;color:#5e5e5f">${esc(nombreCorto)}</td>
            <td class="num">${FMT(sinDeCatV2(n))}</td><td class="num">${badgeBin(pctN)}</td>
            <td>${esc(n.po||'—')}</td><td>${esc(n.so||'—')}</td></tr>`;
        });
      }
    });
  });
  document.getElementById('bodySin').innerHTML=h||'<tr><td colspan="5" class="empty">Todas las categorías tienen iniciativa al 100% 🎉</td></tr>';
  bindC1toggle('bodySin');
  bindC2toggle('bodySin');
  const cap=document.getElementById('capSin');
  if(cap) cap.textContent=`${hojas.length} categorías (último nivel) sin cubrir el 100% de su volumen con iniciativa`;
}

// ---- Categorias asociadas a un folio (DBIniciativas puede tener varias
// filas por folio, una por categoria afectada) -- usado por la columna
// "Volumen de las categorías" y el popup "Ver categorías" en Vencidas/Activas.
function catV2ByPath(){
  if(!catV2ByPath._map){
    catV2ByPath._map = new Map((P.categorias_v2||[]).map(cv=>[cv.categoria, cv]));
  }
  return catV2ByPath._map;
}
function categoriasDeFolio(folio){
  return (P.categorias_por_folio && P.categorias_por_folio[folio]) || [];
}
function volumenCategoriasFolio(folio){
  const map=catV2ByPath(); const vistos=new Set(); let total=0;
  categoriasDeFolio(folio).forEach(e=>{
    if(vistos.has(e.categoria)) return; vistos.add(e.categoria);
    const cv=map.get(e.categoria);
    if(cv) total+=volCatV2(cv);
  });
  return total;
}
function openCatPopup(folio){
  const entradas=categoriasDeFolio(folio);
  const map=catV2ByPath();
  document.getElementById('catPopupTitle').textContent='Categorías · '+folio;
  const sub=document.getElementById('catPopupSub');
  if(sub){
    const titulo=(entradas[0]&&entradas[0].titulo_problem)||'—';
    const desc=(entradas[0]&&entradas[0].descripcion)||'—';
    sub.innerHTML=`<b>Título:</b> ${esc(titulo)}<br><b>Descripción:</b> ${esc(desc)}`;
  }
  let totalVol=0, totalReduce=0;
  const filas=entradas.map(e=>{
    const cv=map.get(e.categoria);
    const vol=cv?volCatV2(cv):0;
    totalVol+=vol; totalReduce+=(e.tickets_reduce||0);
    return `<tr><td>${esc(e.categoria)}</td><td class="num">${FMT(vol)}</td>
      <td class="num">${PCT(e.pct_dism)}</td><td class="num">${FMT(e.tickets_reduce)}</td></tr>`;
  });
  const totalRow = entradas.length
    ? `<tr style="font-weight:700;background:#f6f8f4"><td>TOTAL</td><td class="num">${FMT(totalVol)}</td><td></td><td class="num">${FMT(totalReduce)}</td></tr>`
    : '';
  document.getElementById('catPopupBody').innerHTML = entradas.length
    ? filas.join('') + totalRow
    : '<tr><td colspan="4" class="empty">Sin categorías asociadas.</td></tr>';
  document.getElementById('catPopupBk').classList.add('show');
}
function bindVerCategoriasClicks(bodyId){
  document.querySelectorAll('#'+bodyId+' .btn-ver-cat').forEach(el=>{
    el.onclick=ev=>{ev.stopPropagation();openCatPopup(el.dataset.fol);};
  });
}

// ---- Filas base (deduplicadas por folio, ANTES del filtro cruzado de
// graficas de TAREA 3) de Vencidas/Activas -- se factoriza para
// reutilizarse tanto en la tabla como en las 3 graficas del panel.
function filasBaseVen(cats){
  const c1conHijos=new Set(cats.filter(c=>c.nivel==='C2').map(c=>c.categoria.split('/')[1]));
  const fuente=cats.filter(c=>c.nivel==='C2' || !c1conHijos.has(c.categoria));
  const vistos=new Set(); const rows=[];
  fuente.forEach(c=>c.iniciativas.forEach(i=>{
    if(i.retrazado>0 && AGR.includes(i.agrup) && ESTADOS_ACTIVOS.includes(i.estado) && !vistos.has(i.folio)){
      vistos.add(i.folio);
      rows.push({...i,categoria:c.categoria});
    }
  }));
  return rows;
}
function filasBaseAct(cats){
  const c1conHijos=new Set(cats.filter(c=>c.nivel==='C2').map(c=>c.categoria.split('/')[1]));
  const fuente=cats.filter(c=>c.nivel==='C2' || !c1conHijos.has(c.categoria));
  const vistos=new Set(); const rows=[];
  fuente.forEach(c=>c.iniciativas.forEach(i=>{
    if(AGR.includes(i.agrup) && ESTADOS_ACTIVOS.includes(i.estado) && !vistos.has(i.folio)){
      vistos.add(i.folio);
      rows.push({...i,categoria:c.categoria});
    }
  }));
  // Iniciativas activas sin ninguna categoria reconocida. No hay categoria
  // de la que heredar dueños, asi que el filtro global se aplica a los de la
  // propia iniciativa (pasaFiltroIniciativa).
  (P.iniciativas_sin_categoria||[]).forEach(i=>{
    if(AGR.includes(i.agrup) && ESTADOS_ACTIVOS.includes(i.estado) && !vistos.has(i.folio)
       && pasaFiltroIniciativa(i)){
      vistos.add(i.folio);
      rows.push(i);
    }
  });
  return rows;
}
// Filtro global para una iniciativa SIN categoria: mismos cuatro filtros y
// mismo AND que pasaFiltroGlobal, pero sobre los dueños que trae la propia
// iniciativa (LeerIniciativasSinCategoria: po=Problem.OwnerProblem,
// so=Problem.OwnerServicio, director=Problem.Direccion, manager derivado del
// SO por CatPersona). Un dueño vacio no coincide con un filtro activo; un
// filtro vacio no restringe. Las iniciativas con categoria NO pasan por
// aqui: siguen filtrandose por su categoria en currentCats().
function pasaFiltroIniciativa(i){
  if(fDir && i.director!==fDir) return false;
  if(fPO && i.po!==fPO) return false;
  if(fMgr && i.manager!==fMgr) return false;
  if(fSO && i.so!==fSO) return false;
  return true;
}
// Aplica el filtro cruzado de graficas (TAREA 3) de una pestaña sobre un
// arreglo de filas, omitiendo (si se indica) una de las 3 dimensiones --
// asi cada grafica se recalcula en base a las OTRAS selecciones, no la
// propia (patron estandar de cross-filter: la grafica sigue mostrando
// todas las opciones posibles dado lo demas ya filtrado).
function aplicarFiltroGraf(rows, est, omitir){
  return rows.filter(r=>{
    if(omitir!=='dim' && est.dimVal && (r[est.dim]||'') !== est.dimVal) return false;
    if(omitir!=='agrup' && est.agrup && r.agrup!==est.agrup) return false;
    if(omitir!=='estado' && est.estado && r.estado!==est.estado) return false;
    return true;
  });
}

// ---- Vencidas ----
function renderVen(cats){
  const rows=aplicarFiltroGraf(filasBaseVen(cats), filtroGraf.ven, null);
  rows.sort((a,b)=>b.retrazado-a.retrazado);
  document.getElementById('bodyVen').innerHTML = rows.length? rows.map(x=>{
    const camb=[x.n_analisis,x.n_solucion,x.n_cierre].reduce((a,b)=>a+(b||0),0);
    return `<tr><td><button class="btn-ver-cat" data-fol="${Escape.attr(x.folio)}">Ver categorías</button></td><td>${esc(x.folio)}</td><td>${esc(x.titulo||'—')}</td>
      <td><span class="chip" style="background:${ACOLOR[x.agrup]}33;color:${TINTA_CHIP}">${esc(x.agrup)}</span></td>
      <td class="num"><b>${FMT(x.riesgo_folio)}</b></td><td class="num">${FMT(volumenCategoriasFolio(x.folio))}</td>
      <td><span class="tag-est">${esc(x.estado||'—')}</span></td>
      <td class="fecha-cell"><span class="dot" style="background:${SEMC[x.sem_fecha]}"></span>${fdateSem(x,'f_analisis')}</td>
      <td class="fecha-cell">${fdateSem(x,'f_solucion')}</td><td class="fecha-cell">${fdateSem(x,'f_cierre')}</td>
      <td class="num">${FMT(camb)}</td><td>${esc(x.po||'—')}</td></tr>`;
  }).join('') : '<tr><td colspan="12" class="empty">Sin iniciativas retrasadas ✅</td></tr>';
  const cap=document.getElementById('capVen');
  if(cap) cap.textContent=`${rows.length} iniciativas activas retrasadas`;
  bindVerCategoriasClicks('bodyVen');
  renderPanelGraf('ven', cats);
}

// ---- Detalle de Iniciativas Activas (todas, no solo retrasadas) ----
function renderAct(cats){
  const rows=aplicarFiltroGraf(filasBaseAct(cats), filtroGraf.act, null);
  rows.sort((a,b)=>(b.riesgo_folio||0)-(a.riesgo_folio||0));
  document.getElementById('bodyAct').innerHTML = rows.length? rows.map(x=>{
    const camb=[x.n_analisis,x.n_solucion,x.n_cierre].reduce((a,b)=>a+(b||0),0);
    return `<tr><td><button class="btn-ver-cat" data-fol="${Escape.attr(x.folio)}">Ver categorías</button></td><td>${esc(x.folio)}</td><td>${esc(x.titulo||'—')}</td>
      <td><span class="chip" style="background:${ACOLOR[x.agrup]}33;color:${TINTA_CHIP}">${esc(x.agrup)}</span></td>
      <td class="num"><b>${FMT(x.riesgo_folio)}</b></td><td class="num">${FMT(x.vol_reduce_folio)}</td>
      <td><span class="tag-est">${esc(x.estado||'—')}</span></td>
      <td class="fecha-cell"><span class="dot" style="background:${SEMC[x.sem_fecha]}"></span>${fdateSem(x,'f_analisis')}</td>
      <td class="fecha-cell">${fdateSem(x,'f_solucion')}</td><td class="fecha-cell">${fdateSem(x,'f_cierre')}</td>
      <td class="num">${FMT(camb)}</td><td>${esc(x.po||'—')}</td></tr>`;
  }).join('') : '<tr><td colspan="12" class="empty">Sin iniciativas activas</td></tr>';
  const cap=document.getElementById('capAct');
  if(cap) cap.textContent=`${rows.length} iniciativas activas`;
  bindVerCategoriasClicks('bodyAct');
  renderPanelGraf('act', cats);
}

// ---- Historico de Tickets (drill-down 3 niveles + grafica) ----
// Periodos en orden cronologico (antiguo -> reciente), mismo criterio que
// renderEvol: SLOT de mayor a menor (SLOT alto = mas viejo, 0 = actual) y
// Mes de menor a mayor (los numeros de mes ya son cronologicos).
function periodosOrden(){
  return modoTiempo==='mes' ? [...P.mes_nums].sort((a,b)=>a-b) : [...P.slot_nums].sort((a,b)=>b-a);
}
function etiquetasPeriodos(){
  const nums=periodosOrden();
  return modoTiempo==='mes'
    ? nums.map(m=>P.meses[P.mes_nums.indexOf(m)])
    : nums.map(s=>s===0?'0-30d':((s*30+1)+'-'+((s+1)*30)));
}
function valoresPeriodos(node){
  return periodosOrden().map(n=>volSlotOMes(node,n));
}
function sumaValores(...arrs){
  return periodosOrden().map((_,i)=>arrs.reduce((s,a)=>s+(a[i]||0),0));
}
// Delta entre el periodo actual (SLOT 0 / mes en curso) y el inmediato
// anterior, sobre un arreglo de valores ya en el orden de periodosOrden().
function deltaDeValores(valores){
  const nums=periodosOrden();
  const actual = modoTiempo==='mes' ? P.mes_actual : 0;
  const anterior = modoTiempo==='mes' ? (P.mes_actual>1?P.mes_actual-1:12) : 1;
  const iA=nums.indexOf(actual), iP=nums.indexOf(anterior);
  return (iA>=0?valores[iA]:0)-(iP>=0?valores[iP]:0);
}
function idxPeriodoActual(){
  const nums=periodosOrden();
  return nums.indexOf(modoTiempo==='mes'?P.mes_actual:0);
}
// Hojas (Categoria completa, ultimo nivel real) segun el filtro vigente de
// Director/PO -- a diferencia de hojasSinIniciativa(), aqui se incluyen
// TODAS las hojas (tengan o no iniciativa, tengan o no volumen), porque
// esta tabla es un historico completo, no solo "sin iniciativa".
function currentCatsV2Hojas(){
  return (P.categorias_v2||[]).filter(cv=>{
    if(!cv.es_hoja) return false;
    if(!pasaFiltroGlobal(cv)) return false;
    return true;
  });
}
// Agrupa las hojas vigentes en C1 -> C1&C2 -> [hojas], igual patron que
// renderSin (reutilizado tanto por renderHist como por graficarHist).
function construirGruposHist(){
  const hojas=currentCatsV2Hojas();
  const grupos={};
  hojas.forEach(hj=>{
    const partes=hj.categoria.split('/');
    const c1=partes[1];
    const c1c2=partes.length>=3 ? ('/'+partes[1]+'/'+partes[2]) : hj.categoria;
    grupos[c1]=grupos[c1]||{};
    (grupos[c1][c1c2]=grupos[c1][c1c2]||[]).push(hj);
  });
  return grupos;
}

// Seleccion para graficar: se puede marcar en cualquier nivel (1, 2 o 3) a
// la vez -- se guarda como claves "nivel|categoria". Al graficar, el
// selector de nivel filtra SOLO las marcas de ese nivel (las demas se
// ignoran sin desmarcarse).
let histSeleccion=new Set();
let chartHist=null;
function histKey(nivel,categoria){ return nivel+'|'+categoria; }
function histMarcado(nivel,categoria){ return histSeleccion.has(histKey(nivel,categoria)); }
function histChk(nivel,categoria){
  return `<input type="checkbox" class="hist-chk" data-nivel="${nivel}" data-cat="${encodeURIComponent(categoria)}"${histMarcado(nivel,categoria)?' checked':''}>`;
}

function renderHeadHist(){
  const labels=etiquetasPeriodos();
  let h='<th></th><th>Categoría</th>';
  labels.forEach(l=>{h+=`<th class="num">${esc(l)}</th>`;});
  h+='<th class="num">Tend.</th>';
  const thead=document.getElementById('theadHist');
  if(thead) thead.innerHTML=h;
}

function renderHist(){
  const grupos=construirGruposHist();
  const nums=periodosOrden();
  const iAct=idxPeriodoActual();
  const valGrupoC1C2=nodos=>sumaValores(...nodos.map(valoresPeriodos));
  const valGrupoC1=c1=>sumaValores(...Object.values(grupos[c1]).map(valGrupoC1C2));

  let hcuerpo='';
  const totalGeneral=nums.map(()=>0);
  Object.keys(grupos).sort((a,b)=>{
    const va=valGrupoC1(a), vb=valGrupoC1(b);
    return (vb[iAct]||0)-(va[iAct]||0);
  }).forEach((c1,idx)=>{
    const valC1=valGrupoC1(c1);
    valC1.forEach((v,i)=>totalGeneral[i]+=v);
    const deltaC1=deltaDeValores(valC1);
    hcuerpo+=`<tr class="c1row" data-g="h${idx}">
      <td>${histChk(1,c1)}</td>
      <td>${esc(c1)}</td>
      ${valC1.map(v=>`<td class="num">${FMT(v)}</td>`).join('')}
      <td class="num">${tend(deltaC1)}</td></tr>`;
    Object.keys(grupos[c1]).sort((a,b)=>{
      const va=valGrupoC1C2(grupos[c1][a]), vb=valGrupoC1C2(grupos[c1][b]);
      return (vb[iAct]||0)-(va[iAct]||0);
    }).forEach((c1c2,jdx)=>{
      const nodos=grupos[c1][c1c2];
      const valC2=valGrupoC1C2(nodos);
      const deltaC2=deltaDeValores(valC2);
      const gid='h'+idx+'_'+jdx;
      const esHojaC2=nodos.length===1 && nodos[0].categoria===c1c2;
      if(esHojaC2){
        hcuerpo+=`<tr class="c2row h${idx}"><td>${histChk(2,c1c2)}</td><td>${esc(c1c2)}</td>
          ${valC2.map(v=>`<td class="num">${FMT(v)}</td>`).join('')}
          <td class="num">${tend(deltaC2)}</td></tr>`;
      }else{
        hcuerpo+=`<tr class="c2row h${idx} c2exp" data-g2="${gid}"><td>${histChk(2,c1c2)}</td><td>${esc(c1c2)}</td>
          ${valC2.map(v=>`<td class="num">${FMT(v)}</td>`).join('')}
          <td class="num">${tend(deltaC2)}</td></tr>`;
        nodos.slice().sort((a,b)=>volSlotOMes(b,nums[iAct])-volSlotOMes(a,nums[iAct])).forEach(n=>{
          const valC3=valoresPeriodos(n);
          const deltaC3=deltaDeValores(valC3);
          const nombreCorto=n.categoria.split('/').pop();
          hcuerpo+=`<tr class="c3row h${idx} ${gid}"><td>${histChk(3,n.categoria)}</td><td style="padding-left:34px;color:#5e5e5f">${esc(nombreCorto)}</td>
            ${valC3.map(v=>`<td class="num">${FMT(v)}</td>`).join('')}
            <td class="num">${tend(deltaC3)}</td></tr>`;
        });
      }
    });
  });
  const deltaTotal=deltaDeValores(totalGeneral);
  hcuerpo+=`<tr style="font-weight:700;background:#f6f8f4"><td></td><td>TOTAL</td>
    ${totalGeneral.map(v=>`<td class="num">${FMT(v)}</td>`).join('')}
    <td class="num">${tend(deltaTotal)}</td></tr>`;
  document.getElementById('bodyHist').innerHTML=hcuerpo||
    `<tr><td colspan="${nums.length+3}" class="empty">Sin datos</td></tr>`;
  bindC1toggle('bodyHist');
  bindC2toggle('bodyHist');
  bindHistCheckboxes();
}

function bindHistCheckboxes(){
  document.querySelectorAll('#bodyHist .hist-chk').forEach(chk=>{
    chk.onclick=e=>e.stopPropagation();   // no togglear el drill-down al marcar
    chk.onchange=e=>{
      const nivel=parseInt(e.target.dataset.nivel,10);
      const categoria=decodeURIComponent(e.target.dataset.cat);
      setHistMarca(nivel,categoria,e.target.checked);
      propagarHistDescendientes(nivel,categoria,e.target.checked);
    };
  });
}
function setHistMarca(nivel,categoria,marcar){
  const key=histKey(nivel,categoria);
  if(marcar) histSeleccion.add(key); else histSeleccion.delete(key);
}
// Al marcar/desmarcar un nivel 1 o 2, propaga la misma marca a sus niveles
// inferiores (hijos): actualiza histSeleccion y el checkbox visible de cada
// descendiente, sin re-renderizar toda la tabla (para no perder el
// drill-down abierto/cerrado que tenia el usuario).
function propagarHistDescendientes(nivel,categoria,marcar){
  const grupos=construirGruposHist();
  const claves=[];
  if(nivel===1){
    const hijos=grupos[categoria]||{};
    Object.keys(hijos).forEach(c1c2=>{
      claves.push([2,c1c2]);
      hijos[c1c2].forEach(n=>claves.push([3,n.categoria]));
    });
  } else if(nivel===2){
    const c1=categoria.split('/')[1];
    const nodos=(grupos[c1] && grupos[c1][categoria])||[];
    nodos.forEach(n=>claves.push([3,n.categoria]));
  }
  claves.forEach(([niv,cat])=>{
    setHistMarca(niv,cat,marcar);
    const sel='#bodyHist .hist-chk[data-nivel="'+niv+'"][data-cat="'+encodeURIComponent(cat)+'"]';
    document.querySelectorAll(sel).forEach(el=>{ el.checked=marcar; });
  });
}

// Grafica SOLO las marcas del nivel elegido en #selNivelGraf, sin importar
// que tambien haya marcas en otros niveles (esas se ignoran, no se pierden).
// Las claves de histSeleccion se comparan con nivel como NUMERO (histKey usa
// nivel numerico y aqui se parsea con parseInt) -- el bug reportado de que
// "graficar solo las seleccionadas del nivel elegido no funciona" se debia a
// que categoria puede contener '|' (ninguna categoria real lo trae, pero
// ademas decodeURIComponent no se aplicaba sobre la clave, solo sobre el
// dataset del checkbox) -- se valida aqui con datos reales que el set
// histSeleccion contiene exactamente las claves nivel|categoria esperadas.
function graficarHist(){
  const grupos=construirGruposHist();
  const nivel=parseInt(document.getElementById('selNivelGraf').value,10);
  const tipo=document.getElementById('selTipoGrafHist').value;   // bar|line|pie
  const labels=etiquetasPeriodos();
  const mapaV2=catV2ByPath();
  const series=[];
  histSeleccion.forEach(key=>{
    const i=key.indexOf('|');
    const nivelMarca=parseInt(key.slice(0,i),10), categoria=key.slice(i+1);
    if(nivelMarca!==nivel) return;
    if(nivel===1){
      if(!grupos[categoria]) return;
      const val=sumaValores(...Object.values(grupos[categoria]).map(nodos=>sumaValores(...nodos.map(valoresPeriodos))));
      series.push({label:categoria, data:val});
    } else if(nivel===2){
      const c1=categoria.split('/')[1];
      const nodos=grupos[c1] && grupos[c1][categoria];
      if(!nodos) return;
      series.push({label:categoria, data:sumaValores(...nodos.map(valoresPeriodos))});
    } else {
      const n=mapaV2.get(categoria);
      if(!n) return;
      series.push({label:categoria.split('/').pop(), data:valoresPeriodos(n)});
    }
  });
  if(!series.length){
    alert(`Marca al menos una categoría de nivel ${nivel} para graficar.`);
    return;
  }
  const colores=PALETA_CATEGORICA;
  const ctx=document.getElementById('chartHistFull');
  const leyenda=document.getElementById('histChartPopupLegend');
  if(chartHist) chartHist.destroy();
  let cfg;
  if(tipo==='pie'){
    // Pie: un solo valor por serie (el del periodo actual: SLOT 0 / mes en
    // curso), ordenado de mayor a menor (TAREA 5). Cantidad y % se muestran
    // en una leyenda propia (Chart.js no trae eso en su leyenda por defecto).
    const iAct=idxPeriodoActual();
    const pieSeries=series.map(s=>({label:s.label,valor:s.data[iAct]||0}))
      .sort((a,b)=>b.valor-a.valor);
    const totalPie=pieSeries.reduce((s,x)=>s+x.valor,0);
    cfg={type:'pie',data:{labels:pieSeries.map(s=>s.label),
      datasets:[{data:pieSeries.map(s=>s.valor),
        backgroundColor:pieSeries.map((_,i)=>colores[i%colores.length])}]},
      options:{responsive:true,maintainAspectRatio:false,plugins:{legend:{display:false},
        tooltip:{callbacks:{label:c=>{
          const pct=totalPie>0?c.raw/totalPie:0;
          return c.label+': '+FMT(c.raw)+' ('+PCT(pct)+')';
        }}}}}};
    leyenda.innerHTML=pieSeries.map((s,i)=>{
      const pct=totalPie>0?s.valor/totalPie:0;
      return `<span><i style="background:${colores[i%colores.length]}"></i>${esc(s.label)}: ${FMT(s.valor)} (${PCT(pct)})</span>`;
    }).join('');
    leyenda.style.display='flex';
  } else {
    // Barras: series ordenadas de mayor a menor segun el TOTAL de todos los
    // periodos analizados (no solo el periodo actual) -- TAREA 5. Lineas no
    // se reordena (no fue pedido y reordenar cambiaria el orden de la
    // leyenda sin afectar la lectura de tendencia, que es lo relevante ahi).
    const seriesOrdenadas = tipo==='bar'
      ? series.slice().sort((a,b)=>b.data.reduce((s,v)=>s+v,0)-a.data.reduce((s,v)=>s+v,0))
      : series;
    // Las cifras de los extremos son de la vista de LINEAS: son el primer y
    // el ultimo punto de una serie en el tiempo. En la vista de barras cada
    // barra es un periodo suelto y no hay "extremos" que leer, asi que esa se
    // queda como estaba.
    cfg={type:tipo,plugins:tipo==='line'?[CIFRAS_EXTREMOS]:[],data:{labels,
      datasets:seriesOrdenadas.map((s,i)=>({label:s.label,data:s.data,
        borderColor:colores[i%colores.length],
        backgroundColor: tipo==='line' ? colores[i%colores.length]+'33' : colores[i%colores.length],
        fill:tipo==='line', tension:.3}))},
      options:{responsive:true,maintainAspectRatio:false,plugins:{legend:{display:true,position:'bottom'}},
        scales:{y:{beginAtZero:true,ticks:{callback:v=>FMT(v)}}}}};
    leyenda.style.display='none';
    leyenda.innerHTML='';
  }
  // Mostrar el popup ANTES de crear el chart: si el canvas se crea dentro
  // de un contenedor con display:none, Chart.js mide 0x0 en ese instante y
  // un pie/doughnut se queda con radio 0 (invisible) aunque el contenedor
  // se muestre despues -- a diferencia de barras/lineas, que si se
  // redibujan bien con el resize posterior.
  const nombreNivel={1:'C1',2:'C1&C2',3:'Categoría completa'}[nivel];
  document.getElementById('histChartPopupTitle').textContent=
    `Histórico de Tickets · Nivel ${nivel} (${nombreNivel}) · ${series.length} seleccionada(s)`;
  document.getElementById('histChartPopupBk').classList.add('show');
  chartHist=new Chart(ctx,cfg);
}

// ---- helpers de interaccion ----
// Nota: las filas c3row comparten la clase "h${idx}"/"s${idx}" de su C1
// ancestro (ademas de su propia clase g2 "h${idx}_{jdx}"), para poder
// limpiarlas al colapsar el C1 (ver abajo). Bug corregido: antes, el toggle
// de C1 hacia ...toggle('show') SIN direccion sobre TODO lo que compartiera
// esa clase -- como las c3row tambien la comparten, expandir un C1 ya
// mostraba de una vez TODOS sus C3 (saltandose el nivel C2), y luego un
// clic en un C2 especifico volvia a hacer toggle sobre esos mismos C3 (que
// ya estaban "show"), OCULTANDOLOS en vez de mostrarlos -- por eso marcar
// casillas de nivel 3 era inconsistente/parecia no funcionar. Ahora C1 solo
// fuerza show/hide en sus C2 directos; al colapsar el C1 tambien se resetea
// cualquier C2 expandido y se ocultan sus C3, para que la proxima expansion
// arranque siempre en el mismo estado (nivel 2 visible, nivel 3 oculto).
function bindC1toggle(bodyId){
  document.querySelectorAll('#'+bodyId+' .c1row').forEach(row=>{
    row.onclick=e=>{ if(e.target.classList.contains('catclick'))return;
      const abrir=!row.classList.contains('open');
      row.classList.toggle('open',abrir);
      document.querySelectorAll('#'+bodyId+' .c2row.'+row.dataset.g).forEach(r=>r.classList.toggle('show',abrir));
      if(!abrir){
        // .c2exp (no solo .c2row.c2exp): en el Detalle tambien se expanden
        // las c3row que tienen hijos (ver bindArbolToggle).
        document.querySelectorAll('#'+bodyId+' .c2exp.'+row.dataset.g).forEach(r=>r.classList.remove('open'));
        document.querySelectorAll('#'+bodyId+' .c3row.'+row.dataset.g).forEach(r=>r.classList.remove('show'));
      }
    };
  });
}
// Toggle del tercer nivel (C2 -> Categoria completa) en [SEC-SIN] e Historico.
function bindC2toggle(bodyId){
  document.querySelectorAll('#'+bodyId+' .c2exp').forEach(row=>{
    row.onclick=e=>{
      const abrir=!row.classList.contains('open');
      row.classList.toggle('open',abrir);
      document.querySelectorAll('#'+bodyId+' .'+row.dataset.g2).forEach(r=>r.classList.toggle('show',abrir));
    };
  });
}
// Toggle de varios niveles del Detalle (C2 -> C3 -> C4 ...): abrir muestra
// solo los hijos directos (data-p); cerrar oculta y cierra todo el subarbol
// (cada fila lleva la clase de todos sus ancestros), para que la siguiente
// expansion arranque siempre colapsada.
function bindArbolToggle(bodyId){
  document.querySelectorAll('#'+bodyId+' .c2exp').forEach(row=>{
    row.onclick=e=>{ if(e.target.classList.contains('catclick'))return;
      const abrir=!row.classList.contains('open');
      const g=row.dataset.g2;
      row.classList.toggle('open',abrir);
      if(abrir) document.querySelectorAll('#'+bodyId+' [data-p="'+g+'"]').forEach(r=>r.classList.add('show'));
      else document.querySelectorAll('#'+bodyId+' .'+g).forEach(r=>{ r.classList.remove('show'); r.classList.remove('open'); });
    };
  });
}
function bindCatClicks(){
  document.querySelectorAll('.catclick').forEach(el=>{
    el.onclick=ev=>{ev.stopPropagation();openModal(decodeURIComponent(el.dataset.cat));};
  });
}

// ---- Modal detalle de iniciativas por categoria ----
let modalCat=null;
function openModal(cat){
  const c=P.categorias.find(x=>x.categoria===cat);
  if(!c)return;
  modalCat=c;
  document.getElementById('chkCerradas').checked=false;
  renderModalBody();
  document.getElementById('modalBk').classList.add('show');
}
function renderModalBody(){
  const c=modalCat; if(!c)return;
  const verCerradas=document.getElementById('chkCerradas').checked;
  // Punto 1: excluir iniciativas con agrupador ReqOpr del detalle.
  const seen=new Set();
  let inis=c.iniciativas.filter(i=>{
    if(i.agrup==='ReqOpr') return false;
    if(seen.has(i.folio))return false;seen.add(i.folio);return true;
  });
  if(!verCerradas) inis=inis.filter(i=>ESTADOS_ACTIVOS.includes(i.estado));
  // ordenar por Tickets Riesgo del folio (suma de SOLO sus iniciativas
  // retrasadas, riesgo_folio) desc -- no confundir con vol_reduce_folio,
  // que suma todas las filas del folio sin filtrar por retraso.
  inis.sort((a,b)=>(b.riesgo_folio||0)-(a.riesgo_folio||0));
  const activasSinReq=c.iniciativas.filter(i=>i.agrup!=='ReqOpr' && ESTADOS_ACTIVOS.includes(i.estado));
  const nAct=new Set(activasSinReq.map(i=>i.folio)).size;
  const nCer=new Set(c.iniciativas.filter(i=>i.agrup!=='ReqOpr' && i.estado==='Cerrado').map(i=>i.folio)).size;
  document.getElementById('modalTitle').textContent=c.categoria;
  const lm=document.getElementById('ligaModal');
  if(lm && LIGA_DETALLE) lm.style.display='inline-block';
  document.getElementById('modalSub').textContent=
    `Volumen actual: ${FMT(volActualDe(c))} · Con iniciativa activa: ${FMT(c.ini_total)} (${PCT(c.pct_inic)}) · `
    +`${nAct} activas · ${nCer} cerradas`;
  document.getElementById('modalBody').innerHTML = inis.length? inis.map(i=>{
    const obs=(i.observaciones||'').trim();
    // POP-1: el folio siempre se muestra como liga -- el disparador de
    // POP-2 (detalle del Problem) ya no depende de que existan observaciones.
    const folioCell = `<span class="folioclick" style="color:var(--accent);cursor:pointer;text-decoration:underline dotted"
           data-obs="${Escape.attr(obs)}" data-fol="${Escape.attr(i.folio)}"
           data-titulo="${Escape.attr(i.titulo_problem||'')}"
           data-desc="${Escape.attr(i.descripcion||'')}"
           title="Ver detalle del Problem">${esc(i.folio)}</span>`;
    return `<tr><td>${folioCell}</td><td>${esc(i.titulo||'—')}</td>
     <td><span class="chip" style="background:${(ACOLOR[i.agrup]||'#eeeeee')}33;color:${TINTA_CHIP}">${esc(i.agrup||'—')}</span></td>
     <td class="num">${FMT(i.riesgo_folio)}</td>
     <td class="fecha-cell"><span class="dot" style="background:${SEMC[i.sem_fecha]}"></span>${fdateSem(i,'f_analisis')}</td>
     <td class="fecha-cell">${fdateSem(i,'f_solucion')}</td><td class="fecha-cell">${fdateSem(i,'f_cierre')}</td>
     <td class="num"${i.antiguedad!=null?` title="${Escape.attr(Duracion.dias(i.antiguedad)+' ('+i.antiguedad+' días)')}"`:''}>${i.antiguedad!=null?esc(Duracion.dias(i.antiguedad,{corto:true})):'—'}</td>
     <td><span class="tag-est">${esc(i.estado||'—')}</span></td><td>${esc(i.po||'—')}</td><td>${esc(i.so||'—')}</td></tr>`;
   }).join('') : `<tr><td colspan="11" class="empty">${verCerradas?'Esta categoría no tiene iniciativas registradas.':'Sin iniciativas activas. Marca la casilla para ver las cerradas.'}</td></tr>`;
  // click en folio -> POP-2 (Folio, Titulo, Descripcion y Observaciones del Problem)
  document.querySelectorAll('#modalBody .folioclick').forEach(el=>{
    el.onclick=()=>{
      document.getElementById('obsTitle').textContent='Detalle del Problem · '+el.dataset.fol;
      document.getElementById('obsFolio').textContent=el.dataset.fol;
      document.getElementById('obsTitulo').textContent=el.dataset.titulo||'—';
      document.getElementById('obsDescripcion').textContent=el.dataset.desc||'—';
      document.getElementById('obsBody').textContent=el.dataset.obs||'—';
      document.getElementById('obsBk').classList.add('show');
    };
  });
}
document.getElementById('chkCerradas').onchange=renderModalBody;
document.getElementById('obsClose').onclick=()=>document.getElementById('obsBk').classList.remove('show');
document.getElementById('obsBk').onclick=e=>{if(e.target.id==='obsBk')e.currentTarget.classList.remove('show');};
document.getElementById('modalClose').onclick=()=>document.getElementById('modalBk').classList.remove('show');
document.getElementById('modalBk').onclick=e=>{if(e.target.id==='modalBk')e.currentTarget.classList.remove('show');};
document.getElementById('catPopupClose').onclick=()=>document.getElementById('catPopupBk').classList.remove('show');
document.getElementById('catPopupBk').onclick=e=>{if(e.target.id==='catPopupBk')e.currentTarget.classList.remove('show');};
document.getElementById('histChartPopupClose').onclick=()=>document.getElementById('histChartPopupBk').classList.remove('show');
document.getElementById('histChartPopupBk').onclick=e=>{if(e.target.id==='histChartPopupBk')e.currentTarget.classList.remove('show');};
document.getElementById('btnAyuda').onclick=()=>document.getElementById('ayudaBk').classList.add('show');
document.getElementById('ayudaClose').onclick=()=>document.getElementById('ayudaBk').classList.remove('show');
document.getElementById('ayudaBk').onclick=e=>{if(e.target.id==='ayudaBk')e.currentTarget.classList.remove('show');};

// ---- render maestro ----
function renderAll(){
  const cats=currentCats();   // detalle drill-down (C1 + C2)
  const agg=aggCats();        // totales sin duplicar (solo C1)
  const subPartes=[];
  if(fPO) subPartes.push('Product Owner: '+fPO);
  else if(fDir) subPartes.push('Director: '+fDir);
  if(fSO) subPartes.push('Service Owner: '+fSO);
  else if(fMgr) subPartes.push('Manager: '+fMgr);
  if(tipoRegistro!=='todos') subPartes.push('Solo '+TIPOS_REGISTRO[tipoRegistro]);
  if(tiATi.sin) subPartes.push(textoEstadoTIaTI());
  const sub = subPartes.length ? subPartes.join(' · ') : 'Resumen general — todos los tickets';
  document.getElementById('subhead').textContent=sub;
  const esMes = modoTiempo==='mes';
  document.getElementById('tituloEvol').textContent = esMes
    ? 'Evolución de Tickets por Mes (antiguo → reciente)'
    : 'Evolución de Tickets por SLOT (30 días c/u · antiguo → reciente)';
  document.getElementById('tituloDona').textContent = esMes
    ? 'Composición del Volumen Actual (Mes Actual)'
    : 'Composición del Volumen Actual (SLOT 0)';
  const foot=document.getElementById('footModo');
  if(foot) foot.textContent = esMes ? 'Cálculo por Mes calendario.' : 'Cálculo por SLOT.';
  pedirAutomatizados(modoTiempo);
  pedirSoria(modoTiempo);
  pintarTIaTI(agg);
  renderKPIs(agg, cats); renderEvol(agg); renderDona(agg);
  renderDet(cats); renderSin(cats); renderVen(cats); renderAct(cats);
  renderHeadHist(); renderHist();
  // Seccion de resumen: sin filtro -> agregado por Director; con Director
  // seleccionado y sin PO -> agregado por PO de ese Director; con PO
  // seleccionado (con o sin Director) -> oculta (igual que antes).
  const modoResumen = (!fDir && !fPO) ? 'director' : (fDir && !fPO) ? 'po' : 'oculto';
  document.getElementById('secResumen').style.display = modoResumen==='oculto'?'none':'block';
  if(modoResumen==='director') renderResumen();
  else if(modoResumen==='po') renderResumenPorPO(fDir);
  if(modoResumen!=='oculto') renderChartEstados(cats);
}

// EL DETALLE SE PIDE APARTE, YA FILTRADO
// --------------------------------------
// El payload del tablero no trae tickets individuales (son decenas de miles
// de filas que solo sirven al exportar). Al pulsar el boton se elige un
// periodo en #descargaBk -Último slot, Mes pasado, Año o Rango personalizado;
// ver periodoDescarga- y se pide a handlers/experiencia_exportar.ashx ese
// periodo con los cuatro filtros de dueños y "TI a TI"; sin filtros puestos,
// todos los del periodo. No hereda tipo de registro, "Ver por" ni la
// seleccion de graficas: el handler no los acepta. El servidor filtra por
// fecha en SQL y devuelve solo los tickets que van al libro, sin tope.
const EXPORT_URL = new URL('../handlers/experiencia_exportar.ashx', BASE).href;

/* === PERIODO DESCARGA (inicio) ===
   Sin document ni P: todo entra por parametro, para que
   tools/tests/PeriodoDescargaSmoke.js lo ejecute tal cual con cualquier "hoy".
   Devuelve {params, inicio, fin, etiqueta} -params va tal cual a la URL del
   handler; inicio/fin son los dias aaaa-mm-dd que debe cubrir el libro, los
   dos incluidos- o {error}. */
var DESCARGA_MESES = ['Enero','Febrero','Marzo','Abril','Mayo','Junio','Julio',
  'Agosto','Septiembre','Octubre','Noviembre','Diciembre'];
var DESCARGA_DIAS_MAX = 366;   // = ExperienciaQueries.DIAS_MAX_RANGO
function diaLocalISO(d) {
  return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' +
    String(d.getDate()).padStart(2, '0');
}
function periodoDescarga(opcion, hoy, desde, hasta) {
  if (opcion === 'slot') {
    // El SLOT 0 del tablero, tal cual lo define la base: modo=slot lee
    // vw_TicketsSlotsBase WHERE Slot = 0, la misma base del KPI en "Ver por
    // SLOT". Los dias del SLOT los fija vw_Tickets.Slot en SQL, no el
    // navegador: inicio/fin van en null y el libro rotula el rango con las
    // fechas de registro que lleguen (ver rangoReal).
    return { params: { modo: 'slot' }, inicio: null, fin: null, etiqueta: 'Último slot (SLOT 0)' };
  }
  if (opcion === 'mes') {
    // El mes calendario anterior al de hoy, completo: el 8 y el 31 de octubre
    // dan septiembre; en enero, diciembre del año anterior. El dia 0 del mes
    // en curso es el ultimo del anterior. Va por modo=mes, el mismo export
    // por Anio/Mes ya validado contra el KPI del tablero.
    var ini = new Date(hoy.getFullYear(), hoy.getMonth() - 1, 1);
    var fin = new Date(hoy.getFullYear(), hoy.getMonth(), 0);
    return {
      params: { modo: 'mes', anio: String(ini.getFullYear()), mes: String(ini.getMonth() + 1) },
      inicio: diaLocalISO(ini), fin: diaLocalISO(fin),
      etiqueta: DESCARGA_MESES[ini.getMonth()] + ' ' + ini.getFullYear(),
    };
  }
  if (opcion === 'anio') {
    // El año en curso, sin elegir: del 1-ene al ultimo mes CERRADO, nunca el
    // mes en curso -el ultimo dia del mes anterior a hoy, el mismo fin que
    // "Mes pasado"-. En enero el año en curso aun no tiene mes cerrado: el
    // ultimo es diciembre del anterior, asi que sale ese año completo.
    var cierre = new Date(hoy.getFullYear(), hoy.getMonth(), 0);
    var y = cierre.getFullYear();
    var finAnio = diaLocalISO(cierre);
    return {
      params: { modo: 'rango', fechaInicio: y + '-01-01', fechaFin: finAnio },
      inicio: y + '-01-01', fin: finAnio, etiqueta: 'Año ' + y,
    };
  }
  if (opcion === 'rango') {
    var re = /^\d{4}-\d{2}-\d{2}$/;
    if (!re.test(desde || '') || !re.test(hasta || '')) return { error: 'Indica las dos fechas: Desde y Hasta.' };
    if (desde > hasta) return { error: 'La fecha Desde no puede ser posterior a Hasta.' };
    var a = desde.split('-').map(Number), b = hasta.split('-').map(Number);
    var dias = (Date.UTC(b[0], b[1] - 1, b[2]) - Date.UTC(a[0], a[1] - 1, a[2])) / 86400000 + 1;
    if (dias > DESCARGA_DIAS_MAX) return { error: 'El rango no puede pasar de ' + DESCARGA_DIAS_MAX + ' días.' };
    return {
      params: { modo: 'rango', fechaInicio: desde, fechaFin: hasta },
      inicio: desde, fin: hasta, etiqueta: desde + ' a ' + hasta,
    };
  }
  return { error: 'Elige una opción.' };
}
// Primer y ultimo dia (aaaa-mm-dd) de registro de los tickets recibidos; para
// rotular "Último slot", cuyo rango no conoce el navegador.
function rangoReal(tickets) {
  var min = null, max = null;
  tickets.forEach(function (t) {
    var dia = String(t.fecha_registro || '').slice(0, 10);
    if (!dia) return;
    if (min === null || dia < min) min = dia;
    if (max === null || dia > max) max = dia;
  });
  return { inicio: min, fin: max };
}
// Tickets cuya fecha de registro (aaaa-mm-dd hh:mm:ss) cae fuera de los dias
// inicio..fin. El servidor ya filtra; esto comprueba, con lo que llego, que
// el libro no lleve ni un ticket de otro periodo.
function fueraDePeriodo(tickets, inicio, fin) {
  return tickets.filter(function (t) {
    var dia = String(t.fecha_registro || '').slice(0, 10);
    return !(dia >= inicio && dia <= fin);
  }).length;
}
/* === PERIODO DESCARGA (fin) === */

async function pedirTicketsExport(periodo){
  const url=new URL(EXPORT_URL);
  Object.keys(periodo.params).forEach(k=>url.searchParams.set(k, periodo.params[k]));
  [['director',fDir],['po',fPO],['manager',fMgr],['so',fSO]].forEach(([k,v])=>{
    if(v) url.searchParams.set(k, v);
  });
  // "Sin TI a TI": el libro trae el mismo volumen que se ve.
  parametrosTIaTI().forEach(([k,v])=>url.searchParams.set(k, v));
  const resp=await fetch(url.href, {headers: {'Accept': 'application/json'}});
  let datos=null;
  try{ datos=await resp.json(); }catch(e){ /* cuerpo no JSON: se reporta abajo */ }
  // El handler responde {error} con 400/500: se prefiere su mensaje al HTTP.
  if(!resp.ok || !datos || datos.error)
    throw new Error((datos && datos.error) || ('HTTP '+resp.status+' '+resp.statusText));
  return datos;
}

// SheetJS se trae la primera vez que se pulsa el boton, no al cargar el
// tablero: son 250 KB que la mayoria de las visitas no necesita. La ruta se
// resuelve contra BASE (la carpeta de ESTE archivo) porque embebido en
// dashboard.html el documento vive un nivel mas arriba; ademas, ahi el
// montador borra los <script> de experiencia.html, asi que una etiqueta en el
// marcado no serviria para la pestaña.
let xlsxCargando=null;
function cargarXLSX(){
  if(window.XLSX) return Promise.resolve(window.XLSX);
  if(!xlsxCargando){
    xlsxCargando=new Promise((listo,fallo)=>{
      const s=document.createElement('script');
      s.src=new URL('vendor/xlsx.mini.min.js', BASE).href;
      s.onload=()=>listo(window.XLSX);
      s.onerror=()=>{ xlsxCargando=null; fallo(new Error('no se pudo cargar '+s.src)); };
      document.head.appendChild(s);
    });
  }
  return xlsxCargando;
}

/* === LIBRO XLSX (inicio) ===
   No lo carga nadie mas que descargarTickets(); vive aparte para que la
   prueba tools/tests/LibroTicketsSmoke.js pueda ejecutarlo tal cual, sin
   navegador. Entre los dos marcadores no hay nada del tablero: ni P, ni
   document, ni filtros. Todo entra por parametro.

   QUE HACE Y POR QUE ASI
   ----------------------
   La hoja que sale de SheetJS es correcta pero pelada: el vendor que trae el
   proyecto (vendor/xlsx.mini.min.js, la build comunitaria 0.18.5) escribe
   anchos de columna, altos de fila, combinaciones y autofiltro, pero NO
   escribe estilos de celda -el `s` de una celda se ignora al guardar- ni
   paneles congelados. Se comprobo: un libro con `fill` y `!freeze` sale sin
   `fills` en styles.xml y sin `<pane>` en la hoja.

   Asi que el libro se arma con SheetJS como siempre -mismas filas, mismas
   columnas, mismos valores- y despues se le retocan DOS piezas del .xlsx ya
   generado, con el mismo vendor (XLSX.CFB, que lee y escribe el zip):

     xl/styles.xml            se sustituye por la hoja de estilos de abajo
     xl/worksheets/sheet1.xml se le mete el <pane> congelado y un s="i" por
                              celda, que apunta a esos estilos

   NO se toca ni un valor: el `s` es una referencia de formato y el texto de
   cada celda es el que puso SheetJS. Nada de esto altera que tickets se
   exportan ni con que campos: eso lo decide descargarTickets().

   La paleta es la del tablero, en acento y no en masa: el verde va en la
   fila de encabezados y en el total, el resto es gris muy claro para las
   filas alternas y texto casi negro. Un libro verde entero seria peor de
   leer que el volcado que ya habia. */
const LibroTickets = (function () {
  'use strict';

  /* Colores en ARGB, como los quiere OOXML (dos digitos de alfa delante).
     El verde es el del tablero; los tenues son ese mismo tono lavado, para
     que el semaforo del Estado no grite. */
  const VERDE = 'FF166534';        // encabezado de la tabla y cifras fuertes
  const VERDE_TENUE = 'FFE7F3EC';
  const AMBAR = 'FF92400E', AMBAR_TENUE = 'FFFDF3E3';
  const ROJO = 'FF991B1B', ROJO_TENUE = 'FFFCE9E9';
  const TINTA = 'FF111827', TINTA_SUAVE = 'FF6B7280';
  const ZEBRA = 'FFF3F6F4';        // fila alterna: gris con una gota de verde
  const LINEA = 'FFE2E6E4';        // borde de la tabla

  /* Los indices de cellXfs que se usan al pintar. El orden importa: es el
     mismo del arreglo `xfs` de HOJA_ESTILOS. */
  const E = {
    BASE: 0, TITULO: 1, SUBTITULO: 2, META_ETIQUETA: 3, META_VALOR: 4,
    META_FUERTE: 5, ENCABEZADO: 6, CELDA: 7, CELDA_ZEBRA: 8,
    CELDA_LARGA: 9, CELDA_LARGA_ZEBRA: 10,
    ESTADO_VERDE: 11, ESTADO_AMBAR: 12, ESTADO_ROJO: 13,
  };

  function fuente(attrs) { return '<font>' + attrs + '<name val="Calibri"/><family val="2"/><scheme val="minor"/></font>'; }
  function relleno(color) { return '<fill><patternFill patternType="solid"><fgColor rgb="' + color + '"/><bgColor indexed="64"/></patternFill></fill>'; }

  /* styles.xml completo. Se escribe entero -y no parcheando el que genera
     SheetJS- porque ese trae una sola fuente, un solo relleno y un solo xf:
     no hay nada que conservar. */
  function hojaEstilos() {
    const fuentes = [
      fuente('<sz val="11"/><color rgb="' + TINTA + '"/>'),                          // 0 base
      fuente('<b/><sz val="16"/><color rgb="' + TINTA + '"/>'),                      // 1 titulo
      fuente('<sz val="10"/><color rgb="' + TINTA_SUAVE + '"/>'),                    // 2 subtitulo
      fuente('<b/><sz val="10"/><color rgb="' + TINTA_SUAVE + '"/>'),                // 3 etiqueta
      fuente('<sz val="10"/><color rgb="' + TINTA + '"/>'),                          // 4 valor
      fuente('<b/><sz val="11"/><color rgb="FFFFFFFF"/>'),                           // 5 encabezado
      fuente('<b/><sz val="10"/><color rgb="' + VERDE + '"/>'),                      // 6 cifra fuerte
      fuente('<b/><sz val="11"/><color rgb="' + VERDE + '"/>'),                      // 7 estado verde
      fuente('<b/><sz val="11"/><color rgb="' + AMBAR + '"/>'),                      // 8 estado ambar
      fuente('<b/><sz val="11"/><color rgb="' + ROJO + '"/>'),                       // 9 estado rojo
    ];
    const rellenos = [
      '<fill><patternFill patternType="none"/></fill>',
      '<fill><patternFill patternType="gray125"/></fill>',
      relleno(VERDE), relleno(ZEBRA), relleno(VERDE_TENUE),
      relleno(AMBAR_TENUE), relleno(ROJO_TENUE),
    ];
    const lado = '<left style="thin"><color rgb="' + LINEA + '"/></left>'
      + '<right style="thin"><color rgb="' + LINEA + '"/></right>'
      + '<top style="thin"><color rgb="' + LINEA + '"/></top>'
      + '<bottom style="thin"><color rgb="' + LINEA + '"/></bottom><diagonal/>';
    const bordes = [
      '<border><left/><right/><top/><bottom/><diagonal/></border>',
      '<border>' + lado + '</border>',
    ];
    // [numFmt, fuente, relleno, borde, alineacion]
    const xfs = [
      [0, 0, 0, 0, ''],
      [0, 1, 0, 0, '<alignment vertical="center"/>'],
      [0, 2, 0, 0, '<alignment vertical="center"/>'],
      [0, 3, 0, 0, '<alignment vertical="center"/>'],
      [0, 4, 0, 0, '<alignment vertical="center"/>'],
      [0, 6, 0, 0, '<alignment vertical="center"/>'],
      [0, 5, 2, 1, '<alignment vertical="center" wrapText="1"/>'],
      [0, 0, 0, 1, '<alignment vertical="top"/>'],
      [0, 0, 3, 1, '<alignment vertical="top"/>'],
      [0, 0, 0, 1, '<alignment vertical="top" wrapText="1"/>'],
      [0, 0, 3, 1, '<alignment vertical="top" wrapText="1"/>'],
      [0, 7, 4, 1, '<alignment vertical="top"/>'],
      [0, 8, 5, 1, '<alignment vertical="top"/>'],
      [0, 9, 6, 1, '<alignment vertical="top"/>'],
    ];
    const xf = xfs.map(function (x) {
      return '<xf numFmtId="' + x[0] + '" fontId="' + x[1] + '" fillId="' + x[2] + '"'
        + ' borderId="' + x[3] + '" xfId="0" applyFont="1" applyFill="1" applyBorder="1"'
        + (x[4] ? ' applyAlignment="1">' + x[4] + '</xf>' : '/>');
    }).join('');

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      + '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      + '<fonts count="' + fuentes.length + '">' + fuentes.join('') + '</fonts>'
      + '<fills count="' + rellenos.length + '">' + rellenos.join('') + '</fills>'
      + '<borders count="' + bordes.length + '">' + bordes.join('') + '</borders>'
      + '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      + '<cellXfs count="' + xfs.length + '">' + xf + '</cellXfs>'
      + '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      + '<dxfs count="0"/>'
      + '<tableStyles count="0" defaultTableStyle="TableStyleMedium9" defaultPivotStyle="PivotStyleMedium4"/>'
      + '</styleSheet>';
  }

  /* Semaforo del Estado, y SOLO del Estado: es la unica columna exportada
     cuyo valor es una situacion y no un texto libre. Subestado y Prioridad
     tambien se exportan, pero sin color: sus valores no tienen una escala
     acordada y no se inventa ninguna. Lo que no
     reconozca sale con el formato normal, sin color. */
  function estiloEstado(valor) {
    const v = String(valor || '').toLowerCase();
    if (!v) return null;
    if (/(cerrad|resuelt|solucionad|finalizad|complet)/.test(v)) return E.ESTADO_VERDE;
    if (/(cancelad|rechazad|reabiert|escalad)/.test(v)) return E.ESTADO_ROJO;
    if (/(pendiente|espera|proceso|curso|asignad|abiert|nuev)/.test(v)) return E.ESTADO_AMBAR;
    return null;
  }

  // "A", "B", ... "Z", "AA". Lo mismo que XLSX.utils.encode_col, escrito
  // aqui para que el bloque no dependa de nada al probarlo suelto.
  function letraCol(i) {
    let n = i, s = '';
    do { s = String.fromCharCode(65 + (n % 26)) + s; n = Math.floor(n / 26) - 1; } while (n >= 0);
    return s;
  }

  /* Arma la matriz de la hoja: cabecera del reporte, metadatos, un renglon
     en blanco y la tabla. Devuelve tambien donde empieza la tabla, que es lo
     que necesitan el autofiltro, el panel congelado y el pintado.

     `meta` son pares [etiqueta, valor] que decide quien llama: aqui no se
     consulta ningun filtro ni se inventa ningun dato. */
  function componer(titulo, subtitulo, meta, encabezados, filas) {
    const aoa = [[titulo], [subtitulo], []];
    meta.forEach(function (par) { aoa.push([par[0], par[1]]); });
    aoa.push([]);
    const filaEncabezado = aoa.length;      // 0-based: la fila que sigue
    aoa.push(encabezados.slice());
    filas.forEach(function (f) { aoa.push(f.slice()); });
    return { aoa: aoa, filaEncabezado: filaEncabezado };
  }

  /* El s="i" de cada celda, por posicion. `largas` son las columnas que
     llevan wrapText -titulo, descripcion, solucion-: las que pueden traer un
     parrafo y sin ajuste harian la hoja absurdamente ancha. */
  function estiloDe(fila, col, disposicion) {
    const d = disposicion;
    if (fila === 0) return col === 0 ? E.TITULO : E.BASE;
    if (fila === 1) return col === 0 ? E.SUBTITULO : E.BASE;
    if (fila < d.filaEncabezado - 1) {
      if (col === 0) return E.META_ETIQUETA;
      return d.filaFuerte === fila ? E.META_FUERTE : E.META_VALOR;
    }
    if (fila === d.filaEncabezado) return E.ENCABEZADO;
    if (fila > d.filaEncabezado) {
      const zebra = (fila - d.filaEncabezado) % 2 === 0;
      if (col === d.colEstado) {
        const propio = estiloEstado(d.valorEstado(fila));
        if (propio !== null) return propio;
      }
      if (d.largas.indexOf(col) >= 0) return zebra ? E.CELDA_LARGA_ZEBRA : E.CELDA_LARGA;
      return zebra ? E.CELDA_ZEBRA : E.CELDA;
    }
    return E.BASE;
  }

  // Cadena binaria -> bytes, para devolverle a CFB el XML retocado.
  function aBytes(texto) {
    const b = new Uint8Array(texto.length);
    for (let i = 0; i < texto.length; i++) b[i] = texto.charCodeAt(i) & 255;
    return b;
  }
  function aTexto(contenido) {
    let s = '';
    for (let i = 0; i < contenido.length; i++) s += String.fromCharCode(contenido[i]);
    return s;
  }

  /* Congela por debajo del encabezado de la tabla -cabecera y metadatos se
     quedan a la vista- y mete el s="i" celda por celda. Las dos cosas se
     hacen sobre el XML ya escrito porque la build comunitaria no las emite:
     ver la nota de arriba. */
  function retocarHoja(xml, disposicion) {
    const primeraDatos = disposicion.filaEncabezado + 2;   // 1-based, tras el encabezado
    const pane = '<sheetView workbookViewId="0">'
      + '<pane ySplit="' + (primeraDatos - 1) + '" topLeftCell="A' + primeraDatos + '"'
      + ' activePane="bottomLeft" state="frozen"/>'
      + '<selection pane="bottomLeft" activeCell="A' + primeraDatos + '" sqref="A' + primeraDatos + '"/>'
      + '</sheetView>';
    let salida = xml.replace('<sheetView workbookViewId="0"/>', pane);

    return salida.replace(/<c r="([A-Z]+)(\d+)"/g, function (todo, letras, numero) {
      let col = 0;
      for (let i = 0; i < letras.length; i++) col = col * 26 + (letras.charCodeAt(i) - 64);
      const estilo = estiloDe(parseInt(numero, 10) - 1, col - 1, disposicion);
      return estilo ? todo + ' s="' + estilo + '"' : todo;
    });
  }

  /* Tope de Excel por celda: 32.767 caracteres. SheetJS lo hace cumplir al
     escribir -"Text length must not exceed 32767 characters"- y un solo valor
     de mas tumbaba el libro entero (REQ 2026-396620: Descripcion de 38.036).
     Se aplica SOLO a lo que va al libro; los datos del ticket no se tocan.
     Lo que cabe sale igual. Lo que no, se corta siempre en el mismo punto y
     termina con un aviso, para que nadie lo lea como el texto completo; aviso
     incluido, la celda mide exactamente el tope. El corte no parte un par
     sustituto UTF-16 (un emoji, por ejemplo). */
  const LIMITE_CELDA = 32767;
  function ajustarCelda(valor) {
    if (typeof valor !== 'string' || valor.length <= LIMITE_CELDA) return valor;
    const aviso = ' … [recortado: ' + valor.length + ' caracteres en origen]';
    let corte = LIMITE_CELDA - aviso.length;
    const c = valor.charCodeAt(corte - 1);
    if (c >= 0xD800 && c <= 0xDBFF) corte--;
    return valor.slice(0, corte) + aviso;
  }

  /* Construye el .xlsx y devuelve sus bytes. `XLSX` entra por parametro -no
     se toca window- para que la prueba pueda pasarle el mismo vendor.

     opciones: { titulo, subtitulo, meta, etiquetaTotal, encabezados, filas,
                 anchos, largas, colEstado, hoja } */
  function construir(XLSX, opciones) {
    const datos = opciones.filas.map(function (f) { return f.map(ajustarCelda); });
    const compuesto = componer(opciones.titulo, opciones.subtitulo,
      opciones.meta, opciones.encabezados, datos);
    const aoa = compuesto.aoa;

    const hoja = XLSX.utils.aoa_to_sheet(aoa);
    hoja['!cols'] = opciones.anchos.map(function (w) { return { wch: w }; });
    // Alto propio solo donde hace falta: titulo, subtitulo y encabezado. Las
    // filas de datos se quedan sin alto fijo a proposito, para que Excel las
    // crezca solo cuando el texto ajustado ocupe dos o tres renglones.
    const filas = [];
    filas[0] = { hpt: 26 };
    filas[1] = { hpt: 15 };
    filas[compuesto.filaEncabezado] = { hpt: 22 };
    hoja['!rows'] = filas;
    // La cabecera se combina ARRIBA de la tabla; dentro de la tabla no hay
    // ninguna combinacion, que romperia ordenar y filtrar.
    const ultimaCol = opciones.encabezados.length - 1;
    hoja['!merges'] = [
      { s: { r: 0, c: 0 }, e: { r: 0, c: ultimaCol } },
      { s: { r: 1, c: 0 }, e: { r: 1, c: ultimaCol } },
    ];
    const refEncabezado = 'A' + (compuesto.filaEncabezado + 1);
    hoja['!autofilter'] = { ref: refEncabezado + ':' + letraCol(ultimaCol) + aoa.length };

    const libro = XLSX.utils.book_new();
    XLSX.utils.book_append_sheet(libro, hoja, opciones.hoja);

    const disposicion = {
      filaEncabezado: compuesto.filaEncabezado,
      filaFuerte: opciones.etiquetaTotal
        ? 3 + opciones.meta.map(function (m) { return m[0]; }).indexOf(opciones.etiquetaTotal)
        : -1,
      largas: opciones.largas || [],
      colEstado: opciones.colEstado === undefined ? -1 : opciones.colEstado,
      valorEstado: function (fila) {
        const f = datos[fila - compuesto.filaEncabezado - 1];
        return f ? f[opciones.colEstado] : '';
      },
    };

    const zip = XLSX.CFB.read(XLSX.write(libro, { type: 'binary', bookType: 'xlsx' }), { type: 'binary' });
    XLSX.CFB.utils.cfb_add(zip, '/xl/styles.xml', aBytes(hojaEstilos()));
    const hojaXml = XLSX.CFB.find(zip, '/xl/worksheets/sheet1.xml');
    XLSX.CFB.utils.cfb_add(zip, '/xl/worksheets/sheet1.xml',
      aBytes(retocarHoja(aTexto(hojaXml.content), disposicion)));
    return XLSX.CFB.write(zip, { fileType: 'zip', type: 'array', compression: true });
  }

  return { construir: construir, estiloEstado: estiloEstado, ajustarCelda: ajustarCelda,
           LIMITE_CELDA: LIMITE_CELDA, ESTILOS: E };
})();
/* === LIBRO XLSX (fin) === */

/* === COLUMNAS XLSX (inicio) ===
   Las 24 columnas del export, en el orden pedido: [llave del ticket que manda
   experiencia_exportar.ashx,
   encabezado, ancho]. El encabezado es el nombre del campo en dbo.vw_Tickets.
   Categoria y Tipo leen las llaves *_origen (los campos crudos), no
   categoria_raw/tipo, que son CategoriaV2 y TipoTicket de la vista de slots.
   tools/tests/LibroTicketsSmoke.js recorta y ejecuta este bloque tal cual. */
const COLUMNAS_TICKETS = [
  ['fecha_registro', 'FechaRegistro', 19],
  ['fecha_estimada_resolucion', 'FechaEstimadaResolucion', 19],
  ['codigo', 'CodigoTicket', 15],
  ['grupo', 'Grupo', 24],
  ['tecnico_segunda_linea', 'TecnicoSegundaLinea', 26],
  ['estado', 'Estado', 16],
  ['subestado', 'Subestado', 18],
  ['prioridad', 'Prioridad', 12],
  ['titulo', 'Titulo', 42],
  ['descripcion', 'Descripcion', 60],
  ['cliente', 'Cliente', 24],
  ['sucursal', 'Sucursal', 24],
  ['categoria_origen', 'Categoria', 30],
  ['solucion', 'SolucionUsuario', 45],
  ['fecha_firma_solucion', 'FechaFirmaSolucion', 19],
  ['fecha_ultima_modificacion', 'FechaUltimaModificacion', 19],
  ['fecha_firma_cierre', 'FechaFirmaCierre', 19],
  ['firma_cierre_revocacion', 'FirmaCierreRevocacion', 24],
  ['firma_solucion', 'FirmaSolucion', 24],
  ['responsable_ultima_modificacion', 'ResponsableUltimaModificacion', 26],
  ['notificado_por', 'NotificadoPor', 26],
  ['tipo_origen', 'Tipo', 14],
  ['registrado_por', 'RegistradoPor', 26],
  ['tipo_rel', 'TipoRelacion', 16],
];
// Un ticket -> su renglon, todo como texto; lo que no venga sale vacio.
function filaTicket(t, cols) {
  return cols.map(function (c) { const v = t[c[0]]; return v == null ? '' : String(v); });
}
/* === COLUMNAS XLSX (fin) === */

// Selector de periodo (#descargaBk). El boton de la cabecera solo lo abre;
// la descarga sale de "Descargar" dentro, con el periodo de periodoDescarga.
function abrirSelectorDescarga(){
  const hoy=new Date();
  const mes=periodoDescarga('mes', hoy);
  document.getElementById('descargaMesTxt').textContent='('+mes.etiqueta+')';
  const anio=periodoDescarga('anio', hoy);
  document.getElementById('descargaAnioTxt').textContent='('+anio.inicio+' a '+anio.fin+')';
  document.getElementById('descargaSlotTxt').textContent='(SLOT 0 · últimos 30 días, como los KPIs en modo SLOT)';
  const desde=document.getElementById('descargaDesde'), hasta=document.getElementById('descargaHasta');
  if(!desde.value) desde.value=mes.inicio;
  if(!hasta.value) hasta.value=mes.fin;
  document.getElementById('descargaError').textContent='';
  document.getElementById('descargaBk').classList.add('show');
}
function cerrarSelectorDescarga(){ document.getElementById('descargaBk').classList.remove('show'); }
function confirmarDescarga(){
  const marcada=document.querySelector('input[name="descargaOpcion"]:checked');
  const periodo=periodoDescarga(marcada?marcada.value:'', new Date(),
    document.getElementById('descargaDesde').value,
    document.getElementById('descargaHasta').value);
  const err=document.getElementById('descargaError');
  if(periodo.error){ err.textContent=periodo.error; return; }
  err.textContent='';
  cerrarSelectorDescarga();
  descargarTickets(periodo);
}

// Descarga XLSX de los tickets del periodo elegido en el selector
// (periodoDescarga) con los filtros de dueños y "TI a TI" de la pestaña; los
// tickets llegan ya filtrados del servidor (ver pedirTicketsExport);
// el libro se arma en memoria con SheetJS (vendor/xlsx.mini.min.js).
async function descargarTickets(periodoElegido){
  const btn=document.getElementById('btnDescargaTickets');
  const rotulo=btn?btn.textContent:'';
  if(btn){ btn.disabled=true; btn.textContent='Preparando...'; }
  try{
    let datos;
    try{ datos=await pedirTicketsExport(periodoElegido); }
    catch(e){ console.error(e); alert('No se pudo traer el detalle de tickets: '+e.message); return; }
    const filtrados=datos.tickets||[];
    if(!filtrados.length){ alert('No hay tickets para el filtro y el periodo '+periodoElegido.etiqueta+'.'); return; }
    // Red de seguridad: ni un ticket fuera de los dias pedidos llega al libro.
    // "Último slot" no trae dias propios (los fija SQL): se omite la
    // comprobacion y el rango del libro sale de los tickets recibidos.
    const sinDias=!periodoElegido.inicio;
    const fuera=sinDias?0:fueraDePeriodo(filtrados, periodoElegido.inicio, periodoElegido.fin);
    if(fuera){
      alert('La descarga trajo '+FMT(fuera)+' tickets fuera de '+periodoElegido.inicio+' a '+periodoElegido.fin+'; no se genera el archivo.');
      return;
    }
    const cols=COLUMNAS_TICKETS;
    // Matriz (no json_to_sheet) para fijar el orden de columnas y forzar texto:
    // los codigos y fechas no deben reinterpretarse como numero o fecha Excel.
    const encabezados=cols.map(c=>c[1]);
    const filas=filtrados.map(t=>filaTicket(t, cols));
    let XLSX;
    try{ XLSX=await cargarXLSX(); }
    catch(e){ console.error(e); alert('No se pudo cargar el generador de Excel.'); return; }
    /* El contenido es el de siempre -las mismas filas y las mismas columnas de
       `cols`-; lo que cambia es la presentacion, que la arma LibroTickets: una
       cabecera de reporte, los filtros con los que se genero y la tabla con
       encabezado fijo, autofiltro y filas alternas. Los metadatos salen SOLO
       de lo que ya tiene el tablero y de lo que confirmo el servidor: el
       periodo exportado (en Mes, con el año que devolvio el handler), los
       cuatro filtros -"Todos" cuando no hay uno puesto-, TI a TI, el total de
       filas exportadas y la fecha del equipo. */
    const dias = sinDias ? rangoReal(filtrados) : periodoElegido;
    const periodo = periodoElegido.etiqueta+' ('+dias.inicio+' a '+dias.fin+')';
    const bytes = LibroTickets.construir(XLSX, {
      hoja: 'Tickets',
      titulo: 'Tickets — Dashboard Export',
      subtitulo: 'Tablero de Experiencia',
      meta: [
        ['Periodo', periodo],
        ['Director', fDir || 'Todos'],
        ['Product Owner', fPO || 'Todos'],
        ['Manager', fMgr || 'Todos'],
        ['Service Owner', fSO || 'Todos'],
        ['TI a TI', textoEstadoTIaTI()],
        ['Total de tickets', FMT(filas.length)],
        ['Exportado', new Date().toLocaleString('es-MX')],
      ],
      etiquetaTotal: 'Total de tickets',
      encabezados,
      filas,
      // Anchos por columna, en caracteres. Los tres campos de parrafo
      // -Titulo, Descripcion, SolucionUsuario- van anchos Y con ajuste de
      // texto; sus posiciones se buscan por llave para no desfasarse si el
      // orden de COLUMNAS_TICKETS cambia.
      anchos: cols.map(c=>c[2]),
      largas: ['titulo','descripcion','solucion'].map(k=>cols.findIndex(c=>c[0]===k)),
      colEstado: cols.findIndex(c=>c[0]==='estado'),
    });
    // Un solo filtro de dueño -> su nombre en el archivo; varios -> nombre corto.
    const activos=[fDir,fPO,fMgr,fSO].filter(Boolean);
    const sufijo=activos.length===1?activos[0]:(activos.length?'filtrado':'Experiencia');
    const nombre='Tickets_'+sufijo.replace(/[^a-z0-9]+/gi,'_')+'.xlsx';
    /* Se descarga desde un Blob y no con XLSX.writeFile porque el libro ya
       viene retocado: writeFile volveria a generarlo desde el libro en
       memoria y se perderian los estilos y el panel congelado. */
    const url=URL.createObjectURL(new Blob([bytes],
      {type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'}));
    const a=document.createElement('a');
    a.href=url; a.download=nombre;
    document.body.appendChild(a); a.click(); document.body.removeChild(a);
    setTimeout(()=>URL.revokeObjectURL(url), 60000);
  } finally {
    if(btn){ btn.disabled=false; btn.textContent=rotulo; }
  }
}

// ---- Treemap propio (algoritmo "squarified", sin dependencias externas --
// chart.umd.min.js no trae el plugin de treemap de Chart.js) para las
// graficas "Volumen por Product Owner" y "Volumen con Iniciativa por
// Product Owner": muchas filas con nombres largos no caben legibles en un
// eje Y de barras horizontal angosto, y el treemap reparte el area
// proporcional al valor sin ese problema.
const TM_COLORES=PALETA_CATEGORICA;
function tmWorst(row,rowSum,scale,sideLen){
  if(!row.length) return Infinity;
  const areaSum=rowSum*scale;
  let maxA=-Infinity,minA=Infinity;
  row.forEach(it=>{const a=it.value*scale; if(a>maxA)maxA=a; if(a<minA)minA=a;});
  const s2=sideLen*sideLen;
  return Math.max((s2*maxA)/(areaSum*areaSum), (areaSum*areaSum)/(s2*minA));
}
function tmLayoutRow(rects,row,rowSum,scale,horizontal,x,y,w,h){
  const areaSum=rowSum*scale;
  if(horizontal){
    const rh = w>0 ? areaSum/w : 0;
    let cx=x;
    row.forEach(it=>{
      const a=it.value*scale, rw = rh>0 ? a/rh : 0;
      rects.push({label:it.label,value:it.value,x:cx,y:y,w:rw,h:rh});
      cx+=rw;
    });
    return {x:x,y:y+rh,w:w,h:Math.max(0,h-rh)};
  }
  const rw = h>0 ? areaSum/h : 0;
  let cy=y;
  row.forEach(it=>{
    const a=it.value*scale, rh = rw>0 ? a/rw : 0;
    rects.push({label:it.label,value:it.value,x:x,y:cy,w:rw,h:rh});
    cy+=rh;
  });
  return {x:x+rw,y:y,w:Math.max(0,w-rw),h:h};
}
// items: [{label,value}] ya ordenados descendente por value.
function squarify(items,x0,y0,w0,h0){
  const total=items.reduce((s,it)=>s+it.value,0);
  if(total<=0 || !items.length || w0<=0 || h0<=0) return [];
  const scale=(w0*h0)/total;
  const rects=[];
  let x=x0,y=y0,w=w0,h=h0;
  let row=[],rowSum=0;
  const remaining=items.slice();
  while(remaining.length){
    const horizontal=w>=h, sideLen=horizontal?h:w;
    const next=remaining[0];
    const testRow=row.concat([next]), testSum=rowSum+next.value;
    if(row.length===0 || tmWorst(row,rowSum,scale,sideLen) >= tmWorst(testRow,testSum,scale,sideLen)){
      row=testRow; rowSum=testSum; remaining.shift();
    } else {
      const res=tmLayoutRow(rects,row,rowSum,scale,horizontal,x,y,w,h);
      x=res.x; y=res.y; w=res.w; h=res.h;
      row=[]; rowSum=0;
    }
  }
  if(row.length){
    const horizontal=w>=h;
    tmLayoutRow(rects,row,rowSum,scale,horizontal,x,y,w,h);
  }
  return rects;
}
// opts (opcional, TAREA 3): {onClick(label), selected} -- para usar el
// treemap como filtro interactivo. Sin opts se comporta igual que antes
// (solo lectura, tooltip nombre+valor). Vencidas y Activas ya no lo usan:
// sus graficas de Director/PO y Agrupador son barras (renderBarrasIniciativa);
// el treemap y su observador se quedan intactos para quien lo vuelva a usar.
//
// El treemap se dibuja en pixeles con el tamaño que tiene el contenedor AL
// PINTAR. Las pestañas Vencidas y Activas se pintan en renderAll() mientras
// su panel esta oculto (display:none, 0x0): antes se caia entonces a 300x300
// dentro de una caja de 220px de alto y los recuadros se salian, hasta que
// "Resetear filtro de graficas" volvia a pintar ya con el panel visible.
// Ahora, a 0x0 no se reparte nada, y un ResizeObserver vuelve a llamar a esta
// misma funcion, con los mismos items y opts, cuando la caja cambia de
// tamaño: al abrir la pestaña, al volver al modulo o al cambiar el ancho de
// la ventana. Es el mismo repintado que hacia el reset, sin tocar filtros.
const tmObservador = typeof ResizeObserver==='function'
  ? new ResizeObserver(entradas=>entradas.forEach(e=>{
      const el=e.target, ult=el._tmUltimo;
      if(!ult) return;
      if(el.clientWidth===ult.w && el.clientHeight===ult.h) return;
      renderTreemap(el.id, ult.items, ult.opts);
    }))
  : null;
function renderTreemap(containerId,items,opts){
  opts = opts || {};
  const el=document.getElementById(containerId);
  if(!el) return;
  el.innerHTML='';
  const w=el.clientWidth, h=el.clientHeight;
  // Lo pedido se guarda siempre, con el tamaño con que se pinto (0x0 si la
  // caja esta oculta): es lo que el observador compara y vuelve a pintar.
  el._tmUltimo={items, opts, w, h};
  if(tmObservador && !el._tmObservado){ tmObservador.observe(el); el._tmObservado=true; }
  const data=items.filter(it=>it.value>0).sort((a,b)=>b.value-a.value);
  if(!data.length){
    el.innerHTML='<div class="treemap-empty">Sin datos</div>';
    return;
  }
  // Oculta: no hay medidas reales. El observador la pinta al aparecer.
  if(!w || !h) return;
  const total=data.reduce((s,it)=>s+it.value,0);
  const rects=squarify(data,0,0,w,h);
  /* Color de identidad, resuelto para TODOS los recuadros de golpe: es lo
     que deja esquivar que dos personas distintas caigan en el mismo tono
     mientras queden colores libres. Se indexa por etiqueta -no por posicion-
     porque el treemap ordena por area y ese orden no debe decidir color. */
  const tonoDe={};
  if(opts.lider){
    const nombres=data.map(it=>it.label);
    const escala=opts.director ? Paleta.escalaDirectores(nombres) : Paleta.escalaPersonas(nombres);
    nombres.forEach((n,i)=>{ tonoDe[n]=escala[i]; });
  }
  rects.forEach((r,i)=>{
    const div=document.createElement('div');
    div.className='treemap-item';
    if(opts.selected){
      div.classList.add(r.label===opts.selected ? 'tm-selected' : 'tm-dim');
    }
    div.style.left=r.x+'px'; div.style.top=r.y+'px';
    div.style.width=Math.max(0,r.w)+'px'; div.style.height=Math.max(0,r.h)+'px';
    /* `lider: true` -el treemap de la dimension Director / Product Owner-
       pide el color por NOMBRE a la tabla compartida, igual que las barras:
       ese recuadro es una persona, y la persona lleva su color aunque el
       treemap la ordene por area. Sin esa marca -el treemap de agrupacion,
       cuyos recuadros son Problem / SorIA / Mejora...- sigue el reparto por
       posicion de la paleta categorica, que ahi no representa a nadie. */
    const tono=opts.lider ? tonoDe[r.label] : TM_COLORES[i%TM_COLORES.length];
    div.style.background=tono;
    // .treemap-item pinta el texto en blanco; sobre los verdes claros de la
    // escala hay que devolverlo a carbon o la etiqueta desaparece.
    div.style.color=tintaSobre(tono);
    const pct=total>0?r.value/total:0;
    div.title = opts.onClick
      ? `${r.label}\n${FMT(r.value)} iniciativas\n${PCT(pct)} del total`
      : `${r.label}: ${FMT(r.value)}`;
    if(r.w>=34 && r.h>=24){
      div.innerHTML=`<div class="tm-label">${esc(r.label)}</div><div class="tm-value">${FMT(r.value)}${opts.onClick?' · '+PCT(pct):''}</div>`;
    }
    if(opts.onClick){
      div.style.cursor='pointer';
      div.onclick=()=>opts.onClick(r.label);
    }
    el.appendChild(div);
  });
}

/* Aqui vivian los dos plugins de cifra de este tablero y ya no vive ninguno:
   las cuatro graficas de barras pasan por DashboardBarChart
   (assets/js/grafica.js), que enchufa solo el plugin COMPARTIDO de
   assets/js/barras.js atado al FMT de esta pagina.

   - `valueLabelsDentroPlugin` era un alias de Barras.etiquetasDentro(FMT);
     ahora lo crea DashboardBarChart.
   - `valueLabelsPlugin` pintaba la cifra SIEMPRE por ENCIMA de la barra, en
     carbon y sin mirar si cabia dentro. Lo usaba una sola grafica -las barras
     de estado del panel cross-filter-, que quedaba distinta de su gemela
     "Iniciativas por Estado" teniendo los mismos datos y los mismos colores. */

// ---- Iniciativas por Estado (TAREA 2): barras verticales, orden fijo
// En Análisis -> En Solución -> En Monitoreo (mismo orden que ESTADOS_ACTIVOS),
// un color distinto por estado, total encima de cada barra. Respeta el
// filtro global (Director/PO/Manager/Service Owner). Clic en una barra
// navega a "Iniciativas Activas" filtrada por ese estado.
let chartEstados=null;
/* Avance de una iniciativa: es una progresion, no identidades sueltas, asi
   que va en un solo tono de claro a oscuro, con saltos de luminosidad
   suficientes para distinguirse (ΔL >= 0.06 entre vecinos). */
const COLOR_ESTADO={'En Análisis':'#8cbf1e','En Solución':'#4f9528','En Monitoreo':'#256425'};
function conteoIniciativasPorEstado(cats){
  const c1conHijos=new Set(cats.filter(c=>c.nivel==='C2').map(c=>c.categoria.split('/')[1]));
  const fuente=cats.filter(c=>c.nivel==='C2' || !c1conHijos.has(c.categoria));
  const vistos=new Set(); const conteo={};
  ESTADOS_ACTIVOS.forEach(e=>conteo[e]=0);
  fuente.forEach(c=>c.iniciativas.forEach(i=>{
    if(AGR.includes(i.agrup) && ESTADOS_ACTIVOS.includes(i.estado) && !vistos.has(i.folio)){
      vistos.add(i.folio);
      conteo[i.estado]=(conteo[i.estado]||0)+1;
    }
  }));
  return conteo;
}
function renderChartEstados(cats){
  const el=document.getElementById('chartEstados');
  if(!el) return;
  const conteo=conteoIniciativasPorEstado(cats);
  const labels=ESTADOS_ACTIVOS;
  const data=labels.map(e=>conteo[e]||0);
  const colors=labels.map(e=>COLOR_ESTADO[e]);
  if(chartEstados) chartEstados.destroy();
  /* Barra gruesa y cifra dentro: ya no se arman aqui, las trae
     DashboardBarChart (assets/js/grafica.js). El color se pasa hecho en
     `colores` porque NO es identidad: los tres estados son una progresion
     semantica (COLOR_ESTADO) y no entran en la paleta categorica. */
  chartEstados=new DashboardBarChart({
    canvas: el,
    etiquetas: labels,
    datos: data,
    colores: colors,
    formato: FMT,
    opciones:{plugins:{legend:{display:false},
      tooltip:{callbacks:{label:c=>c.label+': '+FMT(c.raw)+' iniciativas'}}},
      onClick:(evt,elements)=>{
        if(!elements.length) return;
        irAActivasPorEstado(labels[elements[0].index]);
      },
      onHover:(evt,elements)=>{evt.native.target.style.cursor=elements.length?'pointer':'default';},
      scales:{y:{beginAtZero:true,ticks:{precision:0}}}},
  }).render();
}
// Navega a la pestaña "Iniciativas Activas" y la filtra por el estado dado
// (usa el mismo filtro cruzado de graficas de TAREA 3, campo "estado").
function irAActivasPorEstado(estado){
  mostrarPanel('pAct');
  filtroGraf.act.estado=estado;
  renderAct(currentCats());
}

// ---- TAREA 3: panel de 3 graficas cross-filter (Vencidas/Activas) ----
const NOMBRE_DIM_GRAF={director:'Director', po:'Product Owner'};
function cap1(s){ return s.charAt(0).toUpperCase()+s.slice(1); }
// Alterna la seleccion de una dimension del filtro cruzado (clic de nuevo
// sobre lo ya seleccionado lo quita) y vuelve a renderizar esa pestaña.
function toggleFiltroGraf(tab, campo, valor){
  const est=filtroGraf[tab];
  est[campo] = (est[campo]===valor) ? '' : valor;
  if(tab==='ven') renderVen(currentCats()); else renderAct(currentCats());
}
let chartsFiltroEstado={ven:null, act:null};
function renderBarrasFiltroEstado(tab, conteo, seleccionado){
  const el=document.getElementById('chart'+cap1(tab)+'Estado');
  if(!el) return;
  const labels=ESTADOS_ACTIVOS;
  const data=labels.map(e=>conteo[e]||0);
  const colors=labels.map(e=>{
    const base=COLOR_ESTADO[e];
    return (!seleccionado || seleccionado===e) ? base : base+'40';
  });
  if(chartsFiltroEstado[tab]) chartsFiltroEstado[tab].destroy();
  /* Misma grafica que "Iniciativas por Estado" pero dentro del panel
     cross-filter, asi que va por el MISMO camino: DashboardBarChart pone
     medidas, radio y cifra dentro. El color se pasa hecho en `colores`
     porque es progresion semantica (COLOR_ESTADO), con el `+'40'` que
     apaga los estados no seleccionados: eso es del filtro, no del estilo. */
  chartsFiltroEstado[tab]=new DashboardBarChart({
    canvas: el,
    etiquetas: labels,
    datos: data,
    colores: colors,
    formato: FMT,
    opciones:{plugins:{legend:{display:false},
      tooltip:{callbacks:{label:c=>c.label+': '+FMT(c.raw)+' iniciativas'}}},
      onClick:(evt,elements)=>{
        if(!elements.length) return;
        toggleFiltroGraf(tab,'estado',labels[elements[0].index]);
      },
      onHover:(evt,elements)=>{evt.native.target.style.cursor=elements.length?'pointer':'default';},
      scales:{y:{beginAtZero:true,ticks:{precision:0}}}},
  }).render();
}
/* "<Vencidas|Activas> por Director / Product Owner" y "... por Agrupador":
   barras, ya no treemap. Es SOLO presentacion: recibe los mismos
   [{label, value}] que recibia renderTreemap -mismos conteos, mismo filtro
   (`selected`) y mismo `onClick(label)` que llama a toggleFiltroGraf-, asi
   que el cross-filter, el reset y las tablas no cambian.

   - Orden: de mayor a menor, como el treemap repartia el area; los ceros
     fuera.
   - Color: el mismo criterio que el treemap. `lider: true` -la dimension es
     una persona- pide el color por NOMBRE completo a la tabla compartida
     (escalaDirectores / escalaPersonas); sin esa marca -Agrupador- va el
     reparto por posicion de la paleta categorica. Lo no seleccionado se
     apaga con el mismo `+'40'` que las barras de Estado de este panel.
   - `horizontal: true` (Director / PO): barras acostadas con el nombre
     partido en dos renglones en el eje y completo en el tooltip, para que
     los nombres largos se lean. El clic resuelve la etiqueta por INDICE en
     `datos`, nunca por el texto partido del eje.
   - Tamaño: la caja .lienzo-ini es la misma de 220px que tenia el treemap.
     Si hay mas personas de las que caben a un renglon legible, el lienzo
     interior crece por numero de barras y la caja se desplaza por dentro;
     las tarjetas de la fila no cambian de alto.
   - Panel oculto: Chart.js mide 0x0 al crearse dentro de display:none y se
     redimensiona solo cuando la caja aparece (su propio ResizeObserver con
     `responsive`), igual que las barras de Estado de al lado. */
const chartsIniciativa = {};
const ALTO_FILA_INI = 28;    // px por barra acostada: dos renglones de 10px
function partirNombreEje(s, max){
  const palabras=String(s??'').split(/\s+/).filter(Boolean);
  const lineas=[''];
  palabras.forEach(p=>{
    const k=lineas.length-1;
    if(!lineas[k]) lineas[k]=p;
    else if((lineas[k]+' '+p).length<=max) lineas[k]+=' '+p;
    else lineas.push(p);
  });
  if(lineas.length<=2) return lineas.length===1 ? lineas[0] : lineas;
  const segunda=lineas.slice(1).join(' ');
  return [lineas[0], segunda.length>max ? segunda.slice(0,max-1)+'…' : segunda];
}
function renderBarrasIniciativa(canvasId, items, opts){
  opts = opts || {};
  const el=document.getElementById(canvasId);
  if(!el) return null;
  if(chartsIniciativa[canvasId]){ chartsIniciativa[canvasId].destroy(); chartsIniciativa[canvasId]=null; }
  const datos=items.filter(it=>it.value>0).sort((a,b)=>b.value-a.value);
  const caja=el.closest('.lienzo-ini');
  const vacio=caja ? caja.querySelector('.ini-vacio') : null;
  if(vacio) vacio.hidden = datos.length>0;
  el.style.display = datos.length ? '' : 'none';
  if(!datos.length) return null;

  const nombres=datos.map(it=>it.label);
  const base = opts.lider
    ? (opts.director ? Paleta.escalaDirectores(nombres) : Paleta.escalaPersonas(nombres))
    : nombres.map((_,i)=>PALETA_CATEGORICA[i%PALETA_CATEGORICA.length]);
  const apagar = c => /^#[0-9a-f]{6}$/i.test(c) ? c+'40' : c;
  const colores = base.map((c,i)=>(!opts.selected || nombres[i]===opts.selected) ? c : apagar(c));
  const total=datos.reduce((s,it)=>s+it.value,0);

  const interior=el.parentNode;
  if(interior && interior.classList.contains('lienzo-ini-alto')){
    interior.style.height = opts.horizontal ? `max(100%, ${datos.length*ALTO_FILA_INI+24}px)` : '100%';
  }
  const ejeCategoria = { grid:{display:false}, ticks:{autoSkip:false, font:{size:10}} };
  const ejeValor = { beginAtZero:true, ticks:{precision:0, callback:v=>FMT(v)} };
  chartsIniciativa[canvasId]=new DashboardBarChart({
    canvas: el,
    etiquetas: opts.horizontal ? nombres.map(n=>partirNombreEje(n,18)) : nombres,
    datos: datos.map(it=>it.value),
    colores,
    formato: FMT,
    opciones:{
      indexAxis: opts.horizontal ? 'y' : 'x',
      maintainAspectRatio:false,
      plugins:{legend:{display:false},
        tooltip:{callbacks:{
          title:it=>datos[it[0].dataIndex] ? datos[it[0].dataIndex].label : '',
          label:c=>`${FMT(c.raw)} iniciativas · ${PCT(total>0 ? c.raw/total : 0)} del total`}}},
      onClick:(evt,elements)=>{
        if(!elements.length || !opts.onClick) return;
        const it=datos[elements[0].index];
        if(it) opts.onClick(it.label);
      },
      onHover:(evt,elements)=>{evt.native.target.style.cursor=elements.length?'pointer':'default';},
      scales: opts.horizontal ? {x:ejeValor, y:ejeCategoria} : {x:ejeCategoria, y:ejeValor},
    },
  }).render();
  return chartsIniciativa[canvasId];
}

// Renderiza las 3 graficas del panel cross-filter de una pestaña (ven/act).
// Cada grafica se calcula sobre las filas ya filtradas por las OTRAS 2
// selecciones (no la propia), para poder seguir eligiendo/cambiando de
// opcion dentro de ella misma.
function renderPanelGraf(tab, cats){
  const est=filtroGraf[tab];
  const tituloDim=document.getElementById('tituloDim'+cap1(tab));
  if(tituloDim) tituloDim.textContent=NOMBRE_DIM_GRAF[est.dim];
  const baseRows = tab==='ven' ? filasBaseVen(cats) : filasBaseAct(cats);

  const rowsDim=aplicarFiltroGraf(baseRows, est, 'dim');
  const conteoDim={};
  rowsDim.forEach(r=>{ const v=r[est.dim]||'(Sin dato)'; conteoDim[v]=(conteoDim[v]||0)+1; });
  // La dimension de esta grafica es SIEMPRE una persona -Director o Product
  // Owner-, asi que el color es identidad y sale de la tabla compartida.
  registrarDimension(Object.keys(conteoDim));
  renderBarrasIniciativa('chart'+cap1(tab)+'Dim',
    Object.entries(conteoDim).map(([label,value])=>({label,value})),
    {selected:est.dimVal, lider:true, director:est.dim==='director', horizontal:true,
     onClick:val=>toggleFiltroGraf(tab,'dimVal',val)});

  const rowsAgrup=aplicarFiltroGraf(baseRows, est, 'agrup');
  const conteoAgrup={};
  rowsAgrup.forEach(r=>{ conteoAgrup[r.agrup]=(conteoAgrup[r.agrup]||0)+1; });
  renderBarrasIniciativa('chart'+cap1(tab)+'Agrup',
    Object.entries(conteoAgrup).map(([label,value])=>({label,value})),
    {selected:est.agrup, onClick:val=>toggleFiltroGraf(tab,'agrup',val)});

  const rowsEstado=aplicarFiltroGraf(baseRows, est, 'estado');
  const conteoEstado={};
  ESTADOS_ACTIVOS.forEach(e=>conteoEstado[e]=0);
  rowsEstado.forEach(r=>{ conteoEstado[r.estado]=(conteoEstado[r.estado]||0)+1; });
  renderBarrasFiltroEstado(tab, conteoEstado, est.estado);
}

let chartBarDir=null;

/* IDENTIDAD DE LIDER en "Volumen por Director", "Volumen por Product Owner"
   y su version "con Iniciativa".

   Aqui vivieron primero REG_DIRECTOR y REG_PO -dos registros que repartian
   color por orden de ALTA- y despues nada: las tres graficas pasaron al azul
   de barra ordinaria (Paleta.AZUL_SERIE). Las dos cosas estaban mal por el
   mismo motivo: un director o un PO NO es una barra anonima, es la misma
   persona que el Backlog pinta como lider en su tendencia, en su apilada de
   antiguedad y en sus swatches. Si ahi es azul, aqui tiene que ser azul.

   Asi que las tres piden el color por NOMBRE -el color de siempre de esa
   persona, congelado en paleta.js- a la tabla compartida: la de Director por
   `paleta: { directores: true }` y las dos de PO por Paleta.escalaPersonas().
   El registro local desaparece a proposito: un solo mapa nombre -> color para
   todo el tablero, sin copias que se contradigan.

   Se piden por LISTA y no nombre a nombre para que dentro de una misma
   grafica no se repita color mientras queden libres; las dos dimensiones van
   por caminos distintos porque Director y Product Owner son dimensiones
   distintas y no comparten cupo de colores.

   El ORDEN de las barras no se toca: los tres rankings siguen de mayor a
   menor volumen. El color va con la persona, el puesto con la cifra: una
   persona que baja del primero al quinto lugar conserva su color.

   `registrarDimension()` da de alta el roster de la vista antes de pintar,
   para que el reparto sea el mismo conjunto en las tres graficas. Los cubos
   "(Sin director)" y "(Sin PO)" NO son personas: la tabla compartida los
   deja fuera del orden y los pinta de NEUTRO. */
function registrarDimension(nombres){ Paleta.registrarLideres(nombres); }

/* Aqui vivia `BARRA_GRUESA`, un alias de Barras.GRUESA que las dos graficas
   de abajo copiaban en su dataset. Ya no hace falta: las dos pasan por
   DashboardBarChart, que aplica el juego compartido solo, y el grosor y el
   radio son ademas el default del tipo `bar` desde Barras.aplicarDefaults(). */

/* Volumen por Product Owner: barras verticales, no treemap.

   Con 15 POs y un primer lugar que se lleva cerca de un tercio del total, el
   treemap degeneraba: los ultimos diez quedaban en tiras de unos pocos
   pixeles de alto, sin sitio para el nombre ni la cifra. En barras verticales
   cada PO conserva su propio alto, el orden se lee de un vistazo y el nombre
   va en el eje. Mismas filas, mismo orden y mismo top 15 que antes: solo
   cambia como se dibujan.

   El nombre del eje va recortado -no cabe uno completo bajo una barra- y el
   tooltip da el nombre entero, asi que no se pierde nada. */
const chartsPO = {};
const cortaPO = s => (s && s.length > 16) ? s.slice(0, 15) + '…' : s;
function renderBarrasPO(canvasId, filas, valorDe){
  const el = document.getElementById(canvasId);
  if(!el) return;
  if(chartsPO[canvasId]) chartsPO[canvasId].destroy();
  const datos = filas.filter(r => valorDe(r) > 0);
  /* Medidas, radio y cifra dentro las pone DashboardBarChart; aqui solo queda
     lo propio: el eje con los nombres recortados y el tooltip con el completo.
     El color es IDENTIDAD y se pide con el nombre COMPLETO -no con el
     recortado del eje: dos POs distintos pueden compartir los primeros 15
     caracteres-, asi que va por `colores`, ya resuelto contra la tabla
     compartida. Las dos graficas de PO -"Volumen" y "Con Iniciativa"- salen
     por aqui con las MISMAS filas, de modo que el mismo PO sale del mismo
     color en las dos.

     Se piden los quince de golpe (Paleta.escalaPersonas) y no uno por uno:
     con quince personas y una paleta pequena dos POs distintos acababan del
     mismo color. Pidiendo la lista completa, quien tiene color historico lo
     conserva y al resto se le esquiva la colision mientras queden colores.
     El reparto no depende del orden de las barras, asi que el ranking por
     volumen puede reordenarse sin recolorear a nadie. */
  registrarDimension(datos.map(r => r.po));
  const coloresPO = Paleta.escalaPersonas(datos.map(r => r.po));
  chartsPO[canvasId] = new DashboardBarChart({
    canvas: el,
    etiquetas: datos.map(r => cortaPO(r.po)),
    datos: datos.map(valorDe),
    colores: coloresPO,
    formato: FMT,
    opciones: {
      maintainAspectRatio: false,
      plugins: { legend: { display: false },
        tooltip: { callbacks: {
          title: it => datos[it[0].dataIndex] ? datos[it[0].dataIndex].po : '',
          label: c => FMT(c.raw) + ' tickets' } } },
      scales: {
        y: { beginAtZero: true, ticks: { callback: v => FMT(v) } },
        x: { grid: { display: false },
             ticks: { autoSkip: false, maxRotation: 55, minRotation: 55, font: { size: 10 } } },
      },
    },
  }).render();
}
function renderResumen(){
  document.getElementById('tituloResumen').textContent='Indicadores por Director';
  document.getElementById('thResumenCol').textContent='Director';
  document.getElementById('tituloBarPO').textContent='Volumen por Product Owner (mayor → menor)';
  document.getElementById('tituloBarPOIni').textContent='Volumen con Iniciativa por Product Owner';
  document.getElementById('cardBarDir').style.display='block';
  // Sin filtro: la rejilla lleva Director + Iniciativas por Estado. Las dos
  // graficas de Product Owner viven en su propio renglon, debajo.
  document.getElementById('gridResumenCharts').classList.remove('g2cols');
  // Agrupar por director POR SUBNIVEL: las mismas filas que suman las
  // tarjetas (aggCats: los C2 y los C1 sin hijos), cada una con su Director.
  // Antes se sumaba la fila C1 y el servicio entero se le contaba al Director
  // (y al PO) de su primera fila del catalogo, aunque un subnivel fuera de
  // otro: S-Basculas Hardware iba al de Aplicativo (73, 2026-10-14). No
  // duplica y el total es el de la tarjeta de volumen.
  const filas=aggCats();
  const totalGlobal=filas.reduce((s,c)=>s+volActualDe(c),0);
  const porDir={};
  filas.forEach(c=>{const d=c.director||'(Sin director)';
    if(!porDir[d])porDir[d]={vol:0,ini:0,ret:0};
    // "Con Iniciativa" [KPI-2]: Tickets Reduce topado al volumen, misma
    // definicion que conIniVolDe()/volumenConIniciativa(), para que la suma
    // de esta tabla cuadre con el KPI.
    porDir[d].vol+=volActualDe(c); porDir[d].ini+=conIniVolDe(c); porDir[d].ret+=c.ret;});
  const dirRows=Object.entries(porDir).map(([d,v])=>({
    dir:d, vol:v.vol, pct:totalGlobal>0?v.vol/totalGlobal:0,
    ini:v.ini, pctIni:v.vol>0?Math.min(v.ini/v.vol,1):0,
    ret:v.ret, pctTiempo:v.ini>0?Math.max(0,Math.min(1,1-v.ret/v.ini)):1,
  })).sort((a,b)=>b.vol-a.vol);
  document.getElementById('bodyDirectores').innerHTML=dirRows.map(r=>
    `<tr><td><b>${esc(r.dir)}</b></td><td class="num">${FMT(r.vol)}</td><td class="num">${PCT(r.pct)}</td>
     <td class="num">${FMT(r.ini)}</td><td class="num">${miniBar(r.pctIni)} ${badge(r.pctIni)}</td>
     <td class="num">${FMT(r.ret)}</td><td class="num">${badge(r.pctTiempo)}</td></tr>`).join('');
  // barras por director (nombre completo en el eje Y, sin truncar)
  const bdCtx=document.getElementById('chartBarDir');
  if(chartBarDir)chartBarDir.destroy();
  /* Ranking HORIZONTAL, pero con el mismo lenguaje que las verticales: el
     grosor, el radio y la cifra dentro salen de DashboardBarChart, que ademas
     mide a lo ancho cuando indexAxis es 'y'. Lo propio es la orientacion, que
     el nombre del director va entero en el eje y que el color es IDENTIDAD:
     `paleta: { directores: true }` lo resuelve por NOMBRE contra el mapa de
     Directores de la tabla compartida. Director es una dimension propia: sus
     colores no salen del cupo de Product Owners ni se los quitan. Las barras
     siguen ordenadas por volumen (mayor -> menor) y el color no se mueve con
     el puesto. */
  registrarDimension(dirRows.map(r=>r.dir));
  chartBarDir=new DashboardBarChart({
    canvas: bdCtx,
    etiquetas: dirRows.map(r=>r.dir),
    datos: dirRows.map(r=>r.vol),
    paleta: { directores: true },
    formato: FMT,
    opciones:{indexAxis:'y',plugins:{legend:{display:false}},
      scales:{x:{beginAtZero:true,ticks:{callback:v=>FMT(v)}},
        y:{ticks:{autoSkip:false,font:{size:11}}}}},
  }).render();
  // barras por PO (top 15) y su version "con iniciativa" (mismas filas/orden)
  const porPO={};
  filas.forEach(c=>{const p=c.po||'(Sin PO)';
    if(!porPO[p])porPO[p]={vol:0,ini:0};
    porPO[p].vol+=volActualDe(c); porPO[p].ini+=conIniVolDe(c);});
  const poRows=Object.entries(porPO).map(([p,v])=>({po:p,vol:v.vol,ini:v.ini}))
    .sort((a,b)=>b.vol-a.vol).slice(0,15);
  renderBarrasPO('chartBarPO', poRows, r=>r.vol);
  renderBarrasPO('chartBarPOIni', poRows, r=>r.ini);
}

// Misma seccion/tabla que renderResumen(), pero agregada por Product Owner
// dentro de un Director seleccionado (punto 3): filas = POs de ese Director.
// Con Director filtrado se oculta la grafica de Director y la tarjeta que
// queda en la rejilla toma el renglon entero (g2cols).
function renderResumenPorPO(dir){
  document.getElementById('tituloResumen').textContent='Indicadores por Director: '+dir;
  document.getElementById('thResumenCol').textContent='Product Owner';
  document.getElementById('tituloBarPO').textContent='Volumen por Product Owner de '+dir+' (mayor → menor)';
  document.getElementById('tituloBarPOIni').textContent='Volumen con Iniciativa por Product Owner de '+dir;
  document.getElementById('cardBarDir').style.display='none';
  document.getElementById('gridResumenCharts').classList.add('g2cols');
  // Por subnivel, como renderResumen(): los subniveles de este Director,
  // aunque el servicio (la fila C1) sea de otro.
  const filas=aggCats().filter(c=>c.director===dir);
  const totalGlobal=filas.reduce((s,c)=>s+volActualDe(c),0);
  const porPO={};
  filas.forEach(c=>{const p=c.po||'(Sin PO)';
    if(!porPO[p])porPO[p]={vol:0,ini:0,ret:0};
    porPO[p].vol+=volActualDe(c); porPO[p].ini+=conIniVolDe(c); porPO[p].ret+=c.ret;});
  const poRows=Object.entries(porPO).map(([p,v])=>({
    po:p, vol:v.vol, pct:totalGlobal>0?v.vol/totalGlobal:0,
    ini:v.ini, pctIni:v.vol>0?Math.min(v.ini/v.vol,1):0,
    ret:v.ret, pctTiempo:v.ini>0?Math.max(0,Math.min(1,1-v.ret/v.ini)):1,
  })).sort((a,b)=>b.vol-a.vol);
  document.getElementById('bodyDirectores').innerHTML=poRows.map(r=>
    `<tr><td><b>${esc(r.po)}</b></td><td class="num">${FMT(r.vol)}</td><td class="num">${PCT(r.pct)}</td>
     <td class="num">${FMT(r.ini)}</td><td class="num">${miniBar(r.pctIni)} ${badge(r.pctIni)}</td>
     <td class="num">${FMT(r.ret)}</td><td class="num">${badge(r.pctTiempo)}</td></tr>`).join('');
  renderBarrasPO('chartBarPO', poRows, r=>r.vol);
  renderBarrasPO('chartBarPOIni', poRows, r=>r.ini);
}

// ---- selectores encadenados ----
const selDir=document.getElementById('selDir'), selPO=document.getElementById('selPO');
// Las <option> salen de Catalogos (assets/js/catalogos.js); que lista va en
// cada select y como se encadenan sigue siendo de aqui.
selDir.insertAdjacentHTML('beforeend',Catalogos.opciones(P.directores));
// Estos dos valores aparecen en el catalogo de origen, pero no representan
// personas. Ocultarlos solo en los filtros; el payload y sus asignaciones no
// se modifican.
const PO_NO_PERSONAS = new Set(['basis', 'draft']);
function poEsPersona(po){ return !PO_NO_PERSONAS.has(String(po||'').trim().toLocaleLowerCase()); }
function fillPO(){
  const pos = (fDir? (P.jerarquia[fDir]||[]) : [...new Set(P.categorias.map(c=>c.po).filter(Boolean))].sort())
    .filter(poEsPersona);
  Catalogos.llenar(selPO,pos,'— Todos —');
}
selDir.onchange=()=>{fDir=selDir.value;fPO='';fillPO();renderAll();};
selPO.onchange=()=>{fPO=selPO.value;renderAll();};

// Manager / Service Owner: jerarquia independiente de Director/PO (un
// Service Owner reporta a un Manager, ver TAREA 1 / generar.py so_manager).
// Se combinan con Director/PO via AND (pasaFiltroGlobal), no se excluyen.
const selMgr=document.getElementById('selMgr'), selSO=document.getElementById('selSO');
selMgr.insertAdjacentHTML('beforeend',Catalogos.opciones(P.managers||[]));
function fillSO(){
  const sos = fMgr ? ((P.jerarquia_mgr||{})[fMgr]||[])
    : [...new Set(P.categorias.map(c=>c.so).filter(Boolean))].sort();
  Catalogos.llenar(selSO,sos,'— Todos —');
}
selMgr.onchange=()=>{fMgr=selMgr.value;fSO='';fillSO();renderAll();};
selSO.onchange=()=>{fSO=selSO.value;renderAll();};

// "Limpiar" deja el tablero como recien abierto, igual que el de SLA: ademas
// de los cuatro desplegables borra el cross-filter de las graficas de Vencidas
// y Activas, que si no seguiria acotando lo que se ve sin que ningun filtro de
// arriba lo anuncie. La dimension elegida (dim) NO se toca: es el selector de
// "ver por", no una seleccion, igual que en los resets de cada panel.
document.getElementById('btnReset').onclick=()=>{
  fDir='';fPO='';fMgr='';fSO='';
  selDir.value='';selMgr.value='';fillPO();fillSO();
  for(const p of ['ven','act']){
    filtroGraf[p].dimVal='';filtroGraf[p].agrup='';filtroGraf[p].estado='';
  }
  // Tambien vuelve a "Todos", la vista con la que abre el tablero.
  if(tipoRegistro!=='todos'){ aplicarTipoRegistro('todos'); pintarTipoRegistro(); }
  // Y "TI a TI" vuelve a su estado por omision (Sin TI a TI).
  limpiarTIaTI();
  // Y quita la tarjeta elegida (PANEL_KPI): el panel abierto se queda, como
  // siempre; solo se va la marca. renderAll repinta las tarjetas.
  if(seleccionKpi) seleccionKpi.limpiar();
  renderAll();
};

// ---- TAREA 3: wiring del selector de dimension y boton de reset del
// panel de graficas cross-filter en Vencidas/Activas ----
document.getElementById('selDimVen').onchange=e=>{
  filtroGraf.ven.dim=e.target.value; filtroGraf.ven.dimVal=''; renderVen(currentCats());
};
document.getElementById('selDimAct').onchange=e=>{
  filtroGraf.act.dim=e.target.value; filtroGraf.act.dimVal=''; renderAct(currentCats());
};
document.getElementById('btnResetGrafVen').onclick=()=>{
  filtroGraf.ven.dimVal='';filtroGraf.ven.agrup='';filtroGraf.ven.estado='';renderVen(currentCats());
};
document.getElementById('btnResetGrafAct').onclick=()=>{
  filtroGraf.act.dimVal='';filtroGraf.act.agrup='';filtroGraf.act.estado='';renderAct(currentCats());
};
document.getElementById('btnMarcarTodasHist').onclick=()=>{
  const grupos=construirGruposHist();
  Object.keys(grupos).forEach(c1=>{
    histSeleccion.add(histKey(1,c1));
    Object.keys(grupos[c1]).forEach(c1c2=>{
      histSeleccion.add(histKey(2,c1c2));
      grupos[c1][c1c2].forEach(n=>histSeleccion.add(histKey(3,n.categoria)));
    });
  });
  renderHist();
};
document.getElementById('btnDesmarcarTodasHist').onclick=()=>{
  histSeleccion.clear();
  renderHist();
};
document.getElementById('btnGraficarHist').onclick=graficarHist;
const btnDescargaTickets=document.getElementById('btnDescargaTickets');
if(btnDescargaTickets) btnDescargaTickets.onclick=abrirSelectorDescarga;
document.getElementById('btnConfirmarDescarga').onclick=confirmarDescarga;
document.getElementById('descargaClose').onclick=cerrarSelectorDescarga;
document.getElementById('descargaBk').onclick=e=>{if(e.target.id==='descargaBk')cerrarSelectorDescarga();};
// Tocar una fecha marca su opcion: lo que se ve es lo que se baja.
['descargaDesde','descargaHasta'].forEach(id=>{document.getElementById(id).onchange=()=>{document.querySelector('input[name="descargaOpcion"][value="rango"]').checked=true;};});
const selModo=document.getElementById('selModo');
if(selModo) selModo.onchange=()=>{modoTiempo=selModo.value;renderAll();};

// Selector Todos / Incidentes / Requerimientos [TIPO]: un solo boton activo
// (aria-pressed). No toca Director/PO/Manager/SO, "Ver por" ni la seleccion
// de las graficas: solo cambia el volumen que esos filtros recortan.
const botonesTipo=[...document.querySelectorAll('#segTipoRegistro [data-tipo]')];
function pintarTipoRegistro(){
  botonesTipo.forEach(b=>b.setAttribute('aria-pressed', String(b.dataset.tipo===tipoRegistro)));
}
const grpTipo=document.getElementById('grpTipoRegistro');
if(grpTipo) grpTipo.style.display = HAY_TIPOS ? '' : 'none';
botonesTipo.forEach(b=>b.onclick=()=>{
  if(b.dataset.tipo===tipoRegistro) return;
  aplicarTipoRegistro(b.dataset.tipo); pintarTipoRegistro(); renderAll();
});
pintarTipoRegistro();

// Boton "TI a TI" [TI]: UNO, como "Sin proveedores" de SLA (su data-estado es
// el estado y su texto lo dice). El rotulo dice cuantos quita o quitaria en
// lo que se ve. Sus datos los trae pedirTIaTI despues del primer pintado;
// hasta que llegan esta deshabilitado. Al llegar se quitan solos
// (TI_SIN_POR_OMISION); el boton los vuelve a sumar. "Limpiar" y regresar a
// la pestaña (alVolver) los quitan de nuevo. No toca dueños, "Ver por" ni el
// tipo de registro.
const grpTi=document.getElementById('grpTiATi'), btnTi=document.getElementById('btnTiATi'),
  lblTi=document.getElementById('lblTiATi'), notaTi=document.getElementById('notaTiATi');
// La regla en palabras, con los nombres que manda el servidor (TicketTIaTI).
function reglaTIaTI(){
  const r=(tiATi.datos && tiATi.datos.regla) || {};
  return {servicio:r.servicio_ti||'S-Servicios TI', cliente:r.cliente||'OAT'};
}
function pintarTIaTI(agg){
  if(!grpTi) return;
  grpTi.hidden = tiATi.estado==='respaldo';
  const listo=tiATi.estado==='listo', r=reglaTIaTI();
  const n=listo ? cuantosTIaTI(agg) : 0;
  // Mientras llegan los datos el boton ya dice el estado al que va a quedar
  // (la vista por omision), no "Incluidos".
  const sinVisible=tiATi.sin || (TI_SIN_POR_OMISION && tiATi.estado==='pendiente');
  btnTi.disabled=!listo;
  btnTi.dataset.estado=sinVisible ? 'excluir' : 'todos';
  btnTi.setAttribute('aria-pressed', String(sinVisible));
  btnTi.textContent=sinVisible ? 'Sin TI a TI' : 'Incluidos';
  lblTi.textContent='TI a TI'+(listo ? ' ('+FMT(n)+')' : tiATi.estado==='error' ? ' (sin dato)' : ' (…)');
  btnTi.title=!listo
    ? (tiATi.estado==='error' ? 'No se pudo consultar cuántos son de TI a TI' : 'Consultando cuántos son de TI a TI…')
    : tiATi.sin ? 'Volver a incluirlos'
    : `Quitar de toda la pestaña los ${FMT(n)} requerimientos de TI a TI del periodo: peticiones de servicio de `+
      `${r.servicio} y las del cliente ${r.cliente} que no pide una tienda.`;
  // Mientras llegan los datos las cifras van completas (mas altas que la
  // vista por omision): se avisa para que no se lean como definitivas.
  const calculando=TI_SIN_POR_OMISION && !tiATi.sin && tiATi.estado==='pendiente';
  notaTi.hidden=!tiATi.sin && !calculando;
  if(calculando) notaTi.innerHTML=
    `<b>Calculando Sin TI a TI…</b> Por ahora las cifras incluyen los requerimientos de TI a TI; `+
    `en cuanto lleguen se quitan solos.`;
  else if(tiATi.sin) notaTi.innerHTML=
    `<b>Sin TI a TI:</b> se quitaron ${FMT(n)} tickets de este periodo, con los filtros de arriba, de todas las `+
    `tarjetas, gráficas y tablas de la pestaña (también de los cierres de incidentes masivos y de la descarga). Son las `+
    `peticiones de servicio de <b>${esc(r.servicio)}</b>, las notifique quien las notifique, y las del cliente `+
    `<b>${esc(r.cliente)}</b> que no pide una tienda; CEDIS y City Club se quedan. `+
    `Es la misma regla de «Camino a 7,000». No cambian Tickets Reduce, % Efectividad Reducción ni las listas de `+
    `iniciativas.`;
}
// Cambia el boton y rehace el volumen. true si cambio algo.
function ponerTIaTI(sin){
  if(sin===tiATi.sin) return false;
  tiATi.sin=sin;
  aplicarTipoRegistro(tipoRegistro);
  _cacheHojaPeriodo={modo:null, tipo:null, set:null};
  return true;
}
// Al estado por omision; sin datos no hay que restar. true si cambio algo.
function limpiarTIaTI(){ return ponerTIaTI(TI_SIN_POR_OMISION && tiATi.estado==='listo'); }
if(btnTi) btnTi.onclick=()=>{
  if(tiATi.estado!=='listo') return;
  ponerTIaTI(!tiATi.sin); renderAll();
};
// Se pide una vez al montar y en cada refresco (fondo: si falla, se quedan
// los de antes). Con el corte guardado (sin handler) no se pide: el boton no
// se ofrece.
let tiPidiendo=null;
function pedirTIaTI(fondo){
  if(errApi){ tiATi.estado='respaldo'; tiATi.datos=null; limpiarTIaTI(); pintarTIaTI(aggCats()); return Promise.resolve(); }
  if(tiPidiendo) return tiPidiendo;
  const url=new URL(TI_URL);
  url.searchParams.set('anio', String(P.anio));
  const temprano=tiTemprano; tiTemprano=null;
  const peticion=temprano
    ? temprano.then(d=>(d && d.anio===P.anio) ? d : traer(url.href))
    : traer(url.href);
  tiPidiendo=peticion.then(datos=>{
    if(!datos || !datos.categorias || !datos.categorias_v2) throw new Error('respuesta sin categorias');
    // La primera vez que hay datos se aplica el estado por omision; en un
    // refresco se respeta lo que eligio el usuario.
    const primera=tiATi.estado!=='listo';
    tiATi.datos=datos; tiATi.estado='listo';
    if(primera) limpiarTIaTI();
  }).catch(err=>{
    console.warn('[Experiencia] TI a TI:', err);
    if(!fondo || !tiATi.datos){ tiATi.datos=null; tiATi.estado='error'; limpiarTIaTI(); }
  }).then(()=>{
    tiPidiendo=null;
    // Con el boton puesto, los datos nuevos cambian el volumen.
    if(tiATi.sin){ aplicarTipoRegistro(tipoRegistro); _cacheHojaPeriodo={modo:null, tipo:null, set:null}; renderAll(); }
    else pintarTIaTI(aggCats());
  });
  return tiPidiendo;
}

// tabs
RAIZ.querySelectorAll('.tab').forEach(t=>t.onclick=()=>mostrarPanel(t.dataset.panel));

// Baja la ventana hasta `el` (la tarjeta de las pestañas de abajo) con aire
// arriba. La ventana es lo unico que hace scroll (assets/css/kpis-fijos.css)
// y no hay barra superior fija; lo unico que tapa es la rejilla de KPIs si
// esta fijada ("Fijar KPIs"), asi que se descuenta su alto.
function llevarA(el){
  if(!el || !el.getBoundingClientRect) return;
  const rejilla=document.getElementById('kpis-exp');
  const fija=rejilla && window.KpisFijos && rejilla.classList.contains(window.KpisFijos.CLASE);
  const tapa=fija ? rejilla.getBoundingClientRect().height : 0;
  const top=el.getBoundingClientRect().top + window.pageYOffset - tapa - 12;
  const quieto=window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  window.scrollTo({top:Math.max(0, top), behavior:quieto?'auto':'smooth'});
}

// Tarjetas que abren su panel (ver PANEL_KPI).
if(seleccionKpi) window.SeleccionKpi.escuchar([document.getElementById('kpis-exp')], 'data-indicador', k=>{
  seleccionKpi.alternar(k);
  if(seleccionKpi.clave) mostrarPanel(PANEL_KPI[seleccionKpi.clave]);
  renderKPIs(aggCats(), currentCats());
  window.SeleccionKpi.enfocar([document.getElementById('kpis-exp')], 'data-indicador', k);
  // Despues del foco: focus() lleva la ventana al boton y cortaba el scroll
  // suave que se lanzaba antes. Segundo clic (quita la marca): no se mueve.
  if(seleccionKpi.clave){
    const pestanas=RAIZ.querySelector('.tabs');
    llevarA(pestanas && pestanas.closest('.card') || pestanas);
  }
});

// Diagnostico: cada renderAll() (el primero, el de Sin TI a TI, los de
// filtros y refrescos) se mide por fuera, sin tocar su cuerpo. La
// declaracion function es reasignable; los que la llaman la buscan al
// llamarla, asi que todos pasan por aqui.
if (DIAG) {
  const renderOriginal = renderAll;
  let nRender = 0;
  renderAll = function(){
    const t = performance.now();
    try { return renderOriginal.apply(this, arguments); }
    finally { diagAnotar('renderAll #' + (++nRender) + (tiATi.sin ? ' (Sin TI a TI)' : ''), performance.now() - t); }
  };
}

fillPO(); fillSO();
/* "Sin TI a TI" es la vista por omision: el primer pintado espera sus datos
   para no mostrar unas cifras con TI a TI que segundos despues bajan. Un
   handler lento no debe dejar la pestaña vacia: pasado ESPERA_TI_MS se pinta
   completo con el aviso "Calculando" (pintarTIaTI) y se restan al llegar.
   Sin await: el resto del modulo (desplegables, TableroExperienciaModulo)
   tiene que quedar listo aunque TI a TI tarde. */
const ESPERA_TI_MS=15000;
if(TI_SIN_POR_OMISION && !errApi){
  let pintado=false;
  const pintar=()=>{ if(!pintado){ pintado=true; renderAll(); } };
  pintarTIaTI(aggCats());
  notaTi.hidden=false;
  notaTi.innerHTML='<b>Cargando el tablero sin TI a TI…</b>';
  document.getElementById('kpis-exp').innerHTML='<div class="empty" style="grid-column:1/-1">Cargando…</div>';
  const espera=setTimeout(pintar, ESPERA_TI_MS);
  // Con los datos y el boton puesto, pedirTIaTI ya pinto; si fallo, aqui.
  pedirTIaTI().then(()=>{ clearTimeout(espera); if(tiATi.sin) pintado=true; else pintar(); });
} else {
  renderAll();
  pedirTIaTI();
}

/* Capa visual de los desplegables (Director, Product Owner, Manager, Service
   Owner, Ver por, "ver por" de las graficas...). Es el MISMO componente que
   usa el resto del tablero, no una copia: assets/js/desplegable.js.

   Los <select> siguen intactos -mismos ids, mismas <option>, mismos
   `sel.onchange = ...` de aqui arriba-; el componente solo los tapa y les
   dispara su `change` de siempre. Los catalogos encadenados (fillPO/fillSO
   rehacen el innerHTML) los redibuja su MutationObserver, y "Limpiar", que
   escribe .value por propiedad, lo repinta su red de seguridad.

   El guardia cubre las dos vidas del archivo: la pagina suelta lo carga con
   su propio <script>, y en la pestaña lo trae dashboard.html. */
if (window.Desplegable) Desplegable.montar(RAIZ);

/* === REFRESCO (inicio) ===
   Refresco automatico (el de dashboard.js, cada RefrescoAuto.INTERVALO_DATOS)
   y boton "Actualizar". La carga de arriba corre una sola vez, al montar el
   modulo; aqui se vuelve a pedir experiencia.ashx -nunca el respaldo- y la
   respuesta entra en P (adoptarDatos). Lo que el usuario eligio vive en
   variables y se queda: Director / PO / Manager / SO, "Ver por", tipo de
   registro, la seleccion de las graficas de Vencidas / Activas, las casillas
   del Historico, la tarjeta elegida y el panel a la vista. Las tablas de
   arbol se rehacen con renderAll, como al cambiar un filtro; las filas que
   estaban desplegadas se vuelven a desplegar (estadoArboles).
   Si falla, P no cambia: lo de antes se queda y la pastilla lo avisa. Con
   un modal abierto no se refresca (puedeRefrescar): repintar cambiaria lo
   que esta debajo mientras se lee. */
const ARBOLES=['bodyDet','bodySin','bodyHist'];
const MODALES=['modalBk','obsBk','catPopupBk','histChartPopupBk','descargaBk','ayudaBk'];

// Nombre estable de una fila de arbol: el title (ruta completa) o el texto
// de su primera celda con nombre. Los data-g / data-g2 son posiciones y
// cambian si los datos nuevos ordenan distinto.
function claveFila(tr){
  const celda=[...tr.cells].find(td=>!td.querySelector('input'));
  if(!celda) return null;
  const nombre=celda.getAttribute('title') || celda.textContent.trim();
  return (tr.classList.contains('c1row')?'1|':'2|')+nombre;
}
function estadoArboles(){
  const estado={};
  ARBOLES.forEach(id=>{
    const cuerpo=document.getElementById(id);
    if(!cuerpo) return;
    estado[id]=[...cuerpo.querySelectorAll('tr.c1row.open, tr.c2exp.open')].map(claveFila).filter(Boolean);
  });
  return estado;
}
// En el orden de antes (padres primero), con su propio onclick: la fila
// abre a sus hijos igual que con un clic.
function restaurarArboles(estado){
  Object.keys(estado).forEach(id=>{
    const cuerpo=document.getElementById(id);
    if(!cuerpo) return;
    estado[id].forEach(clave=>{
      const tr=[...cuerpo.querySelectorAll('tr.c1row, tr.c2exp')]
        .find(x=>!x.classList.contains('open') && claveFila(x)===clave);
      if(tr && tr.onclick) tr.onclick({target:tr});
    });
  });
}

// Director y Manager salen de P: se rehacen con la lista nueva y conservan
// lo elegido; si ya no viene, ese filtro (y el de abajo) se quita.
function llenarDuenos(){
  selDir.innerHTML='<option value="">— Todos —</option>'+Catalogos.opciones(P.directores);
  selDir.value=fDir; if(selDir.value!==fDir){ fDir=''; fPO=''; }
  selMgr.innerHTML='<option value="">— Todos —</option>'+Catalogos.opciones(P.managers||[]);
  selMgr.value=fMgr; if(selMgr.value!==fMgr){ fMgr=''; fSO=''; }
  fillPO(); selPO.value=fPO; if(selPO.value!==fPO) fPO='';
  fillSO(); selSO.value=fSO; if(selSO.value!==fSO) fSO='';
}

function adoptarDatos(nuevo){
  const arboles=estadoArboles();
  const eraRespaldo=!!errApi;
  P=nuevo;
  AGR=P.agrupadores;
  ACOLOR=Paleta.mapa(AGR || Object.keys(P.acolor || {}));
  HAY_TIPOS=hayTiposEn(P);
  catV2ByPath._map=null;
  _cacheHojaPeriodo={modo:null, tipo:null, set:null};
  // Datos en vivo otra vez: fuera el aviso de respaldo.
  if(eraRespaldo){ errApi=undefined; RAIZ.querySelectorAll('.exp-aviso-origen').forEach(n=>n.remove()); }
  // Automatizados SLA: el modo y tipo a la vista se vuelve a pedir sin pasar
  // por "cargando" (abajo); los demas, al verlos.
  const actual=claveAutomatizados(modoTiempo);
  Object.keys(automatizados).forEach(k=>{ if(k!==actual || eraRespaldo) delete automatizados[k]; });
  const actualSoria=claveSoria(modoTiempo);
  Object.keys(soria).forEach(k=>{ if(k!==actualSoria || eraRespaldo) delete soria[k]; });
  if(!HAY_TIPOS) tipoRegistro='todos';
  aplicarTipoRegistro(tipoRegistro); pintarTipoRegistro();
  if(grpTipo) grpTipo.style.display = HAY_TIPOS ? '' : 'none';
  llenarDuenos();
  pintarCabecera(DatosInfo.ahoraLocal());
  renderAll();
  restaurarArboles(arboles);
  // TI a TI: hasta que lleguen los nuevos, el boton resta con los de antes.
  pedirTIaTI(true);
  return Promise.all([pedirAutomatizados(modoTiempo, true), pedirSoria(modoTiempo, true)]);
}

let refrescoEnCurso=null;
function refrescar(){
  if(!refrescoEnCurso){
    refrescoEnCurso=traer(API_URL)
      .then(nuevo=>{ if(!nuevo || !Array.isArray(nuevo.categorias)) throw new Error('respuesta sin categorias'); return nuevo; })
      .then(nuevo=>{ adoptarDatos(nuevo); return null; }, err=>{
        // En respaldo la pastilla ya dice que no es en vivo; no se agrega nada.
        if(!errApi) DatosInfo.avisoRefresco(document.getElementById('corteFecha'),
          '⚠ No se pudo actualizar ('+DatosInfo.fechaHora(DatosInfo.ahoraLocal())+'); se muestran los datos anteriores',
          String(err && err.message || err));
        console.warn('[Experiencia] refresco:', err);
        const acceso=/HTTP (401|403)\b/.exec(String(err && err.message));
        return acceso ? Number(acceso[1]) : null;
      })
      .catch(err=>{ console.error('[Experiencia] refresco:', err); return null; })
      .then(r=>{ refrescoEnCurso=null; return r; });
  }
  return refrescoEnCurso;
}

const btnActualizar=document.getElementById('btnActualizarExp');
if(window.RefrescoAuto) RefrescoAuto.cablearBoton(btnActualizar, refrescar);

window.TableroExperienciaModulo = {
  refrescar,
  // dashboard.js, al volver a la pestaña desde otra: "TI a TI" no se
  // recuerda entre pestañas (decision del dueño), vuelve a Incluidos.
  alVolver: ()=>{ if(limpiarTIaTI()) renderAll(); },
  puedeRefrescar: ()=>!refrescoEnCurso && !MODALES.some(id=>{
    const m=document.getElementById(id); return m && m.classList.contains('show');
  }),
};
/* === REFRESCO (fin) === */

})();
