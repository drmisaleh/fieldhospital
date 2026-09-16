import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/blood_donor.dart';
import 'package:icrc_fieldhospital/data/models/blood_unit.dart';
import 'package:icrc_fieldhospital/data/models/fluid_therapy.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/bloodbank/widgets/donor_panel.dart';

// The walking panel. Eligibility is derived rather than stored, because a
// flag saying "eligible" is wrong the moment a clock ticks past it - so these
// are mostly about the clock.

final DateTime now = DateTime(2026, 9, 16, 12);

BloodDonor donor(
  String name, {
  AboGroup abo = AboGroup.o,
  RhD rh = RhD.negative,
  DateTime? lastDonated,
  bool deferred = false,
  String? reason,
  DateTime? until,
}) =>
    BloodDonor(
      id: name,
      name: name,
      abo: abo,
      rh: rh,
      lastDonatedAt: lastDonated,
      isDeferred: deferred,
      deferralReason: reason,
      deferredUntil: until,
    );

void main() {
  group('retention', () {
    // A unit's history is only answerable while every link survives, so
    // nothing in the chain is deletable and the period is stated once rather
    // than assumed. This reads the migration because the rule lives there -
    // Dart has no delete path to test.
    final sql = File(
      'supabase/migrations/20260917200000_blood_traceability_retention.sql',
    ).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');

    test('is thirty years, said once', () {
      final match = RegExp(
        r"function public\.blood_traceability_retention\(\).*?interval '(\d+) years'",
      ).firstMatch(sql);
      expect(match, isNotNull,
          reason: 'blood_traceability_retention() no longer states a period');
      expect(int.parse(match!.group(1)!), 30);
    });

    test('every link of the chain refuses to be deleted', () {
      // Donors and donations were deletable until this migration; the ledger
      // and the crossmatches already were not.
      for (final table in ['blood_donors', 'blood_donations', 'blood_units']) {
        expect(sql, contains('before delete on public.$table'),
            reason: '$table can still be deleted, and the lookback chain '
                'breaks silently when it is');
      }
    });

    test('and a delete is refused by policy before it reaches the trigger', () {
      // `for all` covered delete too. It is dropped and replaced by an
      // insert policy and an update policy, with no delete policy at all.
      for (final table in ['blood_donors', 'blood_donations']) {
        expect(sql, contains('drop policy if exists ${table}_write'));
        expect(sql, contains('create policy ${table}_insert on public.$table'));
        expect(sql, contains('create policy ${table}_update on public.$table'));
        expect(sql, isNot(contains('create policy ${table}_write')),
            reason: 'the catch-all policy must not come back');
        expect(sql, isNot(contains('create policy ${table}_delete')),
            reason: 'there is no legitimate delete');
      }
    });
  });

  group('the donation interval', () {
    // 90 days, settled deliberately and the same for every donor. The number
    // lives in two places because the server decides eligibility and the
    // panel has to show the same answer before asking; if they drift, the
    // screen offers a donor the server will refuse, or hides one it would
    // accept. Nothing else in the suite would notice.
    test('is the same number the server works to', () {
      final sql = File(
        'supabase/migrations/20260916900000_blood_donors_and_traceability.sql',
      ).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');

      final match = RegExp(
        r"function public\.blood_donation_interval\(\).*?interval '(\d+) days'",
      ).firstMatch(sql);

      expect(match, isNotNull,
          reason: 'blood_donation_interval() is no longer where this looks, '
              'or no longer states a day count');
      expect(int.parse(match!.group(1)!), bloodDonationInterval.inDays);
    });

    test('is 90 days, for every donor', () {
      expect(bloodDonationInterval, const Duration(days: 90));
    });
  });

  group('eligibility', () {
    test('someone who has never given can give', () {
      expect(donor('New').eligibleAt(now), isTrue);
      expect(donor('New').nextEligibleAt, isNull);
    });

    test('90 days must have passed, and the boundary counts as passed', () {
      expect(
        donor('Just',
                lastDonated: now.subtract(bloodDonationInterval))
            .eligibleAt(now),
        isTrue,
      );
      expect(
        donor('Nearly',
                lastDonated: now
                    .subtract(bloodDonationInterval)
                    .add(const Duration(days: 1)))
            .eligibleAt(now),
        isFalse,
      );
    });

    test('a permanent deferral never lapses', () {
      final d = donor('Permanent', deferred: true, reason: 'Hepatitis B');
      expect(d.eligibleAt(now), isFalse);
      expect(d.eligibleAt(now.add(const Duration(days: 3650))), isFalse);
      expect(d.ineligibilityAt(now), contains('permanent'));
    });

    test('a dated deferral lapses on its own', () {
      final d = donor('Temporary',
          deferred: true,
          reason: 'Low haemoglobin',
          until: now.add(const Duration(days: 30)));
      expect(d.eligibleAt(now), isFalse);
      expect(d.eligibleAt(now.add(const Duration(days: 31))), isTrue,
          reason: 'nobody has to remember to clear it');
    });

    test('says why, when it cannot say yes', () {
      expect(donor('Fine').ineligibilityAt(now), isNull);
      expect(
        donor('Recent', lastDonated: now.subtract(const Duration(days: 10)))
            .ineligibilityAt(now),
        contains('eligible from'),
      );
    });
  });

  group('who to call', () {
    final panel = [
      donor('Oneg'),
      donor('Opos', rh: RhD.positive),
      donor('Aneg', abo: AboGroup.a),
      donor('Bpos', abo: AboGroup.b, rh: RhD.positive),
      donor('Resting', lastDonated: now.subtract(const Duration(days: 5))),
      donor('Barred', deferred: true, reason: 'Malaria'),
    ];

    List<String> callFor(AboGroup abo, RhD rh) => [
          for (final d in DonorCallOut.forRedCells(panel,
              recipientAbo: abo, recipientRh: rh, now: now))
            d.name,
        ];

    test('an A negative patient can take A negative and O, negative only', () {
      expect(callFor(AboGroup.a, RhD.negative), ['Aneg', 'Oneg']);
    });

    test('an AB positive patient can take almost anyone', () {
      expect(callFor(AboGroup.ab, RhD.positive),
          containsAll(['Aneg', 'Bpos', 'Opos', 'Oneg']));
    });

    test('the universal donor is offered last, not first', () {
      // Worth keeping for the patient whose group nobody knows yet.
      expect(callFor(AboGroup.a, RhD.negative).last, 'Oneg');
    });

    test('an RhD negative patient is never offered an RhD positive donor', () {
      // No override path in a call-out: if there is time to telephone, there
      // is time to telephone the right person.
      expect(callFor(AboGroup.o, RhD.negative), ['Oneg']);
      expect(callFor(AboGroup.a, RhD.negative), ['Aneg', 'Oneg']);
    });

    test('an RhD positive patient may have either', () {
      expect(callFor(AboGroup.o, RhD.positive), ['Opos', 'Oneg']);
    });

    test('nobody resting or deferred is ever called', () {
      for (final abo in AboGroup.values) {
        for (final rh in RhD.values) {
          expect(callFor(abo, rh), isNot(contains('Resting')));
          expect(callFor(abo, rh), isNot(contains('Barred')));
        }
      }
    });

    test('the board groups only who could actually come', () {
      final board = DonorCallOut.byGroup(panel, now: now);
      expect(board['O−']?.map((d) => d.name), ['Oneg']);
      expect(board['O+']?.map((d) => d.name), ['Opos']);
      expect(board.values.expand((l) => l).map((d) => d.name),
          isNot(contains('Resting')));
    });
  });

  group('through the service', () {
    late MockDatabaseService db;

    setUp(() => db = MockDatabaseService());

    test('a donation moves the donor out of the panel until it lapses',
        () async {
      final id = await db.saveBloodDonor(donor('Panel'));
      var panel = await db.getBloodDonorsStream().first;
      expect(panel.single.eligibleAt(DateTime.now()), isTrue);

      await db.recordBloodDonation(donorId: id, volumeMl: 450);
      panel = await db.getBloodDonorsStream().first;
      expect(panel.single.eligibleAt(DateTime.now()), isFalse);
      expect(panel.single.lastDonatedAt, isNotNull);
    });

    test('a deferral without a reason is refused', () async {
      expect(
        db.saveBloodDonor(donor('Vague', deferred: true)),
        throwsA(isA<StateError>()),
      );
    });

    test('lookback finds everyone who had blood from this donor', () async {
      final patientId = await db.addPatient(Patient(
        id: 'p',
        name: 'Recipient',
        dateOfBirth: DateTime(1970, 1, 1),
        nationalId: 'R1',
        gender: Gender.male,
        phoneNumbers: const [],
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ));
      final donorId = await db.saveBloodDonor(donor('Source'));
      final unitId = await db.receiveBloodUnit(
        donationNumber: 'D-1',
        component: BloodComponent.prbc,
        abo: AboGroup.o,
        rh: RhD.negative,
        volumeMl: 280,
      );
      await db.recordBloodUnitScreening(unitId, {
        for (final a in BloodScreeningAssay.values)
          a: const BloodScreening(result: ScreeningResult.nonReactive),
      });
      await db.recordBloodDonation(donorId: donorId, bloodUnitIds: [unitId]);

      // Nothing yet: the unit is on the shelf, not in anybody.
      expect(await db.bloodLookbackRecipients(donorId), isEmpty);

      await db.emergencyRelease(
        patientId: patientId,
        component: BloodComponent.prbc,
        count: 1,
        reason: 'Haemorrhage',
      );
      final hits = await db.bloodLookbackRecipients(donorId);
      expect(hits, hasLength(1));
      expect(hits.single.patientName, 'Recipient');
      expect(hits.single.donationNumber, 'D-1');
    });
  });

  group('the panel on screen', () {
    setUp(Get.reset);
    tearDown(Get.reset);

    Future<void> show(WidgetTester tester, List<BloodDonor> panel) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DonorPanel(donors: panel, onSaid: (_, {bool isError = false}) {}),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('says who is available and who is not, and why', (tester) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.put<DatabaseService>(MockDatabaseService());

      await show(tester, [
        donor('Ready'),
        donor('Resting',
            lastDonated: DateTime.now().subtract(const Duration(days: 10))),
        donor('Barred', deferred: true, reason: 'Hepatitis B'),
      ]);

      expect(find.textContaining('has not given before'), findsOneWidget);
      expect(find.textContaining('eligible from'), findsOneWidget);
      expect(find.textContaining('Hepatitis B (permanent)'), findsOneWidget);

      // Only the available donor is offered for a collection.
      expect(find.byKey(const Key('dp-collect-Ready')), findsOneWidget);
      expect(find.byKey(const Key('dp-collect-Resting')), findsNothing);
      expect(find.byKey(const Key('dp-collect-Barred')), findsNothing);
    });

    testWidgets('a call-out narrows to who could actually give', (tester) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.put<DatabaseService>(MockDatabaseService());

      await show(tester, [
        donor('Oneg'),
        donor('Apos', abo: AboGroup.a, rh: RhD.positive),
      ]);
      expect(find.byKey(const Key('dp-donor-Oneg')), findsOneWidget);
      expect(find.byKey(const Key('dp-donor-Apos')), findsOneWidget);

      // Calling for O negative: the A positive donor is no use.
      await tester.tap(find.byKey(const Key('dp-need-o-negative')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dp-donor-Oneg')), findsOneWidget);
      expect(find.byKey(const Key('dp-donor-Apos')), findsNothing);

      await tester.tap(find.byKey(const Key('dp-clear-need')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dp-donor-Apos')), findsOneWidget);
    });

    testWidgets('a call-out nobody can answer says so plainly', (tester) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.put<DatabaseService>(MockDatabaseService());

      await show(tester, [donor('Apos', abo: AboGroup.a, rh: RhD.positive)]);
      await tester.tap(find.byKey(const Key('dp-need-o-negative')));
      await tester.pumpAndSettle();
      expect(find.text('Nobody can be called for that group'), findsOneWidget);
      expect(find.textContaining('resting or deferred'), findsOneWidget);
    });

    testWidgets('a deferral without a reason is refused before it is saved',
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
                  context: context, builder: (_) => const DonorDialog()),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('dp-name')), 'New Donor');
      await tester.tap(find.byKey(const Key('dp-deferred')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dp-save')));
      await tester.pumpAndSettle();

      expect(find.text('Say why the donor is deferred.'), findsOneWidget);
      expect(await db.getBloodDonorsStream().first, isEmpty);
    });
  });
}
