import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_disposition_scheduling_bar.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_prescriptions_orders_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_soap_note_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_specialty_lens_card.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_vitals_intake_bar.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/embedded_clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/models/opd_quick_order.dart';
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/order_row.dart';
import 'package:icrc_fieldhospital/ui/features/patient/views/opd_encounter_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_hero_header.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_visit_actions.dart';

class _FakeAuthController extends GetxController implements AuthController {
  @override
  final Rxn<UserProfile> user = Rxn<UserProfile>(
    UserProfile(
      uid: 'u-clinician-1',
      name: 'Dr. OPD Clinician',
      email: 'clinician@fieldhospital.org',
      role: 'physician',
      roleDisplayName: 'Attending Physician',
    ),
  );

  @override
  final RxBool rolesLoaded = true.obs;

  @override
  bool get permissionsReady => true;

  @override
  bool can(dynamic permission) => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Patient _patient({int ageYears = 28, Gender gender = Gender.female}) {
  return Patient(
    id: 'p-opd-1',
    name: 'Outpatient Clinic Test Patient',
    dateOfBirth: DateTime.now().subtract(Duration(days: 365 * ageYears)),
    nationalId: 'N-OPD-1',
    gender: gender,
    phoneNumbers: const [],
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );
}

ClinicalService _encounter({List<ClinicalModule>? modules}) {
  return ClinicalService(
    id: 'enc-opd-1',
    patientId: 'p-opd-1',
    type: ServiceType.opd,
    timestamp: DateTime.now().subtract(const Duration(minutes: 25)),
    clinicName: 'General Surgery & Antenatal OPD',
    modules: modules,
  );
}

void main() {
  setUp(() {
    Get.reset();
    Get.put<AuthController>(_FakeAuthController());
  });

  tearDown(() {
    Get.reset();
  });

  group("the clinic visit's header is the admission chart's", () {
    // EncounterAppBarTitle, with the clinic, where the visit stands and when
    // it was beside the patient's status.
    Future<void> pumpHeader(WidgetTester tester, {Size size = const Size(1200, 800), double scale = 1}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      Get.put(PatientController(PatientRepository(db)));
      final encounter = _encounter();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(
                toolbarHeight: AppDimensions.forText(
                  context,
                  62,
                  fontSize: AppTypography.caption.fontSize!,
                  lines: 3,
                ),
                titleSpacing: 0,
                title: EncounterAppBarTitle(
                  patient: _patient(),
                  encounter: encounter,
                  accentColor: Colors.teal,
                  canEdit: true,
                  onOpenPatientProfile: () {},
                  statusBadges: opdVisitBadges(context, encounter),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('says the clinic, where the visit stands and when', (tester) async {
      await pumpHeader(tester);
      expect(find.text('Outpatient Clinic Test Patient'), findsOneWidget);
      expect(find.text('General Surgery & Antenatal OPD'), findsOneWidget);
      expect(find.byType(OpdVisitStateBadge), findsOneWidget);
      expect(find.byKey(const Key('opd-visit-time')), findsOneWidget);
    });

    testWidgets('fits a phone at 200% text', (tester) async {
      await pumpHeader(tester, size: const Size(360, 800), scale: 2);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('opd-clinic-badge')), findsOneWidget);
    });
  });

  group('OPD Vitals Intake Bar', () {
    testWidgets('calculates BMI correctly and displays vitals metrics', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final patient = _patient();
      final encounter = _encounter();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OpdVitalsIntakeBar(
              encounter: encounter,
              patient: patient,
              canEdit: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Check vitals intake header
      expect(find.text('OPD Triage & Anthropometrics'), findsOneWidget);
      expect(find.text('Update Vitals'), findsOneWidget);
      // No dipstick on record, so none is shown: it used to read "Protein:
      // Nil | Glu: Nil" for every patient.
      expect(find.byKey(const Key('opd-urinalysis-pill')), findsNothing);
      expect(find.textContaining('Nil'), findsNothing);

      // Check vitals tiles
      expect(find.text('Blood Pressure'), findsOneWidget);
      expect(find.text('Pulse'), findsOneWidget);
      expect(find.text('Temp'), findsOneWidget);
      expect(find.text('Resp Rate'), findsOneWidget);
      expect(find.text('SpO2'), findsOneWidget);
      expect(find.text('Weight'), findsOneWidget);
    });
  });

  group('OPD Vitals Intake Bar, with what was measured', () {
    testWidgets('shows the visit vitals, the BMI from the recorded height, and a real dipstick', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final at = DateTime(2026, 10, 1, 9);
      LabResult r(String code, String name, String value, LabResultFlag flag) => LabResult(
            id: 'r-$code',
            actionId: 'ua-1',
            patientId: 'p-opd-1',
            encounterId: 'enc-old',
            componentCode: code,
            componentName: name,
            textValue: value,
            flag: flag,
            reportedAt: at,
            createdAt: at,
          );
      final ua = OpdUrinalysis.latestFrom(
        [
          LabActionOrder(
            id: 'ua-1',
            patientId: 'p-opd-1',
            encounterId: 'enc-old',
            planId: '',
            requestedBy: 'Dr',
            requestedById: 'u',
            createdAt: at,
            updatedAt: at,
            tests: const ['Urinalysis (Dipstick)'],
          ),
        ],
        [
          r('protein', 'Protein', '2+', LabResultFlag.high),
          r('glucose', 'Glucose', 'Negative', LabResultFlag.normal),
          r('ph', 'pH', '6', LabResultFlag.normal),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: OpdVitalsIntakeBar(
              encounter: _encounter(),
              patient: _patient(),
              latestVitals: VitalEntry(
                id: 'v1',
                patientId: 'p-opd-1',
                encounterId: 'enc-opd-1',
                timestamp: DateTime.now(),
                bloodPressure: '128/84',
                weight: 80,
              ),
              heightCm: 200,
              urinalysis: ua,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('128/84 mmHg'), findsOneWidget);
      expect(find.text('80.0 kg'), findsOneWidget);
      expect(find.text('200 cm'), findsOneWidget);
      expect(find.text('20.0 kg/m²'), findsOneWidget);
      expect(find.byKey(const Key('opd-urinalysis-pill')), findsOneWidget);
      expect(find.text('Glucose: Negative · Protein: 2+'), findsOneWidget);
    });

    test('a patient never tested has no dipstick', () {
      expect(OpdUrinalysis.latestFrom(const [], const []), isNull);
    });
  });

  group('OPD SOAP Note Section', () {
    testWidgets('hosts the composer beside the encounter diagnoses', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final patient = _patient();
      final encounter = _encounter();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OpdSoapNoteSection(
                encounter: encounter,
                patient: patient,
                canEdit: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The note itself is the composer, embedded: Subjective, Objective,
      // Assessment and Plan are its sections, not this widget's fields.
      // Without a database registered it says so rather than opening.
      expect(find.text('SOAP Consultation Note'), findsOneWidget);
      expect(find.text('Diagnoses: '), findsOneWidget);
      expect(find.text('Add ICD Diagnosis'), findsOneWidget);
      expect(find.byType(EmbeddedClinicalNoteComposer), findsOneWidget);
      expect(
        find.text('No database is available on this device.'),
        findsOneWidget,
      );
      expect(
        find.text('Save Note'),
        findsNothing,
        reason: 'the composer checkpoints; there is no save button',
      );
    });
  });

  group('OPD Dynamic Specialty Lens Card', () {
    const modules = [
      ClinicalModule.maternity,
      ClinicalModule.stomaClosure,
      ClinicalModule.stumpRevision,
    ];

    Widget host(
      List<ClinicalModule> active, {
      double textScale = 1.0,
    }) {
      return MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, routes) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: routes!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: OpdSpecialtyLensCard(
              encounter: _encounter(modules: active),
              patient: _patient(),
              activeModules: active,
              canEdit: true,
            ),
          ),
        ),
      );
    }

    testWidgets(
      'names each active module and links to its record, with no findings',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(host(modules));
        await tester.pumpAndSettle();

        for (final m in modules) {
          final name = m.definition.displayName;
          expect(find.text(name), findsOneWidget);
          expect(find.text(m.definition.description), findsOneWidget);
          expect(find.text('Open $name record'), findsOneWidget);
        }
        expect(find.text('Open chart tab'), findsNWidgets(modules.length));

        // The card used to carry its own forms, prefilled with normal
        // findings and saved nowhere. None of that may come back.
        for (final finding in const [
          'Clear breath sounds',
          'S1 S2 normal',
          'non-icteric',
          'Cephalic',
          'Semi-formed',
          'Conical',
          'Loopogram',
          'Fetal Heart Rate',
          'Fundal Height',
          'Specialty Lens',
        ]) {
          expect(
            find.textContaining(finding, findRichText: true),
            findsNothing,
            reason: '"$finding" is a finding the card must not show',
          );
        }
        expect(find.text('140'), findsNothing);
        expect(find.text('32'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        expect(find.byType(Switch), findsNothing);
        expect(find.byType(Slider), findsNothing);
        expect(find.byType(DropdownButton<String>), findsNothing);
      },
    );

    testWidgets('renders nothing when no module is attached', (tester) async {
      await tester.pumpWidget(host(const []));
      await tester.pumpAndSettle();

      expect(find.byType(AppCard), findsNothing);
      expect(find.textContaining('record'), findsNothing);
    });

    testWidgets('lays out at 200% text on a 360px phone', (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        host(ClinicalModule.values, textScale: 2.0),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Open Maternity record'), findsOneWidget);
    });
  });

  group('OPD Prescriptions & Orders Panel', () {
    // A doctor, signed in for real: the order rows name who ordered, and
    // offer only the steps the viewer's permissions allow.
    late _PanelDb db;

    setUp(() {
      Get.delete<AuthController>(force: true);
      db = _PanelDb();
      Get.put<DatabaseService>(db);
    });

    /// Signs in a doctor and opens the clinic's settings with [quickOrders]
    /// against a formulary that stocks amoxicillin.
    Future<void> signIn(
      WidgetTester tester, {
      List<OpdQuickOrder> quickOrders = const [],
    }) async {
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u-clinician-1',
        name: 'Dr. OPD Clinician',
        email: 'clinician@fieldhospital.org',
        role: 'doctor',
      );
      await tester.pump(const Duration(milliseconds: 500));
      db.clinics = [
        OutpatientClinic(
          id: 'clinic-opd',
          name: 'General Surgery & Antenatal OPD',
          code: 'OPD-GS',
          availableDays: const [1, 2, 3, 4, 5],
          startTime: '08:00',
          endTime: '14:00',
          createdAt: DateTime(2026, 1, 1),
          quickOrders: quickOrders,
        ),
      ];
      Get.put(PatientController(PatientRepository(db)));
    }

    Future<void> pumpPanel(
      WidgetTester tester, {
      List<ClinicalAction> actions = const [],
      String? clinicId = 'clinic-opd',
      double textScale = 1.0,
      Size size = const Size(1200, 1400),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: OpdPrescriptionsOrdersPanel(
                encounter: _encounter().copyWith(clinicId: clinicId),
                patient: _patient(),
                actions: actions,
                canEdit: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    const quickOrders = [
      OpdQuickOrder(
        id: 'amoxicillin-500',
        kind: OpdQuickOrderKind.medication,
        group: 'Antibiotics',
        label: 'Amoxicillin 500 mg',
        detail: 'PO TDS × 5 days (15 caps)',
        drug: 'Amoxicillin',
        dose: '500 mg',
        route: 'PO',
        frequency: 'TID',
        duration: '5 days',
      ),
      OpdQuickOrder(
        id: 'ciprofloxacin-500',
        kind: OpdQuickOrderKind.medication,
        group: 'Antibiotics',
        label: 'Ciprofloxacin 500 mg',
        drug: 'Ciprofloxacin',
        dose: '500 mg',
      ),
      OpdQuickOrder(
        id: 'cbc',
        kind: OpdQuickOrderKind.laboratory,
        group: 'Labs',
        label: 'Full Blood Count (CBC)',
        detail: 'Hematology routine workup',
        tests: ['Complete Blood Count (CBC)'],
      ),
    ];

    testWidgets('quick orders come from the visit\'s clinic, by group', (tester) async {
      await signIn(tester, quickOrders: quickOrders);
      await pumpPanel(tester);

      expect(find.text('Outpatient Prescriptions & Orders'), findsOneWidget);
      expect(find.text('Full order form'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Antibiotics'), findsOneWidget);
      expect(find.text('Labs'), findsOneWidget);
      expect(find.text('Amoxicillin 500 mg'), findsOneWidget);
      expect(find.text('Full Blood Count (CBC)'), findsOneWidget);
      // The old fixed list is gone.
      expect(find.text('Analgesics'), findsNothing);
      expect(find.text('Paracetamol 1000mg'), findsNothing);
      // Ciprofloxacin is not stocked: shown, and not orderable.
      expect(
        find.byKey(const Key('opd-quick-order-unlisted-ciprofloxacin-500')),
        findsOneWidget,
      );

      await tester.tap(find.text('Labs'));
      await tester.pumpAndSettle();
      expect(find.text('Amoxicillin 500 mg'), findsNothing);
      expect(find.text('Full Blood Count (CBC)'), findsOneWidget);
    });

    testWidgets('a clinic without quick orders says who sets them up', (tester) async {
      await signIn(tester);
      await pumpPanel(tester);

      expect(find.text('No quick orders set up for this clinic'), findsOneWidget);
      expect(find.textContaining('Settings › Outpatient clinics'), findsOneWidget);
      expect(find.text('Full order form'), findsOneWidget);
    });

    testWidgets('a visit with no clinic has no quick orders', (tester) async {
      await signIn(tester, quickOrders: quickOrders);
      await pumpPanel(tester, clinicId: null);

      expect(find.text('No quick orders for this visit'), findsOneWidget);
      expect(find.text('Amoxicillin 500 mg'), findsNothing);
    });

    testWidgets('orders are the Orders tab\'s rows, with no tick to mark them done', (
      tester,
    ) async {
      await signIn(tester);
      final now = DateTime.now();
      final encounter = _encounter();
      await pumpPanel(
        tester,
        actions: [
          BedsideActionOrder(
            id: 'rx-1',
            encounterId: encounter.id,
            patientId: 'p-opd-1',
            planId: 'plan-rx-1',
            interventionName: 'Amoxicillin/Clavulanate 1g PO BID x 7d',
            priority: ActionPriority.routine,
            status: 'ordered',
            createdAt: now,
            updatedAt: now,
          ),
          LabActionOrder(
            id: 'lab-1',
            encounterId: encounter.id,
            patientId: 'p-opd-1',
            planId: '',
            tests: const ['Malaria RDT'],
            createdAt: now,
            updatedAt: now,
          ),
          DispositionActionOrder(
            id: 'dispo-1',
            encounterId: encounter.id,
            patientId: 'p-opd-1',
            planId: '',
            disposition: EncounterDisposition.referToHospital,
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );

      expect(
        find.textContaining('Amoxicillin/Clavulanate 1g PO BID x 7d', findRichText: true),
        findsOneWidget,
      );
      expect(find.byType(OrderRow), findsNWidgets(3));
      // Nothing marks a lab done without its result, or a disposition done
      // without carrying it out.
      expect(find.byTooltip('Mark Dispensed / Done'), findsNothing);
      for (final id in ['lab-1', 'dispo-1']) {
        expect(
          find.descendant(
            of: find.byKey(Key('opd-order-$id')),
            matching: find.textContaining(
              RegExp('Complete|Mark completed|Dispensed'),
              findRichText: true,
            ),
          ),
          findsNothing,
          reason: id,
        );
      }
    });

    testWidgets('fits a phone at 200% text', (tester) async {
      await signIn(tester, quickOrders: quickOrders);
      await pumpPanel(tester, textScale: 2.0, size: const Size(360, 2400));
      expect(tester.takeException(), isNull);
      expect(find.text('PO TDS × 5 days (15 caps)'), findsOneWidget);
    });
  });

  group('OPD Disposition & Scheduling Bar', () {
    testWidgets(
      'renders follow-up interval chips and sign-off action buttons',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final patient = _patient();
        final encounter = _encounter();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              bottomNavigationBar: OpdDispositionSchedulingBar(
                encounter: encounter,
                patient: patient,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Check follow-up chips
        expect(find.text('Follow-up:'), findsOneWidget);
        expect(find.text('1 Week'), findsOneWidget);
        expect(find.text('2 Weeks'), findsOneWidget);
        expect(find.text('4 Weeks'), findsOneWidget);
        expect(find.text('6 Weeks'), findsOneWidget);
        expect(find.text('3 Months'), findsOneWidget);
        expect(find.text('PRN (As Needed)'), findsOneWidget);
        expect(find.text('Discharge / Finished'), findsOneWidget);

        // Check action buttons
        expect(find.text('Escalate'), findsOneWidget);
        expect(find.text('Complete & Sign Off'), findsOneWidget);
      },
    );
  });
}

/// The panel's clinic, and a formulary that stocks amoxicillin.
class _PanelDb extends MockDatabaseService {
  List<OutpatientClinic> clinics = const [];

  @override
  Stream<List<OutpatientClinic>> getOutpatientClinicsStream() => Stream.value(clinics);

  @override
  Stream<List<DrugProduct>> getDrugProductsStream() => Stream.value(const [
        DrugProduct(
          id: 'dp-amox',
          genericName: 'Amoxicillin',
          form: DrugForm.capsule,
          strength: '500 mg',
          doseUnit: 'mg',
          routes: ['PO'],
          dispensingUnit: 'capsule',
        ),
      ]);
}
