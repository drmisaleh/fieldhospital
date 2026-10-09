import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/identify_patient_dialogs.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/patient_identity_banners.dart';

// An unknown patient is identified on their own record after a second
// person's check (20261226200000; the database side is tested in
// supabase/tests/11_identify_in_place.test.sql).

final _nurse = UserProfile(uid: 'u-nurse', name: 'Nurse Rana', email: 'n@x.org', role: 'nurse');
final _admin = UserProfile(uid: 'u-admin', name: 'Dr. Haddad', email: 'a@x.org', role: 'admin');

class _FakeAuthService implements AuthService {
  UserProfile? user = _nurse;

  @override
  UserProfile? get currentUser => user;

  @override
  Stream<UserProfile?> get onAuthStateChanged => const Stream.empty();

  @override
  Stream<List<UserProfile>> watchAllUsers() => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuth extends GetxController implements AuthController {
  _FakeAuth(this.service);
  final _FakeAuthService service;

  @override
  late final Rxn<UserProfile> user = Rxn<UserProfile>(service.user);

  @override
  bool can(dynamic permission) =>
      permission != 'merge_patient' || service.user?.role == 'admin';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late MockDatabaseService db;
  late _FakeAuthService auth;

  setUp(() {
    db = MockDatabaseService();
    auth = _FakeAuthService();
    Get.put<AuthService>(auth);
  });
  tearDown(Get.reset);

  Future<String> propose(String patientId, {String? nationalId}) => db.proposePatientIdentity(
        patientId: patientId,
        name: 'Ahmed Hassan',
        dateOfBirth: DateTime(1988, 3, 4),
        dobIsEstimated: false,
        gender: Gender.male,
        nationalId: nationalId,
        source: IdentitySource.relative,
        evidence: 'Brother at the bedside',
      );

  group('the rules the database keeps', () {
    test('the same record takes the name after a second person confirms', () async {
      final unk = await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 40);
      final id = await propose(unk.id, nationalId: 'NID-777');
      expect((await db.getPatientsOnce()).firstWhere((p) => p.id == unk.id).identityStatus,
          PatientIdentityStatus.verificationPending);

      expect(() => db.confirmPatientIdentity(id), throwsA(isA<StateError>()),
          reason: 'the one who entered it cannot confirm it');

      auth.user = _admin;
      await db.confirmPatientIdentity(id, note: 'Checked the ID card');
      final after = (await db.getPatientsOnce()).firstWhere((p) => p.id == unk.id);
      expect(after.name, 'Ahmed Hassan');
      expect(after.isUnidentified, isFalse);
      expect(after.identityStatus, PatientIdentityStatus.confirmed);
      expect(after.nationalId, 'NID-777');
      expect(after.createdViaRapidIntake, isFalse, reason: 'the directory shows them now');
      expect(await db.getPendingIdentityProposal(unk.id), isNull);
    });

    test('a national ID another record holds is a merge, not an identification', () async {
      final known = (await db.getPatientsOnce()).firstWhere((p) => !p.isUnidentified && p.nationalId.isNotEmpty);
      final unk = await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 40);
      expect(() => propose(unk.id, nationalId: ' ${known.nationalId.toLowerCase()} '), throwsA(isA<StateError>()));
    });

    test('a rejected identity can leave the patient disputed', () async {
      final unk = await db.registerUnidentifiedPatient(gender: Gender.female, ageYears: 25);
      final id = await propose(unk.id);
      auth.user = _admin;
      await db.rejectPatientIdentity(id, reason: 'Relatives disagree', disputed: true);
      final after = (await db.getPatientsOnce()).firstWhere((p) => p.id == unk.id);
      expect(after.isUnidentified, isTrue);
      expect(after.identityStatus, PatientIdentityStatus.disputed);
    });
  });

  test('possible existing records: same national ID, or the name and a close birth year', () {
    final now = DateTime(2026);
    Patient p(String id, String name, {String nid = '', int year = 1988, bool unknown = false}) => Patient(
          id: id,
          name: name,
          dateOfBirth: DateTime(year),
          nationalId: nid,
          gender: Gender.male,
          phoneNumbers: const [],
          createdAt: now,
          updatedAt: now,
          isUnidentified: unknown,
        );
    final unk = p('u', 'Unknown 0001', unknown: true);
    final everyone = [unk, p('a', 'Ahmed Hassan'), p('b', 'Ahmed Hassan', year: 1950), p('c', 'Sara Ali', nid: 'N-1')];
    expect(possibleExistingRecords(everyone, unk, name: 'ahmed', nationalId: '', dateOfBirth: DateTime(1989))
        .map((m) => m.id), ['a']);
    expect(possibleExistingRecords(everyone, unk, name: '', nationalId: 'n-1').map((m) => m.id), ['c']);
    expect(possibleExistingRecords(everyone, unk, name: 'ah', nationalId: ''), isEmpty, reason: 'too short to mean anything');
  });

  group('on screen', () {
    late PatientController patients;
    late Patient unk;

    Future<void> pump(WidgetTester tester, {double scale = 1}) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(size: const Size(360, 800), textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: Obx(() => PatientIdentityBanners(
                    patient: patients.patients.firstWhere((p) => p.id == unk.id),
                  )),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> setUpChart(WidgetTester tester) async {
      Get.put<DatabaseService>(db);
      patients = Get.put(PatientController(PatientRepository(db)));
      // After the controller: it binds to a real AuthController's roles.
      Get.put<AuthController>(_FakeAuth(auth));
      await tester.runAsync(() async {
        unk = (await patients.registerUnidentifiedPatient(gender: Gender.male, ageYears: 40))!;
      });
    }

    testWidgets('a nurse enters the identity; the admin checks and confirms it', (tester) async {
      await setUpChart(tester);
      await pump(tester);
      expect(find.byKey(const Key('patient-unidentified-banner')), findsOneWidget);
      expect(find.byKey(const Key('patient-unidentified-reconcile')), findsNothing, reason: "merging is the admin's");

      await tester.tap(find.byKey(const Key('patient-identify')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('identify-name')), 'Ahmed Hassan');
      await tester.tap(find.byKey(const Key('identify-dob-age')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('identify-age')), '38');
      await tester.ensureVisible(find.byKey(const Key('identify-source-relative')));
      await tester.tap(find.byKey(const Key('identify-source-relative')));
      await tester.enterText(find.byKey(const Key('identify-evidence')), 'Brother at the bedside');
      await tester.tap(find.byKey(const Key('identify-patient-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('identify-patient-dialog')), findsNothing);

      // Pending: the nurse may withdraw, not confirm.
      expect(find.byKey(const Key('patient-identity-pending-banner')), findsOneWidget);
      expect(find.text('View or withdraw'), findsOneWidget);

      auth.user = _admin;
      await pump(tester);
      await tester.tap(find.byKey(const Key('patient-identity-review')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('review-identity-confirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('review-identity-error')), findsOneWidget, reason: 'the check box comes first');

      await tester.tap(find.byKey(const Key('review-identity-checked')));
      await tester.tap(find.byKey(const Key('review-identity-confirm')));
      await tester.pumpAndSettle();
      final after = patients.patients.firstWhere((p) => p.id == unk.id);
      expect(after.name, 'Ahmed Hassan');
      expect(after.isUnidentified, isFalse);
      expect(find.byKey(const Key('patient-unidentified-banner')), findsNothing);
      expect(find.byKey(const Key('patient-identity-pending-banner')), findsNothing);
    });

    testWidgets('both dialogs fit a phone at 200% text', (tester) async {
      await setUpChart(tester);
      await pump(tester, scale: 2);
      await tester.tap(find.byKey(const Key('patient-identify')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.runAsync(() => patients.proposePatientIdentity(
            patientId: unk.id,
            name: 'Ahmed Hassan',
            dateOfBirth: DateTime(1988, 3, 4),
            dobIsEstimated: false,
            gender: Gender.male,
            source: IdentitySource.document,
            evidence: 'ID card in his jacket',
          ));
      auth.user = _admin;
      await pump(tester, scale: 2);
      await tester.tap(find.byKey(const Key('patient-identity-review')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('review-identity-dialog')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
