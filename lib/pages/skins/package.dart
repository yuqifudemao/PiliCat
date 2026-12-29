// BiliPai skin-manifest v1 and Bilibili theme ZIP compatibility.
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

const maxPackage = 24 * 1024 * 1024;
const parts = {
  'top': '首页顶图',
  'tabs': '首页标签栏',
  'search': '搜索框',
  'bar': '底栏背景',
  'icons': '导航图标',
  'profile': '我的与个人空间',
  'publish': '动态发布',
};
const _stems = {
  'top': ['head_bg', 'top_atmosphere'],
  'tabs': ['head_tab_bg'],
  'bar': ['tail_bg', 'bottom_trim'],
  'profile': ['head_myself_bg', 'head_myself_squared_bg', 'side_bg'],
  'publish': ['tail_icon_pub_btn_bg', 'tail_icon_selected_pub_btn_bg'],
  'search': ['search_capsule'],
};
const _manifestKeys = {
  'top': ['topAtmosphere'],
  'tabs': ['homeTopTabBackground'],
  'bar': ['bottomBarTrim'],
  'profile': [
    'homeProfileBackground',
    'homeProfileSquaredBackground',
    'homeSideBackground',
  ],
  'publish': ['dynamicPublishIcon', 'dynamicPublishSelectedIcon'],
  'search': ['searchCapsuleBackground'],
};
const iconNames = {'home': 'main', 'following': 'dynamic', 'profile': 'myself'};
String partOf(String key) => key.startsWith('icon_') ? 'icons' : key;

class SkinData {
  final String name;
  final Map<String, Uint8List> images;
  final Map<String, int> colors;
  SkinData(this.name, this.images, this.colors);
  Set<String> get available => {...images.keys.map(partOf), ...colors.keys};
}

class _Limited extends OutputMemoryStream {
  final int limit;
  _Limited(this.limit);
  void check(int total) {
    if (total > limit) throw const FormatException('装扮解压超限');
  }

  @override
  void reserve(int total) {
    check(total);
    super.reserve(total);
  }

  @override
  void writeStream(InputStream stream) {
    check(length + stream.length);
    super.writeStream(stream);
  }

  @override
  void writeByte(int value) {
    check(length + 1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    check(this.length + (length ?? bytes.length));
    super.writeBytes(bytes, length: length);
  }
}

String? packageLink(dynamic obj) {
  if (obj is Map) {
    final link = obj['package_url'] ?? obj['packageUrl'];
    if (link is String && link.isNotEmpty) return link;
    return packageLink(obj.values);
  }
  if (obj is Iterable) {
    for (final e in obj) {
      final link = packageLink(e);
      if (link != null) return link;
    }
  }
  return null;
}

Map readJson(Uint8List bytes) {
  if (bytes.length > 1024 * 1024) throw const FormatException('装扮 JSON 过大');
  dynamic obj = jsonDecode(utf8.decode(bytes));
  if (obj is List && obj.isNotEmpty) obj = obj.first;
  if (obj is! Map) throw const FormatException('无效装扮 JSON');
  return obj;
}

SkinData parseSkin(Uint8List bytes, String fallback, {bool nested = false}) {
  if (bytes.isEmpty || bytes.length > maxPackage)
    throw const FormatException('装扮包为空或超过 24 MB');
  final files = <String, ArchiveFile>{};
  var remaining = 40 * 1024 * 1024;
  Uint8List read(ArchiveFile file) {
    if (file.size > remaining || file.size > maxPackage)
      throw const FormatException('装扮解压超限');
    final out = _Limited(file.size);
    file.writeContent(out);
    if (out.length != file.size) throw const FormatException('装扮文件不完整');
    remaining -= file.size;
    return out.getBytes();
  }

  Map meta = {};
  if (bytes.first == 0x50) {
    final zip = ZipDecoder().decodeBytes(bytes, throwOnError: true);
    if (zip.length > 512) throw const FormatException('装扮文件过多');
    for (final f in zip) {
      final path = f.name.replaceAll('\\', '/').toLowerCase();
      if (path.startsWith('/') ||
          path.split('/').contains('..') ||
          f.isSymbolicLink)
        throw const FormatException('无效装扮路径');
      if (f.isFile && !path.contains('__macosx/')) files[path] = f;
    }
    for (final key in ['skin-manifest.json', 'theme.json', 'data.json']) {
      final f = files[key];
      if (f != null) {
        meta = readJson(read(f));
        break;
      }
    }
    if (!nested && !files.containsKey('skin-manifest.json')) {
      for (final f in files.entries) {
        if (f.key.endsWith('_package.zip') || f.key == 'package.zip') {
          return parseSkin(
            read(f.value),
            meta['name']?.toString() ?? fallback,
            nested: true,
          );
        }
      }
    }
  } else {
    meta = readJson(bytes);
  }
  if (meta['formatVersion'] != null && meta['formatVersion'] != 1)
    throw const FormatException('仅支持 v1 装扮包');
  final name = (meta['displayName'] ?? meta['name'] ?? fallback)
      .toString()
      .trim();
  final images = <String, Uint8List>{};
  final colors = <String, int>{};
  final assets = meta['assets'] is Map ? meta['assets'] as Map : const {};
  final icons = assets['bottomBarIcons'] is Map
      ? assets['bottomBarIcons'] as Map
      : const {};
  void add(String key, List<dynamic> paths, List<String> stems) {
    final options = [
      for (final path in paths)
        if (path is String) path.toLowerCase(),
      for (final stem in stems)
        for (final ext in ['png', 'jpg', 'webp', 'jpeg']) '$stem.$ext',
    ];
    for (final path in options) {
      if (!RegExp(r'\.(png|jpe?g|webp)$').hasMatch(path)) continue;
      final f =
          files[path] ??
          files.entries
              .where((e) => e.key.endsWith('/$path'))
              .firstOrNull
              ?.value;
      if (f != null && f.size > 0) {
        if (f.size > 8 * 1024 * 1024)
          throw const FormatException('单张图片超过 8 MB');
        images[key] = read(f);
        return;
      }
    }
  }

  for (final e in _stems.entries) {
    add(e.key, [for (final k in _manifestKeys[e.key]!) assets[k]], e.value);
  }
  for (final e in iconNames.entries) {
    for (final selected in [false, true]) {
      final id = e.key + (selected ? '_selected' : '');
      add(
        'icon_$id',
        [icons[id]],
        ['tail_icon_${selected ? 'selected_' : ''}${e.value}', 'icon_$id'],
      );
    }
  }
  final palette = meta['colors'] ?? meta['properties'] ?? meta;
  if (palette is Map) {
    for (final e in {
      'top': 'topAtmosphereTint',
      'bar': 'bottomBarTrimTint',
      'search': 'searchCapsuleTint',
    }.entries) {
      final v =
          palette[e.value] ??
          (e.key == 'top'
              ? palette['color_second_page']
              : e.key == 'bar'
              ? palette['tail_color']
              : null);
      if (v is String && RegExp(r'^#?[a-fA-F0-9]{6}$').hasMatch(v))
        colors[e.key] =
            0xff000000 | int.parse(v.replaceFirst('#', ''), radix: 16);
    }
  }
  if (images.isEmpty && colors.isEmpty)
    throw const FormatException('未找到可用的图片或配色');
  return SkinData(name.isEmpty ? fallback : name, images, colors);
}
