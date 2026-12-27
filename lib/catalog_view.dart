part of 'model.dart';

/// 同一个 ID 也可能换成补全标签后的新曲目，不能只比较记录总数。
class _CatalogMap<T> extends MapBase<String, T> {
  _CatalogMap(this._invalidate);
  final void Function() _invalidate;
  final _data = <String, T>{};

  @override
  Iterable<String> get keys => _data.keys;
  @override
  Iterable<T> get values => _data.values;
  @override
  T? operator [](Object? key) => _data[key];
  @override
  void operator []=(String key, T value) {
    _data[key] = value;
    _invalidate();
  }

  @override
  T? remove(Object? key) {
    _invalidate();
    return _data.remove(key);
  }

  @override
  void clear() {
    _data.clear();
    _invalidate();
  }
}

/// 一次遍历提供各音源计数与可播放列表，只保留最近一组排序和一次查询。
/// 歌单、收藏和播放事件不改变这些结果。列表只读，避免调用方打乱共享顺序。
class _CatalogView {
  _CatalogView(Iterable<Track> tracks, this.sources) {
    final visible = <Track>[];
    for (final track in tracks) {
      if (!track.available) continue;
      final id = track.sourceId;
      counts[id] = (counts[id] ?? 0) + 1;
      if (sources[id]?.enabled == true) visible.add(track);
    }
    songs = UnmodifiableListView(visible);
  }

  final Map<String, Source> sources;
  final counts = <String, int>{};
  late final List<Track> songs;
  (String?, String)? _selection;
  late List<Track> _filtered;
  String? _term;
  late List<Track> _hits;

  List<Track> filtered(String? filter, String sort) {
    if (filter == null && sort == '默认') return songs;
    final key = (filter, sort);
    if (key == _selection) return _filtered;
    final items = filter == null
        ? songs.toList()
        : songs.where((t) => t.sourceId == filter).toList();
    int byTitle(Track a, Track b) => a._titleKey.compareTo(b._titleKey);
    switch (sort) {
      case '歌曲名称':
        items.sort(byTitle);
      case '艺人名称':
        items.sort((a, b) {
          final byArtist = a._artistKey.compareTo(b._artistKey);
          return byArtist == 0 ? byTitle(a, b) : byArtist;
        });
      case '最近添加':
        items.sort((a, b) => b.added.compareTo(a.added));
    }
    _selection = key;
    return _filtered = UnmodifiableListView(items);
  }

  List<Track> search(String query) {
    final term = query.trim().toLowerCase();
    if (term.isEmpty) return songs;
    if (_term == term) return _hits;
    final matchedSources = {
      for (final source in sources.values)
        if (source.name.toLowerCase().contains(term)) source.id,
    };
    final results = <Track>[];
    for (final t in songs) {
      if (t._titleKey.contains(term) ||
          t._artistKey.contains(term) ||
          t._albumKey.contains(term) ||
          t._folderKey.contains(term) ||
          matchedSources.contains(t.sourceId)) {
        results.add(t);
      }
    }
    _term = term;
    return _hits = UnmodifiableListView(results);
  }
}
