import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/routes/app_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/blood_stock.dart';
import 'package:icrc_fieldhospital/data/models/blood_unit.dart';
import 'package:icrc_fieldhospital/data/models/fluid_therapy.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/bloodbank/controllers/blood_bank_controller.dart';
import 'package:icrc_fieldhospital/ui/features/bloodbank/views/blood_bank_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/bloodbank/widgets/blood_bank_dialogs.dart';

final DateTime now = DateTime(2026, 9, 16, 12);

BloodUnit unit(
  String number, {
  BloodComponent component = BloodComponent.prbc,
  AboGroup abo = AboGroup.o,
  RhD rh = RhD.negative,
  BloodUnitStatus status = BloodUnitStatus.available,
  DateTime? expiresAt,
  DateTime? thawedAt,
  bool isFresh = false,
  String? reservedFor,
}) =>
    BloodUnit(
      id: 'id_$number',
      donationNumber: number,
      component: component,
      abo: abo,
      rh: rh,
      isFresh: isFresh,
      volumeMl: 280,
      collectedAt: now.subtract(const Duration(days: 5)),
      expiresAt: expiresAt ?? now.add(const Duration(days: 30)),
      thawedAt: thawedAt,
      status: status,
      reservedForPatientId: reservedFor,
      discardReason: status == BloodUnitStatus.discarded ? 'expired' : null,
    );

List<String> numbers(List<BloodUnit> units) =>
    [for (final u in units) u.donationNumber];

void main() {
  group('the blood bank can act on a unit', () {
    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('receives a unit into quarantine, then screens it onto the shelf',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showDialog<bool>(
                context: context,
                builder: (_) => const ReceiveBloodUnitDialog(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('bb-donation')), 'DIN-9001');
      await tester.tap(find.byKey(const Key('bb-receive-save')));
      await tester.pumpAndSettle();

      final units = await db.getBloodUnitsStream().first;
      expect(units, hasLength(1));
      expect(units.single.donationNumber, 'DIN-9001');
      expect(units.single.status, BloodUnitStatus.quarantine,
          reason: 'receiving is not screening');
    });

    testWidgets('a donation number already in the registry is refused, in words',
        (tester) async {
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      await tester.runAsync(() async {
        await db.receiveBloodUnit(
          donationNumber: 'DIN-DUP',
          component: BloodComponent.prbc,
          abo: AboGroup.o,
          rh: RhD.negative,
          volumeMl: 280,
        );
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showDialog<bool>(
                context: context,
                builder: (_) => const ReceiveBloodUnitDialog(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('bb-donation')), 'din-dup');
      await tester.tap(find.byKey(const Key('bb-receive-save')));
      await tester.pumpAndSettle();

      // The server's own words, not a generic failure.
      expect(find.textContaining('already in the registry'), findsOneWidget);
      expect(await db.getBloodUnitsStream().first, hasLength(1));
    });

    testWidgets('a reactive assay discards the unit rather than shelving it',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      late BloodUnit unit;
      await tester.runAsync(() async {
        final id = await db.receiveBloodUnit(
          donationNumber: 'DIN-BAD',
          component: BloodComponent.prbc,
          abo: AboGroup.o,
          rh: RhD.negative,
          volumeMl: 280,
        );
        unit = (await db.getBloodUnitsStream().first)
            .firstWhere((u) => u.id == id);
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showDialog<BloodUnitStatus>(
                context: context,
                builder: (_) => BloodScreeningDialog(unit: unit),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Mark HIV reactive; the rest stay pending.
      await tester.tap(find.descendant(
        of: find.byKey(const Key('bb-assay-hiv')),
        matching: find.text('Reactive'),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('does not return to stock'), findsOneWidget);

      await tester.tap(find.byKey(const Key('bb-screening-save')));
      await tester.pumpAndSettle();

      final after = (await db.getBloodUnitsStream().first).single;
      expect(after.status, BloodUnitStatus.discarded);
      expect(after.discardReason, 'reactiveScreening');
    });
  });

  group('receiving blood that was already tested', () {
    late MockDatabaseService db;

    setUp(() => db = MockDatabaseService());

    Map<BloodScreeningAssay, BloodScreening> panel({
      ScreeningResult all = ScreeningResult.nonReactive,
      Map<BloodScreeningAssay, ScreeningResult> except = const {},
    }) =>
        {
          for (final a in BloodScreeningAssay.values)
            if ((except[a] ?? all) != ScreeningResult.pending)
              a: BloodScreening(result: except[a] ?? all),
        };

    Future<BloodUnit> receive({
      String number = 'D-1',
      Map<BloodScreeningAssay, BloodScreening> screening = const {},
    }) async {
      final id = await db.receiveBloodUnit(
        donationNumber: number,
        component: BloodComponent.prbc,
        abo: AboGroup.o,
        rh: RhD.negative,
        volumeMl: 280,
        screening: screening,
      );
      return (await db.getBloodUnitsStream().first)
          .firstWhere((u) => u.id == id);
    }

    test('blood collected here still goes to quarantine', () async {
      final unit = await receive();
      expect(unit.status, BloodUnitStatus.quarantine);
      expect(unit.screeningSource, isNull);
    });

    test('a complete clean panel lands it on the shelf, marked as theirs',
        () async {
      final unit = await receive(screening: panel());
      expect(unit.status, BloodUnitStatus.available);
      expect(unit.screeningSource, ScreeningSource.supplier,
          reason: 'never indistinguishable from what we tested ourselves');
    });

    test('three of five is the same as none', () async {
      final unit = await receive(screening: panel(except: {
        BloodScreeningAssay.syphilis: ScreeningResult.pending,
        BloodScreeningAssay.malaria: ScreeningResult.pending,
      }));
      expect(unit.status, BloodUnitStatus.quarantine);
      expect(unit.screeningSource, isNull);
    });

    test('a reactive result is turned away at the door, not received then '
        'discarded', () async {
      await expectLater(
        db.receiveBloodUnit(
          donationNumber: 'D-BAD',
          component: BloodComponent.prbc,
          abo: AboGroup.o,
          rh: RhD.negative,
          volumeMl: 280,
          screening: panel(
              except: {BloodScreeningAssay.hbsag: ScreeningResult.reactive}),
        ),
        throwsA(isA<StateError>()),
      );
      expect(await db.getBloodUnitsStream().first, isEmpty,
          reason: 'it never enters the registry at all');
    });

    test('finishing a partial panel here makes it our own work', () async {
      final unit = await receive(screening: panel(except: {
        BloodScreeningAssay.malaria: ScreeningResult.pending,
      }));
      expect(unit.screeningSource, isNull);

      await db.recordBloodUnitScreening(unit.id, panel());
      final after = (await db.getBloodUnitsStream().first).single;
      expect(after.status, BloodUnitStatus.available);
      expect(after.screeningSource, ScreeningSource.onSite);
    });
  });

  group('access', () {
    test('the blood bank is gated, not merely routed', () {
      expect(
        AppRouter.sectionPermissionFor(Routes.BLOOD_BANK),
        AppPermissions.accessBloodBank,
      );
    });

    test('both permissions are in the catalogue the roles screen lists', () {
      final codes = AppPermissions.all.map((p) => p.code);
      expect(codes, contains(AppPermissions.accessBloodBank));
      expect(codes, contains(AppPermissions.manageBloodBank));
    });

    test('seeing the shelf and changing it are separate permissions', () {
      // A clinician needs to know there are two O-negatives without being
      // able to book units in or throw them away.
      expect(AppPermissions.accessBloodBank,
          isNot(AppPermissions.manageBloodBank));
    });
  });

  group('the shelf', () {
    test('counts available, quarantine and held separately', () {
      final rows = BloodStock.shelves([
        unit('A'),
        unit('B'),
        unit('C', status: BloodUnitStatus.quarantine),
        unit('D', status: BloodUnitStatus.crossmatched, reservedFor: 'p1'),
      ], now: now);
      expect(rows, hasLength(1));
      expect(rows.single.available, 2);
      expect(rows.single.inQuarantine, 1);
      expect(rows.single.held, 1);
      expect(rows.single.groupLabel, 'O−');
    });

    test('splits by component and by group', () {
      final rows = BloodStock.shelves([
        unit('A'),
        unit('B', abo: AboGroup.a, rh: RhD.positive),
        unit('C', component: BloodComponent.ffp),
      ], now: now);
      expect(rows, hasLength(3));
      // Components in formulary order, then group.
      expect(rows.map((r) => r.component),
          [BloodComponent.prbc, BloodComponent.prbc, BloodComponent.ffp]);
    });

    test('leaves out groups with nothing in them', () {
      // Four components x four ABO x two RhD would be forty rows of zero.
      expect(BloodStock.shelves([unit('A')], now: now), hasLength(1));
      expect(BloodStock.shelves(const [], now: now), isEmpty);
    });

    test('a discarded unit is off the shelf entirely', () {
      final rows = BloodStock.shelves(
          [unit('A', status: BloodUnitStatus.discarded)],
          now: now);
      expect(rows, isEmpty);
    });

    test('an expired unit is not counted as available', () {
      final rows = BloodStock.shelves([
        unit('OLD', expiresAt: now.subtract(const Duration(days: 1))),
        unit('GOOD'),
      ], now: now);
      expect(rows.single.available, 1);
    });

    test('next expiry is the soonest one that can actually be used', () {
      final rows = BloodStock.shelves([
        unit('LATE', expiresAt: now.add(const Duration(days: 30))),
        unit('SOON', expiresAt: now.add(const Duration(days: 2))),
        // In quarantine, so not reachable however soon it expires.
        unit('QUARANTINED',
            status: BloodUnitStatus.quarantine,
            expiresAt: now.add(const Duration(hours: 1))),
      ], now: now);
      expect(rows.single.nextExpiry, now.add(const Duration(days: 2)));
    });

    test('a shelf with units but none available reads as empty', () {
      final rows = BloodStock.shelves(
          [unit('Q', status: BloodUnitStatus.quarantine)],
          now: now);
      expect(rows.single.isEmpty, isTrue);
      expect(rows.single.inQuarantine, 1);
    });
  });

  group('expiring soon', () {
    test('is within a week of the use-by, and not already past it', () {
      expect(
        BloodStock.isExpiringSoon(
            unit('A', expiresAt: now.add(const Duration(days: 6))), now),
        isTrue,
      );
      expect(
        BloodStock.isExpiringSoon(
            unit('B', expiresAt: now.add(const Duration(days: 8))), now),
        isFalse,
      );
      expect(
        BloodStock.isExpiringSoon(
            unit('C', expiresAt: now.subtract(const Duration(days: 1))), now),
        isFalse,
        reason: 'an expired unit has expired, it is not expiring',
      );
    });

    test('a thawed plasma unit is expiring however far off its frozen date is',
        () {
      final thawed = unit(
        'FFP',
        component: BloodComponent.ffp,
        expiresAt: now.add(const Duration(days: 300)),
        thawedAt: now.subtract(const Duration(hours: 2)),
      );
      expect(BloodStock.isExpiringSoon(thawed, now), isTrue);
    });
  });

  group('filtering', () {
    final units = [
      unit('AVAIL'),
      unit('QUAR', status: BloodUnitStatus.quarantine),
      unit('HELD', status: BloodUnitStatus.crossmatched, reservedFor: 'p1'),
      unit('GONE', status: BloodUnitStatus.discarded),
      unit('SOON', expiresAt: now.add(const Duration(days: 3))),
    ];

    List<String> forFilter(BloodStockFilter f) =>
        numbers(BloodStock.apply(units, filter: f, now: now));

    test('each chip keeps its own', () {
      expect(forFilter(BloodStockFilter.available), ['SOON', 'AVAIL']);
      expect(forFilter(BloodStockFilter.quarantine), ['QUAR']);
      expect(forFilter(BloodStockFilter.held), ['HELD']);
      expect(forFilter(BloodStockFilter.discarded), ['GONE']);
      expect(forFilter(BloodStockFilter.expiringSoon), ['SOON']);
      expect(forFilter(BloodStockFilter.all), hasLength(5));
    });

    test('soonest use-by leads, so the next unit to use is at the top', () {
      expect(forFilter(BloodStockFilter.available).first, 'SOON');
    });

    test('counts match what each chip would show', () {
      final counts = BloodStock.counts(units, now: now);
      expect(counts[BloodStockFilter.available], 2);
      expect(counts[BloodStockFilter.quarantine], 1);
      expect(counts[BloodStockFilter.held], 1);
      expect(counts[BloodStockFilter.discarded], 1);
      expect(counts[BloodStockFilter.all], 5);
    });

    test('search finds a unit by number, component or group', () {
      List<String> q(String query) => numbers(BloodStock.apply(units,
          filter: BloodStockFilter.all, query: query, now: now));
      expect(q('avail'), ['AVAIL']);
      expect(q('packed'), hasLength(5));
      expect(q('O−'), hasLength(5));
      // Typed rather than pasted: "O neg" finds an O-negative unit too.
      expect(q('o neg'), hasLength(5));
      expect(q('AB+'), isEmpty);
    });
  });

  group('BloodBankPortalTab', () {
    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('shows the shelf, lists units, and filters them',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      late String availableId;
      late String quarantinedId;
      await tester.runAsync(() async {
        availableId = await db.receiveBloodUnit(
          donationNumber: 'D-100',
          component: BloodComponent.prbc,
          abo: AboGroup.o,
          rh: RhD.negative,
          volumeMl: 280,
        );
        quarantinedId = await db.receiveBloodUnit(
          donationNumber: 'D-200',
          component: BloodComponent.prbc,
          abo: AboGroup.a,
          rh: RhD.positive,
          volumeMl: 280,
        );
        // Only the first passes screening, so only it reaches the shelf.
        await db.recordBloodUnitScreening(availableId, {
          for (final a in BloodScreeningAssay.values)
            a: const BloodScreening(result: ScreeningResult.nonReactive),
        });
      });

      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: BloodBankPortalTab()),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Blood Bank'), findsOneWidget);

      // Two shelf lines: one per group, with the screened one available.
      expect(find.byKey(const Key('shelf-prbc-o-negative')), findsOneWidget);
      expect(find.byKey(const Key('shelf-prbc-a-positive')), findsOneWidget);

      // The default filter is what can actually be given.
      expect(find.byKey(Key('unit-$availableId')), findsOneWidget);
      expect(find.byKey(Key('unit-$quarantinedId')), findsNothing);

      // The quarantine chip finds the one still waiting on its panel.
      await tester.tap(find.byKey(const Key('blood-filter-quarantine')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('unit-$quarantinedId')), findsOneWidget);
      expect(find.byKey(Key('unit-$availableId')), findsNothing);
    });

    testWidgets('sweeps units that timed out, when the blood bank is opened',
        (tester) async {
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      await tester.runAsync(() async {
        // A unit cannot be booked in already expired (the test below), so
        // this one is given a second to live and then allowed to time out -
        // which is exactly the overnight case the sweep exists for.
        await db.receiveBloodUnit(
          donationNumber: 'D-STALE',
          component: BloodComponent.wholeBlood,
          abo: AboGroup.o,
          rh: RhD.negative,
          volumeMl: 450,
          isFresh: true,
          collectedAt: DateTime.now().subtract(const Duration(hours: 23)),
          expiresAt: DateTime.now().add(const Duration(seconds: 1)),
        );
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      });

      final ctrl = Get.put(BloodBankController(db: db));
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: BloodBankPortalTab()),
      ));
      await tester.pumpAndSettle();

      expect(ctrl.lastSweepCount.value, 1);
      final swept = ctrl.units.firstWhere((u) => u.donationNumber == 'D-STALE');
      expect(swept.status, BloodUnitStatus.discarded);
      expect(swept.discardReason, 'expired');
    });

    testWidgets('a unit that is already out of date is never booked in',
        (tester) async {
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      await tester.runAsync(() async {
        await expectLater(
          db.receiveBloodUnit(
            donationNumber: 'D-DEAD',
            component: BloodComponent.prbc,
            abo: AboGroup.o,
            rh: RhD.negative,
            volumeMl: 280,
            expiresAt: DateTime.now().subtract(const Duration(days: 1)),
          ),
          throwsA(isA<StateError>()),
        );
      });
    });
  });
}
