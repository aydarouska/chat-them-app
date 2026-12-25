import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'e2ee.dart';

/// حفظ المفتاح الخاص في المخزن الآمن للموبايل
/// (Keychain في iOS و Keystore في أندرويد) — مش في SharedPreferences العادية.
class KeyStore {
  KeyStore(this._client);

  final SupabaseClient _client;
  static const _storage = FlutterSecureStorage();

  String? _privateKey;

  /// المفتاح الخاص الحالي (لازم ensureIdentity تتنادى الأول)
  String get privateKey {
    final k = _privateKey;
    if (k == null) throw StateError('identity not loaded');
    return k;
  }

  bool get isReady => _privateKey != null;

  String _slot(String userId) => 'chat_them_identity_$userId';

  /// بتتنادى بعد تسجيل الدخول:
  /// - لو الجهاز عنده مفتاح => نتأكد إن المفتاح العام على البروفايل هو نفسه
  /// - لو مفيش => نولد واحد جديد ونرفع المفتاح العام
  Future<void> ensureIdentity() async {
    final userId = _client.auth.currentUser!.id;
    var priv = await _storage.read(key: _slot(userId));

    if (priv == null) {
      final id = await E2ee.generateIdentity();
      priv = id.privateKey;
      await _storage.write(key: _slot(userId), value: priv);
    }
    _privateKey = priv;

    final myPub = await E2ee.publicKeyOf(priv);
    var row = await _client.from('chat_profiles').select('public_key').eq('id', userId).maybeSingle();
    if (row == null) {
      // الحساب ده معمول من تطبيق تاني على نفس مشروع Supabase (الحجز) ومالوش بروفايل شات => نعمله واحد
      await _client.rpc('chat_ensure_profile');
      row = await _client.from('chat_profiles').select('public_key').eq('id', userId).single();
    }
    if (row['public_key'] != myPub) {
      // جهاز جديد أو أول مرة => نرفع المفتاح العام
      // ملحوظة: الرسايل القديمة اللي اتشفرت لجهاز تاني مش هتتفك هنا (زي Signal)
      await _client.from('chat_profiles').update({'public_key': myPub}).eq('id', userId);
    }
  }

  void clear() => _privateKey = null;
}
