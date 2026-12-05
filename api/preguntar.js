// POST /api/preguntar   { "pregunta": "¿Cuándo es la entrevista del D.L. 276?" }
// Responde solo con lo que dicen los documentos y cita cada fuente.
import { Type, ThinkingLevel } from '@google/genai';
import { supabase, gemini, MODELO, soloPost } from './_lib/clientes.js';

const STOPWORDS = new Set(('a al algo como con cual cuales cuando cuándo de del donde dónde el en es esta este ' +
  'hay la las lo los me mi para pero por que qué quien se sera será son su sus un una y ya o u ' +
  'cual cuál cuanto cuánto debo puedo tengo hasta desde sobre').split(' '));

// "¿Cuándo es la entrevista?" -> "entrevista" (palabras clave unidas con OR)
function consulta(pregunta) {
  const palabras = pregunta.toLowerCase()
    .replace(/[¿?¡!.,;:()"]/g, ' ')
    .split(/\s+/)
    .filter((p) => p.length > 2 && !STOPWORDS.has(p));
  return [...new Set(palabras)].join(' or ');
}

const ESQUEMA = {
  type: Type.OBJECT,
  properties: {
    estado: { type: Type.STRING, enum: ['respondida', 'sin_evidencia'] },
    respuesta: { type: Type.STRING, description: 'Respuesta breve en español con marcas [F1], [F2]...' },
    citas: { type: Type.ARRAY, items: { type: Type.STRING }, description: 'Fuentes usadas, p. ej. ["F1"]' },
  },
  required: ['estado', 'respuesta', 'citas'],
};

export default async function handler(req, res) {
  if (!soloPost(req, res)) return;
  const pregunta = String(req.body?.pregunta ?? '').trim().slice(0, 500);
  if (pregunta.length < 3) return res.status(400).json({ error: 'Escribe una pregunta' });

  const q = consulta(pregunta);
  const { data: frags, error } = q
    ? await supabase.rpc('buscar_fragmentos', { q, limite: 6 })
    : { data: [] };
  if (error) return res.status(500).json({ error: error.message });

  if (!frags?.length) {
    return res.status(200).json({ estado: 'sin_evidencia', respuesta: 'No encontré documentos oficiales que respondan esa pregunta.', fuentes: [] });
  }

  const fuentes = frags.map((f, i) => ({
    id: `F${i + 1}`,
    documento_id: f.documento_id,
    titulo: f.titulo,
    numero: f.numero,
    pagina: f.pagina,
    fuente_url: f.fuente_url,
    archivo_url: f.archivo_path
      ? supabase.storage.from('documentos').getPublicUrl(f.archivo_path).data.publicUrl
      : null,
    extracto: f.texto.slice(0, 300),
  }));

  const contexto = frags.map((f, i) =>
    `[F${i + 1}] ${f.titulo}${f.numero ? ` (${f.numero})` : ''}, pág. ${f.pagina}\n${f.texto}`).join('\n\n');

  try {
    const r = await gemini.models.generateContent({
      model: MODELO,
      contents: [{ role: 'user', parts: [{ text: `FUENTES:\n${contexto}\n\nPREGUNTA: ${pregunta}` }] }],
      config: {
        systemInstruction:
          'Responde SOLO con información de las FUENTES. Cita cada dato con [F#]. ' +
          'Si un documento posterior reprograma o corrige a otro, prioriza el más reciente y menciónalo. ' +
          'Si las fuentes no responden la pregunta, usa estado "sin_evidencia". Sé breve y claro.',
        responseMimeType: 'application/json',
        responseSchema: ESQUEMA,
        temperature: 0.1,
        // Solo cita fragmentos ya recuperados: no necesita razonar (mucho más rápido)
        thinkingConfig: { thinkingLevel: ThinkingLevel.MINIMAL },
      },
    });
    const out = JSON.parse(r.text);
    const usadas = fuentes.filter((f) => out.citas?.includes(f.id));
    return res.status(200).json({ ...out, fuentes: out.estado === 'respondida' ? usadas : [] });
  } catch (e) {
    return res.status(502).json({ error: 'El servicio de IA no respondió', detalle: String(e?.message ?? e) });
  }
}
