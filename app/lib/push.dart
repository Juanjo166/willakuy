import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'sesion.dart';

SupabaseClient get _db => Supabase.instance.client;

/// Notificaciones push con Firebase Cloud Messaging (plan gratuito; las envía /api/notificar).
/// Android y web. Si faltan los datos de Firebase en env.json, todo queda desactivado sin errores.
///
/// Se usa el token clásico de FCM (getToken/onTokenRefresh), que es el destino que acepta la API HTTP v1
/// en `message.token`. firebase_messaging 17 lo marca como obsoleto en favor de register()/onRegistered
/// (identificador de instalación), pero sigue funcionando.
// ignore_for_file: deprecated_member_use
class Push {
  static const _apagado = 'push_apagado'; // el usuario las desactivó en este dispositivo
  static const _preguntado = 'push_preguntado'; // ya se le ofreció activarlas

  static bool get disponible =>
      !Config.demo &&
      Config.firebaseProyecto.isNotEmpty &&
      (kIsWeb
          ? Config.firebaseAppWeb.isNotEmpty
          : defaultTargetPlatform == TargetPlatform.android && Config.firebaseAppAndroid.isNotEmpty);

  /// Clave VAPID propia (opcional): sin ella, Firebase usa la suya por defecto.
  static String? get _vapid => kIsWeb && Config.firebaseVapid.isNotEmpty ? Config.firebaseVapid : null;

  static bool _listo = false;
  static String? _token;
  static String? _usuarioRegistrado;

  /// Ruta de la app que hay que abrir porque el usuario tocó una notificación.
  static final abrir = ValueNotifier<String?>(null);

  static Future<void> iniciar() async {
    if (!disponible) return;
    try {
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: kIsWeb ? Config.firebaseClaveWeb : Config.firebaseClaveAndroid,
          appId: kIsWeb ? Config.firebaseAppWeb : Config.firebaseAppAndroid,
          messagingSenderId: Config.firebaseRemitente,
          projectId: Config.firebaseProyecto,
        ),
      );
      _listo = true;
      final m = FirebaseMessaging.instance;
      FirebaseMessaging.onMessageOpenedApp.listen(_abrirDe);
      final inicial = await m.getInitialMessage(); // la app se abrió tocando una notificación
      if (inicial != null) _abrirDe(inicial);
      m.onTokenRefresh.listen((t) {
        _token = t;
        unawaited(_registrar());
      });
      // Si ya dio permiso antes, se registra sin volver a preguntar (y al cambiar de cuenta)
      Sesion.usuario.addListener(_alCambiarUsuario);
      unawaited(_alCambiarUsuario());
    } catch (e) {
      debugPrint('Push no disponible: $e');
      _listo = false;
    }
  }

  static void _abrirDe(RemoteMessage m) {
    final ruta = m.data['ruta'];
    if (ruta is String && ruta.startsWith('/')) abrir.value = ruta;
  }

  static Future<bool> _permitido() async {
    final s = await FirebaseMessaging.instance.getNotificationSettings();
    return s.authorizationStatus == AuthorizationStatus.authorized ||
        s.authorizationStatus == AuthorizationStatus.provisional;
  }

  static Future<void> _alCambiarUsuario() async {
    final id = Sesion.usuario.value?.id;
    if (!_listo || id == null || id == _usuarioRegistrado) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_apagado) == true || !await _permitido()) return;
    try {
      _token ??= await FirebaseMessaging.instance.getToken(vapidKey: _vapid);
      await _registrar();
    } catch (e) {
      debugPrint('Push: $e');
    }
  }

  static Future<void> _registrar() async {
    final id = Sesion.usuario.value?.id;
    if (_token == null || id == null || _db.auth.currentUser == null) return;
    await _db.rpc('registrar_dispositivo', params: {'p_token': _token, 'p_plataforma': kIsWeb ? 'web' : 'android'});
    _usuarioRegistrado = id;
  }

  /// ¿Recibe notificaciones en este dispositivo?
  static Future<bool> activas() async {
    if (!_listo) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_apagado) != true && await _permitido();
  }

  /// Pide permiso y registra el dispositivo. Devuelve false si el usuario no lo permitió.
  static Future<bool> activar() async {
    if (!_listo) return false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_preguntado, true);
    final s = await FirebaseMessaging.instance.requestPermission();
    if (s.authorizationStatus != AuthorizationStatus.authorized &&
        s.authorizationStatus != AuthorizationStatus.provisional) {
      return false;
    }
    await prefs.remove(_apagado);
    _token = await FirebaseMessaging.instance.getToken(vapidKey: _vapid);
    await _registrar();
    return true;
  }

  /// Deja de enviar notificaciones a este dispositivo.
  static Future<void> desactivar() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_apagado, true);
    await quitar();
  }

  /// Quita este dispositivo de la cuenta actual (al cerrar sesión, para no recibir los avisos de otra persona).
  static Future<void> quitar() async {
    if (!_listo || _token == null || _db.auth.currentUser == null) return;
    try {
      await _db.rpc('quitar_dispositivo', params: {'p_token': _token});
    } catch (_) {/* sin red: el servidor lo borrará cuando FCM diga que no existe */}
    _usuarioRegistrado = null;
  }

  /// Al seguir una convocatoria: ofrece activar las notificaciones, una sola vez y solo si aún no están.
  static Future<void> ofrecer(BuildContext context) async {
    if (!_listo) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_preguntado) == true || await _permitido()) return;
    if (!context.mounted) return;
    final si = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.notifications_active_rounded),
        title: const Text('¿Te avisamos al instante?'),
        content: const Text(
            'Recibe una notificación cuando haya documentos nuevos, cambios o fechas próximas en las convocatorias que sigues.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Activar')),
        ],
      ),
    );
    await prefs.setBool(_preguntado, true);
    if (si != true) return;
    try {
      await activar();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensajeError(e))));
      }
    }
  }

  /// Explica en palabras simples por qué no se pudieron activar las notificaciones.
  static String mensajeError(Object e) {
    final t = '$e'.toLowerCase();
    if (t.contains('push service') || t.contains('registration failed')) {
      return 'Tu navegador no permitió registrar las notificaciones. En Brave, abre brave://settings/privacy, '
          'activa "Usar los servicios de Google para la mensajería push", reinicia el navegador y vuelve a intentarlo.';
    }
    if (t.contains('permission') || t.contains('denied') || t.contains('blocked')) {
      return 'Las notificaciones están bloqueadas. Actívalas en los ajustes del teléfono o del navegador.';
    }
    if (t.contains('network') || t.contains('socket') || t.contains('failed to fetch')) {
      return 'No hay conexión. Revisa tu internet y vuelve a intentarlo.';
    }
    return 'No se pudieron activar las notificaciones. Inténtalo de nuevo más tarde.';
  }
}
