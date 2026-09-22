import '../../app/utils/app_datetime_utils.dart';

// One contact with the physiotherapist. Hangs off a [PhysioEpisode], and
// deliberately not off an encounter: see [PhysioSession.encounterId].

/// What kind of contact this was.
enum PhysioSessionType {
  assessment('Assessment'),
  treatment('Treatment'),
  review('Review'),
  group('Group'),
  education('Education'),
  homeVisit('Home visit');

  const PhysioSessionType(this.displayName);
  final String displayName;

  static PhysioSessionType fromString(String? value) =>
      PhysioSessionType.values.firstWhere(
        (t) => t.name == value,
        orElse: () => PhysioSessionType.treatment,
      );
}

/// Whether the contact happened, and if not, why not.
///
/// Refusing and being too unwell are different facts about a patient, and
/// collapsing them into "did not attend" loses the one that matters.
enum PhysioAttendance {
  attended('Attended'),
  refused('Declined'),
  absent('Did not attend'),
  unableUnwell('Too unwell');

  const PhysioAttendance(this.displayName);
  final String displayName;

  static PhysioAttendance fromString(String? value) =>
      PhysioAttendance.values.firstWhere(
        (a) => a.name == value,
        orElse: () => PhysioAttendance.attended,
      );

  bool get wasSeen => this == PhysioAttendance.attended;
}

/// What this person can actually do, as an ordered scale.
///
/// The vocabulary is local on purpose. No Barthel, no FIM, no WHODAS: those
/// describe a rehabilitation hospital's idea of independence. "Walks on
/// uneven ground" is the rung that matters when home is a tent on gravel and
/// the latrine is forty metres away, and no imported index has that rung.
///
/// [ordinal] is what the trend chart plots. It is derived from the enum's
/// declaration order rather than stored, so inserting a rung in the middle
/// cannot silently renumber what is already recorded — the stored value is
/// always the name.
enum MobilityLevel {
  bedBound('Bed-bound'),
  sitsUnsupported('Sits unsupported'),
  standsWithSupport('Stands with support'),
  transfersIndependently('Transfers independently'),
  walksTwoAids('Walks with two aids'),
  walksOneAid('Walks with one aid'),
  walksIndependentlyIndoors('Walks independently indoors'),
  walksUnevenGround('Walks on uneven ground');

  const MobilityLevel(this.displayName);
  final String displayName;

  /// 0 (bed-bound) to 7 (uneven ground). For plotting and comparison only.
  int get ordinal => index;

  static MobilityLevel? fromString(String? value) {
    if (value == null || value.isEmpty) return null;
    for (final m in MobilityLevel.values) {
      if (m.name == value) return m;
    }
    return null;
  }
}

/// How the patient took the session.
enum PhysioTolerance {
  good('Good'),
  fair('Fair'),
  poor('Poor'),
  ceased('Stopped early');

  const PhysioTolerance(this.displayName);
  final String displayName;

  static PhysioTolerance? fromString(String? value) {
    if (value == null || value.isEmpty) return null;
    for (final t in PhysioTolerance.values) {
      if (t.name == value) return t;
    }
    return null;
  }
}

/// Which side a measurement was taken on.
enum BodySide {
  left('left', 'Left'),
  right('right', 'Right'),
  midline('midline', 'Midline');

  const BodySide(this.wire, this.displayName);
  final String wire;
  final String displayName;

  static BodySide? fromWire(String? value) {
    if (value == null) return null;
    final clean = value.trim().toLowerCase();
    for (final s in BodySide.values) {
      if (s.wire == clean) return s;
    }
    return null;
  }
}

/// Active and passive range at one joint, in degrees.
///
/// A joint that was not measured is absent from the map rather than recorded
/// as zero. "Unmeasured" and "cannot move it at all" are not the same
/// finding, and a default of zero would report the second when the first is
/// true.
class JointRange {
  final BodySide? side;
  final num? active;
  final num? passive;

  const JointRange({this.side, this.active, this.passive});

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'side': side?.wire,
      'active': active,
      'passive': passive,
    };
    map.removeWhere((_, v) => v == null);
    return map;
  }

  factory JointRange.fromMap(Map<String, dynamic> map) => JointRange(
        side: BodySide.fromWire(map['side']?.toString()),
        active: map['active'] as num?,
        passive: map['passive'] as num?,
      );
}

/// Power at one muscle group on the MRC scale.
///
/// 0 (no contraction) to 5 (normal power). Kept as a measurement rather than
/// folded into a composite score: an MRC grade is a physical finding a second
/// examiner can reproduce, which is exactly what a summed index is not.
class MusclePower {
  final BodySide? side;
  final int? mrc;

  const MusclePower({this.side, this.mrc});

  /// Whether [mrc] is inside the scale. A grade outside 0–5 is a typing slip,
  /// not a finding.
  bool get isValid => mrc == null || (mrc! >= 0 && mrc! <= 5);

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{'side': side?.wire, 'mrc': mrc};
    map.removeWhere((_, v) => v == null);
    return map;
  }

  factory MusclePower.fromMap(Map<String, dynamic> map) => MusclePower(
        side: BodySide.fromWire(map['side']?.toString()),
        mrc: (map['mrc'] as num?)?.toInt(),
      );
}

class PhysioSession {
  final String id;
  final String episodeId;
  final String patientId;

  /// The visit this session happened during, when there was one.
  ///
  /// Nullable, unlike every order in this system. A physiotherapist's ward
  /// round covers inpatients who have encounters and then camp outpatients
  /// who were told to come back Tuesday and have none. Demanding an encounter
  /// would mean opening sham ones to record a real session, and a sham
  /// encounter corrupts the census every portal and metric reads.
  final String? encounterId;

  /// The group class this session happened in, when it happened in one.
  final String? groupSessionId;

  final DateTime sessionAt;
  final PhysioSessionType sessionType;
  final PhysioAttendance attendance;

  /// 0–10, the same scale as a vital sign's pain score.
  final int? painAtRest;
  final int? painOnMovement;

  final MobilityLevel? mobilityLevel;
  final String? gaitAid;
  final num? distanceWalkedM;

  /// Joint name to its range, e.g. `{'knee': JointRange(side: left, ...)}`.
  final Map<String, JointRange> rangeOfMotion;

  /// Muscle group to its MRC grade.
  final Map<String, MusclePower> musclePower;

  final List<String> exercisesGiven;
  final List<String> educationGiven;
  final PhysioTolerance? tolerance;

  final String? notes;
  final DateTime? nextContactDue;
  final String? recordedBy;
  final String? recordedByName;
  final DateTime createdAt;

  PhysioSession({
    required this.id,
    required this.episodeId,
    required this.patientId,
    this.encounterId,
    this.groupSessionId,
    required this.sessionAt,
    this.sessionType = PhysioSessionType.treatment,
    this.attendance = PhysioAttendance.attended,
    this.painAtRest,
    this.painOnMovement,
    this.mobilityLevel,
    this.gaitAid,
    this.distanceWalkedM,
    this.rangeOfMotion = const {},
    this.musclePower = const {},
    this.exercisesGiven = const [],
    this.educationGiven = const [],
    this.tolerance,
    this.notes,
    this.nextContactDue,
    this.recordedBy,
    this.recordedByName,
    required this.createdAt,
  });

  /// Whether this session happened outside any recorded visit — the camp
  /// outpatient case the nullable [encounterId] exists for.
  bool get isFreestanding => encounterId == null || encounterId!.isEmpty;

  /// Whether this session was a group class rather than one-to-one.
  bool get isGroupContact =>
      groupSessionId != null && groupSessionId!.isNotEmpty;

  PhysioSession copyWith({
    String? id,
    String? episodeId,
    String? patientId,
    String? encounterId,
    String? groupSessionId,
    DateTime? sessionAt,
    PhysioSessionType? sessionType,
    PhysioAttendance? attendance,
    int? painAtRest,
    int? painOnMovement,
    MobilityLevel? mobilityLevel,
    String? gaitAid,
    num? distanceWalkedM,
    Map<String, JointRange>? rangeOfMotion,
    Map<String, MusclePower>? musclePower,
    List<String>? exercisesGiven,
    List<String>? educationGiven,
    PhysioTolerance? tolerance,
    String? notes,
    DateTime? nextContactDue,
    String? recordedBy,
    String? recordedByName,
    DateTime? createdAt,
    bool clearEncounterId = false,
    bool clearPainAtRest = false,
    bool clearPainOnMovement = false,
    bool clearMobilityLevel = false,
    bool clearDistanceWalkedM = false,
    bool clearTolerance = false,
    bool clearNextContactDue = false,
  }) {
    return PhysioSession(
      id: id ?? this.id,
      episodeId: episodeId ?? this.episodeId,
      patientId: patientId ?? this.patientId,
      encounterId: clearEncounterId ? null : (encounterId ?? this.encounterId),
      groupSessionId: groupSessionId ?? this.groupSessionId,
      sessionAt: sessionAt ?? this.sessionAt,
      sessionType: sessionType ?? this.sessionType,
      attendance: attendance ?? this.attendance,
      painAtRest: clearPainAtRest ? null : (painAtRest ?? this.painAtRest),
      painOnMovement:
          clearPainOnMovement ? null : (painOnMovement ?? this.painOnMovement),
      mobilityLevel:
          clearMobilityLevel ? null : (mobilityLevel ?? this.mobilityLevel),
      gaitAid: gaitAid ?? this.gaitAid,
      distanceWalkedM: clearDistanceWalkedM
          ? null
          : (distanceWalkedM ?? this.distanceWalkedM),
      rangeOfMotion: rangeOfMotion ?? this.rangeOfMotion,
      musclePower: musclePower ?? this.musclePower,
      exercisesGiven: exercisesGiven ?? this.exercisesGiven,
      educationGiven: educationGiven ?? this.educationGiven,
      tolerance: clearTolerance ? null : (tolerance ?? this.tolerance),
      notes: notes ?? this.notes,
      nextContactDue:
          clearNextContactDue ? null : (nextContactDue ?? this.nextContactDue),
      recordedBy: recordedBy ?? this.recordedBy,
      recordedByName: recordedByName ?? this.recordedByName,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'episodeId': episodeId,
        'patientId': patientId,
        'encounterId': encounterId,
        'groupSessionId': groupSessionId,
        'sessionAt': AppDateTimeUtils.toUtcIsoRequired(sessionAt),
        'sessionType': sessionType.name,
        'attendance': attendance.name,
        'painAtRest': painAtRest,
        'painOnMovement': painOnMovement,
        'mobilityLevel': mobilityLevel?.name,
        'gaitAid': gaitAid,
        'distanceWalkedM': distanceWalkedM,
        'rangeOfMotion': {
          for (final e in rangeOfMotion.entries) e.key: e.value.toMap(),
        },
        'musclePower': {
          for (final e in musclePower.entries) e.key: e.value.toMap(),
        },
        'exercisesGiven': exercisesGiven,
        'educationGiven': educationGiven,
        'tolerance': tolerance?.name,
        'notes': notes,
        'nextContactDue': AppDateTimeUtils.toDateOnlyIso(nextContactDue),
        'recordedBy': recordedBy,
        'recordedByName': recordedByName,
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      };

  static List<String> _parseStringList(dynamic raw) =>
      raw is List ? raw.map((e) => e.toString()).toList() : const [];

  static Map<String, T> _parseMeasurements<T>(
    dynamic raw,
    T Function(Map<String, dynamic>) build,
  ) {
    if (raw is! Map) return const {};
    final out = <String, T>{};
    raw.forEach((key, value) {
      if (value is Map) {
        out[key.toString()] = build(Map<String, dynamic>.from(value));
      }
    });
    return out;
  }

  factory PhysioSession.fromMap(Map<String, dynamic> map, {String? docId}) {
    return PhysioSession(
      id: docId ?? map['id'] ?? '',
      episodeId: (map['episodeId'] ?? map['episode_id'] ?? '').toString(),
      patientId: (map['patientId'] ?? map['patient_id'] ?? '').toString(),
      encounterId: map['encounterId'] ?? map['encounter_id'],
      groupSessionId: map['groupSessionId'] ?? map['group_session_id'],
      sessionAt: AppDateTimeUtils.parseToLocalRequired(
          map['sessionAt'] ?? map['session_at']),
      sessionType:
          PhysioSessionType.fromString(map['sessionType'] ?? map['session_type']),
      attendance: PhysioAttendance.fromString(map['attendance']),
      painAtRest: ((map['painAtRest'] ?? map['pain_at_rest']) as num?)?.toInt(),
      painOnMovement:
          ((map['painOnMovement'] ?? map['pain_on_movement']) as num?)?.toInt(),
      mobilityLevel: MobilityLevel.fromString(
          map['mobilityLevel'] ?? map['mobility_level']),
      gaitAid: map['gaitAid'] ?? map['gait_aid'],
      distanceWalkedM:
          (map['distanceWalkedM'] ?? map['distance_walked_m']) as num?,
      rangeOfMotion: _parseMeasurements(
        map['rangeOfMotion'] ?? map['range_of_motion'],
        JointRange.fromMap,
      ),
      musclePower: _parseMeasurements(
        map['musclePower'] ?? map['muscle_power'],
        MusclePower.fromMap,
      ),
      exercisesGiven:
          _parseStringList(map['exercisesGiven'] ?? map['exercises_given']),
      educationGiven:
          _parseStringList(map['educationGiven'] ?? map['education_given']),
      tolerance: PhysioTolerance.fromString(map['tolerance']),
      notes: map['notes'],
      nextContactDue: AppDateTimeUtils.parseDateOnly(
          map['nextContactDue'] ?? map['next_contact_due']),
      recordedBy: map['recordedBy'] ?? map['recorded_by'],
      recordedByName: map['recordedByName'] ?? map['recorded_by_name'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(
          map['createdAt'] ?? map['created_at']),
    );
  }
}
