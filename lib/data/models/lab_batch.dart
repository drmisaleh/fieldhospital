import 'clinical_action_models.dart';
import 'lab_models.dart';
import 'lab_worklist.dart';
import 'patient.dart';

// Entering a run of results at once.
//
// The portal opens one request at a time: tap, fill a form, save, go back,
// tap the next. A bench runs twenty CBCs together on an analyser and gets
// twenty results at once, so the technician makes twenty round trips for one
// run of work - and does it when the laboratory is busiest, which is the
// whole reason the run was batched.
//
// The stage a specimen has reached is shown but never enforced. A laboratory
// that does not use the collected and sent steps would otherwise find batch
// entry empty, and the technician holding the tube should not be told they
// cannot record a result because nobody pressed a button.

/// One patient's line in a batch: their request, and what is already recorded
/// for this test.
class LabBatchRow {
  final LabWorklistItem item;
  final String test;

  const LabBatchRow({required this.item, required this.test});

  String get patientName => item.patientName;
  LabSpecimenStage get stage => item.stage;

  /// What has already been entered for this test, if anything. A batch that
  /// re-runs a test shows the previous value rather than hiding it.
  String? get existing {
    final value = item.request.testResults[test];
    return (value == null || value.trim().isEmpty) ? null : value;
  }

  /// The previous values by parameter code, read back from [existing].
  Map<String, String> existingByCode(LabTest catalogTest) =>
      catalogTest.parseSummaryLine(existing ?? '');
}

class LabBatch {
  LabBatch._();

  /// Every test with outstanding requests, and the requests awaiting it,
  /// commonest first - the bench picks the biggest run.
  ///
  /// Within a test, the same order the worklist uses: priority, then the
  /// longest wait, so a STAT sample does not sit at the bottom of a batch.
  static Map<String, List<LabBatchRow>> pendingByTest(
    Iterable<LabWorklistItem> items,
  ) {
    final byTest = <String, List<LabBatchRow>>{};
    for (final item in items) {
      // A refused specimen has no result to enter until it is redrawn, nor
      // one never recorded as drawn or received (record_lab_results
      // refuses it, 20261221200008).
      if (item.isCompleted || item.isRejected || item.stage == LabSpecimenStage.requested) continue;
      for (final test in item.request.tests) {
        final name = test.trim();
        // A grouping is a determination from its specimen, checked against
        // any earlier one (record_blood_group); it is entered in the lab
        // form, which makes that check, never as a line of a batch.
        if (name.isEmpty || LabTest.isBloodGroupTest(name)) continue;
        byTest
            .putIfAbsent(name, () => [])
            .add(LabBatchRow(item: item, test: name));
      }
    }
    final ordered = byTest.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.length.compareTo(a.value.length);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    return {for (final e in ordered) e.key: e.value};
  }

  /// Whether every test on [order] now has a final value; see
  /// [LabActionOrder.readyToComplete], which the lab form uses too.
  static bool hasEveryResult(LabActionOrder order) => order.readyToComplete;

  /// [order] with [value] recorded against [test].
  ///
  /// A request may carry several tests and a batch fills one of them, so the
  /// request is only completed once the last one is in. Filling the last test
  /// of a request closes it; filling one of three leaves it on the worklist
  /// with the others still outstanding.
  static LabActionOrder withResult(
    LabActionOrder order,
    String test,
    String value, {
    DateTime? now,
    bool incomplete = false,
  }) {
    final at = now ?? DateTime.now();
    final trimmed = value.trim();
    final results = Map<String, String>.from(order.testResults);
    if (trimmed.isEmpty) {
      results.remove(test.trim());
    } else {
      results[test.trim()] = trimmed;
    }
    // A value entered here is final: batch entry has no preliminary. It may
    // be a panel begun and not finished, which keeps the order open.
    final updated = order.copyWith(
      testResults: results,
      updatedAt: at,
      preliminaryTests: [
        for (final t in order.preliminaryTests)
          if (t != test.trim()) t,
      ],
      incompleteTests: [
        for (final t in order.incompleteTests)
          if (t != test.trim()) t,
        if (incomplete && trimmed.isNotEmpty) test.trim(),
      ],
    );
    return hasEveryResult(updated)
        ? updated.copyWith(status: 'completed', completedAt: at)
        : updated;
  }

  /// [entries] applied to the requests they belong to, one updated request
  /// per request touched - a request appearing twice in a batch, because it
  /// asked for two of the tests being run, is updated once with both.
  ///
  /// Blank entries are skipped rather than written as empty results.
  ///
  /// The rows in [incomplete] are panels begun and not finished: their values
  /// go on the request, but they do not count as resulted.
  static List<LabActionOrder> apply(
    Map<LabBatchRow, String> entries, {
    DateTime? now,
    Set<LabBatchRow> incomplete = const {},
  }) {
    final at = now ?? DateTime.now();
    final byRequest = <String, LabActionOrder>{};
    for (final entry in entries.entries) {
      final value = entry.value.trim();
      if (value.isEmpty) continue;
      final id = entry.key.item.request.id;
      byRequest[id] = withResult(
        byRequest[id] ?? entry.key.item.request,
        entry.key.test,
        value,
        now: at,
        incomplete: incomplete.contains(entry.key),
      );
    }
    return byRequest.values.toList();
  }

  /// The catalog test a batch row's values are entered against, parameter
  /// by parameter; null when the row takes one plain value.
  static LabTest? parameterTestFor(String test, Iterable<LabTest> catalog) {
    final match = LabTest.forOrderedTest(test, catalog);
    return match != null && match.entersByParameter ? match : null;
  }

  /// [byParameter] as the one-line values [apply] takes: each row's
  /// parameters summarised as the lab form would, so the request's text
  /// reads the same whichever screen entered it. A row with nothing
  /// entered is an empty string, which [apply] skips.
  static Map<LabBatchRow, String> summaries(
    Map<LabBatchRow, Map<String, String>> byParameter,
    Iterable<LabTest> catalog,
  ) {
    return {
      for (final e in byParameter.entries)
        e.key: parameterTestFor(e.key.test, catalog)?.summaryLine(e.value) ?? '',
    };
  }

  /// [byParameter] as structured results, one per parameter entered, each
  /// flagged against the range that applies to the patient when [patients]
  /// knows them (age and sex), else the adult range. The server works the
  /// flag out again and keeps its own.
  static List<LabResult> parameterResults(
    Map<LabBatchRow, Map<String, String>> byParameter,
    Iterable<LabTest> catalog, {
    DateTime? now,
    Map<String, Patient> patients = const {},
  }) {
    final at = now ?? DateTime.now();
    final results = <LabResult>[];
    for (final entry in byParameter.entries) {
      final test = parameterTestFor(entry.key.test, catalog);
      if (test == null) continue;
      final request = entry.key.item.request;
      final patient = patients[request.patientId];
      final gender = patient?.gender.name;
      final ageDays = patient == null ? null : at.difference(patient.dateOfBirth).inDays;
      for (final c in test.components) {
        final value = (entry.value[c.code] ?? '').trim();
        if (value.isEmpty || LabNumber.isNotRun(value)) continue;
        final number = c.resultType == LabResultTypes.numeric ? LabNumber.parse(value) : null;
        final range = c.rangeFor(gender: gender, ageDays: ageDays);
        results.add(LabResult(
          id: '',
          actionId: request.id,
          patientId: request.patientId,
          encounterId: request.encounterId,
          componentId: c.id,
          componentCode: c.code,
          componentName: c.name,
          unit: c.unit,
          numericValue: number,
          textValue: value,
          refRangeLow: range.low,
          refRangeHigh: range.high,
          refRangeText: range.label == null ? c.displayRefRange : '${range.label}: ${range.displayRange}',
          flag: c.flagFor(value, gender: gender, ageDays: ageDays),
          reportedAt: at,
          createdAt: at,
        ));
      }
    }
    return results;
  }

  /// [entries] as structured results, one per value, each flagged against its
  /// test - what the lab form saves for a value entered on its own. Batch
  /// entry used to save only the request's text, so nothing it entered was
  /// ever flagged.
  ///
  /// A test the catalog gives a single component is saved as that component,
  /// flagged by its ranges; a test the catalog does not know is saved as
  /// itself, unflagged. A test with several parameters is entered through
  /// [parameterResults] instead, so it is skipped here.
  ///
  /// The patient's sex is not known here, so the flag is worked out on the
  /// standard range; the server works it out again, sex and all, and keeps
  /// its own (20261005100000).
  static List<LabResult> structuredResults(
    Map<LabBatchRow, String> entries,
    Iterable<LabTest> catalog, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final results = <LabResult>[];
    for (final entry in entries.entries) {
      final value = entry.value.trim();
      if (value.isEmpty || LabNumber.isNotRun(value)) continue;
      final test = entry.key.test;
      final components = LabTest.forOrderedTest(test, catalog)?.components ?? const [];
      if (components.length > 1) continue;
      final component = components.isEmpty ? null : components.single;
      final number = component == null || component.resultType == LabResultTypes.numeric
          ? LabNumber.parse(value)
          : null;
      final request = entry.key.item.request;
      results.add(LabResult(
        id: '',
        actionId: request.id,
        patientId: request.patientId,
        encounterId: request.encounterId,
        componentId: component?.id,
        componentCode: component?.code ?? test.toLowerCase().replaceAll(' ', '_'),
        componentName: component?.name ?? test,
        unit: component?.unit,
        numericValue: number,
        textValue: value,
        refRangeLow: component?.refRangeLow,
        refRangeHigh: component?.refRangeHigh,
        refRangeText: component?.displayRefRange,
        flag: component?.flagFor(value) ?? LabResultFlag.normal,
        reportedAt: at,
        createdAt: at,
      ));
    }
    return results;
  }
}
