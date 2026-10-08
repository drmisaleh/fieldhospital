import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_queue.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/medication_supply_badge.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_portal_view.dart';

final t0 = DateTime(2026, 9, 12, 8);

MedicationOrder order(
  String id, {
  String patientId = 'p1',
  String encounterId = 'e1',
  String name = 'Amoxicillin 500 mg capsule',
  MedicationOrderStatus status = MedicationOrderStatus.active,
  MedicationSupply? supply,
  String? parentOrderId,
}) {
  return MedicationOrder(
    id: id,
    patientId: patientId,
    encounterId: encounterId,
    planId: 'plan1',
    medicationId: name,
    medicationName: name,
    dose: '500',
    unit: 'mg',
    route: 'PO',
    schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8),
    startAt: t0,
    createdAt: t0,
    updatedAt: t0,
    status: status,
    supply: supply,
    parentOrderId: parentOrderId,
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

  group('MedicationSupply.after', () {
    test('an issue puts stock on the ward and says how long it lasts', () {
      final s = MedicationSupply.after(null,
          kind: DispenseKind.initial, quantity: 21, unit: ' capsule ', daysSupply: 7, at: t0)!;
      expect(s.quantityOnWard, 21);
      expect(s.unit, 'capsule');
      expect(s.lastDispensedAt, t0);
      expect(s.suppliedUntil, t0.add(const Duration(days: 7)));
    });

    test('a refill before the supply runs out extends it from the current end', () {
      final first = MedicationSupply(
          quantityOnWard: 21, unit: 'capsule', lastDispensedAt: t0, suppliedUntil: t0.add(const Duration(days: 7)));
      final refill = MedicationSupply.after(first,
          kind: DispenseKind.refill, quantity: 15, unit: 'capsule', daysSupply: 5, at: t0.add(const Duration(days: 6)))!;
      expect(refill.quantityOnWard, 36);
      expect(refill.suppliedUntil, t0.add(const Duration(days: 12)));
    });

    test('a refill after it ran out starts from now; one without days keeps the end', () {
      final lapsed = MedicationSupply(quantityOnWard: 3, unit: 'capsule', suppliedUntil: t0.add(const Duration(days: 1)));
      final later = t0.add(const Duration(days: 3));
      final refill = MedicationSupply.after(lapsed,
          kind: DispenseKind.refill, quantity: 6, unit: 'capsule', daysSupply: 2, at: later)!;
      expect(refill.suppliedUntil, later.add(const Duration(days: 2)));

      final topUp = MedicationSupply.after(lapsed, kind: DispenseKind.refill, quantity: 6, unit: 'capsule', at: later)!;
      expect(topUp.suppliedUntil, lapsed.suppliedUntil);
    });

    test('a return takes stock back; settling or returning everything empties the ward', () {
      final s = MedicationSupply(quantityOnWard: 10, unit: 'capsule', suppliedUntil: t0.add(const Duration(days: 3)));
      final partial = MedicationSupply.after(s, kind: DispenseKind.returned, quantity: 4, unit: 'capsule', at: t0)!;
      expect(partial.quantityOnWard, 6);
      expect(partial.suppliedUntil, s.suppliedUntil);

      final settled =
          MedicationSupply.after(s, kind: DispenseKind.returned, quantity: 0, unit: 'capsule', at: t0, settle: true)!;
      expect(settled.hasStock, isFalse);
      expect(settled.suppliedUntil, isNull);

      final all = MedicationSupply.after(s, kind: DispenseKind.returned, quantity: 10, unit: 'capsule', at: t0)!;
      expect(all.hasStock, isFalse);
    });

    test('a take-home supply changes nothing on the ward', () {
      final s = MedicationSupply(quantityOnWard: 10, unit: 'capsule');
      expect(MedicationSupply.after(s, kind: DispenseKind.takeHome, quantity: 14, unit: 'capsule', at: t0), s);
    });
  });

  group('MedicationSupply.stateAt', () {
    test('none, ok, ending soon and run out', () {
      expect(const MedicationSupply().stateAt(t0), SupplyState.none);
      expect(const MedicationSupply(quantityOnWard: 5, unit: 'vial').stateAt(t0), SupplyState.ok);
      expect(MedicationSupply(quantityOnWard: 5, unit: 'vial', suppliedUntil: t0.add(const Duration(days: 2))).stateAt(t0),
          SupplyState.ok);
      expect(MedicationSupply(quantityOnWard: 5, unit: 'vial', suppliedUntil: t0.add(const Duration(hours: 6))).stateAt(t0),
          SupplyState.endingSoon);
      expect(MedicationSupply(quantityOnWard: 5, unit: 'vial', suppliedUntil: t0).stateAt(t0), SupplyState.ranOut);
    });
  });

  group('Maps', () {
    test('the supply round-trips inside the order, and is absent on an order never supplied', () {
      final supplied = order('a',
          supply: MedicationSupply(
              quantityOnWard: 21, unit: 'capsule', lastDispensedAt: t0, suppliedUntil: t0.add(const Duration(days: 7))));
      final restored = MedicationOrder.fromMap(supplied.toMap());
      expect(restored.supply!.quantityOnWard, 21);
      expect(restored.supply!.unit, 'capsule');
      expect(restored.supply!.suppliedUntil, t0.add(const Duration(days: 7)));
      expect(MedicationOrder.fromMap(order('b').toMap()).supply, isNull);
      expect(supplied.copyWith(supply: null).supply, isNull);
    });

    test('a dispense event round-trips, a return stored as "return"', () {
      final e = DispenseEvent(
        id: 'd1',
        medicationOrderId: 'a',
        patientId: 'p1',
        encounterId: 'e1',
        medicationName: 'Amoxicillin 500 mg capsule',
        kind: DispenseKind.returned,
        quantity: 6,
        unit: 'capsule',
        batchNumber: 'AMX-2291',
        expiryDate: DateTime(2027, 3, 31),
        dispensedBy: 'Nadia Karim',
        dispensedAt: t0,
        receivedBy: 'Nurse Amal',
      );
      expect(e.toMap()['kind'], 'return');
      expect(e.toMap()['expiryDate'], '2027-03-31');
      final back = DispenseEvent.fromMap(e.toMap());
      expect(back.kind, DispenseKind.returned);
      expect(back.expiryDate, DateTime(2027, 3, 31));
      expect(back.dispensedAt, t0);
      expect(back.description, 'Returned 6 capsule');
    });

    test('descriptions for the log', () {
      DispenseEvent e(DispenseKind kind, double q, [int? days]) => DispenseEvent(
            id: 'x', medicationOrderId: 'a', patientId: 'p1', encounterId: 'e1', medicationName: 'X',
            kind: kind, quantity: q, unit: 'tablet', daysSupply: days, dispensedBy: 'P', dispensedAt: t0,
          );
      expect(e(DispenseKind.initial, 14, 7).description, 'Issued 14 tablet for 7 days');
      expect(e(DispenseKind.refill, 1.5, 1).description, 'Refilled 1.5 tablet for 1 day');
      expect(e(DispenseKind.returned, 0).description, 'Nothing more to return');
      expect(MedicationOrderActionType.dispenseReturn.displayName, 'RETURNED TO PHARMACY');
    });
  });

  group('MockDatabaseService dispensing', () {
    test('an issue sets the supply, logs DISPENSED, and appears in the day\'s events', () async {
      final db = MockDatabaseService();
      final since = DateTime.now().subtract(const Duration(minutes: 1));
      final id = await checkedOrder(db, order(''));
      await db.dispenseMedication(
        orderId: id,
        kind: DispenseKind.initial,
        quantity: 21,
        unit: 'capsule',
        daysSupply: 7,
        batchNumber: 'AMX-2291',
        receivedBy: 'Nurse Amal',
        dispensedBy: 'Nadia Karim',
      );
      final o = (await db.getActiveMedicationOrdersStream().first).firstWhere((x) => x.id == id);
      expect(o.supply!.quantityOnWard, 21);
      expect(o.supply!.suppliedUntil, isNotNull);

      final log = await db.getMedicationOrderActionsStream(id).first;
      expect(log.map((a) => a.actionType), contains(MedicationOrderActionType.dispense));

      final events = await db.getDispenseEventsSinceStream(since).first;
      expect(events.single.batchNumber, 'AMX-2291');
      expect(events.single.receivedBy, 'Nurse Amal');
      expect(events.single.dispensedBy, 'Nadia Karim');
    });

    test('refuses what the database refuses', () async {
      final db = MockDatabaseService();
      final id = await checkedOrder(db, order(''));
      final stopped = await checkedOrder(db, order('', status: MedicationOrderStatus.discontinued));
      await expectLater(
        db.dispenseMedication(orderId: id, kind: DispenseKind.initial, quantity: 0, unit: 'capsule'),
        throwsStateError,
      );
      await expectLater(
        db.dispenseMedication(orderId: id, kind: DispenseKind.returned, quantity: 1, unit: 'capsule'),
        throwsStateError,
      );
      await expectLater(
        db.dispenseMedication(orderId: stopped, kind: DispenseKind.initial, quantity: 5, unit: 'capsule'),
        throwsStateError,
      );
      await expectLater(
        db.dispenseMedication(
          orderId: id,
          kind: DispenseKind.initial,
          quantity: 5,
          unit: 'capsule',
          expiryDate: DateTime.now().subtract(const Duration(days: 2)),
        ),
        throwsStateError,
      );
    });

    test('a stopped order stays in the pharmacy queue until its stock is settled', () async {
      final db = MockDatabaseService();
      final id = await checkedOrder(db, order(''));
      await db.dispenseMedication(orderId: id, kind: DispenseKind.initial, quantity: 10, unit: 'capsule');
      final live = (await db.getActiveMedicationOrdersStream().first).firstWhere((o) => o.id == id);
      await db.updateMedicationOrder(live.copyWith(status: MedicationOrderStatus.discontinued));

      var queue = await db.getActiveMedicationOrdersStream().first;
      expect(queue.any((o) => o.id == id), isTrue);

      await db.dispenseMedication(orderId: id, kind: DispenseKind.returned, quantity: 4, unit: 'capsule');
      queue = await db.getActiveMedicationOrdersStream().first;
      expect(queue.firstWhere((o) => o.id == id).supply!.quantityOnWard, 6);

      await db.dispenseMedication(orderId: id, kind: DispenseKind.returned, quantity: 0, unit: 'capsule', settle: true);
      queue = await db.getActiveMedicationOrdersStream().first;
      expect(queue.any((o) => o.id == id), isFalse);
    });

    test('a regimen change takes over the supply of the order it replaces', () async {
      final db = MockDatabaseService();
      final parentId = await checkedOrder(db, order(''));
      await db.dispenseMedication(
          orderId: parentId, kind: DispenseKind.initial, quantity: 21, unit: 'capsule', daysSupply: 7);
      final childId = await checkedOrder(db, order('', parentOrderId: parentId));
      final queue = await db.getActiveMedicationOrdersStream().first;
      expect(queue.firstWhere((o) => o.id == childId).supply!.quantityOnWard, 21);
      expect(queue.firstWhere((o) => o.id == parentId).supply!.hasStock, isFalse);
    });
  });

  group('PharmacyQueue and supply', () {
    final items = PharmacyQueue.build(now: t0, orders: [
      order('fresh'),
      order('stocked',
          supply: MedicationSupply(quantityOnWard: 10, unit: 'capsule', suppliedUntil: t0.add(const Duration(days: 3)))),
      order('ending',
          supply: MedicationSupply(quantityOnWard: 2, unit: 'capsule', suppliedUntil: t0.add(const Duration(hours: 6)))),
      order('stopped',
          status: MedicationOrderStatus.discontinued, supply: const MedicationSupply(quantityOnWard: 6, unit: 'capsule')),
      order('stopped-empty',
          status: MedicationOrderStatus.discontinued, supply: const MedicationSupply(quantityOnWard: 0, unit: 'capsule')),
    ]);
    List<String> ids(PharmacyQueueFilter f) => [for (final i in PharmacyQueue.apply(items, filter: f)) i.order.id];

    test('stopped orders with stock come last, and empty ones are not queued', () {
      expect(items.map((i) => i.order.id), ['ending', 'fresh', 'stocked', 'stopped']);
    });

    test('filters orders needing supply, and stock to return', () {
      expect(ids(PharmacyQueueFilter.needsSupply), ['ending', 'fresh']);
      expect(ids(PharmacyQueueFilter.toReturn), ['stopped']);
      expect(ids(PharmacyQueueFilter.urgent), isEmpty);
    });
  });

  group('MedicationSupplyBadge', () {
    Future<void> pump(WidgetTester tester, MedicationOrder o) => tester.pumpWidget(
          MaterialApp(home: Scaffold(body: Row(children: [MedicationSupplyBadge(order: o, now: t0)]))),
        );

    testWidgets('shows how long the supply lasts, or that it has run out', (tester) async {
      await pump(tester,
          order('a', supply: MedicationSupply(quantityOnWard: 9, unit: 'capsule', suppliedUntil: DateTime(2026, 9, 15, 8))));
      expect(find.text('Supply to 15 Sep'), findsOneWidget);

      await pump(tester,
          order('b', supply: MedicationSupply(quantityOnWard: 2, unit: 'capsule', suppliedUntil: DateTime(2026, 9, 12, 14))));
      expect(find.text('Supply ends 14:00'), findsOneWidget);

      await pump(tester,
          order('c', supply: MedicationSupply(quantityOnWard: 2, unit: 'capsule', suppliedUntil: DateTime(2026, 9, 12, 7))));
      expect(find.text('Supply ran out'), findsOneWidget);

      await pump(tester, order('d'));
      expect(find.byKey(const ValueKey('supply-badge-d')), findsNothing);

      await pump(tester,
          order('e', status: MedicationOrderStatus.discontinued, supply: const MedicationSupply(quantityOnWard: 3, unit: 'capsule')));
      expect(find.byKey(const ValueKey('supply-badge-e')), findsNothing);
    });
  });

  group('Dispensing from the portal', () {
    testWidgets('dispenses an order, and the day\'s log shows it under the ward', (tester) async {
      tester.view.physicalSize = const Size(1400, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      late String id;
      await tester.runAsync(() async {
        final patient = (await db.getPatientsOnce()).first;
        final encounterId = await db.addEncounter(ClinicalService(
          id: '', patientId: patient.id, type: ServiceType.admission, timestamp: DateTime(2026, 9, 12),
          wardNumber: '4', bedNumber: '9',
        ));
        id = await db.createMedicationOrder(order('', patientId: patient.id, encounterId: encounterId));
      });

      Get.put(PatientController(PatientRepository(db)));
      Get.put(PharmacyController(db: db));
      final router = GoRouter(initialLocation: '/pharmacy-portal', routes: [
        GoRoute(
          path: '/pharmacy-portal',
          builder: (context, state) => const Scaffold(body: PharmacyPortalTab(canDispense: true, canVerify: true)),
        ),
      ]);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('NO SUPPLY'), findsOneWidget);

      // The soft gate: the supply waits for the check.
      final dispense = find.byKey(ValueKey('pharmacy-dispense-$id'));
      expect(tester.widget<OutlinedButton>(dispense).onPressed, isNull);
      await tester.tap(find.byKey(ValueKey('pharmacy-verify-$id')));
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(dispense).onPressed, isNotNull);

      await tester.tap(dispense);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dispense-unverified')), findsNothing);

      await tester.tap(find.byKey(const Key('dispense-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Enter the quantity as a number.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('dispense-quantity')), '21');
      await tester.enterText(find.byKey(const Key('dispense-unit')), 'capsule');
      await tester.enterText(find.byKey(const Key('dispense-days')), '7');
      await tester.enterText(find.byKey(const Key('dispense-batch')), 'AMX-2291');
      await tester.enterText(find.byKey(const Key('dispense-received-by')), 'Nurse Amal');
      await tester.tap(find.byKey(const Key('dispense-submit')));
      await tester.pumpAndSettle();

      expect(find.byKey(ValueKey('pharmacy-supply-$id')), findsOneWidget);
      expect(find.textContaining('On the ward: 21 capsule'), findsOneWidget);
      expect(find.text('NO SUPPLY'), findsNothing);
      expect(find.text('Refill'), findsOneWidget);
      expect(find.byKey(ValueKey('pharmacy-return-$id')), findsOneWidget);

      await tester.tap(find.text('Dispensing log'));
      await tester.pumpAndSettle();
      expect(find.text('WARD 4 (1)'), findsOneWidget);
      expect(find.textContaining('Issued 21 capsule for 7 days'), findsOneWidget);
      expect(find.textContaining('received by Nurse Amal'), findsOneWidget);
      expect(find.textContaining('(bed 9)'), findsOneWidget);

      // Let the snack bar run out.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });
  });
}
