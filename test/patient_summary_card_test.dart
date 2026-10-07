// The patient page opens on what a clinician needs first: where the patient
// is now, their long-term problems and the medicines they are on. The page
// used to show demographics, a measurements table and every encounter in
// full, and none of these.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/consent.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/patient_summary_card.dart';

final _at = DateTime(2026, 10, 7, 9);

class _FakeDatabase extends Fake implements DatabaseService {
  _FakeDatabase({this.problems = const [], this.orders = const []});

  final List<DiagnosisModel> problems;
  final List<MedicationOrder> orders;

  @override
  Stream<List<DiagnosisModel>> getChronicProblemsForPatientStream(String patientId) =>
      Stream.value(problems);

  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForPatientStream(String patientId) =>
      Stream.value(orders);

  @override
  Stream<List<ConsentRecord>> getConsentsForEncountersStream(List<String> encounterIds) =>
      Stream.value(const []);
}

final _patient = Patient(
  id: 'p1',
  name: 'Amina Saleh',
  dateOfBirth: DateTime(1990),
  nationalId: 'NID-1',
  gender: Gender.female,
  phoneNumbers: const [],
  createdAt: _at,
  updatedAt: _at,
);

ClinicalService _enc(
  String id,
  ServiceType type, {
  bool booked = false,
  DateTime? discharged,
  DateTime? cancelled,
  DateTime? at,
}) =>
    ClinicalService(
      id: id,
      patientId: 'p1',
      type: type,
      timestamp: at ?? _at,
      isAdmissionScheduled: booked,
      bedNumber: type == ServiceType.admission ? '4' : null,
      dischargeDateTime: discharged,
      cancelledAt: cancelled,
      cancelReason: cancelled == null ? null : 'Wrong patient',
    );

DiagnosisModel _problem(String name, DiagnosisClinicalStatus status) => DiagnosisModel(
      id: name,
      patientId: 'p1',
      scope: DiagnosisScope.chronicProblem,
      diagnosisName: name,
      stage: DiagnosisStage.chronicCondition,
      status: status,
      diagnosedById: 'u1',
      diagnosedByName: 'Dr Omar',
      createdAt: _at,
      updatedAt: _at,
    );

MedicationOrder _order(String name, MedicationOrderStatus status) => MedicationOrder(
      id: name,
      patientId: 'p1',
      encounterId: 'adm',
      planId: '',
      medicationId: name,
      medicationName: name,
      dose: '500',
      unit: 'mg',
      route: 'PO',
      startAt: _at,
      createdAt: _at,
      updatedAt: _at,
      status: status,
    );

void main() {
  group('what the summary counts', () {
    test('where now: open encounters, not bookings, closed or cancelled ones', () {
      final encs = [
        _enc('adm', ServiceType.admission),
        _enc('opd-booked', ServiceType.opd, booked: true, at: _at.add(const Duration(days: 2))),
        _enc('er-done', ServiceType.er, discharged: _at),
        _enc('er-error', ServiceType.er, cancelled: _at),
      ];
      expect(PatientSummaryCard.current(encs).map((e) => e.id), ['adm']);
      expect(PatientSummaryCard.booked(encs).map((e) => e.id), ['opd-booked']);
    });

    test('problems that still stand, medicines the patient is on', () {
      expect(
        PatientSummaryCard.standingProblems([
          _problem('Diabetes', DiagnosisClinicalStatus.active),
          _problem('Asthma', DiagnosisClinicalStatus.improving),
          _problem('Old fracture', DiagnosisClinicalStatus.resolved),
        ]).map((d) => d.diagnosisName),
        ['Diabetes', 'Asthma'],
      );
      expect(
        PatientSummaryCard.liveMedicines([
          _order('Metformin', MedicationOrderStatus.active),
          _order('Amoxicillin', MedicationOrderStatus.onHold),
          _order('Ceftriaxone', MedicationOrderStatus.discontinued),
        ]).map((o) => o.medicationName),
        ['Amoxicillin', 'Metformin'],
      );
    });
  });

  group('the card', () {
    tearDown(Get.reset);

    Future<void> pump(
      WidgetTester tester,
      List<ClinicalService> encounters, {
      double scale = 1,
      _FakeDatabase? db,
    }) async {
      Get.put<DatabaseService>(db ?? _FakeDatabase());
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 900),
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: PatientSummaryCard(patient: _patient, encounters: encounters),
            ),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('says so when there is nothing to show', (tester) async {
      await pump(tester, [_enc('er-done', ServiceType.er, discharged: _at)]);
      expect(find.textContaining('Not in hospital · last discharged'), findsOneWidget);
      expect(find.text('No long-term problems recorded'), findsOneWidget);
      expect(find.text('No active medicines'), findsOneWidget);
      expect(find.text('No open encounter'), findsOneWidget);
    });

    testWidgets('shows the admission, the problems and the medicines', (tester) async {
      await pump(
        tester,
        [_enc('adm', ServiceType.admission)],
        db: _FakeDatabase(
          problems: [_problem('Type 2 diabetes', DiagnosisClinicalStatus.active)],
          orders: [_order('Metformin', MedicationOrderStatus.active)],
        ),
      );
      expect(find.byKey(const ValueKey('summary-encounter-adm')), findsOneWidget);
      expect(find.textContaining('Bed 4'), findsOneWidget);
      expect(find.text('Type 2 diabetes'), findsOneWidget);
      expect(find.text('Metformin'), findsOneWidget);
      expect(find.textContaining('500 mg · PO'), findsOneWidget);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('fits a phone at ${(scale * 100).round()}% text', (tester) async {
        await pump(
          tester,
          [
            _enc('adm', ServiceType.admission),
            _enc('opd', ServiceType.opd, booked: true, at: _at.add(const Duration(days: 3))),
          ],
          scale: scale,
          db: _FakeDatabase(
            problems: [_problem('Chronic obstructive pulmonary disease', DiagnosisClinicalStatus.active)],
            orders: [_order('Amoxicillin-clavulanate', MedicationOrderStatus.onHold)],
          ),
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}
