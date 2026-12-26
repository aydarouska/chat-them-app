/// Environment settings — read at build time from env.json
/// Run with: flutter run --dart-define-from-file=env.json
/// This way the keys are never written in the code or pushed to GitHub.
class Env {
  Env._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  // Firebase (notifications). Only needed on iOS: Android reads google-services.json
  static const firebaseApiKey = String.fromEnvironment('FIREBASE_IOS_API_KEY');
  static const firebaseAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');
  static const firebaseSenderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');

  /// Privacy policy and terms (the stores ask for a public page)
  static const privacyUrl = 'https://aydarouska.github.io/chat-them-app/privacy.html';

  /// Are the keys present? If not, we show a screen telling the developer what to do
  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
