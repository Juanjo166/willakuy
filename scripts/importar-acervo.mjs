// Carga del acervo documentario de la DREA (resoluciones, directivas y oficios) desde la PC.
// Uso:  node scripts/importar-acervo.mjs 2025-01-01            (desde esa fecha; por defecto hace 30 días)
//       node scripts/importar-acervo.mjs 2025-01-01 5          (solo los 5 primeros documentos nuevos)
//       node scripts/importar-acervo.mjs 2025-01-01 0 --ver    (solo muestra qué importaría)
//       node scripts/importar-acervo.mjs 2025-01-01 0 --cat=2  (solo una categoría: 2 resoluciones,
//                                                              3 directivas, 1 documentos de interés)
// Lee las claves de .env.local.
import { importarAcervo } from '../api/_lib/drea.js';

const [fecha, cant, ...op] = process.argv.slice(2);
const desde = fecha
  ? new Date(`${fecha}T00:00:00-05:00`).toISOString()
  : new Date(Date.now() - 30 * 86400e3).toISOString();
const cat = op.find((o) => o.startsWith('--cat='))?.slice(6);

const r = await importarAcervo({
  desde,
  limite: Number(cant) || Infinity,
  categorias: cat ? cat.split(',').map(Number) : undefined,
  ver: op.includes('--ver'),
  paginasOcr: 48, // desde la PC no hay límite de 60 s: escaneos de hasta 48 páginas
  log: (m) => console.log(new Date().toLocaleTimeString('es-PE'), m),
});
console.log('\nResumen:', JSON.stringify({ ...r, errores: r.errores.length }, null, 0));
for (const e of r.errores) console.log('  error:', e.titulo, '→', e.error);
