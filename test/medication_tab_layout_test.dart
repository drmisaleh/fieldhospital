import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_medications_tab.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

/// The Medication tab: Given here or Take home, one at a time; on Given
/// here one page with filters (Due now, PRN, Infusions, Held) where there
/// were views and tabs inside tabs; each drug's changes in a menu on its
/// row; History in a sheet. It has to fit a phone and 200% text without
/// overflowing, and draw from the theme in the dark.
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  final now = DateTime.now();
  MedicationOrder order(
    String id, {
    MedicationOrderKind kind = MedicationOrderKind.administered,
    String route = 'IV',
    MedicationOrderStatus status = MedicationOrderStatus.active,
    MedicationSchedule schedule = const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8),
  }) =>
      MedicationOrder(
        id: id,
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: id,
        medicationName: id,
        dose: '1',
        unit: 'g',
        route: route,
        schedule: schedule,
        course: const MedicationCourse(kind: CourseKind.duration, durationDays: 7),
        startAt: now.subtract(const Duration(hours: 1)),
        createdAt: now,
        updatedAt: now,
        status: status,
        orderKind: kind,
        supplySource: kind == MedicationOrderKind.prescription ? PrescriptionSupply.pharmacy : null,
      );

  final patient = Patient(
    id: 'p1',
    name: 'Amina',
    dateOfBirth: DateTime(1990),
    nationalId: 'N1',
    gender: Gender.female,
    phoneNumbers: const [],
    createdAt: now,
    updatedAt: now,
  );
  ClinicalService visit(ServiceType type) => ClinicalService(id: 'e1', patientId: 'p1', type: type, timestamp: now);

  Future<void> pumpTab(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    double textScale = 1,
    ThemeData? theme,
    ServiceType type = ServiceType.admission,
  }) async {
    Get.put<DatabaseService>(MockDatabaseService());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
    await tester.pump(const Duration(milliseconds: 500));
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Bound before the tab is built, as the encounter view does.
    PatientScope.medicationsFor('p1').bindEncounter(patientId: 'p1', encounterId: 'e1');
    await tester.pumpWidget(GetMaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: PatientScope(
            patientId: 'p1',
            child: EncounterMedicationsTab(patient: patient, encounter: visit(type), canEdit: true),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    PatientScope.medicationsFor('p1').orders.assignAll([
      order('Ceftriaxone'),
      order('Metronidazole'),
      order('Enoxaparin', route: 'SC', status: MedicationOrderStatus.onHold),
      order('Morphine', schedule: const MedicationSchedule(kind: ScheduleKind.prn, minIntervalMinutes: 240)),
      order('Adrenaline', schedule: const MedicationSchedule(kind: ScheduleKind.oneTime)),
      order('Amoxicillin', kind: MedicationOrderKind.prescription, route: 'PO'),
      order('Piperacillin-tazobactam', status: MedicationOrderStatus.discontinued),
    ]);
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> filter(WidgetTester tester, String name) async {
    await tap(tester, find.byKey(const Key('mar-filter-open')));
    await tap(tester, find.byKey(ValueKey('mar-filter-$name')));
  }

  testWidgets('one header row: the pane, the filter, History and Add', (tester) async {
    await pumpTab(tester);
    expect(find.byKey(const Key('medication-pane')), findsOneWidget);
    expect(find.byKey(const Key('mar-filters')), findsOneWidget);
    expect(find.byKey(const Key('mar-history-open')), findsOneWidget);
    expect(find.byKey(const Key('mar-add')), findsOneWidget);
    for (final gone in ['ADJUST', 'HOLD', 'RESUME', 'STOP', 'Change', 'Action-Oriented View', 'MAR Audit History']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    // One row on a laptop: the switch, the filter, History and Add share a
    // line, where they took three.
    double middle(Key key) => tester.getCenter(find.byKey(key)).dy;
    final row = middle(const Key('mar-add'));
    for (final key in const [Key('medication-pane'), Key('mar-filter-open'), Key('mar-history-open')]) {
      expect(middle(key), closeTo(row, 2), reason: '$key');
    }
    expect(find.text('Show: All · 2 due'), findsNothing, reason: 'nothing is due in this chart yet');

    // The switch stays put when the pane changes.
    final before = tester.getTopLeft(find.byKey(const Key('medication-pane')));
    await tap(tester, find.textContaining('Take home'));
    expect(tester.getTopLeft(find.byKey(const Key('medication-pane'))), before);
    expect(middle(const Key('new-prescription')), closeTo(middle(const Key('medication-pane')), 2));
    await unmount(tester);
  });

  testWidgets("each drug's changes are in a menu on its row", (tester) async {
    await pumpTab(tester);
    await tap(tester, find.byKey(const ValueKey('mar-row-menu-Ceftriaxone')));
    for (final action in ['Titrate', 'Adjust', 'Hold', 'Stop']) {
      expect(find.widgetWithText(PopupMenuItem<String>, action), findsOneWidget, reason: action);
    }
    expect(find.widgetWithText(PopupMenuItem<String>, 'Resume'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await unmount(tester);
  });

  testWidgets('filters show one part of the chart, on the same page', (tester) async {
    await pumpTab(tester);
    final meds = PatientScope.medicationsFor('p1');

    await filter(tester, 'held');
    expect(meds.marFilter.value, MarFilter.held);
    expect(find.byKey(const ValueKey('mar-row-menu-Enoxaparin')), findsOneWidget);
    expect(find.byKey(const ValueKey('mar-row-menu-Ceftriaxone')), findsNothing);

    await filter(tester, 'prn');
    expect(find.byKey(const ValueKey('mar-row-menu-Morphine')), findsOneWidget);
    expect(find.byKey(const ValueKey('mar-row-menu-Ceftriaxone')), findsNothing);

    await filter(tester, 'due');
    expect(find.textContaining('Due now'), findsWidgets);
    expect(find.textContaining('Next 6 hours'), findsOneWidget);

    await filter(tester, 'all');
    expect(find.byKey(const ValueKey('mar-row-menu-Ceftriaxone')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a STAT card says what to give, why, and how long it has waited', (tester) async {
    await pumpTab(tester);
    final meds = PatientScope.medicationsFor('p1');
    final i = meds.orders.indexWhere((o) => o.id == 'Adrenaline');
    meds.orders[i] = meds.orders[i].copyWith(
      dose: '0.5',
      unit: 'mg',
      route: 'IM',
      indication: 'Anaphylaxis',
      allergyOverrideReason: 'No alternative',
    );
    await tester.pump(const Duration(seconds: 1));

    expect(find.byKey(const Key('mar-stat')), findsOneWidget);
    expect(find.text('STAT: give now'), findsOneWidget);
    expect(find.text('0.5 mg · IM · once, now'), findsOneWidget);
    expect(find.text('For: Anaphylaxis'), findsOneWidget);
    expect(find.text('Allergy overridden: No alternative'), findsOneWidget);

    // Ordered an hour ago: past half an hour, so it is red.
    final waiting = find.descendant(
      of: find.byKey(const ValueKey('mar-stat-waiting-Adrenaline')),
      matching: find.byType(Text),
    );
    expect(tester.widget<Text>(waiting).data, contains('waiting 1 h'));
    expect(tester.widget<Text>(waiting).style?.color, AppColors.light.danger);

    // On a laptop Give now sits beside the details, not under them.
    final give = tester.getCenter(find.byKey(const ValueKey('mar-stat-give-Adrenaline')));
    final dose = tester.getCenter(find.text('0.5 mg · IM · once, now'));
    expect(give.dx, greaterThan(dose.dx));
    await unmount(tester);
  });

  testWidgets('History opens over the chart, not as a tab', (tester) async {
    await pumpTab(tester);
    await tap(tester, find.byKey(const Key('mar-history-open')));
    expect(find.byKey(const Key('mar-history-sheet')), findsOneWidget);
    await tap(tester, find.byTooltip('Close'));
    expect(find.byKey(const Key('mar-history-sheet')), findsNothing);
    await unmount(tester);
  });

  testWidgets('History: doses by day with why one was held, and ended orders on their own page', (tester) async {
    await pumpTab(tester);
    final meds = PatientScope.medicationsFor('p1');
    MedicationAdministrationRecord dose(String id, AdministrationStatus status, DateTime at, {String? why}) =>
        MedicationAdministrationRecord(
          id: id,
          medicationOrderId: 'Ceftriaxone',
          patientId: 'p1',
          encounterId: 'e1',
          status: status,
          administeredTime: at,
          doseGiven: '1',
          administeredDoseUnit: 'g',
          routeUsed: 'IV',
          reasonNotGiven: why,
          createdAt: at,
        );
    final today = DateTime(now.year, now.month, now.day, 8);
    meds.administrations.assignAll([
      dose('d1', AdministrationStatus.given, today),
      dose('d2', AdministrationStatus.held, today.subtract(const Duration(days: 1)), why: 'Nil by mouth for theatre'),
    ]);
    meds.orders.add(order('Metoclopramide', status: MedicationOrderStatus.discontinued));
    await tester.pump(const Duration(seconds: 1));

    await tap(tester, find.byKey(const Key('mar-history-open')));
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Why: Nil by mouth for theatre'), findsOneWidget);
    // Newest first.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('mar-history-dose-d1'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('mar-history-dose-d2'))).dy),
    );

    // The status chips narrow the list.
    await tap(tester, find.byKey(const ValueKey('mar-history-status-held')));
    expect(find.byKey(const ValueKey('mar-history-dose-d1')), findsNothing);
    expect(find.byKey(const ValueKey('mar-history-dose-d2')), findsOneWidget);

    // Ended orders are a page of their own, not under every dose.
    await tap(tester, find.textContaining('Stopped and completed (2)'));
    expect(find.byKey(const Key('mar-history-orders')), findsOneWidget);
    expect(find.textContaining('Metoclopramide'), findsWidgets);
    expect(find.byKey(const Key('mar-history-doses')), findsNothing);
    await unmount(tester);
  });

  testWidgets('Given here and Take home are two panes, one at a time', (tester) async {
    await pumpTab(tester);
    expect(find.byKey(const ValueKey('prescription-Amoxicillin')), findsNothing);
    await tap(tester, find.text('Take home (1)'));
    expect(find.byKey(const ValueKey('prescription-Amoxicillin')), findsOneWidget);
    expect(find.byKey(const Key('mar-filters')), findsNothing);
    expect(PatientScope.medicationsFor('p1').pane.value, MedicationPane.home,
        reason: 'kept on the chart, so a tab switch does not lose it');
    await unmount(tester);
  });

  testWidgets('an OPD visit opens on Take home', (tester) async {
    await pumpTab(tester, type: ServiceType.opd);
    expect(find.byKey(const ValueKey('prescription-Amoxicillin')), findsOneWidget);
    expect(find.byKey(const Key('mar-filters')), findsNothing);
    await unmount(tester);
  });

  for (final (label, size, scale) in [
    ('a phone', const Size(360, 740), 1.0),
    ('a phone at 200% text', const Size(360, 740), 2.0),
    ('a laptop at 200% text', const Size(1280, 800), 2.0),
  ]) {
    testWidgets('fits $label without overflowing', (tester) async {
      final old = FlutterError.onError;
      final errors = <FlutterErrorDetails>[];
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = old);
      await pumpTab(tester, size: size, textScale: scale);
      for (final f in ['due', 'prn', 'held', 'all']) {
        await filter(tester, f);
      }
      await tap(tester, find.byKey(const Key('mar-history-open')));
      await tap(tester, find.textContaining('Stopped and completed'));
      await tap(tester, find.byTooltip('Close'));
      await tap(tester, find.textContaining('Take home'));
      FlutterError.onError = old;
      for (final d in errors) {
        debugPrint(d.toString());
      }
      expect(errors, isEmpty);
      await unmount(tester);
    });
  }

  testWidgets('draws its surfaces from the theme in the dark', (tester) async {
    await pumpTab(tester, theme: AppTheme.darkTheme);
    await tap(tester, find.textContaining('Take home'));
    final panel = tester.widget<Container>(find.byKey(const Key('prescriptions-panel')));
    final decoration = panel.decoration! as BoxDecoration;
    expect(decoration.color, AppColors.dark.card);
    await unmount(tester);
  });
}
