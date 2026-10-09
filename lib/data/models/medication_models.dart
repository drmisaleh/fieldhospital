import 'package:intl/intl.dart';
import 'clinical_action_models.dart';
import '../../app/utils/app_datetime_utils.dart';
import 'fluid_therapy.dart';
import 'vital_entry.dart';

export 'fluid_therapy.dart';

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

  /// When a dose is held rather than given - "hold if systolic BP < 90" -
  /// read against the latest vitals when it is due. Empty for none.
  final List<HoldParameter> holdParameters;

  const MedicationSchedule({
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
    this.holdParameters = const [],
  });

  String get formattedSchedule {
    switch (kind) {
      case ScheduleKind.oneTime:
        return 'STAT';
      case ScheduleKind.continuous:
        return 'Continuous';
      case ScheduleKind.prn:
        return 'PRN';
      case ScheduleKind.fixedInterval:
        if (intervalHours == 24) return 'Q24H';
        if (intervalHours == 12) return 'BID';
        if (intervalHours == 8) return 'Q8H';
        if (intervalHours == 6) return 'Q6H';
        if (intervalHours == 4) return 'Q4H';
        if (intervalHours == 48) return 'QOD';
        if (intervalHours == 72) return 'Q72H';
        if (intervalHours != null) return 'Q${intervalHours}H';
        return 'Fixed Interval';
      case ScheduleKind.daily:
        if (timesPerDay == 3) return 'TID';
        if (timesPerDay == 4) return 'QID';
        if (timesPerDay == 1) return 'Daily';
        if (timesPerDay != null) return '$timesPerDay times daily';
        return 'Daily';
      case ScheduleKind.fixedTimes:
        if (clockTimes != null && clockTimes!.isNotEmpty) {
          return clockTimes!.join(', ');
        }
        return 'Fixed Times';
      case ScheduleKind.weekly:
        if (daysOfWeek != null && daysOfWeek!.isNotEmpty) {
          const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
          final names = daysOfWeek!.map((d) => (d >= 1 && d <= 7) ? days[d - 1] : '$d').join(', ');
          return 'Weekly ($names)';
        }
        return 'Weekly';
    }
  }

  /// Doses in 24 hours, for working out how much a prescription needs: null
  /// for a single or continuous dose, and for PRN without a dose ceiling.
  double? get dosesPerDay {
    switch (kind) {
      case ScheduleKind.fixedInterval:
        return intervalHours != null && intervalHours! > 0 ? 24 / intervalHours! : null;
      case ScheduleKind.daily:
        return (timesPerDay ?? 1).toDouble();
      case ScheduleKind.fixedTimes:
        return clockTimes == null || clockTimes!.isEmpty ? null : clockTimes!.length.toDouble();
      case ScheduleKind.weekly:
        return daysOfWeek == null || daysOfWeek!.isEmpty ? null : daysOfWeek!.length / 7;
      case ScheduleKind.prn:
        return maxDosesPer24h?.toDouble();
      case ScheduleKind.oneTime:
      case ScheduleKind.continuous:
        return null;
    }
  }

  MedicationScheduleType toScheduleType() {
    switch (kind) {
      case ScheduleKind.oneTime:
        return MedicationScheduleType.stat;
      case ScheduleKind.prn:
        return MedicationScheduleType.prn;
      case ScheduleKind.continuous:
        return MedicationScheduleType.continuous;
      case ScheduleKind.fixedInterval:
      case ScheduleKind.fixedTimes:
      case ScheduleKind.daily:
      case ScheduleKind.weekly:
        return MedicationScheduleType.scheduled;
    }
  }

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
      if (holdParameters.isNotEmpty) 'holdParameters': [for (final h in holdParameters) h.toMap()],
    };
  }

  factory MedicationSchedule.fromMap(Map<String, dynamic>? map) {
    if (map == null) {
      return const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24);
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
      holdParameters: [
        for (final h in (map['holdParameters'] as List?) ?? const [])
          if (h is Map) ?HoldParameter.fromMap(Map<String, dynamic>.from(h)),
      ],
    );
  }

  factory MedicationSchedule.fromPreset(
    String preset, {
    int? minIntervalMinutes,
    int? maxDosesPer24h,
    num? maxDoseAmountPer24h,
    String? maxDoseUnit,
    String? prnIndication,
    String? infusionRate,
    String? concentration,
    String? carrierFluid,
    String? dosingUnit,
    String? titrationTarget,
    String? minInfusionRate,
    String? maxInfusionRate,
  }) {
    final upper = preset.toUpperCase().trim();
    if (upper == 'STAT') {
      return const MedicationSchedule(kind: ScheduleKind.oneTime);
    }
    // A bolus is one finite dose ("Stat Bolus"), never a repeating schedule.
    if (upper.contains('BOLUS')) {
      return const MedicationSchedule(kind: ScheduleKind.oneTime);
    }
    // A bare volume rate ("125 mL/hr") is a continuous infusion at that rate.
    final volumeRate =
        RegExp(r'^(\d+(?:\.\d+)?)\s*ML\s*/\s*(?:HR|H|HOUR)$').firstMatch(upper);
    if (volumeRate != null) {
      return MedicationSchedule(
        kind: ScheduleKind.continuous,
        infusionRate: '${volumeRate.group(1)} mL/hr',
        dosingUnit: 'mL/hr',
      );
    }
    if (upper == 'CONTINUOUS') {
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
    // Ad lib: as much and as often as needed - oral rehydration after each
    // loose stool. As needed, with no least interval between doses.
    if (upper.contains('AD LIB')) {
      return MedicationSchedule(
        kind: ScheduleKind.prn,
        minIntervalMinutes: 0,
        maxDosesPer24h: maxDosesPer24h,
        maxDoseAmountPer24h: maxDoseAmountPer24h,
        maxDoseUnit: maxDoseUnit,
        prnIndication: prnIndication ?? 'As needed',
      );
    }
    if (upper.contains('PRN')) {
      return MedicationSchedule(
        kind: ScheduleKind.prn,
        minIntervalMinutes: minIntervalMinutes ?? 240,
        maxDosesPer24h: maxDosesPer24h,
        maxDoseAmountPer24h: maxDoseAmountPer24h,
        maxDoseUnit: maxDoseUnit,
        prnIndication: prnIndication ?? 'As needed',
      );
    }
    if (upper == 'QHS' || upper.contains('BEDTIME')) {
      return const MedicationSchedule(kind: ScheduleKind.daily, timesPerDay: 1, clockTimes: ['21:00']);
    }
    if (upper == 'TID') {
      return const MedicationSchedule(kind: ScheduleKind.daily, timesPerDay: 3, clockTimes: ['08:00', '14:00', '20:00']);
    }
    if (upper == 'QID') {
      return const MedicationSchedule(kind: ScheduleKind.daily, timesPerDay: 4, clockTimes: ['08:00', '12:00', '16:00', '20:00']);
    }
    if (upper == 'Q4H') return const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 4);
    if (upper == 'Q6H') return const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 6);
    if (upper == 'Q8H') return const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8);
    if (upper == 'Q12H' || upper == 'BID') return const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 12);
    if (upper == 'QD' || upper == 'Q24H' || upper == 'DAILY' || upper == 'ONCE') return const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24);
    if (upper == 'QOD' || upper.contains('48H')) return const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 48);
    if (upper == 'Q72H' || upper.contains('72H')) return const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 72);
    if (upper == 'QWEEKLY' || upper == 'WEEKLY') return const MedicationSchedule(kind: ScheduleKind.weekly, daysOfWeek: [1], clockTimes: ['08:00']);
    if (upper == 'BIW') return const MedicationSchedule(kind: ScheduleKind.weekly, daysOfWeek: [1, 4], clockTimes: ['08:00']);
    if (upper == 'TIW') return const MedicationSchedule(kind: ScheduleKind.weekly, daysOfWeek: [1, 3, 5], clockTimes: ['08:00']);
    return const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24);
  }

  MedicationSchedule copyWith({
    ScheduleKind? kind,
    int? intervalHours,
    List<String>? clockTimes,
    int? timesPerDay,
    List<int>? daysOfWeek,
    int? minIntervalMinutes,
    int? maxDosesPer24h,
    num? maxDoseAmountPer24h,
    String? maxDoseUnit,
    String? prnIndication,
    String? infusionRate,
    String? concentration,
    String? carrierFluid,
    String? dosingUnit,
    String? titrationTarget,
    String? minInfusionRate,
    String? maxInfusionRate,
    List<HoldParameter>? holdParameters,
  }) {
    return MedicationSchedule(
      kind: kind ?? this.kind,
      intervalHours: intervalHours ?? this.intervalHours,
      clockTimes: clockTimes ?? this.clockTimes,
      timesPerDay: timesPerDay ?? this.timesPerDay,
      daysOfWeek: daysOfWeek ?? this.daysOfWeek,
      minIntervalMinutes: minIntervalMinutes ?? this.minIntervalMinutes,
      maxDosesPer24h: maxDosesPer24h ?? this.maxDosesPer24h,
      maxDoseAmountPer24h: maxDoseAmountPer24h ?? this.maxDoseAmountPer24h,
      maxDoseUnit: maxDoseUnit ?? this.maxDoseUnit,
      prnIndication: prnIndication ?? this.prnIndication,
      infusionRate: infusionRate ?? this.infusionRate,
      concentration: concentration ?? this.concentration,
      carrierFluid: carrierFluid ?? this.carrierFluid,
      dosingUnit: dosingUnit ?? this.dosingUnit,
      titrationTarget: titrationTarget ?? this.titrationTarget,
      minInfusionRate: minInfusionRate ?? this.minInfusionRate,
      maxInfusionRate: maxInfusionRate ?? this.maxInfusionRate,
      holdParameters: holdParameters ?? this.holdParameters,
    );
  }
}

/// One condition under which a dose is held: a vital below or above a
/// value. Read against the latest vitals when the dose is due; the
/// database reads the same (record_medication_administration).
class HoldParameter {
  /// sbp, hr, rr, spo2, temp, glucose.
  final String vital;

  /// '<' or '>'.
  final String op;
  final num value;

  const HoldParameter({required this.vital, required this.op, required this.value});

  static const vitals = {
    'sbp': ('Systolic BP', 'mmHg'),
    'hr': ('Heart rate', '/min'),
    'rr': ('Respiratory rate', '/min'),
    'spo2': ('SpO2', '%'),
    'temp': ('Temperature', '°C'),
    // mg/dL, as the vitals form records it (blood_glucose_level): the two
    // are compared number to number, so the hold is in the reading's unit.
    'glucose': ('Blood glucose', 'mg/dL'),
  };

  /// Why [value] cannot hold a dose of [vital], or null when it can. A
  /// glucose under 36 is a mmol/L figure (2 mmol/L is 36 mg/dL) that would
  /// be compared with a mg/dL reading and never be met; the database refuses
  /// the same (medication_orders_glucose_hold_in_mg_dl).
  static String? problemWith(String vital, num value) {
    if (vital == 'glucose' && (value < 36 || value > 600)) {
      return value < 36
          ? 'Blood glucose is in mg/dL: ${_fmt(value)} mmol/L is ${(value * 18).round()} mg/dL.'
          : 'A blood glucose hold is between 36 and 600 mg/dL.';
    }
    return null;
  }

  String get vitalLabel => vitals[vital]?.$1 ?? vital;
  String get unit => vitals[vital]?.$2 ?? '';

  /// "Hold if Systolic BP < 90 mmHg".
  String get label => 'Hold if $vitalLabel $op ${_fmt(value)} $unit'.trim();

  static String _fmt(num v) => v == v.roundToDouble() ? v.round().toString() : v.toString();

  /// A reading as it is shown: 84, not 84.0.
  static String format(num v) => _fmt(v);

  /// The reading of this vital in [v], or null when it was not taken.
  num? readingIn(VitalEntry v) => switch (vital) {
        'sbp' => int.tryParse((v.bloodPressure ?? '').split('/').first.trim()),
        'hr' => v.heartRate,
        'rr' => v.respiratoryRate,
        'spo2' => v.spo2,
        'temp' => v.temperature,
        'glucose' => v.bloodGlucoseLevel,
        _ => null,
      };

  /// Whether [reading] means the dose is held.
  bool isMetBy(num reading) => op == '<' ? reading < value : reading > value;

  Map<String, dynamic> toMap() => {'vital': vital, 'op': op, 'value': value};

  static HoldParameter? fromMap(Map<String, dynamic> map) {
    final vital = map['vital']?.toString();
    final op = map['op']?.toString();
    final value = map['value'];
    if (vital == null || (op != '<' && op != '>') || value is! num) return null;
    return HoldParameter(vital: vital, op: op!, value: value);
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

  const MedicationCourse({
    required this.kind,
    this.durationDays,
    this.durationHours,
    this.endDateTime,
    this.maxDoseCount,
  });

  String? get formattedCourse {
    switch (kind) {
      case CourseKind.singleDose:
        return 'Single Dose';
      case CourseKind.duration:
        if (durationDays != null && durationDays! > 0) {
          return '$durationDays ${durationDays == 1 ? "day" : "days"}';
        }
        if (durationHours != null && durationHours! > 0) {
          return '$durationHours ${durationHours == 1 ? "hour" : "hours"}';
        }
        return 'Fixed Duration';
      case CourseKind.doseCount:
        if (maxDoseCount != null) {
          return '$maxDoseCount ${maxDoseCount == 1 ? "dose" : "doses"}';
        }
        return 'Fixed Dose Count';
      case CourseKind.endDate:
        if (endDateTime != null) {
          return 'Until ${endDateTime!.toLocal().toString().substring(0, 10)}';
        }
        return 'Until End Date';
      case CourseKind.untilDiscontinued:
        return 'Until Discontinued';
    }
  }

  Map<String, dynamic> toMap() {
    return {
      'kind': kind.name,
      'durationDays': durationDays,
      'durationHours': durationHours,
      'endDateTime': AppDateTimeUtils.toUtcIso(endDateTime),
      'maxDoseCount': maxDoseCount,
    };
  }

  factory MedicationCourse.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const MedicationCourse(kind: CourseKind.untilDiscontinued);
    return MedicationCourse(
      kind: CourseKind.fromString(map['kind']),
      durationDays: map['durationDays'] as int?,
      durationHours: map['durationHours'] as int?,
      endDateTime: AppDateTimeUtils.parseToLocal(map['endDateTime']),
      maxDoseCount: map['maxDoseCount'] as int?,
    );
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
      'scheduledDateTime': AppDateTimeUtils.toUtcIsoRequired(scheduledDateTime),
      'status': status.name,
      'dose': dose,
      'doseUnit': doseUnit,
      'route': route,
      'administrationEventId': administrationEventId,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'metadata': metadata,
    };
  }

  factory DoseOccurrence.fromMap(Map<String, dynamic> map, {String? docId}) {
    return DoseOccurrence(
      id: docId ?? map['id'] ?? '',
      medicationOrderId: map['medicationOrderId'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      scheduledDateTime: AppDateTimeUtils.parseToLocalRequired(map['scheduledDateTime']),
      status: DoseOccurrenceStatus.fromString(map['status']),
      dose: map['dose']?.toString() ?? '1',
      doseUnit: map['doseUnit']?.toString() ?? map['unit']?.toString() ?? 'mg',
      route: map['route']?.toString() ?? 'PO',
      administrationEventId: map['administrationEventId']?.toString(),
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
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

/// The pharmacy's check of an order (docs/pharmacy-portal-design.md §3.2).
/// Owned by the database: a new order starts [pending] unless it is urgent,
/// blood, or written by someone who verifies orders ([notRequired]), and
/// verify_medication_order moves it to [verified] or [queried]. A soft gate:
/// an order in any state can be given.
enum VerificationStatus {
  pending('Unverified'),
  verified('Verified'),
  queried('Queried'),
  notRequired('No check needed');

  final String displayName;

  const VerificationStatus(this.displayName);

  /// A missing value (an order written before verification existed) reads
  /// as [notRequired], so old orders carry no badge.
  static VerificationStatus fromString(String? value) => VerificationStatus.values
      .firstWhere((s) => s.name == value, orElse: () => VerificationStatus.notRequired);

  /// The status a new order starts with, as medication_orders_before_insert
  /// (20260912100000) sets it, less its exemption for prescribers who verify
  /// orders themselves, which only the database can see.
  static VerificationStatus initialFor(MedicationOrder order) {
    if (order.therapyCategory.name == 'bloodProduct') return VerificationStatus.notRequired;
    if (order.priority == ActionPriority.stat ||
        order.priority == ActionPriority.emergency ||
        order.isStat) {
      return VerificationStatus.notRequired;
    }
    return VerificationStatus.pending;
  }
}

String _fmtQty(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// Whether an order's doses are given here and charted on the MAR, or it is
/// a prescription the patient takes away (an OPD visit, or medicines to take
/// home at discharge). A prescription has no dose slots, raises no dose
/// alerts and is supplied once, as a take-home dispense. [dbValue] is what
/// medication_orders.order_kind stores.
enum MedicationOrderKind {
  administered('administered', 'Given here'),
  prescription('prescription', 'Prescription');

  final String dbValue;
  final String label;

  const MedicationOrderKind(this.dbValue, this.label);

  static MedicationOrderKind fromString(String? value) => MedicationOrderKind.values
      .firstWhere((k) => k.dbValue == value || k.name == value, orElse: () => MedicationOrderKind.administered);
}

/// Who supplies a prescription: the hospital pharmacy, or the patient fills
/// it elsewhere. [dbValue] is what medication_orders.supply_source stores.
enum PrescriptionSupply {
  pharmacy('pharmacy', 'Hospital pharmacy'),
  outside('outside', 'Filled outside');

  final String dbValue;
  final String label;

  const PrescriptionSupply(this.dbValue, this.label);

  static PrescriptionSupply? fromString(String? value) {
    for (final s in PrescriptionSupply.values) {
      if (s.dbValue == value || s.name == value) return s;
    }
    return null;
  }
}

/// A pharmacy dispensing event's kind (docs/pharmacy-portal-design.md §3.3).
/// [dbValue] is what dispense_events.kind stores.
enum DispenseKind {
  initial('initial', 'Issue'),
  refill('refill', 'Refill'),
  returned('return', 'Return'),
  takeHome('takeHome', 'Take-home');

  final String dbValue;
  final String label;

  const DispenseKind(this.dbValue, this.label);

  static DispenseKind fromString(String? value) => DispenseKind.values
      .firstWhere((k) => k.dbValue == value || k.name == value, orElse: () => DispenseKind.initial);
}

/// Where an order's ward supply stands.
enum SupplyState { none, ok, endingSoon, ranOut }

/// What the pharmacy has issued to the ward for an order, less returns
/// (medication_orders.supply). Counted in dispensing units; [suppliedUntil]
/// is when the pharmacist said it runs out. Owned by the database.
class MedicationSupply {
  final double quantityOnWard;
  final String unit;
  final DateTime? lastDispensedAt;
  final DateTime? suppliedUntil;

  /// How close to [suppliedUntil] a supply counts as ending soon.
  static const soonWindow = Duration(hours: 24);

  const MedicationSupply({
    this.quantityOnWard = 0,
    this.unit = '',
    this.lastDispensedAt,
    this.suppliedUntil,
  });

  bool get hasStock => quantityOnWard > 0;

  /// "14 tablet".
  String get quantityLabel => '${_fmtQty(quantityOnWard)} $unit'.trim();

  SupplyState stateAt(DateTime now) {
    if (!hasStock) return SupplyState.none;
    final until = suppliedUntil;
    if (until == null) return SupplyState.ok;
    if (!until.isAfter(now)) return SupplyState.ranOut;
    if (until.difference(now) <= soonWindow) return SupplyState.endingSoon;
    return SupplyState.ok;
  }

  /// Nothing left on the ward; the unit and last issue are kept.
  MedicationSupply emptied() =>
      MedicationSupply(quantityOnWard: 0, unit: unit, lastDispensedAt: lastDispensedAt);

  /// The supply after a [kind] of [quantity] [unit] at [at], as
  /// dispense_medication_order (20260912200000) computes it: an issue or
  /// refill adds to what is on the ward, and [daysSupply] extends
  /// [suppliedUntil] from whichever is later, [at] or the current date; a
  /// return takes away, and [settle] (or returning everything) empties it;
  /// a take-home supply leaves with the patient and changes nothing.
  static MedicationSupply? after(
    MedicationSupply? current, {
    required DispenseKind kind,
    required double quantity,
    required String unit,
    int? daysSupply,
    required DateTime at,
    bool settle = false,
  }) {
    switch (kind) {
      case DispenseKind.takeHome:
        return current;
      case DispenseKind.returned:
        if (current == null) return null;
        final left = current.quantityOnWard - quantity;
        if (settle || left <= 0) return current.emptied();
        return MedicationSupply(
          quantityOnWard: left,
          unit: current.unit,
          lastDispensedAt: current.lastDispensedAt,
          suppliedUntil: current.suppliedUntil,
        );
      case DispenseKind.initial:
      case DispenseKind.refill:
        final until = current?.suppliedUntil;
        final base = until != null && until.isAfter(at) ? until : at;
        return MedicationSupply(
          quantityOnWard: (current?.quantityOnWard ?? 0) + quantity,
          unit: unit.trim(),
          lastDispensedAt: at,
          suppliedUntil: daysSupply == null ? until : base.add(Duration(days: daysSupply)),
        );
    }
  }

  Map<String, dynamic> toMap() => {
        'quantityOnWard': quantityOnWard,
        'unit': unit,
        'lastDispensedAt': AppDateTimeUtils.toUtcIso(lastDispensedAt),
        'suppliedUntil': AppDateTimeUtils.toUtcIso(suppliedUntil),
      };

  static MedicationSupply? tryFromMap(Object? raw) {
    if (raw is! Map) return null;
    return MedicationSupply(
      quantityOnWard: (raw['quantityOnWard'] as num?)?.toDouble() ?? 0,
      unit: raw['unit']?.toString() ?? '',
      lastDispensedAt: AppDateTimeUtils.parseToLocal(raw['lastDispensedAt']),
      suppliedUntil: AppDateTimeUtils.parseToLocal(raw['suppliedUntil']),
    );
  }
}

/// One row of dispense_events: an issue, refill, return or take-home supply.
class DispenseEvent {
  final String id;
  final String medicationOrderId;
  final String patientId;
  final String encounterId;
  final String? drugProductId;
  final String medicationName;
  final DispenseKind kind;
  final double quantity;
  final String unit;
  final int? daysSupply;
  final String? batchNumber;
  final DateTime? expiryDate;
  final String dispensedBy;
  final String? dispensedById;
  final DateTime dispensedAt;
  final String? receivedBy;
  final String? notes;

  /// Who witnessed it: every movement of a controlled drug needs one (§3.4).
  final String? witnessName;

  /// For a take-home supply, whether the patient or carer was told how to
  /// take it (20261220200009); null for other kinds.
  final bool? counselled;

  const DispenseEvent({
    required this.id,
    required this.medicationOrderId,
    required this.patientId,
    required this.encounterId,
    this.drugProductId,
    required this.medicationName,
    required this.kind,
    required this.quantity,
    required this.unit,
    this.daysSupply,
    this.batchNumber,
    this.expiryDate,
    required this.dispensedBy,
    this.dispensedById,
    required this.dispensedAt,
    this.receivedBy,
    this.notes,
    this.witnessName,
    this.counselled,
  });

  /// "Issued 14 tablet for 7 days", "Returned 6 tablet", or for a settled
  /// return of nothing, "Nothing more to return".
  String get description {
    if (kind == DispenseKind.returned && quantity == 0) return 'Nothing more to return';
    final verb = switch (kind) {
      DispenseKind.initial => 'Issued',
      DispenseKind.refill => 'Refilled',
      DispenseKind.returned => 'Returned',
      DispenseKind.takeHome => 'Take-home',
    };
    final days = daysSupply == null ? '' : ' for $daysSupply day${daysSupply == 1 ? '' : 's'}';
    return '$verb ${_fmtQty(quantity)} $unit$days';
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'medicationOrderId': medicationOrderId,
        'patientId': patientId,
        'encounterId': encounterId,
        'drugProductId': drugProductId,
        'medicationName': medicationName,
        'kind': kind.dbValue,
        'quantity': quantity,
        'unit': unit,
        'daysSupply': daysSupply,
        'batchNumber': batchNumber,
        'expiryDate': expiryDate == null
            ? null
            : '${expiryDate!.year.toString().padLeft(4, '0')}-${expiryDate!.month.toString().padLeft(2, '0')}-${expiryDate!.day.toString().padLeft(2, '0')}',
        'dispensedBy': dispensedBy,
        'dispensedById': dispensedById,
        'dispensedAt': AppDateTimeUtils.toUtcIsoRequired(dispensedAt),
        'receivedBy': receivedBy,
        'notes': notes,
        'witnessName': witnessName,
        'counselled': counselled,
      };

  factory DispenseEvent.fromMap(Map<String, dynamic> map, {String? docId}) {
    final expiry = map['expiryDate']?.toString();
    return DispenseEvent(
      id: docId ?? map['id']?.toString() ?? '',
      medicationOrderId: map['medicationOrderId']?.toString() ?? '',
      patientId: map['patientId']?.toString() ?? '',
      encounterId: map['encounterId']?.toString() ?? '',
      drugProductId: map['drugProductId']?.toString(),
      medicationName: map['medicationName']?.toString() ?? '',
      kind: DispenseKind.fromString(map['kind']?.toString()),
      quantity: (map['quantity'] as num?)?.toDouble() ?? 0,
      unit: map['unit']?.toString() ?? '',
      daysSupply: (map['daysSupply'] as num?)?.toInt(),
      batchNumber: map['batchNumber']?.toString(),
      expiryDate: expiry == null ? null : DateTime.tryParse(expiry.length >= 10 ? expiry.substring(0, 10) : expiry),
      dispensedBy: map['dispensedBy']?.toString() ?? '',
      dispensedById: map['dispensedById']?.toString(),
      dispensedAt: AppDateTimeUtils.parseToLocal(map['dispensedAt']) ?? DateTime.now(),
      receivedBy: map['receivedBy']?.toString(),
      notes: map['notes']?.toString(),
      witnessName: map['witnessName']?.toString(),
      counselled: map['counselled'] as bool?,
    );
  }
}

enum AdministrationStatus {
  scheduled,
  given,
  missed,
  delayed,
  held,
  refused,
  notAvailable,

  /// Charted by mistake - the wrong patient or order, or never given
  /// (amend_medication_administration, 20261218200000). Not a dose: the
  /// slot can be charted again.
  enteredInError;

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
      case AdministrationStatus.enteredInError:
        return 'Entered in error';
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

/// Live/mutable continuous-infusion runtime state — grouped into one
/// `infusion_state` jsonb column on `medication_orders` rather than four
/// separate flat columns, since these change together and frequently while
/// an infusion is running (titration, pause/resume), unlike the mostly-static
/// prescribed config in [MedicationSchedule].
class MedicationInfusionState {
  final String? currentRate; // live RUNNING rate — null unless status == 'running'
  final String? status; // "running", "paused", "stopped"
  final String? pausedAtRate; // rate the infusion was running at when paused — for display/resume prefill only, never treated as "running"
  final double? totalVolumeInfusedMl; // cumulative volume delivered, counted up to the last infusion event
  final double? rateMlPerHr; // the running rate as a volume — null unless running, or when the rate has no mL/hr equivalent (e.g. mcg/kg/min)
  final DateTime? runningSince; // when the current run began (the last start, resume, titration or bag change) — null unless running
  final DateTime? accruedUntil; // how far the hourly count has counted the current run — null until it has
  final double? bagVolumeMl; // the current bag's volume, from the start or last bag change
  final double? bagStartedTotalMl; // totalVolumeInfusedMl when the current bag went up
  final DateTime? bagStartedAt; // when the current bag went up

  const MedicationInfusionState({
    this.currentRate,
    this.status,
    this.pausedAtRate,
    this.totalVolumeInfusedMl,
    this.rateMlPerHr,
    this.runningSince,
    this.accruedUntil,
    this.bagVolumeMl,
    this.bagStartedTotalMl,
    this.bagStartedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'currentRate': currentRate,
      'status': status,
      'pausedAtRate': pausedAtRate,
      'totalVolumeInfusedMl': totalVolumeInfusedMl,
      'rateMlPerHr': rateMlPerHr,
      'runningSince': AppDateTimeUtils.toUtcIso(runningSince),
      'accruedUntil': AppDateTimeUtils.toUtcIso(accruedUntil),
      'bagVolumeMl': bagVolumeMl,
      'bagStartedTotalMl': bagStartedTotalMl,
      'bagStartedAt': AppDateTimeUtils.toUtcIso(bagStartedAt),
    };
  }

  factory MedicationInfusionState.fromMap(Map<String, dynamic> map) {
    return MedicationInfusionState(
      currentRate: map['currentRate'],
      status: map['status'],
      pausedAtRate: map['pausedAtRate'],
      totalVolumeInfusedMl: (map['totalVolumeInfusedMl'] as num?)?.toDouble(),
      rateMlPerHr: (map['rateMlPerHr'] as num?)?.toDouble(),
      runningSince: AppDateTimeUtils.parseToLocal(map['runningSince']),
      accruedUntil: AppDateTimeUtils.parseToLocal(map['accruedUntil']),
      bagVolumeMl: (map['bagVolumeMl'] as num?)?.toDouble(),
      bagStartedTotalMl: (map['bagStartedTotalMl'] as num?)?.toDouble(),
      bagStartedAt: AppDateTimeUtils.parseToLocal(map['bagStartedAt']),
    );
  }

  MedicationInfusionState copyWith({
    Object? currentRate = _unset,
    String? status,
    Object? pausedAtRate = _unset,
    double? totalVolumeInfusedMl,
    Object? rateMlPerHr = _unset,
    Object? runningSince = _unset,
    Object? accruedUntil = _unset,
    double? bagVolumeMl,
    double? bagStartedTotalMl,
    DateTime? bagStartedAt,
  }) {
    return MedicationInfusionState(
      currentRate: identical(currentRate, _unset) ? this.currentRate : currentRate as String?,
      status: status ?? this.status,
      pausedAtRate: identical(pausedAtRate, _unset) ? this.pausedAtRate : pausedAtRate as String?,
      totalVolumeInfusedMl: totalVolumeInfusedMl ?? this.totalVolumeInfusedMl,
      rateMlPerHr: identical(rateMlPerHr, _unset) ? this.rateMlPerHr : rateMlPerHr as double?,
      runningSince: identical(runningSince, _unset) ? this.runningSince : runningSince as DateTime?,
      accruedUntil: identical(accruedUntil, _unset) ? this.accruedUntil : accruedUntil as DateTime?,
      bagVolumeMl: bagVolumeMl ?? this.bagVolumeMl,
      bagStartedTotalMl: bagStartedTotalMl ?? this.bagStartedTotalMl,
      bagStartedAt: bagStartedAt ?? this.bagStartedAt,
    );
  }

  /// Where the current run has been counted to: the later of when it began
  /// and how far the hourly count has counted it. Null unless running.
  DateTime? get countedFrom {
    final since = runningSince;
    if (since == null) return null;
    final accrued = accruedUntil;
    return accrued != null && accrued.isAfter(since) ? accrued : since;
  }

  /// The volume run in from [countedFrom] to [at] — negative when [at] is
  /// before it, for an event charted late, timed before the hourly count,
  /// which takes that much back. Null when nothing is running or the rate
  /// has no mL/hr equivalent; throws when [at] is before the run began.
  double? volumeSinceCounted(DateTime at) {
    final since = runningSince;
    final from = countedFrom;
    final rate = rateMlPerHr;
    if (status != 'running' || since == null || from == null || rate == null) {
      return null;
    }
    if (at.isBefore(since)) {
      throw StateError(
        "This event is timed before the infusion's current run started — check the event time.",
      );
    }
    return rate * at.difference(from).inMilliseconds / Duration.millisecondsPerHour;
  }

  /// [totalVolumeInfusedMl] with the current run counted up to [at] — the
  /// same sum record_infusion_event makes. Unchanged when nothing is running
  /// or the running rate has no mL/hr equivalent.
  double? totalVolumeAt(DateTime at) {
    final delta = volumeSinceCounted(at);
    if (delta == null) return totalVolumeInfusedMl;
    return (totalVolumeInfusedMl ?? 0) + delta;
  }

  /// The volume given from the current bag by [at], or null when the bag
  /// isn't known (an infusion started before bags were tracked).
  double? bagInfusedAt(DateTime at) {
    if (bagVolumeMl == null) return null;
    double? total;
    try {
      total = totalVolumeAt(at);
    } on StateError {
      total = totalVolumeInfusedMl;
    }
    return (total ?? 0) - (bagStartedTotalMl ?? 0);
  }

  static final RegExp _rateRe = RegExp(
    r'^\s*(\d+(?:\.\d+)?)\s*([a-zµ]+)\s*/\s*(hr|h|hour|min)\s*$',
    caseSensitive: false,
  );
  static final RegExp _concentrationRe = RegExp(
    r'^\s*(\d+(?:\.\d+)?)\s*([a-zµ]+)\s*/\s*(\d+(?:\.\d+)?)?\s*ml\s*$',
    caseSensitive: false,
  );
  static final RegExp _bagVolumeRe = RegExp(
    r'^\s*(\d+(?:\.\d+)?)\s*ml\b',
    caseSensitive: false,
  );
  static const Map<String, double> _massInMcg = {
    'g': 1e6,
    'mg': 1e3,
    'mcg': 1,
    'µg': 1,
    'ug': 1,
  };

  /// The volume rate of an infusion [rate] string, in mL/hr, or null when
  /// the order doesn't hold enough to know it — a weight-based rate such as
  /// mcg/kg/min, or a drug rate with no concentration to divide by.
  ///
  /// "125 mL/hr" is read as it stands. A drug rate ("1000 units/hr",
  /// "8 mcg/min") is divided by the concentration: [concentration] when it
  /// reads as "amount unit / volume mL", else [dose] [unit] over the carrier
  /// bag's volume ("250 mL Normal Saline 0.9%").
  static double? mlPerHour(
    String? rate, {
    String? dose,
    String? unit,
    String? carrierFluid,
    String? concentration,
  }) {
    final m = _rateRe.firstMatch(rate ?? '');
    if (m == null) return null;
    final value = double.parse(m.group(1)!);
    final perHour = m.group(3)!.toLowerCase() == 'min' ? value * 60 : value;
    final rateUnit = m.group(2)!;
    if (_normaliseUnit(rateUnit) == 'ml') return perHour;

    double? amountPerMl;
    String? amountUnit;
    final c = _concentrationRe.firstMatch(concentration ?? '');
    if (c != null) {
      final volume = c.group(3) != null ? double.parse(c.group(3)!) : 1.0;
      amountPerMl = double.parse(c.group(1)!) / volume;
      amountUnit = c.group(2);
    } else {
      final bag = _bagVolumeRe.firstMatch(carrierFluid ?? '');
      final amount = double.tryParse((dose ?? '').trim());
      if (bag != null && amount != null) {
        amountPerMl = amount / double.parse(bag.group(1)!);
        amountUnit = unit;
      }
    }
    if (amountPerMl == null || amountPerMl <= 0 || amountUnit == null) return null;

    final from = _normaliseUnit(rateUnit);
    final to = _normaliseUnit(amountUnit);
    final double ratio;
    if (from == to) {
      ratio = 1;
    } else if (_massInMcg.containsKey(from) && _massInMcg.containsKey(to)) {
      ratio = _massInMcg[from]! / _massInMcg[to]!;
    } else {
      return null;
    }
    return perHour * ratio / amountPerMl;
  }

  static String _normaliseUnit(String unit) {
    final u = unit.trim().toLowerCase();
    if (u == 'u' || u == 'unit' || u == 'units') return 'units';
    return u;
  }
}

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
  final MedicationSchedule schedule;
  final MedicationCourse course;
  final DateTime startAt;
  final DateTime? stopAt;
  final String? indication;
  final ActionPriority priority;
  final String? instructions;
  final DateTime createdAt;
  final DateTime updatedAt;
  final MedicationOrderStatus status;

  // Free-text clinical notes — no structured equivalent, kept as real columns.
  final String? adjustments; // titration parameters
  final String? monitoringRequirements; // e.g. "Check PTT q6h"

  // Live/mutable continuous-infusion runtime state (rate titrations,
  // pause/resume) — grouped into one `infusion_state` jsonb column, distinct
  // from the mostly-static prescribed config on [schedule].
  final MedicationInfusionState? infusionState;

  // What kind of therapy this is and, for fluids, why and what is given
  // (docs/fluid-therapy-design.md §3). [diluentVolumeMl] is the fluid an
  // intermittent drug is given in, which counts towards the fluid balance.
  final TherapyCategory therapyCategory;
  final FluidProfile? fluidProfile;
  final double? diluentVolumeMl;

  /// The drug_products row prescribed, when the drug was picked from the
  /// formulary (docs/pharmacy-portal-design.md §3.1); null for a drug
  /// prescribed by name.
  final String? drugProductId;

  /// That product's strength and form as prescribed, e.g. "500 mg/100 mL
  /// infusion" ([DrugProduct.formulation]), kept beside [medicationName],
  /// which is the generic name. Stored rather than looked up, so a later
  /// formulary edit doesn't change what the order says was prescribed.
  final String? formulation;

  /// Given here and charted on the MAR, or a prescription to take away
  /// ([MedicationOrderKind]). Orders from before prescriptions are
  /// administered.
  final MedicationOrderKind orderKind;

  /// For a prescription, who supplies it; null for an administered order.
  final PrescriptionSupply? supplySource;

  // The pharmacy's check (§3.2). Owned by the database: read here, and never
  // written by an ordinary save (SupabaseDatabaseService drops them).
  final VerificationStatus verificationStatus;
  final String? verifiedBy;
  final String? verifiedById;
  final DateTime? verifiedAt;
  final String? verificationNote;

  /// What the pharmacy has issued to the ward for this order (§3.3). Owned
  /// by the database, like the check.
  final MedicationSupply? supply;

  // --- Computed accessors ---

  /// Active or on hold: an order the ward is still giving.
  bool get isLive => status == MedicationOrderStatus.active || status == MedicationOrderStatus.onHold;

  /// A prescription to take away rather than doses given here.
  bool get isPrescription => orderKind == MedicationOrderKind.prescription;

  /// When the course runs out: its duration or end date, or for a dose
  /// count, the time those doses take on its schedule. Null for a course
  /// that runs until stopped. A prescription ends here, having no doses
  /// charted to count.
  DateTime? get prescriptionEndsAt {
    switch (course.kind) {
      case CourseKind.duration:
        final days = course.durationDays ?? 0;
        final hours = course.durationHours ?? 0;
        return days == 0 && hours == 0 ? null : startAt.add(Duration(days: days, hours: hours));
      case CourseKind.endDate:
        return course.endDateTime ?? stopAt;
      case CourseKind.doseCount:
        final perDay = schedule.dosesPerDay;
        final count = course.maxDoseCount;
        if (perDay == null || perDay <= 0 || count == null) return null;
        return startAt.add(Duration(minutes: (count / perDay * 24 * 60).ceil()));
      case CourseKind.singleDose:
        return startAt.add(const Duration(days: 1));
      case CourseKind.untilDiscontinued:
        return null;
    }
  }
  String get frequency => schedule.formattedSchedule;
  String? get duration => course.formattedCourse;
  MedicationScheduleType get scheduleType => schedule.toScheduleType();
  bool get isStat => schedule.kind == ScheduleKind.oneTime;
  int? get minimumIntervalMinutes => schedule.minIntervalMinutes;
  num? get maxDoseAmountPer24h => schedule.maxDoseAmountPer24h;
  String? get maxDoseUnit => schedule.maxDoseUnit;
  String? get infusionRate => schedule.infusionRate;
  String? get concentration => schedule.concentration;
  String? get carrierFluid => schedule.carrierFluid;
  String? get dosingUnit => schedule.dosingUnit;
  String? get titrationTarget => schedule.titrationTarget;
  String? get minInfusionRate => schedule.minInfusionRate;
  String? get maxInfusionRate => schedule.maxInfusionRate;
  String? get currentInfusionRate => infusionState?.currentRate;
  String? get currentInfusionStatus => infusionState?.status;
  String? get pausedAtRate => infusionState?.pausedAtRate;
  double? get totalVolumeInfusedMl => infusionState?.totalVolumeInfusedMl;

  /// Regenerated legacy display string (was a stored "not used for
  /// enforcement" free-text column) — combines the two structured PRN
  /// ceilings that ARE enforced, [maxDoseAmountPer24h]/[maxDoseUnit] and
  /// [MedicationSchedule.maxDosesPer24h].
  String? get maxDailyDose {
    final parts = <String>[
      if (maxDoseAmountPer24h != null) '${'$maxDoseAmountPer24h ${maxDoseUnit ?? ''}'.trim()} / 24h',
      if (schedule.maxDosesPer24h != null) '${schedule.maxDosesPer24h} doses / 24h',
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }

  // Regimen Versioning / Audit Modifications
  final String? parentOrderId;
  final int version;

  /// Why the prescriber went ahead although this drug runs into the
  /// patient's allergy record. Saved on the order; the database's allergy
  /// gate (20260930100000) refuses an order whose conflicts need one and
  /// have none, and writes it to the order's action trail.
  final String? allergyOverrideReason;

  /// What the database's allergy check found when this order was written
  /// (allergy_conflicts() rows, as JSON), when, and who overrode them. Kept
  /// by the server; the app never sends them. A later order in the same
  /// regimen treats what is here as already acknowledged.
  final List<Map<String, dynamic>> allergyConflicts;
  final DateTime? allergyCheckedAt;
  final String? allergyOverrideById;
  final DateTime? discontinuedAt;
  final String? discontinuedBy;
  final String? discontinuedById;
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
    this.schedule = const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24),
    this.course = const MedicationCourse(kind: CourseKind.untilDiscontinued),
    required this.startAt,
    this.stopAt,
    this.indication,
    this.priority = ActionPriority.routine,
    this.instructions,
    required this.createdAt,
    required this.updatedAt,
    this.status = MedicationOrderStatus.active,
    this.adjustments,
    this.monitoringRequirements,
    this.infusionState,
    this.therapyCategory = TherapyCategory.medication,
    this.fluidProfile,
    this.diluentVolumeMl,
    this.drugProductId,
    this.formulation,
    this.orderKind = MedicationOrderKind.administered,
    this.supplySource,
    this.verificationStatus = VerificationStatus.notRequired,
    this.verifiedBy,
    this.verifiedById,
    this.verifiedAt,
    this.verificationNote,
    this.supply,
    this.parentOrderId,
    this.version = 1,
    this.allergyOverrideReason,
    this.allergyConflicts = const [],
    this.allergyCheckedAt,
    this.allergyOverrideById,
    this.discontinuedAt,
    this.discontinuedBy,
    this.discontinuedById,
    this.discontinueReason,
  });

  String get formattedRegimen {
    if (scheduleType == MedicationScheduleType.prn || schedule.kind == ScheduleKind.prn) {
      return '$medicationName $dose $unit $route PRN (${schedule.prnIndication ?? indication ?? "As Needed"})';
    }
    if (scheduleType == MedicationScheduleType.continuous || schedule.kind == ScheduleKind.continuous) {
      final carrier = (carrierFluid != null && carrierFluid!.isNotEmpty) ? ' in $carrierFluid' : '';
      final rateStr = currentInfusionRate ?? infusionRate ?? 'rate not set';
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
    if (duration != newOrder.duration) {
      diff['Duration'] = {'from': duration ?? 'Ongoing', 'to': newOrder.duration ?? 'Ongoing'};
    }
    if (indication != newOrder.indication) {
      diff['Indication'] = {'from': indication ?? 'None', 'to': newOrder.indication ?? 'None'};
    }
    if (instructions != newOrder.instructions) {
      diff['Instructions'] = {'from': instructions ?? 'None', 'to': newOrder.instructions ?? 'None'};
    }
    if (adjustments != newOrder.adjustments) {
      diff['Titration / Adjustments'] = {'from': adjustments ?? 'None', 'to': newOrder.adjustments ?? 'None'};
    }
    if (!startAt.isAtSameMomentAs(newOrder.startAt)) {
      diff['First Dose / Start Time'] = {
        'from': DateFormat('MMM dd, yyyy HH:mm').format(startAt),
        'to': DateFormat('MMM dd, yyyy HH:mm').format(newOrder.startAt),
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
      'schedule': schedule.toMap(),
      'course': course.toMap(),
      'startAt': AppDateTimeUtils.toUtcIsoRequired(startAt),
      'stopAt': AppDateTimeUtils.toUtcIso(stopAt),
      'indication': indication,
      'priority': priority.name,
      'instructions': instructions,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'status': status.name,
      'adjustments': adjustments,
      'monitoringRequirements': monitoringRequirements,
      'infusionState': infusionState?.toMap(),
      'therapyCategory': therapyCategory.name,
      'fluidProfile': fluidProfile?.toMap(),
      'diluentVolumeMl': diluentVolumeMl,
      // Only when set, so an order prescribed by name writes nothing to a
      // column the database may not have yet (20260911234000).
      if (drugProductId != null) 'drugProductId': drugProductId,
      if (formulation != null) 'formulation': formulation, // likewise (20260913000000)
      // Always, though administered is the column's default: the plan and
      // order functions insert through jsonb_populate_record, which leaves a
      // key the map does not carry null rather than defaulted, and
      // order_kind is not null (20261111100000).
      'orderKind': orderKind.dbValue,
      if (supplySource != null) 'supplySource': supplySource!.dbValue,
      'verificationStatus': verificationStatus.name,
      'verifiedBy': verifiedBy,
      'verifiedById': verifiedById,
      'verifiedAt': AppDateTimeUtils.toUtcIso(verifiedAt),
      'verificationNote': verificationNote,
      'supply': supply?.toMap(),
      'parentOrderId': parentOrderId,
      'version': version,
      'allergyOverrideReason': allergyOverrideReason,
      'allergyConflicts': allergyConflicts,
      'allergyCheckedAt': AppDateTimeUtils.toUtcIso(allergyCheckedAt),
      'allergyOverrideById': allergyOverrideById,
      'discontinuedAt': AppDateTimeUtils.toUtcIso(discontinuedAt),
      'discontinuedBy': discontinuedBy,
      'discontinuedById': discontinuedById,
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

    final stop = AppDateTimeUtils.parseToLocal(map['stopAt']);

    final parsedSchedule = map['schedule'] != null
        ? MedicationSchedule.fromMap(Map<String, dynamic>.from(map['schedule']))
        : (map['frequency'] != null
            ? MedicationSchedule.fromPreset(map['frequency'].toString())
            : const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24));

    final parsedCourse = map['course'] != null
        ? MedicationCourse.fromMap(Map<String, dynamic>.from(map['course']))
        : (stop != null
            ? MedicationCourse(kind: CourseKind.endDate, endDateTime: stop)
            : const MedicationCourse(kind: CourseKind.untilDiscontinued));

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
      schedule: parsedSchedule,
      course: parsedCourse,
      startAt: AppDateTimeUtils.parseToLocal(map['startAt']) ??
          AppDateTimeUtils.parseToLocal(map['createdAt']) ??
          DateTime.now(),
      stopAt: stop,
      indication: map['indication'],
      priority: ActionPriority.fromString(map['priority']),
      instructions: map['instructions'] ?? map['clinicalNotes'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      status: MedicationOrderStatus.fromString(map['status']),
      adjustments: map['adjustments'],
      monitoringRequirements: map['monitoringRequirements'],
      infusionState: map['infusionState'] != null
          ? MedicationInfusionState.fromMap(Map<String, dynamic>.from(map['infusionState']))
          : null,
      therapyCategory: TherapyCategory.fromString(map['therapyCategory']?.toString()),
      fluidProfile: FluidProfile.tryFromMap(map['fluidProfile']),
      diluentVolumeMl: (map['diluentVolumeMl'] as num?)?.toDouble(),
      drugProductId: map['drugProductId']?.toString(),
      formulation: map['formulation']?.toString(),
      orderKind: MedicationOrderKind.fromString(map['orderKind']?.toString()),
      supplySource: PrescriptionSupply.fromString(map['supplySource']?.toString()),
      verificationStatus: VerificationStatus.fromString(map['verificationStatus']?.toString()),
      verifiedBy: map['verifiedBy']?.toString(),
      verifiedById: map['verifiedById']?.toString(),
      verifiedAt: AppDateTimeUtils.parseToLocal(map['verifiedAt']),
      verificationNote: map['verificationNote']?.toString(),
      supply: MedicationSupply.tryFromMap(map['supply']),
      parentOrderId: map['parentOrderId'],
      version: (map['version'] as num?)?.toInt() ?? 1,
      allergyOverrideReason: map['allergyOverrideReason'] as String?,
      allergyConflicts: [
        for (final c in (map['allergyConflicts'] as List?) ?? const [])
          if (c is Map) Map<String, dynamic>.from(c),
      ],
      allergyCheckedAt: AppDateTimeUtils.parseToLocal(map['allergyCheckedAt']),
      allergyOverrideById: map['allergyOverrideById']?.toString(),
      discontinuedAt: AppDateTimeUtils.parseToLocal(map['discontinuedAt']),
      discontinuedBy: map['discontinuedBy'],
      discontinuedById: map['discontinuedById'],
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
    MedicationSchedule? schedule,
    MedicationCourse? course,
    DateTime? startAt,
    DateTime? stopAt,
    String? indication,
    ActionPriority? priority,
    String? instructions,
    DateTime? createdAt,
    DateTime? updatedAt,
    MedicationOrderStatus? status,
    String? adjustments,
    String? monitoringRequirements,
    Object? infusionState = _unset,
    TherapyCategory? therapyCategory,
    Object? fluidProfile = _unset,
    Object? diluentVolumeMl = _unset,
    Object? drugProductId = _unset,
    Object? formulation = _unset,
    MedicationOrderKind? orderKind,
    Object? supplySource = _unset,
    VerificationStatus? verificationStatus,
    Object? verifiedBy = _unset,
    Object? verifiedById = _unset,
    Object? verifiedAt = _unset,
    Object? verificationNote = _unset,
    Object? supply = _unset,
    String? allergyOverrideReason,
    bool clearAllergyOverride = false,
    List<Map<String, dynamic>>? allergyConflicts,
    DateTime? allergyCheckedAt,
    String? allergyOverrideById,
    String? parentOrderId,
    int? version,
    DateTime? discontinuedAt,
    String? discontinuedBy,
    String? discontinuedById,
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
      schedule: schedule ?? this.schedule,
      course: course ?? this.course,
      startAt: startAt ?? this.startAt,
      stopAt: stopAt ?? this.stopAt,
      indication: indication ?? this.indication,
      priority: priority ?? this.priority,
      instructions: instructions ?? this.instructions,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      status: status ?? this.status,
      adjustments: adjustments ?? this.adjustments,
      monitoringRequirements: monitoringRequirements ?? this.monitoringRequirements,
      infusionState: identical(infusionState, _unset)
          ? this.infusionState
          : infusionState as MedicationInfusionState?,
      therapyCategory: therapyCategory ?? this.therapyCategory,
      fluidProfile: identical(fluidProfile, _unset) ? this.fluidProfile : fluidProfile as FluidProfile?,
      diluentVolumeMl: identical(diluentVolumeMl, _unset)
          ? this.diluentVolumeMl
          : (diluentVolumeMl as num?)?.toDouble(),
      drugProductId: identical(drugProductId, _unset) ? this.drugProductId : drugProductId as String?,
      formulation: identical(formulation, _unset) ? this.formulation : formulation as String?,
      orderKind: orderKind ?? this.orderKind,
      supplySource: identical(supplySource, _unset) ? this.supplySource : supplySource as PrescriptionSupply?,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      verifiedBy: identical(verifiedBy, _unset) ? this.verifiedBy : verifiedBy as String?,
      verifiedById: identical(verifiedById, _unset) ? this.verifiedById : verifiedById as String?,
      verifiedAt: identical(verifiedAt, _unset) ? this.verifiedAt : verifiedAt as DateTime?,
      verificationNote:
          identical(verificationNote, _unset) ? this.verificationNote : verificationNote as String?,
      supply: identical(supply, _unset) ? this.supply : supply as MedicationSupply?,
      parentOrderId: parentOrderId ?? this.parentOrderId,
      version: version ?? this.version,
      allergyOverrideReason:
          clearAllergyOverride ? null : (allergyOverrideReason ?? this.allergyOverrideReason),
      allergyConflicts: allergyConflicts ?? this.allergyConflicts,
      allergyCheckedAt: allergyCheckedAt ?? this.allergyCheckedAt,
      allergyOverrideById: clearAllergyOverride ? null : (allergyOverrideById ?? this.allergyOverrideById),
      discontinuedAt: discontinuedAt ?? this.discontinuedAt,
      discontinuedBy: discontinuedBy ?? this.discontinuedBy,
      discontinuedById: discontinuedById ?? this.discontinuedById,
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
  final String? administeredById;
  /// The witness's badge-and-PIN check, sent with the dose for the database
  /// to take the witness from (attest_witness). Not stored: the record's
  /// [witnessId] is what the database read from it.
  final String? witnessAttestationId;
  final String? witnessId;
  final String? doseGiven;
  final String? administeredDoseUnit;
  final String? routeUsed;
  final AdministrationStatus status;
  final String? reasonNotGiven;
  final String? notes;
  final DateTime createdAt;

  // Structured infusion and fluid detail (docs/fluid-therapy-design.md §3.5).
  final String? eventType; // start, titrate, bagChange, pause, resume, stop, ...
  final double? rateMlPerHr; // the rate this event set, as a volume
  final double? volumeMl; // the fluid this record put into the patient
  final double? bagVolumeMl;
  final String? lotNumber;
  final String? bloodUnitNumber;

  /// The bag in the registry. A transfusion start is refused without it
  /// (record_transfusion_event): a typed number is not enough.
  final String? bloodUnitId;
  final String? lineSite;

  /// A PRN dose: what it was given for, how the patient was before it, when
  /// its effect is to be looked at, and what was found
  /// (record_prn_reassessment, 20261219200002). Read, never written back.
  final String? prnReason;
  final String? preDoseAssessment;
  final DateTime? reassessDueAt;
  final DateTime? reassessedAt;
  final String? reassessment;
  final String? reassessedByName;

  /// A PRN dose whose effect nobody has looked at yet.
  bool get awaitsReassessment => reassessDueAt != null && reassessedAt == null;
  final String? device;

  // Audit trail for corrections
  final bool isAmended;
  final String? amendedById;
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
    this.administeredById,
    this.witnessId,
    this.witnessAttestationId,
    this.doseGiven,
    this.administeredDoseUnit,
    this.routeUsed,
    required this.status,
    this.reasonNotGiven,
    this.notes,
    required this.createdAt,
    this.eventType,
    this.rateMlPerHr,
    this.volumeMl,
    this.bagVolumeMl,
    this.lotNumber,
    this.bloodUnitNumber,
    this.bloodUnitId,
    this.lineSite,
    this.prnReason,
    this.preDoseAssessment,
    this.reassessDueAt,
    this.reassessedAt,
    this.reassessment,
    this.reassessedByName,
    this.device,
    this.isAmended = false,
    this.amendedById,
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
      'scheduledTime': AppDateTimeUtils.toUtcIso(scheduledTime),
      'administeredTime': AppDateTimeUtils.toUtcIso(administeredTime),
      'administeredById': administeredById,
      'witnessId': witnessId,
      // Sent, never stored: the database consumes it.
      if (witnessAttestationId != null) 'witnessAttestationId': witnessAttestationId,
      'doseGiven': doseGiven,
      'administeredDoseUnit': administeredDoseUnit,
      'routeUsed': routeUsed,
      'status': status.name,
      'reasonNotGiven': reasonNotGiven,
      'notes': notes,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'eventType': eventType,
      'rateMlPerHr': rateMlPerHr,
      'volumeMl': volumeMl,
      'bagVolumeMl': bagVolumeMl,
      'lotNumber': lotNumber,
      'bloodUnitNumber': bloodUnitNumber,
      'bloodUnitId': bloodUnitId,
      'lineSite': lineSite,
      'device': device,
      if (prnReason != null) 'prnReason': prnReason,
      if (preDoseAssessment != null) 'preDoseAssessment': preDoseAssessment,
      if (reassessDueAt != null) 'reassessDueAt': AppDateTimeUtils.toUtcIso(reassessDueAt),
      if (reassessedAt != null) 'reassessedAt': AppDateTimeUtils.toUtcIso(reassessedAt),
      if (reassessment != null) 'reassessment': reassessment,
      if (reassessedByName != null) 'reassessedByName': reassessedByName,
      'isAmended': isAmended,
      'amendedById': amendedById,
      'amendmentReason': amendmentReason,
      'amendedAt': AppDateTimeUtils.toUtcIso(amendedAt),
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
      scheduledTime: AppDateTimeUtils.parseToLocal(map['scheduledTime']),
      administeredTime: AppDateTimeUtils.parseToLocal(map['administeredTime']),
      administeredById: map['administeredById'],
      witnessId: map['witnessId'],
      doseGiven: map['doseGiven'],
      administeredDoseUnit: map['administeredDoseUnit'],
      routeUsed: map['routeUsed'],
      status: AdministrationStatus.fromString(map['status']),
      reasonNotGiven: map['reasonNotGiven'],
      notes: map['notes'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      eventType: map['eventType']?.toString(),
      rateMlPerHr: (map['rateMlPerHr'] as num?)?.toDouble(),
      volumeMl: (map['volumeMl'] as num?)?.toDouble(),
      bagVolumeMl: (map['bagVolumeMl'] as num?)?.toDouble(),
      lotNumber: map['lotNumber']?.toString(),
      bloodUnitNumber: map['bloodUnitNumber']?.toString(),
      bloodUnitId: map['bloodUnitId']?.toString(),
      lineSite: map['lineSite']?.toString(),
      prnReason: map['prnReason']?.toString(),
      preDoseAssessment: map['preDoseAssessment']?.toString(),
      reassessDueAt: AppDateTimeUtils.parseToLocal(map['reassessDueAt']),
      reassessedAt: AppDateTimeUtils.parseToLocal(map['reassessedAt']),
      reassessment: map['reassessment']?.toString(),
      reassessedByName: map['reassessedByName']?.toString(),
      device: map['device']?.toString(),
      isAmended: map['isAmended'] ?? false,
      amendedById: map['amendedById'],
      amendmentReason: map['amendmentReason'],
      amendedAt: AppDateTimeUtils.parseToLocal(map['amendedAt']),
    );
  }

  MedicationAdministrationRecord copyWith({
    String? id,
    String? doseOccurrenceId,
    String? medicationName,
    String? patientId,
    String? encounterId,
    DateTime? scheduledTime,
    String? administeredById,
    String? witnessId,
    DateTime? administeredTime,
    AdministrationStatus? status,
    DateTime? createdAt,
    bool? isAmended,
    String? amendedById,
    String? amendmentReason,
    DateTime? amendedAt,
    String? eventType,
    double? rateMlPerHr,
    double? volumeMl,
    String? notes,
  }) {
    return MedicationAdministrationRecord(
      id: id ?? this.id,
      medicationOrderId: medicationOrderId,
      doseOccurrenceId: doseOccurrenceId ?? this.doseOccurrenceId,
      medicationName: medicationName ?? this.medicationName,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      scheduledTime: scheduledTime ?? this.scheduledTime,
      administeredTime: administeredTime ?? this.administeredTime,
      administeredById: administeredById ?? this.administeredById,
      witnessId: witnessId ?? this.witnessId,
      witnessAttestationId: witnessAttestationId,
      doseGiven: doseGiven,
      administeredDoseUnit: administeredDoseUnit,
      routeUsed: routeUsed,
      status: status ?? this.status,
      reasonNotGiven: reasonNotGiven,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      eventType: eventType ?? this.eventType,
      rateMlPerHr: rateMlPerHr ?? this.rateMlPerHr,
      volumeMl: volumeMl ?? this.volumeMl,
      bagVolumeMl: bagVolumeMl,
      lotNumber: lotNumber,
      bloodUnitNumber: bloodUnitNumber,
      bloodUnitId: bloodUnitId,
      lineSite: lineSite,
      device: device,
      prnReason: prnReason,
      preDoseAssessment: preDoseAssessment,
      reassessDueAt: reassessDueAt,
      reassessedAt: reassessedAt,
      reassessment: reassessment,
      reassessedByName: reassessedByName,
      isAmended: isAmended ?? this.isAmended,
      amendedById: amendedById ?? this.amendedById,
      amendmentReason: amendmentReason ?? this.amendmentReason,
      amendedAt: amendedAt ?? this.amendedAt,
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
  add,
  start,
  adjust,
  hold,
  resume,
  stop,
  autoComplete,
  prnOverride,
  holdOverride,
  allergyOverride,
  verify,
  query,
  dispense,
  dispenseReturn;

  String get displayName {
    switch (this) {
      case MedicationOrderActionType.add:
        return 'ADD';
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
      case MedicationOrderActionType.holdOverride:
        return 'HOLD OVERRIDE';
      case MedicationOrderActionType.allergyOverride:
        return 'ALLERGY OVERRIDE';
      case MedicationOrderActionType.verify:
        return 'VERIFIED';
      case MedicationOrderActionType.query:
        return 'PHARMACY QUERY';
      case MedicationOrderActionType.dispense:
        return 'DISPENSED';
      case MedicationOrderActionType.dispenseReturn:
        return 'RETURNED TO PHARMACY';
    }
  }

  static MedicationOrderActionType fromString(String? value) {
    if (value == null) return MedicationOrderActionType.add;
    final lower = value.toLowerCase().trim();
    for (final type in MedicationOrderActionType.values) {
      if (type.name.toLowerCase() == lower || type.displayName.toLowerCase() == lower) {
        return type;
      }
    }
    return MedicationOrderActionType.add;
  }
}

/// Audit log record representing a medication order lifecycle action (START, ADJUST, HOLD, RESUME, STOP).
class MedicationOrderActionLog {
  final String id;
  final String medicationOrderId;
  final String medicationName;
  final MedicationOrderActionType actionType;
  final String? performedById;
  final DateTime performedAt;
  final String? reason;
  final Map<String, Map<String, String>>? changes;
  final String? notes;
  final String? planId;

  MedicationOrderActionLog({
    required this.id,
    required this.medicationOrderId,
    required this.medicationName,
    required this.actionType,
    this.performedById,
    required this.performedAt,
    this.reason,
    this.changes,
    this.notes,
    this.planId,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'medicationOrderId': medicationOrderId,
      'medicationName': medicationName,
      'actionType': actionType.name,
      'performedById': performedById,
      'performedAt': AppDateTimeUtils.toUtcIsoRequired(performedAt),
      'reason': reason,
      'changes': changes,
      'notes': notes,
      'planId': planId,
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
      medicationOrderId: map['medicationOrderId'] ?? map['medication_order_id'] ?? '',
      medicationName: map['medicationName'] ?? map['medication_name'] ?? 'Medication',
      actionType: MedicationOrderActionType.fromString(map['actionType'] ?? map['action_type']),
      performedById: map['performedById'] ?? map['performed_by_id'],
      performedAt: AppDateTimeUtils.parseToLocalRequired(map['performedAt'] ?? map['performed_at']),
      reason: map['reason']?.toString(),
      changes: parsedChanges,
      notes: map['notes']?.toString(),
      planId: map['planId']?.toString() ?? map['plan_id']?.toString(),
    );
  }
}



/// What a nurse said when a dose went past a check, sent with the dose to
/// record_medication_administration (20261215200000), which checks again
/// and writes the override records itself. Each reason belongs to its own
/// check: a PRN reason never stands in for a hold reason.
class MedicationDoseOverrides {
  /// Why a held order was given.
  final String? holdReason;

  /// Why a PRN dose was given past its interval or 24-hour ceiling.
  final String? prnReason;

  /// The nurse saw the allergy the drug runs into.
  final bool allergyAcknowledged;

  /// Why it was given anyway; needed for an allergy recorded since the order.
  final String? allergyReason;

  /// Why it was given although one of its hold parameters was met.
  final String? holdParameterReason;

  /// Why a scheduled dose was given before its slot's window.
  final String? earlyReason;

  const MedicationDoseOverrides({
    this.holdReason,
    this.prnReason,
    this.allergyAcknowledged = false,
    this.allergyReason,
    this.holdParameterReason,
    this.earlyReason,
  });

  static String? _clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();

  Map<String, dynamic> toJson() => {
        if (_clean(holdReason) != null) 'holdReason': _clean(holdReason),
        if (_clean(prnReason) != null) 'prnReason': _clean(prnReason),
        if (allergyAcknowledged) 'allergyAcknowledged': true,
        if (_clean(allergyReason) != null) 'allergyReason': _clean(allergyReason),
        if (_clean(holdParameterReason) != null) 'holdParameterReason': _clean(holdParameterReason),
        if (_clean(earlyReason) != null) 'earlyReason': _clean(earlyReason),
      };
}

/// The database refused to chart a dose (record_medication_administration):
/// [kind] says which check - order_closed, order_on_hold, duplicate_dose,
/// prn_limit, future_time, too_old - and [message] says it in words.
class DoseChartingRefused implements Exception {
  final String? kind;
  final String message;

  /// For duplicate_dose: the dose already charted.
  final String? existingId;

  const DoseChartingRefused(this.message, {this.kind, this.existingId});

  @override
  String toString() => message;
}

/// One correction of a charted dose (medication_administration_amendments,
/// 20261218200000): from what, to what, why, by whom and when. Kept, never
/// changed.
class DoseAmendment {
  final String id;
  final String administrationId;
  final AdministrationStatus fromStatus;
  final AdministrationStatus toStatus;
  final String? fromDose;
  final String? toDose;
  final String reason;
  final String? amendedById;
  final String? amendedByName;
  final DateTime amendedAt;

  const DoseAmendment({
    required this.id,
    required this.administrationId,
    required this.fromStatus,
    required this.toStatus,
    this.fromDose,
    this.toDose,
    required this.reason,
    this.amendedById,
    this.amendedByName,
    required this.amendedAt,
  });

  factory DoseAmendment.fromMap(Map<String, dynamic> map) => DoseAmendment(
        id: map['id'] as String,
        administrationId: map['administrationId'] as String,
        fromStatus: AdministrationStatus.fromString(map['fromStatus'] as String?),
        toStatus: AdministrationStatus.fromString(map['toStatus'] as String?),
        fromDose: map['fromDose'] as String?,
        toDose: map['toDose'] as String?,
        reason: (map['reason'] as String?) ?? '',
        amendedById: map['amendedBy'] as String?,
        amendedByName: map['amendedByName'] as String?,
        amendedAt: DateTime.tryParse('${map['amendedAt']}')?.toLocal() ?? DateTime.now(),
      );
}

/// Where an injection goes (record_medication_administration, 20261219200001).
/// An IM or SC dose is charted with its site, for rotation and for the site
/// to look at when a reaction follows.
abstract final class InjectionSites {
  static String _norm(String route) => route.toUpperCase().replaceAll(RegExp('[^A-Z]'), '');

  static const _intramuscular = {'IM', 'INTRAMUSCULAR'};
  static const _subcutaneous = {'SC', 'SQ', 'SUBQ', 'SUBCUT', 'SUBCUTANEOUS'};
  static const _intradermal = {'ID', 'INTRADERMAL'};

  /// Whether a dose by [route] is an injection whose site is charted.
  static bool isInjection(String route) {
    final r = _norm(route);
    return _intramuscular.contains(r) || _subcutaneous.contains(r) || _intradermal.contains(r);
  }

  /// The usual sites for [route], left and right.
  static List<String> optionsFor(String route) {
    final r = _norm(route);
    if (_intramuscular.contains(r)) {
      return const [
        'Deltoid, left',
        'Deltoid, right',
        'Ventrogluteal, left',
        'Ventrogluteal, right',
        'Vastus lateralis, left',
        'Vastus lateralis, right',
      ];
    }
    if (_subcutaneous.contains(r)) {
      return const [
        'Abdomen, left',
        'Abdomen, right',
        'Upper arm, left',
        'Upper arm, right',
        'Thigh, left',
        'Thigh, right',
      ];
    }
    if (_intradermal.contains(r)) {
      return const ['Forearm, left', 'Forearm, right'];
    }
    return const [];
  }
}
