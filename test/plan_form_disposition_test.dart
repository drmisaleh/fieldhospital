import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';

/// The plan's disposition section: every outcome's fields laid out in
/// labelled groups that fit - where the referral's transport and escort ran
/// off the side even on a desktop - and the chosen outcome said in full.
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  Future<void> pumpForm(WidgetTester tester, Size size, double scale) async {
    Get.put<DatabaseService>(MockDatabaseService());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
    await tester.pump(const Duration(milliseconds: 500));
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: const Scaffold(
        body: ClinicalPlanForm(
          patientId: 'p1',
          encounterId: 'e1',
          initialCategory: ActionCategory.disposition,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  for (final (name, size, scale) in [
    ('a desktop', const Size(1300, 2600), 1.0),
    ('a phone at twice the text size', const Size(360, 6000), 2.0),
  ]) {
    testWidgets('every outcome fits $name', (tester) async {
      await pumpForm(tester, size, scale);
      for (final outcome in EncounterDisposition.values) {
        final chip = find.byKey(Key('disposition-${outcome.name}'));
        if (chip.evaluate().isEmpty) continue;
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        // An overflow fails the test of itself.
        expect(tester.takeException(), isNull, reason: outcome.name);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('the chosen outcome is said in full, and its own fields follow', (tester) async {
    await pumpForm(tester, const Size(1300, 2600), 1);
    await tester.tap(find.byKey(const Key('disposition-referToHospital')));
    await tester.pumpAndSettle();
    expect(find.text('Transfer care to outside specialized hospital / facility'), findsOneWidget);
    expect(find.text('Receiving facility'), findsOneWidget);
    expect(find.text('Transport and escort'), findsOneWidget);
    expect(find.byKey(const Key('disposition-transport')), findsOneWidget);

    await tester.tap(find.byKey(const Key('disposition-dischargeHome')));
    await tester.pumpAndSettle();
    expect(find.text('Take-home medicines'), findsOneWidget);
    expect(find.text('Before discharge'), findsOneWidget);
    expect(find.text('Vitals Stable (<2h)'), findsOneWidget, reason: 'its label is stored with the order');
    expect(find.text('Transport and escort'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
