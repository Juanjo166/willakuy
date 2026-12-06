// Oculta los DNI que ya estaban en el índice (fragmentos) y en los datos de los documentos.
// Los documentos nuevos ya se guardan enmascarados (api/_lib/ingesta.js).
// Uso: node scripts/enmascarar-dni.mjs          (aplica)
//      node scripts/enmascarar-dni.mjs --ver    (solo cuenta)
import { supabase } from '../api/_lib/clientes.js';
import { enmascararDni, enmascararTodo } from '../api/_lib/privacidad.js';

const soloVer = process.argv.includes('--ver');
let revisados = 0, fragmentos = 0, documentos = 0;

for (let desde = 0; ; desde += 1000) {
  const { data, error } = await supabase.from('fragmentos').select('id, texto').order('id').range(desde, desde + 999);
  if (error) throw error;
  if (!data.length) break;
  for (const f of data) {
    revisados++;
    const texto = enmascararDni(f.texto);
    if (texto === f.texto) continue;
    fragmentos++;
    if (!soloVer) {
      const { error: e } = await supabase.from('fragmentos').update({ texto }).eq('id', f.id);
      if (e) throw e;
    }
  }
}

for (let desde = 0; ; desde += 500) {
  const { data, error } = await supabase.from('documentos').select('id, resumen, datos').order('id').range(desde, desde + 499);
  if (error) throw error;
  if (!data.length) break;
  for (const d of data) {
    const resumen = enmascararDni(d.resumen), datos = enmascararTodo(d.datos);
    if (resumen === d.resumen && JSON.stringify(datos) === JSON.stringify(d.datos)) continue;
    documentos++;
    if (!soloVer) {
      const { error: e } = await supabase.from('documentos').update({ resumen, datos }).eq('id', d.id);
      if (e) throw e;
    }
  }
}

console.log(`${soloVer ? 'Por enmascarar' : 'Enmascarados'}: ${fragmentos} de ${revisados} fragmentos y ${documentos} documentos.`);
