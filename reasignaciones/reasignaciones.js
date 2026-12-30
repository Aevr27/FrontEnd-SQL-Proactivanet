/* =========================================================================
   reasignaciones/reasignaciones.js - Pestaña Reasignaciones. El mismo archivo
   sirve a la pagina suelta y a la pestaña del tablero (TableroReasignaciones
   en dashboard.js).

   KPI, Top 10 y distribucion llegan calculados de reasignaciones.ashx sobre las
   mismas filas que la tabla. Aqui solo se formatea y se busca y pagina.

     1. ReasignacionesDatos: funciones puras, para
        tools/tests/ReasignacionesVistaSmoke.js.
     2. El tablero y el modal: solo corren con documento y marcado.
   ========================================================================= */
(function (raiz) {
  'use strict';

  // ================================================================ 1. puro

  var NUM = new Intl.NumberFormat('es-MX');
  var NUM2 = new Intl.NumberFormat('es-MX', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  var NULO = '—';

  // null se queda en null: un NULL de SQL no es un cero.
  function numero(v) {
    if (v === null || v === undefined || v === '') return null;
    var n = Number(v);
    return isFinite(n) ? n : null;
  }
  function entero(v) { var n = numero(v); return n === null ? NULO : NUM.format(n); }
  function pct(v) { var n = numero(v); return n === null ? NULO : NUM2.format(n) + ' %'; }
  function texto(v) { return v === null || v === undefined ? '' : String(v); }
  function oGuion(v) { return texto(v).trim() === '' ? NULO : texto(v); }

  // Sin acentos ni mayusculas: solo para buscar.
  function normal(t) {
    return texto(t).normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/\s+/g, ' ').trim().toLowerCase();
  }

  // "2026-12-07T15:27:42" -> "07/12/2026 15:27".
  function fechaHora(v) {
    var m = /^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}:\d{2}))?/.exec(texto(v));
    return m ? m[3] + '/' + m[2] + '/' + m[1] + (m[4] ? ' ' + m[4] : '') : oGuion(v);
  }

  // 60 -> "60 min"; 1530 -> "1,530 min (1 d 1 h 30 min)".
  function minutos(v) {
    var n = numero(v);
    if (n === null) return NULO;
    var base = NUM.format(n) + ' min';
    if (n <= 60) return base;
    var t = Math.round(n), partes = [];
    if (t >= 1440) partes.push(NUM.format(Math.floor(t / 1440)) + ' d');
    if (Math.floor(t / 60) % 24) partes.push(Math.floor(t / 60) % 24 + ' h');
    if (t % 60) partes.push(t % 60 + ' min');
    return base + ' (' + partes.join(' ') + ')';
  }

  // "Hoy" en Mexico con el reloj del servidor (UTC-6 fijo,
  // DashboardDataInfo.HoyEnPresentacion).
  var MS_DIA = 864e5, DESFASE_MEXICO = 6 * 36e5;
  function rangoRapido(dias, ahoraMs) {
    var fin = Math.floor((ahoraMs - DESFASE_MEXICO) / MS_DIA);
    function iso(n) { return new Date(n * MS_DIA).toISOString().slice(0, 10); }
    return { inicio: iso(fin - (dias - 1)), fin: iso(fin) };
  }

  // Mismo tope que TecnicosContrato.DiasMaximos; el servidor lo vuelve a revisar.
  var DIAS_MAXIMOS = 93;
  function validarRango(fi, ff) {
    if (!fi || !ff) return 'Elige la fecha inicio y la fecha fin.';
    if (fi > ff) return 'La fecha inicio debe ser anterior o igual a la fecha fin.';
    var dias = Math.round((Date.parse(ff + 'T00:00:00Z') - Date.parse(fi + 'T00:00:00Z')) / MS_DIA) + 1;
    return dias > DIAS_MAXIMOS ? 'El rango es demasiado largo: el máximo es de ' + DIAS_MAXIMOS + ' días.' : null;
  }

  var FILTROS_ORG = ['c1', 'grupos', 'lideres'];
  function consulta(fi, ff, filtros) {
    var partes = ['fecha_inicio=' + encodeURIComponent(fi), 'fecha_fin=' + encodeURIComponent(ff)];
    FILTROS_ORG.forEach(function (clave) {
      var valores = ((filtros && filtros[clave]) || []).filter(Boolean);
      if (valores.length) partes.push(clave + '=' + encodeURIComponent(valores.join(',')));
    });
    return partes.join('&');
  }

  function tarjetasKpi(k) {
    function tarjeta(titulo, valor, pie) { return { titulo: titulo, valor: k ? valor(k) : NULO, pie: k ? pie(k) : '' }; }
    return [
      tarjeta('Tickets reasignados', function (d) { return pct(d.PorcentajeTicketsReasignados); }, function (d) {
        return entero(d.TicketsReasignados) + ' de ' + entero(d.ResueltosConHistorialCompleto) + ' con historial completo'; }),
      tarjeta('Tickets con retorno de grupo', function (d) { return entero(d.TicketsConRetornoGrupo); }, function () {
        return 'regresaron a un grupo anterior'; }),
      tarjeta('Reasignados fuera SLA', function (d) { return pct(d.PorcentajeReasignadosFueraSLA); }, function (d) {
        return entero(d.ReasignadosFueraSLA) + ' de ' + entero(d.ReasignadosEvaluablesSLA) + ' reasignados con SLA evaluable'; }),
    ];
  }

  // Los dos ultimos niveles de la ruta, uno por renglon. La ruta completa va en
  // el tooltip.
  var LARGO_ROTULO = 30;
  function rotuloCategoria(ruta) {
    var partes = texto(ruta).split('/').map(function (p) { return p.trim(); }).filter(Boolean);
    if (!partes.length) return '(sin categoría)';
    var lineas = partes.slice(-2).map(function (p) {
      return p.length > LARGO_ROTULO ? p.slice(0, LARGO_ROTULO - 1).trim() + '…' : p;
    });
    return lineas.length === 1 ? lineas[0] : lineas;
  }

  // [columna, encabezado, clase]
  var COLUMNAS = [
    ['CodigoTicket', 'Código', 'fijo'],
    ['Estado', 'Estado', 'fijo'],
    ['Prioridad', 'Prioridad', 'fijo'],
    ['Categoria', 'Categoría', 'largo'],
    ['LiderResolutor', 'Líder resolutor', 'largo'],
    ['GrupoResolutor', 'Grupo resolutor', 'largo'],
    ['FechaFirmaSolucion', 'Firma de solución', 'fijo'],
    ['EstadoSLA', 'SLA', 'fijo'],
    ['TotalMovimientos', 'Movimientos', 'num'],
    ['CambiosGrupo', 'Cambios de grupo', 'num'],
    ['Regresos', 'Regresos', 'num'],
    ['GrupoInicial', 'Grupo inicial', 'largo'],
    ['GrupoFinal', 'Grupo final', 'largo'],
  ];

  function valorCelda(fila, columna, clase) {
    if (clase === 'num') return entero(fila[columna]);
    return columna === 'FechaFirmaSolucion' ? fechaHora(fila[columna]) : oGuion(fila[columna]);
  }

  // Un texto por fila, una sola vez por carga: con ~30 000 filas, normalizar en
  // cada tecla traba el cuadro de busqueda. El separador impide que una busqueda
  // case entre dos columnas.
  function indice(filas) {
    return filas.map(function (f) {
      return COLUMNAS.map(function (c) { return normal(valorCelda(f, c[0], c[2])); }).join('\u0001');
    });
  }

  function filtrarTabla(filas, textos, buscar, solo) {
    var q = normal(buscar);
    return filas.filter(function (f, i) {
      return (!solo || numero(f.CambiosGrupo) >= 1) && (!q || textos[i].indexOf(q) !== -1);
    });
  }

  // Por gravedad: en orden alfabetico, Crítica quedaria entre Baja y Media.
  var GRAVEDAD = { baja: 1, media: 2, alta: 3, critica: 4 };
  var ALFABETO = new Intl.Collator('es-MX', { numeric: true, sensitivity: 'base' });

  function esTexto(columna) {
    var c = COLUMNAS.filter(function (x) { return x[0] === columna; })[0];
    return c[2] !== 'num' && columna !== 'FechaFirmaSolucion' && columna !== 'Prioridad';
  }

  // Texto de la A a la Z; numeros, fecha y prioridad, de mayor a menor. El
  // segundo clic invierte y el tercero (null) vuelve al orden de la base.
  function siguienteOrden(orden, columna) {
    var primero = esTexto(columna) ? 1 : -1;
    if (!orden || orden.columna !== columna) return { columna: columna, sentido: primero };
    return orden.sentido === primero ? { columna: columna, sentido: -primero } : null;
  }

  // Sin dato va siempre al final. Los empates conservan el orden de la base.
  function ordenar(filas, orden) {
    if (!orden) return filas;
    var col = orden.columna, alfabetico = esTexto(col);
    function valor(f) {
      if (col === 'Prioridad') return GRAVEDAD[normal(f[col])] || null;
      if (alfabetico || col === 'FechaFirmaSolucion') return texto(f[col]).trim() || null;
      return numero(f[col]);
    }
    return filas.map(function (f, i) { return { f: f, v: valor(f), i: i }; }).sort(function (a, b) {
      if (a.v === null || b.v === null) return (a.v === null) - (b.v === null) || a.i - b.i;
      var r = alfabetico ? ALFABETO.compare(a.v, b.v) : a.v < b.v ? -1 : a.v > b.v ? 1 : 0;
      return r * orden.sentido || a.i - b.i;
    }).map(function (x) { return x.f; });
  }

  function paginar(filas, pagina, tamano) {
    var paginas = Math.max(1, Math.ceil(filas.length / tamano));
    pagina = Math.min(Math.max(1, pagina), paginas);
    var ini = (pagina - 1) * tamano, trozo = filas.slice(ini, ini + tamano);
    return { filas: trozo, pagina: pagina, paginas: paginas, total: filas.length,
      desde: trozo.length ? ini + 1 : 0, hasta: ini + trozo.length };
  }

  function claseSla(v) {
    return { 'dentro sla': 'dentro', 'fuera sla': 'vencido' }[normal(v)] || 'neutro';
  }

  // La Clase la decide el servidor; un tipo nuevo se muestra tal como llega.
  var TIPOS = { inicial: 'Asignación inicial', grupo: 'Reasignación de grupo',
    tecnico: 'Reasignación de técnico', escalamiento: 'Escalamiento' };

  function plural(n, uno, varios) { return entero(n) + ' ' + (numero(n) === 1 ? uno : varios); }

  function resumenMovimientos(r) {
    if (!r) return 'Sin historial de movimientos cargado';
    return [plural(r.TotalMovimientos, 'movimiento', 'movimientos'),
      plural(r.CambiosGrupo, 'cambio de grupo', 'cambios de grupo'),
      plural(r.Regresos, 'regreso', 'regresos')].join(' · ');
  }

  function vistaMovimiento(m) {
    var tecnico = m.Clase === 'tecnico';
    var origen = tecnico ? m.TecnicoOrigen : m.GrupoOrigen;
    var destino = tecnico ? m.TecnicoDestino : m.GrupoDestino;
    return {
      clase: TIPOS[m.Clase] ? m.Clase : 'otro',
      orden: numero(m.Orden) === null ? NULO : ('0' + m.Orden).slice(-Math.max(2, String(m.Orden).length)),
      fecha: fechaHora(m.FechaEvento),
      tipo: TIPOS[m.Clase] || oGuion(m.TipoCambio),
      origen: oGuion(origen),
      destino: oGuion(destino),
      // Entre tecnicos, el grupo va aparte: sin el no se sabe donde ocurrio.
      grupoOrigen: tecnico ? texto(m.GrupoOrigen).trim() : '',
      grupoDestino: tecnico ? texto(m.GrupoDestino).trim() : '',
      regreso: m.EsRegreso === true,
      detalle: [
        ['Responsable', oGuion(m.RealizadoPor)],
        ['Tiempo en la asignación anterior', minutos(m.MinutosAsignacionAnterior)],
        ['Grupo origen', oGuion(m.GrupoOrigen)],
        ['Grupo destino', oGuion(m.GrupoDestino)],
        ['Técnico origen', oGuion(m.TecnicoOrigen)],
        ['Técnico destino', oGuion(m.TecnicoDestino)],
      ],
    };
  }

  raiz.ReasignacionesDatos = {
    NULO: NULO, entero: entero, pct: pct, fechaHora: fechaHora, minutos: minutos, rangoRapido: rangoRapido,
    validarRango: validarRango, consulta: consulta, tarjetasKpi: tarjetasKpi, rotuloCategoria: rotuloCategoria,
    COLUMNAS: COLUMNAS, indice: indice, filtrarTabla: filtrarTabla, siguienteOrden: siguienteOrden, ordenar: ordenar, paginar: paginar, claseSla: claseSla,
    resumenMovimientos: resumenMovimientos, vistaMovimiento: vistaMovimiento,
  };

  // ============================================================ 2. tablero
  if (typeof document === 'undefined') return;

  var yo = document.currentScript && document.currentScript.src;
  function ruta(handler) {
    try { return new URL('../handlers/' + handler, yo).href; }
    catch (e) { return 'handlers/' + handler; }
  }
  var API = ruta('reasignaciones.ashx');
  var API_DETALLE = ruta('reasignaciones_detalle.ashx');
  var API_CATALOGOS = ruta('backlog_catalogos.ashx');

  function $(id) { return document.getElementById('rea-' + id); }
  function esc(v) { return Escape.html(v); }

  var DIAS_POR_OMISION = 15;
  // El azul de las barras de Tecnicos y Concentracion.
  var AZUL_BARRA = 'rgba(54, 162, 235, 0.5)';
  var TINTA = { eje: '#5e5e5f', etiqueta: '#393939', rejilla: '#eef1ea' };

  var graficas = { categorias: null, distribucion: null };
  // lista = hay filas de la consulta vigente (no esta cargando ni fallo).
  var tabla = { lista: false, filas: [], textos: null, buscar: '', solo: false, orden: null, pagina: 1, tamano: 25, visibles: [] };

  function pedir(url) {
    return fetch(url, { headers: { 'Accept': 'application/json' }, cache: 'no-store' })
      .then(function (resp) {
        return resp.text().then(function (t) {
          var datos = null;
          try { datos = t ? JSON.parse(t) : null; } catch (e) { datos = null; }
          if (!resp.ok) throw new Error(datos && typeof datos.error === 'string'
            ? datos.error : 'El servidor respondió con el código ' + resp.status + '.');
          if (!datos) throw new Error('La respuesta del servidor llegó vacía o con un formato no válido.');
          return datos;
        });
      }, function () {
        throw new Error('No se pudo contactar al servidor. Revisa la conexión y que el sitio esté en ejecución.');
      });
  }

  // ------------------------------------------------------- KPI y graficas
  function pintarKpi(k, error) {
    $('kpis').innerHTML = tarjetasKpi(k).map(function (t) {
      return '<div class="kpi"><div class="lbl">' + esc(t.titulo) + '</div>' +
        '<div class="val">' + esc(error ? 'n/d' : t.valor) + '</div>' +
        '<div class="foot">' + esc(error || t.pie) + '</div></div>';
    }).join('');
  }

  function mensaje(id, txt, esError) {
    var caja = $('msg-' + id);
    caja.hidden = !txt;
    caja.textContent = txt || '';
    caja.classList.toggle('rea-error-txt', !!esError);
  }

  function sinGrafica(id, txt, esError) {
    if (graficas[id]) { graficas[id].destroy(); graficas[id] = null; }
    $('hint-' + id).textContent = '';
    mensaje(id, txt, esError);
  }

  function pintarCategorias(filas) {
    if (!filas.length) {
      sinGrafica('categorias', 'Sin tickets reasignados en esta selección.');
      return;
    }
    mensaje('categorias', null);
    $('hint-categorias').textContent = 'número de tickets reasignados';
    graficas.categorias = new DashboardBarChart({
      canvas: $('chart-categorias'),
      etiquetas: filas.map(function (f) { return rotuloCategoria(f.Categoria); }),
      datos: filas.map(function (f) { return numero(f.TicketsReasignados); }),
      colores: AZUL_BARRA,
      formato: entero,
      opciones: {
        indexAxis: 'y',
        maintainAspectRatio: false,
        layout: { padding: { right: 40 } },
        plugins: {
          legend: { display: false },
          tooltip: { callbacks: {
            title: function (items) { return items.length ? oGuion(filas[items[0].dataIndex].Categoria) : ''; },
            label: function (item) {
              var f = filas[item.dataIndex];
              return entero(f.TicketsReasignados) + ' de ' + entero(f.TicketsResueltos) + ' tickets reasignados · ' +
                pct(f.PorcentajeTicketsReasignados);
            },
          } },
        },
        scales: {
          x: { beginAtZero: true, ticks: { precision: 0, color: TINTA.eje }, grid: { color: TINTA.rejilla },
               title: { display: true, text: 'Tickets reasignados', color: TINTA.eje } },
          y: { ticks: { color: TINTA.etiqueta, autoSkip: false, font: { size: 11 } }, grid: { display: false } },
        },
      },
    }).render();
  }

  function pintarDistribucion(filas) {
    var total = filas.reduce(function (s, f) { return s + (numero(f.Tickets) || 0); }, 0);
    if (!total) { sinGrafica('distribucion', 'Sin tickets con historial completo en esta selección.'); return; }
    mensaje('distribucion', null);
    $('hint-distribucion').textContent = entero(total) + ' tickets';
    graficas.distribucion = new DashboardBarChart({
      canvas: $('chart-distribucion'),
      etiquetas: filas.map(function (f) { return f.Rango; }),
      datos: filas.map(function (f) { return numero(f.Tickets); }),
      colores: AZUL_BARRA,
      formato: entero,
      opciones: {
        maintainAspectRatio: false,
        layout: { padding: { top: 18 } },
        plugins: {
          legend: { display: false },
          tooltip: { callbacks: {
            title: function (items) { return items.length ? 'Cambios de grupo: ' + items[0].label : ''; },
            label: function (item) {
              var n = numero(filas[item.dataIndex].Tickets);
              return entero(n) + ' tickets · ' + pct(100 * n / total);
            },
          } },
        },
        scales: {
          x: { ticks: { color: TINTA.etiqueta }, grid: { display: false },
               title: { display: true, text: 'Cambios de grupo', color: TINTA.eje } },
          y: { beginAtZero: true, grace: '8%', ticks: { precision: 0, color: TINTA.eje }, grid: { color: TINTA.rejilla },
               title: { display: true, text: 'Tickets', color: TINTA.eje } },
        },
      },
    }).render();
  }

  // ---------------------------------------------------------------- tabla
  function pill(v) { return '<span class="pill ' + claseSla(v) + '">' + esc(oGuion(v)) + '</span>'; }

  function vaciarTabla(txt, esError) {
    tabla.visibles = [];
    $('tabla').innerHTML = '<div class="vacio' + (esError ? ' rea-error-txt' : '') + '">' + esc(txt) + '</div>';
    $('paginacion-txt').textContent = '';
    $('btn-prev').disabled = $('btn-next').disabled = true;
  }

  function pintarTabla() {
    if (tabla.buscar && !tabla.textos) tabla.textos = indice(tabla.filas);
    var p = paginar(ordenar(filtrarTabla(tabla.filas, tabla.textos, tabla.buscar, tabla.solo), tabla.orden), tabla.pagina, tabla.tamano);
    if (!p.total) {
      vaciarTabla(tabla.filas.length ? 'Ningún ticket coincide con la búsqueda.' : 'Sin tickets con historial completo en esta selección.');
      return;
    }
    tabla.pagina = p.pagina;
    tabla.visibles = p.filas;
    $('paginacion-txt').textContent = NUM.format(p.desde) + '–' + NUM.format(p.hasta) + ' de ' + NUM.format(p.total) +
      ' tickets · página ' + p.pagina + ' de ' + p.paginas;
    $('btn-prev').disabled = p.pagina <= 1;
    $('btn-next').disabled = p.pagina >= p.paginas;

    $('tabla').innerHTML = '<table><thead><tr>' + COLUMNAS.map(function (c) {
      var sentido = tabla.orden && tabla.orden.columna === c[0] ? tabla.orden.sentido : 0;
      return '<th scope="col"' + (c[2] === 'num' ? ' class="num"' : '') + ' aria-sort="' +
        (sentido ? (sentido > 0 ? 'ascending' : 'descending') : 'none') + '"><button type="button" class="rea-orden" data-orden="' +
        c[0] + '" title="Ordenar por ' + esc(c[1].toLowerCase()) + '">' + esc(c[1]) + '<span aria-hidden="true">' +
        (sentido ? (sentido > 0 ? '▲' : '▼') : '↕') + '</span></button></th>';
    }).join('') + '</tr></thead><tbody>' + p.filas.map(function (f, i) {
      return '<tr>' + COLUMNAS.map(function (c) {
        var valor = valorCelda(f, c[0], c[2]), contenido = esc(valor);
        if (c[0] === 'CodigoTicket') contenido = '<button type="button" class="rea-ticket" data-i="' + i +
          '" aria-haspopup="dialog">' + contenido + '</button>';
        else if (c[0] === 'EstadoSLA') contenido = pill(f.EstadoSLA);
        return '<td class="' + c[2] + '">' + contenido + '</td>';
      }).join('') + '</tr>';
    }).join('') + '</tbody></table>';
  }

  function ordenarPor(columna) {
    tabla.orden = siguienteOrden(tabla.orden, columna);
    repintarDesdeUno();
    $('tabla').scrollTop = 0;
    // El repintado recreo el encabezado: quien usa teclado sigue donde estaba.
    $('tabla').querySelector('[data-orden="' + columna + '"]').focus({ preventScroll: true });
  }

  // ---------------------------------------------------------------- modal
  var modal = { fila: null, peticion: 0, pendiente: null };

  function abrirModal(fila) {
    modal.fila = fila;
    $('modal').showModal();
    pedirDetalle();
  }

  function pedirDetalle() {
    var codigo = texto(modal.fila.CodigoTicket), turno = ++modal.peticion;
    $('m-cuerpo').innerHTML = '<div class="rea-m-espera" role="status">Cargando la trazabilidad de ' + esc(codigo) + '…</div>';
    pedir(API_DETALLE + '?ticket=' + encodeURIComponent(codigo)).then(function (d) {
      if (turno === modal.peticion) pintarDetalle(d, modal.fila);
    }).catch(function (err) {
      if (turno !== modal.peticion) return;
      console.error('[Reasignaciones detalle]', err);
      $('m-cuerpo').innerHTML = '<div class="rea-m-espera" role="alert"><strong class="rea-error-txt">No se pudo cargar la trazabilidad de ' +
        esc(codigo) + '.</strong><span>' + esc(err.message) + '</span>' +
        '<button type="button" class="btn linea chico" data-reintentar>Reintentar</button></div>';
    });
  }

  function datos(pares) {
    return '<dl class="rea-datos">' + pares.map(function (p) {
      return '<div><dt>' + esc(p[0]) + '</dt><dd>' + esc(p[1]) + '</dd></div>';
    }).join('') + '</dl>';
  }

  function plegable(titulo, contenido) {
    return '<details class="rea-m-plegable"><summary>' + esc(titulo) + '</summary>' + contenido + '</details>';
  }

  function linea(rotulo, valor) {
    return '<p class="rea-m-linea"><strong>' + esc(rotulo) + ':</strong> ' + esc(valor) + '</p>';
  }

  function pintarDetalle(d, fila) {
    var t = d.ticket || {}, movimientos = d.movimientos || [];
    var titulo = texto(t.Titulo).trim();
    $('m-cuerpo').innerHTML =
      '<div class="rea-m-id"><h3>' + esc(oGuion(t.CodigoTicket) + (titulo ? ' · ' + titulo : '')) + '</h3>' +
        '<span class="pill neutro">' + esc(oGuion(t.Estado)) + '</span>' + pill(t.EstadoSLA) + '</div>' +
      '<div class="rea-m-meta">' + linea('Categoría', oGuion(t.Categoria)) +
      // El detalle no trae el grupo inicial: es el de la fila elegida.
      linea('Grupo inicial → grupo final', oGuion(fila.GrupoInicial) + ' → ' + oGuion(fila.GrupoFinal)) + '</div>' +
      '<div class="rea-m-textos">' +
      plegable('Descripción', '<div class="rea-m-texto">' + esc(oGuion(t.Descripcion)) + '</div>') +
      plegable('Solución registrada', '<div class="rea-m-texto">' + esc(oGuion(t.SolucionUsuario)) + '</div>') + '</div>' +
      plegable('Fechas del ticket', datos([
        ['Registro', fechaHora(t.FechaRegistro)],
        ['Resolución estimada', fechaHora(t.FechaEstimadaResolucion)],
        ['Firma de solución', fechaHora(t.FechaFirmaSolucion)],
        ['Firma de cierre', fechaHora(t.FechaFirmaCierre)],
      ])) +
      '<p class="rea-m-resumen">' + esc(resumenMovimientos(d.resumen)) + '</p>' +
      (d.regresosCoinciden === false
        ? '<div class="rea-aviso">No se pudo identificar qué movimientos son regresos; el total es el registrado en la base.</div>' : '') +
      '<div class="rea-m-hist"><h3>Historial de movimientos</h3>' +
        '<span class="rea-m-pista" hidden>↔ Desliza para ver los ' + entero(movimientos.length) + ' movimientos</span></div>' +
      (movimientos.length ? htmlLinea(movimientos)
        : '<div class="vacio">Este ticket no tiene movimientos cargados.</div>');
    $('m-cuerpo').scrollTop = 0;
    var carril = $('m-cuerpo').querySelector('.rea-carril');
    if (!carril) return;
    carril.addEventListener('scroll', function () { ajustarCarril(carril); });
    new ResizeObserver(function () { ajustarCarril(carril); }).observe(carril);
    ajustarCarril(carril);
  }

  function flechaCarril(sentido, rotulo, signo) {
    return '<button type="button" class="rea-carril-btn" data-carril="' + sentido + '" aria-label="' + rotulo + '">' + signo + '</button>';
  }

  // Los detalles van fuera del carril: abiertos usan todo el ancho del modal.
  function htmlLinea(movimientos) {
    var vistas = movimientos.map(vistaMovimiento);
    return '<div class="rea-carril-caja">' + flechaCarril(-1, 'Movimientos anteriores', '‹') +
      '<div class="rea-carril"><ol class="rea-linea">' + vistas.map(htmlMovimiento).join('') + '</ol></div>' +
      flechaCarril(1, 'Movimientos siguientes', '›') + '</div>' + vistas.map(htmlDetalle).join('');
  }

  function extremo(nombre, grupo, flecha) {
    return '<span class="rea-mov-extremo">' + esc(nombre) + (flecha ? ' →' : '') + (grupo ? '<small>' + esc(grupo) + '</small>' : '') + '</span>';
  }

  function htmlMovimiento(v, i) {
    var sinOrigen = v.clase === 'inicial' && v.origen === NULO;
    return '<li class="rea-mov rea-mov-' + v.clase + '"><span class="rea-mov-nodo" aria-hidden="true">' + esc(v.orden) + '</span>' +
      '<button type="button" class="rea-mov-btn" aria-expanded="false" aria-controls="rea-mov-' + i + '">' +
        '<span class="rea-mov-cab"><span class="rea-mov-orden">' + esc(v.orden) + '</span>' +
          '<span class="rea-mov-fecha">' + esc(v.fecha) + '</span>' +
          '<span class="rea-mov-flecha" aria-hidden="true">▾</span></span>' +
        '<span class="rea-mov-tipo">' + esc(v.tipo) + '</span>' +
        '<span class="rea-mov-ruta">' + (sinOrigen ? '' : extremo(v.origen, v.grupoOrigen, true)) + extremo(v.destino, v.grupoDestino) + '</span>' +
        (v.regreso ? '<span class="rea-regreso">Regreso</span>' : '') + '</button></li>';
  }

  function htmlDetalle(v, i) {
    return '<div class="rea-mov-detalle rea-mov-' + v.clase + '" id="rea-mov-' + i + '" hidden>' +
      '<h4>Movimiento ' + esc(v.orden) + ' · ' + esc(v.tipo) + '</h4>' + datos(v.detalle) + '</div>';
  }

  function ajustarCarril(carril) {
    if (!carril.isConnected) return;   // el observador avisa una vez mas al vaciar el modal
    var resto = carril.scrollWidth - carril.clientWidth, cabe = resto <= 1;
    var botones = carril.parentNode.querySelectorAll('.rea-carril-btn');
    carril.parentNode.classList.toggle('cabe', cabe);
    $('m-cuerpo').querySelector('.rea-m-pista').hidden = cabe;
    botones[0].disabled = carril.scrollLeft <= 1;
    botones[1].disabled = carril.scrollLeft >= resto - 1;
  }

  function moverCarril(boton) {
    var carril = boton.parentNode.querySelector('.rea-carril');
    var quieto = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    carril.scrollBy({ left: Number(boton.dataset.carril) * carril.clientWidth * .8, behavior: quieto ? 'auto' : 'smooth' });
  }

  // Con el dedo el navegador ya desliza; esto es solo para el raton.
  var arrastrado = false;
  function arrastrarCarril(ev) {
    var linea = ev.target.closest('.rea-linea');
    if (!linea || ev.pointerType !== 'mouse' || ev.button !== 0) return;
    var carril = linea.parentNode, x = ev.clientX, inicio = carril.scrollLeft;
    function mover(e) {
      if (Math.abs(e.clientX - x) > 5) arrastrado = true;
      if (arrastrado) carril.scrollLeft = inicio + x - e.clientX;
    }
    function soltar() {
      document.removeEventListener('pointermove', mover);
      document.removeEventListener('pointerup', soltar);
      document.removeEventListener('pointercancel', soltar);
      // El click llega despues de pointerup: hasta entonces no debe abrir la tarjeta.
      setTimeout(function () { arrastrado = false; }, 0);
    }
    document.addEventListener('pointermove', mover);
    document.addEventListener('pointerup', soltar);
    document.addEventListener('pointercancel', soltar);
  }

  function alternarMovimiento(boton) {
    var abrir = boton.getAttribute('aria-expanded') !== 'true';
    $('m-cuerpo').querySelectorAll('.rea-mov-btn').forEach(function (b) {
      var abierto = abrir && b === boton;
      b.setAttribute('aria-expanded', String(abierto));
      var detalle = document.getElementById(b.getAttribute('aria-controls'));
      detalle.hidden = !abierto;
      if (abierto) detalle.scrollIntoView({ block: 'nearest' });
    });
  }

  function alCerrarModal() {
    // 'close' llega en diferido: si ya se abrio otro ticket, no es para este.
    if ($('modal').open) return;
    modal.peticion++;   // descarta el detalle que siga en vuelo
    var codigo = modal.fila && modal.fila.CodigoTicket;
    $('m-cuerpo').innerHTML = '';
    if (modal.pendiente) { var pintarPendiente = modal.pendiente; modal.pendiente = null; pintarPendiente(); }
    // Por codigo y no por nodo: el repintado pendiente pudo recrear la tabla.
    var i = tabla.visibles.findIndex(function (f) { return f.CodigoTicket === codigo; });
    var boton = i < 0 ? null : $('tabla').querySelector('.rea-ticket[data-i="' + i + '"]');
    if (boton) boton.focus({ preventScroll: true });
    modal.fila = null;
  }

  // Un refresco que ya iba en camino al abrir el modal espera a que se cierre.
  function trasModal(fn) {
    if ($('modal').open) modal.pendiente = fn; else fn();
  }

  // ------------------------------------------------------------- peticion
  function fallo(err) {
    pintarKpi(null, 'Error al cargar datos');
    sinGrafica('categorias', 'Error al cargar datos.', true);
    sinGrafica('distribucion', 'Error al cargar datos.', true);
    tabla.lista = false;
    vaciarTabla('Error al cargar datos.', true);
    $('avisos').hidden = true;
    DatosInfo.mensaje($('estado'), 'Error al cargar datos', err.message);
    $('error-msg').textContent = err.message;
    $('error').hidden = false;
    cargadoUnaVez = false;
    console.error('[Reasignaciones]', err);
  }

  function pintar(d, consultado, fondo) {
    $('error').hidden = true;
    pintarKpi(d.kpi);
    pintarCategorias(d.categorias || []);
    pintarDistribucion(d.distribucion || []);
    tabla.filas = d.tickets || [];
    tabla.textos = null;
    tabla.lista = true;
    if (!fondo) tabla.pagina = 1;
    var caja = $('tabla'), arriba = caja.scrollTop, izquierda = caja.scrollLeft;
    pintarTabla();
    caja.scrollTop = fondo ? arriba : 0;
    caja.scrollLeft = izquierda;
    DatosInfo.pintar($('estado'), d.dataInfo, { consultado: consultado });
    var avisos = d.avisos || [];
    $('avisos').hidden = !avisos.length;
    $('avisos').innerHTML = avisos.map(function (a) { return '<div>' + esc(a) + '</div>'; }).join('');
  }

  // fondo = refresco: misma consulta sin "Calculando…"; si falla, lo que se ve
  // se queda y el sello lo avisa.
  var peticion = 0, enVuelo = 0, cargadoUnaVez = false;
  // actualizar: el servidor vuelve a consultar en vez de usar lo guardado.
  function cargar(fondo, actualizar) {
    fondo = fondo === true;
    // Un cambio de filtro que estaba esperando ya va en esta consulta.
    clearTimeout(cargaProgramada);
    cargaProgramada = null;
    var fi = $('f-inicio').value, ff = $('f-fin').value;
    var token = ++peticion;
    var invalido = validarRango(fi, ff);
    if (invalido) { if (!fondo) fallo(new Error(invalido)); return Promise.resolve(null); }

    if (!fondo) {
      $('error').hidden = true;
      $('avisos').hidden = true;
      pintarKpi(null);
      sinGrafica('categorias', 'Calculando…');
      sinGrafica('distribucion', 'Calculando…');
      tabla.lista = false;
      vaciarTabla('Calculando…');
      DatosInfo.mensaje($('estado'), 'Cargando…');
    }
    enVuelo++;
    return pedir(API + '?' + consulta(fi, ff, filtrosElegidos()) + (actualizar === true ? '&actualizar=1' : '')).then(function (d) {
      if (token !== peticion) return;
      var consultado = DatosInfo.ahoraLocal();
      cargadoUnaVez = true;
      trasModal(function () { pintar(d, consultado, fondo); });
    }).catch(function (err) {
      if (token !== peticion) return;
      if (!fondo) { fallo(err); return; }
      DatosInfo.avisoRefresco($('estado'), '⚠ No se pudo actualizar (' +
        DatosInfo.fechaHora(DatosInfo.ahoraLocal()) + '); se muestran los datos anteriores', err.message);
      console.error('[Reasignaciones]', err);
    }).then(function () { enVuelo--; return null; });
  }

  function refrescar() {
    return enVuelo > 0 || !cargadoUnaVez || cargaProgramada ? Promise.resolve(null) : cargar(true);
  }
  function actualizarAhora() {
    return enVuelo > 0 ? Promise.resolve(null) : cargar(cargadoUnaVez, true);
  }

  // ------------------------------------------------------------- controles
  function marcarRapido(dias) {
    document.querySelectorAll('#rea-filtros [data-dias]').forEach(function (b) {
      b.setAttribute('aria-pressed', String(Number(b.dataset.dias) === dias));
    });
  }

  function ponerRango(dias) {
    var r = rangoRapido(dias, Date.now());
    $('f-inicio').value = r.inicio;
    $('f-fin').value = r.fin;
    marcarRapido(dias);
  }

  function filtrosElegidos() {
    var f = {};
    FILTROS_ORG.forEach(function (clave) {
      f[clave] = Array.prototype.map.call($('f-' + clave).selectedOptions, function (o) { return o.value; });
    });
    return f;
  }

  // Si fallan las listas, el tablero sigue sin esos filtros.
  function cargarCatalogos() {
    return pedir(API_CATALOGOS).then(function (c) {
      FILTROS_ORG.forEach(function (clave) { Catalogos.llenar($('f-' + clave), c[clave] || []); });
    }).catch(function (err) { console.error('[Reasignaciones catalogos]', err); });
  }

  // Varios cambios seguidos de los multiselect van en una sola peticion.
  var ESPERA_FILTROS = 250, cargaProgramada = null;
  function programarCarga() {
    clearTimeout(cargaProgramada);
    cargaProgramada = setTimeout(function () { cargar(); }, ESPERA_FILTROS);
  }

  // Como QARE y Tecnicos: las fechas se quedan.
  function limpiarFiltros() {
    FILTROS_ORG.forEach(function (clave) {
      var sel = $('f-' + clave);
      Array.prototype.forEach.call(sel.options, function (o) { o.selected = false; });
      sel.dispatchEvent(new Event('change', { bubbles: true }));
    });
  }

  function repintarDesdeUno() {
    tabla.pagina = 1;
    if (tabla.lista) pintarTabla();
  }

  function conectar() {
    document.querySelectorAll('#rea-filtros [data-dias]').forEach(function (b) {
      b.addEventListener('click', function () { ponerRango(Number(b.dataset.dias)); cargar(); });
    });
    ['f-inicio', 'f-fin'].forEach(function (id) {
      $(id).addEventListener('change', function () { marcarRapido(null); cargar(); });
    });
    FILTROS_ORG.forEach(function (clave) { $('f-' + clave).addEventListener('change', programarCarga); });
    $('btn-limpiar').addEventListener('click', limpiarFiltros);
    $('reintentar').addEventListener('click', function () { cargar(); });
    if (window.RefrescoAuto) RefrescoAuto.cablearBoton($('btn-actualizar'), actualizarAhora);

    var esperaBusqueda = null;
    $('f-buscar').addEventListener('input', function () {
      clearTimeout(esperaBusqueda);
      esperaBusqueda = setTimeout(function () { tabla.buscar = $('f-buscar').value; repintarDesdeUno(); }, 200);
    });
    $('f-solo').addEventListener('change', function () { tabla.solo = this.checked; repintarDesdeUno(); });
    $('f-tamano').addEventListener('change', function () { tabla.tamano = Number(this.value); repintarDesdeUno(); });
    $('btn-prev').addEventListener('click', function () { tabla.pagina--; pintarTabla(); });
    $('btn-next').addEventListener('click', function () { tabla.pagina++; pintarTabla(); });
    $('tabla').addEventListener('click', function (ev) {
      var b = ev.target.closest('.rea-ticket');
      if (b) abrirModal(tabla.visibles[Number(b.dataset.i)]);
      var o = ev.target.closest('.rea-orden');
      if (o) ordenarPor(o.dataset.orden);
    });

    // Escape lo cierra el <dialog> nativo y llega aqui como 'close'.
    $('m-cerrar').addEventListener('click', function () { $('modal').close(); });
    $('modal').addEventListener('click', function (ev) { if (ev.target === this) this.close(); });
    $('modal').addEventListener('close', alCerrarModal);
    $('m-cuerpo').addEventListener('pointerdown', arrastrarCarril);
    $('m-cuerpo').addEventListener('click', function (ev) {
      if (arrastrado) return;
      var flecha = ev.target.closest('.rea-carril-btn');
      if (flecha) { moverCarril(flecha); return; }
      var mov = ev.target.closest('.rea-mov-btn');
      if (mov) alternarMovimiento(mov);
      else if (ev.target.closest('[data-reintentar]')) pedirDetalle();
    });
  }

  var arrancado = false;
  function arrancar() {
    if (arrancado || !$('kpis')) return;
    arrancado = true;
    Barras.aplicarDefaults();
    ponerRango(DIAS_POR_OMISION);
    // Embebido, el Desplegable.montar(document) del tablero corrio antes de que
    // existiera este marcado.
    if (window.Desplegable) Desplegable.montar(document.getElementById('tab-reasignaciones') || document);
    conectar();
    cargarCatalogos();
    cargar();
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', arrancar);
  else arrancar();

  raiz.TableroReasignacionesModulo = {
    // Las graficas miden cero mientras la pestaña esta oculta.
    redimensionar: function () {
      Object.keys(graficas).forEach(function (k) { if (graficas[k]) graficas[k].resize(); });
    },
    recargar: function () { return cargar(); },
    refrescar: refrescar,
    puedeRefrescar: function () { return !$('modal').open; },
  };
})(window);
