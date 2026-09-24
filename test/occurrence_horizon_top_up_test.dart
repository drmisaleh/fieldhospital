import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';

/// Topping up a q6h order's horizon used to resume from the next calendar
/// day, so the doses left on the last generated day were never created.
void main() {
  final start = DateTime(2026, 9, 1, 10);

  final order = MedicationOrder(
    id: 'cef',
    patientId: 'p1',
    encounterId: 'e1',
    planId: 'plan1',
    medicationId: 'ceftriaxone',
    medicationName: 'Ceftriaxone',
    dose: '1',
    unit: 'g',
    route: 'IV',
    schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 6),
    course: const MedicationCourse(kind: CourseKind.untilDiscontinued),
    startAt: start,
    createdAt: start,
    updatedAt: start,
    status: MedicationOrderStatus.active,
  );

  test('the rest of the last generated day is filled in, nothing is regenerated', () {
    final initial = MedicationSchedulerService.calculateDoseOccurrences(order);
    final last = initial.map((o) => o.scheduledDateTime).reduce((a, b) => a.isAfter(b) ? a : b);
    expect(last, DateTime(2026, 9, 15, 4), reason: 'the 14-day horizon ends mid-morning');

    final now = last.subtract(const Duration(days: 2));
    final added = MedicationSchedulerService.topUpDoseOccurrences(order, initial, now: now);

    expect(added.map((o) => o.scheduledDateTime).take(3), [
      DateTime(2026, 9, 15, 10),
      DateTime(2026, 9, 15, 16),
      DateTime(2026, 9, 15, 22),
    ]);
    final initialIds = initial.map((o) => o.id).toSet();
    expect(added.where((o) => initialIds.contains(o.id)), isEmpty,
        reason: 'an existing slot is never re-emitted, or its status would be reset');
    expect(added.map((o) => o.scheduledDateTime).every((t) => t.hour % 6 == 4), isTrue,
        reason: 'the phase is anchored on the order start');
  });

  test('a clock-time order keeps the day it stopped on and skips existing slots', () {
    final tds = order.copyWith(
      schedule: const MedicationSchedule(kind: ScheduleKind.fixedTimes, clockTimes: ['08:00', '14:00', '20:00']),
    );
    final initial = MedicationSchedulerService.calculateDoseOccurrences(tds);
    final last = initial.map((o) => o.scheduledDateTime).reduce((a, b) => a.isAfter(b) ? a : b);
    final added = MedicationSchedulerService.topUpDoseOccurrences(tds, initial, now: last.subtract(const Duration(days: 1)));
    final initialIds = initial.map((o) => o.id).toSet();
    expect(added, isNotEmpty);
    expect(added.where((o) => initialIds.contains(o.id)), isEmpty);
    expect(added.first.scheduledDateTime.isAfter(last), isTrue);
  });
}
