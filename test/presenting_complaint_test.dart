// The complaint list (docs/presenting-complaints-design.md): search finds a
// complaint by any of its words, a complaint brings only the modules the
// visit and the patient can have, MHPSS is only ever suggested, and the
// Settings panel edits the list exactly when the server would accept it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/presenting_complaint.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/presenting_complaint_catalog_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

Patient _patient(Gender gender) => Patient(
  id: 'p1',
  name: 'Test',
  dateOfBirth: DateTime(1990),
  nationalId: 'X',
  gender: gender,
  phoneNumbers: const [],
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  final catalog = PresentingComplaintCatalog(
    complaints: kPresentingComplaintSeed,
    links: [
      ...kComplaintModuleLinkSeed,
      // A row that says "adds MHPSS" is still only a suggestion.
      const ComplaintModuleLink(complaintCode: 'SYS_FEVER', moduleKey: 'mhpss'),
      const ComplaintModuleLink(
        complaintCode: 'TRAU_CUT',
        moduleKey: 'trauma',
        mode: ComplaintModuleMode.offer,
      ),
    ],
  );

  group('search', () {
    test('finds a complaint by its name, a term or its code', () {
      for (final q in ['gun', 'GSW', 'bullet', 'trau_gsw']) {
        expect(
          catalog.search(q, ServiceType.er).map((c) => c.code),
          contains('TRAU_GSW'),
          reason: q,
        );
      }
    });

    test('a visit purpose is not offered at the ER desk', () {
      expect(
        catalog.search('', ServiceType.er).map((c) => c.code),
        isNot(contains('PURP_DSG')),
      );
      expect(catalog.search('dressing', ServiceType.opd).map((c) => c.code), [
        'PURP_DSG',
      ]);
    });

    test('a retired complaint is not offered', () {
      final retired = PresentingComplaintCatalog(
        complaints: [
          kPresentingComplaintSeed
              .firstWhere((c) => c.code == 'SYS_FEVER')
              .copyWith(isActive: false),
        ],
      );
      expect(retired.search('fever', ServiceType.er), isEmpty);
    });

    test('a name that starts with the word comes first', () {
      expect(
        catalog.search('s', ServiceType.er).first.name.toLowerCase(),
        startsWith('s'),
      );
    });
  });

  group('what complaints bring', () {
    test('a gunshot wound adds Trauma in the ER', () {
      final m = catalog.modulesFor(['TRAU_GSW'], service: ServiceType.er);
      expect(m.attach, [ClinicalModule.trauma]);
      expect(m.offer, isEmpty);
    });

    test('MHPSS is only ever suggested', () {
      final m = catalog.modulesFor([
        'SYS_FEVER',
        'NEUR_SUICIDE',
      ], service: ServiceType.er);
      expect(m.attach, isEmpty);
      expect(m.offer, [ClinicalModule.mhpss]);
    });

    test('a module one complaint adds and another suggests is added', () {
      final m = catalog.modulesFor([
        'TRAU_CUT',
        'TRAU_GSW',
      ], service: ServiceType.er);
      expect(m.attach, [ClinicalModule.trauma]);
      expect(m.offer, isEmpty);
    });

    test('Maternity is left off a male record rather than refused', () {
      expect(
        catalog
            .modulesFor(
              ['OBS_LABOR'],
              service: ServiceType.er,
              patient: _patient(Gender.male),
            )
            .attach,
        isEmpty,
      );
      expect(
        catalog
            .modulesFor(
              ['OBS_LABOR'],
              service: ServiceType.er,
              patient: _patient(Gender.female),
            )
            .attach,
        [ClinicalModule.maternity],
      );
    });

    test('a module the service does not use is left off', () {
      // Burns is ER and inpatient work, not outpatients.
      expect(
        catalog.modulesFor(['ENV_BURN'], service: ServiceType.opd).isEmpty,
        isTrue,
      );
    });
  });

  test('a complaint reads back as it was written', () {
    const c = PresentingComplaint(
      code: 'TRAU_SV',
      name: 'Sexual violence',
      nameAr: 'عنف جنسي',
      searchTerms: ['rape'],
      group: 'Injuries and wounds',
      services: {ServiceType.er},
      confidential: true,
      sortOrder: 390,
    );
    final back = PresentingComplaint.fromMap(c.toMap());
    expect(back.toMap(), c.toMap());
    expect(PresentingComplaint.codeProblem('trau_sv'), isNotNull);
    expect(PresentingComplaint.codeProblem('TRAU_SV'), isNull);
  });

  group('Settings panel', () {
    late MockDatabaseService db;

    Future<void> pump(
      WidgetTester tester,
      String role, {
      Size size = const Size(1600, 1400),
      double scale = 1.0,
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
      Get.put(PatientController(PatientRepository(db)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, routes) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: routes!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: PresentingComplaintCatalogPanel(),
            ),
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
      Get.reset();
    });

    testWidgets('a nurse reads the list but cannot change it', (tester) async {
      await pump(tester, 'nurse');
      expect(find.byKey(const ValueKey('complaint-TRAU_GSW')), findsOneWidget);
      expect(find.text('Adds Trauma'), findsOneWidget);
      expect(find.text('Confidential'), findsOneWidget);
      expect(find.byKey(const Key('complaint-add')), findsNothing);
      expect(
        find.byKey(const ValueKey('complaint-edit-TRAU_GSW')),
        findsNothing,
      );
    });

    testWidgets('an administrator adds a complaint and what it brings', (
      tester,
    ) async {
      await pump(tester, AppRoles.admin);
      await tap(tester, find.byKey(const Key('complaint-add')));
      await tester.enterText(
        find.byKey(const Key('complaint-name')),
        'Stab wound',
      );
      await tester.enterText(
        find.byKey(const Key('complaint-code')),
        'TRAU_STAB',
      );
      await tester.enterText(
        find.byKey(const Key('complaint-group')),
        'Injuries and wounds',
      );
      await tap(
        tester,
        find.byKey(const ValueKey('complaint-module-trauma-attach')),
      );
      // MHPSS may be suggested, never added.
      expect(
        find.byKey(const ValueKey('complaint-module-mhpss-attach')),
        findsNothing,
      );
      await tap(
        tester,
        find.byKey(const ValueKey('complaint-module-mhpss-offer')),
      );
      await tap(tester, find.byKey(const Key('complaint-save')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await settle(tester);

      final saved = await tester.runAsync(
        () => db.getPresentingComplaintsStream().first,
      );
      expect(saved!.map((c) => c.code), contains('TRAU_STAB'));
      final links = await tester.runAsync(
        () => db.getComplaintModuleLinksStream().first,
      );
      expect(
        links!
            .where((l) => l.complaintCode == 'TRAU_STAB')
            .map((l) => '${l.moduleKey}:${l.mode.wire}')
            .toSet(),
        {'trauma:attach', 'mhpss:offer'},
      );
    });

    testWidgets('retiring hides a complaint until retired ones are shown', (
      tester,
    ) async {
      await pump(tester, AppRoles.admin);
      await tap(
        tester,
        find.byKey(const ValueKey('complaint-toggle-SYS_FEVER')),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await settle(tester);
      expect(find.byKey(const ValueKey('complaint-SYS_FEVER')), findsNothing);
      await tap(
        tester,
        find.byKey(const Key('complaint-catalog-show-retired')),
      );
      expect(find.byKey(const ValueKey('complaint-SYS_FEVER')), findsOneWidget);
      expect(find.text('Retired'), findsOneWidget);
    });

    testWidgets('the panel and editor fit a phone at 200% text', (
      tester,
    ) async {
      await pump(
        tester,
        AppRoles.admin,
        size: const Size(360, 800),
        scale: 2.0,
      );
      expect(tester.takeException(), isNull);
      await tap(tester, find.byKey(const ValueKey('complaint-edit-TRAU_GSW')));
      expect(tester.takeException(), isNull);
    });
  });
}
