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

const MENSAJERIA = 'https://www.googleapis.com/auth/firebase.messaging';
const accesos = new Map(); // alcance -> { token, vence }
/** Token OAuth de Google (dura 1 hora; se reutiliza mientras la función siga viva). */
async function tokenAcceso(alcance = MENSAJERIA) {
  const acceso = accesos.get(alcance);
  if (acceso?.token && Date.now() < acceso.vence - 60_000) return acceso.token;
  const c = leerCuenta();
  const ahora = Math.floor(Date.now() / 1000);
  const sinFirma = `${b64url({ alg: 'RS256', typ: 'JWT' })}.${b64url({
    iss: c.client_email,
    scope: alcance,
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
  accesos.set(alcance, { token: j.access_token, vence: Date.now() + j.expires_in * 1000 });
  return j.access_token;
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

/**
 * Diagnóstico para el administrador: comprueba la cuenta de servicio y FCM (envío de prueba con
 * validate_only a un token inventado: FCM debe responder "token inválido", no "sin permiso") y lee la
 * configuración PÚBLICA de las apps Android y web del proyecto (lo que va en env.json).
 */
export async function diagnosticoPush() {
  const c = leerCuenta();
  if (!c?.private_key) return { ok: false, motivo: 'FIREBASE_CUENTA_SERVICIO falta o no es un JSON válido' };
  const salida = { proyecto: c.project_id };
  try {
    const r = await fetch(`https://fcm.googleapis.com/v1/projects/${c.project_id}/messages:send`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${await tokenAcceso()}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ validate_only: true, message: { token: 'token-de-prueba', notification: { title: 'Prueba' } } }),
    });
    const j = await r.json().catch(() => ({}));
    salida.fcm = { http: r.status, estado: j?.error?.status ?? 'OK',
      conectado: r.ok || (r.status === 400 && j?.error?.status === 'INVALID_ARGUMENT') };
  } catch (e) {
    salida.fcm = { conectado: false, error: String(e?.message ?? e).slice(0, 200) };
  }
  try {
    const t = await tokenAcceso('https://www.googleapis.com/auth/cloud-platform');
    const api = async (ruta) => {
      const r = await fetch(`https://firebase.googleapis.com/v1beta1/${ruta}`, { headers: { Authorization: `Bearer ${t}` } });
      const j = await r.json();
      if (!r.ok) throw new Error(`${r.status} ${j?.error?.status ?? ''}`);
      return j;
    };
    const proy = `projects/${c.project_id}`;
    const [web, android] = await Promise.all([api(`${proy}/webApps`), api(`${proy}/androidApps`)]);
    salida.web = await Promise.all((web.apps ?? []).map(async (a) => {
      const k = await api(`${a.name}/config`);
      return { nombre: a.displayName, appId: k.appId, apiKey: k.apiKey, messagingSenderId: k.messagingSenderId, projectId: k.projectId };
    }));
    salida.android = await Promise.all((android.apps ?? []).map(async (a) => {
      const k = await api(`${a.name}/config`); // google-services.json en base64
      const g = JSON.parse(Buffer.from(k.configFileContents, 'base64').toString('utf8'));
      const cliente = g.client?.find((x) => x.client_info?.android_client_info?.package_name === a.packageName) ?? g.client?.[0];
      return { nombre: a.displayName, paquete: a.packageName, appId: a.appId, apiKey: cliente?.api_key?.[0]?.current_key,
        messagingSenderId: g.project_info?.project_number };
    }));
  } catch (e) {
    salida.apps = { error: `No se pudo leer la configuración de las apps: ${String(e?.message ?? e).slice(0, 150)}` };
  }
  return salida;
}
