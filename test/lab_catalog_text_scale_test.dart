// The laboratory catalogue and its editors at the largest text size on a
// phone: nothing overflows. And the catalogue is never passed off as the
// site's when it is not: while it loads the panel says so, and when the
// database could only serve the built-in list, a banner says that and
// nothing can be edited.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_catalog_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

/// A database that could not read the site's catalogue and served the
/// built-in list instead.
class _FallbackDatabase extends MockDatabaseService {
  @override
  String? get labCatalogFallbackReason => 'The site catalog could not be read: offline';
}

/// A database whose catalogue has not arrived yet.
class _LoadingDatabase extends MockDatabaseService {
  @override
  Stream<List<LabTest>> getLabCatalogStream({bool activeOnly = true}) => const Stream.empty();
}

void main() {
  Future<void> pump(
    WidgetTester tester, {
    MockDatabaseService? database,
    double scale = 2.0,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final db = database ?? MockDatabaseService();
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Tech', email: 't@x.org', role: 'labTech');
    Get.put(PatientController(PatientRepository(db)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        // As the app does it: one MediaQuery above every route, so the
        // dialogs get the text size too.
        builder: (context, routes) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: routes!,
        ),
        home: const Scaffold(body: SingleChildScrollView(child: LabCatalogPanel())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  setUp(Get.reset);
  tearDown(Get.reset);

  testWidgets('the catalogue lays out at 200% on a phone', (tester) async {
    await pump(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Laboratory Test & Diagnostic Catalog'), findsOneWidget);
    expect(find.text('Add Lab Test'), findsOneWidget);
    expect(find.byTooltip('Edit Test'), findsWidgets);
  });

  testWidgets('the test editor lays out at 200% on a phone', (tester) async {
    await pump(tester);
    await tapVisible(tester, find.byTooltip('Edit Test').first);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('lt-name')), findsOneWidget);
    expect(find.byKey(const Key('lt-save')), findsOneWidget);

    // The new-test editor, with its empty parameter list.
    await tapVisible(tester, find.text('Cancel'));
    await tapVisible(tester, find.text('Add Lab Test'));
    expect(tester.takeException(), isNull);
    expect(find.text('Add Laboratory Test'), findsOneWidget);
  });

  testWidgets('the parameter and age-band editors lay out at 200% on a phone', (tester) async {
    await pump(tester);
    await tapVisible(tester, find.byTooltip('Edit Test').first);
    await tapVisible(tester, find.byTooltip('Edit parameter').first);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('lc-name')), findsOneWidget);
    expect(find.byKey(const Key('lc-save')), findsOneWidget);

    // An age band.
    await tapVisible(tester, find.byKey(const Key('lc-add-band')));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('lr-label')), findsOneWidget);
    await tapVisible(tester, find.text('Cancel').last);

    // A parameter answered from a list, with its abnormal and critical answers.
    await tapVisible(tester, find.byKey(const Key('lc-result-type')));
    await tester.tap(find.text('One of a list').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('lc-options')), findsOneWidget);
    expect(find.byKey(const Key('lc-abnormal-options')), findsOneWidget);
    expect(find.byKey(const Key('lc-critical-options')), findsOneWidget);
  });

  testWidgets('the built-in list is shown for reference only and cannot be edited', (tester) async {
    await pump(tester, database: _FallbackDatabase(), scale: 1.0);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('lab-catalog-fallback-banner')), findsOneWidget);
    expect(find.textContaining('could not be read: offline'), findsOneWidget);
    expect(find.textContaining('for reference only'), findsOneWidget);
    // The list is still there to read, but nothing offers to change it.
    expect(find.text('CBC'), findsWidgets);
    expect(find.text('Add Lab Test'), findsNothing);
    expect(find.byTooltip('Edit Test'), findsNothing);
  });

  testWidgets('the banner lays out at 200% on a phone', (tester) async {
    await pump(tester, database: _FallbackDatabase());
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('lab-catalog-fallback-banner')), findsOneWidget);
  });

  testWidgets('while the catalogue loads, the built-in list is not shown in its place', (tester) async {
    await pump(tester, database: _LoadingDatabase());
    expect(tester.takeException(), isNull);
    expect(find.byType(AppLoadingState), findsOneWidget);
    expect(find.byTooltip('Edit Test'), findsNothing);
    expect(find.text(BuiltInLabCatalog.standard.first.name), findsNothing);
  });
}
