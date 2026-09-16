import '../../app/utils/app_datetime_utils.dart';
import 'master_data_audit_event.dart';
import 'surgical_procedure.dart' show Laterality;

// A residual limb and its road to a prosthesis. Patient-scoped, like a
// pregnancy: the amputation, every dressing clinic, a revision and the
// prosthetic fitting are one pathway.
//
// A patient may have two of these at once. A bilateral amputee is not an edge
// case in a war-surgery hospital, so nothing here - and nothing in the schema
// - assumes one open pathway per patient. Two are told apart by their
// [amputationLevel] and [laterality].

/// Where a residual limb stands on the way to a prosthesis.
///
/// A cycle, not a ladder. A socket that exposes a bone spur sends a patient
/// back from fitting to revision, and post-revision healing re-enters scar
/// maturation. Writing this as one-way would make the honest path
/// unrecordable.
enum StumpStatus {
  acuteHealing('Acute healing'),
  scarMaturation('Scar maturation'),
  revisionRequired('Revision required'),
  postRevisionHealing('Post-revision healing'),
  prostheticFitting('Prosthetic fitting'),
  rehabilitated('Rehabilitated');

  const StumpStatus(this.displayName);
  final String displayName;

  static StumpStatus fromString(String? value) => StumpStatus.values.firstWhere(
        (s) => s.name == value,
        orElse: () => StumpStatus.acuteHealing,
      );

  Set<StumpStatus> get next {
    switch (this) {
      case StumpStatus.acuteHealing:
        return const {
          StumpStatus.scarMaturation,
          StumpStatus.revisionRequired,
        };
      case StumpStatus.scarMaturation:
        return const {
          StumpStatus.prostheticFitting,
          StumpStatus.revisionRequired,
        };
      case StumpStatus.revisionRequired:
        return const {StumpStatus.postRevisionHealing};
      case StumpStatus.postRevisionHealing:
        return const {
          StumpStatus.scarMaturation,
          StumpStatus.prostheticFitting,
          StumpStatus.revisionRequired,
        };
      case StumpStatus.prostheticFitting:
        // The socket is where a bone spur or a neuroma finally declares
        // itself, so fitting must be able to send a patient back.
        return const {
          StumpStatus.rehabilitated,
          StumpStatus.revisionRequired,
        };
      case StumpStatus.rehabilitated:
        // Late revision happens years later. Rehabilitated is where a patient
        // rests, not a door that locks behind them.
        return const {StumpStatus.revisionRequired};
    }
  }

  bool canMoveTo(StumpStatus target) => next.contains(target);
}

enum AmputationLevel {
  partialFoot('Partial foot'),
  transtibial('Transtibial (below knee)'),
  kneeDisarticulation('Knee disarticulation'),
  transfemoral('Transfemoral (above knee)'),
  hipDisarticulation('Hip disarticulation'),
  partialHand('Partial hand'),
  transradial('Transradial (below elbow)'),
  elbowDisarticulation('Elbow disarticulation'),
  transhumeral('Transhumeral (above elbow)'),
  shoulderDisarticulation('Shoulder disarticulation');

  const AmputationLevel(this.displayName);
  final String displayName;

  static AmputationLevel fromString(String? value) =>
      AmputationLevel.values.firstWhere(
        (l) => l.name == value,
        orElse: () => AmputationLevel.transtibial,
      );
}

class StumpPathway {
  final String id;
  final String patientId;
  final StumpStatus status;

  final AmputationLevel amputationLevel;

  /// Reused from the surgical models rather than declared again here: the
  /// theatre record already speaks this vocabulary.
  final Laterality laterality;

  final DateTime amputationDate;
  final String? amputationEncounterId;

  /// A prominence under the scar is what sends a stump back for revision.
  final bool boneProminencePresent;

  /// 0-10, the same scale as a vital sign's pain score.
  final int? phantomPainSeverity;

  /// The referral that sent the patient to a prosthetic centre. A soft
  /// reference: referrals live across several action tables, so there is no
  /// foreign key to hang this on.
  final String? prostheticCenterReferralId;

  final String? notes;
  final String? createdBy;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? endedAt;
  final List<MasterDataAuditEvent> history;

  StumpPathway({
    required this.id,
    required this.patientId,
    this.status = StumpStatus.acuteHealing,
    this.amputationLevel = AmputationLevel.transtibial,
    this.laterality = Laterality.na,
    required this.amputationDate,
    this.amputationEncounterId,
    this.boneProminencePresent = false,
    this.phantomPainSeverity,
    this.prostheticCenterReferralId,
    this.notes,
    this.createdBy,
    required this.createdAt,
    this.updatedAt,
    this.endedAt,
    this.history = const [],
  });

  /// Open until somebody closes it. Rehabilitated is a resting place, not an
  /// end: a stump can need revising years after a prosthesis was fitted.
  bool get isOpen => endedAt == null;

  String get label => laterality == Laterality.na
      ? amputationLevel.displayName
      : '${laterality.label} ${amputationLevel.displayName}';

  StumpPathway copyWith({
    String? id,
    String? patientId,
    StumpStatus? status,
    AmputationLevel? amputationLevel,
    Laterality? laterality,
    DateTime? amputationDate,
    String? amputationEncounterId,
    bool? boneProminencePresent,
    int? phantomPainSeverity,
    String? prostheticCenterReferralId,
    String? notes,
    String? createdBy,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? endedAt,
    List<MasterDataAuditEvent>? history,
    bool clearPhantomPainSeverity = false,
    bool clearProstheticCenterReferralId = false,
    bool clearEndedAt = false,
  }) {
    return StumpPathway(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      status: status ?? this.status,
      amputationLevel: amputationLevel ?? this.amputationLevel,
      laterality: laterality ?? this.laterality,
      amputationDate: amputationDate ?? this.amputationDate,
      amputationEncounterId:
          amputationEncounterId ?? this.amputationEncounterId,
      boneProminencePresent:
          boneProminencePresent ?? this.boneProminencePresent,
      phantomPainSeverity: clearPhantomPainSeverity
          ? null
          : (phantomPainSeverity ?? this.phantomPainSeverity),
      prostheticCenterReferralId: clearProstheticCenterReferralId
          ? null
          : (prostheticCenterReferralId ?? this.prostheticCenterReferralId),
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
        'amputationLevel': amputationLevel.name,
        'laterality': laterality.value,
        'amputationDate':
            AppDateTimeUtils.toDateOnlyIsoRequired(amputationDate),
        'amputationEncounterId': amputationEncounterId,
        'boneProminencePresent': boneProminencePresent,
        'phantomPainSeverity': phantomPainSeverity,
        'prostheticCenterReferralId': prostheticCenterReferralId,
        'notes': notes,
        'createdBy': createdBy,
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
        'updatedAt': AppDateTimeUtils.toUtcIso(updatedAt),
        'endedAt': AppDateTimeUtils.toUtcIso(endedAt),
        'history': history.map((e) => e.toMap()).toList(),
      };

  factory StumpPathway.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawHistory = map['history'];
    return StumpPathway(
      id: docId ?? map['id'] ?? '',
      patientId: (map['patientId'] ?? map['patient_id'] ?? '').toString(),
      status: StumpStatus.fromString(map['status']),
      amputationLevel: AmputationLevel.fromString(
          map['amputationLevel'] ?? map['amputation_level']),
      laterality: Laterality.fromString(map['laterality']),
      amputationDate: AppDateTimeUtils.parseDateOnlyRequired(
          map['amputationDate'] ?? map['amputation_date']),
      amputationEncounterId:
          map['amputationEncounterId'] ?? map['amputation_encounter_id'],
      boneProminencePresent: (map['boneProminencePresent'] ??
          map['bone_prominence_present'] ??
          false) as bool,
      phantomPainSeverity:
          ((map['phantomPainSeverity'] ?? map['phantom_pain_severity'])
                  as num?)
              ?.toInt(),
      prostheticCenterReferralId: map['prostheticCenterReferralId'] ??
          map['prosthetic_center_referral_id'],
      notes: map['notes'],
      createdBy: map['createdBy'] ?? map['created_by'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(
          map['createdAt'] ?? map['created_at']),
      updatedAt:
          AppDateTimeUtils.parseToLocal(map['updatedAt'] ?? map['updated_at']),
      endedAt:
          AppDateTimeUtils.parseToLocal(map['endedAt'] ?? map['ended_at']),
      history: rawHistory is List
          ? rawHistory
              .whereType<Map>()
              .map((e) => MasterDataAuditEvent.fromMap(
                  Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }
}
