import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/clinical_plan_templates.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/order_set_picker.dart';

/// The plan form's order sets: one row - Browse, and up to three that fit
/// the chart - where they used to be a wall of chips above the orders, most
/// of them offered for no reason ("Diagnosis-Aware" with no diagnosis).
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  Future<void> pumpForm(
    WidgetTester tester, {
    List<String> diagnoses = const [],
    Size size = const Size(1400, 1400),
    double textScale = 1,
  }) async {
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
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: ClinicalPlanForm(patientId: 'p1', encounterId: 'e1', activeDiagnoses: diagnoses),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  String titleField(WidgetTester tester) => tester
      .widget<TextField>(find.widgetWithText(TextField, 'Plan Title'))
      .controller!
      .text;

  test('a set fits a diagnosis that holds one of its keys, and nothing fits none', () {
    final sepsis = ClinicalPlanTemplates.getAvailableOrderSets()
        .firstWhere((t) => t.title == 'Severe Sepsis Protocol');
    expect(ClinicalPlanTemplates.matchesDiagnoses(sepsis, ['Urosepsis']), isTrue);
    expect(ClinicalPlanTemplates.matchesDiagnoses(sepsis, ['Femur fracture']), isFalse);
    expect(ClinicalPlanTemplates.matchesDiagnoses(sepsis, const []), isFalse,
        reason: 'no fallback to everything');
  });

  testWidgets('with no diagnosis: one Browse button, nothing suggested, no wall of chips',
      (tester) async {
    await pumpForm(tester);
    expect(find.byKey(const Key('order-set-browse')), findsOneWidget);
    expect(find.text('Suggested:'), findsNothing);
    expect(find.text('Diagnosis-Aware Order Sets'), findsNothing);
    expect(find.byType(ActionChip), findsNothing);
    await unmount(tester);
  });

  testWidgets('a matching set is one tap away, and only that one', (tester) async {
    await pumpForm(tester, diagnoses: ['Severe sepsis']);
    expect(find.byKey(const Key('order-set-quick-Severe Sepsis Protocol')), findsOneWidget);
    expect(find.byKey(const Key('order-set-quick-Acute Appendicitis Bundle')), findsNothing);

    await tester.tap(find.byKey(const Key('order-set-quick-Severe Sepsis Protocol')));
    await tester.pumpAndSettle();
    expect(titleField(tester), 'Severe Sepsis Protocol');
    await unmount(tester);
  });

  testWidgets('the picker groups by why, searches the orders, previews, and adds',
      (tester) async {
    await pumpForm(tester, diagnoses: ['Severe sepsis']);
    await tester.tap(find.byKey(const Key('order-set-browse')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('order-set-picker')), findsOneWidget);
    expect(find.text('Matches the diagnoses'), findsOneWidget);
    expect(find.text('Other order sets'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('order-set-summary-Severe Sepsis Protocol'))).data,
      startsWith('6 orders · 1 Laboratory'),
    );

    // Found by an order inside it, not only by its name.
    await tester.enterText(find.byKey(const Key('order-set-search')), 'lactate');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('order-set-Severe Sepsis Protocol')), findsOneWidget);
    expect(find.byKey(const Key('order-set-Acute Appendicitis Bundle')), findsNothing);

    // Opened, it lists what it would add.
    await tester.tap(find.descendant(
      of: find.byKey(const Key('order-set-picker')),
      matching: find.text('Severe Sepsis Protocol'),
    ));
    await tester.pumpAndSettle();
    final orders = find.byKey(const Key('order-set-orders-Severe Sepsis Protocol'));
    expect(orders, findsOneWidget);
    expect(find.descendant(of: orders, matching: find.textContaining('Crystalloid')),
        findsOneWidget);

    await tester.tap(find.byKey(const Key('order-set-add-Severe Sepsis Protocol')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('order-set-picker')), findsNothing);
    expect(titleField(tester), 'Severe Sepsis Protocol');
    await unmount(tester);
  });

  testWidgets('a search that finds nothing says so', (tester) async {
    await pumpForm(tester);
    await tester.tap(find.byKey(const Key('order-set-browse')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('order-set-search')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No order set matches "zzz"'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the picker fits a phone at twice the text size', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sets = ClinicalPlanTemplates.getAvailableOrderSets();
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => OrderSetPicker.show(
              context,
              groups: [
                OrderSetGroup(
                  title: 'Matches the diagnoses',
                  icon: Icons.auto_awesome,
                  hue: AppPalette.teal600,
                  sets: sets,
                  suggested: true,
                ),
              ],
              ordersOf: (t) => t.actionBuilder(
                patientId: 'p1',
                encounterId: 'e1',
                planId: '',
                clinicianName: 'Dr. Haddad',
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // The first set, opened: the longest of what a row holds.
    await tester.tap(find.text('Acute Appendicitis Bundle'));
    await tester.pumpAndSettle();
    // An overflow fails the test of itself.
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('order-set-orders-Acute Appendicitis Bundle')), findsOneWidget);
  });
}
