import 'dart:convert';

import '../../app/utils/uuid_v4.dart';
import 'body_region.dart';
import 'clinical_service.dart';
import 'patient.dart';

/// set_encounter_injuries refused a list because it takes injuries off
/// that somebody else recorded, or after the assessment was signed, and no
/// reason was given (errcode TR001, 20261231600000). Save again with one.
class InjuryRemovalNeedsReason implements Exception {
  final String message;

  const InjuryRemovalNeedsReason(this.message);

  @override
  String toString() => message;
}

enum MciAgeBand {
  infant(0, 'Infant (<1y)'),
  child(6, 'Child (1-12y)'),
  adolescent(14, 'Adolescent (13-17y)'),
  adult(30, 'Adult (18-64y)'),
  elderly(70, 'Elderly (65y+)');

  final int approximateAge;
  final String displayName;
  const MciAgeBand(this.approximateAge, this.displayName);

  /// The band a known age falls in. Boundaries match the display names.
  static MciAgeBand forAge(int years) {
    if (years < 1) return MciAgeBand.infant;
    if (years <= 12) return MciAgeBand.child;
    if (years <= 17) return MciAgeBand.adolescent;
    if (years <= 64) return MciAgeBand.adult;
    return MciAgeBand.elderly;
  }
}

/// A mark on the body map.
///
/// Normalised to the figure's box — 0,0 is its top-left and 1,1 its
/// bottom-right — never device pixels or SVG units, so a stored mark
/// survives the figure being rescaled or redrawn.
class InjuryPoint {
  final double x;
  final double y;

  const InjuryPoint(this.x, this.y);

  Map<String, dynamic> toMap() => {'x': x, 'y': y};

  factory InjuryPoint.fromMap(Map<String, dynamic> map) => InjuryPoint(
        (map['x'] as num?)?.toDouble() ?? 0,
        (map['y'] as num?)?.toDouble() ?? 0,
      );

  @override
  bool operator ==(Object other) =>
      other is InjuryPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);
}

/// A shaded area — a burn, a degloved or raw patch.
///
/// [outline] is a simplified polygon in the same normalised coordinates as
/// [InjuryPoint]; it is deliberately not the raw stroke, which would grow
/// without bound. [coverage] is what each region contributes, keyed by
/// region code and valued 0..1, and is what a %TBSA calculation reads.
class InjuryArea {
  final List<InjuryPoint> outline;
  final Map<String, double> coverage;

  const InjuryArea({this.outline = const [], this.coverage = const {}});

  Map<String, dynamic> toMap() => {
        'outline': outline.map((p) => p.toMap()).toList(),
        'coverage': coverage,
      };

  factory InjuryArea.fromMap(Map<String, dynamic> map) => InjuryArea(
        outline: (map['outline'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => InjuryPoint.fromMap(Map<String, dynamic>.from(e)))
            .toList(),
        coverage: {
          for (final e in (map['coverage'] as Map? ?? const {}).entries)
            e.key.toString(): (e.value as num).toDouble(),
        },
      );

  bool get isEmpty => outline.isEmpty && coverage.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is InjuryArea &&
      _listEquals(other.outline, outline) &&
      _mapEquals(other.coverage, coverage);

  @override
  int get hashCode => Object.hash(
        Object.hashAll(outline),
        Object.hashAllUnordered(coverage.entries.map((e) => (e.key, e.value))),
      );
}

bool _listEquals(List<InjuryPoint> a, List<InjuryPoint> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _mapEquals(Map<String, double> a, Map<String, double> b) {
  if (a.length != b.length) return false;
  for (final e in a.entries) {
    if (b[e.key] != e.value) return false;
  }
  return true;
}

class AnatomicalInjury {
  /// The injuries row's id (20261231600000), made by the app when the
  /// injury is first marked, so the list a screen sends names the rows it
  /// means. Null only on an injury read from a list written before rows
  /// existed; [withId] gives it one before it is saved.
  final String? id;

  /// Stable region code, e.g. 'anterior.shoulder.right'. See [BodyRegions].
  ///
  /// A coarse zone from rapid intake or a fine region from detailed
  /// documentation; both are valid. Null only for legacy records whose free
  /// text could not be resolved to a region.
  final String? regionCode;

  /// The region as originally recorded. Retained so a legacy row that never
  /// mapped to a code still reads correctly, and so nothing is lost.
  final String bodyRegion;

  final bool isPosterior;
  final String finding;

  /// Where on the figure, when somebody had time to be precise.
  final InjuryPoint? point;

  /// The extent of a burn or raw area, when one was shaded.
  final InjuryArea? area;

  const AnatomicalInjury({
    this.id,
    required this.bodyRegion,
    this.regionCode,
    this.isPosterior = false,
    required this.finding,
    this.point,
    this.area,
  });

  /// Records an injury against a known region, keeping the code, the display
  /// name and the view consistent with one another.
  factory AnatomicalInjury.at(
    BodyRegion region, {
    required String finding,
    InjuryPoint? point,
    InjuryArea? area,
  }) =>
      AnatomicalInjury(
        id: newUuidV4(),
        bodyRegion: region.displayName,
        regionCode: region.code,
        isPosterior: region.isPosterior,
        finding: finding,
        point: point,
        area: area,
      );

  /// This injury with [newId], or itself when it already has one.
  AnatomicalInjury withId(String newId) => id != null
      ? this
      : AnatomicalInjury(
          id: newId,
          bodyRegion: bodyRegion,
          regionCode: regionCode,
          isPosterior: isPosterior,
          finding: finding,
          point: point,
          area: area,
        );

  /// The catalogue entry for [regionCode], or null if there isn't one.
  BodyRegion? get region => BodyRegions.byCode(regionCode);

  /// The coarse zone this rolls up to, for grouping and for %TBSA.
  BodyRegion? get zone =>
      regionCode == null ? null : BodyRegions.zoneOf(regionCode!);

  /// Prefers the catalogue's wording, so renaming a region reaches records
  /// already stored against its code.
  String get regionLabel => region?.displayName ?? bodyRegion;

  /// How this reads on screen and in a summary line.
  String get label =>
      '$regionLabel${isPosterior ? " (Back)" : ""}: $finding';

  @override
  String toString() => label;

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'bodyRegion': bodyRegion,
        if (regionCode != null) 'regionCode': regionCode,
        'isPosterior': isPosterior,
        'finding': finding,
        if (point != null) 'point': point!.toMap(),
        if (area != null) 'area': area!.toMap(),
      };

  factory AnatomicalInjury.fromMap(Map<String, dynamic> map) {
    final stored = map['regionCode'] ?? map['region_code'];
    final bodyRegion = map['bodyRegion'] ?? map['body_region'] ?? '';
    // A row written before codes existed still resolves, so nothing has to
    // wait on the backfill.
    final code = stored ?? BodyRegions.fromLegacyName(bodyRegion)?.code;
    final point = map['point'];
    final area = map['area'];
    return AnatomicalInjury(
      id: map['id']?.toString(),
      bodyRegion: bodyRegion,
      regionCode: code,
      isPosterior: map['isPosterior'] ?? map['is_posterior'] ?? false,
      finding: map['finding'] ?? '',
      point: point is Map
          ? InjuryPoint.fromMap(Map<String, dynamic>.from(point))
          : null,
      area: area is Map
          ? InjuryArea.fromMap(Map<String, dynamic>.from(area))
          : null,
    );
  }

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
        // 'General' never named a region, so it resolves to no code.
        injuries.add(AnatomicalInjury(bodyRegion: 'General', finding: trimmed));
        continue;
      }
      final region = trimmed.substring(0, colon).trim();
      final back = RegExp(r'\(back\)', caseSensitive: false);
      final name = region.replaceAll(back, '').trim();
      injuries.add(AnatomicalInjury(
        bodyRegion: name,
        regionCode: BodyRegions.fromLegacyName(name)?.code,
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
      other.regionCode == regionCode &&
      other.isPosterior == isPosterior &&
      other.finding == finding &&
      other.point == point &&
      other.area == area;

  @override
  int get hashCode =>
      Object.hash(bodyRegion, regionCode, isPosterior, finding, point, area);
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

  /// The never-reused alias the casualty was registered under ("UNKNOWN 0154").
  final String? alias;

  const MciIntakeResult({
    required this.patientId,
    required this.encounterId,
    required this.casualtyTag,
    this.alias,
  });

  factory MciIntakeResult.fromMap(Map<String, dynamic> map) {
    return MciIntakeResult(
      patientId: map['patient_id'] ?? map['patientId'] ?? '',
      encounterId: map['encounter_id'] ?? map['encounterId'] ?? '',
      casualtyTag: map['casualty_tag'] ?? map['casualtyTag'] ?? '',
      alias: map['alias'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'patient_id': patientId,
        'encounter_id': encounterId,
        'casualty_tag': casualtyTag,
        if (alias != null) 'alias': alias,
      };
}
