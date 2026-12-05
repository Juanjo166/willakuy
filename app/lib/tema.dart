import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Un solo lugar para el estilo de toda la app.
class Tema {
  static const primario = Color(0xFF3B6CFF); // azul vivo
  static const violeta = Color(0xFF7B5CFA);
  static const celeste = Color(0xFF459AFF);
  static const fondo = Color(0xFFF4F7FE);
  static const borde = Color(0xFFE6EBF5);
  static const texto = Color(0xFF1B2440);
  static const suave = Color(0xFF6B7591);
  static const acento = Color(0xFFFF9F43); // fechas y avisos

  static const degradado = LinearGradient(
    colors: [Color(0xFF3B6CFF), Color(0xFF7B5CFA)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const sombra = [
    BoxShadow(color: Color(0x143B6CFF), blurRadius: 24, offset: Offset(0, 8)),
  ];

  static ThemeData claro() {
    final esquema = ColorScheme.fromSeed(
      seedColor: primario,
      primary: primario,
      secondary: violeta,
      surface: fondo,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: esquema);
    final txt = GoogleFonts.plusJakartaSansTextTheme(base.textTheme)
        .apply(bodyColor: texto, displayColor: texto);
    const pildora = StadiumBorder();
    const relleno = EdgeInsets.symmetric(horizontal: 24, vertical: 16);
    return base.copyWith(
      textTheme: txt,
      scaffoldBackgroundColor: fondo,
      appBarTheme: AppBarTheme(
        backgroundColor: fondo,
        surfaceTintColor: Colors.transparent,
        foregroundColor: texto,
        titleTextStyle: txt.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: borde),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(shape: pildora, padding: relleno,
            textStyle: const TextStyle(fontWeight: FontWeight.w700)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(shape: pildora, padding: relleno,
            side: const BorderSide(color: primario), foregroundColor: primario,
            textStyle: const TextStyle(fontWeight: FontWeight.w700)),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(shape: pildora),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: const BorderSide(color: borde)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: const BorderSide(color: borde)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: const BorderSide(color: primario, width: 1.5)),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: const StadiumBorder(side: BorderSide(color: borde)),
        backgroundColor: Colors.white,
        selectedColor: primario,
        secondarySelectedColor: primario,
        labelStyle: const TextStyle(fontWeight: FontWeight.w600),
        secondaryLabelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        checkmarkColor: Colors.white,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: primario.withValues(alpha: .12),
        labelTextStyle: WidgetStatePropertyAll(txt.labelSmall?.copyWith(fontWeight: FontWeight.w600)),
      ),
    );
  }
}

/// Logo propio: cuadro con degradado y burbuja de diálogo.
class Logo extends StatelessWidget {
  const Logo({this.tam = 40, this.conTexto = true, this.claro = false, super.key});
  final double tam;
  final bool conTexto, claro;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: tam,
          height: tam,
          decoration: BoxDecoration(
            gradient: claro ? null : Tema.degradado,
            color: claro ? Colors.white : null,
            borderRadius: BorderRadius.circular(tam * .3),
          ),
          child: Icon(Icons.forum_rounded, size: tam * .55, color: claro ? Tema.primario : Colors.white),
        ),
        if (conTexto) ...[
          SizedBox(width: tam * .3),
          Text('Willakuy',
              style: TextStyle(
                  fontSize: tam * .5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.5,
                  color: claro ? Colors.white : Tema.texto)),
        ],
      ]);
}

/// Botón píldora con degradado.
class BotonDegradado extends StatelessWidget {
  const BotonDegradado({required this.texto, required this.onTap, this.icono, super.key});
  final String texto;
  final VoidCallback onTap;
  final IconData? icono;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
            gradient: Tema.degradado, borderRadius: BorderRadius.all(Radius.circular(40)), boxShadow: Tema.sombra),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(40),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
              child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(texto, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                if (icono != null) ...[const SizedBox(width: 8), Icon(icono, color: Colors.white, size: 18)],
              ]),
            ),
          ),
        ),
      );
}
