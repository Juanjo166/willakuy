// POST /api/importar-drea
// Header: Authorization: Bearer <NOTIFICAR_TOKEN> (pg_cron, cada hora) o sesión de admin / ADMIN_TOKEN.
// Body opcional: { "dias": 3 }  cuántos días hacia atrás revisar (por defecto 3).
//                { "acervo": true } revisa el acervo (resoluciones, directivas, oficios) en vez de los avisos.
//
// Importa los avisos nuevos de la DREA, los procesa con IA y los publica.
// Una vez al día (la llamada de las 7 a. m., hora de Lima) revisa el acervo documentario.
// Por el límite de tiempo de Vercel procesa pocos por llamada; el resto queda
// para la siguiente hora (o usa scripts/importar-drea.mjs para cargas grandes).
import { soloPost, esAdmin, autorizadoCron } from './_lib/clientes.js';
import { importarAvisos, importarAcervo } from './_lib/drea.js';

export default async function handler(req, res) {
  if (!soloPost(req, res)) return;
  if (!autorizadoCron(req) && !(await esAdmin(req))) {
    return res.status(401).json({ error: 'No autorizado' });
  }
  const dias = Math.min(Math.max(Number(req.body?.dias) || 3, 1), 30);
  const inicio = Date.now();
  const horaLima = (new Date(inicio).getUTCHours() + 19) % 24;
  const acervo = req.body?.acervo ?? horaLima === 7;
  try {
    const r = await (acervo ? importarAcervo : importarAvisos)({
      desde: new Date(inicio - (acervo ? Math.max(dias, 7) : dias) * 86400e3).toISOString(),
      maxPaginas: acervo ? 2 : 3,
      limite: 3,
      hastaMs: inicio + 35e3, // deja margen para terminar el documento en curso (máx. 60 s)
    });
    return res.status(200).json({ ok: true, origen: acervo ? 'acervo' : 'avisos', ...r, segundos: Math.round((Date.now() - inicio) / 1000) });
  } catch (e) {
    return res.status(500).json({ error: String(e?.message ?? e) });
  }
}
