import { createClient } from '@supabase/supabase-js';
import { GoogleGenAI } from '@google/genai';

// Solo en el servidor: la service_role nunca va a Flutter.
export const supabase = createClient(
  process.env.SUPABASE_URL,
  process.env.SUPABASE_SERVICE_ROLE_KEY,
  { auth: { persistSession: false } },
);

export const gemini = new GoogleGenAI({ apiKey: process.env.GEMINI_API_KEY });
export const MODELO = process.env.GEMINI_MODEL || 'gemini-2.5-flash';

export function soloPost(req, res) {
  if (req.method !== 'POST') {
    res.status(405).json({ error: 'Usa POST' });
    return false;
  }
  return true;
}
