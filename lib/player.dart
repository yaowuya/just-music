import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'controller.dart';
import 'lyrics.dart';
import 'model.dart';
import 'sheets.dart';
import 'widgets.dart';

const _softWhite = Color(0xddffffff);
const _lime = Color(0xffc1fc35);
const _red = Color(0xffff666b);

/// 与迷你播放器共用播放状态。当前曲目清空后，页面回到栈顶时会尝试自动收起。
class PlayerPage extends StatelessWidget {
  const PlayerPage(this.c, {super.key});

  final MusicController c;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xff191318),
        body: ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final track = c.current;
            if (track == null) {
              // A queue or source sheet may still be above this route.
              final route = ModalRoute.of(context);
              if (route != null && route.isCurrent) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (context.mounted && route.isCurrent && c.current == null) {
                    Navigator.of(context).maybePop();
                  }
                });
              }
              return const SizedBox.shrink();
            }
            return Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: 50,
                      sigmaY: 50,
                      tileMode: ui.TileMode.clamp,
                    ),
                    child: FittedBox(
                      fit: BoxFit.cover,
                      clipBehavior: Clip.hardEdge,
                      child: Artwork(track, 420, radius: 0),
                    ),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x801a1118),
                        Color(0x99150e16),
                        Color(0xf5191318),
                      ],
                    ),
                  ),
                ),
                SafeArea(
                  child: DefaultTextStyle(
                    style: const TextStyle(
                      color: Colors.white,
                      fontFamily: 'DM Sans',
                    ),
                    child: _Player(c, track),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Player extends StatefulWidget {
  const _Player(this.c, this.track);

  final MusicController c;
  final Track track;

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  MusicController get c => widget.c;
  Track get track => widget.track;
  Color get selected => c.green ? _lime : const Color(0xffff7780);

  bool _showLyrics = false;
  late String _rawLyrics;
  double _headerStartY = 0;
  Offset _coverStart = Offset.zero;

  @override
  void initState() {
    super.initState();
    _rawLyrics = track.lyrics;
  }

  @override
  void didUpdateWidget(_Player oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The importer may update the current track in place.
    if (oldWidget.track.id == track.id &&
        track.lyrics != _rawLyrics &&
        track.lyrics.isNotEmpty) {
      _showLyrics = true;
    }
    _rawLyrics = track.lyrics;
  }

  void _collapse() {
    if (ModalRoute.isCurrentOf(context) == true) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragDown: (event) =>
              _headerStartY = event.globalPosition.dy,
          onVerticalDragEnd: (event) {
            if (event.globalPosition.dy - _headerStartY > 54) _collapse();
          },
          child: SizedBox(
            height: screen.height <= 700 ? 48 : 52,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  ActionIcon(
                    'down',
                    '收起播放器',
                    _collapse,
                    size: 26,
                    color: Colors.white,
                  ),
                  const Flexible(
                    child: Text(
                      '正在播放',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        letterSpacing: .4,
                      ),
                    ),
                  ),
                  ActionIcon(
                    'dots',
                    '歌曲选项',
                    () => showMore(context, c, track),
                    size: 26,
                    color: Colors.white,
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, bounds) {
              final compact = screen.height <= 700 || bounds.maxHeight < 620;
              final width = math.min(bounds.maxWidth * .85, 460.0);
              final margin = (bounds.maxWidth - width) / 2;
              final keySize = c.green ? 76.0 : 69.0;
              final top = c.green ? 7.0 : (compact ? 34.0 : 45.0);
              final below = compact ? 12.0 : 36.0;
              final beforeSeek = compact ? 0.0 : 3.0;
              final beforeKeys = compact ? 6.0 : 12.0;
              final beforeTools = compact ? 6.0 : 15.0;
              const bottom = 4.0;
              // Reserve the title, timeline and touch targets before sizing the disc.
              // Larger text can still scroll without moving the collapse gesture.
              final reserved =
                  61 +
                  66 +
                  keySize +
                  48 +
                  top +
                  below +
                  beforeSeek +
                  beforeKeys +
                  beforeTools +
                  bottom;
              final ideal = math.min(
                width * (c.green ? 1 : .93),
                screen.height * (c.green ? .42 : .39),
              );
              final side = math.min(
                ideal,
                math.max(170.0, bounds.maxHeight - reserved),
              );
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: bounds.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      SizedBox(height: top),
                      Padding(
                        padding: EdgeInsets.only(bottom: below),
                        child: _cover(side),
                      ),
                      Padding(
                        padding: EdgeInsets.only(
                          left: margin,
                          right: margin - 11,
                        ),
                        child: _metadata(),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          margin,
                          beforeSeek,
                          margin,
                          0,
                        ),
                        child: _Timeline(c, key: ValueKey(track.id)),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          margin - 8,
                          beforeKeys,
                          margin - 8,
                          0,
                        ),
                        child: _transport(keySize),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          margin,
                          beforeTools,
                          margin - 11,
                          bottom,
                        ),
                        child: _tools(),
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
  }

  Widget _cover(double side) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: _showLyrics ? '查看封面' : '查看歌词',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _showLyrics = !_showLyrics),
        onHorizontalDragDown: (event) => _coverStart = event.globalPosition,
        onHorizontalDragEnd: (event) {
          final delta = event.globalPosition - _coverStart;
          if (delta.dx.abs() > 55 && delta.dx.abs() > delta.dy.abs() * 1.4) {
            if (delta.dx < 0) {
              c.next();
            } else {
              c.previous();
            }
          }
        },
        child: SizedBox.square(
          dimension: side,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              if (c.green && !_showLyrics)
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black38,
                        blurRadius: 33,
                        offset: Offset(0, 14),
                        spreadRadius: -9,
                      ),
                    ],
                  ),
                  child: Artwork(track, side, radius: 20),
                ),
              if (!c.green) ...[
                Offstage(
                  offstage: _showLyrics,
                  child: Vinyl(
                    track,
                    side,
                    spinning: c.playing && !reduced && !_showLyrics,
                  ),
                ),
                if (!_showLyrics)
                  Positioned(
                    top: -side * .15,
                    right: side * .02,
                    width: side * .37,
                    child: AnimatedRotation(
                      turns: (c.playing ? -11 : -35) / 360,
                      alignment: const Alignment(.58, -.76),
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 650),
                      curve: Curves.ease,
                      child: SvgPicture.asset(
                        'assets/icons/tonearm.svg',
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
              ],
              if (_showLyrics)
                _LyricsPanel(
                  c,
                  track,
                  side,
                  // 面板只在初始化时解析歌词，同曲重新导入也要重建面板。
                  key: ValueKey((track.id, _rawLyrics)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metadata() {
    final liked = c.favorites.contains(track.id);
    final error = c.error;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 27,
                      height: 1.25,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -.6,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          track.artist.isEmpty ? '未知艺人' : track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _softWhite,
                            fontSize: 16,
                            height: 22 / 16,
                          ),
                        ),
                      ),
                      if (track.codec.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          constraints: const BoxConstraints(maxWidth: 78),
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.white54),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: ValueListenableBuilder(
                            valueListenable: c.downloadProgress,
                            builder: (_, progress, child) => Text(
                              c.downloading.contains(track.id)
                                  ? c.downloadLabel(track.id)
                                  : track.local.isEmpty
                                  ? track.codec
                                  : '${track.codec} · 离线',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                height: 1.3,
                                color: _softWhite,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ActionIcon(
              'heart',
              liked ? '取消喜欢' : '喜欢',
              () => c.toggleFavorite(track),
              size: 28,
              filled: liked,
              color: liked
                  ? (c.green ? _lime : const Color(0xffff5c68))
                  : Colors.white,
            ),
          ],
        ),
        if (error != null)
          Row(
            children: [
              Expanded(
                child: Text(
                  error.isEmpty ? '无法播放这首歌' : error,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                onPressed: c.retry,
                style: TextButton.styleFrom(foregroundColor: selected),
                child: const Text('重试'),
              ),
              TextButton(
                onPressed: c.next,
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                child: const Text('下一首'),
              ),
            ],
          ),
      ],
    );
  }

  Widget _transport(double keySize) {
    final shuffle = c.mode == PlayMode.shuffle;
    final repeat = c.mode == PlayMode.one || c.mode == PlayMode.all;
    final color = c.green ? const Color(0xff0c0e08) : Colors.white;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Semantics(
          toggled: shuffle,
          child: ActionIcon(
            'shuffle',
            '随机播放',
            c.shuffleMode,
            size: 23,
            color: shuffle ? selected : _softWhite,
          ),
        ),
        RotatedBox(
          quarterTurns: 2,
          child: ActionIcon(
            'next',
            '上一首',
            c.previous,
            size: 31,
            color: Colors.white,
          ),
        ),
        Tooltip(
          message: c.loading ? '停止加载' : (c.playing ? '暂停' : '播放'),
          child: Material(
            color: c.green ? _lime : Colors.transparent,
            shape: CircleBorder(
              side: c.green
                  ? BorderSide.none
                  : const BorderSide(color: Colors.white, width: 2),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: c.toggle,
              child: SizedBox.square(
                dimension: keySize,
                child: Center(
                  child: c.loading
                      ? SizedBox.square(
                          dimension: 26,
                          child: CircularProgressIndicator(
                            color: color,
                            strokeWidth: 2.5,
                            value: MediaQuery.disableAnimationsOf(context)
                                ? .75
                                : null,
                          ),
                        )
                      : Glyph(
                          c.playing ? 'pause' : 'play',
                          size: c.green ? 34 : 30,
                          color: color,
                        ),
                ),
              ),
            ),
          ),
        ),
        ActionIcon('next', '下一首', c.next, size: 31, color: Colors.white),
        Semantics(
          value: switch (c.mode) {
            PlayMode.one => '单曲循环',
            PlayMode.all => '列表循环',
            PlayMode.shuffle => '随机播放',
            PlayMode.sequence => '顺序播放',
          },
          child: ActionIcon(
            c.mode == PlayMode.one ? 'one' : 'repeat',
            '循环模式',
            c.cycleRepeat,
            color: repeat ? selected : _softWhite,
          ),
        ),
      ],
    );
  }

  Widget _tools() {
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Tooltip(
              message: '切换音源',
              child: InkWell(
                onTap: () => showSwitch(context, c),
                child: SizedBox(
                  height: 48,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Glyph('headphones', size: 21, color: _softWhite),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          c.sourceName(track),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _softWhite,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Glyph('down', size: 14, color: _softWhite),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        ActionIcon(
          'timer',
          '睡眠定时',
          () => _showOptions(context, c, timer: true),
          size: 22,
          color: c.sleepUntil == null ? _softWhite : selected,
        ),
        const SizedBox(width: 4),
        ActionIcon(
          'sliders',
          '播放设置',
          () => _showOptions(context, c),
          size: 22,
          color: c.speed == 1 ? _softWhite : selected,
        ),
        const SizedBox(width: 4),
        ActionIcon(
          'queue',
          '播放队列',
          () => showQueue(context, c),
          size: 23,
          color: _softWhite,
        ),
      ],
    );
  }
}

void _showOptions(
  BuildContext context,
  MusicController c, {
  bool timer = false,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .83,
    ),
    backgroundColor: dark ? const Color(0xff1b1b1f) : Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (sheet) => ListenableBuilder(
      listenable: c,
      builder: (sheet, _) {
        final track = c.current;
        final sleep = c.sleepUntil;
        final remaining = sleep == null
            ? 0
            : math.max(
                0,
                (sleep.difference(DateTime.now()).inMilliseconds / 60000)
                    .ceil(),
              );
        final foreground = accent(sheet);
        final secondary = muted(sheet);
        void close() => Navigator.of(sheet).pop();
        Widget preference(
          String name,
          String title,
          String subtitle,
          VoidCallback onTap,
        ) {
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Glyph(name, size: 22),
            title: Text(title),
            subtitle: Text(
              subtitle,
              style: TextStyle(color: secondary, fontSize: 13),
            ),
            trailing: Glyph('right', size: 18, color: secondary),
            onTap: () {
              close();
              onTap();
            },
          );
        }

        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: inset(sheet)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    height: 4,
                    width: 38,
                    margin: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: secondary.withValues(alpha: .4),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        timer ? '睡眠定时' : '播放设置',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    ActionIcon('close', '关闭', close, size: 21),
                  ],
                ),
                if (timer) ...[
                  if (sleep != null)
                    Text(
                      '还剩 $remaining 分钟停止播放',
                      style: TextStyle(color: secondary),
                    ),
                  for (final minutes in const <int?>[15, 30, 45, 60, 90, null])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(minutes == null ? '关闭定时' : '$minutes 分钟'),
                      trailing: minutes == null && sleep == null
                          ? Glyph('check', color: foreground)
                          : null,
                      onTap: () {
                        c.setSleep(minutes);
                        close();
                      },
                    ),
                ] else ...[
                  Text('播放速度', style: TextStyle(color: secondary)),
                  const SizedBox(height: 8),
                  Row(
                    spacing: 6,
                    children: [
                      for (final rate in const <double>[.75, 1, 1.25, 1.5, 2])
                        Expanded(
                          child: Semantics(
                            selected: c.speed == rate,
                            child: Material(
                              color: (c.speed == rate ? foreground : secondary)
                                  .withValues(alpha: .1),
                              borderRadius: BorderRadius.circular(9),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(9),
                                onTap: () => c.setRate(rate),
                                child: SizedBox(
                                  height: 48,
                                  child: Center(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        '${rate % 1 == 0 ? rate.toInt() : rate}×',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                          color: c.speed == rate
                                              ? foreground
                                              : null,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('播放偏好', style: TextStyle(color: secondary)),
                  preference(
                    'auto',
                    '外观模式',
                    c.green ? '律动绿' : '唱片红',
                    () => showAppearance(context, c),
                  ),
                  preference(
                    'timer',
                    '睡眠定时',
                    sleep == null ? '关闭' : '还剩 $remaining 分钟',
                    () => _showOptions(context, c, timer: true),
                  ),
                  if (track != null)
                    preference(
                      'lyric',
                      '导入歌词',
                      '选择 LRC 文件',
                      () => showLyricsImport(context, c, track),
                    ),
                ],
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    ),
  );
}

String _clock(int ms) {
  final seconds = math.max(0, ms) ~/ 1000;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class _Timeline extends StatefulWidget {
  const _Timeline(this.c, {super.key});
  final MusicController c;

  @override
  State<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<_Timeline> {
  double? _preview;
  int _gesture = 0;

  Future<void> _commit(double value) async {
    final c = widget.c;
    final gesture = _gesture;
    try {
      if (c.durationMs > 0) {
        await c.seek((value * c.durationMs / 1000).round());
      }
    } finally {
      // 上一次跳转可能在新手势开始后才完成，此时要保留新手势的预览。
      if (mounted && gesture == _gesture) setState(() => _preview = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final duration = c.durationMs;
    final known = duration > 0;
    const rail = Color(0x4dffffff);
    return ValueListenableBuilder<int>(
      valueListenable: c.position,
      builder: (context, ms, _) {
        final value = known
            ? _preview ?? (ms * 1000 / duration).clamp(0.0, 1000.0)
            : 0.0;
        final elapsed = _preview != null && known
            ? (value * duration / 1000).round()
            : ms;
        return Column(
          children: [
            SizedBox(
              height: 48,
              child: Semantics(
                label: '播放进度',
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    trackShape: const RectangularSliderTrackShape(),
                    activeTrackColor: c.green ? _lime : _red,
                    inactiveTrackColor: rail,
                    disabledInactiveTrackColor: rail,
                    thumbColor: Colors.white,
                    disabledThumbColor: Colors.white54,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                      disabledThumbRadius: 6,
                    ),
                    overlayColor: Colors.white12,
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 16,
                    ),
                  ),
                  child: Slider(
                    padding: EdgeInsets.zero,
                    max: 1000,
                    value: value,
                    onChangeStart: (_) => _gesture++,
                    onChanged: known
                        ? (v) => setState(() => _preview = v)
                        : null,
                    onChangeEnd: known ? _commit : null,
                    semanticFormatterCallback: (v) =>
                        known ? _clock((duration * v / 1000).round()) : '时长未知',
                  ),
                ),
              ),
            ),
            DefaultTextStyle.merge(
              style: const TextStyle(
                color: _softWhite,
                fontSize: 13,
                height: 18 / 13,
                fontFeatures: [ui.FontFeature.tabularFigures()],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_clock(elapsed)),
                  Text(known ? _clock(duration) : '--:--'),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _LyricsPanel extends StatefulWidget {
  const _LyricsPanel(this.c, this.track, this.side, {super.key});
  final MusicController c;
  final Track track;
  final double side;

  @override
  State<_LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<_LyricsPanel> {
  late final _lines = parseLyrics(widget.track.lyrics);
  final _center = GlobalKey();
  int _active = -1;

  @override
  void initState() {
    super.initState();
    widget.c.position.addListener(_sync);
    _active = lyricIndexAt(_lines, widget.c.position.value);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _centerLine(animate: false);
  }

  @override
  void didUpdateWidget(_LyricsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.c != widget.c) {
      oldWidget.c.position.removeListener(_sync);
      widget.c.position.addListener(_sync);
      _active = lyricIndexAt(_lines, widget.c.position.value);
    }
    if (oldWidget.side != widget.side || oldWidget.c != widget.c) {
      _centerLine(animate: false);
    }
  }

  @override
  void dispose() {
    widget.c.position.removeListener(_sync);
    super.dispose();
  }

  void _sync() {
    final next = lyricIndexAt(_lines, widget.c.position.value);
    if (next == _active) return;
    setState(() => _active = next);
    _centerLine(animate: true);
  }

  void _centerLine({required bool animate}) {
    if (_lines.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final line = _center.currentContext;
      if (!mounted || line == null) return;
      // Only move the inner viewport, even when the player can also scroll.
      Scrollable.of(line).position.ensureVisible(
        line.findRenderObject()!,
        alignment: .5,
        curve: Curves.easeOut,
        duration: animate && !MediaQuery.disableAnimationsOf(context)
            ? const Duration(milliseconds: 230)
            : Duration.zero,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final activeColor = c.green ? _lime : Colors.white;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: const Color(0xcc14121b),
        child: _lines.isEmpty
            ? Center(
                child: SingleChildScrollView(
                  primary: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Glyph('brand', size: 36, color: c.green ? _lime : _red),
                      const SizedBox(height: 12),
                      const Text(
                        '暂无歌词',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            showLyricsImport(context, c, widget.track),
                        style: TextButton.styleFrom(
                          foregroundColor: c.green
                              ? _lime
                              : const Color(0xffff7780),
                        ),
                        child: const Text('导入歌词'),
                      ),
                      const Text(
                        '轻触返回封面',
                        style: TextStyle(color: Colors.white70, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              )
            : ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.white,
                    Colors.white,
                    Colors.transparent,
                  ],
                  stops: [0, .19, .81, 1],
                ).createShader(bounds),
                child: SingleChildScrollView(
                  primary: false,
                  padding: EdgeInsets.symmetric(
                    vertical: widget.side / 2 - 21.5,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, line) in _lines.indexed)
                        GestureDetector(
                          key: index == math.max(0, _active) ? _center : null,
                          behavior: HitTestBehavior.opaque,
                          // Consume a long press even if seeking is disabled,
                          // so it cannot trigger the cover's tap handler.
                          excludeFromSemantics: c.durationMs <= 0,
                          onLongPress: () {
                            final duration = c.durationMs;
                            if (duration > 0) {
                              c.seek(math.min(line.timeMs, duration));
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 8,
                            ),
                            child: Text(
                              line.text,
                              textAlign: TextAlign.center,
                              semanticsLabel: c.durationMs > 0
                                  ? '${line.text}，长按跳转到${_clock(line.timeMs)}'
                                  : line.text,
                              style: TextStyle(
                                fontSize: 18,
                                height: 1.5,
                                color: index == _active
                                    ? activeColor
                                    : Colors.white54,
                                fontWeight: index == _active
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
