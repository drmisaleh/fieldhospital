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

/// The plan form on a phone at twice the text size: the header, the plan
/// card, the order categories and each category's form, the staged orders.
/// It ran off the screen in some twenty places.
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  for (final (width, scale, shown) in [(360.0, 1.0, false), (1300.0, 2.0, true), (1300.0, 1.0, true)]) {
    testWidgets('the header subtitle ${shown ? 'shows' : 'hides'} at ${width.toInt()}px, '
        '${(scale * 100).toInt()}% text', (tester) async {
      Get.put<DatabaseService>(MockDatabaseService());
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value =
          UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
      await tester.pump(const Duration(milliseconds: 500));
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const Scaffold(body: ClinicalPlanForm(patientId: 'p1', encounterId: 'e1')),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('plan-form-subtitle')), shown ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  for (final category in ActionCategory.values.where((c) => c != ActionCategory.referral)) {
    testWidgets('${category.name} fits a phone at twice the text size', (tester) async {
      Get.put<DatabaseService>(MockDatabaseService());
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value =
          UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
      await tester.pump(const Duration(milliseconds: 500));
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final overflows = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        final text = details.toString();
        if (text.contains('overflowed')) {
          final where = RegExp(r'clinical_plan_form\.dart:(\d+)').firstMatch(text)?.group(0) ??
              RegExp(r'lib/ui/[^ \n]+\.dart:\d+').firstMatch(text)?.group(0) ??
              'unknown';
          overflows.add(where);
        } else {
          previous?.call(details);
        }
      };
      addTearDown(() => FlutterError.onError = previous);

      await tester.pumpWidget(GetMaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: ClinicalPlanForm(
            patientId: 'p1',
            encounterId: 'e1',
            activeDiagnoses: const ['Severe sepsis'],
            initialCategory: category,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      // Down the whole form, so every part is laid out.
      final scrollable = find.byType(Scrollable).first;
      for (var i = 0; i < 12; i++) {
        await tester.drag(scrollable, const Offset(0, -600), warnIfMissed: false);
        await tester.pumpAndSettle();
      }
      FlutterError.onError = previous;
      expect(overflows.toSet().toList()..sort(), isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
