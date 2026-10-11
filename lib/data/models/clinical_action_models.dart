import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'surgical_record.dart';
import 'surgical_procedure.dart';
import 'medication_models.dart';
import 'clinical_service.dart';
import 'imaging_models.dart';
import '../../app/utils/app_datetime_utils.dart';
export 'surgical_record.dart' show SurgeryStatus;
export 'surgical_procedure.dart';
export 'medication_models.dart';
export 'clinical_service.dart' show EncounterDisposition;

enum ActionCategory {
  laboratory,
  radiology,
  medication,
  procedure,
  bedsideIntervention,
  consultation,
  surgery,
  monitoring,
  nursingInstruction,
  followUp,
  referral,
  disposition;

  String get displayName {
    switch (this) {
      case ActionCategory.laboratory:
        return 'Laboratory';
      case ActionCategory.radiology:
        return 'Imaging / Radiology';
      case ActionCategory.medication:
        return 'Medication';
      case ActionCategory.procedure:
        return 'Procedure';
      case ActionCategory.bedsideIntervention:
        return 'Bedside Intervention';
      case ActionCategory.consultation:
        return 'Consultation';
      case ActionCategory.surgery:
        return 'Surgery';
      case ActionCategory.monitoring:
        return 'Monitoring';
      case ActionCategory.nursingInstruction:
        return 'Nursing Instructions';
      case ActionCategory.followUp:
        return 'Follow-up';
      case ActionCategory.referral:
        return 'External Referral';
      case ActionCategory.disposition:
        return 'Disposition / Referral';
    }
  }

  String get collectionName {
    switch (this) {
      case ActionCategory.laboratory:
        return 'laboratory_requests';
      case ActionCategory.radiology:
        return 'radiology_requests';
      case ActionCategory.medication:
        return 'medication_orders';
      case ActionCategory.procedure:
        return 'procedures';
      case ActionCategory.bedsideIntervention:
        return 'bedside_interventions';
      case ActionCategory.consultation:
        return 'consultations';
      case ActionCategory.surgery:
        return 'surgery_requests';
      case ActionCategory.monitoring:
        return 'monitoring_orders';
      case ActionCategory.nursingInstruction:
        return 'nursing_instructions';
      case ActionCategory.followUp:
        return 'follow_up_orders';
      case ActionCategory.referral:
        return 'referral_orders';
      case ActionCategory.disposition:
        return 'disposition_orders';
    }
  }

  IconData get icon {
    switch (this) {
      case ActionCategory.laboratory:
        return LucideIcons.flaskConical;
      case ActionCategory.radiology:
        return LucideIcons.scanLine;
      case ActionCategory.medication:
        return LucideIcons.pill;
      case ActionCategory.procedure:
        return LucideIcons.wrench;
      case ActionCategory.bedsideIntervention:
        return LucideIcons.stethoscope;
      case ActionCategory.consultation:
        return LucideIcons.userPlus;
      case ActionCategory.surgery:
        return LucideIcons.scissors;
      case ActionCategory.monitoring:
        return LucideIcons.activity;
      case ActionCategory.nursingInstruction:
        return LucideIcons.bandage;
      case ActionCategory.followUp:
        return LucideIcons.calendarClock;
      case ActionCategory.referral:
        return LucideIcons.ambulance;
      case ActionCategory.disposition:
        return LucideIcons.logOut;
    }
  }

  Color get color {
    switch (this) {
      case ActionCategory.laboratory:
        return const Color(0xFF0284C7); // Sky Blue
      case ActionCategory.radiology:
        return const Color(0xFF7C3AED); // Purple
      case ActionCategory.medication:
        return const Color(0xFF059669); // Emerald
      case ActionCategory.procedure:
        return const Color(0xFFD97706); // Amber
      case ActionCategory.bedsideIntervention:
        return const Color(0xFF0891B2); // Cyan
      case ActionCategory.consultation:
        return const Color(0xFF8D5CF6); // Violet
      case ActionCategory.surgery:
        return const Color(0xFFDC2626); // Red
      case ActionCategory.monitoring:
        return const Color(0xFF2563EB); // Royal Blue
      case ActionCategory.nursingInstruction:
        return const Color(0xFFE11D48); // Rose
      case ActionCategory.followUp:
        return const Color(0xFF10B981); // Teal
      case ActionCategory.referral:
        return const Color(0xFFD97706); // Amber / Gold
      case ActionCategory.disposition:
        return const Color(0xFF475569); // Slate
    }
  }

  static ActionCategory fromString(String? val) {
    if (val == null || val.isEmpty) return ActionCategory.laboratory;
    final lower = val.toLowerCase();
    for (final c in ActionCategory.values) {
      if (c.name.toLowerCase() == lower ||
          c.collectionName.toLowerCase() == lower ||
          c.displayName.toLowerCase() == lower) {
        return c;
      }
    }
    return ActionCategory.laboratory;
  }
}

enum ActionPriority {
  routine,
  urgent,
  stat,
  emergency;

  String get displayName {
    switch (this) {
      case ActionPriority.routine:
        return 'Routine';
      case ActionPriority.urgent:
        return 'Urgent';
      case ActionPriority.stat:
        return 'STAT';
      case ActionPriority.emergency:
        return 'Emergency';
    }
  }

  Color get color {
    switch (this) {
      case ActionPriority.routine:
        return const Color(0xFF64748B);
      case ActionPriority.urgent:
        return const Color(0xFFF59E0B);
      case ActionPriority.stat:
        return const Color(0xFFEF4444);
      case ActionPriority.emergency:
        return const Color(0xFFB91C1C);
    }
  }

  static ActionPriority fromString(String? val) {
    if (val == null || val.isEmpty) return ActionPriority.routine;
    final lower = val.toLowerCase();
    for (final p in ActionPriority.values) {
      if (p.name.toLowerCase() == lower) return p;
    }
    return ActionPriority.routine;
  }

  int get level {
    switch (this) {
      case ActionPriority.routine:
        return 1;
      case ActionPriority.urgent:
        return 2;
      case ActionPriority.stat:
        return 3;
      case ActionPriority.emergency:
        return 4;
    }
  }

  static ActionPriority fromLevel(int level) {
    switch (level) {
      case 1:
        return ActionPriority.routine;
      case 2:
        return ActionPriority.urgent;
      case 3:
        return ActionPriority.stat;
      case 4:
        return ActionPriority.emergency;
      default:
        return ActionPriority.routine;
    }
  }
}

abstract class ClinicalAction {
  final String id;
  final String patientId;
  final String encounterId;
  final String planId;
  final String? diagnosisId;
  final String requestedBy;
  final String? requestedById;
  final DateTime createdAt;
  final DateTime updatedAt;
  final ActionPriority priority;
  final String status;
  final ActionCategory actionCategory;
  final String title;
  final String? description;

  ClinicalAction({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.planId,
    this.diagnosisId,
    String? requestedBy,
    this.requestedById,
    required this.createdAt,
    required this.updatedAt,
    this.priority = ActionPriority.routine,
    required this.status,
    required this.actionCategory,
    required this.title,
    this.description,
  }) : requestedBy = (requestedBy != null && requestedBy.isNotEmpty)
            ? requestedBy
            : (requestedById != null && requestedById.isNotEmpty
                ? requestedById
                : 'Clinician');

  Map<String, dynamic> toMap();

  /// Who in nursing first saw the order (20261011100000), attached by
  /// [parseClinicalActionFromMap] as every order is read. Read, never
  /// written back: toMap leaves it out, and only acknowledge_orders - or a
  /// nurse acting on the order - records it.
  OrderAcknowledgement? get acknowledgement => _acknowledgement;
  OrderAcknowledgement? _acknowledgement;

  /// Written to start later (20261014100000): held until released, and
  /// what it waits for - "On arrival from theatre".
  bool get isHeld => status.toLowerCase() == 'held';
  String? get holdUntil => _holdUntil;
  String? _holdUntil;

  /// The status a held order starts in once released.
  String? get releaseStatus => _releaseStatus;
  String? _releaseStatus;

  /// What every order carries in its details beside its own fields - its
  /// hold - which no category's toMap writes. Saved with them
  /// (SupabaseDatabaseService._actionToRow).
  /// What releases a held order on its own: 'arrival' for one written at
  /// sign-off for the next visit, released as that visit is checked in
  /// (20261127100000). Null for one released by hand.
  String? get releaseOn => _releaseOn;
  String? _releaseOn;

  Map<String, dynamic> get carriedDetails => {
        'releaseStatus': ?_releaseStatus,
        'holdUntil': ?_holdUntil,
        'releaseOn': ?_releaseOn,
      };

  /// When a held order was released, from which it is in force.
  DateTime? get releasedAt => _releasedAt;
  DateTime? _releasedAt;

  /// For a standing order open when due times began to be kept
  /// (20261015100000): when its timing starts - its first round falls due
  /// one interval later, not "overdue" since it was written.
  DateTime? get dueFrom => _dueFrom;
  DateTime? _dueFrom;

  /// How the order came, when a doctor gave it by voice or telephone and
  /// nursing entered it (20261016100000); null for one the doctor wrote.
  VerbalOrder? get verbal => _verbal;
  VerbalOrder? _verbal;

  /// The clinic protocol it was placed under, when nursing placed it
  /// without a doctor (place_protocol_order, 20261123100000); null
  /// otherwise. Read, never written back.
  ProtocolOrder? get protocol => _protocol;
  ProtocolOrder? _protocol;

  /// Why it was stopped, when it was discontinued with a reason
  /// (discontinue_order, 20261012100000) - "Replaced by: Clear fluids" when
  /// a care order took its place (20261017100000). Read, never written back.
  String? get discontinueReason => _discontinueReason;
  String? _discontinueReason;

  /// Why it was withdrawn, when a lab, imaging study, procedure or consult
  /// was cancelled before it was done (cancel_order, 20261214200000). Read,
  /// never written back.
  String? get cancelReason => _cancelReason;
  String? _cancelReason;

  /// Closed without being done: cancelled, or discontinued where this kind
  /// of order does not count that as done - a lab or an imaging study
  /// stopped before its result. A stopped medication has run, and is not.
  /// A department's worklist leaves these out.
  bool get isWithdrawn {
    final s = status.toLowerCase();
    return s == 'cancelled' || (s == 'discontinued' && !isCompleted);
  }

  bool get isCompleted => [
    'completed',
    'reviewed',
    'discontinued',
    'executed',
    'seen',
    'performed',
    'reported',
  ].contains(status.toLowerCase());
}

/// An order a doctor gave by voice or telephone, read back and entered by
/// nursing, and the doctor's cosign of it once given.
class VerbalOrder {
  /// verbal or telephone.
  final String mode;
  final String? enteredBy;
  final String? enteredById;
  final DateTime? cosignedAt;
  final String? cosignedBy;

  const VerbalOrder({
    required this.mode,
    this.enteredBy,
    this.enteredById,
    this.cosignedAt,
    this.cosignedBy,
  });

  bool get isCosigned => cosignedAt != null;

  static VerbalOrder? fromMap(Map<String, dynamic> map) {
    final mode = map['orderMode']?.toString();
    if (mode == null || mode.isEmpty) return null;
    return VerbalOrder(
      mode: mode,
      enteredBy: map['enteredBy']?.toString(),
      enteredById: map['enteredById']?.toString(),
      cosignedAt: AppDateTimeUtils.parseToLocal(map['cosignedAt']),
      cosignedBy: map['cosignedBy']?.toString(),
    );
  }
}

/// A test nursing placed under the clinic's protocol, before the doctor saw
/// the patient: no cosign is asked for it.
class ProtocolOrder {
  final String? quickOrderId;
  final String? label;
  final String? placedBy;
  final String? placedById;
  final DateTime? placedAt;

  const ProtocolOrder({
    this.quickOrderId,
    this.label,
    this.placedBy,
    this.placedById,
    this.placedAt,
  });

  static ProtocolOrder? fromMap(Map<String, dynamic> map) {
    final raw = map['protocol'];
    if (raw is! Map) return null;
    return ProtocolOrder(
      quickOrderId: raw['quickOrderId']?.toString(),
      label: raw['label']?.toString(),
      placedBy: raw['placedBy']?.toString(),
      placedById: raw['placedById']?.toString(),
      placedAt: AppDateTimeUtils.parseToLocal(raw['placedAt']),
    );
  }
}

/// Nursing's acknowledgement of an order: that someone who carries out
/// nursing care has seen it.
class OrderAcknowledgement {
  final DateTime acknowledgedAt;
  final String? acknowledgedById;
  final String? acknowledgedBy;

  const OrderAcknowledgement({
    required this.acknowledgedAt,
    this.acknowledgedById,
    this.acknowledgedBy,
  });

  /// Written before orders were acknowledged. Nobody was asked to.
  bool get backfilled => acknowledgedById == null;

  /// The acknowledgement in an order's map, or null when it has none.
  static OrderAcknowledgement? fromMap(Map<String, dynamic> map) {
    final at = AppDateTimeUtils.parseToLocal(map['acknowledgedAt']);
    if (at == null) return null;
    return OrderAcknowledgement(
      acknowledgedAt: at,
      acknowledgedById: map['acknowledgedById']?.toString(),
      acknowledgedBy: map['acknowledgedBy']?.toString(),
    );
  }
}

/// A clinician's sign-off of a laboratory or imaging result, as review_result
/// writes it into the order's details (20261004100000).
///
/// Read, never written back: [LabActionOrder.toMap] and
/// [RadiologyActionOrder.toMap] leave it out, so saving a new result drops
/// the old review - which is what asks for a new one - and only the server
/// function records who reviewed what.
class ResultReview {
  final DateTime reviewedAt;
  final String? reviewedById;
  final String? reviewedBy;

  /// The result it was for: that result's completedAt when it was reviewed.
  final DateTime? reviewedFor;

  /// Entered before results were signed off. Nobody reviewed it and nobody
  /// was asked to.
  final bool backfilled;

  /// What the reviewer did about a critical value, which review_result asks
  /// for before it signs one off (20261009100000). Null for any other result.
  final String? criticalResponse;

  const ResultReview({
    required this.reviewedAt,
    this.reviewedById,
    this.reviewedBy,
    this.reviewedFor,
    this.backfilled = false,
    this.criticalResponse,
  });

  /// The review in an order's map, or null when it has none.
  static ResultReview? fromMap(Map<String, dynamic> map) {
    final at = AppDateTimeUtils.parseToLocal(map['resultReviewedAt']);
    if (at == null) return null;
    return ResultReview(
      reviewedAt: at,
      reviewedById: map['resultReviewedById']?.toString(),
      reviewedBy: map['resultReviewedBy']?.toString(),
      reviewedFor: AppDateTimeUtils.parseToLocal(map['resultReviewedFor']),
      backfilled: map['resultReviewBackfilled'] == true,
      criticalResponse: map['resultReviewCriticalResponse']?.toString(),
    );
  }

  /// The review as an order's map holds it, for the mock database to keep
  /// it across a save. The app never writes it: review_result does, and
  /// guard_result_review keeps it.
  Map<String, dynamic> toMap() => {
        'resultReviewedAt': AppDateTimeUtils.toUtcIso(reviewedAt),
        'resultReviewedById': ?reviewedById,
        'resultReviewedBy': ?reviewedBy,
        if (reviewedFor != null) 'resultReviewedFor': AppDateTimeUtils.toUtcIso(reviewedFor),
        if (backfilled) 'resultReviewBackfilled': true,
        'resultReviewCriticalResponse': ?criticalResponse,
      };
}

// 1. Lab Request Action
/// The laboratory's unpublished work on an order: what was in the result
/// form when the technician saved it as a draft.
///
/// Nothing here is a result. It is not on the chart, not in lab_results,
/// flags nothing and raises no critical alert, and it neither advances nor
/// completes the order. It is kept so the bench can stop and come back, and
/// the next real save publishes it and clears it.
class LabResultDraft {
  /// Every field of the form, keyed as the form keys them: a test's own
  /// value by the test, a panel's parameter by "<test>_<code>". A field left
  /// empty is kept empty, so an emptied value is not refilled from what was
  /// published before.
  final Map<String, String> values;
  final String? generalResults;
  final String? technicianNotes;
  final List<String> attachments;

  /// The tests marked preliminary in the form, not yet saved as such.
  final List<String> preliminaryTests;
  final DateTime savedAt;
  final String? savedBy;

  const LabResultDraft({
    required this.values,
    required this.savedAt,
    this.generalResults,
    this.technicianNotes,
    this.attachments = const [],
    this.preliminaryTests = const [],
    this.savedBy,
  });

  Map<String, dynamic> toMap() => {
        'values': values,
        'generalResults': generalResults,
        'technicianNotes': technicianNotes,
        'attachments': attachments,
        'preliminaryTests': preliminaryTests,
        'savedAt': AppDateTimeUtils.toUtcIso(savedAt),
        'savedBy': savedBy,
      };

  static LabResultDraft? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final values = raw['values'];
    return LabResultDraft(
      values: values is Map
          ? {for (final e in values.entries) e.key.toString(): '${e.value ?? ''}'}
          : const {},
      generalResults: raw['generalResults']?.toString(),
      technicianNotes: raw['technicianNotes']?.toString(),
      attachments: [for (final a in (raw['attachments'] as List?) ?? const []) a.toString()],
      preliminaryTests: [
        for (final t in (raw['preliminaryTests'] as List?) ?? const []) t.toString(),
      ],
      savedAt: AppDateTimeUtils.parseToLocal(raw['savedAt']) ?? DateTime.now(),
      savedBy: raw['savedBy']?.toString(),
    );
  }
}

class LabActionOrder extends ClinicalAction {
  final List<String> tests;
  final String? specimenSource;
  final String? clinicalNotes;
  final Map<String, String> testResults;
  final String? technicianNotes;
  final DateTime? completedAt;
  final String? result;
  final List<String> attachments;

  /// Where the specimen got to, and when. A lab that draws its own samples
  /// never sets [sentAt]; the step is optional, not out of order.
  final DateTime? collectedAt;
  final DateTime? sentAt;
  final DateTime? receivedAt;

  /// Specimen rejection details (e.g. hemolyzed, clotted, QNS, mislabeled).
  final String? rejectionReason;

  /// Every earlier rejection of this order's specimen, as
  /// advance_lab_specimen filed it on the redraw. Kept whole: a client save
  /// rewrites the order's details from this model, so anything it does not
  /// carry is lost.
  final List<Map<String, dynamic>> rejectionHistory;

  /// Ordered tests whose values are preliminary - entered, but liable to
  /// change, such as a culture read before identification. The order is not
  /// complete while any test is preliminary.
  final List<String> preliminaryTests;

  /// Ordered panels begun but not finished: some parameters entered, a
  /// required one still missing. The text summary of such a test is not
  /// empty, but it is not a result either - the order stays open, and the
  /// test is not counted as resulted, until every required parameter is in.
  final List<String> incompleteTests;

  /// The result form as the bench last saved it as a draft; null when there
  /// is none. See [LabResultDraft].
  final LabResultDraft? draft;

  /// When the bench started running this specimen (start_lab_run), and who.
  /// Optional: a laboratory that never taps it simply never shows it.
  final DateTime? processingStartedAt;
  final String? processingStartedBy;
  final String? rejectionNotes;
  final DateTime? rejectedAt;
  final String? rejectedBy;

  /// Critical value call-back documentation.
  final String? criticalCallbackTo;
  final DateTime? criticalCallbackAt;
  final String? criticalCallbackBy;
  final bool? criticalCallbackReadBack;
  final String? criticalCallbackNotes;

  /// A clinician's sign-off of the result, once there is one.
  final ResultReview? resultReview;

  /// A critical or corrected value is on the chart and not yet confirmed by
  /// a second person in the laboratory (check_lab_results, 20261221200001).
  final bool secondCheckDue;

  /// Whether the order's latest values hold a critical one, as the server
  /// judged them (record_lab_results, 20261221200005).
  final bool criticalResult;

  /// The specimen's number - "L261008-0042" - given when it was drawn, or
  /// received if the laboratory drew it (advance_lab_specimen,
  /// 20261221200008). On the tube, the bench sheet, the card and the form.
  final String? accessionNumber;

  /// A critical value the laboratory has not yet phoned through.
  bool get criticalCallbackPending => criticalResult && criticalCallbackAt == null;

  /// Who the order is for - name, sex, date of birth, casualty label - as
  /// the worklist reads it with the order (lab_live_orders,
  /// 20261221200006), so a patient outside the app's own lists is still
  /// named. Read only; never saved with the order.
  final Map<String, dynamic>? patientIdentity;

  /// The last correction of a released value: why, when and by whom. Each
  /// correction, with the values before and after it, is on [corrections],
  /// kept whole as [rejectionHistory] is.
  final String? correctionReason;
  final DateTime? correctedAt;
  final String? correctedBy;
  final List<Map<String, dynamic>> corrections;

  /// Whether this order records results performed at an outside facility.
  final bool isExternal;

  /// The outside facility where the test was conducted.
  final String? externalFacility;

  /// Historical specimen draw / collection timestamp at the outside facility.
  final DateTime? externalCollectedAt;

  /// When to draw it - "06:00 bloods" ordered on the evening round. Null is
  /// now. Until then it is scheduled (LabDrawDue): not the ward's to draw yet,
  /// nor the laboratory's to expect.
  final DateTime? drawAt;

  /// The repeating series it belongs to - "FBC daily at 06:00 × 3" - each
  /// draw its own order, specimen and result. All null for a one-off.
  final String? seriesId;

  /// Which draw of the series this is, from 1, of [seriesCount].
  final int? seriesIndex;
  final int? seriesCount;

  /// The hours between the series' draws: 24 for daily, 6 for q6h.
  final int? seriesEveryHours;

  bool get isInSeries => seriesId != null && seriesId!.isNotEmpty;

  LabActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'requested',
    required this.tests,
    this.specimenSource,
    this.clinicalNotes,
    this.testResults = const {},
    this.technicianNotes,
    this.completedAt,
    this.result,
    this.attachments = const [],
    this.collectedAt,
    this.sentAt,
    this.receivedAt,
    this.rejectionReason,
    this.rejectionNotes,
    this.rejectedAt,
    this.rejectedBy,
    this.rejectionHistory = const [],
    this.preliminaryTests = const [],
    this.incompleteTests = const [],
    this.draft,
    this.processingStartedAt,
    this.processingStartedBy,
    this.criticalCallbackTo,
    this.criticalCallbackAt,
    this.criticalCallbackBy,
    this.criticalCallbackReadBack,
    this.criticalCallbackNotes,
    this.resultReview,
    this.secondCheckDue = false,
    this.criticalResult = false,
    this.accessionNumber,
    this.patientIdentity,
    this.correctionReason,
    this.correctedAt,
    this.correctedBy,
    this.corrections = const [],
    this.isExternal = false,
    this.externalFacility,
    this.externalCollectedAt,
    this.drawAt,
    this.seriesId,
    this.seriesIndex,
    this.seriesCount,
    this.seriesEveryHours,
    String? title,
  }) : super(
         actionCategory: ActionCategory.laboratory,
         title: (title != null && title.isNotEmpty)
             ? title
             : (tests.isEmpty ? 'Laboratory Test' : tests.join(', ')),
         description: clinicalNotes ?? specimenSource,
       );

  @override
  bool get isCompleted =>
      ['completed', 'reported'].contains(status.toLowerCase()) ||
      completedAt != null;

  /// Refused by the laboratory and waiting to be drawn again. A redraw
  /// (advance_lab_specimen to collected) moves the order on and files the
  /// rejection under [previousRejections].
  bool get isRejected => status.toLowerCase() == 'rejected';

  /// How many specimens for this order were refused before the current one.
  int get previousRejections => rejectionHistory.length;

  /// The ordered tests that have a value, preliminary or final. A panel
  /// with required parameters still missing has some values, but not one.
  List<String> get resultedTests => [
        for (final t in tests)
          if (_hasAnyValue(t) && !incompleteTests.contains(t)) t,
      ];

  bool _hasAnyValue(String test) => (testResults[test] ?? '').trim().isNotEmpty;

  /// Whether every ordered test has a final value: what closes the order.
  /// "N/A" counts - it is the bench's word for a test it will not run.
  bool get readyToComplete =>
      tests.isNotEmpty &&
      resultedTests.length == tests.length &&
      !tests.any(preliminaryTests.contains);

  /// Something entered, and the order still open: a test resulted, or a
  /// panel begun.
  bool get isPartiallyResulted => !isCompleted && tests.any(_hasAnyValue);

  /// "1 of 3 tests resulted", and how many panels are begun but unfinished:
  /// what an open order says of itself while its results come in.
  String get resultsProgress {
    final begun = tests.where((t) => incompleteTests.contains(t) && _hasAnyValue(t)).length;
    return '${resultedTests.length} of ${tests.length} tests resulted'
        '${begun == 0 ? '' : ', $begun in progress'}';
  }

  /// Open, with at least one value the bench has called preliminary.
  bool get hasPreliminaryResults =>
      !isCompleted && preliminaryTests.any((t) => (testResults[t] ?? '').trim().isNotEmpty);

  /// The run stamp, when it belongs to the specimen on the bench now. A run
  /// started before the specimen was last received was for a specimen since
  /// rejected and redrawn, and no longer counts.
  DateTime? get currentRunStartedAt {
    final started = processingStartedAt;
    if (started == null) return null;
    if (receivedAt != null && started.isBefore(receivedAt!)) return null;
    return started;
  }

  /// On the analyser now.
  bool get isRunning => currentRunStartedAt != null && !isCompleted && !isRejected;

  /// Time on the bench before the run started, and time from the run to the
  /// result: the two halves of a turnaround the bench can act on.
  Duration? get queueWait {
    final start = currentRunStartedAt;
    return start == null || receivedAt == null ? null : start.difference(receivedAt!);
  }

  Duration? get runTime {
    final start = currentRunStartedAt;
    return start == null || completedAt == null ? null : completedAt!.difference(start);
  }

  DateTime get timestamp => createdAt;

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'tests': tests,
      'specimenSource': specimenSource,
      'clinicalNotes': clinicalNotes,
      'testResults': testResults,
      'technicianNotes': technicianNotes,
      'completedAt': AppDateTimeUtils.toUtcIso(completedAt),
      'result': result,
      'attachments': attachments,
      'collectedAt': AppDateTimeUtils.toUtcIso(collectedAt),
      'sentAt': AppDateTimeUtils.toUtcIso(sentAt),
      'receivedAt': AppDateTimeUtils.toUtcIso(receivedAt),
      'rejectionReason': rejectionReason,
      'rejectionNotes': rejectionNotes,
      'rejectedAt': AppDateTimeUtils.toUtcIso(rejectedAt),
      'rejectedBy': rejectedBy,
      if (rejectionHistory.isNotEmpty) 'rejectionHistory': rejectionHistory,
      if (preliminaryTests.isNotEmpty) 'preliminaryTests': preliminaryTests,
      if (incompleteTests.isNotEmpty) 'incompleteTests': incompleteTests,
      if (draft != null) 'resultDraft': draft!.toMap(),
      'processingStartedAt': AppDateTimeUtils.toUtcIso(processingStartedAt),
      'processingStartedBy': processingStartedBy,
      'criticalCallbackTo': criticalCallbackTo,
      'criticalCallbackAt': AppDateTimeUtils.toUtcIso(criticalCallbackAt),
      'criticalCallbackBy': criticalCallbackBy,
      'criticalCallbackReadBack': criticalCallbackReadBack,
      'criticalCallbackNotes': criticalCallbackNotes,
      if (secondCheckDue) 'secondCheckDue': true,
      if (criticalResult) 'criticalResult': true,
      'accessionNumber': ?accessionNumber,
      if (correctionReason != null) 'correctionReason': correctionReason,
      if (correctedAt != null) 'correctedAt': AppDateTimeUtils.toUtcIso(correctedAt),
      if (correctedBy != null) 'correctedBy': correctedBy,
      if (corrections.isNotEmpty) 'corrections': corrections,
      if (isExternal) 'isExternal': true,
      if (externalFacility != null) 'externalFacility': externalFacility,
      if (externalCollectedAt != null)
        'externalCollectedAt': AppDateTimeUtils.toUtcIso(externalCollectedAt),
      if (drawAt != null) 'drawAt': AppDateTimeUtils.toUtcIso(drawAt),
      if (isInSeries) ...{
        'seriesId': seriesId,
        'seriesIndex': ?seriesIndex,
        'seriesCount': ?seriesCount,
        'seriesEveryHours': ?seriesEveryHours,
      },
    };
  }

  LabActionOrder copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    String? planId,
    String? diagnosisId,
    String? requestedBy,
    String? requestedById,
    DateTime? createdAt,
    DateTime? updatedAt,
    ActionPriority? priority,
    String? status,
    List<String>? tests,
    String? specimenSource,
    String? clinicalNotes,
    Map<String, String>? testResults,
    String? technicianNotes,
    DateTime? completedAt,
    String? result,
    List<String>? attachments,
    DateTime? collectedAt,
    DateTime? sentAt,
    DateTime? receivedAt,
    String? rejectionReason,
    String? rejectionNotes,
    DateTime? rejectedAt,
    String? rejectedBy,
    bool clearRejection = false,
    List<Map<String, dynamic>>? rejectionHistory,
    List<String>? preliminaryTests,
    List<String>? incompleteTests,
    LabResultDraft? draft,
    bool clearDraft = false,
    DateTime? processingStartedAt,
    String? processingStartedBy,
    String? criticalCallbackTo,
    DateTime? criticalCallbackAt,
    String? criticalCallbackBy,
    bool? criticalCallbackReadBack,
    String? criticalCallbackNotes,
    bool? secondCheckDue,
    bool? criticalResult,
    String? accessionNumber,
    bool? isExternal,
    String? externalFacility,
    DateTime? externalCollectedAt,
    DateTime? drawAt,
    String? seriesId,
    int? seriesIndex,
    int? seriesCount,
    int? seriesEveryHours,
  }) {
    return LabActionOrder(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      planId: planId ?? this.planId,
      diagnosisId: diagnosisId ?? this.diagnosisId,
      requestedBy: requestedBy ?? this.requestedBy,
      requestedById: requestedById ?? this.requestedById,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      tests: tests ?? this.tests,
      specimenSource: specimenSource ?? this.specimenSource,
      clinicalNotes: clinicalNotes ?? this.clinicalNotes,
      testResults: testResults ?? this.testResults,
      technicianNotes: technicianNotes ?? this.technicianNotes,
      completedAt: completedAt ?? this.completedAt,
      result: result ?? this.result,
      attachments: attachments ?? this.attachments,
      collectedAt: collectedAt ?? this.collectedAt,
      sentAt: sentAt ?? this.sentAt,
      receivedAt: receivedAt ?? this.receivedAt,
      rejectionReason: clearRejection ? null : (rejectionReason ?? this.rejectionReason),
      rejectionNotes: clearRejection ? null : (rejectionNotes ?? this.rejectionNotes),
      rejectedAt: clearRejection ? null : (rejectedAt ?? this.rejectedAt),
      rejectedBy: clearRejection ? null : (rejectedBy ?? this.rejectedBy),
      rejectionHistory: rejectionHistory ?? this.rejectionHistory,
      preliminaryTests: preliminaryTests ?? this.preliminaryTests,
      incompleteTests: incompleteTests ?? this.incompleteTests,
      draft: clearDraft ? null : (draft ?? this.draft),
      processingStartedAt: processingStartedAt ?? this.processingStartedAt,
      processingStartedBy: processingStartedBy ?? this.processingStartedBy,
      criticalCallbackTo: criticalCallbackTo ?? this.criticalCallbackTo,
      criticalCallbackAt: criticalCallbackAt ?? this.criticalCallbackAt,
      criticalCallbackBy: criticalCallbackBy ?? this.criticalCallbackBy,
      criticalCallbackReadBack:
          criticalCallbackReadBack ?? this.criticalCallbackReadBack,
      criticalCallbackNotes: criticalCallbackNotes ?? this.criticalCallbackNotes,
      resultReview: resultReview,
      secondCheckDue: secondCheckDue ?? this.secondCheckDue,
      criticalResult: criticalResult ?? this.criticalResult,
      accessionNumber: accessionNumber ?? this.accessionNumber,
      patientIdentity: patientIdentity,
      correctionReason: correctionReason,
      correctedAt: correctedAt,
      correctedBy: correctedBy,
      corrections: corrections,
      isExternal: isExternal ?? this.isExternal,
      externalFacility: externalFacility ?? this.externalFacility,
      externalCollectedAt: externalCollectedAt ?? this.externalCollectedAt,
      drawAt: drawAt ?? this.drawAt,
      seriesId: seriesId ?? this.seriesId,
      seriesIndex: seriesIndex ?? this.seriesIndex,
      seriesCount: seriesCount ?? this.seriesCount,
      seriesEveryHours: seriesEveryHours ?? this.seriesEveryHours,
    );
  }

  factory LabActionOrder.fromMap(Map<String, dynamic> map, {String? docId}) {
    final details = map['details'] is Map<String, dynamic>
        ? map['details'] as Map<String, dynamic>
        : (map['details'] is Map ? Map<String, dynamic>.from(map['details'] as Map) : null);

    return LabActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      requestedById: map['requestedById'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'requested',
      tests: List<String>.from(map['tests'] ?? []),
      specimenSource: map['specimenSource'],
      clinicalNotes: map['clinicalNotes'],
      testResults: Map<String, String>.from(map['testResults'] ?? {}),
      technicianNotes: map['technicianNotes'],
      completedAt: AppDateTimeUtils.parseToLocal(map['completedAt']),
      result: map['result'],
      attachments: List<String>.from(map['attachments'] ?? []),
      collectedAt: AppDateTimeUtils.parseToLocal(
        map['collectedAt'] ?? details?['collectedAt'],
      ),
      sentAt: AppDateTimeUtils.parseToLocal(
        map['sentAt'] ?? details?['sentAt'],
      ),
      receivedAt: AppDateTimeUtils.parseToLocal(
        map['receivedAt'] ?? details?['receivedAt'],
      ),
      rejectionReason:
          map['rejectionReason']?.toString() ?? details?['rejectionReason']?.toString(),
      rejectionNotes:
          map['rejectionNotes']?.toString() ?? details?['rejectionNotes']?.toString(),
      rejectedAt: AppDateTimeUtils.parseToLocal(
        map['rejectedAt'] ?? details?['rejectedAt'],
      ),
      rejectedBy:
          map['rejectedBy']?.toString() ?? details?['rejectedBy']?.toString(),
      rejectionHistory: [
        for (final h in ((map['rejectionHistory'] ?? details?['rejectionHistory']) as List?) ?? const [])
          if (h is Map) Map<String, dynamic>.from(h),
      ],
      preliminaryTests: [
        for (final t in ((map['preliminaryTests'] ?? details?['preliminaryTests']) as List?) ?? const [])
          t.toString(),
      ],
      incompleteTests: [
        for (final t in ((map['incompleteTests'] ?? details?['incompleteTests']) as List?) ?? const [])
          t.toString(),
      ],
      draft: LabResultDraft.fromMap(map['resultDraft'] ?? details?['resultDraft']),
      processingStartedAt: AppDateTimeUtils.parseToLocal(
        map['processingStartedAt'] ?? details?['processingStartedAt'],
      ),
      processingStartedBy: map['processingStartedBy']?.toString() ??
          details?['processingStartedBy']?.toString(),
      criticalCallbackTo:
          map['criticalCallbackTo']?.toString() ?? details?['criticalCallbackTo']?.toString(),
      criticalCallbackAt: AppDateTimeUtils.parseToLocal(
        map['criticalCallbackAt'] ?? details?['criticalCallbackAt'],
      ),
      criticalCallbackBy:
          map['criticalCallbackBy']?.toString() ?? details?['criticalCallbackBy']?.toString(),
      criticalCallbackReadBack:
          map['criticalCallbackReadBack'] as bool? ??
          details?['criticalCallbackReadBack'] as bool?,
      criticalCallbackNotes:
          map['criticalCallbackNotes']?.toString() ?? details?['criticalCallbackNotes']?.toString(),
      resultReview: ResultReview.fromMap(map),
      secondCheckDue: (map['secondCheckDue'] ?? details?['secondCheckDue']) == true,
      criticalResult: (map['criticalResult'] ?? details?['criticalResult']) == true,
      accessionNumber: (map['accessionNumber'] ?? details?['accessionNumber'])?.toString(),
      patientIdentity: switch (map['patient'] ?? details?['patient']) {
        final Map p => Map<String, dynamic>.from(p),
        _ => null,
      },
      correctionReason:
          map['correctionReason']?.toString() ?? details?['correctionReason']?.toString(),
      correctedAt: AppDateTimeUtils.parseToLocal(map['correctedAt'] ?? details?['correctedAt']),
      correctedBy: map['correctedBy']?.toString() ?? details?['correctedBy']?.toString(),
      corrections: [
        for (final c in ((map['corrections'] ?? details?['corrections']) as List?) ?? const [])
          if (c is Map) Map<String, dynamic>.from(c),
      ],
      isExternal: map['isExternal'] == true ||
          details?['isExternal'] == true ||
          map['is_external'] == true,
      externalFacility: map['externalFacility']?.toString() ??
          details?['externalFacility']?.toString() ??
          map['external_facility']?.toString(),
      externalCollectedAt: AppDateTimeUtils.parseToLocal(
        map['externalCollectedAt'] ??
            details?['externalCollectedAt'] ??
            map['external_collected_at'],
      ),
      drawAt: AppDateTimeUtils.parseToLocal(map['drawAt'] ?? details?['drawAt']),
      seriesId: (map['seriesId'] ?? details?['seriesId'])?.toString(),
      seriesIndex: _asInt(map['seriesIndex'] ?? details?['seriesIndex']),
      seriesCount: _asInt(map['seriesCount'] ?? details?['seriesCount']),
      seriesEveryHours: _asInt(map['seriesEveryHours'] ?? details?['seriesEveryHours']),
      title: map['title']?.toString(),
    );
  }

  static int? _asInt(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));
}

// 2. Radiology Request Action
class RadiologyActionOrder extends ClinicalAction {
  final String modality; // X-ray, CT, MRI, Ultrasound, Echocardiography
  final String bodySite;
  final String? clinicalIndication;
  final bool contrast;
  final String? reportSummary;
  final String? technicianNotes;

  /// When the study is booked for, set as it is scheduled. Null while it is
  /// only requested, and for studies scheduled before a time was asked.
  final DateTime? scheduledAt;
  final DateTime? completedAt;
  final List<String> tests;
  final List<String> attachments;

  /// A clinician's sign-off of the report, once there is one.
  final ResultReview? resultReview;

  /// What the radiographer or radiologist marked as needing a clinician to
  /// act now - "Left tension pneumothorax" - with the report. Null when the
  /// report holds nothing critical. It raises a critical alert, and the
  /// report is signed off only with what was done about it, as a critical
  /// lab value is (20261107100000). Set and cleared only by imaging staff.
  final String? criticalFinding;

  /// The catalog study ordered (imaging_studies.code), with what the catalog
  /// said of it when it was ordered: who performs it, and whether it is done
  /// here or referred. Null for an order typed in before the catalog
  /// (20261224300000); such an order is read by its modality.
  final String? studyCode;
  final ImagingPerformer performedBy;
  final ImagingAvailability availability;

  /// Whether the study is to be done at the bedside, with the portable
  /// machine. Only a portable study is booked for a time.
  final bool portable;

  /// "Left", "Right" or "Bilateral", for a study done on one side.
  final String? laterality;

  /// The hospital a referred study is to be done at. Free text.
  final String? referralFacility;

  /// An eFAST's findings, window by window, as the examining doctor
  /// recorded them. Null for every other study.
  final EfastFindings? efastFindings;

  /// A referred study: when the patient was referred for it, the
  /// appointment at the receiving hospital when one was made, and when it
  /// was done there, as its outside report says.
  final DateTime? referredAt;
  final DateTime? appointmentAt;
  final DateTime? outsidePerformedAt;

  /// Whether a referred study's patient has been sent, its report not yet
  /// entered.
  bool get isReferredOut => status.toLowerCase() == 'referred';

  /// Whether a bedside study is booked for a time.
  bool get isBooked => status.toLowerCase() == 'scheduled' && scheduledAt != null;

  bool get isReferral => availability == ImagingAvailability.referral;
  bool get isDoctorPerformed => performedBy == ImagingPerformer.clinician;

  /// Whether the study is the radiology department's: a radiographer's,
  /// done here. A doctor's ultrasound and a referral are not on its worklist.
  bool get isRadiographerWork => !isReferral && !isDoctorPerformed;

  RadiologyActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'requested',
    required this.modality,
    required this.bodySite,
    this.clinicalIndication,
    this.contrast = false,
    this.reportSummary,
    this.technicianNotes,
    this.scheduledAt,
    this.completedAt,
    List<String>? tests,
    this.attachments = const [],
    this.resultReview,
    String? criticalFinding,
    this.studyCode,
    ImagingPerformer? performedBy,
    this.availability = ImagingAvailability.inHouse,
    this.portable = false,
    this.laterality,
    this.referralFacility,
    this.efastFindings,
    this.referredAt,
    this.appointmentAt,
    this.outsidePerformedAt,
  })  : criticalFinding =
            criticalFinding?.trim().isEmpty ?? true ? null : criticalFinding!.trim(),
        performedBy = performedBy ?? _performerByModality('$modality $bodySite'),
        tests = tests ?? [if (modality.isNotEmpty && bodySite.isNotEmpty) '$modality $bodySite' else modality],
        super(
          actionCategory: ActionCategory.radiology,
          title: studyCode != null && tests != null && tests.isNotEmpty
              ? studyTitle(tests.first, laterality: laterality, portable: portable, contrast: contrast)
              : '$modality $bodySite${contrast ? ' (with contrast)' : ''}',
          description: clinicalIndication,
        );

  /// An order of [study] from the catalog. The study's region, with the
  /// side, is its body site; its name is its one test and its title.
  factory RadiologyActionOrder.fromStudy(
    ImagingStudy study, {
    String id = '',
    required String patientId,
    required String encounterId,
    String planId = '',
    String? requestedBy,
    String? requestedById,
    required DateTime createdAt,
    ActionPriority priority = ActionPriority.routine,
    String? clinicalIndication,
    bool contrast = false,
    bool portable = false,
    String? laterality,
    String? referralFacility,
  }) {
    final side = (laterality ?? '').trim().isEmpty ? null : laterality!.trim();
    final facility = (referralFacility ?? study.referralFacility ?? '').trim();
    return RadiologyActionOrder(
      id: id,
      patientId: patientId,
      encounterId: encounterId,
      planId: planId,
      requestedBy: requestedBy,
      requestedById: requestedById,
      createdAt: createdAt,
      updatedAt: createdAt,
      priority: priority,
      modality: study.modality.label,
      bodySite: [?study.bodyRegion, ?side].join(', '),
      clinicalIndication: (clinicalIndication ?? '').trim().isEmpty ? null : clinicalIndication!.trim(),
      contrast: study.contrastAvailable && contrast,
      tests: [study.name],
      studyCode: study.code,
      performedBy: study.performedBy,
      availability: study.availability,
      portable: study.portableCapable && portable,
      laterality: side,
      referralFacility: study.isReferral && facility.isNotEmpty ? facility : null,
    );
  }

  /// "Knee X-ray, left (bedside)": a catalog study's name with how it was
  /// asked for.
  static String studyTitle(String name, {String? laterality, bool portable = false, bool contrast = false}) {
    final side = laterality == null ? '' : ', ${laterality.toLowerCase()}';
    final how = [if (portable) 'bedside', if (contrast) 'with contrast'];
    return '$name$side${how.isEmpty ? '' : ' (${how.join(', ')})'}';
  }

  /// Who performs an order written before the catalog, by its modality and
  /// site ("Emergency Imaging eFAST Ultrasound Bedside"): ultrasound and echo
  /// are a doctor's here, everything else the radiographer's.
  static ImagingPerformer _performerByModality(String text) =>
      switch (ImagingModality.fromLabel(text)) {
        ImagingModality.ultrasound || ImagingModality.echo => ImagingPerformer.clinician,
        _ => ImagingPerformer.radiographer,
      };

  RadiologyActionOrder copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    String? planId,
    String? diagnosisId,
    String? requestedBy,
    String? requestedById,
    DateTime? createdAt,
    DateTime? updatedAt,
    ActionPriority? priority,
    String? status,
    String? modality,
    String? bodySite,
    String? clinicalIndication,
    bool? contrast,
    String? reportSummary,
    String? technicianNotes,
    DateTime? scheduledAt,
    DateTime? completedAt,
    List<String>? tests,
    List<String>? attachments,
    String? criticalFinding,
    bool? portable,
    EfastFindings? efastFindings,
    String? referralFacility,
    DateTime? referredAt,
    DateTime? appointmentAt,
    DateTime? outsidePerformedAt,
  }) {
    return RadiologyActionOrder(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      planId: planId ?? this.planId,
      diagnosisId: diagnosisId ?? this.diagnosisId,
      requestedBy: requestedBy ?? this.requestedBy,
      requestedById: requestedById ?? this.requestedById,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      modality: modality ?? this.modality,
      bodySite: bodySite ?? this.bodySite,
      clinicalIndication: clinicalIndication ?? this.clinicalIndication,
      contrast: contrast ?? this.contrast,
      reportSummary: reportSummary ?? this.reportSummary,
      technicianNotes: technicianNotes ?? this.technicianNotes,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      completedAt: completedAt ?? this.completedAt,
      tests: tests ?? this.tests,
      attachments: attachments ?? this.attachments,
      criticalFinding: criticalFinding ?? this.criticalFinding,
      studyCode: studyCode,
      performedBy: performedBy,
      availability: availability,
      portable: portable ?? this.portable,
      laterality: laterality,
      referralFacility: referralFacility ?? this.referralFacility,
      efastFindings: efastFindings ?? this.efastFindings,
      referredAt: referredAt ?? this.referredAt,
      appointmentAt: appointmentAt ?? this.appointmentAt,
      outsidePerformedAt: outsidePerformedAt ?? this.outsidePerformedAt,
    );
  }

  String? get result => reportSummary;

  @override
  bool get isCompleted =>
      ['completed', 'reported'].contains(status.toLowerCase()) ||
      completedAt != null;

  DateTime get timestamp => createdAt;

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'modality': modality,
      'bodySite': bodySite,
      'clinicalIndication': clinicalIndication,
      'contrast': contrast,
      'reportSummary': reportSummary,
      'technicianNotes': technicianNotes,
      'scheduledAt': AppDateTimeUtils.toUtcIso(scheduledAt),
      'completedAt': AppDateTimeUtils.toUtcIso(completedAt),
      'tests': tests,
      'attachments': attachments,
      'criticalFinding': criticalFinding,
      'studyCode': ?studyCode,
      'performedBy': performedBy.dbValue,
      'availability': availability.dbValue,
      'portable': portable,
      'laterality': ?laterality,
      'referralFacility': ?referralFacility,
      'efastFindings': ?efastFindings?.toMap(),
      'referredAt': ?AppDateTimeUtils.toUtcIso(referredAt),
      'appointmentAt': ?AppDateTimeUtils.toUtcIso(appointmentAt),
      'outsidePerformedAt': ?AppDateTimeUtils.toUtcIso(outsidePerformedAt),
    };
  }

  factory RadiologyActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return RadiologyActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      requestedById: map['requestedById'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'requested',
      modality: map['modality'] ?? 'X-ray',
      bodySite: map['bodySite'] ?? 'Chest',
      clinicalIndication: map['clinicalIndication'],
      contrast: map['contrast'] ?? false,
      reportSummary: map['reportSummary'] ?? map['result'],
      technicianNotes: map['technicianNotes'],
      scheduledAt: AppDateTimeUtils.parseToLocal(map['scheduledAt']),
      completedAt: AppDateTimeUtils.parseToLocal(map['completedAt']),
      tests: map['tests'] != null ? List<String>.from(map['tests']) : null,
      attachments: List<String>.from(map['attachments'] ?? []),
      resultReview: ResultReview.fromMap(map),
      criticalFinding: map['criticalFinding']?.toString(),
      studyCode: map['studyCode'] as String?,
      performedBy: map['performedBy'] == null
          ? null
          : ImagingPerformer.fromDb(map['performedBy'] as String?),
      availability: ImagingAvailability.fromDb(map['availability'] as String?),
      // Before the catalog, a bedside study said so only in its name
      // ("Portable Chest X-Ray STAT").
      portable: map['portable'] == true ||
          (map['studyCode'] == null &&
              RegExp('portable|bedside', caseSensitive: false)
                  .hasMatch('${map['modality'] ?? ''} ${map['bodySite'] ?? ''}')),
      laterality: map['laterality'] as String?,
      referralFacility: map['referralFacility'] as String?,
      efastFindings: EfastFindings.fromMap(map['efastFindings']),
      referredAt: AppDateTimeUtils.parseToLocal(map['referredAt']),
      appointmentAt: AppDateTimeUtils.parseToLocal(map['appointmentAt']),
      outsidePerformedAt: AppDateTimeUtils.parseToLocal(map['outsidePerformedAt']),
    );
  }
}

// 3. Medication Order Action
class MedicationActionOrder extends ClinicalAction {
  final String
  orderType; // start, stop, hold, resume, increaseDose, reduceDose, changeFrequency, changeRoute
  final String medication;
  final String dose;
  final String route;
  final String frequency;
  final String? duration;
  final String? indication;

  /// How it is given - "slow push over 2 minutes" - where [indication] is
  /// why. The presets used to write the one into the other.
  final String? instructions;

  // Origin & lifecycle trail metadata
  final String? actionLogId;
  final String? originPlanId;
  final String? originPlanTitle;
  final DateTime? originStartedAt;
  final String? originStartedBy;
  final String? originStartedById;
  final String? actionReason;
  final Map<String, Map<String, String>>? actionChanges;

  // What kind of therapy a new order is, carried into [toMedicationOrder].
  final TherapyCategory therapyCategory;
  final FluidProfile? fluidProfile;

  // Embedded MedicationOrder reference or fields
  final MedicationOrder? _underlyingOrder;
  MedicationOrder? get underlyingOrder => _underlyingOrder;

  /// The change create_clinical_plan makes for [orderType]: start, adjust,
  /// hold, resume or stop. Null for a label it has no change for.
  ///
  /// A new drug staged from the prescribing form is labelled 'add', as the
  /// action trail shows it; saving it is a start. The dose, frequency and
  /// route labels are all an adjust.
  static String? planKindOf(String orderType) {
    switch (orderType.trim().toLowerCase()) {
      case 'add':
      case 'start':
      case 'new':
        return 'start';
      case 'adjust':
      case 'increasedose':
      case 'reducedose':
      case 'changefrequency':
      case 'changeroute':
        return 'adjust';
      case 'hold':
      case 'resume':
      case 'stop':
        return orderType.trim().toLowerCase();
      default:
        return null;
    }
  }

  String? get planKind => planKindOf(orderType);

  /// This change with the prescriber's reason for going ahead despite the
  /// allergy record, carried on the order it writes.
  MedicationActionOrder withAllergyOverride(String reason) => MedicationActionOrder(
        id: id,
        patientId: patientId,
        encounterId: encounterId,
        planId: planId,
        diagnosisId: diagnosisId,
        requestedBy: requestedBy,
        requestedById: requestedById,
        createdAt: createdAt,
        updatedAt: updatedAt,
        priority: priority,
        status: status,
        orderType: orderType,
        medication: medication,
        dose: dose,
        route: route,
        frequency: frequency,
        duration: duration,
        indication: indication,
        instructions: instructions,
        actionLogId: actionLogId,
        originPlanId: originPlanId,
        originPlanTitle: originPlanTitle,
        originStartedAt: originStartedAt,
        originStartedBy: originStartedBy,
        originStartedById: originStartedById,
        actionReason: actionReason,
        actionChanges: actionChanges,
        therapyCategory: therapyCategory,
        fluidProfile: fluidProfile,
        underlyingOrder: toMedicationOrder().copyWith(allergyOverrideReason: reason),
      );

  /// This change with [note] added to its instructions, on the order it
  /// writes too: what the nurse giving it and the pharmacy should know, such
  /// as why it was ordered with the allergies not yet asked.
  MedicationActionOrder withInstructionNote(String note) {
    final order = toMedicationOrder();
    final text = [order.instructions ?? instructions, note]
        .whereType<String>()
        .where((t) => t.trim().isNotEmpty)
        .join('\n');
    return MedicationActionOrder(
        id: id,
        patientId: patientId,
        encounterId: encounterId,
        planId: planId,
        diagnosisId: diagnosisId,
        requestedBy: requestedBy,
        requestedById: requestedById,
        createdAt: createdAt,
        updatedAt: updatedAt,
        priority: priority,
        status: status,
        orderType: orderType,
        medication: medication,
        dose: dose,
        route: route,
        frequency: frequency,
        duration: duration,
        indication: indication,
        instructions: text,
        actionLogId: actionLogId,
        originPlanId: originPlanId,
        originPlanTitle: originPlanTitle,
        originStartedAt: originStartedAt,
        originStartedBy: originStartedBy,
        originStartedById: originStartedById,
        actionReason: actionReason,
        actionChanges: actionChanges,
        therapyCategory: therapyCategory,
        fluidProfile: fluidProfile,
        underlyingOrder: order.copyWith(instructions: text),
    );
  }

  MedicationActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'active',
    required this.orderType,
    required this.medication,
    required this.dose,
    required this.route,
    required this.frequency,
    this.duration,
    this.indication,
    this.instructions,
    this.actionLogId,
    this.originPlanId,
    this.originPlanTitle,
    this.originStartedAt,
    this.originStartedBy,
    this.originStartedById,
    this.actionReason,
    this.actionChanges,
    this.therapyCategory = TherapyCategory.medication,
    this.fluidProfile,
    MedicationOrder? underlyingOrder,
  })  : _underlyingOrder = underlyingOrder,
        super(
          actionCategory: ActionCategory.medication,
          title: [
            '${orderType.toUpperCase()}: $medication',
            if (dose.isNotEmpty) dose,
            if (route.isNotEmpty) route,
            if (frequency.isNotEmpty) frequency,
          ].join(' ').trim(),
          description: indication != null ? 'Indication: $indication' : duration,
        );

  MedicationOrder toMedicationOrder() {
    if (_underlyingOrder != null) return _underlyingOrder;
    final parts = dose.split(' ');
    final numericDose = parts.isNotEmpty ? parts.first : dose;
    final unit = parts.length > 1 ? parts.sublist(1).join(' ') : 'mg';

    final schedule = MedicationSchedule.fromPreset(
      frequency,
      prnIndication: indication,
    );

    final MedicationCourse course;
    if (schedule.kind == ScheduleKind.oneTime) {
      course = const MedicationCourse(kind: CourseKind.singleDose);
    } else if (duration != null && duration!.isNotEmpty) {
      final matchDays = RegExp(r'(\d+)\s*day', caseSensitive: false).firstMatch(duration!);
      final matchDoses = RegExp(r'(\d+)\s*dose', caseSensitive: false).firstMatch(duration!);
      if (matchDays != null) {
        course = MedicationCourse(kind: CourseKind.duration, durationDays: int.tryParse(matchDays.group(1)!));
      } else if (matchDoses != null) {
        course = MedicationCourse(kind: CourseKind.doseCount, maxDoseCount: int.tryParse(matchDoses.group(1)!));
      } else {
        final days = int.tryParse(duration!);
        if (days != null) {
          course = MedicationCourse(kind: CourseKind.duration, durationDays: days);
        } else {
          course = const MedicationCourse(kind: CourseKind.untilDiscontinued);
        }
      }
    } else {
      course = const MedicationCourse(kind: CourseKind.untilDiscontinued);
    }

    // A new continuous infusion waits on hold until a nurse starts it at the
    // bedside, as prescribeMedication places it.
    final baseStatus = MedicationOrderStatus.fromString(status);
    final startsOnHold = schedule.kind == ScheduleKind.continuous &&
        baseStatus == MedicationOrderStatus.active;

    return MedicationOrder(
      id: id,
      patientId: patientId,
      encounterId: encounterId,
      planId: planId,
      diagnosisId: diagnosisId,
      medicationId: medication,
      medicationName: medication,
      dose: numericDose,
      unit: unit,
      route: route,
      schedule: schedule,
      course: course,
      indication: indication,
      instructions: instructions,
      priority: priority,
      status: startsOnHold ? MedicationOrderStatus.onHold : baseStatus,
      infusionState: startsOnHold
          ? MedicationInfusionState(
              status: 'paused',
              pausedAtRate: schedule.infusionRate,
            )
          : null,
      therapyCategory: therapyCategory,
      fluidProfile: fluidProfile,
      createdAt: createdAt,
      updatedAt: updatedAt,
      startAt: createdAt,
    );
  }

  factory MedicationActionOrder.fromMedicationOrder(
    MedicationOrder order, {
    String? originPlanTitle,
    String requestedBy = 'Clinician',
    String? requestedById,
    String? actionReason,
    Map<String, Map<String, String>>? actionChanges,
  }) {
    return MedicationActionOrder(
      id: order.id,
      patientId: order.patientId,
      encounterId: order.encounterId,
      planId: order.planId,
      diagnosisId: order.diagnosisId,
      requestedBy: requestedBy,
      requestedById: requestedById,
      createdAt: order.createdAt,
      updatedAt: order.updatedAt,
      priority: order.priority,
      status: order.status.name,
      orderType: (order.parentOrderId != null && order.parentOrderId!.isNotEmpty) ||
              order.version > 1
          ? 'adjust'
          : 'add',
      medication: order.medicationName,
      dose: '${order.dose} ${order.unit}'.trim(),
      route: order.route,
      frequency: order.frequency,
      duration: order.duration,
      indication: order.indication,
      instructions: order.instructions,
      underlyingOrder: order,
      originPlanId: order.planId,
      originPlanTitle: originPlanTitle,
      originStartedAt: order.startAt,
      originStartedBy: requestedBy,
      originStartedById: requestedById,
      actionReason: actionReason,
      actionChanges: actionChanges,
    );
  }

  factory MedicationActionOrder.fromOrderActionLog(
    MedicationOrderActionLog log, {
    MedicationOrder? originOrder,
    String? originPlanTitle,
  }) {
    final order = originOrder;
    return MedicationActionOrder(
      id: log.medicationOrderId.isNotEmpty
          ? log.medicationOrderId
          : (log.id.isNotEmpty
              ? log.id
              : 'act_${DateTime.now().millisecondsSinceEpoch}'),
      patientId: order?.patientId ?? '',
      encounterId: order?.encounterId ?? '',
      planId: log.planId ?? order?.planId ?? '',
      diagnosisId: order?.diagnosisId,
      requestedBy: 'Clinician',
      requestedById: log.performedById,
      createdAt: log.performedAt,
      updatedAt: log.performedAt,
      priority: order?.priority ?? ActionPriority.routine,
      status: log.actionType == MedicationOrderActionType.stop
          ? 'discontinued'
          : (log.actionType == MedicationOrderActionType.hold
              ? 'on_hold'
              : (order?.status.name ?? 'active')),
      orderType: log.actionType.name,
      medication: log.medicationName,
      dose: order != null ? '${order.dose} ${order.unit}'.trim() : '',
      route: order?.route ?? '',
      frequency: order?.frequency ?? '',
      duration: order?.duration,
      indication: log.reason ?? order?.indication,
      underlyingOrder: order,
      actionLogId: log.id,
      originPlanId: order?.planId,
      originPlanTitle: originPlanTitle,
      originStartedAt: order?.startAt ?? order?.createdAt,
      originStartedBy: null,
      originStartedById: log.performedById,
      actionReason: log.reason,
      actionChanges: log.changes,
    );
  }

  @override
  Map<String, dynamic> toMap() {
    if (_underlyingOrder != null) {
      final map = _underlyingOrder.toMap();
      map['actionCategory'] = actionCategory.name;
      map['orderType'] = orderType;
      map['medication'] = medication;
      map['requestedBy'] = requestedBy;
      map['requestedById'] = requestedById;
      map['originPlanId'] = originPlanId;
      map['originPlanTitle'] = originPlanTitle;
      map['originStartedAt'] = originStartedAt != null
          ? AppDateTimeUtils.toUtcIsoRequired(originStartedAt!)
          : null;
      map['originStartedBy'] = originStartedBy;
      map['actionReason'] = actionReason;
      return map;
    }
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'orderType': orderType,
      'medication': medication,
      'dose': dose,
      'route': route,
      'frequency': frequency,
      'duration': duration,
      'indication': indication,
      'instructions': instructions,
      'originPlanId': originPlanId,
      'originPlanTitle': originPlanTitle,
      'originStartedAt': originStartedAt != null
          ? AppDateTimeUtils.toUtcIsoRequired(originStartedAt!)
          : null,
      'originStartedBy': originStartedBy,
      'actionReason': actionReason,
      'therapyCategory': therapyCategory.name,
      'fluidProfile': fluidProfile?.toMap(),
    };
  }

  factory MedicationActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    final medOrder = MedicationOrder.fromMap(map, docId: docId);
    return MedicationActionOrder(
      id: medOrder.id,
      patientId: medOrder.patientId,
      encounterId: medOrder.encounterId,
      planId: medOrder.planId,
      diagnosisId: medOrder.diagnosisId,
      requestedBy: map['requestedBy'] ?? 'Clinician',
      // A medication_orders row names its prescriber, not a requester: the
      // tracker said "by Clinician" under every drug.
      requestedById: map['requestedById'] ?? map['prescribedById'],
      createdAt: medOrder.createdAt,
      updatedAt: medOrder.updatedAt,
      priority: medOrder.priority,
      status: medOrder.status.name,
      orderType: map['orderType'] ??
          ((medOrder.parentOrderId != null && medOrder.parentOrderId!.isNotEmpty) ||
                  medOrder.version > 1
              ? 'adjust'
              : 'start'),
      medication: medOrder.medicationName,
      dose: medOrder.dose.isNotEmpty ? '${medOrder.dose} ${medOrder.unit}'.trim() : (map['dose'] ?? ''),
      route: medOrder.route,
      frequency: medOrder.frequency,
      duration: medOrder.duration,
      indication: medOrder.indication,
      instructions: medOrder.instructions,
      originPlanId: map['originPlanId'],
      originPlanTitle: map['originPlanTitle'],
      originStartedAt: AppDateTimeUtils.parseToLocal(map['originStartedAt']),
      originStartedBy: map['originStartedBy'],
      actionReason: map['actionReason'],
      underlyingOrder: medOrder,
    );
  }
}

// 4. Procedure Action
class ProcedureActionOrder extends ClinicalAction {
  final String procedureName;
  final String? indication;
  final bool consentObtained;
  final String? performer;
  final List<String> assistants;
  final String? findings;
  final String? complications;
  final String? outcome;

  ProcedureActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'requested',
    required this.procedureName,
    this.indication,
    this.consentObtained = false,
    this.performer,
    this.assistants = const [],
    this.findings,
    this.complications,
    this.outcome,
  }) : super(
         actionCategory: ActionCategory.procedure,
         title: procedureName,
         description: indication,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'procedureName': procedureName,
      'indication': indication,
      'consentObtained': consentObtained,
      'performer': performer,
      'assistants': assistants,
      'findings': findings,
      'complications': complications,
      'outcome': outcome,
    };
  }

  factory ProcedureActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return ProcedureActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      requestedById: map['requestedById'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'requested',
      procedureName: map['procedureName'] ?? '',
      indication: map['indication'],
      consentObtained: map['consentObtained'] ?? false,
      performer: map['performer'],
      assistants: List<String>.from(map['assistants'] ?? []),
      findings: map['findings'],
      complications: map['complications'],
      outcome: map['outcome'],
    );
  }
}

// 5. Bedside Intervention Action
class BedsideActionOrder extends ClinicalAction {
  final String interventionName;
  final String? instructions;
  final DateTime? completedAt;

  BedsideActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'ordered',
    required this.interventionName,
    this.instructions,
    this.completedAt,
  }) : super(
         actionCategory: ActionCategory.bedsideIntervention,
         title: interventionName,
         description: instructions,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'interventionName': interventionName,
      'instructions': instructions,
      'completedAt': AppDateTimeUtils.toUtcIso(completedAt),
    };
  }

  factory BedsideActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return BedsideActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      requestedById: map['requestedById'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'ordered',
      interventionName: map['interventionName'] ?? '',
      instructions: map['instructions'],
      completedAt: AppDateTimeUtils.parseToLocal(map['completedAt']),
    );
  }
}

// 6. Consultation Action
/// The consult specialties the order form offers.
///
/// [wire] is what lands in `actions.details->>'specialty'`; [displayName] is
/// what a clinician reads. The two are identical for the seven specialties
/// that predate this split, which is what keeps every row written before it
/// rendering exactly as it did.
///
/// They diverge for the two disciplines that have a queue of their own:
/// a portal filters on the wire value, so `Physiotherapy` / `physiotherapy` /
/// `Physio` arriving as three different spellings would silently split that
/// queue into three. Making the dropdown the only writer, and the wire value
/// a constant, is what stops it — the same rule `ClinicalModule.wire` follows.
@immutable
class ConsultSpecialty {
  final String wire;
  final String displayName;

  const ConsultSpecialty(this.wire, this.displayName);

  static const generalSurgery =
      ConsultSpecialty('General Surgery', 'General Surgery');
  static const cardiology = ConsultSpecialty('Cardiology', 'Cardiology');
  static const icu = ConsultSpecialty('ICU', 'ICU');
  static const orthopedics = ConsultSpecialty('Orthopedics', 'Orthopedics');
  static const neurology = ConsultSpecialty('Neurology', 'Neurology');
  static const nephrology = ConsultSpecialty('Nephrology', 'Nephrology');
  static const infectiousDisease =
      ConsultSpecialty('Infectious Disease', 'Infectious Disease');

  /// Stable wire values, because a discipline portal filters on them.
  static const physiotherapy =
      ConsultSpecialty('physiotherapy', 'Physiotherapy');
  static const mhpss = ConsultSpecialty('mhpss', 'MHPSS / Psychosocial');

  static const List<ConsultSpecialty> all = [
    generalSurgery,
    cardiology,
    icu,
    orthopedics,
    neurology,
    nephrology,
    infectiousDisease,
    physiotherapy,
    mhpss,
  ];

  /// The wire values that have a caseload portal behind them.
  static const Set<String> disciplineWires = {'physiotherapy', 'mhpss'};

  /// Whether [wire] names a referral a discipline portal will queue.
  static bool isDiscipline(String? wire) =>
      wire != null && disciplineWires.contains(wire.trim().toLowerCase());

  /// A consult to one of the hospital's own service lines is written
  /// `line:<code>`, the code lower-cased: the line's own census reads it back
  /// (getDisciplineReferralsStream), so it is a stable wire value like the
  /// disciplines', and a renamed line keeps its consults.
  static const linePrefix = 'line:';

  static ConsultSpecialty forLine(String code, String name) =>
      ConsultSpecialty('$linePrefix${code.trim().toLowerCase()}', name);

  /// The service line code [wire] names, lower-cased, or null.
  static String? lineCodeOf(String wire) {
    final clean = wire.trim().toLowerCase();
    return clean.startsWith(linePrefix) && clean.length > linePrefix.length
        ? clean.substring(linePrefix.length)
        : null;
  }

  /// The hospital's line names by lower-cased code, kept up to date by
  /// PatientController so a consult's title names the team as it is called
  /// today.
  static Map<String, String> lineNames = const {};

  /// The label for [wire], or [wire] itself when this build knows none.
  ///
  /// The fallback is the point: a specialty typed before the dropdown was the
  /// only writer, or written by a newer build, must still render as itself
  /// rather than as a blank or a guess.
  static String labelFor(String wire) {
    final code = lineCodeOf(wire);
    if (code != null) return lineNames[code] ?? code.toUpperCase();
    final clean = wire.trim().toLowerCase();
    for (final s in all) {
      if (s.wire.toLowerCase() == clean) return s.displayName;
    }
    return wire;
  }
}

class ConsultationActionOrder extends ClinicalAction {
  final String specialty;
  final String reason;
  final String urgency;
  final String? consultantNotes;

  ConsultationActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'requested',
    required this.specialty,
    required this.reason,
    this.urgency = 'routine',
    this.consultantNotes,
  }) : super(
         actionCategory: ActionCategory.consultation,
         title: 'Consultation: ${ConsultSpecialty.labelFor(specialty)}',
         description: reason,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'specialty': specialty,
      'reason': reason,
      'urgency': urgency,
      'consultantNotes': consultantNotes,
    };
  }

  factory ConsultationActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return ConsultationActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      requestedById: map['requestedById'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'requested',
      specialty: map['specialty'] ?? '',
      reason: map['reason'] ?? '',
      urgency: map['urgency'] ?? 'routine',
      consultantNotes: map['consultantNotes'],
    );
  }
}

// 7. Multi-Source Perioperative Records & Surgery Action
class AnesthesiaRecord {
  final String? providerName;
  final String? providerId;
  final String? technicianName;
  final String? technicianId;
  final String? anesthesiaType;
  final String? asaScore;
  final String? airwayAssessment;
  final String? preOpNotes;
  final String? intraOpNotes;
  final DateTime? completedAt;
  final String? completedBy;

  const AnesthesiaRecord({
    this.providerName,
    this.providerId,
    this.technicianName,
    this.technicianId,
    this.anesthesiaType,
    this.asaScore,
    this.airwayAssessment,
    this.preOpNotes,
    this.intraOpNotes,
    this.completedAt,
    this.completedBy,
  });

  bool get isCompleted =>
      completedAt != null ||
      (providerName != null && providerName!.trim().isNotEmpty);

  Map<String, dynamic> toMap() {
    return {
      'providerName': providerName,
      'providerId': providerId,
      'technicianName': technicianName,
      'technicianId': technicianId,
      'anesthesiaType': anesthesiaType,
      'asaScore': asaScore,
      'airwayAssessment': airwayAssessment,
      'preOpNotes': preOpNotes,
      'intraOpNotes': intraOpNotes,
      'completedAt': AppDateTimeUtils.toUtcIso(completedAt),
      'completedBy': completedBy,
    };
  }

  factory AnesthesiaRecord.fromMap(Map<String, dynamic> map) {
    return AnesthesiaRecord(
      providerName: map['providerName'] ?? map['anesthesiaDoctor'],
      providerId: map['providerId'],
      technicianName: map['technicianName'] ?? map['anesthesiaTechnician'],
      technicianId: map['technicianId'],
      anesthesiaType: map['anesthesiaType'],
      asaScore: map['asaScore'],
      airwayAssessment: map['airwayAssessment'],
      preOpNotes: map['preOpNotes'],
      intraOpNotes: map['intraOpNotes'],
      completedAt: AppDateTimeUtils.parseToLocal(map['completedAt']),
      completedBy: map['completedBy'],
    );
  }

  AnesthesiaRecord copyWith({
    String? providerName,
    String? providerId,
    String? technicianName,
    String? technicianId,
    String? anesthesiaType,
    String? asaScore,
    String? airwayAssessment,
    String? preOpNotes,
    String? intraOpNotes,
    DateTime? completedAt,
    String? completedBy,
  }) {
    return AnesthesiaRecord(
      providerName: providerName ?? this.providerName,
      providerId: providerId ?? this.providerId,
      technicianName: technicianName ?? this.technicianName,
      technicianId: technicianId ?? this.technicianId,
      anesthesiaType: anesthesiaType ?? this.anesthesiaType,
      asaScore: asaScore ?? this.asaScore,
      airwayAssessment: airwayAssessment ?? this.airwayAssessment,
      preOpNotes: preOpNotes ?? this.preOpNotes,
      intraOpNotes: intraOpNotes ?? this.intraOpNotes,
      completedAt: completedAt ?? this.completedAt,
      completedBy: completedBy ?? this.completedBy,
    );
  }
}

class NursingRecord {
  final String? scrubNurse;
  final String? scrubNurseId;
  final String? circulatingNurse;
  final String? circulatingNurseId;
  final DateTime? timeIn;
  final DateTime? incisionTime;
  final DateTime? closureTime;
  final DateTime? timeOut;
  final bool whoChecklistDone;
  final bool countsCorrect;
  final String? nursingNotes;
  final DateTime? completedAt;
  final String? completedBy;

  const NursingRecord({
    this.scrubNurse,
    this.scrubNurseId,
    this.circulatingNurse,
    this.circulatingNurseId,
    this.timeIn,
    this.incisionTime,
    this.closureTime,
    this.timeOut,
    this.whoChecklistDone = false,
    this.countsCorrect = true,
    this.nursingNotes,
    this.completedAt,
    this.completedBy,
  });

  bool get isCompleted =>
      completedAt != null ||
      (scrubNurse != null && scrubNurse!.trim().isNotEmpty) ||
      (circulatingNurse != null && circulatingNurse!.trim().isNotEmpty);

  Map<String, dynamic> toMap() {
    return {
      'scrubNurse': scrubNurse,
      'scrubNurseId': scrubNurseId,
      'circulatingNurse': circulatingNurse,
      'circulatingNurseId': circulatingNurseId,
      'timeIn': AppDateTimeUtils.toUtcIso(timeIn),
      'incisionTime': AppDateTimeUtils.toUtcIso(incisionTime),
      'closureTime': AppDateTimeUtils.toUtcIso(closureTime),
      'timeOut': AppDateTimeUtils.toUtcIso(timeOut),
      'whoChecklistDone': whoChecklistDone,
      'countsCorrect': countsCorrect,
      'nursingNotes': nursingNotes,
      'completedAt': AppDateTimeUtils.toUtcIso(completedAt),
      'completedBy': completedBy,
    };
  }

  factory NursingRecord.fromMap(Map<String, dynamic> map) {
    return NursingRecord(
      scrubNurse: map['scrubNurse'],
      scrubNurseId: map['scrubNurseId'],
      circulatingNurse: map['circulatingNurse'],
      circulatingNurseId: map['circulatingNurseId'],
      timeIn: AppDateTimeUtils.parseToLocal(map['timeIn']),
      incisionTime: AppDateTimeUtils.parseToLocal(map['incisionTime']),
      closureTime: AppDateTimeUtils.parseToLocal(map['closureTime']),
      timeOut: AppDateTimeUtils.parseToLocal(map['timeOut']),
      whoChecklistDone: map['whoChecklistDone'] ?? false,
      countsCorrect: map['countsCorrect'] ?? true,
      nursingNotes: map['nursingNotes'],
      completedAt: AppDateTimeUtils.parseToLocal(map['completedAt']),
      completedBy: map['completedBy'],
    );
  }

  NursingRecord copyWith({
    String? scrubNurse,
    String? scrubNurseId,
    String? circulatingNurse,
    String? circulatingNurseId,
    DateTime? timeIn,
    DateTime? incisionTime,
    DateTime? closureTime,
    DateTime? timeOut,
    bool? whoChecklistDone,
    bool? countsCorrect,
    String? nursingNotes,
    DateTime? completedAt,
    String? completedBy,
  }) {
    return NursingRecord(
      scrubNurse: scrubNurse ?? this.scrubNurse,
      scrubNurseId: scrubNurseId ?? this.scrubNurseId,
      circulatingNurse: circulatingNurse ?? this.circulatingNurse,
      circulatingNurseId: circulatingNurseId ?? this.circulatingNurseId,
      timeIn: timeIn ?? this.timeIn,
      incisionTime: incisionTime ?? this.incisionTime,
      closureTime: closureTime ?? this.closureTime,
      timeOut: timeOut ?? this.timeOut,
      whoChecklistDone: whoChecklistDone ?? this.whoChecklistDone,
      countsCorrect: countsCorrect ?? this.countsCorrect,
      nursingNotes: nursingNotes ?? this.nursingNotes,
      completedAt: completedAt ?? this.completedAt,
      completedBy: completedBy ?? this.completedBy,
    );
  }
}

class OperativeReport {
  final String? primarySurgeon;
  final String? primarySurgeonId;
  final String? assistantSurgeon;
  final String? assistantSurgeonId;
  final String? patientPosition;
  final String? preOpDiagnosis;
  final String? postOpDiagnosis;
  final String? procedureDescription;
  final String? findings;
  final String? specimens;
  final int? estimatedBloodLossMl;
  final String? postOpPlan;
  final String? surgicalNotes;
  final DateTime? completedAt;
  final String? completedBy;

  final DamageControlRecord? damageControl;

  const OperativeReport({
    this.primarySurgeon,
    this.primarySurgeonId,
    this.assistantSurgeon,
    this.assistantSurgeonId,
    this.patientPosition,
    this.preOpDiagnosis,
    this.postOpDiagnosis,
    this.procedureDescription,
    this.findings,
    this.specimens,
    this.estimatedBloodLossMl,
    this.postOpPlan,
    this.surgicalNotes,
    this.completedAt,
    this.completedBy,
    this.damageControl,
  });

  bool get isCompleted =>
      completedAt != null ||
      (procedureDescription != null && procedureDescription!.trim().isNotEmpty) ||
      (postOpDiagnosis != null && postOpDiagnosis!.trim().isNotEmpty);

  Map<String, dynamic> toMap() {
    return {
      'primarySurgeon': primarySurgeon,
      'primarySurgeonId': primarySurgeonId,
      'assistantSurgeon': assistantSurgeon,
      'assistantSurgeonId': assistantSurgeonId,
      'patientPosition': patientPosition,
      'preOpDiagnosis': preOpDiagnosis,
      'postOpDiagnosis': postOpDiagnosis,
      'procedureDescription': procedureDescription,
      'findings': findings,
      'specimens': specimens,
      'estimatedBloodLossMl': estimatedBloodLossMl,
      'postOpPlan': postOpPlan,
      'surgicalNotes': surgicalNotes,
      'completedAt': AppDateTimeUtils.toUtcIso(completedAt),
      'completedBy': completedBy,
      if (damageControl != null) 'damageControl': damageControl!.toMap(),
    };
  }

  factory OperativeReport.fromMap(Map<String, dynamic> map) {
    DamageControlRecord? dcRec;
    if (map['damageControl'] != null) {
      dcRec = DamageControlRecord.fromMap(
        Map<String, dynamic>.from(map['damageControl']),
      );
    }

    return OperativeReport(
      primarySurgeon: map['primarySurgeon'] ??
          map['operatingSurgeon'] ??
          map['surgeonName'],
      primarySurgeonId: map['primarySurgeonId'],
      assistantSurgeon: map['assistantSurgeon'],
      assistantSurgeonId: map['assistantSurgeonId'],
      patientPosition: map['patientPosition'],
      preOpDiagnosis: map['preOpDiagnosis'],
      postOpDiagnosis: map['postOpDiagnosis'],
      procedureDescription: map['procedureDescription'],
      findings: map['findings'],
      specimens: map['specimens'],
      estimatedBloodLossMl: map['estimatedBloodLossMl'],
      postOpPlan: map['postOpPlan'],
      surgicalNotes: map['surgicalNotes'],
      completedAt: AppDateTimeUtils.parseToLocal(map['completedAt']),
      completedBy: map['completedBy'],
      damageControl: dcRec,
    );
  }

  OperativeReport copyWith({
    String? primarySurgeon,
    String? primarySurgeonId,
    String? assistantSurgeon,
    String? assistantSurgeonId,
    String? patientPosition,
    String? preOpDiagnosis,
    String? postOpDiagnosis,
    String? procedureDescription,
    String? findings,
    String? specimens,
    int? estimatedBloodLossMl,
    String? postOpPlan,
    String? surgicalNotes,
    DateTime? completedAt,
    String? completedBy,
    DamageControlRecord? damageControl,
  }) {
    return OperativeReport(
      primarySurgeon: primarySurgeon ?? this.primarySurgeon,
      primarySurgeonId: primarySurgeonId ?? this.primarySurgeonId,
      assistantSurgeon: assistantSurgeon ?? this.assistantSurgeon,
      assistantSurgeonId: assistantSurgeonId ?? this.assistantSurgeonId,
      patientPosition: patientPosition ?? this.patientPosition,
      preOpDiagnosis: preOpDiagnosis ?? this.preOpDiagnosis,
      postOpDiagnosis: postOpDiagnosis ?? this.postOpDiagnosis,
      procedureDescription:
          procedureDescription ?? this.procedureDescription,
      findings: findings ?? this.findings,
      specimens: specimens ?? this.specimens,
      estimatedBloodLossMl:
          estimatedBloodLossMl ?? this.estimatedBloodLossMl,
      postOpPlan: postOpPlan ?? this.postOpPlan,
      surgicalNotes: surgicalNotes ?? this.surgicalNotes,
      completedAt: completedAt ?? this.completedAt,
      completedBy: completedBy ?? this.completedBy,
      damageControl: damageControl ?? this.damageControl,
    );
  }
}

@immutable
class DamageControlRecord {
  final bool isDamageControl;
  final String phase; // 'phase1_initial', 'phase2_icu', 'phase3_relook', 'definitive'
  final int packsRetained;
  final String? packLocations;
  final String? temporaryClosureMethod;
  final DateTime? plannedRelookAt;
  final String? relookObjectives;

  const DamageControlRecord({
    this.isDamageControl = false,
    this.phase = 'phase1_initial',
    this.packsRetained = 0,
    this.packLocations,
    this.temporaryClosureMethod,
    this.plannedRelookAt,
    this.relookObjectives,
  });

  Map<String, dynamic> toMap() {
    return {
      'isDamageControl': isDamageControl,
      'phase': phase,
      'packsRetained': packsRetained,
      'packLocations': packLocations,
      'temporaryClosureMethod': temporaryClosureMethod,
      'plannedRelookAt': AppDateTimeUtils.toUtcIso(plannedRelookAt),
      'relookObjectives': relookObjectives,
    };
  }

  factory DamageControlRecord.fromMap(Map<String, dynamic> map) {
    return DamageControlRecord(
      isDamageControl: map['isDamageControl'] == true || map['is_damage_control'] == true,
      phase: map['phase']?.toString() ?? 'phase1_initial',
      packsRetained: (map['packsRetained'] ?? map['packs_retained'] ?? 0) as int,
      packLocations: map['packLocations']?.toString() ?? map['pack_locations']?.toString(),
      temporaryClosureMethod: map['temporaryClosureMethod']?.toString() ?? map['temporary_closure_method']?.toString(),
      plannedRelookAt: AppDateTimeUtils.parseToLocal(map['plannedRelookAt'] ?? map['planned_relook_at']),
      relookObjectives: map['relookObjectives']?.toString() ?? map['relook_objectives']?.toString(),
    );
  }

  DamageControlRecord copyWith({
    bool? isDamageControl,
    String? phase,
    int? packsRetained,
    String? packLocations,
    String? temporaryClosureMethod,
    DateTime? plannedRelookAt,
    String? relookObjectives,
  }) {
    return DamageControlRecord(
      isDamageControl: isDamageControl ?? this.isDamageControl,
      phase: phase ?? this.phase,
      packsRetained: packsRetained ?? this.packsRetained,
      packLocations: packLocations ?? this.packLocations,
      temporaryClosureMethod: temporaryClosureMethod ?? this.temporaryClosureMethod,
      plannedRelookAt: plannedRelookAt ?? this.plannedRelookAt,
      relookObjectives: relookObjectives ?? this.relookObjectives,
    );
  }
}

class SurgeryActionOrder extends ClinicalAction {
  final String procedureName;
  final List<SurgicalProcedure> procedures;
  final DamageControlRecord? damageControl;
  final String urgency;
  final DateTime? preferredDate;
  final String? operatingRoom;
  final String? operatingRoomBooking;
  final bool consentObtained;
  final bool isTimeTBD;
  @override
  final String? cancelReason;
  final String? postponementReason;
  final List<String> attachments;

  // Multi-Source Perioperative Records
  final AnesthesiaRecord? anesthesiaRecord;
  final NursingRecord? nursingRecord;
  final OperativeReport? operativeReport;
  final int sequence;

  // Perioperative Workflow Milestones & Notes
  final DateTime? calledAt;
  final DateTime? preOpCheckedInAt;
  final DateTime? wheelsInAt;
  final DateTime? pacuArrivedAt;
  final DateTime? dischargedAt;
  final String? preOpNotes;
  final String? pacuNotes;
  final String? dischargeNotes;

  SurgeryActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'pending',
    required this.procedureName,
    this.procedures = const [],
    this.damageControl,
    this.urgency = 'urgent',
    this.sequence = 0,
    this.preferredDate,
    this.operatingRoom,
    this.operatingRoomBooking,
    this.consentObtained = false,
    this.isTimeTBD = false,
    this.cancelReason,
    this.postponementReason,
    this.attachments = const [],
    this.anesthesiaRecord,
    this.nursingRecord,
    this.operativeReport,
    this.calledAt,
    this.preOpCheckedInAt,
    this.wheelsInAt,
    this.pacuArrivedAt,
    this.dischargedAt,
    this.preOpNotes,
    this.pacuNotes,
    this.dischargeNotes,
    // Helper constructor parameters mapped to sub-records
    String? operatingSurgeon,
    String? assistantSurgeon,
    String? preOpDiagnosis,
    String? postOpDiagnosis,
    String? patientPosition,
    String? findings,
    String? procedureDescription,
    String? surgicalNotes,
    String? postOpPlan,
    String? anesthesiaDoctor,
    String? anesthesiaTechnician,
    String? anesthesiaType,
    String? scrubNurse,
    String? circulatingNurse,
  }) : super(
         actionCategory: ActionCategory.surgery,
         title: 'Surgical Request: $procedureName',
         description:
             'Surgeon: ${(operativeReport?.primarySurgeon ?? operatingSurgeon ?? "TBD (Day of Surgery)")}${isTimeTBD ? " • Time: TBD (Queue)" : ""} | Urgency: $urgency',
       );

  // Urgency & Sequence Helpers
  String get urgencyDisplay {
    switch (urgency.toLowerCase()) {
      case 'elective':
        return 'Elective';
      case 'emergency':
        return 'Emergency';
      case 'urgent':
      default:
        return 'Urgent';
    }
  }

  Color get urgencyColor {
    switch (urgency.toLowerCase()) {
      case 'emergency':
        return const Color(0xFFDC2626); // Red
      case 'urgent':
        return const Color(0xFFD97706); // Amber / Orange
      case 'elective':
      default:
        return const Color(0xFF2563EB); // Blue
    }
  }

  String get sequenceTag => sequence > 0 ? '#$sequence' : '#0';

  // Helper Accessors
  String? get operationName => procedureName;
  String get surgeonName =>
      primaryProcedure?.surgeonName ?? operativeReport?.primarySurgeon ?? 'TBD (Day of Surgery)';
  String? get operatingSurgeon => primaryProcedure?.surgeonName ?? operativeReport?.primarySurgeon;
  String? get assistantSurgeon => primaryProcedure?.assistantName ?? operativeReport?.assistantSurgeon;
  String? get preOpDiagnosis => primaryProcedure?.preOpDiagnosis ?? operativeReport?.preOpDiagnosis;
  String? get postOpDiagnosis => primaryProcedure?.postOpDiagnosis ?? operativeReport?.postOpDiagnosis;
  String? get patientPosition => primaryProcedure?.patientPosition ?? operativeReport?.patientPosition;
  String? get procedureDescription => primaryProcedure?.procedureDescription ?? operativeReport?.procedureDescription;
  String? get findings => primaryProcedure?.findings ?? operativeReport?.findings;
  String? get surgicalNotes => primaryProcedure?.surgicalNotes ?? operativeReport?.surgicalNotes;
  String? get postOpPlan => primaryProcedure?.postOpPlan ?? operativeReport?.postOpPlan;

  DamageControlRecord get effectiveDamageControl =>
      damageControl ?? operativeReport?.damageControl ?? const DamageControlRecord();
  bool get isDamageControl => effectiveDamageControl.isDamageControl;

  String get displayProcedureNames {
    if (procedures.isNotEmpty) {
      return procedures.map((p) => p.procedureName).join(', ');
    }
    return procedureName;
  }

  SurgicalProcedure? get primaryProcedure =>
      procedures.where((p) => p.isPrimary).firstOrNull ?? (procedures.isNotEmpty ? procedures.first : null);

  String? get anesthesiaDoctor => anesthesiaRecord?.providerName;
  String? get anesthesiaTechnician => anesthesiaRecord?.technicianName;
  String? get anesthesiaType => anesthesiaRecord?.anesthesiaType;
  String get effectiveAnesthesiaDoctor =>
      anesthesiaRecord?.providerName ?? 'Unassigned';

  String? get scrubNurse => nursingRecord?.scrubNurse;
  String? get circulatingNurse => nursingRecord?.circulatingNurse;

  String get effectiveOperatingRoom => operatingRoom ?? 'Unassigned';
  DateTime get scheduledDateTime => preferredDate ?? createdAt;

  int get currentStageIndex {
    final s = SurgeryStatus.fromString(status);
    switch (s) {
      case SurgeryStatus.pending:
      case SurgeryStatus.scheduled:
        return 0;
      case SurgeryStatus.called:
        return 1;
      case SurgeryStatus.preOpCheckedIn:
        return 2;
      case SurgeryStatus.inProgress:
        return 3;
      case SurgeryStatus.postOpRecovery:
        return 4;
      case SurgeryStatus.completed:
        return 5;
      case SurgeryStatus.cancelled:
      case SurgeryStatus.postponed:
        return -1;
    }
  }

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'priority': null,
      'status': status,
      'actionCategory': actionCategory.name,
      'procedureName': procedureName,
      if (damageControl != null) 'damageControl': damageControl!.toMap(),
      'urgency': urgency,
      'sequence': sequence,
      'preferredDate': AppDateTimeUtils.toUtcIso(preferredDate),
      'operatingRoom': operatingRoom,
      'operatingRoomBooking': operatingRoomBooking,
      'consentObtained': consentObtained,
      'isTimeTBD': isTimeTBD,
      'cancelReason': cancelReason,
      'postponementReason': postponementReason,
      'attachments': attachments,
      'calledAt': AppDateTimeUtils.toUtcIso(calledAt),
      'preOpCheckedInAt': AppDateTimeUtils.toUtcIso(preOpCheckedInAt),
      'wheelsInAt': AppDateTimeUtils.toUtcIso(wheelsInAt),
      'pacuArrivedAt': AppDateTimeUtils.toUtcIso(pacuArrivedAt),
      'dischargedAt': AppDateTimeUtils.toUtcIso(dischargedAt),
      'preOpNotes': preOpNotes,
      'pacuNotes': pacuNotes,
      'dischargeNotes': dischargeNotes,
    };
  }

  factory SurgeryActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    AnesthesiaRecord? anesthesiaRec;
    if (map['anesthesiaRecord'] != null) {
      anesthesiaRec = AnesthesiaRecord.fromMap(
        Map<String, dynamic>.from(map['anesthesiaRecord']),
      );
    } else if (map['anesthesiaDoctor'] != null ||
        map['anesthesiaTechnician'] != null ||
        map['anesthesiaType'] != null) {
      anesthesiaRec = AnesthesiaRecord(
        providerName: map['anesthesiaDoctor'],
        technicianName: map['anesthesiaTechnician'],
        anesthesiaType: map['anesthesiaType'],
      );
    }

    NursingRecord? nursingRec;
    if (map['nursingRecord'] != null) {
      nursingRec = NursingRecord.fromMap(
        Map<String, dynamic>.from(map['nursingRecord']),
      );
    } else if (map['scrubNurse'] != null || map['circulatingNurse'] != null) {
      nursingRec = NursingRecord(
        scrubNurse: map['scrubNurse'],
        circulatingNurse: map['circulatingNurse'],
      );
    }

    OperativeReport? opReportRec;
    if (map['operativeReport'] != null) {
      opReportRec = OperativeReport.fromMap(
        Map<String, dynamic>.from(map['operativeReport']),
      );
    } else if (map['operatingSurgeon'] != null ||
        map['surgeonName'] != null ||
        map['preOpDiagnosis'] != null ||
        map['postOpDiagnosis'] != null ||
        map['procedureDescription'] != null ||
        map['findings'] != null ||
        map['postOpPlan'] != null) {
      opReportRec = OperativeReport(
        primarySurgeon: map['operatingSurgeon'] ?? map['surgeonName'],
        assistantSurgeon: map['assistantSurgeon'],
        patientPosition: map['patientPosition'],
        preOpDiagnosis: map['preOpDiagnosis'],
        postOpDiagnosis: map['postOpDiagnosis'],
        procedureDescription: map['procedureDescription'],
        findings: map['findings'],
        postOpPlan: map['postOpPlan'],
        surgicalNotes: map['surgicalNotes'],
      );
    }

    DamageControlRecord? dcRec;
    if (map['damageControl'] != null) {
      dcRec = DamageControlRecord.fromMap(Map<String, dynamic>.from(map['damageControl']));
    } else if (opReportRec?.damageControl != null) {
      dcRec = opReportRec!.damageControl;
    }

    List<SurgicalProcedure> procList = [];
    if (map['procedures'] is List) {
      procList = (map['procedures'] as List)
          .map((p) => SurgicalProcedure.fromMap(Map<String, dynamic>.from(p)))
          .toList();
    }

    return SurgeryActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      requestedById: map['requestedById'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'pending',
      procedureName: map['procedureName'] ?? map['operationName'] ?? '',
      procedures: procList,
      damageControl: dcRec,
      urgency: map['urgency']?.toString() ?? 'urgent',
      sequence: (map['sequence'] as num?)?.toInt() ?? 0,
      preferredDate: AppDateTimeUtils.parseToLocal(map['preferredDate']) ??
          AppDateTimeUtils.parseToLocal(map['scheduledDateTime']),
      operatingRoom: map['operatingRoom'],
      operatingRoomBooking: map['operatingRoomBooking'],
      consentObtained: map['consentObtained'] ?? false,
      isTimeTBD: map['isTimeTBD'] ?? false,
      cancelReason: map['cancelReason'],
      postponementReason: map['postponementReason'],
      attachments: List<String>.from(map['attachments'] ?? []),
      anesthesiaRecord: anesthesiaRec,
      nursingRecord: nursingRec,
      operativeReport: opReportRec,
      calledAt: AppDateTimeUtils.parseToLocal(map['calledAt']),
      preOpCheckedInAt: AppDateTimeUtils.parseToLocal(map['preOpCheckedInAt']),
      wheelsInAt: AppDateTimeUtils.parseToLocal(map['wheelsInAt']),
      pacuArrivedAt: AppDateTimeUtils.parseToLocal(map['pacuArrivedAt']),
      dischargedAt: AppDateTimeUtils.parseToLocal(map['dischargedAt']),
      preOpNotes: map['preOpNotes'],
      pacuNotes: map['pacuNotes'],
      dischargeNotes: map['dischargeNotes'],
    );
  }

  SurgeryActionOrder copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    String? planId,
    String? diagnosisId,
    String? requestedBy,
    DateTime? createdAt,
    DateTime? updatedAt,
    ActionPriority? priority,
    String? status,
    String? procedureName,
    List<SurgicalProcedure>? procedures,
    DamageControlRecord? damageControl,
    String? urgency,
    int? sequence,
    DateTime? preferredDate,
    String? operatingRoom,
    String? operatingRoomBooking,
    bool? consentObtained,
    bool? isTimeTBD,
    String? cancelReason,
    String? postponementReason,
    List<String>? attachments,
    AnesthesiaRecord? anesthesiaRecord,
    NursingRecord? nursingRecord,
    OperativeReport? operativeReport,
    DateTime? calledAt,
    DateTime? preOpCheckedInAt,
    DateTime? wheelsInAt,
    DateTime? pacuArrivedAt,
    DateTime? dischargedAt,
    bool clearCalledAt = false,
    bool clearPreOpCheckedInAt = false,
    bool clearWheelsInAt = false,
    bool clearPacuArrivedAt = false,
    bool clearDischargedAt = false,
    bool clearCancelReason = false,
    bool clearPostponementReason = false,
    String? preOpNotes,
    String? pacuNotes,
    String? dischargeNotes,
  }) {
    return SurgeryActionOrder(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      planId: planId ?? this.planId,
      diagnosisId: diagnosisId ?? this.diagnosisId,
      requestedBy: requestedBy ?? this.requestedBy,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      procedureName: procedureName ?? this.procedureName,
      procedures: procedures ?? this.procedures,
      damageControl: damageControl ?? this.damageControl,
      urgency: urgency ?? this.urgency,
      sequence: sequence ?? this.sequence,
      preferredDate: preferredDate ?? this.preferredDate,
      operatingRoom: operatingRoom ?? this.operatingRoom,
      operatingRoomBooking: operatingRoomBooking ?? this.operatingRoomBooking,
      consentObtained: consentObtained ?? this.consentObtained,
      isTimeTBD: isTimeTBD ?? this.isTimeTBD,
      cancelReason: clearCancelReason ? null : (cancelReason ?? this.cancelReason),
      postponementReason: clearPostponementReason ? null : (postponementReason ?? this.postponementReason),
      attachments: attachments ?? this.attachments,
      anesthesiaRecord: anesthesiaRecord ?? this.anesthesiaRecord,
      nursingRecord: nursingRecord ?? this.nursingRecord,
      operativeReport: operativeReport ?? this.operativeReport,
      calledAt: clearCalledAt ? null : (calledAt ?? this.calledAt),
      preOpCheckedInAt: clearPreOpCheckedInAt ? null : (preOpCheckedInAt ?? this.preOpCheckedInAt),
      wheelsInAt: clearWheelsInAt ? null : (wheelsInAt ?? this.wheelsInAt),
      pacuArrivedAt: clearPacuArrivedAt ? null : (pacuArrivedAt ?? this.pacuArrivedAt),
      dischargedAt: clearDischargedAt ? null : (dischargedAt ?? this.dischargedAt),
      preOpNotes: preOpNotes ?? this.preOpNotes,
      pacuNotes: pacuNotes ?? this.pacuNotes,
      dischargeNotes: dischargeNotes ?? this.dischargeNotes,
    );
  }
}

// 8. Monitoring Action
class MonitoringActionOrder extends ClinicalAction {
  final String parameter;
  final String frequency;
  final String? instructions;

  MonitoringActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'active',
    required this.parameter,
    required this.frequency,
    this.instructions,
  }) : super(
         actionCategory: ActionCategory.monitoring,
         title: '$parameter ($frequency)',
         description: instructions,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'parameter': parameter,
      'frequency': frequency,
      'instructions': instructions,
    };
  }

  factory MonitoringActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return MonitoringActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      requestedById: map['requestedById'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'active',
      parameter: map['parameter'] ?? '',
      frequency: map['frequency'] ?? 'q4h',
      instructions: map['instructions'],
    );
  }
}

// 9. Nursing Instruction Action
class NursingInstructionActionOrder extends ClinicalAction {
  final String instruction;
  final String? notes;

  /// How often it is carried out ("q2h", "BD"), when it is repeated rather
  /// than simply kept to. Null for "Keep nil by mouth", which is in force and
  /// never due; an instruction without one is read from its wording
  /// (standingOrderInterval).
  final String? frequency;

  /// A care order's kind - code status, diet, weight-bearing - and what it
  /// says; null for a plain instruction. Read through CareOrderOf
  /// (care_order_kind.dart).
  final String? kind;
  final Map<String, dynamic>? spec;

  /// What it is in force for: the limb, the precaution, the device. One
  /// order of a kind and scope is in force at a time.
  final String? careScope;

  NursingInstructionActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'ordered',
    required this.instruction,
    this.notes,
    this.frequency,
    this.kind,
    this.spec,
    this.careScope,
  }) : super(
         actionCategory: ActionCategory.nursingInstruction,
         title: instruction,
         description: notes,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'instruction': instruction,
      'notes': notes,
      if (frequency != null && frequency!.trim().isNotEmpty) 'frequency': frequency,
      'kind': ?kind,
      'spec': ?spec,
      if (kind != null) 'careScope': careScope ?? '',
    };
  }

  factory NursingInstructionActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return NursingInstructionActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      requestedById: map['requestedById'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'ordered',
      instruction: map['instruction'] ?? '',
      notes: map['notes'],
      frequency: map['frequency']?.toString(),
      kind: map['kind']?.toString(),
      spec: map['spec'] is Map ? Map<String, dynamic>.from(map['spec'] as Map) : null,
      careScope: map['careScope']?.toString(),
    );
  }
}

// 10. Follow-Up Order Action
class FollowUpActionOrder extends ClinicalAction {
  final String followUpTitle;
  final DateTime? targetDate;
  final String? reminderNotes;

  FollowUpActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'ordered',
    required this.followUpTitle,
    this.targetDate,
    this.reminderNotes,
  }) : super(
         actionCategory: ActionCategory.followUp,
         title: followUpTitle,
         description: reminderNotes,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'followUpTitle': followUpTitle,
      'targetDate': AppDateTimeUtils.toUtcIso(targetDate),
      'reminderNotes': reminderNotes,
    };
  }

  factory FollowUpActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return FollowUpActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      requestedById: map['requestedById'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'ordered',
      followUpTitle: map['followUpTitle'] ?? map['title'] ?? 'Follow-up',
      targetDate: AppDateTimeUtils.parseToLocal(map['targetDate']),
      reminderNotes: map['reminderNotes'],
    );
  }
}

// 11. Referral Action
class ReferralActionOrder extends ClinicalAction {
  final String targetFacility;
  final String targetDepartment;
  final String clinicalSummary;
  final String reason;
  final String? transportMode;
  final String? escortPersonnel;
  final String? receivingPhysician;
  final String? receivingContact;
  final String? enRouteSupport;
  final String? executedById;
  final DateTime? executedAt;

  ReferralActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'ordered',
    required this.targetFacility,
    required this.targetDepartment,
    required this.clinicalSummary,
    required this.reason,
    this.transportMode,
    this.escortPersonnel,
    this.receivingPhysician,
    this.receivingContact,
    this.enRouteSupport,
    this.executedById,
    this.executedAt,
  }) : super(
         actionCategory: ActionCategory.referral,
         title: 'Referral: $targetFacility ($targetDepartment)',
         description: reason,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'targetFacility': targetFacility,
      'targetDepartment': targetDepartment,
      'clinicalSummary': clinicalSummary,
      'reason': reason,
      'transportMode': transportMode,
      'escortPersonnel': escortPersonnel,
      'receivingPhysician': receivingPhysician,
      'receivingContact': receivingContact,
      'enRouteSupport': enRouteSupport,
      'executedById': executedById,
      'executedAt': AppDateTimeUtils.toUtcIso(executedAt),
    };
  }

  factory ReferralActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return ReferralActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      requestedById: map['requestedById'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'ordered',
      targetFacility: map['targetFacility'] ?? '',
      targetDepartment: map['targetDepartment'] ?? '',
      clinicalSummary: map['clinicalSummary'] ?? '',
      reason: map['reason'] ?? '',
      transportMode: map['transportMode'],
      escortPersonnel: map['escortPersonnel'],
      receivingPhysician: map['receivingPhysician'],
      receivingContact: map['receivingContact'],
      enRouteSupport: map['enRouteSupport'],
      executedById: map['executedById'],
      executedAt: AppDateTimeUtils.parseToLocal(map['executedAt']),
    );
  }
}

// 12. Disposition Action
/// Statuses after which a disposition order is no longer open: carried out,
/// or withdrawn. An encounter holds at most one open disposition order.
const kClosedDispositionStatuses = <String>{
  'executed',
  'completed',
  'cancelled',
  'discontinued',
};

/// Transport and escort choices for a referral, shared by the plan form and
/// the discharge dialog so a value saved by one is always one the other can
/// show.
const kReferralTransportModes = <String>[
  'Ambulance',
  'Civil Defense',
  'Air Medical Evacuation',
  'Private Transport / Family',
];

const kReferralEscorts = <String>[
  'Doctor & Nurse',
  'Nurse Only',
  'Paramedic',
  'Family Only',
  'None',
];

/// What was confirmed at the bedside when a disposition order was carried
/// out. Kept on the order beside what was ordered, not over it.
/// What a discharge does with a follow-up its encounter ordered and nobody
/// has closed (apply_follow_up_decisions, 20261109100000).
enum FollowUpDecisionKind {
  /// It stays open, on the patient: the next visit sees it.
  keep,

  /// It was done before the patient left.
  done,

  /// It is no longer wanted; a reason is required.
  cancel;

  String get label => switch (this) {
        keep => 'Keep open',
        done => 'Done',
        cancel => 'Cancel',
      };
}

class FollowUpDecision {
  final String actionId;
  final FollowUpDecisionKind decision;

  /// How it was done, or why it is cancelled.
  final String? note;

  const FollowUpDecision({required this.actionId, required this.decision, this.note});

  Map<String, dynamic> toMap() => {
        'actionId': actionId,
        'decision': decision.name,
        if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
      };

  factory FollowUpDecision.fromMap(Map<String, dynamic> map) => FollowUpDecision(
        actionId: map['actionId']?.toString() ?? '',
        decision: FollowUpDecisionKind.values.firstWhere(
          (k) => k.name == map['decision'],
          orElse: () => FollowUpDecisionKind.keep,
        ),
        note: map['note'] as String?,
      );
}

class DispositionExecution {
  final String? conditionAtDischarge;
  final String? instructions;
  final List<String>? takeHomeMedications;
  final List<String>? verifiedChecklist;

  /// Why checklist items were left unticked; required when any were.
  final String? checklistExceptions;
  final String? receivingFacility;
  final String? transportMode;
  final String? escortPersonnel;
  final String? enRouteSupport;
  final String? receivingPhysician;
  final String? receivingContact;

  /// One per open follow-up the encounter ordered; the discharge is refused
  /// with any left undecided.
  final List<FollowUpDecision>? followUpDecisions;

  const DispositionExecution({
    this.conditionAtDischarge,
    this.instructions,
    this.takeHomeMedications,
    this.verifiedChecklist,
    this.checklistExceptions,
    this.receivingFacility,
    this.transportMode,
    this.escortPersonnel,
    this.enRouteSupport,
    this.receivingPhysician,
    this.receivingContact,
    this.followUpDecisions,
  });

  Map<String, dynamic> toMap() => {
    'conditionAtDischarge': ?conditionAtDischarge,
    'instructions': ?instructions,
    'takeHomeMedications': ?takeHomeMedications,
    'verifiedChecklist': ?verifiedChecklist,
    'checklistExceptions': ?checklistExceptions,
    'receivingFacility': ?receivingFacility,
    'transportMode': ?transportMode,
    'escortPersonnel': ?escortPersonnel,
    'enRouteSupport': ?enRouteSupport,
    'receivingPhysician': ?receivingPhysician,
    'receivingContact': ?receivingContact,
    if (followUpDecisions != null)
      'followUpDecisions': [for (final d in followUpDecisions!) d.toMap()],
  };

  factory DispositionExecution.fromMap(Map<String, dynamic> map) {
    List<String>? strings(Object? value) =>
        value is List ? List<String>.from(value) : null;
    return DispositionExecution(
      conditionAtDischarge: map['conditionAtDischarge'] as String?,
      instructions: map['instructions'] as String?,
      takeHomeMedications: strings(map['takeHomeMedications']),
      verifiedChecklist: strings(map['verifiedChecklist']),
      checklistExceptions: map['checklistExceptions'] as String?,
      receivingFacility: map['receivingFacility'] as String?,
      transportMode: map['transportMode'] as String?,
      escortPersonnel: map['escortPersonnel'] as String?,
      enRouteSupport: map['enRouteSupport'] as String?,
      receivingPhysician: map['receivingPhysician'] as String?,
      receivingContact: map['receivingContact'] as String?,
      followUpDecisions: map['followUpDecisions'] is List
          ? [
              for (final d in map['followUpDecisions'] as List)
                if (d is Map) FollowUpDecision.fromMap(Map<String, dynamic>.from(d)),
            ]
          : null,
    );
  }
}

class DispositionActionOrder extends ClinicalAction {
  final EncounterDisposition disposition;
  final String? conditionAtDisposition;
  final bool? isDaycare;
  final bool? isImmediate;
  final DateTime? scheduledDate;
  final String? targetDepartment;
  final String? targetWardId;
  final String? targetWardName;
  final String? bedNumber;
  final String? targetClinicId;
  final String? targetClinicName;
  final DateTime? followUpDate;
  final String? transferReason;
  final String? instructions;
  final String? dischargeSummary;
  final String? linkedEncounterId;
  final List<String>? takeHomeMedications;
  final List<String>? checklistItems;
  final String? executedById;
  final DateTime? executedAt;

  // External referral (referToHospital): where to, how, and who receives.
  final String? receivingFacility;
  final String? transportMode;
  final String? escortPersonnel;
  final String? enRouteSupport;
  final String? receivingPhysician;
  final String? receivingContact;
  final String? dispatchedById;
  final DateTime? dispatchedAt;

  /// What was confirmed at the bedside when the order was carried out.
  final DispositionExecution? execution;

  /// An admission by way of the operating theatre: the ER patient goes for
  /// surgery first, then to [targetWardName]. The ward is still where the
  /// admission lands; this says where the patient goes on the way.
  final bool viaTheatre;

  DispositionActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'ordered',
    required this.disposition,
    this.conditionAtDisposition,
    this.isDaycare,
    this.isImmediate,
    this.scheduledDate,
    this.targetDepartment,
    this.targetWardId,
    this.targetWardName,
    this.bedNumber,
    this.targetClinicId,
    this.targetClinicName,
    this.followUpDate,
    this.transferReason,
    this.instructions,
    this.dischargeSummary,
    this.linkedEncounterId,
    this.takeHomeMedications,
    this.checklistItems,
    this.executedById,
    this.executedAt,
    this.receivingFacility,
    this.transportMode,
    this.escortPersonnel,
    this.enRouteSupport,
    this.receivingPhysician,
    this.receivingContact,
    this.dispatchedById,
    this.dispatchedAt,
    this.execution,
    this.viaTheatre = false,
  }) : super(
         actionCategory: ActionCategory.disposition,
         title: _buildTitle(
           disposition,
           receivingFacility: receivingFacility,
           targetWardName: targetWardName,
           targetDepartment: targetDepartment,
           targetClinicName: targetClinicName,
           isDaycare: isDaycare,
           isImmediate: isImmediate,
           viaTheatre: viaTheatre,
         ),
         description: instructions ?? dischargeSummary ?? transferReason ?? conditionAtDisposition,
       );

  /// Not yet carried out or withdrawn.
  bool get isOpen => !kClosedDispositionStatuses.contains(status);

  /// What was ordered, with where to: "Inpatient Admission to Surgical
  /// Ward", "To Theatre, then ...". The board and the chart's bar said only
  /// "Hospital Admission", which ward unsaid.
  String get summary => title.replaceFirst('Disposition: ', '');

  static String _buildTitle(
    EncounterDisposition disposition, {
    String? receivingFacility,
    String? targetWardName,
    String? targetDepartment,
    String? targetClinicName,
    bool? isDaycare,
    bool? isImmediate,
    bool viaTheatre = false,
  }) {
    switch (disposition) {
      case EncounterDisposition.dischargeHome:
        return 'Disposition: Discharge Home';
      case EncounterDisposition.inpatientAdmission:
        final timing = isImmediate == false ? 'Scheduled ' : '';
        final setting = isDaycare == true ? 'Daycare' : 'Inpatient';
        final dest = targetWardName ?? targetDepartment ?? 'Ward';
        if (viaTheatre) return 'Disposition: To Theatre, then $setting Admission to $dest';
        return 'Disposition: $timing$setting Admission to $dest';
      case EncounterDisposition.internalTransfer:
        final dest = targetDepartment ?? targetWardName ?? 'Unit';
        return 'Disposition: Internal Transfer to $dest';
      case EncounterDisposition.referToHospital:
        return receivingFacility != null && receivingFacility.isNotEmpty
            ? 'Disposition: External Referral to $receivingFacility'
            : 'Disposition: External Referral';
      case EncounterDisposition.scheduleOpd:
        return 'Disposition: OPD Follow-up (${targetClinicName ?? "Clinic"})';
      case EncounterDisposition.leftAgainstMedicalAdvice:
        return 'Disposition: Left Against Medical Advice (DAMA)';
      case EncounterDisposition.deceased:
        return 'Disposition: Deceased';
    }
  }

  DispositionActionOrder copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    String? planId,
    String? diagnosisId,
    String? requestedBy,
    String? requestedById,
    DateTime? createdAt,
    DateTime? updatedAt,
    ActionPriority? priority,
    String? status,
    EncounterDisposition? disposition,
    String? conditionAtDisposition,
    bool? isDaycare,
    bool? isImmediate,
    DateTime? scheduledDate,
    String? targetDepartment,
    String? targetWardId,
    String? targetWardName,
    String? bedNumber,
    String? targetClinicId,
    String? targetClinicName,
    DateTime? followUpDate,
    String? transferReason,
    String? instructions,
    String? dischargeSummary,
    String? linkedEncounterId,
    List<String>? takeHomeMedications,
    List<String>? checklistItems,
    String? executedById,
    DateTime? executedAt,
    String? receivingFacility,
    String? transportMode,
    String? escortPersonnel,
    String? enRouteSupport,
    String? receivingPhysician,
    String? receivingContact,
    String? dispatchedById,
    DateTime? dispatchedAt,
    DispositionExecution? execution,
    bool? viaTheatre,
  }) {
    return DispositionActionOrder(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      planId: planId ?? this.planId,
      diagnosisId: diagnosisId ?? this.diagnosisId,
      requestedBy: requestedBy ?? this.requestedBy,
      requestedById: requestedById ?? this.requestedById,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      disposition: disposition ?? this.disposition,
      conditionAtDisposition: conditionAtDisposition ?? this.conditionAtDisposition,
      isDaycare: isDaycare ?? this.isDaycare,
      isImmediate: isImmediate ?? this.isImmediate,
      scheduledDate: scheduledDate ?? this.scheduledDate,
      targetDepartment: targetDepartment ?? this.targetDepartment,
      targetWardId: targetWardId ?? this.targetWardId,
      targetWardName: targetWardName ?? this.targetWardName,
      bedNumber: bedNumber ?? this.bedNumber,
      targetClinicId: targetClinicId ?? this.targetClinicId,
      targetClinicName: targetClinicName ?? this.targetClinicName,
      followUpDate: followUpDate ?? this.followUpDate,
      transferReason: transferReason ?? this.transferReason,
      instructions: instructions ?? this.instructions,
      dischargeSummary: dischargeSummary ?? this.dischargeSummary,
      linkedEncounterId: linkedEncounterId ?? this.linkedEncounterId,
      takeHomeMedications: takeHomeMedications ?? this.takeHomeMedications,
      checklistItems: checklistItems ?? this.checklistItems,
      executedById: executedById ?? this.executedById,
      executedAt: executedAt ?? this.executedAt,
      receivingFacility: receivingFacility ?? this.receivingFacility,
      transportMode: transportMode ?? this.transportMode,
      escortPersonnel: escortPersonnel ?? this.escortPersonnel,
      enRouteSupport: enRouteSupport ?? this.enRouteSupport,
      receivingPhysician: receivingPhysician ?? this.receivingPhysician,
      receivingContact: receivingContact ?? this.receivingContact,
      dispatchedById: dispatchedById ?? this.dispatchedById,
      dispatchedAt: dispatchedAt ?? this.dispatchedAt,
      execution: execution ?? this.execution,
      viaTheatre: viaTheatre ?? this.viaTheatre,
    );
  }

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'disposition': disposition.name,
      'conditionAtDisposition': conditionAtDisposition,
      'isDaycare': isDaycare,
      'isImmediate': isImmediate,
      'scheduledDate': AppDateTimeUtils.toUtcIso(scheduledDate),
      'targetDepartment': targetDepartment,
      'targetWardId': targetWardId,
      'targetWardName': targetWardName,
      'bedNumber': bedNumber,
      'targetClinicId': targetClinicId,
      'targetClinicName': targetClinicName,
      'followUpDate': AppDateTimeUtils.toUtcIso(followUpDate),
      'transferReason': transferReason,
      'instructions': instructions,
      'dischargeSummary': dischargeSummary,
      'linkedEncounterId': linkedEncounterId,
      'takeHomeMedications': takeHomeMedications,
      'checklistItems': checklistItems,
      'executedById': executedById,
      'executedAt': AppDateTimeUtils.toUtcIso(executedAt),
      'receivingFacility': receivingFacility,
      'transportMode': transportMode,
      'escortPersonnel': escortPersonnel,
      'enRouteSupport': enRouteSupport,
      'receivingPhysician': receivingPhysician,
      'receivingContact': receivingContact,
      'viaTheatre': viaTheatre,
      'dispatchedById': dispatchedById,
      'dispatchedAt': AppDateTimeUtils.toUtcIso(dispatchedAt),
      'execution': execution?.toMap(),
    };
  }

  factory DispositionActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    final rawDisp = map['disposition'] ?? map['dispositionType'] ?? map['dischargeType'];
    final disp = EncounterDisposition.fromString(rawDisp?.toString()) ?? EncounterDisposition.dischargeHome;

    return DispositionActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      requestedById: map['requestedById'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'ordered',
      disposition: disp,
      conditionAtDisposition: map['conditionAtDisposition'],
      isDaycare: map['isDaycare'] == true,
      isImmediate: map['isImmediate'] != false,
      scheduledDate: AppDateTimeUtils.parseToLocal(map['scheduledDate']),
      targetDepartment: map['targetDepartment'],
      targetWardId: map['targetWardId'] ?? map['wardNumber'],
      // A referral's hospital used to be kept as destination; it is no ward.
      targetWardName: map['targetWardName'] ??
          (disp == EncounterDisposition.referToHospital ? null : map['destination']),
      bedNumber: map['bedNumber'],
      targetClinicId: map['targetClinicId'] ?? map['clinicId'],
      targetClinicName: map['targetClinicName'] ?? map['clinicName'],
      followUpDate: AppDateTimeUtils.parseToLocal(map['followUpDate']),
      transferReason: map['transferReason'],
      instructions: map['instructions'] ?? map['dischargeInstructions'],
      dischargeSummary: map['dischargeSummary'],
      linkedEncounterId: map['linkedEncounterId'] ?? map['followUpEncounterId'],
      takeHomeMedications: map['takeHomeMedications'] != null
          ? List<String>.from(map['takeHomeMedications'])
          : null,
      checklistItems: map['checklistItems'] != null
          ? List<String>.from(map['checklistItems'])
          : null,
      executedById: map['executedById'],
      executedAt: AppDateTimeUtils.parseToLocal(map['executedAt']),
      receivingFacility: map['receivingFacility'] ??
          (disp == EncounterDisposition.referToHospital ? map['destination'] : null),
      transportMode: map['transportMode'],
      escortPersonnel: map['escortPersonnel'],
      enRouteSupport: map['enRouteSupport'],
      receivingPhysician: map['receivingPhysician'],
      receivingContact: map['receivingContact'],
      viaTheatre: map['viaTheatre'] == true,
      dispatchedById: map['dispatchedById'],
      dispatchedAt: AppDateTimeUtils.parseToLocal(map['dispatchedAt']),
      execution: map['execution'] is Map
          ? DispositionExecution.fromMap(
              Map<String, dynamic>.from(map['execution'] as Map),
            )
          : null,
    );
  }
}

// Dynamic Action Parser helper function for map entries
ClinicalAction parseClinicalActionFromMap(
  Map<String, dynamic> map, {
  String? docId,
  String? categoryName,
}) {
  final cat = ActionCategory.fromString(categoryName ?? map['actionCategory']);
  final ClinicalAction action = switch (cat) {
    ActionCategory.laboratory => LabActionOrder.fromMap(map, docId: docId),
    ActionCategory.radiology => RadiologyActionOrder.fromMap(map, docId: docId),
    ActionCategory.medication => MedicationActionOrder.fromMap(map, docId: docId),
    ActionCategory.procedure => ProcedureActionOrder.fromMap(map, docId: docId),
    ActionCategory.bedsideIntervention => BedsideActionOrder.fromMap(map, docId: docId),
    ActionCategory.consultation => ConsultationActionOrder.fromMap(map, docId: docId),
    ActionCategory.surgery => SurgeryActionOrder.fromMap(map, docId: docId),
    ActionCategory.monitoring => MonitoringActionOrder.fromMap(map, docId: docId),
    ActionCategory.nursingInstruction =>
      NursingInstructionActionOrder.fromMap(map, docId: docId),
    ActionCategory.followUp => FollowUpActionOrder.fromMap(map, docId: docId),
    ActionCategory.referral => ReferralActionOrder.fromMap(map, docId: docId),
    ActionCategory.disposition => DispositionActionOrder.fromMap(map, docId: docId),
  };
  // Every category is acknowledged alike, so it is read here once rather
  // than by each order's own fromMap.
  action._acknowledgement = OrderAcknowledgement.fromMap(map);
  action._holdUntil = map['holdUntil']?.toString();
  action._releaseStatus = map['releaseStatus']?.toString();
  action._releaseOn = map['releaseOn']?.toString();
  action._releasedAt = AppDateTimeUtils.parseToLocal(map['releasedAt']);
  action._dueFrom = AppDateTimeUtils.parseToLocal(map['dueFrom']);
  action._verbal = VerbalOrder.fromMap(map);
  action._protocol = ProtocolOrder.fromMap(map);
  action._discontinueReason = map['discontinueReason']?.toString();
  action._cancelReason = map['cancelReason']?.toString();
  return action;
}
