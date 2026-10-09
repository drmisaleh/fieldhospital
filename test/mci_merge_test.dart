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
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/merge_patient_dialog.dart';

// Merging is merge_patient's alone and needs a reason (merge_patients,
// 20261226300000; the database side is in supabase/tests/12_merge_patients).

class _FakeAuth extends GetxController implements AuthController {
  _FakeAuth({required this.mayMerge});
  final bool mayMerge;

  @override
  final Rxn<UserProfile> user =
      Rxn<UserProfile>(UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'a@x.org', role: 'admin'));

  @override
  bool can(dynamic permission) => permission != 'merge_patient' || mayMerge;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late MockDatabaseService mockDb;
  late PatientController patientCtrl;
  final now = DateTime.now();

  Patient unknown(String id, {String label = 'Red jacket'}) => Patient(
        id: id,
        name: 'Unknown 0009',
        dateOfBirth: DateTime(1998, 1, 1),
        nationalId: '',
        gender: Gender.female,
        phoneNumbers: const [],
        createdAt: now,
        updatedAt: now,
        isUnidentified: true,
        unidentifiedLabel: label,
      );

  Patient known(String id, String name, {String nid = '1122334455'}) => Patient(
        id: id,
        name: name,
        dateOfBirth: DateTime(1997, 4, 10),
        nationalId: nid,
        gender: Gender.female,
        phoneNumbers: const ['+970599887766'],
        createdAt: now.subtract(const Duration(days: 10)),
        updatedAt: now.subtract(const Duration(days: 10)),
      );

  setUp(() {
    Get.reset();
    Get.put<AuthService>(MockAuthService());
    mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb);
    final repo = PatientRepository(mockDb);
    Get.put<PatientRepository>(repo);
    patientCtrl = Get.put<PatientController>(PatientController(repo));
  });

  tearDown(Get.reset);

  test('a merge moves the visit and vitals and closes the record that goes', () async {
    final source = unknown('src_1');
    final target = known('tgt_1', 'Omar Khalil');
    await mockDb.addPatient(source);
    await mockDb.addPatient(target);
    await mockDb.addEncounter(ClinicalService(
      id: 'enc_1',
      patientId: source.id,
      type: ServiceType.er,
      timestamp: now,
      casualtyTag: 'MCI-RED-04',
      triageLevel: ErTriageLevel.immediate,
    ));
    await mockDb.addVitalEntry(VitalEntry(
      id: 'vit_1',
      patientId: source.id,
      encounterId: 'enc_1',
      timestamp: now,
      heartRate: 130,
      takenBy: 'Triage Nurse',
      createdBy: 'Triage Nurse',
    ));

    final result = await patientCtrl.mergePatients(
      sourcePatientId: source.id,
      targetPatientId: target.id,
      reason: 'Wristband matched by cousin; confirmed identity',
    );
    expect(result['encounters_moved'], 1);
    expect(result['vitals_moved'], 1);

    final moved = await mockDb.getEncountersStream(target.id).first;
    expect(moved.single.casualtyTag, 'MCI-RED-04', reason: 'the visit keeps its tag');

    final patients = await mockDb.getPatientsOnce();
    final closed = patients.firstWhere((p) => p.id == source.id);
    expect(closed.isMerged, isTrue);
    expect(closed.mergedIntoId, target.id);
    expect(closed.mergeNotes, 'Wristband matched by cousin; confirmed identity');
    expect(patients.firstWhere((p) => p.id == target.id).unidentifiedLabel, isNull,
        reason: "the survivor's description is not overwritten with the old one");
  });

  test('a merge needs a reason, and never buries a known record under an unknown one', () async {
    await mockDb.addPatient(unknown('u'));
    await mockDb.addPatient(known('k', 'Omar Khalil'));
    expect(() => patientCtrl.mergePatients(sourcePatientId: 'u', targetPatientId: 'k', reason: ' '),
        throwsA(isA<StateError>()));
    expect(() => patientCtrl.mergePatients(sourcePatientId: 'k', targetPatientId: 'u', reason: 'Same'),
        throwsA(isA<StateError>()));
  });

  test('candidates: open records but itself; a known record only into a known one', () {
    final u = unknown('u');
    final u2 = unknown('u2');
    final k = known('k', 'Fatima Naser');
    final gone = known('g', 'Fatima Naser', nid: '9').copyWith(isMerged: true);
    final everyone = [u, u2, k, gone];
    expect(mergeCandidates(everyone, u, 'unknown').map((p) => p.id), ['u2'],
        reason: 'two unknowns of one person can be merged');
    expect(mergeCandidates(everyone, u, 'fatima').map((p) => p.id), ['k'], reason: 'not the closed one');
    expect(mergeCandidates(everyone, k, 'unknown'), isEmpty);
    expect(mergeCandidates(everyone, u, 'f'), isEmpty, reason: 'one letter is not a search');
  });

  Future<void> pumpDialog(WidgetTester tester, Patient source, {required bool mayMerge, VoidCallback? onMerged}) async {
    Get.put<AuthController>(_FakeAuth(mayMerge: mayMerge));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: MediaQuery(
        data: const MediaQueryData(size: Size(360, 800), textScaler: TextScaler.linear(2)),
        child: Scaffold(body: MergePatientDialog(source: source, onMerged: onMerged)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the admin finds the surviving record, gives a reason and merges', (tester) async {
    final source = unknown('src_dialog');
    final target = known('tgt_dialog', 'Fatima Naser');
    await tester.runAsync(() async {
      await mockDb.addPatient(source);
      await mockDb.addPatient(target);
    });
    patientCtrl.patients.assignAll([source, target]);
    var merged = false;
    await pumpDialog(tester, source, mayMerge: true, onMerged: () => merged = true);
    expect(tester.takeException(), isNull, reason: 'fits a phone at 200%');

    await tester.enterText(
        find.descendant(of: find.byKey(const Key('merge-patient-search')), matching: find.byType(TextField)),
        'Fatima');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('merge-candidate-tgt_dialog')));
    await tester.tap(find.byKey(const Key('merge-candidate-tgt_dialog')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('merge-patient-confirm')));
    await tester.tap(find.byKey(const Key('merge-patient-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('merge-patient-error')), findsOneWidget, reason: 'a reason first');

    await tester.enterText(find.byKey(const Key('merge-patient-reason')), 'ID card matches');
    await tester.ensureVisible(find.byKey(const Key('merge-patient-same-person')));
    await tester.tap(find.byKey(const Key('merge-patient-same-person')));
    await tester.ensureVisible(find.byKey(const Key('merge-patient-confirm')));
    await tester.tap(find.byKey(const Key('merge-patient-confirm')));
    await tester.pumpAndSettle();
    expect(merged, isTrue);
    expect(patientCtrl.patients.firstWhere((p) => p.id == source.id).isMerged, isTrue);
  });

  testWidgets('without merge_patient the dialog says who may, and offers no merge', (tester) async {
    final source = unknown('src_nope');
    patientCtrl.patients.assignAll([source]);
    await pumpDialog(tester, source, mayMerge: false);
    expect(find.byKey(const Key('merge-patient-not-allowed')), findsOneWidget);
    expect(find.byKey(const Key('merge-patient-confirm')), findsNothing);
    expect(find.byKey(const Key('merge-identify-instead')), findsOneWidget,
        reason: 'an unknown patient with no record here is identified instead');
  });

  test('registering new patient captures created_by with auth user id', () async {
    final patient = await patientCtrl.registerPatient(
      name: 'Youssef Mansour',
      dateOfBirth: DateTime(1990, 5, 20),
      nationalId: '123456789',
      gender: Gender.male,
      phoneNumbers: ['+970599000111'],
      bloodGroup: 'B+',
    );

    expect(patient, isNotNull);
    final mockAuth = Get.find<AuthService>();
    expect(patient!.createdBy, mockAuth.currentUser?.uid);

    final fetched = (await mockDb.getPatientsOnce()).firstWhere((p) => p.id == patient.id);
    expect(fetched.createdBy, mockAuth.currentUser?.uid);
  });
}
