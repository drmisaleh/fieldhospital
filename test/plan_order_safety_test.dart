import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/order_history.dart';
import 'package:icrc_fieldhospital/data/models/order_repeat.dart';
import 'package:icrc_fieldhospital/data/models/staged_medication_change.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/order_history_sheet.dart';

/// The Orders & Plan review's open items (2026-10-02): a held order's
/// replacement came into force, a plan closed over open orders, staged
/// medication changes landed half-applied, a readmission could not have an
/// Initial Management plan, and the order history asked the database again
/// on every rebuild.
final _now = DateTime(2026, 10, 2, 8);

ClinicalAction _held(ActionCategory category, Map<String, dynamic> fields) =>
    parseClinicalActionFromMap({
      'id': 'held1',
      'patientId': 'p1',
      'encounterId': 'e1',
      'planId': 'plan1',
      'actionCategory': category.name,
      'status': 'held',
      'releaseStatus': 'requested',
      'holdUntil': 'On arrival from theatre',
      'createdAt': _now.toUtc().toIso8601String(),
      'updatedAt': _now.toUtc().toIso8601String(),
      ...fields,
    });

ClinicalPlan _plan(String id, {String encounterId = 'e1', PlanType type = PlanType.wardRoundPlan}) =>
    ClinicalPlan(
      id: id,
      patientId: 'p1',
      encounterId: encounterId,
      title: type.displayName,
      planType: type,
      createdAt: _now,
      updatedAt: _now,
    );

MedicationOrder _drug(String id) => MedicationOrder(
      id: id,
      patientId: 'p1',
      encounterId: 'e1',
      planId: '',
      medicationId: 'para',
      medicationName: 'Paracetamol',
      dose: '1',
      unit: 'g',
      route: 'PO',
      startAt: _now,
      createdAt: _now,
      updatedAt: _now,
    );

void main() {
  group('a held order stays held when it is repeated or changed', () {
    test('Modify writes its replacement held until the same thing', () {
      final diet = _held(ActionCategory.nursingInstruction, {
        'instruction': 'Light diet',
        'kind': 'diet',
        'frequency': 'q8h',
      });
      final changed = modifiedStandingOrder(diet, {'frequency': 'q6h'}, now: _now);
      expect(changed.isHeld, isTrue,
          reason: 'in force at once, it would stop the nil by mouth still in force');
      expect(changed.holdUntil, 'On arrival from theatre');
      expect(changed.releaseStatus, isNotNull);
    });

    test('Repeat writes it held too', () {
      final obs = _held(ActionCategory.monitoring, {'parameter': 'Neuro obs', 'frequency': 'q1h'});
      final again = repeatOf(obs, planId: 'plan1', now: _now)!;
      expect(again.isHeld, isTrue);
      expect(again.holdUntil, 'On arrival from theatre');
    });
  });

  group('a plan is closed only once nothing in it is open', () {
    test('the database refuses it, naming what is open, and moves the status alone', () async {
      final db = MockDatabaseService();
      final id = await db.createClinicalPlanWithActions(
        plan: _plan(''),
        actions: [
          ProcedureActionOrder(
            id: '',
            patientId: 'p1',
            encounterId: 'e1',
            planId: '',
            createdAt: _now,
            updatedAt: _now,
            procedureName: 'Chest drain',
          ),
        ],
      );
      await expectLater(
        db.setClinicalPlanStatus(id, PlanStatus.completed),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('Chest drain'))),
      );
      expect((await db.getClinicalPlan(id))!.status, PlanStatus.active);

      final order = (await db.getActionsForEncounterStream('e1').first).single;
      await db.updateActionStatus(
        collectionName: order.actionCategory.collectionName,
        actionId: order.id,
        newStatus: 'completed',
      );
      await db.setClinicalPlanStatus(id, PlanStatus.completed);
      expect((await db.getClinicalPlan(id))!.status, PlanStatus.completed);
    });
  });

  group('staged medication changes are committed together or not at all', () {
    test('a change that cannot be made leaves no plan and no new drug', () async {
      final db = MockDatabaseService();
      final before = (await db.getPlansForEncounterStream('e1').first).length;
      await expectLater(
        db.commitMedicationChanges(
          plan: _plan('', type: PlanType.initialManagement),
          changes: [
            StagedMedicationChange(
              id: 's1',
              changeType: StagedMedicationChangeType.add,
              newOrder: _drug(''),
              clinicianName: 'Dr. Haddad',
            ),
            StagedMedicationChange(
              id: 's2',
              changeType: StagedMedicationChangeType.stop,
              originalOrder: _drug('gone'),
              clinicianName: 'Dr. Haddad',
            ),
          ],
        ),
        throwsA(isA<StateError>()),
      );
      expect((await db.getPlansForEncounterStream('e1').first).length, before);
      // The encounter's orders, medications among them.
      expect(await db.getActionsForEncounterStream('e1').first, isEmpty);
    });
  });

  group('the plan form', () {
    setUp(() {
      Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
      Get.put(PatientSessionRegistry());
    });
    tearDown(Get.reset);

    testWidgets('offers Initial Management on a readmission', (tester) async {
      Get.put<DatabaseService>(MockDatabaseService());
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
      await tester.pump(const Duration(milliseconds: 500));
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: ClinicalPlanForm(
            patientId: 'p1',
            encounterId: 'readmission',
            // The first admission's plan.
            existingPlans: [_plan('old', encounterId: 'first-admission', type: PlanType.initialManagement)],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey(PlanType.initialManagement)), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  });

  testWidgets('the order history asks the database once, however often it is rebuilt',
      (tester) async {
    final db = _CountingDb();
    Get.put<DatabaseService>(db);
    addTearDown(Get.reset);
    final order = _held(ActionCategory.monitoring, {'parameter': 'Neuro obs', 'frequency': 'q1h'});

    late StateSetter rebuild;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(builder: (context, setState) {
          rebuild = setState;
          return OrderHistorySheet(action: order);
        }),
      ),
    ));
    await tester.pumpAndSettle();
    rebuild(() {});
    await tester.pumpAndSettle();
    rebuild(() {});
    await tester.pumpAndSettle();
    expect(db.eventQueries, 1);
  });
}

class _CountingDb extends MockDatabaseService {
  int eventQueries = 0;

  @override
  Future<List<ActionEvent>> getActionEvents(String actionId) async {
    eventQueries++;
    return const [];
  }
}
