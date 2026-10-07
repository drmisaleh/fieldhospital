import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';

/// Counts what reaches the database, which is the whole point of the cache.
///
/// The ids here are uuids because `profiles.id` is one. The controller
/// refuses to look up anything that is not uuid-shaped — a display name
/// reaching the server as `id = eq.Clinician` is a syntax error, and the
/// retry that follows never stops — so a fixture id like 'u-known' would
/// never be asked about at all.
class _CountingAuthService extends MockAuthService {
  int allUsersCalls = 0;
  int byIdCalls = 0;

  /// What the profiles table holds. A test adds to it to stand for a profile
  /// arriving after someone has already asked for it.
  final List<UserProfile> profiles = [
    UserProfile(
      uid: '11111111-1111-4111-8111-111111111111',
      name: 'Dr. Known',
      email: 'known@example.invalid',
      role: 'doctor',
      roleDisplayName: 'Doctor',
    ),
  ];

  final StreamController<List<UserProfile>> _feed =
      StreamController<List<UserProfile>>.broadcast();

  /// Stands in for the realtime feed announcing a change.
  void pushFeed() => _feed.add(List<UserProfile>.from(profiles));

  /// Stands in for the link dropping under the feed.
  void breakFeed() => _feed.addError(StateError('realtime feed lost'));

  /// An emission that does not carry the whole table.
  ///
  /// The Supabase stream sends every row each time, so in practice absorbing
  /// an emission is itself a re-sync. This is here to hold the controller to
  /// the weaker promise, so that the reconnect path is covered on its own
  /// rather than by a side effect of that.
  void pushFeedRows(List<UserProfile> rows) => _feed.add(rows);

  @override
  Future<List<UserProfile>> getAllUsers() async {
    allUsersCalls++;
    return List<UserProfile>.from(profiles);
  }

  @override
  Stream<List<UserProfile>> watchAllUsers() => _feed.stream;

  @override
  Future<UserProfile?> getUserById(String uid) async {
    byIdCalls++;
    return profiles.firstWhereOrNull((u) => u.uid == uid);
  }
}

/// Lets the fire-and-forget lookup inside getUserName finish.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _CountingAuthService service;
  late AuthController auth;

  setUp(() {
    service = _CountingAuthService();
    auth = Get.put(AuthController(AuthRepository(service)));
  });

  tearDown(Get.reset);

  group('an id the staff list does not contain', () {
    test('is asked for once, however many times it is rendered', () async {
      await _settle();
      final before = service.byIdCalls;

      // A chart rebuilding: the same absent author, over and over.
      for (var i = 0; i < 50; i++) {
        auth.getUserName('22222222-2222-4222-8222-222222222222');
        await _settle();
      }

      expect(
        service.byIdCalls - before,
        1,
        reason:
            'a missing id should be looked up once and remembered, not '
            'fetched again on every rebuild',
      );
    });

    test('never re-reads the whole profiles table', () async {
      await _settle();
      final before = service.allUsersCalls;

      for (var i = 0; i < 20; i++) {
        auth.getUserName('22222222-2222-4222-8222-222222222222');
        await _settle();
      }

      expect(
        service.allUsersCalls,
        before,
        reason:
            'a cache miss used to refresh every profile in the '
            'hospital, which is what put a request on the wire for every '
            'tab a clinician selected',
      );
    });

    test('says the user is unknown, never shows the raw id', () async {
      // While it is looked up it says so; once the server has no such
      // profile, it says the user is unknown.
      expect(
        auth.getUserName('22222222-2222-4222-8222-222222222222'),
        AuthController.resolvingUserName,
      );
      await _settle();
      expect(
        auth.getUserName('22222222-2222-4222-8222-222222222222'),
        AuthController.unknownUserName,
      );
    });
  });

  group('the staff list', () {
    test('resolves a name it already holds without asking again', () async {
      service.pushFeed();
      await _settle();

      final before = service.byIdCalls;
      expect(
        auth.getUserName('11111111-1111-4111-8111-111111111111'),
        'Dr. Known',
      );
      await _settle();

      expect(
        service.byIdCalls,
        before,
        reason: 'a cached profile should cost nothing',
      );
    });

    test('takes back a negative answer when the profile turns up', () async {
      auth.getUserName('33333333-3333-4333-8333-333333333333');
      await _settle();
      expect(
        auth.getUserName('33333333-3333-4333-8333-333333333333'),
        AuthController.unknownUserName,
      );
      await _settle();
      final afterFirstMiss = service.byIdCalls;

      // The clinician is registered while the chart is open.
      service.profiles.add(
        UserProfile(
          uid: '33333333-3333-4333-8333-333333333333',
          name: 'Dr. Late',
          email: 'late@example.invalid',
          role: 'doctor',
          roleDisplayName: 'Doctor',
        ),
      );
      service.pushFeed();
      await _settle();

      expect(
        auth.getUserName('33333333-3333-4333-8333-333333333333'),
        'Dr. Late',
      );
      await _settle();
      expect(
        service.byIdCalls,
        afterFirstMiss,
        reason:
            'the feed already carried the profile, so nothing needed '
            'to be fetched to resolve the name',
      );
    });
  });

  group('when the feed drops', () {
    test('says the staff list is unavailable', () async {
      service.pushFeed();
      await _settle();
      expect(auth.usersError.value, isNull);

      service.breakFeed();
      await _settle();

      expect(
        auth.usersError.value,
        isNotNull,
        reason:
            'a silent failure here leaves every name on every chart '
            'showing a raw id with nothing to explain why',
      );
    });

    test('still resolves an id it has never seen', () async {
      service.pushFeed();
      await _settle();
      service.breakFeed();
      await _settle();

      service.profiles.add(
        UserProfile(
          uid: '44444444-4444-4444-8444-444444444444',
          name: 'Dr. Offline',
          email: 'offline@example.invalid',
          role: 'doctor',
          roleDisplayName: 'Doctor',
        ),
      );

      expect(
        auth.getUserName('44444444-4444-4444-8444-444444444444'),
        AuthController.resolvingUserName,
      );
      await _settle();
      expect(
        auth.getUserName('44444444-4444-4444-8444-444444444444'),
        'Dr. Offline',
        reason:
            'the per-id read is what keeps names working while the '
            'feed is down',
      );
    });

    test('discards what it concluded while blind, even if the returning '
        'emission does not mention it', () async {
      service.pushFeed();
      await _settle();

      // Concluded missing while the feed was live, so it stands.
      expect(
        auth.getUserName('33333333-3333-4333-8333-333333333333'),
        AuthController.resolvingUserName,
      );
      await _settle();
      final afterMiss = service.byIdCalls;
      auth.getUserName('33333333-3333-4333-8333-333333333333');
      await _settle();
      expect(
        service.byIdCalls,
        afterMiss,
        reason:
            'while the feed is live it would announce the profile, so '
            'the negative answer needs no re-checking',
      );

      service.breakFeed();
      await _settle();

      // Registered while the link was out. The row is fetchable by id, but
      // the emission that brings the feed back does not carry it - so only
      // discarding the negative answer can resolve this name.
      service.profiles.add(
        UserProfile(
          uid: '33333333-3333-4333-8333-333333333333',
          name: 'Dr. Late',
          email: 'late@example.invalid',
          role: 'doctor',
          roleDisplayName: 'Doctor',
        ),
      );
      service.pushFeedRows(const []);
      await _settle();

      expect(
        auth.getUserName('33333333-3333-4333-8333-333333333333'),
        AuthController.resolvingUserName,
      );
      await _settle();
      expect(
        auth.getUserName('33333333-3333-4333-8333-333333333333'),
        'Dr. Late',
        reason:
            'anything concluded missing while blind was concluded with '
            'nothing able to correct it, so a returning feed discards it '
            'and lets the id be asked about again',
      );
    });
  });

  group('a name is not an id', () {
    // ~20 call sites pass a `createdBy` that may hold either a uuid or a
    // display name. Sending a name asked the server for `id = eq.Clinician`,
    // a uuid syntax error; a failed request is not recorded as unknown, on
    // the grounds that failure says nothing about existence, so the next
    // rebuild asked again — forever, for as long as the screen stayed open.
    test('a display name is returned as-is and never looked up', () async {
      await _settle();
      final before = service.byIdCalls;

      expect(auth.getUserName('Clinician'), 'Clinician');
      expect(auth.getUserName('Dr. Someone'), 'Dr. Someone');
      await _settle();

      expect(
        service.byIdCalls,
        before,
        reason: 'a name cannot be a profile id, so it must not be asked about',
      );
    });

    test('rendering a name-shaped author repeatedly asks nothing', () async {
      await _settle();
      final before = service.byIdCalls;

      for (var i = 0; i < 25; i++) {
        auth.getUserName('Clinician');
        await _settle();
      }

      expect(service.byIdCalls, before);
    });

    test('a uuid is still looked up', () async {
      await _settle();
      final before = service.byIdCalls;

      auth.getUserName('22222222-2222-4222-8222-222222222222');
      await _settle();

      expect(service.byIdCalls, before + 1);
    });
  });
}
