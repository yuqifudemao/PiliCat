import 'dart:async';
import 'dart:io';

typedef BackupTrack = ({String video, String? audio});

/// Only probe during slow buffering. Never hold up a retry for a probe.
class BackupSelector {
  final _remaining = <BackupTrack>[];
  final _penalties = <String, DateTime>{};
  final _samples = <BackupTrack, int>{};
  Timer? _delay;
  Timer? _deadline;
  HttpClient? _client;
  bool _tested = false;

  void reset(List<BackupTrack> tracks) {
    cancel();
    _remaining
      ..clear()
      ..addAll(tracks);
    _samples.clear();
    _tested = false;
  }

  void cancel() {
    _delay?.cancel();
    _delay = null;
    _deadline?.cancel();
    _client?.close(force: true);
    _client = null;
  }

  void schedule(
    Map<String, String> headers, {
    required bool audioOnly,
    Future<bool> Function(HttpClient, String, Map<String, String>) probe = _read,
  }) {
    if (_remaining.length < 2 || _tested || _delay != null) return;
    _delay = Timer(const Duration(milliseconds: 950), () {
      _delay = null;
      _tested = true;
      final client = HttpClient()..autoUncompress = false;
      _client = client;
      _deadline = Timer(const Duration(seconds: 2), cancel);
      final probes = <String, Future<bool>>{};
      final watch = Stopwatch()..start();
      for (final track in _remaining.take(2)) {
        final urls = {
          if (!audioOnly || (track.audio ?? '').isEmpty) track.video,
          if (track.audio?.isNotEmpty == true) track.audio!,
        };
        final tasks = urls.map((url) => probes.putIfAbsent(
          url, () => probe(client, url, headers),
        ));
        unawaited(Future.wait(tasks).then((results) {
          if (identical(_client, client)) {
            _samples[track] = results.every((ok) => ok) ? watch.elapsedMilliseconds : -1;
          }
        }));
      }
    });
  }

  static Future<bool> _read(HttpClient client, String url, Map<String, String> headers) async {
    try {
      final uri = Uri.parse(url);
      if (uri.scheme != 'https' && uri.scheme != 'http') return false;
      final request = await client.getUrl(uri);
      headers.forEach((name, value) => request.headers.set(name, value));
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-4095');
      final response = await request.close();
      if (response.statusCode != 206 && response.statusCode != 200) {
        await response.listen((_) {}).cancel();
        return false;
      }
      return (await response.first).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  void penalize(String? url, DateTime now) {
    final host = Uri.tryParse(url ?? '')?.host;
    if (host == null || host.isEmpty) return;
    _penalties.removeWhere((_, until) => !until.isAfter(now));
    if (_penalties.length >= 32) _penalties.remove(_penalties.keys.first);
    _penalties[host] = now.add(const Duration(minutes: 5));
  }

  BackupTrack next(DateTime now) {
    cancel();
    int score(BackupTrack track) {
      final sample = _samples[track];
      final penalty = _penalties[Uri.tryParse(track.video)?.host];
      return (sample == null ? 3000 : sample < 0 ? 6000 : sample) +
          (penalty != null && penalty.isAfter(now) ? 2500 : 0);
    }
    final best = _remaining.reduce((a, b) => score(a) <= score(b) ? a : b);
    _remaining.remove(best);
    return best;
  }

  int? latency(BackupTrack track) => _samples[track];
}
