import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/demo_accounts.dart';
import 'e2ee.dart';

/// Stores the private key in the phone's secure storage
/// (Keychain on iOS and Keystore on Android) — not in plain SharedPreferences.
class KeyStore {
  KeyStore(this._client);

  final SupabaseClient _client;
  static const _storage = FlutterSecureStorage();

  String? _privateKey;

  /// The current private key (ensureIdentity must be called first)
  String get privateKey {
    final k = _privateKey;
    if (k == null) throw StateError('identity not loaded');
    return k;
  }

  bool get isReady => _privateKey != null;

  String _slot(String userId) => 'chat_them_identity_$userId';

  /// Called after sign-in:
  /// - If the device has a key => make sure the public key on the profile matches it
  /// - If not => generate a new one and upload the public key
  Future<void> ensureIdentity() async {
    final userId = _client.auth.currentUser!.id;
    // The public demo accounts have one fixed key, so the ready-made chats open on any device
    final demo = DemoAccounts.byId(userId);
    var priv = demo != null ? await DemoAccounts.privateKeyOf(demo) : await _storage.read(key: _slot(userId));

    if (priv == null) {
      final id = await E2ee.generateIdentity();
      priv = id.privateKey;
      await _storage.write(key: _slot(userId), value: priv);
    }
    _privateKey = priv;

    final myPub = await E2ee.publicKeyOf(priv);
    var row = await _client.from('chat_profiles').select('public_key').eq('id', userId).maybeSingle();
    if (row == null) {
      // This account was created by another app on the same Supabase project (booking) and has no chat profile => create one
      await _client.rpc('chat_ensure_profile');
      row = await _client.from('chat_profiles').select('public_key').eq('id', userId).single();
    }
    if (row['public_key'] != myPub) {
      // New device or first time => upload the public key
      // Note: old messages encrypted for another device cannot be decrypted here (like Signal)
      await _client.from('chat_profiles').update({'public_key': myPub}).eq('id', userId);
    }
  }

  /// Remove the key from the device for good (when the account is deleted)
  Future<void> forget(String userId) async {
    await _storage.delete(key: _slot(userId));
    clear();
  }

  void clear() => _privateKey = null;
}
