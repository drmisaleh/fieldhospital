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

import 'package:icrc_fieldhospital/data/models/mci_incident.dart';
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
    expect(find.text('Tactical Command'), findsOneWidget);
    expect(find.text('Quick Intake'), findsWidgets);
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

    // Switch back to Casualty Operations and open Quick Intake
    await tester.tap(find.text('Casualty Operations'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quick Intake').first);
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

  testWidgets('MciPortalTab opens intake drawer when initialTab is intake', (tester) async {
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
  });
}
