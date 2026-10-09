import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/controllers/mci_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/views/mci_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_command_dashboard.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_intake_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_incident.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/declare_mci_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDb;
  late MciController mciCtrl;

  final testIncident = MciIncident(
    id: 'test-incident-uuid-1234',
    name: 'Harbor Explosion Surge',
    incidentType: MciIncidentType.explosion,
    tagPrefix: 'MCI-18SEP-',
    casualtySeq: 12,
    declaredAt: DateTime.now().subtract(const Duration(minutes: 45)),
    declaredById: 'staff-user-id',
    declaredBy: 'Dr. Triage Officer',
  );

  setUp(() {
    Get.reset();
    final mockAuth = MockAuthService();
    Get.put<AuthService>(mockAuth);
    mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb);
    Get.put<PatientRepository>(PatientRepository(mockDb));

    Get.put<DashboardController>(DashboardController());
    Get.put<PatientController>(PatientController(Get.find<PatientRepository>()));
    mciCtrl = Get.put<MciController>(
      MciController(db: mockDb, autoStartTimer: false),
    );
  });

  tearDown(() {
    mciCtrl.onClose();
    Get.reset();
  });

  testWidgets('MciPortalTab renders Standby view when no incident is active', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciPortalTab(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('STANDBY'), findsOneWidget);
    expect(find.text('Mass Casualty Incident Mode is Standby'), findsOneWidget);
    expect(find.text('Declare Mass Casualty Incident'), findsOneWidget);
    // Sub-tabs should be hidden in standby state
    expect(find.text('Casualty Board'), findsNothing);
  });

  testWidgets('MciPortalTab opens DeclareMciDialog when tapping declare button in standby', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciPortalTab(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Declare Mass Casualty Incident'));
    await tester.pumpAndSettle();

    expect(find.byType(DeclareMciDialog), findsOneWidget);
    expect(find.text('Incident Name / Location *'), findsOneWidget);
  });

  testWidgets('MciPortalTab renders TabBar with all 3 sub-tabs when incident is active', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    mciCtrl.liveIncident.value = testIncident;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciPortalTab(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('LIVE MCI ACTIVE'), findsOneWidget);
    expect(find.text('Casualty Operations'), findsOneWidget);
    expect(find.text('Rapid Intake'), findsWidgets);
    expect(find.text('Tactical Command'), findsOneWidget);
    expect(find.text('Stand Down'), findsOneWidget);
  });

  testWidgets('MciPortalTab switches views when tapping TabBar items during active incident', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    mciCtrl.liveIncident.value = testIncident;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciPortalTab(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Initially in Casualty Operations
    expect(find.byType(MciCommandDashboard), findsNothing);
    expect(find.byType(MciIntakePanel), findsNothing);

    // Switch to Tactical Command
    await tester.tap(find.text('Tactical Command'));
    await tester.pumpAndSettle();
    expect(find.byType(MciCommandDashboard), findsOneWidget);

    // Switch back to Casualty Operations and open Rapid Intake
    await tester.tap(find.text('Casualty Operations'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rapid Intake').first);
    await tester.pumpAndSettle();
    expect(find.byType(MciIntakePanel), findsOneWidget);
  });

  testWidgets('MciPortalTab respects initialTab parameter when incident is active', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    mciCtrl.liveIncident.value = testIncident;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciPortalTab(initialTab: 'command'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MciCommandDashboard), findsOneWidget);
  });

  testWidgets('MciPortalTab opens full-screen intake when initialTab is intake', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    mciCtrl.liveIncident.value = testIncident;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciPortalTab(initialTab: 'intake'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MciIntakePanel), findsOneWidget);
    expect(find.text('FULL-SCREEN RAPID INTAKE'), findsOneWidget);
    expect(find.text('Back to Casualty Operations'), findsOneWidget);
    expect(find.text('REGISTER & NEXT (<10s)'), findsOneWidget);
    expect(find.text('REGISTER & OPEN CHART'), findsOneWidget);

    // Tapping Back to Casualty Operations closes intake view and restores board
    await tester.tap(find.text('Back to Casualty Operations'));
    await tester.pumpAndSettle();

    expect(find.byType(MciIntakePanel), findsNothing);
    expect(find.text('FULL-SCREEN RAPID INTAKE'), findsNothing);
  });

  testWidgets('MciPortalTab full-screen intake allows registering one patient after another', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    mciCtrl.liveIncident.value = testIncident;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciPortalTab(initialTab: 'intake'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MciIntakePanel), findsOneWidget);

    // Enter first patient
    await tester.enterText(
      find.byType(TextField).first,
      'Patient One: Shrapnel wound',
    );
    await pickAgeAndSex(tester);

    final nextBtn = find.text('REGISTER & NEXT (<10s)');
    await tester.ensureVisible(nextBtn);
    await tester.tap(nextBtn);
    await tester.pumpAndSettle();

    // Verify still in full-screen intake and ready for next patient
    expect(find.byType(MciIntakePanel), findsOneWidget);
    expect(find.text('FULL-SCREEN RAPID INTAKE'), findsOneWidget);
    expect(find.textContaining('Form is cleared and ready for the next patient'), findsOneWidget);

    // Register second patient
    ScaffoldMessenger.of(tester.element(find.byType(MciIntakePanel))).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'Patient Two: Blast concussion',
    );
    // The cleared form asks again: nothing carries over from the last casualty.
    await pickAgeAndSex(tester);
    await tester.ensureVisible(nextBtn);
    await tester.tap(nextBtn);
    await tester.pumpAndSettle();

    // Verify both casualties created
    final encounters = await mockDb.getAllEncountersStream().first;
    expect(encounters.length, greaterThanOrEqualTo(2));
  });

  Patient makePatient(String id, String name) {
    return Patient(
      id: id,
      name: name,
      dateOfBirth: DateTime(1990, 1, 1),
      gender: Gender.male,
      phoneNumbers: const ['123456'],
      nationalId: 'NAT-$id',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  testWidgets('Casualty Operations shows only MCI casualties when Live Incident Only is checked', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final dashCtrl = Get.find<DashboardController>();
    final patCtrl = Get.find<PatientController>();

    final mciPatient = makePatient('pat-mci-1', 'MCI Blast Victim');
    final regularPatient = makePatient('pat-reg-2', 'Regular ER Patient');
    patCtrl.patientsById.assignAll({
      mciPatient.id: mciPatient,
      regularPatient.id: regularPatient,
    });

    final now = DateTime.now();
    final mciEncounter = ClinicalService(
      id: 'enc-mci-1',
      patientId: mciPatient.id,
      type: ServiceType.er,
      timestamp: now,
      mciIncidentId: testIncident.id,
      casualtyTag: 'MCI-01',
      triageLevel: ErTriageLevel.immediate,
    );
    final regularEncounter = ClinicalService(
      id: 'enc-reg-2',
      patientId: regularPatient.id,
      type: ServiceType.er,
      timestamp: now,
      triageLevel: ErTriageLevel.urgent,
    );

    dashCtrl.allEncounters.assignAll([mciEncounter, regularEncounter]);
    mciCtrl.incidentEncounters.assignAll([mciEncounter]);
    mciCtrl.liveIncident.value = testIncident;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciPortalTab(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // With Live Incident Only selected by default, only MCI patient should be displayed
    expect(find.text('MCI Blast Victim'), findsOneWidget);
    expect(find.text('MCI-01'), findsOneWidget);
    expect(find.text('Regular ER Patient'), findsNothing);

    // Uncheck "Live Incident Only"
    await tester.tap(find.text('Live Incident Only'));
    await tester.pumpAndSettle();

    // Now both should be displayed
    expect(find.text('MCI Blast Victim'), findsOneWidget);
    expect(find.text('Regular ER Patient'), findsOneWidget);

    // Re-check "Live Incident Only"
    await tester.tap(find.text('Live Incident Only'));
    await tester.pumpAndSettle();

    expect(find.text('MCI Blast Victim'), findsOneWidget);
    expect(find.text('Regular ER Patient'), findsNothing);
  });

  testWidgets('Casualty Operations shows empty board when Live Incident has no casualties and Live Incident Only is checked', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final dashCtrl = Get.find<DashboardController>();
    final patCtrl = Get.find<PatientController>();

    final regularPatient = makePatient('pat-reg-99', 'Regular Walk-in ER Patient');
    patCtrl.patientsById.assignAll({regularPatient.id: regularPatient});

    final now = DateTime.now();
    final regularEncounter = ClinicalService(
      id: 'enc-reg-99',
      patientId: regularPatient.id,
      type: ServiceType.er,
      timestamp: now,
      triageLevel: ErTriageLevel.nonUrgent,
    );

    // There are regular ER encounters today, but 0 MCI casualties
    dashCtrl.allEncounters.assignAll([regularEncounter]);
    mciCtrl.incidentEncounters.clear();
    mciCtrl.liveIncident.value = testIncident;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciPortalTab(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Empty board state should be rendered, not the regular ER patient
    expect(find.text('No Casualties on Board'), findsOneWidget);
    expect(find.text('Regular Walk-in ER Patient'), findsNothing);
  });
}

/// The age group and sex the responder chooses: neither is chosen for them.
Future<void> pickAgeAndSex(WidgetTester tester) async {
  final adult = find.widgetWithText(FilterChip, 'Adult (18-64y)');
  await tester.ensureVisible(adult);
  await tester.tap(adult);
  await tester.pumpAndSettle();
  final unknown = find.text('Unknown / Other');
  await tester.ensureVisible(unknown);
  await tester.tap(unknown);
  await tester.pumpAndSettle();
}
