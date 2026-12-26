import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../core/formatters.dart';
import '../../../data/models.dart';
import '../../../l10n/app_strings.dart';

/// Reduce the audio samples to a fixed number of bars (40) so the waveform looks good
/// Take the highest value in each group (not the average) so speech stands out clearly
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

/// Attachment button options
enum AttachAction { image, camera, file, geo, capsule, note }

/// =====================================================================
/// Compose bar: text + attachments + voice note recording
/// Recording: tap to start, tap to send, and a trash button to cancel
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

  /// Returns true if the message was sent (clear the field), false if the user wants to edit it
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
      // If the tone check says the user wants to edit, the text stays in the field as it is
      if (sent) {
        _text.clear();
        widget.onChanged('');
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  // ------------------------------- Recording -------------------------------

  Future<void> _startRecording() async {
    if (!await _recorder.hasPermission()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.s.microphoneNeeded)));
      }
      return;
    }
    final dir = await getTemporaryDirectory();
    final path = p.join(dir.path, 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a');
    // AAC at 64kbps: excellent quality for speech and a small size (~ 480KB per minute)
    await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, numChannels: 1), path: path);

    _levels.clear();
    _ampSub = _recorder.onAmplitudeChanged(const Duration(milliseconds: 100)).listen((a) {
      // The level comes in decibels (from -160 for total silence to 0 for the loudest)
      // Convert it to a number from 0 to 1: anything below -50 counts as silence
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
    // A recording under one second is usually an accidental tap
    if (duration.inMilliseconds < 800) return;
    await widget.onVoice(File(path), duration.inMilliseconds, downsampleLevels(_levels, 40));
  }

  // ------------------------------- UI -------------------------------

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
                  Text(context.s.replyTo(widget.replyName ?? ''),
                      style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600)),
                  Text(widget.replyTo!.preview(context.s), maxLines: 1, overflow: TextOverflow.ellipsis),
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
                tooltip: context.s.cancel,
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
                    // The last 30 samples as a live waveform while recording
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          for (final l in _levels.skip(max(0, _levels.length - 30)))
                            Container(
                              width: 3,
                              height: 4 + l * 24, // Minimum height 4 pixels, maximum 28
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
                tooltip: context.s.attachments,
                icon: const Icon(Icons.add_circle_outline_rounded),
                onSelected: widget.onAttach,
                itemBuilder: (_) => [
                  PopupMenuItem(
                      value: AttachAction.image,
                      child: ListTile(leading: const Icon(Icons.image_outlined), title: Text(context.s.photo))),
                  PopupMenuItem(
                      value: AttachAction.camera,
                      child: ListTile(leading: const Icon(Icons.photo_camera_outlined), title: Text(context.s.camera))),
                  PopupMenuItem(
                      value: AttachAction.file,
                      child: ListTile(leading: const Icon(Icons.attach_file_rounded), title: Text(context.s.file))),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                      value: AttachAction.geo,
                      child: ListTile(
                          leading: const Text('📍', style: TextStyle(fontSize: 20)),
                          title: Text(context.s.geoMessage))),
                  PopupMenuItem(
                      value: AttachAction.capsule,
                      child: ListTile(
                          leading: const Text('⏳', style: TextStyle(fontSize: 20)),
                          title: Text(context.s.timeCapsule))),
                  PopupMenuItem(
                      value: AttachAction.note,
                      child: ListTile(
                          leading: const Text('✍️', style: TextStyle(fontSize: 20)),
                          title: Text(context.s.sharedNote))),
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
                  decoration: InputDecoration(hintText: context.s.writeMessage),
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
