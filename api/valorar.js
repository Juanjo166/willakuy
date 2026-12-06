// POST /api/valorar   { "consulta_id": 123, "valor": 1..5, "escala": 5 }
// Valoración de 1 a 5 estrellas de una respuesta del asistente (indicador 9 "utilidad percibida" del plan).
// Las versiones anteriores de la app mandan 👍 1 / 👎 -1 sin "escala": se guardan como 5 y 1.
// Solo se puede valorar una vez y dentro de las 24 horas siguientes a la consulta.
import { supabase, soloPost } from './_lib/clientes.js';

export default async function handler(req, res) {
  if (!soloPost(req, res)) return;
  const id = Number(req.body?.consulta_id);
  let valor = Number(req.body?.valor);
  if (Number(req.body?.escala) !== 5) valor = { 1: 5, [-1]: 1 }[valor]; // app antigua
  if (!Number.isInteger(id) || id <= 0 || !Number.isInteger(valor) || valor < 1 || valor > 5) {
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
