import 'package:chat_them/data/local_store.dart';
import 'package:chat_them/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Cache and outbox test on a real in-memory SQLite
void main() {
  sqfliteFfiInit();

  late LocalStore store;
  setUp(() async {
    store = await LocalStore.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);
  });
  tearDown(() => store.db.close());

  ChatMessage msg(String id, int minute, {String conv = 'c1'}) => ChatMessage(
        id: id,
        conversationId: conv,
        senderId: 'u1',
        kind: MessageKind.text,
        createdAt: DateTime.utc(2026, 12, 6, 10, minute),
        payload: {'t': 'msg $id'},
      );

  test('the cache returns messages in order with their decrypted content', () async {
    await store.upsertMessage('me', msg('b', 2));
    await store.upsertMessage('me', msg('a', 1));
    await store.upsertMessage('me', msg('x', 3, conv: 'c2'));
    final list = await store.messages('me', 'c1');
    expect(list.map((m) => m.id), ['a', 'b']);
    expect(list.first.text, 'msg a');
    expect(await store.newestTimestamp('me', 'c1'), DateTime.utc(2026, 12, 6, 10, 2));
  });

  test('loading older messages (before) and the limit', () async {
    for (var i = 0; i < 10; i++) {
      await store.upsertMessage('me', msg('m$i', i));
    }
    final older = await store.messages('me', 'c1', before: DateTime.utc(2026, 12, 6, 10, 5), limit: 3);
    expect(older.map((m) => m.id), ['m2', 'm3', 'm4']);
  });

  test('outbox: add, order, attempts and remove', () async {
    await store.enqueue('me', msg('q2', 2));
    await store.enqueue('me', msg('q1', 1));
    var pending = await store.pending('me');
    expect(pending.map((p) => p.id), ['q1', 'q2']);

    await store.markAttempt('q1');
    pending = await store.pending('me');
    expect(pending.first.attempts, 1);

    await store.dequeue('q1');
    expect((await store.pending('me')).map((p) => p.id), ['q2']);
    // Another user's outbox is separate
    expect(await store.pending('someone-else'), isEmpty);
  });
}
