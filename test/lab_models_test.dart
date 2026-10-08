import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

void main() {
  group('LabTestComponent Reference Range & Flag Evaluation', () {
    const component = LabTestComponent(
      id: 'cmp_hb',
      labTestId: 'lt_cbc',
      code: 'hb',
      name: 'Hemoglobin',
      unit: 'g/dL',
      refRangeLow: 12.0,
      refRangeHigh: 17.5,
      refMaleLow: 13.5,
      refMaleHigh: 17.5,
      refFemaleLow: 12.0,
      refFemaleHigh: 15.5,
      criticalLow: 7.0,
      criticalHigh: 20.0,
      sortOrder: 1,
    );

    test('evaluates normal, low, high, and critical limits accurately', () {
      expect(component.evaluateFlag(14.0), LabResultFlag.normal);
      expect(component.evaluateFlag(11.0), LabResultFlag.low);
      expect(component.evaluateFlag(18.5), LabResultFlag.high);
      expect(component.evaluateFlag(6.5), LabResultFlag.criticalLow);
      expect(component.evaluateFlag(21.0), LabResultFlag.criticalHigh);
    });

    test('evaluates gender-stratified ranges correctly', () {
      // 12.5 g/dL is normal for a female (12.0 - 15.5), but low for a male (13.5 - 17.5)
      expect(component.evaluateFlag(12.5, gender: 'female'), LabResultFlag.normal);
      expect(component.evaluateFlag(12.5, gender: 'male'), LabResultFlag.low);

      // 16.0 g/dL is normal for a male (13.5 - 17.5), but high for a female (12.0 - 15.5)
      expect(component.evaluateFlag(16.0, gender: 'male'), LabResultFlag.normal);
      expect(component.evaluateFlag(16.0, gender: 'female'), LabResultFlag.high);
    });

    test('serialization roundtrip preserves all fields', () {
      final map = component.toMap();
      final reconstructed = LabTestComponent.fromMap(map);

      expect(reconstructed.id, component.id);
      expect(reconstructed.code, component.code);
      expect(reconstructed.name, component.name);
      expect(reconstructed.unit, component.unit);
      expect(reconstructed.refRangeLow, 12.0);
      expect(reconstructed.refRangeHigh, 17.5);
      expect(reconstructed.criticalLow, 7.0);
      expect(reconstructed.criticalHigh, 20.0);
      expect(reconstructed.displayRefRange, contains('12.0 - 17.5 g/dL'));
    });
  });

  group('LabTest Catalog Model', () {
    test('handles send-out vs in-house processing locations', () {
      const inHouseTest = LabTest(
        id: 'lt_1',
        code: 'CBC',
        name: 'Complete Blood Count',
        category: 'Hematology',
        processingLocation: LabProcessingType.inHouse,
      );
      expect(inHouseTest.isSendOut, isFalse);

      const sendOutTest = LabTest(
        id: 'lt_2',
        code: 'BCX',
        name: 'Blood Culture',
        category: 'Microbiology',
        processingLocation: LabProcessingType.sendOut,
        sendOutFacility: 'ICRC Regional Reference Lab',
      );
      expect(sendOutTest.isSendOut, isTrue);
      expect(sendOutTest.sendOutFacility, 'ICRC Regional Reference Lab');
    });

    test('deserializes with nested components', () {
      final map = {
        'id': 'lt_cbc',
        'code': 'CBC',
        'name': 'Complete Blood Count',
        'category': 'Hematology',
        'subcategory': 'CBC',
        'is_active': true,
        'processing_location': 'in_house',
        'sort_order': 1,
      };
      const comp = LabTestComponent(
        id: 'cmp_1',
        labTestId: 'lt_cbc',
        code: 'hb',
        name: 'Hemoglobin',
        unit: 'g/dL',
      );

      final test = LabTest.fromMap(map, components: [comp]);
      expect(test.id, 'lt_cbc');
      expect(test.code, 'CBC');
      expect(test.components.length, 1);
      expect(test.components.first.name, 'Hemoglobin');
    });
  });

  group('LabResult Model & Storage', () {
    test('roundtrip serialization for atomic result', () {
      final now = DateTime.now();
      final result = LabResult(
        id: 'res_1',
        actionId: 'act_100',
        patientId: 'pat_200',
        encounterId: 'enc_300',
        componentId: 'cmp_hb',
        componentCode: 'hb',
        componentName: 'Hemoglobin',
        unit: 'g/dL',
        numericValue: 14.2,
        textValue: '14.2',
        refRangeLow: 12.0,
        refRangeHigh: 17.5,
        flag: LabResultFlag.normal,
        reportedAt: now,
        createdAt: now,
      );

      final map = result.toMap();
      final reconstructed = LabResult.fromMap(map);

      expect(reconstructed.id, 'res_1');
      expect(reconstructed.actionId, 'act_100');
      expect(reconstructed.componentCode, 'hb');
      expect(reconstructed.numericValue, 14.2);
      expect(reconstructed.unit, 'g/dL');
      expect(reconstructed.flag, LabResultFlag.normal);
      expect(reconstructed.isAbnormal, isFalse);
    });

    test('MockDatabaseService manages catalog and persists lab results', () async {
      final db = MockDatabaseService();

      // Verify catalog is loaded
      final catalog = await db.getLabCatalog();
      expect(catalog, isNotEmpty);
      final cbc = catalog.firstWhere((t) => t.code == 'CBC');
      expect(cbc.components.length, greaterThanOrEqualTo(4));
      expect(cbc.components.any((c) => c.code == 'hb'), isTrue);

      // Verify saving results
      final now = DateTime.now();
      final testResult = LabResult(
        id: 'res_mock_1',
        actionId: 'action_test_1',
        patientId: 'patient_test_1',
        encounterId: 'encounter_test_1',
        // Judged by the catalog's haemoglobin, as the server judges it:
        // the flag the screen sends is not taken.
        componentId: 'cmp_hb',
        componentCode: 'hb',
        componentName: 'Hemoglobin',
        unit: 'g/dL',
        numericValue: 6.8,
        textValue: '6.8',
        refRangeLow: 12.0,
        refRangeHigh: 17.5,
        flag: LabResultFlag.criticalLow,
        reportedAt: now,
        createdAt: now,
      );

      await db.addLabRequest(LabActionOrder(
        id: 'action_test_1',
        patientId: 'patient_test_1',
        encounterId: 'encounter_test_1',
        planId: 'plan1',
        createdAt: now,
        updatedAt: now,
        status: 'received',
        tests: const ['CBC'],
      ));
      final order = await db.getLabRequestsForPatientStream('patient_test_1').first;
      await db.recordLabResults(
        order: order.single.copyWith(testResults: {'CBC': 'Hb 6.8 g/dL'}),
        results: [testResult],
      );

      final saved = await db.getLabResultsForActionStream(order.single.id).first;
      expect(saved.length, 1);
      expect(saved.first.numericValue, 6.8);
      expect(saved.first.flag, LabResultFlag.criticalLow);
      expect(saved.first.isCritical, isTrue);
    });
  });
}
