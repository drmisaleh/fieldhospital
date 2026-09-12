import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/staff_credentials.dart';
import 'package:icrc_fieldhospital/data/services/badge_auth_client.dart';

/// Badge and PIN value types. The PIN rules here must agree with
/// `public._pin_problem()`; the server is the authority, this copy only lets
/// the form answer before the round trip.
void main() {
  group('PinPolicy', () {
    test('accepts 4 to 6 digits that are not a pattern', () {
      for (final pin in ['2580', '3691', '48261', '482915', '1357']) {
        expect(PinPolicy.validate(pin), isNull, reason: pin);
      }
    });

    test('rejects runs, repeats and wrong lengths', () {
      expect(PinPolicy.validate('1234'), contains('straight run'));
      expect(PinPolicy.validate('4321'), contains('straight run'));
      expect(PinPolicy.validate('345678'), contains('straight run'));
      expect(PinPolicy.validate('0000'), contains('repeated'));
      expect(PinPolicy.validate('999999'), contains('repeated'));
      expect(PinPolicy.validate('123'), contains('4 to 6 digits'));
      expect(PinPolicy.validate('1357913'), contains('4 to 6 digits'));
      expect(PinPolicy.validate('12a4'), contains('4 to 6 digits'));
      expect(PinPolicy.validate(null), contains('4 to 6 digits'));
    });
  });

  group('badge numbers', () {
    test('typed forms normalise to B-NNNN', () {
      expect(normalizeBadgeNo('B-0427'), 'B-0427');
      expect(normalizeBadgeNo('b427'), 'B-0427');
      expect(normalizeBadgeNo('B 0427'), 'B-0427');
      expect(normalizeBadgeNo('427'), 'B-0427');
      expect(normalizeBadgeNo('B-12345'), 'B-12345');
      expect(normalizeBadgeNo(''), isNull);
      expect(normalizeBadgeNo('BX12'), isNull);
    });
  });

  group('QR badge credential', () {
    const token = 'abcDEF123_-abcDEF123_-abcDEF123_-abcDEF123';

    test('round-trips through the QR payload', () {
      const c = QrBadgeCredential(badgeNo: 'B-0042', token: token);
      final parsed = QrBadgeCredential.tryParse(c.encode());
      expect(c.encode(), 'icrc-badge:1:B-0042:$token');
      expect(parsed?.badgeNo, 'B-0042');
      expect(parsed?.token, token);
      expect(parsed?.toRequest(), {'badgeToken': token});
    });

    test('tolerates the whitespace a barcode reader may add', () {
      expect(QrBadgeCredential.tryParse('  icrc-badge:1:B-0042:$token\n'), isNotNull);
    });

    test('refuses anything that is not a staff badge', () {
      expect(QrBadgeCredential.tryParse('https://example.org'), isNull);
      expect(QrBadgeCredential.tryParse('icrc-badge:2:B-0042:$token'), isNull);
      expect(QrBadgeCredential.tryParse('other:1:B-0042:$token'), isNull);
      expect(QrBadgeCredential.tryParse('icrc-badge:1:B-0042:short'), isNull);
      expect(QrBadgeCredential.tryParse('icrc-badge:1:B-0042:$token:extra'), isNull);
      expect(QrBadgeCredential.tryParse('icrc-badge:1:B-0042:bad token here padded out'), isNull);
    });

    test('an issued badge prints a payload that scans back to itself', () {
      final issued = IssuedBadge(
        badgeId: 'b1',
        badgeNo: 'B-0007',
        token: token,
        manualCode: 'ABCD2345',
        issuedAt: DateTime(2026, 9, 12),
        userId: 'u1',
      );
      final scanned = BadgeCredential.tryParseScan(issued.qrData);
      expect(scanned, isA<QrBadgeCredential>());
      expect((scanned! as QrBadgeCredential).token, token);
      expect(issued.formattedManualCode, 'ABCD-2345');
    });
  });

  group('manual badge credential', () {
    test('ignores case, dashes and spaces', () {
      final c = ManualBadgeCredential.tryParse('b 7', 'abcd-2345');
      expect(c?.badgeNo, 'B-0007');
      expect(c?.code, 'ABCD2345');
      expect(c?.toRequest(), {'badgeNo': 'B-0007', 'manualCode': 'ABCD2345'});
    });

    test('refuses characters the printed alphabet never uses', () {
      // 0, 1, I, L and O are left out because they are misread on a card.
      expect(ManualBadgeCredential.tryParse('B-0007', 'ABCD1234'), isNull);
      expect(ManualBadgeCredential.tryParse('B-0007', 'ABCDO234'), isNull);
      expect(ManualBadgeCredential.tryParse('B-0007', 'ABC'), isNull);
      expect(ManualBadgeCredential.tryParse('', 'ABCD2345'), isNull);
    });
  });

  group('failures', () {
    test('edge-function error bodies map to failures', () {
      final e = SupabaseBadgeAuthClient.failureFromDetails({
        'error': {
          'code': 'pin_incorrect',
          'message': 'Incorrect PIN.',
          'attemptsLeft': 2,
        },
      });
      expect(e.failure, BadgeAuthFailure.pinIncorrect);
      expect(e.attemptsLeft, 2);
      expect(e.message, 'Incorrect PIN. 2 attempts left.');

      final locked = SupabaseBadgeAuthClient.failureFromDetails({
        'error': {'code': 'locked', 'lockedUntil': '2026-09-12T10:15:00Z'},
      });
      expect(locked.failure, BadgeAuthFailure.locked);
      expect(locked.lockedUntil, isNotNull);
      expect(locked.message, contains('locked until'));

      expect(
        SupabaseBadgeAuthClient.failureFromDetails('<html>502</html>', status: 502).failure,
        BadgeAuthFailure.unknown,
      );
      expect(BadgeAuthFailure.fromCode('nonsense'), BadgeAuthFailure.unknown);
    });

    test('the last attempt is called out', () {
      expect(
        const BadgeAuthException(BadgeAuthFailure.pinIncorrect, attemptsLeft: 1).message,
        contains('1 attempt left before the badge locks'),
      );
    });
  });

  group('server payloads', () {
    test('credential status parses and defaults', () {
      expect(StaffCredentialStatus.fromMap(null).hasPin, isFalse);
      final s = StaffCredentialStatus.fromMap({
        'hasPin': true,
        'pinLength': 6,
        'mustChangePin': true,
        'badgeNo': 'B-0001',
        'badgeIssuedAt': '2026-09-12T08:00:00Z',
      });
      expect(s.hasPin, isTrue);
      expect(s.pinLength, 6);
      expect(s.mustChangePin, isTrue);
      expect(s.hasBadge, isTrue);
      expect(s.badgeIssuedAt, isNotNull);
    });

    test('identity initials skip titles and brackets', () {
      const who = BadgeIdentity(
        userId: 'u',
        badgeNo: 'B-0001',
        name: 'Dr. Sarah Carter (Admin)',
        role: 'admin',
      );
      expect(who.initials, 'SC');
    });
  });
}
