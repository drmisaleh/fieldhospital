import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/plan_orders.dart';

/// A plan's card lists its orders from the encounter's lists and the plan's
/// medication log, instead of three live queries of its own. These pin that
/// the list is the one those queries gave.
void main() {
  final t0 = DateTime(2026, 9, 29, 8);

  MedicationOrder ceftriaxone({
    required String planId,
    MedicationOrderStatus status = MedicationOrderStatus.active,
  }) => MedicationOrder(
    id: 'med1',
    patientId: 'p1',
    encounterId: 'e1',
    planId: planId,
    medicationId: 'ceftriaxone',
    medicationName: 'Ceftriaxone',
    dose: '1',
    unit: 'g',
    route: 'IV',
    schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 12),
    course: const MedicationCourse(kind: CourseKind.duration, durationDays: 5),
    status: status,
    startAt: t0,
    createdAt: t0,
    updatedAt: t0,
  );

  /// A medication order as the encounter's stream carries it.
  ClinicalAction asEncounterRow(MedicationOrder order) =>
      MedicationActionOrder.fromMedicationOrder(order);

  MedicationOrderActionLog logged(
    MedicationOrderActionType type, {
    required String planId,
    int minutesLater = 0,
  }) => MedicationOrderActionLog(
    id: 'log_${type.name}',
    medicationOrderId: 'med1',
    medicationName: 'Ceftriaxone',
    actionType: type,
    performedAt: t0.add(Duration(minutes: minutesLater)),
    planId: planId,
  );

  ClinicalAction procedure(String id, String planId) => parseClinicalActionFromMap({
    'id': id,
    'patientId': 'p1',
    'encounterId': 'e1',
    'planId': planId,
    'actionCategory': ActionCategory.procedure.name,
    'procedureName': 'Wound wash',
    'createdAt': '2026-09-29T09:00:00.000Z',
    'updatedAt': '2026-09-29T09:00:00.000Z',
  });

  final plans = [
    ClinicalPlan(
      id: 'plan1',
      patientId: 'p1',
      encounterId: 'e1',
      title: 'Admission plan',
      planType: PlanType.initialManagement,
      createdAt: t0,
      updatedAt: t0,
    ),
    ClinicalPlan(
      id: 'plan2',
      patientId: 'p1',
      encounterId: 'e1',
      title: 'Ward round',
      planType: PlanType.wardRoundPlan,
      createdAt: t0,
      updatedAt: t0,
    ),
  ];

  test('a plan lists its own orders, not another plan\'s', () {
    final orders = planOrders(
      planId: 'plan1',
      encounterActions: [procedure('proc1', 'plan1'), procedure('proc2', 'plan2')],
      logs: const [],
    );
    expect(orders.map((o) => o.id), ['proc1']);
  });

  test('a medication nothing was done to under the plan shows as the order', () {
    final orders = planOrders(
      planId: 'plan1',
      encounterActions: [asEncounterRow(ceftriaxone(planId: 'plan1'))],
      logs: const [],
    );
    expect(orders.single, isA<MedicationActionOrder>());
    expect(orders.single.status, 'active');
  });

  test('one something was done to shows by what was done, not twice', () {
    final orders = planOrders(
      planId: 'plan1',
      encounterActions: [asEncounterRow(ceftriaxone(planId: 'plan1'))],
      logs: [logged(MedicationOrderActionType.start, planId: 'plan1')],
    );
    final row = orders.single as MedicationActionOrder;
    expect(row.orderType, 'start');
  });

  test('a medication a later plan took over is still recorded where it began', () {
    // Held on the ward round, the order now belongs to plan2; the admission
    // plan keeps the entry for starting it.
    final order = ceftriaxone(planId: 'plan2', status: MedicationOrderStatus.onHold);
    final admission = planOrders(
      planId: 'plan1',
      encounterActions: [asEncounterRow(order)],
      logs: [logged(MedicationOrderActionType.start, planId: 'plan1')],
      plans: plans,
    );
    final wardRound = planOrders(
      planId: 'plan2',
      encounterActions: [asEncounterRow(order)],
      logs: [logged(MedicationOrderActionType.hold, planId: 'plan2', minutesLater: 60)],
      plans: plans,
    );
    expect((admission.single as MedicationActionOrder).orderType, 'start');
    expect((wardRound.single as MedicationActionOrder).orderType, 'hold');
  });

  test('an entry carries its order: where it stands now, its dose and route', () {
    // The per-plan query built these with no order, so a medication started
    // under a plan read "active" there whatever became of it.
    final row = planOrders(
      planId: 'plan1',
      encounterActions: [
        asEncounterRow(ceftriaxone(planId: 'plan1', status: MedicationOrderStatus.completed)),
      ],
      logs: [logged(MedicationOrderActionType.start, planId: 'plan1')],
      plans: plans,
    ).single as MedicationActionOrder;

    expect(row.status, 'completed');
    expect(row.dose, contains('1'));
    expect(row.route, 'IV');
    expect(row.originPlanTitle, 'Admission plan');
  });

  test('newest first', () {
    final orders = planOrders(
      planId: 'plan1',
      encounterActions: [asEncounterRow(ceftriaxone(planId: 'plan1')), procedure('proc1', 'plan1')],
      logs: [logged(MedicationOrderActionType.start, planId: 'plan1')],
    );
    // The procedure at 09:00, the medication started at 08:00.
    expect(orders.map((o) => o.id), ['proc1', 'med1']);
  });
}
