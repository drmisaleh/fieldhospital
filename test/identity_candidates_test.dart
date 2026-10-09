import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/unidentified_registry.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/patient_identity_banners.dart';

// Two records that may be one person are flagged (identity_candidates,
// 20261228200000; the database side is supabase/tests/14).

class _FakeAuth extends GetxController implements AuthController {
  @override
  final Rxn<UserProfile> user =
      Rxn<UserProfile>(UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'a@x.org', role: 'admin'));

  @override
  bool can(dynamic permission) => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late MockDatabaseService db;

  setUp(() => db = MockDatabaseService());
  tearDown(Get.reset);

  Future<Patient> status(String id) async => (await db.getPatientsOnce()).firstWhere((p) => p.id == id);

  test('two unknown men of about the same age, registered together, are a possible match', () async {
    final a = await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 40);
    final b = await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 42);
    final w = await db.registerUnidentifiedPatient(gender: Gender.female, ageYears: 41);
    final old = await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 75);

    expect((await db.getIdentityCandidates(a.id)).single.otherThan(a.id), b.id);
    expect((await status(a.id)).identityStatus, PatientIdentityStatus.suspected);
    expect((await status(b.id)).identityStatus, PatientIdentityStatus.suspected);
    expect(await db.getIdentityCandidates(w.id), isEmpty, reason: 'not a woman with a man');
    expect(await db.getIdentityCandidates(old.id), isEmpty, reason: 'not thirty years apart');
    expect((await status(w.id)).identityStatus, PatientIdentityStatus.unidentified);
  });

  test('"not the same person" needs a note, and returns both to unidentified', () async {
    final a = await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 40);
    final b = await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 40);
    final pair = (await db.getIdentityCandidates(a.id)).single;
    expect(() => db.dismissIdentityCandidate(pair.id, note: ' '), throwsA(isA<StateError>()));
    await db.dismissIdentityCandidate(pair.id, note: 'Different tattoos');
    expect((await status(a.id)).identityStatus, PatientIdentityStatus.unidentified);
    expect((await status(b.id)).identityStatus, PatientIdentityStatus.unidentified);
    expect(await db.findIdentityCandidates(a.id), 0, reason: 'a dismissed pair is not raised again');
  });

  test('an identity entered that matches a known record raises it', () async {
    final known = (await db.getPatientsOnce()).firstWhere((p) => !p.isUnidentified && p.name.contains(' '));
    final unk = await db.registerUnidentifiedPatient(gender: known.gender, ageYears: 70);
    await db.proposePatientIdentity(
      patientId: unk.id,
      name: known.name,
      dateOfBirth: known.dateOfBirth,
      dobIsEstimated: false,
      gender: known.gender,
      source: IdentitySource.relative,
      evidence: 'Cousin',
    );
    final c = (await db.getIdentityCandidates(unk.id)).where((c) => !c.isDuplicate).single;
    expect(c.candidatePatientId, known.id);
  });

  test('a merge closes the pairs of the record that goes', () async {
    final a = await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 40);
    final b = await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 41);
    await db.mergePatients(sourcePatientId: b.id, targetPatientId: a.id, reason: 'Same casualty');
    expect(await db.getIdentityCandidates(a.id), isEmpty);
    expect((await status(a.id)).identityStatus, PatientIdentityStatus.unidentified);
  });

  test('the registry has a Possible match view', () async {
    await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 40);
    await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 40);
    final rows = UnidentifiedRegistry.rows(patients: await db.getPatientsOnce(), encounters: const [], now: DateTime.now());
    expect(UnidentifiedRegistry.counts(rows)[UnidentifiedView.possibleMatch], greaterThanOrEqualTo(2));
  });

  testWidgets('the chart says so, and the match is dismissed from the review', (tester) async {
    Get.put<AuthService>(MockAuthService());
    Get.put<DatabaseService>(db);
    final ctrl = Get.put(PatientController(PatientRepository(db)));
    Get.put<AuthController>(_FakeAuth());
    late Patient a;
    await tester.runAsync(() async {
      a = (await ctrl.registerUnidentifiedPatient(gender: Gender.male, ageYears: 40))!;
      await ctrl.registerUnidentifiedPatient(gender: Gender.male, ageYears: 40);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: MediaQuery(
        data: const MediaQueryData(size: Size(360, 800), textScaler: TextScaler.linear(2)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: Obx(() => PatientIdentityBanners(patient: ctrl.patients.firstWhere((p) => p.id == a.id))),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Possible match'), findsOneWidget);

    await tester.tap(find.byKey(const Key('patient-review-matches')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('identity-matches-dialog')), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'fits a phone at 200%');

    final dismiss = find.byWidgetPredicate((w) => w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('identity-match-dismiss-'));
    await tester.ensureVisible(dismiss);
    await tester.tap(dismiss);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('identity-match-note')), 'Two brothers');
    await tester.ensureVisible(dismiss);
    await tester.tap(dismiss);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('identity-matches-none')), findsOneWidget);
    expect(ctrl.patients.firstWhere((p) => p.id == a.id).identityStatus, PatientIdentityStatus.unidentified);
  });
}
