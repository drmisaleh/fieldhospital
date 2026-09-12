import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/staff_credentials.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';

/// The offline stand-in has to fail the same ways the database does, or
/// the switch-user tests built on it prove nothing.
void main() {
  late MockAuthService auth;

  setUp(() => auth = MockAuthService()); // signed in as the admin

  test('issuing, resolving and verifying a badge', () async {
    final badge = await auth.issueBadge('nurse1');
    auth.mockCredentials['nurse1'] = MockStaffCredential(pin: '2580');

    final who = auth.resolveBadge(badge.credential);
    expect(who.name, 'Nurse Clara Barton');
    expect(who.pinLength, 4);

    final session = auth.verifyBadgePin(badge.credential, '2580');
    expect(session.userId, 'nurse1');
    expect(session.mustChangePin, isFalse);

    final manual = ManualBadgeCredential.tryParse(badge.badgeNo, badge.manualCode)!;
    expect(auth.resolveBadge(manual).userId, 'nurse1');
  });

  test('five wrong PINs lock the badge, even for the right PIN', () async {
    final badge = await auth.issueBadge('nurse1');
    auth.mockCredentials['nurse1'] = MockStaffCredential(pin: '2580');

    for (var left = 4; left >= 1; left--) {
      expect(
        () => auth.verifyBadgePin(badge.credential, '1111'),
        throwsA(isA<BadgeAuthException>()
            .having((e) => e.failure, 'failure', BadgeAuthFailure.pinIncorrect)
            .having((e) => e.attemptsLeft, 'attemptsLeft', left)),
      );
    }
    expect(
      () => auth.verifyBadgePin(badge.credential, '1111'),
      throwsA(isA<BadgeAuthException>()
          .having((e) => e.failure, 'failure', BadgeAuthFailure.locked)),
    );
    expect(
      () => auth.verifyBadgePin(badge.credential, '2580'),
      throwsA(isA<BadgeAuthException>()
          .having((e) => e.failure, 'failure', BadgeAuthFailure.locked)),
    );

    await auth.unlockStaffPin('nurse1');
    expect(auth.verifyBadgePin(badge.credential, '2580').userId, 'nurse1');
  });

  test('reissuing revokes the old card; revoking needs a reason', () async {
    final first = await auth.issueBadge('nurse1');
    final second = await auth.issueBadge('nurse1');
    expect(
      () => auth.resolveBadge(first.credential),
      throwsA(isA<BadgeAuthException>()
          .having((e) => e.failure, 'failure', BadgeAuthFailure.badgeRevoked)),
    );
    expect(auth.resolveBadge(second.credential).userId, 'nurse1');

    expect(() => auth.revokeBadge(second.badgeId, ' '), throwsException);
    await auth.revokeBadge(second.badgeId, 'Lost');
    expect(
      () => auth.resolveBadge(second.credential),
      throwsA(isA<BadgeAuthException>()
          .having((e) => e.failure, 'failure', BadgeAuthFailure.badgeRevoked)),
    );
  });

  test('a temporary PIN signs in once and asks to be replaced', () async {
    final badge = await auth.issueBadge('nurse1');
    final temp = await auth.resetStaffPin('nurse1');
    expect(temp, matches(RegExp(r'^\d{6}$')));
    expect(PinPolicy.validate(temp), isNull);

    final session = auth.verifyBadgePin(badge.credential, temp);
    expect(session.mustChangePin, isTrue);

    await auth.adoptSession(session);
    await auth.setMyPin(newPin: '4826'); // no current PIN needed
    final status = await auth.getMyCredentialStatus();
    expect(status.mustChangePin, isFalse);
    expect(status.badgeNo, badge.badgeNo);
  });

  test('changing a PIN needs the current one', () async {
    auth.switchRole('nurse');
    await auth.setMyPin(newPin: '2580');
    expect(() => auth.setMyPin(currentPin: '0000', newPin: '3691'), throwsException);
    expect(() => auth.setMyPin(currentPin: '2580', newPin: '1234'), throwsException);
    await auth.setMyPin(currentPin: '2580', newPin: '3691');
  });

  test('only staff managers administer badges', () async {
    auth.switchRole('nurse');
    expect(() => auth.issueBadge('doctor1'), throwsException);
    expect(() => auth.resetStaffPin('doctor1'), throwsException);
    expect(() => auth.getStaffCredentialOverview(), throwsException);
  });

  test('a badge without a PIN, or for a disabled account, is refused', () async {
    final badge = await auth.issueBadge('doctor1');
    expect(
      () => auth.verifyBadgePin(badge.credential, '2580'),
      throwsA(isA<BadgeAuthException>()
          .having((e) => e.failure, 'failure', BadgeAuthFailure.pinNotSet)),
    );
    expect(() => auth.issueBadge('tech2'), throwsException); // disabled
  });
}
