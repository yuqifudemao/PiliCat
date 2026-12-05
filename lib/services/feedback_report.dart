import 'dart:convert';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/services/playback_diagnostics.dart';
import 'package:catcher_2/catcher_2.dart';

abstract final class FeedbackReport {
  static const repository = 'yuqifudemao/PiliCat-Feedback';
  static const pages = {
    '/home': '首页',
    '/videoV': '视频',
    '/setting': '设置',
    '/aiSetting': 'AI 设置',
    '/search': '搜索',
    '/searchResult': '搜索结果',
    '/dynamicDetail': '动态详情',
    '/liveRoom': '直播间',
    '/favDetail': '收藏夹',
    '/history': '历史记录',
  };

  static final _timing = RegExp(
    r'^(播放地址已获取|播放地址获取失败|请求播放地址异常|媒体打开调用完成|缓冲结束|备用首包|跳转后进度恢复) · (\d{1,9}) ms$',
  );
  static final _playerError = RegExp(
    r'^播放器错误 · (HTTP [45]\d{2}|TLS 握手中断 \(-0x7280\)|TLS 错误|TCP 读取失败|'
    r'连接超时|DNS 解析失败|解码器打开失败|媒体地址打开失败|其他播放器错误)$',
  );
  static final _buffer = RegExp(
    r'^节点 (MCDN|Akamai|腾讯|阿里|B站|兼容|其他) · 缓存 (未知|\d{1,8})ms · 下载 (未知|\d{1,9}) KiB/s$',
  );
  static final _relay = RegExp(
    r'^兼容读取 · (视频|音频) · (TLS 失败|连接失败|HTTP [2-5]\d{2})$',
  );
  static final _seek = RegExp(
    r'^跳转开始 · 剩余备用 \d{1,3} 条$|^跳转超时 · (切换备用线路|无可重载媒体|原线路重载)$',
  );
  static final _frame = RegExp(
    r'\(package:((?:PiliPlus|get|flutter)/[a-zA-Z0-9_/.-]+\.dart:\d+(?::\d+)?)\)',
  );

  // Reconstruct known fields only. Even a normal exception may contain a URL.
  static String? event(String value) {
    if (_relay.hasMatch(value)) return value;
    if (_playerError.hasMatch(value) || _buffer.hasMatch(value) || _seek.hasMatch(value)) {
      return value;
    }
    const labels = [
      '启用兼容读取', '兼容读取超时', '兼容读取启动失败', '兼容读取播放成功',
      '备用探测失败', '跳转重载失败',
      '开始缓冲', '请求开始播放', '备用播放地址已用尽', '重试当前 CDN',
      '播放器打开媒体异常', '备用 CDN 打开失败', '播放中读流中断，尝试备用 CDN',
      'AI 语音', '整集抽帧不可用', '播放器错误', '请求播放地址', '打开媒体',
      '切换备用 CDN', '播放与缓冲进度均停滞', '检测到播放进度推进',
    ];
    final timing = _timing.firstMatch(value);
    if (timing != null) return '${timing[1]} ${timing[2]} ms';
    for (final label in labels) {
      if (value == label || value.startsWith('$label · ')) {
        final number = RegExp(r' · (?:开始播放后 )?(\d{1,8} (?:秒|ms)|\d{1,3}/\d{1,3})(?: · |$)').firstMatch(value);
        return number == null ? label : '$label ${number[1]}';
      }
    }
    for (final page in pages.values) {
      if (value == '进入$page' || value == '退出$page') return value;
    }
    return null;
  }

  static String exception(String error, String stack) {
    final category = const [
      'Null check operator used on a null value', 'RangeError', 'StateError',
      'Bad state', 'DioException', 'SocketException', 'TimeoutException',
      'FormatException', 'PlatformException', 'LateInitializationError',
      'HttpException', 'HandshakeException', 'ClientException',
      'MissingPluginException', 'FlutterError', 'ArgumentError', 'Assertion failed',
      'Invalid argument', 'Unsupported operation', 'Connection refused',
      'Concurrent modification', 'A RenderFlex overflowed', 'Looking up a deactivated widget',
      'setState() called after dispose', 'Bad certificate', 'FileSystemException',
      'NoSuchMethodError', 'type ', 'RenderFlex overflowed',
    ].firstWhere(error.startsWith, orElse: () => '其他异常');
    final locations = _frame.allMatches(stack).map((m) => m[1]!)
        .where((location) => location.length <= 140).take(5);
    return [category, ...locations].join('\n');
  }

  static Future<String> _lastError(DateTime now) async {
    try {
      final file = await LoggerUtils.getLogsPath();
      final size = await file.length();
      final start = size > 262144 ? size - 262144 : 0;
      final bytes = await file.openRead(start, size).expand((b) => b).toList();
      final lines = utf8.decode(bytes, allowMalformed: true).split('\n');
      for (final line in lines.reversed) {
        if (line.trim().isEmpty) continue;
        try {
          final report = Report.fromJson(jsonDecode(line));
          final age = now.difference(report.dateTime);
          if (age.isNegative || age > const Duration(days: 1)) continue;
          return '最近异常 ${report.dateTime.toLocal()}\n'
              '${exception(report.error.toString(), report.stackTrace.toString())}';
        } catch (_) {
          // A write in progress can leave a partial line.
        }
      }
      return '近 24 小时未读到异常';
    } catch (_) {
      return '异常日志暂时无法读取';
    }
  }

  static Future<String> collect() async {
    final now = DateTime.now();
    final recent = <String>[];
    for (final line in PlaybackDiagnostics.entries.value.reversed) {
      final separator = line.indexOf('  ');
      if (separator < 1) continue;
      final time = DateTime.tryParse(line.substring(0, separator));
      if (time == null || time.isAfter(now) ||
          now.difference(time) > const Duration(days: 1)) continue;
      final label = event(line.substring(separator + 2));
      if (label == null) continue;
      recent.add('${time.toLocal().toString().substring(5, 19)} $label');
      if (recent.length == 28) break;
    }
    return [
      'PiliCat ${BuildConfig.versionName}+${BuildConfig.versionCode} · $now',
      await _lastError(now),
      if (recent.isEmpty) '暂无近期事件' else '近期事件（本地时间）',
      ...recent.reversed,
    ].join('\n');
  }

  static Uri draft(String category, String body) => Uri.https(
    'github.com', '/$repository/issues/new',
    {'title': '[PiliCat ${BuildConfig.versionCode}] $category', 'body': body},
  );
}
