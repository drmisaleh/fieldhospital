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
import 'package:icrc_fieldhospital/ui/features/patient/widgets/medication_verification_badge.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/controllers/pharmacy_controller.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/views/pharmacy_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/pharmacy/widgets/pharmacy_check_actions.dart';

MedicationOrder order(
  String id, {
  String patientId = 'p1',
  String encounterId = 'e1',
  String name = 'Ceftriaxone 1 g injection',
  ActionPriority priority = ActionPriority.routine,
  MedicationOrderStatus status = MedicationOrderStatus.active,
  MedicationSchedule schedule = const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24),
  VerificationStatus verificationStatus = VerificationStatus.notRequired,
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
    verificationStatus: verificationStatus,
  );
}

void main() {
  setUp(Get.reset);

  group('VerificationStatus', () {
    test('a routine order waits for the pharmacy; urgent, one-time and blood orders do not', () {
      expect(VerificationStatus.initialFor(order('a')), VerificationStatus.pending);
      expect(VerificationStatus.initialFor(order('b', priority: ActionPriority.urgent)), VerificationStatus.pending);
      expect(VerificationStatus.initialFor(order('c', priority: ActionPriority.stat)), VerificationStatus.notRequired);
      expect(
          VerificationStatus.initialFor(order('d', priority: ActionPriority.emergency)), VerificationStatus.notRequired);
      expect(
        VerificationStatus.initialFor(order('e', schedule: const MedicationSchedule(kind: ScheduleKind.oneTime))),
        VerificationStatus.notRequired,
      );
      expect(
        VerificationStatus.initialFor(order('f').copyWith(therapyCategory: TherapyCategory.bloodProduct)),
        VerificationStatus.notRequired,
      );
    });

    test('an order written before verification existed needs no check', () {
      final map = order('a').toMap()..remove('verificationStatus');
      expect(MedicationOrder.fromMap(map).verificationStatus, VerificationStatus.notRequired);
      expect(VerificationStatus.fromString('nonsense'), VerificationStatus.notRequired);
    });

    test('the check round-trips through the order map, and copyWith can clear it', () {
      final checked = order('a').copyWith(
        verificationStatus: VerificationStatus.queried,
        verifiedBy: 'Nadia Karim',
        verifiedById: 'u9',
        verifiedAt: DateTime(2026, 9, 12, 9, 40),
        verificationNote: 'Renal function? Consider 1 g.',
      );
      final restored = MedicationOrder.fromMap(checked.toMap());
      expect(restored.verificationStatus, VerificationStatus.queried);
      expect(restored.verifiedBy, 'Nadia Karim');
      expect(restored.verifiedById, 'u9');
      expect(restored.verifiedAt, DateTime(2026, 9, 12, 9, 40));
      expect(restored.verificationNote, 'Renal function? Consider 1 g.');

      final cleared = restored.copyWith(verificationNote: null);
      expect(cleared.verificationNote, isNull);
      expect(cleared.verifiedBy, 'Nadia Karim');
    });

    test('the order log names the pharmacy\'s actions', () {
      expect(MedicationOrderActionType.fromString('verify'), MedicationOrderActionType.verify);
      expect(MedicationOrderActionType.fromString('query'), MedicationOrderActionType.query);
      expect(MedicationOrderActionType.query.displayName, 'PHARMACY QUERY');
    });
  });

  group('MockDatabaseService verification', () {
    test('a new routine order is pending and a stat one needs no check', () async {
      final db = MockDatabaseService();
      final routine = await db.createMedicationOrder(order(''));
      final stat = await db.createMedicationOrder(order('', priority: ActionPriority.stat));
      final active = await db.getActiveMedicationOrdersStream().first;
      expect(active.firstWhere((o) => o.id == routine).verificationStatus, VerificationStatus.pending);
      expect(active.firstWhere((o) => o.id == stat).verificationStatus, VerificationStatus.notRequired);
    });

    test('verifying records who and when, and logs a VERIFY action', () async {
      final db = MockDatabaseService();
      final id = await db.createMedicationOrder(order(''));
      await db.verifyMedicationOrder(
        orderId: id,
        status: VerificationStatus.verified,
        performedBy: 'Nadia Karim',
        performedById: 'u9',
      );
      final verified = (await db.getActiveMedicationOrdersStream().first).firstWhere((o) => o.id == id);
      expect(verified.verificationStatus, VerificationStatus.verified);
      expect(verified.verifiedBy, 'Nadia Karim');
      expect(verified.verifiedAt, isNotNull);

      final log = await db.getMedicationOrderActionsStream(id).first;
      expect(log.map((a) => a.actionType), contains(MedicationOrderActionType.verify));
    });

    test('a query needs a question, and is logged with it', () async {
      final db = MockDatabaseService();
      final id = await db.createMedicationOrder(order(''));
      await expectLater(
        db.verifyMedicationOrder(orderId: id, status: VerificationStatus.queried, note: '  '),
        throwsStateError,
      );
      await db.verifyMedicationOrder(orderId: id, status: VerificationStatus.queried, note: 'Allergy to penicillin?');
      final queried = (await db.getActiveMedicationOrdersStream().first).firstWhere((o) => o.id == id);
      expect(queried.verificationStatus, VerificationStatus.queried);
      expect(queried.verificationNote, 'Allergy to penicillin?');
      final log = await db.getMedicationOrderActionsStream(id).first;
      expect(log.firstWhere((a) => a.actionType == MedicationOrderActionType.query).notes, 'Allergy to penicillin?');
    });

    test('refuses to check an order that is no longer live', () async {
      final db = MockDatabaseService();
      final id = await db.createMedicationOrder(order('', status: MedicationOrderStatus.discontinued));
      await expectLater(
        db.verifyMedicationOrder(orderId: id, status: VerificationStatus.verified),
        throwsStateError,
      );
    });

    // The soft gate (20261220200003): the dose may be given before the
    // check; the pharmacy's supply waits for it.
    test('a supply waits for the check; a return does not', () async {
      final db = MockDatabaseService();
      final id = await db.createMedicationOrder(order(''));
      await expectLater(
        db.dispenseMedication(orderId: id, kind: DispenseKind.initial, quantity: 4, unit: 'vial'),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'Verify this order before supplying it.')),
      );
      await db.verifyMedicationOrder(orderId: id, status: VerificationStatus.queried, note: 'Renal dose?', performedById: 'ph1');
      await expectLater(
        db.dispenseMedication(orderId: id, kind: DispenseKind.initial, quantity: 4, unit: 'vial'),
        throwsStateError,
        reason: 'a queried order waits for the answer',
      );
      await db.verifyMedicationOrder(orderId: id, status: VerificationStatus.verified, performedById: 'ph1');
      await db.dispenseMedication(orderId: id, kind: DispenseKind.initial, quantity: 4, unit: 'vial');
    });

    test('an order changed in place is checked again', () async {
      final db = MockDatabaseService();
      final id = await db.createMedicationOrder(order(''));
      await db.verifyMedicationOrder(orderId: id, status: VerificationStatus.verified, performedById: 'ph1');
      final checked = (await db.getMedicationOrdersForEncounterOnce('e1')).firstWhere((o) => o.id == id);
      await db.updateMedicationOrder(checked.copyWith(status: MedicationOrderStatus.onHold));
      var now = (await db.getMedicationOrdersForEncounterOnce('e1')).firstWhere((o) => o.id == id);
      expect(now.verificationStatus, VerificationStatus.verified, reason: 'a hold is not a new prescription');
      await db.updateMedicationOrder(now.copyWith(dose: '1'));
      now = (await db.getMedicationOrdersForEncounterOnce('e1')).firstWhere((o) => o.id == id);
      expect(now.verificationStatus, VerificationStatus.pending);
      expect(now.verifiedBy, isNull);
    });

    test('nobody checks their own prescription', () async {
      final db = MockDatabaseService();
      final id = await db.createMedicationOrder(order(''));
      await expectLater(
        db.verifyMedicationOrder(orderId: id, status: VerificationStatus.verified, performedById: 'ph1'),
        completes,
      );
      final mine = await db.createMedicationOrder(order(''));
      // The mock's prescriber is whoever is signed in; here, nobody, so the
      // check names the pharmacist as the prescriber.
      db.debugSetPrescriber(mine, 'ph1');
      await expectLater(
        db.verifyMedicationOrder(orderId: mine, status: VerificationStatus.verified, performedById: 'ph1'),
        throwsStateError,
      );
    });
  });

  group('PharmacyCheckActions', () {
    Future<List<String>> pump(WidgetTester tester, VerificationStatus status, {bool canVerify = true}) async {
      final pressed = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PharmacyCheckActions(
            order: order('o1', verificationStatus: status),
            canVerify: canVerify,
            canDispense: true,
            onVerify: () => pressed.add('verify'),
            onQuery: () => pressed.add('query'),
            onSupply: () => pressed.add('supply'),
          ),
        ),
      ));
      return pressed;
    }

    testWidgets('a prescription waiting for its check offers the check, not the supply', (tester) async {
      final pressed = await pump(tester, VerificationStatus.pending);
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('rx-supply-o1'))).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('rx-verify-o1')));
      expect(pressed, ['verify']);
    });

    testWidgets('a checked one is supplied', (tester) async {
      final pressed = await pump(tester, VerificationStatus.verified);
      expect(find.byKey(const ValueKey('rx-verify-o1')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('rx-supply-o1')));
      expect(pressed, ['supply']);
    });

    testWidgets('someone who may not verify sees why the supply waits', (tester) async {
      await pump(tester, VerificationStatus.queried, canVerify: false);
      expect(find.byKey(const ValueKey('rx-verify-o1')), findsNothing);
      expect(find.byTooltip('Queried: supplied once it is answered and verified'), findsOneWidget);
    });
  });

  group('PharmacyQueue and verification', () {
    final items = PharmacyQueue.build(orders: [
      order('checked', verificationStatus: VerificationStatus.verified, createdAt: DateTime(2026, 9, 12, 10)),
      order('waiting', verificationStatus: VerificationStatus.pending, createdAt: DateTime(2026, 9, 12, 7)),
      order('asked', verificationStatus: VerificationStatus.queried, createdAt: DateTime(2026, 9, 12, 8)),
      order('stat', priority: ActionPriority.stat),
    ]);

    test('within a priority, orders waiting on the pharmacy come first', () {
      expect(items.map((i) => i.order.id), ['stat', 'asked', 'waiting', 'checked']);
    });

    test('filters orders needing verification, and queried ones', () {
      List<String> ids(PharmacyQueueFilter f) => [for (final i in PharmacyQueue.apply(items, filter: f)) i.order.id];
      expect(ids(PharmacyQueueFilter.needsVerification), ['waiting']);
      expect(ids(PharmacyQueueFilter.queried), ['asked']);
    });
  });

  group('MedicationVerificationBadge', () {
    Future<void> pump(WidgetTester tester, MedicationOrder o) => tester.pumpWidget(
          MaterialApp(home: Scaffold(body: Row(children: [MedicationVerificationBadge(order: o)]))),
        );

    testWidgets('says what the pharmacy has done, and nothing when no check is needed', (tester) async {
      await pump(tester, order('a', verificationStatus: VerificationStatus.pending));
      expect(find.text('Unverified'), findsOneWidget);

      await pump(tester, order('b', verificationStatus: VerificationStatus.queried));
      expect(find.text('Pharmacy query'), findsOneWidget);

      await pump(tester, order('c', verificationStatus: VerificationStatus.verified));
      expect(find.text('Verified'), findsOneWidget);

      await pump(tester, order('d'));
      expect(find.byKey(const ValueKey('verification-badge-d')), findsNothing);
    });
  });

  group('Verifying from the portal', () {
    testWidgets('verifies one order and queries another', (tester) async {
      tester.view.physicalSize = const Size(1400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      late String firstId;
      late String secondId;
      await tester.runAsync(() async {
        final patient = (await db.getPatientsOnce()).first;
        final encounterId = await db.addEncounter(ClinicalService(
          id: '', patientId: patient.id, type: ServiceType.admission, timestamp: DateTime(2026, 9, 12),
        ));
        firstId = await db.createMedicationOrder(
            order('', patientId: patient.id, encounterId: encounterId, name: 'Ceftriaxone 1 g injection'));
        secondId = await db.createMedicationOrder(
            order('', patientId: patient.id, encounterId: encounterId, name: 'Gentamicin 40 mg/mL (2 mL) injection'));
      });

      Get.put(PatientController(PatientRepository(db)));
      Get.put(PharmacyController(db: db));
      final router = GoRouter(initialLocation: '/pharmacy-portal', routes: [
        GoRoute(
          path: '/pharmacy-portal',
          builder: (context, state) => const Scaffold(body: PharmacyPortalTab(canVerify: true)),
        ),
      ]);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('NEEDS VERIFICATION'), findsNWidgets(2));

      await tester.tap(find.byKey(ValueKey('pharmacy-verify-$firstId')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('pharmacy-verify-$firstId')), findsNothing);
      expect(find.text('VERIFIED'), findsOneWidget);
      expect(find.byKey(ValueKey('pharmacy-check-$firstId')), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('pharmacy-query-$secondId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pharmacy-query-send')));
      await tester.pumpAndSettle();
      expect(find.text('Write the question for the prescriber.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('pharmacy-query-note')), 'Trough level before the third dose?');
      await tester.tap(find.byKey(const Key('pharmacy-query-send')));
      await tester.pumpAndSettle();
      expect(find.text('QUERIED'), findsOneWidget);
      expect(find.textContaining('Trough level before the third dose?'), findsOneWidget);
      expect(find.text('Query again'), findsOneWidget);

      // Let the snack bars run out.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });
  });
}
