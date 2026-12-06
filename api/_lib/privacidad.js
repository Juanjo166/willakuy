// Protección de datos personales (Ley N.° 29733): los números de DNI no entran al índice
// ni salen en las respuestas del asistente.
//
// Un DNI peruano tiene 8 dígitos. En los documentos de la DREA y las UGEL casi todo número
// suelto de 8 dígitos es un DNI (cuadros de méritos, resultados); los códigos modulares,
// de local o de plaza tienen otra longitud o letras, y las fechas llevan separadores.
// Por eso se oculta todo número suelto de 8 dígitos.
const DNI = /(?<![\d.,/-])\d{8}(?![\d.,/-]?\d)/g;

export const OCULTO = '********';

export const enmascararDni = (texto) => (texto == null ? texto : String(texto).replace(DNI, OCULTO));

/** Aplica el enmascaramiento a todos los textos de un objeto (p. ej. los datos que devuelve la IA). */
export function enmascararTodo(valor) {
  if (typeof valor === 'string') return enmascararDni(valor);
  if (Array.isArray(valor)) return valor.map(enmascararTodo);
  if (valor && typeof valor === 'object') {
    return Object.fromEntries(Object.entries(valor).map(([k, v]) => [k, enmascararTodo(v)]));
  }
  return valor;
}
