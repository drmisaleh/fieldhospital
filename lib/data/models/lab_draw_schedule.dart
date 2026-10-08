import 'dart:math';

import 'clinical_action_models.dart';
import 'standing_order_schedule.dart';

/// The hospital's two ward rounds, for "Next morning round" and "Next
/// evening round" on a lab order (hospital_settings, 20261110100000).
class LabRoundTimes {
  /// Minutes after midnight, hospital time.
  final int morningMinutes;
  final int eveningMinutes;

  const LabRoundTimes({this.morningMinutes = 6 * 60, this.eveningMinutes = 18 * 60});

  static const defaults = LabRoundTimes();

  factory LabRoundTimes.fromMap(Map<String, dynamic>? map) {
    int? minutes(Object? v) {
      // "06:00" or "06:00:00", as Postgres sends a time.
      final parts = '${v ?? ''}'.split(':');
      if (parts.length < 2) return null;
      final h = int.tryParse(parts[0]), m = int.tryParse(parts[1]);
      if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
      return h * 60 + m;
    }

    return LabRoundTimes(
      morningMinutes: minutes(map?['morningRound'] ?? map?['morning_round']) ?? defaults.morningMinutes,
      eveningMinutes: minutes(map?['eveningRound'] ?? map?['evening_round']) ?? defaults.eveningMinutes,
    );
  }

  static String clock(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  String get morning => clock(morningMinutes);
  String get evening => clock(eveningMinutes);

  /// The next time of day [minutes] comes round after [now].
  static DateTime next(int minutes, DateTime now) {
    final today = DateTime(now.year, now.month, now.day, minutes ~/ 60, minutes % 60);
    return today.isAfter(now)
        ? today
        : DateTime(now.year, now.month, now.day + 1, minutes ~/ 60, minutes % 60);
  }

  DateTime nextMorning(DateTime now) => next(morningMinutes, now);
  DateTime nextEvening(DateTime now) => next(eveningMinutes, now);
}

/// Where a timed lab draw stands against the clock: scheduled (upcoming)
/// until shortly before its time, due around it, overdue an hour after.
///
/// Only an order still waiting to be drawn has one: once drawn, rejected,
/// held or stopped it is the specimen's own progress that counts.
class LabDrawDue {
  final DateTime drawAt;

  const LabDrawDue(this.drawAt);

  /// How early a draw comes due: the 06:00 bloods are on the list at 05:30.
  static const lead = Duration(minutes: 30);

  /// How late it may run before it is overdue.
  static const grace = Duration(hours: 1);

  static LabDrawDue? of(ClinicalAction action) {
    if (action is! LabActionOrder) return null;
    final at = action.drawAt;
    if (at == null || action.isExternal || action.isHeld) return null;
    if (action.status.toLowerCase() != 'requested') return null;
    return LabDrawDue(at);
  }

  DueState stateAt(DateTime now) => now.isBefore(drawAt.subtract(lead))
      ? DueState.upcoming
      : now.isBefore(drawAt.add(grace))
          ? DueState.due
          : DueState.overdue;
}

/// Whether [action] is a lab draw not yet due at [now] - scheduled, and so
/// not pending, not new to nursing, not on the laboratory's bench.
bool isScheduledDraw(ClinicalAction action, DateTime now) =>
    LabDrawDue.of(action)?.stateAt(now) == DueState.upcoming;

/// How often a lab series repeats, and how many draws it has.
class LabRepeat {
  final int everyHours;
  final int count;

  const LabRepeat({required this.everyHours, required this.count});

  /// A series covers at most a week and fourteen draws, then is renewed:
  /// open-ended daily bloods are how a patient is bled anaemic, and they use
  /// reagents a field laboratory may not have.
  static const maxDays = 7;
  static const maxDraws = 14;

  /// The most draws a series every [everyHours] may have.
  static int maxCountFor(int everyHours) =>
      everyHours <= 0 ? 1 : min(maxDraws, max(1, (maxDays * 24) ~/ everyHours));

  bool get isValid => everyHours > 0 && count >= 2 && count <= maxCountFor(everyHours);

  /// Each draw's time, the first at [first].
  List<DateTime> drawTimes(DateTime first) => [
        for (var i = 0; i < count; i++) first.add(Duration(hours: everyHours * i)),
      ];

  /// "daily", "every 12 h".
  static String describeEvery(int everyHours) => everyHours == 24
      ? 'daily'
      : everyHours % 24 == 0
          ? 'every ${everyHours ~/ 24} days'
          : 'every $everyHours h';
}

/// The orders a staged lab request is saved as: itself, or - when it repeats
/// ([LabActionOrder.seriesCount] above one) - one timed order per draw, each
/// numbered in a series under [seriesId]. A draw with no time starts now.
List<LabActionOrder> expandLabSeries(
  LabActionOrder order, {
  required String seriesId,
  required DateTime now,
}) {
  final count = order.seriesCount ?? 1;
  final every = order.seriesEveryHours ?? 0;
  if (count < 2 || every <= 0) return [order];
  final times = LabRepeat(everyHours: every, count: count).drawTimes(order.drawAt ?? now);
  return [
    for (var i = 0; i < times.length; i++)
      order.copyWith(
        drawAt: times[i],
        seriesId: seriesId,
        seriesIndex: i + 1,
        seriesCount: count,
        seriesEveryHours: every,
      ),
  ];
}

/// A series key, unique enough for one hospital's orders.
///
/// Built from 24-bit pieces: on the web `1 << 32` is 0 (JavaScript shifts
/// are 32-bit), and `nextInt(0)` threw, refusing every order that held a
/// lab request.
String newLabSeriesId([Random? random]) {
  final r = random ?? Random.secure();
  const piece = 0xFFFFFF;
  final bits =
      List.generate(5, (_) => r.nextInt(piece).toRadixString(16).padLeft(6, '0')).join();
  return 'series_$bits';
}

/// One time on the ward's draw list - "06:00" - and every patient's draw
/// at it, so the round's bloods are taken in one pass.
class DrawRound {
  final DateTime at;
  final List<LabActionOrder> draws;

  const DrawRound(this.at, this.draws);

  DueState stateAt(DateTime now) => LabDrawDue(at).stateAt(now);
}

/// The timed draws of [actions] still to take, by time: those overdue or due
/// now, then those coming within [horizon]. Untimed requests are not here -
/// they are each chart's, as before.
List<DrawRound> drawRounds(
  Iterable<ClinicalAction> actions, {
  required DateTime now,
  Duration horizon = const Duration(hours: 12),
}) {
  final byMinute = <DateTime, List<LabActionOrder>>{};
  for (final a in actions) {
    final due = LabDrawDue.of(a);
    if (due == null || due.drawAt.isAfter(now.add(horizon))) continue;
    final t = due.drawAt;
    final minute = DateTime(t.year, t.month, t.day, t.hour, t.minute);
    (byMinute[minute] ??= []).add(a as LabActionOrder);
  }
  final rounds = [for (final e in byMinute.entries) DrawRound(e.key, e.value)]
    ..sort((a, b) => a.at.compareTo(b.at));
  return rounds;
}

/// A device's UTC offset as a time zone Postgres knows, for the hospital's
/// clock (hospital_settings.time_zone, 20261220200007): UTC+3 is Etc/GMT-3,
/// the sign the other way round in those names. A field hospital's devices
/// keep its clock, and it has no summer time; an offset that is not whole
/// hours has no such name, and stays UTC.
/// The hospital's offset from UTC for [zone], as hospital_settings keeps it
/// ('UTC', or 'Etc/GMT-3' for UTC+3): the inverse of
/// [facilityZoneForOffset]. Null for a zone of any other kind.
Duration? facilityOffsetForZone(String zone) {
  if (zone == 'UTC') return Duration.zero;
  final m = RegExp(r'^Etc/GMT([+-])(\d{1,2})$').firstMatch(zone);
  if (m == null) return null;
  final hours = int.parse(m.group(2)!);
  return Duration(hours: m.group(1) == '-' ? hours : -hours);
}

/// [t] as the hospital's clock reads it: with [offset], a UTC time whose
/// fields are the hospital's wall clock; without, the device's own.
DateTime onHospitalClock(DateTime t, Duration? offset) =>
    offset == null ? t.toLocal() : t.toUtc().add(offset);

String facilityZoneForOffset(Duration offset) {
  if (offset.inMinutes % 60 != 0 || offset.inHours == 0) return 'UTC';
  final hours = offset.inHours;
  return 'Etc/GMT${hours > 0 ? '-' : '+'}${hours.abs()}';
}
