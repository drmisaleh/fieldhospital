import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/discharge_encounter_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/follow_up_decisions.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_disposition_scheduling_bar.dart';
import 'package:icrc_fieldhospital/data/models/patient_history.dart';

/// Every discharge decides on the follow-ups its visit ordered and nobody
/// has closed - kept on the patient, done, or cancelled with a reason - and
/// is refused with one left undecided (apply_follow_up_decisions).
final _now = DateTime(2026, 10, 2, 12);

FollowUpActionOrder _followUp(String id, {String encounterId = 'e1', String title = 'Repeat CT'}) {
  final at = _now.toUtc().toIso8601String();
  return parseClinicalActionFromMap({
    'id': id,
    'patientId': 'p1',
    'encounterId': encounterId,
    'planId': 'plan1',
    'actionCategory': ActionCategory.followUp.name,
    'createdAt': at,
    'updatedAt': at,
    'status': 'ordered',
    'followUpTitle': title,
    'targetDate': _now.add(const Duration(days: 2)).toUtc().toIso8601String(),
  }) as FollowUpActionOrder;
}

DispositionActionOrder _disposition(String id, {String encounterId = 'e1'}) => DispositionActionOrder(
      id: id,
      patientId: 'p1',
      encounterId: encounterId,
      planId: 'plan1',
      createdAt: _now,
      updatedAt: _now,
      disposition: EncounterDisposition.dischargeHome,
    );

class _FakeAuth extends GetxController implements AuthController {
  @override
  final Rxn<UserProfile> user = Rxn<UserProfile>(
    UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor'),
  );

  @override
  bool can(dynamic permission) => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records how the OPD sign-off ends the visit.
class _SignOffDb extends MockDatabaseService {
  final placed = <ClinicalAction>[];

  // The history was reviewed today, so sign-off has nothing of it to say
  // (20261229100000); what it says when it has is in patient_history_test.
  @override
  Stream<List<PatientHistoryReview>> getPatientHistoryReviewsStream(String patientId) => Stream.value([
        for (final s in HistorySection.values)
          PatientHistoryReview(id: 'r-${s.wire}', patientId: patientId, section: s, reviewedAt: DateTime.now()),
      ]);

  DispositionExecution? executed;
  String? executedOrderId;
  String? executedSummary;
  String? executedReason;
  bool updatedEncounter = false;

  @override
  Future<String> placeOrders({
    required String patientId,
    required String encounterId,
    required List<ClinicalAction> actions,
  }) async {
    placed.addAll(actions);
    for (final a in actions) {
      if (a is DispositionActionOrder) {
        // As placed, under the id the server gives it.
        addClinicalActionForTest(parseClinicalActionFromMap({
          ...a.toMap(),
          'id': 'disp-new',
          'planId': 'list1',
          'createdAt': _now.toUtc().toIso8601String(),
          'updatedAt': _now.toUtc().toIso8601String(),
        }));
      }
    }
    return 'list1';
  }

  @override
  Future<void> executeEncounterDischarge({
    required String encounterId,
    required String patientId,
    required String dispositionOrderId,
    required EncounterDisposition disposition,
    DateTime? dischargeDateTime,
    String? dischargeSummary,
    bool isDaycare = false,
    bool isImmediate = true,
    DateTime? scheduledAdmissionDate,
    String? targetDepartment,
    String? wardId,
    String? wardName,
    String? bedNumber,
    String? transferReason,
    String? clinicId,
    String? clinicName,
    DateTime? opdFollowUpDate,
    String? opdReason,
    String? receivingFacility,
    DispositionExecution? execution,
    required String executedById,
  }) async {
    executedOrderId = dispositionOrderId;
    executed = execution;
    executedSummary = dischargeSummary;
    executedReason = opdReason;
  }

  @override
  Future<void> patchEncounter(String encounterId, Map<String, dynamic> changes) async =>
      updatedEncounter = true;
}

void main() {
  tearDown(Get.reset);

  Widget host(Widget child) => MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      );

  group('the decision section', () {
    testWidgets('asks for a decision on each, and a reason to cancel', (tester) async {
      final formKey = GlobalKey<FormState>();
      final controller = FollowUpDecisionsController();
      addTearDown(controller.dispose);
      final followUps = [_followUp('f1'), _followUp('f2', title: 'Wound check')];
      await tester.pumpWidget(host(Form(
        key: formKey,
        child: FollowUpDecisionsSection(followUps: followUps, controller: controller, now: _now),
      )));

      expect(formKey.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Choose what happens to this follow-up'), findsNWidgets(2));

      await tester.tap(find.byKey(const Key('follow-up-f1-keep')));
      await tester.tap(find.byKey(const Key('follow-up-f2-cancel')));
      await tester.pump();
      expect(formKey.currentState!.validate(), isFalse, reason: 'cancelled without a reason');
      await tester.pump();
      expect(find.text('Say why this follow-up is cancelled'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('follow-up-note-f2')), 'Seen at the referral hospital');
      await tester.pump();
      expect(formKey.currentState!.validate(), isTrue);

      final decisions = controller.decisionsFor(followUps).map((d) => d.toMap()).toList();
      expect(decisions, [
        {'actionId': 'f1', 'decision': 'keep'},
        {'actionId': 'f2', 'decision': 'cancel', 'note': 'Seen at the referral hospital'},
      ]);
    });

    testWidgets('a nurse is not offered Cancel', (tester) async {
      final controller = FollowUpDecisionsController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(host(FollowUpDecisionsSection(
        followUps: [_followUp('f1')],
        controller: controller,
        mayCancel: false,
      )));
      expect(find.byKey(const Key('follow-up-f1-keep')), findsOneWidget);
      expect(find.byKey(const Key('follow-up-f1-done')), findsOneWidget);
      expect(find.byKey(const Key('follow-up-f1-cancel')), findsNothing);
    });
  });

  group('the discharge', () {
    MockDatabaseService db() => MockDatabaseService()
      ..addClinicalActionForTest(_followUp('f1'))
      ..addClinicalActionForTest(_followUp('f2', title: 'Wound check'))
      ..addClinicalActionForTest(_followUp('other', encounterId: 'e0'))
      ..addClinicalActionForTest(_disposition('d1'));

    Future<void> discharge(MockDatabaseService db, List<FollowUpDecision>? decisions) =>
        db.executeEncounterDischarge(
          encounterId: 'e1',
          patientId: 'p1',
          dispositionOrderId: 'd1',
          disposition: EncounterDisposition.dischargeHome,
          execution: DispositionExecution(followUpDecisions: decisions),
          executedById: 'u1',
        );

    test('is refused with a follow-up undecided, before anything is written', () async {
      final mock = db();
      await expectLater(
        discharge(mock, const [FollowUpDecision(actionId: 'f1', decision: FollowUpDecisionKind.keep)]),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('Wound check'))),
      );
      final actions = await mock.getActionsForEncounterStream('e1').first;
      expect(actions.firstWhere((a) => a.id == 'd1').status, 'ordered');
    });

    test("keeps one on the patient, closes the other, leaves another visit's alone", () async {
      final mock = db();
      await discharge(mock, const [
        FollowUpDecision(actionId: 'f1', decision: FollowUpDecisionKind.keep),
        FollowUpDecision(actionId: 'f2', decision: FollowUpDecisionKind.cancel, note: 'Not indicated'),
      ]);
      final open = await mock.getOpenFollowUpsForPatientStream('p1').first;
      expect(open.map((f) => f.id).toSet(), {'f1', 'other'});
      final actions = await mock.getActionsForEncounterStream('e1').first;
      expect(actions.firstWhere((a) => a.id == 'f2').status, 'cancelled');
    });

    test('a cancel without a reason is refused', () async {
      await expectLater(
        discharge(db(), const [
          FollowUpDecision(actionId: 'f1', decision: FollowUpDecisionKind.keep),
          FollowUpDecision(actionId: 'f2', decision: FollowUpDecisionKind.cancel),
        ]),
        throwsA(isA<StateError>()),
      );
    });
  });

  testWidgets('OPD sign-off names the history not reviewed, and lets it be acknowledged', (tester) async {
    // Plain MockDatabaseService: nothing of the history has been reviewed.
    Get.put<DatabaseService>(MockDatabaseService());
    Get.put<AuthController>(_FakeAuth());
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        bottomNavigationBar: OpdDispositionSchedulingBar(
          encounter: ClinicalService(id: 'opd1', patientId: 'p1', type: ServiceType.opd, timestamp: _now),
          patient: Patient(
            id: 'p1',
            name: 'Amina Yusuf',
            dateOfBirth: DateTime(1990),
            nationalId: 'N1',
            gender: Gender.female,
            phoneNumbers: const [],
            createdAt: _now,
            updatedAt: _now,
          ),
          hasSignedNote: true,
          diagnoses: const ['Wound infection'],
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2 Weeks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete & Sign Off'));
    await tester.pumpAndSettle();
    expect(find.textContaining('History not reviewed: Allergies, Medications'), findsOneWidget);
    expect(find.byKey(const Key('opd-sign-off-acknowledge')), findsOneWidget);
  });

  testWidgets('OPD sign-off orders the disposition and carries it out, with the decisions',
      (tester) async {
    final db = _SignOffDb()..addClinicalActionForTest(_followUp('f1', encounterId: 'opd1'));
    Get.put<DatabaseService>(db);
    Get.put<AuthController>(_FakeAuth());
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final patient = Patient(
      allergyReviewedAt: DateTime.now(),
      id: 'p1',
      name: 'Amina Yusuf',
      dateOfBirth: DateTime(1990),
      nationalId: 'N1',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: _now,
      updatedAt: _now,
    );
    final encounter = ClinicalService(
      id: 'opd1',
      patientId: 'p1',
      type: ServiceType.opd,
      timestamp: _now,
      clinicId: 'c1',
      clinicName: 'Surgical OPD',
    );
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        bottomNavigationBar: OpdDispositionSchedulingBar(
          encounter: encounter,
          patient: patient,
          hasSignedNote: true,
          diagnoses: const ['Wound infection'],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Nothing is chosen for the clinician: sign-off waits for a follow-up.
    expect(find.byKey(const Key('opd-follow-up-required')), findsOneWidget);
    await tester.tap(find.text('Complete & Sign Off'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('follow-up-decisions')), findsNothing);

    await tester.tap(find.text('2 Weeks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete & Sign Off'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('follow-up-decisions')), findsOneWidget);

    // Undecided: the dialog stays.
    await tester.tap(find.byKey(const Key('opd-sign-off-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Choose what happens to this follow-up'), findsOneWidget);
    expect(db.placed, isEmpty);

    await tester.tap(find.byKey(const Key('follow-up-f1-keep')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('opd-sign-off-confirm')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    // The visit summary is offered for the patient; not this time.
    expect(find.byKey(const Key('opd-print-visit-summary')), findsOneWidget);
    await tester.tap(find.text('Not Now'));
    await tester.pumpAndSettle();

    final order = db.placed.single as DispositionActionOrder;
    expect(order.disposition, EncounterDisposition.scheduleOpd, reason: 'two weeks, as chosen');
    expect(order.targetClinicId, 'c1');
    expect(db.executedOrderId, 'disp-new');
    expect(db.executed!.followUpDecisions!.single.toMap(), {'actionId': 'f1', 'decision': 'keep'});
    expect(db.updatedEncounter, isFalse, reason: 'guard_encounter_transitions refuses that');
    // The plan given to the patient travels with the discharge, in its
    // transaction; the next visit opens with what it follows up.
    expect(db.executedSummary, startsWith('Follow-up: 2 Weeks'));
    expect(db.executedReason, 'Follow-up: Wound infection');
  });

  group('OPD sign-off checks', () {
    final patient = Patient(
      allergyReviewedAt: DateTime.now(),
      id: 'p1',
      name: 'Amina Yusuf',
      dateOfBirth: DateTime(1990),
      nationalId: 'N1',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: _now,
      updatedAt: _now,
    );
    final encounter = ClinicalService(
      id: 'opd1',
      patientId: 'p1',
      type: ServiceType.opd,
      timestamp: _now,
    );

    Future<_SignOffDb> pump(
      WidgetTester tester, {
      bool signed = false,
      int drafts = 0,
      List<String> diagnoses = const [],
    }) async {
      final db = _SignOffDb();
      Get.put<DatabaseService>(db);
      Get.put<AuthController>(_FakeAuth());
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          bottomNavigationBar: OpdDispositionSchedulingBar(
            encounter: encounter,
            patient: patient,
            hasSignedNote: signed,
            unsignedDraftCount: drafts,
            diagnoses: diagnoses,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discharge / Finished'));
      await tester.pumpAndSettle();
      return db;
    }

    testWidgets('an unsigned draft note stops sign-off before anything is asked', (tester) async {
      final db = await pump(tester, signed: true, drafts: 1, diagnoses: const ['Cellulitis']);
      await tester.tap(find.text('Complete & Sign Off'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('opd-sign-off-confirm')), findsNothing);
      expect(db.placed, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('no diagnosis stops sign-off before anything is asked', (tester) async {
      final db = await pump(tester, signed: true);
      await tester.tap(find.text('Complete & Sign Off'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('opd-sign-off-confirm')), findsNothing);
      expect(db.placed, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('no signed note is signed off only when the clinician says so', (tester) async {
      final db = await pump(tester, diagnoses: const ['Cellulitis']);
      await tester.tap(find.text('Complete & Sign Off'));
      await tester.pumpAndSettle();
      expect(find.text('No signed consultation note'), findsOneWidget);
      final confirm = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Sign Off & Complete'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(confirm.onPressed, isNull);

      await tester.tap(find.byKey(const Key('opd-sign-off-acknowledge')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('opd-sign-off-confirm')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      await tester.tap(find.text('Not Now'));
      await tester.pumpAndSettle();
      expect((db.placed.single as DispositionActionOrder).disposition,
          EncounterDisposition.dischargeHome);
      expect(db.executedReason, isNull, reason: 'nobody comes back');
    });
  });

  testWidgets('OPD escalation orders the disposition, then carries it out in the discharge dialog',
      (tester) async {
    final db = _SignOffDb();
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    Get.put(PatientController(PatientRepository(db)));
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final patient = Patient(
      allergyReviewedAt: DateTime.now(),
      id: 'p1',
      name: 'Amina Yusuf',
      dateOfBirth: DateTime(1990),
      nationalId: 'N1',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: _now,
      updatedAt: _now,
    );
    final encounter = ClinicalService(id: 'opd1', patientId: 'p1', type: ServiceType.opd, timestamp: _now);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        bottomNavigationBar: OpdDispositionSchedulingBar(encounter: encounter, patient: patient),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Escalate'));
    await tester.pumpAndSettle();
    // Admission is the default destination.
    expect(find.byKey(const Key('opd-escalate-inpatientAdmission')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('opd-escalate-reason')), 'Needs neurosurgery');
    await tester.tap(find.byKey(const Key('opd-escalate-confirm')));
    await tester.pumpAndSettle();

    final order = db.placed.single as DispositionActionOrder;
    expect(order.disposition, EncounterDisposition.inpatientAdmission);
    expect(order.isImmediate, isTrue);
    expect(order.transferReason, 'Needs neurosurgery');
    expect(db.updatedEncounter, isFalse, reason: 'guard_encounter_transitions refuses that');
    // Where the ward and bed, the checklist and the follow-ups are asked.
    final dialog = tester.widget<DischargeEncounterDialog>(find.byType(DischargeEncounterDialog));
    expect(dialog.pendingDispositionOrder.id, 'disp-new');
    expect(db.executedOrderId, isNull, reason: 'carried out from the dialog, not behind it');
  });

  group('signing off is one transaction', () {
    DispositionActionOrder order() => DispositionActionOrder(
          id: '',
          patientId: 'p1',
          encounterId: 'e1',
          planId: '',
          createdAt: _now,
          updatedAt: _now,
          disposition: EncounterDisposition.dischargeHome,
        );

    Future<List<DispositionActionOrder>> dispositions(MockDatabaseService db) async =>
        (await db.getActionsForEncounterStream('e1').first)
            .whereType<DispositionActionOrder>()
            .toList();

    test('the order placed is the one carried out', () async {
      final db = _SignOffDb();
      await db.signOffOpdVisit(
        encounterId: 'e1',
        patientId: 'p1',
        order: order(),
        executedById: 'u1',
      );
      expect(db.executedOrderId, 'disp-new');
    });

    test('a refused discharge leaves no order behind', () async {
      final db = _RefusingSignOffDb();
      await expectLater(
        db.signOffOpdVisit(
          encounterId: 'e1',
          patientId: 'p1',
          order: order(),
          executedById: 'u1',
        ),
        throwsA(isA<StateError>()),
      );
      expect(await dispositions(db), isEmpty);
    });
  });
}

/// Places as the sign-off double does, then refuses the discharge.
class _RefusingSignOffDb extends _SignOffDb {
  @override
  Future<void> executeEncounterDischarge({
    required String encounterId,
    required String patientId,
    required String dispositionOrderId,
    required EncounterDisposition disposition,
    DateTime? dischargeDateTime,
    String? dischargeSummary,
    bool isDaycare = false,
    bool isImmediate = true,
    DateTime? scheduledAdmissionDate,
    String? targetDepartment,
    String? wardId,
    String? wardName,
    String? bedNumber,
    String? transferReason,
    String? clinicId,
    String? clinicName,
    DateTime? opdFollowUpDate,
    String? opdReason,
    String? receivingFacility,
    DispositionExecution? execution,
    required String executedById,
  }) async =>
      throw StateError('Choose what happens to each open follow-up.');
}
