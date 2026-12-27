import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'browse.dart';
import 'controller.dart';
import 'cover_art.dart';
import 'model.dart';
import 'sheets.dart';

const red = Color(0xfff0424b);
const lime = Color(0xffb8ea39);

/// 读取当前生效的明暗主题，跟随系统时也以界面的实际亮度为准。
bool dark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// 为辅助文字和次要图标选择与当前明暗模式对应的灰色。
Color muted(BuildContext context) =>
    dark(context) ? const Color(0xffaca6a7) : const Color(0xff757175);

/// 读取当前主题中用于突出操作和选中状态的主色。
Color accent(BuildContext context) => Theme.of(context).colorScheme.primary;

/// 按视口宽度计算页面左右边距，限制在 18 到 28 个逻辑像素之间。
double inset(BuildContext context) =>
    (MediaQuery.sizeOf(context).width * .056).clamp(18, 28);
const single = TextStyle(overflow: TextOverflow.ellipsis);

/// 按资源名加载装饰性 SVG，只有 `home` 和 `heart` 支持实心图标。
/// 图标本身不参与语义朗读，交互含义由外层控件提供。
class Glyph extends StatelessWidget {
  const Glyph(
    this.name, {
    super.key,
    this.size = 24,
    this.color,
    this.filled = false,
  });
  final String name;
  final double size;
  final Color? color;
  final bool filled;
  @override
  Widget build(BuildContext context) {
    final fill = filled && (name == 'home' || name == 'heart') ? '-filled' : '';
    final ink =
        color ??
        DefaultTextStyle.of(context).style.color ??
        Theme.of(context).colorScheme.onSurface;
    return SvgPicture.asset(
      'assets/icons/$name$fill.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(ink, BlendMode.srcIn),
      excludeFromSemantics: true,
    );
  }
}

/// 带操作提示的图标按钮，点击区域固定为 48 逻辑像素见方，[onTap] 为空时禁用。
class ActionIcon extends StatelessWidget {
  const ActionIcon(
    this.name,
    this.tooltip,
    this.onTap, {
    super.key,
    this.size = 24,
    this.color,
    this.filled = false,
  });
  final String name, tooltip;
  final double size;
  final Color? color;
  final bool filled;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 48,
    child: IconButton(
      padding: EdgeInsets.zero,
      tooltip: tooltip,
      onPressed: onTap,
      icon: Glyph(
        name,
        size: size,
        color: onTap == null ? muted(context) : color,
        filled: filled,
      ),
    ),
  );
}

/// 三个主标签页共用的外观、搜索和添加入口。标题为「只听歌」时显示首页标识。
class TopBar extends StatelessWidget {
  const TopBar(this.c, this.title, {super.key});
  final MusicController c;
  final String title;
  @override
  Widget build(BuildContext context) {
    final home = title == '只听歌';
    return Container(
      height: 63,
      padding: EdgeInsets.only(
        left: inset(context),
        right: inset(context) - 10,
      ),
      child: Row(
        children: [
          if (home) ...[
            // 原图含红底和白色图案，不能套用 Glyph 的单色滤镜。
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SvgPicture.asset(
                'assets/icons/app_logo.svg',
                width: 33,
                height: 33,
                excludeFromSemantics: true,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: home ? 25 : 29,
                letterSpacing: -.75,
                fontWeight: FontWeight.w800,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ActionIcon(
            c.display == 'system'
                ? 'auto'
                : dark(context)
                ? 'moon'
                : 'sun',
            '外观模式',
            () => showAppearance(context, c),
          ),
          ActionIcon(
            'search',
            '搜索',
            () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => SearchPage(c)),
            ),
          ),
          ActionIcon('add', '添加音乐', () => showAdd(context, c)),
        ],
      ),
    );
  }
}

/// 按显示尺寸分档解码本地封面。文件缺失或读取失败时，改用歌曲元数据生成封面。
class Artwork extends StatelessWidget {
  const Artwork(
    this.track,
    this.size, {
    super.key,
    this.radius = 9,
    this.label = false,
  });
  final Track track;
  final double size, radius;
  final bool label;
  @override
  Widget build(BuildContext context) {
    Widget fallback() => GeneratedCover(
      CoverKey(
        title: track.title,
        artist: track.artist,
        album: track.album,
        albumArtist: track.albumArtist,
      ),
      label: label,
    );
    final actual = size * MediaQuery.devicePixelRatioOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: track.art.isEmpty
            ? fallback()
            : Image.file(
                File(track.art),
                fit: BoxFit.cover,
                cacheWidth: actual <= 144
                    ? 144
                    : actual <= 300
                    ? 300
                    : 720,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, error, stack) => fallback(),
              ),
      ),
    );
  }
}

/// 以歌曲封面作为唱片中心标签，仅当 [spinning] 开启且系统允许动画时旋转。
class Vinyl extends StatefulWidget {
  const Vinyl(
    this.track,
    this.size, {
    super.key,
    this.spinning = false,
    this.mini = false,
  });
  final Track track;
  final double size;
  final bool spinning, mini;
  @override
  State<Vinyl> createState() => _VinylState();
}

class _VinylState extends State<Vinyl> with SingleTickerProviderStateMixin {
  late final turn = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 26),
  );
  bool reduce = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduce = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(Vinyl oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.spinning && !reduce) {
      if (!turn.isAnimating) turn.repeat();
    } else {
      turn.stop();
    }
  }

  @override
  void dispose() {
    turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mini = widget.mini, size = widget.size;
    final label = size * (mini ? .70 : .64);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: mini
            ? null
            : const [
                BoxShadow(
                  color: Color(0x5509060b),
                  offset: Offset(0, 14),
                  blurRadius: 30,
                ),
                BoxShadow(color: Color(0x16ffffff), spreadRadius: 9),
              ],
      ),
      child: RotationTransition(
        turns: turn,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: const _Grooves(),
            child: Center(
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xff0d0b0c),
                    width: mini ? 1 : 4,
                  ),
                ),
                child: Artwork(
                  widget.track,
                  label,
                  radius: label / 2,
                  label: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Grooves extends CustomPainter {
  const _Grooves();
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), r = size.shortestSide / 2;
    final paint = Paint()
      ..shader = const SweepGradient(
        transform: GradientRotation(-math.pi * .63),
        colors: [
          Color(0xff111115),
          Color(0xff333338),
          Color(0xff0d0d0f),
          Color(0xff18181a),
          Color(0xff424247),
          Color(0xff1f1f22),
          Color(0xff0b0b0e),
          Color(0xff2d2c31),
          Color(0xff101012),
          Color(0xff151519),
          Color(0xff3c3b40),
          Color(0xff111115),
        ],
        stops: [0, .10, .19, .33, .41, .45, .53, .63, .74, .84, .93, 1],
      ).createShader(Offset.zero & size);
    canvas.drawCircle(center, r, paint);
    paint
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8;
    for (double i = r - 3; i > r * .63; i -= 2.75) {
      canvas.drawCircle(center, i, paint..color = const Color(0x14ffffff));
      canvas.drawCircle(
        center,
        i - 1.2,
        paint..color = const Color(0x29000000),
      );
    }
    canvas.drawCircle(
      center,
      r - 1,
      paint
        ..strokeWidth = 2
        ..color = const Color(0xff111114),
    );
    canvas.drawCircle(center, r * .78, paint..color = const Color(0x49000000));
  }

  @override
  bool shouldRepaint(_Grooves oldDelegate) => false;
}

/// 两行文字随系统字号增高，避免短屏用户放大字体后艺人信息溢出。
double _trackHeight(BuildContext context, double minimum) {
  final scale = MediaQuery.textScalerOf(context);
  return math.max(minimum, (scale.scale(16) + scale.scale(13)) * 1.5 + 12);
}

/// 歌曲行将点播交给 [onTap]。队列模式只提供移出操作，普通模式按 [playlist] 提供歌单操作。
class SongRow extends StatelessWidget {
  const SongRow(
    this.c,
    this.track,
    this.onTap, {
    super.key,
    this.playlist,
    this.trailing,
    this.queueItem = false,
  });
  final MusicController c;
  final Track track;
  final VoidCallback onTap;
  final String? playlist;
  final Widget? trailing;
  final bool queueItem;
  @override
  Widget build(BuildContext context) {
    final view = MediaQuery.sizeOf(context), pad = inset(context);
    final current = c.current?.id == track.id,
        liked = c.favorites.contains(track.id);
    final source = c.sources[track.sourceId];
    final label = track.local.isNotEmpty
        ? '离线'
        : source?.remote == true
        ? '网络'
        : source?.tree.isNotEmpty == true
        ? '目录'
        : '本地';
    return InkWell(
      onTap: onTap,
      child: Container(
        height: _trackHeight(context, (view.height * .083).clamp(61, 75)),
        padding: EdgeInsets.only(left: pad, right: math.max(4, pad - 12)),
        child: Row(
          children: [
            Artwork(track, view.width <= 360 ? 41 : 47),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      if (current) ...[
                        Glyph('waveform', size: 16, color: accent(context)),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          track.title,
                          maxLines: 1,
                          style: single.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            color: current ? accent(context) : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: muted(context).withValues(alpha: .10),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(fontSize: 11, color: muted(context)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          track.credit,
                          maxLines: 1,
                          style: single.copyWith(
                            color: muted(context),
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (trailing != null)
              trailing!
            else if (queueItem)
              ActionIcon(
                'close',
                '移出队列',
                () => c.removeQueued(track),
                color: muted(context),
                size: 20,
              )
            else ...[
              ActionIcon(
                'heart',
                liked ? '取消喜欢' : '喜欢',
                () => c.toggleFavorite(track),
                size: 20,
                filled: liked,
                color: liked
                    ? accent(context)
                    : muted(context).withValues(alpha: .73),
              ),
              ActionIcon(
                'dots',
                '歌曲选项',
                () => showMore(context, c, track, playlist: playlist),
                color: muted(context),
                size: 22,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 与完整播放器共用播放状态。无当前曲目时隐藏，加载中可停止加载。
class MiniPlayer extends StatelessWidget {
  const MiniPlayer(this.c, {super.key});
  final MusicController c;
  @override
  Widget build(BuildContext context) {
    final t = c.current;
    if (t == null) return const SizedBox.shrink();
    final night = dark(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Material(
        color: night ? const Color(0xff252629) : const Color(0xfff7f4f4),
        elevation: 2,
        shadowColor: Colors.black12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(c.green ? 16 : 33),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openPlayer(context, c),
          child: SizedBox(
            height: _trackHeight(context, 65),
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      if (c.green)
                        Artwork(t, 47)
                      else
                        Vinyl(t, 47, spinning: c.playing, mini: true),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              t.title,
                              style: single.copyWith(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                            ),
                            Text(
                              c.error ?? t.credit,
                              maxLines: 1,
                              style: single.copyWith(
                                color: c.error == null
                                    ? muted(context)
                                    : accent(context),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (c.loading)
                        IconButton(
                          tooltip: '停止加载',
                          onPressed: c.pause,
                          icon: const SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      else
                        ActionIcon(
                          c.playing ? 'pring' : 'ring',
                          c.playing ? '暂停' : '播放',
                          c.toggle,
                          size: 30,
                        ),
                      ActionIcon(
                        'queue',
                        '播放队列',
                        () => showQueue(context, c),
                        size: 24,
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 0,
                  child: ValueListenableBuilder<int>(
                    valueListenable: c.position,
                    builder: (_, value, child) => Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: c.durationMs > 0
                            ? (value / c.durationMs).clamp(0, 1)
                            : 0,
                        child: Container(
                          height: 2,
                          color: c.green ? lime : red,
                        ),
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

/// 组合迷你播放器和底部导航。点击任一标签都会切换主页并退回首个路由。
class MusicBar extends StatelessWidget {
  const MusicBar(this.c, {super.key});
  final MusicController c;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      MiniPlayer(c),
      SizedBox(
        height: 65,
        child: Row(
          children: [
            for (int i = 0; i < 3; i++) Expanded(child: _Destination(c, i)),
          ],
        ),
      ),
    ],
  );
}

class _Destination extends StatelessWidget {
  const _Destination(this.c, this.index);
  final MusicController c;
  final int index;
  @override
  Widget build(BuildContext context) {
    final selected = c.tab == index;
    final color = selected ? accent(context) : muted(context);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: () {
          c.setTab(index);
          Navigator.of(context).popUntil((route) => route.isFirst);
        },
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Glyph(
                const ['home', 'lib', 'source'][index],
                size: 24,
                color: color,
                filled: selected,
              ),
              const SizedBox(height: 4),
              Text(
                const ['首页', '音乐库', '音源'][index],
                style: TextStyle(
                  fontSize: 12,
                  color: color,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
