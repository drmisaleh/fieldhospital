import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/repositories/surgery_repository.dart';
import 'package:icrc_fieldhospital/ui/features/surgery/controllers/surgery_controller.dart';

void main() {
  group('SurgicalProcedure & DamageControlRecord Unit Tests', () {
    test('SurgicalProcedure serialization and anatomical properties', () {
      final now = DateTime.now();
      final proc = SurgicalProcedure(
        id: 'proc_101',
        surgeryId: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        procedureName: 'Exploratory Laparotomy & Splenectomy',
        anatomicalRegion: AnatomicalRegion.abdomen,
        laterality: Laterality.na,
        specialty: 'General Surgery',
        isPrimary: true,
        surgeonName: 'Dr. Sarah',
        surgeonId: 'user_doc_1',
        findings: 'Splenic laceration grade IV with 1200mL hemoperitoneum',
        procedureDescription: 'Midline laparotomy, rapid splenectomy, packing RUQ',
        createdBy: 'Dr. Sarah',
        createdAt: now,
        updatedAt: now,
      );

      final map = proc.toMap();
      expect(map['procedure_name'], 'Exploratory Laparotomy & Splenectomy');
      expect(map['anatomical_region'], 'abdomen');
      expect(map['laterality'], 'na');
      expect(map['is_primary'], true);
      expect(map['surgeon_name'], 'Dr. Sarah');

      final restored = SurgicalProcedure.fromMap(map);
      expect(restored.id, 'proc_101');
      expect(restored.procedureName, 'Exploratory Laparotomy & Splenectomy');
      expect(restored.anatomicalRegion, AnatomicalRegion.abdomen);
      expect(restored.laterality, Laterality.na);
      expect(restored.isPrimary, true);
      expect(restored.surgeonName, 'Dr. Sarah');
    });

    test('DamageControlRecord serialization & safety parameters', () {
      final now = DateTime.now();
      final relook = now.add(const Duration(hours: 24));
      const dcs = DamageControlRecord(
        isDamageControl: true,
        phase: 'phase1_initial',
        packsRetained: 4,
        packLocations: 'RUQ Liver Bed (2), Pelvis (2)',
        temporaryClosureMethod: 'Bogota Bag',
        plannedRelookAt: null,
        relookObjectives: 'De-packing, second-look bowel viability check',
      );

      final withRelook = dcs.copyWith(plannedRelookAt: relook);
      expect(withRelook.isDamageControl, true);
      expect(withRelook.packsRetained, 4);
      expect(withRelook.temporaryClosureMethod, 'Bogota Bag');

      final map = withRelook.toMap();
      expect(map['isDamageControl'], true);
      expect(map['packsRetained'], 4);
      expect(map['packLocations'], 'RUQ Liver Bed (2), Pelvis (2)');

      final restored = DamageControlRecord.fromMap(map);
      expect(restored.isDamageControl, true);
      expect(restored.packsRetained, 4);
      expect(restored.packLocations, 'RUQ Liver Bed (2), Pelvis (2)');
      expect(restored.temporaryClosureMethod, 'Bogota Bag');
    });

    test('SurgeryActionOrder multi-procedure getters and DCS accessors', () {
      final now = DateTime.now();
      final proc1 = SurgicalProcedure(
        id: 'proc_1',
        surgeryId: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        procedureName: 'Damage Control Laparotomy',
        anatomicalRegion: AnatomicalRegion.abdomen,
        isPrimary: true,
        createdBy: 'Dr. Sarah',
        createdAt: now,
        updatedAt: now,
      );

      final proc2 = SurgicalProcedure(
        id: 'proc_2',
        surgeryId: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        procedureName: 'Right Femur External Fixation',
        anatomicalRegion: AnatomicalRegion.lowerExtremityRight,
        laterality: Laterality.right,
        specialty: 'Orthopedics',
        surgeonName: 'Dr. Marc',
        isPrimary: false,
        createdBy: 'Dr. Marc',
        createdAt: now,
        updatedAt: now,
      );

      const dcs = DamageControlRecord(
        isDamageControl: true,
        phase: 'phase1_initial',
        packsRetained: 3,
        packLocations: 'Peri-hepatic space (3)',
        temporaryClosureMethod: 'Negative Pressure / VAC',
      );

      final surgery = SurgeryActionOrder(
        id: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        planId: 'plan_1',
        requestedBy: 'Dr. Sarah',
        createdAt: now,
        updatedAt: now,
        procedureName: 'Polytrauma Damage Control Surgery',
        procedures: [proc1, proc2],
        damageControl: dcs,
      );

      expect(surgery.isDamageControl, true);
      expect(surgery.effectiveDamageControl.packsRetained, 3);
      expect(surgery.primaryProcedure?.procedureName, 'Damage Control Laparotomy');
      expect(
        surgery.displayProcedureNames,
        'Damage Control Laparotomy, Right Femur External Fixation',
      );
    });

    test('SurgeryActionOrder urgency and sequence serialization & getters', () {
      final now = DateTime.now();
      final surgery = SurgeryActionOrder(
        id: 'surg_seq_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        planId: 'plan_1',
        procedureName: 'Exploratory Laparotomy',
        urgency: 'emergency',
        sequence: 3,
        createdAt: now,
        updatedAt: now,
      );

      expect(surgery.urgency, 'emergency');
      expect(surgery.sequence, 3);
      expect(surgery.urgencyDisplay, 'Emergency');
      expect(surgery.sequenceTag, '#3');
      expect(surgery.urgencyColor, const Color(0xFFDC2626));

      final map = surgery.toMap();
      expect(map['priority'], isNull);
      expect(map['urgency'], 'emergency');
      expect(map['sequence'], 3);

      final restored = SurgeryActionOrder.fromMap(map);
      expect(restored.urgency, 'emergency');
      expect(restored.sequence, 3);
      expect(restored.sequenceTag, '#3');
      expect(restored.urgencyDisplay, 'Emergency');

      final copied = restored.copyWith(sequence: 5, urgency: 'elective');
      expect(copied.sequence, 5);
      expect(copied.urgency, 'elective');
      expect(copied.urgencyDisplay, 'Elective');
      expect(copied.sequenceTag, '#5');
    });

    test('MockDatabaseService CRUD on surgery procedures', () async {
      final db = MockDatabaseService();
      final now = DateTime.now();

      final proc = SurgicalProcedure(
        id: 'p_test',
        surgeryId: 's_test',
        patientId: 'pat_test',
        encounterId: 'enc_test',
        procedureName: 'Debridement and Fasciotomy',
        anatomicalRegion: AnatomicalRegion.lowerExtremityLeft,
        laterality: Laterality.left,
        createdBy: 'Dr. Alex',
        createdAt: now,
        updatedAt: now,
      );

      final id = await db.addSurgeryProcedure(proc);
      expect(id, isNotEmpty);

      final streamList = await db.getSurgeryProceduresStream('s_test').first;
      expect(streamList.length, 1);
      expect(streamList.first.procedureName, 'Debridement and Fasciotomy');

      final updated = streamList.first.copyWith(
        findings: 'Clean compartmental release, viable musculature',
      );
      await db.updateSurgeryProcedure(updated);

      final updatedList = await db.getSurgeryProceduresStream('s_test').first;
      expect(updatedList.first.findings, 'Clean compartmental release, viable musculature');

      await db.deleteSurgeryProcedure(id);
      final emptyList = await db.getSurgeryProceduresStream('s_test').first;
      expect(emptyList.isEmpty, true);
    });

    test('SurgeryController date and date range filtering', () {
      final now = DateTime(2026, 8, 31, 10, 0);
      final surgeryToday = SurgeryActionOrder(
        id: 'surg_today',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'pl1',
        requestedBy: 'Dr. Sarah',
        createdAt: now,
        updatedAt: now,
        procedureName: 'Appendectomy',
        preferredDate: now,
      );

      final surgeryTomorrow = SurgeryActionOrder(
        id: 'surg_tomorrow',
        patientId: 'p2',
        encounterId: 'e2',
        planId: 'pl2',
        requestedBy: 'Dr. Sarah',
        createdAt: now,
        updatedAt: now,
        procedureName: 'Cholecystectomy',
        preferredDate: now.add(const Duration(days: 1)),
      );

      final surgeryNextWeek = SurgeryActionOrder(
        id: 'surg_next_week',
        patientId: 'p3',
        encounterId: 'e3',
        planId: 'pl3',
        requestedBy: 'Dr. Sarah',
        createdAt: now,
        updatedAt: now,
        procedureName: 'Hernia Repair',
        preferredDate: now.add(const Duration(days: 7)),
      );

      Get.put<AuthService>(MockAuthService());
      final ctrl = SurgeryController(SurgeryRepository(MockDatabaseService()));
      ctrl.onInit();
      ctrl.surgeries.assignAll([surgeryToday, surgeryTomorrow, surgeryNextWeek]);

      // 1. Single date filter (Today)
      ctrl.setDateFilter(DateTime(2026, 8, 31));
      expect(ctrl.filteredSurgeries.length, 1);
      expect(ctrl.filteredSurgeries.first.id, 'surg_today');

      // 2. Date Range filter (Today to Tomorrow)
      ctrl.setDateRangeFilter(DateTime(2026, 8, 31), DateTime(2026, 9, 1));
      expect(ctrl.filteredSurgeries.length, 2);
      expect(ctrl.filteredSurgeries.map((s) => s.id).toList(), ['surg_today', 'surg_tomorrow']);

      // 3. Clear Filters (All Dates)
      ctrl.clearFilters();
      expect(ctrl.filteredSurgeries.length, 3);
    });

    test('SurgeryController OT operational day (8 AM to 8 AM next day) calculation and filtering', () {
      // 1. Operational Day Window calculation tests
      // Case A: 10:00 AM on Aug 31 -> Operational day is Aug 31 08:00 to Sep 1 08:00
      final anchorDaytime = DateTime(2026, 8, 31, 10, 0);
      final startDaytime = SurgeryController.getOperationalDayStart(anchorDaytime);
      final endDaytime = SurgeryController.getOperationalDayEnd(anchorDaytime);
      expect(startDaytime, DateTime(2026, 8, 31, 8, 0, 0));
      expect(endDaytime, DateTime(2026, 9, 1, 8, 0, 0));

      // Case B: 06:30 AM on Sep 1 -> Operational day is Aug 31 08:00 to Sep 1 08:00
      final anchorEarlyMorning = DateTime(2026, 9, 1, 6, 30);
      final startEarly = SurgeryController.getOperationalDayStart(anchorEarlyMorning);
      final endEarly = SurgeryController.getOperationalDayEnd(anchorEarlyMorning);
      expect(startEarly, DateTime(2026, 8, 31, 8, 0, 0));
      expect(endEarly, DateTime(2026, 9, 1, 8, 0, 0));

      // Case C: 08:00 AM on Sep 1 -> New operational day starts Sep 1 08:00 to Sep 2 08:00
      final anchorShiftChange = DateTime(2026, 9, 1, 8, 0);
      final startShift = SurgeryController.getOperationalDayStart(anchorShiftChange);
      final endShift = SurgeryController.getOperationalDayEnd(anchorShiftChange);
      expect(startShift, DateTime(2026, 9, 1, 8, 0, 0));
      expect(endShift, DateTime(2026, 9, 2, 8, 0, 0));

      // 2. Operational live filtering & Carry-Over Safety test
      final opStart = SurgeryController.getOperationalDayStart();
      final surgInWindowDay = SurgeryActionOrder(
        id: 'surg_day',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'pl1',
        requestedBy: 'Dr. Sarah',
        createdAt: opStart,
        updatedAt: opStart,
        procedureName: 'Appendectomy',
        preferredDate: opStart.add(const Duration(hours: 4)), // 12:00 PM
      );

      final surgInWindowNight = SurgeryActionOrder(
        id: 'surg_night',
        patientId: 'p2',
        encounterId: 'e2',
        planId: 'pl2',
        requestedBy: 'Dr. Sarah',
        createdAt: opStart,
        updatedAt: opStart,
        procedureName: 'Emergency Laparotomy',
        preferredDate: opStart.add(const Duration(hours: 18)), // 02:00 AM next day
      );

      // Active Carry-over from previous shift (scheduled at 5:00 AM, still in OT / PACU)
      final surgActiveCarryover = SurgeryActionOrder(
        id: 'surg_carryover',
        patientId: 'p3',
        encounterId: 'e3',
        planId: 'pl3',
        requestedBy: 'Dr. Sarah',
        createdAt: opStart.subtract(const Duration(hours: 3)),
        updatedAt: opStart.subtract(const Duration(hours: 3)),
        procedureName: 'Complex Vascular Repair',
        preferredDate: opStart.subtract(const Duration(hours: 3)),
        status: SurgeryStatus.inProgress.name,
      );

      // Past completed surgery from previous shift (must NOT leak into live view)
      final surgPastCompleted = SurgeryActionOrder(
        id: 'surg_past_completed',
        patientId: 'p4',
        encounterId: 'e4',
        planId: 'pl4',
        requestedBy: 'Dr. Sarah',
        createdAt: opStart.subtract(const Duration(hours: 4)),
        updatedAt: opStart.subtract(const Duration(hours: 2)),
        procedureName: 'Hernia Repair',
        preferredDate: opStart.subtract(const Duration(hours: 4)),
        status: SurgeryStatus.completed.name,
      );

      // Early morning pending surgery for today (e.g. 7:00 AM)
      final surgEarlyMorningScheduled = SurgeryActionOrder(
        id: 'surg_early_sched',
        patientId: 'p5',
        encounterId: 'e5',
        planId: 'pl5',
        requestedBy: 'Dr. Sarah',
        createdAt: opStart,
        updatedAt: opStart,
        procedureName: 'Early Morning Debridement',
        preferredDate: DateTime(opStart.year, opStart.month, opStart.day, 7, 0),
        status: SurgeryStatus.scheduled.name,
      );

      // Tomorrow's next shift surgery (8:15 AM next day)
      final surgNextShift = SurgeryActionOrder(
        id: 'surg_next',
        patientId: 'p6',
        encounterId: 'e6',
        planId: 'pl6',
        requestedBy: 'Dr. Sarah',
        createdAt: opStart,
        updatedAt: opStart,
        procedureName: 'Orthopedic Debridement',
        preferredDate: opStart.add(const Duration(hours: 24, minutes: 15)),
      );

      final ctrl = SurgeryController(SurgeryRepository(MockDatabaseService()));
      ctrl.onInit();
      ctrl.surgeries.assignAll([
        surgInWindowDay,
        surgInWindowNight,
        surgActiveCarryover,
        surgPastCompleted,
        surgEarlyMorningScheduled,
        surgNextShift,
      ]);

      // When in Live Today Mode:
      ctrl.setLiveTodayFilter();
      expect(ctrl.isLiveToday.value, true);

      final filteredIds = ctrl.filteredSurgeries.map((s) => s.id).toSet();
      // Should include shift daytime, shift nighttime, active carryover, and early morning pending
      expect(filteredIds.contains('surg_day'), true);
      expect(filteredIds.contains('surg_night'), true);
      expect(filteredIds.contains('surg_carryover'), true);
      expect(filteredIds.contains('surg_early_sched'), true);

      // Should exclude completed past shift and next shift
      expect(filteredIds.contains('surg_past_completed'), false);
      expect(filteredIds.contains('surg_next'), false);

      // Verify isShiftCarryover helper
      expect(ctrl.isShiftCarryover(surgActiveCarryover), true);
      expect(ctrl.isShiftCarryover(surgInWindowDay), false);
    });
  });
}

