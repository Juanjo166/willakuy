// Carga grande de publicaciones de las UGEL (WordPress) desde la PC (sin el límite de 60 s de Vercel).
// Uso:  node scripts/importar-ugel.mjs 2026-09-05             (fecha de corte, por defecto hace 3 meses)
//       node scripts/importar-ugel.mjs 2026-09-05 5           (solo los 5 primeros documentos nuevos)
//       node scripts/importar-ugel.mjs 2026-09-05 5 Lucanas   (solo las UGEL cuyo nombre contenga "Lucanas")
//       node scripts/importar-ugel.mjs 2026-11-20 0 "" --ver  (solo muestra qué importaría, sin guardar)
// Lee las claves de .env.local.
import { FUENTES, importarUgel, listarPublicaciones, filtrarRelevantes, archivosDePublicacion } from '../api/_lib/ugel.js';
import { yaImportadas } from '../api/_lib/importador.js';

const desde = process.argv[2]
  ? new Date(`${process.argv[2]}T00:00:00-05:00`).toISOString()
  : new Date(Date.now() - 92 * 86400e3).toISOString();
const limite = Number(process.argv[3]) || Infinity;
const filtro = (process.argv[4] ?? '').toLowerCase();
const fuentes = FUENTES.filter((f) => f.entidad.toLowerCase().includes(filtro));
const log = (m) => console.log(new Date().toLocaleTimeString('es-PE'), m);

if (process.argv.includes('--ver')) {
  for (const f of fuentes) {
    const pubs = await listarPublicaciones(f, desde);
    const hechas = await yaImportadas(pubs.map((p) => p.url));
    const nuevas = pubs.filter((p) => !hechas.has(p.url));
    const relevantes = new Set(await filtrarRelevantes(nuevas));
    console.log(`\n== ${f.entidad}: ${pubs.length} publicaciones, ${nuevas.length} nuevas, ${relevantes.size} relevantes`);
    for (const p of nuevas) {
      const ok = relevantes.has(p);
      const archivos = ok ? await archivosDePublicacion(p) : [];
      console.log(`${ok ? '✓' : '·'} ${p.fecha.slice(0, 10)} ${p.titulo.slice(0, 90)}${ok ? `  [${archivos.length} archivo(s)]` : ''}`);
    }
  }
} else {
  const r = await importarUgel({ desde, fuentes, limite, log });
  console.log('\nResumen:', JSON.stringify({ ...r, errores: r.errores.length }, null, 0));
  for (const e of r.errores) console.log('  error:', e.titulo, '→', e.error);
}
