// The imaging study catalog (20261224300000): the built-in list keeps the
// rules the table enforces and matches the migration's seed; the panel's
// edit button appears exactly when the server would accept the write; and
// the editor cannot build a study the table would refuse.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/imaging_models.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/radiology/widgets/imaging_catalog_panel.dart';

void main() {
  const catalog = BuiltInImagingCatalog.standard;

  group('the built-in catalog', () {
    test('keeps the rules the table enforces', () {
      final codes = <String>{};
      for (final s in catalog) {
        expect(RegExp(r'^[a-z0-9_]+$').hasMatch(s.code), isTrue, reason: s.code);
        expect(codes.add(s.code), isTrue, reason: 'duplicate ${s.code}');
        if (s.pointOfCare) expect(s.isDoctorPerformed, isTrue, reason: s.code);
        if (s.isReferral) {
          expect(s.portableCapable || s.pointOfCare, isFalse, reason: s.code);
        }
      }
    });

    test('ultrasound is a doctor\'s, and eFAST is recorded, not requested', () {
      for (final s in catalog.where((s) => s.modality == ImagingModality.ultrasound)) {
        expect(s.isDoctorPerformed, isTrue, reason: s.code);
        expect(s.isRadiographerWork, isFalse, reason: s.code);
      }
      final efast = ImagingStudy.forOrderedTest('us_efast', catalog)!;
      expect(efast.pointOfCare, isTrue);
      expect(efast.findingsForm, ImagingFindingsForm.efast);
    });

    test('CT and MRI are referred out', () {
      for (final s in catalog.where(
        (s) => s.modality == ImagingModality.ct || s.modality == ImagingModality.mri,
      )) {
        expect(s.isReferral, isTrue, reason: s.code);
      }
    });

    test('matches the migration seed, code for code', () {
      final sql = File(
        'supabase/migrations/20261224300000_imaging_studies_are_a_catalogue.sql',
      ).readAsStringSync();
      final seeded = RegExp(r"^\s*\('([a-z0-9_]+)',", multiLine: true)
          .allMatches(sql)
          .map((m) => m.group(1))
          .toSet();
      expect(seeded, catalog.map((s) => s.code).toSet());
    });
  });

  test('a study survives the database row and back', () {
    final s = ImagingStudy.forOrderedTest('ct_chest', catalog)!;
    final row = s.toMap();
    expect(row['availability'], 'referral');
    expect(row['performed_by'], 'radiographer');
    final back = ImagingStudy.fromMap(row);
    expect(back.toMap(), row);
  });

  test('blank text is saved as no value', () {
    const s = ImagingStudy(
      id: '',
      code: 'xr_x',
      name: 'X',
      modality: ImagingModality.xray,
      bodyRegion: '  ',
      instructions: '',
    );
    expect(s.toMap()['body_region'], isNull);
    expect(s.toMap()['instructions'], isNull);
  });

  test('maintaining the imaging catalog is its own permission', () {
    final codes = AppPermissions.all.map((p) => p.code).toSet();
    expect(codes, contains(AppPermissions.manageImagingCatalog));
    final grants = {
      for (final r in MockAuthService.mockRoles) r.id: r.permissions.toSet(),
    };
    expect(grants['xrayTech'], contains(AppPermissions.manageImagingCatalog));
    expect(grants['doctor'], isNot(contains(AppPermissions.manageImagingCatalog)));
  });

  group('the catalog panel', () {
    Future<void> pump(WidgetTester tester, String role, {double textScale = 1, Size? size}) async {
      tester.view.physicalSize = size ?? const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(uid: 'u1', name: 'Someone', email: 's@x.org', role: role);
      Get.put(PatientController(PatientRepository(db)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: size ?? const Size(1600, 1200),
              textScaler: TextScaler.linear(textScale),
            ),
            child: const Scaffold(body: SingleChildScrollView(child: ImagingCatalogPanel())),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
    }

    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('a radiographer may add and edit studies', (tester) async {
      await pump(tester, 'xrayTech');
      expect(find.byKey(const Key('imaging-catalog-add')), findsOneWidget);
      expect(find.byKey(const Key('imaging-study-edit-xr_chest')), findsOneWidget);
    });

    testWidgets('a doctor sees the catalog but cannot change it', (tester) async {
      await pump(tester, 'doctor');
      expect(find.text('Imaging Study Catalog'), findsOneWidget);
      expect(find.byKey(const Key('imaging-study-xr_chest')), findsOneWidget);
      expect(find.byKey(const Key('imaging-catalog-add')), findsNothing);
      expect(find.byKey(const Key('imaging-study-edit-xr_chest')), findsNothing);
    });

    testWidgets('the referral filter lists only referred studies', (tester) async {
      await pump(tester, 'doctor');
      await tester.tap(find.byKey(const Key('imaging-catalog-filter-referral')));
      await tester.pump();
      expect(find.byKey(const Key('imaging-study-ct_head')), findsOneWidget);
      expect(find.byKey(const Key('imaging-study-xr_chest')), findsNothing);
      expect(find.byKey(const Key('imaging-study-us_efast')), findsNothing);
    });

    testWidgets('holds at 200% text on a phone', (tester) async {
      await pump(tester, 'xrayTech', textScale: 2, size: const Size(360, 800));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('imaging-study-xr_chest')), findsOneWidget);
    });
  });

  group('the study editor', () {
    Future<List<ImagingStudy?>> open(
      WidgetTester tester, {
      ImagingStudy? existing,
      Set<String> taken = const {},
      double textScale = 1,
    }) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final popped = <ImagingStudy?>[];
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: const Size(1200, 1600), textScaler: TextScaler.linear(textScale)),
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () async => popped.add(await showDialog<ImagingStudy>(
                      context: context,
                      builder: (_) => ImagingStudyEditDialog(existing: existing, takenCodes: taken),
                    )),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return popped;
    }

    testWidgets('a referral cannot be portable, and names its hospital', (tester) async {
      final popped = await open(tester);
      await tester.enterText(find.byKey(const Key('imaging-edit-name')), 'CT orbits');
      await tester.enterText(find.byKey(const Key('imaging-edit-code')), 'ct_orbits');
      await tester.tap(find.byKey(const Key('imaging-edit-portable')));
      await tester.pump();
      await tester.tap(find.text('Referral'));
      await tester.pump();
      final portable = tester.widget<SwitchListTile>(find.byKey(const Key('imaging-edit-portable')));
      expect(portable.value, isFalse);
      expect(portable.onChanged, isNull);
      await tester.enterText(find.byKey(const Key('imaging-edit-facility')), 'City Hospital');
      await tester.ensureVisible(find.byKey(const Key('imaging-edit-save')));
      await tester.tap(find.byKey(const Key('imaging-edit-save')));
      await tester.pumpAndSettle();
      final s = popped.single!;
      expect(s.isReferral, isTrue);
      expect(s.portableCapable, isFalse);
      expect(s.referralFacility, 'City Hospital');
    });

    testWidgets('an ultrasound is a doctor\'s, and may be recorded at the bedside', (tester) async {
      final popped = await open(tester);
      await tester.enterText(find.byKey(const Key('imaging-edit-name')), 'Lung ultrasound');
      await tester.enterText(find.byKey(const Key('imaging-edit-code')), 'us_lung');
      await tester.tap(find.byKey(const Key('imaging-edit-modality')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ultrasound').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('imaging-edit-point-of-care')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('imaging-edit-save')));
      await tester.tap(find.byKey(const Key('imaging-edit-save')));
      await tester.pumpAndSettle();
      final s = popped.single!;
      expect(s.isDoctorPerformed, isTrue);
      expect(s.pointOfCare, isTrue);
    });

    testWidgets('refuses a code another study uses, or one with capitals', (tester) async {
      final popped = await open(tester, taken: {'xr_chest'});
      await tester.enterText(find.byKey(const Key('imaging-edit-name')), 'Chest');
      await tester.enterText(find.byKey(const Key('imaging-edit-code')), 'xr_chest');
      await tester.ensureVisible(find.byKey(const Key('imaging-edit-save')));
      await tester.tap(find.byKey(const Key('imaging-edit-save')));
      await tester.pump();
      expect(find.text('Code xr_chest is already used by another study.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('imaging-edit-code')), 'XR Chest');
      await tester.tap(find.byKey(const Key('imaging-edit-save')));
      await tester.pump();
      expect(find.byKey(const Key('imaging-edit-error')), findsOneWidget);
      expect(popped, isEmpty);
    });

    testWidgets('a saved study\'s code cannot be changed', (tester) async {
      await open(tester, existing: catalog.first);
      final code = tester.widget<TextField>(find.byKey(const Key('imaging-edit-code')));
      expect(code.readOnly, isTrue);
    });

    testWidgets('holds at 200% text', (tester) async {
      await open(tester, existing: catalog.first, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });
}
