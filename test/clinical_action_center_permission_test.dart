import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_action_center_widget.dart';

/// Every create button in the action centre opens the plan or order form,
/// and both routes are gated on createClinicalPlan. Showing those buttons to a
/// role without it would only lead to the not-authorized screen, so they are
/// hidden instead.
void main() {
  setUp(() => Get.put<DatabaseService>(MockDatabaseService()));
  tearDown(Get.reset);

  /// Signs in as [role] from the offline role matrix, where doctors may create
  /// plans and nurses may not.
  Future<void> signInAs(WidgetTester tester, String role) async {
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'Test Clinician',
      email: 't@x.org',
      role: role,
    );
    // The matrix loads asynchronously from onInit.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(auth.permissionsReady, isTrue, reason: 'roles did not load');
  }

  Future<void> pumpCentre(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ClinicalActionCenterWidget(
            encounterId: 'e1',
            plans: [],
            actions: [],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a role without createClinicalPlan sees no way into the form', (
    tester,
  ) async {
    await signInAs(tester, 'nurse');
    await pumpCentre(tester);

    expect(find.byKey(const Key('new-plan-button')), findsNothing);
    expect(find.byKey(const Key('quick-order-menu')), findsNothing);
    expect(find.byKey(const Key('empty-order-button')), findsNothing);
  });

  testWidgets('a role with it sees the buttons', (tester) async {
    await signInAs(tester, 'doctor');
    await pumpCentre(tester);

    // The header's one way in renders whether or not there are plans yet.
    expect(find.byKey(const Key('new-plan-button')), findsOneWidget);
    expect(find.byKey(const Key('quick-order-menu')), findsOneWidget);
    // The header's buttons are the only way in: the empty state no longer
    // repeats them.
    expect(find.byKey(const Key('no-orders-yet')), findsOneWidget);
    expect(find.byKey(const Key('empty-order-button')), findsNothing);
    expect(find.text('Schedule Surgery'), findsNothing, reason: 'one of its choices now');
  });
}
