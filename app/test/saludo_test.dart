import 'package:flutter_test/flutter_test.dart';
import 'package:willakuy/saludo.dart';

void main() {
  DateTime h(int hora, int min) => DateTime(2026, 12, 5, hora, min);

  test('saludo e ícono según la hora de Ayacucho', () {
    expect(momentoDelDia(h(4, 59)), ('Buenas noches', IconosDia.luna));
    expect(momentoDelDia(h(5, 0)), ('Buenos días', IconosDia.amanecer));
    expect(momentoDelDia(h(6, 30)), ('Buenos días', IconosDia.sol));
    expect(momentoDelDia(h(12, 0)), ('Buenas tardes', IconosDia.solTarde));
    expect(momentoDelDia(h(17, 30)), ('Buenas tardes', IconosDia.atardecer));
    expect(momentoDelDia(h(19, 0)), ('Buenas noches', IconosDia.luna));
    expect(momentoDelDia(h(23, 59)), ('Buenas noches', IconosDia.luna));
  });
}
