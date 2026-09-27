// The free text already on file is imported twice over: by the migration's
// parse_allergy_text, on the server, and by LegacyAllergyParser, for the
// mock. The fixtures here are the ones the migration was checked against in
// a scratch database; the parity group holds the two word lists together.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/allergen_catalog.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';
import 'package:icrc_fieldhospital/data/services/legacy_allergy_parser.dart';

void main() {
  final catalog = AllergyCatalog.seeded;

  ParsedAllergies parse(String text) =>
      LegacyAllergyParser.parse(text, patientId: 'p1', catalog: catalog, at: DateTime(2026));

  List<String?> codes(String text) => parse(text).rows.map((r) => r.allergenCode).toList();

  group('fixtures', () {
    test('penicillin with anaphylaxis is the class, high criticality', () {
      final r = parse('Penicillin - anaphylaxis').rows.single;
      expect(r.allergenCode, 'penicillins');
      expect(r.substance, 'Penicillins');
      expect(r.category, AllergyCategory.drug);
      expect(r.reactions, [AllergyReaction.anaphylaxis]);
      expect(r.criticality, AllergyCriticality.high);
      expect(r.reactionNote, 'anaphylaxis');
      expect(r.source, AllergySource.legacyImport);
      expect(r.verificationStatus, AllergyVerificationStatus.unverified);
      expect(r.legacyText, 'Penicillin - anaphylaxis');
    });

    test('the selector\'s prebuilt entries code', () {
      expect(codes('Sulfa / Sulfonamides, Latex'), ['sulfonamide_antibiotics', 'latex']);
    });

    test('a class named with its member is the class', () {
      expect(codes('Fluoroquinolones (Ciprofloxacin)'), ['fluoroquinolones']);
    });

    test('nausea alone is an intolerance', () {
      final r = parse('codeine - nausea').rows.single;
      expect(r.allergenCode, 'codeine');
      expect(r.type, AllergyType.intolerance);
      expect(r.reactions, [AllergyReaction.giUpset]);
    });

    test('a combination is a row per ingredient', () {
      expect(codes('Augmentin rash'), unorderedEquals(['amoxicillin', 'clavulanic_acid']));
      expect(codes('Co-trimoxazole - rash'), unorderedEquals(['sulfamethoxazole', 'trimethoprim']));
    });

    test('words the catalog does not know are kept as written', () {
      final r = parse("Grandma's blue pills").rows.single;
      expect(r.allergenCode, isNull);
      expect(r.substance, "Grandma's blue pills");
      expect(r.category, AllergyCategory.other);
    });

    test('a bracketed reaction is the reaction, and the comma inside it does not split', () {
      final rows = parse('peanuts (hives, swelling); latex').rows;
      expect(rows.map((r) => r.allergenCode), ['peanut', 'latex']);
      expect(rows.first.reactions, unorderedEquals([AllergyReaction.urticaria, AllergyReaction.angioedema]));
      expect(rows.first.criticality, AllergyCriticality.high);
    });

    test('NKDA is a negative, not a row', () {
      for (final t in ['NKDA', 'NKDA (No Known Drug Allergies)', 'none', 'No known allergies']) {
        final p = parse(t);
        expect(p.rows, isEmpty, reason: t);
        expect(p.negative, isTrue, reason: t);
      }
    });

    test('NKDA beside an allergy is both', () {
      final p = parse('nkda, latex');
      expect(p.negative, isTrue);
      expect(p.rows.single.allergenCode, 'latex');
    });

    test('"allergic to" is not part of the substance', () {
      expect(parse('Allergic to Grandmas pills').rows.single.substance, 'Grandmas pills');
    });
  });

  group('the summary reads back as what is already there', () {
    test('coded and uncoded entries, with every decoration', () {
      const summary = 'Penicillins (anaphylaxis, rash) [unverified]; Codeine (GI upset) [intolerance]; '
          "Grandma's blue pills (other reaction) [unverified]; Insect stings (bee, wasp) (rash)";
      final rows = parse(summary).rows;
      expect(rows.map((r) => r.allergenCode),
          ['penicillins', 'codeine', null, 'insect_venom']);
      expect(rows[2].substance, "Grandma's blue pills");
    });

    test('alreadyRecorded matches by code, and uncoded by text', () {
      final existing = parse("Penicillin - rash; Grandma's blue pills").rows;
      for (final again in parse("Penicillins (rash) [unverified]; Grandma's blue pills [unverified]").rows) {
        expect(LegacyAllergyParser.alreadyRecorded(again, existing), isTrue, reason: again.substance);
      }
      final augmentin = parse('Augmentin').rows;
      expect(LegacyAllergyParser.alreadyRecorded(augmentin[1], [augmentin[0]]), isFalse,
          reason: 'the second ingredient of one entry is not a duplicate of the first');
    });
  });

  group('parity with the migration', () {
    final sql = File('supabase/migrations/20260928100000_patient_allergies_are_structured.sql')
        .readAsStringSync();

    test('the reaction keywords', () {
      final body = sql.substring(sql.indexOf('function public.allergy_reaction_codes'));
      final pairs = RegExp(r"\('([a-z ]+)', '(\w+)'\)")
          .allMatches(body.substring(0, body.indexOf(r'$$;')))
          .map((m) => '${m.group(1)}>${m.group(2)}')
          .toList();
      expect(pairs, [for (final (w, r) in LegacyAllergyParser.reactionKeywords) '$w>${r.name}']);
    });

    test('the entry split', () {
      expect(sql, contains(r"'[;\n]|,(?![^()]*\))'"));
      expect(LegacyAllergyParser.entrySplit.pattern, r'[;\n]|,(?![^()]*\))');
    });

    test('the negatives', () {
      expect(sql, contains("'(^|[^a-z])(nkda|nka)([^a-z]|\$)'"));
      for (final phrase in ['no known', 'nil known', 'no allergies']) {
        expect(sql, contains("like '%$phrase%'"));
        expect(LegacyAllergyParser.isNegative('x $phrase y'), isTrue);
      }
      expect(sql, contains("in ('none', 'nil', 'no')"));
    });
  });
}
