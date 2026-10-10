// Which checkpoint forms an encounter owes, worked out as
// checkpoint_forms_due_for works it out (20261115100000, 20261120100000), and a discharge
// held until the required ones are signed.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/checkpoint_form.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/surgical_procedure.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/checkpoint_forms/care_prompts_due_chip.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/checkpoint_forms/checkpoint_forms_hold_banner.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/checkpoint_forms/encounter_checkpoint_forms_card.dart';

const _field = CheckpointFormField(
  key: 'note',
  label: 'Note',
  type: CheckpointFieldType.text,
  required: true,
);

CheckpointForm _form(
  String code,
  List<CheckpointTrigger> triggers, {
  bool holds = true,
  bool active = true,
}) => CheckpointForm(
  id: 'f_$code',
  code: code,
  name: code,
  fields: const [_field],
  triggers: triggers,
  requiredForDischarge: holds,
  active: active,
);

final _admission = ClinicalService(
  id: 'e1',
  patientId: 'p1',
  type: ServiceType.admission,
  timestamp: DateTime.utc(2026, 10, 1),
  serviceLineId: 'sl-surgery',
);

const _laparotomy = CheckpointActionFact(
  id: 'op1',
  category: ActionCategory.surgery,
  status: 'completed',
  title: 'Laparotomy, loop colostomy',
  procedures: [
    (name: 'Loop colostomy', region: 'abdomen', specialty: 'General Surgery'),
  ],
);

const _amputation = CheckpointActionFact(
  id: 'op2',
  category: ActionCategory.surgery,
  status: 'completed',
  title: 'Below-knee amputation',
  procedures: [
    (
      name: 'Below-knee amputation',
      region: 'lower_extremity_left',
      specialty: 'Orthopedics',
    ),
  ],
);

void main() {
  group('CheckpointFormDue.evaluate', () {
    List<CheckpointFormDue> due(
      List<CheckpointForm> forms, {
      List<CheckpointActionFact> actions = const [],
      List<CheckpointFormResponse> responses = const [],
    }) => CheckpointFormDue.evaluate(
      encounter: _admission,
      forms: forms,
      responses: responses,
      actions: actions,
    );

    test('encounter events, narrowed by type and service line', () {
      final result = due([
        _form('arrival', const [
          CheckpointTrigger(event: CheckpointEvent.arrival),
        ]),
        _form('er_arrival', const [
          CheckpointTrigger(
            event: CheckpointEvent.arrival,
            serviceTypes: [ServiceType.er],
          ),
        ]),
        _form('admitted', const [
          CheckpointTrigger(event: CheckpointEvent.admission),
        ]),
        _form('surgery_line', const [
          CheckpointTrigger(
            event: CheckpointEvent.joinedServiceLine,
            serviceLineIds: ['sl-surgery'],
          ),
        ]),
        _form('burns_line', const [
          CheckpointTrigger(
            event: CheckpointEvent.joinedServiceLine,
            serviceLineIds: ['sl-burns'],
          ),
        ]),
        _form('triaged', const [
          CheckpointTrigger(event: CheckpointEvent.triage),
        ]),
        _form('by_hand', const [
          CheckpointTrigger(event: CheckpointEvent.manual),
        ]),
        _form('off', const [
          CheckpointTrigger(event: CheckpointEvent.arrival),
        ], active: false),
      ]);
      expect(result.map((d) => d.formCode).toSet(), {
        'arrival',
        'admitted',
        'surgery_line',
      });
      expect(
        result.every((d) => d.sourceType == CheckpointSourceType.encounter),
        isTrue,
      );
    });

    test('an outpatient visit is never admitted, and arrives at check-in', () {
      final forms = [
        _form('arrival', const [
          CheckpointTrigger(event: CheckpointEvent.arrival),
        ]),
        _form('admitted', const [
          CheckpointTrigger(event: CheckpointEvent.admission),
        ]),
      ];
      List<String> codes(ClinicalService visit) => CheckpointFormDue.evaluate(
        encounter: visit,
        forms: forms,
        responses: const [],
        actions: const [],
      ).map((d) => d.formCode).toList();

      // Checked in: the booking is kept in admissionDateTime.
      final checkedIn = ClinicalService(
        id: 'o1',
        patientId: 'p1',
        type: ServiceType.opd,
        timestamp: DateTime.utc(2026, 10, 6, 9, 20),
        admissionDateTime: DateTime.utc(2026, 10, 6, 9),
      );
      expect(codes(checkedIn), ['arrival']);

      final booked = checkedIn.copyWith(isAdmissionScheduled: true);
      expect(codes(booked), isEmpty);
    });

    test('an operation, once each, matched on its procedures', () {
      final result = due(
        [
          _form('abdomen', const [
            CheckpointTrigger(
              event: CheckpointEvent.operationSigned,
              regions: [AnatomicalRegion.abdomen],
            ),
          ]),
          _form('any_op', const [
            CheckpointTrigger(event: CheckpointEvent.operationSigned),
          ]),
          _form('ortho', const [
            CheckpointTrigger(
              event: CheckpointEvent.operationSigned,
              specialties: ['orthopedics'],
            ),
          ]),
        ],
        actions: const [_laparotomy, _amputation],
      );
      Set<String> of(String code) => {
        for (final d in result)
          if (d.formCode == code) d.sourceId!,
      };
      expect(of('abdomen'), {'op1'});
      expect(of('ortho'), {'op2'});
      expect(of('any_op'), {'op1', 'op2'});
      expect(
        result.firstWhere((d) => d.formCode == 'abdomen').title,
        'abdomen (Laparotomy, loop colostomy)',
      );
    });

    test('a keyword suggests and never holds discharge', () {
      final result = due(
        [
          _form('colostomy', const [
            CheckpointTrigger(
              event: CheckpointEvent.operationSigned,
              keywords: ['Colostomy'],
            ),
          ]),
          // Suggested by one rule, obliged by another: obliged.
          _form('both', const [
            CheckpointTrigger(
              event: CheckpointEvent.operationSigned,
              keywords: ['colostomy'],
            ),
            CheckpointTrigger(
              event: CheckpointEvent.operationSigned,
              regions: [AnatomicalRegion.abdomen],
            ),
          ]),
        ],
        actions: const [_laparotomy, _amputation],
      );
      final colostomy = result.singleWhere((d) => d.formCode == 'colostomy');
      expect(colostomy.sourceId, 'op1');
      expect(colostomy.suggested, isTrue);
      expect(colostomy.holdsDischarge, isFalse);
      final both = result.singleWhere((d) => d.formCode == 'both');
      expect(both.suggested, isFalse);
      expect(both.holdsDischarge, isTrue);
    });

    test('orders by category and status; a disposition plans discharge', () {
      final forms = [
        _form('consult_done', const [
          CheckpointTrigger(
            event: CheckpointEvent.actionCompleted,
            actionCategories: [ActionCategory.consultation],
          ),
        ]),
        _form('consult_asked', const [
          CheckpointTrigger(
            event: CheckpointEvent.actionOrdered,
            actionCategories: [ActionCategory.consultation],
          ),
        ]),
        _form('leaving', const [
          CheckpointTrigger(event: CheckpointEvent.dischargePlanned),
        ]),
      ];
      const asked = CheckpointActionFact(
        id: 'c1',
        category: ActionCategory.consultation,
        status: 'requested',
        title: 'Ortho opinion',
      );
      expect(due(forms, actions: [asked]).map((d) => d.formCode), [
        'consult_asked',
      ]);
      const withdrawn = CheckpointActionFact(
        id: 'c1',
        category: ActionCategory.consultation,
        status: 'cancelled',
        title: 'Ortho opinion',
      );
      expect(due(forms, actions: [withdrawn]), isEmpty);
      const leaving = CheckpointActionFact(
        id: 'd1',
        category: ActionCategory.disposition,
        status: 'ordered',
        title: 'Discharge home',
      );
      expect(due(forms, actions: [leaving]).single.formCode, 'leaving');
    });

    test('a signed response clears the hold; a draft does not', () {
      final forms = [
        _form('admitted', const [
          CheckpointTrigger(event: CheckpointEvent.admission),
        ]),
      ];
      CheckpointFormResponse response(CheckpointResponseStatus status) =>
          CheckpointFormResponse(
            id: 'r1',
            formId: 'f_admitted',
            formVersion: 1,
            encounterId: 'e1',
            patientId: 'p1',
            snapshotName: 'admitted',
            status: status,
          );
      expect(due(forms).single.holdsDischarge, isTrue);
      final draft = due(
        forms,
        responses: [response(CheckpointResponseStatus.draft)],
      ).single;
      expect(draft.responseId, 'r1');
      expect(draft.holdsDischarge, isTrue);
      expect(
        due(
          forms,
          responses: [response(CheckpointResponseStatus.signed)],
        ).single.holdsDischarge,
        isFalse,
      );
    });

    test('reads a row of checkpoint_forms_due', () {
      final d = CheckpointFormDue.fromMap({
        'form_id': 'f1',
        'form_code': 'post_op',
        'form_name': 'Post-op',
        'required_for_discharge': true,
        'suggested': false,
        'source_type': 'action',
        'source_id': 'op1',
        'source_label': 'Laparotomy',
        'response_id': null,
        'response_status': null,
      });
      expect(d.sourceType, CheckpointSourceType.action);
      expect(d.title, 'Post-op (Laparotomy)');
      expect(d.holdsDischarge, isTrue);
      // A row from before 20261230500000 holds the default ways of leaving.
      expect(d.holdsDispositions, CheckpointForm.defaultHoldsDispositions);
      final referral = CheckpointFormDue.fromMap({
        'form_id': 'f1',
        'required_for_discharge': true,
        'holds_dispositions': ['referToHospital'],
      });
      expect(referral.holds(EncounterDisposition.referToHospital), isTrue);
      expect(referral.holds(EncounterDisposition.dischargeHome), isFalse);
    });

    test('holds only the ways of leaving the form names', () {
      final d = due([
        _form('admitted', const [
          CheckpointTrigger(event: CheckpointEvent.admission),
        ]),
      ]).single;
      expect(d.holds(EncounterDisposition.dischargeHome), isTrue);
      expect(d.holds(EncounterDisposition.scheduleOpd), isTrue);
      expect(d.holds(EncounterDisposition.referToHospital), isTrue);
      expect(d.holds(EncounterDisposition.inpatientAdmission), isFalse);
      expect(d.holds(EncounterDisposition.deceased), isFalse);
      expect(d.holds(EncounterDisposition.leftAgainstMedicalAdvice), isFalse);
      expect(d.holds(EncounterDisposition.internalTransfer), isFalse);
    });

    test('a keyword on an encounter event suggests nothing', () {
      // The server reads no keyword there (20261230500000), and the app
      // never writes one; a stored one must not turn a hold into a
      // suggestion.
      final d = due([
        _form('admitted', const [
          CheckpointTrigger(
            event: CheckpointEvent.admission,
            keywords: ['fracture'],
          ),
        ]),
      ]).single;
      expect(d.suggested, isFalse);
      expect(d.holdsDischarge, isTrue);
    });

    test('a board counts what is left, and since when', () {
      final due = [
        CheckpointFormDue(
          formId: 'f1',
          formCode: 'a',
          formName: 'A',
          requiredForDischarge: true,
          dueSince: DateTime.utc(2026, 10, 1, 10),
        ),
        CheckpointFormDue(
          formId: 'f2',
          formCode: 'b',
          formName: 'B',
          dueSince: DateTime.utc(2026, 10, 1, 8),
        ),
        // Suggested, signed and waived are not counted.
        const CheckpointFormDue(
          formId: 'f3',
          formCode: 'c',
          formName: 'C',
          suggested: true,
        ),
        const CheckpointFormDue(
          formId: 'f4',
          formCode: 'd',
          formName: 'D',
          responseId: 'r4',
          responseStatus: CheckpointResponseStatus.signed,
        ),
        const CheckpointFormDue(
          formId: 'f5',
          formCode: 'e',
          formName: 'E',
          requiredForDischarge: true,
          responseId: 'r5',
          responseStatus: CheckpointResponseStatus.waived,
        ),
      ];
      final s = CheckpointDueSummary.of('e1', due)!;
      expect(s.toFill, 2);
      expect(s.holding, 1);
      expect(s.dueSince, DateTime.utc(2026, 10, 1, 8));
      expect(CheckpointDueSummary.of('e1', due.skip(2).toList()), isNull);
      expect(
        CheckpointFormDue.waitLabel(const Duration(minutes: 45)),
        '45 min',
      );
      expect(CheckpointFormDue.waitLabel(const Duration(hours: 30)), '30 h');
      expect(CheckpointFormDue.waitLabel(const Duration(days: 3)), '3 days');
    });

    test('an arrival prompt is due since the visit began', () {
      final d = due([
        _form('arrived', const [
          CheckpointTrigger(event: CheckpointEvent.arrival),
        ]),
      ]).single;
      expect(d.dueSince, _admission.timestamp);
    });

    test('a form holding discharge must name a way of leaving', () {
      final form = _form('leaving', const []);
      expect(form.schemaError(), isNull);
      expect(
        form.copyWith(holdsDispositions: const {}).schemaError(),
        'Choose at least one way of leaving that the form holds.',
      );
      expect(
        form
            .copyWith(requiredForDischarge: false, holdsDispositions: const {})
            .schemaError(),
        isNull,
      );
    });
  });

  group('the mock holds discharge as the server does', () {
    late MockDatabaseService db;

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      await db.addEncounter(_admission);
      await db.createClinicalPlanWithActions(
        plan: ClinicalPlan(
          id: 'plan_d1',
          patientId: 'p1',
          encounterId: 'e1',
          title: 'Disposition Plan',
          planType: PlanType.dispositionPlan,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        actions: [
          DispositionActionOrder(
            id: 'd1',
            patientId: 'p1',
            encounterId: 'e1',
            planId: 'plan_d1',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
            disposition: EncounterDisposition.dischargeHome,
          ),
        ],
      );
    });

    Future<void> discharge() => db.executeEncounterDischarge(
      encounterId: 'e1',
      patientId: 'p1',
      dispositionOrderId: 'd1',
      disposition: EncounterDisposition.dischargeHome,
      executedById: 'nurse_1',
    );

    Future<ClinicalService> encounter() async =>
        (await db.getAllEncountersStream().first).firstWhere(
          (e) => e.id == 'e1',
        );

    test('until the required form is signed', () async {
      final formId = await db.addCheckpointForm(
        _form('leaving', const [
          CheckpointTrigger(event: CheckpointEvent.dischargePlanned),
        ]),
      );
      final owed = await db.getCheckpointFormsDue('e1');
      expect(owed.single.formCode, 'leaving');

      await expectLater(
        discharge(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Sign the required care prompts first: leaving'),
          ),
        ),
      );
      expect((await encounter()).dischargeDateTime, isNull);

      await db.saveCheckpointFormResponse(
        formId: formId,
        encounterId: 'e1',
        values: {'note': 'Home with family'},
        sign: true,
      );
      await discharge();
      expect((await encounter()).dischargeDateTime, isNotNull);
    });

    test('a form that names other ways of leaving does not', () async {
      await db.addCheckpointForm(
        _form('admission_only', const [
          CheckpointTrigger(event: CheckpointEvent.dischargePlanned),
        ]).copyWith(
          holdsDispositions: {EncounterDisposition.inpatientAdmission},
        ),
      );
      expect(
        (await db.getCheckpointFormsDue('e1')).single.holdsDischarge,
        isTrue,
      );
      await discharge();
      expect((await encounter()).dischargeDateTime, isNotNull);
    });

    test('a closed visit finishes what it owed, and takes nothing new', () async {
      final owedId = await db.addCheckpointForm(
        _form('leaving', const [
          CheckpointTrigger(event: CheckpointEvent.dischargePlanned),
        ], holds: false),
      );
      await discharge();

      // Added after discharge: not owed by the closed visit.
      final laterId = await db.addCheckpointForm(
        _form('later', const [
          CheckpointTrigger(event: CheckpointEvent.dischargePlanned),
        ]),
      );
      expect((await db.getCheckpointFormsDue('e1')).map((d) => d.formCode), [
        'leaving',
      ]);

      await db.saveCheckpointFormResponse(
        formId: owedId,
        encounterId: 'e1',
        values: {'note': 'Home with family'},
        sign: true,
      );
      final finished =
          (await db.getCheckpointFormResponsesStream('e1').first).single;
      expect(finished.afterClose, isTrue);

      await expectLater(
        db.saveCheckpointFormResponse(
          formId: laterId,
          encounterId: 'e1',
          values: {'note': 'Too late'},
          sign: true,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('takes no new care prompts'),
          ),
        ),
      );
      await expectLater(
        db.saveCheckpointFormResponse(
          formId: owedId,
          encounterId: 'e1',
          values: {'note': 'Changed'},
          sign: true,
          basedOn: finished.updatedAt,
          reason: 'Second thoughts',
        ),
        throwsA(isA<StateError>()),
        reason: 'nothing finished is amended once closed',
      );
    });

    test('a form that does not hold discharge does not', () async {
      await db.addCheckpointForm(
        _form('optional', const [
          CheckpointTrigger(event: CheckpointEvent.dischargePlanned),
        ], holds: false),
      );
      await discharge();
      expect((await encounter()).dischargeDateTime, isNotNull);
    });
  });

  group('on screen', () {
    const holding = CheckpointFormDue(
      formId: 'f1',
      formCode: 'post_op',
      formName: 'Post-operative record',
      requiredForDischarge: true,
      sourceType: CheckpointSourceType.action,
      sourceId: 'op1',
      sourceLabel: 'Laparotomy',
    );
    const suggested = CheckpointFormDue(
      formId: 'f2',
      formCode: 'colostomy',
      formName: 'Colostomy details',
      requiredForDischarge: true,
      suggested: true,
      sourceType: CheckpointSourceType.action,
      sourceId: 'op1',
      sourceLabel: 'Laparotomy',
    );

    Widget app(Widget child, {double scale = 1.0}) => MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, routes) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: routes!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: child,
        ),
      ),
    );

    testWidgets('the card lists what is due, and what it is for', (
      tester,
    ) async {
      CheckpointFormDue? opened;
      await tester.pumpWidget(
        app(
          CheckpointFormsCard(
            encounter: _admission,
            forms: [
              _form('post_op', const []).copyWith(id: 'f1'),
              _form('colostomy', const []).copyWith(id: 'f2'),
            ],
            responses: const [],
            due: const [holding, suggested],
            canFill: true,
            onOpen: (_, _, due) => opened = due,
          ),
        ),
      );
      expect(find.text('2 to fill in'), findsOneWidget);
      expect(find.text('1 care prompt holds discharge'), findsOneWidget);
      expect(find.text('Post-operative record (Laparotomy)'), findsOneWidget);
      expect(find.text('Suggested'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('checkpoint-fill-due-post_op-op1')),
      );
      expect(opened, holding);
    });

    testWidgets('the discharge banner names what holds it, at 200%', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          const CheckpointFormsHoldBanner(
            due: [
              holding,
              suggested,
              CheckpointFormDue(
                formId: 'f3',
                formCode: 'leaving',
                formName: 'Discharge checklist',
                requiredForDischarge: true,
                responseId: 'r3',
                responseStatus: CheckpointResponseStatus.draft,
              ),
            ],
            disposition: EncounterDisposition.dischargeHome,
          ),
          scale: 2.0,
        ),
      );
      expect(
        find.text('Sign these care prompts before discharge'),
        findsOneWidget,
      );
      expect(find.text('Post-operative record (Laparotomy)'), findsOneWidget);
      expect(
        find.text('Discharge checklist - draft, not signed'),
        findsOneWidget,
      );
      expect(find.textContaining('Colostomy'), findsNothing);
    });

    testWidgets('no banner when nothing holds discharge', (tester) async {
      await tester.pumpWidget(
        app(
          const CheckpointFormsHoldBanner(
            due: [suggested],
            disposition: EncounterDisposition.dischargeHome,
          ),
        ),
      );
      expect(
        find.byKey(const Key('checkpoint-forms-hold-banner')),
        findsNothing,
      );
    });

    testWidgets('a board row says what is due, at 200%', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          Wrap(
            children: [
              CarePromptsDueChip(
                summary: CheckpointDueSummary(
                  encounterId: 'e1',
                  toFill: 2,
                  holding: 1,
                  dueSince: DateTime.utc(2026, 10, 1, 8),
                ),
                now: DateTime.utc(2026, 10, 1, 11),
              ),
              const CarePromptsDueChip(summary: null),
            ],
          ),
          scale: 2.0,
        ),
      );
      expect(find.text('2 care prompts due · 3 h'), findsOneWidget);
      expect(find.byKey(const Key('care-prompts-due-e1')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no banner for a death', (tester) async {
      await tester.pumpWidget(
        app(
          const CheckpointFormsHoldBanner(
            due: [holding],
            disposition: EncounterDisposition.deceased,
          ),
        ),
      );
      expect(
        find.byKey(const Key('checkpoint-forms-hold-banner')),
        findsNothing,
      );
    });
  });
}
