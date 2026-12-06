// POST /api/ingestar   { "documento_id": "<uuid>" }
// Header: Authorization: Bearer <sesión de un admin> o Bearer <ADMIN_TOKEN>
//
// Procesa un documento subido por el admin: texto u OCR, cronograma y datos.
// Si no tiene convocatoria, la IA elige una existente o crea una nueva.
import { supabase, soloPost, esAdmin } from './_lib/clientes.js';
import { procesarDocumento } from './_lib/ingesta.js';

export { normalizarFecha } from './_lib/ingesta.js';

export default async function handler(req, res) {
  if (!soloPost(req, res)) return;
  if (!(await esAdmin(req))) {
    return res.status(401).json({ error: 'No autorizado' });
  }
  const { documento_id } = req.body ?? {};
  if (!documento_id) return res.status(400).json({ error: 'Falta documento_id' });

  const { data: doc, error } = await supabase
    .from('documentos').select('*').eq('id', documento_id).single();
  if (error || !doc?.archivo_path) {
    return res.status(404).json({ error: 'Documento o archivo no encontrado' });
  }

  try {
    const r = await procesarDocumento(doc, { sugerirConvocatoria: true });
    return res.status(200).json(r);
  } catch (e) {
    return res.status(500).json({ error: String(e?.message ?? e) });
  }
}
