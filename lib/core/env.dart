/// Environment settings — read at build time from env.json
/// Run with: flutter run --dart-define-from-file=env.json
/// This way the keys are never written in the code or pushed to GitHub.
class Env {
  Env._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Are the keys present? If not, we show a screen telling the developer what to do
  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
