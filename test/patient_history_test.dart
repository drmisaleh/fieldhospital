// A patient's history (20261229100000): what this hospital recorded beside
// what was reported, and when each section was last reviewed with them.
// Before it, operations elsewhere, home medicines and family history lived
// in one note's free text, and nothing said when anyone had last asked.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/data/models/immunisation.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';
import 'package:icrc_fieldhospital/data/models/patient_history.dart';
import 'package:icrc_fieldhospital/data/models/transfusion.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_history_feed.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/history/history_review_banner.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/history/medication_reconciliation.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/history/patient_history_card.dart';

final _at = DateTime(2026, 10, 7, 9);

PatientHistoryEntry _entry(
  String id,
  HistorySection section,
  String summary, {
  Map<String, dynamic> details = const {},
  HistoryEntryStatus status = HistoryEntryStatus.active,
  DateTime? on,
  HistoryDatePrecision? precision,
}) =>
    PatientHistoryEntry(
      id: id,
      patientId: 'p1',
      section: section,
      summary: summary,
      details: details,
      status: status,
      occurredOn: on,
      occurredPrecision: precision,
      recordedAt: _at,
    );

DiagnosisModel _problem(String name, {String? reported, DiagnosisClinicalStatus status = DiagnosisClinicalStatus.active}) =>
    DiagnosisModel(
      id: name,
      patientId: 'p1',
      scope: DiagnosisScope.chronicProblem,
      diagnosisName: name,
      stage: DiagnosisStage.chronicCondition,
      status: status,
      reportedSource: reported,
      diagnosedById: 'u1',
      diagnosedByName: 'Dr Omar',
      createdAt: _at,
      updatedAt: _at,
    );

PatientHistoryReview _review(String id, HistorySection s, DateTime at) =>
    PatientHistoryReview(id: id, patientId: 'p1', section: s, reviewedAt: at);

Map<HistorySection, HistorySectionContent> _build({
  List<PatientHistoryEntry> entries = const [],
  List<DiagnosisModel> problems = const [],
  List<ClinicalService> encounters = const [],
  List<TransfusionObservation> transfusions = const [],
}) =>
    PatientHistoryContents.build(
      entries: entries,
      problems: problems,
      immunisations: const [],
      surgeries: const [],
      encounters: encounters,
      medicines: const [],
      transfusions: transfusions,
      allergies: const [],
      now: _at,
    );

class _FakeDatabase extends Fake implements DatabaseService {
  _FakeDatabase({this.entries = const [], this.reviews = const [], this.problems = const []});

  final List<PatientHistoryEntry> entries;
  final List<PatientHistoryReview> reviews;
  final List<DiagnosisModel> problems;

  @override
  Stream<List<PatientHistoryEntry>> getPatientHistoryEntriesStream(String patientId) => Stream.value(entries);
  @override
  Stream<List<PatientHistoryReview>> getPatientHistoryReviewsStream(String patientId) => Stream.value(reviews);
  @override
  Stream<List<DiagnosisModel>> getChronicProblemsForPatientStream(String patientId) => Stream.value(problems);
  @override
  Stream<List<Immunisation>> getImmunisationsForPatientStream(String patientId) => Stream.value(const []);
  @override
  Stream<List<SurgeryActionOrder>> getSurgeriesForPatientStream(String patientId) => Stream.value(const []);
  @override
  Stream<List<ClinicalService>> getEncountersStream(String patientId) => Stream.value(const []);
  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForPatientStream(String patientId) => Stream.value(const []);
  @override
  Stream<List<TransfusionObservation>> getTransfusionObservationsForPatientStream(String patientId) =>
      Stream.value(const []);
  @override
  Stream<List<PatientAllergy>> getPatientAllergiesStream(String patientId) => Stream.value(const []);
  @override
  Future<HistoryReviewPolicy> getHistoryReviewPolicy() async => const HistoryReviewPolicy();
  @override
  Future<ClinicalEntry?> getLatestHistoryNote(String patientId) async => null;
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

void main() {
  group('when a section is due for review', () {
    test('never reviewed, within its interval, past it', () {
      final reviews = HistorySectionReview.all(
        reviews: [
          _review('r1', HistorySection.family, _at.subtract(const Duration(days: 30))),
          _review('r2', HistorySection.medications, _at.subtract(const Duration(days: 120))),
          _review('r3', HistorySection.medications, _at.subtract(const Duration(days: 200))),
        ],
        policy: const HistoryReviewPolicy(),
        now: _at,
        allergyReviewedAt: _at.subtract(const Duration(days: 10)),
      );
      expect(reviews[HistorySection.social]!.state, HistoryReviewState.never);
      expect(reviews[HistorySection.family]!.state, HistoryReviewState.current);
      // The latest review counts; medicines last 90 days by default.
      expect(reviews[HistorySection.medications]!.reviewedAt, _at.subtract(const Duration(days: 120)));
      expect(reviews[HistorySection.medications]!.state, HistoryReviewState.due);
      // Allergies are reviewed on the patient's own stamp.
      expect(reviews[HistorySection.allergies]!.state, HistoryReviewState.current);
    });

    test("the hospital sets each section's interval", () {
      final policy = HistoryReviewPolicy.fromJson({'family': 20, 'unknown': 5, 'social': 'x'});
      expect(policy.daysFor(HistorySection.family), 20);
      expect(policy.daysFor(HistorySection.social), 365);
      final r = HistorySectionReview.all(
        reviews: [_review('r1', HistorySection.family, _at.subtract(const Duration(days: 30)))],
        policy: policy,
        now: _at,
      );
      expect(r[HistorySection.family]!.state, HistoryReviewState.due);
    });
  });

  group('what each section shows', () {
    test('reported entries, without those struck out, newest first', () {
      final c = _build(entries: [
        _entry('a', HistorySection.pastSurgical, 'Appendicectomy', on: DateTime(2010), precision: HistoryDatePrecision.year),
        _entry('b', HistorySection.pastSurgical, 'Cholecystectomy', on: DateTime(2019), precision: HistoryDatePrecision.year),
        _entry('c', HistorySection.pastSurgical, 'Wrong patient', status: HistoryEntryStatus.enteredInError),
      ]);
      final lines = c[HistorySection.pastSurgical]!.lines;
      expect(lines.map((l) => l.title), ['Cholecystectomy', 'Appendicectomy']);
      expect(lines.first.when, '2019');
      expect(lines.every((l) => l.reported), isTrue);
    });

    test('a reported condition is on the problem list, marked reported', () {
      final lines = _build(problems: [
        _problem('Hypertension'),
        _problem('Type 2 diabetes', reported: 'referral'),
        _problem('Malaria', status: DiagnosisClinicalStatus.resolved),
        _problem('Ruled out TB', status: DiagnosisClinicalStatus.ruledOut),
      ])[HistorySection.pastMedical]!.lines;
      expect(lines.map((l) => l.title), ['Hypertension', 'Type 2 diabetes', 'Malaria']);
      expect(lines[1].reported, isTrue);
      expect(lines[1].source, 'Referral letter');
      expect(lines[0].reported, isFalse);
      expect(lines[2].inactive, isTrue);
    });

    test('a family entry names the relative; a past reaction is a warning', () {
      final c = _build(entries: [
        _entry('f', HistorySection.family, 'Diabetes', details: {'relation': 'Mother', 'ageAtOnset': 50}),
        _entry('t', HistorySection.transfusions, 'Red cells', details: {'reaction': true, 'reactionDetails': 'Fever'}),
      ]);
      expect(c[HistorySection.family]!.lines.single.title, 'Mother: Diabetes');
      expect(c[HistorySection.family]!.lines.single.detail, 'from age 50');
      expect(c[HistorySection.transfusions]!.lines.single.warning, isTrue);
    });

    test('stays here and units given here, a reaction charted on one', () {
      final c = _build(
        encounters: [
          ClinicalService(
            id: 'adm',
            patientId: 'p1',
            type: ServiceType.admission,
            timestamp: _at,
            admissionDateTime: _at,
            dischargeDateTime: _at.add(const Duration(days: 4)),
            chiefComplaint: 'Open tibial fracture',
          ),
          ClinicalService(id: 'er', patientId: 'p1', type: ServiceType.er, timestamp: _at),
        ],
        transfusions: [
          TransfusionObservation(
            id: 'o1',
            patientId: 'p1',
            encounterId: 'adm',
            medicationOrderId: 'm1',
            unitNumber: 'U1',
            timepoint: TransfusionTimepoint.baseline,
            observedAt: _at,
          ),
          TransfusionObservation(
            id: 'o2',
            patientId: 'p1',
            encounterId: 'adm',
            medicationOrderId: 'm1',
            unitNumber: 'U1',
            timepoint: TransfusionTimepoint.reaction,
            observedAt: _at.add(const Duration(minutes: 20)),
            reaction: const TransfusionReaction(type: TransfusionReactionType.febrile),
          ),
        ],
      );
      final stay = c[HistorySection.hospitalisations]!.lines.single;
      expect(stay.title, 'Open tibial fracture');
      expect(stay.reported, isFalse);
      expect(stay.encounterId, 'adm');
      final unit = c[HistorySection.transfusions]!.lines.single;
      expect(unit.warning, isTrue);
      expect(unit.detail, contains('Unit U1'));
    });

    test('family and social history are only what was reported', () {
      final c = _build();
      expect(c[HistorySection.family]!.isEmpty, isTrue);
      expect(c[HistorySection.social]!.isEmpty, isTrue);
    });
  });

  group('the card', () {
    tearDown(Get.reset);

    Future<void> pump(WidgetTester tester, {double scale = 1, _FakeDatabase? db}) async {
      Get.put<DatabaseService>(db ?? _FakeDatabase());
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(size: const Size(360, 900), textScaler: TextScaler.linear(scale)),
          child: Scaffold(body: SingleChildScrollView(child: PatientHistoryCard(patient: _patient))),
        ),
      ));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('says how many sections are due, and opens one', (tester) async {
      await pump(
        tester,
        db: _FakeDatabase(
          entries: [_entry('s', HistorySection.social, 'Tobacco', details: {'use': 'Current', 'detail': '10 a day'})],
          reviews: [_review('r', HistorySection.social, DateTime.now())],
        ),
      );
      // Every section but social has never been reviewed.
      expect(find.text('8 to review'), findsOneWidget);
      expect(find.text('Tobacco'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('history-toggle-social')));
      await tester.tap(find.byKey(const Key('history-toggle-social')));
      await tester.pump();
      expect(find.text('Current · 10 a day'), findsOneWidget);
      expect(find.textContaining('Reported · Patient'), findsOneWidget);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('fits a phone at ${(scale * 100).round()}% text', (tester) async {
        await pump(
          tester,
          scale: scale,
          db: _FakeDatabase(
            entries: [
              _entry('m', HistorySection.medications, 'Amlodipine', details: {'dose': '10 mg', 'frequency': 'Once a day'}),
              _entry('f', HistorySection.family, 'Ischaemic heart disease', details: {'relation': 'Father', 'deceased': true}),
            ],
            problems: [_problem('Chronic obstructive pulmonary disease', reported: 'patient')],
          ),
        );
        for (final s in [HistorySection.medications, HistorySection.family, HistorySection.pastMedical]) {
          await tester.ensureVisible(find.byKey(Key('history-toggle-${s.wire}')));
          await tester.tap(find.byKey(Key('history-toggle-${s.wire}')));
          await tester.pump();
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the reminder on a visit', () {
    tearDown(Get.reset);

    Future<void> pump(WidgetTester tester, _FakeDatabase db, {bool readOnly = false, Patient? patient}) async {
      Get.put<DatabaseService>(db);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: HistoryReviewBanner(patient: patient ?? _patient, encounterId: 'e1', readOnly: readOnly),
        ),
      ));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('names the sections never reviewed and those that lapsed', (tester) async {
      await pump(
        tester,
        _FakeDatabase(reviews: [
          _review('r1', HistorySection.medications, DateTime.now().subtract(const Duration(days: 100))),
        ]),
      );
      expect(find.byKey(const Key('history-review-banner')), findsOneWidget);
      expect(find.text('Not reviewed lately: Medications'), findsOneWidget);
      expect(find.textContaining('Never reviewed: Allergies, Past medical history'), findsOneWidget);
    });

    testWidgets('is not drawn when every section is current, or on a closed visit', (tester) async {
      final now = DateTime.now();
      final all = [
        for (final s in HistorySection.values)
          if (s != HistorySection.allergies) _review('r-${s.wire}', s, now),
      ];
      await pump(tester, _FakeDatabase(reviews: all), patient: _patient.copyWith(allergyReviewedAt: now));
      expect(find.byKey(const Key('history-review-banner')), findsNothing);

      Get.reset();
      await pump(tester, _FakeDatabase(), readOnly: true);
      expect(find.byKey(const Key('history-review-banner')), findsNothing);
    });
  });

  group('the history in a note', () {
    test('each history section of a note, from the record', () {
      final text = PatientHistoryNoteText.build(_build(
        entries: [
          _entry('s', HistorySection.pastSurgical, 'Appendicectomy', on: DateTime(2010), precision: HistoryDatePrecision.year),
          _entry('m', HistorySection.medications, 'Amlodipine', details: {'dose': '10 mg'}),
          _entry('x', HistorySection.medications, 'Aspirin', status: HistoryEntryStatus.inactive),
          _entry('f', HistorySection.family, 'Diabetes', details: {'relation': 'Mother'}),
        ],
        problems: [_problem('Hypertension')],
      ));
      expect(text['pastMedicalHistory'], contains('- Hypertension'));
      expect(text['pastMedicalHistory'], contains('**Operations**\n- Appendicectomy (2010; reported by patient)'));
      // A medicine stopped is not a current one.
      expect(text['currentMedications'], contains('Amlodipine (10 mg; reported by patient)'));
      expect(text['currentMedications'], isNot(contains('Aspirin')));
      expect(text['familySocialHistory'], contains('**Family**\n- Mother: Diabetes'));
    });

    test('a section with nothing recorded says so', () {
      expect(PatientHistoryNoteText.build(_build())['familySocialHistory'], 'None recorded.');
    });
  });

  group('home medicines reconciled', () {
    tearDown(Get.reset);

    final enc = ClinicalService(id: 'adm', patientId: 'p1', type: ServiceType.admission, timestamp: _at);

    Future<_RecDatabase> pump(WidgetTester tester, {double scale = 1, List<MedicationReconciliation> recs = const []}) async {
      final db = _RecDatabase(
        entries: [
          _entry('aml', HistorySection.medications, 'Amlodipine', details: {'dose': '10 mg'}),
          _entry('met', HistorySection.medications, 'Metformin'),
          _entry('old', HistorySection.medications, 'Aspirin', status: HistoryEntryStatus.inactive),
        ],
        recs: recs,
      );
      Get.put<DatabaseService>(db);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(size: const Size(360, 900), textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: SingleChildScrollView(child: MedicationReconciliationCard(patientId: 'p1', encounter: enc)),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
      return db;
    }

    test('only medicines still taken are reconciled', () {
      expect(
        homeMedicines([
          _entry('a', HistorySection.medications, 'Metformin'),
          _entry('b', HistorySection.medications, 'Aspirin', status: HistoryEntryStatus.inactive),
          _entry('c', HistorySection.family, 'Diabetes'),
        ]).map((e) => e.summary),
        ['Metformin'],
      );
    });

    testWidgets('each home medicine is decided before the decisions are saved', (tester) async {
      final db = await pump(tester);
      expect(find.text('Not reconciled'), findsOneWidget);
      expect(find.textContaining('Taken at home: Amlodipine, Metformin'), findsOneWidget);
      await tester.tap(find.byKey(const Key('reconcile-admission')));
      await tester.pumpAndSettle();
      FilledButton save() => tester.widget<FilledButton>(find.byKey(const Key('reconcile-save')));
      expect(save().onPressed, isNull);
      await tester.tap(find.byKey(const Key('reconcile-aml-hold')));
      await tester.pump();
      expect(save().onPressed, isNull);
      await tester.ensureVisible(find.byKey(const Key('reconcile-met-stop')));
      await tester.tap(find.byKey(const Key('reconcile-met-stop')));
      await tester.pump();
      expect(save().onPressed, isNotNull);
      await tester.tap(find.byKey(const Key('reconcile-save')));
      await tester.pumpAndSettle();
      expect(db.recorded!.map((d) => '${d.medicine}:${d.decision.wire}'), ['Amlodipine:hold', 'Metformin:stop']);
    });

    testWidgets('a medicine carried on with no order here yet is pointed out', (tester) async {
      await pump(tester, recs: [
        MedicationReconciliation(
          id: 'r',
          patientId: 'p1',
          encounterId: 'adm',
          kind: ReconciliationKind.admission,
          completedAt: _at,
          decisions: const [ReconciledMedicine(entryId: 'aml', medicine: 'Amlodipine', decision: ReconciliationDecision.continueHere)],
        ),
      ]);
      expect(find.text('Reconciled'), findsOneWidget);
      expect(find.text('Carried on but not ordered here yet: Amlodipine'), findsOneWidget);
      expect(find.byKey(const Key('reconcile-discharge')), findsOneWidget);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('the dialog fits a phone at ${(scale * 100).round()}% text', (tester) async {
        await pump(tester, scale: scale);
        await tester.tap(find.byKey(const Key('reconcile-admission')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}

class _RecDatabase extends _FakeDatabase {
  _RecDatabase({super.entries, this.recs = const []});

  final List<MedicationReconciliation> recs;
  List<ReconciledMedicine>? recorded;

  @override
  Stream<List<MedicationReconciliation>> getMedicationReconciliationsStream(String encounterId) => Stream.value(recs);
  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForEncounterStream(String encounterId) => Stream.value(const []);
  @override
  Future<void> recordMedicationReconciliation(
    String encounterId,
    ReconciliationKind kind,
    List<ReconciledMedicine> decisions, {
    String? note,
  }) async =>
      recorded = decisions;
}
