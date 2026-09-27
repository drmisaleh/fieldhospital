// The allergy record as a clinician uses it (docs/allergy-design.md, phase
// 3): record from the catalog or in the patient's words, see the risk at a
// glance, and take nothing off the record without a reason.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_link_resolver.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/allergies/patient_allergy_panel.dart';
import 'package:icrc_fieldhospital/ui/widgets/allergy_banner_chip.dart';

class _FakeAuthController extends GetxController implements AuthController {
  _FakeAuthController(this.granted);

  final Set<String> granted;

  @override
  final Rxn<UserProfile> user = Rxn<UserProfile>(
    UserProfile(uid: 'u-1', name: 'Nurse N', email: 'n@x', role: 'nurse', roleDisplayName: 'Nurse'),
  );

  @override
  bool can(dynamic permission) => granted.contains(permission);

  @override
  bool canAny(List<String> permissionCodes) => permissionCodes.any(granted.contains);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Patient _patient({
  String id = 'p1',
  PatientAllergyStatus status = PatientAllergyStatus.unknown,
  bool highRisk = false,
  String? allergies,
}) =>
    Patient(
      id: id,
      name: 'Amira Test',
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: 'N1',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
      allergies: allergies,
      allergyStatus: status,
      allergyHighRisk: highRisk,
    );

void main() {
  late MockDatabaseService db;
  late String patientId;

  setUp(() async {
    Get.reset();
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    patientId = await db.addPatient(_patient(id: ''));
  });

  tearDown(Get.reset);

  Future<void> openPanel(WidgetTester tester, {Set<String>? granted}) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (granted != null) Get.put<AuthController>(_FakeAuthController(granted));
    final patient = (await db.getPatientsOnce()).firstWhere((p) => p.id == patientId);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(onPressed: () => showAllergyRecord(context, patient), child: const Text('open')),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> recordFromCatalog(WidgetTester tester, String query, String code, {List<String> reactions = const []}) async {
    await tester.tap(find.byKey(const Key('allergy-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('allergy-entry-substance')), query);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('allergy-option-$code')));
    await tester.pumpAndSettle();
    for (final r in reactions) {
      await tester.tap(find.byKey(Key('allergy-reaction-$r')));
      await tester.pump();
    }
    await tester.tap(find.byKey(const Key('allergy-entry-save')));
    await tester.pumpAndSettle();
  }

  testWidgets('an allergy picked from the catalog is coded, and a severe reaction makes it high risk',
      (tester) async {
    await openPanel(tester);
    expect(find.text('Not recorded'), findsOneWidget);

    await recordFromCatalog(tester, 'amox', 'amoxicillin', reactions: ['anaphylaxis']);

    final rows = await db.getPatientAllergiesOnce(patientId);
    expect(rows.single.allergenCode, 'amoxicillin');
    expect(rows.single.criticality, AllergyCriticality.high,
        reason: 'a severe reaction suggests high criticality unless the clinician says otherwise');
    expect(find.text('Amoxicillin'), findsOneWidget);
    expect(find.text('HIGH RISK'), findsWidgets);
    expect(find.text('Unverified'), findsOneWidget);
  });

  testWidgets('what the catalog does not have is recorded in the words given', (tester) async {
    await openPanel(tester);
    await tester.tap(find.byKey(const Key('allergy-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('allergy-entry-substance')), 'Blue herbal tea');
    await tester.pumpAndSettle();
    // Move on to another field; the suggestions close.
    await tester.tap(find.byKey(const Key('allergy-entry-note')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('allergy-entry-save')));
    await tester.pumpAndSettle();

    final row = (await db.getPatientAllergiesOnce(patientId)).single;
    expect(row.allergenCode, isNull);
    expect(row.substance, 'Blue herbal tea');
    expect(find.text('Not coded'), findsOneWidget);
  });

  testWidgets('confirming and striking out are for verify_allergy only', (tester) async {
    // The mock waits like a network call; outside the test's fake clock.
    await tester.runAsync(() => db.addPatientAllergy(PatientAllergy(
          patientId: patientId,
          allergenCode: 'latex',
          substance: '',
          recordedAt: DateTime.now(),
        )));
    await openPanel(tester, granted: {AppPermissions.recordAllergy});
    final id = (await db.getPatientAllergiesOnce(patientId)).single.id;
    await tester.tap(find.byKey(Key('allergy-actions-$id')));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Confirm'), findsNothing);
    expect(find.text('Entered in error…'), findsNothing);
  });

  testWidgets('striking an allergy out needs a reason, and it stays on the record', (tester) async {
    // The mock waits like a network call; outside the test's fake clock.
    await tester.runAsync(() => db.addPatientAllergy(PatientAllergy(
          patientId: patientId,
          allergenCode: 'latex',
          substance: '',
          recordedAt: DateTime.now(),
        )));
    await openPanel(tester, granted: {AppPermissions.recordAllergy, AppPermissions.verifyAllergy});
    final id = (await db.getPatientAllergiesOnce(patientId)).single.id;

    await tester.tap(find.byKey(Key('allergy-actions-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entered in error…'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('allergy-reason-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('allergy-reason')), findsOneWidget, reason: 'no reason, no strike-out');

    await tester.enterText(find.byKey(const Key('allergy-reason')), 'Recorded on the wrong patient');
    await tester.tap(find.byKey(const Key('allergy-reason-ok')));
    await tester.pumpAndSettle();

    final row = (await db.getPatientAllergiesOnce(patientId)).single;
    expect(row.verificationStatus, AllergyVerificationStatus.enteredInError);
    expect(row.statusReason, 'Recorded on the wrong patient');
    expect(find.byKey(const Key('allergy-show-removed')), findsOneWidget);
  });

  testWidgets('NKDA beside a drug allergy is refused', (tester) async {
    await openPanel(tester);
    await recordFromCatalog(tester, 'penic', 'penicillins');
    // The panel shows the status the patient had when it opened; the
    // database refuses NKDA regardless.
    Object? refused;
    await tester.runAsync(() async {
      try {
        await db.setPatientAllergyStatus(patientId, PatientAllergyStatus.nkda);
      } catch (e) {
        refused = e;
      }
    });
    expect(refused, isA<StateError>());
  });

  group('AllergyBannerChip', () {
    Future<void> pump(WidgetTester tester, Patient p) =>
        tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: AllergyBannerChip(patient: p)))));

    testWidgets('nothing recorded says so', (tester) async {
      await pump(tester, _patient());
      expect(find.text('Allergies not recorded'), findsOneWidget);
    });

    testWidgets('NKDA is NKDA', (tester) async {
      await pump(tester, _patient(status: PatientAllergyStatus.nkda, allergies: 'NKDA'));
      expect(find.text('NKDA'), findsOneWidget);
    });

    testWidgets('allergies are named, with the rest counted and unverified flagged', (tester) async {
      await pump(
        tester,
        _patient(
          status: PatientAllergyStatus.hasAllergies,
          highRisk: true,
          allergies: 'Penicillins (anaphylaxis) [unverified]; Latex (natural rubber); Peanut (urticaria)',
        ),
      );
      expect(find.text('Allergy: Penicillins, Latex +1'), findsOneWidget);
      expect(find.byKey(const Key('allergy-banner-unverified')), findsOneWidget);
    });
  });

  group('@ALLERGIES@', () {
    PatientAllergyProfile profile(PatientAllergyStatus status, List<PatientAllergy> rows) =>
        PatientAllergyProfile(status: status, entries: rows, reviewedAt: DateTime(2026, 9, 12));

    test('the structured record, with how sure we are', () {
      final text = SmartLinkResolver.resolve(
        '@ALLERGIES@',
        SmartLinkContext(
          patient: _patient(),
          allergyProfile: profile(PatientAllergyStatus.hasAllergies, [
            PatientAllergy(
              patientId: 'p1',
              allergenCode: 'penicillins',
              substance: 'Penicillins',
              reactions: const [AllergyReaction.anaphylaxis],
              criticality: AllergyCriticality.high,
              verificationStatus: AllergyVerificationStatus.confirmed,
              recordedAt: DateTime(2026),
            ),
          ]),
        ),
      );
      expect(text, 'Penicillins - anaphylaxis (high risk, confirmed)');
    });

    test('NKDA with when it was checked', () {
      final text = SmartLinkResolver.resolve(
        '@ALLERGIES@',
        SmartLinkContext(patient: _patient(), allergyProfile: profile(PatientAllergyStatus.nkda, const [])),
      );
      expect(text, 'NKDA (reviewed 12 Sep 2026)');
    });

    test('nothing recorded is never NKDA', () {
      final text = SmartLinkResolver.resolve(
        '@ALLERGIES@',
        SmartLinkContext(patient: _patient(), allergyProfile: profile(PatientAllergyStatus.unknown, const [])),
      );
      expect(text, 'Allergy status not recorded');
    });
  });
}
