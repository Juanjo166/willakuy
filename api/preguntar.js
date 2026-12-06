// POST /api/preguntar
//   { "pregunta": "hola", "historial": [{ "rol": "usuario" | "asistente", "texto": "..." }] }
//
// Willakuy es un guía amable: saluda, orienta y responde todo, pero los datos
// concretos (fechas, requisitos, resultados) salen SOLO de los documentos y se citan.
import { Type, ThinkingLevel } from '@google/genai';
import { supabase, gemini, MODELO, soloPost } from './_lib/clientes.js';

const STOPWORDS = new Set(('a al algo como con cual cuales cuando cuándo de del donde dónde el en es esta este ' +
  'hay la las lo los me mi para pero por que qué quien se sera será son su sus un una y ya o u ' +
  'cual cuál cuanto cuánto debo puedo tengo hasta desde sobre hola buenas buenos dias días tardes noches ' +
  'gracias porfavor favor quiero saber dime ayuda ayudame ayúdame puedes podrias podrías').split(' '));

// "¿Cuándo es la entrevista?" -> "entrevista" (palabras clave unidas con OR)
function consulta(texto) {
  const palabras = texto.toLowerCase()
    .replace(/[¿?¡!.,;:()"]/g, ' ')
    .split(/\s+/)
    .filter((p) => p.length > 2 && !STOPWORDS.has(p));
  return [...new Set(palabras)].slice(0, 12).join(' or ');
}

const ESQUEMA = {
  type: Type.OBJECT,
  properties: {
    estado: {
      type: Type.STRING,
      enum: ['respondida', 'conversacion', 'sin_evidencia'],
      description: 'respondida: dio datos de los documentos. conversacion: saludo, orientación o charla. ' +
        'sin_evidencia: pidió un dato que no está en los documentos.',
    },
    respuesta: { type: Type.STRING, description: 'Respuesta en español, cálida y breve, con marcas [F1] o [D1] junto a cada dato.' },
    citas: { type: Type.ARRAY, items: { type: Type.STRING }, description: 'Fuentes usadas, p. ej. ["F1", "D2"]' },
    sugerencias: {
      type: Type.ARRAY,
      items: { type: Type.STRING },
      description: 'Hasta 3 preguntas cortas que el usuario podría hacer después, sobre lo que SÍ hay en el catálogo.',
    },
  },
  required: ['estado', 'respuesta', 'citas', 'sugerencias'],
};

const INSTRUCCIONES = `Eres Willakuy, un guía amable que ayuda a docentes y postulantes de Ayacucho (Perú)
a orientarse en las convocatorias y documentos oficiales de la DREA y las UGEL.

Cómo hablas:
- Cálido, cercano y claro, en español, tratando de "tú". Respuestas cortas (máximo 6 líneas o una lista breve).
- Sin Markdown: nada de **negritas** ni títulos. Para listas usa líneas que empiecen con "- ".

Qué haces:
- Si el mensaje NO es un saludo, no empieces con "Hola" ni te presentes: ve directo a la respuesta.
- Saludos o charla ("hola", "gracias", "¿quién eres?"): saluda, preséntate en una frase y cuenta qué hay
  ahora en el sistema usando el CATÁLOGO (p. ej. cuántas convocatorias abiertas y cuáles). estado "conversacion".
- Preguntas generales sobre cómo usar Willakuy o qué significa un trámite: orienta con lo que sabes del sistema
  (secciones Convocatorias, Documentos, Avisos y Asistente; se puede seguir una convocatoria para recibir avisos).
  estado "conversacion".
- Datos concretos (fechas, requisitos, plazas, resultados, números de documento): SOLO con lo que dicen las
  FUENTES [F#] o el CATÁLOGO [D#], citando cada dato. Nunca inventes ni completes fechas o cifras. estado "respondida".
- Si un documento posterior reprograma o corrige a otro, da el dato vigente y menciónalo.
- Si piden un dato que no está: dilo con amabilidad, ofrece lo más cercano que sí hay en el catálogo y sugiere
  revisar la página oficial de la DREA. estado "sin_evidencia".
- Temas ajenos a convocatorias de educación: responde en una línea con cortesía y vuelve a lo que puedes ayudar.
- Cita solo con marcas [F#] o [D#]; nunca escribas [CATÁLOGO] ni otras marcas.
- Usa el HISTORIAL para entender preguntas de seguimiento ("¿y la entrevista?").
- "sugerencias": hasta 3 preguntas útiles y cortas sobre convocatorias o documentos que SÍ están en el catálogo.`;

const hoy = () => new Date().toLocaleDateString('es-PE', { timeZone: 'America/Lima', dateStyle: 'full' });
const f = (d) => (d ? String(d).slice(0, 10) : 's/f');

// Lo que hay en el sistema: convocatorias, documentos publicados y próximas fechas.
async function catalogo() {
  const hoyIso = new Date().toISOString().slice(0, 10);
  const [conv, docs, fechas] = await Promise.all([
    supabase.from('convocatorias').select('id, titulo, entidad, estado').order('actualizado_en', { ascending: false }).limit(30),
    supabase.from('documentos')
      .select('id, titulo, tipo, numero, entidad, fecha_publicacion, resumen, fuente_url, archivo_path, convocatorias(titulo)')
      .eq('estado_ingesta', 'listo').order('fecha_publicacion', { ascending: false }).limit(40),
    supabase.from('cronograma').select('actividad, inicio, termino, convocatorias(titulo)')
      .gte('inicio', hoyIso).order('inicio', { ascending: true }).limit(10),
  ]);
  return { convocatorias: conv.data ?? [], documentos: docs.data ?? [], fechas: fechas.data ?? [] };
}

const url = (path) => (path ? supabase.storage.from('documentos').getPublicUrl(path).data.publicUrl : null);

export default async function handler(req, res) {
  if (!soloPost(req, res)) return;
  const pregunta = String(req.body?.pregunta ?? '').trim().slice(0, 500);
  if (!pregunta) return res.status(400).json({ error: 'Escribe una pregunta' });

  const historial = (Array.isArray(req.body?.historial) ? req.body.historial : [])
    .slice(-6)
    .map((m) => ({ rol: m?.rol === 'asistente' ? 'asistente' : 'usuario', texto: String(m?.texto ?? '').slice(0, 600) }))
    .filter((m) => m.texto);

  // Busca con la pregunta y, si es un seguimiento corto, también con la anterior del usuario.
  const anterior = [...historial].reverse().find((m) => m.rol === 'usuario')?.texto ?? '';
  let q = consulta(pregunta);
  if (anterior && q.split(' or ').length < 3) q = consulta(`${pregunta} ${anterior}`);

  const [busqueda, cat] = await Promise.all([
    q ? supabase.rpc('buscar_fragmentos', { q, limite: 6 }) : Promise.resolve({ data: [] }),
    catalogo(),
  ]);
  if (busqueda.error) return res.status(500).json({ error: busqueda.error.message });
  const frags = busqueda.data ?? [];

  const fuentes = [
    ...frags.map((x, i) => ({
      id: `F${i + 1}`, documento_id: x.documento_id, titulo: x.titulo, numero: x.numero, pagina: x.pagina,
      fuente_url: x.fuente_url, archivo_url: url(x.archivo_path), extracto: x.texto.slice(0, 300),
    })),
    ...cat.documentos.map((d, i) => ({
      id: `D${i + 1}`, documento_id: d.id, titulo: d.titulo, numero: d.numero, pagina: null,
      fuente_url: d.fuente_url, archivo_url: url(d.archivo_path), extracto: d.resumen ?? '',
    })),
  ];

  const contexto = [
    `HOY: ${hoy()}`,
    `CATÁLOGO — CONVOCATORIAS:\n${cat.convocatorias.map((c) => `- ${c.titulo} (${c.entidad}) — ${c.estado.replace('_', ' ')}`).join('\n') || '- (ninguna)'}`,
    `CATÁLOGO — DOCUMENTOS PUBLICADOS:\n${cat.documentos.map((d, i) =>
      `[D${i + 1}] ${d.titulo}${d.numero ? ` (${d.numero})` : ''} · ${d.tipo} · ${d.entidad} · ${f(d.fecha_publicacion)}` +
      `${d.convocatorias?.titulo ? ` · Convocatoria: ${d.convocatorias.titulo}` : ''}${d.resumen ? `\n    ${d.resumen}` : ''}`).join('\n') || '- (ninguno)'}`,
    `CATÁLOGO — PRÓXIMAS FECHAS:\n${cat.fechas.map((c) =>
      `- ${f(c.inicio)}${c.termino && c.termino !== c.inicio ? ` al ${f(c.termino)}` : ''}: ${c.actividad}` +
      `${c.convocatorias?.titulo ? ` (${c.convocatorias.titulo})` : ''}`).join('\n') || '- (ninguna)'}`,
    `FUENTES (texto de los documentos):\n${frags.map((x, i) =>
      `[F${i + 1}] ${x.titulo}${x.numero ? ` (${x.numero})` : ''}, pág. ${x.pagina}\n${x.texto}`).join('\n\n') || '(sin coincidencias)'}`,
    historial.length ? `HISTORIAL:\n${historial.map((m) => `${m.rol}: ${m.texto}`).join('\n')}` : '',
    `MENSAJE DEL USUARIO: ${pregunta}`,
  ].filter(Boolean).join('\n\n');

  try {
    const r = await gemini.models.generateContent({
      model: MODELO,
      contents: [{ role: 'user', parts: [{ text: contexto }] }],
      config: {
        systemInstruction: INSTRUCCIONES,
        responseMimeType: 'application/json',
        responseSchema: ESQUEMA,
        temperature: 0.4,
        thinkingConfig: { thinkingLevel: ThinkingLevel.MINIMAL },
      },
    });
    const out = JSON.parse(r.text);
    const usadas = fuentes.filter((x) => out.citas?.includes(x.id));
    return res.status(200).json({
      estado: out.estado,
      // Quita marcas inventadas como [CATÁLOGO]; deja [F1], [D2]...
      respuesta: String(out.respuesta ?? '').replace(/\s?\[(?![FD]\d+\])[^\]]{2,30}\]/g, ''),
      citas: out.citas ?? [],
      sugerencias: (out.sugerencias ?? []).slice(0, 3),
      fuentes: usadas,
    });
  } catch (e) {
    return res.status(502).json({ error: 'El servicio de IA no respondió', detalle: String(e?.message ?? e) });
  }
}
