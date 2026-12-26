import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/env.dart';

/// =====================================================================
/// Notifications (FCM)
/// Android reads android/app/google-services.json; iOS takes its keys from env.json.
/// Neither is on GitHub. Without them the app carries on without notifications — it does not crash.
/// =====================================================================
class PushService {
  PushService(this._client);

  final SupabaseClient _client;
  bool _ready = false;

  /// null on Android => Firebase uses google-services.json
  static FirebaseOptions? get _iosOptions =>
      defaultTargetPlatform == TargetPlatform.iOS && !kIsWeb && Env.firebaseAppId.isNotEmpty
          ? const FirebaseOptions(
              apiKey: Env.firebaseApiKey,
              appId: Env.firebaseAppId,
              messagingSenderId: Env.firebaseSenderId,
              projectId: Env.firebaseProjectId,
            )
          : null;

  /// [onOpenConversation] is called when the user taps a notification
  Future<void> init({required void Function(String conversationId) onOpenConversation}) async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: _iosOptions);
      final fcm = FirebaseMessaging.instance;
      await fcm.requestPermission();
      final token = await fcm.getToken();
      if (token != null) await _saveToken(token);
      fcm.onTokenRefresh.listen(_saveToken);

      // Notification tapped while the app is in the background
      FirebaseMessaging.onMessageOpenedApp.listen((msg) {
        final conv = msg.data['conversation_id'] as String?;
        if (conv != null) onOpenConversation(conv);
      });
      // The app was fully closed and was opened from the notification
      final initial = await fcm.getInitialMessage();
      final conv = initial?.data['conversation_id'] as String?;
      if (conv != null) onOpenConversation(conv);
      _ready = true;
    } catch (e) {
      debugPrint('Push disabled (Firebase not configured): $e');
    }
  }

  Future<void> _saveToken(String token) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    await _client.from('chat_profiles').update({'fcm_token': token}).eq('id', uid);
  }

  /// Tell the server which language to write this user's notifications in
  Future<void> saveLanguage(String code) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    try {
      await _client.from('chat_profiles').update({'language': code}).eq('id', uid);
    } catch (e) {
      // Offline => it is sent again the next time the app opens
      debugPrint('Language not saved on the server: $e');
    }
  }

  /// On sign-out: clear the token so notifications stop reaching this phone
  Future<void> clearToken() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null || !_ready) return;
    await _client.from('chat_profiles').update({'fcm_token': null}).eq('id', uid);
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }
}
