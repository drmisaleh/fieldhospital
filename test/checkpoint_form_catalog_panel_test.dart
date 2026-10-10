// The checkpoint-form catalogue in Settings: offered to edit exactly when
// the server would accept the write (manage_checkpoint_forms), a form built
// field by field through the editor, and the editor at the largest text
// size on a phone.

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
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/checkpoint_form_catalog_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

const _stoma = CheckpointFormField(
  key: 'stoma_type',
  label: 'Stoma type',
  type: CheckpointFieldType.singleChoice,
  options: [
    CheckpointFormOption(code: 'loop', label: 'Loop'),
    CheckpointFormOption(code: 'end', label: 'End'),
    CheckpointFormOption(code: 'double_barrel', label: 'Double barrel'),
  ],
);

const _answeredForm = CheckpointForm(
  id: '',
  code: 'post_op_stoma',
  name: 'Post-operative stoma record with a long name that has to wrap',
  description: 'Filled in after any operation that forms a stoma.',
  fields: [
    CheckpointFormField(
      key: 'date_of_injury',
      label: 'Date of injury',
      type: CheckpointFieldType.datetime,
      required: true,
    ),
    _stoma,
    CheckpointFormField(
      key: 'output',
      label: 'First 24 hour output',
      type: CheckpointFieldType.number,
      unit: 'mL',
      min: 0,
    ),
  ],
  triggers: [
    CheckpointTrigger(
      event: CheckpointEvent.operationSigned,
      keywords: ['colostomy'],
    ),
  ],
  requiredForDischarge: true,
);

void main() {
  late MockDatabaseService db;

  Future<void> pump(
    WidgetTester tester,
    String role, {
    Size size = const Size(1600, 1200),
    double scale = 1.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'Someone',
      email: 's@x.org',
      role: role,
    );
    Get.put(PatientController(PatientRepository(db)));
    await tester.pump();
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
        home: const Scaffold(
          body: SingleChildScrollView(child: CheckpointFormCatalogPanel()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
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

  Future<void> type(WidgetTester tester, Finder finder, String text) async {
    await tester.ensureVisible(finder);
    await tester.enterText(finder, text);
    await tester.pump();
  }

  Future<void> pick(WidgetTester tester, Key dropdown, String item) async {
    await tap(tester, find.byKey(dropdown));
    await tester.tap(find.text(item).last);
    await settle(tester);
  }

  setUp(Get.reset);
  tearDown(() {
    AppToast.clearAll();
    Get.reset();
  });

  testWidgets('an administrator may add a form', (tester) async {
    await pump(tester, AppRoles.admin);
    expect(
      Get.find<AuthController>().can(AppPermissions.manageCheckpointForms),
      isTrue,
    );
    expect(find.byKey(const Key('checkpoint-form-add')), findsOneWidget);
    expect(find.text('No care prompts yet'), findsOneWidget);
  });

  testWidgets('a nurse sees the catalogue but cannot change it', (
    tester,
  ) async {
    await pump(tester, 'nurse');
    await tester.runAsync(() => db.addCheckpointForm(_answeredForm));
    await settle(tester);
    expect(
      Get.find<AuthController>().can(AppPermissions.manageCheckpointForms),
      isFalse,
    );
    expect(find.text('Care Prompts'), findsOneWidget);
    expect(find.textContaining('Post-operative stoma record'), findsOneWidget);
    expect(find.text('Holds discharge'), findsOneWidget);
    expect(find.byKey(const Key('checkpoint-form-add')), findsNothing);
    expect(
      find.byKey(const Key('checkpoint-form-edit-post_op_stoma')),
      findsNothing,
    );
  });

  testWidgets('a form is built field by field and saved with stable keys', (
    tester,
  ) async {
    await pump(tester, AppRoles.admin);
    await tap(tester, find.byKey(const Key('checkpoint-form-add')));
    expect(find.text('New Care Prompt'), findsOneWidget);

    await type(
      tester,
      find.byKey(const Key('checkpoint-form-name')),
      'War injury',
    );

    await type(
      tester,
      find.byKey(const Key('checkpoint-field-label-0')),
      'Date of injury',
    );
    expect(find.text('Stored as date_of_injury'), findsOneWidget);
    await pick(tester, const Key('checkpoint-field-type-0'), 'Date & time');
    await tap(tester, find.byKey(const Key('checkpoint-field-required-0')));

    await tap(tester, find.byKey(const Key('checkpoint-form-add-field')));
    await type(
      tester,
      find.byKey(const Key('checkpoint-field-label-1')),
      'Stoma type',
    );
    await pick(tester, const Key('checkpoint-field-type-1'), 'Single choice');
    await type(tester, find.byKey(const Key('checkpoint-option-1-0')), 'Loop');
    await tap(tester, find.byKey(const Key('checkpoint-field-add-option-1')));
    await type(tester, find.byKey(const Key('checkpoint-option-1-1')), 'End');
    await tap(tester, find.byKey(const Key('checkpoint-field-add-option-1')));
    await type(
      tester,
      find.byKey(const Key('checkpoint-option-1-2')),
      'Double barrel',
    );
    // An empty row left at the end is not an option.
    await tap(tester, find.byKey(const Key('checkpoint-field-add-option-1')));

    await tap(tester, find.byKey(const Key('checkpoint-form-holds-discharge')));
    // Home, OPD follow-up and referral by default; admission added here.
    await tap(
      tester,
      find.byKey(const Key('checkpoint-form-holds-inpatientAdmission')),
    );
    await tap(
      tester,
      find.byKey(const Key('checkpoint-form-holds-referToHospital')),
    );
    expect(
      find.byKey(const Key('checkpoint-form-holds-deceased')),
      findsNothing,
    );
    await tap(tester, find.byKey(const Key('checkpoint-form-add-rule')));
    await tap(tester, find.text('Hospital Admission').last);

    await tap(tester, find.byKey(const Key('checkpoint-form-save')));

    expect(find.byKey(const Key('checkpoint-form-error')), findsNothing);
    final saved = (await db.getCheckpointFormsStream().first).single;
    expect(saved.code, 'war_injury');
    expect(saved.requiredForDischarge, isTrue);
    expect(saved.holdsDispositions, {
      EncounterDisposition.dischargeHome,
      EncounterDisposition.scheduleOpd,
      EncounterDisposition.inpatientAdmission,
    });
    expect(saved.fields.map((f) => f.key), ['date_of_injury', 'stoma_type']);
    expect(saved.fields.first.type, CheckpointFieldType.datetime);
    expect(saved.fields.first.required, isTrue);
    expect(saved.fields.last.options.map((o) => o.code), [
      'loop',
      'end',
      'double_barrel',
    ]);
    expect(saved.fields.last.options.last.label, 'Double barrel');
    expect(saved.triggers.single.event, CheckpointEvent.admission);
    expect(saved.triggers.single.serviceTypes, [ServiceType.admission]);
    expect(find.text('New Care Prompt'), findsNothing);
    expect(find.text('War injury'), findsOneWidget);
  });

  testWidgets('the editor refuses a form with no name, in words', (
    tester,
  ) async {
    await pump(tester, AppRoles.admin);
    await tap(tester, find.byKey(const Key('checkpoint-form-add')));
    await type(
      tester,
      find.byKey(const Key('checkpoint-field-label-0')),
      'Mechanism',
    );
    await tap(tester, find.byKey(const Key('checkpoint-form-save')));
    expect(find.text('Give the form a name.'), findsOneWidget);
    expect(await db.getCheckpointFormsStream().first, isEmpty);
  });

  testWidgets('an answered form offers Retire, at 200% text on a phone', (
    tester,
  ) async {
    await pump(tester, AppRoles.admin, size: const Size(360, 800), scale: 2.0);
    await tester.runAsync(() async {
      final id = await db.addCheckpointForm(_answeredForm);
      await db.addEncounter(
        ClinicalService(
          id: 'e1',
          patientId: 'p1',
          type: ServiceType.admission,
          timestamp: DateTime.now(),
        ),
      );
      await db.saveCheckpointFormResponse(
        formId: id,
        encounterId: 'e1',
        values: {'stoma_type': 'loop'},
      );
    });
    await settle(tester);

    await tap(
      tester,
      find.byKey(const Key('checkpoint-form-edit-post_op_stoma')),
    );
    expect(find.text('Edit Care Prompt'), findsOneWidget);
    expect(find.textContaining('This form has answers'), findsOneWidget);
    expect(find.byKey(const Key('checkpoint-field-retire-1')), findsOneWidget);
    expect(find.byKey(const Key('checkpoint-field-remove-1')), findsNothing);

    await tap(tester, find.byKey(const Key('checkpoint-field-retire-1')));
    await tap(tester, find.byKey(const Key('checkpoint-form-save')));
    final saved = (await db.getCheckpointFormsStream().first).single;
    expect(saved.fieldFor('stoma_type')!.retired, isTrue);
    expect(saved.version, 2);
  });
}
