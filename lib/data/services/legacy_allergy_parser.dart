import '../models/allergen_catalog.dart';
import '../models/patient_allergy.dart';

/// Reads free-text allergies into rows: the Dart twin of
/// public.parse_allergy_text (20260928100000), for the mock database, which
/// imports free text the way the server does.
/// test/legacy_allergy_parser_parity_test.dart holds the word lists here to
/// the SQL.
abstract final class LegacyAllergyParser {
  /// Word starts that name a reaction, and the reaction they name.
  /// allergy_reaction_codes.
  static const List<(String, AllergyReaction)> reactionKeywords = [
    ('anaphyla', AllergyReaction.anaphylaxis),
    ('angioedema', AllergyReaction.angioedema),
    ('swelling', AllergyReaction.angioedema),
    ('swollen', AllergyReaction.angioedema),
    ('bronchospasm', AllergyReaction.bronchospasm),
    ('wheez', AllergyReaction.bronchospasm),
    ('hypotension', AllergyReaction.hypotension),
    ('collapse', AllergyReaction.hypotension),
    ('urticaria', AllergyReaction.urticaria),
    ('hives', AllergyReaction.urticaria),
    ('rash', AllergyReaction.rash),
    ('itch', AllergyReaction.pruritus),
    ('prurit', AllergyReaction.pruritus),
    ('stevens', AllergyReaction.sjsTen),
    ('sjs', AllergyReaction.sjsTen),
    ('epidermal necrolysis', AllergyReaction.sjsTen),
    ('dress', AllergyReaction.dress),
    ('nausea', AllergyReaction.giUpset),
    ('vomit', AllergyReaction.giUpset),
    ('diarrh', AllergyReaction.giUpset),
    ('gi upset', AllergyReaction.giUpset),
    ('stomach', AllergyReaction.giUpset),
  ];

  /// Entries are split on , ; and newlines, but not on a comma inside
  /// brackets, so "Penicillins (anaphylaxis, rash)" is one entry.
  static final RegExp entrySplit = RegExp(r'[;\n]|,(?![^()]*\))');

  static List<AllergyReaction> reactionsIn(String text) {
    final lower = text.toLowerCase();
    final found = <AllergyReaction>{
      for (final (word, reaction) in reactionKeywords)
        if (RegExp('(^|[^a-z])${RegExp.escape(word)}').hasMatch(lower)) reaction,
    };
    return found.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  /// allergy_text_is_negative: NKDA, no known allergies, none.
  static bool isNegative(String entry) {
    final e = entry.trim().toLowerCase();
    return RegExp(r'(^|[^a-z])(nkda|nka)([^a-z]|$)').hasMatch(e) ||
        e.contains('no known') ||
        e.contains('nil known') ||
        e.contains('no allergies') ||
        const {'none', 'nil', 'no'}.contains(e);
  }

  /// allergy_text_base: lower case, bracketed asides removed.
  static String base(String? text) => (text ?? '')
      .replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();

  /// The rows [text] describes for [patientId], as unverified imports.
  /// Negatives come back in [ParsedAllergies.negative], not as rows.
  static ParsedAllergies parse(
    String? text, {
    required String patientId,
    required AllergyCatalog catalog,
    DateTime? at,
  }) {
    final rows = <PatientAllergy>[];
    var negative = false;
    for (final raw in (text ?? '').split(entrySplit)) {
      final entry = raw.trim();
      if (entry.isEmpty) continue;
      if (isNegative(entry)) {
        negative = true;
        continue;
      }
      final reactions = reactionsIn(entry);
      String? note;
      var clean = entry.replaceAll(RegExp(r'\s*\[[^\]]*\]'), '').trim();
      final sep = RegExp(r'\s[-–]\s|:').firstMatch(clean);
      if (sep != null) {
        note = clean.substring(sep.end).trim();
        clean = clean.substring(0, sep.start).trim();
      }
      for (final m in RegExp(r'\(([^)]*)\)').allMatches(clean).toList()) {
        final inner = m.group(1)!;
        if (reactionsIn(inner).isNotEmpty || RegExp('intoleran|reaction|unverified').hasMatch(inner.toLowerCase())) {
          note = [if (note != null && note.isNotEmpty) note, inner].join('; ');
          clean = clean.replaceFirst('($inner)', '').trim();
        }
      }
      clean = clean
          .replaceFirst(RegExp(r'^(allergic to|allergy to|allergies to)\s+', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s+(allergy|allergies)$', caseSensitive: false), '')
          .replaceAll(RegExp(r'^[\s.\-]+|[\s.\-]+$'), '');
      if (clean.isEmpty) clean = entry;

      final type = entry.toLowerCase().contains('intoleran') ||
              (reactions.isNotEmpty && reactions.every((r) => r == AllergyReaction.giUpset))
          ? AllergyType.intolerance
          : AllergyType.allergy;
      final criticality =
          reactions.any((r) => r.isSevere) ? AllergyCriticality.high : AllergyCriticality.unableToAssess;

      final codes = catalog.resolveCodes(clean);
      PatientAllergy row(String? code, String substance, AllergyCategory category) => PatientAllergy(
            patientId: patientId,
            allergenCode: code,
            substance: substance,
            category: category,
            type: type,
            criticality: criticality,
            reactions: reactions,
            reactionNote: note == null || note.isEmpty ? null : note,
            source: AllergySource.legacyImport,
            legacyText: entry,
            recordedAt: at ?? DateTime.now(),
            recordedByName: 'Imported from the allergy text',
          );
      if (codes.isEmpty) {
        rows.add(row(null, clean, AllergyCategory.other));
      } else {
        for (final code in codes) {
          final a = catalog.byCode(code)!;
          rows.add(row(code, a.name, categoryOf(a.kind)));
        }
      }
    }
    return ParsedAllergies(rows, negative);
  }

  /// The category a catalog kind records as.
  static AllergyCategory categoryOf(AllergenKind kind) => switch (kind) {
        AllergenKind.food => AllergyCategory.food,
        AllergenKind.material => AllergyCategory.material,
        AllergenKind.environmental => AllergyCategory.environment,
        AllergenKind.other => AllergyCategory.other,
        _ => AllergyCategory.drug,
      };

  /// import_legacy_allergies' test: [row] is already on [existing] in some
  /// state, so importing it again would bring back what someone removed.
  static bool alreadyRecorded(PatientAllergy row, Iterable<PatientAllergy> existing) => existing.any((e) =>
      (row.allergenCode != null && e.allergenCode == row.allergenCode) ||
      (row.allergenCode == null &&
          (base(e.legacyText) == base(row.legacyText) ||
              (e.allergenCode == null && base(e.substance) == base(row.substance)))));
}

class ParsedAllergies {
  final List<PatientAllergy> rows;

  /// The text said there are none (NKDA).
  final bool negative;

  const ParsedAllergies(this.rows, this.negative);
}
