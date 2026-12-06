// POST /api/notificar
// Header: Authorization: Bearer <NOTIFICAR_TOKEN>  (lo llama Supabase cada 10 min con pg_cron)
//         o la sesión de un admin / ADMIN_TOKEN (para probar a mano).
// Body opcional: { "prueba": "correo@ejemplo.com" } envía un correo de ejemplo a esa dirección.
//
// Junta los avisos nuevos (sin correo enviado) de cada usuario con cuenta y le manda
// UN correo con todos ellos, vía Resend. Los invitados no tienen correo: se omiten.
import { timingSafeEqual } from 'node:crypto';
import { supabase, soloPost, esAdmin } from './_lib/clientes.js';

const APP = (process.env.APP_URL || 'https://willakuy.lat').replace(/\/$/, '');
const REMITENTE = process.env.CORREO_REMITENTE; // p. ej. 'Willakuy <avisos@tudominio.pe>'
const VENTANA_HORAS = 48; // avisos más antiguos ya no se envían por correo

function autorizadoCron(req) {
  // Tolera espacios o comillas pegados por error al guardar la clave en Vault o Vercel
  const limpio = (s) => String(s ?? '').trim().replace(/^["']|["']$/g, '').trim();
  const esperado = limpio(process.env.NOTIFICAR_TOKEN);
  const token = limpio((req.headers.authorization ?? '').replace(/^Bearer\s+/i, ''));
  if (!esperado || !token || token.length !== esperado.length) return false;
  return timingSafeEqual(Buffer.from(token), Buffer.from(esperado));
}

const escapar = (s) => String(s ?? '').replace(/[&<>"']/g, (c) =>
  ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

const ICONO = { nueva: '📣', estado: '🔄', fecha: '📅', documento: '📄' };

function enlace(a) {
  return a.convocatoria_id ? `${APP}/#/inicio/convocatoria/${a.convocatoria_id}` : `${APP}/#/avisos`;
}

function correo(nombre, avisos) {
  const asunto = avisos.length === 1
    ? avisos[0].mensaje.slice(0, 120)
    : `Tienes ${avisos.length} avisos nuevos en Willakuy`;
  const filas = avisos.map((a) => `
      <tr><td style="padding:14px 0;border-bottom:1px solid #E8DED1">
        <a href="${enlace(a)}" style="color:#1F1B17;text-decoration:none;font-size:15px;line-height:1.45">
          ${ICONO[a.tipo] ?? '🔔'}&nbsp; ${escapar(a.mensaje)}
        </a>
      </td></tr>`).join('');
  const html = `<!doctype html><html><body style="margin:0;background:#F6F1EA;font-family:Arial,Helvetica,sans-serif">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="padding:24px 12px"><tr><td align="center">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#fff;border-radius:20px;padding:28px">
      <tr><td style="font-size:20px;font-weight:bold;color:#1F1B17">Willakuy</td></tr>
      <tr><td style="padding-top:18px;font-size:15px;color:#1F1B17">Hola${nombre ? ` ${escapar(nombre)}` : ''}, hay novedades en las convocatorias:</td></tr>
      <tr><td><table role="presentation" width="100%" cellpadding="0" cellspacing="0">${filas}</table></td></tr>
      <tr><td style="padding-top:22px">
        <a href="${APP}/#/avisos" style="display:inline-block;background:#1F1B17;color:#fff;text-decoration:none;padding:12px 22px;border-radius:30px;font-weight:bold;font-size:14px">Ver mis avisos</a>
      </td></tr>
      <tr><td style="padding-top:26px;font-size:12px;color:#6E655C;line-height:1.5">
        Recibes este correo porque sigues convocatorias o elegiste intereses en Willakuy.
        Puedes desactivar los correos en <a href="${APP}/#/perfil" style="color:#B5432C">tu perfil</a>.
        Verifica siempre la información en la página oficial de la DREA o tu UGEL.
      </td></tr>
    </table>
  </td></tr></table></body></html>`;
  const texto = `Hola${nombre ? ` ${nombre}` : ''}, hay novedades en las convocatorias:\n\n` +
    avisos.map((a) => `- ${a.mensaje}\n  ${enlace(a)}`).join('\n') +
    `\n\nVer mis avisos: ${APP}/#/avisos\nPuedes desactivar estos correos en tu perfil: ${APP}/#/perfil`;
  return { asunto, html, texto };
}

async function enviar(correos) {
  // Resend acepta hasta 100 correos por llamada
  for (let i = 0; i < correos.length; i += 100) {
    const r = await fetch('https://api.resend.com/emails/batch', {
      method: 'POST',
      headers: { Authorization: `Bearer ${process.env.RESEND_API_KEY}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(correos.slice(i, i + 100)),
    });
    if (!r.ok) throw new Error(`Resend ${r.status}: ${(await r.text()).slice(0, 300)}`);
  }
}

export default async function handler(req, res) {
  if (!soloPost(req, res)) return;
  if (!autorizadoCron(req) && !(await esAdmin(req))) {
    return res.status(401).json({ error: 'No autorizado' });
  }
  if (!process.env.RESEND_API_KEY || !REMITENTE) {
    return res.status(200).json({ ok: false, motivo: 'Falta RESEND_API_KEY o CORREO_REMITENTE' });
  }

  // Correo de prueba
  const prueba = req.body?.prueba;
  if (prueba) {
    const { asunto, html, texto } = correo('', [
      { tipo: 'nueva', mensaje: 'Esto es un correo de prueba de Willakuy', convocatoria_id: null },
    ]);
    await enviar([{ from: REMITENTE, to: [String(prueba)], subject: asunto, html, text: texto }]);
    return res.status(200).json({ ok: true, prueba });
  }

  const desde = new Date(Date.now() - VENTANA_HORAS * 3600e3).toISOString();
  // Los antiguos nunca se envían: se marcan para no revisarlos otra vez
  await supabase.from('avisos').update({ correo_en: new Date().toISOString() })
    .is('correo_en', null).lt('creado_en', desde);

  const { data: pendientes, error } = await supabase.from('avisos')
    .select('id, user_id, tipo, mensaje, convocatoria_id, leido, creado_en')
    .is('correo_en', null).gte('creado_en', desde)
    .order('creado_en', { ascending: true }).limit(1000);
  if (error) return res.status(500).json({ error: error.message });
  if (!pendientes.length) return res.status(200).json({ ok: true, enviados: 0 });

  const porUsuario = new Map();
  for (const a of pendientes) {
    if (!porUsuario.has(a.user_id)) porUsuario.set(a.user_id, []);
    porUsuario.get(a.user_id).push(a);
  }

  const { data: perfiles } = await supabase.from('perfiles')
    .select('id, nombre, avisos_correo').in('id', [...porUsuario.keys()]);
  const perfil = new Map((perfiles ?? []).map((p) => [p.id, p]));

  const correos = [];
  for (const [userId, avisos] of porUsuario) {
    const p = perfil.get(userId);
    const sinLeer = avisos.filter((a) => !a.leido); // si ya lo vio en la app, no hace falta correo
    if (!p?.avisos_correo || !sinLeer.length) continue;
    const { data } = await supabase.auth.admin.getUserById(userId);
    const email = data?.user?.email;
    if (!email || data.user.is_anonymous) continue; // invitado: sin correo
    const { asunto, html, texto } = correo(p.nombre, sinLeer);
    correos.push({ from: REMITENTE, to: [email], subject: asunto, html, text: texto });
  }

  try {
    if (correos.length) await enviar(correos);
  } catch (e) {
    // No se marcan: se reintentan en la próxima ejecución
    return res.status(502).json({ error: String(e?.message ?? e) });
  }

  await supabase.from('avisos').update({ correo_en: new Date().toISOString() })
    .in('id', pendientes.map((a) => a.id));
  return res.status(200).json({ ok: true, revisados: pendientes.length, enviados: correos.length });
}
