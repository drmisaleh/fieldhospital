import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_card.dart';

/// Records every write the card makes. The card's orders come from the chart
/// ([ClinicalPlanCard.encounterActions]), not from here.
class _PlanDb extends MockDatabaseService {
  _PlanDb(this.orders);

  final List<ClinicalAction> orders;
  final specimenMoves = <(String, LabSpecimenStage)>[];
  final statusWrites = <(String, String)>[];
  /// Each plan status the card set, as (plan, status): only the status is
  /// written, never the card's whole row.
  final planWrites = <({String id, PlanStatus status})>[];

  /// When set, a status write fails the way a refused one does.
  bool refuseStatusWrites = false;

  /// When set, the plan's medication log never arrives: a slow connection.
  bool logPending = false;

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsForPlanStream(
    String planId,
  ) =>
      logPending
          ? StreamController<List<MedicationOrderActionLog>>().stream
          : super.getMedicationOrderActionsForPlanStream(planId);

  @override
  Future<void> advanceLabSpecimen({
    required String labRequestId,
    required LabSpecimenStage to,
    String? notes,
  }) async => specimenMoves.add((labRequestId, to));

  @override
  Future<void> updateActionStatus({
    required String collectionName,
    required String actionId,
    required String newStatus,
    String? notes,
    DateTime? scheduledAt,
  }) async {
    if (refuseStatusWrites) throw StateError(kActionNotUpdatedMessage);
    statusWrites.add((actionId, newStatus));
  }

  @override
  Future<void> updateClinicalPlan(ClinicalPlan plan) async =>
      throw StateError('the card writes the status alone, not the whole plan');

  @override
  Future<void> setClinicalPlanStatus(String planId, PlanStatus status) async =>
      planWrites.add((id: planId, status: status));
}

ClinicalAction order(
  String id,
  ActionCategory category, {
  String? status,
  String title = 'FBC',
}) {
  return parseClinicalActionFromMap({
    'id': id,
    'patientId': 'p1',
    'encounterId': 'e1',
    'planId': 'plan1',
    'actionCategory': category.name,
    'createdAt': '2026-09-29T08:00:00.000Z',
    'updatedAt': '2026-09-29T08:00:00.000Z',
    'tests': [title],
    'instruction': title,
    'procedureName': title,
    'status': ?status,
  });
}

ClinicalPlan plan({PlanStatus status = PlanStatus.active}) => ClinicalPlan(
  id: 'plan1',
  patientId: 'p1',
  encounterId: 'e1',
  title: 'Ward round',
  planType: PlanType.wardRoundPlan,
  createdAt: DateTime(2026, 9, 29, 8),
  updatedAt: DateTime(2026, 9, 29, 8),
  status: status,
);

void main() {
  tearDown(() {
    AppToast.clearAll();
    Get.reset();
  });

  Future<_PlanDb> pumpCard(
    WidgetTester tester, {
    required String role,
    required List<ClinicalAction> orders,
    PlanStatus status = PlanStatus.active,
    bool logPending = false,
  }) async {
    final db = _PlanDb(orders)..logPending = logPending;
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

    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: SingleChildScrollView(
              child: ClinicalPlanCard(
                plan: plan(status: status),
                encounterActions: orders,
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/encounters/:id/plan',
          builder: (_, state) => Text('adding to ${state.uri.queryParameters['plan']}'),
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
    return db;
  }

  testWidgets('its orders show while its medication log is still loading', (tester) async {
    await pumpCard(
      tester,
      role: 'doctor',
      orders: [order('lab1', ActionCategory.laboratory, status: 'requested')],
      logPending: true,
    );
    // It used to hide every order behind a spinner until the log came.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byKey(const Key('order-row-lab1')), findsOneWidget);
  });

  Finder stepOn(String id) => find.byKey(Key('action-step-$id'));

  group('lab orders move through the specimen states', () {
    testWidgets('the first step draws the specimen, through the lab function', (
      tester,
    ) async {
      final db = await pumpCard(
        tester,
        role: 'doctor',
        orders: [order('lab1', ActionCategory.laboratory, status: 'requested')],
      );

      expect(find.text('Collect Sample'), findsNothing);
      expect(
        find.descendant(of: stepOn('lab1'), matching: find.text('Mark drawn')),
        findsOneWidget,
      );

      await tester.tap(stepOn('lab1'));
      await tester.pumpAndSettle();

      expect(db.specimenMoves, [('lab1', LabSpecimenStage.collected)]);
      expect(db.statusWrites, isEmpty, reason: 'no status written directly');
    });

    testWidgets('a lab the laboratory has offers nothing: its result is next', (
      tester,
    ) async {
      await pumpCard(
        tester,
        role: 'doctor',
        orders: [order('lab1', ActionCategory.laboratory, status: 'received')],
      );
      expect(stepOn('lab1'), findsNothing);
      expect(find.text('Mark Reviewed'), findsNothing);
    });
  });

  testWidgets('a surgery opens its dossier instead of setting a status', (
    tester,
  ) async {
    final db = await pumpCard(
      tester,
      role: 'doctor',
      orders: [order('surg1', ActionCategory.surgery, title: 'Laparotomy')],
    );

    expect(find.text('Schedule OR'), findsNothing);
    await tester.tap(stepOn('surg1'));
    await tester.pumpAndSettle();

    expect(find.text('dossier surg1'), findsOneWidget);
    expect(db.statusWrites, isEmpty);
  });

  testWidgets('an acknowledged instruction stays in progress, with no Mark done', (
    tester,
  ) async {
    // It stays in force until the doctor discontinues it; "Mark done" put it
    // among the completed orders, where the next nurse did not look.
    final db = await pumpCard(
      tester,
      role: 'nurse',
      orders: [
        order(
          'ni1',
          ActionCategory.nursingInstruction,
          status: 'acknowledged',
          title: 'Turn 2-hourly',
        ),
      ],
    );

    expect(find.text('In progress'), findsOneWidget);
    expect(find.text('Acknowledge'), findsNothing);
    expect(find.text('Mark done'), findsNothing);
    // Two-hourly: each turn is recorded, and the order stays in force.
    expect(
      find.descendant(of: stepOn('ni1'), matching: find.text('Record done')),
      findsOneWidget,
    );
    expect(db.statusWrites, isEmpty);
  });

  testWidgets('a nurse is not offered a step the server would refuse them', (
    tester,
  ) async {
    await pumpCard(
      tester,
      role: 'nurse',
      orders: [
        order('rad1', ActionCategory.radiology, title: 'Chest X-ray'),
        order('lab1', ActionCategory.laboratory, status: 'requested'),
        order('lab2', ActionCategory.laboratory, status: 'sent'),
      ],
    );

    expect(stepOn('rad1'), findsNothing, reason: 'imaging is not theirs');
    expect(stepOn('lab1'), findsOneWidget, reason: 'the ward draws');
    expect(stepOn('lab2'), findsNothing, reason: 'the laboratory receives');
  });

  testWidgets('a refused update says so, instead of reporting success', (
    tester,
  ) async {
    final db = await pumpCard(
      tester,
      role: 'doctor',
      orders: [order('proc1', ActionCategory.procedure, title: 'Wound wash')],
    );
    db.refuseStatusWrites = true;

    await tester.tap(stepOn('proc1'));
    await tester.pumpAndSettle();
    // Perform closes the order, so it is asked first.
    await tester.tap(find.byKey(const Key('confirm-step')));
    await tester.pumpAndSettle();

    expect(AppToast.toasts.map((t) => t.type), [ToastType.error]);
    expect(AppToast.toasts.single.message, kActionNotUpdatedMessage);
  });

  testWidgets('a plan shows how far it has got, even closed', (tester) async {
    await pumpCard(
      tester,
      role: 'doctor',
      orders: [
        order('proc1', ActionCategory.procedure, status: 'performed'),
        order('proc2', ActionCategory.procedure),
        order('surg1', ActionCategory.surgery, status: 'cancelled'),
      ],
    );
    await tester.tap(find.text('Ward round'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('action-step-proc2')), findsNothing, reason: 'closed');

    expect(
      find.descendant(
        of: find.byKey(const Key('plan-progress-plan1')),
        matching: find.text('1 of 2 done'),
      ),
      findsOneWidget,
    );
  });

  group('a plan can be completed, cancelled and reopened', () {
    Future<void> choose(WidgetTester tester, String item) async {
      await tester.tap(find.byKey(const Key('plan-menu-plan1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    testWidgets('a plan whose orders are all done is marked complete', (
      tester,
    ) async {
      final db = await pumpCard(
        tester,
        role: 'doctor',
        orders: [
          order('proc1', ActionCategory.procedure, status: 'performed'),
          order('surg1', ActionCategory.surgery, status: 'cancelled'),
        ],
      );

      await choose(tester, 'Mark plan complete');
      await tester.tap(find.text('Mark complete'));
      await tester.pumpAndSettle();

      expect(db.planWrites.single.status, PlanStatus.completed);
    });

    testWidgets('a plan with an open order is not closed', (tester) async {
      // A closed plan leaves the Pending view, and would take the order with
      // it.
      final db = await pumpCard(
        tester,
        role: 'doctor',
        orders: [
          order('proc1', ActionCategory.procedure, status: 'performed'),
          order('lab1', ActionCategory.laboratory, status: 'collected'),
        ],
      );

      await choose(tester, 'Mark plan complete');
      expect(find.byType(AlertDialog), findsNothing);
      expect(db.planWrites, isEmpty);
      expect(AppToast.toasts.single.title, 'Plan still has open orders');

      await choose(tester, 'Cancel plan');
      expect(db.planWrites, isEmpty);
    });

    testWidgets('a plan with a result nobody has read is not closed', (tester) async {
      final unread = parseClinicalActionFromMap({
        'id': 'lab1',
        'patientId': 'p1',
        'encounterId': 'e1',
        'planId': 'plan1',
        'actionCategory': ActionCategory.laboratory.name,
        'tests': ['FBC'],
        'status': 'completed',
        'completedAt': '2026-09-29T10:00:00.000Z',
        'createdAt': '2026-09-29T08:00:00.000Z',
        'updatedAt': '2026-09-29T10:00:00.000Z',
      });
      final db = await pumpCard(tester, role: 'doctor', orders: [unread]);

      await choose(tester, 'Mark plan complete');
      expect(db.planWrites, isEmpty);
      expect(AppToast.toasts.single.title, 'Plan still has open orders');
    });

    testWidgets('an open plan takes more orders, from its menu', (tester) async {
      await pumpCard(tester, role: 'doctor', orders: [order('proc1', ActionCategory.procedure)]);
      await choose(tester, 'Add orders');
      expect(find.text('adding to plan1'), findsOneWidget);
    });

    testWidgets('a completed plan can only be reopened', (tester) async {
      final db = await pumpCard(
        tester,
        role: 'doctor',
        orders: [order('proc1', ActionCategory.procedure, status: 'performed')],
        status: PlanStatus.completed,
      );

      await tester.tap(find.byKey(const Key('plan-menu-plan1')));
      await tester.pumpAndSettle();
      expect(find.text('Mark plan complete'), findsNothing);
      expect(find.text('Cancel plan'), findsNothing);
      expect(find.text('Add orders'), findsNothing, reason: 'reopened first');

      await tester.tap(find.text('Reopen plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reopen'));
      await tester.pumpAndSettle();

      expect(db.planWrites.single.status, PlanStatus.active);
    });

    testWidgets('only someone who may write plans is offered the menu', (
      tester,
    ) async {
      await pumpCard(
        tester,
        role: 'nurse',
        orders: [order('proc1', ActionCategory.procedure, status: 'performed')],
      );
      expect(find.byKey(const Key('plan-menu-plan1')), findsNothing);
    });
  });
}
