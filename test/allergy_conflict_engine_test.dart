// The conflict engine against the scenario table in
// test/fixtures/allergy_conflict_scenarios.json. The same table was run
// against public.allergy_conflicts in a scratch database; the parity group
// holds the word lists the two share.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/allergen_catalog.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';
import 'package:icrc_fieldhospital/data/services/allergy_conflict_engine.dart';

void main() {
  final catalog = AllergyCatalog(
    allergens: kAllergenSeed,
    crossRules: kCrossReactivitySeed,
    productAllergens: {
      for (final e in kFormularyAllergenSeed.entries) 'dp:${e.key}': e.value,
    },
  );

  PatientAllergy allergyFrom(Map<String, dynamic> a) {
    final code = a['code'] as String?;
    return PatientAllergy(
      id: 'pa1',
      patientId: 'p1',
      allergenCode: code,
      substance: code == null ? a['substance'] as String : catalog.byCode(code)!.name,
      type: AllergyType.fromString(a['type'] ?? 'allergy'),
      criticality: AllergyCriticality.fromString(a['criticality'] ?? 'unableToAssess'),
      severity: AllergySeverity.fromString(a['severity']),
      reactions: [for (final r in (a['reactions'] as List?) ?? const []) AllergyReaction.fromString(r)!],
      verificationStatus: AllergyVerificationStatus.fromString(a['verification'] ?? 'unverified'),
      clinicalStatus: AllergyClinicalStatus.fromString(a['clinical'] ?? 'active'),
      statusReason: 'x',
      recordedAt: DateTime(2026),
    );
  }

  DrugUnderCheck drugFrom(Map<String, dynamic> d) => d['product'] != null
      ? DrugUnderCheck(drugProductId: 'dp:${d['product']}', medicationName: d['product'] as String)
      : DrugUnderCheck(medicationName: d['name'] as String);

  final scenarios = (jsonDecode(File('test/fixtures/allergy_conflict_scenarios.json').readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();

  group('scenarios', () {
    for (final s in scenarios) {
      test(s['name'] as String, () {
        final conflicts = AllergyConflictEngine.check(
          catalog: catalog,
          allergies: [allergyFrom(s['allergy'] as Map<String, dynamic>)],
          drug: drugFrom(s['drug'] as Map<String, dynamic>),
        );
        final expected = s['expect'] as Map<String, dynamic>?;
        if (expected == null) {
          expect(conflicts, isEmpty);
        } else {
          expect(conflicts, hasLength(1));
          expect(conflicts.single.kind.name, expected['kind']);
          expect(conflicts.single.tier.name, expected['tier']);
          expect(conflicts.single.explanation, isNotEmpty);
        }
      });
    }
  });

  group('several allergies', () {
    test('each gives one conflict, worst first', () {
      final conflicts = AllergyConflictEngine.check(
        catalog: catalog,
        allergies: [
          allergyFrom({'code': 'cephalosporins', 'reactions': ['rash']}).copyWith(id: 'a'),
          allergyFrom({'code': 'penicillins', 'reactions': ['anaphylaxis']}).copyWith(id: 'b'),
          allergyFrom({'code': 'latex'}).copyWith(id: 'c'),
        ],
        drug: const DrugUnderCheck(drugProductId: 'dp:amoxicillin + clavulanic acid', medicationName: 'Co-amoxiclav'),
      );
      expect(conflicts.map((c) => c.allergyId), ['b', 'a']);
      expect(conflicts.first.tier, AllergyConflictTier.hardStop);
      expect(conflicts.last.kind, AllergyMatchKind.crossReactive);
    });
  });

  group('overrideProblem', () {
    AllergyConflict c(AllergyConflictTier tier) => AllergyConflict(
          allergyId: 'x',
          substance: 'X',
          kind: AllergyMatchKind.exact,
          tier: tier,
          criticality: AllergyCriticality.high,
          verificationStatus: AllergyVerificationStatus.confirmed,
          explanation: '',
        );

    test('a hard stop needs a written reason', () {
      expect(AllergyConflictEngine.overrideProblem([c(AllergyConflictTier.hardStop)], 'ok'), isNotNull);
      expect(AllergyConflictEngine.overrideProblem([c(AllergyConflictTier.hardStop)], 'Tolerated in 2025'), isNull);
    });

    test('a warning needs any reason', () {
      expect(AllergyConflictEngine.overrideProblem([c(AllergyConflictTier.warning)], ''), isNotNull);
      expect(AllergyConflictEngine.overrideProblem([c(AllergyConflictTier.warning)], 'ok'), isNull);
    });

    test('information needs nothing', () {
      expect(AllergyConflictEngine.overrideProblem([c(AllergyConflictTier.info)], null), isNull);
      expect(AllergyConflictEngine.overrideProblem(const [], null), isNull);
    });
  });

  test('a conflict round-trips through the server\'s JSON', () {
    final conflict = AllergyConflictEngine.check(
      catalog: catalog,
      allergies: [allergyFrom({'code': 'penicillins', 'reactions': ['anaphylaxis']})],
      drug: const DrugUnderCheck(drugProductId: 'dp:amoxicillin', medicationName: 'Amoxicillin'),
    ).single;
    final back = AllergyConflict.fromJson(jsonDecode(jsonEncode(conflict.toJson())) as Map<String, dynamic>);
    expect(back.toJson(), conflict.toJson());
  });

  group('parity with the migration', () {
    final sql = File('supabase/migrations/20260929100000_allergy_conflicts_function.sql').readAsStringSync();

    test('the noise words', () {
      final m = RegExp(r'noise words.*?array\[(.*?)\]', dotAll: true).firstMatch(sql)!;
      final words = RegExp(r"'([a-z]+)'").allMatches(m.group(1)!).map((x) => x.group(1)!).toSet();
      expect(words, AllergyConflictEngine.noiseWords);
    });

    test('the severe reactions', () {
      final m = RegExp(r'severe reactions.*?array\[(.*?)\]', dotAll: true).firstMatch(sql)!;
      final severe = RegExp(r"'(\w+)'").allMatches(m.group(1)!).map((x) => x.group(1)!).toSet();
      expect(severe, {for (final r in AllergyReaction.values) if (r.isSevere) r.name});
    });

    test('the tiers and match kinds', () {
      for (final t in AllergyConflictTier.values) {
        expect(sql, contains("'${t.name}'"), reason: t.name);
      }
      for (final k in AllergyMatchKind.values) {
        expect(sql, contains("'${k.name}'"), reason: k.name);
      }
    });

    test('the hard-stop reason length', () {
      expect(sql, contains('allergy_override_min_reason() returns integer'));
      expect(sql, contains('select ${AllergyConflictEngine.minHardStopReason}'));
    });
  });
}
