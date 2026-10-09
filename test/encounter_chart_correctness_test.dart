// What the encounter chart shows has to be true: vitals that are there are
// shown and flagged, "loading" is not "none", a held dose is not "given",
// a lab value is not green because it exists, and a chart never shows
// another encounter's diagnoses.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_value_interpretation.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/service_provider.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/diagnosis_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_timeline_events.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_vitals_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/timeline/encounter_order_timeline_cards.dart';

final _at = DateTime(2026, 10, 7, 8);

VitalEntry _vital({String bp = '120/72', int hr = 80, int spo2 = 98}) => VitalEntry(
      id: 'v',
      patientId: 'p1',
      encounterId: 'e1',
      timestamp: _at,
      bloodPressure: bp,
      heartRate: hr,
      spo2: spo2,
    );

MedicationAdministrationRecord _dose(AdministrationStatus status, {String? route}) =>
    MedicationAdministrationRecord(
      id: 'm',
      medicationOrderId: 'o',
      patientId: 'p1',
      encounterId: 'e1',
      medicationName: 'Ceftriaxone',
      doseGiven: '1',
      administeredDoseUnit: 'g',
      routeUsed: route,
      status: status,
      createdAt: _at,
    );

void main() {
  group('vitals', () {
    test('a fast pulse is flagged high; normal values are not flagged', () {
      final flags = vitalFlags(_vital(hr: 101));
      expect(flags['hr'], ClinicalValueStatus.high);
      expect(flags['bp']?.isAbnormal ?? false, isFalse);
      expect(flags['spo2']?.isAbnormal ?? false, isFalse);
    });

    test('a critical value wins over a merely abnormal one in the same tile', () {
      final flags = vitalFlags(_vital(bp: '60/50'));
      expect(flags['bp']!.isCritical, isTrue);
    });

    test('the age of a reading', () {
      final now = DateTime(2026, 10, 7, 12);
      expect(vitalsAge(DateTime(2026, 10, 7, 11, 50), now: now), '10 min ago');
      expect(vitalsAge(DateTime(2026, 10, 7, 4), now: now), '8 h ago');
      expect(vitalsAge(DateTime(2026, 10, 1), now: now), '6 d ago');
    });

    test('a chart knows when its vitals have arrived, as distinct from none', () async {
      final session = PatientSessionController.detached(
        repo: PatientRepository(MockDatabaseService()),
      );
      expect(session.vitalsLoadedFor('e1'), isFalse);
      session.bindEncounterVitals('e1');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(session.selectedEncounterVitals, isEmpty);
      expect(session.vitalsLoadedFor('e1'), isTrue);
      expect(session.vitalsLoadedFor('e2'), isFalse);
    });
  });

  group('doses', () {
    test('each dose is titled by what happened to it', () {
      expect(marEventTitle(_dose(AdministrationStatus.given)), 'Ceftriaxone given');
      expect(marEventTitle(_dose(AdministrationStatus.held)), 'Ceftriaxone held');
      expect(marEventTitle(_dose(AdministrationStatus.refused)), 'Ceftriaxone refused');
      expect(marEventTitle(_dose(AdministrationStatus.missed)), 'Ceftriaxone missed');
    });

    test('a missing route is said to be missing, never filled in', () {
      expect(marEventSubtitle(_dose(AdministrationStatus.given)), contains('Route: not recorded'));
      expect(marEventSubtitle(_dose(AdministrationStatus.given, route: 'IM')), contains('Route: IM'));
    });
  });

  group('diagnoses', () {
    tearDown(Get.reset);

    DiagnosisModel dx(String name) => DiagnosisModel(
          id: name,
          patientId: 'p1',
          encounterId: 'e1',
          scope: DiagnosisScope.encounter,
          diagnosisName: name,
          stage: DiagnosisStage.working,
          status: DiagnosisClinicalStatus.active,
          diagnosedById: 'u1',
          diagnosedByName: 'Dr Omar',
          createdAt: _at,
          updatedAt: _at,
        );

    test("a chart is given its own encounter's diagnoses, or none until they load", () {
      final ctrl = DiagnosisController();
      ctrl.encounterDiagnoses.assignAll([dx('Cellulitis')]);
      expect(ctrl.diagnosesOf('e1'), isNull, reason: 'not loaded yet');
      ctrl.loadedEncounterId.value = 'e1';
      expect(ctrl.diagnosesOf('e1')!.single.diagnosisName, 'Cellulitis');
      expect(ctrl.diagnosesOf('e2'), isNull, reason: "another chart's list");
    });

    // One controller serves every chart: the last chart's lists used to
    // stay until the next one's arrived, and the ER card read them as the
    // new patient's.
    test("opening another chart drops the last one's diagnoses and problems", () async {
      final db = MockDatabaseService();
      Get.put<ServiceProvider>(_FakeServiceProvider(db));
      await db.addDiagnosis(dx('Cellulitis'));
      await db.addDiagnosis(dx('Diabetes').copyWith(id: 'dm', scope: DiagnosisScope.chronicProblem));
      final ctrl = DiagnosisController();
      ctrl.initEncounter('e1', 'p1');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(ctrl.diagnosesOf('e1'), isNotEmpty);
      expect(ctrl.chronicProblemsOf('p1'), isNotNull);

      ctrl.initEncounter('e2', 'p2');
      expect(ctrl.encounterDiagnoses, isEmpty);
      expect(ctrl.patientChronicProblems, isEmpty);
      expect(ctrl.activeDiagnoses, isEmpty);
      expect(ctrl.diagnosesOf('e1'), isNull);
      expect(ctrl.chronicProblemsOf('p1'), isNull);
      ctrl.onClose();
    });
  });

  group('lab values on the timeline', () {
    LabResult result(String name, LabResultFlag flag) => LabResult(
          id: name,
          actionId: 'lab1',
          patientId: 'p1',
          encounterId: 'e1',
          componentCode: name.toUpperCase(),
          componentName: name,
          textValue: '',
          flag: flag,
          status: LabResult.finalStatus,
          reportedAt: _at,
          createdAt: _at,
        );

    testWidgets('a value is matched to its flagged result by name or code', (tester) async {
      LabResult? byName;
      LabResult? byCode;
      LabResult? otherOrder;
      await tester.pumpWidget(EncounterLabResults(
        results: [result('Potassium', LabResultFlag.criticalHigh)],
        child: Builder(builder: (context) {
          byName = EncounterLabResults.find(context, 'lab1', 'potassium');
          byCode = EncounterLabResults.find(context, 'lab1', 'POTASSIUM');
          otherOrder = EncounterLabResults.find(context, 'lab2', 'Potassium');
          return const SizedBox();
        }),
      ));
      expect(byName?.isCritical, isTrue);
      expect(byCode, isNotNull);
      expect(otherOrder, isNull);
    });
  });
}

class _FakeServiceProvider extends GetxController implements ServiceProvider {
  final DatabaseService _db;
  _FakeServiceProvider(this._db);

  @override
  DatabaseService get db => _db;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
