import 'dart:async';

import 'package:flutter/material.dart';

/// Íconos de línea fina (Lucide, trazo 300). Fuente en assets/fonts/lucide-300.ttf.
class IconosDia {
  static const _f = 'LucideFino';
  static const amanecer = IconData(57721, fontFamily: _f);
  static const sol = IconData(57720, fontFamily: _f);
  static const solTarde = IconData(58033, fontFamily: _f);
  static const atardecer = IconData(57722, fontFamily: _f);
  static const luna = IconData(57630, fontFamily: _f);
}

/// Hora actual en Ayacucho (Perú: UTC−5 todo el año, sin horario de verano),
/// sin importar la zona horaria del celular.
DateTime horaAyacucho() => DateTime.now().toUtc().subtract(const Duration(hours: 5));

/// Saludo e ícono según el momento del día en Ayacucho.
(String, IconData) momentoDelDia([DateTime? hora]) {
  final h = hora ?? horaAyacucho();
  final minutos = h.hour * 60 + h.minute;
  if (minutos >= 5 * 60 && minutos < 6 * 60 + 30) return ('Buenos días', IconosDia.amanecer);
  if (minutos >= 6 * 60 + 30 && minutos < 12 * 60) return ('Buenos días', IconosDia.sol);
  if (minutos >= 12 * 60 && minutos < 17 * 60 + 30) return ('Buenas tardes', IconosDia.solTarde);
  if (minutos >= 17 * 60 + 30 && minutos < 19 * 60) return ('Buenas tardes', IconosDia.atardecer);
  return ('Buenas noches', IconosDia.luna);
}

/// "Buenos días ☀" con ícono de línea fina. Se actualiza solo cada minuto.
class Saludo extends StatefulWidget {
  const Saludo({this.estilo, super.key});
  final TextStyle? estilo;

  @override
  State<Saludo> createState() => _SaludoState();
}

class _SaludoState extends State<Saludo> {
  late var _momento = momentoDelDia();
  Timer? _reloj;

  @override
  void initState() {
    super.initState();
    _reloj = Timer.periodic(const Duration(minutes: 1), (_) {
      final nuevo = momentoDelDia();
      if (nuevo != _momento && mounted) setState(() => _momento = nuevo);
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (texto, icono) = _momento;
    final estilo = widget.estilo ?? DefaultTextStyle.of(context).style;
    final tam = (estilo.fontSize ?? 28) * .9;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: Text(texto, style: estilo)),
      SizedBox(width: tam * .45),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 600),
        child: Icon(icono, key: ValueKey(icono), size: tam, color: estilo.color),
      ),
    ]);
  }
}
