part of 'browse.dart';

enum _Category {
  tracks('单曲'),
  albums('专辑'),
  artists('艺人'),
  playlists('歌单'),
  folders('文件夹');

  const _Category(this.label);
  final String label;
}

/// 按类别浏览音乐库。音源筛选和排序适用于单曲、专辑、艺人和文件夹，歌单保留自身曲序。
class LibraryTab extends StatefulWidget {
  const LibraryTab(this.c, {super.key});

  final MusicController c;

  @override
  State<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<LibraryTab>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: _Category.values.length,
    vsync: this,
  );

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final pad = inset(context);
    final tracks = c.filtered;
    final short = MediaQuery.sizeOf(context).height <= 700;
    return _BrowseViewport(
      children: [
        TopBar(c, '音乐库'),
        SizedBox(
          height: 49,
          child: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            padding: EdgeInsets.symmetric(horizontal: pad - 13.5),
            labelPadding: const EdgeInsets.symmetric(horizontal: 13.5),
            labelStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
            unselectedLabelStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.normal,
            ),
            labelColor: Theme.of(context).colorScheme.onSurface,
            unselectedLabelColor: muted(context),
            dividerHeight: 0,
            indicatorSize: TabBarIndicatorSize.label,
            indicator: UnderlineTabIndicator(
              borderSide: BorderSide(width: 3.5, color: _primary(c)),
              borderRadius: BorderRadius.circular(3),
              insets: const EdgeInsets.fromLTRB(4.5, 0, 4.5, 2),
            ),
            tabs: [
              for (final category in _Category.values)
                Tab(text: category.label),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              for (final category in _Category.values)
                Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(pad, 0, pad - 12, 0),
                      child: SizedBox(
                        height: short ? 54 : 61,
                        child: category == _Category.playlists
                            ? Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${c.playlists.length + 1} 个歌单',
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  ActionIcon(
                                    'add',
                                    '新建歌单',
                                    () => showCreate(context, c),
                                  ),
                                ],
                              )
                            : Row(
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: _Chip(
                                        c.sources[c.filter]?.name ?? '全部音源',
                                        'down',
                                        () => _filterSheet(
                                          context,
                                          c,
                                          c.setFilter,
                                        ),
                                      ),
                                    ),
                                  ),
                                  ActionIcon(
                                    'shuffle',
                                    '随机播放',
                                    tracks.isEmpty
                                        ? null
                                        : () => _play(context, c, tracks),
                                    size: 22,
                                  ),
                                  ActionIcon(
                                    'sort',
                                    '排序',
                                    () => _sortSheet(context, c),
                                    size: 23,
                                  ),
                                ],
                              ),
                      ),
                    ),
                    Expanded(
                      child: KeyedSubtree(
                        key: PageStorageKey((category, c.filter, c.sort)),
                        child: category == _Category.playlists
                            ? _PlaylistGrid(c)
                            : tracks.isEmpty
                            ? _Empty(
                                c.filter == null ? '音乐库还没有歌曲' : '这个音源还没有歌曲',
                                c.filter == null ? '添加音乐' : '查看全部音源',
                                () => c.filter == null
                                    ? showAdd(context, c)
                                    : c.setFilter(null),
                              )
                            : category == _Category.tracks
                            ? _Songs(c, tracks)
                            : _Groups(c, tracks, category),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// Keep identically named directories from different sources separate.
typedef _GroupKey = ({String name, String owner});

_GroupKey _groupKey(_Category category, Track t) => switch (category) {
  _Category.folders => (
    name: t.folder.isEmpty ? '根目录' : t.folder,
    owner: t.sourceId,
  ),
  _Category.artists => (name: t.artist.isEmpty ? '未知艺人' : t.artist, owner: ''),
  _ => (name: t.album.isEmpty ? '未分类' : t.album, owner: t.albumArtist),
};

class _Groups extends StatelessWidget {
  const _Groups(this.c, this.tracks, this.category);

  final MusicController c;
  final List<Track> tracks;
  final _Category category;

  @override
  Widget build(BuildContext context) {
    final groups = <_GroupKey, List<Track>>{};
    for (final track in tracks) {
      (groups[_groupKey(category, track)] ??= []).add(track);
    }
    final entries = groups.entries.toList(growable: false);

    void open(_GroupKey key) {
      _push(
        context,
        _DetailPage(
          c,
          key.name,
          load: (c) => c.filtered
              .where((t) => _groupKey(category, t) == key)
              .toList(growable: false),
        ),
      );
    }

    if (category == _Category.folders) {
      final pad = inset(context);
      return ListView.builder(
        primary: false,
        padding: EdgeInsets.fromLTRB(pad, 0, pad, 18),
        itemCount: entries.length,
        itemBuilder: (context, i) {
          final entry = entries[i];
          final tracks = entry.value;
          final path = entry.key.name
              .replaceAll('\\', '/')
              .split('/')
              .where((p) => p.isNotEmpty)
              .toList();
          final parent = [
            c.sourceName(tracks.first),
            ...path.take(math.max(path.length - 1, 0)),
          ].join(' / ');
          return InkWell(
            onTap: () => open(entry.key),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  Container(
                    width: 47,
                    height: 47,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _primary(c).withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Glyph('folder', color: accent(context), size: 24),
                  ),
                  const SizedBox(width: 13),
                  Expanded(child: _Caption(path.lastOrNull ?? '根目录', parent)),
                  const SizedBox(width: 8),
                  Text(
                    '${tracks.length} 首',
                    style: TextStyle(fontSize: 13, color: muted(context)),
                  ),
                  const SizedBox(width: 6),
                  Glyph('right', color: muted(context), size: 18),
                ],
              ),
            ),
          );
        },
      );
    }
    return _Grid(entries.length, (index, size) {
      final entry = entries[index];
      final owner = entry.key.owner;
      return _CoverTile(
        Artwork(entry.value.first, size, radius: 10),
        entry.key.name,
        '${entry.value.length} 首${owner.isEmpty ? '' : ' · $owner'}',
        () => open(entry.key),
      );
    });
  }
}

void _filterSheet(
  BuildContext context,
  MusicController c,
  ValueChanged<String?> select,
) {
  _options(context, c, '筛选音源', () {
    final songs = c.songs;
    final counts = <String, int>{};
    for (final track in songs) {
      counts[track.sourceId] = (counts[track.sourceId] ?? 0) + 1;
    }
    return [
      _Option(
        '全部音源',
        () => select(null),
        icon: 'source',
        hint: '${songs.length} 首',
        selected: c.filter == null,
      ),
      for (final source in c.sources.values)
        if (source.enabled)
          _Option(
            source.name,
            () => select(source.id),
            icon: 'lib',
            hint: '${counts[source.id] ?? 0} 首',
            selected: c.filter == source.id,
          ),
      _Option('管理音源', () => c.setTab(2), icon: 'sliders'),
    ];
  });
}

void _sortSheet(BuildContext context, MusicController c) {
  _options(
    context,
    c,
    '排序方式',
    () => [
      for (final value in const ['默认', '歌曲名称', '艺人名称', '最近添加'])
        _Option(
          value == '默认' ? '默认顺序' : value,
          () => c.setSort(value),
          selected: c.sort == value,
        ),
    ],
  );
}

class _Option {
  const _Option(this.title, this.onTap, {this.icon, this.hint, this.selected});

  final String title;
  final String? icon;
  final String? hint;
  final bool? selected;
  final VoidCallback onTap;
}

void _options(
  BuildContext context,
  MusicController c,
  String title,
  List<_Option> Function() options,
) {
  showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: _dark(context) ? const Color(0xff1b1b1f) : Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheet) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheet).height * .8,
        ),
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final rows = options();
            final pad = inset(context);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 5),
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: muted(context).withValues(alpha: .3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(pad, 0, pad - 12, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      ActionIcon(
                        'close',
                        '关闭',
                        () => Navigator.pop(sheet),
                        size: 20,
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    padding: const EdgeInsets.only(bottom: 12),
                    shrinkWrap: true,
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final option = rows[index];
                      return ListTile(
                        contentPadding: EdgeInsets.symmetric(horizontal: pad),
                        selected: option.selected == true,
                        selectedColor: accent(context),
                        leading: option.icon == null
                            ? null
                            : Glyph(option.icon!, size: 22),
                        title: Text(
                          option.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: option.hint == null
                            ? null
                            : Text(
                                option.hint!,
                                style: TextStyle(
                                  color: muted(context),
                                  fontSize: 13,
                                ),
                              ),
                        trailing: switch (option.selected) {
                          true => Glyph(
                            'check',
                            size: 21,
                            color: accent(context),
                          ),
                          false => null,
                          null => Glyph(
                            'right',
                            size: 18,
                            color: muted(context),
                          ),
                        },
                        onTap: () {
                          Navigator.pop(sheet);
                          option.onTap();
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
