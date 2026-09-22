import '../../app/utils/app_datetime_utils.dart';
import 'mhpss_episode.dart' show MhpssRiskLevel;

// The fact of a contact with the MHPSS team — never its content.
//
// This class has no narrative field, and that is the design rather than an
// omission. Splitting the fact from the content is what makes the seal
// survivable: a treating clinician can see that this patient was seen four
// times, that the last contact was on the 18th, that the risk is a concern
// and that a safety plan is on file, and can act on every one of those
// without reading a word of what was said.
//
// The narrative lives in a separate record behind a separate policy.

/// What kind of contact this was.
enum MhpssContactType {
  psychologicalFirstAid('Psychological first aid'),
  individualSupport('Individual support'),
  familySession('Family session'),
  group('Group'),
  psychoeducation('Psychoeducation'),
  followUp('Follow-up'),
  remote('Remote');

  const MhpssContactType(this.displayName);
  final String displayName;

  static MhpssContactType fromString(String? value) =>
      MhpssContactType.values.firstWhere(
        (t) => t.name == value,
        orElse: () => MhpssContactType.individualSupport,
      );
}

/// Whether the contact happened.
///
/// [interrupted] is its own value because in a field hospital a session
/// ending early usually means something happened — a round arrived, a
/// relative walked in, the patient was taken to theatre — and that is worth
/// telling apart from someone who declined.
enum MhpssAttendance {
  attended('Attended'),
  declined('Declined'),
  absent('Did not attend'),
  interrupted('Interrupted');

  const MhpssAttendance(this.displayName);
  final String displayName;

  static MhpssAttendance fromString(String? value) =>
      MhpssAttendance.values.firstWhere(
        (a) => a.name == value,
        orElse: () => MhpssAttendance.attended,
      );

  bool get wasSeen =>
      this == MhpssAttendance.attended || this == MhpssAttendance.interrupted;
}

/// How distressed this person appeared.
///
/// Observed and locally worded, not a screening scale. There is no PHQ-9
/// here and no total: a number would travel further than the observation
/// deserves, and a clinician reading "18/27" a week later knows less than one
/// reading "could not be consoled".
enum MhpssDistressLevel {
  settled('Settled'),
  distressed('Distressed'),
  veryDistressed('Very distressed'),
  cannotBeConsoled('Cannot be consoled');

  const MhpssDistressLevel(this.displayName);
  final String displayName;

  static MhpssDistressLevel? fromString(String? value) {
    if (value == null || value.isEmpty) return null;
    for (final d in MhpssDistressLevel.values) {
      if (d.name == value) return d;
    }
    return null;
  }
}

class MhpssSession {
  final String id;
  final String episodeId;
  final String patientId;

  /// Nullable, like its physiotherapy counterpart. A counsellor runs a
  /// bereavement group after a mass casualty and nobody in the room has a
  /// booked visit.
  final String? encounterId;

  /// The group this contact happened in, when it happened in one.
  ///
  /// The contact itself stays visible to the treating team like any other.
  /// The roster — who else was in the room — does not.
  final String? groupSessionId;

  final DateTime contactAt;
  final MhpssContactType contactType;
  final MhpssAttendance attendance;

  final MhpssDistressLevel? distressLevel;

  /// Which parts of life are affected — eating, sleeping, caring for
  /// dependants, working, attending school, leaving the shelter.
  ///
  /// A list rather than a score. "Cannot sleep and cannot care for her
  /// children" is the finding; a number erases which two.
  final List<String> functionalImpact;

  /// Answered on every contact, and answered in the open.
  final MhpssRiskLevel riskLevel;
  final List<String> riskDomains;

  /// Look, Listen, Link.
  final List<String> pfaActions;
  final String? referredOnwardTo;

  /// Whether a sealed narrative exists for this contact.
  ///
  /// Maintained by the database, never written by the app. It exists so the
  /// chart can show a lock rather than a blank: absence of rows in the sealed
  /// table is indistinguishable from "no note was written", and a clinician
  /// who cannot tell a complete record from an incomplete one cannot know to
  /// ask.
  final bool hasSealedNote;

  final DateTime? nextContactDue;
  final String? recordedBy;
  final String? recordedByName;
  final DateTime createdAt;

  MhpssSession({
    required this.id,
    required this.episodeId,
    required this.patientId,
    this.encounterId,
    this.groupSessionId,
    required this.contactAt,
    this.contactType = MhpssContactType.individualSupport,
    this.attendance = MhpssAttendance.attended,
    this.distressLevel,
    this.functionalImpact = const [],
    this.riskLevel = MhpssRiskLevel.notAssessed,
    this.riskDomains = const [],
    this.pfaActions = const [],
    this.referredOnwardTo,
    this.hasSealedNote = false,
    this.nextContactDue,
    this.recordedBy,
    this.recordedByName,
    required this.createdAt,
  });

  bool get isFreestanding => encounterId == null || encounterId!.isEmpty;

  /// Whether this contact happened in a group.
  bool get isGroupContact =>
      groupSessionId != null && groupSessionId!.isNotEmpty;

  /// Whether the risk question was actually put on this contact.
  ///
  /// The database refuses a sealed narrative for a contact where this is
  /// false — you cannot write down what was said without having answered, in
  /// the open, whether the person is safe.
  bool get riskWasAssessed => riskLevel != MhpssRiskLevel.notAssessed;

  MhpssSession copyWith({
    String? id,
    String? episodeId,
    String? patientId,
    String? encounterId,
    String? groupSessionId,
    DateTime? contactAt,
    MhpssContactType? contactType,
    MhpssAttendance? attendance,
    MhpssDistressLevel? distressLevel,
    List<String>? functionalImpact,
    MhpssRiskLevel? riskLevel,
    List<String>? riskDomains,
    List<String>? pfaActions,
    String? referredOnwardTo,
    bool? hasSealedNote,
    DateTime? nextContactDue,
    String? recordedBy,
    String? recordedByName,
    DateTime? createdAt,
    bool clearEncounterId = false,
    bool clearDistressLevel = false,
    bool clearNextContactDue = false,
  }) {
    return MhpssSession(
      id: id ?? this.id,
      episodeId: episodeId ?? this.episodeId,
      patientId: patientId ?? this.patientId,
      encounterId: clearEncounterId ? null : (encounterId ?? this.encounterId),
      groupSessionId: groupSessionId ?? this.groupSessionId,
      contactAt: contactAt ?? this.contactAt,
      contactType: contactType ?? this.contactType,
      attendance: attendance ?? this.attendance,
      distressLevel:
          clearDistressLevel ? null : (distressLevel ?? this.distressLevel),
      functionalImpact: functionalImpact ?? this.functionalImpact,
      riskLevel: riskLevel ?? this.riskLevel,
      riskDomains: riskDomains ?? this.riskDomains,
      pfaActions: pfaActions ?? this.pfaActions,
      referredOnwardTo: referredOnwardTo ?? this.referredOnwardTo,
      hasSealedNote: hasSealedNote ?? this.hasSealedNote,
      nextContactDue:
          clearNextContactDue ? null : (nextContactDue ?? this.nextContactDue),
      recordedBy: recordedBy ?? this.recordedBy,
      recordedByName: recordedByName ?? this.recordedByName,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'id': id,
      'episodeId': episodeId,
      'patientId': patientId,
      'encounterId': encounterId,
      'groupSessionId': groupSessionId,
      'contactAt': AppDateTimeUtils.toUtcIsoRequired(contactAt),
      'contactType': contactType.name,
      'attendance': attendance.name,
      'distressLevel': distressLevel?.name,
      'functionalImpact': functionalImpact,
      'riskLevel': riskLevel.name,
      'riskDomains': riskDomains,
      'pfaActions': pfaActions,
      'referredOnwardTo': referredOnwardTo,
      'nextContactDue': AppDateTimeUtils.toDateOnlyIso(nextContactDue),
      'recordedBy': recordedBy,
      'recordedByName': recordedByName,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
    };
    // hasSealedNote is deliberately absent: the database sets it when a note
    // is accepted, and a client that could write it could claim a note exists
    // that does not, or hide one that does.
    return map;
  }

  static List<String> _strings(dynamic raw) =>
      raw is List ? raw.map((e) => e.toString()).toList() : const [];

  factory MhpssSession.fromMap(Map<String, dynamic> map, {String? docId}) {
    return MhpssSession(
      id: docId ?? map['id'] ?? '',
      episodeId: (map['episodeId'] ?? map['episode_id'] ?? '').toString(),
      patientId: (map['patientId'] ?? map['patient_id'] ?? '').toString(),
      encounterId: map['encounterId'] ?? map['encounter_id'],
      groupSessionId: map['groupSessionId'] ?? map['group_session_id'],
      contactAt: AppDateTimeUtils.parseToLocalRequired(
          map['contactAt'] ?? map['contact_at']),
      contactType:
          MhpssContactType.fromString(map['contactType'] ?? map['contact_type']),
      attendance: MhpssAttendance.fromString(map['attendance']),
      distressLevel: MhpssDistressLevel.fromString(
          map['distressLevel'] ?? map['distress_level']),
      functionalImpact:
          _strings(map['functionalImpact'] ?? map['functional_impact']),
      riskLevel:
          MhpssRiskLevel.fromString(map['riskLevel'] ?? map['risk_level']),
      riskDomains: _strings(map['riskDomains'] ?? map['risk_domains']),
      pfaActions: _strings(map['pfaActions'] ?? map['pfa_actions']),
      referredOnwardTo: map['referredOnwardTo'] ?? map['referred_onward_to'],
      hasSealedNote:
          (map['hasSealedNote'] ?? map['has_sealed_note'] ?? false) as bool,
      nextContactDue: AppDateTimeUtils.parseDateOnly(
          map['nextContactDue'] ?? map['next_contact_due']),
      recordedBy: map['recordedBy'] ?? map['recorded_by'],
      recordedByName: map['recordedByName'] ?? map['recorded_by_name'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(
          map['createdAt'] ?? map['created_at']),
    );
  }
}
