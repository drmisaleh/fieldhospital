import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/merge_mci_patient_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDb;
  late PatientRepository repo;
  late PatientController patientCtrl;

  setUp(() {
    Get.reset();
    final mockAuth = MockAuthService();
    Get.put<AuthService>(mockAuth);
    final authRepo = AuthRepository(mockAuth);
    Get.put<AuthController>(AuthController(authRepo));

    mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb);
    repo = PatientRepository(mockDb);
    Get.put<PatientRepository>(repo);
    patientCtrl = Get.put<PatientController>(PatientController(repo));
  });

  tearDown(() {
    Get.reset();
  });

  test('mergeMciPatient moves encounters and vitals, updates tag and soft-deactivates source',
      () async {
    final now = DateTime.now();
    final sourcePatient = Patient(
      id: 'src_casualty_1',
      name: 'MCI-2-004',
      dateOfBirth: DateTime(1995, 1, 1),
      nationalId: '',
      gender: Gender.male,
      phoneNumbers: [],
      createdAt: now,
      updatedAt: now,
      isUnidentified: true,
      unidentifiedLabel: 'MCI-RED-04',
    );

    final targetPatient = Patient(
      id: 'tgt_patient_1',
      name: 'Omar Khalil',
      dateOfBirth: DateTime(1994, 6, 15),
      nationalId: '987654321',
      gender: Gender.male,
      phoneNumbers: ['+970599123456'],
      createdAt: now.subtract(const Duration(days: 30)),
      updatedAt: now.subtract(const Duration(days: 30)),
      bloodGroup: 'O+',
    );

    await mockDb.addPatient(sourcePatient);
    await mockDb.addPatient(targetPatient);

    final enc = ClinicalService(
      id: 'enc_surge_1',
      patientId: sourcePatient.id,
      type: ServiceType.er,
      timestamp: now,
      casualtyTag: 'MCI-RED-04',
      triageLevel: ErTriageLevel.immediate,
    );
    await mockDb.addEncounter(enc);

    final vit = VitalEntry(
      id: 'vit_surge_1',
      patientId: sourcePatient.id,
      encounterId: enc.id,
      timestamp: now,
      bloodPressure: '80/50',
      heartRate: 130,
      takenBy: 'Triage Nurse',
      createdBy: 'Triage Nurse',
    );
    await mockDb.addVitalEntry(vit);

    // Verify initial association
    var encounters = await mockDb.getEncountersStream(sourcePatient.id).first;
    expect(encounters.length, 1);

    // Execute merge
    final result = await patientCtrl.mergeMciPatient(
      sourcePatientId: sourcePatient.id,
      targetPatientId: targetPatient.id,
      notes: 'Wristband matched by cousin; confirmed identity',
    );

    expect(result['success'], isTrue);
    expect(result['encounters_moved'], 1);
    expect(result['vitals_moved'], 1);

    // Verify encounters migrated to target
    final targetEncounters =
        await mockDb.getEncountersStream(targetPatient.id).first;
    expect(targetEncounters.length, 1);
    expect(targetEncounters.first.id, 'enc_surge_1');
    expect(targetEncounters.first.casualtyTag, 'MCI-RED-04');

    // Verify source patient soft-deactivated
    final patients = await mockDb.getPatientsOnce();
    final updatedSource =
        patients.firstWhere((p) => p.id == sourcePatient.id);
    expect(updatedSource.isMerged, isTrue);
    expect(updatedSource.mergedIntoId, targetPatient.id);
    expect(updatedSource.isUnidentified, isFalse);

    // Verify target patient retains disaster tag for wristband forensics
    final updatedTarget =
        patients.firstWhere((p) => p.id == targetPatient.id);
    expect(updatedTarget.unidentifiedLabel, 'MCI-RED-04');
  });

  testWidgets('MergeMciPatientDialog allows searching and merging target record',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final now = DateTime.now();
    final sourcePatient = Patient(
      id: 'src_dialog_1',
      name: 'MCI-2-009',
      dateOfBirth: DateTime(1998, 1, 1),
      nationalId: '',
      gender: Gender.female,
      phoneNumbers: [],
      createdAt: now,
      updatedAt: now,
      isUnidentified: true,
      unidentifiedLabel: 'MCI-YELLOW-09',
    );

    final targetPatient = Patient(
      id: 'tgt_dialog_1',
      name: 'Fatima Naser',
      dateOfBirth: DateTime(1997, 4, 10),
      nationalId: '1122334455',
      gender: Gender.female,
      phoneNumbers: ['+970599887766'],
      createdAt: now.subtract(const Duration(days: 10)),
      updatedAt: now.subtract(const Duration(days: 10)),
      bloodGroup: 'A+',
    );

    await tester.runAsync(() async {
      await mockDb.addPatient(sourcePatient);
      await mockDb.addPatient(targetPatient);
    });
    patientCtrl.patients.assignAll([sourcePatient, targetPatient]);

    bool mergedCallbackCalled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MergeMciPatientDialog(
            sourcePatient: sourcePatient,
            onMerged: () => mergedCallbackCalled = true,
          ),
        ),
      ),
    );
    await tester.pump();

    // Verify source card display
    expect(find.text('Reconcile MCI Casualty Record'), findsOneWidget);
    expect(find.text('TEMPORARY CASUALTY'), findsOneWidget);
    expect(find.text('MCI-2-009 (MCI-YELLOW-09)'), findsOneWidget);

    // Search and select target patient
    final searchInput = find.byType(TextField).first;
    await tester.enterText(searchInput, 'Fatima');
    await tester.pump();

    expect(find.text('Fatima Naser'), findsOneWidget);
    await tester.tap(find.text('Fatima Naser'));
    await tester.pump();

    // Verify target patient selected
    expect(find.text('Target profile selected for merge'), findsOneWidget);
    expect(find.text('1122334455'), findsOneWidget);

    // Confirm merge button enabled
    final confirmBtn = find.text('Confirm & Merge Records');
    expect(confirmBtn, findsOneWidget);
    await tester.tap(confirmBtn);
    await tester.pump(const Duration(milliseconds: 50));

    expect(mergedCallbackCalled, isTrue);
  });

  test('registering new patient captures created_by with auth user id', () async {
    final patient = await patientCtrl.registerPatient(
      name: 'Youssef Mansour',
      dateOfBirth: DateTime(1990, 5, 20),
      nationalId: '123456789',
      gender: Gender.male,
      phoneNumbers: ['+970599000111'],
      bloodGroup: 'B+',
    );

    expect(patient, isNotNull);
    final mockAuth = Get.find<AuthService>();
    expect(patient!.createdBy, mockAuth.currentUser?.uid);

    final fetched = (await mockDb.getPatientsOnce()).firstWhere((p) => p.id == patient.id);
    expect(fetched.createdBy, mockAuth.currentUser?.uid);
  });

  testWidgets('MergeMciPatientDialog hides other rapid intake and unidentified profiles from candidates',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final now = DateTime.now();
    final sourcePatient = Patient(
      id: 'src_rec_1',
      name: 'Unidentified MCI-001',
      dateOfBirth: DateTime(1995, 1, 1),
      nationalId: '',
      gender: Gender.male,
      phoneNumbers: [],
      createdAt: now,
      updatedAt: now,
      isUnidentified: true,
      createdViaRapidIntake: true,
    );

    final otherRapidIntake = Patient(
      id: 'other_rapid_1',
      name: 'Unidentified MCI-002',
      dateOfBirth: DateTime(1992, 1, 1),
      nationalId: '',
      gender: Gender.female,
      phoneNumbers: [],
      createdAt: now,
      updatedAt: now,
      isUnidentified: true,
      createdViaRapidIntake: true,
    );

    final otherUnidentified = Patient(
      id: 'other_unid_1',
      name: 'Casualty X',
      dateOfBirth: DateTime(1988, 1, 1),
      nationalId: '',
      gender: Gender.male,
      phoneNumbers: [],
      createdAt: now,
      updatedAt: now,
      isUnidentified: true,
      createdViaRapidIntake: false,
    );

    final permanentPatient = Patient(
      id: 'perm_patient_1',
      name: 'Khalil Al-Wazir',
      dateOfBirth: DateTime(1985, 3, 15),
      nationalId: '9988776655',
      gender: Gender.male,
      phoneNumbers: ['+970599112233'],
      createdAt: now.subtract(const Duration(days: 20)),
      updatedAt: now.subtract(const Duration(days: 20)),
      isUnidentified: false,
      createdViaRapidIntake: false,
    );

    patientCtrl.patients.assignAll([
      sourcePatient,
      otherRapidIntake,
      otherUnidentified,
      permanentPatient,
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MergeMciPatientDialog(sourcePatient: sourcePatient),
        ),
      ),
    );
    await tester.pump();

    // Permanent patient should be visible in candidate list
    expect(find.text('Khalil Al-Wazir'), findsOneWidget);

    // Rapid intake and other unidentified casualty profiles must be HIDDEN
    expect(find.text('Unidentified MCI-002'), findsNothing);
    expect(find.text('Casualty X'), findsNothing);
  });

  testWidgets('MergeMciPatientDialog allows creating new patient profile inline and selecting as target',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final now = DateTime.now();
    final sourcePatient = Patient(
      id: 'src_create_merge_1',
      name: 'Unidentified MCI-003',
      dateOfBirth: DateTime(1996, 1, 1),
      nationalId: '',
      gender: Gender.female,
      phoneNumbers: [],
      createdAt: now,
      updatedAt: now,
      isUnidentified: true,
      createdViaRapidIntake: true,
    );

    // The merge looks the casualty up in the database. The controller's
    // list used to be the mock's own list object, so assigning to it
    // seeded both; it is a copy now, as a real stream's would be.
    await tester.runAsync(() => mockDb.addPatient(sourcePatient));
    patientCtrl.patients.assignAll([sourcePatient]);

    bool mergedCalled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MergeMciPatientDialog(
            sourcePatient: sourcePatient,
            onMerged: () => mergedCalled = true,
          ),
        ),
      ),
    );
    await tester.pump();

    // Tap "Create New"
    expect(find.text('Create New'), findsOneWidget);
    await tester.tap(find.text('Create New'));
    await tester.pump();

    // Verify inline form appears
    expect(find.text('NEW PATIENT PROFILE'), findsOneWidget);
    expect(find.text('Full Name *'), findsOneWidget);

    // Enter details for the new permanent patient
    await tester.enterText(find.byType(TextFormField).first, 'Maryam Hassan');
    await tester.pump();

    // Tap Save & Select Profile
    final saveBtn = find.text('Save & Select Profile');
    expect(saveBtn, findsOneWidget);
    await tester.tap(saveBtn);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    // Verify newly registered patient is selected as target
    expect(find.text('Target profile selected for merge'), findsOneWidget);
    expect(find.text('Maryam Hassan'), findsOneWidget);

    // Tap Confirm & Merge Records
    final confirmBtn = find.text('Confirm & Merge Records');
    await tester.tap(confirmBtn);
    await tester.pump(const Duration(milliseconds: 50));

    expect(mergedCalled, isTrue);
  });
}
