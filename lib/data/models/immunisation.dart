import 'package:intl/intl.dart';

import '../../app/utils/app_datetime_utils.dart';

/// Where a recorded dose came from.
enum ImmunisationSource {
  /// Given here.
  given('given', 'Given here'),

  /// Given elsewhere, as the child's card or the parent says.
  reported('reported', 'From the card');

  const ImmunisationSource(this.wire, this.label);
  final String wire;
  final String label;

  static ImmunisationSource fromWire(Object? v) =>
      values.firstWhere((s) => s.wire == v?.toString(), orElse: () => given);
}

/// One vaccine dose a patient has had (immunisations, 20261129100000).
class Immunisation {
  final String id;
  final String patientId;
  final String? encounterId;

  /// The vaccine's code in [epiSchedule]: 'Penta', 'OPV', 'MR'...
  final String vaccine;

  /// Its number in the series; 0 for a birth dose.
  final int dose;
  final DateTime givenOn;
  final ImmunisationSource source;
  final String? batch;
  final String? notes;
  final String? recordedById;
  final String? recordedByName;
  final DateTime? createdAt;

  const Immunisation({
    required this.id,
    required this.patientId,
    this.encounterId,
    required this.vaccine,
    required this.dose,
    required this.givenOn,
    this.source = ImmunisationSource.given,
    this.batch,
    this.notes,
    this.recordedById,
    this.recordedByName,
    this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'patientId': patientId,
        'encounterId': encounterId,
        'vaccine': vaccine,
        'dose': dose,
        'givenOn': DateFormat('yyyy-MM-dd').format(givenOn),
        'source': source.wire,
        'batch': batch,
        'notes': notes,
        'recordedByName': recordedByName,
      };

  factory Immunisation.fromMap(Map<String, dynamic> map, {String? docId}) => Immunisation(
        id: docId ?? map['id']?.toString() ?? '',
        patientId: (map['patientId'] ?? map['patient_id']).toString(),
        encounterId: (map['encounterId'] ?? map['encounter_id'])?.toString(),
        vaccine: (map['vaccine'] ?? '').toString(),
        dose: ((map['dose'] ?? 1) as num).toInt(),
        givenOn: DateTime.parse((map['givenOn'] ?? map['given_on']).toString()),
        source: ImmunisationSource.fromWire(map['source']),
        batch: map['batch']?.toString(),
        notes: map['notes']?.toString(),
        recordedById: (map['recordedById'] ?? map['recorded_by_id'])?.toString(),
        recordedByName: (map['recordedByName'] ?? map['recorded_by_name'])?.toString(),
        createdAt: AppDateTimeUtils.parseToLocal(map['createdAt'] ?? map['created_at']),
      );
}

/// One dose of the childhood schedule, and the age it is due at.
class EpiDose {
  final String vaccine;
  final int dose;

  /// "Penta 1", "OPV 0 (birth)".
  final String label;

  /// Age it is due at, in days from birth.
  final int dueAtDays;

  /// "6 weeks", "9 months".
  final String dueAtLabel;

  const EpiDose(this.vaccine, this.dose, this.label, this.dueAtDays, this.dueAtLabel);

  /// As a clinic's vaccine_schedule keeps it.
  Map<String, dynamic> toMap() => {
        'vaccine': vaccine,
        'dose': dose,
        'label': label,
        'dueAtDays': dueAtDays,
        'dueAtLabel': dueAtLabel,
      };

  /// Null for an entry that names no vaccine or no age.
  static EpiDose? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final vaccine = raw['vaccine']?.toString().trim() ?? '';
    final days = raw['dueAtDays'];
    if (vaccine.isEmpty || days is! num) return null;
    final dose = raw['dose'] is num ? (raw['dose'] as num).toInt() : 1;
    return EpiDose(
      vaccine,
      dose,
      (raw['label']?.toString().trim().isNotEmpty ?? false) ? raw['label'].toString().trim() : '$vaccine $dose',
      days.toInt(),
      raw['dueAtLabel']?.toString() ?? '${days.toInt()} days',
    );
  }

  /// A clinic's schedule from its jsonb; null when it keeps none (the
  /// baseline), and unreadable entries left out.
  static List<EpiDose>? listFrom(Object? raw) {
    if (raw is! List) return null;
    return [for (final e in raw) ?fromMap(e)]..sort((a, b) => a.dueAtDays.compareTo(b.dueAtDays));
  }
}

/// The childhood schedule doses are checked against: the WHO EPI baseline
/// (BCG, OPV, hepatitis B at birth, pentavalent, PCV, rotavirus, IPV,
/// measles-rubella). Countries add to it and move doses; this is the common
/// core, kept here rather than per clinic until a programme needs its own.
const epiSchedule = <EpiDose>[
  EpiDose('BCG', 1, 'BCG', 0, 'birth'),
  EpiDose('OPV', 0, 'OPV 0 (birth)', 0, 'birth'),
  EpiDose('HepB', 0, 'Hepatitis B (birth)', 0, 'birth'),
  EpiDose('Penta', 1, 'Penta 1', 42, '6 weeks'),
  EpiDose('OPV', 1, 'OPV 1', 42, '6 weeks'),
  EpiDose('PCV', 1, 'PCV 1', 42, '6 weeks'),
  EpiDose('Rota', 1, 'Rota 1', 42, '6 weeks'),
  EpiDose('Penta', 2, 'Penta 2', 70, '10 weeks'),
  EpiDose('OPV', 2, 'OPV 2', 70, '10 weeks'),
  EpiDose('PCV', 2, 'PCV 2', 70, '10 weeks'),
  EpiDose('Rota', 2, 'Rota 2', 70, '10 weeks'),
  EpiDose('Penta', 3, 'Penta 3', 98, '14 weeks'),
  EpiDose('OPV', 3, 'OPV 3', 98, '14 weeks'),
  EpiDose('PCV', 3, 'PCV 3', 98, '14 weeks'),
  EpiDose('IPV', 1, 'IPV 1', 98, '14 weeks'),
  EpiDose('MR', 1, 'Measles-rubella 1', 274, '9 months'),
  EpiDose('MR', 2, 'Measles-rubella 2', 456, '15 months'),
];
