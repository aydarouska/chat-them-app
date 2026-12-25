import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// =====================================================================
/// الإشعارات (FCM)
/// لو ملفات Firebase مش متضافة (google-services.json / GoogleService-Info.plist)
/// التطبيق بيكمل عادي من غير إشعارات — مش بيقع.
/// =====================================================================
class PushService {
  PushService(this._client);

  final SupabaseClient _client;
  bool _ready = false;

  /// [onOpenConversation] بتتنادى لما المستخدم يضغط على إشعار
  Future<void> init({required void Function(String conversationId) onOpenConversation}) async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      final fcm = FirebaseMessaging.instance;
      await fcm.requestPermission();
      final token = await fcm.getToken();
      if (token != null) await _saveToken(token);
      fcm.onTokenRefresh.listen(_saveToken);

      // ضغط على إشعار والتطبيق في الخلفية
      FirebaseMessaging.onMessageOpenedApp.listen((msg) {
        final conv = msg.data['conversation_id'] as String?;
        if (conv != null) onOpenConversation(conv);
      });
      // التطبيق كان مقفول خالص واتفتح من الإشعار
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

  /// عند تسجيل الخروج: نمسح التوكن علشان الإشعارات ماتوصلش للموبايل ده
  Future<void> clearToken() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null || !_ready) return;
    await _client.from('chat_profiles').update({'fcm_token': null}).eq('id', uid);
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }
}
