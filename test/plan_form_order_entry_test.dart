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
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';

/// Placing orders: order sets in the orders-only form too, and straight to
/// the picker from the Order menu; an Add that says so on a phone, where the
/// staged list is under the form; and what Add found missing shown at the
/// field, where it used to be a "Validation Error" toast.
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(() {
    AppToast.clearAll();
    Get.reset();
  });

  Future<void> pumpForm(
    WidgetTester tester, {
    bool outsidePlan = false,
    bool openOrderSets = false,
    ActionCategory section = ActionCategory.laboratory,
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
        body: ClinicalPlanForm(
          patientId: 'p1',
          encounterId: 'e1',
          initialCategory: section,
          outsidePlan: outsidePlan,
          openOrderSets: openOrderSets,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  Future<void> tapAdd(WidgetTester tester, ActionCategory section) async {
    // A focused field scrolls itself back into view, away from the button.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final add = find.text('Add ${section.displayName} Action');
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
  }

  group('order sets', () {
    testWidgets('the orders-only form offers them, in a card of their own', (tester) async {
      await pumpForm(tester, outsidePlan: true);
      expect(find.text('Plan Type'), findsNothing, reason: 'still no plan details');
      expect(find.byKey(const Key('order-set-card')), findsOneWidget);
      await tester.tap(find.byKey(const Key('order-set-browse')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('order-set-picker')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('a new plan keeps them on its details card', (tester) async {
      await pumpForm(tester);
      expect(find.byKey(const Key('order-set-browse')), findsOneWidget);
      expect(find.byKey(const Key('order-set-card')), findsNothing);
      await unmount(tester);
    });

    testWidgets('openOrderSets opens the picker as the form appears', (tester) async {
      await pumpForm(tester, outsidePlan: true, openOrderSets: true);
      expect(find.byKey(const Key('order-set-picker')), findsOneWidget);

      // Closed, it stays closed.
      Navigator.of(tester.element(find.byKey(const Key('order-set-picker')))).pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('order-set-picker')), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('order-set-picker')), findsNothing);
      await unmount(tester);
    });

    testWidgets('without it, the form opens on the form', (tester) async {
      await pumpForm(tester, outsidePlan: true);
      expect(find.byKey(const Key('order-set-picker')), findsNothing);
      await unmount(tester);
    });
  });

  group('on a phone, where the staged list is under the form', () {
    testWidgets('an Add says what was added and how many are staged', (tester) async {
      await pumpForm(tester, outsidePlan: true, size: const Size(360, 800));
      await tester.ensureVisible(find.byKey(const Key('lab-priority-routine')));
      await tester.tap(find.byKey(const Key('lab-priority-routine')));
      await tester.ensureVisible(find.text('CBC'));
      await tester.tap(find.text('CBC'));
      await tester.pumpAndSettle();
      await tapAdd(tester, ActionCategory.laboratory);

      final toast = AppToast.toasts.last;
      expect(toast.type, ToastType.success);
      expect(toast.title, 'Order staged');
      expect(toast.message, allOf(startsWith('Added '), contains('CBC'), endsWith(' — 1 staged')));
      expect(toast.actionLabel, 'View');
      expect(find.text('1 action staged'), findsOneWidget);

      // Back up the form, for the next order; the footer's summary brings
      // the list back into view.
      await tester.ensureVisible(find.byKey(const Key('lab-priority-routine')));
      await tester.pumpAndSettle();
      final list = find.text('Orders (1)');
      final footerTop = tester.getTopLeft(find.byKey(const Key('staged-summary'))).dy;
      expect(tester.getTopLeft(list).dy, greaterThan(footerTop), reason: 'out of sight, under the form');
      await tester.tap(find.byKey(const Key('staged-summary')));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(list).dy, lessThan(footerTop));
      await unmount(tester);
    });

    testWidgets('and at twice the text size', (tester) async {
      await pumpForm(
        tester,
        outsidePlan: true,
        section: ActionCategory.followUp,
        size: const Size(360, 800),
        textScale: 2,
      );
      await tester.enterText(find.byKey(const Key('followup-title')), 'Recheck Hb');
      await tapAdd(tester, ActionCategory.followUp);
      expect(AppToast.toasts.last.message, 'Added Recheck Hb — 1 staged');
      await tester.ensureVisible(find.byKey(const Key('staged-summary')));
      await tester.tap(find.byKey(const Key('staged-summary')));
      await tester.pumpAndSettle();
      await unmount(tester);
    });

    testWidgets('beside the form, where the list shows it, no toast', (tester) async {
      await pumpForm(tester, outsidePlan: true, section: ActionCategory.followUp);
      await tester.enterText(find.byKey(const Key('followup-title')), 'Repeat CT head');
      await tapAdd(tester, ActionCategory.followUp);
      expect(AppToast.toasts.where((t) => t.title == 'Order staged'), isEmpty);
      expect(find.text('Orders (1)'), findsOneWidget);
      await unmount(tester);
    });
  });

  group('what Add found missing is shown at its field', () {
    testWidgets('a missing priority, under the priority, until one is chosen', (tester) async {
      await pumpForm(tester);
      await tester.ensureVisible(find.text('CBC'));
      await tester.tap(find.text('CBC'));
      await tester.pumpAndSettle();
      await tapAdd(tester, ActionCategory.laboratory);

      final error = find.byKey(const Key('add-error-lab-priority'));
      expect(error, findsOneWidget);
      expect(tester.widget<Text>(error).data, 'Choose the priority of the lab request.');
      expect(find.byKey(const Key('lab-priority-unset')), findsNothing);
      // The toast names what is missing.
      expect(AppToast.toasts.last.title, 'Not added: priority missing');

      await tester.ensureVisible(find.byKey(const Key('lab-priority-routine')));
      await tester.tap(find.byKey(const Key('lab-priority-routine')));
      await tester.pumpAndSettle();
      expect(error, findsNothing);
      await unmount(tester);
    });

    testWidgets('a missing test, under the tests', (tester) async {
      await pumpForm(tester);
      await tapAdd(tester, ActionCategory.laboratory);
      expect(find.byKey(const Key('add-error-lab-tests')), findsOneWidget);
      expect(AppToast.toasts.last.title, 'Not added: test missing');
      await unmount(tester);
    });

    testWidgets('an empty field, as its error text, until it is typed in', (tester) async {
      await pumpForm(tester, outsidePlan: true, section: ActionCategory.followUp);
      await tapAdd(tester, ActionCategory.followUp);
      InputDecoration decoration() =>
          tester.widget<TextField>(find.byKey(const Key('followup-title'))).decoration!;
      expect(decoration().errorText, 'Say what to follow up.');
      expect(AppToast.toasts.last.title, 'Not added: follow-up missing');
      expect(AppToast.toasts.where((t) => t.title == 'Validation Error'), isEmpty);

      await tester.enterText(find.byKey(const Key('followup-title')), 'R');
      await tester.pumpAndSettle();
      expect(decoration().errorText, isNull);
      await unmount(tester);
    });

    testWidgets('another section starts without it', (tester) async {
      await pumpForm(tester);
      await tapAdd(tester, ActionCategory.laboratory);
      expect(find.byKey(const Key('add-error-lab-priority')), findsNothing,
          reason: 'the tests are checked first');
      expect(find.byKey(const Key('add-error-lab-tests')), findsOneWidget);

      final imaging = find
          .ancestor(of: find.text(ActionCategory.radiology.displayName), matching: find.byType(ChoiceChip))
          .first;
      await tester.ensureVisible(imaging);
      await tester.tap(imaging);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('add-error-lab-tests')), findsNothing);
      expect(find.byKey(const Key('imaging-priority-unset')), findsOneWidget,
          reason: 'the new section has no error until its own Add');
      await unmount(tester);
    });
  });

  testWidgets('the empty staged list does not send the clinician to the left', (tester) async {
    await pumpForm(tester, size: const Size(360, 800), outsidePlan: true);
    expect(find.textContaining('on the left'), findsNothing);
    expect(
      find.text('Choose a category, fill in the order and add it, or use an order set.'),
      findsOneWidget,
    );
    await unmount(tester);
  });
}
