// Compresión de PDF escaneados para ahorrar espacio en Storage (plan gratuito: 1 GB).
// Cada página escaneada es una foto, a menudo de 200-300 dpi: se reduce a ~150 dpi (lado mayor 1700 px)
// y se guarda como JPEG de calidad 60. Así se sigue leyendo bien y pesa la mitad o menos.
// No se tocan: imágenes en blanco y negro de 1 bit (CCITT/JBIG2, ya livianas), con máscaras o transparencia,
// ni las que ya están en esa resolución (para no recomprimir lo ya comprimido).
// Si algo falla, se devuelve el archivo original: nunca se pierde un documento por comprimirlo.
import { inflateSync } from 'node:zlib';

const LADO_MAX = 1700;
const CALIDAD = 60;
const AHORRO_MINIMO = 0.15; // menos de 15 % de ahorro: no vale la pena reemplazar el archivo

let libs; // se cargan una vez y solo si hacen falta (si no cargan, no se comprime)
async function cargar() {
  if (libs === undefined) {
    try {
      const [pdfLib, sharp] = await Promise.all([import('pdf-lib'), import('sharp')]);
      libs = { ...pdfLib, sharp: sharp.default };
    } catch {
      libs = null;
    }
  }
  return libs;
}

/**
 * Devuelve { bytes, antes, despues, imagenes } con el PDF comprimido,
 * o null si no se pudo o no ahorra al menos 15 %.
 */
export async function comprimirPdf(original) {
  const l = await cargar();
  if (!l) return null;
  const { PDFDocument, PDFName, PDFRawStream, PDFNumber, sharp } = l;
  try {
    const pdf = await PDFDocument.load(original, { updateMetadata: false });
    const leer = (d, k) => d.get(PDFName.of(k));
    let imagenes = 0;
    for (const [ref, obj] of pdf.context.enumerateIndirectObjects()) {
      if (!(obj instanceof PDFRawStream)) continue;
      const d = obj.dict;
      if (String(leer(d, 'Subtype')) !== '/Image') continue;
      if (leer(d, 'SMask') || leer(d, 'Mask') || String(leer(d, 'ImageMask')) === 'true') continue;
      const filtro = String(leer(d, 'Filter'));
      const w = leer(d, 'Width')?.asNumber?.() ?? 0, h = leer(d, 'Height')?.asNumber?.() ?? 0;
      const bpc = leer(d, 'BitsPerComponent')?.asNumber?.();
      const cs = String(leer(d, 'ColorSpace'));
      const contenido = Buffer.from(obj.contents);
      let entrada;
      if (filtro === '/DCTDecode') entrada = sharp(contenido);
      else if (filtro === '[ /FlateDecode /DCTDecode ]') entrada = sharp(inflateSync(contenido));
      else if (filtro === '/FlateDecode' && bpc === 8 && (cs === '/DeviceRGB' || cs === '/DeviceGray') && !leer(d, 'DecodeParms')) {
        entrada = sharp(inflateSync(contenido), { raw: { width: w, height: h, channels: cs === '/DeviceRGB' ? 3 : 1 } });
      } else continue;
      if (filtro === '/DCTDecode' && Math.max(w, h) <= LADO_MAX) continue; // ya está liviana
      if (Math.max(w, h) < 600) continue; // logos y firmas pequeñas: no vale la pena
      try {
        let p = entrada.resize({ width: LADO_MAX, height: LADO_MAX, fit: 'inside', withoutEnlargement: true });
        if (cs === '/DeviceGray') p = p.grayscale();
        const { data, info } = await p.jpeg({ quality: CALIDAD, mozjpeg: true }).toBuffer({ resolveWithObject: true });
        if (data.length >= contenido.length) continue;
        const nd = d.clone(pdf.context);
        nd.set(PDFName.of('Filter'), PDFName.of('DCTDecode'));
        nd.set(PDFName.of('Width'), PDFNumber.of(info.width));
        nd.set(PDFName.of('Height'), PDFNumber.of(info.height));
        nd.set(PDFName.of('BitsPerComponent'), PDFNumber.of(8));
        nd.set(PDFName.of('ColorSpace'), PDFName.of(info.channels === 1 ? 'DeviceGray' : 'DeviceRGB'));
        nd.delete(PDFName.of('DecodeParms'));
        nd.delete(PDFName.of('Decode'));
        nd.set(PDFName.of('Length'), PDFNumber.of(data.length));
        pdf.context.assign(ref, PDFRawStream.of(nd, data));
        imagenes++;
      } catch {
        /* esta imagen queda como estaba */
      }
    }
    if (!imagenes) return null;
    const bytes = Buffer.from(await pdf.save({ useObjectStreams: true }));
    if (bytes.length > original.length * (1 - AHORRO_MINIMO)) return null;
    // El resultado debe abrirse y tener las mismas páginas
    const prueba = await PDFDocument.load(bytes, { updateMetadata: false });
    if (prueba.getPageCount() !== pdf.getPageCount()) return null;
    return { bytes, antes: original.length, despues: bytes.length, imagenes };
  } catch {
    return null;
  }
}

/** Comprime el PDF de un documento en Storage y lo reemplaza si ahorra espacio. Devuelve el resultado o null. */
export async function comprimirEnStorage(supabase, ruta, bytes) {
  const r = await comprimirPdf(bytes);
  if (!r) return null;
  const { error } = await supabase.storage.from('documentos')
    .upload(ruta, r.bytes, { contentType: 'application/pdf', upsert: true });
  return error ? null : r;
}
