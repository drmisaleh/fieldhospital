import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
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

    // Verify both Register buttons are present and visible
    final registerNextBtn = find.text('REGISTER & NEXT (<10s)');
    final registerOpenBtn = find.text('REGISTER & OPEN CHART');
    await tester.ensureVisible(registerNextBtn);
    expect(registerNextBtn, findsOneWidget);
    expect(registerOpenBtn, findsOneWidget);

    // Nothing is chosen for the responder: registering without an age group
    // and sex is refused, and nothing is created.
    await tester.tap(registerNextBtn);
    await tester.pumpAndSettle();
    expect(registered, isFalse);
    expect((await mockDb.getPatientsOnce()).any((p) => p.isUnidentified), isFalse);

    await pickAgeAndSex(tester);
    await tester.ensureVisible(registerNextBtn);
    await tester.tap(registerNextBtn);
    await tester.pumpAndSettle();

    expect(registered, isTrue);

    // Verify patient was created in mockDb
    final patients = await mockDb.getPatientsOnce();
    expect(patients.any((p) => p.isUnidentified), isTrue);

    // Form should be reset and show confirmation banner
    expect(find.textContaining('Form is cleared and ready for the next patient'), findsOneWidget);
  });

  testWidgets('MciIntakePanel Register & Open Chart triggers callback with openChart = true',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    MciIntakeResult? capturedResult;
    bool? capturedOpenChart;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MciIntakePanel(
            onRegistered: (result, {required bool openChart}) {
              capturedResult = result;
              capturedOpenChart = openChart;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await pickAgeAndSex(tester);
    final registerOpenBtn = find.text('REGISTER & OPEN CHART');
    await tester.ensureVisible(registerOpenBtn);
    await tester.tap(registerOpenBtn);
    await tester.pumpAndSettle();

    expect(capturedOpenChart, isTrue);
    expect(capturedResult, isNotNull);
    expect(capturedResult!.casualtyTag, isNotEmpty);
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
