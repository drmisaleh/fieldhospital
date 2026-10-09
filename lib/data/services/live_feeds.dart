import 'dart:async';

import 'package:get/get.dart';

/// The live feeds that have failed and not delivered since.
///
/// A realtime stream that errors (the socket drops, the session expires, the
/// server is restarted) used to leave its list as it was, or empty, with
/// nothing said: the ward board showed no patients, the chart no vitals, the
/// medication chart doses as due that had been given. A feed opened through
/// [LiveSubscription] says so here, and LiveDataBanner shows it across the
/// top of the app until it delivers again.
class LiveFeeds {
  LiveFeeds._();

  static final LiveFeeds instance = LiveFeeds._();

  /// Each failing subscription, with why it failed.
  final RxMap<LiveSubscription<dynamic>, String> failures =
      <LiveSubscription<dynamic>, String>{}.obs;

  /// What is not live, each named once: "Vitals", "Medication chart".
  List<String> get failingFeeds => {for (final s in failures.keys) s.feed}.toList()..sort();

  /// Opens every failing feed again now, without waiting for its back-off.
  void retryAll() {
    for (final s in failures.keys.toList()) {
      s.retryNow();
    }
  }

  void _failed(LiveSubscription<dynamic> s, Object error) =>
      failures[s] = '$error'.replaceFirst('Bad state: ', '');

  void _recovered(LiveSubscription<dynamic> s) {
    if (failures.containsKey(s)) failures.remove(s);
  }
}

/// A subscription to a live stream that, when the stream fails, says so
/// ([LiveFeeds]) and opens it again: after 2 s, then 4, 8, 16, 30 and every
/// 60 s, and at once when someone presses Retry. The rows it last delivered
/// stay on screen meanwhile; the banner says they are not current.
class LiveSubscription<T> {
  LiveSubscription(this.feed, this._open, this._onData, {this.onError}) {
    _listen();
  }

  /// What the feed is called on the banner.
  final String feed;
  final Stream<T> Function() _open;
  final void Function(T data) _onData;
  /// Told of each failure too, beside the banner.
  final void Function(Object error)? onError;

  StreamSubscription<T>? _subscription;
  Timer? _retry;
  int _failures = 0;
  bool _cancelled = false;

  static const _backoff = [2, 4, 8, 16, 30, 60];

  void _listen() {
    if (_cancelled) return;
    _subscription = _open().listen(
      (data) {
        _failures = 0;
        LiveFeeds.instance._recovered(this);
        _onData(data);
      },
      onError: (Object error, StackTrace _) {
        LiveFeeds.instance._failed(this, error);
        onError?.call(error);
        // Closed and opened afresh: a realtime stream that has errored may
        // never deliver again on its own.
        unawaited(_subscription?.cancel());
        _subscription = null;
        final wait = _backoff[_failures.clamp(0, _backoff.length - 1)];
        _failures++;
        _retry?.cancel();
        _retry = Timer(Duration(seconds: wait), _listen);
      },
    );
  }

  /// Opens the feed again now.
  void retryNow() {
    if (_cancelled) return;
    _retry?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
    _listen();
  }

  Future<void> cancel() async {
    _cancelled = true;
    _retry?.cancel();
    LiveFeeds.instance._recovered(this);
    await _subscription?.cancel();
    _subscription = null;
  }
}
