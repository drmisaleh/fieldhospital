import '../../app/utils/app_datetime_utils.dart';
import 'master_data_audit_event.dart';

// A course of physiotherapy. Patient-scoped, like a stoma or a residual limb:
// the assessment, every treatment session, the goals reviewed along the way
// and the discharge home are one episode, and none of it fits inside a visit.
//
// A patient may have two at once. A transtibial amputation and a burn
// contracture of the other hand are two courses with different goals, so
// nothing here - and nothing in the schema - assumes one open episode per
// patient. See [stumpPathwayId] for the case where one of them is a limb.

/// Where a course of physiotherapy stands.
///
/// [goalsMet] and [lostToFollowUp] are resting places, not doors that lock.
/// A new contracture or a socket that starts rubbing reopens a finished
/// course, and in a displacement setting "lost to follow-up" usually means
/// the camp moved rather than that the patient is done. Writing this one-way
/// would make the honest path unrecordable.
enum PhysioStatus {
  referred('Referred'),
  assessed('Assessed'),
  active('Active'),
  onHold('On hold'),
  goalsMet('Goals met'),
  discontinued('Discontinued'),
  lostToFollowUp('Lost to follow-up');

  const PhysioStatus(this.displayName);
  final String displayName;

  static PhysioStatus fromString(String? value) =>
      PhysioStatus.values.firstWhere(
        (s) => s.name == value,
        orElse: () => PhysioStatus.referred,
      );

  /// The same table the database enforces in `physio_episodes_guard()`. Dart
  /// greys out the button; Postgres stops two tablets racing.
  Set<PhysioStatus> get next {
    switch (this) {
      case PhysioStatus.referred:
        return const {
          PhysioStatus.assessed,
          PhysioStatus.discontinued,
          PhysioStatus.lostToFollowUp,
        };
      case PhysioStatus.assessed:
        return const {
          PhysioStatus.active,
          PhysioStatus.discontinued,
          PhysioStatus.lostToFollowUp,
        };
      case PhysioStatus.active:
        return const {
          PhysioStatus.onHold,
          PhysioStatus.goalsMet,
          PhysioStatus.discontinued,
          PhysioStatus.lostToFollowUp,
        };
      case PhysioStatus.onHold:
        return const {
          PhysioStatus.active,
          PhysioStatus.discontinued,
          PhysioStatus.lostToFollowUp,
        };
      case PhysioStatus.goalsMet:
        return const {PhysioStatus.active};
      case PhysioStatus.lostToFollowUp:
        return const {PhysioStatus.active, PhysioStatus.discontinued};
      case PhysioStatus.discontinued:
        return const {PhysioStatus.active};
    }
  }

  bool canMoveTo(PhysioStatus target) => next.contains(target);

  /// Whether the caseload has stopped carrying this patient.
  bool get isResting =>
      this == PhysioStatus.goalsMet ||
      this == PhysioStatus.discontinued ||
      this == PhysioStatus.lostToFollowUp;
}

/// Why this patient is in rehabilitation. Read by the caseload, which is why
/// it is a column rather than a line of narrative.
enum PhysioPrimaryNeed {
  amputation('Amputation'),
  fracture('Fracture'),
  burnContracture('Burn contracture'),
  spinalCordInjury('Spinal cord injury'),
  headInjury('Head injury'),
  peripheralNerve('Peripheral nerve injury'),
  postOperativeChest('Post-operative chest'),
  deconditioning('Deconditioning'),
  other('Other');

  const PhysioPrimaryNeed(this.displayName);
  final String displayName;

  static PhysioPrimaryNeed fromString(String? value) =>
      PhysioPrimaryNeed.values.firstWhere(
        (n) => n.name == value,
        orElse: () => PhysioPrimaryNeed.other,
      );
}

/// What this person could do before the injury — the thing a goal is set
/// against. Going home "independent" means nothing if they arrived dependent.
enum BaselineFunction {
  independent('Independent'),
  assistedIndoors('Assisted indoors'),
  assistedAlways('Assisted at all times'),
  dependent('Dependent');

  const BaselineFunction(this.displayName);
  final String displayName;

  static BaselineFunction? fromString(String? value) {
    if (value == null || value.isEmpty) return null;
    for (final b in BaselineFunction.values) {
      if (b.name == value) return b;
    }
    return null;
  }
}

class PhysioEpisode {
  final String id;
  final String patientId;
  final PhysioStatus status;
  final PhysioPrimaryNeed primaryNeed;

  /// The consultation action that asked for physiotherapy. A soft reference:
  /// referrals live across several action tables, so there is no foreign key
  /// to hang this on — the same reasoning as
  /// `StumpPathway.prostheticCenterReferralId`.
  ///
  /// Null is the common case, not the exception: a physiotherapist walking
  /// the ward opens an episode nobody referred.
  final String? referralActionId;

  /// The residual limb this course is for, when it is for one.
  ///
  /// A bilateral amputee has two open stump pathways, so this names which.
  /// It is what lets the chart show the amputation level and the bone
  /// prominence without the physiotherapist retyping the surgeon's record,
  /// and what lets the prosthetic list show a mobility level.
  final String? stumpPathwayId;

  final String? openedEncounterId;

  /// What must not be done to this patient. Shown on every session screen,
  /// which is why it is a list of codes rather than a paragraph.
  final List<String> precautions;

  final BaselineFunction? baselineFunction;

  /// Where this person lives and what they must manage to get home — steps,
  /// distance to a latrine and to water, shelter type, whether anyone is
  /// there to help.
  ///
  /// Free-form on purpose. The shape is local to a context and changes with
  /// it, and no worklist filters on the distance to a latrine. This is the
  /// field that makes the record needs-led rather than an imported index.
  final Map<String, dynamic> accessContext;

  final DateTime? nextContactDue;
  final String? assignedTo;
  final String? outcome;
  final String? notes;
  final String? createdBy;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? endedAt;
  final List<MasterDataAuditEvent> history;

  PhysioEpisode({
    required this.id,
    required this.patientId,
    this.status = PhysioStatus.referred,
    this.primaryNeed = PhysioPrimaryNeed.other,
    this.referralActionId,
    this.stumpPathwayId,
    this.openedEncounterId,
    this.precautions = const [],
    this.baselineFunction,
    this.accessContext = const {},
    this.nextContactDue,
    this.assignedTo,
    this.outcome,
    this.notes,
    this.createdBy,
    required this.createdAt,
    this.updatedAt,
    this.endedAt,
    this.history = const [],
  });

  /// Open until somebody closes it. Reopening a finished course clears
  /// [endedAt] again, which is what keeps it visible to the caseload.
  bool get isOpen => endedAt == null;

  /// Whether this course is for a residual limb the app also tracks.
  bool get isLimbCourse => stumpPathwayId != null && stumpPathwayId!.isNotEmpty;

  /// Whether a review was due before [asOf]. Drives the caseload's red band.
  bool isOverdue(DateTime asOf) {
    final due = nextContactDue;
    if (due == null || !isOpen) return false;
    return due.isBefore(DateTime(asOf.year, asOf.month, asOf.day));
  }

  PhysioEpisode copyWith({
    String? id,
    String? patientId,
    PhysioStatus? status,
    PhysioPrimaryNeed? primaryNeed,
    String? referralActionId,
    String? stumpPathwayId,
    String? openedEncounterId,
    List<String>? precautions,
    BaselineFunction? baselineFunction,
    Map<String, dynamic>? accessContext,
    DateTime? nextContactDue,
    String? assignedTo,
    String? outcome,
    String? notes,
    String? createdBy,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? endedAt,
    List<MasterDataAuditEvent>? history,
    bool clearReferralActionId = false,
    bool clearStumpPathwayId = false,
    bool clearBaselineFunction = false,
    bool clearNextContactDue = false,
    bool clearAssignedTo = false,
    bool clearEndedAt = false,
  }) {
    return PhysioEpisode(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      status: status ?? this.status,
      primaryNeed: primaryNeed ?? this.primaryNeed,
      referralActionId: clearReferralActionId
          ? null
          : (referralActionId ?? this.referralActionId),
      stumpPathwayId:
          clearStumpPathwayId ? null : (stumpPathwayId ?? this.stumpPathwayId),
      openedEncounterId: openedEncounterId ?? this.openedEncounterId,
      precautions: precautions ?? this.precautions,
      baselineFunction: clearBaselineFunction
          ? null
          : (baselineFunction ?? this.baselineFunction),
      accessContext: accessContext ?? this.accessContext,
      nextContactDue:
          clearNextContactDue ? null : (nextContactDue ?? this.nextContactDue),
      assignedTo: clearAssignedTo ? null : (assignedTo ?? this.assignedTo),
      outcome: outcome ?? this.outcome,
      notes: notes ?? this.notes,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      endedAt: clearEndedAt ? null : (endedAt ?? this.endedAt),
      history: history ?? this.history,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'patientId': patientId,
        'status': status.name,
        'primaryNeed': primaryNeed.name,
        'referralActionId': referralActionId,
        'stumpPathwayId': stumpPathwayId,
        'openedEncounterId': openedEncounterId,
        'precautions': precautions,
        'baselineFunction': baselineFunction?.name,
        'accessContext': accessContext,
        'nextContactDue': AppDateTimeUtils.toDateOnlyIso(nextContactDue),
        'assignedTo': assignedTo,
        'outcome': outcome,
        'notes': notes,
        'createdBy': createdBy,
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
        'updatedAt': AppDateTimeUtils.toUtcIso(updatedAt),
        'endedAt': AppDateTimeUtils.toUtcIso(endedAt),
        'history': history.map((e) => e.toMap()).toList(),
      };

  factory PhysioEpisode.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawHistory = map['history'];
    final rawContext = map['accessContext'] ?? map['access_context'];
    return PhysioEpisode(
      id: docId ?? map['id'] ?? '',
      patientId: (map['patientId'] ?? map['patient_id'] ?? '').toString(),
      status: PhysioStatus.fromString(map['status']),
      primaryNeed:
          PhysioPrimaryNeed.fromString(map['primaryNeed'] ?? map['primary_need']),
      referralActionId: map['referralActionId'] ?? map['referral_action_id'],
      stumpPathwayId: map['stumpPathwayId'] ?? map['stump_pathway_id'],
      openedEncounterId:
          map['openedEncounterId'] ?? map['opened_encounter_id'],
      precautions: (map['precautions'] is List)
          ? List<String>.from(
              (map['precautions'] as List).map((e) => e.toString()))
          : const [],
      baselineFunction: BaselineFunction.fromString(
          map['baselineFunction'] ?? map['baseline_function']),
      accessContext: rawContext is Map
          ? Map<String, dynamic>.from(rawContext)
          : const {},
      nextContactDue: AppDateTimeUtils.parseDateOnly(
          map['nextContactDue'] ?? map['next_contact_due']),
      assignedTo: map['assignedTo'] ?? map['assigned_to'],
      outcome: map['outcome'],
      notes: map['notes'],
      createdBy: map['createdBy'] ?? map['created_by'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(
          map['createdAt'] ?? map['created_at']),
      updatedAt:
          AppDateTimeUtils.parseToLocal(map['updatedAt'] ?? map['updated_at']),
      endedAt: AppDateTimeUtils.parseToLocal(map['endedAt'] ?? map['ended_at']),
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
