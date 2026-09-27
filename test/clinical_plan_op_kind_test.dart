import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

/// A new drug staged from the prescribing form reaches the plan labelled
/// 'add'. create_clinical_plan knows it as a start; until the label was
/// mapped, the plan saved and the drug did not.
void main() {
  group('MedicationActionOrder.planKindOf', () {
    test('a new drug, however labelled, is a start', () {
      for (final label in ['add', 'start', 'new', 'ADD', ' Start ']) {
        expect(MedicationActionOrder.planKindOf(label), 'start', reason: label);
      }
    });

    test('dose, frequency and route changes are an adjust', () {
      for (final label in [
        'adjust',
        'increaseDose',
        'reduceDose',
        'changeFrequency',
        'changeRoute',
      ]) {
        expect(MedicationActionOrder.planKindOf(label), 'adjust', reason: label);
      }
    });

    test('hold, resume and stop are themselves', () {
      for (final label in ['hold', 'resume', 'stop']) {
        expect(MedicationActionOrder.planKindOf(label), label);
      }
    });

    test('anything else has no change', () {
      expect(MedicationActionOrder.planKindOf('reorder'), isNull);
      expect(MedicationActionOrder.planKindOf(''), isNull);
    });
  });

  group('createClinicalPlanWithActions', () {
    final now = DateTime.now();

    ClinicalPlan plan() => ClinicalPlan(
          id: '',
          patientId: 'patient-1',
          encounterId: 'encounter-1',
          title: 'Ward round',
          planType: PlanType.wardRoundPlan,
          summary: '',
          createdAt: now,
          updatedAt: now,
        );

    MedicationOrder order() => MedicationOrder(
          id: '',
          patientId: 'patient-1',
          encounterId: 'encounter-1',
          planId: '',
          medicationId: 'Ceftriaxone',
          medicationName: 'Ceftriaxone',
          dose: '1',
          unit: 'g',
          route: 'IV',
          startAt: now,
          createdAt: now,
          updatedAt: now,
        );

    test('a drug staged from the prescribing form is saved', () async {
      final db = MockDatabaseService();
      final staged = MedicationActionOrder.fromMedicationOrder(order());
      expect(staged.orderType, 'add');

      await db.createClinicalPlanWithActions(plan: plan(), actions: [staged]);

      final orders =
          await db.getActiveMedicationOrdersStream().first;
      expect(orders.map((o) => o.medicationName), contains('Ceftriaxone'));
    });

    test('an unknown change refuses the whole plan', () async {
      final db = MockDatabaseService();
      final good = MedicationActionOrder.fromMedicationOrder(order());
      final bad = MedicationActionOrder(
        id: '',
        patientId: 'patient-1',
        encounterId: 'encounter-1',
        planId: '',
        createdAt: now,
        updatedAt: now,
        orderType: 'reorder',
        medication: 'Metronidazole',
        dose: '500 mg',
        route: 'IV',
        frequency: 'TDS',
      );

      await expectLater(
        db.createClinicalPlanWithActions(plan: plan(), actions: [good, bad]),
        throwsArgumentError,
      );
      final orders =
          await db.getActiveMedicationOrdersStream().first;
      expect(orders, isEmpty);
    });
  });
}
