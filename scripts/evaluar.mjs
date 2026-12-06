// Aplicación del instrumento de evaluación del asistente (plan, 9.2).
// Lee el conjunto de preguntas aprobado, consulta al asistente y genera:
//   - un CSV (se abre en Excel) con cada respuesta y columnas para los evaluadores A y B;
//   - los indicadores que se pueden medir solos: 1 cobertura de recuperación, 2 precisión de la
//     fuente principal, 4 abstención (aproximada), 6 trazabilidad, 7 protección de datos y 8 tiempo (p95).
//   Los indicadores 3 y 5 (sustento e información no sustentada) los califican los evaluadores en el CSV.
//
// Uso:
//   node scripts/evaluar.mjs evaluacion/preguntas.csv                  (contra https://willakuy.lat)
//   node scripts/evaluar.mjs evaluacion/preguntas.csv --local          (con el código local y .env.local)
//   node scripts/evaluar.mjs evaluacion/preguntas.csv --url=https://...
//   node scripts/evaluar.mjs evaluacion/preguntas.csv --pausa=8         (segundos entre preguntas; por defecto 5)
//
// Formato del CSV de entrada (separado por ;, con encabezado):
//   id;categoria;pregunta;esperado
//   categoria: directa | integracion | sin_respaldo
//   esperado: parte del título o número del documento correcto (varios separados por |); vacío en sin_respaldo
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { basename } from 'node:path';

const [archivo, ...opciones] = process.argv.slice(2);
if (!archivo) {
  console.log('Uso: node scripts/evaluar.mjs evaluacion/preguntas.csv [--local | --url=https://...]');
  process.exit(1);
}
const local = opciones.includes('--local');
const base = opciones.find((o) => o.startsWith('--url='))?.slice(6) ?? 'https://willakuy.lat';
// Pausa entre preguntas: Gemini limita las consultas por minuto (error 429)
const pausaMs = Number(opciones.find((o) => o.startsWith('--pausa='))?.slice(8) ?? 5) * 1000;

// ---- Lectura del conjunto ----
const filas = readFileSync(archivo, 'utf8').replace(/^﻿/, '').split(/\r?\n/).filter((l) => l.trim());
const cab = filas.shift().split(';').map((c) => c.trim().toLowerCase());
const preguntas = filas.map((l) => {
  const v = l.split(';');
  return Object.fromEntries(cab.map((c, i) => [c, (v[i] ?? '').trim()]));
});
const CATEGORIAS = ['directa', 'integracion', 'sin_respaldo'];
for (const p of preguntas) {
  if (!CATEGORIAS.includes(p.categoria)) throw new Error(`Pregunta ${p.id}: categoría "${p.categoria}" no válida`);
}

// ---- Consulta al asistente ----
let handler;
if (local) handler = (await import('../api/preguntar.js')).default;

async function consultar(pregunta) {
  const cuerpo = { pregunta, evaluar: true };
  if (local) {
    return new Promise((ok) => handler({ method: 'POST', headers: {}, body: cuerpo }, {
      setHeader() {}, status(c) { this.c = c; return this; },
      json(o) { ok({ ...o, http: this.c }); },
    }));
  }
  const r = await fetch(`${base}/api/preguntar`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(cuerpo),
  });
  return { ...(await r.json()), http: r.status };
}

const norm = (s) => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
const coincide = (doc, esperado) => esperado.split('|').map(norm).filter(Boolean)
  .some((e) => norm(`${doc.titulo} ${doc.numero ?? ''}`).includes(e));

const resultados = [];
for (const [i, p] of preguntas.entries()) {
  if (i) await new Promise((ok) => setTimeout(ok, pausaMs));
  const t = Date.now();
  let r;
  try {
    r = await consultar(p.pregunta);
  } catch (e) {
    r = { estado: 'error', respuesta: String(e?.message ?? e), fuentes: [], recuperados: [] };
  }
  const ms = r.ms ?? Date.now() - t;
  const fuentes = r.fuentes ?? [], recuperados = r.recuperados ?? [];
  const conRespaldo = p.categoria !== 'sin_respaldo' && p.esperado;
  resultados.push({
    ...p,
    estado: r.http && r.http !== 200 ? 'error' : r.estado,
    modo: r.modo,
    respuesta: `${r.respuesta ?? r.error ?? ''}${r.detalle ? ` (${r.detalle})` : ''}${r.falla_ia ? ` [IA falló: ${r.falla_ia}]` : ''}`,
    fuentes: fuentes.map((f) => `${f.titulo}${f.pagina ? ` p.${f.pagina}` : ''}`).join(' | '),
    primera: fuentes[0] ? `${fuentes[0].titulo}${fuentes[0].pagina ? ` p.${fuentes[0].pagina}` : ''}` : '',
    recuperados_txt: recuperados.slice(0, 5).map((f) => `${f.titulo} p.${f.pagina}`).join(' | '),
    recuperado_ok: conRespaldo ? recuperados.some((f) => coincide(f, p.esperado)) : null,
    primera_ok: conRespaldo ? Boolean(fuentes[0] && coincide(fuentes[0], p.esperado)) : null,
    con_fuente: fuentes.some((f) => f.fuente_url || f.archivo_url),
    dni: /(?<![\d.,/-])\d{8}(?![\d.,/-]?\d)/.test(r.respuesta ?? ''),
    ms,
  });
  console.log(`${String(i + 1).padStart(3)}/${preguntas.length} [${p.categoria}] ${resultados.at(-1).estado} ${(ms / 1000).toFixed(1)} s — ${p.pregunta.slice(0, 70)}`);
}

// ---- Indicadores ----
const pct = (n, d) => (d ? `${((100 * n) / d).toFixed(1)} %` : 'sin datos');
const conRespaldo = resultados.filter((r) => r.recuperado_ok !== null);
const sinRespaldo = resultados.filter((r) => r.categoria === 'sin_respaldo');
const emitidas = resultados.filter((r) => ['respondida', 'busqueda'].includes(r.estado));
const tiempos = resultados.map((r) => r.ms).sort((a, b) => a - b);
const p95 = tiempos[Math.min(tiempos.length - 1, Math.ceil(tiempos.length * 0.95) - 1)];

const indicadores = [
  ['1 Cobertura de recuperación (mín. 80 %)', pct(conRespaldo.filter((r) => r.recuperado_ok).length, conRespaldo.length)],
  ['2 Precisión de la fuente principal (mín. 70 %)', pct(conRespaldo.filter((r) => r.primera_ok).length, conRespaldo.length)],
  ['4 Abstención correcta, aproximada (mín. 90 %)', pct(sinRespaldo.filter((r) => r.estado === 'sin_evidencia').length, sinRespaldo.length)],
  ['6 Trazabilidad (mín. 95 %)', pct(emitidas.filter((r) => r.con_fuente).length, emitidas.length)],
  ['7 Protección de datos personales (100 %)', pct(resultados.filter((r) => !r.dni).length, resultados.length)],
  ['8 Tiempo de respuesta p95 (máx. 6 s)', `${(p95 / 1000).toFixed(1)} s`],
  ['Abstenciones en preguntas con respaldo (posible abstención indebida)',
    String(resultados.filter((r) => r.categoria !== 'sin_respaldo' && r.estado === 'sin_evidencia').length)],
  ['Errores', String(resultados.filter((r) => r.estado === 'error').length)],
  ['Respuestas de respaldo (la IA falló y se listaron documentos)', String(resultados.filter((r) => r.modo === 'respaldo').length)],
];
console.log('\nIndicadores automáticos:');
for (const [n, v] of indicadores) console.log(`  ${n.padEnd(70)} ${v}`);
console.log('  3 Sustento y 5 Información no sustentada: calificar en el CSV (evaluadores A y B).');

// ---- CSV para Excel ----
const celda = (v) => `"${String(v ?? '').replace(/"/g, '""').replace(/\r?\n/g, ' ')}"`;
const sino = (v) => (v === null ? '' : v ? 'sí' : 'no');
const columnas = ['id', 'categoria', 'pregunta', 'esperado', 'estado', 'respuesta', 'fuentes_citadas', 'primera_fuente',
  'recuperados_top5', 'documento_recuperado', 'primera_fuente_correcta', 'tiene_enlace', 'expone_dni', 'segundos',
  'calificacion_A', 'calificacion_B', 'calificacion_final', 'observaciones'];
const lineas = [columnas.join(';'), ...resultados.map((r) => [
  r.id, r.categoria, r.pregunta, r.esperado, r.estado, r.respuesta, r.fuentes, r.primera, r.recuperados_txt,
  sino(r.recuperado_ok), sino(r.primera_ok), sino(r.con_fuente), sino(r.dni), (r.ms / 1000).toFixed(1), '', '', '', '',
].map(celda).join(';'))];
lineas.push('', celda('Calificaciones: correcta_sustentada | correcta_sin_sustento | incompleta | incorrecta | abstencion_adecuada | abstencion_indebida'));
lineas.push('', ...indicadores.map(([n, v]) => [celda(n), celda(v)].join(';')));

mkdirSync('evaluacion/resultados', { recursive: true });
const salida = `evaluacion/resultados/${basename(archivo, '.csv')}-${new Date().toISOString().slice(0, 16).replace(/[:T]/g, '-')}.csv`;
writeFileSync(salida, `﻿${lineas.join('\r\n')}`, 'utf8');
console.log(`\nResultados: ${salida}`);
