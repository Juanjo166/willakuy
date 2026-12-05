// POST /api/ingestar   { "documento_id": "<uuid>" }
// Header: Authorization: Bearer <sesión de un admin> o Bearer <ADMIN_TOKEN>
//
// Lee el archivo del documento desde Supabase Storage y:
//  1. Si es un PDF con texto, lo extrae página por página (gratis, sin IA).
//  2. Si es escaneado o una imagen, Gemini lo transcribe (OCR).
//  3. En ambos casos Gemini devuelve datos estructurados (tipo, número, cronograma).
import { extractText, getDocumentProxy } from 'unpdf';
import { Type, ThinkingLevel } from '@google/genai';
import { supabase, gemini, MODELO, soloPost, esAdmin } from './_lib/clientes.js';

const MIN_CARACTERES_POR_PAGINA = 80;

const ESQUEMA = {
  type: Type.OBJECT,
  properties: {
    paginas: {
      type: Type.ARRAY,
      description: 'Transcripción fiel de cada página en Markdown (vacío si ya se entregó el texto).',
      items: {
        type: Type.OBJECT,
        properties: { pagina: { type: Type.INTEGER }, texto: { type: Type.STRING } },
        required: ['pagina', 'texto'],
      },
    },
    tipo: { type: Type.STRING, enum: ['comunicado', 'resolucion', 'cronograma', 'resultados', 'fe_erratas', 'otro'] },
    numero: { type: Type.STRING, description: 'Número oficial del documento, si aparece.' },
    resumen: { type: Type.STRING, description: 'Resumen de 1 o 2 oraciones.' },
    cronograma: {
      type: Type.ARRAY,
      items: {
        type: Type.OBJECT,
        properties: {
          orden: { type: Type.INTEGER },
          actividad: { type: Type.STRING },
          responsable: { type: Type.STRING },
          inicio: { type: Type.STRING, description: 'Fecha tal como aparece, de preferencia DD/MM/YYYY' },
          termino: { type: Type.STRING, description: 'Fecha tal como aparece, de preferencia DD/MM/YYYY' },
        },
        required: ['actividad'],
      },
    },
  },
  required: ['paginas', 'tipo', 'resumen'],
};

const INSTRUCCIONES = `Eres un transcriptor de documentos oficiales peruanos de educación.
Reglas:
- Copia el texto y los números EXACTAMENTE como aparecen, incluso si parecen errores
  (por ejemplo una fecha de término anterior a la de inicio). Nunca corrijas.
- Las tablas van en formato de tabla Markdown.
- Omite firmas y sellos; escribe [firma] o [sello] en su lugar.
- No incluyas nombres ni DNI de personas en "resumen".
- En "cronograma" solo pon filas que estén en el documento.`;

async function extraerTextoPdf(bytes) {
  try {
    const pdf = await getDocumentProxy(new Uint8Array(bytes));
    const { text } = await extractText(pdf, { mergePages: false });
    return text; // un string por página
  } catch {
    return null;
  }
}

// Convierte la fecha que devuelve Gemini a YYYY-MM-DD para PostgreSQL.
// Acepta YYYY-MM-DD y DD/MM/YYYY (también con "-" o "." y año de 2 dígitos).
// No "corrige" el documento: 16/10/2026 se guarda tal cual aunque sea anterior al inicio.
export function normalizarFecha(s) {
  if (!s) return null;
  const t = String(s).trim();
  let a, m, d;
  let r = t.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/);
  if (r) [, a, m, d] = r;
  else if ((r = t.match(/^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2}|\d{4})$/))) {
    [, d, m, a] = r;
    if (a.length === 2) a = `20${a}`;
  } else return null;
  const iso = `${a}-${m.padStart(2, '0')}-${d.padStart(2, '0')}`;
  // Descarta fechas imposibles (p. ej. 31/02/2026)
  const f = new Date(`${iso}T00:00:00Z`);
  return !Number.isNaN(f.getTime()) && f.toISOString().startsWith(iso) ? iso : null;
}

export default async function handler(req, res) {
  if (!soloPost(req, res)) return;
  if (!(await esAdmin(req))) {
    return res.status(401).json({ error: 'No autorizado' });
  }
  const { documento_id } = req.body ?? {};
  if (!documento_id) return res.status(400).json({ error: 'Falta documento_id' });

  const { data: doc, error } = await supabase
    .from('documentos').select('*').eq('id', documento_id).single();
  if (error || !doc?.archivo_path) {
    return res.status(404).json({ error: 'Documento o archivo no encontrado' });
  }

  await supabase.from('documentos').update({ estado_ingesta: 'procesando' }).eq('id', doc.id);

  try {
    const blob = (await supabase.storage.from('documentos').download(doc.archivo_path)).data;
    if (!blob) throw new Error('No se pudo descargar el archivo');
    const bytes = Buffer.from(await blob.arrayBuffer());
    const mime = doc.mime || blob.type || 'application/pdf';

    // 1) ¿Tiene texto propio?
    let paginasTexto = mime === 'application/pdf' ? await extraerTextoPdf(bytes) : null;
    const tieneTexto = paginasTexto?.length &&
      paginasTexto.every((t) => t.trim().length >= MIN_CARACTERES_POR_PAGINA);
    const origen = tieneTexto ? 'texto' : 'ocr';

    // 2) Gemini: OCR si hace falta + datos estructurados
    const partes = tieneTexto
      ? [{ text: `Texto del documento por páginas:\n\n${paginasTexto.map((t, i) => `--- Página ${i + 1} ---\n${t}`).join('\n\n')}\n\nDevuelve "paginas" vacío y completa el resto.` }]
      : [{ inlineData: { mimeType: mime, data: bytes.toString('base64') } },
         { text: 'Transcribe cada página y completa los datos.' }];

    const r = await gemini.models.generateContent({
      model: MODELO,
      contents: [{ role: 'user', parts: partes }],
      config: {
        systemInstruction: INSTRUCCIONES,
        responseMimeType: 'application/json',
        responseSchema: ESQUEMA,
        temperature: 0,
        thinkingConfig: { thinkingLevel: ThinkingLevel.LOW },
      },
    });
    const datos = JSON.parse(r.text);

    const paginas = tieneTexto
      ? paginasTexto.map((texto, i) => ({ pagina: i + 1, texto }))
      : datos.paginas;

    // 3) Guardar (reemplaza lo anterior si se reprocesa)
    await supabase.from('fragmentos').delete().eq('documento_id', doc.id);
    await supabase.from('cronograma').delete().eq('documento_id', doc.id);

    const { error: e1 } = await supabase.from('fragmentos').insert(
      paginas.filter((p) => p.texto?.trim())
        .map((p) => ({ documento_id: doc.id, pagina: p.pagina, texto: p.texto })),
    );
    if (e1) throw e1;

    if (datos.cronograma?.length) {
      const { error: e2 } = await supabase.from('cronograma').insert(
        datos.cronograma.map((c, i) => ({
          documento_id: doc.id,
          convocatoria_id: doc.convocatoria_id,
          orden: c.orden ?? i + 1,
          actividad: c.actividad,
          responsable: c.responsable ?? null,
          inicio: normalizarFecha(c.inicio),
          termino: normalizarFecha(c.termino),
        })),
      );
      if (e2) throw e2;
    }

    delete datos.paginas;
    await supabase.from('documentos').update({
      estado_ingesta: 'listo', // dispara los avisos (trigger)
      origen_texto: origen,
      tipo: datos.tipo ?? doc.tipo,
      numero: doc.numero ?? datos.numero ?? null,
      resumen: datos.resumen,
      datos,
    }).eq('id', doc.id);

    return res.status(200).json({ ok: true, origen, paginas: paginas.length, cronograma: datos.cronograma?.length ?? 0 });
  } catch (e) {
    await supabase.from('documentos').update({ estado_ingesta: 'error' }).eq('id', doc.id);
    return res.status(500).json({ error: String(e?.message ?? e) });
  }
}
