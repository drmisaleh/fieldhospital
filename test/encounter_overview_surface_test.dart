// The Overview tab is now a list of descriptors rendered by a generic grid, and
// the thing that refactor can quietly break is the one thing the descriptors do
// not describe: the bodies are not pure. They call Get.find, and they read
// PatientScope.of(context) during build (see §2.2 of
// docs/customisable-widget-surfaces-design.md). Hoisting one out of the chart
// tree, or building one for measurement, breaks it.
//
// So this pumps the real registry with the real bodies. It is the guard that a
// later widget cannot be added in a way the grid cannot render.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/surgery_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/overview/encounter_overview_widgets.dart';
import 'package:icrc_fieldhospital/ui/features/surgery/controllers/surgery_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_widget.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/widgets/surface_grid.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

final _created = DateTime(2026, 9, 23);

final _patient = Patient(
  id: 'pt-overview-1',
  name: 'Overview Patient',
  dateOfBirth: DateTime(1990, 1, 1),
  nationalId: 'N-overview-1',
  gender: Gender.male,
  phoneNumbers: const [],
  createdAt: _created,
  updatedAt: _created,
);

ClinicalService _encounter({DateTime? discharged}) => ClinicalService(
      id: 'enc-overview-1',
      patientId: _patient.id,
      type: ServiceType.admission,
      timestamp: _created,
      admissionDateTime: _created,
      dischargeDateTime: discharged,
    );

void main() {
  late PatientController patientCtrl;
  late AuthController authCtrl;

  setUp(() {
    Get.reset();
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put<AuthService>(MockAuthService());
    Get.put<PatientRepository>(PatientRepository(db));
    Get.put<PatientSessionRegistry>(PatientSessionRegistry());
    Get.put<DashboardController>(DashboardController());
    Get.put<SurgeryController>(SurgeryController(SurgeryRepository(db)));
    authCtrl = Get.put<AuthController>(AuthController(AuthRepository(MockAuthService())));
    patientCtrl = Get.put<PatientController>(PatientController(Get.find<PatientRepository>()));
    patientCtrl.patients.assignAll([_patient]);
    patientCtrl.allEncounters.assignAll([_encounter()]);
  });

  tearDown(Get.reset);

  EncounterOverviewArgs argsFor(ClinicalService encounter) =>
      EncounterOverviewArgs(
        patient: _patient,
        encounter: encounter,
        canEdit: true,
        patientCtrl: patientCtrl,
        authCtrl: authCtrl,
        timelineEvents: const [],
        onGoToTab: (_) {},
      );

  /// Mirrors how the chart hosts the surface: inside a PatientScope, inside a
  /// scrolling page with the same 1400 cap, so nothing here is rendered in a
  /// friendlier tree than the real one.
  Future<void> pumpSurface(
    WidgetTester tester, {
    required Widget child,
    Size size = const Size(1300, 2400),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(
        body: PatientScope(
          patientId: _patient.id,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1400),
                child: child,
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  Widget grid(ClinicalService encounter) => SurfaceGrid<EncounterOverviewArgs>(
        registry: EncounterOverviewWidgets.instance,
        args: argsFor(encounter),
        placements: EncounterOverviewWidgets.instance.universalDefault,
      );

  testWidgets('the default arrangement renders the whole overview',
      (tester) async {
    await pumpSurface(tester, child: grid(_encounter()));

    expect(tester.takeException(), isNull);
    // One landmark from each block that is visible on an open encounter.
    expect(find.textContaining('CLINICAL STATUS'), findsWidgets);
    expect(find.textContaining('Allergies'), findsWidgets);
    expect(find.text('RECENT ACTIVITY'), findsOneWidget);
    expect(find.text('PENDING ACTIONS'), findsOneWidget);
  });

  testWidgets('the discharge summary is absent while the patient is still in',
      (tester) async {
    await pumpSurface(tester, child: grid(_encounter()));

    expect(find.text('Discharge & Disposition Summary'), findsNothing);
  });

  testWidgets('the discharge summary appears once the encounter is closed',
      (tester) async {
    await pumpSurface(tester, child: grid(_encounter(discharged: _created)));

    expect(find.text('Discharge & Disposition Summary'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('specialty lenses stay out when no module is attached',
      (tester) async {
    await pumpSurface(tester, child: grid(_encounter()));

    expect(find.text('SPECIALTY CARE MODULES'), findsNothing);
  });

  testWidgets('every registered body renders beside another card',
      (tester) async {
    // Which widgets share a row is the clinician's choice at runtime, so every
    // body has to survive every arrangement. This is not hypothetical: an
    // earlier version of the grid squared rows up with IntrinsicHeight, which
    // measures its children, and `clinical_status` contains a LayoutBuilder —
    // which refuses to be measured. It only rendered because that widget
    // happens to be pinned full width. Resizing it would have thrown.
    final registry = EncounterOverviewWidgets.instance;
    final encounter = _encounter(discharged: _created);

    for (final w in registry.widgets) {
      await pumpSurface(
        tester,
        child: SurfaceGrid<EncounterOverviewArgs>(
          registry: registry,
          args: argsFor(encounter),
          placements: [
            SurfacePlacement(widgetId: w.id, colSpan: 6, rowSpan: w.defaultRowSpan),
            const SurfacePlacement(
                widgetId: 'visit_metadata', colSpan: 6, rowSpan: 1),
          ],
        ),
      );
      expect(tester.takeException(), isNull,
          reason: '${w.id} must render on a row it shares');
    }
  });

  group('the stack point is exactly where the old tab had it', () {
    // The old tab fused recent activity and pending actions with
    // `LayoutBuilder(isWide: constraints.maxWidth >= 850)`. The grid measures
    // the same inner constraint, and AppBreakpoints.phone is 850 for this
    // reason — so no window width renders differently than it did before.
    /// Excludes the vitals card below tablet width, and only for that reason:
    /// `encounter_vitals_section.dart` overflows on a chart narrower than about
    /// 420 pixels, from its own fixed three-across grid and its tab labels. That
    /// predates this grid — the width it is handed here is the same width the
    /// old `Column` handed it — and retiring those fixed sizes is the follow-up
    /// named in §5.8 of the design doc. Including it would make this test fail
    /// for a reason that has nothing to do with where the stack point is.
    Future<bool> sideBySide(WidgetTester tester, double surfaceWidth) async {
      final registry = EncounterOverviewWidgets.instance;
      final placements = surfaceWidth < 500
          ? registry.universalDefault
              .where((p) => p.widgetId != 'vitals')
              .toList()
          : registry.universalDefault;
      await pumpSurface(
        tester,
        child: SurfaceGrid<EncounterOverviewArgs>(
          registry: registry,
          args: argsFor(_encounter()),
          placements: placements,
        ),
        size: Size(surfaceWidth, 2400),
      );
      final activity = tester.getTopLeft(find.text('RECENT ACTIVITY'));
      final pending = tester.getTopLeft(find.text('PENDING ACTIONS'));
      return activity.dy == pending.dy;
    }

    testWidgets('side by side on a ward desktop', (tester) async {
      expect(await sideBySide(tester, 1300), isTrue);
    });

    testWidgets('still side by side just above the old threshold',
        (tester) async {
      // 900 less the page's 16px padding each side is 868, over 850.
      expect(await sideBySide(tester, 900), isTrue);
    });

    testWidgets('stacked just below it', (tester) async {
      // 870 less the same padding is 838, under 850.
      expect(await sideBySide(tester, 870), isFalse);
    });

    testWidgets('stacked on a phone', (tester) async {
      expect(await sideBySide(tester, 420), isFalse);
    });
  });

  testWidgets('a stacked card fills the row it is alone on', (tester) async {
    // Scaling spans rather than clamping them is what buys this. Clamped, the
    // 6/6 pair would sit one per row at three quarters width with dead space.
    final registry = EncounterOverviewWidgets.instance;
    await pumpSurface(
      tester,
      child: SurfaceGrid<EncounterOverviewArgs>(
        registry: registry,
        args: argsFor(_encounter()),
        // Vitals left out for the reason given above: its own overflow at this
        // width would drown out the claim being made here.
        placements: registry.universalDefault
            .where((p) => p.widgetId != 'vitals')
            .toList(),
      ),
      size: const Size(420, 2400),
    );

    final card = tester.getSize(
        find.byKey(const ValueKey('surface_card_pending_actions')));
    final page = tester.getSize(find.byType(SingleChildScrollView));

    expect(card.width, closeTo(page.width - 32, 1),
        reason: 'full width less the page padding, with nothing left over');
  });

  testWidgets('the surface holds its own arrangement, not the tab\'s old order',
      (tester) async {
    // Proves the order really comes from the registry: reverse it and the
    // rendering follows, which a hardcoded Column could not do.
    final registry = EncounterOverviewWidgets.instance;
    final reversed = registry.universalDefault.reversed.toList();

    await pumpSurface(
      tester,
      child: SurfaceGrid<EncounterOverviewArgs>(
        registry: registry,
        args: argsFor(_encounter()),
        placements: reversed,
      ),
    );

    // The two still share a row at 6/6, so the reversal shows up across the
    // row rather than down the page: pending actions moves to the left.
    final activity = tester.getTopLeft(find.text('RECENT ACTIVITY'));
    final pending = tester.getTopLeft(find.text('PENDING ACTIONS'));
    expect(pending.dx, lessThan(activity.dx),
        reason: 'reversed order must put pending actions before recent activity');
  });

  test('the pinned widget cannot be removed, and neither can pending actions',
      () {
    final required =
        EncounterOverviewWidgets.instance.nonRemovableMetas.map((m) => m.id);

    expect(required, containsAll(<String>['clinical_status', 'pending_actions']));
    expect(EncounterOverviewWidgets.instance.pinnedMeta?.removable, isFalse);
  });

  test('every widget declares a column minimum it can actually survive', () {
    // The lens cards are a fixed 280px wide and the vitals grid is a fixed
    // three-across Row; both look broken rather than cramped below a point.
    for (final w in EncounterOverviewWidgets.instance.widgets) {
      expect(w.minColSpan, greaterThanOrEqualTo(1));
      expect(w.minColSpan, lessThanOrEqualTo(w.defaultColSpan));
    }
    final byId = {
      for (final w in EncounterOverviewWidgets.instance.widgets) w.id: w
    };
    expect(byId['specialty_lenses']!.minColSpan, greaterThanOrEqualTo(4));
    expect(byId['vitals']!.minColSpan, greaterThanOrEqualTo(6));
    expect(byId['clinical_status']!.minColSpan, greaterThanOrEqualTo(6));
  });

  test('a SurfaceWidgetMeta view is enough to reason about a layout', () {
    // The layout controller and the store hold only metadata, so nothing about
    // arranging a surface may require the typed registry.
    final List<SurfaceWidgetMeta> metas =
        EncounterOverviewWidgets.instance.metas;

    expect(metas, hasLength(EncounterOverviewWidgets.instance.widgets.length));
    expect(metas.first.id, 'clinical_status');
  });
}
