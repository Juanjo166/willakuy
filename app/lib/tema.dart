import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Un solo lugar para el estilo de toda la app.
class Tema {
  // Paleta tierra, tomada de la foto del Arco de Ayacucho.
  static const tinta = Color(0xFF1F1B17); // casi negro cálido: botones y textos
  static const crema = Color(0xFFF8F2E9); // velos y fondos de vidrio
  static const primario = Color(0xFFB5432C); // rojo terracota del Arco
  static const violeta = Color(0xFFB7791F); // ocre (nombre antiguo, se mantiene)
  static const celeste = Color(0xFF5B7B4A); // verde andino (nombre antiguo)
  static const fondo = Color(0xFFF6F1EA);
  static const borde = Color(0xFFE8DED1);
  static const texto = tinta;
  static const suave = Color(0xFF6E655C);
  static const acento = Color(0xFFD9822B); // fechas y avisos
  static const exito = Color(0xFF4F7A3A);
  static const neutro = Color(0xFF8A8178);

  /// Logo: el Arco de Ayacucho en un círculo terracota.
  static const logo = 'assets/img/logo.png';

  /// Foto de fondo de la portada y las cabeceras.
  static const foto = 'assets/img/catedral.jpg';

  static const degradado = LinearGradient(
    colors: [Color(0xFF1F1B17), Color(0xFF45362B)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const sombra = [
    BoxShadow(color: Color(0x142B1D12), blurRadius: 24, offset: Offset(0, 8)),
  ];

  /// Foto del Arco con velo oscuro, para cabeceras con texto blanco.
  static BoxDecoration fotoOscura({BorderRadius? radio}) => BoxDecoration(
        color: tinta,
        borderRadius: radio,
        image: const DecorationImage(
          image: AssetImage(foto),
          fit: BoxFit.cover,
          alignment: Alignment(.4, -.35),
          filterQuality: FilterQuality.high,
          colorFilter: ColorFilter.mode(Color(0xA8211B16), BlendMode.srcOver),
        ),
      );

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
    // Los botones reemplazan todo su estilo de texto: sin la fuente aquí, Android usa Roboto.
    final boton = txt.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 15);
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
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: borde),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(shape: pildora, padding: relleno,
            backgroundColor: tinta, foregroundColor: Colors.white,
            textStyle: boton),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(shape: pildora, padding: relleno,
            side: const BorderSide(color: tinta), foregroundColor: tinta,
            textStyle: boton),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
          shape: pildora, backgroundColor: tinta, foregroundColor: Colors.white),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: tinta, textStyle: boton?.copyWith(fontWeight: FontWeight.w600)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: tinta),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: const BorderSide(color: borde)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: const BorderSide(color: borde)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: const BorderSide(color: tinta, width: 1.5)),
      ),
      // El color del texto va explícito: si labelStyle no trae color, Flutter descarta el
      // del chip y hereda el del entorno (en Android salía blanco sobre blanco).
      chipTheme: base.chipTheme.copyWith(
        shape: const StadiumBorder(side: BorderSide(color: borde)),
        backgroundColor: Colors.white,
        selectedColor: tinta,
        secondarySelectedColor: tinta,
        labelStyle: txt.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected)
              ? Colors.white
              : s.contains(WidgetState.disabled)
                  ? neutro
                  : tinta),
        ),
        secondaryLabelStyle: txt.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
        iconTheme: const IconThemeData(color: primario, size: 18),
        checkmarkColor: Colors.white,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: crema,
        indicatorColor: tinta.withValues(alpha: .10),
        labelTextStyle: WidgetStatePropertyAll(txt.labelSmall?.copyWith(fontWeight: FontWeight.w600)),
      ),
    );
  }
}

/// Logo propio: el Arco de Ayacucho en un círculo terracota, con o sin nombre.
class Logo extends StatelessWidget {
  const Logo({this.tam = 40, this.conTexto = true, this.claro = false, super.key});
  final double tam;
  final bool conTexto, claro;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Image.asset(Tema.logo, width: tam, height: tam, filterQuality: FilterQuality.high, semanticLabel: 'Willakuy'),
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
