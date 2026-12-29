import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/pages/skins/package.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List pack(Map<String, List<int>> entries) {
  final zip = Archive();
  for (final e in entries.entries) {
    zip.addFile(ArchiveFile.bytes(e.key, e.value));
  }
  return ZipEncoder().encodeBytes(zip);
}

void main() {
  test('theme ZIP maps selected icons and ignores unrelated files', () {
    final skin = parseSkin(
      pack({
        'head_bg.png': [1],
        'tail_icon_selected_dynamic.png': [2],
        'head_myself_squared_bg.jpg': [3],
        'tail_icon_pub_btn_bg.png': [4],
        'other.js': [5],
      }),
      '主题',
    );
    expect(skin.available, {'top', 'icons', 'profile', 'publish'});
    expect(skin.images['icon_following_selected'], [2]);
  });
  test('v1 manifest honors declared paths and colors', () {
    final skin = parseSkin(
      pack({
        'skin-manifest.json': utf8.encode(
          '{"displayName":"云朵","assets":{"topAtmosphere":"assets/cloud.png"},"colors":{"bottomBarTrimTint":"#AABBCC"}}',
        ),
        'assets/cloud.png': [1],
      }),
      'file',
    );
    expect(skin.name, '云朵');
    expect(skin.available, {'top', 'bar'});
    expect(skin.colors['bar'], 0xffaabbcc);
  });
  test('suit JSON resolves nested package link', () {
    expect(
      packageLink({
        'data': [
          {
            'properties': {'package_url': 'link'},
          },
        ],
      }),
      'link',
    );
  });
  test('reject unsafe, empty or unknown packages', () {
    for (final data in [
      pack({
        '../head_bg.png': [1],
      }),
      pack({
        'other.exe': [1],
      }),
      Uint8List(0),
    ]) {
      expect(() => parseSkin(data, 'invalid'), throwsA(isA<FormatException>()));
    }
  });
}
