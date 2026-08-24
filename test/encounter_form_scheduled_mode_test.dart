import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';

void main() {
  group('ClinicalService DateTime Local Conversion Tests', () {
    test('ClinicalService.fromMap converts UTC ISO string to local DateTime', () {
      final utcIso = '2026-08-23T19:46:00Z';
      final map = {
        'id': 'enc-1',
        'patientId': 'p-1',
        'type': 'er',
        'timestamp': utcIso,
        'isAdmissionScheduled': false,
      };

      final service = ClinicalService.fromMap(map);
      expect(service.timestamp.isUtc, isFalse);
      expect(service.timestamp, DateTime.parse(utcIso).toLocal());
    });
  });

  group('Encounter Form Mode Logic Tests', () {
    bool isFutureDate({
      required ServiceType type,
      required DateTime selectedDateTime,
      required ClinicalService? existingEncounter,
    }) {
      if (type == ServiceType.er) return false;
      if (existingEncounter != null && existingEncounter.isAdmissionScheduled != true) return false;
      final now = DateTime.now();
      return !DateUtils.isSameDay(selectedDateTime, now) && selectedDateTime.isAfter(now);
    }

    bool isScheduledMode({
      required ServiceType type,
      required DateTime selectedDateTime,
      required ClinicalService? existingEncounter,
      required bool isAdmissionScheduled,
    }) {
      final isCheckingIn = existingEncounter != null && existingEncounter.isAdmissionScheduled == true;
      final future = isFutureDate(
        type: type,
        selectedDateTime: selectedDateTime,
        existingEncounter: existingEncounter,
      );
      return (type != ServiceType.er) && (future || (isAdmissionScheduled && !isCheckingIn));
    }

    test('Editing an existing ER encounter is NEVER scheduled mode even if time is ahead on the same day', () {
      final now = DateTime.now();
      final encounter = ClinicalService(
        id: 'er-1',
        patientId: 'p-1',
        type: ServiceType.er,
        timestamp: now.add(const Duration(minutes: 15)),
        isAdmissionScheduled: false,
      );

      final mode = isScheduledMode(
        type: ServiceType.er,
        selectedDateTime: encounter.timestamp,
        existingEncounter: encounter,
        isAdmissionScheduled: false,
      );

      expect(mode, isFalse);
      expect(isFutureDate(
        type: ServiceType.er,
        selectedDateTime: encounter.timestamp,
        existingEncounter: encounter,
      ), isFalse);
    });

    test('Creating a new ER encounter is NEVER scheduled mode even if date/time is in future', () {
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final mode = isScheduledMode(
        type: ServiceType.er,
        selectedDateTime: tomorrow,
        existingEncounter: null,
        isAdmissionScheduled: false,
      );

      expect(mode, isFalse);
    });

    test('Editing an existing logged OPD encounter is NOT scheduled mode', () {
      final pastDate = DateTime.now().subtract(const Duration(days: 2));
      final encounter = ClinicalService(
        id: 'opd-1',
        patientId: 'p-1',
        type: ServiceType.opd,
        timestamp: pastDate,
        isAdmissionScheduled: false,
      );

      final mode = isScheduledMode(
        type: ServiceType.opd,
        selectedDateTime: pastDate,
        existingEncounter: encounter,
        isAdmissionScheduled: false,
      );

      expect(mode, isFalse);
    });

    test('Creating a new OPD encounter for tomorrow IS scheduled mode', () {
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final mode = isScheduledMode(
        type: ServiceType.opd,
        selectedDateTime: tomorrow,
        existingEncounter: null,
        isAdmissionScheduled: false,
      );

      expect(mode, isTrue);
    });

    test('Creating a new OPD encounter for today with a later hour is NOT scheduled mode', () {
      final now = DateTime.now();
      final laterToday = DateTime(now.year, now.month, now.day, 23, 59);
      final mode = isScheduledMode(
        type: ServiceType.opd,
        selectedDateTime: laterToday,
        existingEncounter: null,
        isAdmissionScheduled: false,
      );

      expect(mode, isFalse);
    });
  });
}
