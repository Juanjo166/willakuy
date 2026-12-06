// Partes comunes de los importadores automáticos (DREA y UGEL):
// descarga de archivos, creación del documento y procesamiento con IA.
//
// Buenas prácticas con los sitios oficiales: se identifica como WillakuyBot, hace pocas
// peticiones y con pausa entre ellas, y cada documento enlaza a su publicación original.
import { createHash } from 'node:crypto';
import { supabase } from './clientes.js';
import { procesarDocumento } from './ingesta.js';

export const UA = { 'User-Agent': 'WillakuyBot/1.0 (+https://willakuy.lat; avisos oficiales para docentes)' };
const PAUSA_MS = 800;
const MAX_BYTES = 40 * 1024 * 1024;

export const pausa = (ms = PAUSA_MS) => new Promise((r) => setTimeout(r, ms));

export const decodificar = (s) => s
  .replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#0?39;/g, "'").replace(/&lt;/g, '<')
  .replace(/&gt;/g, '>').replace(/&nbsp;/g, ' ')
  .replace(/&#8211;/g, '–').replace(/&#8212;/g, '—').replace(/&#8220;|&#8221;/g, '"').replace(/&#8216;|&#8217;/g, "'")
  .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)));

export const textoPlano = (html) => decodificar(String(html).replace(/<!--[\s\S]*?-->/g, ' ').replace(/<[^>]+>/g, ' '))
  .replace(/\s+/g, ' ').trim();

export const TIEMPO_MAX_MS = 15000; // una web que no responde no debe colgar la importación

export async function pedir(url, ms = TIEMPO_MAX_MS) {
  const r = await fetch(url, { headers: UA, signal: AbortSignal.timeout(ms) });
  if (!r.ok) throw new Error(`${r.status} al leer ${url}`);
  return r;
}

// Tipo real del archivo por sus primeros bytes (Google Drive responde "octet-stream")
function tipoArchivo(bytes, url) {
  if (bytes.subarray(0, 4).toString('latin1') === '%PDF') return { ext: 'pdf', mime: 'application/pdf' };
  if (bytes[0] === 0xff && bytes[1] === 0xd8) return { ext: 'jpg', mime: 'image/jpeg' };
  if (bytes.subarray(0, 4).toString('hex') === '89504e47') return { ext: 'png', mime: 'image/png' };
  if (bytes.subarray(8, 12).toString('latin1') === 'WEBP') return { ext: 'webp', mime: 'image/webp' };
  throw new Error(`Formato no soportado: ${url}`);
}

const limpiarNombre = (s) => s.normalize('NFD').replace(/[̀-ͯ]/g, '')
  .replace(/[^A-Za-z0-9._-]+/g, '-').replace(/-+/g, '-').slice(-80);

/**
 * Descarga un archivo y crea el documento "pendiente". Devuelve la fila o null si ya existía.
 * @param pub     { url, titulo, fecha, entidad, carpeta }
 * @param archivo { origen, descarga?, nombre? }  origen = URL pública (clave para no duplicar)
 */
async function crearDocumento(pub, archivo, indice, total) {
  const { data: ya } = await supabase.from('documentos').select('id').eq('archivo_origen', archivo.origen).maybeSingle();
  if (ya) return null;

  const r = await pedir(archivo.descarga ?? archivo.origen, 45000); // archivos grandes: más tiempo
  const bytes = Buffer.from(await r.arrayBuffer());
  if (bytes.length > MAX_BYTES) throw new Error(`Archivo muy grande (${(bytes.length / 1048576).toFixed(1)} MB)`);
  const { ext, mime } = tipoArchivo(bytes, archivo.origen);

  // Nombre único y válido para Storage
  const base = limpiarNombre(archivo.nombre ?? decodeURIComponent(new URL(archivo.origen).pathname.split('/').pop()))
    .replace(/\.[A-Za-z0-9]+$/, '');
  const hash = createHash('sha1').update(archivo.origen).digest('hex').slice(0, 8);
  const ruta = pub.carpeta === 'drea'
    ? `drea/${pub.fecha.slice(0, 4)}/${new URL(archivo.origen).pathname.split('/').pop()}` // como antes
    : `${pub.carpeta}/${pub.fecha.slice(0, 4)}/${hash}-${base}.${ext}`;
  const subida = await supabase.storage.from('documentos').upload(ruta, bytes, { contentType: mime, upsert: true });
  if (subida.error) throw subida.error;

  const titulo = total > 1 ? `${pub.titulo} (${indice + 1} de ${total})` : pub.titulo;
  const { data, error } = await supabase.from('documentos').insert({
    titulo: titulo.slice(0, 300),
    tipo: pub.tipo ?? 'comunicado',
    numero: pub.numero?.slice(0, 200) ?? null,
    entidad: pub.entidad,
    fecha_publicacion: pub.fecha,
    fuente_url: pub.url,
    archivo_path: ruta,
    archivo_origen: archivo.origen,
    mime,
    estado_ingesta: 'pendiente',
  }).select('*').single();
  if (error) throw error;
  return data;
}

/** URLs de publicaciones que ya tienen documentos: no se vuelven a abrir. */
export async function yaImportadas(urls) {
  const hechas = new Set();
  for (let i = 0; i < urls.length; i += 100) {
    const { data } = await supabase.from('documentos').select('fuente_url').in('fuente_url', urls.slice(i, i + 100));
    for (const d of data ?? []) hechas.add(d.fuente_url);
  }
  return hechas;
}

/**
 * Descarga, crea y procesa con IA los archivos de cada publicación (en el orden dado).
 * @param pubs        publicaciones nuevas, de la más antigua a la más reciente
 * @param archivosDe  async (pub) => [{ origen, descarga?, nombre? }]
 */
export async function procesarPublicaciones(pubs, { archivosDe, limite = Infinity, hastaMs = Infinity, maxPaginas, log = () => {} }) {
  const resultado = { revisados: 0, nuevos: 0, publicados: 0, errores: [], pendientes: 0 };
  for (const pub of pubs) {
    if (resultado.nuevos >= limite || Date.now() > hastaMs) { resultado.pendientes++; continue; }
    resultado.revisados++;
    try {
      await pausa();
      const archivos = await archivosDe(pub);
      if (!archivos.length) { log(`· sin archivos: ${pub.titulo}`); continue; }
      for (const [i, archivo] of archivos.entries()) {
        await pausa();
        const doc = await crearDocumento(pub, archivo, i, archivos.length);
        if (!doc) continue;
        resultado.nuevos++;
        try {
          const r = await procesarDocumento(doc, { sugerirConvocatoria: true, acervo: pub.acervo, asunto: pub.asunto, maxPaginas });
          resultado.publicados++;
          if (r.alcance === 'personal') resultado.personales = (resultado.personales ?? 0) + 1;
          log(`✓ [${pub.entidad}] ${r.titulo ?? doc.titulo} [${r.origen}, ${r.paginas} pág.${r.alcance ? `, ${r.alcance}` : ''}, cronograma ${r.cronograma}, conv: ${r.sugerencia?.accion ?? '-'}${r.sugerencia?.titulo ? ` «${r.sugerencia.titulo}»` : ''}]`);
        } catch (e) {
          resultado.errores.push({ titulo: doc.titulo, error: String(e?.message ?? e) });
          log(`✗ ${doc.titulo}: ${e?.message ?? e}`);
        }
      }
    } catch (e) {
      resultado.errores.push({ titulo: pub.titulo, error: String(e?.message ?? e) });
      log(`✗ ${pub.titulo}: ${e?.message ?? e}`);
    }
  }
  return resultado;
}
