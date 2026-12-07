// Calcula los vectores (búsqueda semántica, migración 009) de los fragmentos que aún no tienen.
// Usa gemini-embedding-001 (gratuito, con cuota propia): 100 fragmentos por solicitud.
// Uso:  node scripts/vectorizar.mjs            (todos los que faltan)
//       node scripts/vectorizar.mjs --max=200  (como máximo 200 fragmentos)
//       node scripts/vectorizar.mjs --todos    (recalcula también los que ya tienen vector)
// Lee las claves de .env.local. Se puede cortar y volver a correr: continúa donde quedó.
import { supabase } from '../api/_lib/clientes.js';
import { vectorizar, textoFragmento } from '../api/_lib/vectores.js';

const args = process.argv.slice(2);
const max = Number(args.find((a) => a.startsWith('--max='))?.slice(6)) || Infinity;
const todos = args.includes('--todos');
const LOTE = 100;
const pausa = (ms) => new Promise((r) => setTimeout(r, ms));

let hechos = 0, ultimo = 0;
while (hechos < max) {
  let q = supabase.from('fragmentos').select('id, texto, documentos!inner(titulo, estado_ingesta)')
    .eq('documentos.estado_ingesta', 'listo').gt('id', ultimo).order('id').limit(Math.min(LOTE, max - hechos));
  if (!todos) q = q.is('embedding', null);
  const { data, error } = await q;
  if (error) {
    console.log('✗', error.message.includes('embedding') ? 'Falta ejecutar supabase/migraciones/009_busqueda_semantica.sql' : error.message);
    process.exit(1);
  }
  if (!data.length) break;
  // El nivel gratuito admite 100 textos por minuto: tandas de hasta 90 textos y ~60 000 caracteres
  // y, si aun así responde 429, espera un minuto y reintenta.
  const textos = data.map((f) => textoFragmento(f.documentos.titulo, f.texto));
  const vectores = [];
  for (let i = 0; i < textos.length;) {
    let j = i, chars = 0;
    while (j < textos.length && j - i < 90 && (j === i || chars + textos.at(j).length <= 60000)) chars += textos.at(j++).length;
    for (let intento = 1; ; intento++) {
      try {
        vectores.push(...await vectorizar(textos.slice(i, j)));
        break;
      } catch (e) {
        const msg = String(e?.message ?? e);
        if (!msg.includes('429') || intento >= 4) {
          console.log('✗ Gemini:', msg.slice(0, 200));
          console.log(`Guardados ${hechos}. Vuelve a correr el script más tarde: continuará donde quedó.`);
          process.exit(1);
        }
        console.log('… límite por minuto, esperando 65 s');
        await pausa(65000);
      }
    }
    i = j;
    await pausa(61000); // el nivel gratuito admite 100 textos por minuto
  }
  for (const [i, f] of data.entries()) {
    const { error: e } = await supabase.from('fragmentos').update({ embedding: vectores.at(i) }).eq('id', f.id);
    if (e) { console.log('✗', f.id, e.message); process.exit(1); }
  }
  hechos += data.length;
  ultimo = data.at(-1).id;
  console.log(`✓ ${hechos} fragmentos`);
}

const { count } = await supabase.from('fragmentos').select('id', { count: 'exact', head: true }).is('embedding', null);
console.log(`Listo: ${hechos} vectorizados. Fragmentos sin vector: ${count ?? '?'}`);
