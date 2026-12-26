import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../crypto/e2ee.dart';
import 'models.dart';

/// =====================================================================
/// Media (images / voice / files)
/// - Before upload: the file is encrypted with its own random key (mk) — that key
///   goes inside the encrypted message content, so only someone who can read the message can open the file.
/// - After download: the file is decrypted and kept in the phone's cache so it isn't downloaded again.
/// =====================================================================
class MediaService {
  MediaService(this._client);

  final SupabaseClient _client;
  static const bucket = 'chat-media';

  Directory? _cache;
  Directory? _outbox;

  Future<Directory> _cacheDir() async {
    if (_cache != null) return _cache!;
    final base = await getApplicationSupportDirectory();
    return _cache = await Directory(p.join(base.path, 'media_cache')).create(recursive: true);
  }

  Future<Directory> _outboxDir() async {
    if (_outbox != null) return _outbox!;
    final base = await getApplicationSupportDirectory();
    return _outbox = await Directory(p.join(base.path, 'outbox_media')).create(recursive: true);
  }

  /// Path of the decrypted file in the cache (the extension matters for audio and images to work)
  Future<File> _cachedFile(String messageId, String ext) async =>
      File(p.join((await _cacheDir()).path, '$messageId.$ext'));

  /// Prepare a file for sending:
  /// 1) Save a decrypted copy in the cache (so the sender sees it right away)
  /// 2) Encrypt it and keep the encrypted copy in the outbox folder until it is uploaded
  /// Returns the file key (Base64) and the path of the encrypted copy
  Future<({String mediaKey, String encryptedPath})> prepare({
    required String messageId,
    required Uint8List clearBytes,
    required String ext,
  }) async {
    final cached = await _cachedFile(messageId, ext);
    await cached.writeAsBytes(clearBytes, flush: true);

    final mk = await E2ee.newContentKey();
    final enc = await E2ee.encryptBytes(clearBytes, mk);
    final encFile = File(p.join((await _outboxDir()).path, messageId));
    await encFile.writeAsBytes(enc, flush: true);
    return (mediaKey: base64Encode(mk), encryptedPath: encFile.path);
  }

  /// Upload the encrypted copy (called from the outbox) — upsert in case it was partly uploaded before
  Future<void> upload({required String encryptedPath, required String storagePath}) async {
    final file = File(encryptedPath);
    if (!await file.exists()) return; // Already uploaded and deleted
    await _client.storage.from(bucket).uploadBinary(
          storagePath,
          await file.readAsBytes(),
          fileOptions: const FileOptions(contentType: 'application/octet-stream', upsert: true),
        );
    await file.delete();
  }

  /// The decrypted file of a message — from the cache, or download + decrypt
  Future<File?> fileFor(ChatMessage m) async {
    final ext = extensionFor(m);
    final cached = await _cachedFile(m.id, ext);
    if (await cached.exists()) return cached;

    final mk = m.payload?['mk'] as String?;
    if (mk == null || m.mediaPath == null) return null;

    final enc = await _client.storage.from(bucket).download(m.mediaPath!);
    final clear = await E2ee.decryptBytes(enc, base64Decode(mk));
    await cached.writeAsBytes(clear, flush: true);
    return cached;
  }

  /// Remove all decrypted media from the device (when the account is deleted)
  Future<void> clear() async {
    if (kIsWeb) return; // The web version keeps no files
    for (final dir in [await _cacheDir(), await _outboxDir()]) {
      if (await dir.exists()) await dir.delete(recursive: true);
    }
    _cache = null;
    _outbox = null;
  }

  static String extensionFor(ChatMessage m) {
    switch (m.kind) {
      case MessageKind.image:
        return 'jpg';
      case MessageKind.voice:
        return 'm4a';
      default:
        final name = m.payload?['name'] as String? ?? 'file.bin';
        final ext = p.extension(name).replaceFirst('.', '');
        return ext.isEmpty ? 'bin' : ext;
    }
  }
}
