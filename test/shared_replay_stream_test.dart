// One live query for every reader of an encounter's orders. A chart used to
// open seven copies of the same query when it opened.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/shared_stream.dart';

void main() {
  late int opened;
  late StreamController<List<int>> source;
  late SharedReplayStream<List<int>> shared;

  setUp(() {
    opened = 0;
    source = StreamController<List<int>>.broadcast();
    shared = SharedReplayStream(() {
      opened++;
      return source.stream;
    }, linger: const Duration(milliseconds: 50));
  });

  tearDown(() => source.close());

  test('many listeners share one query', () async {
    final a = <List<int>>[];
    final b = <List<int>>[];
    final subA = shared.stream.listen(a.add);
    final subB = shared.stream.listen(b.add);
    source.add([1]);
    await Future<void>.delayed(Duration.zero);
    expect(opened, 1);
    expect(a, [[1]]);
    expect(b, [[1]]);
    await subA.cancel();
    await subB.cancel();
  });

  test('a late listener gets the latest at once, and .first needs no new answer', () async {
    final early = shared.stream.listen((_) {});
    source.add([1, 2]);
    await Future<void>.delayed(Duration.zero);
    expect(await shared.stream.first, [1, 2]);
    expect(opened, 1);
    await early.cancel();
  });

  test('the query lingers over a tab switch, then closes and forgets', () async {
    final first = shared.stream.listen((_) {});
    source.add([7]);
    await Future<void>.delayed(Duration.zero);
    await first.cancel();
    expect(shared.isOpen, isTrue, reason: 'still within the linger');

    final again = <List<int>>[];
    final second = shared.stream.listen(again.add);
    await Future<void>.delayed(Duration.zero);
    expect(again, [[7]]);
    expect(opened, 1);
    await second.cancel();

    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(shared.isOpen, isFalse);

    final fresh = <List<int>>[];
    final third = shared.stream.listen(fresh.add);
    await Future<void>.delayed(Duration.zero);
    expect(fresh, isEmpty, reason: 'nothing stale is replayed after closing');
    expect(opened, 2);
    await third.cancel();
  });

  test('an error reaches every listener', () async {
    final errors = <Object>[];
    final sub = shared.stream.listen((_) {}, onError: errors.add);
    source.addError(StateError('offline'));
    await Future<void>.delayed(Duration.zero);
    expect(errors.single, isA<StateError>());
    await sub.cancel();
  });
}
