/// إعدادات البيئة — بتتقري وقت البناء من ملف env.json
/// التشغيل: flutter run --dart-define-from-file=env.json
/// كده المفاتيح مابتتكتبش في الكود ومابتترفعش على GitHub.
class Env {
  Env._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// هل المفاتيح موجودة؟ لو لأ بنعرض شاشة توضح للمطور يعمل إيه
  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
