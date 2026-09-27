// Every enum on PatientAllergy is stored by name in patient_allergies, whose
// check constraints list the names allowed. A name the enum has and the
// check does not is an allergy nobody can save; one the check has and the
// enum does not reads back as the fallback - an 'anaphylaxis' read as
// nothing, say.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';

void main() {
  final sql = File('supabase/migrations/20260928100000_patient_allergies_are_structured.sql')
      .readAsStringSync();

  Set<String> checkList(String column) {
    final m = RegExp('check \\($column (?:in \\(|<@ array\\[)(.*?)[\\)\\]]', dotAll: true).firstMatch(sql);
    expect(m, isNotNull, reason: 'no check found for $column');
    return RegExp(r"'(\w+)'").allMatches(m!.group(1)!).map((x) => x.group(1)!).toSet();
  }

  Set<String> names(List<Enum> values) => {for (final v in values) v.name};

  group('the checks allow exactly the enums', () {
    test('category', () => expect(checkList('category'), names(AllergyCategory.values)));
    test('type', () => expect(checkList('type'), names(AllergyType.values)));
    test('criticality', () => expect(checkList('criticality'), names(AllergyCriticality.values)));
    test('severity', () => expect(checkList('severity'), names(AllergySeverity.values)));
    test('reactions', () => expect(checkList('reactions'), names(AllergyReaction.values)));
    test('source', () => expect(checkList('source'), names(AllergySource.values)));
    test('verification_status',
        () => expect(checkList('verification_status'), names(AllergyVerificationStatus.values)));
    test('clinical_status', () => expect(checkList('clinical_status'), names(AllergyClinicalStatus.values)));
    test('allergy_status', () => expect(checkList('allergy_status'), names(PatientAllergyStatus.values)));
  });

  test('the severe reactions are the ones the summary counts as high risk', () {
    final m = RegExp(r"pa\.reactions && array\[([^\]]*)\]").firstMatch(sql)!;
    final severe = RegExp(r"'(\w+)'").allMatches(m.group(1)!).map((x) => x.group(1)!).toSet();
    expect(severe, {for (final r in AllergyReaction.values) if (r.isSevere) r.name});
  });

  test('the summary labels are the ones refresh_patient_allergy_summary writes', () {
    for (final r in [AllergyReaction.sjsTen, AllergyReaction.dress, AllergyReaction.giUpset, AllergyReaction.other]) {
      expect(sql, contains("when '${r.name}' then '${r.summaryLabel}'"), reason: r.name);
    }
  });

  test('a row round-trips through its map', () {
    final a = PatientAllergy(
      id: 'pa1',
      patientId: 'p1',
      allergenCode: 'penicillins',
      substance: 'Penicillins',
      category: AllergyCategory.drug,
      criticality: AllergyCriticality.high,
      severity: AllergySeverity.severe,
      reactions: const [AllergyReaction.anaphylaxis, AllergyReaction.urticaria],
      reactionNote: 'collapsed in clinic',
      onsetDate: DateTime(2019, 5, 1),
      source: AllergySource.record,
      verificationStatus: AllergyVerificationStatus.confirmed,
      recordedAt: DateTime(2026, 9, 1, 10),
      history: const [
        {'action': 'recorded'},
      ],
    );
    final back = PatientAllergy.fromMap(a.toMap());
    expect(back.toMap(), a.toMap());
    expect(back.isSevereHistory, isTrue);
    expect(back.countsForChecking, isTrue);
  });

  group('PatientAllergyProfile', () {
    PatientAllergy row(String substance,
            {AllergyCategory category = AllergyCategory.drug,
            AllergyCriticality criticality = AllergyCriticality.unableToAssess,
            AllergyVerificationStatus v = AllergyVerificationStatus.unverified,
            AllergyClinicalStatus c = AllergyClinicalStatus.active,
            List<AllergyReaction> reactions = const [],
            AllergyType type = AllergyType.allergy}) =>
        PatientAllergy(
          patientId: 'p1',
          substance: substance,
          category: category,
          criticality: criticality,
          verificationStatus: v,
          clinicalStatus: c,
          reactions: reactions,
          type: type,
          recordedAt: DateTime(2026),
        );

    test('refuted, struck out and inactive rows do not count', () {
      final p = PatientAllergyProfile(entries: [
        row('A', v: AllergyVerificationStatus.refuted),
        row('B', v: AllergyVerificationStatus.enteredInError),
        row('C', c: AllergyClinicalStatus.resolved),
        row('D'),
      ]);
      expect(p.active.map((a) => a.substance), ['D']);
      expect(p.effectiveStatus, PatientAllergyStatus.hasAllergies);
    });

    test('a food allergy alone keeps NKDA', () {
      final p = PatientAllergyProfile(
        status: PatientAllergyStatus.nkda,
        entries: [row('Peanut', category: AllergyCategory.food, reactions: const [AllergyReaction.anaphylaxis])],
      );
      expect(p.effectiveStatus, PatientAllergyStatus.nkda);
      expect(p.isHighRisk, isTrue);
      expect(p.summaryText, 'NKDA; Peanut (anaphylaxis) [unverified]');
    });

    test('the last drug allergy gone is unknown, not NKDA', () {
      final p = PatientAllergyProfile(
        status: PatientAllergyStatus.hasAllergies,
        entries: [row('X', c: AllergyClinicalStatus.inactive)],
      );
      expect(p.effectiveStatus, PatientAllergyStatus.unknown);
      expect(p.summaryText, isNull);
    });

    test('the summary is the server\'s: high criticality first, then drugs', () {
      final p = PatientAllergyProfile(entries: [
        row('Latex (natural rubber)', category: AllergyCategory.material),
        row('Codeine', reactions: const [AllergyReaction.giUpset], type: AllergyType.intolerance),
        row('Penicillins',
            criticality: AllergyCriticality.high,
            reactions: const [AllergyReaction.anaphylaxis],
            v: AllergyVerificationStatus.confirmed),
      ]);
      expect(
        p.summaryText,
        'Penicillins (anaphylaxis); Codeine (GI upset) [intolerance] [unverified]; '
        'Latex (natural rubber) [unverified]',
      );
    });

    test('an intolerance is never high risk', () {
      final p = PatientAllergyProfile(entries: [
        row('Codeine', reactions: const [AllergyReaction.hypotension], type: AllergyType.intolerance),
      ]);
      expect(p.isHighRisk, isFalse);
    });
  });

  test('Patient carries the allergy status and reads it from a row', () {
    final p = Patient.fromMap({
      'id': 'p1',
      'name': 'X',
      'dateOfBirth': '1990-01-01',
      'gender': 'male',
      'createdAt': '2026-01-01T00:00:00Z',
      'updatedAt': '2026-01-01T00:00:00Z',
      'allergyStatus': 'nkda',
      'allergyHighRisk': true,
      'allergyReviewedByName': 'Dr D',
    });
    expect(p.allergyStatus, PatientAllergyStatus.nkda);
    expect(p.allergyHighRisk, isTrue);
    expect(p.allergyReviewedByName, 'Dr D');
    expect(Patient.fromMap(p.toMap(), docId: 'p1').allergyStatus, PatientAllergyStatus.nkda);
  });
}
