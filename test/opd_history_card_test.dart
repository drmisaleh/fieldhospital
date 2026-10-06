// The outpatient sheet's history: the problem list, the last visit and its
// signed note, and the latest results from other visits - read without
// leaving the visit for the full chart.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_history_card.dart';

final _at = DateTime(2026, 10, 6, 9);

ClinicalService _visit(String id, DateTime at, {DateTime? signedOff, ServiceType type = ServiceType.opd}) =>
    ClinicalService(
      id: id,
      patientId: 'p1',
      type: type,
      timestamp: at,
      dischargeDateTime: signedOff,
      clinicName: type == ServiceType.opd ? 'Surgical OPD' : null,
    );

LabResult _result(String id, String code, DateTime at, {String encounterId = 'old', LabResultFlag flag = LabResultFlag.normal}) =>
    LabResult(
      id: id,
      actionId: 'a$id',
      patientId: 'p1',
      encounterId: encounterId,
      componentCode: code,
      componentName: code,
      unit: 'g/dL',
      textValue: '9.8',
      flag: flag,
      reportedAt: at,
      createdAt: at,
    );

ClinicalEntry _note(String id, {ClinicalNoteStatus status = ClinicalNoteStatus.signed, String? document, DateTime? at}) =>
    ClinicalEntry(
      id: id,
      encounterId: 'old',
      patientId: 'p1',
      type: ClinicalEntryType.clinicalProgress,
      authorId: 'u1',
      authorName: 'Dr Omar',
      authorRole: 'doctor',
      createdAt: at ?? _at,
      status: status,
      document: document,
      clinicalProgress: ClinicalProgressNoteData(
        subjective: 'Pain better',
        objective: '',
        assessment: 'Healing wound',
        plan: 'Dressing every 3 days',
      ),
    );

DiagnosisModel _problem(String name, {DiagnosisClinicalStatus status = DiagnosisClinicalStatus.active}) =>
    DiagnosisModel(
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

void main() {
  group('what the card picks', () {
    test('the last visit is the latest signed off before this one, of any kind', () {
      final current = _visit('now', _at);
      final picked = OpdHistoryCard.lastVisitBefore(current, [
        current,
        _visit('older', _at.subtract(const Duration(days: 40)), signedOff: _at.subtract(const Duration(days: 40))),
        _visit('ward', _at.subtract(const Duration(days: 20)),
            signedOff: _at.subtract(const Duration(days: 14)), type: ServiceType.admission),
        // Booked, never seen: not a visit that happened.
        _visit('missed', _at.subtract(const Duration(days: 7))),
        // Later than this one.
        _visit('later', _at.add(const Duration(days: 7)), signedOff: _at.add(const Duration(days: 7))),
      ]);
      expect(picked?.id, 'ward');
      expect(OpdHistoryCard.lastVisitBefore(current, [current]), isNull);
    });

    test('results: the latest of each test, from other visits, newest first', () {
      final results = OpdHistoryCard.recentResults('now', [
        _result('1', 'HB', _at.subtract(const Duration(days: 30))),
        _result('2', 'HB', _at.subtract(const Duration(days: 3))),
        _result('3', 'WBC', _at.subtract(const Duration(days: 10))),
        _result('4', 'CRP', _at, encounterId: 'now'),
      ]);
      expect(results.map((r) => r.id), ['2', '3']);
    });

    test('the note: the latest signed, its document, or its SOAP sections', () {
      expect(OpdHistoryCard.lastSignedNote([_note('d', status: ClinicalNoteStatus.draft)]), isNull);
      expect(
        OpdHistoryCard.lastSignedNote([
          _note('a', document: '## Plan\nOld', at: _at.subtract(const Duration(days: 1))),
          _note('b', document: '## Plan\nNew'),
        ]),
        '## Plan\nNew',
      );
      final soap = OpdHistoryCard.lastSignedNote([_note('c')])!;
      expect(soap, contains('## Assessment\nHealing wound'));
      expect(soap, isNot(contains('## Objective')));
    });
  });

  group('on screen', () {
    setUp(() {
      Get.put<DatabaseService>(MockDatabaseService());
    });
    tearDown(Get.reset);

    Future<void> pump(WidgetTester tester, OpdHistoryCard card, {double scale = 1}) async {
      await tester.binding.setSurfaceSize(const Size(360, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(body: SingleChildScrollView(child: card)),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('a first visit says so, and lists only active problems', (tester) async {
      await pump(
        tester,
        OpdHistoryCard(
          encounter: _visit('now', _at),
          problems: [_problem('Type 2 diabetes'), _problem('Old fracture', status: DiagnosisClinicalStatus.resolved)],
          lastVisit: null,
          results: const [],
        ),
      );
      expect(find.textContaining('Type 2 diabetes'), findsOneWidget);
      expect(find.textContaining('Old fracture'), findsNothing);
      expect(find.text('No earlier visit: this is the first.'), findsOneWidget);
      expect(find.text('No results from earlier visits.'), findsOneWidget);
    });

    testWidgets('results are shown in full with their flag, at 200% text', (tester) async {
      await pump(
        tester,
        OpdHistoryCard(
          encounter: _visit('now', _at),
          problems: const [],
          lastVisit: null,
          results: [_result('1', 'Haemoglobin', _at, flag: LabResultFlag.low)],
        ),
        scale: 2,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('9.8 g/dL'), findsOneWidget);
      expect(find.text('Low'), findsOneWidget);
    });
  });
}
