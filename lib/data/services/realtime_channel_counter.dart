import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Debug builds: logs how many realtime channels this client holds, and
/// what they are, whenever that changes.
///
/// The server allows 100 channels per client and refuses the rest
/// (ChannelRateLimitReached), after which feeds stop being live. Open a
/// screen and the log says what it cost:
///
///   Realtime channels: 23 (+4)
///     scope:patient_id 3, scope:encounter_id 3, actions 2, vitals 1, ...
class RealtimeChannelCounter {
  RealtimeChannelCounter._();

  static Timer? _timer;
  static String _last = '';

  /// The client's channels now, counted by what they watch: the table of a
  /// table stream, the tables of a live query, the kind of a scope.
  static Map<String, int> snapshot() {
    final counts = <String, int>{};
    for (final c in Supabase.instance.client.getChannels()) {
      // The channel's name is marked internal to the package; a debug log
      // reads it, nothing else.
      // ignore: invalid_use_of_internal_member
      final key = describe(c.topic);
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return counts;
  }

  /// What a channel topic watches, without its per-channel id:
  /// `realtime:public:vitals:12` is vitals, `realtime:live:actions:abc`
  /// live:actions, `realtime:scope:patient_id=<uuid>:3` scope:patient_id.
  static String describe(String topic) {
    final parts = topic.replaceFirst(RegExp('^realtime:'), '').split(':');
    switch (parts.first) {
      case 'public':
        return parts.length > 1 ? parts[1] : topic;
      case 'live':
        return parts.length > 1 ? 'live:${parts[1]}' : topic;
      case 'scope':
        return parts.length > 1 ? 'scope:${parts[1].split('=').first}' : topic;
      default:
        return parts.first;
    }
  }

  /// Starts logging, in debug builds only.
  static void start({Duration every = const Duration(seconds: 2)}) {
    if (!kDebugMode || _timer != null) return;
    var previous = 0;
    _timer = Timer.periodic(every, (_) {
      final Map<String, int> counts;
      try {
        counts = snapshot();
      } catch (_) {
        return; // Supabase not initialised (tests, a failed start).
      }
      final total = counts.values.fold(0, (a, b) => a + b);
      final entries = counts.entries.toList()
        ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
      final line = entries.map((e) => '${e.key} ${e.value}').join(', ');
      if (line == _last) return;
      _last = line;
      final delta = total - previous;
      previous = total;
      final warn = total >= 80 ? ' - near the server\'s limit of 100' : '';
      debugPrint('Realtime channels: $total (${delta >= 0 ? '+' : ''}$delta)$warn\n  $line');
    });
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
    _last = '';
  }
}
