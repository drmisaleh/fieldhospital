import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/mci/controllers/mci_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_command_dashboard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDb;
  late MciController mciCtrl;

  setUp(() {
    Get.reset();
    final mockAuth = MockAuthService();
    Get.put<AuthService>(mockAuth);
    mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb);
    mciCtrl = Get.put<MciController>(
      MciController(db: mockDb, autoStartTimer: false),
    );
  });

  tearDown(() {
    mciCtrl.onClose();
    Get.reset();
  });

  testWidgets('MciCommandDashboard renders live acuity cards and alarms',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    String? incidentId;
    await tester.runAsync(() async {
      incidentId = await mciCtrl.declareMci(
        name: 'Major Trauma Influx',
        incidentType: 'trauma',
      );

      final now = DateTime.now();
      await mockDb.addEncounter(ClinicalService(
        id: 'enc1',
        patientId: 'p1',
        type: ServiceType.er,
        timestamp: now,
        mciIncidentId: incidentId,
        triageLevel: ErTriageLevel.immediate,
      ));
      await mockDb.addEncounter(ClinicalService(
        id: 'enc2',
        patientId: 'p2',
        type: ServiceType.er,
        timestamp: now,
        mciIncidentId: incidentId,
        triageLevel: ErTriageLevel.urgent,
      ));
      await Future.delayed(const Duration(milliseconds: 50));
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciCommandDashboard(),
        ),
      ),
    );
    await tester.pump();

    // Verify Title & Incident Name
    expect(find.textContaining('MAJOR TRAUMA INFLUX'), findsOneWidget);

    // Verify Live Acuity Cards
    expect(find.text('RED'), findsOneWidget);
    expect(find.text('YELLOW'), findsOneWidget);
    expect(find.text('GREEN'), findsOneWidget);
    expect(find.text('BLACK'), findsOneWidget);
    expect(find.text('BLUE'), findsOneWidget);

    // Verify Bottleneck Alarm for Blood Bank (O-Neg < 4)
    // The blood bank is not open in this test: the reserve is not known,
    // and no alarm sounds on a made-up figure (it used to read 3).
    expect(find.text('BLOOD BANK CRITICAL'), findsNothing);
    expect(find.text('Not known'), findsOneWidget);

    // Toggle Wallboard TV Mode
    final tvButton = find.text('Wallboard TV Mode');
    expect(tvButton, findsOneWidget);
    await tester.tap(tvButton);
    await tester.pump();

    expect(find.text('Exit Wallboard'), findsOneWidget);
  });
}
