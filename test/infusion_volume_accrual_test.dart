import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/services/clinical_plan_templates.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';

void main() {
  group('MedicationInfusionState.mlPerHour', () {
    test('reads a volume rate as it stands', () {
      expect(MedicationInfusionState.mlPerHour('125 mL/hr'), 125);
      expect(MedicationInfusionState.mlPerHour('100 ml/h'), 100);
    });

    test('divides a drug rate by the dose over the bag volume', () {
      // Heparin 25,000 units in 250 mL = 100 units/mL.
      expect(
        MedicationInfusionState.mlPerHour('1000 units/hr',
            dose: '25000', unit: 'units', carrierFluid: '250 mL Normal Saline 0.9%'),
        closeTo(10, 1e-9),
      );
      expect(
        MedicationInfusionState.mlPerHour('5 units/hr',
            dose: '100', unit: 'units', carrierFluid: '100 mL Normal Saline 0.9%'),
        closeTo(5, 1e-9),
      );
    });

    test('prefers a stated concentration, and converts mass units', () {
      expect(
        MedicationInfusionState.mlPerHour('10 mg/hr',
            concentration: '1 mg/mL', dose: '1000', unit: 'mg'),
        closeTo(10, 1e-9),
      );
      // 4 mg in 50 mL = 80 mcg/mL; 8 mcg/min = 480 mcg/hr = 6 mL/hr.
      expect(
        MedicationInfusionState.mlPerHour('8 mcg/min',
            dose: '4', unit: 'mg', carrierFluid: '50 mL D5W'),
        closeTo(6, 1e-9),
      );
    });

    test('is null when the volume cannot be known', () {
      // Weight-based.
      expect(
        MedicationInfusionState.mlPerHour('0.05 mcg/kg/min',
            dose: '4', unit: 'mg', carrierFluid: '50 mL D5W'),
        isNull,
      );
      // Neat, with no concentration stated.
      expect(
        MedicationInfusionState.mlPerHour('25 mg/hr',
            dose: '1000', unit: 'mg', carrierFluid: 'None / Neat'),
        isNull,
      );
      // Units that don't convert.
      expect(
        MedicationInfusionState.mlPerHour('5 units/hr',
            dose: '100', unit: 'mg', carrierFluid: '100 mL Normal Saline 0.9%'),
        isNull,
      );
      expect(MedicationInfusionState.mlPerHour(null), isNull);
    });
  });

  group('MedicationInfusionState.totalVolumeAt', () {
    final since = DateTime(2026, 9, 11, 8);

    test('adds the running rate over the time since the run began', () {
      final state = MedicationInfusionState(
        status: 'running',
        rateMlPerHr: 100,
        runningSince: since,
        totalVolumeInfusedMl: 50,
      );
      expect(state.totalVolumeAt(since.add(const Duration(minutes: 90))),
          closeTo(200, 1e-9));
    });

    test('counts nothing while paused, or at a rate with no volume', () {
      expect(
        const MedicationInfusionState(status: 'paused', totalVolumeInfusedMl: 50)
            .totalVolumeAt(since),
        50,
      );
      expect(
        MedicationInfusionState(status: 'running', runningSince: since)
            .totalVolumeAt(since.add(const Duration(hours: 1))),
        isNull,
      );
    });

    test('refuses an event timed before the run began', () {
      final state = MedicationInfusionState(
          status: 'running', rateMlPerHr: 100, runningSince: since);
      expect(() => state.totalVolumeAt(since.subtract(const Duration(minutes: 1))),
          throwsStateError);
    });

    test('survives a round trip through the infusion_state map', () {
      final state = MedicationInfusionState(
          status: 'running', rateMlPerHr: 100, runningSince: since);
      final restored = MedicationInfusionState.fromMap(state.toMap());
      expect(restored.rateMlPerHr, 100);
      expect(restored.runningSince, since);
    });
  });

  group('Order-set fluids', () {
    final medications = ClinicalPlanTemplates.getAvailableOrderSets()
        .expand((set) => set.actionBuilder(
              patientId: 'p',
              encounterId: 'e',
              planId: 'plan',
              clinicianName: 'Dr Test',
            ))
        .whereType<MedicationActionOrder>()
        .toList();

    test('a stat bolus is one dose, not a daily order', () {
      final bolus = medications
          .firstWhere((m) => m.frequency == 'Stat Bolus')
          .toMedicationOrder();
      expect(bolus.schedule.kind, ScheduleKind.oneTime);
      expect(bolus.course.kind, CourseKind.singleDose);
    });

    test('a mL/hr rate is a continuous infusion, waiting on hold to be started', () {
      final fluid = medications
          .firstWhere((m) => m.frequency == '125 mL/hr')
          .toMedicationOrder();
      expect(fluid.schedule.kind, ScheduleKind.continuous);
      expect(fluid.infusionRate, '125 mL/hr');
      expect(fluid.status, MedicationOrderStatus.onHold);
      expect(fluid.currentInfusionStatus, 'paused');
    });

    test('no template medication falls through to once daily by accident', () {
      for (final m in medications) {
        final schedule = m.toMedicationOrder().schedule;
        if (schedule.kind == ScheduleKind.fixedInterval && schedule.intervalHours == 24) {
          expect(m.frequency.toLowerCase(), anyOf('q24h', 'qd', 'daily', 'once'),
              reason: '"${m.frequency}" on ${m.medication} became Q24H');
        }
      }
    });
  });

  group('recordContinuousInfusionAction counts the volume infused', () {
    setUp(Get.reset);

    Future<(MockDatabaseService, MedicationController, String)> prescribeSaline() async {
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'p_vol', encounterId: 'e_vol');
      final now = DateTime.now();
      final orderId = await medCtrl.prescribeMedication(MedicationOrder(
        id: '',
        patientId: 'p_vol',
        encounterId: 'e_vol',
        planId: '',
        medicationId: 'ns',
        medicationName: 'Maintenance 0.9% Saline',
        dose: '1000',
        unit: 'mL',
        route: 'IV',
        schedule: const MedicationSchedule(
          kind: ScheduleKind.continuous,
          infusionRate: '100 mL/hr',
          dosingUnit: 'mL/hr',
          carrierFluid: 'None / Neat',
        ),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      ));
      return (db, medCtrl, orderId);
    }

    Future<MedicationOrder> reload(MockDatabaseService db, String orderId) async =>
        (await db.getMedicationOrdersForEncounterOnce('e_vol'))
            .firstWhere((o) => o.id == orderId);

    test('across start, titrate, pause, resume and stop', () async {
      final (db, medCtrl, orderId) = await prescribeSaline();
      final t0 = DateTime.now().subtract(const Duration(hours: 4));

      Future<void> event(String type, String rate, Duration at) =>
          medCtrl.recordContinuousInfusionAction(
            medicationOrderId: orderId,
            patientId: 'p_vol',
            encounterId: 'e_vol',
            actionType: type,
            rate: rate,
            actionTime: t0.add(at),
          );

      await event('start', '100 mL/hr', Duration.zero);
      var order = await reload(db, orderId);
      expect(order.infusionState?.rateMlPerHr, 100);
      expect(order.infusionState?.runningSince, t0);

      await event('titrate', '150 mL/hr', const Duration(hours: 1));
      expect((await reload(db, orderId)).totalVolumeInfusedMl, closeTo(100, 1e-6));

      await event('pause', '150 mL/hr', const Duration(hours: 2));
      order = await reload(db, orderId);
      expect(order.totalVolumeInfusedMl, closeTo(250, 1e-6));
      expect(order.infusionState?.runningSince, isNull);

      // The paused hour counts nothing.
      await event('resume', '150 mL/hr', const Duration(hours: 3));
      expect((await reload(db, orderId)).totalVolumeInfusedMl, closeTo(250, 1e-6));

      await event('stop', '150 mL/hr', const Duration(hours: 3, minutes: 30));
      order = await reload(db, orderId);
      expect(order.totalVolumeInfusedMl, closeTo(325, 1e-6));
      expect(order.status, MedicationOrderStatus.discontinued);
      expect(order.infusionState?.status, 'stopped');
      expect(order.infusionState?.rateMlPerHr, isNull);

      // One trail entry per event, after the prescription's ADD.
      final trail = await db.getMedicationOrderActionsStream(orderId).first;
      expect(trail.length, 6);
    });

    test('refuses an event timed before the run began, and writes nothing', () async {
      final (db, medCtrl, orderId) = await prescribeSaline();
      final t0 = DateTime.now().subtract(const Duration(hours: 1));

      await medCtrl.recordContinuousInfusionAction(
        medicationOrderId: orderId,
        patientId: 'p_vol',
        encounterId: 'e_vol',
        actionType: 'start',
        rate: '100 mL/hr',
        actionTime: t0,
      );

      await expectLater(
        medCtrl.recordContinuousInfusionAction(
          medicationOrderId: orderId,
          patientId: 'p_vol',
          encounterId: 'e_vol',
          actionType: 'titrate',
          rate: '120 mL/hr',
          actionTime: t0.subtract(const Duration(minutes: 10)),
        ),
        throwsStateError,
      );

      final order = await reload(db, orderId);
      expect(order.currentInfusionRate, '100 mL/hr');
      final trail = await db.getMedicationOrderActionsStream(orderId).first;
      expect(trail.length, 2); // ADD and START only.
    });
  });
}
