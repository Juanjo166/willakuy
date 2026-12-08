import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent;
import 'package:willakuy/main.dart';
import 'package:willakuy/pantallas/nueva_clave.dart';
import 'package:willakuy/sesion.dart';

/// Recuperar contraseña con el código de 6 dígitos (modo demo, sin Supabase).
///
/// Incidente: en el celular, al escribir el código y tocar "Continuar",
/// toda la pantalla se ponía negra.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  setUp(() {
    Sesion.usuario.value = null;
    Sesion.recuperando.value = false;
    Sesion.verificarEnServidor = null;
  });

  Finder enCuadro(Finder f) => find.descendant(of: find.byType(AlertDialog), matching: f);

  /// Abre el login, pide el código para [correo] y escribe [codigo].
  Future<void> pedirYEscribirCodigo(WidgetTester tester, {String correo = 'admin@demo.pe', String codigo = '123456'}) async {
    tester.view.physicalSize = const Size(390, 844); // celular
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    routerApp.go('/login'); // directo al login, sin pasar por la portada
    await tester.pumpWidget(const WillakuyApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('¿Olvidaste tu contraseña?'));
    await tester.pumpAndSettle();
    await tester.enterText(enCuadro(find.byType(TextFormField)), correo);
    await tester.tap(find.text('Enviar código'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('te llegó un correo con un código'), findsOneWidget);

    await tester.enterText(enCuadro(find.byType(TextFormField)), codigo);
  }

  /// Revisa que se vea "Crea tu nueva contraseña" y no una pantalla vacía.
  void verNuevaClave(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    expect(find.byType(AlertDialog), findsNothing, reason: 'el cuadro del código debe cerrarse');
    expect(find.byType(NuevaClavePantalla), findsOneWidget, reason: 'sin pantalla la app se ve negra');
    expect(find.text('Crea tu nueva contraseña'), findsOneWidget);
    expect(routerApp.state.matchedLocation, '/nueva-clave');
  }

  testWidgets('código correcto (demo): abre "Crea tu nueva contraseña"', (tester) async {
    await pedirYEscribirCodigo(tester);
    await tester.tap(find.text('Continuar'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    verNuevaClave(tester);
  });

  // Supabase avisa "passwordRecovery" mientras verifyOTP todavía no termina y
  // luego la app carga el perfil por la red. Se prueba con redes rápidas y lentas.
  for (final red in const [0, 50, 150, 300, 800]) {
    testWidgets('código correcto como en Supabase (perfil carga en $red ms)', (tester) async {
      Sesion.verificarEnServidor = (email, codigo) async {
        Sesion.alEventoAuth(AuthChangeEvent.passwordRecovery);
        await Future<void>.delayed(Duration(milliseconds: red));
        Sesion.usuario.value = Usuario(id: 'u1', email: email, rol: 'admin');
      };
      await pedirYEscribirCodigo(tester);
      await tester.tap(find.text('Continuar'));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      verNuevaClave(tester);
    });
  }

  testWidgets('código incorrecto: muestra el error y sigue en el cuadro', (tester) async {
    await pedirYEscribirCodigo(tester, codigo: '000000');
    await tester.tap(find.text('Continuar'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('El código no es válido o ya venció. Pide uno nuevo.'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(Sesion.recuperando.value, isFalse);
  });

  testWidgets('guardar la nueva contraseña entra a la app', (tester) async {
    await pedirYEscribirCodigo(tester);
    await tester.tap(find.text('Continuar'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Nueva contraseña'), 'clave123');
    await tester.enterText(find.widgetWithText(TextFormField, 'Repite la contraseña'), 'clave123');
    await tester.tap(find.text('Guardar contraseña'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(Sesion.recuperando.value, isFalse);
    expect(routerApp.state.matchedLocation, '/inicio');
  });
}
