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
