// POST /api/notificar
// Header: Authorization: Bearer <NOTIFICAR_TOKEN>  (lo llama Supabase cada 10 min con pg_cron)
//         o la sesión de un admin / ADMIN_TOKEN (para probar a mano).
// Body opcional: { "prueba": "correo@ejemplo.com" } envía un correo de ejemplo a esa dirección.
//                { "solo": "push" } solo envía las notificaciones push (lo usa el disparador de avisos, migración 012).
//                { "diagnostico_push": true } comprueba Firebase y muestra la configuración pública de las apps.
//
// Push: junta los avisos nuevos de cada usuario y manda UNA notificación a cada dispositivo suyo (FCM).
// Correo: junta los avisos nuevos (sin correo enviado) de cada usuario con cuenta y le manda
// UN correo con todos ellos, vía Resend. Los invitados no tienen correo: se omiten.
import { supabase, soloPost, esAdmin, autorizadoCron } from './_lib/clientes.js';
import { pushConfigurado, enviarPush, diagnosticoPush } from './_lib/push.js';

const APP = (process.env.APP_URL || 'https://willakuy.lat').replace(/\/$/, '');
const REMITENTE = process.env.CORREO_REMITENTE; // p. ej. 'Willakuy <avisos@tudominio.pe>'
const VENTANA_HORAS = 48; // avisos más antiguos ya no se envían por correo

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

const TITULO = { nueva: 'Nueva convocatoria', estado: 'Cambió una convocatoria', fecha: 'Fecha próxima', documento: 'Nuevo documento' };
const recortar = (t, n) => (t.length > n ? `${t.slice(0, n - 1)}…` : t);

/** Envía por push los avisos nuevos (de las últimas 24 h) y devuelve un resumen. */
async function enviarPushes() {
  if (!pushConfigurado()) return { omitido: 'Falta FIREBASE_CUENTA_SERVICIO' };
  const ahora = new Date().toISOString();
  const desde = new Date(Date.now() - 24 * 3600e3).toISOString();
  await supabase.from('avisos').update({ push_en: ahora }).is('push_en', null).lt('creado_en', desde);

  // Se "reclaman" marcándolos antes de enviar: si el disparador y la tarea de 10 min coinciden,
  // cada aviso sale una sola vez.
  const { data: pendientes, error } = await supabase.from('avisos')
    .update({ push_en: ahora }).is('push_en', null).gte('creado_en', desde)
    .select('id, user_id, tipo, mensaje, convocatoria_id, leido');
  if (error) throw error;
  if (!pendientes.length) return { enviados: 0 };

  const porUsuario = new Map();
  for (const a of pendientes) {
    if (a.leido) continue; // ya lo vio en la app
    if (!porUsuario.has(a.user_id)) porUsuario.set(a.user_id, []);
    porUsuario.get(a.user_id).push(a);
  }
  if (!porUsuario.size) return { enviados: 0 };
  const { data: dispositivos } = await supabase.from('dispositivos')
    .select('token, user_id').in('user_id', [...porUsuario.keys()]);

  let enviados = 0;
  const invalidos = [], reintentar = new Set();
  await Promise.all((dispositivos ?? []).map(async (d) => {
    const avisos = porUsuario.get(d.user_id);
    const a = avisos[avisos.length - 1]; // el más reciente
    const varios = avisos.length > 1;
    const r = await enviarPush(d.token, {
      titulo: varios ? `${avisos.length} avisos nuevos en Willakuy` : (TITULO[a.tipo] ?? 'Willakuy'),
      cuerpo: recortar(varios ? `${a.mensaje} y ${avisos.length - 1} más` : a.mensaje, 180),
      ruta: !varios && a.convocatoria_id ? `/inicio/convocatoria/${a.convocatoria_id}` : '/avisos',
      app: APP,
    }).catch(() => 'error');
    if (r === 'ok') enviados++;
    else if (r === 'invalido') invalidos.push(d.token);
    else reintentar.add(d.user_id);
  }));
  if (invalidos.length) await supabase.from('dispositivos').delete().in('token', invalidos);
  // Falla temporal: esos avisos vuelven a quedar pendientes para la próxima vez
  for (const userId of reintentar) {
    await supabase.from('avisos').update({ push_en: null }).in('id', porUsuario.get(userId).map((a) => a.id));
  }
  return { enviados, invalidos: invalidos.length, reintentar: reintentar.size };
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
  // Diagnóstico de Firebase (solo administrador): { "diagnostico_push": true }
  if (req.body?.diagnostico_push) return res.status(200).json(await diagnosticoPush());

  // Primero el push (no depende de que el correo esté configurado)
  let push;
  try {
    push = await enviarPushes();
  } catch (e) {
    push = { error: String(e?.message ?? e).slice(0, 300) };
    console.warn('Push:', push.error);
  }
  if (req.body?.solo === 'push') return res.status(200).json({ ok: true, push });

  if (!process.env.RESEND_API_KEY || !REMITENTE) {
    return res.status(200).json({ ok: false, motivo: 'Falta RESEND_API_KEY o CORREO_REMITENTE', push });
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
  if (!pendientes.length) return res.status(200).json({ ok: true, enviados: 0, push });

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
  return res.status(200).json({ ok: true, revisados: pendientes.length, enviados: correos.length, push });
}
