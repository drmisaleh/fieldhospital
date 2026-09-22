import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/operation_theater.dart';
import 'package:icrc_fieldhospital/data/models/role_definition.dart';
import 'package:icrc_fieldhospital/data/models/surgical_dossier_models.dart';
import 'package:icrc_fieldhospital/data/models/surgical_record.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/surgery_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/surgery/controllers/surgery_controller.dart';
import 'package:icrc_fieldhospital/ui/features/surgery/views/surgical_dossier_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WHO Surgical Safety Checklist Unit Tests', () {
    test('SignInChecklist, TimeOutChecklist, SignOutChecklist completion logic', () {
      const signIn = SignInChecklist(
        patientConfirmed: true,
        siteMarked: true,
        anesthesiaCheckDone: true,
        pulseOxOn: true,
      );
      expect(signIn.isComplete, isTrue);

      const incompleteSignIn = SignInChecklist(
        patientConfirmed: true,
        siteMarked: false,
      );
      expect(incompleteSignIn.isComplete, isFalse);

      const timeOut = TimeOutChecklist(
        teamIntroduced: true,
        patientProcedureConfirmed: true,
        surgeonCriticalReviewed: true,
        anesthesiaCriticalReviewed: true,
        nurseSterilityReviewed: true,
      );
      expect(timeOut.isComplete, isTrue);

      const signOut = SignOutChecklist(
        procedureConfirmed: true,
        countsCorrect: true,
        specimenLabeled: true,
        recoveryKeyConcernsReviewed: true,
      );
      expect(signOut.isComplete, isTrue);
    });

    test('WhoSurgicalChecklist serialization and copyWith', () {
      final checklist = WhoSurgicalChecklist(
        id: 'who_1',
        surgeryId: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        signIn: const SignInChecklist(patientConfirmed: true, siteMarked: true, anesthesiaCheckDone: true, pulseOxOn: true),
        timeOut: const TimeOutChecklist(teamIntroduced: true, patientProcedureConfirmed: true, surgeonCriticalReviewed: true, anesthesiaCriticalReviewed: true, nurseSterilityReviewed: true),
        signOut: const SignOutChecklist(procedureConfirmed: true, countsCorrect: true, specimenLabeled: true, recoveryKeyConcernsReviewed: true),
        signInCompleted: true,
        timeOutCompleted: true,
        signOutCompleted: true,
        createdAt: DateTime(2026, 8, 31, 10, 0),
        updatedAt: DateTime(2026, 8, 31, 12, 0),
      );

      expect(checklist.isFullyComplete, isTrue);
      final map = checklist.toMap();
      final fromMap = WhoSurgicalChecklist.fromMap(map);

      expect(fromMap.id, 'who_1');
      expect(fromMap.surgeryId, 'surg_1');
      expect(fromMap.signIn.patientConfirmed, isTrue);
      expect(fromMap.isFullyComplete, isTrue);
    });
  });

  group('Surgical Anesthesia Record Unit Tests', () {
    test('Anesthesia Record calculations & serialization', () {
      final anes = SurgicalAnesthesiaRecord(
        id: 'anes_1',
        surgeryId: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        asaGrade: 'ASA III',
        isEmergency: true,
        crystalloidsMl: 1500,
        colloidsMl: 500,
        bloodProductsMl: 300,
        estimatedBloodLossMl: 400,
        urineOutputMl: 250,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      expect(anes.effectiveAsaDisplay, 'ASA III (E)');
      expect(anes.totalFluidsInMl, 2300); // 1500 + 500 + 300
      expect(anes.netFluidBalanceMl, 1650); // 2300 - 650

      final map = anes.toMap();
      final fromMap = SurgicalAnesthesiaRecord.fromMap(map);
      expect(fromMap.asaGrade, 'ASA III');
      expect(fromMap.isEmergency, isTrue);
      expect(fromMap.totalFluidsInMl, 2300);
      expect(fromMap.netFluidBalanceMl, 1650);
    });
  });

  group('Perioperative Nurse & Counts Record Unit Tests', () {
    test('Surgical Counts calculation and verification', () {
      const spongeCount = SurgicalCountItem(
        itemName: 'Laparotomy Sponges',
        initialCount: 10,
        addedCount: 5,
        finalCount: 15,
        isCorrect: true,
      );

      expect(spongeCount.totalExpected, 15);
      expect(spongeCount.finalCount == spongeCount.totalExpected, isTrue);

      final nurse = PerioperativeNurseRecord(
        id: 'nurse_1',
        surgeryId: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        scrubNurseName: 'Nurse Sarah',
        countsCorrect: true,
        countsData: const [spongeCount],
        woundClassification: 'Class II (Clean-Contaminated)',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final map = nurse.toMap();
      final fromMap = PerioperativeNurseRecord.fromMap(map);
      expect(fromMap.scrubNurseName, 'Nurse Sarah');
      expect(fromMap.countsData.first.totalExpected, 15);
      expect(fromMap.woundClassification, 'Class II (Clean-Contaminated)');
    });
  });

  group('PACU Post-Anesthesia Recovery Record Unit Tests', () {
    test('Aldrete Score calculation and discharge readiness threshold', () {
      const perfectScore = AldreteScore(
        activity: 2,
        respiration: 2,
        circulation: 2,
        consciousness: 2,
        o2Saturation: 2,
      );
      expect(perfectScore.totalScore, 10);
      expect(perfectScore.isDischargeReady, isTrue);

      const observedScore = AldreteScore(
        activity: 1,
        respiration: 2,
        circulation: 1,
        consciousness: 1,
        o2Saturation: 2,
      );
      expect(observedScore.totalScore, 7);
      expect(observedScore.isDischargeReady, isFalse);

      final pacu = PacuRecoveryRecord(
        id: 'pacu_1',
        surgeryId: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        initialAldreteScore: 7,
        dischargeAldreteScore: 10,
        aldreteDetails: perfectScore,
        dischargeCriteriaMet: true,
        dischargeDestination: 'Surgical Ward',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final map = pacu.toMap();
      final fromMap = PacuRecoveryRecord.fromMap(map);
      expect(fromMap.initialAldreteScore, 7);
      expect(fromMap.dischargeAldreteScore, 10);
      expect(fromMap.aldreteDetails.isDischargeReady, isTrue);
      expect(fromMap.dischargeDestination, 'Surgical Ward');
    });
  });

  group('MockDatabaseService & SurgeryController Dossier Stream Tests', () {
    late DatabaseService db;
    late SurgeryRepository repo;
    late SurgeryController ctrl;

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
      repo = SurgeryRepository(db);
      Get.put<AuthService>(MockAuthService());
      ctrl = Get.put<SurgeryController>(SurgeryController(repo));
    });

    test('Full CRUD and reactive streaming on all dossier records', () async {
      const surgId = 'surg_test_123';

      // 1. WHO Checklist
      final who = WhoSurgicalChecklist(
        id: 'who_test',
        surgeryId: surgId,
        patientId: 'pat_test',
        encounterId: 'enc_test',
        signIn: const SignInChecklist(patientConfirmed: true, siteMarked: true, anesthesiaCheckDone: true, pulseOxOn: true),
        signInCompleted: true,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await repo.saveWhoChecklist(who);

      final whoStreamVal = await repo.getWhoChecklist(surgId).first;
      expect(whoStreamVal, isNotNull);
      expect(whoStreamVal?.signInCompleted, isTrue);

      // 2. Anesthesia Record
      final anes = SurgicalAnesthesiaRecord(
        id: 'anes_test',
        surgeryId: surgId,
        patientId: 'pat_test',
        encounterId: 'enc_test',
        asaGrade: 'ASA II',
        crystalloidsMl: 1000,
        estimatedBloodLossMl: 200,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await repo.saveSurgicalAnesthesiaRecord(anes);

      final anesStreamVal = await repo.getSurgicalAnesthesiaRecord(surgId).first;
      expect(anesStreamVal, isNotNull);
      expect(anesStreamVal?.asaGrade, 'ASA II');
      expect(anesStreamVal?.netFluidBalanceMl, 800);

      // 3. Nurse Record
      final nurse = PerioperativeNurseRecord(
        id: 'nurse_test',
        surgeryId: surgId,
        patientId: 'pat_test',
        encounterId: 'enc_test',
        scrubNurseName: 'Nurse Alex',
        countsCorrect: true,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await repo.savePerioperativeNurseRecord(nurse);

      final nurseStreamVal = await repo.getPerioperativeNurseRecord(surgId).first;
      expect(nurseStreamVal, isNotNull);
      expect(nurseStreamVal?.scrubNurseName, 'Nurse Alex');

      // 4. PACU Record
      final pacu = PacuRecoveryRecord(
        id: 'pacu_test',
        surgeryId: surgId,
        patientId: 'pat_test',
        encounterId: 'enc_test',
        dischargeAldreteScore: 9,
        dischargeCriteriaMet: true,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await repo.savePacuRecoveryRecord(pacu);

      final pacuStreamVal = await repo.getPacuRecoveryRecord(surgId).first;
      expect(pacuStreamVal, isNotNull);
      expect(pacuStreamVal?.dischargeAldreteScore, 9);
      expect(pacuStreamVal?.dischargeCriteriaMet, isTrue);

      // 5. Controller Dossier Binding
      ctrl.bindSurgicalDossier(surgId);
      await Future.delayed(const Duration(milliseconds: 100));

      expect(ctrl.activeWhoChecklist.value?.signInCompleted, isTrue);
      expect(ctrl.activeAnesthesiaRecord.value?.asaGrade, 'ASA II');
      expect(ctrl.activeNurseRecord.value?.scrubNurseName, 'Nurse Alex');
      expect(ctrl.activePacuRecord.value?.dischargeCriteriaMet, isTrue);
    });

    test('Surgical Pipeline Revert, Cancel, and Postpone Logic', () async {
      final order = SurgeryActionOrder(
        id: 'surg_workflow_1',
        patientId: 'pat_test',
        encounterId: 'enc_test',
        planId: 'plan_test',
        requestedBy: 'Dr. Test',
        procedureName: 'Exploratory Laparotomy',
        status: SurgeryStatus.postOpRecovery.name,
        pacuArrivedAt: DateTime.now(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        priority: ActionPriority.urgent,
        urgency: 'urgent',
      );

      await repo.scheduleSurgery(order);

      // 1. Test Revert from PACU to InProgress
      await ctrl.revertSurgeryStage(order);
      var surgeries = await repo.getSurgicalQueue().first;
      var fetched = surgeries.firstWhereOrNull((s) => s.id == 'surg_workflow_1');
      expect(fetched?.status, SurgeryStatus.inProgress.name);
      expect(fetched?.pacuArrivedAt, isNull);

      // 2. Test Cancel Surgery
      await ctrl.cancelSurgery(fetched!, reason: 'Patient unstable');
      surgeries = await repo.getSurgicalQueue().first;
      fetched = surgeries.firstWhereOrNull((s) => s.id == 'surg_workflow_1');
      expect(fetched?.status, SurgeryStatus.cancelled.name);
      expect(fetched?.cancelReason, 'Patient unstable');

      // 3. Test Postpone Surgery
      final newDate = DateTime.now().add(const Duration(days: 2));
      await ctrl.postponeSurgery(
        fetched!,
        newDate: newDate,
        reason: 'Rescheduled due to OR delay',
        providerName: 'Dr. Surgeon',
      );
      surgeries = await repo.getSurgicalQueue().first;
      fetched = surgeries.firstWhereOrNull((s) => s.id == 'surg_workflow_1');
      expect(fetched?.status, SurgeryStatus.postponed.name);
      expect(fetched?.postponementReason, 'Rescheduled due to OR delay');
    });

    test('Pipeline transferToOT checks: unassigned OT and occupied OT handling', () async {
      Get.testMode = true;
      ctrl.operationTheaters.assignAll([
        OperationTheater(id: 'ot_1', name: 'Main OT 1', code: 'OT-1', createdAt: DateTime.now()),
        OperationTheater(id: 'ot_2', name: 'Minor OT 2', code: 'OT-2', createdAt: DateTime.now()),
      ]);

      final activeSurgery = SurgeryActionOrder(
        id: 'surg_in_ot1',
        patientId: 'pat_active',
        encounterId: 'enc_active',
        planId: 'plan_active',
        requestedBy: 'Dr. Surgeon',
        procedureName: 'Exploratory Laparotomy',
        operatingRoom: 'ot_1',
        status: SurgeryStatus.inProgress.name,
        wheelsInAt: DateTime.now(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final unassignedSurgery = SurgeryActionOrder(
        id: 'surg_unassigned',
        patientId: 'pat_waiting',
        encounterId: 'enc_waiting',
        planId: 'plan_waiting',
        requestedBy: 'Dr. Surgeon',
        procedureName: 'Appendectomy',
        operatingRoom: 'TBD',
        status: SurgeryStatus.preOpCheckedIn.name,
        preOpCheckedInAt: DateTime.now(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final assignedSurgery = SurgeryActionOrder(
        id: 'surg_assigned_ot1',
        patientId: 'pat_assigned',
        encounterId: 'enc_assigned',
        planId: 'plan_assigned',
        requestedBy: 'Dr. Surgeon',
        procedureName: 'ORIF Femur',
        operatingRoom: 'ot_1',
        status: SurgeryStatus.preOpCheckedIn.name,
        preOpCheckedInAt: DateTime.now(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      ctrl.surgeries.assignAll([activeSurgery, unassignedSurgery, assignedSurgery]);

      // 1. Check occupancy helpers
      expect(ctrl.isOTHoldingPatient('ot_1'), isTrue);
      expect(ctrl.isOTHoldingPatient('ot_2'), isFalse);
      final occupying = ctrl.getOccupyingSurgeryForOT('ot_1');
      expect(occupying?.id, 'surg_in_ot1');

      // 2. transferToOT fails if OT is unassigned or TBD
      final unassignedResult = await ctrl.transferToOT(unassignedSurgery);
      expect(unassignedResult, isFalse);

      // 3. transferToOT fails if target OT is currently occupied
      final occupiedResult = await ctrl.transferToOT(assignedSurgery, operatingRoom: 'ot_1');
      expect(occupiedResult, isFalse);

      // 4. transferToOT succeeds when an available OT is assigned
      final availableResult = await ctrl.transferToOT(unassignedSurgery, operatingRoom: 'ot_2');
      expect(availableResult, isTrue);
    });

    test('Surgical Dossier Route and URL segment verification', () {
      expect('/dossier/:id', contains('/dossier/'));
      final url = '/dossier/surg_123?tab=2';
      final uri = Uri.parse(url);
      expect(uri.path, '/dossier/surg_123');
      expect(uri.queryParameters['tab'], '2');
      expect(uri.pathSegments, ['dossier', 'surg_123']);
    });
  });

  group('Dossier rows survive the trip through the database', () {
    // The mock stores model objects, so it never exercised toMap/fromMap
    // against a row. SupabaseDatabaseService does, and it was converting the
    // keys to camelCase on the way in — which matched nothing, so every record
    // came back blank and the dossier showed its empty state for data that had
    // saved perfectly well.
    //
    // A row is what the columns are named: exactly what toMap emits.
    test('a WHO checklist read back from its own row is intact', () {
      final saved = WhoSurgicalChecklist(
        id: 'who_row',
        surgeryId: 'surg_row',
        patientId: 'pat_row',
        encounterId: 'enc_row',
        signIn: const SignInChecklist(
          patientConfirmed: true,
          siteMarked: true,
          anesthesiaCheckDone: true,
          pulseOxOn: true,
          knownAllergy: true,
          allergyDetails: 'Penicillin - anaphylaxis',
        ),
        signInCompleted: true,
        signInBy: 'N. Haddad',
        signInAt: DateTime(2026, 9, 1, 8, 15),
        createdAt: DateTime(2026, 9, 1, 8),
        updatedAt: DateTime(2026, 9, 1, 8, 15),
        version: 3,
      );

      final row = saved.toMap();
      final loaded = WhoSurgicalChecklist.fromMap(row);

      // The identifiers the dossier matches on must survive: the view resolves
      // a record to a case by surgeryId, so losing it hides the record.
      expect(loaded.surgeryId, 'surg_row');
      expect(loaded.patientId, 'pat_row');
      expect(loaded.encounterId, 'enc_row');
      expect(loaded.signInCompleted, isTrue);
      expect(loaded.signIn.patientConfirmed, isTrue);
      expect(loaded.signIn.allergyDetails, 'Penicillin - anaphylaxis');
      expect(loaded.signInBy, 'N. Haddad');
      expect(loaded.signInAt, DateTime(2026, 9, 1, 8, 15));
      expect(loaded.version, 3);
      expect(loaded.hasAnyEntry, isTrue);
    });

    test('every dossier record keeps its surgery id through a row', () {
      final now = DateTime(2026, 9, 1);
      final records = <String, Map<String, dynamic>>{
        'anesthesia': SurgicalAnesthesiaRecord(
          id: 'a',
          surgeryId: 'surg_row',
          patientId: 'pat_row',
          encounterId: 'enc_row',
          asaGrade: 'ASA III',
          createdAt: now,
          updatedAt: now,
        ).toMap(),
        'nursing': PerioperativeNurseRecord.seed(
          surgeryId: 'surg_row',
          patientId: 'pat_row',
          encounterId: 'enc_row',
        ).toMap(),
        'pacu': PacuRecoveryRecord.seed(
          surgeryId: 'surg_row',
          patientId: 'pat_row',
          encounterId: 'enc_row',
        ).toMap(),
      };

      expect(
        SurgicalAnesthesiaRecord.fromMap(records['anesthesia']!).surgeryId,
        'surg_row',
      );
      expect(
        SurgicalAnesthesiaRecord.fromMap(records['anesthesia']!).asaGrade,
        'ASA III',
      );
      expect(
        PerioperativeNurseRecord.fromMap(records['nursing']!).surgeryId,
        'surg_row',
      );
      expect(
        PacuRecoveryRecord.fromMap(records['pacu']!).surgeryId,
        'surg_row',
      );
    });

    test('camelCased keys are not what these models read', () {
      // Guards the specific mistake: a row whose keys were converted to
      // camelCase loses everything, which is why the conversion must not be
      // applied to dossier rows.
      final row = WhoSurgicalChecklist(
        id: 'who_row',
        surgeryId: 'surg_row',
        patientId: 'pat_row',
        encounterId: 'enc_row',
        createdAt: DateTime(2026, 9, 1),
        updatedAt: DateTime(2026, 9, 1),
      ).toMap();

      final camelised = {
        for (final e in row.entries)
          e.key.replaceAllMapped(
            RegExp(r'_([a-z])'),
            (m) => m.group(1)!.toUpperCase(),
          ): e.value,
      };

      expect(
        WhoSurgicalChecklist.fromMap(camelised).surgeryId,
        isEmpty,
        reason: 'converted keys match nothing, so the record loads blank',
      );
    });
  });

  group('A refused write is reported as refused', () {
    late DatabaseService db;
    late SurgeryRepository repo;
    late SurgeryController ctrl;

    const surgId = 'surg_refused';

    PerioperativeNurseRecord seed(String surgeryId) =>
        PerioperativeNurseRecord.seed(
          surgeryId: surgeryId,
          patientId: 'pat_refused',
          encounterId: 'enc_refused',
        );

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
      repo = SurgeryRepository(db);
      Get.put<AuthService>(MockAuthService());
      ctrl = Get.put<SurgeryController>(SurgeryController(repo));
    });

    test('a written record reports true', () async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(await ctrl.saveNurseRecord(seed(surgId)), isTrue);
    });

    test('a write with no case reports false', () async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(await ctrl.saveNurseRecord(seed('')), isFalse);
    });

    test('a closed case reports false', () async {
      await repo.scheduleSurgery(
        SurgeryActionOrder(
          id: surgId,
          patientId: 'pat_refused',
          encounterId: 'enc_refused',
          planId: 'plan_refused',
          requestedBy: 'Dr. Test',
          procedureName: 'Exploratory Laparotomy',
          status: SurgeryStatus.completed.name,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // Callers show "Saved" off the back of this, so a refusal that returned
      // normally left the user believing an entry existed that the dossier
      // would never show.
      expect(await ctrl.saveNurseRecord(seed(surgId)), isFalse);
      expect(await repo.getPerioperativeNurseRecord(surgId).first, isNull);
    });

    test('a stale write reports false', () async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await ctrl.saveNurseRecord(seed(surgId));
      final stored = await repo.getPerioperativeNurseRecord(surgId).first;

      expect(
        await ctrl.saveNurseRecord(stored!.copyWith(nurseNotes: 'First')),
        isTrue,
      );
      // Same stale copy again: rejected, and the caller is told.
      expect(
        await ctrl.saveNurseRecord(stored.copyWith(nurseNotes: 'Second')),
        isFalse,
      );
    });
  });

  group('A dossier without a resolved case', () {
    late DatabaseService db;
    late SurgeryRepository repo;
    late SurgeryController ctrl;

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
      repo = SurgeryRepository(db);
      Get.put<AuthService>(MockAuthService());
      ctrl = Get.put<SurgeryController>(SurgeryController(repo));
      Get.put<PatientController>(PatientController(PatientRepository(db)));
    });

    tearDown(Get.reset);

    test('an unbound queue is unknown, not empty', () async {
      // A controller whose streams have not been bound knows nothing yet, so
      // its empty queue must not be read as "no cases scheduled".
      final unbound = SurgeryController(repo);
      expect(unbound.surgeriesLoaded.value, isFalse);
      expect(unbound.surgeries, isEmpty);

      await Future<void>.delayed(const Duration(milliseconds: 100));

      // Once the queue has reported, what it holds is a known fact.
      expect(ctrl.surgeriesLoaded.value, isTrue);
    });

    test('a write without a case is refused rather than orphaned', () async {
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await ctrl.saveNurseRecord(
        PerioperativeNurseRecord.seed(
          surgeryId: '',
          patientId: '',
          encounterId: '',
        ).copyWith(nurseNotes: 'Written against nothing'),
      );

      expect(await repo.getPerioperativeNurseRecord('').first, isNull);
    });

    testWidgets('only the selected tab is built', (tester) async {
      // The dossier lays out tightly and flutter_test's stand-in font measures
      // wider than the real one, so it overflows horizontally under test. That
      // is a harness artifact, not the behaviour under test; every other error
      // still fails the test.
      final onError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('A RenderFlex overflowed')) {
          return;
        }
        onError?.call(details);
      };
      addTearDown(() => FlutterError.onError = onError);

      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final order = SurgeryActionOrder(
        id: 'surg_render',
        patientId: 'pat_render',
        encounterId: 'enc_render',
        planId: 'plan_render',
        requestedBy: 'Dr. Test',
        procedureName: 'Exploratory Laparotomy',
        status: SurgeryStatus.inProgress.name,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      // Outside the fake clock: the mock database delays every write, and
      // inside testWidgets that delay only advances when the tester pumps.
      await tester.runAsync(() async {
        await repo.scheduleSurgery(order);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });

      await tester.pumpWidget(
        const GetMaterialApp(
          home: SurgicalDossierView(surgeryId: 'surg_render'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Every tab's label is in the strip...
      expect(find.text('Nursing Count'), findsOneWidget);
      // ...but only the dashboard's body is built. The PACU tab's empty state
      // would be on screen too if every child were constructed eagerly.
      expect(
        find.text('No PACU Recovery Record Documented'),
        findsNothing,
      );

      // Bounded pumps rather than pumpAndSettle: the dossier can hold an
      // indeterminate progress indicator, which never settles.
      await tester.tap(find.text('PACU Recovery (0/10)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('No PACU Recovery Record Documented'), findsOneWidget);
    });

    testWidgets('an unresolvable id shows "not found", not a blank dossier', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const GetMaterialApp(
          home: SurgicalDossierView(surgeryId: 'surg_does_not_exist'),
        ),
      );
      // Let the surgical queue report that it has loaded and holds no match.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(find.text('Surgical case not found'), findsOneWidget);
      expect(
        find.textContaining('No case matches id "surg_does_not_exist"'),
        findsOneWidget,
      );
      // None of the dossier chrome should be built for a case that is not there.
      expect(find.text('Case Dashboard'), findsNothing);
      expect(find.textContaining('WHO Safety'), findsNothing);
    });
  });

  group('Perioperative role scoping', () {
    RoleDefinition role(String id) =>
        MockAuthService.mockRoles.firstWhere((r) => r.id == id);

    test('each dossier module is owned by a role that performs it', () {
      // The scrub and circulating nurse document the nursing record and the
      // count sheet, so the nurse role has to be able to reach the dossier.
      final nurse = role('nurse');
      expect(nurse.hasPermission(AppPermissions.accessOtPortal), isTrue);
      expect(
        nurse.hasPermission(AppPermissions.editPerioperativeNursing),
        isTrue,
      );
      expect(nurse.hasPermission(AppPermissions.editSurgicalChecklist), isTrue);
      // The operative note is the surgeon's.
      expect(nurse.hasPermission(AppPermissions.editOperativeNote), isFalse);

      // Who owns the anesthesia record is asserted on its own below.
    });

    test('the new permission is in the catalogue roles are built from', () {
      expect(
        AppPermissions.all.map((p) => p.code),
        contains(AppPermissions.editPerioperativeNursing),
      );
    });

    test('the offline roles mirror the ones public.roles defines', () {
      // MockAuthService.mockRoles is a fallback, not the permission matrix.
      // It previously omitted anesthetist and pharmacist, and reasoning about
      // who may do what from the shortened list produced a wrong answer about
      // who owns the anesthesia record.
      expect(
        MockAuthService.mockRoles.map((r) => r.id),
        containsAll([
          'admin',
          'doctor',
          'surgeon',
          'anesthetist',
          'nurse',
          'pharmacist',
          'labTech',
          'xrayTech',
        ]),
      );
    });

    test('the anesthesia record belongs to the anesthetist', () {
      expect(
        role('anesthetist').hasPermission(AppPermissions.editAnesthesiaRecord),
        isTrue,
      );
      // Admin bypasses every check, so it is not a counter-example.
      final others = MockAuthService.mockRoles.where(
        (r) => r.id != 'anesthetist' && r.id != AppRoles.admin,
      );
      for (final r in others) {
        expect(
          r.hasPermission(AppPermissions.editAnesthesiaRecord),
          isFalse,
          reason: '${r.id} should not own the anesthesia record',
        );
      }
    });

    test('admin holds every permission in the catalogue but one', () {
      // This used to pass for a reason that had nothing to do with the role's
      // contents: hasPermission() short-circuited admin to true, so it would
      // have passed for a permission nobody had ever heard of. 20260922900000
      // removed that, and admin now holds what its row says.
      //
      // It says everything except the seal. An administrator configures the
      // hospital; they do not read what was said in a counselling session.
      final admin = role(AppRoles.admin);
      for (final permission in AppPermissions.all) {
        if (permission.code == AppPermissions.readMhpssNote) continue;
        expect(
          admin.hasPermission(permission.code),
          isTrue,
          reason: 'admin is missing ${permission.code}',
        );
      }
      expect(admin.hasPermission(AppPermissions.readMhpssNote), isFalse);
    });

    test('no role passes a permission that does not exist', () {
      // The bypass made this true for admin of any string at all, so a policy
      // gating on a misspelled permission admitted them silently.
      for (final r in MockAuthService.mockRoles) {
        expect(r.hasPermission('permission_that_does_not_exist'), isFalse,
            reason: '${r.id} passes an invented permission');
      }
    });
  });

  group('Concurrent edits and closed cases', () {
    late DatabaseService db;
    late SurgeryRepository repo;
    late SurgeryController ctrl;

    const surgId = 'surg_conflict';

    PerioperativeNurseRecord seed() => PerioperativeNurseRecord.seed(
      surgeryId: surgId,
      patientId: 'pat_conflict',
      encounterId: 'enc_conflict',
    );

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
      repo = SurgeryRepository(db);
      Get.put<AuthService>(MockAuthService());
      ctrl = Get.put<SurgeryController>(SurgeryController(repo));
    });

    test('the store versions every write', () async {
      await repo.savePerioperativeNurseRecord(seed());
      final first = await repo.getPerioperativeNurseRecord(surgId).first;
      expect(first!.version, 1);

      await repo.savePerioperativeNurseRecord(
        first.copyWith(nurseNotes: 'Drain sited'),
      );
      final second = await repo.getPerioperativeNurseRecord(surgId).first;
      expect(second!.version, 2);
      expect(second.nurseNotes, 'Drain sited');
    });

    test('a write against a superseded version is rejected', () async {
      await repo.savePerioperativeNurseRecord(seed());
      final shared = await repo.getPerioperativeNurseRecord(surgId).first;

      // Two clinicians open the same record, both holding version 1.
      final scrubNurseEdit = shared!.copyWith(nurseNotes: 'Sponge count 20');
      final circulatorEdit = shared.copyWith(nurseNotes: 'Catheter sited');

      await repo.savePerioperativeNurseRecord(scrubNurseEdit);

      // The second write would silently discard the first.
      expect(
        () => repo.savePerioperativeNurseRecord(circulatorEdit),
        throwsA(isA<StaleDossierRecordException>()),
      );

      final stored = await repo.getPerioperativeNurseRecord(surgId).first;
      expect(stored!.nurseNotes, 'Sponge count 20');
    });

    test('the controller reports a conflict instead of overwriting', () async {
      await repo.savePerioperativeNurseRecord(seed());
      final shared = await repo.getPerioperativeNurseRecord(surgId).first;

      await ctrl.saveNurseRecord(shared!.copyWith(nurseNotes: 'First edit'));
      // Same stale copy, saved again: the controller must swallow the conflict
      // rather than throwing, and must not clobber the stored entry.
      await ctrl.saveNurseRecord(shared.copyWith(nurseNotes: 'Second edit'));

      final stored = await repo.getPerioperativeNurseRecord(surgId).first;
      expect(stored!.nurseNotes, 'First edit');
      expect(ctrl.isLoading.value, isFalse);
    });

    test('a completed case refuses further documentation', () async {
      final order = SurgeryActionOrder(
        id: surgId,
        patientId: 'pat_conflict',
        encounterId: 'enc_conflict',
        planId: 'plan_conflict',
        requestedBy: 'Dr. Test',
        procedureName: 'Exploratory Laparotomy',
        status: SurgeryStatus.completed.name,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await repo.scheduleSurgery(order);
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(ctrl.isCaseLocked(surgId), isTrue);

      await ctrl.saveNurseRecord(seed().copyWith(nurseNotes: 'Late entry'));

      expect(await repo.getPerioperativeNurseRecord(surgId).first, isNull);
    });

    test('an in-progress case still accepts documentation', () async {
      final order = SurgeryActionOrder(
        id: surgId,
        patientId: 'pat_conflict',
        encounterId: 'enc_conflict',
        planId: 'plan_conflict',
        requestedBy: 'Dr. Test',
        procedureName: 'Exploratory Laparotomy',
        status: SurgeryStatus.inProgress.name,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await repo.scheduleSurgery(order);
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(ctrl.isCaseLocked(surgId), isFalse);

      await ctrl.saveNurseRecord(seed().copyWith(nurseNotes: 'Counts started'));

      final stored = await repo.getPerioperativeNurseRecord(surgId).first;
      expect(stored!.nurseNotes, 'Counts started');
    });
  });

  group('Dossier writes are attributed to the signed-in clinician', () {
    late DatabaseService db;
    late SurgeryRepository repo;
    late SurgeryController ctrl;

    const surgId = 'surg_attrib';

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
      repo = SurgeryRepository(db);
      Get.put<AuthService>(MockAuthService());
      ctrl = Get.put<SurgeryController>(SurgeryController(repo));
    });

    test('the controller stamps attribution the call site omitted', () async {
      // Built the way a dialog builds it: no attribution supplied at all.
      final record = PerioperativeNurseRecord.seed(
        surgeryId: surgId,
        patientId: 'pat_attrib',
        encounterId: 'enc_attrib',
      );
      expect(record.createdBy, 'System');

      await ctrl.saveNurseRecord(record);

      final saved = await repo.getPerioperativeNurseRecord(surgId).first;
      expect(saved!.createdBy, 'Dr. Sarah Carter (Admin)');
      expect(saved.createdById, 'admin1');
      expect(saved.updatedBy, 'Dr. Sarah Carter (Admin)');
    });

    test('a later edit records the editor without rewriting the author', () async {
      await repo.savePerioperativeNurseRecord(
        PerioperativeNurseRecord(
          id: 'nurse_attrib',
          surgeryId: surgId,
          patientId: 'pat_attrib',
          encounterId: 'enc_attrib',
          createdBy: 'N. Haddad',
          createdById: 'nurse1',
          createdAt: DateTime(2026, 4, 1),
          updatedAt: DateTime(2026, 4, 1),
        ),
      );
      final original = await repo.getPerioperativeNurseRecord(surgId).first;

      await ctrl.saveNurseRecord(original!.copyWith(nurseNotes: 'Drain sited'));

      final saved = await repo.getPerioperativeNurseRecord(surgId).first;
      expect(saved!.createdBy, 'N. Haddad');
      expect(saved.createdById, 'nurse1');
      expect(saved.updatedBy, 'Dr. Sarah Carter (Admin)');
      expect(saved.updatedById, 'admin1');
    });

    test('saving a completed phase signs it through the controller', () async {
      final checklist = WhoSurgicalChecklist(
        id: '',
        surgeryId: surgId,
        patientId: 'pat_attrib',
        encounterId: 'enc_attrib',
        signIn: const SignInChecklist(
          patientConfirmed: true,
          siteMarked: true,
          anesthesiaCheckDone: true,
          pulseOxOn: true,
        ),
        signInCompleted: true,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await ctrl.saveWhoChecklist(checklist);

      final saved = await repo.getWhoChecklist(surgId).first;
      expect(saved!.signInBy, 'Dr. Sarah Carter (Admin)');
      expect(saved.signInById, 'admin1');
      expect(saved.signInAt, isNotNull);
      expect(saved.timeOutBy, isNull);
    });
  });

  group('PACU recovery is a series, not a snapshot', () {
    PacuObservation obs(DateTime at, int activity, {int pain = 0}) =>
        PacuObservation(
          observationId: 'obs_${at.microsecondsSinceEpoch}',
          recordedAt: at,
          enteredAt: at,
          aldrete: AldreteScore(activity: activity),
          painScore: pain,
          recordedBy: 'N. Haddad',
        );

    test('each assessment is kept, and the latest drives the summary', () {
      final onArrival = PacuRecoveryRecord.seed(
        surgeryId: 'surg_obs',
        patientId: 'pat_obs',
        encounterId: 'enc_obs',
      ).withObservation(obs(DateTime(2026, 7, 1, 10), 0, pain: 7));

      expect(onArrival.currentObservations, hasLength(1));
      expect(onArrival.aldreteDetails.totalScore, 8);
      expect(onArrival.initialAldreteScore, 8);
      expect(onArrival.painScore, 7);
      // Admission is taken from the first assessment when not already set.
      expect(onArrival.admissionTime, DateTime(2026, 7, 1, 10));

      final later = onArrival.withObservation(
        obs(DateTime(2026, 7, 1, 10, 30), 2, pain: 2),
      );

      expect(later.currentObservations, hasLength(2));
      // The summary tracks the latest assessment...
      expect(later.aldreteDetails.totalScore, 10);
      expect(later.painScore, 2);
      // ...while the score on arrival stays what it was.
      expect(later.initialAldreteScore, 8);
      expect(later.admissionTime, DateTime(2026, 7, 1, 10));
    });

    test('assessments are held oldest first, whatever order they arrive in', () {
      final record = PacuRecoveryRecord.seed(
        surgeryId: 'surg_obs',
        patientId: 'pat_obs',
        encounterId: 'enc_obs',
      )
          .withObservation(obs(DateTime(2026, 7, 1, 11), 2))
          // A late entry for an earlier time, written up after the fact.
          .withObservation(obs(DateTime(2026, 7, 1, 10), 0));

      expect(
        record.currentObservations.map((o) => o.recordedAt),
        [DateTime(2026, 7, 1, 10), DateTime(2026, 7, 1, 11)],
      );
      // The summary follows the latest by time, not by insertion order.
      expect(record.aldreteDetails.totalScore, 10);
      expect(record.initialAldreteScore, 8);
    });

    test('the timeline survives serialization', () {
      final record = PacuRecoveryRecord.seed(
        surgeryId: 'surg_obs',
        patientId: 'pat_obs',
        encounterId: 'enc_obs',
      ).withObservation(obs(DateTime(2026, 7, 1, 10), 1, pain: 4));

      final restored = PacuRecoveryRecord.fromMap(record.toMap());
      expect(restored.currentObservations, hasLength(1));
      expect(restored.currentObservations.first.painScore, 4);
      expect(restored.currentObservations.first.recordedBy, 'N. Haddad');
      expect(restored.currentObservations.first.aldrete.totalScore, 9);
      expect(restored.currentObservations.first.version, 1);
    });
  });

  group('Amending a PACU assessment keeps what it replaced', () {
    PacuRecoveryRecord chartWith(PacuObservation o) =>
        PacuRecoveryRecord.seed(
          surgeryId: 'surg_amend',
          patientId: 'pat_amend',
          encounterId: 'enc_amend',
        ).withObservation(o);

    PacuObservation entry({int activity = 0, int pain = 7}) => PacuObservation(
      observationId: 'obs_1',
      recordedAt: DateTime(2026, 8, 1, 10),
      enteredAt: DateTime(2026, 8, 1, 10),
      aldrete: AldreteScore(activity: activity),
      painScore: pain,
      recordedBy: 'N. Haddad',
    );

    test('an amendment adds a version rather than replacing one', () {
      final amended = chartWith(entry()).withAmendedObservation(
        entry(activity: 2, pain: 2),
        reason: 'Pain score transcribed from the wrong patient',
        amendedBy: 'Dr. Okonjo',
        amendedById: 'surgeon1',
      );

      // Both versions are in the record's own row...
      expect(amended.observations, hasLength(2));
      expect(amended.versionsOf('obs_1').map((o) => o.version), [1, 2]);
      expect(amended.isAmended('obs_1'), isTrue);
      // ...but the chart shows one assessment, at its latest version.
      expect(amended.currentObservations, hasLength(1));
      expect(amended.currentObservations.single.version, 2);
      expect(amended.currentObservations.single.painScore, 2);

      final superseded = amended.versionsOf('obs_1').first;
      expect(superseded.painScore, 7, reason: 'the original is untouched');
      expect(superseded.recordedBy, 'N. Haddad');

      final current = amended.versionsOf('obs_1').last;
      expect(
        current.amendmentReason,
        'Pain score transcribed from the wrong patient',
      );
      expect(current.recordedBy, 'Dr. Okonjo');
      expect(current.recordedById, 'surgeon1');
    });

    test('the summary follows the amended values', () {
      final amended = chartWith(entry()).withAmendedObservation(
        entry(activity: 2, pain: 2),
        reason: 'Corrected',
        amendedBy: 'Dr. Okonjo',
      );

      expect(amended.aldreteDetails.totalScore, 10);
      expect(amended.painScore, 2);
      // The score on arrival is the arrival assessment as it now stands.
      expect(amended.initialAldreteScore, 10);
    });

    test('amending an assessment that is not there changes nothing', () {
      final chart = chartWith(entry());
      final unchanged = chart.withAmendedObservation(
        PacuObservation(
          observationId: 'obs_not_here',
          recordedAt: DateTime(2026, 8, 1, 11),
          enteredAt: DateTime(2026, 8, 1, 11),
        ),
        reason: 'Nothing to amend',
        amendedBy: 'Dr. Okonjo',
      );
      expect(unchanged.observations, hasLength(1));
    });

    test('the whole trail survives serialization', () {
      final amended = chartWith(entry()).withAmendedObservation(
        entry(activity: 2, pain: 2),
        reason: 'Corrected',
        amendedBy: 'Dr. Okonjo',
      );

      final restored = PacuRecoveryRecord.fromMap(amended.toMap());
      expect(restored.observations, hasLength(2));
      expect(restored.versionsOf('obs_1').first.painScore, 7);
      expect(restored.versionsOf('obs_1').last.amendmentReason, 'Corrected');
      expect(restored.currentObservations.single.version, 2);
    });

    test('entries written before versioning read as their own originals', () {
      // A row saved by the previous schema: no observationId, no version.
      final legacy = PacuObservation.fromMap({
        'recordedAt': DateTime(2026, 8, 1, 9).toIso8601String(),
        'painScore': 5,
      });
      expect(legacy.version, 1);
      expect(legacy.observationId, isNotEmpty);
      expect(legacy.enteredAt, legacy.recordedAt);
      expect(legacy.amendmentReason, isNull);
    });
  });

  group('Retracting a field entered in error', () {
    test('a discharge can be withdrawn, keeping the assessment', () {
      final discharged = PacuRecoveryRecord(
        id: 'pacu_undo',
        surgeryId: 'surg_undo',
        patientId: 'pat_undo',
        encounterId: 'enc_undo',
        admissionTime: DateTime(2026, 6, 1, 8),
        dischargeTime: DateTime(2026, 6, 1, 10),
        dischargeAldreteScore: 10,
        dischargeCriteriaMet: true,
        aldreteDetails: const AldreteScore(),
        createdAt: DateTime(2026, 6, 1, 8),
        updatedAt: DateTime(2026, 6, 1, 10),
      );

      final withdrawn = discharged.copyWith(
        clearDischargeTime: true,
        dischargeAldreteScore: 0,
        dischargeCriteriaMet: false,
      );

      expect(withdrawn.dischargeTime, isNull);
      expect(withdrawn.dischargeCriteriaMet, isFalse);
      // The patient is back in PACU, not un-admitted, and still scored.
      expect(withdrawn.admissionTime, DateTime(2026, 6, 1, 8));
      expect(withdrawn.aldreteDetails.totalScore, 10);
    });

    test('an ordinary copyWith still cannot null a field by accident', () {
      final record = PacuRecoveryRecord(
        id: 'pacu_keep',
        surgeryId: 'surg_keep',
        patientId: 'pat_keep',
        encounterId: 'enc_keep',
        dischargeTime: DateTime(2026, 6, 1, 10),
        createdAt: DateTime(2026, 6, 1),
        updatedAt: DateTime(2026, 6, 1),
      );

      expect(
        record.copyWith(painScore: 3).dischargeTime,
        DateTime(2026, 6, 1, 10),
      );
    });

    test('anesthesia timestamps and a discrepancy note are retractable', () {
      final anes = SurgicalAnesthesiaRecord(
        id: 'anes_undo',
        surgeryId: 'surg_undo',
        patientId: 'pat_undo',
        encounterId: 'enc_undo',
        inductionTime: DateTime(2026, 6, 1, 9),
        extubationTime: DateTime(2026, 6, 1, 11),
        createdAt: DateTime(2026, 6, 1),
        updatedAt: DateTime(2026, 6, 1),
      );
      final corrected = anes.copyWith(clearExtubationTime: true);
      expect(corrected.extubationTime, isNull);
      expect(corrected.inductionTime, DateTime(2026, 6, 1, 9));

      final nurse = PerioperativeNurseRecord.seed(
        surgeryId: 'surg_undo',
        patientId: 'pat_undo',
        encounterId: 'enc_undo',
      ).copyWith(countsDiscrepancyNote: 'Logged against the wrong case');
      expect(
        nurse.copyWith(clearCountsDiscrepancyNote: true).countsDiscrepancyNote,
        isNull,
      );
    });
  });

  group('WHO phase attestation', () {
    WhoSurgicalChecklist blank() => WhoSurgicalChecklist(
      id: 'who_sig',
      surgeryId: 'surg_sig',
      patientId: 'pat_sig',
      encounterId: 'enc_sig',
      createdAt: DateTime(2026, 4, 1),
      updatedAt: DateTime(2026, 4, 1),
    );

    test('a phase is signed by whoever completes it', () {
      final signed = blank()
          .copyWith(signInCompleted: true)
          .withPhaseAttribution(
            previous: null,
            actorName: 'N. Haddad',
            actorId: 'nurse1',
            at: DateTime(2026, 4, 1, 8, 15),
          );

      expect(signed.signInBy, 'N. Haddad');
      expect(signed.signInById, 'nurse1');
      expect(signed.signInAt, DateTime(2026, 4, 1, 8, 15));
      // Phases that have not completed carry no signature.
      expect(signed.timeOutBy, isNull);
      expect(signed.signOutAt, isNull);
    });

    test('a later editor does not rewrite an earlier phase signature', () {
      final afterSignIn = blank()
          .copyWith(signInCompleted: true)
          .withPhaseAttribution(
            previous: null,
            actorName: 'N. Haddad',
            actorId: 'nurse1',
            at: DateTime(2026, 4, 1, 8, 15),
          );

      // The surgeon completes Time Out later in the same case.
      final afterTimeOut = afterSignIn
          .copyWith(timeOutCompleted: true)
          .withPhaseAttribution(
            previous: afterSignIn,
            actorName: 'Dr. Okonjo',
            actorId: 'surgeon1',
            at: DateTime(2026, 4, 1, 9, 5),
          );

      expect(afterTimeOut.signInBy, 'N. Haddad');
      expect(afterTimeOut.signInAt, DateTime(2026, 4, 1, 8, 15));
      expect(afterTimeOut.timeOutBy, 'Dr. Okonjo');
      expect(afterTimeOut.timeOutAt, DateTime(2026, 4, 1, 9, 5));
      expect(afterTimeOut.updatedBy, 'Dr. Okonjo');
    });

    test('reopening a phase clears the attestation it carried', () {
      final signed = blank()
          .copyWith(signInCompleted: true)
          .withPhaseAttribution(
            previous: null,
            actorName: 'N. Haddad',
            at: DateTime(2026, 4, 1, 8, 15),
          );
      expect(signed.signInBy, isNotNull);

      // A box is unticked, so the phase is no longer complete.
      final reopened = signed
          .copyWith(signInCompleted: false)
          .withPhaseAttribution(
            previous: signed,
            actorName: 'N. Haddad',
            at: DateTime(2026, 4, 1, 8, 40),
          );

      expect(reopened.signInCompleted, isFalse);
      expect(reopened.signInBy, isNull);
      expect(reopened.signInById, isNull);
      expect(reopened.signInAt, isNull);
    });
  });

  group('WHO checklist documentation state', () {
    test('a risk flagged on its own counts as documented', () {
      const blank = SignInChecklist();
      expect(blank.hasAnyEntry, isFalse);

      // Only an allergy recorded: no step ticked yet, but this is real
      // documentation and must not be hidden behind "not started".
      const allergyOnly = SignInChecklist(
        knownAllergy: true,
        allergyDetails: 'Penicillin - anaphylaxis',
      );
      expect(allergyOnly.hasAnyEntry, isTrue);
      expect(allergyOnly.isComplete, isFalse);

      const equipmentOnly = SignOutChecklist(equipmentIssues: true);
      expect(equipmentOnly.hasAnyEntry, isTrue);

      final checklist = WhoSurgicalChecklist(
        id: 'who_doc',
        surgeryId: 'surg_doc',
        patientId: 'pat_doc',
        encounterId: 'enc_doc',
        signIn: allergyOnly,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      expect(checklist.hasAnyEntry, isTrue);
      expect(checklist.isFullyComplete, isFalse);

      final untouched = checklist.copyWith(signIn: const SignInChecklist());
      expect(untouched.hasAnyEntry, isFalse);
    });
  });

  group('Surgical Count Reconciliation (single source of truth)', () {
    test('reconciles requires both the flag and the arithmetic', () {
      const balanced = SurgicalCountItem(
        itemName: 'Ray-Tec Gauze 4x4',
        initialCount: 10,
        addedCount: 5,
        finalCount: 15,
      );
      expect(balanced.reconciles, isTrue);

      // Arithmetic short by one: a sponge is unaccounted for, even though
      // nobody has flagged the row.
      const short = SurgicalCountItem(
        itemName: 'Ray-Tec Gauze 4x4',
        initialCount: 10,
        addedCount: 5,
        finalCount: 14,
      );
      expect(short.reconciles, isFalse);

      // Flagged by the team even though the numbers add up.
      const flagged = SurgicalCountItem(
        itemName: 'Suture Needles',
        initialCount: 4,
        finalCount: 4,
        isCorrect: false,
      );
      expect(flagged.reconciles, isFalse);
    });

    test('an undocumented count sheet is not "correct"', () {
      final record = PerioperativeNurseRecord.seed(
        surgeryId: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
      );
      expect(record.countsData, isEmpty);
      expect(record.countsReconciled, isFalse);
    });

    test('withCounts keeps the stored flag in step with the table', () {
      final record = PerioperativeNurseRecord.seed(
        surgeryId: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
      );

      final balanced = record.withCounts(const [
        SurgicalCountItem(itemName: 'Sponges', initialCount: 5, finalCount: 5),
      ]);
      expect(balanced.countsReconciled, isTrue);
      expect(balanced.countsCorrect, isTrue);

      // The stored flag must never claim "correct" while the reconciliation
      // table shows a discrepancy.
      final unbalanced = balanced.withCounts(const [
        SurgicalCountItem(itemName: 'Sponges', initialCount: 5, finalCount: 4),
      ]);
      expect(unbalanced.countsReconciled, isFalse);
      expect(unbalanced.countsCorrect, isFalse);
    });

    test('count writes preserve documentation the count sheet does not show', () {
      final record = PerioperativeNurseRecord(
        id: 'nurse_1',
        surgeryId: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        scrubNurseId: 'staff_7',
        urinaryCatheter: true,
        electrosurgicalPadSite: 'Right thigh',
        drainsPlaced: const [
          DrainItem(drainType: 'Jackson-Pratt', anatomicalLocation: 'Left pelvis'),
        ],
        specimensCollected: const ['Appendix'],
        dressingApplied: 'Dry gauze + island dressing',
        countsDiscrepancyNote: 'Recount performed at closure.',
        createdBy: 'Nurse Alex',
        createdById: 'staff_7',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );

      final afterCountEdit = record.withCounts(
        PerioperativeNurseRecord.standardInitialCounts,
      );

      expect(afterCountEdit.drainsPlaced, hasLength(1));
      expect(afterCountEdit.specimensCollected, ['Appendix']);
      expect(afterCountEdit.dressingApplied, 'Dry gauze + island dressing');
      expect(afterCountEdit.urinaryCatheter, isTrue);
      expect(afterCountEdit.electrosurgicalPadSite, 'Right thigh');
      expect(afterCountEdit.scrubNurseId, 'staff_7');
      expect(afterCountEdit.countsDiscrepancyNote, 'Recount performed at closure.');
      expect(afterCountEdit.createdBy, 'Nurse Alex');
      expect(afterCountEdit.createdById, 'staff_7');
      expect(afterCountEdit.createdAt, DateTime(2026, 1, 1));
      expect(afterCountEdit.countsData, hasLength(5));
    });
  });

  group('Dossier state is scoped to one case', () {
    late DatabaseService db;
    late SurgeryRepository repo;
    late SurgeryController ctrl;

    const caseA = 'surg_case_a';
    const caseB = 'surg_case_b';

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 100));

    PerioperativeNurseRecord nurseFor(String surgeryId, String name) =>
        PerioperativeNurseRecord(
          id: 'nurse_$surgeryId',
          surgeryId: surgeryId,
          patientId: 'pat_$surgeryId',
          encounterId: 'enc_$surgeryId',
          scrubNurseName: name,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
      repo = SurgeryRepository(db);
      Get.put<AuthService>(MockAuthService());
      ctrl = Get.put<SurgeryController>(SurgeryController(repo));
    });

    test('rebinding clears the previous case before the new streams emit', () async {
      await repo.savePerioperativeNurseRecord(nurseFor(caseA, 'Nurse Alex'));

      ctrl.bindSurgicalDossier(caseA);
      await settle();
      expect(ctrl.nurseRecordFor(caseA)?.scrubNurseName, 'Nurse Alex');

      // Synchronously after switching cases — no awaits — case A's record must
      // already be gone, or it renders under case B's patient banner.
      ctrl.bindSurgicalDossier(caseB);
      expect(ctrl.activeNurseRecord.value, isNull);
      expect(ctrl.boundDossierSurgeryId, caseB);
    });

    test('accessors never hand back another case\'s records', () async {
      await repo.savePerioperativeNurseRecord(nurseFor(caseA, 'Nurse Alex'));
      await repo.savePerioperativeNurseRecord(nurseFor(caseB, 'Nurse Bea'));

      ctrl.bindSurgicalDossier(caseA);
      await settle();
      expect(ctrl.nurseRecordFor(caseA)?.scrubNurseName, 'Nurse Alex');
      expect(ctrl.nurseRecordFor(caseB), isNull);

      ctrl.bindSurgicalDossier(caseB);
      await settle();
      expect(ctrl.nurseRecordFor(caseB)?.scrubNurseName, 'Nurse Bea');
      expect(ctrl.nurseRecordFor(caseA), isNull);
    });

    test('proceduresFor only returns procedures belonging to the case', () async {
      await repo.addProcedure(
        SurgicalProcedure(
          id: 'proc_a',
          surgeryId: caseA,
          patientId: 'pat_a',
          encounterId: 'enc_a',
          procedureName: 'Laparotomy',
          createdBy: 'Dr. Surgeon',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );

      ctrl.bindSurgicalDossier(caseA);
      await settle();

      expect(ctrl.proceduresFor(caseA), hasLength(1));
      expect(ctrl.proceduresFor(caseB), isEmpty);
      expect(ctrl.proceduresFor(''), isEmpty);
    });

    test('disposing the controller cancels its dossier subscriptions', () async {
      await repo.savePerioperativeNurseRecord(nurseFor(caseA, 'Nurse Alex'));

      ctrl.bindSurgicalDossier(caseA);
      await settle();
      expect(ctrl.activeNurseRecord.value?.scrubNurseName, 'Nurse Alex');

      await Get.delete<SurgeryController>();

      // Edit the stored record, carrying its version, so this is a legitimate
      // write rather than a stale one.
      final stored = await repo.getPerioperativeNurseRecord(caseA).first;
      // A live subscription here would keep writing into a disposed
      // controller — which is exactly what Rx.bindStream used to do.
      await repo.savePerioperativeNurseRecord(
        stored!.copyWith(scrubNurseName: 'Nurse Casey'),
      );
      await settle();
      expect(ctrl.activeNurseRecord.value?.scrubNurseName, 'Nurse Alex');
    });
  });
}
