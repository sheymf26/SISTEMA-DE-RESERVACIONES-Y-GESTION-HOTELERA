// Revisa que cada texto que la app traduce tenga su versión en inglés (src/app/core/i18n/en.ts)
// Uso: npm run i18n:revisar   (sale con código 1 si falta alguna traducción)
import { readdirSync, readFileSync } from 'node:fs';
import { join, relative } from 'node:path';

const raiz = join(import.meta.dirname, '..', 'src', 'app');

// Claves de los diccionarios: líneas  'texto en español': 'English',
const EN = {};
for (const archivo of ['en.ts', 'en-servidor.ts'])
  for (const m of readFileSync(join(raiz, 'core', 'i18n', archivo), 'utf8').matchAll(/^\s*'((?:[^'\\]|\\.)*)':/gm))
    EN[m[1].replace(/\\'/g, "'")] = true;
const archivos = [];
(function recorrer(dir) {
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const ruta = join(dir, e.name);
    if (e.isDirectory()) recorrer(ruta);
    else if (/\.(ts|html)$/.test(e.name) && !e.name.endsWith('.spec.ts') && !ruta.includes(join('core', 'i18n'))) archivos.push(ruta);
  }
})(raiz);

const literal = /'((?:[^'\\]|\\.)*)'/g;
const claves = new Map();
const agregar = (texto, archivo) => {
  const t = texto.replace(/\\'/g, "'");
  // Se omiten códigos (CEDULA, PISCINA) y selectores de componentes: no son textos para el huésped
  if (/[A-Za-zÁÉÍÓÚáéíóú]/.test(t) && !/^[A-Z_]+$|^app-/.test(t) && !claves.has(t)) claves.set(t, relative(raiz, archivo));
};

for (const archivo of archivos) {
  const s = readFileSync(archivo, 'utf8');
  // t('...') en código
  for (const m of s.matchAll(/(?<![\w.])t\(\s*'((?:[^'\\]|\\.)*)'/g)) agregar(m[1], archivo);
  // t(cond ? '...' : '...') en código
  for (const m of s.matchAll(/(?<![\w.])t\(([^()]*\?[^()]*)\)/g)) for (const l of m[1].matchAll(literal)) agregar(l[1], archivo);
  // '...' | t en plantillas
  for (const m of s.matchAll(/'((?:[^'\\]|\\.)*)'\s*\)?\s*\|\s*t\b/g)) agregar(m[1], archivo);
  // (cond ? '...' : '...') | t en plantillas
  for (const m of s.matchAll(/\(([^()]*\?[^()]*)\)\s*\|\s*t\b/g)) for (const l of m[1].matchAll(literal)) agregar(l[1], archivo);
  // Mensajes de error propios: llegan a la pantalla por apiError -> t(mensaje)
  for (const m of s.matchAll(/new Error\(\s*'((?:[^'\\]|\\.)*)'/g)) agregar(m[1], archivo);
  // Tablas de textos (estados, tipos de vehículo): se traducen al mostrarlas
  if (/labels\.ts$|vehiculos-reserva/.test(archivo))
    for (const m of s.matchAll(/:\s*(?:\[\s*)?'([^']*[a-záéíóú][^']*)'/g)) agregar(m[1], archivo);
}

const faltan = [...claves].filter(([texto]) => EN[texto] === undefined);
const sobran = Object.keys(EN).filter((k) => !claves.has(k));
console.log(`Textos encontrados: ${claves.size} · en inglés: ${claves.size - faltan.length} · faltan: ${faltan.length}`);
for (const [texto, archivo] of faltan) console.log(`  FALTA  ${JSON.stringify(texto)}  (${archivo})`);
if (process.argv.includes('--sobrantes'))
  for (const k of sobran) console.log(`  SIN USO  ${JSON.stringify(k)}`);
process.exit(faltan.length ? 1 : 0);
