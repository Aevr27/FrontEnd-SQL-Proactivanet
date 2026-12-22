/* =====================================================================================
   analisis/ehub.js — la vista del eHUB (pasarela de pagos) en "Análisis de servicios"

   Los eventos ya vienen clasificados de la base (dbo.usp_Analisis_Ehub, 106_ehub.sql):
   aquí solo se cuentan y se pintan, con las mismas cuentas que el correo semanal
   (Enviar_CorreoEhub.ps1) y la página del año.

   El lado (Soriana, banco o proveedor...) solo llega cuando lo capturaron los Incident
   managers; el servidor quita lo demás (AnalisisQueries.EhubPublico). "Por confirmar"
   junta lo que no tiene causa y lo que apunta a un proveedor sin confirmar: el motivo
   no se distingue aquí ni debe deducirse en un texto.

   Corre igual en el navegador (window.AnalisisEhub) y en node (require), para la prueba.
   ===================================================================================== */
(function (raiz, fabrica) {
    if (typeof module === 'object' && module.exports) module.exports = fabrica();
    else raiz.AnalisisEhub = fabrica();
})(typeof self !== 'undefined' ? self : this, function () {
    'use strict';

    var SERVICIO = 'ehub';
    var POR_CONFIRMAR = 'Por confirmar', SIN_CONFIRMAR = 'Sin confirmar';
    var PICO = 'Pico de tickets sin registro del IM';
    var HOJAS = [['Partes', 'Horas por parte'], ['Mes', 'Mes a mes'], ['Causas', 'Qué las provocó'], ['Acciones', 'Qué se está haciendo'],
                 ['S1', 'Las S1'], ['Fallas', 'Todas las fallas'], ['Avisos', 'Avisos de rechazos']];
    // Los valores de inc.IncidenteCausa (sql/75).
    var SLA = { CUMPLIO: 'Cumplió', NO_CUMPLIO: 'No cumplió', SIN_SLA: 'Sin SLA', PENDIENTE: 'Pendiente' };
    var RCA = { PENDIENTE: 'Pendiente', SOLICITADO: 'Solicitado', ENTREGADO: 'Entregado', NO_APLICA: 'No aplica' };
    var MESES = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
    var MESES_LARGOS = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];

    /* ------------------------------------------------------------------ leer */
    function num(v) { if (v == null || v === '') return null; var n = Number(v); return isFinite(n) ? n : null; }
    function txt(v) { return v == null ? '' : String(v); }
    function objetos(b) {
        if (!b || !b.columnas) return [];
        return b.filas.map(function (f) {
            var o = {};
            b.columnas.forEach(function (c, i) { o[c] = f[i]; });
            return o;
        });
    }
    function miles(n) { return Math.round(n || 0).toLocaleString('es-MX'); }
    function pct(a, b) { return b ? (100 * a / b).toFixed(0) + '%' : '0%'; }
    function plural(n, uno, varios) { return miles(n) + ' ' + (n === 1 ? uno : varios); }
    // Como el correo: una decimal debajo de 10 h, enteras arriba.
    function horas(min) { var h = (min || 0) / 60; return h < 10 ? Math.floor(h * 10 + 0.5) / 10 : Math.floor(h + 0.5); }
    function horasTxt(min) { return horas(min).toLocaleString('es-MX', { maximumFractionDigits: 1 }); }
    function duracion(min) {
        if (min == null) return '—';
        if (min < 60) return miles(min) + ' min';
        if (min >= 600) return horasTxt(min) + ' h';
        return Math.floor(min / 60) + ' h' + (min % 60 ? ' ' + Math.round(min % 60) + ' min' : '');
    }
    function minuto(t) {
        var m = /^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2})/.exec(t);
        return m ? Date.UTC(+m[1], m[2] - 1, +m[3], +m[4], +m[5]) / 60000 : null;
    }
    function agrupar(lista, llave) {
        var g = {}, orden = [];
        lista.forEach(function (x) { var k = llave(x); if (!g[k]) { g[k] = []; orden.push(k); } g[k].push(x); });
        return orden.map(function (k) { return { clave: k, lista: g[k] }; });
    }
    function esS1(x) { return x.severidad === 'S1'; }

    /* ------------------------------------------------------------------ cuentas */
    // Los minutos que cubren las fallas, sin contar dos veces lo que se encima.
    function minutosUnion(lista) {
        var xs = lista.filter(function (x) { return x.minutos > 0 && x.t != null; })
                      .map(function (x) { return [x.t, x.t + x.minutos]; }).sort(function (a, b) { return a[0] - b[0]; });
        var total = 0, a = null, b = null;
        xs.forEach(function (x) {
            if (a != null && x[0] <= b) { b = Math.max(b, x[1]); return; }
            if (a != null) total += b - a;
            a = x[0]; b = x[1];
        });
        return a == null ? 0 : total + b - a;
    }
    function duraciones(lista) { return lista.map(function (x) { return x.minutos; }).filter(function (v) { return v > 0; }).sort(function (a, b) { return a - b; }); }
    function mediana(v) { var n = v.length; return !n ? null : n % 2 ? v[(n - 1) / 2] : (v[n / 2 - 1] + v[n / 2]) / 2; }
    function porParte(fallas) {
        return agrupar(fallas, function (x) { return x.parte; }).map(function (g) {
            var d = duraciones(g.lista);
            return { parte: g.clave, fallas: g.lista.length, s1: g.lista.filter(esS1).length, minutos: minutosUnion(g.lista), masLarga: d.length ? d[d.length - 1] : null };
        }).sort(function (a, b) { return b.minutos - a.minutos || b.fallas - a.fallas || (a.parte < b.parte ? -1 : 1); });
    }
    // Las horas se suman por parte: lo que se encima solo se descuenta dentro de la misma.
    function cifras(fallas, avisos) {
        var partes = porParte(fallas), d = duraciones(fallas);
        return {
            fallas: fallas.length, avisos: avisos.length, partes: partes,
            minutos: partes.reduce(function (t, p) { return t + p.minutos; }, 0),
            s1: fallas.filter(esS1).length, picos: fallas.filter(function (x) { return x.fuente !== 'IM'; }).length,
            mediana: mediana(d), dia: d.filter(function (v) { return v >= 1440; }).length,
            confirmadas: fallas.filter(function (x) { return x.confirmada; }).length,
            porConfirmar: fallas.filter(function (x) { return x.causa === POR_CONFIRMAR; }).length,
            emisores: agrupar(avisos.filter(function (x) { return x.emisor; }), function (x) { return x.emisor; }).length
        };
    }
    function porMes(m) {
        var meses = [], a = +m.desde.slice(0, 4), n = +m.desde.slice(5, 7), fin = m.hasta.slice(0, 7);
        for (var k = m.desde.slice(0, 7); k <= fin && meses.length < 15; k = a + '-' + (n < 10 ? '0' : '') + n) {
            meses.push(k);
            if (++n > 12) { n = 1; a++; }
        }
        return meses.map(function (mes) {
            var de = function (x) { return x.mes === mes; }, c = cifras(m.fallas.filter(de), m.avisosLista.filter(de));
            return { mes: mes, fallas: c.fallas, s1: c.s1, minutos: c.minutos, avisos: c.avisos };
        });
    }
    // Causas con dos fallas o más en la misma parte. Ni los picos ni "Por confirmar" son una causa.
    function repetidas(fallas) {
        return agrupar(fallas.filter(function (x) { return x.causa !== PICO && x.causa !== POR_CONFIRMAR; }),
                       function (x) { return x.causa + '|' + x.parte; })
            .filter(function (g) { return g.lista.length > 1; }).map(function (g) {
                var prb = agrupar(g.lista.filter(function (x) { return x.problem; }), function (x) { return x.problem; });
                return {
                    causa: g.lista[0].causa, parte: g.lista[0].parte, fallas: g.lista.length, s1: g.lista.filter(esS1).length, minutos: minutosUnion(g.lista),
                    ultima: g.lista.map(function (x) { return x.inicio; }).sort().pop(),
                    problem: prb.map(function (p) { return p.clave; }).join(', ')
                };
            }).sort(function (a, b) { return b.fallas - a.fallas || b.minutos - a.minutos || (a.causa + a.parte < b.causa + b.parte ? -1 : 1); });
    }
    // Un renglón por Problem (la base trae uno por categoría).
    function problems(filas) {
        return agrupar(filas, function (r) { return txt(r.Codigo); }).map(function (g) {
            var r = g.lista[0], estado = txt(r.Estado), fecha = txt(r.Solucion).slice(0, 10), corte = txt(r.Corte).slice(0, 10);
            var abierto = ['cerrado', 'cancelado', 'rechazado'].indexOf(estado.toLowerCase()) < 0;
            return {
                codigo: g.clave, tipo: txt(r.Prefijo), estado: estado, creacion: txt(r.Creacion).slice(0, 10), compromiso: fecha, abierto: abierto,
                vencido: abierto && !!fecha && !!corte && fecha < corte, sinFecha: abierto && !fecha, cambios: num(r.CambiosFechaSolucion),
                cierre: txt(r.Cierre).slice(0, 10),
                partes: agrupar(g.lista, function (x) { return txt(x.Parte); }).map(function (p) { return p.clave; }).join(', '),
                categorias: agrupar(g.lista, function (x) { return txt(x.Categoria); }).map(function (p) { return p.clave; })
            };
        }).sort(function (a, b) {
            function o(x) { return !x.abierto ? 3 : x.vencido ? 0 : x.sinFecha ? 1 : 2; }
            return o(a) - o(b) || (a.compromiso < b.compromiso ? -1 : a.compromiso > b.compromiso ? 1 : a.codigo < b.codigo ? -1 : 1);
        });
    }

    /* ------------------------------------------------------------------ el árbol de causas */
    // Causa -> detalle -> parte del eHUB; sin detalle ("Por confirmar") pasa directo a la parte.
    function arbol(fallas) {
        function nodo(clave, lista, niveles) {
            var nd = { clave: clave, nombre: clave, n: lista.length, s1: lista.filter(esS1).length, hijos: [],
                       minutos: porParte(lista).reduce(function (t, p) { return t + p.minutos; }, 0) };
            niveles = niveles.slice();
            while (niveles.length && !lista.some(niveles[0])) niveles.shift();
            if (niveles.length) {
                nd.hijos = agrupar(lista, function (x) { return niveles[0](x) || 'Sin detalle'; })
                    .map(function (g) { return nodo(g.clave, g.lista, niveles.slice(1)); })
                    .sort(function (a, b) { return b.n - a.n || (a.nombre < b.nombre ? -1 : 1); });
            }
            return nd;
        }
        return nodo('Todas las causas', fallas, [function (x) { return x.causa; }, function (x) { return x.detalle; }, function (x) { return x.parte; }]);
    }
    function camino(raiz, ruta) {
        var c = [raiz];
        (ruta || []).every(function (k) {
            var h = c[c.length - 1].hijos.filter(function (x) { return x.clave === k; })[0];
            if (h) c.push(h);
            return !!h;
        });
        return c;
    }

    /* ------------------------------------------------------------------ el modelo */
    // ocultar: Motor.ocultarClaves. QuePaso y Aplicacion son texto escrito a mano.
    function modelo(respuesta, ocultar) {
        if (typeof ocultar !== 'function') throw new Error('AnalisisEhub.modelo necesita la función que tapa contraseñas (Motor.ocultarClaves).');
        var b = respuesta.bloques || {}, p = {};
        objetos(b.parametros).forEach(function (r) { p[r.Clave] = txt(r.Valor); });
        var todos = objetos(b.eventos).map(function (r) {
            var lado = txt(r.Lado) || SIN_CONFIRMAR;
            return {
                clave: txt(r.Clave), fuente: txt(r.Fuente), inicio: txt(r.Inicio).slice(0, 16), t: minuto(txt(r.Inicio)), mes: txt(r.Mes),
                minutos: num(r.Minutos), minutosDe: txt(r.MinutosDe), clase: txt(r.Clase), parte: txt(r.Parte) || 'Sin parte',
                causa: txt(r.Causa) || POR_CONFIRMAR, detalle: txt(r.Detalle), lado: lado, ladoDe: txt(r.LadoDe), confirmada: lado !== SIN_CONFIRMAR,
                quePaso: txt(ocultar(txt(r.QuePaso))), severidad: txt(r.Severidad), aplicacion: txt(ocultar(txt(r.Aplicacion))),
                emisor: txt(ocultar(txt(r.Emisor))), tickets: num(r.Tickets) || 0, tiendas: num(r.Tiendas) || 0, padre: txt(r.TicketPadre), problem: txt(r.Problem),
                transacciones: num(r.Transacciones), sla: txt(r.Sla), rca: txt(r.Rca), doble: num(r.Doble) === 1
            };
        });
        var unicos = todos.filter(function (x) { return !x.doble; });
        var m = {
            servicio: SERVICIO, desde: respuesta.desde, hasta: respuesta.hasta, parametros: p, dobles: todos.length - unicos.length,
            fallas: unicos.filter(function (x) { return x.clase === 'Falla'; }),
            avisosLista: unicos.filter(function (x) { return x.clase !== 'Falla'; }),
            problems: problems(objetos(b.problems))
        };
        m.cifras = cifras(m.fallas, m.avisosLista);
        m.arbol = arbol(m.fallas);
        m.meses = porMes(m);
        m.repetidas = repetidas(m.fallas);
        m.corte = corteMes(m.desde, m.hasta);
        var delMes = function (x) { return x.mes === m.corte.mes; };
        m.cifrasMes = cifras(m.fallas.filter(delMes), m.avisosLista.filter(delMes));
        m.abiertos = m.problems.filter(function (x) { return x.abierto; });
        m.hallazgos = hallazgos(m);
        m.avisos = avisos(m);
        return m;
    }
    function corteMes(desde, hasta) {
        var a = +hasta.slice(0, 4), n = +hasta.slice(5, 7), dia = +hasta.slice(8, 10), mes = hasta.slice(0, 7);
        var ini = desde.slice(0, 7) === mes ? +desde.slice(8, 10) : 1, nombre = MESES_LARGOS[n - 1];
        var completo = ini === 1 && dia === new Date(Date.UTC(a, n, 0)).getUTCDate();
        return { mes: mes, etiqueta: completo ? nombre.charAt(0).toUpperCase() + nombre.slice(1) : 'Del ' + ini + ' al ' + dia + ' de ' + nombre };
    }
    function hallazgos(m) {
        var c = m.cifras, h = [];
        if (!c.fallas) return ['Sin fallas del eHUB en el periodo.'];
        var masVeces = c.partes.slice().sort(function (a, b) { return b.fallas - a.fallas || b.minutos - a.minutos; })[0];
        if (c.s1) {
            var s1 = agrupar(m.fallas.filter(esS1), function (x) { return x.parte; });
            h.push(plural(c.s1, 'falla fue S1', 'fallas fueron S1') + ': ' + s1.map(function (g) { return g.clave + ' (' + g.lista.length + ')'; }).join(', ') + '.');
        }
        if (c.minutos) h.push('La parte con más horas de afectación: ' + c.partes[0].parte + ' (' + horasTxt(c.partes[0].minutos) + ' h). La que más veces falló: ' +
                              masVeces.parte + ' (' + masVeces.fallas + ').');
        var r = m.repetidas[0];
        if (r) h.push('La causa que más se repite: ' + r.causa + ' en ' + r.parte + ', ' + r.fallas + ' fallas' + (r.problem ? ' (' + r.problem + ')' : ', sin Problem ligado') + '.');
        h.push((c.confirmadas ? 'Los Incident managers han capturado de quién fue ' + miles(c.confirmadas) + ' de ' + miles(c.fallas) + ' fallas'
                              : 'Ninguna de las ' + miles(c.fallas) + ' fallas tiene capturado de quién fue') +
               (c.porConfirmar ? ', y ' + miles(c.porConfirmar) + (c.porConfirmar === 1 ? ' tiene' : ' tienen') + ' la causa por confirmar' : '') +
               '. Se captura en Gestión de incidentes, «Causa raíz y atribución».');
        if (m.abiertos.length) {
            var v = m.abiertos.filter(function (x) { return x.vencido; }).length, s = m.abiertos.filter(function (x) { return x.sinFecha; }).length;
            h.push(plural(m.abiertos.length, 'Problem o iniciativa abierta', 'Problems e iniciativas abiertas') + ' sobre las categorías del eHUB: ' +
                   miles(v) + ' con la fecha compromiso vencida y ' + miles(s) + ' sin fecha.');
        }
        return h;
    }
    function avisos(m) {
        var p = m.parametros, a = [];
        if (!p.UltimoCalculo) a.push('El eHUB todavía no se ha calculado en la base (ehub.usp_Recalcular).');
        else {
            if (p.UltimoIntentoEstado === 'error') a.push('El último cálculo falló (' + txt(p.UltimoIntento).slice(0, 16) + '): se ve lo del ' + p.UltimoCalculo.slice(0, 16) + '.');
            // El cálculo es una vez al día: lo de después no está, y un cero parecería un buen día.
            else if (m.hasta > p.UltimoCalculo.slice(0, 10)) a.push('El periodo llega al ' + m.hasta + ' y el eHUB se calculó por última vez el ' + p.UltimoCalculo.slice(0, 16) + '.');
        }
        if (m.dobles) a.push(plural(m.dobles, 'registro del tablero parece', 'registros del tablero parecen') + ' el mismo que uno del Excel de críticos: se cuenta una vez.');
        return a;
    }

    /* ------------------------------------------------------------------ pintar */
    function kpis(m) {
        var c = m.cifras, k = m.cifrasMes, mes = function (t) { return m.corte.etiqueta + ': ' + t; };
        return [
            ['Horas de afectación', horasTxt(c.minutos) + ' h', c.minutos ? 'más: ' + c.partes[0].parte : 'sin fallas con duración', mes(horasTxt(k.minutos) + ' h'), ''],
            ['Fallas', miles(c.fallas), c.picos ? miles(c.picos) + ' sin registro del IM' : 'todas con registro del IM', mes(miles(k.fallas)), ''],
            ['Fallas S1', miles(c.s1), 'de ' + plural(c.fallas, 'falla', 'fallas'), mes(miles(k.s1)), c.s1 ? 'sr' : ''],
            ['Duración típica', duracion(c.mediana), miles(c.dia) + (c.dia === 1 ? ' duró' : ' duraron') + ' 24 h o más', mes(duracion(k.mediana)), ''],
            ['Atribución capturada', c.confirmadas + ' de ' + c.fallas, 'fallas con el lado capturado', mes(k.confirmadas + ' de ' + k.fallas), ''],
            ['Avisos de rechazos', miles(c.avisos), plural(c.emisores, 'banco o emisor', 'bancos o emisores'), mes(miles(k.avisos)), '']
        ];
    }
    function tabla(a, titulo, columnas, filas, nota) {
        return '<div class="an-tabla"><h4>' + a.esc(titulo) + '</h4><div class="scroll-x"><table><thead><tr>' +
            columnas.map(function (c) { return '<th scope="col"' + (c[1] ? ' class="n"' : '') + '>' + a.esc(c[0]) + '</th>'; }).join('') + '</tr></thead><tbody>' +
            (filas.length ? filas.map(function (f) {
                return '<tr>' + f.map(function (v, i) {
                    if (v && v.html != null) return '<td>' + v.html + '</td>';
                    var largo = typeof v === 'string' && v.length > 40;
                    return '<td' + (columnas[i][1] ? ' class="n"' : largo ? ' class="largo"' : '') + '>' + a.esc(typeof v === 'number' ? v.toLocaleString('es-MX') : v) + '</td>';
                }).join('') + '</tr>';
            }).join('') : '<tr><td colspan="' + columnas.length + '" class="vacio">Sin datos.</td></tr>') +
            '</tbody></table></div>' + (nota ? '<p class="nota">' + a.esc(nota) + '</p>' : '') + '</div>';
    }
    function grafica(a, titulo, svg, nota) {
        return '<div class="an-tabla an-grafica"><h4>' + a.esc(titulo) + '</h4>' + svg + (nota ? '<p class="nota">' + a.esc(nota) + '</p>' : '') + '</div>';
    }
    function panelPartes(m, a) {
        var ps = m.cifras.partes, d = ps.map(function (p) {
            return { e: p.parte, v: p.minutos / 60, etq: horasTxt(p.minutos) + ' h',
                     tip: p.parte + '\n' + horasTxt(p.minutos) + ' h de afectación\n' + plural(p.fallas, 'falla', 'fallas') + (p.s1 ? ', ' + p.s1 + ' S1' : '') };
        });
        if (!d.length) return '<p class="nota">Sin fallas en el periodo.</p>';
        return grafica(a, 'Horas de afectación por parte del eHUB', a.horizontales(d, { ancho: a.ancho(), titulo: 'Horas de afectación por parte del eHUB', derecha: 76 })) +
            tabla(a, 'Por parte', [['Parte del eHUB'], ['Horas', 1], ['Fallas', 1], ['S1', 1], ['La más larga', 1]],
                  ps.map(function (p) { return [p.parte, horas(p.minutos), p.fallas, p.s1, duracion(p.masLarga)]; }),
                  'De que empieza a que termina cada falla. Una falla parcial (un banco o un servicio) cuenta completa para su parte, y las de una misma parte ' +
                  'que se enciman se cuentan una vez. En los picos sin registro, del primer al último ticket. Todavía no hay una meta de disponibilidad acordada.');
    }
    function panelMes(m, a) {
        var W = a.ancho() > 900 ? Math.floor((a.ancho() - 16) / 2) : a.ancho(), ult = [m.meses.length - 1];
        function serie(v, etq, que) {
            return m.meses.map(function (x) {
                return { e: MESES[+x.mes.slice(5) - 1] + ' ' + x.mes.slice(2, 4), v: v(x), etq: etq(x), tip: x.mes + '\n' + etq(x) + ' ' + que };
            });
        }
        var fa = serie(function (x) { return x.fallas; }, function (x) { return miles(x.fallas); }, 'fallas');
        var ho = serie(function (x) { return x.minutos / 60; }, function (x) { return horasTxt(x.minutos); }, 'horas');
        return '<div class="an-graficas">' + grafica(a, 'Fallas por mes', a.columnas(fa, { ancho: W, titulo: 'Fallas por mes', etiquetar: ult })) +
            grafica(a, 'Horas de afectación por mes', a.columnas(ho, { ancho: W, titulo: 'Horas de afectación por mes', etiquetar: ult })) + '</div>' +
            tabla(a, 'Mes a mes', [['Mes'], ['Fallas', 1], ['S1', 1], ['Horas', 1], ['Avisos de rechazos', 1]],
                  m.meses.map(function (x) { return [x.mes, x.fallas, x.s1, horas(x.minutos), x.avisos]; }),
                  'Una falla cuenta en el mes en que empezó, con todas sus horas.');
    }
    function panelCausas(m, ruta, a) {
        var c = camino(m.arbol, ruta), nd = c[c.length - 1], total = nd.n || 1;
        var h = '<nav class="an-migas" aria-label="Nivel del zoom">' + c.map(function (x, i) {
            var r = JSON.stringify(c.slice(1, i + 1).map(function (y) { return y.clave; }));
            return (i ? '<span aria-hidden="true">›</span>' : '') + (i === c.length - 1 ? '<b aria-current="true">' + a.esc(x.nombre) + '</b>'
                : '<button type="button" class="an-miga" data-ma-hoja="Causas" data-ma-ruta="' + a.esc(r) + '">' + a.esc(x.nombre) + '</button>');
        }).join('') + '</nav>';
        if (!nd.hijos.length) return h + '<p class="nota">' + (c.length === 1 ? 'Sin fallas en el periodo.' : 'Este nivel no se abre más.') + '</p>';
        var titulo = c.length === 1 ? 'Fallas por causa' : nd.nombre;
        var d = nd.hijos.map(function (x) {
            return { e: x.nombre, v: x.n, etq: miles(x.n) + ' (' + pct(x.n, total) + ')', apagada: x.clave === POR_CONFIRMAR || x.clave === 'Sin detalle',
                     zoom: x.hijos.length ? x.clave : null,
                     tip: x.nombre + '\n' + plural(x.n, 'falla', 'fallas') + ' (' + pct(x.n, total) + ')' + (x.s1 ? ', ' + x.s1 + ' S1' : '') + '\n' + horasTxt(x.minutos) + ' horas' +
                          (x.hijos.length ? '\nClic para ver el siguiente nivel' : '') };
        });
        return h + grafica(a, titulo, a.horizontales(d, { ancho: a.ancho(), titulo: titulo, derecha: 96 }),
                           'Clic en una barra o en el nombre para abrir el siguiente nivel: la causa, su detalle y la parte del eHUB.') +
            tabla(a, 'El detalle de este nivel', [['Causa'], ['Fallas', 1], ['%', 1], ['S1', 1], ['Horas', 1]], nd.hijos.map(function (x) {
                return [x.hijos.length ? { html: '<button type="button" class="an-zoom" data-ma-hoja="Causas" data-ma-zoom="' + a.esc(x.clave) + '">' + a.esc(x.nombre) + '</button>' } : x.nombre,
                        x.n, pct(x.n, total), x.s1, horas(x.minutos)];
            }), 'La causa sale de lo que dice el registro del incidente. En gris, «Por confirmar»: falta documentar la causa raíz o de quién fue; lo capturan los ' +
                'Incident managers en Gestión de incidentes, «Causa raíz y atribución».');
    }
    function panelAcciones(m, a) {
        return tabla(a, 'Causas que se repiten', [['Causa'], ['Parte del eHUB'], ['Fallas', 1], ['S1', 1], ['Horas', 1], ['La última'], ['Problem']],
                     m.repetidas.map(function (r) { return [r.causa, r.parte, r.fallas, r.s1, horas(r.minutos), r.ultima, r.problem || 'Sin Problem ligado']; }),
                     'Dos fallas o más con la misma causa en la misma parte, sin los picos ni lo que está por confirmar. El Problem es el que trae el registro del incidente.') +
            tabla(a, 'Problems e iniciativas abiertas', [['Código'], ['Estado'], ['Parte del eHUB'], ['Compromiso'], ['Vencido'], ['Cambios de fecha', 1]],
                  m.abiertos.map(function (p) { return [p.codigo, p.estado, p.partes, p.compromiso || 'Sin fecha', p.vencido ? 'Sí' : p.sinFecha ? '—' : 'No', p.cambios == null ? '—' : p.cambios]; }),
                  'Los que apuntan a una categoría del eHUB, a la fecha del último cálculo; no dependen del periodo ni quieren decir que resuelvan una falla de esta lista.');
    }
    var COL_FALLA = [['Inicio'], ['Registro'], ['Sev.'], ['Parte del eHUB'], ['Duración', 1], ['Causa'], ['Detalle'], ['De quién fue'], ['Tickets', 1], ['Problem']];
    function filaFalla(x) {
        return [x.inicio, x.fuente === 'IM' ? x.clave : 'Solo tickets', x.severidad || '—', x.parte, duracion(x.minutos), x.causa, x.detalle || '—',
                x.lado + (x.ladoDe === 'Capturada' ? ' (capturada, sin confirmar)' : ''), x.tickets, x.problem || '—'];
    }
    function recientes(l) { return l.slice().sort(function (a, b) { return a.inicio < b.inicio ? 1 : a.inicio > b.inicio ? -1 : 0; }); }
    var NOTA_LADO = '«De quién fue» solo sale cuando lo capturaron los Incident managers.';
    function panelAvisos(m, a) {
        var g = agrupar(m.avisosLista, function (x) { return x.emisor || 'Sin emisor'; }).sort(function (x, y) { return y.lista.length - x.lista.length || (x.clave < y.clave ? -1 : 1); });
        var MAX = 15, d = g.slice(0, MAX).map(function (x) {
            return { e: x.clave, v: x.lista.length, etq: miles(x.lista.length), tip: x.clave + '\n' + plural(x.lista.length, 'aviso', 'avisos') };
        });
        if (!d.length) return '<p class="nota">Sin avisos de rechazos en el periodo.</p>';
        return grafica(a, 'Avisos por banco o emisor', a.horizontales(d, { ancho: a.ancho(), titulo: 'Avisos por banco o emisor' }),
                       (g.length > MAX ? 'Los primeros ' + MAX + ' de ' + g.length + '. ' : '') + 'De quién hablaba el aviso; no dice de quién fue.') +
            tabla(a, 'Todos los avisos', [['Inicio'], ['Registro'], ['Banco o emisor'], ['Parte del eHUB'], ['Tickets', 1]],
                  recientes(m.avisosLista).map(function (x) { return [x.inicio, x.clave, x.emisor || '—', x.parte, x.tickets]; }),
                  'Registros informativos de rechazos o declinaciones. No cuentan como fallas ni en las horas de afectación.');
    }
    function panel(m, hoja, ruta, a) {
        if (hoja === 'Partes') return panelPartes(m, a);
        if (hoja === 'Mes') return panelMes(m, a);
        if (hoja === 'Causas') return panelCausas(m, (ruta || {}).Causas, a);
        if (hoja === 'Acciones') return panelAcciones(m, a);
        if (hoja === 'S1') return tabla(a, 'Las fallas S1', COL_FALLA, recientes(m.fallas.filter(esS1)).map(filaFalla), NOTA_LADO);
        if (hoja === 'Fallas') return tabla(a, 'Todas las fallas, de la más reciente', COL_FALLA, recientes(m.fallas).map(filaFalla), NOTA_LADO);
        if (hoja === 'Avisos') return panelAvisos(m, a);
        return '';
    }

    /* ------------------------------------------------------------------ Excel */
    function armarLibro(m, ExcelJS) {
        var wb = new ExcelJS.Workbook();
        function hoja(nombre, enc, filas) {
            var ws = wb.addWorksheet(nombre);
            ws.addRow(enc).font = { bold: true };
            filas.forEach(function (f) { ws.addRow(f); });
            ws.columns.forEach(function (c, i) { c.width = Math.min(60, Math.max(12, String(enc[i]).length + 4)); });
            if (filas.length) ws.autoFilter = { from: { row: 1, column: 1 }, to: { row: 1, column: enc.length } };
        }
        function hrs(min) { return min == null ? null : Math.round(min / 6) / 10; }
        var r = wb.addWorksheet('Resumen');
        r.addRow(['eHUB · del ' + m.desde + ' al ' + m.hasta]).font = { bold: true };
        r.addRow(['Calculado el ' + (m.parametros.UltimoCalculo || '—')]);
        r.addRow([]);
        r.addRow(['', 'Periodo', '', m.corte.etiqueta]).font = { bold: true };
        kpis(m).forEach(function (k) { r.addRow([k[0], k[1], k[2], k[3].slice(m.corte.etiqueta.length + 2)]); });
        r.addRow([]);
        r.addRow(['Hallazgos']).font = { bold: true };
        m.hallazgos.concat(m.avisos).forEach(function (h) { r.addRow([h]); });
        [30, 14, 44, 22].forEach(function (w, i) { r.getColumn(i + 1).width = w; });
        hoja('Por parte', ['Parte del eHUB', 'Horas', 'Fallas', 'S1', 'La más larga (h)'], m.cifras.partes.map(function (p) { return [p.parte, hrs(p.minutos), p.fallas, p.s1, hrs(p.masLarga)]; }));
        hoja('Por mes', ['Mes', 'Fallas', 'S1', 'Horas', 'Avisos de rechazos'], m.meses.map(function (x) { return [x.mes, x.fallas, x.s1, hrs(x.minutos), x.avisos]; }));
        var causas = [];
        m.arbol.hijos.forEach(function (c) {
            agrupar(m.fallas.filter(function (x) { return x.causa === c.clave; }), function (x) { return JSON.stringify([x.detalle, x.parte]); }).forEach(function (g) {
                var x = g.lista[0];
                causas.push([x.causa, x.detalle, x.parte, g.lista.length, g.lista.filter(esS1).length, hrs(minutosUnion(g.lista))]);
            });
        });
        hoja('Causas', ['Causa', 'Detalle', 'Parte del eHUB', 'Fallas', 'S1', 'Horas'], causas);
        hoja('Causas que se repiten', ['Causa', 'Parte del eHUB', 'Fallas', 'S1', 'Horas', 'La última', 'Problem'],
             m.repetidas.map(function (x) { return [x.causa, x.parte, x.fallas, x.s1, hrs(x.minutos), x.ultima, x.problem]; }));
        hoja('Problems', ['Código', 'Tipo', 'Estado', 'Abierto', 'Parte del eHUB', 'Creación', 'Compromiso', 'Vencido', 'Cambios de fecha', 'Cierre', 'Categorías'],
             m.problems.map(function (p) {
                 return [p.codigo, p.tipo, p.estado, p.abierto ? 'Sí' : 'No', p.partes, p.creacion, p.compromiso, p.vencido ? 'Sí' : 'No', p.cambios, p.cierre, p.categorias.join('; ')];
             }));
        hoja('Fallas', ['Inicio', 'Registro', 'Severidad', 'Parte del eHUB', 'Aplicación', 'Minutos', 'Causa', 'Detalle', 'De quién fue', 'Atribución', 'Qué pasó', 'Tickets', 'Tiendas',
                        'Ticket padre', 'Problem', 'Transacciones', 'SLA', 'RCA'],
             recientes(m.fallas).map(function (x) {
                 return [x.inicio, x.fuente === 'IM' ? x.clave : 'Solo tickets', x.severidad, x.parte, x.aplicacion, x.minutos, x.causa, x.detalle, x.lado,
                         x.ladoDe === 'Confirmada' ? 'Confirmada' : x.ladoDe === 'Capturada' ? 'Capturada, sin confirmar' : '', x.quePaso,
                         x.tickets, x.tiendas, x.padre, x.problem, x.transacciones, SLA[x.sla] || x.sla, RCA[x.rca] || x.rca];
             }));
        hoja('Avisos de rechazos', ['Inicio', 'Registro', 'Banco o emisor', 'Parte del eHUB', 'Tickets', 'Tiendas'],
             recientes(m.avisosLista).map(function (x) { return [x.inicio, x.clave, x.emisor, x.parte, x.tickets, x.tiendas]; }));
        return wb;
    }

    return { SERVICIO: SERVICIO, HOJAS: HOJAS, POR_CONFIRMAR: POR_CONFIRMAR, SIN_CONFIRMAR: SIN_CONFIRMAR, minutosUnion: minutosUnion,
             modelo: modelo, kpis: kpis, panel: panel, armarLibro: armarLibro };
});
