// The ER chart's header is the admission chart's: the patient, status and
// bed, here with the time in the ER and the tag, then allergies, record
// numbers, triage and modules. These tests hold the header to
// a phone at 200% text, and hold the rule that an ER or clinic visit is
// never swapped for the full chart by a link.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/app/routes/app_router.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/views/encounter_detail_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/views/er_encounter_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/views/opd_encounter_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_hero_header.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_visit_header.dart';

final _t0 = DateTime(2026, 10, 8, 9);

final _patient = Patient(
  id: 'p-er-1',
  name: 'Emergency Patient With A Long Family Name',
  dateOfBirth: DateTime(1990, 1, 1),
  nationalId: 'N-ER-1',
  gender: Gender.female,
  phoneNumbers: const [],
  createdAt: _t0,
  updatedAt: _t0,
  allergies: 'Penicillin (anaphylaxis); Latex (rash); Codeine (vomiting)',
  allergyStatus: PatientAllergyStatus.hasAllergies,
);

ClinicalService _visit(ServiceType type, {DateTime? closedAt}) =>
    ClinicalService(
      id: 'enc-1',
      patientId: 'p-er-1',
      type: type,
      timestamp: _t0,
      triageLevel: type == ServiceType.er ? ErTriageLevel.immediate : null,
      casualtyTag: type == ServiceType.er ? 'MCI-0042' : null,
      dischargeDateTime: closedAt,
    );

class _FakeAuthController extends GetxController implements AuthController {
  final Set<String> granted;
  _FakeAuthController(this.granted);

  @override
  final Rxn<UserProfile> user = Rxn<UserProfile>(
    UserProfile(uid: 'u1', name: 'Dr. ER', email: 'er@x.org', role: 'doctor'),
  );

  @override
  final RxBool rolesLoaded = true.obs;

  @override
  bool get permissionsReady => true;

  @override
  bool can(dynamic permission) => granted.contains(permission);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('an ER or clinic visit is never swapped for the full chart', () {
    final tabs = [for (final t in EncounterTab.values) ChartTab(t)];

    for (final type in [ServiceType.er, ServiceType.opd]) {
      test('${type.name}: every tab link opens its board', () {
        for (final tab in tabs) {
          final chart = EncounterChartDispatcher.chartFor(
            encounterId: 'enc-1',
            encounter: _visit(type),
            tab: tab,
          );
          expect(chart, isNot(isA<EncounterDetailView>()), reason: tab.slug);
          final panel = switch (chart) {
            ErEncounterView(:final panel) => panel,
            OpdEncounterView(:final panel) => panel,
            _ => fail('${tab.slug} opened ${chart.runtimeType}'),
          };
          // The Overview is the board; any other tab opens beside it.
          expect(
            panel,
            tab.tab == EncounterTab.overview ? isNull : tab,
            reason: tab.slug,
          );
        }
      });
    }

    test('an admission, or a visit not yet loaded, is the full chart', () {
      for (final encounter in [_visit(ServiceType.admission), null]) {
        expect(
          EncounterChartDispatcher.chartFor(
            encounterId: 'enc-1',
            encounter: encounter,
            tab: const ChartTab(EncounterTab.orders),
          ),
          isA<EncounterDetailView>(),
        );
      }
    });
  });

  group('the ER visit header', () {
    // The ER chart's header is the admission chart's (EncounterAppBarTitle),
    // with the time in the ER and the tag beside the patient's status.
    Future<void> pump(
      WidgetTester tester, {
      Size size = const Size(1200, 800),
      double scale = 1.0,
      Set<String> granted = const {
        AppPermissions.triagePatient,
        AppPermissions.editEncounter,
      },
      DateTime? closedAt,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      Get.put<PatientRepository>(PatientRepository(db));
      Get.put<AuthController>(_FakeAuthController(granted));
      Get.put(PatientController(PatientRepository(db)));
      final encounter = _visit(ServiceType.er, closedAt: closedAt);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(
                toolbarHeight: AppDimensions.forText(context, 62, fontSize: 11, lines: 3),
                titleSpacing: 0,
                title: EncounterAppBarTitle(
                  patient: _patient,
                  encounter: encounter,
                  accentColor: Colors.red,
                  canEdit: closedAt == null,
                  onOpenPatientProfile: () {},
                  statusBadges: erVisitBadges(
                    context,
                    encounter,
                    _t0.add(const Duration(hours: 5, minutes: 12)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Finder retriage() => find.byWidgetPredicate(
      (w) =>
          w is GestureDetector &&
          w.key == const Key('hero-triage-badge') &&
          w.onTap != null,
    );

    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('says the triage level, the time in the ER and the tag', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byKey(const Key('hero-triage-badge')), findsOneWidget);
      expect(find.text('In ER 5 h 12 min'), findsOneWidget);
      expect(find.text('Tag MCI-0042'), findsOneWidget);
      expect(find.byKey(const Key('er-stay-badge')), findsOneWidget);
    });

    testWidgets('fits a phone at 200% text', (tester) async {
      await pump(tester, size: const Size(360, 800), scale: 2.0);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('hero-triage-badge')), findsOneWidget);
      expect(find.byKey(const Key('er-stay-badge')), findsOneWidget);
    });

    testWidgets('offers re-triage to whoever may triage, on an open visit', (
      tester,
    ) async {
      await pump(tester);
      expect(retriage(), findsOneWidget);
    });

    testWidgets('editing the encounter is not enough to re-triage', (
      tester,
    ) async {
      await pump(tester, granted: const {AppPermissions.editEncounter});
      expect(retriage(), findsNothing);
    });

    testWidgets('a closed visit is not re-triaged', (tester) async {
      await pump(tester, closedAt: _t0.add(const Duration(hours: 6)));
      expect(retriage(), findsNothing);
    });
  });
}
