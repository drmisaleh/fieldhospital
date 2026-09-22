import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_vitals_intake_bar.dart';

/// What a vitals form must never do is fill itself in.
///
/// The quick-entry dialog used to open holding 120/80, a pulse of 75, 36.8 C
/// and 68 kg, with nothing behind the Save button. Two taps then wrote a
/// complete set of observations into the chart, signed by whoever was logged
/// in, and nothing in the record distinguished them from measurements somebody
/// took. Weight reaches furthest — Parkland, paediatric dosing, maintenance
/// fluids — so a defaulted 68 kg on a child is wrong at the bedside.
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

Patient _patient() => Patient(
      id: 'p-opd-1',
      name: 'Outpatient Clinic Test Patient',
      dateOfBirth: DateTime(1998, 4, 2),
      nationalId: 'N-OPD-1',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: DateTime(2026, 9, 1),
      updatedAt: DateTime(2026, 9, 1),
    );

ClinicalService _encounter() => ClinicalService(
      id: 'enc-opd-1',
      patientId: 'p-opd-1',
      type: ServiceType.opd,
      timestamp: DateTime(2026, 9, 22, 9),
      clinicName: 'General Surgery & Antenatal OPD',
    );

void main() {
  setUp(() {
    Get.reset();
    Get.put<AuthController>(_FakeAuthController());
  });
  tearDown(Get.reset);

  Future<void> openDialog(WidgetTester tester, {VitalEntry? previous}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: OpdVitalsIntakeBar(
          encounter: _encounter(),
          patient: _patient(),
          latestVitals: previous,
          canEdit: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update Vitals'));
    await tester.pumpAndSettle();
  }

  Finder fieldFor(String label) => find.ancestor(
        of: find.text(label),
        matching: find.byType(TextFormField),
      );

  /// The text sitting in the field under [label].
  String fieldText(WidgetTester tester, String label) =>
      tester.widget<TextFormField>(fieldFor(label)).controller?.text ?? '';

  group('the quick vitals dialog opens empty', () {
    testWidgets('no field arrives pre-filled for a patient with no vitals',
        (tester) async {
      await openDialog(tester);

      for (final label in [
        'Systolic BP (mmHg)',
        'Diastolic BP',
        'Pulse (bpm)',
        'Temp (°C)',
        'Resp Rate (/min)',
        'SpO2 (%)',
        'Weight (kg)',
        'Height (cm)',
      ]) {
        expect(fieldText(tester, label), isEmpty,
            reason: '$label must be measured, not offered');
      }
    });

    testWidgets('a previous reading is not carried forward either',
        (tester) async {
      await openDialog(
        tester,
        previous: VitalEntry(
          id: 'v-1',
          patientId: 'p-opd-1',
          encounterId: 'enc-opd-1',
          timestamp: DateTime(2026, 9, 1, 10),
          bloodPressure: '142/91',
          heartRate: 88,
          weight: 61.5,
        ),
      );

      // Recording last visit's numbers as today's is the same fabrication,
      // only harder to notice.
      expect(fieldText(tester, 'Systolic BP (mmHg)'), isEmpty);
      expect(fieldText(tester, 'Pulse (bpm)'), isEmpty);
      expect(fieldText(tester, 'Weight (kg)'), isEmpty);
    });
  });

  group('saving nothing records nothing', () {
    testWidgets('an untouched form refuses to save', (tester) async {
      // No PatientController is registered. Reaching the write at all would
      // throw on Get.find, so surviving this tap is itself the proof that
      // nothing was sent — and the dialog staying open is what the clinician
      // sees instead of a chart full of numbers nobody measured.
      await openDialog(tester);

      await tester.tap(find.text('Save Vitals'));
      await tester.pumpAndSettle();

      expect(find.text('Save Vitals'), findsOneWidget,
          reason: 'the dialog stays open rather than writing an empty row');
      expect(fieldText(tester, 'Pulse (bpm)'), isEmpty,
          reason: 'and still holds nothing to save');
    });
  });
}
