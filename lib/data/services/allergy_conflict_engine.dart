import 'dart:convert';

import '../models/allergen_catalog.dart';
import '../models/patient_allergy.dart';

/// How hard a conflict stops the prescriber (docs/allergy-design.md).
enum AllergyConflictTier {
  /// An intolerance: shown, never in the way.
  info(0, 'Note'),

  /// A cross-reaction, or a match without a severe history: go ahead with
  /// a reason.
  warning(1, 'Warning'),

  /// A match with a severe history: go ahead only with a written reason.
  hardStop(2, 'Stop');

  final int rank;
  final String displayName;

  const AllergyConflictTier(this.rank, this.displayName);

  static AllergyConflictTier fromString(Object? value) =>
      AllergyConflictTier.values.firstWhere((t) => t.name == value, orElse: () => AllergyConflictTier.warning);
}

/// Why a drug and an allergy were matched.
enum AllergyMatchKind {
  /// The allergy is to the drug itself.
  exact(3),

  /// One is in the other's class, or both share a whole-class allergen
  /// (amoxicillin and ampicillin, both penicillins).
  classMember(2),

  /// An allergy recorded in words the catalog did not know, whose words
  /// appear in the drug's name.
  nameMatch(1),

  /// A known cross-reaction between their classes (penicillin and
  /// cephalosporin).
  crossReactive(0);

  final int rank;

  const AllergyMatchKind(this.rank);

  static AllergyMatchKind fromString(Object? value) =>
      AllergyMatchKind.values.firstWhere((k) => k.name == value, orElse: () => AllergyMatchKind.nameMatch);
}

/// The drug being prescribed or given.
class DrugUnderCheck {
  final String? drugProductId;
  final String medicationName;
  final String? genericName;

  const DrugUnderCheck({this.drugProductId, required this.medicationName, this.genericName});
}

/// One allergy on the record that the drug runs into.
class AllergyConflict {
  final String allergyId;
  final String substance;
  final String? allergenCode;
  final String? drugAllergenCode;
  final AllergyMatchKind kind;
  final AllergyConflictTier tier;
  final CrossReactivityRisk? crossRisk;
  final AllergyCriticality criticality;
  final List<AllergyReaction> reactions;
  final AllergyVerificationStatus verificationStatus;

  /// In words: "Amoxicillin is one of the Penicillins."
  final String explanation;

  const AllergyConflict({
    required this.allergyId,
    required this.substance,
    this.allergenCode,
    this.drugAllergenCode,
    required this.kind,
    required this.tier,
    this.crossRisk,
    required this.criticality,
    this.reactions = const [],
    required this.verificationStatus,
    required this.explanation,
  });

  bool get unverified => verificationStatus == AllergyVerificationStatus.unverified;

  /// The shape the server keeps on an order and returns in a refusal
  /// (snake_case, as allergy_conflicts() returns it).
  Map<String, dynamic> toJson() => {
        'patient_allergy_id': allergyId,
        'substance': substance,
        'allergen_code': allergenCode,
        'drug_allergen_code': drugAllergenCode,
        'match_kind': kind.name,
        'tier': tier.name,
        'cross_risk': crossRisk?.name,
        'criticality': criticality.name,
        'reactions': [for (final r in reactions) r.name],
        'verification_status': verificationStatus.name,
        'explanation': explanation,
      };

  factory AllergyConflict.fromJson(Map<String, dynamic> j) => AllergyConflict(
        allergyId: '${j['patient_allergy_id'] ?? ''}',
        substance: '${j['substance'] ?? ''}',
        allergenCode: j['allergen_code'] as String?,
        drugAllergenCode: j['drug_allergen_code'] as String?,
        kind: AllergyMatchKind.fromString(j['match_kind']),
        tier: AllergyConflictTier.fromString(j['tier']),
        crossRisk: j['cross_risk'] == null ? null : CrossReactivityRisk.fromString(j['cross_risk']),
        criticality: AllergyCriticality.fromString(j['criticality']),
        reactions: [
          for (final r in (j['reactions'] as List?) ?? const [])
            if (AllergyReaction.fromString(r) != null) AllergyReaction.fromString(r)!,
        ],
        verificationStatus: AllergyVerificationStatus.fromString(j['verification_status']),
        explanation: '${j['explanation'] ?? ''}',
      );
}

/// Matches a drug against a patient's allergy record. The same rules, word
/// for word, are public.allergy_conflicts (20260929100000), which the
/// server runs on every order; test/allergy_conflict_engine_test.dart runs
/// one scenario table against both.
abstract final class AllergyConflictEngine {
  /// A hard stop's reason has to say something.
  static const int minHardStopReason = 8;

  /// Words in an uncoded allergy that describe the reaction or the record,
  /// not the substance. Never matched against a drug name.
  /// allergy_name_tokens.
  static const Set<String> noiseWords = {
    'allergy', 'allergies', 'allergic', 'reaction', 'reactions', 'rash', 'mild', 'moderate',
    'severe', 'anaphylaxis', 'anaphylactic', 'known', 'unknown', 'drug', 'drugs', 'nkda', 'none',
    'other', 'others', 'tablet', 'tablets', 'injection', 'oral', 'based', 'vaccine', 'vaccines',
    'media', 'material', 'materials', 'sting', 'stings', 'tape', 'adhesive', 'food', 'foods', 'with',
    'from', 'causes', 'caused', 'gives', 'swelling', 'itching', 'hives', 'urticaria', 'angioedema',
    'nausea', 'vomiting', 'intolerance', 'sensitivity', 'reported', 'suspected', 'possible',
    'childhood', 'unverified',
  };

  /// The words of an uncoded allergy worth looking for in a drug name,
  /// plural stripped.
  static List<String> nameTokens(String text) => [
        for (final w in text.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
          if (w.length >= 4 && !noiseWords.contains(w))
            w.endsWith('s') && w.length > 4 ? w.substring(0, w.length - 1) : w,
      ];

  /// Every allergy on [allergies] that [drug] runs into, worst first. Only
  /// allergies that count (active, not refuted, not struck out) are looked
  /// at; each gives at most one conflict, its worst.
  static List<AllergyConflict> check({
    required AllergyCatalog catalog,
    required Iterable<PatientAllergy> allergies,
    required DrugUnderCheck drug,
  }) {
    final names = [drug.medicationName, drug.genericName]
        .whereType<String>()
        .map((n) => n.trim().toLowerCase())
        .where((n) => n.isNotEmpty)
        .toList();
    final drugCodes = catalog.codesForDrug(drugProductId: drug.drugProductId, names: names);
    final out = <AllergyConflict>[];
    String name(String code) => catalog.byCode(code)?.name ?? code;

    for (final a in allergies) {
      if (!a.countsForChecking) continue;
      final patientCodes = a.allergenCode != null ? {a.allergenCode!} : catalog.resolveCodes(a.substance);
      _Match? best;
      void consider(_Match m) {
        final b = best;
        if (b == null ||
            m.kind.rank > b.kind.rank ||
            (m.kind == b.kind && m.risk != null && (b.risk == null || m.risk!.index > b.risk!.index))) {
          best = m;
        }
      }

      for (final p in patientCodes) {
        final pLine = catalog.lineage(p);
        for (final d in drugCodes) {
          final dLine = catalog.lineage(d);
          if (p == d) {
            consider(_Match(AllergyMatchKind.exact, d, 'The allergy is to ${name(d)}.'));
            continue;
          }
          if (dLine.contains(p)) {
            consider(_Match(AllergyMatchKind.classMember, d, '${name(d)} is one of the ${name(p)}.'));
            continue;
          }
          if (pLine.contains(d)) {
            consider(_Match(AllergyMatchKind.classMember, d, '${name(p)} is one of the ${name(d)}.'));
            continue;
          }
          final shared = pLine
              .skip(1)
              .where((c) => dLine.skip(1).contains(c) && (catalog.byCode(c)?.classEffect ?? false))
              .toList();
          if (shared.isNotEmpty) {
            consider(_Match(AllergyMatchKind.classMember, d,
                '${name(d)} and ${name(p)} are both ${name(shared.first)}: an allergy to one is taken as an allergy to all.'));
            continue;
          }
          for (final rule in catalog.crossRules) {
            if (pLine.contains(rule.fromCode) && dLine.contains(rule.toCode)) {
              consider(_Match(
                AllergyMatchKind.crossReactive,
                d,
                'Cross-reactivity, ${name(rule.fromCode)} to ${name(rule.toCode)} '
                '(${rule.risk.displayName.toLowerCase()} risk): ${rule.note}',
                rule.risk,
              ));
            }
          }
        }
      }

      if (best == null && patientCodes.isEmpty) {
        for (final t in nameTokens(a.substance)) {
          if (names.any((n) => n.contains(t))) {
            consider(_Match(AllergyMatchKind.nameMatch, null,
                'The allergy was recorded as "${a.substance}", and "$t" is in the drug\'s name.'));
            break;
          }
        }
      }

      final m = best;
      if (m == null) continue;
      out.add(AllergyConflict(
        allergyId: a.id,
        substance: a.substance,
        allergenCode: a.allergenCode,
        drugAllergenCode: m.drugCode,
        kind: m.kind,
        tier: tierFor(a, m.kind),
        crossRisk: m.risk,
        criticality: a.criticality,
        reactions: a.reactions,
        verificationStatus: a.verificationStatus,
        explanation: m.why,
      ));
    }
    out.sort((x, y) {
      final t = y.tier.rank - x.tier.rank;
      return t != 0 ? t : y.kind.rank - x.kind.rank;
    });
    return out;
  }

  /// The tier rule, stated once: an intolerance is information; a
  /// cross-reaction is a warning; a direct, class or name match is a hard
  /// stop with a severe history and a warning without. Unverified entries
  /// are not downgraded.
  static AllergyConflictTier tierFor(PatientAllergy a, AllergyMatchKind kind) {
    if (a.type == AllergyType.intolerance) return AllergyConflictTier.info;
    if (kind == AllergyMatchKind.crossReactive) return AllergyConflictTier.warning;
    return a.isSevereHistory ? AllergyConflictTier.hardStop : AllergyConflictTier.warning;
  }

  static AllergyConflictTier? worst(Iterable<AllergyConflict> conflicts) {
    AllergyConflictTier? w;
    for (final c in conflicts) {
      if (w == null || c.tier.rank > w.rank) w = c.tier;
    }
    return w;
  }

  /// An order's snapshot (MedicationOrder.allergyConflicts) as conflicts.
  static List<AllergyConflict> snapshotOf(Iterable<Map<String, dynamic>> raw) =>
      [for (final c in raw) AllergyConflict.fromJson(c)];

  /// [current] less what [acknowledged] already went through at the same
  /// tier or worse, and less information. The database's allergy gate
  /// applies the same rule to an order and its parent: titrating an
  /// overridden order does not ask again; a new or worsened allergy does.
  static List<AllergyConflict> unacknowledged(
    Iterable<AllergyConflict> current,
    Iterable<AllergyConflict> acknowledged,
  ) =>
      [
        for (final c in current)
          if (c.tier != AllergyConflictTier.info &&
              !acknowledged.any((p) => p.allergyId == c.allergyId && p.tier.rank >= c.tier.rank))
            c,
      ];

  /// What is still missing before [conflicts] may be overridden with
  /// [reason]; null when nothing is. Information needs nothing.
  static String? overrideProblem(Iterable<AllergyConflict> conflicts, String? reason) {
    final r = (reason ?? '').trim();
    final w = worst(conflicts);
    if (w == AllergyConflictTier.hardStop && r.length < minHardStopReason) {
      return 'A documented severe allergy: write why it is safe to go ahead.';
    }
    if (w == AllergyConflictTier.warning && r.isEmpty) {
      return 'Give a reason to go ahead despite the allergy record.';
    }
    return null;
  }
}

/// Thrown when a drug about to be prescribed or given runs into an allergy
/// on the patient's record and nobody has said why to go ahead anyway
/// (docs/allergy-design.md). [fromServer] when the database refused it,
/// having checked the record itself.
///
/// [prescriberReason] is set when giving a dose whose every conflict the
/// prescriber already accepted: the nurse confirms, and need not argue it
/// again.
class AllergyConflictException implements Exception {
  final String medicationName;
  final List<AllergyConflict> conflicts;
  final bool fromServer;
  final String? prescriberReason;

  AllergyConflictException(
    this.medicationName,
    this.conflicts, {
    this.fromServer = false,
    this.prescriberReason,
  });

  /// The database's refusal: its detail is
  /// {"medication_name": ..., "conflicts": [allergy_conflicts() rows]}.
  factory AllergyConflictException.fromServerDetail(String? detail, {String? fallbackName}) {
    Map<String, dynamic> body = const {};
    try {
      final decoded = jsonDecode(detail ?? '{}');
      if (decoded is Map) body = Map<String, dynamic>.from(decoded);
    } catch (_) {
      // A refusal without its detail is still a refusal.
    }
    return AllergyConflictException(
      (body['medication_name'] as String?) ?? fallbackName ?? 'This drug',
      [
        for (final c in (body['conflicts'] as List?) ?? const [])
          if (c is Map) AllergyConflict.fromJson(Map<String, dynamic>.from(c)),
      ],
      fromServer: true,
    );
  }

  /// The HINT the database's allergy gate raises with.
  static const serverHint = 'allergy_conflict';

  AllergyConflictTier? get worstTier => AllergyConflictEngine.worst(conflicts);

  bool get documentedAnaphylaxis => conflicts.any((c) => c.reactions.contains(AllergyReaction.anaphylaxis));

  bool get acknowledgedByPrescriber => prescriberReason != null;

  String get message =>
      '$medicationName runs into the allergy record: '
      '${conflicts.map((c) => c.substance).join(', ')}.';

  @override
  String toString() => message;
}

class _Match {
  final AllergyMatchKind kind;
  final String? drugCode;
  final String why;
  final CrossReactivityRisk? risk;

  const _Match(this.kind, this.drugCode, this.why, [this.risk]);
}
