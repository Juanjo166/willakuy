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
  'gracias porfavor favor quiero saber dime ayuda ayudame ayúdame puedes podrias podrías ' +
  'cuáles cómo qué quién quiénes cuándo hacer hace tiene tienen piden necesito necesita').split(' '));

// "¿Cuándo es la entrevista?" -> "entrevista" (palabras clave unidas con OR)
function consulta(texto) {
  const palabras = texto.toLowerCase()
    .replace(/[¿?¡!.,;:()"]/g, ' ')
    .split(/\s+/)
    .filter((p) => p.length > 2 && !STOPWORDS.has(p));
  return [...new Set(palabras)].slice(0, 12).join(' or ');
}

const limpiar = (t) => String(t ?? '').replace(/["'()|&!:<>*\-]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 60);
const palabrasDe = (texto) => consulta(texto).split(' or ').filter(Boolean);

// Antes de buscar, la IA separa el tema de las palabras genéricas y propone sinónimos:
// "¿requisitos para el cese de docente?" -> tema [cese], extra [requisitos, docente],
// sinónimos [término de contrato, retiro del servicio, resolución de cese]
const ESQUEMA_BUSQUEDA = {
  type: Type.OBJECT,
  properties: {
    tema: { type: Type.ARRAY, items: { type: Type.STRING },
      description: '1 a 3 palabras SUELTAS que distinguen el tema (p. ej. "cese", "destaque"), no genéricas.' },
    extra: { type: Type.ARRAY, items: { type: Type.STRING },
      description: 'Otras palabras útiles pero comunes (requisitos, plazas...). Nunca "MINEDU", "Ley", "Perú" ni "docente" salvo que sean el tema.' },
    sinonimos: { type: Type.ARRAY, items: { type: Type.STRING },
      description: 'Hasta 5 sinónimos o términos oficiales del tema, como aparecerían en un documento.' },
  },
  required: ['tema', 'extra', 'sinonimos'],
};

async function terminosDeBusqueda(pregunta, anterior) {
  const base = { tema: palabrasDe(pregunta), extra: [], sinonimos: [] };
  if (/^\s*(hola|buen[oa]s|gracias|ok|chau|adi[oó]s)\b/i.test(pregunta) && pregunta.length < 40) return base;
  try {
    const r = await gemini.models.generateContent({
      model: MODELO,
      contents: [{ role: 'user', parts: [{ text:
        'Pregunta de un docente de Ayacucho (Perú) sobre documentos de la DREA/UGEL/MINEDU.\n' +
        (anterior ? `Pregunta anterior (por si esta es un seguimiento): ${anterior}\n` : '') +
        `Pregunta: ${pregunta}\n\nDevuelve los términos para buscar en los documentos oficiales.` }] }],
      config: {
        responseMimeType: 'application/json',
        responseSchema: ESQUEMA_BUSQUEDA,
        temperature: 0,
        thinkingConfig: { thinkingLevel: ThinkingLevel.MINIMAL },
        abortSignal: AbortSignal.timeout(5000),
      },
    });
    const o = JSON.parse(r.text);
    const lista = (a, n) => [...new Set((a ?? []).map(limpiar).filter((t) => t.length > 2))].slice(0, n);
    const tema = lista(o.tema, 3);
    if (!tema.length) return base;
    return { tema, extra: lista(o.extra, 3), sinonimos: lista(o.sinonimos, 5) };
  } catch {
    return base; // si la IA tarda o falla, se busca con las palabras de la pregunta
  }
}

const frase = (t) => (t.includes(' ') ? `"${t}"` : t);

// Varias búsquedas, de lo más preciso a lo más amplio:
// todas las palabras; solo el tema; cada par de palabras del tema ("cese edad");
// el tema o sus sinónimos; cualquiera. Se intercalan los mejores de cada una
// (una búsqueda amplia no tapa a una precisa) y se toman máximo 3 fragmentos por
// documento: una ley larga aporta varias páginas, pero no llena todo.
async function buscar({ tema, extra, sinonimos }, limite = 10) {
  // Las frases de varias palabras casi nunca aparecen tal cual: también se busca cada palabra del tema.
  tema = [...new Set([...tema, ...tema.flatMap(palabrasDe)])];
  const t = tema.slice(0, 4);
  const pares = t.flatMap((a, i) => t.slice(i + 1).map((b) => `${frase(a)} ${frase(b)}`)).slice(0, 4);
  const consultas = [
    [...tema, ...extra].map(frase).join(' '),
    tema.map(frase).join(' '),
    ...pares,
    [...tema, ...sinonimos].map(frase).join(' or '),
    [...tema, ...extra, ...sinonimos].map(frase).join(' or '),
  ].filter((q, i, a) => q && a.indexOf(q) === i);
  const resultados = await Promise.all(consultas.map((q) => supabase.rpc('buscar_fragmentos', { q, limite: 12 })));
  const error = resultados.find((r) => r.error)?.error;
  if (error) throw error;
  const listas = resultados.map((r) => r.data ?? []);
  const vistos = new Set(), porDoc = new Map(), salida = [];
  for (let i = 0; i < 12; i++) {
    for (const lista of listas) {
      const x = lista[i];
      if (!x || vistos.has(x.fragmento_id) || (porDoc.get(x.documento_id) ?? 0) >= 3) continue;
      vistos.add(x.fragmento_id);
      porDoc.set(x.documento_id, (porDoc.get(x.documento_id) ?? 0) + 1);
      salida.push(x);
      if (salida.length >= limite) return salida;
    }
  }
  return salida;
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
- Entre las FUENTES puede haber normas (Ley N.° 29944 de Reforma Magisterial, su Reglamento D.S. N.° 004-2013-ED
  y otras). Úsalas para preguntas sobre la carrera docente (escalas, cese, licencias, evaluaciones, derechos):
  responde con lo que dice la norma y cita el artículo si aparece.
- Si piden un dato que no está: dilo con amabilidad, ofrece lo más cercano que sí hay en el catálogo y sugiere
  revisar la página oficial de la DREA. estado "sin_evidencia".
- Temas ajenos a convocatorias de educación: responde en una línea con cortesía y vuelve a lo que puedes ayudar.
- Cita solo con marcas [F#] o [D#]; nunca escribas [CATÁLOGO] ni otras marcas.
- Usa el HISTORIAL para entender preguntas de seguimiento ("¿y la entrevista?").
- Si las FUENTES traen algo relacionado aunque no sea exactamente lo que pidió (p. ej. un comunicado que
  menciona el tema), cuéntalo y cítalo antes de decir que falta el dato.
- "sugerencias": hasta 3 preguntas cortas, relacionadas con lo que preguntó, que SÍ se puedan responder con las
  FUENTES o el CATÁLOGO. Si no hay nada del mismo tema, sugiere lo más cercano; nunca preguntas al azar.`;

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

  // La pregunta anterior del usuario ayuda con los seguimientos cortos ("¿y la entrevista?").
  const anterior = [...historial].reverse().find((m) => m.rol === 'usuario')?.texto ?? '';
  const [terminos, cat] = await Promise.all([terminosDeBusqueda(pregunta, anterior), catalogo()]);
  let frags;
  try {
    frags = terminos.tema.length ? await buscar(terminos) : [];
  } catch (e) {
    return res.status(500).json({ error: String(e?.message ?? e) });
  }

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
      // Palabras clave, para "Buscar en Documentos" cuando no hay respuesta
      busqueda: terminos.tema.join(' '),
    });
  } catch (e) {
    return res.status(502).json({ error: 'El servicio de IA no respondió', detalle: String(e?.message ?? e) });
  }
}
