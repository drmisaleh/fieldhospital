import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_link_resolver.dart';
import 'package:icrc_fieldhospital/ui/features/patient/models/lab_flowsheet_models.dart';

void main() {
  final now = DateTime(2026, 9, 30, 14, 0);

  LabResult createResult({
    required String id,
    required String code,
    required String name,
    double? numVal,
    String textVal = '',
    String? unit,
    double? low,
    double? high,
    LabResultFlag flag = LabResultFlag.normal,
    DateTime? reportedAt,
    String actionId = 'act1',
    String encounterId = 'enc1',
    bool isExternal = false,
    String? externalFacility,
    DateTime? externalCollectedAt,
  }) {
    return LabResult(
      id: id,
      actionId: actionId,
      patientId: 'pat1',
      encounterId: encounterId,
      componentCode: code,
      componentName: name,
      numericValue: numVal,
      textValue: textVal,
      unit: unit,
      refRangeLow: low,
      refRangeHigh: high,
      flag: flag,
      reportedAt: reportedAt ?? now,
      createdAt: reportedAt ?? now,
      isExternal: isExternal,
      externalFacility: externalFacility,
      externalCollectedAt: externalCollectedAt,
    );
  }

  group('LabFlowsheetMatrix', () {
    test('groups results into columns by collection/reported timestamp (newest first)', () {
      final t1 = now.subtract(const Duration(hours: 12));
      final t2 = now.subtract(const Duration(hours: 2));

      final results = [
        createResult(id: 'r1', code: 'na', name: 'Sodium', numVal: 138, reportedAt: t1),
        createResult(id: 'r2', code: 'k', name: 'Potassium', numVal: 4.5, reportedAt: t1),
        createResult(id: 'r3', code: 'na', name: 'Sodium', numVal: 140, reportedAt: t2, actionId: 'act2'),
        createResult(id: 'r4', code: 'k', name: 'Potassium', numVal: 5.8, flag: LabResultFlag.high, reportedAt: t2, actionId: 'act2'),
      ];

      final matrix = LabFlowsheetMatrix.build(
        allResults: results,
        now: now,
      );

      expect(matrix.columns.length, 2);
      // Newest first
      expect(matrix.columns[0].timestamp, t2);
      expect(matrix.columns[1].timestamp, t1);

      // Verify panels
      expect(matrix.panels, isNotEmpty);
      final electrolytesPanel = matrix.panels.firstWhere((p) => p.category.contains('electrolytes') || p.category.contains('chemistry'));
      final potRow = electrolytesPanel.rows.firstWhere((r) => r.componentCode == 'k');
      expect(potRow.hasAnyAbnormal, isTrue);
      expect(potRow.cells[matrix.columns[0]]?.displayValue, '5.8');
      expect(potRow.cells[matrix.columns[1]]?.displayValue, '4.5');
    });

    test('one order saved three times is one column of its latest values', () {
      final first = now.subtract(const Duration(hours: 3));
      final second = now.subtract(const Duration(hours: 2));
      final third = now.subtract(const Duration(hours: 1));

      final results = [
        // The first save: sodium and potassium.
        createResult(id: 'r1', code: 'na', name: 'Sodium', numVal: 138, reportedAt: first),
        createResult(id: 'r2', code: 'k', name: 'Potassium', numVal: 4.5, reportedAt: first),
        // More results: everything entered so far is saved again.
        createResult(id: 'r3', code: 'na', name: 'Sodium', numVal: 138, reportedAt: second),
        createResult(id: 'r4', code: 'k', name: 'Potassium', numVal: 4.5, reportedAt: second),
        createResult(id: 'r5', code: 'cl', name: 'Chloride', numVal: 101, reportedAt: second),
        // A correction of the potassium.
        createResult(id: 'r6', code: 'k', name: 'Potassium', numVal: 5.8, flag: LabResultFlag.high, reportedAt: third),
      ];

      final matrix = LabFlowsheetMatrix.build(allResults: results, now: now);

      expect(matrix.columns, hasLength(1));
      // The column stays where the order first reported.
      expect(matrix.columns.single.timestamp, first);
      final rows = {
        for (final r in matrix.panels.expand((p) => p.rows)) r.componentCode: r,
      };
      final col = matrix.columns.single;
      expect(rows['na']!.cells[col]!.displayValue, '138');
      expect(rows['k']!.cells[col]!.displayValue, '5.8');
      expect(rows['cl']!.cells[col]!.displayValue, '101');
      // A trend has one point per order, not one per save.
      expect(rows['k']!.numericResultsChronological, hasLength(1));

      // The corrected potassium is amended, and says what it was; sodium
      // saved again unchanged, and chloride first entered later, are not.
      expect(rows['k']!.cells[col]!.isAmended, isTrue);
      expect(rows['k']!.cells[col]!.earlier.map((r) => r.numericValue), [4.5]);
      expect(rows['na']!.cells[col]!.isAmended, isFalse);
      expect(rows['cl']!.cells[col]!.isAmended, isFalse);
    });

    test('an amended value lists each value it replaced once, newest first', () {
      final results = [
        createResult(id: 'r1', code: 'k', name: 'Potassium', numVal: 4.5, reportedAt: now.subtract(const Duration(hours: 4))),
        createResult(id: 'r2', code: 'k', name: 'Potassium', numVal: 4.5, reportedAt: now.subtract(const Duration(hours: 3))),
        createResult(id: 'r3', code: 'k', name: 'Potassium', numVal: 6.1, reportedAt: now.subtract(const Duration(hours: 2))),
        createResult(id: 'r4', code: 'k', name: 'Potassium', numVal: 5.8, reportedAt: now.subtract(const Duration(hours: 1))),
        createResult(id: 'r5', code: 'k', name: 'Potassium', numVal: 5.8, reportedAt: now),
      ];
      final matrix = LabFlowsheetMatrix.build(allResults: results, now: now);
      final cell = matrix.panels.expand((p) => p.rows).single.cells[matrix.columns.single]!;
      expect(cell.displayValue, '5.8');
      expect(cell.earlier.map((r) => r.id), ['r3', 'r1']);
    });

    test('latestPerOrder keeps each order\'s latest value, and every unordered one', () {
      final early = now.subtract(const Duration(hours: 2));
      final results = [
        createResult(id: 'a1', code: 'k', name: 'Potassium', numVal: 4.5, reportedAt: early),
        createResult(id: 'a2', code: 'k', name: 'Potassium', numVal: 5.8, reportedAt: now),
        createResult(id: 'b1', code: 'k', name: 'Potassium', numVal: 4.1, reportedAt: early, actionId: 'act2'),
        createResult(id: 'u1', code: 'k', name: 'Potassium', numVal: 3.9, reportedAt: early, actionId: ''),
        createResult(id: 'u2', code: 'k', name: 'Potassium', numVal: 4.0, reportedAt: now, actionId: ''),
      ];
      expect(
        LabResult.latestPerOrder(results).map((r) => r.id).toSet(),
        {'a2', 'b1', 'u1', 'u2'},
      );
    });

    test('a result on no order is never amended', () {
      final first = createResult(id: 'u1', code: 'k', name: 'Potassium', numVal: 4.5,
          reportedAt: now.subtract(const Duration(hours: 1)), actionId: '');
      final second = createResult(id: 'u2', code: 'k', name: 'Potassium', numVal: 5.8, actionId: '');
      expect(LabResult.replacedBy(second, [first, second]), isEmpty);
    });

    test('abnormalOnly filters out rows with only normal values', () {
      final results = [
        createResult(id: 'r1', code: 'na', name: 'Sodium', numVal: 140, flag: LabResultFlag.normal),
        createResult(id: 'r2', code: 'k', name: 'Potassium', numVal: 6.5, flag: LabResultFlag.criticalHigh),
      ];

      final normalMatrix = LabFlowsheetMatrix.build(
        allResults: results,
        abnormalOnly: false,
        now: now,
      );
      final allRows = normalMatrix.panels.expand((p) => p.rows).toList();
      expect(allRows.any((r) => r.componentCode == 'na'), isTrue);
      expect(allRows.any((r) => r.componentCode == 'k'), isTrue);

      final abnormalMatrix = LabFlowsheetMatrix.build(
        allResults: results,
        abnormalOnly: true,
        now: now,
      );
      final abnormalRows = abnormalMatrix.panels.expand((p) => p.rows).toList();
      expect(abnormalRows.any((r) => r.componentCode == 'na'), isFalse);
      expect(abnormalRows.any((r) => r.componentCode == 'k'), isTrue);
    });

    test('timeRange filters out results older than duration', () {
      final tRecent = now.subtract(const Duration(hours: 4));
      final tOld = now.subtract(const Duration(hours: 36));

      final results = [
        createResult(id: 'r1', code: 'hb', name: 'Hemoglobin', numVal: 13.5, reportedAt: tRecent),
        createResult(id: 'r2', code: 'hb', name: 'Hemoglobin', numVal: 12.0, reportedAt: tOld, actionId: 'act2'),
      ];

      final matrix24h = LabFlowsheetMatrix.build(
        allResults: results,
        timeRange: LabFlowsheetTimeRange.h24,
        now: now,
      );
      expect(matrix24h.columns.length, 1);
      expect(matrix24h.columns.first.timestamp, tRecent);

      final matrixAll = LabFlowsheetMatrix.build(
        allResults: results,
        timeRange: LabFlowsheetTimeRange.all,
        now: now,
      );
      expect(matrixAll.columns.length, 2);
    });

    test('searchQuery filters components by name or code', () {
      final results = [
        createResult(id: 'r1', code: 'hb', name: 'Hemoglobin', numVal: 13.5),
        createResult(id: 'r2', code: 'plt', name: 'Platelets', numVal: 250),
        createResult(id: 'r3', code: 'creat', name: 'Creatinine', numVal: 1.1),
      ];

      final matrix = LabFlowsheetMatrix.build(
        allResults: results,
        searchQuery: 'Plate',
        now: now,
      );
      final rows = matrix.panels.expand((p) => p.rows).toList();
      expect(rows.length, 1);
      expect(rows.first.componentCode, 'plt');
    });

    test('marks the columns of orders from another encounter', () {
      final results = [
        createResult(id: 'r1', code: 'hb', name: 'Hemoglobin', numVal: 12.0,
            reportedAt: now.subtract(const Duration(days: 40)), actionId: 'old', encounterId: 'enc-er'),
        createResult(id: 'r2', code: 'hb', name: 'Hemoglobin', numVal: 13.5,
            reportedAt: now.subtract(const Duration(hours: 2)), actionId: 'new'),
        // A result that names no encounter is never said to be another's.
        createResult(id: 'r3', code: 'hb', name: 'Hemoglobin', numVal: 13.1,
            reportedAt: now.subtract(const Duration(hours: 6)), actionId: 'legacy', encounterId: ''),
      ];

      final matrix = LabFlowsheetMatrix.build(
        allResults: results,
        currentEncounterId: 'enc1',
        now: now,
      );
      expect(
        {for (final c in matrix.columns) c.actionId: c.isOtherEncounter},
        {'new': false, 'legacy': false, 'old': true},
      );
      expect(matrix.columns.last.encounterId, 'enc-er');

      // Opened from no encounter, nothing is marked.
      final unscoped = LabFlowsheetMatrix.build(allResults: results, now: now);
      expect(unscoped.columns.any((c) => c.isOtherEncounter), isFalse);
    });

    test('a result on no order joins no column of another encounter', () {
      final at = now.subtract(const Duration(hours: 1));
      final results = [
        createResult(id: 'u1', code: 'na', name: 'Sodium', numVal: 140, reportedAt: at, actionId: ''),
        createResult(id: 'u2', code: 'k', name: 'Potassium', numVal: 4.1, reportedAt: at, actionId: '', encounterId: 'enc-er'),
      ];
      final matrix = LabFlowsheetMatrix.build(
        allResults: results,
        currentEncounterId: 'enc1',
        now: now,
      );
      expect(matrix.columns, hasLength(2));
      final rows = {
        for (final r in matrix.panels.expand((p) => p.rows)) r.componentCode: r,
      };
      final other = matrix.columns.firstWhere((c) => c.isOtherEncounter);
      final own = matrix.columns.firstWhere((c) => !c.isOtherEncounter);
      expect(rows['k']!.cells[other]!.displayValue, '4.1');
      expect(rows['k']!.cells[own]!.hasValue, isFalse);
      expect(rows['na']!.cells[own]!.displayValue, '140');
      expect(rows['na']!.cells[other]!.hasValue, isFalse);
    });

    test('marks external lab results and columns with isExternal and externalFacility', () {
      final t1 = now.subtract(const Duration(hours: 5));
      final collected = now.subtract(const Duration(hours: 8));

      final results = [
        createResult(
          id: 'r1',
          code: 'hb',
          name: 'Hemoglobin',
          numVal: 10.5,
          reportedAt: t1,
          isExternal: true,
          externalFacility: 'Regional General Hospital',
          externalCollectedAt: collected,
        ),
      ];

      final matrix = LabFlowsheetMatrix.build(
        allResults: results,
        now: now,
      );

      expect(matrix.columns.length, 1);
      expect(matrix.columns[0].isExternal, isTrue);
      expect(matrix.columns[0].timestamp, collected);

      final row = matrix.panels.first.rows.first;
      final cell = row.cells.values.first;
      expect(cell, isNotNull);
      expect(cell.isExternal, isTrue);
      expect(cell.result?.externalFacility, 'Regional General Hospital');
    });
  });

  group('Fishbone Shorthand & SmartLinks', () {
    test('renders BMP Fishbone with standard clinical shorthand and abnormal markers', () {
      final labs = [
        createResult(id: '1', code: 'na', name: 'Sodium', numVal: 138),
        createResult(id: '2', code: 'cl', name: 'Chloride', numVal: 102),
        createResult(id: '3', code: 'bun', name: 'BUN', numVal: 34, flag: LabResultFlag.high),
        createResult(id: '4', code: 'k', name: 'Potassium', numVal: 5.8, flag: LabResultFlag.criticalHigh),
        createResult(id: '5', code: 'hco3', name: 'Bicarbonate', numVal: 21, flag: LabResultFlag.low),
        createResult(id: '6', code: 'creatinine', name: 'Creatinine', numVal: 1.9, flag: LabResultFlag.high),
        createResult(id: '7', code: 'glucose', name: 'Glucose', numVal: 185, flag: LabResultFlag.high),
      ];

      final context = SmartLinkContext(
        recentLabs: labs,
        now: now,
      );

      final resolved = SmartLinkResolver.resolve('@BMP_FISHBONE@', context);

      expect(resolved, contains('BMP Fishbone'));
      expect(resolved, contains('138'));
      expect(resolved, contains('102'));
      expect(resolved, contains('34*')); // high
      expect(resolved, contains('5.8!!')); // critical high
      expect(resolved, contains('21*'));
      expect(resolved, contains('1.9*'));
      expect(resolved, contains('185*'));
    });

    test('renders CBC Fishbone with WBC, Hgb, Hct, and Plt', () {
      final labs = [
        createResult(id: '1', code: 'wbc', name: 'WBC', numVal: 7.4),
        createResult(id: '2', code: 'hb', name: 'Hemoglobin', numVal: 12.1),
        createResult(id: '3', code: 'hct', name: 'Hematocrit', numVal: 36.2),
        createResult(id: '4', code: 'plt', name: 'Platelets', numVal: 240),
      ];

      final context = SmartLinkContext(
        recentLabs: labs,
        now: now,
      );

      final resolved = SmartLinkResolver.resolve('@CBC_FISHBONE@', context);

      expect(resolved, contains('CBC Fishbone'));
      expect(resolved, contains('7.4'));
      expect(resolved, contains('12.1'));
      expect(resolved, contains('36.2'));
      expect(resolved, contains('240'));
    });
  });
}
