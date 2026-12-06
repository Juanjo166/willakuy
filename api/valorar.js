// POST /api/valorar   { "consulta_id": 123, "valor": 1 | -1 }
// 👍 / 👎 de una respuesta del asistente (indicador "utilidad percibida" del plan).
// Solo se puede valorar una vez y dentro de las 24 horas siguientes a la consulta.
import { supabase, soloPost } from './_lib/clientes.js';

export default async function handler(req, res) {
  if (!soloPost(req, res)) return;
  const id = Number(req.body?.consulta_id);
  const valor = Number(req.body?.valor);
  if (!Number.isInteger(id) || id <= 0 || ![1, -1].includes(valor)) {
    return res.status(400).json({ error: 'Datos inválidos' });
  }
  const { data, error } = await supabase.from('consultas')
    .update({ valoracion: valor, valorado_en: new Date().toISOString() })
    .eq('id', id).is('valoracion', null)
    .gte('creado_en', new Date(Date.now() - 86400e3).toISOString())
    .select('id');
  if (error) return res.status(500).json({ error: error.message });
  return res.status(200).json({ ok: true, guardado: data.length > 0 });
}
