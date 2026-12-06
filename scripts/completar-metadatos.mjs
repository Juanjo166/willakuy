// Completa metadatos de documentos ya publicados, usando el texto guardado (sin volver a descargar ni OCR):
//  - número oficial propio, si falta (o marca "sin número" si el documento no lo tiene);
//  - vigencia: qué documentos anteriores modifica, deja sin efecto o deroga.
// Uso:  node scripts/completar-metadatos.mjs            (solo los que no se revisaron antes)
//       node scripts/completar-metadatos.mjs --ver      (muestra lo que haría, sin guardar)
//       node scripts/completar-metadatos.mjs --todos    (vuelve a revisar todos)
//       node scripts/completar-metadatos.mjs --max=10   (solo los 10 primeros)
//       node scripts/completar-metadatos.mjs --id=UUID,UUID   (solo esos)
// Lee las claves de .env.local.
import { Type, ThinkingLevel } from '@google/genai';
import { supabase, MODELO, generarConReintentos } from '../api/_lib/clientes.js';
import { ESQUEMA_AFECTA, aplicarVigencia, claveNumero } from '../api/_lib/vigencia.js';
import { pausa } from '../api/_lib/importador.js';

const ver = process.argv.includes('--ver');
const todos = process.argv.includes('--todos');
const ids = process.argv.find((a) => a.startsWith('--id='))?.slice(5).split(',');
const max = Number(process.argv.find((a) => a.startsWith('--max='))?.slice(6)) || Infinity;

const ESQUEMA = {
  type: Type.OBJECT,
  properties: {
    numero: {
      type: Type.STRING,
      description: 'Número oficial de ESTE documento, tal como figura en su encabezado o título. ' +
        'No el de documentos que cita (base legal, oficios recibidos, resoluciones que aprueba o modifica). Vacío si no tiene.',
    },
    afecta: ESQUEMA_AFECTA,
  },
  required: ['numero', 'afecta'],
};

const docs = [];
for (let desde = 0; ; desde += 500) {
  const { data, error } = await supabase.from('documentos')
    .select('id, titulo, numero, entidad, tipo, fecha_publicacion, datos')
    .eq('estado_ingesta', 'listo').order('fecha_publicacion').range(desde, desde + 499);
  if (error) throw error;
  docs.push(...data);
  if (data.length < 500) break;
}
const pendientes = docs.filter((d) => ids ? ids.includes(d.id) : todos || d.datos?.afecta === undefined ||
  (!d.numero && !d.datos?.sin_numero)).slice(0, max);
console.log(`${pendientes.length} de ${docs.length} documentos por revisar (del más antiguo al más nuevo)`);

const resumen = { numeros: 0, sin_numero: 0, vigencia: 0, errores: 0 };
for (const d of pendientes) {
  const { data: frags } = await supabase.from('fragmentos').select('pagina, texto')
    .eq('documento_id', d.id).order('pagina').limit(4);
  if (!frags?.length) continue; // actos sobre una persona: sin texto guardado
  const texto = frags.map((f) => `--- Página ${f.pagina} ---\n${f.texto}`).join('\n\n').slice(0, 14000);
  try {
    const r = await generarConReintentos({
      model: MODELO,
      contents: [{ role: 'user', parts: [{ text: `Título publicado: ${d.titulo}\n\n${texto}` }] }],
      config: {
        systemInstruction: 'Lees documentos oficiales peruanos de educación y extraes datos exactos, sin inventar.',
        responseMimeType: 'application/json',
        responseSchema: ESQUEMA,
        temperature: 0,
        thinkingConfig: { thinkingLevel: ThinkingLevel.MINIMAL },
      },
    }, [2000, 6000]);
    const out = JSON.parse(r.text);
    const numero = String(out.numero ?? '').trim();
    const afecta = (out.afecta ?? []).filter((a) => claveNumero(a.numero));
    const cambios = { datos: { ...d.datos, afecta } };
    if (!d.numero) {
      if (numero) { cambios.numero = numero.slice(0, 200); resumen.numeros++; }
      else { cambios.datos.sin_numero = true; resumen.sin_numero++; }
    }
    const linea = `${d.fecha_publicacion?.slice(0, 10)} ${(cambios.numero ?? d.numero ?? 'S/N').slice(0, 45).padEnd(45)} ` +
      (afecta.length ? `afecta: ${afecta.map((a) => `${a.efecto} ${claveNumero(a.numero)}`).join(', ')}` : '');
    if (ver) { console.log('·', linea); continue; }
    await supabase.from('documentos').update(cambios).eq('id', d.id);
    const hechos = await aplicarVigencia({ ...d, ...cambios }, afecta);
    resumen.vigencia += hechos.length;
    console.log('✓', linea, hechos.length ? `→ marcados: ${hechos.join('; ')}` : '');
  } catch (e) {
    resumen.errores++;
    console.log('✗', d.titulo.slice(0, 60), '→', e?.message ?? e);
  }
  await pausa(1500);
}
console.log('\nResumen:', JSON.stringify(resumen));
