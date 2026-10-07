// A charted dose is corrected with a reason, and the correction is kept
// (amend_medication_administration, 20261218200000). "Entered in error"
// frees the slot to be charted again.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/amend_dose_dialog.dart';

void main() {
  late MockDatabaseService db;
  late MedicationController ctrl;

  final now = DateTime.now();
  final slot = DateTime(now.year, now.month, now.day, now.hour).subtract(const Duration(hours: 1));
  final order = MedicationOrder(
    id: 'o1',
    patientId: 'p1',
    encounterId: 'e1',
    planId: 'plan1',
    medicationId: 'Ceftriaxone',
    medicationName: 'Ceftriaxone',
    dose: '1',
    unit: 'g',
    route: 'IV',
    schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24),
    course: const MedicationCourse(kind: CourseKind.untilDiscontinued),
    startAt: slot,
    createdAt: slot,
    updatedAt: slot,
  );
  final occurrence = DoseOccurrence(
    id: MedicationSchedulerService.generateOccurrenceId('o1', slot),
    medicationOrderId: 'o1',
    patientId: 'p1',
    encounterId: 'e1',
    scheduledDateTime: slot,
    dose: '1',
    doseUnit: 'g',
    route: 'IV',
    createdAt: slot,
  );

  setUp(() async {
    Get.reset();
    Get.testMode = true;
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    ctrl = Get.put<MedicationController>(MedicationController());
    ctrl.bindEncounter(patientId: 'p1', encounterId: 'e1');
    await db.createMedicationOrder(order);
    await db.saveDoseOccurrences([occurrence]);
    ctrl.orders.assignAll([order]);
    ctrl.occurrences.assignAll([occurrence]);
  });

  Future<String> give() => ctrl.recordAdministration(
        medicationOrderId: 'o1',
        doseOccurrenceId: occurrence.id,
        patientId: 'p1',
        encounterId: 'e1',
        scheduledTime: slot,
        doseGiven: '1',
        routeUsed: 'IV',
        status: AdministrationStatus.given,
      );

  test('a correction needs a reason, and is kept', () async {
    final id = await give();
    await expectLater(
      ctrl.amendAdministration(adminId: id, to: AdministrationStatus.refused, reason: ' '),
      throwsA(isA<StateError>()),
    );
    await ctrl.amendAdministration(
        adminId: id, to: AdministrationStatus.refused, reason: 'Spat it out; charted given by mistake');
    final history = await db.getDoseAmendments(id);
    expect(history.single.fromStatus, AdministrationStatus.given);
    expect(history.single.toStatus, AdministrationStatus.refused);
    final occ = (await db.getDoseOccurrencesForEncounterStream('e1').first).firstWhere((o) => o.id == occurrence.id);
    expect(occ.status, DoseOccurrenceStatus.refused);
  });

  test('entered in error frees the slot to be charted again', () async {
    final id = await give();
    ctrl.administrations.clear();
    await expectLater(give(), throwsA(anything), reason: 'one dose per slot');
    await ctrl.amendAdministration(
        adminId: id, to: AdministrationStatus.enteredInError, reason: 'Charted on the wrong patient');
    expect(await give(), isNotEmpty);
  });

  testWidgets('the dialog asks what happened and why', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late String id;
    await tester.runAsync(() async => id = await give());
    final record = (await tester.runAsync(
            () => db.getMedicationAdministrationsForEncounterStream('e1').first))!
        .firstWhere((m) => m.id == id);
    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async =>
                result = await AmendDoseDialog.show(context, order: order, record: record, controller: ctrl),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('amend-dose-save')));
    await tester.pump();
    expect(find.text('Choose what really happened.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('amend-to-enteredInError')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('amend-dose-save')));
    await tester.pump();
    expect(find.text('Say why the record is wrong.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('amend-dose-reason')), 'Wrong patient');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('amend-dose-save')));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect((await tester.runAsync(() => db.getDoseAmendments(id)))!.single.toStatus,
        AdministrationStatus.enteredInError);
  });
}
