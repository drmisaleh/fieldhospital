// A blood grouping entered on the lab form is recorded as a determination.
//
// The form used to write the group straight onto the patient record, which a
// laboratory technician is not allowed to update: the database dropped the
// write without an error, and the form said it had saved. It now records the
// grouping against the order's specimen through record_blood_group, where the
// two-sample rule counts it, and which keeps the reported group on the
// patient record (20261031100000).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/data/models/blood_compatibility.dart';
import 'package:fieldhospital/data/models/blood_unit.dart';
import 'package:fieldhospital/data/models/clinical_action_models.dart';
import 'package:fieldhospital/data/models/clinical_service.dart';
import 'package:fieldhospital/data/models/lab_models.dart';
import 'package:fieldhospital/data/models/patient.dart';
import 'package:fieldhospital/data/models/user_profile.dart';
import 'package:fieldhospital/data/repositories/auth_repository.dart';
import 'package:fieldhospital/data/repositories/patient_repository.dart';
import 'package:fieldhospital/data/services/auth_service.dart';
import 'package:fieldhospital/data/services/database_service.dart';
import 'package:fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:fieldhospital/ui/features/lab/views/lab_form_view.dart';
import 'package:fieldhospital/ui/features/patient/controllers/patient_controller.dart';

void main() {
  group('reading a grouping', () {
    test('the spellings the form produces', () {
      for (final (text, abo, rh) in [
        ('A+', AboGroup.a, RhD.positive),
        ('O-', AboGroup.o, RhD.negative),
        ('AB−', AboGroup.ab, RhD.negative),
        ('B, Rh +ve', AboGroup.b, RhD.positive),
        ('AB, Rh -ve', AboGroup.ab, RhD.negative),
        ('o neg', AboGroup.o, RhD.negative),
        ('A positive', AboGroup.a, RhD.positive),
      ]) {
        final parsed = ReportedBloodGroup.parse(text);
        expect(parsed?.abo, abo, reason: text);
        expect(parsed?.rh, rh, reason: text);
      }
    });

    test('half a grouping, or nonsense, is not one', () {
      for (final text in ['A', 'Rh +ve', 'N/A', '', 'banana', 'A +/-']) {
        expect(ReportedBloodGroup.parse(text), isNull, reason: text);
      }
    });

    test('the label is the presets\' spelling', () {
      expect(ReportedBloodGroup.label(AboGroup.ab, RhD.negative), 'AB-');
      expect(ReportedBloodGroup.label(AboGroup.o, RhD.positive), 'O+');
    });
  });

  group('the mock database keeps the group as the server does', () {
    late MockDatabaseService db;
    late String patientId;

    Future<Patient> current() async =>
        (await db.getPatientsOnce()).firstWhere((p) => p.id == patientId);

    setUp(() async {
      db = MockDatabaseService();
      patientId = await db.addPatient(Patient.create(
        name: 'Grouping Test',
        dateOfBirth: DateTime(1990, 1, 1),
        nationalId: 'G-1',
        gender: Gender.female,
        phoneNumbers: const ['N/A'],
      ));
    });

    test('set by the first grouping, disputed but never changed by a later one', () async {
      await db.recordBloodGroup(
          patientId: patientId, abo: AboGroup.a, rh: RhD.positive, specimenId: 's1');
      expect((await current()).bloodGroup, 'A+');
      await db.recordBloodGroup(
          patientId: patientId, abo: AboGroup.a, rh: RhD.positive, specimenId: 's2');
      expect((await current()).bloodGroupDisputed, isFalse);
      await db.recordBloodGroup(
          patientId: patientId, abo: AboGroup.o, rh: RhD.negative, specimenId: 's3');
      final after = await current();
      expect(after.bloodGroup, 'A+', reason: 'a grouping never changes the group on record');
      expect(after.bloodGroupDisputed, isTrue);
    });

    test('changed only with a reason, to a group a grouping found', () async {
      await db.recordBloodGroup(
          patientId: patientId, abo: AboGroup.a, rh: RhD.positive, specimenId: 's1');
      await db.recordBloodGroup(
          patientId: patientId, abo: AboGroup.o, rh: RhD.negative, specimenId: 's2');

      expect(
        () => db.changePatientBloodGroup(patientId: patientId, group: 'B+', reason: 'Card'),
        throwsA(isA<StateError>()),
        reason: 'no grouping found B+',
      );
      await db.changePatientBloodGroup(
          patientId: patientId, group: 'O-', reason: 's1 was the next patient\'s tube');

      final after = await current();
      expect(after.bloodGroup, 'O-');
      expect(after.bloodGroupDisputed, isFalse);
      final record = await db.getPatientBloodGroupRecord(patientId);
      expect(record.changes.single.fromGroup, 'A+');
      expect(record.changes.single.voidedDeterminations, 1);
      expect(record.standing.map((d) => d.recordLabel), ['O-']);
      expect(
        (await db.getBloodGroupsStream().first).where((g) => g.patientId == patientId).map((g) => g.specimenId),
        ['s2'],
        reason: 'the voided grouping no longer counts towards the two-sample rule',
      );
    });
  });

  group('the lab form', () {
    late MockDatabaseService db;
    late Patient patient;
    late ClinicalService encounter;

    Future<String> seed(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final auth = MockAuthService();
      Get.put<AuthService>(auth);
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      late String id;
      await tester.runAsync(() async {
        await auth.login('admin@fieldhospital.local', 'pw');
        patient = (await db.getPatientsOnce()).first;
        final encounterId = await db.addEncounter(ClinicalService(
          id: '',
          patientId: patient.id,
          type: ServiceType.opd,
          timestamp: DateTime.now(),
        ));
        encounter = ClinicalService(
            id: encounterId, patientId: patient.id, type: ServiceType.opd, timestamp: DateTime.now());
        id = await db.addLabRequest(LabActionOrder(
          id: '',
          patientId: patient.id,
          encounterId: encounterId,
          planId: 'plan1',
          createdAt: DateTime.now().subtract(const Duration(hours: 1)),
          updatedAt: DateTime.now(),
          status: 'received',
          tests: const ['Blood Group'],
          receivedAt: DateTime.now().subtract(const Duration(minutes: 30)),
        ));
      });
      final authCtrl = Get.put(AuthController(AuthRepository(auth)));
      authCtrl.user.value =
          UserProfile(uid: 'admin1', name: 'Admin', email: 'a@x.org', role: 'admin');
      Get.put(PatientController(PatientRepository(db)));
      Get.put(DashboardController());
      return id;
    }

    Future<void> openForm(WidgetTester tester, String id) async {
      final request =
          (await db.getAllLabRequestsStream().first).firstWhere((r) => r.id == id);
      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        home: LabFormView(extra: {
          'patient': patient,
          'encounter': encounter,
          'existingRequest': request,
          'isRequestingMode': false,
        }),
      ));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
    }

    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('lab-form-submit')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('records the grouping against the order\'s specimen', (tester) async {
      final id = await seed(tester);
      await openForm(tester, id);
      await tester.tap(find.widgetWithText(ActionChip, 'O-'));
      await tester.pump();
      await save(tester);

      final groups = await tester.runAsync(() => db.getBloodGroupsStream().first);
      final recorded = groups!.where((g) => g.patientId == patient.id).toList();
      expect(recorded, hasLength(1));
      expect(recorded.single.abo, AboGroup.o);
      expect(recorded.single.rh, RhD.negative);
      expect(recorded.single.specimenId, 'Lab order $id');

      final updated = (await tester.runAsync(db.getPatientsOnce))!
          .firstWhere((p) => p.id == patient.id);
      expect(updated.bloodGroup, 'O-');
    });

    testWidgets('refuses half a grouping and saves nothing', (tester) async {
      AppToast.clearAll();
      addTearDown(AppToast.clearAll);
      final id = await seed(tester);
      await openForm(tester, id);
      await tester.tap(find.widgetWithText(ChoiceChip, 'A'));
      await tester.pump();
      await save(tester);

      expect(AppToast.toasts.map((t) => t.title), contains('Blood group incomplete'));
      final groups = await tester.runAsync(() => db.getBloodGroupsStream().first);
      expect(groups!.where((g) => g.patientId == patient.id), isEmpty);
      final results =
          await tester.runAsync(() => db.getLabResultsForActionStream(id).first);
      expect(results, isEmpty, reason: 'nothing is saved half-way');
    });

    testWidgets('starts empty, with the group on record shown beside it, not as the result', (tester) async {
      final id = await seed(tester);
      await tester.runAsync(() => db.recordBloodGroup(
          patientId: patient.id, abo: AboGroup.a, rh: RhD.positive, specimenId: 'earlier'));
      patient = (await tester.runAsync(db.getPatientsOnce))!.firstWhere((p) => p.id == patient.id);
      expect(patient.bloodGroup, 'A+');
      await openForm(tester, id);

      final field = tester.widget<TextField>(find.byWidgetPredicate(
          (w) => w is TextField && (w.decoration?.labelText ?? '').startsWith('Result / Summary')));
      expect(field.controller!.text, isEmpty,
          reason: 'saving it unread filed the record\'s group as this specimen\'s');
      expect(find.byKey(const Key('lab-blood-group-on-record')), findsOneWidget);
      expect(find.textContaining('A+'), findsWidgets);
    });
  });

  group('which tests are groupings', () {
    test('ABO is a word, not a run of letters', () {
      expect(LabTest.isBloodGroupTest('ABO & Rh grouping'), isTrue);
      expect(LabTest.isBloodGroupTest('Blood Group'), isTrue);
      expect(LabTest.isBloodGroupTest('Basic metabolic panel'), isFalse);
      expect(LabTest.isBloodGroupTest('Carbon monoxide'), isFalse);
      expect(LabTest.isBloodGroupTest('Laboratory note'), isFalse);
    });
  });
}
