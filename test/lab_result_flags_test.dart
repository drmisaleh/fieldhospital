import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/supabase_database_service.dart';
import 'package:icrc_fieldhospital/ui/features/lab/views/lab_form_view.dart';

/// Structured lab results - one value each, with its flag - had never been
/// saved: the lab form named its rows itself, which lab_results refused, and
/// the flagging trigger read columns it did not have
/// (20261005100000_lab_results_are_flagged_from_their_test.sql). These pin
/// what the app now sends and what it reads back.
void main() {
  LabResult result(
    String code, {
    String actionId = 'act1',
    String id = 'res_1727600000000000_k',
    String? componentId,
    DateTime? reportedAt,
    LabResultFlag flag = LabResultFlag.normal,
  }) {
    final at = reportedAt ?? DateTime.utc(2026, 9, 29, 10);
    return LabResult(
      id: id,
      actionId: actionId,
      patientId: 'p1',
      encounterId: 'e1',
      componentId: componentId,
      componentCode: code,
      componentName: code,
      textValue: '1',
      flag: flag,
      reportedAt: at,
      createdAt: at,
    );
  }

  group('a result row as lab_results takes it', () {
    test('its id is left to the table', () {
      // "res_<time>_<code>" is not a uuid, and failed the whole insert.
      final row = SupabaseDatabaseService.labResultRow(result('k'));
      expect(row.containsKey('id'), isFalse);
    });

    test('an order id is sent only when it is a real one', () {
      const real = '6f1c2b3a-4d5e-4f60-8a9b-0c1d2e3f4a5b';
      expect(SupabaseDatabaseService.labResultRow(result('k', actionId: real))['action_id'], real);
      // An outside result's order is made by record_outside_lab_results;
      // "" failed the whole save as an invalid uuid.
      expect(
        SupabaseDatabaseService.labResultRow(result('k', actionId: '')).containsKey('action_id'),
        isFalse,
      );
    });

    test('a component id is kept only when it is a real one', () {
      const real = '6f1c2b3a-4d5e-4f60-8a9b-0c1d2e3f4a5b';
      expect(
        SupabaseDatabaseService.labResultRow(result('hb', componentId: real))['component_id'],
        real,
      );
      // The built-in catalog's components are called things like "cmp_hb".
      expect(
        SupabaseDatabaseService.labResultRow(result('hb', componentId: 'cmp_hb'))['component_id'],
        isNull,
      );
    });

    test('it is reported by whoever saves it', () {
      const saver = '33333333-3333-3333-3333-333333333333';
      expect(
        SupabaseDatabaseService.labResultRow(result('k'), reportedBy: saver)['reported_by'],
        saver,
      );
      expect(
        SupabaseDatabaseService.labResultRow(result('k'), reportedBy: 'Lab Tech')['reported_by'],
        isNull,
      );
    });
  });

  group('the lab form finds each value where it keeps it', () {
    Map<String, TextEditingController> fields(Map<String, String> values) => {
          for (final e in values.entries) e.key: TextEditingController(text: e.value),
        };

    String? valueOf(String catalogCode, String test, String code, {
      Map<String, String> values = const {},
    }) =>
        labComponentValue(
          catalogCode: catalogCode,
          orderedTest: test,
          componentCode: code,
          values: fields(values),
        );

    test('an electrolytes panel, from its per-value fields', () {
      // Missed before: potassium was never saved with a flag.
      expect(
        valueOf('LYTES', 'Electrolytes Panel', 'k', values: {'Electrolytes Panel_k': ' 6.8 '}),
        '6.8',
      );
      expect(valueOf('LYTES', 'U&E', 'na', values: {'LYTES_na': '139'}), '139',
          reason: 'or under the panel\'s own code');
    });

    test('a blood count, by the same rule as every other test', () {
      expect(valueOf('CBC', 'CBC', 'hb', values: {'CBC_hb': '9.2'}), '9.2');
      expect(valueOf('CBC', 'Full Blood Count', 'hb', values: {'Full Blood Count_hb': '', 'CBC_hb': '9.4'}), '9.4');
    });

    test('any other panel, from the ordinary fields', () {
      expect(valueOf('LFT', 'LFT', 'alt', values: {'LFT_alt': '88'}), '88');
      expect(valueOf('LFT', 'LFT', 'ast'), isNull);
    });
  });

  test('batch entry\'s separate entries each show their latest value', () {
    // One test of a request at a time: the potassium entered at 10:00 does
    // not hide the haemoglobin entered at 08:00.
    final results = [
      result('hb', reportedAt: DateTime.utc(2026, 9, 29, 8)),
      result('k', reportedAt: DateTime.utc(2026, 9, 29, 10)),
    ];
    expect(LabResult.latestFor('act1', results).map((r) => r.componentCode), ['hb', 'k']);
  });

  test('the mock keeps each entry, and closes the request once every test is in', () async {
    final db = MockDatabaseService();
    final id = await db.addLabRequest(LabActionOrder(
      id: '',
      patientId: 'p1',
      encounterId: 'e1',
      planId: 'plan1',
      createdAt: DateTime.utc(2026, 9, 29, 7),
      updatedAt: DateTime.utc(2026, 9, 29, 7),
      status: 'received',
      tests: const ['K', 'Na'],
    ));
    Future<LabActionOrder> current() async => (await db.getLabRequestsForPatientStream('p1').first).single;

    final first = await current();
    expect(
      await db.recordLabResults(
        order: first.copyWith(testResults: {'K': '4.1'}),
        results: [result('k', actionId: id)],
        basedOn: first.testResults,
      ),
      isFalse,
    );
    expect((await current()).status, 'received', reason: 'Na is still to come');

    final second = await current();
    expect(
      await db.recordLabResults(
        order: second.copyWith(testResults: {'K': '4.1', 'Na': '139'}),
        results: [result('na', actionId: id, reportedAt: DateTime.utc(2026, 9, 29, 11))],
        basedOn: second.testResults,
      ),
      isTrue,
    );
    expect((await current()).isCompleted, isTrue);
    expect(await db.getLabResultsForActionStream(id).first, hasLength(2));
  });

  test('the mock files a result on the order\'s patient, as record_lab_results does', () async {
    final db = MockDatabaseService();
    final id = await db.addLabRequest(LabActionOrder(
      id: '',
      patientId: 'p1',
      encounterId: 'e1',
      planId: 'plan1',
      createdAt: DateTime.utc(2026, 9, 29, 7),
      updatedAt: DateTime.utc(2026, 9, 29, 7),
      status: 'received',
      tests: const ['K'],
    ));
    final order = (await db.getLabRequestsForPatientStream('p1').first).single;
    await db.recordLabResults(
      order: order.copyWith(testResults: {'K': '4.1'}),
      results: [result('k', actionId: id).copyWith(patientId: 'somebody-else')],
    );
    expect((await db.getLabResultsForActionStream(id).first).single.patientId, 'p1');
  });

  test('the mock refuses what record_lab_results refuses', () async {
    final db = MockDatabaseService();
    Future<LabActionOrder> place(String status) async {
      await db.addLabRequest(LabActionOrder(
        id: '',
        patientId: 'p-$status',
        encounterId: 'e1',
        planId: 'plan1',
        createdAt: DateTime.utc(2026, 9, 29, 7),
        updatedAt: DateTime.utc(2026, 9, 29, 7),
        status: status,
        tests: const ['K'],
      ));
      return (await db.getLabRequestsForPatientStream('p-$status').first).single;
    }

    for (final status in ['rejected', 'cancelled', 'held']) {
      final order = await place(status);
      await expectLater(
        db.recordLabResults(order: order.copyWith(testResults: {'K': '4.1'}), results: const []),
        throwsA(isA<StateError>()),
        reason: status,
      );
    }

    // Somebody else entered a value after this screen loaded the order.
    final order = await place('received');
    await db.recordLabResults(order: order.copyWith(testResults: {'K': '4.1'}), results: const []);
    await expectLater(
      db.recordLabResults(
        order: order.copyWith(testResults: {'K': '9.9'}),
        results: const [],
        basedOn: order.testResults,
      ),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('Somebody else'))),
    );
  });

  test('a lab shows its latest entry, not every one before it', () {
    final earlier = DateTime.utc(2026, 9, 29, 8);
    final later = DateTime.utc(2026, 9, 29, 10);
    final results = [
      result('k', reportedAt: earlier, flag: LabResultFlag.criticalHigh),
      result('na', reportedAt: earlier),
      result('k', reportedAt: later, flag: LabResultFlag.high),
      result('na', reportedAt: later),
      result('hb', actionId: 'another'),
    ];

    final latest = LabResult.latestFor('act1', results);
    expect(latest.map((r) => r.componentCode), ['k', 'na']);
    expect(latest.every((r) => r.reportedAt == later), isTrue);
    expect(latest.first.flag, LabResultFlag.high);
    expect(LabResult.latestFor('none', results), isEmpty);
  });

  group('every result is judged as the server judges it (20261221200003)', () {
    test('a number is read as the bench types it', () {
      expect(LabNumber.parse('4.5'), 4.5);
      expect(LabNumber.parse('4,5'), 4.5, reason: 'a decimal comma');
      expect(LabNumber.parse('-3'), -3);
      expect(LabNumber.parse('<0.5'), 0.5, reason: 'the bound is judged');
      expect(LabNumber.parse('>500'), 500);
      expect(LabNumber.parse(' ≥ 12 '), 12);
      expect(LabNumber.parse('6.8 H'), isNull);
      expect(LabNumber.parse('4..5'), isNull);
      expect(LabNumber.accepts(''), isTrue);
      expect(LabNumber.accepts('N/A'), isTrue);
      expect(LabNumber.accepts('six'), isFalse);
    });

    const rdt = LabTestComponent(
      id: 'c-rdt',
      labTestId: 't-rdt',
      code: 'rdt',
      name: 'Malaria RDT',
      resultType: LabResultTypes.select,
      options: ['Negative', 'P. falciparum', 'Pan-species (non-falciparum)', 'Invalid'],
      abnormalOptions: ['Pan-species (non-falciparum)'],
      criticalOptions: ['P. falciparum'],
    );
    const glucose = LabTestComponent(
      id: 'c-glu',
      labTestId: 't-glu',
      code: 'glu',
      name: 'Glucose',
      refRangeLow: 70,
      refRangeHigh: 140,
      criticalHigh: 400,
    );

    test('an answer is flagged by the component\'s lists, a bound by its range', () {
      expect(rdt.flagFor('P. falciparum'), LabResultFlag.criticalHigh);
      expect(rdt.flagFor(' p. FALCIPARUM '), LabResultFlag.criticalHigh);
      expect(rdt.flagFor('Pan-species (non-falciparum)'), LabResultFlag.abnormal);
      expect(rdt.flagFor('Negative'), LabResultFlag.normal);
      expect(rdt.flagFor('Invalid'), LabResultFlag.normal);
      expect(glucose.flagFor('>500'), LabResultFlag.criticalHigh);
      expect(glucose.flagFor('95'), LabResultFlag.normal);
    });

    test('a critical answer reads "Critical", neither high nor low', () {
      final answer = result('rdt').copyWith(textValue: 'P. falciparum', flag: LabResultFlag.criticalHigh);
      expect(answer.flagLabel, 'Critical');
      expect(answer.flagArrow, '! ');
      final number = result('k').copyWith(numericValue: 6.9, flag: LabResultFlag.criticalHigh);
      expect(number.flagLabel, LabResultFlag.criticalHigh.label);
      expect(number.flagArrow, '↑ ');
    });

    test('the answer lists are kept with the catalog', () {
      final back = LabTestComponent.fromMap(rdt.toMap());
      expect(back.abnormalOptions, rdt.abnormalOptions);
      expect(back.criticalOptions, rdt.criticalOptions);
    });

    test('the mock takes no flag from the screen, and judges answers', () async {
      final db = MockDatabaseService();
      await db.saveLabTest(const LabTest(id: 't-rdt', code: 'RDT', name: 'Malaria RDT', category: 'Parasitology', components: [rdt]));
      final id = await db.addLabRequest(LabActionOrder(
        id: '',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        createdAt: DateTime.utc(2026, 9, 29, 7),
        updatedAt: DateTime.utc(2026, 9, 29, 7),
        status: 'received',
        tests: const ['RDT', 'Note'],
      ));
      final order = (await db.getLabRequestsForPatientStream('p1').first).single;
      final catalog = await db.getLabCatalog();
      final saved = catalog.firstWhere((t) => t.code == 'RDT').components.single;
      await db.recordLabResults(
        order: order.copyWith(testResults: {'RDT': 'P. falciparum', 'Note': 'seen'}),
        results: [
          result('rdt', actionId: id, componentId: saved.id).copyWith(textValue: 'P. falciparum'),
          // Sent as critical with nothing to judge it by: not taken.
          result('note', actionId: id, flag: LabResultFlag.criticalHigh).copyWith(textValue: 'seen'),
        ],
      );
      final rows = await db.getLabResultsForActionStream(id).first;
      final film = rows.singleWhere((r) => r.componentCode == 'rdt');
      expect(film.flag, LabResultFlag.criticalHigh);
      expect(film.awaitsSecondCheck, isTrue);
      expect(rows.singleWhere((r) => r.componentCode == 'note').flag, LabResultFlag.normal);
    });
  });
}
