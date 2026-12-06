// Lector de los avisos públicos de la DREA Ayacucho (https://dreayacucho.gob.pe/avisos)
// e importador a Willakuy. Lo usan /api/importar-drea (cada hora) y scripts/importar-drea.mjs.
//
// Buenas prácticas con el sitio: se identifica como WillakuyBot, hace pocas peticiones
// y con pausa entre ellas, y cada documento enlaza a su aviso original (fuente_url).
// El robots.txt del sitio permite el acceso; su Content-Signal prohíbe entrenar IA (no lo hacemos).
import { supabase } from './clientes.js';
import { procesarDocumento } from './ingesta.js';

const BASE = 'https://dreayacucho.gob.pe';
const UA = { 'User-Agent': 'WillakuyBot/1.0 (+https://willakuy.lat; avisos oficiales para docentes)' };
const PAUSA_MS = 800;
const MAX_BYTES = 40 * 1024 * 1024;

const pausa = (ms = PAUSA_MS) => new Promise((r) => setTimeout(r, ms));

const decodificar = (s) => s
  .replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#0?39;/g, "'").replace(/&lt;/g, '<')
  .replace(/&gt;/g, '>').replace(/&nbsp;/g, ' ')
  .replace(/&#(\d+);/g, (_, n) => String.fromCharCode(Number(n)));

const textoPlano = (html) => decodificar(html.replace(/<!--[\s\S]*?-->/g, ' ').replace(/<[^>]+>/g, ' '))
  .replace(/\s+/g, ' ').trim();

async function pedir(url) {
  const r = await fetch(url, { headers: UA });
  if (!r.ok) throw new Error(`${r.status} al leer ${url}`);
  return r;
}

// "04/12/2026 04:51 PM" (hora de Lima) -> ISO
function fechaLima(s) {
  const m = s.match(/(\d{2})\/(\d{2})\/(\d{4})\s+(\d{1,2}):(\d{2})\s*(AM|PM)/i);
  if (!m) return null;
  let [, d, mo, a, h, mi, ap] = m;
  h = Number(h) % 12 + (ap.toUpperCase() === 'PM' ? 12 : 0);
  return new Date(Date.UTC(+a, +mo - 1, +d, h + 5, +mi)).toISOString(); // Lima = UTC-5
}

/** Una página del listado: [{ url, titulo, fecha, portada }] (más recientes primero). */
export async function listarAvisos(pagina = 1) {
  const html = await (await pedir(`${BASE}/avisos?page=${pagina}`)).text();
  const avisos = [];
  const re = /<a\b[^>]*href="(https:\/\/dreayacucho\.gob\.pe\/avisos\/[^"?#]+)"[^>]*>([\s\S]*?)<\/a>/g;
  for (const [, url, cuerpo] of html.matchAll(re)) {
    const texto = textoPlano(cuerpo);
    const fecha = fechaLima(texto);
    if (!fecha) continue;
    const titulo = texto
      .replace(/\d{2}\/\d{2}\/\d{4}\s+\d{1,2}:\d{2}\s*(AM|PM)/i, '')
      .replace(/Ver detalles?\s*$/i, '')
      .trim();
    const portada = cuerpo.match(/url\(([^)]+)\)/)?.[1];
    if (!avisos.some((a) => a.url === url)) {
      avisos.push({ url, titulo, fecha, portada: portada ? new URL(portada, BASE).href : null });
    }
  }
  return avisos;
}

/** Archivos adjuntos de un aviso: PDFs e imágenes subidas por la DREA. */
export async function archivosDelAviso(aviso) {
  const html = await (await pedir(aviso.url)).text();
  const urls = [...html.matchAll(/(?:href|src)="([^"]*\/storage\/files\/[^"]+\.(?:pdf|jpe?g|png|webp))"/gi)]
    .map(([, u]) => new URL(decodificar(u), BASE).href);
  const unicos = [...new Set(urls)];
  // Si el aviso no adjunta archivos, la imagen de portada suele ser el comunicado escaneado.
  if (!unicos.length && aviso.portada) unicos.push(aviso.portada);
  return unicos;
}

const MIME = { pdf: 'application/pdf', jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp' };

/** Descarga un archivo y crea el documento "pendiente". Devuelve la fila o null si ya existía. */
async function crearDocumento(aviso, archivoUrl, indice, total) {
  const { data: ya } = await supabase.from('documentos').select('id').eq('archivo_origen', archivoUrl).maybeSingle();
  if (ya) return null;

  const r = await pedir(archivoUrl);
  const bytes = Buffer.from(await r.arrayBuffer());
  if (bytes.length > MAX_BYTES) throw new Error(`Archivo muy grande (${(bytes.length / 1048576).toFixed(1)} MB)`);
  const ext = archivoUrl.split('.').pop().toLowerCase();
  const mime = MIME[ext] ?? 'application/pdf';
  const ruta = `drea/${aviso.fecha.slice(0, 4)}/${archivoUrl.split('/').pop()}`;
  const subida = await supabase.storage.from('documentos').upload(ruta, bytes, { contentType: mime, upsert: true });
  if (subida.error) throw subida.error;

  const titulo = total > 1 ? `${aviso.titulo} (${indice + 1} de ${total})` : aviso.titulo;
  const { data, error } = await supabase.from('documentos').insert({
    titulo: titulo.slice(0, 300),
    tipo: 'comunicado',
    entidad: 'DREA',
    fecha_publicacion: aviso.fecha,
    fuente_url: aviso.url,
    archivo_path: ruta,
    archivo_origen: archivoUrl,
    mime,
    estado_ingesta: 'pendiente',
  }).select('*').single();
  if (error) throw error;
  return data;
}

/**
 * Importa los avisos publicados desde `desde` (ISO), del más antiguo al más nuevo,
 * para que el estado de cada convocatoria avance en orden.
 * @param {{ desde: string, maxPaginas?: number, limite?: number, hastaMs?: number, log?: Function }} op
 */
export async function importarAvisos({ desde, maxPaginas = 20, limite = Infinity, hastaMs = Infinity, log = () => {} }) {
  // 1) Recorre el listado hasta pasar la fecha de corte
  const avisos = [];
  for (let p = 1; p <= maxPaginas; p++) {
    const pagina = await listarAvisos(p);
    if (!pagina.length) break;
    avisos.push(...pagina.filter((a) => a.fecha >= desde));
    if (pagina.at(-1).fecha < desde) break;
    await pausa();
  }
  avisos.sort((a, b) => a.fecha.localeCompare(b.fecha));
  log(`${avisos.length} avisos desde ${desde.slice(0, 10)}`);

  // 2) Avisos ya importados (por su página): no se vuelven a abrir
  const { data: hechos } = await supabase.from('documentos').select('fuente_url').in('fuente_url', avisos.map((a) => a.url));
  const importados = new Set((hechos ?? []).map((d) => d.fuente_url));

  const resultado = { revisados: 0, nuevos: 0, publicados: 0, errores: [], pendientes: 0 };
  for (const aviso of avisos) {
    if (importados.has(aviso.url)) continue;
    if (resultado.nuevos >= limite || Date.now() > hastaMs) { resultado.pendientes++; continue; }
    resultado.revisados++;
    try {
      await pausa();
      const archivos = await archivosDelAviso(aviso);
      if (!archivos.length) { log(`· sin archivos: ${aviso.titulo}`); continue; }
      for (const [i, url] of archivos.entries()) {
        await pausa();
        const doc = await crearDocumento(aviso, url, i, archivos.length);
        if (!doc) continue;
        resultado.nuevos++;
        try {
          const r = await procesarDocumento(doc, { sugerirConvocatoria: true });
          resultado.publicados++;
          log(`✓ ${doc.titulo} [${r.origen}, ${r.paginas} pág., cronograma ${r.cronograma}, conv: ${r.sugerencia?.accion ?? '-'}${r.sugerencia?.titulo ? ` «${r.sugerencia.titulo}»` : ''}]`);
        } catch (e) {
          resultado.errores.push({ titulo: doc.titulo, error: String(e?.message ?? e) });
          log(`✗ ${doc.titulo}: ${e?.message ?? e}`);
        }
      }
    } catch (e) {
      resultado.errores.push({ titulo: aviso.titulo, error: String(e?.message ?? e) });
      log(`✗ ${aviso.titulo}: ${e?.message ?? e}`);
    }
  }
  return resultado;
}
