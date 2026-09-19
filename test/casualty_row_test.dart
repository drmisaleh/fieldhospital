import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/casualty_board.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/casualty_row.dart';
import 'package:icrc_fieldhospital/ui/features/mci/controllers/mci_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    Get.reset();
    final mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb, permanent: true);
    Get.put<MciController>(MciController(db: mockDb), permanent: true);
  });

  tearDown(() {
    Get.reset();
  });

  testWidgets('CasualtyRowWidget renders 56dp height and isolated elapsed wait',
      (tester) async {
    final now = DateTime.now();
    Get.find<MciController>().boardNow.value = now;
    final patient = Patient(
      id: 'p1',
      name: 'Unidentified MCI-001',
      dateOfBirth: DateTime(1995, 1, 1),
      nationalId: '',
      gender: Gender.male,
      phoneNumbers: const [],
      createdAt: now,
      updatedAt: now,
      isUnidentified: true,
      unidentifiedLabel: 'Red helmet, blast wound',
    );

    final encounter = ClinicalService(
      id: 'enc1',
      patientId: 'p1',
      type: ServiceType.er,
      timestamp: now.subtract(const Duration(minutes: 45)),
      triageLevel: ErTriageLevel.immediate,
      casualtyTag: 'MCI-001',
      referralSource: 'Right Thigh: Tourniquet Applied',
    );

    final row = CasualtyRow(
      encounter: encounter,
      patient: patient,
      waiting: const Duration(minutes: 45),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CasualtyRowWidget(casualty: row),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify tag and patient display
    expect(find.text('MCI-001'), findsOneWidget);
    expect(find.textContaining('Unidentified MCI-001'), findsOneWidget);
    expect(find.textContaining('Tourniquet Applied'), findsOneWidget);
    expect(find.textContaining('45m wait'), findsOneWidget);

    // Verify 56dp container height
    final containerFinder = find.byType(Container).first;
    final containerSize = tester.getSize(containerFinder);
    expect(containerSize.height, 56.0);

    // Verify merge button is shown for unidentified patient
    expect(find.byTooltip('Reconcile / Merge Casualty Record'), findsOneWidget);
  });

  testWidgets('CasualtyRowWidget removes merge button if patient is already identified', (tester) async {
    final now = DateTime.now();
    final patient = Patient(
      id: 'p-identified',
      name: 'Khalid Rahman',
      dateOfBirth: DateTime(1985, 4, 12),
      nationalId: 'NAT-88123',
      gender: Gender.male,
      phoneNumbers: const ['+964750111222'],
      createdAt: now,
      updatedAt: now,
      isUnidentified: false, // ALREADY IDENTIFIED
    );

    final encounter = ClinicalService(
      id: 'enc2',
      patientId: patient.id,
      type: ServiceType.er,
      timestamp: now,
      triageLevel: ErTriageLevel.urgent,
      casualtyTag: 'MCI-002',
    );

    final row = CasualtyRow(
      encounter: encounter,
      patient: patient,
      waiting: const Duration(minutes: 10),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CasualtyRowWidget(casualty: row),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Merge button MUST be removed when already identified
    expect(find.byTooltip('Reconcile / Merge Casualty Record'), findsNothing);
  });

  testWidgets('CasualtyRowWidget removes merge button if encounter/patient is already merged', (tester) async {
    final now = DateTime.now();
    final patient = Patient(
      id: 'p-merged',
      name: 'Unidentified Female #2',
      dateOfBirth: DateTime(1998, 7, 20),
      nationalId: '',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: now,
      updatedAt: now,
      isUnidentified: false,
      isMerged: true, // ALREADY MERGED
      mergedIntoId: 'target-permanent-patient-uuid',
      mergedAt: now,
    );

    final encounter = ClinicalService(
      id: 'enc3',
      patientId: patient.id,
      type: ServiceType.er,
      timestamp: now,
      triageLevel: ErTriageLevel.nonUrgent,
      casualtyTag: 'MCI-003',
    );

    final row = CasualtyRow(
      encounter: encounter,
      patient: patient,
      waiting: const Duration(minutes: 15),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CasualtyRowWidget(casualty: row),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Merge button MUST be removed when already merged
    expect(find.byTooltip('Reconcile / Merge Casualty Record'), findsNothing);
  });
}
