import '../../app/utils/app_datetime_utils.dart';
import 'master_data_audit_event.dart';

// A course of mental health and psychosocial support.
//
// Everything in this file is the OPEN layer: the fact of the work, the risk,
// and a summary the counsellor writes deliberately for the chart. The
// narrative of what was said is a separate record behind a separate policy,
// and nothing here reaches it.

/// How far this person has come with the service.
///
/// Declining support is a status, not a failure to record. Somebody who says
/// no this week may say yes next week, and an episode closed as declined can
/// reopen — which is why [closedDeclined] is not a terminus.
enum MhpssStatus {
  referred('Referred'),
  engaged('Engaged'),
  active('Active'),
  onHold('On hold'),
  closedResolved('Closed'),
  closedDeclined('Declined support'),
  lostToFollowUp('Lost to follow-up');

  const MhpssStatus(this.displayName);
  final String displayName;

  static MhpssStatus fromString(String? value) =>
      MhpssStatus.values.firstWhere(
        (s) => s.name == value,
        orElse: () => MhpssStatus.referred,
      );

  /// The same table `mhpss_episodes_guard()` enforces.
  Set<MhpssStatus> get next {
    switch (this) {
      case MhpssStatus.referred:
        return const {
          MhpssStatus.engaged,
          MhpssStatus.closedDeclined,
          MhpssStatus.lostToFollowUp,
        };
      case MhpssStatus.engaged:
        return const {
          MhpssStatus.active,
          MhpssStatus.closedDeclined,
          MhpssStatus.lostToFollowUp,
        };
      case MhpssStatus.active:
        return const {
          MhpssStatus.onHold,
          MhpssStatus.closedResolved,
          MhpssStatus.closedDeclined,
          MhpssStatus.lostToFollowUp,
        };
      case MhpssStatus.onHold:
        return const {
          MhpssStatus.active,
          MhpssStatus.closedResolved,
          MhpssStatus.closedDeclined,
          MhpssStatus.lostToFollowUp,
        };
      case MhpssStatus.closedResolved:
      case MhpssStatus.closedDeclined:
        return const {MhpssStatus.active};
      case MhpssStatus.lostToFollowUp:
        return const {MhpssStatus.active, MhpssStatus.closedDeclined};
    }
  }

  bool canMoveTo(MhpssStatus target) => next.contains(target);

  bool get isResting =>
      this == MhpssStatus.closedResolved ||
      this == MhpssStatus.closedDeclined ||
      this == MhpssStatus.lostToFollowUp;
}

/// How this person reached the service.
///
/// Worth recording because it is the service's own feedback: an MHPSS team
/// nobody self-refers to, or that only ever hears from one ward, has a reach
/// problem no clinical field would show.
enum MhpssEntryRoute {
  self('Self-referred'),
  clinicalReferral('Clinical referral'),
  wardRound('Found on a ward round'),
  outreachAfterIncident('Outreach after an incident'),
  family('Brought by family'),
  protectionActor('Protection actor');

  const MhpssEntryRoute(this.displayName);
  final String displayName;

  static MhpssEntryRoute fromString(String? value) =>
      MhpssEntryRoute.values.firstWhere(
        (r) => r.name == value,
        orElse: () => MhpssEntryRoute.clinicalReferral,
      );
}

/// How much danger this person is in.
///
/// This is the field that crosses to the treating team by design. The seal is
/// around the narrative, not around the danger — a night nurse who does not
/// know is a night nurse who cannot act.
///
/// [notAssessed] is an explicit value rather than null because "nobody asked"
/// and "asked and found none" are different facts, and treating silence as
/// safety is how a risk goes unrecorded.
enum MhpssRiskLevel {
  notAssessed('Not assessed'),
  none('No current risk'),
  concern('Concern'),
  imminent('Imminent');

  const MhpssRiskLevel(this.displayName);
  final String displayName;

  static MhpssRiskLevel fromString(String? value) =>
      MhpssRiskLevel.values.firstWhere(
        (r) => r.name == value,
        orElse: () => MhpssRiskLevel.notAssessed,
      );

  /// Whether this level is one the treating team must be told about.
  bool get isActionable =>
      this == MhpssRiskLevel.concern || this == MhpssRiskLevel.imminent;

  /// Severity order, for sorting a caseload.
  int get severity => index;
}

class MhpssEpisode {
  final String id;
  final String patientId;
  final MhpssStatus status;
  final MhpssEntryRoute entryRoute;

  /// A soft reference, like its physiotherapy counterpart.
  final String? referralActionId;
  final String? openedEncounterId;

  /// Needs-led, not a diagnosis. Wire values from [MhpssCatalog.concerns].
  final List<String> presentingConcerns;

  final MhpssRiskLevel riskLevel;
  final List<String> riskDomains;

  /// Whether the patient has agreed that a summary may be shared with the
  /// treating team.
  ///
  /// Governs [summaryForChart] and nothing else. It does **not** gate
  /// [riskLevel] or the safety plan: a patient may decline to have their
  /// bereavement discussed on a ward round; they cannot decline to have
  /// "do not leave alone" reach the night nurse.
  final bool consentToShareSummary;
  final String? summaryForChart;
  final DateTime? summaryUpdatedAt;

  /// Whether the existence of this episode is hidden from the general chart.
  ///
  /// For a sexual-violence disclosure, a detention-related case or a
  /// protection referral, the fact that MHPSS is involved is itself the
  /// sensitive thing — a chart row naming it can put a patient at risk from
  /// whoever brought them in.
  ///
  /// Enforced in Postgres, not here: a hidden episode is not filtered out of
  /// a list by the app, it is not returned by the database at all.
  final bool isConfidential;

  /// The clinician outside MHPSS who is still let in when this episode is
  /// hidden. Required by a check constraint once a confidential episode
  /// carries real risk: confidentiality may narrow the audience to one
  /// person, but it may never empty it.
  final String? safetyContactId;

  final bool interpreterUsed;
  final String? language;

  final DateTime? nextContactDue;
  final String? assignedTo;
  final String? createdBy;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? endedAt;
  final List<MasterDataAuditEvent> history;

  MhpssEpisode({
    required this.id,
    required this.patientId,
    this.status = MhpssStatus.referred,
    this.entryRoute = MhpssEntryRoute.clinicalReferral,
    this.referralActionId,
    this.openedEncounterId,
    this.presentingConcerns = const [],
    this.riskLevel = MhpssRiskLevel.notAssessed,
    this.riskDomains = const [],
    this.consentToShareSummary = false,
    this.summaryForChart,
    this.summaryUpdatedAt,
    this.isConfidential = false,
    this.safetyContactId,
    this.interpreterUsed = false,
    this.language,
    this.nextContactDue,
    this.assignedTo,
    this.createdBy,
    required this.createdAt,
    this.updatedAt,
    this.endedAt,
    this.history = const [],
  });

  bool get isOpen => endedAt == null;

  /// Whether this episode may legally be hidden as it stands.
  ///
  /// Mirrors the `mhpss_confidential_risk_needs_contact` constraint so the UI
  /// can refuse before the database has to.
  bool get confidentialityIsValid =>
      !(isConfidential && riskLevel.isActionable && safetyContactId == null);

  /// Whether the treating team can see anything of this episode at all.
  bool get isVisibleToTreatingTeam => !isConfidential;

  /// The episode after this patient has asked that their summary no longer
  /// be shared.
  ///
  /// The summary goes with the consent. It does not come back if consent is
  /// given again later — the counsellor writes a new one, because restoring
  /// text somebody had withdrawn on the strength of a flag being flipped
  /// twice is not a behaviour anyone should have to reason about.
  MhpssEpisode withdrawConsent() => copyWith(
        consentToShareSummary: false,
        clearSummaryForChart: true,
      );

  /// Whether a summary is currently being shared with the treating team.
  bool get isSharingSummary =>
      consentToShareSummary &&
      summaryForChart != null &&
      summaryForChart!.trim().isNotEmpty;

  bool isOverdue(DateTime asOf) {
    final due = nextContactDue;
    if (due == null || !isOpen) return false;
    return due.isBefore(DateTime(asOf.year, asOf.month, asOf.day));
  }

  MhpssEpisode copyWith({
    String? id,
    String? patientId,
    MhpssStatus? status,
    MhpssEntryRoute? entryRoute,
    String? referralActionId,
    String? openedEncounterId,
    List<String>? presentingConcerns,
    MhpssRiskLevel? riskLevel,
    List<String>? riskDomains,
    bool? consentToShareSummary,
    String? summaryForChart,
    DateTime? summaryUpdatedAt,
    bool? isConfidential,
    String? safetyContactId,
    bool? interpreterUsed,
    String? language,
    DateTime? nextContactDue,
    String? assignedTo,
    String? createdBy,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? endedAt,
    List<MasterDataAuditEvent>? history,
    bool clearReferralActionId = false,
    bool clearSummaryForChart = false,
    bool clearSafetyContactId = false,
    bool clearNextContactDue = false,
    bool clearAssignedTo = false,
    bool clearEndedAt = false,
  }) {
    return MhpssEpisode(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      status: status ?? this.status,
      entryRoute: entryRoute ?? this.entryRoute,
      referralActionId: clearReferralActionId
          ? null
          : (referralActionId ?? this.referralActionId),
      openedEncounterId: openedEncounterId ?? this.openedEncounterId,
      presentingConcerns: presentingConcerns ?? this.presentingConcerns,
      riskLevel: riskLevel ?? this.riskLevel,
      riskDomains: riskDomains ?? this.riskDomains,
      consentToShareSummary:
          consentToShareSummary ?? this.consentToShareSummary,
      // A summary cannot outlive the consent it was shared under, so the
      // model will not build one that does. mhpss_episodes_guard() clears it
      // on withdrawal and mhpss_summary_requires_consent refuses it
      // otherwise; a Dart object that could hold the state neither of them
      // allows would only be a way to be surprised later.
      summaryForChart: (clearSummaryForChart ||
              !(consentToShareSummary ?? this.consentToShareSummary))
          ? null
          : (summaryForChart ?? this.summaryForChart),
      summaryUpdatedAt: summaryUpdatedAt ?? this.summaryUpdatedAt,
      isConfidential: isConfidential ?? this.isConfidential,
      safetyContactId: clearSafetyContactId
          ? null
          : (safetyContactId ?? this.safetyContactId),
      interpreterUsed: interpreterUsed ?? this.interpreterUsed,
      language: language ?? this.language,
      nextContactDue:
          clearNextContactDue ? null : (nextContactDue ?? this.nextContactDue),
      assignedTo: clearAssignedTo ? null : (assignedTo ?? this.assignedTo),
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
        'entryRoute': entryRoute.name,
        'referralActionId': referralActionId,
        'openedEncounterId': openedEncounterId,
        'presentingConcerns': presentingConcerns,
        'riskLevel': riskLevel.name,
        'riskDomains': riskDomains,
        'consentToShareSummary': consentToShareSummary,
        'summaryForChart': summaryForChart,
        'summaryUpdatedAt': AppDateTimeUtils.toUtcIso(summaryUpdatedAt),
        'isConfidential': isConfidential,
        'safetyContactId': safetyContactId,
        'interpreterUsed': interpreterUsed,
        'language': language,
        'nextContactDue': AppDateTimeUtils.toDateOnlyIso(nextContactDue),
        'assignedTo': assignedTo,
        'createdBy': createdBy,
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
        'updatedAt': AppDateTimeUtils.toUtcIso(updatedAt),
        'endedAt': AppDateTimeUtils.toUtcIso(endedAt),
        'history': history.map((e) => e.toMap()).toList(),
      };

  static List<String> _strings(dynamic raw) =>
      raw is List ? raw.map((e) => e.toString()).toList() : const [];

  factory MhpssEpisode.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawHistory = map['history'];
    return MhpssEpisode(
      id: docId ?? map['id'] ?? '',
      patientId: (map['patientId'] ?? map['patient_id'] ?? '').toString(),
      status: MhpssStatus.fromString(map['status']),
      entryRoute:
          MhpssEntryRoute.fromString(map['entryRoute'] ?? map['entry_route']),
      referralActionId: map['referralActionId'] ?? map['referral_action_id'],
      openedEncounterId:
          map['openedEncounterId'] ?? map['opened_encounter_id'],
      presentingConcerns:
          _strings(map['presentingConcerns'] ?? map['presenting_concerns']),
      riskLevel: MhpssRiskLevel.fromString(map['riskLevel'] ?? map['risk_level']),
      riskDomains: _strings(map['riskDomains'] ?? map['risk_domains']),
      consentToShareSummary: (map['consentToShareSummary'] ??
          map['consent_to_share_summary'] ??
          false) as bool,
      // Belt and braces. The database cannot hold a summary without consent,
      // but an older build's cached row or a hand-written fixture could, and
      // rendering one would show a patient's words to a team they had
      // withdrawn them from.
      summaryForChart: ((map['consentToShareSummary'] ??
                  map['consent_to_share_summary'] ??
                  false) as bool)
          ? (map['summaryForChart'] ?? map['summary_for_chart'])
          : null,
      summaryUpdatedAt: AppDateTimeUtils.parseToLocal(
          map['summaryUpdatedAt'] ?? map['summary_updated_at']),
      isConfidential:
          (map['isConfidential'] ?? map['is_confidential'] ?? false) as bool,
      safetyContactId: map['safetyContactId'] ?? map['safety_contact_id'],
      interpreterUsed:
          (map['interpreterUsed'] ?? map['interpreter_used'] ?? false) as bool,
      language: map['language'],
      nextContactDue: AppDateTimeUtils.parseDateOnly(
          map['nextContactDue'] ?? map['next_contact_due']),
      assignedTo: map['assignedTo'] ?? map['assigned_to'],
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
