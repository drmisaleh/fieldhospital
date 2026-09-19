import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/mci/controllers/mci_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_intake_panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDb;

  setUp(() {
    Get.reset();
    mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb, permanent: true);
    Get.put<MciController>(MciController(db: mockDb), permanent: true);
  });

  tearDown(() {
    Get.reset();
  });

  testWidgets('MciIntakePanel renders all austere controls and submits casualty',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    bool registered = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MciIntakePanel(
            onCasualtyRegistered: () => registered = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify sections
    expect(find.text('1. TRIAGE LEVEL ACUITY'), findsOneWidget);
    expect(find.text('2. CASUALTY ESTIMATION & WRISTBAND'), findsOneWidget);
    expect(find.text('3. ANATOMICAL INJURY SELECTOR'), findsOneWidget);
    expect(find.text('4. RAPID VITALS (OPTIONAL)'), findsOneWidget);

    // Verify Triage buttons
    expect(find.text('RED'), findsOneWidget);
    expect(find.text('YELLOW'), findsOneWidget);
    expect(find.text('GREEN'), findsOneWidget);
    expect(find.text('BLACK'), findsOneWidget);

    // Enter physical description
    await tester.enterText(
      find.byType(TextField).first,
      'Unconscious male in rubble, approx 30s',
    );

    // Scroll to and tap submit
    final submitBtn = find.text('REGISTER CASUALTY (<10s)');
    await tester.ensureVisible(submitBtn);
    await tester.tap(submitBtn);
    await tester.pumpAndSettle();

    expect(registered, isTrue);

    // Verify patient was created in mockDb
    final patients = await mockDb.getPatientsOnce();
    expect(patients.any((p) => p.isUnidentified), isTrue);
  });
}
