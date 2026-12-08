// Pruebas del ocultamiento de DNI (Ley N.° 29733). Corre con: node --test "api/_pruebas/*.test.js"
// La carpeta empieza con "_" para que Vercel no la publique como función.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { enmascararDni, enmascararTodo, OCULTO } from '../_lib/privacidad.js';

test('oculta un DNI suelto de 8 dígitos', () => {
  assert.equal(enmascararDni('DNI 12345678'), `DNI ${OCULTO}`);
  assert.equal(enmascararDni('DNI:12345678, apto'), `DNI:${OCULTO}, apto`);
});

test('oculta varios DNI en el mismo texto (cuadro de méritos)', () => {
  assert.equal(enmascararDni('Huamanga 45678912 y 87654321'), `Huamanga ${OCULTO} y ${OCULTO}`);
});

test('no toca códigos modulares, números largos, montos, fechas ni números de resolución', () => {
  for (const texto of ['código modular 0123456', '123456789', 'S/ 12345678.50', '12/12/2026', 'RD N.° 01234-2026']) {
    assert.equal(enmascararDni(texto), texto);
  }
});

test('respeta null y undefined', () => {
  assert.equal(enmascararDni(null), null);
  assert.equal(enmascararDni(undefined), undefined);
});

test('enmascararTodo recorre objetos y listas y solo cambia textos', () => {
  const datos = { a: 'DNI 12345678', b: ['x 87654321', 5], c: { d: 12345678, e: null } };
  assert.deepEqual(enmascararTodo(datos), { a: `DNI ${OCULTO}`, b: [`x ${OCULTO}`, 5], c: { d: 12345678, e: null } });
});
