// A dose goes to the database with what the nurse decided, and the database
// decides the rest (record_medication_administration, 20261215200000). The
// mock refuses what the function refuses for the chart's own checks.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';

void main() {
  late MockDatabaseService db;
  late MedicationController ctrl;

  setUp(() {
    Get.reset();
    Get.testMode = true;
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    ctrl = Get.put<MedicationController>(MedicationController());
    ctrl.bindEncounter(patientId: 'pat_1', encounterId: 'enc_1');
  });

  MedicationOrder order(
    String id, {
    MedicationOrderStatus status = MedicationOrderStatus.active,
    MedicationSchedule schedule = const MedicationSchedule(kind: ScheduleKind.oneTime),
    MedicationCourse course = const MedicationCourse(kind: CourseKind.singleDose),
  }) {
    final now = DateTime.now();
    return MedicationOrder(
      id: id,
      patientId: 'pat_1',
      encounterId: 'enc_1',
      planId: 'plan_1',
      medicationId: 'Morphine',
      medicationName: 'Morphine',
      dose: '5',
      unit: 'mg',
      route: 'IV',
      status: status,
      schedule: schedule,
      course: course,
      startAt: now.subtract(const Duration(hours: 1)),
      createdAt: now.subtract(const Duration(hours: 1)),
      updatedAt: now,
    );
  }

  Future<String> give(String orderId,
          {DateTime? at,
          bool overrideHold = false,
          String? holdReason,
          bool overridePrn = false,
          String? prnReason}) =>
      ctrl.recordAdministration(
        // A PRN dose says what it is for and how the patient is before it.
        prnReason: 'Pain',
        preDoseAssessment: 'Pain 8/10',
        medicationOrderId: orderId,
        patientId: 'someone_else',
        encounterId: 'another_encounter',
        administeredTime: at,
        doseGiven: '5',
        routeUsed: 'IV',
        status: AdministrationStatus.given,
        overrideHold: overrideHold,
        overrideHoldReason: holdReason,
        overridePrnLimit: overridePrn,
        prnOverrideReason: prnReason,
      );

  test("patient and encounter are the order's, whatever the chart sent", () async {
    final o = order('stat1');
    await db.createMedicationOrder(o);
    ctrl.orders.assignAll([o]);
    final id = await give('stat1');
    final mar = (await db.getMedicationAdministrationsForEncounterStream('enc_1').first)
        .firstWhere((m) => m.id == id);
    expect(mar.patientId, 'pat_1');
    expect(mar.encounterId, 'enc_1');
  });

  test('a STAT is given once', () async {
    final o = order('stat2');
    await db.createMedicationOrder(o);
    ctrl.orders.assignAll([o]);
    await give('stat2');
    // The chart's list has not caught up: the database refuses it anyway.
    ctrl.administrations.clear();
    await expectLater(give('stat2'), throwsA(isA<DoseChartingRefused>()));
  });

  test('an order stopped since the chart loaded is refused', () async {
    final o = order('stopped');
    await db.createMedicationOrder(o.copyWith(status: MedicationOrderStatus.discontinued));
    ctrl.orders.assignAll([o]); // the chart still thinks it active
    await expectLater(
      give('stopped'),
      throwsA(isA<DoseChartingRefused>().having((e) => e.kind, 'kind', 'order_closed')),
    );
  });

  test('a time not yet come is refused', () async {
    final o = order('future');
    await db.createMedicationOrder(o);
    ctrl.orders.assignAll([o]);
    await expectLater(
      give('future', at: DateTime.now().add(const Duration(hours: 2))),
      throwsA(isA<DoseChartingRefused>().having((e) => e.kind, 'kind', 'future_time')),
    );
  });

  test('a held PRN past its limit keeps the hold reason and the PRN reason apart', () async {
    final prn = order(
      'prn_held',
      status: MedicationOrderStatus.onHold,
      schedule: const MedicationSchedule(kind: ScheduleKind.prn, minIntervalMinutes: 240),
      course: const MedicationCourse(kind: CourseKind.untilDiscontinued),
    );
    await db.createMedicationOrder(prn);
    ctrl.orders.assignAll([prn]);
    ctrl.administrations.assignAll([
      MedicationAdministrationRecord(
        id: 'earlier',
        medicationOrderId: 'prn_held',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        administeredTime: DateTime.now().subtract(const Duration(hours: 1)),
        doseGiven: '5',
        administeredDoseUnit: 'mg',
        status: AdministrationStatus.given,
        createdAt: DateTime.now(),
      ),
    ]);

    await give('prn_held',
        overrideHold: true,
        holdReason: 'Surgeon asked for it before the dressing change',
        overridePrn: true,
        prnReason: 'Pain 9/10');

    final logs = await db.getMedicationOrderActionsStream('prn_held').first;
    final hold = logs.firstWhere((l) => l.actionType == MedicationOrderActionType.holdOverride);
    final prnLog = logs.firstWhere((l) => l.actionType == MedicationOrderActionType.prnOverride);
    expect(hold.reason, 'Surgeon asked for it before the dressing change');
    expect(prnLog.reason, 'Pain 9/10');
    expect(logs.where((l) => l.actionType == MedicationOrderActionType.holdOverride), hasLength(1),
        reason: 'written once, by the database, not again by the app');
  });

  test("the chart's order histories come from one query, grouped by order", () async {
    final a = order('hist_a', schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8),
        course: const MedicationCourse(kind: CourseKind.untilDiscontinued));
    final b = order('hist_b', schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8),
        course: const MedicationCourse(kind: CourseKind.untilDiscontinued));
    await db.createMedicationOrder(a);
    await db.createMedicationOrder(b);
    ctrl.orders.assignAll([a, b]);
    await db.setMedicationOrderStatus('hist_a', MedicationOrderStatus.onHold, reason: 'Procedure');
    await db.setMedicationOrderStatus('hist_b', MedicationOrderStatus.discontinued, reason: 'Course done');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(ctrl.orderActions['hist_a']!.single.actionType, MedicationOrderActionType.hold);
    expect(ctrl.orderActions['hist_b']!.single.actionType, MedicationOrderActionType.stop);
  });

  test('a PRN dose asks why and how before, and is reassessed once', () async {
    final prn = order('prn_re',
        schedule: const MedicationSchedule(kind: ScheduleKind.prn, minIntervalMinutes: 60),
        course: const MedicationCourse(kind: CourseKind.untilDiscontinued));
    await db.createMedicationOrder(prn);
    ctrl.orders.assignAll([prn]);
    await expectLater(
      ctrl.recordAdministration(
        medicationOrderId: 'prn_re',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        doseGiven: '5',
        routeUsed: 'IV',
        status: AdministrationStatus.given,
      ),
      throwsA(isA<DoseChartingRefused>().having((e) => e.kind, 'kind', 'prn_assessment_required')),
    );
    final id = await give('prn_re');
    var mar = (await db.getMedicationAdministrationsForEncounterStream('enc_1').first).firstWhere((m) => m.id == id);
    expect(mar.awaitsReassessment, isTrue);
    expect(mar.reassessDueAt!.difference(mar.administeredTime!), const Duration(minutes: 30), reason: 'IV');
    await ctrl.recordPrnReassessment(id, 'Effective — Pain 3/10');
    mar = (await db.getMedicationAdministrationsForEncounterStream('enc_1').first).firstWhere((m) => m.id == id);
    expect(mar.awaitsReassessment, isFalse);
    await expectLater(ctrl.recordPrnReassessment(id, 'again'), throwsA(isA<StateError>()));
  });
}
