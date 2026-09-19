import 'clinical_service.dart';
import 'patient.dart';

enum MciAgeBand {
  infant(0, 'Infant (<1y)'),
  child(6, 'Child (1-12y)'),
  adolescent(14, 'Adolescent (13-17y)'),
  adult(30, 'Adult (18-64y)'),
  elderly(70, 'Elderly (65y+)');

  final int approximateAge;
  final String displayName;
  const MciAgeBand(this.approximateAge, this.displayName);
}

class AnatomicalInjury {
  final String bodyRegion;
  final bool isPosterior;
  final String finding;

  const AnatomicalInjury({
    required this.bodyRegion,
    this.isPosterior = false,
    required this.finding,
  });

  @override
  String toString() => '$bodyRegion${isPosterior ? " (Back)" : ""}: $finding';

  Map<String, dynamic> toMap() => {
        'bodyRegion': bodyRegion,
        'isPosterior': isPosterior,
        'finding': finding,
      };

  factory AnatomicalInjury.fromMap(Map<String, dynamic> map) => AnatomicalInjury(
        bodyRegion: map['bodyRegion'] ?? '',
        isPosterior: map['isPosterior'] ?? false,
        finding: map['finding'] ?? '',
      );
}

class MciIntakeDraft {
  final String? incidentId;
  final String? eventId;
  final String? tag;
  final Gender gender;
  final MciAgeBand ageBand;
  final int? explicitAge;
  final String? unidentifiedLabel;
  final ErTriageLevel triageLevel;
  final String? chiefComplaint;
  final int? systolic;
  final int? diastolic;
  final int? heartRate;
  final int? respiratoryRate;
  final int? spo2;
  final String? consciousLevel;
  final List<AnatomicalInjury> injuries;

  const MciIntakeDraft({
    this.incidentId,
    this.eventId,
    this.tag,
    this.gender = Gender.other,
    this.ageBand = MciAgeBand.adult,
    this.explicitAge,
    this.unidentifiedLabel,
    this.triageLevel = ErTriageLevel.immediate,
    this.chiefComplaint,
    this.systolic,
    this.diastolic,
    this.heartRate,
    this.respiratoryRate,
    this.spo2,
    this.consciousLevel,
    this.injuries = const [],
  });

  int get effectiveAge => explicitAge ?? ageBand.approximateAge;

  String get injuriesSummary =>
      injuries.map((i) => i.toString()).join('; ');

  MciIntakeDraft copyWith({
    String? incidentId,
    String? eventId,
    String? tag,
    Gender? gender,
    MciAgeBand? ageBand,
    int? explicitAge,
    String? unidentifiedLabel,
    ErTriageLevel? triageLevel,
    String? chiefComplaint,
    int? systolic,
    int? diastolic,
    int? heartRate,
    int? respiratoryRate,
    int? spo2,
    String? consciousLevel,
    List<AnatomicalInjury>? injuries,
  }) {
    return MciIntakeDraft(
      incidentId: incidentId ?? this.incidentId,
      eventId: eventId ?? this.eventId,
      tag: tag ?? this.tag,
      gender: gender ?? this.gender,
      ageBand: ageBand ?? this.ageBand,
      explicitAge: explicitAge ?? this.explicitAge,
      unidentifiedLabel: unidentifiedLabel ?? this.unidentifiedLabel,
      triageLevel: triageLevel ?? this.triageLevel,
      chiefComplaint: chiefComplaint ?? this.chiefComplaint,
      systolic: systolic ?? this.systolic,
      diastolic: diastolic ?? this.diastolic,
      heartRate: heartRate ?? this.heartRate,
      respiratoryRate: respiratoryRate ?? this.respiratoryRate,
      spo2: spo2 ?? this.spo2,
      consciousLevel: consciousLevel ?? this.consciousLevel,
      injuries: injuries ?? this.injuries,
    );
  }
}

class MciIntakeResult {
  final String patientId;
  final String encounterId;
  final String casualtyTag;

  const MciIntakeResult({
    required this.patientId,
    required this.encounterId,
    required this.casualtyTag,
  });

  factory MciIntakeResult.fromMap(Map<String, dynamic> map) {
    return MciIntakeResult(
      patientId: map['patient_id'] ?? map['patientId'] ?? '',
      encounterId: map['encounter_id'] ?? map['encounterId'] ?? '',
      casualtyTag: map['casualty_tag'] ?? map['casualtyTag'] ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
        'patient_id': patientId,
        'encounter_id': encounterId,
        'casualty_tag': casualtyTag,
      };
}
