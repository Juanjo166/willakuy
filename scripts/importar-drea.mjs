// Carga grande de avisos de la DREA desde la PC (sin el límite de 60 s de Vercel).
// Uso:  node scripts/importar-drea.mjs 2026-09-05      (fecha de corte, por defecto hace 3 meses)
//       node scripts/importar-drea.mjs 2026-09-05 5    (solo los 5 primeros documentos nuevos)
// Lee las claves de .env.local.
import { importarAvisos } from '../api/_lib/drea.js';

const desde = process.argv[2]
  ? new Date(`${process.argv[2]}T00:00:00-05:00`).toISOString()
  : new Date(Date.now() - 92 * 86400e3).toISOString();
const limite = Number(process.argv[3]) || Infinity;

const r = await importarAvisos({
  desde,
  limite,
  log: (m) => console.log(new Date().toLocaleTimeString('es-PE'), m),
});
console.log('\nResumen:', JSON.stringify({ ...r, errores: r.errores.length }, null, 0));
for (const e of r.errores) console.log('  error:', e.titulo, '→', e.error);
