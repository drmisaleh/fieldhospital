import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_action_center_widget.dart';

/// Serves one encounter's plans and orders. [plans] may be pushed again
/// through [pushPlans], the way a new plan arrives over realtime.
class _EncounterDb extends MockDatabaseService {
  _EncounterDb({this.plans = const [], this.orders = const []});

  List<ClinicalPlan> plans;
  final List<ClinicalAction> orders;
  final _planUpdates = StreamController<List<ClinicalPlan>>.broadcast();

  void pushPlans(List<ClinicalPlan> next) {
    plans = next;
    _planUpdates.add(next);
  }

  @override
  Stream<List<ClinicalPlan>> getPlansForEncounterStream(String encounterId) async* {
    yield plans;
    yield* _planUpdates.stream;
  }

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(
    String encounterId,
  ) => Stream.value(orders);

  @override
  Stream<List<ClinicalAction>> getActionsForPlanStream(String planId) =>
      Stream.value(orders.where((o) => o.planId == planId).toList());
}

/// An order in [planId], as a row brings it back.
ClinicalAction order(
  String id,
  String planId,
  ActionCategory category, {
  String? status,
  Map<String, dynamic> fields = const {},
}) => parseClinicalActionFromMap({
  'id': id,
  'patientId': 'p1',
  'encounterId': 'e1',
  'planId': planId,
  'actionCategory': category.name,
  'createdAt': '2026-09-29T08:00:00.000Z',
  'updatedAt': '2026-09-29T08:00:00.000Z',
  'status': ?status,
  ...fields,
});

ClinicalAction surgery(String id, {String planId = 'plan1', String? status}) =>
    order(id, planId, ActionCategory.surgery,
        status: status, fields: {'procedureName': 'Laparotomy'});

ClinicalPlan plan(String id, String title, {PlanStatus status = PlanStatus.active}) =>
    ClinicalPlan(
      id: id,
      patientId: 'p1',
      encounterId: 'e1',
      title: title,
      planType: PlanType.wardRoundPlan,
      createdAt: DateTime(2026, 9, 29, 8),
      updatedAt: DateTime(2026, 9, 29, 8),
      status: status,
    );

void main() {
  tearDown(Get.reset);

  Future<void> pumpCentre(
    WidgetTester tester, {
    required String role,
    required _EncounterDb db,
  }) async {
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'Test Clinician',
      email: 't@x.org',
      role: role,
    );
    // The role matrix loads asynchronously from onInit.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(auth.permissionsReady, isTrue, reason: 'roles did not load');

    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: SingleChildScrollView(
              child: ClinicalActionCenterWidget(
                patientId: 'p1',
                encounterId: 'e1',
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/dossier/:id',
          builder: (_, state) =>
              Text('dossier ${state.pathParameters['id']}'),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  Future<void> chooseFilter(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(ChoiceChip, label));
    await tester.pumpAndSettle();
  }

  group('a surgery in All Actions opens its dossier', () {
    testWidgets('rather than a blank new plan', (tester) async {
      await pumpCentre(
        tester,
        role: 'doctor',
        db: _EncounterDb(orders: [surgery('surg1')]),
      );
      await tester.tap(find.text('All Actions'));
      await tester.pumpAndSettle();

      expect(find.text('Manage'), findsNothing);
      await tester.tap(find.byKey(const Key('open-dossier-surg1')));
      await tester.pumpAndSettle();

      expect(find.text('dossier surg1'), findsOneWidget);
    });

    testWidgets('and only for someone the dossier would let in', (
      tester,
    ) async {
      await pumpCentre(
        tester,
        role: 'labTech',
        db: _EncounterDb(orders: [surgery('surg1')]),
      );
      await tester.tap(find.text('All Actions'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('open-dossier-surg1')), findsNothing);
    });
  });

  group('the filters choose orders by where they stand', () {
    // plan1: a lab waiting to be drawn and a procedure done.
    // plan2 (completed): a procedure done.
    // plan3: only a cancelled surgery.
    // plan4: monitoring in force.
    _EncounterDb encounter() => _EncounterDb(
      plans: [
        plan('plan1', 'Admission plan'),
        plan('plan2', 'Resuscitation plan', status: PlanStatus.completed),
        plan('plan3', 'Theatre plan'),
        plan('plan4', 'Observation plan'),
      ],
      orders: [
        order('lab1', 'plan1', ActionCategory.laboratory,
            status: 'requested', fields: {'tests': ['FBC']}),
        order('proc1', 'plan1', ActionCategory.procedure,
            status: 'performed', fields: {'procedureName': 'Wound wash'}),
        order('proc2', 'plan2', ActionCategory.procedure,
            status: 'performed', fields: {'procedureName': 'Chest drain'}),
        surgery('surg1', planId: 'plan3', status: 'cancelled'),
        order('mon1', 'plan4', ActionCategory.monitoring,
            fields: {'parameter': 'Neuro obs'}),
      ],
    );

    testWidgets('Pending shows only what waits, in the plans that have some', (
      tester,
    ) async {
      await pumpCentre(tester, role: 'doctor', db: encounter());
      await chooseFilter(tester, 'Pending');

      expect(find.text('Admission plan'), findsOneWidget);
      expect(find.text('FBC'), findsOneWidget);
      // Done, in a plan that is still open: it used to be listed as pending.
      expect(find.text('Wound wash'), findsNothing);
      expect(find.text('Resuscitation plan'), findsNothing);
      expect(find.text('Theatre plan'), findsNothing,
          reason: 'a cancelled surgery is not pending');
      expect(find.text('Observation plan'), findsNothing,
          reason: 'monitoring in force is under way, not pending');
    });

    testWidgets('Completed shows what was done, in whichever plan', (
      tester,
    ) async {
      await pumpCentre(tester, role: 'doctor', db: encounter());
      await chooseFilter(tester, 'Completed');

      expect(find.text('Admission plan'), findsOneWidget);
      expect(find.text('Wound wash'), findsOneWidget);
      expect(find.text('FBC'), findsNothing);
      expect(find.text('Resuscitation plan'), findsOneWidget);
      expect(find.text('Theatre plan'), findsNothing,
          reason: 'cancelled is not completed');
    });

    testWidgets('Ongoing shows what is under way', (tester) async {
      await pumpCentre(tester, role: 'doctor', db: encounter());
      await chooseFilter(tester, 'Ongoing');

      expect(find.text('Observation plan'), findsOneWidget);
      expect(find.text('Neuro obs (q4h)'), findsOneWidget);
      expect(find.text('Admission plan'), findsNothing);
    });

    testWidgets('All shows every plan, a cancelled order in grey', (
      tester,
    ) async {
      await pumpCentre(tester, role: 'doctor', db: encounter());
      await tester.tap(find.text('All Actions'));
      await tester.pumpAndSettle();

      Color badgeColour(String id) => tester
          .widget<Text>(find.descendant(
            of: find.byKey(Key('status-badge-$id')),
            matching: find.byType(Text),
          ))
          .style!
          .color!;
      expect(badgeColour('surg1'), ActionStanding.withdrawn.color,
          reason: 'it used to be amber, like an order still to do');
      expect(badgeColour('mon1'), ActionStanding.ongoing.color);
      expect(badgeColour('lab1'), ActionStanding.pending.color);
      expect(badgeColour('proc1'), ActionStanding.done.color);

      await chooseFilter(tester, 'Pending');
      expect(find.byKey(const Key('status-badge-lab1')), findsOneWidget);
      expect(find.byKey(const Key('status-badge-surg1')), findsNothing);
      expect(find.byKey(const Key('status-badge-mon1')), findsNothing);
    });
  });

  testWidgets('a plan arriving above keeps each card open or closed as it was',
      (tester) async {
    final db = _EncounterDb(
      plans: [plan('plan1', 'Admission plan')],
      orders: [
        order('proc1', 'plan1', ActionCategory.procedure,
            fields: {'procedureName': 'Wound wash'}),
        order('rad1', 'plan2', ActionCategory.radiology,
            fields: {'bodySite': 'Chest', 'modality': 'X-ray'}),
      ],
    );
    await pumpCentre(tester, role: 'doctor', db: db);

    // The only plan opens; the clinician closes it.
    expect(find.text('Wound wash'), findsOneWidget);
    await tester.tap(find.text('Admission plan'));
    await tester.pumpAndSettle();
    expect(find.text('Wound wash'), findsNothing);

    // A newer plan arrives and sorts above it.
    db.pushPlans([plan('plan2', 'Ward round'), plan('plan1', 'Admission plan')]);
    await tester.pumpAndSettle();

    // Cards were matched by position: the closed state passed to the new
    // plan, and the old plan came back as a fresh card.
    expect(find.text('Wound wash'), findsNothing,
        reason: 'the plan the clinician closed stays closed');
    expect(find.byKey(const Key('status-badge-rad1')), findsOneWidget,
        reason: 'the new plan opens, as the newest one does');
  });
}
