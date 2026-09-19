import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/triage_event.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/widgets/edit_triage_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TriageEvent model', () {
    test('serializes and deserializes correctly', () {
      final now = DateTime.now();
      final event = TriageEvent(
        id: 'tev_1',
        encounterId: 'enc_1',
        patientId: 'pat_1',
        mciIncidentId: 'mci_1',
        level: ErTriageLevel.immediate,
        previousLevel: ErTriageLevel.urgent,
        reason: 'Vital signs decompensation',
        recordedAt: now,
        recordedById: 'usr_1',
        recordedBy: 'Dr. Sarah',
      );

      final json = event.toJson();
      expect(json['id'], 'tev_1');
      expect(json['level'], 'immediate');
      expect(json['previous_level'], 'urgent');
      expect(json['reason'], 'Vital signs decompensation');

      final reconstructed = TriageEvent.fromJson(json);
      expect(reconstructed.id, event.id);
      expect(reconstructed.level, ErTriageLevel.immediate);
      expect(reconstructed.previousLevel, ErTriageLevel.urgent);
      expect(reconstructed.reason, event.reason);
      expect(reconstructed.recordedBy, 'Dr. Sarah');
    });

    test('deserializes camelCase keys from Supabase _toModelMap', () {
      final specificTime = DateTime(2026, 9, 18, 14, 32, 10);
      final modelMap = {
        'id': 'tev_2',
        'encounterId': 'enc_2',
        'patientId': 'pat_2',
        'level': 'immediate',
        'previousLevel': 'urgent',
        'reason': 'Severe head trauma',
        'recordedAt': specificTime.toIso8601String(),
        'recordedById': 'usr_42',
        'recordedBy': 'Dr. Fatima Al-Hussaini',
      };

      final reconstructed = TriageEvent.fromJson(modelMap);
      expect(reconstructed.id, 'tev_2');
      expect(reconstructed.encounterId, 'enc_2');
      expect(reconstructed.patientId, 'pat_2');
      expect(reconstructed.level, ErTriageLevel.immediate);
      expect(reconstructed.previousLevel, ErTriageLevel.urgent);
      expect(reconstructed.recordedAt.year, 2026);
      expect(reconstructed.recordedAt.hour, 14);
      expect(reconstructed.recordedAt.minute, 32);
      expect(reconstructed.recordedBy, 'Dr. Fatima Al-Hussaini');
      expect(reconstructed.reason, 'Severe head trauma');
    });
  });

  group('ErTriageLevel hierarchy', () {
    test('enforces clinical triage order: Green -> Yellow -> Red -> Blue -> Black', () {
      expect(ErTriageLevel.nonUrgent.severityIndex, 0);
      expect(ErTriageLevel.urgent.severityIndex, 1);
      expect(ErTriageLevel.immediate.severityIndex, 2);
      expect(ErTriageLevel.expectant.severityIndex, 3);
      expect(ErTriageLevel.deceased.severityIndex, 4);

      // Yellow to Blue: ESCALATED (deterioration to expectant, not stabilized)
      expect(ErTriageLevel.expectant.severityIndex > ErTriageLevel.urgent.severityIndex, isTrue);

      // Blue to Yellow: STABILIZED (improvement from expectant, not escalated)
      expect(ErTriageLevel.urgent.severityIndex < ErTriageLevel.expectant.severityIndex, isTrue);

      // Red to Blue: ESCALATED
      expect(ErTriageLevel.expectant.severityIndex > ErTriageLevel.immediate.severityIndex, isTrue);

      // Blue to Red: STABILIZED
      expect(ErTriageLevel.immediate.severityIndex < ErTriageLevel.expectant.severityIndex, isTrue);

      // Red to Yellow: STABILIZED
      expect(ErTriageLevel.urgent.severityIndex < ErTriageLevel.immediate.severityIndex, isTrue);
    });
  });

  group('Retriage service & dialog', () {
    late MockDatabaseService mockDb;

    setUp(() {
      Get.reset();
      final mockAuth = MockAuthService();
      Get.put<AuthService>(mockAuth);
      final authRepo = AuthRepository(mockAuth);
      Get.put<AuthController>(AuthController(authRepo));

      mockDb = MockDatabaseService();
      Get.put<DatabaseService>(mockDb);
      final repo = PatientRepository(mockDb);
      Get.put<PatientRepository>(repo);
      Get.put<PatientController>(PatientController(repo));
    });

    tearDown(() {
      Get.reset();
    });

    testWidgets('retriageEncounter records event and updates encounter',
        (tester) async {
      final now = DateTime.now();
      final enc = ClinicalService(
        id: 'enc_test_1',
        patientId: 'pat_1',
        type: ServiceType.er,
        timestamp: now,
        triageLevel: ErTriageLevel.urgent,
      );

      await tester.runAsync(() async {
        await mockDb.addEncounter(enc);
        await mockDb.retriageEncounter(
          encounterId: 'enc_test_1',
          newLevel: ErTriageLevel.immediate,
          reason: 'Severe hemorrhagic shock',
        );
      });

      final stream = mockDb.getTriageEventsStream('enc_test_1');
      final events = await stream.first;

      expect(events.length, 1);
      expect(events.first.level, ErTriageLevel.immediate);
      expect(events.first.reason, 'Severe hemorrhagic shock');
    });

    testWidgets(
        'EditTriageDialogWidget displays levels, reason input and timeline',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final now = DateTime.now();
      final enc = ClinicalService(
        id: 'enc_widget_1',
        patientId: 'pat_1',
        type: ServiceType.er,
        timestamp: now,
        triageLevel: ErTriageLevel.nonUrgent,
      );

      // Pre-seed an earlier triage event
      await tester.runAsync(() async {
        await mockDb.retriageEncounter(
          encounterId: 'enc_widget_1',
          newLevel: ErTriageLevel.nonUrgent,
          reason: 'Initial intake green tag',
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EditTriageDialogWidget(encounter: enc),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Verify Header and options
      expect(find.text('Update ER Triage Priority'), findsOneWidget);
      expect(find.text('Red — Immediate'), findsOneWidget);
      expect(find.text('Triage Audit History'), findsOneWidget);
      expect(find.textContaining('Initial intake green tag'), findsOneWidget);

      // Enter a new reason and select Red
      final reasonField = find.byType(TextField);
      expect(reasonField, findsOneWidget);
      await tester.enterText(reasonField, 'Decompensation in triage tent');

      await tester.tap(find.text('Red — Immediate'));
      await tester.pump();

      // Save new triage status
      final saveBtn = find.text('Save Triage Status');
      expect(saveBtn, findsOneWidget);
      await tester.tap(saveBtn);
      await tester.pump(const Duration(milliseconds: 50));

      // Verify second event logged
      final events = await mockDb.getTriageEventsStream('enc_widget_1').first;
      expect(events.length, 2);
      expect(events.first.level, ErTriageLevel.immediate);
      expect(events.first.reason, 'Decompensation in triage tent');
    });
  });
}
