import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One realtime channel for everything the app watches about one patient,
/// and one for one encounter, instead of a channel per list.
///
/// The server allows a client 100 channels and refuses every one after
/// that (ChannelRateLimitReached). A chart opened its visits, notes, vitals,
/// allergies, orders and the rest each as a table stream, a channel apiece:
/// about a dozen per chart before the medication chart added its own, and a
/// ward round of open charts reached the limit. Now each list is a read of
/// its rows, done again when the patient's (or encounter's) channel reports
/// a change to its table. Every list about a patient shares that channel,
/// whichever screen or controller opened it.
///
/// A list also reads again when the channel (re)joins, so a change made
/// while it was joining, or while the device was offline, is not missed.
/// When the channel fails or is refused, every list on it reports the error
/// and the channel is dropped: LiveSubscription reopens each, and the first
/// to come back opens a fresh one.
class ScopedChannels {
  ScopedChannels(this._client);

  final SupabaseClient Function() _client;
  final Map<String, _Scope> _open = {};
  int _serial = 0;

  /// The tables each kind of scope listens to, filtered on its column. A
  /// channel's listeners are fixed when it joins, so a list can only ride a
  /// scope whose table it names here.
  static const tables = {
    'patient_id': [
      'encounters',
      'anthropometrics',
      'actions',
      'vitals',
      'clinical_entries',
      'patient_allergies',
      'transfusion_observations',
      'medication_orders',
      'medication_administration',
    ],
    'encounter_id': [
      'anthropometrics',
      'fluid_records',
      'checkpoint_form_responses',
      'consents',
      'medication_orders',
      'medication_administration',
      'medication_occurrences',
    ],
  };

  /// How many scope channels are open now.
  int get openCount => _open.length;

  /// The rows [fetch] reads, read again a moment after any change to
  /// [table] where [column] = [value], and whenever the scope's channel
  /// joins. Listen once (a LiveSubscription or SharedReplayStream does).
  Stream<List<Map<String, dynamic>>> watch(
    String table,
    String column,
    String value,
    Future<List<Map<String, dynamic>>> Function() fetch,
  ) {
    assert(tables[column]?.contains(table) ?? false,
        '$table is not in ScopedChannels.tables[$column]; add it there');
    late final StreamController<List<Map<String, dynamic>>> out;
    _Scope? scope;
    StreamSubscription<_ScopeEvent>? events;
    Timer? soon;
    var loading = false;
    var again = false;

    Future<void> load() async {
      if (out.isClosed) return;
      if (loading) {
        again = true;
        return;
      }
      loading = true;
      try {
        final rows = await fetch();
        if (!out.isClosed) out.add(rows);
      } catch (e, s) {
        if (!out.isClosed) out.addError(e, s);
      } finally {
        loading = false;
        if (again && !out.isClosed) {
          again = false;
          unawaited(load());
        }
      }
    }

    out = StreamController<List<Map<String, dynamic>>>(
      onListen: () {
        final s = scope = _retain(column, value);
        events = s.events.stream.listen((e) {
          if (e.error != null) {
            if (!out.isClosed) out.addError(e.error!);
            return;
          }
          if (e.table != null && e.table != table) return;
          soon?.cancel();
          soon = Timer(const Duration(milliseconds: 300), load);
        });
        unawaited(load());
      },
      onCancel: () async {
        soon?.cancel();
        await events?.cancel();
        scope?.release();
        scope = null;
        await out.close();
      },
    );
    return out.stream;
  }

  _Scope _retain(String column, String value) {
    final key = '$column=$value';
    final scope = _open[key] ??= _Scope(this, key, column, value)..join(_serial++);
    scope.holders++;
    return scope;
  }
}

/// A change to [table] (null: read everything again), or the channel's
/// [error].
class _ScopeEvent {
  const _ScopeEvent({this.table, this.error});
  final String? table;
  final Object? error;
}

class _Scope {
  _Scope(this.owner, this.key, this.column, this.value);

  final ScopedChannels owner;
  final String key;
  final String column;
  final String value;
  final events = StreamController<_ScopeEvent>.broadcast();
  int holders = 0;
  bool _closed = false;
  RealtimeChannel? _channel;

  void join(int serial) {
    final client = owner._client();
    var channel = client.channel('scope:$key:$serial');
    for (final table in ScopedChannels.tables[column]!) {
      channel = channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: column, value: value),
        callback: (_) {
          if (!_closed) events.add(_ScopeEvent(table: table));
        },
      );
    }
    _channel = channel.subscribe((status, error) {
      if (_closed) return;
      switch (status) {
        case RealtimeSubscribeStatus.subscribed:
          events.add(const _ScopeEvent());
        case RealtimeSubscribeStatus.channelError:
        case RealtimeSubscribeStatus.timedOut:
        case RealtimeSubscribeStatus.closed:
          _fail(error ?? StateError('Live updates stopped ($key: ${status.name})'));
      }
    });
  }

  void _fail(Object error) {
    debugPrint('ScopedChannels: $key failed: $error');
    _close();
    events.add(_ScopeEvent(error: error));
  }

  void release() {
    holders--;
    if (holders <= 0) _close();
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    if (identical(owner._open[key], this)) owner._open.remove(key);
    final channel = _channel;
    _channel = null;
    if (channel != null) unawaited(owner._client().removeChannel(channel));
  }
}
