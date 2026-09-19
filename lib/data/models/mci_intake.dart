import 'dart:convert';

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

  /// How this reads on screen and in a summary line.
  String get label => '$bodyRegion${isPosterior ? " (Back)" : ""}: $finding';

  @override
  String toString() => label;

  Map<String, dynamic> toMap() => {
        'bodyRegion': bodyRegion,
        'isPosterior': isPosterior,
        'finding': finding,
      };

  factory AnatomicalInjury.fromMap(Map<String, dynamic> map) => AnatomicalInjury(
        bodyRegion: map['bodyRegion'] ?? map['body_region'] ?? '',
        isPosterior: map['isPosterior'] ?? map['is_posterior'] ?? false,
        finding: map['finding'] ?? '',
      );

  /// Encodes a list for the encounters.anatomical_injuries jsonb column.
  static List<Map<String, dynamic>> toWire(List<AnatomicalInjury> injuries) =>
      injuries.map((i) => i.toMap()).toList();

  /// Decodes that column. Accepts a decoded list or the raw JSON string some
  /// drivers hand back, and returns null when the column was never written —
  /// which is what distinguishes "not recorded" from "recorded as none".
  static List<AnatomicalInjury>? parseNullableList(dynamic value) {
    if (value == null) return null;
    final raw = value is String
        ? (value.trim().isEmpty ? null : jsonDecode(value))
        : value;
    if (raw is! List) return null;
    return raw
        .whereType<Map>()
        .map((e) => AnatomicalInjury.fromMap(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Pulls injuries out of the legacy '[Injuries: Region: Finding; ...]'
  /// text that used to be packed into encounters.referral_source.
  ///
  /// Kept only to read rows written before the anatomical_injuries column
  /// existed. Nothing writes this format any more; see [toWire].
  static List<AnatomicalInjury> parseLegacyReferralSource(String? referral) {
    if (referral == null) return const [];
    // Only the labelled form: a bare bracket was never an injury blob, and
    // reading one as such would fabricate findings out of a referral value
    // like 'Clinic [North]'.
    final match = RegExp(r'\[Injuries:([^\]]*)\]').firstMatch(referral);
    if (match == null) return const [];
    final body = match.group(1)!;
    final injuries = <AnatomicalInjury>[];
    for (final part in body.split(';')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final colon = trimmed.indexOf(':');
      if (colon <= 0) {
        injuries.add(AnatomicalInjury(bodyRegion: 'General', finding: trimmed));
        continue;
      }
      final region = trimmed.substring(0, colon).trim();
      final back = RegExp(r'\(back\)', caseSensitive: false);
      injuries.add(AnatomicalInjury(
        bodyRegion: region.replaceAll(back, '').trim(),
        isPosterior: back.hasMatch(region),
        finding: trimmed.substring(colon + 1).trim(),
      ));
    }
    return injuries;
  }

  /// Strips the legacy injury bracket out of a referral source, leaving the
  /// chief complaint or real referral value that was packed alongside it.
  static String? stripLegacyInjuries(String? referral) {
    if (referral == null) return null;
    final cleaned = referral
        .replaceAll(RegExp(r'\s*\[Injuries:[^\]]*\]'), '')
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  @override
  bool operator ==(Object other) =>
      other is AnatomicalInjury &&
      other.bodyRegion == bodyRegion &&
      other.isPosterior == isPosterior &&
      other.finding == finding;

  @override
  int get hashCode => Object.hash(bodyRegion, isPosterior, finding);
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
