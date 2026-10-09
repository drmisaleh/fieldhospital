// A live feed that fails says so and opens again. Streams subscribed with no
// onError left their list as it was, or empty, with nothing said: the board
// showed no patients, the medication chart doses as due that had been given.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/live_data_banner.dart';

void main() {
  tearDown(() => LiveFeeds.instance.failures.clear());

  testWidgets('a failed feed is named, reopened after a back-off, and cleared when it delivers', (tester) async {
    {
      var opened = 0;
      late StreamController<List<int>> current;
      final got = <List<int>>[];
      final sub = LiveSubscription<List<int>>('Vitals', () {
        opened++;
        current = StreamController<List<int>>();
        return current.stream;
      }, got.add);

      current.add([1]);
      await tester.pump();
      expect(got, [
        [1]
      ]);
      expect(LiveFeeds.instance.failingFeeds, isEmpty);

      current.addError(StateError('socket closed'));
      await tester.pump();
      expect(LiveFeeds.instance.failingFeeds, ['Vitals']);
      expect(LiveFeeds.instance.failures.values.single, 'socket closed');
      expect(opened, 1, reason: 'not reopened before its back-off');

      await tester.pump(const Duration(seconds: 2));
      expect(opened, 2, reason: 'opened afresh after 2 s');
      expect(LiveFeeds.instance.failingFeeds, ['Vitals'], reason: 'still failing until it delivers');

      current.add([1, 2]);
      await tester.pump();
      expect(got.last, [1, 2], reason: 'its rows are shown at once');
      expect(LiveFeeds.instance.failingFeeds, ['Vitals'],
          reason: 'live again only once it has run a while without failing');

      // A channel the server refuses delivers, then fails again: the banner
      // stays up rather than coming and going.
      current.addError(StateError('Too many channels'));
      await tester.pump(const Duration(seconds: 3));
      expect(LiveFeeds.instance.failingFeeds, ['Vitals']);
      expect(opened, 2, reason: 'backing off: 4 s after a second failure');
      await tester.pump(const Duration(seconds: 2));
      expect(opened, 3);

      current.add([1, 2, 3]);
      await tester.pump(LiveSubscription.settleTime);
      expect(LiveFeeds.instance.failingFeeds, isEmpty);

      unawaited(sub.cancel());
      await tester.pump();
    }
  });

  testWidgets('a cancelled feed is not reopened and no longer counts as failing', (tester) async {
    {
      var opened = 0;
      late StreamController<int> current;
      final sub = LiveSubscription<int>('Medication orders', () {
        opened++;
        current = StreamController<int>();
        return current.stream;
      }, (_) {});
      current.addError(StateError('JWT expired'));
      await tester.pump();
      expect(LiveFeeds.instance.failingFeeds, ['Medication orders']);

      unawaited(sub.cancel());
      await tester.pump(const Duration(minutes: 5));
      expect(opened, 1);
      expect(LiveFeeds.instance.failingFeeds, isEmpty);
    }
  });

  testWidgets('the banner names what is not live, and Retry reopens it', (tester) async {
    var opened = 0;
    late StreamController<int> current;
    final sub = LiveSubscription<int>('Doses given', () {
      opened++;
      current = StreamController<int>();
      return current.stream;
    }, (_) {});
    addTearDown(() => unawaited(sub.cancel()));

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LiveDataBanner())));
    expect(find.byKey(const Key('live-data-banner')), findsNothing);

    current.addError(StateError('offline'));
    await tester.pump();
    expect(find.textContaining('Not live: Doses given'), findsOneWidget);

    await tester.tap(find.byKey(const Key('live-data-retry')));
    await tester.pump();
    expect(opened, 2);

    current.add(1);
    await tester.pump(LiveSubscription.settleTime);
    expect(find.byKey(const Key('live-data-banner')), findsNothing);
  });
}
