import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';


void main() {
  group('Robust Medication Scheduling Engine Tests', () {
    final baseTime = DateTime(2026, 8, 9, 8, 0, 0); // 2026-08-09 08:00

    // -------------------------------------------------------------------------
    // 1. Fixed Intervals (Q4H, Q6H, Q8H, Q12H, Q24H)
    // -------------------------------------------------------------------------
    test('Fixed Intervals - Q8H generates correct occurrences every 8 hours', () {
      final order = MedicationOrder(
        id: 'ord_q8h',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '2',
        unit: 'g',
        route: 'IV',
        frequency: 'Q8H',
        schedule: MedicationSchedule(
          kind: ScheduleKind.fixedInterval,
          intervalHours: 8,
        ),
        course: MedicationCourse(
          kind: CourseKind.duration,
          durationDays: 1, // 24 hours = 3 doses
        ),
        startAt: baseTime,
        prescribingClinician: 'Dr. Test',
        createdAt: baseTime,
        updatedAt: baseTime,
      );

      final occurrences = MedicationSchedulerService.calculateDoseOccurrences(
        order,
        startWindow: baseTime,
        endWindow: baseTime.add(const Duration(hours: 24)),
      );

      expect(occurrences.length, equals(3));
      expect(occurrences[0].scheduledDateTime, equals(baseTime)); // 08:00
      expect(occurrences[1].scheduledDateTime, equals(baseTime.add(const Duration(hours: 8)))); // 16:00
      expect(occurrences[2].scheduledDateTime, equals(baseTime.add(const Duration(hours: 16)))); // 00:00 next day
    });

    test('Fixed Intervals - Q4H generates 6 occurrences in 24 hours', () {
      final order = MedicationOrder(
        id: 'ord_q4h',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Paracetamol',
        medicationName: 'Paracetamol',
        dose: '1',
        unit: 'g',
        route: 'IV',
        frequency: 'Q4H',
        schedule: MedicationSchedule(
          kind: ScheduleKind.fixedInterval,
          intervalHours: 4,
        ),
        course: MedicationCourse(
          kind: CourseKind.duration,
          durationDays: 1,
        ),
        startAt: baseTime,
        prescribingClinician: 'Dr. Test',
        createdAt: baseTime,
        updatedAt: baseTime,
      );

      final occurrences = MedicationSchedulerService.calculateDoseOccurrences(
        order,
        startWindow: baseTime,
        endWindow: baseTime.add(const Duration(hours: 24)),
      );

      expect(occurrences.length, equals(6));
    });

    // -------------------------------------------------------------------------
    // 2. Fixed Clock Times & Midnight Crossing
    // -------------------------------------------------------------------------
    test('Fixed Clock Times - 08:00, 14:00, 20:00 schedule generation', () {
      final order = MedicationOrder(
        id: 'ord_fixed_times',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Metronidazole',
        medicationName: 'Metronidazole',
        dose: '500',
        unit: 'mg',
        route: 'IV',
        frequency: 'TID',
        schedule: MedicationSchedule(
          kind: ScheduleKind.fixedTimes,
          clockTimes: ['08:00', '14:00', '20:00'],
        ),
        course: MedicationCourse(
          kind: CourseKind.duration,
          durationDays: 1,
        ),
        startAt: baseTime,
        prescribingClinician: 'Dr. Test',
        createdAt: baseTime,
        updatedAt: baseTime,
      );

      final occurrences = MedicationSchedulerService.calculateDoseOccurrences(
        order,
        startWindow: baseTime,
        endWindow: baseTime.add(const Duration(hours: 24)),
      );

      expect(occurrences.length, equals(3));
      expect(occurrences[0].scheduledDateTime.hour, equals(8));
      expect(occurrences[1].scheduledDateTime.hour, equals(14));
      expect(occurrences[2].scheduledDateTime.hour, equals(20));
    });

    // -------------------------------------------------------------------------
    // 3. Duration & Course End Boundaries
    // -------------------------------------------------------------------------
    test('Duration - 7 days Q24H produces exactly 7 scheduled doses', () {
      final order = MedicationOrder(
        id: 'ord_7day',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '2',
        unit: 'g',
        route: 'IV',
        frequency: 'Q24H',
        schedule: MedicationSchedule(
          kind: ScheduleKind.fixedInterval,
          intervalHours: 24,
        ),
        course: MedicationCourse(
          kind: CourseKind.duration,
          durationDays: 7,
        ),
        startAt: baseTime,
        prescribingClinician: 'Dr. Test',
        createdAt: baseTime,
        updatedAt: baseTime,
      );

      final occurrences = MedicationSchedulerService.calculateDoseOccurrences(
        order,
        startWindow: baseTime,
        endWindow: baseTime.add(const Duration(days: 10)),
      );

      expect(occurrences.length, equals(7));
      expect(occurrences.first.scheduledDateTime, equals(baseTime));
      expect(occurrences.last.scheduledDateTime, equals(baseTime.add(const Duration(days: 6))));
    });

    // -------------------------------------------------------------------------
    // 4. Dose Count Based Courses & Auto-Completion
    // -------------------------------------------------------------------------
    test('Dose Count - 5 doses course produces exactly 5 occurrences and auto-completes', () {
      final order = MedicationOrder(
        id: 'ord_5doses',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Azithromycin',
        medicationName: 'Azithromycin',
        dose: '500',
        unit: 'mg',
        route: 'PO',
        frequency: 'Q24H',
        schedule: MedicationSchedule(
          kind: ScheduleKind.fixedInterval,
          intervalHours: 24,
        ),
        course: MedicationCourse(
          kind: CourseKind.doseCount,
          maxDoseCount: 5,
        ),
        startAt: baseTime,
        prescribingClinician: 'Dr. Test',
        createdAt: baseTime,
        updatedAt: baseTime,
      );

      final occurrences = MedicationSchedulerService.calculateDoseOccurrences(
        order,
        startWindow: baseTime,
        endWindow: baseTime.add(const Duration(days: 10)),
      );

      expect(occurrences.length, equals(5));

      // Test Auto-Completion evaluation after 5th dose given
      final lastOcc = occurrences.last;
      final marRecords = [
        MedicationAdministrationRecord(
          id: 'mar_5',
          medicationOrderId: order.id,
          doseOccurrenceId: lastOcc.id,
          patientId: 'p1',
          encounterId: 'e1',
          scheduledTime: lastOcc.scheduledDateTime,
          administeredTime: lastOcc.scheduledDateTime.add(const Duration(minutes: 10)),
          administeredBy: 'Nurse Joy',
          status: AdministrationStatus.given,
          createdAt: baseTime,
        )
      ];

      final isCompleted = MedicationSchedulerService.checkAndCompleteOrderCourse(
        order,
        occurrences,
        marRecords,
        referenceTime: lastOcc.scheduledDateTime.add(const Duration(hours: 1)),
      );

      expect(isCompleted, isTrue);
    });

    // -------------------------------------------------------------------------
    // 5. PRN Rules & Availability Cooldown
    // -------------------------------------------------------------------------
    test('PRN - Minimum interval and 24-hour max dose enforcement', () {
      final prnOrder = MedicationOrder(
        id: 'ord_prn',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Morphine',
        medicationName: 'Morphine',
        dose: '5',
        unit: 'mg',
        route: 'IV',
        frequency: 'PRN Q4H',
        scheduleType: MedicationScheduleType.prn,
        schedule: MedicationSchedule(
          kind: ScheduleKind.prn,
          minIntervalMinutes: 240, // 4 hours
          maxDosesPer24h: 3,
          prnIndication: 'Severe Pain',
        ),
        startAt: baseTime,
        prescribingClinician: 'Dr. Test',
        createdAt: baseTime,
        updatedAt: baseTime,
      );

      // 1. Initial Check -> Available
      var avail = MedicationSchedulerService.isPrnAvailable(
        prnOrder,
        [],
        referenceTime: baseTime,
      );
      expect(avail.isAvailable, isTrue);
      expect(avail.remainingDoses24h, equals(3));

      // 2. Administer Dose 1 at 08:00
      final mar1 = MedicationAdministrationRecord(
        id: 'mar_prn_1',
        medicationOrderId: prnOrder.id,
        patientId: 'p1',
        encounterId: 'e1',
        administeredTime: baseTime,
        administeredBy: 'Nurse',
        status: AdministrationStatus.given,
        createdAt: baseTime,
      );

      // Check 2 hours later (10:00) -> Unavailable due to 4h min interval cooldown
      avail = MedicationSchedulerService.isPrnAvailable(
        prnOrder,
        [mar1],
        referenceTime: baseTime.add(const Duration(hours: 2)),
      );
      expect(avail.isAvailable, isFalse);
      expect(avail.reason, contains('cooldown active'));

      // Check 5 hours later (13:00) -> Available again
      avail = MedicationSchedulerService.isPrnAvailable(
        prnOrder,
        [mar1],
        referenceTime: baseTime.add(const Duration(hours: 5)),
      );
      expect(avail.isAvailable, isTrue);
      expect(avail.remainingDoses24h, equals(2));
    });

    // -------------------------------------------------------------------------
    // 6. One-Time / STAT Medication Orders
    // -------------------------------------------------------------------------
    test('STAT - Generates exactly one occurrence at start time', () {
      final statOrder = MedicationOrder(
        id: 'ord_stat',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Adrenaline',
        medicationName: 'Adrenaline',
        dose: '1',
        unit: 'mg',
        route: 'IV',
        frequency: 'STAT',
        scheduleType: MedicationScheduleType.stat,
        schedule: MedicationSchedule(kind: ScheduleKind.oneTime),
        course: MedicationCourse(kind: CourseKind.singleDose),
        isStat: true,
        priority: ActionPriority.stat,
        startAt: baseTime,
        prescribingClinician: 'Dr. ER',
        createdAt: baseTime,
        updatedAt: baseTime,
      );

      final occurrences = MedicationSchedulerService.calculateDoseOccurrences(
        statOrder,
        startWindow: baseTime,
        endWindow: baseTime.add(const Duration(days: 7)),
      );

      expect(occurrences.length, equals(1));
      expect(occurrences.first.scheduledDateTime, equals(baseTime));
    });

    // -------------------------------------------------------------------------
    // 7. Order Discontinuation & Regimen Modifications
    // -------------------------------------------------------------------------
    test('Discontinue Order - Future occurrences marked cancelled, past remains intact', () {
      final discontinuedAt = baseTime.add(const Duration(hours: 4)); // 12:00 PM
      final order = MedicationOrder(
        id: 'ord_disc',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Furosemide',
        medicationName: 'Furosemide',
        dose: '40',
        unit: 'mg',
        route: 'IV',
        frequency: 'Q8H',
        schedule: MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8),
        startAt: baseTime,
        prescribingClinician: 'Dr. Test',
        createdAt: baseTime,
        updatedAt: discontinuedAt,
        status: MedicationOrderStatus.discontinued,
        discontinuedAt: discontinuedAt,
        discontinuedBy: 'Dr. Test',
        discontinueReason: 'Renal function changed',
      );

      final occurrences = MedicationSchedulerService.calculateDoseOccurrences(
        order,
        startWindow: baseTime,
        endWindow: baseTime.add(const Duration(hours: 24)),
      );

      expect(occurrences.length, equals(3));
      expect(occurrences[0].status, equals(DoseOccurrenceStatus.scheduled)); // 08:00 (before 12:00 discontinue)
      expect(occurrences[1].status, equals(DoseOccurrenceStatus.cancelled)); // 16:00 (after 12:00 discontinue)
      expect(occurrences[2].status, equals(DoseOccurrenceStatus.cancelled)); // 00:00 (after 12:00 discontinue)
    });

    // -------------------------------------------------------------------------
    // 8. Idempotency & Duplicate Prevention
    // -------------------------------------------------------------------------
    test('Idempotency - Running occurrence generator N times produces identical deterministic IDs', () {
      final order = MedicationOrder(
        id: 'ord_idempotent',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Amoxicillin',
        medicationName: 'Amoxicillin',
        dose: '500',
        unit: 'mg',
        route: 'PO',
        frequency: 'Q12H',
        schedule: MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 12),
        startAt: baseTime,
        prescribingClinician: 'Dr. Test',
        createdAt: baseTime,
        updatedAt: baseTime,
      );

      final run1 = MedicationSchedulerService.calculateDoseOccurrences(order, startWindow: baseTime, endWindow: baseTime.add(const Duration(days: 2)));
      final run2 = MedicationSchedulerService.calculateDoseOccurrences(order, startWindow: baseTime, endWindow: baseTime.add(const Duration(days: 2)));
      final run3 = MedicationSchedulerService.calculateDoseOccurrences(order, startWindow: baseTime, endWindow: baseTime.add(const Duration(days: 2)));

      expect(run1.length, equals(run2.length));
      expect(run2.length, equals(run3.length));

      for (int i = 0; i < run1.length; i++) {
        expect(run1[i].id, equals(run2[i].id));
        expect(run2[i].id, equals(run3[i].id));
        expect(run1[i].scheduledDateTime, equals(run2[i].scheduledDateTime));
      }
    });

    // -------------------------------------------------------------------------
    // 9. Clinical Plan Action State Transitions (HOLD, RESUME, STOP, ADJUST)
    // -------------------------------------------------------------------------
    test('Clinical Plan Actions - HOLD, RESUME, STOP update target order without creating duplicates', () async {
      final db = MockDatabaseService();
      final now = DateTime.now();

      // 1. Create an active order
      final initialOrder = MedicationOrder(
        id: 'ord_target_1',
        patientId: 'p100',
        encounterId: 'e100',
        planId: 'p_initial',
        medicationId: 'Ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '1',
        unit: 'g',
        route: 'IV',
        frequency: 'Q12H',
        scheduleType: MedicationScheduleType.scheduled,
        startAt: now,
        prescribingClinician: 'Dr. Test',
        createdAt: now,
        updatedAt: now,
      );
      await db.createMedicationOrder(initialOrder);

      // Verify order exists as active
      var activeList = await db.getMedicationOrdersForEncounterOnce('e100');
      expect(activeList.length, equals(1));
      expect(activeList.first.status, equals(MedicationOrderStatus.active));

      // 2. Stage HOLD action in plan
      final holdPlan = ClinicalPlan(
        id: 'plan_hold',
        patientId: 'p100',
        encounterId: 'e100',
        title: 'Hold Plan',
        planType: PlanType.initialManagement,
        summary: 'Testing hold',
        createdBy: 'Dr. Test',
        createdAt: now,
        updatedAt: now,
      );
      final holdAction = MedicationActionOrder(
        id: 'ord_target_1',
        patientId: 'p100',
        encounterId: 'e100',
        planId: 'plan_hold',
        requestedBy: 'Dr. Test',
        createdAt: now,
        updatedAt: now,
        priority: ActionPriority.urgent,
        orderType: 'hold',
        medication: 'Ceftriaxone',
        dose: '1 g',
        route: 'IV',
        frequency: 'Q12H',
        indication: 'Hold Reason: High creatinine',
        underlyingOrder: initialOrder,
      );
      await db.createClinicalPlanWithActions(plan: holdPlan, actions: [holdAction]);

      // Verify target order is HELD and NO duplicate order was added
      activeList = await db.getMedicationOrdersForEncounterOnce('e100');
      expect(activeList.length, equals(1));
      expect(activeList.first.id, equals('ord_target_1'));
      expect(activeList.first.status, equals(MedicationOrderStatus.onHold));

      // 3. Stage RESUME action in plan
      final resumePlan = ClinicalPlan(
        id: 'plan_resume',
        patientId: 'p100',
        encounterId: 'e100',
        title: 'Resume Plan',
        planType: PlanType.initialManagement,
        summary: 'Testing resume',
        createdBy: 'Dr. Test',
        createdAt: now,
        updatedAt: now,
      );
      final resumeAction = MedicationActionOrder(
        id: 'ord_target_1',
        patientId: 'p100',
        encounterId: 'e100',
        planId: 'plan_resume',
        requestedBy: 'Dr. Test',
        createdAt: now,
        updatedAt: now,
        priority: ActionPriority.urgent,
        orderType: 'resume',
        medication: 'Ceftriaxone',
        dose: '1 g',
        route: 'IV',
        frequency: 'Q12H',
        indication: 'Resume Notes: Renal function recovered',
        underlyingOrder: activeList.first,
      );
      await db.createClinicalPlanWithActions(plan: resumePlan, actions: [resumeAction]);

      // Verify target order is ACTIVE again and NO duplicate order was added
      activeList = await db.getMedicationOrdersForEncounterOnce('e100');
      expect(activeList.length, equals(1));
      expect(activeList.first.id, equals('ord_target_1'));
      expect(activeList.first.status, equals(MedicationOrderStatus.active));

      // 4. Stage STOP action in plan
      final stopPlan = ClinicalPlan(
        id: 'plan_stop',
        patientId: 'p100',
        encounterId: 'e100',
        title: 'Stop Plan',
        planType: PlanType.initialManagement,
        summary: 'Testing stop',
        createdBy: 'Dr. Test',
        createdAt: now,
        updatedAt: now,
      );
      final stopAction = MedicationActionOrder(
        id: 'ord_target_1',
        patientId: 'p100',
        encounterId: 'e100',
        planId: 'plan_stop',
        requestedBy: 'Dr. Test',
        createdAt: now,
        updatedAt: now,
        priority: ActionPriority.routine,
        orderType: 'stop',
        medication: 'Ceftriaxone',
        dose: '1 g',
        route: 'IV',
        frequency: 'Q12H',
        indication: 'Stop Reason: Course complete',
        underlyingOrder: activeList.first,
      );

      await db.createClinicalPlanWithActions(plan: stopPlan, actions: [stopAction]);

      // Verify target order is DISCONTINUED and NO duplicate order was added
      activeList = await db.getMedicationOrdersForEncounterOnce('e100');
      expect(activeList.length, equals(1));
      expect(activeList.first.id, equals('ord_target_1'));
      expect(activeList.first.status, equals(MedicationOrderStatus.discontinued));

    });
  });
}

