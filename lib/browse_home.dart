part of 'browse.dart';

/// 首页从所有启用的音源选曲。最近播放只展示前 15 首，点播时用全部可用记录替换队列。
class HomeTab extends StatelessWidget {
  const HomeTab(this.c, {super.key});

  final MusicController c;

  @override
  Widget build(BuildContext context) {
    final songs = c.songs;
    final recent = c.recent;
    final names = <String?>[null, ...c.playlists.keys];
    final pad = inset(context);
    final short = MediaQuery.sizeOf(context).height <= 700;
    final cover = short ? 43.0 : 55.0;
    return _BrowseViewport(
      children: [
        TopBar(c, '只听歌'),
        Expanded(
          child: LayoutBuilder(
            builder: (context, bounds) {
              final width = bounds.maxWidth - pad * 2;
              final size = (width - 2 * _gap) / 3;
              return ListView(
                key: const PageStorageKey('home'),
                primary: false,
                padding: EdgeInsets.fromLTRB(pad, short ? 3 : 10, pad, 16),
                children: [
                  _Carousel(c, songs, recent, short),
                  if (songs.isEmpty) ...[
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => showNetwork(context, c),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Container(
                              width: 46,
                              height: 46,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _primary(c).withValues(alpha: .1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Glyph(
                                'link',
                                color: accent(context),
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 13),
                            const Expanded(
                              child: _Caption('添加网络音源', '支持音频直链和 M3U 列表'),
                            ),
                            Glyph('right', size: 19, color: muted(context)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _Section(
                    '最近播放',
                    '全部播放记录',
                    () => _push(
                      context,
                      _DetailPage(c, '最近播放', load: (c) => c.recent),
                    ),
                  ),
                  if (recent.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: short ? 8 : 15),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '听过的歌曲会出现在这里',
                              style: TextStyle(
                                fontSize: 14,
                                color: muted(context),
                              ),
                            ),
                          ),
                          if (songs.isNotEmpty)
                            TextButton.icon(
                              onPressed: () => _play(context, c, songs),
                              icon: Glyph(
                                'shuffle',
                                size: 18,
                                color: accent(context),
                              ),
                              label: Text(
                                '随机播放',
                                style: TextStyle(
                                  color: accent(context),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                        ],
                      ),
                    )
                  else
                    SizedBox(
                      height: size + 8 + _captionHeight(context),
                      child: ListView.separated(
                        key: const PageStorageKey('recent'),
                        scrollDirection: Axis.horizontal,
                        itemCount: math.min(15, recent.length),
                        separatorBuilder: (_, _) => const SizedBox(width: _gap),
                        itemBuilder: (context, index) {
                          final track = recent[index];
                          return SizedBox(
                            width: size,
                            child: _CoverTile(
                              Artwork(track, size, radius: 10),
                              track.title,
                              track.artist,
                              () => _play(context, c, recent, track),
                            ),
                          );
                        },
                      ),
                    ),
                  SizedBox(height: short ? 5 : 15),
                  _Section(
                    '我的歌单',
                    '全部歌单',
                    () => _push(context, _PlaylistsPage(c)),
                  ),
                  SizedBox(
                    height: math.max(
                      math.max(48.0, cover),
                      _captionHeight(context),
                    ),
                    child: ListView.separated(
                      key: const PageStorageKey('playlists'),
                      scrollDirection: Axis.horizontal,
                      itemCount: names.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(width: _gap),
                      itemBuilder: (context, index) => SizedBox(
                        width: (width - _gap) / 2,
                        child: index < names.length
                            ? _PlaylistTile(
                                c,
                                names[index],
                                cover,
                                inline: true,
                              )
                            : InkWell(
                                onTap: () => showCreate(context, c),
                                borderRadius: BorderRadius.circular(10),
                                child: Row(
                                  children: [
                                    Container(
                                      width: cover,
                                      height: cover,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: _tint(context),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Glyph(
                                        'plus',
                                        size: 25,
                                        color: muted(context),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    const Expanded(
                                      child: Text(
                                        '新建歌单',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.tooltip, this.onTap);

  final String title;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    button: true,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -.45,
                ),
              ),
            ),
            Tooltip(
              message: tooltip,
              child: Glyph('right', size: 19, color: muted(context)),
            ),
          ],
        ),
      ),
    ),
  );
}

typedef _Mix = ({
  String title,
  String subtitle,
  Track? track,
  VoidCallback play,
});

class _Carousel extends StatefulWidget {
  const _Carousel(this.c, this.songs, this.recent, this.short);

  final MusicController c;
  final List<Track> songs;
  final List<Track> recent;
  final bool short;

  @override
  State<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends State<_Carousel> {
  final _pages = PageController(keepPage: false);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// 横幅按位置取三套配色。首位固定为每日漫游，余下两位按歌单、收藏、最近播放的顺序补齐。
  List<_Mix> _mixes() {
    final c = widget.c;
    final songs = widget.songs;
    final empty = songs.isEmpty;
    final mixes = <_Mix>[
      (
        title: '每日漫游',
        subtitle: empty ? '从第一首歌开始' : '从你的曲库，随机听起',
        track: empty ? null : c.current ?? songs.first,
        play: () => empty ? showAdd(context, c) : _play(context, c, songs),
      ),
    ];
    if (empty) return mixes;

    void addMix(String title, List<Track> tracks) {
      if (tracks.isEmpty) return;
      mixes.add((
        title: title,
        subtitle: '共 ${tracks.length} 首歌曲',
        track: tracks.first,
        play: () => _play(context, c, tracks, tracks.first),
      ));
    }

    for (final list in c.playlists.entries) {
      if (mixes.length == 3) break;
      if (list.value.isNotEmpty) addMix(list.key, c.resolve(list.value));
    }
    if (mixes.length < 3 && c.favorites.isNotEmpty) {
      addMix(_liked, c.resolve(c.favorites));
    }
    if (mixes.length < 3) addMix('最近播放', widget.recent);
    return mixes;
  }

  @override
  Widget build(BuildContext context) {
    final mixes = _mixes();
    final ratio = widget.short ? 2.2 : 1.96;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Column(
      children: [
        AspectRatio(
          aspectRatio: ratio,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: PageView.builder(
              controller: _pages,
              allowImplicitScrolling: true,
              itemCount: mixes.length,
              itemBuilder: (_, i) =>
                  _Banner(mixes[i], i, widget.c.green, ratio),
            ),
          ),
        ),
        if (mixes.length > 1)
          SizedBox(
            height: widget.short ? 20 : 26,
            child: ListenableBuilder(
              listenable: _pages,
              builder: (context, _) {
                final page =
                    _pages.hasClients && _pages.position.hasContentDimensions
                    ? _pages.page ?? 0.0
                    : 0.0;
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < mixes.length; i++)
                      Builder(
                        builder: (context) {
                          final weight = (1 - (i - page).abs()).clamp(0.0, 1.0);
                          return Semantics(
                            selected: i == page.round(),
                            label: mixes[i].title,
                            button: true,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                if (reduceMotion) {
                                  _pages.jumpToPage(i);
                                } else {
                                  _pages.animateToPage(
                                    i,
                                    duration: const Duration(milliseconds: 240),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2.5,
                                ),
                                child: Center(
                                  child: Container(
                                    width: 5 + 10 * weight,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(5),
                                      color: Color.lerp(
                                        _dark(context)
                                            ? const Color(0xff47474b)
                                            : const Color(0xffd9dadf),
                                        _primary(widget.c),
                                        weight,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                );
              },
            ),
          )
        else
          const SizedBox(height: 12),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner(this.mix, this.index, this.green, this.ratio);

  final _Mix mix;
  final int index;
  final bool green;
  final double ratio;

  static const _gradients = [
    [Color(0xffab2335), Color(0xffcf4041), Color(0xfff48161)],
    [Color(0xff18202e), Color(0xff594743), Color(0xff895d50)],
    [Color(0xff784b68), Color(0xffbd7480), Color(0xffe88b8c)],
  ];

  @override
  Widget build(BuildContext context) {
    const width = 346.0;
    final height = width / ratio;
    final short = ratio > 2;
    final empty = mix.track == null;
    final lime = green && index == 0;
    final ink = lime ? const Color(0xff192804) : Colors.white;
    final button = lime ? ink : const Color(0xffbc2734);
    return Semantics(
      button: true,
      label: empty ? '导入音乐' : '播放${mix.title}',
      onTap: mix.play,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: mix.play,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: const Alignment(1, -.4),
              colors: lime
                  ? const [
                      Color(0xffc6fc32),
                      Color(0xffbdec34),
                      Color(0xff89c916),
                    ]
                  : _gradients[index],
            ),
          ),
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(
                children: [
                  Positioned(
                    right: width * .105,
                    top: height * .15,
                    child: _Sleeve(mix.track, width * .36),
                  ),
                  Positioned(
                    left: 20,
                    top: short ? 13 : 18,
                    width: 144,
                    height: 18,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        children: [
                          Glyph('brand', size: 17, color: ink),
                          const SizedBox(width: 6),
                          Text(
                            '只听歌 FM',
                            style: TextStyle(
                              fontSize: 12,
                              color: ink,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 20,
                    top: short ? 34 : 42,
                    width: 145,
                    height: 38,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 148),
                        child: Text(
                          mix.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 30,
                            height: 1.23,
                            color: ink,
                            fontWeight: FontWeight.bold,
                            letterSpacing: -.7,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 20,
                    top: short ? 74 : 84,
                    width: 145,
                    height: 20,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        mix.subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          color: ink,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 20,
                    bottom: short ? 13 : 19,
                    height: 28,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 4,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Glyph(
                                empty ? 'plus' : 'play',
                                size: 14,
                                color: button,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                empty ? '导入音乐' : '播放',
                                style: TextStyle(
                                  color: button,
                                  fontSize: 13,
                                  height: 1.3,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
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
      ),
    );
  }
}

class _Sleeve extends StatelessWidget {
  const _Sleeve(this.track, this.size);

  final Track? track;
  final double size;

  @override
  Widget build(BuildContext context) {
    const shadow = BoxShadow(
      color: Color(0x501e1024),
      offset: Offset(1, 9),
      blurRadius: 14,
    );
    final radius = BorderRadius.circular(7);
    final disc = size * .94;
    return Transform.rotate(
      angle: math.pi / 20,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: size * .47,
              top: size * .03,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [shadow],
                ),
                child: CustomPaint(
                  size: Size.square(disc),
                  painter: const _RecordEdge(),
                ),
              ),
            ),
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  boxShadow: const [shadow],
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: const Color(0x38ffffff)),
                  gradient: const LinearGradient(
                    colors: [
                      Color(0x18100000),
                      Color(0x44ffffff),
                      Color(0x22000000),
                      Colors.transparent,
                    ],
                    stops: [.03, .035, .04, .07],
                  ),
                ),
                child: track == null
                    ? ClipRRect(
                        borderRadius: radius,
                        child: const CustomPaint(painter: _Sunset()),
                      )
                    : Artwork(track!, size, radius: 7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// The first-run sleeve is drawn locally. It never creates a track or a queue item.
class _RecordEdge extends CustomPainter {
  const _RecordEdge();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final paint = Paint()
      ..shader = const SweepGradient(
        colors: [
          Color(0xff101015),
          Color(0xff4c4b51),
          Color(0xff111115),
          Color(0xff36363a),
          Color(0xff111115),
          Color(0xff454449),
          Color(0xff101015),
        ],
        stops: [0, .1, .19, .4, .58, .9, 1],
      ).createShader(bounds);
    canvas.drawOval(bounds, paint);
    paint
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeWidth = .6
      ..color = const Color(0x1cffffff);
    for (double r = size.width / 2 - 2; r > 8; r -= 1.75) {
      canvas.drawCircle(bounds.center, r, paint);
    }
  }

  @override
  bool shouldRepaint(_RecordEdge oldDelegate) => false;
}

class _Sunset extends CustomPainter {
  const _Sunset();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 124, size.height / 124);
    const frame = Rect.fromLTWH(0, 0, 124, 124);
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xff541434),
          Color(0xffeb4421),
          Color(0xffff9730),
          Color(0xffffd668),
        ],
        stops: [0, .38, .68, 1],
      ).createShader(frame);
    canvas.drawRect(frame, paint);
    const sun = Offset(82, 55);
    paint.shader = const RadialGradient(
      colors: [Color(0xffffee8c), Color(0x00ffcd50)],
    ).createShader(Rect.fromCircle(center: sun, radius: 51));
    canvas.drawRect(frame, paint);
    paint
      ..shader = null
      ..color = const Color(0xffffefab);
    canvas.drawCircle(sun, 19, paint);
    for (final (layer, color) in const [
      Color(0xffbf372c),
      Color(0xff791b2b),
      Color(0xff401426),
      Color(0xff190f21),
    ].indexed) {
      final path = Path()..moveTo(0, 124);
      for (var x = 0; x <= 124; x++) {
        final y =
            62 +
            layer * 12 -
            17 * math.sin(x * .048 + layer * 1.9 + 1) +
            3 * math.cos(x * .15 + layer) +
            math.sin(x * .78) +
            .7 * math.cos(x * 1.79);
        path.lineTo(x.toDouble(), y);
      }
      canvas.drawPath(
        path
          ..lineTo(124, 124)
          ..close(),
        paint..color = color,
      );
    }
    paint
      ..color = const Color(0xff401426)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    for (final (x, y) in const [(30.0, 28.0), (39.0, 23.0), (44.0, 32.0)]) {
      canvas.drawPath(
        Path()
          ..moveTo(x - 4, y - 1)
          ..quadraticBezierTo(x - 2, y - 2, x, y + 1)
          ..quadraticBezierTo(x + 1, y - 2, x + 4, y - 3),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Sunset oldDelegate) => false;
}
