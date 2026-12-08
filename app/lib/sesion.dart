import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'push.dart';

class Usuario {
  const Usuario({required this.id, this.email, this.nombre, this.rol = 'usuario', this.invitado = false});
  final String id;
  final String? email;
  final String? nombre;
  final String rol;
  final bool invitado;

  bool get esAdmin => rol == 'admin';
  String get nombreVisible => invitado ? 'Invitado' : (nombre?.isNotEmpty == true ? nombre! : (email ?? 'Usuario'));
  String get iniciales {
    final partes = nombreVisible.trim().split(RegExp(r'\s+'));
    return partes.take(2).map((p) => p.isEmpty ? '' : p[0].toUpperCase()).join();
  }
}

SupabaseClient get _db => Supabase.instance.client;

/// Sesión del usuario: cuenta (correo y contraseña), invitado o administrador.
class Sesion {
  static final usuario = ValueNotifier<Usuario?>(null);
  static bool get activa => usuario.value != null;
  static bool get esAdmin => usuario.value?.esAdmin ?? false;

  /// true cuando se abrió la app desde el enlace "recuperar contraseña":
  /// hay que pedir la nueva contraseña antes de seguir.
  static final recuperando = ValueNotifier<bool>(false);

  /// Cambia cualquiera de los dos avisos al router.
  static final cambios = Listenable.merge([usuario, recuperando]);

  /// Al abrir la app: recupera la sesión guardada, si existe.
  static Future<void> iniciar() async {
    // El enlace del correo vuelve con ?recuperar=1 (ver recuperarClave).
    recuperando.value = Uri.base.queryParameters['recuperar'] == '1';
    if (Config.demo) return;
    if (_db.auth.currentUser != null) await _cargarPerfil();
    _db.auth.onAuthStateChange.listen((e) => alEventoAuth(e.event));
  }

  /// Reacciona a los cambios de sesión de Supabase.
  @visibleForTesting
  static Future<void> alEventoAuth(AuthChangeEvent evento) async {
    if (evento == AuthChangeEvent.signedOut) {
      usuario.value = null;
    } else if (evento == AuthChangeEvent.passwordRecovery) {
      recuperando.value = true;
      if (!Config.demo) await _cargarPerfil();
    } else if (evento == AuthChangeEvent.userUpdated) {
      if (!Config.demo) await _cargarPerfil();
    }
  }

  /// Solo para pruebas: reemplaza la llamada a Supabase al verificar el código.
  @visibleForTesting
  static Future<void> Function(String email, String codigo)? verificarEnServidor;

  static Future<void> _cargarPerfil() async {
    final u = _db.auth.currentUser;
    if (u == null) {
      usuario.value = null;
      return;
    }
    final p = await _db.from('perfiles').select('nombre, rol').eq('id', u.id).maybeSingle();
    usuario.value = Usuario(
      id: u.id,
      email: u.email,
      nombre: p?['nombre'] ?? u.userMetadata?['nombre'],
      rol: p?['rol'] ?? 'usuario',
      invitado: u.isAnonymous,
    );
  }

  static Future<void> entrar(String email, String clave) async {
    if (Config.demo) {
      // Modo demo: un correo que contenga "admin" entra como administrador.
      usuario.value = Usuario(
        id: 'demo',
        email: email,
        nombre: email.split('@').first,
        rol: email.contains('admin') ? 'admin' : 'usuario',
      );
      return;
    }
    await _db.auth.signInWithPassword(email: email.trim(), password: clave);
    await _cargarPerfil();
  }

  /// Crea una cuenta. Si ya era invitado, conserva sus seguimientos.
  /// Devuelve true si Supabase pide confirmar el correo.
  static Future<bool> registrarse(String nombre, String email, String clave) async {
    if (Config.demo) {
      usuario.value = Usuario(id: 'demo', email: email, nombre: nombre);
      return false;
    }
    final actual = _db.auth.currentUser;
    if (actual != null && actual.isAnonymous) {
      await _db.auth.updateUser(UserAttributes(email: email.trim(), password: clave, data: {'nombre': nombre}));
      await _cargarPerfil();
      return _db.auth.currentUser?.email == null; // pendiente de confirmar
    }
    final r = await _db.auth.signUp(email: email.trim(), password: clave, data: {'nombre': nombre});
    if (r.session == null) return true;
    await _cargarPerfil();
    return false;
  }

  static Future<void> entrarComoInvitado() async {
    if (Config.demo) {
      usuario.value = const Usuario(id: 'invitado', invitado: true);
      return;
    }
    await _db.auth.signInAnonymously();
    await _cargarPerfil();
  }

  /// Envía al correo un enlace para crear una nueva contraseña.
  /// El enlace abre la web (también desde Android) en /nueva-clave.
  static Future<void> recuperarClave(String email) async {
    if (Config.demo) {
      await Future.delayed(const Duration(milliseconds: 700));
      return;
    }
    final web = kIsWeb ? Uri.base.origin : 'https://willakuy.lat';
    await _db.auth.resetPasswordForEmail(email.trim(), redirectTo: '$web/?recuperar=1');
  }

  /// Verifica el código de recuperación que llegó por correo.
  /// Crea una sesión temporal y lleva a la pantalla de nueva contraseña.
  static Future<void> verificarCodigo(String email, String codigo) async {
    if (verificarEnServidor != null) {
      await verificarEnServidor!(email, codigo);
    } else if (Config.demo) {
      await Future.delayed(const Duration(milliseconds: 500));
      if (codigo.trim() != '123456') throw Exception('Token has expired or is invalid');
    } else {
      await _db.auth.verifyOTP(email: email.trim(), token: codigo.trim(), type: OtpType.recovery);
      await _cargarPerfil();
    }
    recuperando.value = true;
  }

  /// ¿El enlace de recuperación sigue vigente? (si venció, no hay sesión).
  static bool get enlaceValido => Config.demo || _db.auth.currentUser != null;

  /// Guarda la nueva contraseña después de abrir el enlace del correo.
  static Future<void> cambiarClave(String nueva) async {
    if (!Config.demo) {
      await _db.auth.updateUser(UserAttributes(password: nueva));
      await _cargarPerfil();
    } else {
      usuario.value ??= const Usuario(id: 'demo', email: 'demo@demo.pe', nombre: 'demo');
    }
    recuperando.value = false;
  }

  static Future<void> salir() async {
    await Push.quitar(); // este dispositivo deja de recibir los avisos de esta cuenta
    if (!Config.demo) await _db.auth.signOut();
    usuario.value = null;
  }

  static String? get token => Config.demo ? null : _db.auth.currentSession?.accessToken;
}

/// Convierte errores de Supabase en mensajes claros.
String mensajeError(Object e) {
  final t = e is AuthException ? e.message : e.toString();
  if (t.contains('Invalid login credentials')) return 'Correo o contraseña incorrectos.';
  if (t.contains('already registered') || t.contains('already been registered')) return 'Ese correo ya tiene una cuenta.';
  if (t.contains('Password should be')) return 'La contraseña debe tener al menos 6 caracteres.';
  if (t.contains('Email not confirmed')) return 'Confirma tu correo antes de iniciar sesión.';
  if (t.contains('For security purposes') || t.contains('rate limit')) {
    return 'Ya enviamos un correo hace poco. Espera un minuto y vuelve a intentarlo.';
  }
  if (t.contains('Token has expired') || t.contains('otp_expired')) {
    return 'El código no es válido o ya venció. Pide uno nuevo.';
  }
  if (t.contains('should be different')) return 'La nueva contraseña debe ser distinta de la anterior.';
  if (t.contains('Anonymous sign-ins are disabled')) return 'El acceso como invitado está desactivado en Supabase.';
  return 'No se pudo completar: $t';
}
