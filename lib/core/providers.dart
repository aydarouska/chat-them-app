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
/// الـ Providers (Riverpod) — كل خدمة بتتعمل مرة واحدة وتتشارك في التطبيق
/// =====================================================================

final supabaseProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

/// بيتعمله override في main بعد فتح الداتابيز المحلية
final localStoreProvider = Provider<LocalStore>((ref) => throw UnimplementedError());

/// حالة تسجيل الدخول — بيتغير لما المستخدم يدخل أو يخرج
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

/// تجهيز الجلسة بعد الدخول: المفاتيح + القنوات + التواجد
/// بيتعاد تلقائيًا لو المستخدم اتغير (key = user id)
final sessionReadyProvider = FutureProvider.family<void, String>((ref, userId) async {
  final chat = ref.read(chatServiceProvider);
  final online = ref.read(onlineProvider);
  // بنسجل التنظيف قبل أي await علشان لو حصل خطأ في النص القنوات برضه تتقفل
  ref.onDispose(() {
    chat.stop();
    online.stop();
  });
  await chat.start();
  final me = await chat.me();
  await online.start(announce: me.showLastSeen);
});

/// إعدادات المستخدم المحلية (فحص النبرة...) محفوظة في المخزن الآمن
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
