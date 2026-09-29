import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/care_order_kind.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/order_repeat.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/care_status_strip.dart';

// Code status, isolation, precautions, diet, weight-bearing and the rest are
// nursing instructions with a kind: one of each in force, shown in the
// chart's header, "Code status not recorded" until one is ordered.

final _now = DateTime(2026, 9, 29, 8);

NursingInstructionActionOrder _care(
  CareSpec spec, {
  String id = 'o1',
  String status = 'ordered',
  Duration ago = const Duration(hours: 1),
}) {
  final order = careOrder(spec, patientId: 'p1', encounterId: 'e1', planId: 'plan1');
  final at = DateTime.now().subtract(ago).toUtc().toIso8601String();
  return parseClinicalActionFromMap({
    ...order.toMap(),
    'id': id,
    'status': status,
    'createdAt': at,
    'updatedAt': at,
  }) as NursingInstructionActionOrder;
}

void main() {
  group('a care order says what it is', () {
    test('its kind and spec survive the round trip through details', () {
      final spec = CareSpec(CareOrderKind.codeStatus, choice: 'dnr', extras: const ['noIcu']);
      final read = _care(spec);

      expect(read.careKind, CareOrderKind.codeStatus);
      expect(read.careSpec!.choice, 'dnr');
      expect(read.careSpec!.extras, ['noIcu']);
      expect(read.title, 'Code status: Do not resuscitate (no CPR) - No ICU transfer');
      expect(read.careScope, '');
    });

    test('a kind this build does not know reads as the instruction it says', () {
      final read = parseClinicalActionFromMap({
        'id': 'x',
        'patientId': 'p1',
        'encounterId': 'e1',
        'planId': 'plan1',
        'actionCategory': 'nursingInstruction',
        'createdAt': _now.toUtc().toIso8601String(),
        'updatedAt': _now.toUtc().toIso8601String(),
        'instruction': 'Proning schedule',
        'kind': 'proning',
        'spec': {'choice': 'q4h'},
      }) as NursingInstructionActionOrder;
      expect(read.careKind, isNull);
      expect(read.careSpec, isNull);
      expect(read.title, 'Proning schedule');
    });

    test('titles read the way the ward says them', () {
      final midnight = DateTime(2026, 9, 30);
      expect(CareSpec(CareOrderKind.diet, choice: 'npo', from: midnight).title,
          'Nil by mouth from 30 Sep 00:00');
      expect(
          CareSpec(CareOrderKind.diet,
                  choice: 'soft', extras: const ['diabetic', 'pureed'], fluidRestrictionMl: 1500)
              .title,
          'Soft diet - diabetic, pureed; fluid restriction 1500 mL/day');
      expect(CareSpec(CareOrderKind.isolation, extras: const ['contact', 'droplet']).title,
          'Contact + Droplet isolation');
      expect(CareSpec(CareOrderKind.weightBearing, choice: 'nwb', limb: 'leftLeg').title,
          'Non-weight-bearing - left leg');
      expect(
          CareSpec(CareOrderKind.oxygen, choice: 'nasalCannula', flowLpm: 2, spo2Low: 94, spo2High: 98)
              .title,
          'Oxygen by nasal cannula, 2 L/min - target SpO2 94-98%');
      expect(CareSpec(CareOrderKind.device, choice: 'cCollar').title, 'Cervical collar');
    });

    test('what it is in force for: a limb, a precaution, a device and site', () {
      expect(CareSpec(CareOrderKind.weightBearing, choice: 'nwb', limb: 'leftLeg').scope, 'leftLeg');
      expect(CareSpec(CareOrderKind.precaution, choice: 'falls').scope, 'falls');
      expect(CareSpec(CareOrderKind.device, choice: 'splint', site: ' Left Forearm ').scope,
          'splint|left forearm');
      expect(CareSpec(CareOrderKind.diet, choice: 'npo').scope, '');
    });

    test('the form is told what it still needs', () {
      expect(CareSpec(CareOrderKind.codeStatus).missing, ['Choose the code status.']);
      expect(CareSpec(CareOrderKind.isolation).missing, ['Choose the type of isolation.']);
      expect(CareSpec(CareOrderKind.weightBearing, choice: 'pwb').missing, ['Choose the limb.']);
      expect(CareSpec(CareOrderKind.restraint, choice: 'softLimb').missing,
          ['A restraint is reviewed: say by when.']);
      expect(CareSpec(CareOrderKind.oxygen, choice: 'faceMask').missing,
          ['Give the target SpO2 range.']);
      expect(CareSpec(CareOrderKind.oxygen, choice: 'faceMask', spo2Low: 94, spo2High: 98).missing,
          isEmpty);
    });

    test('decisions nursing carries out but does not make are the prescriber\'s', () {
      expect(
        CareOrderKind.values.where((k) => k.prescriberOnly),
        [
          CareOrderKind.codeStatus,
          CareOrderKind.restraint,
          CareOrderKind.diet,
          CareOrderKind.activity,
          CareOrderKind.weightBearing,
          CareOrderKind.oxygen,
        ],
      );
    });

    test('a repeated diet is still a diet', () {
      final repeated = repeatOf(
        _care(CareSpec(CareOrderKind.diet, choice: 'clear')),
        planId: 'plan2',
        now: _now,
      ) as NursingInstructionActionOrder;
      expect(repeated.careKind, CareOrderKind.diet);
      expect(repeated.careSpec!.choice, 'clear');
      expect(repeated.careScope, '');
    });
  });

  group('what is in force', () {
    test('one per kind and scope, the newest; closed and held orders are not', () {
      final care = CareInForce.of([
        _care(CareSpec(CareOrderKind.diet, choice: 'npo'), id: 'npo', ago: const Duration(hours: 5)),
        _care(CareSpec(CareOrderKind.diet, choice: 'clear'), id: 'clear'),
        _care(CareSpec(CareOrderKind.diet, choice: 'regular'), id: 'held', status: 'held'),
        _care(CareSpec(CareOrderKind.weightBearing, choice: 'nwb', limb: 'leftLeg'), id: 'l'),
        _care(CareSpec(CareOrderKind.weightBearing, choice: 'pwb', limb: 'rightLeg'), id: 'r'),
        _care(CareSpec(CareOrderKind.isolation, extras: const ['contact']),
            id: 'iso', status: 'discontinued'),
        _care(CareSpec(CareOrderKind.oxygen, choice: 'nasalCannula', spo2Low: 94, spo2High: 98),
            id: 'o2'),
      ]);
      expect(care.orders.map((o) => o.id), ['clear', 'l', 'r', 'o2']);
      expect(care.codeStatus, isNull);
      // Oxygen is in force, but is the Action Centre's, not the header's.
      expect(care.inHeader.map((o) => o.id), ['clear', 'l', 'r']);
    });
  });

  group('the chart header', () {
    Future<void> pumpStrip(WidgetTester tester, List<ClinicalAction> actions,
        {Set<CareOrderKind>? kinds}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: CareStatusStrip(actions: actions, kinds: kinds))),
      ));
    }

    String chip(WidgetTester tester, String kind) => tester
        .widget<Text>(find.descendant(
          of: find.byKey(Key('care-chip-$kind')),
          matching: find.byType(Text),
        ))
        .data!;

    testWidgets('says when no code status has been ordered, rather than presume one',
        (tester) async {
      await pumpStrip(tester, const []);
      expect(chip(tester, 'codeStatus'), 'Code status not recorded');
    });

    testWidgets('shows the code status, nil by mouth and weight-bearing in force', (tester) async {
      await pumpStrip(tester, [
        _care(CareSpec(CareOrderKind.codeStatus, choice: 'dnr'), id: 'code'),
        _care(CareSpec(CareOrderKind.diet, choice: 'npo'), id: 'npo'),
        _care(CareSpec(CareOrderKind.weightBearing, choice: 'nwb', limb: 'leftLeg'), id: 'l'),
        _care(CareSpec(CareOrderKind.weightBearing, choice: 'fwb', limb: 'rightArm'), id: 'r'),
        _care(CareSpec(CareOrderKind.activity, choice: 'chair'), id: 'act'),
      ]);
      expect(chip(tester, 'codeStatus'), 'DNR');
      expect(chip(tester, 'diet'), 'NPO');
      expect(chip(tester, 'weightBearing'), 'NWB L leg · FWB R arm');
      expect(find.byKey(const Key('care-chip-activity')), findsNothing);
    });

    testWidgets('a held diet waits off the header until released', (tester) async {
      await pumpStrip(tester, [
        _care(CareSpec(CareOrderKind.diet, choice: 'regular'), id: 'held', status: 'held'),
      ]);
      expect(find.byKey(const Key('care-chip-diet')), findsNothing);
    });

    testWidgets('a ward card shows only the kinds asked for', (tester) async {
      await pumpStrip(tester, [
        _care(CareSpec(CareOrderKind.isolation, extras: const ['airborne']), id: 'iso'),
        _care(CareSpec(CareOrderKind.diet, choice: 'npo'), id: 'npo'),
      ], kinds: {CareOrderKind.codeStatus, CareOrderKind.isolation});
      expect(chip(tester, 'isolation'), 'Isolation: airborne');
      expect(find.byKey(const Key('care-chip-diet')), findsNothing);
      expect(find.byKey(const Key('care-chip-codeStatus')), findsOneWidget);
    });
  });

  group('the plan form writes a care order', () {
    setUp(() {
      Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
      Get.put(PatientSessionRegistry());
    });
    tearDown(Get.reset);

    Future<_PlansDb> open(WidgetTester tester) async {
      final db = _PlansDb();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      tester.view.physicalSize = const Size(1400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: ClinicalPlanForm(
            patientId: 'p1',
            encounterId: 'e1',
            initialCategory: ActionCategory.nursingInstruction,
            addingTo: ClinicalPlan(
              id: 'plan1',
              patientId: 'p1',
              encounterId: 'e1',
              title: 'Ward round',
              planType: PlanType.wardRoundPlan,
              createdAt: _now,
              updatedAt: _now,
              status: PlanStatus.active,
            ),
            onExit: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return db;
    }

    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    final stage = find.text('Add ${ActionCategory.nursingInstruction.displayName} Action');

    testWidgets('nil by mouth from midnight, as a diet', (tester) async {
      final db = await open(tester);
      await tap(tester, find.byKey(const Key('care-kind-diet')));
      await tap(tester, find.byKey(const Key('care-choice-npo')));
      await tap(tester, find.byKey(const Key('care-npo-midnight')));
      expect(
        tester.widget<Text>(find.byKey(const Key('care-order-preview'))).data,
        startsWith('Orders: Nil by mouth from '),
      );
      await tap(tester, stage);
      await tap(tester, find.text('Add to plan'));
      await settle(tester);

      final saved = db.added.single.$2.single as NursingInstructionActionOrder;
      expect(saved.careKind, CareOrderKind.diet);
      expect(saved.careSpec!.choice, 'npo');
      expect(saved.careSpec!.from, isNotNull);
      expect(saved.title, startsWith('Nil by mouth from '));
      expect(saved.toMap()['careScope'], '');
    });

    testWidgets('a code status is not staged until it says which', (tester) async {
      final db = await open(tester);
      await tap(tester, find.byKey(const Key('care-kind-codeStatus')));
      expect(
        tester.widget<Text>(find.byKey(const Key('care-order-preview'))).data,
        'Choose the code status.',
      );
      await tap(tester, stage);
      await tap(tester, find.byKey(const Key('care-choice-dnrDni')));
      await tap(tester, find.byKey(const Key('care-extra-noIcu')));
      await tap(tester, stage);
      await tap(tester, find.text('Add to plan'));
      await settle(tester);

      final saved = db.added.single.$2.single as NursingInstructionActionOrder;
      expect(saved.careKind, CareOrderKind.codeStatus);
      expect(saved.title, 'Code status: No CPR, no intubation - No ICU transfer');
    });
  });
}

class _PlansDb extends MockDatabaseService {
  final added = <(String, List<ClinicalAction>)>[];

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(String encounterId) =>
      Stream.value(const []);

  @override
  Future<String> addToClinicalPlan({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
  }) async {
    added.add((plan.id, actions));
    return plan.id;
  }
}
