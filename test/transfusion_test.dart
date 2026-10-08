import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/data/models/fluid_posting.dart';
import 'package:icrc_fieldhospital/data/models/fluid_record.dart';
import 'package:icrc_fieldhospital/data/models/blood_unit.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/transfusion.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/models/staff_credentials.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/fluid_mar_section.dart';

final _t0 = DateTime(2026, 9, 11, 8);

MedicationOrder _prbc({String id = 'b1', int units = 2, int maxMinutes = 180, String patientId = 'p'}) {
  return FluidOrderDraft(
    purpose: FluidPurpose.transfusion,
    blood: BloodProductDetails(
      component: BloodComponent.prbc,
      units: units,
      volumeMlPerUnit: 300,
      maxDurationMinutes: maxMinutes,
      indication: 'Hb 6 g/dL, bleeding',
      consentRecorded: true,
    ),
  )
      .toOrder(id: id, patientId: patientId, encounterId: 'e', planId: 'plan', startAt: _t0)
      .copyWith(status: MedicationOrderStatus.active);
}

MedicationAdministrationRecord _mar(
  String orderId,
  DateTime at,
  String event, {
  String? unit,
  String? bloodUnitId,
  double? volume,
  String? witness,
  String? by,
}) {
  return MedicationAdministrationRecord(
    id: 'm${at.millisecondsSinceEpoch}$event$unit',
    medicationOrderId: orderId,
    patientId: 'p',
    encounterId: 'e',
    administeredTime: at,
    administeredById: by,
    witnessId: witness,
    bloodUnitId: bloodUnitId,
    doseGiven: volume != null ? '$volume' : 'Unit started',
    administeredDoseUnit: volume != null ? 'mL' : '',
    routeUsed: 'IV',
    status: AdministrationStatus.given,
    createdAt: at,
    eventType: event,
    volumeMl: volume,
    bloodUnitNumber: unit,
  );
}

VitalEntry _vitals() => VitalEntry(
      id: '',
      patientId: '',
      encounterId: '',
      timestamp: DateTime.now(),
      bloodPressure: '118/76',
      heartRate: 84,
      temperature: 36.9,
    );

void main() {
  group('TransfusionProgress', () {
    test('pairs each unit with its end and its 15-minute check', () {
      final order = _prbc();
      expect(TransfusionProgress.isTransfusionOrder(order), isTrue);
      final startA = _mar('b1', _t0, TransfusionEvent.start, unit: 'A');
      final endA = _mar('b1', _t0.add(const Duration(minutes: 90)), TransfusionEvent.complete, unit: 'A', volume: 290);
      final startB = _mar('b1', _t0.add(const Duration(hours: 2)), TransfusionEvent.start, unit: 'B');
      final check = TransfusionObservation(
        id: 'o1',
        patientId: 'p',
        encounterId: 'e',
        medicationOrderId: 'b1',
        administrationId: startA.id,
        timepoint: TransfusionTimepoint.fifteenMinutes,
        observedAt: _t0.add(const Duration(minutes: 15)),
      );

      final p = TransfusionProgress.of(order, [startB, endA, startA], [check]);
      expect(p.units.map((u) => u.unitNumber), ['A', 'B']);
      expect(p.units.first.end, endA);
      expect(p.units.first.fifteenMinuteCheck, check);
      expect(p.running?.unitNumber, 'B');
      expect(p.done, 1);
      expect(p.canStart, isFalse, reason: 'one unit at a time');
      expect(p.isFinished, isFalse);
      expect(p.maxMinutes, 180);
    });

    test('the 15-minute check is due at 15, overdue after 20; a long unit is flagged', () {
      final order = _prbc();
      final unit = TransfusionProgress.of(order, [_mar('b1', _t0, TransfusionEvent.start, unit: 'A')]).running!;
      expect(unit.isCheckDue(_t0.add(const Duration(minutes: 14))), isFalse);
      expect(unit.isCheckDue(_t0.add(const Duration(minutes: 15))), isTrue);
      expect(unit.isCheckOverdue(_t0.add(const Duration(minutes: 20))), isFalse);
      expect(unit.isCheckOverdue(_t0.add(const Duration(minutes: 21))), isTrue);
      expect(unit.isOverTime(_t0.add(const Duration(minutes: 181)), 180), isTrue);
    });

    test('a reaction stops further units; the order ends when every unit is done', () {
      final order = _prbc();
      final a = _mar('b1', _t0, TransfusionEvent.start, unit: 'A');
      final stopped = _mar('b1', _t0.add(const Duration(minutes: 20)), TransfusionEvent.reaction, unit: 'A', volume: 60);
      final p = TransfusionProgress.of(order, [a, stopped]);
      expect(p.hadReaction, isTrue);
      expect(p.canStart, isFalse);

      final completeA = _mar('b1', _t0.add(const Duration(hours: 1)), TransfusionEvent.complete, unit: 'A', volume: 300);
      final b = _mar('b1', _t0.add(const Duration(hours: 2)), TransfusionEvent.start, unit: 'B');
      final bDone = _mar('b1', _t0.add(const Duration(hours: 3)), TransfusionEvent.complete, unit: 'B', volume: 300);
      expect(MedicationSchedulerService.checkAndCompleteOrderCourse(order, const [], [a]), isFalse);
      expect(MedicationSchedulerService.checkAndCompleteOrderCourse(order, const [], [a, completeA, b]), isFalse);
      expect(MedicationSchedulerService.checkAndCompleteOrderCourse(order, const [], [a, completeA, b, bDone]), isTrue);
    });

    test('a start posts nothing; a completion or a reaction posts what ran in', () {
      final order = _prbc();
      expect(FluidPosting.discreteVolumeMl(order, _mar('b1', _t0, TransfusionEvent.start, unit: 'A')), isNull);
      expect(FluidPosting.discreteVolumeMl(order, _mar('b1', _t0, TransfusionEvent.complete, unit: 'A', volume: 290)), 290);
      expect(FluidPosting.discreteVolumeMl(order, _mar('b1', _t0, TransfusionEvent.reaction, unit: 'A', volume: 60)), 60);
    });

    test('counts the units of each component given', () {
      final prbc = _prbc();
      final ffp = FluidOrderDraft(
        purpose: FluidPurpose.transfusion,
        blood: const BloodProductDetails(component: BloodComponent.ffp, units: 2, volumeMlPerUnit: 250),
      )
          .toOrder(id: 'f1', patientId: 'p', encounterId: 'e', planId: 'plan', startAt: _t0)
          .copyWith(status: MedicationOrderStatus.active);
      final tally = TransfusionProgress.unitsGiven([prbc, ffp], [
        _mar('b1', _t0, TransfusionEvent.start, unit: 'A'),
        _mar('b1', _t0.add(const Duration(hours: 1)), TransfusionEvent.complete, unit: 'A', volume: 300),
        _mar('f1', _t0, TransfusionEvent.start, unit: 'F1'),
        _mar('f1', _t0.add(const Duration(minutes: 30)), TransfusionEvent.complete, unit: 'F1', volume: 250),
        _mar('f1', _t0.add(const Duration(hours: 1)), TransfusionEvent.start, unit: 'F2'),
      ]);
      expect(tally, {BloodComponent.prbc: 1, BloodComponent.ffp: 1});
    });
  });

  group('Through the controller and the mock', () {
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

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 400));

    test('a unit cannot start without a second nurse and its number', () async {
      final (db, medCtrl) = await setUpController();
      final id = await medCtrl.prescribeMedication(_prbc(id: ''));
      final baseline = TransfusionObservation(
        id: '',
        patientId: 'p',
        encounterId: 'e',
        medicationOrderId: id,
        timepoint: TransfusionTimepoint.baseline,
        observedAt: DateTime.now(),
      );
      MedicationAdministrationRecord start(
              {String? witness, String? by, String? unit, String? bloodUnitId}) =>
          _mar(id, DateTime.now(), TransfusionEvent.start,
              unit: unit, bloodUnitId: bloodUnitId, witness: witness, by: by);

      // The bag is checked before the people: a typed number names nothing,
      // so there is nothing for two nurses to check against.
      await expectLater(
        db.recordTransfusionEvent(
            medicationOrderId: id, observation: baseline, administration: start(unit: 'A')),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('Scan or select the unit'))),
      );
      await expectLater(
        db.recordTransfusionEvent(
            medicationOrderId: id,
            observation: baseline,
            administration: start(unit: 'A', bloodUnitId: 'bu-1')),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('second nurse'))),
      );
      await expectLater(
        db.recordTransfusionEvent(
            medicationOrderId: id,
            observation: baseline,
            administration: start(unit: 'A', bloodUnitId: 'bu-1', witness: 'n1', by: 'n1')),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('another nurse'))),
      );
    });

    test('check, start, 15-minute check, complete: the volume posts once, and the order ends', () async {
      final (db, medCtrl) = await setUpController();
      final id = await medCtrl.prescribeMedication(_prbc(id: '', units: 1));
      var order = await reload(db, id);

      await medCtrl.startTransfusionUnit(
          order: order, unitNumber: 'U-1', bloodUnitId: 'bu-1', witnessId: 'n2', baseline: _vitals());
      await settle();
      expect(await db.getFluidRecordsForEncounterStream('e').first, isEmpty, reason: 'a start posts nothing');
      final unit = medCtrl.transfusionProgress(order).running!;
      expect(unit.unitNumber, 'U-1');
      expect(unit.start.witnessId, 'n2');

      await medCtrl.recordTransfusionCheck(order: order, unit: unit, vitals: _vitals());
      await settle();
      expect(medCtrl.transfusionProgress(order).running!.fifteenMinuteCheck, isNotNull);

      order = await reload(db, id);
      await medCtrl.completeTransfusionUnit(
          order: order, unit: medCtrl.transfusionProgress(order).running!, volumeMl: 290, vitals: _vitals());
      await Future<void>.delayed(const Duration(milliseconds: 800));

      final posted = await db.getFluidRecordsForEncounterStream('e').first;
      expect(posted.single.volume, 290);
      expect(posted.single.category, FluidCategory.bloodProduct);
      expect(posted.single.source, FluidRecordSource.transfusion);
      final observations = await db.getTransfusionObservationsForPatientStream('p').first;
      expect(observations.map((o) => o.timepoint), [
        TransfusionTimepoint.baseline,
        TransfusionTimepoint.fifteenMinutes,
        TransfusionTimepoint.completion,
      ]);
      expect(observations.every((o) => o.vitalsId != null && o.administrationId == unit.start.id), isTrue);
      expect((await db.getVitalsForEncounterStream('e').first).length, 3);
      expect((await reload(db, id)).status, MedicationOrderStatus.completed);
    });

    test('a reaction stops the unit, posts only what ran in, and holds the order', () async {
      final (db, medCtrl) = await setUpController();
      final id = await medCtrl.prescribeMedication(_prbc(id: ''));
      final order = await reload(db, id);
      await medCtrl.startTransfusionUnit(
          order: order, unitNumber: 'U-1', bloodUnitId: 'bu-1', witnessId: 'n2', baseline: _vitals());
      await settle();

      await medCtrl.stopTransfusionForReaction(
        order: order,
        unit: medCtrl.transfusionProgress(order).running!,
        reaction: const TransfusionReaction(type: TransfusionReactionType.febrile, symptoms: 'T 38.9, rigors'),
        volumeMl: 60,
        vitals: _vitals(),
      );
      await settle();

      expect((await db.getFluidRecordsForEncounterStream('e').first).single.volume, 60);
      final held = await reload(db, id);
      expect(held.status, MedicationOrderStatus.onHold);
      final reaction = (await db.getTransfusionObservationsForPatientStream('p').first).last;
      expect(reaction.timepoint, TransfusionTimepoint.reaction);
      expect(reaction.reaction!.type, TransfusionReactionType.febrile);
      await expectLater(
        medCtrl.startTransfusionUnit(
            order: held, unitNumber: 'U-2', bloodUnitId: 'bu-2', witnessId: 'n2', baseline: _vitals()),
        throwsStateError,
      );
    });
  });

  group('On the MAR', () {
    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(1400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))));
      await tester.pumpAndSettle();
    }

    testWidgets('a running unit shows an overdue check, the ratio, and a past reaction', (tester) async {
      TransfusionUnit? reacted;
      final order = _prbc();
      await pump(
        tester,
        FluidMarSection(
          orders: [order],
          administrations: [
            _mar('b1', _t0.subtract(const Duration(hours: 2)), TransfusionEvent.start, unit: 'U-0'),
            _mar('b1', _t0.subtract(const Duration(hours: 1)), TransfusionEvent.complete, unit: 'U-0', volume: 300),
            _mar('b1', _t0, TransfusionEvent.start, unit: 'U-1'),
          ],
          transfusionObservations: [
            TransfusionObservation(
              id: 'old',
              patientId: 'p',
              encounterId: 'earlier',
              medicationOrderId: 'old-order',
              timepoint: TransfusionTimepoint.reaction,
              observedAt: DateTime(2026, 3, 2, 14, 5),
              reaction: const TransfusionReaction(type: TransfusionReactionType.allergic),
            ),
          ],
          now: _t0.add(const Duration(minutes: 25)),
          onChangeBag: (o) {},
          onStartBolus: (o) {},
          onCompleteBolus: (o) {},
          onStartUnit: (o) {},
          onUnitCheck: (o, u) {},
          onCompleteUnit: (o, u) {},
          onReaction: (o, u) => reacted = u,
        ),
      );
      expect(find.textContaining('15-min check OVERDUE'), findsOneWidget);
      expect(find.textContaining('1 of 2 units given'), findsOneWidget);
      expect(find.text('Blood given: PRBC 1'), findsOneWidget);
      expect(find.textContaining('Previous transfusion reaction: Allergic'), findsOneWidget);
      await tester.tap(find.text('Reaction'));
      expect(reacted?.unitNumber, 'U-1');
    });

    testWidgets('the start dialog will not start a unit the blood bank has not issued',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(Get.reset);
      Get.put<DatabaseService>(MockDatabaseService());

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async => showDialog<TransfusionStart>(
                context: context,
                builder: (_) =>
                    TransfusionStartDialog(order: _prbc()),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Nothing has been issued for this patient, so there is nothing to
      // pick and nothing to start.
      expect(find.byKey(const Key('tx-no-units')), findsOneWidget);
      expect(find.byKey(const Key('tx-unit')), findsNothing);
      await tester.tap(find.text('Start unit'));
      await tester.pumpAndSettle();
      expect(find.text('Select the unit that was issued for this patient.'), findsOneWidget);
    });

    testWidgets('scanning the band and the bag is checked, not just accepted',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(Get.reset);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      Get.put(PatientController(PatientRepository(db)));

      late String patientId;
      await tester.runAsync(() async {
        patientId = await db.addPatient(Patient(
          id: 'seed',
          mrn: '10000038',
          name: 'Amal Haddad',
          dateOfBirth: DateTime(1970, 1, 1),
          nationalId: 'NAT-77',
          gender: Gender.male,
          phoneNumbers: const [],
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ));
        final unitId = await db.receiveBloodUnit(
          donationNumber: 'DIN-5500',
          component: BloodComponent.prbc,
          abo: AboGroup.o,
          rh: RhD.negative,
          volumeMl: 280,
        );
        await db.recordBloodUnitScreening(unitId, {
          for (final a in BloodScreeningAssay.values)
            a: const BloodScreening(result: ScreeningResult.nonReactive),
        });
        await db.recordCrossmatch(
          bloodUnitId: unitId,
          patientId: patientId,
          specimenId: 'XM-1',
          specimenCollectedAt: DateTime.now(),
          compatible: true,
        );
        await db.issueBloodUnit(bloodUnitId: unitId, patientId: patientId);
      });
      await tester.pump();

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showDialog<TransfusionStart>(
                context: context,
                builder: (_) => TransfusionStartDialog(
                    order: _prbc(patientId: patientId)),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // A band belonging to somebody else is refused, not shrugged off.
      await tester.enterText(
          find.byKey(const Key('scan-input-Patient wristband')), 'NAT-99');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.textContaining('not this patient'), findsOneWidget);

      // Another patient's record number is refused too.
      await tester.enterText(
          find.byKey(const Key('scan-input-Patient wristband')), '10000046');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.textContaining('not this patient'), findsOneWidget);

      // The printed band's barcode is the record number.
      await tester.enterText(
          find.byKey(const Key('scan-input-Patient wristband')), '10000038');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Wristband matches Amal Haddad'), findsOneWidget);

      // The right band names who it matched, and ticks the identity check the
      // nurse would otherwise be asserting by hand.
      await tester.enterText(
          find.byKey(const Key('scan-input-Patient wristband')), 'nat-77');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Wristband matches Amal Haddad'), findsOneWidget);
      final identityCheck = tester.widget<CheckboxListTile>(
          find.byKey(const Key('tx-check-0')));
      expect(identityCheck.value, isTrue);

      // A bag that was not issued for this patient is refused, and the
      // message says which one was.
      await tester.enterText(
          find.byKey(const Key('scan-input-Unit')), 'DIN-0000');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.textContaining('not a unit issued for this patient'),
          findsOneWidget);
      expect(find.textContaining('DIN-5500'), findsWidgets);

      // The right bag selects and verifies.
      await tester.enterText(
          find.byKey(const Key('scan-input-Unit')), 'din-5500');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tx-unit-verified')), findsOneWidget);
    });

    testWidgets("the second nurse's badge and PIN name them, and your own is refused",
        (tester) async {
      tester.view.physicalSize = const Size(1400, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(Get.reset);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = MockAuthService();
      Get.put<AuthService>(auth);
      late String myUid;
      await tester.runAsync(() async {
        myUid = (await auth.login('admin@icrc-hospital.org', 'pw')).uid;
      });
      db.debugWitnessBadges['B-0001'] =
          (userId: myUid, name: 'Me', pin: '1357', roleName: 'Admin', mayGive: true);
      db.debugWitnessBadges['B-0042'] =
          (userId: 'n2', name: 'Nurse Two', pin: '4826', roleName: 'Nurse', mayGive: true);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showDialog<TransfusionStart>(
                context: context,
                builder: (_) => TransfusionStartDialog(order: _prbc()),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Something that is not a badge at all.
      await _scanWitnessBadge(tester, 'DIN-5500');
      expect(find.text('That is not a staff badge.'), findsOneWidget);

      // Your own badge is not a second check, with your PIN or any other.
      await _scanWitnessBadge(tester, _badgeQr('B-0001'));
      await _enterWitnessPin(tester, '1357');
      expect(find.textContaining('your own badge'), findsOneWidget);

      // Someone else's badge needs their PIN, and a wrong one is said so.
      await _scanWitnessBadge(tester, _badgeQr('B-0042'));
      await _enterWitnessPin(tester, '1111');
      expect(find.textContaining('That PIN is not right'), findsOneWidget);
      expect(find.byKey(const Key('witness-confirmed')), findsNothing);
      await _enterWitnessPin(tester, '4826');
      expect(find.textContaining('Checked by Nurse Two · Nurse'), findsOneWidget);
      expect(find.text('Me'), findsNothing, reason: 'nobody was switched');
    });

    testWidgets('the start dialog verifies the issued unit, then takes the checks, a second nurse and vitals',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(Get.reset);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      db.debugWitnessBadges['B-0042'] =
          (userId: 'n2', name: 'Nurse Two', pin: '4826', roleName: 'Nurse', mayGive: true);

      late String patientId;
      late String donation;
      await tester.runAsync(() async {
        patientId = await db.addPatient(Patient(
          id: 'seed',
          name: 'Transfusion Patient',
          dateOfBirth: DateTime(1970, 1, 1),
          nationalId: 'TX-1',
          gender: Gender.male,
          phoneNumbers: const [],
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ));
        // O negative: giveable without a confirmed group, so this test is
        // about the dialog rather than about grouping.
        final unitId = await db.receiveBloodUnit(
          donationNumber: 'DIN-4471',
          component: BloodComponent.prbc,
          abo: AboGroup.o,
          rh: RhD.negative,
          volumeMl: 280,
        );
        await db.recordBloodUnitScreening(unitId, {
          for (final a in BloodScreeningAssay.values)
            a: const BloodScreening(result: ScreeningResult.nonReactive),
        });
        await db.recordCrossmatch(
          bloodUnitId: unitId,
          patientId: patientId,
          specimenId: 'XM-1',
          specimenCollectedAt: DateTime.now(),
          compatible: true,
        );
        await db.issueBloodUnit(bloodUnitId: unitId, patientId: patientId);
        donation = 'DIN-4471';
      });

      final results = <TransfusionStart?>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async => results.add(await showDialog<TransfusionStart>(
                context: context,
                builder: (_) => TransfusionStartDialog(
                    order: _prbc(patientId: patientId)),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // The one issued unit is selected for the nurse, and verified.
      expect(find.byKey(const Key('tx-unit')), findsOneWidget);
      expect(find.byKey(const Key('tx-unit-verified')), findsOneWidget);
      expect(find.textContaining(donation), findsWidgets);

      Future<void> start() async {
        await tester.tap(find.text('Start unit'));
        await tester.pumpAndSettle();
      }

      await start();
      expect(find.text('Both nurses must confirm every check.'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byKey(Key('tx-check-$i')));
      }
      await start();
      expect(find.text('The second nurse scans their badge and enters their PIN.'), findsOneWidget);
      await _scanWitnessBadge(tester, _badgeQr('B-0042'));
      await _enterWitnessPin(tester, '4826');
      await start();
      expect(find.text('Record blood pressure, heart rate and temperature.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('tx-bp')), '118/76');
      await tester.enterText(find.byKey(const Key('tx-hr')), '84');
      await tester.enterText(find.byKey(const Key('tx-temp')), '36.9');
      await start();

      final result = results.single!;
      expect(result.unitNumber, donation);
      expect(result.bloodUnitId, isNotEmpty,
          reason: 'the bag, not just what was typed');
      expect(result.witnessId, 'n2');
      expect(result.witnessAttestationId, isNotNull,
          reason: 'the database takes the witness from the check, not from the id');
      expect(result.baseline.heartRate, 84);
      expect(result.baseline.bloodPressure, '118/76');
    });
  });
}

/// What a staff badge's QR holds.
String _badgeQr(String badgeNo) =>
    QrBadgeCredential(badgeNo: badgeNo, token: 'tok${badgeNo.replaceAll('-', '')}abcdefghijklmnop').encode();

/// The witness's badge, read into the check.
Future<void> _scanWitnessBadge(WidgetTester tester, String value) async {
  final other = find.byKey(const Key('witness-other-badge'));
  if (other.evaluate().isNotEmpty) {
    await tester.tap(other);
    await tester.pumpAndSettle();
  }
  final field = find.byKey(const Key('scan-input-Witness badge'));
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

/// The witness's PIN, and Confirm.
Future<void> _enterWitnessPin(WidgetTester tester, String pin) async {
  await tester.enterText(find.byKey(const Key('witness-pin')), pin);
  final confirm = find.byKey(const Key('witness-confirm'));
  await tester.ensureVisible(confirm);
  await tester.tap(confirm);
  await tester.pumpAndSettle();
}
