// Importador de las 11 UGEL de Ayacucho. Cada web publica de una forma distinta, así que
// cada fuente tiene un "tipo" de lector:
//   wordpress  API estándar de WordPress (/wp-json/wp/v2/posts)
//   descargas  plugin "Download Monitor" de WordPress (/wp-json/wp/v2/dlm_download)
//   rss        feed RSS de Joomla (categorías o K2)
//   gobpe      plataforma gob.pe ("Informes y publicaciones"), por su buscador en JSON
// Luego la IA deja solo lo que interesa a docentes y se descargan los archivos de cada
// publicación: PDFs, archivos de Google Drive o, si no hay, las imágenes del comunicado.
// Lo usan /api/importar-ugel (cada hora) y scripts/importar-ugel.mjs.
// Los robots.txt de estos sitios permiten el acceso a estas rutas. En gob.pe no se usa el
// parámetro "sheet" (prohibido en su robots.txt): solo se lee la primera página de resultados.
import { Type, ThinkingLevel } from '@google/genai';
import { MODELO, generarConReintentos } from './clientes.js';
import { UA, TIEMPO_MAX_MS, pedir, pausa, decodificar, textoPlano, yaImportadas, procesarPublicaciones } from './importador.js';

// Para sumar otra UGEL basta agregarla aquí (entidad = el mismo nombre que usa la app).
export const FUENTES = [
  { entidad: 'UGEL Huamanga', tipo: 'wordpress', base: 'https://ugelhuamanga.gob.pe', carpeta: 'ugel-huamanga' },
  { entidad: 'UGEL Huanca Sancos', tipo: 'wordpress', base: 'https://ugelhuancasancos.gob.pe', carpeta: 'ugel-huanca-sancos' },
  { entidad: 'UGEL Lucanas', tipo: 'wordpress', base: 'https://www.ugelucanas.gob.pe', carpeta: 'ugel-lucanas' },
  { entidad: 'UGEL Páucar del Sara Sara', tipo: 'wordpress', base: 'https://ugelpaucardelsarasara.gob.pe', carpeta: 'ugel-paucar' },
  { entidad: 'UGEL Parinacochas', tipo: 'wordpress', base: 'https://ugelparinacochas.gob.pe', carpeta: 'ugel-parinacochas' },
  { entidad: 'UGEL Sucre', tipo: 'descargas', base: 'https://ugelsucre.gob.pe', carpeta: 'ugel-sucre' },
  {
    entidad: 'UGEL La Mar', tipo: 'rss', base: 'http://www.ugelamar.edu.pe', carpeta: 'ugel-la-mar',
    feeds: ['/index.php/ugel-307/documentos/avisos?format=feed&type=rss',
      '/index.php/ugel-307/documentos/comunicados?format=feed&type=rss'],
  },
  {
    entidad: 'UGEL Huanta', tipo: 'rss', base: 'https://ugelhuanta.gob.pe', carpeta: 'ugel-huanta',
    feeds: ['/portal/index.php/component/k2/itemlist?format=feed&type=rss'],
  },
  { entidad: 'UGEL Cangallo', tipo: 'gobpe', slug: 'ugelcangallo', carpeta: 'ugel-cangallo' },
  { entidad: 'UGEL Víctor Fajardo', tipo: 'gobpe', slug: 'ugelfajardo', carpeta: 'ugel-fajardo' },
  { entidad: 'UGEL Vilcas Huamán', tipo: 'gobpe', slug: 'ugelvilcashuaman', carpeta: 'ugel-vilcas' },
];

const sinEmoji = (s) => s.replace(/^[\p{Extended_Pictographic}️\s]+/u, '').trim();
const base = (f, x) => ({ entidad: f.entidad, carpeta: f.carpeta, tipo: f.tipo, ...x });

async function leerJson(url) {
  const r = await fetch(url, { headers: UA, signal: AbortSignal.timeout(TIEMPO_MAX_MS) });
  if (r.status === 400) return null; // página fuera de rango (WordPress)
  if (!r.ok) throw new Error(`${r.status} al leer ${url}`);
  return { datos: await r.json(), paginas: Number(r.headers.get('x-wp-totalpages') ?? 1) };
}

// ---------------------------------------------------------------------------
// Lectores
// ---------------------------------------------------------------------------
async function listarWordpress(f, desde, tipoPost = 'posts', maxPaginas = 5) {
  const pubs = [];
  for (let p = 1; p <= maxPaginas; p++) {
    const r = await leerJson(`${f.base}/wp-json/wp/v2/${tipoPost}?after=${encodeURIComponent(desde.slice(0, 19))}` +
      `&per_page=100&page=${p}&orderby=date&order=asc&_fields=id,date_gmt,link,title,content`);
    if (!r) break;
    for (const x of r.datos) {
      const url = tipoPost === 'posts' ? x.link : x.link.replace(/\?.*$/, '');
      pubs.push(base(f, {
        url,
        titulo: sinEmoji(textoPlano(x.title.rendered)),
        fecha: new Date(`${x.date_gmt}Z`).toISOString(),
        contenido: x.content?.rendered ?? '',
        // Download Monitor: el enlace de la descarga ES el archivo
        archivos: tipoPost === 'dlm_download' ? [{ origen: url }] : null,
      }));
    }
    if (r.datos.length < 100 || p >= r.paginas) break;
    await pausa();
  }
  return pubs;
}

const cdata = (s = '') => s.replace(/^\s*<!\[CDATA\[([\s\S]*?)\]\]>\s*$/, '$1');

async function listarRss(f, desde) {
  const pubs = [];
  for (const feed of f.feeds) {
    const xml = await (await pedir(new URL(feed, f.base).href)).text();
    for (const item of xml.split(/<item>/).slice(1)) {
      const campo = (n) => cdata(item.match(new RegExp(`<${n}>([\\s\\S]*?)</${n}>`))?.[1]);
      const fecha = new Date(campo('pubDate')).toISOString();
      if (fecha < desde) continue;
      pubs.push(base(f, {
        url: decodificar(campo('link').trim()),
        titulo: sinEmoji(textoPlano(decodificar(campo('title')))),
        fecha,
        contenido: decodificar(campo('description')), // el HTML viene escapado
      }));
    }
    await pausa();
  }
  return pubs;
}

const MESES = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto',
  'setiembre', 'octubre', 'noviembre', 'diciembre'];
function fechaTexto(s) { // "4 de diciembre de 2026" -> mediodía en Lima
  const m = String(s).toLowerCase().match(/(\d{1,2}) de (\p{L}+) de (\d{4})/u);
  if (!m) return null;
  const mes = MESES.indexOf(m[2] === 'septiembre' ? 'setiembre' : m[2]);
  return mes < 0 ? null : new Date(Date.UTC(+m[3], mes, +m[1], 17)).toISOString();
}

async function listarGobpe(f, desde) {
  const r = await leerJson(`https://www.gob.pe/busquedas.json?contenido%5B%5D=publicaciones` +
    `&institucion%5B%5D=${f.slug}&sort_by=recent`);
  return (r?.datos?.data?.attributes?.results ?? [])
    .filter((x) => x.searchable_type === 'Report')
    .map((x) => base(f, {
      url: new URL(x.url.match(/href="([^"]+)"/)?.[1] ?? '', 'https://www.gob.pe').href,
      titulo: textoPlano(x.name_with_parent ?? ''),
      fecha: fechaTexto(x.publication),
      contenido: x.content ?? '',
    }))
    .filter((p) => p.fecha && p.fecha >= desde && p.titulo);
}

/** Publicaciones de una UGEL desde `desde` (ISO). */
export async function listarPublicaciones(f, desde) {
  if (f.tipo === 'rss') return listarRss(f, desde);
  if (f.tipo === 'gobpe') return listarGobpe(f, desde);
  return listarWordpress(f, desde, f.tipo === 'descargas' ? 'dlm_download' : 'posts');
}

// ---------------------------------------------------------------------------
// Archivos de una publicación
// ---------------------------------------------------------------------------
const idDrive = (u) => u.match(/drive\.google\.com\/(?:file\/d\/|open\?id=|uc\?(?:[^"]*&)?id=)([\w-]{20,})/)?.[1];

function absoluta(u, desde) {
  try { return new URL(decodificar(u), desde).href; } catch { return null; }
}

function enlacesArchivos(html, desde) {
  const archivos = [];
  for (const [, crudo] of html.matchAll(/href="([^"]+)"/gi)) {
    const u = absoluta(crudo, desde);
    if (!u) continue;
    const id = idDrive(u);
    if (id) {
      archivos.push({
        origen: `https://drive.google.com/file/d/${id}/view`,
        descarga: `https://drive.usercontent.google.com/download?id=${id}&export=download&confirm=t`,
        nombre: `drive-${id}`,
      });
    } else if (/^https?:\/\/[^"]+\.pdf(\?|#|$)/i.test(u)) {
      archivos.push({ origen: u.replace(/#.*$/, '') });
    }
  }
  return archivos;
}

// Imágenes del comunicado (no iconos, logos ni botones)
function imagenesDelContenido(html, desde) {
  return [...html.matchAll(/<img\b[^>]*\bsrc="([^"]+\.(?:jpe?g|png|webp))"/gi)]
    .map(([, u]) => absoluta(u, desde))
    .filter((u) => u && !/\/iconos?\/|logo|icon|boton|descargar|s\.w\.org/i.test(u))
    .map((u) => ({
      origen: u
        .replace(/-\d+x\d+(?=\.\w+$)/, '')                       // WordPress: tamaño original
        .replace(/(\/media\/k2\/items\/cache\/\w+)_\w+(\.jpg)$/i, '$1_XL$2'), // K2: imagen grande
    }));
}

const unicos = (lista) => [...new Map(lista.map((a) => [a.origen, a])).values()];

// PDF mostrado con el visor "PDF Embedder": es el documento de la publicación. (En Lucanas el
// botón "Descarga" a veces apunta a un comunicado anterior, copiado de otra publicación.)
function pdfsDelVisor(html) {
  return [...html.matchAll(/<a\b[^>]*href="([^"]+\.pdf)"[^>]*class="[^"]*pdfemb-viewer/gi),
    ...html.matchAll(/<a\b[^>]*class="[^"]*pdfemb-viewer[^"]*"[^>]*href="([^"]+\.pdf)"/gi)]
    .map(([, u]) => ({ origen: decodificar(u) }));
}

// gob.pe: los adjuntos están en su CDN y su nombre empieza con el número de la publicación
function adjuntosGobpe(html, url) {
  const id = url.match(/\/informes-publicaciones\/(\d+)-/)?.[1];
  return [...html.matchAll(/href="(https:\/\/cdn\.www\.gob\.pe\/uploads\/document\/file\/\d+\/(\d+)-[^"]+\.pdf)(?:\?[^"]*)?"/gi)]
    .filter(([, , n]) => n === id)
    .map(([, u]) => ({ origen: u }));
}

// Joomla: solo el cuerpo del ítem (la plantilla trae menús con PDFs de gestión y enlaces de Drive)
function cuerpoJoomla(html) {
  for (const [ini, fin] of [['class="itemView"', 'class="itemLinks"'], ['itemprop="articleBody"', '</article>']]) {
    const i = html.indexOf(ini);
    if (i < 0) continue;
    const j = html.indexOf(fin, i);
    return html.slice(i, j > i ? j : i + 20000);
  }
  return '';
}

export async function archivosDePublicacion(pub) {
  if (pub.archivos) return pub.archivos;
  const visor = unicos(pdfsDelVisor(pub.contenido));
  let archivos = visor.length ? visor : unicos(enlacesArchivos(pub.contenido, pub.url));
  // Algunas UGEL (Huamanga, Joomla, gob.pe) ponen el archivo en la página, fuera del contenido
  let pagina = '';
  if (!archivos.length) {
    const html = await (await pedir(pub.url)).text();
    if (pub.tipo === 'gobpe') archivos = unicos(adjuntosGobpe(html, pub.url));
    else if (pub.tipo === 'rss') archivos = unicos(enlacesArchivos(pagina = cuerpoJoomla(html), pub.url));
    else archivos = unicos(enlacesArchivos(html, pub.url));
  }
  if (!archivos.length) archivos = unicos(imagenesDelContenido(pagina || pub.contenido, pub.url));
  return archivos;
}

// ---------------------------------------------------------------------------
// Filtro: solo lo que interesa a docentes y personal de educación
// ---------------------------------------------------------------------------
const INSTRUCCIONES_FILTRO = `Clasificas publicaciones de una UGEL (Perú) para Willakuy, una app que informa
a docentes y postulantes sobre convocatorias y procesos de personal del sector educación.
RELEVANTE: convocatorias y procesos de personal (contrato docente, CAS, D.L. 276, nombramiento,
encargatura, destaque, reasignación, rotación, racionalización/excedentes, adjudicación de plazas,
cargos directivos, promotoras PEC), sus bases, cronogramas, comunicados, resultados y cuadros de mérito;
y disposiciones oficiales para docentes o directores (oficios múltiples, normas, fin del año escolar).
Si el título es genérico (p. ej. "Comunicado") y el extracto no aclara, márcalo relevante.
NO RELEVANTE: pagos o cheques, condolencias, saludos, desfiles, festivales, concursos escolares,
talleres y capacitaciones, mantenimiento de locales, materiales educativos, integridad, simulacros,
noticias de actividades, boletines, manuales y planes institucionales, contrataciones de bienes o servicios.`;

/** Devuelve solo las publicaciones relevantes (una llamada a la IA por cada 40). */
export async function filtrarRelevantes(pubs) {
  const relevantes = [];
  for (let i = 0; i < pubs.length; i += 40) {
    const lote = pubs.slice(i, i + 40);
    const lista = lote.map((p, j) => `${j}. ${p.titulo} — ${textoPlano(p.contenido).slice(0, 160)}`).join('\n');
    const r = await generarConReintentos({
      model: MODELO,
      contents: [{ role: 'user', parts: [{ text: `Publicaciones:\n${lista}\n\nDevuelve los números de las relevantes.` }] }],
      config: {
        systemInstruction: INSTRUCCIONES_FILTRO,
        responseMimeType: 'application/json',
        responseSchema: {
          type: Type.OBJECT,
          properties: { relevantes: { type: Type.ARRAY, items: { type: Type.INTEGER } } },
          required: ['relevantes'],
        },
        temperature: 0,
        thinkingConfig: { thinkingLevel: ThinkingLevel.MINIMAL },
      },
    });
    const indices = new Set(JSON.parse(r.text || '{"relevantes":[]}').relevantes ?? []);
    lote.forEach((p, j) => { if (indices.has(j)) relevantes.push(p); });
  }
  return relevantes;
}

/**
 * Importa las publicaciones de todas las UGEL desde `desde` (ISO), de la más antigua a la más nueva.
 * Las webs se leen en paralelo (son sitios distintos) para no gastar el tiempo de Vercel.
 * @param {{ desde: string, fuentes?: typeof FUENTES, limite?: number, hastaMs?: number, log?: Function }} op
 */
export async function importarUgel({ desde, fuentes = FUENTES, limite = Infinity, hastaMs = Infinity, log = () => {} }) {
  const listas = await Promise.all(fuentes.map(async (f) => {
    try {
      const pubs = await listarPublicaciones(f, desde);
      log(`${f.entidad}: ${pubs.length} publicaciones desde ${desde.slice(0, 10)}`);
      return pubs;
    } catch (e) {
      log(`✗ ${f.entidad}: ${e?.message ?? e}`); // una web caída no detiene a las demás
      return [];
    }
  }));
  const todas = listas.flat();
  const hechas = await yaImportadas(todas.map((p) => p.url));
  const nuevas = todas.filter((p) => !hechas.has(p.url));
  const relevantes = await filtrarRelevantes(nuevas);
  log(`${nuevas.length} nuevas, ${relevantes.length} relevantes para docentes`);
  relevantes.sort((a, b) => a.fecha.localeCompare(b.fecha));
  const r = await procesarPublicaciones(relevantes, { archivosDe: archivosDePublicacion, limite, hastaMs, log });
  return { ...r, descartadas: nuevas.length - relevantes.length };
}
