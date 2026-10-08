import 'clinical_service.dart';

// How long outpatients wait, from times every visit already records: the
// arrival (its timestamp once checked in), when it was ready for the doctor
// (readyAt), when the doctor called it in (consultStartedAt) and when it was
// signed off (dischargeDateTime). Epic reports door-to-provider and visit
// length from the same stamps. Pure, so the board and its tests share it.

/// One interval across a set of visits: how many had it, the median, and
/// the time nine in ten were within.
class OpdWaitStat {
  final int count;
  final Duration? median;
  final Duration? p90;

  const OpdWaitStat({required this.count, this.median, this.p90});

  /// Over [durations], by nearest rank; negative ones (a clock set wrong, a
  /// visit sent back to the queue and called again) are left out.
  factory OpdWaitStat.of(Iterable<Duration> durations) {
    final sorted = durations.where((d) => !d.isNegative).toList()..sort();
    if (sorted.isEmpty) return const OpdWaitStat(count: 0);
    Duration rank(double p) => sorted[(p * sorted.length).ceil().clamp(1, sorted.length) - 1];
    return OpdWaitStat(count: sorted.length, median: rank(0.5), p90: rank(0.9));
  }
}

class OpdWaitReport {
  /// Checked in: walk-ins and bookings that arrived.
  final int arrived;

  /// Called in by a clinician.
  final int seen;
  final int signedOff;

  /// Arrived, then cancelled before anyone saw them.
  final int leftUnseen;

  /// Booked and never came.
  final int missed;

  /// Arrival to ready for the doctor (rooming).
  final OpdWaitStat toReady;

  /// Arrival to called in: the wait the patient feels.
  final OpdWaitStat toDoctor;

  /// Called in to signed off.
  final OpdWaitStat withDoctor;

  /// Arrival to signed off: the whole visit.
  final OpdWaitStat total;

  const OpdWaitReport({
    required this.arrived,
    required this.seen,
    required this.signedOff,
    required this.leftUnseen,
    required this.missed,
    required this.toReady,
    required this.toDoctor,
    required this.withDoctor,
    required this.total,
  });

  /// The report over the outpatient [visits] given; anything else is left
  /// out.
  factory OpdWaitReport.of(Iterable<ClinicalService> visits) {
    // A visit opened in error did not happen, and is not counted at all.
    final opd = visits
        .where((v) => v.type == ServiceType.opd && v.cancelReason != 'Opened in error')
        .toList();
    final arrived = opd.where((v) => v.isAdmissionScheduled != true && v.isNoShow != true).toList();
    final seen = arrived.where((v) => v.consultStartedAt != null).toList();
    final signedOff = arrived.where((v) => v.dischargeDateTime != null).toList();
    return OpdWaitReport(
      arrived: arrived.length,
      seen: seen.length,
      signedOff: signedOff.length,
      leftUnseen: arrived.where((v) => v.cancelledAt != null && v.consultStartedAt == null).length,
      // Every booking that was missed, closed since or not: closing a
      // no-show clears is_no_show, and the count used to shrink with it.
      missed: opd
          .where((v) => v.isAdmissionScheduled == true && (v.isNoShow == true || v.noShowAt != null))
          .length,
      toReady: OpdWaitStat.of([
        for (final v in arrived)
          if (v.readyAt != null) v.readyAt!.difference(v.timestamp),
      ]),
      toDoctor: OpdWaitStat.of([for (final v in seen) v.consultStartedAt!.difference(v.timestamp)]),
      withDoctor: OpdWaitStat.of([
        for (final v in signedOff)
          if (v.consultStartedAt != null) v.dischargeDateTime!.difference(v.consultStartedAt!),
      ]),
      total: OpdWaitStat.of([for (final v in signedOff) v.dischargeDateTime!.difference(v.timestamp)]),
    );
  }
}
