import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../crypto/key_store.dart';
import '../data/chat_service.dart';
import '../data/local_store.dart';
import '../data/media_service.dart';
import '../data/online_service.dart';
import '../data/push_service.dart';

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

/// The user's local settings (tone check...), kept in secure storage
class SettingsController extends ChangeNotifier {
  static const _storage = FlutterSecureStorage();
  static const _toneKey = 'chat_them_tone_check';

  bool toneCheck = true;

  Future<void> load() async {
    toneCheck = (await _storage.read(key: _toneKey)) != 'off';
    notifyListeners();
  }

  Future<void> setToneCheck(bool v) async {
    toneCheck = v;
    await _storage.write(key: _toneKey, value: v ? 'on' : 'off');
    notifyListeners();
  }
}

final settingsProvider = ChangeNotifierProvider<SettingsController>((ref) => SettingsController()..load());
