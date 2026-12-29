import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:PiliPlus/pages/skins/package.dart';
import 'package:PiliPlus/pages/skins/store.dart';

Uri skinUri(String value) {
  final u = Uri.parse(value);
  final ok =
      u.host.endsWith('.hdslb.com') && u.path.startsWith('/bfs/') ||
      u.host == 'raw.githubusercontent.com' &&
          u.path.startsWith('/Rovniced/bilibili-skin/');
  if (!ok ||
      u.userInfo.isNotEmpty ||
      u.hasPort ||
      !['https', 'http'].contains(u.scheme))
    throw const FormatException('请从可信来源下载 ZIP 后导入');
  return u.replace(scheme: 'https');
}

Future<Uint8List> download(String url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);
  try {
    final request = await client.getUrl(skinUri(url));
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 12));
    if (response.statusCode != 200 || response.contentLength > maxPackage)
      throw const FormatException('下载失败或装扮包过大');
    final data = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 10))) {
      if (data.length + chunk.length > maxPackage)
        throw const FormatException('超过 24 MB');
      data.add(chunk);
    }
    return data.takeBytes();
  } finally {
    client.close(force: true);
  }
}

class SkinsPage extends StatefulWidget {
  const SkinsPage({super.key, this.online = false});
  final bool online;
  @override
  State<SkinsPage> createState() => _SkinsPageState();
}

class _SkinsPageState extends State<SkinsPage> {
  bool loading = false;
  String query = '';
  late final catalog = rootBundle
      .loadString('assets/skin_catalog.json')
      .then((s) => (jsonDecode(s)['themes'] as List).cast<Map>());
  Future<void> run(Future<void> Function() task) async {
    if (loading) return;
    setState(() => loading = true);
    try {
      await task();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is FormatException ? e.message : '装扮读取失败，请检查文件或网络后重试',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> preview({SkinData? data, InstalledSkin? old}) async {
    if (data != null) await validateImages(data.images.values);
    if (!mounted) return;
    final selected = await Navigator.of(
      context,
    ).push<Set<String>>(MaterialPageRoute(builder: (_) => _Preview(data, old)));
    if (selected == null || !mounted) return;
    await skins.update(old, data, selected);
    if (mounted && widget.online) Navigator.pop(context);
  }

  Future<void> importFile() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return;
    final file = files.first.xFile;
    if (await file.length() > maxPackage)
      throw const FormatException('装扮包不能超过 24 MB');
    final name = file.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
    var bytes = await file.readAsBytes();
    if (bytes.isNotEmpty && bytes.first != 0x50) {
      final link = packageLink(readJson(bytes));
      if (link != null) {
        final uri = skinUri(link);
        if (!mounted ||
            !await confirm('下载关联装扮包？', '此 JSON 引用了 ${uri.host} 上的装扮包。', '下载'))
          return;
        bytes = await download(link);
      }
    }
    await preview(data: await compute(_parse, (bytes, name)));
  }

  static SkinData _parse((Uint8List, String) pair) =>
      parseSkin(pair.$1, pair.$2);
  Future<void> online(Map entry) async {
    for (final url in [
      entry['packageUrlCdn'],
      entry['packageZipUrl'],
    ].whereType<String>()) {
      SkinData skin;
      try {
        skin = await compute(_parse, (
          await download(url),
          entry['name'] as String,
        ));
      } catch (_) {
        if (!mounted) return;
        continue;
      }
      await preview(data: skin);
      return;
    }
    throw const FormatException('暂时无法加载该装扮，可稍后重试或导入本地包');
  }

  Future<bool> confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.online ? '在线装扮' : '界面装扮'),
      bottom: loading
          ? const PreferredSize(
              preferredSize: Size.fromHeight(3),
              child: LinearProgressIndicator(),
            )
          : null,
    ),
    body: SafeArea(
      child: AbsorbPointer(
        absorbing: loading,
        child: widget.online
            ? _catalog()
            : ListenableBuilder(
                listenable: skins,
                builder: (_, _) => ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Card(
                      child: Column(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.cloud_outlined),
                            title: const Text('在线装扮'),
                            subtitle: const Text('浏览装扮，预览后安装'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const SkinsPage(online: true),
                              ),
                            ),
                          ),
                          ListTile(
                            leading: const Icon(Icons.file_open_outlined),
                            title: const Text('导入装扮包'),
                            subtitle: const Text(
                              '.bpskin、主题 ZIP 和装扮 JSON · 上限 24 MB',
                            ),
                            onTap: () => run(importFile),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        skins.items.isEmpty
                            ? '尚未安装装扮，当前使用默认外观'
                            : '已安装 · ${skins.items.length} 套',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    for (final s in skins.items)
                      Card(
                        child: Column(
                          children: [
                            SwitchListTile(
                              title: Text(s.name),
                              subtitle: Text(
                                s.enabled.map((k) => parts[k]).join(' · '),
                              ),
                              value: s == skins.current,
                              onChanged: (on) => run(
                                () => skins.update(
                                  on ? s : null,
                                  null,
                                  s.enabled,
                                ),
                              ),
                            ),
                            Wrap(
                              children: [
                                TextButton.icon(
                                  icon: const Icon(Icons.visibility_outlined),
                                  label: const Text('预览与部件设置'),
                                  onPressed: () => run(() => preview(old: s)),
                                ),
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: Theme.of(context)
                                        .colorScheme
                                        .error,
                                  ),
                                  icon: const Icon(Icons.delete_outline),
                                  label: const Text('删除'),
                                  onPressed: () => run(() async {
                                    if (await confirm(
                                      '删除装扮？',
                                      '将从本机移除「${s.name}」。',
                                      '删除',
                                    ))
                                      await skins.remove(s);
                                  }),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
      ),
    ),
  );
  Widget _catalog() => FutureBuilder<List<Map>>(
    future: catalog,
    builder: (context, snap) {
      if (snap.hasError) return const Center(child: Text('目录读取失败'));
      if (!snap.hasData)
        return const Center(child: CircularProgressIndicator());
      final list = snap.data!
          .where((e) => e['name'].toString().toLowerCase().contains(query))
          .toList();
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: '搜索 ${snap.data!.length} 套装扮',
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
            ),
          ),
          const Text('目录来自 BiliPai · Rovniced，点选下载预览'),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('没有匹配的装扮'))
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          mainAxisExtent: 198,
                          crossAxisSpacing: 6,
                          mainAxisSpacing: 6,
                        ),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final e = list[i];
                      final color = int.tryParse(
                        e['colorSecondPage'].toString().replaceFirst('#', ''),
                        radix: 16,
                      );
                      final backup = ColoredBox(
                        color: color == null
                            ? Theme.of(context).colorScheme.secondaryContainer
                            : Color(0xff000000 | color),
                        child: const Center(
                          child: Icon(Icons.palette_outlined, size: 40),
                        ),
                      );
                      return Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => run(() => online(e)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: e['previewUrl'] == null
                                    ? backup
                                    : Image.network(
                                        e['previewUrl'],
                                        fit: BoxFit.cover,
                                        alignment: Alignment.topCenter,
                                        cacheWidth: 360,
                                        errorBuilder: (_, _, _) => backup,
                                        frameBuilder: (_, child, frame, _) =>
                                            frame == null ? backup : child,
                                      ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: Text(
                                  e['name'],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      );
    },
  );
}

class _Preview extends StatefulWidget {
  final SkinData? data;
  final InstalledSkin? old;
  const _Preview(this.data, this.old);
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  late final available = widget.data?.available ?? widget.old!.available;
  late final selected = Set<String>.of(widget.old?.enabled ?? available);
  int tab = 0;
  Widget pane(String key, Widget child, {double height = 60}) {
    final data = widget.data;
    final old = widget.old;
    final visible = selected.contains(partOf(key));
    final bytes = data?.images[key];
    final tint = (data?.colors ?? old?.colors)?[key];
    final color = visible && tint != null
        ? Color(tint)
        : Theme.of(context).colorScheme.surfaceContainer;
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: color),
          if (visible && bytes != null)
            Image.memory(bytes, cacheWidth: 700, fit: BoxFit.cover)
          else if (visible && old != null && old.keys.contains(key))
            Image.file(
              old.file(key),
              cacheWidth: 700,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox(),
            ),
          child,
        ],
      ),
    );
  }

  Widget icon(String id, IconData fallback) {
    if (!selected.contains(partOf(id))) return Icon(fallback);
    final data = widget.data;
    final old = widget.old;
    final keys = data?.images.keys ?? old!.keys;
    if (keys.contains('${id}_selected') &&
        id == 'icon_${iconNames.keys.elementAt(tab)}')
      id += '_selected';
    if (!keys.contains(id)) return Icon(fallback);
    return data != null
        ? Image.memory(data.images[id]!, width: 36)
        : Image.file(
            old!.file(id),
            width: 36,
            errorBuilder: (_, _, _) => Icon(fallback),
          );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.data?.name ?? widget.old!.name)),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: selected.isEmpty
              ? null
              : () => Navigator.pop(context, selected),
          child: Text(widget.old == null ? '安装并启用' : '保存并启用'),
        ),
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              pane(
                'top',
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: pane('search', const Center(child: Text('搜索视频'))),
                  ),
                ),
              ),
              pane(
                'tabs',
                const Center(child: Text('直播      推荐      热门')),
                height: 36,
              ),
              pane(
                'profile',
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    const CircleAvatar(child: Icon(Icons.person)),
                    icon('publish', Icons.add_circle_outline),
                  ],
                ),
                height: 118,
              ),
              pane(
                'bar',
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (var i = 0; i < 3; i++)
                      IconButton(
                        onPressed: () => setState(() => tab = i),
                        icon: icon(
                          'icon_${iconNames.keys.elementAt(i)}',
                          [Icons.home, Icons.explore, Icons.person][i],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text('部件预览 · 可点底栏切换图标状态'),
        ),
        for (final k in parts.keys)
          if (available.contains(k))
            SwitchListTile(
              title: Text(parts[k]!),
              value: selected.contains(k),
              onChanged: (v) => setState(() {
                if (v) {
                  selected.add(k);
                } else {
                  selected.remove(k);
                }
              }),
            ),
      ],
    ),
  );
}
