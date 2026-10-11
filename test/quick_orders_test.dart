import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:fieldhospital/data/models/clinical_action_models.dart';
import 'package:fieldhospital/data/models/clinical_action_step.dart';
import 'package:fieldhospital/data/models/clinical_plan_model.dart';
import 'package:fieldhospital/data/models/clinical_service.dart';
import 'package:fieldhospital/data/models/drug_product.dart';
import 'package:fieldhospital/data/models/medication_models.dart';
import 'package:fieldhospital/data/models/opd_quick_order.dart';
import 'package:fieldhospital/data/models/outpatient_clinic.dart';
import 'package:fieldhospital/data/models/patient.dart';
import 'package:fieldhospital/data/models/preset_dose_guard.dart';
import 'package:fieldhospital/data/services/medication_scheduler_service.dart';
import 'package:fieldhospital/data/models/user_profile.dart';
import 'package:fieldhospital/data/repositories/auth_repository.dart';
import 'package:fieldhospital/data/repositories/patient_repository.dart';
import 'package:fieldhospital/data/services/auth_service.dart';
import 'package:fieldhospital/data/services/database_service.dart';
import 'package:fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:fieldhospital/data/models/service_line.dart';
import 'package:fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';
import 'package:fieldhospital/ui/features/patient/widgets/er/er_stat_orders_panel.dart';
import 'package:fieldhospital/ui/features/patient/widgets/opd/opd_prescriptions_orders_panel.dart';
import 'package:fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

/// One order no longer needs a plan: it is placed outside any, among the
/// encounter's orders outside a plan (place_orders, 20261103100000). The ER,
/// MCI and OPD shortcuts each used to make a plan of their own per tap, and
/// wrote their drugs as "STAT mg", once a day, until discontinued.
final _now = DateTime(2026, 10, 2, 8);

ClinicalAction _procedure(String name) => ProcedureActionOrder(
      id: '',
      patientId: 'p1',
      encounterId: 'e1',
      planId: '',
      createdAt: _now,
      updatedAt: _now,
      procedureName: name,
    );

ClinicalPlan _plan(String id, String title) => ClinicalPlan(
      id: id,
      patientId: 'p1',
      encounterId: 'e1',
      title: title,
      planType: PlanType.wardRoundPlan,
      createdAt: _now,
      updatedAt: _now,
    );

/// Records where the form and the shortcuts put their orders.
class _OrdersDb extends MockDatabaseService {
  final placed = <List<ClinicalAction>>[];
  final added = <(String, List<ClinicalAction>)>[];
  final created = <ClinicalPlan>[];
  List<ClinicalPlan> plans = const [];

  /// The clinics and the formulary the OPD panel reads its quick orders
  /// against.
  List<OutpatientClinic> clinics = const [];
  List<DrugProduct> products = const [];

  @override
  Stream<List<OutpatientClinic>> getOutpatientClinicsStream() => Stream.value(clinics);

  @override
  Stream<List<DrugProduct>> getDrugProductsStream() => Stream.value(products);

  @override
  Stream<List<ClinicalPlan>> getPlansForEncounterStream(String encounterId) =>
      Stream.value(plans);

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(String encounterId) =>
      Stream.value(const []);

  @override
  Future<String> placeOrders({
    required String patientId,
    required String encounterId,
    required List<ClinicalAction> actions,
  }) async {
    // As the network does: long enough for a second press to land.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    placed.add(actions);
    return 'list';
  }

  @override
  Future<String> addToClinicalPlan({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
  }) async {
    added.add((plan.id, actions));
    return plan.id;
  }

  @override
  Future<String> createClinicalPlanWithActions({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
    String? requestId,
  }) async {
    created.add(plan);
    return 'new-plan';
  }
}

final _patient = Patient(
  id: 'p1',
  name: 'Test Patient',
  dateOfBirth: DateTime(1990, 1, 1),
  nationalId: 'p1',
  gender: Gender.male,
  phoneNumbers: const [],
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

Patient _born(DateTime dob, {Gender gender = Gender.male}) => Patient(
      id: 'p1',
      name: 'Test Patient',
      dateOfBirth: dob,
      nationalId: 'p1',
      gender: gender,
      phoneNumbers: const [],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

ClinicalService _encounter(ServiceType type, {String? clinicId}) => ClinicalService(
      id: 'e1',
      patientId: 'p1',
      type: type,
      clinicId: clinicId,
      timestamp: DateTime(2026, 10, 2),
    );

DrugProduct _product(String id, String name, String strength, DrugForm form) => DrugProduct(
      id: id,
      genericName: name,
      form: form,
      strength: strength,
      doseUnit: 'mg',
      routes: const ['PO'],
      dispensingUnit: form.noun,
    );

/// The OPD clinic's quick orders, as the seed sets up the old fixed list.
final _clinic = OutpatientClinic(
  id: 'clinic-1',
  name: 'General OPD',
  code: 'OPD-GEN',
  availableDays: const [1, 2, 3, 4, 5],
  startTime: '08:00',
  endTime: '14:00',
  createdAt: DateTime(2026, 1, 1),
  quickOrders: const [
    OpdQuickOrder(
      id: 'amoxicillin-500',
      kind: OpdQuickOrderKind.medication,
      group: 'Antibiotics',
      label: 'Amoxicillin 500 mg',
      detail: 'PO TDS x 5 days (15 caps)',
      drug: 'Amoxicillin',
      drugProductId: 'dp-amox',
      dose: '500 mg',
      route: 'PO',
      frequency: 'TID',
      duration: '5 days',
    ),
    OpdQuickOrder(
      id: 'doxycycline-100',
      kind: OpdQuickOrderKind.medication,
      group: 'Antibiotics',
      label: 'Doxycycline 100 mg',
      detail: 'PO BD x 7 days (14 caps)',
      drug: 'Doxycycline',
      dose: '100 mg',
      route: 'PO',
      frequency: 'BID',
      duration: '7 days',
      cautions: {PresetCaution.notInPregnancy},
    ),
    OpdQuickOrder(
      id: 'ciprofloxacin-500',
      kind: OpdQuickOrderKind.medication,
      group: 'Antibiotics',
      label: 'Ciprofloxacin 500 mg',
      drug: 'Ciprofloxacin',
      dose: '500 mg',
      route: 'PO',
      frequency: 'BID',
      duration: '5 days',
    ),
    OpdQuickOrder(
      id: 'ors',
      kind: OpdQuickOrderKind.medication,
      group: 'GI',
      label: 'Oral Rehydration Salts (ORS)',
      detail: '1 sachet in 1L water PO PRN (4 pkts)',
      drug: 'Oral rehydration salts',
      dose: '1 sachet',
      route: 'PO',
      frequency: 'AD LIB',
      indication: 'After each loose stool',
    ),
    OpdQuickOrder(
      id: 'malaria-rdt',
      kind: OpdQuickOrderKind.laboratory,
      group: 'Labs',
      label: 'Malaria RDT',
      detail: 'Rapid antigen test',
      tests: ['Malaria RDT'],
    ),
  ],
);

/// Amoxicillin, doxycycline and ORS are stocked; ciprofloxacin is not.
final _formulary = [
  _product('dp-amox', 'Amoxicillin', '500 mg', DrugForm.capsule),
  _product('dp-doxy', 'Doxycycline', '100 mg', DrugForm.capsule),
  _product('dp-ors', 'Oral rehydration salts', '20.5 g', DrugForm.oralLiquid),
];

void main() {
  group('a fixed adult dose is for an adult', () {
    final now = DateTime(2026, 10, 2);

    test('a child, or anyone under 40 kg, is prescribed by weight', () {
      expect(adultPresetRefusal(patient: _born(DateTime(2019, 1, 1)), now: now), contains('child (7 years old)'));
      expect(adultPresetRefusal(patient: _born(DateTime(1990, 1, 1)), now: now, weightKg: 35),
          contains('under 40 kg (35 kg recorded)'));
      expect(adultPresetRefusal(patient: _born(DateTime(1990, 1, 1)), now: now, weightKg: 70), isNull);
      expect(adultPresetRefusal(patient: _born(DateTime(2014, 10, 2)), now: now), isNull,
          reason: 'twelve today');
    });

    // An unidentified patient's age is a guess: "14" may be 11. Without a
    // weight, a fixed adult dose waits (the 2026-10-09 review).
    test('an estimated age under 18 with no weight is dosed by weight', () {
      final guessed = _born(DateTime(2012, 1, 1)).copyWith(dobIsEstimated: true);
      expect(adultPresetRefusal(patient: guessed, now: now), contains('only estimated (14 years)'));
      expect(adultPresetRefusal(patient: guessed, now: now, weightKg: 52), isNull, reason: 'weighed: the weight decides');
      expect(adultPresetRefusal(patient: _born(DateTime(2012, 1, 1)), now: now), isNull,
          reason: 'a known age of 14 is not a guess');
      expect(adultPresetRefusal(patient: _born(DateTime(1996, 1, 1)).copyWith(dobIsEstimated: true), now: now),
          isNull, reason: 'an estimated adult');
    });

    test('a drug avoided in pregnancy waits while pregnancy is possible', () {
      const caution = {PresetCaution.notInPregnancy};
      final woman = _born(DateTime(1996, 1, 1), gender: Gender.female);
      expect(adultPresetRefusal(patient: woman, now: now, cautions: caution), contains('not excluded'));
      expect(adultPresetRefusal(patient: woman, now: now, cautions: caution, pregnant: true),
          contains('is pregnant'));
      expect(adultPresetRefusal(patient: woman, now: now), isNull, reason: 'no caution, no question');
      expect(adultPresetRefusal(patient: _born(DateTime(1996, 1, 1)), now: now, cautions: caution), isNull);
      expect(
        adultPresetRefusal(patient: _born(DateTime(1960, 1, 1), gender: Gender.female), now: now, cautions: caution),
        isNull,
      );
    });

    test('ad lib is as needed, with nothing between doses', () {
      final schedule = MedicationSchedule.fromPreset('AD LIB', prnIndication: 'After each loose stool');
      expect(schedule.kind, ScheduleKind.prn);
      expect(schedule.minIntervalMinutes, 0);
      expect(schedule.prnIndication, 'After each loose stool');
      expect(MedicationSchedule.fromPreset('PRN').minIntervalMinutes, 240, reason: 'PRN unchanged');
    });
  });

  group('a plans row says whether it is the list of orders outside a plan', () {
    test('read from its kind, and never written back', () {
      final map = _plan('l1', 'Orders outside a plan').toMap();
      expect(map.containsKey('kind'), isFalse,
          reason: 'only place_orders makes a list, and a kind never changes');
      expect(ClinicalPlan.fromMap({...map, 'kind': 'orders'}).isOrderList, isTrue);
      expect(ClinicalPlan.fromMap({...map, 'kind': 'plan'}).isOrderList, isFalse);
      expect(ClinicalPlan.fromMap(map).isOrderList, isFalse, reason: 'a build before the column');
    });
  });

  group('the mock places orders as place_orders does', () {
    test('into one list per encounter, made when first needed', () async {
      final db = MockDatabaseService();
      final first = await db.placeOrders(patientId: 'p1', encounterId: 'e1', actions: [_procedure('Wound wash')]);
      final second = await db.placeOrders(patientId: 'p1', encounterId: 'e1', actions: [_procedure('Chest drain')]);
      expect(second, first);

      final plans = await db.getPlansForEncounterStream('e1').first;
      expect(plans.single.isOrderList, isTrue);
      expect(plans.single.title, ClinicalPlan.orderListTitle);
      final orders = await db.getActionsForEncounterStream('e1').first;
      expect(orders.map((o) => o.planId).toSet(), {first});
      expect((await db.orderListForEncounter(patientId: 'p1', encounterId: 'e1')).id, first);
      expect((await db.orderListForEncounter(patientId: 'p2', encounterId: 'e2')).id, isNot(first));
    });

    test('a drug prescribed with no plan goes on the list, not into an open plan', () async {
      final db = MockDatabaseService();
      await db.createClinicalPlanWithActions(plan: _plan('', 'ER STAT: Portable Chest X-Ray'), actions: const []);
      final list = await db.orderListForEncounter(patientId: 'p1', encounterId: 'e1');
      expect(list.isOrderList, isTrue);
      expect(list.title, isNot('ER STAT: Portable Chest X-Ray'));
    });

    test('the list is never completed, cancelled or renamed', () async {
      final db = MockDatabaseService();
      final list = await db.orderListForEncounter(patientId: 'p1', encounterId: 'e1');
      await expectLater(db.updateClinicalPlan(list.copyWith(status: PlanStatus.completed)),
          throwsA(isA<StateError>()));
      await expectLater(db.updateClinicalPlan(list.copyWith(title: 'Mine')), throwsA(isA<StateError>()));
    });
  });

  group('the order form', () {
    setUp(() {
      Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
      Get.put(PatientSessionRegistry());
    });
    tearDown(Get.reset);

    Future<(_OrdersDb, List<PlanFormExit>)> openOrders(
      WidgetTester tester, {
      List<ClinicalPlan> plans = const [],
      ActionCategory section = ActionCategory.followUp,
    }) async {
      final db = _OrdersDb()..plans = plans;
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final exits = <PlanFormExit>[];
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: ClinicalPlanForm(
            patientId: 'p1',
            encounterId: 'e1',
            initialCategory: section,
            outsidePlan: true,
            onExit: exits.add,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return (db, exits);
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    // A consult went in as Urgent unless it was STAT: every routine consult
    // stood at the top of the orders as needing attention.
    Future<ConsultationActionOrder> placeConsult(
      WidgetTester tester, {
      ActionPriority? priority,
    }) async {
      final (db, _) = await openOrders(tester, section: ActionCategory.consultation);
      expect(find.byKey(const Key('consult-specialty')), findsOneWidget);
      // Neither the specialty nor the priority is chosen for the clinician.
      await tester.tap(find.text('Add ${ActionCategory.consultation.displayName} Action'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('consult-specialty')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('General Surgery').last);
      await tester.pumpAndSettle();
      if (priority != null) {
        await tester.tap(find.byKey(Key('consult-priority-${priority.name}')));
        await tester.pumpAndSettle();
      }
      await tester.enterText(find.byKey(const Key('consult-reason')), 'Fitness for theatre');
      await tester.tap(find.text('Add ${ActionCategory.consultation.displayName} Action'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Place orders'));
      await settle(tester);
      return db.placed.single.single as ConsultationActionOrder;
    }

    testWidgets("a consult may be sent to one of the hospital's own teams",
        (tester) async {
      final db = _OrdersDb();
      Get.put<DatabaseService>(db);
      await tester.runAsync(() => db.addServiceLine(ServiceLine(
            id: 'sl-ortho',
            name: 'Orthopaedics',
            code: 'ORTHO',
            createdAt: DateTime(2026, 10, 6),
          )));
      Get.put(PatientController(PatientRepository(db)));
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
          uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: ClinicalPlanForm(
            patientId: 'p1',
            encounterId: 'e1',
            initialCategory: ActionCategory.consultation,
            outsidePlan: true,
            onExit: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('consult-specialty')));
      await tester.pumpAndSettle();
      expect(find.text('Other specialties'), findsWidgets);
      await tester.tap(find.text('Orthopaedics').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('consult-priority-urgent')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('consult-reason')), 'External fixator review');
      await tester.tap(
          find.text('Add ${ActionCategory.consultation.displayName} Action'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Place orders'));
      await settle(tester);

      final consult = db.placed.single.single as ConsultationActionOrder;
      expect(consult.specialty, 'line:ortho',
          reason: "the team's census reads its consults back by this value");
      expect(consult.title, 'Consultation: Orthopaedics');
    });

    testWidgets('a routine consult goes in routine', (tester) async {
      final consult = await placeConsult(tester, priority: ActionPriority.routine);
      expect(consult.priority, ActionPriority.routine);
      expect(consult.urgency, 'routine');
      expect(consult.reason, 'Fitness for theatre');
      expect(consult.specialty, 'General Surgery');
    });

    testWidgets('a consult with no priority chosen is not added', (tester) async {
      final (db, _) = await openOrders(tester, section: ActionCategory.consultation);
      await tester.tap(find.byKey(const Key('consult-specialty')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('General Surgery').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('consult-reason')), 'Fitness for theatre');
      await tester.tap(find.text('Add ${ActionCategory.consultation.displayName} Action'));
      await tester.pumpAndSettle();
      expect(find.text('Choose how soon the consult is wanted.'), findsOneWidget);
      await tester.tap(find.text('Place orders'));
      await settle(tester);
      expect(db.placed, isEmpty);
    });

    testWidgets('a consult goes in at the priority chosen', (tester) async {
      final consult = await placeConsult(tester, priority: ActionPriority.stat);
      expect(consult.priority, ActionPriority.stat);
      expect(consult.urgency, 'stat');
    });

    // The surgery section: urgency, a suggested procedure, when, consent -
    // what used to be three cards of small print inside the form's own.
    testWidgets('a surgery is placed as its section was filled in', (tester) async {
      final (db, _) = await openOrders(tester, section: ActionCategory.surgery);
      await tester.tap(find.byKey(const Key('surgery-urgency-emergency')));
      await tester.pumpAndSettle();

      final procedure = find.byKey(const Key('surgery-procedure'));
      await tester.tap(procedure);
      await tester.enterText(procedure, 'append');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('suggestion-Appendectomy')));
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      // The region, day and surgeon are chosen too: none is filled in.
      await tester.tap(find.byKey(const Key('surgery-region')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AnatomicalRegion.abdomen.label).last);
      await tester.pumpAndSettle();
      final date = find.byKey(const Key('surgery-date'));
      await tester.ensureVisible(date);
      await tester.tap(date);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(RegExp(r'^Select .* cases?\)$')));
      await tester.pumpAndSettle();

      final queue = find.byKey(const Key('surgery-session-queue'));
      await tester.ensureVisible(queue);
      await tester.tap(queue);
      final surgeon = find.byKey(const Key('surgery-surgeon-tbd'));
      await tester.ensureVisible(surgeon);
      await tester.tap(surgeon);
      final indication = find.byKey(const Key('surgery-indication'));
      await tester.ensureVisible(indication);
      await tester.enterText(indication, 'Acute appendicitis');
      // Consent is a record taken on the chart, not a tick on the order
      // (20261116100000); the form says where.
      expect(find.byKey(const Key('surgery-consent-note')), findsOneWidget);

      final add = find.text('Add ${ActionCategory.surgery.displayName} Action');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Place orders'));
      await settle(tester);

      final surgery = db.placed.single.single as SurgeryActionOrder;
      expect(surgery.procedureName, 'Appendectomy');
      expect(surgery.urgency, 'emergency');
      expect(surgery.isTimeTBD, isTrue);
      expect(surgery.operativeReport?.preOpDiagnosis, 'Acute appendicitis');
      final today = DateTime.now();
      expect(DateUtils.isSameDay(surgery.preferredDate, today), isTrue);
      // What the form collected, not a General Surgery abdomen for every case.
      expect(surgery.procedures.single.anatomicalRegion, AnatomicalRegion.abdomen);
      expect(surgery.procedures.single.specialty, isNull);
      expect(surgery.operativeReport?.primarySurgeon, 'TBD');
    });

    testWidgets('a surgery is not added until its urgency, region, day and surgeon are chosen',
        (tester) async {
      final (db, _) = await openOrders(tester, section: ActionCategory.surgery);
      await tester.enterText(find.byKey(const Key('surgery-procedure')), 'Appendectomy');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final add = find.text('Add ${ActionCategory.surgery.displayName} Action');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.text('Choose the urgency of the operation.'), findsOneWidget);
      expect(find.byKey(const Key('surgery-surgeon-tbd')), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('surgery-surgeon-tbd'))).selected, isFalse);
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('surgery-session-morning'))).selected, isFalse);
      await tester.tap(find.text('Place orders'));
      await settle(tester);
      expect(db.placed, isEmpty);
    });

    // Monitoring: what, then how often, each full width; a common parameter
    // brings its usual frequency.
    Future<MonitoringActionOrder> placeMonitoring(
      WidgetTester tester,
      Future<void> Function() fill,
    ) async {
      final (db, _) = await openOrders(tester, section: ActionCategory.monitoring);
      await fill();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final add = find.text('Add ${ActionCategory.monitoring.displayName} Action');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Place orders'));
      await settle(tester);
      return db.placed.single.single as MonitoringActionOrder;
    }

    testWidgets('a common monitoring parameter comes with its usual frequency', (tester) async {
      final order = await placeMonitoring(tester, () async {
        final parameter = find.byKey(const Key('monitoring-parameter'));
        await tester.tap(parameter);
        await tester.enterText(parameter, 'neuro');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('suggestion-Neuro obs (GCS, pupils, limb power)')));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byKey(const Key('monitoring-frequency-field'))).controller!.text,
          'q1h',
        );
      });
      expect(order.parameter, 'Neuro obs (GCS, pupils, limb power)');
      expect(order.frequency, 'q1h');
    });

    testWidgets('a frequency is one tap, and any parameter may be typed', (tester) async {
      final order = await placeMonitoring(tester, () async {
        await tester.enterText(find.byKey(const Key('monitoring-parameter')), 'Compartment pressures');
        await tester.pumpAndSettle();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        final chip = find.byKey(const Key('monitoring-frequency-q2h'));
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
      });
      expect(order.parameter, 'Compartment pressures');
      expect(order.frequency, 'q2h');
    });

    // Nursing: a common instruction comes with its usual frequency, as a
    // monitoring parameter does.
    testWidgets('a common nursing instruction comes with its usual frequency', (tester) async {
      final (db, _) = await openOrders(tester, section: ActionCategory.nursingInstruction);
      final instruction = find.byKey(const Key('nursing-instruction'));
      await tester.tap(instruction);
      await tester.enterText(instruction, 'turn');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('suggestion-Turn two-hourly')));
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byKey(const Key('nursing-frequency-field'))).controller!.text,
        'q2h',
      );
      final notes = find.byKey(const Key('nursing-notes'));
      await tester.ensureVisible(notes);
      await tester.enterText(notes, 'Sacral pressure area');

      final add = find.text('Add ${ActionCategory.nursingInstruction.displayName} Action');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Place orders'));
      await settle(tester);

      final order = db.placed.single.single as NursingInstructionActionOrder;
      expect(order.instruction, 'Turn two-hourly');
      expect(order.frequency, 'q2h');
      expect(order.notes, 'Sacral pressure area');
    });

    // Follow-up: what, and by when - the target date could not be set.
    Future<FollowUpActionOrder> placeFollowUp(WidgetTester tester, {Key? due}) async {
      final (db, _) = await openOrders(tester, section: ActionCategory.followUp);
      await tester.enterText(find.byKey(const Key('followup-title')), 'Repeat CT head');
      if (due != null) {
        await tester.tap(find.byKey(due));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('followup-due-text')), findsOneWidget);
      }
      final add = find.text('Add ${ActionCategory.followUp.displayName} Action');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Place orders'));
      await settle(tester);
      return db.placed.single.single as FollowUpActionOrder;
    }

    testWidgets('a follow-up is due when chosen', (tester) async {
      final order = await placeFollowUp(tester, due: const Key('followup-due-48h'));
      expect(order.followUpTitle, 'Repeat CT head');
      final hours = order.targetDate!.difference(DateTime.now()).inMinutes / 60;
      expect(hours, closeTo(48, 0.5));
    });

    testWidgets('a follow-up need not have a date', (tester) async {
      final order = await placeFollowUp(tester);
      expect(order.targetDate, isNull);
    });

    testWidgets('a lab ordered for the morning round, daily for three days, is three timed draws',
        (tester) async {
      final (db, _) = await openOrders(tester, section: ActionCategory.laboratory);
      await tester.tap(find.byKey(const Key('lab-priority-routine')));
      final firstTest = find.byWidgetPredicate(
          (w) => w is FilterChip && w.key is ValueKey<String> && '${(w.key as ValueKey<String>).value}'.startsWith('lab-test-'));
      await tester.ensureVisible(firstTest.first);
      await tester.tap(firstTest.first);
      await tester.pump();
      for (final key in ['lab-draw-morning', 'lab-repeat-24', 'lab-repeat-count-3']) {
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.tap(find.byKey(Key(key)));
        await tester.pump();
      }
      expect(find.byKey(const Key('lab-repeat-text')), findsOneWidget);
      final add = find.text('Add ${ActionCategory.laboratory.displayName} Action');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.textContaining('3 draws daily from'), findsOneWidget);

      await tester.tap(find.text('Place orders'));
      await settle(tester);
      final draws = db.placed.single.cast<LabActionOrder>();
      expect(draws, hasLength(3));
      expect(draws.map((d) => d.seriesIndex), [1, 2, 3]);
      expect(draws.map((d) => d.seriesId).toSet(), hasLength(1));
      expect(draws.first.drawAt!.hour, 6, reason: 'the morning round');
      expect(draws[1].drawAt!.difference(draws[0].drawAt!), const Duration(days: 1));
    });

    testWidgets('the same order added twice is staged once', (tester) async {
      final (db, _) = await openOrders(tester, section: ActionCategory.followUp);
      final add = find.text('Add ${ActionCategory.followUp.displayName} Action');
      for (final title in ['Repeat CT head', 'repeat CT head ']) {
        await tester.enterText(find.byKey(const Key('followup-title')), title);
        await tester.ensureVisible(add);
        await tester.tap(add);
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('already in this order, so nothing was added'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));

      await tester.tap(find.text('Place orders'));
      await settle(tester);
      expect(db.placed.single, hasLength(1));
    });

    testWidgets('asks for orders only: no plan type, title or narrative', (tester) async {
      await openOrders(tester);
      expect(find.text('New orders'), findsOneWidget);
      expect(find.text('Place orders'), findsOneWidget);
      expect(find.text('Save & Dispatch Plan'), findsNothing);
      expect(find.text('Plan Type'), findsNothing);
      expect(find.text('Plan Title'), findsNothing);
      expect(find.text('Narrative Plan Summary'), findsNothing);
      expect(find.byKey(const Key('place-into-choice')), findsNothing,
          reason: 'no open plan to choose');
      await settle(tester);
    });

    testWidgets('places them outside any plan, once however often Save is pressed',
        (tester) async {
      final (db, exits) = await openOrders(tester);
      await tester.enterText(find.byKey(const Key('followup-title')), 'Repeat CT head');
      await tester.tap(find.text('Place orders'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Placing...'), warnIfMissed: false);
      await settle(tester);
      // And once it is placed, Save does nothing more.
      await tester.tap(find.text('Place orders'), warnIfMissed: false);
      await settle(tester);

      expect(db.created, isEmpty);
      expect(db.added, isEmpty);
      expect(db.placed, hasLength(1));
      expect(db.placed.single.single, isA<FollowUpActionOrder>());
      expect(exits, [PlanFormExit.saved]);
    });

    testWidgets('with nothing filled in or added, places nothing', (tester) async {
      final (db, exits) = await openOrders(tester, section: ActionCategory.disposition);
      await tester.tap(find.text('Place orders'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing to place'), findsOneWidget);
      await settle(tester);
      expect(db.placed, isEmpty);
      expect(db.created, isEmpty);
      expect(exits, isEmpty, reason: 'the form stays open');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('or into an open plan the clinician chooses', (tester) async {
      final (db, _) = await openOrders(tester, plans: [_plan('plan1', 'Ward round')]);
      await tester.enterText(find.byKey(const Key('followup-title')), 'Repeat CT head');
      expect(find.byKey(const Key('place-into-choice')), findsOneWidget);
      await tester.tap(find.byKey(const Key('place-into-plan1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Place orders'));
      await settle(tester);

      expect(db.placed, isEmpty);
      expect(db.added.single.$1, 'plan1');
    });

    group('asks before leaving out an order filled in but not added', () {
      final name = find.byKey(const Key('procedure-name'));

      Future<_OrdersDb> stageOneAndFillAnother(WidgetTester tester) async {
        final (db, _) = await openOrders(tester, section: ActionCategory.procedure);
        await tester.tap(find.byKey(const Key('procedure-priority-routine')));
        await tester.enterText(name, 'Chest drain');
        // The suggestions close before Add is reached.
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add ${ActionCategory.procedure.displayName} Action'));
        await tester.pumpAndSettle();
        await tester.enterText(name, 'Wound wash');
        await tester.tap(find.text('Place orders'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('unadded-order-dialog')), findsOneWidget);
        return db;
      }

      testWidgets('and adds it when asked', (tester) async {
        final db = await stageOneAndFillAnother(tester);
        await tester.tap(find.byKey(const Key('unadded-add')));
        await settle(tester);
        expect(db.placed.single.map((o) => o.title), ['Chest drain', 'Wound wash']);
      });

      testWidgets('or leaves it out', (tester) async {
        final db = await stageOneAndFillAnother(tester);
        await tester.tap(find.byKey(const Key('unadded-leave-out')));
        await settle(tester);
        expect(db.placed.single.map((o) => o.title), ['Chest drain']);
      });

      testWidgets('or goes back, placing nothing', (tester) async {
        final db = await stageOneAndFillAnother(tester);
        await tester.tap(find.text('Go back'));
        await settle(tester);
        expect(db.placed, isEmpty);
        expect(find.text('Wound wash'), findsOneWidget, reason: 'what was typed is kept');
      });
    });

    testWidgets('keeps its draft apart from a new plan\'s', (tester) async {
      await openOrders(tester);
      await tester.enterText(find.byType(TextField).first, 'Home with family');
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();

      final drafts = PatientScope.sessionFor('p1').drafts;
      expect(drafts.form('plan:e1:orders').value<Map<String, Object?>>('state'), isNotNull);
      expect(drafts.form('plan:e1').value<Map<String, Object?>>('state'), isNull);
    });
  });

  group('the bedside shortcuts', () {
    late _OrdersDb db;
    setUp(() {
      db = _OrdersDb()
        ..clinics = [_clinic]
        ..products = _formulary;
      Get.put<DatabaseService>(db);
    });

    /// The OPD panel reads the visit's clinic and the formulary from here.
    PatientController openClinic() => Get.put(PatientController(PatientRepository(db)));

    /// Lets an OPD quick order save: the allergy check and the save each
    /// wait on the (mock) database.
    Future<void> settle(WidgetTester tester) async {
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    }
    tearDown(Get.reset);

    /// Signs in as [role]: placing an order needs create_clinical_plan.
    Future<void> signInAs(WidgetTester tester, String role) async {
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(uid: 'u1', name: 'Test', email: 't@x.org', role: role);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> pump(WidgetTester tester, Widget panel) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: panel)),
      ));
      await tester.pumpAndSettle();
    }

    /// The panel under a router: a preset that is not placed opens the
    /// order form.
    Future<void> pumpRouted(WidgetTester tester, Widget panel) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, _) => Scaffold(body: SingleChildScrollView(child: panel))),
        GoRoute(
          path: '/encounters/:id/order',
          builder: (_, state) => Text('order form ${state.uri.queryParameters['section']}'),
        ),
      ]);
      await tester.pumpWidget(GetMaterialApp.router(
        routerDelegate: router.routerDelegate,
        routeInformationParser: router.routeInformationParser,
        routeInformationProvider: router.routeInformationProvider,
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('a child is not given an ER STAT adult dose: the form opens instead', (tester) async {
      await signInAs(tester, 'doctor');
      await pumpRouted(
        tester,
        ErStatOrdersPanel(encounter: _encounter(ServiceType.er), patient: _born(DateTime(2020, 5, 1))),
      );
      await tester.tap(find.text('Morphine 5mg IV STAT'));
      await tester.pumpAndSettle();
      expect(find.text('Place STAT Order'), findsNothing, reason: 'not even asked');
      expect(db.placed, isEmpty);
      expect(find.text('order form medication'), findsOneWidget);
    });

    testWidgets('an X-ray preset asks where it is done, and places it there', (tester) async {
      await signInAs(tester, 'doctor');
      await pumpRouted(tester, ErStatOrdersPanel(encounter: _encounter(ServiceType.er), patient: _patient));
      await tester.tap(find.text('Chest X-Ray STAT'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('bedside-choice')), findsOneWidget);
      await tester.tap(find.byKey(const Key('bedside-choice-department')));
      await tester.pumpAndSettle();
      final film = db.placed.single.single as RadiologyActionOrder;
      expect(film.studyCode, 'xr_chest');
      expect(film.portable, isFalse, reason: 'the department, as answered');
    });

    testWidgets('backing out of where places nothing', (tester) async {
      await signInAs(tester, 'doctor');
      await pumpRouted(tester, ErStatOrdersPanel(encounter: _encounter(ServiceType.er), patient: _patient));
      await tester.tap(find.text('Pelvis X-Ray STAT'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(db.placed, isEmpty);
    });

    testWidgets('a first-dose antibiotic opens the form for its course', (tester) async {
      await signInAs(tester, 'doctor');
      await pumpRouted(tester, ErStatOrdersPanel(encounter: _encounter(ServiceType.er), patient: _patient));
      await tester.tap(find.text('Ceftriaxone 2g IV STAT'));
      await tester.pumpAndSettle();
      expect(find.text('First dose only'), findsOneWidget);
      await tester.tap(find.byKey(const Key('stat-place-course')));
      await tester.pumpAndSettle();
      expect((db.placed.single.single as MedicationActionOrder).medication, 'Ceftriaxone');
      expect(find.text('order form medication'), findsOneWidget);
    });

    testWidgets('tetanus toxoid only, when the wound is not tetanus-prone', (tester) async {
      await signInAs(tester, 'doctor');
      await pumpRouted(tester, ErStatOrdersPanel(encounter: _encounter(ServiceType.er), patient: _patient));
      await tester.tap(find.text('Tetanus Toxoid 0.5mL IM'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stat-place')));
      await tester.pumpAndSettle();
      expect((db.placed.single.single as MedicationActionOrder).medication, 'Tetanus toxoid');
      expect(find.text('order form medication'), findsNothing);
    });

    // ER walkthrough, 2026-10-10: the pack called "Type & Crossmatch" sent
    // its own title as the one test, which the lab matched to a blood count
    // and the instruction called a group and screen.
    testWidgets('the crossmatch pack orders the catalogue tests it names', (tester) async {
      await signInAs(tester, 'doctor');
      await pumpRouted(tester, ErStatOrdersPanel(encounter: _encounter(ServiceType.er), patient: _patient));
      await tester.tap(find.text('CBC, Type & Crossmatch STAT'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Place STAT Order'));
      await tester.pumpAndSettle();
      final lab = db.placed.single.single as LabActionOrder;
      expect(lab.tests.length, 4);
      expect(lab.tests.any((t) => t == 'XM' || t.contains('Crossmatch')), isTrue);
      expect(lab.tests, isNot(contains('CBC, Type & Crossmatch STAT')));
    });

    testWidgets('tranexamic acid within 3 hours brings the 8-hour gram', (tester) async {
      await signInAs(tester, 'doctor');
      await pumpRouted(tester, ErStatOrdersPanel(encounter: _encounter(ServiceType.er), patient: _patient));
      await tester.tap(find.text('Tranexamic Acid 1g IV STAT'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('injury-within')));
      await tester.pumpAndSettle();
      final placed = db.placed.single.cast<MedicationActionOrder>();
      expect(placed.map((o) => o.medication), ['Tranexamic acid', 'Tranexamic acid']);
      expect(placed.last.toMedicationOrder().schedule.kind, ScheduleKind.continuous);
    });

    testWidgets('tranexamic acid beyond 3 hours is not placed', (tester) async {
      await signInAs(tester, 'doctor');
      await pumpRouted(tester, ErStatOrdersPanel(encounter: _encounter(ServiceType.er), patient: _patient));
      await tester.tap(find.text('Tranexamic Acid 1g IV STAT'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('injury-beyond')));
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(db.placed, isEmpty);
    });

    testWidgets('a limb X-ray opens the imaging order to choose the limb', (tester) async {
      await signInAs(tester, 'doctor');
      await pumpRouted(tester, ErStatOrdersPanel(encounter: _encounter(ServiceType.er), patient: _patient));
      await tester.tap(find.text('Limb X-Ray STAT'));
      await tester.pumpAndSettle();
      expect(db.placed, isEmpty);
      expect(find.text('order form radiology'), findsOneWidget);
    });

    testWidgets('doxycycline waits while pregnancy is possible', (tester) async {
      await signInAs(tester, 'doctor');
      openClinic();
      await pumpRouted(
        tester,
        OpdPrescriptionsOrdersPanel(
          encounter: _encounter(ServiceType.opd, clinicId: 'clinic-1'),
          patient: _born(DateTime(1998, 3, 1), gender: Gender.female),
          actions: const [],
        ),
      );
      await tester.tap(find.text('Doxycycline 100 mg'));
      await tester.pumpAndSettle();
      expect(db.placed, isEmpty);
      expect(find.text('order form medication'), findsOneWidget);
    });

    testWidgets('ORS is as needed, with nothing between sachets', (tester) async {
      await signInAs(tester, 'doctor');
      openClinic();
      await pump(
        tester,
        OpdPrescriptionsOrdersPanel(
          encounter: _encounter(ServiceType.opd, clinicId: 'clinic-1'),
          patient: _patient,
          actions: const [],
        ),
      );
      await tester.tap(find.text('Oral Rehydration Salts (ORS)'));
      await settle(tester);
      final order = (db.placed.single.single as MedicationActionOrder).toMedicationOrder();
      expect(order.schedule.kind, ScheduleKind.prn);
      expect(order.schedule.minIntervalMinutes, 0);
      expect(order.indication, 'After each loose stool');

      // A sachet a minute ago does not hold back the next.
      final given = DateTime.now().subtract(const Duration(minutes: 1));
      final availability = MedicationSchedulerService.isPrnAvailable(
        order.copyWith(id: 'ors'),
        [
          MedicationAdministrationRecord(
            id: 'm1',
            medicationOrderId: 'ors',
            patientId: 'p1',
            encounterId: 'e1',
            administeredTime: given,
            status: AdministrationStatus.given,
            createdAt: given,
          ),
        ],
      );
      expect(availability.isAvailable, isTrue, reason: availability.reason);
    });

    testWidgets('the ward is not offered orders it may not place', (tester) async {
      await signInAs(tester, 'nurse');
      await pump(tester, ErStatOrdersPanel(encounter: _encounter(ServiceType.er), patient: _patient));
      expect(find.text('Custom Order'), findsNothing);
      await tester.tap(find.text('Morphine 5mg IV STAT'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Place STAT Order'), findsNothing);
      expect(db.placed, isEmpty);
    });

    testWidgets('an ER STAT drug is one dose now, outside any plan', (tester) async {
      await signInAs(tester, 'doctor');
      await pump(tester, ErStatOrdersPanel(encounter: _encounter(ServiceType.er), patient: _patient));
      await tester.tap(find.text('Morphine 5mg IV STAT'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Place STAT Order'));
      await tester.pumpAndSettle();

      expect(db.created, isEmpty, reason: 'no plan per tap');
      final drug = db.placed.single.single as MedicationActionOrder;
      expect(drug.medication, 'Morphine');
      expect(drug.frequency, 'STAT');
      // How it is given is its instruction; it was filed as the indication.
      expect(drug.toMedicationOrder().instructions, 'Morphine 5 mg IV slow push over 2 minutes');
      expect(drug.toMedicationOrder().indication, isNull);
      final order = drug.toMedicationOrder();
      expect(order.dose, '5');
      expect(order.unit, 'mg');
      expect(order.schedule.kind, ScheduleKind.oneTime);
      expect(order.course.kind, CourseKind.singleDose);
    });

    testWidgets('an ER STAT lab waits to be done, so the Pending list shows it',
        (tester) async {
      await signInAs(tester, 'doctor');
      await pump(tester, ErStatOrdersPanel(encounter: _encounter(ServiceType.er), patient: _patient));
      await tester.tap(find.text('POC Bedside Glucose STAT'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Place STAT Order'));
      await tester.pumpAndSettle();

      final lab = db.placed.single.single;
      expect(lab.status, isNot('active'));
      expect(ActionFilter.pending.admits(lab), isTrue);
    });

    testWidgets('an OPD prescription keeps its dose, frequency and course', (tester) async {
      await signInAs(tester, 'doctor');
      openClinic();
      await pump(
        tester,
        OpdPrescriptionsOrdersPanel(
          encounter: _encounter(ServiceType.opd, clinicId: 'clinic-1'),
          patient: _patient,
          actions: const [],
        ),
      );
      await tester.tap(find.text('Amoxicillin 500 mg'));
      await settle(tester);

      expect(db.created, isEmpty);
      final order = (db.placed.single.single as MedicationActionOrder).toMedicationOrder();
      expect(order.medicationName, 'Amoxicillin');
      // The product the clinic named: the pharmacy dispenses that one.
      expect(order.drugProductId, 'dp-amox');
      expect(order.formulation, '500 mg capsule');
      expect(order.orderKind, MedicationOrderKind.prescription);
      expect(order.supplySource, PrescriptionSupply.pharmacy);
      expect(order.dose, '500');
      expect(order.unit, 'mg');
      expect(order.route, 'PO');
      expect(order.instructions, 'PO TDS x 5 days (15 caps)');
      expect(order.indication, isNull);
      expect(order.schedule.timesPerDay, 3);
      expect(order.course.kind, CourseKind.duration);
      expect(order.course.durationDays, 5);
    });

    testWidgets('a drug the formulary does not stock is shown, and not ordered', (tester) async {
      await signInAs(tester, 'doctor');
      openClinic();
      await pump(
        tester,
        OpdPrescriptionsOrdersPanel(
          encounter: _encounter(ServiceType.opd, clinicId: 'clinic-1'),
          patient: _patient,
          actions: const [],
        ),
      );
      expect(find.byKey(const Key('opd-quick-order-unlisted-ciprofloxacin-500')), findsOneWidget);
      expect(find.text('Not in the formulary'), findsOneWidget);
      await tester.tap(find.text('Ciprofloxacin 500 mg'), warnIfMissed: false);
      await settle(tester);
      expect(db.placed, isEmpty);
    });

    testWidgets('an OPD lab quick order asks for its catalog tests', (tester) async {
      await signInAs(tester, 'doctor');
      openClinic();
      await pump(
        tester,
        OpdPrescriptionsOrdersPanel(
          encounter: _encounter(ServiceType.opd, clinicId: 'clinic-1'),
          patient: _patient,
          actions: const [],
        ),
      );
      await tester.tap(find.text('Malaria RDT'));
      await settle(tester);
      final lab = db.placed.single.single as LabActionOrder;
      expect(lab.tests, ['Malaria RDT']);
      expect(lab.clinicalNotes, 'Rapid antigen test');
    });

    testWidgets('one tap, one order', (tester) async {
      await signInAs(tester, 'doctor');
      openClinic();
      await pump(
        tester,
        OpdPrescriptionsOrdersPanel(
          encounter: _encounter(ServiceType.opd, clinicId: 'clinic-1'),
          patient: _patient,
          actions: const [],
        ),
      );
      await tester.tap(find.text('Malaria RDT'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Malaria RDT'), warnIfMissed: false);
      await settle(tester);
      expect(db.placed, hasLength(1));
    });

    testWidgets('the ward is not offered OPD quick orders', (tester) async {
      await signInAs(tester, 'nurse');
      openClinic();
      await pump(
        tester,
        OpdPrescriptionsOrdersPanel(
          encounter: _encounter(ServiceType.opd, clinicId: 'clinic-1'),
          patient: _patient,
          actions: const [],
        ),
      );
      expect(find.text('Full order form'), findsNothing);
      await tester.tap(find.text('Amoxicillin 500 mg'), warnIfMissed: false);
      await settle(tester);
      expect(db.placed, isEmpty);
    });
  });
}
