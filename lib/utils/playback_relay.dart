import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';

/// Last resort for mpv TLS failures. The player can only read this source's
/// selected tracks, via unguessable paths on a temporary loopback listener.
class PlaybackRelay {
  PlaybackRelay(this.source, this.record, {HttpClient? client})
      : _client = client ?? HttpClient() {
    _client
      ..badCertificateCallback = null
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 4);
  }

  final NetworkSource source;
  final void Function(String) record;
  final HttpClient _client;
  HttpServer? _server;
  bool _closed = false;
  final _reported = <String>{};

  static List<Uri> candidates(Iterable<String?> values) {
    final result = <Uri>{};
    for (final value in values) {
      final uri = Uri.tryParse(value ?? '');
      if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty ||
          uri.hasFragment || uri.port != 443) continue;
      final host = uri.host;
      if (host.endsWith('.bilivideo.com') || host.endsWith('.bilivideo.cn') ||
          host == 'upos-hz-mirrorakam.akamaized.net') {
        result.add(uri);
      }
    }
    return result.take(3).toList();
  }

  Future<String> open({required bool audioOnly}) async {
    final video = candidates([source.videoSource, ...source.backups.map((b) => b.video)]);
    final audio = candidates([source.audioSource, ...source.backups.map((b) => b.audio)]);
    final separate = source.audioSource?.isNotEmpty == true;
    if ((separate && audio.isEmpty) || ((!separate || !audioOnly) && video.isEmpty)) {
      throw const FormatException('No compatible track');
    }
    final random = Random.secure();
    final key = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_closed) {
      await server.close(force: true);
      throw StateError('closed');
    }
    _server = server;
    final paths = {
      if (!audioOnly || !separate) '/$key/v': video,
      if (separate) '/$key/a': audio,
    };
    server.listen((request) {
      final path = request.uri.path;
      unawaited(_serve(request, paths[path], path.endsWith('/a') ? '音频' : '视频'));
    }, onError: (Object _) { close(); });
    final root = 'http://127.0.0.1:${server.port}/$key';
    final v = '$root/v';
    final a = '$root/a';
    if (!separate) return v;
    if (audioOnly) return a;
    return 'edl://!no_chapters;%${v.length}%$v;!new_stream;!no_chapters;%${a.length}%$a';
  }

  void _log(String message) {
    if (!_closed && _reported.add(message)) record(message);
  }

  Future<void> _serve(HttpRequest request, List<Uri>? urls, String track) async {
    final out = request.response;
    try {
      if (urls == null || request.uri.hasQuery ||
          (request.method != 'GET' && request.method != 'HEAD')) {
        out.statusCode = 404;
        return;
      }
      final range = request.headers.value(HttpHeaders.rangeHeader);
      if (range != null && !RegExp(r'^bytes=\d+-\d*$').hasMatch(range)) {
        out.statusCode = 416;
        return;
      }
      for (final uri in urls.toList()) {
        if (_closed) return;
        HttpClientRequest? upstream;
        late final HttpClientResponse response;
        try {
          final req = upstream = await _client.openUrl(request.method, uri);
          req.followRedirects = false;
          source.mediaHttpProfile.headers.forEach((k, v) => req.headers.set(k, v));
          req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
          if (range != null) req.headers.set(HttpHeaders.rangeHeader, range);
          response = await req.close().timeout(const Duration(seconds: 5));
        } catch (e) {
          upstream?.abort();
          _log('兼容读取 · $track · ${e is HandshakeException ? "TLS 失败" : "连接失败"}');
          continue;
        }
        final status = response.statusCode;
        if (status != 206 && (status != 200 ||
            (range != null && !range.startsWith('bytes=0-')))) {
          await response.listen((_) {}).cancel();
          _log('兼容读取 · $track · HTTP $status');
          continue;
        }
        if (urls.first != uri) {
          urls.remove(uri);
          urls.insert(0, uri);
        }
        out.statusCode = status;
        for (final key in ['content-range', 'content-type', 'accept-ranges', 'content-length']) {
          final value = response.headers.value(key);
          if (value != null) out.headers.set(key, value);
        }
        _log('兼容读取 · $track · HTTP $status');
        if (request.method == 'HEAD') {
          await response.drain<void>();
        } else {
          await out.addStream(response.timeout(const Duration(seconds: 10)));
        }
        return;
      }
      out.statusCode = 502;
    } catch (_) {
      // A seek or page exit can close the downstream socket mid-response.
    } finally {
      try {
        await out.close();
      } catch (_) {}
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _client.close(force: true);
    _server?.close(force: true);
  }
}
