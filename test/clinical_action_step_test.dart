import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

/// An order of [category] as a row brings it back. A null [status] leaves the
/// row without one, so the order starts where a new one of its kind does.
ClinicalAction order(
  ActionCategory category, {
  String? status,
  Map<String, dynamic> extra = const {},
}) {
  return parseClinicalActionFromMap({
    'id': 'act_${category.name}',
    'patientId': 'p1',
    'encounterId': 'e1',
    'planId': 'plan1',
    'actionCategory': category.name,
    'createdAt': '2026-09-29T08:00:00.000Z',
    'updatedAt': '2026-09-29T08:00:00.000Z',
    'tests': ['FBC'],
    'status': ?status,
    ...extra,
  });
}

/// Nursing's acknowledgement in an order's map, as acknowledge_orders
/// writes it.
const seenByNursing = {
  'acknowledgedAt': '2026-09-29T08:30:00.000Z',
  'acknowledgedById': 'n1',
  'acknowledgedBy': 'Nurse Amal',
};

/// A sign-off in an order's map, as review_result writes it, of a result
/// entered at [completedAt] (or of one with no completedAt).
Map<String, dynamic> reviewed({String? completedAt, bool backfilled = false}) => {
      'resultReviewedAt': '2026-09-29T11:00:00.000Z',
      'resultReviewedById': 'u-doc',
      'resultReviewedBy': 'Dr. Haddad',
      'resultReviewedFor': ?completedAt,
      'completedAt': ?completedAt,
      if (backfilled) 'resultReviewBackfilled': true,
    };

/// A medication's entry in a plan's log of changes, as a card lists it.
ClinicalAction heldLogEntry() => MedicationActionOrder.fromOrderActionLog(
      MedicationOrderActionLog(
        id: 'log1',
        medicationOrderId: 'med1',
        medicationName: 'Ceftriaxone',
        actionType: MedicationOrderActionType.hold,
        performedAt: DateTime(2026, 9, 29, 8),
        planId: 'plan1',
      ),
    );

/// What a role from the offline matrix - the one widget tests sign in with,
/// kept in step with the seeded roles - may do.
bool Function(String) roleCan(String roleId) {
  final role = MockAuthService.mockRoles.firstWhere((r) => r.id == roleId);
  return role.permissions.contains;
}

void main() {
  group('a lab order moves through the specimen states, and only them', () {
    test('each state offers the lab portal\'s next step', () {
      expect(
        nextActionStep(order(ActionCategory.laboratory, status: 'requested')),
        isA<ActionStep>()
            .having((s) => s.kind, 'kind', ActionStepKind.specimen)
            .having((s) => s.toStage, 'to', LabSpecimenStage.collected)
            .having((s) => s.label, 'label', 'Mark drawn'),
      );
      expect(
        nextActionStep(order(ActionCategory.laboratory, status: 'collected'))
            ?.toStage,
        LabSpecimenStage.sent,
      );
      expect(
        nextActionStep(order(ActionCategory.laboratory, status: 'sent'))
            ?.toStage,
        LabSpecimenStage.received,
      );
    });

    test('once the laboratory has it, the result is theirs - no step here', () {
      // "Mark Reviewed" used to set completedAt here, so a lab with no result
      // showed as done.
      expect(
        nextActionStep(order(ActionCategory.laboratory, status: 'received')),
        isNull,
      );
    });

    test('its result is then signed off, and after that nothing is left', () {
      expect(
        nextActionStep(order(ActionCategory.laboratory, status: 'completed')),
        same(ActionStep.review),
      );
      expect(
        nextActionStep(order(ActionCategory.laboratory, status: 'completed', extra: reviewed())),
        isNull,
      );
    });

    test('no step on a lab ever writes a status directly', () {
      // "processing" is not a specimen state; the lab portal read an order
      // left there as not yet drawn.
      for (final status in ['requested', 'collected', 'sent', 'processing']) {
        final step = nextActionStep(
          order(ActionCategory.laboratory, status: status),
        );
        expect(step?.kind, ActionStepKind.specimen, reason: status);
        expect(step?.toStatus, isNull, reason: status);
      }
    });
  });

  group('every status step ends at a status the order counts as done', () {
    // The categories moved on by status alone, starting from the status a new
    // one is written with. Imaging is scheduled from here and completed where
    // its report is written (below).
    const statusDriven = [
      ActionCategory.procedure,
      ActionCategory.bedsideIntervention,
      ActionCategory.consultation,
      ActionCategory.monitoring,
      ActionCategory.nursingInstruction,
      ActionCategory.followUp,
      ActionCategory.referral,
    ];

    for (final category in statusDriven) {
      test('${category.name} finishes, and never offers a step twice', () {
        var current = order(category);
        final visited = <String>{current.status};
        for (var taken = 0; ; taken++) {
          expect(
            taken,
            lessThan(4),
            reason: '${category.name} is still offering steps at '
                '"${current.status}"',
          );
          var step = nextActionStep(current);
          if (step?.kind == ActionStepKind.acknowledge) {
            // acknowledge_orders: seen, and a nursing instruction in force.
            current = order(
              category,
              status: current.status == 'ordered' ? 'acknowledged' : current.status,
              extra: seenByNursing,
            );
            continue;
          }
          // Recording a standing order done leaves it in force: what closes
          // it is the step after.
          if (step?.kind == ActionStepKind.check) {
            step = actionSteps(current).skip(1).firstOrNull;
          }
          if (step == null) break;
          if (step.kind == ActionStepKind.review) {
            // Imaging ends with a clinician reading the report.
            current = order(category, status: current.status, extra: reviewed());
            continue;
          }
          // Discontinue writes its status through discontinue_order, with
          // a reason; a follow-up is marked done through complete_follow_up.
          expect(
            step.kind,
            anyOf(ActionStepKind.status, ActionStepKind.discontinue,
                ActionStepKind.completeFollowUp),
          );
          expect(
            visited.add(step.toStatus!),
            isTrue,
            reason: '${category.name} offers "${step.toStatus}" again',
          );
          current = order(category, status: step.toStatus);
        }
        expect(
          current.isCompleted,
          isTrue,
          reason: '${category.name} runs out of steps at "${current.status}" '
              'without being done',
        );
      });
    }

    test('an acknowledged instruction is not re-acknowledged, only stopped',
        () {
      final step = nextActionStep(
        order(ActionCategory.nursingInstruction, status: 'acknowledged'),
      );
      expect(step, same(ActionStep.discontinue));
    });
  });

  group('a standing order is in force until it is discontinued', () {
    // "Keep nil by mouth" was marked done by the nurse who acknowledged it,
    // and the next nurse found it among the completed orders.
    final nurse = roleCan('nurse');
    final doctor = roleCan('doctor');

    /// The step a viewer is offered, as a row picks it.
    ActionStep? offered(bool Function(String) can, ClinicalAction action) => actionSteps(action)
        .where((s) => mayTakeActionStep(s, action.actionCategory, can))
        .firstOrNull;

    final written = order(ActionCategory.nursingInstruction, status: 'ordered');
    final acknowledged = order(ActionCategory.nursingInstruction, status: 'acknowledged');
    final monitoring = order(ActionCategory.monitoring, extra: seenByNursing);

    test('a monitoring order is written in force', () {
      expect(monitoring.status, 'active');
    });

    test('once acknowledged it reads In progress, under Ongoing', () {
      for (final a in [acknowledged, monitoring]) {
        expect(actionStanding(a), ActionStanding.ongoing, reason: a.status);
        expect(statusLabel(a), 'In progress', reason: a.status);
        expect(ActionFilter.ongoing.admits(a), isTrue, reason: a.status);
        expect(ActionFilter.done.admits(a), isFalse, reason: a.status);
        expect(isActionOpen(a), isTrue, reason: a.status);
      }
    });

    test('until then it waits for a nurse to acknowledge it', () {
      expect(actionStanding(written), ActionStanding.pending);
      expect(offered(nurse, written), same(ActionStep.acknowledge));
    });

    test('a nurse is never offered to close it', () {
      expect(offered(nurse, acknowledged), isNull);
      // Four-hourly monitoring: the nurse records each round, and it stays
      // in force.
      expect(offered(nurse, monitoring), same(ActionStep.recordCheck));
      expect(ActionStep.recordCheck.toStatus, isNull);
    });

    test('the doctor may discontinue it, acknowledged or not', () {
      for (final a in [written, acknowledged, monitoring]) {
        expect(offered(doctor, a), same(ActionStep.discontinue), reason: a.status);
      }
      expect(mayTakeActionStep(ActionStep.discontinue, ActionCategory.nursingInstruction, nurse),
          isFalse);
    });

    test('nothing on it ever writes completed', () {
      for (final a in [written, acknowledged, monitoring]) {
        expect(actionSteps(a).map((s) => s.toStatus), isNot(contains('completed')));
      }
    });

    test('discontinued, it has run its course, and nothing follows', () {
      final stopped = order(ActionCategory.nursingInstruction, status: 'discontinued');
      expect(actionStanding(stopped), ActionStanding.done);
      expect(actionSteps(stopped), isEmpty);
    });

    test('one a nurse already marked done stays done', () {
      final old = order(ActionCategory.nursingInstruction, status: 'completed');
      expect(actionStanding(old), ActionStanding.done);
      expect(actionSteps(old), isEmpty);
    });

    test('any other order a nurse moves on is untouched', () {
      final dressing = order(ActionCategory.bedsideIntervention);
      expect(offered(nurse, dressing)?.toStatus, 'completed');
    });
  });

  group('imaging is completed where its report is written', () {
    // "Complete" marked a study completed - resulted, for a clinician to
    // review - with no report at all.
    const portable = {'studyCode': 'xr_chest', 'portable': true};

    test('a bedside study is scheduled from the chart, and then nothing more', () {
      expect(
        nextActionStep(order(ActionCategory.radiology, extra: portable)),
        isA<ActionStep>().having((s) => s.toStatus, 'to', 'scheduled'),
      );
      // Booked, it may be booked again when the time is missed or moved.
      final rebook = nextActionStep(order(ActionCategory.radiology, status: 'scheduled', extra: portable))!;
      expect(rebook.label, 'Rebook');
      expect(rebook.schedulesStudy, isTrue);
      expect(rebook.closesOrder, isFalse);
    });

    test('only a bedside study is booked: not a department one, a doctor\'s, or a referral', () {
      for (final extra in [
        {'studyCode': 'xr_chest', 'portable': false},
        {'studyCode': 'us_abdomen', 'performedBy': 'clinician', 'portable': true},
        {'studyCode': 'ct_head', 'availability': 'referral'},
        // Before the catalog no order said it was portable.
        {'modality': 'X-ray', 'bodySite': 'Chest'},
      ]) {
        expect(nextActionStep(order(ActionCategory.radiology, extra: extra))?.schedulesStudy ?? false, isFalse,
            reason: '$extra');
      }
    });

    test('no step on it ever writes completed', () {
      for (final status in ['requested', 'scheduled', 'in_progress']) {
        expect(
          actionSteps(order(ActionCategory.radiology, status: status)).map((s) => s.toStatus),
          isNot(contains('completed')),
          reason: status,
        );
      }
    });
  });

  group('a lab, an imaging study, a procedure or a consult is cancelled with a reason', () {
    final doctor = roleCan('doctor');
    final nurse = roleCan('nurse');

    test('while it is not yet done', () {
      for (final category in cancellableCategories) {
        expect(cancelStepFor(order(category)), same(ActionStep.cancelOrder),
            reason: category.name);
      }
      expect(cancelStepFor(order(ActionCategory.laboratory, status: 'received')),
          same(ActionStep.cancelOrder),
          reason: 'not resulted yet');
    });

    test('never once it is done, resulted or withdrawn', () {
      expect(cancelStepFor(order(ActionCategory.procedure, status: 'performed')), isNull);
      expect(cancelStepFor(order(ActionCategory.consultation, status: 'seen')), isNull);
      expect(cancelStepFor(order(ActionCategory.laboratory, status: 'completed')), isNull);
      expect(cancelStepFor(order(ActionCategory.radiology, status: 'cancelled')), isNull);
      expect(cancelStepFor(order(ActionCategory.procedure, status: 'discontinued')), isNull);
    });

    test('nor on the orders that have their own way to stop', () {
      for (final category in [
        ActionCategory.nursingInstruction,
        ActionCategory.monitoring,
        ActionCategory.followUp,
        ActionCategory.surgery,
        ActionCategory.disposition,
        ActionCategory.medication,
      ]) {
        expect(cancelStepFor(order(category)), isNull, reason: category.name);
      }
    });

    test('by whoever may place orders, as discontinue_order requires', () {
      expect(mayTakeActionStep(ActionStep.cancelOrder, ActionCategory.procedure, doctor), isTrue);
      expect(mayTakeActionStep(ActionStep.cancelOrder, ActionCategory.laboratory, nurse), isFalse);
    });

    test('cancelled, it is withdrawn - not done - and out of the plan\'s count', () {
      for (final category in cancellableCategories) {
        final stopped = order(category, status: 'discontinued');
        expect(actionStanding(stopped), ActionStanding.withdrawn, reason: category.name);
        expect(isActionOpen(stopped), isFalse, reason: category.name);
        expect(actionSteps(stopped), isEmpty, reason: category.name);
      }
      final progress = planProgress('plan1', [
        order(ActionCategory.procedure, status: 'discontinued'),
        order(ActionCategory.consultation, status: 'seen'),
      ]);
      expect(progress, (done: 1, total: 1));
    });
  });

  group('steps that close an order are asked first', () {
    test('Complete, Perform, Mark completed, Mark seen, Dispatch, Handover complete', () {
      for (final (category, status) in [
        (ActionCategory.procedure, 'requested'),
        (ActionCategory.bedsideIntervention, 'requested'),
        (ActionCategory.consultation, 'requested'),
        (ActionCategory.referral, 'ordered'),
        (ActionCategory.referral, 'dispatched'),
      ]) {
        final step = nextStatusStep(category, status)!;
        expect(step.closesOrder, isTrue, reason: '${category.name} ${step.label}');
      }
    });

    test('but not Schedule, nor a step with its own dialog', () {
      expect(nextStatusStep(ActionCategory.radiology, 'requested')!.closesOrder, isFalse);
      for (final step in [
        ActionStep.review,
        ActionStep.acknowledge,
        ActionStep.discontinue,
        ActionStep.cancelOrder,
        ActionStep.completeFollowUp,
        ActionStep.cosign,
        ActionStep.release,
      ]) {
        expect(step.closesOrder, isFalse, reason: step.label);
      }
    });
  });

  group('orders another screen carries out are handed to it', () {
    test('a surgery opens its dossier rather than setting a status', () {
      // "Schedule OR" set scheduled - with no theatre and no time - and then
      // offered itself again.
      for (final status in ['pending', 'requested', 'scheduled']) {
        expect(
          nextActionStep(order(ActionCategory.surgery, status: status)),
          same(ActionStep.dossier),
          reason: status,
        );
      }
    });

    test('a disposition order goes through the discharge dialog', () {
      expect(
        nextActionStep(order(ActionCategory.disposition)),
        same(ActionStep.discharge),
      );
    });

    test('a medication has none: its changes have their own trail', () {
      expect(nextActionStep(order(ActionCategory.medication)), isNull);
    });
  });

  test('a cancelled or discontinued order offers nothing', () {
    for (final category in [
      ActionCategory.surgery,
      ActionCategory.disposition,
      ActionCategory.radiology,
      ActionCategory.nursingInstruction,
    ]) {
      expect(
        nextActionStep(order(category, status: 'cancelled')),
        isNull,
        reason: category.name,
      );
    }
    expect(
      nextActionStep(order(ActionCategory.procedure, status: 'discontinued')),
      isNull,
    );
  });

  group('a step is only offered to someone the server will not refuse', () {
    final nurse = roleCan('nurse');
    final doctor = roleCan('doctor');
    final labTech = roleCan('labTech');
    final pharmacist = roleCan('pharmacist');

    bool may(
      bool Function(String) can,
      ActionCategory category, [
      String? status,
    ]) {
      // An imaging study's one step, Schedule, is a bedside study's.
      final step = nextActionStep(order(
        category,
        status: status,
        extra: category == ActionCategory.radiology ? const {'studyCode': 'xr_chest', 'portable': true} : const {},
      ))!;
      return mayTakeActionStep(step, category, can);
    }

    test('status changes follow actions_update', () {
      expect(may(doctor, ActionCategory.radiology), isTrue);
      expect(may(doctor, ActionCategory.procedure), isTrue);
      // nursing_care_plans covers the nursing categories and nothing else -
      // short of closing a standing order.
      expect(may(nurse, ActionCategory.nursingInstruction), isTrue);
      expect(may(nurse, ActionCategory.bedsideIntervention), isTrue);
      expect(may(nurse, ActionCategory.followUp), isTrue);
      expect(may(nurse, ActionCategory.monitoring), isTrue,
          reason: 'written in force, four-hourly: the nurse records each round');
      expect(may(nurse, ActionCategory.radiology), isFalse);
      expect(may(nurse, ActionCategory.procedure), isFalse);
      expect(may(nurse, ActionCategory.consultation), isFalse);
      expect(may(pharmacist, ActionCategory.followUp), isFalse);
    });

    test('the ward draws and sends; only the laboratory receives', () {
      expect(may(nurse, ActionCategory.laboratory, 'requested'), isTrue);
      expect(may(nurse, ActionCategory.laboratory, 'collected'), isTrue);
      expect(may(nurse, ActionCategory.laboratory, 'sent'), isFalse);
      expect(may(doctor, ActionCategory.laboratory, 'sent'), isFalse);
      expect(may(labTech, ActionCategory.laboratory, 'sent'), isTrue);
      expect(may(pharmacist, ActionCategory.laboratory, 'requested'), isFalse);
    });

    test('the dossier needs the theatre portal', () {
      expect(may(doctor, ActionCategory.surgery), isTrue);
      expect(may(nurse, ActionCategory.surgery), isTrue);
      expect(may(labTech, ActionCategory.surgery), isFalse);
    });

    test('a discharge follows execute_encounter_discharge', () {
      expect(may(doctor, ActionCategory.disposition), isTrue);
      expect(may(nurse, ActionCategory.disposition), isTrue);
      expect(may(labTech, ActionCategory.disposition), isFalse);
    });

    test('the mock roles hold collect_specimen where the database grants it',
        () {
      // 20260917300000_lab_specimen_states.sql grants it to exactly these.
      for (final role in ['doctor', 'surgeon', 'nurse', 'labTech']) {
        expect(
          roleCan(role)(AppPermissions.collectSpecimen),
          isTrue,
          reason: role,
        );
      }
    });
  });

  group('an update that changes nothing is an error, not a success', () {
    // Supabase refuses a write the policies forbid by updating no row, with
    // no error. The service now reports that, and the mock keeps the same
    // contract so screens are tested against it.
    test('an order', () async {
      await expectLater(
        MockDatabaseService().updateActionStatus(
          collectionName: ActionCategory.procedure.collectionName,
          actionId: 'no-such-order',
          newStatus: 'performed',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            kActionNotUpdatedMessage,
          ),
        ),
      );
    });

    test('a medication order', () async {
      await expectLater(
        MockDatabaseService().updateActionStatus(
          collectionName: ActionCategory.medication.collectionName,
          actionId: 'no-such-order',
          newStatus: 'completed',
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('a plan', () async {
      await expectLater(
        MockDatabaseService().updateClinicalPlan(
          ClinicalPlan(
            id: 'no-such-plan',
            patientId: 'p1',
            encounterId: 'e1',
            title: 'Ward round',
            planType: PlanType.wardRoundPlan,
            createdAt: DateTime(2026, 9, 29),
            updatedAt: DateTime(2026, 9, 29),
            status: PlanStatus.completed,
          ),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            kPlanNotUpdatedMessage,
          ),
        ),
      );
    });
  });

  group('where an order stands', () {
    // Everything not completed used to count as pending: a cancelled surgery,
    // a running antibiotic and a held one alike.
    ActionStanding of(ActionCategory category, String status) =>
        actionStanding(order(category, status: status));

    ActionStanding medication(String status) => actionStanding(
          order(
            ActionCategory.medication,
            status: status,
            extra: {'medicationName': 'Ceftriaxone', 'orderType': 'start'},
          ),
        );

    test('a medication being given, or held, is under way, not pending', () {
      expect(medication('active'), ActionStanding.ongoing);
      expect(medication('onHold'), ActionStanding.ongoing);
      expect(heldLogEntry().status, 'on_hold');
      expect(actionStanding(heldLogEntry()), ActionStanding.ongoing,
          reason: 'the spelling a log entry carries');
      expect(medication('draft'), ActionStanding.pending);
    });

    test('a medication course that ended, or was stopped, is done', () {
      expect(medication('completed'), ActionStanding.done);
      expect(medication('discontinued'), ActionStanding.done);
    });

    test('a cancelled order is withdrawn, whatever it was', () {
      expect(medication('cancelled'), ActionStanding.withdrawn);
      expect(of(ActionCategory.surgery, 'cancelled'), ActionStanding.withdrawn);
      expect(of(ActionCategory.disposition, 'cancelled'), ActionStanding.withdrawn);
    });

    test('a lab stopped before its result is withdrawn, not done', () {
      expect(of(ActionCategory.laboratory, 'discontinued'), ActionStanding.withdrawn);
    });

    test('a surgery waits until it is called, then is under way', () {
      for (final s in ['pending', 'scheduled', 'postponed']) {
        expect(of(ActionCategory.surgery, s), ActionStanding.pending, reason: s);
      }
      for (final s in ['called', 'preOpCheckedIn', 'inProgress', 'postOpRecovery']) {
        expect(of(ActionCategory.surgery, s), ActionStanding.ongoing, reason: s);
      }
      expect(of(ActionCategory.surgery, 'completed'), ActionStanding.done);
    });

    test('monitoring in force is under way; a specimen on the bench waits', () {
      expect(of(ActionCategory.monitoring, 'active'), ActionStanding.ongoing);
      expect(of(ActionCategory.laboratory, 'received'), ActionStanding.pending);
      // A standing instruction, taken on by the ward, is under way too.
      expect(of(ActionCategory.nursingInstruction, 'acknowledged'), ActionStanding.ongoing);
      expect(of(ActionCategory.nursingInstruction, 'ordered'), ActionStanding.pending);
      expect(of(ActionCategory.procedure, 'performed'), ActionStanding.done);
    });

    test('each filter admits its own standing and All admits every one', () {
      final samples = {
        ActionStanding.pending: order(ActionCategory.procedure),
        ActionStanding.ongoing: order(ActionCategory.monitoring),
        ActionStanding.done: order(ActionCategory.procedure, status: 'performed'),
        ActionStanding.withdrawn: order(ActionCategory.surgery, status: 'cancelled'),
      };
      for (final MapEntry(key: standing, value: sample) in samples.entries) {
        expect(actionStanding(sample), standing);
        expect(ActionFilter.all.admits(sample), isTrue);
        expect(ActionFilter.pending.admits(sample), standing == ActionStanding.pending);
        expect(ActionFilter.ongoing.admits(sample), standing == ActionStanding.ongoing);
        expect(ActionFilter.done.admits(sample), standing == ActionStanding.done);
      }
    });
  });

  group('a status in words', () {
    test('a lab says where its specimen is, as the lab portal does', () {
      expect(statusLabel(order(ActionCategory.laboratory, status: 'requested')), 'Not drawn');
      expect(statusLabel(order(ActionCategory.laboratory, status: 'collected')), 'Drawn');
      expect(statusLabel(order(ActionCategory.laboratory, status: 'received')), 'On the bench');
      expect(
        statusLabel(order(ActionCategory.laboratory, status: 'completed', extra: reviewed(backfilled: true))),
        'Resulted',
      );
    });

    test('a surgery uses the theatre\'s own names', () {
      expect(statusLabel(order(ActionCategory.surgery, status: 'preOpCheckedIn')), 'Pre-Op Holding');
    });

    test('anything else is its code, spelled out', () {
      expect(statusLabel(heldLogEntry()), 'On hold');
      expect(statusLabel(order(ActionCategory.medication, status: 'onHold',
          extra: {'medicationName': 'Ceftriaxone'})), 'On hold');
      expect(statusLabel(order(ActionCategory.disposition, status: 'in_transit')), 'In transit');
      expect(statusLabel(order(ActionCategory.procedure, status: 'performed')), 'Performed');
    });
  });

  test('a worklist runs pending, then under way, then finished', () {
    ClinicalAction at(
      String id, {
      String? status,
      ActionPriority priority = ActionPriority.routine,
      required String created,
      String? updated,
    }) =>
        parseClinicalActionFromMap({
          'id': id,
          'patientId': 'p1',
          'encounterId': 'e1',
          'planId': 'plan1',
          'actionCategory': ActionCategory.procedure.name,
          'procedureName': id,
          'priority': priority.name,
          'createdAt': created,
          'updatedAt': updated ?? created,
          'status': ?status,
        });

    final orders = [
      at('doneEarlier', status: 'performed', created: '2026-09-29T06:00:00Z', updated: '2026-09-29T07:00:00Z'),
      at('routineNew', created: '2026-09-29T09:00:00Z'),
      at('cancelled', status: 'cancelled', created: '2026-09-29T05:00:00Z'),
      at('urgentNew', priority: ActionPriority.urgent, created: '2026-09-29T09:30:00Z'),
      at('doneLater', status: 'performed', created: '2026-09-29T06:00:00Z', updated: '2026-09-29T08:00:00Z'),
      at('routineOld', created: '2026-09-29T04:00:00Z'),
      at('statOld', priority: ActionPriority.stat, created: '2026-09-29T03:00:00Z'),
    ]..sort(compareForWorklist);

    expect(orders.map((o) => o.id), [
      // Waiting: most urgent first, then longest waiting.
      'statOld', 'urgentNew', 'routineOld', 'routineNew',
      // Finished: most recent first; cancelled last.
      'doneLater', 'doneEarlier', 'cancelled',
    ]);
  });

  group('a result is signed off by a clinician', () {
    ClinicalAction resulted(ActionCategory category, {Map<String, dynamic> extra = const {}}) =>
        order(category, status: 'completed', extra: {
          'completedAt': '2026-09-29T10:00:00.000Z',
          'modality': 'X-ray',
          'bodySite': 'Chest',
          ...extra,
        });

    test('until then it is still to do, and says so', () {
      for (final category in [ActionCategory.laboratory, ActionCategory.radiology]) {
        final order = resulted(category);
        expect(awaitsResultReview(order), isTrue, reason: category.name);
        expect(actionStanding(order), ActionStanding.pending, reason: category.name);
        expect(isActionOpen(order), isTrue, reason: 'it keeps its plan open');
        expect(statusLabel(order), 'New result');
        expect(nextActionStep(order), same(ActionStep.review));
      }
    });

    test('once signed off it is done', () {
      final order = resulted(ActionCategory.laboratory,
          extra: reviewed(completedAt: '2026-09-29T10:00:00.000Z'));
      expect(awaitsResultReview(order), isFalse);
      expect(actionStanding(order), ActionStanding.done);
      expect(statusLabel(order), 'Reviewed');
      expect(nextActionStep(order), isNull);
    });

    test('a result entered again asks again', () {
      final order = resulted(ActionCategory.laboratory, extra: {
        ...reviewed(completedAt: '2026-09-29T10:00:00.000Z'),
        'completedAt': '2026-09-29T12:00:00.000Z',
      });
      expect(awaitsResultReview(order), isTrue);
    });

    test('a review is matched to its result by instant, not by spelling', () {
      final order = resulted(ActionCategory.radiology, extra: {
        ...reviewed(completedAt: '2026-09-29T10:00:00.000Z'),
        'resultReviewedFor': '2026-09-29T12:00:00+02:00',
      });
      expect(awaitsResultReview(order), isFalse);
    });

    test('one entered before sign-off began is not asked about', () {
      final order = resulted(ActionCategory.laboratory,
          extra: reviewed(completedAt: '2026-09-29T10:00:00.000Z', backfilled: true));
      expect(awaitsResultReview(order), isFalse);
      expect(statusLabel(order), 'Resulted');
    });

    test('nothing to sign off before there is a result, or on other orders', () {
      expect(awaitsResultReview(order(ActionCategory.laboratory, status: 'received')), isFalse);
      expect(awaitsResultReview(order(ActionCategory.procedure, status: 'performed')), isFalse);
    });

    test('whoever may place orders signs off; the ward and the laboratory do not', () {
      bool may(String role) => mayTakeActionStep(
            ActionStep.review,
            ActionCategory.laboratory,
            roleCan(role),
          );
      expect(may('doctor'), isTrue);
      expect(may('surgeon'), isTrue);
      expect(may('nurse'), isFalse);
      expect(may('labTech'), isFalse);
      expect(may('xrayTech'), isFalse);
    });

    test('the mock signs off as review_result does', () async {
      final db = MockDatabaseService();
      await db.addLabRequest(resulted(ActionCategory.laboratory) as LabActionOrder);
      final id = (await db.getLabRequestsForPatientStream('p1').first).single.id;

      await db.reviewResult(id);
      final signed = (await db.getLabRequestsForPatientStream('p1').first).single;
      expect(awaitsResultReview(signed), isFalse);
      expect(
        resultReviewOf(signed)!.reviewedFor!.isAtSameMomentAs(DateTime.parse('2026-09-29T10:00:00.000Z')),
        isTrue,
      );

      await db.addLabRequest(
        order(ActionCategory.laboratory, status: 'requested', extra: {'id': 'lab-waiting'}) as LabActionOrder,
      );
      await expectLater(
        db.reviewResult('lab-waiting'),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'There is no result to review yet.')),
      );
    });

    test('the mock signs a critical result off only with what was done, as review_result does', () async {
      final db = MockDatabaseService();
      await db.addLabRequest(resulted(ActionCategory.laboratory) as LabActionOrder);
      final id = (await db.getLabRequestsForPatientStream('p1').first).single.id;
      final at = DateTime.utc(2026, 9, 29, 10);
      await db.recordLabResults(order: (await db.getLabRequestsForPatientStream('p1').first).single, results: [
        LabResult(
          id: 'k1',
          actionId: id,
          patientId: 'p1',
          encounterId: 'e1',
          componentId: 'cmp_k',
          componentCode: 'k',
          componentName: 'Potassium',
          textValue: '6.8',
          flag: LabResultFlag.criticalHigh,
          reportedAt: at,
          createdAt: at,
        ),
      ]);

      await expectLater(
        db.reviewResult(id, criticalResponse: '   '),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', 'A critical result is signed off with what was done about it.')),
      );
      await db.reviewResult(id, criticalResponse: ' Repeat K+ sent ');
      final signed = (await db.getLabRequestsForPatientStream('p1').first).single;
      expect(awaitsResultReview(signed), isFalse);
      expect(resultReviewOf(signed)!.criticalResponse, 'Repeat K+ sent');
    });
  });

  group('a critical result nobody has read comes first', () {
    ClinicalAction lab(String id, {Map<String, dynamic> review = const {}}) =>
        parseClinicalActionFromMap({
          'id': id,
          'patientId': 'p1',
          'encounterId': 'e1',
          'planId': 'plan1',
          'actionCategory': ActionCategory.laboratory.name,
          'tests': ['U&E'],
          'status': 'completed',
          'completedAt': '2026-09-29T10:00:00.000Z',
          'createdAt': '2026-09-29T06:00:00.000Z',
          'updatedAt': '2026-09-29T10:00:00.000Z',
          ...review,
        });
    ClinicalAction emergency() => parseClinicalActionFromMap({
          'id': 'stat',
          'patientId': 'p1',
          'encounterId': 'e1',
          'planId': 'plan1',
          'actionCategory': ActionCategory.procedure.name,
          'procedureName': 'Chest drain',
          'priority': ActionPriority.emergency.name,
          'createdAt': '2026-09-29T05:00:00.000Z',
          'updatedAt': '2026-09-29T05:00:00.000Z',
        });
    LabResult potassium(String actionId, LabResultFlag flag, {int hour = 10}) {
      final at = DateTime.utc(2026, 9, 29, hour);
      return LabResult(
        id: '$actionId-$hour',
        actionId: actionId,
        patientId: 'p1',
        encounterId: 'e1',
        componentCode: 'k',
        componentName: 'Potassium',
        textValue: '6.8',
        flag: flag,
        reportedAt: at,
        createdAt: at,
      );
    }

    List<String> ordered(List<ClinicalAction> orders, List<LabResult> results) =>
        (orders..sort(worklistOrder(results))).map((o) => o.id).toList();

    test('above even an emergency order', () {
      expect(
        ordered(
          [emergency(), lab('normal'), lab('critical')],
          [
            potassium('critical', LabResultFlag.criticalHigh),
            potassium('normal', LabResultFlag.normal),
          ],
        ),
        ['critical', 'stat', 'normal'],
      );
    });

    test('but not once a clinician has read it', () {
      final read = lab('critical', review: {
        'resultReviewedAt': '2026-09-29T10:30:00.000Z',
        'resultReviewedFor': '2026-09-29T10:00:00.000Z',
      });
      expect(
        ordered([emergency(), read], [potassium('critical', LabResultFlag.criticalHigh)]),
        ['stat', 'critical'],
      );
    });

    test('and not when only an earlier entry was critical', () {
      expect(
        ordered(
          [emergency(), lab('amended')],
          [
            potassium('amended', LabResultFlag.criticalHigh, hour: 8),
            potassium('amended', LabResultFlag.normal, hour: 10),
          ],
        ),
        ['stat', 'amended'],
      );
    });

    test('with no results, the worklist order is unchanged', () {
      final orders = [emergency(), lab('a'), lab('b')];
      final byDefault = [...orders]..sort(compareForWorklist);
      expect(ordered(orders, const []), byDefault.map((o) => o.id).toList());
    });

    test('the facts index orders them the same, each order worked out once', () {
      final orders = [
        emergency(),
        lab('normal'),
        lab('critical'),
        lab('read', review: {
          'resultReviewedAt': '2026-09-29T10:30:00.000Z',
          'resultReviewedFor': '2026-09-29T10:00:00.000Z',
        }),
      ];
      final results = [
        potassium('critical', LabResultFlag.criticalHigh),
        potassium('normal', LabResultFlag.normal),
        potassium('read', LabResultFlag.criticalHigh),
      ];
      OrderFacts.debugComputeCount = 0;
      final index = OrderFactsIndex.of(actions: orders, labResults: results, can: (_) => true);
      expect(OrderFacts.debugComputeCount, orders.length);

      final byIndex = ([...orders]..sort(index.worklist)).map((o) => o.id).toList();
      expect(byIndex, ordered([...orders], results));
      expect(OrderFacts.debugComputeCount, orders.length,
          reason: 'sorting worked an order out again');

      // Each order's latest values, and its step, from the one pass.
      expect(index.of(orders[2]).latestResults.single.flag, LabResultFlag.criticalHigh);
      expect(index.of(orders[2]).criticalUnread, isTrue);
      expect(index.of(orders[3]).criticalUnread, isFalse, reason: 'read');
      expect(index.of(orders[2]).step, ActionStep.review);
    });
  });

  group('plans run in the order they need attention', () {
    ClinicalPlan plan(String id, {int hour = 8}) => ClinicalPlan(
          id: id,
          patientId: 'p1',
          encounterId: 'e1',
          title: id,
          planType: PlanType.wardRoundPlan,
          createdAt: DateTime.utc(2026, 9, 29, hour),
          updatedAt: DateTime.utc(2026, 9, 29, hour),
        );
    ClinicalAction item(String planId, {String? status, ActionPriority priority = ActionPriority.routine,
            Map<String, dynamic> extra = const {}, ActionCategory category = ActionCategory.procedure}) =>
        parseClinicalActionFromMap({
          ...order(category, status: status, extra: extra).toMap(),
          'id': '$planId-${category.name}-${priority.name}',
          'planId': planId,
          'actionCategory': category.name,
          'priority': priority.name,
        });
    List<String> ranked(List<ClinicalPlan> plans, List<ClinicalAction> actions,
            {List<LabResult> results = const [], ActionFilter filter = ActionFilter.all}) =>
        plansByUrgency(plans, actions, results, filter).map((p) => p.id).toList();

    test('a STAT order before routine ones, whichever plan is newer', () {
      expect(
        ranked(
          [plan('newer', hour: 10), plan('older', hour: 8)],
          [item('newer'), item('older', priority: ActionPriority.stat)],
        ),
        ['older', 'newer'],
      );
    });

    test('a critical result nobody has read before even that', () {
      final lab = item('lab', category: ActionCategory.laboratory, status: 'completed',
          extra: {'completedAt': '2026-09-29T10:00:00.000Z'});
      final critical = LabResult(
        id: 'k',
        actionId: lab.id,
        patientId: 'p1',
        encounterId: 'e1',
        componentCode: 'k',
        componentName: 'Potassium',
        textValue: '6.8',
        flag: LabResultFlag.criticalHigh,
        reportedAt: DateTime.utc(2026, 9, 29, 10),
        createdAt: DateTime.utc(2026, 9, 29, 10),
      );
      expect(
        ranked([plan('stat'), plan('lab')], [item('stat', priority: ActionPriority.stat), lab],
            results: [critical]),
        ['lab', 'stat'],
      );
    });

    test('work still to do before work done, and an empty plan last', () {
      expect(
        ranked(
          [plan('empty', hour: 11), plan('done', hour: 10), plan('open', hour: 8)],
          [item('done', status: 'performed'), item('open')],
        ),
        ['open', 'done', 'empty'],
      );
    });

    test('under a filter, only the orders it shows count', () {
      // Pending: the STAT order is done, so the routine one still waiting
      // ranks its plan first.
      expect(
        ranked(
          [plan('stat'), plan('routine')],
          [item('stat', priority: ActionPriority.stat, status: 'performed'), item('routine')],
          filter: ActionFilter.pending,
        ),
        ['routine', 'stat'],
      );
    });

    test('under Completed, the most recently finished work, not a STAT still waiting', () {
      // The STAT order is outside the filter: it must not lift its plan.
      expect(
        ranked(
          [plan('stat'), plan('recent')],
          [
            item('stat', priority: ActionPriority.stat),
            item('stat', status: 'performed', extra: {'updatedAt': '2026-09-29T08:00:00.000Z'}),
            item('recent', status: 'performed', extra: {'updatedAt': '2026-09-29T11:00:00.000Z'}),
          ],
          filter: ActionFilter.done,
        ),
        ['recent', 'stat'],
      );
    });

    test('between equals, the newer plan first', () {
      expect(ranked([plan('a', hour: 8), plan('b', hour: 9)], const []), ['b', 'a']);
    });
  });

  test('category counts follow the status filter, referrals with disposition', () {
    final orders = [
      order(ActionCategory.laboratory),
      order(ActionCategory.laboratory, status: 'received'),
      order(ActionCategory.procedure, status: 'performed'),
      order(ActionCategory.referral),
      order(ActionCategory.disposition),
    ];
    expect(categoryCounts(orders, ActionFilter.pending), {
      ActionCategory.laboratory: 2,
      ActionCategory.disposition: 2,
    });
    expect(categoryCounts(orders, ActionFilter.all)[ActionCategory.procedure], 1);
    expect(categoryCounts(orders, ActionFilter.done), {ActionCategory.procedure: 1});
  });

  test('a plan\'s progress counts what is done of what is still meant to happen', () {
    ClinicalAction inPlan(ClinicalAction a, String planId) =>
        parseClinicalActionFromMap({...a.toMap(), 'planId': planId, 'actionCategory': a.actionCategory.name});
    final orders = [
      inPlan(order(ActionCategory.procedure, status: 'performed'), 'plan1'),
      inPlan(order(ActionCategory.procedure), 'plan1'),
      // A cancelled order is out of the count, not held against the plan.
      inPlan(order(ActionCategory.surgery, status: 'cancelled'), 'plan1'),
      // A result nobody has read is not yet done.
      inPlan(order(ActionCategory.laboratory, status: 'completed',
          extra: {'completedAt': '2026-09-29T10:00:00.000Z'}), 'plan1'),
      inPlan(order(ActionCategory.procedure, status: 'performed'), 'plan2'),
    ];
    expect(planProgress('plan1', orders), (done: 1, total: 3));
    expect(planProgress('plan2', orders), (done: 1, total: 1));
    expect(planProgress('empty', orders), (done: 0, total: 0));
  });

  test('done and withdrawn orders are closed; the rest are open', () {
    expect(isActionOpen(order(ActionCategory.procedure)), isTrue);
    expect(
      isActionOpen(order(ActionCategory.procedure, status: 'performed')),
      isFalse,
    );
    expect(
      isActionOpen(order(ActionCategory.surgery, status: 'cancelled')),
      isFalse,
    );
    expect(
      isActionOpen(
        order(ActionCategory.nursingInstruction, status: 'acknowledged'),
      ),
      isTrue,
    );
  });

  test('the mock acknowledges as acknowledge_orders does', () async {
    final db = MockDatabaseService()
      ..addClinicalActionForTest(order(ActionCategory.nursingInstruction,
          status: 'ordered', extra: {'id': 'ni1', 'instruction': 'Keep nil by mouth'}))
      ..addClinicalActionForTest(order(ActionCategory.procedure,
          extra: {'id': 'proc1', 'procedureName': 'Chest drain'}));

    expect(await db.acknowledgeOrders(['ni1', 'proc1']), 2);
    expect(await db.acknowledgeOrders(['ni1', 'proc1']), 0, reason: 'the first stands');
    final orders = await db.getActionsForEncounterStream('e1').first;
    final ni = orders.firstWhere((a) => a.id == 'ni1');
    expect(ni.status, 'acknowledged', reason: 'in force now');
    expect(awaitsAcknowledgement(ni), isFalse);
    expect(awaitsAcknowledgement(orders.firstWhere((a) => a.id == 'proc1')), isFalse);
  });
}
