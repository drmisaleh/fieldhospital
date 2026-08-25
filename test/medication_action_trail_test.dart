import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

void main() {
  group('Medication Action Trail & Plan Stream Tests', () {
    test('MedicationActionOrder properly populates origin metadata from ActionLog', () {
      final now = DateTime.now();
      final originOrder = MedicationOrder(
        id: 'med-order-1',
        patientId: 'patient-1',
        encounterId: 'encounter-1',
        planId: 'plan-admission',
        medicationId: 'amoxicillin',
        medicationName: 'Amoxicillin',
        dose: '500',
        unit: 'mg',
        route: 'PO',
        startAt: now.subtract(const Duration(days: 2)),
        createdAt: now.subtract(const Duration(days: 2)),
        updatedAt: now.subtract(const Duration(days: 2)),
      );

      final holdLog = MedicationOrderActionLog(
        id: 'action-log-1',
        medicationOrderId: originOrder.id,
        medicationName: originOrder.medicationName,
        actionType: MedicationOrderActionType.hold,
        performedById: 'doc-123',
        performedAt: now,
        reason: 'Holding for renal labs',
        planId: 'plan-ward-round',
      );

      final action = MedicationActionOrder.fromOrderActionLog(
        holdLog,
        originOrder: originOrder,
        originPlanTitle: 'Admission Plan',
      );

      expect(action.orderType, equals('hold'));
      expect(action.medication, equals('Amoxicillin'));
      expect(action.actionReason, equals('Holding for renal labs'));
      expect(action.originPlanTitle, equals('Admission Plan'));
      expect(action.originStartedAt, equals(originOrder.startAt));
      expect(action.originStartedById, equals('doc-123'));
      expect(action.requestedById, equals('doc-123'));
      expect(action.actionLogId, equals('action-log-1'));
      expect(action.status, equals('on_hold'));
    });

    test('DatabaseService getActionsForPlanStream streams orders and lifecycle actions with origin', () async {
      final db = MockDatabaseService();
      final now = DateTime.now();

      // Create Plan 1 (Admission Plan)
      final plan1 = ClinicalPlan(
        id: 'plan-1',
        patientId: 'patient-1',
        encounterId: 'encounter-1',
        title: 'Initial Admission Plan',
        planType: PlanType.initialManagement,
        summary: 'Admit and start antibiotics',
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(days: 1)),
      );
      await db.createClinicalPlanWithActions(plan: plan1, actions: []);

      // Create Medication Order under Plan 1
      final order1 = MedicationOrder(
        id: 'order-1',
        patientId: 'patient-1',
        encounterId: 'encounter-1',
        planId: plan1.id,
        medicationId: 'ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '1',
        unit: 'g',
        route: 'IV',
        startAt: now.subtract(const Duration(days: 1)),
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(days: 1)),
      );
      await db.createMedicationOrder(order1);

      // Verify Plan 1 stream includes order1
      final plan1Actions = await db.getActionsForPlanStream(plan1.id).first;
      expect(plan1Actions.length, equals(1));
      expect(plan1Actions.first, isA<MedicationActionOrder>());
      final plan1MedAction = plan1Actions.first as MedicationActionOrder;
      expect(plan1MedAction.medication, equals('Ceftriaxone'));
      expect(plan1MedAction.orderType, equals('start'));

      // Create Plan 2 (Ward Round Plan)
      final plan2 = ClinicalPlan(
        id: 'plan-2',
        patientId: 'patient-1',
        encounterId: 'encounter-1',
        title: 'Day 2 Ward Round Plan',
        planType: PlanType.wardRoundPlan,
        summary: 'Hold IV antibiotics pre-op',
        createdAt: now,
        updatedAt: now,
      );
      await db.createClinicalPlanWithActions(plan: plan2, actions: []);

      // Plan 2 holds order-1
      await db.logMedicationOrderAction(
        MedicationOrderActionLog(
          id: 'action-hold-1',
          medicationOrderId: order1.id,
          medicationName: order1.medicationName,
          actionType: MedicationOrderActionType.hold,
          performedById: 'user-456',
          performedAt: now,
          reason: 'NPO Pre-op hold',
          planId: plan2.id,
        ),
      );

      // Verify Plan 2 stream receives the hold action with origin info linked to Plan 1
      final plan2Actions = await db.getActionsForPlanStream(plan2.id).first;
      expect(plan2Actions.length, equals(1));
      expect(plan2Actions.first, isA<MedicationActionOrder>());
      final plan2MedAction = plan2Actions.first as MedicationActionOrder;
      expect(plan2MedAction.medication, equals('Ceftriaxone'));
      expect(plan2MedAction.orderType, equals('hold'));
      expect(plan2MedAction.actionReason, equals('NPO Pre-op hold'));
      expect(plan2MedAction.originPlanTitle, equals('Initial Admission Plan'));
      expect(plan2MedAction.originStartedAt, equals(order1.startAt));

      // Create Plan 3 (Post-Op Plan that RESUMES order-1)
      final plan3 = ClinicalPlan(
        id: 'plan-3',
        patientId: 'patient-1',
        encounterId: 'encounter-1',
        title: 'Day 3 Post-Op Plan',
        planType: PlanType.postOpPlan,
        summary: 'Resume IV antibiotics post-op',
        createdAt: now.add(const Duration(days: 1)),
        updatedAt: now.add(const Duration(days: 1)),
      );
      await db.createClinicalPlanWithActions(plan: plan3, actions: []);

      // Plan 3 resumes order-1
      await db.logMedicationOrderAction(
        MedicationOrderActionLog(
          id: 'action-resume-1',
          medicationOrderId: order1.id,
          medicationName: order1.medicationName,
          actionType: MedicationOrderActionType.resume,
          performedById: 'user-789',
          performedAt: now.add(const Duration(days: 1)),
          reason: 'Post-op resumption',
          planId: plan3.id,
        ),
      );

      // Verify Plan 3 stream receives the RESUME action
      final plan3Actions = await db.getActionsForPlanStream(plan3.id).first;
      expect(plan3Actions.length, equals(1));
      final plan3MedAction = plan3Actions.first as MedicationActionOrder;
      expect(plan3MedAction.orderType, equals('resume'));
      expect(plan3MedAction.originPlanTitle, equals('Initial Admission Plan'));

      // Crucial: Verify Plan 1 STILL shows START and Plan 2 STILL shows HOLD
      final plan1Recheck = await db.getActionsForPlanStream(plan1.id).first;
      expect(plan1Recheck.length, equals(1));
      expect((plan1Recheck.first as MedicationActionOrder).orderType, equals('start'));

      final plan2Recheck = await db.getActionsForPlanStream(plan2.id).first;
      expect(plan2Recheck.length, equals(1));
      expect((plan2Recheck.first as MedicationActionOrder).orderType, equals('hold'));
    });
  });
}
