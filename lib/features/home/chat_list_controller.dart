import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/chat_service.dart';
import '../../data/models.dart';
import '../../l10n/app_strings.dart';

/// Chat list — updates live when an event arrives on the user's channel
class ChatListController extends ChangeNotifier {
  ChatListController(this.chat) {
    _sub = chat.onInbox.listen((_) => _scheduleRefresh());
    _sentSub = chat.onSent.listen((_) => _scheduleRefresh());
  }

  final ChatService chat;
  late final StreamSubscription<Map<String, dynamic>> _sub;
  late final StreamSubscription<ChatMessage> _sentSub;
  Timer? _debounce;

  List<ConversationSummary> items = [];
  bool loading = true;
  String? error;
  String query = '';

  /// Filter by name from the search box above
  List<ConversationSummary> visible(AppStrings s) {
    if (query.trim().isEmpty) return items;
    final q = query.trim().toLowerCase();
    return items.where((c) => c.displayTitle(chat.myId, s).toLowerCase().contains(q)).toList();
  }

  int get totalUnread => items.fold(0, (sum, c) => sum + c.unread);

  Future<void> refresh() async {
    try {
      items = await chat.conversations();
      error = null;
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// If 10 messages arrive back to back within a second, refresh only once (debounce)
  void _scheduleRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), refresh);
  }

  void setQuery(String q) {
    query = q;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub.cancel();
    _sentSub.cancel();
    _debounce?.cancel();
    super.dispose();
  }
}

final chatListProvider = ChangeNotifierProvider<ChatListController>((ref) {
  return ChatListController(ref.watch(chatServiceProvider))..refresh();
});
