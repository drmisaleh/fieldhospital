// The blood bank picks a recipient by identity, not by name.
//
// The picker it replaced was a dropdown of names, in which two patients
// called the same thing could not be told apart - the setup for a
// transfusion to the wrong patient. These hold it to showing what positive
// identification needs, and to saying so when a name is shared.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/ward.dart';
import 'package:icrc_fieldhospital/ui/features/bloodbank/widgets/blood_patient_picker.dart';

final _now = DateTime(2026, 10, 1);

Patient _patient(
  String id,
  String name,
  DateTime dob, {
  String nationalId = '',
  bool isMerged = false,
}) =>
    Patient(
      id: id,
      name: name,
      dateOfBirth: dob,
      nationalId: nationalId,
      gender: Gender.male,
      phoneNumbers: const [],
      createdAt: _now,
      updatedAt: _now,
      isMerged: isMerged,
    );

ClinicalService _encounter(
  String id,
  String patientId,
  String icrcId, {
  String? ward,
  String? bed,
  DateTime? dischargedAt,
}) =>
    ClinicalService(
      id: id,
      patientId: patientId,
      type: ServiceType.admission,
      timestamp: _now,
      icrcId: icrcId,
      wardNumber: ward,
      bedNumber: bed,
      dischargeDateTime: dischargedAt,
    );

final _surgical = Ward(
  id: 'w1',
  name: 'Surgical Ward',
  code: 'SW',
  capacity: 20,
  createdAt: _now,
);

final _patients = [
  _patient('p1', 'Ahmed Ali', DateTime(1990, 3, 12), nationalId: 'N-111'),
  _patient('p2', 'Ahmed Ali', DateTime(1972, 7, 4), nationalId: 'N-222'),
  _patient('p3', 'Sara Hassan', DateTime(2001, 1, 9)),
  _patient('p4', 'Ahmed Ali Old', DateTime(1990, 3, 12), isMerged: true),
];

final _encounters = [
  _encounter('e1', 'p1', 'ICRC-0001', ward: 'w1', bed: '4'),
  _encounter('e2', 'p2', 'ICRC-0002', ward: 'w1', bed: '9'),
  // A finished visit says nothing about where the patient is now.
  _encounter('e3', 'p3', 'ICRC-0003',
      ward: 'w1', bed: '1', dischargedAt: DateTime(2026, 9, 1)),
];

void main() {
  group('identities', () {
    final identities = BloodPatientIdentities(
      patients: _patients,
      encounters: _encounters,
      wards: [_surgical],
    );

    test('a shared name is counted, a merged record is not', () {
      final first = identities.of(_patients[0]);
      expect(first.othersWithName, 1);
      expect(identities.of(_patients[2]).othersWithName, 0);
      expect(identities.search('ahmed').map((i) => i.patient.id),
          unorderedEquals(['p1', 'p2']),
          reason: 'a merged record must not be offered');
    });

    test('two patients with one name differ where it matters', () {
      final a = identities.of(_patients[0]);
      final b = identities.of(_patients[1]);
      expect(a.demographics, contains('born 12 Mar 1990'));
      expect(b.demographics, contains('born 04 Jul 1972'));
      expect(a.identifiers, 'ICRC ICRC-0001 · National ID N-111');
      expect(b.identifiers, 'ICRC ICRC-0002 · National ID N-222');
      expect(a.location, 'Surgical Ward · bed 4');
    });

    test('found by hospital number and national ID, not only by name', () {
      expect(identities.search('icrc-0002').single.patient.id, 'p2');
      expect(identities.search('N-111').single.patient.id, 'p1');
    });

    test('a discharged visit gives no location or ICRC ID', () {
      final sara = identities.of(_patients[2]);
      expect(sara.location, isNull);
      expect(sara.identifiers, isNull);
    });
  });

  group('the picker', () {
    Future<void> pump(WidgetTester tester, {Patient? selected}) async {
      Patient? chosen = selected;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => BloodPatientPicker(
              selected: chosen,
              patients: _patients,
              encounters: _encounters,
              wards: [_surgical],
              onSelected: (p) => setState(() => chosen = p),
              onCleared: () => setState(() => chosen = null),
            ),
          ),
        ),
      ));
    }

    testWidgets('lists same-named patients distinguishably, and flags them', (
      tester,
    ) async {
      await pump(tester);
      await tester.enterText(
          find.byKey(const Key('blood-patient-search')), 'Ahmed');
      await tester.pump();

      expect(find.byKey(const ValueKey('blood-patient-option-p1')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('blood-patient-option-p2')),
          findsOneWidget);
      expect(find.textContaining('born 12 Mar 1990'), findsOneWidget);
      expect(find.textContaining('born 04 Jul 1972'), findsOneWidget);
      expect(find.text('Same name'), findsNWidgets(2));
    });

    testWidgets('shows the choice back as an identity card, with a warning', (
      tester,
    ) async {
      await pump(tester);
      await tester.enterText(
          find.byKey(const Key('blood-patient-search')), 'ICRC-0002');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('blood-patient-option-p2')));
      await tester.pump();

      expect(find.byKey(const Key('blood-patient-selected')), findsOneWidget);
      expect(find.textContaining('ICRC ICRC-0002'), findsOneWidget);
      expect(find.text('Surgical Ward · bed 9'), findsOneWidget);
      expect(find.byKey(const Key('blood-patient-same-name')), findsOneWidget);

      await tester.tap(find.byKey(const Key('blood-patient-change')));
      await tester.pump();
      expect(find.byKey(const Key('blood-patient-search')), findsOneWidget);
    });
  });
}
