import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/administer_medication_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/medication_action_dialogs.dart';

// The dose dialog and the stop / hold dialogs at the largest text size the
// app offers (200%) on a phone: nothing overflows. A RenderFlex overflow is
// reported to the test as an exception.

MedicationOrder order({
  String id = 'mo_1',
  String name = 'Morphine sulfate 10 mg/mL injection',
  MedicationOrderStatus status = MedicationOrderStatus.active,
}) {
  final at = DateTime(2026, 9, 16, 8);
  return MedicationOrder(
    id: id,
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
    drugProductId: 'dp_4',
    indication: 'Severe post-operative pain after laparotomy',
    instructions: 'Give slowly over five minutes; check respiratory rate first',
    priority: ActionPriority.urgent,
    status: status,
  );
}

void main() {
  setUp(Get.reset);

  Future<void> pumpAtLargeText(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put(PatientController(PatientRepository(db)));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, routes) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.0)),
        child: routes!,
      ),
      home: Scaffold(body: child),
    ));
    await tester.pumpAndSettle();
  }

  void noDocument({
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
  }) {}

  testWidgets('the dose dialog fits a phone at 200% text, given and not given', (tester) async {
    await pumpAtLargeText(tester, AdministerMedicationDialog(order: order(), onDocumented: noDocument));
    expect(tester.takeException(), isNull);
    expect(find.text('Finalize Administration'), findsOneWidget);

    final notGiven = find.text('Not Given');
    await tester.ensureVisible(notGiven);
    await tester.tap(notGiven);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Finalize Not Given'), findsOneWidget);
  });

  testWidgets('the dose dialog for a held order fits a phone at 200% text', (tester) async {
    await pumpAtLargeText(
      tester,
      AdministerMedicationDialog(
        order: order(status: MedicationOrderStatus.onHold),
        onDocumented: noDocument,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('MEDICATION ORDER IS ON HOLD'), findsOneWidget);
  });

  testWidgets('the hold and stop dialogs fit a phone at 200% text', (tester) async {
    final orders = [order(), order(id: 'mo_2', name: 'Ceftriaxone 1 g powder for injection')];

    await pumpAtLargeText(
      tester,
      HoldMedicationDialog(activeOrders: orders, initialSelectedOrderId: 'mo_1', onHoldConfirmed: (_, _, _, _, _) {}),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Confirm HOLD Order'), findsOneWidget);

    await pumpAtLargeText(
      tester,
      StopMedicationDialog(activeOrders: orders, initialSelectedOrderId: 'mo_1', onStopConfirmed: (_, _, _, _) {}),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Confirm STOP Order'), findsOneWidget);
  });
}
