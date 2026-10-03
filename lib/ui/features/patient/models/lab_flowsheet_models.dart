import 'package:intl/intl.dart';

import '../../../../data/models/lab_models.dart';

/// Predefined time ranges for filtering the lab flowsheet matrix.
enum LabFlowsheetTimeRange {
  h24('24 Hours', Duration(hours: 24)),
  h48('48 Hours', Duration(hours: 48)),
  d7('7 Days', Duration(days: 7)),
  admission('Admission', null),
  all('All Time', null);

  final String label;
  final Duration? duration;

  const LabFlowsheetTimeRange(this.label, this.duration);
}

/// A timestamp column in the flowsheet matrix.
class LabFlowsheetColumn {
  final DateTime timestamp;
  final String? actionId;
  final bool isExternal;
  final String? externalFacility;

  /// The encounter the order belongs to; null when the results do not say.
  final String? encounterId;

  /// Whether the order belongs to an encounter other than the one the
  /// flowsheet is opened from: the flowsheet shows every result the patient
  /// has, and a value from an earlier visit must not read as this one's.
  final bool isOtherEncounter;

  LabFlowsheetColumn({
    required this.timestamp,
    this.actionId,
    this.isExternal = false,
    this.externalFacility,
    this.encounterId,
    this.isOtherEncounter = false,
  });

  String get formattedDateTime => DateFormat('d MMM HH:mm').format(timestamp);
  String get formattedDate => DateFormat('d MMM').format(timestamp);
  String get formattedTime => DateFormat('HH:mm').format(timestamp);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LabFlowsheetColumn &&
          runtimeType == other.runtimeType &&
          timestamp.difference(other.timestamp).abs().inMinutes < 2 &&
          (actionId == null || other.actionId == null || actionId == other.actionId) &&
          isExternal == other.isExternal &&
          encounterId == other.encounterId;

  @override
  int get hashCode =>
      timestamp.year ^
      timestamp.month ^
      timestamp.day ^
      timestamp.hour ^
      (timestamp.minute ~/ 2) ^
      isExternal.hashCode;
}

/// An individual cell containing a result for a specific component and column.
class LabFlowsheetCell {
  final LabResult? result;

  /// The values this one replaced on the same order, newest first: one
  /// entry per value, not per save, so saving the same value again is no
  /// amendment. Empty when the result was never changed.
  final List<LabResult> earlier;

  const LabFlowsheetCell({this.result, this.earlier = const []});

  bool get hasValue => result != null;

  /// Whether the value shown replaced a different one: a correction, or a
  /// preliminary value the bench changed.
  bool get isAmended => earlier.isNotEmpty;
  LabResultFlag get flag => result?.flag ?? LabResultFlag.normal;
  bool get isAbnormal => flag.isAbnormal;
  bool get isCritical => flag.isCritical;
  bool get isExternal => result?.isExternal ?? false;
  String? get externalFacility => result?.externalFacility;
  DateTime? get externalCollectedAt => result?.externalCollectedAt;

  String get displayValue {
    if (result == null) return '—';
    if (result!.numericValue != null) {
      final v = result!.numericValue!;
      return v.truncateToDouble() == v ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
    }
    return result!.textValue.trim().isEmpty ? '—' : result!.textValue;
  }
}

/// A row representing an analyte / component across time columns.
class LabFlowsheetRow {
  final String componentCode;
  final String componentName;
  final String? unit;
  final double? refRangeLow;
  final double? refRangeHigh;
  final String? refRangeText;
  final Map<LabFlowsheetColumn, LabFlowsheetCell> cells;

  LabFlowsheetRow({
    required this.componentCode,
    required this.componentName,
    this.unit,
    this.refRangeLow,
    this.refRangeHigh,
    this.refRangeText,
    required this.cells,
  });

  bool get hasAnyAbnormal =>
      cells.values.any((c) => c.hasValue && c.isAbnormal);

  bool get hasAnyCritical =>
      cells.values.any((c) => c.hasValue && c.isCritical);

  String get displayRefRange {
    if (refRangeText != null && refRangeText!.isNotEmpty) {
      return refRangeText!;
    }
    if (refRangeLow != null && refRangeHigh != null) {
      return '$refRangeLow - $refRangeHigh';
    }
    if (refRangeLow != null) return '≥ $refRangeLow';
    if (refRangeHigh != null) return '≤ $refRangeHigh';
    return '—';
  }

  /// Extracts chronological numeric values for trend graphing.
  List<LabResult> get numericResultsChronological {
    final list = cells.values
        .map((c) => c.result)
        .whereType<LabResult>()
        .where((r) => r.numericValue != null)
        .toList();
    list.sort((a, b) => a.reportedAt.compareTo(b.reportedAt));
    return list;
  }
}

/// A category panel grouping multiple analyte rows (e.g. Hematology, Chemistry).
class LabFlowsheetPanel {
  final String category;
  final String title;
  final int sortOrder;
  final List<LabFlowsheetRow> rows;

  const LabFlowsheetPanel({
    required this.category,
    required this.title,
    required this.sortOrder,
    required this.rows,
  });

  bool get hasAbnormal => rows.any((r) => r.hasAnyAbnormal);
  bool get hasCritical => rows.any((r) => r.hasAnyCritical);

  int get abnormalCount =>
      rows.where((r) => r.hasAnyAbnormal).length;
}

/// The entire flowsheet matrix data model.
class LabFlowsheetMatrix {
  final List<LabFlowsheetColumn> columns;
  final List<LabFlowsheetPanel> panels;
  final int totalResultCount;

  const LabFlowsheetMatrix({
    required this.columns,
    required this.panels,
    required this.totalResultCount,
  });

  bool get isEmpty => panels.isEmpty || columns.isEmpty;

  /// Builds a 2D flowsheet matrix from raw [allResults].
  factory LabFlowsheetMatrix.build({
    required List<LabResult> allResults,
    LabFlowsheetTimeRange timeRange = LabFlowsheetTimeRange.all,
    bool abnormalOnly = false,
    String searchQuery = '',
    DateTime? admissionDate,
    String? currentEncounterId,
    DateTime? now,
  }) {
    if (allResults.isEmpty) {
      return const LabFlowsheetMatrix(columns: [], panels: [], totalResultCount: 0);
    }

    final currentTime = now ?? DateTime.now();

    // One order is one column. Saving an order again (a draft, more
    // results, a correction) adds rows beside the old ones, so each
    // component's latest value for the order stands. The column keeps the
    // time the order first reported, so a correction does not move it.
    final firstReported = <String, DateTime>{};
    for (final r in allResults) {
      if (r.actionId.isEmpty) continue;
      final effectiveTime = (r.isExternal && r.externalCollectedAt != null)
          ? r.externalCollectedAt!
          : r.reportedAt;
      final first = firstReported[r.actionId];
      if (first == null || effectiveTime.isBefore(first)) {
        firstReported[r.actionId] = effectiveTime;
      }
    }
    final current = LabResult.latestPerOrder(allResults);
    // Every save of each order's component, for what a value replaced.
    final saves = <String, List<LabResult>>{};
    for (final r in allResults) {
      if (r.actionId.isEmpty) continue;
      saves.putIfAbsent('${r.actionId}|${r.componentCode.toLowerCase()}', () => []).add(r);
    }
    List<LabResult> earlierThan(LabResult shown) => LabResult.replacedBy(
          shown,
          saves['${shown.actionId}|${shown.componentCode.toLowerCase()}'] ?? const [],
        );
    DateTime columnTime(LabResult r) {
      if (r.isExternal && r.externalCollectedAt != null) {
        return r.externalCollectedAt!;
      }
      return firstReported[r.actionId] ?? r.reportedAt;
    }

    // 1. Time range filtering
    final filteredByTime = current.where((r) {
      final at = columnTime(r);
      if (timeRange.duration != null) {
        final cutoff = currentTime.subtract(timeRange.duration!);
        return at.isAfter(cutoff);
      }
      if (timeRange == LabFlowsheetTimeRange.admission && admissionDate != null) {
        return at.isAfter(admissionDate) || at.isAtSameMomentAs(admissionDate);
      }
      return true;
    }).toList();

    if (filteredByTime.isEmpty) {
      return const LabFlowsheetMatrix(columns: [], panels: [], totalResultCount: 0);
    }

    // 2. Build unique columns (reverse chronological: newest first)
    final columnList = <LabFlowsheetColumn>[];
    // Sort all results newest first
    final sortedByTimeDesc = [...filteredByTime]
      ..sort((a, b) => columnTime(b).compareTo(columnTime(a)));

    for (final r in sortedByTimeDesc) {
      final encounterId = r.encounterId.isNotEmpty ? r.encounterId : null;
      final col = LabFlowsheetColumn(
        timestamp: columnTime(r),
        actionId: r.actionId.isNotEmpty ? r.actionId : null,
        isExternal: r.isExternal,
        externalFacility: r.externalFacility,
        encounterId: encounterId,
        isOtherEncounter: encounterId != null &&
            currentEncounterId != null &&
            currentEncounterId.isNotEmpty &&
            encounterId != currentEncounterId,
      );
      if (!columnList.contains(col)) {
        columnList.add(col);
      }
    }

    // 3. Search query filter
    final cleanQuery = searchQuery.trim().toLowerCase();
    final resultsToUse = cleanQuery.isEmpty
        ? filteredByTime
        : filteredByTime.where((r) {
            return r.componentName.toLowerCase().contains(cleanQuery) ||
                r.componentCode.toLowerCase().contains(cleanQuery);
          }).toList();

    // 4. Group results by component code
    final componentMap = <String, List<LabResult>>{};
    for (final r in resultsToUse) {
      final key = r.componentCode.toLowerCase();
      componentMap.putIfAbsent(key, () => []).add(r);
    }

    // Build catalog lookup for categories, units, reference ranges, and sort orders
    final catalogComponents = <String, ({LabTest test, LabTestComponent component})>{};
    for (final test in BuiltInLabCatalog.standard) {
      for (final comp in test.components) {
        catalogComponents[comp.code.toLowerCase()] = (test: test, component: comp);
      }
    }

    // Category sorting order
    const categorySortOrder = {
      'hematology': 10,
      'electrolytes': 20,
      'chemistry': 30,
      'coagulation': 40,
      'blood gas': 50,
      'urinalysis': 60,
      'microbiology': 70,
      'other': 99,
    };

    final panelBuckets = <String, List<LabFlowsheetRow>>{};
    final panelTitles = <String, String>{};
    final panelOrders = <String, int>{};

    for (final entry in componentMap.entries) {
      final code = entry.key;
      final results = entry.value;
      final catalogMatch = catalogComponents[code];

      final componentName = catalogMatch?.component.name ??
          results.first.componentName.ifEmpty(code.toUpperCase());
      final unit = catalogMatch?.component.unit ?? results.first.unit;
      final refRangeLow =
          catalogMatch?.component.refRangeLow ?? results.first.refRangeLow;
      final refRangeHigh =
          catalogMatch?.component.refRangeHigh ?? results.first.refRangeHigh;
      final refRangeText =
          catalogMatch?.component.refRangeText ?? results.first.refRangeText;

      final category = catalogMatch?.test.category.toLowerCase() ?? 'other';
      final categoryTitle = catalogMatch?.test.category ?? 'Other Analytes';

      panelTitles[category] = categoryTitle;
      panelOrders[category] = catalogMatch?.test.sortOrder ??
          (categorySortOrder[category] ?? 99);

      // Populate cells for every column
      final rowCells = <LabFlowsheetColumn, LabFlowsheetCell>{};
      for (final col in columnList) {
        // Find result matching this column
        final matching = results.where((r) {
          if (col.actionId != null && r.actionId.isNotEmpty) {
            return r.actionId == col.actionId;
          }
          // A result on no order joins the column drawn at its time, but
          // never one of another encounter.
          final encounterId = r.encounterId.isNotEmpty ? r.encounterId : null;
          return encounterId == col.encounterId &&
              columnTime(r).difference(col.timestamp).abs().inMinutes < 5;
        }).firstOrNull;

        rowCells[col] = LabFlowsheetCell(
          result: matching,
          earlier: matching == null ? const [] : earlierThan(matching),
        );
      }

      final row = LabFlowsheetRow(
        componentCode: code,
        componentName: componentName,
        unit: unit,
        refRangeLow: refRangeLow,
        refRangeHigh: refRangeHigh,
        refRangeText: refRangeText,
        cells: rowCells,
      );

      // If abnormalOnly is enabled, filter out rows that have NO abnormal values in the matrix
      if (abnormalOnly && !row.hasAnyAbnormal) {
        continue;
      }

      panelBuckets.putIfAbsent(category, () => []).add(row);
    }

    // Sort rows within each panel according to catalog component sortOrder
    final panels = <LabFlowsheetPanel>[];
    for (final catEntry in panelBuckets.entries) {
      final category = catEntry.key;
      final rows = catEntry.value;

      rows.sort((a, b) {
        final aComp = catalogComponents[a.componentCode]?.component.sortOrder ?? 999;
        final bComp = catalogComponents[b.componentCode]?.component.sortOrder ?? 999;
        final cmp = aComp.compareTo(bComp);
        return cmp != 0 ? cmp : a.componentName.compareTo(b.componentName);
      });

      panels.add(LabFlowsheetPanel(
        category: category,
        title: panelTitles[category] ?? category.toUpperCase(),
        sortOrder: panelOrders[category] ?? 99,
        rows: rows,
      ));
    }

    panels.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    return LabFlowsheetMatrix(
      columns: columnList,
      panels: panels,
      totalResultCount: filteredByTime.length,
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => trim().isEmpty ? fallback : this;
}
