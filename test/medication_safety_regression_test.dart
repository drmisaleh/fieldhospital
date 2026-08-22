// Regression tests locking in the medication-safety fixes made across the
// Phase 0-3 remediation of the medication ordering/administration feature.
// Each test documents the specific failure mode it guards against so a
// future change that reintroduces the bug fails loudly here.
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';

void main() {
  group('PRN safety — structured caps, fail-closed verification', () {
    final baseTime = DateTime(2026, 8, 9, 8, 0, 0);

    MedicationOrder buildPrnOrder({
      int? minIntervalMinutes,
      int? maxDosesPer24h,
      num? maxDoseAmountPer24h,
      String? maxDoseUnit,
    }) {
      return MedicationOrder(
        id: 'ord_prn_amount',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Paracetamol',
        medicationName: 'Paracetamol',
        dose: '500',
        unit: 'mg',
        route: 'IV',
        frequency: 'PRN',
        scheduleType: MedicationScheduleType.prn,
        schedule: MedicationSchedule(
          kind: ScheduleKind.prn,
          minIntervalMinutes: minIntervalMinutes,
          maxDosesPer24h: maxDosesPer24h,
          maxDoseAmountPer24h: maxDoseAmountPer24h,
          maxDoseUnit: maxDoseUnit,
          prnIndication: 'Pain/Fever',
        ),
        startAt: baseTime,
        prescribingClinician: 'Dr. Test',
        createdAt: baseTime,
        updatedAt: baseTime,
      );
    }

    MedicationAdministrationRecord givenDose({
      required String id,
      required DateTime at,
      String doseGiven = '500',
      String? administeredDoseUnit = 'mg',
      AdministrationStatus status = AdministrationStatus.given,
    }) {
      return MedicationAdministrationRecord(
        id: id,
        medicationOrderId: 'ord_prn_amount',
        patientId: 'p1',
        encounterId: 'e1',
        administeredTime: at,
        administeredBy: 'Nurse',
        doseGiven: doseGiven,
        administeredDoseUnit: administeredDoseUnit,
        status: status,
        createdAt: at,
      );
    }

    test(
        'a mass-based 24h ceiling ("30 mg / 24h") never becomes a dose-count '
        'ceiling — the historical regex-inference bug must stay dead', () {
      // maxDailyDose is a free-text DISPLAY string only; passing a value
      // that looks like "30" must never be interpreted as "30 doses/24h".
      final order = buildPrnOrder(minIntervalMinutes: 0, maxDosesPer24h: null, maxDoseAmountPer24h: null);
      final schedule = MedicationSchedule.fromLegacyFrequency(
        'PRN',
        MedicationScheduleType.prn,
        maxDailyDose: '30 mg / 24 hours',
      );
      // With no explicit maxDosesPer24h/maxDoseAmountPer24h supplied, the
      // factory must fall back to the safe default (4), never derive "30"
      // from the free-text string.
      expect(schedule.maxDosesPer24h, equals(4));
      expect(schedule.maxDoseAmountPer24h, isNull);
      // Sanity: the order built above (no legacy maxDailyDose parsing
      // involved) also carries no spurious count.
      expect(order.schedule.maxDosesPer24h, isNull);
    });

    test('cumulative amount ceiling blocks once the running total reaches the cap, independent of dose count', () {
      final order = buildPrnOrder(
        minIntervalMinutes: 0,
        maxDoseAmountPer24h: 2,
        maxDoseUnit: 'g',
      );

      // 3 x 500mg = 1.5g, under the 2g cap.
      final threeDoses = [
        givenDose(id: 'm1', at: baseTime),
        givenDose(id: 'm2', at: baseTime.add(const Duration(hours: 4))),
        givenDose(id: 'm3', at: baseTime.add(const Duration(hours: 8))),
      ];
      var avail = MedicationSchedulerService.isPrnAvailable(
        order,
        threeDoses,
        referenceTime: baseTime.add(const Duration(hours: 8, minutes: 1)),
      );
      expect(avail.isAvailable, isTrue);

      // 4th 500mg dose brings cumulative total to 2.0g == cap -> blocked.
      final fourDoses = [...threeDoses, givenDose(id: 'm4', at: baseTime.add(const Duration(hours: 12)))];
      avail = MedicationSchedulerService.isPrnAvailable(
        order,
        fourDoses,
        referenceTime: baseTime.add(const Duration(hours: 12, minutes: 1)),
      );
      expect(avail.isAvailable, isFalse);
      expect(avail.reason, contains('Max 24-hour cumulative dose reached'));
    });

    test('an unparseable/unrecorded amount in the 24h window fails CLOSED (blocks) rather than being silently skipped', () {
      final order = buildPrnOrder(
        minIntervalMinutes: 0,
        maxDoseAmountPer24h: 10, // cap high enough that only the unverifiable record matters
        maxDoseUnit: 'g',
      );

      // Legacy-shaped record: no structured unit AND no parseable trailing
      // unit token in doseGiven -> amount cannot be verified.
      final unverifiable = givenDose(
        id: 'legacy1',
        at: baseTime,
        doseGiven: 'Documented',
        administeredDoseUnit: null,
      );

      final avail = MedicationSchedulerService.isPrnAvailable(
        order,
        [unverifiable],
        referenceTime: baseTime.add(const Duration(hours: 1)),
      );

      expect(avail.isAvailable, isFalse);
      expect(avail.reason, contains('Cannot verify'));
    });

    test('a dose charted as Delayed still counts toward the dose-count ceiling and the interval cooldown', () {
      final order = buildPrnOrder(minIntervalMinutes: 240, maxDosesPer24h: 2);

      final delayed = givenDose(id: 'd1', at: baseTime, status: AdministrationStatus.delayed);

      // Immediately after: interval cooldown must trigger from the delayed
      // dose's time, not treat it as "never given".
      var avail = MedicationSchedulerService.isPrnAvailable(
        order,
        [delayed],
        referenceTime: baseTime.add(const Duration(hours: 1)),
      );
      expect(avail.isAvailable, isFalse);
      expect(avail.reason, contains('cooldown'));

      // After the interval elapses, it must count toward the 24h dose total
      // (remaining should be 1, not 2).
      avail = MedicationSchedulerService.isPrnAvailable(
        order,
        [delayed],
        referenceTime: baseTime.add(const Duration(hours: 5)),
      );
      expect(avail.isAvailable, isTrue);
      expect(avail.remainingDoses24h, equals(1));
    });

    test('interval cooldown boundary: exactly at minIntervalMinutes the dose is available again (not still blocked)', () {
      final order = buildPrnOrder(minIntervalMinutes: 240, maxDosesPer24h: 10);
      final dose = givenDose(id: 'b1', at: baseTime);

      final avail = MedicationSchedulerService.isPrnAvailable(
        order,
        [dose],
        referenceTime: baseTime.add(const Duration(minutes: 240)),
      );
      expect(avail.isAvailable, isTrue);
    });

    test('an amount ceiling with no dose-count ceiling is governed by amount alone (no synthetic 4-dose default)', () {
      final order = buildPrnOrder(
        minIntervalMinutes: 0,
        maxDosesPer24h: null,
        maxDoseAmountPer24h: 5,
        maxDoseUnit: 'g',
      );

      // 4 doses of 500mg = 2g, well under the 5g cap and well over a
      // hypothetical "4 doses" default — must still be available since no
      // dose-count ceiling was configured.
      final fourDoses = List.generate(
        4,
        (i) => givenDose(id: 'a$i', at: baseTime.add(Duration(hours: i * 2))),
      );
      final avail = MedicationSchedulerService.isPrnAvailable(
        order,
        fourDoses,
        referenceTime: baseTime.add(const Duration(hours: 7)),
      );
      expect(avail.isAvailable, isTrue);
      expect(avail.remainingDoses24h, equals(-1)); // no count-based ceiling applies
    });
  });

  group('Course completion — never fabricate an administration', () {
    final baseTime = DateTime(2026, 8, 9, 8, 0, 0);

    test('a STAT order never auto-completes on elapsed time alone — only an actual administration completes it', () {
      final statOrder = MedicationOrder(
        id: 'ord_stat_unadmin',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '2',
        unit: 'g',
        route: 'IV',
        frequency: 'STAT',
        scheduleType: MedicationScheduleType.stat,
        isStat: true,
        schedule: MedicationSchedule(kind: ScheduleKind.oneTime),
        course: MedicationCourse(kind: CourseKind.singleDose),
        startAt: baseTime,
        prescribingClinician: 'Dr. Test',
        createdAt: baseTime,
        updatedAt: baseTime,
      );

      // Even 48 hours later, with zero administration records, the order
      // must remain outstanding — never silently marked completed.
      final isFinished = MedicationSchedulerService.checkAndCompleteOrderCourse(
        statOrder,
        const [],
        const [],
        referenceTime: baseTime.add(const Duration(hours: 48)),
      );
      expect(isFinished, isFalse);
    });

    test('a STAT order completes once actually given, regardless of elapsed time', () {
      final statOrder = MedicationOrder(
        id: 'ord_stat_admin',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '2',
        unit: 'g',
        route: 'IV',
        frequency: 'STAT',
        scheduleType: MedicationScheduleType.stat,
        isStat: true,
        schedule: MedicationSchedule(kind: ScheduleKind.oneTime),
        course: MedicationCourse(kind: CourseKind.singleDose),
        startAt: baseTime,
        prescribingClinician: 'Dr. Test',
        createdAt: baseTime,
        updatedAt: baseTime,
      );

      final mar = MedicationAdministrationRecord(
        id: 'mar_stat',
        medicationOrderId: statOrder.id,
        patientId: 'p1',
        encounterId: 'e1',
        administeredTime: baseTime.add(const Duration(minutes: 10)),
        administeredBy: 'Nurse',
        status: AdministrationStatus.given,
        createdAt: baseTime,
      );

      final isFinished = MedicationSchedulerService.checkAndCompleteOrderCourse(
        statOrder,
        const [],
        [mar],
        referenceTime: baseTime.add(const Duration(minutes: 15)),
      );
      expect(isFinished, isTrue);
    });

    test('dose-count course completion identifies the chronologically LAST occurrence even when the input list is unsorted', () {
      final order = MedicationOrder(
        id: 'ord_shuffled',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Azithromycin',
        medicationName: 'Azithromycin',
        dose: '500',
        unit: 'mg',
        route: 'PO',
        frequency: 'Q24H',
        schedule: MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24),
        course: MedicationCourse(kind: CourseKind.doseCount, maxDoseCount: 3),
        startAt: baseTime,
        prescribingClinician: 'Dr. Test',
        createdAt: baseTime,
        updatedAt: baseTime,
      );

      final occurrencesInOrder = MedicationSchedulerService.calculateDoseOccurrences(
        order,
        startWindow: baseTime,
        endWindow: baseTime.add(const Duration(days: 10)),
      );
      expect(occurrencesInOrder.length, equals(3));
      final trueLastOccurrence = occurrencesInOrder.last;

      // Deliberately scramble the list before handing it to the completion
      // check — Firestore snapshot order is not guaranteed to be
      // chronological, and the completion check must sort internally
      // rather than trust arrival order.
      final shuffled = [occurrencesInOrder[1], occurrencesInOrder[2], occurrencesInOrder[0]];

      final marForTrueLast = MedicationAdministrationRecord(
        id: 'mar_last',
        medicationOrderId: order.id,
        doseOccurrenceId: trueLastOccurrence.id,
        patientId: 'p1',
        encounterId: 'e1',
        scheduledTime: trueLastOccurrence.scheduledDateTime,
        administeredTime: trueLastOccurrence.scheduledDateTime.add(const Duration(minutes: 5)),
        administeredBy: 'Nurse',
        status: AdministrationStatus.given,
        createdAt: baseTime,
      );

      // Administering only the FIRST occurrence (not the true last) must
      // NOT complete the course — proves the check is keyed off the
      // correctly-identified last occurrence, not an arbitrary list entry.
      final marForFirstOnly = MedicationAdministrationRecord(
        id: 'mar_first',
        medicationOrderId: order.id,
        doseOccurrenceId: occurrencesInOrder.first.id,
        patientId: 'p1',
        encounterId: 'e1',
        scheduledTime: occurrencesInOrder.first.scheduledDateTime,
        administeredTime: occurrencesInOrder.first.scheduledDateTime.add(const Duration(minutes: 5)),
        administeredBy: 'Nurse',
        status: AdministrationStatus.given,
        createdAt: baseTime,
      );

      final completesOnFirstDoseOnly = MedicationSchedulerService.checkAndCompleteOrderCourse(
        order,
        shuffled,
        [marForFirstOnly],
        referenceTime: occurrencesInOrder.first.scheduledDateTime.add(const Duration(hours: 1)),
      );
      expect(completesOnFirstDoseOnly, isFalse);

      final completesOnTrueLastDose = MedicationSchedulerService.checkAndCompleteOrderCourse(
        order,
        shuffled,
        [marForTrueLast],
        referenceTime: trueLastOccurrence.scheduledDateTime.add(const Duration(hours: 1)),
      );
      expect(completesOnTrueLastDose, isTrue);
    });
  });

  group('AdministrationStatus.countsAsAdministered', () {
    test('only given and delayed count as the drug having entered the patient', () {
      expect(AdministrationStatus.given.countsAsAdministered, isTrue);
      expect(AdministrationStatus.delayed.countsAsAdministered, isTrue);
      expect(AdministrationStatus.held.countsAsAdministered, isFalse);
      expect(AdministrationStatus.refused.countsAsAdministered, isFalse);
      expect(AdministrationStatus.missed.countsAsAdministered, isFalse);
      expect(AdministrationStatus.notAvailable.countsAsAdministered, isFalse);
      expect(AdministrationStatus.scheduled.countsAsAdministered, isFalse);
    });
  });
}
