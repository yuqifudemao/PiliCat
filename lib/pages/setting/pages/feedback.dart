import 'package:PiliPlus/services/feedback_report.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class FeedbackPage extends StatefulWidget {
  const FeedbackPage({super.key});

  static void open(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => const FeedbackPage(),
    ));
  }

  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  final _report = FeedbackReport.collect();
  String _category = '使用异常';

  Future<void> _open(String body) async {
    final uri = FeedbackReport.draft(_category, body);
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Keep the preview available for copying when no browser is installed.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未能打开 GitHub，可复制报告后手动提交')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('问题反馈')),
      body: FutureBuilder<String>(
        future: _report,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Text('读取失败，请返回后重试'));
          final body = snapshot.data;
          if (body == null) return const Center(child: CircularProgressIndicator());
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('选择最接近的情况，也可以直接继续。'),
              Wrap(
                spacing: 8,
                children: [
                  for (final item in const ['使用异常', '播放卡顿', '闪退或报错', 'AI 功能', '日常记录'])
                    ChoiceChip(
                      label: Text(item),
                      selected: item == _category,
                      onSelected: (_) => setState(() => _category = item),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('仅限有仓库权限的账号。打开草稿会将下方内容传给 GitHub，浏览器可能保留链接。确认仓库标有 Private 后，点 Create 提交，可在提交前编辑。'),
              const SelectableText(FeedbackReport.repository),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => _open(body),
                icon: const Icon(Icons.open_in_new),
                label: const Text('打开 GitHub 反馈草稿'),
              ),
              TextButton(onPressed: () => Utils.copyText(body), child: const Text('复制报告')),
              SelectableText(body),
            ],
          );
        },
      ),
    );
  }
}
