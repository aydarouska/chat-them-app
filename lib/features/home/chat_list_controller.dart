import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/chat_service.dart';
import '../../data/models.dart';

/// قايمة الشاتات — بتتحدث لايف لما يوصل حدث على قناة المستخدم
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

  /// الفلترة بالاسم من البحث فوق
  List<ConversationSummary> get visible {
    if (query.trim().isEmpty) return items;
    final q = query.trim().toLowerCase();
    return items.where((c) => c.displayTitle(chat.myId).toLowerCase().contains(q)).toList();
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

  /// لو وصلت 10 رسايل ورا بعض في ثانية، نحدّث مرة واحدة بس (Debounce)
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
