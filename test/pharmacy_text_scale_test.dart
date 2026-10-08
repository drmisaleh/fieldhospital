// The pharmacy's tabs and dialogs at the largest text size the app offers
// (200%) on a phone: nothing overflows and nothing is cut. A RenderFlex
// overflow is reported to the test as an exception.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_stock.dart';
import 'package:icrc_fieldhospital/data/models/stock_requisition.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_prescriptions_view.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_reports_view.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_requisitions_view.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_stock_view.dart';

void main() {
  setUp(Get.reset);
  final nextYear = DateTime.now().add(const Duration(days: 365));

  MedicationOrder prescription(String patientId, String encounterId) {
    final at = DateTime.now().subtract(const Duration(hours: 1));
    return MedicationOrder(
      id: '',
      patientId: patientId,
      encounterId: encounterId,
      planId: 'plan1',
      medicationId: 'Paracetamol 500 mg tablet',
      medicationName: 'Paracetamol 500 mg tablet with a long formulation name',
      dose: '1000',
      unit: 'mg',
      route: 'PO',
      schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 6),
      course: const MedicationCourse(kind: CourseKind.duration, durationDays: 5),
      startAt: at,
      createdAt: at,
      updatedAt: at,
      drugProductId: 'dp_2',
      orderKind: MedicationOrderKind.prescription,
      supplySource: PrescriptionSupply.pharmacy,
    );
  }

  /// [view] at 200% on a 390-wide phone, over a pharmacy with stock, a
  /// requisition and a prescription.
  Future<void> pumpAtLargeText(WidgetTester tester, Widget view) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    await tester.runAsync(() async {
      final batch = await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-0001', expiryDate: nextYear, quantity: 100);
      await db.transferStock(stockItemId: batch, toLocation: wardLocation('ward_1'), quantity: 20);
      final id = await db.createStockRequisition(
        location: wardLocation('ward_1'),
        lines: const [StockRequisitionLineDraft(drugProductId: 'dp_2', quantity: 40)],
        priority: RequisitionPriority.urgent,
        note: 'Running low after the mass casualty',
      );
      await db.decideStockRequisition(id: id, approve: true);
      final patient = (await db.getPatientsOnce()).first;
      await db.createMedicationOrder(prescription(patient.id, 'e1'));
    });
    Get.put(PatientController(PatientRepository(db)));
    Get.put(PharmacyController(db: db));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, routes) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.0)),
        child: routes!,
      ),
      home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: view)),
    ));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('the Stock tab', (tester) async {
    await pumpAtLargeText(tester, const SingleChildScrollView(child: PharmacyStockView(canManage: true)));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('PCM-0001'), findsWidgets);
  });

  testWidgets('the Requisitions tab', (tester) async {
    await pumpAtLargeText(tester, const PharmacyRequisitionsView(canManage: true));
    expect(tester.takeException(), isNull);
    expect(find.text('Deliver'), findsOneWidget);
  });

  testWidgets('the Reports tab', (tester) async {
    await pumpAtLargeText(tester, const PharmacyReportsView());
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Prescriptions tab', (tester) async {
    await pumpAtLargeText(
      tester,
      SingleChildScrollView(child: PharmacyPrescriptionsView(canDispense: true, onSupply: (_, _) async {})),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the dispense dialog, for a controlled drug going home', (tester) async {
    final at = DateTime(2026, 9, 12);
    await pumpAtLargeText(
      tester,
      DispenseDialog(
        order: MedicationOrder(
          id: 'o1',
          patientId: 'p1',
          encounterId: 'e1',
          planId: 'plan1',
          medicationId: 'Morphine',
          medicationName: 'Morphine sulfate 10 mg/mL injection',
          dose: '10',
          unit: 'mg',
          route: 'IV',
          schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 4),
          startAt: at,
          createdAt: at,
          updatedAt: at,
          drugProductId: 'dp_4',
        ),
        takeHome: true,
        controlled: true,
        batches: [
          StockItem(id: 'b1', drugProductId: 'dp_4', batchNumber: 'MOR-0001', expiryDate: nextYear, quantityOnHand: 10, unit: 'ampoule'),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('dispense-counselled')), findsOneWidget);
  });

  testWidgets('a count that differs, before it is recorded', (tester) async {
    final products = await tester.runAsync(() => MockDatabaseService().getDrugProductsStream().first);
    await pumpAtLargeText(
      tester,
      AdjustStockDialog(
        item: StockItem(id: 'b1', drugProductId: 'dp_2', batchNumber: 'PCM-0001', expiryDate: nextYear, quantityOnHand: 100, unit: 'tablet'),
        product: products!.firstWhere((p) => p.id == 'dp_2'),
      ),
    );
    await tester.enterText(find.byKey(const Key('stock-quantity')), '90');
    await tester.ensureVisible(find.byKey(const Key('stock-check')));
    await tester.tap(find.byKey(const Key('stock-check')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('stock-reason-code-breakage')), findsOneWidget);
  });
}
