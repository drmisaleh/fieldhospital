// The laboratory form at the largest text size, on a phone.
//
// At 200% on a 390px view the form used to overflow: two labelled buttons
// in the app bar, the bottom bar's status beside its buttons, the ABO and Rh
// chips in rows, and parameter fields 210px wide holding the value, its unit
// and its flag. The reference range was set at 9pt and option lists were cut
// off with an ellipsis.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/blood_unit.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/lab/views/lab_form_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

/// A panel of several numeric parameters with units, ranges and critical
/// limits, a choice with long options, and a free-text comment.
const panel = LabTest(
  id: 'lt_ue',
  code: 'UE',
  name: 'Urea, Electrolytes and Creatinine (U&E)',
  category: LabTestCategories.chemistry,
  specimenType: 'Serum (SST, gold top)',
  components: [
    LabTestComponent(id: 'c_na', labTestId: 'lt_ue', code: 'na', name: 'Sodium', unit: 'mmol/L', refRangeLow: 135, refRangeHigh: 145, criticalLow: 120, criticalHigh: 160, sortOrder: 1),
    LabTestComponent(id: 'c_k', labTestId: 'lt_ue', code: 'k', name: 'Potassium', unit: 'mmol/L', refRangeLow: 3.5, refRangeHigh: 5.1, criticalLow: 2.5, criticalHigh: 6.5, sortOrder: 2),
    LabTestComponent(id: 'c_urea', labTestId: 'lt_ue', code: 'urea', name: 'Urea', unit: 'mmol/L', refRangeLow: 2.5, refRangeHigh: 7.8, sortOrder: 3),
    LabTestComponent(id: 'c_creat', labTestId: 'lt_ue', code: 'creat', name: 'Creatinine', unit: 'umol/L', refRangeLow: 60, refRangeHigh: 110, sortOrder: 4),
    LabTestComponent(
      id: 'c_app',
      labTestId: 'lt_ue',
      code: 'appearance',
      name: 'Sample appearance',
      resultType: LabResultTypes.select,
      options: ['Clear', 'Haemolysed - repeat the sample before reporting potassium', 'Lipaemic'],
      refRangeText: 'Clear',
      isRequired: false,
      sortOrder: 5,
    ),
    LabTestComponent(id: 'c_note', labTestId: 'lt_ue', code: 'note', name: 'Comment', resultType: LabResultTypes.text, isRequired: false, sortOrder: 6),
  ],
);

/// A send-out test, for the ordering chip's badge.
const sendOut = LabTest(
  id: 'lt_vitd',
  code: 'VITD',
  name: 'Vitamin D (25-hydroxy)',
  category: LabTestCategories.endocrinology,
  specimenType: 'Serum',
  processingLocation: LabProcessingType.sendOut,
  sendOutFacility: 'Regional reference laboratory',
);

void main() {
  late MockDatabaseService db;
  late Patient patient;
  late ClinicalService encounter;

  Future<String> seed(WidgetTester tester, List<String> tests, {bool groupOnRecord = false}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final auth = MockAuthService();
    Get.put<AuthService>(auth);
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    late String id;
    await tester.runAsync(() async {
      await auth.login('admin@icrc-hospital.org', 'pw');
      await db.saveLabTest(panel);
      await db.saveLabTest(sendOut);
      patient = (await db.getPatientsOnce()).first;
      if (groupOnRecord) {
        await db.recordBloodGroup(
            patientId: patient.id, abo: AboGroup.ab, rh: RhD.negative, specimenId: 'earlier');
        patient = (await db.getPatientsOnce()).firstWhere((p) => p.id == patient.id);
      }
      final encounterId = await db.addEncounter(ClinicalService(
        id: '',
        patientId: patient.id,
        type: ServiceType.opd,
        timestamp: DateTime.now(),
      ));
      encounter = ClinicalService(
          id: encounterId, patientId: patient.id, type: ServiceType.opd, timestamp: DateTime.now());
      id = await db.addLabRequest(LabActionOrder(
        id: '',
        patientId: patient.id,
        encounterId: encounterId,
        planId: 'plan1',
        createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        updatedAt: DateTime.now(),
        status: 'received',
        priority: ActionPriority.stat,
        tests: tests,
        clinicalNotes: 'On furosemide; vomiting for two days, query hypokalaemia',
        receivedAt: DateTime.now().subtract(const Duration(minutes: 30)),
      ));
    });
    final authCtrl = Get.put(AuthController(AuthRepository(auth)));
    authCtrl.user.value = UserProfile(uid: 'admin1', name: 'Admin', email: 'a@x.org', role: 'admin');
    Get.put(PatientController(PatientRepository(db)));
    Get.put(DashboardController());
    return id;
  }

  /// The form at 200%, as the app shows it: the user's text size in one
  /// MediaQuery above every route.
  Future<void> open(WidgetTester tester, Map<String, dynamic> extra) async {
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.0)),
        child: child!,
      ),
      home: LabFormView(extra: extra),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
  }

  Future<void> openResults(WidgetTester tester, String id) async {
    final request = (await db.getAllLabRequestsStream().first).firstWhere((r) => r.id == id);
    await open(tester, {
      'patient': patient,
      'encounter': encounter,
      'existingRequest': request,
      'isRequestingMode': false,
    });
  }

  setUp(Get.reset);
  tearDown(Get.reset);

  testWidgets('a panel of numeric parameters fits a phone at 200%', (tester) async {
    final id = await seed(tester, ['UE']);
    await openResults(tester, id);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('lab-components-UE')), findsOneWidget);
    // The two saves collapse into a menu; the bottom bar keeps them in full.
    expect(find.byKey(const Key('lab-form-actions-menu')), findsOneWidget);
    expect(find.byKey(const Key('lab-form-bottom-final-save')), findsOneWidget);

    // Values in, with a critical flag beside one and a banner above.
    await tester.enterText(find.byKey(const Key('lab-component-UE_k')), '7.2');
    await tester.enterText(find.byKey(const Key('lab-component-UE_na')), '150');
    await tester.enterText(find.byKey(const Key('lab-component-UE_urea')), '2.1');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('CRIT ▲'), findsOneWidget);
    expect(find.text('HIGH ▲'), findsOneWidget);
    expect(find.text('LOW ▼'), findsOneWidget);
    expect(find.byKey(const Key('lab-critical-alert-banner')), findsOneWidget);

    // The units are whole, not cut short to make room.
    final field = tester.widget<TextField>(find.byKey(const Key('lab-component-UE_k')));
    expect(field.decoration?.suffixText, 'mmol/L');
    expect(field.decoration?.helperStyle?.fontSize, AppTypography.clinicalMeta.fontSize);

    // The long option is offered whole.
    await tester.ensureVisible(find.byKey(const Key('lab-component-UE_appearance')));
    await tester.tap(find.byKey(const Key('lab-component-UE_appearance')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final option = tester.widget<Text>(
        find.text('Haemolysed - repeat the sample before reporting potassium').last);
    expect(option.overflow, isNot(TextOverflow.ellipsis));
  });

  testWidgets('a blood grouping fits a phone at 200%', (tester) async {
    final id = await seed(tester, ['Blood Group'], groupOnRecord: true);
    await openResults(tester, id);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('lab-blood-group-on-record')), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'AB'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Rh -ve'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(ActionChip, 'O-'));
    await tester.tap(find.widgetWithText(ActionChip, 'O-'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the ordering form fits a phone at 200%', (tester) async {
    await seed(tester, ['UE']);
    await open(tester, {
      'patient': patient,
      'encounter': encounter,
      'isRequestingMode': true,
    });
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('lab-form-submit')), findsOneWidget);

    // Picking a test still fills the specimen.
    final chip = find.text('Urea, Electrolytes and Creatinine (U&E)');
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<TextField>(find.byKey(const Key('lab-specimen-source'))).controller!.text,
      'Serum (SST, gold top)',
    );
  });
}
