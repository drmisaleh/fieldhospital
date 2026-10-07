// What a nurse or doctor did not choose is not chosen for them: an
// infusion picked in the ER stays an infusion, a resumed infusion starts at
// the rate it was paused at, and a dose larger than ordered, or by another
// route, is asked about rather than charted on its own.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/administer_medication_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/infusion_action_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/unified_medication_form_dialog.dart';

void main() {
  setUp(() {
    Get.reset();
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put<PatientRepository>(PatientRepository(db));
    Get.put(PatientSessionRegistry());
  });

  final now = DateTime.now();
  MedicationOrder order({
    String dose = '1',
    String route = 'IV',
    MedicationSchedule schedule = const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8),
    MedicationOrderStatus status = MedicationOrderStatus.active,
    MedicationInfusionState? infusionState,
  }) =>
      MedicationOrder(
        id: 'o1',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Drug',
        medicationName: 'Drug',
        dose: dose,
        unit: 'g',
        route: route,
        schedule: schedule,
        startAt: now.subtract(const Duration(hours: 1)),
        createdAt: now,
        updatedAt: now,
        status: status,
        infusionState: infusionState,
      );

  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('in the ER, an infusion picked from the catalogue stays an infusion', (tester) async {
    bigScreen(tester);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: UnifiedMedicationFormDialog(
          patientId: 'p1',
          encounterId: 'e1',
          planId: 'plan1',
          isErEncounter: true,
          onSubmit: (order, {changes, adjustmentReason}) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final chip = find.text('Noradrenaline Infusion');
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    // A STAT used to win in the ER: the whole bag at once, no rate asked.
    expect(find.text('Initial Infusion Rate *'), findsOneWidget);
  });

  testWidgets('a resumed infusion starts at the rate it was paused at', (tester) async {
    bigScreen(tester);
    final paused = order(
      dose: '4',
      schedule: const MedicationSchedule(kind: ScheduleKind.continuous, infusionRate: '5 mL/hr'),
      status: MedicationOrderStatus.onHold,
      infusionState: const MedicationInfusionState(status: 'paused', pausedAtRate: '15 mL/hr'),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: InfusionActionDialog(
          order: paused,
          initialMode: InfusionActionMode.resume,
          onActionCompleted: ({
            required mode,
            required rate,
            administeredBy,
            administeredById,
            witness,
            witnessId,
            witnessAttestationId,
            lineSite,
            pumpChannel,
            rationale,
            vitalTrigger,
            bagVolumeMl,
            fluidLot,
            actionTime,
            notes,
          }) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, '15'), findsOneWidget,
        reason: 'the titrated rate, not the prescribed 5');
  });

  group('the dose dialog asks about what was not ordered', () {
    final captured = <String?>[];

    Future<void> pumpDialog(WidgetTester tester, MedicationOrder o) async {
      bigScreen(tester);
      captured.clear();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AdministerMedicationDialog(
            order: o,
            onDocumented: ({
              required AdministrationStatus status,
              required String doseGiven,
              required String routeUsed,
              String? administeredBy,
              String? administeredById,
              String? witnessId,
              String? witnessAttestationId,
              String? injectionSite,
              String? prnReason,
              String? preDoseAssessment,
              String? holdParameterReason,
              String? earlyReason,
              DateTime? actualTime,
              String? reasonNotGiven,
              String? notes,
              bool overrideHold = false,
              String? overrideReason,
            }) async {
              captured.add(notes);
              return true;
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> finalise(WidgetTester tester) async {
      final button = find.text('Finalize Administration');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets('more than ordered is confirmed first', (tester) async {
      await pumpDialog(tester, order(dose: '1'));
      final dose = find.byWidgetPredicate((w) => w is TextFormField && w.controller?.text == '1');
      await tester.enterText(dose.first, '2');
      await tester.pumpAndSettle();
      await finalise(tester);
      expect(find.text('More than ordered?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('overdose-correct')));
      await tester.pumpAndSettle();
      expect(captured, isEmpty, reason: 'nothing charted while it is corrected');

      await finalise(tester);
      await tester.tap(find.byKey(const Key('overdose-confirm')));
      await tester.pumpAndSettle();
      expect(captured.single, contains('Dose above the order confirmed'));
    });

    testWidgets('another route needs a reason', (tester) async {
      await pumpDialog(tester, order(route: 'IV'));
      await tester.enterText(find.byKey(const Key('administer-route')), 'PO');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('administer-route-reason')), findsOneWidget);
      await finalise(tester);
      expect(captured, isEmpty);
      expect(find.text('Say why the route differs from the order'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('administer-route-reason')), 'No IV access');
      await finalise(tester);
      expect(captured.single, contains('Route PO instead of IV: No IV access'));
    });
  });

  testWidgets('an injection asks where it went', (tester) async {
    bigScreen(tester);
    final sites = <String?>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AdministerMedicationDialog(
          order: order(route: 'SC'),
          onDocumented: ({
            required AdministrationStatus status,
            required String doseGiven,
            required String routeUsed,
            String? administeredBy,
            String? administeredById,
            String? witnessId,
            String? witnessAttestationId,
            String? injectionSite,
            String? prnReason,
            String? preDoseAssessment,
            String? holdParameterReason,
            String? earlyReason,
            DateTime? actualTime,
            String? reasonNotGiven,
            String? notes,
            bool overrideHold = false,
            String? overrideReason,
          }) async {
            sites.add(injectionSite);
            return true;
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final finalize = find.text('Finalize Administration');
    await tester.ensureVisible(finalize);
    await tester.tap(finalize);
    await tester.pumpAndSettle();
    expect(sites, isEmpty);
    expect(find.byKey(const Key('administer-site-missing')), findsOneWidget);

    final site = find.byKey(const ValueKey('administer-site-Abdomen, left'));
    await tester.ensureVisible(site);
    await tester.tap(site);
    await tester.pumpAndSettle();
    await tester.ensureVisible(finalize);
    await tester.tap(finalize);
    await tester.pumpAndSettle();
    expect(sites.single, 'Abdomen, left');
  });

  testWidgets('a dose given hours before its time asks why', (tester) async {
    bigScreen(tester);
    final o = order();
    final due = DateTime.now().add(const Duration(hours: 3));
    final early = <String?>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AdministerMedicationDialog(
          order: o,
          slot: MedicationChartSlot(
            order: o,
            occurrence: DoseOccurrence(
              id: 'occ',
              medicationOrderId: o.id,
              patientId: 'p1',
              encounterId: 'e1',
              scheduledDateTime: due,
              dose: o.dose,
              doseUnit: o.unit,
              route: o.route,
              createdAt: now,
            ),
            scheduledTime: due,
            shiftName: 'Afternoon',
            displayStatus: AdministrationStatus.scheduled,
          ),
          onDocumented: ({
            required AdministrationStatus status,
            required String doseGiven,
            required String routeUsed,
            String? administeredBy,
            String? administeredById,
            String? witnessId,
            String? witnessAttestationId,
            String? injectionSite,
            String? prnReason,
            String? preDoseAssessment,
            String? holdParameterReason,
            String? earlyReason,
            DateTime? actualTime,
            String? reasonNotGiven,
            String? notes,
            bool overrideHold = false,
            String? overrideReason,
          }) async {
            early.add(earlyReason);
            return true;
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('administer-early-reason')), findsOneWidget);
    final finalize = find.text('Finalize Administration');
    await tester.ensureVisible(finalize);
    await tester.tap(finalize);
    await tester.pumpAndSettle();
    expect(early, isEmpty);
    await tester.enterText(find.byKey(const Key('administer-early-reason')), 'Going to theatre');
    await tester.ensureVisible(finalize);
    await tester.tap(finalize);
    await tester.pumpAndSettle();
    expect(early.single, 'Going to theatre');
  });
}
