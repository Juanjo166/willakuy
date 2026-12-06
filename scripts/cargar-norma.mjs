// Carga una norma (ley, reglamento, directiva) como documento de tipo "normativa",
// para que el asistente pueda responder preguntas de procedimiento con cita.
// Uso:
//   node scripts/cargar-norma.mjs <archivo.pdf> <url-oficial> "<título>" "<número>" <AAAA-MM-DD> [entidad]
// Ejemplo:
//   node scripts/cargar-norma.mjs ley.pdf https://.../LEY_29944.pdf "Ley de Reforma Magisterial" "Ley N.° 29944" 2012-11-25 Congreso
// Si la norma ya estaba cargada (misma URL), la vuelve a procesar con el archivo nuevo.
// Lee las claves de .env.local.
import { readFileSync } from 'node:fs';
import { basename } from 'node:path';
import { supabase } from '../api/_lib/clientes.js';
import { procesarDocumento } from '../api/_lib/ingesta.js';

const [archivo, url, titulo, numero, fecha, entidad = 'MINEDU'] = process.argv.slice(2);
if (!archivo || !url || !titulo || !numero || !/^\d{4}-\d{2}-\d{2}$/.test(fecha ?? '')) {
  console.log('Uso: node scripts/cargar-norma.mjs <archivo.pdf> <url-oficial> "<título>" "<número>" <AAAA-MM-DD> [entidad]');
  process.exit(1);
}

const bytes = readFileSync(archivo);
if (bytes.subarray(0, 4).toString('latin1') !== '%PDF') throw new Error('El archivo no es un PDF');
const ruta = `normativa/${basename(archivo).replace(/[^A-Za-z0-9._-]+/g, '-')}`;
const subida = await supabase.storage.from('documentos').upload(ruta, bytes, { contentType: 'application/pdf', upsert: true });
if (subida.error) throw subida.error;

const fila = {
  titulo, numero, entidad, tipo: 'normativa',
  fecha_publicacion: `${fecha}T12:00:00-05:00`,
  fuente_url: url, archivo_origen: url, archivo_path: ruta, mime: 'application/pdf',
  estado_ingesta: 'pendiente',
};
const { data: ya } = await supabase.from('documentos').select('id').eq('archivo_origen', url).maybeSingle();
const { data: doc, error } = ya
  ? await supabase.from('documentos').update(fila).eq('id', ya.id).select('*').single()
  : await supabase.from('documentos').insert(fila).select('*').single();
if (error) throw error;
console.log(`${ya ? 'Reprocesando' : 'Procesando'} ${titulo} (${ruta})...`);

const r = await procesarDocumento(doc);
// Una norma no es una convocatoria: se conserva el tipo y no se publican fechas de cronograma.
await supabase.from('cronograma').delete().eq('documento_id', doc.id);
await supabase.from('documentos').update({ tipo: 'normativa', numero }).eq('id', doc.id);
console.log(`Listo: ${r.paginas} páginas (${r.origen}). id ${doc.id}`);
