import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../crypto/e2ee.dart';
import 'models.dart';

/// =====================================================================
/// الميديا (صور / فويس / ملفات)
/// - قبل الرفع: الملف بيتشفر بمفتاح عشوائي خاص بيه (mk) — المفتاح ده
///   بيتحط جوه محتوى الرسالة المشفر، يعني اللي يقدر يقرا الرسالة بس يقدر يفتح الملف.
/// - بعد التحميل: بنفك الملف ونحفظه في كاش الموبايل علشان مايتحملش تاني.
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

  /// مسار الملف المفكوك في الكاش (الامتداد مهم علشان الصوت والصور يشتغلوا)
  Future<File> _cachedFile(String messageId, String ext) async =>
      File(p.join((await _cacheDir()).path, '$messageId.$ext'));

  /// تجهيز ملف للإرسال:
  /// 1) نحفظ نسخة مفكوكة في الكاش (علشان المرسل يشوفها فورًا)
  /// 2) نشفر ونحفظ النسخة المشفرة في فولدر الطابور لحد ما تترفع
  /// بيرجع مفتاح الملف (Base64) ومسار النسخة المشفرة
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

  /// رفع النسخة المشفرة (بيتنادى من الطابور) — upsert علشان لو اترفع نص مرة قبل كده
  Future<void> upload({required String encryptedPath, required String storagePath}) async {
    final file = File(encryptedPath);
    if (!await file.exists()) return; // اترفع ومسحناه قبل كده
    await _client.storage.from(bucket).uploadBinary(
          storagePath,
          await file.readAsBytes(),
          fileOptions: const FileOptions(contentType: 'application/octet-stream', upsert: true),
        );
    await file.delete();
  }

  /// الملف المفكوك لرسالة — من الكاش أو تحميل + فك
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
