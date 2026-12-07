// Genera los casos de paridad entre Motor.ocultarClaves (analisis/motor.js, la
// autoridad) y App_Code/OcultarClaves.cs: [[entrada, salida de motor.js], ...]
// en el archivo que se le pase. La comparacion la hace
// tools/tests/OcultarClavesParidadSmoke.cs.
//
//   node tools/tests/OcultarClavesParidad.js <salida.json>
//
// Casos: los de MotorOcultarClavesSmoke.js y textos generados con semilla fija
// (siempre los mismos) que mezclan etiquetas, separadores y valores, incluidos
// los caracteres en que los motores de expresiones de JavaScript y .NET
// difieren: espacios Unicode (NBSP, U+0085, U+FEFF, U+180E), signo Kelvin,
// s larga, I con punto y letras acentuadas.
'use strict';
const fs = require('fs');
const path = require('path');
const Motor = require(path.join(__dirname, '..', '..', 'analisis', 'motor.js'));

const salida = process.argv[2];
if (!salida) { console.error('uso: node OcultarClavesParidad.js <salida.json>'); process.exit(2); }

const c = String.fromCharCode;
const NBSP = c(0xA0), NEL = c(0x85), BOM = c(0xFEFF), MONGOL = c(0x180E), EM = c(0x2003), IDEO = c(0x3000);
const KELVIN = c(0x212A), S_LARGA = c(0x17F), I_PUNTO = c(0x130), ENIE = c(0xF1), ENIE_M = c(0xD1);

const fijos = [
  'Tu contraseña nueva: Abc123! gracias', 'contrasena: Abc123!', 'Clave temporal Sap#2026 vigente 24 h',
  'temporary password: Abc123!', 'usuario=jperez pwd=Qw3rty', 'passwd: hunter2', 'client secret: 8Q~abcDEF.ghi',
  'secreto: Abc123', 'passwords: Abc123', 'contraseñas: Abc123', 'CONTRASEÑA: Abc123!', 'PassWord:Abc123!',
  'PWD =Abc123', 'Contraseña: Abc123!, y listo', '(password: Abc123)',
  'Usuario jperez contraseña: Abc123! y clave temporal: Xy9-77 para SAP', 'contraseña contraseña: Abc123',
  'Se restablece la contraseña del usuario en el portal.', 'Solicita cambio de contraseña de red', 'Olvido su contraseña.',
  'La clave del sitio es la de siempre', 'Secretaria de la tienda reporta falla', 'secretaria: Maria Lopez',
  'Secretario(a) de finanzas', 'autoclave: 5 piezas',
  'Ticket INC-2026-123456 del 2026-10-12 10:30, tienda 5549, CEDIS Salinas Victoria', 'Estado: Resuelta; Prioridad: Alta; SLA: 8 h', '',
];

const etiquetas = ['contraseña', 'Contraseña', 'CONTRASEÑA', 'contrasena', 'contraseñas', 'contraseña temporal', 'contraseña nueva',
  'contraseña  nueva', 'contrase' + ENIE_M + 'a', 'clave', 'Clave', 'CLAVES', 'clave temporal', 'clave Temporal', 'password', 'Password',
  'PASSWORDS', 'passwd', 'pwd', 'PWD', 'secreto', 'secretos', 'secret', 'Secrets', 'secretaria', 'autoclave', 'passworda',
  'pasword', S_LARGA + 'ecret', 'pa' + S_LARGA + S_LARGA + 'word', 'clave' + KELVIN, 'contraseña' + ENIE];
const separadores = ['', ' ', ':', ': ', ' : ', '=', ' =', '= ', '  ', '\t', '\n', '\r\n', NBSP, EM, IDEO, NEL, BOM, MONGOL,
  ':=', '::', ' ' + NBSP + ':', '\v', '\f'];
const valores = ['Abc123', 'hunter', 'Sap#2026', '8Q~abc.def', 'abc,', 'María', 'x', '123', 'contraseña', 'clave', 'Password1',
  ENIE + 'and' + c(0xFA), KELVIN + 'elvin', I_PUNTO + 'stanbul', 'a;b', '.', '', 'secretaria', 'Clave2', 'ÁÉÍÓÚ', 'abc-def',
  'zz' + NEL + 'x', 'q' + BOM + 'w', 'Ü'];
const antes = ['', ' ', 'x', 'á', ENIE_M, '(', '1', '_', KELVIN, S_LARGA, I_PUNTO, NBSP, '-', 'Mi ', 'usuario jperez '];
const despues = ['', ' fin', ', y listo', '\n', 'á', '!', ' ' + NBSP + 'x', '.'];

// mulberry32: pseudoaleatorio con semilla fija, para que los casos no cambien.
let semilla = 20261207;
function azar() {
  semilla |= 0; semilla = semilla + 0x6D2B79F5 | 0;
  let t = Math.imul(semilla ^ semilla >>> 15, 1 | semilla);
  t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t;
  return ((t ^ t >>> 14) >>> 0) / 4294967296;
}
const uno = (lista) => lista[Math.floor(azar() * lista.length)];

const casos = fijos.slice();
for (let i = 0; i < 20000; i++) {
  let s = '';
  const partes = 1 + Math.floor(azar() * 3);
  for (let j = 0; j < partes; j++) s += uno(antes) + uno(etiquetas) + uno(separadores) + uno(valores) + uno(despues);
  casos.push(s);
}

const pares = casos.map((s) => [s, Motor.ocultarClaves(s)]);
fs.writeFileSync(salida, JSON.stringify(pares), 'utf8');
const tapados = pares.filter((p) => p[0] !== p[1]).length;
console.log('casos ' + pares.length + ' (' + tapados + ' con algo tapado) -> ' + salida);
