// Vuelve a procesar documentos del acervo de la DREA (por ejemplo, los que quedaron sin texto
// o los que la IA clasificó mal como "sobre una persona").
// Uso:  node scripts/reprocesar-acervo.mjs ID [ID ...]              (la IA vuelve a decidir el alcance)
//       node scripts/reprocesar-acervo.mjs ID --general            (fija alcance general)
//       node scripts/reprocesar-acervo.mjs --sin-texto             (todos los generales sin texto indexado)
// Si el PDF ya no está en Storage (actos sobre una persona), se vuelve a descargar de la DREA.
// Lee las claves de .env.local.
import { createHash } from 'node:crypto';
import { supabase } from '../api/_lib/clientes.js';
import { procesarDocumento } from '../api/_lib/ingesta.js';
import { pedir, pausa } from '../api/_lib/importador.js';

const args = process.argv.slice(2);
const alcance = args.includes('--general') ? 'general' : null;
let ids = args.filter((a) => !a.startsWith('--'));

if (args.includes('--sin-texto')) {
  const { data } = await supabase.from('documentos').select('id, datos, fragmentos(count)')
    .eq('entidad', 'DREA').like('fuente_url', '%/storage/documentos/%').eq('estado_ingesta', 'listo');
  ids.push(...data.filter((d) => d.datos?.alcance !== 'personal' && !d.fragmentos[0].count).map((d) => d.id));
}
ids = [...new Set(ids)];
if (!ids.length) {
  console.log('Nada que reprocesar.');
  process.exit(0);
}

for (const id of ids) {
  const { data: doc, error } = await supabase.from('documentos').select('*').eq('id', id).single();
  if (error) { console.log('✗', id, error.message); continue; }
  try {
    if (!doc.archivo_path) {
      // Se descargó, clasificó como personal y se borró: se vuelve a traer el original
      const r = await pedir(doc.archivo_origen, 45000);
      const bytes = Buffer.from(await r.arrayBuffer());
      const nombre = new URL(doc.archivo_origen).pathname.split('/').pop();
      const hash = createHash('sha1').update(doc.archivo_origen).digest('hex').slice(0, 8);
      doc.archivo_path = `drea-acervo/${String(doc.fecha_publicacion).slice(0, 4)}/${hash}-${nombre}`;
      const subida = await supabase.storage.from('documentos')
        .upload(doc.archivo_path, bytes, { contentType: doc.mime || 'application/pdf', upsert: true });
      if (subida.error) throw subida.error;
      await supabase.from('documentos').update({ archivo_path: doc.archivo_path }).eq('id', id);
    }
    const asunto = doc.datos?.asunto ?? '';
    const r = await procesarDocumento(doc, { sugerirConvocatoria: true, acervo: true, asunto, alcance, maxPaginas: 48 });
    const { data: final } = await supabase.from('documentos').select('titulo, datos').eq('id', id).single();
    console.log(`✓ ${final.titulo} [${r.origen}, ${r.paginas} pág., ${r.alcance}${final.datos?.texto_parafraseado ? ', fichas' : ''}]`);
  } catch (e) {
    console.log('✗', doc.titulo, '→', e?.message ?? e);
  }
  await pausa(3000);
}
