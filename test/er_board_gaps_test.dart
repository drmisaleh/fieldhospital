// The ER board had no allergy record in view, no way to give the STAT dose
// it had just ordered, no result beside an order and no sight of the visit's
// other notes: clinicians switched to the full chart for each. These tests
// defend what the board now carries.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_authorship.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/service_provider.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer_sheet.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/notes/encounter_note_row.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_stat_orders_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/give_medication_dose.dart';

final _t0 = DateTime(2026, 10, 8, 9);

final _patient = Patient(
  id: 'p-er-1',
  name: 'Emergency Patient',
  dateOfBirth: DateTime(1990, 1, 1),
  nationalId: 'N-ER-1',
  gender: Gender.male,
  phoneNumbers: const [],
  createdAt: _t0,
  updatedAt: _t0,
);

final _encounter = ClinicalService(
  id: 'enc-er-1',
  patientId: 'p-er-1',
  type: ServiceType.er,
  timestamp: _t0,
  triageLevel: ErTriageLevel.immediate,
);

class _FakeAuthController extends GetxController implements AuthController {
  final Set<String> granted;
  _FakeAuthController(this.granted);

  @override
  final Rxn<UserProfile> user = Rxn<UserProfile>(
    UserProfile(uid: 'u1', name: 'Dr. ER', email: 'er@x.org', role: 'doctor'),
  );

  @override
  bool can(dynamic permission) => granted.contains(permission);

  @override
  String getUserName(String? idOrName, {String fallback = 'N/A'}) => fallback;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MedicationOrder _statMorphine() => MedicationOrder(
  id: 'm-stat',
  patientId: 'p-er-1',
  encounterId: 'enc-er-1',
  planId: 'plan-1',
  medicationId: 'Morphine',
  medicationName: 'Morphine',
  dose: '5',
  unit: 'mg',
  route: 'IV',
  schedule: const MedicationSchedule(kind: ScheduleKind.oneTime),
  priority: ActionPriority.stat,
  startAt: _t0,
  createdAt: _t0,
  updatedAt: _t0,
);

MedicationChartProjection _projection(List<MedicationOrder> stat) =>
    MedicationChartProjection(
      activeOrders: stat,
      allOccurrences: const [],
      morningSlots: const [],
      afternoonSlots: const [],
      eveningSlots: const [],
      dueNowSlots: const [],
      upcomingSlots: const [],
      prnOrders: const [],
      statOrders: stat,
      continuousOrders: const [],
      marHistory: const [],
    );

MedicationAdministrationRecord _given(String orderId) =>
    MedicationAdministrationRecord(
      id: 'mar-1',
      medicationOrderId: orderId,
      patientId: 'p-er-1',
      encounterId: 'enc-er-1',
      administeredTime: _t0,
      doseGiven: '5',
      administeredDoseUnit: 'mg',
      routeUsed: 'IV',
      status: AdministrationStatus.given,
      createdAt: _t0,
    );

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  test('a STAT dose is owed until a dose is charted as given', () {
    Get.put<DatabaseService>(MockDatabaseService());
    final meds = MedicationController();
    final order = _statMorphine();
    final projection = _projection([order]);
    expect(pendingStatDoses(meds, projection).map((o) => o.id), ['m-stat']);

    meds.administrations.add(_given(order.id));
    expect(pendingStatDoses(meds, projection), isEmpty);
  });

  group('the ER order tracker', () {
    Future<MedicationController> pump(
      WidgetTester tester, {
      required List<ClinicalAction> actions,
      Set<String> granted = const {
        AppPermissions.administerMedication,
        AppPermissions.createClinicalPlan,
      },
      List<LabResult> labResults = const [],
      bool canEdit = true,
    }) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      Get.put<PatientRepository>(PatientRepository(db));
      Get.put<AuthController>(_FakeAuthController(granted));
      final registry = Get.put(PatientSessionRegistry());
      final meds = registry.session(_patient.id).medications;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: ErStatOrdersPanel(
                encounter: _encounter,
                patient: _patient,
                actions: actions,
                labResults: labResults,
                canEdit: canEdit,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return meds;
    }

    testWidgets('offers Give now under a STAT dose not yet given, and only '
        'until it is', (tester) async {
      final order = _statMorphine();
      final meds = await pump(
        tester,
        actions: [MedicationActionOrder.fromMedicationOrder(order)],
      );
      // Nothing to give before the medication chart has projected.
      expect(find.byKey(const ValueKey('er-give-m-stat')), findsNothing);

      meds.chartProjection.value = _projection([order]);
      await tester.pump();
      expect(find.byKey(const ValueKey('er-give-m-stat')), findsOneWidget);

      meds.administrations.add(_given(order.id));
      await tester.pump();
      expect(find.byKey(const ValueKey('er-give-m-stat')), findsNothing);
    });

    testWidgets('does not offer it to whoever may not give medication', (
      tester,
    ) async {
      final order = _statMorphine();
      final meds = await pump(
        tester,
        actions: [MedicationActionOrder.fromMedicationOrder(order)],
        granted: const {AppPermissions.createClinicalPlan},
      );
      meds.chartProjection.value = _projection([order]);
      await tester.pump();
      expect(find.byKey(const ValueKey('er-give-m-stat')), findsNothing);
    });

    testWidgets('does not offer it on a closed visit', (tester) async {
      final order = _statMorphine();
      final meds = await pump(
        tester,
        actions: [MedicationActionOrder.fromMedicationOrder(order)],
        canEdit: false,
      );
      meds.chartProjection.value = _projection([order]);
      await tester.pump();
      expect(find.byKey(const ValueKey('er-give-m-stat')), findsNothing);
    });

    testWidgets('shows a lab order\'s result, and calls out a critical one', (
      tester,
    ) async {
      final lab = LabActionOrder(
        id: 'lab-1',
        encounterId: _encounter.id,
        patientId: _patient.id,
        planId: 'plan-1',
        tests: const ['Potassium'],
        priority: ActionPriority.stat,
        status: 'resulted',
        createdAt: _t0,
        updatedAt: _t0,
      );
      await pump(
        tester,
        actions: [lab],
        labResults: [
          LabResult(
            id: 'r1',
            actionId: 'lab-1',
            patientId: _patient.id,
            encounterId: _encounter.id,
            componentCode: 'K',
            componentName: 'Potassium',
            textValue: '6.9',
            unit: 'mmol/L',
            flag: LabResultFlag.criticalHigh,
            numericValue: 6.9,
            reportedAt: _t0,
            createdAt: _t0,
          ),
        ],
      );
      expect(find.byKey(const Key('er-order-lab-1')), findsOneWidget);
      expect(find.textContaining('6.9', findRichText: true), findsWidgets);
      expect(find.textContaining('Critical', findRichText: true), findsWidgets);
    });
  });

  testWidgets('the visit\'s other notes: newest first, without the withdrawn '
      'or the board\'s own, and the rest a tap away', (tester) async {
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put<PatientRepository>(PatientRepository(db));
    final registry = Get.put(PatientSessionRegistry());
    final author = ClinicalAuthor.of(
      UserProfile(
        uid: '11111111-1111-4111-8111-111111111111',
        name: 'Dr. ER',
        email: 'er@x.org',
        role: 'doctor',
      ),
    )!;
    ClinicalEntry note(String id, int minutes, ClinicalNoteStatus status) =>
        blankNoteDraft(
          type: ClinicalEntryType.clinicalProgress,
          typeCode: 'clinicalProgress',
          encounterId: _encounter.id,
          patientId: _patient.id,
          author: author,
        )!.copyWith(
          id: id,
          createdAt: _t0.add(Duration(minutes: minutes)),
          status: status,
        );
    registry.current.selectedEncounterClinicalEntries.addAll([
      note('older', 10, ClinicalNoteStatus.signed),
      note('newest', 40, ClinicalNoteStatus.signed),
      note('middle', 20, ClinicalNoteStatus.draft),
      note('withdrawn', 50, ClinicalNoteStatus.enteredInError),
      note('own-draft', 60, ClinicalNoteStatus.draft),
    ]);
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: EncounterRecentNotes(
            encounterId: _encounter.id,
            limit: 2,
            // The newest draft of the type is the board composer's own.
            inPlaceType: ClinicalEntryType.clinicalProgress,
            onOpenNotes: () => opened++,
          ),
        ),
      ),
    );
    await tester.pump();

    Offset at(String id) =>
        tester.getTopLeft(find.byKey(ValueKey('encounter-note-$id')));
    expect(at('newest').dy, lessThan(at('middle').dy));
    expect(find.byKey(const ValueKey('encounter-note-older')), findsNothing,
        reason: 'past the limit');
    expect(find.byKey(const ValueKey('encounter-note-withdrawn')), findsNothing);
    expect(find.byKey(const ValueKey('encounter-note-own-draft')), findsNothing);
    // Three listable, two shown.
    expect(find.text('All 3 notes'), findsOneWidget);

    // All of them are in the Notes panel.
    await tester.tap(find.byKey(const Key('encounter-recent-notes-all')));
    expect(opened, 1);
  });

  group('a signed note on a board', () {
    final author = ClinicalAuthor.of(
      UserProfile(
        uid: '11111111-1111-4111-8111-111111111111',
        name: 'Dr. OPD',
        email: 'opd@x.org',
        role: 'doctor',
      ),
    )!;
    ClinicalEntry note(
      String id,
      int minutes, {
      String? parent,
      ClinicalNoteStatus status = ClinicalNoteStatus.signed,
    }) =>
        blankNoteDraft(
          type: ClinicalEntryType.clinicalProgress,
          typeCode: 'clinicalProgress',
          encounterId: _encounter.id,
          patientId: _patient.id,
          author: author,
        )!.copyWith(
          id: id,
          createdAt: _t0.add(Duration(minutes: minutes)),
          status: status,
          parentNoteId: parent,
        );

    Future<void> pump(WidgetTester tester, List<ClinicalEntry> notes) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      Get.put<ServiceProvider>(_FakeServiceProvider(db));
      Get.put<PatientRepository>(PatientRepository(db));
      Get.put<AuthController>(
        _FakeAuthController(const {AppPermissions.enterProgressNote}),
      );
      final registry = Get.put(PatientSessionRegistry());
      registry.current.selectedEncounterClinicalEntries.addAll(notes);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: EncounterRecentNotes(
              encounterId: _encounter.id,
              inPlaceType: ClinicalEntryType.clinicalProgress,
              onOpenNotes: () {},
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('is listed once signed, with its addenda under it in order', (
      tester,
    ) async {
      await pump(tester, [
        note('soap', 10),
        note('second-addendum', 40, parent: 'soap'),
        note('first-addendum', 30, parent: 'soap'),
        note('nurse', 20),
      ]);
      double y(String id) => tester
          .getTopLeft(find.byKey(ValueKey('encounter-note-$id')))
          .dy;
      // The nurse's note is newer, so first; the SOAP note's addenda follow
      // it, oldest first, and do not count as notes of their own.
      expect(y('nurse'), lessThan(y('soap')));
      expect(y('soap'), lessThan(y('first-addendum')));
      expect(y('first-addendum'), lessThan(y('second-addendum')));
      expect(find.text('Addendum'), findsNWidgets(2));
      expect(find.text('2'), findsOneWidget, reason: 'two notes, not four');
    });

    testWidgets('opens to be read where it is, not on another screen', (
      tester,
    ) async {
      await pump(tester, [note('soap', 10)]);
      await tester.tap(find.byKey(const ValueKey('encounter-note-soap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ClinicalNoteComposerSheet), findsOneWidget);
    });
  });
}

class _FakeServiceProvider extends GetxController implements ServiceProvider {
  final DatabaseService _db;
  _FakeServiceProvider(this._db);

  @override
  DatabaseService get db => _db;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
