import 'clinical_action_models.dart';

// What a one-tap STAT drug brings with it, beside its own dose: the second
// half of a regimen the preset is only the start of (stat_fluid_orders.dart
// is the same for fluids and blood).

/// Tranexamic acid in trauma (CRASH-2): 1 g over 10 minutes, then 1 g over
/// 8 hours, started within 3 hours of injury. The preset gave the first
/// gram only.
const txaWindow = Duration(hours: 3);

/// The 8-hour gram after the loading dose: 1 g in 100 mL 0.9% sodium
/// chloride at 12.5 mL/h, held until the nurse starts it at the bedside (as
/// every new infusion is), and finished after 8 hours.
MedicationActionOrder txaMaintenanceOrder({
  required String patientId,
  required String encounterId,
  required DateTime now,
  String? requestedById,
  String? injuryNote,
}) =>
    MedicationActionOrder.fromMedicationOrder(
      MedicationOrder(
        id: '',
        patientId: patientId,
        encounterId: encounterId,
        planId: '',
        medicationId: 'Tranexamic acid',
        medicationName: 'Tranexamic acid',
        dose: '1',
        unit: 'g',
        route: 'IV',
        schedule: const MedicationSchedule(
          kind: ScheduleKind.continuous,
          infusionRate: '12.5 mL/hr',
          concentration: '1 g in 100 mL',
          carrierFluid: '0.9% sodium chloride',
          dosingUnit: 'mL/hr',
        ),
        course: const MedicationCourse(kind: CourseKind.duration, durationHours: 8),
        startAt: now,
        priority: ActionPriority.stat,
        instructions: [
          'After the 1 g loading dose: 1 g in 100 mL 0.9% sodium chloride over 8 hours (12.5 mL/h).',
          ?injuryNote,
        ].join(' '),
        status: MedicationOrderStatus.onHold,
        infusionState: const MedicationInfusionState(status: 'paused', pausedAtRate: '12.5 mL/hr'),
        createdAt: now,
        updatedAt: now,
      ),
      requestedById: requestedById,
    );

/// Human tetanus immunoglobulin for a tetanus-prone wound in someone whose
/// immunisation is incomplete or not known: 250 IU IM, beside the toxoid
/// but not into the same limb.
MedicationActionOrder tetanusImmunoglobulinOrder({
  required String patientId,
  required String encounterId,
  required DateTime now,
  String? requestedById,
}) =>
    MedicationActionOrder(
      id: '',
      patientId: patientId,
      encounterId: encounterId,
      planId: '',
      requestedById: requestedById,
      createdAt: now,
      updatedAt: now,
      priority: ActionPriority.stat,
      orderType: 'start',
      medication: 'Tetanus immunoglobulin (human)',
      dose: '250 IU',
      route: 'IM',
      frequency: 'STAT',
      indication: 'Tetanus-prone wound, immunisation incomplete or not known',
      instructions: 'Into the other limb from the tetanus toxoid, with a separate syringe.',
      therapyCategory: TherapyCategory.medication,
      status: 'active',
    );
