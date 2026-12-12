import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart' show ChangeNotifier, StringCharacters;

/// 将音源地址或文档标识映射为稳定的 32 位十六进制字符串，供曲库跨次导入去重。
String keyOf(String value) =>
    sha256.convert(utf8.encode(value)).toString().substring(0, 32);

/// 描述一组本地文件、一个已授权目录或一个网络地址，停用时保留其曲目记录。
class Source {
  Source(
    this.id,
    this.name, {
    this.tree = '',
    this.url = '',
    this.enabled = true,
    this.problem = '',
    this.synced = 0,
  });
  final String id;
  String name, tree, url, problem;
  bool enabled;
  int synced;
  bool get remote => url.isNotEmpty;

  /// 将音源入口、启用状态和同步结果写入会话记录。
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'tree': tree,
    'url': url,
    'enabled': enabled,
    'problem': problem,
    'synced': synced,
  };

  /// 从包含 ID 和名称的会话记录恢复音源，旧记录缺少启用标记时默认启用。
  factory Source.fromMap(Map m) => Source(
    m['id'],
    m['name'],
    tree: m['tree'] ?? '',
    url: m['url'] ?? '',
    enabled: m['enabled'] ?? true,
    problem: m['problem'] ?? '',
    synced: m['synced'] ?? 0,
  );
}

// The public sample endpoint supplies no EXTINF artist. Retain its attribution
// when importing the direct link or reopening a downloaded copy.
const sampleUrl =
    'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Carefree.mp3';

/// 曲库中的一首歌。收藏、歌单和队列都使用稳定 ID，以便重新读取标签时保留关联。
class Track {
  /// 从导入数据或持久化记录构造曲目，必须提供 sourceId 和 uri，缺少 ID 时由这两项生成。
  Track.fromMap(Map m)
    : id = m['id'] ?? keyOf('${m['sourceId']}|${m['uri']}'),
      sourceId = m['sourceId'],
      documentKey = m['documentKey'],
      uri = m['uri'],
      title = m['title'] ?? '',
      artist = (m['artist'] as String? ?? '').isEmpty && m['uri'] == sampleUrl
          ? 'Kevin MacLeod'
          : m['artist'] ?? '',
      album = m['album'] ?? '',
      albumArtist = m['albumArtist'] ?? '',
      folder = m['folder'] ?? '',
      codec = m['codec'] ?? '',
      art = m['art'] ?? '',
      artSource = m['artSource'] ?? '',
      lyrics = m['lyrics'] ?? '',
      durationMs = m['durationMs'] ?? 0,
      added = m['added'] ?? DateTime.now().millisecondsSinceEpoch,
      bytes = m['bytes'] ?? 0,
      mtime = m['mtime'] ?? 0,
      local = m['local'] ?? '',
      manualLyrics = m['manualLyrics'] ?? false,
      available = m['available'] ?? true;
  final String id,
      sourceId,
      uri,
      title,
      artist,
      album,
      albumArtist,
      folder,
      codec,
      art,
      artSource;

  /// 当前路径对应的文档键。改名时曲目 ID 不变，旧记录或路径未变化时默认使用 ID。
  final String? documentKey;
  final int added, bytes, mtime;
  String lyrics, local;
  bool manualLyrics, available;
  int durationMs;
  String get credit => artist.isEmpty ? '未知艺人' : artist;
  String get coverOrigin => art.isEmpty ? '自动生成' : artSource;
  String get location => local.isEmpty ? uri : Uri.file(local).toString();

  /// 跨源匹配要求歌名和已知艺人完全一致，两边时长均已知且相差不超过 2.5 秒。
  bool matches(Track other) =>
      title == other.title &&
      artist == other.artist &&
      artist.isNotEmpty &&
      artist != '未知艺人' &&
      durationMs > 0 &&
      other.durationMs > 0 &&
      (durationMs - other.durationMs).abs() <= 2500;

  /// 导出独立存储的曲目记录，包括手动歌词标记和离线文件路径。
  Map<String, dynamic> toMap() => {
    'id': id,
    'sourceId': sourceId,
    if (documentKey != null) 'documentKey': documentKey,
    'uri': uri,
    'title': title,
    'artist': artist,
    'album': album,
    'albumArtist': albumArtist,
    'folder': folder,
    'codec': codec,
    'art': art,
    'artSource': artSource,
    'lyrics': lyrics,
    'durationMs': durationMs,
    'added': added,
    'bytes': bytes,
    'mtime': mtime,
    'local': local,
    'manualLyrics': manualLyrics,
    'available': available,
  };
}

/// 队列的互斥播放模式，枚举名随会话保存。
enum PlayMode { sequence, all, one, shuffle }

/// 以曲目 ID 维护播放顺序、优先下一首和回退历史，实际播放由调用方发起。
class PlayQueue {
  final List<String> ids = [];
  final List<String> _history = [];
  final _rng = Random();
  String? current;
  String? _priority;
  PlayMode mode = PlayMode.sequence;

  /// 按首次出现顺序去重并重置回退历史和优先项。[start] 不在队列时选中首项。
  void replace(Iterable<String> items, String? start) {
    final unique = items.toSet();
    ids
      ..clear()
      ..addAll(unique);
    current = unique.contains(start) ? start : ids.firstOrNull;
    _priority = null;
    _history.clear();
  }

  /// 同步筛选队列和回退历史，当前项被移除时选中剩余首项。
  void retain(bool Function(String) keep) {
    ids.retainWhere(keep);
    _history.retainWhere(keep);
    if (!ids.contains(current)) current = ids.firstOrNull;
    if (!ids.contains(_priority)) _priority = null;
  }

  /// 把非当前曲目移到当前项之后并优先选用一次，空队列则直接选中。
  void insertNext(String id) {
    if (id == current) return;
    ids.remove(id);
    ids.insert(ids.indexOf(current ?? '') + 1, id);
    if (current == null) {
      current = id;
    } else {
      _priority = id;
    }
  }

  /// 只保留当前项，同时清空回退历史和优先项。
  void keepCurrent() => replace([?current], current);

  /// 选中队内曲目并取消优先项，最多保留 100 次回退记录。队外 ID 返回 null。
  String? choose(String id) {
    if (!ids.contains(id)) return null;
    if (current != null && current != id) {
      _history.add(current!);
      if (_history.length > 100) _history.removeAt(0);
    }
    _priority = null;
    return current = id;
  }

  /// 取消优先项，随机模式优先回退历史，其余情况按队列顺序向前循环。
  String? back() {
    if (ids.isEmpty) return null;
    _priority = null;
    if (mode == PlayMode.shuffle && _history.isNotEmpty) {
      return current = _history.removeLast();
    }
    return current = ids[(ids.indexOf(current ?? '') - 1) % ids.length];
  }

  /// 仅自然播完时应用单曲循环或顺序播放的末尾停止规则。
  /// 顺序播放到末尾时返回 null 并保留当前项，手动切歌则可回到队首。
  String? advance({bool natural = false}) {
    if (ids.isEmpty) return null;
    if (natural && mode == PlayMode.one) return current;
    if (_priority != null) return choose(_priority!);
    final at = ids.indexOf(current ?? '');
    if (mode == PlayMode.shuffle && ids.length > 1) {
      return choose(ids[(at + 1 + _rng.nextInt(ids.length - 1)) % ids.length]);
    }
    if (natural && at == ids.length - 1 && mode == PlayMode.sequence) {
      return null;
    }
    return choose(ids[(at + 1) % ids.length]);
  }
}

/// 维护曲目索引、音源、歌单和播放会话。不可用曲目仍保留在索引中，便于恢复关联。
class Library extends ChangeNotifier {
  final tracks = <String, Track>{};
  final sources = <String, Source>{};
  final favorites = <String>{};
  final playlists = <String, List<String>>{};
  final history = <String>[];
  final order = PlayQueue();
  PlayMode get mode => order.mode;
  bool green = false;
  String display = 'light';
  double speed = 1;
  String? filter;
  String sort = '默认';
  int restoredMs = 0;
  Track? get current => tracks[order.current];

  /// 曲目本身可用且所属音源已启用时，才纳入浏览和播放范围。
  bool enabled(Track t) => t.available && sources[t.sourceId]?.enabled == true;
  List<Track> get songs => tracks.values.where(enabled).toList();

  /// 按传入顺序解析曲目 ID，跳过缺失或不可用的曲目，忽略浏览筛选。
  List<Track> resolve(Iterable<String> ids) =>
      ids.map((id) => tracks[id]).whereType<Track>().where(enabled).toList();
  List<Track> get queue => resolve(order.ids);
  List<Track> get recent => resolve(history);

  /// 返回曲目的音源显示名，缺少音源记录时按本地音乐显示。
  String sourceName(Track t) => sources[t.sourceId]?.name ?? '本地音乐';
  List<Track> get filtered {
    final items = tracks.values
        .where((t) => enabled(t) && (filter == null || t.sourceId == filter))
        .toList();
    int byTitle(Track a, Track b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase());
    switch (sort) {
      case '歌曲名称':
        items.sort(byTitle);
      case '艺人名称':
        items.sort(
          (a, b) => a.artist == b.artist
              ? byTitle(a, b)
              : a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
        );
      case '最近添加':
        items.sort((a, b) => b.added.compareTo(a.added));
    }
    return items;
  }

  /// 跨所有已启用音源搜索可用曲目的标签、目录和音源名，忽略大小写与查询首尾空白。
  List<Track> search(String query) {
    final term = query.trim().toLowerCase();
    return tracks.values
        .where(
          (t) =>
              enabled(t) &&
              [
                t.title,
                t.artist,
                t.album,
                t.folder,
                sourceName(t),
              ].any((s) => s.toLowerCase().contains(term)),
        )
        .toList();
  }

  /// 通知监听者曲库已变化，子类可在此安排会话保存。
  void changed() {
    notifyListeners();
  }

  /// 限定浏览页的音源范围，传入 null 恢复全部音源。
  void setFilter(String? id) {
    filter = id;
    changed();
  }

  /// 设置浏览列表的排序方式，保留现有播放顺序。
  void setSort(String value) {
    sort = value;
    changed();
  }

  /// 设置明暗偏好，界面使用 light、dark 或 system。
  void setDisplay(String value) {
    display = value;
    changed();
  }

  /// 在律动绿和唱片红之间切换，保留明暗偏好。
  void setGreen(bool value) {
    green = value;
    changed();
  }

  /// 按曲目 ID 切换收藏状态，独立于自建歌单。
  void toggleFavorite(Track t) {
    if (!favorites.remove(t.id)) favorites.add(t.id);
    changed();
  }

  /// 创建歌单或将 [rename] 改名，成功返回 null。名称去除首尾空白后限 1 至 36 个字，重名时返回提示。
  String? saveList(String text, {String? rename}) {
    final name = text.trim();
    if (name.isEmpty) return '请输入歌单名称';
    if (name.characters.length > 36) return '名称最多 36 个字';
    if (name == rename) return null;
    if (name == '我喜欢的' ||
        playlists.keys.any((e) => e.toLowerCase() == name.toLowerCase())) {
      return '此歌单已存在';
    }
    playlists[name] = playlists.remove(rename) ?? [];
    changed();
    return null;
  }

  /// 将曲目追加到已有自建歌单，歌单缺失或已包含该曲目时返回 false。
  bool addTo(String name, Track t) {
    final list = playlists[name];
    if (list == null || list.contains(t.id)) return false;
    list.add(t.id);
    changed();
    return true;
  }

  /// 仅解除歌单关联，传入“我喜欢的”时取消收藏。
  void removeFrom(String name, Track t) {
    if (name == '我喜欢的') {
      favorites.remove(t.id);
    } else {
      playlists[name]?.remove(t.id);
    }
    changed();
  }

  /// 用已有曲目 ID 查找最新记录，写入离线路径并恢复可用状态，返回需持久化的记录。
  Track markDownloaded(String id, String path) {
    final song = tracks[id]!;
    song.local = path;
    song.available = true;
    reconcile();
    changed();
    return song;
  }

  /// 将开始播放的曲目移到最近播放首位，去重后最多保留 100 首。
  void recordStart(Track t) {
    if (history.firstOrNull == t.id) return;
    history
      ..remove(t.id)
      ..insert(0, t.id);
    if (history.length > 100) history.length = 100;
    changed();
  }

  /// 清除失效的音源筛选和队列项。队列为空时用全部可用曲目重建，保留收藏和歌单。
  void reconcile() {
    if (sources[filter]?.enabled != true) filter = null;
    order.retain((id) => tracks[id] != null && enabled(tracks[id]!));
    if (current == null) {
      final available = songs;
      order.replace(available.map((e) => e.id), available.firstOrNull?.id);
    }
  }

  /// 切换已有音源的可见性并校正队列，实际停播由控制器负责。
  void enableSource(String id, bool value) {
    sources[id]!.enabled = value;
    reconcile();
    changed();
  }

  /// 生成含毫秒进度的会话数据，曲目记录单独存储。部分集合沿用原引用，保存时应及时序列化。
  Map<String, dynamic> snapshot(int ms) => {
    'zhitingge.style.v2': green ? 'pulse' : 'record',
    'pulse.appearance.v1': display,
    'filter': filter,
    'sort': sort,
    'favorites': favorites.toList(),
    'playlists': playlists,
    'history': history,
    'sources': sources.values.map((e) => e.toMap()).toList(),
    'queue': order.ids,
    'current': order.current,
    'mode': mode.name,
    'speed': speed,
    'position': ms,
  };

  /// 将会话和曲目记录载入空曲库，校正队列后仅在当前曲目未变时恢复进度。
  void restore(Map m, Iterable<Map> records) {
    green = m['zhitingge.style.v2'] == 'pulse';
    display = m['pulse.appearance.v1'] ?? 'light';
    filter = m['filter'];
    sort = m['sort'] ?? '默认';
    speed = (m['speed'] as num?)?.toDouble() ?? 1;
    for (final row in m['sources'] ?? []) {
      final source = Source.fromMap(row);
      sources[source.id] = source;
    }
    for (final row in records) {
      final track = Track.fromMap(row);
      tracks[track.id] = track;
    }
    favorites.addAll(List<String>.from(m['favorites'] ?? []));
    history.addAll(List<String>.from(m['history'] ?? []));
    for (final entry in (m['playlists'] as Map? ?? {}).entries) {
      playlists[entry.key] = List<String>.from(entry.value);
    }
    order.replace(List<String>.from(m['queue'] ?? []), m['current']);
    order.mode =
        PlayMode.values.where((v) => v.name == m['mode']).firstOrNull ??
        PlayMode.sequence;
    reconcile();
    if (order.current == m['current']) restoredMs = m['position'] ?? 0;
  }
}
