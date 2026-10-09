import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_burns_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_fast_disposition_bar.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_maternity_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_stat_orders_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_trauma_section.dart';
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

    Future<void> pumpBar(WidgetTester tester, ClinicalService encounter) async {
      final service = MockAuthService();
      Get.put<AuthService>(service);
      final auth = Get.put(AuthController(AuthRepository(service)));
      await tester.runAsync(() async {
        await service.login('admin@icrc-hospital.org', 'pw');
        await auth.loadRolesCache();
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ErFastDispositionBar(encounter: encounter, patient: _patient(), canEdit: true),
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
    testWidgets('renders ATLS <C>ABCDE primary survey steps', (tester) async {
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

      expect(find.text('Trauma Assessment'), findsOneWidget);
      expect(find.text('ATLS <C>ABCDE'), findsOneWidget);
      expect(find.textContaining('<C> Hemorrhage'), findsOneWidget);
      expect(find.textContaining('A Airway'), findsOneWidget);
      expect(find.textContaining('B Breathing'), findsOneWidget);
      expect(find.textContaining('C Circulation'), findsOneWidget);
      expect(find.textContaining('D Disability'), findsOneWidget);
      expect(find.textContaining('E Exposure'), findsOneWidget);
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
