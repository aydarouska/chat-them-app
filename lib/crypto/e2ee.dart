import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// =====================================================================
/// التشفير طرف لطرف (End-to-End Encryption)
///
/// الفكرة ببساطة:
/// 1) كل جهاز عنده زوج مفاتيح X25519: مفتاح خاص (مابيخرجش من الموبايل)
///    ومفتاح عام (بيترفع على البروفايل).
/// 2) كل رسالة ليها "مفتاح محتوى" عشوائي 32 بايت (K)، والرسالة بتتشفر بيه بـ AES-256-GCM.
/// 3) مفتاح المحتوى K نفسه بيتشفر لكل عضو في المحادثة لوحده ("تغليف"):
///    سر مشترك = X25519(مفتاحي الخاص، مفتاحه العام) ثم HKDF => مفتاح تغليف.
/// 4) السيرفر بيشوف بس نص مشفر + مفاتيح مغلفة => مايقدرش يقرا أي حاجة.
///
/// ده نفس فكرة "Sender Keys / multi-recipient" اللي بيستخدمها Signal وواتساب
/// بشكل مبسط: الرسالة بتتشفر مرة واحدة مهما كان عدد أعضاء الجروب،
/// والمغلف بس اللي بيتكرر (32 بايت لكل عضو).
/// =====================================================================
class E2ee {
  E2ee._();

  static final X25519 _x25519 = X25519();
  static final AesGcm _aes = AesGcm.with256bits();
  // HKDF بيحوّل السر المشترك لمفتاح قوي بطول 32 بايت
  static final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  /// المفتاح المحجوز في خريطة keys اللي فيه المفتاح العام بتاع اللي بعت
  /// (علشان لو غيّر مفتاحه بعدين، الرسايل القديمة تفضل تتفك)
  static const senderKeyField = '_spk';

  // -------------------------------------------------------------------
  // المفاتيح
  // -------------------------------------------------------------------

  /// توليد زوج مفاتيح جديد — بيرجع (الخاص، العام) Base64
  static Future<({String privateKey, String publicKey})> generateIdentity() async {
    final kp = await _x25519.newKeyPair();
    final priv = await kp.extractPrivateKeyBytes();
    final pub = await kp.extractPublicKey();
    return (privateKey: base64Encode(priv), publicKey: base64Encode(pub.bytes));
  }

  /// استرجاع المفتاح العام من الخاص (للتأكد إن المرفوع على البروفايل مطابق)
  static Future<String> publicKeyOf(String privateKeyB64) async {
    final kp = await _x25519.newKeyPairFromSeed(base64Decode(privateKeyB64));
    final pub = await kp.extractPublicKey();
    return base64Encode(pub.bytes);
  }

  /// مفتاح محتوى عشوائي 32 بايت
  static Future<Uint8List> newContentKey() async {
    final k = await _aes.newSecretKey();
    return Uint8List.fromList(await k.extractBytes());
  }

  // -------------------------------------------------------------------
  // التشفير المتماثل (AES-256-GCM)
  // الناتج = nonce (12 بايت) + النص المشفر + mac (16 بايت)
  // الـ mac بيضمن إن محدش عدّل في الرسالة في السكة
  // -------------------------------------------------------------------

  static Future<Uint8List> encryptBytes(List<int> clear, List<int> key) async {
    final box = await _aes.encrypt(clear, secretKey: SecretKey(key), nonce: _aes.newNonce());
    return Uint8List.fromList(box.concatenation());
  }

  static Future<Uint8List> decryptBytes(List<int> data, List<int> key) async {
    final box = SecretBox.fromConcatenation(data, nonceLength: 12, macLength: 16);
    return Uint8List.fromList(await _aes.decrypt(box, secretKey: SecretKey(key)));
  }

  /// تشفير JSON => Base64
  static Future<String> encryptJson(Map<String, dynamic> payload, List<int> key) async =>
      base64Encode(await encryptBytes(utf8.encode(jsonEncode(payload)), key));

  /// فك Base64 => JSON
  static Future<Map<String, dynamic>> decryptJson(String ciphertextB64, List<int> key) async {
    final clear = await decryptBytes(base64Decode(ciphertextB64), key);
    return jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
  }

  // -------------------------------------------------------------------
  // السر المشترك بين اتنين (X25519 + HKDF)
  // -------------------------------------------------------------------

  /// [info] بيفصل الاستخدامات عن بعض: نفس السر المشترك بيطلع مفتاح مختلف
  /// لتغليف الرسايل عن مفتاح المسودة اللايف، فلو واحد اتكشف التاني يفضل آمن.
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
      nonce: utf8.encode('chat-them-v1'), // salt ثابت للتطبيق
      info: utf8.encode(info),
    );
    return Uint8List.fromList(await derived.extractBytes());
  }

  // -------------------------------------------------------------------
  // تغليف مفتاح المحتوى لكل الأعضاء
  // -------------------------------------------------------------------

  /// [recipients]: user_id => المفتاح العام بتاعه (لازم تشمل نفسي علشان أقرا رسايلي)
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

  /// فك المغلف بتاعي من خريطة keys — بيرجع null لو الرسالة مش متشفرة ليا
  /// (مثلًا اتبعتت قبل ما أدخل الجروب، أو لجهازي القديم)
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

  /// "بصمة الأمان": 60 رقم بيتكونوا من المفتاحين، الطرفين يقارنوها
  /// لو متطابقة => مفيش حد في النص (زي Safety Number في Signal)
  static Future<String> safetyNumber(String pubA, String pubB) async {
    // بنرتب المفتاحين علشان الرقم يطلع نفسه عند الطرفين
    final sorted = [pubA, pubB]..sort();
    final hash = await Sha256().hash(utf8.encode(sorted.join('|')));
    final digits = StringBuffer();
    for (var i = 0; i < 30; i++) {
      // كل بايتين => رقم من 00 لـ 99 (باقي القسمة على 100)
      final v = ((hash.bytes[i] << 8) | hash.bytes[i + 1]) % 100;
      digits.write(v.toString().padLeft(2, '0'));
      if (i % 5 == 4 && i != 29) digits.write(' ');
    }
    return digits.toString();
  }
}
