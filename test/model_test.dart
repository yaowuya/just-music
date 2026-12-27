import 'package:flutter_test/flutter_test.dart';
import 'package:just_music/model.dart';

void main() {
  late Library lib;
  Track insert(
    String id,
    String source, {
    String album = '',
    String folder = '',
    int duration = 60000,
  }) {
    final t = Track.fromMap({
      'id': id,
      'sourceId': source,
      'uri': 'content://$source/$id',
      'title': id,
      'artist': 'LÜNE',
      'album': album,
      'folder': folder,
      'durationMs': duration,
    });
    lib.tracks[t.id] = t;
    return t;
  }

  setUp(() {
    lib = Library();
    lib.sources['a'] = Source('a', '本地音乐');
    lib.sources['b'] = Source('b', '家庭 NAS');
    insert('Free Fall', 'a', folder: 'Sky');
    insert('春日来信', 'b', album: '初春');
    insert('Chrome', 'a');
  });
  test('筛选限浏览，跨源搜索合并大小写与首尾空格', () {
    lib.setFilter('a');
    expect(lib.filtered.length, 2);
    for (final term in [' 春日 ', ' nas ', ' 初春 ']) {
      expect(lib.search(term).single.id, '春日来信');
    }
    expect(lib.search('lüne').length, 3);
    expect(lib.search(' sky ').single.id, 'Free Fall');
    lib.setSort('歌曲名称');
    expect(lib.filtered.first.title, 'Chrome');
  });
  test('收藏、播放记录和外观不重排曲库；浏览结果不能被调用方修改', () {
    lib.setSort('歌曲名称');
    final all = lib.songs;
    final sorted = lib.filtered;
    final hits = lib.search('NAS');
    lib.toggleFavorite(all.first);
    lib.recordStart(all.last);
    lib.setDisplay('dark');
    expect(lib.songs, same(all));
    expect(lib.filtered, same(sorted));
    expect(lib.search(' nas '), same(hits));
    expect(() => sorted.clear(), throwsUnsupportedError);
    expect(() => all.clear(), throwsUnsupportedError);
    expect(() => hits.clear(), throwsUnsupportedError);
    lib.setFilter('a');
    expect(lib.filtered, hasLength(2));
    expect(lib.search('NAS'), same(hits));
    lib.setSort('默认');
    expect(lib.filtered.first.title, 'Free Fall');
  });
  test('替换同 ID 的标签会更新排序和搜索；检索词不跨字段拼接', () {
    lib.setSort('歌曲名称');
    final old = lib.filtered.first;
    expect(lib.search('Chrome').single, old);
    final updated = Track.fromMap({...old.toMap(), 'title': 'Zulu'});
    lib.tracks[old.id] = updated;
    expect(lib.search('Chrome'), isEmpty);
    expect(lib.search('zulu').single, updated);
    expect(lib.search('ZuluLÜNE'), isEmpty);
    expect(lib.filtered.first.title, 'Free Fall');
    expect(lib.songs.last, updated);
    lib.sources['a'] = Source('a', 'Cloud');
    expect(lib.search('Cloud'), hasLength(2));
    lib.enableSource('a', false);
    expect(lib.search('Cloud'), isEmpty);
    expect(lib.sourceCount('a'), 2);
    expect(lib.sourceCount('missing'), 0);
    expect(lib.filtered.single.id, '春日来信');
    lib.enableSource('a', true);
    expect(lib.songs, hasLength(3));
  });
  test('停用源清理播放队列，保留歌单收藏并在恢复时可见', () {
    final t = lib.songs[1];
    lib.toggleFavorite(t);
    expect(lib.saveList(' 夜行 '), isNull);
    expect(lib.saveList('夜行'), isNotNull);
    expect(lib.saveList(' '), isNotNull);
    expect(lib.saveList('长' * 37), isNotNull);
    lib.addTo('夜行', t);
    lib.addTo('夜行', t);
    lib.order.replace(lib.songs.map((e) => e.id), t.id);
    lib.enableSource('b', false);
    expect(lib.search('春日'), isEmpty);
    expect(lib.current?.title, 'Free Fall');
    expect(lib.favorites, contains(t.id));
    expect(lib.playlists['夜行'], [t.id]);
    lib.enableSource('b', true);
    expect(lib.resolve(lib.playlists['夜行']!).single, t);
    lib.removeFrom('夜行', t);
    expect(lib.tracks[t.id], t);
  });
  test('单曲自然结束保留手动指定的下一首', () {
    final q = PlayQueue()
      ..replace(['a', 'b', 'c'], 'a')
      ..insertNext('c')
      ..mode = PlayMode.one;
    expect(q.advance(natural: true), 'a');
    expect(q.advance(), 'c');
  });
  test('随机指定下一首优先，上一首回到真实历史，顺序结尾不重播', () {
    final q = lib.order
      ..replace(['a', 'b', 'a', 'c'], 'a')
      ..mode = PlayMode.shuffle;
    q.insertNext('c');
    expect(q.ids, ['a', 'c', 'b']);
    expect(q.advance(natural: true), 'c');
    expect(q.back(), 'a');
    q.mode = PlayMode.one;
    expect(q.advance(natural: true), 'a');
    expect(q.advance(), 'c');
    q.mode = PlayMode.sequence;
    expect(q.advance(), 'b');
    expect(q.advance(natural: true), isNull);
    expect(q.current, 'b');
    q.mode = PlayMode.all;
    expect(q.advance(natural: true), 'a');
    q.keepCurrent();
    expect(q.ids, ['a']);
  });
  test('最近播放去重、保留 100 首，重启保留快照与升级明暗偏好', () {
    for (int i = 0; i < 110; i++) {
      lib.recordStart(insert('test$i', 'a'));
    }
    lib.recordStart(lib.songs.first);
    lib.recordStart(lib.songs.first);
    expect(lib.recent.length, 100);
    expect(lib.recent.first.title, 'Free Fall');
    lib.order.replace(lib.songs.take(2).map((e) => e.id), '春日来信');
    lib.order.mode = PlayMode.one;
    final saved = lib.snapshot(31900);
    final copy = Library()
      ..restore(saved, lib.tracks.values.map((t) => t.toMap()));
    expect(copy.current?.title, '春日来信');
    expect(copy.order.mode, PlayMode.one);
    expect(copy.restoredMs, 31900);
    expect(copy.recent.length, 100);
    final old = Library()
      ..restore({
        'zhitingge.style.v1': 'pulse',
        'pulse.appearance.v1': 'dark',
      }, []);
    expect(old.green, false);
    expect(old.display, 'dark');
  });
  test('下载完成后即使远程列表已移除，已下载的收藏也能在重启后使用', () {
    final t = lib.songs.first;
    lib.toggleFavorite(t);
    t.available = false;
    lib.reconcile();
    lib.markDownloaded(t.id, 'offline/a.mp3');
    final restored = Library()
      ..restore(lib.snapshot(0), lib.tracks.values.map((t) => t.toMap()));
    expect(restored.resolve(restored.favorites).single.local, 'offline/a.mp3');
  });
  test('音源切换要求同名同艺人且时长吻合', () {
    final a = lib.songs[0];
    final b = Track.fromMap({
      ...a.toMap(),
      'id': 'other',
      'sourceId': 'b',
      'durationMs': 62000,
    });
    expect(a.matches(b), true);
    expect(
      a.matches(Track.fromMap({...b.toMap(), 'durationMs': 80000})),
      false,
    );
    expect(
      a.matches(Track.fromMap({...b.toMap(), 'title': 'Free Fall (Live)'})),
      false,
    );
  });
}
