import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// =====================================================================
/// "Online now" using Presence
/// Every phone with the app open announces itself on the online channel,
/// and Realtime removes it automatically when the connection drops (even if the app closes suddenly).
/// A user who turned off "last seen" never announces themselves (privacy).
/// =====================================================================
class OnlineService extends ChangeNotifier {
  OnlineService(this._client);

  final SupabaseClient _client;
  RealtimeChannel? _channel;
  Timer? _heartbeat;

  Set<String> _online = {};
  bool isOnline(String userId) => _online.contains(userId);

  Future<void> start({required bool announce}) async {
    await stop();
    final me = _client.auth.currentUser!.id;
    _channel = _client
        .channel('online', opts: RealtimeChannelConfig(private: true, key: me))
        .onPresenceSync((_) => _refresh())
        .onPresenceJoin((_) => _refresh())
        .onPresenceLeave((_) => _refresh())
        .subscribe((status, [err]) async {
      if (status == RealtimeSubscribeStatus.subscribed && announce) {
        await _channel?.track({'user_id': me});
      }
    });

    // A heartbeat every minute updates "last seen" in the database (so it shows after I leave)
    if (announce) {
      unawaited(_touch());
      _heartbeat = Timer.periodic(const Duration(minutes: 1), (_) => _touch());
    }
  }

  Future<void> _touch() async {
    try {
      await _client.rpc('chat_touch_last_seen');
    } catch (_) {}
  }

  void _refresh() {
    final ch = _channel;
    if (ch == null) return;
    final ids = <String>{};
    // Each presence key = a user, holding the list of their connected devices
    for (final state in ch.presenceState()) {
      ids.add(state.key);
    }
    _online = ids;
    notifyListeners();
  }

  Future<void> stop() async {
    _heartbeat?.cancel();
    if (_channel != null) {
      await _touch();
      await _client.removeChannel(_channel!);
    }
    _channel = null;
    _online = {};
  }
}
