import 'package:intl/intl.dart';

import '../services/medication_scheduler_service.dart';
import 'medication_models.dart';

// What the nurse taking over needs from the MAR, in one place: what is
// overdue or missed, what was held or refused and why, what was given this
// shift, PRN doses still to be reassessed, and what is due in the next six
// hours - over midnight too, which "Next 6 hours" on the chart stops at.
// Read from the chart, never written.

class MedicationHandover {
  final DateTime now;
  final DateTime shiftStart;
  final String shiftName;

  /// Open doses past their window and not yet missed, oldest first.
  final List<MedicationChartSlot> overdue;

  /// Open doses within their window now.
  final List<MedicationChartSlot> dueNow;

  /// Doses not given and not accounted for in the last 24 hours.
  final List<MedicationChartSlot> missed;

  /// Doses charted held, refused or not available this shift.
  final List<MedicationAdministrationRecord> notGiven;

  /// Doses given this shift, newest first.
  final List<MedicationAdministrationRecord> given;

  /// PRN doses whose effect nobody has looked at yet, soonest first.
  final List<MedicationAdministrationRecord> reassessments;

  /// Scheduled doses due in the next six hours.
  final List<({MedicationOrder order, DateTime at})> dueNext;

  /// Orders on hold.
  final List<MedicationOrder> onHold;

  /// Infusions running, or paused.
  final List<MedicationOrder> infusions;

  const MedicationHandover({
    required this.now,
    required this.shiftStart,
    required this.shiftName,
    required this.overdue,
    required this.dueNow,
    required this.missed,
    required this.notGiven,
    required this.given,
    required this.reassessments,
    required this.dueNext,
    required this.onHold,
    required this.infusions,
  });

  /// Nothing outstanding and nothing to pass on.
  bool get isEmpty =>
      overdue.isEmpty &&
      dueNow.isEmpty &&
      missed.isEmpty &&
      notGiven.isEmpty &&
      given.isEmpty &&
      reassessments.isEmpty &&
      dueNext.isEmpty &&
      onHold.isEmpty &&
      infusions.isEmpty;

  /// When the shift holding [now] began: 06:00, 12:00 or 18:00, the night
  /// shift's the evening before after midnight (getShiftName).
  static DateTime shiftStartOf(DateTime now) {
    final day = DateTime(now.year, now.month, now.day);
    if (now.hour >= 18) return day.add(const Duration(hours: 18));
    if (now.hour >= 12) return day.add(const Duration(hours: 12));
    if (now.hour >= 6) return day.add(const Duration(hours: 6));
    return day.subtract(const Duration(hours: 6));
  }

  static MedicationHandover of({
    required MedicationChartProjection projection,
    required Iterable<MedicationOrder> orders,
    required Iterable<MedicationAdministrationRecord> administrations,
    required DateTime now,
  }) {
    final start = shiftStartOf(now);
    final open = projection.dueNowSlots;
    final overdue = [
      for (final s in open)
        if (s.isOverdue && s.displayStatus != AdministrationStatus.missed) s,
    ];
    final dueNow = [
      for (final s in open)
        if (s.isDueNow) s,
    ];
    final missed = [
      for (final s in open)
        if (s.displayStatus == AdministrationStatus.missed) s,
    ];

    bool thisShift(MedicationAdministrationRecord r) {
      final at = r.administeredTime ?? r.createdAt;
      return !at.isBefore(start) && !at.isAfter(now);
    }

    const notGivenStatuses = {
      AdministrationStatus.held,
      AdministrationStatus.refused,
      AdministrationStatus.notAvailable,
    };
    DateTime at(MedicationAdministrationRecord r) => r.administeredTime ?? r.createdAt;
    final records = administrations.where((r) => r.eventType == null).toList();
    final notGiven = [
      for (final r in records)
        if (notGivenStatuses.contains(r.status) && thisShift(r)) r,
    ]..sort((a, b) => at(b).compareTo(at(a)));
    final given = [
      for (final r in records)
        if (r.status.countsAsAdministered && thisShift(r)) r,
    ]..sort((a, b) => at(b).compareTo(at(a)));
    final reassessments = [
      for (final r in administrations)
        if (r.awaitsReassessment) r,
    ]..sort((a, b) => a.reassessDueAt!.compareTo(b.reassessDueAt!));

    // Computed here rather than read from the projection, whose upcoming
    // list ends at midnight.
    final until = now.add(MedicationSchedulerService.upcomingHorizon);
    final from = now.add(MedicationSchedulerService.dueWindow);
    final claimed = <String>{};
    final dueNext = <({MedicationOrder order, DateTime at})>[];
    for (final o in orders) {
      if (o.status != MedicationOrderStatus.active) continue;
      final kind = o.schedule.kind;
      if (kind == ScheduleKind.prn || kind == ScheduleKind.continuous) continue;
      for (final occ in MedicationSchedulerService.calculateDoseOccurrences(o, startWindow: from, endWindow: until)) {
        if (occ.scheduledDateTime.isBefore(from) || occ.scheduledDateTime.isAfter(until)) continue;
        final charted = MedicationSchedulerService.matchSlotRecord(
          order: o,
          slot: occ.scheduledDateTime,
          occurrenceIds: {occ.id, MedicationSchedulerService.generateOccurrenceId(o.id, occ.scheduledDateTime)},
          records: administrations,
          claimed: claimed,
        );
        if (charted == null) dueNext.add((order: o, at: occ.scheduledDateTime));
      }
    }
    dueNext.sort((a, b) => a.at.compareTo(b.at));

    final live = orders.where((o) => o.isLive).toList();
    return MedicationHandover(
      now: now,
      shiftStart: start,
      shiftName: MedicationSchedulerService.getShiftName(now),
      overdue: overdue,
      dueNow: dueNow,
      missed: missed,
      notGiven: notGiven,
      given: given,
      reassessments: reassessments,
      dueNext: dueNext,
      onHold: [
        for (final o in live)
          if (o.isOnHold && o.schedule.kind != ScheduleKind.continuous) o,
      ],
      infusions: [
        for (final o in live)
          if (o.schedule.kind == ScheduleKind.continuous) o,
      ],
    );
  }

  static final _time = DateFormat('HH:mm');
  static final _dayTime = DateFormat('d MMM HH:mm');

  /// "08:00", or "7 Oct 22:00" when it was not today.
  String timeOf(DateTime t) =>
      t.year == now.year && t.month == now.month && t.day == now.day ? _time.format(t) : _dayTime.format(t);

  static String doseOf(MedicationOrder o) =>
      [o.medicationName, '${o.dose} ${o.unit}'.trim(), o.route].where((s) => s.trim().isNotEmpty).join(' ');

  static String recordDose(MedicationAdministrationRecord r) =>
      [r.medicationName ?? 'Dose', r.doseGiven, r.administeredDoseUnit, r.routeUsed]
          .whereType<String>()
          .where((s) => s.trim().isNotEmpty)
          .join(' ');

  /// What an infusion is doing: "running at 5 mL/hr", "paused (was 10
  /// mL/hr)".
  static String infusionStatus(MedicationOrder o) {
    final s = o.infusionState;
    if (s?.status == 'running') return 'running at ${s?.currentRate ?? o.schedule.infusionRate ?? '?'}';
    if (s?.status == 'paused' || o.isOnHold) {
      return s?.pausedAtRate == null ? 'paused' : 'paused (was ${s!.pausedAtRate})';
    }
    return 'not started';
  }

  /// The handover as text, to paste into a note or a message.
  String toPlainText() {
    final lines = <String>['Medication handover - $shiftName shift, from ${timeOf(shiftStart)} to ${timeOf(now)}'];
    void section(String title, Iterable<String> items) {
      final list = items.toList();
      if (list.isEmpty) return;
      lines
        ..add('')
        ..add('$title (${list.length})')
        ..addAll(list.map((i) => '- $i'));
    }

    section('Overdue', overdue.map((s) => '${doseOf(s.order)} due ${timeOf(s.scheduledTime)}'));
    section('Due now', dueNow.map((s) => '${doseOf(s.order)} due ${timeOf(s.scheduledTime)}'));
    section('Missed', missed.map((s) => '${doseOf(s.order)} due ${timeOf(s.scheduledTime)}'));
    section('Not given this shift', notGiven.map((r) {
      final why = r.reasonNotGiven?.trim();
      return '${recordDose(r)} ${r.status.displayName.toLowerCase()} at ${timeOf(r.administeredTime ?? r.createdAt)}'
          '${why == null || why.isEmpty ? '' : ': $why'}';
    }));
    section('PRN reassessment', reassessments.map((r) {
      final due = r.reassessDueAt!;
      return '${recordDose(r)} given ${timeOf(r.administeredTime ?? r.createdAt)}'
          '${r.prnReason == null ? '' : ' for ${r.prnReason}'}, '
          '${due.isAfter(now) ? 'reassess at' : 'reassessment due since'} ${timeOf(due)}';
    }));
    section('Given this shift', given.map((r) {
      final prn = r.prnReason == null ? '' : ' (PRN for ${r.prnReason})';
      return '${recordDose(r)} at ${timeOf(r.administeredTime ?? r.createdAt)}$prn';
    }));
    section('Due in the next 6 hours', dueNext.map((d) => '${doseOf(d.order)} at ${timeOf(d.at)}'));
    section('Infusions', infusions.map((o) => '${o.medicationName}: ${infusionStatus(o)}'));
    section('On hold', onHold.map(doseOf));
    if (isEmpty) lines.add('Nothing outstanding.');
    return lines.join('\n');
  }
}
