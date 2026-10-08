import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_stock.dart';
import 'package:icrc_fieldhospital/data/models/stock_requisition.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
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
        body: const PharmacyRequisitionsView(canManage: true),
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

    // Delivered once approved: one pharmacist alone delivered what nobody
    // had approved (20261220200005).
    expect(find.widgetWithText(FilledButton, 'Deliver'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Deliver'));
    await tester.pumpAndSettle();

    expect(find.text('Deliver to $_wardName'), findsOneWidget);
    expect(find.textContaining(wardLocation(_wardId)), findsNothing);
    expect(find.textContaining('in date in the pharmacy: 0'), findsOneWidget,
        reason: 'what the pharmacy holds is shown, and a line it holds none of starts skipped');
    AppToast.clearAll();
  });

  group('the requisition workflow (20261220200005)', () {
    final nextYear = DateTime.now().add(const Duration(days: 365));
    late MockDatabaseService db;
    late String id;
    late List<StockRequisitionLine> lines;

    setUp(() async {
      db = MockDatabaseService();
      await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-1', expiryDate: nextYear, quantity: 100);
      id = await db.createStockRequisition(
        location: wardLocation(_wardId),
        lines: const [
          StockRequisitionLineDraft(drugProductId: 'dp_2', quantity: 20),
          StockRequisitionLineDraft(drugProductId: 'dp_1', quantity: 5),
        ],
      );
      lines = (await db.getStockRequisitionsStream().first).firstWhere((r) => r.id == id).lines;
    });

    Future<StockRequisition> read() async => (await db.getStockRequisitionsStream().first).firstWhere((r) => r.id == id);

    test('the pharmacy does not ask itself', () async {
      await expectLater(
        db.createStockRequisition(location: pharmacyLocation, lines: const [StockRequisitionLineDraft(drugProductId: 'dp_2', quantity: 1)]),
        throwsStateError,
      );
    });

    test('a delivery waits for approval, and a line not coming is skipped with a reason', () async {
      final paracetamol = lines.firstWhere((l) => l.drugProductId == 'dp_2');
      final ceftriaxone = lines.firstWhere((l) => l.drugProductId == 'dp_1');
      final deliveries = [
        StockRequisitionDelivery(lineId: paracetamol.id, quantity: 20),
        StockRequisitionDelivery.skipped(lineId: ceftriaxone.id, reason: 'None in stock'),
      ];
      await expectLater(db.deliverStockRequisition(id: id, deliveries: deliveries), throwsStateError);
      await db.decideStockRequisition(id: id, approve: true);
      await db.deliverStockRequisition(id: id, deliveries: deliveries);

      final r = await read();
      expect(r.status, RequisitionStatus.delivered);
      expect(r.lines.firstWhere((l) => l.id == ceftriaxone.id).label, contains('not delivered: None in stock'));
      expect(r.awaitsReceipt, isTrue);

      await db.confirmRequisitionReceipt(id: id, note: 'All there');
      expect((await read()).awaitsReceipt, isFalse);
      await expectLater(db.confirmRequisitionReceipt(id: id), throwsStateError);
    });

    test('what is left is closed short; nothing delivered can be withdrawn', () async {
      await db.decideStockRequisition(id: id, approve: true);
      await db.deliverStockRequisition(
          id: id, deliveries: [StockRequisitionDelivery(lineId: lines.firstWhere((l) => l.drugProductId == 'dp_2').id, quantity: 5)]);
      await expectLater(db.cancelStockRequisition(id: id, reason: 'Not needed'), throwsStateError,
          reason: 'something has arrived');
      await db.closeStockRequisition(id: id, note: 'Supplier out of stock');
      final r = await read();
      expect(r.status, RequisitionStatus.closed);
      expect(r.lines.where((l) => l.isPending), isEmpty);

      final other = await db.createStockRequisition(
          location: wardLocation(_wardId), lines: const [StockRequisitionLineDraft(drugProductId: 'dp_2', quantity: 2)]);
      await db.cancelStockRequisition(id: other, reason: 'Asked twice');
      expect((await db.getStockRequisitionsStream().first).firstWhere((x) => x.id == other).status, RequisitionStatus.cancelled);
    });
  });
}
