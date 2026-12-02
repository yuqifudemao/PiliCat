import 'dart:async';

typedef PlaybackProgress = ({Duration position, Duration buffered, int seekRevision});

/// Watch one uninterrupted buffering period. A slow stream that is still
/// filling its buffer gets another interval before a backup is considered.
class PlaybackStallWatch {
  static const interval = Duration(seconds: 12);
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
