import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'controller.dart';
import 'model.dart';
import 'sheets.dart';
import 'sources.dart' show showNetwork;
import 'widgets.dart';

part 'browse_home.dart';
part 'browse_library.dart';
part 'browse_detail.dart';

/// 首页和音乐库用 `null` 标识收藏入口，详情页以此保留名称区分收藏和自建歌单。
const _liked = '我喜欢的';
const _red = Color(0xfff0424b);
const _gap = 13.0;

bool _dark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

Color _tint(BuildContext context) =>
    _dark(context) ? const Color(0xff232326) : const Color(0xfff7f4f4);

Color _primary(MusicController c) => c.green ? const Color(0xffa4dc15) : _red;

void _push(BuildContext context, Widget page) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
}

// The player shows loading and retry states while the controller prepares audio.
/// 用当前浏览列表替换队列，从 [start] 开始播放。省略起始曲目时打乱列表，空列表不操作。
void _play(
  BuildContext context,
  MusicController c,
  List<Track> tracks, [
  Track? start,
]) {
  if (tracks.isEmpty) return;
  FocusScope.of(context).unfocus();
  unawaited(start == null ? c.randomList(tracks) : c.playList(tracks, start));
  openPlayer(context, c);
}

// The keyboard also resizes offstage tabs in the shell's IndexedStack.
class _BrowseViewport extends StatelessWidget {
  const _BrowseViewport({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
      if (bounds.maxHeight >= 200) return body;
      return SingleChildScrollView(
        primary: false,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: SizedBox(height: 260, child: body),
      );
    },
  );
}

class _Songs extends StatelessWidget {
  const _Songs(this.c, this.tracks, {super.key, this.playlist, this.action});

  final MusicController c;
  final List<Track> tracks;
  final String? playlist;
  final Widget Function(Track)? action;

  @override
  Widget build(BuildContext context) => ListView.builder(
    primary: false,
    padding: const EdgeInsets.only(bottom: 16),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    itemCount: tracks.length,
    itemBuilder: (_, index) {
      final track = tracks[index];
      return SongRow(
        c,
        track,
        () => _play(context, c, tracks, track),
        playlist: playlist,
        trailing: action?.call(track),
      );
    },
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.message, this.action, this.onTap, {this.icon = 'file'});

  final String message;
  final String action;
  final VoidCallback onTap;
  final String icon;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.symmetric(horizontal: inset(context), vertical: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Glyph(icon, size: 36, color: muted(context)),
          const SizedBox(height: 15),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: muted(context)),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: onTap,
            style: FilledButton.styleFrom(
              backgroundColor: accent(context),
              foregroundColor:
                  ThemeData.estimateBrightnessForColor(accent(context)) ==
                      Brightness.dark
                  ? Colors.white
                  : const Color(0xff211d1f),
              minimumSize: const Size(112, 48),
            ),
            child: Text(
              action,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    ),
  );
}

// The history strip and the two-column grids use the same title and caption.
double _captionHeight(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  return (scaler.scale(15) * 1.4 + scaler.scale(13) * 1.4 + 3).ceilToDouble();
}

class _Caption extends StatelessWidget {
  const _Caption(this.title, this.subtitle);

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 15,
          height: 1.4,
          fontWeight: FontWeight.bold,
        ),
      ),
      const SizedBox(height: 1),
      Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13, height: 1.4, color: muted(context)),
      ),
    ],
  );
}

class _CoverTile extends StatelessWidget {
  const _CoverTile(
    this.cover,
    this.title,
    this.subtitle,
    this.onTap, {
    this.inline = false,
  });

  final Widget cover;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final caption = _Caption(title, subtitle);
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: inline
            ? Row(
                children: [
                  cover,
                  const SizedBox(width: 10),
                  Expanded(child: caption),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [cover, const SizedBox(height: 8), caption],
              ),
      ),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile(this.c, this.name, this.size, {this.inline = false});

  final MusicController c;
  final String? name;
  final double size;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final liked = name == null;
    final tracks = c.resolve(
      liked ? c.favorites : c.playlists[name] ?? const <String>[],
    );
    final cover = !liked && tracks.isNotEmpty
        ? Artwork(tracks.first, size, radius: 10)
        : Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: _tint(context),
              gradient: !liked
                  ? null
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: c.green
                          ? const [Color(0xffdcff88), Color(0xffa6e32d)]
                          : const [Color(0xffff9279), Color(0xffe02f48)],
                    ),
            ),
            child: Glyph(
              liked ? 'heart' : 'file',
              size: math.min(44.0, size * .51),
              filled: liked,
              color: !liked
                  ? muted(context)
                  : c.green
                  ? const Color(0xff1a2507)
                  : Colors.white,
            ),
          );
    return _CoverTile(
      cover,
      name ?? _liked,
      '${tracks.length} 首',
      () => _push(
        context,
        _DetailPage(c, name ?? _liked, playlist: name, liked: liked),
      ),
      inline: inline,
    );
  }
}

class _PlaylistGrid extends StatelessWidget {
  const _PlaylistGrid(this.c);

  final MusicController c;

  @override
  Widget build(BuildContext context) {
    final names = <String?>[null, ...c.playlists.keys];
    return _Grid(
      names.length,
      (index, size) => _PlaylistTile(c, names[index], size),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid(this.count, this.tile);

  final int count;
  final Widget Function(int index, double size) tile;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final pad = inset(context);
      final size = (constraints.maxWidth - pad * 2 - _gap) / 2;
      return GridView.builder(
        primary: false,
        padding: EdgeInsets.fromLTRB(pad, 8, pad, 22),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 19,
          crossAxisSpacing: _gap,
          mainAxisExtent: size + 8 + _captionHeight(context),
        ),
        itemCount: count,
        itemBuilder: (_, index) => tile(index, size),
      );
    },
  );
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.icon, this.onTap);

  final String label;
  final String icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final leading = icon == 'play';
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            widthFactor: 1,
            child: Opacity(
              opacity: onTap == null ? .45 : 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _tint(context),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (leading) ...[
                        Glyph(icon, size: 16),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, height: 1.2),
                        ),
                      ),
                      if (!leading) ...[
                        const SizedBox(width: 5),
                        Glyph(icon, size: 15),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
