import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/data/models/clinical_action_models.dart';
import 'package:fieldhospital/data/models/drug_product.dart';
import 'package:fieldhospital/data/models/staff_credentials.dart';
import 'package:fieldhospital/data/repositories/patient_repository.dart';
import 'package:fieldhospital/data/services/database_service.dart';
import 'package:fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:fieldhospital/ui/features/patient/widgets/administer_medication_dialog.dart';

// A controlled drug's every movement needs a witness (pharmacy_check_witness,
// 20260912300000), and the database refuses to chart one without
// (record_medication_administration, 20261217200000). The witness proves who
// they are with their badge and PIN on this device - nobody is switched - and
// the dose carries the check, which the database takes the witness from.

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

  /// Pumps the dialog and collects the witness check each finalised dose
  /// carried.
  Future<List<String?>> pumpDialog(WidgetTester tester, MedicationOrder o) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = MockDatabaseService();
    db.debugWitnessBadges['B-0042'] =
        (userId: 'n2', name: 'Nurse Two', pin: '4826', roleName: 'Nurse', mayGive: true);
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
            String? witnessAttestationId,
            String? injectionSite,
            String? prnReason,
            String? preDoseAssessment,
            String? holdParameterReason,
            String? earlyReason,
            DateTime? actualTime,
            String? reasonNotGiven,
            String? notes,
            bool overrideHold = false,
            String? overrideReason,
          }) =>
              documented.add(witnessAttestationId),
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

  Future<void> answerOpioidCheck(WidgetTester tester, {required int pain, required String sedation}) async {
    for (final key in ['administer-opioid-pain-$pain', 'administer-opioid-sedation-$sedation']) {
      final chip = find.byKey(ValueKey(key));
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('a controlled drug is not given without a witness', (tester) async {
    final documented = await pumpDialog(tester, order(drugProductId: 'dp_4', name: 'Morphine 10 mg/mL'));

    expect(find.text('Witness (controlled drug) *'), findsOneWidget);

    await finalise(tester);
    expect(documented, isEmpty, reason: 'the dose was not finalised');
    expect(find.byKey(const Key('administer-witness-missing')), findsOneWidget);
  });

  testWidgets('a controlled drug is given once the witness has checked with badge and PIN', (tester) async {
    final documented = await pumpDialog(tester, order(drugProductId: 'dp_4', name: 'Morphine 10 mg/mL'));

    final badge = find.byKey(const Key('scan-input-Witness badge'));
    await tester.ensureVisible(badge);
    await tester.enterText(badge, const QrBadgeCredential(badgeNo: 'B-0042', token: 'tokB0042abcdefghijklmnop').encode());
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    // A wrong PIN is not a witness.
    await tester.enterText(find.byKey(const Key('witness-pin')), '0000');
    await tester.tap(find.byKey(const Key('witness-confirm')));
    await tester.pumpAndSettle();
    await finalise(tester);
    expect(documented, isEmpty);

    await tester.enterText(find.byKey(const Key('witness-pin')), '4826');
    await tester.ensureVisible(find.byKey(const Key('witness-confirm')));
    await tester.tap(find.byKey(const Key('witness-confirm')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Checked by Nurse Two'), findsOneWidget);

    // An opioid: pain and sedation before it.
    await answerOpioidCheck(tester, pain: 7, sedation: '1');
    await finalise(tester);
    expect(documented, hasLength(1));
    expect(documented.single, isNotNull, reason: 'the check goes with the dose');
  });

  // ER walkthrough, 2026-10-10: morphine was given with neither pain nor
  // sedation asked.
  testWidgets('an opioid is not given without pain and sedation, nor at sedation 3', (tester) async {
    final documented = await pumpDialog(tester, order(drugProductId: 'dp_4', name: 'Morphine 10 mg/mL'));
    final badge = find.byKey(const Key('scan-input-Witness badge'));
    await tester.ensureVisible(badge);
    await tester.enterText(badge, const QrBadgeCredential(badgeNo: 'B-0042', token: 'tokB0042abcdefghijklmnop').encode());
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('witness-pin')), '4826');
    await tester.ensureVisible(find.byKey(const Key('witness-confirm')));
    await tester.tap(find.byKey(const Key('witness-confirm')));
    await tester.pumpAndSettle();

    await finalise(tester);
    expect(documented, isEmpty);
    expect(find.byKey(const Key('administer-opioid-missing')), findsOneWidget);

    await answerOpioidCheck(tester, pain: 6, sedation: '3');
    expect(find.byKey(const Key('administer-opioid-too-sedated')), findsOneWidget);
    await finalise(tester);
    expect(documented, isEmpty);
  });

  testWidgets('a drug that is not controlled still needs no witness', (tester) async {
    final documented = await pumpDialog(tester, order(drugProductId: 'dp_2', name: 'Paracetamol 500 mg'));

    expect(find.text('Witness (optional)'), findsOneWidget);

    await finalise(tester);
    expect(documented, hasLength(1));
    expect(documented.single, isNull);
  });

  testWidgets('a high-alert drug needs the double check too', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    late String insulinId;
    await tester.runAsync(() async {
      insulinId = await db.addDrugProduct(DrugProduct(
        id: '',
        genericName: 'Insulin (regular)',
        form: DrugForm.injection,
        strength: '100 units/mL',
        doseUnit: 'units',
        routes: const ['SC', 'IV'],
        dispensingUnit: 'vial',
        isHighAlert: true,
        storage: DrugStorage.fridge,
        sortOrder: 600,
        createdAt: DateTime(2026, 1, 1),
      ));
    });
    final patients = Get.put(PatientController(PatientRepository(db)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    expect(patients.drugProducts.any((p) => p.id == insulinId), isTrue);
    final documented = <String?>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AdministerMedicationDialog(
          order: order(drugProductId: insulinId, name: 'Insulin'),
          onDocumented: ({
            required AdministrationStatus status,
            required String doseGiven,
            required String routeUsed,
            String? administeredBy,
            String? administeredById,
            String? witnessId,
            String? witnessAttestationId,
            String? injectionSite,
            String? prnReason,
            String? preDoseAssessment,
            String? holdParameterReason,
            String? earlyReason,
            DateTime? actualTime,
            String? reasonNotGiven,
            String? notes,
            bool overrideHold = false,
            String? overrideReason,
          }) =>
              documented.add(witnessAttestationId),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Witness (high-alert drug) *'), findsOneWidget);
    await finalise(tester);
    expect(documented, isEmpty);
    expect(find.byKey(const Key('administer-witness-missing')), findsOneWidget);
  });
}
