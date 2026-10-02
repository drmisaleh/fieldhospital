import 'package:flutter/painting.dart';

import '../../app/utils/app_datetime_utils.dart';
import 'clinical_action_models.dart';
import 'clinical_action_step.dart';
import 'follow_up_due.dart';
import 'lab_draw_schedule.dart';

// When a standing order is next due, and whether it is overdue.
//
// A standing order stays in progress until it is discontinued, so "Neuro obs
// hourly" read the same whether it was last done ten minutes or six hours
// ago. Each time one is carried out is now recorded (standing_order_checks,
// 20261010100000), and its frequency says when it is due again.

/// One time a standing order was carried out.
class StandingOrderCheck {
  final String id;
  final String actionId;
  final String encounterId;
  final DateTime doneAt;
  final String? doneById;
  final String? doneByName;
  final String? note;

  const StandingOrderCheck({
    required this.id,
    required this.actionId,
    required this.encounterId,
    required this.doneAt,
    this.doneById,
    this.doneByName,
    this.note,
  });

  factory StandingOrderCheck.fromMap(Map<String, dynamic> map) => StandingOrderCheck(
        id: map['id']?.toString() ?? '',
        actionId: map['action_id']?.toString() ?? '',
        encounterId: map['encounter_id']?.toString() ?? '',
        doneAt: AppDateTimeUtils.parseToLocalRequired(map['done_at']),
        doneById: map['done_by']?.toString(),
        doneByName: map['done_by_name']?.toString(),
        note: map['note']?.toString(),
      );
}

const _numberWords = {
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'six': 6, 'eight': 8, 'twelve': 12,
};

/// How often [text] - an order's frequency, as a clinician writes it - asks
/// for something to be done: "q15m", "q1h", "q4hr", "every 2 hours",
/// "two-hourly", "4 hourly", "hourly", "QDS", "TDS", "BD", "twice daily",
/// "daily". Null when it names no regular interval: "PRN", "continuous",
/// "until mobilising", or nothing at all.
Duration? parseStandingFrequency(String? text) {
  if (text == null) return null;
  final t = text.toLowerCase().trim();
  if (t.isEmpty || RegExp(r'\bprn\b|as needed|as required').hasMatch(t)) return null;

  int? count(String s) => int.tryParse(s) ?? _numberWords[s];
  Duration? within(Duration d) =>
      d >= const Duration(minutes: 5) && d <= const Duration(days: 7) ? d : null;

  final everyMinutes =
      RegExp(r'\b(?:q|every)\s*(\d+)\s*(?:m|min|mins|minutes?)\b').firstMatch(t);
  if (everyMinutes != null) {
    return within(Duration(minutes: int.parse(everyMinutes.group(1)!)));
  }
  final everyHours = RegExp(
    r'\b(?:q|every)\s*(\d+|one|two|three|four|six|eight|twelve)\s*(?:h|hr|hrs|hours?|hourly)\b',
  ).firstMatch(t);
  if (everyHours != null) {
    final n = count(everyHours.group(1)!);
    return n == null ? null : within(Duration(hours: n));
  }
  final nHourly =
      RegExp(r'\b(\d+|one|two|three|four|six|eight|twelve)[\s-]*hourly\b').firstMatch(t);
  if (nHourly != null) {
    final n = count(nHourly.group(1)!);
    return n == null ? null : within(Duration(hours: n));
  }
  if (RegExp(r'\b(?:hourly|every hour|qh)\b').hasMatch(t)) return const Duration(hours: 1);
  if (RegExp(r'\b(?:qds|qid|four times (?:a day|daily))\b').hasMatch(t)) {
    return const Duration(hours: 6);
  }
  if (RegExp(r'\b(?:tds|tid|three times (?:a day|daily))\b').hasMatch(t)) {
    return const Duration(hours: 8);
  }
  if (RegExp(r'\b(?:bd|bid|twice (?:a day|daily))\b').hasMatch(t)) {
    return const Duration(hours: 12);
  }
  if (RegExp(r'\b(?:od|daily|once (?:a day|daily)|every day)\b').hasMatch(t)) {
    return const Duration(days: 1);
  }
  return null;
}

/// How often [action] is to be carried out, or null when it is not a
/// standing order or names no regular interval ("Keep nil by mouth" is in
/// force, never due). A nursing instruction written before it had a
/// frequency of its own is read from its wording: "Pin-site care twice
/// daily".
Duration? standingOrderInterval(ClinicalAction action) => switch (action) {
      MonitoringActionOrder a => parseStandingFrequency(a.frequency),
      NursingInstructionActionOrder a => parseStandingFrequency(
          (a.frequency?.trim().isNotEmpty ?? false) ? a.frequency : a.instruction,
        ),
      _ => null,
    };

/// A monitoring order a vitals entry carries out: "Vital signs (HR, BP, RR,
/// SpO2, temperature, pain)". Recording the vitals is doing it, so the nurse
/// is not asked to say so twice. Any other monitoring - neuro obs, a
/// neurovascular check - is recorded on the order itself.
bool isVitalSignsOrder(ClinicalAction action) =>
    action is MonitoringActionOrder && action.parameter.toLowerCase().contains('vital');

/// Where a standing order stands against the clock.
enum DueState {
  /// Done, and not due again yet.
  upcoming(Color(0xFF64748B)),

  /// Due now.
  due(Color(0xFFD97706)),

  /// Past due by more than its grace.
  overdue(Color(0xFFDC2626));

  final Color color;

  const DueState(this.color);
}

/// When a standing order was last carried out and is next due.
class StandingOrderDue {
  final Duration interval;
  final DateTime dueAt;

  /// Null when it has never been done: it is due from the moment it was
  /// ordered.
  final DateTime? lastDoneAt;
  final String? lastDoneBy;

  const StandingOrderDue({
    required this.interval,
    required this.dueAt,
    this.lastDoneAt,
    this.lastDoneBy,
  });

  /// How late it may run before it is overdue: a quarter of its interval,
  /// between five minutes and half an hour. Hourly obs are overdue at 15
  /// minutes late, four-hourly ones at 30.
  Duration get grace {
    final quarter = interval ~/ 4;
    if (quarter < const Duration(minutes: 5)) return const Duration(minutes: 5);
    if (quarter > const Duration(minutes: 30)) return const Duration(minutes: 30);
    return quarter;
  }

  DueState stateAt(DateTime now) => now.isBefore(dueAt)
      ? DueState.upcoming
      : now.isBefore(dueAt.add(grace))
          ? DueState.due
          : DueState.overdue;
}

/// Every open standing order's due time on an encounter, at one moment.
class StandingSchedule {
  final DateTime? _now;
  final Map<String, StandingOrderDue> _dues;

  const StandingSchedule._(this._now, this._dues);

  /// The moment it was worked out at.
  DateTime get now => _now ?? DateTime.now();

  /// Nothing scheduled: every order stands as it would without a clock.
  static const StandingSchedule none = StandingSchedule._(null, {});

  /// From [checks] - each time an order was carried out - and, for a
  /// vital-signs order, [lastVitalsAt]: whichever is later is when it was
  /// last done.
  factory StandingSchedule.of({
    required Iterable<ClinicalAction> actions,
    Iterable<StandingOrderCheck> checks = const [],
    DateTime? lastVitalsAt,
    required DateTime now,
  }) {
    final latest = <String, StandingOrderCheck>{};
    for (final c in checks) {
      final held = latest[c.actionId];
      if (held == null || c.doneAt.isAfter(held.doneAt)) latest[c.actionId] = c;
    }
    final dues = <String, StandingOrderDue>{};
    for (final a in actions) {
      // A held order is not in force until released, and due from then.
      if (!isStandingOrder(a) || actionStanding(a).isClosed || a.isHeld) continue;
      final interval = standingOrderInterval(a);
      if (interval == null) continue;
      final check = latest[a.id];
      DateTime? lastDone = check?.doneAt;
      String? by = check?.doneByName;
      if (isVitalSignsOrder(a) &&
          lastVitalsAt != null &&
          (lastDone == null || lastVitalsAt.isAfter(lastDone))) {
        lastDone = lastVitalsAt;
        by = 'vitals';
      }
      dues[a.id] = StandingOrderDue(
        interval: interval,
        // Never recorded: due on release, or when written - the first round
        // is owed at once. An order written before due times were kept was
        // carried out all along unrecorded; its timing starts when they
        // began, one interval on.
        dueAt: lastDone != null
            ? lastDone.add(interval)
            : a.releasedAt ??
                (a.dueFrom != null ? a.dueFrom!.add(interval) : a.createdAt),
        lastDoneAt: lastDone,
        lastDoneBy: by,
      );
    }
    return StandingSchedule._(now, dues);
  }

  StandingOrderDue? dueOf(ClinicalAction action) => _dues[action.id];

  /// A follow-up runs against its target date the same way: due on its last
  /// day, overdue once it has passed (FollowUpDue); and a timed lab draw
  /// against its draw time (LabDrawDue).
  DueState? stateOf(ClinicalAction action) =>
      _dues[action.id]?.stateAt(now) ??
      FollowUpDue.of(action)?.stateAt(now) ??
      LabDrawDue.of(action)?.stateAt(now);

  /// Due now or overdue: something for the ward to do.
  bool isDue(ClinicalAction action) {
    final state = stateOf(action);
    return state == DueState.due || state == DueState.overdue;
  }

  bool isOverdue(ClinicalAction action) => stateOf(action) == DueState.overdue;

  /// Where [action] stands on the worklist: a standing order that is due is
  /// waiting to be done, like any pending order, and leaves Ongoing for
  /// Pending until it is.
  ActionStanding standingOf(ClinicalAction action) =>
      isDue(action) ? ActionStanding.pending : actionStanding(action, now: now);
}

/// [interval] in the words a ward uses: "15 min", "hour", "4 h", "12 h",
/// "day", "2 days".
String describeInterval(Duration interval) {
  if (interval.inMinutes < 60) return '${interval.inMinutes} min';
  if (interval.inHours == 1 && interval.inMinutes == 60) return 'hour';
  if (interval.inDays == 1 && interval.inHours == 24) return 'day';
  if (interval.inHours % 24 == 0) return '${interval.inDays} days';
  if (interval.inMinutes % 60 == 0) return '${interval.inHours} h';
  return '${interval.inMinutes} min';
}
