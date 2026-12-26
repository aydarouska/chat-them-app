import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../l10n/app_strings.dart';

/// =====================================================================
/// 🤖 Tone check before sending
/// Before the message is encrypted and sent, we ask an Edge Function (tone-check):
/// "Could this message come across as angry or hurtful?"
/// If so, we show the user why + a calmer wording, and the final decision is theirs.
/// If the network is slow (over 3 seconds) we send as usual — the feature should help, not get in the way.
/// =====================================================================

/// The user's choice: the text to send, or null if they want to edit
Future<String?> toneGate(BuildContext context, SupabaseClient client, String text) async {
  // Very short messages (ok, fine...) don't need checking
  if (text.trim().length < 6) return text;

  Map<String, dynamic>? result;
  try {
    final res = await client.functions.invoke('tone-check', body: {'text': text}).timeout(const Duration(seconds: 3));
    result = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : null;
  } catch (_) {
    return text; // Network problem or the function isn't deployed => send as usual
  }

  if (result == null || result['verdict'] != 'harsh' || !context.mounted) return text;

  final suggestion = result['suggestion'] as String?;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(context.s.waitASecond, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(context.s.toneWarning(result!['reason'] ?? ''), style: TextStyle(color: scheme.onSurfaceVariant)),
            if (suggestion != null && suggestion.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(context.s.calmerWording, style: TextStyle(fontWeight: FontWeight.w700, color: scheme.secondary)),
                  const SizedBox(height: 4),
                  Text(suggestion, style: const TextStyle(fontSize: 15)),
                ]),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => Navigator.pop(ctx, suggestion), child: Text(context.s.sendCalmer)),
            ],
            const SizedBox(height: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: () => Navigator.pop(ctx, text),
              child: Text(context.s.sendAsIs),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(context.s.editMyself)),
          ]),
        ),
      );
    },
  );
  return choice;
}
