import 'package:flutter/material.dart';

import '../../core/demo_accounts.dart';
import '../../data/chat_service.dart';
import '../../data/models.dart';
import '../../l10n/app_strings.dart';

/// Ask before blocking, then block. Returns true if the person was blocked
Future<bool> confirmBlock(BuildContext context, ChatService chat, String userId) async {
  final messenger = ScaffoldMessenger.of(context);
  final s = context.s;
  if (DemoAccounts.isDemo(chat.myId)) {
    messenger.showSnackBar(SnackBar(content: Text(s.demoCannotBlock)));
    return false;
  }
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${s.block} ${chat.profiles[userId]?.name ?? ''}'),
      content: Text(s.blockHint),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(s.block, style: const TextStyle(color: Colors.redAccent)),
        ),
      ],
    ),
  );
  if (yes != true) return false;
  try {
    await chat.block(userId);
    return true;
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(s.somethingWentWrong(e))));
    return false;
  }
}

/// Pick a reason and send the report (about a person, or about one of their messages)
Future<void> showReportSheet(
  BuildContext context,
  ChatService chat,
  String userId, {
  String? conversationId,
  ChatMessage? message,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final s = context.s;
  final reason = await showModalBottomSheet<ReportReason>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          title: Text(s.reportWhy, style: Theme.of(ctx).textTheme.titleMedium),
          subtitle: message?.text == null ? null : Text(s.reportSharesText),
        ),
        for (final (r, label) in [
          (ReportReason.spam, s.reportSpam),
          (ReportReason.abuse, s.reportAbuse),
          (ReportReason.illegal, s.reportIllegal),
          (ReportReason.other, s.reportOther),
        ])
          ListTile(title: Text(label), onTap: () => Navigator.pop(ctx, r)),
      ]),
    ),
  );
  if (reason == null) return;
  try {
    await chat.report(userId, reason, conversationId: conversationId, message: message);
    messenger.showSnackBar(SnackBar(content: Text(s.reportSent)));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(s.somethingWentWrong(e))));
  }
}
