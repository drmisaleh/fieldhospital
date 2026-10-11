import 'package:flutter/material.dart';

import '../../app/utils/app_datetime_utils.dart';

/// Where the lab test is processed.
enum LabProcessingType {
  inHouse('in_house', 'In-House'),
  sendOut('send_out', 'Send-Out (External Lab)'),
  pointOfCare('point_of_care', 'Point of Care');

  final String dbValue;
  final String label;

  const LabProcessingType(this.dbValue, this.label);

  bool get isSendOut => this == LabProcessingType.sendOut;
  bool get isInHouse => this == LabProcessingType.inHouse;
  bool get isPointOfCare => this == LabProcessingType.pointOfCare;

  static LabProcessingType fromDb(String? value) {
    if (value == null) return LabProcessingType.inHouse;
    for (final t in LabProcessingType.values) {
      if (t.dbValue == value || t.name == value) return t;
    }
    return LabProcessingType.inHouse;
  }
}

/// Clinical flags for laboratory results.
enum LabResultFlag {
  normal('normal', 'Normal', Color(0xFF10B981)),
  low('low', 'Low', Color(0xFF3B82F6)),
  high('high', 'High', Color(0xFFF59E0B)),
  criticalLow('critical_low', 'Critical Low', Color(0xFFEF4444)),
  criticalHigh('critical_high', 'Critical High', Color(0xFFDC2626)),
  abnormal('abnormal', 'Abnormal', Color(0xFFF97316));

  final String dbValue;
  final String label;
  final Color color;

  const LabResultFlag(this.dbValue, this.label, this.color);

  bool get isCritical =>
      this == LabResultFlag.criticalLow || this == LabResultFlag.criticalHigh;
  bool get isAbnormal => this != LabResultFlag.normal;

  static LabResultFlag fromDb(String? value) {
    if (value == null) return LabResultFlag.normal;
    for (final f in LabResultFlag.values) {
      if (f.dbValue == value || f.name == value) return f;
    }
    return LabResultFlag.normal;
  }
}

/// A number as the bench types it: "4.5", "4,5", "-3", or a bound - "<0.5",
/// ">500", "≤", "≥" - whose bound is what is judged. The server reads it the
/// same way (evaluate_lab_flag, 20261221200003), so a glucose of ">500" is
/// critical rather than filed with no number at all.
class LabNumber {
  LabNumber._();

  static final _pattern = RegExp(r'^\s*([<>]=?|≤|≥)?\s*(-?\d+(?:[.,]\d+)?)\s*$');

  /// The value [raw] stands for, or null when it is not a number.
  static double? parse(String raw) {
    final m = _pattern.firstMatch(raw);
    return m == null ? null : double.parse(m.group(2)!.replaceAll(',', '.'));
  }

  /// "N/A": the bench's word for a test it will not run.
  static bool isNotRun(String raw) {
    final t = raw.trim();
    return t == 'N/A' || t == 'NA';
  }

  /// Whether a numeric field may hold [raw]: nothing yet, N/A, or a number.
  static bool accepts(String raw) {
    final t = raw.trim();
    return t.isEmpty || isNotRun(t) || parse(t) != null;
  }

  /// What the bench is told when it typed something else.
  static String refusal(String name, String raw) =>
      '$name: "${raw.trim()}" is not a number. Use a point or a comma for decimals, '
      'and < or > for a value beyond the analyser\'s range.';
}

/// A reference range that applies to one age band, and optionally one sex.
///
/// The columns on [LabTestComponent] are the adult ranges; a band overrides
/// them for a patient whose age falls in [minAgeDays, maxAgeDays). A band
/// with a sex applies only to that sex and beats one without, so "child" and
/// "adolescent female" can coexist. The server picks the band the same way
/// (evaluate_lab_flag, 20261020100000) and keeps its own answer.
class LabReferenceRange {
  final String id;
  final String componentId;

  /// "Neonate", "Infant", "Child 1–12 y": what the form shows beside the range.
  final String label;
  final int minAgeDays;

  /// Exclusive; null means no upper bound.
  final int? maxAgeDays;

  /// 'male', 'female', or null for either.
  final String? sex;
  final double? low;
  final double? high;
  final double? criticalLow;
  final double? criticalHigh;

  const LabReferenceRange({
    required this.id,
    required this.componentId,
    required this.label,
    required this.minAgeDays,
    this.maxAgeDays,
    this.sex,
    this.low,
    this.high,
    this.criticalLow,
    this.criticalHigh,
  });

  bool appliesTo({String? gender, required int ageDays}) {
    if (ageDays < minAgeDays) return false;
    if (maxAgeDays != null && ageDays >= maxAgeDays!) return false;
    if (sex != null && sex!.toLowerCase() != gender?.toLowerCase()) return false;
    return true;
  }

  /// Narrower and sex-specific bands are more specific.
  int get specificity =>
      (sex == null ? 0 : 1000000000) - ((maxAgeDays ?? 100000) - minAgeDays);

  String get displayRange {
    if (low != null && high != null) return '$low - $high';
    if (low != null) return '≥ $low';
    if (high != null) return '≤ $high';
    return 'N/A';
  }

  LabReferenceRange copyWith({
    String? id,
    String? componentId,
    String? label,
    int? minAgeDays,
    int? maxAgeDays,
    bool clearMaxAge = false,
    String? sex,
    bool clearSex = false,
    double? low,
    double? high,
    double? criticalLow,
    double? criticalHigh,
  }) {
    return LabReferenceRange(
      id: id ?? this.id,
      componentId: componentId ?? this.componentId,
      label: label ?? this.label,
      minAgeDays: minAgeDays ?? this.minAgeDays,
      maxAgeDays: clearMaxAge ? null : (maxAgeDays ?? this.maxAgeDays),
      sex: clearSex ? null : (sex ?? this.sex),
      low: low ?? this.low,
      high: high ?? this.high,
      criticalLow: criticalLow ?? this.criticalLow,
      criticalHigh: criticalHigh ?? this.criticalHigh,
    );
  }

  factory LabReferenceRange.fromMap(Map<String, dynamic> map) => LabReferenceRange(
        id: map['id']?.toString() ?? '',
        componentId: map['component_id']?.toString() ?? '',
        label: map['label']?.toString() ?? '',
        minAgeDays: (map['min_age_days'] as num?)?.toInt() ?? 0,
        maxAgeDays: (map['max_age_days'] as num?)?.toInt(),
        sex: map['sex']?.toString(),
        low: (map['low'] as num?)?.toDouble(),
        high: (map['high'] as num?)?.toDouble(),
        criticalLow: (map['critical_low'] as num?)?.toDouble(),
        criticalHigh: (map['critical_high'] as num?)?.toDouble(),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'component_id': componentId,
        'label': label,
        'min_age_days': minAgeDays,
        'max_age_days': maxAgeDays,
        'sex': sex,
        'low': low,
        'high': high,
        'critical_low': criticalLow,
        'critical_high': criticalHigh,
      };

  /// "3 y", "28 d", "6 m": an age in days, for a band's bounds.
  static String describeAgeDays(int days) {
    if (days == 0) return 'birth';
    if (days % 365 == 0) return '${days ~/ 365} y';
    if (days % 30 == 0) return '${days ~/ 30} m';
    return '$days d';
  }
}

/// The range a value is judged against once the patient is known: a band's
/// when one applies, else the component's own, sex-specific if it has one.
class LabEffectiveRange {
  final double? low;
  final double? high;
  final double? criticalLow;
  final double? criticalHigh;

  /// The band's label, or null for the component's own range.
  final String? label;

  const LabEffectiveRange({this.low, this.high, this.criticalLow, this.criticalHigh, this.label});

  String get displayRange {
    if (low != null && high != null) return '$low - $high';
    if (low != null) return '≥ $low';
    if (high != null) return '≤ $high';
    return 'N/A';
  }
}

/// Specification of an individual measurable parameter/analyte within a lab test or panel.
class LabTestComponent {
  final String id;
  final String labTestId;
  final String code;
  final String name;
  final String? unit;
  final double? refRangeLow;
  final double? refRangeHigh;
  final String? refRangeText;
  final double? refMaleLow;
  final double? refMaleHigh;
  final double? refFemaleLow;
  final double? refFemaleHigh;
  final double? criticalLow;
  final double? criticalHigh;
  final String resultType;
  final List<String> options;

  /// For a component answered from [options]: the answers flagged abnormal,
  /// and those flagged critical, which raise the critical-result alert
  /// (20261221200003). A malaria film's "P. falciparum", a crossmatch's
  /// "Incompatible".
  final List<String> abnormalOptions;
  final List<String> criticalOptions;
  final int decimalPlaces;
  final int sortOrder;
  final bool isRequired;

  /// Age-band (and sex) overrides of the adult range; see [LabReferenceRange].
  final List<LabReferenceRange> ranges;

  const LabTestComponent({
    required this.id,
    required this.labTestId,
    required this.code,
    required this.name,
    this.unit,
    this.refRangeLow,
    this.refRangeHigh,
    this.refRangeText,
    this.refMaleLow,
    this.refMaleHigh,
    this.refFemaleLow,
    this.refFemaleHigh,
    this.criticalLow,
    this.criticalHigh,
    this.resultType = 'numeric',
    this.options = const [],
    this.abnormalOptions = const [],
    this.criticalOptions = const [],
    this.decimalPlaces = 1,
    this.sortOrder = 0,
    this.isRequired = true,
    this.ranges = const [],
  });

  /// The band for a patient of [ageDays] and [gender], if one applies: the
  /// most specific of those that do.
  LabReferenceRange? bandFor({String? gender, int? ageDays}) {
    if (ageDays == null) return null;
    LabReferenceRange? best;
    for (final r in ranges) {
      if (!r.appliesTo(gender: gender, ageDays: ageDays)) continue;
      if (best == null || r.specificity > best.specificity) best = r;
    }
    return best;
  }

  /// The range a value is judged against for this patient.
  LabEffectiveRange rangeFor({String? gender, int? ageDays}) {
    final band = bandFor(gender: gender, ageDays: ageDays);
    if (band != null) {
      return LabEffectiveRange(
        low: band.low,
        high: band.high,
        criticalLow: band.criticalLow ?? criticalLow,
        criticalHigh: band.criticalHigh ?? criticalHigh,
        label: band.label,
      );
    }
    final g = gender?.toLowerCase();
    if (g == 'male' && refMaleLow != null && refMaleHigh != null) {
      return LabEffectiveRange(low: refMaleLow, high: refMaleHigh, criticalLow: criticalLow, criticalHigh: criticalHigh);
    }
    if (g == 'female' && refFemaleLow != null && refFemaleHigh != null) {
      return LabEffectiveRange(low: refFemaleLow, high: refFemaleHigh, criticalLow: criticalLow, criticalHigh: criticalHigh);
    }
    return LabEffectiveRange(low: refRangeLow, high: refRangeHigh, criticalLow: criticalLow, criticalHigh: criticalHigh);
  }

  /// Evaluates an entered numeric value against the range that applies to
  /// the patient: an age band's where one does, else the sex's, else the
  /// standard one. Panic limits are checked first.
  LabResultFlag evaluateFlag(num? val, {String? gender, int? ageDays}) {
    if (val == null) return LabResultFlag.normal;
    final d = val.toDouble();
    final range = rangeFor(gender: gender, ageDays: ageDays);
    if (range.criticalLow != null && d <= range.criticalLow!) return LabResultFlag.criticalLow;
    if (range.criticalHigh != null && d >= range.criticalHigh!) return LabResultFlag.criticalHigh;
    if (range.low != null && d < range.low!) return LabResultFlag.low;
    if (range.high != null && d > range.high!) return LabResultFlag.high;
    return LabResultFlag.normal;
  }

  /// The flag [value] earns for this patient, as evaluate_lab_flag works it
  /// out (20261221200003): a number against the range that applies, an
  /// answer against [criticalOptions] and [abnormalOptions]. A critical
  /// answer is criticalHigh, the one critical that is not "low".
  LabResultFlag flagFor(String value, {String? gender, int? ageDays}) {
    final t = value.trim();
    if (resultType == LabResultTypes.numeric) {
      return evaluateFlag(LabNumber.parse(t), gender: gender, ageDays: ageDays);
    }
    final answer = t.toLowerCase();
    bool listed(List<String> answers) => answers.any((o) => o.trim().toLowerCase() == answer);
    if (listed(criticalOptions)) return LabResultFlag.criticalHigh;
    if (listed(abnormalOptions)) return LabResultFlag.abnormal;
    return LabResultFlag.normal;
  }

  String get displayRefRange {
    if (refRangeText != null && refRangeText!.isNotEmpty) {
      return refRangeText!;
    }
    if (refRangeLow != null && refRangeHigh != null) {
      final u = unit != null ? ' $unit' : '';
      return '$refRangeLow - $refRangeHigh$u';
    }
    if (refRangeLow != null) return '≥ $refRangeLow ${unit ?? ""}';
    if (refRangeHigh != null) return '≤ $refRangeHigh ${unit ?? ""}';
    return 'N/A';
  }

  LabTestComponent copyWith({
    String? id,
    String? labTestId,
    String? code,
    String? name,
    String? unit,
    double? refRangeLow,
    double? refRangeHigh,
    String? refRangeText,
    double? refMaleLow,
    double? refMaleHigh,
    double? refFemaleLow,
    double? refFemaleHigh,
    double? criticalLow,
    double? criticalHigh,
    String? resultType,
    List<String>? options,
    List<String>? abnormalOptions,
    List<String>? criticalOptions,
    int? decimalPlaces,
    int? sortOrder,
    bool? isRequired,
    List<LabReferenceRange>? ranges,
  }) {
    return LabTestComponent(
      id: id ?? this.id,
      labTestId: labTestId ?? this.labTestId,
      code: code ?? this.code,
      name: name ?? this.name,
      unit: unit ?? this.unit,
      refRangeLow: refRangeLow ?? this.refRangeLow,
      refRangeHigh: refRangeHigh ?? this.refRangeHigh,
      refRangeText: refRangeText ?? this.refRangeText,
      refMaleLow: refMaleLow ?? this.refMaleLow,
      refMaleHigh: refMaleHigh ?? this.refMaleHigh,
      refFemaleLow: refFemaleLow ?? this.refFemaleLow,
      refFemaleHigh: refFemaleHigh ?? this.refFemaleHigh,
      criticalLow: criticalLow ?? this.criticalLow,
      criticalHigh: criticalHigh ?? this.criticalHigh,
      resultType: resultType ?? this.resultType,
      options: options ?? this.options,
      abnormalOptions: abnormalOptions ?? this.abnormalOptions,
      criticalOptions: criticalOptions ?? this.criticalOptions,
      decimalPlaces: decimalPlaces ?? this.decimalPlaces,
      sortOrder: sortOrder ?? this.sortOrder,
      isRequired: isRequired ?? this.isRequired,
      ranges: ranges ?? this.ranges,
    );
  }

  factory LabTestComponent.fromMap(Map<String, dynamic> map) {
    return LabTestComponent(
      id: map['id']?.toString() ?? '',
      labTestId: map['lab_test_id']?.toString() ?? '',
      code: map['code']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      unit: map['unit']?.toString(),
      refRangeLow: (map['ref_range_low'] as num?)?.toDouble(),
      refRangeHigh: (map['ref_range_high'] as num?)?.toDouble(),
      refRangeText: map['ref_range_text']?.toString(),
      refMaleLow: (map['ref_male_low'] as num?)?.toDouble(),
      refMaleHigh: (map['ref_male_high'] as num?)?.toDouble(),
      refFemaleLow: (map['ref_female_low'] as num?)?.toDouble(),
      refFemaleHigh: (map['ref_female_high'] as num?)?.toDouble(),
      criticalLow: (map['critical_low'] as num?)?.toDouble(),
      criticalHigh: (map['critical_high'] as num?)?.toDouble(),
      resultType: map['result_type']?.toString() ?? 'numeric',
      options: (map['options'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      abnormalOptions: (map['abnormal_options'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      criticalOptions: (map['critical_options'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      decimalPlaces: (map['decimal_places'] as num?)?.toInt() ?? 1,
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      isRequired: map['is_required'] != false,
      ranges: [
        for (final r in (map['lab_component_ranges'] as List?) ?? const [])
          LabReferenceRange.fromMap(Map<String, dynamic>.from(r as Map)),
      ]..sort((a, b) => a.minAgeDays.compareTo(b.minAgeDays)),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'lab_test_id': labTestId,
      'code': code,
      'name': name,
      'unit': unit,
      'ref_range_low': refRangeLow,
      'ref_range_high': refRangeHigh,
      'ref_range_text': refRangeText,
      'ref_male_low': refMaleLow,
      'ref_male_high': refMaleHigh,
      'ref_female_low': refFemaleLow,
      'ref_female_high': refFemaleHigh,
      'critical_low': criticalLow,
      'critical_high': criticalHigh,
      'result_type': resultType,
      'options': options,
      'abnormal_options': abnormalOptions,
      'critical_options': criticalOptions,
      'decimal_places': decimalPlaces,
      'sort_order': sortOrder,
      'is_required': isRequired,
    };
  }
}

/// An orderable laboratory test or battery/panel.
/// The sections of the laboratory catalog.
///
/// A category is a `text` column on `lab_tests`, not an enum, so a facility's
/// data may hold a name that is not listed here; the editor keeps such a
/// value selectable rather than silently moving the test. New tests choose
/// from this list so that the ordering form, the flowsheet and the catalog
/// filter all group the same way.
class LabTestCategories {
  LabTestCategories._();

  static const hematology = 'Hematology';
  static const coagulation = 'Coagulation';
  static const chemistry = 'Chemistry';
  static const electrolytes = 'Electrolytes';
  static const endocrinology = 'Endocrinology';
  static const cardiacMarkers = 'Cardiac Markers';
  static const bloodGas = 'Blood Gas & Point of Care';
  static const urinalysis = 'Urinalysis';
  static const microbiology = 'Microbiology';
  static const serology = 'Serology & Immunology';
  static const parasitology = 'Parasitology';
  static const bloodBank = 'Blood Bank';
  static const bodyFluids = 'Body Fluids';
  static const pathology = 'Pathology';
  static const toxicology = 'Toxicology & Drug Levels';

  static const List<String> all = [
    hematology,
    coagulation,
    chemistry,
    electrolytes,
    endocrinology,
    cardiacMarkers,
    bloodGas,
    urinalysis,
    microbiology,
    serology,
    parasitology,
    bloodBank,
    bodyFluids,
    pathology,
    toxicology,
  ];

  /// [all], plus any name in [present] it does not know, in order of
  /// appearance, so an editor never offers fewer choices than the data has.
  static List<String> withExtras(Iterable<String> present) {
    final out = [...all];
    for (final c in present) {
      final trimmed = c.trim();
      if (trimmed.isEmpty) continue;
      if (!out.any((o) => o.toLowerCase() == trimmed.toLowerCase())) {
        out.add(trimmed);
      }
    }
    return out;
  }
}

/// How a component's value is entered: a number checked against a range,
/// free text, or one of a fixed set of options.
class LabResultTypes {
  LabResultTypes._();
  static const numeric = 'numeric';
  static const text = 'text';
  static const select = 'select';
  static const all = [numeric, text, select];
}

class LabTest {
  final String id;
  final String code;
  final String name;
  final String category;
  final String? subcategory;
  final String specimenType;
  final bool isActive;
  final LabProcessingType processingLocation;
  final String? sendOutFacility;
  final int turnaroundHours;
  final bool isPanel;
  final int sortOrder;
  final String? instructions;
  final List<LabTestComponent> components;

  /// The catalog test [orderedTest] refers to: by code or name, or a name
  /// that contains its code ("CBC with differential"). The lab form's rule,
  /// shared with batch entry so a value is saved against the same test
  /// whichever way it was entered.
  ///
  /// An exact code or name wins over a containing one, and among containing
  /// codes the longest wins: "CKMB" is CK-MB, not CK, and "GLUC_POC" is the
  /// glucometer, not the bench glucose, whatever order the catalog is in.
  static LabTest? forOrderedTest(String orderedTest, Iterable<LabTest> catalog) {
    final name = orderedTest.trim().toLowerCase();
    if (name.isEmpty) return null;
    LabTest? partial;
    for (final test in catalog) {
      final code = test.code.toLowerCase();
      if (code == name || test.name.toLowerCase() == name) return test;
      if (name.contains(code) && (partial == null || code.length > partial.code.length)) {
        partial = test;
      }
    }
    return partial;
  }

  /// What to call [orderedTest] on a screen: the catalog test's name when
  /// the order names one, else the text as it was ordered.
  static String labelFor(String orderedTest, Iterable<LabTest> catalog) =>
      forOrderedTest(orderedTest, catalog)?.name ?? orderedTest;

  /// "Hemoglobin (Hb)" reads as "Hb" on one line; a name without a
  /// bracketed short form is used whole.
  static String shortName(String name) {
    final m = RegExp(r'\(([^)]+)\)\s*$').firstMatch(name);
    return m?.group(1) ?? name;
  }

  /// "ALT: 42 U/L | AST: 38 U/L": the parameters as one line, for the
  /// request's plain-text values. Empty when nothing has been entered.
  /// The required parameters [valuesByCode] has no value for. Empty when the
  /// panel is fully entered, and for a panel with no required parameter.
  List<LabTestComponent> missingRequired(Map<String, String> valuesByCode) => [
        for (final c in components)
          if (c.isRequired && (valuesByCode[c.code] ?? '').trim().isEmpty) c,
      ];

  /// Whether [valuesByCode] begins this panel without finishing it: some
  /// parameter entered, a required one still missing.
  bool isBegunNotFinished(Map<String, String> valuesByCode) =>
      valuesByCode.values.any((v) => v.trim().isNotEmpty) &&
      missingRequired(valuesByCode).isNotEmpty;

  String summaryLine(Map<String, String> valuesByCode) {
    final parts = <String>[];
    for (final c in components) {
      final v = (valuesByCode[c.code] ?? '').trim();
      if (v.isEmpty) continue;
      final unit = c.unit == null || c.unit!.isEmpty || c.resultType != LabResultTypes.numeric
          ? ''
          : ' ${c.unit}';
      parts.add('${shortName(c.name)}: $v$unit');
    }
    return parts.join(' | ');
  }

  /// Reads a summary line back into values by parameter code: the reverse
  /// of [summaryLine], and lenient enough for the lines older versions of
  /// the form wrote ("Hb: 9.2 g/dL", "Diff: Neut: 60%, Lymp: 30%").
  ///
  /// A pair is matched to a parameter by its short name, its code, or its
  /// full name, ignoring case; a numeric parameter keeps the leading number
  /// ("250 x10³/µL" is 250), any other the whole text.
  Map<String, String> parseSummaryLine(String summary) {
    final out = <String, String>{};
    if (summary.trim().isEmpty || summary == 'N/A' || summary == 'NA') return out;
    for (final pair in summary.split(RegExp(r'[|,]'))) {
      final idx = pair.indexOf(':');
      if (idx <= 0) continue;
      final key = pair.substring(0, idx).trim().toLowerCase();
      final raw = pair.substring(idx + 1).trim();
      if (key.isEmpty || raw.isEmpty) continue;
      for (final c in components) {
        if (out.containsKey(c.code)) continue;
        final names = {c.code.toLowerCase(), c.name.toLowerCase(), shortName(c.name).toLowerCase()};
        if (!names.contains(key)) continue;
        if (c.resultType == LabResultTypes.numeric) {
          final number = RegExp(r'^-?\d+(\.\d+)?').firstMatch(raw)?.group(0);
          if (number != null) out[c.code] = number;
        } else {
          out[c.code] = raw;
        }
        break;
      }
    }
    return out;
  }

  /// Whether results for this test are entered one parameter at a time. A
  /// blood group keeps its text selector, because the blood bank reads
  /// that text.
  bool get entersByParameter => components.isNotEmpty && !isBloodGroupTest(code) && !isBloodGroupTest(name);

  /// Whether [orderedTest] is answered by one value, so the quick result
  /// dialog can take it. A panel is entered parameter by parameter in the
  /// lab form, which holds it open until every required one is in, and a
  /// blood group is recorded there as a determination. A test the catalog
  /// does not list takes one value in the form too; with no catalog loaded
  /// a panel cannot be told apart, so nothing qualifies.
  static bool takesOneValue(String orderedTest, Iterable<LabTest> catalog) {
    if (catalog.isEmpty || isBloodGroupTest(orderedTest)) return false;
    final match = forOrderedTest(orderedTest, catalog);
    if (match == null) return true;
    return match.components.length <= 1 &&
        !isBloodGroupTest(match.code) &&
        !isBloodGroupTest(match.name);
  }

  /// A blood grouping, recorded as a determination (record_blood_group).
  /// "ABO" is matched as a word: "metabolic" and "laboratory" contain it.
  /// So is the catalog code "ABORH", which order sets and the lab form's
  /// request mode order by.
  static bool isBloodGroupTest(String test) {
    final t = test.toLowerCase();
    return t.contains('blood group') || t.contains('blood type') || _abo.hasMatch(t);
  }

  static final _abo = RegExp(r'\babo(rh)?\b');

  const LabTest({
    required this.id,
    required this.code,
    required this.name,
    required this.category,
    this.subcategory,
    this.specimenType = 'Blood (EDTA)',
    this.isActive = true,
    this.processingLocation = LabProcessingType.inHouse,
    this.sendOutFacility,
    this.turnaroundHours = 2,
    this.isPanel = false,
    this.sortOrder = 0,
    this.instructions,
    this.components = const [],
  });

  bool get isSendOut => processingLocation.isSendOut;

  factory LabTest.fromMap(
    Map<String, dynamic> map, {
    List<LabTestComponent>? components,
  }) {
    return LabTest(
      id: map['id']?.toString() ?? '',
      code: map['code']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      category: map['category']?.toString() ?? '',
      subcategory: map['subcategory']?.toString(),
      specimenType: map['specimen_type']?.toString() ?? 'Blood (EDTA)',
      isActive: map['is_active'] != false,
      processingLocation: LabProcessingType.fromDb(map['processing_location']?.toString()),
      sendOutFacility: map['send_out_facility']?.toString(),
      turnaroundHours: (map['turnaround_hours'] as num?)?.toInt() ?? 2,
      isPanel: map['is_panel'] == true,
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      instructions: map['instructions']?.toString(),
      components: components ?? const [],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'code': code,
      'name': name,
      'category': category,
      'subcategory': subcategory,
      'specimen_type': specimenType,
      'is_active': isActive,
      'processing_location': processingLocation.dbValue,
      'send_out_facility': sendOutFacility,
      'turnaround_hours': turnaroundHours,
      'is_panel': isPanel,
      'sort_order': sortOrder,
      'instructions': instructions,
    };
  }

  LabTest copyWith({
    String? id,
    String? code,
    String? name,
    String? category,
    String? subcategory,
    String? specimenType,
    bool? isActive,
    LabProcessingType? processingLocation,
    String? sendOutFacility,
    int? turnaroundHours,
    bool? isPanel,
    int? sortOrder,
    String? instructions,
    List<LabTestComponent>? components,
  }) {
    return LabTest(
      id: id ?? this.id,
      code: code ?? this.code,
      name: name ?? this.name,
      category: category ?? this.category,
      subcategory: subcategory ?? this.subcategory,
      specimenType: specimenType ?? this.specimenType,
      isActive: isActive ?? this.isActive,
      processingLocation: processingLocation ?? this.processingLocation,
      sendOutFacility: sendOutFacility ?? this.sendOutFacility,
      turnaroundHours: turnaroundHours ?? this.turnaroundHours,
      isPanel: isPanel ?? this.isPanel,
      sortOrder: sortOrder ?? this.sortOrder,
      instructions: instructions ?? this.instructions,
      components: components ?? this.components,
    );
  }
}

/// An atomic measured patient laboratory observation/result.
class LabResult {
  final String id;
  final String actionId;
  final String patientId;
  final String encounterId;
  final String? componentId;
  final String componentCode;
  final String componentName;
  final String? unit;
  final double? numericValue;
  final String textValue;
  final double? refRangeLow;
  final double? refRangeHigh;
  final String? refRangeText;
  final LabResultFlag flag;
  final String? technicianNotes;
  /// 'final', or 'preliminary' for a value the bench has said may change.
  final String status;

  bool get isPreliminary => status == LabResult.preliminary;

  static const finalStatus = 'final';
  static const preliminary = 'preliminary';
  final String? reportedBy;
  final DateTime reportedAt;
  final DateTime createdAt;

  /// Whether this result was analyzed at an external facility or outside laboratory.
  final bool isExternal;

  /// The name or identifier of the external clinic, hospital, or reference laboratory.
  final String? externalFacility;

  /// The historical specimen draw / collection timestamp at the outside facility.
  final DateTime? externalCollectedAt;

  /// The earlier value of the same component on the same order that this
  /// one replaces, and - when the order had already been released - why
  /// (record_lab_results, 20261221200001). A result is never edited: a
  /// correction is a new one beside it.
  final String? supersedesId;
  final String? correctionReason;

  /// A critical value or a correction: on the chart at once, and confirmed
  /// afterwards by a second person in the laboratory (check_lab_results).
  final bool checkDue;
  final DateTime? checkedAt;
  final String? checkedByName;

  bool get isCorrection => correctionReason?.trim().isNotEmpty ?? false;
  bool get awaitsSecondCheck => checkDue && checkedAt == null;

  const LabResult({
    required this.id,
    required this.actionId,
    required this.patientId,
    required this.encounterId,
    this.componentId,
    required this.componentCode,
    required this.componentName,
    this.unit,
    this.numericValue,
    required this.textValue,
    this.refRangeLow,
    this.refRangeHigh,
    this.refRangeText,
    this.flag = LabResultFlag.normal,
    this.technicianNotes,
    this.status = 'final',
    this.reportedBy,
    required this.reportedAt,
    required this.createdAt,
    this.isExternal = false,
    this.externalFacility,
    this.externalCollectedAt,
    this.supersedesId,
    this.correctionReason,
    this.checkDue = false,
    this.checkedAt,
    this.checkedByName,
  });

  bool get isAbnormal => flag.isAbnormal;
  bool get isCritical => flag.isCritical;

  /// The flag as the chart says it. An answer flagged critical - a malaria
  /// film's "P. falciparum" - is filed as criticalHigh, but it is neither
  /// high nor low: it reads "Critical".
  String get flagLabel => _isAnswer && flag.isCritical ? 'Critical' : flag.label;

  /// An answer from a list rather than a number, though a number entered
  /// before 20261221200003 may be held only as text.
  bool get _isAnswer => numericValue == null && LabNumber.parse(textValue) == null;

  /// The mark before the flag: up or down for a number, "!" for an answer.
  String get flagArrow {
    if (_isAnswer && flag != LabResultFlag.normal) return '! ';
    return switch (flag) {
      LabResultFlag.low || LabResultFlag.criticalLow => '↓ ',
      LabResultFlag.high || LabResultFlag.criticalHigh => '↑ ',
      LabResultFlag.abnormal => '! ',
      LabResultFlag.normal => '',
    };
  }

  LabResult copyWith({
    String? id,
    String? actionId,
    String? patientId,
    String? encounterId,
    String? componentId,
    String? componentCode,
    String? componentName,
    String? unit,
    double? numericValue,
    String? textValue,
    double? refRangeLow,
    double? refRangeHigh,
    String? refRangeText,
    LabResultFlag? flag,
    String? technicianNotes,
    String? status,
    String? reportedBy,
    DateTime? reportedAt,
    DateTime? createdAt,
    bool? isExternal,
    String? externalFacility,
    DateTime? externalCollectedAt,
    String? supersedesId,
    String? correctionReason,
    bool? checkDue,
    DateTime? checkedAt,
    String? checkedByName,
  }) {
    return LabResult(
      id: id ?? this.id,
      actionId: actionId ?? this.actionId,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      componentId: componentId ?? this.componentId,
      componentCode: componentCode ?? this.componentCode,
      componentName: componentName ?? this.componentName,
      unit: unit ?? this.unit,
      numericValue: numericValue ?? this.numericValue,
      textValue: textValue ?? this.textValue,
      refRangeLow: refRangeLow ?? this.refRangeLow,
      refRangeHigh: refRangeHigh ?? this.refRangeHigh,
      refRangeText: refRangeText ?? this.refRangeText,
      flag: flag ?? this.flag,
      technicianNotes: technicianNotes ?? this.technicianNotes,
      status: status ?? this.status,
      reportedBy: reportedBy ?? this.reportedBy,
      reportedAt: reportedAt ?? this.reportedAt,
      createdAt: createdAt ?? this.createdAt,
      isExternal: isExternal ?? this.isExternal,
      externalFacility: externalFacility ?? this.externalFacility,
      externalCollectedAt: externalCollectedAt ?? this.externalCollectedAt,
      supersedesId: supersedesId ?? this.supersedesId,
      correctionReason: correctionReason ?? this.correctionReason,
      checkDue: checkDue ?? this.checkDue,
      checkedAt: checkedAt ?? this.checkedAt,
      checkedByName: checkedByName ?? this.checkedByName,
    );
  }

  /// [actionId]'s latest value of each component, in the order they were
  /// saved. Entering a result again adds new rows rather than replacing the
  /// old, and batch entry records one test of a request at a time, so the
  /// latest value of a component may come from a different entry than
  /// another's.
  static List<LabResult> latestFor(String actionId, Iterable<LabResult> results) {
    final latest = <String, LabResult>{};
    for (final r in results) {
      if (r.actionId != actionId) continue;
      final code = r.componentCode.toLowerCase();
      final held = latest[code];
      if (held == null || r.reportedAt.isAfter(held.reportedAt)) latest[code] = r;
    }
    return [
      for (final r in results)
        if (r.actionId == actionId && identical(latest[r.componentCode.toLowerCase()], r)) r,
    ];
  }

  /// Each order's latest value of each component, beside every result that
  /// belongs to no order. Saving an order again (a draft, more results, a
  /// correction) adds rows beside the old ones; without this one order
  /// reads as several draws on a flowsheet or a trend.
  static List<LabResult> latestPerOrder(Iterable<LabResult> results) {
    final unordered = <LabResult>[];
    final latest = <String, LabResult>{};
    for (final r in results) {
      if (r.actionId.isEmpty) {
        unordered.add(r);
        continue;
      }
      final key = '${r.actionId}|${r.componentCode.toLowerCase()}';
      final held = latest[key];
      if (held == null || r.reportedAt.isAfter(held.reportedAt)) latest[key] = r;
    }
    return [...unordered, ...latest.values];
  }

  /// The values [shown] replaced on its order, newest first, from
  /// [results]: one entry per value, so saving the same value again is no
  /// amendment, nor is a component first entered on a later save. Empty
  /// for a value never changed, and for a result that belongs to no order.
  static List<LabResult> replacedBy(LabResult shown, Iterable<LabResult> results) {
    if (shown.actionId.isEmpty) return const [];
    final code = shown.componentCode.toLowerCase();
    final saves = [
      for (final r in results)
        if (r.actionId == shown.actionId && r.componentCode.toLowerCase() == code) r,
    ]..sort((a, b) => a.reportedAt.compareTo(b.reportedAt));
    final out = <LabResult>[];
    for (final r in saves) {
      if (identical(r, shown)) break;
      if (out.isEmpty || !out.last.sameValueAs(r)) out.add(r);
    }
    while (out.isNotEmpty && out.last.sameValueAs(shown)) {
      out.removeLast();
    }
    return out.reversed.toList();
  }

  /// Whether [other] holds the same value: the number when both have one,
  /// else the text.
  bool sameValueAs(LabResult other) {
    if (numericValue != null && other.numericValue != null) {
      return numericValue == other.numericValue;
    }
    return textValue.trim() == other.textValue.trim();
  }

  factory LabResult.fromMap(Map<String, dynamic> map) {
    return LabResult(
      id: map['id']?.toString() ?? '',
      actionId: map['action_id']?.toString() ?? '',
      patientId: map['patient_id']?.toString() ?? '',
      encounterId: map['encounter_id']?.toString() ?? '',
      componentId: map['component_id']?.toString(),
      componentCode: map['component_code']?.toString() ?? '',
      componentName: map['component_name']?.toString() ?? '',
      unit: map['unit']?.toString(),
      numericValue: (map['numeric_value'] as num?)?.toDouble(),
      textValue: map['text_value']?.toString() ?? '',
      refRangeLow: (map['ref_range_low'] as num?)?.toDouble(),
      refRangeHigh: (map['ref_range_high'] as num?)?.toDouble(),
      refRangeText: map['ref_range_text']?.toString(),
      flag: LabResultFlag.fromDb(map['flag']?.toString()),
      technicianNotes: map['technician_notes']?.toString(),
      status: map['status']?.toString() ?? 'final',
      reportedBy: map['reported_by']?.toString(),
      reportedAt: DateTime.tryParse(map['reported_at']?.toString() ?? '') ?? DateTime.now(),
      createdAt: DateTime.tryParse(map['created_at']?.toString() ?? '') ?? DateTime.now(),
      isExternal: map['is_external'] == true || map['isExternal'] == true,
      externalFacility: map['external_facility']?.toString() ?? map['externalFacility']?.toString(),
      externalCollectedAt: AppDateTimeUtils.parseToLocal(
        map['external_collected_at'] ?? map['externalCollectedAt'],
      ),
      supersedesId: map['supersedes_id']?.toString(),
      correctionReason: map['correction_reason']?.toString(),
      checkDue: map['check_due'] == true,
      checkedAt: AppDateTimeUtils.parseToLocal(map['checked_at']),
      checkedByName: map['checked_by_name']?.toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'action_id': actionId,
      'patient_id': patientId,
      'encounter_id': encounterId,
      'component_id': componentId,
      'component_code': componentCode,
      'component_name': componentName,
      'unit': unit,
      'numeric_value': numericValue,
      'text_value': textValue,
      'ref_range_low': refRangeLow,
      'ref_range_high': refRangeHigh,
      'ref_range_text': refRangeText,
      'flag': flag.dbValue,
      'technician_notes': technicianNotes,
      'status': status,
      'reported_by': reportedBy,
      'reported_at': reportedAt.toUtc().toIso8601String(),
      'created_at': createdAt.toUtc().toIso8601String(),
      // Only an outside result names where it came from, so a bench save
      // writes exactly the columns it always has.
      if (isExternal) ...{
        'is_external': true,
        'external_facility': externalFacility,
        'external_collected_at': externalCollectedAt?.toUtc().toIso8601String(),
      },
    };
  }
}

/// Built-in fallback catalog of standard laboratory tests and parameter definitions.
class BuiltInLabCatalog {
  BuiltInLabCatalog._();

  static const List<LabTest> standard = [
    LabTest(
      id: 'lt_cbc',
      code: 'CBC',
      name: 'Complete Blood Count (CBC)',
      category: 'Hematology',
      subcategory: 'CBC',
      specimenType: 'EDTA Whole Blood',
      isActive: true,
      processingLocation: LabProcessingType.inHouse,
      isPanel: true,
      sortOrder: 10,
      components: [
        LabTestComponent(
          id: 'cmp_hb',
          labTestId: 'lt_cbc',
          code: 'hb',
          name: 'Hemoglobin (Hb)',
          unit: 'g/dL',
          refRangeLow: 12.0,
          refRangeHigh: 17.5,
          refMaleLow: 13.5,
          refMaleHigh: 17.5,
          refFemaleLow: 12.0,
          refFemaleHigh: 15.5,
          criticalLow: 7.0,
          criticalHigh: 20.0,
          sortOrder: 1,
        ),
        LabTestComponent(
          id: 'cmp_wbc',
          labTestId: 'lt_cbc',
          code: 'wbc',
          name: 'White Blood Cells (WBC)',
          unit: '10³/µL',
          refRangeLow: 4.5,
          refRangeHigh: 11.0,
          criticalLow: 2.0,
          criticalHigh: 30.0,
          sortOrder: 2,
        ),
        LabTestComponent(
          id: 'cmp_rbc',
          labTestId: 'lt_cbc',
          code: 'rbc',
          name: 'Red Blood Cells (RBC)',
          unit: '10⁶/µL',
          refRangeLow: 4.2,
          refRangeHigh: 5.9,
          refMaleLow: 4.7,
          refMaleHigh: 6.1,
          refFemaleLow: 4.2,
          refFemaleHigh: 5.4,
          sortOrder: 3,
        ),
        LabTestComponent(
          id: 'cmp_hct',
          labTestId: 'lt_cbc',
          code: 'hct',
          name: 'Hematocrit (Hct)',
          unit: '%',
          refRangeLow: 37.0,
          refRangeHigh: 52.0,
          refMaleLow: 42.0,
          refMaleHigh: 52.0,
          refFemaleLow: 37.0,
          refFemaleHigh: 47.0,
          criticalLow: 20.0,
          criticalHigh: 60.0,
          sortOrder: 4,
        ),
        LabTestComponent(
          id: 'cmp_plt',
          labTestId: 'lt_cbc',
          code: 'plt',
          name: 'Platelets (PLT)',
          unit: '10³/µL',
          refRangeLow: 150.0,
          refRangeHigh: 450.0,
          criticalLow: 50.0,
          criticalHigh: 1000.0,
          sortOrder: 5,
        ),
        LabTestComponent(
          id: 'cmp_mcv',
          labTestId: 'lt_cbc',
          code: 'mcv',
          name: 'Mean Corpuscular Vol (MCV)',
          unit: 'fL',
          refRangeLow: 80.0,
          refRangeHigh: 100.0,
          sortOrder: 6,
        ),
      ],
    ),
    LabTest(
      id: 'lt_lytes',
      code: 'LYTES',
      name: 'Electrolytes Panel',
      category: 'Electrolytes',
      subcategory: 'Electrolytes',
      specimenType: 'Serum / Plasma (Heparin)',
      isActive: true,
      processingLocation: LabProcessingType.inHouse,
      isPanel: true,
      sortOrder: 20,
      components: [
        LabTestComponent(
          id: 'cmp_na',
          labTestId: 'lt_lytes',
          code: 'na',
          name: 'Sodium (Na+)',
          unit: 'mmol/L',
          refRangeLow: 135.0,
          refRangeHigh: 145.0,
          criticalLow: 120.0,
          criticalHigh: 160.0,
          sortOrder: 1,
        ),
        LabTestComponent(
          id: 'cmp_k',
          labTestId: 'lt_lytes',
          code: 'k',
          name: 'Potassium (K+)',
          unit: 'mmol/L',
          refRangeLow: 3.5,
          refRangeHigh: 5.0,
          criticalLow: 2.8,
          criticalHigh: 6.2,
          decimalPlaces: 2,
          sortOrder: 2,
        ),
        LabTestComponent(
          id: 'cmp_cl',
          labTestId: 'lt_lytes',
          code: 'cl',
          name: 'Chloride (Cl-)',
          unit: 'mmol/L',
          refRangeLow: 96.0,
          refRangeHigh: 106.0,
          criticalLow: 80.0,
          criticalHigh: 125.0,
          sortOrder: 3,
        ),
        LabTestComponent(
          id: 'cmp_hco3',
          labTestId: 'lt_lytes',
          code: 'hco3',
          name: 'Bicarbonate (HCO3-)',
          unit: 'mmol/L',
          refRangeLow: 22.0,
          refRangeHigh: 29.0,
          criticalLow: 12.0,
          criticalHigh: 38.0,
          sortOrder: 4,
        ),
      ],
    ),
    LabTest(
      id: 'lt_rft',
      code: 'RFT',
      name: 'Renal Function Tests (RFT / BMP)',
      category: 'Chemistry',
      subcategory: 'Renal Function',
      specimenType: 'Serum (SST)',
      isActive: true,
      processingLocation: LabProcessingType.inHouse,
      isPanel: true,
      sortOrder: 30,
      components: [
        LabTestComponent(
          id: 'cmp_creat',
          labTestId: 'lt_rft',
          code: 'creatinine',
          name: 'Creatinine',
          unit: 'mg/dL',
          refRangeLow: 0.6,
          refRangeHigh: 1.2,
          refMaleLow: 0.7,
          refMaleHigh: 1.3,
          refFemaleLow: 0.6,
          refFemaleHigh: 1.1,
          criticalHigh: 5.0,
          sortOrder: 1,
        ),
        LabTestComponent(
          id: 'cmp_bun',
          labTestId: 'lt_rft',
          code: 'bun',
          name: 'BUN / Blood Urea',
          unit: 'mg/dL',
          refRangeLow: 7.0,
          refRangeHigh: 20.0,
          criticalHigh: 80.0,
          sortOrder: 2,
        ),
      ],
    ),
    LabTest(
      id: 'lt_lft',
      code: 'LFT',
      name: 'Liver Function Tests (LFT)',
      category: 'Chemistry',
      subcategory: 'Hepatic Function',
      specimenType: 'Serum (SST)',
      isActive: true,
      processingLocation: LabProcessingType.inHouse,
      isPanel: true,
      sortOrder: 40,
      components: [
        LabTestComponent(
          id: 'cmp_alt',
          labTestId: 'lt_lft',
          code: 'alt',
          name: 'ALT (SGPT)',
          unit: 'U/L',
          refRangeLow: 7.0,
          refRangeHigh: 56.0,
          sortOrder: 1,
        ),
        LabTestComponent(
          id: 'cmp_ast',
          labTestId: 'lt_lft',
          code: 'ast',
          name: 'AST (SGOT)',
          unit: 'U/L',
          refRangeLow: 10.0,
          refRangeHigh: 40.0,
          sortOrder: 2,
        ),
        LabTestComponent(
          id: 'cmp_tbili',
          labTestId: 'lt_lft',
          code: 'tbili',
          name: 'Total Bilirubin',
          unit: 'mg/dL',
          refRangeLow: 0.2,
          refRangeHigh: 1.2,
          criticalHigh: 15.0,
          sortOrder: 3,
        ),
      ],
    ),
    LabTest(
      id: 'lt_gluc',
      code: 'GLUC',
      name: 'Random Blood Sugar (RBS)',
      category: 'Chemistry',
      subcategory: 'Glucose',
      specimenType: 'Whole Blood / Fluoride',
      isActive: true,
      processingLocation: LabProcessingType.pointOfCare,
      isPanel: false,
      sortOrder: 50,
      components: [
        LabTestComponent(
          id: 'cmp_gluc',
          labTestId: 'lt_gluc',
          code: 'glucose',
          name: 'Glucose',
          unit: 'mg/dL',
          refRangeLow: 70.0,
          refRangeHigh: 140.0,
          criticalLow: 50.0,
          criticalHigh: 400.0,
          decimalPlaces: 0,
          sortOrder: 1,
        ),
      ],
    ),
    LabTest(
      id: 'lt_coag',
      code: 'COAG',
      name: 'Coagulation Profile (PT/INR, PTT)',
      category: 'Coagulation',
      subcategory: 'Hemostasis',
      specimenType: 'Sodium Citrate (Blue Top)',
      isActive: true,
      processingLocation: LabProcessingType.inHouse,
      isPanel: true,
      sortOrder: 60,
      components: [
        LabTestComponent(
          id: 'cmp_pt',
          labTestId: 'lt_coag',
          code: 'pt',
          name: 'Prothrombin Time (PT)',
          unit: 'sec',
          refRangeLow: 11.0,
          refRangeHigh: 13.5,
          sortOrder: 1,
        ),
        LabTestComponent(
          id: 'cmp_inr',
          labTestId: 'lt_coag',
          code: 'inr',
          name: 'INR',
          refRangeLow: 0.8,
          refRangeHigh: 1.2,
          criticalHigh: 4.5,
          decimalPlaces: 2,
          sortOrder: 2,
        ),
        LabTestComponent(
          id: 'cmp_ptt',
          labTestId: 'lt_coag',
          code: 'ptt',
          name: 'Partial Thromboplastin Time (PTT)',
          unit: 'sec',
          refRangeLow: 25.0,
          refRangeHigh: 35.0,
          criticalHigh: 80.0,
          sortOrder: 3,
        ),
      ],
    ),
    LabTest(
      id: 'lt_bcx',
      code: 'BCX_EXT',
      name: 'Blood Culture & Sensitivity (Send-Out)',
      category: 'Microbiology',
      subcategory: 'Bacteriology',
      specimenType: 'Blood Culture Bottles',
      isActive: true,
      processingLocation: LabProcessingType.sendOut,
      sendOutFacility: 'Regional reference laboratory',
      turnaroundHours: 72,
      isPanel: false,
      sortOrder: 70,
    ),
    LabTest(
      id: 'lt_histo',
      code: 'HISTO_EXT',
      name: 'Histopathology & Biopsy (Send-Out)',
      category: 'Pathology',
      subcategory: 'Anatomic Pathology',
      specimenType: 'Formalin Fixed Tissue',
      isActive: true,
      processingLocation: LabProcessingType.sendOut,
      sendOutFacility: 'Referral Pathology Center',
      turnaroundHours: 120,
      isPanel: false,
      sortOrder: 80,
    ),
  ];
}
