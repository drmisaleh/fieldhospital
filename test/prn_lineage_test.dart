import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';

/// A PRN ceiling has to follow the regimen, not the row: adjusting the dose
/// creates a new order id, and the doses already given under the old one
/// are still in the patient.
void main() {
  final t0 = DateTime(2026, 9, 24, 1);

  MedicationOrder order({
    required String id,
    String? parentOrderId,
    int version = 1,
    String dose = '5',
  }) => MedicationOrder(
    id: id,
    patientId: 'p1',
    encounterId: 'e1',
    planId: 'plan1',
    medicationId: 'morphine',
    medicationName: 'Morphine',
    dose: dose,
    unit: 'mg',
    route: 'IV',
    schedule: const MedicationSchedule(
      kind: ScheduleKind.prn,
      minIntervalMinutes: 240,
      maxDosesPer24h: 4,
    ),
    course: const MedicationCourse(kind: CourseKind.untilDiscontinued),
    startAt: t0,
    createdAt: t0,
    updatedAt: t0,
    parentOrderId: parentOrderId,
    version: version,
  );

  MedicationAdministrationRecord given(String orderId, DateTime at) =>
      MedicationAdministrationRecord(
        id: 'mar_${orderId}_${at.hour}',
        medicationOrderId: orderId,
        patientId: 'p1',
        encounterId: 'e1',
        administeredTime: at,
        doseGiven: '5',
        administeredDoseUnit: 'mg',
        routeUsed: 'IV',
        status: AdministrationStatus.given,
        createdAt: at,
      );

  test('lineageOrderIds walks up to the root and down to every version', () {
    final v1 = order(id: 'v1');
    final v2 = order(id: 'v2', parentOrderId: 'v1', version: 2);
    final v3 = order(id: 'v3', parentOrderId: 'v2', version: 3);
    final other = order(id: 'other');
    final all = [v1, v2, v3, other];
    expect(MedicationSchedulerService.lineageOrderIds(v2, all), {'v1', 'v2', 'v3'});
    expect(MedicationSchedulerService.lineageOrderIds(v3, all), {'v1', 'v2', 'v3'});
    expect(MedicationSchedulerService.lineageOrderIds(other, all), {'other'});
    expect(MedicationSchedulerService.lineageOrderIds(v3, const []), {'v3'});
  });

  test('doses given under the previous version keep counting after an adjustment', () {
    final v1 = order(id: 'v1');
    final v2 = order(id: 'v2', parentOrderId: 'v1', version: 2, dose: '10');
    final mar = [
      given('v1', t0),
      given('v1', t0.add(const Duration(hours: 4))),
      given('v1', t0.add(const Duration(hours: 8))),
    ];
    final now = t0.add(const Duration(hours: 12)); // 4 h after the last dose

    // The old behaviour: the new row had no history, so everything was open.
    final unaware = MedicationSchedulerService.isPrnAvailable(v2, mar, referenceTime: now);
    expect(unaware.isAvailable, isTrue);

    // With the lineage, three of four doses are spent and the interval holds.
    final aware = MedicationSchedulerService.isPrnAvailable(
      v2, mar, referenceTime: now, orders: [v1, v2],
    );
    expect(aware.isAvailable, isTrue);
    expect(aware.remainingDoses24h, 1);

    final soon = MedicationSchedulerService.isPrnAvailable(
      v2, mar, referenceTime: t0.add(const Duration(hours: 9)), orders: [v1, v2],
    );
    expect(soon.isAvailable, isFalse, reason: 'one hour after the last dose is inside the interval');

    final spent = MedicationSchedulerService.isPrnAvailable(
      v2, [...mar, given('v2', now)], referenceTime: now.add(const Duration(hours: 5)), orders: [v1, v2],
    );
    expect(spent.isAvailable, isFalse, reason: 'four doses across both versions in 24 h');
    expect(spent.remainingDoses24h, 0);
  });
}
