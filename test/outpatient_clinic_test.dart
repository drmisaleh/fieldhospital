import 'package:flutter_test/flutter_test.dart';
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
}
