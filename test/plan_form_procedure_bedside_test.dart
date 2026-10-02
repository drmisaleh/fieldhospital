import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';

/// The plan's procedure and bedside sections: a priority to choose (there was none),
/// the procedure from the common ones or typed, the indication, and
/// consent on a line of its own - where the name had its examples crammed
/// into its label and the consent squeezed beside it.
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  Future<void> pumpForm(
    WidgetTester tester, {
    ActionCategory category = ActionCategory.procedure,
  }) async {
    Get.put<DatabaseService>(MockDatabaseService());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
    await tester.pump(const Duration(milliseconds: 500));
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: ClinicalPlanForm(
          patientId: 'p1',
          encounterId: 'e1',
          initialCategory: category,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  Finder name() => find.byKey(const Key('procedure-name'));

  testWidgets('a procedure has a priority to choose', (tester) async {
    await pumpForm(tester);
    for (final p in ActionPriority.values) {
      expect(find.byKey(Key('procedure-priority-${p.name}')), findsOneWidget);
    }
    await unmount(tester);
  });

  testWidgets('the common procedures are suggested, narrowed as typed', (tester) async {
    await pumpForm(tester);
    await tester.tap(name());
    await tester.enterText(name(), 'chest');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('suggestion-Chest tube insertion')), findsOneWidget);
    expect(find.byKey(const Key('suggestion-Fasciotomy')), findsNothing);

    await tester.tap(find.byKey(const Key('suggestion-Chest tube insertion')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(name()).controller!.text, 'Chest tube insertion');
    await unmount(tester);
  });

  testWidgets('the order staged carries the procedure, priority, indication and consent',
      (tester) async {
    await pumpForm(tester);
    await tester.tap(find.byKey(const Key('procedure-priority-urgent')));
    await tester.enterText(name(), 'Chest tube insertion');
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('procedure-indication')), 'Left haemothorax');
    await tester.tap(find.byKey(const Key('procedure-consent')));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(find.descendant(
      of: find.byKey(const Key('procedure-consent')),
      matching: find.byType(Checkbox),
    )).value, isTrue);

    final add = find.text('Add Procedure Action');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.textContaining('Chest tube insertion'), findsWidgets);
    expect(find.text('Actions in this Plan (1)'), findsOneWidget);
    await unmount(tester);
  });

  group('a bedside intervention, as a procedure', () {
    Finder intervention() => find.byKey(const Key('bedside-name'));

    testWidgets('has a priority to choose, and the common interventions suggested',
        (tester) async {
      await pumpForm(tester, category: ActionCategory.bedsideIntervention);
      for (final p in ActionPriority.values) {
        expect(find.byKey(Key('bedside-priority-${p.name}')), findsOneWidget);
      }
      await tester.tap(intervention());
      await tester.enterText(intervention(), 'insert');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('suggestion-Insert urinary catheter')), findsOneWidget);
      expect(find.byKey(const Key('suggestion-12-lead ECG')), findsNothing);
      await unmount(tester);
    });

    testWidgets('the order staged is the intervention chosen, at its priority',
        (tester) async {
      await pumpForm(tester, category: ActionCategory.bedsideIntervention);
      await tester.tap(find.byKey(const Key('bedside-priority-stat')));
      await tester.tap(intervention());
      await tester.enterText(intervention(), 'NG');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('suggestion-Insert NG tube')));
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('bedside-instructions')), 'Free drainage');

      final add = find.text('Add Bedside Intervention Action');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.textContaining('Insert NG tube'), findsWidgets);
      expect(find.text('Actions in this Plan (1)'), findsOneWidget);
      await unmount(tester);
    });
  });
}
