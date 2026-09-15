import '../../app/utils/app_datetime_utils.dart';

// A labour managed on an encounter, and the timed observations its
// partograph plots (WHO modified partograph).

enum LabourStatus {
  active('In labour'),
  delivered('Delivered'),
  transferred('Transferred'),
  ended('Ended');

  const LabourStatus(this.displayName);
  final String displayName;

  static LabourStatus fromString(String? value) =>
      LabourStatus.values.firstWhere((s) => s.name == value, orElse: () => LabourStatus.active);
}

class LabourRecord {
  final String id;
  final String pregnancyId;
  final String encounterId;
  final String patientId;
  final LabourStatus status;

  /// Kept by the database: the first observation at 4 cm or more.
  final DateTime? activePhaseAt;
  final DateTime? membranesRupturedAt;
  final String? notes;
  final DateTime createdAt;

  const LabourRecord({
    required this.id,
    required this.pregnancyId,
    required this.encounterId,
    required this.patientId,
    this.status = LabourStatus.active,
    this.activePhaseAt,
    this.membranesRupturedAt,
    this.notes,
    required this.createdAt,
  });

  bool get isOpen => status == LabourStatus.active;

  LabourRecord copyWith({LabourStatus? status, DateTime? membranesRupturedAt, String? notes}) {
    return LabourRecord(
      id: id,
      pregnancyId: pregnancyId,
      encounterId: encounterId,
      patientId: patientId,
      status: status ?? this.status,
      activePhaseAt: activePhaseAt,
      membranesRupturedAt: membranesRupturedAt ?? this.membranesRupturedAt,
      notes: notes ?? this.notes,
      createdAt: createdAt,
    );
  }

  /// The row to write. active_phase_at is the database's; patient_id is
  /// taken from the pregnancy there too, but is sent for a readable row.
  Map<String, dynamic> toMap() => {
        'id': id,
        'pregnancyId': pregnancyId,
        'encounterId': encounterId,
        'patientId': patientId,
        'status': status.name,
        'membranesRupturedAt': AppDateTimeUtils.toUtcIso(membranesRupturedAt),
        'notes': notes,
      };

  factory LabourRecord.fromMap(Map<String, dynamic> map, {String? docId}) {
    return LabourRecord(
      id: docId ?? map['id'] ?? '',
      pregnancyId: map['pregnancyId'] ?? map['pregnancy_id'] ?? '',
      encounterId: map['encounterId'] ?? map['encounter_id'] ?? '',
      patientId: map['patientId'] ?? map['patient_id'] ?? '',
      status: LabourStatus.fromString(map['status']),
      activePhaseAt: AppDateTimeUtils.parseToLocal(map['activePhaseAt'] ?? map['active_phase_at']),
      membranesRupturedAt:
          AppDateTimeUtils.parseToLocal(map['membranesRupturedAt'] ?? map['membranes_ruptured_at']),
      notes: map['notes'],
      createdAt: AppDateTimeUtils.parseToLocal(map['createdAt'] ?? map['created_at']) ?? DateTime.now(),
    );
  }
}

/// State of the amniotic fluid, with the partograph's single-letter code.
enum Liquor {
  intact('I', 'Membranes intact'),
  clear('C', 'Clear'),
  meconium('M', 'Meconium-stained'),
  blood('B', 'Blood-stained'),
  absent('A', 'Absent');

  const Liquor(this.code, this.displayName);
  final String code;
  final String displayName;

  static Liquor? fromString(String? value) {
    for (final l in Liquor.values) {
      if (l.name == value) return l;
    }
    return null;
  }
}

class PartographObservation {
  final String id;
  final String labourId;
  final DateTime observedAt;
  final int? fetalHeartRate;
  final Liquor? liquor;

  /// 0 none, 1 sutures apposed, 2 overlapped but reducible, 3 not reducible.
  final int? moulding;
  final double? cervixCm;

  /// Fifths of the head palpable above the brim, 5 down to 0.
  final int? descentFifths;

  /// Contractions in 10 minutes, and how long each lasts.
  final int? contractionCount;
  final int? contractionSeconds;
  final int? maternalPulse;
  final int? systolic;
  final int? diastolic;
  final double? temperature;
  final String? urineProtein;
  final String? urineAcetone;
  final int? urineVolumeMl;
  final double? oxytocinUnitsPerL;
  final int? oxytocinDropsPerMin;
  final String? drugsGiven;
  final String? notes;
  final String? recordedByName;

  const PartographObservation({
    required this.id,
    required this.labourId,
    required this.observedAt,
    this.fetalHeartRate,
    this.liquor,
    this.moulding,
    this.cervixCm,
    this.descentFifths,
    this.contractionCount,
    this.contractionSeconds,
    this.maternalPulse,
    this.systolic,
    this.diastolic,
    this.temperature,
    this.urineProtein,
    this.urineAcetone,
    this.urineVolumeMl,
    this.oxytocinUnitsPerL,
    this.oxytocinDropsPerMin,
    this.drugsGiven,
    this.notes,
    this.recordedByName,
  });

  String? get bloodPressure => systolic != null && diastolic != null ? '$systolic/$diastolic' : null;

  Map<String, dynamic> toMap() => {
        'id': id,
        'labourId': labourId,
        'observedAt': AppDateTimeUtils.toUtcIsoRequired(observedAt),
        'fetalHeartRate': fetalHeartRate,
        'liquor': liquor?.name,
        'moulding': moulding,
        'cervixCm': cervixCm,
        'descentFifths': descentFifths,
        'contractionCount': contractionCount,
        'contractionSeconds': contractionSeconds,
        'maternalPulse': maternalPulse,
        'systolic': systolic,
        'diastolic': diastolic,
        'temperature': temperature,
        'urineProtein': urineProtein,
        'urineAcetone': urineAcetone,
        'urineVolumeMl': urineVolumeMl,
        'oxytocinUnitsPerL': oxytocinUnitsPerL,
        'oxytocinDropsPerMin': oxytocinDropsPerMin,
        'drugsGiven': drugsGiven,
        'notes': notes,
        'recordedByName': recordedByName,
      };

  factory PartographObservation.fromMap(Map<String, dynamic> map, {String? docId}) {
    int? asInt(dynamic v) => (v as num?)?.toInt();
    double? asDouble(dynamic v) => v == null ? null : double.tryParse(v.toString());
    dynamic pick(String camel, String snake) => map[camel] ?? map[snake];
    return PartographObservation(
      id: docId ?? map['id'] ?? '',
      labourId: pick('labourId', 'labour_id') ?? '',
      observedAt: AppDateTimeUtils.parseToLocalRequired(pick('observedAt', 'observed_at')),
      fetalHeartRate: asInt(pick('fetalHeartRate', 'fetal_heart_rate')),
      liquor: Liquor.fromString(map['liquor']),
      moulding: asInt(map['moulding']),
      cervixCm: asDouble(pick('cervixCm', 'cervix_cm')),
      descentFifths: asInt(pick('descentFifths', 'descent_fifths')),
      contractionCount: asInt(pick('contractionCount', 'contraction_count')),
      contractionSeconds: asInt(pick('contractionSeconds', 'contraction_seconds')),
      maternalPulse: asInt(pick('maternalPulse', 'maternal_pulse')),
      systolic: asInt(map['systolic']),
      diastolic: asInt(map['diastolic']),
      temperature: asDouble(map['temperature']),
      urineProtein: pick('urineProtein', 'urine_protein'),
      urineAcetone: pick('urineAcetone', 'urine_acetone'),
      urineVolumeMl: asInt(pick('urineVolumeMl', 'urine_volume_ml')),
      oxytocinUnitsPerL: asDouble(pick('oxytocinUnitsPerL', 'oxytocin_units_per_l')),
      oxytocinDropsPerMin: asInt(pick('oxytocinDropsPerMin', 'oxytocin_drops_per_min')),
      drugsGiven: pick('drugsGiven', 'drugs_given'),
      notes: map['notes'],
      recordedByName: pick('recordedByName', 'recorded_by_name'),
    );
  }
}
