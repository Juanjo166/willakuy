// Importador de las UGEL de Ayacucho cuyas webs usan WordPress.
// Lee las publicaciones por la API estándar de WordPress (/wp-json/wp/v2/posts),
// deja solo las que interesan a docentes (la IA clasifica los títulos) y descarga sus
// archivos: PDFs, archivos de Google Drive o, si no hay, las imágenes del comunicado.
// Lo usan /api/importar-ugel (cada hora) y scripts/importar-ugel.mjs.
// Los robots.txt de estos sitios permiten el acceso (solo bloquean /wp-admin/).
import { Type, ThinkingLevel } from '@google/genai';
import { MODELO, generarConReintentos } from './clientes.js';
import { UA, pedir, pausa, decodificar, textoPlano, yaImportadas, procesarPublicaciones } from './importador.js';

// Para sumar otra UGEL con WordPress basta agregarla aquí.
export const FUENTES = [
  { entidad: 'UGEL Huamanga', base: 'https://ugelhuamanga.gob.pe', carpeta: 'ugel-huamanga' },
  { entidad: 'UGEL Huanca Sancos', base: 'https://ugelhuancasancos.gob.pe', carpeta: 'ugel-huanca-sancos' },
  { entidad: 'UGEL Lucanas', base: 'https://www.ugelucanas.gob.pe', carpeta: 'ugel-lucanas' },
];

/** Publicaciones de una UGEL desde `desde` (ISO), de la más antigua a la más nueva. */
export async function listarPublicaciones(fuente, desde, maxPaginas = 5) {
  const pubs = [];
  for (let p = 1; p <= maxPaginas; p++) {
    const url = `${fuente.base}/wp-json/wp/v2/posts?after=${encodeURIComponent(desde.slice(0, 19))}` +
      `&per_page=100&page=${p}&orderby=date&order=asc&_fields=id,date_gmt,link,title,content`;
    const r = await fetch(url, { headers: UA });
    if (r.status === 400) break; // página fuera de rango
    if (!r.ok) throw new Error(`${r.status} al leer ${fuente.entidad}`);
    const lote = await r.json();
    for (const x of lote) {
      pubs.push({
        url: x.link,
        titulo: textoPlano(x.title.rendered).replace(/^\p{Extended_Pictographic}\s*/u, '').trim(),
        fecha: new Date(`${x.date_gmt}Z`).toISOString(),
        entidad: fuente.entidad,
        carpeta: fuente.carpeta,
        contenido: x.content.rendered,
      });
    }
    if (lote.length < 100 || p >= Number(r.headers.get('x-wp-totalpages') ?? 1)) break;
    await pausa();
  }
  return pubs;
}

// ---------------------------------------------------------------------------
// Archivos de una publicación
// ---------------------------------------------------------------------------
const idDrive = (u) => u.match(/drive\.google\.com\/(?:file\/d\/|open\?id=|uc\?(?:[^"]*&)?id=)([\w-]{20,})/)?.[1];

function enlacesArchivos(html) {
  const archivos = [];
  for (const [, crudo] of html.matchAll(/href="([^"]+)"/gi)) {
    const u = decodificar(crudo);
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

function imagenesDelContenido(html) {
  return [...html.matchAll(/<img\b[^>]*\bsrc="([^"]+\/wp-content\/uploads\/[^"]+\.(?:jpe?g|png|webp))"/gi)]
    .map(([, u]) => ({ origen: decodificar(u).replace(/-\d+x\d+(?=\.\w+$)/, '') })); // tamaño original
}

const unicos = (lista) => [...new Map(lista.map((a) => [a.origen, a])).values()];

// PDF mostrado con el visor "PDF Embedder": es el documento de la publicación. (En Lucanas el
// botón "Descarga" a veces apunta a un comunicado anterior, copiado de otra publicación.)
function pdfsDelVisor(html) {
  return [...html.matchAll(/<a\b[^>]*href="([^"]+\.pdf)"[^>]*class="[^"]*pdfemb-viewer/gi),
    ...html.matchAll(/<a\b[^>]*class="[^"]*pdfemb-viewer[^"]*"[^>]*href="([^"]+\.pdf)"/gi)]
    .map(([, u]) => ({ origen: decodificar(u) }));
}

export async function archivosDePublicacion(pub) {
  const visor = unicos(pdfsDelVisor(pub.contenido));
  let archivos = visor.length ? visor : unicos(enlacesArchivos(pub.contenido));
  // Algunas UGEL (p. ej. Huamanga) ponen el archivo en la plantilla, fuera del contenido
  if (!archivos.length) {
    const html = await (await pedir(pub.url)).text();
    archivos = unicos(enlacesArchivos(html));
  }
  if (!archivos.length) archivos = unicos(imagenesDelContenido(pub.contenido));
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
talleres y capacitaciones, mantenimiento de locales, materiales educativos, integridad, simulacros.`;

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
 * @param {{ desde: string, fuentes?: typeof FUENTES, limite?: number, hastaMs?: number, log?: Function }} op
 */
export async function importarUgel({ desde, fuentes = FUENTES, limite = Infinity, hastaMs = Infinity, log = () => {} }) {
  const todas = [];
  for (const f of fuentes) {
    try {
      const pubs = await listarPublicaciones(f, desde);
      log(`${f.entidad}: ${pubs.length} publicaciones desde ${desde.slice(0, 10)}`);
      todas.push(...pubs);
    } catch (e) {
      log(`✗ ${f.entidad}: ${e?.message ?? e}`); // una web caída no detiene a las demás
    }
    await pausa();
  }
  const hechas = await yaImportadas(todas.map((p) => p.url));
  const nuevas = todas.filter((p) => !hechas.has(p.url));
  const relevantes = await filtrarRelevantes(nuevas);
  log(`${nuevas.length} nuevas, ${relevantes.length} relevantes para docentes`);
  relevantes.sort((a, b) => a.fecha.localeCompare(b.fecha));
  const r = await procesarPublicaciones(relevantes, { archivosDe: archivosDePublicacion, limite, hastaMs, log });
  return { ...r, descartadas: nuevas.length - relevantes.length };
}
