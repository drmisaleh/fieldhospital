import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/utils/app_datetime_utils.dart';

void main() {
  group('AppDateTimeUtils Tests', () {
    test('toUtcIso produces valid UTC ISO-8601 string ending with Z', () {
      final localDt = DateTime(2026, 8, 24, 15, 30, 0);
      final utcIso = AppDateTimeUtils.toUtcIso(localDt);
      expect(utcIso, isNotNull);
      expect(utcIso!.endsWith('Z'), isTrue);
    });

    test('parseToLocal parses UTC strings into local DateTime with isUtc false', () {
      const utcString = '2026-08-24T12:30:00.000Z';
      final localDt = AppDateTimeUtils.parseToLocal(utcString);
      expect(localDt, isNotNull);
      expect(localDt!.isUtc, isFalse);
    });

    test('parseToLocal handles offset strings', () {
      const offsetString = '2026-08-24T15:30:00.000+03:00';
      final localDt = AppDateTimeUtils.parseToLocal(offsetString);
      expect(localDt, isNotNull);
      expect(localDt!.isUtc, isFalse);
    });

    test('parseDateOnly parses YYYY-MM-DD cleanly without hour shifts', () {
      const dobStr = '1995-06-20';
      final dob = AppDateTimeUtils.parseDateOnly(dobStr);
      expect(dob, isNotNull);
      expect(dob!.year, 1995);
      expect(dob.month, 6);
      expect(dob.day, 20);
      expect(dob.hour, 0);
      expect(dob.minute, 0);
    });

    test('toDateOnlyIso produces exact YYYY-MM-DD string', () {
      final dt = DateTime(1995, 6, 20, 18, 45);
      final str = AppDateTimeUtils.toDateOnlyIso(dt);
      expect(str, '1995-06-20');
    });
  });
}
