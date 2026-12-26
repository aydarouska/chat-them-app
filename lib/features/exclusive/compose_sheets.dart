import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/formatters.dart';
import '../../l10n/app_strings.dart';

/// =====================================================================
/// Small screens (bottom sheets) for creating the exclusive messages
/// =====================================================================

/// Result of the "message at a place" sheet
class GeoLockDraft {
  GeoLockDraft(this.text, this.lat, this.lng, this.radius, this.label);
  final String text;
  final double lat;
  final double lng;
  final int radius;
  final String label;
}

/// Extract coordinates from a Google Maps link or from "lat, lng"
/// Supported examples:
///   30.0444, 31.2357
///   https://maps.google.com/?q=30.0444,31.2357
///   https://www.google.com/maps/place/.../@30.0444,31.2357,17z
(double, double)? parseLatLng(String input) {
  // The expression: a decimal number (possibly negative), a comma, then another decimal number — we take the first match
  final match = RegExp(r'(-?\d{1,3}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)').firstMatch(input);
  if (match == null) return null;
  final lat = double.parse(match.group(1)!);
  final lng = double.parse(match.group(2)!);
  // Latitude from -90 to 90 and longitude from -180 to 180
  if (lat.abs() > 90 || lng.abs() > 180) return null;
  return (lat, lng);
}

Future<GeoLockDraft?> showGeoLockSheet(BuildContext context) {
  return showModalBottomSheet<GeoLockDraft>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _GeoLockSheet(),
  );
}

class _GeoLockSheet extends StatefulWidget {
  const _GeoLockSheet();

  @override
  State<_GeoLockSheet> createState() => _GeoLockSheetState();
}

class _GeoLockSheetState extends State<_GeoLockSheet> {
  final _text = TextEditingController();
  final _label = TextEditingController();
  final _place = TextEditingController();
  double _radius = 150;
  (double, double)? _point;
  bool _locating = false;

  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      final pos = await Geolocator.getCurrentPosition();
      setState(() {
        _point = (pos.latitude, pos.longitude);
        _place.text = '${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)}';
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.s.cannotGetLocation(e))));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ok = _point != null && _text.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('📍 ${context.s.geoMessage}', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(context.s.geoExplain),
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          maxLines: 3,
          minLines: 2,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(hintText: context.s.message),
        ),
        const SizedBox(height: 10),
        TextField(controller: _label, decoration: InputDecoration(hintText: context.s.placeName)),
        const SizedBox(height: 10),
        TextField(
          controller: _place,
          onChanged: (v) => setState(() => _point = parseLatLng(v)),
          decoration: InputDecoration(
            hintText: context.s.pasteLocation,
            suffixIcon: IconButton(
              tooltip: context.s.myLocation,
              onPressed: _locating ? null : _useMyLocation,
              icon: _locating
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.my_location_rounded),
            ),
          ),
        ),
        if (_place.text.isNotEmpty && _point == null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(context.s.noCoordinates, style: const TextStyle(color: Colors.redAccent)),
          ),
        const SizedBox(height: 12),
        Text(context.s.allowedDistance(_radius.round())),
        Slider(
          value: _radius,
          min: 50,
          max: 1000,
          divisions: 19, // One step every 50 meters: (1000 - 50) / 50 = 19
          label: context.s.metersShort(_radius.round()),
          onChanged: (v) => setState(() => _radius = v),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: ok
              ? () => Navigator.pop(
                    context,
                    GeoLockDraft(_text.text.trim(), _point!.$1, _point!.$2, _radius.round(), _label.text.trim()),
                  )
              : null,
          icon: const Icon(Icons.lock_rounded),
          label: Text(context.s.sendLocked),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------

class CapsuleDraft {
  CapsuleDraft(this.text, this.unlockAt);
  final String text;
  final DateTime unlockAt;
}

Future<CapsuleDraft?> showTimeCapsuleSheet(BuildContext context) {
  return showModalBottomSheet<CapsuleDraft>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _CapsuleSheet(),
  );
}

class _CapsuleSheet extends StatefulWidget {
  const _CapsuleSheet();

  @override
  State<_CapsuleSheet> createState() => _CapsuleSheetState();
}

class _CapsuleSheetState extends State<_CapsuleSheet> {
  final _text = TextEditingController();
  // Default: tomorrow at the same time
  DateTime _at = DateTime.now().add(const Duration(days: 1));

  Future<void> _pick() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365 * 10)), // Up to 10 years ahead
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t == null) return;
    setState(() => _at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final valid = _at.isAfter(DateTime.now()) && _text.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('⏳ ${context.s.timeCapsule}', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(context.s.capsuleExplain),
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          maxLines: 4,
          minLines: 2,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(hintText: context.s.messageToFuture),
        ),
        const SizedBox(height: 12),
        // Quick choices
        Wrap(spacing: 8, children: [
          for (final (label, dur) in [
            (context.s.inOneHour, const Duration(hours: 1)),
            (context.s.tomorrow, const Duration(days: 1)),
            (context.s.inOneWeek, const Duration(days: 7)),
            (context.s.inOneYear, const Duration(days: 365)),
          ])
            ActionChip(label: Text(label), onPressed: () => setState(() => _at = DateTime.now().add(dur))),
        ]),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_rounded),
          title: Text(Fmt.dayAndTime(_at, context.s)),
          trailing: TextButton(onPressed: _pick, child: Text(context.s.change)),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: valid ? () => Navigator.pop(context, CapsuleDraft(_text.text.trim(), _at)) : null,
          icon: const Icon(Icons.hourglass_top_rounded),
          label: Text(context.s.lockAndSend),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------

Future<String?> showNewNoteDialog(BuildContext context) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('✍️ ${context.s.sharedNote}'),
      content: TextField(
        controller: c,
        autofocus: true,
        decoration: InputDecoration(hintText: context.s.noteTitleHint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(context.s.cancel)),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
          onPressed: () => Navigator.pop(ctx, c.text.trim().isEmpty ? context.s.sharedNote : c.text.trim()),
          child: Text(context.s.create),
        ),
      ],
    ),
  );
}

/// Choose the "reply later" time
Future<DateTime?> showReplyLaterPicker(BuildContext context) async {
  final now = DateTime.now();
  // Tonight at 9 PM, or tomorrow at 9 AM if that has passed
  final tonight = DateTime(now.year, now.month, now.day, 21);
  final tomorrowMorning = DateTime(now.year, now.month, now.day + 1, 9);
  final options = <(String, DateTime)>[
    (context.s.inOneHour, now.add(const Duration(hours: 1))),
    if (tonight.isAfter(now)) (context.s.tonightAt9, tonight),
    (context.s.tomorrowAt9, tomorrowMorning),
    (context.s.inThreeDays, now.add(const Duration(days: 3))),
  ];
  return showModalBottomSheet<DateTime>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(context.s.remindMeWhen, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        ),
        for (final (label, at) in options)
          ListTile(
            leading: const Icon(Icons.schedule_rounded),
            title: Text(label),
            subtitle: Text(Fmt.dayAndTime(at, context.s)),
            onTap: () => Navigator.pop(ctx, at),
          ),
      ]),
    ),
  );
}
