// An encounter opened by mistake is closed with a reason, never deleted.
//
// The patient page offered "Delete" on every encounter to anyone who could
// create one; the row policy wanted delete_records, so for most users the
// delete matched no row and the app still said it was done. The mock
// mirrors mark_encounter_opened_in_error (20261211200000), and the page
// says who a record is before anyone acts on it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter_opened_in_error.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/patient_identity_banners.dart';

final _at = DateTime(2026, 10, 7, 9);

ClinicalService _enc(ServiceType type, {DateTime? discharged}) => ClinicalService(
      id: '',
      patientId: 'p1',
      type: type,
      timestamp: _at,
      admissionDateTime: type == ServiceType.admission ? _at : null,
      dischargeDateTime: discharged,
    );

Patient _patient({
  bool merged = false,
  bool unidentified = false,
  String? mother,
  String? label,
}) =>
    Patient(
      id: 'p1',
      name: unidentified ? 'Unknown casualty' : 'Amina Saleh',
      dateOfBirth: DateTime(1990),
      nationalId: 'NID-1',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: _at,
      updatedAt: _at,
      isMerged: merged,
      mergedIntoId: merged ? 'p2' : null,
      mergedAt: merged ? _at : null,
      isUnidentified: unidentified,
      unidentifiedLabel: label,
      motherPatientId: mother,
    );

void main() {
  group('closing an encounter opened in error', () {
    late MockDatabaseService db;

    Future<ClinicalService> reload(String id) async =>
        (await db.getEncountersStream('p1').first).firstWhere((e) => e.id == id);

    Future<ClinicalService> add(ClinicalService e) async =>
        reload(await db.addEncounter(e));

    setUp(() => db = MockDatabaseService());

    test('an empty admission is closed, kept, and no longer open', () async {
      final adm = await add(_enc(ServiceType.admission));
      expect(canMarkOpenedInError(adm), isTrue);

      await db.markEncounterOpenedInError(adm.id, '  Wrong patient ');
      final closed = await reload(adm.id);
      expect(closed.cancelledAt, isNotNull);
      expect(closed.cancelReason, 'Wrong patient');
      expect(closed.isOpen, isFalse);
      expect(canMarkOpenedInError(closed), isFalse);

      await db.restoreEncounterOpenedInError(adm.id);
      final back = await reload(adm.id);
      expect(back.cancelledAt, isNull);
      expect(back.cancelReason, isNull);
      expect(back.isOpen, isTrue);
    });

    test('an encounter with care recorded on it is refused', () async {
      final er = await add(_enc(ServiceType.er));
      await db.addDiagnosis(DiagnosisModel(
        id: '',
        patientId: 'p1',
        encounterId: er.id,
        scope: DiagnosisScope.encounter,
        diagnosisName: 'Laceration',
        stage: DiagnosisStage.working,
        status: DiagnosisClinicalStatus.active,
        diagnosedById: 'u1',
        diagnosedByName: 'Dr Omar',
        createdAt: _at,
        updatedAt: _at,
      ));
      expect(
        () => db.markEncounterOpenedInError(er.id, 'Wrong patient'),
        throwsA(isA<StateError>()),
      );
      expect((await reload(er.id)).cancelledAt, isNull);
    });

    test('a reason is required, and a closed one is not closed twice', () async {
      final er = await add(_enc(ServiceType.er));
      expect(() => db.markEncounterOpenedInError(er.id, '  '), throwsA(isA<StateError>()));
      await db.markEncounterOpenedInError(er.id, 'Duplicate encounter');
      expect(
        () => db.markEncounterOpenedInError(er.id, 'Duplicate encounter'),
        throwsA(isA<StateError>()),
      );
    });

    test('a discharged encounter is not offered, and is refused', () async {
      final er = await add(_enc(ServiceType.er, discharged: _at));
      expect(canMarkOpenedInError(er), isFalse);
      expect(
        () => db.markEncounterOpenedInError(er.id, 'Wrong patient'),
        throwsA(isA<StateError>()),
      );
    });

    test('an outpatient visit is cancelled the way the OPD sheet does it', () async {
      final opd = await add(_enc(ServiceType.opd));
      await db.markEncounterOpenedInError(opd.id, 'Opened by mistake');
      expect((await reload(opd.id)).opdState, OpdVisitState.cancelled);
      await db.restoreEncounterOpenedInError(opd.id);
      expect((await reload(opd.id)).opdState, OpdVisitState.waiting);
    });
  });

  group('who the record is', () {
    Future<void> pump(WidgetTester tester, Patient p, {double scale = 1}) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 800),
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(
            body: SingleChildScrollView(child: PatientIdentityBanners(patient: p)),
          ),
        ),
      ));
    }

    tearDown(Get.reset);

    testWidgets('an ordinary record shows nothing', (tester) async {
      await pump(tester, _patient());
      expect(find.byType(AppCard), findsNothing);
    });

    testWidgets('a merged record says so and points to the survivor', (tester) async {
      await pump(tester, _patient(merged: true));
      expect(find.byKey(const Key('patient-merged-banner')), findsOneWidget);
      expect(find.byKey(const Key('patient-merged-open-survivor')), findsOneWidget);
      expect(find.textContaining('Record new care on the surviving record'), findsOneWidget);
    });

    testWidgets('an unidentified patient is flagged with their tag', (tester) async {
      await pump(tester, _patient(unidentified: true, label: 'Male, 30s, red jacket'));
      expect(find.byKey(const Key('patient-unidentified-banner')), findsOneWidget);
      expect(find.textContaining('red jacket'), findsOneWidget);
      // Reconciling needs merge_patient; with no signed-in user it is not offered.
      expect(find.byKey(const Key('patient-unidentified-reconcile')), findsNothing);
    });

    testWidgets('a newborn links to the mother', (tester) async {
      await pump(tester, _patient(mother: 'p9'));
      expect(find.byKey(const Key('patient-open-mother')), findsOneWidget);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('the banners fit a phone at ${(scale * 100).round()}% text', (tester) async {
        await pump(tester, _patient(merged: true, mother: 'p9'), scale: scale);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
