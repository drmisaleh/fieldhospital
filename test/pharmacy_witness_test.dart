// A pharmacy witness scans their badge and enters their PIN, as a ward
// witness does (20261220200000): nobody is picked from a list, and the check
// is for the order, product, batch or requisition it was made about, once.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_stock.dart';
import 'package:icrc_fieldhospital/data/models/staff_credentials.dart';
import 'package:icrc_fieldhospital/data/models/stock_requisition.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_portal_view.dart';

void main() {
  setUp(Get.reset);
  final nextYear = DateTime.now().add(const Duration(days: 365));
  const badge = QrBadgeCredential(badgeNo: 'B-0042', token: 'tokB0042abcdefghijklmnop');

  MockDatabaseService db() => MockDatabaseService()
    ..debugWitnessBadges['B-0042'] =
        (userId: 'u2', name: 'Pharmacist Two', pin: '4826', roleName: 'Pharmacist', mayGive: true);

  Future<String> attest(MockDatabaseService db, String subject) async =>
      (await db.attestWitness(orderId: subject, purpose: 'pharmacy', credential: badge, pin: '4826'))
          .attestation!
          .id;

  test('a controlled delivery to a ward is witnessed for that requisition', () async {
    final mock = db();
    await mock.receiveStock(
        drugProductId: 'dp_4', batchNumber: 'MOR-1', expiryDate: nextYear, quantity: 10,
        witnessAttestationId: await attest(mock, 'dp_4'));
    final id = await mock.createStockRequisition(
      location: wardLocation('ward_1'),
      lines: const [StockRequisitionLineDraft(drugProductId: 'dp_4', quantity: 2, unit: 'ampoule')],
    );
    await mock.decideStockRequisition(id: id, approve: true);
    final line = (await mock.getStockRequisitionsStream().first).firstWhere((r) => r.id == id).lines.single;
    final deliveries = [StockRequisitionDelivery(lineId: line.id, quantity: 2)];

    await expectLater(mock.deliverStockRequisition(id: id, deliveries: deliveries), throwsStateError);
    await expectLater(
      mock.deliverStockRequisition(id: id, deliveries: deliveries, witnessAttestationId: await attest(mock, 'dp_4')),
      throwsStateError,
      reason: 'a check about the product is not one about this delivery',
    );
    await mock.deliverStockRequisition(id: id, deliveries: deliveries, witnessAttestationId: await attest(mock, id));
    final onWard = (await mock.getStockItemsStream().first).where((i) => i.location == wardLocation('ward_1'));
    expect(onWard.single.quantityOnHand, 2);
  });

  testWidgets('a controlled dispense asks for a badge, not a name', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Get.put<DatabaseService>(db());
    final at = DateTime(2026, 9, 12, 8);
    final order = MedicationOrder(
      id: 'o1',
      patientId: 'p1',
      encounterId: 'e1',
      planId: 'plan1',
      medicationId: 'Morphine',
      medicationName: 'Morphine 10 mg/mL',
      dose: '5',
      unit: 'mg',
      route: 'IV',
      schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 4),
      startAt: at,
      createdAt: at,
      updatedAt: at,
      drugProductId: 'dp_4',
    );
    DispenseRequest? request;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => request = await showDialog<DispenseRequest>(
              context: context,
              builder: (_) => DispenseDialog(
                order: order,
                controlled: true,
                batches: [
                  StockItem(
                    id: 'mor-1',
                    drugProductId: 'dp_4',
                    batchNumber: 'MOR-1',
                    expiryDate: nextYear,
                    quantityOnHand: 10,
                    unit: 'ampoule',
                  ),
                ],
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('dispense-quantity')), '2');
    await tester.tap(find.byKey(const Key('dispense-submit')));
    await tester.pumpAndSettle();
    expect(find.text('A controlled drug needs a witness: ask them to scan their badge.'), findsOneWidget);
    expect(request, isNull);

    final scan = find.byKey(const Key('scan-input-Witness badge'));
    await tester.ensureVisible(scan);
    await tester.enterText(scan, badge.encode());
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('witness-pin')), '4826');
    await tester.ensureVisible(find.byKey(const Key('witness-confirm')));
    await tester.tap(find.byKey(const Key('witness-confirm')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Checked by Pharmacist Two'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('dispense-submit')));
    await tester.tap(find.byKey(const Key('dispense-submit')));
    await tester.pumpAndSettle();
    expect(request?.witnessAttestationId, isNotNull);
    expect(request?.stockItemId, 'mor-1', reason: 'a controlled drug comes off a pharmacy batch');
  });
}
