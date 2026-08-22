import 'clinical_action_models.dart';

/// Sentinel used by [MedicationOrder.copyWith] to distinguish "field not
/// passed, keep existing value" from "field explicitly passed as null,
/// clear it" for fields where clearing is meaningful (e.g. currentInfusionRate
/// must be nullable-out when an infusion stops, unlike the ordinary
/// `x ?? this.x` copyWith pattern which can never null out a field).
const Object _unset = Object();

enum MedicationScheduleType {
  scheduled,
  prn,
  stat,
  continuous;

  String get displayName {
    switch (this) {
      case MedicationScheduleType.scheduled:
        return 'Scheduled';
      case MedicationScheduleType.prn:
        return 'PRN (As Needed)';
      case MedicationScheduleType.stat:
        return 'STAT (Immediate)';
      case MedicationScheduleType.continuous:
        return 'Continuous Infusion';
    }
  }

  static MedicationScheduleType fromString(String? value) {
    if (value == null) return MedicationScheduleType.scheduled;
    final lower = value.toLowerCase();
    for (final type in MedicationScheduleType.values) {
      if (type.name.toLowerCase() == lower ||
          type.displayName.toLowerCase() == lower) {
        return type;
      }
    }
    return MedicationScheduleType.scheduled;
  }
}

enum ScheduleKind {
  fixedInterval,
  fixedTimes,
  daily,
  weekly,
  oneTime,
  prn,
  continuous;

  String get displayName {
    switch (this) {
      case ScheduleKind.fixedInterval:
        return 'Fixed Interval';
      case ScheduleKind.fixedTimes:
        return 'Fixed Clock Times';
      case ScheduleKind.daily:
        return 'Daily Schedule';
      case ScheduleKind.weekly:
        return 'Weekly Schedule';
      case ScheduleKind.oneTime:
        return 'One-Time / STAT';
      case ScheduleKind.prn:
        return 'PRN (As Needed)';
      case ScheduleKind.continuous:
        return 'Continuous Infusion';
    }
  }

  static ScheduleKind fromString(String? value) {
    if (value == null) return ScheduleKind.fixedInterval;
    final lower = value.toLowerCase().replaceAll(' ', '').replaceAll('-', '');
    for (final kind in ScheduleKind.values) {
      if (kind.name.toLowerCase() == lower) return kind;
    }
    return ScheduleKind.fixedInterval;
  }
}

class MedicationSchedule {
  final ScheduleKind kind;
  final int? intervalHours; // e.g. 4, 6, 8, 12, 24
  final List<String>? clockTimes; // e.g. ["08:00", "14:00", "20:00"]
  final int? timesPerDay; // e.g. 1, 2, 3
  final List<int>? daysOfWeek; // 1 = Monday .. 7 = Sunday
  final int? minIntervalMinutes; // e.g. 240 for Q4H PRN
  final int? maxDosesPer24h; // e.g. 4 — explicit dose-count ceiling, independent of the amount ceiling below
  final num? maxDoseAmountPer24h; // e.g. 4 (grams) — cumulative amount ceiling, in maxDoseUnit
  final String? maxDoseUnit; // e.g. "g" — unit maxDoseAmountPer24h is expressed in
  final String? prnIndication; // e.g. "Pain"
  final String? infusionRate; // e.g. "10 mL/hr"
  final String? concentration; // e.g. "100 units / 100 mL"
  final String? carrierFluid; // e.g. "50 mL D5W"
  final String? dosingUnit; // e.g. "mcg/kg/min", "mL/hr", "units/hr"
  final String? titrationTarget; // e.g. "Maintain MAP > 65 mmHg"
  final String? minInfusionRate; // e.g. "2 mL/hr"
  final String? maxInfusionRate; // e.g. "30 mL/hr"

  MedicationSchedule({
    required this.kind,
    this.intervalHours,
    this.clockTimes,
    this.timesPerDay,
    this.daysOfWeek,
    this.minIntervalMinutes,
    this.maxDosesPer24h,
    this.maxDoseAmountPer24h,
    this.maxDoseUnit,
    this.prnIndication,
    this.infusionRate,
    this.concentration,
    this.carrierFluid,
    this.dosingUnit,
    this.titrationTarget,
    this.minInfusionRate,
    this.maxInfusionRate,
  });

  Map<String, dynamic> toMap() {
    return {
      'kind': kind.name,
      'intervalHours': intervalHours,
      'clockTimes': clockTimes,
      'timesPerDay': timesPerDay,
      'daysOfWeek': daysOfWeek,
      'minIntervalMinutes': minIntervalMinutes,
      'maxDosesPer24h': maxDosesPer24h,
      'maxDoseAmountPer24h': maxDoseAmountPer24h,
      'maxDoseUnit': maxDoseUnit,
      'prnIndication': prnIndication,
      'infusionRate': infusionRate,
      'concentration': concentration,
      'carrierFluid': carrierFluid,
      'dosingUnit': dosingUnit,
      'titrationTarget': titrationTarget,
      'minInfusionRate': minInfusionRate,
      'maxInfusionRate': maxInfusionRate,
    };
  }

  factory MedicationSchedule.fromMap(Map<String, dynamic>? map) {
    if (map == null) {
      return MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24);
    }
    return MedicationSchedule(
      kind: ScheduleKind.fromString(map['kind']),
      intervalHours: map['intervalHours'] as int?,
      clockTimes: (map['clockTimes'] as List?)?.map((e) => e.toString()).toList(),
      timesPerDay: map['timesPerDay'] as int?,
      daysOfWeek: (map['daysOfWeek'] as List?)?.map((e) => (e as num).toInt()).toList(),
      minIntervalMinutes: map['minIntervalMinutes'] as int?,
      maxDosesPer24h: map['maxDosesPer24h'] as int?,
      maxDoseAmountPer24h: map['maxDoseAmountPer24h'] as num?,
      maxDoseUnit: map['maxDoseUnit']?.toString(),
      prnIndication: map['prnIndication']?.toString(),
      infusionRate: map['infusionRate']?.toString(),
      concentration: map['concentration']?.toString(),
      carrierFluid: map['carrierFluid']?.toString(),
      dosingUnit: map['dosingUnit']?.toString(),
      titrationTarget: map['titrationTarget']?.toString(),
      minInfusionRate: map['minInfusionRate']?.toString(),
      maxInfusionRate: map['maxInfusionRate']?.toString(),
    );
  }

  factory MedicationSchedule.fromLegacyFrequency(
    String frequency,
    MedicationScheduleType scheduleType, {
    int? minIntervalMinutes,
    // Legacy free-text display string (e.g. "4 g / 24 hours"). No longer
    // parsed for enforcement — use maxDosesPer24h / maxDoseAmountPer24h
    // + maxDoseUnit instead, which the caller must supply explicitly.
    String? maxDailyDose,
    int? maxDosesPer24h,
    num? maxDoseAmountPer24h,
    String? maxDoseUnit,
    String? infusionRate,
    String? concentration,
    String? carrierFluid,
    String? dosingUnit,
    String? titrationTarget,
    String? minInfusionRate,
    String? maxInfusionRate,
  }) {
    if (scheduleType == MedicationScheduleType.stat || frequency.toUpperCase() == 'STAT') {
      return MedicationSchedule(kind: ScheduleKind.oneTime);
    }
    if (scheduleType == MedicationScheduleType.continuous || frequency.toUpperCase() == 'CONTINUOUS') {
      return MedicationSchedule(
        kind: ScheduleKind.continuous,
        infusionRate: infusionRate,
        concentration: concentration,
        carrierFluid: carrierFluid,
        dosingUnit: dosingUnit,
        titrationTarget: titrationTarget,
        minInfusionRate: minInfusionRate,
        maxInfusionRate: maxInfusionRate,
      );
    }
    if (scheduleType == MedicationScheduleType.prn || frequency.toUpperCase().contains('PRN')) {
      // Only fall back to a default dose-count cap of 4/24h when the caller
      // supplied NEITHER an explicit dose-count cap NOR a cumulative-amount
      // cap — i.e. this order has no configured PRN safety limit at all.
      // Never derive a dose count from a mass string (e.g. "30 mg / 24h"
      // must never become "30 doses/24h").
      final hasStructuredCap = maxDosesPer24h != null || maxDoseAmountPer24h != null;
      return MedicationSchedule(
        kind: ScheduleKind.prn,
        minIntervalMinutes: minIntervalMinutes ?? 240,
        maxDosesPer24h: maxDosesPer24h ?? (hasStructuredCap ? null : 4),
        maxDoseAmountPer24h: maxDoseAmountPer24h,
        maxDoseUnit: maxDoseUnit,
        prnIndication: 'As needed',
      );
    }

    final upper = frequency.toUpperCase().trim();
    if (upper == 'QHS' || upper.contains('BEDTIME')) return MedicationSchedule(kind: ScheduleKind.daily, timesPerDay: 1, clockTimes: ['21:00']);
    if (upper.contains('Q4H')) return MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 4);
    if (upper.contains('Q6H')) return MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 6);
    if (upper.contains('Q8H')) return MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8);
    if (upper.contains('Q12H') || upper == 'BID') return MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 12);
    if (upper == 'TID') return MedicationSchedule(kind: ScheduleKind.daily, timesPerDay: 3, clockTimes: ['08:00', '14:00', '20:00']);
    if (upper == 'QID') return MedicationSchedule(kind: ScheduleKind.daily, timesPerDay: 4, clockTimes: ['08:00', '12:00', '16:00', '20:00']);
    if (upper == 'QD' || upper == 'Q24H' || upper == 'DAILY' || upper == 'ONCE') return MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24);
    if (upper == 'QOD' || upper.contains('48H') || upper.contains('OTHER DAY')) return MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 48);
    if (upper == 'Q72H' || upper.contains('72H') || upper.contains('3 DAYS')) return MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 72);
    if (upper == 'QWEEKLY' || upper.contains('ONCE WEEKLY') || upper == 'WEEKLY') return MedicationSchedule(kind: ScheduleKind.weekly, daysOfWeek: [1], clockTimes: ['08:00']);
    if (upper == 'BIW' || upper.contains('TWICE WEEKLY')) return MedicationSchedule(kind: ScheduleKind.weekly, daysOfWeek: [1, 4], clockTimes: ['08:00']);
    if (upper == 'TIW' || upper.contains('3 TIMES A WEEK') || upper.contains('THRICE WEEKLY')) return MedicationSchedule(kind: ScheduleKind.weekly, daysOfWeek: [1, 3, 5], clockTimes: ['08:00']);

    return MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24);
  }
}

enum CourseKind {
  duration,
  endDate,
  doseCount,
  untilDiscontinued,
  singleDose;

  String get displayName {
    switch (this) {
      case CourseKind.duration:
        return 'Fixed Duration';
      case CourseKind.endDate:
        return 'Until End Date';
      case CourseKind.doseCount:
        return 'Fixed Dose Count';
      case CourseKind.untilDiscontinued:
        return 'Until Discontinued';
      case CourseKind.singleDose:
        return 'Single Dose';
    }
  }

  static CourseKind fromString(String? value) {
    if (value == null) return CourseKind.duration;
    final lower = value.toLowerCase().replaceAll(' ', '').replaceAll('-', '');
    for (final kind in CourseKind.values) {
      if (kind.name.toLowerCase() == lower) return kind;
    }
    return CourseKind.duration;
  }
}

class MedicationCourse {
  final CourseKind kind;
  final int? durationDays;
  final int? durationHours;
  final DateTime? endDateTime;
  final int? maxDoseCount;

  MedicationCourse({
    required this.kind,
    this.durationDays,
    this.durationHours,
    this.endDateTime,
    this.maxDoseCount,
  });

  Map<String, dynamic> toMap() {
    return {
      'kind': kind.name,
      'durationDays': durationDays,
      'durationHours': durationHours,
      'endDateTime': endDateTime?.toIso8601String(),
      'maxDoseCount': maxDoseCount,
    };
  }

  factory MedicationCourse.fromMap(Map<String, dynamic>? map) {
    if (map == null) return MedicationCourse(kind: CourseKind.untilDiscontinued);
    return MedicationCourse(
      kind: CourseKind.fromString(map['kind']),
      durationDays: map['durationDays'] as int?,
      durationHours: map['durationHours'] as int?,
      endDateTime: map['endDateTime'] != null ? DateTime.parse(map['endDateTime']) : null,
      maxDoseCount: map['maxDoseCount'] as int?,
    );
  }

  factory MedicationCourse.fromLegacyDuration(
    String? duration,
    MedicationScheduleType scheduleType,
    DateTime? stopAt,
  ) {
    if (scheduleType == MedicationScheduleType.stat) {
      return MedicationCourse(kind: CourseKind.singleDose);
    }
    if (stopAt != null) {
      return MedicationCourse(kind: CourseKind.endDate, endDateTime: stopAt);
    }
    if (duration != null && duration.isNotEmpty) {
      final lower = duration.toLowerCase();
      if (lower.contains('day')) {
        final match = RegExp(r'(\d+)').firstMatch(lower);
        if (match != null) {
          final days = int.tryParse(match.group(1)!);
          if (days != null) return MedicationCourse(kind: CourseKind.duration, durationDays: days);
        }
      } else if (lower.contains('dose')) {
        final match = RegExp(r'(\d+)').firstMatch(lower);
        if (match != null) {
          final doses = int.tryParse(match.group(1)!);
          if (doses != null) return MedicationCourse(kind: CourseKind.doseCount, maxDoseCount: doses);
        }
      }
    }
    return MedicationCourse(kind: CourseKind.untilDiscontinued);
  }
}

enum DoseOccurrenceStatus {
  scheduled,
  due,
  administered,
  held,
  refused,
  omitted,
  notGiven,
  cancelled,
  expired;

  String get displayName {
    switch (this) {
      case DoseOccurrenceStatus.scheduled:
        return 'Scheduled';
      case DoseOccurrenceStatus.due:
        return 'Due';
      case DoseOccurrenceStatus.administered:
        return 'Administered';
      case DoseOccurrenceStatus.held:
        return 'Held';
      case DoseOccurrenceStatus.refused:
        return 'Refused';
      case DoseOccurrenceStatus.omitted:
        return 'Omitted';
      case DoseOccurrenceStatus.notGiven:
        return 'Not Given';
      case DoseOccurrenceStatus.cancelled:
        return 'Cancelled';
      case DoseOccurrenceStatus.expired:
        return 'Expired';
    }
  }

  static DoseOccurrenceStatus fromString(String? value) {
    if (value == null) return DoseOccurrenceStatus.scheduled;
    final lower = value.toLowerCase().replaceAll(' ', '').replaceAll('_', '');
    for (final status in DoseOccurrenceStatus.values) {
      if (status.name.toLowerCase() == lower) return status;
    }
    return DoseOccurrenceStatus.scheduled;
  }
}

/// Distinct model representing a scheduled administration opportunity.
class DoseOccurrence {
  final String id; // Deterministic ID: ${medicationOrderId}_${scheduledDateTime.toUtc().millisecondsSinceEpoch}
  final String medicationOrderId;
  final String patientId;
  final String encounterId;
  final DateTime scheduledDateTime;
  final DoseOccurrenceStatus status;
  final String dose;
  final String doseUnit;
  final String route;
  final String? administrationEventId;
  final DateTime createdAt;
  final Map<String, dynamic>? metadata;

  DoseOccurrence({
    required this.id,
    required this.medicationOrderId,
    required this.patientId,
    required this.encounterId,
    required this.scheduledDateTime,
    this.status = DoseOccurrenceStatus.scheduled,
    required this.dose,
    required this.doseUnit,
    required this.route,
    this.administrationEventId,
    required this.createdAt,
    this.metadata,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'medicationOrderId': medicationOrderId,
      'patientId': patientId,
      'encounterId': encounterId,
      'scheduledDateTime': scheduledDateTime.toIso8601String(),
      'status': status.name,
      'dose': dose,
      'doseUnit': doseUnit,
      'route': route,
      'administrationEventId': administrationEventId,
      'createdAt': createdAt.toIso8601String(),
      'metadata': metadata,
    };
  }

  factory DoseOccurrence.fromMap(Map<String, dynamic> map, {String? docId}) {
    return DoseOccurrence(
      id: docId ?? map['id'] ?? '',
      medicationOrderId: map['medicationOrderId'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      scheduledDateTime: map['scheduledDateTime'] != null
          ? DateTime.parse(map['scheduledDateTime'])
          : DateTime.now(),
      status: DoseOccurrenceStatus.fromString(map['status']),
      dose: map['dose']?.toString() ?? '1',
      doseUnit: map['doseUnit']?.toString() ?? map['unit']?.toString() ?? 'mg',
      route: map['route']?.toString() ?? 'PO',
      administrationEventId: map['administrationEventId']?.toString(),
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      metadata: map['metadata'] as Map<String, dynamic>?,
    );
  }

  DoseOccurrence copyWith({
    String? id,
    String? medicationOrderId,
    String? patientId,
    String? encounterId,
    DateTime? scheduledDateTime,
    DoseOccurrenceStatus? status,
    String? dose,
    String? doseUnit,
    String? route,
    String? administrationEventId,
    DateTime? createdAt,
    Map<String, dynamic>? metadata,
  }) {
    return DoseOccurrence(
      id: id ?? this.id,
      medicationOrderId: medicationOrderId ?? this.medicationOrderId,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      scheduledDateTime: scheduledDateTime ?? this.scheduledDateTime,
      status: status ?? this.status,
      dose: dose ?? this.dose,
      doseUnit: doseUnit ?? this.doseUnit,
      route: route ?? this.route,
      administrationEventId: administrationEventId ?? this.administrationEventId,
      createdAt: createdAt ?? this.createdAt,
      metadata: metadata ?? this.metadata,
    );
  }
}

enum MedicationOrderStatus {
  draft,
  active,
  onHold,
  discontinued,
  completed,
  cancelled;

  String get displayName {
    switch (this) {
      case MedicationOrderStatus.draft:
        return 'Draft';
      case MedicationOrderStatus.active:
        return 'Active';
      case MedicationOrderStatus.onHold:
        return 'On Hold';
      case MedicationOrderStatus.discontinued:
        return 'Discontinued';
      case MedicationOrderStatus.completed:
        return 'Completed';
      case MedicationOrderStatus.cancelled:
        return 'Cancelled';
    }
  }

  static MedicationOrderStatus fromString(String? value) {
    if (value == null) return MedicationOrderStatus.active;
    final lower = value.toLowerCase().replaceAll(' ', '');
    if (lower == 'onhold') return MedicationOrderStatus.onHold;
    for (final status in MedicationOrderStatus.values) {
      if (status.name.toLowerCase() == lower ||
          status.displayName.toLowerCase().replaceAll(' ', '') == lower) {
        return status;
      }
    }
    return MedicationOrderStatus.active;
  }
}

enum AdministrationStatus {
  scheduled,
  given,
  missed,
  delayed,
  held,
  refused,
  notAvailable;

  String get displayName {
    switch (this) {
      case AdministrationStatus.scheduled:
        return 'Scheduled';
      case AdministrationStatus.given:
        return 'Given';
      case AdministrationStatus.missed:
        return 'Missed';
      case AdministrationStatus.delayed:
        return 'Delayed';
      case AdministrationStatus.held:
        return 'Held';
      case AdministrationStatus.refused:
        return 'Refused';
      case AdministrationStatus.notAvailable:
        return 'Not Available';
    }
  }

  static AdministrationStatus fromString(String? value) {
    if (value == null) return AdministrationStatus.scheduled;
    final lower = value.toLowerCase().replaceAll(' ', '').replaceAll('_', '');
    if (lower == 'notavailable') return AdministrationStatus.notAvailable;
    for (final status in AdministrationStatus.values) {
      if (status.name.toLowerCase() == lower ||
          status.displayName.toLowerCase().replaceAll(' ', '') == lower) {
        return status;
      }
    }
    return AdministrationStatus.scheduled;
  }

  /// True for any status meaning the drug actually entered the patient
  /// (a late-charted dose is still a dose). Used consistently for PRN
  /// interval/24h-limit enforcement and course-completion checks so a
  /// dose charted as "Delayed" isn't invisible to safety limits.
  bool get countsAsAdministered =>
      this == AdministrationStatus.given || this == AdministrationStatus.delayed;
}

/// Represents a single medication prescription order in `medication_orders` collection.
/// Represents a single medication prescription order in `medication_orders` collection.
/// The Medication Order is the single source of truth for prescriptions.
class MedicationOrder {
  final String id;
  final String patientId;
  final String encounterId;
  final String planId;
  final String? diagnosisId;
  final String medicationId;
  final String medicationName;
  final String? genericName;
  final String dose;
  final String unit;
  final String route;
  final String frequency;
  final MedicationScheduleType scheduleType;
  final MedicationSchedule schedule;
  final String? duration;
  final MedicationCourse course;
  final DateTime startAt;
  final DateTime? stopAt;
  final String? indication;
  final ActionPriority priority;
  final String? instructions;
  final String prescribingClinician;
  final String? prescribingClinicianId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final MedicationOrderStatus status;

  // PRN Specific Fields
  final int? minimumIntervalMinutes; // e.g. 240 for Q4H PRN
  final String? maxDailyDose; // legacy free-text display string, e.g. "4 g / 24 hours" — not used for enforcement
  final num? maxDoseAmountPer24h; // structured cumulative amount ceiling, in maxDoseUnit
  final String? maxDoseUnit; // unit maxDoseAmountPer24h is expressed in

  // STAT Specific Fields
  final bool isStat;

  // Continuous Infusion Specific Fields
  final String? infusionRate; // e.g. "10 mL/hr" or "0.05 mcg/kg/min"
  final String? concentration; // e.g. "100 units / 100 mL"
  final String? carrierFluid; // e.g. "50 mL D5W"
  final String? dosingUnit; // e.g. "mcg/kg/min", "mL/hr", "units/hr"
  final String? titrationTarget; // e.g. "Maintain MAP > 65 mmHg"
  final String? minInfusionRate; // e.g. "2 mL/hr"
  final String? maxInfusionRate; // e.g. "30 mL/hr"
  final String? adjustments; // titration parameters
  final String? monitoringRequirements; // e.g. "Check PTT q6h"
  final String? currentInfusionRate; // live RUNNING rate — null unless currentInfusionStatus == 'running'
  final String? currentInfusionStatus; // "running", "paused", "stopped"
  final String? pausedAtRate; // rate the infusion was running at when paused — for display/resume prefill only, never treated as "running"
  final double? totalVolumeInfusedMl; // cumulative volume delivered

  // Regimen Versioning / Audit Modifications
  final String? parentOrderId;
  final int version;
  final DateTime? effectiveDate;
  final DateTime? discontinuedAt;
  final String? discontinuedBy;
  final String? discontinueReason;

  MedicationOrder({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.planId,
    this.diagnosisId,
    required this.medicationId,
    required this.medicationName,
    this.genericName,
    required this.dose,
    required this.unit,
    required this.route,
    required this.frequency,
    this.scheduleType = MedicationScheduleType.scheduled,
    MedicationSchedule? schedule,
    this.duration,
    MedicationCourse? course,
    required this.startAt,
    this.stopAt,
    this.indication,
    this.priority = ActionPriority.routine,
    this.instructions,
    required this.prescribingClinician,
    this.prescribingClinicianId,
    required this.createdAt,
    required this.updatedAt,
    this.status = MedicationOrderStatus.active,
    this.minimumIntervalMinutes,
    this.maxDailyDose,
    this.maxDoseAmountPer24h,
    this.maxDoseUnit,
    this.isStat = false,
    this.infusionRate,
    this.concentration,
    this.carrierFluid,
    this.dosingUnit,
    this.titrationTarget,
    this.minInfusionRate,
    this.maxInfusionRate,
    this.adjustments,
    this.monitoringRequirements,
    this.currentInfusionRate,
    this.currentInfusionStatus,
    this.pausedAtRate,
    this.totalVolumeInfusedMl,
    this.parentOrderId,
    this.version = 1,
    this.effectiveDate,
    this.discontinuedAt,
    this.discontinuedBy,
    this.discontinueReason,
  })  : schedule = schedule ??
            MedicationSchedule.fromLegacyFrequency(
              frequency,
              scheduleType,
              minIntervalMinutes: minimumIntervalMinutes,
              maxDailyDose: maxDailyDose,
              maxDoseAmountPer24h: maxDoseAmountPer24h,
              maxDoseUnit: maxDoseUnit,
              infusionRate: infusionRate,
              concentration: concentration,
              carrierFluid: carrierFluid,
              dosingUnit: dosingUnit,
              titrationTarget: titrationTarget,
              minInfusionRate: minInfusionRate,
              maxInfusionRate: maxInfusionRate,
            ),
        course = course ??
            MedicationCourse.fromLegacyDuration(
              duration,
              scheduleType,
              stopAt,
            );

  String get formattedRegimen {
    if (scheduleType == MedicationScheduleType.prn || schedule.kind == ScheduleKind.prn) {
      return '$medicationName $dose $unit $route PRN (${schedule.prnIndication ?? indication ?? "As Needed"})';
    }
    if (scheduleType == MedicationScheduleType.continuous || schedule.kind == ScheduleKind.continuous) {
      final carrier = (carrierFluid != null && carrierFluid!.isNotEmpty) ? ' in $carrierFluid' : '';
      final rateStr = currentInfusionRate ?? schedule.infusionRate ?? infusionRate ?? '10 mL/hr';
      final targetStr = (titrationTarget != null && titrationTarget!.isNotEmpty) ? ' (Target: $titrationTarget)' : '';
      return '$medicationName $dose $unit$carrier $route Continuous Infusion @ $rateStr$targetStr';
    }
    return '$medicationName $dose $unit $route $frequency';
  }

  bool get isActive => status == MedicationOrderStatus.active;
  bool get isOnHold => status == MedicationOrderStatus.onHold;
  bool get isDiscontinued => status == MedicationOrderStatus.discontinued;
  bool get isCompleted => status == MedicationOrderStatus.completed;

  /// Computes a map of changed properties between this original order and an adjusted order.
  Map<String, Map<String, String>> computeDiff(MedicationOrder newOrder) {
    final diff = <String, Map<String, String>>{};

    if (dose != newOrder.dose || unit != newOrder.unit) {
      diff['Dose'] = {'from': '$dose $unit', 'to': '${newOrder.dose} ${newOrder.unit}'};
    }
    if (route != newOrder.route) {
      diff['Route'] = {'from': route, 'to': newOrder.route};
    }
    if (frequency != newOrder.frequency) {
      diff['Frequency'] = {'from': frequency, 'to': newOrder.frequency};
    }
    if (scheduleType != newOrder.scheduleType) {
      diff['Schedule Type'] = {'from': scheduleType.displayName, 'to': newOrder.scheduleType.displayName};
    }
    if (duration != newOrder.duration && (duration != null || newOrder.duration != null)) {
      diff['Duration'] = {'from': duration ?? 'Unspecified', 'to': newOrder.duration ?? 'Unspecified'};
    }
    if (priority != newOrder.priority) {
      diff['Priority'] = {'from': priority.displayName, 'to': newOrder.priority.displayName};
    }
    if (minimumIntervalMinutes != newOrder.minimumIntervalMinutes &&
        (minimumIntervalMinutes != null || newOrder.minimumIntervalMinutes != null)) {
      diff['PRN Min Interval'] = {
        'from': minimumIntervalMinutes != null ? '$minimumIntervalMinutes mins' : 'N/A',
        'to': newOrder.minimumIntervalMinutes != null ? '${newOrder.minimumIntervalMinutes} mins' : 'N/A',
      };
    }
    if (maxDailyDose != newOrder.maxDailyDose && (maxDailyDose != null || newOrder.maxDailyDose != null)) {
      diff['PRN Max Daily Dose'] = {
        'from': maxDailyDose ?? 'N/A',
        'to': newOrder.maxDailyDose ?? 'N/A',
      };
    }
    if ((maxDoseAmountPer24h != newOrder.maxDoseAmountPer24h || maxDoseUnit != newOrder.maxDoseUnit) &&
        (maxDoseAmountPer24h != null || newOrder.maxDoseAmountPer24h != null)) {
      diff['PRN Max Cumulative Amount'] = {
        'from': maxDoseAmountPer24h != null ? '$maxDoseAmountPer24h ${maxDoseUnit ?? ''} / 24h'.trim() : 'N/A',
        'to': newOrder.maxDoseAmountPer24h != null ? '${newOrder.maxDoseAmountPer24h} ${newOrder.maxDoseUnit ?? ''} / 24h'.trim() : 'N/A',
      };
    }
    if (infusionRate != newOrder.infusionRate && (infusionRate != null || newOrder.infusionRate != null)) {
      diff['Infusion Rate'] = {
        'from': infusionRate ?? 'N/A',
        'to': newOrder.infusionRate ?? 'N/A',
      };
    }
    if (carrierFluid != newOrder.carrierFluid && (carrierFluid != null || newOrder.carrierFluid != null)) {
      diff['Carrier Fluid'] = {
        'from': carrierFluid ?? 'None',
        'to': newOrder.carrierFluid ?? 'None',
      };
    }
    if (titrationTarget != newOrder.titrationTarget && (titrationTarget != null || newOrder.titrationTarget != null)) {
      diff['Titration Target'] = {
        'from': titrationTarget ?? 'None',
        'to': newOrder.titrationTarget ?? 'None',
      };
    }
    if (instructions != newOrder.instructions && (instructions != null || newOrder.instructions != null)) {
      diff['Instructions'] = {
        'from': instructions ?? 'None',
        'to': newOrder.instructions ?? 'None',
      };
    }

    return diff;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'medicationId': medicationId,
      'medicationName': medicationName,
      'genericName': genericName,
      'dose': dose,
      'unit': unit,
      'route': route,
      'frequency': frequency,
      'scheduleType': scheduleType.name,
      'schedule': schedule.toMap(),
      'duration': duration,
      'course': course.toMap(),
      'startAt': startAt.toIso8601String(),
      'stopAt': stopAt?.toIso8601String(),
      'indication': indication,
      'priority': priority.name,
      'instructions': instructions,
      'prescribingClinician': prescribingClinician,
      'prescribingClinicianId': prescribingClinicianId,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'status': status.name,
      'minimumIntervalMinutes': minimumIntervalMinutes,
      'maxDailyDose': maxDailyDose,
      'maxDoseAmountPer24h': maxDoseAmountPer24h,
      'maxDoseUnit': maxDoseUnit,
      'isStat': isStat,
      'infusionRate': infusionRate,
      'concentration': concentration,
      'carrierFluid': carrierFluid,
      'dosingUnit': dosingUnit,
      'titrationTarget': titrationTarget,
      'minInfusionRate': minInfusionRate,
      'maxInfusionRate': maxInfusionRate,
      'adjustments': adjustments,
      'monitoringRequirements': monitoringRequirements,
      'currentInfusionRate': currentInfusionRate,
      'currentInfusionStatus': currentInfusionStatus,
      'pausedAtRate': pausedAtRate,
      'totalVolumeInfusedMl': totalVolumeInfusedMl,
      'parentOrderId': parentOrderId,
      'version': version,
      'effectiveDate': effectiveDate?.toIso8601String(),
      'discontinuedAt': discontinuedAt?.toIso8601String(),
      'discontinuedBy': discontinuedBy,
      'discontinueReason': discontinueReason,
    };
  }

  factory MedicationOrder.fromMap(Map<String, dynamic> map, {String? docId}) {
    String rawDose = map['dose']?.toString() ?? '';
    String parsedUnit = map['unit']?.toString() ?? '';
    if (parsedUnit.isEmpty && rawDose.contains(' ')) {
      final parts = rawDose.split(' ');
      rawDose = parts.first;
      parsedUnit = parts.sublist(1).join(' ');
    }
    if (parsedUnit.isEmpty) parsedUnit = 'mg';

    final schedType = MedicationScheduleType.fromString(map['scheduleType']);
    final freq = map['frequency'] ?? 'QD';
    final dur = map['duration']?.toString();
    final stop = map['stopAt'] != null ? DateTime.parse(map['stopAt']) : null;

    final parsedSchedule = map['schedule'] != null
        ? MedicationSchedule.fromMap(Map<String, dynamic>.from(map['schedule']))
        : MedicationSchedule.fromLegacyFrequency(
            freq,
            schedType,
            minIntervalMinutes: map['minimumIntervalMinutes'] is int
                ? map['minimumIntervalMinutes']
                : int.tryParse(map['minimumIntervalMinutes']?.toString() ?? ''),
            maxDailyDose: map['maxDailyDose']?.toString(),
            maxDoseAmountPer24h: map['maxDoseAmountPer24h'] as num?,
            maxDoseUnit: map['maxDoseUnit']?.toString(),
            infusionRate: map['infusionRate']?.toString(),
            concentration: map['concentration']?.toString(),
            carrierFluid: map['carrierFluid']?.toString(),
            dosingUnit: map['dosingUnit']?.toString(),
            titrationTarget: map['titrationTarget']?.toString(),
            minInfusionRate: map['minInfusionRate']?.toString(),
            maxInfusionRate: map['maxInfusionRate']?.toString(),
          );

    final parsedCourse = map['course'] != null
        ? MedicationCourse.fromMap(Map<String, dynamic>.from(map['course']))
        : MedicationCourse.fromLegacyDuration(
            dur,
            schedType,
            stop,
          );

    return MedicationOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      medicationId: map['medicationId'] ?? map['medication'] ?? '',
      medicationName: map['medicationName'] ?? map['medication'] ?? 'Medication',
      genericName: map['genericName'],
      dose: rawDose,
      unit: parsedUnit,
      route: map['route'] ?? 'PO',
      frequency: freq,
      scheduleType: schedType,
      schedule: parsedSchedule,
      duration: dur,
      course: parsedCourse,
      startAt: map['startAt'] != null
          ? DateTime.parse(map['startAt'])
          : (map['createdAt'] != null ? DateTime.parse(map['createdAt']) : DateTime.now()),
      stopAt: stop,
      indication: map['indication'],
      priority: ActionPriority.fromString(map['priority']),
      instructions: map['instructions'] ?? map['clinicalNotes'],
      prescribingClinician: map['prescribingClinician'] ?? map['requestedBy'] ?? 'Physician',
      prescribingClinicianId: map['prescribingClinicianId'] ?? map['requestedById'],
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      status: MedicationOrderStatus.fromString(map['status']),
      minimumIntervalMinutes: map['minimumIntervalMinutes'] is int
          ? map['minimumIntervalMinutes']
          : int.tryParse(map['minimumIntervalMinutes']?.toString() ?? ''),
      maxDailyDose: map['maxDailyDose'],
      maxDoseAmountPer24h: map['maxDoseAmountPer24h'] as num?,
      maxDoseUnit: map['maxDoseUnit'],
      isStat: map['isStat'] ?? (map['frequency'] == 'STAT' || map['scheduleType'] == 'stat'),
      infusionRate: map['infusionRate'],
      concentration: map['concentration'],
      carrierFluid: map['carrierFluid'],
      dosingUnit: map['dosingUnit'],
      titrationTarget: map['titrationTarget'],
      minInfusionRate: map['minInfusionRate'],
      maxInfusionRate: map['maxInfusionRate'],
      adjustments: map['adjustments'],
      monitoringRequirements: map['monitoringRequirements'],
      currentInfusionRate: map['currentInfusionRate'],
      currentInfusionStatus: map['currentInfusionStatus'],
      pausedAtRate: map['pausedAtRate'],
      totalVolumeInfusedMl: (map['totalVolumeInfusedMl'] as num?)?.toDouble(),
      parentOrderId: map['parentOrderId'],
      version: (map['version'] as num?)?.toInt() ?? 1,
      effectiveDate: map['effectiveDate'] != null
          ? DateTime.parse(map['effectiveDate'])
          : null,
      discontinuedAt: map['discontinuedAt'] != null
          ? DateTime.parse(map['discontinuedAt'])
          : null,
      discontinuedBy: map['discontinuedBy'],
      discontinueReason: map['discontinueReason'],
    );
  }

  MedicationOrder copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    String? planId,
    String? diagnosisId,
    String? medicationId,
    String? medicationName,
    String? genericName,
    String? dose,
    String? unit,
    String? route,
    String? frequency,
    MedicationScheduleType? scheduleType,
    MedicationSchedule? schedule,
    String? duration,
    MedicationCourse? course,
    DateTime? startAt,
    DateTime? stopAt,
    String? indication,
    ActionPriority? priority,
    String? instructions,
    String? prescribingClinician,
    String? prescribingClinicianId,
    DateTime? createdAt,
    DateTime? updatedAt,
    MedicationOrderStatus? status,
    int? minimumIntervalMinutes,
    String? maxDailyDose,
    num? maxDoseAmountPer24h,
    String? maxDoseUnit,
    bool? isStat,
    String? infusionRate,
    String? concentration,
    String? carrierFluid,
    String? dosingUnit,
    String? titrationTarget,
    String? minInfusionRate,
    String? maxInfusionRate,
    String? adjustments,
    String? monitoringRequirements,
    // Object? + _unset sentinel: pass `currentInfusionRate: null` explicitly
    // to CLEAR the running rate (e.g. on stop) — omitting the parameter
    // keeps the existing value, matching every other field's ?? semantics.
    Object? currentInfusionRate = _unset,
    String? currentInfusionStatus,
    String? pausedAtRate,
    double? totalVolumeInfusedMl,
    String? parentOrderId,
    int? version,
    DateTime? effectiveDate,
    DateTime? discontinuedAt,
    String? discontinuedBy,
    String? discontinueReason,
  }) {
    return MedicationOrder(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      planId: planId ?? this.planId,
      diagnosisId: diagnosisId ?? this.diagnosisId,
      medicationId: medicationId ?? this.medicationId,
      medicationName: medicationName ?? this.medicationName,
      genericName: genericName ?? this.genericName,
      dose: dose ?? this.dose,
      unit: unit ?? this.unit,
      route: route ?? this.route,
      frequency: frequency ?? this.frequency,
      scheduleType: scheduleType ?? this.scheduleType,
      schedule: schedule ?? this.schedule,
      duration: duration ?? this.duration,
      course: course ?? this.course,
      startAt: startAt ?? this.startAt,
      stopAt: stopAt ?? this.stopAt,
      indication: indication ?? this.indication,
      priority: priority ?? this.priority,
      instructions: instructions ?? this.instructions,
      prescribingClinician: prescribingClinician ?? this.prescribingClinician,
      prescribingClinicianId: prescribingClinicianId ?? this.prescribingClinicianId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      status: status ?? this.status,
      minimumIntervalMinutes: minimumIntervalMinutes ?? this.minimumIntervalMinutes,
      maxDailyDose: maxDailyDose ?? this.maxDailyDose,
      maxDoseAmountPer24h: maxDoseAmountPer24h ?? this.maxDoseAmountPer24h,
      maxDoseUnit: maxDoseUnit ?? this.maxDoseUnit,
      isStat: isStat ?? this.isStat,
      infusionRate: infusionRate ?? this.infusionRate,
      concentration: concentration ?? this.concentration,
      carrierFluid: carrierFluid ?? this.carrierFluid,
      dosingUnit: dosingUnit ?? this.dosingUnit,
      titrationTarget: titrationTarget ?? this.titrationTarget,
      minInfusionRate: minInfusionRate ?? this.minInfusionRate,
      maxInfusionRate: maxInfusionRate ?? this.maxInfusionRate,
      adjustments: adjustments ?? this.adjustments,
      monitoringRequirements: monitoringRequirements ?? this.monitoringRequirements,
      currentInfusionRate: identical(currentInfusionRate, _unset)
          ? this.currentInfusionRate
          : currentInfusionRate as String?,
      currentInfusionStatus: currentInfusionStatus ?? this.currentInfusionStatus,
      pausedAtRate: pausedAtRate ?? this.pausedAtRate,
      totalVolumeInfusedMl: totalVolumeInfusedMl ?? this.totalVolumeInfusedMl,
      parentOrderId: parentOrderId ?? this.parentOrderId,
      version: version ?? this.version,
      effectiveDate: effectiveDate ?? this.effectiveDate,
      discontinuedAt: discontinuedAt ?? this.discontinuedAt,
      discontinuedBy: discontinuedBy ?? this.discontinuedBy,
      discontinueReason: discontinueReason ?? this.discontinueReason,
    );
  }
}

/// Represents an immutable administration event record in `medication_administration` collection.
/// The Medication Administration Record (MAR) documents every administration event.
class MedicationAdministrationRecord {
  final String id;
  final String medicationOrderId;
  final String? doseOccurrenceId;
  final String? medicationName;
  final String patientId;
  final String encounterId;
  final DateTime? scheduledTime;
  final DateTime? administeredTime;
  final String? administeredBy;
  final String? witness;
  final String? doseGiven;
  final String? administeredDoseUnit;
  final String? routeUsed;
  final AdministrationStatus status;
  final String? reasonNotGiven;
  final String? notes;
  final DateTime createdAt;

  // Audit trail for corrections
  final bool isAmended;
  final String? amendedBy;
  final String? amendmentReason;
  final DateTime? amendedAt;

  MedicationAdministrationRecord({
    required this.id,
    required this.medicationOrderId,
    this.doseOccurrenceId,
    this.medicationName,
    required this.patientId,
    required this.encounterId,
    this.scheduledTime,
    this.administeredTime,
    this.administeredBy,
    this.witness,
    this.doseGiven,
    this.administeredDoseUnit,
    this.routeUsed,
    required this.status,
    this.reasonNotGiven,
    this.notes,
    required this.createdAt,
    this.isAmended = false,
    this.amendedBy,
    this.amendmentReason,
    this.amendedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'medicationOrderId': medicationOrderId,
      'doseOccurrenceId': doseOccurrenceId,
      'medicationName': medicationName,
      'patientId': patientId,
      'encounterId': encounterId,
      'scheduledTime': scheduledTime?.toIso8601String(),
      'administeredTime': administeredTime?.toIso8601String(),
      'administeredBy': administeredBy,
      'witness': witness,
      'doseGiven': doseGiven,
      'administeredDoseUnit': administeredDoseUnit,
      'routeUsed': routeUsed,
      'status': status.name,
      'reasonNotGiven': reasonNotGiven,
      'notes': notes,
      'createdAt': createdAt.toIso8601String(),
      'isAmended': isAmended,
      'amendedBy': amendedBy,
      'amendmentReason': amendmentReason,
      'amendedAt': amendedAt?.toIso8601String(),
    };
  }

  factory MedicationAdministrationRecord.fromMap(Map<String, dynamic> map, {String? docId}) {
    return MedicationAdministrationRecord(
      id: docId ?? map['id'] ?? '',
      medicationOrderId: map['medicationOrderId'] ?? '',
      doseOccurrenceId: map['doseOccurrenceId']?.toString(),
      medicationName: map['medicationName'],
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      scheduledTime: map['scheduledTime'] != null
          ? DateTime.parse(map['scheduledTime'])
          : null,
      administeredTime: map['administeredTime'] != null
          ? DateTime.parse(map['administeredTime'])
          : null,
      administeredBy: map['administeredBy'],
      witness: map['witness'],
      doseGiven: map['doseGiven'],
      administeredDoseUnit: map['administeredDoseUnit'],
      routeUsed: map['routeUsed'],
      status: AdministrationStatus.fromString(map['status']),
      reasonNotGiven: map['reasonNotGiven'],
      notes: map['notes'],
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      isAmended: map['isAmended'] ?? false,
      amendedBy: map['amendedBy'],
      amendmentReason: map['amendmentReason'],
      amendedAt: map['amendedAt'] != null
          ? DateTime.parse(map['amendedAt'])
          : null,
    );
  }
}

/// Virtual projection model for a single scheduled dose slot on the Medication Chart.
/// Computed dynamically in-memory; not stored directly in Firestore.
class MedicationChartSlot {
  final MedicationOrder order;
  final DoseOccurrence occurrence;
  final DateTime scheduledTime;
  final String shiftName; // Morning, Afternoon, Evening/Night
  final MedicationAdministrationRecord? administrationRecord;
  final AdministrationStatus displayStatus;
  final bool isDueNow;
  final bool isOverdue;

  MedicationChartSlot({
    required this.order,
    required this.occurrence,
    required this.scheduledTime,
    required this.shiftName,
    this.administrationRecord,
    required this.displayStatus,
    this.isDueNow = false,
    this.isOverdue = false,
  });
}

/// Virtual projection workspace for the entire Medication Chart.
/// Recomputed on RX stream updates using active orders + MAR records + scheduling engine rules.
class MedicationChartProjection {
  final List<MedicationOrder> activeOrders;
  final List<DoseOccurrence> allOccurrences;
  final List<MedicationChartSlot> morningSlots;
  final List<MedicationChartSlot> afternoonSlots;
  final List<MedicationChartSlot> eveningSlots;
  final List<MedicationChartSlot> dueNowSlots;
  final List<MedicationChartSlot> upcomingSlots;
  final List<MedicationOrder> prnOrders;
  final List<MedicationOrder> statOrders;
  final List<MedicationOrder> continuousOrders;
  final List<MedicationAdministrationRecord> marHistory;

  MedicationChartProjection({
    required this.activeOrders,
    required this.allOccurrences,
    required this.morningSlots,
    required this.afternoonSlots,
    required this.eveningSlots,
    required this.dueNowSlots,
    required this.upcomingSlots,
    required this.prnOrders,
    required this.statOrders,
    required this.continuousOrders,
    required this.marHistory,
  });
}

enum MedicationOrderActionType {
  start,
  adjust,
  hold,
  resume,
  stop,
  autoComplete,
  prnOverride;

  String get displayName {
    switch (this) {
      case MedicationOrderActionType.start:
        return 'START';
      case MedicationOrderActionType.adjust:
        return 'ADJUST';
      case MedicationOrderActionType.hold:
        return 'HOLD';
      case MedicationOrderActionType.resume:
        return 'RESUME';
      case MedicationOrderActionType.stop:
        return 'STOP';
      case MedicationOrderActionType.autoComplete:
        return 'AUTO-COMPLETE';
      case MedicationOrderActionType.prnOverride:
        return 'PRN LIMIT OVERRIDE';
    }
  }

  static MedicationOrderActionType fromString(String? value) {
    if (value == null) return MedicationOrderActionType.start;
    final lower = value.toLowerCase().trim();
    for (final type in MedicationOrderActionType.values) {
      if (type.name.toLowerCase() == lower || type.displayName.toLowerCase() == lower) {
        return type;
      }
    }
    return MedicationOrderActionType.start;
  }
}

/// Audit log record representing a medication order lifecycle action (START, ADJUST, HOLD, RESUME, STOP).
class MedicationOrderActionLog {
  final String id;
  final String medicationOrderId;
  final String medicationName;
  final MedicationOrderActionType actionType;
  final String performedBy;
  final DateTime performedAt;
  final String? reason;
  final Map<String, Map<String, String>>? changes;
  final String? notes;

  MedicationOrderActionLog({
    required this.id,
    required this.medicationOrderId,
    required this.medicationName,
    required this.actionType,
    required this.performedBy,
    required this.performedAt,
    this.reason,
    this.changes,
    this.notes,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'medicationOrderId': medicationOrderId,
      'medicationName': medicationName,
      'actionType': actionType.name,
      'performedBy': performedBy,
      'performedAt': performedAt.toIso8601String(),
      'reason': reason,
      'changes': changes,
      'notes': notes,
    };
  }

  factory MedicationOrderActionLog.fromMap(Map<String, dynamic> map, {String? docId}) {
    Map<String, Map<String, String>>? parsedChanges;
    if (map['changes'] != null) {
      final raw = map['changes'] as Map;
      parsedChanges = {};
      raw.forEach((key, val) {
        if (val is Map) {
          parsedChanges![key.toString()] = {
            'from': val['from']?.toString() ?? '',
            'to': val['to']?.toString() ?? '',
          };
        }
      });
    }

    return MedicationOrderActionLog(
      id: docId ?? map['id'] ?? '',
      medicationOrderId: map['medicationOrderId'] ?? '',
      medicationName: map['medicationName'] ?? 'Medication',
      actionType: MedicationOrderActionType.fromString(map['actionType']),
      performedBy: map['performedBy'] ?? 'Clinician',
      performedAt: map['performedAt'] != null
          ? DateTime.parse(map['performedAt'])
          : DateTime.now(),
      reason: map['reason']?.toString(),
      changes: parsedChanges,
      notes: map['notes']?.toString(),
    );
  }
}


