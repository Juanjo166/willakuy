// Control de vigencia (objetivo específico del plan): cuando un documento modifica, deja sin efecto
// o deroga a otro, el anterior queda marcado y enlazado al que lo afecta.
// La IA solo informa los números que el documento cita en su parte resolutiva ("afecta");
// aquí se buscan en el acervo y se marcan. Lo usan la ingesta y scripts/completar-metadatos.mjs.
import { Type } from '@google/genai';
import { supabase } from './clientes.js';

export const EFECTOS = { modifica: 'modificado', deja_sin_efecto: 'sin_efecto', deroga: 'derogado' };
// Si un documento ya fue dejado sin efecto, una modificación posterior no lo "revive"
const PESO = { vigente: 0, modificado: 1, sin_efecto: 2, derogado: 2 };

export const ESQUEMA_AFECTA = {
  type: Type.ARRAY,
  description: 'Documentos ANTERIORES que este documento modifica, deja sin efecto o deroga de forma expresa ' +
    '(en su parte resolutiva: "MODIFICAR", "DEJAR SIN EFECTO", "DEROGAR"). No incluyas los que solo cita como base legal. ' +
    'Vacío si no afecta a ninguno.',
  items: {
    type: Type.OBJECT,
    properties: {
      numero: { type: Type.STRING, description: 'Número tal como aparece, p. ej. "RDRS N.° 00327-2025-GRA/GOB-GG-GRDS-DREA-DR".' },
      efecto: { type: Type.STRING, enum: Object.keys(EFECTOS) },
    },
    required: ['numero', 'efecto'],
  },
};

// "Resolución Directoral Regional Sectorial N.° 00327-2025-GRA/..." -> "RDRS-327-2025"
const SERIES = [
  [/RESOLUCION DIRECTORAL REGIONAL SECTORIAL/g, 'RDRS'], [/RESOLUCION DIRECTORAL REGIONAL/g, 'RDR'],
  [/RESOLUCION DIRECTORAL ADMINISTRATIVA/g, 'RDA'], [/RESOLUCION DIRECTORAL UGEL/g, 'RDU'],
  [/RESOLUCION DIRECTORAL/g, 'RD'], [/RESOLUCION JEFATURAL/g, 'RJ'],
  [/RESOLUCION VICEMINISTERIAL/g, 'RVM'], [/RESOLUCION MINISTERIAL/g, 'RM'],
  [/RESOLUCION DE SECRETARIA GENERAL/g, 'RSG'], [/DECRETO SUPREMO/g, 'DS'],
  [/OFICIO MULTIPLE/g, 'OM'], [/OFICIO/g, 'OF'], [/DIRECTIVA/g, 'DIR'], [/COMUNICADO/g, 'COM'],
];
export function claveNumero(s) {
  if (!s) return null;
  let t = String(s).normalize('NFD').replace(/[̀-ͯ]/g, '').toUpperCase();
  for (const [re, abrev] of SERIES) t = t.replace(re, abrev);
  t = t.replace(/\b([A-Z])\.(?=[A-Z])/g, '$1').replace(/\./g, ''); // R.D.R.S. -> RDRS
  const m = t.match(/\b(RRDRS|RDRS|RDR|RDA|RDU|RD|RJ|RVM|RM|RSG|DS|OM|OF|DIR|COM)\b\D{0,12}?(\d{1,6})\s*[-–]\s*(\d{4})/);
  if (!m) return null;
  const serie = m[1] === 'RRDRS' ? 'RDRS' : m[1];
  return `${serie}-${Number(m[2])}-${m[3]}`;
}

/**
 * Marca como modificados / sin efecto / derogados los documentos que `doc` afecta.
 * Solo busca en la misma entidad (o en normas) y solo documentos publicados antes.
 * @returns {Promise<string[]>} descripción de los cambios hechos
 */
export async function aplicarVigencia(doc, afecta = []) {
  const hechos = [];
  for (const a of afecta ?? []) {
    const estado = EFECTOS[a?.efecto];
    const clave = claveNumero(a?.numero);
    if (!estado || !clave) continue;
    const anio = clave.split('-').at(-1);
    const { data } = await supabase.from('documentos')
      .select('id, numero, titulo, entidad, tipo, fecha_publicacion, vigencia')
      .eq('estado_ingesta', 'listo').neq('id', doc.id)
      .ilike('numero', `%${anio}%`).limit(200);
    const destinos = (data ?? []).filter((d) => claveNumero(d.numero) === clave &&
      (d.entidad === doc.entidad || d.tipo === 'normativa') &&
      (!doc.fecha_publicacion || !d.fecha_publicacion || d.fecha_publicacion <= doc.fecha_publicacion));
    for (const d of destinos) {
      if (PESO[estado] < PESO[d.vigencia ?? 'vigente']) continue;
      const nota = `${{ modificado: 'Modificado', sin_efecto: 'Dejado sin efecto', derogado: 'Derogado' }[estado]} por ${doc.numero ?? doc.titulo}`;
      const { error } = await supabase.from('documentos')
        .update({ vigencia: estado, vigencia_por: doc.id, vigencia_nota: nota.slice(0, 300) }).eq('id', d.id);
      if (!error) hechos.push(`${d.numero} → ${estado}`);
    }
  }
  return hechos;
}
