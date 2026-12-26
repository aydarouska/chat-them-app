import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// =====================================================================
/// End-to-end encryption
///
/// The idea in short:
/// 1) Each device has an X25519 key pair: a private key (never leaves the phone)
///    and a public key (uploaded to the profile).
/// 2) Each message has a random 32-byte "content key" (K), and is encrypted with it using AES-256-GCM.
/// 3) The content key K is itself encrypted separately for each conversation member ("wrapping"):
///    shared secret = X25519(my private key, their public key), then HKDF => wrapping key.
/// 4) The server only sees ciphertext + wrapped keys => it cannot read anything.
///
/// This is the same "Sender Keys / multi-recipient" idea used by Signal and WhatsApp,
/// simplified: the message is encrypted once no matter how many members the group has,
/// and only the wrapped key is repeated (32 bytes per member).
/// =====================================================================
class E2ee {
  E2ee._();

  static final X25519 _x25519 = X25519();
  static final AesGcm _aes = AesGcm.with256bits();
  // HKDF turns the shared secret into a strong 32-byte key
  static final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  /// The reserved key in the keys map that holds the sender's public key
  /// (so old messages can still be decrypted if the sender changes their key later)
  static const senderKeyField = '_spk';

  // -------------------------------------------------------------------
  // Keys
  // -------------------------------------------------------------------

  /// Generate a new key pair — returns (private, public) in Base64
  static Future<({String privateKey, String publicKey})> generateIdentity() async {
    final kp = await _x25519.newKeyPair();
    final priv = await kp.extractPrivateKeyBytes();
    final pub = await kp.extractPublicKey();
    return (privateKey: base64Encode(priv), publicKey: base64Encode(pub.bytes));
  }

  /// Derive the public key from the private one (to check that the profile has the matching key)
  static Future<String> publicKeyOf(String privateKeyB64) async {
    final kp = await _x25519.newKeyPairFromSeed(base64Decode(privateKeyB64));
    final pub = await kp.extractPublicKey();
    return base64Encode(pub.bytes);
  }

  /// Random 32-byte content key
  static Future<Uint8List> newContentKey() async {
    final k = await _aes.newSecretKey();
    return Uint8List.fromList(await k.extractBytes());
  }

  // -------------------------------------------------------------------
  // Symmetric encryption (AES-256-GCM)
  // Output = nonce (12 bytes) + ciphertext + mac (16 bytes)
  // The mac guarantees that nobody altered the message on the way
  // -------------------------------------------------------------------

  static Future<Uint8List> encryptBytes(List<int> clear, List<int> key) async {
    final box = await _aes.encrypt(clear, secretKey: SecretKey(key), nonce: _aes.newNonce());
    return Uint8List.fromList(box.concatenation());
  }

  static Future<Uint8List> decryptBytes(List<int> data, List<int> key) async {
    final box = SecretBox.fromConcatenation(data, nonceLength: 12, macLength: 16);
    return Uint8List.fromList(await _aes.decrypt(box, secretKey: SecretKey(key)));
  }

  /// Encrypt JSON => Base64
  static Future<String> encryptJson(Map<String, dynamic> payload, List<int> key) async =>
      base64Encode(await encryptBytes(utf8.encode(jsonEncode(payload)), key));

  /// Decrypt Base64 => JSON
  static Future<Map<String, dynamic>> decryptJson(String ciphertextB64, List<int> key) async {
    final clear = await decryptBytes(base64Decode(ciphertextB64), key);
    return jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
  }

  // -------------------------------------------------------------------
  // The shared secret between two people (X25519 + HKDF)
  // -------------------------------------------------------------------

  /// [info] keeps the uses separate: the same shared secret yields one key
  /// for wrapping messages and another for the live draft, so if one leaks the other stays safe.
  static Future<Uint8List> deriveSharedKey({
    required String myPrivateKey,
    required String theirPublicKey,
    required String info,
  }) async {
    final kp = await _x25519.newKeyPairFromSeed(base64Decode(myPrivateKey));
    final shared = await _x25519.sharedSecretKey(
      keyPair: kp,
      remotePublicKey: SimplePublicKey(base64Decode(theirPublicKey), type: KeyPairType.x25519),
    );
    final derived = await _hkdf.deriveKey(
      secretKey: shared,
      nonce: utf8.encode('chat-them-v1'), // Fixed salt for the app
      info: utf8.encode(info),
    );
    return Uint8List.fromList(await derived.extractBytes());
  }

  // -------------------------------------------------------------------
  // Wrap the content key for every member
  // -------------------------------------------------------------------

  /// [recipients]: user_id => their public key (must include myself so I can read my own messages)
  static Future<Map<String, String>> wrapForRecipients({
    required List<int> contentKey,
    required String myPrivateKey,
    required Map<String, String> recipients,
  }) async {
    final out = <String, String>{senderKeyField: await publicKeyOf(myPrivateKey)};
    for (final entry in recipients.entries) {
      final wrapKey = await deriveSharedKey(
        myPrivateKey: myPrivateKey,
        theirPublicKey: entry.value,
        info: 'wrap',
      );
      out[entry.key] = base64Encode(await encryptBytes(contentKey, wrapKey));
    }
    return out;
  }

  /// Unwrap my copy from the keys map — returns null if the message was not encrypted for me
  /// (e.g. it was sent before I joined the group, or to my old device)
  static Future<Uint8List?> unwrapMine({
    required Map<String, dynamic> keys,
    required String myUserId,
    required String myPrivateKey,
  }) async {
    final wrapped = keys[myUserId] as String?;
    final senderPub = keys[senderKeyField] as String?;
    if (wrapped == null || senderPub == null) return null;
    try {
      final wrapKey = await deriveSharedKey(
        myPrivateKey: myPrivateKey,
        theirPublicKey: senderPub,
        info: 'wrap',
      );
      return await decryptBytes(base64Decode(wrapped), wrapKey);
    } catch (_) {
      return null;
    }
  }

  /// "Safety number": 60 digits derived from both keys, for the two sides to compare
  /// If they match => nobody is in the middle (like Signal's Safety Number)
  static Future<String> safetyNumber(String pubA, String pubB) async {
    // Sort the two keys so both sides get the same number
    final sorted = [pubA, pubB]..sort();
    final hash = await Sha256().hash(utf8.encode(sorted.join('|')));
    final digits = StringBuffer();
    for (var i = 0; i < 30; i++) {
      // Every two bytes => a number from 00 to 99 (remainder of dividing by 100)
      final v = ((hash.bytes[i] << 8) | hash.bytes[i + 1]) % 100;
      digits.write(v.toString().padLeft(2, '0'));
      if (i % 5 == 4 && i != 29) digits.write(' ');
    }
    return digits.toString();
  }
}
