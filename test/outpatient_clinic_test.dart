import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/opd_quick_order.dart';
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';

void main() {
  group('OutpatientClinic Model Tests', () {
    final monWedClinic = OutpatientClinic(
      id: 'clinic_1',
      name: 'Cardiology Specialty Clinic',
      code: 'OPD-CARD',
      availableDays: [1, 3], // Monday (1) & Wednesday (3)
      startTime: '09:00',
      endTime: '13:00',
      attendingDoctor: 'Dr. Robert Chen',
      location: 'Room 204',
      createdAt: DateTime(2026, 1, 1),
    );

    test('formattedDays formats short day names correctly', () {
      expect(monWedClinic.formattedDays, equals('Mon, Wed'));
    });

    test('formattedHours displays time range', () {
      expect(monWedClinic.formattedHours, equals('09:00 - 13:00'));
    });

    test('operatesOn checks weekday alignment correctly', () {
      // 2026-07-27 is a Monday (1)
      final monday = DateTime(2026, 7, 27);
      // 2026-07-28 is a Tuesday (2)
      final tuesday = DateTime(2026, 7, 28);
      // 2026-07-29 is a Wednesday (3)
      final wednesday = DateTime(2026, 7, 29);

      expect(monWedClinic.operatesOn(monday), isTrue);
      expect(monWedClinic.operatesOn(tuesday), isFalse);
      expect(monWedClinic.operatesOn(wednesday), isTrue);
    });

    test('getNextAvailableDate snaps non-operating day to next operating day', () {
      // Tuesday 2026-07-28 -> next operating day is Wednesday 2026-07-29
      final tuesday = DateTime(2026, 7, 28, 10, 30);
      final nextDay = monWedClinic.getNextAvailableDate(tuesday);

      expect(nextDay.weekday, equals(DateTime.wednesday));
      expect(nextDay.year, equals(2026));
      expect(nextDay.month, equals(7));
      expect(nextDay.day, equals(29));
    });

    test('getNextAvailableDate returns same date if already an operating day', () {
      final monday = DateTime(2026, 7, 27, 9, 0);
      final sameDay = monWedClinic.getNextAvailableDate(monday);

      expect(sameDay, equals(monday));
    });
  });

  group('quick orders', () {
    final clinic = OutpatientClinic(
      id: 'clinic_1',
      name: 'General OPD',
      code: 'OPD-GEN',
      availableDays: const [1, 2],
      startTime: '08:00',
      endTime: '14:00',
      createdAt: DateTime.utc(2026, 1, 1),
      quickOrders: const [
        OpdQuickOrder(
          id: 'omeprazole-20',
          kind: OpdQuickOrderKind.medication,
          group: 'GI',
          label: 'Omeprazole 20 mg',
          drug: 'Omeprazole',
          dose: '20 mg',
          route: 'PO',
          frequency: 'QD',
          duration: '14 days',
        ),
        OpdQuickOrder(
          id: 'malaria-rdt',
          kind: OpdQuickOrderKind.laboratory,
          group: 'Labs',
          label: 'Malaria RDT',
          tests: ['Malaria RDT'],
        ),
      ],
    );

    test('none by default', () {
      expect(
        OutpatientClinic(
          id: 'c',
          name: 'n',
          code: 'c',
          availableDays: const [],
          startTime: '08:00',
          endTime: '14:00',
          createdAt: DateTime(2026),
        ).quickOrders,
        isEmpty,
      );
    });

    test('saved as quickOrders, which the service writes to quick_orders', () {
      final map = clinic.toMap();
      expect(map['quickOrders'], [
        for (final q in clinic.quickOrders) q.toMap(),
      ]);
      final back = OutpatientClinic.fromMap(map);
      expect(back.quickOrders.map((q) => q.id), ['omeprazole-20', 'malaria-rdt']);
      expect(back.quickOrders.first.dose, '20 mg');
      expect(back.quickOrders.last.tests, ['Malaria RDT']);
    });

    test('read from a row by either key, and leniently', () {
      final row = Map<String, dynamic>.from(clinic.toMap())
        ..remove('quickOrders')
        ..['quick_orders'] = [
          {'id': 'cbc', 'kind': 'laboratory', 'label': 'CBC', 'tests': ['CBC']},
          {'kind': 'unknown', 'label': 'skipped'},
        ];
      expect(OutpatientClinic.fromMap(row).quickOrders.single.id, 'cbc');
      final noKey = Map<String, dynamic>.from(clinic.toMap())..remove('quickOrders');
      expect(OutpatientClinic.fromMap(noKey).quickOrders, isEmpty);
    });

    test('copyWith replaces them, and keeps them otherwise', () {
      expect(clinic.copyWith(name: 'x').quickOrders.length, 2);
      expect(clinic.copyWith(quickOrders: const []).quickOrders, isEmpty);
    });
  });

  group('a daily limit', () {
    final clinic = OutpatientClinic(
      id: 'c1',
      name: 'Surgical OPD',
      code: 'SOPD',
      availableDays: const [1, 3], // Monday, Wednesday
      startTime: '08:30',
      endTime: '13:00',
      createdAt: DateTime(2026, 1, 1),
      dailyCapacity: 2,
    );
    final wed = DateTime(2026, 10, 7);
    ClinicalService visit(String id, DateTime at, {bool booked = false, bool cancelled = false, String clinicId = 'c1'}) =>
        ClinicalService(
          id: id,
          patientId: 'p$id',
          type: ServiceType.opd,
          timestamp: at,
          clinicId: clinicId,
          isAdmissionScheduled: booked,
          cancelledAt: cancelled ? at : null,
          cancelReason: cancelled ? 'Patient cancelled' : null,
        );

    test('counts the day\'s visits at this clinic; a cancelled one frees its place', () {
      final visits = [
        visit('1', wed.add(const Duration(hours: 9)), booked: true),
        visit('2', wed.add(const Duration(hours: 10))),
        visit('3', wed.add(const Duration(hours: 11)), booked: true, cancelled: true),
        visit('4', wed.add(const Duration(hours: 9)), clinicId: 'other'),
        visit('5', wed.add(const Duration(days: 5))),
      ];
      expect(clinic.visitsOn(wed, visits), 2);
      expect(clinic.isFullOn(wed, visits), isTrue);
      expect(clinic.copyWith(clearDailyCapacity: true).isFullOn(wed, visits), isFalse);
    });

    test('a checked-in booking counts on the day it was booked for', () {
      final arrived = ClinicalService(
        id: 'a',
        patientId: 'p',
        type: ServiceType.opd,
        timestamp: wed.add(const Duration(days: 1)),
        admissionDateTime: wed.add(const Duration(hours: 9)),
        clinicId: 'c1',
      );
      expect(clinic.visitsOn(wed, [arrived]), 1);
    });

    test('the next day with space skips full days and days it does not run', () {
      final full = [
        visit('1', wed.add(const Duration(hours: 9)), booked: true),
        visit('2', wed.add(const Duration(hours: 10)), booked: true),
      ];
      // Wednesday full; Thursday to Sunday closed; Monday 12 Oct, at opening.
      expect(clinic.nextDayWithSpace(wed, full), DateTime(2026, 10, 12, 8, 30));
      expect(clinic.nextDayWithSpace(wed, const []), DateTime(2026, 10, 7, 8, 30));
    });

    test('is kept, and cleared', () {
      final back = OutpatientClinic.fromMap(clinic.toMap());
      expect(back.dailyCapacity, 2);
      expect(OutpatientClinic.fromMap({...clinic.toMap(), 'dailyCapacity': null}).dailyCapacity, isNull);
      expect(OutpatientClinic.fromMap({...clinic.toMap()..remove('dailyCapacity'), 'daily_capacity': 30}).dailyCapacity, 30);
    });
  });
}
