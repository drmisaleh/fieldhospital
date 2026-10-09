import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/imaging_models.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';

/// The plan's imaging section orders a study from the imaging catalog
/// (20261224300000): what the study allows - a side, the bedside, contrast,
/// a receiving hospital - is asked, and nothing it does not. The modality
/// and body site were two hard-coded lists.
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  Future<void> pumpForm(WidgetTester tester) async {
    Get.put<DatabaseService>(MockDatabaseService());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
    await tester.pump(const Duration(milliseconds: 500));
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(
        body: ClinicalPlanForm(
          patientId: 'p1',
          encounterId: 'e1',
          initialCategory: ActionCategory.radiology,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  Finder study() => find.byKey(const Key('imaging-study'));

  Future<void> pick(WidgetTester tester, String typed, String code) async {
    await tester.tap(study());
    await tester.enterText(study(), typed);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('imaging-study-option-$code')));
    await tester.pumpAndSettle();
  }

  Future<void> add(WidgetTester tester) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final button = find.text('Add Imaging / Radiology Action');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('the catalog is offered as the field is used, eFAST not among it', (tester) async {
    await pumpForm(tester);
    await tester.tap(study());
    await tester.enterText(study(), 'ultra');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('imaging-study-option-us_abdomen')), findsOneWidget);
    expect(find.byKey(const Key('imaging-study-option-xr_chest')), findsNothing);
    // eFAST is recorded by the examining doctor, not requested.
    expect(find.byKey(const Key('imaging-study-option-us_efast')), findsNothing);
    await unmount(tester);
  });

  testWidgets('a portable chest X-ray is staged as the study, bedside, at the priority chosen',
      (tester) async {
    await pumpForm(tester);
    await tester.tap(find.byKey(const Key('imaging-priority-stat')));
    await pick(tester, 'chest', 'xr_chest');
    expect(find.byKey(const Key('imaging-side-Left')), findsNothing, reason: 'a chest has no side');
    expect(find.byKey(const Key('imaging-contrast')), findsNothing, reason: 'no contrast for a plain film');
    // Available at the bedside, so asked - and unticked: the department's
    // unless the orderer says otherwise.
    expect(tester.widget<CheckboxListTile>(find.byKey(const Key('imaging-portable'))).value, isFalse);
    await tester.tap(find.byKey(const Key('imaging-portable')));
    await tester.pump();
    await add(tester);
    expect(find.textContaining('Chest X-ray (bedside)'), findsWidgets);
    await unmount(tester);
  });

  testWidgets('a study done on one side is not added until the side is chosen', (tester) async {
    await pumpForm(tester);
    await tester.tap(find.byKey(const Key('imaging-priority-routine')));
    await pick(tester, 'knee', 'xr_knee');
    await add(tester);
    expect(find.textContaining('Knee X-ray, left'), findsNothing);
    await tester.tap(find.byKey(const Key('imaging-side-Left')));
    await tester.pump();
    await add(tester);
    expect(find.textContaining('Knee X-ray, left'), findsWidgets);
    await unmount(tester);
  });

  testWidgets('a study typed over after it was picked is not the one added', (tester) async {
    await pumpForm(tester);
    await tester.tap(find.byKey(const Key('imaging-priority-routine')));
    await pick(tester, 'chest', 'xr_chest');
    await tester.enterText(study(), 'Chest X-ray lateral decubitus');
    await tester.pump();
    expect(find.byKey(const Key('imaging-portable')), findsNothing, reason: 'its choices go with it');
    await add(tester);
    expect(find.textContaining('Chest X-ray ('), findsNothing);
    expect(find.text('Choose the study from the imaging catalog.'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a referred study says so, and takes the receiving hospital', (tester) async {
    await pumpForm(tester);
    await tester.tap(find.byKey(const Key('imaging-priority-routine')));
    await pick(tester, 'CT head', 'ct_head');
    expect(find.byKey(const Key('imaging-study-route')), findsOneWidget);
    expect(find.byKey(const Key('imaging-portable')), findsNothing);
    expect(find.byKey(const Key('imaging-referral-facility')), findsOneWidget);
    await unmount(tester);
  });

  test('an order of a study keeps what the catalog said of it', () {
    final study = BuiltInImagingCatalog.standard.firstWhere((s) => s.code == 'ct_chest');
    final order = RadiologyActionOrder.fromStudy(
      study,
      patientId: 'p1',
      encounterId: 'e1',
      createdAt: DateTime(2026, 10, 9),
      contrast: true,
      portable: true,
      referralFacility: 'City Hospital',
    );
    expect(order.title, 'CT chest (with contrast)', reason: 'a referral is never portable');
    expect(order.isReferral, isTrue);
    expect(order.isRadiographerWork, isFalse);
    final back = RadiologyActionOrder.fromMap(order.toMap());
    expect(back.studyCode, 'ct_chest');
    expect(back.referralFacility, 'City Hospital');
    expect(back.title, order.title);
  });

  test('an order from before the catalog is read by its modality', () {
    final legacy = RadiologyActionOrder.fromMap({
      'patientId': 'p1',
      'encounterId': 'e1',
      'planId': '',
      'createdAt': '2026-10-01T10:00:00Z',
      'updatedAt': '2026-10-01T10:00:00Z',
      'modality': 'Ultrasound / FAST',
      'bodySite': 'Abdomen',
    });
    expect(legacy.studyCode, isNull);
    expect(legacy.isDoctorPerformed, isTrue, reason: 'ultrasound is a doctor\'s here');
    expect(legacy.title, 'Ultrasound / FAST Abdomen');
    // The ER presets wrote the study into the site, the modality generic.
    final preset = RadiologyActionOrder.fromMap({
      ...legacy.toMap()..remove('performedBy')..remove('portable'),
      'modality': 'Emergency Imaging',
      'bodySite': 'eFAST Ultrasound Bedside',
    });
    expect(preset.isDoctorPerformed, isTrue);
    expect(preset.portable, isTrue, reason: 'it said bedside');
    final cxr = RadiologyActionOrder.fromMap({
      ...legacy.toMap()..remove('performedBy')..remove('portable'),
      'modality': 'Emergency Imaging',
      'bodySite': 'Portable Chest X-Ray STAT',
    });
    expect(cxr.isRadiographerWork, isTrue);
    expect(cxr.portable, isTrue);
    expect(
      ImagingStudy.matchLegacy('X-Ray', 'Chest (PA view)', BuiltInImagingCatalog.standard)?.code,
      'xr_chest',
    );
    expect(
      ImagingStudy.matchLegacy('CT', 'Abdomen & Pelvis', BuiltInImagingCatalog.standard)?.code,
      'ct_abdomen_pelvis',
    );
    expect(ImagingStudy.matchLegacy('Fluoroscopy', 'Distal loop', BuiltInImagingCatalog.standard), isNull);
  });
}
