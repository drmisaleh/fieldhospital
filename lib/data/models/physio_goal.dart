import '../../app/utils/app_datetime_utils.dart';
import 'master_data_audit_event.dart';

// A goal set against a course of physiotherapy.
//
// Its own record rather than a field on the episode, because goals are listed,
// filtered by status, reviewed one at a time and dated. "Whose goals are due
// this week" is a question the caseload asks, and a paragraph cannot answer it.

/// What the goal is about. The categories a field hospital actually sets
/// goals in — including getting back to work or school, which in a
/// displacement setting is usually the goal the patient came for.
enum PhysioGoalCategory {
  mobility('Mobility'),
  selfCare('Self-care'),
  pain('Pain'),
  returnToWorkOrSchool('Return to work or school'),
  prostheticReadiness('Prosthetic readiness'),
  carerTraining('Carer training'),
  other('Other');

  const PhysioGoalCategory(this.displayName);
  final String displayName;

  static PhysioGoalCategory fromString(String? value) =>
      PhysioGoalCategory.values.firstWhere(
        (c) => c.name == value,
        orElse: () => PhysioGoalCategory.other,
      );
}

/// Where a goal stands.
///
/// [notMet] is a real outcome and deliberately not hidden: a course that ends
/// with a goal unmet is information about the service, and collapsing it into
/// "deferred" would make every caseload look successful.
enum PhysioGoalStatus {
  set('Set'),
  progressing('Progressing'),
  met('Met'),
  notMet('Not met'),
  revised('Revised'),
  deferred('Deferred');

  const PhysioGoalStatus(this.displayName);
  final String displayName;

  static PhysioGoalStatus fromString(String? value) =>
      PhysioGoalStatus.values.firstWhere(
        (s) => s.name == value,
        orElse: () => PhysioGoalStatus.set,
      );

  /// Whether this goal is still being worked towards.
  bool get isLive =>
      this == PhysioGoalStatus.set || this == PhysioGoalStatus.progressing;
}

class PhysioGoal {
  final String id;
  final String episodeId;
  final String patientId;
  final String goal;
  final PhysioGoalCategory category;

  /// Where the patient started, in their own terms. A goal without a baseline
  /// cannot be shown to have been reached.
  final String? baseline;
  final String? target;
  final DateTime? targetDate;

  final PhysioGoalStatus status;
  final DateTime setAt;
  final DateTime? reviewedAt;
  final String? setBy;
  final List<MasterDataAuditEvent> history;

  PhysioGoal({
    required this.id,
    required this.episodeId,
    required this.patientId,
    required this.goal,
    this.category = PhysioGoalCategory.mobility,
    this.baseline,
    this.target,
    this.targetDate,
    this.status = PhysioGoalStatus.set,
    required this.setAt,
    this.reviewedAt,
    this.setBy,
    this.history = const [],
  });

  /// Whether the target date has passed with the goal still live.
  bool isOverdue(DateTime asOf) {
    final due = targetDate;
    if (due == null || !status.isLive) return false;
    return due.isBefore(DateTime(asOf.year, asOf.month, asOf.day));
  }

  PhysioGoal copyWith({
    String? id,
    String? episodeId,
    String? patientId,
    String? goal,
    PhysioGoalCategory? category,
    String? baseline,
    String? target,
    DateTime? targetDate,
    PhysioGoalStatus? status,
    DateTime? setAt,
    DateTime? reviewedAt,
    String? setBy,
    List<MasterDataAuditEvent>? history,
    bool clearTargetDate = false,
    bool clearReviewedAt = false,
  }) {
    return PhysioGoal(
      id: id ?? this.id,
      episodeId: episodeId ?? this.episodeId,
      patientId: patientId ?? this.patientId,
      goal: goal ?? this.goal,
      category: category ?? this.category,
      baseline: baseline ?? this.baseline,
      target: target ?? this.target,
      targetDate: clearTargetDate ? null : (targetDate ?? this.targetDate),
      status: status ?? this.status,
      setAt: setAt ?? this.setAt,
      reviewedAt: clearReviewedAt ? null : (reviewedAt ?? this.reviewedAt),
      setBy: setBy ?? this.setBy,
      history: history ?? this.history,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'episodeId': episodeId,
        'patientId': patientId,
        'goal': goal,
        'category': category.name,
        'baseline': baseline,
        'target': target,
        'targetDate': AppDateTimeUtils.toDateOnlyIso(targetDate),
        'status': status.name,
        'setAt': AppDateTimeUtils.toUtcIsoRequired(setAt),
        'reviewedAt': AppDateTimeUtils.toUtcIso(reviewedAt),
        'setBy': setBy,
        'history': history.map((e) => e.toMap()).toList(),
      };

  factory PhysioGoal.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawHistory = map['history'];
    return PhysioGoal(
      id: docId ?? map['id'] ?? '',
      episodeId: (map['episodeId'] ?? map['episode_id'] ?? '').toString(),
      patientId: (map['patientId'] ?? map['patient_id'] ?? '').toString(),
      goal: map['goal'] ?? '',
      category: PhysioGoalCategory.fromString(map['category']),
      baseline: map['baseline'],
      target: map['target'],
      targetDate: AppDateTimeUtils.parseDateOnly(
          map['targetDate'] ?? map['target_date']),
      status: PhysioGoalStatus.fromString(map['status']),
      setAt:
          AppDateTimeUtils.parseToLocalRequired(map['setAt'] ?? map['set_at']),
      reviewedAt: AppDateTimeUtils.parseToLocal(
          map['reviewedAt'] ?? map['reviewed_at']),
      setBy: map['setBy'] ?? map['set_by'],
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
