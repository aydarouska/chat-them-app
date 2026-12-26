import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../crypto/key_store.dart';
import '../data/chat_service.dart';
import '../data/local_store.dart';
import '../data/media_service.dart';
import '../data/online_service.dart';
import '../data/push_service.dart';
import '../l10n/app_strings.dart';

/// =====================================================================
/// Providers (Riverpod) — each service is created once and shared across the app
/// =====================================================================

final supabaseProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

/// Overridden in main after the local database is opened
final localStoreProvider = Provider<LocalStore>((ref) => throw UnimplementedError());

/// Auth state — changes when the user signs in or out
final authStateProvider = StreamProvider<AuthState>((ref) {
  return ref.watch(supabaseProvider).auth.onAuthStateChange;
});

final keyStoreProvider = Provider<KeyStore>((ref) => KeyStore(ref.watch(supabaseProvider)));
final mediaServiceProvider = Provider<MediaService>((ref) => MediaService(ref.watch(supabaseProvider)));
final pushServiceProvider = Provider<PushService>((ref) => PushService(ref.watch(supabaseProvider)));

final chatServiceProvider = Provider<ChatService>((ref) {
  return ChatService(
    client: ref.watch(supabaseProvider),
    keys: ref.watch(keyStoreProvider),
    local: ref.watch(localStoreProvider),
    media: ref.watch(mediaServiceProvider),
  );
});

final onlineProvider = ChangeNotifierProvider<OnlineService>((ref) => OnlineService(ref.watch(supabaseProvider)));

/// Session setup after sign-in: keys + channels + presence
/// Re-created automatically if the user changes (key = user id)
final sessionReadyProvider = FutureProvider.family<void, String>((ref, userId) async {
  final chat = ref.read(chatServiceProvider);
  final online = ref.read(onlineProvider);
  // Register cleanup before any await, so the channels are closed even if something fails halfway
  ref.onDispose(() {
    chat.stop();
    online.stop();
  });
  await chat.start();
  final me = await chat.me();
  await online.start(announce: me.showLastSeen);
});

/// The user's local settings (language, tone check...), kept in secure storage
class SettingsController extends ChangeNotifier {
  static const _storage = FlutterSecureStorage();
  static const _toneKey = 'chat_them_tone_check';
  static const _languageKey = 'chat_them_language';

  bool toneCheck = true;

  /// The app's language: English until the user picks another one
  Locale locale = Locale(AppStrings.fallback.localeName);

  Future<void> load() async {
    try {
      toneCheck = (await _storage.read(key: _toneKey)) != 'off';
      locale = Locale(AppStrings.forCode(await _storage.read(key: _languageKey)).localeName);
    } catch (e) {
      // Storage problem => start with the defaults instead of not opening at all
      debugPrint('Settings not loaded: $e');
    }
    notifyListeners();
  }

  Future<void> setToneCheck(bool v) async {
    toneCheck = v;
    await _storage.write(key: _toneKey, value: v ? 'on' : 'off');
    notifyListeners();
  }

  Future<void> setLanguage(String code) async {
    locale = Locale(AppStrings.forCode(code).localeName);
    // Switch the screen first, then save, so the change feels instant
    notifyListeners();
    await _storage.write(key: _languageKey, value: locale.languageCode);
  }
}

/// Overridden in main with a controller that has already loaded
final settingsProvider = ChangeNotifierProvider<SettingsController>((ref) => SettingsController()..load());
