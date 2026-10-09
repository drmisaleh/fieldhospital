import 'dart:async';

/// One live query shared by every listener, replaying its latest value to
/// each new one.
///
/// A chart opened on an encounter had seven widgets each opening its own
/// copy of the same query (the encounter's orders and medication orders):
/// seven realtime channels and seven first fetches for one set of rows.
/// They now share one. A listener that arrives late gets the latest list at
/// once instead of waiting for the next change, and `.first` answers
/// without a fetch while the query is live.
///
/// The query stays open for [linger] after its last listener leaves, so a
/// tab switch that drops and re-adds a listener does not close and reopen
/// it. After that it closes, and the next listener opens a fresh one and
/// waits for its first answer - nothing stale is replayed.
class SharedReplayStream<T> {
  final Stream<T> Function() _open;
  final Duration linger;

  final Set<MultiStreamController<T>> _listeners = {};
  StreamSubscription<T>? _sub;
  Timer? _closeTimer;
  T? _latest;
  bool _hasLatest = false;

  SharedReplayStream(this._open, {this.linger = const Duration(seconds: 30)});

  /// Whether the query is open now.
  bool get isOpen => _sub != null;

  Stream<T> get stream => Stream<T>.multi((listener) {
        _closeTimer?.cancel();
        _closeTimer = null;
        _listeners.add(listener);
        if (_hasLatest) listener.add(_latest as T);
        _sub ??= _open().listen(
          (value) {
            _latest = value;
            _hasLatest = true;
            for (final l in [..._listeners]) {
              l.add(value);
            }
          },
          onError: (Object error, StackTrace stack) {
            // The query is dead: the next listener opens a fresh one rather
            // than joining one that will never deliver again (a listener
            // that retries, LiveSubscription, came back to it for ever).
            unawaited(_sub?.cancel());
            _sub = null;
            _hasLatest = false;
            for (final l in [..._listeners]) {
              l.addError(error, stack);
            }
          },
        );
        listener.onCancel = () {
          _listeners.remove(listener);
          if (_listeners.isEmpty) {
            _closeTimer?.cancel();
            _closeTimer = Timer(linger, _close);
          }
        };
      });

  void _close() {
    _closeTimer = null;
    if (_listeners.isNotEmpty) return;
    _sub?.cancel();
    _sub = null;
    _latest = null;
    _hasLatest = false;
  }
}
