import 'dart:convert';
import 'dart:io';

import 'package:chat_them/core/demo_accounts.dart';
import 'package:chat_them/core/uuid_v7.dart';
import 'package:chat_them/crypto/e2ee.dart';
import 'package:chat_them/data/local_store.dart';
import 'package:chat_them/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('Adam and Sara can read every ready-made message on any device', () async {
    final sql = File('supabase/seed_demo_messages.sql').readAsStringSync();
    // One row: ('id', 'conversation', 'sender', 'text', 'ciphertext', '{keys}'::jsonb, ...
    final rows = RegExp(r"^  \('(de[^']+)', '([^']+)', '([^']+)', 'text', '([^']+)', '([^']+)'::jsonb", multiLine: true)
        .allMatches(sql)
        .toList();
    expect(rows.length, 19);
    for (final reader in [DemoAccounts.adam, DemoAccounts.sara]) {
      final priv = await DemoAccounts.privateKeyOf(reader);
      for (final r in rows) {
        expect(DemoAccounts.isReadyMessage(r[1]!), isTrue);
        expect(DemoAccounts.isReadyChat(r[2]!), isTrue);
        final key = await E2ee.unwrapMine(
          keys: jsonDecode(r[5]!) as Map<String, dynamic>,
          myUserId: reader.id,
          myPrivateKey: priv,
        );
        expect(key, isNotNull, reason: '${reader.email} cannot open ${r[1]}');
        expect((await E2ee.decryptJson(r[4]!, key!))['t'], isNotEmpty);
      }
    }
  });

  test('a real account is never treated as a demo account', () {
    expect(DemoAccounts.byId('a0000000-0000-4000-8000-000000000009'), isNull);
    expect(DemoAccounts.isReadyMessage(UuidV7.generate()), isFalse);
  });

  test('two accounts on one phone each keep their own copy of a message', () async {
    sqfliteFfiInit();
    final store = await LocalStore.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    final m = ChatMessage(
      id: 'm1',
      conversationId: 'c1',
      senderId: 'adam',
      kind: MessageKind.text,
      createdAt: DateTime.utc(2026),
      payload: {'t': 'hi'},
    );
    await store.upsertMessage('adam', m);
    await store.upsertMessage('sara', m);
    expect(await store.messages('adam', 'c1'), hasLength(1));
    expect(await store.messages('sara', 'c1'), hasLength(1));
    await store.db.close();
  });
}
