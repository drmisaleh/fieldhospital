import '../../app/utils/app_datetime_utils.dart';
import 'clinical_module.dart';

/// Where an entry on a module's register stands.
enum ModuleEpisodeStatus {
  active('Active'),
  paused('Paused'),
  closed('Closed'),
  lostToFollowUp('Lost to follow-up');

  const ModuleEpisodeStatus(this.label);
  final String label;

  /// Closed or lost: the entry has ended, and ended with a reason.
  bool get isEnd => this == closed || this == lostToFollowUp;

  static ModuleEpisodeStatus fromWire(Object? raw) => values.firstWhere(
        (s) => s.name == raw,
        orElse: () => ModuleEpisodeStatus.active,
      );
}

/// One patient's entry on a composed module's register (module_episodes,
/// 20261208200000): a diabetic followed in the medical clinic, a chronic
/// wound dressed for months. Patient-scoped, like the built-in pathways, so
/// it outlives every visit it is seen at.
///
/// One open entry per patient per module; the database refuses a second.
/// A register may never end - a chronic disease stays active for years - and
/// one that does ends with a reason.
class ModuleEpisode {
  final String id;
  final String patientId;
  final ClinicalModule module;

  /// The visit it was entered from, if any.
  final String? encounterId;
  final ModuleEpisodeStatus status;

  /// One of the module's register phases, or null.
  final String? phase;

  /// The day the patient is next due; null when nothing is booked.
  final DateTime? nextDue;
  final String? enrolledFor;

  /// The member of staff coordinating this entry: who an overdue review is
  /// for (20261210200000). Null when nobody is named.
  final String? coordinatorId;
  final String? closureReason;
  final String? outcome;
  final String? notes;
  final String? createdByName;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? endedAt;

  const ModuleEpisode({
    required this.id,
    required this.patientId,
    required this.module,
    this.encounterId,
    this.status = ModuleEpisodeStatus.active,
    this.phase,
    this.nextDue,
    this.enrolledFor,
    this.coordinatorId,
    this.closureReason,
    this.outcome,
    this.notes,
    this.createdByName,
    required this.createdAt,
    this.updatedAt,
    this.endedAt,
  });

  bool get isOpen => !status.isEnd;

  /// Due before [asOf]'s day, on an entry still being followed. A paused
  /// entry is not overdue: pausing it is how a clinician says so.
  bool isOverdue(DateTime asOf) {
    final due = nextDue;
    if (due == null || status != ModuleEpisodeStatus.active) return false;
    return due.isBefore(DateTime(asOf.year, asOf.month, asOf.day));
  }

  ModuleEpisode copyWith({
    ModuleEpisodeStatus? status,
    String? phase,
    DateTime? nextDue,
    String? enrolledFor,
    String? coordinatorId,
    String? closureReason,
    String? outcome,
    String? notes,
    bool clearPhase = false,
    bool clearNextDue = false,
    bool clearCoordinator = false,
  }) {
    return ModuleEpisode(
      id: id,
      patientId: patientId,
      module: module,
      encounterId: encounterId,
      status: status ?? this.status,
      phase: clearPhase ? null : (phase ?? this.phase),
      nextDue: clearNextDue ? null : (nextDue ?? this.nextDue),
      enrolledFor: enrolledFor ?? this.enrolledFor,
      coordinatorId:
          clearCoordinator ? null : (coordinatorId ?? this.coordinatorId),
      closureReason: closureReason ?? this.closureReason,
      outcome: outcome ?? this.outcome,
      notes: notes ?? this.notes,
      createdByName: createdByName,
      createdAt: createdAt,
      updatedAt: updatedAt,
      endedAt: endedAt,
    );
  }

  static String? _day(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';

  /// What the app writes. The guard keeps updated_at and ended_at, and
  /// clears a closure reason on an entry reopened.
  Map<String, dynamic> toMap() => {
        'patientId': patientId,
        'module': module.wire,
        'encounterId': encounterId,
        'status': status.name,
        'phase': phase,
        'nextDue': _day(nextDue),
        'enrolledFor': enrolledFor,
        'coordinatorId': coordinatorId,
        'closureReason': closureReason,
        'outcome': outcome,
        'notes': notes,
        'createdByName': createdByName,
      };

  factory ModuleEpisode.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawDue = map['nextDue'] ?? map['next_due'];
    return ModuleEpisode(
      id: docId ?? (map['id'] ?? '').toString(),
      patientId: (map['patientId'] ?? map['patient_id'] ?? '').toString(),
      module: ClinicalModule.fromWire(map['module']) ??
          ClinicalModule.fromWire('unknown_module')!,
      encounterId: (map['encounterId'] ?? map['encounter_id'])?.toString(),
      status: ModuleEpisodeStatus.fromWire(map['status']),
      phase: map['phase']?.toString(),
      // A date, not a moment: read as the local day it names.
      nextDue: rawDue == null ? null : DateTime.tryParse(rawDue.toString()),
      enrolledFor: (map['enrolledFor'] ?? map['enrolled_for'])?.toString(),
      coordinatorId:
          (map['coordinatorId'] ?? map['coordinator_id'])?.toString(),
      closureReason:
          (map['closureReason'] ?? map['closure_reason'])?.toString(),
      outcome: map['outcome']?.toString(),
      notes: map['notes']?.toString(),
      createdByName:
          (map['createdByName'] ?? map['created_by_name'])?.toString(),
      createdAt: AppDateTimeUtils.parseToLocal(
              map['createdAt'] ?? map['created_at']) ??
          DateTime.now(),
      updatedAt:
          AppDateTimeUtils.parseToLocal(map['updatedAt'] ?? map['updated_at']),
      endedAt:
          AppDateTimeUtils.parseToLocal(map['endedAt'] ?? map['ended_at']),
    );
  }
}
