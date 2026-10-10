import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Realtime channels shared between lists, instead of a channel per list.
///
/// The server allows a client 100 channels and refuses every one after
/// that (ChannelRateLimitReached). Every list used to be its own table
/// stream, a channel apiece: about a dozen per open chart, six per hundred
/// visits on the ward board, and thirty-odd opened at sign-in for the
/// catalogues and the hospital's caseloads. Now each list is a read of its
/// rows, done again when a shared channel reports a change to one of its
/// tables. A channel is shared by:
///
///  * one patient, or one encounter ([watch]): every list about it, from
///    whichever screen or controller opened it;
///  * up to a hundred encounters ([watchAny]): the ward board's lists;
///  * a named group of tables ([watchGroup]): the catalogues, and the
///    hospital-wide caseloads and worklists.
///
/// A list also reads again when its channel (re)joins, so a change made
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
      'diagnoses',
      'immunisations',
      'patient_history_entries',
      'patient_history_reviews',
    ],
    'encounter_id': [
      'anthropometrics',
      'encounter_complaints',
      'diagnoses',
      'medication_reconciliations',
      'fluid_records',
      'checkpoint_form_responses',
      'consents',
      'medication_orders',
      'medication_administration',
      'medication_occurrences',
      'primary_surveys',
    ],
  };

  /// The tables a scope of many encounters ([watchAny]) listens to.
  static const anyTables = {
    'encounter_id': [
      'actions',
      // The care prompts due on a board (watchCheckpointDueSummaries).
      'checkpoint_form_responses',
      'standing_order_checks',
      'diagnoses',
      'medication_orders',
      'medication_administration',
      'medication_occurrences',
      // The latest primary survey on the ER board (watchLatestPrimarySurveys).
      'primary_surveys',
    ],
  };

  /// The tables each group listens to, unfiltered: every change any reader
  /// may see (row-level security decides) reaches the group's lists.
  static const groups = {
    // Set up by an administrator and read by everyone; changes are rare.
    'catalogue': [
      'wards',
      'outpatient_clinics',
      'service_lines',
      'clinical_modules',
      'er_rooms',
      'operation_theaters',
      'fluid_products',
      'clinical_note_types',
      'checkpoint_forms',
      'consent_templates',
      'drug_products',
      'drugs',
      'allergens',
      'allergen_cross_reactivity',
      'drug_product_allergens',
      'drug_allergens',
      'presenting_complaints',
      'presenting_complaint_modules',
      'lab_tests',
      'lab_test_components',
      'imaging_studies',
      'departments',
      'duty_roles',
      'department_roles',
      'shift_types',
    ],
    // The hospital-wide lists opened at sign-in (PatientController).
    'caseload': [
      'patients',
      'actions',
      'vitals',
      'pregnancies',
      'labour_records',
      'stoma_pathways',
      'stump_pathways',
      'fractures',
      'fracture_fixations',
      'module_episodes',
      'physio_episodes',
      'mhpss_episodes',
    ],
  };

  /// How many shared channels are open now.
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
    return _watch(
      () => _retain(
        '$column=$value',
        () => _Scope(this, column, tables[column]!,
            PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: column, value: value)),
      ),
      {table},
      fetch,
    );
  }

  /// As [watch], for the rows whose [column] is any of [values] (at most a
  /// hundred, the most a realtime `in` filter takes).
  Stream<List<Map<String, dynamic>>> watchAny(
    String table,
    String column,
    List<String> values,
    Future<List<Map<String, dynamic>>> Function() fetch,
  ) {
    assert(anyTables[column]?.contains(table) ?? false,
        '$table is not in ScopedChannels.anyTables[$column]; add it there');
    assert(values.length <= 100, 'a realtime in filter takes at most 100 values');
    final sorted = values.toSet().toList()..sort();
    return _watch(
      () => _retain(
        '$column in ${sorted.join(',')}',
        () => _Scope(this, '$column-in', anyTables[column]!,
            PostgresChangeFilter(type: PostgresChangeFilterType.inFilter, column: column, value: sorted)),
      ),
      {table},
      fetch,
    );
  }

  /// What [fetch] answers, asked again a moment after any change to one of
  /// [tablesRead], and whenever [group]'s channel joins.
  Stream<T> watchGroup<T>(String group, List<String> tablesRead, Future<T> Function() fetch) {
    assert(tablesRead.every((t) => groups[group]?.contains(t) ?? false),
        '$tablesRead are not all in ScopedChannels.groups[$group]; add them there');
    return _watch(
      () => _retain('group $group', () => _Scope(this, group, groups[group]!, null)),
      tablesRead.toSet(),
      fetch,
    );
  }

  Stream<T> _watch<T>(_Scope Function() retain, Set<String> tablesRead, Future<T> Function() fetch) {
    late final StreamController<T> out;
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
        final value = await fetch();
        if (!out.isClosed) out.add(value);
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

    out = StreamController<T>(
      onListen: () {
        final s = scope = retain();
        events = s.events.stream.listen((e) {
          if (e.error != null) {
            if (!out.isClosed) out.addError(e.error!);
            return;
          }
          if (e.table != null && !tablesRead.contains(e.table)) return;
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

  _Scope _retain(String key, _Scope Function() create) {
    final scope = _open[key] ??= (create()..join(key, _serial++));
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
  _Scope(this.owner, this.kind, this.tables, this.filter);

  final ScopedChannels owner;

  /// What the channel is named by (`scope:<kind>:<serial>`), for the debug
  /// count (RealtimeChannelCounter): a column, or a group's name.
  final String kind;
  final List<String> tables;
  final PostgresChangeFilter? filter;
  final events = StreamController<_ScopeEvent>.broadcast();
  int holders = 0;
  bool _closed = false;
  String _key = '';
  RealtimeChannel? _channel;

  void join(String key, int serial) {
    _key = key;
    var channel = owner._client().channel('scope:$kind:$serial');
    for (final table in tables) {
      channel = channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        filter: filter,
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
          _fail(error ?? StateError('Live updates stopped (scope:$kind: ${status.name})'));
      }
    });
  }

  void _fail(Object error) {
    debugPrint('ScopedChannels: scope:$kind failed: $error');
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
    if (identical(owner._open[_key], this)) owner._open.remove(_key);
    final channel = _channel;
    _channel = null;
    if (channel != null) unawaited(owner._client().removeChannel(channel));
  }
}
