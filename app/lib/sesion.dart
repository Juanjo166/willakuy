import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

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

  /// Al abrir la app: recupera la sesión guardada, si existe.
  static Future<void> iniciar() async {
    if (Config.demo) return;
    if (_db.auth.currentUser != null) await _cargarPerfil();
    _db.auth.onAuthStateChange.listen((e) async {
      if (e.event == AuthChangeEvent.signedOut) {
        usuario.value = null;
      } else if (e.event == AuthChangeEvent.userUpdated) {
        await _cargarPerfil();
      }
    });
  }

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

  static Future<void> salir() async {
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
  if (t.contains('Anonymous sign-ins are disabled')) return 'El acceso como invitado está desactivado en Supabase.';
  return 'No se pudo completar: $t';
}
