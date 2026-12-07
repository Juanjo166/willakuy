// Procesa un documento ya subido a Storage:
//  1. Si es un PDF con texto, lo extrae página por página (gratis, sin IA).
//  2. Si es escaneado o una imagen, Gemini lo transcribe (OCR).
//  3. Gemini devuelve datos estructurados (tipo, número, resumen, cronograma) y,
//     si el documento no tiene convocatoria, sugiere a cuál pertenece (o crea una).
// Lo usan /api/ingestar (subida manual del admin) y el importador de la DREA.
import { extractText, getDocumentProxy } from 'unpdf';
import { enmascararDni, enmascararTodo } from './privacidad.js';
import { ESQUEMA_AFECTA, aplicarVigencia } from './vigencia.js';
import { vectorizarDocumento } from './vectores.js';
import { comprimirEnStorage } from './compresion.js';
import { Type, ThinkingLevel } from '@google/genai';
import { supabase, gemini, MODELO, generarConReintentos } from './clientes.js';

const MIN_CARACTERES_POR_PAGINA = 80;
const MAX_BYTES_EN_LINEA = 18 * 1024 * 1024; // más grande: se sube a la Files API de Gemini
const MAX_BYTES_OCR = 48 * 1024 * 1024;      // límite de la Files API para PDFs (50 MB)
const MAX_PAGINAS_OCR = 12; // escaneos largos: se transcriben solo las primeras (límite de salida de la IA)

const TIPOS_CONVOCATORIA = ['contrata_docente', 'cas', 'dl276', 'otro'];
const ESTADOS = ['abierta', 'en_proceso', 'cerrada'];

function esquema(conConvocatoria, acervo) {
  const props = {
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
    numero: {
      type: Type.STRING,
      description: 'Número oficial de ESTE documento (en su encabezado), no el de los documentos que cita. Vacío si no tiene.',
    },
    afecta: ESQUEMA_AFECTA,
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
  };
  const required = ['paginas', 'tipo', 'resumen'];
  if (acervo) {
    props.alcance = { type: Type.STRING, enum: ['general', 'personal'] };
    props.asunto = { type: Type.STRING, description: 'De qué trata, en una frase corta y sin nombres de personas.' };
    required.push('alcance', 'asunto');
  }
  if (conConvocatoria) {
    props.convocatoria = {
      type: Type.OBJECT,
      description: 'A qué proceso (convocatoria) pertenece el documento.',
      properties: {
        accion: { type: Type.STRING, enum: ['existente', 'nueva', 'ninguna'] },
        id: { type: Type.STRING, description: 'Si accion = existente: el id de la lista CONVOCATORIAS.' },
        titulo: { type: Type.STRING, description: 'Si accion = nueva: nombre corto y general del proceso con su año.' },
        tipo: { type: Type.STRING, enum: TIPOS_CONVOCATORIA },
        estado: { type: Type.STRING, enum: ESTADOS, description: 'Estado del proceso según este documento.' },
      },
      required: ['accion'],
    };
    required.push('convocatoria');
  }
  return { type: Type.OBJECT, properties: props, required };
}

const INSTRUCCIONES = `Eres un transcriptor de documentos oficiales peruanos de educación.
Reglas:
- Copia el texto y los números EXACTAMENTE como aparecen, incluso si parecen errores
  (por ejemplo una fecha de término anterior a la de inicio). Nunca corrijas.
- Las tablas van en formato de tabla Markdown.
- Omite firmas y sellos; escribe [firma] o [sello] en su lugar.
- No incluyas nombres ni DNI de personas en "resumen".
- En "cronograma" solo pon filas que estén en el documento.`;

// Si Gemini se niega a copiar (RECITATION) o no transcribe: fichas fieles con todos los datos
const PARAFRASEAR = 'No copies el texto literal. En "paginas", por cada página, escribe una ficha fiel con tus palabras ' +
  'que conserve todos sus datos: número del documento, artículos, fechas, plazos, montos, requisitos, cargos, ' +
  'instituciones y lugares. No incluyas nombres ni DNI de personas. Completa también el resto de los campos.';

const INSTRUCCIONES_ACERVO = `
Sobre "alcance" y "asunto" (acervo de resoluciones, directivas y oficios de la DREA):
- alcance "personal": el acto resuelve la situación de una o pocas personas identificadas
  (licencia, cese, jubilación, reasignación, destaque, encargo de una persona, pago o reintegro, sanción,
  felicitación a alguien, rectificación de datos, recurso de un servidor, etc.).
- alcance "general": se aplica a muchos o a la institución: aprueba o modifica directivas, normas,
  calendarios, cronogramas, procedimientos, comités, cuadros de mérito o plazas de un proceso, lineamientos,
  orientaciones o comunicaciones dirigidas a instituciones educativas, UGEL o docentes en general.
- asunto: frase de hasta 12 palabras que diga qué se dispone, con mayúscula inicial y sin nombres ni DNI.
  Ej.: "Aprueba el cronograma de adjudicación por acto público 2026".
- convocatoria: solo "existente" si el documento es claramente parte de un proceso de la lista; si no, "ninguna".`;

const INSTRUCCIONES_CONVOCATORIA = `
Sobre "convocatoria":
- Un documento pertenece a una convocatoria si es parte de un proceso de selección: contratación
  (docente, CAS, D.L. 276), encargatura de directores, nombramiento, adjudicación de plazas, etc.
- Prefiere UNIR: si trata del mismo tipo de proceso (p. ej. contratación D.L. 276, encargatura de directores)
  de la misma entidad y en fechas cercanas que una de la lista CONVOCATORIAS, usa accion "existente" con su id,
  aunque el año del título difiera (un proceso de 2026 puede contratar "para el periodo 2027").
  Fíjate en los documentos que ya tiene cada convocatoria.
- Solo si es claramente otro proceso, usa accion "nueva" con un título corto y general del
  proceso (p. ej. "Contratación de personal administrativo D.L. 276 - 2027"), no el título del comunicado.
  No pongas el nombre de la entidad (DREA, UGEL...) en el título: ya se muestra aparte.
- Ojo: nombramiento y contratación son procesos distintos aunque ambos sean D.L. 276; igual que
  la renovación de una encargatura frente a un nuevo proceso de selección.
- Documentos de gestión, manuales, boletines, saludos o avisos generales: accion "ninguna".
- tipo: contrata_docente (contrato docente), cas (CAS), dl276 (D.L. 276), otro (encargaturas, directivos, etc.).
- estado: "abierta" si recibe postulaciones; "en_proceso" si está en evaluación, entrevistas o resultados
  preliminares; "cerrada" si son resultados finales o la adjudicación ya concluyó.`;

// JSON de Gemini: a veces llega vacío o con un escape de unicode mal formado
function leerJson(texto) {
  if (!texto?.trim()) throw new Error('La IA no devolvió datos');
  try {
    return JSON.parse(texto);
  } catch {
    return JSON.parse(texto.replace(/\\u(?![0-9a-fA-F]{4})/g, '\\\\u'));
  }
}

// Archivo grande: se sube a la Files API y se referencia por URI
async function subirAGemini(bytes, mime) {
  let f = await gemini.files.upload({ file: new Blob([bytes], { type: mime }), config: { mimeType: mime } });
  for (let i = 0; f.state === 'PROCESSING' && i < 30; i++) {
    await new Promise((r) => setTimeout(r, 2000));
    f = await gemini.files.get({ name: f.name });
  }
  if (f.state === 'FAILED') throw new Error('Gemini no pudo leer el archivo');
  return f;
}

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
  const f = new Date(`${iso}T00:00:00Z`);
  return !Number.isNaN(f.getTime()) && f.toISOString().startsWith(iso) ? iso : null;
}

// Decide la convocatoria según la sugerencia de Gemini. Devuelve su id (o null).
async function resolverConvocatoria(doc, sugerencia, existentes, { soloExistente = false } = {}) {
  if (!sugerencia || sugerencia.accion === 'ninguna') return null;
  if (soloExistente && sugerencia.accion !== 'existente') return null;
  const estado = ESTADOS.includes(sugerencia.estado) ? sugerencia.estado : null;
  if (sugerencia.accion === 'existente') {
    const c = existentes.find((x) => x.id === sugerencia.id);
    if (!c) return null;
    // Avanza el estado (dispara avisos a quienes la siguen); nunca retrocede.
    if (estado && ESTADOS.indexOf(estado) > ESTADOS.indexOf(c.estado)) {
      await supabase.from('convocatorias').update({ estado }).eq('id', c.id);
    }
    return c.id;
  }
  const titulo = String(sugerencia.titulo ?? '').trim();
  if (!titulo) return null;
  const { data, error } = await supabase.from('convocatorias').insert({
    titulo,
    entidad: doc.entidad || 'DREA',
    tipo: TIPOS_CONVOCATORIA.includes(sugerencia.tipo) ? sugerencia.tipo : 'otro',
    estado: estado ?? 'abierta',
    fuente_url: doc.fuente_url,
  }).select('id').single();
  if (error) throw error;
  return data.id;
}

/**
 * Procesa el documento y lo deja publicado ("listo").
 * @param {object} doc fila de documentos (con archivo_path)
 * @param {{ sugerirConvocatoria?: boolean, acervo?: boolean, asunto?: string }} op
 *   sugerirConvocatoria: si el doc no tiene convocatoria, la IA la elige o crea.
 *   acervo: resolución, directiva u oficio del acervo de la DREA. Conserva su tipo, solo se une a una
 *   convocatoria existente y, si trata de una persona, no se indexa su texto (solo número, fecha y enlace).
 *   alcance: fija el alcance en vez de dejarlo a la IA (corrección manual).
 *   maxPaginas: páginas a transcribir de un escaneo largo (más de 12 solo desde la PC, por el límite de 60 s).
 */
export async function procesarDocumento(doc, { sugerirConvocatoria = false, acervo = false, asunto = '', alcance = null, maxPaginas = MAX_PAGINAS_OCR } = {}) {
  await supabase.from('documentos').update({ estado_ingesta: 'procesando' }).eq('id', doc.id);
  let archivoGemini = null;
  try {
    const blob = (await supabase.storage.from('documentos').download(doc.archivo_path)).data;
    if (!blob) throw new Error('No se pudo descargar el archivo');
    const bytes = Buffer.from(await blob.arrayBuffer());
    const mime = doc.mime || blob.type || 'application/pdf';

    // 1) ¿Tiene texto propio?
    const paginasTexto = mime === 'application/pdf' ? await extraerTextoPdf(bytes) : null;
    const tieneTexto = paginasTexto?.length &&
      paginasTexto.every((t) => t.trim().length >= MIN_CARACTERES_POR_PAGINA);
    const origen = tieneTexto ? 'texto' : 'ocr';
    if (!tieneTexto && bytes.length > MAX_BYTES_OCR) {
      throw new Error(`Archivo escaneado muy grande para OCR (${(bytes.length / 1048576).toFixed(1)} MB)`);
    }

    const conConvocatoria = sugerirConvocatoria && !doc.convocatoria_id;
    const existentes = conConvocatoria
      // Solo las de la misma entidad: un proceso de una UGEL nunca se une con uno de la DREA
      ? (await supabase.from('convocatorias').select('id, titulo, entidad, tipo, estado, documentos(titulo, fecha_publicacion)')
        .eq('entidad', doc.entidad || 'DREA')
        .order('creado_en', { ascending: false }).limit(60)).data ?? []
      : [];

    // 2) Gemini: OCR si hace falta + datos estructurados
    const contexto = [
      doc.titulo ? `Título publicado: ${doc.titulo}` : '',
      asunto ? `Descripción publicada: ${asunto}` : '',
      conConvocatoria
        ? `CONVOCATORIAS (con sus documentos más recientes):\n${existentes.map((c) =>
          `- id=${c.id} | ${c.titulo} | ${c.entidad} | ${c.tipo} | ${c.estado}` +
          (c.documentos ?? [])
            .sort((a, b) => String(b.fecha_publicacion).localeCompare(String(a.fecha_publicacion)))
            .slice(0, 4)
            .map((d) => `\n    · ${String(d.fecha_publicacion).slice(0, 10)} ${d.titulo}`).join('')).join('\n') || '- (ninguna)'}`
        : '',
    ].filter(Boolean).join('\n\n');
    if (!tieneTexto && bytes.length > MAX_BYTES_EN_LINEA) archivoGemini = await subirAGemini(bytes, mime);
    const partes = tieneTexto
      ? [{ text: `${contexto}\n\nTexto del documento por páginas:\n\n${paginasTexto.map((t, i) => `--- Página ${i + 1} ---\n${t}`).join('\n\n')}\n\nDevuelve "paginas" vacío y completa el resto.` }]
      : [archivoGemini
          ? { fileData: { fileUri: archivoGemini.uri, mimeType: archivoGemini.mimeType } }
          : { inlineData: { mimeType: mime, data: bytes.toString('base64') } },
         { text: `${contexto}\n\n${(paginasTexto?.length ?? 0) > MAX_PAGINAS_OCR
           ? `El documento tiene ${paginasTexto.length} páginas: transcribe solo las páginas 1 a ${MAX_PAGINAS_OCR} y completa los datos con todo el documento.`
           : 'Transcribe cada página y completa los datos.'}` }];

    // Un reintento si la respuesta llega vacía o con JSON roto
    let datos;
    let parafraseado = false;
    for (let intento = 1; ; intento++) {
      try {
        const r = await generarConReintentos({
          model: MODELO,
          contents: [{ role: 'user', parts: partes }],
          config: {
            systemInstruction: INSTRUCCIONES + (conConvocatoria ? INSTRUCCIONES_CONVOCATORIA : '') +
              (acervo ? INSTRUCCIONES_ACERVO : ''),
            responseMimeType: 'application/json',
            responseSchema: esquema(conConvocatoria, acervo),
            temperature: 0,
            thinkingConfig: { thinkingLevel: ThinkingLevel.LOW },
          },
        });
        if (!r.text) throw new Error(`La IA no devolvió datos (${r.candidates?.[0]?.finishReason ?? r.promptFeedback?.blockReason ?? '?'})`);
        // Postgres no acepta el carácter nulo en text/jsonb
        datos = leerJson(r.text?.replace(/\\u0000/g, ''));
        // Escaneo sin páginas transcritas: se reintenta con fichas por página
        if (!tieneTexto && intento < 2 && !datos.paginas?.some((p) => p.texto?.trim())) {
          partes[partes.length - 1] = { text: `${contexto}\n\n${PARAFRASEAR}` };
          parafraseado = true;
          continue;
        }
        break;
      } catch (e) {
        if (intento >= 2 || !(e instanceof SyntaxError || /no devolvió/.test(e.message))) throw e;
        // RECITATION: Gemini no copia textos que ya circulan en la web. Se piden fichas con sus datos.
        if (/RECITATION/.test(e.message) && !tieneTexto) {
          partes[partes.length - 1] = { text: `${contexto}\n\n${PARAFRASEAR}` };
          parafraseado = true;
        }
      }
    }

    // Escaneos largos (solo desde la PC, sin el límite de 60 s): el resto de páginas por tandas
    const totalPaginas = paginasTexto?.length ?? 0;
    if (!tieneTexto && maxPaginas > MAX_PAGINAS_OCR && totalPaginas > MAX_PAGINAS_OCR) {
      datos.paginas ??= [];
      for (let a = MAX_PAGINAS_OCR + 1; a <= Math.min(totalPaginas, maxPaginas); a += MAX_PAGINAS_OCR) {
        const b = Math.min(a + MAX_PAGINAS_OCR - 1, totalPaginas, maxPaginas);
        const hechas = new Set(datos.paginas.map((p) => p.pagina));
        if (hechas.has(b)) continue; // la IA ya transcribió esta tanda en la primera llamada
        const pedido = (fichas) => generarConReintentos({
          model: MODELO,
          contents: [{ role: 'user', parts: [partes[0], { text: fichas
            ? `Solo de las páginas ${a} a ${b}. ${PARAFRASEAR}`
            : `Transcribe solo las páginas ${a} a ${b}.` }] }],
          config: {
            systemInstruction: INSTRUCCIONES,
            responseMimeType: 'application/json',
            responseSchema: { type: Type.OBJECT, properties: { paginas: esquema(false, false).properties.paginas }, required: ['paginas'] },
            temperature: 0,
            thinkingConfig: { thinkingLevel: ThinkingLevel.LOW },
          },
        });
        try {
          let r = await pedido(parafraseado);
          if (!r.text && !parafraseado) r = await pedido(true);
          if (r.text) {
            datos.paginas.push(...(leerJson(r.text.replace(/\\u0000/g, '')).paginas ?? [])
              .filter((p) => p.pagina >= a && p.pagina <= b && !hechas.has(p.pagina)));
          }
        } catch { /* las primeras páginas ya bastan para publicar */ }
      }
    }
    if (parafraseado) datos.texto_parafraseado = true; // fichas de la IA, no el texto literal

    // Los DNI se ocultan antes de entrar al índice (Ley N.° 29733)
    datos = enmascararTodo(datos);
    const paginas = (tieneTexto
      ? paginasTexto.map((texto, i) => ({ pagina: i + 1, texto: texto.replace(/\u0000/g, '') }))
      : datos.paginas ?? []).map((p) => ({ ...p, texto: enmascararDni(p.texto) }));

    // Acervo: un acto sobre una persona no se indexa ni se guarda (queda el enlace a la DREA)
    if (acervo && alcance) datos.alcance = alcance;
    const personal = acervo && datos.alcance === 'personal';
    if (personal) {
      paginas.length = 0;
      datos.cronograma = [];
    }

    // 3) Convocatoria (antes del cronograma, para enlazarlo)
    const convocatoriaId = conConvocatoria && !personal
      ? await resolverConvocatoria(doc, datos.convocatoria, existentes, { soloExistente: acervo })
      : doc.convocatoria_id ?? null;

    // 4) Guardar (reemplaza lo anterior si se reprocesa)
    await supabase.from('fragmentos').delete().eq('documento_id', doc.id);
    await supabase.from('cronograma').delete().eq('documento_id', doc.id);

    const frags = paginas.filter((p) => p.texto?.trim())
      .map((p) => ({ documento_id: doc.id, pagina: p.pagina, texto: p.texto }));
    if (frags.length) {
      const { error: e1 } = await supabase.from('fragmentos').insert(frags);
      if (e1) throw e1;
    }

    if (datos.cronograma?.length) {
      const { error: e2 } = await supabase.from('cronograma').insert(
        datos.cronograma.map((c, i) => ({
          documento_id: doc.id,
          convocatoria_id: convocatoriaId,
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
    const cambios = {
      estado_ingesta: 'listo', // dispara los avisos (trigger)
      convocatoria_id: convocatoriaId,
      origen_texto: origen,
      tipo: acervo ? doc.tipo : datos.tipo ?? doc.tipo,
      numero: doc.numero ?? datos.numero ?? null,
      resumen: datos.resumen,
      datos,
    };
    if (acervo) {
      // "RDRS N.° 00733-2026-GRA/GOB-GG-GRDS-DREA-DR." -> "RDRS N.° 00733-2026 — Aprueba ..."
      const corto = String(doc.numero ?? datos.numero ?? '').replace(/[-\s]*GRA\b.*$/i, '').replace(/[.\s]+$/, '').trim();
      const tema = String(datos.asunto || asunto || '').trim().replace(/\.$/, '');
      if (tema) cambios.titulo = (corto ? `${corto} — ${tema}` : tema).slice(0, 300);
    }
    if (personal) {
      cambios.datos = { alcance: 'personal', asunto: datos.asunto, numero: datos.numero ?? null };
      cambios.archivo_path = null; // se abre el original en la web de la DREA
    }
    if (!cambios.numero) cambios.datos = { ...cambios.datos, sin_numero: true }; // revisado: no trae número propio
    await supabase.from('documentos').update(cambios).eq('id', doc.id);

    // 5) Vectores para la búsqueda semántica (si falla, scripts/vectorizar.mjs los completa después)
    await vectorizarDocumento(doc.id, cambios.titulo ?? doc.titulo).catch(() => 0);
    if (personal) await supabase.storage.from('documentos').remove([doc.archivo_path]);
    // 6) Escaneos: se guarda una copia más liviana (después de leerlos, para que el OCR use la original)
    else if (origen === 'ocr' && mime === 'application/pdf') await comprimirEnStorage(supabase, doc.archivo_path, bytes).catch(() => null);

    // Vigencia: marca los documentos anteriores que este modifica, deja sin efecto o deroga
    const vigencia = await aplicarVigencia({ ...doc, ...cambios }, datos.afecta).catch(() => []);

    return { ok: true, origen, paginas: paginas.length, cronograma: datos.cronograma?.length ?? 0, convocatoria_id: convocatoriaId, sugerencia: datos.convocatoria, alcance: datos.alcance, titulo: cambios.titulo, vigencia };
  } catch (e) {
    await supabase.from('documentos').update({ estado_ingesta: 'error' }).eq('id', doc.id);
    throw e;
  } finally {
    if (archivoGemini) await gemini.files.delete({ name: archivoGemini.name }).catch(() => {});
  }
}
