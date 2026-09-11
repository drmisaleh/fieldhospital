import 'medication_models.dart';

// Where a fluid stands at the bedside (docs/fluid-therapy-design.md §6):
// how much of the current bag has run in and when it will run out, and how
// far a bolus has got. Worked out from the order and its MAR records; nothing
// here is stored.

/// The current bag of a running or paused continuous fluid.
class BagProgress {
  /// Warn this long before a bag runs out.
  static const Duration dueSoon = Duration(minutes: 30);

  final double bagVolumeMl;
  final double infusedMl;
  final double? rateMlPerHr; // null unless running at a rate with a volume
  final DateTime? emptyAt; // null unless running

  const BagProgress({
    required this.bagVolumeMl,
    required this.infusedMl,
    this.rateMlPerHr,
    this.emptyAt,
  });

  double get remainingMl => bagVolumeMl - infusedMl;

  /// Share of the bag run in, 0..1.
  double get fraction => bagVolumeMl <= 0 ? 0 : (infusedMl / bagVolumeMl).clamp(0, 1).toDouble();

  bool get isEmpty => remainingMl <= 0;

  bool isDueSoon(DateTime now) {
    final at = emptyAt;
    return !isEmpty && at != null && !at.isAfter(now.add(dueSoon));
  }

  /// The bag of [order] at [now], or null when the order isn't a running or
  /// paused infusion whose bag is known (bags are tracked from the first
  /// start or bag change after 20260911190000).
  static BagProgress? of(MedicationOrder order, DateTime now) {
    final state = order.infusionState;
    if (order.schedule.kind != ScheduleKind.continuous || state == null) return null;
    if (state.status != 'running' && state.status != 'paused') return null;
    final bag = state.bagVolumeMl;
    final infused = state.bagInfusedAt(now);
    if (bag == null || infused == null) return null;
    final rate = state.status == 'running' ? state.rateMlPerHr : null;
    final remaining = bag - infused;
    return BagProgress(
      bagVolumeMl: bag,
      infusedMl: infused,
      rateMlPerHr: rate,
      emptyAt: rate != null && rate > 0
          ? now.add(Duration(milliseconds: (remaining / rate * Duration.millisecondsPerHour).round()))
          : null,
    );
  }
}

/// How far a fluid bolus has got. A bolus is started, then completed with
/// the volume actually given; only the completion counts as a dose, both
/// for the fluid balance and for the order's course, which ends when the
/// first bolus and any repeats allowed ("may repeat x2") are done.
class BolusProgress {
  static const String startEvent = 'bolusStart';
  static const String completeEvent = 'bolusComplete';

  /// The start of the bolus now running, if one is.
  final MedicationAdministrationRecord? runningStart;
  final int completed;
  final int allowed;

  const BolusProgress({this.runningStart, required this.completed, required this.allowed});

  bool get isRunning => runningStart != null;
  bool get isFinished => completed >= allowed;
  bool get canStart => !isRunning && !isFinished;
  int get repeatsLeft => (allowed - completed).clamp(0, allowed);

  /// A one-off fluid bolus or albumin/colloid dose, given over minutes.
  static bool isBolusOrder(MedicationOrder order) {
    final purpose = order.fluidProfile?.purpose;
    return order.therapyCategory != TherapyCategory.medication &&
        order.schedule.kind == ScheduleKind.oneTime &&
        (purpose == FluidPurpose.bolus || purpose == FluidPurpose.volumeExpansion);
  }

  static BolusProgress of(
    MedicationOrder order,
    Iterable<MedicationAdministrationRecord> administrations,
  ) {
    final records = administrations
        .where((m) => m.medicationOrderId == order.id && m.status.countsAsAdministered)
        .toList()
      ..sort((a, b) => (a.administeredTime ?? a.createdAt).compareTo(b.administeredTime ?? b.createdAt));
    MedicationAdministrationRecord? open;
    var completed = 0;
    for (final m in records) {
      if (m.eventType == startEvent) {
        open = m;
      } else {
        completed++;
        open = null;
      }
    }
    return BolusProgress(
      runningStart: open,
      completed: completed,
      allowed: 1 + (order.fluidProfile?.maxRepeats ?? 0),
    );
  }
}
