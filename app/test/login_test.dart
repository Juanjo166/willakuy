import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import 'package:willakuy/main.dart';
import 'package:willakuy/sesion.dart';
import 'package:willakuy/tema.dart';

/// Inicio de sesión, registro e invitado (modo demo, sin Supabase).
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  setUp(() {
    Sesion.usuario.value = null;
    Sesion.recuperando.value = false;
  });

  /// Abre el login en tamaño de celular.
  Future<void> abrirLogin(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    routerApp.go('/login'); // directo al login, sin pasar por la portada
    await tester.pumpWidget(const WillakuyApp());
    await tester.pumpAndSettle();
  }

  /// Deja terminar las esperas simuladas del modo demo (datos de la app).
  Future<void> dejarTerminar(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  Finder campo(String texto) => find.widgetWithText(TextFormField, texto);
  final boton = find.byType(BotonDegradado);

  group('Iniciar sesión', () {
    testWidgets('pide un correo válido y una contraseña de 6 caracteres', (tester) async {
      await abrirLogin(tester);
      await tester.enterText(campo('Correo electrónico'), 'no-es-correo');
      await tester.enterText(campo('Contraseña'), '123');
      await tester.tap(boton);
      await tester.pumpAndSettle();
      expect(find.text('Correo no válido'), findsOneWidget);
      expect(find.text('Mínimo 6 caracteres'), findsOneWidget);
      expect(Sesion.activa, isFalse);
    });

    testWidgets('una cuenta normal entra sin permisos de administrador', (tester) async {
      await abrirLogin(tester);
      await tester.enterText(campo('Correo electrónico'), 'docente@demo.pe');
      await tester.enterText(campo('Contraseña'), 'clave123');
      await tester.tap(boton);
      await dejarTerminar(tester);
      expect(Sesion.activa, isTrue);
      expect(Sesion.esAdmin, isFalse);
      expect(Sesion.usuario.value!.email, 'docente@demo.pe');
    });

    testWidgets('un correo con "admin" entra como administrador (demo)', (tester) async {
      await abrirLogin(tester);
      await tester.enterText(campo('Correo electrónico'), 'admin@demo.pe');
      await tester.enterText(campo('Contraseña'), 'clave123');
      await tester.tap(boton);
      await dejarTerminar(tester);
      expect(Sesion.esAdmin, isTrue);
    });
  });

  group('Crear cuenta', () {
    testWidgets('pide el nombre completo', (tester) async {
      await abrirLogin(tester);
      await tester.tap(find.text('Crear cuenta').first); // pestaña
      await tester.pumpAndSettle();
      expect(find.text('Crea tu cuenta'), findsOneWidget);
      await tester.enterText(campo('Nombre completo'), 'Al');
      await tester.enterText(campo('Correo electrónico'), 'nuevo@demo.pe');
      await tester.enterText(campo('Contraseña'), 'clave123');
      await tester.tap(boton);
      await tester.pumpAndSettle();
      expect(find.text('Escribe tu nombre'), findsOneWidget);
      expect(Sesion.activa, isFalse);
    });

    testWidgets('con los datos completos crea la cuenta con su nombre', (tester) async {
      await abrirLogin(tester);
      await tester.tap(find.text('Crear cuenta').first);
      await tester.pumpAndSettle();
      await tester.enterText(campo('Nombre completo'), 'Ana Quispe');
      await tester.enterText(campo('Correo electrónico'), 'ana@demo.pe');
      await tester.enterText(campo('Contraseña'), 'clave123');
      await tester.tap(boton);
      await dejarTerminar(tester);
      expect(Sesion.usuario.value?.nombre, 'Ana Quispe');
      expect(Sesion.usuario.value?.iniciales, 'AQ');
    });
  });

  testWidgets('continuar como invitado', (tester) async {
    await abrirLogin(tester);
    await tester.tap(find.text('Continuar como invitado'));
    await dejarTerminar(tester);
    expect(Sesion.usuario.value?.invitado, isTrue);
    expect(Sesion.usuario.value?.nombreVisible, 'Invitado');
  });

  group('Mensajes de error de Supabase en español', () {
    final casos = {
      'Invalid login credentials': 'Correo o contraseña incorrectos.',
      'User already registered': 'Ese correo ya tiene una cuenta.',
      'Password should be at least 6 characters': 'La contraseña debe tener al menos 6 caracteres.',
      'Email not confirmed': 'Confirma tu correo antes de iniciar sesión.',
      'Token has expired or is invalid': 'El código no es válido o ya venció. Pide uno nuevo.',
    };
    casos.forEach((ingles, espanol) {
      test(ingles, () => expect(mensajeError(AuthException(ingles)), espanol));
    });
  });
}
