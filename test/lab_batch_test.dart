import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_batch.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';

// A bench runs twenty of one test at once. The care here is that filling one
// test of a request does not close a request that asked for three.

final DateTime now = DateTime(2026, 9, 17, 10);

LabActionOrder request(
  String id, {
  List<String> tests = const ['CBC'],
  Map<String, String> results = const {},
  ActionPriority priority = ActionPriority.routine,
  // On the bench: a result is filed only for a specimen recorded as drawn
  // or received (record_lab_results, 20261221200008).
  String status = 'received',
  DateTime? at,
}) {
  final t = at ?? now;
  return LabActionOrder(
    id: id,
    patientId: 'p_$id',
    encounterId: 'e1',
    planId: 'plan1',
    createdAt: t,
    updatedAt: t,
    priority: priority,
    status: status,
    tests: tests,
    testResults: results,
  );
}

List<LabWorklistItem> worklist(List<LabActionOrder> requests) =>
    LabWorklist.build(
      requests: requests,
      patientNames: {for (final r in requests) r.patientId: 'Patient ${r.id}'},
      encounters: const <ClinicalService>[],
      now: now,
    );

void main() {
  group('what the bench has to do', () {
    test('groups outstanding requests by test, biggest run first', () {
      final byTest = LabBatch.pendingByTest(worklist([
        request('a', tests: ['CBC']),
        request('b', tests: ['CBC', 'CRP']),
        request('c', tests: ['CBC']),
        request('d', tests: ['CRP']),
      ]));
      expect(byTest.keys.toList(), ['CBC', 'CRP']);
      expect(byTest['CBC'], hasLength(3));
      expect(byTest['CRP'], hasLength(2));
    });

    test('leaves out a blood grouping, which the lab form checks against earlier ones', () {
      final byTest = LabBatch.pendingByTest(worklist([
        request('a', tests: ['Blood Group', 'CBC']),
        request('b', tests: ['ABO & Rh grouping']),
      ]));
      expect(byTest.keys.toList(), ['CBC']);
    });

    test('leaves out requests that are already resulted', () {
      final byTest = LabBatch.pendingByTest(worklist([
        request('a'),
        request('done', status: 'completed'),
      ]));
      expect(byTest['CBC'], hasLength(1));
    });

    test('a STAT sample is at the top of its batch, not the bottom', () {
      final byTest = LabBatch.pendingByTest(worklist([
        request('routine', at: now.subtract(const Duration(hours: 4))),
        request('stat',
            priority: ActionPriority.stat,
            at: now.subtract(const Duration(minutes: 10))),
      ]));
      expect(byTest['CBC']!.first.item.request.id, 'stat');
    });

    test('takes any specimen the laboratory has, and none it does not', () {
      // A specimen drawn, sent or received is in the run, whatever step the
      // ward last pressed; one never recorded as drawn or received has
      // nothing to have been tested, and record_lab_results refuses it.
      final byTest = LabBatch.pendingByTest(worklist([
        request('a', status: 'requested'),
        request('b', status: 'collected'),
        request('c', status: 'received'),
      ]));
      expect(byTest['CBC']!.map((r) => r.item.request.id), unorderedEquals(['b', 'c']));
    });

    test('a previous value for the test is shown rather than hidden', () {
      final rows = LabBatch.pendingByTest(worklist([
        request('a', results: {'CBC': 'Hb 9.1'}),
        request('b'),
      ]))['CBC']!;
      expect(rows.firstWhere((r) => r.item.request.id == 'a').existing,
          'Hb 9.1');
      expect(rows.firstWhere((r) => r.item.request.id == 'b').existing, isNull);
    });
  });

  group('recording a result', () {
    test('closes a request once its last test is in', () {
      final one = request('a', tests: ['CBC']);
      final done = LabBatch.withResult(one, 'CBC', 'Hb 11.2', now: now);
      expect(done.testResults['CBC'], 'Hb 11.2');
      expect(done.isCompleted, isTrue);
      expect(done.completedAt, now);
    });

    test('does not close a request that asked for more', () {
      // The whole reason this is not a one-line update.
      final three = request('a', tests: ['CBC', 'CRP', 'INR']);
      final partial = LabBatch.withResult(three, 'CBC', 'Hb 11.2', now: now);
      expect(partial.isCompleted, isFalse);
      expect(partial.completedAt, isNull);

      final two = LabBatch.withResult(partial, 'CRP', '40', now: now);
      expect(two.isCompleted, isFalse);

      final all = LabBatch.withResult(two, 'INR', '1.1', now: now);
      expect(all.isCompleted, isTrue);
    });

    test('a blank value clears rather than storing an empty result', () {
      final filled = request('a', results: {'CBC': 'Hb 9.1'});
      final cleared = LabBatch.withResult(filled, 'CBC', '   ', now: now);
      expect(cleared.testResults.containsKey('CBC'), isFalse);
      expect(cleared.isCompleted, isFalse);
    });

    test('trims what was typed', () {
      final done = LabBatch.withResult(request('a'), 'CBC', '  Hb 11.2  ');
      expect(done.testResults['CBC'], 'Hb 11.2');
    });
  });

  group('saving a run', () {
    Map<LabBatchRow, String> entriesFor(
      Map<String, List<LabBatchRow>> byTest,
      String test,
      Map<String, String> values,
    ) =>
        {
          for (final row in byTest[test]!)
            row: values[row.item.request.id] ?? '',
        };

    test('one updated request per request, however many rows it filled', () {
      // A request asking for CBC and CRP appears in both batches. Running
      // both and saving must not produce two conflicting versions of it.
      final items = worklist([request('both', tests: ['CBC', 'CRP'])]);
      final byTest = LabBatch.pendingByTest(items);
      final entries = <LabBatchRow, String>{
        byTest['CBC']!.single: 'Hb 10',
        byTest['CRP']!.single: '55',
      };
      final updates = LabBatch.apply(entries, now: now);
      expect(updates, hasLength(1));
      expect(updates.single.testResults, {'CBC': 'Hb 10', 'CRP': '55'});
      expect(updates.single.isCompleted, isTrue,
          reason: 'both of its tests are in');
    });

    test('rows left blank are not written', () {
      final byTest = LabBatch.pendingByTest(worklist([
        request('a'),
        request('b'),
        request('c'),
      ]));
      final updates = LabBatch.apply(
        entriesFor(byTest, 'CBC', {'a': 'Hb 11', 'c': 'Hb 12'}),
        now: now,
      );
      expect(updates.map((o) => o.id), unorderedEquals(['a', 'c']));
    });

    test('an empty batch writes nothing at all', () {
      final byTest = LabBatch.pendingByTest(worklist([request('a')]));
      expect(LabBatch.apply(entriesFor(byTest, 'CBC', const {})), isEmpty);
    });
  });

  group('each value is saved on its own, flagged against its test', () {
    // Batch entry saved only the request's text, so nothing it entered was
    // ever flagged.
    const potassium = LabTest(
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
          criticalLow: 2.8,
          criticalHigh: 6.2,
        ),
      ],
    );
    const bloodCount = LabTest(
      id: 't-cbc',
      code: 'CBC',
      name: 'Complete Blood Count',
      category: 'Hematology',
      components: [
        LabTestComponent(id: 'c-hb', labTestId: 't-cbc', code: 'hb', name: 'Hb'),
        LabTestComponent(id: 'c-wbc', labTestId: 't-cbc', code: 'wbc', name: 'WBC'),
      ],
    );

    Map<LabBatchRow, String> entered(Map<String, String> byRequest, String test) {
      final rows = LabBatch.pendingByTest(worklist([
        for (final id in byRequest.keys) request(id, tests: [test]),
      ]))[test]!;
      return {for (final row in rows) row: byRequest[row.item.request.id]!};
    }

    test('a test with one component is saved as it, and flagged', () {
      final results = LabBatch.structuredResults(
        entered({'r1': '6.8', 'r2': '4.1'}, 'K'),
        const [potassium, bloodCount],
        now: now,
      );
      final byRequest = {for (final r in results) r.actionId: r};
      expect(byRequest['r1']!.flag, LabResultFlag.criticalHigh);
      expect(byRequest['r1']!.componentId, 'c-k');
      expect(byRequest['r1']!.unit, 'mmol/L');
      expect(byRequest['r1']!.numericValue, 6.8);
      expect(byRequest['r1']!.patientId, 'p_r1');
      expect(byRequest['r2']!.flag, LabResultFlag.normal);
      expect(results.every((r) => r.reportedAt == now), isTrue, reason: 'one entry');
    });

    test('a test the catalog does not know is saved as itself, unflagged', () {
      final result = LabBatch.structuredResults(
        entered({'r1': 'Negative'}, 'Malaria RDT'),
        const [potassium],
        now: now,
      ).single;
      expect(result.componentId, isNull);
      expect(result.componentCode, 'malaria_rdt');
      expect(result.componentName, 'Malaria RDT');
      expect(result.textValue, 'Negative');
      expect(result.flag, LabResultFlag.normal);
    });

    test('a panel\'s one value cannot be split, and is left as text', () {
      expect(
        LabBatch.structuredResults(entered({'r1': 'Hb 9 WBC 12'}, 'CBC'), const [bloodCount]),
        isEmpty,
      );
    });

    test('nothing for a blank or not-applicable value', () {
      expect(
        LabBatch.structuredResults(entered({'r1': ' ', 'r2': 'N/A'}, 'K'), const [potassium]),
        isEmpty,
      );
    });
  });
}
