// The page of a module an administrator added has no code of its own: it is
// assembled from the checkpoint forms, note types and order sets tagged with
// the module. These tests defend that each of the three shows up, that a
// module with nothing tagged says where to tag things rather than showing a
// blank page, and that the page fits a phone at the largest text size.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/checkpoint_form.dart';
import 'package:icrc_fieldhospital/data/models/clinical_authorship.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module_record.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_type.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_template.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/composed_module_page.dart';

final _t0 = DateTime(2026, 10, 6, 9);
const _doctorId = '11111111-1111-4111-8111-111111111111';

final _patient = Patient(
  id: 'p1',
  name: 'Test Patient',
  dateOfBirth: DateTime(1990, 1, 1),
  nationalId: 'N-p1',
  gender: Gender.male,
  phoneNumbers: const [],
  createdAt: _t0,
  updatedAt: _t0,
);

final _encounter = ClinicalService(
  id: 'e1',
  patientId: 'p1',
  type: ServiceType.admission,
  timestamp: _t0,
);

const _woundCare = ClinicalModuleRecord(
  key: 'wound_care',
  name: 'Wound care',
  description: 'Dressings, drains and debridement',
  icon: 'bandage',
);

final _woundModule = ClinicalModule.fromWire('wound_care')!;

void main() {
  late MockDatabaseService db;
  late PatientSessionRegistry registry;

  Future<void> pump(
    WidgetTester tester, {
    Future<void> Function()? seed,
    Size size = const Size(1200, 1400),
    double scale = 1.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put<PatientRepository>(PatientRepository(db));
    registry = Get.put(PatientSessionRegistry());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(
      uid: _doctorId,
      name: 'Dr. Haddad',
      email: 'd@x.org',
      role: 'doctor',
    );
    await tester.runAsync(() async {
      await db.addClinicalModule(_woundCare);
      await seed?.call();
    });
    Get.put(PatientController(PatientRepository(db)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, routes) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: routes!,
        ),
        home: Scaffold(
          body: ComposedModulePage(
            module: _woundModule,
            patient: _patient,
            encounter: _encounter,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  setUp(Get.reset);
  tearDown(() {
    AppToast.clearAll();
    ClinicalModuleCatalog.reset();
    Get.reset();
  });

  testWidgets('a module with nothing tagged says where to tag things',
      (tester) async {
    await pump(tester);
    expect(find.text('Wound care'), findsOneWidget);
    expect(find.byKey(const Key('composed-module-empty')), findsOneWidget);
    expect(find.textContaining('Settings'), findsOneWidget);
  });

  testWidgets('a form tagged with the module is filled in on its page',
      (tester) async {
    await pump(tester, seed: () async {
      await db.addCheckpointForm(CheckpointForm(
        id: '',
        code: 'wound_check',
        name: 'Wound check',
        fields: const [
          CheckpointFormField(
            key: 'dressing',
            label: 'Dressing',
            type: CheckpointFieldType.text,
          ),
        ],
        clinicalModule: _woundModule,
      ));
      await db.addCheckpointForm(const CheckpointForm(
        id: '',
        code: 'arrival',
        name: 'Arrival questions',
        fields: [
          CheckpointFormField(
            key: 'when',
            label: 'When',
            type: CheckpointFieldType.text,
          ),
        ],
      ));
    });
    expect(find.byKey(const Key('checkpoint-forms-card')), findsOneWidget);
    expect(find.textContaining('Wound check'), findsWidgets);
    expect(find.textContaining('Arrival questions'), findsNothing,
        reason: 'a form not tagged with the module is not on its page');
    expect(find.byKey(const Key('composed-module-empty')), findsNothing);
  });

  testWidgets("a tagged note type lists this visit's notes and offers one",
      (tester) async {
    await pump(tester, seed: () async {
      await db.addClinicalNoteType(ClinicalNoteTypeDefinition(
        code: 'woundReview',
        name: 'Wound review',
        category: 'progress',
        clinicalModule: _woundModule,
      ));
    });
    final author = ClinicalAuthor.of(UserProfile(
      uid: _doctorId,
      name: 'Dr. Haddad',
      email: 'd@x.org',
      role: 'doctor',
    ))!;
    registry.current.selectedEncounterClinicalEntries.add(
      blankNoteDraft(
        type: ClinicalEntryType.fromString('woundReview'),
        typeCode: 'woundReview',
        encounterId: 'e1',
        patientId: 'p1',
        author: author,
      )!.copyWith(id: 'n1'),
    );
    await tester.pump();

    expect(find.byKey(const Key('composed-module-notes')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('composed-module-note-n1')), findsOneWidget);
    expect(find.text('Draft'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('composed-module-write-woundReview')),
      findsOneWidget,
    );
  });

  testWidgets('a tagged order set is listed, and ordered from a plan',
      (tester) async {
    await pump(tester, seed: () async {
      await db.addClinicalPlanTemplate(ClinicalPlanTemplate(
        id: '',
        title: 'Daily dressing change',
        description: 'Clean, dress and chart the wound',
        clinicalModule: _woundModule,
        createdAt: _t0,
        updatedAt: _t0,
      ));
      await db.addClinicalPlanTemplate(ClinicalPlanTemplate(
        id: '',
        title: 'Sepsis bundle',
        createdAt: _t0,
        updatedAt: _t0,
      ));
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(
        find.byKey(const Key('composed-module-order-sets')), findsOneWidget);
    expect(find.text('Daily dressing change'), findsOneWidget);
    expect(find.text('Sepsis bundle'), findsNothing);
    expect(find.byKey(const Key('composed-module-plan')), findsOneWidget);
  });

  testWidgets('the page fits a phone at 200% text', (tester) async {
    await pump(
      tester,
      size: const Size(360, 800),
      scale: 2.0,
      seed: () async {
        await db.addClinicalNoteType(ClinicalNoteTypeDefinition(
          code: 'woundReview',
          name: 'Wound review with a long name that has to wrap',
          clinicalModule: _woundModule,
        ));
      },
    );
    expect(tester.takeException(), isNull);
  });
}
