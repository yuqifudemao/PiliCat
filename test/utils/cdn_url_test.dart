import 'dart:io';

import 'package:PiliPlus/http/media_http_profile.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/playback_relay.dart';
import 'package:PiliPlus/utils/backup_selector.dart';
import 'package:PiliPlus/services/feedback_report.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/pages/setting/widgets/cdn_select_dialog.dart';
import 'package:PiliPlus/utils/playback_stall_watch.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

// Use real local sockets even when Flutter's test binding mocks HttpClient.
class _LocalIO extends HttpOverrides {}

class _TrackClient implements HttpClient {
  _TrackClient(this.port);

  final int port;
  final client = _LocalIO().createHttpClient(null);
  final hosts = <String>[];
  bool closed = false;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    hosts.add(url.host);
    if (url.host == 'bad.bilivideo.com') throw HandshakeException('test');
    return client.openUrl(method, Uri.http('127.0.0.1:$port', url.path));
  }

  @override
  void close({bool force = false}) {
    closed = true;
    client.close(force: force);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isSetter) return null;
    return super.noSuchMethod(invocation);
  }
}

void main() {
  test('relay rejects untrusted endpoints and keeps exact signed HTTPS tracks', () {
    const valid = 'https://good.bilivideo.com/a?signature=secret';
    expect(PlaybackRelay.candidates([
      'http://good.bilivideo.com/a', 'https://bilivideo.com.example.org/a',
      'https://127.0.0.1/a', 'https://user@good.bilivideo.com/a',
      'https://good.bilivideo.com:8080/a', valid, valid,
    ]), [Uri.parse(valid)]);
    expect(FeedbackReport.event('兼容读取 · 音频 · TLS 失败'), '兼容读取 · 音频 · TLS 失败');
    expect(FeedbackReport.event('兼容读取 · 视频 · HTTP 206?token=secret'), isNull);
  });

  test('local playback retries TLS per track, forwards seeks and closes sockets', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async { await server.close(force: true); });
    final ranges = <String?>[];
    server.listen((request) async {
      ranges.add(request.headers.value('range'));
      request.response
        ..statusCode = 206
        ..headers.set('content-range', 'bytes 3-5/10')
        ..contentLength = 3
        ..add([3, 4, 5]);
      await request.response.close();
    });
    final upstream = _TrackClient(server.port);
    final logs = <String>[];
    final relay = PlaybackRelay(NetworkSource(
      videoSource: 'https://bad.bilivideo.com/media?token=secret',
      audioSource: 'https://sound.bilivideo.com/audio',
      backups: const [(video: 'https://good.bilivideo.com/media', audio: null)],
      mediaHttpProfile: MediaHttpProfile.android,
    ), logs.add, client: upstream);
    addTearDown(relay.close);
    final edl = await relay.open(audioOnly: false);
    final paths = RegExp(r'http://127[.]0[.]0[.]1:[0-9]+/[A-Za-z0-9_-]+/[va]')
        .allMatches(edl).map((m) => Uri.parse(m[0]!)).toList();
    expect(paths, hasLength(2));
    final client = _LocalIO().createHttpClient(null);
    addTearDown(() => client.close(force: true));
    final invalid = await (await client.getUrl(paths.first.replace(path: '/other'))).close();
    expect(invalid.statusCode, 404);
    await invalid.drain<void>();
    for (final uri in [paths.first, paths.last, paths.first]) {
      final request = await client.getUrl(uri);
      request.headers.set('range', 'bytes=3-5');
      final response = await request.close();
      expect(response.statusCode, 206);
      expect(response.headers.value('content-range'), 'bytes 3-5/10');
      expect(await response.expand((b) => b).toList(), [3, 4, 5]);
    }
    expect(ranges, List.filled(3, 'bytes=3-5'));
    expect(upstream.hosts, ['bad.bilivideo.com', 'good.bilivideo.com',
      'sound.bilivideo.com', 'good.bilivideo.com']);
    expect(logs.join(), isNot(contains('secret')));
    expect(logs, contains('兼容读取 · 音频 · HTTP 206'));
    relay.close();
    expect(upstream.closed, isTrue);
  });

  testWidgets('seek timeout uses the last requested offset, even with stale progress',
      (tester) async {
    final watch = PlaybackSeekWatch();
    addTearDown(watch.stop);
    final attempts = <Duration>[];
    const old = Duration(seconds: 200);
    const target = Duration(milliseconds: 37230);
    watch.start(old, attempts.add);
    await tester.pump(const Duration(seconds: 3));
    watch.start(target, attempts.add);
    watch.observe(old);
    watch.observe(old + const Duration(seconds: 1));
    watch.observe(target);
    await tester.pump(const Duration(milliseconds: 4999));
    expect(attempts, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(attempts, [target]);
    watch.reopening();
    await tester.pump(PlaybackSeekWatch.timeout);
    expect(attempts, [target]);
    expect(watch.observe(target), isNull);
    expect(watch.observe(target + const Duration(milliseconds: 200)), isNotNull);
    expect(watch.target, isNull);
  });

  testWidgets('seek progress, cancellation and an early retry disarm the timeout',
      (tester) async {
    final watch = PlaybackSeekWatch();
    addTearDown(watch.stop);
    final attempts = <Duration>[];
    watch.start(Duration.zero, attempts.add);
    watch.observe(Duration.zero);
    watch.observe(const Duration(milliseconds: 150));
    await tester.pump(PlaybackSeekWatch.timeout);
    watch.start(Duration.zero, attempts.add);
    watch.stop();
    await tester.pump(PlaybackSeekWatch.timeout);
    watch.start(Duration.zero, attempts.add);
    watch.reopening();
    await tester.pump(PlaybackSeekWatch.timeout);
    expect(watch.waiting, isFalse);
    expect(watch.target, Duration.zero);
    await tester.pump(const Duration(seconds: 11));
    expect(watch.target, isNull);
    expect(attempts, isEmpty);
  });

  test('feedback accepts bounded seek outcomes but omits media parameters', () {
    for (final line in [
      '跳转开始 · 剩余备用 2 条', '跳转超时 · 切换备用线路', '跳转超时 · 原线路重载',
      '节点 腾讯 · 缓存 未知ms · 下载 100 KiB/s',
    ]) {
      expect(FeedbackReport.event(line), line);
      expect(FeedbackReport.event('$line?token=secret'), isNull);
    }
    expect(FeedbackReport.event('跳转后进度恢复 · 5870 ms'), '跳转后进度恢复 5870 ms');
  });

  test('feedback keeps only known events and package locations', () {
    expect(FeedbackReport.event('打开媒体 · https://private.test/?token=secret'), '打开媒体');
    expect(FeedbackReport.event('缓冲结束 · 1234 ms'), '缓冲结束 1234 ms');
    expect(FeedbackReport.event('进入搜索?key=secret'), isNull);
    expect(FeedbackReport.event('secret'), isNull);
    final body = FeedbackReport.exception(
      'SocketException: secret',
      '#0 x (package:PiliPlus/pages/video/controller.dart:2011) secret',
    );
    expect(body, 'SocketException\nPiliPlus/pages/video/controller.dart:2011');
    final uri = FeedbackReport.draft('播放卡顿', body);
    expect(uri.path, '/yuqifudemao/PiliCat-Feedback/issues/new');
    expect(uri.queryParameters['body'], body);
  });

  test('feedback retains classified errors, buffer and rate but rejects arbitrary data', () {
    for (final line in [
      '播放器错误 · HTTP 403', '播放器错误 · TLS 握手中断 (-0x7280)',
      '播放器错误 · 连接超时', '播放器错误 · 解码器打开失败',
      '节点 腾讯 · 缓存 1200ms · 下载 42 KiB/s',
      '节点 其他 · 缓存 0ms · 下载 未知 KiB/s',
    ]) {
      expect(FeedbackReport.event(line), line);
    }
    expect(FeedbackReport.event('播放器错误 · HTTP 403?secret'), '播放器错误');
    expect(FeedbackReport.event('节点 secret · 缓存 0ms · 下载 12 KiB/s'), isNull);
    expect(PlaybackStallWatch.interval, const Duration(seconds: 4));
  });

  testWidgets('backup probes race pairs, share audio, and cancel on source change', (tester) async {
    final selector = BackupSelector();
    addTearDown(selector.cancel);
    const a = (video: 'https://a.test/v', audio: 'https://audio.test/a');
    const b = (video: 'https://b.test/v', audio: 'https://audio.test/a');
    final calls = <String>[];
    void start() {
      selector.reset([a, b]);
      selector.schedule(const {}, audioOnly: false, probe: (_, url, _) async {
        calls.add(url);
        await Future<void>.delayed(Duration(milliseconds: url == a.video ? 500 : 10));
        return true;
      });
    }
    start();
    await tester.pump(const Duration(milliseconds: 960));
    await tester.pump(const Duration(milliseconds: 30));
    expect(calls, hasLength(3));
    final now = DateTime(2026);
    expect(selector.next(now), b);
    expect(selector.next(now), a);
    start();
    selector.cancel();
    await tester.pump(const Duration(seconds: 2));
    expect(calls, hasLength(3));
    expect(selector.latency(a), isNull);
    selector.penalize(a.video, now);
    expect(selector.next(now), b);
    selector.reset([a, b]);
    expect(selector.next(now.add(const Duration(minutes: 6))), a);
  });

  const cosov =
      'https://upos-sz-mirrorcosov.bilivideo.com/upgcxcode/01/video.m4s'
      '?os=cosovbv&upsig=cosov-signature';
  const akamai =
      'https://upos-hz-mirrorakam.akamaized.net/upgcxcode/01/video.m4s'
      '?os=akam&upsig=akamai-signature&hdnts=exp%3D123~hmac%3Dabc&x=one%2btwo';
  const mcdn = 'https://example.mcdn.bilivideo.cn:4483/v1/resource/video.m4s';

  setUp(() {
    VideoUtils.cdnService = CDNService.akamai;
    VideoUtils.disableAudioCDN = false;
    VideoUtils.customCDNUrl = null;
  });

  test('ordinary segmented MP4 tests a real segment of the current video', () async {
    final video = PlayUrlModel()..durl = [
      Durl(backupUrl: ['']),
      Durl(url: cosov, backupUrl: [akamai]),
      Durl(url: 'https://example.org/next-segment.mp4'),
    ];
    final urls = video.cdnTestUrls();
    expect(urls, [cosov, akamai]);
    expect(await CdnSpeedTester(sampleUrls: urls).getSampleUrls(), urls);
    expect(await CdnSpeedTester(sampleUrls: []).getSampleUrls(), isEmpty);
  });

  test('ordinary DASH uses the selected quality and discards a previous video', () {
    final video = PlayUrlModel.fromJson({
      'dash': {
        'video': [
          {'id': 80, 'base_url': cosov},
          {'id': 64, 'base_url': akamai},
        ],
      },
    });
    expect(video.cdnTestUrls(video.dash!.video!.last), [akamai]);
    final next = PlayUrlModel.fromJson({
      'dash': {'video': [{'id': 80, 'base_url': cosov}]},
    });
    expect(next.cdnTestUrls(video.dash!.video!.last), [cosov]);
  });

  test('ordinary playback retries the selected DASH tracks using signed originals', () {
    final audio = cosov.replaceFirst('video.m4s', 'audio.m4s');
    final backupAudio = akamai.replaceFirst('video.m4s', 'audio.m4s');
    final source = PlayUrlModel.fromJson({
      'dash': {
        'video': [
          {'id': 80, 'base_url': cosov, 'backup_url': [akamai, akamai]},
          {'id': 64, 'base_url': mcdn},
        ],
        'audio': [
          {'id': 30280, 'base_url': audio, 'backup_url': [backupAudio]},
          {'id': 30216, 'base_url': mcdn},
        ],
      },
    });
    final selected = source.dash!.video!.firstWhere((item) => item.id == 80);
    expect(source.playbackBackups(
      selected: selected, audioId: 30280, videoUrl: cosov, audioUrl: audio,
    ), [
      (video: akamai, audio: backupAudio),
      (video: cosov, audio: backupAudio),
    ]);
    expect(source.playbackBackups(
      selected: selected, audioId: null, videoUrl: cosov, audioUrl: '',
    ), [(video: akamai, audio: '')]);
  });

  test('a muxed backup replaces only an entire single-segment video', () {
    final source = PlayUrlModel()..durl = [Durl(url: cosov, backupUrl: [akamai])];
    List<({String video, String? audio})> backups() => source.playbackBackups(
      selected: null, audioId: null, videoUrl: cosov, audioUrl: '',
    );
    expect(backups(), [(video: akamai, audio: '')]);
    source.durl!.add(Durl(url: mcdn));
    expect(backups(), isEmpty);
  });

  testWidgets('a stalled stream resumes at its position after buffer and seek progress stop',
      (tester) async {
    final watch = PlaybackStallWatch();
    addTearDown(watch.stop);
    final retries = <Duration>[];
    var position = const Duration(seconds: 35);
    var buffered = position;
    var seekRevision = 0;
    var playing = true;
    void start() => watch.start(
      () => playing
          ? (position: position, buffered: buffered, seekRevision: seekRevision)
          : null,
      retries.add,
    );
    start();
    buffered += const Duration(seconds: 2);
    await tester.pump(PlaybackStallWatch.interval);
    position = buffered;
    await tester.pump(PlaybackStallWatch.interval);
    seekRevision++;
    await tester.pump(PlaybackStallWatch.interval);
    expect(retries, isEmpty);
    await tester.pump(PlaybackStallWatch.interval);
    await tester.pump(PlaybackStallWatch.interval);
    expect(retries, [const Duration(seconds: 37)]);
    start();
    playing = false;
    await tester.pump(PlaybackStallWatch.interval);
    playing = true;
    start();
    watch.stop(); // Changed video before the interval elapsed.
    await tester.pump(PlaybackStallWatch.interval);
    expect(retries, hasLength(1));
  });

  test('a probe cannot attribute a fallback URL to a different mirror', () {
    expect(VideoUtils.cdnTestUrl([cosov], CDNService.akamai), isNull);
    expect(VideoUtils.cdnTestUrl([cosov, akamai], CDNService.akamai), akamai);
    expect(VideoUtils.cdnTestUrl([], CDNService.baseUrl), isNull);
    expect(VideoUtils.cdnTestUrl([cosov], CDNService.ali, preserveStreamUrls: true), isNull);
  });

  test('signed playback chooses a distinct backup and retains its signature', () {
    final urls = [cosov, cosov, akamai];
    expect(
      VideoUtils.getCdnUrl(
        urls,
        defaultCDNService: CDNService.backupUrl,
        applyCustomCDN: false,
        preserveStreamUrls: true,
      ),
      akamai,
    );
    expect(VideoUtils.originalCdnUrl(urls, CDNService.ali), isNull);
    expect(VideoUtils.originalCdnUrl([cosov], CDNService.backupUrl), isNull);
  });

  test('Akamai selects its signed backup without changing any bytes', () {
    expect(VideoUtils.getCdnUrl([cosov, akamai]), akamai);
  });

  test('Akamai keeps a signed primary URL', () {
    expect(VideoUtils.getCdnUrl([akamai, cosov]), akamai);
  });

  test('Akamai finds its backup after a relay URL', () {
    expect(VideoUtils.getCdnUrl([mcdn, cosov, akamai]), akamai);
  });

  test('missing Akamai backup preserves the original primary URL', () {
    expect(VideoUtils.getCdnUrl([cosov]), cosov);
    expect(VideoUtils.getCdnUrl([mcdn, cosov]), mcdn);
  });

  test('Akamai selects the signed audio backup too', () {
    expect(VideoUtils.getCdnUrl([cosov, akamai], isAudio: true), akamai);
  });

  test('disabled audio CDN still keeps the original audio mirror', () {
    VideoUtils.disableAudioCDN = true;
    expect(VideoUtils.getCdnUrl([cosov, akamai], isAudio: true), cosov);
    expect(VideoUtils.getCdnUrl([cosov, akamai]), akamai);
  });

  test('base and backup selection retain their existing behavior', () {
    expect(
      VideoUtils.getCdnUrl([
        mcdn,
        cosov,
        akamai,
      ], defaultCDNService: CDNService.baseUrl),
      mcdn,
    );
    expect(
      VideoUtils.getCdnUrl([
        mcdn,
        cosov,
        akamai,
      ], defaultCDNService: CDNService.backupUrl),
      cosov,
    );
  });

  test('other configured mirrors retain their existing behavior', () {
    expect(
      VideoUtils.getCdnUrl([cosov, akamai], defaultCDNService: CDNService.ali),
      Uri.parse(cosov).replace(host: CDNService.ali.host).toString(),
    );
  });

  test('Akamai hostname must match exactly', () {
    const lookalike =
        'https://upos-hz-mirrorakam.akamaized.net.example.com/video.m4s';
    expect(VideoUtils.getCdnUrl([cosov, lookalike, akamai]), akamai);
    expect(VideoUtils.getCdnUrl([cosov, lookalike]), cosov);
  });
}
