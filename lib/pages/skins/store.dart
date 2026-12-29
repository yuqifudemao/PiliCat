import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:PiliPlus/utils/path_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:PiliPlus/pages/skins/package.dart';

class InstalledSkin {
  final String id, name;
  final Set<String> keys, enabled;
  final Map<String, int> colors;
  InstalledSkin(this.id, this.name, this.keys, this.colors, this.enabled);
  Set<String> get available => {...keys.map(partOf), ...colors.keys};
  File file(String key) => File(p.join(skins.root, id, '$key.img'));
  Map toJson() => {
    'id': id,
    'name': name,
    'keys': keys.toList(),
    'colors': colors,
    'enabled': enabled.toList(),
  };
  factory InstalledSkin.load(Map m) => InstalledSkin(
    m['id'],
    m['name'],
    Set<String>.from(m['keys']),
    Map<String, int>.from(m['colors']),
    Set<String>.from(m['enabled']),
  );
}

final skins = SkinStore();

class SkinStore extends ChangeNotifier {
  String get root => p.join(appSupportDirPath, 'ui_skins');
  File get _index => File(p.join(root, 'index.json'));
  List<InstalledSkin> items = [];
  InstalledSkin? current;
  bool busy = false;
  Future<void> init() async {
    try {
      if (!_index.existsSync()) return;
      final m = jsonDecode(await _index.readAsString());
      final restored = (m['items'] as List)
          .map((e) => InstalledSkin.load(e))
          .where((s) => RegExp(r'^\d+$').hasMatch(s.id))
          .toList();
      items = restored;
      current = items.where((e) => e.id == m['active']).firstOrNull;
    } catch (e) {
      debugPrint('Skin settings unavailable: $e');
    }
  }

  Future<void> _save(List<InstalledSkin> list, InstalledSkin? active) async {
    final tmp = File('${_index.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({'items': list, 'active': active?.id}),
      flush: true,
    );
    await tmp.rename(_index.path);
    items = list;
    current = active;
    notifyListeners();
  }

  Future<void> update(
    InstalledSkin? old,
    SkinData? draft,
    Set<String> enabled,
  ) async {
    if (busy) throw StateError('正在保存');
    busy = true;
    Directory? fresh;
    try {
      if (draft == null && old == null) {
        await _save(items, null);
        return;
      }
      final skin = InstalledSkin(
        old?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        draft?.name ?? old!.name,
        draft?.images.keys.toSet() ?? old!.keys,
        draft?.colors ?? old!.colors,
        Set.of(enabled),
      );
      if (draft != null) {
        fresh = await Directory(p.join(root, skin.id)).create(recursive: true);
        for (final e in draft.images.entries) {
          await skin.file(e.key).writeAsBytes(e.value);
        }
      }
      await _save([skin, ...items.where((e) => e.id != skin.id)], skin);
    } catch (_) {
      await fresh?.delete(recursive: true);
      rethrow;
    } finally {
      busy = false;
    }
  }

  Future<void> remove(InstalledSkin s) async {
    if (busy) return;
    busy = true;
    try {
      await _save(
        items.where((e) => e.id != s.id).toList(),
        current == s ? null : current,
      );
      final dir = Directory(p.join(root, s.id));
      if (dir.existsSync()) await dir.delete(recursive: true);
    } finally {
      busy = false;
    }
  }
}

Future<void> validateImages(Iterable<Uint8List> images) async {
  for (final bytes in images) {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final image = await ui.ImageDescriptor.encoded(buffer);
      try {
        if (image.width <= 0 ||
            image.height <= 0 ||
            image.width > 8192 ||
            image.height > 8192 ||
            image.width * image.height > 16000000)
          throw const FormatException('图片尺寸过大');
      } finally {
        image.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }
}

Widget skinIcon(String id, Widget fallback, {bool selected = false}) =>
    ListenableBuilder(
      listenable: skins,
      child: fallback,
      builder: (context, child) {
        final s = skins.current;
        if (s == null || !s.enabled.contains(partOf(id))) return child!;
        final key = selected && s.keys.contains('${id}_selected')
            ? '${id}_selected'
            : id;
        if (!s.keys.contains(key)) return child!;
        return Image.file(
          s.file(key),
          width: 32,
          height: 26,
          cacheWidth: 128,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => child!,
        );
      },
    );

DecorationImage? skinImage(InstalledSkin s, String key) => s.keys.contains(key)
    ? DecorationImage(
        image: ResizeImage.resizeIfNeeded(1200, null, FileImage(s.file(key))),
        fit: BoxFit.cover,
        opacity: key == 'profile' ? 0.48 : 0.72,
        onError: (_, _) {},
      )
    : null;

Widget skinSurface(String key, Widget child, {bool replace = false}) =>
    ListenableBuilder(
      listenable: skins,
      child: child,
      builder: (context, child) {
        final s = skins.current;
        if (s == null || !s.enabled.contains(key)) return child!;
        if (replace)
          return Image.file(
            s.file(key),
            width: double.infinity,
            height: double.infinity,
            fit: BoxFit.cover,
            cacheWidth: 1200,
            errorBuilder: (_, _, _) => child!,
          );
        return DecoratedBox(
          decoration: BoxDecoration(
            color: s.colors[key] == null
                ? null
                : Color(s.colors[key]!).withValues(alpha: 0.55),
            borderRadius: key == 'search' ? BorderRadius.circular(25) : null,
            image: skinImage(s, key),
          ),
          child: child,
        );
      },
    );
