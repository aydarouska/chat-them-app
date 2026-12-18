import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../core/formatters.dart';
import '../../../data/models.dart';

/// تصغير عينات الصوت لعدد ثابت من الأعمدة (40) علشان الموجة تبان حلوة
/// بناخد أعلى قيمة في كل مجموعة (مش المتوسط) علشان الكلام يبان واضح
List<double> downsampleLevels(List<double> levels, int target) {
  if (levels.isEmpty) return List.filled(target, 0.2);
  if (levels.length <= target) return levels;
  final bucket = levels.length / target;
  return List.generate(target, (i) {
    final start = (i * bucket).floor();
    final end = min(levels.length, ((i + 1) * bucket).ceil());
    return levels.sublist(start, end).reduce(max);
  });
}

/// اختيارات زرار المرفقات
enum AttachAction { image, camera, file, geo, capsule, note }

/// =====================================================================
/// خانة الكتابة: نص + مرفقات + تسجيل فويس نوت
/// التسجيل: دوسة تبدأ، ودوسة تبعت، وزرار سلة للإلغاء
/// =====================================================================
class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.onSendText,
    required this.onChanged,
    required this.onAttach,
    required this.onVoice,
    this.replyTo,
    this.replyName,
    this.onCancelReply,
  });

  /// بترجع true لو الرسالة اتبعتت (نفضي الخانة)، و false لو المستخدم عايز يعدّل
  final Future<bool> Function(String text) onSendText;
  final void Function(String text) onChanged;
  final void Function(AttachAction action) onAttach;
  final Future<void> Function(File file, int durationMs, List<double> waveform) onVoice;
  final ChatMessage? replyTo;
  final String? replyName;
  final VoidCallback? onCancelReply;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final _text = TextEditingController();
  final _recorder = AudioRecorder();
  StreamSubscription<Amplitude>? _ampSub;
  Timer? _clock;

  bool _recording = false;
  DateTime? _recordStart;
  Duration _elapsed = Duration.zero;
  final List<double> _levels = [];
  bool _sending = false;

  bool get _hasText => _text.text.trim().isNotEmpty;

  @override
  void dispose() {
    _text.dispose();
    _ampSub?.cancel();
    _clock?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_hasText || _sending) return;
    final value = _text.text;
    setState(() => _sending = true);
    try {
      final sent = await widget.onSendText(value);
      // لو فحص النبرة رجّع إن المستخدم عايز يعدّل، النص يفضل في الخانة زي ما هو
      if (sent) {
        _text.clear();
        widget.onChanged('');
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  // ------------------------------- التسجيل -------------------------------

  Future<void> _startRecording() async {
    if (!await _recorder.hasPermission()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('محتاجين إذن المايك')));
      }
      return;
    }
    final dir = await getTemporaryDirectory();
    final path = p.join(dir.path, 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a');
    // AAC بمعدل 64kbps: جودة صوت ممتازة للكلام وحجم صغير (~ 480KB للدقيقة)
    await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, numChannels: 1), path: path);

    _levels.clear();
    _ampSub = _recorder.onAmplitudeChanged(const Duration(milliseconds: 100)).listen((a) {
      // الصوت بيوصل بالديسيبل (من -160 صمت تام لـ 0 أعلى صوت)
      // بنحوله لرقم من 0 لـ 1: أي حاجة أقل من -50 تعتبر صمت
      final normalized = ((a.current + 50) / 50).clamp(0.0, 1.0);
      setState(() => _levels.add(normalized));
    });
    _recordStart = DateTime.now();
    _clock = Timer.periodic(const Duration(milliseconds: 250), (_) {
      setState(() => _elapsed = DateTime.now().difference(_recordStart!));
    });
    setState(() => _recording = true);
  }

  Future<void> _stopRecording({required bool send}) async {
    _ampSub?.cancel();
    _clock?.cancel();
    final path = await _recorder.stop();
    final duration = _recordStart == null ? Duration.zero : DateTime.now().difference(_recordStart!);
    setState(() {
      _recording = false;
      _elapsed = Duration.zero;
    });
    if (!send || path == null) return;
    // تسجيل أقل من ثانية غالبًا دوسة بالغلط
    if (duration.inMilliseconds < 800) return;
    await widget.onVoice(File(path), duration.inMilliseconds, downsampleLevels(_levels, 40));
  }

  // ------------------------------- الواجهة -------------------------------

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (widget.replyTo != null)
          Container(
            margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
              border: BorderDirectional(start: BorderSide(color: scheme.primary, width: 3)),
            ),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('رد على ${widget.replyName ?? ''}',
                      style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600)),
                  Text(widget.replyTo!.preview(), maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
              IconButton(onPressed: widget.onCancelReply, icon: const Icon(Icons.close_rounded)),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (_recording) ...[
              IconButton(
                tooltip: 'إلغاء',
                onPressed: () => _stopRecording(send: false),
                icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
              ),
              Expanded(
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(children: [
                    const Icon(Icons.fiber_manual_record, color: Colors.redAccent, size: 14),
                    const SizedBox(width: 8),
                    Text(Fmt.duration(_elapsed)),
                    const SizedBox(width: 12),
                    // آخر 30 عينة كموجة لايف وإنت بتسجل
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          for (final l in _levels.skip(max(0, _levels.length - 30)))
                            Container(
                              width: 3,
                              height: 4 + l * 24, // أقل طول 4 بكسل وأقصى 28
                              margin: const EdgeInsets.symmetric(horizontal: 1),
                              decoration: BoxDecoration(color: scheme.error, borderRadius: BorderRadius.circular(2)),
                            ),
                        ],
                      ),
                    ),
                  ]),
                ),
              ),
            ] else ...[
              PopupMenuButton<AttachAction>(
                tooltip: 'مرفقات',
                icon: const Icon(Icons.add_circle_outline_rounded),
                onSelected: widget.onAttach,
                itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: AttachAction.image,
                      child: ListTile(leading: Icon(Icons.image_outlined), title: Text('صورة'))),
                  PopupMenuItem(
                      value: AttachAction.camera,
                      child: ListTile(leading: Icon(Icons.photo_camera_outlined), title: Text('كاميرا'))),
                  PopupMenuItem(
                      value: AttachAction.file,
                      child: ListTile(leading: Icon(Icons.attach_file_rounded), title: Text('ملف'))),
                  PopupMenuDivider(),
                  PopupMenuItem(
                      value: AttachAction.geo,
                      child: ListTile(leading: Text('📍', style: TextStyle(fontSize: 20)), title: Text('رسالة بمكان'))),
                  PopupMenuItem(
                      value: AttachAction.capsule,
                      child: ListTile(leading: Text('⏳', style: TextStyle(fontSize: 20)), title: Text('كبسولة زمنية'))),
                  PopupMenuItem(
                      value: AttachAction.note,
                      child: ListTile(leading: Text('✍️', style: TextStyle(fontSize: 20)), title: Text('ورقة مشتركة'))),
                ],
              ),
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 6,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (v) {
                    setState(() {});
                    widget.onChanged(v);
                  },
                  decoration: const InputDecoration(hintText: 'اكتب رسالة'),
                ),
              ),
            ],
            const SizedBox(width: 6),
            FloatingActionButton.small(
              heroTag: null,
              elevation: 0,
              onPressed: _sending
                  ? null
                  : _recording
                      ? () => _stopRecording(send: true)
                      : (_hasText ? _send : _startRecording),
              child: Icon(_recording || _hasText ? Icons.send_rounded : Icons.mic_rounded),
            ),
          ]),
        ),
      ]),
    );
  }
}
