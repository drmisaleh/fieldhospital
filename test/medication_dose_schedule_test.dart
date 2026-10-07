// The MAR's dose schedule: a course ends where it says, a PRN ceiling counts
// the dose being given, and a dose is due, overdue or upcoming - one of them.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';

final start = DateTime(2026, 10, 1, 8);

MedicationOrder order({
  ScheduleKind kind = ScheduleKind.fixedInterval,
  int? intervalHours = 6,
  List<String>? clockTimes,
  CourseKind course = CourseKind.doseCount,
  int? maxDoseCount = 6,
  int? minIntervalMinutes,
  int? maxDosesPer24h,
  num? maxAmount,
  String? maxUnit,
  String dose = '1',
  String unit = 'g',
}) =>
    MedicationOrder(
      id: 'o1',
      patientId: 'p1',
      encounterId: 'e1',
      planId: 'plan1',
      medicationId: 'drug',
      medicationName: 'Drug',
      dose: dose,
      unit: unit,
      route: 'IV',
      status: MedicationOrderStatus.active,
      schedule: MedicationSchedule(
        kind: kind,
        intervalHours: intervalHours,
        clockTimes: clockTimes,
        minIntervalMinutes: minIntervalMinutes,
        maxDosesPer24h: maxDosesPer24h,
        maxDoseAmountPer24h: maxAmount,
        maxDoseUnit: maxUnit,
      ),
      course: MedicationCourse(kind: course, maxDoseCount: maxDoseCount),
      startAt: start,
      createdAt: start,
      updatedAt: start,
    );

DoseOccurrence occ(MedicationOrder o, DateTime at) => DoseOccurrence(
      id: MedicationSchedulerService.generateOccurrenceId(o.id, at),
      medicationOrderId: o.id,
      patientId: 'p1',
      encounterId: 'e1',
      scheduledDateTime: at,
      dose: o.dose,
      doseUnit: o.unit,
      route: o.route,
      createdAt: start,
    );

MedicationAdministrationRecord given(String dose, String unit, DateTime at) =>
    MedicationAdministrationRecord(
      id: 'mar_${at.millisecondsSinceEpoch}',
      medicationOrderId: 'o1',
      patientId: 'p1',
      encounterId: 'e1',
      administeredTime: at,
      doseGiven: dose,
      administeredDoseUnit: unit,
      routeUsed: 'PO',
      status: AdministrationStatus.given,
      createdAt: at,
    );

void main() {
  group('a dose-count course ends at its last dose', () {
    test('six q6h doses, whatever window is asked for', () {
      final o = order();
      final all = MedicationSchedulerService.calculateDoseOccurrences(o);
      expect(all, hasLength(6));
      expect(all.last.scheduledDateTime, start.add(const Duration(hours: 30)));

      // The window used to restart the count: asking from the last dose
      // found six more.
      final later = MedicationSchedulerService.calculateDoseOccurrences(
        o,
        startWindow: start.add(const Duration(hours: 30)),
        endWindow: start.add(const Duration(days: 14)),
      );
      expect(later.map((d) => d.scheduledDateTime), [start.add(const Duration(hours: 30))]);
    });

    test('top-up adds nothing past the course', () {
      final o = order();
      final existing = MedicationSchedulerService.calculateDoseOccurrences(o);
      final topUp = MedicationSchedulerService.topUpDoseOccurrences(
        o,
        existing,
        now: start.add(const Duration(hours: 12)),
      );
      expect(topUp, isEmpty);
    });

    test("the grid's day two shows only the course's day-two doses", () {
      final o = order();
      final day2 = MedicationSchedulerService.generateDailyTimeSlots(o, DateTime(2026, 10, 2));
      // 08:00 + 6 h steps: day one 08, 14, 20; day two 02, 08, 14.
      expect(day2.map((t) => t.hour), [2, 8, 14]);
      final day3 = MedicationSchedulerService.generateDailyTimeSlots(o, DateTime(2026, 10, 3));
      expect(day3, isEmpty);
    });

    test('clock times count from the first day too', () {
      final o = order(
        kind: ScheduleKind.fixedTimes,
        intervalHours: null,
        clockTimes: ['08:00', '20:00'],
        maxDoseCount: 3,
      );
      final day2 = MedicationSchedulerService.generateDailyTimeSlots(o, DateTime(2026, 10, 2));
      expect(day2.map((t) => t.hour), [8]);
      expect(MedicationSchedulerService.generateDailyTimeSlots(o, DateTime(2026, 10, 3)), isEmpty);
    });

    test('a single dose is one dose', () {
      final o = order(course: CourseKind.singleDose, maxDoseCount: null);
      expect(
        MedicationSchedulerService.generateDailyTimeSlots(o, DateTime(2026, 10, 2)),
        isEmpty,
      );
    });
  });

  group('the PRN amount ceiling counts the dose being given', () {
    final prn = order(
      kind: ScheduleKind.prn,
      intervalHours: null,
      course: CourseKind.untilDiscontinued,
      maxDoseCount: null,
      minIntervalMinutes: 60,
      maxAmount: 4,
      maxUnit: 'g',
    );
    final now = DateTime(2026, 10, 1, 20);
    final history = [
      given('1', 'g', DateTime(2026, 10, 1, 8)),
      given('1', 'g', DateTime(2026, 10, 1, 12)),
      given('1', 'g', DateTime(2026, 10, 1, 16)),
      given('500', 'mg', DateTime(2026, 10, 1, 18)),
    ];

    test('3.5 g of 4 g given: another 1 g is refused', () {
      final r = MedicationSchedulerService.isPrnAvailable(prn, history,
          referenceTime: now, proposedDose: '1', proposedUnit: 'g');
      expect(r.isAvailable, isFalse);
      expect(r.reason, contains('would exceed'));
    });

    test('500 mg still fits', () {
      final r = MedicationSchedulerService.isPrnAvailable(prn, history,
          referenceTime: now, proposedDose: '500', proposedUnit: 'mg');
      expect(r.isAvailable, isTrue);
    });

    test('a dose in a unit that cannot be compared is refused, not waved through', () {
      final r = MedicationSchedulerService.isPrnAvailable(prn, history,
          referenceTime: now, proposedDose: '2', proposedUnit: 'tablets');
      expect(r.isAvailable, isFalse);
    });

    test('without a proposed dose it answers as before', () {
      final r = MedicationSchedulerService.isPrnAvailable(prn, history, referenceTime: now);
      expect(r.isAvailable, isTrue);
    });
  });

  group('the PRN limits shown are the ones applied', () {
    test('nothing set: every 4 h, four doses a day', () {
      final o = order(
          kind: ScheduleKind.prn, intervalHours: null, course: CourseKind.untilDiscontinued);
      expect(MedicationSchedulerService.describePrnLimits(o), 'Every 4 h at most • max 4 doses/24 h');
    });

    test('an amount ceiling alone governs by amount', () {
      final o = order(
        kind: ScheduleKind.prn,
        intervalHours: null,
        course: CourseKind.untilDiscontinued,
        minIntervalMinutes: 90,
        maxAmount: 4,
        maxUnit: 'g',
      );
      expect(MedicationSchedulerService.describePrnLimits(o), 'Every 90 min at most • max 4 g/24 h');
    });
  });

  group('a dose is due, overdue or upcoming - one of them', () {
    final o = order(course: CourseKind.untilDiscontinued, maxDoseCount: null, intervalHours: 4);
    // 08:00, 12:00, 16:00, 20:00 today.
    MedicationChartProjection at(DateTime now) => MedicationSchedulerService.projectChart(
          orders: [o],
          marRecords: const [],
          existingOccurrences: [
            for (final h in [8, 12, 16, 20]) occ(o, DateTime(2026, 10, 1, h)),
          ],
          referenceTime: now,
        );

    test('at 10:00 the 12:00 dose is upcoming, not due', () {
      final p = at(DateTime(2026, 10, 1, 10));
      // "Due now" was within two hours either side, truncated to whole
      // hours, and the same dose sat in "Next 6 hours" as well.
      expect(p.dueNowSlots.map((s) => s.scheduledTime.hour), [8], reason: '08:00 is overdue');
      expect(p.upcomingSlots.map((s) => s.scheduledTime.hour), [12],
          reason: '16:00 is six hours out, the edge of "Next 6 hours"');
    });

    test('at 11:45 the 12:00 dose is due, and only due', () {
      final p = at(DateTime(2026, 10, 1, 11, 45));
      final due = p.dueNowSlots.where((s) => s.isDueNow).map((s) => s.scheduledTime.hour);
      expect(due, [12]);
      expect(p.upcomingSlots.map((s) => s.scheduledTime.hour), [16]);
    });

    test('the grid and the projection agree on the window', () {
      final t = DateTime(2026, 10, 1, 12);
      expect(MedicationSchedulerService.isDueAt(t, t.subtract(const Duration(minutes: 30))), isTrue);
      expect(MedicationSchedulerService.isDueAt(t, t.subtract(const Duration(minutes: 31))), isFalse);
      expect(MedicationSchedulerService.isOverdueAt(t, t.add(const Duration(minutes: 30))), isFalse);
      expect(MedicationSchedulerService.isOverdueAt(t, t.add(const Duration(minutes: 31))), isTrue);
    });
  });

  group('a dose still outstanding from last night is still due', () {
    // Two-hourly from 08:00: 22:00 and 02:00 are slots.
    final o = order(course: CourseKind.untilDiscontinued, maxDoseCount: null, intervalHours: 2);
    // 22:00 yesterday, 02:00 today.
    final late = DateTime(2026, 10, 1, 22);
    final early = DateTime(2026, 10, 2, 2);
    MedicationChartProjection at(DateTime now, {List<MedicationAdministrationRecord> mar = const []}) =>
        MedicationSchedulerService.projectChart(
          orders: [o],
          marRecords: mar,
          existingOccurrences: [occ(o, late), occ(o, early)],
          referenceTime: now,
        );

    test('at 01:00 the 22:00 dose is in Due now, not in a shift', () {
      final p = at(DateTime(2026, 10, 2, 1));
      // Midnight used to drop it from every list.
      expect(p.dueNowSlots.map((s) => s.scheduledTime), contains(late));
      expect(p.eveningSlots.map((s) => s.scheduledTime), isNot(contains(late)),
          reason: "today's shifts are today's");
    });

    test('once it is charted it is gone', () {
      final given = MedicationAdministrationRecord(
        id: 'm1',
        medicationOrderId: o.id,
        doseOccurrenceId: MedicationSchedulerService.generateOccurrenceId(o.id, late),
        patientId: 'p1',
        encounterId: 'e1',
        scheduledTime: late,
        administeredTime: late,
        doseGiven: '1',
        administeredDoseUnit: 'g',
        status: AdministrationStatus.given,
        createdAt: late,
      );
      final p = at(DateTime(2026, 10, 2, 1), mar: [given]);
      expect(p.dueNowSlots.map((s) => s.scheduledTime), isNot(contains(late)));
    });
  });

  group("a slot's cell shows that slot's own record", () {
    final o = order(course: CourseKind.untilDiscontinued, maxDoseCount: null, intervalHours: 8);
    final slot = DateTime(2026, 10, 1, 8);
    MedicationAdministrationRecord rec(String id, AdministrationStatus status, DateTime created,
            {DateTime? scheduled}) =>
        MedicationAdministrationRecord(
          id: id,
          medicationOrderId: o.id,
          doseOccurrenceId: scheduled == null ? MedicationSchedulerService.generateOccurrenceId(o.id, slot) : null,
          patientId: 'p1',
          encounterId: 'e1',
          scheduledTime: scheduled ?? slot,
          administeredTime: created,
          doseGiven: '1',
          administeredDoseUnit: 'g',
          status: status,
          createdAt: created,
        );

    test('refused, then given: it reads as given', () {
      final refused = rec('r', AdministrationStatus.refused, DateTime(2026, 10, 1, 8, 5));
      final given = rec('g', AdministrationStatus.given, DateTime(2026, 10, 1, 8, 40));
      final m = MedicationSchedulerService.matchDaySlots(order: o, slots: [slot], records: [refused, given]);
      expect(m[slot]!.id, 'g');
    });

    test('two slots in one hour each get their own record', () {
      final q30 = order(course: CourseKind.untilDiscontinued, maxDoseCount: null, intervalHours: 8);
      final a = DateTime(2026, 10, 1, 8);
      final b = DateTime(2026, 10, 1, 8, 30);
      final ra = rec('a', AdministrationStatus.given, a, scheduled: a);
      final rb = rec('b', AdministrationStatus.given, b, scheduled: b);
      final m = MedicationSchedulerService.matchDaySlots(order: q30, slots: [a, b], records: [rb, ra]);
      expect(m[a]!.id, 'a');
      expect(m[b]!.id, 'b');
    });
  });
}
