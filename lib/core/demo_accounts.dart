import 'dart:convert';

import 'package:cryptography/cryptography.dart';

/// =====================================================================
/// Demo accounts for the portfolio (created by supabase/seed_demo.sql).
///
/// They are public on purpose: anyone can sign in to them, from any phone or browser.
/// A normal account creates its private key on the device, so a second device cannot read old messages.
/// For the demo that would leave the ready-made chats unreadable, so these accounts — and only these —
/// get the same key on every device. Real accounts never use this file's key.
/// =====================================================================
class DemoAccount {
  const DemoAccount(this.id, this.email);
  final String id;
  final String email;
}

class DemoAccounts {
  DemoAccounts._();

  static const password = 'Demo@12345';

  static const adam = DemoAccount('a0000000-0000-4000-8000-000000000001', 'adam@demo.app');
  static const sara = DemoAccount('a0000000-0000-4000-8000-000000000002', 'sara@demo.app');
  static const lucia = DemoAccount('a0000000-0000-4000-8000-000000000003', 'lucia@demo.app');
  static const omar = DemoAccount('a0000000-0000-4000-8000-000000000004', 'omar@demo.app');
  static const all = [adam, sara, lucia, omar];

  // The ready-made chats every visitor finds
  static const englishChat = '49f72d64-4674-4865-ae55-6f2ce17131af';
  static const spanishChat = 'a0000000-0000-4000-8000-0000000000e5';
  static const arabicChat = 'dffd756b-7585-44f4-ba51-a9ab31cc9150';
  static const readyMessagePrefix = 'de000000-';

  static DemoAccount? byId(String userId) {
    for (final a in all) {
      if (a.id == userId) return a;
    }
    return null;
  }

  static bool isDemo(String userId) => byId(userId) != null;

  /// Ready-made chats and messages cannot be left or deleted (the database refuses it too),
  /// so the next visitor finds them as they were
  static bool isReadyChat(String conversationId) =>
      const {englishChat, spanishChat, arabicChat}.contains(conversationId);

  static bool isReadyMessage(String messageId) => messageId.startsWith(readyMessagePrefix);

  /// The account's fixed private key: SHA-256 of its public sign-in details (32 bytes, the X25519 key size)
  static Future<String> privateKeyOf(DemoAccount a) async {
    final hash = await Sha256().hash(utf8.encode('chat-them-demo:${a.id}:$password'));
    return base64Encode(hash.bytes);
  }
}
