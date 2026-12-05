/// Configuración por --dart-define (ver app/env.example.json).
class Config {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Web en Vercel: vacío (mismo dominio, /api/...).
  /// Android: la URL completa, p. ej. https://willakuy.vercel.app
  static const apiBase = String.fromEnvironment('API_BASE');

  /// Sin SUPABASE_URL la app usa datos de ejemplo (lib/demo.dart).
  static const demo = supabaseUrl == '';
}
