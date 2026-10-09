import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/patient_identity_banners.dart';

// A merge can be undone by an administrator, from its ledger
// (20261228400000; the database side is supabase/tests/16).

class _FakeAuth extends GetxController implements AuthController {
  _FakeAuth(String role)
      : user = Rxn<UserProfile>(UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'a@x.org', role: role));

  @override
  final Rxn<UserProfile> user;

  @override
  bool can(dynamic permission) => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _now = DateTime(2026, 10, 9, 12);

Patient _known() => Patient(
      id: 'k',
      mrn: '10000011',
      name: 'Ahmed Hassan',
      dateOfBirth: DateTime(1988, 3, 4),
      nationalId: 'NID-1',
      gender: Gender.male,
      phoneNumbers: const [],
      createdAt: _now,
      updatedAt: _now,
    );

void main() {
  late MockDatabaseService db;
  late Patient unk;

  setUp(() async {
    db = MockDatabaseService();
    await db.addPatient(_known());
    unk = await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 40);
    await db.addEncounter(ClinicalService(id: 'v1', patientId: unk.id, type: ServiceType.er, timestamp: _now));
    await db.mergePatients(sourcePatientId: unk.id, targetPatientId: 'k', reason: 'Same man');
  });
  tearDown(Get.reset);

  test('undoing puts back what the merge moved and reopens the record', () async {
    final merge = (await db.getUndoableMerge(unk.id))!;
    expect(merge.targetPatientId, 'k');
    expect(() => db.unmergePatients(merge.id, reason: ' '), throwsA(isA<StateError>()));

    // Recorded on the survivor after the merge: stays there.
    await db.addEncounter(ClinicalService(id: 'v2', patientId: 'k', type: ServiceType.er, timestamp: _now));
    final r = await db.unmergePatients(merge.id, reason: 'Wrong man');
    expect(r['rows_moved_back'], 1);

    final reopened = (await db.getPatientsOnce()).firstWhere((p) => p.id == unk.id);
    expect(reopened.isMerged, isFalse);
    expect(reopened.mergedIntoId, isNull);
    expect((await db.getEncountersStream(unk.id).first).map((e) => e.id), ['v1']);
    expect((await db.getEncountersStream('k').first).map((e) => e.id), ['v2']);
    expect(await db.getUndoableMerge(unk.id), isNull, reason: 'once');
    expect(() => db.unmergePatients(merge.id, reason: 'Again'), throwsA(isA<StateError>()));
  });

  Future<PatientController> chart(WidgetTester tester, String role) async {
    Get.put<AuthService>(MockAuthService());
    Get.put<DatabaseService>(db);
    final ctrl = Get.put(PatientController(PatientRepository(db)));
    Get.put<AuthController>(_FakeAuth(role));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: MediaQuery(
        data: const MediaQueryData(size: Size(360, 800), textScaler: TextScaler.linear(2)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: Obx(() => PatientIdentityBanners(patient: ctrl.patients.firstWhere((p) => p.id == unk.id))),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return ctrl;
  }

  testWidgets('only an administrator is offered Undo merge', (tester) async {
    await chart(tester, 'doctor');
    expect(find.byKey(const Key('patient-merged-banner')), findsOneWidget);
    expect(find.byKey(const Key('patient-merged-undo')), findsNothing);
  });

  testWidgets('the administrator undoes it, with a reason and the warning ticked', (tester) async {
    final ctrl = await chart(tester, 'admin');
    await tester.tap(find.byKey(const Key('patient-merged-undo')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unmerge-patient-dialog')), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'fits a phone at 200%');

    await tester.ensureVisible(find.byKey(const Key('unmerge-confirm')));
    await tester.tap(find.byKey(const Key('unmerge-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unmerge-error')), findsOneWidget, reason: 'a reason first');

    await tester.enterText(find.byKey(const Key('unmerge-reason')), 'Brother was wrong');
    await tester.ensureVisible(find.byKey(const Key('unmerge-understood')));
    await tester.tap(find.byKey(const Key('unmerge-understood')));
    await tester.ensureVisible(find.byKey(const Key('unmerge-confirm')));
    await tester.tap(find.byKey(const Key('unmerge-confirm')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(ctrl.patients.firstWhere((p) => p.id == unk.id).isMerged, isFalse);
    expect(find.byKey(const Key('patient-merged-banner')), findsNothing);
  });
}
