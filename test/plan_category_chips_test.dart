import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

/// The plan form's category chips: a chosen chip went first to the scheme's
/// own selected colour and only then faded to its category's, and its label
/// stayed the theme's dark text - unreadable on Disposition's slate.
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  Future<void> pumpForm(WidgetTester tester, ThemeData theme) async {
    Get.put<DatabaseService>(MockDatabaseService());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
    await tester.pump(const Duration(milliseconds: 500));
    tester.view.physicalSize = const Size(1300, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      theme: theme,
      home: const Scaffold(
        body: ClinicalPlanForm(patientId: 'p1', encounterId: 'e1'),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder chip(ActionCategory cat) =>
      find.ancestor(of: find.text(cat.displayName), matching: find.byType(ChoiceChip));

  Color? fillOf(WidgetTester tester, ActionCategory cat) {
    final ink = tester.widget<Ink>(find.descendant(of: chip(cat), matching: find.byType(Ink)).first);
    return (ink.decoration! as ShapeDecoration).color;
  }

  for (final (name, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    testWidgets('a chosen category is its own colour from the first frame ($name)', (tester) async {
      await pumpForm(tester, theme);
      const cat = ActionCategory.disposition;
      // The last chip of a lazily built strip: scroll it in. The strip is
      // held by its element, as the chip it was found by scrolls away.
      final strip = find
          .ancestor(of: chip(ActionCategory.laboratory), matching: find.byType(Scrollable))
          .evaluate()
          .first;
      await tester.scrollUntilVisible(
        find.text(cat.displayName),
        200,
        scrollable: find.byElementPredicate((e) => e == strip),
      );
      await tester.pumpAndSettle();
      await tester.tap(chip(cat));

      // Every frame of the change, not just where it settles.
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(fillOf(tester, cat), cat.color, reason: 'frame $i');
      }
      await tester.pumpAndSettle();

      final onAccent = theme.extension<AppColors>()!.onAccent;
      final label = tester.renderObject<RenderParagraph>(
        find.descendant(of: chip(cat), matching: find.text(cat.displayName)),
      );
      expect(label.text.style?.color, onAccent);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
