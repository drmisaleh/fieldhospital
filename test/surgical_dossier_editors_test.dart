import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/surgical_dossier_models.dart';
import 'package:icrc_fieldhospital/data/repositories/surgery_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/surgery/controllers/surgery_controller.dart';
import 'package:icrc_fieldhospital/ui/features/surgery/widgets/surgical_dossier_module_editors.dart';

/// Behaviour of the dossier's write dialogs.
///
/// These cover two rules that are easy to regress because both live in a
/// dialog's save handler rather than in a model:
///  * scoring a patient in PACU is an assessment, never a discharge;
///  * a flagged WHO risk must carry the plan that justifies the flag.
void main() {
  const surgeryId = 'surg_editor_1';
  const patientId = 'pat_editor_1';
  const encounterId = 'enc_editor_1';

  late DatabaseService db;
  late SurgeryRepository repo;
  late SurgeryController ctrl;

  setUp(() {
    Get.reset();
    db = MockDatabaseService();
    repo = SurgeryRepository(db);
    Get.put<AuthService>(MockAuthService());
    ctrl = Get.put<SurgeryController>(SurgeryController(repo));
  });

  tearDown(Get.reset);

  /// These dialogs lay out tightly, and flutter_test's stand-in font measures
  /// wider than the real one, so they overflow horizontally under test. That is
  /// a rendering artifact of the harness, not the behaviour under test, so only
  /// overflow errors are suppressed — everything else still fails the test.
  void ignoreLayoutOverflow() {
    final original = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('A RenderFlex overflowed')) {
        return;
      }
      original?.call(details);
    };
    addTearDown(() => FlutterError.onError = original);
  }

  /// Opens a dialog the way the app does — as a route — because the save
  /// handlers pop themselves when they finish.
  Future<void> openDialog(
    WidgetTester tester,
    void Function(BuildContext context) open,
  ) async {
    ignoreLayoutOverflow();
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => open(context),
              child: const Text('open dialog'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open dialog'));
    await tester.pumpAndSettle();
  }

  /// Pumps past the mock database's write latency and the success snackbar,
  /// so no timer is left pending when the test ends.
  Future<void> settleWrite(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  /// Runs repository work outside the fake clock. The mock database delays
  /// every write, and inside testWidgets that delay only advances when the
  /// tester pumps — awaiting it directly deadlocks the test.
  Future<T> real<T>(WidgetTester tester, Future<T> Function() body) async {
    final result = await tester.runAsync(body);
    return result as T;
  }

  group('PACU scoring never records a discharge', () {
    testWidgets('a full Aldrete score saves as an assessment only', (
      tester,
    ) async {
      await openDialog(
        tester,
        (context) => QuickAldreteModalDialog.show(
          context,
          surgeryId: surgeryId,
          patientId: patientId,
          encounterId: encounterId,
        ),
      );

      // Defaults are 2 across all five criteria, i.e. a discharge-ready 10/10.
      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Save PACU Score Only'),
      );
      await settleWrite(tester);

      final saved = await real(
        tester,
        () => repo.getPacuRecoveryRecord(surgeryId).first,
      );
      expect(saved, isNotNull);
      expect(saved!.aldreteDetails.totalScore, 10);
      expect(saved.aldreteDetails.isDischargeReady, isTrue);

      // The patient is scored, not discharged.
      expect(saved.dischargeTime, isNull);
      expect(saved.dischargeCriteriaMet, isFalse);
      expect(saved.dischargeAldreteScore, 0);
      expect(saved.admissionTime, isNotNull);
    });

    testWidgets('re-scoring does not move an existing discharge time', (
      tester,
    ) async {
      final dischargedAt = DateTime(2026, 3, 1, 9, 30);
      final existing = PacuRecoveryRecord(
        id: 'pacu_1',
        surgeryId: surgeryId,
        patientId: patientId,
        encounterId: encounterId,
        admissionTime: DateTime(2026, 3, 1, 8),
        dischargeTime: dischargedAt,
        dischargeAldreteScore: 9,
        dischargeCriteriaMet: true,
        createdAt: DateTime(2026, 3, 1, 8),
        updatedAt: DateTime(2026, 3, 1, 8),
      );
      await real(tester, () => repo.savePacuRecoveryRecord(existing));
      // Open the dialog on the stored record so it carries the stored version,
      // the way the dossier hands it over from the live stream.
      final stored = await real(
        tester,
        () => repo.getPacuRecoveryRecord(surgeryId).first,
      );

      await openDialog(
        tester,
        (context) => QuickAldreteModalDialog.show(
          context,
          existingRecord: stored,
          surgeryId: surgeryId,
          patientId: patientId,
          encounterId: encounterId,
        ),
      );

      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Save PACU Score Only'),
      );
      await settleWrite(tester);

      final saved = await real(
        tester,
        () => repo.getPacuRecoveryRecord(surgeryId).first,
      );
      expect(saved!.dischargeTime, dischargedAt);
      expect(saved.dischargeAldreteScore, 9);
    });
  });

  group('Sign Out reports the count sheet rather than a typed tick', () {
    Finder saveButton() =>
        find.widgetWithText(ElevatedButton, 'Save WHO Checklist');

    /// Ticks the four Sign Out steps that are still the team's to confirm.
    /// Counts are deliberately not among them any more.
    Future<void> completeSignOutSteps(WidgetTester tester) async {
      for (final label in [
        'Nurse Verbally Confirms Recorded Name of the Procedure',
        'Surgical Specimen Labeled Aloud (including patient name)',
        'Key Concerns for Recovery and Post-Op Management Reviewed',
      ]) {
        final tile = find.widgetWithText(CheckboxListTile, label);
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pump();
      }
    }

    Future<void> openSignOutTab(WidgetTester tester) async {
      await tester.tap(find.textContaining('3. Sign Out'));
      await tester.pumpAndSettle();
    }

    /// The dialog reads the count sheet through the controller's dossier
    /// streams, which the dossier binds when it opens the case.
    Future<void> bindCase(WidgetTester tester) async {
      ctrl.bindSurgicalDossier(surgeryId);
      await real(
        tester,
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    }

    testWidgets('counts cannot be ticked independently of the sheet', (
      tester,
    ) async {
      await bindCase(tester);
      await openDialog(
        tester,
        (context) => WhoChecklistFormDialog.show(
          context,
          surgeryId: surgeryId,
          patientId: patientId,
          encounterId: encounterId,
        ),
      );
      await openSignOutTab(tester);

      // There is no checkbox for counts at all — it reports the sheet.
      expect(
        find.widgetWithText(
          CheckboxListTile,
          'Instrument, Sponge, and Needle Counts are Correct & Reconciled',
        ),
        findsNothing,
      );
      expect(find.textContaining('No count sheet documented yet'), findsOneWidget);

      await completeSignOutSteps(tester);
      await tester.tap(saveButton());
      await settleWrite(tester);

      final saved = await real(
        tester,
        () => repo.getWhoChecklist(surgeryId).first,
      );
      // With no count sheet, Sign Out cannot claim the counts were correct,
      // and so cannot be complete.
      expect(saved!.signOut.countsCorrect, isFalse);
      expect(saved.signOutCompleted, isFalse);
    });

    testWidgets('a reconciled sheet lets Sign Out complete', (tester) async {
      await real(
        tester,
        () => repo.savePerioperativeNurseRecord(
          PerioperativeNurseRecord.seed(
            surgeryId: surgeryId,
            patientId: patientId,
            encounterId: encounterId,
          ).withCounts(const [
            SurgicalCountItem(
              itemName: 'Laparotomy Sponges',
              initialCount: 10,
              finalCount: 10,
            ),
          ]),
        ),
      );

      await bindCase(tester);
      await openDialog(
        tester,
        (context) => WhoChecklistFormDialog.show(
          context,
          surgeryId: surgeryId,
          patientId: patientId,
          encounterId: encounterId,
        ),
      );
      await openSignOutTab(tester);

      expect(find.textContaining('1 count items reconciled'), findsOneWidget);

      await completeSignOutSteps(tester);
      await tester.tap(saveButton());
      await settleWrite(tester);

      final saved = await real(
        tester,
        () => repo.getWhoChecklist(surgeryId).first,
      );
      expect(saved!.signOut.countsCorrect, isTrue);
      expect(saved.signOutCompleted, isTrue);
    });
  });

  group('Editing twice does not trip the conflict check', () {
    testWidgets('the anesthesia form preserves what it does not show', (
      tester,
    ) async {
      final existing = SurgicalAnesthesiaRecord(
        id: 'anes_1',
        surgeryId: surgeryId,
        patientId: patientId,
        encounterId: encounterId,
        asaGrade: 'ASA II',
        airwaySize: '7.5',
        intubationAttempts: 2,
        difficultAirway: true,
        extubationTime: DateTime(2026, 5, 1, 11, 20),
        postAnesthesiaPlan: 'Ward, O2 via nasal cannula',
        createdBy: 'Dr. Anaesthetist',
        createdAt: DateTime(2026, 5, 1, 9),
        updatedAt: DateTime(2026, 5, 1, 9),
      );
      await real(tester, () => repo.saveSurgicalAnesthesiaRecord(existing));
      final stored = await real(
        tester,
        () => repo.getSurgicalAnesthesiaRecord(surgeryId).first,
      );

      await openDialog(
        tester,
        (context) => AnesthesiaRecordFormDialog.show(
          context,
          existingRecord: stored,
          surgeryId: surgeryId,
          patientId: patientId,
          encounterId: encounterId,
        ),
      );

      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Save Anesthesia Record'),
      );
      await settleWrite(tester);

      final saved = await real(
        tester,
        () => repo.getSurgicalAnesthesiaRecord(surgeryId).first,
      );
      // The write was accepted rather than rejected as stale...
      expect(saved!.version, greaterThan(stored!.version));
      // ...and the fields this form never displays are still there.
      expect(saved.airwaySize, '7.5');
      expect(saved.intubationAttempts, 2);
      expect(saved.difficultAirway, isTrue);
      expect(saved.extubationTime, DateTime(2026, 5, 1, 11, 20));
      expect(saved.postAnesthesiaPlan, 'Ward, O2 via nasal cannula');
      expect(saved.createdBy, 'Dr. Anaesthetist');
    });
  });

  group('WHO checklist requires a plan for every flagged risk', () {
    Finder allergyCheckbox() => find.widgetWithText(
      CheckboxListTile,
      'Does Patient Have a Known Allergy?',
    );

    Finder saveButton() =>
        find.widgetWithText(ElevatedButton, 'Save WHO Checklist');

    testWidgets('flagging a risk with no plan blocks the save', (tester) async {
      await openDialog(
        tester,
        (context) => WhoChecklistFormDialog.show(
          context,
          surgeryId: surgeryId,
          patientId: patientId,
          encounterId: encounterId,
        ),
      );

      await tester.ensureVisible(allergyCheckbox());
      await tester.tap(allergyCheckbox());
      await tester.pump();

      await tester.tap(saveButton());
      await settleWrite(tester);

      expect(
        await real(tester, () => repo.getWhoChecklist(surgeryId).first),
        isNull,
      );
      expect(find.text('Required once this item is flagged'), findsOneWidget);
    });

    testWidgets('the plan is stored once it is supplied', (tester) async {
      await openDialog(
        tester,
        (context) => WhoChecklistFormDialog.show(
          context,
          surgeryId: surgeryId,
          patientId: patientId,
          encounterId: encounterId,
        ),
      );

      await tester.ensureVisible(allergyCheckbox());
      await tester.tap(allergyCheckbox());
      await tester.pump();

      await tester.enterText(
        find.widgetWithText(TextField, 'Allergy & management plan *'),
        'Penicillin - anaphylaxis. Cefazolin avoided, clindamycin given.',
      );
      await tester.pump();

      await tester.tap(saveButton());
      await settleWrite(tester);

      final saved = await real(
        tester,
        () => repo.getWhoChecklist(surgeryId).first,
      );
      expect(saved, isNotNull);
      expect(saved!.signIn.knownAllergy, isTrue);
      expect(
        saved.signIn.allergyDetails,
        'Penicillin - anaphylaxis. Cefazolin avoided, clindamycin given.',
      );
    });

    testWidgets('clearing the flag clears the plan it justified', (
      tester,
    ) async {
      final existing = WhoSurgicalChecklist(
        id: 'who_1',
        surgeryId: surgeryId,
        patientId: patientId,
        encounterId: encounterId,
        signIn: const SignInChecklist(
          knownAllergy: true,
          allergyDetails: 'Penicillin - anaphylaxis',
        ),
        createdAt: DateTime(2026, 3, 1),
        updatedAt: DateTime(2026, 3, 1),
      );
      await real(tester, () => repo.saveWhoChecklist(existing));
      // Open on the stored checklist so it carries the stored version.
      final stored = await real(
        tester,
        () => repo.getWhoChecklist(surgeryId).first,
      );

      await openDialog(
        tester,
        (context) => WhoChecklistFormDialog.show(
          context,
          existingChecklist: stored,
          surgeryId: surgeryId,
          patientId: patientId,
          encounterId: encounterId,
        ),
      );

      await tester.ensureVisible(allergyCheckbox());
      await tester.tap(allergyCheckbox());
      await tester.pump();

      await tester.tap(saveButton());
      await settleWrite(tester);

      final saved = await real(
        tester,
        () => repo.getWhoChecklist(surgeryId).first,
      );
      expect(saved!.signIn.knownAllergy, isFalse);
      // copyWith cannot write null, so a stale plan used to survive the
      // un-flagging and keep claiming an allergy that is no longer recorded.
      expect(saved.signIn.allergyDetails, isNull);
    });
  });
}
