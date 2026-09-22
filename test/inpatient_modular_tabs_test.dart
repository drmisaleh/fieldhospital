import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/pediatrics_tab.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/trauma_tab.dart';

class _FakeAuthController extends GetxController implements AuthController {
  @override
  final Rxn<UserProfile> user = Rxn<UserProfile>(
    UserProfile(
      uid: 'u-ward-1',
      name: 'Dr. Ward Clinician',
      email: 'ward@fieldhospital.org',
      role: 'physician',
      roleDisplayName: 'Attending Physician',
    ),
  );

  @override
  bool can(dynamic permission) => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Patient _inpatient({int ageYears = 7, Gender gender = Gender.female}) {
  return Patient(
    id: 'p-inpatient-1',
    name: 'Ward Inpatient Test Patient',
    dateOfBirth: DateTime(DateTime.now().year - ageYears, DateTime.now().month, DateTime.now().day),
    nationalId: 'N-WARD-1',
    gender: gender,
    phoneNumbers: const [],
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );
}

ClinicalService _admissionEncounter({List<ClinicalModule>? modules}) {
  return ClinicalService(
    id: 'enc-adm-1',
    patientId: 'p-inpatient-1',
    type: ServiceType.admission,
    timestamp: DateTime.now().subtract(const Duration(days: 2)),
    clinicName: 'Surgical Ward A',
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

  group('Clinical Module & EncounterTab URL Scoping', () {
    test('all clinical modules map to their dedicated chart tabs and slugs', () {
      expect(ClinicalModule.trauma.definition.tab, EncounterTab.trauma);
      expect(ClinicalModule.pediatrics.definition.tab, EncounterTab.pediatrics);
      expect(ClinicalModule.burns.definition.tab, EncounterTab.burns);
      expect(ClinicalModule.maternity.definition.tab, EncounterTab.maternity);
      expect(ClinicalModule.stomaClosure.definition.tab, EncounterTab.stoma);
      expect(ClinicalModule.stumpRevision.definition.tab, EncounterTab.stump);

      // Slug URL resolution
      expect(EncounterTab.fromSlug('trauma'), EncounterTab.trauma);
      expect(EncounterTab.fromSlug('pediatrics'), EncounterTab.pediatrics);
      expect(EncounterTab.fromSlug('burns'), EncounterTab.burns);
      expect(EncounterTab.fromSlug('maternity'), EncounterTab.maternity);
      expect(EncounterTab.fromSlug('stoma'), EncounterTab.stoma);
      expect(EncounterTab.fromSlug('stump'), EncounterTab.stump);
    });

    test('service service scoping: trauma and burns allowed in admission and ER, not in OPD', () {
      expect(ClinicalModule.trauma.supportsService(ServiceType.admission), isTrue);
      expect(ClinicalModule.trauma.supportsService(ServiceType.er), isTrue);
      expect(ClinicalModule.trauma.supportsService(ServiceType.opd), isFalse);

      expect(ClinicalModule.burns.supportsService(ServiceType.admission), isTrue);
      expect(ClinicalModule.burns.supportsService(ServiceType.er), isTrue);
      expect(ClinicalModule.burns.supportsService(ServiceType.opd), isFalse);
    });

    test('service scoping: stoma and stump allowed in admission and OPD, not in ER', () {
      expect(ClinicalModule.stomaClosure.supportsService(ServiceType.admission), isTrue);
      expect(ClinicalModule.stomaClosure.supportsService(ServiceType.opd), isTrue);
      expect(ClinicalModule.stomaClosure.supportsService(ServiceType.er), isFalse);

      expect(ClinicalModule.stumpRevision.supportsService(ServiceType.admission), isTrue);
      expect(ClinicalModule.stumpRevision.supportsService(ServiceType.opd), isTrue);
      expect(ClinicalModule.stumpRevision.supportsService(ServiceType.er), isFalse);
    });
  });

  group('Inpatient Trauma Tab', () {
    testWidgets('renders ATLS serial survey, injury map, and damage control checklist', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final patient = _inpatient(ageYears: 32, gender: Gender.male);
      final encounter = _admissionEncounter(modules: [ClinicalModule.trauma]);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: TraumaTab(
            patient: patient,
            encounter: encounter,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Header Banner
      expect(find.text('Inpatient Trauma & Damage Control'), findsOneWidget);
      expect(find.text('Serial ATLS Survey • Anatomical Injury Map • Damage Control Resuscitation'), findsOneWidget);

      // ATLS Primary Survey status dropdowns
      expect(find.text('ATLS Primary Survey Serial Status'), findsOneWidget);
      expect(find.text('<C> Hemorrhage'), findsOneWidget);
      expect(find.text('A Airway'), findsOneWidget);
      expect(find.text('B Breathing'), findsOneWidget);
      expect(find.text('C Circulation'), findsOneWidget);
      expect(find.text('D Disability'), findsOneWidget);
      expect(find.text('E Exposure'), findsOneWidget);

      // Documented Anatomical Injuries Card
      expect(find.text('Documented Anatomical Injuries'), findsOneWidget);

      // Inpatient Trauma Checklist
      expect(find.text('Inpatient Trauma Checklist'), findsOneWidget);
      expect(find.text('FAST Ultrasound Complete'), findsOneWidget);
      expect(find.text('Pelvic Binder In Situ'), findsOneWidget);
      expect(find.text('Chest Tube Functioning'), findsOneWidget);
      expect(find.text('Prophylactic Tetanus Given'), findsOneWidget);
      expect(find.text('Tranexamic Acid (TXA) Given'), findsOneWidget);
      expect(find.text('Planned Return to OT / Re-look'), findsOneWidget);
    });
  });

  group('Inpatient Paediatrics Tab', () {
    testWidgets('renders WHO MUAC screening, fluid calculator, and age-adjusted vitals', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final patient = _inpatient(ageYears: 4, gender: Gender.female);
      final encounter = _admissionEncounter(modules: [ClinicalModule.pediatrics]);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PediatricsTab(
            patient: patient,
            encounter: encounter,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Header Banner
      expect(find.text('Inpatient Paediatrics & Growth Workstation'), findsOneWidget);
      expect(find.text('Record Anthropometrics'), findsOneWidget);

      // Malnutrition screening
      expect(find.text('WHO Malnutrition Screening (MUAC)'), findsOneWidget);
      expect(find.text('Normal / Well-Nourished'), findsOneWidget);
      expect(find.text('MUAC (cm)'), findsOneWidget);
      expect(find.text('Bilateral Pitting Oedema'), findsOneWidget);

      // Fluid Maintenance Calculator
      expect(find.text('Holliday-Segar Fluid Maintenance Calculator'), findsOneWidget);
      expect(find.text('Total 24-Hour Maintenance:'), findsOneWidget);
      expect(find.text('IV Infusion Hourly Drip Rate:'), findsOneWidget);

      // Age-adjusted vitals reference for 4-year old (Preschool)
      expect(find.text('Normal Pediatric Vitals Reference'), findsOneWidget);
      expect(find.text('Preschool (3 - 5 years)'), findsOneWidget);
      expect(find.text('80 - 140 bpm'), findsOneWidget);
      expect(find.text('22 - 34 /min'), findsOneWidget);
      expect(find.text('80 - 110 mmHg'), findsOneWidget);
    });
  });
}
