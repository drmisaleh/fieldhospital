import '../../app/utils/app_datetime_utils.dart';
import 'patient.dart';

/// Where an unknown patient's identification stands (patients.identity_status,
/// 20261226200000). Null on a patient registered by name.
enum PatientIdentityStatus {
  unidentified('unidentified', 'Unidentified'),
  suspected('suspected', 'Possible match'),
  verificationPending('verification_pending', 'Awaiting second check'),
  confirmed('confirmed', 'Identified'),
  disputed('disputed', 'Identity disputed');

  const PatientIdentityStatus(this.wire, this.label);
  final String wire;
  final String label;

  static PatientIdentityStatus? fromWire(Object? value) {
    for (final s in values) {
      if (s.wire == value) return s;
    }
    return null;
  }
}

/// How a proposed identity is known.
enum IdentitySource {
  patient('patient', 'The patient said so'),
  relative('relative', 'A relative or companion'),
  document('document', 'An ID document'),
  authority('authority', 'Police, a tracing service or another authority'),
  other('other', 'Other');

  const IdentitySource(this.wire, this.label);
  final String wire;
  final String label;

  static IdentitySource fromWire(Object? value) =>
      values.firstWhere((s) => s.wire == value, orElse: () => IdentitySource.other);
}

enum IdentityProposalStatus { pending, confirmed, rejected, withdrawn }

/// Who an unknown patient is said to be, waiting for (or past) a second
/// person's check. Written only by the identification functions.
class PatientIdentityProposal {
  final String id;
  final String patientId;
  final String name;
  final DateTime dateOfBirth;
  final bool dobIsEstimated;
  final Gender gender;
  final String? nationalId;
  final List<String> phoneNumbers;
  final IdentitySource source;
  final String evidence;
  final IdentityProposalStatus status;
  final String proposedBy;
  final String proposedByName;
  final DateTime proposedAt;
  final String? decidedByName;
  final DateTime? decidedAt;
  final String? decisionNote;

  const PatientIdentityProposal({
    required this.id,
    required this.patientId,
    required this.name,
    required this.dateOfBirth,
    required this.dobIsEstimated,
    required this.gender,
    this.nationalId,
    this.phoneNumbers = const [],
    required this.source,
    required this.evidence,
    this.status = IdentityProposalStatus.pending,
    required this.proposedBy,
    required this.proposedByName,
    required this.proposedAt,
    this.decidedByName,
    this.decidedAt,
    this.decisionNote,
  });

  bool get isPending => status == IdentityProposalStatus.pending;

  PatientIdentityProposal copyWith({
    IdentityProposalStatus? status,
    String? decidedByName,
    DateTime? decidedAt,
    String? decisionNote,
  }) =>
      PatientIdentityProposal(
        id: id,
        patientId: patientId,
        name: name,
        dateOfBirth: dateOfBirth,
        dobIsEstimated: dobIsEstimated,
        gender: gender,
        nationalId: nationalId,
        phoneNumbers: phoneNumbers,
        source: source,
        evidence: evidence,
        status: status ?? this.status,
        proposedBy: proposedBy,
        proposedByName: proposedByName,
        proposedAt: proposedAt,
        decidedByName: decidedByName ?? this.decidedByName,
        decidedAt: decidedAt ?? this.decidedAt,
        decisionNote: decisionNote ?? this.decisionNote,
      );

  /// Reads a row in either key style (snake from the table, camel from the
  /// service's model map).
  factory PatientIdentityProposal.fromMap(Map<String, dynamic> m) {
    T? pick<T>(String camel, String snake) => (m[camel] ?? m[snake]) as T?;
    return PatientIdentityProposal(
      id: m['id'] as String,
      patientId: pick<String>('patientId', 'patient_id')!,
      name: m['name'] as String,
      dateOfBirth: AppDateTimeUtils.parseDateOnlyRequired(pick('dateOfBirth', 'date_of_birth')),
      dobIsEstimated: pick<bool>('dobIsEstimated', 'dob_is_estimated') ?? false,
      gender: Gender.fromString(m['gender'] as String? ?? 'other'),
      nationalId: pick<String>('nationalId', 'national_id'),
      phoneNumbers: List<String>.from(pick<List>('phoneNumbers', 'phone_numbers') ?? const []),
      source: IdentitySource.fromWire(m['source']),
      evidence: m['evidence'] as String? ?? '',
      status: IdentityProposalStatus.values.firstWhere(
        (s) => s.name == m['status'],
        orElse: () => IdentityProposalStatus.pending,
      ),
      proposedBy: pick<String>('proposedBy', 'proposed_by') ?? '',
      proposedByName: pick<String>('proposedByName', 'proposed_by_name') ?? '',
      proposedAt: AppDateTimeUtils.parseToLocalRequired(pick('proposedAt', 'proposed_at')),
      decidedByName: pick<String>('decidedByName', 'decided_by_name'),
      decidedAt: AppDateTimeUtils.parseToLocal(pick('decidedAt', 'decided_at')),
      decisionNote: pick<String>('decisionNote', 'decision_note'),
    );
  }
}

/// Whose a scanned or typed code is (find_patients_by_code, 20261228100000).
class PatientCodeMatch {
  final String patientId;

  /// mrn, retired_mrn, alias or casualty_tag.
  final String matchedBy;
  final String value;

  const PatientCodeMatch({required this.patientId, required this.matchedBy, required this.value});

  factory PatientCodeMatch.fromMap(Map<String, dynamic> m) => PatientCodeMatch(
        patientId: (m['patient_id'] ?? m['patientId']) as String,
        matchedBy: (m['matched_by'] ?? m['matchedBy']) as String,
        value: (m['matched_value'] ?? m['value'] ?? '') as String,
      );

  /// How the code led to the patient, for the person about to act on it.
  String get how => switch (matchedBy) {
        'mrn' => 'Their MRN',
        'retired_mrn' => 'An MRN from a record merged into this one',
        'alias' => 'The alias they were registered under',
        'casualty_tag' => 'A casualty tag on one of their visits',
        _ => matchedBy,
      };
}

/// An unknown patient and a record that may be the same person
/// (identity_candidates, 20261228200000).
class IdentityCandidate {
  final String id;
  final String unknownPatientId;
  final String candidatePatientId;

  /// duplicate_unknown (another unknown patient) or existing_record (a known
  /// record matching an identity entered for the unknown one).
  final String kind;
  final int score;
  final List<String> reasons;
  final String status;

  const IdentityCandidate({
    required this.id,
    required this.unknownPatientId,
    required this.candidatePatientId,
    required this.kind,
    required this.score,
    this.reasons = const [],
    this.status = 'open',
  });

  bool get isOpen => status == 'open';
  bool get isDuplicate => kind == 'duplicate_unknown';

  /// The other side of the pair, seen from [patientId].
  String otherThan(String patientId) =>
      unknownPatientId == patientId ? candidatePatientId : unknownPatientId;

  IdentityCandidate copyWith({String? status}) => IdentityCandidate(
        id: id,
        unknownPatientId: unknownPatientId,
        candidatePatientId: candidatePatientId,
        kind: kind,
        score: score,
        reasons: reasons,
        status: status ?? this.status,
      );

  factory IdentityCandidate.fromMap(Map<String, dynamic> m) => IdentityCandidate(
        id: m['id'] as String,
        unknownPatientId: (m['unknown_patient_id'] ?? m['unknownPatientId']) as String,
        candidatePatientId: (m['candidate_patient_id'] ?? m['candidatePatientId']) as String,
        kind: m['kind'] as String,
        score: (m['score'] as num?)?.toInt() ?? 0,
        reasons: List<String>.from((m['reasons'] as List?) ?? const []),
        status: (m['status'] as String?) ?? 'open',
      );
}

/// A merge and its ledger (patient_merges, 20261228400000): an
/// administrator can undo it while it is done.
class PatientMerge {
  final String id;
  final String sourcePatientId;
  final String targetPatientId;
  final String reason;
  final DateTime mergedAt;
  final String status;

  const PatientMerge({
    required this.id,
    required this.sourcePatientId,
    required this.targetPatientId,
    required this.reason,
    required this.mergedAt,
    this.status = 'done',
  });

  bool get isDone => status == 'done';

  factory PatientMerge.fromMap(Map<String, dynamic> m) => PatientMerge(
        id: m['id'] as String,
        sourcePatientId: (m['source_patient_id'] ?? m['sourcePatientId']) as String,
        targetPatientId: (m['target_patient_id'] ?? m['targetPatientId']) as String,
        reason: (m['reason'] as String?) ?? '',
        mergedAt: AppDateTimeUtils.parseToLocalRequired(m['merged_at'] ?? m['mergedAt']),
        status: (m['status'] as String?) ?? 'done',
      );
}
