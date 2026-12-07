// Comprime los PDF escaneados que ya están en Storage (los nuevos se comprimen solos al importarse).
// Reemplaza cada archivo solo si ahorra al menos 15 % y el resultado abre con las mismas páginas.
// El texto ya leído, la búsqueda y las citas no cambian: solo el archivo que se abre.
// Uso:  node scripts/comprimir-pdfs.mjs --ver        (mide sin reemplazar nada)
//       node scripts/comprimir-pdfs.mjs --max=20     (como máximo 20 documentos)
//       node scripts/comprimir-pdfs.mjs              (todos)
//       --respaldo=CARPETA                          guarda antes una copia de cada original reemplazado
// Lee las claves de .env.local. Se puede cortar y volver a correr: lo ya comprimido no ahorra y se salta.
import { mkdirSync, writeFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { supabase } from '../api/_lib/clientes.js';
import { comprimirPdf } from '../api/_lib/compresion.js';

const args = process.argv.slice(2);
const ver = args.includes('--ver');
const max = Number(args.find((a) => a.startsWith('--max='))?.slice(6)) || Infinity;
const respaldo = args.find((a) => a.startsWith('--respaldo='))?.slice(11);
const mb = (b) => (b / 1048576).toFixed(2);

const { data: docs, error } = await supabase.from('documentos').select('id, titulo, archivo_path')
  .not('archivo_path', 'is', null).order('creado_en').limit(5000);
if (error) throw error;
const pdfs = docs.filter((d) => /\.pdf$/i.test(d.archivo_path)).slice(0, max);

let antes = 0, despues = 0, reemplazados = 0, fallidos = 0;
for (const [i, d] of pdfs.entries()) {
  const { data: blob, error: e } = await supabase.storage.from('documentos').download(d.archivo_path);
  if (e || !blob) { fallidos++; console.log('✗', d.titulo.slice(0, 60), e?.message ?? 'sin archivo'); continue; }
  const bytes = Buffer.from(await blob.arrayBuffer());
  const r = await comprimirPdf(bytes);
  antes += bytes.length;
  despues += r ? r.despues : bytes.length;
  if (!r) continue;
  if (!ver && respaldo) {
    const destino = join(respaldo, d.archivo_path);
    mkdirSync(dirname(destino), { recursive: true });
    writeFileSync(destino, bytes);
  }
  if (!ver) {
    const { error: e2 } = await supabase.storage.from('documentos')
      .upload(d.archivo_path, r.bytes, { contentType: 'application/pdf', upsert: true });
    if (e2) { fallidos++; console.log('✗', d.titulo.slice(0, 60), e2.message); continue; }
  }
  reemplazados++;
  console.log(`[${i + 1}/${pdfs.length}] ${mb(r.antes)} → ${mb(r.despues)} MB · ${d.titulo.slice(0, 60)}`);
}
console.log(`\n${ver ? 'Medición (sin reemplazar)' : 'Listo'}: ${pdfs.length} PDF revisados, ${reemplazados} ${ver ? 'se comprimirían' : 'comprimidos'}, ${fallidos} con error.`);
console.log(`Espacio: ${mb(antes)} MB → ${mb(despues)} MB (${antes ? Math.round(100 - (despues / antes) * 100) : 0} % menos)`);
