// Compresión de PDF escaneados para ahorrar espacio en Storage (plan gratuito: 1 GB).
// Cada página escaneada es una foto, a menudo de 200-300 dpi: se reduce a ~150 dpi (lado mayor 1700 px)
// y se guarda como JPEG de calidad 60. Así se sigue leyendo bien y pesa la mitad o menos.
// No se tocan: imágenes en blanco y negro de 1 bit (CCITT/JBIG2, ya livianas), con máscaras o transparencia,
// ni las que ya están en esa resolución (para no recomprimir lo ya comprimido).
// Si algo falla, se devuelve el archivo original: nunca se pierde un documento por comprimirlo.
// Las imágenes se procesan con WebAssembly (MozJPEG y el redimensionador de Squoosh, vía @jsquash):
// funcionan igual en Windows y en Linux, así que la compresión corre también en Vercel.
import { inflateSync } from 'node:zlib';
import { readFileSync } from 'node:fs';

const LADO_MAX = 1700;
const CALIDAD = 60;
const AHORRO_MINIMO = 0.15; // menos de 15 % de ahorro: no vale la pena reemplazar el archivo
const LANCZOS3 = 3; // método de redimensión de squoosh_resize
const GRIS = 1, YCBCR = 3; // espacios de color de MozJPEG

let libs; // se cargan una vez y solo si hacen falta (si no cargan, no se comprime)
async function cargar() {
  if (libs === undefined) {
    try {
      // Rutas literales con import.meta.url: así Vercel detecta los .wasm y los incluye en la función
      const wasm = (url) => WebAssembly.compile(readFileSync(url));
      const [pdfLib, dec, enc, red, mDec, mEnc, mRed] = await Promise.all([
        import('pdf-lib'),
        import('@jsquash/jpeg/decode.js'),
        import('@jsquash/jpeg/encode.js'),
        import('@jsquash/resize/lib/resize/pkg/squoosh_resize.js'),
        wasm(new URL('../../node_modules/@jsquash/jpeg/codec/dec/mozjpeg_dec.wasm', import.meta.url)),
        wasm(new URL('../../node_modules/@jsquash/jpeg/codec/enc/mozjpeg_enc.wasm', import.meta.url)),
        wasm(new URL('../../node_modules/@jsquash/resize/lib/resize/pkg/squoosh_resize_bg.wasm', import.meta.url)),
      ]);
      await dec.init(mDec);
      await enc.init(mEnc);
      red.initSync(mRed);
      libs = { ...pdfLib, decodificar: dec.default, codificar: enc.default, redimensionar: red.resize };
    } catch {
      libs = null;
    }
  }
  return libs;
}

/** Píxeles sin comprimir (1 o 3 canales) a RGBA, que es lo que piden los códecs. */
function aRgba(datos, w, h, canales) {
  const n = w * h, rgba = new Uint8ClampedArray(n * 4);
  if (datos.length < n * canales) throw new Error('imagen incompleta');
  for (let i = 0, j = 0; i < n; i++, j += canales) {
    const k = i * 4;
    rgba[k] = datos[j];
    rgba[k + 1] = datos[canales === 3 ? j + 1 : j];
    rgba[k + 2] = datos[canales === 3 ? j + 2 : j];
    rgba[k + 3] = 255;
  }
  return { data: rgba, width: w, height: h };
}

/**
 * Devuelve { bytes, antes, despues, imagenes } con el PDF comprimido,
 * o null si no se pudo o no ahorra al menos 15 %.
 */
export async function comprimirPdf(original) {
  const l = await cargar();
  if (!l) return null;
  const { PDFDocument, PDFName, PDFRawStream, PDFNumber, decodificar, codificar, redimensionar } = l;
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
      const gris = cs === '/DeviceGray';
      let jpeg = null, crudo = null; // fuente: JPEG a decodificar o píxeles sin comprimir
      if (cs.includes('CMYK') || cs.includes('Indexed')) continue;
      if (filtro === '/DCTDecode') jpeg = contenido;
      else if (filtro === '[ /FlateDecode /DCTDecode ]') jpeg = inflateSync(contenido);
      else if (filtro === '/FlateDecode' && bpc === 8 && (cs === '/DeviceRGB' || gris) && !leer(d, 'DecodeParms')) crudo = contenido;
      else continue;
      if (filtro === '/DCTDecode' && Math.max(w, h) <= LADO_MAX) continue; // ya está liviana
      if (Math.max(w, h) < 600) continue; // logos y firmas pequeñas: no vale la pena
      try {
        let img = jpeg
          ? await decodificar(jpeg.buffer.slice(jpeg.byteOffset, jpeg.byteOffset + jpeg.length))
          : aRgba(inflateSync(crudo), w, h, gris ? 1 : 3);
        const escala = Math.min(1, LADO_MAX / Math.max(img.width, img.height));
        if (escala < 1) {
          const nw = Math.max(1, Math.round(img.width * escala)), nh = Math.max(1, Math.round(img.height * escala));
          const px = redimensionar(new Uint8Array(img.data.buffer, img.data.byteOffset, img.data.length), img.width, img.height, nw, nh, LANCZOS3, false, false);
          img = { data: px, width: nw, height: nh };
        }
        const data = Buffer.from(await codificar(img, { quality: CALIDAD, color_space: gris ? GRIS : YCBCR }));
        const info = { width: img.width, height: img.height, channels: gris ? 1 : 3 };
        img = null;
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
