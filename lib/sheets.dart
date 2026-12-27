import 'package:flutter/material.dart';
import 'controller.dart';
import 'model.dart';
import 'player.dart';
import 'sources.dart';
import 'widgets.dart';

/// 打开播放器并等待页面退出。没有当前歌曲时改为弹出添加菜单，随即返回。
Future<void> openPlayer(BuildContext context, MusicController c) async {
  if (c.current == null) {
    showAdd(context, c);
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => PlayerPage(c)),
  );
}

/// 显示随 [c] 更新的底部面板，返回面板关闭时传出的值，取消时返回 `null`。
/// [content]、[action] 和 [dynamicTitle] 会随通知重新求值，输入状态需跨重建保留。
Future<T?> panel<T>(
  BuildContext context,
  MusicController c,
  String title,
  Widget Function(BuildContext) content, {
  Widget Function(BuildContext)? action,
  String Function()? dynamicTitle,
}) => showModalBottomSheet<T>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  clipBehavior: Clip.antiAlias,
  barrierColor: Colors.black45,
  builder: (ctx) => ListenableBuilder(
    listenable: c,
    builder: (ctx, child) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .86,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: muted(ctx).withValues(alpha: .30),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              Padding(
                padding: EdgeInsets.only(left: inset(ctx), right: 10, top: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        dynamicTitle?.call() ?? title,
                        maxLines: 1,
                        style: single.copyWith(
                          fontWeight: FontWeight.w700,
                          fontSize: 21,
                        ),
                      ),
                    ),
                    ?action?.call(ctx),
                    ActionIcon(
                      'close',
                      '关闭',
                      () => Navigator.pop(ctx),
                      size: 21,
                    ),
                  ],
                ),
              ),
              Flexible(child: content(ctx)),
              const SizedBox(height: 14),
            ],
          ),
        ),
      ),
    ),
  ),
);

/// 构建带图标的菜单行。[tap] 为空时整行不可点击，提供回调时由回调决定是否关闭面板。
Widget menuItem(
  BuildContext context,
  String icon,
  String title,
  VoidCallback? tap, {
  String? sub,
  Color? color,
  Widget? trailing,
  EdgeInsets? padding,
}) => ListTile(
  contentPadding: padding ?? EdgeInsets.symmetric(horizontal: inset(context)),
  minLeadingWidth: 24,
  horizontalTitleGap: 14,
  minTileHeight: sub == null ? 52 : 66,
  leading: Glyph(icon, size: 23, color: color ?? accent(context)),
  title: Text(
    title,
    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: color),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  ),
  subtitle: sub == null
      ? null
      : Text(
          sub,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: muted(context), fontSize: 12),
        ),
  trailing:
      trailing ??
      (tap == null ? null : Glyph('right', size: 17, color: muted(context))),
  onTap: tap,
);

/// 首页、音源和添加面板共用，仅在用户点按后请求权限。
Widget phoneScanItem(
  BuildContext context,
  MusicController c,
  VoidCallback onTap, {
  EdgeInsets? padding,
}) => menuItem(
  context,
  'search',
  '扫描手机音乐',
  c.importStatus == null ? onTap : null,
  sub: '查找手机中的歌曲，跳过铃声和提示音',
  padding: padding,
);

/// 按用户选择启动手机扫描、文件导入、网络音源表单或歌单创建。取消时不执行操作。
Future<void> showAdd(BuildContext context, MusicController c) async {
  final result = await panel<String>(
    context,
    c,
    '添加音乐',
    (ctx) => SingleChildScrollView(
      child: Column(
        children: [
          phoneScanItem(ctx, c, () => Navigator.pop(ctx, 'scan')),
          menuItem(
            ctx,
            'file',
            '本地歌曲',
            () => Navigator.pop(ctx, 'files'),
            sub: '可多选歌曲、同名配图和 LRC 歌词',
          ),
          menuItem(
            ctx,
            'folder',
            '音乐文件夹',
            () => Navigator.pop(ctx, 'folder'),
            sub: '扫描子文件夹，自动匹配封面和歌词',
          ),
          menuItem(
            ctx,
            'link',
            '网络音源',
            () => Navigator.pop(ctx, 'net'),
            sub: 'HTTPS 音频直链或 M3U 播放列表',
          ),
          menuItem(ctx, 'plus', '新建歌单', () => Navigator.pop(ctx, 'list')),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 22),
            child: Text(
              '音乐和歌单仅保存在本机',
              style: TextStyle(fontSize: 13, color: muted(ctx)),
            ),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  switch (result) {
    case 'scan':
      await c.scanPhone();
    case 'files':
      await c.importLocal();
    case 'folder':
      await c.importLocal(tree: true);
    case 'net':
      await showNetwork(context, c);
    case 'list':
      await showCreate(context, c);
  }
}

/// 点播队列中的歌曲后收起面板。移出歌曲不会删除曲库记录，移出当前曲目会重置播放状态。
Future<void> showQueue(BuildContext context, MusicController c) async {
  await panel<void>(
    context,
    c,
    '播放队列 · ${c.order.ids.length}',
    (ctx) {
      final list = c.queue;
      if (list.isEmpty) {
        return const Padding(padding: EdgeInsets.all(26), child: Text('队列为空'));
      }
      return ListView.builder(
        primary: false,
        shrinkWrap: true,
        itemCount: list.length,
        itemBuilder: (context, i) => SongRow(c, list[i], () {
          c.playAt(list[i]);
          Navigator.pop(ctx);
        }, queueItem: true),
      );
    },
    dynamicTitle: () => '播放队列 · ${c.order.ids.length}',
    action: (ctx) =>
        TextButton(onPressed: c.keepCurrent, child: const Text('仅留当前')),
  );
}

/// 通过系统文件选择器为 [t] 导入 LRC。取消或缺少时间标签时保留原歌词。
Future<void> showLyricsImport(
  BuildContext context,
  MusicController c,
  Track t,
) => c.importLyrics(t);

/// 创建歌单或重命名 [rename] 指定的歌单。名称校验通过后才将可选歌曲 [add] 加入歌单。
Future<void> showCreate(
  BuildContext context,
  MusicController c, {
  String? rename,
  Track? add,
}) async {
  String text = rename ?? '';
  String? error;
  await panel<void>(
    context,
    c,
    rename == null ? '新建歌单' : '重命名歌单',
    (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        void submit() {
          final reason = c.saveList(text, rename: rename);
          if (reason != null) {
            set(() => error = reason);
            return;
          }
          if (add != null) c.addTo(text.trim(), add);
          Navigator.pop(ctx);
          c.notice(
            add != null
                ? '已加入 ${text.trim()}'
                : rename == null
                ? '歌单已创建'
                : '已更新歌单名称',
          );
        }

        return SingleChildScrollView(
          padding: EdgeInsets.all(inset(ctx)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                autofocus: true,
                initialValue: text,
                maxLength: 36,
                onChanged: (s) => text = s,
                onFieldSubmitted: (_) => submit(),
                decoration: InputDecoration(hintText: '歌单名称', errorText: error),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: submit,
                child: Text(rename == null ? '创建' : '保存'),
              ),
            ],
          ),
        );
      },
    ),
  );
}

Future<void> _pickPlaylist(
  BuildContext context,
  MusicController c,
  Track t,
) async {
  final name = await panel<String>(
    context,
    c,
    '添加到歌单',
    (ctx) => ListView(
      shrinkWrap: true,
      children: [
        menuItem(ctx, 'plus', '新建歌单', () => Navigator.pop(ctx, '')),
        for (final list in c.playlists.entries)
          menuItem(
            ctx,
            'queue',
            list.key,
            () => Navigator.pop(ctx, list.key),
            sub: '${list.value.length} 首',
            trailing: list.value.contains(t.id)
                ? Glyph('check', color: accent(ctx))
                : null,
          ),
      ],
    ),
  );
  if (name == null || !context.mounted) return;
  if (name.isEmpty) {
    await showCreate(context, c, add: t);
  } else {
    c.notice(c.addTo(name, t) ? '已加入 $name' : '这首歌已在歌单中');
  }
}

/// 显示 [t] 的可用操作。传入 [playlist] 才显示「从歌单移除」，从「我喜欢的」移除即取消收藏。
Future<void> showMore(
  BuildContext context,
  MusicController c,
  Track t, {
  String? playlist,
}) async {
  final liked = c.favorites.contains(t.id);
  final action = await panel<String>(
    context,
    c,
    '歌曲选项',
    (ctx) => ListView(
      shrinkWrap: true,
      children: [
        ListTile(
          contentPadding: EdgeInsets.symmetric(horizontal: inset(ctx)),
          leading: Artwork(t, 48),
          title: Text(
            t.title,
            maxLines: 1,
            style: single.copyWith(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          subtitle: Text(t.credit, maxLines: 1, style: single),
        ),
        if (c.current?.id != t.id)
          menuItem(ctx, 'next', '下一首播放', () => Navigator.pop(ctx, 'next')),
        menuItem(
          ctx,
          'heart',
          liked ? '取消喜欢' : '我喜欢',
          () => Navigator.pop(ctx, 'favorite'),
        ),
        menuItem(ctx, 'plus', '添加到歌单', () => Navigator.pop(ctx, 'add')),
        if (playlist != null)
          menuItem(ctx, 'close', '从歌单移除', () => Navigator.pop(ctx, 'remove')),
        menuItem(ctx, 'lyric', '导入 LRC 歌词', () => Navigator.pop(ctx, 'lrc')),
        if (c.sources[t.sourceId]?.remote == true)
          ValueListenableBuilder(
            valueListenable: c.downloadProgress,
            builder: (_, progress, child) => menuItem(
              ctx,
              'cloud',
              t.local.isNotEmpty
                  ? '已下载到本机'
                  : c.downloading.contains(t.id)
                  ? c.downloadLabel(t.id)
                  : '下载到本机',
              t.local.isNotEmpty || c.downloading.contains(t.id)
                  ? null
                  : () => Navigator.pop(ctx, 'save'),
            ),
          ),
        menuItem(ctx, 'info', '歌曲信息', () => Navigator.pop(ctx, 'info')),
      ],
    ),
  );
  if (!context.mounted) return;
  switch (action) {
    case 'next':
      c.playNext(t);
      c.notice('已设为下一首');
    case 'favorite':
      c.toggleFavorite(t);
    case 'add':
      await _pickPlaylist(context, c, t);
    case 'remove':
      c.removeFrom(playlist!, t);
      c.notice('已从歌单移除');
    case 'save':
      await c.download(t);
    case 'lrc':
      await c.importLyrics(t);
    case 'info':
      final rows = {
        '歌名': t.title,
        '艺人': t.credit,
        '专辑': t.album,
        '音源': c.sourceName(t),
        '文件夹': t.folder,
        '格式': t.codec,
        '时长': t.durationMs <= 0
            ? '--:--'
            : '${t.durationMs ~/ 60000}:${((t.durationMs ~/ 1000) % 60).toString().padLeft(2, '0')}',
        '封面来源': t.coverOrigin,
        if (t.bytes > 0)
          '文件大小': '${(t.bytes / 1048576).toStringAsFixed(2)} MiB',
        '歌词': t.lyrics.isEmpty
            ? '暂无歌词'
            : t.manualLyrics
            ? '手动导入'
            : '同名 LRC',
        if (t.local.isNotEmpty) '离线状态': '已下载',
      };
      await panel<void>(
        context,
        c,
        '歌曲信息',
        (ctx) => ListView(
          shrinkWrap: true,
          padding: EdgeInsets.all(inset(ctx)),
          children: [
            for (final entry in rows.entries)
              if (entry.value.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 90,
                        child: Text(
                          entry.key,
                          style: TextStyle(color: muted(ctx)),
                        ),
                      ),
                      Expanded(child: SelectableText(entry.value)),
                    ],
                  ),
                ),
          ],
        ),
      );
  }
}

/// 为当前曲目切换音源。新音源中无匹配或有多个匹配时，设置目标音源筛选并返回音乐库。
Future<void> showSwitch(BuildContext context, MusicController c) async {
  final source = await panel<Source>(
    context,
    c,
    '切换音源',
    (ctx) => ListView(
      shrinkWrap: true,
      children: [
        for (final s in c.sources.values.where((s) => s.enabled))
          menuItem(
            ctx,
            s.remote
                ? 'cloud'
                : s.tree.isEmpty
                ? 'phone'
                : 'folder',
            s.name,
            () => Navigator.pop(ctx, s),
            trailing: s.id == c.current?.sourceId
                ? Glyph('check', color: accent(ctx))
                : null,
          ),
        Padding(
          padding: EdgeInsets.all(inset(ctx)),
          child: Text(
            '仅在歌名、艺人和时长匹配时接续播放。若未匹配，将打开对应曲库。',
            style: TextStyle(color: muted(ctx), fontSize: 13),
          ),
        ),
      ],
    ),
  );
  if (source == null) return;
  final matched = await c.switchTo(source);
  if (!matched && context.mounted) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    c.notice('未找到匹配版本，已打开对应曲库');
  }
}

/// 即时应用配色和明暗模式。关闭「跟随系统」时保留界面当前的明暗模式。
Future<void> showAppearance(BuildContext context, MusicController c) async {
  await panel<void>(
    context,
    c,
    '外观模式',
    (ctx) => SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: inset(ctx), vertical: 12),
      child: Column(
        children: [
          Container(
            decoration: BoxDecoration(
              color: muted(ctx).withValues(alpha: .10),
              borderRadius: BorderRadius.circular(15),
            ),
            padding: const EdgeInsets.all(5),
            child: Row(
              children: [
                for (final green in [false, true])
                  Expanded(
                    child: InkWell(
                      onTap: () => c.setGreen(green),
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: c.green == green
                              ? Theme.of(ctx).colorScheme.surface
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Glyph(
                              green ? 'waveform' : 'disc',
                              color: green ? const Color(0xff8ab816) : red,
                              size: 21,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              green ? '律动绿' : '唱片红',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              for (final night in [false, true]) ...[
                if (night) const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    onTap: () => c.setDisplay(night ? 'dark' : 'light'),
                    child: Column(
                      children: [
                        Container(
                          height: 110,
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: night
                                ? const Color(0xff211f22)
                                : const Color(0xfffffafa),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: c.display == (night ? 'dark' : 'light')
                                  ? accent(ctx)
                                  : muted(ctx).withValues(alpha: .2),
                              width: 2,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Glyph(
                                    night ? 'moon' : 'sun',
                                    size: 19,
                                    color: night ? Colors.white : Colors.black,
                                  ),
                                  const Spacer(),
                                  if (c.display == (night ? 'dark' : 'light'))
                                    Glyph(
                                      'check',
                                      size: 19,
                                      color: c.green
                                          ? const Color(0xff83ab1c)
                                          : red,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Expanded(
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: c.green
                                          ? [const Color(0xff72972b), lime]
                                          : [
                                              const Color(0xffaf2333),
                                              const Color(0xfff78968),
                                            ],
                                    ),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: const Center(
                                    child: Glyph(
                                      'brand',
                                      size: 22,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 7),
                              Container(
                                height: 5,
                                width: 64,
                                color: night ? Colors.white38 : Colors.black26,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          night ? '夜间模式' : '白天模式',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('跟随系统'),
            subtitle: const Text(
              '根据设备的外观设置自动切换',
              style: TextStyle(fontSize: 13),
            ),
            value: c.display == 'system',
            onChanged: (v) => c.setDisplay(
              v
                  ? 'system'
                  : dark(ctx)
                  ? 'dark'
                  : 'light',
            ),
          ),
        ],
      ),
    ),
  );
}
