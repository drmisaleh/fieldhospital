import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';

/// A MAR record answers for one slot, and only inside that slot's window.
/// A dose given at 08:05 on a q1h order used to satisfy the 09:00 slot too.
void main() {
  final start = DateTime(2026, 9, 24, 8);

  final hourly = MedicationOrder(
    id: 'q1h',
    patientId: 'p1',
    encounterId: 'e1',
    planId: 'plan1',
    medicationId: 'insulin',
    medicationName: 'Insulin',
    dose: '2',
    unit: 'units',
    route: 'SC',
    schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 1),
    course: const MedicationCourse(kind: CourseKind.untilDiscontinued),
    startAt: start,
    createdAt: start,
    updatedAt: start,
    status: MedicationOrderStatus.active,
  );

  MedicationAdministrationRecord given(DateTime at, {String? occurrenceId}) =>
      MedicationAdministrationRecord(
        id: 'mar_${at.hour}_${at.minute}',
        medicationOrderId: 'q1h',
        doseOccurrenceId: occurrenceId,
        patientId: 'p1',
        encounterId: 'e1',
        scheduledTime: at,
        administeredTime: at,
        doseGiven: '2',
        administeredDoseUnit: 'units',
        status: AdministrationStatus.given,
        createdAt: at,
      );

  List<MedicationChartSlot> slotsOf(MedicationChartProjection p) => [
    ...p.morningSlots, ...p.afternoonSlots, ...p.eveningSlots,
  ];

  test('the window is half the interval, so a neighbouring dose is not claimed', () {
    expect(MedicationSchedulerService.slotMatchWindow(hourly), const Duration(minutes: 30));
    final q8h = hourly.copyWith(schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8));
    expect(MedicationSchedulerService.slotMatchWindow(q8h), const Duration(hours: 1));
  });

  test('a dose given at 08:05 marks 08:00 given and leaves 09:00 due', () {
    final proj = MedicationSchedulerService.projectChart(
      orders: [hourly],
      marRecords: [given(start.add(const Duration(minutes: 5)))],
      referenceTime: start.add(const Duration(hours: 1, minutes: 20)),
    );
    final slots = slotsOf(proj);
    MedicationChartSlot at(int hour) => slots.firstWhere((s) => s.scheduledTime.hour == hour);
    expect(at(8).displayStatus, AdministrationStatus.given);
    expect(at(9).displayStatus, isNot(AdministrationStatus.given));
    expect(at(9).administrationRecord, isNull);
  });

  test('one record is never claimed by two slots', () {
    final proj = MedicationSchedulerService.projectChart(
      orders: [hourly],
      marRecords: [given(start.add(const Duration(minutes: 25)))],
      referenceTime: start.add(const Duration(hours: 2)),
    );
    final claimed = slotsOf(proj).where((s) => s.administrationRecord != null);
    expect(claimed, hasLength(1));
  });
}
