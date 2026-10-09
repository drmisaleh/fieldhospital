// Ultrasound is a doctor's examination, and eFAST is recorded by the doctor
// who performs it rather than requested (20261224300001).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/imaging_models.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/radiology/widgets/imaging_findings_dialogs.dart';

bool Function(String) roleCan(String roleId) =>
    MockAuthService.mockRoles.firstWhere((r) => r.id == roleId).permissions.contains;

ClinicalAction imagingOrder(Map<String, dynamic> extra, {String status = 'requested'}) =>
    parseClinicalActionFromMap({
      'id': 'rad1',
      'patientId': 'p1',
      'encounterId': 'e1',
      'planId': 'plan1',
      'actionCategory': 'radiology',
      'createdAt': '2026-10-09T08:00:00.000Z',
      'updatedAt': '2026-10-09T08:00:00.000Z',
      'status': status,
      ...extra,
    });

EfastFindings allNegative() =>
    EfastFindings({for (final w in EfastWindow.values) w: EfastResult.negative});

void main() {
  group('the eFAST findings', () {
    test('read as the report', () {
      expect(allNegative().summary, 'eFAST negative: no free fluid, lung sliding present.');
      final positive = EfastFindings({
        ...allNegative().results,
        EfastWindow.ruq: EfastResult.positive,
        EfastWindow.leftLung: EfastResult.positive,
        EfastWindow.pelvis: EfastResult.indeterminate,
      });
      expect(positive.summary, 'eFAST positive: free fluid RUQ; pneumothorax left. Indeterminate: Pelvis.');
      expect(EfastFindings.fromMap(positive.toMap())!.results, positive.results);
      final order = RadiologyActionOrder.fromMap({
        ...imagingOrder({'modality': 'Ultrasound', 'bodySite': 'Chest'}).toMap(),
        'efastFindings': positive.toMap(),
      });
      expect(order.efastFindings!.positive, [EfastWindow.ruq, EfastWindow.leftLung]);
    });
  });

  group('who reports a doctor\'s ultrasound', () {
    test('a requested ultrasound offers Record findings, to a doctor and not a radiographer', () {
      final us = imagingOrder({'studyCode': 'us_abdomen', 'performedBy': 'clinician'});
      final step = nextActionStep(us)!;
      expect(step.kind, ActionStepKind.imagingReport);
      expect(mayTakeActionStep(step, ActionCategory.radiology, roleCan('doctor')), isTrue);
      expect(mayTakeActionStep(step, ActionCategory.radiology, roleCan('xrayTech')), isFalse);
      expect(roleCan('xrayTech')(AppPermissions.performUltrasound), isFalse);
    });

    test('perform_ultrasound alone is not enough: the report writes the order', () {
      bool sonographerOnly(String p) => p == AppPermissions.performUltrasound;
      expect(mayTakeActionStep(ActionStep.reportImaging, ActionCategory.radiology, sonographerOnly), isFalse);
      expect(mayReportUltrasound(sonographerOnly), isFalse);
      expect(mayReportUltrasound(roleCan('doctor')), isTrue);
    });

    test('a refused write is not taken for saved', () async {
      final db = MockDatabaseService();
      final ghost = imagingOrder({'studyCode': 'us_abdomen', 'performedBy': 'clinician'}) as RadiologyActionOrder;
      expect(() => db.updateRadiologyRequest(ghost.copyWith(id: 'nowhere')), throwsStateError);
    });

    test('an ultrasound ordered before the catalog is a doctor\'s too', () {
      final legacy = imagingOrder({'modality': 'Ultrasound', 'bodySite': 'Abdomen'});
      expect(nextActionStep(legacy)?.kind, ActionStepKind.imagingReport);
    });

    test('a referral is not reported here', () {
      final ct = imagingOrder({'studyCode': 'ct_head', 'availability': 'referral'});
      expect(nextActionStep(ct)?.kind, isNot(ActionStepKind.imagingReport));
    });
  });

  group('the eFAST form', () {
    Future<List<EfastRecord?>> open(WidgetTester tester, {double textScale = 1}) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final popped = <EfastRecord?>[];
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: const Size(1200, 2400), textScaler: TextScaler.linear(textScale)),
          child: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => popped.add(
                  await showDialog<EfastRecord>(context: context, builder: (_) => const EfastFindingsDialog()),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return popped;
    }

    Future<void> answer(WidgetTester tester, EfastWindow w, EfastResult r) async {
      final chip = find.byKey(Key('efast-${w.key}-${r.name}'));
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pump();
    }

    Future<void> save(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('efast-save')));
      await tester.tap(find.byKey(const Key('efast-save')));
      await tester.pumpAndSettle();
    }

    testWidgets('every window is answered before it is recorded', (tester) async {
      final popped = await open(tester);
      await answer(tester, EfastWindow.ruq, EfastResult.negative);
      await save(tester);
      expect(find.byKey(const Key('efast-error')), findsOneWidget);
      expect(popped, isEmpty);
      for (final w in EfastWindow.values) {
        await answer(tester, w, EfastResult.negative);
      }
      await save(tester);
      expect(popped.single!.findings.positive, isEmpty);
      expect(popped.single!.criticalFinding, isNull);
    });

    testWidgets('a positive window is critical, recorded with what was done', (tester) async {
      final popped = await open(tester);
      for (final w in EfastWindow.values) {
        await answer(tester, w, w == EfastWindow.pericardial ? EfastResult.positive : EfastResult.negative);
      }
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('efast-critical'))).value, isTrue);
      await save(tester);
      expect(popped, isEmpty, reason: 'what was done is asked');
      await tester.enterText(find.byKey(const Key('efast-critical-response')), 'Pericardiocentesis, surgeon called');
      await save(tester);
      expect(popped.single!.criticalFinding, contains('Pericardium'));
      expect(popped.single!.criticalResponse, 'Pericardiocentesis, surgeon called');
    });

    testWidgets('the doctor\'s own words for the finding are kept', (tester) async {
      await open(tester);
      await answer(tester, EfastWindow.pericardial, EfastResult.positive);
      final field = find.byKey(const Key('efast-critical-finding'));
      await tester.ensureVisible(field);
      await tester.enterText(field, 'Tamponade');
      await answer(tester, EfastWindow.ruq, EfastResult.positive);
      expect(tester.widget<TextField>(field).controller!.text, 'Tamponade');
    });

    testWidgets('holds at 200% text', (tester) async {
      await open(tester, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });

  group('recording an eFAST', () {
    setUp(Get.reset);
    tearDown(Get.reset);

    Future<MockDatabaseService> signIn(String role) async {
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: role);
      return db;
    }

    testWidgets('a radiographer is told it is a doctor\'s, and nothing is recorded', (tester) async {
      await signIn('xrayTech');
      await tester.pumpWidget(GetMaterialApp(home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => recordEfast(context, patientId: 'p1', encounterId: 'e1'),
            child: const Text('go'),
          ),
        ),
      )));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('efast-dialog')), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    test('the study is placed done, and signed off by the doctor who recorded it', () async {
      final db = await signIn('doctor');
      final study = BuiltInImagingCatalog.standard.firstWhere((s) => s.code == 'us_efast');
      final now = DateTime.now();
      final order = RadiologyActionOrder.fromStudy(study, patientId: 'pat_1', encounterId: 'enc_1_1', createdAt: now)
          .copyWith(status: 'completed', completedAt: now, reportSummary: allNegative().summary, efastFindings: allNegative());
      final id = await db.recordBedsideImaging(patientId: 'pat_1', encounterId: 'enc_1_1', order: order);
      final placed = (await db.getActionsForEncounterStream('enc_1_1').first)
          .whereType<RadiologyActionOrder>()
          .firstWhere((a) => a.id == id);
      expect(placed.isCompleted, isTrue);
      expect(placed.isDoctorPerformed, isTrue);
      expect(awaitsResultReview(placed), isFalse);
      expect(placed.efastFindings, isNotNull);
    });
  });
}
