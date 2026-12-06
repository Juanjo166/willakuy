// Lector de los avisos públicos de la DREA Ayacucho (https://dreayacucho.gob.pe/avisos)
// e importador a Willakuy. Lo usan /api/importar-drea (cada hora) y scripts/importar-drea.mjs.
// El robots.txt del sitio permite el acceso; su Content-Signal prohíbe entrenar IA (no lo hacemos).
import { pedir, pausa, decodificar, textoPlano, yaImportadas, procesarPublicaciones } from './importador.js';

const BASE = 'https://dreayacucho.gob.pe';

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
      avisos.push({
        url, titulo, fecha, entidad: 'DREA', carpeta: 'drea',
        portada: portada ? new URL(portada, BASE).href : null,
      });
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
  return unicos.map((origen) => ({ origen }));
}

/**
 * Importa los avisos publicados desde `desde` (ISO), del más antiguo al más nuevo,
 * para que el estado de cada convocatoria avance en orden.
 * @param {{ desde: string, maxPaginas?: number, limite?: number, hastaMs?: number, log?: Function }} op
 */
export async function importarAvisos({ desde, maxPaginas = 20, limite = Infinity, hastaMs = Infinity, log = () => {} }) {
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

  const hechos = await yaImportadas(avisos.map((a) => a.url));
  const nuevos = avisos.filter((a) => !hechos.has(a.url));
  return procesarPublicaciones(nuevos, { archivosDe: archivosDelAviso, limite, hastaMs, log });
}

// ---------------------------------------------------------------
// Acervo documentario: https://dreayacucho.gob.pe/documentos
// Resoluciones, directivas y oficios. Cada uno se clasifica al leerlo:
//  - alcance general: se indexa completo y el asistente puede usarlo;
//  - sobre una persona (licencia, cese, reasignación...): solo número, fecha y enlace a la DREA.
// ---------------------------------------------------------------
export const CATEGORIAS_ACERVO = [
  { id: 2, tipo: 'resolucion', nombre: 'Resoluciones' },
  { id: 3, tipo: 'directiva', nombre: 'Directivas' },
  { id: 1, tipo: 'oficio', nombre: 'Documentos de interés' },
];

/** Una página de una categoría: [{ url, titulo, asunto, fecha, tipo }] (más recientes primero). */
export async function listarDocumentos(categoria, pagina = 1) {
  const html = await (await pedir(`${BASE}/documentos?tipo%5B0%5D=${categoria.id}&page=${pagina}`)).text();
  const docs = [];
  const re = /<a target="_blank"[^>]*href="(\/storage\/documentos\/[^"]+)"[^>]*>([\s\S]*?)<\/a>/g;
  for (const [, ruta, cuerpo] of html.matchAll(re)) {
    const fecha = fechaLima(textoPlano(cuerpo));
    if (!fecha) continue;
    const titulo = textoPlano(cuerpo.match(/font-semibold uppercase[^>]*>([\s\S]*?)<\/div>/)?.[1] ?? '');
    const asunto = textoPlano(cuerpo.match(/min-h-\[2\.5rem\][^>]*>([\s\S]*?)<\/div>/)?.[1] ?? '');
    const url = new URL(decodificar(ruta), BASE).href;
    if (!titulo || docs.some((d) => d.url === url)) continue;
    // A veces el título publicado es solo "PDF": el número lo saca la IA del documento
    const sinNumero = /^pdf$/i.test(titulo);
    docs.push({
      url, asunto, fecha, tipo: categoria.tipo, entidad: 'DREA', carpeta: 'drea-acervo', acervo: true,
      titulo: sinNumero ? asunto.slice(0, 150) || 'Documento de la DREA' : titulo,
      numero: sinNumero ? null : titulo,
    });
  }
  return docs;
}

/**
 * Importa el acervo publicado desde `desde` (ISO), del más antiguo al más nuevo.
 * @param {{ desde: string, categorias?: number[], maxPaginas?: number, limite?: number,
 *           paginasOcr?: number, hastaMs?: number, ver?: boolean, log?: Function }} op
 *   ver = solo lista lo que importaría; paginasOcr = páginas a transcribir de un escaneo largo (desde la PC)
 */
export async function importarAcervo({ desde, categorias, maxPaginas = 30, paginasOcr, limite = Infinity, hastaMs = Infinity, ver = false, log = () => {} }) {
  const docs = [];
  for (const cat of CATEGORIAS_ACERVO.filter((c) => !categorias || categorias.includes(c.id))) {
    let n = 0;
    for (let p = 1; p <= maxPaginas; p++) {
      const pagina = await listarDocumentos(cat, p);
      await pausa();
      if (!pagina.length) break;
      const recientes = pagina.filter((d) => d.fecha >= desde);
      docs.push(...recientes);
      n += recientes.length;
      if (pagina.at(-1).fecha < desde) break;
    }
    log(`${cat.nombre}: ${n} desde ${desde.slice(0, 10)}`);
  }
  docs.sort((a, b) => a.fecha.localeCompare(b.fecha));

  const hechos = await yaImportadas(docs.map((d) => d.url));
  const nuevos = docs.filter((d) => !hechos.has(d.url));
  if (ver) {
    for (const d of nuevos) log(`· ${d.fecha.slice(0, 10)} [${d.tipo}] ${d.titulo} — ${d.asunto}`);
    return { revisados: 0, nuevos: nuevos.length, publicados: 0, errores: [], pendientes: nuevos.length };
  }
  // La publicación es el propio PDF: no hay página de detalle
  return procesarPublicaciones(nuevos, { archivosDe: async (d) => [{ origen: d.url }], limite, hastaMs, maxPaginas: paginasOcr, log });
}
