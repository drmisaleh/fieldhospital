import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_batch_entry.dart';

/// Records what batch entry saves: each request, and its structured results.
class _BenchDb extends MockDatabaseService {
  final requests = <LabActionOrder>[];
  final results = <LabResult>[];
  bool refuseResults = false;

  @override
  Future<List<LabTest>> getLabCatalog({bool activeOnly = true}) async => const [
        LabTest(
          id: 't-k',
          code: 'K',
          name: 'Potassium',
          category: 'Chemistry',
          components: [
            LabTestComponent(
              id: 'c-k',
              labTestId: 't-k',
              code: 'k',
              name: 'Potassium (K+)',
              unit: 'mmol/L',
              refRangeLow: 3.5,
              refRangeHigh: 5.0,
              criticalHigh: 6.2,
            ),
          ],
        ),
      ];

  @override
  Future<void> updateLabRequest(LabActionOrder request) async => requests.add(request);

  @override
  Future<void> saveLabResults({
    required String actionId,
    required List<LabResult> results,
  }) async {
    if (refuseResults) throw StateError('invalid input syntax for type uuid');
    this.results.addAll(results);
  }
}

LabActionOrder request(String id, List<String> tests) => LabActionOrder(
      id: id,
      patientId: 'p_$id',
      encounterId: 'e1',
      planId: 'plan1',
      createdAt: DateTime(2026, 9, 29, 8),
      updatedAt: DateTime(2026, 9, 29, 8),
      status: 'received',
      tests: tests,
    );

void main() {
  tearDown(Get.reset);

  Future<({_BenchDb db, List<(String, bool)> said})> enterPotassium(
    WidgetTester tester, {
    bool refuseResults = false,
  }) async {
    final db = _BenchDb()..refuseResults = refuseResults;
    Get.put<DatabaseService>(db);
    final said = <(String, bool)>[];
    final requests = [request('r1', ['K']), request('r2', ['K', 'Na'])];
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LabBatchEntry(
            items: LabWorklist.build(
              requests: requests,
              patientNames: {for (final r in requests) r.patientId: 'Patient ${r.id}'},
              encounters: const <ClinicalService>[],
              now: DateTime(2026, 9, 29, 10),
            ),
            onSaid: (message, {isError = false}) => said.add((message, isError)),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('lab-batch-test')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('K — 2 awaiting').last);
    await tester.pumpAndSettle();

    Finder fieldFor(String id) => find.descendant(
          of: find.byKey(Key('lab-batch-row-$id')),
          matching: find.byType(TextField),
        );
    await tester.enterText(fieldFor('r1'), '6.8');
    await tester.enterText(fieldFor('r2'), '4.1');
    await tester.tap(find.byKey(const Key('lab-batch-save')));
    await tester.pumpAndSettle();
    return (db: db, said: said);
  }

  testWidgets('each value is saved on its own, flagged', (tester) async {
    final (:db, :said) = await enterPotassium(tester);

    final byRequest = {for (final r in db.results) r.actionId: r};
    expect(byRequest['r1']!.flag, LabResultFlag.criticalHigh);
    expect(byRequest['r1']!.componentId, 'c-k');
    expect(byRequest['r2']!.flag, LabResultFlag.normal);
    expect(said.single, ('2 request(s) updated, 1 completed.', false));
  });

  testWidgets('a request with a test still outstanding stays open', (tester) async {
    final (:db, said: _) = await enterPotassium(tester);

    final saved = {for (final r in db.requests) r.id: r};
    expect(saved['r1']!.isCompleted, isTrue);
    expect(saved['r2']!.isCompleted, isFalse, reason: 'its Na is still to come');
  });

  testWidgets('values that cannot be flagged are still saved, and it says so', (tester) async {
    final (:db, :said) = await enterPotassium(tester, refuseResults: true);

    expect(db.requests, hasLength(2), reason: 'every value is on its request');
    expect(said.single.$2, isTrue);
    expect(said.single.$1, contains('no value is flagged'));
  });
}
