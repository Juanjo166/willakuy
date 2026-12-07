// Búsqueda semántica (R-07): embeddings de Gemini para fragmentos y preguntas.
// gemini-embedding-001 es gratuito en el nivel estándar y tiene su propia cuota
// (no gasta las consultas del asistente). Si falla, todo sigue con la búsqueda de texto.
import { supabase, gemini } from './clientes.js';

export const MODELO_VECTORES = 'gemini-embedding-001';
const DIMENSIONES = 768; // debe coincidir con fragmentos.embedding (migración 009)
const POR_LLAMADA = 100; // máximo de textos por solicitud
const MAX_CARACTERES = 6000; // el modelo lee hasta ~2 000 tokens por texto

// Con menos de 3072 dimensiones Gemini no normaliza el vector: se normaliza aquí.
const normalizar = (v) => {
  const n = Math.hypot(...v) || 1;
  return v.map((x) => x / n);
};

// Texto de un fragmento tal como se vectoriza: el título ayuda a ubicar páginas sueltas.
export const textoFragmento = (titulo, texto) => `${titulo ?? ''}\n${texto ?? ''}`.slice(0, MAX_CARACTERES);

// Vectores de varios textos; tipo: 'RETRIEVAL_DOCUMENT' (fragmentos) o 'RETRIEVAL_QUERY' (preguntas).
// Devuelve un arreglo de vectores en formato pgvector ("[0.1,...]"), o lanza error.
export async function vectorizar(textos, tipo = 'RETRIEVAL_DOCUMENT') {
  const salida = [];
  for (let i = 0; i < textos.length; i += POR_LLAMADA) {
    const r = await gemini.models.embedContent({
      model: MODELO_VECTORES,
      contents: textos.slice(i, i + POR_LLAMADA).map((t) => t.slice(0, MAX_CARACTERES) || ' '),
      config: { outputDimensionality: DIMENSIONES, taskType: tipo },
    });
    for (const e of r.embeddings) salida.push(JSON.stringify(normalizar(e.values)));
  }
  return salida;
}

// Calcula y guarda los vectores de los fragmentos de un documento que aún no tienen.
// Devuelve cuántos guardó. Si la columna no existe (falta la migración 009) o la IA falla, lanza error.
export async function vectorizarDocumento(documentoId, titulo) {
  const { data, error } = await supabase.from('fragmentos').select('id, texto')
    .eq('documento_id', documentoId).is('embedding', null).order('pagina');
  if (error) throw error;
  if (!data.length) return 0;
  const vectores = await vectorizar(data.map((f) => textoFragmento(titulo, f.texto)));
  for (const [i, f] of data.entries()) {
    const { error: e } = await supabase.from('fragmentos').update({ embedding: vectores.at(i) }).eq('id', f.id);
    if (e) throw e;
  }
  return data.length;
}

// Vector de una pregunta, o null si el servicio falla o tarda (la búsqueda de texto sigue sola).
export async function vectorPregunta(pregunta) {
  try {
    const r = await gemini.models.embedContent({
      model: MODELO_VECTORES,
      contents: [pregunta.slice(0, 1000)],
      config: { outputDimensionality: DIMENSIONES, taskType: 'RETRIEVAL_QUERY', abortSignal: AbortSignal.timeout(3000) },
    });
    return JSON.stringify(normalizar(r.embeddings[0].values));
  } catch {
    return null;
  }
}
