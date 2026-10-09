// A number typed with a decimal comma is read, not dropped: "39,8" on a
// French- or Arabic-region keyboard was saved as no temperature at all.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/utils/clinical_number.dart';
import 'package:icrc_fieldhospital/data/models/app_notification.dart';

void main() {
  group('ClinicalNumber', () {
    test('reads a decimal comma as well as a point', () {
      expect(ClinicalNumber.parse('39,8'), 39.8);
      expect(ClinicalNumber.parse(' 39.8 '), 39.8);
      expect(ClinicalNumber.parse('12,5'), 12.5);
      expect(ClinicalNumber.parse('120'), 120);
    });

    test('an empty field is no value; anything else unreadable is null', () {
      expect(ClinicalNumber.parse(''), isNull);
      expect(ClinicalNumber.parse('   '), isNull);
      expect(ClinicalNumber.parse('39,8,1'), isNull);
      expect(ClinicalNumber.parse('1,000.5'), isNull, reason: 'both separators: ambiguous');
      expect(ClinicalNumber.parse('high'), isNull);
    });

    test('a whole-number field takes "92" and "92,0", never 92.5', () {
      expect(ClinicalNumber.parseWhole('92'), 92);
      expect(ClinicalNumber.parseWhole('92,0'), 92);
      expect(ClinicalNumber.parseWhole('92,5'), isNull);
    });

    test('names the fields that hold something that is not a number', () {
      final bad = ClinicalNumber.unreadable(
        wholes: {'Heart rate': '88', 'SpO2': '92,5'},
        decimals: {'Temperature': '39,8', 'Weight': 'twelve', 'Height': ''},
      );
      expect(bad, ['Weight', 'SpO2']);
      expect(ClinicalNumber.unreadableMessage(bad), contains('Not a number: Weight, SpO2'));
      expect(ClinicalNumber.unreadable(decimals: {'Temperature': '39,8'}), isEmpty);
    });
  });

  // Every critical alert is answered with what will be done
  // (20261225400000), not only a laboratory result.
  test('every critical alert asks what will be done about it', () {
    AppNotification alert(String source, NotificationSeverity severity) => AppNotification(
          id: 'n',
          recipientId: 'u',
          category: 'critical_vital',
          severity: severity,
          title: 'Critical observation',
          sourceTable: source,
          createdAt: DateTime(2026, 10, 9),
        );
    expect(alert('vitals', NotificationSeverity.critical).needsActionNote, isTrue);
    expect(alert('actions', NotificationSeverity.critical).needsActionNote, isTrue);
    expect(alert('lab_results', NotificationSeverity.critical).needsActionNote, isTrue);
    expect(alert('vitals', NotificationSeverity.warning).needsActionNote, isFalse);
  });
}
