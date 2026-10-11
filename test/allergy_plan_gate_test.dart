// The plan-shaped order paths - clinical plan form, ER STAT, burns, OPD and
// MCI quick orders - save through create_clinical_plan and never passed the
// medication controller's allergy check. submitClinicalPlanWithAllergyGate
// is that check for them (docs/allergy-design.md).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/data/models/clinical_action_models.dart';
import 'package:fieldhospital/data/models/allergen_catalog.dart';
import 'package:fieldhospital/data/models/clinical_plan_model.dart';
import 'package:fieldhospital/data/models/patient.dart';
import 'package:fieldhospital/data/models/patient_allergy.dart';
import 'package:fieldhospital/data/services/database_service.dart';
import 'package:fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:fieldhospital/ui/features/patient/widgets/allergy_plan_gate.dart';

/// The patient list the gate reads a patient's allergy status from.
class _Patients extends GetxController implements PatientController {
  _Patients(Patient p) : patients = <Patient>[p].obs;

  @override
  final RxList<Patient> patients;

  @override
  AllergyCatalog get allergyCatalog => AllergyCatalog.seeded;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late MockDatabaseService db;
  final now = DateTime(2026, 9, 28, 10);

  setUp(() {
    Get.reset();
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
  });

  tearDown(Get.reset);

  ClinicalPlan plan() => ClinicalPlan(
        id: '',
        patientId: 'p1',
        encounterId: 'e1',
        title: 'ER STAT',
        planType: PlanType.initialManagement,
        summary: '',
        createdAt: now,
        updatedAt: now,
      );

  // Built the way the ER STAT presets build theirs: no underlying order.
  MedicationActionOrder stat(String drug, String dose) => MedicationActionOrder(
        id: '',
        patientId: 'p1',
        encounterId: 'e1',
        planId: '',
        createdAt: now,
        updatedAt: now,
        orderType: 'start',
        medication: drug,
        dose: dose,
        route: 'IV',
        frequency: 'STAT',
      );

  Future<void> opioidAllergy(WidgetTester tester) => tester.runAsync(() => db.addPatientAllergy(PatientAllergy(
        patientId: 'p1',
        allergenCode: 'opioids',
        substance: '',
        reactions: const [AllergyReaction.angioedema],
        recordedAt: now,
      )));

  Future<List<MedicationOrder>> orders(WidgetTester tester) async =>
      (await tester.runAsync(() => db.getActiveMedicationOrdersStream().first))!;

  Future<void> pumpButton(
    WidgetTester tester,
    List<ClinicalAction> actions,
    List<String?> results, {
    ClinicalPlan? into,
  }) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              results.add(await submitClinicalPlanWithAllergyGate(
                context,
                db: db,
                plan: into ?? plan(),
                actions: actions,
                intoExistingPlan: into != null,
              ));
            },
            child: const Text('save'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('save'));
    await tester.pumpAndSettle();
  }

  testWidgets('an ER STAT opioid for an opioid-allergic patient asks, and cancelling saves nothing',
      (tester) async {
    await opioidAllergy(tester);
    final results = <String?>[];
    await pumpButton(tester, [stat('Morphine', '5 mg')], results);

    expect(find.byKey(const Key('allergy-override-dialog')), findsOneWidget);
    expect(find.text('Documented severe allergy'), findsOneWidget);
    await tester.tap(find.byKey(const Key('allergy-override-cancel')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(results, [null]);
    expect(await orders(tester), isEmpty);
  });

  testWidgets('a reason saves the plan', (tester) async {
    await opioidAllergy(tester);
    final results = <String?>[];
    await pumpButton(tester, [stat('Morphine', '5 mg')], results);

    await tester.enterText(find.byKey(const Key('allergy-override-reason')), 'Angioedema history doubtful; monitored in resus');
    await tester.tap(find.byKey(const Key('allergy-override-confirm')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(results.single, isNotNull);
    expect((await orders(tester)).map((o) => o.medicationName), contains('Morphine'));
  });

  testWidgets('two conflicting drugs in one plan ask once', (tester) async {
    await opioidAllergy(tester);
    final results = <String?>[];
    await pumpButton(tester, [stat('Morphine', '5 mg'), stat('Fentanyl', '50 mcg'), stat('Paracetamol', '1 g')], results);

    expect(find.byKey(const Key('allergy-override-dialog')), findsOneWidget);
    expect(find.text('Morphine runs into the allergy record:'), findsOneWidget);
    expect(find.text('Fentanyl runs into the allergy record:'), findsOneWidget);
    expect(find.textContaining('Paracetamol runs into'), findsNothing);
  });

  testWidgets('a drug added to an existing plan asks the same way, and lands there', (tester) async {
    await opioidAllergy(tester);
    final existingId = (await tester.runAsync(
      () => db.createClinicalPlanWithActions(plan: plan(), actions: const []),
    ))!;
    final existing = (await tester.runAsync(() => db.getClinicalPlan(existingId)))!;
    final results = <String?>[];
    await pumpButton(tester, [stat('Morphine', '5 mg')], results, into: existing);

    expect(find.byKey(const Key('allergy-override-dialog')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('allergy-override-reason')), 'Monitored in resus');
    await tester.tap(find.byKey(const Key('allergy-override-confirm')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(results.single, existingId);
    final morphine = (await orders(tester)).singleWhere((o) => o.medicationName == 'Morphine');
    expect(morphine.planId, existingId, reason: 'into the plan, not a new one');
    expect(
      (await tester.runAsync(() => db.getPlansForEncounterStream('e1').first))!,
      hasLength(1),
    );
  });

  testWidgets('a plan with nothing on the record saves without asking', (tester) async {
    final results = <String?>[];
    await pumpButton(tester, [stat('Morphine', '5 mg')], results);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('allergy-override-dialog')), findsNothing);
    expect(results.single, isNotNull);
  });

  group('allergies never recorded', () {
    // Nothing on the record to compare a drug with: STAT morphine went to a
    // patient whose banner said "Allergies not recorded" (ER walkthrough,
    // 2026-10-10). The gate now asks first.
    Future<void> notAsked(WidgetTester tester) => tester.runAsync(() async {
          final p = Patient(
            id: 'p1',
            name: 'ER Walkthrough Test',
            dateOfBirth: DateTime(2001),
            nationalId: 'T1',
            gender: Gender.male,
            phoneNumbers: const [],
            createdAt: now,
            updatedAt: now,
          );
          await db.addPatient(p);
          Get.put<PatientController>(_Patients(p.copyWith(allergyStatus: PatientAllergyStatus.unknown)));
        });

    testWidgets('asks, and "No known allergies" records NKDA and places the order', (tester) async {
      await notAsked(tester);
      final results = <String?>[];
      await pumpButton(tester, [stat('Morphine', '5 mg')], results);

      expect(find.text('Allergies not recorded'), findsOneWidget);
      await tester.tap(find.byKey(const Key('allergy-gate-nkda')));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      final patient = (await tester.runAsync(() => db.getPatientsOnce()))!.firstWhere((p) => p.id == 'p1');
      expect(patient.allergyStatus, PatientAllergyStatus.nkda);
      expect(results.single, isNotNull);
      expect((await orders(tester)).single.instructions ?? '', isNot(contains('not asked')));
    });

    testWidgets('nobody to ask: the order goes with the reason on it', (tester) async {
      await notAsked(tester);
      final results = <String?>[];
      await pumpButton(tester, [stat('Morphine', '5 mg')], results);

      // Not without a reason.
      await tester.tap(find.byKey(const Key('allergy-gate-without')));
      await tester.pumpAndSettle();
      expect(find.text('Allergies not recorded'), findsOneWidget);

      await tester.tap(find.text('Unconscious or unable to speak'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('allergy-gate-without')));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(results.single, isNotNull);
      expect((await orders(tester)).single.instructions,
          contains('Allergies not asked before ordering: Unconscious or unable to speak'));
    });

    testWidgets('cancelling orders nothing', (tester) async {
      await notAsked(tester);
      final results = <String?>[];
      await pumpButton(tester, [stat('Morphine', '5 mg')], results);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(results, [null]);
      expect(await orders(tester), isEmpty);
    });
  });
}
