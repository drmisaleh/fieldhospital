import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

/// One more lab meant a whole new plan: nothing could add to a plan once it
/// was made. Orders now go into an existing plan through
/// add_to_clinical_plan (20261006100000), from the plan's own menu.
final _now = DateTime(2026, 9, 29, 8);

ClinicalPlan _plan({String id = '', PlanStatus status = PlanStatus.active}) => ClinicalPlan(
      id: id,
      patientId: 'p1',
      encounterId: 'e1',
      title: 'Ward round',
      planType: PlanType.wardRoundPlan,
      summary: 'Day 2',
      createdAt: _now,
      updatedAt: _now,
      status: status,
    );

ClinicalAction _procedure(String name) => ProcedureActionOrder(
      id: '',
      patientId: 'p1',
      encounterId: 'e1',
      planId: '',
      createdAt: _now,
      updatedAt: _now,
      procedureName: name,
    );

/// Records whether the form made a plan or added to one.
class _PlansDb extends MockDatabaseService {
  final added = <(String, List<ClinicalAction>)>[];

  /// The encounter's orders already, for the duplicate check.
  List<ClinicalAction> existing = const [];

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(String encounterId) =>
      Stream.value(existing);
  final created = <ClinicalPlan>[];

  @override
  Future<String> addToClinicalPlan({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
  }) async {
    added.add((plan.id, actions));
    return plan.id;
  }

  @override
  Future<String> createClinicalPlanWithActions({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
    String? requestId,
  }) async {
    created.add(plan);
    return 'new-plan';
  }
}

void main() {
  group('the mock adds to a plan as add_to_clinical_plan does', () {
    test('into the plan, which keeps its own title and narrative', () async {
      final db = MockDatabaseService();
      final id = await db.createClinicalPlanWithActions(plan: _plan(), actions: [_procedure('Wound wash')]);
      final plan = (await db.getClinicalPlan(id))!;

      await db.addToClinicalPlan(plan: plan, actions: [_procedure('Chest drain')]);

      final orders = await db.getActionsForEncounterStream('e1').first;
      expect(orders.map((o) => o.planId).toSet(), {id});
      expect(orders.map((o) => o.title), containsAll(['Wound wash', 'Chest drain']));
      expect(await db.getPlansForEncounterStream('e1').first, hasLength(1));
      final after = (await db.getClinicalPlan(id))!;
      expect(after.summary, 'Day 2');
    });

    test('a closed plan is reopened first', () async {
      final db = MockDatabaseService();
      final id = await db.createClinicalPlanWithActions(plan: _plan(), actions: const []);
      await db.updateClinicalPlan((await db.getClinicalPlan(id))!.copyWith(status: PlanStatus.completed));

      await expectLater(
        db.addToClinicalPlan(plan: (await db.getClinicalPlan(id))!, actions: [_procedure('Chest drain')]),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('Reopen'))),
      );
      expect(await db.getActionsForEncounterStream('e1').first, isEmpty);
    });

    test('nor is a plan that no longer exists added to', () async {
      await expectLater(
        MockDatabaseService().addToClinicalPlan(plan: _plan(id: 'gone'), actions: const []),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('the plan form, adding to a plan', () {
    setUp(() {
      Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
      Get.put(PatientSessionRegistry());
    });
    tearDown(Get.reset);

    Future<(_PlansDb, List<PlanFormExit>)> openAdding(
      WidgetTester tester, {
      List<ClinicalAction> existing = const [],
      ActionCategory initialCategory = ActionCategory.followUp,
    }) async {
      final db = _PlansDb()..existing = existing;
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final exits = <PlanFormExit>[];
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: ClinicalPlanForm(
            patientId: 'p1',
            encounterId: 'e1',
            initialCategory: initialCategory,
            addingTo: _plan(id: 'plan1'),
            onExit: exits.add,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return (db, exits);
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    testWidgets('asks only for orders: the plan has its own type, title and narrative', (tester) async {
      await openAdding(tester);
      expect(find.text('Add orders to Ward round'), findsOneWidget);
      expect(find.text('Add to plan'), findsOneWidget);
      expect(find.text('Save & Dispatch Plan'), findsNothing);
      expect(find.text('Plan Type'), findsNothing);
      expect(find.text('Plan Title'), findsNothing);
      expect(find.text('Narrative Plan Summary'), findsNothing);
      await settle(tester);
    });

    /// A follow-up filled in: the shortest way to something to add.
    Future<void> fillFollowUp(WidgetTester tester) =>
        tester.enterText(find.byKey(const Key('followup-title')), 'Repeat CT head');

    testWidgets('saves into the plan, not a new one', (tester) async {
      final (db, exits) = await openAdding(tester);
      await fillFollowUp(tester);
      await tester.tap(find.text('Add to plan'));
      await settle(tester);

      expect(db.created, isEmpty);
      expect(db.added.single.$1, 'plan1');
      expect(db.added.single.$2.single, isA<FollowUpActionOrder>());
      expect(exits, [PlanFormExit.saved]);
    });

    testWidgets('holds its orders until released, when asked to', (tester) async {
      final (db, _) = await openAdding(tester);
      // Nothing staged, nothing to hold.
      expect(find.byKey(const Key('plan-hold-toggle')), findsNothing);
      await fillFollowUp(tester);
      final stage = find.text('Add ${ActionCategory.followUp.displayName} Action');
      await tester.ensureVisible(stage);
      await tester.pumpAndSettle();
      await tester.tap(stage);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('plan-hold-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('plan-hold-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('On arrival from theatre'));
      await tester.pumpAndSettle();
      expect(find.text('Held: On arrival from theatre'), findsOneWidget);

      await tester.tap(find.text('Add to plan'));
      await settle(tester);
      final saved = db.added.single.$2.single;
      expect(saved.isHeld, isTrue);
      expect(saved.holdUntil, 'On arrival from theatre');
      expect(saved.releaseStatus, isNotNull);
    });

    testWidgets('asks before ordering what the patient already has', (tester) async {
      final (db, _) = await openAdding(tester, existing: [
        parseClinicalActionFromMap({
          'id': 'old-disposition',
          'patientId': 'p1',
          'encounterId': 'e1',
          'planId': 'plan1',
          'actionCategory': ActionCategory.procedure.name,
          'createdAt': DateTime.now().subtract(const Duration(hours: 2)).toUtc().toIso8601String(),
          'updatedAt': DateTime.now().subtract(const Duration(hours: 2)).toUtc().toIso8601String(),
          'procedureName': 'Chest drain',
          'requestedBy': 'Dr. Haddad',
        }),
      ]);
      // The form stages a follow-up; a procedure is compared with
      // procedures, so it goes through without asking.
      await fillFollowUp(tester);
      await tester.tap(find.text('Add to plan'));
      await settle(tester);
      expect(find.byKey(const Key('confirm-duplicate-orders')), findsNothing);
      expect(db.added, hasLength(1));
    });

    testWidgets('a chest drain already pending is named, and ordered again only if asked',
        (tester) async {
      final (db, _) = await openAdding(
        tester,
        initialCategory: ActionCategory.procedure,
        existing: [_procedure('Chest drain')],
      );
      final name = find.byKey(const Key('procedure-name'));
      await tester.tap(find.byKey(const Key('procedure-priority-routine')));
      await tester.enterText(name, 'chest drain');
      await tester.tap(find.text('Add to plan'));
      await tester.pumpAndSettle();
      expect(find.text('Already ordered'), findsOneWidget);
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(db.added, isEmpty);

      await tester.tap(find.text('Add to plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-duplicate-orders')));
      await settle(tester);
      expect(db.added, hasLength(1));
    });

    testWidgets('keeps its draft apart from a new plan\'s', (tester) async {
      await openAdding(tester);
      await tester.enterText(find.byType(TextField).first, 'For the ward round plan');
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();

      final drafts = PatientScope.sessionFor('p1').drafts;
      expect(drafts.form('plan:e1:add:plan1').value<Map<String, Object?>>('state'), isNotNull);
      expect(drafts.form('plan:e1').value<Map<String, Object?>>('state'), isNull,
          reason: 'a new plan must not open with orders meant for another');
    });
  });
}
