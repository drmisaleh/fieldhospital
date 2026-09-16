import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/administer_medication_dialog.dart';

// A controlled drug's every movement needs a witness (pharmacy_check_witness,
// 20260912300000), and a dose given on a ward comes off that ward's stock
// (20260915100000). Without a witness the dose is charted but the stock
// movement is refused, so the ward's controlled drug register is left
// holding an ampoule it no longer has. The dialog asks for the witness
// before that can happen.

MedicationOrder order({required String drugProductId, required String name}) {
  final at = DateTime(2026, 9, 16, 8);
  return MedicationOrder(
    id: 'mo_1',
    patientId: 'p1',
    encounterId: 'e1',
    planId: 'plan1',
    medicationId: name,
    medicationName: name,
    dose: '10',
    unit: 'mg',
    route: 'IV',
    schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 6),
    startAt: at,
    createdAt: at,
    updatedAt: at,
    drugProductId: drugProductId,
  );
}

void main() {
  setUp(Get.reset);

  /// Pumps the dialog and collects the witness each finalised dose carried.
  Future<List<String?>> pumpDialog(WidgetTester tester, MedicationOrder o) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put(PatientController(PatientRepository(db)));
    final documented = <String?>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AdministerMedicationDialog(
          order: o,
          onDocumented: ({
            required AdministrationStatus status,
            required String doseGiven,
            required String routeUsed,
            String? administeredBy,
            String? administeredById,
            String? witnessId,
            DateTime? actualTime,
            String? reasonNotGiven,
            String? notes,
            bool overrideHold = false,
            String? overrideReason,
          }) =>
              documented.add(witnessId),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return documented;
  }

  Future<void> finalise(WidgetTester tester) async {
    final button = find.text('Finalize Administration');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('a controlled drug is not given without a witness', (tester) async {
    final documented = await pumpDialog(tester, order(drugProductId: 'dp_4', name: 'Morphine 10 mg/mL'));

    expect(find.text('A controlled drug needs a witness.'), findsOneWidget);
    expect(find.text('None / Optional'), findsNothing,
        reason: 'a controlled drug cannot be witnessed by nobody');

    await finalise(tester);
    expect(documented, isEmpty, reason: 'the dose was not finalised');
    expect(find.text('Choose who witnessed this dose.'), findsOneWidget);
  });

  testWidgets('a controlled drug is given once someone has witnessed it', (tester) async {
    final documented = await pumpDialog(tester, order(drugProductId: 'dp_4', name: 'Morphine 10 mg/mL'));

    final field = find.byKey(const Key('administer-witness'));
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownMenuItem<String?>).last, warnIfMissed: false);
    await tester.pumpAndSettle();

    await finalise(tester);
    expect(documented, hasLength(1));
    expect(documented.single, isNotNull, reason: 'the witness reaches the stock movement');
  });

  testWidgets('a drug that is not controlled still needs no witness', (tester) async {
    final documented = await pumpDialog(tester, order(drugProductId: 'dp_2', name: 'Paracetamol 500 mg'));

    expect(find.text('A controlled drug needs a witness.'), findsNothing);
    expect(find.text('None / Optional'), findsOneWidget);

    await finalise(tester);
    expect(documented, hasLength(1));
    expect(documented.single, isNull);
  });
}
