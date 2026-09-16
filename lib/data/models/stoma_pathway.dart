import '../../app/utils/app_datetime_utils.dart';
import 'master_data_audit_event.dart';

// A diverting stoma and the road back from it. Like a pregnancy it outlives
// any one encounter: the laparotomy that brought it out, the outpatient
// contrast study weeks later and the takedown admission months after that all
// belong to the same pathway.

/// Where a stoma stands on the way to being closed.
///
/// Forward, with two honest exceptions. A contrast study that finds a
/// stricture sends a patient who was ready back to be studied again, and a
/// pathway can be closed from anywhere - a stoma made permanent, a patient
/// transferred out, a death. Modelling it as a one-way ladder would force
/// clinicians to lie to the form.
enum StomaStatus {
  diverted('Diverted'),
  awaitingContrastStudy('Awaiting contrast study'),
  readyForTakedown('Ready for takedown'),
  reversed('Reversed'),
  closed('Closed');

  const StomaStatus(this.displayName);
  final String displayName;

  static StomaStatus fromString(String? value) => StomaStatus.values.firstWhere(
        (s) => s.name == value,
        orElse: () => StomaStatus.diverted,
      );

  /// The statuses this one may move to.
  Set<StomaStatus> get next {
    switch (this) {
      case StomaStatus.diverted:
        return const {StomaStatus.awaitingContrastStudy, StomaStatus.closed};
      case StomaStatus.awaitingContrastStudy:
        return const {StomaStatus.readyForTakedown, StomaStatus.closed};
      case StomaStatus.readyForTakedown:
        // Back to the study when it turns out not to be clear after all.
        return const {
          StomaStatus.reversed,
          StomaStatus.awaitingContrastStudy,
          StomaStatus.closed,
        };
      case StomaStatus.reversed:
        return const {StomaStatus.closed};
      case StomaStatus.closed:
        return const {};
    }
  }

  bool canMoveTo(StomaStatus target) => next.contains(target);

  bool get isTerminal => this == StomaStatus.closed;
}

/// What was brought out. Separate from [StomaConfiguration] because they are
/// two independent axes: a loop colostomy and an end colostomy are the same
/// tissue and a different operation to reverse.
enum StomaType {
  colostomy('Colostomy'),
  ileostomy('Ileostomy'),
  jejunostomy('Jejunostomy');

  const StomaType(this.displayName);
  final String displayName;

  static StomaType fromString(String? value) => StomaType.values.firstWhere(
        (s) => s.name == value,
        orElse: () => StomaType.colostomy,
      );
}

enum StomaConfiguration {
  loop('Loop'),
  endWithMucousFistula('End with mucous fistula'),
  end('End');

  const StomaConfiguration(this.displayName);
  final String displayName;

  static StomaConfiguration fromString(String? value) =>
      StomaConfiguration.values.firstWhere(
        (c) => c.name == value,
        orElse: () => StomaConfiguration.loop,
      );
}

/// What the distal contrast study found. Takedown waits on [clear].
enum DistalClearance {
  notDone('Not done'),
  pending('Pending'),
  clear('Clear'),
  strictured('Stricture'),
  leaking('Leak');

  const DistalClearance(this.displayName);
  final String displayName;

  static DistalClearance fromString(String? value) =>
      DistalClearance.values.firstWhere(
        (c) => c.name == value,
        orElse: () => DistalClearance.notDone,
      );
}

class StomaPathway {
  final String id;
  final String patientId;
  final StomaStatus status;

  final StomaType stomaType;
  final StomaConfiguration configuration;

  /// When the stoma was brought out (date only).
  final DateTime creationDate;

  /// The encounter it was formed at, when that visit is on this system.
  final String? creationEncounterId;

  final DateTime? distalLoopogramDate;
  final DistalClearance clearanceStatus;

  final String? takedownEncounterId;
  final String? notes;

  final String? createdBy;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? endedAt;
  final List<MasterDataAuditEvent> history;

  StomaPathway({
    required this.id,
    required this.patientId,
    this.status = StomaStatus.diverted,
    this.stomaType = StomaType.colostomy,
    this.configuration = StomaConfiguration.loop,
    required this.creationDate,
    this.creationEncounterId,
    this.distalLoopogramDate,
    this.clearanceStatus = DistalClearance.notDone,
    this.takedownEncounterId,
    this.notes,
    this.createdBy,
    required this.createdAt,
    this.updatedAt,
    this.endedAt,
    this.history = const [],
  });

  bool get isOpen => !status.isTerminal;

  /// Takedown waits on a study that came back clear - not merely on one
  /// having been done.
  bool get isTakedownReady => clearanceStatus == DistalClearance.clear;

  String get label => '${configuration.displayName} ${stomaType.displayName}';

  StomaPathway copyWith({
    String? id,
    String? patientId,
    StomaStatus? status,
    StomaType? stomaType,
    StomaConfiguration? configuration,
    DateTime? creationDate,
    String? creationEncounterId,
    DateTime? distalLoopogramDate,
    DistalClearance? clearanceStatus,
    String? takedownEncounterId,
    String? notes,
    String? createdBy,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? endedAt,
    List<MasterDataAuditEvent>? history,
    bool clearDistalLoopogramDate = false,
    bool clearTakedownEncounterId = false,
    bool clearEndedAt = false,
  }) {
    return StomaPathway(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      status: status ?? this.status,
      stomaType: stomaType ?? this.stomaType,
      configuration: configuration ?? this.configuration,
      creationDate: creationDate ?? this.creationDate,
      creationEncounterId: creationEncounterId ?? this.creationEncounterId,
      distalLoopogramDate: clearDistalLoopogramDate
          ? null
          : (distalLoopogramDate ?? this.distalLoopogramDate),
      clearanceStatus: clearanceStatus ?? this.clearanceStatus,
      takedownEncounterId: clearTakedownEncounterId
          ? null
          : (takedownEncounterId ?? this.takedownEncounterId),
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
        'stomaType': stomaType.name,
        'configuration': configuration.name,
        'creationDate': AppDateTimeUtils.toDateOnlyIsoRequired(creationDate),
        'creationEncounterId': creationEncounterId,
        'distalLoopogramDate':
            AppDateTimeUtils.toDateOnlyIso(distalLoopogramDate),
        'clearanceStatus': clearanceStatus.name,
        'takedownEncounterId': takedownEncounterId,
        'notes': notes,
        'createdBy': createdBy,
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
        'updatedAt': AppDateTimeUtils.toUtcIso(updatedAt),
        'endedAt': AppDateTimeUtils.toUtcIso(endedAt),
        'history': history.map((e) => e.toMap()).toList(),
      };

  factory StomaPathway.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawHistory = map['history'];
    return StomaPathway(
      id: docId ?? map['id'] ?? '',
      patientId: (map['patientId'] ?? map['patient_id'] ?? '').toString(),
      status: StomaStatus.fromString(map['status']),
      stomaType: StomaType.fromString(map['stomaType'] ?? map['stoma_type']),
      configuration: StomaConfiguration.fromString(map['configuration']),
      creationDate: AppDateTimeUtils.parseDateOnlyRequired(
          map['creationDate'] ?? map['creation_date']),
      creationEncounterId:
          map['creationEncounterId'] ?? map['creation_encounter_id'],
      distalLoopogramDate: AppDateTimeUtils.parseDateOnly(
          map['distalLoopogramDate'] ?? map['distal_loopogram_date']),
      clearanceStatus: DistalClearance.fromString(
          map['clearanceStatus'] ?? map['clearance_status']),
      takedownEncounterId:
          map['takedownEncounterId'] ?? map['takedown_encounter_id'],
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
