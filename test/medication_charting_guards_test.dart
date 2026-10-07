import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';

/// Two guards on charting a dose: a slot is charted once, and a dose is
/// never charted against an order the controller could not find.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Two hours ago, on the hour. A bound controller completes a course once it
  // has run out, so a fixed date here left these doses charted against a
  // finished course three days after it; relative to now, it is running.
  final now = DateTime.now();
  final t0 = DateTime(now.year, now.month, now.day, now.hour)
      .subtract(const Duration(hours: 2));

  MedicationOrder order() => MedicationOrder(
    id: '',
    patientId: 'p1',
    encounterId: 'e1',
    planId: 'plan1',
    medicationId: 'ceftriaxone',
    medicationName: 'Ceftriaxone',
    dose: '1',
    unit: 'g',
    route: 'IV',
    schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 12),
    course: const MedicationCourse(kind: CourseKind.duration, durationDays: 3),
    startAt: t0,
    createdAt: t0,
    updatedAt: t0,
  );

  late MockDatabaseService db;
  late MedicationController ctrl;

  setUp(() {
    Get.reset();
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    ctrl = MedicationController();
    ctrl.bindEncounter(patientId: 'p1', encounterId: 'e1');
  });

  tearDown(() => ctrl.onClose());

  Future<String> give(String orderId, {DateTime? slot, String? occurrenceId, String? earlyReason}) =>
      ctrl.recordAdministration(
    medicationOrderId: orderId,
    earlyReason: earlyReason,
    doseOccurrenceId: occurrenceId,
    patientId: 'p1',
    encounterId: 'e1',
    scheduledTime: slot,
    doseGiven: '1',
    administeredDoseUnit: 'g',
    routeUsed: 'IV',
    status: AdministrationStatus.given,
  );

  test('a slot that is already charted refuses a second record', () async {
    final id = await ctrl.prescribeMedication(order());
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(ctrl.orders.firstWhere((o) => o.id == id).status, MedicationOrderStatus.active,
        reason: 'charted against a running course, not one already finished');
    final occId = MedicationSchedulerService.generateOccurrenceId(id, t0);

    await give(id, slot: t0, occurrenceId: occId);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(ctrl.administrations.where((m) => m.status.countsAsAdministered), hasLength(1));

    await expectLater(
      give(id, slot: t0, occurrenceId: occId),
      throwsA(isA<DuplicateAdministrationException>()),
    );
    await expectLater(
      give(id, slot: t0.add(const Duration(minutes: 10))),
      throwsA(isA<DuplicateAdministrationException>()),
      reason: 'the same slot by time, not only by occurrence id',
    );
    // The next slot is a different dose - given hours early, so with a reason.
    await give(id, slot: t0.add(const Duration(hours: 12)), earlyReason: 'Going to theatre');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(ctrl.administrations.where((m) => m.status.countsAsAdministered), hasLength(2));
  });

  test('an order the controller cannot find is not charted', () async {
    await expectLater(give('no-such-order', slot: t0), throwsA(isA<StateError>()));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(ctrl.administrations, isEmpty);
  });

  test('a cold cache is refilled before the guards run', () async {
    // Created behind the controller's back, so the bound list is empty when
    // the dose arrives; the guard fetches the order rather than skipping.
    final held = await db.createMedicationOrder(order().copyWith(status: MedicationOrderStatus.onHold));
    final fresh = MedicationController();
    addTearDown(fresh.onClose);
    await expectLater(
      fresh.recordAdministration(
        medicationOrderId: held,
        patientId: 'p1',
        encounterId: 'e1',
        doseGiven: '1',
        routeUsed: 'IV',
        status: AdministrationStatus.given,
      ),
      throwsA(isA<MedicationOnHoldException>()),
      reason: 'the hold is enforced even though the order was never in the list',
    );
  });
}
