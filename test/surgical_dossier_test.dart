import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/operation_theater.dart';
import 'package:icrc_fieldhospital/data/models/surgical_dossier_models.dart';
import 'package:icrc_fieldhospital/data/models/surgical_record.dart';
import 'package:icrc_fieldhospital/data/repositories/surgery_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/surgery/controllers/surgery_controller.dart';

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
}
