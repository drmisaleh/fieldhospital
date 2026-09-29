import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_action_center_widget.dart';

/// Serves one encounter's plans and orders.
class _EncounterDb extends MockDatabaseService {
  _EncounterDb({this.plans = const [], this.orders = const []});

  final List<ClinicalPlan> plans;
  final List<ClinicalAction> orders;

  @override
  Stream<List<ClinicalPlan>> getPlansForEncounterStream(String encounterId) =>
      Stream.value(plans);

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(
    String encounterId,
  ) => Stream.value(orders);

  @override
  Stream<List<ClinicalAction>> getActionsForPlanStream(String planId) =>
      Stream.value(orders.where((o) => o.planId == planId).toList());
}

ClinicalAction surgery(String id) => parseClinicalActionFromMap({
  'id': id,
  'patientId': 'p1',
  'encounterId': 'e1',
  'planId': 'plan1',
  'actionCategory': ActionCategory.surgery.name,
  'procedureName': 'Laparotomy',
  'createdAt': '2026-09-29T08:00:00.000Z',
  'updatedAt': '2026-09-29T08:00:00.000Z',
});

ClinicalPlan plan(String id, String title, PlanStatus status) => ClinicalPlan(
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

    tester.view.physicalSize = const Size(1400, 1000);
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

  testWidgets('the Completed filter shows completed plans, and Pending does not',
      (tester) async {
    // Nothing used to set a plan's status, so Completed was always empty.
    await pumpCentre(
      tester,
      role: 'doctor',
      db: _EncounterDb(
        plans: [
          plan('plan1', 'Admission plan', PlanStatus.completed),
          plan('plan2', 'Ward round', PlanStatus.active),
        ],
      ),
    );

    await tester.tap(find.widgetWithText(ChoiceChip, 'Completed'));
    await tester.pumpAndSettle();
    expect(find.text('Admission plan'), findsOneWidget);
    expect(find.text('Ward round'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Pending'));
    await tester.pumpAndSettle();
    expect(find.text('Admission plan'), findsNothing);
    expect(find.text('Ward round'), findsOneWidget);
  });
}
