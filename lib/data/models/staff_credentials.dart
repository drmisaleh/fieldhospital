import '../../app/utils/app_datetime_utils.dart';

/// Value types for signing in on a shared ward device with a printed staff
/// badge and a personal PIN. See `docs/shared-device-auth-design.md`.

/// The rules a PIN must meet.
///
/// Mirrors `public._pin_problem()` in SQL, which is the authority; this copy
/// exists so the form can say what is wrong before the round trip.
class PinPolicy {
  static const int minLength = 4;
  static const int maxLength = 6;

  static final RegExp _digits = RegExp(r'^[0-9]{4,6}$');
  static final RegExp _repeated = RegExp(r'^(.)\1+$');

  /// Null when [pin] is acceptable, otherwise why it is not.
  static String? validate(String? pin) {
    if (pin == null || !_digits.hasMatch(pin)) {
      return 'A PIN is $minLength to $maxLength digits.';
    }
    if (_repeated.hasMatch(pin)) {
      return 'A PIN cannot be one digit repeated.';
    }
    if ('0123456789'.contains(pin) || '9876543210'.contains(pin)) {
      return 'A PIN cannot be a straight run of digits.';
    }
    return null;
  }
}

/// Something that proves possession of a badge: either what its QR code
/// holds, or its printed number and backup code typed by hand.
sealed class BadgeCredential {
  const BadgeCredential();

  String get badgeNo;

  /// The body fields the badge-auth edge function expects.
  Map<String, dynamic> toRequest();

  /// Parses what a camera or a keyboard-wedge barcode reader delivered.
  /// Null when it is not a staff badge.
  static BadgeCredential? tryParseScan(String raw) =>
      QrBadgeCredential.tryParse(raw);
}

/// Normalises a typed badge number: `b427`, `B 0427` and `0427` all become
/// `B-0427`. Null when there is no number in it.
String? normalizeBadgeNo(String input) {
  final cleaned = input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  final digits = cleaned.startsWith('B') ? cleaned.substring(1) : cleaned;
  if (digits.isEmpty || digits.length > 8 || !RegExp(r'^\d+$').hasMatch(digits)) {
    return null;
  }
  return 'B-${digits.padLeft(4, '0')}';
}

/// The contents of a badge's QR code: `icrc-badge:1:<badge no>:<token>`.
///
/// The token is 32 random bytes, base64url-encoded. The server keeps only its
/// hash, so a badge is useless without the card itself.
class QrBadgeCredential extends BadgeCredential {
  static const String scheme = 'icrc-badge';
  static const int version = 1;

  static final RegExp _token = RegExp(r'^[A-Za-z0-9_-]{20,128}$');

  @override
  final String badgeNo;
  final String token;

  const QrBadgeCredential({required this.badgeNo, required this.token});

  String encode() => '$scheme:$version:$badgeNo:$token';

  static QrBadgeCredential? tryParse(String raw) {
    final parts = raw.trim().split(':');
    if (parts.length != 4) return null;
    if (parts[0] != scheme || parts[1] != '$version') return null;
    final badgeNo = normalizeBadgeNo(parts[2]);
    if (badgeNo == null || !_token.hasMatch(parts[3])) return null;
    return QrBadgeCredential(badgeNo: badgeNo, token: parts[3]);
  }

  @override
  Map<String, dynamic> toRequest() => {'badgeToken': token};
}

/// A badge's printed number and 8-character backup code, for when the camera
/// cannot read the QR.
class ManualBadgeCredential extends BadgeCredential {
  /// No 0/O or 1/I/L: the code is read off a card and typed by hand. Must
  /// match the alphabet in `issue_badge()`.
  static const String alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  static const int codeLength = 8;

  @override
  final String badgeNo;
  final String code;

  const ManualBadgeCredential._(this.badgeNo, this.code);

  /// Null unless both parts look right. Dashes, spaces and case are ignored.
  static ManualBadgeCredential? tryParse(String badgeNo, String code) {
    final no = normalizeBadgeNo(badgeNo);
    final normalized = normalizeCode(code);
    if (no == null || normalized == null) return null;
    return ManualBadgeCredential._(no, normalized);
  }

  static String? normalizeCode(String code) {
    final cleaned = code.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (cleaned.length != codeLength) return null;
    for (final ch in cleaned.split('')) {
      if (!alphabet.contains(ch)) return null;
    }
    return cleaned;
  }

  @override
  Map<String, dynamic> toRequest() => {'badgeNo': badgeNo, 'manualCode': code};
}

/// `ABCD2345` -> `ABCD-2345`, the way it is printed.
String formatManualCode(String code) => code.length == 8
    ? '${code.substring(0, 4)}-${code.substring(4)}'
    : code;

/// Who a scanned badge belongs to, shown so the person can confirm it is
/// them before typing a PIN.
class BadgeIdentity {
  final String userId;
  final String badgeNo;
  final String name;
  final String role;
  final String? roleName;
  final String? photoUrl;
  final bool hasPin;
  final int? pinLength;
  final bool mustChangePin;
  final DateTime? lockedUntil;

  const BadgeIdentity({
    required this.userId,
    required this.badgeNo,
    required this.name,
    required this.role,
    this.roleName,
    this.photoUrl,
    this.hasPin = true,
    this.pinLength,
    this.mustChangePin = false,
    this.lockedUntil,
  });

  String get displayRole => roleName ?? role;

  bool get isLocked => lockedUntil != null && lockedUntil!.isAfter(DateTime.now());

  String get initials {
    final words = name
        .replaceAll(RegExp(r'\(.*?\)'), '')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && !w.endsWith('.'))
        .toList();
    if (words.isEmpty) return '?';
    final first = words.first[0];
    final last = words.length > 1 ? words.last[0] : '';
    return (first + last).toUpperCase();
  }

  factory BadgeIdentity.fromMap(Map<String, dynamic> map) => BadgeIdentity(
        userId: map['userId'] as String,
        badgeNo: (map['badgeNo'] as String?) ?? '',
        name: (map['name'] as String?) ?? 'Staff member',
        role: (map['role'] as String?) ?? '',
        roleName: map['roleName'] as String?,
        photoUrl: map['photoUrl'] as String?,
        hasPin: map['hasPin'] != false,
        pinLength: (map['pinLength'] as num?)?.toInt(),
        mustChangePin: map['mustChangePin'] == true,
        lockedUntil: AppDateTimeUtils.parseToLocal(map['lockedUntil']),
      );
}

/// A session minted by the badge-auth edge function for the badge's owner.
class BadgeSession {
  final String accessToken;
  final String refreshToken;
  final String userId;
  final String badgeNo;
  final bool mustChangePin;

  const BadgeSession({
    required this.accessToken,
    required this.refreshToken,
    required this.userId,
    required this.badgeNo,
    this.mustChangePin = false,
  });

  factory BadgeSession.fromMap(Map<String, dynamic> map) => BadgeSession(
        accessToken: map['accessToken'] as String,
        refreshToken: map['refreshToken'] as String,
        userId: map['userId'] as String,
        badgeNo: (map['badgeNo'] as String?) ?? '',
        mustChangePin: map['mustChangePin'] == true,
      );
}

/// Why a badge sign-in failed. Codes match the edge function's `error.code`.
enum BadgeAuthFailure {
  badgeUnknown('badge_unknown'),
  badgeRevoked('badge_revoked'),
  accountDisabled('account_disabled'),
  pinIncorrect('pin_incorrect'),
  pinNotSet('pin_not_set'),
  locked('locked'),
  rateLimited('rate_limited'),
  network('network'),
  unknown('unknown');

  final String code;
  const BadgeAuthFailure(this.code);

  static BadgeAuthFailure fromCode(String? code) =>
      values.firstWhere((f) => f.code == code, orElse: () => unknown);
}

class BadgeAuthException implements Exception {
  final BadgeAuthFailure failure;
  final int? attemptsLeft;
  final DateTime? lockedUntil;

  /// Server-side detail for [BadgeAuthFailure.unknown], kept for logs.
  final String? detail;

  const BadgeAuthException(
    this.failure, {
    this.attemptsLeft,
    this.lockedUntil,
    this.detail,
  });

  /// What to show the person holding the tablet.
  String get message {
    switch (failure) {
      case BadgeAuthFailure.badgeUnknown:
        return 'This badge is not recognised.';
      case BadgeAuthFailure.badgeRevoked:
        return 'This badge has been revoked. Ask an administrator for a new one.';
      case BadgeAuthFailure.accountDisabled:
        return 'This staff account is disabled.';
      case BadgeAuthFailure.pinIncorrect:
        final left = attemptsLeft;
        if (left == null) return 'Incorrect PIN.';
        return left == 1
            ? 'Incorrect PIN. 1 attempt left before the badge locks.'
            : 'Incorrect PIN. $left attempts left.';
      case BadgeAuthFailure.pinNotSet:
        return 'No PIN is set for this badge. Sign in with your password once '
            'and set a PIN from your profile.';
      case BadgeAuthFailure.locked:
        final until = lockedUntil;
        if (until == null) return 'Too many incorrect PINs. This badge is locked.';
        final hh = until.hour.toString().padLeft(2, '0');
        final mm = until.minute.toString().padLeft(2, '0');
        return 'Too many incorrect PINs. This badge is locked until $hh:$mm, '
            'or until an administrator unlocks it.';
      case BadgeAuthFailure.rateLimited:
        return 'Too many attempts. Wait a minute and try again.';
      case BadgeAuthFailure.network:
        return 'No connection to the server. The current user stays signed in.';
      case BadgeAuthFailure.unknown:
        return 'Badge sign-in failed. Try again.';
    }
  }

  @override
  String toString() => 'BadgeAuthException(${failure.code}${detail == null ? '' : ': $detail'})';
}

/// The signed-in user's own badge and PIN state.
class StaffCredentialStatus {
  final bool hasPin;
  final int? pinLength;
  final bool mustChangePin;
  final DateTime? lockedUntil;
  final String? badgeId;
  final String? badgeNo;
  final DateTime? badgeIssuedAt;

  const StaffCredentialStatus({
    this.hasPin = false,
    this.pinLength,
    this.mustChangePin = false,
    this.lockedUntil,
    this.badgeId,
    this.badgeNo,
    this.badgeIssuedAt,
  });

  static const StaffCredentialStatus none = StaffCredentialStatus();

  bool get hasBadge => badgeNo != null;

  factory StaffCredentialStatus.fromMap(Map<String, dynamic>? map) {
    if (map == null) return none;
    return StaffCredentialStatus(
      hasPin: map['hasPin'] == true,
      pinLength: (map['pinLength'] as num?)?.toInt(),
      mustChangePin: map['mustChangePin'] == true,
      lockedUntil: AppDateTimeUtils.parseToLocal(map['lockedUntil']),
      badgeId: map['badgeId'] as String?,
      badgeNo: map['badgeNo'] as String?,
      badgeIssuedAt: AppDateTimeUtils.parseToLocal(map['badgeIssuedAt']),
    );
  }
}

/// One row of the admin directory's badge and PIN column.
class StaffCredentialSummary {
  final String userId;
  final bool hasPin;
  final bool mustChangePin;
  final DateTime? lockedUntil;
  final int failedAttempts;
  final DateTime? lastSuccessAt;
  final String? badgeId;
  final String? badgeNo;
  final DateTime? badgeIssuedAt;

  const StaffCredentialSummary({
    required this.userId,
    this.hasPin = false,
    this.mustChangePin = false,
    this.lockedUntil,
    this.failedAttempts = 0,
    this.lastSuccessAt,
    this.badgeId,
    this.badgeNo,
    this.badgeIssuedAt,
  });

  bool get hasBadge => badgeId != null;
  bool get isLocked => lockedUntil != null && lockedUntil!.isAfter(DateTime.now());

  factory StaffCredentialSummary.fromMap(Map<String, dynamic> map) =>
      StaffCredentialSummary(
        userId: map['userId'] as String,
        hasPin: map['hasPin'] == true,
        mustChangePin: map['mustChangePin'] == true,
        lockedUntil: AppDateTimeUtils.parseToLocal(map['lockedUntil']),
        failedAttempts: (map['failedAttempts'] as num?)?.toInt() ?? 0,
        lastSuccessAt: AppDateTimeUtils.parseToLocal(map['lastSuccessAt']),
        badgeId: map['badgeId'] as String?,
        badgeNo: map['badgeNo'] as String?,
        badgeIssuedAt: AppDateTimeUtils.parseToLocal(map['badgeIssuedAt']),
      );
}

/// A freshly issued badge, with the secrets that exist only until it is
/// printed. The server keeps hashes; lose this and the badge must be reissued.
class IssuedBadge {
  final String badgeId;
  final String badgeNo;
  final String token;
  final String manualCode;
  final DateTime issuedAt;
  final String userId;

  const IssuedBadge({
    required this.badgeId,
    required this.badgeNo,
    required this.token,
    required this.manualCode,
    required this.issuedAt,
    required this.userId,
  });

  QrBadgeCredential get credential =>
      QrBadgeCredential(badgeNo: badgeNo, token: token);

  String get qrData => credential.encode();

  String get formattedManualCode => formatManualCode(manualCode);

  factory IssuedBadge.fromMap(Map<String, dynamic> map) => IssuedBadge(
        badgeId: map['badgeId'] as String,
        badgeNo: map['badgeNo'] as String,
        token: map['token'] as String,
        manualCode: map['manualCode'] as String,
        issuedAt: AppDateTimeUtils.parseToLocal(map['issuedAt']) ?? DateTime.now(),
        userId: map['userId'] as String,
      );
}

/// A second person's badge-and-PIN check on this device, without signing
/// them in (attest_witness, 20261217200000). Good once, for one order and
/// the nurse who asked, for ten minutes; the database takes the witness
/// from it and from nowhere else.
class WitnessAttestation {
  final String id;
  final String witnessId;
  final String name;
  final String? roleName;
  final String? badgeNo;
  final DateTime? expiresAt;

  const WitnessAttestation({
    required this.id,
    required this.witnessId,
    required this.name,
    this.roleName,
    this.badgeNo,
    this.expiresAt,
  });

  /// "Hana Saleh · Nurse".
  String get display => roleName == null || roleName!.isEmpty ? name : '$name · $roleName';

  factory WitnessAttestation.fromMap(Map<String, dynamic> map) => WitnessAttestation(
        id: map['attestationId'] as String,
        witnessId: map['witnessId'] as String,
        name: (map['name'] as String?) ?? 'Staff member',
        roleName: map['roleName'] as String?,
        badgeNo: map['badgeNo'] as String?,
        expiresAt: AppDateTimeUtils.parseToLocal(map['expiresAt']),
      );
}

/// What attest_witness answered: an attestation, or why there is none.
class WitnessCheckResult {
  final String status;
  final WitnessAttestation? attestation;
  final int? attemptsLeft;
  final DateTime? lockedUntil;
  final String? name;

  const WitnessCheckResult(this.status, {this.attestation, this.attemptsLeft, this.lockedUntil, this.name});

  bool get ok => status == 'ok' && attestation != null;

  factory WitnessCheckResult.fromMap(Map<String, dynamic> map) {
    final status = (map['status'] as String?) ?? 'error';
    return WitnessCheckResult(
      status,
      attestation: status == 'ok' ? WitnessAttestation.fromMap(map) : null,
      attemptsLeft: (map['attemptsLeft'] as num?)?.toInt(),
      lockedUntil: AppDateTimeUtils.parseToLocal(map['lockedUntil']),
      name: map['name'] as String?,
    );
  }

  /// In words, for the person at the bedside.
  String get message => switch (status) {
        'ok' => 'Witnessed by ${attestation!.display}.',
        'badge_unknown' => 'That badge is not recognised.',
        'badge_revoked' => 'That badge has been revoked. Ask them for their new one.',
        'account_disabled' => 'That account is disabled.',
        'rate_limited' => 'Too many attempts. Wait a minute and try again.',
        'pin_not_set' => 'They have not set a badge PIN yet; they set it on their own profile.',
        'locked' => lockedUntil == null
            ? 'Their PIN is locked.'
            : 'Their PIN is locked until ${lockedUntil!.hour.toString().padLeft(2, '0')}:'
                '${lockedUntil!.minute.toString().padLeft(2, '0')}.',
        'pin_incorrect' => attemptsLeft == null
            ? 'That PIN is not right.'
            : 'That PIN is not right - $attemptsLeft '
                '${attemptsLeft == 1 ? 'attempt' : 'attempts'} left before it locks.',
        'same_person' => 'That is your own badge. The witness must be someone else.',
        'not_permitted' => '${name ?? 'They'} may not give medication, so cannot witness it.',
        _ => 'The witness could not be checked.',
      };
}
