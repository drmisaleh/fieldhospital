import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/fluid_mar_section.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/data/models/fluid_therapy.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';

void main() {
  Future<void> pumpMar(
    WidgetTester tester,
    MedicationOrder order,
    DateTime at,
  ) async {
    tester.view.physicalSize = const Size(1100, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: FluidMarSection(
            orders: [order],
            administrations: const [],
            onChangeBag: (_) {},
            onStartBolus: (_) {},
            onCompleteBolus: (_) {},
            now: at,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  final burnTime = DateTime.utc(2026, 9, 20, 8);
  final eightHours = burnTime.add(const Duration(hours: 8));
  final dayEnd = burnTime.add(const Duration(hours: 24));

  BurnResuscitation burnAt(DateTime now) => FluidCalc.parkland(
        weightKg: 70,
        tbsaPercent: 30,
        burnTime: burnTime,
        asOf: now,
      );

  BurnPhaseChange? due({
    required Duration since,
    Duration? rateSetSince,
  }) {
    final now = burnTime.add(since);
    return BurnSchedule.dueChange(
      burnTime: burnTime,
      now: now,
      rateSetAt: rateSetSince == null ? null : burnTime.add(rateSetSince),
      runningRateMlPerHr: 525,
      burn: burnAt(now),
    );
  }

  group('boundaries', () {
    test('the phases turn over at 8 and 24 hours from the burn', () {
      expect(BurnSchedule.firstPhaseEnd(burnTime), eightHours);
      expect(BurnSchedule.windowEnd(burnTime), dayEnd);
      expect(BurnSchedule.boundaries(burnTime), [eightHours, dayEnd]);
    });
  });

  group('when a change falls due', () {
    test('nothing is due inside the first phase', () {
      expect(due(since: const Duration(hours: 1)), isNull);
      expect(due(since: const Duration(hours: 7, minutes: 59)), isNull);
    });

    test('the step down falls due at the eight-hour mark', () {
      final change = due(since: const Duration(hours: 8));
      expect(change, isNotNull);
      expect(change!.at, eightHours);
      expect(change.phase, 'Second phase (8-24h)');
      expect(change.indicatedRateMlPerHr, closeTo(8400 / 16, 0.01));
      expect(change.runningRateMlPerHr, 525);
      expect(change.windowClosed, isFalse);
    });

    test('a rate set after the boundary has already answered it', () {
      // The nurse stepped it down — or titrated to something else entirely,
      // which is equally an answer. Either way it is not outstanding.
      expect(
        due(
          since: const Duration(hours: 10),
          rateSetSince: const Duration(hours: 9),
        ),
        isNull,
      );
    });

    test('a rate set before the boundary has not', () {
      final change = due(
        since: const Duration(hours: 10),
        rateSetSince: const Duration(hours: 2),
      );
      expect(change, isNotNull);
      expect(change!.at, eightHours);
    });

    test('past 24 hours the formula stops having an answer', () {
      final change = due(since: const Duration(hours: 25));
      expect(change, isNotNull);
      expect(change!.at, dayEnd);
      expect(change.phase, 'Past 24 hours');
      expect(change.indicatedRateMlPerHr, isNull);
      expect(change.windowClosed, isTrue);
    });

    test('the later boundary wins when both have passed unanswered', () {
      final change = due(
        since: const Duration(hours: 30),
        rateSetSince: const Duration(hours: 1),
      );
      expect(change!.at, dayEnd);
    });

    test('the 24-hour review still falls due after the 8-hour one was met',
        () {
      final change = due(
        since: const Duration(hours: 25),
        rateSetSince: const Duration(hours: 9),
      );
      expect(change, isNotNull);
      expect(change!.at, dayEnd);
    });
  });

  group('reading it off a running order', () {
    MedicationOrder order({
      String status = 'running',
      Duration rateSetSince = const Duration(hours: 1),
      FluidPurpose purpose = FluidPurpose.burnResuscitation,
      double? tbsa = 30,
      DateTime? when,
      double? weight = 70,
      double infusedMl = 0,
    }) {
      final draft = FluidOrderDraft(
        purpose: purpose,
        product: FluidFormulary.forPurpose(purpose).firstOrNull,
        weightKg: weight,
        tbsaPercent: tbsa,
        burnTime: when ?? burnTime,
      );
      final built = draft.toOrder(
        id: 'o1',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'pl1',
        startAt: burnTime,
      );
      return built.copyWith(
        infusionState: MedicationInfusionState(
          status: status,
          rateMlPerHr: 525,
          runningSince: burnTime.add(rateSetSince),
          accruedUntil: burnTime.add(rateSetSince),
          totalVolumeInfusedMl: infusedMl,
          // Bag state, without which the order does not reach the fluid MAR
          // at all and there is nowhere to put the notice.
          bagVolumeMl: 1000,
          bagStartedTotalMl: infusedMl,
          bagStartedAt: burnTime.add(rateSetSince),
        ),
      );
    }

    test('a running burn order past the boundary reports the change', () {
      // The pump delivered the first half; the rest is due over the 15 hours
      // that remain of the 24.
      final change = BurnSchedule.forOrder(
        order(infusedMl: 4200),
        burnTime.add(const Duration(hours: 9)),
      );
      expect(change, isNotNull);
      expect(change!.indicatedRateMlPerHr, closeTo(4200 / 15, 0.01));
    });

    test('what the pump already delivered is deducted', () {
      // Without this the formula would ask for the whole 8400 again at hour
      // nine, having forgotten the first half went in through this infusion.
      final ignorant = BurnSchedule.forOrder(
          order(), burnTime.add(const Duration(hours: 9)));
      final informed = BurnSchedule.forOrder(order(infusedMl: 4200),
          burnTime.add(const Duration(hours: 9)));
      expect(ignorant!.indicatedRateMlPerHr, closeTo(8400 / 15, 0.01));
      expect(informed!.indicatedRateMlPerHr,
          lessThan(ignorant.indicatedRateMlPerHr!));
    });

    test('a paused order is not chased', () {
      expect(
        BurnSchedule.forOrder(
            order(status: 'paused'), burnTime.add(const Duration(hours: 9))),
        isNull,
      );
    });

    test('a non-burn order is not chased', () {
      expect(
        BurnSchedule.forOrder(order(purpose: FluidPurpose.maintenance),
            burnTime.add(const Duration(hours: 9))),
        isNull,
      );
    });

    test('an order missing the formula inputs is not chased', () {
      expect(
        BurnSchedule.forOrder(
            order(tbsa: null), burnTime.add(const Duration(hours: 9))),
        isNull,
      );
      expect(
        BurnSchedule.forOrder(
            order(weight: null), burnTime.add(const Duration(hours: 9))),
        isNull,
      );
    });

    test('nothing is due before the first boundary', () {
      expect(
        BurnSchedule.forOrder(
            order(), burnTime.add(const Duration(hours: 3))),
        isNull,
      );
    });

    testWidgets('the running order shows the step on the fluid MAR',
        (tester) async {
      await pumpMar(tester, order(infusedMl: 4200),
          burnTime.add(const Duration(hours: 9)));

      expect(find.byKey(const ValueKey('burn-phase-o1')), findsOneWidget);
      expect(find.textContaining('first 8 hours ended'), findsOneWidget);
      expect(find.textContaining('Parkland indicates'), findsOneWidget);
      expect(find.textContaining('Titrate to urine output'), findsOneWidget);
    });

    testWidgets('and says so differently once the window has closed',
        (tester) async {
      await pumpMar(tester, order(infusedMl: 8400),
          burnTime.add(const Duration(hours: 25)));

      expect(find.textContaining('Parkland no longer applies'), findsOneWidget);
    });

    testWidgets('nothing is shown while the first phase is still running',
        (tester) async {
      await pumpMar(tester, order(), burnTime.add(const Duration(hours: 3)));
      expect(find.byKey(const ValueKey('burn-phase-o1')), findsNothing);
    });

    testWidgets('the rate is never changed for them', (tester) async {
      // The banner informs; it must not touch the pump. A rate that moved on
      // its own would overwrite a deliberate titration and land on the
      // administration record with nobody's name against it.
      final running = order(infusedMl: 4200);
      await pumpMar(tester, running, burnTime.add(const Duration(hours: 9)));
      expect(running.infusionState!.rateMlPerHr, 525);
    });
  });
}
