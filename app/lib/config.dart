/// Configuración por --dart-define (ver app/env.example.json).
class Config {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Web en Vercel: vacío (mismo dominio, /api/...).
  /// Android: la URL completa, p. ej. https://willakuy.lat
  static const apiBase = String.fromEnvironment('API_BASE');

  /// Sin SUPABASE_URL la app usa datos de ejemplo (lib/demo.dart).
  static const demo = supabaseUrl == '';

  /// Notificaciones push (Firebase Cloud Messaging, plan gratuito). Son datos públicos del proyecto
  /// de Firebase (Configuración del proyecto > General). Sin ellos la app funciona sin push.
  static const firebaseProyecto = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const firebaseRemitente = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const firebaseClaveWeb = String.fromEnvironment('FIREBASE_API_KEY_WEB');
  static const firebaseAppWeb = String.fromEnvironment('FIREBASE_APP_ID_WEB');
  static const firebaseClaveAndroid = String.fromEnvironment('FIREBASE_API_KEY_ANDROID');
  static const firebaseAppAndroid = String.fromEnvironment('FIREBASE_APP_ID_ANDROID');
  /// Clave pública VAPID (Cloud Messaging > Certificados push web), solo para la web.
  static const firebaseVapid = String.fromEnvironment('FIREBASE_VAPID_KEY');
}
