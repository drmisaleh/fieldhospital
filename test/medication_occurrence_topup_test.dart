import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';

void main() {
  group('Dose Occurrence Horizon Top-Up', () {
    final baseTime = DateTime(2026, 8, 9, 8, 0, 0);

    MedicationOrder buildOrder({
      MedicationOrderStatus status = MedicationOrderStatus.active,
      ScheduleKind kind = ScheduleKind.fixedInterval,
      int intervalHours = 24,
      CourseKind courseKind = CourseKind.untilDiscontinued,
    }) {
      return MedicationOrder(
        id: 'ord_chronic',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Amlodipine',
        medicationName: 'Amlodipine',
        dose: '5',
        unit: 'mg',
        route: 'PO',
        status: status,
        schedule: MedicationSchedule(kind: kind, intervalHours: intervalHours),
        course: MedicationCourse(kind: courseKind),
        startAt: baseTime,
        createdAt: baseTime,
        updatedAt: baseTime,
      );
    }

    DoseOccurrence occurrenceAt(DateTime time) {
      return DoseOccurrence(
        id: MedicationSchedulerService.generateOccurrenceId('ord_chronic', time),
        medicationOrderId: 'ord_chronic',
        patientId: 'p1',
        encounterId: 'e1',
        scheduledDateTime: time,
        dose: '5',
        doseUnit: 'mg',
        route: 'PO',
        createdAt: baseTime,
      );
    }

    test('does nothing for an order with no existing occurrences yet (start/adjust already handles that)', () {
      final order = buildOrder();
      final result = MedicationSchedulerService.topUpDoseOccurrences(order, [], now: baseTime);
      expect(result, isEmpty);
    });

    test('does nothing while the horizon still has plenty of runway', () {
      final order = buildOrder();
      final now = baseTime.add(const Duration(days: 1));
      final existing = [occurrenceAt(baseTime.add(const Duration(days: 13)))]; // 12 days of runway left
      final result = MedicationSchedulerService.topUpDoseOccurrences(order, existing, now: now);
      expect(result, isEmpty);
    });

    test('extends the horizon once the last generated occurrence is within the top-up threshold', () {
      final order = buildOrder();
      final now = baseTime.add(const Duration(days: 12));
      final lastGenerated = baseTime.add(const Duration(days: 14)); // 2 days of runway — inside the 3-day threshold
      final existing = [occurrenceAt(lastGenerated)];

      final result = MedicationSchedulerService.topUpDoseOccurrences(order, existing, now: now);

      expect(result, isNotEmpty);
      // Every newly generated occurrence must start strictly after the day
      // of the last existing one — never the same day.
      final lastGeneratedDay = DateTime(lastGenerated.year, lastGenerated.month, lastGenerated.day);
      for (final occ in result) {
        expect(occ.scheduledDateTime.isAfter(lastGeneratedDay.add(const Duration(days: 1)).subtract(const Duration(seconds: 1))), isTrue);
      }
    });

    test('never regenerates a calendar day that already has occurrence rows (would upsert over an administered dose)', () {
      // Order dosed 3x/day at fixed clock times — the fixedTimes/daily
      // generator walks whole calendar days, which is exactly the case that
      // risked re-touching an already-populated day if start/end weren't
      // computed carefully.
      final order = buildOrder(kind: ScheduleKind.fixedTimes);
      final now = baseTime.add(const Duration(days: 10));
      // Last existing dose was this morning at 08:00 — later doses today
      // (14:00, 20:00) don't exist as rows yet in this scenario, but the
      // generator must not be asked to re-walk *this same day* at all, since
      // doing so risks re-touching the 08:00 row (which could already be
      // administered) via the upsert.
      final todayMorning = DateTime(now.year, now.month, now.day, 8, 0);
      final existing = [occurrenceAt(todayMorning)];

      final result = MedicationSchedulerService.topUpDoseOccurrences(order, existing, now: now);

      final today = DateTime(now.year, now.month, now.day);
      for (final occ in result) {
        expect(occ.scheduledDateTime.isBefore(today.add(const Duration(days: 1))), isFalse,
            reason: 'top-up must never generate a slot on or before the day of the last existing occurrence');
      }
    });

    test('does not top up PRN, STAT, or continuous orders', () {
      for (final kind in [ScheduleKind.prn, ScheduleKind.oneTime, ScheduleKind.continuous]) {
        final order = buildOrder(kind: kind);
        final existing = [occurrenceAt(baseTime.add(const Duration(days: 14)))];
        final result = MedicationSchedulerService.topUpDoseOccurrences(
          order,
          existing,
          now: baseTime.add(const Duration(days: 12)),
        );
        expect(result, isEmpty, reason: '$kind orders should never be topped up');
      }
    });

    test('does not top up an order that is on hold or discontinued', () {
      for (final status in [MedicationOrderStatus.onHold, MedicationOrderStatus.discontinued]) {
        final order = buildOrder(status: status);
        final existing = [occurrenceAt(baseTime.add(const Duration(days: 14)))];
        final result = MedicationSchedulerService.topUpDoseOccurrences(
          order,
          existing,
          now: baseTime.add(const Duration(days: 12)),
        );
        expect(result, isEmpty, reason: '$status orders should never be topped up');
      }
    });

    test('produces nothing further once the course has already ended', () {
      final order = buildOrder(courseKind: CourseKind.duration).copyWith(
        course: const MedicationCourse(kind: CourseKind.duration, durationDays: 15),
      );
      final now = baseTime.add(const Duration(days: 12));
      final existing = [occurrenceAt(baseTime.add(const Duration(days: 14)))]; // course ends day 15, one dose left
      final result = MedicationSchedulerService.topUpDoseOccurrences(order, existing, now: now);
      // Whatever comes back (possibly one final dose) must never cross the course end.
      for (final occ in result) {
        expect(occ.scheduledDateTime.isBefore(baseTime.add(const Duration(days: 15))), isTrue);
      }
    });
  });
}
