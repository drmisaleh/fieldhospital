import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/auth/widgets/staff_directory_banner.dart';

/// The banner exists so that a chart full of raw ids is explained rather than
/// merely endured. These pin both halves of that: that it appears when the
/// staff list is unavailable, and that its button actually re-reads the list.
class _FlakyAuthService extends MockAuthService {
  /// Whether the next read of the staff list should fail.
  bool failing = true;
  int allUsersCalls = 0;

  final StreamController<List<UserProfile>> feed =
      StreamController<List<UserProfile>>.broadcast();

  @override
  Future<List<UserProfile>> getAllUsers() async {
    allUsersCalls++;
    if (failing) throw StateError('staff list unavailable');
    return const [];
  }

  @override
  Stream<List<UserProfile>> watchAllUsers() => feed.stream;

  @override
  Future<UserProfile?> getUserById(String uid) async => null;
}

Widget _host() => const MaterialApp(
      home: Scaffold(body: Column(children: [StaffDirectoryBanner()])),
    );

void main() {
  late _FlakyAuthService service;
  late AuthController auth;

  setUp(() {
    service = _FlakyAuthService();
    auth = Get.put(AuthController(AuthRepository(service)));
    auth.user.value = UserProfile(
      uid: 'u-me',
      name: 'Dr. Signed In',
      email: 'me@example.invalid',
      role: 'doctor',
      roleDisplayName: 'Doctor',
    );
  });

  tearDown(Get.reset);

  testWidgets('says so when the staff list could not be loaded',
      (tester) async {
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host());
    await tester.pump();

    expect(find.textContaining('Staff names unavailable'), findsOneWidget);
    expect(find.byKey(const ValueKey('retry-staff-directory')), findsOneWidget);
  });

  testWidgets('stays out of the way when the list loaded', (tester) async {
    auth.usersError.value = null;
    await tester.pumpWidget(_host());
    await tester.pump();

    expect(find.textContaining('Staff names unavailable'), findsNothing);
  });

  testWidgets('says nothing to someone who is not signed in', (tester) async {
    auth.usersError.value = 'staff list unavailable';
    auth.user.value = null;
    await tester.pumpWidget(_host());
    await tester.pump();

    expect(find.textContaining('Staff names unavailable'), findsNothing,
        reason: 'the sign-in screen is not where to report that a list which '
            'is not yet theirs to load did not load');
  });

  testWidgets('its button re-reads the list, and it goes once that succeeds',
      (tester) async {
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host());
    await tester.pump();
    expect(find.textContaining('Staff names unavailable'), findsOneWidget);

    final before = service.allUsersCalls;
    service.failing = false; // the link is back

    await tester.tap(find.byKey(const ValueKey('retry-staff-directory')));
    await tester.pumpAndSettle();

    expect(service.allUsersCalls, greaterThan(before),
        reason: 'the button has to actually go and ask again');
    expect(find.textContaining('Staff names unavailable'), findsNothing,
        reason: 'a banner that outlives the problem it reports teaches people '
            'to ignore banners');
  });

  testWidgets('stays put when the retry fails too', (tester) async {
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host());
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('retry-staff-directory')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Staff names unavailable'), findsOneWidget);
  });
}
