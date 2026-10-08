// The patient page's header and measurements, on design-system tokens:
// they used hand-picked colours, a gender-coloured avatar, 10-11 px text and
// a fixed 175 px tile per measurement, none of which held at 200% text.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/anthropometric_measurement.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/patient_measurements_card.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/patient_profile_header.dart';

final _at = DateTime(2026, 10, 7, 9);

Patient _patient({bool estimated = false, String? mrn = '10000011'}) => Patient(
      id: 'p1',
      mrn: mrn,
      name: 'Amina Abdulrahman Al-Saleh',
      dateOfBirth: DateTime(1990, 3, 4),
      nationalId: 'NID-123456789',
      gender: Gender.female,
      phoneNumbers: const ['+967 700 000 001', '+967 700 000 002'],
      createdAt: _at,
      updatedAt: _at,
      bloodGroup: 'O+',
      dobIsEstimated: estimated,
    );

AnthropometricMeasurement _m(DateTime at, double weight) => AnthropometricMeasurement(
      id: '$weight',
      patientId: 'p1',
      timestamp: at,
      weight: weight,
      height: 165,
      muac: 22.5,
    );

void main() {
  tearDown(Get.reset);

  Future<void> pump(WidgetTester tester, Widget child, {double scale = 1}) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(360, 1000),
          textScaler: TextScaler.linear(scale),
        ),
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ));
  }

  testWidgets('the header says who the patient is, once', (tester) async {
    await pump(tester, PatientProfileHeader(patient: _patient()));
    expect(find.text('Amina Abdulrahman Al-Saleh'), findsOneWidget);
    // Blood group was shown twice: as a chip and again as a detail.
    expect(find.textContaining('O+'), findsOneWidget);
    expect(find.text('NID-123456789'), findsOneWidget);
    expect(find.text('Mar 4, 1990'), findsOneWidget);
  });

  testWidgets('the header shows the record number and prints the wristband', (tester) async {
    await pump(tester, PatientProfileHeader(patient: _patient()));
    expect(find.text('MRN'), findsOneWidget);
    expect(find.text('10000011'), findsOneWidget);
    final print = tester.widget<TextButton>(find.byKey(const Key('print-wristband')));
    expect(print.onPressed, isNotNull);
  });

  testWidgets('no wristband until the record number is issued', (tester) async {
    await pump(tester, PatientProfileHeader(patient: _patient(mrn: null)));
    expect(find.text('not issued'), findsOneWidget);
    final print = tester.widget<TextButton>(find.byKey(const Key('print-wristband')));
    expect(print.onPressed, isNull);
  });

  testWidgets('an estimated date of birth says so', (tester) async {
    await pump(tester, PatientProfileHeader(patient: _patient(estimated: true)));
    expect(find.text('Date of birth (estimated)'), findsOneWidget);
    expect(find.text('~Mar 4, 1990'), findsOneWidget);
  });

  test('the latest measurement is the newest, whatever the order', () {
    final latest = PatientMeasurementsCard.latestOf([
      _m(DateTime(2026, 9, 1), 60),
      _m(DateTime(2026, 10, 1), 62),
      _m(DateTime(2026, 8, 1), 58),
    ]);
    expect(latest?.weight, 62);
  });

  testWidgets('measurements show the latest, or say there are none', (tester) async {
    await pump(tester, PatientMeasurementsCard(patient: _patient(), measurements: const []));
    expect(find.text('No measurements recorded'), findsOneWidget);

    await pump(
      tester,
      PatientMeasurementsCard(
        patient: _patient(),
        measurements: [_m(DateTime(2026, 9, 1), 60), _m(DateTime(2026, 10, 1), 62)],
      ),
    );
    expect(find.text('62.0 kg'), findsOneWidget);
    expect(find.text('History (2)'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('header and measurements fit a phone at ${(scale * 100).round()}% text',
        (tester) async {
      await pump(
        tester,
        Column(
          children: [
            PatientProfileHeader(patient: _patient(estimated: true)),
            PatientMeasurementsCard(
              patient: _patient(),
              measurements: [_m(DateTime(2026, 10, 1), 62)],
            ),
          ],
        ),
        scale: scale,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
