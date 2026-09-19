import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_incident.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/controllers/mci_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/views/mci_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDb;
  late MciController mciCtrl;
  late DashboardController dashCtrl;
  late PatientController patientCtrl;

  final pastIncident1 = MciIncident(
    id: 'past-inc-1',
    name: 'Industrial Chemical Leak',
    incidentType: MciIncidentType.outbreak,
    tagPrefix: 'MCI-01AUG-',
    casualtySeq: 10,
    declaredAt: DateTime(2026, 8, 1, 10, 0),
    declaredBy: 'Dr. Sarah Smith',
    stoodDownAt: DateTime(2026, 8, 1, 16, 30),
    notes: 'Chlorine vapor containment completed',
  );

  final pastIncident2 = MciIncident(
    id: 'past-inc-2',
    name: 'Bridge Collapse Surge',
    incidentType: MciIncidentType.trauma,
    tagPrefix: 'MCI-15AUG-',
    casualtySeq: 25,
    declaredAt: DateTime(2026, 8, 15, 12, 0),
    declaredBy: 'Dr. John Miller',
    stoodDownAt: DateTime(2026, 8, 15, 20, 0),
  );

  setUp(() {
    Get.reset();
    final mockAuth = MockAuthService();
    Get.put<AuthService>(mockAuth);
    mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb);
    Get.put<PatientRepository>(PatientRepository(mockDb));

    dashCtrl = Get.put<DashboardController>(DashboardController());
    patientCtrl = Get.put<PatientController>(
        PatientController(Get.find<PatientRepository>()));
    mciCtrl = Get.put<MciController>(
      MciController(db: mockDb, autoStartTimer: false),
    );
  });

  tearDown(() {
    mciCtrl.onClose();
    Get.reset();
  });

  test('MciController.getIncidentStats accurately computes total and unresolved patients', () {
    final now = DateTime.now();

    final pat1 = Patient(
      id: 'p1',
      nationalId: '1001',
      name: 'John Doe',
      gender: Gender.male,
      dateOfBirth: DateTime(1990, 1, 1),
      phoneNumbers: const [],
      createdAt: now,
      updatedAt: now,
      isUnidentified: false,
    );

    final pat2 = Patient(
      id: 'p2',
      nationalId: '',
      name: 'Unidentified Female #4',
      gender: Gender.female,
      dateOfBirth: DateTime(1995, 1, 1),
      phoneNumbers: const [],
      createdAt: now,
      updatedAt: now,
      isUnidentified: true,
    );

    final pat3 = Patient(
      id: 'p3',
      nationalId: '1003',
      name: 'Michael Brown',
      gender: Gender.male,
      dateOfBirth: DateTime(1985, 1, 1),
      phoneNumbers: const [],
      createdAt: now,
      updatedAt: now,
      isUnidentified: false,
    );

    final patientsMap = {
      'p1': pat1,
      'p2': pat2,
      'p3': pat3,
    };

    // Encounter 1: Discharged and identified -> RESOLVED
    final enc1 = ClinicalService(
      id: 'e1',
      patientId: 'p1',
      type: ServiceType.er,
      timestamp: now.subtract(const Duration(hours: 5)),
      mciIncidentId: 'past-inc-1',
      casualtyTag: 'MCI-01AUG-001',
      triageLevel: ErTriageLevel.urgent,
      dischargeDateTime: now.subtract(const Duration(hours: 1)),
      disposition: EncounterDisposition.dischargeHome,
    );

    // Encounter 2: Discharged but unidentified -> UNRESOLVED (identity pending)
    final enc2 = ClinicalService(
      id: 'e2',
      patientId: 'p2',
      type: ServiceType.er,
      timestamp: now.subtract(const Duration(hours: 4)),
      mciIncidentId: 'past-inc-1',
      casualtyTag: 'MCI-01AUG-002',
      triageLevel: ErTriageLevel.immediate,
      dischargeDateTime: now.subtract(const Duration(hours: 2)),
      disposition: EncounterDisposition.referToHospital,
    );

    // Encounter 3: Identified but not yet discharged -> UNRESOLVED (in hospital)
    final enc3 = ClinicalService(
      id: 'e3',
      patientId: 'p3',
      type: ServiceType.er,
      timestamp: now.subtract(const Duration(hours: 3)),
      mciIncidentId: 'past-inc-1',
      casualtyTag: 'MCI-01AUG-003',
      triageLevel: ErTriageLevel.nonUrgent,
      dischargeDateTime: null, // Still active
    );

    // Encounter 4: Belongs to different incident
    final enc4 = ClinicalService(
      id: 'e4',
      patientId: 'p1',
      type: ServiceType.er,
      timestamp: now,
      mciIncidentId: 'other-incident',
      casualtyTag: 'OTHER-001',
    );

    final allEncounters = [enc1, enc2, enc3, enc4];

    final stats = mciCtrl.getIncidentStats(pastIncident1, allEncounters, patientsMap);

    expect(stats.totalPatients, 3);
    expect(stats.unresolvedPatients, 2); // enc2 (unidentified) + enc3 (undischarged)
    expect(stats.activeEncountersCount, 1); // enc3
    expect(stats.unidentifiedPatientsCount, 1); // enc2
    expect(stats.triageCounts[ErTriageLevel.immediate], 1);
    expect(stats.triageCounts[ErTriageLevel.urgent], 1);
    expect(stats.triageCounts[ErTriageLevel.nonUrgent], 1);
  });

  testWidgets('MciPortalTab displays previous MCIs with patient count and unresolved badge when inactive', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    // Populate mockDb past incidents
    mciCtrl.allIncidents.assignAll([pastIncident1, pastIncident2]);

    final pat1 = Patient(
      id: 'pat-1',
      nationalId: '',
      name: 'Unidentified Casualty #1',
      gender: Gender.male,
      dateOfBirth: DateTime(1992, 1, 1),
      phoneNumbers: const [],
      createdAt: DateTime(2026, 8, 1, 11, 0),
      updatedAt: DateTime(2026, 8, 1, 11, 0),
      isUnidentified: true,
    );
    patientCtrl.patients.assignAll([pat1]);

    final enc1 = ClinicalService(
      id: 'enc-1',
      patientId: 'pat-1',
      type: ServiceType.er,
      timestamp: DateTime(2026, 8, 1, 11, 0),
      mciIncidentId: 'past-inc-1',
      casualtyTag: 'MCI-01AUG-001',
      triageLevel: ErTriageLevel.immediate,
      dischargeDateTime: null, // Active
    );
    dashCtrl.allEncounters.assignAll([enc1]);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciPortalTab(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Standby state and previous incidents section header
    expect(find.text('STANDBY'), findsOneWidget);
    expect(find.text('Previous Mass Casualty Incidents'), findsOneWidget);
    expect(find.text('Industrial Chemical Leak'), findsOneWidget);
    expect(find.text('Bridge Collapse Surge'), findsOneWidget);

    // Verify stats for past incident 1 (1 patient, 1 unresolved)
    expect(find.text('1 Patient'), findsOneWidget);
    expect(find.text('1 Unresolved Patient'), findsOneWidget);
    expect(find.text('1 in hospital • 1 unidentified'), findsOneWidget);

    // Verify stats for past incident 2 (0 patients, all resolved)
    expect(find.text('0 Patients During MCI'), findsOneWidget);
    expect(find.text('All Patients Resolved'), findsOneWidget);

    // Test expanding casualties list
    final viewCasualtiesFinder = find.text('View Casualties (1)');
    expect(viewCasualtiesFinder, findsOneWidget);
    await tester.ensureVisible(viewCasualtiesFinder);
    await tester.pumpAndSettle();
    await tester.tap(viewCasualtiesFinder);
    await tester.pumpAndSettle();

    expect(find.text('MCI-01AUG-001'), findsOneWidget);
    expect(find.text('Status: Active Visit (In Hospital)'), findsOneWidget);
    expect(find.text('Merge'), findsOneWidget); // Unidentified patient has Merge action
  });

  testWidgets('MciPortalTab search filters previous MCIs', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    mciCtrl.allIncidents.assignAll([pastIncident1, pastIncident2]);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciPortalTab(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Industrial Chemical Leak'), findsOneWidget);
    expect(find.text('Bridge Collapse Surge'), findsOneWidget);

    // Enter search text
    await tester.enterText(
      find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText?.contains('Filter previous incidents') == true,
      ),
      'Bridge',
    );
    await tester.pumpAndSettle();

    expect(find.text('Bridge Collapse Surge'), findsOneWidget);
    expect(find.text('Industrial Chemical Leak'), findsNothing);
  });
}
