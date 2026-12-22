/* =========================================================================
   Tablero de Backlog — modulo propio
   -------------------------------------------------------------------------
   Extraido de dashboard.js (seccion "3. Tablero de Backlog"). La logica del
   tablero -KPIs, graficas, filtros, cross-filter, detalle, "mas antiguos por
   lider"- baja aqui TAL CUAL: no se recalculo nada, no se renombro nada
   y no se cambio ningun color.

   Funciona de dos maneras, como experiencia/ y qa/:

   - suelto, abriendo backlog/backlog.html;
   - embebido en la pestana "Backlog" de dashboard.html, que lo monta con
     moduloEmbebido() (dashboard.js).

   Dependencias COMPARTIDAS, que siguen viviendo fuera y NO se copian aqui:
   Chart.js, Paleta (assets/js/paleta.js, de donde sale el color por lider),
   Barras (assets/js/barras.js), Desplegable (assets/js/desplegable.js) y
   DatosInfo (assets/js/datos-info.js).

   Lo que si esta copiado abajo es el minimo del preambulo de dashboard.js que
   este tablero leia por scope global y que aqui ya no alcanza. Son las MISMAS
   implementaciones, con el MISMO contrato: FMT devuelve '' con null (no
   redondea como el FMT de Experiencia) y PCT toma (parte, total) (no una
   fraccion). No se reconciliaron con las de Experiencia ni con las de QA a
   proposito: cada modulo se quedo con el contrato que ya tenia.
   ========================================================================= */

/* Todo el modulo va dentro de un IIFE, como experiencia.js y qa.js. Es
   obligatorio, no cosmetico: embebido, este archivo se inyecta como <script>
   clasico en la MISMA pagina que dashboard.js, y las copias del preambulo de
   aqui abajo -FMT, escapeHtml, PCT...- chocarian con las de dashboard.js en
   el scope lexico global ("Identifier 'FMT' has already been declared", que
   aborta el archivo entero y deja la pestana con el marcado y sin tablero).
   Dentro del IIFE cada juego de helpers se queda en su propio scope y los dos
   conviven sin verse. */
(function () {

/* ---- Copiado de dashboard.js, seccion "1. Preambulo compartido" ---------- */

/* La implementacion vive en assets/js/escape.js, una sola para todo el
   tablero. Aqui quedan los dos nombres locales porque los usan decenas de
   plantillas de este archivo; lo que ya no se repite es la logica. */
function escapeHtml(s) { return Escape.html(s); }
function escapeAttr(s) { return Escape.attr(s); }

const FMT = n => (n === null || n === undefined || n === '') ? '' : Number(n).toLocaleString('es-MX');
const PCT = (parte, total) => total > 0 ? Math.round(100 * parte / total) + '%' : '—';

const miniBar = (pct, color) =>
  `<span class="mini" title="${Math.round(pct)}%"><i style="width:${Math.max(0,Math.min(100,pct))}%;background:${color}"></i></span>`;

/* Semaforo de severidad ORIGINAL -rojo / naranja / oro / verde-. SOLO lo usa
   "Por prioridad" del Backlog (chart-prioridad-bl); la vista de SLA sigue con
   su COLOR_PRIORIDAD y su escala verde de marca, en dashboard.js. */
const COLOR_PRIORIDAD_SEMAFORO = {
  'Critica': '#dc2626', 'Crítica': '#dc2626',
  'Alta': '#d97706', 'Media': '#eab308', 'Baja': '#16a34a'
};

function dimensionesActivas(filtro) {
  return Object.entries(filtro).filter(([, v]) => v !== null);
}

// Saca el mensaje util de una pagina de error de ASP.NET/IIS. Sin esto, al
// quitar solo las etiquetas quedaba el CSS de la propia pagina de error
// ('body {font-family:"Verdana"...') y el mensaje real se perdia.
function resumirHtmlError(html) {
  const texto = String(html)
    .replace(/\x3Chead[\s\S]*?\x3C\/head\x3E/gi, ' ')
    .replace(/\x3Cstyle[\s\S]*?\x3C\/style\x3E/gi, ' ')
    .replace(/\x3Cscript[\s\S]*?\x3C\/script\x3E/gi, ' ')
    .replace(/\x3C!--[\s\S]*?--\x3E/g, ' ')
    .replace(/\x3C[^\x3E]*\x3E/g, ' ')
    .replace(/&nbsp;/g, ' ').replace(/&quot;/g, '"').replace(/&#39;/g, "'")
    .replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>')
    .replace(/\s+/g, ' ')
    .trim();
  return texto.slice(0, 400) || 'sin detalle en la respuesta';
}

/* Ruteo de los backlog_*.ashx.

   Esta es la UNICA pieza que no bajo verbatim de dashboard.js. La de alla
   ancla las rutas contra `document.baseURI`, que sirve mientras el unico
   documento sea dashboard.html; la pagina suelta de este modulo vive un nivel
   mas abajo y con ese criterio pediria backlog/handlers/*.ashx.

   Se resuelve contra la URL de ESTE script, que es el mismo archivo en los dos
   casos -backlog/backlog.js suelto, y backlog/backlog.js inyectado por
   moduloEmbebido-, asi que '../handlers/' cae en la raiz del sitio en ambos.
   Es el mismo recurso que ya usan qa.js y experiencia.js, y da exactamente la
   misma URL que daba dashboard.js cuando el Backlog vivia alli:
   <sitio>/handlers/backlog_resumen.ashx. document.currentScript es valido aqui
   porque estas lineas corren antes del primer await. */
const BASE_ASHX = (function () {
  const yo = document.currentScript && document.currentScript.src;
  try { return new URL('../handlers/', yo).href; }
  catch (e) { return 'handlers/'; }
})();

function urlHandler(ruta) {
  if (/^(https?:)?\/\//i.test(ruta) || ruta.startsWith('/')) return ruta;
  return new URL(BASE_ASHX + ruta, location.href).href;
}

/* Copiada de dashboard.js sin cambios, incluido el enganche de MockData -que
   recibe la ruta pelada, 'backlog_resumen.ashx?...'- y los dos mensajes de
   error, que son lo que pinta estadoError() en el sello de la cabecera. */
async function obtenerJSON(ruta) {
  if (window.MockData && window.MockData.MOCK_DATA) return window.MockData.obtenerJSONMock(ruta);
  const resp = await fetch(urlHandler(ruta), { cache: 'no-store' });
  const texto = await resp.text();

  // Los handlers .ashx devuelven el error como JSON ({error, tipo}), asi que
  // se puede mostrar la causa real en pantalla.
  let datos = null;
  try { datos = JSON.parse(texto); } catch (e) { /* no era JSON */ }

  if (!resp.ok) {
    throw new Error(`${ruta} -> HTTP ${resp.status}. ${(datos && datos.error) || resumirHtmlError(texto)}`);
  }
  if (datos === null) throw new Error(`${ruta} -> la respuesta no es JSON.`);
  return datos;
}

// Fila de tarjetas de KPI. t = { l: etiqueta, v: valor, f: pie, s: semaforo,
// k: clave si la tarjeta filtra }. `sel` (SeleccionKpi, opcional) pone la
// marca y el boton que cubre las tarjetas con k.
function htmlTarjetasKpi(tarjetas, sel) {
  return tarjetas.map(t => {
    const filtra = !!(t.k && sel);
    return `
    <div class="kpi ${t.s ?? ''}${filtra ? sel.clases(t.k) : ''}">
      <div class="lbl">${t.l}</div>
      <div class="val">${t.v}</div>
      <div class="foot">${t.f ?? ''}</div>${filtra ? sel.boton(t.k, `${t.l}: ${t.v}`, t.titulo) : ''}
    </div>`;
  }).join('');
}

// Dos cifras con su rotulo en el lugar del .val, para una tarjeta que
// muestra dos metricas sin sumarlas (Dentro / Fuera SLA).
function htmlParKpi(rotuloA, valorA, rotuloB, valorB) {
  return `<span class="kpi-par">
      <span><small>${rotuloA}</small>${FMT(valorA)}</span>
      <span><small>${rotuloB}</small>${FMT(valorB)}</span>
    </span>`;
}

function seleccionados(id) {
  return Array.from(document.getElementById(id).selectedOptions).map(o => o.value);
}

function estadoCargando(id) { DatosInfo.mensaje(id, 'Cargando...'); }

// Pastilla de la cabecera con el sello de resumen.meta (un corte: no trae
// periodo). El mismo nodo sirve para "Cargando..." y el error. Con MOCK_DATA
// (solo pruebas locales) avisa que los datos son simulados, como en SLA.
function estadoOk(id, meta, opciones) {
  const simulados = window.MockData && window.MockData.MOCK_DATA;
  DatosInfo.pintar(id, meta, simulados
    ? { ...(opciones || {}), sufijo: ((opciones && opciones.sufijo) || '') + ' · Datos simulados (MOCK_DATA), no reales' }
    : opciones);
}

function estadoError(id, err) {
  DatosInfo.mensaje(id, `Error al cargar datos: ${err.message}`, err.message);
  console.error(err);
}

function hacerOrdenable(tabla) {
  if (!tabla || !tabla.tHead || !tabla.tBodies.length) return;
  const ths = Array.from(tabla.tHead.rows[0].cells);
  ths.forEach((th, i) => {
    th.addEventListener('click', () => {
      const asc = th.dataset.orden !== 'asc';
      ths.forEach(o => {
        delete o.dataset.orden;
        const marca = o.querySelector('.ord');
        if (marca) marca.remove();
      });
      th.dataset.orden = asc ? 'asc' : 'desc';
      th.insertAdjacentHTML('beforeend', `<span class="ord">${asc ? '▲' : '▼'}</span>`);

      const numerica = th.classList.contains('num');
      const cuerpo = tabla.tBodies[0];
      const valor = fila => (fila.cells[i] ? fila.cells[i].textContent.trim() : '');
      Array.from(cuerpo.rows)
        .sort((a, b) => {
          const x = valor(a), y = valor(b);
          const cmp = numerica
            ? (parseFloat(x.replace(/[^\d.-]/g, '')) || 0) - (parseFloat(y.replace(/[^\d.-]/g, '')) || 0)
            : x.localeCompare(y, 'es');
          return asc ? cmp : -cmp;
        })
        .forEach(fila => cuerpo.appendChild(fila));
    });
  });
}

// Las graficas creadas dentro de un panel oculto nacen con tamaño 0: Chart.js
// mide el canvas al construirlo y display:none lo deja en cero.
function redimensionar(graficos) {
  Object.values(graficos).forEach(g => { if (g) g.resize(); });
}

function activarSubtabs(contenedor, alMostrar) {
  contenedor.querySelectorAll('.tab').forEach(tab => {
    tab.addEventListener('click', () => {
      contenedor.querySelectorAll('.tab').forEach(t => t.classList.toggle('active', t === tab));
      contenedor.querySelectorAll('.panel').forEach(p =>
        p.classList.toggle('active', p.id === tab.dataset.panel));
      if (alMostrar) alMostrar(tab.dataset.panel);
    });
  });
}

function etiquetaDelClic(gr, evento) {
  const els = gr.getElementsAtEventForMode(evento, 'nearest', { intersect: true }, true);
  if (!els.length) return null;
  return gr.data.labels[els[0].index] ?? null;
}

// Resalta con un contorno oscuro el elemento seleccionado de una grafica.
function bordesSeleccion(etiquetas, seleccionada, grosorNormal) {
  return {
    borderColor: etiquetas.map(e => e === seleccionada ? '#191919' : '#fff'),
    borderWidth: etiquetas.map(e => e === seleccionada ? 3 : grosorNormal),
  };
}

/* Cifra de cada segmento DENTRO de la barra apilada. */
const ETIQUETAS_SEGMENTO = {
  id: 'etiquetasSegmento',
  afterDatasetsDraw(chart) {
    const ctx = chart.ctx;
    const horizontal = chart.options && chart.options.indexAxis === 'y';
    const ALTO_TEXTO = 14;   // alto minimo de caja para que quepa la cifra
    const AIRE = 6;          // margen a los costados, dentro del segmento
    ctx.save();
    ctx.font = Barras.fuente(11);
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    chart.data.datasets.forEach((ds, i) => {
      const meta = chart.getDatasetMeta(i);
      if (meta.hidden) return;
      meta.data.forEach((barra, j) => {
        const v = ds.data[j];
        if (!v) return;
        const base = barra.base ?? 0;
        const largo = Math.abs(base - (horizontal ? barra.x : barra.y));
        const grueso = Math.abs(horizontal ? barra.height : barra.width);
        const alto = horizontal ? grueso : largo;
        const ancho = horizontal ? largo : grueso;
        const texto = FMT(v);
        if (alto < ALTO_TEXTO) return;
        if (ancho < ctx.measureText(texto).width + AIRE * 2) return;
        const x = horizontal ? (base + barra.x) / 2 : barra.x;
        const y = horizontal ? barra.y : (base + barra.y) / 2;
        // Contorno oscuro: el mismo numero se lee sobre cualquier color de la paleta.
        ctx.strokeStyle = 'rgba(25,25,25,.72)';
        ctx.lineWidth = 3;
        ctx.strokeText(texto, x, y);
        ctx.fillStyle = '#fff';
        ctx.fillText(texto, x, y);
      });
    });
    ctx.restore();
  },
};

// Parte un texto en lineas que quepan en anchoMax, midiendo con el mismo ctx
// que lo va a dibujar.
function envolverTexto(ctx, texto, anchoMax) {
  const palabras = String(texto).split(/\s+/).filter(Boolean);
  if (!palabras.length) return [''];
  const lineas = [];
  let actual = palabras[0];
  for (const palabra of palabras.slice(1)) {
    const prueba = actual + ' ' + palabra;
    if (ctx.measureText(prueba).width <= anchoMax) actual = prueba;
    else { lineas.push(actual); actual = palabra; }
  }
  lineas.push(actual);
  return lineas;
}

function renderEmptyChart(canvasId, message) {
  const canvas = document.getElementById(canvasId);
  if (!canvas) return true;

  // Si quedaba una grafica viva en este canvas hay que matarla: si no, Chart.js
  // deja su dibujo y sus listeners de clic encima del mensaje.
  const previo = Chart.getChart(canvas);
  if (previo) previo.destroy();

  // Chart.js deja un ancho en pixeles inline sobre el canvas. Hay que soltarlo
  // ANTES de medir: si se vuelve a fijar en px, el canvas deja de encoger y
  // revienta la rejilla de tarjetas. Con width:100% el canvas se adapta al
  // .lienzo y solo el alto se fija a mano.
  canvas.removeAttribute('style');
  canvas.style.display = 'block';
  canvas.style.width = '100%';

  const caja = canvas.parentElement;
  const altoCaja = (caja && caja.clientHeight) || 0;
  const alto = altoCaja > 20 ? altoCaja : 180;
  canvas.style.height = alto + 'px';

  const ancho = canvas.clientWidth || (caja && caja.clientWidth) || 320;
  const dpr = window.devicePixelRatio || 1;
  canvas.width = Math.round(ancho * dpr);
  canvas.height = Math.round(alto * dpr);

  const ctx = canvas.getContext('2d');
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.clearRect(0, 0, ancho, alto);
  // Gris medio: se lee igual sobre el tema claro y el oscuro.
  ctx.fillStyle = '#9aa094';
  ctx.font = '13px system-ui, -apple-system, sans-serif';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';

  const lineas = envolverTexto(ctx, String(message ?? 'Sin datos.'), ancho - 32);
  const salto = 18;
  const y0 = alto / 2 - (lineas.length - 1) * salto / 2;
  lineas.forEach((linea, i) => ctx.fillText(linea, ancho / 2, y0 + i * salto));
  return true;
}

/* ---- Fin de lo copiado. Lo que sigue es el tablero, tal cual. ------------ */

const TableroBacklog = (function () {
  // Identidad por lider: la tabla COMPARTIDA de assets/js/paleta.js
  // (Paleta.registrarLideres / Paleta.colorLider). El color va con el NOMBRE
  // -el mapa fijo de paleta.js, los colores de siempre-, nunca con el ranking
  // de una grafica ni con el orden en que llegan los datos; el orden
  // alfabetico con `Sin Torre` al final es solo el de las LISTAS. Asi una
  // persona lleva el mismo color en la tendencia, la
  // antiguedad por lider, la tabla de resumen, los swatches, el correo y los
  // rankings de Experiencia.
  // AgingSort >= 5 es exactamente "mas de 30 dias" (ver 07_correo_backlog.sql).
  const SORT_MAS_30 = 5;

  const graficos = {};
  let datos = null;
  // El orden canonico de lideres del corte (A->Z, `Sin Torre` al final) tal
  // como lo devuelve la tabla compartida. Es el orden de referencia de las
  // leyendas; el color ya no se consulta contra el, sino por nombre.
  let ordenLideres = [];
  const filtro = { lider: null, grupo: null, prioridad: null, aging: null };
  const ETIQUETA_DIM = { lider: 'Lider', grupo: 'Grupo', prioridad: 'Prioridad', aging: 'Antiguedad' };

  /* "Criticos" filtra lo mismo que la barra Critica de "Por prioridad": un
     clic hace alternarFiltro('prioridad', 'Critica'), el clic de siempre en
     esa barra (tabla de antiguos, barra marcada), y otro clic lo quita. El
     estado es el de siempre, filtro.prioridad: SeleccionKpi pone la
     mecanica, asi que la barra tambien mueve la marca. Las cifras de las
     tarjetas no cambian: solo responden a Lider y Grupo (porLiderGrupo).
     "+30 dias" son dos tramos de antiguedad y el filtro admite uno; las
     demas son result sets aparte sin detalle: no filtran. */
  const KPI_CRITICOS = 'criticos';
  const PRIORIDAD_CRITICA = 'Critica';
  const seleccionKpi = (typeof window !== 'undefined' && window.SeleccionKpi)
    ? new window.SeleccionKpi({ valida: k => k === KPI_CRITICOS }) : null;
  function marcarKpis() {
    if (seleccionKpi) seleccionKpi.clave = filtro.prioridad === PRIORIDAD_CRITICA ? KPI_CRITICOS : '';
    return seleccionKpi;
  }

  // Atajo local: el color lo resuelve la tabla compartida, no esta pestana.
  const colorLider = nombre => Paleta.colorLider(nombre);
  function hayFiltro() { return dimensionesActivas(filtro).length > 0; }
  // hayFiltro() solo mira el cross-filter de las graficas. Para los mensajes de
  // "sin datos" tambien cuentan los multiselect de arriba.
  function hayFiltroAlguno() {
    return hayFiltro()
      || ['f-c1-bl', 'f-grupos-bl', 'f-lideres-bl'].some(id => seleccionados(id).length > 0);
  }

  // Los 6 result sets son agregados completos por (Lider, Grupo): filtrar por
  // esas dos dimensiones es exacto, sin depender de ningun tope.
  function porLiderGrupo(conjunto, omitir) {
    return (conjunto || []).filter(x => {
      if (omitir !== 'lider' && filtro.lider !== null && x.Lider !== filtro.lider) return false;
      if (omitir !== 'grupo' && filtro.grupo !== null && x.Grupo !== filtro.grupo) return false;
      return true;
    });
  }
  // Prioridad y antiguedad viven en result sets distintos (marginales, no una
  // tabla cruzada), asi que solo pueden filtrar al conjunto al que pertenecen.
  function agingFiltrado(omitir) {
    return porLiderGrupo(datos.resumen.aging, omitir)
      .filter(x => omitir === 'aging' || filtro.aging === null || x.Aging === filtro.aging);
  }

  function alternarFiltro(dim, valor) {
    if (valor === null || valor === undefined) return;
    filtro[dim] = (filtro[dim] === valor) ? null : valor;
    // Cambiar de lider invalida el grupo elegido: puede no existir en el nuevo.
    if (dim === 'lider') filtro.grupo = null;
    renderTodo();
  }

  function paramsFiltros() {
    const p = new URLSearchParams();
    const corte = document.getElementById('f-corte-bl').value;
    if (corte) p.set('fecha_corte', corte);
    const c1 = seleccionados('f-c1-bl');
    const grupos = seleccionados('f-grupos-bl');
    const lideres = seleccionados('f-lideres-bl');
    if (c1.length) p.set('c1', c1.join(','));
    if (grupos.length) p.set('grupos', grupos.join(','));
    if (lideres.length) p.set('lideres', lideres.join(','));
    return p;
  }

  function dibujar(id, config) {
    // Se busca por canvas y no en `graficos`: renderEmptyChart pudo haber
    // destruido la grafica anterior sin pasar por este registro.
    const previo = Chart.getChart(id);
    if (previo) previo.destroy();
    graficos[id] = new Chart(document.getElementById(id), config);
  }

  /* Cifra del primer y del ultimo punto de una linea. Es el plugin compartido
     de assets/js/lineas.js, atado al FMT de este tablero: las dos tendencias
     de aqui contestan "de cuanto salio y en cuanto acabo" sin pasar el raton.
     Se declara una vez y se enchufa por grafica, como ETIQUETAS_DENTRO. */
  const CIFRAS_EXTREMOS = Lineas.cifrasExtremos(FMT);

  const LEYENDA_ABAJO = { legend: { position: 'bottom', labels: { boxWidth: 12, font: { size: 10 } } } };
  const EJE_Y_CERO = { y: { beginAtZero: true, ticks: { precision: 0, callback: v => FMT(v) } } };

  // --------------------------------------------- reasignaciones (en vivo)
  /* datos.escalamiento llega aparte (backlog_reasignaciones.ashx): null
     mientras carga, { otroCorte } con una fecha de corte anterior -el
     procedimiento solo conoce el backlog de hoy- o { error }. */
  function filasEscalamiento() {
    const d = datos.escalamiento;
    return ((d && d.tickets) || []).filter(t =>
      (filtro.lider === null || t.Lider === filtro.lider) &&
      (filtro.grupo === null || t.GrupoActual === filtro.grupo));
  }

  // Nunca un cero cuando no hay dato: pie dice por que falta.
  function kpisEscalamiento() {
    const d = datos.escalamiento;
    if (!d) return { cambios: '…', retorno: '…', pie: 'cargando' };
    if (d.otroCorte) return { cambios: '—', retorno: '—', pie: 'solo disponible en el corte más reciente' };
    if (d.error) return { cambios: 'n/d', retorno: 'n/d', pie: 'no se pudo leer; ver pestaña Reasignaciones' };
    if (filtro.lider === null && filtro.grupo === null) {
      return { cambios: FMT(d.kpi.AbiertosMultiplesCambios), retorno: FMT(d.kpi.AbiertosConPingPong) };
    }
    const filas = filasEscalamiento();
    return { cambios: FMT(filas.filter(t => t.CambiosGrupo >= 1).length),
             retorno: FMT(filas.filter(t => t.Regresos >= 1).length) };
  }

  // ---------------------------------------------------------------------- KPIs
  function renderKpis() {
    const r = datos.resumen;
    let total, criticos, mayor30, reabiertos, exacto;

    if (!hayFiltro()) {
      const k = r.kpis || {};
      total = k.BacklogTotal ?? 0;
      criticos = k.Criticos ?? 0;
      mayor30 = k.Mayor30Dias ?? 0;
      reabiertos = k.Reabiertos ?? 0;
      exacto = true;
    } else {
      // Recalculo exacto: cada result set trae Lider y Grupo, asi que la suma
      // filtrada equivale a lo que devolveria el SP con esos filtros.
      const pr = porLiderGrupo(r.prioridad);
      total = pr.reduce((a, x) => a + (x.Total ?? 0), 0);
      criticos = pr.reduce((a, x) => a + (x.Critica ?? 0), 0);
      mayor30 = porLiderGrupo(r.aging).filter(x => (x.AgingSort ?? 0) >= SORT_MAS_30)
        .reduce((a, x) => a + (x.Tickets ?? 0), 0);
      reabiertos = porLiderGrupo(r.reabiertos).reduce((a, x) => a + (x.Tickets ?? 0), 0);
      exacto = true;
    }

    /* Dentro / Fuera SLA. Sin cross-filter salen TAL CUAL de las columnas
       DentroSLA, FueraSLA y TramiteCompra del result set 1 (kpis). Con
       cross-filter se suma el result set 6 (Lider, Grupo, EstadoSLA, Tickets),
       que es un agregado completo por (Lider, Grupo), con la MISMA regla que
       usa el procedimiento para esas columnas:
         DentroSLA     = 'Dentro SLA' + 'Dentro SLA(Subestado)'
         FueraSLA      = 'Fuera SLA'
         TramiteCompra = 'Tramite de compra'
       Tramite de compra no es ni dentro ni fuera: va en el pie. El % fuera es
       sobre todo el backlog, como el "% Fuera SLA" del correo de direccion, y
       el semaforo usa sus mismos cortes: <=5% verde, <=15% ambar, si no rojo. */
    const sla = { dentro: 0, fuera: 0, tramite: 0, total: 0 };
    if (!hayFiltro() && r.kpis && r.kpis.DentroSLA !== undefined) {
      sla.dentro = r.kpis.DentroSLA ?? 0;
      sla.fuera = r.kpis.FueraSLA ?? 0;
      sla.tramite = r.kpis.TramiteCompra ?? 0;
      sla.total = total;
    } else {
      for (const x of porLiderGrupo(r.sla)) {
        const n = x.Tickets ?? 0;
        sla.total += n;
        if (x.EstadoSLA === 'Dentro SLA' || x.EstadoSLA === 'Dentro SLA(Subestado)') sla.dentro += n;
        else if (x.EstadoSLA === 'Fuera SLA') sla.fuera += n;
        else if (x.EstadoSLA === 'Tramite de compra') sla.tramite += n;
      }
    }
    const pctFuera = sla.total > 0 ? 100 * sla.fuera / sla.total : null;
    const semSla = pctFuera === null ? '' : (pctFuera <= 5 ? 'sv' : pctFuera <= 15 ? 'sa' : 'sr');
    const pieSla = `${PCT(sla.fuera, sla.total)} fuera`
      + (sla.tramite > 0 ? ` · ${FMT(sla.tramite)} en tramite de compra` : '');

    const corte = document.getElementById('f-corte-bl').value;
    // "sobre lo filtrado" solo si lo es: las cifras solo siguen a Lider y
    // Grupo. Con Prioridad o Antiguedad elegidas siguen siendo del corte.
    const filtradas = filtro.lider !== null || filtro.grupo !== null;
    const pie = filtradas ? 'sobre lo filtrado' : (corte ? `corte ${corte}` : '');

    const esc = kpisEscalamiento();
    const tarjetas = [
      { l: 'Backlog', v: FMT(total), f: pie },
      { l: 'Criticos', v: FMT(criticos), f: `${PCT(criticos, total)} del backlog`, s: 'sr',
        k: KPI_CRITICOS, titulo: 'Filtrar el tablero por prioridad Critica' },
      { l: 'Dentro / Fuera SLA', v: htmlParKpi('Dentro SLA', sla.dentro, 'Fuera SLA', sla.fuera), f: pieSla, s: semSla },
      { l: '+30 dias', v: FMT(mayor30), f: `${PCT(mayor30, total)} del backlog` },
      { l: 'Abiertos múltiples cambios', v: esc.cambios, f: esc.pie || 'cambiaron de grupo al menos una vez · en vivo' },
      { l: 'Tickets con retorno de grupo', v: esc.retorno, f: esc.pie || 'regresaron a un grupo anterior · en vivo' },
      { l: 'Reabiertos', v: FMT(reabiertos), f: 'mas de un intento de solucion' },
    ];

    document.getElementById('kpis-bl').innerHTML = htmlTarjetasKpi(tarjetas, marcarKpis());
  }

  // -------------------------------------------------------------------- graficas

  // El historico solo trae la dimension Lider, asi que un cross-filter por
  // grupo / prioridad / antiguedad no se puede reconstruir exacto hacia atras.
  // Se calcula que proporcion del backlog de cada lider deja pasar ese filtro
  // EN EL CORTE ACTUAL y esa proporcion se aplica a toda su serie. Devuelve
  // null cuando no hace falta escalar -sin filtros, o solo por lider-, que es
  // el unico caso en que la tendencia es exacta.
  function escalasTendencia() {
    if (filtro.grupo === null && filtro.prioridad === null && filtro.aging === null) return null;

    const pr = datos.resumen.prioridad || [];
    const base = sumaPor(pr, 'Lider', 'Total');

    // Numerador: prioridad ya filtrada por grupo, tomando la columna de la
    // prioridad elegida -o el Total si no hay prioridad en el filtro-.
    const campo = filtro.prioridad ?? 'Total';
    const num = new Map();
    for (const x of pr) {
      if (filtro.grupo !== null && x.Grupo !== filtro.grupo) continue;
      num.set(x.Lider, (num.get(x.Lider) ?? 0) + (x[campo] ?? 0));
    }

    // La antiguedad vive en otro result set -una marginal, no una tabla
    // cruzada-, asi que entra como proporcion extra por lider.
    if (filtro.aging !== null) {
      const totAg = new Map(), selAg = new Map();
      for (const x of datos.resumen.aging || []) {
        if (filtro.grupo !== null && x.Grupo !== filtro.grupo) continue;
        totAg.set(x.Lider, (totAg.get(x.Lider) ?? 0) + (x.Tickets ?? 0));
        if (x.Aging === filtro.aging) selAg.set(x.Lider, (selAg.get(x.Lider) ?? 0) + (x.Tickets ?? 0));
      }
      for (const [l, v] of num) {
        const t = totAg.get(l) ?? 0;
        num.set(l, t > 0 ? v * (selAg.get(l) ?? 0) / t : 0);
      }
    }

    const porLider = new Map();
    for (const [l, b] of base) porLider.set(l, b > 0 ? (num.get(l) ?? 0) / b : 0);

    const sumaBase = [...base.values()].reduce((a, v) => a + v, 0);
    const sumaNum = [...num.values()].reduce((a, v) => a + v, 0);
    return { porLider, global: sumaBase > 0 ? sumaNum / sumaBase : 0 };
  }

  // Aplica un factor a una serie [{Periodo, TicketsBacklog}].
  function escalarSerie(serie, factor) {
    if (factor === null || factor === undefined) return serie;
    return serie.map(p => ({ ...p, TicketsBacklog: Math.round((p.TicketsBacklog ?? 0) * factor) }));
  }

  // Texto del encabezado: que se esta viendo y si el numero es exacto.
  function pieTendencia(esc) {
    const activos = dimensionesActivas(filtro);
    if (!activos.length) return 'todos los lideres';
    const txt = activos.map(([d, v]) => ETIQUETA_DIM[d] + ': ' + v).join(' \u00b7 ');
    return esc ? txt + ' \u00b7 estimado con la proporcion del corte actual' : txt;
  }

  /* Serie total del periodo, siempre como el backlog AL CIERRE de cada
     periodo: por Semana o Mes, el ultimo corte guardado de esa semana o mes
     -el Backlog es una foto, no un flujo: sumar los cortes de un mes contaria
     los mismos tickets veinte veces, que es lo que hace el total agrupado de
     usp_CorreoBacklog_Historico (QA 2026-12-03, un lider: diciembre =
     4,229 + 4,292 + 4,324 = 12,845)-. Por eso la agrupacion se hace aqui,
     sobre una serie diaria.

     La serie diaria sale de la serie por lider (diaria, con los mismos
     filtros, y en QA exacta contra el total del SP) cuando el handler dice
     que viene completa; si llego al tope de lideres, el handler manda el
     total DIARIO del SP y se usa ese (backlog_historico.ashx, Series). */
  function serieTotalVisible() {
    const elegidos = seleccionados('f-lideres-bl');
    const h = datos.historico;
    const diario = new Map();
    if (h.porLiderCompleto !== false) {
      for (const x of h.porLider || []) {
        if (elegidos.length && !elegidos.includes(x.Lider)) continue;
        const d = String(x.FechaCorte).slice(0, 10);
        diario.set(d, (diario.get(d) ?? 0) + (x.Tickets ?? 0));
      }
    } else {
      for (const x of h.total || []) diario.set(String(x.Periodo).slice(0, 10), x.TicketsBacklog ?? 0);
    }
    return cierrePorPeriodo(diario, datos.granularidad);
  }

  // { 'yyyy-mm-dd' -> tickets } diario -> [{Periodo, TicketsBacklog}] con el
  // ultimo corte de cada periodo. Periodo = inicio de la semana (lunes) o del
  // mes, las mismas etiquetas que mandaba el SP.
  function cierrePorPeriodo(diario, granularidad) {
    const inicio = d => {
      if (granularidad === 'Mes') return d.slice(0, 8) + '01';
      if (granularidad !== 'Semana') return d;
      const f = new Date(d + 'T00:00:00Z');
      f.setUTCDate(f.getUTCDate() - (f.getUTCDay() + 6) % 7);
      return f.toISOString().slice(0, 10);
    };
    const cierre = new Map();
    for (const d of [...diario.keys()].sort()) cierre.set(inicio(d), diario.get(d));
    return [...cierre.entries()].map(([Periodo, TicketsBacklog]) => ({ Periodo, TicketsBacklog }));
  }

  function renderTendenciaTotal() {
    const hint = document.getElementById('hint-tendencia-bl');
    const esc = escalasTendencia();
    let serie;
    if (filtro.lider) {
      // La serie por lider si permite reconstruir la tendencia del filtro.
      const f = (datos.historico.porLider || []).filter(x => x.Lider === filtro.lider);
      const m = new Map();
      for (const x of f) m.set(String(x.FechaCorte).slice(0, 10), x.Tickets);
      serie = cierrePorPeriodo(m, datos.granularidad);
      serie = escalarSerie(serie, esc ? (esc.porLider.get(filtro.lider) ?? 0) : null);
    } else {
      serie = escalarSerie(serieTotalVisible(), esc ? esc.global : null);
    }
    hint.textContent = pieTendencia(esc);
    datos.serieVisible = serie;

    if (!serie.length) {
      renderLineaTendencia(serie);
      return renderEmptyChart('chart-tendencia-bl', hayFiltroAlguno()
        ? 'Sin backlog historico para los filtros activos.'
        : 'No hay cortes guardados en el historico para esta ventana.');
    }

    dibujar('chart-tendencia-bl', {
      type: 'line',
      // De cuanto backlog se salio y en cuanto se acabo, sobre la linea.
      plugins: [CIFRAS_EXTREMOS],
      data: {
        labels: serie.map(f => String(f.Periodo).slice(0, 10)),
        datasets: [{
          label: 'Backlog', data: serie.map(f => f.TicketsBacklog),
          borderColor: filtro.lider ? colorLider(filtro.lider) : Paleta.porIndice(0),
          backgroundColor: 'rgba(37,99,235,.12)', fill: true,
          borderWidth: 2, tension: .3, pointRadius: 3,
        }],
      },
      options: {
        responsive: true, maintainAspectRatio: false,
        plugins: { legend: { display: false } }, scales: EJE_Y_CERO,
      },
    });
    renderLineaTendencia(serie);
  }

  // Convierte el formato largo (FechaCorte, Lider, Tickets) en una serie por
  // lider, rellenando con 0 las fechas donde un lider no tiene filas -si no,
  // las lineas quedan desalineadas entre si-.
  function renderTendenciaLider() {
    // El multiselect de lideres ya se manda al SP, pero se vuelve a aplicar
    // aqui: es la unica forma de garantizar que la grafica siga la seleccion
    // aunque el backend -o el mock- devuelva la serie completa.
    const elegidos = seleccionados('f-lideres-bl');
    const f = (datos.historico.porLider || [])
      .filter(x => !elegidos.length || elegidos.includes(x.Lider));
    const esc = escalasTendencia();
    const fechas = [...new Set(f.map(x => String(x.FechaCorte).slice(0, 10)))].sort();
    // El orden de los datasets ES el orden de la leyenda, asi que va por el
    // canonico -A->Z, `Sin Torre` al final- y no por el orden en que el SP
    // devolvio las filas: dos cargas distintas pintan la misma leyenda.
    let nombres = Paleta.ordenarLideres([...new Set(f.map(x => x.Lider))]);
    // Con grupo / prioridad / antiguedad activos, los lideres que quedan en
    // cero bajo ese filtro se sacan: una linea plana en 0 solo ensucia.
    if (esc) nombres = nombres.filter(n => (esc.porLider.get(n) ?? 0) > 0);
    const mapa = new Map(f.map(x => [`${String(x.FechaCorte).slice(0,10)}|${x.Lider}`, x.Tickets]));

    const hint = document.getElementById('hint-tendencia-lider-bl');
    if (hint) {
      const pie = pieTendencia(esc);
      hint.textContent = pie === 'todos los lideres' ? 'avance de cada torre' : pie;
    }

    if (!fechas.length || !nombres.length) {
      return renderEmptyChart('chart-tendencia-lider-bl',
        'Ningun lider tiene backlog historico con los filtros activos.');
    }

    dibujar('chart-tendencia-lider-bl', {
      type: 'line',
      /* Cada torre trae la cifra de su extremo en SU color. Con muchos
         lideres no caben todas: el plugin omite la que pisaria a otra en vez
         de encimarlas, asi que se ven las que tienen sitio limpio. */
      plugins: [CIFRAS_EXTREMOS],
      data: {
        labels: fechas,
        datasets: nombres.map(n => ({
          label: n,
          data: fechas.map(d => {
            const v = mapa.get(`${d}|${n}`) ?? 0;
            return esc ? Math.round(v * (esc.porLider.get(n) ?? 0)) : v;
          }),
          borderColor: colorLider(n), backgroundColor: colorLider(n),
          // La linea del lider seleccionado se engrosa y las demas se atenuan.
          borderWidth: filtro.lider === n ? 4 : (filtro.lider ? 1 : 2),
          pointRadius: filtro.lider === n ? 3 : 2,
        })),
      },
      options: {
        responsive: true, maintainAspectRatio: false,
        plugins: LEYENDA_ABAJO, scales: EJE_Y_CERO,
        onClick: (evt, els, gr) => {
          if (!els.length) return;
          alternarFiltro('lider', gr.data.datasets[els[0].datasetIndex].label);
        },
      },
    });
  }

  function renderBarrasLider() {
    const pr = porLiderGrupo(datos.resumen.prioridad, 'lider');
    const m = new Map();
    for (const x of pr) m.set(x.Lider, (m.get(x.Lider) ?? 0) + (x.Total ?? 0));
    const ent = [...m.entries()].sort((a, b) => b[1] - a[1]);
    const etiquetas = ent.map(e => e[0]);
    const sel = bordesSeleccion(etiquetas, filtro.lider, 0);

    if (!etiquetas.length) {
      return renderEmptyChart('chart-lider-bl', 'Sin tickets en backlog para este corte y filtros.');
    }

    /* Medidas y cifra dentro las pone DashboardBarChart (assets/js/grafica.js);
       aqui solo queda lo propio de esta grafica. El color de lider es
       IDENTIDAD y lo resuelve por NOMBRE la tabla compartida (Paleta.colorLider,
       lo mismo que `paleta: { lider: true }`), asi que las barras pueden seguir
       ordenadas por volumen -mayor a menor- sin que nadie cambie de color.
       El contorno de seleccion manda sobre el juego compartido: va en
       `dataset`, que se aplica despues de las medidas. El radio ya lo pone el
       default compartido (Barras.RADIO). */
    graficos['chart-lider-bl'] = new DashboardBarChart({
      canvas: 'chart-lider-bl',
      etiquetas,
      datos: ent.map(e => e[1]),
      paleta: { lider: true },
      formato: FMT,
      dataset: { borderColor: sel.borderColor, borderWidth: sel.borderWidth },
      opciones: {
        maintainAspectRatio: false,
        plugins: { legend: { display: false }, tooltip: { callbacks: { label: c => `Tickets: ${FMT(c.raw)}` } } },
        scales: EJE_Y_CERO,
        onClick: (evt, _e, gr) => alternarFiltro('lider', etiquetaDelClic(gr, evt)),
      },
    }).render();
  }

  function renderBarrasPrioridad() {
    const pr = porLiderGrupo(datos.resumen.prioridad);
    const etiquetas = ['Critica', 'Alta', 'Media', 'Baja'];
    const valores = [
      pr.reduce((a, x) => a + (x.Critica ?? 0), 0),
      pr.reduce((a, x) => a + (x.Alta ?? 0), 0),
      pr.reduce((a, x) => a + (x.Media ?? 0), 0),
      pr.reduce((a, x) => a + (x.Baja ?? 0), 0),
    ];
    const sel = bordesSeleccion(etiquetas, filtro.prioridad, 0);

    // No basta con que haya filas: puede haber filas con las cuatro
    // prioridades en cero, y una grafica de puros ceros no dice nada.
    if (!valores.some(v => v > 0)) {
      return renderEmptyChart('chart-prioridad-bl', 'Sin tickets en backlog para este corte y filtros.');
    }

    /* El color va en `colores`, hecho, y NO por `paleta`: la prioridad es
       severidad -Critica/Alta/Media/Baja-, no identidad, y no entra en la
       paleta categorica. Aqui manda COLOR_PRIORIDAD_SEMAFORO -rojo, naranja,
       oro, verde-, que es el juego original de esta grafica y no el de la
       escala verde. Medidas y cifra dentro las trae DashboardBarChart. */
    graficos['chart-prioridad-bl'] = new DashboardBarChart({
      canvas: 'chart-prioridad-bl',
      etiquetas,
      datos: valores,
      colores: etiquetas.map(l => COLOR_PRIORIDAD_SEMAFORO[l]),
      formato: FMT,
      /* Aire local, y SOLO aqui. Son CUATRO categorias en una tarjeta de
         .grid3 -un tercio del ancho-, asi que la ranura de cada prioridad
         anda por los 85px y el tope compartido de 44px (Barras.GRUESA) deja
         la barra en la mitad de su ranura: mas hueco que barra. Subiendo
         SOLO el tope a 72px manda otra vez el .81 de los porcentajes
         compartidos -barra en el 81% de la ranura, 19% de aire entre
         vecinas- y en un monitor ancho el nuevo tope corta antes de que la
         barra se vuelva un bloque. Los dos porcentajes NO se tocan: el
         reparto es el mismo del resto del tablero. Va en `barra:` y no en
         Barras.GRUESA justo para no engordar las demas graficas. */
      barra: { maxBarThickness: 72 },
      dataset: { borderColor: sel.borderColor, borderWidth: sel.borderWidth },
      opciones: {
        maintainAspectRatio: false,
        plugins: { legend: { display: false }, tooltip: { callbacks: { label: c => `Tickets: ${FMT(c.raw)}` } } },
        scales: EJE_Y_CERO,
        onClick: (evt, _e, gr) => alternarFiltro('prioridad', etiquetaDelClic(gr, evt)),
      },
    }).render();
  }

  /* Apilada HORIZONTAL: una fila por CUBO DE ANTIGUEDAD -de 0-1 dias arriba
     al cubo mas viejo abajo, en orden de AgingSort- y dentro de la fila un
     segmento por lider. Es la misma matriz de siempre; lo unico que cambio
     respecto a la version vertical es el eje.

     El color es IDENTIDAD DE LIDER y lo resuelve colorLider() por NOMBRE
     (tabla compartida de paleta.js), asi que una persona lleva el mismo color aqui, en
     "Backlog por lider", en la matriz de abajo, en el drill-down y en el
     correo diario. Los lideres chicos se agrupan en "Otros" -mismo criterio
     que la matriz de "Resumen por antiguedad"-.

     La leyenda va ARRIBA y es la que nombra a cada lider con su color: un
     dataset ES un lider, asi que sigue siendo clicable -apagar una entrada
     saca a esa persona de todas las pilas- y envuelve sola cuando los
     nombres son largos. Por eso el nombre completo vive aqui y no en el eje:
     el eje solo lleva los rotulos cortos de los cubos.

     El clic en un segmento filtra por BUCKET de antiguedad, que es la
     CATEGORIA de la fila, no por lider. */
  function renderBarrasAging() {
    const m = construirMatrizAging(agingFiltrado('aging'));
    if (!m) {
      return renderEmptyChart('chart-aging-bl', 'Sin tickets en backlog para este corte y filtros.');
    }

    // El contorno marca la fila seleccionada. Va en cada dataset porque el
    // grosor se aplica por segmento, y asi se resalta la pila completa.
    const sel = bordesSeleccion(m.buckets, filtro.aging, 0);

    /* Aire local, y SOLO aqui. Son hasta siete filas de antiguedad en los
       260px del .lienzo -menos lo que se lleva la leyenda de arriba-, asi
       que la ranura de cada fila anda por los 30px y el juego compartido
       -.9 x .9 con tope de 44px- pegaria una fila con la siguiente. Con
       .78 x .88 la barra ocupa el 69% de su ranura, y el tope propio de 26px
       la deja compacta tambien cuando hay tres cubos y sobra alto. Va en
       `barra:` y no en Barras.GRUESA justo para no adelgazar las demas
       graficas. Barras cuadradas: `borderRadius: 0` pisa aqui, y solo aqui, el
       Barras.RADIO que Barras.aplicarDefaults() -lo llama dashboard.js, donde
       va montado Backlog- deja de default para todo `bar`. */
    graficos['chart-aging-bl'] = new DashboardBarChart({
      canvas: 'chart-aging-bl',
      etiquetas: m.buckets,
      barra: { categoryPercentage: 0.78, barPercentage: 0.88, maxBarThickness: 26 },
      dataset: { borderColor: sel.borderColor, borderWidth: sel.borderWidth, borderRadius: 0 },
      datasets: m.lideres.map(l => ({
        label: l,
        data: m.buckets.map(b => m.valores.get(`${b}|${l}`) ?? 0),
        backgroundColor: colorLider(l),
      })),
      /* Apilada: la cifra de cada segmento la pone ETIQUETAS_SEGMENTO, que
         sabe de segmentos -y ya mide la caja en los dos ejes- y omite el que
         no da el ancho. El plugin compartido no sirve: sacaria la cifra
         fuera de la barra, encima del segmento vecino. */
      etiquetasDentro: false,
      plugins: [ETIQUETAS_SEGMENTO],
      opciones: {
        indexAxis: 'y',
        maintainAspectRatio: false,
        plugins: {
          /* Leyenda ARRIBA -no la LEYENDA_ABAJO compartida-: aqui es lo que
             traduce color -> persona, asi que se lee ANTES de las barras.
             `boxWidth` chico y fuente de 10 para que cinco o seis nombres
             largos quepan en dos lineas sin empujar el lienzo. */
          legend: {
            position: 'top',
            labels: { boxWidth: 12, font: { size: 10 }, padding: 8 },
          },
          tooltip: {
            callbacks: {
              label: c => `${c.dataset.label}: ${FMT(c.raw)}`,
              // El total del cubo ya lo trae construirMatrizAging: aqui solo
              // se muestra, no se vuelve a sumar.
              footer: c => `Total: ${FMT(m.totalPorBucket.get(c[0]?.label) ?? 0)}`,
            },
          },
        },
        scales: {
          // El eje numerico pasa a la horizontal: se lleva EJE_Y_CERO tal cual.
          x: { stacked: true, ...EJE_Y_CERO.y },
          // Rotulos de cubo: cortos -"16-30 dias"-, van enteros y sin saltarse
          // ninguno.
          y: { stacked: true, grid: { display: false }, ticks: { autoSkip: false } },
        },
        onClick: (evt, _e, gr) => alternarFiltro('aging', etiquetaDelClic(gr, evt)),
      },
    }).render();
  }


  /* Barras HORIZONTALES por subestado, de mayor a menor. Sale del result set
     7 del procedimiento (Subestado, Tickets): las categorias y las cifras son
     las que devuelve, sin lista fija. Ese set viene agrupado SOLO por
     Subestado, asi que los filtros de arriba (c1 / grupos / lideres, que
     viajan como parametros) si lo recortan, pero el cross-filter de las
     graficas no se puede aplicar: el pie lo dice en vez de pintar una cifra
     que parezca filtrada. Tampoco tiene clic, por lo mismo.

     Subestado NULL: el corte actual no tiene, pero los cortes viejos si (sobre
     todo los del Backfill). No se inventa un rotulo para ellos: se quedan
     fuera de las barras y el pie dice cuantos son. */
  function renderBarrasSubestado() {
    const lienzo = document.getElementById('chart-subestado-bl');
    const cap = document.getElementById('cap-subestado-bl');
    const filas = datos.resumen.subestados || [];
    const tieneSubestado = x => typeof x.Subestado === 'string' && x.Subestado.trim() !== '';

    const ent = filas.filter(tieneSubestado)
      .map(x => [x.Subestado, x.Tickets ?? 0])
      .filter(e => e[1] > 0)
      .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0], 'es'));
    const sinSubestado = filas.filter(x => !tieneSubestado(x)).reduce((a, x) => a + (x.Tickets ?? 0), 0);

    const avisos = [];
    if (sinSubestado > 0) avisos.push(`${FMT(sinSubestado)} tickets de este corte no tienen subestado registrado y no se grafican.`);
    if (hayFiltro()) avisos.push('No se recorta con la seleccion en las graficas: el procedimiento lo agrupa solo por subestado.');
    cap.textContent = avisos.join(' ');

    if (!ent.length) {
      lienzo.parentElement.style.height = '';
      return renderEmptyChart('chart-subestado-bl', 'Sin tickets en backlog para este corte y filtros.');
    }

    // Una fila por subestado: el alto crece con las categorias para que
    // ningun rotulo se salte, con el .lienzo de siempre como piso.
    lienzo.parentElement.style.height = `${Math.max(260, ent.length * 34 + 30)}px`;

    /* Un solo color: es una sola serie y el largo de la barra ya dice todo;
       un color por subestado afirmaria una identidad que no tiene. */
    const etiquetas = ent.map(e => e[0]);
    const color = Paleta.escala([0])[0];
    graficos['chart-subestado-bl'] = new DashboardBarChart({
      canvas: 'chart-subestado-bl',
      etiquetas,
      datos: ent.map(e => e[1]),
      colores: etiquetas.map(() => color),
      formato: FMT,
      barra: { maxBarThickness: 26 },
      opciones: {
        indexAxis: 'y',
        maintainAspectRatio: false,
        plugins: { legend: { display: false }, tooltip: { callbacks: { label: c => `Tickets: ${FMT(c.raw)}` } } },
        scales: {
          x: { ...EJE_Y_CERO.y },
          y: { grid: { display: false }, ticks: { autoSkip: false } },
        },
      },
    }).render();
  }

  /* Plegado de "Por subestado", igual que plegarSlaLiderGrupo de dashboard.js:
     nace plegada, el estado vive solo en el DOM y recargar datos no lo toca.
     Al abrir se vuelve a pintar con los datos ya cargados -sin peticion ni
     tocar filtros-: plegada, la grafica se midio con el cuerpo oculto. */
  function plegarSubestado(abrir) {
    const boton = document.getElementById('plegar-subestado-bl');
    const cuerpo = document.getElementById('cuerpo-subestado-bl');
    if (!boton || !cuerpo) return;
    const texto = `${abrir ? 'Ocultar' : 'Mostrar'} gráfica por subestado`;
    cuerpo.hidden = !abrir;
    const card = document.getElementById('card-subestado-bl');
    if (card) card.classList.toggle('plegada', !abrir);
    boton.setAttribute('aria-expanded', String(abrir));
    boton.setAttribute('aria-label', texto);
    boton.title = texto;
    if (abrir && datos) renderBarrasSubestado();
  }

  // -------------------------------------------------- drill-down Lider -> Grupo
  function renderLideres() {
    const cont = document.getElementById('tabla-lideres-bl');
    const pr = porLiderGrupo(datos.resumen.prioridad, 'lider');
    if (!pr.length) { cont.innerHTML = '<div class="vacio">Sin datos para este corte.</div>'; return; }

    // Indices auxiliares por (lider|grupo) para las columnas que viven en
    // otros result sets.
    const mas30 = new Map(), slaFuera = new Map(), slaTotal = new Map();
    for (const x of datos.resumen.aging || []) {
      if ((x.AgingSort ?? 0) < SORT_MAS_30) continue;
      const k = `${x.Lider}|${x.Grupo}`;
      mas30.set(k, (mas30.get(k) ?? 0) + (x.Tickets ?? 0));
    }
    for (const x of datos.resumen.sla || []) {
      const k = `${x.Lider}|${x.Grupo}`;
      slaTotal.set(k, (slaTotal.get(k) ?? 0) + (x.Tickets ?? 0));
      if (x.EstadoSLA === 'Fuera SLA') slaFuera.set(k, (slaFuera.get(k) ?? 0) + (x.Tickets ?? 0));
    }

    const porLider = new Map();
    for (const x of pr) {
      if (!porLider.has(x.Lider)) porLider.set(x.Lider, []);
      porLider.get(x.Lider).push(x);
    }
    const granTotal = pr.reduce((a, x) => a + (x.Total ?? 0), 0);

    const agrega = filas => {
      const t = filas.reduce((a, x) => a + (x.Total ?? 0), 0);
      const c = filas.reduce((a, x) => a + (x.Critica ?? 0), 0);
      const al = filas.reduce((a, x) => a + (x.Alta ?? 0), 0);
      const m30 = filas.reduce((a, x) => a + (mas30.get(`${x.Lider}|${x.Grupo}`) ?? 0), 0);
      const sf = filas.reduce((a, x) => a + (slaFuera.get(`${x.Lider}|${x.Grupo}`) ?? 0), 0);
      const st = filas.reduce((a, x) => a + (slaTotal.get(`${x.Lider}|${x.Grupo}`) ?? 0), 0);
      return { t, c, al, m30, pctFuera: st > 0 ? Math.round(100 * sf / st) : null };
    };

    const celdas = (a, color) => {
      const clase = a.pctFuera === null ? '' : (a.pctFuera <= 5 ? 'bv' : a.pctFuera <= 15 ? 'ba' : 'br');
      return `<td class="num">${FMT(a.t)}</td>
        <td class="num">${PCT(a.t, granTotal)} ${miniBar(granTotal > 0 ? 100 * a.t / granTotal : 0, color)}</td>
        <td class="num">${FMT(a.c)}</td><td class="num">${FMT(a.al)}</td><td class="num">${FMT(a.m30)}</td>
        <td class="num">${a.pctFuera === null ? '—' : `<span class="badge ${clase}">${a.pctFuera}%</span>`}</td>`;
    };

    const lideres = [...porLider.entries()]
      .map(([l, f]) => [l, f, agrega(f)])
      .sort((a, b) => b[2].t - a[2].t);

    let html = '';
    lideres.forEach(([lider, filasLider, agLider], i) => {
      const color = colorLider(lider);
      const sel = filtro.lider === lider ? ' fila-sel' : '';
      html += `<tr class="n1row${sel}" data-n1="${i}">
        <td><span class="swatch" style="background:${color}"></span><span class="filtrable"
          data-dim="lider" data-valor="${escapeAttr(lider)}">${escapeHtml(lider)}</span></td>
        ${celdas(agLider, color)}</tr>`;

      filasLider.slice().sort((a, b) => (b.Total ?? 0) - (a.Total ?? 0)).forEach(g => {
        const selG = filtro.grupo === g.Grupo ? ' fila-sel' : '';
        html += `<tr class="n2row${selG}" data-p1="${i}">
          <td><span class="filtrable" data-dim="grupo" data-valor="${escapeAttr(g.Grupo)}">${escapeHtml(g.Grupo)}</span></td>
          ${celdas(agrega([g]), color)}</tr>`;
      });
    });

    cont.innerHTML = `<table><thead><tr>
        <th>Lider / Grupo</th><th class="num">Tickets</th><th class="num">% del total</th>
        <th class="num">Criticos</th><th class="num">Altos</th><th class="num">+30 dias</th>
        <th class="num">% Fuera SLA</th>
      </tr></thead><tbody>${html}</tbody></table>`;

    activarDrillDown(cont);

    document.getElementById('cap-lideres-bl').innerHTML = descripcionFiltro(granTotal);
  }

  // ---------------------------------------------- drill-down Lider -> Categoria
  /* Las filas de backlog_categorias.ashx vienen por (Lider, Grupo, C1,
     Categoria) con Critica, Alta, Mas30, FueraSLA y Total ya contados en SQL
     con las mismas expresiones que "Lider (Grupo)". El cross-filter de lider
     y grupo se aplica igual (porLiderGrupo) y despues se arma el arbol
     Lider -> C1 -> subniveles de la ruta, como el "Detalle por categoria"
     de Experiencia: cada nodo suma las filas de su subarbol. Cada ticket
     tiene UNA ruta, asi que cae en un solo camino y ningun nodo lo cuenta dos
     veces; el lider suma lo mismo que en "Lider (Grupo)". % Fuera SLA =
     FueraSLA / Total, que es lo que "Lider (Grupo)" divide. Los niveles son
     los que traen las rutas del corte: no se inventa ninguno.

     Un nodo con hijos puede tener ademas tickets registrados EN el (la ruta
     acaba ahi): salen en su propia fila "(sin subcategoría)", para que los
     hijos cuadren a la vista con el padre. Clic en una categoria con
     subniveles: sus tickets debajo de la tabla
     (backlog_categorias.ashx?modo=tickets). Las hojas son texto. */

  /* Los segmentos de la ruta que cuelgan de C1. Misma regla que
     fn_CategoriaC1 y que BacklogCategorias.Segmentos (App_Code), que filtra
     los tickets de un nodo con ella: se quita UNA '/' inicial, se parte por
     '/' y se recorta cada segmento; las '/' finales no crean niveles. Si el
     primer segmento no es el C1 de la fila (sin distinguir mayusculas), la
     fila se queda en el nivel C1, sin subniveles: no se adivina donde va. */
  function segmentosCategoria(categoria, c1) {
    if (c1 === null || c1 === undefined || String(c1).trim() === '') return { sub: [], coincide: true };
    let s = String(categoria ?? '').trim();
    if (s.startsWith('/')) s = s.slice(1);
    const partes = s.split('/').map(p => p.trim());
    while (partes.length && partes[partes.length - 1] === '') partes.pop();
    if (!partes.length || partes[0].toLowerCase() !== String(c1).trim().toLowerCase()) return { sub: [], coincide: false };
    return { sub: partes.slice(1), coincide: true };
  }

  /* Lider -> C1 -> segmentos. Cada nodo: nombre, c1, ruta (segmentos bajo
     C1), filas (las de su subarbol), directas (las que acaban en el) e
     hijos. `sinCoincidir`: tickets cuya ruta no empieza por su C1. */
  function arbolCategorias(filas) {
    const nuevo = (nombre, c1, ruta) => ({ nombre, c1, ruta, filas: [], directas: [], hijos: new Map() });
    const lideres = new Map();
    let sinCoincidir = 0;
    for (const x of filas) {
      const lider = x.Lider ?? null;
      if (!lideres.has(lider)) lideres.set(lider, nuevo(lider, null, []));
      const raiz = lideres.get(lider);
      raiz.filas.push(x);
      // Sin C1 en el corte (NULL o vacio): una sola rama "(sin categoría)".
      const c1 = (x.C1 === null || x.C1 === undefined || String(x.C1).trim() === '') ? null : x.C1;
      const kc1 = c1 === null ? '\u0000' : String(c1).trim().toLowerCase();
      if (!raiz.hijos.has(kc1)) raiz.hijos.set(kc1, nuevo(c1, c1, []));
      let n = raiz.hijos.get(kc1);
      n.filas.push(x);
      const { sub, coincide } = segmentosCategoria(x.Categoria, c1);
      if (!coincide) sinCoincidir += x.Total ?? 0;
      for (const seg of sub) {
        const k = seg.toLowerCase();
        if (!n.hijos.has(k)) n.hijos.set(k, nuevo(seg, n.c1, n.ruta.concat(seg)));
        n = n.hijos.get(k);
        n.filas.push(x);
      }
      n.directas.push(x);
    }
    return { lideres, sinCoincidir };
  }

  // Ramas abiertas (clave estable: lider + C1 + ruta): un repintado
  // -cross-filter, refresco- las deja como estaban.
  const abiertosCat = new Set();
  // Nodo cuyos tickets se ven debajo de la tabla, o null.
  let ticketsCat = null;
  let pedidoTicketsCat = 0;

  function renderLideresCategoria() {
    const cont = document.getElementById('tabla-lideres-cat-bl');
    const cap = document.getElementById('cap-lideres-cat-bl');
    if (!cont) return;
    const fuente = datos.categorias || {};
    if (fuente.error) {
      cont.innerHTML = `<div class="vacio">No se pudo leer el backlog por categoría: ${escapeHtml(fuente.error)}</div>`;
      if (cap) cap.innerHTML = '';
      cerrarTicketsCat();
      return;
    }
    const filas = porLiderGrupo(fuente.filas, 'lider');
    if (!filas.length) {
      cont.innerHTML = '<div class="vacio">Sin datos para este corte.</div>';
      if (cap) cap.innerHTML = '';
      cerrarTicketsCat();
      return;
    }
    const granTotal = filas.reduce((a, x) => a + (x.Total ?? 0), 0);
    const suma = lista => {
      const r = { t: 0, c: 0, al: 0, m30: 0, sf: 0 };
      for (const x of lista) {
        r.t += x.Total ?? 0; r.c += x.Critica ?? 0; r.al += x.Alta ?? 0;
        r.m30 += x.Mas30 ?? 0; r.sf += x.FueraSLA ?? 0;
      }
      r.pctFuera = r.t > 0 ? Math.round(100 * r.sf / r.t) : null;
      return r;
    };
    const celdas = (a, color) => {
      const clase = a.pctFuera === null ? '' : (a.pctFuera <= 5 ? 'bv' : a.pctFuera <= 15 ? 'ba' : 'br');
      return `<td class="num">${FMT(a.t)}</td>
        <td class="num">${PCT(a.t, granTotal)} ${miniBar(granTotal > 0 ? 100 * a.t / granTotal : 0, color)}</td>
        <td class="num">${FMT(a.c)}</td><td class="num">${FMT(a.al)}</td><td class="num">${FMT(a.m30)}</td>
        <td class="num">${a.pctFuera === null ? '—' : `<span class="badge ${clase}">${a.pctFuera}%</span>`}</td>`;
    };
    const ordenar = nodos => [...nodos].map(n => [n, suma(n.filas)])
      .sort((a, b) => b[1].t - a[1].t || String(a[0].nombre ?? '').localeCompare(String(b[0].nombre ?? '')));

    const { lideres, sinCoincidir } = arbolCategorias(filas);
    // id de fila -> { clave, nodo de tickets }. El id solo vive en este
    // pintado; la clave es la que sobrevive al siguiente.
    const filasInfo = {};
    let n = 0;
    const clave = (lider, nodo, exacto) =>
      JSON.stringify([lider, nodo ? (nodo.c1 === null ? null : String(nodo.c1).trim().toLowerCase()) : '',
        ...(nodo ? nodo.ruta.map(s => s.toLowerCase()) : []), exacto ? '=' : '']);

    // Hijos de `padre` (un nodo), cada uno con su subarbol. `visible`: su
    // padre se ve y esta abierto. `ancestros`: ids de lider hacia abajo.
    const pintarHijos = (padre, lider, color, prof, ancestros, visible) => {
      let h = '';
      const idPadre = ancestros[ancestros.length - 1];
      const fila = (nodo, ag, nombre, exacto, tieneHijos) => {
        const id = 'k' + (++n);
        const k = clave(lider, nodo, exacto);
        filasInfo[id] = { clave: k, lider, c1: nodo.c1, ruta: nodo.ruta, exacto, total: ag.t, nombre: nodo.nombre };
        const abierto = tieneHijos && visible && abiertosCat.has(k);
        const sel = ticketsCat && ticketsCat.clave === k ? ' fila-sel' : '';
        const clases = `n2row cat-nodo${tieneHijos ? ' n2exp' : ''}${abierto ? ' open' : ''}${visible ? ' show' : ''}${sel} `
          + ancestros.map(a => 'a-' + a).join(' ');
        // Solo un nodo con hijos abre sus tickets (que incluyen los de sus
        // hojas); la hoja es texto: no despliega ni lleva a nada.
        const etiqueta = tieneHijos
          ? `<span class="filtrable ver-tickets" title="Ver los tickets">${nombre}</span>` : nombre;
        h += `<tr class="${clases}" data-id="${id}" data-p="${idPadre}">
          <td style="padding-left:${24 + 16 * (prof - 1) + (tieneHijos ? 0 : 12)}px">${etiqueta}</td>${celdas(ag, color)}</tr>`;
        return { id, abierto };
      };
      for (const [hijo, ag] of ordenar(padre.hijos.values())) {
        const tieneHijos = hijo.hijos.size > 0;
        // Sin C1 en el corte: se dice, no se inventa una categoria.
        const nombre = hijo.nombre === null ? '<span class="suave">(sin categoría)</span>'
          : hijo.nombre === '' ? '<span class="suave">(sin nombre)</span>' : escapeHtml(hijo.nombre);
        const { id, abierto } = fila(hijo, ag, nombre, false, tieneHijos);
        if (!tieneHijos) continue;
        const sub = ancestros.concat(id);
        h += pintarHijos(hijo, lider, color, prof + 1, sub, abierto);
        // Los registrados en la categoria misma, para que los hijos cuadren
        // con el padre a la vista.
        if (hijo.directas.length) h += filaDirecta(hijo, suma(hijo.directas), lider, color, prof + 1, sub, abierto);
      }
      return h;
    };
    // La fila "(sin subcategoría)": un hijo mas del nodo, sin hijos propios.
    const filaDirecta = (hijo, agD, lider, color, prof, sub, visible) => {
      const id = 'k' + (++n);
      const k = clave(lider, hijo, true);
      filasInfo[id] = { clave: k, lider, c1: hijo.c1, ruta: hijo.ruta, exacto: true, total: agD.t, nombre: hijo.nombre };
      const sel = ticketsCat && ticketsCat.clave === k ? ' fila-sel' : '';
      return `<tr class="n2row cat-nodo cat-directo${visible ? ' show' : ''}${sel} ${sub.map(a => 'a-' + a).join(' ')}"
          data-id="${id}" data-p="${sub[sub.length - 1]}">
        <td style="padding-left:${24 + 16 * (prof - 1) + 12}px"
          title="Tickets registrados en la categoría, sin subcategoría">(sin subcategoría)</td>${celdas(agD, color)}</tr>`;
    };

    let html = '';
    for (const [raiz, agLider] of ordenar(lideres.values())) {
      const lider = raiz.nombre;
      const color = colorLider(lider);
      const id = 'k' + (++n);
      const k = clave(lider, null, false);
      filasInfo[id] = { clave: k };
      const abierto = abiertosCat.has(k);
      const sel = filtro.lider === lider ? ' fila-sel' : '';
      html += `<tr class="n1row${sel}${abierto ? ' open' : ''}" data-id="${id}">
        <td><span class="swatch" style="background:${color}"></span><span class="filtrable"
          data-dim="lider" data-valor="${escapeAttr(lider)}">${escapeHtml(lider)}</span></td>
        ${celdas(agLider, color)}</tr>`;
      html += pintarHijos(raiz, lider, color, 1, [id], abierto);
    }

    cont.innerHTML = `<table><thead><tr>
        <th>Líder / Categoría</th><th class="num">Tickets</th><th class="num">% del total</th>
        <th class="num">Criticos</th><th class="num">Altos</th><th class="num">+30 dias</th>
        <th class="num">% Fuera SLA</th>
      </tr></thead><tbody>${html}</tbody></table>`;

    activarArbolCategoria(cont, filasInfo);
    if (cap) {
      cap.innerHTML = descripcionFiltro(granTotal) + (sinCoincidir > 0
        ? ` <span class="suave">· ${FMT(sinCoincidir)} ticket(s) con una ruta de categoría que no empieza por su C1 se cuentan solo en el nivel C1.</span>`
        : '');
    }

    // Los tickets abiertos siguen al nodo: si sigue en la tabla se vuelven a
    // pedir con los filtros de ahora (corte, grupo); si ya no esta, se cierran.
    if (ticketsCat) {
      const info = Object.values(filasInfo).find(f => f.clave === ticketsCat.clave);
      if (!info) cerrarTicketsCat();
      else if (ticketsCat.datos !== datos.categorias || ticketsCat.grupo !== filtro.grupo) abrirTicketsCat(info);
    }
  }

  /* Abrir una rama muestra solo sus hijos directos (data-p); cerrarla oculta
     y cierra todo su subarbol (cada fila lleva a-<id> de todos sus
     ancestros), como bindArbolToggle en Experiencia. El nombre del lider
     filtra el tablero; el de una categoria abre sus tickets. */
  function activarArbolCategoria(cont, filasInfo) {
    cont.querySelectorAll('tr[data-id]').forEach(fila => {
      if (!fila.classList.contains('n1row') && !fila.classList.contains('n2exp')) return;
      fila.addEventListener('click', e => {
        if (e.target.closest && e.target.closest('.filtrable')) return;
        const id = fila.dataset.id;
        const abrir = !fila.classList.contains('open');
        fila.classList.toggle('open', abrir);
        if (abrir) {
          abiertosCat.add(filasInfo[id].clave);
          cont.querySelectorAll(`tr[data-p="${id}"]`).forEach(h => h.classList.add('show'));
        } else {
          abiertosCat.delete(filasInfo[id].clave);
          cont.querySelectorAll(`tr.a-${id}`).forEach(h => {
            h.classList.remove('show'); h.classList.remove('open');
            const info = filasInfo[h.dataset.id];
            if (info) abiertosCat.delete(info.clave);
          });
        }
      });
    });
    cont.querySelectorAll('.filtrable').forEach(el => {
      el.addEventListener('click', e => {
        e.stopPropagation();
        if (el.dataset.dim) { alternarFiltro(el.dataset.dim, el.dataset.valor); return; }
        const fila = el.closest('tr[data-id]');
        const info = fila && filasInfo[fila.dataset.id];
        if (!info) return;
        if (ticketsCat && ticketsCat.clave === info.clave) { cerrarTicketsCat(); renderLideresCategoria(); return; }
        abrirTicketsCat(info);
        renderLideresCategoria();
      });
    });
  }

  function cerrarTicketsCat() {
    ticketsCat = null;
    pedidoTicketsCat++;
    const panel = document.getElementById('tickets-cat-bl');
    if (panel) { panel.hidden = true; panel.innerHTML = ''; }
  }

  // Pide y pinta los tickets del nodo `info` con los filtros de arriba, el
  // lider de la rama y el grupo del cross-filter: los mismos que cuenta su fila.
  async function abrirTicketsCat(info) {
    const sel = { ...info, grupo: filtro.grupo, datos: datos.categorias };
    ticketsCat = sel;
    const pedido = ++pedidoTicketsCat;
    const panel = document.getElementById('tickets-cat-bl');
    if (!panel) return;

    const p = paramsFiltros();
    p.set('modo', 'tickets');
    if (sel.lider === null || sel.lider === undefined) p.set('nodo_sin_lider', '1'); else p.set('nodo_lider', sel.lider);
    if (sel.c1 === null || sel.c1 === undefined) p.set('nodo_sin_c1', '1'); else p.set('nodo_c1', sel.c1);
    if (sel.ruta.length) p.set('nodo_ruta', JSON.stringify(sel.ruta));
    if (sel.exacto) p.set('nodo_exacto', '1');
    if (sel.grupo !== null) p.set('nodo_grupo', sel.grupo);

    const camino = [sel.c1 === null || sel.c1 === undefined ? '(sin categoría)' : sel.c1, ...sel.ruta]
      .map(s => escapeHtml(s === '' ? '(sin nombre)' : s)).join(' › ')
      + (sel.exacto ? ' <span class="suave">(sin subcategoría)</span>' : '');
    const cabecera = extra => `<div class="tickets-cat-cab">
        <div><b>Tickets</b> · ${escapeHtml(sel.lider)} · ${camino}${sel.grupo !== null ? ` · grupo ${escapeHtml(sel.grupo)}` : ''}
          ${extra ? `<div class="suave">${extra}</div>` : ''}</div>
        <button type="button" class="cerrar-tickets-cat">Cerrar</button></div>`;
    const pintar = (extra, cuerpo) => {
      panel.hidden = false;
      panel.innerHTML = cabecera(extra) + cuerpo;
      const b = panel.querySelector('.cerrar-tickets-cat');
      if (b) b.addEventListener('click', () => { cerrarTicketsCat(); renderLideresCategoria(); });
    };
    pintar('', '<div class="vacio">Cargando tickets…</div>');

    let r;
    try {
      r = await obtenerJSON(`backlog_categorias.ashx?${p.toString()}`);
    } catch (err) {
      if (pedido !== pedidoTicketsCat) return;
      pintar('', `<div class="vacio">No se pudieron leer los tickets: ${escapeHtml(String(err && err.message || err))}</div>`);
      return;
    }
    if (pedido !== pedidoTicketsCat) return;
    const lista = (r && r.tickets) || [];
    const total = (r && r.total) ?? lista.length;
    let extra = `${FMT(lista.length)} de ${FMT(total)}, del mas viejo al mas nuevo por fecha de registro`;
    // La fila y la lista salen del mismo corte y filtros: si no cuadran es
    // que el corte cambio entre las dos lecturas.
    if (total !== sel.total) extra += ` · la fila dice ${FMT(sel.total)}: el corte cambió, actualice el tablero`;
    if (!lista.length) { pintar(extra, '<div class="vacio">Sin tickets.</div>'); return; }
    const filasT = lista.map(t => `<tr>
        <td class="con-hint" title="${escapeAttr(tooltipDescripcion(t.Descripcion))}">${celdaCodigo(t)}</td>
        <td class="num"><b>${FMT(t.DiasBacklog)}</b></td>
        <td class="fecha-cell">${String(t.FechaRegistro ?? '').slice(0, 10)}</td>
        <td>${escapeHtml(t.Prioridad)}</td>
        <td>${escapeHtml(t.Grupo)}</td>
        <td>${escapeHtml(t.EstadoSLA)}</td>
        <td>${escapeHtml(t.TecnicoSegundaLinea)}</td>
        <td>${escapeHtml(t.Subestado)}</td>
        <td title="${escapeAttr(t.Categoria)}">${escapeHtml(t.Categoria)}</td>
        <td>${escapeHtml(String(t.Titulo ?? '').slice(0, 70))}</td>
      </tr>`).join('');
    pintar(extra, `<div class="scroll-x"><table><thead><tr><th>Ticket</th><th class="num">Dias</th><th>Registro</th>
        <th>Prioridad</th><th>Grupo</th><th>Estado SLA</th><th>Tecnico</th><th>Subestado</th><th>Categoría</th><th>Titulo</th>
      </tr></thead><tbody>${filasT}</tbody></table></div>`);
    panel.querySelectorAll('table').forEach(hacerOrdenable);
  }

  /* Comportamiento de una tabla drill-down ya pintada: clic en una fila .n1row
     despliega o pliega sus .n2row (data-p1 = su data-n1); clic en un
     .filtrable filtra todo el tablero por su data-dim / data-valor. Lo
     comparten "Líder (Grupo)" y "Resumen por antiguedad" ("Líder (Categoría)"
     tiene varios niveles: activarArbolCategoria).

     Con `soloFlecha` la fila NO escucha clics: despliegan o pliegan su boton
     .flecha-dd y sus cifras marcadas .dd-cifra -un blanco mas grande para la
     MISMA accion que la flecha, nunca un filtro-, y solo el .filtrable
     filtra. El fondo de la fila no hace nada. Es el modo de "Resumen por
     antiguedad". */
  function activarDrillDown(cont, { soloFlecha = false } = {}) {
    cont.querySelectorAll('.n1row').forEach(fila => {
      const alternar = () => {
        const abierto = fila.classList.toggle('open');
        cont.querySelectorAll(`.n2row[data-p1="${fila.dataset.n1}"]`)
          .forEach(h => h.classList.toggle('show', abierto));
        return abierto;
      };
      if (soloFlecha) {
        const flecha = fila.querySelector('.flecha-dd');
        const desplegar = e => {
          e.stopPropagation();
          const abierto = alternar();
          if (flecha) flecha.setAttribute('aria-expanded', String(abierto));
        };
        if (flecha) flecha.addEventListener('click', desplegar);
        fila.querySelectorAll('.dd-cifra').forEach(c => c.addEventListener('click', desplegar));
        return;
      }
      fila.addEventListener('click', e => {
        if (e.target.classList.contains('filtrable')) return;
        alternar();
      });
    });
    cont.querySelectorAll('.filtrable').forEach(el => {
      el.addEventListener('click', e => { e.stopPropagation(); alternarFiltro(el.dataset.dim, el.dataset.valor); });
    });
  }

  // ------------------------------------------------ matriz de antiguedad x lider
  // Mismo calculo que hace el correo en PowerShell: agrupa el result set de
  // antiguedad en una matriz bucket x lider, con los N lideres mas grandes y
  // el resto en 'Otros'.
  function construirMatrizAging(filas, topLideres = 8) {
    if (!filas.length) return null;

    const ordenBucket = new Map();
    const totalCrudo = new Map();
    for (const f of filas) {
      if (!ordenBucket.has(f.Aging)) ordenBucket.set(f.Aging, f.AgingSort);
      totalCrudo.set(f.Lider, (totalCrudo.get(f.Lider) ?? 0) + f.Tickets);
    }
    /* Los buckets van en orden real de antiguedad, no alfabetico. El criterio
       ES el AgingSort del SP, pero NO se usa a secas: el procedimiento numera
       mal el cubo mas nuevo -"menos de un dia" sale detras de un rango de
       dias que deberia ir despues-, y el orden equivocado se veia igual en la
       grafica que en la matriz de aqui abajo, porque las dos salen de esta
       funcion.

       El arreglo de fondo es el AgingSort del SP; mientras tanto manda el
       ROTULO, pasado a dias con su unidad: 07_correo_backlog.sql escribe
       "1-7 dias", "+16 dias", "+1 mes", "+2 meses"... "+1 año". Tomar solo el
       primer numero dejaba "+1 mes" y "+1 año" en 1, empatados con
       "Menos de 1 día" -que TAMBIEN trae un 1-, y el empate lo decidia el
       AgingSort malo. "Menos de..." va siempre primero (-1), sin empates.
       "Sin fecha" no es un escalon de la escalera -no se sabe si es viejo- y
       se va al final, el mismo criterio que ya sigue colorAging() al sacarlo
       de la rampa ordinal. Empates restantes: decide el AgingSort. */
    function rangoDelRotulo(etiqueta) {
      const texto = String(etiqueta);
      if (/menos\s+de/i.test(texto)) return -1;
      if (/sin\s+(fecha|dato)/i.test(texto)) return Number.MAX_SAFE_INTEGER;
      const n = texto.match(/\d+/);
      if (!n) return 0;
      const unidad = /a[nñ]o/i.test(texto) ? 365 : (/mes/i.test(texto) ? 30 : 1);
      return parseInt(n[0], 10) * unidad;
    }
    const buckets = [...ordenBucket.entries()]
      .sort((a, b) => (rangoDelRotulo(a[0]) - rangoDelRotulo(b[0])) || (a[1] - b[1]))
      .map(e => e[0]);
    const top = new Set([...totalCrudo.entries()].sort((a, b) => b[1] - a[1]).slice(0, topLideres).map(e => e[0]));

    const valores = new Map();
    const usados = [];
    for (const f of filas) {
      const l = top.has(f.Lider) ? f.Lider : 'Otros';
      if (!usados.includes(l)) usados.push(l);
      const clave = `${f.Aging}|${l}`;
      valores.set(clave, (valores.get(clave) ?? 0) + f.Tickets);
    }

    const totalPorLider = new Map(usados.map(l =>
      [l, buckets.reduce((acc, b) => acc + (valores.get(`${b}|${l}`) ?? 0), 0)]));
    /* El orden de los lideres ES el de la leyenda de la apilada y el de las
       columnas de la matriz: va por el canonico compartido -A->Z con `Sin
       Torre` al final- y no por volumen, para que no cambie de un corte a
       otro. Quien entra al top lo sigue decidiendo el volumen (`top`); esto
       solo ordena a los que ya entraron. 'Otros' no es un lider: cierra. */
    const lideres = Paleta.ordenarLideres(usados.filter(l => l !== 'Otros'));
    if (usados.includes('Otros')) lideres.push('Otros');

    const totalPorBucket = new Map(buckets.map(b =>
      [b, lideres.reduce((acc, l) => acc + (valores.get(`${b}|${l}`) ?? 0), 0)]));

    return { buckets, lideres, valores, totalPorLider, totalPorBucket };
  }

  /* Grupos detras de cada cubo de antiguedad: cubo -> [{ Lider, Grupo,
     Tickets }], de mas a menos tickets (empate: grupo A->Z). Sale de las
     MISMAS filas que la matriz (Aging x Lider x Grupo del SP), asi que la
     suma de los grupos de un cubo es su total y un ticket esta en un solo
     cubo: el cubo lo pone el SP, aqui no se recalcula ninguna fecha. */
  function gruposPorAging(filas) {
    const porCubo = new Map();
    for (const f of filas) {
      if (!porCubo.has(f.Aging)) porCubo.set(f.Aging, new Map());
      const grupos = porCubo.get(f.Aging);
      const k = `${f.Lider}|${f.Grupo}`;
      if (!grupos.has(k)) grupos.set(k, { Lider: f.Lider, Grupo: f.Grupo, Tickets: 0 });
      grupos.get(k).Tickets += f.Tickets ?? 0;
    }
    const salida = new Map();
    for (const [cubo, grupos] of porCubo) {
      salida.set(cubo, [...grupos.values()].filter(g => g.Tickets > 0).sort((a, b) =>
        (b.Tickets - a.Tickets) || String(a.Grupo ?? '').localeCompare(String(b.Grupo ?? ''))));
    }
    return salida;
  }

  /* Matriz antiguedad x lider con drill-down al estilo de "Lideres": cada
     cubo es una fila .n1row que se despliega en los grupos que tienen
     tickets en ese cubo, con su cifra bajo la columna de su lider (o de
     'Otros' si el lider no entro en el top de la matriz). La flecha y las
     cifras del cubo (.dd-cifra, tambien el Total) despliegan; solo el nombre
     del cubo o del grupo filtra el tablero, igual que la grafica de
     antiguedad y que la tabla de lideres. Una celda vacia es fondo. */
  function renderTablaAging() {
    const cont = document.getElementById('tabla-aging-bl');
    const filasAging = agingFiltrado();
    const m = construirMatrizAging(filasAging);
    if (!m) { cont.innerHTML = '<div class="vacio">Sin datos para este filtro.</div>'; return; }

    const grupos = gruposPorAging(filasAging);
    const columnaDe = l => (l !== 'Otros' && m.lideres.includes(l)) ? l : 'Otros';

    const granTotal = m.lideres.reduce((a, l) => a + m.totalPorLider.get(l), 0);
    const th = m.lideres.map(l =>
      `<th class="num" style="color:${colorLider(l)}"><span class="swatch" style="background:${colorLider(l)}"></span>${escapeHtml(l)}</th>`).join('');
    const filas = m.buckets.map((b, i) => {
      const celdas = m.lideres.map(l => {
        const v = m.valores.get(`${b}|${l}`) ?? 0;
        return v ? `<td class="num dd-cifra">${FMT(v)}</td>` : '<td class="num"></td>';
      }).join('');
      const sel = filtro.aging === b ? ' fila-sel' : '';
      let html = `<tr class="n1row dd-flecha${sel}" data-n1="${i}"><td><button type="button" class="flecha-dd"
          aria-expanded="false" aria-label="Desplegar grupos de ${escapeAttr(b)}"></button><b><span class="filtrable"
          data-dim="aging" data-valor="${escapeAttr(b)}">${escapeHtml(b)}</span></b></td>${celdas}<td class="num dd-cifra"><b>${FMT(m.totalPorBucket.get(b))}</b></td></tr>`;
      for (const g of grupos.get(b) || []) {
        const col = columnaDe(g.Lider);
        const celdasG = m.lideres.map(l => `<td class="num">${l === col ? FMT(g.Tickets) : ''}</td>`).join('');
        const selG = filtro.grupo === g.Grupo ? ' fila-sel' : '';
        html += `<tr class="n2row${selG}" data-p1="${i}"><td><span class="swatch" style="background:${colorLider(g.Lider)}"
            title="${escapeAttr(g.Lider)}"></span><span class="filtrable" data-dim="grupo"
            data-valor="${escapeAttr(g.Grupo)}">${escapeHtml(g.Grupo)}</span></td>${celdasG}<td class="num">${FMT(g.Tickets)}</td></tr>`;
      }
      return html;
    }).join('');
    const totales = m.lideres.map(l => {
      const v = m.totalPorLider.get(l);
      const pct = granTotal > 0 ? 100 * v / granTotal : 0;
      return `<td class="num"><b>${FMT(v)}</b><br>${miniBar(pct, colorLider(l))}</td>`;
    }).join('');

    // Esta tabla lleva fila de totales al final, por eso no se le aplica
    // hacerOrdenable(): reordenar dejaria el total en medio.
    cont.innerHTML = `<table><thead><tr><th>Antiguedad / Grupo</th>${th}<th class="num">Total</th></tr></thead>`
      + `<tbody>${filas}<tr><td><b>Total</b></td>${totales}<td class="num"><b>${FMT(granTotal)}</b></td></tr></tbody></table>`;
    activarDrillDown(cont, { soloFlecha: true });
    document.getElementById('cap-aging-bl').innerHTML = descripcionFiltro(granTotal);
  }

  // ==================================================== Tickets mas antiguos
  // Las descripciones vienen de Proactivanet con HTML pegado desde Outlook y a
  // veces con caracteres de control de Windows-1252. En un atributo title= las
  // etiquetas se verian literales, asi que se limpian antes de mostrarlas.
  const LARGO_TOOLTIP = 300;

  function limpiarDescripcion(texto) {
    if (!texto) return '';
    return String(texto)
      .replace(/<(br|\/p|\/div|\/tr)\s*\/?>/gi, ' ')
      .replace(/<[^>]*>/g, ' ')
      .replace(/&nbsp;/g, ' ').replace(/&quot;/g, '"').replace(/&#39;/g, "'")
      .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&')
      .replace(/[\x00-\x1F\x7F-\x9F]/g, ' ')
      .replace(/\s+/g, ' ')
      .trim();
  }

  // Formulario de edicion de la incidencia en Proactivanet. Pide el Id interno
  // (GUID), no el codigo: ese Id lo resuelve sincronizar_ids.py contra el API y
  // lo guarda en dbo.TicketProactivanetId. Si el ticket todavia no esta en ese
  // mapeo, el endpoint manda IdProactivanet = null y el codigo se pinta como
  // texto plano, sin enlace roto.
  const URL_TICKET_PROACTIVANET =
    'https://soriana.proactivanet.com/proactivanet/servicedesk/incidents/formIncidents/formIncidents.paw?id=';

  function celdaCodigo(t) {
    const codigo = escapeHtml(t.CodigoTicket);
    if (!t.IdProactivanet) return codigo;
    const href = URL_TICKET_PROACTIVANET + encodeURIComponent(t.IdProactivanet);
    // Sin title= propio a proposito: si el enlace trajera el suyo taparia el de
    // la celda, que es el que muestra la descripcion del ticket.
    return `<a class="enlace-ticket" href="${href}" target="_blank" rel="noopener">${codigo}</a>`;
  }

  function tooltipDescripcion(texto) {
    const limpio = limpiarDescripcion(texto);
    if (!limpio) return 'Este ticket no tiene descripcion.';
    return limpio.length > LARGO_TOOLTIP ? limpio.slice(0, LARGO_TOOLTIP) + '...' : limpio;
  }

  /* La seccion lista los tickets mas viejos DE CADA LIDER, en una tarjeta por
     lider, del mas viejo al mas nuevo. Cada tarjeta abre con
     ANTIGUOS_INICIAL filas y su boton "Ver 25 mas" suma ANTIGUOS_PASO, solo a
     ESA tarjeta, hasta TOPE_ANTIGUOS: 10 -> 35 -> 60 -> 85 -> 100. El tope es
     POR LIDER, nunca global: un lider con mucho backlog viejo ya no se lleva
     la seccion entera. No hay edad minima: si un lider tiene menos, salen los
     que tenga.

     La eleccion viene preparada del servidor: backlog_antiguos.ashx manda la
     union de los TOPE_ANTIGUOS mas viejos de cada lider y de cada prioridad
     -no el corte entero-. "Ver 25 mas" solo destapa filas que ya llegaron:
     no vuelve a pedir nada. TOPE_ANTIGUOS es el mismo numero que Tope del
     handler. */
  const TOPE_ANTIGUOS = 100;
  const ANTIGUOS_INICIAL = 10;
  const ANTIGUOS_PASO = 25;

  // Filas visibles de cada lider (nombre -> n). Se vacia con cada carga de
  // datos; un lider que no esta aqui va en ANTIGUOS_INICIAL.
  const visiblesAntiguos = new Map();
  // Lideres en el orden en que se pintaron sus tarjetas: el data-i del boton
  // es el indice aqui, asi el nombre no pasa por un atributo.
  let lideresAntiguos = [];

  /* De mas viejo a mas nuevo por fecha de registro. Se ordena por
     FechaRegistro y no por DiasBacklog porque la fecha es el dato de origen
     -DiasBacklog es un derivado del corte- y porque puede venir en null: esos
     se van al final, nunca por delante de un ticket con fecha. El formato que
     manda el servidor es 'YYYY-MM-DDTHH:mm:ss', asi que comparar las cadenas
     ya ordena cronologicamente. Los empates los rompe el codigo del ticket,
     el mismo criterio del handler: el orden no baila entre dos cargas. */
  function masViejoPrimero(a, b) {
    const fa = a.FechaRegistro || '', fb = b.FechaRegistro || '';
    if (fa !== fb) {
      if (!fa) return 1;
      if (!fb) return -1;
      return fa < fb ? -1 : 1;
    }
    const ca = String(a.CodigoTicket ?? ''), cb = String(b.CodigoTicket ?? '');
    return ca < cb ? -1 : (ca > cb ? 1 : 0);
  }

  /* Los tickets que pasan el cross-filter, del mas viejo al mas nuevo,
     cortados en `tope`. Estos tickets traen Lider, Grupo y Prioridad, asi que
     respetan esos tres filtros. */
  function antiguosVisibles(tickets, tope) {
    return (tickets ?? []).filter(t =>
      (filtro.lider === null || t.Lider === filtro.lider) &&
      (filtro.grupo === null || t.Grupo === filtro.grupo) &&
      (filtro.prioridad === null || t.Prioridad === filtro.prioridad))
      .sort(masViejoPrimero)
      .slice(0, tope);
  }

  /* [[lider, tickets]]: los `tope` mas viejos de cada lider que pasan el
     cross-filter, ya ordenados. Los lideres van en el orden canonico -A->Z
     con `Sin Torre` al final, el de las leyendas (assets/js/paleta.js)-, no
     en el que llegaron las filas: las tarjetas salen igual entre dos cargas.
     Lo que la tabla compartida no reconozca se va al final en el orden en
     que llego (`sort` es estable y todos empatan en Infinity). */
  function antiguosPorLider(tickets, tope) {
    const porLider = new Map();
    for (const t of antiguosVisibles(tickets, Infinity)) {
      if (!porLider.has(t.Lider)) porLider.set(t.Lider, []);
      const lista = porLider.get(t.Lider);
      if (lista.length < tope) lista.push(t);
    }
    const rango = new Map(Paleta.ordenarLideres([...porLider.keys()]).map((n, i) => [n, i]));
    return [...porLider.keys()]
      .sort((a, b) => (rango.get(a) ?? Infinity) - (rango.get(b) ?? Infinity))
      .map(l => [l, porLider.get(l)]);
  }

  // Cuantas filas ensena ahora la tarjeta de `lider`, y cuantas tras un clic
  // en "Ver 25 mas". Nunca pasa de TOPE_ANTIGUOS.
  function visiblesDe(lider) {
    return Math.min(visiblesAntiguos.get(lider) ?? ANTIGUOS_INICIAL, TOPE_ANTIGUOS);
  }
  function verMasAntiguos(lider) {
    visiblesAntiguos.set(lider, Math.min(visiblesDe(lider) + ANTIGUOS_PASO, TOPE_ANTIGUOS));
  }

  function renderAntiguos() {
    const cont = document.getElementById('tabla-antiguos-bl');
    const cap = document.getElementById('cap-antiguos-bl');
    const d = datos.antiguos || {};

    const grupos = antiguosPorLider(d.tickets, TOPE_ANTIGUOS);
    lideresAntiguos = grupos.map(g => g[0]);
    if (!grupos.length) {
      cap.innerHTML = descripcionFiltro(0);
      cont.innerHTML = `<div class="vacio">No hay tickets en backlog para este corte y filtros.</div>`;
      return;
    }

    // `total` es del corte ENTERO, antes del recorte del handler; si un
    // endpoint viejo no lo manda, se cae a lo que haya llegado.
    const enBacklog = d.total ?? (d.tickets ?? []).length;
    cap.innerHTML = `Los tickets mas antiguos de cada lider `
      + `<span class="suave">(${FMT(ANTIGUOS_INICIAL)} al abrir, hasta ${FMT(TOPE_ANTIGUOS)} por lider; `
      + `de los ${FMT(enBacklog)} en backlog de este corte`
      + `${hayFiltro() ? ', con los filtros activos' : ''}) · `
      + `del mas viejo al mas nuevo por fecha de registro</span>`;

    cont.innerHTML = grupos.map(([lider, lista], i) => {
      const n = Math.min(visiblesDe(lider), lista.length);
      const resto = lista.length - n;
      const filas = lista.slice(0, n).map(t => `<tr>
          <td class="con-hint" title="${escapeAttr(tooltipDescripcion(t.Descripcion))}">${celdaCodigo(t)}</td>
          <td class="num"><b>${FMT(t.DiasBacklog)}</b></td>
          <td class="fecha-cell">${String(t.FechaRegistro ?? '').slice(0, 10)}</td>
          <td>${escapeHtml(t.Prioridad)}</td>
          <td>${escapeHtml(t.Grupo)}</td>
          <td>${escapeHtml(t.TecnicoSegundaLinea)}</td>
          <td>${escapeHtml(t.Subestado)}</td>
          <td>${escapeHtml(String(t.Titulo ?? '').slice(0, 70))}</td>
        </tr>`).join('');
      const boton = resto > 0
        ? `<button type="button" class="ver-mas-antiguos" data-i="${i}">Ver ${FMT(Math.min(ANTIGUOS_PASO, resto))} m&aacute;s</button>`
        : '';
      return `<div class="antiguos-lider">
          <div class="grupo-lider" style="color:${colorLider(lider)}">
            <span class="swatch" style="background:${colorLider(lider)}"></span>${escapeHtml(lider)}
            <span class="conteo">${FMT(n)} de ${FMT(lista.length)}</span></div>
          <div class="scroll-x"><table><thead><tr><th>Ticket</th><th class="num">Dias</th><th>Registro</th>
            <th>Prioridad</th><th>Grupo</th><th>Tecnico</th><th>Subestado</th><th>Titulo</th></tr></thead>
          <tbody>${filas}</tbody></table></div>
          <div class="pie-antiguos"><span class="suave">${FMT(n)} tickets</span>${boton}</div>
        </div>`;
    }).join('');

    cont.querySelectorAll('table').forEach(hacerOrdenable);
    // "Ver 25 mas" solo cambia el contador de ESE lider y repinta esta
    // seccion con lo que ya hay en memoria: ni handler, ni renderTodo().
    cont.querySelectorAll('.ver-mas-antiguos').forEach(b => {
      b.addEventListener('click', () => {
        const lider = lideresAntiguos[Number(b.dataset.i)];
        if (lider === undefined) return;
        verMasAntiguos(lider);
        renderAntiguos();
      });
    });
  }

  // ------------------------------------------------- pestaña Reasignaciones
  // [campo, encabezado, es numero]
  const COLUMNAS_REASIG = [
    ['CodigoTicket', 'Ticket', false], ['Prioridad', 'Prioridad', false], ['EstadoSLA', 'SLA', false],
    ['GrupoActual', 'Grupo actual', false], ['DiasBacklog', 'Días en backlog', true],
    ['CambiosGrupo', 'Reasignaciones', true], ['Regresos', 'Retornos', true]];
  const REASIG_POR_PAGINA = 25;
  const GRAVEDAD = { critica: 4, alta: 3, media: 2, baja: 1 };
  // orden null = el del procedimiento: mas cambios, mas regresos, mas dias.
  const vistaReasig = { orden: null, pagina: 1, filtro: '' };

  const sinAcentos = v => String(v ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim().toLowerCase();

  // Se ordenan TODAS las filas, no la pagina a la vista. Prioridad va por
  // gravedad; el alfabeto pondria Critica entre Baja y Media.
  function ordenarReasig(filas, orden) {
    if (!orden) return filas;
    const numerica = COLUMNAS_REASIG.find(c => c[0] === orden.campo)[2];
    const valor = t => orden.campo === 'Prioridad' ? (GRAVEDAD[sinAcentos(t.Prioridad)] ?? 0)
      : numerica ? (t[orden.campo] ?? -1) : String(t[orden.campo] ?? '');
    return filas.slice().sort((a, b) => {
      const x = valor(a), y = valor(b);
      return orden.sentido * (typeof x === 'string' ? x.localeCompare(y, 'es') : x - y);
    });
  }

  // Primer clic: numeros y prioridad de mayor a menor, texto A-Z; el segundo
  // invierte y el tercero vuelve al orden del procedimiento.
  function siguienteOrdenReasig(orden, campo) {
    const primero = campo === 'Prioridad' || COLUMNAS_REASIG.find(c => c[0] === campo)[2] ? -1 : 1;
    if (!orden || orden.campo !== campo) return { campo, sentido: primero };
    return orden.sentido === primero ? { campo, sentido: -primero } : null;
  }

  function pillSla(v) {
    const clase = v === 'Fuera SLA' ? 'vencido' : /^Dentro SLA/.test(v ?? '') ? 'dentro' : 'neutro';
    return `<span class="pill ${clase}">${escapeHtml(v ?? '—')}</span>`;
  }

  function renderReasignaciones() {
    const cont = document.getElementById('tabla-reasignaciones-bl');
    const cap = document.getElementById('cap-reasignaciones-bl');
    const d = datos.escalamiento;
    const vacio = txt => { cap.innerHTML = ''; cont.innerHTML = `<div class="vacio">${escapeHtml(txt)}</div>`; };
    if (!d) return vacio('Cargando reasignaciones…');
    if (d.otroCorte) return vacio('Las reasignaciones solo existen para el backlog actual. Elige la fecha de corte más reciente para verlas.');
    if (d.error) return vacio('No se pudieron leer las reasignaciones: ' + d.error);

    const clave = JSON.stringify([filtro.lider, filtro.grupo, filtro.prioridad]);
    if (clave !== vistaReasig.filtro) { vistaReasig.filtro = clave; vistaReasig.pagina = 1; }
    const filas = ordenarReasig(filasEscalamiento().filter(t =>
      filtro.prioridad === null || sinAcentos(t.Prioridad) === sinAcentos(filtro.prioridad)), vistaReasig.orden);
    if (!filas.length) return vacio('No hay tickets reasignados con estos filtros.');

    const paginas = Math.ceil(filas.length / REASIG_POR_PAGINA);
    vistaReasig.pagina = Math.min(Math.max(1, vistaReasig.pagina), paginas);
    const ini = (vistaReasig.pagina - 1) * REASIG_POR_PAGINA;
    const visibles = filas.slice(ini, ini + REASIG_POR_PAGINA);

    cap.innerHTML = `${FMT(filas.length)} tickets abiertos con reasignaciones o retornos `
      + `<span class="suave">· datos en vivo, pueden diferir un poco del corte · solo tickets con historial completo</span>`
      + (d.avisos || []).map(a => `<div class="aviso">${escapeHtml(a)}</div>`).join('');
    cont.innerHTML = `<table><thead><tr>${COLUMNAS_REASIG.map(([campo, rotulo, num]) => {
      const s = vistaReasig.orden && vistaReasig.orden.campo === campo ? vistaReasig.orden.sentido : 0;
      return `<th scope="col" class="${num ? 'num' : ''}" aria-sort="${s ? (s > 0 ? 'ascending' : 'descending') : 'none'}">`
        + `<button type="button" class="orden-reasig" data-campo="${campo}">${rotulo}`
        + `<span aria-hidden="true">${s ? (s > 0 ? '▲' : '▼') : '↕'}</span></button></th>`;
    }).join('')}</tr></thead><tbody>${visibles.map(t => `<tr>
        <td>${celdaCodigo(t)}</td>
        <td>${escapeHtml(t.Prioridad)}</td>
        <td>${pillSla(t.EstadoSLA)}</td>
        <td>${escapeHtml(t.GrupoActual)}</td>
        <td class="num">${FMT(t.DiasBacklog)}</td>
        <td class="num"><b>${FMT(t.CambiosGrupo)}</b></td>
        <td class="num">${FMT(t.Regresos)}</td>
      </tr>`).join('')}</tbody></table>
      <div class="paginas-reasig">
        <button type="button" class="ver-mas-antiguos" data-paso="-1" ${vistaReasig.pagina <= 1 ? 'disabled' : ''}>Anterior</button>
        <span class="suave">${FMT(ini + 1)}–${FMT(ini + visibles.length)} de ${FMT(filas.length)}</span>
        <button type="button" class="ver-mas-antiguos" data-paso="1" ${vistaReasig.pagina >= paginas ? 'disabled' : ''}>Siguiente</button>
      </div>`;

    // Cada repintado recrea los botones: se devuelve el foco al que se uso.
    const repintar = selector => {
      renderReasignaciones();
      const b = cont.querySelector(selector);
      if (b) b.focus({ preventScroll: true });
    };
    cont.querySelectorAll('.orden-reasig').forEach(b => b.addEventListener('click', () => {
      vistaReasig.orden = siguienteOrdenReasig(vistaReasig.orden, b.dataset.campo);
      vistaReasig.pagina = 1;
      repintar(`[data-campo="${b.dataset.campo}"]`);
    }));
    cont.querySelectorAll('[data-paso]').forEach(b => b.addEventListener('click', () => {
      vistaReasig.pagina += Number(b.dataset.paso);
      repintar(`[data-paso="${b.dataset.paso}"]`);
    }));
  }

  // Llega despues que el resto. Repintar los KPIs recrea el boton de
  // "Criticos": si tenia el foco, se le devuelve.
  function recibirEscalamiento(d) {
    datos.escalamiento = d;
    const foco = document.activeElement && document.activeElement.getAttribute('data-indicador');
    renderKpis();
    if (foco && seleccionKpi) window.SeleccionKpi.enfocar([document.getElementById('kpis-bl')], 'data-indicador', foco);
    renderReasignaciones();
  }

  // ------------------------------------------------------------------ variacion
  function flecha(dif) {
    if (dif > 0) return '<span class="arrow-up">&#9650;</span>';
    if (dif < 0) return '<span class="arrow-down">&#9660;</span>';
    return '<span class="arrow-eq">&#8212;</span>';
  }

  // Variacion contra el corte anterior: los dos ultimos puntos de la serie ya
  // filtrada, en vez de usp_CorreoBacklog_Comparativa -que ignora los filtros
  // y daria un delta que no cuadra con lo que se ve-.
  function renderLineaTendencia(serie) {
    const linea = document.getElementById('tendencia-linea-bl');
    const quien = filtro.lider ? ` de <b>${escapeHtml(filtro.lider)}</b>` : ' total';
    if (serie.length >= 2) {
      const actual = serie[serie.length - 1].TicketsBacklog;
      const previo = serie[serie.length - 2].TicketsBacklog;
      const dif = actual - previo;
      linea.innerHTML = `Backlog${quien}: <b>${FMT(actual)}</b> `
        + `<span class="delta">${flecha(dif)} ${FMT(Math.abs(dif))}</span> `
        + `vs. el periodo anterior (${String(serie[serie.length - 2].Periodo).slice(0, 10)}: ${FMT(previo)})`;
    } else if (serie.length === 1) {
      linea.innerHTML = `Backlog${quien}: <b>${FMT(serie[0].TicketsBacklog)}</b> (sin periodo anterior para comparar todavia)`;
    } else {
      linea.textContent = '';
    }
  }

  // ------------------------------------------------- resumen de texto del filtro
  function descripcionFiltro(n) {
    const activos = dimensionesActivas(filtro);
    if (!activos.length) return `${FMT(n)} tickets <span class="suave">· sin filtros de tablero</span>`;
    const txt = activos.map(([d, v]) => `${ETIQUETA_DIM[d]}: ${escapeHtml(v)}`).join(' · ');
    return `${FMT(n)} tickets <span class="suave">· ${txt}</span>`;
  }

  function renderTodo() {
    renderKpis();
    renderTendenciaTotal();
    renderTendenciaLider();
    renderBarrasLider();
    renderBarrasPrioridad();
    renderBarrasAging();
    renderBarrasSubestado();
    renderLideres();
    renderLideresCategoria();
    renderTablaAging();
    renderAntiguos();
    renderReasignaciones();
  }

  function sumaPor(filas, campoClave, campoValor) {
    const m = new Map();
    for (const f of filas) m.set(f[campoClave], (m.get(f[campoClave]) ?? 0) + f[campoValor]);
    return m;
  }

  async function cargarCatalogos() {
    const c = await obtenerJSON('backlog_catalogos.ashx');
    const llenar = (id, valores) => Catalogos.llenar(document.getElementById(id), valores);
    llenar('f-c1-bl', c.c1 ?? []);
    llenar('f-grupos-bl', c.grupos ?? []);
    llenar('f-lideres-bl', c.lideres ?? []);

    // Las fechas vienen de la mas reciente a la mas vieja: la primera es el
    // corte con el que abre el tablero, igual que cuando esto era un <select>.
    // El calendario se acota al primer y ultimo corte guardado, que es la
    // validacion que antes daba la propia lista de opciones.
    const fechas = (c.fechas ?? []).map(f => String(f).slice(0, 10));
    const corte = document.getElementById('f-corte-bl');
    if (fechas.length) {
      corte.min = fechas[fechas.length - 1];
      corte.max = fechas[0];
      corte.value = fechas[0];
      corte.disabled = false;
    } else {
      corte.removeAttribute('min');
      corte.removeAttribute('max');
      corte.value = '';
      corte.disabled = true;
    }

    const aviso = document.getElementById('aviso-historico-bl');
    if (!fechas.length) {
      aviso.innerHTML = '<div class="aviso">No hay ningun corte guardado en <b>dbo.CorreoBacklogSnapshot</b>. '
        + 'Corre <b>usp_CorreoBacklog_Backfill</b> y el correo diario para que se llene.</div>';
    } else if (fechas.length < 2) {
      aviso.innerHTML = '<div class="aviso">Solo hay un corte guardado, asi que las graficas de tendencia van a salir vacias. '
        + 'Corre <b>usp_CorreoBacklog_Backfill</b> para llenar el historico hacia atras.</div>';
    } else {
      aviso.innerHTML = '';
    }
  }

  /* Mismo auto-aplicado que el tablero de SLA: los cambios seguidos se agrupan
     en una peticion y la carga que deja de ser la ultima descarta su respuesta
     para no pintar datos viejos encima de los recien pedidos. */
  const ESPERA_AUTO = 250;
  let cargaProgramada = null;
  let cargaVigente = 0;

  // Dia / Semana / Mes solo reagrupa lo que ya llego: sin peticion nueva.
  // Con una carga pendiente o en vuelo, esa ya lee la agrupacion al terminar.
  function cambiarAgrupacion() {
    if (!datos || cargaProgramada || cargasEnVuelo) return;
    datos.granularidad = document.getElementById('f-granularidad-bl').value;
    renderTodo();
  }

  function programarCarga() {
    clearTimeout(cargaProgramada);
    velo('cargando');
    cargaProgramada = setTimeout(() => { cargaProgramada = null; cargarTodo(); }, ESPERA_AUTO);
  }

  /* Velo sobre las graficas, los KPIs y las tablas mientras una carga por
     cambio de filtros esta en vuelo, y si falla. Sin el, lo dibujado con los
     filtros anteriores se ve igual que un resultado nuevo durante segundos
     (la tendencia de 90 dias con lider tarda ~3 s en QA; un año por Dia,
     mucho mas) o para siempre si la peticion falla: el unico aviso era la
     pastilla de la cabecera. El de carga deja ver lo anterior atenuado; el de
     error es opaco para que nada viejo pase por actual. Lo quita la siguiente
     carga buena. Los refrescos de fondo no lo usan: no cambian los filtros,
     asi que lo que se ve sigue correspondiendo a ellos. */
  function zonasVelo() {
    const kpis = document.getElementById('kpis-bl');
    const raiz = kpis.parentElement;
    const tablas = document.getElementById('p-lideres-bl');
    return [kpis, ...raiz.querySelectorAll('.lienzo'), tablas && tablas.closest('.card')].filter(Boolean);
  }

  function velo(estado, mensaje) {
    // El puntero con su ruedita sobre todo el tablero: quien no mira el velo
    // -o lo tiene fuera de pantalla- igual ve que algo esta cargando.
    document.getElementById('kpis-bl').parentElement
      .classList.toggle('cargando-bl', estado === 'cargando');
    for (const zona of zonasVelo()) {
      let v = zona.querySelector(':scope > .velo-bl');
      if (!estado) {
        if (v) v.remove();
        zona.classList.remove('con-velo-bl');
        continue;
      }
      if (!v) {
        v = document.createElement('div');
        zona.appendChild(v);
      }
      zona.classList.add('con-velo-bl');
      v.className = 'velo-bl ' + estado;
      v.setAttribute('role', estado === 'error' ? 'alert' : 'status');
      v.textContent = estado === 'error'
        ? 'No se pudieron cargar los datos con los filtros elegidos: ' + mensaje
        : 'Actualizando con los filtros elegidos...';
    }
  }

  /* fondo = refresco (el automatico de dashboard.js o "Actualizar"): mismos
     filtros y misma peticion, sin "Cargando...", conservando la seleccion
     del cross-filter y las filas abiertas de "antiguos"; si falla, lo que se
     ve se queda y la pastilla lo avisa. */
  let cargasEnVuelo = 0;
  let cargadoUnaVez = false;

  async function cargarTodo(opciones) {
    const fondo = !!(opciones && opciones.fondo);
    clearTimeout(cargaProgramada);
    cargaProgramada = null;
    const miCarga = ++cargaVigente;
    if (!fondo) {
      estadoCargando('estado-carga-bl');
      velo('cargando');
    }
    cargasEnVuelo++;
    try {
      const p = paramsFiltros();
      const qs = p.toString();
      const qsHist = new URLSearchParams(p);
      // La agrupacion no viaja: el handler devuelve series diarias y aqui se
      // agrupa (serieTotalVisible, cambiarAgrupacion).
      qsHist.set('dias', document.getElementById('f-dias-bl').value);

      // Fuera del Promise.all: consulta en vivo, y ni su demora ni su fallo
      // deben retener el tablero.
      const corte = document.getElementById('f-corte-bl');
      const enUltimo = corte.value === corte.max;
      const qsOrg = new URLSearchParams(p);
      qsOrg.delete('fecha_corte');
      const pedidoEscalamiento = enUltimo
        ? obtenerJSON(`backlog_reasignaciones.ashx?${qsOrg}`)
          .catch(err => { console.error(err); return { error: String(err && err.message || err) }; })
        : null;

      // "Lider (Categoria)" va aparte y su fallo NO tumba el tablero: la
      // pestaña dice que no se pudo leer y lo demas se pinta igual.
      const [resumen, historico, antiguos, categorias] = await Promise.all([
        obtenerJSON(`backlog_resumen.ashx?${qs}`),
        obtenerJSON(`backlog_historico.ashx?${qsHist.toString()}`),
        obtenerJSON(`backlog_antiguos.ashx?${qs}`),
        obtenerJSON(`backlog_categorias.ashx?${qs}`)
          .catch(err => { console.error(err); return { error: String(err && err.message || err) }; }),
      ]);
      // Llego tarde: otro cambio de filtro ya lanzo una carga posterior.
      if (miCarga !== cargaVigente) return;
      // En un refresco se deja lo anterior hasta que llegue lo nuevo.
      const previo = fondo && datos && datos.escalamiento && datos.escalamiento.tickets ? datos.escalamiento : null;
      datos = { resumen, historico, antiguos, categorias,
                escalamiento: enUltimo ? previo : { otroCorte: true },
                granularidad: document.getElementById('f-granularidad-bl').value };

      // El roster de lideres del corte se da de alta UNA vez en la tabla
      // compartida, que lo devuelve en el orden canonico -A->Z con `Sin
      // Torre` al final-. De ahi salen los colores de todas las vistas; el
      // volumen ya NO decide color, solo el orden de las barras de cada
      // grafica que se ordene por volumen.
      ordenLideres = Paleta.registrarLideres(
        (resumen.prioridad ?? []).map(x => x.Lider));

      // Filtros nuevos: sin seleccion y cada lider vuelve a sus primeras
      // filas de antiguos. Un refresco no cambio los filtros: se conservan.
      if (!fondo) {
        Object.keys(filtro).forEach(k => { filtro[k] = null; });
        visiblesAntiguos.clear();
        vistaReasig.pagina = 1;
      }
      velo(null);
      renderTodo();
      if (pedidoEscalamiento) {
        pedidoEscalamiento.then(d => { if (miCarga === cargaVigente) recibirEscalamiento(d); });
      }
      cargadoUnaVez = true;
      // El Backlog es una foto, no una ventana: su metadato viaja sin periodo
      // y su "ultima actualizacion" es la fecha de corte de
      // dbo.CorreoBacklogSnapshot con la que respondio el handler.
      // "Consultado": la hora de esta respuesta buena, no la del corte.
      estadoOk('estado-carga-bl', resumen.meta, { consultado: DatosInfo.ahoraLocal() });
      return null;
    } catch (err) {
      if (miCarga !== cargaVigente) return null;   // fallo de una carga ya superada
      const acceso = /HTTP (401|403)\b/.exec(String(err && err.message));
      if (fondo && datos) {
        DatosInfo.avisoRefresco('estado-carga-bl',
          `⚠ No se pudo actualizar (${DatosInfo.fechaHora(DatosInfo.ahoraLocal())}); se muestran los datos anteriores`,
          String(err && err.message));
        console.error(err);
      } else {
        estadoError('estado-carga-bl', err);
        velo('error', String(err && err.message || err));
      }
      return acceso ? Number(acceso[1]) : null;
    } finally {
      cargasEnVuelo--;
    }
  }

  // Refresco automatico: nunca encima de una carga en vuelo o programada
  // por un filtro (esa ya trae lo ultimo), ni antes de la primera buena.
  // El automatico y el boton comparten UN refresco en vuelo.
  let refrescoEnCurso = null;
  function refrescoFondo() {
    if (!refrescoEnCurso) {
      refrescoEnCurso = seguirUltimoCorte()
        .then(() => cargarTodo({ fondo: true }))
        .finally(() => { refrescoEnCurso = null; });
    }
    return refrescoEnCurso;
  }

  function refrescar() {
    if (cargasEnVuelo > 0 || cargaProgramada !== null || !cargadoUnaVez) return Promise.resolve(null);
    return refrescoFondo();
  }

  // Boton "Actualizar": igual, y sin carga buena todavia, una normal.
  function actualizarAhora() {
    if (cargasEnVuelo > 0) return Promise.resolve(null);
    return cargadoUnaVez ? refrescoFondo() : cargarTodo();
  }

  /* El Backlog es una foto por corte: refrescar el MISMO corte casi nunca
     trae nada nuevo. Si el usuario esta en el ultimo corte guardado y ya
     hay uno mas reciente, se pasa a ese; si eligio otro, se respeta. Solo
     se releen las fechas: los multi-select de C1 / grupos / lideres no se
     tocan. Un fallo aqui no frena el refresco (va con el corte de antes). */
  function seguirUltimoCorte() {
    return obtenerJSON('backlog_catalogos.ashx').then(c => {
      const fechas = (c.fechas ?? []).map(f => String(f).slice(0, 10));
      const corte = document.getElementById('f-corte-bl');
      if (!fechas.length || !corte || corte.disabled) return;
      const enUltimo = corte.value === corte.max;
      corte.min = fechas[fechas.length - 1];
      corte.max = fechas[0];
      if (enUltimo) corte.value = fechas[0];
    }, err => console.error(err));
  }

  async function init() {
    if (window.RefrescoAuto) RefrescoAuto.cablearBoton(document.getElementById('btn-actualizar-bl'), actualizarAhora);
    document.getElementById('btn-limpiar-bl').addEventListener('click', () => {
      for (const id of ['f-c1-bl', 'f-grupos-bl', 'f-lideres-bl']) {
        Array.from(document.getElementById(id).options).forEach(o => { o.selected = false; });
      }
      document.getElementById('f-dias-bl').value = '30';
      document.getElementById('f-granularidad-bl').value = 'Dia';
      cargarTodo();
    });
    // Los filtros del backlog recargan solos. Los multi-select emiten
    // `change` sobre el <select> original desde su capa visual, asi que los
    // cinco pasan por el mismo camino, con el debounce agrupando los cambios
    // seguidos en una sola peticion.
    for (const id of ['f-corte-bl', 'f-dias-bl',
                      'f-c1-bl', 'f-grupos-bl', 'f-lideres-bl']) {
      document.getElementById(id).addEventListener('change', programarCarga);
    }
    document.getElementById('f-granularidad-bl').addEventListener('change', cambiarAgrupacion);
    activarSubtabs(document.querySelector('#tab-backlog .tabs').parentElement, () => redimensionar(graficos));
    const botonSubestado = document.getElementById('plegar-subestado-bl');
    if (botonSubestado) {
      botonSubestado.addEventListener('click', () =>
        plegarSubestado(botonSubestado.getAttribute('aria-expanded') !== 'true'));
    }
    plegarSubestado(false);
    // "Criticos" (ver KPI_CRITICOS).
    if (seleccionKpi) window.SeleccionKpi.escuchar([document.getElementById('kpis-bl')], 'data-indicador', k => {
      if (!datos || k !== KPI_CRITICOS) return;
      alternarFiltro('prioridad', PRIORIDAD_CRITICA);
      window.SeleccionKpi.enfocar([document.getElementById('kpis-bl')], 'data-indicador', k);
    });

    try {
      await cargarCatalogos();
    } catch (err) {
      estadoError('estado-carga-bl', err);
      return;
    }
    await cargarTodo();
  }

  return { init, refrescar, redimensionar: () => redimensionar(graficos) };
})();

/* =========================================================================
   Arranque
   -------------------------------------------------------------------------
   Como experiencia.js y qa.js: el modulo arranca solo y pide sus .ashx una
   vez, tanto suelto como embebido (moduloEmbebido inyecta este script cuando
   se abre la pestana por primera vez, con el marcado ya puesto).

   La capa visual de los seis filtros la montaba el
   `Desplegable.montar(document)` del final de dashboard.js, que corre ANTES
   de que exista este marcado. Al salir el Backlog de dashboard.html ya no lo
   alcanza, asi que se monta aqui, sobre la raiz del modulo. montar() es
   idempotente -se salta los <select> con [data-dd-montado]-, asi que volver a
   la pestana no duplica ningun desplegable.

   window.TableroBacklogModulo es lo que lee el `alVolver` de moduloEmbebido
   para remedir las graficas que midieron cero mientras la pestana estuvo
   oculta; los datos ya cargados se quedan y no se repite ninguna peticion.
   ========================================================================= */
window.TableroBacklogModulo = TableroBacklog;

const raiz = document.getElementById('tab-backlog') || document;
if (window.Desplegable) Desplegable.montar(raiz);
TableroBacklog.init();

})();
