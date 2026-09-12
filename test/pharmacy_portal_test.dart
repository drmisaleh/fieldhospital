import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_queue.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_portal_view.dart';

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
      expect(b.location, 'ER Visit');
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

  group('Access', () {
    test('the pharmacist role opens the portal, and the permission is in the catalogue', () {
      final pharmacist = MockAuthService.mockRoles.firstWhere((r) => r.id == 'pharmacist');
      expect(pharmacist.permissions, contains(AppPermissions.accessPharmacyPortal));
      expect(AppPermissions.all.map((p) => p.code), contains(AppPermissions.accessPharmacyPortal));
    });
  });

  group('PharmacyPortalTab', () {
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
      expect(find.textContaining('$patientName  ·  Ward 5 · Bed 2'), findsNWidgets(2));

      await tester.tap(find.byKey(const Key('pharmacy-filter-urgent')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('pharmacy-order-$statId')), findsOneWidget);
      expect(find.byKey(ValueKey('pharmacy-order-$routineId')), findsNothing);

      await tester.tap(find.byKey(ValueKey('pharmacy-open-$statId')));
      await tester.pumpAndSettle();
      expect(find.text('chart $encounterId'), findsOneWidget);
      expect(
        router.routerDelegate.currentConfiguration.uri.toString(),
        AppLinks.encounter(encounterId, tab: EncounterTab.medications),
      );
    });
  });
}
