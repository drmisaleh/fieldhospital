import 'package:collection/collection.dart';

import 'fluid_calculators.dart';
import 'fluid_record.dart';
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

/// A replacement dose (docs/fluid-therapy-design.md §6.1): the losses charted
/// in the window before it is due, and the volume to give for them. The
/// window runs from the previous dose (exclusive) to this one (inclusive),
/// so a loss is replaced once.
class ReplacementDose {
  final DoseOccurrence occurrence;
  final FluidCategory output;
  final DateTime windowFrom;
  final DateTime windowTo;
  final double lostMl;
  final double ratio;

  const ReplacementDose({
    required this.occurrence,
    required this.output,
    required this.windowFrom,
    required this.windowTo,
    required this.lostMl,
    required this.ratio,
  });

  double get volumeMl => lostMl * ratio;

  bool isDue(DateTime now) => !windowTo.isAfter(now);

  /// A fluid given every few hours for the losses charted since the last dose.
  static bool isReplacementOrder(MedicationOrder order) =>
      order.therapyCategory != TherapyCategory.medication &&
      order.fluidProfile?.purpose == FluidPurpose.replacement &&
      order.schedule.kind == ScheduleKind.fixedInterval;

  /// The losses [order] replaces, or null when it doesn't say.
  static FluidCategory? outputOf(MedicationOrder order) =>
      FluidCategory.values.firstWhereOrNull((c) => c.name == order.fluidProfile?.replaceOutput);

  static int windowHoursOf(MedicationOrder order) =>
      order.fluidProfile?.replacementWindowHours ?? order.schedule.intervalHours ?? 4;

  /// The dose [order] gives at [occurrence], from the losses in [records].
  static ReplacementDose? forOccurrence(
    MedicationOrder order,
    DoseOccurrence occurrence,
    List<FluidRecord> records,
  ) {
    final output = outputOf(order);
    if (output == null) return null;
    final hours = windowHoursOf(order);
    final to = occurrence.scheduledDateTime;
    return ReplacementDose(
      occurrence: occurrence,
      output: output,
      windowFrom: to.subtract(Duration(hours: hours)),
      windowTo: to,
      lostMl: FluidCalc.replacementVolumeMl(records, output: output, hours: hours, until: to),
      ratio: order.fluidProfile?.replacementRatio ?? 1,
    );
  }

  /// The earliest dose of [order] still to give, or null when none is.
  static ReplacementDose? next(
    MedicationOrder order,
    Iterable<DoseOccurrence> occurrences,
    List<FluidRecord> records,
  ) {
    final pending = occurrences
        .where((o) =>
            o.medicationOrderId == order.id &&
            o.administrationEventId == null &&
            (o.status == DoseOccurrenceStatus.scheduled || o.status == DoseOccurrenceStatus.due))
        .sorted((a, b) => a.scheduledDateTime.compareTo(b.scheduledDateTime));
    return pending.isEmpty ? null : forOccurrence(order, pending.first, records);
  }
}

/// Albumin at the bedside (docs/fluid-therapy-design.md §5.3): each dose
/// records the batch it came from, and the concentrated solutions (20-25%),
/// which draw fluid into the circulation, prompt for vitals.
class AlbuminDose {
  AlbuminDose._();

  static final RegExp _percent = RegExp(r'(\d+(?:\.\d+)?)\s*%');

  static bool isAlbumin(MedicationOrder order) =>
      order.therapyCategory != TherapyCategory.medication && order.fluidProfile?.fluidClass == FluidClass.albumin;

  /// The albumin's strength: as prescribed, else read from its name.
  static double? concentrationPercentOf(MedicationOrder order) {
    final stored = order.fluidProfile?.concentrationPercent;
    if (stored != null) return stored;
    final match = _percent.firstMatch(order.fluidProfile?.productId ?? order.medicationName);
    return match != null ? double.tryParse(match.group(1)!) : null;
  }

  /// 20% and 25% albumin: record MAP and heart rate when it is done.
  static bool needsVitals(MedicationOrder order) =>
      isAlbumin(order) && (concentrationPercentOf(order) ?? 0) >= 20;

  /// [mar] gives albumin without its batch - which the database refuses
  /// (20260911220000). A bolus's completion follows a start that has it.
  static bool missingBatch(MedicationOrder order, MedicationAdministrationRecord mar) =>
      isAlbumin(order) &&
      mar.status.countsAsAdministered &&
      mar.eventType != BolusProgress.completeEvent &&
      (mar.lotNumber == null || mar.lotNumber!.trim().isEmpty);
}
