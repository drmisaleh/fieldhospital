import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/role_definition.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/auth/widgets/degraded_access_banner.dart';

/// The banner exists so a session running on less than it should have says
/// so, rather than being visible only as a symptom that looks like something
/// else - a corrupted record, or a demotion. These pin what it says in each
/// case, and that its button mends only what broke.
class _FlakyAuthService extends MockAuthService {
  bool usersFailing = false;
  bool rolesFailing = false;
  int allUsersCalls = 0;
  int getRolesCalls = 0;

  final StreamController<List<UserProfile>> feed =
      StreamController<List<UserProfile>>.broadcast();

  @override
  Future<List<UserProfile>> getAllUsers() async {
    allUsersCalls++;
    if (usersFailing) throw StateError('staff list unavailable');
    return const [];
  }

  @override
  Stream<List<UserProfile>> watchAllUsers() => feed.stream;

  @override
  Future<UserProfile?> getUserById(String uid) async => null;

  @override
  Future<List<RoleDefinition>> getRoles() async {
    getRolesCalls++;
    if (rolesFailing) throw Exception('permission matrix unavailable');
    return List<RoleDefinition>.from(MockAuthService.mockRoles);
  }
}

Widget _host() => const MaterialApp(
      home: Scaffold(body: Column(children: [DegradedAccessBanner()])),
    );

void main() {
  late _FlakyAuthService service;
  late AuthController auth;

  Future<void> start(WidgetTester tester,
      {bool users = false, bool roles = false}) async {
    service
      ..usersFailing = users
      ..rolesFailing = roles;
    auth = Get.put(AuthController(AuthRepository(service)));
    auth.user.value = UserProfile(
      uid: 'u-me',
      name: 'Dr. Signed In',
      email: 'me@example.invalid',
      role: 'doctor',
      roleDisplayName: 'Doctor',
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host());
    await tester.pump();
  }

  setUp(() => service = _FlakyAuthService());
  tearDown(Get.reset);

  testWidgets('stays out of the way when both caches loaded', (tester) async {
    await start(tester);
    expect(find.byKey(const ValueKey('retry-degraded-access')), findsNothing);
  });

  testWidgets('names the staff list when only that failed', (tester) async {
    await start(tester, users: true);
    expect(find.textContaining('Staff names unavailable'), findsOneWidget);
  });

  testWidgets('names permissions when only those failed', (tester) async {
    await start(tester, roles: true);
    expect(find.textContaining('Permissions unavailable'), findsOneWidget);
    expect(find.textContaining('actions you are entitled to'), findsOneWidget);
  });

  testWidgets('names both when both failed, in one bar', (tester) async {
    await start(tester, users: true, roles: true);
    expect(find.textContaining('Permissions and staff names unavailable'),
        findsOneWidget);
    expect(find.byKey(const ValueKey('retry-degraded-access')), findsOneWidget,
        reason: 'two failures should not mean two bars and two buttons');
  });

  testWidgets('says nothing to someone who is not signed in', (tester) async {
    await start(tester, users: true, roles: true);
    auth.user.value = null;
    await tester.pump();
    expect(find.byKey(const ValueKey('retry-degraded-access')), findsNothing);
  });

  testWidgets('retries only the cache that failed', (tester) async {
    await start(tester, roles: true);
    final usersBefore = service.allUsersCalls;
    final rolesBefore = service.getRolesCalls;

    service.rolesFailing = false;
    await tester.tap(find.byKey(const ValueKey('retry-degraded-access')));
    await tester.pumpAndSettle();

    expect(service.getRolesCalls, greaterThan(rolesBefore));
    expect(service.allUsersCalls, usersBefore,
        reason: 'the staff list was fine; nothing should re-read it because '
            'permissions broke');
    expect(find.byKey(const ValueKey('retry-degraded-access')), findsNothing,
        reason: 'a banner that outlives the problem it reports teaches people '
            'to ignore banners');
  });

  testWidgets('stays put when the retry fails too', (tester) async {
    await start(tester, users: true);
    await tester.tap(find.byKey(const ValueKey('retry-degraded-access')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Staff names unavailable'), findsOneWidget);
  });
}
