import { timingSafeEqual } from 'node:crypto';
import { createClient } from '@supabase/supabase-js';
import { GoogleGenAI } from '@google/genai';

// En local, `vercel dev` no siempre carga .env.local: lo leemos aquí.
// En producción el archivo no existe y se usan las variables de Vercel.
if (!process.env.SUPABASE_URL) {
  try {
    process.loadEnvFile(new URL('../../.env.local', import.meta.url));
  } catch {
    /* sin archivo local */
  }
}

// Solo en el servidor: la service_role nunca va a Flutter.
export const supabase = createClient(
  process.env.SUPABASE_URL,
  process.env.SUPABASE_SERVICE_ROLE_KEY,
  { auth: { persistSession: false } },
);

export const gemini = new GoogleGenAI({ apiKey: process.env.GEMINI_API_KEY });
export const MODELO = process.env.GEMINI_MODEL || 'gemini-3.5-flash-lite';
// Modelo de respaldo: otro modelo con su propia cuota gratuita. En diciembre de 2026 los "flash-lite" se
// saturan (503) en las horas de más demanda, mientras gemini-3.5-flash suele responder.
export const MODELO_RESPALDO = process.env.GEMINI_MODEL_RESPALDO || 'gemini-3.5-flash';

const temporal = (e) => [429, 500, 503, 504].includes(e?.status) || e?.name === 'TimeoutError' || e?.name === 'AbortError';

/**
 * Gemini a veces responde 503 (saturado) o 429 (límite por minuto). Ante esos errores se alterna entre el
 * modelo pedido y el otro (principal ↔ respaldo): el primer reintento va enseguida al otro modelo y los
 * siguientes esperan [esperasMs]. Con [limiteMs], cada intento se corta si tarda más (a veces un modelo
 * saturado tarda más de un minuto en contestar). Cada falla queda en los registros de Vercel con su motivo.
 */
export async function generarConReintentos(params, esperasMs = [3000, 10000, 25000], { limiteMs } = {}) {
  const otro = params.model === MODELO_RESPALDO ? MODELO : MODELO_RESPALDO;
  for (let i = 0; ; i++) {
    const model = i % 2 ? otro : params.model;
    const config = limiteMs ? { ...params.config, abortSignal: AbortSignal.timeout(limiteMs) } : params.config;
    try {
      return await gemini.models.generateContent({ ...params, model, config });
    } catch (e) {
      console.warn(`Gemini ${model} falló (intento ${i + 1}): ${e?.status ?? e?.name ?? ''} ${String(e?.message ?? e).slice(0, 200)}`);
      if (!temporal(e) || i > esperasMs.length) throw e;
      if (i > 0) await new Promise((r) => setTimeout(r, esperasMs[i - 1]));
    }
  }
}

// CORS solo para desarrollo: Flutter Web corre en otro puerto de localhost.
// En producción la web y /api están en el mismo dominio y no hace falta.
const ORIGEN_LOCAL = /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/;

export function soloPost(req, res) {
  const origen = req.headers.origin;
  if (origen && ORIGEN_LOCAL.test(origen)) {
    res.setHeader('Access-Control-Allow-Origin', origen);
    res.setHeader('Vary', 'Origin');
    res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
  }
  if (req.method === 'OPTIONS') {
    res.status(204).end();
    return false;
  }
  if (req.method !== 'POST') {
    res.status(405).json({ error: 'Usa POST' });
    return false;
  }
  return true;
}

// Autoriza con la sesión de un administrador (Bearer <access_token> de Supabase)
// o con ADMIN_TOKEN (para scripts).
export async function esAdmin(req) {
  const token = (req.headers.authorization ?? '').replace(/^Bearer\s+/i, '');
  if (!token) return false;
  if (process.env.ADMIN_TOKEN && token === process.env.ADMIN_TOKEN) return true;
  const { data } = await supabase.auth.getUser(token);
  if (!data?.user) return false;
  const { data: perfil } = await supabase.from('perfiles').select('rol').eq('id', data.user.id).single();
  return perfil?.rol === 'admin';
}

// Tareas programadas de Supabase (pg_cron): Bearer <NOTIFICAR_TOKEN>.
export function autorizadoCron(req) {
  // Tolera espacios o comillas pegados por error al guardar la clave en Vault o Vercel
  const limpio = (s) => String(s ?? '').trim().replace(/^["']|["']$/g, '').trim();
  const esperado = limpio(process.env.NOTIFICAR_TOKEN);
  const token = limpio((req.headers.authorization ?? '').replace(/^Bearer\s+/i, ''));
  if (!esperado || !token || token.length !== esperado.length) return false;
  return timingSafeEqual(Buffer.from(token), Buffer.from(esperado));
}
