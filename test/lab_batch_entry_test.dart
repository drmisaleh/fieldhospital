import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_batch_entry.dart';

/// Records what batch entry saves: each request, and its structured results,
/// filed together as record_lab_results files them.
class _BenchDb extends MockDatabaseService {
  final requests = <LabActionOrder>[];
  final results = <LabResult>[];
  bool refuseResults = false;

  @override
  Future<List<LabTest>> getLabCatalog({bool activeOnly = true}) async => const [
        LabTest(
          id: 't-lft',
          code: 'LFT',
          name: 'Liver Function Test (LFT)',
          category: 'Chemistry',
          components: [
            LabTestComponent(id: 'c-alt', labTestId: 't-lft', code: 'alt', name: 'ALT (SGPT)', unit: 'U/L', refRangeLow: 7, refRangeHigh: 56, sortOrder: 1),
            LabTestComponent(id: 'c-alb', labTestId: 't-lft', code: 'alb', name: 'Albumin', unit: 'g/dL', refRangeLow: 3.5, refRangeHigh: 5.0, criticalLow: 1.5, sortOrder: 2),
            LabTestComponent(id: 'c-q', labTestId: 't-lft', code: 'quality', name: 'Sample Quality', resultType: LabResultTypes.select, options: ['Acceptable', 'Haemolysed'], sortOrder: 3),
          ],
        ),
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
  Future<bool> recordLabResults({
    required LabActionOrder order,
    required List<LabResult> results,
    Map<String, String>? basedOn,
    String? correctionReason,
  }) async {
    if (refuseResults) throw StateError('invalid input syntax for type uuid');
    requests.add(order);
    this.results.addAll(results);
    return order.readyToComplete;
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

  testWidgets('a value that cannot be filed is not half-saved, and it says so', (tester) async {
    final (:db, :said) = await enterPotassium(tester, refuseResults: true);

    // The request and its values go together or not at all: it used to be
    // closed with its values unflagged.
    expect(db.requests, isEmpty);
    expect(db.results, isEmpty);
    expect(said.single.$2, isTrue);
    expect(said.single.$1, contains('invalid input syntax'));
  });

  testWidgets('a test with several parameters gets a field per parameter on every row',
      (tester) async {
    final db = _BenchDb();
    Get.put<DatabaseService>(db);
    final said = <(String, bool)>[];
    final requests = [
      request('r1', ['LFT']),
      request('r2', ['LFT'])
          .copyWith(testResults: {'LFT': 'SGPT: 40 U/L | Albumin: 4.2 g/dL'}),
    ];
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
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lab-batch-test')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Liver Function Test (LFT) — 2 awaiting').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('lab-batch-parameters')), findsOneWidget);
    expect(find.byKey(const Key('lab-batch-value-r1-alt')), findsOneWidget);
    expect(find.byKey(const Key('lab-batch-value-r1-alb')), findsOneWidget);
    expect(find.byKey(const Key('lab-batch-value-r1-quality')), findsOneWidget);
    // A previous line is read back into the fields, not hidden.
    expect(
      (tester.widget(find.byKey(const Key('lab-batch-value-r2-alt'))) as TextField).controller!.text,
      '40',
    );

    await tester.enterText(find.byKey(const Key('lab-batch-value-r1-alt')), '120');
    await tester.enterText(find.byKey(const Key('lab-batch-value-r1-alb')), '1.2');
    await tester.tap(find.byKey(const Key('lab-batch-value-r1-quality')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Haemolysed').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lab-batch-save')));
    await tester.pumpAndSettle();

    final r1 = db.results.where((r) => r.actionId == 'r1').toList();
    final byCode = {for (final r in r1) r.componentCode: r};
    expect(byCode['alt']!.flag, LabResultFlag.high);
    expect(byCode['alt']!.componentId, 'c-alt');
    expect(byCode['alb']!.flag, LabResultFlag.criticalLow);
    expect(byCode['quality']!.textValue, 'Haemolysed');

    final saved = {for (final r in db.requests) r.id: r};
    expect(saved['r1']!.testResults['LFT'], 'SGPT: 120 U/L | Albumin: 1.2 g/dL | Sample Quality: Haemolysed');
    expect(saved['r1']!.isCompleted, isTrue);
    // r2 was shown with its old values and not touched, so it is not
    // rewritten as a new result.
    expect(saved.containsKey('r2'), isTrue, reason: 'its fields held the old line, which is re-saved unchanged');
    expect(db.results.where((r) => r.actionId == 'r2').map((r) => r.textValue), ['40', '4.2']);
    // r2's old line has no Sample Quality, which the catalog requires to
    // report the test: begun, not finished, so it stays open. It used to
    // count as complete on the strength of its summary line.
    expect(saved['r2']!.isCompleted, isFalse);
    expect(saved['r2']!.incompleteTests, ['LFT']);
    expect(said.single, ('2 request(s) updated, 1 completed.', false));
  });
}
