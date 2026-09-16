import '../../app/utils/app_datetime_utils.dart';

// A timed row of what a stoma is doing. Hangs off a StomaPathway the way a
// partograph observation hangs off a labour, and carries the encounter it was
// recorded on so the chart can show the visit it belongs to.
//
// patient_id is copied down from the pathway so realtime streams can filter
// on it without a join - the same trick labour_records uses.

enum EffluentConsistency {
  none('None'),
  liquid('Liquid'),
  porridge('Porridge'),
  formed('Formed');

  const EffluentConsistency(this.displayName);
  final String displayName;

  static EffluentConsistency? fromString(String? value) {
    for (final c in EffluentConsistency.values) {
      if (c.name == value) return c;
    }
    return null;
  }
}

enum PeristomalSkin {
  intact('Intact'),
  erythema('Erythema'),
  excoriated('Excoriated'),
  ulcerated('Ulcerated');

  const PeristomalSkin(this.displayName);
  final String displayName;

  static PeristomalSkin? fromString(String? value) {
    for (final s in PeristomalSkin.values) {
      if (s.name == value) return s;
    }
    return null;
  }
}

class StomaObservation {
  final String id;
  final String pathwayId;
  final String patientId;
  final String? encounterId;
  final DateTime observedAt;

  /// The two that decide whether the bowel has woken up.
  final bool? flatusPassed;
  final bool? stoolPassed;

  final int? outputMl;
  final EffluentConsistency? effluentConsistency;
  final bool? applianceLeak;
  final PeristomalSkin? peristomalSkin;
  final String? notes;

  final String? recordedBy;
  final String? recordedByName;
  final DateTime createdAt;

  StomaObservation({
    required this.id,
    required this.pathwayId,
    required this.patientId,
    this.encounterId,
    required this.observedAt,
    this.flatusPassed,
    this.stoolPassed,
    this.outputMl,
    this.effluentConsistency,
    this.applianceLeak,
    this.peristomalSkin,
    this.notes,
    this.recordedBy,
    this.recordedByName,
    required this.createdAt,
  });

  StomaObservation copyWith({
    String? id,
    String? pathwayId,
    String? patientId,
    String? encounterId,
    DateTime? observedAt,
    bool? flatusPassed,
    bool? stoolPassed,
    int? outputMl,
    EffluentConsistency? effluentConsistency,
    bool? applianceLeak,
    PeristomalSkin? peristomalSkin,
    String? notes,
    String? recordedBy,
    String? recordedByName,
    DateTime? createdAt,
  }) {
    return StomaObservation(
      id: id ?? this.id,
      pathwayId: pathwayId ?? this.pathwayId,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      observedAt: observedAt ?? this.observedAt,
      flatusPassed: flatusPassed ?? this.flatusPassed,
      stoolPassed: stoolPassed ?? this.stoolPassed,
      outputMl: outputMl ?? this.outputMl,
      effluentConsistency: effluentConsistency ?? this.effluentConsistency,
      applianceLeak: applianceLeak ?? this.applianceLeak,
      peristomalSkin: peristomalSkin ?? this.peristomalSkin,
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
        'flatusPassed': flatusPassed,
        'stoolPassed': stoolPassed,
        'outputMl': outputMl,
        'effluentConsistency': effluentConsistency?.name,
        'applianceLeak': applianceLeak,
        'peristomalSkin': peristomalSkin?.name,
        'notes': notes,
        'recordedBy': recordedBy,
        'recordedByName': recordedByName,
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      };

  factory StomaObservation.fromMap(Map<String, dynamic> map, {String? docId}) {
    return StomaObservation(
      id: docId ?? map['id'] ?? '',
      pathwayId: (map['pathwayId'] ?? map['pathway_id'] ?? '').toString(),
      patientId: (map['patientId'] ?? map['patient_id'] ?? '').toString(),
      encounterId: map['encounterId'] ?? map['encounter_id'],
      observedAt: AppDateTimeUtils.parseToLocalRequired(
          map['observedAt'] ?? map['observed_at']),
      flatusPassed: map['flatusPassed'] ?? map['flatus_passed'],
      stoolPassed: map['stoolPassed'] ?? map['stool_passed'],
      outputMl: ((map['outputMl'] ?? map['output_ml']) as num?)?.toInt(),
      effluentConsistency: EffluentConsistency.fromString(
          map['effluentConsistency'] ?? map['effluent_consistency']),
      applianceLeak: map['applianceLeak'] ?? map['appliance_leak'],
      peristomalSkin: PeristomalSkin.fromString(
          map['peristomalSkin'] ?? map['peristomal_skin']),
      notes: map['notes'],
      recordedBy: map['recordedBy'] ?? map['recorded_by'],
      recordedByName: map['recordedByName'] ?? map['recorded_by_name'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(
          map['createdAt'] ?? map['created_at']),
    );
  }
}
