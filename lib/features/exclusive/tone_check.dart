import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// =====================================================================
/// 🤖 فحص النبرة قبل الإرسال
/// قبل ما الرسالة تتشفر وتتبعت، بنسأل Edge Function (tone-check):
/// "الرسالة دي ممكن تتفهم عصبية أو جارحة؟"
/// لو آه بنوري المستخدم السبب + صياغة أهدى، والقرار في الآخر ليه هو.
/// لو النت بطيء (أكتر من 3 ثواني) بنبعت عادي — الميزة مساعدة مش عائق.
/// =====================================================================

/// نتيجة اختيار المستخدم: النص اللي هيتبعت، أو null لو عايز يعدّل
Future<String?> toneGate(BuildContext context, SupabaseClient client, String text) async {
  // رسايل قصيرة جدًا (أوكي، تمام...) مش محتاجة فحص
  if (text.trim().length < 6) return text;

  Map<String, dynamic>? result;
  try {
    final res = await client.functions.invoke('tone-check', body: {'text': text}).timeout(const Duration(seconds: 3));
    result = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : null;
  } catch (_) {
    return text; // مشكلة نت أو الدالة مش متركبة => نبعت عادي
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
            const Text('🤔 استنى ثانية', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('الرسالة دي ممكن تتفهم أقسى من اللي تقصده.\n${result!['reason'] ?? ''}',
                style: TextStyle(color: scheme.onSurfaceVariant)),
            if (suggestion != null && suggestion.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('صياغة أهدى:', style: TextStyle(fontWeight: FontWeight.w700, color: scheme.secondary)),
                  const SizedBox(height: 4),
                  Text(suggestion, style: const TextStyle(fontSize: 15)),
                ]),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => Navigator.pop(ctx, suggestion), child: const Text('ابعت الصياغة الأهدى')),
            ],
            const SizedBox(height: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: () => Navigator.pop(ctx, text),
              child: const Text('ابعتها زي ما هي'),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('هعدّلها بنفسي')),
          ]),
        ),
      );
    },
  );
  return choice;
}
