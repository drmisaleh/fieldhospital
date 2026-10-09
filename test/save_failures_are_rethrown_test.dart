// A save the database refuses is not a save. The chart's write helpers used
// to show the failure and return as if nothing happened, so the vitals form
// deleted its draft and closed, the OPD bar said "Vitals Saved" and a lab
// order form closed on an order never placed. They now rethrow, and the
// caller keeps its form open.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/anthropometric_measurement.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

class _RefusingDb extends MockDatabaseService {
  @override
  Future<String> addVitalEntry(VitalEntry entry) async => throw StateError('offline');

  @override
  Future<void> updateVitalEntry(VitalEntry entry) async => throw StateError('offline');

  @override
  Future<String> addAnthropometricMeasurement(AnthropometricMeasurement measurement) async =>
      throw StateError('offline');

  @override
  Future<String> addLabRequest(LabActionOrder request) async => throw StateError('offline');
}

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  final at = DateTime(2026, 10, 9, 8);
  final vital = VitalEntry(
    id: 'v1',
    patientId: 'p1',
    encounterId: 'e1',
    timestamp: at,
    heartRate: 140,
    spo2: 82,
  );

  test('a refused vitals save throws, and nothing is added to the chart', () async {
    final ctrl = Get.put(PatientController(PatientRepository(_RefusingDb())));
    await expectLater(ctrl.addVitalEntry(vital), throwsStateError);
    await expectLater(ctrl.updateVitalEntry(vital), throwsStateError);
    expect(ctrl.allVitals.where((v) => v.heartRate == 140), isEmpty);
    expect(ctrl.isLoading.value, isFalse);
  });

  test('a refused measurement or lab order throws', () async {
    final ctrl = Get.put(PatientController(PatientRepository(_RefusingDb())));
    await expectLater(
      ctrl.addAnthropometricMeasurement(
        AnthropometricMeasurement(id: '', patientId: 'p1', encounterId: 'e1', timestamp: at, weight: 12.5),
      ),
      throwsStateError,
    );
    await expectLater(
      ctrl.addLabRequest(LabActionOrder(
        id: '',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        createdAt: at,
        updatedAt: at,
        tests: const ['Haemoglobin'],
      )),
      throwsStateError,
    );
  });
}
