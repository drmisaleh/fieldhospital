import 'package:collection/collection.dart';

import '../../app/utils/app_datetime_utils.dart';
import 'medication_models.dart';

// A blood unit at the bedside (docs/fluid-therapy-design.md §5.1): a second
// nurse's check and baseline vitals, then the start; a check at 15 minutes;
// then completion vitals with the volume given - or, at any point, a
// reaction, which stops the unit. The start, completion and reaction are MAR
// records; the vitals at each step are transfusion observations.

/// The MAR event types of a blood unit.
class TransfusionEvent {
  TransfusionEvent._();

  static const String start = 'transfusionStart';
  static const String complete = 'transfusionComplete';
  static const String reaction = 'reaction';
}

enum TransfusionTimepoint {
  baseline,
  fifteenMinutes,
  completion,
  reaction;

  String get displayName {
    switch (this) {
      case TransfusionTimepoint.baseline:
        return 'Baseline';
      case TransfusionTimepoint.fifteenMinutes:
        return '15-minute check';
      case TransfusionTimepoint.completion:
        return 'Completion';
      case TransfusionTimepoint.reaction:
        return 'Reaction';
    }
  }

  static TransfusionTimepoint fromString(String? value) =>
      TransfusionTimepoint.values.firstWhereOrNull((t) => t.name == value) ??
      TransfusionTimepoint.baseline;
}

enum TransfusionReactionType {
  febrile,
  allergic,
  anaphylaxis,
  taco,
  trali,
  haemolytic,
  other;

  String get displayName {
    switch (this) {
      case TransfusionReactionType.febrile:
        return 'Febrile (non-haemolytic)';
      case TransfusionReactionType.allergic:
        return 'Allergic (urticaria, itch)';
      case TransfusionReactionType.anaphylaxis:
        return 'Anaphylaxis';
      case TransfusionReactionType.taco:
        return 'TACO (circulatory overload)';
      case TransfusionReactionType.trali:
        return 'TRALI (lung injury)';
      case TransfusionReactionType.haemolytic:
        return 'Acute haemolytic';
      case TransfusionReactionType.other:
        return 'Other';
    }
  }

  static TransfusionReactionType fromString(String? value) =>
      TransfusionReactionType.values.firstWhereOrNull((t) => t.name == value) ??
      TransfusionReactionType.other;
}

/// What was seen and done when a unit was stopped for a reaction.
class TransfusionReaction {
  final TransfusionReactionType type;
  final String? symptoms;
  final String? actionsTaken;

  const TransfusionReaction({required this.type, this.symptoms, this.actionsTaken});

  Map<String, dynamic> toMap() => {
        'type': type.name,
        if (symptoms != null) 'symptoms': symptoms,
        if (actionsTaken != null) 'actionsTaken': actionsTaken,
      };

  static TransfusionReaction? tryFromMap(Object? value) {
    if (value is! Map) return null;
    return TransfusionReaction(
      type: TransfusionReactionType.fromString(value['type']?.toString()),
      symptoms: value['symptoms']?.toString(),
      actionsTaken: value['actionsTaken']?.toString(),
    );
  }
}

/// The vitals taken at one point of one unit - [administrationId] is the
/// unit's start on the MAR - and, for a reaction, what it was.
class TransfusionObservation {
  final String id;
  final String patientId;
  final String encounterId;
  final String medicationOrderId;
  final String? administrationId;
  /// What was typed at the bedside. Historical: [bloodUnitId] is the
  /// referent from 20260916700000 on.
  final String? unitNumber;

  /// The bag itself. Null only on observations that predate the registry.
  final String? bloodUnitId;
  final TransfusionTimepoint timepoint;
  final DateTime observedAt;
  final String? vitalsId;
  final String? recordedById;
  final TransfusionReaction? reaction;
  final String? notes;
  final DateTime? createdAt;

  const TransfusionObservation({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.medicationOrderId,
    this.administrationId,
    this.unitNumber,
    this.bloodUnitId,
    required this.timepoint,
    required this.observedAt,
    this.vitalsId,
    this.recordedById,
    this.reaction,
    this.notes,
    this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'patientId': patientId,
        'encounterId': encounterId,
        'medicationOrderId': medicationOrderId,
        'administrationId': administrationId,
        'unitNumber': unitNumber,
        'bloodUnitId': bloodUnitId,
        'timepoint': timepoint.name,
        'observedAt': AppDateTimeUtils.toUtcIsoRequired(observedAt),
        'vitalsId': vitalsId,
        'recordedById': recordedById,
        'reaction': reaction?.toMap(),
        'notes': notes,
        'createdAt': AppDateTimeUtils.toUtcIso(createdAt),
      };

  factory TransfusionObservation.fromMap(Map<String, dynamic> map, {String? docId}) {
    return TransfusionObservation(
      id: docId ?? map['id']?.toString() ?? '',
      patientId: map['patientId']?.toString() ?? '',
      encounterId: map['encounterId']?.toString() ?? '',
      medicationOrderId: map['medicationOrderId']?.toString() ?? '',
      administrationId: map['administrationId']?.toString(),
      unitNumber: map['unitNumber']?.toString(),
      bloodUnitId: map['bloodUnitId']?.toString(),
      timepoint: TransfusionTimepoint.fromString(map['timepoint']?.toString()),
      observedAt: AppDateTimeUtils.parseToLocalRequired(map['observedAt']),
      vitalsId: map['vitalsId']?.toString(),
      recordedById: map['recordedById']?.toString(),
      reaction: TransfusionReaction.tryFromMap(map['reaction']),
      notes: map['notes']?.toString(),
      createdAt: AppDateTimeUtils.parseToLocal(map['createdAt']),
    );
  }

  TransfusionObservation copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    String? administrationId,
    String? vitalsId,
    DateTime? createdAt,
  }) {
    return TransfusionObservation(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      medicationOrderId: medicationOrderId,
      administrationId: administrationId ?? this.administrationId,
      unitNumber: unitNumber,
      timepoint: timepoint,
      observedAt: observedAt,
      vitalsId: vitalsId ?? this.vitalsId,
      recordedById: recordedById,
      reaction: reaction,
      notes: notes,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// One blood unit: its start, its end (completed or stopped for a reaction)
/// and its 15-minute check.
class TransfusionUnit {
  /// The check is due this long after the start ...
  static const Duration checkAfter = Duration(minutes: 15);

  /// ... and overdue this long after that.
  static const Duration checkGrace = Duration(minutes: 5);

  final String unitNumber;
  final MedicationAdministrationRecord start;
  final MedicationAdministrationRecord? end;
  final TransfusionObservation? fifteenMinuteCheck;

  const TransfusionUnit({
    required this.unitNumber,
    required this.start,
    this.end,
    this.fifteenMinuteCheck,
  });

  DateTime get startedAt => start.administeredTime ?? start.createdAt;
  DateTime? get endedAt => end == null ? null : (end!.administeredTime ?? end!.createdAt);

  bool get isRunning => end == null;
  bool get hadReaction => end?.eventType == TransfusionEvent.reaction;

  DateTime get checkDueAt => startedAt.add(checkAfter);

  bool isCheckDue(DateTime now) => isRunning && fifteenMinuteCheck == null && !now.isBefore(checkDueAt);

  bool isCheckOverdue(DateTime now) =>
      isRunning && fifteenMinuteCheck == null && now.isAfter(checkDueAt.add(checkGrace));

  Duration runTime(DateTime now) => (endedAt ?? now).difference(startedAt);

  bool isOverTime(DateTime now, int maxMinutes) => runTime(now).inMinutes > maxMinutes;
}

/// Where a blood order stands: its units, and whether another may start.
/// Worked out from the order's MAR records and observations; nothing here is
/// stored.
class TransfusionProgress {
  final List<TransfusionUnit> units;
  final int ordered;
  final int maxMinutes;

  const TransfusionProgress({required this.units, required this.ordered, required this.maxMinutes});

  TransfusionUnit? get running => units.firstWhereOrNull((u) => u.isRunning);
  int get done => units.where((u) => !u.isRunning).length;
  bool get hadReaction => units.any((u) => u.hadReaction);

  /// Every unit ordered has been completed or stopped.
  bool get isFinished => done >= ordered;

  /// The next unit may start: none running, units left, and no reaction on
  /// this order (a doctor reviews first).
  bool get canStart => running == null && done < ordered && !hadReaction;

  /// A blood order, given unit by unit.
  static bool isTransfusionOrder(MedicationOrder order) =>
      order.therapyCategory == TherapyCategory.bloodProduct && order.schedule.kind == ScheduleKind.oneTime;

  static TransfusionProgress of(
    MedicationOrder order,
    Iterable<MedicationAdministrationRecord> administrations, [
    Iterable<TransfusionObservation> observations = const [],
  ]) {
    final records = administrations
        .where((m) => m.medicationOrderId == order.id && m.status.countsAsAdministered)
        .where((m) =>
            m.eventType == TransfusionEvent.start ||
            m.eventType == TransfusionEvent.complete ||
            m.eventType == TransfusionEvent.reaction)
        .sorted((a, b) => (a.administeredTime ?? a.createdAt).compareTo(b.administeredTime ?? b.createdAt));
    final starts = <MedicationAdministrationRecord>[];
    final ends = <String, MedicationAdministrationRecord>{}; // start id -> end
    for (final m in records) {
      if (m.eventType == TransfusionEvent.start) {
        starts.add(m);
        continue;
      }
      final open = starts.where((s) => !ends.containsKey(s.id));
      final match = open.firstWhereOrNull((s) => s.bloodUnitNumber != null && s.bloodUnitNumber == m.bloodUnitNumber) ??
          open.lastOrNull;
      if (match != null) ends[match.id] = m;
    }
    final checks = {
      for (final o in observations)
        if (o.timepoint == TransfusionTimepoint.fifteenMinutes && o.administrationId != null) o.administrationId!: o,
    };
    final blood = order.fluidProfile?.blood;
    return TransfusionProgress(
      units: [
        for (final (i, s) in starts.indexed)
          TransfusionUnit(
            unitNumber: s.bloodUnitNumber ?? 'Unit ${i + 1}',
            start: s,
            end: ends[s.id],
            fifteenMinuteCheck: checks[s.id],
          ),
      ],
      ordered: blood?.units ?? 1,
      maxMinutes: blood?.maxDurationMinutes ?? 240,
    );
  }

  /// The units of each component given so far (completed or stopped) across
  /// [orders] - the running ratio in a massive transfusion.
  static Map<BloodComponent, int> unitsGiven(
    Iterable<MedicationOrder> orders,
    Iterable<MedicationAdministrationRecord> administrations,
  ) {
    final tally = <BloodComponent, int>{};
    for (final order in orders.where(isTransfusionOrder)) {
      final component = order.fluidProfile?.blood?.component;
      if (component == null) continue;
      final done = of(order, administrations).done;
      if (done > 0) tally[component] = (tally[component] ?? 0) + done;
    }
    return tally;
  }
}
