import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/triage_audit_timeline.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDb;

  final now = DateTime.now();

  setUp(() {
    Get.reset();
    final mockAuth = MockAuthService();
    Get.put<AuthService>(mockAuth);
    mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb);
  });

  tearDown(() {
    Get.reset();
  });

  testWidgets('TriageAuditTimeline displays empty state when no events exist',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TriageAuditTimeline(encounterId: 'enc_empty'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No re-triage history recorded'), findsOneWidget);
    expect(
      find.text(
          'The current triage category reflects the initial intake triage.'),
      findsOneWidget,
    );
  });

  testWidgets(
      'TriageAuditTimeline displays chronological history, escalation tag, and reasons',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final enc = ClinicalService(
      id: 'enc_with_events',
      patientId: 'pat_1',
      type: ServiceType.er,
      timestamp: now,
      triageLevel: ErTriageLevel.immediate,
    );

    await tester.runAsync(() async {
      await mockDb.addEncounter(enc);

      // Initial triage was Green
      // Then upgraded to Yellow
      await mockDb.retriageEncounter(
        encounterId: 'enc_with_events',
        newLevel: ErTriageLevel.urgent,
        reason: 'Complaining of increasing abdominal pain',
      );

      // Then decompensated to Red
      await mockDb.retriageEncounter(
        encounterId: 'enc_with_events',
        newLevel: ErTriageLevel.immediate,
        reason: 'Hypotensive decompensation BP 70/40',
      );
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TriageAuditTimeline(encounterId: 'enc_with_events'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Verify escalation pill
    expect(find.text('ESCALATED'), findsWidgets);

    // Verify reasons are displayed in the timeline
    expect(
      find.text('Hypotensive decompensation BP 70/40'),
      findsOneWidget,
    );
    expect(
      find.text('Complaining of increasing abdominal pain'),
      findsOneWidget,
    );

    // Verify staff author is rendered
    expect(find.textContaining('Logged by:'), findsWidgets);
  });

  testWidgets(
      'TriageAuditTimeline tags Yellow -> Blue as ESCALATED and Blue -> Yellow as STABILIZED',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final enc = ClinicalService(
      id: 'enc_expectant_test',
      patientId: 'pat_exp',
      type: ServiceType.er,
      timestamp: now,
      triageLevel: ErTriageLevel.urgent,
    );

    await tester.runAsync(() async {
      await mockDb.addEncounter(enc);

      // Yellow -> Blue (deterioration to expectant): ESCALATED
      await mockDb.retriageEncounter(
        encounterId: 'enc_expectant_test',
        newLevel: ErTriageLevel.expectant,
        reason: 'Massive blast trauma non-salvageable given current resources',
      );

      // Blue -> Yellow (resuscitation response / stabilized): STABILIZED
      await mockDb.retriageEncounter(
        encounterId: 'enc_expectant_test',
        newLevel: ErTriageLevel.urgent,
        reason: 'Response to fluid bolus and stabilization',
      );
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TriageAuditTimeline(encounterId: 'enc_expectant_test'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('STABILIZED'), findsOneWidget); // Blue -> Yellow
    expect(find.text('ESCALATED'), findsOneWidget); // Yellow -> Blue
  });

  testWidgets('showTriageAuditHistorySheet opens modal and shows header',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final enc = ClinicalService(
      id: 'enc_sheet_test',
      patientId: 'pat_sheet',
      casualtyTag: 'MCI-08',
      type: ServiceType.er,
      timestamp: now,
      triageLevel: ErTriageLevel.immediate,
    );
    await tester.runAsync(() async {
      await mockDb.addEncounter(enc);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showTriageAuditHistorySheet(
                context,
                encounterId: 'enc_sheet_test',
                encounter: enc,
                casualtyTag: 'MCI-08',
                patientName: 'Ali Hassan',
              ),
              child: const Text('Open Audit History'),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    // Tap button to open sheet
    await tester.tap(find.text('Open Audit History'));
    await tester.pump(const Duration(milliseconds: 100));

    // Verify sheet title and details
    expect(find.text('Triage Audit Trail'), findsOneWidget);
    expect(find.text('MCI-08 • Ali Hassan'), findsOneWidget);
    expect(find.text('RED'), findsOneWidget);

    // Close sheet
    expect(find.text('Close'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Triage Audit Trail'), findsNothing);
  });
}
