import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/formatters.dart';
import '../../../core/providers.dart';
import '../../../data/models.dart';

/// Voice note player: waveform + play/pause + speed 1x / 1.5x / 2x
class VoicePlayer extends ConsumerStatefulWidget {
  const VoicePlayer({super.key, required this.message, required this.mine});
  final ChatMessage message;
  final bool mine;

  @override
  ConsumerState<VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends ConsumerState<VoicePlayer> {
  final _player = AudioPlayer();
  final List<StreamSubscription<dynamic>> _subs = [];
  bool _loading = false;
  bool _ready = false;
  bool _playing = false;
  Duration _position = Duration.zero;
  double _speed = 1;

  Duration get _total => Duration(milliseconds: (widget.message.mediaMeta['duration_ms'] as num?)?.toInt() ?? 0);

  List<double> get _wave =>
      ((widget.message.mediaMeta['waveform'] as List?) ?? const []).map((e) => (e as num).toDouble()).toList();

  @override
  void initState() {
    super.initState();
    _subs.add(_player.positionStream.listen((p) => setState(() => _position = p)));
    _subs.add(_player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) {
        _player.pause();
        _player.seek(Duration.zero);
      }
      setState(() => _playing = s.playing && s.processingState != ProcessingState.completed);
    }));
  }

  Future<void> _toggle() async {
    if (_playing) return _player.pause();
    if (!_ready) {
      setState(() => _loading = true);
      try {
        // Download and decrypt the file (or take it from the cache) before the first play
        final file = await ref.read(mediaServiceProvider).fileFor(widget.message);
        if (file == null) return;
        await _player.setFilePath(file.path);
        _ready = true;
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }
    unawaited(_player.play());
  }

  void _cycleSpeed() {
    // 1 => 1.5 => 2 => 1
    setState(() => _speed = _speed == 1 ? 1.5 : (_speed == 1.5 ? 2 : 1));
    _player.setSpeed(_speed);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Playback progress from 0 to 1, used to color the part of the waveform already heard
    final progress =
        _total.inMilliseconds == 0 ? 0.0 : (_position.inMilliseconds / _total.inMilliseconds).clamp(0.0, 1.0);

    return SizedBox(
      width: 240,
      child: Row(children: [
        IconButton(
          onPressed: _loading ? null : _toggle,
          icon: _loading
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 30),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 28,
              child: CustomPaint(
                size: const Size(double.infinity, 28),
                painter: WaveformPainter(
                  samples: _wave,
                  progress: progress,
                  played: scheme.primary,
                  rest: scheme.onSurfaceVariant.withValues(alpha: 0.35),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(Fmt.duration(_playing || _position > Duration.zero ? _position : _total),
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
          ]),
        ),
        TextButton(
          onPressed: _cycleSpeed,
          style: TextButton.styleFrom(minimumSize: const Size(40, 32), padding: EdgeInsets.zero),
          child: Text('${_speed == 1.5 ? '1.5' : _speed.toInt()}x'),
        ),
      ]),
    );
  }
}

/// Draws the waveform: one bar per sample, as tall as the sound is loud
class WaveformPainter extends CustomPainter {
  WaveformPainter({required this.samples, required this.progress, required this.played, required this.rest});

  final List<double> samples;
  final double progress;
  final Color played;
  final Color rest;

  @override
  void paint(Canvas canvas, Size size) {
    final bars = samples.isEmpty ? List.filled(32, 0.3) : samples;
    // Bar slot width = the space ÷ number of bars; the bar takes 60% of it and the rest is a gap
    final step = size.width / bars.length;
    final barWidth = step * 0.6;
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < bars.length; i++) {
      // Minimum height 15% so silence shows as a dot instead of disappearing
      final h = (bars[i].clamp(0.15, 1.0)) * size.height;
      final x = i * step + step / 2;
      paint
        ..color = (i / bars.length) <= progress ? played : rest
        ..strokeWidth = barWidth;
      // The line is drawn from the vertical middle, the same distance up and down
      canvas.drawLine(Offset(x, (size.height - h) / 2), Offset(x, (size.height + h) / 2), paint);
    }
  }

  @override
  bool shouldRepaint(WaveformPainter old) => old.progress != progress || old.samples != samples;
}
