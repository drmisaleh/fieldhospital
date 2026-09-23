import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';

/// Counts what reaches the database, which is the whole point of the cache.
class _CountingAuthService extends MockAuthService {
  int allUsersCalls = 0;
  int byIdCalls = 0;

  /// What the profiles table holds. A test adds to it to stand for a profile
  /// arriving after someone has already asked for it.
  final List<UserProfile> profiles = [
    UserProfile(
      uid: 'u-known',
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
        auth.getUserName('u-absent');
        await _settle();
      }

      expect(service.byIdCalls - before, 1,
          reason: 'a missing id should be looked up once and remembered, not '
              'fetched again on every rebuild');
    });

    test('never re-reads the whole profiles table', () async {
      await _settle();
      final before = service.allUsersCalls;

      for (var i = 0; i < 20; i++) {
        auth.getUserName('u-absent');
        await _settle();
      }

      expect(service.allUsersCalls, before,
          reason: 'a cache miss used to refresh every profile in the '
              'hospital, which is what put a request on the wire for every '
              'tab a clinician selected');
    });

    test('shows the id itself, having nothing better to show', () async {
      await _settle();
      expect(auth.getUserName('u-absent'), 'u-absent');
    });
  });

  group('the staff list', () {
    test('resolves a name it already holds without asking again', () async {
      service.pushFeed();
      await _settle();

      final before = service.byIdCalls;
      expect(auth.getUserName('u-known'), 'Dr. Known');
      await _settle();

      expect(service.byIdCalls, before,
          reason: 'a cached profile should cost nothing');
    });

    test('takes back a negative answer when the profile turns up', () async {
      await _settle();
      expect(auth.getUserName('u-late'), 'u-late');
      await _settle();
      final afterFirstMiss = service.byIdCalls;

      // The clinician is registered while the chart is open.
      service.profiles.add(
        UserProfile(
          uid: 'u-late',
          name: 'Dr. Late',
          email: 'late@example.invalid',
          role: 'doctor',
          roleDisplayName: 'Doctor',
        ),
      );
      service.pushFeed();
      await _settle();

      expect(auth.getUserName('u-late'), 'Dr. Late');
      await _settle();
      expect(service.byIdCalls, afterFirstMiss,
          reason: 'the feed already carried the profile, so nothing needed '
              'to be fetched to resolve the name');
    });
  });
}
