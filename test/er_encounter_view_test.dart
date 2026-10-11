import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/data/repositories/auth_repository.dart';
import 'package:fieldhospital/data/services/auth_service.dart';
import 'package:fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:fieldhospital/data/models/clinical_action_models.dart';
import 'package:fieldhospital/data/models/clinical_module.dart';
import 'package:fieldhospital/data/models/clinical_service.dart';
import 'package:fieldhospital/data/models/patient.dart';
import 'package:fieldhospital/ui/features/patient/widgets/er/er_burns_section.dart';
import 'package:fieldhospital/ui/features/patient/widgets/er/er_fast_disposition_bar.dart';
import 'package:fieldhospital/ui/features/patient/widgets/er/er_maternity_section.dart';
import 'package:fieldhospital/ui/features/patient/widgets/er/er_stat_orders_panel.dart';
import 'package:fieldhospital/ui/features/patient/widgets/er/er_trauma_section.dart';
import 'package:intl/intl.dart';

Patient _patient({int ageYears = 30, Gender gender = Gender.male}) {
  return Patient(
    id: 'p-er-1',
    name: 'Emergency Patient',
    dateOfBirth: DateTime.now().subtract(Duration(days: 365 * ageYears)),
    nationalId: 'N-ER-1',
    gender: gender,
    phoneNumbers: const [],
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );
}

ClinicalService _encounter({List<ClinicalModule>? modules}) {
  return ClinicalService(
    id: 'enc-er-1',
    patientId: 'p-er-1',
    type: ServiceType.er,
    timestamp: DateTime.now().subtract(const Duration(minutes: 42)),
    triageLevel: ErTriageLevel.immediate,
    modules: modules,
  );
}

void main() {
  group('ER disposition', () {
    tearDown(Get.reset);

    Future<void> pumpBar(
      WidgetTester tester,
      ClinicalService encounter, {
      List<ClinicalAction> actions = const [],
    }) async {
      final service = MockAuthService();
      Get.put<AuthService>(service);
      final auth = Get.put(AuthController(AuthRepository(service)));
      await tester.runAsync(() async {
        await service.login('admin@fieldhospital.local', 'pw');
        await auth.loadRolesCache();
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ErFastDispositionBar(
            encounter: encounter,
            patient: _patient(),
            canEdit: true,
            actions: actions,
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
    }

    // It used to write the disposition straight onto the encounter, which
    // the database refuses; the visit ends by carrying out its order.
    testWidgets('ends an open visit through its disposition order', (tester) async {
      await pumpBar(tester, _encounter());
      expect(find.byKey(const Key('er-end-visit')), findsOneWidget);
      expect(find.text('Admit to Ward'), findsNothing);
    });

    // ER walkthrough, 2026-10-10: the bar read the same before and after
    // the admission was ordered, and never said to which ward.
    testWidgets('names the open order, with where to, and carries it out', (tester) async {
      final now = DateTime.now();
      await pumpBar(tester, _encounter(), actions: [
        DispositionActionOrder(
          id: 'd1',
          patientId: 'p-er-1',
          encounterId: 'enc-er-1',
          planId: 'plan1',
          createdAt: now,
          updatedAt: now,
          disposition: EncounterDisposition.inpatientAdmission,
          isImmediate: true,
          viaTheatre: true,
          targetWardId: 'surg',
          targetWardName: 'Surgical Ward',
        ),
      ]);
      expect(find.text('Ordered: To Theatre, then Inpatient Admission to Surgical Ward'), findsOneWidget);
      expect(find.text('Carry out the disposition'), findsOneWidget);
    });

    testWidgets('with nothing ordered, offers to order it', (tester) async {
      await pumpBar(tester, _encounter());
      expect(find.byKey(const Key('er-disposition-ordered')), findsNothing);
      expect(find.text('Order the disposition'), findsOneWidget);
    });

    testWidgets('offers nothing on a visit that has ended', (tester) async {
      await pumpBar(tester, _encounter().copyWith(dischargeDateTime: DateTime.now()));
      expect(find.byKey(const Key('er-end-visit')), findsNothing);
      expect(find.text('This visit has ended.'), findsOneWidget);
    });
  });

  group('ER Bedside STAT Orders Panel', () {
    testWidgets('renders quick preset order packs and order tracking', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final patient = _patient();
      final encounter = _encounter();
      final List<ClinicalAction> actions = [
        BedsideActionOrder(
          id: 'act-1',
          encounterId: encounter.id,
          patientId: patient.id,
          planId: 'plan-1',
          interventionName: 'Normal Saline 0.9% 1000 mL STAT Bolus',
          priority: ActionPriority.stat,
          status: 'ordered',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ];

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ErStatOrdersPanel(
              encounter: encounter,
              patient: patient,
              actions: actions,
              canEdit: true,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Emergency STAT Order Packs'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Fluids'), findsOneWidget);
      expect(find.text('Analgesia'), findsOneWidget);
      expect(find.text('Antibiotics'), findsOneWidget);
      expect(find.text('Labs'), findsOneWidget);
      expect(find.text('Imaging'), findsOneWidget);

      // Each order is the Orders tab's row, with its STAT flag.
      expect(find.byKey(const Key('er-order-act-1')), findsOneWidget);
      expect(
        find.textContaining(
          'Normal Saline 0.9% 1000 mL STAT Bolus',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });

    testWidgets('says when a scheduled study is booked for', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final patient = _patient();
      final encounter = _encounter();
      final bookedAt = DateTime.now().add(const Duration(hours: 3));
      final film = RadiologyActionOrder(
        id: 'rad-1',
        encounterId: encounter.id,
        patientId: patient.id,
        planId: 'plan-1',
        status: 'scheduled',
        modality: 'X-ray',
        bodySite: 'Chest',
        scheduledAt: bookedAt,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ErStatOrdersPanel(
              encounter: encounter,
              patient: patient,
              actions: [film],
              canEdit: true,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('er-order-rad-1')), findsOneWidget);
      final sameDay = bookedAt.day == DateTime.now().day;
      final clock = (sameDay ? DateFormat.Hm() : DateFormat('d MMM HH:mm')).format(bookedAt);
      // A badge beside the study's name, not the end of the grey line.
      expect(
        find.descendant(
          of: find.byKey(const Key('order-booked-rad-1')),
          matching: find.textContaining('Booked for $clock'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('order-compact-meta-rad-1')),
          matching: find.textContaining('Booked for', findRichText: true),
        ),
        findsNothing,
      );
    });
  });

  group('ER Trauma Section', () {
    testWidgets('shows the recorded primary survey and the injuries', (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final patient = _patient();
      final encounter = _encounter(modules: [ClinicalModule.trauma]);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ErTraumaSection(
              encounter: encounter,
              patient: patient,
              canEdit: true,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // The survey is a record (PrimarySurveyCard, test/primary_survey_test.dart),
      // not dropdowns that were never saved.
      expect(find.byKey(const Key('primary-survey-card')), findsOneWidget);
      expect(find.text('Primary survey'), findsOneWidget);
      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(find.text('Injuries (0)'), findsOneWidget);
    });
  });

  group('ER Burns Resuscitation Section', () {
    testWidgets('calculates Parkland fluid requirement based on weight and TBSA', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final patient = _patient(ageYears: 25);
      final encounter = _encounter(modules: [ClinicalModule.burns]);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ErBurnsSection(
              encounter: encounter,
              patient: patient,
              canEdit: true,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Burns & Fluid Resuscitation'), findsOneWidget);
      expect(find.text('Parkland Fluid Protocol'), findsOneWidget);
      expect(find.textContaining('4 mL × kg × %TBSA'), findsOneWidget);
    });
  });

  group('ER Maternity Section', () {
    testWidgets('renders obstetric triage and vital monitoring', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final patient = _patient(ageYears: 24, gender: Gender.female);
      final encounter = _encounter(modules: [ClinicalModule.maternity]);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ErMaternitySection(
              encounter: encounter,
              patient: patient,
              canEdit: true,
              onOpenFullMaternity: () {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Obstetric Emergency Triage'), findsOneWidget);
      expect(find.text('Partograph'), findsOneWidget);
      expect(find.text('Emergency Obstetric Red Flags'), findsOneWidget);
    });
  });
}
