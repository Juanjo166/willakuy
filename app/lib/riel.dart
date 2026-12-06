import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'tema.dart';

/// Barra lateral en forma de píldora, la misma en la portada y en todos los módulos.
///
/// [actual] es la ruta del módulo abierto ('/', '/inicio', '/documentos',
/// '/avisos' o '/asistente'); [onIr] recibe la ruta elegida.
class RielNavegacion extends StatelessWidget {
  const RielNavegacion({required this.actual, required this.onIr, this.contadores = const {}, super.key});
  final String? actual;

  /// Número a mostrar sobre un destino, p. ej. {'/avisos': 3}.
  final Map<String, int> contadores;
  final ValueChanged<String> onIr;

  static const destinos = [
    (Icons.home_rounded, '/', 'Inicio'),
    (Icons.grid_view_rounded, '/inicio', 'Convocatorias'),
    (Icons.description_outlined, '/documentos', 'Documentos'),
    (Icons.notifications_none_rounded, '/avisos', 'Avisos'),
    (Icons.chat_bubble_outline_rounded, '/asistente', 'Asistente'),
  ];

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(36),
      boxShadow: Tema.sombra,
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(36),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 16),
          decoration: BoxDecoration(
            color: Tema.crema.withValues(alpha: .74),
            borderRadius: BorderRadius.circular(36),
            border: Border.all(color: Colors.white.withValues(alpha: .6)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (icono, ruta, nombre) in destinos)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: _Boton(
                    icono: icono,
                    nombre: nombre,
                    sel: actual == ruta,
                    contador: contadores[ruta] ?? 0,
                    onTap: () => onIr(ruta),
                  ),
                ),
              const SizedBox(height: 10),
              Semantics(
                button: true,
                label: 'Pregunta al asistente',
                child: InkWell(
                  onTap: () => onIr('/asistente'),
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      image: const DecorationImage(
                        image: AssetImage(Tema.foto),
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Pregunta\nal asistente',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.2,
                  color: Color(0xFF5D554D),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Boton extends StatelessWidget {
  const _Boton({
    required this.icono,
    required this.nombre,
    required this.sel,
    required this.onTap,
    this.contador = 0,
  });
  final int contador;
  final IconData icono;
  final String nombre;
  final bool sel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: nombre,
    waitDuration: const Duration(milliseconds: 500),
    child: Material(
      color: sel ? Tema.tinta : Colors.transparent,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Badge(
            isLabelVisible: contador > 0,
            label: Text('$contador'),
            child: Icon(icono, size: 19, color: sel ? Colors.white : Tema.tinta),
          ),
        ),
      ),
    ),
  );
}
