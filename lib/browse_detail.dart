part of 'browse.dart';

// Secondary routes sit outside the tab shell and must track controller changes.
class _BrowsePage extends StatelessWidget {
  const _BrowsePage(this.c, this.builder);

  final MusicController c;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) => Scaffold(
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom == 0
          ? SafeArea(top: false, child: MusicBar(c))
          : null,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: const Alignment(0, -.28),
            colors: [
              _primary(c).withValues(alpha: .1),
              _primary(c).withValues(alpha: 0),
            ],
          ),
        ),
        child: SafeArea(child: builder(context)),
      ),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header(this.title, this.action);

  final String title;
  final Widget action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: inset(context) - 12),
    child: SizedBox(
      height: 63,
      child: Row(
        children: [
          ActionIcon('back', '返回', () => Navigator.pop(context)),
          const SizedBox(width: 3),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
          ),
          action,
        ],
      ),
    ),
  );
}

class _PlaylistsPage extends StatelessWidget {
  const _PlaylistsPage(this.c);

  final MusicController c;

  @override
  Widget build(BuildContext context) => _BrowsePage(
    c,
    (context) => Column(
      children: [
        _Header(
          '我的歌单',
          ActionIcon('add', '新建歌单', () => showCreate(context, c)),
        ),
        Expanded(child: _PlaylistGrid(c)),
      ],
    ),
  );
}

class _DetailPage extends StatelessWidget {
  _DetailPage(
    this.c,
    this.title, {
    this.load,
    this.playlist,
    this.liked = false,
  }) : _members = c.playlists[playlist];

  final MusicController c;
  final String title;
  final List<Track> Function(MusicController)? load;
  final String? playlist;
  final bool liked;
  final List<String>? _members;

  // Renaming moves the same membership list to the new key in the controller.
  String? get _playlistName {
    if (liked) return _liked;
    if (playlist == null || identical(c.playlists[playlist], _members)) {
      return playlist;
    }
    return c.playlists.entries
            .where((e) => identical(e.value, _members))
            .firstOrNull
            ?.key ??
        playlist;
  }

  void _add(BuildContext context, String name) {
    if (c.songs.isEmpty) {
      showAdd(context, c);
    } else {
      _push(context, SearchPage._add(c, name));
    }
  }

  @override
  Widget build(BuildContext context) => _BrowsePage(c, (context) {
    final name = _playlistName;
    final tracks =
        load?.call(c) ??
        c.resolve(liked ? c.favorites : c.playlists[name] ?? const <String>[]);
    final pad = inset(context);
    final canPlay = tracks.isNotEmpty;
    return _BrowseViewport(
      children: [
        _Header(
          name ?? title,
          name != null && !liked
              ? ActionIcon(
                  'dots',
                  '管理歌单',
                  () => _options(
                    context,
                    c,
                    '管理歌单',
                    () => [
                      _Option(
                        '重命名歌单',
                        () => showCreate(context, c, rename: name),
                        icon: 'file',
                      ),
                      _Option('添加歌曲', () => _add(context, name), icon: 'plus'),
                    ],
                  ),
                )
              : ActionIcon(
                  'search',
                  '搜索音乐',
                  () => _push(context, SearchPage(c)),
                ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(pad, 0, pad - 12, 0),
          child: SizedBox(
            height: 61,
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        flex: 3,
                        child: _Chip(
                          '播放全部',
                          'play',
                          canPlay
                              ? () => _play(context, c, tracks, tracks.first)
                              : null,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        flex: 2,
                        child: Text(
                          '（${tracks.length} 首）',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, color: muted(context)),
                        ),
                      ),
                    ],
                  ),
                ),
                if (name != null)
                  ActionIcon('plus', '添加歌曲', () => _add(context, name)),
                ActionIcon(
                  'shuffle',
                  '随机播放',
                  canPlay ? () => _play(context, c, tracks) : null,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: canPlay
              ? _Songs(c, tracks, playlist: name)
              : _Empty('这里还没有歌曲', name == null ? '前往音乐库' : '添加歌曲', () {
                  if (name != null) {
                    _add(context, name);
                  } else {
                    c.setTab(1);
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  }
                }, icon: liked ? 'heart' : 'file'),
        ),
      ],
    );
  });
}

/// 在所有已启用音源中搜索可用歌曲，留空时列出全部。
/// 从歌单进入时隐藏已有曲目，点行试听，右侧按钮直接加入指定歌单。
class SearchPage extends StatefulWidget {
  const SearchPage(this.c, {super.key}) : _target = null;
  const SearchPage._add(this.c, this._target);

  final MusicController c;
  final String? _target;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  String? _lastAdded;

  Widget _addButton(String target, Track track) => ActionIcon(
    target == _liked ? 'heart' : 'plus',
    '加入 $target',
    () {
      final c = widget.c;
      if (target == _liked) {
        if (c.favorites.contains(track.id)) return;
        c.toggleFavorite(track);
      } else if (!c.addTo(target, track)) {
        return;
      }
      setState(() => _lastAdded = track.title);
    },
    color: accent(context),
    size: 22,
  );

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _clear() {
    _query.clear();
    _focus.requestFocus();
    setState(() => _lastAdded = null);
  }

  Widget _searchField(BuildContext context) {
    final pad = inset(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(pad - 12, 0, pad, 0),
      child: SizedBox(
        height: 63,
        child: Row(
          children: [
            ActionIcon('back', '返回', () => Navigator.pop(context)),
            const SizedBox(width: 3),
            Expanded(
              child: TextField(
                controller: _query,
                focusNode: _focus,
                autofocus: widget._target == null,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() => _lastAdded = null),
                onSubmitted: (_) => _focus.unfocus(),
                onTapOutside: (_) => _focus.unfocus(),
                cursorColor: accent(context),
                style: const TextStyle(fontSize: 16, height: 1.25),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: _tint(context),
                  hintText: '搜索歌曲、艺人、专辑或音源',
                  hintStyle: TextStyle(fontSize: 16, color: muted(context)),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 11,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  suffixIcon: _query.text.isEmpty
                      ? null
                      : ActionIcon(
                          'close',
                          '清空输入',
                          _clear,
                          size: 19,
                          color: muted(context),
                        ),
                  suffixIconConstraints: const BoxConstraints(
                    maxWidth: 48,
                    maxHeight: 42,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return _BrowsePage(c, (context) {
      final query = _query.text.trim();
      final target = widget._target;
      // Global search deliberately ignores the library's current source filter.
      final results = query.isEmpty ? c.songs : c.search(query);
      final excluded = target == _liked
          ? c.favorites
          : c.playlists[target]?.toSet();
      final tracks = excluded == null
          ? results
          : results
                .where((t) => !excluded.contains(t.id))
                .toList(growable: false);
      final pad = inset(context);
      return _BrowseViewport(
        children: [
          _searchField(context),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 12, pad, 14),
            child: target == null
                ? Text(
                    query.isEmpty
                        ? '全部音源 · ${tracks.length} 首'
                        : '找到 ${tracks.length} 首歌曲',
                    style: TextStyle(
                      color: muted(context),
                      fontSize: 14,
                      height: 1.6,
                    ),
                  )
                : Semantics(
                    liveRegion: true,
                    child: _Caption(
                      '添加到「$target」',
                      _lastAdded != null
                          ? '已加入《$_lastAdded》 · 还可添加 ${tracks.length} 首'
                          : query.isEmpty
                          ? '还可添加 ${tracks.length} 首'
                          : '匹配到 ${tracks.length} 首可添加的歌曲',
                    ),
                  ),
          ),
          Expanded(
            child: tracks.isNotEmpty
                ? _Songs(
                    c,
                    tracks,
                    key: ValueKey(query),
                    action: target == null
                        ? null
                        : (track) => _addButton(target, track),
                  )
                : query.isNotEmpty
                ? _Empty(
                    results.isEmpty ? '没有找到匹配的歌曲' : '匹配的歌曲已在歌单中',
                    '清除搜索',
                    _clear,
                    icon: 'search',
                  )
                : results.isNotEmpty
                ? _Empty(
                    '所有歌曲都已加入',
                    '返回歌单',
                    () => Navigator.pop(context),
                    icon: 'check',
                  )
                : _Empty('音乐库还没有歌曲', '导入音乐', () {
                    _focus.unfocus();
                    showAdd(context, c);
                  }),
          ),
        ],
      );
    });
  }
}
