import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/care_order_kind.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/draft_persistence.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

/// The disk as SharedPreferences has it: what JSON cannot carry is dropped,
/// and what comes back is what jsonDecode makes of the rest.
class _JsonDisk extends InMemoryDraftPersistence {
  @override
  void write(String scope, Map<String, Map<String, Object?>> forms) {
    final safe = SharedPreferencesDraftPersistence.jsonSafeForms(forms);
    if (safe.isEmpty) {
      store.remove(scope);
      return;
    }
    final decoded = jsonDecode(jsonEncode(safe)) as Map<String, dynamic>;
    store[scope] = {
      for (final e in decoded.entries) e.key: Map<String, Object?>.from(e.value as Map),
    };
  }
}

/// Records each save, and loses the first answer after "committing" it, as
/// a dropped connection does.
class _FlakyDb extends MockDatabaseService {
  final requestIds = <String?>[];
  final created = <List<ClinicalAction>>[];
  int failuresLeft;

  _FlakyDb({this.failuresLeft = 0});

  @override
  Future<String> createClinicalPlanWithActions({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
    String? requestId,
  }) async {
    requestIds.add(requestId);
    created.add(actions);
    if (failuresLeft > 0) {
      failuresLeft--;
      throw StateError('The connection was lost');
    }
    return requestId ?? 'new-plan';
  }
}

final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

void main() {
  late DraftPersistence before;
  late _JsonDisk disk;

  setUp(() {
    before = DraftPersistence.instance;
    disk = _JsonDisk();
    DraftPersistence.instance = disk;
  });
  tearDown(() {
    DraftPersistence.instance = before;
    Get.reset();
  });

  /// A fresh run of the app over the same disk: new services, new sessions,
  /// and so a new draft store that can only read what reached the disk.
  Future<_FlakyDb> boot(WidgetTester tester, {_FlakyDb? db}) async {
    Get.reset();
    db ??= _FlakyDb();
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    return db;
  }

  final exits = <PlanFormExit>[];
  setUp(exits.clear);

  Future<void> openForm(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(
        body: ClinicalPlanForm(patientId: 'p1', encounterId: 'e1', onExit: exits.add),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> navigateAway(WidgetTester tester) async {
    await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> stageCbc(WidgetTester tester) async {
    await tapVisible(tester, find.byKey(const Key('lab-priority-routine')));
    await tapVisible(tester, find.text('CBC'));
    await tapVisible(tester, find.text('Add Laboratory Action'));
  }

  Future<void> stageParacetamol(WidgetTester tester) async {
    await tapVisible(tester, find.text('Quick Select'));
    await tester.tap(find.widgetWithText(PopupMenuItem<ActionCategory>, 'Medication'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byKey(const Key('med-action-add')));
    await tester.tap(find.text('Paracetamol'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stage Medication Order'));
    await tester.pumpAndSettle();
  }

  Future<void> holdUntilTheatre(WidgetTester tester) async {
    await tapVisible(tester, find.byKey(const Key('plan-hold-toggle')));
    await tester.tap(find.text('On arrival from theatre'));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) => tapVisible(tester, find.text('Save & Dispatch Plan'));

  group('a staged plan survives a restart', () {
    testWidgets('a lab, a medicine and the hold come back, and save as they were', (tester) async {
      await boot(tester);
      await openForm(tester);
      await stageCbc(tester);
      await stageParacetamol(tester);
      await holdUntilTheatre(tester);
      expect(find.text('Actions in this Plan (2)'), findsOneWidget);
      expect(find.text('Held: On arrival from theatre'), findsOneWidget);

      await navigateAway(tester);
      final state = disk.store['p1']?['plan:e1']?['state'];
      expect(state, isA<Map>(), reason: 'the draft must reach the disk as JSON');
      final stored = (state as Map)['stagedActions'] as List;
      expect(stored, hasLength(2));
      final storedMed = stored.firstWhere((a) => a['actionCategory'] == ActionCategory.medication.name);

      // The app is restarted: nothing in memory survives.
      final db = await boot(tester);
      await openForm(tester);
      expect(find.text('Actions in this Plan (2)'), findsOneWidget);
      expect(find.textContaining('Paracetamol'), findsAtLeastNWidgets(1));
      expect(find.text('Held: On arrival from theatre'), findsOneWidget,
          reason: 'a restored post-op plan must still be held');

      await save(tester);
      await settle(tester);
      expect(exits, [PlanFormExit.saved]);
      final saved = db.created.single;
      final lab = saved.whereType<LabActionOrder>().single;
      expect(lab.tests, ['CBC']);
      expect(lab.priority, ActionPriority.routine);
      expect(lab.isHeld, isTrue);
      expect(lab.holdUntil, 'On arrival from theatre');
      final med = saved.whereType<MedicationActionOrder>().single;
      expect(med.medication, contains('Paracetamol'));
      expect(med.isHeld, isFalse, reason: 'medicines start as written');
      expect(jsonEncode(stagedActionToDraft(med)), jsonEncode(storedMed),
          reason: 'the medicine saved is the one staged, field for field');
      expect(disk.store['p1']?['plan:e1'], isNull, reason: 'a saved plan leaves no draft');
    });
  });

  group('the staged-order codec', () {
    final at = DateTime(2026, 10, 7, 9, 30);
    ClinicalAction roundTrip(ClinicalAction a) =>
        stagedActionFromDraft(jsonDecode(jsonEncode(stagedActionToDraft(a))))!;
    String mapOf(ClinicalAction a) => jsonEncode(stagedActionToDraft(a));

    test('a timed, repeating lab comes back whole', () {
      final lab = LabActionOrder(
        id: 'l1',
        patientId: 'p1',
        encounterId: 'e1',
        planId: '',
        createdAt: at,
        updatedAt: at,
        priority: ActionPriority.urgent,
        status: 'requested',
        tests: const ['CBC', 'CRP'],
        clinicalNotes: 'Post-op day 1',
        drawAt: at.add(const Duration(hours: 12)),
        seriesId: 's1',
        seriesCount: 3,
        seriesEveryHours: 24,
      );
      final back = roundTrip(lab) as LabActionOrder;
      expect(back.tests, ['CBC', 'CRP']);
      expect(back.drawAt, lab.drawAt);
      expect(back.seriesCount, 3);
      expect(mapOf(back), mapOf(lab));
    });

    test('a care order keeps its kind and what it says', () {
      final care = NursingInstructionActionOrder(
        id: 'n1',
        patientId: 'p1',
        encounterId: 'e1',
        planId: '',
        createdAt: at,
        updatedAt: at,
        instruction: 'Nil by mouth',
        kind: CareOrderKind.values.first.wire,
        spec: CareSpec(CareOrderKind.values.first, from: at).toMap(),
      );
      final back = roundTrip(care) as NursingInstructionActionOrder;
      expect(back.kind, CareOrderKind.values.first.wire);
      expect(mapOf(back), mapOf(care));
    });

    test('something that is not an order is dropped, not thrown', () {
      expect(stagedActionFromDraft('nonsense'), isNull);
      expect(stagedActionFromDraft(null), isNull);
    });
  });

  group('one save, one id', () {
    testWidgets('a retry after a lost answer sends the same request id', (tester) async {
      final db = await boot(tester, db: _FlakyDb(failuresLeft: 1));
      await openForm(tester);
      await stageCbc(tester);

      await save(tester);
      await settle(tester);
      expect(exits, isEmpty, reason: 'the failed save keeps the form open');

      await save(tester);
      await settle(tester);
      expect(exits, [PlanFormExit.saved]);
      expect(db.requestIds, hasLength(2));
      expect(db.requestIds.first, matches(_uuid));
      expect(db.requestIds.last, db.requestIds.first,
          reason: 'the server answers the same id with the plan it already made');
    });

    testWidgets('changing what is saved after a failure is a new save', (tester) async {
      final db = await boot(tester, db: _FlakyDb(failuresLeft: 1));
      await openForm(tester);
      await stageCbc(tester);
      await save(tester);
      await settle(tester);

      final title = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == PlanType.initialManagement.displayName,
      );
      await tester.enterText(title.first, 'Sepsis bundle');
      await tester.pump();
      await save(tester);
      await settle(tester);

      expect(db.requestIds, hasLength(2));
      expect(db.requestIds.last, matches(_uuid));
      expect(db.requestIds.last, isNot(db.requestIds.first));
    });
  });

  group('Discard', () {
    testWidgets('on an untouched form leaves at once', (tester) async {
      await boot(tester);
      await openForm(tester);
      await tester.tap(find.byKey(const Key('plan-discard')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('discard-plan-dialog')), findsNothing);
      expect(exits, [PlanFormExit.discarded]);
    });

    testWidgets('with orders staged asks first, and Keep editing keeps them', (tester) async {
      await boot(tester);
      await openForm(tester);
      await stageCbc(tester);

      await tapVisible(tester, find.byKey(const Key('plan-discard')));
      expect(find.byKey(const Key('discard-plan-dialog')), findsOneWidget);
      expect(find.textContaining('1 staged order'), findsOneWidget);
      await tester.tap(find.byKey(const Key('discard-plan-keep')));
      await tester.pumpAndSettle();
      expect(exits, isEmpty);
      expect(find.text('Actions in this Plan (1)'), findsOneWidget);

      await tapVisible(tester, find.byKey(const Key('plan-discard')));
      await tester.tap(find.byKey(const Key('discard-plan-confirm')));
      await tester.pumpAndSettle();
      expect(exits, [PlanFormExit.discarded]);
      expect(PatientScope.sessionFor('p1').drafts.hasUnsavedDrafts.value, isFalse);
    });
  });

  group('typing', () {
    testWidgets('reaches the draft once the clinician pauses, without a rebuild per key', (tester) async {
      await boot(tester);
      await openForm(tester);
      final drafts = PatientScope.sessionFor('p1').drafts;

      await tester.enterText(find.byType(TextField).first, 'Ward round');
      await tester.pump(const Duration(milliseconds: 100));
      expect(drafts.hasUnsavedDrafts.value, isFalse, reason: 'still typing');

      await tester.pump(const Duration(milliseconds: 400));
      expect(drafts.hasUnsavedDrafts.value, isTrue);
    });

    testWidgets('a typed frequency still shows as its chip', (tester) async {
      await boot(tester);
      await openForm(tester);
      await tapVisible(tester, find.text('Quick Select'));
      await tester.tap(find.widgetWithText(PopupMenuItem<ActionCategory>, 'Monitoring'));
      await tester.pumpAndSettle();

      final field = find.byKey(const Key('monitoring-frequency-field'));
      await tester.ensureVisible(field);
      await tester.enterText(field, 'q2h');
      await tester.pump();
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('monitoring-frequency-q2h'))).selected, isTrue);
    });
  });
}
