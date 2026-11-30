// tools/tests/TecnicosSql48Smoke.js - revision ESTATICA de
// sql/48_tecnicos_filtros_org.sql y su rollback. NO forma parte del sitio.
//
// No ejecuta SQL ni se conecta a ninguna base: lee los dos scripts como texto.
// Por eso no prueba que los SP filtren bien (eso solo se ve en QA, con las
// comprobaciones a-e que trae el propio script); prueba que el cambio es el
// que dice ser:
//   Q1  cada SP de sql/48 es el cuerpo del rollback (el de antes) con SOLO
//       tres parametros mas y el FROM cambiado; nada mas;
//   Q2  los cuatro SP (y el Detalle con y sin sql/47) leen de la misma
//       funcion con los mismos tres parametros;
//   Q3  la funcion solo filtra (sin JOIN), con las columnas de la vista y el
//       criterio de C1 / Grupo / Lider de dbo.tvf_CorreoQARE_Base (sql/16);
//   Q4  los hashes de pre/postcondicion son los de esos cuerpos, y los
//       "antes" de KPIs y Detalle son los "despues" de sql/46 y sql/47;
//   Q5  salvaguardas: aprobacion 48/48R, un solo lote con transaccion,
//       comprobaciones a-e antes del COMMIT, rollback que revisa dependencias.
//
//   node tools\tests\TecnicosSql48Smoke.js   # PASS/FAIL por caso, sale 0 si todo paso
'use strict';
var fs = require('fs');
var path = require('path');
var crypto = require('crypto');

var raiz = path.join(__dirname, '..', '..');
function leer(rel) { return fs.readFileSync(path.join(raiz, rel), 'utf8').replace(/^﻿/, '').replace(/\r\n/g, '\n'); }

var fallos = 0;
function Check(caso, esperado, obtenido) {
  var e = JSON.stringify(esperado), o = JSON.stringify(obtenido);
  var ok = e === o;
  if (!ok) fallos++;
  console.log((ok ? 'PASS  ' : 'FAIL  ') + caso + (ok ? '' : '  esperado=' + e + '  obtenido=' + o));
}

var ida = leer('sql/48_tecnicos_filtros_org.sql');
var vuelta = leer('sql/48_tecnicos_filtros_org_rollback.sql');

// DECLARE @ddl_x nvarchar(max) = N'...'; -> { x: texto sin escapar }
function cuerpos(sql) {
  var re = /DECLARE @ddl_(\w+) nvarchar\(max\) = N'((?:[^']|'')*)';/g, m, salida = {};
  while ((m = re.exec(sql))) salida[m[1]] = m[2].replace(/''/g, "'");
  return salida;
}
var nuevo = cuerpos(ida), viejo = cuerpos(vuelta);
var SPS = ['kpis', 'tec', 'pat', 'det46', 'det47'];
Check('cuerpos presentes', [SPS.concat('tvf').sort(), SPS.slice().sort()], [Object.keys(nuevo).sort(), Object.keys(viejo).sort()]);

// --- Q1: solo parametros + FROM ---------------------------------------------------
var PARAMS = [
  '    -- Filtros del tablero (sql/48): Servicio (C1), Grupo y Lider como listas',
  '    -- separadas por comas, con el criterio de los SP QARE. NULL o vacio = sin',
  '    -- filtro: quien no los manda recibe exactamente lo mismo que antes.',
  '    @C1      NVARCHAR(MAX) = NULL,',
  '    @Grupos  NVARCHAR(MAX) = NULL,',
  '    @Lideres NVARCHAR(MAX) = NULL'];
function esperado(antes) {
  var l = antes.split('\n');
  var i = l.findIndex(function (x) { return x.trim() === 'AS'; });
  l[i - 1] = l[i - 1].replace(/\s+$/, '') + ',';
  Array.prototype.splice.apply(l, [i, 0].concat(PARAMS));
  return l.join('\n').replace('FROM dbo.vw_QARE_CalidadCaptura', 'FROM dbo.tvf_QARE_CalidadCaptura(@C1, @Grupos, @Lideres)');
}
SPS.forEach(function (k) {
  Check('Q1 ' + k + ': sql/48 = antes + 3 parametros + FROM', true, esperado(viejo[k]) === nuevo[k]);
});

// --- Q2: misma fuente y mismos parametros -----------------------------------------
SPS.forEach(function (k) {
  var c = nuevo[k];
  Check('Q2 ' + k + ': una sola lectura, de la funcion', [1, 0, 0],
    [(c.match(/FROM dbo\.tvf_QARE_CalidadCaptura\(@C1, @Grupos, @Lideres\)/g) || []).length,
     (c.match(/dbo\.vw_QARE_CalidadCaptura/g) || []).length,
     (c.match(/\bJOIN\b/gi) || []).length - (viejo[k].match(/\bJOIN\b/gi) || []).length]);
});

// --- Q3: la funcion ---------------------------------------------------------------
var tvf = nuevo.tvf;
// Desde RETURN (sin el comentario de cabecera, que menciona JOIN).
var cuerpoTvf = tvf.slice(tvf.indexOf('\nRETURN\n'));
Check('Q3 la funcion no hace JOIN (no puede duplicar filas)', false, /\bJOIN\b/i.test(cuerpoTvf));
Check('Q3 lee solo la vista', ['FROM dbo.vw_QARE_CalidadCaptura AS v'], cuerpoTvf.match(/FROM dbo\.vw_QARE_CalidadCaptura AS v/g));

// Columnas de la vista: las de su cuerpo en sql/46 (el que esta en QA).
var vista = leer('sql/46_qare_correcciones_detalle_vista_kpis.sql');
vista = vista.slice(vista.indexOf('ALTER VIEW [dbo].[vw_QARE_CalidadCaptura]'));
vista = vista.slice(0, vista.indexOf('\nFROM dbo.vw_CorreoQARECierre_Base AS t'));
var colsVista = (vista.match(/^\s{4}(?:[a-z]+\.(\w+)|END AS (\w+)),?\s*$/gm) || [])
  .map(function (l) { var m = /(?:[a-z]+\.(\w+)|END AS (\w+))/.exec(l); return m[1] || m[2]; });
var colsTvf = (cuerpoTvf.slice(0, cuerpoTvf.indexOf('FROM')).match(/v\.(\w+)/g) || []).map(function (c) { return c.slice(2); });
Check('Q3 columnas = las de la vista, en su orden (' + colsVista.length + ')', colsVista, colsTvf);

var s16 = leer('sql/16_qare_filtros_org.sql');
var CRITERIO = [
  "ISNULL(dbo.fn_CorreoBacklog_CategoriaC1(", "N''Sin categoria''",
  "COALESCE(NULLIF(LTRIM(RTRIM(lg.Lider)), N''''), N''Sin Torre'')",
  "dbo.fn_CorreoBacklog_SplitList(@C1)", "dbo.fn_CorreoBacklog_SplitList(@Grupos)", "dbo.fn_CorreoBacklog_SplitList(@Lideres)",
  "NULLIF(LTRIM(RTRIM(@C1)), N'''')      IS NULL", "lg.Grupo = q.Grupo"];
Check('Q3 sql/16 usa ese criterio (referencia)', CRITERIO.map(function () { return true; }),
  CRITERIO.map(function (t) { return s16.indexOf(t) >= 0; }));
var MISMO = [
  "ISNULL(dbo.fn_CorreoBacklog_CategoriaC1(v.Categoria), N'Sin categoria')",
  "COALESCE(NULLIF(LTRIM(RTRIM(lg.Lider)), N''), N'Sin Torre')",
  "IN (SELECT Valor FROM dbo.fn_CorreoBacklog_SplitList(@C1))",
  "v.Grupo IN (SELECT Valor FROM dbo.fn_CorreoBacklog_SplitList(@Grupos))",
  "IN (SELECT Valor FROM dbo.fn_CorreoBacklog_SplitList(@Lideres))",
  "NULLIF(LTRIM(RTRIM(@C1)), N'') IS NULL", "NULLIF(LTRIM(RTRIM(@Grupos)), N'') IS NULL",
  "NULLIF(LTRIM(RTRIM(@Lideres)), N'') IS NULL",
  "lg.Grupo = v.Grupo",
  // Grupo sin fila en CatLiderGrupo (o NULL) = 'Sin Torre', como el LEFT JOIN de sql/16.
  "NOT EXISTS (SELECT 1 FROM dbo.CatLiderGrupo AS lg WHERE lg.Grupo = v.Grupo)\n               AND N'Sin Torre' IN"];
Check('Q3 la funcion aplica el mismo criterio', MISMO.map(function () { return true; }),
  MISMO.map(function (t) { return cuerpoTvf.indexOf(t) >= 0; }));

// --- Q4: hashes -------------------------------------------------------------------
// HASHBYTES('SHA2_256', OBJECT_DEFINITION sin espacios/tab/CR/LF) sobre nvarchar = UTF-16LE.
function hash(t) {
  return '0x' + crypto.createHash('sha256').update(Buffer.from(t.replace(/[ \t\r\n]/g, ''), 'utf16le')).digest('hex').toUpperCase();
}
// Un ALTER queda guardado como CREATE.
function guardado(t) { return t.replace(/^ALTER /, 'CREATE '); }
function hashDeclarado(sql, etiqueta) {
  var m = new RegExp('\\n\\s+' + etiqueta + '\\s+(0x[0-9A-F]{64})').exec(sql);
  return m ? m[1] : null;
}
var cab = ida.slice(0, ida.indexOf('*/'));
var antesCab = cab.slice(cab.indexOf('Antes'), cab.indexOf('Despues'));
var despuesCab = cab.slice(cab.indexOf('Despues'));
function dos(texto, etiqueta) {
  var m = new RegExp(etiqueta + '\\s+(0x[0-9A-F]{64})[^\\n]*\\n\\s+(0x[0-9A-F]{64})').exec(texto);
  return m ? [m[1], m[2]] : null;
}
Check('Q4 hashes de despues = los cuerpos de sql/48',
  [hash(guardado(nuevo.kpis)), hash(guardado(nuevo.tec)), hash(guardado(nuevo.pat)), hash(guardado(nuevo.det46)), hash(guardado(nuevo.det47)), hash(tvf)],
  [hashDeclarado(despuesCab, 'KPIs'), hashDeclarado(despuesCab, 'Tecnicos'), hashDeclarado(despuesCab, 'Patrones')]
    .concat(dos(despuesCab, 'Detalle') || [null, null]).concat([hashDeclarado(despuesCab, 'tvf')]));
Check('Q4 hashes de antes = los cuerpos del rollback',
  [hash(guardado(viejo.kpis)), hash(guardado(viejo.tec)), hash(guardado(viejo.pat)), hash(guardado(viejo.det46)), hash(guardado(viejo.det47))],
  [hashDeclarado(antesCab, 'KPIs'), hashDeclarado(antesCab, 'Tecnicos'), hashDeclarado(antesCab, 'Patrones')]
    .concat(dos(antesCab, 'Detalle') || [null, null]));
var s46 = leer('sql/46_qare_correcciones_detalle_vista_kpis.sql'), s47 = leer('sql/47_qare_detalle_tipo_clasificacion.sql');
Check('Q4 KPIs y Detalle de antes = lo que dejan sql/46 y sql/47', [true, true, true],
  [s46.indexOf(hash(guardado(viejo.kpis))) >= 0, s46.indexOf(hash(guardado(viejo.det46))) >= 0, s47.indexOf(hash(guardado(viejo.det47))) >= 0]);
Check('Q4 cada hash del encabezado se usa en el cuerpo del script', true,
  (cab.match(/0x[0-9A-F]{64}/g) || []).every(function (h) { return ida.split(h).length > 2; }));

// --- Q5: salvaguardas --------------------------------------------------------------
function lotes(sql) { return (sql.match(/^GO\s*$/gm) || []).length; }
Check('Q5 aprobacion 48 / 48R', [true, true],
  [/aprobar_migracion'\)\), N''\) <> N'48'\)/.test(ida), /aprobar_migracion'\)\), N''\) <> N'48R'\)/.test(vuelta)]);
Check('Q5 un solo GO (aprobacion) y luego un lote con su transaccion', [1, 1], [lotes(ida), lotes(vuelta)]);
Check('Q5 sin CREATE OR ALTER (cambia el texto guardado)', false, /CREATE OR ALTER/i.test(ida + vuelta));
Check('Q5 comprobaciones a-e antes del COMMIT', true,
  ['a. KPIs sin filtros cambio', 'b. la funcion sin filtros', 'c. mismo criterio que QARE: Lider', 'c. mismo criterio que QARE: Servicio (C1)',
   'c. mismo criterio que QARE: Grupo', 'd. dos lideres', 'd. C1 + Lider', 'd. C1 + Grupo + Lider', 'e. los SP filtrados no cuadran']
    .every(function (t) { var i = ida.indexOf(t); return i > 0 && i < ida.indexOf('COMMIT TRANSACTION'); }));
Check('Q5 si algo falla, ROLLBACK', true, /IF @falla IS NOT NULL\nBEGIN\n    ROLLBACK TRANSACTION;/.test(ida));
Check('Q5 el rollback revisa dependencias y borra la funcion', [true, true],
  [/sys\.sql_expression_dependencies[\s\S]*tvf_QARE_CalidadCaptura/.test(vuelta), /DROP FUNCTION dbo\.tvf_QARE_CalidadCaptura;/.test(vuelta)]);
Check('Q5 no toca tablas ni catalogos', false, /\b(INSERT\s+(INTO\s+)?dbo\.|UPDATE\s+dbo\.|DELETE\s+(FROM\s+)?dbo\.|ALTER TABLE|DROP TABLE dbo\.)/i.test(ida + vuelta));

console.log('');
console.log(fallos === 0 ? 'TODO OK' : fallos + ' FALLOS');
process.exit(fallos === 0 ? 0 : 1);
