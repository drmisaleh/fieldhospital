import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/data/models/fluid_mar.dart';
import 'package:icrc_fieldhospital/data/models/fluid_posting.dart';
import 'package:icrc_fieldhospital/data/models/fluid_record.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/fluid_mar_section.dart';

final _t0 = DateTime(2026, 9, 11, 8);

MedicationOrder _saline({String id = 'o1', MedicationInfusionState? state}) {
  return FluidOrderDraft(
    purpose: FluidPurpose.maintenance,
    product: FluidFormulary.byName('0.9% Sodium Chloride'),
    volumeMl: 1000,
    rateMlPerHr: 100,
  )
      .toOrder(id: id, patientId: 'p', encounterId: 'e', planId: 'plan', startAt: _t0)
      .copyWith(status: MedicationOrderStatus.active, infusionState: state);
}

MedicationOrder _bolus({String id = 'b1', int? repeats}) {
  return FluidOrderDraft(
    purpose: FluidPurpose.bolus,
    product: FluidFormulary.byName('0.9% Sodium Chloride'),
    volumeMl: 500,
    durationMinutes: 30,
    maxRepeats: repeats,
  ).toOrder(id: id, patientId: 'p', encounterId: 'e', planId: 'plan', startAt: _t0);
}

MedicationAdministrationRecord _mar(String orderId, DateTime at, {String? event, double? volume}) {
  return MedicationAdministrationRecord(
    id: 'm${at.millisecondsSinceEpoch}$event',
    medicationOrderId: orderId,
    patientId: 'p',
    encounterId: 'e',
    administeredTime: at,
    doseGiven: '500',
    administeredDoseUnit: 'mL',
    routeUsed: 'IV',
    status: AdministrationStatus.given,
    createdAt: at,
    eventType: event,
    volumeMl: volume,
  );
}

void main() {
  group('BagProgress', () {
    test('counts the current bag from when it went up, and when it will run out', () {
      final order = _saline(
        state: MedicationInfusionState(
          status: 'running',
          rateMlPerHr: 100,
          runningSince: _t0,
          totalVolumeInfusedMl: 1200,
          bagVolumeMl: 1000,
          bagStartedTotalMl: 1200,
        ),
      );
      final bag = BagProgress.of(order, _t0.add(const Duration(hours: 2)))!;
      expect(bag.infusedMl, closeTo(200, 1e-6));
      expect(bag.remainingMl, closeTo(800, 1e-6));
      expect(bag.emptyAt, _t0.add(const Duration(hours: 10)));
      expect(bag.isDueSoon(_t0.add(const Duration(hours: 2))), isFalse);
      expect(bag.isDueSoon(_t0.add(const Duration(hours: 9, minutes: 45))), isTrue);
      expect(BagProgress.of(order, _t0.add(const Duration(hours: 11)))!.isEmpty, isTrue);
    });

    test('is unknown for an infusion started before bags were tracked', () {
      final order = _saline(
        state: MedicationInfusionState(status: 'running', rateMlPerHr: 100, runningSince: _t0),
      );
      expect(BagProgress.of(order, _t0.add(const Duration(hours: 1))), isNull);
    });
  });

  group('BolusProgress', () {
    test('a start is not a dose; each completion is, up to the repeats allowed', () {
      final order = _bolus(repeats: 1);
      expect(BolusProgress.isBolusOrder(order), isTrue);
      final started = _mar('b1', _t0, event: BolusProgress.startEvent);
      final done = _mar('b1', _t0.add(const Duration(minutes: 30)), event: BolusProgress.completeEvent, volume: 480);

      var p = BolusProgress.of(order, [started]);
      expect(p.isRunning, isTrue);
      expect(p.completed, 0);

      p = BolusProgress.of(order, [started, done]);
      expect(p.isRunning, isFalse);
      expect(p.canStart, isTrue);
      expect(p.repeatsLeft, 1);
      expect(MedicationSchedulerService.checkAndCompleteOrderCourse(order, const [], [started]), isFalse);
      expect(MedicationSchedulerService.checkAndCompleteOrderCourse(order, const [], [started, done]), isFalse);

      final again = _mar('b1', _t0.add(const Duration(hours: 1)), event: BolusProgress.startEvent);
      final doneAgain =
          _mar('b1', _t0.add(const Duration(hours: 1, minutes: 30)), event: BolusProgress.completeEvent, volume: 500);
      expect(
        MedicationSchedulerService.checkAndCompleteOrderCourse(order, const [], [started, done, again, doneAgain]),
        isTrue,
      );
    });

    test('with no repeats, the order ends when the bolus is completed', () {
      final order = _bolus();
      final started = _mar('b1', _t0, event: BolusProgress.startEvent);
      final done = _mar('b1', _t0.add(const Duration(minutes: 30)), event: BolusProgress.completeEvent, volume: 500);
      expect(MedicationSchedulerService.checkAndCompleteOrderCourse(order, const [], [started]), isFalse);
      expect(MedicationSchedulerService.checkAndCompleteOrderCourse(order, const [], [started, done]), isTrue);
    });

    test('a start puts no volume in the balance; the completion puts in what was given', () {
      final order = _bolus();
      expect(FluidPosting.discreteVolumeMl(order, _mar('b1', _t0, event: BolusProgress.startEvent)), isNull);
      expect(
        FluidPosting.discreteVolumeMl(
            order, _mar('b1', _t0, event: BolusProgress.completeEvent, volume: 450)),
        450,
      );
    });
  });

  group('The controller and the mock', () {
    setUp(Get.reset);

    Future<(MockDatabaseService, MedicationController)> setUpController() async {
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'p', encounterId: 'e');
      return (db, medCtrl);
    }

    Future<MedicationOrder> reload(MockDatabaseService db, String id) async =>
        (await db.getMedicationOrdersForEncounterOnce('e')).firstWhere((o) => o.id == id);

    test('an infusion knows its bag from the start, and a bag change starts a new one', () async {
      final (db, medCtrl) = await setUpController();
      final id = await medCtrl.prescribeMedication(_saline(id: ''));
      final t0 = DateTime.now().subtract(const Duration(hours: 6));
      Future<void> event(String type, Duration at, {double? bag}) =>
          medCtrl.recordContinuousInfusionAction(
            medicationOrderId: id,
            patientId: 'p',
            encounterId: 'e',
            actionType: type,
            rate: '100 mL/hr',
            bagVolumeMl: bag,
            actionTime: t0.add(at),
          );

      await event('start', Duration.zero);
      var state = (await reload(db, id)).infusionState!;
      expect(state.bagVolumeMl, 1000);
      expect(state.bagStartedTotalMl, 0);

      await event('titrate', const Duration(hours: 1));
      state = (await reload(db, id)).infusionState!;
      expect(state.bagVolumeMl, 1000, reason: 'a titration keeps the bag');
      expect(state.bagStartedTotalMl, 0);

      db.accrueRunningInfusions(t0.add(const Duration(hours: 2)));
      state = (await reload(db, id)).infusionState!;
      expect(state.bagVolumeMl, 1000, reason: 'the hourly count keeps the bag');

      await event('changeBag', const Duration(hours: 5), bag: 500);
      state = (await reload(db, id)).infusionState!;
      expect(state.bagVolumeMl, 500);
      expect(state.bagStartedTotalMl, closeTo(500, 1e-6));
      expect(state.bagInfusedAt(t0.add(const Duration(hours: 6))), closeTo(100, 1e-6));
    });

    test('a bolus is started, then completed; only the completion reaches the balance', () async {
      final (db, medCtrl) = await setUpController();
      final id = await medCtrl.prescribeMedication(_bolus(id: ''));
      var order = await reload(db, id);

      await medCtrl.startBolus(order: order);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      order = await reload(db, id);
      expect(order.status, MedicationOrderStatus.active, reason: 'a started bolus is not finished');
      expect(await db.getFluidRecordsForEncounterStream('e').first, isEmpty);

      await medCtrl.completeBolus(order: order, volumeMl: 480, reassessment: 'Response: improved');
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final records = await db.getFluidRecordsForEncounterStream('e').first;
      expect(records.single.volume, 480);
      expect(records.single.category, FluidCategory.ivFluid);
      expect((await reload(db, id)).status, MedicationOrderStatus.completed);
    });
  });

  group('FluidMarSection', () {
    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))));
      await tester.pumpAndSettle();
    }

    testWidgets('prompts a bag change before the bag runs out', (tester) async {
      MedicationOrder? changed;
      final order = _saline(
        state: MedicationInfusionState(
          status: 'running',
          rateMlPerHr: 100,
          runningSince: _t0,
          totalVolumeInfusedMl: 0,
          bagVolumeMl: 1000,
          bagStartedTotalMl: 0,
        ),
      );
      await pump(
        tester,
        FluidMarSection(
          orders: [order],
          administrations: const [],
          now: _t0.add(const Duration(hours: 9, minutes: 40)),
          onChangeBag: (o) => changed = o,
          onStartBolus: (_) {},
          onCompleteBolus: (_) {},
        ),
      );
      expect(find.textContaining('Bag due about 18:00'), findsOneWidget);
      expect(find.text('Maintenance Fluid'), findsOneWidget);
      await tester.tap(find.text('Change bag'));
      expect(changed?.id, 'o1');
    });

    testWidgets('a running bolus offers to record it completed', (tester) async {
      MedicationOrder? completed;
      final order = _bolus();
      await pump(
        tester,
        FluidMarSection(
          orders: [order],
          administrations: [_mar('b1', _t0, event: BolusProgress.startEvent)],
          now: _t0.add(const Duration(minutes: 20)),
          onChangeBag: (_) {},
          onStartBolus: (_) {},
          onCompleteBolus: (o) => completed = o,
        ),
      );
      expect(find.textContaining('Running 20min'), findsOneWidget);
      await tester.tap(find.text('Record completed'));
      expect(completed?.id, 'b1');
    });

    testWidgets('the completion dialog records the volume and the reassessment', (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final results = <BolusCompletion?>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async => results.add(await showDialog<BolusCompletion>(
                context: context,
                builder: (_) => BolusCompleteDialog(order: _bolus()),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Record'));
      await tester.pumpAndSettle();
      expect(find.text('Record the response to the bolus.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('bolus-volume')), '450');
      await tester.tap(find.text('Improved'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record'));
      await tester.pumpAndSettle();
      expect(results.single!.volumeMl, 450);
      expect(results.single!.reassessment, startsWith('Response: improved'));
    });
  });
}
