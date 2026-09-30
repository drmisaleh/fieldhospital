// The catalog editor persists what it saves, and a test's parameters are
// edited in the same dialog. Before this, Save only touched an in-memory
// list and a parameter could not be added at all.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_catalog_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

void main() {
  late MockDatabaseService db;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Tech', email: 't@x.org', role: 'labTech');
    Get.put(PatientController(PatientRepository(db)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: LabCatalogPanel()))),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  setUp(Get.reset);
  tearDown(Get.reset);

  testWidgets('a new test with a parameter is saved to the catalog', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Add Lab Test'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('lt-name')), 'C-Reactive Protein');
    await tester.enterText(find.byKey(const Key('lt-code')), 'CRP');

    // The category is chosen, not typed.
    expect(find.byKey(const Key('lt-category')), findsOneWidget);
    await tester.tap(find.byKey(const Key('lt-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(LabTestCategories.chemistry).last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('lt-add-parameter')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lc-name')), 'CRP');
    await tester.enterText(find.byKey(const Key('lc-code')), 'crp');
    await tester.enterText(find.widgetWithText(TextField, 'Unit'), 'mg/L');
    await tester.enterText(find.widgetWithText(TextField, 'Normal low'), '0');
    await tester.enterText(find.widgetWithText(TextField, 'Normal high'), '5');
    await tester.tap(find.byKey(const Key('lc-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('lt-parameter-crp')), findsOneWidget);
    await tester.tap(find.byKey(const Key('lt-save')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    final saved = (await db.getLabCatalog(activeOnly: false))
        .firstWhere((t) => t.code == 'CRP');
    expect(saved.category, LabTestCategories.chemistry);
    expect(saved.components, hasLength(1));
    expect(saved.components.single.unit, 'mg/L');
    expect(saved.components.single.refRangeHigh, 5);
    expect(saved.isPanel, isFalse);
  });

  testWidgets('a parameter is added to an existing test and survives reload', (tester) async {
    await pump(tester);
    final before = (await db.getLabCatalog(activeOnly: false)).firstWhere((t) => t.code == 'LYTES');
    expect(before.components.map((c) => c.code), isNot(contains('ca')));

    await tester.tap(find.byTooltip('Edit Test').at(1));
    await tester.pumpAndSettle();
    expect(find.text('Edit ${before.name}'), findsOneWidget);

    await tester.tap(find.byKey(const Key('lt-add-parameter')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lc-name')), 'Calcium');
    await tester.enterText(find.byKey(const Key('lc-code')), 'ca');
    await tester.tap(find.byKey(const Key('lc-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lt-save')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    final after = (await db.getLabCatalog(activeOnly: false)).firstWhere((t) => t.code == 'LYTES');
    expect(after.components.map((c) => c.code), containsAll(['na', 'k', 'ca']));
    expect(after.components.last.code, 'ca');
    expect(after.components.last.labTestId, after.id);
  });

  testWidgets('a duplicate parameter code is refused inside the test', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Edit Test').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lt-add-parameter')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lc-name')), 'Haemoglobin again');
    await tester.enterText(find.byKey(const Key('lc-code')), 'HB');
    await tester.tap(find.byKey(const Key('lc-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('already used by another parameter'), findsOneWidget);
  });

  testWidgets('an age band is added to a parameter and saved with the test', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Edit Test').first);
    await tester.pumpAndSettle();
    // The first parameter of the first test (the CBC's haemoglobin).
    await tester.tap(find.byTooltip('Edit parameter').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lc-add-band')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lr-label')), 'Child (1–12 y)');
    await tester.enterText(find.widgetWithText(TextField, 'From age'), '1');
    await tester.enterText(find.widgetWithText(TextField, 'To age (exclusive, blank for none)'), '12');
    await tester.enterText(find.byKey(const Key('lr-low')), '11');
    await tester.enterText(find.byKey(const Key('lr-high')), '15');
    await tester.tap(find.byKey(const Key('lr-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lc-band-0')), findsOneWidget);
    await tester.tap(find.byKey(const Key('lc-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lt-save')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    final cbc = (await db.getLabCatalog(activeOnly: false)).firstWhere((t) => t.code == 'CBC');
    final hb = cbc.components.first;
    expect(hb.ranges, hasLength(1));
    expect(hb.ranges.single.minAgeDays, 365);
    expect(hb.ranges.single.maxAgeDays, 12 * 365);
    expect(hb.ranges.single.componentId, hb.id);
    expect(hb.evaluateFlag(11.5, gender: 'male', ageDays: 5 * 365), LabResultFlag.normal);
    expect(hb.evaluateFlag(11.5, gender: 'male', ageDays: 30 * 365), LabResultFlag.low);
  });

  test('a category the data holds but the list does not stays selectable', () {
    final all = LabTestCategories.withExtras(['Hematology', 'Veterinary', '']);
    expect(all, contains('Veterinary'));
    expect(all.where((c) => c == 'Hematology'), hasLength(1));
    expect(all, isNot(contains('')));
  });
}
