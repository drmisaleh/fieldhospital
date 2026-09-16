import '../../app/utils/app_datetime_utils.dart';

// A timed row of what a residual limb is doing: the shrinkage curve that says
// when a socket can be cast, and the phantom pain score beside it.

enum StumpWoundCondition {
  healed('Healed'),
  healing('Healing'),
  dehisced('Dehisced'),
  infected('Infected'),
  necrotic('Necrotic');

  const StumpWoundCondition(this.displayName);
  final String displayName;

  static StumpWoundCondition? fromString(String? value) {
    for (final c in StumpWoundCondition.values) {
      if (c.name == value) return c;
    }
    return null;
  }
}

class StumpObservation {
  final String id;
  final String pathwayId;
  final String patientId;
  final String? encounterId;
  final DateTime observedAt;

  final double? circumferenceCm;

  /// Where on the limb the tape went. A circumference means nothing without
  /// it, so a trend can only be drawn from readings taken at one distance.
  final double? measuredAtCmFromScar;

  /// 0-10, the same scale as a vital sign's pain score.
  final int? phantomPainScore;

  final StumpWoundCondition? woundCondition;
  final bool? wrappingApplied;
  final String? notes;

  final String? recordedBy;
  final String? recordedByName;
  final DateTime createdAt;

  StumpObservation({
    required this.id,
    required this.pathwayId,
    required this.patientId,
    this.encounterId,
    required this.observedAt,
    this.circumferenceCm,
    this.measuredAtCmFromScar,
    this.phantomPainScore,
    this.woundCondition,
    this.wrappingApplied,
    this.notes,
    this.recordedBy,
    this.recordedByName,
    required this.createdAt,
  });

  StumpObservation copyWith({
    String? id,
    String? pathwayId,
    String? patientId,
    String? encounterId,
    DateTime? observedAt,
    double? circumferenceCm,
    double? measuredAtCmFromScar,
    int? phantomPainScore,
    StumpWoundCondition? woundCondition,
    bool? wrappingApplied,
    String? notes,
    String? recordedBy,
    String? recordedByName,
    DateTime? createdAt,
  }) {
    return StumpObservation(
      id: id ?? this.id,
      pathwayId: pathwayId ?? this.pathwayId,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      observedAt: observedAt ?? this.observedAt,
      circumferenceCm: circumferenceCm ?? this.circumferenceCm,
      measuredAtCmFromScar:
          measuredAtCmFromScar ?? this.measuredAtCmFromScar,
      phantomPainScore: phantomPainScore ?? this.phantomPainScore,
      woundCondition: woundCondition ?? this.woundCondition,
      wrappingApplied: wrappingApplied ?? this.wrappingApplied,
      notes: notes ?? this.notes,
      recordedBy: recordedBy ?? this.recordedBy,
      recordedByName: recordedByName ?? this.recordedByName,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'pathwayId': pathwayId,
        'patientId': patientId,
        'encounterId': encounterId,
        'observedAt': AppDateTimeUtils.toUtcIsoRequired(observedAt),
        'circumferenceCm': circumferenceCm,
        'measuredAtCmFromScar': measuredAtCmFromScar,
        'phantomPainScore': phantomPainScore,
        'woundCondition': woundCondition?.name,
        'wrappingApplied': wrappingApplied,
        'notes': notes,
        'recordedBy': recordedBy,
        'recordedByName': recordedByName,
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      };

  factory StumpObservation.fromMap(Map<String, dynamic> map, {String? docId}) {
    return StumpObservation(
      id: docId ?? map['id'] ?? '',
      pathwayId: (map['pathwayId'] ?? map['pathway_id'] ?? '').toString(),
      patientId: (map['patientId'] ?? map['patient_id'] ?? '').toString(),
      encounterId: map['encounterId'] ?? map['encounter_id'],
      observedAt: AppDateTimeUtils.parseToLocalRequired(
          map['observedAt'] ?? map['observed_at']),
      circumferenceCm:
          ((map['circumferenceCm'] ?? map['circumference_cm']) as num?)
              ?.toDouble(),
      measuredAtCmFromScar: ((map['measuredAtCmFromScar'] ??
              map['measured_at_cm_from_scar']) as num?)
          ?.toDouble(),
      phantomPainScore:
          ((map['phantomPainScore'] ?? map['phantom_pain_score']) as num?)
              ?.toInt(),
      woundCondition: StumpWoundCondition.fromString(
          map['woundCondition'] ?? map['wound_condition']),
      wrappingApplied: map['wrappingApplied'] ?? map['wrapping_applied'],
      notes: map['notes'],
      recordedBy: map['recordedBy'] ?? map['recorded_by'],
      recordedByName: map['recordedByName'] ?? map['recorded_by_name'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(
          map['createdAt'] ?? map['created_at']),
    );
  }
}
