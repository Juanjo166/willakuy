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

  /// Posición fija en pantalla (desde la esquina superior izquierda de la ventana).
  /// La usan la portada y los módulos, para que la barra no "salte" al navegar.
  static const izquierda = 44.0;
  static const arriba = 144.0;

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
      // Sin recortar, para que el número de avisos no quede cortado por el círculo.
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Badge(
              isLabelVisible: contador > 0,
              label: Text('$contador'),
              child: Icon(icono, size: 19, color: sel ? Colors.white : Tema.tinta),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Barra inferior para móvil: píldora con íconos, y el nombre solo en la
/// sección abierta para que siempre quepa (incluso "Documentos").
class BarraMovil extends StatelessWidget {
  const BarraMovil({
    required this.destinos,
    required this.actual,
    required this.onIr,
    this.contadores = const {},
    super.key,
  });

  /// (ícono, ícono seleccionado, nombre) de cada sección.
  final List<(IconData, IconData, String)> destinos;
  final int actual;
  final ValueChanged<int> onIr;

  /// Número a mostrar sobre el ícono, por nombre de sección (p. ej. avisos sin leer).
  final Map<String, int> contadores;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(40),
          boxShadow: Tema.sombra,
        ),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Tema.crema,
            borderRadius: BorderRadius.circular(40),
            border: Border.all(color: Tema.borde),
          ),
          child: LayoutBuilder(
            builder: (context, c) {
              // En pantallas muy angostas, solo íconos.
              final conNombre = c.maxWidth >= 300;
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final (i, (icono, iconoSel, nombre)) in destinos.indexed)
                    _ItemMovil(
                      icono: i == actual ? iconoSel : icono,
                      nombre: nombre,
                      sel: i == actual,
                      conNombre: conNombre,
                      contador: contadores[nombre] ?? 0,
                      onTap: () => onIr(i),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

class _ItemMovil extends StatelessWidget {
  const _ItemMovil({
    required this.icono,
    required this.nombre,
    required this.sel,
    required this.conNombre,
    required this.onTap,
    this.contador = 0,
  });
  final IconData icono;
  final String nombre;
  final bool sel, conNombre;
  final VoidCallback onTap;
  final int contador;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: sel,
    label: contador > 0 ? '$nombre, $contador sin leer' : nombre,
    excludeSemantics: true,
    child: Tooltip(
      message: nombre,
      child: Material(
        color: sel ? Tema.tinta : Colors.transparent,
        shape: const StadiumBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: sel && conNombre ? 14 : 12),
              child: SizedBox(
                height: 46,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Badge(
                      isLabelVisible: contador > 0,
                      label: Text('$contador'),
                      child: Icon(icono, size: 21, color: sel ? Colors.white : Tema.tinta),
                    ),
                    if (sel && conNombre) ...[
                      const SizedBox(width: 6),
                      Text(
                        nombre,
                        maxLines: 1,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
