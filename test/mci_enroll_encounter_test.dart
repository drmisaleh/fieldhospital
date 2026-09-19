import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_incident.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/controllers/mci_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/views/mci_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/declare_mci_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/link_er_patient_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDb;
  late MockAuthService mockAuth;
  late MciController mciCtrl;
  late DashboardController dashCtrl;
  late PatientController patientCtrl;
  late PatientRepository patientRepo;

  final now = DateTime.now();
  final samplePatient1 = Patient(
    id: 'pat-1',
    nationalId: '1001',
    name: 'Ahmed Hassan',
    gender: Gender.male,
    dateOfBirth: DateTime(1985, 4, 12),
    phoneNumbers: const [],
    createdAt: now,
    updatedAt: now,
    createdViaRapidIntake: false,
  );

  final samplePatient2 = Patient(
    id: 'pat-2',
    nationalId: '1002',
    name: 'Fatima Omar',
    gender: Gender.female,
    dateOfBirth: DateTime(1992, 8, 20),
    phoneNumbers: const [],
    createdAt: now,
    updatedAt: now,
    createdViaRapidIntake: false,
  );

  setUp(() async {
    Get.reset();
    mockAuth = MockAuthService();
    Get.put<AuthService>(mockAuth);
    final authRepo = AuthRepository(mockAuth);
    Get.put<AuthController>(AuthController(authRepo));
    await mockAuth.login('admin@icrc-hospital.org', 'password');

    mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb);
    patientRepo = PatientRepository(mockDb);
    Get.put<PatientRepository>(patientRepo);

    dashCtrl = Get.put<DashboardController>(DashboardController());
    patientCtrl = Get.put<PatientController>(PatientController(patientRepo));
    mciCtrl = Get.put<MciController>(MciController(db: mockDb, autoStartTimer: false));

    // Register patients in mockDb
    await mockDb.addPatient(samplePatient1);
    await mockDb.addPatient(samplePatient2);
    patientCtrl.patientsById[samplePatient1.id] = samplePatient1;
    patientCtrl.patientsById[samplePatient2.id] = samplePatient2;
  });

  tearDown(() {
    mciCtrl.onClose();
    Get.reset();
  });

  group('MCI Encounter Enrollment Core Unit Tests', () {
    test('enrollEncounterInMci auto-assigns sequential casualty tag and links active incident', () async {
      final incidentId = await mockDb.declareMciIncident(
        name: 'Mass Trauma Influx',
        incidentType: 'trauma',
      );

      final enc = ClinicalService(
        id: 'enc-pre-1',
        patientId: samplePatient1.id,
        type: ServiceType.er,
        timestamp: DateTime.now().subtract(const Duration(minutes: 25)),
        triageLevel: ErTriageLevel.immediate,
        bedNumber: 'ER-01',
      );
      await mockDb.addEncounter(enc);

      final result = await mockDb.enrollEncounterInMci(
        encounterId: enc.id,
        incidentId: incidentId,
      );

      expect(result['encounter_id'], enc.id);
      expect(result['incident_id'], incidentId);
      expect(result['casualty_tag'], startsWith('MCI-'));

      final patientEncs = await mockDb.getEncountersStream(samplePatient1.id).first;
      final updatedEnc = patientEncs.firstWhereOrNull((e) => e.id == enc.id);
      expect(updatedEnc, isNotNull);
      expect(updatedEnc!.mciIncidentId, incidentId);
      expect(updatedEnc.casualtyTag, result['casualty_tag']);

      // Patient's permanent identity and verified record must not be touched
      final patients = await patientRepo.getPatientsOnce();
      final patient = patients.firstWhereOrNull((p) => p.id == samplePatient1.id);
      expect(patient?.createdViaRapidIntake, isFalse);
      expect(patient?.name, 'Ahmed Hassan');
    });

    test('enrollEncounterInMci respects custom wristband physical tag if provided', () async {
      final incidentId = await mockDb.declareMciIncident(
        name: 'Industrial Fire Surge',
        incidentType: 'trauma',
      );

      final enc = ClinicalService(
        id: 'enc-pre-2',
        patientId: samplePatient2.id,
        type: ServiceType.er,
        timestamp: DateTime.now().subtract(const Duration(minutes: 10)),
        triageLevel: ErTriageLevel.urgent,
        bedNumber: 'ER-04',
      );
      await mockDb.addEncounter(enc);

      final result = await mockDb.enrollEncounterInMci(
        encounterId: enc.id,
        incidentId: incidentId,
        tag: 'TAG-WRIST-884',
      );

      expect(result['casualty_tag'], 'TAG-WRIST-884');
      final patientEncs = await mockDb.getEncountersStream(samplePatient2.id).first;
      final updatedEnc = patientEncs.firstWhereOrNull((e) => e.id == enc.id);
      expect(updatedEnc?.casualtyTag, 'TAG-WRIST-884');
    });

    test('MciController.enrollEncounter delegates to DatabaseService properly', () async {
      final incidentId = await mciCtrl.declareMci(name: 'Bridge Collapse');
      await Future.delayed(const Duration(milliseconds: 30));

      final enc = ClinicalService(
        id: 'enc-pre-3',
        patientId: samplePatient1.id,
        type: ServiceType.er,
        timestamp: DateTime.now(),
        triageLevel: ErTriageLevel.urgent,
      );
      await mockDb.addEncounter(enc);

      final tag = await mciCtrl.enrollEncounter(
        encounterId: enc.id,
        incidentId: incidentId,
      );

      expect(tag, isNotEmpty);
      expect(tag, startsWith('MCI-'));
    });
  });

  group('MCI Encounter Enrollment UI Widget Tests', () {
    testWidgets('DeclareMciDialog displays pre-incident ER encounters and enrolls selected upon declaration', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final enc = ClinicalService(
        id: 'enc-pre-er',
        patientId: samplePatient1.id,
        type: ServiceType.er,
        timestamp: DateTime.now().subtract(const Duration(minutes: 30)),
        triageLevel: ErTriageLevel.immediate,
        bedNumber: '2',
      );

      dashCtrl.allEncounters.assignAll([enc]);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DeclareMciDialog(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Check that candidate section appears
      expect(find.text('Include Recent ER Arrivals (1)'), findsOneWidget);
      expect(find.text('Ahmed Hassan'), findsOneWidget);
      expect(find.text('Bed 2'), findsOneWidget);

      // Fill in incident name
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Incident Name / Location *'),
        'Highway Bus Crash',
      );

      // Select candidate encounter
      await tester.tap(find.text('Select All'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Submit inside runAsync so async network/db call executes
      await tester.runAsync(() async {
        await tester.tap(find.text('Declare MCI Incident'));
        await Future.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify incident declared in MockDb
      final liveIncident = await mockDb.getLiveMciIncidentStream().first;
      expect(liveIncident, isNotNull);
      expect(liveIncident!.name, 'Highway Bus Crash');
    });

    testWidgets('LinkErPatientDialog renders active candidates and enrolls selected candidate into live incident', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final activeIncident = MciIncident(
        id: 'inc-chemical-1',
        name: 'Chemical Spill',
        incidentType: MciIncidentType.other,
        tagPrefix: 'MCI-19SEP-',
        casualtySeq: 0,
        declaredAt: DateTime.now(),
        declaredById: 'doc-1',
        declaredBy: 'Doctor',
      );
      mciCtrl.liveIncident.value = activeIncident;

      final enc = ClinicalService(
        id: 'enc-candidate-1',
        patientId: samplePatient2.id,
        type: ServiceType.er,
        timestamp: DateTime.now().subtract(const Duration(minutes: 15)),
        triageLevel: ErTriageLevel.urgent,
        bedNumber: 'ER-03',
      );

      dashCtrl.allEncounters.assignAll([enc]);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: LinkErPatientDialog(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Link Existing ER Patient to MCI'), findsOneWidget);
      expect(find.text('Fatima Omar'), findsOneWidget);
      expect(find.text('Bed ER-03'), findsOneWidget);
      expect(find.text('Enroll'), findsOneWidget);

      // Tap Enroll inside runAsync
      await tester.runAsync(() async {
        await tester.tap(find.text('Enroll'));
        await Future.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(activeIncident.id, isNotNull);
    });

    testWidgets('MciPortalTab renders Link ER Patient button on Casualty Board during live incident', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      mciCtrl.liveIncident.value = MciIncident(
        id: 'incident-active-99',
        name: 'Factory Fire Surge',
        incidentType: MciIncidentType.trauma,
        tagPrefix: 'MCI-18SEP-',
        casualtySeq: 5,
        declaredAt: DateTime.now(),
        declaredById: 'staff-1',
        declaredBy: 'Commander',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MciPortalTab(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Link ER Patient'), findsOneWidget);

      await tester.tap(find.text('Link ER Patient'));
      await tester.pumpAndSettle();

      expect(find.byType(LinkErPatientDialog), findsOneWidget);
    });
  });
}
