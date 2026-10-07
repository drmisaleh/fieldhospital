// The clinical module catalogue in Settings: editable exactly when the
// server would accept the write (configure_facility), a module added through
// the editor with a key that follows its name, the lines-by-modules matrix
// writing a line's capabilities, switching off behind a confirmation, and
// the editor at the largest text size on a phone.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/service_line.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/clinical_module_catalog_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

void main() {
  late MockDatabaseService db;

  Future<void> pump(
    WidgetTester tester,
    String role, {
    Size size = const Size(1600, 1400),
    double scale = 1.0,
    List<ServiceLine> lines = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'Someone',
      email: 's@x.org',
      role: role,
    );
    for (final line in lines) {
      await tester.runAsync(() => db.addServiceLine(line));
    }
    Get.put(PatientController(PatientRepository(db)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, routes) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: routes!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(child: ClinicalModulesConfigPanel()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  setUp(Get.reset);
  tearDown(() {
    AppToast.clearAll();
    ClinicalModuleCatalog.reset();
    Get.reset();
  });

  testWidgets('a nurse reads the catalogue but cannot change it',
      (tester) async {
    await pump(tester, 'nurse');
    expect(
      Get.find<AuthController>().can(AppPermissions.configureFacility),
      isFalse,
    );
    expect(find.text('Clinical Modules'), findsOneWidget);
    expect(find.text('Physiotherapy'), findsOneWidget);
    expect(find.byKey(const Key('clinical-module-add')), findsNothing);
    expect(find.byKey(const Key('clinical-module-edit-burns')), findsNothing);
  });

  testWidgets('every module says who it is for, from its own definition',
      (tester) async {
    await pump(tester, 'nurse');
    expect(find.textContaining('For: Female only'), findsOneWidget,
        reason: 'maternity, and only maternity');
    expect(find.textContaining('12–55'), findsNothing);
  });

  testWidgets('an administrator adds a module; its key follows its name',
      (tester) async {
    await pump(tester, AppRoles.admin);
    await tap(tester, find.byKey(const Key('clinical-module-add')));

    await tester.enterText(
        find.byKey(const Key('clinical-module-name')), 'Wound care');
    await tester.pump();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('clinical-module-key')))
          .controller!
          .text,
      'wound_care',
    );
    await tester.enterText(find.byKey(const Key('clinical-module-description')),
        'Dressings, drains and debridement');
    await tap(tester, find.byKey(const Key('clinical-module-service-er')));
    await tap(tester, find.byKey(const Key('clinical-module-icon-bandage')));
    await tap(tester, find.byKey(const Key('clinical-module-save')));

    final saved = (await tester.runAsync(
            () => db.getClinicalModulesStream().first))!
        .single;
    expect(saved.key, 'wound_care');
    expect(saved.isBuiltIn, isFalse);
    expect(saved.icon, 'bandage');
    expect(saved.services, {ServiceType.opd, ServiceType.admission});
    expect(saved.history.single.action, 'create');

    await settle(tester);
    expect(find.text('Wound care'), findsOneWidget);
    expect(find.text('Added here'), findsOneWidget);
  });

  testWidgets('an added module may keep a register, with its phases',
      (tester) async {
    await pump(tester, AppRoles.admin);
    Get.find<AuthController>().userCache['n1'] = UserProfile(
        uid: 'n1', name: 'Nurse Amal', email: 'n@x.org', role: 'nurse');
    await tap(tester, find.byKey(const Key('clinical-module-add')));
    await tester.enterText(
        find.byKey(const Key('clinical-module-name')), 'Chronic disease');
    expect(find.byKey(const Key('clinical-module-register-phases')),
        findsNothing);
    await tester.ensureVisible(
        find.byKey(const Key('clinical-module-keeps-register')));
    await tap(tester, find.byKey(const Key('clinical-module-keeps-register')));
    await tester.enterText(
        find.byKey(const Key('clinical-module-register-phases')),
        'Newly diagnosed, Controlled ,, Not controlled');
    await tester.ensureVisible(
        find.byKey(const Key('clinical-module-register-coordinator')));
    await tap(
        tester, find.byKey(const Key('clinical-module-register-coordinator')));
    await tap(tester, find.text('Nurse Amal').last);
    await tap(tester, find.byKey(const Key('clinical-module-save')));

    final saved = (await tester.runAsync(
            () => db.getClinicalModulesStream().first))!
        .single;
    expect(saved.keepsRegister, isTrue);
    expect(saved.registerCoordinatorId, 'n1');
    expect(saved.registerPhases,
        ['Newly diagnosed', 'Controlled', 'Not controlled']);
  });

  testWidgets('a built-in module is not offered a register', (tester) async {
    await pump(tester, AppRoles.admin);
    await tap(tester, find.byKey(const Key('clinical-module-edit-burns')));
    expect(find.byKey(const Key('clinical-module-keeps-register')),
        findsNothing,
        reason: 'it has its own page, and the database refuses one');
  });

  testWidgets('a key that is already a chart address is refused',
      (tester) async {
    await pump(tester, AppRoles.admin);
    await tap(tester, find.byKey(const Key('clinical-module-add')));
    await tester.enterText(
        find.byKey(const Key('clinical-module-name')), 'Notes');
    await tap(tester, find.byKey(const Key('clinical-module-save')));
    expect(find.text('"notes" is already a chart address'), findsOneWidget);
    expect(
        (await tester.runAsync(() => db.getClinicalModulesStream().first))!,
        isEmpty);
  });

  testWidgets("ticking the matrix writes the line's capabilities",
      (tester) async {
    await pump(tester, AppRoles.admin, lines: [
      ServiceLine(
        id: 'sl-ortho',
        name: 'Orthopaedics',
        code: 'ORT',
        createdAt: DateTime(2026, 10, 6),
      ),
    ]);
    expect(find.byKey(const Key('clinical-module-matrix')), findsOneWidget);
    await tap(
        tester, find.byKey(const ValueKey('matrix-sl-ortho-physiotherapy')));

    final line = (await tester.runAsync(
            () => db.getServiceLinesStream().first))!
        .single;
    expect(line.capabilities, [ClinicalModule.physiotherapy]);
    expect(line.history.last.reason, 'Physiotherapy module added');
  });

  testWidgets('switching a module off asks first', (tester) async {
    await pump(tester, AppRoles.admin);
    await tap(tester, find.byKey(const Key('clinical-module-toggle-burns')));
    expect(find.text('Switch off Burns?'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(ClinicalModule.burns.definition.isActive, isTrue);

    await tap(tester, find.byKey(const Key('clinical-module-toggle-burns')));
    await tap(tester, find.byKey(const Key('clinical-module-confirm-off')));
    expect(ClinicalModule.burns.definition.isActive, isFalse);
    expect(find.text('Switched off'), findsOneWidget);
  });

  testWidgets("maternity's patients are not a setting", (tester) async {
    await pump(tester, AppRoles.admin);
    await tap(tester, find.byKey(const Key('clinical-module-edit-maternity')));
    expect(find.textContaining('Female patients only'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
          (w) => w is FilterChip && w.label is Text && (w.label as Text).data == 'Male'),
      findsNothing,
    );
  });

  testWidgets('the editor fits a phone at 200% text', (tester) async {
    await pump(tester, AppRoles.admin, size: const Size(360, 800), scale: 2.0);
    await tap(tester, find.byKey(const Key('clinical-module-add')));
    expect(tester.takeException(), isNull);
  });
}
