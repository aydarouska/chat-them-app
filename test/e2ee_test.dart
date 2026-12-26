import 'dart:convert';

import 'package:chat_them/crypto/e2ee.dart';
import 'package:flutter_test/flutter_test.dart';

/// End-to-end encryption tests
void main() {
  group('E2EE', () {
    test('تشفير وفك JSON بنفس المفتاح يرجع نفس المحتوى', () async {
      final key = await E2ee.newContentKey();
      final c = await E2ee.encryptJson({'t': 'أهلًا يا معلم 👋'}, key);
      expect(await E2ee.decryptJson(c, key), {'t': 'أهلًا يا معلم 👋'});
    });

    test('نفس الرسالة بتتشفر بشكل مختلف كل مرة (nonce عشوائي)', () async {
      final key = await E2ee.newContentKey();
      final a = await E2ee.encryptJson({'t': 'x'}, key);
      final b = await E2ee.encryptJson({'t': 'x'}, key);
      expect(a, isNot(b));
    });

    test('أي تعديل في النص المشفر بيتكشف (الـ MAC)', () async {
      final key = await E2ee.newContentKey();
      final bytes = base64Decode(await E2ee.encryptJson({'t': 'secret'}, key));
      bytes[15] ^= 0x01; // Flip one bit in the ciphertext
      expect(() => E2ee.decryptJson(base64Encode(bytes), key), throwsA(anything));
    });

    test('مفتاح الرسالة بيتغلف لكل عضو وكل واحد يقدر يفكه — واللي بره مايقدرش', () async {
      final alice = await E2ee.generateIdentity();
      final bob = await E2ee.generateIdentity();
      final carol = await E2ee.generateIdentity();
      final eve = await E2ee.generateIdentity(); // not a member

      final contentKey = await E2ee.newContentKey();
      final keys = await E2ee.wrapForRecipients(
        contentKey: contentKey,
        myPrivateKey: alice.privateKey,
        recipients: {'alice': alice.publicKey, 'bob': bob.publicKey, 'carol': carol.publicKey},
      );

      // The sender's public key is stored with the wrapped keys
      expect(keys[E2ee.senderKeyField], alice.publicKey);

      for (final (id, priv) in [('alice', alice.privateKey), ('bob', bob.privateKey), ('carol', carol.privateKey)]) {
        final k = await E2ee.unwrapMine(keys: keys, myUserId: id, myPrivateKey: priv);
        expect(k, contentKey, reason: '$id لازم يقدر يفك');
      }

      // eve has no wrapped key
      expect(await E2ee.unwrapMine(keys: keys, myUserId: 'eve', myPrivateKey: eve.privateKey), isNull);
      // Even if she steals bob's wrapped key, she can't unwrap it with her own key
      expect(await E2ee.unwrapMine(keys: {...keys, 'eve': keys['bob']}, myUserId: 'eve', myPrivateKey: eve.privateKey),
          isNull);
    });

    test('السر المشترك متماثل عند الطرفين ومختلف حسب الاستخدام', () async {
      final a = await E2ee.generateIdentity();
      final b = await E2ee.generateIdentity();
      final ab = await E2ee.deriveSharedKey(myPrivateKey: a.privateKey, theirPublicKey: b.publicKey, info: 'live');
      final ba = await E2ee.deriveSharedKey(myPrivateKey: b.privateKey, theirPublicKey: a.publicKey, info: 'live');
      final wrap = await E2ee.deriveSharedKey(myPrivateKey: a.privateKey, theirPublicKey: b.publicKey, info: 'wrap');
      expect(ab, ba);
      expect(ab, isNot(wrap));
    });

    test('المفتاح العام بيتحسب صح من الخاص', () async {
      final id = await E2ee.generateIdentity();
      expect(await E2ee.publicKeyOf(id.privateKey), id.publicKey);
    });

    test('بصمة الأمان واحدة عند الطرفين و60 رقم', () async {
      final a = await E2ee.generateIdentity();
      final b = await E2ee.generateIdentity();
      final x = await E2ee.safetyNumber(a.publicKey, b.publicKey);
      final y = await E2ee.safetyNumber(b.publicKey, a.publicKey);
      expect(x, y);
      expect(x.replaceAll(' ', ''), matches(RegExp(r'^\d{60}$')));
    });
  });
}
