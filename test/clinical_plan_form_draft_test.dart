import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/form_draft.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

/// The plan form used to be a dialog: leave it for any reason and everything
/// typed was gone. As a page it mirrors itself into the chart's draft store,
/// so navigating away - which disposes it, since go_router renders one page at
/// a time - and coming back restores it.
///
/// form_draft_test.dart covers the store itself; these cover the form's use of
/// it. "Navigating away" is replacing the form with another widget, which is
/// what the router does to it.
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  FormDraftStore drafts() => PatientScope.sessionFor('p1').drafts;

  final exits = <PlanFormExit>[];
  setUp(exits.clear);

  Future<void> openForm(WidgetTester tester, {String encounterId = 'e1'}) async {
    // Roomy enough for the form's header, body and footer without overflow.
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClinicalPlanForm(
            patientId: 'p1',
            encounterId: encounterId,
            onExit: exits.add,
          ),
        ),
      ),
    );
  }

  /// What the router does to the form when the clinician goes elsewhere.
  Future<void> navigateAway(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    // The last write is deferred to the end of the frame that disposed it.
    await tester.pump();
  }

  Finder firstField() => find.byType(TextField).first;

  testWidgets('what was typed survives leaving and coming back', (
    tester,
  ) async {
    await openForm(tester);
    await tester.enterText(firstField(), 'Sepsis bundle - day 1');
    await tester.pump();

    await navigateAway(tester);
    expect(
      drafts().hasUnsavedDrafts.value,
      isTrue,
      reason: 'the chart should report unsaved work while away',
    );

    await openForm(tester);
    expect(find.text('Sepsis bundle - day 1'), findsOneWidget);
  });

  testWidgets('a pre-filled field the clinician edited comes back edited', (
    tester,
  ) async {
    // Why the form does not use FormDraft.bindText: that lets a non-empty
    // controller win, and this form pre-fills the plan's title.
    await openForm(tester);
    final prefilled = find.byWidgetPredicate(
      (w) => w is TextField && (w.controller?.text.isNotEmpty ?? false),
    );
    expect(prefilled, findsWidgets);
    await tester.enterText(prefilled.first, 'Edited by clinician');
    await tester.pump();

    await navigateAway(tester);
    await openForm(tester);
    expect(find.text('Edited by clinician'), findsOneWidget);
  });

  testWidgets('opening the form and leaving untouched keeps no draft', (
    tester,
  ) async {
    await openForm(tester);
    await navigateAway(tester);

    expect(
      drafts().hasUnsavedDrafts.value,
      isFalse,
      reason: 'an untouched form is not unsaved work',
    );
  });

  testWidgets('Discard throws the draft away', (tester) async {
    await openForm(tester);
    await tester.enterText(firstField(), 'Not this plan');
    await tester.pump();

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    // Something is filled in, so it asks first.
    await tester.tap(find.byKey(const Key('discard-plan-confirm')));
    await tester.pump();

    expect(exits, [PlanFormExit.discarded]);
    await navigateAway(tester);
    expect(drafts().hasUnsavedDrafts.value, isFalse);

    await openForm(tester);
    expect(find.text('Not this plan'), findsNothing);
  });

  testWidgets('Close keeps the draft', (tester) async {
    await openForm(tester);
    await tester.enterText(firstField(), 'Back after the ward round');
    await tester.pump();

    await tester.tap(find.byTooltip('Close - your draft is kept'));
    await tester.pump();

    expect(exits, [PlanFormExit.keptDraft]);
    await navigateAway(tester);
    await openForm(tester);
    expect(find.text('Back after the ward round'), findsOneWidget);
  });

  testWidgets('drafts are per encounter', (tester) async {
    await openForm(tester);
    await tester.enterText(firstField(), 'For encounter e1');
    await tester.pump();
    await navigateAway(tester);

    await openForm(tester, encounterId: 'e2');
    expect(find.text('For encounter e1'), findsNothing);
  });

  /// Signs in as [role] from the offline role matrix, where doctors and
  /// surgeons may create plans and nurses may not.
  Future<AuthController> signInAs(WidgetTester tester, String role) async {
    Get.put<DatabaseService>(MockDatabaseService());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'Test Clinician',
      email: 't@x.org',
      role: role,
    );
    // The matrix loads asynchronously from onInit.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(auth.permissionsReady, isTrue, reason: 'roles did not load');
    return auth;
  }

  /// Past the mock database's write latency and any snackbar, so no timer
  /// is left pending when the test ends.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  group('saving needs createClinicalPlan', () {
    // The database refuses the insert anyway (RLS on `plans`); this is about
    // telling the clinician before the round trip, in words, and without
    // touching what they entered.

    /// Opens the form on Laboratory; [filled] picks a CBC at routine
    /// priority, which Save stages - the shortest path to a real save. Left
    /// empty, Save has nothing to place.
    Future<void> openToSave(WidgetTester tester, {bool filled = false}) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: ClinicalPlanForm(
              patientId: 'p1',
              encounterId: 'e1',
              onExit: exits.add,
            ),
          ),
        ),
      );
      if (filled) {
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('lab-priority-routine')));
        await tester.ensureVisible(find.text('CBC'));
        await tester.tap(find.text('CBC'));
        await tester.pumpAndSettle();
      }
    }


    Future<void> save(WidgetTester tester) =>
        tester.tap(find.text('Save & Dispatch Plan'));

    testWidgets('a role without it is told so and nothing is saved', (
      tester,
    ) async {
      await signInAs(tester, 'nurse');
      await openToSave(tester);

      await save(tester);
      await tester.pump();

      expect(find.text('Not permitted'), findsOneWidget);
      expect(exits, isEmpty, reason: 'the form must stay open');
      // Refused before auto-staging: staging would have changed the form and
      // so left a draft behind.
      expect(drafts().hasUnsavedDrafts.value, isFalse);
      await settle(tester);
    });

    testWidgets('a role with it saves', (tester) async {
      await signInAs(tester, 'doctor');
      await openToSave(tester, filled: true);

      await save(tester);
      await settle(tester);

      expect(find.text('Not permitted'), findsNothing);
      expect(exits, [PlanFormExit.saved]);
      expect(drafts().hasUnsavedDrafts.value, isFalse,
          reason: 'a saved plan leaves no draft to restore');
    });

    testWidgets('before permissions load it asks to wait, and does not save', (
      tester,
    ) async {
      final auth = await signInAs(tester, 'doctor');
      auth.rolesLoaded.value = false;
      await openToSave(tester);

      await save(tester);
      await tester.pump();

      expect(find.text('Please wait'), findsOneWidget);
      expect(exits, isEmpty);
      await settle(tester);
    });
  });

  testWidgets(
    'quick select menu button allows quickly switching action category',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final sections = <ActionCategory>[];
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: ClinicalPlanForm(
              patientId: 'p1',
              encounterId: 'e1',
              onSectionChanged: sections.add,
            ),
          ),
        ),
      );

      expect(find.text('Quick Select'), findsOneWidget);
      // Tap the fixed quick select menu button
      await tester.tap(find.text('Quick Select'));
      await tester.pumpAndSettle();

      // The popup menu displays the categories; tap Imaging / Radiology
      final radiologyItem = find.widgetWithText(
        PopupMenuItem<ActionCategory>,
        'Imaging / Radiology',
      );
      expect(radiologyItem, findsOneWidget);
      await tester.tap(radiologyItem);
      await tester.pumpAndSettle();

      // Verify category changed and form updates active category
      expect(sections, contains(ActionCategory.radiology));
      expect(find.byKey(const Key('imaging-study')), findsOneWidget);
    },
  );

  testWidgets(
    'allows editing a staged action in place without creating duplicates',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await signInAs(tester, 'doctor');

      await tester.pumpWidget(
        const GetMaterialApp(
          home: Scaffold(
            body: ClinicalPlanForm(
              patientId: 'p1',
              encounterId: 'e1',
            ),
          ),
        ),
      );

      // Default category is Laboratory. Choose a priority - none is chosen
      // for the clinician - and select CBC.
      await tester.tap(find.byKey(const Key('lab-priority-routine')));
      final cbcFinder = find.text('CBC');
      await tester.ensureVisible(cbcFinder);
      await tester.tap(cbcFinder);
      await tester.pumpAndSettle();

      // Add the laboratory action
      final addBtnFinder = find.text('Add Laboratory Action');
      await tester.ensureVisible(addBtnFinder);
      await tester.tap(addBtnFinder);
      await tester.pumpAndSettle();

      // Verify staged action exists in the plan
      expect(find.text('Actions in this Plan (1)'), findsOneWidget);
      expect(find.text('CBC'), findsAtLeastNWidgets(1));

      // Tap the Edit button for the staged action
      final editBtn = find.byTooltip('Edit Laboratory Action');
      await tester.ensureVisible(editBtn);
      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      // Verify editing banner and state
      expect(find.text('Editing Staged Laboratory Action'), findsOneWidget);
      expect(find.text('Update Laboratory Action'), findsOneWidget);
      expect(find.text('Cancel Edit'), findsAtLeastNWidgets(1));

      // Change priority to STAT
      final statChip = find.text('STAT');
      expect(statChip, findsAtLeastNWidgets(1));
      await tester.ensureVisible(statChip.first);
      await tester.tap(statChip.first);
      await tester.pumpAndSettle();

      // Tap Update Laboratory Action
      final updateBtn = find.text('Update Laboratory Action');
      await tester.ensureVisible(updateBtn);
      await tester.tap(updateBtn);
      await tester.pumpAndSettle();

      // Verify action was updated in place: count is still 1, priority is STAT
      expect(find.text('Actions in this Plan (1)'), findsOneWidget);
      expect(find.text('STAT'), findsAtLeastNWidgets(1));
      expect(find.text('Editing Staged Laboratory Action'), findsNothing);
      expect(find.text('Add Laboratory Action'), findsOneWidget);

      // Test cancel edit functionality
      final editBtnAgain = find.byTooltip('Edit Laboratory Action');
      await tester.ensureVisible(editBtnAgain);
      await tester.tap(editBtnAgain);
      await tester.pumpAndSettle();
      expect(find.text('Editing Staged Laboratory Action'), findsOneWidget);

      final cancelBtn = find.text('Cancel Edit').first;
      await tester.ensureVisible(cancelBtn);
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();
      expect(find.text('Editing Staged Laboratory Action'), findsNothing);
      expect(find.text('Add Laboratory Action'), findsOneWidget);
      expect(find.text('Actions in this Plan (1)'), findsOneWidget);
      await settle(tester);
    },
  );

  testWidgets(
    'selecting disposition category or action automatically chooses disposition plan',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await signInAs(tester, 'doctor');

      await tester.pumpWidget(
        const GetMaterialApp(
          home: Scaffold(
            body: ClinicalPlanForm(
              patientId: 'p1',
              encounterId: 'e1',
            ),
          ),
        ),
      );

      // Initially Plan Type is Initial Management Plan
      expect(find.text('Initial Management Plan'), findsAtLeastNWidgets(1));

      // Open Quick Select menu and select Disposition
      final quickSelect = find.text('Quick Select');
      await tester.ensureVisible(quickSelect);
      await tester.tap(quickSelect);
      await tester.pumpAndSettle();

      final dispItem = find.widgetWithText(
        PopupMenuItem<ActionCategory>,
        'Disposition / Referral',
      );
      expect(dispItem, findsOneWidget);
      await tester.tap(dispItem);
      await tester.pumpAndSettle();

      // Plan type and title must automatically become Disposition Plan
      expect(find.text('Disposition Plan'), findsAtLeastNWidgets(1));

      // Tap an option card in the disposition form (e.g. Inpatient Admission)
      final admitCard = find.text('Inpatient Admission');
      await tester.ensureVisible(admitCard);
      await tester.tap(admitCard);
      await tester.pumpAndSettle();

      expect(find.text('Disposition Plan'), findsAtLeastNWidgets(1));
      await settle(tester);
    },
  );

  testWidgets(
    'editing staged medication pre-fills old values and updates the action in place',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await signInAs(tester, 'doctor');

      await tester.pumpWidget(
        const GetMaterialApp(
          home: Scaffold(
            body: ClinicalPlanForm(
              patientId: 'p1',
              encounterId: 'e1',
            ),
          ),
        ),
      );

      // Open Quick Select menu and select Medication
      final quickSelect = find.text('Quick Select');
      await tester.ensureVisible(quickSelect);
      await tester.tap(quickSelect);
      await tester.pumpAndSettle();

      final medItem = find.widgetWithText(
        PopupMenuItem<ActionCategory>,
        'Medication',
      );
      expect(medItem, findsOneWidget);
      await tester.tap(medItem);
      await tester.pumpAndSettle();

      // Tap 'ADD' card to stage a new medication
      final addCard = find.byKey(const Key('med-action-add'));
      await tester.ensureVisible(addCard);
      await tester.tap(addCard);
      await tester.pumpAndSettle();

      // Dialog opens: select Paracetamol from catalog
      final paracetamolChip = find.text('Paracetamol');
      expect(paracetamolChip, findsOneWidget);
      await tester.tap(paracetamolChip);
      await tester.pumpAndSettle();

      // Submit staged medication
      final stageBtn = find.text('Stage Medication Order');
      expect(stageBtn, findsOneWidget);
      await tester.tap(stageBtn);
      await tester.pumpAndSettle();

      // Staged action appears in the plan
      expect(find.text('Actions in this Plan (1)'), findsOneWidget);
      expect(find.textContaining('Paracetamol'), findsAtLeastNWidgets(1));

      // Tap edit button on the staged medication action
      final editMedBtn = find.byTooltip('Edit Medication Action');
      expect(editMedBtn, findsOneWidget);
      await tester.tap(editMedBtn);
      await tester.pumpAndSettle();

      // Modal dialog should open pre-filled with the old medication values
      expect(find.text('Edit Medication in Plan'), findsOneWidget);
      expect(find.text('Paracetamol'), findsAtLeastNWidgets(1));
      expect(find.widgetWithText(TextFormField, '1'), findsAtLeastNWidgets(1));

      // Change dose from 1 to 2
      final doseField = find.widgetWithText(TextFormField, '1');
      await tester.enterText(doseField, '2');
      await tester.pumpAndSettle();

      // Submit update
      final updateMedBtn = find.text('Update Staged Medication');
      expect(updateMedBtn, findsOneWidget);
      await tester.tap(updateMedBtn);
      await tester.pumpAndSettle();

      // Verify staged action is updated in place
      expect(find.text('Actions in this Plan (1)'), findsOneWidget);
      expect(find.textContaining('Paracetamol 2 g'), findsAtLeastNWidgets(1));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
    },
  );

  testWidgets(
    'if patient has no initial management plan, it is available and selected by default',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await signInAs(tester, 'doctor');

      await tester.pumpWidget(
        const GetMaterialApp(
          home: Scaffold(
            body: ClinicalPlanForm(
              patientId: 'p_no_init',
              encounterId: 'e_no_init',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initial Management Plan is selected by default
      expect(find.text('Initial Management Plan'), findsAtLeastNWidgets(1));

      // Open Plan Type dropdown
      final planTypeDropdown = find.byKey(const ValueKey(PlanType.initialManagement));
      expect(planTypeDropdown, findsOneWidget);
      await tester.tap(planTypeDropdown);
      await tester.pumpAndSettle();

      // Initial Management Plan option is present in the menu
      expect(
        find.widgetWithText(DropdownMenuItem<PlanType>, 'Initial Management Plan'),
        findsAtLeastNWidgets(1),
      );
      await settle(tester);
    },
  );

  testWidgets(
    'if patient has an initial management plan, hide it from plan type menu and select Clinical Management Plan',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await signInAs(tester, 'doctor');

      await tester.pumpWidget(
        const GetMaterialApp(
          home: Scaffold(
            body: ClinicalPlanForm(
              patientId: 'p_has_init',
              encounterId: 'e_has_init',
              hasInitialManagementPlan: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Clinical Management Plan must be selected instead of Initial Management Plan
      expect(find.text('Clinical Management Plan'), findsAtLeastNWidgets(1));

      // Open Plan Type dropdown
      final planTypeDropdown = find.byKey(const ValueKey(PlanType.custom));
      expect(planTypeDropdown, findsOneWidget);
      await tester.tap(planTypeDropdown);
      await tester.pumpAndSettle();

      // Initial Management Plan must be hidden from the menu
      expect(
        find.widgetWithText(DropdownMenuItem<PlanType>, 'Initial Management Plan'),
        findsNothing,
      );

      // Clinical Management Plan is in the menu
      expect(
        find.widgetWithText(DropdownMenuItem<PlanType>, 'Clinical Management Plan'),
        findsAtLeastNWidgets(1),
      );
      await settle(tester);
    },
  );

  testWidgets(
    'if patient plans in database contain initial management plan, it dynamically hides it and selects Clinical Management Plan',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await signInAs(tester, 'doctor');

      // Seeded into the DatabaseService signInAs registers, which is the one
      // the form reads plans from. The mock delays its writes with a real
      // timer, which never fires in the widget test's fake time.
      final now = DateTime.now();
      await tester.runAsync(
        () => Get.find<DatabaseService>().createClinicalPlanWithActions(
          plan: ClinicalPlan(
            id: 'existing_init_plan',
            patientId: 'p_db_init',
            encounterId: 'e_db_init',
            title: 'Initial Management Plan',
            planType: PlanType.initialManagement,
            createdAt: now,
            updatedAt: now,
            status: PlanStatus.active,
          ),
          actions: [],
        ),
      );

      await tester.pumpWidget(
        const GetMaterialApp(
          home: Scaffold(
            body: ClinicalPlanForm(
              patientId: 'p_db_init',
              encounterId: 'e_db_init',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Clinical Management Plan must be selected
      expect(find.text('Clinical Management Plan'), findsAtLeastNWidgets(1));

      // Open dropdown
      final planTypeDropdown = find.byKey(const ValueKey(PlanType.custom));
      expect(planTypeDropdown, findsOneWidget);
      await tester.tap(planTypeDropdown);
      await tester.pumpAndSettle();

      // Initial Management Plan is hidden from the menu
      expect(
        find.widgetWithText(DropdownMenuItem<PlanType>, 'Initial Management Plan'),
        findsNothing,
      );
      await settle(tester);
    },
  );
}



