import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/diagnosis_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';

/// Records what the plan form saves.
class _SavesDb extends MockDatabaseService {
  final created = <List<ClinicalAction>>[];
  final placed = <List<ClinicalAction>>[];

  @override
  Future<String> createClinicalPlanWithActions({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
    String? requestId,
  }) async {
    created.add(actions);
    return 'new-plan';
  }

  @override
  Future<String> placeOrders({
    required String patientId,
    required String encounterId,
    required List<ClinicalAction> actions,
  }) async {
    placed.add(actions);
    return 'orders';
  }
}

final _at = DateTime(2026, 10, 7, 9);

DiagnosisModel _dx(String name, {String? encounterId, DiagnosisScope scope = DiagnosisScope.encounter}) =>
    DiagnosisModel(
      id: name,
      patientId: 'p1',
      encounterId: encounterId,
      scope: scope,
      diagnosisName: name,
      stage: scope == DiagnosisScope.chronicProblem ? DiagnosisStage.chronicCondition : DiagnosisStage.working,
      status: DiagnosisClinicalStatus.active,
      diagnosedById: 'u1',
      diagnosedByName: 'Dr Omar',
      createdAt: _at,
      updatedAt: _at,
    );

/// The order form chooses nothing clinical for the clinician: no priority
/// (in the ER either), no outcome or condition, no ticked checklist, and
/// Save with nothing filled in places nothing.
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  Future<_SavesDb> pumpForm(
    WidgetTester tester, {
    ActionCategory section = ActionCategory.laboratory,
    bool er = false,
    _SavesDb? db,
  }) async {
    db ??= _SavesDb();
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(
        body: ClinicalPlanForm(
          patientId: 'p1',
          encounterId: 'e1',
          initialCategory: section,
          isErEncounter: er,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return db;
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  bool selected(WidgetTester tester, String key) =>
      tester.widget<ChoiceChip>(find.byKey(Key(key))).selected;

  testWidgets('Save with nothing filled in or added places nothing', (tester) async {
    final db = await pumpForm(tester, section: ActionCategory.disposition);
    await tester.tap(find.text('Save & Dispatch Plan'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing to place'), findsOneWidget);
    await settle(tester);
    expect(db.created, isEmpty, reason: 'no disposition is staged on its own');
  });

  group('an ER encounter gets no priority chosen for it', () {
    for (final (section, prefix) in [
      (ActionCategory.laboratory, 'lab'),
      (ActionCategory.radiology, 'imaging'),
    ]) {
      testWidgets(section.name, (tester) async {
        await pumpForm(tester, section: section, er: true);
        for (final p in ActionPriority.values) {
          expect(selected(tester, '$prefix-priority-${p.name}'), isFalse, reason: p.name);
        }
        expect(find.byKey(Key('$prefix-priority-unset')), findsOneWidget);
        await settle(tester);
      });
    }

    testWidgets('surgery', (tester) async {
      await pumpForm(tester, section: ActionCategory.surgery, er: true);
      for (final u in ['elective', 'urgent', 'emergency']) {
        expect(selected(tester, 'surgery-urgency-$u'), isFalse, reason: u);
      }
      for (final s in ['morning', 'evening', 'custom', 'queue']) {
        expect(selected(tester, 'surgery-session-$s'), isFalse, reason: s);
      }
      expect(find.text('Choose the day'), findsOneWidget, reason: 'no day is chosen either');
      expect(selected(tester, 'surgery-surgeon-on-duty'), isFalse);
      expect(selected(tester, 'surgery-surgeon-tbd'), isFalse);
      await settle(tester);
    });

    testWidgets('a lab request is not added until its priority is chosen', (tester) async {
      final db = await pumpForm(tester, er: true);
      await tester.ensureVisible(find.text('CBC'));
      await tester.tap(find.text('CBC'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save & Dispatch Plan'));
      await tester.pumpAndSettle();
      expect(find.text('Choose the priority of the lab request.'), findsOneWidget);
      await settle(tester);
      expect(db.created, isEmpty);

      await tester.tap(find.byKey(const Key('lab-priority-stat')));
      await tester.tap(find.text('Save & Dispatch Plan'));
      await settle(tester);
      final lab = db.created.single.single as LabActionOrder;
      expect(lab.priority, ActionPriority.stat);
      expect(lab.tests, ['CBC']);
    });
  });

  testWidgets('imaging, monitoring and nursing open with nothing filled in', (tester) async {
    for (final (section, key) in [
      (ActionCategory.radiology, 'imaging-body-site'),
      (ActionCategory.monitoring, 'monitoring-parameter'),
      (ActionCategory.monitoring, 'monitoring-frequency-field'),
      (ActionCategory.nursingInstruction, 'nursing-instruction'),
    ]) {
      await pumpForm(tester, section: section);
      expect(tester.widget<TextField>(find.byKey(Key(key))).controller!.text, isEmpty, reason: key);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      Get.reset();
      Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
      Get.put(PatientSessionRegistry());
    }
  });

  group('the disposition', () {
    testWidgets('starts with no outcome, no condition and an unticked checklist', (tester) async {
      await pumpForm(tester, section: ActionCategory.disposition);
      for (final o in EncounterDisposition.values) {
        final chip = find.byKey(Key('disposition-${o.name}'));
        if (chip.evaluate().isEmpty) continue;
        expect(tester.widget<ChoiceChip>(chip).selected, isFalse, reason: o.name);
      }
      for (final c in ['Stable', 'Improved', 'Good', 'Guarded', 'Critical']) {
        expect(selected(tester, 'disposition-condition-$c'), isFalse, reason: c);
      }

      await tester.tap(find.byKey(const Key('disposition-dischargeHome')));
      await tester.pumpAndSettle();
      for (final item in [
        'Vitals Stable (<2h)',
        'Lines / Cannulas Removed',
        'Meds & Wound Care Explained',
        'Follow-up / Alarms Communicated',
      ]) {
        expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, item)).selected, isFalse, reason: item);
      }
      await settle(tester);
    });

    testWidgets('saves only the checklist items ticked, and needs its condition', (tester) async {
      final db = await pumpForm(tester, section: ActionCategory.disposition);
      await tester.tap(find.byKey(const Key('disposition-dischargeHome')));
      await tester.pumpAndSettle();
      final add = find.text('Add ${ActionCategory.disposition.displayName} Action');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.text('Choose the condition the patient is leaving in.'), findsOneWidget);
      await settle(tester);

      await tester.tap(find.byKey(const Key('disposition-condition-Stable')));
      final vitals = find.widgetWithText(FilterChip, 'Vitals Stable (<2h)');
      await tester.ensureVisible(vitals);
      await tester.tap(vitals);
      await tester.pumpAndSettle();
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save & Dispatch Plan'));
      await settle(tester);

      final order = db.created.single.single as DispositionActionOrder;
      expect(order.disposition, EncounterDisposition.dischargeHome);
      expect(order.conditionAtDisposition, 'Stable');
      expect(order.checklistItems, ['Vitals Stable (<2h)'], reason: 'only what was ticked');
    });
  });

  group('pre-op diagnoses', () {
    testWidgets("are this encounter's own, never another encounter's the shared controller holds",
        (tester) async {
      final db = _SavesDb();
      await tester.runAsync(() async {
        await db.addDiagnosis(_dx('Acute appendicitis', encounterId: 'e1'));
        await db.addDiagnosis(_dx('Old tibial fracture', encounterId: 'e-old'));
      });
      // The one controller serves every chart: here it still holds another
      // encounter's diagnoses, and this patient's chronic problem.
      final dx = Get.put(DiagnosisController());
      dx.currentPatientId = 'p1';
      dx.encounterDiagnoses.assignAll([_dx('Left femur fracture', encounterId: 'e-other')]);
      dx.loadedEncounterId.value = 'e-other';
      dx.patientChronicProblems.assignAll([_dx('Diabetes', scope: DiagnosisScope.chronicProblem)]);

      await pumpForm(tester, section: ActionCategory.surgery, db: db);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('surgery-diagnosis-Left femur fracture')), findsNothing);
      expect(find.byKey(const Key('surgery-diagnosis-Old tibial fracture')), findsNothing);
      final own = find.byKey(const Key('surgery-diagnosis-Acute appendicitis'));
      expect(own, findsOneWidget);
      expect(tester.widget<FilterChip>(own).selected, isTrue);
      final chronic = find.byKey(const Key('surgery-diagnosis-Diabetes'));
      expect(chronic, findsOneWidget, reason: 'offered');
      expect(tester.widget<FilterChip>(chronic).selected, isFalse, reason: 'but not chosen');
      await settle(tester);
    });
  });
}
