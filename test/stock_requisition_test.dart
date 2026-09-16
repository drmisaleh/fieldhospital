import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_stock.dart';
import 'package:icrc_fieldhospital/data/models/stock_requisition.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_requisitions_view.dart';

// A ward's stock lives at 'ward:<ward id>', which is what a requisition
// carries. The pharmacist reading the requisition needs the ward's name,
// so the portal resolves the code through the stock location registry
// (20260915100000) rather than printing it.

const _wardId = 'ward_1';
const _wardName = 'Ward Male Medical Ward';

void main() {
  setUp(Get.reset);

  Future<MockDatabaseService> pumpView(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put(PatientController(PatientRepository(db)));
    Get.put(PharmacyController(db: db));
    // The mock waits on a timer, and a widget test's clock only moves when
    // it is pumped, so the ask is raised alongside the first pumps rather
    // than awaited before them.
    final asked = db.createStockRequisition(
      location: wardLocation(_wardId),
      lines: const [StockRequisitionLineDraft(drugProductId: 'dp_2', quantity: 20, unit: 'tablet')],
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PharmacyRequisitionsView(canManage: true, loadWitnesses: () async => const []),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    await asked;
    await tester.pumpAndSettle();
    return db;
  }

  testWidgets('a requisition names the ward that asked, not its location code', (tester) async {
    await pumpView(tester);

    expect(find.text(_wardName), findsOneWidget);
    expect(find.text(wardLocation(_wardId)), findsNothing,
        reason: 'ward:ward_1 means nothing to the pharmacist reading it');
  });

  testWidgets('the delivery dialog names the ward it is going to', (tester) async {
    await pumpView(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Deliver'));
    await tester.pumpAndSettle();

    expect(find.text('Deliver to $_wardName'), findsOneWidget);
    expect(find.textContaining(wardLocation(_wardId)), findsNothing);
  });
}
