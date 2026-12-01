// tools/tests/SoriaExperienciaSmoke.js - tarjeta "Tickets atendidos por
// Soria" de Experiencia: parametros que se le mandan a
// handlers/experiencia_soria.ashx (dbo.usp_Soria_KPIs) y el formato del
// tiempo promedio del pie.
//
// Recorta el bloque "=== SORIA ===" del propio experiencia.js.
//
// Como correrla (desde la raiz del repositorio):
//   node tools\tests\SoriaExperienciaSmoke.js   # sale 0 si todo paso
'use strict';
var fs = require('fs');
var path = require('path');

var fuente = fs.readFileSync(path.join(__dirname, '..', '..', 'experiencia', 'experiencia.js'), 'utf8');
var m = /\/\* === SORIA \(inicio\) === \*\/([\s\S]*?)\/\* === SORIA \(fin\) === \*\//.exec(fuente);
if (!m) { console.log('FAIL  no se encontro el bloque SORIA'); process.exit(1); }
var S = (new Function(m[1] + '; return {parametrosSoria: parametrosSoria, duracionSoria: duracionSoria};'))();

var fallos = 0;
function Check(caso, esperado, obtenido) {
  var ok = JSON.stringify(esperado) === JSON.stringify(obtenido);
  if (!ok) fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '  esperado=' + JSON.stringify(esperado) +
    '  obtenido=' + JSON.stringify(obtenido)));
}

// Parametros: SLOT siempre el 0; Mes = P.mes_actual de P.anio como aaaa-mm
// (@Mes CHAR(7) del SP).
Check('slot -> SLOT 0', { modo: 'slot', slot: '0' }, S.parametrosSoria('slot', 2026, 9));
Check('mes 9 -> 2026-09', { modo: 'mes', mes: '2026-09' }, S.parametrosSoria('mes', 2026, 9));
Check('mes 12 -> 2026-12', { modo: 'mes', mes: '2026-12' }, S.parametrosSoria('mes', '2026', '12'));
Check('mes 0 invalido', null, S.parametrosSoria('mes', 2026, 0));
Check('mes 13 invalido', null, S.parametrosSoria('mes', 2026, 13));
Check('mes sin anio invalido', null, S.parametrosSoria('mes', undefined, 9));

// Duracion: null no es 0 (AVG sin tickets).
Check('null -> null', null, S.duracionSoria(null));
Check('vacio -> null', null, S.duracionSoria(''));
Check('0 s', '0 s', S.duracionSoria(0));
Check('65.09 -> 1 min 5 s', '1 min 5 s', S.duracionSoria(65.09));
Check('59.6 -> 1 min', '1 min', S.duracionSoria(59.6));
Check('45 s', '45 s', S.duracionSoria('45'));
Check('3600 -> 1 h', '1 h', S.duracionSoria(3600));
Check('7380 -> 2 h 3 min', '2 h 3 min', S.duracionSoria(7380));

console.log(fallos ? '\n' + fallos + ' FALLO(S)' : '\nTODO PASO');
process.exit(fallos ? 1 : 0);
