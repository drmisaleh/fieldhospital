import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_discharges.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_reports.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_stock.dart';
import 'package:icrc_fieldhospital/data/models/stock_requisition.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_portal_view.dart';

final now = DateTime(2026, 9, 12, 12);

DispositionActionOrder disposition(
  String id, {
  String patientId = 'p1',
  String encounterId = 'e1',
  EncounterDisposition kind = EncounterDisposition.dischargeHome,
  String status = 'ordered',
  DateTime? executedAt,
  DateTime? createdAt,
  List<String>? meds,
}) {
  final at = createdAt ?? now.subtract(const Duration(hours: 2));
  return DispositionActionOrder(
    id: id,
    patientId: patientId,
    encounterId: encounterId,
    planId: 'plan1',
    createdAt: at,
    updatedAt: at,
    disposition: kind,
    status: status,
    executedAt: executedAt,
    takeHomeMedications: meds,
  );
}

MedicationOrder order(
  String id, {
  String patientId = 'p1',
  String encounterId = 'e1',
  String name = 'Amoxicillin 500 mg capsule',
  MedicationOrderStatus status = MedicationOrderStatus.active,
  String? drugProductId,
  String? instructions,
}) {
  final at = DateTime(2026, 9, 10, 8);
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
    startAt: at,
    createdAt: at,
    updatedAt: at,
    status: status,
    drugProductId: drugProductId,
    instructions: instructions,
  );
}

DispenseEvent event(
  String id,
  String orderId,
  DispenseKind kind,
  double quantity, {
  int? days,
  DateTime? at,
  String? productId,
  String name = 'Amoxicillin 500 mg capsule',
  String encounterId = 'e1',
  String unit = 'capsule',
  String? batch,
}) =>
    DispenseEvent(
      id: id,
      medicationOrderId: orderId,
      patientId: 'p1',
      encounterId: encounterId,
      drugProductId: productId,
      medicationName: name,
      kind: kind,
      quantity: quantity,
      unit: unit,
      daysSupply: days,
      batchNumber: batch,
      dispensedBy: 'Pharmacy',
      dispensedAt: at ?? now.subtract(const Duration(hours: 1)),
    );

const amoxicillin = DrugProduct(
  id: 'dp_amx', genericName: 'Amoxicillin', form: DrugForm.capsule, strength: '500 mg', doseUnit: 'mg',
  routes: ['PO'], dispensingUnit: 'capsule',
);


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

  group('PharmacyDischarge.build', () {
    test('lists open go-home orders and those who left in the last three days', () {
      final list = PharmacyDischarge.build(now: now, dispositions: [
        disposition('home'),
        disposition('dama', kind: EncounterDisposition.leftAgainstMedicalAdvice),
        disposition('left', status: 'executed', executedAt: now.subtract(const Duration(hours: 20))),
        disposition('long-gone', status: 'executed', executedAt: now.subtract(const Duration(days: 4))),
        disposition('admit', kind: EncounterDisposition.inpatientAdmission),
        disposition('transfer', kind: EncounterDisposition.internalTransfer),
        disposition('withdrawn', status: 'cancelled'),
      ]);
      expect(list.map((d) => d.disposition.id), unorderedEquals(['home', 'dama', 'left']));
      expect(list.last.disposition.id, 'left'); // open ones first
    });

    test('shows the visit\'s live prescriptions, and a stopped one given to take home', () {
      final d = PharmacyDischarge.build(
        now: now,
        dispositions: [disposition('home', meds: ['Amoxicillin 500 mg PO TDS for 5 days'])],
        orders: [
          order('amx', drugProductId: 'dp_amx'),
          order('pcm', name: 'Paracetamol 500 mg tablet'),
          order('stopped', name: 'Ceftriaxone 1 g injection', status: MedicationOrderStatus.completed),
          order('iron', name: 'Ferrous sulfate', status: MedicationOrderStatus.discontinued),
          order('other-visit', encounterId: 'e2'),
          order('blood').copyWith(therapyCategory: TherapyCategory.bloodProduct),
        ],
        events: [
          event('t1', 'amx', DispenseKind.takeHome, 15, days: 5),
          event('t2', 'iron', DispenseKind.takeHome, 30, days: 30, unit: 'tablet'),
          event('i1', 'pcm', DispenseKind.initial, 8),
        ],
        products: const [amoxicillin],
      ).single;
      expect(d.lines.map((l) => l.order.id), ['amx', 'iron', 'pcm']);
      expect(d.prescribed, ['Amoxicillin 500 mg PO TDS for 5 days']);
      expect(d.suppliedCount, 2);
      final amx = d.lines.first;
      expect(amx.product, amoxicillin);
      expect(amx.suppliedLabel, 'Supplied 15 capsule for 5 days');
      expect(d.lines.last.suppliedLabel, 'Not supplied'); // a ward issue is not a take-home supply
    });

    test('the take-home list says what was supplied, what was prescribed, and what was not', () {
      final d = PharmacyDischarge.build(
        now: now,
        patientNames: {'p1': 'Amina Yusuf'},
        encounters: [
          ClinicalService(id: 'e1', patientId: 'p1', type: ServiceType.admission, timestamp: now, wardNumber: '3'),
        ],
        dispositions: [disposition('home', meds: ['Amoxicillin 500 mg PO TDS for 5 days'])],
        orders: [
          order('amx', instructions: 'Take with food.'),
          order('pcm', name: 'Paracetamol 500 mg tablet'),
        ],
        events: [event('t1', 'amx', DispenseKind.takeHome, 15, days: 5, batch: 'AMX-9')],
      ).single;
      final text = d.takeHomeText(printedAt: now);
      expect(text, contains('Amina Yusuf · Ward 3 · Discharged Home'));
      // In words a patient can follow, not the prescriber's "PO · Q8H".
      expect(text, contains('- Amoxicillin 500 mg capsule: 500 mg by mouth, every 8 hours. Supplied 15 capsule for 5 days (batch AMX-9).'));
      expect(text, contains('  Take with food.'));
      expect(text, contains('On the discharge order:\n- Amoxicillin 500 mg PO TDS for 5 days'));
      expect(text, contains('Not supplied by the pharmacy:\n- Paracetamol 500 mg tablet'));
    });
  });

  group('TakeHomeLine', () {
    test('a part of the course is not the course', () {
      const amoxicillin = DrugProduct(
          id: 'dp_amx', genericName: 'Amoxicillin', form: DrugForm.capsule, strength: '500 mg',
          doseUnit: 'mg', routes: ['PO'], dispensingUnit: 'capsule');
      final rx = order('amx').copyWith(
        orderKind: MedicationOrderKind.prescription,
        course: const MedicationCourse(kind: CourseKind.duration, durationDays: 7),
      );
      final partly = TakeHomeLine(order: rx, product: amoxicillin, supplies: [event('t1', 'amx', DispenseKind.takeHome, 7)]);
      expect(partly.isSupplied, isFalse);
      expect(partly.isPartlySupplied, isTrue);
      expect(partly.suppliedLabel, 'Supplied 7 of 21 capsule');
      final whole = TakeHomeLine(order: rx, product: amoxicillin, supplies: [
        event('t1', 'amx', DispenseKind.takeHome, 7),
        event('t2', 'amx', DispenseKind.takeHome, 14),
      ]);
      expect(whole.isSupplied, isTrue);
    });
  });

  group('ConsumptionReport', () {
    final from = DateTime(2026, 8, 14);
    final to = DateTime(2026, 9, 13); // 30 days
    final today = DateTime(2026, 9, 12);
    final items = [
      StockItem(id: 's1', drugProductId: 'dp_amx', batchNumber: 'A1', expiryDate: DateTime(2028, 1, 1),
          quantityOnHand: 70, unit: 'capsule'),
      StockItem(id: 's2', drugProductId: 'dp_amx', batchNumber: 'A0', expiryDate: DateTime(2026, 9, 1),
          quantityOnHand: 5, unit: 'capsule'),
      StockItem(id: 's3', drugProductId: 'dp_amx', location: 'Ward 3', batchNumber: 'A1',
          expiryDate: DateTime(2028, 1, 1), quantityOnHand: 20, unit: 'capsule'),
    ];
    StockMovement move(String id, String item, StockMovementKind kind, double q) => StockMovement(
          id: id, stockItemId: item, kind: kind, quantity: q, balanceAfter: 0, performedBy: 'P',
          performedAt: DateTime(2026, 9, 1));

    final report = ConsumptionReport.build(
      from: from,
      to: to,
      today: today,
      products: const [amoxicillin],
      items: items,
      encounters: [
        ClinicalService(id: 'e1', patientId: 'p1', type: ServiceType.admission, timestamp: now, wardNumber: '3'),
      ],
      events: [
        event('a', 'amx', DispenseKind.initial, 20, productId: 'dp_amx'),
        event('b', 'amx', DispenseKind.refill, 10, productId: 'dp_amx'),
        event('c', 'amx', DispenseKind.returned, 5, productId: 'dp_amx'),
        event('d', 'amx', DispenseKind.takeHome, 14, productId: 'dp_amx'),
        event('old', 'amx', DispenseKind.initial, 99, productId: 'dp_amx', at: DateTime(2026, 7, 1)),
        event('art', 'x', DispenseKind.initial, 6, name: 'Artesunate', unit: 'vial', encounterId: 'e9'),
      ],
      movements: [
        move('m1', 's1', StockMovementKind.receipt, 100),
        move('m2', 's2', StockMovementKind.expired, -6),
        move('m3', 's1', StockMovementKind.adjustment, -4),
        move('m4', 's1', StockMovementKind.dispense, -20),
        move('m5', 's1', StockMovementKind.transferOut, -20),
      ],
    );

    test('adds up each product over the period, and how long its stock lasts', () {
      expect(report.days, 30);
      final amx = report.rows.firstWhere((r) => r.product?.id == 'dp_amx');
      expect(amx.received, 100);
      expect(amx.issued, 30);
      expect(amx.returned, 5);
      expect(amx.netToWards, 25);
      expect(amx.takeHome, 14);
      expect(amx.writtenOff, 6);
      expect(amx.adjusted, -4);
      expect(amx.onHand, 70); // the expired batch and the ward's stock are not the pharmacy's to give
      expect(amx.dailyUse, closeTo(1.3, 0.001));
      expect(amx.daysLeft!.floor(), 53);
    });

    test('keeps a medicine prescribed by name, with no stock figures', () {
      final art = report.rows.firstWhere((r) => r.label == 'Artesunate');
      expect(art.product, isNull);
      expect(art.issued, 6);
      expect(art.daysLeft, isNull);
      expect(report.rows.first.product?.id, 'dp_amx'); // most used first
    });

    test('counts what each ward drew', () {
      expect(report.wards.map((w) => w.ward), ['Unknown location', 'Ward 3']);
      final ward3 = report.wards.last;
      expect([ward3.issues, ward3.returns, ward3.takeHomes], [2, 1, 1]);
    });

    test('exports CSV, quoting what needs it', () {
      final csv = report.toCsv().split('\n');
      expect(csv.first, '# Consumption 2026-08-14 to 2026-09-12');
      expect(csv[1], startsWith('Product,Unit,Received,Issued to wards'));
      expect(csv[2], 'Amoxicillin 500 mg capsule,capsule,100,30,5,25,14,6,-4,1.3,70,53');
      expect(csv.last, 'Artesunate,vial,0,6,0,6,0,0,0,0.2,,');
    });
  });

  group('ConsumptionReport: stock onto ward shelves', () {
    const amoxicillin = DrugProduct(
        id: 'dp_amx', genericName: 'Amoxicillin', form: DrugForm.capsule, strength: '500 mg',
        doseUnit: 'mg', routes: ['PO'], dispensingUnit: 'capsule');
    final from = DateTime(2026, 9, 1);
    final to = DateTime(2026, 10, 1);
    final items = [
      StockItem(id: 'ph', drugProductId: 'dp_amx', batchNumber: 'A1', expiryDate: DateTime(2028), quantityOnHand: 50, unit: 'capsule'),
      StockItem(id: 'w3', drugProductId: 'dp_amx', location: 'ward:w3', batchNumber: 'A1', expiryDate: DateTime(2028),
          quantityOnHand: 15, unit: 'capsule'),
    ];
    StockMovement move(String id, String item, StockMovementKind kind, double q, String ref) => StockMovement(
        id: id, stockItemId: item, kind: kind, quantity: q, balanceAfter: 0, performedBy: 'P',
        performedAt: DateTime(2026, 9, 10), referenceId: ref);

    test("a requisition delivered onto a ward's shelf is issued to that ward; stock sent back is returned", () {
      final report = ConsumptionReport.build(
        from: from,
        to: to,
        today: DateTime(2026, 9, 20),
        products: const [amoxicillin],
        items: items,
        locations: const [StockLocation(code: 'ward:w3', name: 'Ward 3')],
        movements: [
          move('o1', 'ph', StockMovementKind.transferOut, -20, 'req1'),
          move('i1', 'w3', StockMovementKind.transferIn, 20, 'req1'),
          move('o2', 'w3', StockMovementKind.transferOut, -5, 'back1'),
          move('i2', 'ph', StockMovementKind.transferIn, 5, 'back1'),
        ],
      );
      final amx = report.rows.single;
      expect(amx.issued, 20);
      expect(amx.returned, 5);
      expect(report.wards.single.ward, 'Ward 3');
      expect(report.wards.single.deliveries, 1);
    });
  });

  group('MockDatabaseService', () {
    test('streams disposition orders, and stock movements since a time', () async {
      final db = MockDatabaseService();
      db.addClinicalActionForTest(disposition('home'));
      final dispositions = await db.getDispositionOrdersStream().first;
      expect(dispositions.map((d) => d.id), contains('home'));

      final id = await db.receiveStock(
          drugProductId: 'dp_2', batchNumber: 'P1', expiryDate: DateTime(DateTime.now().year + 2), quantity: 10);
      final since = await db.getStockMovementsSinceStream(DateTime.now().subtract(const Duration(minutes: 5))).first;
      expect(since.single.stockItemId, id);
      expect(await db.getStockMovementsSinceStream(DateTime.now().add(const Duration(days: 1))).first, isEmpty);
    });
  });

  group('The portal', () {
    Future<(MockDatabaseService, String)> pumpPortal(WidgetTester tester, {bool dispense = true}) async {
      tester.view.physicalSize = const Size(1500, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      late String orderId;
      await tester.runAsync(() async {
        final patient = (await db.getPatientsOnce()).first;
        final encounterId = await db.addEncounter(ClinicalService(
          id: '', patientId: patient.id, type: ServiceType.admission, timestamp: DateTime(2026, 9, 10),
          wardNumber: '5',
        ));
        orderId = await checkedOrder(db, order('',
            patientId: patient.id, encounterId: encounterId, name: 'Paracetamol 500 mg tablet', drugProductId: 'dp_2'));
        db.addClinicalActionForTest(disposition('home-1',
            patientId: patient.id,
            encounterId: encounterId,
            createdAt: DateTime.now().subtract(const Duration(hours: 1)),
            meds: ['Paracetamol 1 g PO QID for 5 days']));
      });
      Get.put(PatientController(PatientRepository(db)));
      Get.put(PharmacyController(db: db));
      final router = GoRouter(initialLocation: '/pharmacy-portal', routes: [
        GoRoute(
          path: '/pharmacy-portal',
          builder: (context, state) => Scaffold(body: PharmacyPortalTab(canDispense: dispense, canManageStock: true)),
        ),
      ]);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      return (db, orderId);
    }

    testWidgets('supplies a take-home medicine to a patient going home', (tester) async {
      final (_, orderId) = await pumpPortal(tester);
      await tester.tap(find.text('Discharges'));
      await tester.pumpAndSettle();

      expect(find.text('GOING HOME'), findsOneWidget);
      expect(find.text('- Paracetamol 1 g PO QID for 5 days'), findsOneWidget);
      expect(find.text('0 OF 1 SUPPLIED'), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('takehome-$orderId')));
      await tester.pumpAndSettle();
      expect(find.text('Take-home Paracetamol 500 mg tablet'), findsOneWidget);
      expect(find.text('Given to (patient or carer)'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('dispense-quantity')), '20');
      await tester.enterText(find.byKey(const Key('dispense-days')), '5');
      await tester.enterText(find.byKey(const Key('dispense-received-by')), "Patient's mother");
      await tester.tap(find.byKey(const Key('dispense-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Tell the patient or carer how and when to take it, then tick that you have.'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('dispense-counselled')));
      await tester.tap(find.byKey(const Key('dispense-counselled')));
      await tester.ensureVisible(find.byKey(const Key('dispense-submit')));
      await tester.tap(find.byKey(const Key('dispense-submit')));
      await tester.pumpAndSettle();

      expect(find.text('1 OF 1 SUPPLIED'), findsOneWidget);
      expect(find.textContaining('Supplied 20 tablet for 5 days'), findsOneWidget);
      expect(find.text('Supply more'), findsOneWidget);

      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });

    testWidgets('the report counts what was issued and received', (tester) async {
      final (db, orderId) = await pumpPortal(tester);
      await tester.runAsync(() async {
        final stockId = await db.receiveStock(
            drugProductId: 'dp_2', batchNumber: 'PCM-1', expiryDate: DateTime(DateTime.now().year + 2), quantity: 100);
        await db.dispenseMedication(
            orderId: orderId, kind: DispenseKind.initial, quantity: 24, unit: 'tablet', stockItemId: stockId);
      });
      await tester.pumpAndSettle();

      await tester.tap(find.text('Reports'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('report-table')), findsOneWidget);
      expect(find.text('Paracetamol 500 mg tablet (tablet)'), findsOneWidget);
      expect(find.text('100'), findsOneWidget); // received
      expect(find.text('24'), findsOneWidget); // issued
      expect(find.text('76'), findsOneWidget); // in pharmacy
      expect(find.textContaining('Ward 5: 1 issue'), findsOneWidget);

      await tester.tap(find.byKey(const Key('report-days-7')));
      await tester.pumpAndSettle();
      expect(find.text('Paracetamol 500 mg tablet (tablet)'), findsOneWidget);
    });
  });
}
