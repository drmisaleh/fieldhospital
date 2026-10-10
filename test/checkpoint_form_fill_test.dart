// A checkpoint form on the chart: which forms an encounter offers, a form
// filled in from its field types and checked before it is sent, a signed
// form amended, one marked not applicable or entered in error, and both at
// the largest text size on a phone.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/checkpoint_form.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/checkpoint_forms/checkpoint_form_fill_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/checkpoint_forms/encounter_checkpoint_forms_card.dart';

final _encounter = ClinicalService(
  id: 'e1',
  patientId: 'p1',
  type: ServiceType.admission,
  timestamp: DateTime.utc(2026, 10, 1),
  serviceLineId: 'sl-surgery',
);

const _stoma = CheckpointFormField(
  key: 'stoma_type',
  label: 'Stoma type',
  type: CheckpointFieldType.singleChoice,
  required: true,
  options: [
    CheckpointFormOption(code: 'loop', label: 'Loop'),
    CheckpointFormOption(code: 'end', label: 'End'),
    CheckpointFormOption(code: 'double_barrel', label: 'Double barrel'),
  ],
);

const _wounds = CheckpointFormField(
  key: 'wounds',
  label: 'Wound count',
  type: CheckpointFieldType.integer,
  min: 0,
  max: 50,
);

const _injured = CheckpointFormField(
  key: 'date_of_injury',
  label: 'Date of injury',
  type: CheckpointFieldType.datetime,
);

CheckpointForm _form({
  String id = '',
  String code = 'war_injury',
  String name = 'War injury details',
  List<CheckpointTrigger> triggers = const [],
  bool active = true,
  bool holds = false,
}) => CheckpointForm(
  id: id,
  code: code,
  name: name,
  fields: const [_injured, _stoma, _wounds],
  triggers: triggers,
  active: active,
  requiredForDischarge: holds,
);

/// The card as the chart shows it, with the encounter's responses from the
/// mock, the stream held for the life of the page as a chart holds it.
class _Harness extends StatefulWidget {
  final MockDatabaseService db;
  const _Harness(this.db);

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late final Stream<List<CheckpointFormResponse>> _responses = widget.db
      .getCheckpointFormResponsesStream('e1');
  List<CheckpointFormDue> _due = const [];
  StreamSubscription<List<CheckpointFormResponse>>? _dueSub;

  @override
  void initState() {
    super.initState();
    // What is owed, asked again whenever an answer changes.
    _dueSub = widget.db.getCheckpointFormResponsesStream('e1').listen((_) async {
      final due = await widget.db.getCheckpointFormsDue('e1');
      if (mounted) setState(() => _due = due);
    });
  }

  @override
  void dispose() {
    _dueSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<List<CheckpointFormResponse>>(
        stream: _responses,
        builder: (context, snap) => Obx(
          () => CheckpointFormsCard(
            encounter: _encounter,
            forms: Get.find<PatientController>().checkpointForms.toList(),
            responses: snap.data ?? const [],
            due: _due,
            canFill: Get.find<AuthController>().can(
              AppPermissions.editEncounter,
            ),
            showWhenEmpty: true,
            onOpen: (form, response, due) => CheckpointFormFillDialog.show(
              context,
              form: form,
              encounterId: 'e1',
              response: response,
              sourceType: due?.sourceType ?? CheckpointSourceType.encounter,
              sourceId: due?.sourceId,
            ),
            onWaive: (due, response) => CheckpointResponseActions.waive(
              context,
              encounterId: 'e1',
              due: due,
              response: response,
            ),
            onMarkInError: (response) =>
                CheckpointResponseActions.markInError(context, response),
          ),
        ),
      );
}

void main() {
  group('which forms an encounter offers', () {
    test('meant for this kind of encounter, by hand, not yet filled', () {
      final forms = [
        _form(id: 'any', code: 'any'),
        _form(
          id: 'er',
          code: 'er',
          triggers: const [
            CheckpointTrigger(
              event: CheckpointEvent.arrival,
              serviceTypes: [ServiceType.er],
            ),
          ],
        ),
        _form(
          id: 'surgery',
          code: 'surgery',
          triggers: const [
            CheckpointTrigger(
              event: CheckpointEvent.admission,
              serviceLineIds: ['sl-surgery'],
            ),
          ],
        ),
        _form(
          id: 'burns',
          code: 'burns',
          triggers: const [
            CheckpointTrigger(
              event: CheckpointEvent.admission,
              serviceLineIds: ['sl-burns'],
            ),
          ],
        ),
        _form(
          id: 'op',
          code: 'op',
          triggers: const [
            CheckpointTrigger(event: CheckpointEvent.operationSigned),
          ],
        ),
        _form(id: 'off', code: 'off', active: false),
        _form(id: 'done', code: 'done'),
      ];
      const done = CheckpointFormResponse(
        id: 'r1',
        formId: 'done',
        formVersion: 1,
        encounterId: 'e1',
        patientId: 'p1',
        snapshotName: 'Done',
      );
      final offered = CheckpointFormsCard.startable(forms, [done], _encounter);
      expect(offered.map((f) => f.id).toSet(), {'any', 'surgery'});
    });
  });

  group('on the chart', () {
    late MockDatabaseService db;

    Future<void> pump(
      WidgetTester tester, {
      String role = 'nurse',
      Size size = const Size(1200, 1000),
      double scale = 1.0,
      List<CheckpointForm> forms = const [],
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Nia Nurse',
        email: 'n@x.org',
        role: role,
      );
      Get.put(PatientController(PatientRepository(db)));
      await tester.runAsync(() async {
        await db.addEncounter(_encounter);
        for (final f in forms) {
          await db.addCheckpointForm(f);
        }
      });
      await tester.pump(const Duration(milliseconds: 500));

      await tester.pumpWidget(
        MaterialApp(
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
              child: _Harness(db),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pump();
      await tester.tap(finder);
      await settle(tester);
    }

    Future<CheckpointFormResponse> onlyResponse() async =>
        (await db.getCheckpointFormResponsesStream('e1').first).single;

    setUp(Get.reset);
    tearDown(() {
      AppToast.clearAll();
      Get.reset();
    });

    testWidgets('a form is checked as the server checks it, then signed', (
      tester,
    ) async {
      await pump(tester, forms: [_form(holds: true)]);
      expect(find.text('None filled in yet'), findsOneWidget);

      await tap(tester, find.byKey(const Key('checkpoint-start-war_injury')));
      expect(find.byKey(const Key('checkpoint-fill-dialog')), findsOneWidget);
      expect(find.text('Stoma type *'), findsOneWidget);

      // Out of range, and the required choice left empty.
      await tester.enterText(
        find.byKey(const Key('checkpoint-fill-wounds')),
        '99',
      );
      await tap(tester, find.byKey(const Key('checkpoint-fill-sign')));
      expect(find.text('Wound count cannot be above 50.'), findsOneWidget);
      expect(find.text('Stoma type is required.'), findsOneWidget);
      expect(find.text('2 answers need attention.'), findsOneWidget);

      // A draft may be incomplete, not wrong.
      await tester.enterText(
        find.byKey(const Key('checkpoint-fill-wounds')),
        '3',
      );
      await tap(tester, find.byKey(const Key('checkpoint-fill-draft')));
      expect(find.byKey(const Key('checkpoint-fill-dialog')), findsNothing);
      var saved = await onlyResponse();
      expect(saved.isSigned, isFalse);
      expect(saved.values, {'wounds': 3});
      expect(find.text('1 draft'), findsOneWidget);
      expect(
        find.byKey(const Key('checkpoint-start-war_injury')),
        findsNothing,
      );

      // Continued, the choice picked, and signed.
      await tap(tester, find.byKey(Key('checkpoint-open-${saved.id}')));
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('checkpoint-fill-wounds')))
            .controller!
            .text,
        '3',
      );
      await tap(
        tester,
        find.byKey(const Key('checkpoint-fill-stoma_type-double_barrel')),
      );
      await tap(tester, find.byKey(const Key('checkpoint-fill-sign')));
      saved = await onlyResponse();
      expect(saved.isSigned, isTrue);
      expect(saved.values, {'stoma_type': 'double_barrel', 'wounds': 3});
      expect(find.text('1 signed'), findsOneWidget);
      // The answer reads as its label, not its code.
      expect(find.text('Double barrel'), findsOneWidget);
      expect(find.text('Amend'), findsOneWidget);
    });

    testWidgets('a signed form opens for amendment only', (tester) async {
      await pump(tester, forms: [_form()]);
      await tester.runAsync(() async {
        final formId = (await db.getCheckpointFormsStream().first).single.id;
        await db.saveCheckpointFormResponse(
          formId: formId,
          encounterId: 'e1',
          values: {
            'stoma_type': 'loop',
            'date_of_injury': '2026-09-30T08:15:00.000Z',
          },
          sign: true,
        );
      });
      await settle(tester);
      final r = await onlyResponse();
      expect(find.text('Loop'), findsOneWidget);

      await tap(tester, find.byKey(Key('checkpoint-open-${r.id}')));
      expect(find.byKey(const Key('checkpoint-fill-draft')), findsNothing);
      expect(find.text('Sign amendment'), findsOneWidget);
      expect(
        find.textContaining('Signing again records an amendment'),
        findsOneWidget,
      );
      await tap(
        tester,
        find.byKey(const Key('checkpoint-fill-stoma_type-end')),
      );
      // An amendment says why.
      await tap(tester, find.byKey(const Key('checkpoint-fill-sign')));
      expect(find.text('Say why the care prompt is amended.'), findsWidgets);
      expect((await onlyResponse()).values['stoma_type'], 'loop');
      await tester.enterText(
        find.byKey(const Key('checkpoint-fill-reason')),
        'Stoma was an end colostomy',
      );
      await tap(tester, find.byKey(const Key('checkpoint-fill-sign')));
      final amended = await onlyResponse();
      expect(amended.values['stoma_type'], 'end');
      expect(amended.values['date_of_injury'], '2026-09-30T08:15:00.000Z');
      expect(amended.history.single.values['stoma_type'], 'loop');
      expect(amended.reason, 'Stoma was an end colostomy');
      expect(find.text('Amended'), findsWidgets);

      // The earlier version reads as it was signed.
      await tap(tester, find.byKey(Key('checkpoint-history-${r.id}')));
      expect(find.text('Loop'), findsOneWidget);
      expect(find.text('Why: Stoma was an end colostomy'), findsOneWidget);
    });

    testWidgets('a due prompt is marked not applicable with a reason', (
      tester,
    ) async {
      await pump(
        tester,
        forms: [
          _form(
            holds: true,
            triggers: const [
              CheckpointTrigger(event: CheckpointEvent.arrival),
            ],
          ),
        ],
      );
      await tap(
        tester,
        find.byKey(const Key('checkpoint-waive-due-war_injury-')),
      );
      await tester.enterText(
        find.byKey(const Key('checkpoint-waive-reason')),
        'Transferred straight to theatre',
      );
      await tap(tester, find.byKey(const Key('checkpoint-waive-confirm')));
      final r = await onlyResponse();
      expect(r.isWaived, isTrue);
      expect(r.reason, 'Transferred straight to theatre');
      expect(find.text('Not applicable'), findsWidgets);
      expect(
        find.byKey(const Key('checkpoint-holds-discharge')),
        findsNothing,
      );

      // Entered in error: owed again.
      await tap(tester, find.byKey(Key('checkpoint-in-error-${r.id}')));
      await tester.enterText(
        find.byKey(const Key('checkpoint-in-error-reason')),
        'Wrong patient',
      );
      await tap(tester, find.byKey(const Key('checkpoint-in-error-confirm')));
      expect((await onlyResponse()).isEnteredInError, isTrue);
      expect(
        find.byKey(const Key('checkpoint-fill-due-war_injury-')),
        findsOneWidget,
      );
    });

    testWidgets('Cancel asks before throwing typed answers away', (
      tester,
    ) async {
      await pump(tester, forms: [_form()]);
      await tap(tester, find.byKey(const Key('checkpoint-start-war_injury')));
      await tap(
        tester,
        find.byKey(const Key('checkpoint-fill-stoma_type-loop')),
      );
      await tap(tester, find.byKey(const Key('checkpoint-fill-cancel')));
      expect(find.text('Discard your answers?'), findsOneWidget);
      await tap(tester, find.byKey(const Key('checkpoint-fill-keep')));
      expect(find.byKey(const Key('checkpoint-fill-dialog')), findsOneWidget);
      await tap(tester, find.byKey(const Key('checkpoint-fill-cancel')));
      await tap(tester, find.byKey(const Key('checkpoint-fill-discard')));
      expect(find.byKey(const Key('checkpoint-fill-dialog')), findsNothing);
    });

    testWidgets('without edit_encounter nothing opens', (tester) async {
      await pump(tester, role: 'labTech', forms: [_form()]);
      expect(
        find.byKey(const Key('checkpoint-start-war_injury')),
        findsNothing,
      );
      expect(
        find.text('No care prompts for this encounter.'),
        findsOneWidget,
      );
    });

    testWidgets('card and form at 200% text on a phone', (tester) async {
      await pump(
        tester,
        size: const Size(360, 800),
        scale: 2.0,
        forms: [
          _form(
            name: 'Post-operative stoma record with a name long enough to wrap',
            holds: true,
          ),
        ],
      );
      await tap(tester, find.byKey(const Key('checkpoint-start-war_injury')));
      await tap(
        tester,
        find.byKey(const Key('checkpoint-fill-stoma_type-double_barrel')),
      );
      await tester.enterText(
        find.byKey(const Key('checkpoint-fill-wounds')),
        '2',
      );
      await tap(tester, find.byKey(const Key('checkpoint-fill-sign')));
      expect(find.text('1 signed'), findsOneWidget);
    });
  });
}
