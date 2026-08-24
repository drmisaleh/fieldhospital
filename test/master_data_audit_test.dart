import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/master_data_audit_event.dart';
import 'package:icrc_fieldhospital/data/models/ward.dart';
import 'package:icrc_fieldhospital/data/models/operation_theater.dart';
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';

void main() {
  group('MasterDataAuditEvent & Lifecycle Tests', () {
    test('Ward serialization handles isActive and history audit events', () {
      final now = DateTime.now();
      final ward = Ward(
        id: 'ward_test',
        name: 'Trauma Unit',
        code: 'TU',
        capacity: 10,
        isActive: true,
        createdAt: now,
        history: [
          MasterDataAuditEvent(
            eventId: 'evt_1',
            timestamp: now,
            userId: 'usr_1',
            userName: 'Dr. Jane',
            action: 'create',
            reason: 'Initial setup',
          ),
          MasterDataAuditEvent(
            eventId: 'evt_2',
            timestamp: now.add(const Duration(hours: 1)),
            userId: 'usr_2',
            userName: 'Admin Bob',
            action: 'update',
            reason: 'Expanded capacity',
            changes: {
              'capacity': {'from': 8, 'to': 10},
            },
          ),
        ],
      );

      final map = ward.toMap();
      expect(map['isActive'], isTrue);
      expect((map['history'] as List).length, equals(2));

      final restored = Ward.fromMap(map);
      expect(restored.id, equals('ward_test'));
      expect(restored.name, equals('Trauma Unit'));
      expect(restored.isActive, isTrue);
      expect(restored.history.length, equals(2));
      expect(restored.history.first.action, equals('create'));
      expect(restored.history.last.action, equals('update'));
      expect(restored.history.last.changes?['capacity']?['to'], equals(10));
    });

    test('OperationTheater serialization handles isActive and history audit events', () {
      final now = DateTime.now();
      final ot = OperationTheater(
        id: 'ot_test',
        name: 'OT Suite 3',
        code: 'OT-3',
        isActive: false,
        createdAt: now,
        history: [
          MasterDataAuditEvent(
            eventId: 'evt_ot_1',
            timestamp: now,
            userId: 'usr_1',
            userName: 'Admin',
            action: 'archive',
            reason: 'Sanitization and sterilization overhaul',
          ),
        ],
      );

      final map = ot.toMap();
      expect(map['isActive'], isFalse);

      final restored = OperationTheater.fromMap(map);
      expect(restored.isActive, isFalse);
      expect(restored.history.length, equals(1));
      expect(restored.history.first.action, equals('archive'));
      expect(restored.history.first.reason, equals('Sanitization and sterilization overhaul'));
    });

    test('OutpatientClinic serialization handles history audit events', () {
      final now = DateTime.now();
      final clinic = OutpatientClinic(
        id: 'clinic_test',
        name: 'Pediatric Subspecialty Clinic',
        code: 'OPD-PED-SUB',
        availableDays: [1, 3, 5],
        startTime: '08:30',
        endTime: '12:30',
        isActive: true,
        createdAt: now,
        history: [
          MasterDataAuditEvent(
            eventId: 'evt_c1',
            timestamp: now,
            userId: 'usr_lead',
            userName: 'Lead Nurse',
            action: 'create',
            reason: 'New OPD clinic added',
          ),
        ],
      );

      final map = clinic.toMap();
      expect(map['isActive'], isTrue);

      final restored = OutpatientClinic.fromMap(map);
      expect(restored.name, equals('Pediatric Subspecialty Clinic'));
      expect(restored.history.length, equals(1));
      expect(restored.history.first.userName, equals('Lead Nurse'));
    });
  });
}
