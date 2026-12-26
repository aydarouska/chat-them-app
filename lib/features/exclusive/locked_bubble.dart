import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/formatters.dart';
import '../../data/chat_service.dart';
import '../../data/models.dart';
import '../../l10n/app_strings.dart';
import '../chat/chat_controller.dart';

/// =====================================================================
/// Locked message bubble (📍 at a place / ⏳ time capsule)
/// The content is encrypted with a key kept on the server, which only releases it
/// once the condition is met (place or time) — so there is no way to cheat from the phone.
/// =====================================================================
class LockedBubble extends StatefulWidget {
  const LockedBubble({super.key, required this.message, required this.controller, required this.mine});
  final ChatMessage message;
  final ChatController controller;
  final bool mine;

  @override
  State<LockedBubble> createState() => _LockedBubbleState();
}

class _LockedBubbleState extends State<LockedBubble> {
  Timer? _ticker;
  bool _busy = false;

  ChatMessage get m => widget.message;
  bool get isGeo => m.kind == MessageKind.geoLocked;
  DateTime? get unlockAt => DateTime.tryParse(m.lockInfo?['unlock_at'] as String? ?? '');

  @override
  void initState() {
    super.initState();
    // The capsule countdown updates every second until it opens
    if (!isGeo && m.payload == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _unlock() async {
    final s = context.s;
    setState(() => _busy = true);
    try {
      if (isGeo) {
        final pos = await _currentPosition(s);
        await widget.controller.unlock(m, lat: pos.latitude, lng: pos.longitude);
      } else {
        await widget.controller.unlock(m);
      }
      _ticker?.cancel();
    } on UnlockException catch (e) {
      _snack(e.message(s));
    } catch (e) {
      _snack(e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Position> _currentPosition(AppStrings s) async {
    if (!await Geolocator.isLocationServiceEnabled()) throw s.turnOnGps;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      throw s.locationNeeded;
    }
    return Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
  }

  void _snack(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = m.lockInfo?['label'] as String?;
    final radius = m.lockInfo?['radius_m'];

    final header = Row(mainAxisSize: MainAxisSize.min, children: [
      Text(isGeo ? '📍' : '⏳', style: const TextStyle(fontSize: 18)),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          isGeo
              ? '${context.s.geoMessage}${label != null ? ': $label' : ''} (${context.s.metersShort(radius ?? '?')})'
              : '${context.s.timeCapsule} — ${unlockAt == null ? '' : Fmt.dayAndTime(unlockAt!, context.s)}',
          style: TextStyle(fontWeight: FontWeight.w700, color: scheme.primary),
        ),
      ),
    ]);

    // Opened (or I am the sender)
    if (m.payload != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        header,
        const SizedBox(height: 6),
        SelectableText(m.text ?? '', style: const TextStyle(fontSize: 15.5)),
        if (widget.mine)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(isGeo ? context.s.opensThereForThem : context.s.opensInTimeForThem,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
          ),
      ]);
    }

    // Still locked
    final remaining = unlockAt?.difference(DateTime.now().toUtc());
    final timeReached = !isGeo && remaining != null && remaining.isNegative;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      header,
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.surface.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.lock_rounded, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Text(
            isGeo
                ? context.s.opensWhenYouArrive
                : (timeReached
                    ? context.s.timeReached
                    : context.s.timeLeft(Fmt.countdown(remaining ?? Duration.zero, context.s))),
            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ]),
      ),
      if (isGeo || timeReached) ...[
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 38)),
          onPressed: _busy ? null : _unlock,
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(isGeo ? Icons.my_location_rounded : Icons.lock_open_rounded, size: 18),
          label: Text(isGeo ? context.s.iArrived : context.s.open),
        ),
      ],
    ]);
  }
}
