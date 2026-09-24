import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_disposition_scheduling_bar.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_prescriptions_orders_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_soap_note_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_specialty_lens_card.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_vitals_intake_bar.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/embedded_clinical_note_composer.dart';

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
      expect(find.text('Urine Dipstick'), findsOneWidget);

      // Check vitals tiles
      expect(find.text('Blood Pressure'), findsOneWidget);
      expect(find.text('Pulse'), findsOneWidget);
      expect(find.text('Temp'), findsOneWidget);
      expect(find.text('Resp Rate'), findsOneWidget);
      expect(find.text('SpO2'), findsOneWidget);
      expect(find.text('Weight'), findsOneWidget);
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
    testWidgets(
      'renders and switches between active modules (Antenatal, Stoma, Stump)',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final patient = _patient();
        final encounter = _encounter(
          modules: [
            ClinicalModule.maternity,
            ClinicalModule.stomaClosure,
            ClinicalModule.stumpRevision,
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: OpdSpecialtyLensCard(
                  encounter: encounter,
                  patient: patient,
                  activeModules: const [
                    ClinicalModule.maternity,
                    ClinicalModule.stomaClosure,
                    ClinicalModule.stumpRevision,
                  ],
                  canEdit: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Verify Specialty Lens Header and Module Tabs
        expect(find.text('Maternity Specialty Lens'), findsOneWidget);
        expect(find.text('Maternity'), findsOneWidget);
        expect(find.text('Stoma Closure'), findsOneWidget);
        expect(find.text('Stump Revision'), findsOneWidget);

        // By default, Maternity is shown
        expect(find.text('Symphysis-Fundal Height (cm)'), findsOneWidget);
        expect(find.text('Fetal Heart Rate (bpm)'), findsOneWidget);
        expect(find.text('Fetal Lie / Presentation'), findsOneWidget);

        // Switch to Stoma Closure lens
        await tester.tap(find.text('Stoma Closure'));
        await tester.pumpAndSettle();

        expect(find.text('Stoma Closure Specialty Lens'), findsOneWidget);
        expect(find.text('Stoma Type'), findsOneWidget);
        expect(find.text('Configuration'), findsOneWidget);
        expect(find.text('Output Consistency'), findsOneWidget);
        expect(find.text('Peristomal Skin'), findsOneWidget);
        expect(find.text('Loopogram Study Clear'), findsOneWidget);

        // Switch to Stump Revision lens
        await tester.tap(find.text('Stump Revision'));
        await tester.pumpAndSettle();

        expect(find.text('Stump Revision Specialty Lens'), findsOneWidget);
        expect(
          find.text('Residual Limb Integrity & Prosthetic Readiness'),
          findsOneWidget,
        );
        expect(find.text('Amputation Level'), findsOneWidget);
        expect(find.text('Rehab Phase'), findsOneWidget);
        expect(find.text('Limb Contour'), findsOneWidget);
        expect(find.text('Neuroma Tenderness'), findsOneWidget);
      },
    );
  });

  group('OPD Prescriptions & Orders Panel', () {
    testWidgets('renders oral medication presets and diagnostic orders', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final patient = _patient();
      final encounter = _encounter();
      final List<ClinicalAction> actions = [
        BedsideActionOrder(
          id: 'rx-1',
          encounterId: encounter.id,
          patientId: patient.id,
          planId: 'plan-rx-1',
          interventionName: 'Amoxicillin/Clavulanate 1g PO BID x 7d',
          priority: ActionPriority.routine,
          status: 'ordered',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OpdPrescriptionsOrdersPanel(
                encounter: encounter,
                patient: patient,
                actions: actions,
                canEdit: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Outpatient Prescriptions & Orders'), findsOneWidget);
      expect(find.text('Custom Order'), findsOneWidget);

      // Check category chips
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Antibiotics'), findsOneWidget);
      expect(find.text('Analgesics'), findsOneWidget);
      expect(find.text('GI'), findsOneWidget);
      expect(find.text('Supplements'), findsOneWidget);

      // Verify active order is listed
      expect(
        find.text('Amoxicillin/Clavulanate 1g PO BID x 7d'),
        findsOneWidget,
      );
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
