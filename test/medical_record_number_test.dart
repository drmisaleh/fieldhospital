// A patient has a medical record number (20261223100000).
//
// Until then every "MRN" the app printed was the first eight characters of
// patients.id. The database now issues eight digits - a serial and a mod-11
// check digit - and the app shows them through one helper.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/smart_tools/smart_link_token.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_link_resolver.dart';

Patient _patient({String? mrn, String name = 'Amina Yusuf', String nationalId = 'NID-4471'}) =>
    Patient(
      id: '5eed6000-0000-4000-8000-000000000001',
      mrn: mrn,
      name: name,
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: nationalId,
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: DateTime(2026, 10, 1),
      updatedAt: DateTime(2026, 10, 1),
    );

/// The first [count] numbers the database would issue, in order.
List<String> _issued(int count) {
  final out = <String>[];
  for (var serial = 1000001; out.length < count; serial++) {
    final check = MedicalRecordNumber.checkDigit('$serial');
    if (check != null) out.add('$serial$check');
  }
  return out;
}

void main() {
  group('check digit', () {
    // The same values public.mrn_check_digit gives; the two must not drift.
    test('matches the database', () {
      expect(MedicalRecordNumber.checkDigit('1000001'), 1);
      expect(MedicalRecordNumber.checkDigit('1000002'), isNull);
      expect(MedicalRecordNumber.checkDigit('1000009'), 7);
      expect(MedicalRecordNumber.checkDigit('123'), isNull);
      expect(MedicalRecordNumber.checkDigit('10000a1'), isNull);
    });

    test('the first numbers issued are the ones the backfill gave', () {
      expect(_issued(5), ['10000011', '10000038', '10000046', '10000054', '10000062']);
    });

    test('a valid number is eight digits with its check digit', () {
      expect(MedicalRecordNumber.isValid('10000011'), isTrue);
      expect(MedicalRecordNumber.isValid('10000674'), isTrue);
      expect(MedicalRecordNumber.isValid('10000012'), isFalse);
      expect(MedicalRecordNumber.isValid('01000011'), isFalse);
      expect(MedicalRecordNumber.isValid('1000001'), isFalse);
      expect(MedicalRecordNumber.isValid('100000111'), isFalse);
      expect(MedicalRecordNumber.isValid(null), isFalse);
    });

    test('catches every mistyped digit and every swap of neighbours', () {
      for (final mrn in _issued(400)) {
        expect(MedicalRecordNumber.isValid(mrn), isTrue, reason: mrn);
        for (var i = 0; i < 8; i++) {
          for (var d = 0; d < 10; d++) {
            final typo = mrn.replaceRange(i, i + 1, '$d');
            if (typo == mrn) continue;
            expect(MedicalRecordNumber.isValid(typo), isFalse, reason: '$mrn -> $typo');
          }
          if (i < 7 && mrn[i] != mrn[i + 1]) {
            final swapped = mrn.replaceRange(i, i + 2, '${mrn[i + 1]}${mrn[i]}');
            expect(MedicalRecordNumber.isValid(swapped), isFalse, reason: '$mrn -> $swapped');
          }
        }
      }
    });
  });

  group('shown', () {
    test('one label everywhere', () {
      expect(_patient(mrn: '10000011').mrnLabel, 'MRN 10000011');
      expect(MedicalRecordNumber.value('10000011'), '10000011');
    });

    test('a patient not yet saved says so rather than showing a UUID', () {
      final p = _patient();
      expect(p.mrnLabel, 'MRN not issued');
      expect(p.mrnLabel, isNot(contains(p.id.substring(0, 8))));
    });
  });

  group('serialised', () {
    test('read from a patients row', () {
      final p = Patient.fromMap({
        'id': 'p1',
        'mrn': '10000038',
        'name': 'A',
        'dateOfBirth': '1990-01-01',
        'nationalId': 'N1',
        'gender': 'male',
        'createdAt': '2026-10-01T00:00:00Z',
        'updatedAt': '2026-10-01T00:00:00Z',
      });
      expect(p.mrn, '10000038');
    });

    test('kept through toMap, fromMap and copyWith', () {
      final p = _patient(mrn: '10000046');
      expect(p.toMap()['mrn'], '10000046');
      expect(Patient.fromMap(p.toMap()).mrn, '10000046');
      expect(p.copyWith(name: 'B').mrn, '10000046');
    });

    test('a patient without one sends no mrn key', () {
      expect(_patient().toMap().containsKey('mrn'), isFalse);
    });
  });

  group('search', () {
    final p = _patient(mrn: '10000054');

    test('finds a patient by record number, however it is typed', () {
      expect(p.matchesSearch('10000054'), isTrue);
      expect(p.matchesSearch('1000 0054'), isTrue);
      expect(p.matchesSearch('1000-0054'), isTrue);
      expect(p.matchesSearch('0054'), isTrue);
      expect(p.matchesSearch('10000062'), isFalse);
    });

    test('still finds by name and national ID', () {
      expect(p.matchesSearch('amina'), isTrue);
      expect(p.matchesSearch('nid-4471'), isTrue);
      expect(p.matchesSearch('  '), isTrue);
      expect(p.matchesSearch('zz'), isFalse);
    });

    test('a patient without a number is not found by digits', () {
      expect(_patient(nationalId: 'X').matchesSearch('1000'), isFalse);
    });

    test('digitsOf keeps only a number-shaped query', () {
      expect(MedicalRecordNumber.digitsOf('1000 0054'), '10000054');
      expect(MedicalRecordNumber.digitsOf('amina'), isNull);
      expect(MedicalRecordNumber.digitsOf('N-1'), isNull);
    });
  });

  group('@MRN@', () {
    test('resolves to the record number', () {
      final text = SmartLinkResolver.resolve(
        'MRN @MRN@.',
        SmartLinkContext(patient: _patient(mrn: '10000011')),
      );
      expect(text, 'MRN 10000011.');
    });

    test('says when there is no patient or no number', () {
      expect(SmartLinkResolver.resolve('@MRN@', const SmartLinkContext()), 'MRN unknown');
      expect(
        SmartLinkResolver.resolve('@MRN@', SmartLinkContext(patient: _patient())),
        'not issued',
      );
    });

    test('is offered when typing @', () {
      expect(SmartLinkCatalog.search('mrn').map((t) => t.token), contains('@MRN@'));
    });

    // The help used to document `@mrn`, which the resolver never knew.
    test('the help documents tokens the resolver knows', () {
      final help = File(
        'lib/ui/features/patient/widgets/smart_tools/clinical_note_help_dialog.dart',
      ).readAsStringSync();
      expect(help, contains('@MRN@'));
      expect(help, isNot(contains('@mrn')));
    });
  });

  // One helper prints a record number. A truncated UUID passed off as one,
  // or an "MRN" built by hand from an id, is what this replaced.
  test('no screen prints a truncated patient id as a record number', () {
    final truncatedId = RegExp(r'patient\w*\.id\.substring|\bp\.id\.substring');
    final mrnFromAnId = RegExp(r'MRN.*\.(id|nationalId)\b');
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (truncatedId.hasMatch(line) || mrnFromAnId.hasMatch(line)) {
          offenders.add('${entity.path}:${i + 1}: ${line.trim()}');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
