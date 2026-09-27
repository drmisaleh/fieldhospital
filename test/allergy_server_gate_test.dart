// The database's allergy gate (20260930100000) and the app's side of it:
// the refusal it raises is read back into the app's alert, and what it
// keeps on an order round-trips.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';
import 'package:icrc_fieldhospital/data/services/allergy_conflict_engine.dart';

void main() {
  final sql = File('supabase/migrations/20260930100000_prescribing_checks_the_allergy_record.sql')
      .readAsStringSync();

  group('the migration', () {
    test('gates every insert and every update of medication_orders', () {
      expect(sql, contains('before insert or update on public.medication_orders'));
      expect(sql, contains('execute function public.medication_orders_allergy_gate()'));
    });

    test('raises with the hint the app listens for', () {
      expect(sql, contains("hint = '${AllergyConflictException.serverHint}'"));
    });

    test('holds a hard stop to the app\'s reason length', () {
      expect(sql, contains('public.allergy_override_min_reason()'));
    });

    test('logs the override itself, once, after the insert', () {
      expect(sql, contains('after insert on public.medication_orders'));
      expect(sql, contains("'allergyOverride'"));
    });

    test('leaves blood products to the transfusion interlock', () {
      expect(sql, contains("= 'bloodProduct' then"));
    });
  });

  test('a refusal reads back into the alert', () {
    // As the scratch database returned it.
    const detail = '{"conflicts": [{"tier": "hardStop", "reactions": ["anaphylaxis"], "substance": "Penicillins", '
        '"cross_risk": null, "match_kind": "classMember", "criticality": "high", '
        '"explanation": "Amoxicillin is one of the Penicillins.", "allergen_code": "penicillins", '
        '"drug_allergen_code": "amoxicillin", "patient_allergy_id": "82b427c9-aaf4-49b6-9513-5f3948c3602e", '
        '"verification_status": "unverified"}], "medication_name": "Amoxicillin"}';
    final e = AllergyConflictException.fromServerDetail(detail);
    expect(e.fromServer, isTrue);
    expect(e.medicationName, 'Amoxicillin');
    expect(e.conflicts.single.tier, AllergyConflictTier.hardStop);
    expect(e.conflicts.single.kind, AllergyMatchKind.classMember);
    expect(e.conflicts.single.reactions, [AllergyReaction.anaphylaxis]);
    expect(e.documentedAnaphylaxis, isTrue);
  });

  test('a refusal without its detail is still a refusal', () {
    final e = AllergyConflictException.fromServerDetail(null, fallbackName: 'Ceftriaxone');
    expect(e.medicationName, 'Ceftriaxone');
    expect(e.conflicts, isEmpty);
    expect(e.fromServer, isTrue);
  });

  test('an order carries its reason out, and the server\'s snapshot back', () {
    final now = DateTime(2026, 9, 28);
    final order = MedicationOrder(
      id: 'm1',
      patientId: 'p1',
      encounterId: 'e1',
      planId: 'plan1',
      medicationId: 'Amoxicillin',
      medicationName: 'Amoxicillin',
      dose: '500',
      unit: 'mg',
      route: 'PO',
      startAt: now,
      createdAt: now,
      updatedAt: now,
      allergyOverrideReason: 'Tolerated in 2025',
      allergyConflicts: const [
        {'patient_allergy_id': 'pa1', 'tier': 'hardStop', 'match_kind': 'classMember', 'substance': 'Penicillins'},
      ],
      allergyCheckedAt: now,
      allergyOverrideById: 'u1',
    );
    final back = MedicationOrder.fromMap(order.toMap(), docId: 'm1');
    expect(back.allergyOverrideReason, 'Tolerated in 2025');
    expect(AllergyConflictEngine.snapshotOf(back.allergyConflicts).single.tier, AllergyConflictTier.hardStop);
    expect(back.allergyOverrideById, 'u1');
    expect(back.copyWith(clearAllergyOverride: true).allergyOverrideReason, isNull);
  });

  test('what a parent accepted is not asked again, unless it got worse', () {
    AllergyConflict c(String id, AllergyConflictTier tier) => AllergyConflict(
          allergyId: id,
          substance: id,
          kind: AllergyMatchKind.classMember,
          tier: tier,
          criticality: AllergyCriticality.high,
          verificationStatus: AllergyVerificationStatus.confirmed,
          explanation: '',
        );
    final parent = [c('a', AllergyConflictTier.hardStop), c('b', AllergyConflictTier.warning)];
    final now = [
      c('a', AllergyConflictTier.hardStop),
      c('b', AllergyConflictTier.hardStop),
      c('c', AllergyConflictTier.warning),
      c('d', AllergyConflictTier.info),
    ];
    expect(AllergyConflictEngine.unacknowledged(now, parent).map((x) => x.allergyId), ['b', 'c']);
  });
}
