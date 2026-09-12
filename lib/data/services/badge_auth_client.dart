import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/utils/app_datetime_utils.dart';
import '../models/staff_credentials.dart';
import 'auth_service.dart';

/// Talks to the `badge-auth` edge function, which resolves a scanned badge
/// and exchanges badge + PIN for a session. Callable while nobody is signed
/// in. See `docs/shared-device-auth-design.md`.
abstract class BadgeAuthClient {
  /// Whose badge this is. Throws [BadgeAuthException].
  Future<BadgeIdentity> resolve(
    BadgeCredential credential, {
    required String deviceId,
  });

  /// A session for the badge's owner, if [pin] is theirs. Pass the current
  /// session's [previousAccessToken] so the server can end it. Throws
  /// [BadgeAuthException].
  Future<BadgeSession> authenticate(
    BadgeCredential credential,
    String pin, {
    required String deviceId,
    String? previousAccessToken,
  });
}

class SupabaseBadgeAuthClient implements BadgeAuthClient {
  static const String functionName = 'badge-auth';

  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<BadgeIdentity> resolve(
    BadgeCredential credential, {
    required String deviceId,
  }) async {
    final data = await _invoke({
      'action': 'resolve',
      'deviceId': deviceId,
      ...credential.toRequest(),
    });
    return BadgeIdentity.fromMap(data);
  }

  @override
  Future<BadgeSession> authenticate(
    BadgeCredential credential,
    String pin, {
    required String deviceId,
    String? previousAccessToken,
  }) async {
    final data = await _invoke({
      'action': 'authenticate',
      'deviceId': deviceId,
      'pin': pin,
      'previousAccessToken': ?previousAccessToken,
      ...credential.toRequest(),
    });
    return BadgeSession.fromMap(data);
  }

  Future<Map<String, dynamic>> _invoke(Map<String, dynamic> body) async {
    try {
      final response = await _db.functions.invoke(functionName, body: body);
      final data = response.data;
      if (data is Map) return Map<String, dynamic>.from(data);
      throw BadgeAuthException(
        BadgeAuthFailure.unknown,
        detail: 'Unexpected response from $functionName: $data',
      );
    } on FunctionException catch (e) {
      throw failureFromDetails(e.details, status: e.status);
    } on BadgeAuthException {
      rethrow;
    } catch (e) {
      // Socket errors, timeouts, DNS: the request never reached the function.
      throw BadgeAuthException(BadgeAuthFailure.network, detail: e.toString());
    }
  }

  /// Maps the function's `{error: {code, message, attemptsLeft, lockedUntil}}`
  /// body onto a [BadgeAuthException].
  static BadgeAuthException failureFromDetails(Object? details, {int? status}) {
    if (details is Map && details['error'] is Map) {
      final err = Map<String, dynamic>.from(details['error'] as Map);
      return BadgeAuthException(
        BadgeAuthFailure.fromCode(err['code'] as String?),
        attemptsLeft: (err['attemptsLeft'] as num?)?.toInt(),
        lockedUntil: AppDateTimeUtils.parseToLocal(err['lockedUntil']),
        detail: err['message'] as String?,
      );
    }
    return BadgeAuthException(
      BadgeAuthFailure.unknown,
      detail: '$functionName returned status $status',
    );
  }
}

/// Offline client backed by [MockAuthService]'s in-memory badges and PINs,
/// applying the same lockout rule as the database.
class MockBadgeAuthClient implements BadgeAuthClient {
  final MockAuthService auth;

  /// Simulated round trip, so tests can observe the in-flight stages.
  final Duration latency;

  /// Every previousAccessToken sent, so tests can check the outgoing session
  /// was handed over for revocation.
  final List<String?> previousTokensSeen = [];

  MockBadgeAuthClient(this.auth, {this.latency = Duration.zero});

  Future<void> _wait() async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
  }

  @override
  Future<BadgeIdentity> resolve(
    BadgeCredential credential, {
    required String deviceId,
  }) async {
    await _wait();
    return auth.resolveBadge(credential);
  }

  @override
  Future<BadgeSession> authenticate(
    BadgeCredential credential,
    String pin, {
    required String deviceId,
    String? previousAccessToken,
  }) async {
    await _wait();
    previousTokensSeen.add(previousAccessToken);
    return auth.verifyBadgePin(credential, pin);
  }
}
