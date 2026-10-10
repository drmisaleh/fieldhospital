// The ER card offers each action to whoever the database lets take it:
// re-triage with triage_patient, a room move and edits with
// edit_encounter, ending the visit with whatever execute_encounter_discharge
// accepts. Somebody with none of them may only look.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/checkpoint_form.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/ward_order_signals_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/er_visit_card.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  late MockDatabaseService db;

  Future<void> pumpCard(
    WidgetTester tester,
    ClinicalService visit, {
    String as = 'admin@icrc-hospital.org',
    Future<void> Function()? seed,
    bool signals = false,
    CheckpointDueSummary? carePrompts,
  }) async {
    final auth = MockAuthService();
    Get.put<AuthService>(auth);
    final authCtrl = Get.put(AuthController(AuthRepository(auth)));
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    await tester.runAsync(() async {
      await auth.login(as, 'pw');
      await authCtrl.loadRolesCache();
      await seed?.call();
    });
    Get.put(PatientController(PatientRepository(db)));
    Get.put(DashboardController());
    if (signals) {
      WardOrderSignalsController.retain(ServiceType.er);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    }
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: SingleChildScrollView(
          child: ErVisitCard(
            visit: visit,
            patient: null,
            isMobile: false,
            carePrompts: carePrompts,
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
  }

  ClinicalService visit({ErTriageLevel? triage, bool closed = false}) => ClinicalService(
        id: 'v1',
        patientId: 'p1',
        type: ServiceType.er,
        timestamp: DateTime.now().subtract(const Duration(hours: 1)),
        triageLevel: triage,
        dischargeDateTime: closed ? DateTime.now() : null,
        disposition: closed ? EncounterDisposition.dischargeHome : null,
      );

  testWidgets('a clinician may re-triage, move and end an open visit', (tester) async {
    await pumpCard(tester, visit(triage: ErTriageLevel.urgent));
    expect(find.byKey(const Key('er-retriage-v1')), findsOneWidget);
    expect(find.text('Re-triage'), findsOneWidget);
    expect(find.byKey(const Key('er-move-room-v1')), findsOneWidget);
    expect(find.byKey(const Key('er-end-visit-v1')), findsOneWidget);
  });

  testWidgets('an untriaged visit offers triage, not re-triage', (tester) async {
    await pumpCard(tester, visit());
    expect(find.text('Triage'), findsOneWidget);
  });

  testWidgets('somebody with none of the rights may only look', (tester) async {
    await pumpCard(tester, visit(triage: ErTriageLevel.urgent), as: 'xray@icrc-hospital.org');
    expect(find.byKey(const Key('er-retriage-v1')), findsNothing);
    expect(find.byKey(const Key('er-move-room-v1')), findsNothing);
    expect(find.byKey(const Key('er-end-visit-v1')), findsNothing);
    expect(find.text('View Record'), findsOneWidget);
  });

  testWidgets('a closed visit offers no edit', (tester) async {
    await pumpCard(tester, visit(triage: ErTriageLevel.urgent, closed: true));
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Edit Clinical'), findsNothing);
    expect(find.byKey(const Key('er-retriage-v1')), findsNothing);
  });

  testWidgets('the card says which care prompts are due', (tester) async {
    await pumpCard(
      tester,
      visit(triage: ErTriageLevel.urgent),
      carePrompts: CheckpointDueSummary(
        encounterId: 'v1',
        toFill: 1,
        holding: 1,
        dueSince: DateTime.now().subtract(const Duration(hours: 2)),
      ),
    );
    expect(find.byKey(const Key('care-prompts-due-v1')), findsOneWidget);
    expect(find.textContaining('1 care prompt due'), findsOneWidget);
  });

  testWidgets('the card shows how long the patient has been in the ER', (tester) async {
    await pumpCard(tester, visit(triage: ErTriageLevel.urgent));
    expect(find.text('In the ER 60 min'), findsNothing);
    expect(find.textContaining('In the ER 1 h 0'), findsOneWidget);
  });

  testWidgets('a clinician says they have seen the patient, once', (tester) async {
    late ClinicalService stored;
    await pumpCard(tester, visit(triage: ErTriageLevel.urgent));
    await tester.runAsync(() async {
      final id = await db.addEncounter(visit(triage: ErTriageLevel.urgent).copyWith(id: 'v1'));
      expect(id, 'v1');
    });
    expect(find.byKey(const Key('er-not-seen-v1')), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('er-seen-v1')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      stored = (await db.getEncountersStream('p1').first).single;
    });
    expect(stored.seenAt, isNotNull);
    expect(stored.seenByName, isNotNull);
  });

  testWidgets('an open visit shows a disposition waiting, critical vitals, and their age', (tester) async {
    final v = visit(triage: ErTriageLevel.immediate);
    await pumpCard(tester, v, signals: true, seed: () async {
      await db.addEncounter(v);
      await db.addVitalEntry(VitalEntry(
        id: '',
        patientId: 'p1',
        encounterId: 'v1',
        timestamp: DateTime.now().subtract(const Duration(minutes: 20)),
        spo2: 78,
        heartRate: 150,
      ));
      await db.createClinicalPlanWithActions(
        plan: ClinicalPlan(
          id: 'plan1',
          patientId: 'p1',
          encounterId: 'v1',
          title: 'Disposition',
          planType: PlanType.dispositionPlan,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        actions: [
          DispositionActionOrder(
            id: 'd1',
            patientId: 'p1',
            encounterId: 'v1',
            planId: 'plan1',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
            disposition: EncounterDisposition.inpatientAdmission,
          ),
        ],
      );
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('er-awaiting-v1')), findsOneWidget);
    expect(find.byKey(const Key('er-critical-vitals-v1')), findsOneWidget);
    expect(find.textContaining('Vitals 2'), findsOneWidget);
    // The board lets the feed go when it leaves the screen.
    WardOrderSignalsController.release(ServiceType.er);
    expect(Get.isRegistered<WardOrderSignalsController>(), isFalse);
  });

  testWidgets('an imaging study booked for a time says when, the soonest first', (tester) async {
    final v = visit(triage: ErTriageLevel.urgent);
    final now = DateTime.now();
    RadiologyActionOrder study(String id, String site, String status, DateTime? at) =>
        RadiologyActionOrder(
          id: id,
          patientId: 'p1',
          encounterId: 'v1',
          planId: 'plan1',
          createdAt: now,
          updatedAt: now,
          status: status,
          modality: 'X-ray',
          bodySite: site,
          scheduledAt: at,
        );
    await pumpCard(tester, v, signals: true, seed: () async {
      await db.addEncounter(v);
      await db.createClinicalPlanWithActions(
        plan: ClinicalPlan(
          id: 'plan1',
          patientId: 'p1',
          encounterId: 'v1',
          title: 'Imaging',
          planType: PlanType.initialManagement,
          createdAt: now,
          updatedAt: now,
        ),
        actions: [
          study('later', 'Pelvis', 'scheduled', now.add(const Duration(hours: 3))),
          study('sooner', 'Chest', 'scheduled', now.add(const Duration(minutes: 40))),
          // Only requested, or booked before a time was asked: nothing to say.
          study('asked', 'Spine', 'requested', null),
          study('untimed', 'Skull', 'scheduled', null),
        ],
      );
    });
    await tester.pump(const Duration(milliseconds: 300));

    final sooner = find.byKey(const Key('er-booked-sooner'));
    final later = find.byKey(const Key('er-booked-later'));
    expect(sooner, findsOneWidget);
    expect(later, findsOneWidget);
    expect(find.descendant(of: sooner, matching: find.textContaining('X-ray Chest')), findsOneWidget);
    expect(find.descendant(of: sooner, matching: find.textContaining('in ')), findsOneWidget);
    expect(tester.getTopLeft(sooner).dx <= tester.getTopLeft(later).dx ||
        tester.getTopLeft(sooner).dy < tester.getTopLeft(later).dy, isTrue);
    expect(find.byKey(const Key('er-booked-asked')), findsNothing);
    expect(find.byKey(const Key('er-booked-untimed')), findsNothing);
    WardOrderSignalsController.release(ServiceType.er);
  });

  testWidgets('a visit with no vitals says so', (tester) async {
    await pumpCard(tester, visit(triage: ErTriageLevel.urgent));
    expect(find.byKey(const Key('er-no-vitals-v1')), findsOneWidget);
  });

  testWidgets('the card says why the patient came', (tester) async {
    await pumpCard(tester, visit(triage: ErTriageLevel.urgent).copyWith(chiefComplaint: 'Burns to both hands'));
    expect(find.byKey(const Key('er-complaint-v1')), findsOneWidget);
    expect(find.text('Burns to both hands'), findsOneWidget);
  });
}
