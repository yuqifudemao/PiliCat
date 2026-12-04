import 'dart:async';

typedef PlaybackProgress = ({Duration position, Duration buffered, int seekRevision});

/// Watch one uninterrupted buffering period. A slow stream that is still
/// filling its buffer gets another interval before a backup is considered.
class PlaybackStallWatch {
  static const interval = Duration(seconds: 4);
  Timer? _timer;

  void start(
    PlaybackProgress? Function() readProgress,
    void Function(Duration position) onStall,
  ) {
    if (_timer != null) return;
    var previous = readProgress();
    if (previous == null) return;
    _timer = Timer.periodic(interval, (_) {
      final current = readProgress();
      if (current == null) {
        stop();
      } else if (current == previous) {
        stop();
        onStall(current.position);
      } else {
        previous = current;
      }
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}

/// A seek can starve even while the demuxer keeps extending its cache.
/// Only movement at the requested location confirms that playback resumed.
class PlaybackSeekWatch {
  static const timeout = Duration(seconds: 5);
  Timer? _timer;
  Timer? _expiry;
  Duration? _firstPosition;
  Duration? _target;
  Duration? get target => _target;
  bool get waiting => _timer?.isActive == true;
  final _elapsed = Stopwatch();

  void start(Duration target, void Function(Duration) onTimeout) {
    stop();
    _target = target;
    _elapsed
      ..reset()
      ..start();
    _timer = Timer(timeout, () => onTimeout(target));
  }

  // Keep measuring the same seek across a reopen, without a second timeout.
  void reopening() {
    if (_target == null) return;
    _expiry ??= Timer(const Duration(seconds: 15), stop);
    _timer?.cancel();
    _timer = null;
    _firstPosition = null;
  }

  Duration? observe(Duration position) {
    final target = _target;
    if (target == null) return null;
    // Ignore pending time-pos events from before a large backward/forward seek.
    final offset = position - target;
    if (offset < const Duration(seconds: -2) ||
        offset > const Duration(seconds: 10)) {
      return null;
    }
    final first = _firstPosition;
    if (first == null || position < first) {
      _firstPosition = position;
      return null;
    }
    if (position - first < const Duration(milliseconds: 100)) return null;
    stop();
    return _elapsed.elapsed;
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _expiry?.cancel();
    _expiry = null;
    _target = null;
    _firstPosition = null;
    _elapsed.stop();
  }
}
