// Envío de notificaciones push con Firebase Cloud Messaging (API HTTP v1, plan gratuito Spark).
// No usa Cloud Functions: envía desde Vercel con una cuenta de servicio del proyecto de Firebase.
// FIREBASE_CUENTA_SERVICIO = el JSON de la cuenta de servicio (tal cual, o en base64).
import { createSign } from 'node:crypto';

let cuenta; // { project_id, client_email, private_key }
function leerCuenta() {
  if (cuenta !== undefined) return cuenta;
  const crudo = process.env.FIREBASE_CUENTA_SERVICIO?.trim();
  try {
    cuenta = crudo ? JSON.parse(crudo.startsWith('{') ? crudo : Buffer.from(crudo, 'base64').toString('utf8')) : null;
  } catch {
    cuenta = null;
  }
  return cuenta;
}

export const pushConfigurado = () => Boolean(leerCuenta()?.private_key);

const b64url = (x) => Buffer.from(typeof x === 'string' ? x : JSON.stringify(x)).toString('base64url');

let acceso = { token: null, vence: 0 };
/** Token OAuth de Google para FCM (dura 1 hora; se reutiliza mientras la función siga viva). */
async function tokenAcceso() {
  if (acceso.token && Date.now() < acceso.vence - 60_000) return acceso.token;
  const c = leerCuenta();
  const ahora = Math.floor(Date.now() / 1000);
  const sinFirma = `${b64url({ alg: 'RS256', typ: 'JWT' })}.${b64url({
    iss: c.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: ahora,
    exp: ahora + 3600,
  })}`;
  const firma = createSign('RSA-SHA256').update(sinFirma).sign(c.private_key, 'base64url');
  const r = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${sinFirma}.${firma}` }),
  });
  const j = await r.json();
  if (!r.ok) throw new Error(`OAuth de Google ${r.status}: ${j.error_description ?? j.error ?? ''}`);
  acceso = { token: j.access_token, vence: Date.now() + j.expires_in * 1000 };
  return acceso.token;
}

/**
 * Envía una notificación a un token. Devuelve 'ok', 'invalido' (el token ya no existe: hay que borrarlo)
 * o 'error' (temporal: se puede reintentar).
 * [ruta] es la ruta de la app que se abre al tocarla, p. ej. /inicio/convocatoria/<id>.
 */
export async function enviarPush(token, { titulo, cuerpo, ruta, app }) {
  const c = leerCuenta();
  const r = await fetch(`https://fcm.googleapis.com/v1/projects/${c.project_id}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${await tokenAcceso()}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      message: {
        token,
        notification: { title: titulo, body: cuerpo },
        data: { ruta },
        android: { priority: 'high' }, // canal por defecto: "Avisos de Willakuy" (strings.xml de la app)
        webpush: { fcm_options: { link: `${app}/#${ruta}` } },
      },
    }),
  });
  if (r.ok) return 'ok';
  const j = await r.json().catch(() => ({}));
  const codigo = j?.error?.details?.find((d) => d.errorCode)?.errorCode ?? j?.error?.status;
  console.warn(`FCM ${r.status} ${codigo ?? ''}: ${String(j?.error?.message ?? '').slice(0, 200)}`);
  // El token caducó o la app se desinstaló
  if (r.status === 404 || codigo === 'UNREGISTERED' || codigo === 'SENDER_ID_MISMATCH' ||
      (r.status === 400 && codigo === 'INVALID_ARGUMENT' && /token/i.test(j?.error?.message ?? ''))) return 'invalido';
  return 'error';
}
