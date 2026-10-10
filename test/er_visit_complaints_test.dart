// The ER desk registers a visit with complaints from the list
// (20261231200000): the visit's line is composed from them with a
// confidential one unnamed, the modules they add go on the chart only when
// ticked and open to the patient, MHPSS never; and the picker searches,
// takes free text, keeps the detail on the main complaint and fits a phone
// at 200% text.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/presenting_complaint.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/presenting_complaint_picker.dart';

class _SignedIn extends MockAuthService {
  @override
  UserProfile? get currentUser =>
      UserProfile(uid: 'u1', name: 'Desk', email: 'd@x.org', role: 'admin');
}

ClinicalService _visit(String patientId) => ClinicalService(
  id: '',
  patientId: patientId,
  type: ServiceType.er,
  timestamp: DateTime.now(),
  triageLevel: ErTriageLevel.urgent,
);

Patient _patient(Gender gender) => Patient(
  id: '',
  name: 'Test',
  dateOfBirth: DateTime(1990),
  nationalId: 'X-${gender.name}',
  gender: gender,
  phoneNumbers: const [],
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

final _catalog = PresentingComplaintCatalog(
  complaints: kPresentingComplaintSeed,
  links: kComplaintModuleLinkSeed,
);

void main() {
  group('registering with complaints', () {
    late MockDatabaseService db;
    setUp(() {
      Get.put<AuthService>(_SignedIn());
      db = MockDatabaseService();
    });
    tearDown(Get.reset);

    Future<ClinicalService> stored(String patientId, String id) async =>
        (await db.getEncountersStream(patientId).first).firstWhere(
          (e) => e.id == id,
        );

    test(
      'the line is composed from the complaints, a confidential one unnamed',
      () async {
        final id = await db.startErVisit(
          visit: _visit('p1'),
          complaints: const [
            EncounterComplaint(code: 'TRAU_GSW', detail: 'L thigh'),
            EncounterComplaint(code: 'TRAU_SV', detail: 'said in confidence'),
            EncounterComplaint(detail: 'fell from a roof'),
            EncounterComplaint(code: 'NOT_A_CODE'),
            EncounterComplaint(code: 'TRAU_GSW'),
          ],
        );
        expect(
          (await stored('p1', id)).chiefComplaint,
          'Gunshot wound (L thigh); Confidential complaint; fell from a roof',
        );
      },
    );

    test(
      'a ticked module a complaint adds goes on the chart, from the complaint',
      () async {
        final id = await db.startErVisit(
          visit: _visit('p1'),
          complaints: const [
            EncounterComplaint(code: 'TRAU_GSW'),
            EncounterComplaint(code: 'NEUR_SUICIDE'),
          ],
          complaintModules: const [
            ClinicalModule.trauma,
            ClinicalModule.mhpss,
            ClinicalModule.burns,
          ],
        );
        final visit = await stored('p1', id);
        expect(visit.modules, contains(ClinicalModule.trauma));
        expect(visit.moduleSources['trauma'], ModuleSource.complaint);
        expect(
          visit.modules,
          isNot(contains(ClinicalModule.mhpss)),
          reason: 'MHPSS is only suggested',
        );
        expect(
          visit.modules,
          isNot(contains(ClinicalModule.burns)),
          reason: 'no complaint adds Burns',
        );
      },
    );

    test('an unticked module stays off', () async {
      final id = await db.startErVisit(
        visit: _visit('p1'),
        complaints: const [EncounterComplaint(code: 'TRAU_GSW')],
      );
      expect(
        (await stored('p1', id)).modules ?? const [],
        isNot(contains(ClinicalModule.trauma)),
      );
    });

    test('Maternity goes on a woman\'s chart, not a man\'s', () async {
      final man = await db.addPatient(_patient(Gender.male));
      final woman = await db.addPatient(_patient(Gender.female));
      Future<ClinicalService> register(String patientId) async => stored(
        patientId,
        await db.startErVisit(
          visit: _visit(patientId),
          complaints: const [EncounterComplaint(code: 'OBS_LABOR')],
          complaintModules: const [ClinicalModule.maternity],
        ),
      );
      expect(
        (await register(man)).modules ?? const [],
        isNot(contains(ClinicalModule.maternity)),
      );
      expect(
        (await register(woman)).modules,
        contains(ClinicalModule.maternity),
      );
    });
  });

  group('the picker', () {
    Future<Future<List<EncounterComplaint>> Function()> pump(
      WidgetTester tester, {
      Size size = const Size(1000, 1200),
      double scale = 1.0,
      List<EncounterComplaint> initial = const [],
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      var value = initial;
      var unticked = <ClinicalModule>{};
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: StatefulBuilder(
                builder: (context, setState) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PresentingComplaintPicker(
                      catalog: _catalog,
                      service: ServiceType.er,
                      value: value,
                      onChanged: (next) => setState(() => value = next),
                    ),
                    PresentingComplaintModules(
                      modules: _catalog.modulesFor(
                        value.map((c) => c.code).whereType<String>(),
                        service: ServiceType.er,
                      ),
                      unticked: unticked,
                      onChanged: (next) => setState(() => unticked = next),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      return () async => value;
    }

    testWidgets('search, pick, and the modules it brings show', (tester) async {
      final value = await pump(tester);
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('complaint-picker-search')),
        'GSW',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('complaint-option-TRAU_GSW')));
      await tester.pump();
      expect((await value()).single.code, 'TRAU_GSW');
      expect(
        find.byKey(const ValueKey('complaint-adds-trauma')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('complaint-picker-detail')),
        'L thigh',
      );
      await tester.pump();
      expect((await value()).single.detail, 'L thigh');
    });

    testWidgets('a complaint not on the list is taken as written', (
      tester,
    ) async {
      final value = await pump(tester);
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('complaint-picker-search')),
        'snake bite on foot',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('complaint-option-free-text')));
      await tester.pump();
      final picked = (await value()).single;
      expect(picked.code, isNull);
      expect(picked.detail, 'snake bite on foot');
    });

    testWidgets('a mental-health complaint is offered, not added', (
      tester,
    ) async {
      await pump(tester, initial: const [EncounterComplaint(code: 'NEUR_SUICIDE')]);
      await tester.pump();
      expect(find.byKey(const ValueKey('complaint-adds-mhpss')), findsNothing);
      expect(find.byKey(const Key('complaint-offers')), findsOneWidget);
    });

    testWidgets('making another complaint the main one moves it first', (
      tester,
    ) async {
      final value = await pump(
        tester,
        initial: const [
          EncounterComplaint(code: 'SYS_FEVER'),
          EncounterComplaint(code: 'TRAU_GSW'),
        ],
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('complaint-picked-TRAU_GSW')));
      await tester.pump();
      expect((await value()).map((c) => c.code), ['TRAU_GSW', 'SYS_FEVER']);
    });

    testWidgets(
      'browsing lists the ER complaints by group, purposes left out',
      (tester) async {
        await pump(tester);
        await tester.pump();
        await tester.tap(find.byKey(const Key('complaint-picker-browse')));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('complaint-browse-TRAU_GSW')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('complaint-browse-PURP_DSG')),
          findsNothing,
        );
      },
    );

    testWidgets('fits a phone at 200% text', (tester) async {
      await pump(
        tester,
        size: const Size(360, 800),
        scale: 2.0,
        initial: const [
          EncounterComplaint(code: 'TRAU_GSW', detail: 'L thigh'),
          EncounterComplaint(code: 'NEUR_SUICIDE'),
          EncounterComplaint(detail: 'fell from a roof while working'),
        ],
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('complaint-picker-browse')));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
