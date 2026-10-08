// The lab form gives every catalog test one field per parameter, not only
// the blood count and the electrolytes. Before this an LFT was a single
// free-text line: nothing structured was saved, so nothing was flagged.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/lab/views/lab_form_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

const lft = LabTest(
  id: 'lt_lft',
  code: 'LFT',
  name: 'Liver Function Test (LFT)',
  category: LabTestCategories.chemistry,
  specimenType: 'Serum',
  components: [
    LabTestComponent(
      id: 'c_alt', labTestId: 'lt_lft', code: 'alt', name: 'ALT (SGPT)', unit: 'U/L',
      refRangeLow: 7, refRangeHigh: 56, criticalHigh: 1000, decimalPlaces: 0, sortOrder: 1,
      ranges: [
        LabReferenceRange(id: 'r1', componentId: 'c_alt', label: 'Child (1–12 y)', minAgeDays: 365, maxAgeDays: 4380, low: 10, high: 120),
        LabReferenceRange(id: 'r2', componentId: 'c_alt', label: 'Adolescent female', minAgeDays: 4380, maxAgeDays: 6570, sex: 'female', low: 10, high: 30, criticalHigh: 500),
      ],
    ),
    LabTestComponent(id: 'c_alb', labTestId: 'lt_lft', code: 'alb', name: 'Albumin', unit: 'g/dL', refRangeLow: 3.5, refRangeHigh: 5.0, criticalLow: 1.5, sortOrder: 2),
    LabTestComponent(id: 'c_hem', labTestId: 'lt_lft', code: 'haemolysed', name: 'Sample Quality', resultType: LabResultTypes.select, options: ['Acceptable', 'Haemolysed', 'Lipaemic'], refRangeText: 'Acceptable', sortOrder: 3),
  ],
);

const ckmb = LabTest(id: 'lt_ckmb', code: 'CKMB', name: 'CK-MB', category: LabTestCategories.cardiacMarkers);
const ck = LabTest(id: 'lt_ck', code: 'CK', name: 'Creatine Kinase (CK Total)', category: LabTestCategories.chemistry);
const gluc = LabTest(id: 'lt_gluc', code: 'GLUC', name: 'Random Blood Sugar (RBS)', category: LabTestCategories.chemistry);
const glucPoc = LabTest(id: 'lt_glucpoc', code: 'GLUC_POC', name: 'Capillary Glucose (Glucometer)', category: LabTestCategories.bloodGas);

void main() {
  group('an ordered test finds its catalog entry', () {
    const catalog = [ck, gluc, ckmb, glucPoc, lft];

    test('an exact code beats a code it happens to contain', () {
      expect(LabTest.forOrderedTest('CKMB', catalog)?.code, 'CKMB');
      expect(LabTest.forOrderedTest('GLUC_POC', catalog)?.code, 'GLUC_POC');
      expect(LabTest.forOrderedTest('CK', catalog)?.code, 'CK');
    });

    test('a name that contains a code still matches, longest code first', () {
      expect(LabTest.forOrderedTest('CBC with differential', const [lft, ck]), isNull);
      expect(LabTest.forOrderedTest('Repeat LFT tomorrow', catalog)?.code, 'LFT');
      expect(LabTest.forOrderedTest('glucometer gluc_poc', catalog)?.code, 'GLUC_POC');
    });

    test('the screen shows the catalog name, or the text as ordered', () {
      expect(LabTest.labelFor('CKMB', catalog), 'CK-MB');
      expect(LabTest.labelFor('Vitamin D', catalog), 'Vitamin D');
    });
  });

  group('a reference range by age', () {
    final alt = lft.components.first;

    test('a band applies by age, and a sex-specific band beats a general one', () {
      expect(alt.rangeFor(gender: 'male', ageDays: 30 * 365).label, isNull, reason: 'adult');
      expect(alt.rangeFor(gender: 'male', ageDays: 5 * 365).label, 'Child (1–12 y)');
      expect(alt.rangeFor(gender: 'female', ageDays: 14 * 365).label, 'Adolescent female');
      expect(alt.rangeFor(gender: 'male', ageDays: 14 * 365).label, isNull,
          reason: 'no band for an adolescent boy, so the adult range');
      expect(alt.rangeFor(gender: 'male', ageDays: 100).label, isNull, reason: 'under a year: no band');
    });

    test('the flag follows the band, and a band without panic limits keeps the parameter\'s', () {
      expect(alt.evaluateFlag(100, gender: 'male', ageDays: 30 * 365), LabResultFlag.high);
      expect(alt.evaluateFlag(100, gender: 'male', ageDays: 5 * 365), LabResultFlag.normal);
      expect(alt.evaluateFlag(1200, gender: 'male', ageDays: 5 * 365), LabResultFlag.criticalHigh);
      expect(alt.evaluateFlag(600, gender: 'female', ageDays: 14 * 365), LabResultFlag.criticalHigh,
          reason: 'the adolescent band lowers the panic limit');
      expect(alt.evaluateFlag(100, gender: 'male'), LabResultFlag.high, reason: 'no age: adult');
    });

    test('a band describes its bounds in the unit that fits', () {
      expect(LabReferenceRange.describeAgeDays(0), 'birth');
      expect(LabReferenceRange.describeAgeDays(28), '28 d');
      expect(LabReferenceRange.describeAgeDays(180), '6 m');
      expect(LabReferenceRange.describeAgeDays(4380), '12 y');
    });
  });

  group('the order form helpers', () {
    test('free-text orders are split, one per line or comma', () {
      expect(labSplitCustomTests('Ferritin, Vitamin D\n\n B12 ;'), ['Ferritin', 'Vitamin D', 'B12']);
      expect(labSplitCustomTests('  '), isEmpty);
    });

    test('the specimen is suggested from the selected tests', () {
      expect(labSpecimenFor(['LFT'], [lft]), 'Serum');
      expect(labSpecimenFor(['LFT', 'CKMB'], [lft, ckmb]), 'Serum; Blood (EDTA)');
      expect(labSpecimenFor(['Vitamin D'], [lft]), isNull);
    });

    test('an old summary line is read back into the parameter fields', () {
      final parsed = labParseSummary(lft, 'SGPT: 120 U/L | Albumin: 3.9 g/dL | Sample Quality: Haemolysed');
      expect(parsed, {'alt': '120', 'alb': '3.9', 'haemolysed': 'Haemolysed'});
      // The blood count's old line, as the retired grid wrote it.
      const cbc = LabTest(id: 'c', code: 'CBC', name: 'CBC', category: 'Hematology', components: [
        LabTestComponent(id: '1', labTestId: 'c', code: 'hb', name: 'Hemoglobin (Hb)', unit: 'g/dL'),
        LabTestComponent(id: '2', labTestId: 'c', code: 'neuts', name: 'Neutrophils', unit: '%'),
        LabTestComponent(id: '3', labTestId: 'c', code: 'plt', name: 'Platelets (PLT)'),
      ]);
      expect(
        labParseSummary(cbc, 'WBC: 7.0 x10³/µL | Hb: 9.2 g/dL | PLT: 250 x10³/µL | Diff: Neut: 60%, Lymp: 30%'),
        {'hb': '9.2', 'plt': '250'},
        reason: 'a pair the test has no parameter for is dropped; "Neut" is not a name it knows',
      );
      expect(labParseSummary(cbc, 'N/A'), isEmpty);
    });
  });

  group('the parameter summary line', () {
    test('names each entered value with its short name and unit', () {
      expect(
        labComponentSummary(lft, {'alt': '120', 'alb': '', 'haemolysed': 'Haemolysed'}),
        'SGPT: 120 U/L | Sample Quality: Haemolysed',
      );
      expect(labComponentSummary(lft, const {}), '');
    });

    test('the picker finds a test by its parameter', () {
      expect(labTestMatchesQuery(lft, 'albumin'), isTrue);
      expect(labTestMatchesQuery(lft, 'liver'), isTrue);
      expect(labTestMatchesQuery(lft, 'potassium'), isFalse);
    });
  });

  group('the results form', () {
    late MockDatabaseService db;
    late Patient patient;
    late ClinicalService encounter;
    late LabActionOrder request;

    Future<void> pump(WidgetTester tester, {required bool requesting}) async {
      tester.view.physicalSize = const Size(1400, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      await tester.runAsync(() async {
        await db.saveLabTest(lft);
        patient = (await db.getPatientsOnce()).first;
        final encounterId = await db.addEncounter(ClinicalService(
          id: '',
          patientId: patient.id,
          type: ServiceType.opd,
          timestamp: DateTime.now(),
        ));
        encounter = ClinicalService(
          id: encounterId,
          patientId: patient.id,
          type: ServiceType.opd,
          timestamp: DateTime.now(),
        );
        final id = await db.addLabRequest(LabActionOrder(
          id: '',
          patientId: patient.id,
          encounterId: encounterId,
          planId: 'plan1',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          // On the bench: a result is for a specimen the laboratory has.
          status: 'received',
          tests: const ['LFT'],
        ));
        request = (await db.getAllLabRequestsStream().first).firstWhere((r) => r.id == id);
      });
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(uid: 'u1', name: 'Dr Test', email: 'd@x.org', role: 'doctor');
      Get.put(PatientController(PatientRepository(db)));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => LabFormView(extra: {
                    'patient': patient,
                    'encounter': encounter,
                    if (!requesting) 'existingRequest': request,
                    'isRequestingMode': requesting,
                  }),
                )),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
    }

    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('a catalog test gets a field per parameter, and the values are saved with flags',
        (tester) async {
      await pump(tester, requesting: false);
      expect(find.byKey(const Key('lab-components-LFT')), findsOneWidget);
      expect(find.text('Liver Function Test (LFT)'), findsWidgets);

      await tester.enterText(find.byKey(const Key('lab-component-LFT_alt')), '120');
      await tester.enterText(find.byKey(const Key('lab-component-LFT_alb')), '1.2');
      await tester.tap(find.byKey(const Key('lab-component-LFT_haemolysed')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Haemolysed').last);
      await tester.pumpAndSettle();

      // The summary line is written for the request's plain-text values.
      expect(find.textContaining('SGPT: 120 U/L'), findsOneWidget);

      await tester.tap(find.text('Save Results'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      final results = await db.getLabResultsForActionStream(request.id).first;
      final byCode = {for (final r in results) r.componentCode: r};
      expect(byCode['alt']?.flag, LabResultFlag.high);
      expect(byCode['alb']?.flag, LabResultFlag.criticalLow);
      expect(byCode['haemolysed']?.textValue, 'Haemolysed');
      expect(byCode['haemolysed']?.numericValue, isNull);

      final saved = (await db.getAllLabRequestsStream().first).firstWhere((r) => r.id == request.id);
      expect(saved.isCompleted, isTrue);
      expect(saved.testResults.keys, ['LFT']);
      expect(saved.testResults['LFT'], contains('Albumin: 1.2 g/dL'));
    });

    testWidgets('an order carries its priority, specimen, notes and free-text tests',
        (tester) async {
      await pump(tester, requesting: true);
      await tester.tap(find.text('Liver Function Test (LFT)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lab-priority-stat')));
      await tester.pumpAndSettle();
      expect(
        (tester.widget(find.byKey(const Key('lab-specimen-source'))) as TextField).controller!.text,
        'Serum',
        reason: 'the specimen follows the selected tests',
      );
      await tester.enterText(find.byKey(const Key('lab-custom-tests')), 'Ferritin, Vitamin D');
      await tester.enterText(find.byKey(const Key('lab-clinical-notes')), 'On warfarin');
      await tester.tap(find.text('Submit Order'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      final orders = await db.getAllLabRequestsStream().first;
      final placed = orders.firstWhere((o) => o.tests.contains('Ferritin'));
      expect(placed.tests, ['LFT', 'Ferritin', 'Vitamin D']);
      expect(placed.priority, ActionPriority.stat);
      expect(placed.specimenSource, 'Serum');
      expect(placed.clinicalNotes, 'On warfarin');
    });

    testWidgets('the picker is searched by parameter', (tester) async {
      await pump(tester, requesting: true);
      expect(find.byKey(const Key('lab-picker-search')), findsOneWidget);
      expect(find.text('Complete Blood Count (CBC)'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('lab-picker-search')), 'albumin');
      await tester.pumpAndSettle();
      expect(find.text('Complete Blood Count (CBC)'), findsNothing);
      expect(find.text('Liver Function Test (LFT)'), findsOneWidget);
    });
  });
}
