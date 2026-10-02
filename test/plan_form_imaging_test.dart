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

/// The plan's imaging section: priority as the lab's is, the modality as a
/// row of choices, the body site a field that suggests the common sites -
/// where it was small-print chips, a dropdown squeezed beside the site, and
/// a wall of eleven site chips.
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  Future<void> pumpForm(WidgetTester tester) async {
    Get.put<DatabaseService>(MockDatabaseService());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
    await tester.pump(const Duration(milliseconds: 500));
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(
        body: ClinicalPlanForm(
          patientId: 'p1',
          encounterId: 'e1',
          initialCategory: ActionCategory.radiology,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  Finder site() => find.byKey(const Key('imaging-body-site'));

  testWidgets('every choice in view, and no wall of site chips', (tester) async {
    await pumpForm(tester);
    for (final m in ['X-ray', 'CT', 'Ultrasound / FAST', 'MRI', 'Echocardiography']) {
      expect(find.byKey(Key('imaging-modality-$m')), findsOneWidget);
    }
    for (final p in ActionPriority.values) {
      expect(find.byKey(Key('imaging-priority-${p.name}')), findsOneWidget);
    }
    expect(find.byKey(const Key('imaging-site-Pelvis')), findsNothing,
        reason: 'the sites are suggested as the field is used');
    await unmount(tester);
  });

  testWidgets('the field suggests the common sites, narrowed as it is typed', (tester) async {
    await pumpForm(tester);
    await tester.tap(site());
    await tester.enterText(site(), 'lower');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('imaging-site-Right Lower Extremity')), findsOneWidget);
    expect(find.byKey(const Key('imaging-site-Left Lower Extremity')), findsOneWidget);
    expect(find.byKey(const Key('imaging-site-Pelvis')), findsNothing);

    await tester.tap(find.byKey(const Key('imaging-site-Left Lower Extremity')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(site()).controller!.text, 'Left Lower Extremity');
    await unmount(tester);
  });

  testWidgets('a site not suggested is kept as typed, Enter and all', (tester) async {
    await pumpForm(tester);
    await tester.tap(site());
    await tester.enterText(site(), 'Left hand');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(site()).controller!.text, 'Left hand');
    await unmount(tester);
  });

  testWidgets('the order staged is the modality, site and priority chosen', (tester) async {
    await pumpForm(tester);
    await tester.tap(find.byKey(const Key('imaging-modality-CT')));
    await tester.tap(find.byKey(const Key('imaging-priority-stat')));
    await tester.enterText(site(), 'Head / Brain');
    await tester.pumpAndSettle();
    // Close the suggestions before reaching for the button under them.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    final add = find.text('Add Imaging / Radiology Action');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.textContaining('CT Head / Brain'), findsWidgets);
    await unmount(tester);
  });
}
