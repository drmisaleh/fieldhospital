import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_batch_entry.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_bench_sheet_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_critical_callback_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_quick_result_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_reject_specimen_dialog.dart';

/// The laboratory's dialogs and batch entry at the largest text size the
/// app offers (200%) on a phone: nothing overflows. A RenderFlex overflow
/// is reported to the test as an exception.
const _catalog = [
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
  LabTest(
    id: 't-lft',
    code: 'LFT',
    name: 'Liver Function Test (LFT)',
    category: 'Chemistry',
    components: [
      LabTestComponent(id: 'c-alt', labTestId: 't-lft', code: 'alt', name: 'ALT (SGPT)', unit: 'U/L', refRangeLow: 7, refRangeHigh: 56, sortOrder: 1),
      LabTestComponent(id: 'c-alb', labTestId: 't-lft', code: 'alb', name: 'Albumin', unit: 'g/dL', refRangeLow: 3.5, refRangeHigh: 5.0, sortOrder: 2),
      LabTestComponent(
        id: 'c-q',
        labTestId: 't-lft',
        code: 'quality',
        name: 'Sample Quality',
        resultType: LabResultTypes.select,
        options: ['Acceptable', 'Haemolysed, unsuitable for potassium'],
        sortOrder: 3,
      ),
    ],
  ),
];

class _Db extends MockDatabaseService {
  @override
  Future<List<LabTest>> getLabCatalog({bool activeOnly = true}) async => _catalog;
}

LabActionOrder _request(String id, List<String> tests, {ActionPriority priority = ActionPriority.stat}) =>
    LabActionOrder(
      id: id,
      patientId: 'p_$id',
      encounterId: 'e_$id',
      planId: 'plan1',
      createdAt: DateTime(2026, 9, 29, 8),
      updatedAt: DateTime(2026, 9, 29, 8),
      status: 'received',
      priority: priority,
      tests: tests,
    );

List<LabWorklistItem> _items(List<LabActionOrder> requests) => LabWorklist.build(
      requests: requests,
      patientNames: {
        for (final r in requests) r.patientId: 'Fatima Abdulrahman Al-Hassan Mohammed ${r.id}',
      },
      encounters: [
        for (final r in requests)
          ClinicalService(
            id: r.encounterId,
            patientId: r.patientId,
            type: ServiceType.admission,
            timestamp: DateTime(2026, 9, 29, 7),
            icrcId: 'ICRC-2026-000123-${r.id}',
          ),
      ],
      now: DateTime(2026, 9, 29, 10),
    );

void main() {
  setUp(() => Get.put<DatabaseService>(_Db()));
  tearDown(Get.reset);

  Future<void> atLargeText(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      // As the app does it: one MediaQuery above every route, so dialogs
      // get the text size too.
      builder: (context, routes) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
        child: routes!,
      ),
      home: home,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openDialog(WidgetTester tester, Widget dialog) async {
    await atLargeText(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<bool>(context: context, builder: (_) => dialog),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byWidget(dialog), findsOneWidget);
  }

  testWidgets('quick result, for a single-value test and a rapid test', (tester) async {
    final item = _items([_request('q1', ['K', 'Malaria RDT'])]).single;
    await openDialog(tester, LabQuickResultDialog(order: item, catalog: _catalog));
    expect(tester.takeException(), isNull);
    // The catalog's name, with what was ordered under it.
    expect(find.text('Potassium'), findsOneWidget);
    expect(find.text('K'), findsOneWidget);
    await tester.ensureVisible(find.text('Positive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Positive'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('reject specimen', (tester) async {
    final item = _items([_request('r1', ['CBC', 'Blood culture', 'Urea and electrolytes'])]).single;
    await openDialog(tester, LabRejectSpecimenDialog(order: item));
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const Key('lab-reject-reason')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lab-reject-reason')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quantity not sufficient (QNS)').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<ButtonStyleButton>(find.byKey(const Key('lab-reject-submit'))).onPressed,
      isNotNull,
    );
  });

  testWidgets('critical call-back', (tester) async {
    final item = _items([_request('c1', ['K'])]).single;
    await openDialog(
      tester,
      LabCriticalCallbackDialog(order: item, criticalSummary: 'Potassium (K+) 6.8 mmol/L (critical high)'),
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<ButtonStyleButton>(find.byKey(const Key('lab-callback-save'))).onPressed,
      isNotNull,
    );
  });

  testWidgets('bench sheet with three orders', (tester) async {
    final items = _items([
      _request('b1', ['K']),
      _request('b2', ['CBC', 'Liver Function Test (LFT)', 'Urea and electrolytes'], priority: ActionPriority.routine),
      _request('b3', ['Malaria RDT'], priority: ActionPriority.urgent),
    ]);
    expect(items, hasLength(3));
    await openDialog(
      tester,
      LabBenchSheetDialog(items: items, date: DateTime(2026, 9, 29, 10), bench: LabBenchCategory.all),
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('lab-bench-sheet-print')), findsOneWidget);
  });

  Future<void> batch(WidgetTester tester, String test, String choice) async {
    final requests = [_request('r1', [test]), _request('r2', [test])];
    await atLargeText(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: LabBatchEntry(items: _items(requests), onSaid: (_, {isError = false}) {}),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('lab-batch-test')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(choice).last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lab-batch-row-r1')), findsOneWidget);
    expect(find.byKey(const Key('lab-batch-row-r2')), findsOneWidget);
  }

  testWidgets('batch entry, one value per row', (tester) async {
    await batch(tester, 'K', 'Potassium — 2 awaiting');
    expect(tester.takeException(), isNull);
  });

  testWidgets('batch entry, a field per parameter on each row', (tester) async {
    await batch(tester, 'LFT', 'Liver Function Test (LFT) — 2 awaiting');
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const Key('lab-batch-value-r1-quality')));
    await tester.tap(find.byKey(const Key('lab-batch-value-r1-quality')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Haemolysed, unsuitable for potassium').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
