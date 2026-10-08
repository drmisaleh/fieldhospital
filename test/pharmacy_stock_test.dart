import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_stock.dart';
import 'package:icrc_fieldhospital/data/models/staff_credentials.dart';
import 'package:icrc_fieldhospital/data/models/stock_requisition.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_stock_view.dart';

final today = DateTime(2026, 9, 12);
final nextYear = DateTime(DateTime.now().year + 3, 1, 31);

StockItem batch(
  String id, {
  String product = 'dp_2',
  String location = pharmacyLocation,
  required DateTime expiry,
  double qty = 10,
}) =>
    StockItem(id: id, drugProductId: product, location: location, batchNumber: 'B-$id', expiryDate: expiry,
        quantityOnHand: qty, unit: 'tablet');

const paracetamol = DrugProduct(
  id: 'dp_2', genericName: 'Paracetamol', form: DrugForm.tablet, strength: '500 mg', doseUnit: 'mg',
  routes: ['PO'], dispensingUnit: 'tablet', reorderLevel: 50,
);
const retired = DrugProduct(
  id: 'dp_old', genericName: 'Dipyrone', form: DrugForm.tablet, strength: '500 mg', doseUnit: 'mg',
  routes: ['PO'], dispensingUnit: 'tablet', isActive: false,
);

MedicationOrder order({String patientId = 'p1', String encounterId = 'e1', String? drugProductId = 'dp_2'}) {
  final at = DateTime(2026, 9, 12, 8);
  return MedicationOrder(
    id: '',
    patientId: patientId,
    encounterId: encounterId,
    planId: 'plan1',
    medicationId: 'Paracetamol 500 mg tablet',
    medicationName: 'Paracetamol 500 mg tablet',
    dose: '1000',
    unit: 'mg',
    route: 'PO',
    schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 6),
    startAt: at,
    createdAt: at,
    updatedAt: at,
    drugProductId: drugProductId,
  );
}


/// An order the pharmacist has checked: a supply waits for the check
/// (20261220200003).
Future<String> checkedOrder(MockDatabaseService db, MedicationOrder o) async {
  final id = await db.createMedicationOrder(o);
  if (o.status == MedicationOrderStatus.active) {
    await db.verifyMedicationOrder(orderId: id, status: VerificationStatus.verified, performedById: 'pharmacist');
  }
  return id;
}

void main() {
  setUp(Get.reset);

  group('StockItem and ProductStock', () {
    test('a batch round-trips through its map, with a date-only expiry', () {
      final b = batch('1', expiry: DateTime(2027, 3, 31), qty: 100);
      expect(b.toMap()['expiryDate'], '2027-03-31');
      final back = StockItem.fromMap(b.toMap(), docId: '1');
      expect(back.expiryDate, DateTime(2027, 3, 31));
      expect(back.quantityLabel, '100 tablet');
      expect(StockMovementKind.fromString('return'), StockMovementKind.returned);
      expect(StockMovementKind.returned.dbValue, 'return');
    });

    test('expiry is judged by the day', () {
      final b = batch('1', expiry: today);
      expect(b.isExpiredOn(today), isFalse);
      expect(b.isExpiredOn(today.add(const Duration(days: 1))), isTrue);
      expect(batch('2', expiry: today.add(const Duration(days: 60))).expiresWithin(today, ProductStock.expiryWarning),
          isTrue);
      expect(batch('3', expiry: today.add(const Duration(days: 200))).expiresWithin(today, ProductStock.expiryWarning),
          isFalse);
    });

    test('usable stock is the pharmacy\'s, in date; the rest is shown but not counted', () {
      final stock = ProductStock.build(
        products: const [paracetamol, retired],
        today: today,
        items: [
          batch('late', expiry: DateTime(2028, 1, 1), qty: 30),
          batch('soon', expiry: today.add(const Duration(days: 30)), qty: 10),
          batch('expired', expiry: today.subtract(const Duration(days: 1)), qty: 5),
          batch('ward', location: 'Ward 3', expiry: DateTime(2028, 1, 1), qty: 20),
          batch('empty', expiry: DateTime(2028, 1, 1), qty: 0),
        ],
      );
      expect(stock.map((s) => s.product.id), ['dp_2']); // archived and empty: not shown
      final s = stock.single;
      expect(s.usable, 40);
      expect(s.expiredQuantity, 5);
      expect(s.nextToExpire!.id, 'soon');
      expect(s.expiringSoon, isTrue);
      expect(s.belowReorder, isTrue); // 40 <= 50
      expect(s.batches.map((b) => b.id), ['expired', 'soon', 'late', 'ward']);
    });

    test('a dispense takes from pharmacy batches in date, the first to expire first', () {
      final items = [
        batch('late', expiry: DateTime(2028, 1, 1)),
        batch('soon', expiry: today.add(const Duration(days: 30))),
        batch('expired', expiry: today.subtract(const Duration(days: 1))),
        batch('ward', location: 'Ward 3', expiry: DateTime(2027, 1, 1)),
        batch('other', product: 'dp_1', expiry: DateTime(2027, 1, 1)),
        batch('empty', expiry: DateTime(2027, 1, 1), qty: 0),
      ];
      expect(ProductStock.dispensable(items, 'dp_2', today).map((b) => b.id), ['soon', 'late']);
      expect(ProductStock.dispensable(items, null, today), isEmpty);
    });
  });

  group('Dispensing keeps to the ledger (20261220200004)', () {
    late MockDatabaseService db;
    late String batch;
    late String orderId;
    setUp(() async {
      db = MockDatabaseService();
      batch = await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-1', expiryDate: nextYear, quantity: 100);
      orderId = await checkedOrder(db, order());
    });

    test('a product the pharmacy holds is issued from a batch, not a typed batch number', () async {
      await expectLater(
        db.dispenseMedication(orderId: orderId, kind: DispenseKind.initial, quantity: 10, unit: 'tablet', batchNumber: 'TYPED'),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('choose the batch'))),
      );
      await db.dispenseMedication(orderId: orderId, kind: DispenseKind.initial, quantity: 10, unit: 'tablet', stockItemId: batch);
    });

    test('a free-text order takes no batch, and a ward shelf is not the pharmacy', () async {
      final freeText = await checkedOrder(db, order(drugProductId: null));
      await expectLater(
        db.dispenseMedication(orderId: freeText, kind: DispenseKind.initial, quantity: 1, unit: 'tablet', stockItemId: batch),
        throwsStateError,
      );
      final onWard = await db.transferStock(stockItemId: batch, toLocation: wardLocation('ward_1'), quantity: 5);
      await expectLater(
        db.dispenseMedication(orderId: orderId, kind: DispenseKind.initial, quantity: 1, unit: 'tablet', stockItemId: onWard),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('not in the pharmacy'))),
      );
    });

    test('a return goes back into the batch it came from, or onto no shelf with a reason', () async {
      final other = await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-2', expiryDate: nextYear, quantity: 50);
      await db.dispenseMedication(orderId: orderId, kind: DispenseKind.initial, quantity: 10, unit: 'tablet', stockItemId: batch);
      await expectLater(
        db.dispenseMedication(orderId: orderId, kind: DispenseKind.returned, quantity: 2, unit: 'tablet'),
        throwsStateError,
        reason: 'it came from a batch, so it says which',
      );
      await expectLater(
        db.dispenseMedication(orderId: orderId, kind: DispenseKind.returned, quantity: 2, unit: 'tablet', stockItemId: other),
        throwsStateError,
      );
      await db.dispenseMedication(orderId: orderId, kind: DispenseKind.returned, quantity: 2, unit: 'tablet', stockItemId: batch);
      await expectLater(
        db.dispenseMedication(orderId: orderId, kind: DispenseKind.returned, quantity: 2, unit: 'tablet', reusable: false),
        throwsStateError,
        reason: 'not fit to use again needs a reason',
      );
      await db.dispenseMedication(
          orderId: orderId, kind: DispenseKind.returned, quantity: 2, unit: 'tablet', reusable: false, unfitReason: 'Opened');
      final items = await db.getStockItemsStream().first;
      expect(items.firstWhere((i) => i.id == batch).quantityOnHand, 92, reason: '100 - 10 + 2; the unfit two are on no shelf');
    });
  });

  group("A controlled drug's count is checked by two (20261220200006)", () {
    test('a count that differs waits for someone else, then becomes the balance', () async {
      final db = MockDatabaseService();
      db.debugWitnessBadges['B-0042'] =
          (userId: 'u2', name: 'Pharmacist Two', pin: '4826', roleName: 'Pharmacist', mayGive: true);
      Future<String> attest(String subject) async => (await db.attestWitness(
            orderId: subject,
            purpose: 'pharmacy',
            credential: const QrBadgeCredential(badgeNo: 'B-0042', token: 'tokB0042abcdefghijklmnop'),
            pin: '4826',
          ))
              .attestation!
              .id;
      final id = await db.receiveStock(
          drugProductId: 'dp_4', batchNumber: 'MOR-1', expiryDate: nextYear, quantity: 10,
          witnessAttestationId: await attest('dp_4'));
      await db.adjustStock(
        stockItemId: id,
        kind: StockMovementKind.adjustment,
        quantity: 8,
        reason: 'Two ampoules missing from the box',
        reasonCode: CountReason.suspectedLoss,
        witnessAttestationId: await attest(id),
        performedById: 'u1',
      );
      var items = await db.getStockItemsStream().first;
      expect(items.firstWhere((i) => i.id == id).quantityOnHand, 10, reason: 'not overwritten by whoever counted');
      final waiting = (await db.getStockDiscrepanciesStream().first).single;
      expect(waiting.difference, -2);

      await expectLater(db.resolveStockDiscrepancy(waiting.id, approve: false), throwsStateError,
          reason: 'not approving says why');
      await db.resolveStockDiscrepancy(waiting.id, approve: true);
      items = await db.getStockItemsStream().first;
      expect(items.firstWhere((i) => i.id == id).quantityOnHand, 8);
      expect((await db.getStockDiscrepanciesStream().first).single.isPending, isFalse);
    });

    test('a drug stops being controlled only through its own witnessed step', () async {
      final db = MockDatabaseService();
      final morphine = (await db.getDrugProductsStream().first).firstWhere((p) => p.id == 'dp_4');
      await expectLater(db.updateDrugProduct(morphine.copyWith(isControlled: false)), throwsStateError);
      db.debugWitnessBadges['B-0042'] =
          (userId: 'u2', name: 'Pharmacist Two', pin: '4826', roleName: 'Pharmacist', mayGive: true);
      final check = (await db.attestWitness(
        orderId: 'dp_4',
        purpose: 'pharmacy',
        credential: const QrBadgeCredential(badgeNo: 'B-0042', token: 'tokB0042abcdefghijklmnop'),
        pin: '4826',
      ))
          .attestation!
          .id;
      await db.releaseControlledProduct('dp_4', reason: 'Reclassified', witnessAttestationId: check);
      expect((await db.getDrugProductsStream().first).firstWhere((p) => p.id == 'dp_4').isControlled, isFalse);
    });
  });

  group('The mock refuses as the database does', () {
    test('stock is changed only by whoever may manage it', () async {
      final auth = MockAuthService();
      Get.put<AuthService>(auth);
      addTearDown(Get.reset);
      await auth.login('nurse@icrc-hospital.org', 'pw');
      final db = MockDatabaseService();
      await expectLater(
        db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-1', expiryDate: nextYear, quantity: 10),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('permission'))),
      );
      await auth.login('admin@icrc-hospital.org', 'pw');
      await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-1', expiryDate: nextYear, quantity: 10);
    });

    test("a witness check is used only by whoever asked for it", () async {
      final auth = MockAuthService();
      Get.put<AuthService>(auth);
      addTearDown(Get.reset);
      final db = MockDatabaseService();
      db.debugWitnessBadges['B-0042'] =
          (userId: 'u9', name: 'Pharmacist Nine', pin: '4826', roleName: 'Pharmacist', mayGive: true);
      // The doctor asked; the admin, who may change the formulary, tries to
      // use it.
      await auth.login('doctor@icrc-hospital.org', 'pw');
      final check = (await db.attestWitness(
        orderId: 'dp_4',
        purpose: 'pharmacy',
        credential: const QrBadgeCredential(badgeNo: 'B-0042', token: 'tokB0042abcdefghijklmnop'),
        pin: '4826',
      ))
          .attestation!
          .id;
      await auth.login('admin@icrc-hospital.org', 'pw');
      await expectLater(
        db.releaseControlledProduct('dp_4', reason: 'Reclassified', witnessAttestationId: check),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'That witness check is not for this.')),
      );
    });
  });

  group('MockDatabaseService stock', () {
    test('a receipt creates the batch, and a second adds to it with its running balance', () async {
      final db = MockDatabaseService();
      final id = await db.receiveStock(
          drugProductId: 'dp_2', batchNumber: 'PCM-001', expiryDate: nextYear, quantity: 100, reason: 'MSF delivery');
      final again = await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-001', expiryDate: nextYear, quantity: 50);
      expect(again, id);
      final items = await db.getStockItemsStream().first;
      expect(items.single.quantityOnHand, 150);
      expect(items.single.unit, 'tablet');
      final ledger = await db.getStockMovementsStream([id]).first;
      expect(ledger.map((m) => m.balanceAfter), [100, 150]);
      expect(ledger.first.kind, StockMovementKind.receipt);
      expect(ledger.first.reason, 'MSF delivery');
    });

    test('a receipt refuses an expired batch, a changed expiry, and nothing', () async {
      final db = MockDatabaseService();
      await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-001', expiryDate: nextYear, quantity: 10);
      await expectLater(
        db.receiveStock(
            drugProductId: 'dp_2',
            batchNumber: 'PCM-002',
            expiryDate: DateTime.now().subtract(const Duration(days: 1)),
            quantity: 10),
        throwsStateError,
      );
      await expectLater(
        db.receiveStock(
            drugProductId: 'dp_2', batchNumber: 'PCM-001', expiryDate: DateTime(nextYear.year + 1), quantity: 10),
        throwsStateError,
      );
      await expectLater(
        db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-003', expiryDate: nextYear, quantity: 0),
        throwsStateError,
      );
    });

    test('a count adjusts by the difference; a write-off cannot take more than there is', () async {
      final db = MockDatabaseService();
      final id = await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-001', expiryDate: nextYear, quantity: 100);
      await expectLater(
        db.adjustStock(stockItemId: id, kind: StockMovementKind.adjustment, quantity: 96, reason: 'Monthly count'),
        throwsStateError,
        reason: 'a count that differs says what the difference is',
      );
      await db.adjustStock(
          stockItemId: id,
          kind: StockMovementKind.adjustment,
          quantity: 96,
          reason: 'Monthly count',
          reasonCode: CountReason.breakage);
      await expectLater(
        db.adjustStock(
            stockItemId: id, kind: StockMovementKind.adjustment, quantity: 96, reason: 'Again', reasonCode: CountReason.other),
        throwsStateError,
      );
      await expectLater(
        db.adjustStock(stockItemId: id, kind: StockMovementKind.damaged, quantity: 200, reason: 'Flood'),
        throwsStateError,
      );
      await db.adjustStock(stockItemId: id, kind: StockMovementKind.damaged, quantity: 6, reason: 'Crushed');
      final ledger = await db.getStockMovementsStream([id]).first;
      expect(ledger.map((m) => m.quantity), [100, -4, -6]);
      expect(ledger.last.balanceAfter, 90);
    });

    test('a transfer moves stock to another location, both sides sharing a reference', () async {
      final db = MockDatabaseService();
      final id = await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-001', expiryDate: nextYear, quantity: 100);
      final shelf = wardLocation('ward_1');
      final wardId = await db.transferStock(stockItemId: id, toLocation: shelf, quantity: 30);
      final items = await db.getStockItemsStream().first;
      expect(items.firstWhere((i) => i.id == id).quantityOnHand, 70);
      final ward = items.firstWhere((i) => i.id == wardId);
      expect(ward.location, shelf);
      expect(ward.quantityOnHand, 30);
      expect(ward.batchNumber, 'PCM-001');
      final ledger = await db.getStockMovementsStream([id, wardId]).first;
      final out = ledger.firstWhere((m) => m.kind == StockMovementKind.transferOut);
      final into = ledger.firstWhere((m) => m.kind == StockMovementKind.transferIn);
      expect(out.referenceId, into.referenceId);
      await expectLater(db.transferStock(stockItemId: id, toLocation: 'Pharmacy', quantity: 1), throwsStateError);
    });

    test('stock can only go somewhere the registry knows', () async {
      final db = MockDatabaseService();
      final id = await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-001', expiryDate: nextYear, quantity: 100);
      // A ward's shelf is 'ward:<ward id>'. Typing the ward's name used to
      // make a batch nothing could find again (20260916100000).
      await expectLater(db.transferStock(stockItemId: id, toLocation: 'Ward 3', quantity: 30), throwsStateError);
      await expectLater(
        db.receiveStock(
            drugProductId: 'dp_2', batchNumber: 'PCM-009', expiryDate: nextYear, quantity: 10, location: 'Theatre'),
        throwsStateError,
      );
    });

    test('stock is received in the unit it is dispensed in (20261220200008)', () async {
      final db = MockDatabaseService();
      await expectLater(
        db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-9', expiryDate: nextYear, quantity: 2, unit: 'box'),
        throwsStateError,
      );
      await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-9', expiryDate: nextYear, quantity: 20, unit: 'Tablet');
    });

    test('a location is matched whatever case it is given in', () async {
      final db = MockDatabaseService();
      final id = await db.receiveStock(
          drugProductId: 'dp_2', batchNumber: 'PCM-001', expiryDate: nextYear, quantity: 100, location: 'PHARMACY');
      final items = await db.getStockItemsStream().first;
      expect(items.firstWhere((i) => i.id == id).location, pharmacyLocation);
    });

    test('a controlled drug needs a badge-and-PIN witness, used once, for this', () async {
      final db = MockDatabaseService();
      db.debugWitnessBadges['B-0042'] =
          (userId: 'u2', name: 'Pharmacist Two', pin: '4826', roleName: 'Pharmacist', mayGive: true);
      Future<String> attest(String subject) async => (await db.attestWitness(
            orderId: subject,
            purpose: 'pharmacy',
            credential: const QrBadgeCredential(badgeNo: 'B-0042', token: 'tokB0042abcdefghijklmnop'),
            pin: '4826',
          ))
              .attestation!
              .id;
      Future<String> receive(String? attestation) => db.receiveStock(
          drugProductId: 'dp_4', batchNumber: 'MOR-1', expiryDate: nextYear, quantity: 10,
          witnessAttestationId: attestation);

      await expectLater(receive(null), throwsStateError);
      await expectLater(receive(await attest('dp_2')), throwsStateError, reason: 'a check about another product');
      final check = await attest('dp_4');
      final id = await receive(check);
      final ledger = await db.getStockMovementsStream([id]).first;
      expect(ledger.single.witnessId, 'u2');
      await expectLater(receive(check), throwsStateError, reason: 'a check is used once');
    });

    test('a dispense comes off its batch, and a return goes back into it', () async {
      final db = MockDatabaseService();
      final stockId =
          await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-001', expiryDate: nextYear, quantity: 100);
      final orderId = await checkedOrder(db, order());
      final eventId = await db.dispenseMedication(
          orderId: orderId, kind: DispenseKind.initial, quantity: 20, unit: 'ignored', stockItemId: stockId);

      var items = await db.getStockItemsStream().first;
      expect(items.single.quantityOnHand, 80);
      final events = await db.getDispenseEventsSinceStream(DateTime(2000)).first;
      expect(events.single.batchNumber, 'PCM-001');
      expect(events.single.unit, 'tablet');
      final ledger = await db.getStockMovementsStream([stockId]).first;
      expect(ledger.last.kind, StockMovementKind.dispense);
      expect(ledger.last.referenceId, eventId);

      await db.dispenseMedication(
          orderId: orderId, kind: DispenseKind.returned, quantity: 5, unit: 'tablet', stockItemId: stockId);
      items = await db.getStockItemsStream().first;
      expect(items.single.quantityOnHand, 85);

      await expectLater(
        db.dispenseMedication(
            orderId: orderId, kind: DispenseKind.refill, quantity: 500, unit: 'tablet', stockItemId: stockId),
        throwsStateError,
      );
    });

    test('a batch of another product is refused', () async {
      final db = MockDatabaseService();
      final stockId =
          await db.receiveStock(drugProductId: 'dp_5', batchNumber: 'TXA-1', expiryDate: nextYear, quantity: 10);
      final orderId = await checkedOrder(db, order());
      await expectLater(
        db.dispenseMedication(orderId: orderId, kind: DispenseKind.initial, quantity: 1, unit: 'x', stockItemId: stockId),
        throwsStateError,
      );
    });

    test('the reorder level is set apart from the formulary', () async {
      final db = MockDatabaseService();
      await db.setReorderLevel('dp_2', 200);
      expect((await db.getDrugProductsStream().first).firstWhere((p) => p.id == 'dp_2').reorderLevel, 200);
      await db.setReorderLevel('dp_2', null);
      expect((await db.getDrugProductsStream().first).firstWhere((p) => p.id == 'dp_2').reorderLevel, isNull);
      await expectLater(db.setReorderLevel('dp_2', 0), throwsStateError);
    });
  });

  group('StockLocation', () {
    const registry = [
      StockLocation(code: pharmacyLocation, name: 'Pharmacy', kind: 'pharmacy'),
      StockLocation(code: 'ward:ward_1', name: 'Ward Male Medical Ward'),
      StockLocation(code: 'Theatre', name: 'Theatre', isActive: false),
    ];

    test('a location code is read back as the name it was registered under', () {
      expect(StockLocation.nameOf(registry, 'ward:ward_1'), 'Ward Male Medical Ward');
      expect(StockLocation.nameOf(registry, 'WARD:WARD_1'), 'Ward Male Medical Ward');
      expect(StockLocation.nameOf(registry, ' pharmacy '), 'Pharmacy');
      // Stock left somewhere retired still has to say where it is.
      expect(StockLocation.nameOf(registry, 'Theatre'), 'Theatre');
      // And somewhere the registry never knew, the code is all there is.
      expect(StockLocation.nameOf(registry, 'ward:gone'), 'ward:gone');
      expect(StockLocation.nameOf(const [], 'pharmacy'), 'pharmacy');
    });
  });

  group('PharmacyStockView', () {
    Future<MockDatabaseService> pumpView(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = MockDatabaseService();
      db.debugWitnessBadges['B-0042'] =
          (userId: 'nurse9', name: 'Nurse Amal', pin: '4826', roleName: 'Nurse', mayGive: true);
      Get.put<DatabaseService>(db);
      Get.put(PatientController(PatientRepository(db)));
      Get.put(PharmacyController(db: db));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: PharmacyStockView(canManage: true),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return db;
    }

    Finder byKeyPrefix(String prefix) => find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith(prefix));

    testWidgets('receives a batch, then records a count', (tester) async {
      await pumpView(tester);
      await tester.tap(find.byKey(const ValueKey('stock-receive-dp_2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('stock-batch')), 'PCM-001');
      await tester.enterText(find.byKey(const Key('stock-expiry')), 'next year');
      await tester.enterText(find.byKey(const Key('stock-quantity')), '100');
      await tester.tap(find.byKey(const Key('stock-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Enter the expiry as YYYY-MM-DD.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('stock-expiry')), stockDate(nextYear));
      await tester.tap(find.byKey(const Key('stock-submit')));
      await tester.pumpAndSettle();
      expect(find.textContaining('In the pharmacy: 100 tablet'), findsOneWidget);

      await tester.tap(byKeyPrefix('stock-count-').first);
      await tester.pumpAndSettle();
      // A count is blind: the record shows only once the count is entered.
      expect(find.textContaining('On record'), findsNothing);
      await tester.enterText(find.byKey(const Key('stock-quantity')), '90');
      await tester.tap(find.byKey(const Key('stock-check')));
      await tester.pumpAndSettle();
      expect(find.textContaining('The record says 100 tablet; you counted 90 (-10)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('stock-reason-code-breakage')));
      await tester.enterText(find.byKey(const Key('stock-reason')), 'Monthly count');
      await tester.tap(find.byKey(const Key('stock-submit')));
      await tester.pumpAndSettle();
      expect(find.textContaining('In the pharmacy: 90 tablet'), findsOneWidget);

      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });

    testWidgets('a batch on a ward says which ward, not its location code', (tester) async {
      await pumpView(tester);
      await tester.tap(find.byKey(const ValueKey('stock-receive-dp_2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('stock-batch')), 'PCM-001');
      await tester.enterText(find.byKey(const Key('stock-expiry')), stockDate(nextYear));
      await tester.enterText(find.byKey(const Key('stock-quantity')), '100');
      await tester.tap(find.byKey(const Key('stock-submit')));
      await tester.pumpAndSettle();

      await tester.tap(byKeyPrefix('stock-transfer-').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose a location'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ward Male Medical Ward').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('stock-quantity')), '30');
      await tester.tap(find.byKey(const Key('stock-submit')));
      await tester.pumpAndSettle();

      // The batch row for the ward's share names the ward.
      expect(find.textContaining('Ward Male Medical Ward'), findsWidgets);
      expect(find.textContaining(wardLocation('ward_1')), findsNothing);

      AppToast.clearAll();
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });

    testWidgets('a batch is transferred to a ward chosen from the registry', (tester) async {
      final db = await pumpView(tester);
      await tester.tap(find.byKey(const ValueKey('stock-receive-dp_2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('stock-batch')), 'PCM-001');
      await tester.enterText(find.byKey(const Key('stock-expiry')), stockDate(nextYear));
      await tester.enterText(find.byKey(const Key('stock-quantity')), '100');
      await tester.tap(find.byKey(const Key('stock-submit')));
      await tester.pumpAndSettle();

      await tester.tap(byKeyPrefix('stock-transfer-').first);
      await tester.pumpAndSettle();
      // Where the stock is going is chosen, not typed: a typed ward name is
      // a location no ward's shelf and no portal can find (20260916100000).
      expect(
        find.descendant(of: find.byType(AppDialog), matching: find.byType(TextField)),
        findsNWidgets(2),
        reason: 'quantity and reason are typed; the destination is not',
      );
      expect(find.byType(LocationField), findsOneWidget);
      await tester.tap(find.text('Choose a location'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ward Male Medical Ward').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('stock-quantity')), '30');
      await tester.tap(find.byKey(const Key('stock-submit')));
      await tester.pumpAndSettle();

      final items = await db.getStockItemsStream().first;
      final moved = items.firstWhere((i) => i.location == wardLocation('ward_1'));
      expect(moved.quantityOnHand, 30);
      expect(moved.batchNumber, 'PCM-001');

      AppToast.clearAll();
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });

    testWidgets('a refused change is shown as an error, not as a notice', (tester) async {
      await pumpView(tester);
      AppToast.clearAll();
      await tester.tap(find.byKey(const ValueKey('stock-receive-dp_2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('stock-batch')), 'PCM-001');
      await tester.enterText(find.byKey(const Key('stock-expiry')), stockDate(nextYear));
      await tester.enterText(find.byKey(const Key('stock-quantity')), '100');
      await tester.tap(find.byKey(const Key('stock-submit')));
      await tester.pumpAndSettle();
      expect(AppToast.toasts.last.type, ToastType.info);

      // The same batch under a different expiry is refused, and only the
      // database can know that. Its message never contains the word
      // "error", so the severity has to come from the call, not the text.
      await tester.tap(find.byKey(const ValueKey('stock-receive-dp_2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('stock-batch')), 'PCM-001');
      await tester.enterText(find.byKey(const Key('stock-expiry')), stockDate(DateTime(nextYear.year + 1, 1, 31)));
      await tester.enterText(find.byKey(const Key('stock-quantity')), '50');
      await tester.tap(find.byKey(const Key('stock-submit')));
      await tester.pumpAndSettle();
      expect(AppToast.toasts.last.type, ToastType.error);
      expect(AppToast.toasts.last.message, contains('already recorded with expiry'));

      AppToast.clearAll();
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });

    testWidgets('a controlled drug is not received without a witness', (tester) async {
      await pumpView(tester);
      await tester.tap(find.byKey(const ValueKey('stock-receive-dp_4')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('stock-batch')), 'MOR-1');
      await tester.enterText(find.byKey(const Key('stock-expiry')), stockDate(nextYear));
      await tester.enterText(find.byKey(const Key('stock-quantity')), '10');
      await tester.tap(find.byKey(const Key('stock-submit')));
      await tester.pumpAndSettle();
      expect(find.text('A controlled drug needs a witness: ask them to scan their badge.'), findsOneWidget);

      // Nobody is chosen from a list: they scan their badge and enter their PIN.
      expect(find.text('Choose who witnessed it'), findsNothing);
      final badge = find.byKey(const Key('scan-input-Witness badge'));
      await tester.ensureVisible(badge);
      await tester.enterText(badge, const QrBadgeCredential(badgeNo: 'B-0042', token: 'tokB0042abcdefghijklmnop').encode());
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('witness-pin')), '4826');
      await tester.ensureVisible(find.byKey(const Key('witness-confirm')));
      await tester.tap(find.byKey(const Key('witness-confirm')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Checked by Nurse Amal'), findsOneWidget);
      await tester.tap(find.byKey(const Key('stock-submit')));
      await tester.pumpAndSettle();
      expect(find.textContaining('In the pharmacy: 10 ampoule'), findsOneWidget);

      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });
  });

  group('Dispensing from stock in the portal', () {
    testWidgets('an issue comes off the first batch to expire', (tester) async {
      tester.view.physicalSize = const Size(1400, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      late String orderId;
      await tester.runAsync(() async {
        final patient = (await db.getPatientsOnce()).first;
        final encounterId = await db.addEncounter(ClinicalService(
          id: '', patientId: patient.id, type: ServiceType.admission, timestamp: DateTime(2026, 9, 12),
        ));
        await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-LATE', expiryDate: nextYear, quantity: 100);
        await db.receiveStock(
            drugProductId: 'dp_2',
            batchNumber: 'PCM-SOON',
            expiryDate: DateTime.now().add(const Duration(days: 200)),
            quantity: 30);
        orderId = await checkedOrder(db, order(patientId: patient.id, encounterId: encounterId));
      });

      Get.put(PatientController(PatientRepository(db)));
      Get.put(PharmacyController(db: db));
      final router = GoRouter(initialLocation: '/pharmacy-portal', routes: [
        GoRoute(
          path: '/pharmacy-portal',
          builder: (context, state) =>
              const Scaffold(body: PharmacyPortalTab(canDispense: true, canManageStock: true)),
        ),
      ]);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ValueKey('pharmacy-dispense-$orderId')));
      await tester.pumpAndSettle();
      expect(find.textContaining('PCM-SOON'), findsOneWidget);
      expect(find.byKey(const Key('dispense-batch')), findsNothing);

      await tester.enterText(find.byKey(const Key('dispense-quantity')), '40');
      await tester.tap(find.byKey(const Key('dispense-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Only 30 tablet of batch PCM-SOON is in stock.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('dispense-quantity')), '20');
      await tester.tap(find.byKey(const Key('dispense-submit')));
      await tester.pumpAndSettle();
      expect(find.textContaining('On the ward: 20 tablet'), findsOneWidget);

      await tester.tap(find.text('Stock'));
      await tester.pumpAndSettle();
      expect(find.textContaining('In the pharmacy: 110 tablet'), findsOneWidget);
      expect(find.textContaining('Batch PCM-SOON  ·  exp'), findsOneWidget);

      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });
  });
}
