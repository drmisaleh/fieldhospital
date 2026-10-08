// Partial results, preliminary values, and the optional run stamp.
//
// The lab form closed an order on every save, so a panel with one test in
// read as complete, and a culture read before identification could only be
// withheld or presented as final. The bench's progress between "on the
// bench" and the result was invisible, so the ward rang to ask.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_batch.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/lab_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/lab/views/lab_form_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

LabActionOrder order({
  List<String> tests = const ['LFT', 'Ferritin'],
  Map<String, String> results = const {},
  List<String> preliminary = const [],
  String status = 'received',
  Map<String, dynamic> extra = const {},
}) =>
    parseClinicalActionFromMap({
      'id': 'o1',
      'patientId': 'p1',
      'encounterId': 'e1',
      'planId': 'plan1',
      'actionCategory': 'laboratory',
      'createdAt': '2026-09-29T08:00:00.000Z',
      'updatedAt': '2026-09-29T08:00:00.000Z',
      'tests': tests,
      'status': status,
      'testResults': results,
      'preliminaryTests': preliminary,
      ...extra,
    }) as LabActionOrder;

const lft = LabTest(
  id: 'lt_lft',
  code: 'LFT',
  name: 'Liver Function Test (LFT)',
  category: LabTestCategories.chemistry,
  specimenType: 'Serum',
  components: [
    LabTestComponent(id: 'c_alt', labTestId: 'lt_lft', code: 'alt', name: 'ALT (SGPT)', unit: 'U/L', refRangeLow: 7, refRangeHigh: 56, sortOrder: 1),
  ],
);

/// A panel of three parameters, one of them optional. The [lft] above has a
/// single parameter, which is why entering part of a panel and having the
/// order complete went unnoticed.
const rft = LabTest(
  id: 'lt_rft',
  code: 'RFT',
  name: 'Renal Function Test (RFT)',
  category: LabTestCategories.chemistry,
  specimenType: 'Serum',
  components: [
    LabTestComponent(id: 'c_urea', labTestId: 'lt_rft', code: 'urea', name: 'Urea', unit: 'mmol/L', refRangeLow: 2.5, refRangeHigh: 7.8, sortOrder: 1),
    LabTestComponent(id: 'c_creat', labTestId: 'lt_rft', code: 'creat', name: 'Creatinine', unit: 'umol/L', refRangeLow: 60, refRangeHigh: 110, sortOrder: 2),
    LabTestComponent(id: 'c_note', labTestId: 'lt_rft', code: 'note', name: 'Comment', resultType: LabResultTypes.text, isRequired: false, sortOrder: 3),
  ],
);

void main() {
  group('a panel begun, not finished', () {
    test('needs every required parameter, and only those', () {
      expect(rft.missingRequired({'urea': '5'}).map((c) => c.code), ['creat']);
      expect(rft.isBegunNotFinished({'urea': '5'}), isTrue);
      expect(rft.isBegunNotFinished({'urea': '5', 'creat': '80'}), isFalse,
          reason: 'the comment is optional');
      expect(rft.isBegunNotFinished({}), isFalse, reason: 'not begun');
    });

    test('is not a result, and keeps the order open', () {
      final begun = order(
        tests: ['RFT'],
        results: {'RFT': 'Urea: 5 mmol/L'},
        extra: {'incompleteTests': ['RFT']},
      );
      expect(begun.resultedTests, isEmpty);
      expect(begun.readyToComplete, isFalse);
      expect(begun.isPartiallyResulted, isTrue);
      expect(labProgressLabel(begun), '0 of 1 tests resulted, 1 in progress');
    });

    test('is kept with the order', () {
      final begun = order(tests: ['RFT'], extra: {'incompleteTests': ['RFT']});
      final back = parseClinicalActionFromMap(begun.toMap()) as LabActionOrder;
      expect(back.incompleteTests, ['RFT']);
    });

    test('in batch entry, stays open until the panel is finished', () {
      final o = order(tests: ['RFT']);
      final begun = LabBatch.withResult(o, 'RFT', 'Urea: 5 mmol/L', incomplete: true);
      expect(begun.isCompleted, isFalse);
      expect(begun.incompleteTests, ['RFT']);
      final done = LabBatch.withResult(begun, 'RFT', 'Urea: 5 mmol/L | Creatinine: 80 umol/L');
      expect(done.isCompleted, isTrue);
      expect(done.incompleteTests, isEmpty);
    });
  });

  group('the completion rule', () {
    test('an order closes once every test has a final value, N/A included', () {
      expect(order().readyToComplete, isFalse);
      expect(order(results: {'LFT': 'SGPT: 40 U/L'}).readyToComplete, isFalse);
      expect(order(results: {'LFT': 'SGPT: 40 U/L', 'Ferritin': 'N/A'}).readyToComplete, isTrue);
      expect(
        order(results: {'LFT': 'x', 'Ferritin': 'y'}, preliminary: ['Ferritin']).readyToComplete,
        isFalse,
        reason: 'a preliminary value keeps it open',
      );
    });

    test('partial and preliminary are named on the badge, in that order of weight', () {
      expect(labProgressLabel(order()), 'On the bench');
      final partial = order(results: {'LFT': 'x'});
      expect(partial.isPartiallyResulted, isTrue);
      expect(labProgressLabel(partial), '1 of 2 tests resulted');
      expect(statusLabel(partial), '1 of 2 tests resulted');
      final prelim = order(results: {'LFT': 'x'}, preliminary: ['LFT']);
      expect(labProgressLabel(prelim), 'Preliminary results');
      expect(labProgressLabel(order(status: 'completed', results: {'LFT': 'x', 'Ferritin': 'y'})), isNull);
    });

    test('batch entry finalises the test it fills', () {
      final o = order(results: {'LFT': 'x'}, preliminary: ['LFT']);
      final withFerritin = LabBatch.withResult(o, 'Ferritin', '120');
      expect(withFerritin.isCompleted, isFalse, reason: 'LFT is still preliminary');
      final withLft = LabBatch.withResult(withFerritin, 'LFT', 'SGPT: 41 U/L');
      expect(withLft.preliminaryTests, isEmpty);
      expect(withLft.isCompleted, isTrue);
    });
  });

  group('the run stamp', () {
    test('counts only for the specimen on the bench now', () {
      final running = order(extra: {
        'receivedAt': '2026-09-29T09:00:00.000Z',
        'processingStartedAt': '2026-09-29T09:20:00.000Z',
        'processingStartedBy': 'Tech',
      });
      expect(running.isRunning, isTrue);
      expect(labProgressLabel(running, now: DateTime.utc(2026, 9, 29, 9, 55).toLocal()), 'Running 35m');
      expect(running.queueWait, const Duration(minutes: 20));

      final stale = order(extra: {
        'receivedAt': '2026-09-29T11:00:00.000Z',
        'processingStartedAt': '2026-09-29T09:20:00.000Z',
      });
      expect(stale.isRunning, isFalse, reason: 'a run on a specimen since rejected and redrawn');

      final done = order(status: 'completed', results: {'LFT': 'x', 'Ferritin': 'y'}, extra: {
        'receivedAt': '2026-09-29T09:00:00.000Z',
        'processingStartedAt': '2026-09-29T09:20:00.000Z',
        'completedAt': '2026-09-29T10:05:00.000Z',
      });
      expect(done.isRunning, isFalse);
      expect(done.runTime, const Duration(minutes: 45));
    });

    test('the mock refuses as the server does, and allows a new run after a redraw', () async {
      final db = MockDatabaseService();
      final id = await db.addLabRequest(order(status: 'collected'));
      await expectLater(db.startLabRun(labRequestId: id), throwsA(isA<StateError>()));
      await db.advanceLabSpecimen(labRequestId: id, to: LabSpecimenStage.received);
      await db.startLabRun(labRequestId: id);
      await expectLater(db.startLabRun(labRequestId: id), throwsA(isA<StateError>()));
      Future<LabActionOrder> current() async =>
          (await db.getAllLabRequestsStream().first).firstWhere((r) => r.id == id);
      expect((await current()).isRunning, isTrue);
      expect((await current()).status, 'received', reason: 'a run changes no status');

      await db.rejectLabSpecimen(labRequestId: id, reason: 'clotted');
      await db.advanceLabSpecimen(labRequestId: id, to: LabSpecimenStage.collected);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await db.advanceLabSpecimen(labRequestId: id, to: LabSpecimenStage.received);
      expect((await current()).isRunning, isFalse);
      await db.startLabRun(labRequestId: id);
      expect((await current()).isRunning, isTrue);
    });
  });

  test('the order\'s other stamps survive the round trip through its details', () {
    final o = order(extra: {
      'rejectionHistory': [
        {'rejectionReason': 'clotted', 'redrawnAt': '2026-09-29T09:30:00.000Z'},
      ],
      'processingStartedAt': '2026-09-29T09:40:00.000Z',
      'processingStartedBy': 'Tech',
    });
    final back = parseClinicalActionFromMap(o.toMap()) as LabActionOrder;
    expect(back.previousRejections, 1);
    expect(back.rejectionHistory.single['rejectionReason'], 'clotted');
    expect(back.processingStartedBy, 'Tech');
    expect(back.preliminaryTests, isEmpty);
  });

  group('the screens', () {
    late MockDatabaseService db;
    late Patient patient;
    late ClinicalService encounter;

    Future<String> seed(WidgetTester tester, List<String> tests, {String status = 'received'}) async {
      tester.view.physicalSize = const Size(1400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final auth = MockAuthService();
      Get.put<AuthService>(auth);
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      late String id;
      await tester.runAsync(() async {
        await auth.login('admin@icrc-hospital.org', 'pw');
        await db.saveLabTest(lft);
        patient = (await db.getPatientsOnce()).first;
        final encounterId = await db.addEncounter(ClinicalService(
          id: '',
          patientId: patient.id,
          type: ServiceType.opd,
          timestamp: DateTime.now(),
        ));
        encounter = ClinicalService(id: encounterId, patientId: patient.id, type: ServiceType.opd, timestamp: DateTime.now());
        id = await db.addLabRequest(LabActionOrder(
          id: '',
          patientId: patient.id,
          encounterId: encounterId,
          planId: 'plan1',
          createdAt: DateTime.now().subtract(const Duration(hours: 1)),
          updatedAt: DateTime.now(),
          status: status,
          tests: tests,
          receivedAt: DateTime.now().subtract(const Duration(minutes: 30)),
        ));
      });
      final authCtrl = Get.put(AuthController(AuthRepository(auth)));
      authCtrl.user.value = UserProfile(uid: 'admin1', name: 'Admin', email: 'a@x.org', role: 'admin');
      Get.put(PatientController(PatientRepository(db)));
      Get.put(DashboardController());
      return id;
    }

    Future<LabActionOrder> current(String id) async =>
        (await db.getAllLabRequestsStream().first).firstWhere((r) => r.id == id);

    Future<void> openForm(WidgetTester tester, String id) async {
      // A fresh app each time: the form pops itself when it saves, which
      // leaves the previous one with no route.
      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        home: LabFormView(extra: {
          'patient': patient,
          'encounter': encounter,
          'existingRequest': await current(id),
          'isRequestingMode': false,
        }),
      ));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
    }

    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('lab-form-submit')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('one test of two is saved and the order stays open with it', (tester) async {
      final id = await seed(tester, ['LFT', 'Ferritin']);
      await openForm(tester, id);
      await tester.enterText(find.byKey(const Key('lab-component-LFT_alt')), '120');
      await tester.pumpAndSettle();
      expect(find.text('Save partial results'), findsOneWidget);
      expect(find.textContaining('1 of 2 tests have a value'), findsOneWidget);
      await save(tester);

      final saved = await current(id);
      expect(saved.isCompleted, isFalse);
      expect(saved.status, 'received');
      expect(saved.receivedAt, isNotNull, reason: 'the save no longer drops the stamps it does not edit');
      expect(statusLabel(saved), '1 of 2 tests resulted');
      final results = await db.getLabResultsForActionStream(id).first;
      expect(results.single.componentCode, 'alt');
      expect(results.single.flag, LabResultFlag.high);
      expect(results.single.isPreliminary, isFalse);
    });

    testWidgets('part of a panel is saved, and the order waits for the rest', (tester) async {
      final id = await seed(tester, ['RFT']);
      await tester.runAsync(() => db.saveLabTest(rft));
      await openForm(tester, id);
      await tester.enterText(find.byKey(const Key('lab-component-RFT_urea')), '5');
      await tester.pumpAndSettle();
      expect(find.text('Save partial results'), findsOneWidget);
      expect(find.textContaining('still needs Creatinine'), findsOneWidget);
      await save(tester);

      final begun = await current(id);
      expect(begun.isCompleted, isFalse,
          reason: 'one parameter of a panel used to complete it');
      expect(begun.incompleteTests, ['RFT']);
      expect(statusLabel(begun), '0 of 1 tests resulted, 1 in progress');

      await openForm(tester, id);
      await tester.enterText(find.byKey(const Key('lab-component-RFT_creat')), '80');
      await tester.pumpAndSettle();
      expect(find.text('Save Results'), findsOneWidget,
          reason: 'the optional comment does not hold it open');
      await save(tester);

      final done = await current(id);
      expect(done.isCompleted, isTrue);
      expect(done.incompleteTests, isEmpty);
    });

    testWidgets('changing a released value asks why, and is filed as a correction', (tester) async {
      final id = await seed(tester, ['LFT']);
      await openForm(tester, id);
      await tester.enterText(find.byKey(const Key('lab-component-LFT_alt')), '40');
      await tester.pumpAndSettle();
      await save(tester);
      expect((await current(id)).isCompleted, isTrue);

      await openForm(tester, id);
      await tester.enterText(find.byKey(const Key('lab-component-LFT_alt')), '400');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lab-form-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('correct-result-reason')), findsOneWidget);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(await db.getLabResultsForActionStream(id).first, hasLength(1),
          reason: 'backing out of the reason saves nothing');

      await tester.tap(find.byKey(const Key('lab-form-submit')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('correct-result-reason')), 'Transcription error');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-correct-result')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final corrected = await current(id);
      expect(corrected.correctionReason, 'Transcription error');
      expect(corrected.corrections, hasLength(1));
      expect(corrected.secondCheckDue, isTrue, reason: 'a correction is checked by somebody else');
      final rows = await db.getLabResultsForActionStream(id).first;
      expect(rows, hasLength(2), reason: 'the released value is kept beside its correction');
      final correction = rows.singleWhere((r) => r.isCorrection);
      expect(correction.textValue, '400');
      expect(correction.supersedesId, rows.singleWhere((r) => !r.isCorrection).id);
    });

    testWidgets('a number field that does not hold a number is not saved', (tester) async {
      final id = await seed(tester, ['LFT']);
      await openForm(tester, id);
      await tester.enterText(find.byKey(const Key('lab-component-LFT_alt')), '120 H');
      await tester.pumpAndSettle();
      await save(tester);
      expect(AppToast.toasts.map((t) => t.message), contains(contains('is not a number')));
      expect(await db.getLabResultsForActionStream(id).first, isEmpty);
      expect((await current(id)).isCompleted, isFalse);

      await tester.enterText(find.byKey(const Key('lab-component-LFT_alt')), '>500');
      await tester.pumpAndSettle();
      await save(tester);
      final saved = (await db.getLabResultsForActionStream(id).first).single;
      expect(saved.numericValue, 500, reason: 'the bound is what is judged');
      expect(saved.flag, LabResultFlag.high);
    });

    testWidgets('a test marked not run says why, and nothing run at all is not a result', (tester) async {
      AppToast.clearAll();
      addTearDown(AppToast.clearAll);
      final id = await seed(tester, ['LFT', 'Ferritin']);
      await openForm(tester, id);
      await tester.tap(find.byKey(const Key('lab-mark-not-run')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('not-run-reason')), findsOneWidget,
          reason: 'one tap used to close the order with nothing in it');
      await tester.enterText(find.byKey(const Key('not-run-reason')), 'No reagent');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-not-run')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Not run: LFT, Ferritin - No reagent.'), findsWidgets);

      await save(tester);
      expect(AppToast.toasts.map((t) => t.title), contains('Nothing was run'));
      expect((await current(id)).isCompleted, isFalse);
      expect(await db.getLabResultsForActionStream(id).first, isEmpty);
    });

    testWidgets('a cancelled request takes no results', (tester) async {
      final id = await seed(tester, ['LFT'], status: 'cancelled');
      await openForm(tester, id);
      final submit = tester.widget<ButtonStyleButton>(find.byKey(const Key('lab-form-submit')));
      expect(submit.onPressed, isNull);
    });

    testWidgets('a draft publishes nothing, and keeps the form open', (tester) async {
      AppToast.clearAll();
      addTearDown(AppToast.clearAll);
      final id = await seed(tester, ['RFT']);
      await tester.runAsync(() => db.saveLabTest(rft));
      await openForm(tester, id);
      // Everything in: a full save would complete the order.
      await tester.enterText(find.byKey(const Key('lab-component-RFT_urea')), '5');
      await tester.enterText(find.byKey(const Key('lab-component-RFT_creat')), '80');
      await tester.pumpAndSettle();
      expect(find.text('Save Results'), findsOneWidget);

      await tester.tap(find.byKey(const Key('lab-form-draft-save')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final saved = await current(id);
      expect(saved.isCompleted, isFalse, reason: 'a draft completes nothing');
      expect(saved.status, 'received', reason: 'nor moves the order on');
      expect(saved.testResults, isEmpty, reason: 'nothing on the chart');
      expect(saved.preliminaryTests, isEmpty);
      expect(saved.isPartiallyResulted, isFalse);
      expect(await db.getLabResultsForActionStream(id).first, isEmpty,
          reason: 'no result row, so no flag and no critical alert');
      expect(saved.draft?.values['RFT_urea'], '5');
      expect(saved.draft?.values['RFT_creat'], '80');

      expect(find.byKey(const Key('lab-form-submit')), findsOneWidget,
          reason: 'the technician stays on the form');
      expect(find.byKey(const Key('lab-draft-note')), findsOneWidget);
      expect(AppToast.toasts.map((t) => t.title), contains('Draft saved'));
    });

    testWidgets('a draft comes back, and a real save publishes and clears it', (tester) async {
      final id = await seed(tester, ['RFT']);
      await tester.runAsync(() => db.saveLabTest(rft));
      await openForm(tester, id);
      await tester.enterText(find.byKey(const Key('lab-component-RFT_urea')), '5');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lab-form-draft-save')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      await openForm(tester, id);
      final urea = tester.widget<TextField>(find.byKey(const Key('lab-component-RFT_urea')));
      expect(urea.controller!.text, '5', reason: 'the draft is restored');
      expect(find.byKey(const Key('lab-draft-note')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('lab-component-RFT_creat')), '80');
      await tester.pumpAndSettle();
      await save(tester);

      final done = await current(id);
      expect(done.isCompleted, isTrue);
      expect(done.draft, isNull, reason: 'published, the draft is spent');
      final results = await db.getLabResultsForActionStream(id).first;
      expect(results.map((r) => r.componentCode), containsAll(['urea', 'creat']));
      expect(results.every((r) => !r.isPreliminary), isTrue);
    });

    testWidgets('saving when the form is the only page goes to the portal', (tester) async {
      final id = await seed(tester, ['RFT']);
      await tester.runAsync(() => db.saveLabTest(rft));
      // Opened by its address - a tab or a link - so nothing is under it.
      final router = GoRouter(
        initialLocation: '/lab-portal/$id',
        routes: [
          GoRoute(
            path: '/lab-portal',
            builder: (_, _) => const Scaffold(body: Text('the portal')),
          ),
          GoRoute(
            path: '/lab-portal/:requestId',
            builder: (_, state) => LabFormView(requestId: state.pathParameters['requestId']),
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('lab-component-RFT_urea')), '5');
      await tester.pumpAndSettle();
      await save(tester);

      expect(tester.takeException(), isNull,
          reason: 'it used to pop the last page off the stack');
      expect(find.text('the portal'), findsOneWidget);
    });

    testWidgets('a preliminary value is saved as such and finalised later', (tester) async {
      final id = await seed(tester, ['LFT']);
      await openForm(tester, id);
      await tester.enterText(find.byKey(const Key('lab-component-LFT_alt')), '80');
      await tester.tap(find.byKey(const Key('lab-preliminary-LFT')));
      await tester.pumpAndSettle();
      expect(find.text('Save partial results'), findsOneWidget);
      expect(find.textContaining('is preliminary'), findsOneWidget);
      await save(tester);

      var saved = await current(id);
      expect(saved.isCompleted, isFalse);
      expect(saved.preliminaryTests, ['LFT']);
      expect(statusLabel(saved), 'Preliminary results');
      var results = await db.getLabResultsForActionStream(id).first;
      expect(results.single.isPreliminary, isTrue);

      await openForm(tester, id);
      expect(
        tester.widget<FilterChip>(find.byKey(const Key('lab-preliminary-LFT'))).selected,
        isTrue,
        reason: 'the flag is read back',
      );
      await tester.tap(find.byKey(const Key('lab-preliminary-LFT')));
      await tester.pumpAndSettle();
      expect(find.text('Save Results'), findsOneWidget);
      await save(tester);

      saved = await current(id);
      expect(saved.isCompleted, isTrue);
      expect(saved.preliminaryTests, isEmpty);
      results = LabResult.latestFor(id, await db.getLabResultsForActionStream(id).first);
      expect(results.single.isPreliminary, isFalse, reason: 'the latest entry is final');
    });

    testWidgets('the portal offers the run, then shows it running', (tester) async {
      final id = await seed(tester, ['LFT']);
      final router = GoRouter(initialLocation: Routes.LAB_PORTAL, routes: [
        GoRoute(path: Routes.LAB_PORTAL, builder: (_, _) => const Scaffold(body: LabPortalTab())),
      ]);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(find.byKey(Key('lab-start-run-$id')), findsOneWidget);
      await tester.tap(find.byKey(Key('lab-start-run-$id')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect((await current(id)).isRunning, isTrue);
      expect(find.byKey(Key('lab-start-run-$id')), findsNothing);
      expect(find.textContaining('Run started'), findsOneWidget);
      final badge = tester.widget<Text>(find.descendant(of: find.byKey(Key('lab-progress-$id')), matching: find.byType(Text)));
      expect(badge.data, startsWith('Running'));
    });
  });
}
