import 'package:flutter/material.dart';
import 'controller.dart';
import 'model.dart';
import 'sheets.dart';
import 'widgets.dart';

/// 管理本地和网络音源。曲目数统计各音源的可用歌曲，出现问题时优先展示错误提示。
class SourcesTab extends StatelessWidget {
  const SourcesTab(this.c, {super.key});
  final MusicController c;
  void _browse([Source? source]) => c.browseSource(source?.id);

  @override
  Widget build(BuildContext context) {
    final pad = inset(context);
    final counts = <String, int>{};
    for (final track in c.tracks.values.where((t) => t.available)) {
      counts.update(track.sourceId, (n) => n + 1, ifAbsent: () => 1);
    }
    return Column(
      children: [
        TopBar(c, '音源'),
        Expanded(
          child: ListView(
            primary: false,
            key: const PageStorageKey('sources'),
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: EdgeInsets.only(left: pad, right: pad - 8, bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '已启用 ${c.sources.values.where((e) => e.enabled).length} 个音源',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _browse(),
                      child: const Text('查看曲库'),
                    ),
                  ],
                ),
              ),
              if (c.sources.isEmpty)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  child: _card(
                    context,
                    menuItem(
                      context,
                      'phone',
                      '本地音乐',
                      () => c.importLocal(),
                      sub: '从设备中选择歌曲',
                    ),
                  ),
                ),
              for (final s in c.sources.values)
                Padding(
                  padding: EdgeInsets.fromLTRB(pad, 0, pad, 12),
                  child: _card(
                    context,
                    ListTile(
                      minTileHeight: 80,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                      ),
                      leading: Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: accent(context).withValues(alpha: .09),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        alignment: Alignment.center,
                        child: Glyph(
                          s.remote
                              ? 'cloud'
                              : s.tree.isEmpty
                              ? 'phone'
                              : 'folder',
                          color: accent(context),
                        ),
                      ),
                      title: Text(
                        s.name,
                        maxLines: 1,
                        style: single.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        s.problem.isEmpty
                            ? '${counts[s.id] ?? 0} 首歌曲${s.enabled ? '' : ' · 已停用'}'
                            : s.problem,
                        style: TextStyle(
                          fontSize: 13,
                          color: s.problem.isEmpty
                              ? muted(context)
                              : accent(context),
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Switch(
                        value: s.enabled,
                        onChanged: (_) => c.toggleSource(s),
                      ),
                      onTap: () => _details(context, s),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 18, pad, 4),
                child: const Text(
                  '添加音乐',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
              phoneScanItem(context, c, c.scanPhone),
              menuItem(
                context,
                'file',
                '导入本地歌曲',
                () => c.importLocal(),
                sub: '可多选音频、配图及 LRC 文件',
              ),
              menuItem(
                context,
                'folder',
                '导入音乐文件夹',
                () => c.importLocal(tree: true),
                sub: '保留子文件夹分类',
              ),
              menuItem(
                context,
                'link',
                '添加网络音源',
                () => showNetwork(context, c),
                sub: '音频直链或 M3U 播放列表',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card(BuildContext context, Widget child) => Material(
    color: Theme.of(context).colorScheme.surfaceContainer,
    clipBehavior: Clip.antiAlias,
    borderRadius: BorderRadius.circular(17),
    child: child,
  );
  Future<void> _details(BuildContext context, Source s) async {
    final action = await panel<String>(
      context,
      c,
      s.name,
      (ctx) => ListView(
        shrinkWrap: true,
        children: [
          if (s.enabled)
            menuItem(ctx, 'lib', '查看曲库', () => Navigator.pop(ctx, 'library')),
          if (s.remote || s.tree.isNotEmpty)
            menuItem(
              ctx,
              'repeat',
              '重新同步',
              () => Navigator.pop(ctx, 'sync'),
              sub: s.remote ? Uri.tryParse(s.url)?.host : null,
            ),
          if (s.id == phoneSourceId)
            phoneScanItem(ctx, c, () => Navigator.pop(ctx, 'scan'))
          else if (!s.remote)
            menuItem(
              ctx,
              s.tree.isEmpty ? 'file' : 'folder',
              '重新选择',
              () => Navigator.pop(ctx, 'select'),
              sub: s.problem.isEmpty ? '通过系统文件选择器授权访问' : s.problem,
            ),
          menuItem(
            ctx,
            'source',
            s.enabled ? '停用音源' : '启用音源',
            () => Navigator.pop(ctx, 'toggle'),
            sub: '停用后仍保留歌单和收藏',
          ),
        ],
      ),
    );
    switch (action) {
      case 'library':
        _browse(s);
      case 'scan':
        await c.scanPhone();
      case 'sync':
        if (s.remote) {
          final problem = await c.addNetwork(s.url, s.name, refresh: s);
          if (problem != null) c.notice(problem);
        } else {
          await c.importLocal(refresh: s);
        }
      case 'select':
        await c.importLocal(tree: s.tree.isNotEmpty, reselect: s);
      case 'toggle':
        await c.toggleSource(s);
    }
  }
}

/// 打开 HTTPS 音频直链或 M3U 的导入表单。面板关闭时返回，已提交的导入仍会继续。
Future<void> showNetwork(BuildContext context, MusicController c) async {
  await panel<void>(context, c, '添加网络音源', (ctx) => _NetworkForm(c));
}

class _NetworkForm extends StatefulWidget {
  const _NetworkForm(this.c);
  final MusicController c;
  @override
  State<_NetworkForm> createState() => _NetworkFormState();
}

class _NetworkFormState extends State<_NetworkForm> {
  final url = TextEditingController(), label = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    url.dispose();
    label.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    final issue = await widget.c.addNetwork(url.text, label.text);
    if (!mounted) return;
    if (issue == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        busy = false;
        error = issue;
      });
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(inset(context), 10, inset(context), 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: url,
          enabled: !busy,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: 'HTTPS 音频或 M3U 地址',
            hintText: 'https://',
            errorText: error,
            errorMaxLines: 3,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: label,
          enabled: !busy,
          maxLength: 36,
          decoration: const InputDecoration(
            labelText: '音源名称（选填）',
            counterText: '',
          ),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: busy ? null : _submit,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          child: Text(busy ? '正在检查音源…' : '添加到音乐库'),
        ),
        const SizedBox(height: 14),
        Text(
          '支持无需登录的 HTTPS 地址。请确认你有权访问和保存这些音乐。',
          style: TextStyle(color: muted(context), fontSize: 13),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: busy
                ? null
                : () {
                    url.text = sampleUrl;
                    label.text = 'Kevin MacLeod';
                    setState(() => error = null);
                  },
            icon: const Glyph('link', size: 18),
            label: const Text('填入授权示例《Carefree》'),
          ),
        ),
        SelectableText(
          'Kevin MacLeod · incompetech.com\nCC BY 4.0  https://creativecommons.org/licenses/by/4.0/',
          style: TextStyle(color: muted(context), fontSize: 11),
        ),
      ],
    ),
  );
}
