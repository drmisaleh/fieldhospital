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

  /// A stream for a StreamBuilder that says so when it fails and opens
  /// again: each listener gets its own [LiveSubscription] on [open], and a
  /// failure goes to the banner rather than to the builder, which keeps the
  /// rows it last drew. A builder that ignored snapshot.hasError drew an
  /// empty list instead. Make it once (in initState, or a late final), as
  /// any stream for a builder.
  static Stream<T> stream<T>(String feed, Stream<T> Function() open) => Stream<T>.multi((listener) {
        final sub = LiveSubscription<T>(feed, open, listener.add);
        listener.onCancel = sub.cancel;
      });

  void _failed(LiveSubscription<dynamic> s, Object error) =>
      failures[s] = '$error'.replaceFirst('Bad state: ', '');

  void _recovered(LiveSubscription<dynamic> s) {
    if (failures.containsKey(s)) failures.remove(s);
  }
}

/// A subscription to a live stream that, when the stream fails, says so
/// ([LiveFeeds]) and opens it again: after 2 s, then 4, 8, 16, 30 and every
/// 60 s, and at once when someone presses Retry. The rows it last delivered
/// stay on screen meanwhile; the banner says they are not current, until the
/// feed has run [settleTime] without failing again.
class LiveSubscription<T> implements StreamSubscription<T> {
  LiveSubscription(this.feed, this._open, this._onData, {this.onFailure}) {
    _listen();
  }

  /// What the feed is called on the banner.
  final String feed;
  final Stream<T> Function() _open;
  final void Function(T data) _onData;
  /// Told of each failure too, beside the banner.
  final void Function(Object error)? onFailure;

  StreamSubscription<T>? _subscription;
  Timer? _retry;
  Timer? _settle;
  int _failures = 0;
  bool _cancelled = false;

  static const _backoff = [2, 4, 8, 16, 30, 60];

  /// How long a reopened feed must run without failing before it counts as
  /// live again. A realtime stream delivers its first rows from a plain read
  /// and only then joins its channel: one the server refuses (too many
  /// channels, say) delivered, failed, delivered and failed again, and the
  /// banner came and went every few seconds.
  static const settleTime = Duration(seconds: 15);

  void _listen() {
    if (_cancelled || _paused) return;
    _subscription = _open().listen(
      (data) {
        if (_failures > 0 && !(_settle?.isActive ?? false)) {
          _settle = Timer(settleTime, () {
            _failures = 0;
            LiveFeeds.instance._recovered(this);
          });
        }
        _onData(data);
      },
      onError: (Object error, StackTrace _) {
        _settle?.cancel();
        LiveFeeds.instance._failed(this, error);
        onFailure?.call(error);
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

  bool _paused = false;

  /// Whether the feed is paused ([pause]).
  @override
  bool get isPaused => _paused;

  /// Closes the feed's channel but keeps the rows it delivered, until
  /// [resume]: for a chart tab in the background, whose live feeds would
  /// otherwise count against the server's limit on channels per client
  /// (100), past which it refuses every new one.
  @override
  void pause([Future<void>? resumeSignal]) {
    if (_cancelled || _paused) return;
    resumeSignal?.whenComplete(resume);
    _paused = true;
    _retry?.cancel();
    _settle?.cancel();
    _failures = 0;
    LiveFeeds.instance._recovered(this);
    unawaited(_subscription?.cancel());
    _subscription = null;
  }

  /// Opens a paused feed again; it fetches afresh.
  @override
  void resume() {
    if (_cancelled || !_paused) return;
    _paused = false;
    _listen();
  }

  /// Opens the feed again now.
  void retryNow() {
    if (_cancelled || _paused) return;
    _retry?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
    _listen();
  }

  @override
  Future<void> cancel() async {
    _cancelled = true;
    _retry?.cancel();
    _settle?.cancel();
    LiveFeeds.instance._recovered(this);
    await _subscription?.cancel();
    _subscription = null;
  }

  // A StreamSubscription, so it stands wherever one is kept; its handlers
  // are given when it is made, not swapped afterwards.
  @override
  void onData(void Function(T data)? handleData) =>
      throw UnsupportedError('A LiveSubscription is given its handler when made.');

  @override
  void onError(Function? handleError) =>
      throw UnsupportedError('A LiveSubscription reports its failures to LiveFeeds.');

  @override
  void onDone(void Function()? handleDone) =>
      throw UnsupportedError('A live feed is not done until it is cancelled.');

  @override
  Future<E> asFuture<E>([E? futureValue]) =>
      throw UnsupportedError('A live feed is not done until it is cancelled.');
}
