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
  });
}
