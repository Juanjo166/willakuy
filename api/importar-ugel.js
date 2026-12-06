// POST /api/importar-ugel
// Header: Authorization: Bearer <NOTIFICAR_TOKEN> (pg_cron, cada hora) o sesión de admin / ADMIN_TOKEN.
// Body opcional: { "dias": 3 }  cuántos días hacia atrás revisar (por defecto 3).
//
// Importa las publicaciones nuevas de las 11 UGEL de Ayacucho (ver api/_lib/ugel.js),
// las procesa con IA y las publica. Pocas por llamada por el límite de tiempo de Vercel;
// el resto queda para la siguiente hora (o usa scripts/importar-ugel.mjs para cargas grandes).
import { soloPost, esAdmin, autorizadoCron } from './_lib/clientes.js';
import { importarUgel } from './_lib/ugel.js';

export default async function handler(req, res) {
  if (!soloPost(req, res)) return;
  if (!autorizadoCron(req) && !(await esAdmin(req))) {
    return res.status(401).json({ error: 'No autorizado' });
  }
  const dias = Math.min(Math.max(Number(req.body?.dias) || 3, 1), 30);
  const inicio = Date.now();
  try {
    const fallas = []; // webs que no respondieron (se ven en la respuesta del cron)
    const r = await importarUgel({
      desde: new Date(inicio - dias * 86400e3).toISOString(),
      limite: 3,
      hastaMs: inicio + 30e3, // deja margen para terminar el documento en curso (máx. 60 s)
      log: (m) => { if (m.startsWith('✗')) fallas.push(m.slice(0, 200)); },
    });
    return res.status(200).json({ ok: true, ...r, fallas, segundos: Math.round((Date.now() - inicio) / 1000) });
  } catch (e) {
    return res.status(500).json({ error: String(e?.message ?? e) });
  }
}
