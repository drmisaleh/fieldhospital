// A refused specimen is drawn again. Before this a rejected order was a dead
// end: nothing could record the redraw, results could still be entered over
// the rejection, batch entry listed it as awaiting, and the clinician's
// chart filed it as an ordinary pending order.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_batch.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/lab_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_reject_specimen_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/lab/views/lab_form_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

LabActionOrder order(String id, {String status = 'received', Map<String, dynamic> extra = const {}}) =>
    parseClinicalActionFromMap({
      'id': id,
      'patientId': 'p1',
      'encounterId': 'e1',
      'planId': 'plan1',
      'actionCategory': 'laboratory',
      'createdAt': '2026-09-29T08:00:00.000Z',
      'updatedAt': '2026-09-29T08:00:00.000Z',
      'tests': ['CBC'],
      'status': status,
      ...extra,
    }) as LabActionOrder;

const rejectedFields = {
  'rejectionReason': 'clotted',
  'rejectionNotes': 'redraw 4 mL',
  'rejectedAt': '2026-09-29T09:00:00.000Z',
  'rejectedBy': 'Tech',
};

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  group('the order', () {
    test('is rejected by its status, and a redraw reads its history', () {
      final rejected = order('r', status: 'rejected', extra: rejectedFields);
      expect(rejected.isRejected, isTrue);
      expect(rejected.previousRejections, 0);
      final redrawn = order('r', status: 'collected', extra: {
        'rejectionHistory': [rejectedFields, rejectedFields],
      });
      expect(redrawn.isRejected, isFalse);
      expect(redrawn.previousRejections, 2);
      expect(redrawn.copyWith(clearRejection: true).rejectionReason, isNull);
    });

    test('a reason is a code with words', () {
      expect(LabRejectionReason.fromCode('qns')?.label, 'Quantity not sufficient (QNS)');
      expect(LabRejectionReason.labelOf('clotted'), 'Clotted');
      expect(LabRejectionReason.labelOf('grossly_hemolysed'), 'grossly hemolysed');
      expect(LabRejectionReason.labelOf(null), 'Rejected');
    });
  });

  group('the clinician\'s chart', () {
    test('names the rejection and offers the redraw', () {
      final a = order('r', status: 'rejected', extra: rejectedFields);
      expect(statusLabel(a), 'Rejected: Clotted');
      expect(actionStanding(a), ActionStanding.pending);
      final steps = actionSteps(a);
      expect(steps.map((s) => s.label), ['Mark redrawn']);
      expect(steps.single.toStage, LabSpecimenStage.collected);
    });
  });

  group('the mock, as the server', () {
    test('refuses a reason it does not know, a second rejection, and a send before the redraw', () async {
      final db = MockDatabaseService();
      final id = await db.addLabRequest(order(''));
      await expectLater(
        db.rejectLabSpecimen(labRequestId: id, reason: 'Clotted specimen'),
        throwsA(isA<StateError>()),
      );
      await db.rejectLabSpecimen(labRequestId: id, reason: 'clotted');
      await expectLater(
        db.rejectLabSpecimen(labRequestId: id, reason: 'qns'),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        db.advanceLabSpecimen(labRequestId: id, to: LabSpecimenStage.sent),
        throwsA(isA<StateError>()),
      );
      await db.advanceLabSpecimen(labRequestId: id, to: LabSpecimenStage.collected);
      final redrawn = (await db.getAllLabRequestsStream().first).firstWhere((r) => r.id == id);
      expect(redrawn.isRejected, isFalse);
      expect(redrawn.status, 'collected');
      expect(redrawn.rejectionReason, isNull);
      expect(redrawn.previousRejections, 1);
    });
  });

  test('batch entry leaves a refused specimen alone', () {
    final items = LabWorklist.build(
      requests: [order('ok'), order('no', status: 'rejected', extra: rejectedFields)],
      patientNames: const {'p1': 'Patient'},
      encounters: const <ClinicalService>[],
      now: DateTime(2026, 9, 29, 10),
    );
    final byTest = LabBatch.pendingByTest(items);
    expect(byTest['CBC']!.map((r) => r.item.request.id), ['ok']);
  });

  group('the screens', () {
    late MockDatabaseService db;
    late Patient patient;
    late ClinicalService encounter;
    late String rejectedId;
    late String openId;

    Future<void> seed(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final auth = MockAuthService();
      Get.put<AuthService>(auth);
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      await tester.runAsync(() async {
        await auth.login('admin@icrc-hospital.org', 'pw');
        patient = (await db.getPatientsOnce()).first;
        final encounterId = await db.addEncounter(ClinicalService(
          id: '',
          patientId: patient.id,
          type: ServiceType.opd,
          timestamp: DateTime.now(),
        ));
        encounter = ClinicalService(id: encounterId, patientId: patient.id, type: ServiceType.opd, timestamp: DateTime.now());
        LabActionOrder make() => LabActionOrder(
              id: '',
              patientId: patient.id,
              encounterId: encounterId,
              planId: 'plan1',
              createdAt: DateTime.now().subtract(const Duration(hours: 1)),
              updatedAt: DateTime.now(),
              status: 'received',
              tests: const ['CBC'],
            );
        rejectedId = await db.addLabRequest(make());
        await db.rejectLabSpecimen(labRequestId: rejectedId, reason: 'clotted', notes: 'redraw 4 mL');
        openId = await db.addLabRequest(make());
      });
      final authCtrl = Get.put(AuthController(AuthRepository(auth)));
      authCtrl.user.value = UserProfile(uid: 'admin1', name: 'Admin', email: 'a@x.org', role: 'admin');
      Get.put(PatientController(PatientRepository(db)));
      Get.put(DashboardController());
    }

    testWidgets('the dialog sends the reason as a code', (tester) async {
      await seed(tester);
      final items = LabWorklist.build(
        requests: (await db.getAllLabRequestsStream().first).where((r) => r.id == openId).toList(),
        patientNames: {patient.id: patient.name},
        encounters: [encounter],
      );
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: LabRejectSpecimenDialog(order: items.single))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lab-reject-reason')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quantity not sufficient (QNS)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lab-reject-submit')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final saved = (await db.getAllLabRequestsStream().first).firstWhere((r) => r.id == openId);
      expect(saved.isRejected, isTrue);
      expect(saved.rejectionReason, 'qns');
    });

    testWidgets('no reason is chosen for whoever rejects it', (tester) async {
      await seed(tester);
      final items = LabWorklist.build(
        requests: (await db.getAllLabRequestsStream().first).where((r) => r.id == openId).toList(),
        patientNames: {patient.id: patient.name},
        encounters: [encounter],
      );
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: LabRejectSpecimenDialog(order: items.single))));
      await tester.pumpAndSettle();
      // It used to start at "hemolyzed", whatever the fault was.
      final submit = find.byKey(const Key('lab-reject-submit'));
      expect(tester.widget<ButtonStyleButton>(submit).onPressed, isNull);
      await tester.tap(find.byKey(const Key('lab-reject-reason')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quantity not sufficient (QNS)').last);
      await tester.pumpAndSettle();
      expect(tester.widget<ButtonStyleButton>(submit).onPressed, isNotNull);
    });

    testWidgets('the portal offers the redraw and nothing else for a refused specimen', (tester) async {
      await seed(tester);
      final router = GoRouter(initialLocation: Routes.LAB_PORTAL, routes: [
        GoRoute(path: Routes.LAB_PORTAL, builder: (_, _) => const Scaffold(body: LabPortalTab())),
      ]);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(find.byKey(Key('lab-redraw-$rejectedId')), findsOneWidget);
      expect(find.byKey(Key('lab-advance-$rejectedId')), findsNothing);
      expect(find.byKey(Key('lab-start-run-$rejectedId')), findsNothing);
      // Said once as its status, and once as the one thing to act on.
      expect(find.text('Rejected: Clotted'), findsOneWidget);
      expect(find.textContaining('Redraw required'), findsOneWidget);

      // Reject and quick result live in the card's menu. A refused specimen's
      // menu offers neither; the patient entry proves the menu is open.
      await tester.tap(find.byKey(Key('lab-more-$rejectedId')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('lab-patient-$rejectedId')), findsOneWidget);
      expect(find.byKey(Key('lab-reject-$rejectedId')), findsNothing);
      expect(find.byKey(Key('lab-quick-result-$rejectedId')), findsNothing);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();

      // The other order keeps its reject action.
      await tester.tap(find.byKey(Key('lab-more-$openId')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('lab-reject-$openId')), findsOneWidget);
      // A CBC is a panel, entered in the lab form, never by quick result.
      expect(find.byKey(Key('lab-quick-result-$openId')), findsNothing);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(Key('lab-redraw-$rejectedId')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final redrawn = (await db.getAllLabRequestsStream().first).firstWhere((r) => r.id == rejectedId);
      expect(redrawn.status, 'collected');
      expect(redrawn.previousRejections, 1);
      expect(find.byKey(Key('lab-redraw-$rejectedId')), findsNothing);
      expect(find.byKey(Key('lab-advance-$rejectedId')), findsOneWidget);
    });

    testWidgets('the results form refuses a result on a refused specimen', (tester) async {
      await seed(tester);
      final rejected = (await db.getAllLabRequestsStream().first).firstWhere((r) => r.id == rejectedId);
      await tester.pumpWidget(MaterialApp(
        home: LabFormView(extra: {
          'patient': patient,
          'encounter': encounter,
          'existingRequest': rejected,
          'isRequestingMode': false,
        }),
      ));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lab-request-rejected')), findsOneWidget);
      expect(find.textContaining('Specimen rejected: Clotted'), findsOneWidget);
      final button = tester.widget<ElevatedButton>(find.byKey(const Key('lab-form-submit')));
      expect(button.onPressed, isNull);
    });
  });
}
