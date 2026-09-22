import '../../app/utils/app_datetime_utils.dart';
import 'master_data_audit_event.dart';

// Group work, for both therapy disciplines.
//
// An amputee gait class and a bereavement group are the same shape, so they
// share a model discriminated by [discipline] rather than getting two
// near-identical ones.

/// Which service ran the group.
enum TherapyDiscipline {
  physio('physio', 'Physiotherapy'),
  mhpss('mhpss', 'MHPSS');

  const TherapyDiscipline(this.wire, this.displayName);
  final String wire;
  final String displayName;

  static TherapyDiscipline fromWire(String? value) {
    final clean = (value ?? '').trim().toLowerCase();
    for (final d in TherapyDiscipline.values) {
      if (d.wire == clean) return d;
    }
    return TherapyDiscipline.physio;
  }
}

/// What kind of group it was.
enum TherapyGroupType {
  gaitClass('Gait class', TherapyDiscipline.physio),
  exerciseClass('Exercise class', TherapyDiscipline.physio),
  carerTraining('Carer training', TherapyDiscipline.physio),
  bereavement('Bereavement group', TherapyDiscipline.mhpss),
  psychoeducation('Psychoeducation', TherapyDiscipline.mhpss),
  childrenActivity('Children’s activity', TherapyDiscipline.mhpss),
  carerSupport('Carer support', TherapyDiscipline.mhpss),
  communityMeeting('Community meeting', TherapyDiscipline.mhpss),
  other('Other', null);

  const TherapyGroupType(this.displayName, this.usualDiscipline);
  final String displayName;

  /// The discipline this kind of group normally belongs to. Advice for
  /// ordering a picker, never a constraint: a physiotherapist runs carer
  /// training and so does a counsellor.
  final TherapyDiscipline? usualDiscipline;

  static TherapyGroupType fromString(String? value) =>
      TherapyGroupType.values.firstWhere(
        (t) => t.name == value,
        orElse: () => TherapyGroupType.other,
      );

  /// The kinds worth offering first for [discipline], everything else after.
  static List<TherapyGroupType> forDiscipline(TherapyDiscipline discipline) {
    final mine = TherapyGroupType.values
        .where((t) => t.usualDiscipline == discipline)
        .toList();
    final rest = TherapyGroupType.values
        .where((t) => t.usualDiscipline != discipline)
        .toList();
    return [...mine, ...rest];
  }
}

class TherapyGroupSession {
  final String id;
  final TherapyDiscipline discipline;
  final String title;
  final TherapyGroupType groupType;
  final DateTime heldAt;
  final String? location;
  final String? facilitatorId;
  final String? facilitatorName;

  /// How many people were there.
  ///
  /// Always recorded, even when nobody present has a patient record — which
  /// is most group work. A psychoeducation session for forty displaced people
  /// under a tarpaulin is real work, and this is the only number it
  /// generates.
  final int attendeeCount;

  final List<String> topics;

  /// How the session ran: what worked, what the room was like, whether the
  /// interpreter turned up.
  ///
  /// About the session, never about a person. Anything about one person
  /// belongs on that person's own contact — and for MHPSS, behind the seal.
  final String? notes;

  final String? createdBy;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final List<MasterDataAuditEvent> history;

  TherapyGroupSession({
    required this.id,
    required this.discipline,
    required this.title,
    this.groupType = TherapyGroupType.other,
    required this.heldAt,
    this.location,
    this.facilitatorId,
    this.facilitatorName,
    this.attendeeCount = 0,
    this.topics = const [],
    this.notes,
    this.createdBy,
    required this.createdAt,
    this.updatedAt,
    this.history = const [],
  });

  /// Whether anybody present was recorded by name.
  ///
  /// [namedCount] comes from the roster, which the caller may not be allowed
  /// to see — an MHPSS roster is visible only to MHPSS. A caller who cannot
  /// see it passes nothing and gets false, which is correct: they do not know
  /// of any named attendee, and should not be told one exists.
  bool hasNamedAttendees(int namedCount) => namedCount > 0;

  /// How many of the people present were not recorded by name.
  ///
  /// Never negative: a roster longer than the headcount means somebody
  /// mistyped the count, and reporting a negative would propagate the slip
  /// into whatever reads it.
  int anonymousCount(int namedCount) {
    final diff = attendeeCount - namedCount;
    return diff < 0 ? 0 : diff;
  }

  TherapyGroupSession copyWith({
    String? id,
    TherapyDiscipline? discipline,
    String? title,
    TherapyGroupType? groupType,
    DateTime? heldAt,
    String? location,
    String? facilitatorId,
    String? facilitatorName,
    int? attendeeCount,
    List<String>? topics,
    String? notes,
    String? createdBy,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<MasterDataAuditEvent>? history,
    bool clearLocation = false,
    bool clearNotes = false,
  }) {
    return TherapyGroupSession(
      id: id ?? this.id,
      discipline: discipline ?? this.discipline,
      title: title ?? this.title,
      groupType: groupType ?? this.groupType,
      heldAt: heldAt ?? this.heldAt,
      location: clearLocation ? null : (location ?? this.location),
      facilitatorId: facilitatorId ?? this.facilitatorId,
      facilitatorName: facilitatorName ?? this.facilitatorName,
      attendeeCount: attendeeCount ?? this.attendeeCount,
      topics: topics ?? this.topics,
      notes: clearNotes ? null : (notes ?? this.notes),
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      history: history ?? this.history,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'discipline': discipline.wire,
        'title': title,
        'groupType': groupType.name,
        'heldAt': AppDateTimeUtils.toUtcIsoRequired(heldAt),
        'location': location,
        'facilitatorId': facilitatorId,
        'facilitatorName': facilitatorName,
        'attendeeCount': attendeeCount,
        'topics': topics,
        'notes': notes,
        'createdBy': createdBy,
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
        'updatedAt': AppDateTimeUtils.toUtcIso(updatedAt),
      };

  factory TherapyGroupSession.fromMap(Map<String, dynamic> map,
      {String? docId}) {
    final rawHistory = map['history'];
    final rawTopics = map['topics'];
    return TherapyGroupSession(
      id: docId ?? map['id'] ?? '',
      discipline: TherapyDiscipline.fromWire(map['discipline']),
      title: (map['title'] ?? '').toString(),
      groupType: TherapyGroupType.fromString(map['groupType'] ?? map['group_type']),
      heldAt:
          AppDateTimeUtils.parseToLocalRequired(map['heldAt'] ?? map['held_at']),
      location: map['location'],
      facilitatorId: map['facilitatorId'] ?? map['facilitator_id'],
      facilitatorName: map['facilitatorName'] ?? map['facilitator_name'],
      attendeeCount:
          ((map['attendeeCount'] ?? map['attendee_count'] ?? 0) as num).toInt(),
      topics: rawTopics is List
          ? rawTopics.map((e) => e.toString()).toList()
          : const [],
      notes: map['notes'],
      createdBy: map['createdBy'] ?? map['created_by'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(
          map['createdAt'] ?? map['created_at']),
      updatedAt:
          AppDateTimeUtils.parseToLocal(map['updatedAt'] ?? map['updated_at']),
      history: rawHistory is List
          ? rawHistory
              .whereType<Map>()
              .map((e) =>
                  MasterDataAuditEvent.fromMap(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }
}

/// One named person on a group's roster.
///
/// The roster is the sensitive half of group work. A patient's own contact
/// says "this person was supported on Tuesday", which their treating team is
/// meant to know. A roster says "these eleven people were in the bereavement
/// group together", which is a disclosure about eleven people to anyone who
/// opens any one of their charts — so an MHPSS roster is readable only by
/// MHPSS, enforced in Postgres rather than here.
class TherapyGroupAttendance {
  final String id;
  final String groupSessionId;
  final String patientId;

  /// The course this counts towards, when there is one. Null when somebody
  /// simply came to a class with no case file open.
  final String? episodeId;

  final bool attended;
  final String? createdBy;
  final DateTime createdAt;

  TherapyGroupAttendance({
    required this.id,
    required this.groupSessionId,
    required this.patientId,
    this.episodeId,
    this.attended = true,
    this.createdBy,
    required this.createdAt,
  });

  /// Whether this attendance produced a contact on the patient's own chart.
  /// It does not when there was no episode to hang one off.
  bool get producesContact => episodeId != null && episodeId!.isNotEmpty;

  TherapyGroupAttendance copyWith({
    String? id,
    String? groupSessionId,
    String? patientId,
    String? episodeId,
    bool? attended,
    String? createdBy,
    DateTime? createdAt,
    bool clearEpisodeId = false,
  }) {
    return TherapyGroupAttendance(
      id: id ?? this.id,
      groupSessionId: groupSessionId ?? this.groupSessionId,
      patientId: patientId ?? this.patientId,
      episodeId: clearEpisodeId ? null : (episodeId ?? this.episodeId),
      attended: attended ?? this.attended,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'groupSessionId': groupSessionId,
        'patientId': patientId,
        'episodeId': episodeId,
        'attended': attended,
        'createdBy': createdBy,
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      };

  factory TherapyGroupAttendance.fromMap(Map<String, dynamic> map,
          {String? docId}) =>
      TherapyGroupAttendance(
        id: docId ?? map['id'] ?? '',
        groupSessionId:
            (map['groupSessionId'] ?? map['group_session_id'] ?? '').toString(),
        patientId: (map['patientId'] ?? map['patient_id'] ?? '').toString(),
        episodeId: map['episodeId'] ?? map['episode_id'],
        attended: (map['attended'] ?? true) as bool,
        createdBy: map['createdBy'] ?? map['created_by'],
        createdAt: AppDateTimeUtils.parseToLocalRequired(
            map['createdAt'] ?? map['created_at']),
      );
}
