// Registro de consultas del asistente (R-14) y modo "solo búsqueda documental".
// Si la migración 007 aún no se ejecutó, todo sigue funcionando: solo no se registra.
import { createHash } from 'node:crypto';
import { supabase } from './clientes.js';

// Quién preguntó, sin guardar su identidad: un hash del id, solo para contar personas distintas.
export async function usuarioAnonimo(req) {
  const token = (req.headers.authorization ?? '').replace(/^Bearer\s+/i, '');
  if (!token) return null;
  try {
    const { data } = await supabase.auth.getUser(token);
    if (!data?.user) return null;
    return createHash('sha256').update(`willakuy:${data.user.id}`).digest('hex').slice(0, 16);
  } catch {
    return null;
  }
}

// El admin lo activa desde la app (tabla ajustes); MODO_BUSQUEDA=1 en Vercel lo fuerza.
let cache = { valor: false, hasta: 0 };
export async function modoBusqueda() {
  if (process.env.MODO_BUSQUEDA === '1') return true;
  if (Date.now() < cache.hasta) return cache.valor;
  try {
    const { data } = await supabase.from('ajustes').select('valor').eq('clave', 'modo_busqueda').maybeSingle();
    cache = { valor: data?.valor === true, hasta: Date.now() + 30e3 };
  } catch {
    cache = { valor: false, hasta: Date.now() + 30e3 };
  }
  return cache.valor;
}

/** Guarda la consulta y devuelve su id (o null si no se pudo). */
export async function registrar(fila) {
  try {
    const { data, error } = await supabase.from('consultas').insert({
      ...fila,
      pregunta: String(fila.pregunta).slice(0, 500),
      fuentes: (fila.fuentes ?? []).map((f) => ({ documento_id: f.documento_id, titulo: f.titulo, pagina: f.pagina ?? null })),
    }).select('id').single();
    return error ? null : data.id;
  } catch {
    return null;
  }
}
