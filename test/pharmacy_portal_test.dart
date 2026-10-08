import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/models/er_room.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_queue.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_stock.dart';
import 'package:icrc_fieldhospital/data/models/ward.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_reports_view.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_requisitions_view.dart';
import 'package:icrc_fieldhospital/data/models/stock_requisition.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

MedicationOrder order(
  String id, {
  String patientId = 'p1',
  String encounterId = 'e1',
  String name = 'Ceftriaxone 1 g injection',
  ActionPriority priority = ActionPriority.routine,
  MedicationOrderStatus status = MedicationOrderStatus.active,
  MedicationSchedule schedule = const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24),
  String? drugProductId,
  String? parentOrderId,
  DateTime? createdAt,
}) {
  final at = createdAt ?? DateTime(2026, 9, 12, 8);
  return MedicationOrder(
    id: id,
    patientId: patientId,
    encounterId: encounterId,
    planId: 'plan1',
    medicationId: name,
    medicationName: name,
    dose: '2',
    unit: 'g',
    route: 'IV',
    schedule: schedule,
    startAt: at,
    createdAt: at,
    updatedAt: at,
    priority: priority,
    status: status,
    drugProductId: drugProductId,
    parentOrderId: parentOrderId,
  );
}

const morphine = DrugProduct(
  id: 'dp_mor', genericName: 'Morphine', form: DrugForm.injection, strength: '10 mg/mL (1 mL)',
  doseUnit: 'mg', routes: ['IV'], dispensingUnit: 'ampoule', isControlled: true, isHighAlert: true,
);
const ceftriaxone = DrugProduct(
  id: 'dp_cef', genericName: 'Ceftriaxone', form: DrugForm.injection, strength: '1 g',
  doseUnit: 'g', routes: ['IV'], dispensingUnit: 'vial',
);

final ward = ClinicalService(
  id: 'e1', patientId: 'p1', type: ServiceType.admission, timestamp: DateTime(2026, 9, 10),
  wardNumber: '3', bedNumber: '12', icrcId: 'ICRC-0042',
);
final erVisit = ClinicalService(id: 'e2', patientId: 'p2', type: ServiceType.er, timestamp: DateTime(2026, 9, 12));

/// A database whose stock feed fails, as it does offline.
class _StockFailsDb extends MockDatabaseService {
  @override
  Stream<List<StockItem>> getStockItemsStream() => Stream.error(StateError('offline'));
}

/// Feeds that have not answered yet: a slow network.
class _SilentDb extends MockDatabaseService {
  @override
  Stream<List<StockRequisition>> getStockRequisitionsStream() => StreamController<List<StockRequisition>>().stream;

  @override
  Stream<List<StockMovement>> getStockMovementsSinceStream(DateTime since) =>
      StreamController<List<StockMovement>>().stream;
}

/// The portal over [db] in a router, with the chart route the queue opens.
Future<void> _pumpPortal(WidgetTester tester, MockDatabaseService db) async {
  Get.put(PatientController(PatientRepository(db)));
  Get.put(PharmacyController(db: db));
  final router = GoRouter(initialLocation: '/pharmacy-portal', routes: [
    GoRoute(
      path: '/pharmacy-portal',
      builder: (context, state) => const Scaffold(body: PharmacyPortalTab()),
    ),
    GoRoute(
      path: '/encounters/:id/medications',
      builder: (_, state) => Text('chart ${state.pathParameters['id']}'),
    ),
  ]);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
}

void main() {
  setUp(Get.reset);

  group('PharmacyQueue.build', () {
    test('queues live orders only, and leaves blood to the blood bank', () {
      final items = PharmacyQueue.build(orders: [
        order('active'),
        order('held', status: MedicationOrderStatus.onHold),
        order('draft', status: MedicationOrderStatus.draft),
        order('stopped', status: MedicationOrderStatus.discontinued),
        order('done', status: MedicationOrderStatus.completed),
        order('blood').copyWith(therapyCategory: TherapyCategory.bloodProduct),
        order('fluid').copyWith(therapyCategory: TherapyCategory.ivFluid),
      ]);
      expect(items.map((i) => i.order.id), unorderedEquals(['active', 'held', 'fluid']));
    });

    test('puts the most urgent first, and the newest first within a priority', () {
      final items = PharmacyQueue.build(orders: [
        order('routine-old', createdAt: DateTime(2026, 9, 12, 7)),
        order('routine-new', createdAt: DateTime(2026, 9, 12, 9)),
        order('urgent', priority: ActionPriority.urgent),
        order('one-time', schedule: const MedicationSchedule(kind: ScheduleKind.oneTime)),
        order('emergency', priority: ActionPriority.emergency),
      ]);
      expect(items.map((i) => i.order.id), ['emergency', 'one-time', 'urgent', 'routine-new', 'routine-old']);
      expect(items.map((i) => i.priorityLabel), ['EMERGENCY', 'STAT', 'URGENT', null, null]);
    });

    test('resolves the patient, where they are, and the product', () {
      final items = PharmacyQueue.build(
        orders: [
          order('a', drugProductId: 'dp_mor'),
          order('b', patientId: 'p2', encounterId: 'e2'),
          order('c', patientId: 'p9', encounterId: 'e9', drugProductId: 'dp_gone'),
        ],
        patientNames: {'p1': 'Amina Yusuf', 'p2': 'Omar Haddad'},
        encounters: [ward, erVisit],
        products: const [morphine],
      );
      final a = items.firstWhere((i) => i.order.id == 'a');
      expect(a.patientName, 'Amina Yusuf');
      expect(a.location, 'Ward 3 · Bed 12');
      expect(a.isControlled && a.isHighAlert, isTrue);
      expect(a.regimen, startsWith('2 g · IV'));

      final b = items.firstWhere((i) => i.order.id == 'b');
      expect(b.location, 'Emergency');
      expect(b.isInFormulary, isFalse);

      // A product that hasn't loaded, or was deleted, still counts as from
      // the formulary: the order says so.
      final c = items.firstWhere((i) => i.order.id == 'c');
      expect(c.patientName, 'Unknown patient');
      expect(c.location, '');
      expect(c.isInFormulary, isTrue);
      expect(c.product, isNull);
    });

    test('marks a regimen change and an order on hold', () {
      final items = PharmacyQueue.build(orders: [
        order('v2', parentOrderId: 'v1', status: MedicationOrderStatus.onHold),
      ]);
      expect(items.single.isChange, isTrue);
      expect(items.single.isOnHold, isTrue);
    });
  });

  group('PharmacyPlaces', () {
    final surgical = Ward(id: '3f2a1c9e-1111-4c4c-8a8a-000000000001', name: 'Surgical Ward', code: 'SURG',
        capacity: 20, createdAt: DateTime(2026));
    final red = ErRoom(id: 'room-red', name: 'Red', code: 'RED', createdAt: DateTime(2026));
    final places = PharmacyPlaces(wards: [surgical], erRooms: [red]);
    ClinicalService admitted({String? wardNumber, String? wardId}) => ClinicalService(
        id: 'a', patientId: 'p', type: ServiceType.admission, timestamp: DateTime(2026),
        wardNumber: wardNumber, wardId: wardId, bedNumber: '4');

    test('names a ward from its id or its name, never twice and never as an id', () {
      expect(places.of(admitted(wardId: surgical.id)).name, 'Surgical Ward');
      expect(places.of(admitted(wardNumber: surgical.id)).name, 'Surgical Ward');
      expect(places.of(admitted(wardNumber: 'surgical ward')).key, 'ward:${surgical.id}');
      expect(PharmacyPlaces().of(admitted(wardNumber: 'Female Ward')).name, 'Female Ward');
      expect(PharmacyPlaces().of(admitted(wardNumber: '3')).name, 'Ward 3');
      expect(PharmacyPlaces().of(admitted(wardNumber: surgical.id)).name, 'Unlisted ward');
      expect(places.of(admitted()).name, 'Admitted, no ward');
      expect(PharmacyQueue.locationOf(admitted(wardId: surgical.id), places), 'Surgical Ward · Bed 4');
    });

    test('names an ER room and a clinic, and an encounter that has not loaded', () {
      ClinicalService visit(ServiceType type, {String? room, String? clinic}) => ClinicalService(
          id: 'v', patientId: 'p', type: type, timestamp: DateTime(2026), erRoomId: room, clinicName: clinic);
      expect(places.of(visit(ServiceType.er, room: 'room-red')).name, 'Emergency · Red');
      expect(places.of(visit(ServiceType.er)).name, 'Emergency');
      expect(places.of(visit(ServiceType.opd, clinic: 'Orthopaedics')).name, 'Outpatients · Orthopaedics');
      expect(places.of(visit(ServiceType.opd)).name, 'Outpatients');
      expect(places.of(null), PharmacyPlace.unknown);
    });
  });

  group('PharmacyQueue.group', () {
    ClinicalService bedOn(String id, String patientId, String ward, String bed) => ClinicalService(
        id: id, patientId: patientId, type: ServiceType.admission, timestamp: DateTime(2026, 9, 10),
        wardNumber: ward, bedNumber: bed);
    final encounters = [
      bedOn('w1-b10', 'p1', 'Female Ward', '10'),
      bedOn('w1-b2', 'p2', 'Female Ward', '2'),
      bedOn('w2-b1', 'p3', 'Male Ward', '1'),
      erVisit,
    ];
    List<PharmacyPlaceGroup> grouped(List<MedicationOrder> orders) => PharmacyQueue.group(PharmacyQueue.build(
          orders: orders,
          patientNames: {'p1': 'Amina', 'p2': 'Bisi', 'p3': 'Chidi', 'p2x': 'Dawit'},
          encounters: encounters,
        ));

    test('groups by place, then by patient visit, keeping the most urgent order first', () {
      final groups = grouped([
        order('a1', patientId: 'p1', encounterId: 'w1-b10'),
        order('a2', patientId: 'p1', encounterId: 'w1-b10', priority: ActionPriority.urgent),
        order('b1', patientId: 'p2', encounterId: 'w1-b2'),
        order('c1', patientId: 'p3', encounterId: 'w2-b1'),
      ]);
      expect(groups.map((g) => g.place.name), ['Female Ward', 'Male Ward']);
      final female = groups.first;
      expect(female.patients.map((p) => p.patientName), ['Amina', 'Bisi']);
      expect(female.patients.first.items.map((i) => i.order.id), ['a2', 'a1']);
      expect(female.orderCount, 3);
    });

    test('puts the place with a STAT order first, and orders equal patients by bed', () {
      final groups = grouped([
        order('a', patientId: 'p1', encounterId: 'w1-b10'),
        order('b', patientId: 'p2', encounterId: 'w1-b2'),
        order('c', patientId: 'p3', encounterId: 'w2-b1', priority: ActionPriority.stat),
        order('er', patientId: 'p2x', encounterId: 'e2'),
      ]);
      expect(groups.map((g) => g.place.name), ['Male Ward', 'Female Ward', 'Emergency']);
      expect(groups[1].patients.map((p) => p.bed), ['2', '10']);
      expect(groups.first.tally.urgent, 1);
    });

    test('a place goes by its most urgent order, then by whether it waits on the pharmacy', () {
      final groups = grouped([
        order('a', patientId: 'p1', encounterId: 'w1-b10')
            .copyWith(verificationStatus: VerificationStatus.verified),
        order('c', patientId: 'p3', encounterId: 'w2-b1')
            .copyWith(verificationStatus: VerificationStatus.pending),
      ]);
      expect(groups.map((g) => g.place.name), ['Male Ward', 'Female Ward']);
      expect(groups.first.tally.toVerify, 1);
      expect(groups.last.tally.toVerify, 0);
    });

    test('beds sort as numbers, and no bed goes last', () {
      final beds = ['10', '', 'B2', '2', 'A1']..sort(PharmacyQueue.compareBeds);
      expect(beds, ['2', '10', 'A1', 'B2', '']);
    });
  });

  group('PharmacyQueue filters and search', () {
    final items = PharmacyQueue.build(
      orders: [
        order('mor', name: 'Morphine 10 mg/mL (1 mL) injection', drugProductId: 'dp_mor',
            priority: ActionPriority.stat),
        order('cef', drugProductId: 'dp_cef'),
        order('art', name: 'Artesunate', patientId: 'p2', encounterId: 'e2'),
      ],
      patientNames: {'p1': 'Amina Yusuf', 'p2': 'Omar Haddad'},
      encounters: [ward, erVisit],
      products: const [morphine, ceftriaxone],
    );
    List<String> ids(PharmacyQueueFilter f, [String q = '']) =>
        [for (final i in PharmacyQueue.apply(items, filter: f, query: q)) i.order.id];

    test('each filter shows its orders, and counts them', () {
      expect(ids(PharmacyQueueFilter.all), ['mor', 'art', 'cef']);
      expect(ids(PharmacyQueueFilter.urgent), ['mor']);
      expect(ids(PharmacyQueueFilter.notInFormulary), ['art']);
      expect(ids(PharmacyQueueFilter.controlled), ['mor']);
      expect(PharmacyQueue.counts(items), {
        PharmacyQueueFilter.all: 3,
        PharmacyQueueFilter.needsVerification: 0,
        PharmacyQueueFilter.queried: 0,
        PharmacyQueueFilter.needsSupply: 3,
        PharmacyQueueFilter.toReturn: 0,
        PharmacyQueueFilter.urgent: 1,
        PharmacyQueueFilter.notInFormulary: 1,
        PharmacyQueueFilter.controlled: 1,
      });
    });

    test('search matches the drug, the patient, the ward and the ICRC id', () {
      expect(ids(PharmacyQueueFilter.all, 'artes'), ['art']);
      expect(ids(PharmacyQueueFilter.all, 'OMAR'), ['art']);
      expect(ids(PharmacyQueueFilter.all, 'bed 12'), ['mor', 'cef']);
      expect(ids(PharmacyQueueFilter.all, 'icrc-0042'), ['mor', 'cef']);
      expect(ids(PharmacyQueueFilter.urgent, 'ceftriaxone'), isEmpty);
    });
  });

  group('MockDatabaseService active orders', () {
    test('streams active and on-hold orders, and drops one when it stops', () async {
      final db = MockDatabaseService();
      final id = await db.createMedicationOrder(order('', status: MedicationOrderStatus.active));
      var active = await db.getActiveMedicationOrdersStream().first;
      final created = active.firstWhere((o) => o.id == id);

      await db.updateMedicationOrder(created.copyWith(status: MedicationOrderStatus.discontinued));
      active = await db.getActiveMedicationOrdersStream().first;
      expect(active.any((o) => o.id == id), isFalse);
    });
  });

  group('PharmacyController feeds', () {
    testWidgets('a feed that has not answered shows it is loading, not that there is nothing', (tester) async {
      final db = _SilentDb();
      Get.put<DatabaseService>(db);
      Get.put(PatientController(PatientRepository(db)));
      Get.put(PharmacyController(db: db));
      for (final view in const [PharmacyRequisitionsView(canManage: true), PharmacyReportsView()]) {
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: view)));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(AppLoadingState), findsOneWidget, reason: '${view.runtimeType}');
        expect(find.byKey(const Key('requisition-empty')), findsNothing);
        expect(find.text('Nothing moved in this period'), findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
    });

    test('a stopped order that went home is loaded for its take-home line', () async {
      final db = MockDatabaseService();
      final id = await db.createMedicationOrder(order(''));
      await db.verifyMedicationOrder(orderId: id, status: VerificationStatus.verified, performedById: 'ph1');
      await db.dispenseMedication(orderId: id, kind: DispenseKind.takeHome, quantity: 10, unit: 'tablet', counselled: true);
      final live = (await db.getMedicationOrdersForEncounterOnce('e1')).firstWhere((o) => o.id == id);
      await db.updateMedicationOrder(live.copyWith(status: MedicationOrderStatus.discontinued));

      final ctrl = PharmacyController(db: db)..onInit();
      addTearDown(ctrl.onClose);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(ctrl.activeOrders.any((o) => o.id == id), isFalse, reason: 'not live, no stock on a ward');
      expect(ctrl.takeHomeOrders.any((o) => o.id == id), isTrue);
      expect(ctrl.recentEvents.single.counselled, isTrue);
    });

    test('says why a feed failed instead of leaving its tab empty', () async {
      final ctrl = PharmacyController(db: _StockFailsDb())..onInit();
      addTearDown(ctrl.onClose);
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.stockError, contains('offline'));
      expect(ctrl.requisitionsError, isNull);
    });
  });

  group('Access', () {
    test('the pharmacist role opens the portal, and the permission is in the catalogue', () {
      final pharmacist = MockAuthService.mockRoles.firstWhere((r) => r.id == 'pharmacist');
      expect(pharmacist.permissions, contains(AppPermissions.accessPharmacyPortal));
      expect(AppPermissions.all.map((p) => p.code), contains(AppPermissions.accessPharmacyPortal));
    });
  });

  group('PharmacyPortalTab', () {
    testWidgets("the portal's own controller closes with it, and the queue is built as it scrolls", (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      await tester.runAsync(() async {
        final patient = (await db.getPatientsOnce()).first;
        for (var i = 0; i < 30; i++) {
          final encounterId = await db.addEncounter(ClinicalService(
            id: '', patientId: patient.id, type: ServiceType.admission,
            timestamp: DateTime(2026, 9, 12), wardNumber: '5', bedNumber: '$i',
          ));
          await db.createMedicationOrder(order('', patientId: patient.id, encounterId: encounterId));
        }
      });
      Get.put(PatientController(PatientRepository(db)));
      expect(Get.isRegistered<PharmacyController>(), isFalse);
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: PharmacyPortalTab(canDispense: true))));
      await tester.pumpAndSettle();
      expect(Get.isRegistered<PharmacyController>(), isTrue);
      final built = find.byWidgetPredicate(
          (w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('pharmacy-patient-'));
      expect(built.evaluate().length, lessThan(30), reason: 'only the rows on screen are built');

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(Get.isRegistered<PharmacyController>(), isFalse, reason: 'its live reads close with the portal');
    });

    testWidgets('lists live orders, filters them, and opens the medication chart', (tester) async {
      tester.view.physicalSize = const Size(1400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      late String patientName;
      late String encounterId;
      late String statId;
      late String routineId;
      await tester.runAsync(() async {
        final patient = (await db.getPatientsOnce()).first;
        patientName = patient.name;
        encounterId = await db.addEncounter(ClinicalService(
          id: '', patientId: patient.id, type: ServiceType.admission,
          timestamp: DateTime(2026, 9, 12), wardNumber: '5', bedNumber: '2',
        ));
        statId = await db.createMedicationOrder(order('',
            patientId: patient.id, encounterId: encounterId,
            name: 'Tranexamic acid 100 mg/mL (10 mL) injection', priority: ActionPriority.stat));
        routineId = await db.createMedicationOrder(order('',
            patientId: patient.id, encounterId: encounterId, name: 'Artesunate'));
        await db.createMedicationOrder(order('',
            patientId: patient.id, encounterId: encounterId, name: 'Stopped drug',
            status: MedicationOrderStatus.discontinued));
      });

      Get.put(PatientController(PatientRepository(db)));
      Get.put(PharmacyController(db: db));

      final router = GoRouter(initialLocation: '/pharmacy-portal', routes: [
        GoRoute(
          path: '/pharmacy-portal',
          builder: (context, state) => const Scaffold(body: PharmacyPortalTab()),
        ),
        GoRoute(
          path: '/encounters/:id/medications',
          builder: (_, state) => Text('chart ${state.pathParameters['id']}'),
        ),
      ]);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('Pharmacy Portal'), findsOneWidget);
      expect(find.byKey(ValueKey('pharmacy-order-$statId')), findsOneWidget);
      expect(find.byKey(ValueKey('pharmacy-order-$routineId')), findsOneWidget);
      expect(find.text('Stopped drug'), findsNothing);
      expect(find.text('STAT'), findsOneWidget);
      // One place, one patient, both orders under them.
      expect(find.text('Ward 5'), findsOneWidget);
      expect(find.byKey(ValueKey('pharmacy-patient-$encounterId')), findsOneWidget);
      expect(find.text(patientName), findsOneWidget);
      expect(find.textContaining('Bed 2'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(ValueKey('pharmacy-patient-$encounterId')),
          matching: find.byKey(ValueKey('pharmacy-order-$routineId')),
        ),
        findsOneWidget,
      );

      // A place folds away, and opens again.
      await tester.tap(find.byKey(const ValueKey('pharmacy-place-toggle-ward:5')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('pharmacy-order-$statId')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('pharmacy-place-toggle-ward:5')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('pharmacy-order-$statId')), findsOneWidget);

      await tester.tap(find.byKey(const Key('pharmacy-filter-urgent')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('pharmacy-order-$statId')), findsOneWidget);
      expect(find.byKey(ValueKey('pharmacy-order-$routineId')), findsNothing);

      // A counter is a filter.
      await tester.tap(find.byKey(const Key('pharmacy-counter-all')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('pharmacy-order-$routineId')), findsOneWidget);
      await tester.tap(find.byKey(const Key('pharmacy-counter-urgent')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('pharmacy-order-$routineId')), findsNothing);

      await tester.tap(find.byKey(ValueKey('pharmacy-open-$encounterId')));
      await tester.pumpAndSettle();
      expect(find.text('chart $encounterId'), findsOneWidget);
      expect(
        router.routerDelegate.currentConfiguration.uri.toString(),
        AppLinks.encounter(encounterId, tab: EncounterTab.medications),
      );
    });

    testWidgets('a phone at double text size shows the grouped queue without overflowing', (tester) async {
      tester.view.physicalSize = const Size(360, 3000);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      late String statId;
      late String encounterId;
      await tester.runAsync(() async {
        final patient = (await db.getPatientsOnce()).first;
        encounterId = await db.addEncounter(ClinicalService(
          id: '', patientId: patient.id, type: ServiceType.admission,
          timestamp: DateTime(2026, 9, 12), wardNumber: 'Surgical Ward', bedNumber: '14',
        ));
        statId = await db.createMedicationOrder(order('',
            patientId: patient.id, encounterId: encounterId,
            name: 'Amoxicillin + clavulanic acid 500 mg + 125 mg tablet', priority: ActionPriority.stat));
      });
      await _pumpPortal(tester, db);

      expect(tester.takeException(), isNull);
      expect(find.text('Surgical Ward'), findsOneWidget);
      expect(find.text('Ward Surgical Ward'), findsNothing);
      expect(find.byKey(ValueKey('pharmacy-order-$statId')), findsOneWidget);
      expect(find.text('Amoxicillin + clavulanic acid 500 mg + 125 mg tablet'), findsOneWidget);
    });
  });
}
