// Only the charts in use keep their live feeds.
//
// Each open chart held some twenty realtime channels, and the server refuses
// every channel past 100 on one connection: with a few chart tabs open the
// whole app went not live, and the banner came and went as each refused feed
// retried (the realtime log: ChannelRateLimitReached, Too many channels).
// The focused chart and the two most recently looked at stay live; one
// further back pauses its feeds, keeping what they showed, and reopens them
// when it is looked at again.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import 'package:icrc_fieldhospital/data/services/shared_stream.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';

void main() {
  setUp(() {
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put<PatientRepository>(PatientRepository(db));
  });
  tearDown(() {
    Get.reset();
    LiveFeeds.instance.failures.clear();
  });

  PatientSessionController sessionOf(String id) => Get.find<PatientSessionController>(tag: id);

  test('a chart further back than the recent ones pauses, and resumes when looked at', () async {
    final registry = PatientSessionRegistry();
    for (final id in ['p1', 'p2', 'p3', 'p4']) {
      registry.focus(id);
      await Future<void>.delayed(Duration.zero);
    }
    expect(sessionOf('p4').feedsPaused, isFalse, reason: 'focused');
    expect(sessionOf('p3').feedsPaused, isFalse);
    expect(sessionOf('p2').feedsPaused, isFalse);
    expect(sessionOf('p1').feedsPaused, isTrue, reason: 'the fourth chart back');

    registry.focus('p1');
    await Future<void>.delayed(Duration.zero);
    expect(sessionOf('p1').feedsPaused, isFalse, reason: 'looked at again');
    expect(sessionOf('p2').feedsPaused, isTrue, reason: 'now the furthest back');
  });

  test('a released chart is forgotten, not paused', () async {
    final registry = PatientSessionRegistry();
    registry.focus('p1');
    registry.focus('p2');
    registry.release('p1');
    await Future<void>.delayed(Duration.zero);
    expect(registry.has('p1'), isFalse);
    expect(sessionOf('p2').feedsPaused, isFalse);
  });

  test('a paused feed keeps what it showed and fetches afresh on resume', () async {
    var opened = 0;
    late StreamController<int> current;
    final got = <int>[];
    final sub = LiveSubscription<int>('Vitals', () {
      opened++;
      current = StreamController<int>();
      return current.stream;
    }, got.add);
    current.add(1);
    await Future<void>.delayed(Duration.zero);

    sub.pause();
    expect(sub.isPaused, isTrue);
    expect(got, [1], reason: 'what it showed stays');

    sub.resume();
    expect(opened, 2, reason: 'reopened, not resumed on the old channel');
    current.add(2);
    await Future<void>.delayed(Duration.zero);
    expect(got, [1, 2]);
    unawaited(sub.cancel());
  });

  test('a shared query that failed is opened afresh for the next listener', () async {
    var opened = 0;
    late StreamController<int> current;
    final shared = SharedReplayStream<int>(() {
      opened++;
      current = StreamController<int>();
      return current.stream;
    }, linger: const Duration(minutes: 1));

    final first = shared.stream.listen((_) {}, onError: (_) {});
    await Future<void>.delayed(Duration.zero);
    current.addError(StateError('Too many channels'));
    await Future<void>.delayed(Duration.zero);
    unawaited(first.cancel());

    final got = <int>[];
    final second = shared.stream.listen(got.add);
    await Future<void>.delayed(Duration.zero);
    expect(opened, 2, reason: 'the dead query is not joined again');
    current.add(7);
    await Future<void>.delayed(Duration.zero);
    expect(got, [7]);
    unawaited(second.cancel());
  });
}
