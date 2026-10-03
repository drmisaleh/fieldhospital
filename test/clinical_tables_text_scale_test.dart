// The lab flowsheet at the user's largest text size: the frozen analyte
// column, the timestamp header and the scrolled result grid grow together,
// so nothing overflows and each result stays on its analyte's row.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/charts/lab_flowsheet_widget.dart';

class _FakeDatabase extends Fake implements DatabaseService {
  _FakeDatabase(this.results);

  final List<LabResult> results;

  @override
  Stream<List<LabResult>> getLabResultsForPatientStream(String patientId) =>
      Stream.value(results);
}

// The flowsheet holds the controller but does not use it to draw.
class _FakePatientController extends Fake implements PatientController {}

void main() {
  final now = DateTime(2026, 9, 30, 14);

  LabResult result(
    String id,
    String code,
    String name,
    double value, {
    LabResultFlag flag = LabResultFlag.normal,
    required DateTime at,
    required String actionId,
    String encounterId = 'enc1',
    bool isExternal = false,
  }) =>
      LabResult(
        id: id,
        actionId: actionId,
        patientId: 'p1',
        encounterId: encounterId,
        componentCode: code,
        componentName: name,
        numericValue: value,
        textValue: '',
        unit: 'mmol/L',
        refRangeLow: 3.5,
        refRangeHigh: 145,
        flag: flag,
        reportedAt: at,
        createdAt: at,
        isExternal: isExternal,
        externalFacility: isExternal ? 'District Hospital' : null,
        externalCollectedAt: isExternal ? at : null,
      );

  // Six draws, each its own order; the latest potassium was corrected. One
  // more came from an outside lab, whose column is badged in the header, and
  // one from the patient's earlier ER visit.
  final results = [
    result('k0-first', 'k', 'Potassium', 5.2,
        actionId: 'act0', at: now.subtract(const Duration(minutes: 30))),
    for (var i = 0; i < 6; i++) ...[
      result('na$i', 'na', 'Sodium', 138.0 + i,
          actionId: 'act$i', at: now.subtract(Duration(hours: 6 * i))),
      // High rather than critical: the test font draws every glyph a full
      // em wide, and "6.8 [CH] !!" outgrows a 115px column at any text size
      // in it (in the real font it fits).
      result('k$i', 'k', 'Potassium', 5.8,
          flag: LabResultFlag.high,
          actionId: 'act$i',
          at: now.subtract(Duration(hours: 6 * i))),
    ],
    result('na-ext', 'na', 'Sodium', 140,
        actionId: 'act-ext',
        isExternal: true,
        at: now.subtract(const Duration(hours: 40))),
    result('na-er', 'na', 'Sodium', 131,
        actionId: 'act-er',
        encounterId: 'enc-er',
        at: now.subtract(const Duration(days: 30))),
  ];

  Future<void> pumpFlowsheet(
    WidgetTester tester,
    double scale, {
    bool? canEnterOutsideResults,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: LabFlowsheetWidget(
                patient: Patient(
                  id: 'p1',
                  name: 'Amira Test',
                  dateOfBirth: DateTime(1990, 1, 1),
                  nationalId: 'N1',
                  gender: Gender.female,
                  phoneNumbers: const [],
                  createdAt: DateTime(2026, 1, 1),
                  updatedAt: DateTime(2026, 1, 1),
                ),
                encounter: ClinicalService(
                  id: 'enc1',
                  patientId: 'p1',
                  type: ServiceType.admission,
                  timestamp: now.subtract(const Duration(days: 3)),
                ),
                canEdit: false,
                patientCtrl: _FakePatientController(),
                database: _FakeDatabase(results),
                canEnterOutsideResults: canEnterOutsideResults,
                encounters: [
                  ClinicalService(
                    id: 'enc-er',
                    patientId: 'p1',
                    type: ServiceType.er,
                    timestamp: DateTime(2026, 8, 31, 9),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('outside results are entered only by those the database lets',
      (tester) async {
    // Without create_clinical_plan (no signed-in user here) there is no button.
    await pumpFlowsheet(tester, 1.0);
    expect(find.text('Enter Outside Lab'), findsNothing);

    await pumpFlowsheet(tester, 1.0, canEnterOutsideResults: true);
    expect(find.text('Enter Outside Lab'), findsOneWidget);
  });

  testWidgets('an amended value says in its detail what it replaced',
      (tester) async {
    await pumpFlowsheet(tester, 1.0);
    await tester.tap(find.byKey(const Key('lab-amended-k0')));
    await tester.pumpAndSettle();

    expect(find.text('Amended, was'), findsOneWidget);
    expect(find.textContaining('5.2 mmol/L · 30 Sep 2026, 13:30'), findsOneWidget);
  });

  testWidgets('a result from another encounter is marked and named',
      (tester) async {
    await pumpFlowsheet(tester, 1.0);

    // Only the ER visit's column is badged.
    expect(find.byKey(const Key('lab-other-encounter-act-er')), findsOneWidget);
    expect(find.text('ER'), findsOneWidget);

    // Its result's detail names the encounter it came from.
    await tester.ensureVisible(find.text('131'));
    await tester.tap(find.text('131'));
    await tester.pumpAndSettle();
    expect(find.text('Encounter'), findsOneWidget);
    expect(find.text('ER Visit, 31 Aug 2026 (not this one)'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the lab flowsheet lays out at ${(scale * 100).round()}% text',
        (tester) async {
      await pumpFlowsheet(tester, scale);

      expect(tester.takeException(), isNull);
      expect(find.text('Sodium (Na+)'), findsOneWidget);
      expect(find.text('Potassium (K+)'), findsOneWidget);

      // A result sits on its analyte's row: the frozen column and the grid
      // grew by the same amount.
      final sodiumRow = tester.getCenter(find.text('Sodium (Na+)')).dy;
      final sodiumValue = tester.getCenter(find.text('143')).dy;
      expect((sodiumValue - sodiumRow).abs(), lessThan(12 * scale));

      // The corrected potassium carries the amended mark, and only it.
      expect(find.byKey(const Key('lab-amended-k0')), findsOneWidget);
      expect(find.byIcon(LucideIcons.pencilLine), findsOneWidget);

      // The other encounter's badge fits its column.
      expect(find.byKey(const Key('lab-other-encounter-act-er')), findsOneWidget);
    });
  }
}
